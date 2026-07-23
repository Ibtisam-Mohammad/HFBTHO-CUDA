#!/usr/bin/env python3
"""Contracts for exact byte accounting during checked QP mirror recovery."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


class QPRecoveryAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOLVER.read_text(encoding="utf-8")
        cls.recovery = cls.source.split(
            "Subroutine recover_constrained_qp_host_mirror", 1
        )[1].split("End Subroutine recover_constrained_qp_host_mirror", 1)[0]

    def test_recovery_reports_actual_successful_d2h_bytes(self) -> None:
        self.assertIn("Optional :: transferred_bytes", self.recovery)
        self.assertEqual(self.recovery.count("recovered_bytes = recovered_bytes +"), 4)
        for packet in ("RVqpN", "RUqpN", "RVqpP", "RUqpP"):
            status = "rv_copy_status" if packet.startswith("RV") else "ru_copy_status"
            packet_section = self.recovery.split(
                f"hfb996.host_recovery.{packet}", 1
            )[1]
            self.assertIn("recovered_bytes = recovered_bytes +", packet_section)
            self.assertIn(status, self.recovery)
        self.assertIn("transferred_bytes = recovered_bytes", self.recovery)

    def test_density_fallback_uses_measured_not_planned_bytes(self) -> None:
        fallback = self.source.split(
            "! HFB996 has a narrow, checked zero-temperature RV/RU recovery.", 1
        )[1].split("If(ierror_flag /= 0)", 1)[0]
        self.assertIn("transferred_bytes=density_fallback_bytes", fallback)
        self.assertNotIn("Size(RVqpN) + Size(RUqpN)", fallback)
        self.assertNotIn("density_fallback_bytes = 0_i8", fallback)


if __name__ == "__main__":
    unittest.main()
