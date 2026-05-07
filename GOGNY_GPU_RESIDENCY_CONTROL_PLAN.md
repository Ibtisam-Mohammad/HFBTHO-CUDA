# Gogny GPU Residency Control Plan

Canonical replacement: see `GOGNY_GPU_RESIDENCY_MASTER_ROADMAP.md`.

This file is retained as the previous concise control plan. New day-to-day
milestone state should be updated in the master roadmap and backed by
`metadata/hfbNNN_*.json` evidence.

Last updated: 2026-05-07 08:06 UTC
Source context inspected: HFB-348 working tree based on `68638e7`
Branch context: `experimental-symphony-orchestration`

This is the canonical working roadmap for the Gogny GPU-residency effort. Use
`GOGNY_EXTREME_GPU_RESIDENCY_ROADMAP.md` as the historical lab notebook and keep
new detailed evidence in `metadata/hfbNNN_*.json`. This file should stay small
enough to answer five questions quickly:

- What is genuinely promoted today?
- What is still a CPU-owned or mixed fallback?
- What is the active physics blocker?
- What milestone should be worked next?
- What evidence is required before a path becomes default?

## One-Screen Status

| Metric | Current value | Meaning |
|---|---:|---|
| Broad Gogny publication matrix | 40 cases | Current `tools/gogny_truth_set_broad_matrix_manifest.json` scope. |
| Publication-ready default GPU cases | 5 cases | The only hard publication completion count. |
| Strict publication completion | 12.5% | `5 / 40`; do not replace this with engineering estimates. |
| Blocked or unpromoted cases | 35 cases | HFB-108 all-Gogny publication campaign remains blocked. |
| Fallback-expected cases | 31 cases | Most variants still rely on CPU-owned or mixed fallback behavior. |
| Engineering full-residency estimate | about 25% | Planning estimate only; not a paper claim. |
| Current critical blocker | Cr50 D1S `icou=-4` upstream `brout/brin` split | HFB-348 says the split is already present at Broyden entry; HFB-349 must find the first upstream producer. |

Current promoted default GPU envelopes:

- Large even-even zero-temperature unconstrained D1S no-Coulomb: `zr100_n20_gogny_nocoul`, `sn120_n20_gogny_data`.
- Small even-even zero-temperature D1S `icou=2`: `cr50_d1s_n08_icou_p2`, `ca48_d1s_n08_icou_p2`, `ni56_d1s_n08_icou_p2`.

Everything else is either fallback coverage, branch-specific audit evidence, or
localization evidence until it passes the promotion definition below.

## Promotion Definition

A capability is promoted only when all conditions are true:

- A current-source CPU baseline exists and is referenced by `tools/gogny_reference_catalog.json`.
- The GPU path is selected by a physics/capability envelope, not by recognizing one nucleus.
- At least two serialized GPU repeats pass strict rows, final observables, finite-range/Coulomb components, fatal-marker scans, timing gates, and reference checks.
- Transfer evidence shows no repeated hot-loop `D2H:densit.*`, quasiparticle, finite-range, or Broyden ownership copies.
- GPU activity is sampled and classified as sustained, bursty, or intentionally bounded; memory use is recorded.
- Every runtime switch is registered in `tools/gogny_solver_env_policy.json`.
- Rejected no-go switches remain default-off and are not emitted by central campaign profiles.
- `python3 tools/gogny_publication_readiness_audit.py` accepts the case as publication-ready.

Final energy agreement alone is not enough. Reduced transfer traffic is not
enough. A CPU fallback that matches the baseline is correctness coverage, not
GPU residency.

## Source Of Truth

| Path | Role |
|---|---|
| `metadata/gogny_capability_ledger.json` | Latest issue-by-issue scientific ledger. |
| `metadata/gogny_promoted_residency_evidence.json` | Transfer, timing, and GPU-utilization evidence for promoted defaults. |
| `tools/gogny_publication_readiness_audit.py` | Hard publication gate and blocker counts. |
| `tools/gogny_truth_set.py` | Capability classification, campaign profiles, and run orchestration. |
| `tools/gogny_support_matrix.json` | Support tiers and capability labels. |
| `tools/gogny_solver_env_policy.json` | Allowed, unsafe, rejected, and promoted environment switches. |
| `code/src/hfbtho_solver.f90` | Fixed-point loop, Broyden/stop policy, density mirror selection, and final observables. |
| `code/src/hfbtho_gogny.f90` | Finite-range Gogny fields and Coulomb-Gaussian field work. |
| `code/src/hfbtho_densit_gpu.f90` | GPU density producer and host mirror policy implementation. |
| `code/src/hfbtho_gpu_kernels.cu` | CUDA kernels, GPU Broyden, finite-range kernels, and diagnostics. |

## Current CPU Boundaries And Fallbacks

These are real current-source boundaries, not theoretical concerns:

- `tools/gogny_truth_set.py` classifies non-D1S force families, restart/WEL, finite temperature, blocking, projection/THO, collective/fission, constraints, and pairing regularization as unpromoted or fallback before any generic Gogny promotion.
- GPU density in `hfbtho_solver.f90` is gated away from finite-temperature, ordinary blocking, constraints, projection-like paths, and the CPU-owned negative Coulomb branches `icou=-3,-2,-1`.
- GPU Broyden for finite-range Gogny requires device-authoritative fields, ready device `brin`, GPU HFBdiag, zero temperature, no WEL/restart, no constraints, and no blocking.
- The large promoted path still has one-shot boundaries such as initial `gamdel.brin_cpu_mix`, final `gamdel.brout_no_mixing`, and compact `hfbdiag.alast_last_bound_metadata`. These are documented boundaries, not repeated hot-loop density mirrors.
- Rejected probes exist and must stay default-off, including small-D1S expect takeover and naive Coulomb-Gaussian expect takeover. Do not compose no-go switches into a promotion profile.

The correct direction is to remove these boundaries by making complete physics
transactions device-owned. The wrong direction is to patch one row or one
nucleus with a CPU mirror.

## Milestone Board

Percentages below are engineering planning estimates. Only the publication
audit percentage is a hard completion claim.

| ID | Capability | State | Engineering progress | Blocker | Next success condition |
|---|---|---|---:|---|---|
| M0 | Validation, telemetry, policy, references | Stable | 95% | Ongoing upkeep. | Audit, env-policy, and hygiene tests stay green after every change. |
| M1 | Large even-even D1S no-Coulomb | Promoted with branch limits | 80% | One-shot final/seed boundaries and kernel overhead remain. | Keep Zr100/Sn120 strict-row clean while improving timing or removing documented one-shot boundaries. |
| M2 | Small even-even D1S no-Coulomb | Blocked | 45% | Strict row/tail drift plus repeated density D2H in Cr50-like preflight. | Device-owned density, finite-range, residual, Broyden, and stop transaction passes strict rows for small no-Coulomb cases. |
| M3 | Small D1S positive Coulomb `icou=2` | Promoted with branch limits | 75% | Branch-limited coverage only. | Add independent nuclei/repeats without widening by case-specific switches. |
| M4 | Positive Coulomb `icou=1` | Blocked | 35% | Near-floor fixed-point reproducibility and branch evidence incomplete. | Strict rows, components, final observables, transfer ceiling, and timing gate pass in two repeats. |
| M5 | Coulomb-Gaussian `icou=-4` | Active upstream-producer blocker | 50% | Cr50 row-tail split; Broyden update and stop policy are downstream, not the first owner. | HFB-349 identifies and repairs the first upstream `brout/brin` producer divergence, then Cr50 and Pb208 both pass promotion gates. |
| M6 | Other negative Coulomb branches `icou=-5,-3,-2,-1` | Unpromoted | 30% | Some branches are CPU-owned; others lack branch-local promotion evidence. | Generalize the `icou=-4` ownership method and validate each branch against current CPU references. |
| M7 | Non-D1S Gogny forces `D1`, `D1p`, `D1N`, `READ` | Correct fallback only | 20% | D1S device field assumptions are not force-family safe. | Force constants, Gaussian terms, fields, and components validate for each force family without CPU field fallback. |
| M8 | Finite temperature and weak pairing | Partial slice only | 25% | Occupations, entropy/free energy, thermal density feedback, HFBdiag, and Broyden remain CPU-coupled. | Thermal `rk/ak`, occupations, chemical-potential feedback, entropy/free energy, density, and residual loop are device-owned and row-clean. |
| M9 | Odd-A and odd-odd blocking | Safety fallback | 15% | Selected-state trajectory, blocked density, residual map, and Broyden feedback are not device-owned. | Specific neutron, specific proton, odd-odd, and automatic blocking match CPU selected states and rows under a single method. |
| M10 | Constraints, neck, fission, projection, THO, regularization | Fallback/baseline | 20% | Lagrange multipliers, collective observables, projection outputs, and special basis transforms are host-owned. | Constraint vectors and collective/projection observables are either resident or explicitly one-shot with hot-loop residency intact. |
| M11 | Final observables and reporting | Partial | 55% | Many reductions exist, but final reporting still has one-shot host contracts. | Final observable components are device-produced where they affect promotion; remaining host output is one-shot and documented. |
| M12 | Performance and burst elimination | Partial | 60% | Ownership fragmentation, HFBdiag orchestration, and Gogny phase2 kernel cost. | Sustained GPU activity is preserved while removing real synchronization/transfer/kernel bottlenecks, not by adding artificial work. |
| M13 | HFB-108 all-Gogny publication campaign | Blocked | 12.5% hard | `35/40` cases are not publication-ready. | `tools/gogny_publication_readiness_audit.py --require-ready` passes and final full campaign is clean. |

## Critical Path Queue

1. Done: HFB-348 added default-off CPU/GPU Broyden-entry point/history traces and localized the Cr50 `icou=-4` split upstream of Broyden update and stop policy.
2. HFB-349: split the upstream owner by tracing selected lanes at `brout_after_gogny`, `brin_before_broyden`, and any CPU/device seed bridge with batched low-perturbation copies.
3. Repair the first real upstream producer divergence found by HFB-349. Do not change stop policy, relax strict rows, or substitute CPU residuals unless the policy is explicitly to exclude the branch from publication.
4. Promote or reject `icou=-4` with both Cr50 and Pb208 current-source gates. This determines whether the Coulomb-Gaussian method is real or branch-local.
5. Return to small D1S no-Coulomb. The same fixed-point transaction problem likely controls the Cr50 no-Coulomb HFB-108 preflight blocker.
6. Generalize Coulomb branches after the common owner is fixed: `icou=-5`, then CPU-owned `icou=-3,-2,-1`, then `icou=1`.
7. Replay the validated ownership method across force families: `D1`, `D1p`, `D1N`, then `READ`/restart serialization.
8. Promote finite temperature only after occupations, entropy/free-energy, density feedback, HFBdiag, and Broyden are first-class device state.
9. Promote blocking only after selected-state identity and blocked-density residual feedback are resident and deterministic.
10. Revisit constraints, fission, projection, THO, and pairing regularization after the core even-even loop is clean.
11. Run HFB-108 only after the audit gate is already green in dry-run/preflight form.

## Expected Speedup By Path

These are practical expectations, not guarantees. Correctness gates come first.

| Path | Current performance reality | Reasonable target after residency |
|---|---|---|
| Large even-even D1S no-Coulomb | Already real speedup, roughly 3x class on promoted large cases with sustained GPU. | 3x to 4x class if HFBdiag orchestration, phase2 Gogny kernels, and one-shot boundaries are improved without row drift. |
| Small even-even D1S no-Coulomb | Final observables can match, but row/tail and density D2H block promotion; small cases are overhead-sensitive. | 1.2x to 2x class if the fixed-point loop becomes coherent and repeated density mirrors vanish. |
| Small D1S `icou=2` | Promoted branch-limited; transfer is tiny and utilization is classified, but speed is case-dependent. | Modest speedup and strong residency; broader coverage matters more than chasing tiny-case timing. |
| Coulomb-Gaussian negative branches | Pb208 has useful branch evidence; Cr50 `icou=-4` is slower and row-rejected. | 1.1x to 2x class depending nucleus size once field, expect, residual, and Broyden ownership are coherent. |
| Finite temperature | Current repaired `rk/ak` slices are correctness progress but not speedup; CPU loop remains dominant. | 1.5x to 3x class for larger thermal cases only after occupations and entropy/free-energy feedback are resident. |
| Blocking | Current safe path is CPU-owned fallback. | Specific blocking may be modest; automatic blocking could gain more if candidate scans become device-parallel. Difficulty is high. |
| Constraints, fission, projection, THO | Mostly fallback or final/auxiliary host work. | Speedup depends on whether the workflow is hot-loop dominated or final-observable dominated; treat separately. |

## Physics Acceptance Checklist

Every promoted path must check the observables that define its physics:

- Even-even zero temperature: total energy, particle numbers, Fermi levels, kinetic energy, pairing energy, finite-range direct/exchange/pairing components, radii, multipoles, constraints state, and strict iteration rows.
- Coulomb branches: direct Coulomb, exchange Coulomb, Slater/substitution terms, Gaussian Coulomb trace products, finite-range coupling, and exact `icou` branch behavior.
- Finite temperature: pre- and post-`ALambda` occupations, entropy, free energy, thermal densities, pairing collapse behavior, and chemical-potential trajectory.
- Blocking: selected quasiparticle identity, K/parity labels, overlap, blocked density feedback, residual maps, current lambda trajectory, and final blocked-state reporting.
- Constraints/fission/projection/THO: multipliers, target moments, neck observables, fragments, projected energies, THO transforms, and final reporting scalars.

## Run Evidence Checklist

Every residency or speed claim must record:

- CPU reference root, GPU root, case name, profile, exact environment, git commit, dirty status, executable sha256, and rebuild status.
- Wall time, solver elapsed time, row count, strict-row status, final energy, final-observable max diff, component max diff, and fatal-marker scan.
- H2D/D2H totals and top transfer labels, especially repeated `D2H:densit.*` and Broyden or quasiparticle bridges.
- GPU utilization shape, active10 percentage, mean/max utilization, memory range, and whether usage is sustained or bursty.
- Whether the evidence is promotion evidence, localization-only evidence, fallback coverage, rejected no-go evidence, or performance-only evidence.

## Rules For Future Work

- Prefer capability envelopes over case-specific paths.
- Repair the earliest physics owner, not the easiest downstream symptom.
- Keep diagnostics default-off, policy-labeled, and excluded from promotion unless rerun without perturbing traces.
- Never claim progress from a stale executable.
- Never turn reduced D2H into a claim if finite-range physics or strict rows break.
- Do not make artificial GPU busy work to hide bursts; bursts are a symptom of fragmented ownership until phase timing proves otherwise.
- Make small, named commits tied to the relevant HFB issue and update this control plan only when state actually changes.
