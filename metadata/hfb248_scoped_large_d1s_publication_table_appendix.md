# HFB-248 Scoped Large-D1S Publication Table and Reproducibility Appendix

Created UTC: 2026-05-06T14:30:49Z

Source evidence:

- Scope contract: `metadata/hfb244_scoped_large_d1s_publication_envelope.json`
- Validation evidence: `metadata/hfb245_scoped_large_d1s_publication_validation.json`
- Evidence package: `metadata/hfb246_scoped_large_d1s_publication_evidence_package.json`
- Claim text: `metadata/hfb247_scoped_large_d1s_publication_claim_text.md`
- Validation commit: `07e31aa5feb2f7310f3d9f430d96ad0cb74223b5`
- Validation executable SHA256: `e0cbed3d7ae5c0562d521de8051f81a46a740a06ef406db44ec62b6f94dde789`
- Validation libraries: `code/src/libhfbtho.a` SHA256 `b004550b413fc9d8faecefe3d2cac07bd54c684242942648cd49d037443fc703`; `code/src/libhfbtho.so` SHA256 `41ab4f4add665b89a65276dc9a4766f8ab07cf93d1164fe08203905334d95a67`

## Scope Boundary

This table covers only the scoped large even-even D1S no-Coulomb stream4 envelope
from HFB-244/HFB-245: `zr100_n20_gogny_nocoul` and `sn120_n20_gogny_data` under
`stream4-fast-large-candidate` with
`HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1`.

It is not HFB-108 completion, full all-Gogny publication readiness, default GPU
promotion, or evidence for excluded workflows.

## Publication Table

| Case | CPU time (s) | GPU time (s) | Speedup | Strict rows | Final max diff | Finite-range components | GPU memory (MiB) | H2D/D2H (MiB) | Marker scan |
| --- | ---: | ---: | ---: | --- | ---: | --- | --- | --- | --- |
| `zr100_n20_gogny_nocoul` | 565.3 | 193.4 | 2.923x | `46/46`, no first diff | `1.0e-06` | direct/exchange/total/pairing clean | 3407-5439 | 2.336/2.696 | clean |
| `sn120_n20_gogny_data` | 1100.6 | 349.0 | 3.153x | manual fresh-reference `94/94`, no first diff | `2.052e-06` | direct/total/pairing clean; exchange `1.0e-06` | 3413-5448 | 2.419/3.551 | clean |

## Transfer and Residency Interpretation

Both accepted GPU candidates use the HFB-220 mirror-none large-D1S path. Repeated
hot-loop `densit.ro` D2H is absent from the HFB-245 transfer profile. The
remaining leading labels are one-shot or bounded-policy transfers, not repeated
iterative density/reporting traffic:

| Case | Top transfer labels | Interpretation |
| --- | --- | --- |
| `zr100_n20_gogny_nocoul` | `H2D:gamdel.brin_cpu_mix:2.2MiB/1x`; `D2H:gamdel.brout_no_mixing:2.2MiB/1x`; `D2H:hfbdiag.alast_last_bound_metadata:0.1MiB/9x` | One-shot initialization seed, final no-mixing/reporting copy, and bounded HFBdiag metadata. |
| `sn120_n20_gogny_data` | `H2D:gamdel.brin_cpu_mix:2.2MiB/1x`; `D2H:gamdel.brout_no_mixing:2.2MiB/1x`; `D2H:hfbdiag.alast_last_bound_metadata:0.9MiB/69x` | One-shot initialization seed, final no-mixing/reporting copy, and bounded HFBdiag metadata. |

HFB-221/HFB-222/HFB-223 classify the one-shot `gamdel` labels as
initialization/final reporting or restart policy, not steady-loop transfer debt.

## Reproducibility Appendix

Prechecks and build from HFB-245:

```bash
git diff --check
python3 tools/test_gogny_planner_profiles.py
python3 tools/test_gogny_validation_hygiene.py
make -C code/src all USE_GPU=1 -B
sha256sum code/src/hfbtho_gpu code/src/libhfbtho.a code/src/libhfbtho.so
```

Zr100 fresh CPU reference:

```bash
python3 tools/gogny_truth_set.py \
  --manifest tools/gogny_truth_set_broad_matrix_manifest.json \
  run \
  --case zr100_n20_gogny_nocoul \
  --mode cpu-gogny \
  --output-root audit_runs/hfb245_zr100_cpu_20260506
```

Zr100 serialized GPU candidate:

```bash
python3 tools/gpu_serial_run.py --name hfb245-zr100-stream4 -- \
  env HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1 \
  python3 tools/gogny_truth_set.py \
    --manifest tools/gogny_truth_set_broad_matrix_manifest.json \
    campaign \
    --case zr100_n20_gogny_nocoul \
    --profile stream4-fast-large-candidate \
    --reference-catalog /tmp/hfb245_zr100_reference_catalog.json \
    --output-root audit_runs/hfb245_zr100_stream4_20260506
```

Zr100 comparison commands:

```bash
python3 tools/gogny_truth_set.py compare \
  --baseline-summary audit_runs/hfb245_zr100_cpu_20260506/suite_summary.tsv \
  --candidate-summary audit_runs/hfb245_zr100_stream4_20260506/suite_summary.tsv

python3 tools/compare_thoout_observables.py \
  --run cpu=audit_runs/hfb245_zr100_cpu_20260506/cpu-gogny/zr100_n20_gogny_nocoul/thoout.dat \
  --run gpu=audit_runs/hfb245_zr100_stream4_20260506/gpu-large-device-expect-audit/zr100_n20_gogny_nocoul/thoout.dat
```

Sn120 fresh CPU reference:

```bash
python3 tools/gogny_truth_set.py \
  --manifest tools/gogny_truth_set_broad_matrix_manifest.json \
  run \
  --case sn120_n20_gogny_data \
  --mode cpu-gogny \
  --output-root audit_runs/hfb245_sn120_cpu_20260506
```

Sn120 serialized GPU candidate:

```bash
python3 tools/gpu_serial_run.py --name hfb245-sn120-stream4 -- \
  env HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK=1 \
  python3 tools/gogny_truth_set.py \
    --manifest tools/gogny_truth_set_broad_matrix_manifest.json \
    campaign \
    --case sn120_n20_gogny_data \
    --profile stream4-fast-large-candidate \
    --reference-catalog /tmp/hfb245_sn120_reference_catalog.json \
    --output-root audit_runs/hfb245_sn120_stream4_20260506
```

Sn120 comparison commands:

```bash
python3 tools/compare_thoout_observables.py \
  --run cpu=audit_runs/hfb245_sn120_cpu_20260506/cpu-gogny/sn120_n20_gogny_data/thoout.dat \
  --run gpu=audit_runs/hfb245_sn120_stream4_20260506/gpu-large-device-expect-audit/sn120_n20_gogny_data/thoout.dat
```

Sn120 archived-reference caveat: in campaign mode, the manifest-level archived
reference root `data/outputs/reference_extracted/run_000014` still takes
precedence over the temporary reference catalog, so the runner reports archived
reference rows `94/96 row_status=1`. The accepted row evidence is the manual
fresh-reference normalized comparison against
`audit_runs/hfb245_sn120_cpu_20260506/cpu-gogny`, which is `94/94`, no first
difference, matching tail.

Marker scan:

```bash
rg -n "FATAL|fatal|NaN|CUDA Error|cuSolver error|CUSOLVER_STATUS|CUBLAS_STATUS|Traceback|segmentation|SIG" \
  audit_runs/hfb245_zr100_cpu_20260506 \
  audit_runs/hfb245_zr100_stream4_20260506 \
  audit_runs/hfb245_sn120_cpu_20260506 \
  audit_runs/hfb245_sn120_stream4_20260506 || true
```

Audit-run paths:

- Zr100 CPU: `audit_runs/hfb245_zr100_cpu_20260506/cpu-gogny/zr100_n20_gogny_nocoul`
- Zr100 GPU: `audit_runs/hfb245_zr100_stream4_20260506/gpu-large-device-expect-audit/zr100_n20_gogny_nocoul`
- Sn120 CPU: `audit_runs/hfb245_sn120_cpu_20260506/cpu-gogny/sn120_n20_gogny_data`
- Sn120 GPU: `audit_runs/hfb245_sn120_stream4_20260506/gpu-large-device-expect-audit/sn120_n20_gogny_data`

## Exclusions

This artifact makes no HFB-108 completion claim, no full all-Gogny publication
readiness claim, and no default promotion claim. It excludes small-D1S, Coulomb,
blocking/WEL, restart/READ, non-D1S force families, finite-temperature,
projection/THO, constraints/fission, fallback workflows, final-only evidence,
debug-shadow evidence, oracle evidence, clean-final-only evidence, and
row-failing evidence.
