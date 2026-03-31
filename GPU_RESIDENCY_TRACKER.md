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

Golden-reference switch:
- set `HFBTHO_RKAK_GOLDEN_MODE=capture` or `compare` together with:
- `HFBTHO_RKAK_GOLDEN_ITER`
- `HFBTHO_RKAK_GOLDEN_IT`
- `HFBTHO_RKAK_GOLDEN_IB`
- `HFBTHO_RKAK_GOLDEN_PATH`
- This targets one selected `rk` / `ak` block column at the exact CPU construction boundary inside `hfbdiag()`.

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
- [x] Post-diagonalization qp-vector ownership moved to the GPU default path
- [x] Iterative `hfbdiag(it,0)` no longer rebuilds the host canonical density matrix unless a CPU reference path actually needs it
- [x] Iterative GPU `hfbdiag(it,0)` now pulls back only positive-energy qp columns and qp eigenvalues, not full block eigensystems
- [x] Validated even-even GPU production path now reduces iterative post-diagonalization D2H to qp scalar metadata (`pn`, `Eqp`) only
- [x] Even-even zero-temperature Gogny `hfbdiag(it,0)` now keeps qp scalar metadata on the GPU and solves `ALambda()` from device-resident qp scalars
- [x] Validated even-even zero-temperature Gogny steady loop now reaches `H2D=0`, `D2H=64` (constraint tail only)
- [x] Iterative odd/blocking `hfbdiag(it,0)` now narrows metadata-only pullback to non-blocked blocks when the blocked block is already known
- [x] Structural post-`hfbdiag()` qp metadata now persists on the GPU for the finite-range path
- [x] Zero-temperature Gogny path no longer uploads qp metadata in the steady iterative loop
- [x] GPU-native `rk` / `ak` construction implemented for the active Gogny GPU path
- [x] Narrow `rk` / `ak` golden-reference harness added at the CPU construction boundary
- [x] Persistent qp bundle now includes `Kqp` and finite-temperature occupations
- [x] First GPU shadow build for one `rk` / `ak` block matches the CPU golden reference
- [x] Whole-isospin GPU shadow comparison matches CPU `rk` / `ak` to roundoff
- [x] Optional GPU takeover mode can replace host `rk` / `ak` block columns without changing convergence
- [x] Optional direct device-fill mode removes the `iter.rk` / `iter.ak` upload in takeover runs
- [x] GPU `rk` / `ak` takeover is now the default GPU path, with env opt-out only
- [x] Default GPU path no longer forms the host `ak` algebra inside `hfbdiag()` unless a CPU reference is explicitly needed
- [x] Density kernel now reuses persistent GPU qp buffers instead of per-call allocate/free churn
- [x] Density path no longer re-uploads `RVqp` / `RUqp` / `Kpwi`
- [x] Density path no longer re-uploads `fn_T` / `fp_T`
- [x] Normalization scalars computed on GPU
- [x] Iterative `expect()` scalar reductions now run from GPU reductions on the validated direct-Coulomb production slices
- [x] Main iteration path now uploads host `rk` / `ak` before `gamdel_gogny()`, not inside it
- [ ] `gamdel_gogny()` no longer uploads host `rk` / `ak`
- [x] `gamdel_gogny()` no longer re-uploads persistent Gogny basis quantum numbers (`nz/nr/nl/ns`)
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
- A one-shot golden-reference harness now captures or compares a selected `rk` / `ak` block column directly inside `hfbdiag()` without enabling a broad dump path.
- First validated reference:
- capture run `audit_runs/cr50_rkak_golden_capture1`
- compare run `audit_runs/cr50_rkak_golden_compare1`
- current Cr50 neutron block-1 iteration-1 comparison returns exact agreement:
- `max|drk| = 0`
- `max|dak| = 0`
- The persistent post-`hfbdiag()` qp bundle now also carries `Kqp` and `f_T`, which are part of the CPU-side `rk` / `ak` bookkeeping.
- `compute_densit_gpu()` now consumes those persistent thermal arrays instead of uploading `fn_T` / `fp_T` itself every iteration.
- Reference successful audit run for that metadata shift:
- `audit_runs/cr50_release_qpmeta1`
- A first GPU shadow builder for one selected `rk` / `ak` block now runs after post-`hfbdiag()` qp sync and compares against the saved block golden file.
- Reference successful shadow-compare run:
- `audit_runs/cr50_rkak_golden_compare2`
- current Cr50 neutron block-1 iteration-1 shadow comparison is at roundoff:
- `max|drk| = 0`
- `max|dak| = 6.94e-18`
- The GPU block builder has now been widened to compare every active block in both isospin channels during a run.
- Reference successful whole-path shadow run:
- `audit_runs/cr50_rkak_shadow_all2`
- The validated GPU `rk` / `ak` takeover path is now the normal Gogny GPU path.
- `hfbdiag()` still computes the host density matrix `hfbcan` needed by the canonical basis, but on the default GPU path it no longer forms the host pairing-density algebra just to overwrite it later.
- The CPU-side `rk` / `ak` reference is still built when it is actually needed:
- when GPU takeover is disabled,
- when `HFBTHO_RKAK_SHADOW_ALL=1`,
- or when the one-shot golden-reference block target is enabled.
- Reference successful runs for the host-loop split:
- quiet default path: `audit_runs/cr50_rkak_hostsplit_default1`
- whole-path shadow validation: `audit_runs/cr50_rkak_hostsplit_shadow1`
- transfer-audit confirmation: `audit_runs/cr50_rkak_hostsplit_audit1`
- The full `gamdel_gogny.brout` device-to-host copy has now been removed from the normal GPU mixing path.
- Host `brout` is refreshed only in the explicit no-mixing fallback, where `brin=brout` still consumes the CPU vector.
- Reference successful audit run for that cut:
- `audit_runs/cr50_brinbrout_trim_audit1`
- On the Cr50 D1S reference case, iteration-1 D2H traffic dropped from `367040` bytes to `324320` bytes with unchanged final `ehfb = -542.724908`.
- Across the Cr50 reference trajectory, whole-isospin shadow comparisons stay at roundoff:
- `max|drk| = 0`
- typical `max|dak| ~ 1e-16`
- An optional GPU takeover mode now overwrites the host `rk` / `ak` columns with GPU-built blocks and still converges to the same Cr50 result.
- Reference successful takeover run:
- `audit_runs/cr50_rkak_takeover1`
- A further direct device-fill step now writes those same GPU-built blocks into `d_rk` / `d_ak` and allows the main loop to skip the old `iter.rk` / `iter.ak` upload in takeover mode.
- Reference successful takeover + audit run:
- `audit_runs/cr50_rkak_takeover2`
- In that audited run, the Cr50 case still ends at `ehfb = -542.724908`, while `iter.rk` / `iter.ak` are absent from the transfer log.
- The validated GPU takeover path is now the default in this branch for GPU runs; `HFBTHO_RKAK_GPU_TAKEOVER=0` remains as a conservative off-switch.
- Reference successful default-path audit run:
- `audit_runs/cr50_rkak_default1`
- Reference successful quiet default-path run:
- `audit_runs/cr50_rkak_default2`
- The steady GPU loop now keeps `d_brin` authoritative across iterations and skips the old `iter.brin` host-to-device upload.
- Reference successful audit run for that cut:
- `audit_runs/cr50_brin_ready_audit1`
- In that audited run, `iter.brin` is absent from the transfer log and the Cr50 D1S case still ends at `ehfb = -542.724908`.
- A first `expect()` shadow-reduction slice is now in place for the basic coordinate-space observables:
- particle numbers,
- raw rms numerators,
- raw quadrupole / hexadecapole numerators,
- kinetic energies.
- Reference successful shadow-validation run:
- `audit_runs/cr50_expect_shadow_basic1`
- In that run, the GPU reductions match the CPU loop at roundoff (`~1e-13` to `1e-14` on Cr50), while the production path remains quiet and unchanged in:
- `audit_runs/cr50_expect_cleanup_default1`
- The `expect()` shadow path now also covers the local pairing terms `ept(1:2)` and `del(1:2)` before finite-range / Coulomb additions.
- Reference successful shadow-validation run:
- `audit_runs/cr50_expect_shadow_pairing1`
- On the Cr50 D1S reference case, the local pairing shadow matches exactly to print precision (`max|dept| = 0`, `max|ddel| = 0`) with unchanged final `ehfb = -542.724908`.
- The `expect()` shadow path now also covers the D1S local EDF energy bundle:
- `EVOL_rho_tau`
- `EVOL_rho_rho`
- `ESURF_rho_DELTA_rho`
- `ESURF_NABLA_rho_NABLA_rho`
- `ESO_rho_NABLA_J`
- `ESO_NABLA_rho_J`
- `ETENS`
- `EExtra`
- Reference successful shadow-validation run:
- `audit_runs/cr50_expect_shadow_localedf1`
- On the Cr50 D1S reference case, that local EDF bundle matches the CPU loop at roundoff (`max|dE| ~ 1e-12` or better per iteration) with unchanged final `ehfb = -542.724908`.
- A conservative iterative `expect()` GPU takeover mode now exists for the no-Coulomb, non-fitting production path. In that mode:
- the iterative basic observables,
- local pairing terms,
- and D1S local EDF bundle
- are taken directly from GPU reductions, while the CPU keeps only the light `ro`-based mesh pass needed for moments and final scalar assembly.
- Reference successful audit run:
- `audit_runs/cr50_expect_takeover1`
- On the Cr50 D1S reference case, the iterative density mirror collapses from the full 11-field pullback to `ro` only, cutting per-iteration D2H from `324320` bytes to `68320` bytes while preserving `ehfb = -542.724908`.
- The full host density bundle is still copied back once on the final print/output path.
- The same iterative GPU `expect()` takeover path is now validated on both direct-Coulomb substitution branches:
- `coulom()` with positive `number_Legendre`, reference runs:
- `audit_runs/cr50_coulomb_expect_takeover1`
- `audit_runs/cr50_coulomb_defaultcheck1`
- `coulom1()` with negative `number_Legendre`, reference runs:
- `audit_runs/cr50_coulom1_expect_takeover1`
- `audit_runs/cr50_coulom1_defaultcheck1`
- In the `coulom()` branch, the iterative host mirror stays at `ro` only and preserves the final `ehfb = -430.690578`.
- In the `coulom1()` branch, the iterative host mirror stays at `ro + dro` only and preserves the final `ehfb = -430.689916`.
- With those direct-Coulomb slices validated, `HFBTHO_EXPECT_GPU_TAKEOVER` is now default-on for the iterative GPU production path; `HFBTHO_EXPECT_GPU_TAKEOVER=0` remains as the conservative off-switch.
- The pure no-Coulomb iterative path now also removes the last density-field device-to-host pullback from `expect()`.
- A new GPU `ro`-scalar reduction covers:
- `E_EXT_FIELD`
- `tempE_Crho0`
- `tempREARR`
- so the no-Coulomb production loop no longer needs even the `ro` mirror during iterations.
- Reference successful audit run:
- `audit_runs/cr50_nocoul_zero_d2h_audit1`
- On that Cr50 D1S no-Coulomb reference case, iteration-1 D2H drops further from `68320` bytes to `42720` bytes, and the remaining iterative D2H is just `gamdel.brin_after_broyden`.
- Production GPU `hfbdiag()` now builds each block HFB matrix directly from device-resident `d_brin` before diagonalization, instead of first reconstructing the block from host `brin`.
- That change allows GPU Broyden to keep `d_brin` authoritative through the iteration boundary and reduces the post-Broyden readback to the constraint tail only.
- On the no-Coulomb Cr50 D1S reference case:
- `audit_runs/cr50_brin_tail_audit2`
- iteration-1 D2H now drops again from `42720` bytes to `64` bytes
- The final even-even scalar-only host residue in `hfbdiag(it,0)` is now gone on the validated zero-temperature Gogny path.
- `hfbdiag()` still diagonalizes each block on the GPU, but the per-state occupation/eigenvalue metadata is retained on-device and fed into a GPU-assisted zero-temperature `ALambda()` Newton solve instead of being pulled back block-by-block.
- Reference successful zero-copy steady-loop audit run:
- `audit_runs/cr50_fullres_batch1`
- On that Cr50 D1S no-Coulomb reference case:
- steady iteration-2 traffic is now `H2D=0 bytes`, `D2H=64 bytes`
- final `ehfb = -542.724909`
- Direct-Coulomb sanity remains preserved after the same `hfbdiag()` change:
- `audit_runs/cr50_coulomb_fullres_batch1`
- final `ehfb = -430.690578`
- The active odd Gogny blocked path still validates end-to-end after this change:
- `audit_runs/cr49_gogny_block_fullres_batch1`
- final `ehfb = -510.866754`
- What still remains physically host-coupled is narrower now:
- odd/blocking overlap tracking still needs host-visible qp columns on the actually blocked block
- final output / maximal-canonical passes still rebuild host-visible qp structures by design
- and the only steady iterative D2H in that slice is `gamdel.brin_constraints`
- The next `hfbdiag()` narrowing step now applies the metadata-only path to odd/blocking iterations as well, but only on non-blocked blocks and only once the blocked block is already known.
- This preserves host qp columns where the blocking overlap physics actually uses them while shrinking the non-blocked surface toward the validated even-even behavior.
- Reference even-even revalidation after this change:
- `audit_runs/cr50_oddnarrow_evencheck1`
- `audit_runs/cr50_oddnarrow_evenaudit1`
- On the Cr50 D1S reference case, the final `ehfb` remains `-542.724908` and the steady iterative audit remains `H2D=0`, `D2H=18544`.
- Reference odd Gogny blocked validation after this change:
- `audit_runs/cr49_gogny_block_quick1`
- On that reduced-tolerance Cr49 D1S blocked run, the GPU path reaches the blocking output stage and ends without errors with final `ehfb = -510.866754`.
- A separate blocked GPU validation on the non-Gogny SKM* path currently fails later in the GPU density path, outside the new `hfbdiag()` narrowing itself:
- `audit_runs/ca49_blockconf_audit1`
- The immediate next frontier for odd/blocking Gogny residency is therefore no longer blanket qp-column pullback inside `hfbdiag()`, but the remaining blocked-block device/host bookkeeping itself.
- The broader blocked GPU stability issue outside the active Gogny path is now isolated separately in the SKM* `densit`/GPU `rkak` branch.
- The same device-built `hfbdiag()` path was sanity-checked on the direct-Coulomb substitution slices:
- `audit_runs/cr50_coulomb_brin_tail_check1`
- `audit_runs/cr50_coulom1_brin_tail_check1`
- The remaining host-side `hfbdiag(it,0)` dependency was traced more carefully after an earlier failed “eigenvalues + occupations only” experiment.
- The live iterative path still needs the positive-energy Bogoliubov columns on the CPU for:
- blocking overlap tracking,
- qp occupation bookkeeping,
- and CPU-reference `rk` / `ak` shadow modes.
- It does not need the full `2nd x 2nd` eigensystem or the canonical-density reconstruction during the steady GPU path.
- That split is now implemented:
- `hfbdiag(it,0)` skips the host `hfbcan` / `Canonical()` rebuild unless `icanon /= 0` or a CPU reference mode explicitly needs it.
- the GPU bridge now returns only the positive-energy qp columns and qp eigenvalues on the iterative path.
- Reference successful quiet run for this split:
- `audit_runs/cr50_hfbdiag_iter_split1`
- Reference successful audited run for this split:
- `audit_runs/cr50_hfbdiag_iter_split_audit1`
- On the Cr50 D1S no-Coulomb reference case:
- final `ehfb` remains `-542.724908`
- steady-state iterative `H2D` remains `0` bytes
- steady-state iterative `hfbdiag()` D2H is now `289352` bytes of qp columns/eigenvalues plus the `64`-byte `gamdel.brin_constraints` tail
- compared with an estimated old full block-eigensystem pullback of `578704` bytes per steady iteration for the same case
- For the validated even-even GPU production slice, the post-diagonalization boundary is now tighter still.
- Since the steady even-even loop does not need blocked-state overlap tracking or host-side qp columns, `hfbdiag(it,0)` now has a metadata-only path that pulls back only:
- `pn(k)` per qp state
- `Eqp(k)` per qp state
- while keeping the device qp bundle authoritative on the GPU.
- Reference successful quiet run:
- `audit_runs/cr50_eveneven_metadata1`
- Reference successful audited run:
- `audit_runs/cr50_eveneven_metadata_audit2`
- On the Cr50 even-even D1S no-Coulomb reference case:
- final `ehfb` remains `-542.724908`
- steady-state iterative `H2D` remains `0` bytes
- steady-state iterative D2H drops from `289416` bytes to `18544` bytes
- of that, `18480` bytes are `hfbdiag.pn` + `hfbdiag.qp_eigenvalues`
- and the remaining `64` bytes are `gamdel.brin_constraints`
- This validated slice is now effectively free of bulk qp-vector pullback in the steady loop.
- Both preserve the earlier reference energies:
- `ehfb = -430.690578` for `coulom()`
- `ehfb = -430.689916` for `coulom1()`
- Fixed mesh/geometry arrays are now also cached persistently on the GPU:
- `wdcori`
- `wdcor`
- `fh`
- `fl`
- external-field mesh values
- Reference successful audit run:
- `audit_runs/cr50_meshcache_audit1`
- On the Cr50 D1S no-Coulomb reference case:
- the one-time mesh uploads occur only during the first setup-heavy iteration
- final `ehfb` remains `-542.724908`
- steady-state iteration-2 traffic is now `H2D=87952` bytes and `D2H=64` bytes
- `gamdel_gogny()` no longer re-uploads the persistent Gogny basis quantum numbers (`nz/nr/nl/ns`) inside the iterative hot path.
- Reference successful audit run:
- `audit_runs/cr50_gognyconst_trim_audit2`
- On the same Cr50 D1S no-Coulomb reference case:
- final `ehfb` remains unchanged and the solver ends without errors
- steady-state iteration-2 traffic drops again from `H2D=87952` bytes to `H2D=85312` bytes while `D2H=64` bytes is unchanged
- That leaves the steady-state H2D loop entirely dominated by the post-`hfbdiag()` qp bundle:
- The final `hfbdiag()` qp-vector residency bug was a block-offset ownership error in the GPU block-diagonalization loop.
- During the first per-block GPU `hfbdiag()` pass, extracted device `U/V` data was being written with a stale offset, so later blocks overwrote earlier qp slices in the persistent device qp bundle.
- Fix:
- a dedicated cumulative diagonalization-loop offset is now advanced per block before qp extraction/writeback,
- the corrected device qp bundle remains stable through the rest of `hfbdiag()`,
- and the GPU path no longer needs the old host `RVqp` / `RUqp` upload in the default production loop.
- Reference successful validation runs:
- `audit_runs/cr50_qpvec_device_shadow_fix1`
- `audit_runs/cr50_qpvec_device_audit_fix1`
- `audit_runs/cr50_default_qpdevice1`
- On the no-Coulomb Cr50 D1S reference case with no special env flags:
- the solver still ends without errors,
- final `ehfb` remains `-542.724908`,
- steady-state iterative traffic is now `H2D=5280` bytes and `D2H=64` bytes.
- At this point, `hfbdiag()` is effectively complete for the validated production GPU path:
- block HFB matrices are built directly from `d_brin`,
- per-block GPU diagonalization produces the authoritative device qp vectors,
- the persistent device qp bundle survives the full `hfbdiag()` lifecycle correctly,
- and the old `RVqp` / `RUqp` host sync has been removed from the steady-state loop.
- The remaining steady-state H2D traffic after this fix is compact metadata, not bulk qp-vector motion:
- For the active finite-range Gogny path, that compact metadata has now been split into:
- structural metadata that does not change iteration to iteration (`Kpwi`, `Kqp`)
- and thermal occupations that only matter when `switch_on_temperature` is active (`fT`)
- The GPU state layer now keeps `Kpwi` / `Kqp` persistent once they have been synchronized for the current qp capacity, and leaves device `fT` zeroed when temperature is off.
- Reference successful validation runs:
- `audit_runs/cr50_qpmeta_trim1`
- `audit_runs/cr50_coulomb_qpmeta_check1`
- On the validated Cr50 D1S no-Coulomb reference case:
- final `ehfb` remains `-542.724909`
- steady-state iterative traffic is now `H2D=0` bytes and `D2H=64` bytes
- On the direct-Coulomb sanity check:
- final `ehfb` remains `-430.690578`
- This means the active zero-temperature Gogny production loop is now fully GPU-resident in steady state, except for the `64`-byte constraint-tail readback.
- `hfbdiag.Kpwi`
- `hfbdiag.Kqp`
- `hfbdiag.fT`
- `RVqp`
- `RUqp`
- `Kpwi`
- `Kqp`
- `fT`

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
- [x] Add a narrow golden-reference hook for one selected block / isospin / iteration
- [x] Prove one GPU shadow block against the saved CPU golden reference
- [x] Prove the whole active isospin path against CPU `rk` / `ak`
- [x] Validate an optional GPU takeover mode on a full Gogny run
- [x] Implement device-side construction of `rk` for the active Gogny path
- [x] Implement device-side construction of `ak` for the active Gogny path
- [ ] Remove the now-redundant host-side `rk` / `ak` construction work from `hfbdiag()`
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
- [x] Remove transient upload of `fn_T`
- [x] Remove transient upload of `fp_T`
- [ ] Keep a debug switch for old path vs new path comparison
- [x] Add a light-host-mirror mode that refreshes `ro` only during the iterative GPU-takeover path

### 5. Normalization Residency
- [x] Compute particle-number normalization sums on GPU
- [ ] Compute `Sumnz` on GPU
- [ ] Compute `DNFactor` on GPU
- [ ] Compute `varmas` on GPU
- [ ] Return only compact scalar summaries to CPU if needed
- [x] Remove `ro` / `dro` copy-back used only for normalization

### 6. `expect()` GPU Reductions
- [ ] Define compact scalar output layout for GPU reductions
- [x] Add a shadow-validation path for basic coordinate-space observables
- [x] Add a shadow-validation path for local pairing observables
- [x] Add a shadow-validation path for the D1S local EDF energy bundle
- [x] Add an optional iterative GPU-takeover path for the no-Coulomb, non-fitting production loop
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
- [x] Remove host -> device copy of `rk` in `gamdel_gogny()` on the normal path
- [x] Remove host -> device copy of `ak` in `gamdel_gogny()` on the normal path
- [x] Remove `iter.rk` / `iter.ak` upload in optional GPU takeover mode
- [x] Remove `iter.rk` / `iter.ak` upload in the default GPU path

### 8. Mixing-State Residency
- [ ] Keep `d_brout` authoritative through full packing path
- [ ] Remove default device -> host copy of `brout`
- [x] Keep `d_brin` authoritative after GPU Broyden
- [ ] Remove default device -> host copy of `brin`
- [x] Ensure next iteration starts from device-owned `d_brin`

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
