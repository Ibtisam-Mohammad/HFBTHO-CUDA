#!/usr/bin/env python3
"""Static ownership contracts for the HFB1045 run-000006 generalization."""

from __future__ import annotations

import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"


class HFB1045ProjectionDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.projections = (CODE / "hfbtho_projections.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.utilities = (CODE / "hfbtho_utilities.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(
                encoding="utf-8", errors="strict"
            )
        )

    def test_candidate_is_pinned_to_exact_run006_envelope(self) -> None:
        start = self.projections.index(
            "hfb1045_envelope = (n00 == 8) .And. (nt == 165)"
        )
        end = self.projections.index(
            "If(hfb1044_requested .And.", start
        )
        envelope = self.projections[start:end]
        for token in (
            "(nghl == 3200)",
            "(ngphi == 31)",
            "(maxphi_eff == 8)",
            "(PNP_is_on == 1)",
            "(AMP_is_on == 0)",
            "(Trim(skyrme) == 'SIII')",
            "(icou == 2)",
            "tz(1) - 26.0_pr",
            "tz(2) - 24.0_pr",
            "(.Not. use_j2terms)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, envelope)

    def test_activation_is_default_off_and_gpu_build_clamped(self) -> None:
        self.assertIn(
            "'HFBTHO_HFB1045_PROJECTION_DENSITY_GPU', .False.",
            self.utilities,
        )
        self.assertIn(
            "hfbtho_gpu_build_enabled .And. hfb1045_projection_density_gpu_enabled",
            self.utilities,
        )

    def test_hfb1045_reuses_checked_ordered_bridge(self) -> None:
        self.assertIn(
            "(hfb1045_requested .And. hfb1045_envelope)",
            self.projections,
        )
        self.assertIn(
            "hfb1044_status = gpu_projection_density_siii_checked",
            self.projections,
        )
        self.assertIn(
            "'hfb1044_hfb1045_checked_coordinate_density_owner'",
            self.projections,
        )

    def test_switch_is_registered_as_validation_opt_in(self) -> None:
        entry = self.registry["switches"][
            "HFBTHO_HFB1045_PROJECTION_DENSITY_GPU"
        ]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["stage"], "projection_density")

    def test_outside_envelope_request_fails_closed(self) -> None:
        self.assertIn(
            "'hfb1045_outside_exact_run006_envelope'",
            self.projections,
        )
        self.assertIn(
            "Error Stop 'HFB1045 projection density request outside exact run-000006 envelope'",
            self.projections,
        )


if __name__ == "__main__":
    unittest.main()
