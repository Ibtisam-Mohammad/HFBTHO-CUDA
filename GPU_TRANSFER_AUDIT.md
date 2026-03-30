# GPU Transfer Audit

## Scope
This note captures the active host/device transfer boundaries in the clean Phase 5 baseline on branch `phase6-gpu-residency-clean`.

Baseline:
- branch: `phase6-gpu-residency-clean`
- base commit: `5eaebc4`
- target path: the iterative Gogny-enabled GPU path

This is a static audit from the current source. It is intended to support Milestone A in [GPU_RESIDENCY_TRACKER.md](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/GPU_RESIDENCY_TRACKER.md).

This note does not yet include runtime timings. It focuses on:
- exact call sites,
- transfer direction,
- payload type,
- and why the transfer still exists.

## Runtime Audit Support

The clean branch now includes a lightweight runtime audit path for the dominant iterative-loop transfers.

Enable it with:
- `HFBTHO_GPU_TRANSFER_AUDIT=1`

Current runtime coverage:
- iteration-start `brin` host -> device copy
- GPU `hfbdiag` eigensystem device -> host pullback
- `compute_densit_gpu()` uploads for `fn_T`, `fp_T`, `wdcori`, `RVqp`, `RUqp`, `Kpwi`
- `compute_densit_gpu()` pullbacks for normalization and full density-field return
- `gamdel_gogny()` uploads for `rk`, `ak`, `nz`, `nr`, `nl`, `ns`
- `gamdel_gogny()` packed `brout` device -> host copy
- post-Broyden `brin` device -> host copy

Implementation sites:
- [hfbtho_utilities.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_utilities.f90)
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90)
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90)
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90)

This does not yet cover the small control/status copies inside CUDA helper code such as `d_matrix_offsets` and `h_info`. Those are still tracked statically below and can be instrumented later if they show up as relevant.

## First Measured Audit Run

An isolated audit run was captured with:
- executable: [hfbtho_gpu](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gpu)
- namelist: [gogny_5_Cr50.dat](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/tests/gogny_5_Cr50.dat)
- log: [run.log](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_transfer_audit/run.log)

Observed result:
- the audit hooks worked and produced byte/time entries
- the run did not complete cleanly
- GPU `hfbdiag` reported repeated block failures starting at [run.log](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_transfer_audit/run.log#L97)
- the path later propagated NaNs into `rk` and aborted at [run.log](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/cr50_transfer_audit/run.log#L573056)

Measured totals captured before the abort:
- H2D: `136,872` bytes
- D2H: `3,847,744` bytes

Largest observed contributors in that failed run:
- `hfbdiag.all_eigenvectors`: `42` copies, `3,361,344` bytes total
- `hfbdiag.all_eigenvalues`: `42` copies, `110,880` bytes total
- density-field D2H pullback after `compute_densit_gpu()`: `11` fields, `281,600` bytes total
- normalization pullback for `ro` and `dro`: `51,200` bytes total

Practical takeaway:
- even with the current numerical instability, the measured traffic already confirms the static diagnosis that the eigensystem pullback is the dominant early D2H cord
- before Milestone B residency work, there is a parallel blocker to track: stabilize the current GPU `hfbdiag` path enough to obtain a clean audited run


## Iteration-Level Transfer Map

The main iterative path is in:
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L1410)

Per iteration, the active sequence is:
1. `brin` host -> device
2. GPU `hfbdiag`
3. device -> host eigensystem pullback
4. `expect()` which triggers `compute_densit_gpu()`
5. density-related host/device round-trips
6. `field()`
7. `gamdel_gogny()` uploads `rk` / `ak`
8. GPU Gogny packing
9. `brout` device -> host
10. GPU Broyden
11. `brin` device -> host


## Transfer Inventory

### T1. `brin` host -> device at iteration start
Location:
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L1417)

Call:
- `gpu_copy_matrix_h2d(..., brin, Main_State%d_brin)`

Direction:
- CPU -> GPU

Payload:
- full mixed HFB input vector `brin`

Why it exists:
- the CPU copy is still treated as authoritative at the beginning of each iteration

Residency impact:
- prevents the iteration from beginning from a purely device-owned state


### T2. `gpu_hfbdiag_eigensolver` host -> device control copy
Location:
- [hfbtho_gpu_hfbdiag.cu](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gpu_hfbdiag.cu#L129)

Call:
- `cudaMemcpy(d_matrix_offsets, h_matrix_offsets, ..., cudaMemcpyHostToDevice)`

Direction:
- CPU -> GPU

Payload:
- block matrix offsets

Why it exists:
- offsets are currently computed on the CPU side before launch

Residency impact:
- small transfer, not a major bottleneck


### T3. `gpu_hfbdiag_eigensolver` device -> host status copy
Location:
- [hfbtho_gpu_hfbdiag.cu](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gpu_hfbdiag.cu#L181)

Call:
- `cudaMemcpy(h_info, d_info, ..., cudaMemcpyDeviceToHost)`

Direction:
- GPU -> CPU

Payload:
- per-block solver status codes

Why it exists:
- needed for error reporting

Residency impact:
- small transfer, acceptable even in a more resident design


### T4. Full eigensystem device -> host pullback after GPU `hfbdiag`
Location:
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L1684)

Calls:
- `gpu_get_matrix_d2h(..., Main_State%d_all_eigenvectors, flat_eigenvectors)`
- `gpu_get_matrix_d2h(..., Main_State%d_all_eigenvalues, flat_eigenvalues)`

Direction:
- GPU -> CPU

Payload:
- flattened eigenvectors for all blocks
- flattened eigenvalues for all blocks

Why it exists:
- CPU still owns:
- occupation bookkeeping
- blocking logic
- canonical preparation
- `Kqp` / `Kpwi`
- `rk` / `ak`
- lambda search support

Residency impact:
- this is one of the two most important remaining structural pullbacks


### T5. Temperature occupation refresh in `compute_densit_gpu()`
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L116)

Calls:
- `gpu_copy_matrix_h2d(..., fn_T, d_fn_T)`
- `gpu_copy_matrix_h2d(..., fp_T, d_fp_T)`

Direction:
- CPU -> GPU

Payload:
- finite-temperature occupation vectors

Why it exists:
- occupations are still formed and owned on the CPU side

Residency impact:
- moderate, but secondary to the eigensystem pullback itself


### T6. Normalization weights refresh in `compute_densit_gpu()`
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L122)

Call:
- `gpu_copy_matrix_h2d(..., wdcori, d_wdcori_persist)`

Direction:
- CPU -> GPU

Payload:
- normalization weights

Why it exists:
- weights are refreshed from host arrays

Residency impact:
- small transfer


### T7. Transient upload of `RVqp` and `RUqp` in `compute_densit_gpu()`
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L162)

Calls:
- `gpu_copy_matrix_h2d(..., p_RVqp, d_RVqp)`
- `gpu_copy_matrix_h2d(..., p_RUqp, d_RUqp)`

Direction:
- CPU -> GPU

Payload:
- quasiparticle amplitudes for the density kernel

Why it exists:
- density construction is fed from host-side quasiparticle arrays rather than device-owned post-diagonalization state

Residency impact:
- major


### T8. Transient upload of `Kpwi` in `compute_densit_gpu()`
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L168)

Call:
- `gpu_copy_integers_h2d(..., p_Kpwi, d_kpwi)`

Direction:
- CPU -> GPU

Payload:
- active-state map for density construction

Why it exists:
- `Kpwi` is still built and owned on the CPU side

Residency impact:
- major because it is part of the same broken post-diagonalization ownership chain


### T9. Partial density pullback for normalization
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L192)

Calls:
- `gpu_get_matrix_d2h(..., d_ro_persist, ro)`
- `gpu_get_matrix_d2h(..., d_dro_persist, dro)`

Direction:
- GPU -> CPU

Payload:
- unnormalized `ro`
- unnormalized `dro`

Why it exists:
- CPU computes `Sumnz`, `DNFactor`, `varmas`, and related normalization scalars

Residency impact:
- major


### T10. Full density-field pullback after GPU normalization
Location:
- [hfbtho_densit_gpu.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_densit_gpu.f90#L217)

Calls:
- `gpu_get_matrix_d2h(..., d_ro_persist, ro)`
- `gpu_get_matrix_d2h(..., d_tau_persist, tau)`
- `gpu_get_matrix_d2h(..., d_dro_persist, dro)`
- `gpu_get_matrix_d2h(..., d_dj_persist, dj)`
- `gpu_get_matrix_d2h(..., d_aka_persist, aka)`
- `gpu_get_matrix_d2h(..., d_nablar_persist, nablar)`
- `gpu_get_matrix_d2h(..., d_nablaz_persist, nablaz)`
- `gpu_get_matrix_d2h(..., d_szfi_persist, szfi)`
- `gpu_get_matrix_d2h(..., d_sfiz_persist, sfiz)`
- `gpu_get_matrix_d2h(..., d_srfi_persist, srfi)`
- `gpu_get_matrix_d2h(..., d_sfir_persist, sfir)`

Direction:
- GPU -> CPU

Payload:
- all normalized density-like fields used by later CPU logic

Why it exists:
- CPU `expect()` reductions still operate on host arrays
- CPU-side logic outside the density kernel still expects host-visible field arrays

Residency impact:
- this is the second largest remaining structural pullback after the eigensystem return


### T11. `rk` and `ak` host -> device upload before Gogny kernel launch
Location:
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90#L412)

Calls:
- `gpu_copy_matrix_h2d(..., Main_State%rk, Main_State%d_rk)`
- `gpu_copy_matrix_h2d(..., Main_State%ak, Main_State%d_ak)`

Direction:
- CPU -> GPU

Payload:
- configuration-space density matrix `rk`
- pairing tensor `ak`

Why it exists:
- `rk` and `ak` are still built on the CPU in `hfbdiag()`

Residency impact:
- major


### T12. Basis-index refresh inside Gogny
Location:
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90#L427)

Calls:
- `gpu_copy_integers_h2d(..., nz, Main_State%d_nz)`
- `gpu_copy_integers_h2d(..., nr, Main_State%d_nr)`
- `gpu_copy_integers_h2d(..., nl, Main_State%d_nl)`
- `gpu_copy_integers_h2d(..., ns, Main_State%d_ns)`

Direction:
- CPU -> GPU

Payload:
- basis index arrays

Why it exists:
- defensive refresh inside the Gogny path

Residency impact:
- moderate to small, but still avoidable once ownership is clarified


### T13. Debug counter pullback in Gogny
Location:
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90#L535)

Call:
- `gpu_copy_integers_d2h(1, d_debug_count, debug_count_gpu)`

Direction:
- GPU -> CPU

Payload:
- one debug counter

Why it exists:
- debugging

Residency impact:
- negligible


### T14. `brout` device -> host after GPU Gogny packing
Location:
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90#L560)

Call:
- `gpu_get_matrix_d2h(..., Main_State%d_brout, brout)`

Direction:
- GPU -> CPU

Payload:
- packed HFB output vector `brout`

Why it exists:
- temporary compatibility with later host-side logic

Residency impact:
- major


### T15. Exchange-count debug pullback
Location:
- [hfbtho_gogny.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_gogny.f90#L566)

Call:
- `gpu_copy_integers_d2h(..., d_exc_count, exc_count)`

Direction:
- GPU -> CPU

Payload:
- debug accounting array

Why it exists:
- debugging / diagnostics

Residency impact:
- negligible for the residency roadmap


### T16. `brin` device -> host after GPU Broyden
Location:
- [hfbtho_solver.f90](/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/code/src/hfbtho_solver.f90#L5248)

Call:
- `gpu_get_matrix_d2h(..., Main_State%d_brin, brin)`

Direction:
- GPU -> CPU

Payload:
- mixed HFB input vector `brin`

Why it exists:
- the host copy is kept for downstream reads and next-iteration startup

Residency impact:
- major


## The Three Biggest Residency Breaks

### Break A: Full eigensystem pullback after GPU `hfbdiag`
Why it matters:
- it forces downstream logic to remain CPU-owned
- it leads directly to host-side construction of `rk` / `ak`

### Break B: Full density-field pullback in `compute_densit_gpu()`
Why it matters:
- `expect()` and normalization remain host-driven
- all density-like arrays become host-authoritative again

### Break C: `rk` / `ak` host re-upload into Gogny
Why it matters:
- it creates the exact round-trip that true GPU residency must eliminate


## Best First Target

The best first implementation target remains:

**Post-diagonalization ownership redesign**

That means:
- decide what compact data, if any, must remain CPU-visible after GPU diagonalization
- prepare device-native construction of `rk` / `ak`
- avoid designing around a permanent full eigenvector pullback

Why this comes first:
- it is upstream of both the density re-upload problem and the Gogny `rk` / `ak` re-upload problem
- fixing it reduces multiple downstream transfers at once


## What Is Static vs Dynamic in This Audit

### Static baseline complete
This note establishes:
- exact transfer call sites
- exact direction
- why each transfer exists

### Still pending
The following Milestone A work is still open:
- add runtime timing around these transfers
- estimate actual bytes moved per representative Gogny case
- rank transfers by measured cost, not just architectural importance


## Recommended Next Action

Implement runtime transfer instrumentation for:
- T1
- T4
- T7/T8
- T9/T10
- T11
- T14
- T16

Those are the transfers most likely to dominate the remaining residency gap.
