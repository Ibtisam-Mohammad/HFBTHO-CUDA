#!/usr/bin/env python3
"""CI-style regression checks for default-safe Gogny campaign planning."""

from __future__ import annotations

import csv
import unittest
from pathlib import Path

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"

PROMOTED_ICOUP2_EVIDENCE = {
    "cr50_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_cr50_icou_p2_stable_default_cpu_gate.tsv",
    "ca48_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_ca48_icou_p2_stable_default_cpu_gate.tsv",
    "ni56_d1s_n08_icou_p2": ROOT / "metadata" / "hfb303_ni56_icou_p2_stable_default_cpu_gate.tsv",
}
STABLE_LARGE_BASELINE_CASES = {
    "sn120_n20_gogny_data",
    "zr100_n20_gogny_nocoul",
}


class GognyDefaultPathRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.cases = {case.name: case for case in gogny_truth_set.load_cases(MANIFEST)}
        cls.catalog = gogny_truth_set.load_reference_catalog(CATALOG)
        cls.plans = {
            name: gogny_truth_set.resolve_campaign_plan(case, "stable-core", cls.catalog)
            for name, case in cls.cases.items()
        }

    def read_gate_row(self, path: Path) -> dict[str, str]:
        with path.open(newline="") as handle:
            rows = list(csv.DictReader(handle, delimiter="\t"))
        self.assertEqual(len(rows), 1, path)
        return rows[0]

    def test_only_checked_promoted_defaults_exist_in_stable_core_manifest(self) -> None:
        promoted = {
            name
            for name, plan in self.plans.items()
            if plan.support_tier.startswith("promoted-default-gpu")
        }
        self.assertEqual(promoted, set(PROMOTED_ICOUP2_EVIDENCE))

    def test_promoted_icou2_defaults_use_exact_guarded_device_chain(self) -> None:
        expected_env = tuple(gogny_truth_set.ICOUP2_FINAL_EXPECT_ENV)
        for name in PROMOTED_ICOUP2_EVIDENCE:
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.mode, "gpu-audit")
                self.assertEqual(plan.capability_class, "coulomb-substitution-icou2-final-expect")
                self.assertEqual(plan.support_tier, "promoted-default-gpu-with-branch-limits")
                self.assertFalse(plan.fallback_expected)
                self.assertTrue(plan.compare_rows)
                self.assertIsNotNone(plan.reference_root)
                self.assertEqual(tuple(plan.extra_env), expected_env)
                self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_SELECT", dict(plan.extra_env))

    def test_promoted_defaults_have_repeat_promotion_gate_evidence(self) -> None:
        for name, gate_path in PROMOTED_ICOUP2_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertEqual(row["case"], name)
                self.assertEqual(row["decision"], "promote")
                self.assertEqual(row["capability_gate"], "pass")
                self.assertEqual(row["physics_gate"], "pass")
                self.assertEqual(row["residency_gate"], "pass")
                self.assertEqual(row["performance_gate"], "pass")
                self.assertEqual(row["telemetry_gate"], "pass")
                self.assertEqual(row["reference_gate"], "pass")
                self.assertEqual(row["direct_rows_status"], "0")
                self.assertGreaterEqual(int(row["candidate_run_count"]), 2)
                self.assertGreater(float(row["speedup"]), 1.0)
                self.assertLessEqual(float(row["candidate_transfer_mib"]), 0.350)
                self.assertLessEqual(abs(float(row["final_observable_diff"])), 5.0e-6)
                self.assertLessEqual(abs(float(row["component_energy_diff"])), 5.0e-6)

    def test_large_cases_remain_stable_baseline_not_fast_default(self) -> None:
        for name in STABLE_LARGE_BASELINE_CASES:
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.mode, "gpu-large-device-audit")
                self.assertEqual(plan.capability_class, "large-even-even-fast-eligible")
                self.assertEqual(plan.support_tier, "stable-large-with-experimental-fast-option")
                self.assertFalse(plan.fallback_expected)
                self.assertTrue(plan.compare_rows)
                self.assertEqual(plan.extra_env, ())
                self.assertIn("stable large resident baseline", plan.note)

    def test_every_stable_core_case_has_existing_reference_root(self) -> None:
        for name, plan in self.plans.items():
            with self.subTest(case=name):
                self.assertIsNotNone(plan.reference_root)
                self.assertTrue(plan.reference_root.exists(), plan.reference_root)

    def test_unpromoted_boundaries_do_not_receive_default_speed_or_icou2_env(self) -> None:
        excluded = set(PROMOTED_ICOUP2_EVIDENCE) | STABLE_LARGE_BASELINE_CASES
        for name, plan in self.plans.items():
            if name in excluded:
                continue
            with self.subTest(case=name):
                env = dict(plan.extra_env)
                self.assertFalse(plan.support_tier.startswith("promoted-default-gpu"))
                self.assertNotIn("HFBTHO_HFB300_ICOUP2_FINAL_EXPECT", env)
                self.assertNotIn("HFBTHO_GOGNY_LARGE_FINAL_EXPECT", env)


if __name__ == "__main__":
    unittest.main()
