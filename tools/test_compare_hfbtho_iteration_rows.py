#!/usr/bin/env python3
"""Unit tests for HFBTHO iteration-row trajectory comparison."""

from __future__ import annotations

import tempfile
import sys
import unittest
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import compare_hfbtho_iteration_rows as compare_rows


ROW_HEADER = (
    "  i          si     mix   beta      Etot       A       rn      rp"
    "         En      Dn      Ep      Dp        Ln      Lp     time  time(Gog.)\n"
)


class CompareHfbthoIterationRowsTests(unittest.TestCase):
    def write_thoout(self, root: Path, name: str, rows: list[str]) -> Path:
        path = root / name
        path.write_text(
            ROW_HEADER
            + "\n".join(rows)
            + "\n  *   iteration converged   after   2 steps   si=     0.0000000008 ho=  0 tho=  0\n",
            encoding="utf-8",
        )
        return path

    def test_first_xmix_difference_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = self.write_thoout(
                root,
                "base.dat",
                [
                    "   0N   0.00000001 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   1B   0.00000000 0.22 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                ],
            )
            candidate = self.write_thoout(
                root,
                "candidate.dat",
                [
                    "   0N   0.00000001 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   1B   0.00000000 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                ],
            )

            base_rows, _, _ = compare_rows.parse_rows(base)
            candidate_rows, _, _ = compare_rows.parse_rows(candidate)
            summary = compare_rows.compare_pair("base", base_rows, "candidate", candidate_rows, 1.0e-9)

            self.assertEqual(summary.matching_prefix_rows, 1)
            self.assertEqual(summary.first_value_mismatch_row, 1)
            self.assertEqual(summary.first_value_mismatch_column, "xmix")
            self.assertAlmostEqual(summary.first_value_mismatch_abs or 0.0, 0.02)

    def test_max_difference_scans_past_first_split(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = self.write_thoout(
                root,
                "base.dat",
                [
                    "   0N   0.00000001 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   1B   0.00000000 0.22 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   2B   0.00000000 0.22 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                ],
            )
            candidate = self.write_thoout(
                root,
                "candidate.dat",
                [
                    "   0N   0.00000001 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   1B   0.00000000 0.20 -0.000  -10.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                    "   2B   0.00000000 0.20 -0.000  -11.000000    2.0   1.000   1.000 |   -1.000   0.000  -1.000   0.000 |   -2.000  -2.000   0.001   0.001",
                ],
            )

            base_rows, _, _ = compare_rows.parse_rows(base)
            candidate_rows, _, _ = compare_rows.parse_rows(candidate)
            summary = compare_rows.compare_pair("base", base_rows, "candidate", candidate_rows, 1.0e-9)

            self.assertEqual(summary.matching_prefix_rows, 1)
            self.assertEqual(summary.first_value_mismatch_row, 1)
            self.assertEqual(summary.max_abs_diff_row, 2)
            self.assertEqual(summary.max_abs_diff_column, "etot")
            self.assertAlmostEqual(summary.max_abs_diff, 1.0)


if __name__ == "__main__":
    unittest.main()
