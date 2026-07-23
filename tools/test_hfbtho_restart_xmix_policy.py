#!/usr/bin/env python3
"""Source contract for restart-stable adaptive mixing decisions."""

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


class RestartXmixPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOLVER.read_text(encoding="utf-8")

    def test_converged_residuals_do_not_drive_adaptive_reset(self) -> None:
        block = re.search(
            r"xmix_decision\s*=\s*'skip'(?P<body>.*?)siold\s*=\s*si",
            self.source,
            flags=re.DOTALL | re.IGNORECASE,
        )
        self.assertIsNotNone(block)
        body = block.group("body")
        hold = re.search(
            r"If\s*\(\s*wel_file_read_attempted\s*\.And\.\s*"
            r"si\s*<=\s*epsi\s*\.And\.\s*siold\s*<=\s*epsi\s*\)\s*Then"
            r"\s*xmix_decision\s*=\s*'hold_converged'",
            body,
            flags=re.DOTALL | re.IGNORECASE,
        )
        comparison = re.search(r"Else\s+If\s*\(\s*si\s*<\s*siold\s*\)\s*Then", body, re.IGNORECASE)
        reset = re.search(r"xmix\s*=\s*0\.2_pr", body, re.IGNORECASE)
        self.assertIsNotNone(hold)
        self.assertIsNotNone(comparison)
        self.assertIsNotNone(reset)
        self.assertLess(hold.start(), comparison.start())
        self.assertLess(comparison.start(), reset.start())


if __name__ == "__main__":
    unittest.main()
