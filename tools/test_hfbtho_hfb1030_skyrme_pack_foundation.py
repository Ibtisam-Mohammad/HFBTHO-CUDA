#!/usr/bin/env python3
"""Static control-plane contracts for the default-off HFB1030 pack owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1030_SKYRME_PACK_GPU"


def fortran_procedure(text: str, name: str, kind: str) -> str:
    start = re.search(
        rf"(?im)^\s*{re.escape(kind)}\s+{re.escape(name)}\b[^\n]*$", text
    )
    if start is None:
        raise AssertionError(f"missing Fortran {kind.lower()} {name}")
    end = re.search(
        rf"(?im)^\s*End\s+{re.escape(kind.split()[-1])}\s+"
        rf"{re.escape(name)}\b[^\n]*$",
        text[start.end() :],
    )
    if end is None:
        raise AssertionError(f"unterminated Fortran {kind.lower()} {name}")
    return text[start.start() : start.end() + end.end()]


class HFB1030SkyrmePackFoundationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = (CODE / "hfbtho_utilities.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.solver = (CODE / "hfbtho_solver.f90").read_text(
            encoding="utf-8", errors="strict"
        )
        cls.registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(
                encoding="utf-8"
            )
        )
        cls.policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(
                encoding="utf-8"
            )
        )

    def test_switch_is_default_off_and_loaded_only_in_gpu_builds(self) -> None:
        init = fortran_procedure(
            self.utilities, "init_hfb1030_skyrme_pack_gpu", "Subroutine"
        )
        self.assertIn("hfb1030_skyrme_pack_gpu_enabled = .False.", init)
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(f"'{ENV_NAME}', .False.", init)
        self.assertLess(
            init.index("hfb1030_skyrme_pack_gpu_enabled = .False."),
            init.index("#if defined(USE_GPU) && (USE_GPU == 1)"),
        )

    def test_accessor_clamps_cpu_builds_off(self) -> None:
        accessor = fortran_procedure(
            self.utilities,
            "hfb1030_skyrme_pack_gpu_is_enabled",
            "Logical Function",
        )
        self.assertIn("Call init_hfb1030_skyrme_pack_gpu()", accessor)
        self.assertIn("hfbtho_gpu_build_enabled .And.", accessor)
        self.assertIn("hfb1030_skyrme_pack_gpu_enabled", accessor)

    def test_registry_is_manual_validation_only_and_field_pack_classified(self) -> None:
        entry = self.registry["switches"][ENV_NAME]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["owner"], "manual_validation_env")
        self.assertEqual(entry["stage"], "field_pack")
        note = entry["note"]
        for phrase in (
            "Default-off",
            "field_pack",
            "22-array",
            "CPU field, Broyden, HFBdiag, and LN feedback authoritative",
            "never be campaign-emitted",
            "source default",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, note)

    def test_solver_policy_is_unique_validation_opt_in_field_pack(self) -> None:
        matches = [
            entry
            for entry in self.policy["patterns"]
            if entry["pattern"] == f"^{ENV_NAME}$"
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")
        self.assertEqual(matches[0]["stage"], "field_pack")

    @unittest.skipUnless(
        "hfb1030_skyrme_pack_gpu_is_enabled" in (
            CODE / "hfbtho_solver.f90"
        ).read_text(encoding="utf-8", errors="strict"),
        "HFB1030 solver integration belongs to the implementation lane",
    )
    def test_solver_integration_uses_checked_field_pack_boundaries(self) -> None:
        """Activate automatically when the solver starts consuming the switch."""
        for token in (
            "hfb1030_skyrme_pack_gpu_is_enabled",
            "gpu_state_sync_field_arrays",
            "gpu_state_ensure_pack_geometry",
            "gpu_launch_pack_skyrme_checked",
            "gpu_runtime_audit_stage_event('field_pack'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.solver)


if __name__ == "__main__":
    unittest.main()
