#!/usr/bin/env python3
"""Tests for exact JSONL-versus-terminal transfer reconciliation."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import tempfile
import unittest


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_gpu_transfer_reconcile as reconcile


def transfer(direction: str, nbytes: int) -> dict[str, object]:
    return {
        "event": "transfer",
        "direction": direction,
        "bytes": nbytes,
        "transferred_bytes": nbytes,
    }


class TransferReconciliationTests(unittest.TestCase):
    def write_fixture(
        self, records: list[dict[str, object]], marker: str
    ) -> tuple[tempfile.TemporaryDirectory[str], Path, Path]:
        temporary = tempfile.TemporaryDirectory()
        root = Path(temporary.name)
        audit = root / "audit.jsonl"
        log = root / "run.log"
        audit.write_text(
            "".join(json.dumps(record) + "\n" for record in records),
            encoding="utf-8",
        )
        log.write_text(marker + "\n", encoding="utf-8")
        return temporary, audit, log

    def test_exact_direction_totals_pass(self) -> None:
        temporary, audit, log = self.write_fixture(
            [
                {"event": "runtime_policy"},
                transfer("H2D", 40),
                transfer("D2H", 7),
                transfer("H2D", 2),
            ],
            "[GPU_AUDIT] Terminal cumulative: H2D=42 bytes in 0.1 s, "
            "D2H=7 bytes in 0.2 s, iteration=37",
        )
        with temporary:
            result = reconcile.reconcile(audit, log)
        self.assertTrue(result.passed)
        self.assertEqual(result.transfer_event_count, 3)
        self.assertEqual(result.json_h2d_bytes, 42)
        self.assertEqual(result.counter_d2h_bytes, 7)

    def test_mismatch_is_a_closed_failure(self) -> None:
        temporary, audit, log = self.write_fixture(
            [transfer("H2D", 41), transfer("D2H", 7)],
            "[GPU_AUDIT] Terminal cumulative: H2D=42 bytes, D2H=7 bytes",
        )
        with temporary:
            result = reconcile.reconcile(audit, log)
        self.assertFalse(result.passed)

    def test_zero_byte_error_event_does_not_claim_or_count_requested_bytes(self) -> None:
        failed = transfer("D2H", 0)
        failed.update(
            {
                "status": "error",
                "reason": "requested_bytes=999;event_wait_failed",
            }
        )
        temporary, audit, log = self.write_fixture(
            [transfer("H2D", 4), failed],
            "[GPU_AUDIT] Terminal cumulative: H2D=4 bytes, D2H=0 bytes",
        )
        with temporary:
            result = reconcile.reconcile(audit, log)
        self.assertTrue(result.passed)
        self.assertEqual(result.transfer_event_count, 2)
        self.assertEqual(result.json_d2h_bytes, 0)

    def test_pre_resu_cumulative_line_is_never_accepted_as_terminal(self) -> None:
        temporary, audit, log = self.write_fixture(
            [transfer("H2D", 1)],
            "[GPU_AUDIT] Cumulative: H2D=1 bytes in 0.1 s, D2H=0 bytes in 0.0 s",
        )
        with temporary, self.assertRaises(reconcile.TransferReconcileError):
            reconcile.reconcile(audit, log)

    def test_duplicate_terminal_markers_are_rejected(self) -> None:
        temporary, audit, log = self.write_fixture(
            [transfer("D2H", 3)],
            "[GPU_AUDIT] Terminal cumulative: H2D=0 bytes, D2H=3 bytes\n"
            "[GPU_AUDIT] Terminal cumulative: H2D=0 bytes, D2H=3 bytes",
        )
        with temporary, self.assertRaises(reconcile.TransferReconcileError):
            reconcile.reconcile(audit, log)

    def test_malformed_transfer_record_is_rejected(self) -> None:
        temporary, audit, log = self.write_fixture(
            [{"event": "transfer", "direction": "D2H", "bytes": 3}],
            "[GPU_AUDIT] Terminal cumulative: H2D=0 bytes, D2H=3 bytes",
        )
        with temporary, self.assertRaises(reconcile.TransferReconcileError):
            reconcile.reconcile(audit, log)


if __name__ == "__main__":
    unittest.main()
