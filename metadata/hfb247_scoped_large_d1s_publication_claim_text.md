# HFB-247 Scoped Large-D1S Publication Claim Text

Created UTC: 2026-05-06T14:25:12Z

Source evidence:

- Scope contract: `metadata/hfb244_scoped_large_d1s_publication_envelope.json`
- Validation evidence: `metadata/hfb245_scoped_large_d1s_publication_validation.json`
- Evidence package: `metadata/hfb246_scoped_large_d1s_publication_evidence_package.json`
- Validation commit: `07e31aa5feb2f7310f3d9f430d96ad0cb74223b5`
- Validation executable SHA256: `e0cbed3d7ae5c0562d521de8051f81a46a740a06ef406db44ec62b6f94dde789`

## Draft Claim

For the scoped large even-even D1S no-Coulomb Gogny envelope represented by
`zr100_n20_gogny_nocoul` and `sn120_n20_gogny_data`, the guarded stream4 GPU
candidate preserves the current-source CPU physics reference while reducing wall
time. The claim is limited to the `stream4-fast-large-candidate` profile with
`HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1`; it is not a claim of HFB-108
completion, all-Gogny publication readiness, default GPU promotion, or support
for excluded Gogny workflows.

Against fresh current-source CPU references, Zr100 is strict-row clean
(`46/46`, no first difference) and final-observable/component clean, including
finite-range direct, exchange, total, and pairing components. Its GPU run took
`193.4 s` versus `565.3 s` for CPU (`2.923x` speedup), with sustained GPU
utilization, memory `3407-5439 MiB`, H2D/D2H `2.336/2.696 MiB`, and no fatal,
NaN, CUDA, cuSOLVER, cuBLAS, traceback, or signal markers.

Against the HFB-245 fresh CPU reference, Sn120 is also strict-row clean by
manual normalized comparison (`94/94`, no first difference) and
final-observable/component clean, including finite-range direct, total, and
pairing parity with finite-range exchange within `1.0e-06`. Its GPU run took
`349.0 s` versus `1100.6 s` for CPU (`3.153x` speedup), with sustained GPU
utilization, memory `3413-5448 MiB`, H2D/D2H `2.419/3.551 MiB`, and no fatal,
NaN, CUDA, cuSOLVER, cuBLAS, traceback, or signal markers.

The transfer/residency evidence uses the HFB-220 mirror-none large-D1S path:
repeated hot-loop `densit.ro` D2H is absent from the accepted HFB-245 transfer
profile. The remaining leading labels are one-shot `gamdel.brin_cpu_mix`,
one-shot `gamdel.brout_no_mixing`, and bounded
`hfbdiag.alast_last_bound_metadata`, which HFB-221/HFB-222/HFB-223 classify as
initialization, final reporting/restart, or bounded metadata policy rather than
iterative density/reporting residency debt.

Sn120 has a reporting caveat: the campaign runner still reports archived
manifest-reference rows (`94/96 row_status=1`) because the manifest-level
archived reference takes precedence over the temporary reference catalog in
campaign mode. The accepted Sn120 row claim is therefore the manual
fresh-reference comparison against `audit_runs/hfb245_sn120_cpu_20260506`, which
is `94/94`, no first difference, with matching tail and clean final-observable
comparison.

## Exclusion Text

This claim excludes Cr50 small-D1S no-Coulomb and all other small-D1S evidence,
because HFB-242/HFB-243 classify that boundary as strict-row rejected and a
source-authority fixed-point transaction no-go under the current contract. It
also excludes Coulomb controls and Coulomb branches, blocking/WEL and odd-A or
odd-odd cases, restart/READ workflows, non-D1S force families, finite-temperature
and weak-pairing cases, projection/THO, constraints/fission/neck workflows,
fallback workflows, final-only evidence, debug-shadow evidence, oracle evidence,
clean-final-only evidence, and row-failing evidence.

## Short Form

In a narrowly scoped large even-even D1S no-Coulomb stream4 envelope, the current
GPU implementation matches fresh CPU references for strict rows, final
observables, and finite-range components while reducing wall time by `2.923x`
for Zr100 and `3.153x` for Sn120. This is scoped envelope evidence only; it does
not complete HFB-108, establish full all-Gogny publication readiness, or promote
excluded workflows.
