#!/usr/bin/env python3
"""Static ownership contracts for the run-000013 HFB1041 density bridge."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"


class HFB1041CollectiveFissionDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.solver = (CODE / "hfbtho_solver.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.density = (CODE / "hfbtho_densit_gpu.f90").read_text(
            encoding="utf-8", errors="strict"
        )

    def test_owner_has_separate_transactional_identity(self) -> None:
        for token in (
            "hfb1041_collective_fission_densit_gpu_active",
            "hfb1041_owner_active=",
            "phase_name='collective_fission_density'",
            "[HFB1041_COLLECTIVE_FISSION_DENSIT_GPU]",
            "[HFB1041_QP_CAPACITY_SEED]",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)

    def test_owner_is_pinned_to_run13_physics_envelope(self) -> None:
        for token in (
            "(npr_INI(1) == 146)",
            "(npr_INI(2) == 94)",
            "(Trim(skyrme) == 'SKM*')",
            "(numberCons == 3)",
            "(multLambda(1) == 1)",
            "(multLambda(2) == 2)",
            "(multLambda(3) == 3)",
            "collective_inertia .And. fission_fragments",
            "(.Not. Parity)",
            "(nstate == 800)",
            "(ngh == 80)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)
                self.assertIn(token, self.density)

    def test_owner_requires_checked_current_cpu_qp_root(self) -> None:
        for token in (
            "hfb1041_host_qp_exact = qp_publication_acquired",
            "hfb1041_cpu_qp_root_exact = hfb1041_host_qp_exact",
            "hfb1041_scientific_envelope .And. hfb1041_cpu_qp_root_exact",
            "hfb1041_current_host_qp_root_missing",
            "hfb1041_cpu_hfbdiag_root_contract_rejected",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)

    def test_density_transaction_fails_closed_on_internal_mismatch(self) -> None:
        for token in (
            "Logical, Intent(In), Optional :: hfb1041_owner_active",
            "hfb1041_collective_fission_full_density_mirror_bulk_active",
            "hfb1041_density_owner_envelope_mismatch",
            "Exit density_transaction",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.density)

    def test_pairing_owner_does_not_claim_run13(self) -> None:
        start = self.solver.index("hfb1027_scientific_envelope =")
        end = self.solver.index("hfb1027_requested = hfb1027_requested", start)
        pairing_envelope = self.solver[start:end]
        self.assertNotIn("(npr_INI(1) == 146)", pairing_envelope)
        self.assertNotIn("(Trim(skyrme) == 'SKM*')", pairing_envelope)


if __name__ == "__main__":
    unittest.main()
