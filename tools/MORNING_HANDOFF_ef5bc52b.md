# Morning handoff — autonomous Phase 1-4 session (RTX 3060 / sm_86)

## ⚠️ READ FIRST: a PARALLEL session was running on this repo
A second autonomous session (scratchpad `.../9712d4d8-.../`) was committing to the SAME branch
`phase1-rtx3060-sm86-gogny-speedup` and running `hfbtho_gpu` on the GPU concurrently. Evidence:
commit `53c176a` ("Phase 3.1 promote Gogny phase-pipeline", 05:24) is a DUPLICATE of my `84840f9`
("Phase 3.1 promote pipeline", 04:33) — I did not make it. This is a work-loss/race hazard.

**Your safe, validated result is preserved on isolated refs (immutable — the other session can't
touch them):**
- tag  `phase1-3060-validated-ef5bc52b`  -> commit `422bfa8`
- branch `phase1-3060-final-ef5bc52b`     -> commit `422bfa8`  (this file is committed here)

Recommendation: work from `phase1-3060-final-ef5bc52b`. Reconcile/kill the other session before
resuming (check `pgrep -af 9712d4d8`), and do NOT run two agents on one working tree again.

## What was accomplished (all validated vs golden `data/outputs/reference_extracted`)
**Phase 1 — COMPLETE:**
- Makefile targets sm_86 natively (RTX 3060); parameterized `GPU_ARCH`.
- Fixed `<Jx^2>=0` on the large-D1S GPU path (device jx reduction when rk/ak resident).
- **~2.12x large-case speedup**: promoted the Gogny phase2 term-cache + lane-pack + pipeline
  (HFB943/959/962/972 `*_large_*` gates default-on for large no-Coulomb D1S). Sn120 N20 332s -> 156s.
- Full 16-case golden regression: **11 EXACT (0 regressions)**, Pb208 icou=-4 1.4e-10, Dy152 exact,
  Sn120 156s. 2 WRONG = pre-existing Skyrme CPU-path bugs (out of scope); 2 TIMEOUT = projection slowness.

**Phase 2 — localized, deferred (deep):** CPU `USE_GPU=0` build is correct for Skyrme but the CPU
Gogny finite-range CONTRACTION is buggy (iter-1 fields wrong by different factors: GAMMA_DIR x0.67,
GAMMA_EXC x0.28, DELTA_DIR x11.6 vs GPU). Added debug tool `HFBTHO_DEBUG_GOGNY_SUMS`. Not a single
sign/factor -> needs term-by-term compare vs GPU `k_phase2_gamma` (gogny.f90:1135-1685). Golden is
the Gogny oracle meanwhile.

**Phase 3 — speed DONE:** profiling showed the Gogny FIELD (not the FP64 eigensolver) was the
bottleneck (79% -> now 55% after 3x speedup). hfbdiag is already RTX-3060-tuned (16 streams/queue-all).

**Phase 4 — plan written (`tools/PHASE4_IMPLEMENTATION_PLAN.md`); 4e attempted:** GPU binary already
produces CORRECT results for all 16 modes (via runtime CPU fallback), so Phase 4 = GPU-ACCELERATE them.
4e (constraints, opt-in) CRASHED (illegal mem access kernels.cu:317) — gate-lift insufficient, needs
device-array setup for the constrained case; reverted (default Dy152 stays exact). Other axes are
oracle-blocked (no golden + rotted CPU) or multi-day.

## Commits on branch phase1-3060-final-ef5bc52b (all authored HFBTHO Reconciliation + Claude)
d47680a Phase 1 (sm_86, jx2, lane-pack) | 84840f9 Phase 3.1 pipeline | 625e201 Phase 3.2+Phase4 plan
| aafcbc9 validated binary+regression | 2819a26 Phase 2 tool+finding | (53c176a = parallel session's
dup, harmless) | 422bfa8 finalize.

## Recommended next (priority)
1. Reconcile/terminate the parallel session; adopt branch `phase1-3060-final-ef5bc52b`.
2. Phase 2 CPU-Gogny contraction fix (unblocks oracles for 4a/4b/4c/4d + restores parity harness).
3. Phase 4e device setup for constrained (fix kernels.cu:317), validate Dy152.
4. Optional broad speed: CUDA-graph the hfbdiag submission (biggest remaining lever; HFB979 proved graphs work on WSL2).
5. For real performance, a true-FP64 GPU (V100/A100) — the 3060's 1:64 FP64 caps single-solve speedup.

## Key artifacts
tools/AUTONOMOUS_PLAN_P2-P4.md (running log), tools/PHASE4_IMPLEMENTATION_PLAN.md,
tools/phase0_results.md, tools/golden_regression16.sh, tools/regression16_results_confirmed.tsv.
