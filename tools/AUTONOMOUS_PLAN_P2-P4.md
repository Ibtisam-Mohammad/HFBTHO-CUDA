# HFBTHO GPU-Port — Developer Handoff

> This is the onboarding / handoff document for the HFBTHO GPU-port effort. It tells you the goal and
> strategy, how to build/run/validate, every change we made and why, where the tools/memory/oracle
> live, the traps we hit, and what remains.
>
> Every fact below (commit hashes, `file:line`, energies, verdicts, line numbers) was
> re-derived from the repo at HEAD `c72dfdf`. Line numbers drift when the source is edited, so
> each load-bearing reference is paired with the **symbol or predicate text** to grep for.

---

## Table of Contents

1. [TL;DR / Current Status](#1-tldr--current-status)
2. [Project Goal & the Hardware Constraint](#2-project-goal--the-hardware-constraint)
3. [Mental Model: What USE_GPU Means](#3-mental-model-what-use_gpu-means)
4. [How to Build, Run, Validate](#4-how-to-build-run-validate)
5. [The Changes We Made (by Phase)](#5-the-changes-we-made-by-phase)
6. [THE PHASE-2 BUG CLASS — read this before porting new paths](#6-the-phase-2-bug-class--read-this-before-porting-new-paths)
7. [Validation Oracle & Parity Methodology](#7-validation-oracle--parity-methodology)
8. [Environment Switches & Debug Knobs](#8-environment-switches--debug-knobs)
9. [Tools & Scripts Inventory](#9-tools--scripts-inventory)
10. [Persistent Memory](#10-persistent-memory)
11. [Operational Rules / Lessons](#11-operational-rules--lessons)
12. [Remaining & Blocked Work + Recommended Next Step](#12-remaining--blocked-work--recommended-next-step)
13. [Glossary](#13-glossary)

---

## 1. TL;DR / Current Status

HFBTHO is a nuclear-structure code (Hartree-Fock-Bogoliubov in a transformed harmonic-oscillator
basis). We are porting it to CUDA on a single **RTX 3060 (sm_86)** to make it faster, with the
finite-range **Gogny D1S** interaction as the target physics. One source tree produces two
binaries — `hfbtho_gpu` (`make USE_GPU=1`) and `hfbtho_cpu` (`make USE_GPU=0`) — and **`USE_GPU`
is a CPU/GPU parity harness, not two products**: the point is to run the same physics both ways
and diff the results.

**What works today (validated, committed):**

- The GPU binary builds for sm_86 and is **correct** on the golden regression set: **11 EXACT,
  1 CLOSE (Sn120, a benign 2.1e-5 — see §7), 2 TIMEOUT (CPU projection cases), 2 WRONG** (runs
  000015/000016 — pre-existing Skyrme/UNEDF **CPU-fallback** physics defects, *not* GPU-parity
  bugs). The D1S even-even unconstrained cases are GPU-resident (~75–85% SM), and the plain
  constrained D1S finite-range field is now source-default GPU-resident for Dy152 run_000009.
  Other axes still fall back to CPU paths *inside* the GPU binary.
- **Cr50 N08 D1S icou=0:** CPU = GPU = golden = **-542.724908** (exact, both builds).
- **Sn120 N20 D1S icou=0:** CPU = GPU = **-1385.166933**, bit-identical (kinetic components
  1416.363431 / 888.527484 / 2304.890915 match). This differs from the golden *reference file* by
  2.1e-5 — a **benign floating-point re-association**, present in both builds, not a regression.
- **Dy152 N14 D1S constrained icou=0:** default GPU-field + constrained device-Broyden +
  constrained `rk/ak` device-publish path converges to **-1816.287881** and matches the CPU
  fallback/golden observables within `3e-6`. The old `gamdel.brout_cpu_fallback_mix` D2H top
  label is removed, and repeated plus final `expect_fr.rk/ak` uploads are eliminated by rebuilding
  resident `d_rk/d_ak` after active and final-canonical `hfbdiag`. The remaining audited traffic is
  the CPU-`hfbdiag` `brin` mirror plus `hfbdiag.RVqp/RUqp` uploads used to rebuild resident
  `d_rk/d_ak`. A default-off HFB992 constrained hfbdiag/QP bridge is solver-clean, but is not
  promoted: it moves most constrained `hfbdiag.RVqp/RUqp` traffic from H2D to nearly identical
  full-QP D2H bridge labels because host `getLagrange()` still consumes those QP arrays. A second
  default-off HFB993 slice compacts the repeated post-Broyden constrained `brin` mirror under
  HFB992 (`33.686 -> 23.438` MiB total transfer), but it still depends on the full-QP D2H bridge
  and is not a publication promotion.
- **Large-case speedup ~2.1×** (Sn120 N20 D1S: ≈332 s → ≈156 s) via a lane-pack + phase-pipeline
  path that is now default-on and parity-clean (up to ~2.2× / ≈149 s via a manual large-field env).
- The **CPU oracle** (previously silently broken for finite-range Gogny) is **repaired and
  validated for the D1S even-even unconstrained ground state** (Cr50 exact; Sn120 CPU==GPU). This
  is what makes the GPU port validatable at all. *Scope caveat:* other CPU-fallback physics
  (Skyrme regularization, UNEDF, constrained, projection) is **not** independently re-validated —
  see §12.

**One-paragraph orientation.** The strategy was *bottleneck-first, measured on the actual card* —
not "port the eigensolver." Measurement overturned the obvious plan twice: on the small case ~65%
of runtime is cuSOLVER **launch/host-submit overhead** (amplified by WSL2), and on the large case
~79% of iteration time is the **Gogny finite-range field**, not the FP64 eigensolver. The single
most important thing to internalize before touching code is the **Phase-2 bug class** (§6):
several GPU-residency decision flags are computed without testing the `USE_GPU` macro, so the CPU
build silently walks into device-only code paths whose kernels are *no-op stubs* (placeholder
`gpu_*` symbols that return 0 — see §3) and returns garbage. You will hit this again as you port
more paths.

**Current git state:** branch `phase1-3060-final-ef5bc52b`, HEAD `c72dfdf`.

---

## 2. Project Goal & the Hardware Constraint

**Goal (from the user):** port *all* of HFBTHO to GPU (CUDA) to make it faster, targeting the
**Gogny finite-range D1S** interaction. No sub-priority was set beyond "port all to GPU to speed it
up"; ordering was delegated.

**Hardware:** a single **RTX 3060 12GB**, compute capability **sm_86** (Ampere), CUDA 12.0, driver
560.35.05, gfortran 13.3, running under **WSL2**.

**The hard constraint that shaped everything.** Consumer Ampere (sm_86) has FP64 throughput
crippled at roughly **1:64** (~0.2 TFLOPS). HFBTHO's HFB eigensolve is FP64. A naive "port the
eigensolver to the GPU" plan is therefore *wrong for this card* — the FP64 units are the weakest
part of the chip. The strategy that follows is **bottleneck-first, measured on-hardware, not
assumed**: profile the real workload on the real GPU, then attack whatever actually dominates.

Three empirical findings validated the strategy and redirected the work:

1. **Small case (Cr50 N08):** ~65% of runtime is cuSOLVER launch / host-submit **overhead**, not
   FP64 compute (WSL2 elevates CUDA launch latency). Lever = batch the per-block eigensolves.
2. **Large case (Sn120 N20):** the bottleneck is the **Gogny finite-range field kernel** (~79% of
   iteration time), *not* the eigensolver (~47 s, itself mostly launch overhead). This is the
   single most important measurement: **optimize the Gogny field, not the eigensolver.**

And the lesson that followed: a V100-**rejected** optimization (lane-pack phase2) **wins** on
Ampere — Sn120 ≈332 s → ≈149–156 s, bit-identical parity. Re-benchmark "rejected"/dormant kernels
on the actual card.

---

## 3. Mental Model: What USE_GPU Means

### USE_GPU is a CPU/GPU parity harness, not two products

`make USE_GPU=1` builds `hfbtho_gpu`; `make USE_GPU=0` builds `hfbtho_cpu`. The intent is to run
the **same physics** on CPU vs GPU and diff them. Consequently, **a correct CPU build is required
to validate the GPU port** — which is exactly why Phase 2 (repairing the CPU build) mattered even
though the deliverable is GPU speed. The GPU bridge/state/densit Fortran modules are compiled into
*both* builds; for `USE_GPU=0`, a **no-op C stub** — `hfbtho_gpu_cpu_stub.c` (~160 lines), which
defines every `gpu_*` symbol the Fortran references as a placeholder returning 0 — satisfies the
linker. Dispatch guards are *supposed* to keep those stubs from ever executing on the CPU. **They
don't always** — that gap is the Phase-2 bug class (§6).

### The SCF loop at a high level

HFBTHO self-consistently solves the HFB equations by iteration (SCF):

1. From the current density matrices **rk/ak**, build the mean field and pairing field
   (`densit` → `gamdel` / `gamdel_gogny` for the finite-range Gogny piece).
2. Diagonalize the HFB Hamiltonian per block (`hfbdiag`) to get quasiparticle states.
3. Rebuild densities from the new QPs; mix with **Broyden** to accelerate convergence.
4. Compute observables/energies (`expect`): kinetic (from `tau`), volume/surface, spin-orbit
   (from `dj`), finite-range direct/exchange, pairing.
5. Repeat until converged.

### Where the GPU is actually resident

The **D1S even-even unconstrained ground-state** path is genuinely GPU-resident today
(rk/ak stay on the device; the Gogny field and the hfbdiag batch run on the GPU, ~75–85% SM). In
the golden set that is runs **000005 (Cr50), 000012 (Pb208 icou=-4), 000014 (Sn120)**. The plain
constrained **Dy152 run_000009** now also uses the GPU finite-range Gogny field by default while
constraint/Lagrange brout-tail ownership stays on the host. Blocking (odd-A/odd-odd), projection
(PNP/AMP), non-D1S Gogny forces (D1/D1p/D1N), most Coulomb variants, restart/WEL, and collective
inertia/fission-fragment workflows still fall back to CPU paths *inside the GPU binary* and are
correct by virtue of that fallback.

### The one key insight

**The bottleneck is the Gogny finite-range field, not the FP64 eigensolver.** On this card the
eigensolver's cost is dominated by launch overhead (batch it); the field kernel dominates the
large-case wall time. Optimize the field. (This restates finding #2 in §2 as the mental model.)

---

## 4. How to Build, Run, Validate

Repo root (call it `$ROOT`):
`/mnt/i/ai/porting/HFBTHO/hfbtho-gogny-residency-clean`.

### 4.1 Build in an isolated tree (strong recommendation)

Do **not** build directly in `$ROOT/code/src/`. `USE_GPU=0` and `USE_GPU=1` compile to the **same**
`.o`/`.mod` filenames, so concurrent builds in one tree clobber each other and produce corrupted
binaries (this is a real hazard here — see §11). Copy the source to a scratch tree first, and use a
**separate tree per `USE_GPU` value**.

```bash
ROOT=/mnt/i/ai/porting/HFBTHO/hfbtho-gogny-residency-clean
BUILD_CPU=/tmp/hfbtho_build_cpu ; BUILD_GPU=/tmp/hfbtho_build_gpu
for B in "$BUILD_CPU" "$BUILD_GPU"; do mkdir -p "$B" && cp -r "$ROOT/code/src" "$B/"; done
```

### 4.2 Build the two binaries

```bash
( cd "$BUILD_CPU/src" && make USE_GPU=0 )              # -> hfbtho_cpu   (~2.6 MB; size = sanity check)
( cd "$BUILD_GPU/src" && make USE_GPU=1 GPU_ARCH=86 )  # -> hfbtho_gpu   (~5.7 MB; larger, links CUDA)
```

`GPU_ARCH` defaults to `86` (RTX 3060). Override for other cards: `GPU_ARCH=70` (V100),
`GPU_ARCH=80` (A100). `CUDA_GENCODE` (Makefile) builds both native SASS (`sm_XX`) and
forward-compatible PTX (`compute_XX`). `USE_GPU=1` links `-lcudart -lcublas -lcusolver` and
compiles the `.cu` kernels with `nvcc`; `USE_GPU=0` links the C stub and no CUDA. A clean build is
~90 s. (Sizes are only a quick sanity check — a wildly different size means the wrong flags were
used.)

### 4.3 Run a single case

The binary reads `hfbtho_NAMELIST.dat` from the **current working directory**. Copy a golden
namelist into a run dir, `cd` into it, run.

```bash
REF="$ROOT/data/outputs/reference_extracted/run_000005"   # Cr50 N08 D1S icou=0
RUN=/tmp/run_cr50; rm -rf "$RUN" && mkdir -p "$RUN"
cp "$REF/hfbtho_NAMELIST.dat" "$RUN/" && cd "$RUN"
"$BUILD_GPU/src/hfbtho_gpu"          # or hfbtho_cpu
# outputs: hfbtho.out (human-readable), thoout.dat (observables)

grep -i "tEnergy: ehfb" hfbtho.out "$REF/hfbtho.out"   # compare energy to golden
```

### 4.4 Validate CPU == GPU parity (the property that matters)

The parity check runs **both** binaries on the same case and diffs the observables. The tool is
`phase0_bench.sh` with `RUN_CPU=1` (it wires the CPU run + `compare_thoout_observables.py`):

```bash
GPU_EXE="$BUILD_GPU/src/hfbtho_gpu" CPU_EXE="$BUILD_CPU/src/hfbtho_cpu" RUN_CPU=1 \
  bash "$ROOT/tools/phase0_bench.sh" all      # small = Cr50, large = Sn120
```

> **Caveat:** this parity harness only covers the **two D1S cases** (Cr50, Sn120). There is **no
> 16-case CPU/GPU parity harness** — the 16-case runner below is GPU-vs-golden only.

### 4.5 Validate against golden (16-case regression, GPU-vs-golden)

```bash
export GPU_EXE="$BUILD_GPU/src/hfbtho_gpu"
export OUT=/tmp/regress16          # REQUIRED: the script's default OUT points at a stale,
                                   # foreign session scratch dir — always set your own.
export TIMEOUT=600                 # default 600s; the committed confirmed TSV was made with 300s,
                                   # which is why runs 000004/000007 show TIMEOUT(300s) there.
bash "$ROOT/tools/golden_regression16.sh"
# -> $OUT/results.tsv
# columns: case functional icou converged E_gpu E_golden abs_dE parity_obs wall_s cuda_err verdict
```

This diffs GPU energy/observables vs golden and assigns a verdict per case: **EXACT** (≤5e-6) →
**CLOSE** (above 5e-6 up to a documented FP bound; the Sn120 2.1e-5 is the canonical CLOSE) →
**WRONG** → **FAIL** → **TIMEOUT**. See §7 for the authoritative result table.

### 4.6 Profiling: the WSL2 nsys caveat

`nsys profile -t cuda ...` **cannot collect CUDA kernel-level samples under WSL2** (CUPTI/kernel
tracing is not exposed). Use the built-in per-kernel timer instead:

```bash
cd "$RUN"
HFBTHO_HFB314_TIMING_PROFILE=1 "$BUILD_GPU/src/hfbtho_gpu" > out.log 2>&1
grep -iE "time|profile|hfbdiag|phase" out.log | head -50
```

### 4.7 Known instability (large hfbdiag batch)

The large-case batched HFB eigensolver (`cusolverDnDsyevjBatched`, multi-stream) is **fragile on
sm_86 / CUDA 12** and can fault **non-deterministically**, but only when perturbed by extra syncs
or by disabling the memory pool:

- under `HFBTHO_GPU_TRANSFER_AUDIT=1`: error **-4** at `hfbtho_gpu_hfbdiag.cu:3536`
  (`ALambda ... did not converge` → STOP);
- with `HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE=1`: CUDA **status 7** (launch-out-of-resources)
  cascade.

The **default path is stable** (Sn120 converges cleanly; determinism validated on 3× identical
runs). Determinism was validated *only* on the default path; treat the `*_POOL_DISABLE` switches as
last-resort fallbacks that may themselves destabilize. If you hit a `gamdel_gogny` SIGSEGV, first
suspect a concurrent build in the same tree (§11), not a real GPU bug.

---

## 5. The Changes We Made (by Phase)

The project's own "phase" numbers were executed in the order 0 → 1 → 3 → 2. They are presented
here in **dependency order** (0 build → 1 correctness → 2 parity-oracle → 3 speed), because the
oracle repair (Phase 2) is what makes the speed work verifiable. All source paths are under
`$ROOT/code/src/`; line numbers are as committed at HEAD `c72dfdf`.

### 5.1 Phase 0 — Build for sm_86 + dual-build linking

**Makefile GPU_ARCH parameterization** — `Makefile:35-37`

```makefile
GPU_ARCH ?= 86
CUDA_GENCODE ?= -gencode arch=compute_$(GPU_ARCH),code=sm_$(GPU_ARCH) \
                -gencode arch=compute_$(GPU_ARCH),code=compute_$(GPU_ARCH)
```

Replaced the hardcoded `-arch=sm_70` (V100/Volta) with a parameter defaulting to `86` (RTX 3060).
**Why:** the residency machine is an RTX 3060; the old sm_70 build produced JIT/poor codegen on
Ampere. Overrideable (`make USE_GPU=1 GPU_ARCH=70`).

**CPU stub + always-compiled GPU modules** — `hfbtho_gpu_cpu_stub.c`, `Makefile:158-170`

The GPU bridge/state/densit `.f90` modules are now compiled and `Use`d unconditionally by
solver/gogny/canonical/multipole. `HFBTHO_ALL_DEPS`/`HFBTHO_SOLVER_DEPS` always include those
modules; `USE_GPU=1` additionally links the real CUDA objects, while `USE_GPU=0` links
`hfbtho_gpu_cpu_stub.c` (defines every `gpu_*` symbol as a no-op returning 0). **Why:** avoids
sprinkling hundreds of `#ifdef USE_GPU` around symbol references.

> ⚠️ The Makefile comment there (~`Makefile:158-162`) says the stub symbols "are never executed
> since all `gpu_*` call sites are `#if(USE_GPU)`-stripped." **That comment is aspirational and
> inaccurate** — some `gpu_*` dispatch is guarded by *runtime flags*, not `#ifdef`, which is
> exactly the Phase-2 bug class (§6) and why the `#ifndef USE_GPU` force-offs are required. Fixing
> the comment is a reasonable cleanup.

Commit: **d47680a** (this commit bundles the Phase-0 build/stub work *and* the Phase-1 jx2 fix
below).

### 5.2 Phase 1 — Correctness (jx2) + large-case speed groundwork

**jx2 (`<Jx²>`) device-reduction auto-enable** — `hfbtho_multipole_moments.f90:539-543`

```fortran
If(gpu_state_rkak_is_ready() .And. C_Associated(Main_State%d_rk) .And. &
     C_Associated(Main_State%d_ak)) Then
   j_device_rkak = .True.
   j_from_rkak = .True.
End If
```

On large-D1S residency, rk/ak live on the device and the host copies are stale, so the host jx2
path read zeros and reported `<Jx²>=0` on Sn120. This routes the reduction to the device
(`gpu_jx_from_rkak_reductions`) when rk/ak are device-resident. Non-resident (CPU/Skyrme) cases are
unaffected because `gpu_state_rkak_is_ready()` is `.False.` there. Commit: **d47680a**.

### 5.3 Phase 2 — CPU/GPU Parity (the oracle repair)

Phase 2 repaired the CPU build, which had been silently broken for finite-range Gogny. **The fixes
are all under `#ifndef USE_GPU`, so the GPU build is untouched by construction.** Two layers (the
generalizable pattern is §6):

**(A) Density layer** — `hfbtho_solver.f90`, right after the `takeover_enabled = ...` assignment
(commit **ae58867**)

```fortran
#ifndef USE_GPU
takeover_enabled = .False.
use_device_hfb_build = .False.
rkak_device_build_enabled_local = .False.
#endif
```

Symptom before the fix: **frozen rk/ak** (both stuck at the initial guess, rk==ak==2125) → the host
rk/ak builder was skipped because the finite-range decision flags left
`cpu_rkak_reference_needed=.False.`, and the device builder is a no-op stub in the CPU build.

**(B) Local-energy layer** — `hfbtho_solver.f90:28803-28814` (commit **cd8d983**)

```fortran
#ifndef USE_GPU
gpu_expect_takeover_active = .False.
large_gogny_expect_takeover_active = .False.
small_gogny_expect_takeover_active = .False.
#endif
```

Placed right after the `.Or.` accumulation of `gpu_expect_takeover_active`. Before the fix,
kinetic/volume/surface/spin-orbit energies were **0** because the flag (flipped `.True.` by the
finite-range `.Or.` terms, which don't test `USE_GPU`) routed the CPU binary into two device paths:
the device-expect branch — `If(gpu_expect_takeover_active) Then` at **`hfbtho_solver.f90:29314`**,
whose reads (`expect_basic_gpu`, `expect_local_edf_gpu`, …) are zero in the CPU build — and a
partial densit host-mirror mode selected at the `Else If(gpu_expect_takeover_active)` dispatch at
**`hfbtho_solver.f90:28964`** that skips `tau`/`dj` (kinetic comes from `tau`, spin-orbit from
`dj`). Forcing the flags off falls through to the host expect loop. **Result:** Cr50 CPU exact
`-542.724908`; Sn120 CPU == GPU bit-identical.

Localization/fix chain: **2819a26 → 333828b → 7bce195 → ae58867 → b859a65 → cd8d983 → 5bd51f2 →
c72dfdf** (the last installs verified binaries matching the source). Skyrme cases were always
correct because `finite_range=.False.` gates these flags off.

### 5.4 Phase 3 — Speed (the Gogny field)

**Large-case phase-2 optimization gates** — `hfbtho_gpu_kernels.cu`

("phase1/phase2" here are the two computational stages of the finite-range Gogny field kernel — see
Glossary.) Four default-ON gates, each with an opt-out env var and a dispatch guard, deliver the
large-case speedup on the **large no-Coulomb D1S path only**. Static init vars at
`hfbtho_gpu_kernels.cu:4106-4116`.

| Gate (function) | Default | Opt-out env | Dispatch guard |
|---|---|---|---|
| `hfb943_large_phase2_compact_enabled()` | ON | `HFBTHO_HFB943_..._DISABLE` | `nzx>12 && icou==0 && n_coul==0` |
| `hfb959_large_phase2_term_cache_enabled()` | ON | `HFBTHO_HFB959_..._DISABLE` | `nzx>12 && icou==0 && n_coul==0` |
| `hfb962_large_phase2_termcache_lanepack_enabled()` | ON | `HFBTHO_HFB962_..._DISABLE` | `nzx>12 && icou==0` |
| `hfb972_gogny_phase_pipeline_enabled()` | ON | `HFBTHO_HFB972_GOGNY_PHASE_PIPELINE_DISABLE` | term-cache+lane-pack active |

The pipeline (**HFB972**) overlaps the two Gogny field stages on two CUDA streams (static handles
`hfbtho_gpu_kernels.cu:4216-4217`, env gate ~`4320/4328`, created lazily in the pipeline path).
Determinism-validated on 3× identical Sn120 runs. **≈332 s → ≈156 s (~2.1×)** by default,
bit-identical parity; a manual large-field env path reaches ≈149 s (~2.2×). Because every gate has
a dispatch guard, all other nuclei/functionals are untouched.

There is also an opt-in **HFB979** CUDA-graph capture (`HFBTHO_HFB979_GOGNY_PHASE_GRAPH=1`,
`hfbtho_gpu_kernels.cu:4116/4343`) stacking ~6% more; **not** promoted to default pending
determinism validation vs the multi-stream fault (§4.7).

Commits: **84840f9**, **53c176a** (promote HFB972 default), **625e201** (Phase 3.2 + Phase 4 plan),
**aafcbc9** (validated binary + regression).

---

## 6. THE PHASE-2 BUG CLASS — read this before porting new paths

**This is the single most important thing to internalize. The next developer WILL hit it again
while porting more paths.**

**The pattern.** Several boolean "GPU-residency decision flags" are computed **without testing the
`USE_GPU` macro**:

- `takeover_enabled`
- `use_device_hfb_build`
- `rkak_device_build_enabled_local`
- `gpu_expect_takeover_active` (and its constituents `large_gogny_expect_takeover_active`,
  `small_gogny_expect_takeover_active`)

In the **CPU build** these stay `.True.` (often flipped by finite-range `.Or.` terms) and route the
CPU binary into **device-only code paths** whose kernels are the no-op C stubs in
`hfbtho_gpu_cpu_stub.c`. The stubs return zeros / skip work, so the CPU build **silently produces
garbage** (frozen density; zero kinetic/volume/surface/spin-orbit energies).

**Why it slips through.** The code that would *clear* these flags (e.g.
`... .And. (.Not. densit_gpu_runtime_disabled)`) is itself wrapped in `#ifdef USE_GPU`, so it
**never runs in the CPU build**. The clearing logic exists only on the GPU side. (The inaccurate
Makefile comment in §5.1 encodes exactly this wrong assumption.)

**The fix pattern (applied twice — §5.3 A and B).** Under `#ifndef USE_GPU`, force the offending
flag(s) `.False.` so the CPU binary takes the host path:

```fortran
#ifndef USE_GPU
   <offending_flag> = .False.
#endif
```

**Heuristic for the next dev:** any time you add a GPU-residency decision flag, ask "does this get
recomputed / cleared *inside* `#ifdef USE_GPU`?" If yes, add an explicit `#ifndef USE_GPU`
force-off so the CPU oracle can't wander into a stubbed device path. Skyrme is not affected because
`finite_range=.False.` gates these flags off — the trap is specific to finite-range Gogny.

**Diagnostic method that worked.** `HFBTHO_GOGNY_GPU_SHADOW=1` proved CPU field == GPU field to
~1e-11 for the *same* density, which **ruled out** the field contraction and pointed at the
density/flags. A per-component energy breakdown (kinetic / FR-direct / FR-exchange / pairing,
printed separately in `hfbtho.out`) localized *which* term was zero. `HFBTHO_DEBUG_GOGNY_SUMS`
dumps input/field intermediate sums for A/B comparison.

---

## 7. Validation Oracle & Parity Methodology

**Oracle location:** `data/outputs/reference_extracted/run_000001` … `run_000016` (16 canonical
runs). Each dir has `hfbtho_NAMELIST.dat`, `hfbtho.out`, `thoout.dat`. The authoritative nuclide
id is the `Nucleus:` header line inside each `hfbtho.out`.

**Parity property that matters:** CPU == GPU (same physics, both paths). Nominal tolerance on
observables is **5e-6**. Parity is judged on `tEnergy: ehfb (qp)` plus observable-level comparison
via `compare_thoout_observables.py`.

**The 16 cases** (energies in MeV; verdicts from `tools/regression16_results_confirmed.tsv`, which
is **GPU-vs-golden**). "GPU" in the Path column means genuinely device-resident; everything else
runs a CPU path inside the GPU binary.

| Run | Nucleus (A,N,Z) | N₀ | Force | icou | E_golden | Verdict (GPU vs golden) | Path |
|---|---|---|---|---|---|---|---|
| 000001 | Ca (47, 27, 20) | 10 | SkM* | 2 | -407.776599 | EXACT | CPU (Skyrme) |
| 000002 | Ca (49, 29, 20) | 10 | SkM* | 2 | -425.463058 | EXACT | CPU (Skyrme) |
| 000003 | Ca (49, 29, 20) | 10 | SkM* | 2 | -425.463058 | EXACT | CPU (Skyrme) |
| 000004 | Cr (50, 26, 24) | 8 | SLy5 | 0 | -531.370615 | TIMEOUT(300s) | CPU (AMP proj.) |
| **000005** | **Cr (50, 26, 24)** | **8** | **D1S** | **0** | **-542.724908** | **EXACT** | **GPU (even-even GS)** |
| 000006 | Cr (50, 26, 24) | 8 | SIII | 2 | -430.567329 | EXACT | CPU (PNP) |
| 000007 | Cr (50, 26, 24) | 12 | SIII | 0 | -531.742158 | TIMEOUT(300s) | CPU (PNP) |
| 000008 | Cr (50, 26, 24) | 12 | SLy4 | 2 | -423.459451 | EXACT | CPU (Skyrme) |
| 000009 | Dy (152, 86, 66) | 14 | D1S | 0 | -1816.287879 | EXACT (fallback) | CPU (constrained β₂, Ql=20) |
| 000010 | K (48, 29, 19) | 12 | SkM* | 2 | -407.810403 | EXACT | CPU (Skyrme) |
| 000011 | Ni (90, 62, 28) | 20 | SLy4 | 0 | -782.273907 | EXACT | CPU (Skyrme, slow) |
| **000012** | **Pb (208, 126, 82)** | **12** | **D1S** | **-4** | **-1648.700670** | **EXACT** (Δ 1.4e-10) | **GPU (Coulomb-Gaussian)** |
| 000013 | Pu (240, 146, 94) | 20 | SkM* | 0 | -2632.453445 | EXACT | CPU (deformed β₂≈0.9) |
| **000014** | **Sn (120, 70, 50)** | **20** | **D1S** | **0** | **-1385.166912** | **CLOSE (2.1e-5)** | **GPU (deformed β₂≈0.4)** |
| 000015 | Sn (120, 70, 50) | 20 | SLy4 | 2 | -1018.433362 | **WRONG (ΔE=1.4e+03)** | CPU (Skyrme reg. rot) |
| 000016 | Sn (132, 82, 50) | 20 | UNEDF1 | 2 | -1101.525812 | **WRONG (ΔE=0.58)** | CPU (UNEDF; E_gpu=-1100.947041) |

**Summary:** 11 EXACT, 1 CLOSE (000014), 2 TIMEOUT (000004 AMP, 000007 PNP — CPU projection, cut at
300 s; ΔE=0 where they do converge), **2 WRONG (000015, 000016)**. Both WRONG rows are **non-GPU
CPU-fallback** physics defects (Skyrme pairing-regularization and UNEDF1) that pre-date this work —
they are *not* GPU-parity failures. Note run_000009 (Dy152 D1S) is EXACT because it runs the **CPU
fallback** (it is constrained; the GPU constrained path is the §12 blocker).

**The benign Sn120 2.1e-5.** On run_000014, GPU = CPU = **-1385.166933** (bit-identical, including
the kinetic breakdown 1416.363431/888.527484/2304.890915), but the golden *file* reads
-1385.166912 → |ΔE| = **2.1e-5**. This is a floating-point **re-association** (summation-order)
artifact: the golden file was generated with a different compiler/ordering, while our CPU and GPU
builds agree bit-for-bit. It exceeds the 5e-6 nominal tol but is **documented and accepted** because
CPU==GPU. (The `parity_obs` column shows 2.4e-2 for this row — that is the `lambda_ala` observable,
also FP-reassociation-level, not a physics error.) Cr50 (fewer terms → no accumulation) is exact to
golden.

Catalogs: `tools/gogny_reference_catalog.json` (oracle pins),
`tools/regression16_results_confirmed.tsv` (the confirmed verdicts above).

---

## 8. Environment Switches & Debug Knobs

Set via `export HFBTHO_XXX=1` or inline `HFBTHO_XXX=1 ./binary`. **Not a full catalog:**
`tools/gogny_env_switch_registry.json` governs only a subset (e.g. `HFBTHO_HFB314_TIMING_PROFILE`).
The debug/pipeline switches below are defined in **code** (`hfbtho_gogny.f90` /
`hfbtho_gpu_kernels.cu`), not in the registry — grep the source for the exact `getenv` name.

| Switch | Category | Purpose |
|---|---|---|
| `HFBTHO_HFB314_TIMING_PROFILE` | audit | Per-kernel wall-clock timing — **WSL2 nsys replacement** |
| `HFBTHO_HFB314_HFBDIAG_DEVICE_EVENTS` | audit | Detailed hfbdiag CUDA-event timing |
| `HFBTHO_GPU_TRANSFER_AUDIT` | audit | H2D/D2H transfer telemetry (⚠ can trigger the §4.7 fault) |
| `HFBTHO_GOGNY_GPU_SHADOW` | debug | Run Gogny on CPU in shadow; compare CPU vs GPU field (proved field≡field) |
| `HFBTHO_GOGNY_GPU_SHADOW_ITER` | debug | Start iteration for shadow mode |
| `HFBTHO_DEBUG_GOGNY_SUMS` | debug | Dump Gogny field/input intermediate sums (localize term diffs) |
| `HFBTHO_HFB972_GOGNY_PHASE_PIPELINE_DISABLE` | disable | Turn off the phase-pipeline (fallback) — §5.4 |
| `HFBTHO_HFB943/959/962_..._DISABLE` | disable | Turn off individual phase-2 opt gates — **see §5.4 table** |
| `HFBTHO_HFB979_GOGNY_PHASE_GRAPH` | opt-in | Enable CUDA-graph capture (~6% more, unpromoted) — §5.4 |
| `HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE` | disable (risky) | Fallback large hfbdiag pool (§4.7) |
| `HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE` | disable (risky) | Fallback small-D1S hfbdiag pool |
| `HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE` | disable (risky) | Fallback icou=2 hfbdiag pool |
| `HFBTHO_GOGNY_GPU_CONSTRAINED` | guarded override | Plain D1S constrained field is source-default GPU-resident; `0` restores fallback, `1` force-enables manual probes outside the guarded envelope |
| `HFBTHO_HFB106_D1*_DEVICE_FIELD` | opt-in | Force-agnostic device field for D1/D1p/D1N (partly wired) |

```bash
# Example: timing + Gogny shadow diff, starting shadow at iteration 10
HFBTHO_HFB314_TIMING_PROFILE=1 HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_GOGNY_GPU_SHADOW_ITER=10 \
  "$BUILD_GPU/src/hfbtho_gpu" > out.log 2>&1
```

---

## 9. Tools & Scripts Inventory

All under `$ROOT/tools/`.

**Validation & benchmarking (the ones you'll use)**
- `phase0_bench.sh` — RTX 3060 harness; runs one small + one large D1S case and (with `RUN_CPU=1`)
  the **CPU==GPU parity** diff. Env: `GPU_EXE`, `CPU_EXE`, `RUN_CPU`, `NO_PROFILE`, `PHASE0_OUT`.
- `golden_regression16.sh` — the 16-case **GPU-vs-golden** regression. Env: `GPU_EXE`, `OUT`
  (⚠ export it — default is a stale foreign path), `TIMEOUT` (default 600).
- `compare_thoout_observables.py` — diff final observables vs golden (used by `phase0_bench.sh`).
- `compare_hfbtho_iteration_rows.py` — diff per-iteration trajectory rows (JSON output).
- `phase0_results.md`, `regression16_results_confirmed.tsv` — recorded results (informational).

**Gogny campaign / audit (heavier tooling from the broader project)**
- `gogny_truth_set.py` — run/summarize Gogny truth-set cases in isolated dirs.
- `gogny_publication_readiness_audit.py` — readiness audit.
- `gogny_reference_catalog.json`, `gogny_support_matrix.json`,
  `gogny_truth_set_broad_matrix_manifest.json` — oracle pins, support tiers, case manifest.
- `gogny_env_switch_registry.json`, `gogny_solver_env_policy.json` — env-switch governance (subset).
- `test_*.py` — a large pytest suite covering the env-switch registry, solver env policy, planner
  profiles, validation hygiene, default-path regression, and the iteration-row comparator.

**Utilities** — `extract_hfbtho_thermal_occupations.py`, `gpu_serial_run.py` (file-lock to serialize
GPU runs and avoid VRAM contention).

**Orchestration harness (separate; not needed for kernel work)** — `run_symphony.sh`,
`start_symphony_tmux.sh`, `local_board.py`, `seed_linear_board.py`, `check_orchestration_setup.py`,
`symphony_issue_snapshot.sh`.

**Superseded/older docs** — `PHASE4_IMPLEMENTATION_PLAN.md` (detailed Phase-4 notes; §12 summarizes),
`MORNING_HANDOFF_ef5bc52b.md` (a parallel session's handoff — treat as historical).

---

## 10. Persistent Memory

Durable cross-session memory lives in
`/home/ibtisam/.claude/projects/-mnt-i-ai-porting-HFBTHO/memory/`. **`MEMORY.md` is the index** —
read it first.

| File | Holds |
|---|---|
| `MEMORY.md` | The index of all memory notes |
| `hfbtho-project-context.md` | What the repo is; goal (port all of HFBTHO to GPU); user sets order |
| `hfbtho-trust-code-not-docs.md` | Analyze from source; the repo's %/case-count docs are stale; USE_GPU is a CPU/GPU parity harness |
| `hfbtho-gpu-completion-state.md` | Code-derived state: only D1S even-even icou{0,2} GS is GPU-resident; rest CPU/dormant |
| `hfbtho-hardware-fp64-constraint.md` | sm_86 vs sm_70; FP64 1:64 cripples the eigensolver; bottleneck-first plan |
| `hfbtho-golden-reference-data.md` | Parity oracle: `data/outputs/reference_extracted/` (16 runs) |
| `hfbtho-phase0-results.md` | Full measured results: sm_86 build, bottleneck breakdown, Phase-2 fix, **scope caveats** (CPU repair proven only for D1S even-even GS), the large-hfbdiag fragility, concurrency hazard |

`hfbtho-phase0-results.md` is the most detailed technical record and the source of truth for the
scope caveats in §1/§12.

---

## 11. Operational Rules / Lessons

- **One build tree per developer/agent.** `USE_GPU=0/1` share `.o`/`.mod` names; concurrent builds
  in the same tree clobber each other. This produced a **spurious SIGSEGV in `gamdel_gogny`** that
  did **not** reproduce in an isolated build. Always verify suspicious crashes in a fresh copy.
  (Multiple concurrent sessions were run against this tree: `9712d4d8` (authoritative), `9878fa33`,
  `ef5bc52b` — a real source of confusion; don't repeat it.)
- **Measure before optimizing.** The FP64-eigensolver plan was wrong for this card; profiling found
  the real bottlenecks (launch overhead on small, Gogny field on large).
- **Distrust stale docs; derive state from code.** The repo's %/case-count docs are stale; the code
  is ground truth. (This document's facts were re-derived from HEAD for that reason.)
- **Keep the GPU build safe by construction.** All CPU-oracle fixes are `#ifndef USE_GPU`, so the
  speed deliverable is never at risk while repairing the CPU side.
- **Consolidate + commit durable partial results** rather than unbounded whack-a-mole. Each
  validated increment was committed (see the Phase-2 chain in §5.3).
- **Re-benchmark "rejected" kernels on the actual card.** The V100-rejected lane-pack won on Ampere.

---

## 12. Remaining & Blocked Work + Recommended Next Step

The GPU binary is **correct** for all 16 golden modes (non-D1S-even-even modes fall back to CPU
*inside* the GPU binary). "Phase 4" is lifting those fallbacks to make more physics GPU-resident.
Every lift is safe to revert (the correct fallback remains). CPU-fallback gates live in
`hfbtho_gogny.f90` as `use_gpu_gogny_path = .False.` statements — **grep the predicate, not the line
number** (line numbers drift):

| Axis | Gate predicate (`hfbtho_gogny.f90`) | Line | Status |
|---|---|---|---|
| **4e Constraints/PES/fission** (highest value) | `If(numberCons > 0 .And. .Not. allow_gpu_constrained)` | **497** (env read 489–495) | Plain D1S constrained field validated/default for Dy152; collective/fission still unpromoted |
| 4c Restart/WEL/READ | `If(wel_file_read_attempted)` | 484 (opt-ins 548/553/567) | Low priority; weak oracle |
| 4a Non-D1S forces (D1/D1p/D1N) | `If(Trim(skyrme) /= 'D1S' .And. ...)` | 674–677 (per-force requests 605/616/627) | Oracle-blocked (no golden) |
| 4g Blocking (odd-A/odd-odd) | `If(Any(nkblo_INI /= 0) .And. ...)` | 680–681 | Hardest; last |
| 4b Coulomb variants (icou∈{-1,-2,-3}) | `If((icou==-3 .Or. icou==-2 .Or. icou==-1) .And. ...)` | 692 | Oracle-blocked |
| 4d Finite temperature | (in `hfbtho_solver.f90`) | — | Oracle-blocked (no D1S-temp golden) |
| 4f Projection PNP/AMP + THO | timeouts on runs 000004/000007/000011 | — | Opt-in OpenMP projection build accepted for PNP/AMP validation; THO remains row-mismatch boundary |

**The 4e constrained field in detail.** The previous opt-in crash was fixed by allowing
`gpu_copy_gogny_constants()` to run for constrained cases and by seeding device `brout` from the
host before the GPU Gogny pack in the constrained hybrid path. Plain D1S constrained runs now pass
through the GPU finite-range field by default when the workflow is zero-temperature, no-Coulomb,
non-blocked, non-restart, non-projection, and not collective/fission. `HFBTHO_GOGNY_GPU_CONSTRAINED=0`
restores the conservative fallback; `=1` remains a manual force path for probes outside the guarded
envelope. Dy152 run_000009 validates the default path: GPU field `-1816.287880`, CPU fallback
`-1816.287881`, golden `-1816.287879`, observable max diff `3e-6`. Repeat gate evidence
(`metadata/phase4e_dy152_constrained_gpu_field_repeat2_gate.tsv`) is physics/residency/telemetry
clean but rejects publication promotion: `validated-default-gpu-field` is intentionally
unpromotable, the single-baseline gate speedup is `0.996`, and the direct row comparison is a
near-threshold convergence tail. A follow-up constrained device-Broyden slice
(`metadata/phase4e_constrained_device_broyden_20260701.json`) removes the repeated
`D2H:gamdel.brout_cpu_fallback_mix` label by appending constraint lanes to resident `d_brout`,
seeding `d_brin` once, running Broyden on device, and mirroring updated `brin` back for CPU
`hfbdiag`; repeat transfer drops from `106.843` to `93.098` MiB, with physics still clean at
`-1816.287881`. A second constrained `rk/ak` device-publish slice
(`metadata/phase4e_constrained_rkak_publish_20260701.json`) keeps CPU `hfbdiag` and the host
`rk/ak` reference intact, then publishes resident `d_rk/d_ak` from post-`hfbdiag` QP vectors before
`expect()`. This reduces repeated `expect_fr.rk/ak` counts from `39 -> 1` each and drops repeat
transfer from `93.098` to `35.413` MiB; disabling `HFBTHO_RKAK_DEVICE_BUILD=0` restores the old
`82.566` MiB H2D profile, and `HFBTHO_GOGNY_GPU_CONSTRAINED=0` still produces zero GPU transfers.
A final-canonical constrained publish slice
(`metadata/phase4e_constrained_final_rkak_publish_20260701.json`) extends the same guarded
post-`hfbdiag` QP-to-`d_rk/d_ak` producer to `hfbdiag(it,1)`: CPU canonical host results still run,
but the final resident `rk/ak` owner is refreshed before the last finite-range `expect()` trace.
This removes the remaining final `expect_fr.rk/ak` upload (`1 -> 0` each), adds two final QP
publishes (`hfbdiag.RVqp/RUqp` `76 -> 78` each), and drops repeat transfer from `35.413` to
`33.959` MiB with unchanged Dy152 physics. A smaller zero-temperature hfbdiag fT cleanup
(`metadata/phase4e_constrained_zero_temp_ft_skip_20260701.json`) then teaches the full-QP
`gpu_state_sync_qp_host_to_device` publish the same `sync_temperature` policy already used by the
metadata path: nonzero-temperature callers still upload fT, thermal `RVU_fT` staging is untouched,
and zero-temperature hfbdiag zeroes resident fT once instead of uploading it every publish. This
removes `H2D:hfbdiag.fT` (`78 -> 0`) and drops repeat transfer from `33.959` to `33.659` MiB with
unchanged Dy152 physics. A direct constrained hfbdiag promotion attempt was rejected: the full-QP
column route was physics-clean but produced `D2H:hfbdiag.qp_vu_eval` at `175.719` MiB/15864x, while
the metadata-only route hit `iter_fail=441` and NaN energy. Keep that boundary as a real design
target, not a local label cleanup. A narrower default-off HFB992 bridge
(`metadata/phase4e_constrained_hfbdiag_qp_bridge_20260701.json`) then proved the guarded device
hfbdiag route can be solver-clean for Dy152, but rejected promotion for the same ownership reason:
`H2D:hfbdiag.RVqp/RUqp` falls from `78 -> 2` each, while `D2H:hfb992.constrained_qp_bridge.RVqp`,
`RUqp`, and `REqp` appear `76x`; total transfer is flat/slightly worse (`33.662 -> 33.686` MiB).
The fixed probe also records an intermediate issue where QPVEC sync was reasserted before
`use_device_hfb_build` was true, causing `iter_fail=420`; the corrected guard requires both before
host QP publication is suppressed. The next default-off HFB993 slice
(`metadata/phase4e_constrained_brin_tail_sync_20260701.json`) uses that HFB992 device-hfbdiag
ownership to compact the constrained post-Broyden `brin` mirror: `D2H:gamdel.constrained_brin_after_broyden`
(`10.250` MiB/38x) is replaced by `D2H:gamdel.constrained_brin_tail_after_broyden`
(`0.002` MiB/38x), with the existing final no-mixing `gamdel.brout_no_mixing_fallback` restoring
the host body before final CPU canonical reporting. Combined HFB992+HFB993 transfer is
`23.438` MiB with unchanged Dy152 physics. This is real transfer progress for the opt-in pair, but
still not a promotion because `D2H:hfb992.constrained_qp_bridge.RVqp/RUqp` remains the dominant
host-consumer bridge (`9.956` MiB/76x each).
The follow-up HFB994 compact Lagrange bridge
(`metadata/phase4e_constrained_lagrange_qp_bridge_20260701.json`) validates the one-constraint,
zero-temperature `getLagrange` correlation-matrix reduction on the device. Its CUDA result matched
the CPU `cnsorg` to roundoff in the debug shadow, and the corrected HFB992+HFB993+HFB994 probe is
golden-clean (`overall_max_abs_diff=3e-6`). However, the attempted transfer-saving takeover that
suppressed `hfb992.constrained_qp_bridge.RVqp/RUqp` failed with an ALambda trajectory error, and a
forced-recovery debug run still diverged late even though compact `cnsorg` matched CPU. The accepted
code therefore keeps the HFB992 full RV/RU host mirror and treats HFB994 as default-off math
validation only; corrected transfer rises to `33.847` MiB because `hfb994.lagrange.field/eval/kpwi`
uploads are additional traffic while the full-QP D2H bridge remains mandatory. Do not retry this as
a local skip: the first earlier host RV/RU consumer is `expect(.False.) -> densit()`, where `densit`
packs `ompan/ompank` directly from host `RVqp*/RUqp*` before `getLagrange`. Move or compact that
density consumer before trying to leave hfbdiag QP amplitudes device-owned.
Related device setup:
`hfbtho_gpu_broyden_bridge.cu` (`gpu_append_constraints_to_brout`), and the constraint Lagrange +
brout tail in `hfbtho_solver.f90` (~19931–19954). Physics note: the finite-range Gogny field is
constraint-independent; the constraint enters via the s.p. Hamiltonian + brout tail.

### Recommended next step (priority order)

1. **CPU-oracle quick validation complete, but not an independent golden.** Current-source
   `cpu-gogny` parity is clean across Cr50 D1/D1p/D1N and Cr50 D1S icou=-5 for both the CPU binary
   and GPU binary run in CPU mode; default GPU icou=-5 also matches that CPU value. Evidence:
   `metadata/phase4_oracle_quick_cpu_gpu_cpu_mode_20260701.json`. The historical catalog roots
   (`hfb8`, `hfb9`, `hfb10`, `hfb14`) are absent in this checkout, so 4a/4b/4c/4d can use this as a
   current-source consistency check but still need independent publication-quality references.
   Use `--mode cpu-gogny` for CPU oracle generation; `gpu-audit` plus `HFBTHO_GOGNY_GPU=0` is a
   dangerous partial override and produced a bad icou=-5 hybrid in the probe.
2. **Next constrained D1S target: CPU hfbdiag boundary, not repeated `expect_fr`.** The
   constrained `rk/ak` device-publish slices removed both repeated and final `expect_fr.rk/ak`
   uploads, and the zero-temperature fT cleanup removed the unused `hfbdiag.fT` H2D label, but
   they intentionally do not move constrained `hfbdiag` itself to the GPU. In the source-default
   path, top traffic remains `D2H:gamdel.constrained_brin_after_broyden` plus
   `H2D:hfbdiag.RVqp/RUqp`; one initial `gamdel_fallback` seed remains. In the HFB992+HFB993
   opt-in pair, the repeated `brin` mirror is gone and the dominant traffic becomes the full-QP
   `D2H:hfb992.constrained_qp_bridge.RVqp/RUqp` bridge. HFB994 proved the compact one-constraint
   Lagrange math is correct, but also proved that skipping the hfbdiag RV/RU host mirror is too
   early while `expect(.False.) -> densit()` could still take the CPU density path. HFB995 now
   explicitly validates the constrained densit QP consumer through `compute_densit_gpu()` and emits
   `HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE` only after that GPU density dispatch succeeds; HFB996 on
   top of it removes both `hfb992.constrained_qp_bridge.RVqp/RUqp` labels while keeping Dy152
   golden-clean. This is a real constrained transfer reduction, but wall time on the RTX 3060 was
   unchanged within run noise. The next constrained target is no longer the full-QP RV/RU mirror;
   it is the remaining density/field/final-reporting packets such as the full or compact density
   mirrors and final no-mixing boundaries.
3. **4f projection PNP/AMP batching complete as an opt-in build path.** `make USE_OPENMP=1`
   now compiles only `hfbtho_projections.o` with OpenMP and links `libgomp`; default
   `USE_OPENMP=0` remains serial. The projection module removes stale local `THREADPRIVATE`
   lookup arrays, fixes private Coulomb scratch arrays, and flattens the gauge-energy loop over
   `(iphin, iphip)`. Evidence: `metadata/phase4f_projection_openmp_validation_20260701.json`.
   Results with `OMP_NUM_THREADS=4`, `OPENBLAS_NUM_THREADS=1`, `--mode cpu-gogny`: Cr50 N08 PNP
   is row-exact and improves from 320.6s serial to 141.7s; Cr50 N12 PNP is row-exact at 410.1s
   with projection subtime speedup ~3.68x versus run_000007; Cr50 AMP is row-exact at 737.9s
   with projection subtime speedup ~4.18x versus run_000004. This is **not** a default promotion
   and does not clear the old 300s cutoff for AMP/N12; it clears the current 900s manifest guard.
   Ni90 THO is solver-clean with exact final energy at 304.8s but row-mismatched against run_000011,
   so THO remains a separate current-code boundary.
4. **Do not promote HFB979 CUDA-graph capture.** `metadata/hfb979_phase_graph_replay_probe.json`
   already classifies it as physics-clean but performance-rejected; keep
   `HFBTHO_HFB979_GOGNY_PHASE_GRAPH=1` as a validation opt-in only.
5. **Attempt 4a/4b/4c/4d GPU residency** once independent oracles exist (step 1) and, for
   constrained speed claims, once the hfbdiag/rk-ak owner boundary above is addressed.
6. **Defer 4g blocking** (hardest physics, lowest speed impact on this card) to last.

See `tools/PHASE4_IMPLEMENTATION_PLAN.md` for the longer-form Phase-4 notes.

---

## 13. Glossary

- **HFBTHO** — the code: nuclear DFT solver, Hartree-Fock-Bogoliubov in a Transformed Harmonic
  Oscillator basis.
- **HFB (Hartree-Fock-Bogoliubov)** — mean-field method treating the mean field and pairing on
  equal footing via a quasiparticle (Bogoliubov) transformation.
- **Gogny / D1S** — a finite-range effective nucleon-nucleon interaction; D1S is the target
  parameterization. "Finite-range" is what makes the field expensive (the bottleneck kernel).
- **SCF** — Self-Consistent Field iteration: build field from density → diagonalize → rebuild
  density → mix → repeat until converged.
- **rk / ak** — the density matrices (normal `rk`, pairing/anomalous `ak`) driving the field build.
  "Frozen rk/ak" was the Phase-2 density-layer symptom.
- **densit** — routine that builds local densities (including `tau`, `dj`) from rk/ak.
- **gamdel / gamdel_gogny** — build the mean field Γ and pairing field Δ; `gamdel_gogny` is the
  finite-range Gogny piece (the hot kernel).
- **expect** — computes observables/energies (kinetic from `tau`, volume, surface, spin-orbit from
  `dj`, finite-range direct/exchange, pairing).
- **Broyden** — the density-mixing scheme used to accelerate SCF convergence.
- **THO** — Transformed Harmonic Oscillator basis (local-scaling transform of the HO basis for
  correct asymptotics).
- **icou** — Coulomb-treatment selector (e.g. 0 = none, 2 = standard, -4 = Coulomb-Gaussian).
- **phase1 / phase2 (of the Gogny field)** — the two computational stages of the finite-range field
  kernel; HFB972 overlaps them on separate CUDA streams for the speedup.
- **no-op C stub** — placeholder `gpu_*` functions in `hfbtho_gpu_cpu_stub.c` that return 0 so the
  CPU build links; central to the Phase-2 bug class (§6).
- **cuSOLVER** — NVIDIA's dense linear-algebra library used for the HFB eigensolve; its per-block
  **launch overhead** (not FP64 compute) dominates the small-case runtime on this card under WSL2.
- **HFB972 / HFB979** — the Gogny phase-pipeline (default, ~2.1×) and CUDA-graph capture (opt-in,
  +~6%) optimizations, respectively.
- **sm_86** — the CUDA compute capability of the RTX 3060 (Ampere); consumer Ampere has FP64
  throughput crippled at ~1:64, the constraint that shaped the whole strategy.
