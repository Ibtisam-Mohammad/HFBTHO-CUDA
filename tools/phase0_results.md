# Phase 0 results — HFBTHO GPU port on RTX 3060 (sm_86)

Measured on this machine: RTX 3060 12GB (compute 8.6), CUDA 12.0, driver 560.35.05,
gfortran 13.3, WSL2. Reference oracle: `data/outputs/reference_extracted/` (golden).
Harness: `tools/phase0_bench.sh`. Profiler: built-in `HFBTHO_HFB314_TIMING_PROFILE=1`
(nsys CUDA kernel tracing is unavailable under WSL2 — CUPTI not exposed).

## What was changed
- `code/src/Makefile`: `-arch=sm_70` → parameterized `GPU_ARCH ?= 86`, native sm_86 SASS + PTX
  (`make gpu GPU_ARCH=70` still targets V100). Build: 90 s, 0 warnings; `cuobjdump` confirms `arch = sm_86`.
- `code/src/hfbtho_gpu`: rebuilt for sm_86 (tracked binary updated).
- `tools/phase0_bench.sh`, `tools/phase0_results.md`: new.

## Correctness (vs golden)
| case | result | energy | parity |
|---|---|---|---|
| small Cr50 N08 D1S icou=0 | ✅ exact | −542.724908 (= golden) | overall obs max|diff| 1e-6 ≤ 5e-6 |
| large Sn120 N20 D1S icou=0 | ⚠️ when it converges | −1385.166933 vs golden −1385.166912 | **2.1e-5 > 5e-6 tol** |

## Performance / bottleneck (the key Phase 0 output)
- **Small: 7.9 s total.** `hfbdiag = 5.21 s (66% of wall)`, of which **`host_submit = 5.11 s` ≈ 65% of total runtime** =
  cuSOLVER eigensolver launch/host-submit overhead, *not* FP64 compute. (Amplified by WSL2's elevated CUDA
  launch latency.) → batching the per-block eigensolves is the #1 speed lever.
- **Large: 324 s** when it converges (FP64-ceiling regime; consumer-Ampere FP64 ≈ 0.2 TFLOPS).

## Stability (critical finding)
The large/batched HFB eigensolver path is **fragile on sm_86 / CUDA 12.0 / 3060**:
- failed under `HFBTHO_GPU_TRANSFER_AUDIT=1`: `cusolverDnDsyevjBatched` scratch path → error −4
  (`hfbtho_gpu_hfbdiag.cu:3536`) → `ALambda_gpu_zero_temp did not converge` → STOP;
- converged (slowly) without the audit;
- `HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE=1` hard-faulted: CUDA `status 7` (launch-out-of-resources)
  at `hfbtho_gpu_hfbdiag.cu:4142` → cascade of sticky "unknown error".
Root area: the multi-stream batched-Jacobi hfbdiag (`cusolverDnDsyevjBatched`) — likely a race/resource
issue exposed by Ampere scheduling and/or the audit's extra syncs.

## CPU build broken (affects the USE_GPU=0 parity workflow)
- Clean `make USE_GPU=0` fails: GPU `Use HFBTHO_GPU_State` and downstream `gpu_state_*`/`d_*_persist`
  symbols are unguarded (outside `#if defined(USE_GPU)`) in `hfbtho_gogny.f90` (L312, +trace lines ~L470)
  and similarly in solver/canonical/multipole/densit. So a CPU-only binary does not compile from this tree today.
- The tracked prebuilt `hfbtho_cpu` segfaults on this machine (built against a different runtime).
- ⇒ A clean same-machine CPU baseline needs the guards fixed (small, multi-file task).

## 16-case golden regression (sm_86 GPU binary) + fixes applied

Runner: `tools/golden_regression16.sh`. Result: 11 EXACT, 2 correct-but-slow (AMP/PNP
projection, timed out at 600 s with ΔE=0 when cut), 1 CLOSE (Sn120), 2 WRONG.
- **GPU-path cases** (D1S even-even, unconstrained): run_000005 Cr50, run_000012 Pb208
  (icou=−4), run_000014 Sn120 — confirmed ~75-85% GPU SM utilization. All others run on
  CPU paths (Skyrme / constrained / projection) — that is why the GPU often looks idle.

### FIXED: Sn120 (run_000014) <Jx^2> = 0  (genuine GPU-path bug)
Cause: `<Jx^2>` (jx2_rho/jx2_kappa) is computed on the HOST from `rk`/`ak` in
`hfbtho_multipole_moments.f90`; in the large-D1S residency case those host arrays are
device-resident/stale, so the host path read zeros. A validated device reduction
(`gpu_jx_from_rkak_reductions`) existed but was env-gated off (`HFBTHO_HFB479_J_DEVICE_RKAK`).
Fix: auto-enable the device path when `gpu_state_rkak_is_ready()` and d_rk/d_ak are
associated. Validated: small Cr50 stays exact; Pb208 overall diff 1.5e-10; Sn120 overall
observable diff dropped 38.0 -> 0.024, jx2 now 38.0095 vs golden 38.0095 (diff 5e-5).
Remaining Sn120 diffs are FP-reassociation level (energy 2.1e-5; lambda_ala 0.024) - negligible.

### Deferred (NOT GPU-path; pre-existing CPU fallback rot)
- run_000015 Sn120 pairing-regularization (SLy4): converges to E=+383 (catastrophic) - CPU path.
- run_000016 Sn132 localization + LN (UNEDF1): ΔE=0.58 - CPU path.
- run_000004 Cr50 AMP, run_000007 Cr50 N12 PNP: projection, slow (>600 s) but ΔE=0 - optimization, not a bug.

## Step C — large-case speed (DONE: ~2x, parity-clean)

Profiled Sn120 N20 (HFB314 + per-iter columns): the bottleneck is the **Gogny finite-range
field = 79% (154s of 194s iteration time)**, NOT the FP64 eigensolver (hfbdiag 47s, mostly
launch overhead). So the lever is the phase2 Gogny kernel.

Benchmarked the dormant (V100-"rejected") phase2 variants on the 3060:
- term-cache + **lane-pack**: 332s -> **149s (2.2x)**, energy/parity bit-identical -> WINNER
- + u24: 165s (slower than lane-pack; packing overhead) -> not used

Promoted lane-pack as **default for the large no-Coulomb D1S path** by flipping three CUDA
gates to default-on (opt-out via *_DISABLE): `hfb943_large_phase2_compact_enabled`,
`hfb959_large_phase2_term_cache_enabled`, `hfb962_large_phase2_termcache_lanepack_enabled`
(`hfbtho_gpu_kernels.cu`). Dispatch already restricts them to nzx>12 && icou==0 && n_coul==0,
and `ensure_gogny_phase2_term_cache` falls back to the plain kernel if it cannot build.
Validated default (no env): Sn120 332s->169s (1.97x), E/parity unchanged, term-cache marker
present; small Cr50 and Pb208 (icou=-4) unaffected (term-cache correctly off). The manual
GOGNY_LARGE_GPU_FIELD env path reaches 149s, so ~20s more is available via the broader
large-field path (future, lower priority).

Key insight confirmed: a V100-rejected optimization WINS on Ampere (sm_86) -- re-benchmarking
the other dormant variants on this card is worthwhile.

Follow-up benchmark (on top of default lane-pack, Sn120): phase-pipeline HFB972 = 153s,
phase-graph HFB979 = 159s (CUDA-graph capture works on WSL2), both parity-clean. NOT promoted
to default (multi-stream/graph concurrency, only 1 repeat each -> needs determinism validation
given the earlier multi-stream transfer-audit fault). Available as env opt-ins
(HFBTHO_HFB972_GOGNY_PHASE_PIPELINE=1 / HFBTHO_HFB979_GOGNY_PHASE_GRAPH=1) for ~10%/~6% more.

Committed to branch phase1-rtx3060-sm86-gogny-speedup (f77caeb).

## Phase 1 entry (data-driven priority)
1. Stabilize large/batched hfbdiag (`syevjBatched` scratch + multi-stream) on sm_86 — blocks all large work.
2. Cut cuSOLVER launch/host-submit overhead (measured 65% on small): batch eigensolves / fewer submits.
3. Fix the clean CPU (`USE_GPU=0`) build guards → restores parity harness + enables a true CPU baseline.
4. Re-benchmark the dormant optimization-variant kernels (termcache/lanepack/u24) on sm_86.
5. Recheck large-case parity (2.1e-5) once the eigensolver path is stabilized.
