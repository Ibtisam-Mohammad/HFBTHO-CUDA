# Gogny Extreme GPU Residency Roadmap

## Purpose

This document is the Gogny-only execution plan for pushing HFBTHO toward extreme speedup and full GPU residency across all Gogny cases.

The goal is not just "GPU kernels exist." The goal is that the iterative Gogny solve behaves like a GPU-resident physics pipeline:

- CPU sets up the problem, launches coarse phases, checks convergence, and writes output.
- GPU owns the hot-loop state: HFB matrix inputs, quasiparticle data, densities, finite-range fields, traces, Broyden history, and convergence scalars.
- Host/device transfers are either eliminated from steady iterations or documented as intentionally low-frequency boundaries.
- Every Gogny variant has an explicit correctness gate before a GPU path becomes default.

This is intentionally stricter than the current default behavior. The current branch has made major progress, but "all Gogny forms" still requires separate work for constrained, odd, finite-temperature, WEL/restart, Coulomb-Gaussian, and final-observable paths.

## Gogny Scope

### Force Family

The finite-range Gogny path in this source is the priority path:

| Force/input form | Current treatment | Notes |
|---|---|---|
| `D1` | Gogny finite-range with conservative fallback | Explicit Cr50 `n00=8` baseline added in HFB-8. The D1S-promoted finite-range GPU field/pack path is not force-family safe for D1, so non-D1S Gogny forces now stay on the CPU-owned finite-range fallback unless shadow-debugged. |
| `D1p` | Gogny finite-range with conservative fallback | Explicit Cr50 `n00=8` baseline added in HFB-9. Like D1, this is coverage evidence for the CPU-owned finite-range fallback, not a GPU-resident force-family promotion. |
| `D1S` | Primary audited Gogny force | Current validation and performance work has focused here. |
| `D1N` | Gogny finite-range with conservative fallback | Explicit Cr50 `n00=8` baseline added in HFB-10. This closes the built-in non-D1S force-parameter coverage items except `READ`, while keeping D1N on fallback pending force-specific GPU field validation. |
| `READ` / restart finite-range content | Restart-dependent | Must preserve saved finite-range matrices and device constant ownership. |
| Future/user finite-range parameter sets | Same architecture if mapped to `finite_range` | Treat as Gogny only after parameter loading and Gaussian constant copying are verified. |

### Physics and Runtime Variants

All Gogny work should be tracked by variant, not by one representative run:

| Variant | Examples | Why it matters for residency |
|---|---|---|
| Even-even, zero temperature, unconstrained | D1S Cr50-like and Dy/Pb cases | Cleanest production path and best first target for full residency. |
| Even-even with Coulomb options | `icou=-5..2` | Coulomb Gaussian and substitution branches add extra fields/traces. |
| Constrained and fission paths | multipole constraints, neck constraints, fragment properties | Lagrange state and collective observables currently create host-owned tails. |
| Odd-A specific blocking | odd neutron or odd proton with requested blocked level | Needs blocked-block candidate selection and overlap scoring on GPU. |
| Odd-A automatic blocking | search over blocking candidates | Needs repeated candidate loops without broad qp pullbacks. |
| Odd-odd blocking | neutron plus proton blocking | Hardest blocking path because both isospin channels can carry special state. |
| Finite temperature | `switch_on_temperature` | Occupations and entropy/free-energy terms are CPU-coupled today. |
| Weak pairing / pairing collapse | small or vanishing pairing gaps | Must preserve selection, chemical-potential, and numerical-stability behavior. |
| WEL/restart/read paths | `wel_file_read_attempted`, binary restarts, `READ` | Host-visible loaded state must be mirrored or reconstructed on device. |
| THO / basis-shape variants | `switch_to_THO`, large oscillator spaces | Setup and final basis transforms may dominate if not isolated from the hot loop. |
| Projection / collective extras | PNP, AMP, collective inertia, localization, fission fragments | Usually final or auxiliary paths, but they can dominate production workflows. |

## Current Audited State

The large-basis Gogny audit series established a strong baseline but also showed where the next real speedups must come from.

| Case/mode | Time | Result | Interpretation |
|---|---:|---|---|
| `run_000014` CPU-Gogny control | 1175 s | energy diff about `-2.1e-5`, 94/96 rows | CPU reference for the large Gogny path. |
| `run_000014` GPU-Gogny opt-in | 590 s | matched CPU-authoritative control | First major finite-range GPU win, about `2.0x`. |
| `run_000014` large GPU density | 513 s | correct | Removed a major density-side blocker. |
| `run_000014` default GPU promoted | 470 s | correct | GPU Gogny and large density became default for eligible cases. |
| `run_000014` large finite-range GPU `brout` pack | 434 s | correct, best audited large run | Current large-case speedup about `2.7x` vs CPU-Gogny. |
| `run_000014` guarded large-HFB device-QP mode | 548-641 s | correct but slower | More GPU activity did not mean faster execution because qp-column D2H traffic and orchestration increased. |

The current best large run is correct enough to use as the performance baseline for future Gogny optimization:

- status: `ended_without_errors`
- elapsed: `434 s`
- final energy diff: `-2.30000000556e-05`
- row count: `94/96`, already identified as earlier convergence rather than a new physics mismatch
- GPU memory range: about `2658-4536 MiB`
- GPU utilization shape: bursty, with high peaks

The bursty GPU shape is real, but the audit does not support the simple hypothesis that PCIe bandwidth alone is the dominant cost. The larger issue is ownership fragmentation: CPU-owned HFB diagonalization for large cases, CPU Broyden fallback, `rk/ak` bridges, finite-temperature/blocking gates, and final observable paths break the workflow into GPU bursts separated by CPU orchestration.

### 2026-04-19 Truth-Set Update

The phase-7 truth-set runner now includes `sn120_d1s_n20_nocoul` as a large even-even D1S performance target. A regression in the large GPU-density allocation path was exposed first: partial device allocations could leave null pointers active and stop at iteration 1. The repaired path now validates persistent device state before launching density kernels.

Latest Sn120 measurements:

| Mode | Time | Result | GPU shape and transfers | Interpretation |
|---|---:|---|---|---|
| GPU default | 480.0 s | `ended_without_errors`, `ehfb=-1385.166935` | bursty, max memory 4210 MiB | Large case no longer aborts and is correct against the available CPU trajectory. |
| GPU audit | 489.5 s | same final energy, 94 rows | sustained, H2D 2067.5 MiB, D2H 246.1 MiB | Audit overhead is small; transfers remain large enough to target. |
| CPU-Gogny control | 1243.5 s | `ended_without_errors`, `ehfb=-1385.166933`, 94 rows | no audited transfer copies | Completed final CPU reference; GPU-default is `2.591x` faster with final energy delta about `-2.0e-6`. |
| GPU audit with device-built `rk/ak` | 441.2 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | bursty, H2D 426.7 MiB, D2H 246.1 MiB | Steady `expect_fr.rk/ak` uploads removed; speedup is `2.818x` over CPU-Gogny and `1.109x` over prior audit. |
| GPU default with device-built `rk/ak` | 433.6 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | bursty, max memory 3795 MiB | Current best Sn120 default; speedup is `2.868x` over CPU-Gogny and `1.107x` over prior default. |
| Large device-HFB/device-QP audit with GPU Broyden and device scalar metadata | 454.5 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Broad HFB/Broyden bridges are removed, but per-block GPU diagonalization/orchestration is still slower than the 441.2 s audit baseline. |
| Large device-HFB/device-QP audit with cached metadata scratch | 421.6 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | First resident large-HFB path that beats the previous Sn120 default; speedup is `2.949x` over CPU-Gogny and `1.028x` over the 433.6 s default. |
| Large device-HFB/device-QP audit with fused metadata and no terminal sync | 411.1 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Current best Sn120 resident path; speedup is `3.025x` over CPU-Gogny and `1.055x` over the previous 433.6 s default. |
| Large device-HFB/device-QP audit with batched metadata `info` copy | 404.6 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Current best Sn120 resident path; speedup is `3.073x` over CPU-Gogny and `1.072x` over the previous 433.6 s default. |
| Large device-HFB/device-QP audit with max workspace reuse | 399.9 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | First sub-400 s Sn120 resident path; speedup is `3.110x` over CPU-Gogny and `1.084x` over the previous 433.6 s default. |
| Large local-field GPU experiment with `ro`-only iterative density mirror | 382.5 s | not reproducible; later full audits failed | sustained until failure | Experimental only; do not use as a baseline or promote. |
| Large local-field GPU with stage-error tracing | 415.4 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Full Sn120 completion on 2026-04-23 with no reported CUDA stage error; normalized physics rows match the 399.9 s stable baseline exactly, but tracing overhead makes it slower and the old failure did not reproduce. |
| Large local-field GPU audit repro-check | 421.0 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Full audit rerun on 2026-04-23 also matches the 399.9 s stable baseline exactly (`rows_physics_diff_status=0`), so the blocker has moved from correctness to reproducible performance. Keep 399.9 s as the default baseline until the local-field path regains a repeatable speed advantage. |
| Combined large-`expect` + large-field repro-check A | 391.8 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 8.364 MiB | Full Sn120 rerun on 2026-04-23 restored the old `ro`-only iterative density mirror and beat the 399.9 s stable baseline by `1.021x` while matching reference physics exactly. |
| Combined large-`expect` + large-field repro-check B | 383.7 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 8.364 MiB | Second consecutive full Sn120 rerun on 2026-04-23 also completed cleanly and matched reference physics exactly; performance is now back within about `1.2 s` of the original 382.5 s fast run. |
| Experimental large-HFB stream4 stable-core repeat | 391.5 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Official campaign rerun on 2026-04-24 with `HFBTHO_HFBDIAG_BATCH_STREAMS=4`; proves the large-HFB solver bottleneck can be reduced without changing Sn120 physics. |
| Experimental large-HFB stream4 manual full Sn120 | 353.7 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 normalized rows versus stable baseline | sustained, H2D 2.393 MiB, D2H 43.840 MiB | Manual full-run confirmation on 2026-04-24; strongest end-to-end evidence so far that the sequential large-HFB eigensolver was the main remaining stable-path bottleneck. |
| Experimental stream4 + combined large-`expect` + large-field interaction | 350.1 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 8.364 MiB | Official campaign rerun on 2026-04-24 showing the stream4 large-HFB candidate composes cleanly with the fast combined large path. |
| Experimental stream4 + combined large-`expect` + large-field repeat | 356.0 s | `ended_without_errors`, `ehfb=-1385.166935`, 94/94 reference rows | sustained, H2D 2.393 MiB, D2H 8.364 MiB | Second official Sn120 campaign rerun on 2026-04-24; confirms the stream4+combined path is no longer a one-off. |
| Experimental stream4 + combined path on run_000014-style large D1S | 350.8 s | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows; legacy extracted ref still shows known 96-row mismatch | sustained, H2D 2.393 MiB, D2H 8.364 MiB | Official campaign rerun on 2026-04-24; branch-local comparison against the stable Sn120 baseline gives a `94/94` normalized-row match, so the interaction path now has two large-case successes. |
| Independent Zr100 CPU-Gogny control | 591.9 s | `ended_without_errors`, `ehfb=-1096.280224`, 46 rows | CPU reference, H2D 0.000 MiB, D2H 0.000 MiB | CPU-authoritative comparator for the independent large even-even no-Coulomb D1S Zr100 case; future Zr100 GPU claims should compare against this row. |
| Independent Zr100 stable large-GPU baseline after `alast` metadata fix | 258.3 s | `ended_without_errors`, `ehfb=-1096.280225`, strict row-trajectory status `0` versus CPU-Gogny | sustained, H2D 2.323 MiB, D2H 23.855 MiB | Stable large resident path is `2.292x` faster than CPU-Gogny with final printed-energy delta about `-1.0e-6`. The D2H total includes the now-audited `hfbdiag.alast_last_bound_metadata` bridge: `0.244 MiB / 9 copies`. |
| Independent Zr100 stream4+combined large D1S with cached stream workspaces and `alast` metadata fix | 195.3 s | `ended_without_errors`, `ehfb=-1096.280225`, strict row-trajectory status `0` versus CPU-Gogny | sustained, H2D 2.323 MiB, D2H 6.689 MiB | First independent large eligible Zr100 case beyond the Sn120/run_000014-style input with CPU-authoritative row-trajectory agreement. The stream4+combined candidate is `3.031x` faster than CPU-Gogny and `1.293x` faster than the stable Zr100 large-GPU baseline. D2H includes a now-audited `hfbdiag.alast_last_bound_metadata` bridge: `0.244 MiB / 9 copies`. |
| Independent Zr100 stream4+combined with device-side last-bound `alast` selection | 202.8 s | `ended_without_errors`, `ehfb=-1096.280225`, strict row-trajectory status `0` versus CPU-Gogny | sustained, H2D 2.323 MiB, D2H 6.445 MiB | Replaces the CPU-side nth-order `alast` helper with GPU value construction, repeated device minimum selection, and one scalar D2H result. This removes the broad `0.244 MiB / 9 copies` metadata bridge and keeps the CPU-authoritative row trajectory exact, but the simple device-selection implementation is `1.038x` slower than the previous `195.3 s` stream4 run. It remains `2.919x` faster than CPU-Gogny and `1.274x` faster than the stable Zr100 large-GPU baseline. |
| Independent Zr100 stream4+combined with GPU-built `enb` and host last-bound sort | 198.6 s | `ended_without_errors`, `ehfb=-1096.280225`, strict row-trajectory status `0` versus CPU-Gogny | sustained, H2D 2.323 MiB, D2H 6.567 MiB | Practical compromise between the old broad metadata bridge and the full scalar-only cleanup: the GPU now builds `enb`, only that one compact array crosses to the CPU, and the last-bound order statistic is finished on the host. This cuts the `alast` bridge in half from `0.244 MiB / 9 copies` to `0.122 MiB / 9 copies`, stays `2.980x` faster than CPU-Gogny and `1.301x` faster than the stable Zr100 large-GPU baseline, and is only `1.017x` slower than the fastest `195.3 s` stream4 candidate while avoiding the larger `202.8 s` scalar-only penalty. |
| Sn120 combined path with GPU multipole reduction and restored `ro`-only mirror | 412.5 s | `ended_without_errors`, `ehfb=-1385.166935`, observable diff versus prior stable combined Sn120 at most `4.184e-11` | sustained, H2D 2.393 MiB, D2H 9.297 MiB | 2026-04-27 validation of the new GPU `qmoment` reduction. Keeping the historical `ro`-only mirror preserves full-run stability and final observables while adding the now-audited `hfbdiag.alast_last_bound_metadata` bridge (`0.879 MiB / 65` copies) on this non-stream4 branch tip. |
| Sn120 combined path with GPU multipole reduction and attempted `mirror_none` | 395.0 s | `error_marker_seen` at iteration 91, 92 rows, no final energy | sustained until failure, H2D 2.391 MiB, D2H 0.879 MiB | 2026-04-27 canary showing that full iterative density-mirror removal is not yet safe on the large combined path. The transfer collapse proves the host `ro` bridge can be removed mechanically, but a late `k_pack_brout`/GPU-Broyden failure appears before the historical CPU fallback window. |
| Sn120 combined path with attempted `mirror_none` plus explicit post-density device sync | 43.6 s | `error_marker_seen`, no final energy | bursty, H2D 2.344 MiB, D2H 0.122 MiB | 2026-04-27 failed hypothesis test. Replacing the old `ro` D2H copy with an explicit device barrier did not stabilize `mirror_none`; it exposed an earlier CUDA failure near the Gogny field/GPU-Broyden handoff. The production path remains the validated `ro`-only mirror. |
| Sn120 combined path with attempted `mirror_none` plus per-phase Gogny sync debug | 25.3 s | `error_marker_seen`, HFB diagonalization failure before a useful phase locator | bursty, H2D 2.198 MiB, D2H 0.000 MiB | 2026-04-27 diagnostic only. The extra synchronization perturbed the run enough to fail before the finite-range phase under investigation, so it is not accepted as phase-localization evidence. |
| Sn120 combined path with guarded `mirror_none` and targeted sync-debug at iteration 91 | 420.9 s | `ended_without_errors`, `ehfb=-1385.166935`, observable diff versus stable `ro`-only combined Sn120 at most `1.294e-10` | sustained, H2D 2.393 MiB, D2H 5.749 MiB | 2026-04-28 diagnostic rerun with `HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1` and `HFBTHO_GOGNY_GPU_SYNC_DEBUG_ITER=91`. The old iteration-91 failure did not reproduce, no phase debug error was emitted, and final observables stayed at roundoff; however, the run is slower than the safe `ro`-only path on this non-stream4 branch tip. |
| Sn120 combined path with guarded `mirror_none` and no targeted sync-debug | 425.0 s | `ended_without_errors`, `ehfb=-1385.166935`, observable diff versus stable `ro`-only combined Sn120 at most `1.007e-10` | sustained, H2D 2.393 MiB, D2H 5.749 MiB | 2026-04-28 control proving that targeted sync was not the stabilizing mechanism in this rebuild. The transfer reduction is real, but the previous late failure plus the missing wall-time win mean `mirror_none` remains an opt-in reproducibility candidate, not a production default. |
| Sn120 combined path with guarded `mirror_none` repeat | 411.9 s | `ended_without_errors`, `ehfb=-1385.166935`, observable diff versus stable `ro`-only combined Sn120 at most `1.132e-10`, normalized rows match the branch-stable Sn120 rows | sustained, H2D 2.393 MiB, D2H 5.749 MiB | 2026-04-28 repeat gives the third clean full Sn120 `mirror_none` completion after the diagnostic rebuild. This is now credible Sn120 reproducibility evidence, but it is only parity with the safe `ro`-only path on this branch tip (`412.5 s -> 411.9 s`). |
| Independent Zr100 guarded `mirror_none` fast-combined candidate | 239.9 s | `ended_without_errors`, `ehfb=-1096.280225`, `46/46` rows versus CPU-Gogny, final printed-energy delta about `-1.0e-6` | sustained, H2D 2.323 MiB, D2H 4.850 MiB | 2026-04-28 independent-nucleus gate. Physics and row trajectory pass against the CPU-authoritative Zr100 reference, and the run is faster than the stable Zr100 large-GPU baseline (`252.5 s -> 239.9 s`), but slower than the existing stream4 practical best. |
| Independent Zr100 guarded `mirror_none` stream4+combined candidate | 204.6 s | `ended_without_errors`, `ehfb=-1096.280225`, `46/46` rows versus CPU-Gogny, final printed-energy delta about `-1.0e-6` | sustained, H2D 2.323 MiB, D2H 4.850 MiB | 2026-04-28 stream4 composition gate. The path is physics-clean and reduces D2H below the previous stream4 half-bridge candidate (`6.567 MiB -> 4.850 MiB`), but remains slower (`198.6 s -> 204.6 s`), so residency improved without a promotion-level speed win. |
| Sn120 guarded `mirror_none` stream4+combined candidate | 368.0 s | `ended_without_errors`, `ehfb=-1385.166935`, observable diff versus stable `ro`-only combined Sn120 at most `5.184e-11`, normalized rows match the branch-stable Sn120 rows | sustained, H2D 2.393 MiB, D2H 5.749 MiB | 2026-04-28 large Sn120 stream4 composition gate. This is faster than the current non-stream4 safe `ro`-only combined branch tip (`412.5 s -> 368.0 s`) and physics-clean, but slower than the best prior stream4+combined repeat (`356.0 s`), so mirror-none remains an opt-in residency probe rather than a default. |
| Opt-in stream4 queue-all HFB submission on Zr100 | 200.4 s | `ended_without_errors`, `ehfb=-1096.280225`, `46/46` rows versus CPU-Gogny, final printed-energy delta about `-1.0e-6` | sustained, H2D 2.323 MiB, D2H 6.567 MiB | 2026-04-28 host-orchestration hypothesis test with `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1`. Queueing all block diagonalizations before the final stream sync improved the current-binary Zr100 stream4 path over the queue-off control (`206.0 s -> 200.4 s`, `1.028x`) while preserving CPU-authoritative rows and final observables. |
| Opt-in stream4 queue-all HFB submission on Sn120 | 357.7 s | `ended_without_errors`, `ehfb=-1385.166935`, normalized rows match both CPU-Gogny and the branch-stable `ro`-only Sn120 run; final observable diff versus stable GPU at most `5.411e-11` | sustained, H2D 2.393 MiB, D2H 9.297 MiB | 2026-04-28 full Sn120 gate for the same queue-all path. It is much faster than the current non-stream4 safe `ro`-only branch tip (`412.5 s -> 357.7 s`), but it is neutral/slightly slower than the prior stream4+combined repeat (`356.0 s -> 357.7 s`). Because performance is mixed, `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1` stays opt-in instead of becoming the stream4 default. |
| Opt-in device-side `alast` last-bound selector on Zr100 | 207.7 s | `ended_without_errors`, `ehfb=-1096.280225`, `46/46` rows versus CPU-Gogny, final observable max diff versus CPU `1.0e-6` | sustained, H2D 2.323 MiB, D2H 6.445 MiB | 2026-04-28 residency hypothesis test with `HFBTHO_LAST_BOUND_DEVICE_SELECT=1` (legacy alias: `HFBTHO_LAST_BOUND_DEVICE_NTH=1`). The one-block GPU selector removes the compact `hfbdiag.alast_last_bound_metadata` spectrum pullback (`0.122 MiB / 9 copies -> scalar copies`) and keeps strict physics agreement, but it is slower than the compact host-sort path (`198.6 s -> 207.7 s`) and slower than the current queue-off control (`206.0 s -> 207.7 s`). Do not promote; the useful lesson is that this bridge's bytes are not the dominant performance blocker. |
| Opt-in stream4 queue-all with greedy stream balancing on Zr100 | 186.5 s | `ended_without_errors`, `ehfb=-1096.280225`, `46/46` rows versus CPU-Gogny, final printed-energy delta about `-1.0e-6` | sustained, active10 90.4%, max memory 4858 MiB, H2D 2.323 MiB, D2H 6.567 MiB | 2026-04-29 HFB-45 implementation test with `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1` and `HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1`. Greedy `nhfb^3` stream assignment keeps transfer volume unchanged but improves the Zr100 queue-all path (`200.4 s -> 186.5 s`, `1.075x`) and beats the prior Zr100 stream4 practical best (`195.3 s -> 186.5 s`, `1.047x`). Accepted for Zr100 as an orchestration/critical-path win; keep opt-in pending broader production/default promotion gates. |
| Opt-in stream4 queue-all with greedy stream balancing on Sn120 | 330.1 s | `ended_without_errors`, `ehfb=-1385.166935`, `94/94` rows versus CPU-Gogny, final printed-energy delta about `-2.0e-6` | sustained, active10 95.2%, max memory 4850 MiB, H2D 2.393 MiB, D2H 9.297 MiB | 2026-04-29 HFB-45 Sn120 gate for the same balanced queue-all path. The path beats the prior Sn120 queue-all run (`357.7 s -> 330.1 s`, `1.084x`) and reaches the roadmap stretch band, while preserving CPU-authoritative row agreement. This is now accepted for the tested even-even no-Coulomb large D1S path, but still opt-in pending broader production/default promotion gates. |
| Zr100 selected-column large-HFB debug shadow | 327.5 s | `ended_without_errors`, `ehfb=-1096.280225`; selected column CPU/GPU deltas at roundoff: worst emitted `max_uv=1.52101e-14`, `pn=1.18794e-14`, `eval=4.26881e-14` | sustained, active10 100.0%, max memory 5166 MiB, H2D 2.323 MiB, D2H 23.740 MiB; selected-column labels total about `0.008 MiB` over 4 inner calls | 2026-04-30 HFB-33 opt-in debug mode with `HFBTHO_QPVEC_COLUMN_SHADOW=1`, target `iter=1,it=1,ib=1,k=1`. The mode intentionally disables the large metadata batch only while the selected-column shadow is active, pulls back one V column, one U column, `pn`, and `eval`, then compares against CPU DSYEVD for the same block. A manual normalized-row check against the cached HFB-45 Zr100 CPU `reference_rows_physics.txt` gives `46/46` row agreement, and the printed energy differs from the archived CPU value by about `-1.0e-6`. This closes the debug instrumentation item only; it does not promote defaults. The configured Zr100 CPU reference root was missing in this workspace, so the suite-level row/observable comparator reported `no_reference`; use the archived CPU artifact or rerun the CPU baseline before making a suite-level promotion claim. |
| Cr50 explicit D1 CPU-Gogny baseline | 6.1 s | `ended_without_errors`, `ehfb=-456.375807`, 24 rows | no transfer traffic | 2026-04-30 HFB-8 force-family baseline. This is the first explicit D1 Gogny truth-set case and the CPU-authoritative reference for D1 force-family coverage. |
| Cr50 explicit D1 GPU audit before force-family guard | 5.9 s | `ended_without_errors`, `ehfb=-534.388673`, `24/24` normalized rows versus CPU but final energy diff `-78.012866` | sustained, H2D 0.163 MiB, D2H 6.536 MiB | Rejected HFB-8 hypothesis. Row-shape agreement alone was insufficient: using the D1S-promoted finite-range GPU field/pack path authoritatively for D1 produced the wrong physical solution. |
| Cr50 explicit D1 GPU audit with non-D1S force-family fallback | 5.7 s | `ended_without_errors`, `ehfb=-456.375807`, `24/24` rows versus CPU, final observable max diff `2.615e-12` | sustained, field path host, Broyden CPU, H2D 1.997 MiB, D2H 6.454 MiB | Accepted HFB-8 resolution. D1 is now covered in the truth set with a conservative CPU-owned finite-range fallback, not a GPU residency promotion. |
| Cr50 explicit D1p CPU-Gogny baseline | 5.1 s | `ended_without_errors`, `ehfb=-456.489268`, 24 rows | no transfer traffic | 2026-04-30 HFB-9 force-family baseline. This is the first explicit D1p Gogny truth-set case and the CPU-authoritative reference for D1p force-family coverage. |
| Cr50 explicit D1p GPU audit with non-D1S force-family fallback | 5.2 s | `ended_without_errors`, `ehfb=-456.489268`, `24/24` rows versus CPU, final observable max diff `1.558e-11` | sustained, field path host, Broyden CPU, H2D 1.997 MiB, D2H 6.454 MiB | Accepted HFB-9 coverage result. D1p is covered as `unpromoted-gogny-force-family` / `unpromoted-runtime-fallback`, not as a GPU-resident finite-range-field promotion. |
| Cr50 explicit D1N CPU-Gogny baseline | 5.9 s | `ended_without_errors`, `ehfb=-532.176579`, 26 rows | no transfer traffic | 2026-04-30 HFB-10 force-family baseline. This is the first explicit D1N Gogny truth-set case and the CPU-authoritative reference for D1N force-family coverage. |
| Cr50 explicit D1N GPU audit with non-D1S force-family fallback | 5.9 s | `ended_without_errors`, `ehfb=-532.176579`, `26/26` rows versus CPU, final observable max diff `9.550e-12` | sustained, field path host, Broyden CPU, H2D 2.160 MiB, D2H 6.991 MiB | Accepted HFB-10 coverage result. D1N is covered as `unpromoted-gogny-force-family` / `unpromoted-runtime-fallback`, not as a GPU-resident finite-range-field promotion. |
| Cr50 D1S finite-temperature CPU-Gogny baseline (`T=1.5 MeV`) | 3.7 s | `ended_without_errors`, `ehfb=-538.912328`, 31 rows, entropy `(5.449036, 4.926335, 10.375371)` | no transfer traffic | 2026-04-30 HFB-11 finite-temperature baseline. This replaces the older broad-manifest temperature example for Gogny coverage because the older `cr50_n12_temp` input is SLY4, not Gogny. |
| Cr50 D1S finite-temperature GPU audit/current fallback (`T=1.5 MeV`) | 3.8 s | `ended_without_errors`, `ehfb=-538.912328`, `31/31` rows versus CPU, final observable max diff `2.615e-12`, entropy matches exactly at printed precision | sustained, H2D 11.274 MiB, D2H 1.220 MiB | Accepted HFB-11 baseline result, not a residency promotion. Current finite-temperature behavior is mixed: finite-range fields run on device, but HFB and Broyden remain CPU-owned and `rk/ak` are uploaded every iteration. |
| Cr50 D1S finite-temperature GPU audit with thermal `rk/ak` device build (`T=1.5 MeV`) | 4.3 s | `ended_without_errors`, `ehfb=-538.912328`, `31/31` rows with strict row-diff status `1`; entropy matches exactly and final observable max diff is `4.133e-10` | sustained, H2D 3.987 MiB, D2H 1.220 MiB; `RKAK_DEVICE_BUILD` runs for both isospins, `hfbdiag.fT` uploads total 0.076 MiB/60x, steady `expect_fr.rk/ak` uploads are removed except the final observable boundary | Accepted HFB-15 bounded residency result. Thermal occupations are still computed by CPU `hfbdiag`, but `fn_T/fp_T` are consumed by the device `rk/ak` build. HFB, Broyden, entropy, and free-energy handling remain unpromoted CPU-coupled paths. |
| Cr50 D1S finite-temperature targeted `rk/ak` shadow with CPU-vs-GPU block deltas (`T=1.5 MeV`) | 4.2 s | `ended_without_errors`, final observable max diff versus CPU `4.133e-10`, entropy matches exactly; worst `RKAK_SHADOW_ALL` delta is `max|drk|=2.61228e-05`, `max|dak|=2.90448e-07` at `iter=3`, proton `it=2`, `worst_ib=4`, then drops to machine precision near convergence | serialized direct solver audit, H2D 3.987 MiB, D2H 1.220 MiB; CPU HFB/Broyden remain active | Accepted HFB-49 localization. The strict row drift is consistent with early-iteration thermal `rk/ak` numerical trajectory sensitivity, not a persistent indexing/sign mismatch. Policy: keep final observables/entropy/particle numbers authoritative and treat strict row equality as informational for this bounded finite-temperature device-`rk/ak` path until broader temperature coverage exists. |
| Cr50 D1S high-temperature GPU audit/current fallback (`T=3.0 MeV`) | CPU 3.2 s; GPU 3.4 s | `ended_without_errors`, `ehfb=-515.114182`, `30/30` rows, final observable max diff `3.524e-12`, raw `fp_T/fn_T` deltas <= `8.327e-15`, derived `E - T*S` matches CPU | default boundary, H2D/D2H `10.909/1.180 MiB`; HFB/Broyden remain CPU-owned | Accepted HFB-89 high-temperature coverage result, not residency or speedup evidence. This closes the low/moderate/high finite-temperature fallback coverage set. |
| Cr50 D1S high-temperature thermal `rk/ak` opt-in shadow (`T=3.0 MeV`) | 3.5 s | `ended_without_errors`, `ehfb=-515.114182`, strict rows `29/30`, final observable max diff `2.615e-11`; selected finite-range, pairing-energy, entropy, and total-energy deltas `0.000e+00`; free-energy delta `8.936e-11` | sustained, H2D/D2H `3.743/1.139 MiB`; `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1`, `HFBTHO_RKAK_SHADOW_ALL=1`; CPU HFB/Broyden remain active | HFB-89 localization after reactivation. Same-input thermal `rk/ak` shadow records 56 block summaries; worst early deltas are `max|drk|=6.56428e-05` and `max|dak|=3.74230e-07` at iteration 3, while `iter>=14` is roundoff-bounded (`<=4.44871e-10/5.73877e-12`). The row drift is therefore an early thermal `rk/ak` arithmetic sensitivity. The path remains rejected for speedup, default promotion, and completed thermal-loop residency. |
| Cr50 D1S high-temperature thermal `rk/ak` CPU-order arithmetic prototype (`T=3.0 MeV`) | CPU 3.2 s; opt-in 3.8 s | `ended_without_errors`, `ehfb=-515.114182`, strict rows `29/30`, final observable max diff `2.365e-11`; selected finite-range, pairing-energy, entropy, and total-energy deltas `0.000e+00`; free-energy delta `8.924e-11` | bursty, active10 50.0%, max memory 2883 MiB, H2D/D2H `3.743/1.139 MiB`; `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1`, `HFBTHO_THERMAL_RKAK_CPU_ARITH=1`, `HFBTHO_RKAK_SHADOW_ALL=1`; CPU HFB/Broyden remain active | HFB-89 follow-up localization. The default-off CPU-order/no-FMA variant leaves the first row diff unchanged (`1B` residual `34.30343055 -> 34.30344892`) and reproduces the same worst iteration-3 shadow deltas (`max|drk|=6.56428e-05`, `max|dak|=3.74230e-07`). This rejects simple fused-multiply-add or multiply/add contraction as the sufficient repair. The next narrow blocker is source-input provenance for the worst early thermal QP/Kpwi/Kqp/fT blocks. |
| Cr50 D1S high-temperature thermal `rk/ak` input-provenance trace (`T=3.0 MeV`) | CPU 3.2 s; opt-in 3.6 s | `ended_without_errors`, `ehfb=-515.114182`, strict rows `29/30`, final observable max diff `2.615e-11`; selected finite-range, pairing-energy, entropy, and total-energy deltas `0.000e+00`; free-energy delta `8.936e-11` | sustained, active10 75.0%, max memory 2884 MiB, H2D/D2H `3.743/1.139 MiB`; `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1`, `HFBTHO_THERMAL_RKAK_INPUT_TRACE=1`, `HFBTHO_RKAK_SHADOW_ALL=1`; CPU HFB/Broyden remain active | HFB-89 source-provenance localization. Iteration-3 host/device trace covers all 17 blocks for both isospins, including prior worst blocks `it=1 ib=8` and `it=2 ib=4`: `Kpwi/Kqp` mismatch counts are `0`, and max `RVqp/RUqp/fT` deltas are all `0.00000E+00`. The row drift is therefore not stale or mismatched thermal QP/K/fT input provenance; the next narrower blocker is per-element contribution and accumulation-expression semantics inside thermal `rk/ak` construction. |
| Cr50 D1S high-temperature thermal `rk/ak` pre-`ALambda` occupation snapshot repair (`T=3.0 MeV`) | CPU 3.2 s; opt-in 3.7 s | `ended_without_errors`, `ehfb=-515.114182`, strict rows `30/30`, final observable max diff `1.023e-12`; selected finite-range, pairing-energy, entropy, and total-energy deltas `0.000e+00`; raw `fp_T/fn_T` deltas `<=5.219e-15`, free-energy delta `0` | sustained, active10 75.0%, max memory 2883 MiB, H2D/D2H `3.865/1.180 MiB`; `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1`, pre-`ALambda` `f_T` snapshot, CPU HFB/Broyden remain active | HFB-89 repair evidence. Contribution tracing showed device contribution terms matched the current host recomputation to roundoff, while stored CPU `rk/ak` differed by `O(1e-5)` because CPU authoritative `rk/ak` used pre-`ALambda` `f_T` and the opt-in device build used post-`ALambda` `f_T`. Commit `dc2554b` uploads the pre-`ALambda` snapshot for the default-off device `rk/ak` build and restores strict row agreement. This is an opt-in `rk/ak` slice repair only; timing is slower and HFB, chemical-potential search, entropy/free-energy reductions, density feedback, and Broyden remain CPU-coupled. |
| Ca48 D1S finite-temperature pairing-collapse baseline (`T=0.5 MeV`) | CPU 9.1 s; GPU audit 9.0 s | CPU and GPU both `ended_without_errors`, `ehfb=-495.609384`, `34/34` rows, row status `0`, final observable max diff `0.000e+00`, pairing gaps `(0.000000, 0.000000)`, pairing energy `-0.000000`, entropy `(0.433658, 0.131163, 0.564821)` | sustained, H2D/D2H `0.000/0.000 MiB` on the guarded current GPU-audit fallback | HFB-42 pairing-collapse truth-set evidence. This closes the weak-pairing coverage slot as CPU-owned finite-temperature fallback evidence only; it is not finite-temperature GPU-residency or speedup evidence. |
| Ca48 D1S weak-pairing/pairing-collapse thermal `rk/ak` opt-in (`T=0.5 MeV`) | CPU 3.5 s; opt-in 4.1 s | `ended_without_errors`, `ehfb=-495.609384`, strict rows `34/34`, final observable max diff `2.615e-12`; pairing gaps `(0.000000, 0.000000)`, pairing energy `-0.000000`, finite-range pairing `-0.000000`, entropy `(0.433658, 0.131163, 0.564821)`, free-energy delta `0` | sustained, active10 75.0%, max memory 2884 MiB, H2D/D2H `4.354/1.342 MiB`; `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1`, `HFBTHO_RKAK_SHADOW_ALL=1`; top transfers still include `gamdel.brout_cpu_prefinite` H2D and `gamdel.brout_cpu_fallback_mix` D2H | HFB-90 promotion-gate evidence. The repaired opt-in thermal `rk/ak` slice handles the zero-gap pairing-collapse representative with row, component, final-observable, entropy, occupation, and free-energy agreement. It is still slower than CPU and still has CPU-coupled finite-temperature/fallback boundaries, so weak-pairing and finite-temperature defaults remain unpromoted. |
| Cr51 D1S specific odd-neutron blocking CPU-Gogny baseline | 8.9 s | `ended_without_errors`, `ehfb=-552.739449`, 106 rows; final neutron block `block=4 state=1`, `Eqp=2.40443339`, `Dqpe=0.37705553`, `Ovlp=1.00000000`, label `3-[3,2,1]` | no transfer traffic | 2026-04-30 HFB-12 odd-neutron baseline. The input starts from the even Cr50 core (`N=26`, `Z=24`) and specific neutron blocking adds the odd neutron to reach requested final numbers `27,24,51`. |
| Cr51 D1S specific odd-neutron blocking unguarded GPU audit | 2.6 s | `error_marker_seen`, no final energy, `16/106` rows; stopped after `iter_fail=420` exceeded `iter_fail_max=400` | bursty, H2D 4.864 MiB, D2H 0.610 MiB; mixed `field_path=device`, `rkak=device`, `brin=host`, Broyden CPU | Rejected HFB-12 hypothesis. The existing D1S-promoted finite-range GPU field path is not safe for blocking when candidate/overlap behavior has not been validated. |
| Cr51 D1S specific odd-neutron blocking guarded GPU audit/current fallback | 8.6 s; closure rerun 11.8 s | `ended_without_errors`, `ehfb=-552.739449`, `106/106` rows versus CPU, final blocking line matches CPU exactly, final observable max diff `0.000e+00` | tiny/bursty fallback, max memory 2742 MiB; closure max memory 2978 MiB, H2D 0.000 MiB, D2H 0.000 MiB; `field_path=host`, `rkak=host`, Broyden CPU | Accepted HFB-12 coverage result, not a residency promotion. Blocking now uses a conservative CPU-owned finite-range fallback unless explicitly shadow-debugged. Closure rerun: `audit_runs/hfb12_cr51_blockn_stable_core_closure2_20260430`. |
| Mn51 D1S specific odd-proton blocking CPU-Gogny baseline | 9.2 s | `ended_without_errors`, `ehfb=-555.510803`, 97 rows; final proton block `block=4 state=1`, `Eqp=1.15718252`, `Dqpe=0.00000000`, `Ovlp=1.00000000`, label `3-[3,2,1]` | no transfer traffic | 2026-04-30 HFB-13 odd-proton baseline. The input starts from the even Cr50 core (`N=26`, `Z=24`) and specific proton blocking adds the odd proton to reach requested final numbers `26,25,51`. |
| Mn51 D1S specific odd-proton blocking guarded GPU audit/current fallback | 8.9 s | `ended_without_errors`, `ehfb=-555.510803`, `97/97` rows versus CPU, final proton blocking line matches CPU exactly, final observable max diff `0.000e+00` | tiny bursts, max memory 3098 MiB, H2D 0.000 MiB, D2H 0.000 MiB; `field_path=host`, `rkak=host`, Broyden CPU | Accepted HFB-13 coverage result, not a residency promotion. Blocking remains a conservative CPU-owned finite-range fallback unless explicitly shadow-debugged. |
| Cr51 D1S specific odd-neutron blocking candidate-scoring boundary check | CPU 47.6 s; GPU-audit fallback 46.4 s | current-source CPU and GPU-audit fallback both `ended_without_errors`, `ehfb=-552.739449`, `123/123` current-source rows, selected final neutron block `block=4 state=1`, `Eqp=2.40443367`, `Dqpe=0.37705553`, `Ovlp=1.00000000`, final observable max diff `0.000e+00` | H2D/D2H `0.000 MiB` in both runs; no `[BLOCK_GPU_COMPARE]` records because `use_device_hfb_build` and final qp sync are disabled when `Any(nkblo_INI /= 0)` | 2026-04-30 HFB-16 accepts candidate scoring/overlap selection as an intentional CPU-owned final boundary for current blocking inputs. The older HFB-12 row-count reference (`106` rows) is stale relative to current source (`123` rows), but current CPU and guarded GPU fallback match exactly under the row comparator. |
| Cr51 D1S specific odd-neutron blocking HFB/QP opt-in gate trace | CPU 9.5 s; default boundary 9.5 s; HFB-100 guarded WEL request 22.1 s | HFB-91 r15-r30 repaired the wrong-state WEL diagnostic and localized the surviving strict-row failure to rho-rho weighted density-moment feedback at neutron-PH packed index 1 (`rhorho=1.381e-08`, weighted moment deltas about `1e-11`). HFB-100 commit `c3f6718` fail-closes that known unsafe path: the same WEL opt-in request now logs `[BLOCK_HFBDIAG_WEL_GUARD]`, runs `branch=legacy_cpu_dsyevd` with `use_device=F`, and matches CPU rows/final observables/components (`106/106`, selected neutron `block=4 state=1`, `overall_max_abs_diff_vs_cpu=0.000e+00`). | default and guarded WEL H2D/D2H `0.000/0.000 MiB`; guarded WEL shape `tiny_bursts`, active10 `0.0%`, max memory `2761 MiB` | 2026-05-02 HFB-100. Tracked evidence: `metadata/hfb100_blocking_rhorho_strict_row_gate.json`. This is a fail-closed CPU-owned safety boundary, not GPU blocking residency or speedup. Automatic blocking scans and default/residency promotion remain blocked until a true device-owned rho-rho density-moment/HFB feedback repair exists or an explicit human-approved strict-row relaxation bars promotion claims. |
| Cr50 D1S Coulomb-option CPU-Gogny matrix (`icou=-5,-3,-2,-1,1,2`) | 7.6 s, 9.9 s, 16.9 s, 11.2 s, 18.5 s, 14.1 s | all `ended_without_errors`; `ehfb=(-440.494273,-441.141126,-441.183182,-431.951462,-431.951492,-441.141157)`; rows `(29,32,35,39,42,26)` | no transfer traffic | 2026-04-30 HFB-14 fills the missing strict Coulomb branch baselines. These are CPU-authoritative references only; GPU acceptance depends on branch-specific comparisons. |
| Cr50 D1S Coulomb-option GPU audit matrix (`icou=-5,-3,-2,-1,1,2`) | 20.9 s, 8.9 s, 22.1 s, 14.4 s, 23.4 s, 15.4 s | negative Gaussian/mixed branches failed physics: energy diffs `-102.230636`, `-110.981736`, `+9.231690`, `-110.773446`; `icou=1` and `icou=2` matched final energy, with final-observable max diffs `1.718e-08` and `1.635e-10`; `icou=2` also matched rows `26/26`, while `icou=1` row history differs and CPU row count was repeat-variable | H2D `0.164-0.176 MiB`, D2H `7.071-19.695 MiB`; substitution branches keep device fields/GPU Broyden for most iterations | Accepted HFB-14 discovery result. The missing Coulomb branches now have baselines or blocked GPU reasons. Do not promote Gaussian/mixed negative `icou` branches beyond the existing Pb208 `icou=-4` evidence until the zeroed/misapplied Coulomb components are localized. |

2026-04-28 `mirror_none` interpretation: the previous iteration-91 failure is not reproducible on the rebuilt diagnostic binary. The guarded path now has repeated full Sn120 completions, an independent CPU-authoritative Zr100 pass, and stream4+combined composition passes for both Zr100 and Sn120. The conservative scientific policy is still to keep `densit_host_mirror_ro_only` as the default because the residency gain is not yet a consistent performance gain: D2H falls to `5.749 MiB` on Sn120 and `4.850 MiB` on Zr100, but the best stream4 timings remain the prior `ro`-only/half-bridge candidates. The next problem is therefore orchestration/performance, not basic physics correctness.

2026-04-28 reference-catalog correction: `sn120_d1s_n20_nocoul` now uses the CPU-Gogny full control as the catalog reference. The older max-workspace GPU reference still has an obsolete zeroed neutron-`alast` trajectory tail after the later `alast` metadata fixes, so it can falsely report `rows_physics_diff_status=1` even when the current run matches the CPU and branch-stable Sn120 rows exactly. This is a validation-harness fix, not a loosened physics tolerance.

2026-04-28 `alast` selector interpretation: reducing the `alast` metadata transfer to a scalar improves the residency metric but worsens elapsed time on the independent Zr100 gate. This is another warning that full residency cannot be pursued by transfer volume alone; kernel launch count, synchronization placement, and algorithmic overhead must be part of every promotion decision.

2026-04-29 HFB-45 queue-balance interpretation: the new opt-in queue balancer targets stream4 HFB orchestration rather
than transfer volume. Zr100 kept the same total transfer signature as queue-all (`H2D=2.323 MiB`, `D2H=6.567 MiB`) while
improving to `186.5 s`; Sn120 likewise kept the queue-all transfer signature (`H2D=2.393 MiB`, `D2H=9.297 MiB`) while
improving to `330.1 s`. The accepted narrower hypothesis is that round-robin queue-all left avoidable stream critical-path
imbalance. This is now validated for the tested large even-even no-Coulomb D1S path, but still not a default-promotion
result until broader force/variant coverage and production support policy catch up.

2026-04-30 HFB-8 D1 force-family interpretation: explicit D1 coverage exposed a real methodology error. The existing
small even-even GPU path was validated for D1S, but not for all Gogny force families. A Cr50 D1 GPU audit using the
authoritative GPU finite-range path ended cleanly yet differed from the D1 CPU baseline by `-78.012866` MeV, proving that
solver status and row-shape agreement are not enough for force-family promotion. The production guard now keeps non-D1S
Gogny forces (`D1`, `D1p`, `D1N`, and `READ`) on the conservative CPU-owned finite-range fallback unless explicitly
shadow-debugged. This closes the D1 truth-set coverage item with correctness evidence, but it also creates a clear follow-up:
force-family-specific GPU finite-range validation before any non-D1S GPU residency claim.

2026-04-30 HFB-9 D1p force-family interpretation: explicit D1p coverage now exercises the same conservative non-D1S
fallback policy. The Cr50 D1p CPU baseline and guarded GPU-audit fallback converge to the same final energy
(`ehfb=-456.489268`), match normalized rows (`24/24`), and match final observables to `1.558e-11`. This accepts D1p as a
truth-set-covered fallback force family, while preserving the publication rule that D1p finite-range GPU fields need
force-specific component validation before any residency/default claim.

2026-04-30 HFB-10 D1N force-family interpretation: explicit D1N coverage now exercises the conservative non-D1S fallback
policy for the third built-in non-D1S parameter set. The Cr50 D1N CPU baseline and guarded GPU-audit fallback converge to
the same final energy (`ehfb=-532.176579`), match normalized rows (`26/26`), and match final observables to `9.550e-12`.
This accepts D1N as a truth-set-covered fallback force family, leaving `READ`/restart-dependent force content as the last
force-family coverage gap before force-specific GPU field validation can be planned.

2026-04-30 HFB-11 finite-temperature interpretation: the first explicit Gogny finite-temperature truth-set case is now a
small Cr50 D1S input at `T=1.5 MeV`. CPU and current GPU-audit/fallback behavior match final energy, normalized rows,
particle numbers, entropy, finite-range components, and final observables. The ownership evidence is deliberately bounded:
thermal occupations live in `fn_T/fp_T`, entropy is accumulated in `entropy(:)`, and no standalone free-energy observable is
archived in `thoout.dat` yet. The current GPU run is not resident: `hfbdiag` and Broyden are CPU-owned, `brin=host`, and
`expect_fr.rk/ak` are uploaded every iteration (`4.9 MiB/30x` each), while the finite-range field stage is still device-side.
This makes finite temperature a covered baseline/fallback path only; GPU residency requires occupation/free-energy-specific
work before any default-promotion claim.

2026-04-30 HFB-15 finite-temperature interpretation: the Cr50 D1S `T=1.5 MeV` case now uses the existing
temperature-aware device `rk/ak` builder for unconstrained, non-blocking finite-range runs. CPU `hfbdiag` still computes
the Fermi occupations and entropy, then uploads `fn_T/fp_T` into persistent device buffers (`hfbdiag.fT`, 0.076 MiB/60x
in the HFB-15 audit). The device build removes the previous steady `expect_fr.rk/ak` uploads (`4.864 MiB/30x` each in
the current-source baseline), lowering total H2D from 11.274 MiB to 3.987 MiB on the audited case. This is not a default
promotion: strict row trajectory comparison now reports status `1` from small early-iteration differences, even though
final `ehfb`, entropy, particle numbers, finite-range components, and final observables remain clean
(`overall_max_abs_diff_vs_cpu=4.133e-10`). HFB, Broyden, entropy accumulation, and any standalone free-energy observable
remain CPU-coupled. HFB-49 localized the strict row drift with `HFBTHO_RKAK_SHADOW_ALL=1`: the worst CPU-vs-GPU block
delta was `max|drk|=2.61228e-05`, `max|dak|=2.90448e-07` at `iter=3`, proton `it=2`, `worst_ib=4`, and the deltas
dropped to machine precision near convergence while final observables stayed clean. This points to early-iteration
trajectory sensitivity from thermal device `rk/ak` arithmetic rather than a persistent indexing/sign mismatch. The
accepted policy for this bounded path is to keep final observables, entropy, particle numbers, and component energies as
authoritative gates; strict row equality is informational until broader finite-temperature coverage defines a row-tolerance
policy.

2026-05-02 HFB-89 finite-temperature high-temperature interpretation: tracked machine-readable evidence is in
`metadata/hfb89_finite_temperature_boundary.json`. HFB-89 adds `cr50_d1s_n08_temp_t30_high` as the representative
high-temperature strict Gogny fallback case and keeps the default boundary CPU-owned and row-clean (`30/30`). The default-off
thermal `rk/ak` device-build probe reduces steady `expect_fr.rk/ak` pressure and remains final-observable/component/occupation
clean. HFB-89 reactivation first localized the strict-row drift (`29/30`) to occupation provenance rather than QP/K input
mismatch or per-element contribution arithmetic: the device contribution terms matched the current host recomputation to
roundoff, but stored CPU `rk/ak` used the pre-`ALambda` `f_T` state while the opt-in device build used post-`ALambda` `f_T`.
Commit `dc2554b` repairs the default-off thermal `rk/ak` build by uploading the pre-`ALambda` `f_T` snapshot; the representative
high-temperature opt-in now reaches strict rows `30/30`, final-observable max diff `1.023e-12`, raw `fp_T/fn_T` deltas
`<=5.219e-15`, derived `E - T*S` delta `0`, and H2D/D2H `3.865/1.180 MiB`. This is still only an opt-in `rk/ak` ownership
slice: timing is slower (`3.7 s` versus CPU `3.2 s`), and HFB, chemical-potential search, entropy/free-energy reductions,
density feedback, and Broyden remain CPU-coupled. No finite-temperature speedup, default promotion, or completed GPU residency
is claimed.

2026-04-30 HFB-12 odd-neutron blocking interpretation: the first explicit Gogny odd-neutron specific-blocking truth-set
case is now `cr51_d1s_n08_blockn_specific`. The CPU baseline selects the same final neutron blocked state as the guarded
GPU-audit fallback: `block=4`, `state=1`, `Eqp=2.40443339`, `Dqpe=0.37705553`, `Ovlp=1.00000000`, label `3-[3,2,1]`.
The unguarded mixed finite-range GPU-field path failed before convergence, so blocking is now explicitly kept CPU-owned for
finite-range fields, `rk/ak`, and Broyden unless shadow debugging is requested. This adds publication-grade fallback coverage
for one specific odd-neutron Gogny case, but it does not validate automatic blocking, proton blocking, odd-odd blocking, raw
candidate score arrays, or a real GPU-resident blocking path. A serialized closure rerun through `tools/gpu_serial_run.py`
on 2026-04-30 finished in 11.8 s with `energy_diff=0`, `106/106` rows, final observable max diff `0.000e+00`, and H2D/D2H
both `0.000 MiB`. HFB-41 later adds odd-odd specific-blocking fallback coverage; automatic blocking and raw candidate score
arrays remain pending.

2026-05-02 HFB-91 blocking residency boundary: `metadata/hfb91_blocking_gpu_residency_boundary.json` records the first
default-off attempt to move specific blocking toward device-HFB/overlap scoring. The current build keeps the default
Cr51 odd-neutron case row-clean and CPU-owned (`106/106`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). With
`HFBTHO_BLOCK_HFBDIAG_GPU=1`, `HFBTHO_QPVEC_DEVICE_SYNC=1`, and `HFBTHO_HFBDIAG_TRACE=1`, the gate reports
`block_optin=T hfbdiag_gpu=T temp=F wel=T readwel_full=F projection=F force_cpu_densit=F use_device=F qp_sync=F`.
This localizes the immediate default boundary: specific blocking is WEL/restart-backed, and the existing READ/WEL safety
guard prevents device HFB/QP overlap scoring unless the explicit WEL diagnostic is requested. HFB-91 adds
`HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1`, fixes a debug-only overlap-compare scratch allocation that had caused a SIGSEGV,
seeds host `brin` into device `brin` for the WEL-backed blocking device-HFB opt-in (`hfbdiag.blocking_brin_seed`), and
preserves `[BLOCK_ROW_TRACE]` convergence scalars in `hfbtho.out` under the existing debug trace window. The r15/r17 WEL
diagnostics repair the old wrong-state failure: the opt-in ends without errors, matches `ehfb=-552.739449`, and selects the
CPU/default neutron `block=4 state=1` trajectory with selected finite-range/total-energy component deltas `0.000e+00` and
final-observable max diff `1.000e-06`. The path is still rejected for promotion: strict rows are `200/106`, timing is
`43.9-46.3 s` versus CPU `8.3 s`, and H2D/D2H is `5.622/12.181 MiB`. The r17/r20 scalar traces narrow the remaining blocker:
the CPU-owned default blocked phase exits at iteration 42 with `si=9.889e-10 < epsi=1.0e-9`, while the opt-in blocked phase
stays above threshold through the traced late window (`si=7.967e-09` at iter 42, `6.330e-09` at iter 56, `4.246e-09` at iter
60). The r22 `[BLOCK_HFB_SHADOW]` trace then excludes same-input device-HFB QP arithmetic in the active `qp_columns` branch:
46 CPU-shadow samples over iterations 38-60 have max positive-eigenvalue delta `1.350e-13`, max sign-invariant QP-column
delta `4.929e-14`, max particle-number delta `3.331e-15`, and `min_abs_dot=1.0`. The r24 packed-region trace keeps the
default boundary row-clean (`106/106`) and shows the opt-in above-epsi row tail is concentrated in neutron particle-hole
packed index 1 after finite-range cancellation: post-Gogny/pre-constraint and pre-CPU-Broyden residuals are identical in the
late window, with opt-in samples `n_ph=7.967e-09` at iter 42, `1.849e-08` at iter 48, `2.032e-08` at iter 51, and
`6.330e-09` at iter 56 while final observables/components remain clean. HFB-91 therefore does not promote odd-A/odd-odd
blocking residency, candidate-scan speedup, or GPU defaults. The next narrow repair is the incoming neutron-PH `brout`/`brin`
convergence-tail trajectory or strict row-policy boundary after correct brin/QP handoff, before enabling automatic-blocking
candidate scans.

HFB-91 r25 extends the same default-off trace with raw point values at the failing packed index. The default boundary remains
row-clean (`106/106`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`), while the WEL opt-in remains rejected (`200/106`,
`48.1 s` versus CPU `8.3 s`, H2D/D2H `5.622/12.181 MiB`, final-observable max diff `1.000e-06`). The raw samples show the
late neutron-PH `brin`/right value stays near `-55.421986249`, while the post-Gogny `brout`/left value oscillates by
`O(1e-9)-O(1e-8)` across the strict `epsi` threshold. This narrows the remaining boundary to brout-side incoming
field/density feedback or an explicit strict-row policy decision, not the immediate Broyden handoff.

HFB-91 r26 adds a default-off `[BLOCK_BROUT_SOURCE]` reconstruction for the same failing packed index. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings; smoke
`python tools/gpu_serial_run.py --name hfb91-blocking-cr50-smoke-r26 -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb91_blocking_r26 --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_blocking_cr50_smoke_r26_20260502`
passes (`status=0`, `ended_without_errors`, `10.7 s`, `ehfb=-542.724908`, H2D/D2H `0.168/11.370 MiB`). The default
Cr51 trace remains CPU-owned and row-clean:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-default-source-r26 -- env HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r26 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_default_source_r26_20260502`
(`106/106`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). The WEL opt-in remains rejected:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-wel-source-r26 -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r26 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_wel_source_r26_20260502`
(`200/106`, `56.0 s` versus CPU `8.3 s`, H2D/D2H `5.622/12.181 MiB`, final-observable max diff `1.000e-06`, selected finite-range and total-energy deltas `0.000e+00`). The source trace reconstructs packed neutron-PH index 1 (`ib=1`, `n1=1`, `n2=1`, `same_up`) to about `1e-13`; only `vn` and a constant `vhbn=9.81980490709334` contribute, while derivative, spin, mixed spin-current, Lipkin-Nogami, and local-pairing terms are zero. The late opt-in variation is carried by central neutron `vn` (iter 42 brout `113.51686970337498`, `vn=103.69706479628169`; iter 51 brout `113.51686971179228`, `vn=103.69706480469902`). HFB-91 remains a non-promotion boundary: the next narrow target is central neutron local-field/density feedback or an accepted strict-row policy, not local pack reconstruction, finite-range components, selected-state metadata, same-input device-HFB QP arithmetic, final observables, speedup, or defaults.

HFB-91 r27 extends the same default-off source reconstruction with `[BLOCK_VN_FEEDBACK]` weighted density/local-field
projections for the central-neutron `vn` source. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA
unused-variable warnings; smoke
`python tools/gpu_serial_run.py --name hfb91-blocking-cr50-smoke-r27 -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb91_blocking_r27 --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_blocking_cr50_smoke_r27_20260502`
passes (`status=0`, `ended_without_errors`, `23.7 s`, `ehfb=-542.724908`, H2D/D2H `0.179/22.112 MiB`). The default
Cr51 trace stays CPU-owned and row-clean (`106/106`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). The opt-in remains
rejected (`200/106`, `47.3 s` versus CPU `8.3 s`, H2D/D2H `5.622/12.181 MiB`, final-observable max diff `1.000e-06`,
selected finite-range and total-energy deltas `0.000e+00`). At comparable iterations before default exit, the packed-index
basis weight is identical and weighted `ro/tau/dro/dj/aka` plus spin-gradient projections differ by only `O(1e-13)-O(1e-11)`,
while the central `vn` term differs by `O(1e-9)-O(1e-8)` and carries the strict-row tail. This makes broad density-buffer
mismatch unlikely; the remaining boundary is local-field functional sensitivity to tiny feedback differences or an explicit
strict-row policy decision. No blocking speedup, default promotion, or odd-A/odd-odd residency completion is accepted.

HFB-91 r28 decomposes that central-neutron `vn` source with `[BLOCK_VN_EDF_TERMS]` under the same default-off trace
window. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings; smoke
`python tools/gpu_serial_run.py --name hfb91-blocking-cr50-smoke-r28 -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb91_blocking_r28 --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_blocking_cr50_smoke_r28_20260502`
passes (`status=0`, `ended_without_errors`, `14.6 s`, `ehfb=-542.724908`, H2D/D2H `0.173/15.935 MiB`). The default
Cr51 boundary stays row-clean and CPU-owned:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-default-vn-edf-r28 -- env HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r28 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_default_vn_edf_r28_20260502`
(`106/106`, `8.8 s`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). The WEL opt-in remains rejected:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-wel-vn-edf-r28 -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r28 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_wel_vn_edf_r28_20260502`
(`200/106`, `52.8 s` versus CPU `8.3 s`, H2D/D2H `5.622/12.181 MiB`, final-observable max diff `1.000e-06`, selected
finite-range and total-energy deltas `0.000e+00`, selected neutron `block=4 state=1`). At comparable iterations before
default exit, the maximum `term_vn` delta is `1.423e-08` at iter 41; `rhorho` accounts for `1.381e-08`, `rhonablaj`
for `4.228e-10`, and `postlocal` is only `4.317e-15`. Hartree, `rho-tau`, `rho-Delta-rho`, `nabla-rho`,
`J-nabla-rho`, tensor, nonstandard, external, and postlocal pairing/constraint/Coulomb groups are zero or roundoff for
this no-Coulomb specific-blocking gate. HFB-91 therefore remains a non-promotion boundary with a narrower next target:
repair or policy-gate `rho-rho` central local-field sensitivity to tiny device-HFB feedback differences; do not advance
automatic blocking scans, speedup claims, default promotion, or odd-A/odd-odd residency completion from this opt-in evidence.

HFB-91 r29 records the explicit strict-row policy boundary for the Cr51 specific-blocking WEL opt-in. No source change or
build is required for r29 because it consumes the r15-r28 evidence chain. Policy: strict row agreement remains mandatory for
any blocking GPU residency, speedup, automatic-scan, or default-promotion claim. The repaired WEL opt-in may be used only as
rejected/localization evidence because it is final-observable and component clean but still strict-row divergent (`200/106`)
and slower than CPU. The accepted boundary is therefore: default blocking stays CPU-owned and row-clean, the default-off WEL
diagnostic remains non-promoted, and automatic odd-neutron, odd-proton, or odd-odd scans must not proceed until either
the `rho-rho` central local-field sensitivity at neutron-PH packed index 1 is repaired or a separate human-approved strict-row
relaxation explicitly bars speedup/default/residency promotion. Guessing at tolerance changes or hidden CPU fallback is not
accepted because it would either hide a physics trajectory difference or convert the path into fallback-only evidence.

HFB-91 r30 adds a default-off `[BLOCK_RHORHO_TRACE]` line to the same trace window so the `rho-rho` packed-index source is
split into weighted `RHO_0`, `RHO_1`, `RHO_0^2`, `RHO_1^2`, and `RHO_0 RHO_1` moments plus the max contributing mesh point.
Build `make -C code/src all USE_GPU=1 -B && cp code/src/hfbtho_gpu /tmp/hfbtho_gpu_hfb91_blocking_r30` passes with existing
CUDA unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-blocking-cr50-smoke-r30 -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb91_blocking_r30 --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_blocking_cr50_smoke_r30_20260502`
passes (`status=0`, `ended_without_errors`, `15.5 s`, `ehfb=-542.724908`, H2D/D2H `0.173/15.935 MiB`). The default
Cr51 boundary remains row-clean and CPU-owned:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-default-rhorho-r30 -- env HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r30 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_default_rhorho_r30_20260502`
(`106/106`, `9.9 s`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). The WEL opt-in still fails strict rows:
`python tools/gpu_serial_run.py --name hfb91-cr51-blockn-wel-rhorho-r30 -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_blocking_r30 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_cr51_blockn_cpu_r2_20260502/cpu-gogny --output-root audit_runs/hfb91_cr51_blockn_wel_rhorho_r30_20260502`
(`200/106`, `54.7 s` versus CPU `8.3 s`, H2D/D2H `5.622/12.181 MiB`, selected neutron `block=4 state=1`).
Final-observable comparison remains clean enough for localization (`overall_max_abs_diff_vs_cpu=1.000e-06`; selected
requested/unprojected particle numbers, pairing energy, kinetic energy, spin-orbit energy, finite-range direct/exchange/total/pairing,
Coulomb total, and total energy deltas `0.000e+00`). The common-iteration trace shows the r28 `rho-rho` delta is produced by
weighted density-moment feedback, not coefficient drift: at iter 41 `rhorho` differs by `1.381e-08`, while `sum_vh_rho0`,
`sum_vh_rho1`, `sum_vh_rho0_sq`, `sum_vh_rho1_sq`, and `sum_vh_rho0rho1` differ by `9.078e-12`, `-9.805e-12`,
`3.073e-12`, `-7.462e-14`, and `-1.624e-12`; the max mesh-point contribution differs by `1.163e-09`, and displayed
`Urhorho` coefficient deltas are only `O(1e-30)` or smaller. HFB-91 therefore remains a non-promotion boundary with the
narrower repair target: align or bound the device-HFB density-moment feedback that feeds `rho-rho` at the blocked neutron-PH
packed index 1. No speedup, default promotion, automatic blocking scan, or odd-A/odd-odd residency completion is claimed.

2026-05-02 HFB-100 Cr51 blocking rho-rho gate guard: tracked machine-readable evidence is in
`metadata/hfb100_blocking_rhorho_strict_row_gate.json`. Commit `c3f6718` adds a fail-closed HFB diagonalization guard for
the known unsafe blocking+WEL device-HFB path: when `HFBTHO_BLOCK_HFBDIAG_GPU` is requested for a WEL/restart-backed
blocking run, `hfbdiag` disables the device-HFB path, emits `[BLOCK_HFBDIAG_WEL_GUARD]`, and falls back to the legacy
CPU `dsyevd` branch with reason `rhorho_density_moment_strict_row_boundary`. Build
`make -C code/src all USE_GPU=1 -B && cp code/src/hfbtho_gpu /tmp/hfbtho_gpu_hfb100_wel_guard_clean && git restore code/src/hfbtho_gpu`
passes with existing CUDA unused-variable warnings, then the generated tracked binary is restored before clean validation.
Required smoke
`python tools/gpu_serial_run.py --name hfb100-blocking-cr50-smoke-wel-guard-clean -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb100_wel_guard_clean --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb100_blocking_cr50_smoke_wel_guard_clean_20260502`
passes (`status=0`, `ended_without_errors`, `14.7 s`, `ehfb=-542.724909`, H2D/D2H `0.172/15.398 MiB`). CPU baseline
`python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb100_wel_guard_clean --case cr51_d1s_n08_blockn_specific --mode cpu-gogny --output-root audit_runs/hfb100_cr51_blockn_cpu_wel_guard_clean_20260502`
passes (`106` rows, `9.5 s`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`, `git_dirty=false`). The accepted default
boundary remains CPU-owned and row-clean:
`python tools/gpu_serial_run.py --name hfb100-cr51-blockn-default-boundary-wel-guard-clean -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb100_wel_guard_clean --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb100_cr51_blockn_cpu_wel_guard_clean_20260502/cpu-gogny --output-root audit_runs/hfb100_cr51_blockn_default_wel_guard_clean_20260502`
(`106/106`, `9.5 s`, `energy_diff=0`, selected neutron `block=4 state=1`, H2D/D2H `0.000/0.000 MiB`, `git_dirty=false`).
The same WEL opt-in command that previously produced final-observable-clean but row-divergent evidence is now explicitly
guarded:
`python tools/gpu_serial_run.py --name hfb100-cr51-blockn-wel-guarded-optin-clean -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb100_wel_guard_clean --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb100_cr51_blockn_cpu_wel_guard_clean_20260502/cpu-gogny --output-root audit_runs/hfb100_cr51_blockn_wel_guarded_optin_clean_20260502`
(`106/106`, `22.1 s` versus CPU `9.5 s`, reported speedup `0.430`, `tiny_bursts`, active10 `0.0%`, max memory
`2761 MiB`, H2D/D2H `0.000/0.000 MiB`). Its run log shows `wel_block_guard=T`, `use_device=F`,
`branch=legacy_cpu_dsyevd`, and `[BLOCK_HFBDIAG_WEL_GUARD] ... reason=rhorho_density_moment_strict_row_boundary`.
Suite compare reports default `106/106` and guarded WEL `106/106`; final-observable comparison reports
`overall_max_abs_diff_vs_cpu=0.000e+00`, with requested/unprojected particle numbers, pairing energy, kinetic energy,
spin-orbit energy, finite-range direct/exchange/total/pairing, Coulomb total, `rho_rho`, and total energy deltas
`0.000e+00`. This resolves HFB-100 as a fail-closed non-promotion safety boundary, not GPU residency: automatic
odd-neutron/proton/odd-odd scans, blocking speedup claims, and default/residency promotion stay blocked until a true
device-owned repair handles the rho-rho weighted density-moment feedback at neutron-PH packed index 1 or a separate
human-approved strict-row relaxation explicitly bars speedup/default/residency/automatic-scan claims.

2026-05-02 HFB-91 post-HFB-100 validation: after HFB-100 was accepted as a fail-closed CPU-owned safety boundary, HFB-91
was rerun from current HEAD `d855bbf` to confirm the milestone state. Build
`make -C code/src all USE_GPU=1 -B && cp code/src/hfbtho_gpu /tmp/hfbtho_gpu_hfb91_post_hfb100 && git restore code/src/hfbtho_gpu`
passes with existing CUDA unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-posthfb100-cr50-smoke -- python tools/gogny_truth_set.py run --exe /tmp/hfbtho_gpu_hfb91_post_hfb100 --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_posthfb100_cr50_smoke_20260502`
passes (`status=0`, `ended_without_errors`, `27.0 s`, `ehfb=-542.724909`, H2D/D2H `0.182/25.334 MiB`). The fresh
Cr51 CPU baseline
`python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_post_hfb100 --case cr51_d1s_n08_blockn_specific --mode cpu-gogny --output-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502`
passes (`106` rows, `9.2 s`, `ehfb=-552.739449`, H2D/D2H `0.000/0.000 MiB`). Default boundary
`python tools/gpu_serial_run.py --name hfb91-posthfb100-cr51-blockn-default -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_post_hfb100 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_posthfb100_cr51_blockn_default_20260502`
is row-clean (`106/106`, `9.0 s`, `energy_diff=0`, tiny bursts, H2D/D2H `0.000/0.000 MiB`). The guarded WEL request
`python tools/gpu_serial_run.py --name hfb91-posthfb100-cr51-blockn-guarded-wel -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /tmp/hfbtho_gpu_hfb91_post_hfb100 --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_posthfb100_cr51_blockn_guarded_wel_20260502`
is also row/final/component clean (`106/106`, `16.1 s`, `energy_diff=0`, `overall_max_abs_diff_vs_cpu=0.000e+00`,
selected finite-range, `rho_rho`, and total-energy deltas `0.000e+00`) but only because the guard forces CPU ownership:
the log shows `wel_block_guard=T`, `use_device=F`, `[BLOCK_HFBDIAG_WEL_GUARD] ... reason=rhorho_density_moment_strict_row_boundary`,
and `branch=legacy_cpu_dsyevd`; QP/brin transfer tags are absent and H2D/D2H is `0.000/0.000 MiB`. Reported guarded
speedup is `0.571`, so no timing gate passes. HFB-91 therefore remains a non-promoted milestone after HFB-100: current
evidence is a safe CPU-owned fallback boundary, not true device-owned blocking residency or automatic candidate-scan readiness.

2026-05-02 HFB-91 current restart after HFB-84/HFB-100: tracked machine-readable evidence is in
`metadata/hfb91_current_blocking_residency_restart.json`. The current HFB-91 gap is unchanged: guarded/default/CPU
fallback evidence is not GPU-residency progress; HFB-91 needs a device-owned odd-A/odd-odd blocking path or a precise
source-level blocker. A first Cr51 probe using the stale `code/src/hfbtho_gpu` executable produced final/component-clean
but row-drifting output (`123/106`, `39.3 s`, H2D/D2H `0.000/0.000 MiB`) and is rejected as provenance evidence because
the executable hash differed from the accepted post-HFB-100 binary and no HFBdiag guard trace was emitted. After rebuilding
with `make -C code/src all USE_GPU=1 -B`, the serialized Cr50 smoke passed (`20.4 s`, `ehfb=-542.724908`, sustained,
H2D/D2H `0.177/20.500 MiB`), and the smallest Cr51 guarded WEL reproduction returned to the fail-closed boundary:
`python tools/gpu_serial_run.py --name hfb91-rebuild-cr51-blockn-guarded-wel -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_rebuild_cr51_blockn_guarded_wel_20260502`
reported `status=0`, `ended_without_errors`, `18.5 s`, `ehfb=-552.739449`, `106/106`, final-observable max diff `0`,
selected finite-range/Coulomb/total-energy component deltas `0`, H2D/D2H `0.000/0.000 MiB`, and `tiny_bursts`. The run is
still a CPU-owned boundary: the emitted HFBdiag gate trace has `block_optin=F`, `wel=F`, `wel_block_guard=F`, `use_device=F`,
and `branch=legacy_cpu_dsyevd`, while `hfbtho.out` shows the later WEL-backed blocked restart and selected neutron block
without a corresponding device-HFB gate trace for that phase. The source blocker is now more precise than the stale turn
summary: the current truth-set Cr51 blocking route never makes the WEL-backed blocked phase authoritative on device, and
the source still contains a separate fail-closed guard if a `use_device_hfb_build .And. blocking_hfbdiag_gpu_optin .And.
wel_file_read_attempted` path is reached. The next minimal implementation step is a bounded default-off trace/repair harness
that makes the WEL-backed blocked restart phase enter an explicit device-HFB gate with authoritative block metadata, or emits
a fatal diagnostic when that route remains CPU-owned, before any packed-index-1 rho-rho repair, residency, speedup,
automatic-scan, or default-promotion claim.

2026-05-02 HFB-91 blocked-restart selected-QP gate trace: tracked machine-readable evidence is in
`metadata/hfb91_blocking_qp_gate_trace.json`. HFB-91 adds a default-off `[BLOCK_RESTART_QP_GATE]` trace in
`code/src/hfbtho_solver.f90`, keyed to the WEL-backed selected blocking/QP phase and enabled only with the existing
blocking HFBdiag/WEL trace switches. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable
warnings. Required smoke `python tools/gpu_serial_run.py --name hfb91-qpgate-v2-cr50-smoke -- python tools/gogny_truth_set.py run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_qpgate_v2_cr50_smoke_20260502`
passes (`18.4 s`, `ehfb=-542.724908`, rows `70/0`, H2D/D2H `0.175/18.889 MiB`). The smallest Cr51 rerun,
`python tools/gpu_serial_run.py --name hfb91-qpgate-v2-cr51-blockn-guarded-wel -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_qpgate_v2_cr51_blockn_guarded_wel_20260502`,
passes (`status=0`, `ended_without_errors`, `17.1 s`, `ehfb=-552.739449`, rows `106/106`, final-observable max diff
`0`, selected finite-range/Coulomb/total-energy component deltas `0`, H2D/D2H `0.000/0.000 MiB`, `tiny_bursts`, speedup
`0.538` versus CPU). The new trace proves this is still not device-owned: selected-QP lines report `iparenti=-1`, `wel=T`,
`block_optin=T`, but `use_device=F`, `qp_sync=F`, `block_ready=F`, `score_active=F`, and
`reason=cpu_owned_use_device_false_or_guarded`. This closes the missing diagnostic gate only; it does not promote blocking
GPU residency. The next implementation step is a default-off unsafe/repair switch that makes `use_device_hfb_build` true for
the WEL-backed blocked restart phase and shadows selected-QP metadata plus rho-rho packed-index-1 feedback before any
automatic odd-neutron/proton/odd-odd scan or residency/speedup claim.

2026-05-02 HFB-91 unsafe WEL-backed blocking device attempt: tracked machine-readable evidence is in
`metadata/hfb91_unsafe_wel_device_blocking_attempt.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1`, active only under the existing WEL-backed blocking trace gate, to bypass the
HFB-100 fail-closed guard for a repair probe. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA
unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-unsafe-wel-device-cr50-smoke -- python tools/gogny_truth_set.py run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_unsafe_wel_device_cr50_smoke_20260502`
passes (`19.3 s`, `ehfb=-542.724908`, rows `70/0`, sustained, H2D/D2H `0.175/18.889 MiB`). The smallest Cr51 unsafe
probe,
`python tools/gpu_serial_run.py --name hfb91-unsafe-wel-device-cr51-blockn -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_unsafe_wel_device_cr51_blockn_20260502`,
finishes without solver/CUDA errors but is rejected for promotion: `48.8 s` versus CPU `9.2 s`, `ehfb=-552.739449`,
energy diff `0`, strict rows `200/106`, bursty GPU, H2D/D2H `5.622/12.181 MiB`. The trace proves the target phase is now
device-owned for the selected neutron block (`[BLOCK_HFBDIAG_GATE] ... use_device=T qp_sync=T wel_device_unsafe=T` and
`[BLOCK_RESTART_QP_GATE] ... block_ready=T score_active=T unsafe=T reason=device_owned_block_gpu_scoring_authoritative`);
selected final block remains `block=4 state=1`, `Eqp=2.40443326`, `Dqpe=0.37705553`, `Ovlp=1.00000000`. Suite compare
reports speedup `0.189`, rows `200/106`, and final-observable compare reports `overall_max_abs_diff_vs_cpu=1.000e-06`;
selected finite-range, Coulomb, and total-energy deltas are `0.000e+00`, while `rho_rho`/volume-energy max diff is
`1.000e-06`. The packed-index-1 rho-rho weighted moment delta reproduces the HFB-100 blocker under true device ownership:
at common iteration 41, unsafe-minus-CPU `rhorho=1.381144e-08`, weighted moment deltas are about `1e-11`, and
`max_rhorho_contrib=1.16269e-09`. This is a localized implementation blocker, not HFB-91 completion; defaults remain
CPU-owned and automatic odd-neutron/proton/odd-odd scans remain out of scope until the rho-rho feedback strict-row gate is
repaired or explicitly policy-bounded.

2026-05-02 HFB-91 rho-rho point feedback trace: tracked machine-readable evidence is in
`metadata/hfb91_rhorho_point_feedback_trace.json`. HFB-91 adds a bounded `[BLOCK_RHORHO_POINT]` trace inside the existing
default-off WEL blocking trace window; it prints the raw density and rho-rho point inputs at the maximum packed-index-1
contribution without changing safe defaults or the unsafe opt-in gate. Build `make -C code/src all USE_GPU=1 -B` passes with
existing CUDA unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-rhorho-point-cr50-smoke -- python tools/gogny_truth_set.py run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_rhorho_point_cr50_smoke_20260502`
passes (`29.0 s`, `ehfb=-542.724908`, rows `103/0`, sustained, H2D/D2H `0.184/27.751 MiB`). The same Cr51 unsafe
device-owned probe rerun,
`python tools/gpu_serial_run.py --name hfb91-rhorho-point-cr51-blockn -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_rhorho_point_cr51_blockn_20260502`,
finishes without solver/CUDA errors but remains rejected (`48.1 s` versus CPU `9.2 s`, `ehfb=-552.739449`,
energy diff `0`, strict rows `200/106`, H2D/D2H `5.622/12.181 MiB`, speedup `0.191`). Final-observable compare reports
`overall_max_abs_diff_vs_cpu=1.000e-06`; selected finite-range, Coulomb, and total-energy component deltas remain
`0.000e+00`, while `rho_rho`/volume-energy max diff is `1.000e-06`. The added point trace shows the previous unsafe
rho-rho trace is exactly reproduced for iterations 38-42 and narrows the common-iteration-41 mismatch to raw density
feedback at `ihli=81`: the CPU and unsafe device basis weights match (`sum_vh` and `max_vh` deltas are `0`), but
unsafe-minus-CPU `ro_n=-4.377e-13`, `ro_p=1.368e-11`, `rho0=1.324e-11`, `rho1=-1.412e-11`, which drives
`max_rhorho_contrib=1.163e-09` and aggregate `rhorho=1.381e-08`. This rejects local rho-rho coefficient/pack arithmetic as
the remaining source and points the next narrow repair at the density producer feeding `ro(ihli=81,1:2)` under the unsafe
WEL-backed device HFB/QP loop.

2026-05-02 HFB-91 density producer trace: tracked machine-readable evidence is in
`metadata/hfb91_density_point_producer_trace.json`. HFB-91 adds `[BLOCK_DENSITY_POINT]` inside `densit()` under the same
default-off unsafe WEL blocking probe (`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1`) and the narrow iteration window 38-60.
Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-density-gate-cr50-smoke -- python tools/gogny_truth_set.py run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_density_gate_cr50_smoke_20260502`
passes (`17.1 s`, `ehfb=-542.724909`, rows `63/0`, sustained, H2D/D2H `0.174/17.009 MiB`). The same Cr51 unsafe
device-owned probe rerun,
`python tools/gpu_serial_run.py --name hfb91-density-gate-cr51-blockn -- env HFBTHO_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_GPU=1 HFBTHO_BLOCK_HFBDIAG_WEL_TRACE=1 HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1 HFBTHO_QPVEC_DEVICE_SYNC=1 HFBTHO_BLOCK_GPU_COMPARE=1 HFBTHO_HFBDIAG_TRACE=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=38 HFBTHO_READ_WEL_BROYDEN_TRACE_END=60 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr51_d1s_n08_blockn_specific --mode gpu-audit --reference-root audit_runs/hfb91_posthfb100_cr51_blockn_cpu_20260502/cpu-gogny --output-root audit_runs/hfb91_density_gate_cr51_blockn_20260502`,
finishes without solver/CUDA errors but remains rejected (`47.9 s` versus CPU `9.2 s`, `ehfb=-552.739449`,
energy diff `0`, strict rows `200/106`, H2D/D2H `5.622/12.181 MiB`, speedup `0.192`). Final-observable compare reports
`overall_max_abs_diff_vs_cpu=1.000e-06`; selected finite-range, Coulomb, and total-energy component deltas remain
`0.000e+00`, while `rho_rho`/volume-energy max diff is `1.000e-06`. The new density trace prints both the early unblocked
pass (`keyblo_n=0`) and the blocked WEL phase (`keyblo_n=1 state_n=1`). At the common iteration-41 blocked phase,
`raw_ro_n=0.12171480694614174`, `raw_ro_p=0.11871044905687618`, `norm_s_p=23.99999999837298`, and
`piu_p=2.000000000135585`, producing `final_ro_n=0.08516757583954576` and
`final_ro_p=0.08306533467334999`. Those final density values exactly match the later `[BLOCK_RHORHO_POINT]`
`ro(81,1:2)` values, so the mismatch is already present at `densit()` output before local-field construction and rho-rho
packing. HFB-91 therefore remains active: the next source target is host density production/normalization from the unsafe
device-HFB/QP feedback path, or a device-owned blocking density producer, not automatic scans or default promotion.

2026-05-02 HFB-91 QP density-normalization trace: tracked machine-readable evidence is in
`metadata/hfb91_qp_density_norm_trace.json`. HFB-91 extends the default-off `densit()` trace with
`[BLOCK_DENSITY_QP_BLOCK]`, enabled only by the existing blocking/WEL trace gate, to print per-block host QP U/V checksums,
raw `ro(ihli=81)`, and each block's contribution to `norm_s`. Build `make -C code/src all USE_GPU=1 -B` passes with
existing CUDA unused-variable warnings. Required smoke
`python tools/gpu_serial_run.py --name hfb91-qp-density-norm-cr50-smoke -- python tools/gogny_truth_set.py run --exe /mnt/i/AI/porting/HFBTHO/symphony_workspaces/_project_hfbtho-gogny-residency/code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb91_qp_density_norm_cr50_smoke_20260502`
passes (`16.6 s`, `ehfb=-542.724908`, rows `60/0`, sustained, H2D/D2H `0.173/16.204 MiB`). The guarded qpgate rerun
stays CPU-owned and row-clean (`16.4 s`, `106/106`, energy diff `0`, tiny bursts, H2D/D2H `0.000/0.000 MiB`). The same
unsafe device-owned Cr51 probe rerun finishes without CUDA/cuSOLVER errors or NaNs but remains rejected (`46.8 s` versus
CPU `9.2 s`, energy diff `0`, strict rows `200/106`, sustained, H2D/D2H `5.622/12.181 MiB`). Final-observable compare
reports `overall_max_abs_diff_vs_cpu=1.000e-06`; selected finite-range, Coulomb, pairing, and total-energy components stay
`0.000e+00`. At the common iteration-41 blocked phase, unsafe-minus-guarded `raw_ro_p=-1.304e-12` but
`norm_s_p=-4.217e-09`, `piu_p=+3.514e-10`, and final `ro_p=+1.368e-11`; the final `rho0/rho1` and aggregate rho-rho
deltas reproduce the prior blocker. The proton `norm_s` shift is distributed across several proton QP blocks, led by
`ib=4`, `ib=6`, `ib=2`, and `ib=8`, where host `V^2` decreases and host `U^2` increases by matching `O(5e-10)` amounts.
This rejects stale local-field/rho-rho packing and point-local raw-density arithmetic as the source; the remaining blocker is
device-HFB QP column numerical/normalization semantics feeding CPU `densit()`, or the need for a device-owned blocking
density producer. HFB-91 remains active; no blocking speedup, default promotion, automatic scan, or odd-A/odd-odd residency
completion is claimed.

2026-05-02 HFB-91 shared `brin` handoff trace: tracked machine-readable evidence is in
`metadata/hfb91_brin_handoff_trace.json`. HFB-91 extends the existing default-off `[BLOCK_BROYDEN_TRACE]` with
`[BLOCK_BROYDEN_BLOCK]`, which reports block-local proton particle-hole/pairing segment sums for the same implicated proton
blocks `ib=2,4,6,8` under the iteration 38-60 WEL blocking trace window. Build `make -C code/src all USE_GPU=1 -B` passes
with existing CUDA unused-variable warnings. The required Cr50 smoke
`audit_runs/hfb91_brin_handoff_cr50_smoke_20260502` passes (`16.0 s`, `ehfb=-542.724909`, sustained, H2D/D2H
`0.173/16.472 MiB`). The guarded Cr51 qpgate rerun remains CPU-owned boundary evidence only (`16.5 s`, `106/106`, energy
diff `0`, tiny bursts, H2D/D2H `0.000/0.000 MiB`). The unsafe WEL-backed device-owned rerun remains rejected (`47.4 s`
versus CPU `9.2 s`, energy diff `0`, strict rows `200/106`, sustained, H2D/D2H `5.622/12.181 MiB`; top transfers still
`D2H:hfbdiag.qp_v_columns`, `D2H:hfbdiag.qp_u_columns`, and `H2D:hfbdiag.blocking_brin_seed`). Final-observable comparison
keeps selected finite-range, Coulomb, pairing, and total-energy components clean at printed precision, with
`overall_max_abs_diff_vs_cpu=1.000e-06` from printed `rho_rho`/volume precision. At common iteration 41, unsafe-minus-guarded
`[BLOCK_BROYDEN_BLOCK]` shows the pre-CPU-Broyden proton particle-hole residual is already offset in the same blocks:
`left_sum` deltas are `4.15e-08`, `3.01e-08`, `2.05e-08`, and `1.10e-08` for `ib=2,4,6,8`, while the `right_sum/right_sq`
`brin` deltas reproduce the prior CPU proton HFB input drift (`right_sq` deltas about `-1.99e-08`, `-2.40e-08`,
`-1.75e-08`, `-1.64e-08`). After CPU Broyden, post-`brin` remains offset (`left_sum` deltas from `2.60e-10` to `1.53e-09`
and `left_sq` deltas from `3.39e-09` to `2.41e-08`). Together with the previous absent direct proton QP bridge trace, this
makes a direct proton QP D2H/post-transfer normalization bug unlikely. The current HFB-91 blocker is the mixed neutron
device-owned feedback to shared `brin`/CPU proton HFB input handoff, or the need for a consistently device-owned blocking
density/normalization producer. No blocking speedup, default promotion, automatic scan, or odd-A/odd-odd residency completion
is claimed.

2026-05-02 HFB-91 proton `brin` restore causality probe: tracked machine-readable evidence is in
`metadata/hfb91_brin_proton_restore_probe.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_RESTORE=1`, active only with the existing unsafe
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` probe, to restore proton particle-hole `brin` segments for
`ib=2,4,6,8` from the pre-Broyden snapshot after CPU Broyden and emit `[BLOCK_BRIN_PROTON_RESTORE]`. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The required Cr50 smoke
`audit_runs/hfb91_brin_restore_cr50_smoke_20260502` passes (`20.2 s`, `ehfb=-542.724908`, sustained,
H2D/D2H `0.177/20.500 MiB`). The guarded Cr51 rerun remains CPU-owned boundary evidence (`17.3 s`, `106/106`,
energy diff `0`, tiny bursts, H2D/D2H `0.000/0.000 MiB`) and does not activate the restore trace. The unsafe Cr51
restore probe preserves selected neutron `block=4 state=1` and final/component agreement (`overall_max_abs_diff_vs_cpu=1.816e-09`;
selected finite-range, Coulomb, pairing, `rho_rho`, and total-energy component deltas remain `0.000e+00` at printed
precision), but strict rows still fail (`127/106`, row status `1`) and timing remains slower than CPU (`27.6 s` versus
`9.2 s`, H2D/D2H `2.648/6.426 MiB`). At common iteration 41 the restore mechanically zeros the post-Broyden proton
p-h block deltas for `ib=2,4,6,8`, proving partial causality in the shared-`brin` handoff because the rejected unsafe
path improves from the prior `200/106` rows and `47.4 s`. It is not a sufficient repair: the rho-rho point remains
unsafe-like (`ro_p` delta about `+1.363e-11`; aggregate `rhorho` delta about `+1.381e-08` versus the guarded CPU-owned
path), strict rows still fail, and the intervention is explicitly mixed CPU-compatible feedback. The next source target
is earlier shared-feedback repair before density/normalization, or a consistently device-owned blocking
density/normalization producer. No blocking speedup, default promotion, automatic scan, or odd-A/odd-odd residency
completion is claimed.

2026-05-02 HFB-91 pre-Broyden proton `brin` restore causality probe: tracked machine-readable evidence is in
`metadata/hfb91_pre_broyden_brin_probe.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_PRE_BROYDEN_RESTORE=1`, active only with the existing unsafe
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` probe, to restore targeted proton p-h `brout` segments
for `ib=2,4,6,8` to the pre-Broyden `brin` input before CPU Broyden and emit
`[BLOCK_BRIN_PROTON_PRE_BROYDEN_RESTORE]`. Build `make -C code/src all USE_GPU=1 -B` passes with
existing CUDA unused-variable warnings. The required Cr50 smoke
`audit_runs/hfb91_prebrin_restore_cr50_smoke_20260502` passes (`13.2 s`, `ehfb=-542.724908`,
sustained, H2D/D2H `0.171/14.592 MiB`). The guarded Cr51 rerun remains CPU-owned boundary evidence
(`16.9 s`, `106/106`, energy diff `0`, tiny bursts, H2D/D2H `0.000/0.000 MiB`) and does not activate
the pre-Broyden restore trace. The unsafe Cr51 pre-Broyden probe mechanically zeroes the targeted
pre-CPU-Broyden proton p-h residual for `ib=2,4,6,8`, but it remains rejected: strict rows are
`140/106`, timing is slower than CPU (`31.3 s` versus `9.2 s`), H2D/D2H are `3.178/7.451 MiB`, and
the same-build post-Broyden restore A/B remains better but still rejected (`127/106`, `27.3 s`,
H2D/D2H `2.648/6.426 MiB`). Final observables/components are not sufficient to promote the path:
the unsafe pre-Broyden probe keeps selected finite-range, pairing, Coulomb, and total-energy
components clean at printed precision, but `volume_energy`/`rho_rho` differ by `1.000e-06` at printed
precision and strict rows fail. At common iteration 41, the pre-Broyden probe reduces the rho-rho
point delta versus the post-Broyden A/B but does not remove it (`ro_p` delta `+9.128e-12`, aggregate
`rhorho` delta `+9.617e-09`; post-Broyden A/B was `+1.363e-11` and `+1.381e-08`). This rejects
earlier mixed CPU-compatible restore as a sufficient repair. The next implementation path is a
consistently device-owned blocking density/normalization producer, or an earlier shared-feedback
ownership repair before proton CPU `hfbdiag`/`densit()` normalization. No blocking speedup, default
promotion, automatic scan, or odd-A/odd-odd residency completion is claimed.

2026-05-02 HFB-91 device-density shadow probe: tracked machine-readable evidence is in
`metadata/hfb91_device_density_shadow_probe.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSITY_SHADOW=1`, active only with the existing unsafe
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` probe, to snapshot persistent device QP columns inside
`densit()` and recompute a shadow blocking density/normalization for `norm_s_n`, `norm_s_p`,
`piu_n`, `piu_p`, raw/final `ro(81,1:2)`, and the neutron-PH packed-index-1 rho-rho point/aggregate.
This is shadow-only and does not alter `ro`, `brin`, HFBdiag, defaults, or promotion gates. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The required
Cr50 smoke `audit_runs/hfb91_density_shadow_v3_cr50_smoke_20260502` passes (`17.0 s`,
`ehfb=-542.724909`, sustained, H2D/D2H `0.174/17.546 MiB`). The guarded Cr51 rerun remains
CPU-owned boundary evidence (`16.9 s`, `106/106`, energy diff `0`, tiny bursts, H2D/D2H
`0.000/0.000 MiB`) and does not activate the device-density shadow. The unsafe Cr51 density-shadow
probe remains rejected (`200/106`, `47.0 s` versus CPU `9.2 s`, H2D/D2H `5.622/13.937 MiB`) even
though energy diff is `0` and selected final/component observables remain clean at printed precision
except the known `volume_energy`/`rho_rho` printed `1.000e-06` difference. The new shadow result is
decisive for ownership: at common iteration 41 and selected neutron state `1`, the device-owned
neutron density matches host `densit()` to printed precision (`raw_ro_n`, `norm_s_n`, `piu_n`, and
final `ro_n` all zero-delta except `1.39e-17` final roundoff), but the persistent device QP buffers
carry no proton density/normalization contribution (`device_raw_p=0`, `device_norm_s_p=0`,
`device_piu_p=0`, `device_final_p=0`) while host `densit()` still consumes CPU proton QP columns
(`host_raw_p=0.11871044905687618`, `host_norm_s_p=23.999999998372981`,
`host_piu_p=2.0000000001355849`, `host_final_p=0.08306533467334999`). This rejects the current
unsafe path as a consistently device-owned blocking density/normalization producer: it is mixed
neutron-device/proton-CPU blocking semantics. HFB-91 remains active; the next implementation target
is to populate/synchronize proton QP columns into persistent device buffers for the WEL-backed
blocking density/normalization path, or add an explicit fatal/trace gate stating that cross-isospin
proton density normalization is CPU-owned and blocks residency. No blocking speedup, default
promotion, automatic scan, or odd-A/odd-odd residency completion is claimed.

2026-05-02 HFB-91 proton QP device-density sync probe: tracked machine-readable evidence is in
`metadata/hfb91_proton_qp_device_density_probe.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_QP_SYNC=1`, active only with
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` and
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSITY_SHADOW=1`, to mirror finalized CPU proton QP columns
into persistent device buffers for the selected density shadow. This is shadow-only and does not
alter production defaults, `ro`, `brin`, HFBdiag behavior, automatic blocking scans, or promotion
gates. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable
warnings. The Cr50 smoke `audit_runs/hfb91_proton_sync_v1_cr50_smoke_20260502` passes
(`16.8 s`, `ehfb=-542.724908`, sustained, H2D/D2H `0.173/16.741 MiB`). The guarded Cr51
rerun remains CPU-owned boundary evidence (`17.6 s`, `106/106`, energy diff `0`, tiny bursts,
H2D/D2H `0.000/0.000 MiB`). The unsafe Cr51 proton-sync shadow rerun proves the missing proton
device shadow can be populated, but remains rejected (`200/106`, `48.8 s` versus CPU `9.2 s`,
H2D/D2H `11.195/13.937 MiB`). At common iteration 41 the selected device shadow now matches
host `densit()` for cross-isospin density/normalization: `raw_ro_p=0.11871044905687618`,
`norm_s_p=23.999999998372981`, `piu_p=2.0000000001355849`, and
`final_ro_p=0.08306533467334999` all match at roundoff; the rho-rho point delta is
`-8.882e-16` and aggregate delta is `0`. Final observables/components remain clean at printed
precision except the known `volume_energy`/`rho_rho` printed `1.000e-06` difference, but strict
rows still fail and timing/transfer are worse. This rejects missing proton device-density shadow
as the active source. The remaining HFB-91 blocker is earlier shared-feedback ownership into CPU
proton HFBdiag/QP generation, or the lack of a consistently device-owned proton HFB/QP producer
for blocking density/normalization. No blocking speedup, default promotion, automatic scan, or
odd-A/odd-odd residency completion is claimed.

2026-05-02 HFB-91 proton HFB/QP device-ownership attempt: tracked machine-readable evidence is in
`metadata/hfb91_proton_hfbqp_device_attempt.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP=1`, active only with the existing unsafe
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` probe, to let the WEL-backed blocked-restart proton
HFB/QP pass enter the device `qp_columns` path instead of relying on CPU-generated proton QP
columns mirrored into device buffers. Production defaults, the guarded CPU-owned path, mixed
`brin` restore probes, and automatic blocking scans are unchanged. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The Cr50
smoke `audit_runs/hfb91_proton_hfbqp_v1_cr50_smoke_20260502` passes (`16.2 s`,
`ehfb=-542.724908`, sustained, H2D/D2H `0.174/17.278 MiB`). The guarded Cr51 rerun remains
CPU-owned boundary evidence (`17.4 s`, `106/106`, energy diff `0`, tiny bursts, H2D/D2H
`0.000/0.000 MiB`); `[BLOCK_PROTON_HFBQP_GATE]` reports `requested=T` but `unsafe_env=F`,
`active=F`, and `use_device=F`. The unsafe proton-HFB/QP rerun makes the representative proton
blocks device-owned (`[BLOCK_PROTON_HFBQP_BLOCK]` fires 1300 times; at iteration 41 `ib=2,4,6,8`
all have `use_device=T`, `live_sync=T`, and `info=0`) and the density shadow remains host/device
roundoff-clean without the CPU proton-QP mirror sync (`delta_raw_p=0`, `delta_norm_s_p=0`,
`delta_piu_p=0`, `delta_final_p=0`, `delta_rhorho_point=0`, `delta_rhorho_aggregate=0`). It is
still rejected: strict rows are `191/106`, timing is far slower than CPU (`82.1 s` versus
`9.2 s`), and D2H grows to `68.653 MiB` dominated by `hfbdiag.qp_v_columns` and
`hfbdiag.qp_u_columns` readback (`32.381 MiB/28849x` each). Final observables/components remain
clean at printed precision (`overall_max_abs_diff_vs_cpu=1.756e-08`, selected finite-range,
pairing, Coulomb, `rho_rho`, volume, and total-energy components unchanged), with no CUDA,
cuSOLVER, NaN, illegal-access, or solver-failure markers. This proves the first narrow proton
HFB/QP device-owned attempt is possible but not a repair. HFB-91 remains active; the next blocker
is earlier shared-feedback/Broyden ownership or QP-column readback/scoring semantics under true
neutron+proton device HFB/QP ownership, not density-shadow population or CPU proton QP mirroring.
No blocking speedup, default promotion, automatic scan, or odd-A/odd-odd residency completion is
claimed.

2026-05-02 HFB-91 score/readback divergence trace: tracked machine-readable evidence is in
`metadata/hfb91_score_detail_qp_bridge_trace.json`. HFB-91 adds default-off `[BLOCK_GPU_SCORE_DETAIL]` in the unsafe
blocking device-scoring path and extends `[BLOCK_QP_NORM_BRIDGE]` to the default-off proton HFB/QP device branch so
same-input CPU DSYEVD shadows and persistent QP column checks run for proton blocks `ib=2,4,6,8`. The switches remain
behind `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` and `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP=1`; production
defaults, the guarded CPU-owned path, mixed restore probes, and automatic blocking scans are unchanged. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The required Cr50 smoke
`audit_runs/hfb91_score_detail_v2_cr50_smoke_20260502` passes (`16.1 s`, `ehfb=-542.724908`, sustained, H2D/D2H
`0.173/16.472 MiB`). The guarded Cr51 rerun remains CPU-owned boundary evidence (`17.1 s`, `106/106`, energy diff `0`,
tiny bursts, H2D/D2H `0.000/0.000 MiB`). The unsafe Cr51 proton-HFB/QP rerun remains rejected (`191/106`, `90.3 s`
versus CPU `9.2 s`, sustained, H2D/D2H `5.256/73.022 MiB`; top D2H transfers are `hfbdiag.qp_v_columns` and
`hfbdiag.qp_u_columns`, `32.381 MiB/28849x` each, plus trace readbacks). Final observables/components remain clean at
printed precision (`overall_max_abs_diff_vs_cpu=1.756e-08`, selected finite-range, pairing, Coulomb, `rho_rho`, volume,
and total-energy components unchanged), and no CUDA/cuSOLVER/NaN/illegal-access markers appear. The first strict row
divergence under true neutron+proton device HFB/QP ownership is row index `102`, blocked row `40B`: CPU prints residual
`0.00000000` and time `0.22`, while the unsafe path prints residual `0.00000001` and time `0.20`; this is the same first
exact diff seen in prior unsafe proton-sync, density-shadow, and baseline unsafe runs. The new scoring trace excludes
candidate selection and overlap scoring: for iterations 38-42, CPU and GPU score arrays choose neutron `gpu_k=1`,
`cpu_k=1`, `final_k=1`, and `max_abs=0.000e+00`; `[BLOCK_RESTART_QP_GATE]` reports the same selected neutron
`block=4 state=1`, `use_device=T`, `qp_sync=T`, `block_ready=T`, and `score_active=T`. The new proton QP bridge excludes
same-input proton HFB/QP arithmetic and direct QP-column readback as the large blocker: 1300 `[BLOCK_QP_NORM_BRIDGE]`
records for `ib=2,4,6,8` have max eigenvalue delta `3.055e-13`, max sign-invariant U/V vector delta `5.068e-14`,
max `|du_sq|=4.263e-14`, max `|dv_sq|=1.177e-14`, and persistent device readback deltas `0`. Density shadow remains
roundoff-clean (`raw`, `norm_s`, `piu`, final `ro(81,1:2)`, rho-rho point, and aggregate deltas all zero or roundoff).
HFB-91 therefore remains active: the remaining blocker is earlier shared-feedback/Broyden residual trajectory or
convergence-scalar/row-printing semantics under device-HFB feedback, not selected-state metadata, CPU/GPU overlap scoring,
QP-column readback, same-input proton device-HFB arithmetic, density-shadow population, final components, speedup, defaults,
or automatic scans.

2026-05-02 HFB-91 convergence/row-tail trace: tracked machine-readable evidence is in
`metadata/hfb91_convergence_row_tail_trace.json`. HFB-91 extends the existing default-off `[BLOCK_ROW_TRACE]` in
`iter()` to record the row-print source scalar `si`, `epsi`, energy and particle-number deltas, and the active
`brout-brin` residual shape. This is behavior-neutral and runs only under the existing blocking READ/WEL Broyden trace
window. Build `make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The Cr50 smoke
`audit_runs/hfb91_convergence_v1_cr50_smoke_20260502` passes (`18.4 s`, `ehfb=-542.724908`, sustained, H2D/D2H
`0.176/19.426 MiB`). The guarded Cr51 rerun remains CPU-owned boundary evidence (`17.1 s`, `106/106`, energy diff `0`,
tiny bursts, H2D/D2H `0.000/0.000 MiB`). The unsafe proton-HFB/QP rerun remains rejected (`191/106`, `89.6 s` versus
CPU `9.2 s`, sustained, H2D/D2H `5.256/89.822 MiB`; top D2H transfers are still `hfbdiag.qp_v_columns` and
`hfbdiag.qp_u_columns`, `32.381 MiB/28849x` each). Final observables/components remain clean at printed precision
(`overall_max_abs_diff_vs_cpu=1.756e-08`, energy diff `0`, selected finite-range, pairing, Coulomb, `rho_rho`, volume,
and total-energy components unchanged), and no CUDA/cuSOLVER/NaN/illegal-access markers appear.

The trace identifies the first strict row difference as a real convergence-scalar trajectory difference, not a scoring,
density, QP-readback, or final-observable issue. The first differing row is still row index `102`, blocked row `40B`:
CPU prints `si=0.00000000`, unsafe prints `si=0.00000001`. The underlying values are guarded
`si=4.062229663759354e-09` versus unsafe `si=7.424453940529929e-09`; both print through `f12.8`. The stopping gate is
`iiter >= mini+1 .and. si < epsi` with `epsi=1e-09`. Guarded reaches `si=9.889475904856226e-10` at iteration `42` and
stops; unsafe is still `8.130882633849978e-09` at iteration `42` and does not satisfy the same gate until iteration `127`
(`si=4.519264962254965e-10`). The pre-CPU-Broyden residual max follows the same `si` values; at iterations `38-42` the
guarded path reports `3.268e-09`, `9.002e-09`, `4.062e-09`, `6.547e-09`, `9.889e-10`, while unsafe reports
`4.588e-09`, `7.211e-09`, `7.424e-09`, `1.651e-08`, `8.131e-09`. Both paths use CPU Broyden for this blocked WEL branch,
but the unsafe path carries `brin_ready=T` from the device-HFB/QP phase into the shared residual trajectory. HFB-91 remains
active and non-promoted: the next narrow target is the shared `brin`/Broyden residual trajectory under device-HFB feedback,
or an explicit strict-row policy decision, not more score, density-shadow, or direct QP-readback tracing.

2026-05-02 HFB-91 Broyden-entry `brin` ownership sync probe: tracked machine-readable evidence is in
`metadata/hfb91_brin_cpu_entry_sync_probe.json`. HFB-91 adds default-off
`HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_CPU_ENTRY_SYNC=1`, active only with
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` and
`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP=1`. The probe traces the active
`brout-brin` vector before CPU Broyden, copies `d_brin` to host `brin`, marks device `brin` dirty, and traces the
post-sync CPU-Broyden residual. It is disabled by default and does not alter the guarded CPU-owned path. Build
`make -C code/src all USE_GPU=1 -B` passes with existing CUDA unused-variable warnings. The Cr50 smoke
`audit_runs/hfb91_brin_entry_v1_cr50_smoke_20260502` passes (`13.7 s`, `ehfb=-542.724909`, sustained, H2D/D2H
`0.171/14.055 MiB`). The guarded Cr51 rerun remains CPU-owned boundary evidence (`16.8 s`, `106/106`, energy diff `0`,
tiny bursts, H2D/D2H `0.000/0.000 MiB`). The unsafe probe remains rejected (`191/106`, `90.1 s` versus CPU `9.2 s`,
sustained, H2D/D2H `5.256/94.997 MiB`; new D2H label `gamdel.block_brin_cpu_entry_sync` is `5.174 MiB/127x`).
Final observables/components remain clean at printed precision (`overall_max_abs_diff_vs_cpu=1.756e-08`, energy diff `0`,
selected finite-range, pairing, Coulomb, `rho_rho`, volume, and total-energy components unchanged), and no
CUDA/cuSOLVER/NaN/illegal-access markers appear.

The probe proves that the stale `brin_ready` flag is not sufficient to explain the row-tail failure. In the unsafe run,
`[BLOCK_BRIN_CPU_ENTRY_SYNC]` fires at every traced CPU-Broyden entry and changes the trace flag from `brin_ready=T` to
`brin_ready=F`, but the before/after-sync residual is identical. The strict-row trajectory is also identical to the prior
unsafe convergence trace: iteration `42` remains `si=8.130882633849978e-09`, the stop remains iteration `127`
(`si=4.519264962254965e-10`), and the first visible row-tail difference remains row index `102` / `40B`
(`0.00000000 -> 0.00000001`). HFB-91 remains active and non-promoted: the active blocker is the actual residual values
produced by the unsafe device-feedback path before CPU Broyden, or the need for a consistently device-owned blocking
Broyden/residual path, not a missing CPU-entry `brin` synchronization or ownership-flag translation.

2026-04-30 HFB-13 odd-proton blocking interpretation: `mn51_d1s_n08_blockp_specific` extends the same specific-blocking
fallback coverage to the proton channel. The CPU baseline and guarded GPU-audit fallback select the same final proton blocked
state: `block=4`, `state=1`, `Eqp=1.15718252`, `Dqpe=0.00000000`, `Ovlp=1.00000000`, label `3-[3,2,1]`. The guarded
fallback matches `97/97` rows, final energy, and final observables exactly at printed precision with H2D/D2H both
`0.000 MiB`. HFB-41 later adds odd-odd specific-blocking fallback coverage; this still does not validate automatic proton
blocking, raw candidate score arrays, or a real GPU-resident blocking path.

2026-04-30 HFB-16 blocking candidate-scoring boundary interpretation: the existing GPU blocked-overlap kernel and bridge
remain intentionally unreachable for real blocking inputs because `hfbdiag` disables `use_device_hfb_build`, qp-vector
device sync, and the final qp host-to-device sync whenever `Any(nkblo_INI /= 0)`. A fresh current-source Cr51 specific
odd-neutron CPU run and a serialized `gpu-audit` fallback run both finished without errors at `ehfb=-552.739449`, selected
the same final neutron blocked state (`block=4`, `state=1`, `Eqp=2.40443367`, `Dqpe=0.37705553`, `Ovlp=1.00000000`,
label `3-[3,2,1]`), and matched final observables exactly. The current-source row trajectory is now `123` rows, so the
older HFB-12 CPU reference with `106` rows is stale for strict trajectory comparison; against the fresh current-source CPU
reference, the guarded GPU fallback reports `123/123` rows with `rows_physics_diff_status=0`. H2D/D2H stayed
`0.000 MiB`, confirming that blocking did not introduce a broad qp pullback. Policy: keep candidate scoring and overlap
selection as a CPU-owned final boundary until automatic odd-neutron, automatic odd-proton, and raw candidate score/overlap
arrays are compared without reopening the rejected unguarded finite-range GPU path.

2026-05-01 HFB-41 odd-odd blocking interpretation: `mn52_d1s_n08_blockpn_specific` adds the first D1S odd-odd
specific-blocking truth-set case. The CPU baseline and guarded GPU-audit fallback select the same final neutron and proton
blocked states: neutron `block=4`, `state=1`, `Eqp=2.34787702`, `Dqpe=0.41690450`, `Ovlp=0.68330489`, label
`3-[3,2,1]`; proton `block=4`, `state=1`, `Eqp=1.14378850`, `Dqpe=-0.00000000`, `Ovlp=0.51708747`, label
`3-[3,2,1]`. The CPU baseline command
`python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case mn52_d1s_n08_blockpn_specific --mode cpu-gogny --output-root audit_runs/hfb41_mn52_blockpn_cpu_20260501`
finished `status=0`, `ended_without_errors`, in `24.5 s` with `65` rows, `ehfb=-566.439397`, and H2D/D2H
`0.000/0.000 MiB`. The serialized GPU comparison command
`python tools/gpu_serial_run.py --name hfb41-mn52-blockpn-gpu-audit-ref -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case mn52_d1s_n08_blockpn_specific --mode gpu-audit --reference-root audit_runs/hfb41_mn52_blockpn_cpu_20260501/cpu-gogny --output-root audit_runs/hfb41_mn52_blockpn_gpu_ref_20260501`
finished `status=0`, `ended_without_errors`, in `25.0 s` with `65/65` rows, `rows_physics_diff_status=0`, identical final
energy, and H2D/D2H `0.000/0.000 MiB`. `tools/compare_thoout_observables.py` reports
`overall_max_abs_diff_vs_cpu=0.000e+00`. This is CPU-owned fallback and final-selection evidence only; it does not promote a
GPU-resident blocking path.

2026-04-30 HFB-14 Coulomb matrix interpretation: the strict truth set now has explicit CPU-Gogny baselines for all
missing Coulomb targets: `icou=-5,-3,-2,-1,1,2`. The substitution branches are final-observable clean in GPU audit:
`icou=1` has `energy_diff=0` and final-observable max diff `1.718e-08`, and `icou=2` has `energy_diff=0`, `26/26`
rows, and final-observable max diff `1.635e-10`. The negative Gaussian/mixed branches are not physics-clean on the
current GPU audit path despite solver success. For `icou=-5` and `icou=-1`, the GPU output prints zero Coulomb
components where the CPU baseline has nonzero Coulomb energy; the final energy and observable differences are large.
Treat HFB-14 as Coulomb coverage/discovery evidence only, not a default-promotion expansion. Follow-up HFB-48 tracks the
next narrower hypothesis: localize the Gaussian Coulomb ownership/component path for `icou=-5,-3,-2,-1` starting from the
small Cr50 N08 matrix before reusing the Pb208 `icou=-4` promotion claim for other negative branches.

Top audited transfer sites for Sn120:

- `expect_fr.rk`: 820.4 MiB H2D over 93 copies.
- `expect_fr.ak`: 820.4 MiB H2D over 93 copies.
- `gamdel.brout_cpu_fallback_mix`: 202.2 MiB D2H over 92 copies.
- `hfbdiag.RVqp/RUqp`: 403.8 MiB H2D total over 372 copies.

This shifts the next Sn120-specific work from "make the large case run" to "remove the per-iteration `rk/ak`, qp, and CPU-Broyden bridges."

### 2026-04-23 Large-Field Revalidation Update

The local-field GPU path is no longer in the "known wrong physics" bucket. New debug shadow checks showed that the large local-field kernel, the GPU `brout` pack, and GPU Broyden all match their CPU counterparts to roundoff through the late-iteration region that had previously failed. A full traced run then reached completion with no reported CUDA stage error, and a clean audit-mode rerun matched the stable 399.9 s baseline on both final energy and normalized iteration rows.

What changed in the diagnosis:

- The previous late `pack_brout`/`ALambda_gpu_zero_temp` failures did not reproduce in either a traced full run or a fresh audit-mode repro-check on 2026-04-23.
- The large local-field path is therefore physics-correct again for the full Sn120 even-even zero-temperature D1S target tested here.
- The remaining reason not to promote it is performance: the current repro-checks land at `415.4 s` and `421.0 s`, both slower than the reproducible `399.9 s` max-workspace baseline.
- The next job on this branch is now performance forensics, not correctness triage: identify why the once-fast `382.5 s` local-field path lost its speed margin and recover that win reproducibly before changing defaults.

Performance forensics immediately after that revalidation identified the missing ingredient: the fast path was never "large field only". The old `382.5 s` run used the combined large-`expect` plus large-field configuration, which restored `densit_host_mirror_ro_only` and collapsed the iterative D2H density mirror from `43.840 MiB` back to `8.364 MiB`. Re-running that exact combined path on 2026-04-23 produced two consecutive clean full Sn120 completions:

- Repro-check A: `391.8 s`, `ehfb=-1385.166935`, `94/94` normalized rows versus the 399.9 s baseline, D2H `8.364 MiB`.
- Repro-check B: `383.7 s`, `ehfb=-1385.166935`, `94/94` normalized rows versus the 399.9 s baseline, D2H `8.364 MiB`.

The stage split explains the regained speedup:

- Field-only repro-check (`421.0 s`) kept full density mirrors, so `expect()` stayed near `0.495 s/iter`.
- Combined large-`expect` plus large-field repro-check (`383.7 s`) restored `ro`-only density mirrors, so `expect()` dropped back to about `0.150 s/iter`.
- Relative to the original `382.5 s` run, the new `383.7 s` run is effectively recovered: mean `expect()` differs by only about `4e-4 s/iter`, and mean `gamdel()` by about `6.5e-3 s/iter`.

So the current safe interpretation is:

- `399.9 s` remains the stable promoted baseline until the combined path is validated on a broader Gogny matrix.
- The combined large-`expect` plus large-field path is again the leading Sn120 performance candidate and is now supported by two clean full-run reproductions on 2026-04-23.

### 2026-04-23 Broader Core-Matrix Validation Update

The next roadmap step after restoring the fast combined path was to check the broader core even-even matrix one case at a time. That validation is now partly complete for the cases already present in the truth set plus the extracted `run_000014` large-D1S input:

- `dy152_d1s_n14_q20` with the combined env completed in `27.7 s`, matched the prior audit reference exactly (`energy_diff=0`, `40/40` rows), and showed `H2D=0`, `D2H=0`. This is the expected result for a constrained case where the large combined path is not eligible and must fall back cleanly.
- `pb208_d1s_n12_coul_gauss` with the combined env completed in `22.1 s`, matched the prior Pb208 GPU-Broyden audit exactly (`energy_diff=0`, `39/39` rows), and kept the same Coulomb-Gaussian transfer signature (`H2D=0.519 MiB`, `D2H=10.898 MiB`). This is the expected clean fallback for the `icou=-4`, `n00=12` branch.
- Extracted `run_000014` with the combined env completed in `403.3 s`, `ended_without_errors`, `ehfb=-1385.166935`, `H2D=2.393 MiB`, `D2H=8.364 MiB`, and the live trace showed the same restored fast-path signature as Sn120: `field_path=device`, `broyden=gpu`, and per-iteration `ro`-only density mirrors.
- The legacy extracted `run_000014` reference output is not a clean branch comparator: it reports `96` rows and differs slightly in final energy (`-1385.166912`). The extracted namelist is byte-identical to the Sn120 large-D1S input used in the current truth set, so the meaningful branch-local comparison is against the current stable Sn120 baseline. Under that comparison, normalized iteration rows are byte-identical (`94/94`) and final `ehfb` matches exactly at printed precision.

So the immediate broader-validation milestone is no longer "unverified". The combined path now has:

- two clean full Sn120 reproductions at `391.8 s` and `383.7 s`
- one clean `run_000014`-style large-D1S reproduction at `403.3 s`
- clean fallback behavior on Dy152 constrained and Pb208 Coulomb-Gaussian cases

This still does not justify blanket default promotion for every Gogny branch, but it does remove the earlier concern that the restored fast path might only be a single-case Sn120 artifact.

### 2026-04-23 Sn120 Final-Observable Comparison Update

The next large-case correctness milestone after broader matrix validation was to compare the final Sn120 CPU, stable-GPU, and fast-combined-GPU outputs at the component-energy and density-sensitive observable level. That comparison is now completed using the final `thoout.dat` block from:

- `audit_runs/gogny_truth_set_phase7_large_cpu_full_20260419/cpu-gogny/sn120_d1s_n20_nocoul/thoout.dat`
- `audit_runs/gogny_truth_set_phase7_max_workspace_sn120_full_20260422/gpu-large-device-audit/sn120_d1s_n20_nocoul/thoout.dat`
- `audit_runs/gogny_truth_set_phase7_combined_expect_field_reprocheck_b_20260423/gpu-large-device-expect-audit/sn120_d1s_n20_nocoul/thoout.dat`

Evidence from the parsed final-observable block:

- The stable GPU and fast combined GPU outputs match each other at printed precision across all parsed observables.
- The overall maximum absolute drift versus the CPU control is `2.052e-06`, coming from the canonical-energy sum; all displayed component energies and final `ehfb` agree within `2e-6`.
- Density-sensitive observables also match at printed precision: requested and unprojected particle numbers, `Lambda (alast)`, pairing gaps, pairing energy, rms and charge radii, `beta2`, multipoles, and `<J^2>`.
- Finite-range energy components remain clean after the restored fast path: direct, exchange, total, and pairing terms match the stable GPU output exactly at printed precision and differ from CPU by at most `1e-6` to `2e-6`.

Current caveat:

- This closes the observable-level comparison, not a raw-array proof. The branch outputs do not yet archive a simple text or decoded binary dump of the final `rho` and `kappa` arrays, so HFB-17 accepts printed density-sensitive final observables as the current proof boundary rather than claiming an array-level artifact. On 2026-04-30, the referenced Sn120 `thoout.dat` artifacts were not present in the persistent workspace, so the closure used the smallest local CPU-vs-GPU Gogny check instead: `python tools/gpu_serial_run.py --name hfb17-cr50-final-observable-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb17_cr50_final_observable_smoke_20260430` completed with `status=0`, `solver=ended_without_errors`, `elapsed=26.0s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.000/0.000 MiB`; the paired `cpu-gogny` run completed in `28.7s` with the same energy. `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb17_cr50_cpu_baseline_20260430/suite_summary.tsv --candidate-summary audit_runs/hfb17_cr50_final_observable_smoke_20260430/suite_summary.tsv` reported `67/67` rows and `delta_energy=0`, and `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb17_cr50_cpu_baseline_20260430/cpu-gogny/cr50_d1s_n08_nocoul/thoout.dat --run gpu=audit_runs/hfb17_cr50_final_observable_smoke_20260430/gpu-audit/cr50_d1s_n08_nocoul/thoout.dat` reported `overall_max_abs_diff_vs_cpu=0.000e+00`. This is HFB-17 correctness/discovery evidence only; it does not promote any new GPU default and leaves a future raw-array dump/comparator as optional publishability hardening.

### 2026-04-20 `rk/ak` Residency Update

The large even-even D1S path now builds device `rk/ak` directly from the device QP buffers after CPU hfbdiag has produced the conservative host reference. This is not yet full HFB residency, because QP vectors are still uploaded from CPU hfbdiag, but it removes the largest finite-range `expect()` bridge without enabling the slower large-HFB device-QP mode.

Evidence:

- Cr50 forced-path smoke with `HFBTHO_RKAK_GPU_TAKEOVER=0`: `24.9 s`, `ended_without_errors`, `ehfb=-542.724908`, `[RKAK_DEVICE_BUILD]` emitted every iteration.
- Sn120 GPU audit: `441.2 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, H2D `426.7 MiB`, D2H `246.1 MiB`.
- Sn120 GPU default: `433.6 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, max GPU memory `3795 MiB`.
- CPU-vs-GPU Sn120 delta remains about `-2.0e-6` at printed precision with matching `94/94` row counts.

Transfer impact:

- `expect_fr.rk`: reduced from `820.4 MiB / 93 copies` to `8.8 MiB / 1 copy` in the Sn120 audit.
- `expect_fr.ak`: reduced from `820.4 MiB / 93 copies` to `8.8 MiB / 1 copy` in the Sn120 audit.
- The remaining `expect_fr.rk/ak` copy is a final-observable boundary after convergence, not a steady-iteration bridge.
- New top Sn120 blockers are `gamdel.brout_cpu_fallback_mix` D2H (`202.2 MiB / 92 copies`) and `hfbdiag.RVqp/RUqp` H2D (`403.8 MiB total / 372 copies`).

### 2026-04-20 Device-HFB GPU-Broyden Update

GPU Broyden is now default-on only for Gogny cases where the next HFB diagonalization already consumes device `brin`. This is deliberately narrower than "all Gogny": for large Sn120 default, HFB is still CPU-owned, so running Broyden on GPU would merely replace a `brout` D2H with a mixed-`brin` D2H. The large `gamdel.brout_cpu_fallback_mix` bridge therefore remains pending until large-HFB device residency is ready.

Evidence:

- Cr50 GPU audit with GPU Broyden: `15.0 s`, `ended_without_errors`, `ehfb=-542.724908`, H2D `0.171 MiB`, D2H `14.046 MiB`.
- Cr50 GPU default with GPU Broyden: `17.5 s`, `ended_without_errors`, `ehfb=-542.724909`.
- Pb208 Coulomb-Gaussian GPU audit with GPU Broyden: `24.8 s`, `ended_without_errors`, `ehfb=-1648.700670`, H2D `0.519 MiB`, D2H `10.898 MiB`.
- Pb208 Coulomb-Gaussian GPU default with GPU Broyden: `21.2 s`, `ended_without_errors`, `ehfb=-1648.700670`.

Transfer impact for eligible small/device-HFB cases:

- Cr50 steady `gamdel.brout_cpu_mix` and `gamdel.brin_cpu_mix` copies are removed; only iteration-0/final-boundary copies remain.
- Pb208 steady `gamdel.brout_cpu_mix` and `gamdel.brin_cpu_mix` copies are removed; only iteration-0/final-boundary copies remain.
- Residency logs show `broyden=gpu`, `brout_d2h_for_cpu_mix=no`, and `brin_h2d_after_cpu_mix=no` throughout steady iterations.

Scope caveat:

- Cr50 reaches the same final energy while printed row counts vary across repeat runs. Observed GPU-Broyden audit repeats after the trace fix were `27.8 s / 90 rows / D2H 24.251 MiB` and `20.5 s / 64 rows / D2H 17.269 MiB`; a fresh CPU-Gogny control also reached the same final energy with `136` rows. This is acceptable as a current performance result but still needs residual/component trajectory review before using row-count equality as a hard regression gate for GPU Broyden.
- Sn120 large default is intentionally unchanged by this switch until the large-HFB path owns device `brin`.

### 2026-04-20 Large Device-HFB Residency Probe

The large Sn120 device-HFB path now has an opt-in no-broad-bridge mode: `gpu-large-device-audit`. It enables large GPU HFB, device-owned qp vectors, GPU Broyden, device-built `rk/ak`, and device scalar metadata while keeping the current faster default path unchanged.

Evidence:

- Sn120 3-iteration smoke before large GPU Broyden: `39.1 s`, `ended_without_errors`, H2D `8.937 MiB`, D2H `13.955 MiB`; broad `hfbdiag.RVqp/RUqp` uploads were absent, but `gamdel.brout_cpu_fallback_mix` remained.
- Sn120 3-iteration smoke after large GPU Broyden: `39.7 s`, `ended_without_errors`, H2D `2.343 MiB`, D2H `7.360 MiB`; `gamdel.brout_cpu_fallback_mix` and repeated `iter.brin` uploads were removed.
- Sn120 3-iteration trace after device scalar metadata: `38.1 s`, `ended_without_errors`, H2D `2.343 MiB`, D2H `6.495 MiB`; trace showed `branch=metadata_device` and `alambda_gpu`, and `hfbdiag.pn/qp_eigenvalues` D2H disappeared.
- Sn120 full audit after device scalar metadata: `454.5 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, sustained GPU, max memory `4822 MiB`, H2D `2.393 MiB`, D2H `43.840 MiB`.

Transfer impact:

- Removed steady `hfbdiag.RVqp/RUqp` H2D from the large opt-in path.
- Removed steady `gamdel.brout_cpu_fallback_mix` D2H from the large opt-in path.
- Removed steady `hfbdiag.pn/qp_eigenvalues` D2H by using device scalar metadata and `ALambda_gpu`.
- Remaining full-audit D2H is dominated by density host mirrors: `densit.ro/tau/dro/dj/aka/nablar/nablaz/szfi/sfiz/srfi/sfir`, each `3.586 MiB / 94 copies`.
- 2026-04-22 density-mirror canary: reducing the large finite-range mirror to `ro` while using GPU `expect()` reductions changed the Sn120 3-iteration energy from `-1372.789952` to `-1373.310287`. Restoring the full mirror returned the energy to `-1372.789952`.
- Shadow evidence showed GPU `expect()` reductions matched the CPU coordinate loop at about `1e-12`; the failing dependency is the following host-owned local `field()` stage, which still consumes `tau/dro/dj/aka/nablar/nablaz/szfi/sfiz/srfi/sfir`.
- 2026-04-22 local-field canary: opt-in `HFBTHO_GOGNY_LARGE_GPU_FIELD=1` kept the Sn120 3-iteration energy at `-1372.789952` while reducing short-run D2H from `6.495 MiB` to `4.969 MiB`.
- Failed hypothesis: the large local-field GPU path produced one successful full Sn120 audit (`382.5 s`, D2H `8.364 MiB`) but was not reproducible. Later full audits failed at iterations 61 and 73 with CUDA failure in the finite-range GPU kernels followed by `ALambda_gpu_zero_temp did not converge`.
- Mitigation: `HFBTHO_GOGNY_LARGE_GPU_FIELD` is now additionally gated by `HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK`; the truth-set runner no longer exposes this mode. The official stable Sn120 resident baseline remains the max-workspace path at `399.9 s`.
- Failed hypothesis: suppressing the duplicate final/no-mixing `brout` readback passed the 3-iteration canary but failed the full Sn120 audit at iteration 61 with a CUDA `k_pack_brout` unknown error followed by `ALambda_gpu_zero_temp did not converge`. Leave both no-mixing readbacks intact until the final-observable/no-mixing ownership path is understood.
- Failed hypothesis: the D1S-promoted finite-range GPU path can be treated as force-family generic for D1. HFB-8 showed a clean-running but physically wrong Cr50 D1 GPU audit (`ehfb=-534.388673`) against the CPU D1 baseline (`ehfb=-456.375807`). Non-D1S Gogny forces are now conservative fallback cases until force-specific GPU matrix/field/component validation is added.
- Failed hypothesis: the D1S-promoted mixed finite-range GPU field path can be used unchanged for specific odd-neutron blocking. HFB-12 showed an unguarded Cr51 blocking GPU audit failed with `iter_fail=420` after only `16/106` rows. Blocking is now routed through CPU-owned finite-range fields until selected-candidate and overlap logic are validated for device residency.

Performance conclusion:

- The opt-in path is `2.736x` faster than CPU-Gogny (`1243.5 s -> 454.5 s`) and matches the Sn120 GPU energy/row count at printed precision.
- It is still slower than the current device-`rk/ak` audit baseline (`441.2 s -> 454.5 s`, speedup `0.971`) and slower than the current default (`433.6 s`).
- Do not promote large device-HFB/device-QP by default yet. The next bottleneck is GPU HFB eigensolver orchestration and synchronization, not broad PCIe transfer volume.

### 2026-04-22 Cached/Fused Large-HFB Metadata Scratch

The first GPU HFB orchestration optimization cached the per-block `A` and `W` scratch buffers used by `gpu_diagonalize_brin_block_device_metadata`, fused particle-number/eigenvalue metadata storage into one kernel, and removed the terminal host-wide synchronization from that helper. This removes repeated CUDA allocation/free churn and one metadata kernel launch per block while keeping the same cuSOLVER eigensolve and device-owned qp metadata semantics.

Evidence:

- Sn120 3-iteration smoke with cached scratch: `34.6 s` after the final error-handling cleanup, `ended_without_errors`, `ehfb=-1372.789952`, sustained GPU, H2D `2.343 MiB`, D2H `6.495 MiB`.
- Sn120 full audit with cached scratch: `421.6 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, sustained GPU, GPU active10 `93.6%`, mean utilization `85.1%`, max memory `3752 MiB`, H2D `2.393 MiB`, D2H `43.840 MiB`.
- Cr50 audit smoke with cached scratch: `12.8 s`, `ended_without_errors`, `ehfb=-542.724908`, sustained GPU, H2D `0.170 MiB`, D2H `13.241 MiB`; final energy matches the prior GPU-Broyden Cr50 audit while row count remains part of the known Cr50 convergence-path variability.
- Sn120 3-iteration smoke with fused metadata/no terminal sync: `34.1 s`, `ended_without_errors`, `ehfb=-1372.789952`, H2D `2.343 MiB`, D2H `6.495 MiB`.
- Sn120 full audit with fused metadata/no terminal sync: `411.1 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, sustained GPU, GPU active10 `90.9%`, mean utilization `85.4%`, max memory `3938 MiB`, H2D `2.393 MiB`, D2H `43.840 MiB`.
- Cr50 audit smoke with fused metadata/no terminal sync: `16.6 s`, `ended_without_errors`, `ehfb=-542.724908`; final energy remains stable while row count again varied (`62` rows), so keep using Cr50 as a physics smoke rather than a timing gate.
- Sn120 3-iteration trace with batched metadata `info` copy: `34.8 s`, `ended_without_errors`, `ehfb=-1372.789952`; trace confirms `branch=metadata_device_batch` and `max_info=0`.
- Sn120 full audit with batched metadata `info` copy: `404.6 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, sustained GPU, GPU active10 `92.6%`, mean utilization `85.7%`, max memory `3888 MiB`, H2D `2.393 MiB`, D2H `43.840 MiB`.
- Sn120 3-iteration trace with max workspace reuse: `33.7 s`, `ended_without_errors`, `ehfb=-1372.789952`; trace confirms `branch=metadata_device_batch` and `max_info=0`.
- Sn120 full audit with max workspace reuse: `399.9 s`, `ended_without_errors`, `ehfb=-1385.166935`, 94 rows, sustained GPU, GPU active10 `93.0%`, mean utilization `86.0%`, max memory `3907 MiB`, H2D `2.393 MiB`, D2H `43.840 MiB`.

Comparisons:

- Versus the previous large resident audit: `454.5 s -> 421.6 s`, speedup `1.078`, energy delta `0`, rows `94/94`.
- Versus the device-`rk/ak` audit baseline: `441.2 s -> 421.6 s`, speedup `1.046`, energy delta `0`, rows `94/94`.
- Versus the previous GPU default: `433.6 s -> 421.6 s`, speedup `1.028`, energy delta `0`, rows `94/94`.
- Versus CPU-Gogny: `1243.5 s -> 421.6 s`, speedup `2.949`, energy delta about `-2.0e-6`, rows `94/94`.
- Fused metadata/no terminal sync versus cached scratch: `421.6 s -> 411.1 s`, speedup `1.026`, energy delta `0`, rows `94/94`.
- Fused metadata/no terminal sync versus previous GPU default: `433.6 s -> 411.1 s`, speedup `1.055`, energy delta `0`, rows `94/94`.
- Fused metadata/no terminal sync versus CPU-Gogny: `1243.5 s -> 411.1 s`, speedup `3.025`, energy delta about `-2.0e-6`, rows `94/94`.
- Batched metadata `info` copy versus fused/no-sync: `411.1 s -> 404.6 s`, speedup `1.016`, energy delta `0`, rows `94/94`.
- Batched metadata `info` copy versus previous GPU default: `433.6 s -> 404.6 s`, speedup `1.072`, energy delta `0`, rows `94/94`.
- Batched metadata `info` copy versus CPU-Gogny: `1243.5 s -> 404.6 s`, speedup `3.073`, energy delta about `-2.0e-6`, rows `94/94`.
- Max workspace reuse versus batched metadata `info` copy: `404.6 s -> 399.9 s`, speedup `1.012`, energy delta `0`, rows `94/94`.
- Max workspace reuse versus previous GPU default: `433.6 s -> 399.9 s`, speedup `1.084`, energy delta `0`, rows `94/94`.
- Max workspace reuse versus CPU-Gogny: `1243.5 s -> 399.9 s`, speedup `3.110`, energy delta about `-2.0e-6`, rows `94/94`.
- Large local-field GPU experiment versus max workspace reuse: `399.9 s -> 382.5 s` in one successful run, but the result is not accepted because repeated full audits failed.

Performance conclusion:

- Full large-HFB/device-QP residency is now achievable and faster for the Sn120 even-even, zero-temperature, no-Coulomb D1S target, with the current best reproducible measured resident path at `399.9 s`.
- Promotion should still wait for the wider Gogny matrix: at minimum a repeated Sn120 run, Cr50, Pb208 Coulomb-Gaussian, Dy152 constrained, and a run_000014-like large D1S case.
- The next bottleneck remains HFB eigensolver orchestration: cuSOLVER calls are still per block, `info` is still copied to host per block, and the block loop is still CPU-orchestrated.

## Full Residency Definition

For this roadmap, a Gogny path is "fully resident" only when the steady iterative loop satisfies the following:

| State | Required owner in the hot loop |
|---|---|
| Gogny constants and basis maps | GPU after setup |
| HFB input vector `brin` | GPU after first iteration seed |
| HFB matrix blocks | Built from device state |
| HFB diagonalization outputs | GPU-owned eigenvectors, eigenvalues, qp metadata |
| Occupations and chemical-potential search inputs | GPU for the iterative path |
| `rk` and `ak` | GPU-owned, not uploaded each iteration |
| Local densities and pairing densities | GPU-owned |
| Gogny fields and Coulomb Gaussian fields | GPU-owned |
| Packed `brout` | GPU-owned |
| Broyden history and mixed `brin` | GPU-owned |
| Energy and convergence scalars | GPU reductions with scalar host readback only when needed |
| Final output data | Host-visible only at output boundaries, not during steady iterations |

Acceptable host boundaries:

- initial namelist and force setup
- low-frequency restart/input loading if mirrored onto device before iteration
- scalar convergence and error status
- final output/reporting
- explicit CPU shadow checks in debug or validation modes

Unacceptable in the final extreme path:

- per-iteration full qp-column D2H pullback
- per-iteration `rk/ak` H2D upload after HFB
- per-iteration full `brout` D2H only to run CPU Broyden
- disabling the GPU path for constraints, blocking, or finite temperature without an explicit staged fallback plan
- promoting a slower GPU mode only because it shows higher Task Manager utilization

## Execution Strategy

The safest order is to finish the common even-even zero-temperature path first, then widen the same ownership model to each Gogny variant.

Every phase has three gates:

- Physics gate: final energy, component energies, densities, constraints, blocking choices, and printed rows must match the CPU-authoritative baseline within documented tolerances.
- Residency gate: transfer audit must show the intended bridge is removed or reduced to scalar status.
- Performance gate: wall time and GPU activity must improve or the mode remains opt-in/debug-only.

The truth-set runner now has a machine-checkable default-promotion guard:

```bash
python tools/gogny_truth_set.py promotion-gate \
  --baseline-summary audit_runs/<current_default>/suite_summary.tsv \
  --candidate-summary audit_runs/<candidate>/suite_summary.tsv \
  --residency-policy total-transfer-reduction
```

The command rejects a candidate unless the baseline and candidate runs ended cleanly, candidate energy and normalized rows match the configured reference, the selected residency metric improves or satisfies an explicit ceiling, and candidate wall time is strictly faster than the baseline. Use a narrower residency policy such as `d2h-reduction` or a candidate-transfer ceiling when the intended bridge is directional or already scalar-sized.

## Master Checklist

Use this section as the working tracker. Mark an item complete only when it has code, a reproducible run, and a short note in this document or the audit summary.

Legend:

- `[x]` done and validated enough to build on
- `[ ]` pending
- `[~]` partially done, useful but not complete enough to close

### Branch and Safety

- [x] Create the Gogny-only residency roadmap.
- [x] Keep GPU behavior default-on only for paths with correctness and performance evidence.
- [x] Preserve kill switches for large density, large `brout` packing, CPU density, and shadow/audit modes.
- [x] Avoid committing generated binaries, run directories, and transient output.
- [x] Add explicit guardrails around partial GPU allocation failures.
- [x] Add CPU-density fallback after GPU-density setup or normalization failure.
- [x] Add runtime Gogny residency/timing breadcrumbs to truth-set runs.
- [x] Add a structured per-iteration residency status line to run logs.
- [x] Add a machine-readable promotion gate so default changes require physics, residency, and wall-time evidence.
- [x] Add a memory-budget table for RTX 3060-class 12 GiB cards and larger cards.

### Truth Set and Baselines

- [x] Add a one-by-one Gogny truth-set runner.
- [x] Add summary TSV output with elapsed time, solver status, energy, rows, GPU utilization, memory, and transfer totals.
- [x] Add transfer summary output with top H2D/D2H sites.
- [x] Add compare command for baseline-vs-candidate summary rows.
- [x] Allow compare command to accept either run directories or `suite_summary.tsv` files.
- [x] Add small even-even D1S case: `cr50_d1s_n08_nocoul`.
- [x] Add deformed constrained D1S case: `dy152_d1s_n14_q20`.
- [x] Add heavy Coulomb-Gaussian D1S case: `pb208_d1s_n12_coul_gauss`.
- [x] Add large even-even D1S target: `sn120_d1s_n20_nocoul`.
- [x] Add independent branch-local large even-even D1S target: `zr100_n20_gogny_nocoul`.
- [x] Run Cr50 CPU-Gogny control and GPU-default sanity case.
- [x] Run Dy152 CPU-Gogny and GPU-default controls.
- [x] Run Pb208 CPU-Gogny and GPU-default controls.
- [x] Run Sn120 GPU-default and GPU-audit after the large-density state fix.
- [x] Run Sn120 CPU-Gogny full control: 1243.5 s, 94 rows, `ehfb=-1385.166933`.
- [x] Promote the Sn120 CPU-Gogny full control to the catalog reference after the older max-workspace GPU reference was found to contain an obsolete zeroed `alast` trajectory tail.
- [x] Run Zr100 CPU-Gogny full control: 591.9 s, 46 rows, `ehfb=-1096.280224`.
- [x] Add at least one explicit `D1` force input: `cr50_d1_n08_nocoul`, CPU baseline `ehfb=-456.375807`, guarded GPU fallback matches with final observable max diff `2.615e-12`.
- [x] Add at least one explicit `D1p` force input: `cr50_d1p_n08_nocoul`, CPU baseline `ehfb=-456.489268`, guarded GPU fallback matches with final observable max diff `1.558e-11`.
- [x] Add at least one explicit `D1N` force input: `cr50_d1n_n08_nocoul`, CPU baseline `ehfb=-532.176579`, guarded GPU fallback matches with final observable max diff `9.550e-12`.
- [x] Add Coulomb substitution inputs for `icou=1` and `icou=2`: `cr50_d1s_n08_icou_p1`, `cr50_d1s_n08_icou_p2`.
- [x] Add remaining Coulomb option coverage for `icou=-5,-4,-3,-2,-1,0,1,2`: HFB-14 adds CPU baselines and documents GPU pass/block status for `-5,-3,-2,-1,1,2`; existing coverage covers `-4` and `0`.
- [x] Add odd-neutron specific-blocking input: `cr51_d1s_n08_blockn_specific`, CPU baseline `ehfb=-552.739449`, selected neutron block `4/1` with label `3-[3,2,1]`, guarded GPU fallback matches rows and final observables exactly.
- [ ] Add odd-neutron automatic-blocking input.
- [x] Add odd-proton specific-blocking input: `mn51_d1s_n08_blockp_specific`, CPU baseline `ehfb=-555.510803`, selected proton block `4/1` with label `3-[3,2,1]`, guarded GPU fallback matches rows and final observables exactly.
- [ ] Add odd-proton automatic-blocking input.
- [x] Add odd-odd specific-blocking input: `mn52_d1s_n08_blockpn_specific`, CPU baseline `ehfb=-566.439397`, selected neutron block `4/1` and selected proton block `4/1` with label `3-[3,2,1]`; guarded GPU-audit fallback matches `65/65` rows and final observables exactly.
- [x] Add finite-temperature Gogny input: `cr50_d1s_n08_temp_t15`, CPU baseline `ehfb=-538.912328`, entropy `(5.449036, 4.926335, 10.375371)`, guarded/current GPU fallback matches with final observable max diff `2.615e-12`.
- [x] Add weak-pairing or pairing-collapse input: `ca48_d1s_n08_temp_t05_weakpair`, CPU baseline `ehfb=-495.609384`, pairing gaps `(0.000000, 0.000000)`, pairing energy `-0.000000`, entropy `(0.433658, 0.131163, 0.564821)`, guarded GPU-audit fallback matches `34/34` rows and final observables exactly.
- [ ] Add WEL/restart scratch-plus-restart pair.
- [ ] Add neck/fission-fragment Gogny input.
- [ ] Add THO/projection/final-observable-heavy input if used in production.

### Correctness Evidence Completed

- [x] Cr50 small GPU default ends without solver errors.
- [x] Cr50 small GPU default matches CPU-Gogny energy at printed precision.
- [x] Dy152 constrained GPU default ends without solver errors.
- [x] Dy152 constrained GPU default matches CPU-Gogny final energy at printed precision.
- [x] Pb208 Coulomb-Gaussian GPU default ends without solver errors.
- [x] Pb208 Coulomb-Gaussian GPU default matches CPU-Gogny final energy at printed precision.
- [x] Cr50 GPU-Broyden default ends without solver errors and matches CPU-Gogny final energy at printed precision.
- [x] Pb208 Coulomb-Gaussian GPU-Broyden default ends without solver errors and matches CPU-Gogny final energy at printed precision.
- [x] Sn120 GPU default ends without solver errors after the allocation/readiness fix.
- [x] Sn120 GPU-audit reproduces GPU-default final energy exactly at printed precision.
- [x] Sn120 partial CPU-Gogny trajectory matches GPU-default for the first 65 rows at printed precision.
- [x] Sn120 completed CPU-Gogny final energy comparison with no timeout.
- [x] Sn120 CPU-vs-GPU row count and convergence row structure match: 94/94 rows, final row 92.
- [x] Component-energy comparison for the final Sn120 CPU, stable-GPU, and fast-combined-GPU runs: all displayed components agree within `2.052e-06`, and the two GPU paths match at printed precision.
- [x] Latest Zr100 stable and stream4+combined candidates both match the CPU-Gogny comparator with strict normalized-row status `0`: final printed-energy delta about `-1.0e-6`, `46/46` rows.
- [x] Density and pairing-density comparison policy for final CPU-vs-GPU runs: HFB-17 accepts printed density-sensitive final observables as the current proof boundary because no archived raw `rho/kappa` dump exists in branch outputs; the 2026-04-30 Cr50 D1S CPU/GPU check matched `67/67` rows, `delta_energy=0`, and final observable max diff `0.000e+00`. This closes the discovery issue without claiming raw-array proof or default promotion.
- [ ] Constraint-value trajectory comparison for all constrained cases.
- [~] Blocking candidate and overlap comparison for odd cases: HFB-12 validates the final selected neutron blocked level, HFB-13 validates the final selected proton blocked level, and HFB-41 validates one odd-odd specific-blocking final selection. HFB-41 CPU baseline command: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case mn52_d1s_n08_blockpn_specific --mode cpu-gogny --output-root audit_runs/hfb41_mn52_blockpn_cpu_20260501` (`status=0`, `ended_without_errors`, `24.5 s`, `65` rows, `ehfb=-566.439397`, H2D/D2H `0.000/0.000 MiB`). Serialized smoke: `python tools/gpu_serial_run.py --name hfb41-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb41_cr50_nocoul_smoke_20260501` (`status=0`, `ended_without_errors`, `31.7 s`). Serialized odd-odd GPU audit: `python tools/gpu_serial_run.py --name hfb41-mn52-blockpn-gpu-audit-ref -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case mn52_d1s_n08_blockpn_specific --mode gpu-audit --reference-root audit_runs/hfb41_mn52_blockpn_cpu_20260501/cpu-gogny --output-root audit_runs/hfb41_mn52_blockpn_gpu_ref_20260501` (`status=0`, `ended_without_errors`, `25.0 s`, `65/65` rows, row status `0`, `ehfb=-566.439397`, H2D/D2H `0.000/0.000 MiB`). Final observable command: `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb41_mn52_blockpn_cpu_20260501/cpu-gogny/mn52_d1s_n08_blockpn_specific/thoout.dat --run gpu=audit_runs/hfb41_mn52_blockpn_gpu_ref_20260501/gpu-audit/mn52_d1s_n08_blockpn_specific/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`. Final CPU/GPU candidate lines match: neutron `block=4 state=1 Eqp=2.34787702 Ovlp=0.68330489 3-[3,2,1]`; proton `block=4 state=1 Eqp=1.14378850 Ovlp=0.51708747 3-[3,2,1]`. This is a CPU-owned fallback baseline and final-selection comparator, not GPU-resident blocking promotion; automatic search and raw candidate score arrays remain pending.
- [~] Entropy, free energy, occupation, and particle-number comparison for finite-temperature cases: HFB-11 validates entropy, particle numbers, final energy, and final observables for one D1S temperature case; HFB-42 adds a D1S finite-temperature pairing-collapse baseline with zero neutron/proton pairing gaps, zero pairing energy, clean particle numbers, and clean current GPU-audit fallback comparison. HFB-89 archives raw `fn_T/fp_T` occupation comparisons and derives `E - T*S` for low, moderate, and high strict Gogny finite-temperature cases; the high-temperature default boundary is row-clean, and the default-off thermal `rk/ak` device-build slice is now row-clean after the pre-`ALambda` `f_T` snapshot repair, but it remains opt-in, slower than CPU, and not a full thermal-loop residency promotion.
- [ ] Restart-vs-scratch final energy and row trajectory comparison.

### Performance Evidence Completed

- [x] Record Cr50 GPU-default timing and GPU shape.
- [x] Record Dy152 GPU-default timing and GPU shape.
- [x] Record Pb208 GPU-default timing and GPU shape.
- [x] Record Sn120 CPU-Gogny full-control timing: 1243.5 s.
- [x] Record Sn120 GPU-default timing: 480.0 s.
- [x] Record Sn120 GPU-audit timing: 489.5 s.
- [x] Record Sn120 GPU-default speedup over CPU-Gogny: 2.591x.
- [x] Record Sn120 GPU-audit speedup over CPU-Gogny: 2.540x.
- [x] Record Sn120 device-built `rk/ak` GPU-default timing: 433.6 s.
- [x] Record Sn120 device-built `rk/ak` GPU-audit timing: 441.2 s.
- [x] Record Sn120 device-built `rk/ak` GPU-default speedup over CPU-Gogny: 2.868x.
- [x] Record Sn120 device-built `rk/ak` GPU-audit speedup over CPU-Gogny: 2.818x.
- [x] Record Sn120 GPU-audit transfer totals: H2D 2067.5 MiB, D2H 246.1 MiB.
- [x] Record Sn120 device-built `rk/ak` audit transfer totals: H2D 426.7 MiB, D2H 246.1 MiB.
- [x] Record Cr50 GPU-Broyden default timing: 17.5 s.
- [x] Record Cr50 GPU-Broyden audit timing and transfers: 15.0 s, H2D 0.171 MiB, D2H 14.046 MiB.
- [x] Record Pb208 GPU-Broyden default timing: 21.2 s.
- [x] Record Pb208 GPU-Broyden audit timing and transfers: 24.8 s, H2D 0.519 MiB, D2H 10.898 MiB.
- [x] Identify Sn120 top transfer blocker: `expect_fr.rk`, 820.4 MiB H2D over 93 copies.
- [x] Identify Sn120 top transfer blocker: `expect_fr.ak`, 820.4 MiB H2D over 93 copies.
- [x] Identify Sn120 top transfer blocker: `gamdel.brout_cpu_fallback_mix`, 202.2 MiB D2H over 92 copies.
- [x] Identify Sn120 top transfer blocker: `hfbdiag.RVqp/RUqp`, 403.8 MiB H2D total over 372 copies.
- [x] Beat the current best large audit baseline of 434 s on Sn120 default: 433.6 s.
- [x] Beat 400 s on Sn120 without losing correctness: stable resident path reached `399.9 s`, and experimental stream4+combined runs reached `350.1 s` and `356.0 s`.
- [x] Record independent CPU-authoritative Zr100 large-D1S timing after the `alast` metadata fix: CPU-Gogny `591.9 s`, stable large-GPU `258.3 s`, stream4+combined `195.3 s`; speedups `2.292x` and `3.031x` versus CPU, stream4+combined `1.323x` versus stable large-GPU, D2H `23.855 MiB -> 6.689 MiB` versus stable large-GPU.
- [x] Replace the broad Zr100 `hfbdiag.alast_last_bound_metadata` pullback with device-side last-bound selection: D2H `6.689 MiB -> 6.445 MiB`, strict row status remains `0`, but elapsed time regressed `195.3 s -> 202.8 s`, so this is a residency cleanup rather than a speedup.
- [x] Test the intermediate Zr100 `alast` compromise where GPU builds `enb` and the CPU sorts only that compact array: strict row status remains `0`, D2H improves `6.689 MiB -> 6.567 MiB`, and elapsed time improves `202.8 s -> 198.6 s` while staying only about `1.7%` slower than the fastest `195.3 s` stream4 run.
- [x] Test opt-in stream4 queue-all HFB submission: Zr100 current-binary stream4 improves `206.0 s -> 200.4 s` with CPU-authoritative rows, but Sn120 is neutral/slightly slower than the prior stream4 repeat (`356.0 s -> 357.7 s`), so the path remains opt-in.
- [x] Test opt-in greedy stream balancing for stream4 queue-all: Zr100 improves `200.4 s -> 186.5 s` and Sn120 improves `357.7 s -> 330.1 s`, both with unchanged transfer totals and strict CPU-authoritative row status `0`; keep opt-in pending broader production/default gates.
- [x] Test opt-in one-block device `alast` selector: Zr100 strict row status remains `0` and `hfbdiag.alast_last_bound_metadata` falls to scalar copies, but elapsed time regresses to `207.7 s`; keep it as a guarded residency probe only.
- [x] Reach first large-D1S target band of 330-370 s; achieved by the experimental stream4+combined path and strengthened by the queue-balanced Sn120 run at `330.1 s`.
- [x] Reach stretch large-D1S target band of 300-340 s; queue-balanced Sn120 reached `330.1 s` with CPU-authoritative row agreement, but this remains opt-in rather than default.
- [x] Record cross-nucleus D1S production default gate decision. HFB-83 records the non-promotion report in `metadata/hfb83_cross_nucleus_d1s_default_gate.json`: Cr50 D1S no-Coulomb is clean (`67/67`, final max diff `0`, `26.0 s` vs CPU `28.7 s`), Zr100 opt-in evidence remains strong (`186.5 s` accepted queue-balanced; current mirror-none `177.7 s`, `46/46` vs ro-only, H2D/D2H `2.323/4.850 MiB`), and HFB-45 Sn120 queue-balanced remains accepted opt-in speed evidence (`330.1 s`, `94/94` against its CPU reference). The default gate still fails: current HFB-86 Sn120 evidence is branch-stable versus ro-only but remains at the inherited `94/96` strict reference-row boundary; run_000014-style evidence is composition-only until a current-source rerun resolves the old extracted-reference row mismatch; Dy152 heavy/deformed coverage is CPU-owned constrained fallback (`40/40`, final max diff `0`, H2D/D2H `0.000/0.000 MiB`); Pb208 is branch-local Coulomb-Gaussian evidence, not a no-Coulomb default proof; and guarded mirror-none gives only tiny timing ratios while brout/brin bridges remain. No cross-nucleus D1S production default promotion is claimed.
- [x] Produce a per-phase speedup table after each residency bridge is removed.

### Per-Phase Bridge-Removal Speedup Table

This table is a publication-gate index over the accepted large-case evidence above. It records measured bridge-removal outcomes only;
it is not a default-promotion decision by itself.

| Phase / evidence track | Baseline | Bridge or bottleneck changed | Candidate wall time | Transfer change | Correctness gate | Promotion policy |
|---|---|---|---:|---|---|---|
| Initial Sn120 large GPU audit | CPU-Gogny control `1243.5 s` | Establish current GPU large-D1S baseline before residency removals | GPU audit `489.5 s` (`2.540x` vs CPU) | H2D `2067.5 MiB`, D2H `246.1 MiB` | Same final energy, 94 rows | Measurement baseline only. |
| Sn120 device-built `rk/ak` | GPU audit `489.5 s` | Remove steady `expect_fr.rk` and `expect_fr.ak` H2D uploads | Audit `441.2 s` (`1.109x` vs prior audit); default `433.6 s` | H2D `2067.5 -> 426.7 MiB`; D2H remains `246.1 MiB` | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | Accepted for the eligible default path already documented above; still requires variant gates. |
| Sn120 large device-HFB/device-QP plus GPU Broyden | Device-`rk/ak` audit `441.2 s` | Remove broad CPU HFB/Broyden ownership and full steady qp-column bridges | `454.5 s` (`0.971x` vs prior audit, slower) | H2D `426.7 -> 2.393 MiB`; D2H `246.1 -> 43.840 MiB` | `ended_without_errors`, `ehfb=-1385.166935`, 94 rows | Correct but slower; opt-in only, not promoted. |
| Sn120 cached/fused/batched large-HFB metadata | First resident device-HFB path `454.5 s` | Reuse diagonalization scratch, remove avoidable terminal sync, batch scalar `info` handling | `421.6 s -> 411.1 s -> 404.6 s -> 399.9 s` | H2D stays `2.393 MiB`; D2H stays `43.840 MiB` | All listed runs ended cleanly with `ehfb=-1385.166935`, 94 rows or `94/94` where reference rows were available | Stable resident evidence, but still opt-in while faster stream4/local-field variants remain under broader gates. |
| Sn120 combined large-`expect` plus large-field path | Stable resident `399.9 s` | Reduce iterative density/finite-range mirror pressure by restoring the safe `ro`-only combined path | `391.8 s`, then `383.7 s` | D2H `43.840 -> 8.364 MiB`; H2D stays `2.393 MiB` | `94/94` reference rows, final energy unchanged | Fast candidate only; needs repeat/variant gates before default promotion. |
| Sn120 stream4 large-HFB orchestration | Stable resident `399.9 s`; combined path `383.7 s` | Reduce large-HFB host submit/sync bottleneck with stream4 eigensolver orchestration | Stable stream4 `391.5 s`; stream4+combined `350.1 s`, repeat `356.0 s` | Stable stream4 D2H `43.840 MiB`; stream4+combined D2H `8.364 MiB`; H2D `2.393 MiB` | Official runs ended cleanly with `94/94` reference rows | Experimental opt-in acceleration; not default promoted. |
| Sn120 queue-all plus greedy stream balancing | Queue-all Sn120 `357.7 s` | Queue all stream4 HFB submissions and greedily balance streams by estimated block cost | `330.1 s` (`1.084x` vs queue-all) | Transfer totals unchanged from queue-all: H2D `2.393 MiB`, D2H `9.297 MiB` | `94/94` rows versus CPU-Gogny, final printed-energy delta about `-2.0e-6` | Accepted opt-in result for tested large even-even no-Coulomb D1S; not a default promotion. |
| Zr100 independent large-D1S stable path | CPU-Gogny control `591.9 s` | Reproduce stable large resident path on an independent nucleus | `258.3 s` (`2.292x` vs CPU) | H2D `2.323 MiB`, D2H `23.855 MiB` | Strict row status `0`, final printed-energy delta about `-1.0e-6` | CPU-authoritative independent support for large-D1S evidence. |
| Zr100 stream4+combined and `alast` cleanup probes | Stable Zr100 large-GPU `258.3 s`; fastest stream4+combined `195.3 s` | Combine stream4/large-field path, then test scalar and compact-array `alast` metadata removals | `195.3 s`; scalar `alast` `202.8 s`; compact `enb` host-sort `198.6 s` | D2H `23.855 -> 6.689 -> 6.445 -> 6.567 MiB`; H2D `2.323 MiB` | Strict row status `0`, final energy agreement about `1.0e-6` | `alast` scalar cleanup improves residency but loses time; compact `enb` is the better compromise, still opt-in. |
| Zr100 mirror-none and queue-balanced stream4 probes | Compact `enb` path `198.6 s`; queue-all `200.4 s` | Remove additional density mirror traffic, then reduce HFB stream imbalance | Mirror-none stream4 `204.6 s`; queue-balanced stream4 `186.5 s` | Mirror-none D2H `6.567 -> 4.850 MiB`; queue-balanced D2H returns to `6.567 MiB`; H2D `2.323 MiB` | Both maintain `46/46` rows versus CPU-Gogny and final printed-energy delta about `-1.0e-6` | Queue balancing is the current best opt-in Zr100 result; mirror-none is residency-clean but slower than the best path. |

### Phase 0: Truth Set

- [x] Create the runner.
- [x] Add core even-even D1S cases.
- [x] Add large Sn120 target.
- [x] Add independent branch-local large Zr100 target.
- [x] Add CPU/GPU compare support.
- [x] Store timing, memory, utilization shape, and transfer summaries.
- [x] Complete force-family promotion matrix for `D1`, `D1p`, `D1S`, `D1N`, and `READ`. HFB-84 records the non-D1S matrix in `metadata/hfb84_non_d1s_force_family_promotion_matrix.json`: D1/D1p/D1N guarded GPU-audit fallbacks are row/final-observable clean (`24/24`, `24/24`, `26/26`; final max diffs `2.615e-12`, `1.558e-11`, `9.550e-12`) but CPU-owned and unpromoted; the unguarded D1 finite-range GPU path remains rejected as physics-wrong (`energy_diff=-78.012866` despite `24/24` row shape); READ default remains CPU-owned and row-clean (`58/58`, H2D/D2H `0.000/0.000 MiB`), while the default-off device-loop trace remains strict-row drifting and slower (`56/58`, `14.0 s` vs CPU trace `4.5 s`, H2D/D2H `0.496/15.161 MiB`). Future finite-range parameter sets must enter as branch-local CPU baselines plus force-specific GPU candidates.
- [ ] Complete physics-variant matrix for Coulomb, constraints, blocking, finite temperature, restart, fission, weak pairing, and final-observable paths.
- [x] Add automated "case missing required baseline" reporting.
- [x] Add executable hash and git commit hash to each summary row.
- [x] Make fatal CUDA/cuSOLVER markers, non-finite output markers, and missing final energies validation-fatal before promotion evidence can be accepted.

2026-04-28 update: `tools/gogny_truth_set.py coverage` now reports required truth-set slots with `ready`,
`missing_case`, or `missing_reference` status. The default scope is intentionally strict Gogny coverage:
only `D1`, `D1p`, `D1S`, `D1N`, or `READ` functionals satisfy Gogny force and variant targets. This prevents
the broad HFBTHO/Skyrme odd, finite-temperature, THO/projection, weak-pairing, and fission-like examples from
being counted as Gogny publication evidence. Current strict broad-manifest result after HFB-42 is 4 missing Gogny slots out
of 25 targets; the ready slots include D1, D1p, D1S, D1N, branch-local `icou=-5`, branch-local `icou=-4`,
`icou=0`, small even-even, large even-even, positive Coulomb-substitution branches, constrained/deformed,
odd-neutron blocking, odd-proton blocking, odd-odd blocking, finite-temperature, weak-pairing, and completed final-observable
reference coverage. The negative Gaussian branches `icou=-3,-2,-1` are covered as CPU-owned fallback physics
evidence only; they are not GPU-residency promotion evidence.

2026-04-30 HFB-19 verification: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --output audit_runs/hfb19_coverage_20260430/coverage.tsv` exits `0` in `0.83 s` and writes a TSV report. The companion `--fail-on-missing` check exits `1` in `0.75 s` with the same useful report and, at that time, `Coverage gaps: 6/25` for `READ`, `neck-fission`, `odd-odd`, `restart`, `weak-pairing`, and `tho-projection`. HFB-41 closes the `odd-odd` strict-coverage slot; the current missing slots are `READ`, `neck-fission`, `restart`, `weak-pairing`, and `tho-projection`.

2026-05-01 HFB-42 verification: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'weak-pairing|finite-temperature|Coverage gaps|physics-variant'` reports `physics-variant weak-pairing` as `ready` through `ca48_d1s_n08_temp_t05_weakpair` and `Coverage gaps: 4/25`. The current missing slots are `READ`, `neck-fission`, `restart`, and `tho-projection`.

2026-05-02 HFB-81 validation hygiene: tracked machine-readable evidence is in `metadata/hfb81_validation_hygiene.json`. `tools/gogny_truth_set.py` now scans `hfbtho.out`, `thoout.dat`, `run.log`, and `stderr.log` before accepting `solver_status=ended_without_errors`; CUDA/cuSOLVER fatal markers (`CUDA Error`, illegal memory access, `cuSolver error`, nonzero cuSOLVER info, `CUSOLVER_STATUS_*`, `CUBLAS_STATUS_*`), non-finite output markers (`NaN`, `Inf`), and ended runs without a finite `tEnergy: ehfb` are reported as `fatal_marker_seen`, `nan_marker_seen`, or `missing_final_energy`. The run/campaign commands already treat any non-clean `solver_status` as a nonzero suite result, and promotion-gate logic already requires clean solver status plus finite energy/final-observable/component gates, so contaminated outputs cannot be accepted as promotion or golden evidence. Failure-path validation `python tools/test_gogny_validation_hygiene.py` passes 6 tests covering clean output, CUDA stderr failure, cuSolver run-log failure, NaN energy, missing final energy, and a fake executable that exits `0` while emitting CUDA stderr contamination; the fake run is summarized as `status=0` but `solver_status=fatal_marker_seen`, which is validation-fatal. `python -m py_compile tools/gogny_truth_set.py tools/test_gogny_validation_hygiene.py` also passes. This is validation hygiene only and promotes no GPU path.

### Phase 1: Instrumentation

- [x] Sample GPU utilization and memory during one-by-one runs.
- [x] Classify GPU activity shape as bursty, sustained, tiny bursts, or similar.
- [x] Audit transfer labels for density, hfbdiag, finite-range expect, and gamdel paths.
- [x] Summarize top transfer sites per case.
- [~] Add `[GOGNY_TIMING]` sections; current trace covers per-iteration `hfbdiag`, `expect`, `field`, and `gamdel`, and the 2026-04-25 stream4 update now adds CUDA batch-wave timing with per-wave host submit/sync-copy timing plus summed and overlapped device-stage timings. Detailed `broyden` and `final_observables` timing remain pending.
- [~] Add `[GOGNY_GPU_MEM]` allocation-size and owner labels; current trace covers persistent density/field/mesh state, QP metadata buffers, finite-range field matrices, and the finite-range `Zrho` work buffer. Remaining coverage is CUDA-side hfbdiag/cache scratch allocations and transient reduction buffers.
- [~] Add `[GOGNY_RESIDENCY]` owner flags; current trace covers `brin`, `rk/ak`, densities, fields, gamdel pack fallback, `brout` D2H bridge, `brin` H2D bridge, and Broyden owner.
- [x] Add `[GOGNY_VARIANT]` line with force, `icou`, temperature, constraints, blocking, WEL/restart, THO/projection flags.
- [x] Separate burstiness causes into CPU ownership gaps, small-kernel launch cadence, memory-copy waits, and synchronization waits; HFB-37 adds opt-in `[GPU_LAUNCH_GAP]` trace lines through `HFBTHO_GPU_LAUNCH_GAP_TRACE=1`, leaving default runs unperturbed while reporting iteration-level CPU orchestration and HFB batch `enqueue_ops`, host-submit, sync/copy, device-path, other, wall, and host-gap timing.
- [x] Add optional kernel-launch gap timing. HFB-37 validation used `make -C code/src clean && make -C code/src all USE_GPU=1` (success with existing CUDA unused-variable warnings), then `HFBTHO_GPU_LAUNCH_GAP_TRACE=1 python tools/gpu_serial_run.py --name hfb37-cr50-launch-gap-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb37_cr50_launch_gap_smoke_20260430` (`status=0`, `ended_without_errors`, `16.1 s`, sustained GPU, H2D/D2H `0.174/17.546 MiB`, `64` `[GPU_LAUNCH_GAP]` lines) and the representative large stream4 command `HFBTHO_GPU_LAUNCH_GAP_TRACE=1 python tools/gpu_serial_run.py --name hfb37-zr100-launch-gap -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json campaign --case zr100_n20_gogny_nocoul --profile stream4-fast-large-candidate --output-root audit_runs/hfb37_zr100_launch_gap_20260430` (`status=0`, `ended_without_errors`, `191.0 s`, sustained GPU, max memory `4582 MiB`, H2D/D2H `2.323/6.567 MiB`, `6249` `[GPU_LAUNCH_GAP]` lines). The runner's relative CPU reference was absent in this workspace, so manual CPU-authoritative checks against `/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/gogny_truth_set_zr100_cpu_20260425/cpu-gogny/zr100_n20_gogny_nocoul/thoout.dat` found normalized rows `46/46` matching exactly and final-observable `overall_max_abs_diff_vs_cpu=1.000e-06`. This is debug/instrumentation evidence only and does not promote GPU defaults.

2026-04-28 update: residency-trace runs now emit `[GOGNY_VARIANT]` from the normalized solver setup for
finite-range/Coulomb-Gaussian paths. The line records force, shell count, neutron/proton numbers, `icou`,
raw `restart_file`, temperature, finite-range/Coulomb-Gaussian ownership, constraints, neutron/proton blocking,
THO/projection, collective inertia, fission fragments, neck, and pairing-regularization flags. A Cr50 D1S
`gpu-audit` smoke run completed cleanly in 16.7 s and showed the new line without changing the final energy
(`ehfb=-542.724908`).

2026-04-28 update: `[GOGNY_GPU_MEM]` now reports owner-labeled allocation sizes for the first production
Fortran-side residency owners. A Cr50 D1S `gpu-audit` smoke run emitted `finite_range_fields` (1.054 MiB),
`persistent_density_field_mesh` (0.610 MiB), and `persistent_qp_metadata` (0.086 MiB) owners and completed
cleanly in 18.3 s with `ehfb=-542.724908`. This is a partial instrumentation milestone, not a full memory
budget table yet, because CUDA hfbdiag stream caches and transient reduction workspaces still need labels.

2026-04-29 memory-budget update: current audited Gogny runs fit comfortably inside an RTX 3060-class
12 GiB card when run serially. The largest archived peak in the current Gogny residency campaign is the
Zr100 balanced queue-all stream4 run at `4858 MiB`; the corresponding Sn120 balanced run peaked at `4850 MiB`,
and the older Sn120 device-scalar-metadata audit peaked at `4822 MiB`. Current cached, stream4,
queue-all, balance, and mirror-policy probes peak between about `3554 MiB` and `4858 MiB`. This closes the current
memory-budget documentation item for the measured paths, but not the unresolved variant-coverage items:
odd blocking, finite temperature, WEL/restart/READ, neck/fission, and larger-than-`n00=20` production inputs
still need their own first-smoke memory rows before any default-promotion claim.

| Gogny path or policy class | Representative measured peak | 12 GiB RTX 3060 policy | Larger-card policy | Notes |
|---|---:|---|---|---|
| Small even-even D1S smoke (`Cr50`, `n00=8`) | `2185-2663 MiB` | Safe for routine serial smoke and instrumentation checks. | Same; use for first-pass validation before long cases. | Latest memory-owner smoke peaked at `2212 MiB`; stream4 runtime-guard smoke peaked at `2663 MiB`. |
| Constrained/deformed fallback (`Dy152`, `n00=14`) | `2341-2544 MiB` | Safe, but this is CPU/fallback evidence for constraints, not device-resident constraint support. | Same; larger cards do not remove the need for constraint trajectory validation. | Combined-env Dy152 runs showed `H2D=0`, `D2H=0`, confirming clean fallback rather than a resident constrained path. |
| Heavy Coulomb-Gaussian D1S (`Pb208`, `n00=12`, `icou=-4`) | `3155-3403 MiB` | Safe serial run; keep Coulomb options gated by correctness/component evidence. | Same; can be used as the Coulomb-Gaussian canary before broader Coulomb matrix work. | Current transfer signature remains `H2D=0.519 MiB`, `D2H=10.898 MiB`. |
| Legacy large run_000014-style D1S path | about `2658-4536 MiB` | Safe serial large run; no parallel long GPU jobs. | Same until larger basis inputs are measured. | This is the older large finite-range GPU baseline range used before the Sn120/Zr100 branch-local matrix. |
| Sn120 stable large resident path (`n00=20`) | `3752-4822 MiB` | Safe serial run; prefer cached/max-workspace variants over older scalar-metadata probes for normal evidence runs. | Same, with headroom for selected debug shadows if run one at a time. | Worst archived peak is `4822 MiB`; cached scratch, fused metadata, batched metadata, and max-workspace reuse peak at `3752`, `3938`, `3888`, and `3907 MiB`. |
| Sn120 stream4/queue-all/mirror probes | `3554-4850 MiB` | Safe serial opt-in probes with `HFBTHO_HFBDIAG_BATCH_STREAMS=4`; do not increase stream count without a new memory row. | Larger cards may test higher stream counts only as explicit opt-in experiments with `suite_summary.tsv` memory evidence. | Queue-all Sn120 peaked at `3554 MiB`; balanced queue-all peaked at `4850 MiB`; stream4 `mirror_none` peaked at `3875 MiB`; non-stream4 `mirror_none` repeat peaked at `3913 MiB`. |
| Zr100 independent large D1S stream4/mirror probes | `3599-4858 MiB` | Safe serial independent-nucleus gate; use it to guard Sn120-only conclusions. | Same; larger cards should still keep Zr100 as the independent large-case comparator. | Queue-off, queue-all, scalar `alast`, fast `mirror_none`, stream4 `mirror_none`, and balanced queue-all peaked at `3599`, `3851`, `3728`, `3825`, `3929`, and `4858 MiB`. |
| Unsupported or not-yet-baselined variants | No accepted memory budget yet | Run only a small smoke first, then one full case through `tools/gpu_serial_run.py`; do not promote or batch. | Same policy; extra memory does not substitute for physics gates. | Includes odd-A/odd-odd blocking, finite temperature, WEL/restart/READ, weak pairing, neck/fission, THO/projection-heavy workflows, and larger basis inputs. |

Safe-run settings derived from this budget:

- Always run material GPU validations one at a time through `tools/gpu_serial_run.py`; the measured 12 GiB headroom assumes no parallel long HFBTHO GPU job.
- Start each new path with `cr50_d1s_n08_nocoul` or the smallest representative variant, then run the large case only after the smoke records `gpu_max_mem_mib`, transfer totals, solver status, and row/observable comparison.
- Keep `HFBTHO_HFBDIAG_BATCH_STREAMS=4` as the current measured stream4 setting; higher stream counts need a fresh smoke and a large-case memory row before they are considered safe.
- Treat `mirror_none`, queue-all, scalar `alast`, selected-column shadows, and any future launch-gap or memory-owner tracing as opt-in unless the roadmap has correctness, wall-time, residency, and memory evidence for that exact path.
- For 16 GiB and 24 GiB cards, the same one-by-one policy remains the publication baseline; larger memory mainly allows safer debug shadows or larger future basis probes, not relaxed correctness gates.

### Phase 2: Large HFB Device Residency

- [x] Demonstrate that naive/guarded large-HFB device-QP mode can be correct but slower.
- [x] Keep large-HFB device modes opt-in until performance improves.
- [x] Build HFB blocks directly from device `brin` in the large opt-in path.
- [x] Keep qp vectors device-owned after large opt-in diagonalization.
- [~] Keep eigenvalues/scalar metadata on device after diagonalization; steady scalar metadata is device-owned, the default zero-temperature `alast` fallback copies only the compact `enb` array for host sorting, and the opt-in scalar-copy selector is physics-clean but slower.
- [~] Compute active qp ranges and `Kqp/Kpwi` on GPU; scalar particle-number/ALambda metadata is on GPU, but host `ka/kd` and structure metadata remain for CPU-visible bookkeeping.
- [x] Return only scalar status and minimal convergence metadata to CPU in the steady large opt-in path.
- [x] Remove full qp-column D2H from steady iterations in the large opt-in path.
- [~] Reduce stream4 HFB host synchronization overhead; queue-all removes per-wave host sync/copy, and the new opt-in greedy stream balancer gives Zr100 (`200.4 s -> 186.5 s`) and Sn120 (`357.7 s -> 330.1 s`) wins with CPU-authoritative rows. Keep opt-in until broader force/variant and default-promotion gates pass.
- [x] Add selected-column debug shadow mode for large HFB. HFB-33 adds `HFBTHO_QPVEC_COLUMN_SHADOW=1` with target selectors and keeps it debug-only; the Zr100 selected-column check matches CPU DSYEVD to roundoff.
- [~] Validate against Sn120, run_000014-like, and independent large trajectories; Sn120 and Zr100 now have CPU-authoritative comparators, while run_000014-style evidence remains branch-local because the extracted legacy reference has a known 96-row mismatch.
- [~] Promote only if faster than the 434 s large audit baseline and reproducible; stream4+combined is faster and repeatable on Sn120/run_000014-style inputs, but still remains experimental until runtime guards, broader coverage, and support policy are tightened.

### Phase 3: Device-Owned QP, `rk`, and `ak`

- [x] Persistent device QP buffers exist and are synchronized for current GPU density use.
- [x] Allocation readiness checks prevent null QP buffers from being consumed.
- [x] Build `rk` on device from active qp columns for the even-even zero-temperature unconstrained path.
- [x] Build `ak` on device from active qp columns for the even-even zero-temperature unconstrained path.
- [x] Keep `rk/ak` authoritative on GPU across finite-range `expect()` for Sn120 default/audit.
- [x] Remove steady-iteration `expect_fr.rk` H2D upload for Sn120; only one final-boundary copy remains.
- [x] Remove steady-iteration `expect_fr.ak` H2D upload for Sn120; only one final-boundary copy remains.
- [~] Keep CPU `rk/ak` only for shadow/debug/final-output boundaries; the steady Sn120 default path is clean, and the large device-HFB opt-in builds device `rk/ak` without host takeover, but final canonical/observable cleanup remains.
- [x] Validate one-block, one-isospin, and whole-run `rk/ak` against CPU. HFB-34 used a clean GPU rebuild (`make -C code/src clean && make -C code/src all USE_GPU=1`) because the pre-existing generated binary did not contain the RKAK shadow labels. Serialized Cr50 D1S validation with `HFBTHO_METADATA_RKAK_SHADOW=1`, target `iter=1,it=1,ib=1`, `HFBTHO_RKAK_GOLDEN_MODE=capture+compare`, and `HFBTHO_RKAK_SHADOW_ALL=1` completed in `34.2 s` with `status=0`, `ended_without_errors`, `ehfb=-542.724909`, GPU shape `sustained`, H2D/D2H `0.174/55.224 MiB`, and no failed RKAK compare. The one-block/one-isospin target had `max|drk|=0.00000E+00`, `max|dak|=6.93889E-18`; the golden GPU-shadow comparison had `rms_rk=0.00000E+00`, `rms_ak=7.78708E-19`; the 128 whole-run `RKAK_SHADOW_ALL` samples had worst `max|drk|=0.00000E+00`, `max|dak|=3.33067E-16` at `iter=26,it=2,worst_ib=4`. A current-build CPU comparison finished in `14.9 s`; final observables stayed clean to `overall_max_abs_diff_vs_cpu=1.000e-06`, but debug shadow row counts differed (`65/52`) and transfer volume grew, so this is validation/debug evidence only and does not promote defaults.
- [x] Verify finite-range direct, exchange, pairing, and total energies after `rk/ak` residency; final Sn120 CPU, stable-GPU, and fast-combined-GPU outputs agree within `2e-6`, with the two GPU paths matching at printed precision.

### Phase 4: GPU Broyden

- [x] GPU `brout` packing is available for large finite-range Gogny paths.
- [x] CPU-Broyden pullback is identified as a remaining transfer blocker.
- [x] Keep `brout` device-owned after gamdel/field packing for small/device-HFB Gogny cases.
- [~] Move Broyden residual, history, norms, and mixed `brin` update to GPU; complete for small/device-HFB Gogny and the large device-HFB opt-in path, pending for large CPU-HFB default.
- [~] Remove steady-iteration `gamdel.brout_cpu_fallback_mix` D2H; complete for the large device-HFB opt-in path, still present in the faster large default because HFB remains CPU-owned there.
- [x] Keep scalar convergence diagnostics visible on CPU for the GPU-Broyden path.
- [x] Validate row trajectory and convergence step-count policy against CPU/default GPU runs. HFB-35 confirms the current policy: Pb208 Coulomb-Gaussian keeps matching row count (`39/39`), while Cr50 row counts still vary under the debug-shadow GPU-Broyden path (`74/59`) despite clean residual and component evidence. Treat Cr50 row-count drift as trajectory sensitivity unless a future run shows residual/component mismatch or a different final minimum.
- [x] Verify GPU-Broyden does not introduce stagnation or different minima for the Cr50/Pb208 canaries. HFB-35 used a clean GPU rebuild (`make -C code/src clean && make -C code/src all USE_GPU=1`) because the generated binary lacked `GOGNY_BROYDEN_SHADOW` labels, then ran serialized `HFBTHO_GOGNY_BROYDEN_SHADOW=1` checks at `iter=2`. Cr50 finished in `19.0 s` with `ehfb=-542.724908`, H2D/D2H `0.176/19.963 MiB`, Broyden shadow `max|d|=7.105427E-15`, and matching `cpu_si=gpu_si=9.277473E+00`; final observable max diff versus current-build CPU was `1.000e-06`, with finite-range direct differing by `1.000e-06` and finite-range total/pairing/exchange matching at printed precision. Pb208 finished in `22.2 s` with `ehfb=-1648.700670`, H2D/D2H `0.519/11.297 MiB`, Broyden shadow `max|d|=2.842171E-14`, matching `cpu_si=gpu_si=1.128605E+01`, `39/39` rows versus current-build CPU, and final observable max diff `1.137e-12`. These are validation/debug results only and do not promote new defaults.

### Phase 5: Gogny Trace and Field Fusion

- [x] GPU finite-range field kernels are active for eligible even-even Gogny cases.
- [x] GPU z-block bounds were fixed and validated on Cr50.
- [x] Test large finite-range GPU `expect()` coordinate reductions against the CPU coordinate loop; shadow deltas are at roundoff for the Sn120 3-iteration canary.
- [x] Move iterative multipole-moment (`qmoment`) reductions onto the GPU for GPU `expect()` takeover paths; Sn120 final observables match the prior stable combined run with overall max absolute diff `4.184e-11`.
- [x] Identify why density mirrors cannot yet be reduced to `ro` for large Gogny: host local `field()` still consumes the full density family after `expect()`.
- [~] Add an opt-in large finite-range local-field GPU path for the no-Coulomb, unconstrained, zero-temperature D1S canary; short canaries pass, but repeated full audits fail, so the path is gated as unstable.
- [~] After large local field residency, retry reduced density mirrors and require repeated full Sn120 audits to complete, not only the 3-iteration canary; 2026-04-27 `mirror_none` validation failed late at iteration 91, while the 2026-04-28 guarded campaign and 2026-05-02 HFB-86 queue-balanced retest now have repeated Sn120 and independent Zr100 completions. Keep `mirror_none` opt-in because D2H improved and current timings are only tiny wins over `ro`-only controls, while Sn120 still carries the inherited strict reference-row boundary (`94/96`) and the remaining dominant D2H sites are brout/brin fallback bridges rather than `densit.ro`.
- [x] Add targeted late-iteration diagnostics for the unsafe `mirror_none` path: `HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1` keeps the default safe while reproducing the transfer-collapsed path, `HFBTHO_GOGNY_GPU_SYNC_DEBUG_ITER=<iter>` localizes finite-range GPU phase failures only at the selected iteration, and `HFBTHO_GOGNY_GPU_SHADOW_ITER=<iter>` compares CPU/GPU finite-range fields and packed `brout` at one iteration without shadowing the whole trajectory.
- [x] Port or specialize the large finite-range local field stage so it consumes device density families directly without destabilizing the full run. HFB-36 closes this as an opt-in large-even-even path, not a default promotion: the existing `HFBTHO_GOGNY_LARGE_GPU_FIELD=1` branch consumes persistent device density families in `field()`, and 2026-04-30 validation used a clean GPU rebuild (`make -C code/src clean && make -C code/src all USE_GPU=1`), a serialized Cr50 smoke (`python tools/gpu_serial_run.py --name hfb36-cr50-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb36_cr50_smoke_20260430`, `status=0`, `ended_without_errors`, `18.9 s`, H2D/D2H `0.175/18.621 MiB`), and a serialized independent Zr100 fast-large full run (`python tools/gpu_serial_run.py --name hfb36-zr100-fast-large -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json campaign --case zr100_n20_gogny_nocoul --profile fast-large-candidate --output-root audit_runs/hfb36_zr100_fast_large_20260430`, `status=0`, `ended_without_errors`, `230.2 s`, sustained GPU, max memory `4424 MiB`, H2D/D2H `2.323/6.567 MiB`, `ehfb=-1096.280225`). The runner could not resolve the relative CPU reference in this workspace, so a manual CPU-authoritative comparison against `/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/gogny_truth_set_zr100_cpu_20260425/cpu-gogny/zr100_n20_gogny_nocoul/thoout.dat` found normalized rows `46/46` matching exactly and final-observable `overall_max_abs_diff_vs_cpu=1.000e-06`; this reduces the stable Zr100 density mirror from the documented `23.855 MiB` class to `6.567 MiB` without a wall-time loss. The existing Sn120 full-run evidence for the same combined large-`expect` plus large-field path remains the 2026-04-23 `391.8 s` and `383.7 s` reproducible runs with D2H `8.364 MiB` and `94/94` rows. Keep the path opt-in until broader promotion gates pass.
- [ ] Revisit final/no-mixing `brout` readbacks only with a dedicated full-run shadow; a simple duplicate-readback latch is not safe.
- [ ] Fuse or reuse reductions for finite-range direct/exchange/pairing trace products.
- [ ] Reduce launch gaps between finite-range field phases.
- [ ] Keep finite-range fields device-owned until packed output consumes them.
- [~] Validate energy components, not only final `ehfb`; completed for the Sn120 CPU, stable-GPU, and fast-combined-GPU comparison, broader case coverage remains pending.
- [ ] Profile whether fusion improves wall time after `rk/ak` and Broyden bridges are removed.

### Phase 6: Coulomb Options

- [x] Pb208 Coulomb-Gaussian GPU-default case passes and matches CPU-Gogny final energy.
- [x] Pb208 audit identifies `gamdel.brin_cpu_mix` and density mirrors as transfer sites.
- [x] Build explicit truth-set coverage for every required `icou` branch: HFB-14 adds Cr50 N08 baselines for `icou=-5,-3,-2,-1,1,2`; prior cases cover `icou=-4,0`.
- [x] Keep Coulomb Gaussian fields device-owned through traces and packing only for branches that pass strict gates; otherwise fall back explicitly. Pb208 `icou=-4` remains clean, and HFB-50 repairs the Cr50 negative-`icou` final Coulomb-component failure by porting the host direct/exchange/pairing branches into `code/src/hfbtho_gpu_kernels.cu::k_phase2_gamma`. Serialized validation used no-Coulomb smokes followed by Cr50 `icou=-5,-3,-2,-1` audits. `icou=-5` is row-clean on the repaired device branch (`29/29`, H2D/D2H `0.165/7.877 MiB`, final observable max diff `7.049e-12`). `icou=-3,-2,-1` are now conservative CPU-owned fallback branches for HFB, density, `rk/ak`, fields, and Broyden unless shadow-debugged; their final Coulomb components match CPU at printed precision, and current-source row checks are clean for the refreshed comparators (`icou=-3`: `32/32`, H2D/D2H `2.567/0.000 MiB`; `icou=-2`: fresh CPU `44` rows vs fallback `44`, H2D/D2H `3.544/0.000 MiB`; `icou=-1`: fresh CPU `36` rows vs fallback `36`, H2D/D2H `2.893/0.000 MiB`; refreshed-catalog rerun `audit_runs/hfb50_refreshed_catalog_icou_m2_m1_20260501` reports row status `0` for both). This closes the HFB-39 physics failure as either repaired `icou=-5` residency or explicit fallback, not as broad negative-Coulomb default promotion.
- [x] HFB-48 localization closure: the HFB-14 Cr50 negative-Gaussian mismatch was localized to omitted negative-`icou` Coulomb direct/exchange/pairing branch semantics in `code/src/hfbtho_gpu_kernels.cu::k_phase2_gamma`, not a generic finite-range, positive-substitution, or print-only accounting failure. Rechecked HFB-14 artifacts show `icou=-5` GPU zeroed Coulomb total/direct/exchange/pairing against CPU values `101.133103/109.728735/-9.259014/0.663382`, and `icou=-1` zeroed CPU direct Coulomb `109.506332`; HFB-50 commit `71ee468` repairs the component construction. HFB-48 records this in `metadata/hfb48_coulomb_gaussian_localization.json`: `icou=-5` is row/component/final-observable clean as a branch-local repaired device path, while `icou=-3/-2/-1` are correctness-clean CPU-owned fallback boundaries with H2D synchronization traffic. No broad Coulomb-Gaussian default, speedup, or residency promotion is claimed.
- [~] Remove unnecessary density mirrors for Coulomb branches; HFB-39 identifies the current audited Coulomb mirror signature rather than removing it. Clean branches still show `densit.ro` as the top D2H site: Pb208 `icou=-4` D2H `11.295 MiB`, Cr50 `icou=1` D2H `13.785 MiB`, and Cr50 `icou=2` D2H `7.075 MiB`.
- [x] Validate Coulomb direct, exchange, pairing, and total components. HFB-39 extends `tools/compare_thoout_observables.py` to extract `coulomb_total`, `coulomb_direct`, `coulomb_exchange`, and `coulomb_pairing`, then compares the existing CPU/GPU artifacts for `icou=-5,-4,-3,-2,-1,1,2`. Accepted clean branches from HFB-39: Pb208 `icou=-4` component max diff `0`, final observable max diff `1.137e-12`, H2D/D2H `0.516/11.295 MiB`; Cr50 `icou=1` component max diff `0`, final observable max diff `1.718e-08`, H2D/D2H `0.170/13.785 MiB`; Cr50 `icou=2` component max diff `0`, final observable max diff `1.635e-10`, H2D/D2H `0.162/7.075 MiB`. HFB-50 then repairs the Cr50 negative-`icou` component failure: `icou=-5,-3,-2,-1` now have selected Coulomb-component diffs `0` versus CPU at printed precision, with current-source final observable max deltas `7.049e-12`, `1.000e-06`, `0.000e+00`, and `0.000e+00`, respectively. These are correctness and fallback-boundary results, not default-promotion evidence.
- [x] Promotion policy recorded: only Coulomb branches that pass physics, residency, and performance gates may be promoted. HFB-50 promotes no broad negative-Coulomb defaults; `icou=-3,-2,-1` remain CPU-owned fallback boundaries until a future issue re-enables GPU residency behind a new row/component/timing gate.
- [x] Close Coulomb branch-by-branch promotion matrix. HFB-85 records the machine-readable matrix in `metadata/hfb85_coulomb_branch_promotion_matrix.json` for all `icou=-5,-4,-3,-2,-1,0,1,2` branches. The only promoted default scope remains `icou=0` eligible D1S no-Coulomb core. Branch-local clean GPU candidates are `icou=-5` Cr50 repaired Gaussian (`29/29`, final max diff `7.049e-12`, H2D/D2H `0.165/7.877 MiB`), Pb208 `icou=-4` Gaussian (`39/39`, final max diff `1.137e-12`, Coulomb direct/exchange/total deltas `0`, H2D/D2H `0.519/11.297 MiB`), and `icou=2` substitution (`26/26`, final max diff `1.635e-10`, H2D/D2H `0.164/7.071 MiB`). `icou=1` remains final/component clean but row-caveated and slower. `icou=-3,-2,-1` are correctness-clean CPU-owned fallback boundaries with H2D brout/brin synchronization traffic. None of these branch-local or fallback results broadens Coulomb-Gaussian defaults, speedup claims, or completed Coulomb residency.

### Phase 7: Constraints, Neck, and Fission

- [x] Dy152 constrained D1S GPU-audit/default-requested case passes and matches CPU-Gogny final energy through the guarded CPU-owned fallback boundary.
- [x] Dy152 audit showed tiny bursts and no major transfer labels, confirming constrained paths currently bypass promoted GPU Gogny residency rather than proving device-owned constraint support.
- [x] Identify exactly which constrained paths are GPU-active versus CPU-fallback for the current Dy152 constrained case. HFB-40 inspected the `numberCons > 0` gates in `hfbtho_solver.f90` and the prior Dy152 combined-env audit, confirming the constrained branch is a CPU-owned fallback: HFB/HFB-pack/Broyden device paths require `numberCons == 0`, the audit logs report `field_path=host`, `brin=host`, `rkak=host`, `density=host`, `fields=host`, `broyden=cpu`, and transfer accounting is H2D/D2H `0.000/0.000 MiB`. HFB-88 refreshes this boundary in the current workspace: `dy152_d1s_n14_q20_data` CPU-Gogny and GPU-audit fallback both end cleanly, compare at `40/40` rows with an empty row-table diff, have `overall_max_abs_diff_vs_cpu=0.000e+00` for final observables/components, and record `67.7 s` vs `68.1 s` with GPU-audit H2D/D2H `0.000/0.000 MiB`. This is correctness/fallback evidence only, not constraint GPU-residency progress.
- [ ] Move multipole constraints and Lagrange updates into device reductions where they are in the hot loop.
- [~] Add neck and fission-fragment truth-set cases. HFB-40 confirms the broad manifest has `pu240_n20_lacm`, but it is `functional='SKM*'`, so `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'deformed-constrained|neck-fission|dy152|pu240|Coverage gaps|physics-variant'` still reports `physics-variant neck-fission` as `missing_case`. HFB-88 repeats the coverage check after READ closure and still reports `neck-fission` as `missing_case` with `Coverage gaps: 2/25`. Construction plan: add a branch-local D1S neck/fission candidate by cloning the Pu240 LACM feature set onto a Gogny functional, run CPU-Gogny first to establish convergence and final fragment observables, then run one serialized GPU audit only after the CPU baseline exists; if the Pu240 N20 D1S case is too expensive or unstable, reduce basis/iteration scope while preserving `fission_fragments=T` or `set_neck_constrain=T`.
- [~] Validate constraint trajectories, final multipoles, and fragment observables. HFB-40 compares the existing Dy152 D1S Q20 CPU control against the combined-env GPU audit from `/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs`: `python tools/compare_thoout_observables.py --run cpu=/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/gogny_truth_set_phase7_cpu_controls_20260419/cpu-gogny/dy152_d1s_n14_q20/thoout.dat --run gpu=/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/audit_runs/gogny_truth_set_phase7_combined_expect_field_dy152_20260423/gpu-large-device-expect-audit/dy152_d1s_n14_q20/thoout.dat` reports `lambda_ala`, `lambda_alast`, final quadrupole, and total energy max diffs `0.000e+00`; direct row-file comparison reports `rows_ref=40 rows_gpu=40 exact_line_diffs=0`. HFB-88 adds current-source evidence under `audit_runs/hfb88_dy152_constrained_cpu_20260502` and `audit_runs/hfb88_dy152_constrained_fallback_20260502`: suite compare reports `ended_without_errors` vs `ended_without_errors`, `67.7 s` vs `68.1 s`, reported speedup `0.994`, `delta_energy=0`, rows `40/40`, candidate GPU shape `bursty`, active10 `68.2`, max memory `3077 MiB`, and H2D/D2H `0.000/0.000 MiB`; final-observable/component comparison reports `overall_max_abs_diff_vs_cpu=0.000e+00` including `lambda_ala`, `lambda_alast`, quadrupole, finite-range components, pairing energy, and total energy; the row-table diff is empty. This remains constrained fallback trajectory evidence, not GPU-resident constraint support. Fragment/neck observables remain blocked until the Gogny neck/fission input above exists.
- [ ] Ensure constrained/fission paths do not silently disable GPU residency without a summary flag.

### Phase 8: Odd-A and Odd-Odd Blocking

- [x] Add specific odd-neutron Gogny baseline: `cr51_d1s_n08_blockn_specific`.
- [ ] Add automatic odd-neutron Gogny baseline.
- [x] Add specific odd-proton Gogny baseline: `mn51_d1s_n08_blockp_specific`.
- [ ] Add automatic odd-proton Gogny baseline.
- [x] Add odd-odd Gogny baseline: HFB-41 adds `mn52_d1s_n08_blockpn_specific` with both neutron and proton specific blocking enabled.
- [ ] Keep blocked qp metadata and masks device-visible. HFB-91 repairs the WEL-backed stale-device-brin seed and localizes the strict-row failure to rho-rho weighted density-moment feedback at neutron-PH packed index 1, after excluding broad density-buffer mismatch, same-input device-HFB QP arithmetic, local pack reconstruction, Broyden branch/cadence, immediate handoff, EDF coefficient drift, final-component physics, and local-field/rho-rho handoff. HFB-100 commit `c3f6718` fail-closes the unsafe blocking+WEL device-HFB request by default. HFB-91 unsafe opt-in `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` proves the selected-QP WEL-backed phase can be made device-owned (`use_device=T`, `qp_sync=T`, `block_ready=T`, `score_active=T`) but is rejected for promotion because strict rows still fail (`200/106`), timing is slower, and the rho-rho packed-index-1 feedback delta reappears under true device ownership. The `[BLOCK_DENSITY_QP_BLOCK]` trace shows `densit()` final `ro(81,1:2)` already equals the later rho-rho point inputs and that the `ro(81,p)` drift is dominated by proton `norm_s`/`piu` normalization differences from host QP-column squared norms across several proton blocks. The latest `HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_RESTORE=1` probe proves partial shared-`brin` causality by improving the rejected unsafe path from `200/106` to `127/106` rows and zeroing post-Broyden p-h block deltas, but it still fails strict rows, remains slower than CPU, and leaves rho-rho point drift unsafe-like. The device-density shadow then showed the selected neutron persistent device density/normalization matches host, but proton contribution was absent. HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_QP_SYNC=1 now populates the proton device shadow and makes cross-isospin host/device density-normalization match at roundoff, but rows remain 200/106 and timing/transfer are worse; this leaves the remaining blocker earlier than density/normalization shadowing, in shared-feedback ownership into CPU proton HFBdiag/QP generation or the absence of a consistently device-owned proton HFB/QP producer. The unsafe opt-in, restore probes, and proton QP shadow mirror are not residency.

2026-05-02 HFB-91 active residual-map update: `metadata/hfb91_active_residual_map_trace.json` adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_RESIDUAL_MAP=1` to map the top active-vector `brout-brin` residual entries by lane/block/source before CPU Broyden. The guarded Cr51 boundary remains CPU-owned and row-clean (`106/106`, energy diff `0`, H2D/D2H `0.000/0.000 MiB`). The unsafe neutron+proton device-HFB/QP run remains rejected (`191/106`, `90.4 s` versus CPU `9.2 s`, H2D/D2H `10.463/89.822 MiB`) despite clean final observables/components (`overall_max_abs_diff_vs_cpu=1.756e-08`). The failing iteration-42 active residual maps to neutron p-h `idx=1`, `ib=1`, `n1=n2=1`, `same_up`: guarded has `brout-brin=-9.889e-10` and stops below `epsi=1e-09`, while unsafe has `+8.131e-09` and continues. `post_gogny_pre_constraints_residual` equals `pre_cpu_broyden_residual`, so constraint insertion and CPU-Broyden entry are not the immediate producer; the unsafe-minus-guarded delta is dominated by `brout` content (`+8.785e-09`) rather than `brin` (`-3.347e-10`). HFB-91 therefore remains active on the active p-h `brout`/local+Gogny residual producer or a consistently device-owned residual/Broyden path; guarded parity, clean final observables, QP/density shadow agreement, and trace-only diagnostics are still non-promotion evidence.

2026-05-02 HFB-91 brout-producer update: `metadata/hfb91_brout_producer_trace.json` adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_BROUT_PRODUCER_TRACE=1` to decompose the mapped active n_ph diagonal entries before and after `gamdel_gogny()`. The corrected v2 evidence keeps the guarded Cr51 path row-clean and CPU-owned (`106/106`, H2D/D2H `0.000/0.000 MiB`) while the unsafe neutron+proton device-HFB/QP path remains rejected (`191/106`, `89.2 s` versus CPU `9.2 s`, H2D/D2H `10.463/89.822 MiB`) with clean final observables/components (`overall_max_abs_diff_vs_cpu=1.756e-08`). For iteration 42B, `idx=1` remains neutron p-h `ib=1`, `n1=n2=1`, `same_up`; unsafe-minus-guarded `brout_delta=+8.785e-09` splits into local neutron p-h reconstruction `+6.142e-09` and Gogny total `+2.643e-09`, with the local shift entirely in the `vn` term while `vhbn` is unchanged. The other top n_ph diagonal entries show the same pattern: local and Gogny/direct contributions are both O(1e-09), `brin` remains a smaller contributor, pre-Gogny `brout_minus_local` is roundoff, and post-Gogny `brout_minus_local` matches `gamma_g_dir+gamma_g_exc` to roundoff. This excludes active-vector packing and points the next HFB-91 work at the upstream local `vn` field / finite-range direct-exchange input trajectory or a consistently device-owned residual/Broyden producer; it is not blocking residency or promotion evidence.

2026-05-02 HFB-91 upstream field-producer update: `metadata/hfb91_upstream_field_producer_trace.json` extends the same default-off producer trace with `[BLOCK_GOGNY_SOURCE]` `rk/ak` entry and block checksum diagnostics for the mapped active n_ph entries. Build `make -C code/src all USE_GPU=1 -B` passed, the Cr50 no-Coulomb smoke completed without solver errors, the guarded Cr51 rerun remains CPU-owned and row-clean (`106/106`, H2D/D2H `0.000/0.000 MiB`), and the unsafe neutron+proton device-HFB/QP rerun remains rejected (`191/106`, `88.9 s` versus CPU `9.2 s`, H2D/D2H `10.463/89.822 MiB`) despite clean final observables/components (`overall_max_abs_diff_vs_cpu=1.756e-08`). At iteration 42B for `idx=1`, the unsafe-minus-guarded residual delta remains `+9.120e-09` and is already present in the field producer: local `vn` contributes `+6.142e-09`, finite-range direct/exchange contributes `+2.643e-09`, `rk_entry` differs by `+9.615e-14`, `rk_block_wsum` by `-3.278e-09`, `ak_entry` by `-4.616e-12`, and `ak_block_wsum` by `-1.448e-08`. The top mapped entries (`idx=326`, `746`, `328`, `536`) show the same local-plus-Gogny O(1e-09) pattern. HFB-91 therefore remains active and non-promoted: the strict-row blocker is upstream residual-field producer drift under the unsafe WEL-backed device-HFB/QP loop, and no bounded repair is evident without either CPU-compatible fallback semantics or a consistently device-owned blocking residual-field/Broyden producer.

2026-05-02 HFB-91 residual-field/Broyden implementation boundary: `metadata/hfb91_residual_field_broyden_blocker.json` records the source-level blocker after the upstream field trace. No new validation was run because this turn made no solver behavior or instrumentation change; the latest validated evidence remains the Cr50 smoke plus guarded/unsafe Cr51 sequence in `metadata/hfb91_upstream_field_producer_trace.json`. The smallest coherent residency slice is larger than a single guard: exact device-owned blocking/WEL local-field production for the mapped `vn` residual inputs, authoritative finite-range direct/exchange production from resident `rk/ak`, active `brout-brin` residual construction, and device-owned Broyden/history update must move together for the selected WEL-backed blocking phase. Current source gates keep each relevant stage CPU-owned or mixed for blocking/WEL (`field()` excludes WEL+blocking from the local-field GPU path, `gamdel_gogny()` blocks authoritative finite-range GPU fields for `Any(nkblo_INI /= 0)` outside shadow/debug, GPU pack excludes blocking, and production GPU Broyden excludes WEL+blocking). HFB-91 stays active: guarded CPU-owned parity, clean final observables/components, and mixed CPU-compatible restore/D2H bridges remain boundary evidence only, not odd-A/odd-odd GPU residency.

2026-05-02 HFB-91 successor slice: Linear child HFB-101, "Implement device-owned blocking residual-field/Broyden producer", was created in `Ready` from `metadata/hfb91_residual_field_broyden_blocker.json`. HFB-101 is the narrow implementation continuation for the coherent device-owned blocking/WEL local residual-field, finite-range direct/exchange, active residual/convergence, and Broyden-history/update slice on `cr51_d1s_n08_blockn_specific`. HFB-91 remains non-complete and should not be worked as another trace-only loop; it is blocked on that child slice until strict rows, convergence behavior, final observables/components, timing, transfer, and true residual-field/Broyden residency evidence pass.

2026-05-02 HFB-101 residual-field/Broyden gate: `metadata/hfb101_residual_broyden_gate.json` adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RESIDUAL_BROYDEN=1` behind the unsafe WEL blocking probe. The source change is fail-closed rather than a residency repair: if the representative blocking WEL residual-field/Broyden ownership slice is requested with `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` and `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP=1`, the solver emits `[BLOCK_RESIDUAL_BROYDEN_GATE]` and stops with `fatal=unsupported_blocking_wel_residual_field_broyden_ownership`. Build `make -C code/src all USE_GPU=1 -B` passed. Cr50 smoke passed (`ended_without_errors`, `10.2 s`, sustained GPU, H2D/D2H `0.168/11.638 MiB`). Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, final/component max diff `0.000e+00`, H2D/D2H `0.000/0.000 MiB`, tiny bursts). The explicit HFB-101 residual/Broyden opt-in fails closed at iteration 0 (`status=1`, `ended_marker_missing`, H2D/D2H `0.000/0.000 MiB`) and names the missing coherent device-owned pieces: exact local field, authoritative blocking Gogny field, active residual, and blocking WEL Broyden ownership. This is a narrower source-level blocker, not promotion evidence; the next implementation must port those pieces together rather than flip a single guard or add broad D2H synchronization.

2026-05-02 HFB-101 blocking finite-range field slice: `metadata/hfb101_blocking_gogny_field_slice.json` replaces the pure fail-closed proxy with the first bounded implementation slice. Under the explicit unsafe stack (`HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1`, `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_HFBQP=1`, `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RESIDUAL_BROYDEN=1`, `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1`), `gamdel_gogny()` no longer rejects the representative blocking/WEL path solely because `Any(nkblo_INI /= 0)`, so the finite-range direct/exchange field can become device-authoritative. Build `make -C code/src all USE_GPU=1 -B` passed. Cr50 smoke passed (`ended_without_errors`, `16.8 s`, sustained GPU, H2D/D2H `0.174/17.278 MiB`). Guarded Cr51 remains row-clean and CPU-owned (`106/106`, energy diff `0`, final/component max diff `0.000e+00`, H2D/D2H `0.000/0.000 MiB`, tiny bursts). The explicit HFB-101 opt-in now reaches the pre-CPU-Broyden gate with `device_gogny_blocking_authoritative=T`, but still fails closed before mixed CPU residual/Broyden fallback (`status=1`, `ended_marker_missing`, rows `63/106`, `13.7 s`, H2D/D2H `0.730/1.696 MiB`) because `device_local_field_exact=F`, `used_cpu_pack_fallback=T`, `device_active_residual=F`, and `device_broyden_blocking_wel=F`. The opt-in output is intentionally invalid for final physics comparison because it stops before convergence. This is implementation progress on finite-range blocking field ownership, not HFB-91 completion or promotion; the next slice is exact blocking/WEL local-field production plus device active residual/`si` and `gpu_broyden_update` without broad D2H or CPU fallback.

2026-05-02 HFB-101 blocking pack/Broyden slice: `metadata/hfb101_blocking_pack_broyden_slice.json` extends the default-off unsafe stack with the first validated blocking/WEL local-pack plus device-Broyden execution path. The source now forces a Gogny GPU request for the HFB-101 opt-in, permits blocking/WEL through the GPU local-field pack gate, explicitly seeds persistent pack geometry buffers (`hfb101.pack_geometry.*`) on device, keeps `d_brout` authoritative through `gamdel_gogny()`, and routes the representative path into `gpu_broyden_update` when fields are device-authoritative and `pack_fallback=no`. Build `make -C code/src all USE_GPU=1 -B` passed. Cr50 smoke passed (`ended_without_errors`, `21.5 s`, sustained GPU, H2D/D2H `0.177/21.037 MiB`). Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, H2D/D2H `0.000/0.000 MiB`, final/component max diff `0.000e+00`). The HFB-101 opt-in now completes without CUDA/cuSOLVER errors or NaNs and keeps final energy plus selected finite-range components clean, but it is rejected for promotion: strict rows are `177/106`, the blocked phase stops at `113N` instead of CPU `42N`, runtime is `78.0 s` versus CPU `9.2 s`, and transfers are high (`50.401/81.152 MiB`, dominated by QP-column readback and `expect_fr.rk/ak`). This removes a real CPU-owned pack/field/Broyden boundary, but it does not complete HFB-91. The next HFB-101 slice is to make the device Broyden/residual trajectory strict-row-clean for the blocked WEL path and remove the remaining QP-column/readback bridge traffic; no odd-A/odd-odd residency, speedup, automatic-scan, or default-promotion claim is accepted.

2026-05-02 HFB-101 QP norm bridge narrowing: `metadata/hfb101_qp_norm_bridge_narrowing.json` removes one debug-only CPU-compatible bridge from the HFB-101 opt-in evidence path. The `[BLOCK_QP_NORM_BRIDGE]` DSYEVD/persistent-QP comparison and its `hfbdiag.qp_norm_trace.persist_u/v` D2H labels now require `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSITY_SHADOW=1`, so the non-density-shadow residual/Broyden opt-in no longer pays that diagnostic readback. Build `make -C code/src all USE_GPU=1 -B` passed with the existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb101-qpnorm-gate-cr50-smoke -- python tools/gogny_truth_set.py run --exe code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb101_qpnorm_gate_cr50_smoke_20260502` passed (`status=0`, `ended_without_errors`, `26.4 s`, sustained GPU, H2D/D2H `0.182/25.334 MiB`). Guarded Cr51 stayed CPU-owned and row-clean (`106/106`, energy diff `0`, `9.0 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in without density-shadow diagnostics still completed without solver errors and preserved final energy plus selected finite-range components, but remains rejected: strict rows are `177/106`, the blocked phase stops at `113N` versus CPU `42N`, timing is `54.2 s` versus CPU `9.2 s`, and H2D/D2H are `50.401/60.990 MiB`. Compared with the rebuilt pre-change opt-in (`75.199 MiB` D2H), the removed labels are `hfbdiag.qp_norm_trace.persist_v` and `hfbdiag.qp_norm_trace.persist_u` (`7.105 MiB` each, `4228` calls each). Remaining transfer blockers are the full QP-column D2H into host `allhfb`/`allevvk` (`hfbdiag.qp_v_columns` and `hfbdiag.qp_u_columns`, `29.442 MiB` each, `26231` calls each) and repeated `expect_fr.rk/ak` H2D (`18.644 MiB` each, `115` calls each). Removing those bridges requires device-owned downstream density/`rk/ak`/blocking metadata consumers and strict-row-clean residual/Broyden semantics; this is implementation progress only, not HFB-91 completion or promotion evidence.

2026-05-02 HFB-101 resident blocking `rk/ak` slice: `metadata/hfb101_device_rkak_slice.json` adds a new default-off opt-in `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RKAK=1` under the existing unsafe HFB-101 stack. The slice builds blocking/WEL `rk/ak` columns from persistent device QP buffers for both isospins and uploads only completed `Kpwi`/`Kqp` zero-temperature metadata when device HFB/QP live-sync has not otherwise published `qp_ready`; production defaults and the guarded CPU-owned path are unchanged. The first attempt (`audit_runs/hfb101_device_rkak_cr51_optin_20260502`) was discarded as a rejected probe because only proton `rk/ak` was resident (`it=1 qp_ready=F`), reducing H2D but producing non-physical final components (`energy_diff=+36.662096`). After the metadata-ready repair, build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb101-device-rkak-v2-cr50-smoke -- python tools/gogny_truth_set.py run --exe code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb101_device_rkak_v2_cr50_smoke_20260502` passed (`status=0`, `ended_without_errors`, `15.8 s`, sustained GPU, H2D/D2H `0.172/14.861 MiB`). Guarded Cr51 stayed CPU-owned and row-clean (`106/106`, energy diff `0`, `9.1 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in with `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RKAK=1` completed without CUDA/cuSOLVER errors or NaNs and restored final/component correctness (`energy_diff=0`, selected finite-range direct/exchange/total/pairing and total-energy deltas `0.000e+00`, overall final max diff `3.566e-09`), but remains rejected: strict rows are `179/106`, the selected blocked phase stops at `115` instead of CPU `42`, timing is `55.6 s` versus CPU `9.2 s`, and H2D/D2H are `13.519/61.896 MiB`. The repeated `expect_fr.rk/ak` bridge is mostly removed (`18.644 MiB` each over `115` calls before; now `0.162 MiB` each once, plus `hfb101.block_rkak_metadata.Kpwi/Kqp` about `0.001 MiB` each), while dominant bridge traffic remains `hfbdiag.qp_v_columns` and `hfbdiag.qp_u_columns` (`29.881 MiB` each, `26622` calls each) plus proton QP mirror H2D. This is real residency progress on `rk/ak`, not promotion: the next HFB-101 slice must remove or replace the full QP-column host bridge and repair the strict-row residual/convergence trajectory.

2026-05-02 HFB-101 Broyden beta-factorization slice: tracked machine-readable evidence is in `metadata/hfb101_broyden_dsytrf_slice.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_BROYDEN_DSYTRF=1`, which keeps active Broyden residual/history vectors device-owned but switches only the small host beta matrix inversion in `gpu_broyden_update` from `DPOTRF/DPOTRI` to CPU-compatible `DSYTRF/DSYTRI`. The first wrapper attempt (`audit_runs/hfb101_broyden_dsytrf_cr51_optin_20260502`) is invalid and superseded because `LWORK=0` at `iter_used=0` triggered `DSYTRF` parameter-7 failure and stopped before the blocked phase. After the workspace repair, build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb101-broyden-dsytrf-v2-cr50-smoke -- python tools/gogny_truth_set.py run --exe code/src/hfbtho_gpu --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb101_broyden_dsytrf_v2_cr50_smoke_20260502` passed (`status=0`, `ended_without_errors`, `16.1 s`, sustained GPU, H2D/D2H `0.173/16.204 MiB`). Guarded Cr51 with trace remained CPU-owned and row-clean (`106/106`, energy diff `0`, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in with the DSYTRF beta inversion completed without CUDA/cuSOLVER errors or NaNs and preserved final/component correctness (`energy_diff=0`, selected finite-range direct/exchange/total/pairing, pairing energy, and total-energy deltas `0.000e+00`, overall final max diff `3.363e-09`). It is still rejected: strict rows are `115/106`, the selected blocked phase stops at `51N` versus CPU `42N`, timing is slower (`24.9 s` versus CPU `9.2 s`, speedup `0.369`), and H2D/D2H remain `10.915/21.726 MiB`, dominated by `hfbdiag.qp_v_columns` and `hfbdiag.qp_u_columns` (`10.437 MiB` each, `9299` calls each). This proves Broyden factorization semantics were a real contributor (`179/106`, `55.6 s`, `61.896 MiB` D2H improved to `115/106`, `24.9 s`, `21.726 MiB` D2H) but not the completion blocker. At iteration `42`, guarded is below the stopping threshold (`si=9.88947590485623e-10 < epsi=1e-9`) while the opt-in still enters device Broyden at `si=8.30697644005340e-09`; the next narrow target is the active residual/`si` input reaching `gpu_broyden_update` and the remaining QP-column host bridge, not another broad CPU-compatible Broyden bridge.

2026-05-02 HFB-101 QP-column bridge consumer trace: tracked machine-readable evidence is in `metadata/hfb101_qp_bridge_consumer_trace.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_QP_BRIDGE_TRACE=1`, which emits `[BLOCK_QP_BRIDGE_CONSUMER]` only for the unsafe WEL-backed blocking path. This is trace-only: production defaults and guarded behavior are unchanged. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings; no Cr50 smoke was run because the change is a default-off blocking/WEL trace and does not alter non-blocking shared behavior. Guarded Cr51 stayed row-clean and CPU-owned (`106/106`, energy diff `0`, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The traced HFB-101 opt-in still completed without CUDA/cuSOLVER errors or NaNs and preserved final/component correctness (`energy_diff=0`, selected finite-range direct/exchange/total/pairing, pairing energy, rho-rho, Coulomb components, and total energy match CPU at printed precision; overall final max diff `3.363e-09`), but remains rejected: rows are `115/106`, first row difference is line `100` / row `37B` (`0.00000000` versus `0.00000001`), the selected blocked phase stops at `51N` versus CPU `42N`, timing is `25.5 s` versus CPU `9.2 s`, and H2D/D2H are `10.915/21.726 MiB`, still dominated by `hfbdiag.qp_v_columns` and `hfbdiag.qp_u_columns` (`10.437 MiB` each, `9299` calls each). The trace records `4522` full-column bridge events: `578` feed host QP density/local-field construction, `55` feed selected-block metadata/device-score cases, `4522` keep a host rk/ak reference path alive, and `0` have a device density replacement. A representative iteration-42 selected neutron block has `full_columns_d2h=T`, `live_sync=T`, `device_score=T`, `host_block_metadata=T`, `host_qp_density_local_field=T`, `host_rkak_reference=T`, `device_rkak=T`, and `device_density_replacement=F`. This proves the remaining QP-column bridge is not final-only reporting; it is a hot-loop ownership bridge through host `allhfb`/`RVqp`/`RUqp` into CPU density/local-field feedback and host reference metadata. The next implementation slice should replace those consumers, starting with device-owned blocking density/local-field production, then removing host rk/ak reference and selected metadata full-column dependencies. Extracting only selected columns/scalars may reduce metadata traffic but cannot remove the trajectory-causal CPU density/local-field bridge by itself.

2026-05-02 HFB-101 device density/local-field slice: tracked machine-readable evidence is in `metadata/hfb101_device_densit_slice.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSIT=1` under the existing unsafe HFB-101 stack. It lets the representative blocking/WEL path call the resident GPU density producer, uploads blocked-state `K0` metadata to `k_densit`, applies the zero-temperature blocking correction in the GPU density kernel, refreshes small `Kpwi/Kqp/fT` metadata for resident `rk/ak` every blocked pass, marks `[BLOCK_QP_BRIDGE_CONSUMER] device_density_replacement=T`, and fixes the GPU density `SZFI/SFIZ` output mapping. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Required Cr50 smoke passed (`ended_without_errors`, `19.5 s`, sustained GPU, H2D/D2H `0.184/18.352 MiB`). Guarded Cr51 remained CPU-owned and row-clean (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.5 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in is rejected and not usable as promotion evidence: it hits `nan_marker_seen`, rows `81/106`, final energy `-542.724908` versus CPU `-552.739449` (`energy_diff=+10.014541`), final-observable/component comparison is wrong (`overall_max_abs_diff_vs_cpu=7.795e+01`, finite-range total delta `7.795e+01`, requested particle numbers `26,24,50` versus CPU `27,24,51`), timing is slower (`20.5 s` versus CPU `9.2 s`), and H2D/D2H are `9.224/2.106 MiB`. The slice nevertheless removes the dominant full QP-column D2H bridge for density/rkak consumers: `hfbdiag.qp_u_columns` and `hfbdiag.qp_v_columns` fall to `0.339 MiB` each over `181` calls, `host_rkak_reference=True` falls to `0`, and `device_density_replacement=True` records `58` bridge events. The next blocker is now GPU density/local-field producer parity for the blocked WEL phase before keeping `fields=device` and Broyden authoritative; do not return to QP scoring, density-shadow population, beta-inverse variants, or broad D2H bridges unless this density/local-field parity evidence is contradicted.

2026-05-02 HFB-101 same-input local-field parity trace: tracked machine-readable evidence is in `metadata/hfb101_field_parity_trace.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_PARITY_TRACE=1`, active only under the unsafe HFB-101 WEL blocking stack and the requested WEL Broyden trace range. It mirrors resident GPU density arrays into the CPU `field()` loop for the comparison only, snapshots the GPU field buffers, reports CPU-vs-GPU local-field deltas, then restores device fields and the previous host density arrays before continuing. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. No Cr50 smoke was rerun because the change is default-off and blocking/WEL-only. Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The traced HFB-101 opt-in remains rejected (`nan_marker_seen`, `81/106`, first diff row `1B`, tail `18B` versus CPU `42N`, final energy `-542.724908` versus CPU `-552.739449`, final/component max diff `7.795e+01`, `19.7 s` versus CPU `9.2 s`, H2D/D2H `9.224/2.106 MiB`). The same-input field comparison is clean at roundoff for the first blocked iteration (`max_d_vn=3.553e-15`, `max_d_vp=7.105e-15`, `max_d_vhbn/vhbp/dvn/dvp/SZFI/SFIZ=0`; all `[GOGNY_FIELD_SHADOW]` arrays are roundoff-clean), while `stale_ro_delta=3.841e-02` proves host density was not authoritative for this path. This rejects GPU density/local-field parity as the immediate first-divergence producer. The next blocker is the residual/Broyden consumer after clean device fields: at `pre_gogny_local_pack_residual`, `brout_local` is still zeroed while `brin` is nonzero (`si=56.8421009263481`, `diff_idx=1329`) before row `1B`. The next repair should target active residual/brout initialization or Broyden handoff ownership for the blocked WEL restart, not QP scoring, density shadow, `rk/ak`, beta inversion, or broad D2H bridges.

2026-05-02 HFB-101 residual/Broyden handoff trace: tracked machine-readable evidence is in `metadata/hfb101_residual_handoff_trace.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_RESIDUAL_HANDOFF_TRACE=1`, active only under the unsafe HFB-101 residual/Broyden stack and the requested WEL Broyden trace window. It samples device `brout` after local packing, device `brout` after `gamdel_gogny()`, device `brin` before `gpu_broyden_update()`, and device `brin` after the update. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. No Cr50 smoke was rerun because the change is default-off and blocking/WEL-only. Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.3 s`, H2D/D2H `0.000/0.000 MiB`). The traced HFB-101 opt-in remains rejected (`nan_marker_seen`, `81/106`, first diff row `1B`, tail `18B` versus CPU `42N`, final energy `-542.724908` versus CPU `-552.739449`, final/component max diff `7.795e+01`, `20.3 s` versus CPU `9.2 s`, H2D/D2H `9.224/2.106 MiB`). The new trace rejects `brin` seeding, `brin_ready` metadata, and Broyden history carryover as the first producer: `device_brin_pre_host_delta` is exactly zero before Broyden. The first invalid residual is already in device `brout`: `device_after_local_pack_residual` has `si=94.8791643479183` at `diff_idx=1334`, and `device_after_gogny_residual` amplifies to `si=224.78874464747287` at the same index; guarded CPU starts with a large local residual but `gamdel_gogny()` reduces it to `si=1.0904583109287365` before CPU Broyden. `device_gogny_minus_local` has max delta about `3.197e+02` at `idx=1334`. The next blocker is therefore device `brout` construction for the first blocked WEL iteration, especially the `gamdel_gogny()` finite-range accumulation over the device local-pack base, not density/local-field same-input parity, QP scoring/readback, `brin` seed ownership, or Broyden beta-factorization.

2026-05-02 HFB-101 local-pack LN p-h hypothesis rejected: tracked machine-readable evidence is in `metadata/hfb101_lnph_pack_rejected_probe.json`. A temporary default-off repair was tested for the GPU local-pack kernel's missing CPU `kindhfb<0` Lipkin-Nogami p-h term, but the representative Cr51 blocking/WEL output reports `Lipkin-Nogami procedure is OFF`, so the term is inactive and not causal. The temporary source change built, then was reverted before commit because it did not remove an active HFB-101 ownership boundary. Cr50 smoke with the temporary build passed after rerunning with an absolute executable path (`ended_without_errors`, `12.7 s`, sustained GPU, H2D/D2H `0.177/13.518 MiB`; the first relative-exe smoke root is invalid). Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.3 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in reproduces the residual-handoff failure and remains rejected (`nan_marker_seen`, `81/106`, first diff `1B`, tail `18B` versus CPU `42N`, energy diff `+10.014541`, final/component max diff `7.795e+01`, `19.5 s` versus CPU `9.2 s`, H2D/D2H `9.224/2.106 MiB`, top transfers still pack geometry plus small QP/eigenvalue D2H). A one-off `HFBTHO_BRPACK_SHADOW=1` A/B is invalid because it routes through the debug shadow path at iteration 0 before HFB-101 pack geometry buffers exist and fails closed with `fatal=blocking_wel_pack_geometry_device_buffers_missing`. The next blocker stays device `brout` construction for the blocked WEL restart, especially finite-range `gamdel_gogny()` accumulation over the device local-pack base or the active residual/`si` consumer; do not continue LN local-pack work for this Cr51 path unless a future case actually has LN enabled.

2026-05-02 HFB-101 brout increment/residual split: tracked machine-readable evidence is in `metadata/hfb101_brout_increment_residual_trace.json`. The slice extends the existing default-off `[BLOCK_BROUT_PRODUCER]` instrumentation to include the current first failing proton p-h active index `1334` (`p_ph ib=1 n1=n2=1 same_up`) and to report producer decomposition for the authoritative device `brout` buffers at `device_after_local_pack_residual` and `device_after_gogny_residual`. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. No Cr50 smoke was rerun because the source change is default-off blocking/WEL trace instrumentation only. Guarded Cr51 with matching producer trace remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, `10.0 s`, H2D/D2H `0.000/0.000 MiB`, tiny bursts). The HFB-101 opt-in remains rejected (`nan_marker_seen`, `81/106`, energy diff `+10.014541`, final/component max diff `7.795e+01`, `19.8 s` versus CPU `9.2 s`, H2D/D2H `9.224/2.106 MiB`, bursty GPU shape). The same-iteration split rules out active residual/`si` consumption as the first cause: at `idx=1334`, guarded CPU local base is `119.86806932357433`, finite-range increment is `-177.01074063736962`, post-Gogny `brout=-57.14267131379529`, and residual is `-0.6267342192293626`; the HFB-101 device path has local base `38.36322725335255`, `gamdel_gogny()` drives it to `-281.3046817420386` (`device_gogny_minus_local=-319.66790899539115`), and `device_pre_broyden_residual` consumes that value unchanged with `si=224.78874464747287`. The next blocker is therefore producer-side: repair the blocked WEL device residual-field inputs feeding `pack_skyrme` and `gamdel_gogny()` for the first blocked iteration, including the device local p-h base and resident finite-range `rk/ak`/gamma trajectory. Do not continue LN, active residual/`si` consumer, QP scoring/readback, or Broyden beta-factorization work unless this producer evidence is contradicted.

2026-05-02 HFB-101 device density fatal gate: tracked machine-readable evidence is in `metadata/hfb101_densit_fatal_gate.json`. A rebuilt A/B with and without `HFBTHO_BLOCK_HFBDIAG_WEL_BROUT_PRODUCER_TRACE=1` shows the `nan_marker_seen` result is base HFB-101 opt-in behavior, not trace-induced: both rebuilt roots stay at `81/106`, energy diff `+10.014541`, and H2D/D2H `9.224/2.106 MiB`. The source now fails the explicit unsafe blocking/WEL device-density path at the first invalid GPU density normalization instead of falling through to CPU `densit()` with stale host state. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Cr50 smoke was not rerun because the change is guarded by the unsafe blocking/WEL device-density opt-ins and only changes the fatal path after an invalid GPU normalization scalar. Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.6 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in now fails closed with `[HFB101_DENSIT_FATAL] blocking WEL device density normalization failed it=2 s/sd/tz=0,0,24` after `[BLOCK_WEL_DEVICE_RKAK] iter=1 it=2 ... qp_ready=T`; the run is rejected (`ended_marker_missing`, `63/106`, energy diff `+10.014541`, `7.9 s`, H2D/D2H `8.490/0.300 MiB`, partial final/component output max diff `7.795e+01`). This is blocker localization and validation hygiene, not promotion evidence. The next HFB-101 slice must repair the blocked/WEL GPU density proton producer so proton normalization is nonzero for `it=2` after proton device HFB/QP sync and resident `rk/ak` metadata; focus on `k_densit` proton QP metadata/buffer indexing and blocked WEL density kernel inputs before returning to `gamdel_gogny`/`brout` producer work.

2026-05-02 HFB-101 proton device QP preservation repair: tracked machine-readable evidence is in `metadata/hfb101_densit_qp_preserve_repair.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DENSIT_INPUT_TRACE=1` and changes only the explicit unsafe HFB-101 blocking/WEL device-density path: when `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_DENSIT=1` and proton device HFB/QP ownership are active, `block_density_shadow.proton_qp_sync` preserves live persistent device proton QP amplitudes and refreshes only `Kpwi/Kqp/fT` metadata instead of copying stale zero host `VqpPo/UqpPo` over the device buffers. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Cr50 smoke was not rerun because production and non-blocking density paths are unchanged. Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.3 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in now passes the immediate density fatal/no-NaN gate but is still rejected: `error_marker_seen`, rows `83/106`, first diff at the first blocked row (`1B`; CPU/guarded `si=1.09045831`, candidate `si=498.92181836`), tail `20B` with `iter_fail=414 exceeds iter_fail_max=400` versus CPU `42N`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `19.6 s` versus CPU `9.2 s`, and H2D/D2H `8.590/2.086 MiB`. The diagnostic proves the prior zero normalization was the stale host-QP overwrite: at iter=1 it=2 the host proton QP arrays remain zero, while device amplitudes are nonzero (`dev_rv_abs=3.213e+02`, `dev_ru_abs=1.087e+02`) and `sum_ro_p=1.2969e+02`; later proton sums stay nonzero. This is real implementation progress on the blocked/WEL device-density producer, not residency completion. The next blocker returns to the device residual-field trajectory for the first blocked row: repair producer-side local-pack/finite-range `brout` inputs for the blocked WEL restart, not more proton QP metadata/fatal gating.

2026-05-02 HFB-101 device field-pack preservation probe: tracked machine-readable evidence is in `metadata/hfb101_field_pack_preserve_probe.json`. The slice makes the explicit unsafe HFB-101 blocking/WEL residual path preserve resident device local-field buffers before `pack_skyrme` instead of uploading host field mirrors through `gpu_state_sync_field_arrays()`. This is default-off under the existing HFB-101 opt-ins; production defaults and guarded CPU-owned behavior are unchanged. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Cr50 smoke was not rerun because shared non-blocking producer behavior is unchanged. Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in remains rejected with the same coarse failure class: `error_marker_seen`, `83/106`, first diff at row `1B` (`si=498.92181836` versus CPU/guarded `1.09045831`), tail `20B` with `iter_fail=414 exceeds iter_fail_max=400` versus CPU `42N`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `20.0 s` versus CPU `9.2 s`, H2D/D2H `8.590/2.086 MiB`, no `HFB101_DENSIT_FATAL`, and no NaN marker. The producer trace is unchanged in the decisive window: for active `idx=1`, device local-pack `brout=39.436371419686786` and device post-Gogny `brout=-554.28709533247184`; for `idx=1334`, device local-pack `brout=48.012369805198936` and post-Gogny `brout=-346.32112715927263`. This rejects broad host-field mirror overwrite as the first cause. The next HFB-101 slice should compare and repair the blocked-state/QP metadata feeding the device field/local-pack producer and the finite-range `gamdel_gogny()` blocked-WEL accumulation for the first blocked row, with active `idx=1` now the first divergent producer entry. Do not revisit density normalization unless the fatal gate returns, and do not claim residency from this rejected opt-in.

2026-05-02 HFB-101 blocked-WEL `gamdel_gogny()` producer trace: tracked machine-readable evidence is in `metadata/hfb101_gamdel_producer_trace.json`. The slice adds passive default-off `HFBTHO_BLOCK_HFBDIAG_WEL_GAMDEL_TRACE=1` under the explicit unsafe HFB-101 blocking/WEL residual path. It samples device `brout` before and after `gpu_pack_brout()` plus device finite-range direct/exchange/pair arrays for mapped active entries without running the CPU finite-range comparison loop. Build `make -C code/src all USE_GPU=1 -B` passed after fixing the new trace's `nkblo_INI` rank reference; no Cr50 smoke was rerun because the change is default-off and blocking/WEL-only. Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, `9.2 s`, H2D/D2H `0.000/0.000 MiB`, final-observable max diff `0.000e+00`). The HFB-101 opt-in remains rejected (`error_marker_seen`, `83/106`, first diff row `1B`, tail `20B` with `iter_fail=414` versus CPU `42N`, energy diff `+10.014541`, final/component max diff `7.795e+01`, `20.9 s` versus CPU `9.2 s`, H2D/D2H `8.590/2.086 MiB`, no `HFB101_DENSIT_FATAL`, no NaN marker). The trace separates local-pack base from finite-range accumulation: for `idx=1` guarded CPU has local base `114.34105593856724`, finite-range total `-169.85023526897322`, post-Gogny `brout=-55.509179330406077`; the device opt-in has local base `39.436371419686786`, direct `-622.6994930329115`, exchange `+28.976026280752869`, finite-range total `-593.72346675215863`, and post-Gogny `brout=-554.28709533247184`. For `idx=1334`, guarded total is `-177.01074063736962` while the device opt-in total is `-394.33349696447158`. This proves active residual/`si` is consuming an already-wrong producer value: both the local-pack base and blocked-WEL finite-range direct/exchange accumulation are wrong. The next HFB-101 blocker is the blocked-WEL metadata/geometry/`rk/ak` trajectory feeding device local pack and `gamdel_gogny()` direct/exchange for active `idx=1`, not local-field buffer preservation, active residual consumption, or another Broyden bridge.

2026-05-02 HFB-101 blocked-WEL RK/AK CPU-order arithmetic probe: tracked machine-readable evidence is in `metadata/hfb101_rkak_cpuarith_rejected_probe.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_RKAK_CPU_ARITH=1` under the existing unsafe HFB-101 blocking/WEL resident RK/AK path and routes `gpu_build_rkak_device_column_cpu_arith()` only when that flag is set; production defaults and the guarded CPU-owned path are unchanged. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings. Cr50 smoke was not rerun because this change is default-off and does not alter shared non-blocking geometry, pack, or finite-range behavior. Guarded Cr51 remains row-clean CPU-owned boundary evidence (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.5 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in with the new CPU-order RK/AK flag fired (`[BLOCK_WEL_DEVICE_RKAK] cpu_arith=T`) but remains rejected with the same coarse failure class as the previous `gamdel` producer trace: `error_marker_seen`, `83/106`, first diff row `1B` (`si=498.92181836` versus CPU/guarded `1.09045831`), tail `20B` with `iter_fail=414 exceeds iter_fail_max=400` versus CPU `42N`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `20.9 s` versus CPU `9.2 s`, H2D/D2H `8.590/2.086 MiB`, no `HFB101_DENSIT_FATAL`, and no NaN marker. Device local-pack/post-Gogny producer values at active `idx=1` remain wrong (`local_base=39.436371419686786`, `post_gogny_brout=-554.28709533247184`) instead of matching the guarded CPU values (`local_base=114.34105593856724`, `post_gogny_brout=-55.509179330406077`). This rejects RK/AK summation order as the narrow cause. The next HFB-101 blocker remains the blocked-WEL metadata/geometry/state feeding device local pack and `gamdel_gogny()` direct/exchange, not Broyden, active residual/`si`, density normalization, or another RK/AK arithmetic variant.

2026-05-02 HFB-101 blocked-WEL pack input trace: tracked machine-readable evidence is in `metadata/hfb101_pack_input_trace.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_PACK_INPUT_TRACE=1` under the existing unsafe HFB-101 residual/Broyden stack. It samples the exact device buffers consumed by `pack_skyrme` for active `idx=1` and reports the active-to-block mapping, selected blocking/QP metadata, geometry first values/checksums, field-state sums, and local-pack result without changing production behavior. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings; no Cr50 smoke was rerun because the change is default-off and does not alter shared non-blocking pack behavior. Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, final-observable max diff `0.000e+00`, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in remains rejected (`error_marker_seen`, `83/106`, first diff row `1B`, tail `20B` with `iter_fail=414`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `20.3 s` versus CPU `9.2 s`, H2D/D2H `8.590/2.086 MiB`, no `HFB101_DENSIT_FATAL`, no NaN marker). The new trace proves active mapping and geometry upload are clean for `idx=1`: device/host first `qhla/fi1r/fi1z/fi2d` and full sums match exactly for `ib=1 n1=n2=1`, with selected metadata `block_n=4`, `k0_n=12`, `k1_n=77`, `kpwi_n=1601`, `kqp_n=77`, and `fT_n=0`. The consumed device field state is already wrong (`first_vn=19.238693520284908`, `sum_vn=3313.4068776782888`, `sum_vhbn=32528.119575396435`, `device local sum_i0=39.436371419686786`) compared with the guarded CPU local base `114.34105593856724`; the prior `gamdel` trace also keeps finite-range direct/exchange wrong (`post_gogny_brout=-554.28709533247184` versus guarded `-55.509179330406077`). This rejects stale geometry upload and active-to-block mapping as the first cause. The next HFB-101 slice should repair the blocked-WEL local-field state producer feeding persistent `d_vn/d_vp/d_vhbn` and the finite-range `gamdel_gogny()` metadata/state handoff for `idx=1`, not RK/AK arithmetic, Broyden/`si`, density normalization, or broad D2H bridges.

2026-05-02 HFB-101 blocked-WEL field-state producer trace: tracked machine-readable evidence is in `metadata/hfb101_field_state_trace.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_FIELD_STATE_TRACE=1` under the existing unsafe HFB-101 WEL blocking gates, sampling resident local-field arrays after device field production, at `field()` return, immediately before `pack_skyrme`, and immediately before `gamdel_gogny()`. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings; no Cr50 smoke was rerun because the change is default-off and blocking/WEL-only. Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, final/component clean, `9.4 s`, H2D/D2H `0.000/0.000 MiB`). The HFB-101 opt-in remains rejected (`error_marker_seen`, `83/106`, first diff `1B`, tail `20B` plus `iter_fail=414 exceeds iter_fail_max=400`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `20.4 s` versus CPU `9.2 s`, H2D/D2H `8.590/2.086 MiB`, no `HFB101_DENSIT_FATAL`, no NaN marker). For active `idx=1`, guarded host field-state values are stable across `field_return`, `pre_pack`, and `pre_gamdel`: `first_vn=130.55224866684932`, `sum_vn=6490.5853862042995`, `sum_vhbn=32528.119575396435`, local reconstructed base `114.34105593856724`, selected metadata `k0_n=2`, `k1_n=67`, `kpwi_n=1441`, `kqp_n=67`. The opt-in device values are already wrong at `after_device_field_production` and remain unchanged through `field_return`, `pre_pack`, and `pre_gamdel`: `first_vn=19.238693520284908`, `sum_vn=3313.4068776782888`, `sum_vhbn=32528.119575396435`, local reconstructed base `39.436371419686765`, selected metadata `k0_n=12`, `k1_n=77`, `kpwi_n=1601`, `kqp_n=77`. This excludes preserve/upload lifetime as the first cause for the bad pack/gamdel input. The next HFB-101 slice must repair the selected-QP/blocking metadata/state handoff into device density/local-field production before returning to `pack_skyrme`/`gamdel_gogny()` direct/exchange parity; this trace is blocker evidence only, not completion or promotion evidence.

2026-05-02 HFB-101 selected-HFBdiag `brin` seed probe: tracked machine-readable evidence is in `metadata/hfb101_brin_selected_hfbdiag_sync_probe.json`. The slice adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PRE_HFBDIAG_SYNC=1` under the existing unsafe blocking/WEL stack and copies the current host `brin` vector to `d_brin` immediately before the selected block `qp_columns` HFBdiag call. Build `make -C code/src all USE_GPU=1 -B` passed with existing CUDA unused-variable warnings; no Cr50 smoke was rerun because the change is gated to the blocking/WEL selected-HFBdiag opt-in. Guarded Cr51 remains CPU-owned and row-clean (`106/106`, energy diff `0`, final/component clean, `9.6 s`, H2D/D2H `0.000/0.000 MiB`). The opt-in remains rejected and is not physics/residency evidence (`error_marker_seen`, `80/106`, first diff `1B`, tail `20B` plus `iter_fail=403 exceeds iter_fail_max=400`, energy diff `+10.014541`, partial final/component max diff `7.795e+01`, `17.8 s` versus CPU `9.2 s`, no `HFB101_DENSIT_FATAL`, no NaN marker). The new audited transfer fires (`H2D:hfb101.block_brin_selected_hfbdiag_sync:4.441 MiB/109x`), but selected metadata and field state remain on the rejected trajectory: first blocked opt-in still selects neutron `block=4 state=12` and keeps `k0_n=12`, `k1_n=77`, `kpwi_n=1601`, `kqp_n=77`, local reconstructed base `39.436371419686765`; guarded selects `block=4 state=2` with `k0_n=2`, `k1_n=67`, `kpwi_n=1441`, `kqp_n=67`, local base `114.34105593856724`. This rejects stale device `brin` at selected-HFBdiag entry as the active repair and narrows the next blocker one step earlier: the host/WEL selected-QP state and `brin`/history trajectory are already different before the selected device HFBdiag call. Do not count the added H2D bridge as residency, and do not return to RK/AK arithmetic, geometry upload, active mapping, density normalization, Broyden/`si`, broad D2H, or preserve/upload probes unless this selected-QP trajectory evidence is contradicted.

- [x] Port candidate scoring and overlap reductions to GPU or isolate them as final-only boundaries: HFB-16 keeps specific blocking candidate scoring and overlap selection as an intentional CPU-owned final boundary because device HFB/QP sync is gated off for `Any(nkblo_INI /= 0)`.
- [~] Validate selected blocked level, overlap score, and final energy: HFB-12 validates one specific odd-neutron final blocking line, HFB-13 validates one specific odd-proton final blocking line, HFB-16 revalidates the current-source Cr51 odd-neutron final line exactly, and HFB-41 validates one odd-odd specific-blocking final selection. HFB-41 CPU/GPU-audit fallback evidence for `mn52_d1s_n08_blockpn_specific` is `65/65` rows, row status `0`, final observable max diff `0.000e+00`, `ehfb=-566.439397`, H2D/D2H `0.000/0.000 MiB`, selected neutron `block=4 state=1 Eqp=2.34787702 Ovlp=0.68330489 3-[3,2,1]`, and selected proton `block=4 state=1 Eqp=1.14378850 Ovlp=0.51708747 3-[3,2,1]`. This is CPU-owned fallback/final-selection evidence only; automatic odd-neutron/proton and raw candidate score coverage remain pending.
- [x] Confirm no broad qp pullback is introduced by blocking logic for the guarded specific-blocking fallback: HFB-16 Cr51 current-source CPU and GPU-audit fallback both report H2D/D2H `0.000 MiB`.

### Phase 9: Finite-Temperature Gogny

- [x] Add finite-temperature D1S truth-set case: `cr50_d1s_n08_temp_t15`.
- [~] Keep Fermi occupations on device: HFB-15 uploads CPU-computed `fn_T/fp_T` to persistent device buffers and consumes them in the device `rk/ak` build; occupation calculation itself remains CPU-owned.
- [ ] Keep chemical-potential search inputs and particle-number reductions on device.
- [ ] Keep entropy and free-energy terms on device.
- [~] Validate occupations, entropy, free energy, particle numbers, and final energy; HFB-15/HFB-49 keep final energy, entropy, particle numbers, finite-range components, and final observables clean for one case, and localize strict row status `1` to early thermal `rk/ak` trajectory sensitivity. HFB-42 adds a D1S finite-temperature pairing-collapse baseline with zero neutron/proton pairing gaps, zero pairing energy, clean particle numbers, and clean current GPU-audit fallback comparison. HFB-89 refreshes current-source low/moderate evidence and adds strict high-temperature `cr50_d1s_n08_temp_t30_high`: the default high-temperature GPU-audit boundary is row-clean (`30/30`) with final-observable max diff `3.524e-12`, raw `fp_T/fn_T` deltas within `8.327e-15`, derived `E - T*S` delta `0`, and H2D/D2H `10.909/1.180 MiB`. The default-off `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1` probe now uploads CPU-HFB thermal QP state plus the pre-`ALambda` `f_T` snapshot and builds `rk/ak` on device with strict rows `30/30`, final-observable max diff `1.023e-12`, raw `fp_T/fn_T` deltas `<=5.219e-15`, derived `E - T*S` delta `0`, and H2D/D2H `3.865/1.180 MiB`; timing is slower (`3.7 s` vs CPU `3.2 s`) and the broader thermal loop remains CPU-coupled, so this is an opt-in `rk/ak` slice repair rather than speedup, default promotion, or completed thermal-loop residency.
- [x] Check weak-pairing and pairing-collapse stability at finite temperature: HFB-42 adds `ca48_d1s_n08_temp_t05_weakpair`. CPU command `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case ca48_d1s_n08_temp_t05_weakpair --mode cpu-gogny --output-root audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501` finished `status=0`, `ended_without_errors`, in `9.1 s` with `34` rows, `ehfb=-495.609384`, pairing gaps `(0.000000, 0.000000)`, pairing energy `-0.000000`, entropy `(0.433658, 0.131163, 0.564821)`, and H2D/D2H `0.000/0.000 MiB`. Serialized smoke `python tools/gpu_serial_run.py --name hfb42-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb42_cr50_nocoul_smoke_20260501` passed (`status=0`, `ended_without_errors`, `21.5 s`). Serialized GPU audit `python tools/gpu_serial_run.py --name hfb42-ca48-temp-weakpair-gpu-audit -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case ca48_d1s_n08_temp_t05_weakpair --mode gpu-audit --reference-root audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny --output-root audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501` finished `status=0`, `ended_without_errors`, in `9.0 s` with `34/34` rows, row status `0`, identical `ehfb`, GPU shape `sustained`, and H2D/D2H `0.000/0.000 MiB`. `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny/ca48_d1s_n08_temp_t05_weakpair/thoout.dat --run gpu=audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/gpu-audit/ca48_d1s_n08_temp_t05_weakpair/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`. HFB-90 adds a repaired default-off thermal `rk/ak` opt-in probe for the same zero-gap case: `34/34` rows, final-observable max diff `2.615e-12`, raw `fp_T/fn_T` deltas `<=9.437e-16`, free-energy delta `0`, sustained GPU shape, and H2D/D2H `4.354/1.342 MiB`; timing remains slower and top transfers still include brout CPU fallback traffic, so weak-pairing and finite-temperature defaults remain unpromoted.

2026-05-01 HFB-42 review evidence marker: tracked machine-readable evidence is in `metadata/hfb42_weakpair_evidence.json`. Accepted interpretation is **discovery-only baseline coverage plus limited fallback-boundary evidence**, not speedup progress and not finite-temperature default promotion. Evidence paths are `audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny/ca48_d1s_n08_temp_t05_weakpair/summary.tsv`, `audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/gpu-audit/ca48_d1s_n08_temp_t05_weakpair/summary.tsv`, `audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/suite_summary.tsv`, `audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/suite_summary.tsv`, and the CPU/GPU `thoout.dat` files compared by `tools/compare_thoout_observables.py`. The GPU summary records `status=0`, `solver_status=ended_without_errors`, `elapsed_sec=9.0`, `gpu_shape=sustained`, `gpu_min_mem_mib=3031`, `gpu_max_mem_mib=3203`, `transfer_h2d_mib=0.000`, `transfer_d2h_mib=0.000`, `current_rows=34`, `reference_rows=34`, `rows_physics_diff_status=0`, `current_energy=-495.609384`, and `energy_diff=0`. `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/suite_summary.tsv --candidate-summary audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/suite_summary.tsv` reports `ended_without_errors` vs `ended_without_errors`, `9.1 s` vs `9.0 s`, `delta_energy=0`, `rows=34/34`, `candidate_gpu_shape=sustained`, `candidate_active10=88.9`, `candidate_max_mem=3203`, and H2D/D2H `0.000/0.000 MiB`; its `speedup=1.011` is recorded but rejected as speedup evidence because the candidate is a CPU-owned fallback boundary. The final-observable comparator records max CPU-vs-GPU deltas of `0.000e+00` for particle numbers, `delta_pwi`, pairing energy, kinetic energy, spin-orbit energy, finite-range direct, finite-range exchange, finite-range total, finite-range pairing, entropy, and total energy. This evidence closes HFB-42 as a pairing-collapse coverage baseline while leaving real finite-temperature device ownership for follow-up work; HFB-89 below adds the raw occupation and standalone free-energy comparisons.

2026-05-02 HFB-89 finite-temperature residency boundary: tracked machine-readable evidence is in `metadata/hfb89_finite_temperature_boundary.json`, with the raw thermal occupation extractor in `tools/extract_hfbtho_thermal_occupations.py`. Commit `95e53af` adds strict high-temperature `cr50_d1s_n08_temp_t30_high` (`T=3.0 MeV`) and a default-off `HFBTHO_THERMAL_RKAK_DEVICE_BUILD=1` probe; commits `74ab399` and `dc2554b` then localize and repair the thermal `rk/ak` occupation provenance mismatch. The low/moderate evidence remains row-clean and final/component clean for `cr50_d1s_n08_temp_t15` and `ca48_d1s_n08_temp_t05_weakpair`. High-temperature CPU control `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_temp_t30_high --mode cpu-gogny --output-root audit_runs/hfb89_postcommit_high_temp_cpu_20260502` finishes `status=0`, `ended_without_errors`, in `3.2 s`, with `30` rows, `ehfb=-515.114182`, entropy `(11.789649, 10.645669, 22.435319)`, and H2D/D2H `0.000/0.000 MiB`. Required repaired-path smoke `hfb89-ft-snapshot-cr50-smoke` passes (`status=0`, `ended_without_errors`, `18.5 s`). The repaired default-off thermal `rk/ak` device-build audit `hfb89-high-temp-thermal-rkak-ft-snapshot` uploads CPU-HFB thermal QP state plus the pre-`ALambda` `f_T` snapshot and builds `rk/ak` on device; it is row-clean (`30/30`, row status `0`), component/final-observable clean (`overall_max_abs_diff_vs_cpu=1.023e-12`), raw occupation clean (`fp_T/fn_T` deltas `<=5.219e-15`), and derived `E - T*S=-582.420138296` matches CPU exactly at recorded precision, with sustained GPU shape, max memory `2883 MiB`, and H2D/D2H `3.865/1.180 MiB`. Timing remains slower (`3.7 s` vs CPU `3.2 s`, reported speedup `0.865`), so HFB-89 closes raw occupation/free-energy and a row-clean opt-in thermal `rk/ak` slice only; finite-temperature defaults remain CPU-owned and no speedup, default-promotion, or completed thermal-loop residency claim is accepted.

2026-05-01 HFB-52 unblock audit: HFB-42 remains blocked by governance/workflow state, not by missing weak-pairing physics evidence. The smallest representative comparison that can safely unblock the HFB-42 baseline is still the existing `ca48_d1s_n08_temp_t05_weakpair` CPU-vs-GPU-audit pair above; no broader GPU rerun is required. Rechecks for HFB-52: `python -m json.tool metadata/hfb42_weakpair_evidence.json` passes; `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/suite_summary.tsv --candidate-summary audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/suite_summary.tsv` reports CPU/GPU `ended_without_errors`, `9.1 s` vs `9.0 s`, `delta_energy=0`, rows `34/34`, sustained GPU shape, max memory `3203 MiB`, and H2D/D2H `0.000/0.000 MiB`; `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny/ca48_d1s_n08_temp_t05_weakpair/thoout.dat --run gpu=audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/gpu-audit/ca48_d1s_n08_temp_t05_weakpair/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`; and `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'weak-pairing|finite-temperature|Coverage gaps|physics-variant|restart|READ'` reports `physics-variant weak-pairing` and `physics-variant restart` as `ready`, with `Coverage gaps: 3/25` (`READ`, neck/fission, and THO/projection). The current contract references `GOVERNOR_DOCTRINE.md`, but `ls -l WORKFLOW.md GOVERNOR_DOCTRINE.md` reports `GOVERNOR_DOCTRINE.md: No such file or directory`, and `rg --files | rg '(^|/)GOVERNOR_DOCTRINE\.md$|governor|doctrine'` finds no current tree file; `git log --oneline --all -- GOVERNOR_DOCTRINE.md` shows prior history (`99699aa`, `dd742e0`) but the file is absent from the present workspace. HFB-53 is the bounded governance-remediation follow-up to restore/provide the doctrine or adjust the contract. This is not finite-temperature GPU-residency, speedup, or default-promotion evidence.

2026-05-01 HFB-54 evidence capture: the accepted HFB-52 smallest representative comparison was rerun against the existing HFB-42 artifacts, without launching a new GPU campaign. `python -m json.tool metadata/hfb42_weakpair_evidence.json` passes. `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/suite_summary.tsv --candidate-summary audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/suite_summary.tsv` reports CPU/GPU `ended_without_errors`, CPU `9.1 s`, GPU-audit `9.0 s`, `speedup=1.011` rejected as speedup evidence, `delta_energy=0`, rows `34/34`, sustained GPU shape, active10 `88.9`, max memory `3203 MiB`, and H2D/D2H `0.000/0.000 MiB`. `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny/ca48_d1s_n08_temp_t05_weakpair/thoout.dat --run gpu=audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/gpu-audit/ca48_d1s_n08_temp_t05_weakpair/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`, including `0.000e+00` max deltas for requested/unprojected particle numbers, `delta_pwi`, pairing energy, kinetic energy, spin-orbit energy, finite-range direct/exchange/total/pairing, Coulomb components, entropy, and total energy. `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'weak-pairing|finite-temperature|Coverage gaps|physics-variant|restart|READ'` reports weak-pairing, finite-temperature, and restart as `ready`, with `Coverage gaps: 3/25`. This captures CPU-owned finite-temperature pairing-collapse fallback-boundary evidence only; it does not promote finite-temperature GPU residency, speedup, or defaults.

2026-05-01 HFB-55 decision: tracked machine-readable blocked-state evidence is in `metadata/hfb55_blocked_state_decision.json`. HFB-54 consumes the HFB-42 evidence gap and resolves the weak-pairing/pairing-collapse baseline blocker. HFB-42 does not need another baseline rerun or another evidence-completion pass for this case. The remaining HFB-42 blocked-state reason is governance/workflow, tracked separately by HFB-53 for the missing `GOVERNOR_DOCTRINE.md`; keep HFB-42 blocked until that remediation is accepted or governance explicitly evaluates the already-recorded HFB-42/HFB-54 evidence packet. HFB-55 rechecks include `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/suite_summary.tsv --candidate-summary audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/suite_summary.tsv` (`ended_without_errors`, `9.1 s` vs `9.0 s`, rows `34/34`, `delta_energy=0`, sustained GPU shape, max memory `3203 MiB`, H2D/D2H `0.000/0.000 MiB`), `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb42_ca48_temp_weakpair_cpu_20260501/cpu-gogny/ca48_d1s_n08_temp_t05_weakpair/thoout.dat --run gpu=audit_runs/hfb42_ca48_temp_weakpair_gpu_20260501/gpu-audit/ca48_d1s_n08_temp_t05_weakpair/thoout.dat` (`overall_max_abs_diff_vs_cpu=0.000e+00` with zero selected component deltas), and `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'weak-pairing|finite-temperature|Coverage gaps|physics-variant|restart|READ'` (`Coverage gaps: 3/25`). If HFB-42 is reactivated after HFB-53, the validation requirements are limited to confirming a clean workspace, the existing HFB-42/HFB-55 metadata and roadmap evidence, and the accepted HFB-54 commands/results above. No finite-temperature GPU-residency, speedup, or default-promotion claim is made.

### Phase 10: WEL, Restart, and `READ`

- [x] Add scratch-plus-restart truth-set pair: HFB-43 adds `cr50_d1s_n08_restart_scratch` and `cr50_d1s_n08_restart_read`, with the restart case seeded by the scratch case's generated `hfbtho_output.hel` inside the same truth-set campaign.
- [x] Add `READ` or restart-dependent finite-range parameter/state coverage: HFB-43 covers the WEL/restart rehydration path. HFB-57 adds the smallest candidate `READ` force-family truth-set input (`cr50_read_n08_nocoul`) seeded from the Cr50 D1S WEL scratch output, and HFB-61 repairs the CPU baseline crash by rehydrating the built-in Gogny Gaussian constants before post-read finite-range allocation and matrix construction. Current READ GPU-audit behavior remains row-drifting and unpromoted.
- [~] Rehydrate Gogny constants on device after restart/read: HFB-44 keeps the existing post-read `gpu_copy_gogny_constants()` boundary and adds an explicit restart/read device-state invalidation guard before iterations resume. HFB-66 adds a debug-only READ/WEL finite-range shadow harness that copies existing host matrix state to the device without re-entering the unsafe matrix rebuild path. HFB-67 adds a narrower opt-in READ/WEL device-field validation switch, but the tested path is strict-row drifting and remains rejected for promotion. HFB-96 shows the repaired full-loop local-field base and finite-range pack are roundoff-clean under the CPU-authoritative READ seed, while the strict row-tail drift remains. HFB-97 extends the feedback trace and finds density buffers plus `rk/ak` are roundoff-close before local-field construction; the authoritative device `brin` enters `gamdel` already offset from the CPU row trajectory at about `1e-8` in sum and `1e-5` in weighted sum. HFB-98 replaces the stale host QP summaries with a direct default-off device-HFB QP mirror trace and finds the density-relevant sign-invariant device V/U/fT summaries are roundoff-close. HFB-99 then uses the existing Broyden trace over iterations `43-56` and narrows the remaining row-tail blocker to an eight-decimal convergence-scalar print threshold: CPU and device post-update `brin` stay roundoff-close and both mix with Broyden, but iteration `44` has CPU `si=4.41963265984668e-09` versus device `si=5.85738746394782e-09`, changing the printed row from `0.00000000` to `0.00000001`. This is guard/debug/localization evidence, not restart or READ default GPU-residency promotion.
- [~] Rehydrate densities, qp metadata, Broyden state, and finite-range buffers on device: HFB-44 marks cached qp metadata, `rk/ak`, `brin`, density, and mesh readiness stale after WEL/read input, and prevents qp metadata uploads when device HFB ownership is disabled. Real restart rehydration for these arrays remains future work.
- [x] Validate scratch and restarted trajectories converge to the same result: HFB-43 Cr50 D1S CPU scratch/restart final-observable comparison reports `overall_max_abs_diff_vs_cpu_scratch=1.000e-06`, coming from finite-range direct at printed precision, with total energy, finite-range total, finite-range pairing, pairing energy, particle numbers, and main components matching at `0.000e+00`.
- [x] Add stale-device-state guards after every restart/read path: HFB-44 adds `gpu_state_mark_restart_read_dirty('inout_wel')` after successful WEL/read input and gates post-CPU-hfbdiag qp metadata sync on active device-HFB ownership.

2026-05-01 HFB-44 validation: build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb44-cr50-nocoul-smoke-v2 -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb44_cr50_nocoul_smoke_v2_20260501` exits `0`, `ended_without_errors`, elapsed `23.2 s`, `ehfb=-542.724908`, H2D/D2H `0.174/17.815 MiB`. Fresh CPU restart baseline `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_scratch --case cr50_d1s_n08_restart_read --mode cpu-gogny --output-root audit_runs/hfb44_cr50_restart_cpu_20260501` gives scratch `70` rows, restart `30` rows, both `status=0`, `ended_without_errors`, `ehfb=-542.724908`. CPU-seeded WEL-read guard validation `python tools/gpu_serial_run.py --name hfb44-cr50-restart-read-cpu-seed -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_read --mode gpu-audit --reference-root audit_runs/hfb44_cr50_restart_cpu_20260501/cpu-gogny --output-root audit_runs/hfb44_cr50_restart_gpu_cpu_seed_20260501 --keep-existing` exits `0`, `ended_without_errors`, rows `30/30`, row status `0`, `ehfb=-542.724908`, H2D/D2H `0.000/0.000 MiB`, final observable max diff `0.000e+00`, and reads `hfbtho_output.hel`. The same-mode GPU-scratch-seeded pair remains rejected as promotion evidence: `audit_runs/hfb44_cr50_restart_gpu_guard_v2_20260501` has scratch rows `125/70` and restart rows `14/30` despite final-observable max diff `1.000e-06`; this localizes the remaining row trajectory issue to the GPU-scratch seed path, not to WEL-read stale device transfers.

### Phase 11: Final Observables and Post-Processing

- [ ] Identify final-only CPU boundaries that do not affect steady-loop performance.
- [ ] Port or isolate final `hfbdiag(it,1)` behavior.
- [ ] Validate canonical-basis output against CPU.
- [ ] Validate blocking-candidate report output against CPU.
- [ ] Validate projection, collective inertia, localization, and fission-fragment reporting if enabled.
- [ ] Ensure final observables cannot mutate device state needed by subsequent iterations or restarts.

### Phase 12: Production Default Hardening

- [x] GPU finite-range Gogny is default for current eligible D1S cases.
- [x] Large GPU density is default for current eligible cases.
- [x] Large GPU density now has allocation/readiness fallback instead of null-pointer continuation.
- [x] Add a support matrix that states which Gogny variants are default GPU, opt-in GPU, or CPU fallback; the branch-state matrix is documented below and HFB-82 adds the machine-readable promotion ledger in `metadata/gogny_capability_ledger.json`. Several rows still need broader truth-set coverage before promotion decisions are final.
- [ ] Add default-path CI or scripted regression for the core truth set.
- [x] Add one-by-one full-suite command examples to this document.
- [ ] Require all default-GPU promotions to include physics, residency, and performance evidence.
- [ ] Remove or clearly label obsolete experimental switches after replacement paths are stable.

Current branch-state support matrix:

| Variant / path | Current branch behavior | Evidence on this branch | Main remaining blocker |
|---|---|---|---|
| Small even-even D1S Gogny, zero-temperature, unconstrained, no restart, no blocking, `n00 <= 12`, standard no-Coulomb and Coulomb-substitution branches | Default GPU path is promoted for the tested clean branches. GPU HFB, density, `rk/ak`, and GPU Broyden can all stay active when the device-HFB path owns `brin`. | Cr50 no-Coulomb default and GPU-Broyden runs pass; HFB-14 Cr50 `icou=1` and `icou=2` match final observables, with `icou=2` also matching rows. | Keep substitution branches gated by final-observable and row evidence; do not infer Gaussian Coulomb support from substitution evidence. |
| Non-D1S Gogny force families (`D1`, `D1p`, `D1N`, `READ`) | Not promoted for authoritative finite-range GPU fields. The branch routes them through the conservative CPU-owned finite-range fallback unless shadow-debugging is explicitly requested. READ/WEL device finite-range shadowing is debug-only behind `HFBTHO_GOGNY_READ_WEL_SHADOW=1`; READ/WEL device-field ownership is an explicit validation-only opt-in behind `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1` and is not row-clean. READ/WEL device Broyden feedback is also an explicit validation-only opt-in behind `HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1`. HFB-71 adds a default-off upstream trace, `HFBTHO_READ_WEL_UPSTREAM_TRACE=1`, for localization only; HFB-72 adds a default-off feedback-input trace, `HFBTHO_READ_WEL_FEEDBACK_TRACE=1`, for localization only; HFB-73/HFB-76 extend the existing default-off `HFBTHO_READ_WEL_BROYDEN_TRACE=1` window with CPU/GPU feedback-history summaries for localization only. HFB-76 adds default-off `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NORM=1` for validation-only host-BLAS normalization testing. HFB-78 adds default-off `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1` for validation-only host BLAS/LAPACK Broyden numerics testing. HFB-79 adds default-off `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1` for validation-only HFB/density/field/pack/Broyden loop probing; the packed prototype is rejected. HFB-95/HFB-96 extend `HFBTHO_READ_WEL_UPSTREAM_TRACE=1` with default-off local-field base, host local-field shadow, and isolated finite-range packed-increment summaries; HFB-97/HFB-98 extend `HFBTHO_READ_WEL_FEEDBACK_TRACE=1` with density-family, `rk/ak`, and direct device-HFB QP mirror summaries before local-field/density construction. | HFB-8 Cr50 D1 CPU baseline `6.1 s`, guarded GPU audit `5.7 s`, `energy_diff=0`, `24/24` rows, final observable max diff `2.615e-12`. HFB-9 Cr50 D1p CPU baseline `5.1 s`, guarded GPU audit `5.2 s`, `energy_diff=0`, `24/24` rows, final observable max diff `1.558e-11`. HFB-10 Cr50 D1N CPU baseline `5.9 s`, guarded GPU audit `5.9 s`, `energy_diff=0`, `26/26` rows, final observable max diff `9.550e-12`. HFB-61 Cr50 READ CPU baseline now passes (`58` rows, `ehfb=-542.511204`); HFB-63 localizes normal scratch-plus-READ GPU-audit row drift to GPU-generated scratch WEL seed provenance; HFB-64 makes READ validation use the CPU-authoritative reference WEL seed and gets row-clean READ evidence (`58/58`, final observable max diff `0.000e+00`, H2D/D2H `0.000/0.000 MiB`) while remaining host-field fallback. HFB-66 adds a debug-only READ/WEL finite-range shadow harness that is row-clean (`58/58`), final-observable clean (`0.000e+00`), and field/pack shadow-clean at roundoff (`gamma_g_dir` max `7.105e-13`, `brout_after_gogny` max `7.034e-13`), but still reports CPU-owned runtime fields/pack and no speedup (`6.0 s` vs CPU `4.6 s`). HFB-67/HFB-68 opt-in device-field validation is final-observable clean (`overall_max_abs_diff_vs_cpu=2.128e-09`, selected finite-range/Coulomb/energy deltas `0.000e+00`) but strict-row drifting (`56/58`, row status `1`), slower than CPU (`5.6 s` vs `4.6 s`), and CPU-coupled through `pack_fallback=yes`, `gamdel.brout_cpu_fallback_mix`, and `broyden=cpu`. HFB-68 shadow control excludes the `rk/ak` bridge and raw finite-range field/pack math as the row-drift source: row-clean `58/58`, `rkak=device`, field/pack shadow max deltas at row 44 no larger than `3.695e-13` for `gamma_g_dir` and `3.624e-13` for `brout_after_gogny`. HFB-70 replaces the steady `gamdel.brout_cpu_fallback_mix` with device Broyden plus `gamdel.read_wel_device_broyden_brin`, but remains strict-row drifting (`56/58`) and slower than CPU (`5.5 s` vs `4.6 s`) despite component-clean final observables. HFB-71 traces the HFB-70-style path and finds same-iteration CPU/GPU field-pack max deltas no larger than `4.334e-13` for `brout_after_gogny`, while device pre-Broyden residual norms at `43/44/45` are `8.933e-09`, `3.586e-08`, and `6.978e-08`, already offset from CPU-authoritative `1.166e-08`, `2.680e-08`, and `6.385e-08`. HFB-72 traces the HFB-70/HFB-71-style path and finds the first non-roundoff CPU-vs-device input-trajectory offset in `brin` before field evaluation at iteration `43` (`sum` delta `-1.880e-08`, weighted-sum delta `-2.520e-05`), while device-internal host/device `brin`, `rk`, and `ak` copies match exactly at trace points and mesh density buffers are host-owned. HFB-73 traces CPU/GPU Broyden feedback history at iterations `41-45` and finds the CPU/device histories already offset by iteration `41`: post-update `brin` sum delta `-1.160e-08`, active `dv` history sum delta `12.247`, beta-inverse sum delta `-130.300`, with matching `B` mix labels and `ipos/inext=5/6`; by iteration `43`, post-update `brin` sum delta is `-1.680e-08`, active `df/dv` history sum deltas are `6.382`/`17.044`, and beta-inverse sum delta is `-758.714`. HFB-74 extends the trace to iterations `1-41` and finds the first material feedback-history growth around iteration `15` in normalized `dv` history update (weighted-sum delta `1.042e-02`) before post-update `brin` diverges by iteration `17` (sum delta `-3.060e-08`, weighted-sum delta `-4.140e-05`). HFB-75 localizes the immediate arithmetic split before beta/work/curvature dominates; HFB-76 tests host-BLAS normalization and rejects DNRM2/DSCAL alone as a sufficient fix because the opt-in remains strict-row drifting (`56/58`) and iteration-15 pre-normalization differences are amplified by the large normalization factor. HFB-78 tests a host BLAS/LAPACK Broyden numerics bridge and also rejects it as sufficient: the opt-in still drifts (`56/58`, row status `1`), final observables stay component-clean (`overall_max_abs_diff_vs_cpu=2.128e-09`), and the iteration-17 post-update brin weighted-sum delta remains `3.337e-04`. HFB-79 partial full-loop probing removes the steady `expect_fr.rk/ak` H2D and device-Broyden `brin` D2H feedback but remains strict-row drifting (`56/58`) while `pack_fallback=yes`; the packed full-loop prototype reaches `pack_fallback=no` but is physics-wrong (`ehfb=5320.372906`, `energy_diff=5862.88411`, rows `30/58`, final-observable max diff `1.278e+04`). HFB-80 preserves the device-owned `d_brout` local-field base and repairs the packed-loop component failure but not strict rows. HFB-95 shows current-source repaired full-loop rows still fail (`56/58`) while final observables/components stay clean (`overall_max_abs_diff_vs_cpu=1.767e-10`) and the isolated finite-range packed increment is roundoff-clean (`max_abs=6.821e-13`); HFB-96 recomputes the CPU local-field pack as a host shadow and shows the local-field base itself is also roundoff-clean (`brout_base_before_pack` max `4.263e-13`, `brout_after_gogny` max `6.395e-13`, device-pre-Broyden host delta max `6.395e-13`) while rows still drift (`56/58`) and timing remains slower (`15.4 s` vs CPU `4.6 s`). HFB-97 traces HFB/density feedback before local-field construction in the repaired full loop: default READ remains row-clean CPU-owned (`58/58`, H2D/D2H `0.000/0.000 MiB`); the opt-in remains strict-row drifting (`56/58`, first visible `44B` residual `0.00000000 -> 0.00000001`) while final observables/components stay clean (`overall_max_abs_diff_vs_cpu=1.880e-08`, selected finite-range and total-energy deltas `0.000e+00`); density buffers and `rk/ak` are roundoff-close, with `ro` max weighted-sum delta `1.134e-07`, `rk` max weighted-sum delta `6.199e-06`, and `ak` max weighted-sum delta `4.023e-07`, while authoritative device `brin` vs CPU `brin` at iteration `43` differs by sum `-1.780e-08` and weighted sum `-2.390e-05`. HFB-98 adds a direct device-HFB QP mirror trace: default READ remains row-clean CPU-owned (`58/58`, H2D/D2H `0.000/0.000 MiB`), while the opt-in still drifts (`56/58`, first visible `44B` residual `0.00000000 -> 0.00000001`) and is slower (`15.1 s` vs CPU `4.6 s`, H2D/D2H `0.496/16.186 MiB`). Final observables/components stay clean (`overall_max_abs_diff_vs_cpu=1.861e-08`, selected finite-range/Coulomb/total-energy deltas `0.000e+00`). Host QP arrays are marked non-authoritative in the device path; direct device sign-invariant V/U summaries are roundoff-close to CPU, with worst recorded weighted-sum deltas `1.105e-06` for `RVqpP_sq`, `1.104e-06` for `RUqpP_sq`, and `5.450e-08` for `RVUqpP`; device `f_T` matches zero exactly. The rejected unguarded D1 GPU audit differed by `-78.012866` MeV. | READ/restart-dependent force content now has CPU baseline, row-clean validation coverage, and a safe debug shadow harness through an explicit CPU-authoritative seed policy. HFB-71 rejects same-input device finite-range field construction and packing as the row-drift source; HFB-72 rejects stale device copies of `brin`/`rk`/`ak`/density as the row-drift source; HFB-73 localizes the remaining blocker to accumulated device-Broyden feedback history before the iteration-43 field input, not to a Broyden branch flip or final component error; HFB-74/HFB-75 narrow that feedback-history split to normalized Broyden history-update arithmetic around iteration `15`; HFB-76 rejects CPU-compatible normalization alone; HFB-77 makes stale saved-history ordering unlikely; HFB-78 rejects CPU-compatible Broyden arithmetic alone; HFB-79 rejects the packed full-device-loop prototype because READ/WEL residual-pack/local-field ownership is not physics-clean; HFB-95 excludes isolated finite-range field/pack arithmetic after the HFB-80 brout-base repair; HFB-96 excludes the same-iteration device local-field base and post-pack Broyden handoff; HFB-97 excludes density-buffer and `rk/ak` production as the strict row-tail source; HFB-98 excludes stale host QP mirrors and density-relevant device-HFB V/U/fT feedback as the strict row-tail source. READ field/pack/Broyden promotion remains blocked on the authoritative device `brin` trajectory reaching local-field construction with a strict-row-visible roundoff offset. |
| Small even-even Coulomb-Gaussian (`icou < 0`), zero-temperature, unconstrained, no restart | Pb208 `icou=-4` and Cr50 `icou=-5` have clean row plus component evidence on GPU-owned Gaussian paths. Cr50 `icou=-3,-2,-1` are repaired at final-observable/component level but are conservative CPU-owned fallback branches unless shadow-debugged. | Pb208 `n00=12`, `icou=-4` Coulomb-Gaussian case matches CPU and GPU-Broyden references. HFB-50 repairs the Cr50 `icou=-5,-3,-2,-1` CUDA Gaussian Coulomb direct/exchange/pairing omission. Closure evidence: `audit_runs/hfb50_cpufallback3_negative_icou_20260501` gives `icou=-5` rows `29/29`, row status `0`, H2D/D2H `0.165/7.877 MiB`; `icou=-3` fallback rows `32/32`, row status `0`, H2D/D2H `2.567/0.000 MiB`; `icou=-2/-1` compare row-clean against fresh current-source CPU controls (`44/44` and `36/36`) after the HFB-14 archived row counts were shown stale. | Do not extend default-promotion claims beyond accepted Pb208 `icou=-4` and branch-local Cr50 `icou=-5`. Any future GPU-resident `icou=-3,-2,-1` work must re-enable those branches only behind a new row/component/timing gate. |
| CPU-owned Gogny fallback with synchronization traffic | Physics ownership remains on the CPU for guarded fallback branches, but some cases still use GPU H2D/D2H synchronization to keep the unified solver state coherent. This must be reported as CPU-owned physics with synchronization traffic, not as zero-GPU fallback or GPU residency evidence. | HFB-50 `icou=-3` shows row-clean CPU-owned fallback with H2D traffic; finite-range CPU mixing still uploads `brin` after CPU Broyden. | Separate physics-fallback labels from residency/performance labels in all reports; remove synchronization bridges only when the surrounding Broyden/density/field ownership is fully device-resident. |
| Large even-even Gogny, zero-temperature, unconstrained, no restart, no blocking, `n00 > 12`, `icou = 0` | Stable conservative campaign path is `gpu-large-device-audit`; faster resident paths remain opt-in, including combined `large-expect + large-field`, guarded `mirror_none`, and stream4 variants. | Sn120 stable baseline `399.9 s`; combined fast reproductions `391.8 s` and `383.7 s`; run_000014-style large D1S reproduction `403.3 s`; stream4+combined repeats `350.1 s`, `356.0 s`, and `350.8 s`; guarded `mirror_none` has Sn120 `411.9 s`, independent Zr100 `239.9 s`, and HFB-86 queue-balanced repeats Zr100 `177.7 s` and Sn120 `317.7 s`; independent CPU-authoritative Zr100 sequence `591.9 s -> 258.3 s -> 195.3 s -> 202.8 s -> 198.6 s`, with latest GPU profiles at strict row status `0` and final energy agreement at about `1.0e-6`. | Broaden force/nucleus coverage beyond D1S no-Coulomb, then decide default-promotion policy for the still-gated large local-field/stream4/mirror-none switches. HFB-86 shows `mirror_none` is branch-stable and component-clean for tested large no-Coulomb controls, but it remains opt-in pending strict Sn120 row-policy refresh and remaining brout/brin bridge removal. |
| Large even-even Gogny with experimental stream4 HFB eigensolver (`HFBTHO_HFBDIAG_BATCH_STREAMS=4`) | Experimental opt-in acceleration layered on top of the stable large path or the fast combined path. Not yet promoted default. The queue-all HFB submission variant is separately opt-in through `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1`; the greedy stream-balanced variant adds `HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1`; the scalar-copy `alast` selector is separately opt-in through `HFBTHO_LAST_BOUND_DEVICE_SELECT=1`. | Sn120 official repeat `391.5 s`, manual full Sn120 `353.7 s`, stream4+combined Sn120 runs `350.1 s` and `356.0 s`, queue-all Sn120 `357.7 s`, balanced queue-all Sn120 `330.1 s`, guarded stream4+`mirror_none` Sn120 `368.0 s`, HFB-86 balanced guarded `mirror_none` Sn120 `317.7 s` versus same-build `ro`-only `318.2 s`, stream4 stable `run_000014` `383.4 s`, stream4+combined `run_000014` `350.8 s`, independent Zr100 stream4+combined `195.3 s`, `202.8 s`, `198.6 s`, queue-all Zr100 `200.4 s`, balanced queue-all Zr100 `186.5 s`, HFB-86 balanced guarded `mirror_none` Zr100 `177.7 s` versus same-build `ro`-only `179.7 s`, scalar-copy `alast` Zr100 `207.7 s`, and guarded stream4+`mirror_none` Zr100 `204.6 s`, all with strict CPU or branch-stable row agreement; Pb208 and Dy152 adjacent-branch checks stayed physics-clean. | CPU-authoritative independent large-case evidence is now present and the balanced queue-all path remains the practical opt-in baseline. HFB-86 shows `mirror_none` now composes with queue balancing and removes the steady `densit.ro` mirror, but default promotion still needs a strict Sn120 row-policy/current-reference refresh and a decision on remaining brout/brin bridge ownership. |
| Constrained Gogny (`numberCons > 0`) | Gogny GPU field path is explicitly disabled and the branch falls back cleanly to CPU-owned constraint handling. Large combined path is ineligible. | Dy152 constrained run with combined env falls back cleanly and matches the prior reference exactly. | Constraint-value trajectory comparison and explicit support for device-owned constrained traces if we want more than clean fallback. |
| Restart / WEL read (`wel_file_read_attempted`) | Gogny GPU path is explicitly disabled; current expectation is CPU fallback with stale-device guards. | Guard is present in `hfbtho_gogny.f90`, `densit`, `hfbdiag`, and large-field gates. HFB-43 adds Cr50 D1S scratch/restart truth-set coverage. HFB-44 adds an explicit WEL/read device-state invalidation guard and blocks post-CPU-hfbdiag qp metadata uploads unless device-HFB ownership is active. Fresh HFB-44 CPU baseline gives scratch `70` rows and WEL-read restart `30` rows. CPU-seeded WEL-read GPU audit matches current CPU rows `30/30`, final observables at `0.000e+00`, `ehfb=-542.724908`, and H2D/D2H `0.000/0.000 MiB`; same-mode GPU-scratch-seeded restart remains a rejected row-trajectory path (`14/30` rows) despite final-observable max diff `1.000e-06`. | Restart coverage is baseline/fallback/guard evidence only. The accepted HFB-44 path fails safely by keeping restart CPU-owned and transfer-free when seeded from CPU-authoritative state; it does not promote restart GPU residency or speedup. Add real device rehydration for Gogny constants, densities, qp metadata, Broyden state, and finite-range buffers before any restart GPU-residency promotion. |
| Odd-A / odd-odd blocking (`Any(nkblo_INI /= 0)`) | Not promoted. Specific blocking has a conservative CPU-owned finite-range fallback. HFB-91 now has an explicit unsafe opt-in that can make the WEL-backed selected-QP phase device-owned, but that opt-in is rejected and defaults remain CPU-owned. No GPU-resident blocking path is accepted yet. | HFB-12/HFB-13/HFB-41 cover specific odd-neutron, odd-proton, and odd-odd CPU-owned fallback baselines with matching selected states, rows, final observables, and zero transfer. HFB-100 commit `c3f6718` fail-closes the known unsafe path by default. HFB-91 unsafe opt-in `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_UNSAFE=1` reaches device-owned selected-QP blocking (`use_device=T`, `qp_sync=T`, `block_ready=T`, `score_active=T`, H2D/D2H `5.622/12.181 MiB`) and keeps final/component physics clean, but strict rows fail (`200/106`), timing is slower (`49.6 s` versus CPU `9.2 s`), and the rho-rho weighted density-moment packed-index-1 delta reappears (`rhorho=1.381e-08`). HFB-91 point tracing narrows that delta to raw density feedback at `ihli=81`: basis weights match exactly, while unsafe-minus-CPU `ro_p=1.368e-11`, `rho0=1.324e-11`, and `rho1=-1.412e-11`. The density producer trace shows `densit()` final `ro(81,1:2)` exactly equals the later rho-rho point inputs. The QP density-normalization trace shows the final `ro(81,p)` mismatch is normalization amplification (`raw_ro_p=-1.304e-12`, `norm_s_p=-4.217e-09`, `piu_p=+3.514e-10`), and the high-precision QP norm bridge trace in `metadata/hfb91_qp_norm_bridge_trace.json` shows this is not a direct proton QP D2H/post-transfer bridge problem: `[BLOCK_QP_NORM_BRIDGE]` emits zero proton-block records, while `[BLOCK_QP_NORM_CPU_INPUT]` records CPU proton-block `U^2/V^2` deltas of about `+5e-10/-5e-10` after the unsafe neutron device-owned selected-QP feedback. HFB-91 brin restore probing in `metadata/hfb91_brin_proton_restore_probe.json` proves partial shared-`brin` causality by zeroing proton post-Broyden p-h deltas and improving the rejected unsafe path to `127/106` rows, `27.6 s`, and H2D/D2H `2.648/6.426 MiB`, but it still fails strict rows, remains slower than CPU, and leaves the iteration-41 rho-rho point unsafe-like. HFB-91 pre-Broyden probing in `metadata/hfb91_pre_broyden_brin_probe.json` zeroes the targeted proton p-h CPU-Broyden input residual for `ib=2,4,6,8`, but is also rejected (`140/106`, `31.3 s`, H2D/D2H `3.178/7.451 MiB`) and leaves the iteration-41 rho-rho point nonzero (`ro_p` delta `+9.128e-12`, aggregate `rhorho` delta `+9.617e-09`). HFB-91 device-density shadow probing in `metadata/hfb91_device_density_shadow_probe.json` rejects the current unsafe path as a consistently device-owned blocking density/normalization producer: the unsafe rerun is still `200/106` and slower (`47.0 s` versus CPU `9.2 s`, H2D/D2H `5.622/13.937 MiB`), the selected neutron device density/normalization shadow matches host, but the persistent device QP buffers carry no proton density/normalization contribution (`device_raw_p=0`, `device_norm_s_p=0`, `device_piu_p=0`, `device_final_p=0`) while host `densit()` still consumes CPU proton QP columns. HFB-91 proton QP sync probing in `metadata/hfb91_proton_qp_device_density_probe.json` adds default-off `HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_PROTON_QP_SYNC=1` and proves the missing proton device shadow can be populated: at iteration 41 host/device `raw_ro_p`, `norm_s_p`, `piu_p`, and final `ro_p` match at roundoff, rho-rho point delta is `-8.882e-16`, and aggregate delta is `0`. The unsafe run remains rejected (`200/106`, `48.8 s` versus CPU `9.2 s`, H2D/D2H `11.195/13.937 MiB`), so missing proton density shadow is no longer the active blocker; the remaining issue is earlier shared-feedback ownership or a real device-owned proton HFB/QP producer. | Add automatic odd-neutron and automatic odd-proton cases only after resolving the earlier shared-feedback ownership into CPU proton HFBdiag/QP generation or adding a consistently device-owned proton HFB/QP producer; the proton density shadow is now populated but remains a CPU-generated mirror, and mixed CPU restore probes remain rejected. |
| Finite temperature (`switch_on_temperature`) | Not promoted. HFB-15 accepts a bounded device-`rk/ak` step for the small D1S finite-temperature case: CPU `hfbdiag` still computes occupations, but `fn_T/fp_T` are uploaded and consumed by the device `rk/ak` builder. HFB-89/HFB-90 show repaired default-off thermal `rk/ak` device-build probes for high-temperature and pairing-collapse representatives; HFB, Broyden, entropy/free-energy reductions, particle-number feedback, and density feedback remain CPU-coupled. | HFB-15 Cr50 D1S `T=1.5 MeV` GPU audit `4.3 s`, `energy_diff=0`, `31/31` rows with strict row-diff status `1`, entropy matches at printed precision, final observable max diff `4.133e-10`, H2D `3.987 MiB`, D2H `1.220 MiB`; HFB-42 Ca48 D1S `T=0.5 MeV` pairing-collapse fallback comparison is row-clean (`34/34`), final-observable clean (`0.000e+00`), with gaps `(0.000000, 0.000000)`, pairing energy `-0.000000`, entropy `(0.433658, 0.131163, 0.564821)`, and H2D/D2H `0.000/0.000 MiB`. HFB-89 high-temperature opt-in thermal `rk/ak` repair is row-clean (`30/30`), final-observable max diff `1.023e-12`, raw `fp_T/fn_T` deltas `<=5.219e-15`, derived `E - T*S` delta `0`, H2D/D2H `3.865/1.180 MiB`; HFB-90 Ca48 pairing-collapse opt-in is row-clean (`34/34`), final-observable max diff `2.615e-12`, raw `fp_T/fn_T` deltas `<=9.437e-16`, derived `E - T*S` delta `0`, H2D/D2H `4.354/1.342 MiB`. Both opt-ins are slower than CPU and still show CPU fallback/feedback boundaries. | Keep finite-temperature and weak-pairing defaults CPU-owned. Treat repaired thermal `rk/ak` slices as opt-in promotion-gate evidence only; next work must remove or explicitly gate remaining CPU fallback boundaries and validate another near-collapse case before any weak-pairing/default promotion. |
| Large fast combined path extras: pairing regularization / TMR pairing | Not eligible for the current large local-field fast path even if the case is otherwise large-even-even/no-Coulomb. | Code gate requires `.Not. pairing_regularization` and `use_TMR_pairing == 0` before `ro`-only density mirrors are allowed. | Decide whether to extend the large local-field implementation to these pairing variants or keep them on the stable large path. |

### 2026-04-30 HFB-5 Residency Audit Summary

This is discovery and promotion-gate evidence for the current branch state, not GPU-residency evidence, not a speedup claim, and not a default-promotion decision. Cheap coverage query: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny` exited `0` and reported `Coverage gaps: 6/25`, equivalent to `19/25` covered Gogny targets. The uncovered targets are `READ`, neck/fission, odd-odd, restart, weak-pairing, and THO/projection.

2026-05-01 HFB-41 update: after adding the Mn52 D1S odd-odd specific-blocking baseline, rerunning `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'odd-odd|Coverage gaps|physics-variant'` reports `physics-variant odd-odd` as `ready` and `Coverage gaps: 5/25`. The remaining missing targets are `READ`, neck/fission, restart, weak-pairing, and THO/projection. This updates validation coverage only; it does not change the no-promotion policy for GPU-resident blocking.

2026-05-01 HFB-42 update: after adding the Ca48 D1S finite-temperature pairing-collapse baseline, rerunning `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'weak-pairing|finite-temperature|Coverage gaps|physics-variant'` reports `physics-variant weak-pairing` as `ready` and `Coverage gaps: 4/25`. The remaining missing targets are `READ`, neck/fission, restart, and THO/projection. This updates validation coverage only; it does not change the no-promotion policy for finite-temperature GPU defaults.

2026-05-01 HFB-43 update: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'READ|restart|Coverage gaps|physics-variant'` reports `physics-variant restart` as `ready` through `cr50_d1s_n08_restart_read` and `Coverage gaps: 3/25`. The remaining missing targets are `READ`, neck/fission, and THO/projection. This updates validation coverage and restart fallback knowledge only; it does not promote restart/WEL GPU residency or default behavior.

2026-05-01 HFB-56 selection: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny` exits `0` and reports `Coverage gaps: 3/25`; `force-family READ` is `missing_case`, `physics-variant neck-fission` is `missing_case`, and `physics-variant tho-projection` is `missing_case`, while weak-pairing and restart are already `ready`. HFB-56 creates HFB-57 (`Add READ force-family Gogny baseline`) in Backlog under Phase 10 as the single next non-HFB-42-dependent Gogny residency task, because `READ` is the narrowest remaining force-family coverage gap and directly precedes any restart/read-dependent GPU-residency work. Neck/fission and THO/projection remain valid future gaps but require broader input construction. This is governance/discovery selection evidence only; it is not GPU-residency evidence, not speedup evidence, and not default-promotion evidence.

2026-05-01 HFB-58 activation check: HFB-57 was already present as the HFB-56-selected READ force-family baseline issue, so no duplicate READ baseline issue was created. HFB-58 rechecked `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny`, again reporting `Coverage gaps: 3/25` with `force-family READ`, neck/fission, and THO/projection still missing, and activated HFB-57 from Backlog to Ready. This is issue-flow evidence only; it does not add a READ baseline, run a GPU validation, claim speedup, or promote READ/non-D1S Gogny GPU residency.

2026-05-01 HFB-59 repair: HFB-57 existed and was already `Ready`, but it had no labels, so label-filtered candidate selection could miss it. HFB-59 repaired the Linear metadata by keeping HFB-57 in `Ready` and adding `discovery`, `validation`, `gogny`, `gpu-local-required`, `serial-only`, `blocked-by-baseline`, `force-family`, and `phase-10`; no duplicate READ issue was created. The same coverage command still reports `Coverage gaps: 3/25`, with `force-family READ`, neck/fission, and THO/projection missing. This is Linear issue-flow repair evidence only; it is not a READ baseline, GPU validation, speedup claim, or default-promotion decision.

2026-05-01 HFB-60 repair: HFB-57 was `Ready` and labeled after HFB-59, but it was still missing Linear project membership and the Phase 10 project milestone, unlike comparable seeded Phase 10 issues such as HFB-43. HFB-60 repaired HFB-57 by attaching it to project `HFBTHO GPU Residency` and milestone `Phase 10 - WEL, Restart, and READ` while leaving it `Ready`, keeping the READ baseline labels, and preserving priority `0` like existing seed issues. The coverage command still reports `Coverage gaps: 3/25` with `READ`, neck/fission, and THO/projection missing. This is Linear candidate-visibility repair evidence only; it is not a READ baseline, GPU validation, speedup claim, or default-promotion decision.

2026-05-01 HFB-57 READ baseline attempt: the branch now has a minimal `functional='READ'` candidate input, `data/hfbtho_NAMELIST_Cr50_N08_gogny_read.dat`, and manifest case `cr50_read_n08_nocoul`, seeded from `cr50_d1s_n08_restart_scratch`. `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'READ|Coverage gaps|force-family'` reports `force-family READ` as `missing_reference` through `cr50_read_n08_nocoul` and still reports `Coverage gaps: 3/25`. CPU baseline command `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_scratch --case cr50_read_n08_nocoul --mode cpu-gogny --output-root audit_runs/hfb57_cr50_read_cpu_20260501` gives a clean seed case (`status=0`, `ended_without_errors`, elapsed `22.5 s`, `ehfb=-542.724908`) but the READ case fails (`status=-11`, `ended_marker_missing`, elapsed `4.6 s`, no rows, no energy) after successfully copying `hfbtho_output.hel`. The READ output reaches `Reading from wel_file: hfbtho_output.hel`, then `stderr.log` backtraces through `__hfbtho_gogny_MOD_gogny_matrix_elements.part.0`, `gamdel_gogny`, and `gamdel`. HFB-61 records the repair path. No GPU smoke/audit was run because the CPU-authoritative READ baseline does not yet exist; no READ/non-D1S GPU residency, speedup, or default-promotion claim is made.

2026-05-01 HFB-61 repair: tracked machine-readable evidence is in `metadata/hfb61_read_repair_evidence.json`, including explicit governance acceptance booleans for crash repair, CPU-authoritative baseline coverage, rejected row-clean GPU behavior, no speedup evidence, and no default promotion. The crash was localized to missing post-WEL rehydration of live built-in Gogny Gaussian constants before the `READ` finite-range allocation/matrix build; `code/src/hfbtho_solver.f90` now rebuilds those constants from the WEL-loaded force name before `realloc()`. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings. CPU baseline command `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_scratch --case cr50_read_n08_nocoul --mode cpu-gogny --output-root audit_runs/hfb61_cr50_read_cpu_20260501` now gives seed `status=0`, `ended_without_errors`, elapsed `23.3 s`, `ehfb=-542.724908`, rows `86`, and READ `status=0`, `ended_without_errors`, elapsed `4.6 s`, `ehfb=-542.511204`, rows `58`, H2D/D2H `0.000/0.000 MiB`. Required serialized smoke `python tools/gpu_serial_run.py --name hfb61-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb61_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, elapsed `12.5 s`, `ehfb=-542.724908`, H2D/D2H `0.170/13.787 MiB`). Serialized READ GPU audit `python tools/gpu_serial_run.py --name hfb61-cr50-read-gpu-audit -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_scratch --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb61_cr50_read_gpu_20260501` completes but is row-drifting: scratch `91/86`, READ `56/58`, row status `1`; READ final energy matches at `-542.511204`, GPU shape `tiny_bursts`, max memory `3332 MiB`, H2D/D2H `0.000/0.000 MiB`. Final-observable comparison `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run gpu=audit_runs/hfb61_cr50_read_gpu_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=5.529e-09`, with zero deltas for requested/unprojected particles, pairing energy, finite-range direct/exchange/total/pairing, Coulomb total, and total energy. `cr50_read_n08_nocoul` is now added to `tools/gogny_reference_catalog.json` as CPU-authoritative READ baseline coverage. This repairs READ baseline coverage only; the row-drifting GPU audit is rejected as READ GPU-residency, speedup, or default-promotion evidence.

2026-05-01 HFB-63 localization: tracked machine-readable evidence is in `metadata/hfb63_read_row_drift_localization.json`. After rebuilding with `make -C code/src all USE_GPU=1 -B` (success, existing CUDA unused-variable warnings only), the serialized smoke `python tools/gpu_serial_run.py --name hfb63-rebuilt-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb63_rebuilt_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.6 s`, `ehfb=-542.724908`, H2D/D2H `0.173/16.741 MiB`). Reproducing the normal scratch-plus-READ GPU audit with the rebuilt executable, `python tools/gpu_serial_run.py --name hfb63-rebuilt-read-gpu-repro -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_d1s_n08_restart_scratch --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb63_rebuilt_read_gpu_repro_20260501`, keeps final observables clean but row-drifting: scratch `63/86`, READ `50/58`, both with `energy_diff=0`; READ final-observable comparison reports `overall_max_abs_diff_vs_cpu=3.253e-09`. The GPU-generated scratch WEL seed SHA is `3d7acc845b082e76ab333b5b9d956f8503062e791fe0ab4a93c3d33bf9d59791`, different from the CPU scratch seed SHA `cda66db8d28e2a11e56e37e107725e6e6a66062a7a63f51940bebe7fca1da5e0`. A READ-only GPU audit seeded from the CPU scratch WEL, `python tools/gpu_serial_run.py --name hfb63-rebuilt-read-cpu-seed-gpu-audit -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb63_rebuilt_read_cpu_seed_gpu_20260501 --keep-existing`, is row-clean (`58/58`, row status `0`), final-observable identical (`overall_max_abs_diff_vs_cpu=0.000e+00`), and has H2D/D2H `0.000/0.000 MiB`. Both READ controls trace `field_path=host`, `rkak=host`, `density=host`, `fields=host`, and `broyden=cpu`, so the drift is localized to upstream scratch/restart WEL seed provenance and validation chaining, not to READ final component physics or a READ device finite-range field path. READ remains CPU-owned fallback/non-promotion evidence; the repair target is a row-clean restart seed producer or an explicit CPU-authoritative seed policy before any READ GPU-residency promotion.

2026-05-01 HFB-64 seed policy: tracked machine-readable evidence is in `metadata/hfb64_read_seed_policy_evidence.json`. The accepted resolution is an explicit CPU-authoritative seed policy for READ validation, not a repair of the GPU-generated scratch seed trajectory. `tools/gogny_truth_set.py` now supports manifest-controlled `seed_from_reference_root`, and only `cr50_read_n08_nocoul` opts in. This makes the runner copy `cr50_d1s_n08_restart_scratch/hfbtho_output.hel` from `--reference-root` instead of the same-mode GPU scratch output when validating READ. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; serialized smoke `python tools/gpu_serial_run.py --name hfb64-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb64_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `26.0 s`, `ehfb=-542.724909`, H2D/D2H `0.181/24.529 MiB`). The smallest READ validation, `python tools/gpu_serial_run.py --name hfb64-read-reference-seed-gpu-audit -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb64_read_reference_seed_gpu_20260501`, now reports `restart_seed_policy=reference_root`, seed SHA `cda66db8d28e2a11e56e37e107725e6e6a66062a7a63f51940bebe7fca1da5e0`, `status=0`, `ended_without_errors`, `4.7 s`, `ehfb=-542.511204`, `energy_diff=0`, rows `58/58`, row status `0`, GPU shape `tiny_bursts`, max memory `3351 MiB`, and H2D/D2H `0.000/0.000 MiB`. `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run gpu=audit_runs/hfb64_read_reference_seed_gpu_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00` across final observables and selected finite-range/Coulomb components. Coverage recheck `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'READ|Coverage gaps|force-family|restart'` keeps `force-family READ` and restart `ready`, with `Coverage gaps: 2/25`. This is row-clean READ validation and seed-provenance repair evidence only; READ remains CPU-owned host-field fallback and unpromoted for GPU residency, speedup, or defaults.

2026-05-01 HFB-65 READ shadow boundary: tracked machine-readable evidence is in `metadata/hfb65_read_shadow_evidence.json`. The pre-guard shadow request, `HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_BRPACK_SHADOW=1 HFBTHO_BRPACK_ITER=1 HFBTHO_GOGNY_FIELD_SHADOW=1 HFBTHO_GOGNY_FIELD_ITER=1 python tools/gpu_serial_run.py --name hfb65-read-shadow-request -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb65_read_shadow_request_20260501`, failed with `status=-11`, `ended_marker_missing`, rows `0/58`, and a backtrace through `__hfbtho_gogny_MOD_gogny_matrix_elements.part.0`, so forcing the READ finite-range device shadow path is unsafe before READ/WEL-specific matrix-state rehydration. HFB-65 adds an explicit fail-closed guard in `code/src/hfbtho_gogny.f90`: shadow requests for WEL/READ emit `[GOGNY_GPU_SHADOW] READ finite-range device shadow disabled: CPU-owned WEL/READ boundary` and stay on the CPU-owned field/pack path. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; serialized smoke `python tools/gpu_serial_run.py --name hfb65-posttrim-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb65_posttrim_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `14.2 s`, `ehfb=-542.724908`, H2D/D2H `0.172/15.666 MiB`). The guarded READ shadow request, `HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_BRPACK_SHADOW=1 HFBTHO_BRPACK_ITER=1 HFBTHO_GOGNY_FIELD_SHADOW=1 HFBTHO_GOGNY_FIELD_ITER=1 python tools/gpu_serial_run.py --name hfb65-read-shadow-posttrim -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb65_read_shadow_posttrim_20260501`, is row-clean (`58/58`, row status `0`), `ehfb=-542.511204`, `energy_diff=0`, GPU shape `idle`, H2D/D2H `0.000/0.000 MiB`, and traces `field_path=host`, `pack_fallback=yes`, `brin=host`, `rkak=host`, `density=host`, `fields=host`, `broyden=cpu`. `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb65=audit_runs/hfb65_read_shadow_posttrim_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`, including finite-range direct/exchange/total/pairing and total energy. This is a guarded non-promotion boundary, not READ GPU-residency or speedup evidence; a future repair must add READ/WEL-specific finite-range matrix/device-state rehydration and a dedicated shadow harness before READ device field ownership can be reconsidered.

2026-05-01 HFB-66 READ/WEL shadow harness: tracked machine-readable evidence is in `metadata/hfb66_read_wel_shadow_harness_evidence.json`. `code/src/hfbtho_gogny.f90` keeps the HFB-65 CPU-owned guard by default, then adds explicit debug-only opt-in `HFBTHO_GOGNY_READ_WEL_SHADOW=1` for WEL/READ cases that already have host finite-range matrix state. In that opt-in path, device-field allocation preserves the existing host matrix state and `gpu_copy_gogny_constants()` rehydrates the device constants without re-entering the HFB-65 `gogny_matrix_elements()` crash path. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required smoke `python tools/gpu_serial_run.py --name hfb66-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb66_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.4 s`, `ehfb=-542.724908`, H2D/D2H `0.174/17.278 MiB`). Default READ shadow regression `HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_BRPACK_SHADOW=1 HFBTHO_BRPACK_ITER=1 HFBTHO_GOGNY_FIELD_SHADOW=1 HFBTHO_GOGNY_FIELD_ITER=1 python tools/gpu_serial_run.py --name hfb66-read-shadow-default-guard -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb66_read_shadow_default_guard_20260501` stays CPU-owned and row-clean (`58/58`, row status `0`, H2D/D2H `0.000/0.000 MiB`) while emitting the HFB-65 boundary diagnostic. The opt-in harness command `HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_GOGNY_READ_WEL_SHADOW=1 HFBTHO_BRPACK_SHADOW=1 HFBTHO_BRPACK_ITER=1 HFBTHO_GOGNY_FIELD_SHADOW=1 HFBTHO_GOGNY_FIELD_ITER=1 python tools/gpu_serial_run.py --name hfb66-read-wel-shadow -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb66_read_wel_shadow_20260501` passes (`status=0`, `ended_without_errors`, `6.0 s`, rows `58/58`, row status `0`, `ehfb=-542.511204`, GPU shape `sustained`, max memory `3361 MiB`, H2D/D2H `18.806/0.000 MiB`, top transfers `gamdel_fallback.rk` and `.ak`). Shadow max absolute deltas are roundoff-scale: `gamma_g_dir=7.105e-13`, `gamma_g_exc=5.507e-14`, `delta_g_dir=1.332e-15`, Coulomb shadow arrays `0`, and `brout_after_gogny=7.034e-13`. `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb66=audit_runs/hfb66_read_wel_shadow_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=0.000e+00`, including finite-range direct/exchange/total/pairing and total energy. Runtime residency still records `field_path=host`, `pack_fallback=yes`, `brin=host`, `rkak=device`, `density=host`, `fields=host`, and `broyden=cpu`; this is debug-only READ/WEL device-state shadow evidence, not READ speedup, default promotion, or completed READ GPU-residency evidence.

2026-05-01 HFB-67 READ/WEL opt-in device-field validation: tracked machine-readable evidence is in `metadata/hfb67_read_wel_device_field_evidence.json`. `code/src/hfbtho_gogny.f90` adds explicit validation-only `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1` for WEL/READ cases that already have host finite-range matrix state; defaults remain CPU-owned. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required smoke `python tools/gpu_serial_run.py --name hfb67-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb67_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.3 s`, `ehfb=-542.724909`, H2D/D2H `0.171/14.055 MiB`). Default READ boundary regression `python tools/gpu_serial_run.py --name hfb67-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb67_read_default_boundary_20260501` stays row-clean and CPU-owned (`58/58`, row status `0`, H2D/D2H `0.000/0.000 MiB`). The opt-in device-field command `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 python tools/gpu_serial_run.py --name hfb67-read-wel-device-field -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb67_read_wel_device_field_20260501` completes (`status=0`, `ended_without_errors`, `5.8 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `3161 MiB`) with device fields active, but strict rows drift (`56/58`, row status `1`) and transfer traffic remains H2D/D2H `18.482/2.278 MiB`, dominated by `expect_fr.rk`, `expect_fr.ak`, and `gamdel.brout_cpu_fallback_mix`. Runtime residency records `field_path=device`, `pack_fallback=yes`, `brout_d2h_for_cpu_mix=yes`, `brin=host`, `rkak=device`, `density=host`, `fields=device`, and `broyden=cpu`. Final-observable comparison `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb67=audit_runs/hfb67_read_wel_device_field_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=2.128e-09`, with selected finite-range, Coulomb, pairing-energy, and total-energy deltas `0.000e+00`. Suite comparison reports CPU `4.6 s` versus candidate `5.8 s` (`reported_speedup=0.793`, explicitly rejected as speedup evidence). A row diff shows the first visible mismatch in the late Broyden tail around row `44`; the candidate shifts/compresses the tail and ends at `54B/54N` instead of the CPU `56B/56N`. HFB-67 therefore localizes a possible repair path to the READ/WEL device-field plus CPU-mix/Broyden cadence, but the opt-in is rejected for default promotion, speedup, and completed READ GPU residency.

2026-05-01 HFB-68 CPU-mix/Broyden localization: tracked machine-readable evidence is in `metadata/hfb68_read_wel_row_drift_localization.json`. Because `code/src/hfbtho_gpu` is restored before commits, the first two HFB-68 controls ran against the stale tracked executable and reproduced the old READ shadow segfault; they are discarded as invalid physics evidence. After rebuilding current source with `make -C code/src all USE_GPU=1 -B` (success with existing CUDA unused-variable warnings), required smoke `python tools/gpu_serial_run.py --name hfb68-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb68_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `14.7 s`, `ehfb=-542.724908`, H2D/D2H `0.172/14.861 MiB`). Rebuilt shadow control `HFBTHO_GOGNY_GPU_SHADOW=1 HFBTHO_GOGNY_READ_WEL_SHADOW=1 HFBTHO_BRPACK_SHADOW=1 HFBTHO_BRPACK_ITER=44 HFBTHO_GOGNY_FIELD_SHADOW=1 HFBTHO_GOGNY_FIELD_ITER=44 python tools/gpu_serial_run.py --name hfb68-read-wel-shadow-control-rebuilt -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb68_read_wel_shadow_control_rebuilt_20260501` is row-clean (`58/58`, row status `0`, `6.8 s`, `ehfb=-542.511204`, H2D/D2H `18.806/0.000 MiB`) with `rkak=device`, `field_path=host`, `brout_d2h_for_cpu_mix=no`, and `broyden=cpu`. Its row-44 shadow deltas are roundoff-scale: `gamma_g_dir` max `3.695e-13`, `gamma_g_exc` max `3.020e-14`, `delta_g_dir` max `4.441e-16`, Coulomb shadow arrays `0`, and `brout_after_gogny` max `3.624e-13`. Rebuilt opt-in device-field reproduction `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 python tools/gpu_serial_run.py --name hfb68-read-wel-device-field-repro -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb68_read_wel_device_field_repro_20260501` reproduces the HFB-67 drift (`56/58`, row status `1`, `5.6 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `2952 MiB`, H2D/D2H `18.482/2.278 MiB`) with `field_path=device`, `pack_fallback=yes`, `brout_d2h_for_cpu_mix=yes`, `brin=host`, `rkak=device`, `fields=device`, and `broyden=cpu`. Final-observable comparison remains clean at the component level: `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb68=audit_runs/hfb68_read_wel_device_field_repro_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` reports `overall_max_abs_diff_vs_cpu=2.128e-09`, with selected finite-range, Coulomb, pairing-energy, and total-energy deltas `0.000e+00`. Suite comparison reports CPU `4.6 s` versus candidate `5.6 s` (`reported_speedup=0.821`, explicitly rejected as speedup evidence). The corrected row diff command `diff -u audit_runs/hfb68_read_wel_device_field_repro_20260501/gpu-audit/cr50_read_n08_nocoul/reference_rows_physics.txt audit_runs/hfb68_read_wel_device_field_repro_20260501/gpu-audit/cr50_read_n08_nocoul/current_rows_physics.txt | sed -n '1,180p'` shows the first visible mismatch at row `44`, where the residual changes from `0.00000000` to `0.00000001`, and the late Broyden tail then compresses to `54B/54N` instead of the CPU `56B/56N`. HFB-68 therefore rejects the `rk/ak` bridge and raw finite-range field/pack math as the source, and localizes the remaining READ/WEL device-field blocker to the device `brout` CPU fallback mix feeding CPU Broyden/cadence. No READ speedup, default promotion, or completed GPU residency is claimed.

2026-05-01 HFB-69 brout-to-Broyden trace: tracked machine-readable evidence is in `metadata/hfb69_read_wel_broyden_trace_evidence.json`. HFB-69 adds a default-off trace window, `HFBTHO_READ_WEL_BROYDEN_TRACE=1` with `HFBTHO_READ_WEL_BROYDEN_TRACE_START/END`, around the READ/WEL CPU fallback mixing path. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb69-cr50-nocoul-smoke-rerun -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb69_cr50_nocoul_smoke_rerun_20260501` passes (`status=0`, `ended_without_errors`, `21.9 s`, `ehfb=-542.724908`, H2D/D2H `0.177/21.037 MiB`). The CPU-authoritative trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=43 HFBTHO_READ_WEL_BROYDEN_TRACE_END=45 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb69_read_wel_broyden_trace_cpu_ref_20260501` is row-clean (`58/58`, row status `0`, `4.8 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`) with host fields and CPU Broyden; the pre-Broyden residual norms at iterations `43/44/45` are `1.165931e-08`, `2.680410e-08`, and `6.385443e-08`, with `si` `1.862638e-09`, `4.419633e-09`, and `1.057501e-08`, all using Broyden mix `B`. The opt-in device-field trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=43 HFBTHO_READ_WEL_BROYDEN_TRACE_END=45 python tools/gpu_serial_run.py --name hfb69-read-wel-broyden-trace -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb69_read_wel_broyden_trace_20260501` reproduces the drift (`56/58`, row status `1`, `5.2 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `3004 MiB`, H2D/D2H `18.482/2.278 MiB`) with device fields, host `brin`, and CPU Broyden. Before the fallback D2H at iterations `43/44/45`, device `brout` differs from stale host `brout` by max `174.2962` and L2 `1249.658`, confirming that the D2H copy is the authoritative state transition into CPU Broyden. After the copy, the candidate pre-Broyden residual norms are `8.907019e-09`, `3.588513e-08`, and `6.982259e-08`, with `si` `1.416929e-09`, `5.890811e-09`, and `1.153639e-08`, all still mix `B`; the row diff again shows row `44` residual changing from `0.00000000` to `0.00000001` and the late tail compressing to `54B/54N` instead of CPU `56B/56N`. Final-observable comparison `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb69=audit_runs/hfb69_read_wel_broyden_trace_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` remains clean at the component level (`overall_max_abs_diff_vs_cpu=2.128e-09`; selected finite-range, Coulomb, pairing-energy, and total-energy deltas `0.000e+00`). Suite comparison `python tools/gogny_truth_set.py compare --baseline-summary audit_runs/hfb69_read_wel_broyden_trace_cpu_ref_20260501/suite_summary.tsv --candidate-summary audit_runs/hfb69_read_wel_broyden_trace_20260501/suite_summary.tsv` reports CPU `4.8 s` versus candidate `5.2 s` (`reported_speedup=0.923`, explicitly rejected as speedup evidence). A first CPU trace without `--reference-root` regenerated a same-mode seed and produced a non-authoritative `62`-row READ trajectory, so it is explicitly discarded. HFB-69 localizes the remaining blocker to a row-cadence difference in the brout/brin residual handed from device `brout` through CPU Broyden, not to a Broyden branch flip or final component error; READ/WEL device-field ownership remains validation-only/rejected for promotion, speedup, and default residency until brout, brin, and Broyden ownership are made row-stable.

2026-05-01 HFB-70 READ/WEL device-Broyden prototype: tracked machine-readable evidence is in `metadata/hfb70_read_wel_device_broyden_feedback.json`. HFB-70 adds a default-off READ/WEL feedback prototype, `HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1`, that is only active with the existing validation-only device-field opt-in and leaves defaults CPU-owned. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb70-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb70_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.2 s`, `ehfb=-542.724908`, H2D/D2H `0.174/17.278 MiB`). Default READ regression `python tools/gpu_serial_run.py --name hfb70-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb70_read_default_boundary_20260501` remains row-clean and CPU-owned (`58/58`, row status `0`, `4.8 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`) with `field_path=host`, `pack_fallback=yes`, `brin=host`, `rkak=host`, `fields=host`, and `broyden=cpu`. The prototype command `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 python tools/gpu_serial_run.py --name hfb70-read-wel-device-broyden -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb70_read_wel_device_broyden_20260501` completes (`status=0`, `ended_without_errors`, `5.5 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `2999 MiB`) with steady `field_path=device`, `brin=device`, `rkak=device`, `fields=device`, `broyden=gpu`, `brout_d2h_for_cpu_mix=no`, and `brin_h2d_after_cpu_mix=no`. This replaces steady `gamdel.brout_cpu_fallback_mix` with `gamdel.read_wel_device_broyden_brin` (`2.2 MiB / 54` D2H copies), but rows still drift (`56/58`, row status `1`), H2D/D2H remain `18.523/2.281 MiB`, and the row diff again first changes row `44` residual from `0.00000000` to `0.00000001` before compressing the late tail to `54B/54N` instead of CPU `56B/56N`. Final-observable comparison `python tools/compare_thoout_observables.py --run cpu=audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny/cr50_read_n08_nocoul/thoout.dat --run hfb70=audit_runs/hfb70_read_wel_device_broyden_20260501/gpu-audit/cr50_read_n08_nocoul/thoout.dat` remains component-clean at printed precision (`overall_max_abs_diff_vs_cpu=1.475e-09`; selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`). Suite comparison reports CPU `4.6 s` versus candidate `5.5 s` (`reported_speedup=0.836`, explicitly rejected as speedup evidence). HFB-70 therefore rejects the device-Broyden bridge alone as a row-stability repair: READ/WEL device-field and device-Broyden paths stay explicit opt-ins, not speedup evidence, default-promotion evidence, or completed READ GPU-residency evidence. The next narrower target is the upstream device-field residual trajectory or a fully consistent device-owned HFB/density/field/Broyden loop.

2026-05-01 HFB-71 READ/WEL upstream residual trace: tracked machine-readable evidence is in `metadata/hfb71_read_wel_upstream_trace_evidence.json`. HFB-71 adds a default-off trace window, `HFBTHO_READ_WEL_UPSTREAM_TRACE=1` with `HFBTHO_READ_WEL_UPSTREAM_TRACE_START/END`, that runs the same-iteration CPU field/pack comparison inside the otherwise authoritative READ/WEL device-field path and reports `device_pre_broyden` before device Broyden. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb71-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb71_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `29.8 s`, `ehfb=-542.724908`, H2D/D2H `0.182/25.871 MiB`). Default READ regression `python tools/gpu_serial_run.py --name hfb71-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb71_read_default_boundary_20260501` remains row-clean and CPU-owned (`58/58`, row status `0`, `4.7 s`, H2D/D2H `0.000/0.000 MiB`). The upstream trace command `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_UPSTREAM_TRACE=1 HFBTHO_READ_WEL_UPSTREAM_TRACE_START=43 HFBTHO_READ_WEL_UPSTREAM_TRACE_END=45 python tools/gpu_serial_run.py --name hfb71-read-wel-upstream-trace -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb71_read_wel_upstream_trace_20260501` reproduces the HFB-70 drift (`56/58`, row status `1`, `5.5 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `3000 MiB`, H2D/D2H `18.523/2.281 MiB`) with steady `field_path=device`, `brin=device`, `rkak=device`, `density=host`, `fields=device`, and `broyden=gpu`. Same-iteration CPU/GPU field and pack comparisons at iterations `43/44/45` are roundoff-scale: `brout_after_gogny` max deltas are `4.334e-13`, `3.695e-13`, and `4.121e-13`; `gamma_g_dir` max deltas are `4.263e-13`, `3.979e-13`, and `4.263e-13`; Coulomb arrays remain zero. The device pre-Broyden residual norms at `43/44/45` are `8.933e-09`, `3.586e-08`, and `6.978e-08`, already different from the HFB-69 CPU-authoritative pre-Broyden norms `1.166e-08`, `2.680e-08`, and `6.385e-08`. Final-observable comparison remains clean at the component level (`overall_max_abs_diff_vs_cpu=1.475e-09`; selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`), while suite comparison remains slower than CPU (`5.5 s` vs `4.6 s`, reported speedup `0.836`, explicitly rejected). HFB-71 therefore rejects same-input device finite-range construction and pack math as the row-44 drift source; the remaining repair target is the brin/rk/ak/density trajectory entering field evaluation, or a fully consistent device-owned HFB/density/field/Broyden loop. This is localization evidence only, not speedup, default-promotion, or completed READ GPU-residency evidence.

2026-05-01 HFB-72 READ/WEL feedback-input trace: tracked machine-readable evidence is in `metadata/hfb72_read_wel_feedback_trace_evidence.json`. HFB-72 adds a default-off trace window, `HFBTHO_READ_WEL_FEEDBACK_TRACE=1` with `HFBTHO_READ_WEL_FEEDBACK_TRACE_START/END`, that reports high-precision summaries and same-process host/device deltas for `brin`, `rk`, `ak`, and host mesh-density inputs entering READ/WEL field evaluation. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; after the trace precision rebuild, required smoke `python tools/gpu_serial_run.py --name hfb72-cr50-nocoul-smoke-v2 -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb72_cr50_nocoul_smoke_v2_20260501` passes (`status=0`, `ended_without_errors`, `14.9 s`, `ehfb=-542.724908`, H2D/D2H `0.172/15.666 MiB`). CPU-authoritative trace `HFBTHO_READ_WEL_FEEDBACK_TRACE=1 HFBTHO_READ_WEL_FEEDBACK_TRACE_START=43 HFBTHO_READ_WEL_FEEDBACK_TRACE_END=45 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb72_read_feedback_cpu_v2_20260501` is row-clean (`58/58`, row status `0`, `4.7 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). Device-field/device-Broyden trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_FEEDBACK_TRACE=1 HFBTHO_READ_WEL_FEEDBACK_TRACE_START=43 HFBTHO_READ_WEL_FEEDBACK_TRACE_END=45 python tools/gpu_serial_run.py --name hfb72-read-feedback-device-v2 -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb72_read_feedback_device_v2_20260501` reproduces the drift (`56/58`, row status `1`, `5.3 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, max memory `2999 MiB`, H2D/D2H `18.523/2.281 MiB`) with steady `field_path=device`, `brin=device`, `rkak=device`, `density=host`, `fields=device`, and `broyden=gpu`. Comparing high-precision trace summaries shows the first non-roundoff CPU-vs-device trajectory offset in `host_brin` at iteration `43`: `sum` delta `-1.8799255485646427e-08`, L2 delta `-1.4495071809506044e-10`, weighted-sum delta `-2.5199726223945618e-05`, and max-absolute-entry delta `3.2798652682686225e-11` at index `1329`. Secondary same-iteration inputs are smaller: `host_rk` sum delta `2.301e-10`, `host_ak` sum delta `5.002e-11`, and mesh-density sum deltas no larger than `3.381e-11`; inside the device run, `device_brin` vs `host_brin`, `device_rk_pre` vs `host_rk`, and `device_ak_pre` vs `host_ak` all report max deltas `0.000e+00`, while density buffers are explicitly `host`/not device-ready. Row diff again shows row `44` changing from residual `0.00000000` to `0.00000001` and the late tail compressing to `54B/54N` instead of CPU `56B/56N`. Final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=1.475e-09`; selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`), while suite comparison is slower than CPU (`5.3 s` vs `4.7 s`, reported speedup `0.887`, explicitly rejected). HFB-72 therefore rejects stale device copies of `brin`/`rk`/`ak`/density and raw field input rehydration as the row-44 drift source; the remaining repair target is the upstream feedback-history producer that gives the device path an already-offset `brin` before field evaluation, or a fully consistent device-owned HFB/density/field/Broyden loop. This is localization evidence only, not speedup, default-promotion, or completed READ GPU-residency evidence.

2026-05-01 HFB-73 READ/WEL Broyden-history trace: tracked machine-readable evidence is in `metadata/hfb73_read_wel_broyden_history_evidence.json`. HFB-73 extends the existing default-off `HFBTHO_READ_WEL_BROYDEN_TRACE=1` window to emit CPU and GPU Broyden feedback-history summaries (`df`, `dv`, beta inverse, work, curvature, saved-next history, and post-update `brin`) while preserving default CPU-owned behavior. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb73-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb73_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `19.9 s`, `ehfb=-542.724908`, H2D/D2H `0.176/19.158 MiB`). The first CPU trace attempt is discarded because a new trace-format bug stopped at row `41`; the corrected CPU-authoritative trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=41 HFBTHO_READ_WEL_BROYDEN_TRACE_END=45 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb73_read_broyden_history_cpu_v2_20260501` is row-clean (`58/58`, row status `0`, `4.8 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The opt-in device-field/device-Broyden trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=41 HFBTHO_READ_WEL_BROYDEN_TRACE_END=45 python tools/gpu_serial_run.py --name hfb73-read-broyden-history-device -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb73_read_broyden_history_device_20260501` reproduces the known drift (`56/58`, row status `1`, `5.4 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `bursty`, active10 `50.0`, max memory `2962 MiB`, H2D/D2H `18.523/2.281 MiB`) with top transfers `expect_fr.rk`, `expect_fr.ak`, and `gamdel.read_wel_device_broyden_brin`. The CPU-vs-device history comparison shows the paths are already offset at iteration `41`: post-update `brin` sum delta `-1.160e-08`, active `df`/`dv` history sum deltas `0.183`/`12.247`, beta-inverse sum delta `-130.300`, while `ipos/inext` and mix labels remain `5/6` and `B/B`. At iteration `43`, post-update `brin` sum delta is `-1.680e-08`, active `df`/`dv` history sum deltas are `6.382`/`17.044`, beta-inverse sum delta is `-758.714`, and mix labels still remain `B/B`. The row diff again shows row `44` residual changing from `0.00000000` to `0.00000001` and the late tail compressing to `54B/54N` instead of CPU `56B/56N`; final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=1.475e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`). Suite comparison reports CPU `4.8 s` versus candidate `5.4 s` (`reported_speedup=0.889`, explicitly rejected as speedup evidence). HFB-73 therefore localizes the remaining READ/WEL opt-in row-drift source to accumulated device-Broyden feedback history before the iteration-43 field input, not to a Broyden branch flip or final component error. READ/WEL device-field and device-Broyden paths remain validation-only opt-ins, not speedup evidence, default-promotion evidence, or completed READ GPU-residency evidence.

2026-05-01 HFB-74 early READ/WEL Broyden-history trace: tracked machine-readable evidence is in `metadata/hfb74_read_wel_early_broyden_history_evidence.json`. No source edits were needed; HFB-74 reuses the HFB-73 default-off trace harness and rebuilds locally with `make -C code/src all USE_GPU=1 -B`, which succeeds with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb74-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb74_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.0 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.173/16.472 MiB`). The CPU-authoritative early trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=1 HFBTHO_READ_WEL_BROYDEN_TRACE_END=41 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb74_read_broyden_history_cpu_early_20260501` is row-clean (`58/58`, row status `0`, `4.7 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The opt-in device-field/device-Broyden early trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=1 HFBTHO_READ_WEL_BROYDEN_TRACE_END=41 python tools/gpu_serial_run.py --name hfb74-read-broyden-history-device-early -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb74_read_broyden_history_device_early_20260501` reproduces the known drift (`56/58`, row status `1`, `5.4 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, active10 `83.3`, max memory `2962 MiB`, H2D/D2H `18.523/2.281 MiB`) with top transfers `expect_fr.rk`, `expect_fr.ak`, and `gamdel.read_wel_device_broyden_brin`. The CPU-vs-device history parser shows only tiny trace-noise differences in the earliest rows, then the first material feedback-history growth around iteration `15`: normalized `dv_ipos_norm` weighted-sum delta `1.042e-02`, `dv_ipos_norm` sum delta `7.870e-06`, and beta-inverse sum delta `-4.167e-07`, while mix labels and `ipos/inext` still match. By iteration `17`, the split propagates into post-update `brin` (`sum` delta `-3.060e-08`, weighted-sum delta `-4.140e-05`) and by iteration `41` reproduces the HFB-73 accumulated offset (`dv` history sum delta `12.247`, beta-inverse sum delta `-130.300`, post-update `brin` sum delta `-1.160e-08`). Row diff again first changes row `44` residual from `0.00000000` to `0.00000001` and compresses the late tail to `54B/54N` instead of CPU `56B/56N`; final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=1.475e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`). Suite comparison reports CPU `4.7 s` versus candidate `5.4 s` (`reported_speedup=0.870`, explicitly rejected as speedup evidence). HFB-74 therefore narrows the remaining READ/WEL opt-in row-drift source to normalized Broyden history-update state around iteration `15`, not to a Broyden branch flip, final component error, or default behavior. READ/WEL device-field and device-Broyden paths remain validation-only opt-ins, not speedup evidence, default-promotion evidence, or completed READ GPU-residency evidence.

2026-05-01 HFB-75 normalized READ/WEL Broyden arithmetic comparison: tracked machine-readable evidence is in `metadata/hfb75_read_wel_broyden_arithmetic_evidence.json`. HFB-75 makes no source edits; it compares the existing CPU and device Broyden arithmetic around iterations `14-17`. Local rebuild `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required smoke `python tools/gpu_serial_run.py --name hfb75-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb75_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `14.9 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.170/13.518 MiB`). The CPU trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb75_read_broyden_arith_cpu_20260501` is row-clean (`58/58`, row status `0`, `5.3 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The opt-in device trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gpu_serial_run.py --name hfb75-read-broyden-arith-device -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb75_read_broyden_arith_device_20260501` reproduces the known drift (`56/58`, row status `1`, `6.0 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, active10 `83.3`, max memory `3058 MiB`, H2D/D2H `18.523/2.281 MiB`). Source comparison shows CPU `broyden_min` computes the history update with BLAS `DNRM2`/`DSCAL`, `DDOT`, and `DSYTRF/DSYTRI` when `USE_ESSL` is not defined, while device `gpu_broyden_update` uses cuBLAS reductions/scales for the history vectors, host `DPOTRF/DPOTRI` for the small beta inverse, and device `DAXPY` for curvature. The trace localizes the first material arithmetic split before beta/work/curvature dominates: at iteration `15`, `normi` differs by `1.454e-03` on a large normalization factor (`4.418778e+04`), normalized `dv_ipos_norm` weighted-sum delta is `1.042e-02`, beta-inverse sum delta is only `-4.167e-07`, work sum delta is `8.275e-12`, and curvature pre-apply sum delta is `-1.588e-10`; mix labels and `ipos/inext` remain matched. By iteration `17`, normalized `dv` history sum delta is `9.561e-05`, beta-inverse sum delta is `6.226e-06`, curvature pre-apply sum delta is `-3.365e-08`, and post-update `brin` has sum/weighted deltas `-3.060e-08`/`-4.140e-05`. Row diff still first changes row `44` residual from `0.00000000` to `0.00000001`; final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=1.475e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`). Suite comparison reports CPU `5.3 s` versus candidate `6.0 s` (`reported_speedup=0.883`, explicitly rejected as speedup evidence). HFB-75 therefore localizes the immediate repair target to CPU/device normalization-reduction semantics for the Broyden history update or saved history write/read ordering before beta solve, not to final observables, Broyden branch labels, or default READ/WEL behavior.

2026-05-01 HFB-76 CPU-compatible READ/WEL device-Broyden normalization test: tracked machine-readable evidence is in `metadata/hfb76_read_wel_cpu_norm_evidence.json`. HFB-76 adds a default-off validation switch, `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NORM=1`, which copies the active device Broyden `df/dv` history columns to host, applies host BLAS `DNRM2`/`DSCAL`, and copies the normalized columns back before the device beta/work/curvature path continues. It also extends the default-off `HFBTHO_READ_WEL_BROYDEN_TRACE=1` trace with `history_pre_norm` summaries so the normalization inputs can be compared directly. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb76-prenorm-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb76_prenorm_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `18.6 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.174/17.278 MiB`). The CPU-authoritative trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb76_read_broyden_cpu_norm_control_prenorm_20260501` is row-clean (`58/58`, row status `0`, `5.5 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The CPU-normalization device trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NORM=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gpu_serial_run.py --name hfb76-prenorm-read-broyden-cpu-norm-device -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb76_read_broyden_cpu_norm_device_prenorm_20260501` completes but remains strict-row drifting (`56/58`, row status `1`, `6.0 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `bursty`, active10 `66.7`, max memory `3131 MiB`, H2D/D2H `18.523/2.281 MiB`). The opt-in reports `used=1` for CPU normalization, but row diff still first changes row `44` residual from `0.00000000` to `0.00000001` and compresses the late tail to `54B/54N` instead of CPU `56B/56N`; final-observable comparison is still component-clean (`overall_max_abs_diff_vs_cpu=3.586e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`), and suite comparison reports CPU `5.5 s` versus candidate `6.0 s` (`reported_speedup=0.917`, explicitly rejected). The pre-normalization trace rejects DNRM2/DSCAL alone as the sufficient fix: at iteration `15`, `df_ipos_pre_norm` L2 differs by only `-2.167e-12` and weighted sum by `1.220e-08`, but the large normalization factor amplifies the split to `normi_delta=4.231e-03` and `dv_ipos_norm` weighted-sum delta `3.234e-02`; by iteration `17`, `dv_ipos_norm` weighted-sum delta is `2.439e-01` and post-update `brin` weighted-sum delta is `4.794e-04`. The next narrow repair/localization target is the pre-normalization `df/dv` producer and saved-history propagation before beta solve, or a fully CPU-compatible device-Broyden update that also matches residual construction, saved `df/dv` ordering, dot reductions, and beta inversion semantics. READ/WEL device-field and device-Broyden paths remain validation-only opt-ins, not speedup evidence, default-promotion evidence, or completed READ GPU-residency evidence.

2026-05-01 HFB-77 READ/WEL pre-normalization Broyden producer trace: tracked machine-readable evidence is in `metadata/hfb77_read_wel_prenorm_producer_evidence.json`. HFB-77 extends the default-off `HFBTHO_READ_WEL_BROYDEN_TRACE=1` trace with `history_previous` (`df_ipos_old`, `dv_ipos_old`) and `beta_pre_inverse` summaries so the `df=vout-df_old`, `dv=vin-dv_old`, saved-history, dot-product, and beta-inversion provenance can be compared around iterations `14-17`. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb77-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb77_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `18.4 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.175/18.889 MiB`). The CPU-authoritative trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb77_read_broyden_producer_cpu_20260501` is row-clean (`58/58`, row status `0`, `4.7 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The opt-in device trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gpu_serial_run.py --name hfb77-read-broyden-producer-device -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb77_read_broyden_producer_device_20260501` reproduces the known strict-row drift (`56/58`, row status `1`, `5.2 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `sustained`, active10 `80.0`, max memory `3017 MiB`, H2D/D2H `18.523/2.281 MiB`). Final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=1.475e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`), and suite comparison reports CPU `4.7 s` versus candidate `5.2 s` (`reported_speedup=0.904`, explicitly rejected). The provenance trace makes stale saved-history ordering unlikely: at iteration `15`, `entry` residual weighted-sum delta is only `-5.017e-08`, `history_previous` `df` weighted-sum delta is `-4.924e-08`, `history_previous` `dv` weighted-sum delta is `0`, and `saved_next` `df/dv` weighted-sum deltas stay `-5.017e-08`/`2.999e-07`; the pre-normalization `dv` weighted-sum delta is only `2.725e-07`, but normalization amplifies it to `dv_ipos_norm` weighted-sum delta `1.042e-02`. By iteration `17`, the accumulated path has `entry` residual/vin weighted-sum deltas `1.478e-06`/`3.200e-06`, `beta_pre_inverse` sum delta `-8.002e-07`, beta-inverse sum delta `6.226e-06`, and post-update `brin` weighted-sum delta `-4.140e-05`. The next narrow target is a fully CPU-compatible device-Broyden numerics path for the traced window, including residual DAXPY/update ordering, normalization and dot reduction order, beta factorization/inversion semantics, and curvature accumulation, rather than READ field/pack math or stale saved-history column ordering. This remains validation-only localization evidence, not speedup evidence, default-promotion evidence, or completed READ GPU residency.

2026-05-01 HFB-78 READ/WEL CPU-compatible Broyden numerics test: tracked machine-readable evidence is in `metadata/hfb78_read_wel_cpu_compatible_broyden_numerics.json`. HFB-78 adds a default-off validation switch, `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1`, that copies device Broyden inputs to host, applies CPU-like residual update, max residual, BLAS `DNRM2`/`DSCAL`/`DDOT`, LAPACK `DSYTRF`/`DSYTRI`, host curvature accumulation, and copies `vout`/`vin` back to the device. Defaults are unchanged. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required smoke `python tools/gpu_serial_run.py --name hfb78-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb78_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `16.2 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.172/15.398 MiB`). The CPU-authoritative trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb78_read_broyden_cpu_numeric_control_20260501` is row-clean (`58/58`, row status `0`, `5.6 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`). The CPU-compatible device-Broyden trace `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 python tools/gpu_serial_run.py --name hfb78-read-broyden-cpu-numerics-device -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb78_read_broyden_cpu_numerics_device_20260501` executes the opt-in for every Broyden iteration, but remains strict-row drifting (`56/58`, row status `1`, `5.9 s`, `ehfb=-542.511204`, `energy_diff=0`, GPU shape `bursty`, active10 `66.7`, max memory `3177 MiB`, H2D/D2H `18.523/2.281 MiB`). Final-observable comparison remains component-clean (`overall_max_abs_diff_vs_cpu=2.128e-09`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas `0.000e+00`), and suite comparison reports CPU `5.6 s` versus candidate `5.9 s` (`reported_speedup=0.949`, explicitly rejected). The trace rejects fully CPU-compatible Broyden arithmetic alone as a sufficient repair: at iteration `15`, entry residual weighted-sum delta is only `-1.019e-08`, but `dv_ipos_norm` weighted-sum delta is already `2.921e-02`; by iteration `17`, `dv_ipos_norm` weighted-sum delta is `2.414e-01`, beta-inverse sum delta is `6.481e-06`, and post-update `brin` weighted-sum delta is `3.337e-04`. The row diff still first changes row `44` residual from `0.00000000` to `0.00000001` and compresses the late tail to `54B/54N` instead of CPU `56B/56N`. READ/WEL device-field and device-Broyden remain validation-only opt-ins; this is rejected localization evidence, not speedup evidence, default-promotion evidence, or completed READ GPU residency.

2026-05-01 HFB-79 READ/WEL full device-loop prototype: tracked machine-readable evidence is in `metadata/hfb79_read_wel_full_device_loop_evidence.json`. HFB-79 adds default-off validation switch `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1`, which can relax the READ/WEL HFBdiag, `rk/ak`, density, residual-pack, and device-Broyden host-mirror guards only when explicitly combined with the existing READ/WEL device-field and device-Broyden opt-ins. Defaults remain CPU-owned. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required post-pack smoke `python tools/gpu_serial_run.py --name hfb79-postpack-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb79_postpack_cr50_nocoul_smoke_20260501` passes (`status=0`, `ended_without_errors`, `14.5 s`, `ehfb=-542.724908`, GPU shape `sustained`, H2D/D2H `0.172/14.861 MiB`). The partial full-loop probe with the pack still CPU-owned, `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb79-read-full-device-loop -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb79_read_full_device_loop_20260501`, completes with component-clean final observables (`overall_max_abs_diff_vs_cpu=1.573e-08`, selected finite-range, Coulomb, pairing-energy, entropy, and total-energy deltas at printed zero) and steady residency `brin=device`, `rkak=device`, `density=device`, `fields=device`, `broyden=gpu`, but remains strict-row drifting (`56/58`, row status `1`) and still reports `pack_fallback=yes`. The packed full-loop probe, `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb79-read-full-device-loop-pack -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb79_read_full_device_loop_pack_20260501`, reaches `pack_fallback=no` and steady `brin/rkak/density/fields/broyden=device/gpu`, but is immediately physics-wrong: `rows=30/58`, `ehfb=5320.372906` versus CPU `-542.511204`, `energy_diff=5862.88411`, `overall_max_abs_diff_vs_cpu=1.278e+04`, finite-range direct/exchange/total deltas `1.058e+04`/`1.291e+03`/`9.290e+03`, and total-energy delta `5.863e+03`. This rejects the fully packed READ/WEL device-loop prototype as speedup, default-promotion, or completed GPU-residency evidence. The next narrow repair target is READ/WEL residual-pack/local-field ownership under the CPU-authoritative READ seed; keep READ/WEL full-loop and field/Broyden switches validation-only until that path is component-clean and row-stable.

HFB-79 evidence clarification: `metadata/hfb79_read_wel_full_device_loop_evidence.json` now includes structured packed-run row samples (`row 1` residual `48.82247539 -> 138.34162594`, `row 2` energy `-479.402737 -> 1285.579292`), the exact suite compare command/result (`30/58`, `reported_speedup=0.767`, rejected), and selected final-observable/component deltas from `tools/compare_thoout_observables.py`. This is a non-promotion boundary packet, not additional GPU-residency progress.

2026-05-02 HFB-80 READ/WEL residual-pack/local-field repair attempt: tracked machine-readable evidence is in `metadata/hfb80_read_wel_pack_repair_evidence.json`. HFB-80 repairs the specific HFB-79 packed-loop physics failure by preserving an already device-owned `d_brout` local-field base before READ/WEL finite-range packing instead of unconditionally overwriting it from host `brout`. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and the required smoke `python tools/gpu_serial_run.py --name hfb80-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb80_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `14.8 s`, `ehfb=-542.724908`, H2D/D2H `0.172/15.666 MiB`). The default READ boundary remains CPU-owned and row-clean: `python tools/gpu_serial_run.py --name hfb80-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb80_read_default_boundary_20260502` -> `58/58`, `energy_diff=0`, H2D/D2H `0.000/0.000 MiB`. The repaired full-loop opt-in `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb80-read-repaired-full-device-loop -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb80_read_repaired_full_device_loop_20260502` no longer has the HFB-79 catastrophic finite-range/component failure (`ehfb=-542.511204`, `energy_diff=0`, selected finite-range direct/exchange/total/pairing and total-energy deltas `0.000e+00`, `overall_max_abs_diff_vs_cpu=2.548e-08`), but it still fails strict rows (`59/58`, row status `1`, first visible row-44 residual `0.00000000 -> 0.00000001`) and is slower than CPU (`16.0 s` vs `4.6 s`, H2D/D2H `0.497/15.967 MiB`). Two narrower controls remain row-drifting: repaired field/pack with CPU Broyden is `56/58`, and repaired full loop with the HFB-78 CPU-compatible device-Broyden numerics bridge is `56/58`. HFB-80 therefore records a partial repair plus a concrete blocker, not promotion evidence: READ/WEL field/pack/Broyden defaults stay CPU-owned, and follow-up `HFB-95` targets the remaining device finite-range field/pack roundoff trajectory at the strict convergence-tail threshold under the CPU-authoritative READ seed.

2026-05-02 HFB-95 READ/WEL row-tail field/pack trace: tracked machine-readable evidence is in `metadata/hfb95_read_wel_row_tail_fieldpack_trace.json`. HFB-95 adds a default-off trace refinement to `HFBTHO_READ_WEL_UPSTREAM_TRACE=1`: it snapshots host/device `brout` before GPU packing and reports the isolated finite-range packed increment, so the trace separates finite-range pack arithmetic from the device-owned local-field base. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings, and required smoke `python tools/gpu_serial_run.py --name hfb95-posttrace-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb95_posttrace_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `14.9 s`, `ehfb=-542.724908`, H2D/D2H `0.173/16.741 MiB`). The default READ boundary remains CPU-owned and row-clean: `python tools/gpu_serial_run.py --name hfb95-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb95_read_default_boundary_20260502` -> `58/58`, `energy_diff=0`, H2D/D2H `0.000/0.000 MiB`. The rebuilt current-source repaired full-loop trace `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_UPSTREAM_TRACE=1 HFBTHO_READ_WEL_UPSTREAM_TRACE_START=43 HFBTHO_READ_WEL_UPSTREAM_TRACE_END=57 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb95-read-increment-fieldpack-trace -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb95_read_increment_fieldpack_trace_20260502` remains strict-row drifting (`56/58`, first visible row diff `44B` residual `0.00000000 -> 0.00000001`, tail `56B/56N -> 54B/54N`), final-observable/component clean (`overall_max_abs_diff_vs_cpu=1.767e-10`; selected finite-range direct/exchange/total/pairing, pairing-energy, and total-energy deltas `0.000e+00`), and slower than CPU (`15.2 s` vs `4.6 s`, H2D/D2H `0.496/15.161 MiB`). The field/pack trace excludes finite-range construction and isolated pack arithmetic as the row-tail source: in iterations `43-54`, max absolute deltas are `6.537e-13` for `gamma_g_dir`, `4.619e-14` for `gamma_g_exc`, `8.882e-16` for `delta_g_dir`, and `6.821e-13` for `brout_gogny_increment`, while `brout_base_before_pack` differs by max `117.7961807444215` and sum-delta `30116.027523849763`. HFB-95 therefore records a non-promotion boundary and creates HFB-96 for the next narrow localization: the remaining blocker is the device-owned local-field/residual base entering READ/WEL finite-range packing and then Broyden feedback, not finite-range field or pack math. The HFB-80 recorded `59/58` row count is superseded for current rebuilt source by the HFB-95 `56/58` trace; both are strict-row failures and not promotion evidence.

2026-05-02 HFB-96 READ/WEL local-field base trace: tracked machine-readable evidence is in `metadata/hfb96_read_wel_local_base_trace.json`. HFB-96 extends the default-off upstream trace so the GPU local-field pack remains authoritative while the CPU local-field pack is computed as a host shadow in the trace window. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb96-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb96_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `15.0 s`, `ehfb=-542.724908`, H2D/D2H `0.172/15.129 MiB`). The default READ boundary remains CPU-owned and row-clean: `python tools/gpu_serial_run.py --name hfb96-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb96_read_default_boundary_20260502` -> `58/58`, `energy_diff=0`, H2D/D2H `0.000/0.000 MiB`. The full-loop trace `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_UPSTREAM_TRACE=1 HFBTHO_READ_WEL_UPSTREAM_TRACE_START=43 HFBTHO_READ_WEL_UPSTREAM_TRACE_END=57 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb96-read-local-base-trace -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb96_read_local_base_trace_20260502` remains strict-row drifting (`56/58`, first visible row diff `44B` residual `0.00000000 -> 0.00000001`, tail `56B/56N -> 54B/54N`), final-observable/component clean (`overall_max_abs_diff_vs_cpu=1.293e-08`; selected finite-range direct/exchange/total/pairing, pairing-energy, and total-energy deltas `0.000e+00`), and slower than CPU (`15.4 s` vs `4.6 s`, reported speedup `0.299`, H2D/D2H `0.496/15.161 MiB`). The trace excludes the HFB-95 local-field-base hypothesis: in iterations `43-54`, max absolute deltas are `4.263e-13` for `brout_base_before_pack`, `7.390e-13` for `brout_gogny_increment`, `6.395e-13` for `brout_after_gogny`, and `6.395e-13` for the device-pre-Broyden host/device brout delta. HFB-96 therefore records a non-promotion boundary: local-field construction, isolated finite-range pack arithmetic, and same-iteration post-pack Broyden handoff are roundoff-clean under the CPU-authoritative READ seed, so the remaining blocker is the upstream HFB/density feedback trajectory that reaches the row-tail window already on a different convergence path.

2026-05-02 HFB-99 READ/WEL Broyden row-tail boundary trace: tracked machine-readable evidence is in `metadata/hfb99_read_wel_broyden_row_tail_boundary.json`. HFB-99 makes no solver source change; it uses the existing default-off `HFBTHO_READ_WEL_BROYDEN_TRACE=1` window after HFB-98 excluded stale host QP mirrors. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb99-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb99_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `15.6 s`, `ehfb=-542.724908`, H2D/D2H `0.174/17.009 MiB`). The default READ boundary remains CPU-owned and row-clean: `python tools/gpu_serial_run.py --name hfb99-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb99_read_default_boundary_20260502` -> `58/58`, `energy_diff=0`, H2D/D2H `0.000/0.000 MiB`. The CPU trace `HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=43 HFBTHO_READ_WEL_BROYDEN_TRACE_END=56 python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode cpu-gogny --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb99_read_broyden_cpu_trace_20260502` is row-clean (`58/58`, `4.5 s`, `ehfb=-542.511204`). The opt-in device trace `HFBTHO_READ_WEL_FULL_DEVICE_LOOP=1 HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=43 HFBTHO_READ_WEL_BROYDEN_TRACE_END=56 HFBTHO_GOGNY_RESIDENCY_TRACE=1 python tools/gpu_serial_run.py --name hfb99-read-broyden-device-trace -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb99_read_broyden_device_trace_20260502` remains strict-row drifting (`56/58`, first visible `44B` residual `0.00000000 -> 0.00000001`, tail `56B/56N -> 54B/54N`) but final-observable/component clean (`overall_max_abs_diff_vs_cpu=7.391e-09`; selected finite-range, Coulomb, pairing-energy, and total-energy deltas `0.000e+00`) and slower than CPU (`14.0 s` vs `4.5 s`, reported speedup `0.321`, H2D/D2H `0.496/15.161 MiB`). The row-tail trace narrows the remaining blocker: CPU and device both choose Broyden mixing and post-update `brin` stays roundoff-close in iterations `43-54` (largest L2 delta `7.299e-11`, largest weighted-sum delta `3.700e-05`, max-abs deltas within about `6e-11`), but iteration `44` residual scalar straddles the eight-decimal row-printer threshold (`cpu si=4.41963265984668e-09`, device `si=5.85738746394782e-09`). This is a strict-row threshold/promotion-policy blocker, not a final-observable or component failure, and it does not justify READ/WEL speedup, default promotion, or completed GPU residency.

2026-05-02 HFB-82 capability ledger closure: tracked machine-readable capability and promotion-state ledger is in `metadata/gogny_capability_ledger.json`. The ledger makes the branch-state matrix consumable by governance and records force families, Coulomb branches, physics variants, and Cr/Sn/Zr/Dy/Pb-style coverage as `cpu_baseline`, `fallback_boundary`, `shadow_debug`, `opt_in_candidate`, `promoted_default`, `rejected`, or `missing_case`. The HFB-82 coverage check `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny` reports `Coverage gaps: 2/25`; the remaining missing strict Gogny targets are neck/fission and THO/projection. The ledger explicitly rejects fallback-only, shadow-only, and row-drifting opt-in paths as speedup/default-promotion evidence.

2026-05-02 HFB-86 density-mirror retest: tracked machine-readable evidence is in `metadata/hfb86_density_mirror_evidence.json`. HFB-86 makes no source change and keeps `densit_host_mirror_ro_only` as the unguarded large-fast default, but retests the existing guarded `HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1` path on top of the current stream4 queue-balanced fast-large profile. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings. Required smoke `python tools/gpu_serial_run.py --name hfb86-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb86_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `16.1 s`, `ehfb=-542.724908`, H2D/D2H `0.172/15.398 MiB`). Zr100 queue-balanced `ro`-only control `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1 HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1 ... --case zr100_n20_gogny_nocoul --profile stream4-fast-large-candidate --output-root audit_runs/hfb86_zr100_stream4_balanced_roonly_20260502` completes in `179.7 s`, `ehfb=-1096.280225`, H2D/D2H `2.323/6.567 MiB`; the guarded `mirror_none` repeat `audit_runs/hfb86_zr100_stream4_balanced_mirror_none_20260502` completes in `177.7 s`, same energy, H2D/D2H `2.323/4.850 MiB`, and suite compare reports rows `46/46` versus the `ro`-only control, speedup `1.011`, sustained GPU, active10 `90.8`, max memory `4801 MiB`. Zr100 final-observable/component comparison versus the accepted HFB-45 queue-balanced artifact has `overall_max_abs_diff_vs_hfb45=6.273e-09`, with selected pairing, kinetic, spin-orbit, finite-range direct/exchange/total/pairing, and total-energy deltas at `0.000e+00` versus the current `ro`-only control. Sn120 queue-balanced `ro`-only control `audit_runs/hfb86_sn120_stream4_balanced_roonly_20260502` completes in `318.2 s`, `ehfb=-1385.166935`, H2D/D2H `2.393/9.297 MiB`, rows `94/96`, row status `1`; the guarded `mirror_none` repeat `audit_runs/hfb86_sn120_stream4_balanced_mirror_none_20260502` completes in `317.7 s`, same energy, H2D/D2H `2.393/5.749 MiB`, same inherited rows `94/96`, and suite compare reports rows `94/94` versus the `ro`-only control, speedup `1.002`, sustained GPU, active10 `95.1`, max memory `4801 MiB`. Sn120 `ro`-only versus `mirror_none` final-observable comparison has `overall_max_abs_diff_vs_ro=1.137e-11` and selected component deltas `0.000e+00`. Interpretation: the previous Sn120 late `mirror_none` crash did not reproduce and density `ro` mirror traffic can be removed in this guarded opt-in without new final-observable/component drift, while D2H drops by `1.717 MiB` on Zr100 and `3.548 MiB` on Sn120. HFB-86 still does **not** promote `mirror_none`: Sn120 remains at the inherited strict reference-row boundary, the timing gains are tiny and not enough for a broad speedup claim, and after `densit.ro` is removed the dominant transfer sites are still `gamdel.brout_no_mixing*` and `gamdel.brin_cpu_mix`. The next narrower target is either a current CPU-authoritative Sn120 row-policy refresh before any mirror-none promotion, or removal of the remaining brout/brin fallback bridges.

2026-05-02 HFB-87 Broyden numerics policy guard: tracked machine-readable evidence is in `metadata/hfb87_broyden_numerics_policy.json`. HFB-87 separates production GPU Broyden reductions from CPU-compatible debug bridges by changing `code/src/hfbtho_gpu_kernels.cu` so `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NORM=1` and `HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1` are honored only when an explicit debug context is present: `HFBTHO_READ_WEL_BROYDEN_TRACE=1` or `HFBTHO_READ_WEL_DEVICE_BROYDEN_DEBUG_BRIDGE=1`. Normal GPU Broyden remains the production path and still uses device residual update, cuBLAS norm/dot reductions, device history vectors, and the existing small host beta inversion. Build `make -C code/src all USE_GPU=1 -B` succeeds with existing CUDA unused-variable warnings; required smoke `python tools/gpu_serial_run.py --name hfb87-cr50-nocoul-smoke -- python tools/gogny_truth_set.py run --case cr50_d1s_n08_nocoul --mode gpu-audit --output-root audit_runs/hfb87_cr50_nocoul_smoke_20260502` passes (`status=0`, `ended_without_errors`, `21.9 s`, `ehfb=-542.724908`, sustained GPU, H2D/D2H `0.177/21.037 MiB`). Default READ boundary remains CPU-owned and row-clean: `python tools/gpu_serial_run.py --name hfb87-read-default-boundary -- python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json run --case cr50_read_n08_nocoul --mode gpu-audit --reference-root audit_runs/hfb61_cr50_read_cpu_20260501/cpu-gogny --output-root audit_runs/hfb87_read_default_boundary_20260502` -> `58/58`, row status `0`, `4.4 s`, `ehfb=-542.511204`, H2D/D2H `0.000/0.000 MiB`. Guard check without debug context, `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1 ... --output-root audit_runs/hfb87_read_cpu_numerics_without_debug_20260502`, reproduces the normal rejected READ/WEL device-Broyden path (`56/58`, row status `1`, `5.0 s`, H2D/D2H `18.523/2.281 MiB`) and emits no `READ_WEL_BROYDEN_CPU_NUMERICS`/`CPU_NORM` lines, proving the host bridge did not silently activate. Explicit debug trace, `HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD=1 HFBTHO_GOGNY_READ_WEL_DEVICE_BROYDEN=1 HFBTHO_READ_WEL_DEVICE_BROYDEN_CPU_NUMERICS=1 HFBTHO_READ_WEL_BROYDEN_TRACE=1 HFBTHO_READ_WEL_BROYDEN_TRACE_START=14 HFBTHO_READ_WEL_BROYDEN_TRACE_END=17 ... --output-root audit_runs/hfb87_read_cpu_numerics_debug_trace_20260502`, still emits `READ_WEL_BROYDEN_CPU_NUMERICS ... used=1` lines and remains validation-only (`56/58`, row status `1`, `5.0 s`, H2D/D2H `18.523/2.281 MiB`). Final-observable/component comparison against the HFB-61 CPU READ reference has `overall_max_abs_diff_vs_cpu=2.128e-09`; selected pairing, kinetic, spin-orbit, finite-range direct/exchange/total/pairing, and total-energy deltas are `0.000e+00`. HFB-87 therefore closes a governance/promotion-policy gap, not the READ/WEL strict-row drift: CPU-compatible Broyden bridges can be used for explicit debug regression evidence, but production evidence must not silently rely on them, and READ/WEL device-Broyden remains rejected for speedup/default/residency promotion until strict rows pass.

2026-05-02 HFB-92 final reporting and THO/projection boundary: tracked machine-readable evidence is in `metadata/hfb92_final_reporting_boundary.json`, and `metadata/gogny_capability_ledger.json` now carries an explicit `final_reporting_boundary` section. HFB-92 makes no solver source change and requires no GPU-local run because it classifies existing coverage and publication boundaries. The coverage check `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'Coverage gaps|tho-projection|final-observables|physics-variant'` reports `Coverage gaps: 2/25`, with `physics-variant final-observables` ready (`23` strict Gogny cases, `21` usable baselines) and `physics-variant tho-projection` still `missing_case` (`0` strict Gogny cases). Policy result: final-observable comparison coverage is validation/reporting coverage, not hot-loop GPU residency. One-shot CPU `thoout` formatting, scalar reporting, and post-loop validation artifacts may remain final-only CPU tails if explicitly labeled and if they do not feed subsequent iterations or dominate a repeated workflow. Repeated or performance-relevant final-observable/post-processing work must be ported or separately gated before publication-scope residency claims. Strict Gogny THO/projection-like workflows remain outside the promoted Gogny envelope until a representative strict Gogny baseline exists and passes row, final-observable, component, timing, transfer, and residency gates; the existing `ni90_n20_tho` common-workflow guard remains non-strict-Gogny fallback evidence only.

2026-05-02 HFB-93 launch/stream/allocation speed-layer boundary: tracked machine-readable evidence is in `metadata/hfb93_launch_stream_speed_layer.json`, and `metadata/gogny_capability_ledger.json` now carries a `speed_layer_boundary` section. HFB-93 makes no solver source change because the accepted speed-layer mechanism already exists as an opt-in: `HFBTHO_HFBDIAG_BATCH_STREAMS=4`, `HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1`, and `HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1`. Accepted large-D1S evidence remains HFB-45/HFB-86 scoped: Zr100 queue-balanced stream4 finished `186.5 s`, `46/46` rows, active10 `90.4%`, sustained GPU, H2D/D2H `2.323/6.567 MiB`, improving over queue-all by `1.075x` and over the prior stream4 practical best by `1.047x`; Sn120 queue-balanced stream4 finished `330.1 s`, `94/94` rows, active10 `95.2%`, sustained GPU, H2D/D2H `2.393/9.297 MiB`, improving over queue-all by `1.084x`; the recorded run_000014-style stream4+combined evidence is `350.8 s`, sustained, H2D/D2H `2.393/8.364 MiB`, but needs a current-source rerun before default promotion because the old extracted reference still carries a known row-count mismatch. CUDA graphs are not implemented or accepted, guarded `mirror_none` is residency-clean but only gives tiny same-build timing gains (`179.7 -> 177.7 s` on Zr100 and `318.2 -> 317.7 s` on Sn120), and the remaining brout/brin bridges are still named transfer/orchestration blockers. This is an opt-in speed-layer milestone for tested large even-even no-Coulomb D1S paths, not a default-promotion claim and not evidence for fallback, row-drifting, READ/WEL, blocking, finite-temperature, constraint, THO/projection, or non-D1S variants.

2026-05-02 HFB-94 publication full-suite promotion gate: tracked machine-readable evidence is in `metadata/hfb94_publication_promotion_gate.json`, and `metadata/gogny_capability_ledger.json` now carries a `publication_promotion_gate` section. HFB-94 does not launch a long GPU campaign because the safe preflight gates reject publication-grade promotion now: `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json coverage --scope gogny | rg 'Coverage gaps|missing_case|force-family|physics-variant|large-even-even|small-even-even|final-observables'` still reports `Coverage gaps: 2/25` with missing strict Gogny neck/fission and THO/projection targets, and `python tools/gogny_truth_set.py --manifest tools/gogny_truth_set_broad_matrix_manifest.json campaign --profile stream4-fast-large-candidate --dry-run --output-root audit_runs/hfb94_publication_gate_dryrun_20260502` resolves `35` campaign cases, `27` of them fallback-expected. The concise accepted speedup table is limited to reviewed opt-in large D1S evidence: Zr100 `591.9 -> 186.5 s` (`3.174x`, `46/46`, sustained, active10 `90.4%`, H2D/D2H `2.323/6.567 MiB`) and Sn120 `1243.5 -> 330.1 s` (`3.767x`, `94/94`, sustained, active10 `95.2%`, H2D/D2H `2.393/9.297 MiB`); run_000014-style `350.8 s` remains composition evidence needing a current-source rerun before promotion. No fallback-only timing, row-drifting opt-in, debug shadow, CUDA-graph, allocation-lifetime, mirror-none, or unreviewed golden artifact is promoted. The next gate is to resolve missing strict coverage and non-promoted residency boundaries, then run the final full matrix one case at a time through serialized GPU validation with component/final-observable comparisons.

2026-05-02 HFB-85 Coulomb branch promotion matrix closure: tracked machine-readable evidence is in `metadata/hfb85_coulomb_branch_promotion_matrix.json`, and `metadata/gogny_capability_ledger.json` now carries a `coulomb_branch_promotion_matrix` section. HFB-85 makes no solver source change and launches no new material GPU jobs because it consumes accepted serialized artifacts from HFB-14, HFB-35/HFB-39, HFB-48, and HFB-50. Every required branch now has a branch-local classification: `icou=0` remains the only promoted default Coulomb-branch scope for eligible D1S no-Coulomb core; `icou=-5` is a branch-local repaired Cr50 Gaussian candidate (`29/29`, final max diff `7.049e-12`, selected Coulomb component deltas `0`, H2D/D2H `0.165/7.877 MiB`); Pb208 `icou=-4` is branch-local Gaussian evidence (`39/39`, final max diff `1.137e-12`, Coulomb direct/exchange/total deltas `0`, H2D/D2H `0.519/11.297 MiB`); `icou=2` is row/component/final clean substitution evidence (`26/26`, final max diff `1.635e-10`); `icou=1` is final/component clean but row-caveated and slower; and `icou=-3,-2,-1` are row/final/component-clean CPU-owned fallback boundaries with H2D brout/brin synchronization traffic (`2.567/0.000`, `3.544/0.000`, and `2.893/0.000 MiB`). This closes Coulomb branch accounting only. It explicitly rejects fallback-only, row-caveated, or branch-local evidence as broad Coulomb-Gaussian speedup/default/residency promotion.

2026-05-02 HFB-83 cross-nucleus D1S production default gate: tracked machine-readable evidence is in `metadata/hfb83_cross_nucleus_d1s_default_gate.json`, and `metadata/gogny_capability_ledger.json` now carries a `cross_nucleus_d1s_default_gate` section. HFB-83 makes no solver source change and launches no new material GPU jobs because the existing serialized evidence safely rejects default promotion. The gate records Cr50 as clean small-D1S evidence (`67/67`, final max diff `0`, `26.0 s` versus CPU `28.7 s`, H2D/D2H `0.000/0.000 MiB`); Zr100 as passing opt-in large evidence (`186.5 s` accepted queue-balanced, current mirror-none `177.7 s`, `46/46` versus ro-only, final max diff versus HFB-45 `6.273e-09`, H2D/D2H `2.323/4.850 MiB`); Sn120 as accepted opt-in speed evidence in HFB-45 (`330.1 s`, `94/94`) but not current default-promotion evidence because HFB-86 still has the inherited `94/96` strict reference-row boundary; run_000014-style as composition evidence only until a current-source rerun resolves the old extracted-reference row mismatch; Pb208 as branch-local Coulomb-Gaussian evidence (`39/39`, final max diff `1.137e-12`), not no-Coulomb default proof; and Dy152 as correctness-clean CPU-owned constrained fallback (`40/40`, final max diff `0`, H2D/D2H `0.000/0.000 MiB`). The cross-nucleus default gate therefore fails, and D1S production defaults remain unpromoted beyond the previously accepted eligible scopes.

2026-05-02 HFB-84 non-D1S force-family promotion matrix: tracked machine-readable evidence is in `metadata/hfb84_non_d1s_force_family_promotion_matrix.json`, and `metadata/gogny_capability_ledger.json` now carries a `non_d1s_force_family_promotion_matrix` section. HFB-84 makes no solver source change and launches no new material GPU jobs because existing serialized evidence is already sufficient to reject promotion. D1, D1p, and D1N each have a branch-local CPU baseline and guarded GPU-audit fallback with clean rows/final observables and recorded residency/timing (`D1`: `5.7 s`, `24/24`, final max diff `2.615e-12`, H2D/D2H `1.997/6.454 MiB`; `D1p`: `5.2 s`, `24/24`, final max diff `1.558e-11`, H2D/D2H `1.997/6.454 MiB`; `D1N`: `5.9 s`, `26/26`, final max diff `9.550e-12`, H2D/D2H `2.160/6.991 MiB`). These are CPU-owned fallback boundaries, not GPU finite-range residency or speedup. The rejected D1 unguarded candidate remains the clearest implementation target because it ended cleanly with `24/24` row shape but wrong physics (`ehfb=-534.388673` versus CPU `-456.375807`, `energy_diff=-78.012866`). READ is CPU-authoritative and row-clean on the default boundary (`58/58`, `4.5 s`, H2D/D2H `0.000/0.000 MiB`), while the HFB-99 default-off device loop is final/component clean but strict-row drifting and slower (`56/58`, `14.0 s`, H2D/D2H `0.496/15.161 MiB`). The promotion decision is therefore explicit: no non-D1S force-family default, speedup, or completed GPU-residency claim is accepted; future finite-range parameter sets must get their own CPU baseline, GPU candidate, component comparison, residency trace, timing, and promote/reject decision.

Covered truth-set targets are validation coverage only; they do not automatically prove GPU ownership or wall-time improvement. Current default GPU residency remains limited to eligible D1S even-even zero-temperature paths. Non-D1S force families, `READ`/restart, constraints, blocking, THO/projection-like cases, pairing-regularized/TMR extras, and most finite-temperature behavior remain CPU-owned, fallback, opt-in, or debug-only boundaries unless a narrower issue records physics, residency, and timing evidence.

Before any broader default promotion, the remaining evidence gaps are force-specific GPU finite-range validation for `D1`, `D1p`, `D1N`, and `READ`; GPU-resident negative Coulomb-Gaussian validation beyond accepted Pb208 `icou=-4` and Cr50 `icou=-5`; constrained trajectory/value gates; restart-vs-scratch gates; automatic blocking candidate-score evidence; finite-temperature thermal-loop ownership and strict-row opt-in gates; and broader large-D1S production coverage. Fallback parity and zero-transfer CPU-boundary results do not count as GPU-residency progress.

## Phase Plan

| Phase | Target | Main tasks | Validation gate | Expected speedup impact |
|---|---|---|---|---:|
| 0 | Freeze a Gogny truth set | Select representative inputs for every Gogny variant, record CPU and current-GPU baselines, store summaries and logs. | All baselines reproducible one-by-one without crashes. | None, but prevents false wins. |
| 1 | Instrument variant-aware residency | Add per-iteration ownership and transfer labels for HFB, `rk/ak`, density, Gogny fields, Broyden, constraints, blocking, temperature, final observables. | Each run reports time, memory, active GPU percentage, burst/sustained shape, and top transfer sites. | None directly. |
| 2 | Finish even-even large zero-temperature residency | Replace large-HFB CPU ownership with a device-resident path that does not download full qp columns. | `run_000014` and another large D1S case match CPU and beat 434 s. | High, likely 15-30 percent beyond current best. |
| 3 | Device-owned `rk/ak` and qp metadata | Keep qp vectors, `Kqp`, `Kpwi`, active ranges, occupations, and `rk/ak` authoritative on device. | No `expect_fr.rk/ak` uploads and no broad `hfbdiag.RVqp/RUqp` transfers in steady iterations. | High, likely 10-25 percent. |
| 4 | GPU Broyden for large Gogny | Move large-case Broyden history, residuals, norms, and mixing to GPU after HFB consumes device `brin`. | Remove `gamdel.brout_cpu_fallback_mix` while preserving convergence history. | Medium to high, likely 5-15 percent. |
| 5 | Fuse finite-range trace and field bookkeeping | Fuse/reuse reductions for finite-range energies, fields, trace products, and packed output where possible. | Energy components match, `expect()` time and launch gaps shrink. | Medium, likely 5-15 percent. |
| 6 | Coulomb option parity | Cover `icou=-5,-4,-3,-2,-1,0,1,2` with device fields/traces or documented scalar CPU tails. | Pb208-like Coulomb-Gaussian and substitution cases match. | Variant-dependent, high for Gaussian Coulomb. |
| 7 | Constraint and fission residency | Move constraint tails, Lagrange updates, neck/fragment observables, and collective constraint reductions to GPU. | Constrained trajectory and final multipoles match CPU. | Medium for fission surveys, small for unconstrained runs. |
| 8 | Odd-A and odd-odd blocking | Keep blocked-candidate scoring, overlap selection, and blocked-block qp data GPU-resident. | Specific and automatic blocking choose the same physical candidate as CPU. | Medium to high for blocking surveys. |
| 9 | Finite-temperature Gogny | Move Fermi occupations, entropy/free-energy terms, and temperature-coupled density updates to GPU. | Free energy, entropy, occupations, and particle numbers match CPU. | High for thermal scans. |
| 10 | WEL/restart/READ paths | Rehydrate saved finite-range matrices, qp metadata, densities, and Broyden state onto device after input. | Restarted and scratch runs converge to the same solution. | Medium, essential for production usability. |
| 11 | Final observables and extras | Port or isolate canonical basis, final `hfbdiag(it,1)`, projection/collective outputs, localization, and reporting. | Final detailed `thoout` blocks match CPU; steady-loop speed not regressed. | Low for one run, high for workflows dominated by post-processing. |
| 12 | Production default hardening | Make supported Gogny GPU paths default, leave precise kill switches, and add CI-style regression scripts. | Full Gogny matrix passes one-by-one with logged timing and memory. | Enables safe production. |

## Phase Details

### Phase 0: Gogny Truth Set

Create a permanent Gogny validation matrix. This is the anchor that prevents us from optimizing only one happy path.

Required cases:

| Slot | Required example | Purpose |
|---|---|---|
| Small even-even D1S | Cr50-like small basis | Fast correctness smoke test. |
| Large even-even D1S | `run_000014`-like | Main performance target. |
| Deformed heavy Gogny | Dy152-like | Tests deformation and larger block structure. |
| Heavy Coulomb Gaussian | Pb208 with `icou=-4` or stricter | Tests Coulomb-Gaussian fields and traces. |
| Coulomb substitution | `icou=1` or `icou=2` | Tests non-Gaussian Coulomb branch. |
| Constrained quadrupole | one D1S constrained case | Tests Lagrange and multipole state. |
| Neck/fission | Pu-like or fission fragment case | Tests neck and fragment paths. |
| Odd neutron | specific and auto blocking | Tests neutron blocked-block ownership. |
| Odd proton | specific and auto blocking | Tests proton blocked-block ownership. |
| Odd-odd | one neutron plus proton blocking case | Tests coupled blocking logic. |
| Finite temperature | D1S with nonzero temperature | Tests occupations, entropy, free energy. |
| WEL/restart | scratch plus restart pair | Tests device rehydration. |
| Weak pairing | near pairing collapse | Tests numerical stability and selection logic. |
| THO/projection if used | representative production input | Tests final workflow coverage. |

For every case, record:

- input file and executable hash
- CPU wall time
- current default-GPU wall time
- GPU memory minimum, maximum, and delta
- GPU active percentage and burst/sustained classification
- top H2D and D2H transfer sites
- final energy and component-energy diffs
- row count and convergence reason
- final physical selections, including blocked level and constraint values

### Phase 1: Variant-Aware Instrumentation

The existing transfer audit already found the dominant large-Gogny bridges. The next version should label ownership by physics role, not only by copy site.

Add or standardize log sections:

- `[GOGNY_TIMING] hfbdiag`, `densit`, `expect`, `field`, `gamdel`, `broyden`, `final_observables`
- `[GOGNY_GPU_MEM]` minimum, maximum, allocation failures, and peak owner
- `[GOGNY_TRANSFER_TOP]` sorted per case and per iteration window
- `[GOGNY_RESIDENCY]` owner flags for `brin`, qp vectors, `rk/ak`, densities, fields, `brout`, Broyden
- `[GOGNY_VARIANT]` force, `icou`, temperature, constraints, blocking mode, WEL/restart, THO/projection flags

This phase should also make the "burst nature" visible:

- sample GPU utilization at consistent intervals
- record kernel launch gaps if possible
- distinguish memory copies from CPU compute gaps
- classify GPU shape as sustained, bursty due to CPU ownership, bursty due to small kernels, or bursty due to synchronization

### Phase 2: Large HFB Device Residency

This is the biggest remaining architectural gate for the large Gogny path.

Current lesson:

- Enabling large GPU HFB by itself is not enough.
- A mode that downloads many qp columns can be correct but slower.
- Higher GPU utilization is not a success metric unless wall time improves and transfers shrink.

Required design:

- build HFB blocks from device `brin`
- diagonalize blocks on GPU
- keep eigenvectors/eigenvalues on GPU
- produce only scalar status and minimal convergence metadata on CPU
- compute active qp ranges and `Kqp/Kpwi` on GPU
- expose a debug-only shadow mode that downloads selected columns for comparison

Do not promote this phase until:

- no full qp-column D2H occurs in steady iterations
- no `iter.rk/ak` upload is needed after HFB
- density and `rk/ak` can consume device qp state directly
- the large D1S case is faster than the 434 s default baseline

Expected result:

- first successful implementation target: `330-370 s` on `run_000014`-like large D1S
- stretch target after cleanup: `300-340 s`

### Phase 3: Device-Owned QP, `rk`, and `ak`

This phase turns the HFB output into the finite-range input without returning through host arrays.

Tasks:

- keep `RVqp/RUqp` and qp metadata synchronized in persistent device buffers
- build `rk/ak` on device from active qp columns
- keep `ka/kd`, blocking masks, and active ranges device-visible
- make finite-range `expect()` consume device `rk/ak`
- keep CPU `rk/ak` only for shadow mode, final output, or explicit debug

Validation:

- compare one-block, whole-isospin, and whole-run `rk/ak`
- verify density normalization and particle number
- verify finite-range energy traces against CPU
- verify weak-pairing edge cases

Expected result:

- remove the recurring `expect_fr.rk/ak` uploads
- reduce CPU/GPU sawtooth gaps
- improve large D1S runtime by another `10-25 percent` if paired with Phase 2

### Phase 4: GPU Broyden for Large Gogny

The small/device-HFB finite-range path now uses GPU Broyden in steady iterations. The large finite-range path still has a CPU Broyden bridge in the audited large case. This should be solved only after device HFB can consume device `brin`; otherwise GPU Broyden still has to hand the mixed vector back to CPU.

Tasks:

- keep `brout`, residuals, Broyden history, norms, and mixed `brin` on device
- implement device reductions for Broyden scalar products
- preserve existing damping, reset, and convergence behavior
- make CPU Broyden a shadow/debug fallback, not the default large path

Validation:

- compare residual norms iteration by iteration
- compare Broyden reset behavior
- compare convergence row count and final energy
- stress near-convergence and non-convergent runs

Expected result:

- remove `gamdel.brout_cpu_fallback_mix`
- reduce burst gaps caused by CPU mixing
- likely `5-15 percent` beyond the device-HFB and device-`rk/ak` path

### Phase 5: Gogny Trace and Field Fusion

Once ownership is correct, optimize launch structure and memory reuse.

Tasks:

- fuse finite-range field assembly with required trace products where safe
- reuse loaded Gaussian constants, density matrices, and packed field tiles
- avoid recomputing or reloading unchanged Gogny maps
- reduce small scalar synchronizations inside `expect()` and `gamdel()`
- evaluate CUDA graphs or persistent launch batches for the repeated iteration pattern

Validation:

- finite-range energy components match CPU
- direct, exchange, and pairing pieces remain separately testable
- shadow mode can isolate field and trace differences

Expected result:

- smoother GPU use
- `5-15 percent` additional improvement
- possible even-even large D1S target: `240-300 s`

### Phase 6: Coulomb Options

Gogny production cannot be called complete if only `icou=0` is fast.

Required coverage:

| `icou` | Branch | Required GPU work |
|---:|---|---|
| `-5` | direct, exchange, and pairing Coulomb by Gaussians | Full Gaussian Coulomb fields and traces on device. |
| `-4` | direct and exchange Coulomb by Gaussians | Device direct/exchange fields and traces. |
| `-3` | direct Gaussian, exchange Slater | Mixed Gaussian plus local Slater ownership. |
| `-2` | direct substitution, exchange Gaussian | Preserve substitution path and Gaussian exchange. |
| `-1` | direct Coulomb force only by Gaussians | Device direct field and energy. |
| `0` | no Coulomb | Already the cleanest baseline. |
| `1` | direct substitution | Local/direct CPU legacy branch must be GPU-owned or isolated. |
| `2` | direct substitution plus Slater exchange | Device local exchange reduction. |

Validation:

- Pb208-like heavy Coulomb case
- one deformed Coulomb case
- energy component comparisons for `ecodi`, `ecoex`, and pairing Coulomb where active

Expected result:

- small impact for `icou=0`
- high impact for heavy Gaussian Coulomb workflows
- required for confidence that all Gogny forms are covered

### Phase 7: Constraints, Neck, and Fission Paths

Constraints are not a side detail in nuclear DFT production. They drive fission paths, PES scans, and collective coordinates.

Tasks:

- move constraint moments and tails to device reductions
- keep Lagrange update inputs scalar or device-owned
- port neck constraints and fragment-property reductions
- keep deformation and multipole reporting consistent with CPU
- ensure constrained paths do not force full `brout` or density readback each iteration
- HFB-88 status: current Dy152 constrained correctness is row-clean only through the CPU-owned fallback boundary; `getLagrange`, constraint-tail Broyden data, neck constraints, and fragment-property reductions still need separate device ownership work before Phase 7 can become residency progress.

Validation:

- one quadrupole-constrained Gogny trajectory
- one neck/fission input
- iteration-by-iteration constraint values and final multipoles
- same convergence direction and no artificial oscillation from GPU ordering

Expected result:

- moderate per-run speedup
- large workflow speedup for PES/fission sweeps
- removes one major reason GPU defaults are currently gated

### Phase 8: Odd-A and Odd-Odd Blocking

Blocking is both a physics-selection problem and a data-ownership problem. Correctness means choosing the same state, not merely matching a final energy after choosing a different blocked candidate.

Tasks:

- keep overlap scoring on GPU for each blocked block
- keep candidate lists, active qp metadata, and blocked masks device-visible
- avoid broad host qp-column pullbacks for the blocked block
- support specific blocking and automatic blocking
- support odd neutron, odd proton, and odd-odd cases
- preserve final blocked-state reporting with one final output readback

Validation:

- compare blocked candidate scores
- compare selected `k0`, blocked level, parity/signature labels, and final energy
- run specific and automatic blocking
- test weak-pairing cases where candidate ordering is fragile

Expected result:

- medium speedup for one odd run
- high speedup for automatic blocking scans
- essential before saying all Gogny production forms are default-GPU safe

### Phase 9: Finite-Temperature Gogny

Finite temperature changes the ownership problem because occupations are no longer simple zero-temperature selections.

Tasks:

- compute Fermi occupations on GPU
- keep `fn_T/fp_T` device-owned
- compute entropy and free-energy terms on GPU
- update density and pairing density from thermal occupations without host refresh
- preserve chemical-potential search and particle-number accuracy
- support finite-temperature blocking interactions explicitly

Validation:

- compare occupations, entropy, free energy, particle numbers, and final `ehfb`
- run several temperatures, including low-temperature limit and a hotter case
- ensure zero-temperature path is not regressed

Expected result:

- high speedup for thermal scans
- likely `2.5x-4.5x` vs CPU thermal Gogny once common residency phases are complete

### Phase 10: WEL, Restart, and `READ`

Restart support is a production feature. It should be treated as device rehydration, not as a reason to stay CPU-owned forever.

Tasks:

- after reading saved state, mirror finite-range matrices and maps to device
- rebuild or load device qp metadata consistently
- decide whether Broyden history is restored on device or intentionally restarted
- support `READ` without stale host/device finite-range constants
- add restart-pair tests: scratch to convergence, restart from saved state, compare final result

Validation:

- restarted run matches scratch final result
- no duplicate finite-range matrix-element build unless intentional
- device constants are valid after read/restart

Expected result:

- moderate performance impact for single runs
- high usability impact for long production campaigns

### Phase 11: Final Observables and Post-Processing

Final observables are not always the steady-loop bottleneck, but for full workflow acceleration they must be classified.

Tasks:

- isolate final-only CPU readbacks from steady-loop readbacks
- port final finite-range traces that are repeated at convergence
- decide whether canonical-basis rebuild should be GPU-resident or final-output-only CPU
- cover projection, localization, collective inertia, and fragment reporting if they are part of the Gogny workflow
- ensure detailed `thoout` blocks match CPU

Validation:

- final energy table and detailed components match CPU
- projection/collective outputs match for enabled cases
- no steady-loop transfer regression

Expected result:

- small for normal one-shot HFB if final output is cheap
- potentially high for projection-heavy or collective workflows

## Expected Speedup Bands

These are planning numbers, not promises. They should be replaced by audited measurements after each phase.

| Path | Current/target | Expected outcome |
|---|---:|---|
| Large even-even D1S, reproducible current best | 399.9 s | About `3.11x` faster than the 1243.5 s CPU-Gogny control. |
| Large even-even after correct device-HFB | 330-370 s | Removes CPU-owned HFB and avoids qp-column D2H. |
| Large even-even after device `rk/ak` plus GPU Broyden | 270-330 s | Removes major steady bridges and CPU mixing gaps. |
| Large even-even after trace/launch fusion | 240-300 s | Smoother GPU use, fewer orchestration gaps. |
| Mature even-even no-Coulomb Gogny | 220-280 s | Roughly `4x-5x` vs current CPU-Gogny control if convergence remains comparable. |
| Heavy Coulomb-Gaussian Gogny | Variant-dependent | Could approach even-even gains if Gaussian Coulomb fields stay resident. |
| Constrained/fission Gogny | Variant-dependent | Biggest benefit in scans, not necessarily one constrained point. |
| Automatic blocking Gogny | Variant-dependent | Speedup grows with number of candidate solves avoided or accelerated. |
| Finite-temperature Gogny | Variant-dependent | High potential after occupations and entropy are device-owned. |

The final asymptotic speedup is limited by:

- serial parts of diagonalization and convergence control
- CPU-only final output if left unported
- small basis cases where launch overhead dominates
- memory capacity and allocation churn
- numerical stability requirements that force shadow checks during development

## Non-Negotiable Validation Gates

No Gogny GPU mode should become default for a variant until these pass:

- final `ehfb` within documented tolerance against CPU-authoritative baseline
- component energy block matches, not only total energy
- particle numbers and density normalization match
- finite-range direct, exchange, and pairing traces match in shadow mode
- constraints match for constrained runs
- blocked candidate selection matches for blocked runs
- entropy/free energy and occupations match for finite-temperature runs
- restart result matches scratch result for restart paths
- no new NaNs in density, fields, or HFB diagonalization
- no slower "GPU" path is promoted just because utilization looks smoother

Recommended tolerances:

- use existing printed precision and baseline tolerances for accepted regression cases
- start strict for shadow kernels, usually near roundoff for field/pack comparisons
- allow documented last-digit differences only after component-level review
- treat row-count changes as suspicious until final fields and convergence cause are understood

## Development Kill Switches and Debug Modes

Keep precise environment switches while widening defaults:

| Switch class | Purpose |
|---|---|
| `HFBTHO_GOGNY_GPU=0` | Disable Gogny GPU fields for emergency fallback. |
| `HFBTHO_GOGNY_GPU_SHADOW=1` | Compare CPU and GPU finite-range fields/packing. |
| `HFBTHO_DENSIT_GPU_LARGE=0` | Disable large-basis GPU density if needed. |
| `HFBTHO_BRPACK_GPU_LARGE=0` | Disable large finite-range GPU `brout` pack. |
| `HFBTHO_RKAK_DEVICE_BUILD=0` | Disable the default device rebuild of `rk/ak` from resident QP buffers. |
| `HFBTHO_GOGNY_GPU_BROYDEN=0` | Disable default GPU Broyden for device-HFB-owned Gogny paths. |
| `HFBTHO_QPVEC_COLUMN_SHADOW=1` | Debug-only selected-column large-HFB shadow; use `HFBTHO_QPVEC_ITER`, `HFBTHO_QPVEC_IT`, `HFBTHO_QPVEC_IB`, and `HFBTHO_QPVEC_COLUMN` to select the CPU-vs-GPU comparison point. This deliberately disables the large metadata batch, so it validates the per-block selected-column debug path rather than the production queue-all path. |
| large-HFB device switches | Keep opt-in until the no-full-qp-D2H design is faster and validated. |
| transfer/timing audit switches | Always available for one-by-one full-suite investigations. |

The philosophy should be:

- default-on only after correctness and speed are both proven
- opt-in for experimental residency work
- shadow mode before takeover
- CPU fallback retained until a variant has a complete truth set

## One-by-One Command Examples

Preferred single entry point:

```bash
python3 tools/gogny_truth_set.py campaign \
  --profile stable-core \
  --output-root audit_runs/manual_campaign_stable_core
```

Fast large-case candidate using the same interface:

```bash
python3 tools/gogny_truth_set.py campaign \
  --profile fast-large-candidate \
  --output-root audit_runs/manual_campaign_fast_candidate
```

Experimental stream4 large-HFB candidate using the same interface:

```bash
python3 tools/gogny_truth_set.py campaign \
  --profile stream4-large-hfb-candidate \
  --output-root audit_runs/manual_campaign_stream4_large_hfb
```

Experimental stream4 plus fast combined candidate:

```bash
python3 tools/gogny_truth_set.py campaign \
  --profile stream4-fast-large-candidate \
  --output-root audit_runs/manual_campaign_stream4_fast_large
```

Opt-in stream4 queue-all HFB submission experiment:

```bash
env HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1 \
  python3 tools/gogny_truth_set.py campaign \
    --profile stream4-fast-large-candidate \
    --output-root audit_runs/manual_campaign_stream4_fast_large_queue_all
```

Opt-in stream4 queue-all plus greedy stream-balance experiment:

```bash
env HFBTHO_HFBDIAG_BATCH_QUEUE_ALL=1 \
    HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE=1 \
  python3 tools/gogny_truth_set.py campaign \
    --profile stream4-fast-large-candidate \
    --output-root audit_runs/manual_campaign_stream4_fast_large_queue_balance
```

The `campaign` command is the recommended method going forward. It still runs cases one by one, but it now uses capability-based planning rather than nucleus-name-specific dispatch:

- case planning is derived from namelist features such as shell count, constraints, blocking, temperature, restart/WEL, Coulomb branch, pairing regularization, and TMR pairing
- audited references come from the external catalog in `tools/gogny_reference_catalog.json`
- machine-readable capability class, support tier, fallback expectation, and fallback reason are recorded in `campaign_plan.tsv` and `suite_summary.tsv`
- the declared support tiers and capability classes are documented in `tools/gogny_support_matrix.json`
- experimental large-HFB campaign profiles can add `HFBTHO_HFBDIAG_BATCH_STREAMS=4` without changing the capability-based dispatch logic
- the broader repo-native feature matrix can be exercised through `tools/gogny_truth_set_broad_matrix_manifest.json`

Early broad-matrix capability smoke results on 2026-04-23:

These are HFBTHO capability/fallback smokes, not all Gogny-residency evidence. Some inputs in `tools/gogny_truth_set_broad_matrix_manifest.json` use Skyrme-style functionals and are included to verify the common campaign resolver and conservative fallback behavior across production-like HFBTHO workflows.

- `ca47_block_all` completed under the unified `stable-core` campaign with `support_tier=unpromoted-runtime-fallback`, matched the extracted reference final energy exactly, and preserved the row count (`146/146`), but normalized iteration rows still differ (`rows_physics_diff_status=1`), so this older Skyrme blocking smoke does not count as Gogny publication evidence. HFB-12 later adds one explicit Gogny odd-neutron specific-blocking fallback baseline.
- `cr50_n12_temp` also completed under the same workflow with `support_tier=unpromoted-runtime-fallback`, but differed significantly from the extracted finite-temperature reference (`energy_diff=0.385529`, `41/28` rows). This confirms that finite-temperature remains outside the validated GPU-port envelope and should continue to be treated as unsupported for publication claims.
- `ni90_n20_tho` no longer crashes under the unified planner after the 2026-04-24 fallback-mode fix: `stable-core` and `stream4-fast-large-candidate` now resolve THO/projection-like cases to the conservative `gpu-audit` mode instead of the unstable large-basis GPU HFB path. A real `stable-core` rerun finished `ended_without_errors` in `277.4 s` with `ehfb=-782.273907`, matching the extracted reference energy. THO/projection remains explicitly unpromoted, but it is now routed through a safe common workflow rather than a known-bad large-path mode.
- Runtime self-protection was hardened after a manual forced-env THO audit exposed a remaining `gamdel()` fall-through: with `HFBTHO_HFBDIAG_GPU_LARGE=1`, `HFBTHO_DENSIT_GPU_LARGE=1`, `HFBTHO_GOGNY_GPU_BROYDEN=1`, and related large-path switches, the non-finite-range large CPU-pack fallback could still reach GPU Broyden with invalid device `brout/brin`. The branch now forces CPU mixing for that unsupported non-finite-range fallback and keeps THO/projection-like paths out of device-HFB/device-density ownership. The repeated forced-env Ni90 THO run completed with `status=0`, final `ehfb=-782.273907`, and transfer audit `H2D=0`, `D2H=0`, proving the raw binary no longer depends only on campaign routing for this guard.
- A traced `stream4-fast-large-candidate` Sn120 run on 2026-04-25 completed `ended_without_errors` in `367.1 s` with `ehfb=-1385.166935`, sustained GPU usage, `H2D=2.393 MiB`, and `D2H=8.364 MiB`. The new `[HFBDIAG_TRACE_BATCH_CUDA_WAVE]` and `[HFBDIAG_TRACE_BATCH_CUDA]` lines showed that the large early waves have summed per-lane `solve_ms` around `180-200 ms`, while the overlapped device critical path is only about `50-56 ms`; host submit plus host sync/copy remain another `70-90 ms` per batch call. That makes the next stream4 tuning target clearer: reduce host orchestration and synchronization overhead, not the already-overlapped solver kernels alone.
- The new `zr100_n20_gogny_nocoul` large D1S case gives the first independent large eligible nucleus beyond the Sn120/run_000014-style input with a CPU-authoritative comparator. The CPU-Gogny run completed in `591.9 s` with `ehfb=-1096.280224`; the stable conservative GPU run completed in `258.3 s`; the stream4+combined candidate completed in `195.3 s`; the full scalar-only device-side last-bound `alast` cleanup completed in `202.8 s`; and a follow-up compact-array compromise where GPU builds `enb` and the CPU sorts only that array completed in `198.6 s`. All latest GPU profiles match CPU with final printed-energy delta about `-1.0e-6`, `46/46` rows, and strict row-trajectory status `0`. The scalar-only cleanup keeps GPU usage sustained and reduces D2H from `6.689 MiB` to `6.445 MiB` by replacing the `0.244 MiB / 9 copies` broad `hfbdiag.alast_last_bound_metadata` bridge with one scalar result per call, but its simple repeated-min implementation costs about `3.8%` wall time versus the faster `195.3 s` run. The compact-array compromise still cuts that bridge in half to `0.122 MiB / 9 copies`, raises total D2H only to `6.567 MiB`, and is a better current performance/residency balance at only about `1.7%` slower than the fastest `195.3 s` run.

Stable and fallback-check examples:

```bash
python3 tools/gogny_truth_set.py run \
  --case dy152_d1s_n14_q20 \
  --mode gpu-large-device-expect-audit \
  --reference-root audit_runs/gogny_truth_set_phase7_audit_20260419/gpu-audit \
  --timeout-sec 1200 \
  --output-root audit_runs/manual_dy152_serial_check
```

```bash
python3 tools/gogny_truth_set.py run \
  --case pb208_d1s_n12_coul_gauss \
  --mode gpu-large-device-expect-audit \
  --reference-root audit_runs/gogny_truth_set_phase7_gpu_broyden_pb208_audit_20260420/gpu-audit \
  --timeout-sec 1200 \
  --output-root audit_runs/manual_pb208_serial_check
```

```bash
python3 tools/gogny_truth_set.py run \
  --case sn120_d1s_n20_nocoul \
  --mode gpu-large-device-audit \
  --reference-root audit_runs/gogny_truth_set_phase7_large_cpu_full_20260419/cpu-gogny \
  --timeout-sec 1800 \
  --output-root audit_runs/manual_sn120_stable_serial_check
```

Fast combined-path candidate example:

```bash
env \
  HFBTHO_GOGNY_LARGE_GPU_FIELD=1 \
  HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK=1 \
  python3 tools/gogny_truth_set.py run \
    --case sn120_d1s_n20_nocoul \
    --mode gpu-large-device-expect-audit \
    --reference-root audit_runs/gogny_truth_set_phase7_large_cpu_full_20260419/cpu-gogny \
    --timeout-sec 1800 \
    --output-root audit_runs/manual_sn120_combined_serial_check
```

`run_000014`-style large-D1S reproduction example:

```bash
cat >/tmp/run000014_manifest.json <<'EOF'
{
  "cases": [
    {
      "name": "run_000014",
      "namelist": "/mnt/i/AI/porting/HFBTHO/capsule-5389629_phase6_clean/data/outputs/reference_extracted/run_000014/hfbtho_NAMELIST.dat",
      "description": "Large even-even D1S no-Coulomb run_000014 extracted reference case",
      "tags": ["even-even", "zero-temp", "no-coulomb", "large", "performance"],
      "timeout_sec": 1800
    }
  ]
}
EOF

env \
  HFBTHO_GOGNY_LARGE_GPU_FIELD=1 \
  HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK=1 \
  python3 tools/gogny_truth_set.py --manifest /tmp/run000014_manifest.json run \
    --case run_000014 \
    --mode gpu-large-device-expect-audit \
    --reference-root data/outputs/reference_extracted \
    --timeout-sec 1800 \
    --output-root audit_runs/manual_run000014_serial_check
```

## Immediate Next Steps

The next implementation sequence should be:

1. Runtime capability gates for THO/projection-like large paths are now hardened at both planner and compiled-solver levels; remaining unsupported classes still need the same forced-env audit pattern before promotion claims.
2. Stream4 timing instrumentation for `HFBTHO_HFBDIAG_BATCH_STREAMS>1` is now in place, the independent Zr100 large-case rerun has a CPU-authoritative comparator, and guarded `mirror_none` now composes with stream4 plus queue balancing on both Zr100 and Sn120. The next evidence step is broader force-family coverage before any default-promotion claim.
3. Continue reducing stream4 host submit/sync overhead and decide whether the scalar-only `alast` cleanup, compact-array `enb` compromise, guarded `mirror_none`, or brout/brin bridge removal is the better default tradeoff. HFB-86 shows `mirror_none` improves residency and gives only tiny current-build timing wins, but the strict Sn120 reference-row boundary and remaining brout/brin D2H bridges keep the next code target on row-policy/current-reference refresh plus bridge ownership rather than broad density-copy promotion.
4. Remove the final-observable `expect_fr.rk/ak` boundary or document it as output-only if it is not performance relevant.
5. Re-run Sn120, run_000014-like large D1S, Cr50, Dy152, and Pb208 one-by-one after each solver/orchestration change.
6. Promote a path only if it passes the physics gate, removes the intended transfer bridge, and beats the current large-case timing baseline.
7. Expand the same ownership model to Coulomb, constraints, blocking, finite temperature, restart, and final observables in that order.

The reason for this order is simple: GPU Broyden, blocking, finite temperature, and constraints all become much easier and safer once the common even-even device-HFB plus device-`rk/ak` path is real and self-protected. The current runner already avoids known-bad large paths for unsupported capability classes; the compiled solver should enforce the same contract.

## Risk Register

| Risk | Why it matters | Mitigation |
|---|---|---|
| Correct but slower large-HFB GPU mode | Already observed when qp-column D2H increased. | Require no-full-qp-D2H before promotion. |
| Sn120-only promotion risk | The latest Sn120 opt-in is now faster than the previous default, but only the even-even no-Coulomb large case has full performance coverage. | Keep the path opt-in until Pb208 Coulomb-Gaussian, Dy152 constrained, run_000014-like large D1S, and repeat Sn120 pass. |
| Candidate mismatch in blocking | Different blocked state can invalidate physics even if final energy looks plausible. | Compare overlap scores and selected candidate, not only final energy. |
| Constraint drift | GPU reductions can change convergence path. | Track multipoles and Lagrange values iteration by iteration. |
| Finite-temperature particle-number drift | Occupation differences can feed back strongly. | Validate occupations and chemical-potential search separately. |
| Restart stale device constants | Read paths can overwrite host state without refreshing device state. | Add explicit device rehydration and restart-pair tests. |
| Bursty GPU misdiagnosed as transfer-only | Copy time is not currently the whole bottleneck. | Log CPU gaps, launch gaps, transfers, and ownership flags together. |
| Memory pressure on RTX 3060-class GPUs | Large basis plus persistent buffers can exceed 12 GiB. | Allocate lazily, reuse workspaces, log allocation sizes, and keep memory budgets per variant. |

## Definition of Done for All Gogny Cases

All Gogny cases can be considered on the extreme-speedup path when:

- every force/input form in the Gogny family has at least one CPU and GPU reference run
- even-even zero-temperature large Gogny is device-resident in steady state and materially faster than 434 s on the large audit case
- Coulomb options have explicit GPU validation
- constrained and fission paths do not force broad steady-loop host ownership
- odd-A and odd-odd paths preserve blocked candidate selection on GPU
- finite-temperature paths keep occupations, entropy, and density updates device-owned
- WEL/restart/READ rehydrate device state correctly
- final observables are either GPU-resident or documented as final-only CPU boundaries
- full-suite Gogny runs are executed one-by-one with timing, memory, utilization shape, and transfer summaries
- the default GPU behavior is enabled only for variants that pass the physics, residency, and performance gates
