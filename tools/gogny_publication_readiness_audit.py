#!/usr/bin/env python3
"""Audit whether the current Gogny stable-core matrix is HFB-108 ready."""

from __future__ import annotations

import argparse
import csv
import json
from collections import Counter
from pathlib import Path
from typing import Any

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
DEFAULT_CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"
PROMOTED_GATE_BY_CASE = {
    "cr50_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_cr50_icou_p2_stable_default_cpu_gate.tsv",
    "ca48_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_ca48_icou_p2_stable_default_cpu_gate.tsv",
    "ni56_d1s_n08_icou_p2": ROOT / "metadata" / "hfb303_ni56_icou_p2_stable_default_cpu_gate.tsv",
    "zr100_n20_gogny_nocoul": ROOT / "metadata" / "hfb268_zr100_repeated_timing_promotion_gate.tsv",
    "sn120_n20_gogny_data": ROOT / "metadata" / "hfb273_sn120_current_head_repeat2_promotion_gate.tsv",
}
PROMOTED_SUPPORT_TIERS = {
    "promoted-default-gpu",
    "promoted-default-gpu-with-branch-limits",
    "promoted-default-gpu-with-large-branch-limits",
}
REQUIRED_PASS_GATES = (
    "capability_gate",
    "physics_gate",
    "residency_gate",
    "performance_gate",
    "telemetry_gate",
    "reference_gate",
)


def read_single_gate(path: Path) -> dict[str, str] | None:
    if not path.exists():
        return None
    with path.open(newline="", encoding="utf-8") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    if len(rows) != 1:
        return None
    return rows[0]


def gate_is_publication_clean(case: str, gate_path: Path) -> tuple[bool, list[str]]:
    row = read_single_gate(gate_path)
    if row is None:
        return False, [f"missing_or_invalid_gate:{gate_path}"]
    reasons: list[str] = []
    if row.get("case") != case:
        reasons.append(f"gate_case_mismatch:{row.get('case', '')}")
    if row.get("decision") != "promote":
        reasons.append(f"decision={row.get('decision', '')}")
    for field in REQUIRED_PASS_GATES:
        if row.get(field) != "pass":
            reasons.append(f"{field}={row.get(field, '')}")
    try:
        if int(row.get("candidate_run_count", "0")) < 2:
            reasons.append(f"candidate_run_count={row.get('candidate_run_count', '')}")
    except ValueError:
        reasons.append(f"candidate_run_count={row.get('candidate_run_count', '')}")
    try:
        if float(row.get("speedup", "nan")) <= 1.0:
            reasons.append(f"speedup={row.get('speedup', '')}")
    except ValueError:
        reasons.append(f"speedup={row.get('speedup', '')}")
    if row.get("direct_rows_status") != "0":
        reasons.append(f"direct_rows_status={row.get('direct_rows_status', '')}")
    return not reasons, reasons


def classify_plan(case: gogny_truth_set.CaseSpec, plan: gogny_truth_set.PlannedRun) -> dict[str, Any]:
    reference_exists = plan.reference_root is not None and plan.reference_root.exists()
    promoted_support = plan.support_tier in PROMOTED_SUPPORT_TIERS
    gate_path = PROMOTED_GATE_BY_CASE.get(case.name)
    gate_ok = False
    gate_reasons: list[str] = []
    if promoted_support:
        if gate_path is None:
            gate_reasons = ["missing_promoted_gate_mapping"]
        else:
            gate_ok, gate_reasons = gate_is_publication_clean(case.name, gate_path)

    blockers: list[str] = []
    if not reference_exists:
        blockers.append("missing_reference_root")
    if plan.fallback_expected:
        blockers.append(f"fallback_expected:{plan.fallback_reason or 'unspecified'}")
    if not promoted_support:
        blockers.append(f"not_promoted_default:{plan.support_tier}")
    if promoted_support and not gate_ok:
        blockers.extend(gate_reasons)

    return {
        "case": case.name,
        "mode": plan.mode,
        "capability_class": plan.capability_class,
        "support_tier": plan.support_tier,
        "fallback_expected": plan.fallback_expected,
        "fallback_reason": plan.fallback_reason,
        "reference_root": str(plan.reference_root.relative_to(ROOT)) if plan.reference_root else "",
        "reference_exists": reference_exists,
        "promoted_support": promoted_support,
        "promotion_gate": str(gate_path.relative_to(ROOT)) if gate_path else "",
        "promotion_gate_ok": gate_ok,
        "publication_ready": not blockers,
        "blockers": blockers,
    }


def build_audit(manifest: Path, catalog: Path) -> dict[str, Any]:
    cases = gogny_truth_set.load_cases(manifest)
    reference_catalog = gogny_truth_set.load_reference_catalog(catalog)
    case_results = [
        classify_plan(
            case,
            gogny_truth_set.resolve_campaign_plan(case, "stable-core", reference_catalog),
        )
        for case in cases
    ]
    support_counts = Counter(result["support_tier"] for result in case_results)
    capability_counts = Counter(result["capability_class"] for result in case_results)
    blocker_counts: Counter[str] = Counter()
    for result in case_results:
        for blocker in result["blockers"]:
            blocker_counts[blocker.split(":", 1)[0]] += 1
    publication_ready_cases = [result["case"] for result in case_results if result["publication_ready"]]
    blocked_cases = [result["case"] for result in case_results if not result["publication_ready"]]
    return {
        "schema_version": 1,
        "profile": "stable-core",
        "manifest": str(manifest.relative_to(ROOT)),
        "reference_catalog": str(catalog.relative_to(ROOT)),
        "criteria": {
            "reference_root": "Every case must resolve to an existing CPU/reference root.",
            "default_support": "Every publication-ready case must use a promoted-default support tier.",
            "fallback": "Publication-ready cases must not be fallback-expected.",
            "promotion_gate": "Promoted-default cases must have checked-in promotion gates passing capability, physics, residency, performance, telemetry, and reference checks with at least two timing repeats.",
        },
        "publication_ready": not blocked_cases,
        "summary": {
            "total_cases": len(case_results),
            "publication_ready_cases": len(publication_ready_cases),
            "blocked_cases": len(blocked_cases),
            "support_tier_counts": dict(sorted(support_counts.items())),
            "capability_class_counts": dict(sorted(capability_counts.items())),
            "blocker_counts": dict(sorted(blocker_counts.items())),
        },
        "publication_ready_case_names": publication_ready_cases,
        "blocked_case_names": blocked_cases,
        "cases": case_results,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--reference-catalog", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--output", type=Path, help="Write audit JSON to this path.")
    parser.add_argument(
        "--require-ready",
        action="store_true",
        help="Exit nonzero unless the matrix is publication ready.",
    )
    args = parser.parse_args()

    audit = build_audit(args.manifest.resolve(), args.reference_catalog.resolve())
    text = json.dumps(audit, indent=2, sort_keys=True) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text, encoding="utf-8")
    else:
        print(text, end="")

    if args.require_ready and not audit["publication_ready"]:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
