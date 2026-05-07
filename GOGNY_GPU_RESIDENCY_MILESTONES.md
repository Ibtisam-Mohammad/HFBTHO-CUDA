# Gogny GPU Residency Milestones

Last updated: 2026-05-07

This is the concise working tracker for the Gogny GPU-residency effort. Keep
long experiment narratives in `metadata/*.json` and the historical
`GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md`; keep this file focused on current
state, exit criteria, and the next physics owner to move.

## Publication Goal

Bring the Gogny path to a publication-grade, default-safe GPU-resident
implementation for all supported Gogny nuclei and variants. The GPU should own
the hot fixed-point loop, while the CPU remains responsible only for setup,
policy decisions, final I/O/reporting, and explicitly documented scalar
boundaries.

Full residency means:

- No repeated hot-loop D2H/H2D ownership transfers of densities, finite-range
  matrices, quasiparticle arrays, `brout/brin`, or Broyden history.
- A single feature-based method works for any nucleus inside a capability
  class; nucleus-by-nucleus fallbacks are not publication progress.
- CPU and GPU agree on strict row trajectories unless a separately approved
  physics policy proves that a near-floor row-tail difference is nonphysical and
  non-promotional.
- Final observables, energy components, particle numbers, pairing gaps,
  Coulomb terms, entropy/free energy, constraints, and blocking labels match the
  CPU-authoritative baseline for the relevant variant.

## Current Truth

Source-of-truth files:

- `metadata/gogny_capability_ledger.json`
- `metadata/gogny_promoted_residency_evidence.json`
- `tools/gogny_truth_set_broad_matrix_manifest.json`
- `tools/gogny_publication_readiness_audit.py`
- `tools/gogny_support_matrix.json`
- `tools/gogny_solver_env_policy.json`

Refresh the top-line numbers with:

```bash
python3 tools/gogny_publication_readiness_audit.py
```

Current publication-readiness audit:

| Metric | Current value | Meaning |
|---|---:|---|
| Broad-manifest Gogny cases | 40 | Current tracked publication matrix. |
| Publication-ready promoted defaults | 5 | Three small D1S `icou=2` cases plus two large even-even no-Coulomb D1S cases. |
| Blocked cases | 35 | Still not publication-promotable. |
| Fallback-expected blockers | 31 | A CPU-owned or mixed fallback is still expected. |
| Not-promoted-default blockers | 35 | Case is not yet default-safe publication GPU support. |
| Strict publication completion | 12.5% | `5 / 40`; this is the only hard percentage. |

Engineering estimates below are planning estimates, not publication claims.
They should move only when checked metadata and gates move.

## Promotion Rules

A milestone is promoted only when all of these are true:

- A current-source CPU baseline exists and is referenced in the catalog.
- The GPU path is selected by capability/features, not by a hard-coded nucleus.
- At least two serialized GPU repeats pass strict rows, final observables,
  component checks, fatal-marker scans, and timing gates.
- Transfer audit shows no repeated hot-loop density or Broyden ownership copies.
- GPU activity is classified as sustained, bursty, or intentionally bounded.
- The environment switch is registered and policy-labeled; rejected no-go probes
  are not emitted by production profiles.
- The publication-readiness audit accepts the case as promoted-default support.

## Milestone Tracker

| ID | Milestone | Status | Completion estimate | Current evidence | Exit criterion | Next action |
|---|---|---|---:|---|---|---|
| M0 | Baselines, runner, telemetry, transfer audit, env policy | Done | 95% | Truth-set runner, reference catalog, support matrix, env registry, solver-env policy, publication audit exist. | New cases cannot enter without reference policy and switch classification. | Keep tests green and update references only with current-source evidence. |
| M1 | Scientific promotion governance | Done | 90% | HFB-304 through HFB-310 hardened default-path and publication gates. | No rejected/no-go path can become default silently. | Keep gate mappings current whenever a case is promoted. |
| M2 | Large even-even D1S no-Coulomb default residency | Promoted with branch limits | 80% | Zr100 and Sn120 gates are publication-ready; speedup about 2.8-3.1x versus CPU controls. | Broaden to more large nuclei and keep stream/queue balance reproducible. | Treat as stable baseline; optimize only after correctness-critical blockers. |
| M3 | Small even-even D1S no-Coulomb fixed-point loop | Blocked | 45% | Small-D1S expect takeover and preflight paths reduce transfers but can give wrong physics or row/tail divergence. | Cr50-like no-Coulomb cases pass strict rows with device-owned density, field, residual, Broyden, and stop state. | Solve the fixed-point transaction owner, not another downstream mirror shortcut. |
| M4 | Broyden/residual/xmix transaction owner | Active | 45% | HFB-346 excludes Broyden history/arithmetic/xmix policy through iterations 24-29 and relocates the rebuilt Cr50 `icou=-4` row-tail split to a near-floor residual/stop-policy divergence at iteration 40. | CPU/GPU active `brout/brin`, saved `df/dv`, `siold`, `xmix`, and stop-policy state agree or a device-owned repair/scientific policy is implemented. | HFB-347 should classify or repair the late near-floor stop-policy boundary without adding CPU hot-loop fallback or relaxing strict rows by accident. |
| M5 | Ordinary Gogny finite-range field and `rk/ak` producer ownership | Partial | 60% | Large path and selected branch-local Coulomb paths have device field/expect ownership; HFB-345 excludes selected `rk/ak` target as current Cr50 `icou=-4` owner. | One common producer contract covers all active finite-range lanes without stale host-mirror dependence. | After M4, check whether residual divergence comes from history transaction or inactive/sentinel lane policy. |
| M6 | Positive-Coulomb substitution branches | Partial promoted | 65% | `icou=2` small D1S path is branch-limited promoted for Cr50, Ca48, Ni56; `icou=1` remains branch-specific/unpromoted. | `icou=1` and `icou=2` share a validated Coulomb-substitution method across representative nuclei. | Revisit `icou=1` after the core fixed-point transaction is coherent. |
| M7 | Negative Coulomb-Gaussian and mixed branches | Blocked | 35% | Pb208 `icou=-4` branch-local composition works; independent Cr50 `icou=-4` fails strict row/performance; `icou=-5,-3,-2,-1` are not promotable. | Gaussian direct/exchange Coulomb terms and finite-range fields are device-owned and strict-row clean across at least two independent nuclei per branch family. | Continue from M4/M5; do not promote Pb208-only evidence. |
| M8 | Non-D1S Gogny force families: D1, D1p, D1N, READ | Fallback coverage | 20% | CPU/fallback references exist; force-family GPU field/expect safety is not proven. | Force constants, Gaussian terms, finite-range energies, and final observables validate for D1, D1p, D1N, and READ/restart inputs. | After D1S transaction is correct, replay the same device ownership method with force-family parameter sweeps. |
| M9 | Finite temperature and weak pairing | Partial coverage | 25% | Thermal `rk/ak` pre-`ALambda` snapshot repair passes selected T=3.0 and weak-pairing cases, but broader HFB, entropy/free-energy, density feedback, and Broyden remain CPU-coupled. | Occupations, entropy, free energy, thermal densities, and pairing-collapse behavior are device-owned and row-clean. | Promote only after thermal fixed-point state is treated as first-class device state. |
| M10 | Odd-A and odd-odd blocking | Safety fallback | 15% | Specific neutron/proton blocking fallback matches CPU; WEL/device blocking attempts remain fail-closed or unsafe. | Candidate scoring, selected-state metadata, blocked density feedback, residual/Broyden state, and final labels are device-owned for odd neutron, odd proton, and odd-odd. | Do not handwave blocking: solve selected-state trajectory and rho-rho feedback ownership before promotion. |
| M11 | Constraints, neck, fission, projection, THO | Baseline/fallback | 20% | Coverage baselines and boundaries exist; final/projected/collective paths are not resident. | Constraint multipliers, collective observables, neck/fission fragments, THO/projection outputs match CPU with no hot-loop fallback. | Defer until core even-even loop and Broyden owner are publication clean. |
| M12 | Restart/WEL/READ rehydration | Fallback/debug only | 20% | READ/WEL traces and Broyden probes exist; restart state remains host-sensitive. | Saved fields, Broyden history, quasiparticle metadata, and force parameters rehydrate device state without broad host bridges. | Treat as a separate state-serialization problem after M4. |
| M13 | Final observables and reporting boundaries | Partial | 55% | GPU expectation reductions exist for many scalars; final no-mixing and initial seed boundaries are classified as intentional in HFB-171/HFB-172. | Final CPU output boundaries are one-shot and do not mask hot-loop ownership; all publication components match CPU. | Keep one-shot boundaries documented; do not spend time on them before repeated hot-loop blockers. |
| M14 | Performance layer and burst elimination | Partial | 60% | Stream4 queue-balanced large-HFB path gives real speedups; GPU usage still bursts where CPU HFBdiag/Broyden/fallback orchestration remains. | Sustained GPU activity follows from device ownership, not artificial busy work; bottlenecks are profiled by phase. | Optimize after correctness owners are stable; use serialized timing with GPU shape for every claim. |
| M15 | HFB-108 all-Gogny publication campaign | Blocked | 12.5% | Publication audit is false; HFB-108 remains blocked by small-D1S/Gaussian/fallback families. | `tools/gogny_publication_readiness_audit.py --require-ready` passes for the broad matrix. | Complete M3-M12 in priority order, then run the final campaign. |

## Immediate Work Queue

The next safe work is HFB-346, because HFB-339 through HFB-345 have narrowed
the Cr50 `icou=-4` split away from several tempting but wrong targets.

- [x] Run a CPU Cr50 `icou=-4` Broyden-history trace for iterations 24-29.
- [x] Run the GPU `icou-m4-coulgauss-resident-candidate` Broyden-history trace
  with the same iteration window.
- [x] Compare active `brout/brin`, saved `df/dv`, `si`, `siold`, `xmix`, and
  observed target/max lanes including 326, 328, 1, 1096, 1334, and 1661.
- [x] Decide whether the existing `READ_WEL_BROYDEN_TRACE` hooks are sufficient
  for even-even diagnostics.
- [x] Decide whether to add a generic default-off `HFB346` Broyden transaction
  trace with solver-env policy coverage.
- [ ] Only after the first CPU/GPU Broyden-state split is identified, implement
  a repair. Do not add a row-tail tolerance or CPU fallback as a substitute.
- [ ] Add a future generic multi-index Broyden point trace if HFB-347 requires
  exact simultaneous values at lanes not selected by xmix.

HFB-346 decision: after a current-source rebuild, the existing READ/WEL-named
trace hooks were sufficient for scalar even-even Broyden/xmix localization, so
no generic HFB-346 source hook was added. The next blocker is HFB-347: classify
or repair the late near-floor stop-policy split at iteration 40.

## Physics Invariants To Check Per Variant

Even-even zero-temperature:

- Final binding energy, neutron/proton particle numbers, Fermi levels, kinetic
  energy, pairing energy, finite-range direct/exchange/pairing components, RMS
  radii, multipoles, and strict iteration rows.

Coulomb branches:

- Direct Coulomb, exchange Coulomb, Slater/substitution terms, Gaussian Coulomb
  trace products, finite-range/Coulomb coupling, and branch-specific `icou`
  switch behavior.

Finite temperature:

- Pre/post-`ALambda` occupations, entropy, free energy, thermal pairing
  collapse, thermal density feedback, and chemical-potential trajectory.

Blocking:

- Selected quasiparticle identity, overlap, blocked K/parity labels, blocked
  density feedback, residual maps, current lambda trajectory, and final blocked
  state reporting.

Constraints, fission, projection, THO:

- Constraint multipliers, target moments, neck observables, fragment
  observables, projected energies, THO transforms, and all final reporting
  scalars.

## Current Risk Register

| Risk | Current policy |
|---|---|
| Stale host mirrors look like physics mismatches. | Prefer authoritative device summaries and mapped active lanes; classify inactive/sentinel host-mirror deltas explicitly. |
| Debug traces perturb near-floor row tails. | Treat trace runs as localization-only unless normal campaign gates also pass. |
| CPU fallback matches final physics but gives no residency. | Record it as safety coverage, not speedup or publication progress. |
| Transfer reduction can produce wrong physics. | HFB-113/HFB-115/HFB-311 style no-go probes must stay default-off and policy-labeled. |
| Small final-observable agreement can hide row-trajectory drift. | Promotion still requires strict rows unless a separate publication policy changes that rule. |
| Stale executable or old debug binary can contaminate timing. | Force rebuild before publication timing and verify marker scans. |
| Case-by-case paths undermine publishability. | Every promotion must be based on a capability envelope and at least independent-nucleus evidence where relevant. |

## Update Protocol

- Add detailed evidence to `metadata/hfbNNN_*.json`; keep this tracker concise.
- Update the top-line audit counts only from `tools/gogny_publication_readiness_audit.py`.
- Update milestone status only when there is checked evidence or code support.
- Mark a milestone "promoted" only after promotion gates, residency evidence,
  solver-env policy, and default-path regression tests agree.
- Commit doc/evidence updates regularly with the issue number in the message.
