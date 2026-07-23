#!/usr/bin/env python3
"""Static ownership contracts for the HFB1044 projection-density candidate."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"


class HFB1044ProjectionDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.projections = (CODE / "hfbtho_projections.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.kernel = (CODE / "hfbtho_gpu_projection.cu").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.abi = (CODE / "hfbtho_gpu_abi.inc").read_text(
            encoding="utf-8", errors="strict"
        )

    def test_candidate_is_pinned_to_exact_run007_envelope(self) -> None:
        for token in (
            "(n00 == 12)",
            "(nt == 455)",
            "(nghl == 3200)",
            "(maxphi_eff == 8)",
            "(PNP_is_on == 1)",
            "(AMP_is_on == 0)",
            "(Trim(skyrme) == 'SIII')",
            "(icou == 0)",
            "tz(1) - 26.0_pr",
            "tz(2) - 24.0_pr",
            "(.Not. use_j2terms)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.projections)

    def test_checked_bridge_is_present_in_every_abi_layer(self) -> None:
        token = "gpu_projection_density_siii_checked"
        self.assertIn(token, self.projections)
        self.assertIn(token, self.kernel)
        self.assertIn(token, self.bridge)
        self.assertIn(token, self.abi)

    def test_transaction_publishes_only_after_checked_completion(self) -> None:
        ordered_tokens = (
            "hfb1044_status = gpu_projection_density_siii_checked",
            "hfb1044_gpu_committed = hfb1044_status == 1_C_Int",
            "rotated_ro(iphi,:,it_field) = hfb1044_outputs",
            "'hfb1044_hfb1045_checked_coordinate_density_owner'",
        )
        positions = [self.projections.index(token) for token in ordered_tokens]
        self.assertEqual(positions, sorted(positions))
        self.assertIn("gpu_runtime_policy_report_stage_fallback", self.projections)
        self.assertIn("Stat=hfb1044_alloc_status", self.projections)
        self.assertIn("hfb1044_host_packet_allocation_failed", self.projections)
        self.assertIn(
            "Error Stop 'HFB1044 projection density transaction failed'",
            self.projections,
        )

    def test_kernel_preserves_one_ordered_pair_loop_per_output(self) -> None:
        self.assertIn(
            "for (int contribution = 0; contribution < contribution_count;",
            self.kernel,
        )
        self.assertIn("const int iphicyl = static_cast<int>(threadIdx.x);", self.kernel)
        self.assertNotIn("atomicAdd", self.kernel)
        self.assertIn("__dadd_rn", self.kernel)
        self.assertIn("__dmul_rn", self.kernel)

    def test_cpu_normalization_is_not_applied_twice(self) -> None:
        start = self.projections.index("If(.Not. hfb1044_gpu_committed) Then")
        end = self.projections.index("! Calculation of the Coulomb field", start)
        cpu_block = self.projections[start:end]
        self.assertIn("rotated_ro(iphi,ihil_iphicyl,it)", cpu_block)
        self.assertIn("wdcori", cpu_block)
        self.assertIn("End If", cpu_block)


if __name__ == "__main__":
    unittest.main()
