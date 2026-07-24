#!/usr/bin/env python3
"""Static contract for the checked HO-to-THO basis-generation boundary."""

from __future__ import annotations

import pathlib
import re
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(encoding="utf-8")


def procedure(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+subroutine\s+{re.escape(name)}\b",
        SOLVER,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return re.sub(r"\s+", " ", match.group(0).lower())


class Run011BasisTransitionContract(unittest.TestCase):
    def test_coordinate_lst_starts_checked_generation_before_mutation(self) -> None:
        body = procedure("coordinateLST")
        begin = body.index("call gpu_state_begin_basis_transition(")
        ho = body.index("call coordinatelst_ho()")
        tho = body.index("call coordinatelst_tho()")
        self.assertLess(begin, ho)
        self.assertLess(begin, tho)
        self.assertIn("basis_transition_success", body)
        self.assertIn("basis_transition_sync_required", body)
        self.assertIn("if(.not. basis_transition_success", body)
        self.assertIn("return", body[begin:ho])

    def test_fingerprint_distinguishes_representation_and_geometry(self) -> None:
        body = procedure("coordinateLST")
        for field in (
            "coordinatelst:ilst1=",
            ":n00=",
            ":bz=",
            ":bp=",
            ":nghl=",
            ":ntx=",
            ":nbx=",
            ":ndx=",
        ):
            with self.subTest(field=field):
                self.assertIn(field, body)

    def test_transition_is_audited_as_declared_hybrid_control(self) -> None:
        body = procedure("coordinateLST")
        self.assertEqual(body.count("call gpu_runtime_audit_stage_event("), 2)
        self.assertIn("'basis_transition'", body)
        self.assertIn("'hybrid_control'", body)
        self.assertIn("'failed'", body)
        self.assertIn("'committed'", body)
        self.assertNotIn("'device'", body)


if __name__ == "__main__":
    unittest.main()
