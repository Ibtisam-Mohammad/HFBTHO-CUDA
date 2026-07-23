#!/usr/bin/env python3
"""Contracts for the default-off constrained final-brin host publication."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


class ConstrainedResuBrinTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        source = SOLVER.read_text(encoding="utf-8", errors="strict")
        cls.resu = source.split("Subroutine resu(filename_binary)", 1)[1].split(
            "End Subroutine resu", 1
        )[0]
        cls.transaction = cls.resu.split(
            "If(hfb993_constrained_brin_tail_sync_is_enabled()", 1
        )[1].split("End Block", 1)[0]

    def test_default_off_envelope_remains_narrow_and_explicit(self) -> None:
        for guard in (
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "C_Associated(Main_State%d_brin)",
            "gpu_state_brin_is_ready()",
        ):
            self.assertIn(guard, self.transaction)

    def test_host_brin_is_published_only_after_checked_copy_and_completion(self) -> None:
        allocation = self.transaction.index("Allocate(brin_stage(Size(brin))")
        d2h = self.transaction.index("gpu_get_matrix_d2h_checked(")
        sync = self.transaction.index("gpu_default_stream_synchronize_checked()")
        publish = self.transaction.index("brin = brin_stage")
        self.assertLess(allocation, d2h)
        self.assertLess(d2h, sync)
        self.assertLess(sync, publish)
        self.assertNotIn("gpu_get_matrix_d2h(", self.transaction)

    def test_all_failure_boundaries_report_and_return_before_publication(self) -> None:
        for stage in (
            "brin.final_host_allocation",
            "brin.final_d2h",
            "brin.final_async_sync",
        ):
            self.assertIn(stage, self.transaction)
        self.assertIn(
            "gpu_transaction_fault_launch_async_if_requested(", self.transaction
        )
        self.assertGreaterEqual(
            self.transaction.count("Call report_qp_transaction_error("), 5
        )
        publish = self.transaction.index("brin = brin_stage")
        self.assertLess(
            self.transaction.index("constrained_final_brin_d2h_failed"), publish
        )
        self.assertLess(
            self.transaction.index(
                "constrained_final_brin_async_completion_failed"
            ),
            publish,
        )

    def test_synced_brin_precedes_final_hfbdiag_and_scientific_consumers(self) -> None:
        publish = self.resu.index("brin = brin_stage")
        final_hfbdiag = self.resu.index("Call hfbdiag(it, 1", publish)
        final_commit = self.resu.index("Call gpu_state_commit_qp_publication", publish)
        self.assertLess(publish, final_hfbdiag)
        self.assertLess(final_hfbdiag, final_commit)


if __name__ == "__main__":
    unittest.main()
