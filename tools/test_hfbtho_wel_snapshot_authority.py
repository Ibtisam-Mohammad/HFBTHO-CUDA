#!/usr/bin/env python3
"""Focused contracts for the atomic pre-HFBdiag WEL host snapshot."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)


def subroutine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class WELSnapshotAuthorityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.body = subroutine("gpu_state_snapshot_wel_pre_hfbdiag_to_host")

    def test_snapshot_has_the_complete_fault_campaign(self) -> None:
        for selector in (
            "wel.host_allocation",
            "wel.density_d2h",
            "wel.field_d2h",
            "wel.rkak_d2h",
            "wel.brin_d2h",
            "wel.async_sync",
        ):
            with self.subTest(selector=selector):
                self.assertIn(selector, self.body)

    def test_every_payload_class_uses_checked_staging(self) -> None:
        self.assertIn("density_stage", self.body)
        self.assertIn("field_stage", self.body)
        self.assertIn("rk_stage", self.body)
        self.assertIn("ak_stage", self.body)
        self.assertIn("brin_stage", self.body)
        self.assertGreaterEqual(self.body.count("gpu_get_matrix_d2h_checked"), 6)
        self.assertIn("Do field_index = 1_C_INT, 22_C_INT", self.body)
        self.assertNotRegex(
            self.body,
            r"gpu_get_matrix_d2h_checked\([^\n]*d_ro_persist\s*,\s*h_ro\b",
        )
        self.assertNotRegex(
            self.body,
            r"gpu_get_matrix_d2h_checked\([^\n]*d_rk\s*,\s*h_rk\b",
        )

    def test_exact_tokens_are_checked_before_and_after_cuda_completion(self) -> None:
        first_density_check = self.body.index(
            "gpu_state_density_publication_is_current"
        )
        first_field_check = self.body.index(
            "gpu_state_local_field_publication_is_current"
        )
        first_copy = self.body.index("gpu_get_matrix_d2h_checked")
        sync = self.body.index("gpu_default_stream_synchronize_checked()")
        second_density_check = self.body.index(
            "gpu_state_density_publication_is_current", sync
        )
        second_field_check = self.body.index(
            "gpu_state_local_field_publication_is_current", sync
        )
        self.assertLess(first_density_check, first_copy)
        self.assertLess(first_field_check, first_copy)
        self.assertLess(first_copy, sync)
        self.assertLess(sync, second_density_check)
        self.assertLess(sync, second_field_check)
        for pointer_check in (
            "C_Associated(d_rk, rkak_published_rk_ptr)",
            "C_Associated(d_ak, rkak_published_ak_ptr)",
            "gpu_state_brin_generation_matches",
        ):
            self.assertGreaterEqual(self.body.count(pointer_check), 2)

    def test_canonical_host_arrays_are_untouched_until_revalidation(self) -> None:
        sync = self.body.index("gpu_default_stream_synchronize_checked()")
        revalidate = self.body.index(
            "wel_density_publication_changed_during_snapshot", sync
        )
        first_assignment = self.body.index("h_ro = density_stage", revalidate)
        self.assertLess(sync, revalidate)
        self.assertLess(revalidate, first_assignment)
        for assignment in (
            "h_aka = density_stage",
            "h_vn = field_stage",
            "h_dvp = field_stage",
            "h_rk = rk_stage",
            "h_ak = ak_stage",
            "h_brin = brin_stage",
        ):
            with self.subTest(assignment=assignment):
                self.assertIn(assignment, self.body[first_assignment:])

    def test_rkak_host_authority_is_published_last(self) -> None:
        last_payload_assignment = self.body.index("If(snapshot_brin) h_brin = brin_stage")
        publish = self.body.index(
            "Call gpu_state_publish_rkak_host_authority", last_payload_assignment
        )
        mirror = self.body.index("rkak_host_mirror_generation", publish)
        success = self.body.index("success = .True.", mirror)
        self.assertLess(last_payload_assignment, publish)
        self.assertLess(publish, mirror)
        self.assertLess(mirror, success)

    def test_brin_token_is_bound_to_the_committed_pointer(self) -> None:
        clear = subroutine("gpu_state_clear_brin_publication")
        commit = subroutine("gpu_state_commit_brin_publication")
        matches = re.search(
            r"(?ims)^\s*Logical Function gpu_state_brin_generation_matches\b.*?"
            r"^\s*End Function gpu_state_brin_generation_matches\b",
            STATE,
        )
        self.assertIsNotNone(matches)
        self.assertIn("brin_published_ptr = C_NULL_PTR", clear)
        self.assertIn("brin_published_ptr = d_brin", commit)
        self.assertIn(
            "C_Associated(d_brin, brin_published_ptr)", matches.group(0)
        )

    def test_serialized_constraint_storage_is_deterministically_initialized(self) -> None:
        allocation = SOLVER.split(
            "Allocate(Main_State%qfield(nghl,0:lambdaMax))", 1
        )[1].split("Call Bind_Globals(Main_State)", 1)[0]
        self.assertIn("Main_State%qfield = zero", allocation)


if __name__ == "__main__":
    unittest.main()
