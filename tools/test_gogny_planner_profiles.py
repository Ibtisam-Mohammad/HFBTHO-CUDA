#!/usr/bin/env python3
"""Regression tests for Gogny campaign profile planning."""

from __future__ import annotations

import unittest
from pathlib import Path

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"


class GognyPlannerProfileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.cases = {case.name: case for case in gogny_truth_set.load_cases(MANIFEST)}
        cls.catalog = gogny_truth_set.load_reference_catalog(CATALOG)

    def test_stream4_fast_large_profile_uses_queue_balance_for_eligible_large_case(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["zr100_n20_gogny_nocoul"],
            "stream4-fast-large-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "4")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_ALL"], "1")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE"], "1")

    def test_stream4_fast_large_profile_keeps_fallback_cases_stream4_only(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["ca49_weak_pairing"],
            "stream4-fast-large-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "4")
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_ALL", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE", env)


if __name__ == "__main__":
    unittest.main()
