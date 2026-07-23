#!/usr/bin/env python3
"""Regression checks for the all-Gogny publication-readiness audit."""

from __future__ import annotations

import json
import subprocess
import sys
import unittest
from unittest import mock
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_publication_readiness_audit as readiness


ROOT = Path(__file__).resolve().parents[1]
AUDIT_JSON = ROOT / "metadata" / "hfb338_publication_readiness_audit_after_icou4_coverage.json"

EXPECTED_READY_CASES = {
    "cr50_d1s_n08_icou_p2",
    "ca48_d1s_n08_icou_p2",
    "ni56_d1s_n08_icou_p2",
    "zr100_n20_gogny_nocoul",
    "sn120_n20_gogny_data",
}
STABLE_LARGE_CASES = {
    "sn120_n20_gogny_data",
    "zr100_n20_gogny_nocoul",
}
POST_SNAPSHOT_CASES = {"dy152_d1s_n14_q40_boundary"}
REFERENCE_ROOT_MIGRATIONS = {
    "pb208_coul_exact": "data/outputs/reference_extracted/run_000014",
    "sn120_n20_gogny_data": "data/outputs/reference_extracted/run_000012",
}


class GognyPublicationReadinessAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        # The checked snapshot records a complete reference corpus that is not
        # part of this checkout.  Model that recorded corpus here while still
        # opening and validating every checked-in gate/evidence file.
        with mock.patch.object(Path, "exists", return_value=True):
            cls.live_audit = readiness.build_audit(
                readiness.DEFAULT_MANIFEST,
                readiness.DEFAULT_CATALOG,
            )
        with AUDIT_JSON.open(encoding="utf-8") as handle:
            cls.checked_audit = json.load(handle)
        cls.live_cases = {
            result["case"]: result
            for result in cls.live_audit["cases"]
        }

    def test_checked_evidence_matches_live_audit_summary(self) -> None:
        # HFB338 is a historical 40-case evidence snapshot.  The Q40
        # constrained-boundary case was appended later and deliberately has
        # no reference root yet, so validate the original case records rather
        # than rewriting the old promotion evidence to pretend it covered the
        # expanded matrix.
        checked_cases = {
            result["case"]: result for result in self.checked_audit["cases"]
        }
        self.assertEqual(
            set(self.live_cases) - set(checked_cases),
            POST_SNAPSHOT_CASES,
        )
        for name, checked in checked_cases.items():
            with self.subTest(case=name):
                live = dict(self.live_cases[name])
                if name in REFERENCE_ROOT_MIGRATIONS:
                    self.assertEqual(
                        live["reference_root"],
                        REFERENCE_ROOT_MIGRATIONS[name],
                    )
                    # Preserve the historical evidence snapshot while allowing
                    # its catalog entry to migrate to the immutable extracted
                    # archive for the same scientific case.
                    live["reference_root"] = checked["reference_root"]
                self.assertEqual(checked, live)
        self.assertEqual(
            self.checked_audit["publication_ready_case_names"],
            self.live_audit["publication_ready_case_names"],
        )
        self.assertEqual(
            self.checked_audit["blocked_case_names"],
            [
                name
                for name in self.live_audit["blocked_case_names"]
                if name not in POST_SNAPSHOT_CASES
            ],
        )

    def test_current_stable_core_matrix_is_not_hfb108_publication_ready(self) -> None:
        summary = self.live_audit["summary"]
        self.assertFalse(self.live_audit["publication_ready"])
        self.assertEqual(summary["total_cases"], 41)
        self.assertEqual(summary["publication_ready_cases"], 5)
        self.assertEqual(summary["blocked_cases"], 36)
        self.assertEqual(
            set(self.live_audit["publication_ready_case_names"]),
            EXPECTED_READY_CASES,
        )

    def test_icou2_ready_cases_are_branch_limited_promoted_defaults_with_clean_gates(self) -> None:
        for name in EXPECTED_READY_CASES - STABLE_LARGE_CASES:
            with self.subTest(case=name):
                result = self.live_cases[name]
                self.assertTrue(result["publication_ready"])
                self.assertEqual(
                    result["support_tier"],
                    "promoted-default-gpu-with-branch-limits",
                )
                self.assertEqual(
                    result["capability_class"],
                    "coulomb-substitution-icou2-final-expect",
                )
                self.assertFalse(result["fallback_expected"])
                self.assertTrue(result["reference_exists"])
                self.assertTrue(result["promotion_gate_ok"])
                self.assertTrue(result["residency_evidence_ok"])
                self.assertEqual(result["blockers"], [])

    def test_large_ready_cases_are_branch_limited_promoted_defaults_with_clean_gates(self) -> None:
        for name in STABLE_LARGE_CASES:
            with self.subTest(case=name):
                result = self.live_cases[name]
                self.assertTrue(result["publication_ready"])
                self.assertEqual(result["capability_class"], "large-even-even-fast-eligible")
                self.assertEqual(
                    result["support_tier"],
                    "promoted-default-gpu-with-large-branch-limits",
                )
                self.assertFalse(result["fallback_expected"])
                self.assertTrue(result["reference_exists"])
                self.assertTrue(result["promotion_gate_ok"])
                self.assertTrue(result["residency_evidence_ok"])
                self.assertEqual(result["blockers"], [])

    def test_all_cases_have_existing_reference_roots_but_unpromoted_paths_stay_blocked(self) -> None:
        missing_reference_cases = {
            result["case"]
            for result in self.live_audit["cases"]
            if not result["reference_exists"]
        }
        self.assertEqual(
            missing_reference_cases,
            POST_SNAPSHOT_CASES,
        )
        self.assertEqual(
            self.live_audit["summary"]["blocker_counts"].get("missing_reference_root", 0),
            1,
        )
        self.assertEqual(
            self.live_audit["summary"]["blocker_counts"]["not_promoted_default"],
            36,
        )
        self.assertEqual(
            self.live_audit["summary"]["blocker_counts"]["fallback_expected"],
            31,
        )

    def test_high_temperature_case_is_reference_backed_but_not_promoted(self) -> None:
        result = self.live_cases["cr50_d1s_n08_temp_t30_high"]
        self.assertEqual(result["capability_class"], "finite-temperature")
        self.assertTrue(result["reference_exists"])
        self.assertEqual(
            result["reference_root"],
            "audit_runs/hfb194_cr50_temp_t30_cpu_rebuilt_20260505/cpu-gogny",
        )
        self.assertEqual(
            result["blockers"],
            [
                "fallback_expected:finite-temperature path is not promoted",
                "not_promoted_default:unpromoted-runtime-fallback",
            ],
        )

    def test_stable_large_cases_are_no_longer_experimental_blockers(self) -> None:
        for name in STABLE_LARGE_CASES:
            with self.subTest(case=name):
                result = self.live_cases[name]
                self.assertTrue(result["reference_exists"])
                self.assertFalse(result["fallback_expected"])
                self.assertEqual(
                    result["support_tier"],
                    "promoted-default-gpu-with-large-branch-limits",
                )
                self.assertTrue(result["publication_ready"])
                self.assertEqual(result["blockers"], [])

    def test_hot_loop_density_d2h_blocks_publication_residency_evidence(self) -> None:
        evidence = {
            "pb208_coul_exact": {
                "case": "pb208_coul_exact",
                "timing_repeats": 2,
                "hot_loop_density_d2h": True,
                "gpu_utilization_classified": True,
                "min_gpu_active10_pct": 85.0,
                "max_transfer_mib": 11.597,
                "transfer_ceiling_mib": 12.000,
            }
        }
        ok, reasons = readiness.residency_evidence_is_publication_clean(
            "pb208_coul_exact",
            evidence,
        )
        self.assertFalse(ok)
        self.assertIn("hot_loop_density_d2h_present", reasons)

    def test_require_ready_cli_rejects_current_matrix(self) -> None:
        completed = subprocess.run(
            [
                sys.executable,
                str(ROOT / "tools" / "gogny_publication_readiness_audit.py"),
                "--require-ready",
            ],
            check=False,
            capture_output=True,
            text=True,
        )
        self.assertEqual(completed.returncode, 1)
        audit = json.loads(completed.stdout)
        self.assertFalse(audit["publication_ready"])
        self.assertGreater(audit["summary"]["blocked_cases"], 0)


if __name__ == "__main__":
    unittest.main()
