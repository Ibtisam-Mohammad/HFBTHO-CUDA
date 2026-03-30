# GPU Residency Tracker

## Branch
- Branch name: `phase6-gpu-residency-clean`
- Base commit: `5eaebc4` (`Phase 5 (Complete): Implement Async multi-stream Batched Eigensolver for hfbdiag`)
- Clean worktree: `/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean`

## Primary Goal
Reach true GPU residency for the active Gogny iterative path by removing the remaining per-iteration CPU/GPU round-trips without breaking physics or convergence.

## First Target
The first target is not a large rewrite. It is:

**Build and validate the post-diagonalization ownership plan.**

That means:
- measure the exact current host/device transfers in one iteration,
- isolate the CPU work that happens immediately after GPU `hfbdiag`,
- define the minimal data that still needs to be CPU-visible,
- and prepare the path for GPU-native construction of `rk` and `ak`.

Why this is first:
- it is the highest-leverage breakpoint in the current loop,
- it sits between GPU eigensolve and the later Gogny upload of `rk` / `ak`,
- and if we get this boundary wrong, every later residency step becomes fragile.

Static audit note:
- [GPU_TRANSFER_AUDIT.md](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/GPU_TRANSFER_AUDIT.md)

Runtime audit switch:
- set `HFBTHO_GPU_TRANSFER_AUDIT=1` to log per-iteration transfer bytes and timings for the dominant iterative-loop copies

## Progress Snapshot
- [x] Phase 5 baseline preserved in a clean branch
- [x] Static per-iteration transfer map documented
- [x] Runtime byte/time instrumentation added for dominant iterative-loop transfers
- [x] First measured transfer log captured from an isolated Gogny audit run
- [x] Setup-time null-host upload bug in `gpu_copy_gogny_constants()` removed
- [x] Stable debug Gogny run completed after fixing initialization / normalization blockers
- [x] Stable optimized Gogny run completed on the same Cr50 D1S reference case
- [x] Conservative `hfbdiag()` no longer fails in `ALambda()` for near-zero pairing-gap states
- [x] Iteration-0 CPU field-packing fallback is now synchronized back to GPU before GPU Broyden
- [ ] Post-diagonalization metadata path redesigned
- [ ] GPU-native `rk` / `ak` construction implemented
- [x] Density kernel now reuses persistent GPU qp buffers instead of per-call allocate/free churn
- [x] Density path no longer re-uploads `RVqp` / `RUqp` / `Kpwi`
- [x] Normalization scalars computed on GPU
- [ ] `expect()` scalar reductions computed on GPU
- [x] Main iteration path now uploads host `rk` / `ak` before `gamdel_gogny()`, not inside it
- [ ] `gamdel_gogny()` no longer uploads host `rk` / `ak`
- [ ] `brout` no longer copied back to host in the main loop
- [ ] `brin` no longer copied back to host after GPU Broyden
- [ ] Convergence and physics verified against CPU reference

Current status note:
- The old first-iteration failure chain has been broken and understood.
- `ALambda()` needed a numerically stable derivative path for near-zero pairing gaps; the direct `dr^2 / (a*b)` evaluation could underflow to an invalid `0/0` form in debug validation.
- The more important physics blocker was in `gamdel()`: on iteration 0, GPU field-persist buffers are not yet allocated, so the code falls back to CPU field packing; however, before this fix, the CPU-built `brout` was not copied back to `d_brout` before GPU Broyden, so `brin` remained effectively zero.
- That stale-zero `brin` explained the earlier symptoms:
- the first `brin` particle-hole entries were exactly zero,
- `RVqp` came out identically zero while `RUqp` remained populated,
- GPU density normalization failed with `s_gpu = 0`,
- and the solver never entered a physically meaningful first iteration.
- After synchronizing the CPU fallback `brout` back to the device, the Cr50 Gogny reference case now runs to completion in both:
- a debug GPU build with bounds / FP traps,
- and the normal optimized GPU build.
- Reference successful runs:
- `audit_runs/cr50_debug_fix_brin1`
- `audit_runs/cr50_release_fix_brin1`
- The residency roadmap can now return to the real Phase 6 target: removing the remaining post-diagonalization and density-path host/device round-trips.
- `compute_densit_gpu()` now reuses persistent device buffers for neutron/proton `RVqp`, `RUqp`, and `Kpwi`; the Cr50 D1S Gogny reference case still converges cleanly with this path.
- This is an infrastructure step, not full density residency yet: the qp amplitudes are still uploaded from host memory every iteration because `hfbdiag()` still makes the authoritative qp arrays on the CPU side.
- Reference successful run for the persistent-buffer refactor:
- `audit_runs/cr50_release_qpbuf1`
- QP H2D ownership has now been moved out of `compute_densit_gpu()` and up to the post-`hfbdiag()` boundary.
- The Cr50 D1S Gogny reference case still converges cleanly with identical final `ehfb`, and the transfer audit now shows `hfbdiag.RVqp` / `hfbdiag.RUqp` / `hfbdiag.Kpwi` instead of `densit.*`.
- This is still not full residency for qp data: the bytes have been moved to the solver boundary, not eliminated yet.
- Reference successful run for the post-`hfbdiag()` qp sync step:
- `audit_runs/cr50_release_qpsync1`
- Host-to-device `rk` / `ak` transfer ownership has now also been moved up to the iteration boundary.
- The Cr50 D1S Gogny reference case still converges with the same final `ehfb`, and the audit now shows `iter.rk` / `iter.ak` instead of `gamdel_gogny.rk` / `gamdel_gogny.ak`.
- A conservative fallback upload is still kept inside `gamdel_gogny()` if the normal iteration-boundary sync was not reached.
- Reference successful run for the `rk` / `ak` boundary shift:
- `audit_runs/cr50_release_rkaksync1`

## Checklist

### 0. Baseline and Safety
- [x] Create clean branch from `5eaebc4`
- [x] Confirm clean branch builds in current environment
- [x] Record one trusted Gogny reference case and expected convergence output
- [ ] Preserve CPU reference mode for every residency milestone

### 1. Transfer Audit
- [x] Add timing and byte-count logging around the dominant CPU/GPU copies in the iterative loop
- [ ] Extend runtime audit to small control/debug copies if they matter in practice
- [x] Capture one isolated Gogny audit log
- [x] Capture one stable full iteration log after fixing current initialization / density failure
- [ ] Record transfers for:
- `brin` host -> device
- eigensystem device -> host
- `RVqp` / `RUqp` / `Kpwi` host -> device
- `ro` / `dro` device -> host for normalization
- full density-field device -> host pullback
- `rk` / `ak` host -> device in Gogny
- `brout` device -> host
- `brin` device -> host after Broyden
- [ ] Produce one short audit note with per-iteration transfer totals

### 2. Post-Diagonalization Boundary
- [ ] Trace the exact CPU logic after GPU eigensolve in `hfbdiag()`
- [ ] Separate:
- data needed only for control flow
- data needed for density-matrix construction
- data needed for canonical / blocking / temperature logic
- [ ] Define the minimal compact metadata that may remain CPU-visible
- [ ] Keep full eigenvector pullback as a fallback path during bring-up

### 3. GPU `rk` / `ak`
- [ ] Implement device-side construction of `rk`
- [ ] Implement device-side construction of `ak`
- [ ] Include temperature occupations `f_T`
- [ ] Include `Kqp`
- [ ] Include `Kpwi`
- [ ] Include blocking logic
- [ ] Validate against CPU golden data for at least one Gogny case
- [ ] Remove mandatory host construction of `rk` / `ak`

### 4. Densit Residency
- [ ] Rework `compute_densit_gpu()` to consume device-owned quasiparticle data directly
- [x] Replace per-call allocate/free of density qp buffers with persistent GPU storage
- [x] Remove transient upload of `RVqp`
- [x] Remove transient upload of `RUqp`
- [x] Remove transient upload of `Kpwi`
- [ ] Keep a debug switch for old path vs new path comparison

### 5. Normalization Residency
- [x] Compute particle-number normalization sums on GPU
- [ ] Compute `Sumnz` on GPU
- [ ] Compute `DNFactor` on GPU
- [ ] Compute `varmas` on GPU
- [ ] Return only compact scalar summaries to CPU if needed
- [x] Remove `ro` / `dro` copy-back used only for normalization

### 6. `expect()` GPU Reductions
- [ ] Define compact scalar output layout for GPU reductions
- [ ] Implement GPU reductions for:
- particle numbers
- RMS radii
- quadrupole moments
- kinetic energies
- pairing energies
- key energy-density totals
- [ ] Validate against CPU scalar reference
- [ ] Keep CPU `expect()` as verification mode until parity is proven

### 7. Gogny Upload Removal
- [ ] Make `d_rk` authoritative
- [ ] Make `d_ak` authoritative
- [ ] Remove host -> device copy of `rk` in `gamdel_gogny()`
- [ ] Remove host -> device copy of `ak` in `gamdel_gogny()`

### 8. Mixing-State Residency
- [ ] Keep `d_brout` authoritative through full packing path
- [ ] Remove default device -> host copy of `brout`
- [ ] Keep `d_brin` authoritative after GPU Broyden
- [ ] Remove default device -> host copy of `brin`
- [ ] Ensure next iteration starts from device-owned `d_brin`

### 9. Verification
- [ ] Verify one fast Gogny case every milestone
- [ ] Verify one medium-cost Gogny case before merge
- [ ] Compare:
- convergence pattern
- total energy
- pairing gaps
- scalar observables
- final iteration count
- [ ] Record tolerance policy for floating-point differences

### 10. Scope Decision
- [ ] Decide whether full GPU residency claim includes Coulomb side paths
- [ ] Decide whether it includes only Gogny production path or all HFBTHO modes
- [ ] Update public docs to match achieved scope exactly

## Milestone Sequence

### Milestone A
Transfer audit complete and post-diagonalization boundary understood.

Exit criteria:
- we know exactly what crosses PCIe each iteration,
- and we have a concrete design for replacing the eigensystem pullback dependency.

### Milestone B
`rk` / `ak` are GPU-native.

Exit criteria:
- `hfbdiag` no longer requires full eigensystem return just to build density matrices,
- and Gogny no longer depends on host-built `rk` / `ak`.

### Milestone C
Density and normalization are GPU-resident.

Exit criteria:
- no transient upload of `RVqp` / `RUqp` / `Kpwi`,
- no full density pullback just to compute normalization scalars.

### Milestone D
`expect()` scalar reductions are GPU-resident.

Exit criteria:
- CPU no longer loops over full density arrays in the main iteration path.

### Milestone E
Mixing-state residency complete.

Exit criteria:
- no default `brout` or `brin` copy-back in the main loop.

## Definition of Done
- [ ] Main Gogny iteration loop is GPU-resident end-to-end for the agreed scope
- [ ] Residual host/device transfers are only compact control scalars or optional debug data
- [ ] CPU reference parity is demonstrated on representative Gogny cases
- [ ] Documentation reflects the achieved scope honestly
