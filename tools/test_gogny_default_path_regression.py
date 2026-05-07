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
PROMOTED_LARGE_D1S_EVIDENCE = {
    "zr100_n20_gogny_nocoul": ROOT / "metadata" / "hfb268_zr100_repeated_timing_promotion_gate.tsv",
    "sn120_n20_gogny_data": ROOT / "metadata" / "hfb273_sn120_current_head_repeat2_promotion_gate.tsv",
}
PROMOTED_DEFAULT_EVIDENCE = PROMOTED_ICOUP2_EVIDENCE | PROMOTED_LARGE_D1S_EVIDENCE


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
        self.assertEqual(promoted, set(PROMOTED_DEFAULT_EVIDENCE))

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

    def test_promoted_large_d1s_defaults_use_exact_guarded_device_chain(self) -> None:
        expected_env = tuple(gogny_truth_set.LARGE_D1S_PROMOTED_ENV)
        for name in PROMOTED_LARGE_D1S_EVIDENCE:
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
                self.assertEqual(plan.capability_class, "large-even-even-fast-eligible")
                self.assertEqual(plan.support_tier, "promoted-default-gpu-with-large-branch-limits")
                self.assertFalse(plan.fallback_expected)
                self.assertTrue(plan.compare_rows)
                self.assertIsNotNone(plan.reference_root)
                self.assertEqual(tuple(plan.extra_env), expected_env)
                self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", dict(plan.extra_env))
                self.assertIn("HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED", dict(plan.extra_env))
                self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK", dict(plan.extra_env))
                self.assertNotIn("HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK", dict(plan.extra_env))

    def test_promoted_defaults_have_repeat_promotion_gate_evidence(self) -> None:
        for name, gate_path in PROMOTED_DEFAULT_EVIDENCE.items():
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
                self.assertLessEqual(abs(float(row["final_observable_diff"])), 5.0e-6)
                self.assertLessEqual(abs(float(row["component_energy_diff"])), 5.0e-6)

    def test_promoted_large_defaults_have_large_transfer_gate(self) -> None:
        for name, gate_path in PROMOTED_LARGE_D1S_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertEqual(row["case"], name)
                self.assertEqual(row["decision"], "promote")
                self.assertGreaterEqual(int(row["candidate_run_count"]), 2)
                self.assertGreater(float(row["speedup"]), 1.0)
                self.assertLessEqual(float(row["candidate_transfer_mib"]), 6.000)
                self.assertEqual(row["direct_rows_status"], "0")

    def test_promoted_icou2_defaults_keep_small_transfer_gate(self) -> None:
        for name, gate_path in PROMOTED_ICOUP2_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertLessEqual(float(row["candidate_transfer_mib"]), 0.350)

    def test_every_stable_core_case_has_existing_reference_root(self) -> None:
        for name, plan in self.plans.items():
            with self.subTest(case=name):
                self.assertIsNotNone(plan.reference_root)
                self.assertTrue(plan.reference_root.exists(), plan.reference_root)

    def test_pb208_coulomb_gaussian_uses_current_cpu_reference_but_stays_unpromoted(self) -> None:
        expected_roots = {
            "pb208_coul_exact": ROOT / "audit_runs" / "hfb310_pb208_icou_m4_cpu_20260507" / "cpu-gogny",
            "cr50_d1s_n08_icou_m4": ROOT / "audit_runs" / "hfb338_cr50_icou_m4_cpu_rebuilt_20260507" / "cpu-gogny",
        }
        for name, expected_root in expected_roots.items():
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.reference_root, expected_root)
                self.assertEqual(plan.capability_class, "coulomb-gaussian-icou-4")
                self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
                self.assertFalse(plan.fallback_expected)
                self.assertEqual(tuple(plan.extra_env), ())

    def test_unpromoted_boundaries_do_not_receive_default_speed_or_icou2_env(self) -> None:
        excluded = set(PROMOTED_DEFAULT_EVIDENCE)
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
