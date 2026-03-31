# GPU Residency Tracker

## Branch
- Branch: `phase6-gpu-residency-clean`
- Current source milestone:
  `6a8103a` (`Add blocked-overlap golden harness`)
- Base commit: `5eaebc4`
- Worktree: `/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean`

## Purpose
Track what has already been completed for GPU residency, what is currently validated, what still remains, and what the recommended future execution order should be.

This tracker is intentionally future-facing. It is not only a history log. It is the handoff document for continuing work safely.

## Scope Definitions

### Scope A: Validated Even-Even Gogny Steady Loop
This is the primary success target already reached on this branch:
- zero-temperature Gogny
- even-even iterative production loop
- GPU `hfbdiag()`
- GPU `rk` / `ak`
- GPU density path
- GPU `expect()` reductions for the validated production slice
- GPU Broyden ownership of `brin`

### Scope B: Active Gogny Production Path
This includes:
- even-even Gogny
- odd/blocking Gogny
- direct-Coulomb production slices already validated on this branch

### Scope C: Literal Whole-Codebase Full Residency
This would mean:
- all major HFBTHO v4 physics paths
- all blocking modes
- all output/canonical/reporting paths
- no meaningful CPU/GPU hot-loop ownership gaps anywhere

This branch is very strong on Scope A, solid on Scope B, and still incomplete on Scope C.

## Current Validated Status

### Main Result
The validated even-even zero-temperature Gogny steady loop is now fully zero-copy in steady state on the unconstrained production slice.

On the Cr50 D1S no-Coulomb audited reference case:
- earlier audit after GPU qp-scalar bookkeeping: [cr50_fullres_batch1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_fullres_batch1)
- final zero-copy audit after removing dead unconstrained constraint-tail readback: [cr50_fullres_batch2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_fullres_batch2)
- final energy: `ehfb = -542.724908`
- steady iteration 2 traffic from [run.log](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_fullres_batch2/run.log):
  - `H2D=0 bytes`
  - `D2H=0 bytes`

### Sanity Revalidations
- Direct Coulomb reference preserved:
  - [cr50_coulomb_fullres_batch2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_coulomb_fullres_batch2)
  - final `ehfb = -430.690578`
- Odd Gogny blocked path still ends without errors:
  - [cr49_gogny_block_fullres_batch1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_gogny_block_fullres_batch1)
  - final `ehfb = -510.866754`

## What Has Been Completed

### Transfer Audit and Stabilization
- [x] Static transfer map documented
- [x] Runtime transfer audit instrumentation added
- [x] First-iteration CPU fallback sync bug fixed
- [x] Early `hfbdiag()` / `ALambda()` stabilization work completed

### QP Ownership
- [x] Persistent device qp vectors introduced
- [x] QP uploads moved out of `densit` and up to post-`hfbdiag()`
- [x] Persistent qp bundle extended with `Kqp` and `f_T`
- [x] QP vector extraction bugs in GPU `hfbdiag()` fixed
- [x] Even-even iterative metadata path narrowed from full qp columns to scalar qp metadata
- [x] Even-even zero-temperature qp scalar metadata now remains on the GPU

### `rk` / `ak`
- [x] Golden-reference harness added
- [x] One-block GPU shadow validated
- [x] Whole-isospin GPU shadow validated
- [x] GPU takeover mode validated
- [x] GPU `rk` / `ak` became the default Gogny GPU path
- [x] Host `rk` / `ak` algebra removed from default path unless a CPU reference is needed

### Density Path
- [x] Persistent qp density buffers reused
- [x] `densit` no longer re-uploads `RVqp` / `RUqp` / `Kpwi`
- [x] `densit` no longer re-uploads `fn_T` / `fp_T`
- [x] Normalization sums moved to GPU

### `expect()` and Scalar Reductions
- [x] GPU shadow reductions for basic observables
- [x] GPU shadow reductions for local pairing terms
- [x] GPU shadow reductions for local EDF bundle
- [x] Iterative GPU `expect()` takeover validated for no-Coulomb slice
- [x] Direct-Coulomb validated on the corresponding production slices
- [x] No-Coulomb `ro`-only scalar residue moved to GPU

### `brin` / `brout`
- [x] `d_brin` made authoritative across iterations
- [x] Normal path no longer uploads `iter.brin`
- [x] Normal mixing path no longer copies full `brout` back to host
- [x] `hfbdiag()` now builds from device-resident `d_brin`
- [x] Post-Broyden host readback reduced from full vector to constraint tail
- [x] Dead unconstrained constraint-tail readback removed from the validated production slice

### Even-Even Post-Diagonalization Bookkeeping
- [x] Positive-energy qp columns no longer pulled back on validated even-even steady path
- [x] Device-resident qp scalar metadata now drives zero-temperature `ALambda()`
- [x] Validated unconstrained steady-loop result is now `H2D=0`, `D2H=0`

## Current Remaining Work

### Tier 1: Remaining Hot-Loop Residue
These are the actual remaining residency items in the validated steady loop:
- [x] eliminate dead unconstrained `gamdel.brin_constraints` readback
- [ ] decide whether constrained production runs should keep the tiny constraint-tail readback or move that bookkeeping fully off host too

Status:
- unconstrained even-even Gogny steady loop is now zero-copy
- constrained runs may still keep a tiny host boundary for Lagrange-parameter state unless we choose to port that bookkeeping too

### Tier 2: Odd/Blocking Host Coupling
These are the main real physics leftovers:
- [ ] reduce blocked-path dependence on host-visible qp columns on the actually blocked block

Status:
- non-blocked blocks are already narrowed
- blocked-block overlap scoring now uses the persistent GPU qp columns on the validated Gogny path
- the physically blocked block still uses host-visible qp columns for later blocked-state bookkeeping and final blocked-state reporting
- a blocked-overlap golden harness now exists at the exact host bookkeeping boundary, so future ownership changes can be checked against a saved odd Gogny reference before touching production logic
- the blocked-path residency blocker that came from stale persistent qp slices is resolved:
  second-pass `qpvec` block offsets are now recomputed correctly inside [hfbdiag()](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90)
  and the actually blocked block keeps its device qp columns synchronized through inner-normalization passes
- validated blocked overlap GPU takeover:
  [cr49_blockgpu_compare1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_blockgpu_compare1)
  with golden result `max|doverl| = 1.34487e-07`, `k0 = 2`

### Tier 3: Canonical / Final Output / Reporting Path
These are not the steady iterative hot loop, but they are still not fully resident:
- [ ] final canonical-basis rebuild still uses host-visible structures
- [ ] final reporting/output path still reconstructs CPU-visible qp/density information
- [ ] maximal-canonical `hfbdiag(it,1)` path is still host-oriented by design

Status:
- this is acceptable for performance if the goal is steady-loop residency
- not acceptable if the goal is literal end-to-end “nothing meaningful returns to the CPU”

### Tier 4: Broader Mode Coverage
- [ ] broader CPU-reference verification across more nuclei and deformation regimes
- [ ] blocked non-Gogny / Skyrme GPU stability still needs separate work
- [ ] finite-temperature path is not at the same residency level as zero-temperature Gogny

Status:
- this is where most future risk now lives
- not in the validated even-even Gogny steady loop

## What Is Considered Done

### Done for Scope A
Scope A is considered complete enough for production experimentation when:
- even-even zero-temperature Gogny steady loop preserves reference physics
- steady iterations remain `H2D=0`
- steady iterations are `D2H=0` on the validated unconstrained slice, or explicitly documented otherwise
- convergence and final energies match the established references

This branch currently satisfies that.

### Done for Scope B
Scope B will be considered done when:
- odd/blocking Gogny blocked-block bookkeeping no longer requires broad host qp-column pullbacks
- direct-Coulomb slices remain validated after any further narrowing
- validation set covers at least:
- one even-even Gogny no-Coulomb case
- one direct-Coulomb case
- one odd blocked Gogny case

This branch is close, but not fully done.

### Done for Scope C
Scope C will be considered done when:
- hot loop is GPU-resident across major supported paths
- blocked and canonical/reporting boundaries are either ported or intentionally documented as CPU-owned
- non-Gogny GPU path regressions are addressed or explicitly scoped out

This branch is not there yet.

## Recommended Future Execution Order

### Path 1: Finish the Last Hot-Loop Transfer
Target:
- decide whether constrained runs should also remove the tiny constraint-tail host boundary

Recommended approach:
- note that the unconstrained validated production slice is already zero-copy
- for constrained runs, identify whether host-side Lagrange-parameter ownership is still needed for `getLagrange()`
- if it is not needed, move that bookkeeping to GPU too
- if it is needed, document it as the intentional constrained-path terminal boundary

Expected difficulty:
- low to medium

Expected value:
- low in bytes
- high in completeness / cleanliness

Concrete next files:
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90)
- verify `gamdel()` and [getLagrange()](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L7043)
- audit with one constrained Gogny run before changing ownership

### Path 2: Blocked Gogny Residency
Target:
- move the remaining blocked-block host bookkeeping boundary off CPU

Recommended approach:
- start from the already narrowed blocked path
- isolate exactly which blocked overlap and candidate-selection quantities truly require host columns
- create a blocked-path golden comparison before changing ownership
- move one blocked-block slice at a time

Expected difficulty:
- high

Expected value:
- highest remaining physics-side residency gain

Concrete dependency map:
- overlap tracking currently lives in [hfbdiag()](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L2224)
- requested specific blocking lookup lives in [requested_blocked_level()](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L7541)
- blocked candidate summaries feed later reporting through `vkmax`, `numax`, `blok1k2d`, and `eresbl`
- the safe sequence is:
  - capture blocked-block golden data for one odd Gogny case
  - move overlap scoring off CPU
  - move blocked-state selection bookkeeping
  - only then consider removing blocked-block qp-column pullback

Current blocked golden reference:
- capture run: [cr49_blocked_golden_capture1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_blocked_golden_capture1)
- compare run: [cr49_blocked_golden_compare1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_blocked_golden_compare1)
- current comparison result from [run.log](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_blocked_golden_compare1/run.log):
  - `max|dref| = 6.33e-15`
  - `max|doverl| = 1.43e-14`
  - selected blocked state unchanged: `k0 = 2`

### Path 3: Canonical / Final-Path Clarification
Target:
- decide whether canonical/output path should be ported or formally declared outside the residency target

Recommended approach:
- separate “performance critical steady loop” from “final reporting path”
- only port canonical/output if there is a real downstream need

Expected difficulty:
- medium to high

Expected value:
- mostly architectural cleanliness, not hot-loop speed

### Path 4: Broader Verification Matrix
Target:
- upgrade confidence from “validated references” to “broad trust”

Recommended approach:
- assemble a compact regression set:
- even-even Gogny no-Coulomb
- even-even Gogny direct Coulomb
- odd Gogny blocked
- one contrasting deformation or weak-pairing case
- compare:
- final `ehfb`
- convergence trajectory
- key blocking outputs
- audit traffic where relevant

Expected difficulty:
- medium

Expected value:
- very high for long-term maintainability

Suggested regression set expansion:
- one weak-pairing or near-magic Gogny nucleus
- one larger deformation case
- one constrained even-even case if Path 1 is touched
- one odd blocked case with the blocked state in a different `K` block than the current quick validation

## Recommended Validation Set

### Primary Reference Cases
- Even-even Gogny no-Coulomb:
  - [cr50_fullres_batch2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_fullres_batch2)
- Even-even Gogny direct Coulomb:
  - [cr50_coulomb_fullres_batch2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_coulomb_fullres_batch2)
- Odd Gogny blocked:
  - [cr49_gogny_block_fullres_batch1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_gogny_block_fullres_batch1)

### Useful Historical Audit Milestones
- [cr50_qpsync1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_release_qpsync1)
- [cr50_rkak_takeover2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_rkak_takeover2)
- [cr50_expect_takeover1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_expect_takeover1)
- [cr50_brin_tail_audit2](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_brin_tail_audit2)
- [cr49_blocked_golden_compare1](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr49_blocked_golden_compare1)

## Practical Rules For Future Work

### Do
- keep new work on this branch incremental and physics-validated
- preserve one clean checkpoint commit per real residency milestone
- test against the three primary references after any ownership change
- use golden/shadow comparison before changing blocked-path bookkeeping

### Do Not
- do not widen blocked-path GPU ownership without a narrow blocked reference
- do not mix output/canonical cleanup with hot-loop residency work unless necessary
- do not trust a traffic reduction unless energies and convergence still match

## Environment Switches Worth Keeping
- `HFBTHO_GPU_TRANSFER_AUDIT=1`
- `HFBTHO_RKAK_GOLDEN_MODE=capture|compare`
- `HFBTHO_RKAK_GOLDEN_ITER`
- `HFBTHO_RKAK_GOLDEN_IT`
- `HFBTHO_RKAK_GOLDEN_IB`
- `HFBTHO_RKAK_GOLDEN_PATH`
- `HFBTHO_RKAK_SHADOW_ALL=1`
- `HFBTHO_RKAK_GPU_TAKEOVER=0|1`
- `HFBTHO_QPVEC_SHADOW=1`
- `HFBTHO_QPVEC_DEVICE_SYNC=0|1`
- `HFBTHO_BLOCK_GOLDEN_MODE=capture|compare`
- `HFBTHO_BLOCK_GOLDEN_ITER`
- `HFBTHO_BLOCK_GOLDEN_IT`
- `HFBTHO_BLOCK_GOLDEN_IB`
- `HFBTHO_BLOCK_GOLDEN_PATH`
- `HFBTHO_EXPECT_SHADOW=1`
- `HFBTHO_EXPECT_GPU_TAKEOVER=0|1`

## Honest Bottom Line
- The validated even-even zero-temperature Gogny steady loop is now zero-copy on the unconstrained production slice.
- The remaining work is no longer “bulk data transfer cleanup.”
- The main future problem is blocked-path physics ownership, not raw PCIe volume.
- If the project goal is practical steady-loop GPU residency, this branch is already in very strong shape.
- If the goal is literal full residency for all HFBTHO v4 modes and paths, the next frontier is the blocked-path and final-path boundaries.
