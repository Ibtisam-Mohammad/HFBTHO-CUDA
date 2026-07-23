#!/usr/bin/env python3
"""Contracts for the unpromoted D1/D1p/D1N GPU validation envelope."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
UTILITIES = ROOT / "code" / "src" / "hfbtho_utilities.f90"


class ForceFamilySourceDefaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = UTILITIES.read_text(encoding="utf-8", errors="ignore")
        cls.initializer = cls.source.split(
            "Subroutine init_hfb755_force_family_builtin_source_default()", 1
        )[1].split(
            "End Subroutine init_hfb755_force_family_builtin_source_default", 1
        )[0]

    def test_unpromoted_force_families_are_source_default_off(self) -> None:
        self.assertIn(
            ".False., hfb755_force_family_builtin_source_default_enabled",
            self.initializer,
        )
        self.assertNotIn(
            "hfb755_force_family_builtin_source_default_enabled = .True.",
            self.initializer,
        )

    def test_explicit_validation_opt_in_is_still_available(self) -> None:
        self.assertIn(
            "Call load_gpu_owner_logical_env("
            "'HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT'",
            self.initializer,
        )


if __name__ == "__main__":
    unittest.main()
