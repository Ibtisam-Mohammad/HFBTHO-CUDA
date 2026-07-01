# Autonomous overnight plan — Phases 2-4 (RTX 3060 / sm_86)

Operator unavailable; work continuously, decide best path, resolve blockers, never stop.
**Discipline:** validate every change vs golden `data/outputs/reference_extracted`; commit each
validated increment to branch `phase1-rtx3060-sm86-gogny-speedup`; if a fix can't be validated
after reasonable effort, REVERT it, document in this file, and move on. Keep the GPU build
correct at all times (re-run the 3 GPU cases 005/012/014 after any GPU-path change).

## Oracle / validation
- Golden 16 cases = trusted reference. `tools/golden_regression16.sh` runs them.
- GPU-path cases (validate after every GPU change): 005 Cr50 (exact), 012 Pb208 icou=-4 (1.5e-10),
  014 Sn120 large (energy + jx2). Small cases are fast; 014 ~170s.
- Tolerance: energy/observables max|diff| <= 5e-6 (strict); note FP-reassociation ~1e-5 on large.

## Phase 2 — CPU parity (foundation). Time-boxed; pivot if deep.
- P2.1 Localize CPU rot: build USE_GPU=0, run Cr50 005, diff ALL energy components vs golden -> find wrong component(s).
- P2.2 Trace the wrong component's CPU code; fix; rebuild; re-validate Cr50 == -542.724908.
- P2.3 Extend to Skyrme cases 015 (Sn120 reg, E=+383) and 016 (Sn132 loc) once Cr50 is CPU-correct.
- P2.4 Gate: USE_GPU=0 reproduces golden for the applicable cases. If stuck >~10 build cycles, document & pivot (golden remains oracle for GPU work).

## Phase 3 — Finish & harden D1S envelope (GPU; golden-validatable)
- P3.1 Determinism-validate pipeline (HFB972): 3x large runs; if stable+parity, promote default.
- P3.2 Re-benchmark hfbdiag-pool / remaining dormant variants on large; promote winners.
- P3.3 Small-basis residency: field + expect observables on GPU for small D1S (validate vs golden 005).
- P3.4 Fix transfer-audit multi-stream fault (large).
- P3.5 Chase strict parity on 014 (energy 2.1e-5, lambda 0.024) if tractable.
- P3.6 GPU-resident final canonical/output pass.

## Phase 4 — Broaden physics matrix (validate where golden exists)
- 4e Constraints: Dy152 N14 gogny (golden run_000009, constrained D1S) -> GPU constrained path; validate vs golden.
- 4b Coulomb: confirm icou=-4 (Pb208 done); icou=-5 (data/ Cr50_m5, no golden -> validate vs CPU once P2 done).
- 4a D1/D1p/D1N forces (data/ namelists, no golden -> validate vs CPU once P2 done, else defer).
- 4d Finite-T: Cr50 temp (golden 008 is SLy4; gogny temp namelists in data/, no golden -> defer/CPU-validate).
- 4f Projection PNP/AMP + THO: speed up the timeouts (004/007/011); validate vs golden.
- 4g Blocking odd-A/odd-odd (golden 001/002/003/010 are SkM*) -> hardest; attempt last.
- For modes with no golden + no CPU oracle: implement cautiously, mark UNVALIDATED, do not claim correctness.

## Progress log (append as we go)
- (start) Phase 1 committed d47680a: sm_86, jx2 fix, lanepack default 2x. Beginning Phase 2.

## Phase 2 OUTCOME (deferred)
- CPU (USE_GPU=0) build is CORRECT for Skyrme (K48 -407.810403, Cr50-N12-temp -423.459451 = golden)
  but BROKEN for Gogny only (Cr50 D1S). Was nondeterministic (-100/-1449 = uninit memory);
  with -finit-local-zero it is deterministic but still wrong (-1449.72 vs golden -542.72).
- => real algorithmic bug in the gamdel_gogny CPU #else branch (finite-range field), propagating
  to all observables via self-consistency. Deep, pre-existing (only-GPU-run for Gogny during port).
- DECISION: deferred. Not the GPU-speed goal; golden validates the key Gogny D1S cases. Pivot to Phase 3.
  Future fix path: dump CPU gamdel_gogny finite-range field vs the validated GPU field to localize.

## Phase 2 localization (deeper, still deferred)
Added a debug-gated GPU field-sum print (HFBTHO_DEBUG_GOGNY_SUMS) in gamdel_gogny GPU branch
mirroring the existing CPU one. Iter-1 Cr50 field sums, GPU(correct) vs CPU(buggy):
  GAMMA_DIR -21901 vs -14733 (x0.67), GAMMA_EXC +1379 vs +389 (x0.28), DELTA_DIR -87.2 vs -1016 (x11.6).
All 3 finite-range fields wrong by DIFFERENT factors (inputs are correct: Skyrme validates
CPU hfbdiag/densit). => real defect in the CPU finite-range contraction (gogny.f90:1135-1685),
NOT a single sign/factor. Future fix: diff the CPU contraction against GPU k_phase2_gamma term by term.
Deferred (deep, low ROI vs GPU-speed goal). GPU path + golden unaffected.
- Phase 3.1 DONE: pipeline (HFB972) determinism-validated (3x Sn120 identical, parity 2.435e-2),
  promoted default. Rebuilt+validated: small 9.4s exact, Pb208 1.5e-10, Sn120 332s->155.6s (2.13x).
  Kept debug-only HFBTHO_DEBUG_GOGNY_SUMS block in gamdel_gogny (env-gated, for future CPU-bug localization).
