#!/usr/bin/env python3
"""Focused source contracts for the finite-range Zrho workspace owner."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
VARIABLES = (SRC / "hfbtho_variables.f90").read_text(
    encoding="utf-8", errors="strict"
)
GOGNY = (SRC / "hfbtho_gogny.f90").read_text(
    encoding="utf-8", errors="strict"
)
SOLVER = (SRC / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)


def routine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+subroutine\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class GognyZrhoWorkspaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.gamdel = routine(GOGNY, "gamdel_gogny")
        cls.ensure = routine(GOGNY, "gpu_ensure_gogny_zrho_workspace")
        cls.constants = routine(GOGNY, "gpu_copy_gogny_constants")

    def test_main_state_carries_capacity_and_exact_dimensional_fingerprint(self) -> None:
        state = VARIABLES.split("Type :: HFBTHO_State", 1)[1].split(
            "End Type HFBTHO_State", 1
        )[0]
        self.assertIn("Type(C_Ptr) :: d_work_zrho = C_Null_Ptr", state)
        self.assertIn("Integer(i8) :: d_work_zrho_capacity = 0_i8", state)
        for dimension in ("nrx", "nox", "n_g_all"):
            self.assertIn(
                f"Integer(ipr) :: d_work_zrho_{dimension} = -1_ipr", state
            )

    def test_required_count_is_formed_in_i8_and_rejected_before_narrowing(self) -> None:
        body = self.ensure
        start = body.index("! Exact required elements:")
        allocate = body.index("gpu_allocate_matrices_checked(1_C_Int", start)
        sizing = body[start:allocate]

        self.assertIn("6*n_g_all*(nrx+1)^2*4*(nox+2)", sizing)
        self.assertIn("required_elements = 6_i8", sizing)
        for factor in (
            "Int(n_g_all, i8)",
            "Int(nrx, i8) + 1_i8",
            "4_i8",
            "Int(nox, i8) + 2_i8",
        ):
            self.assertIn(factor, sizing)
        multiply_guard = sizing.index(
            "required_elements > Huge(required_elements) /"
        )
        multiply = sizing.index(
            "required_elements = required_elements *"
        )
        c_int_guard = sizing.index(
            "required_elements > Int(Huge(0_C_Int), i8)"
        )
        byte_guard = sizing.index(
            "required_elements > Huge(workspace_bytes) /"
        )
        rejection = sizing.index("If(.Not. size_valid) Then")
        self.assertLess(multiply_guard, multiply)
        self.assertLess(multiply, c_int_guard)
        self.assertLess(c_int_guard, byte_guard)
        self.assertLess(byte_guard, rejection)
        self.assertIn("Return", sizing[rejection:])
        self.assertNotIn("Int(n_g_all * (nrx+1)**2", GOGNY)

    def test_reuse_requires_sufficient_capacity_and_every_exact_dimension(self) -> None:
        body = self.ensure
        reuse = body.split("workspace_reusable =", 1)[1].split(
            "If(workspace_reusable)", 1
        )[0]
        self.assertIn("C_Associated(Main_State%d_work_zrho)", reuse)
        self.assertIn(
            "Main_State%d_work_zrho_capacity >= required_elements", reuse
        )
        for dimension in ("nrx", "nox", "n_g_all"):
            self.assertIn(
                f"Main_State%d_work_zrho_{dimension} == {dimension}", reuse
            )

        zeroing = self.gamdel.split("! 2. Zero Output Arrays on GPU", 1)[1].split(
            "End Block", 1
        )[0]
        self.assertIn("zrho_sz = Int(zrho_required_elements, C_Int)", zeroing)
        self.assertNotIn("zrho_sz = Int(Main_State%d_work_zrho_capacity", zeroing)
        self.assertNotIn("safe_nox", zeroing)

    def test_replacement_is_checked_before_old_publication_is_discarded(self) -> None:
        transaction = self.ensure
        replacement_null = transaction.index("replacement = C_NULL_PTR")
        state_invalidate = transaction.rindex(
            "Call gpu_state_mark_gogny_fields_dirty()", 0, replacement_null
        )
        invalidate = transaction.rindex(
            "gogny_fields_device_authoritative = .False.", 0, replacement_null
        )
        allocate = transaction.index("gpu_allocate_matrices_checked(")
        sync = transaction.index("gpu_default_stream_synchronize_checked()")
        rejection = transaction.index(
            "If(operation_status /= 1_C_Int .Or."
        )
        rejection_return = transaction.index("Return", rejection)
        old_free = transaction.index(
            "Call gpu_free(Main_State%d_work_zrho)", rejection_return
        )
        pointer_commit = transaction.index(
            "Main_State%d_work_zrho = replacement", old_free
        )
        capacity_commit = transaction.index(
            "Main_State%d_work_zrho_capacity = required_elements",
            pointer_commit,
        )
        last_fingerprint_commit = transaction.index(
            "Main_State%d_work_zrho_n_g_all = n_g_all", capacity_commit
        )

        self.assertLess(state_invalidate, invalidate)
        self.assertLess(invalidate, replacement_null)
        self.assertLess(replacement_null, allocate)
        self.assertLess(allocate, sync)
        self.assertLess(sync, rejection)
        self.assertLess(rejection_return, old_free)
        self.assertLess(old_free, pointer_commit)
        self.assertLess(pointer_commit, capacity_commit)
        self.assertLess(capacity_commit, last_fingerprint_commit)
        allocation_call = transaction[allocate : allocate + 240]
        self.assertIn("replacement", allocation_call)
        self.assertNotIn("Main_State%d_work_zrho", allocation_call)

        failed_path = transaction[rejection:rejection_return]
        self.assertIn("Call gpu_free(replacement)", failed_path)
        self.assertNotIn("Call gpu_free(Main_State%d_work_zrho)", failed_path)
        self.assertNotIn("Main_State%d_work_zrho = C_NULL_PTR", failed_path)

    def test_publication_metadata_is_cleared_at_each_local_invalidation(self) -> None:
        body = self.ensure
        for marker in (
            "If(.Not. C_Associated(Main_State%d_work_zrho)) Then",
            "Main_State%d_work_zrho = C_NULL_PTR",
        ):
            start = body.index(marker)
            clear = body[start : start + 500]
            self.assertIn("Main_State%d_work_zrho_capacity = 0_i8", clear)
            self.assertIn("Main_State%d_work_zrho_nrx = -1_ipr", clear)
            self.assertIn("Main_State%d_work_zrho_nox = -1_ipr", clear)
            self.assertIn("Main_State%d_work_zrho_n_g_all = -1_ipr", clear)
        unassociated = body.index(
            "If(.Not. C_Associated(Main_State%d_work_zrho)) Then"
        )
        unassociated_clear = body[unassociated : unassociated + 300]
        self.assertIn(
            "Call gpu_state_mark_gogny_fields_dirty()", unassociated_clear
        )
        null_commit = body.index("Main_State%d_work_zrho = C_NULL_PTR")
        self.assertGreater(
            body.rfind("Call gpu_state_mark_gogny_fields_dirty()", 0, null_commit),
            -1,
        )

    def test_gamdel_observes_helper_success_before_using_returned_extent(self) -> None:
        self.assertIn("gpu_ensure_gogny_zrho_workspace", GOGNY.split("Public", 1)[1])
        call = self.gamdel.index(
            "Call gpu_ensure_gogny_zrho_workspace(zrho_workspace_success, zrho_required_elements)"
        )
        reject = self.gamdel.index("If(.Not. zrho_workspace_success) Then", call)
        reject_end = self.gamdel.index("End If", reject)
        failed_path = self.gamdel[reject:reject_end]
        self.assertIn("finite_range_zrho_workspace_failed", failed_path)
        self.assertIn("Return", failed_path)
        zero = self.gamdel.index(
            "zrho_sz = Int(zrho_required_elements, C_Int)", reject_end
        )
        constants_reseed_boundary = self.gamdel.rindex(
            "Call gpu_copy_gogny_constants", 0, call
        )
        self.assertLess(constants_reseed_boundary, call)
        self.assertLess(call, reject)
        self.assertLess(reject_end, zero)

    def test_eager_setup_can_bypass_only_fault_injection_not_checks(self) -> None:
        body = self.ensure
        self.assertIn(
            "Logical, Intent(In), Optional :: allow_fault_injection", body
        )
        self.assertIn(
            "If(Present(allow_fault_injection)) fault_injection_enabled = allow_fault_injection",
            body,
        )
        gate = body.index("If(fault_injection_enabled) Then")
        injector = body.index("gpu_transaction_fault_should_fail", gate)
        allocate = body.index("gpu_allocate_matrices_checked", injector)
        sync = body.index("gpu_default_stream_synchronize_checked()", allocate)
        publish = body.index(
            "Main_State%d_work_zrho_capacity = required_elements", sync
        )
        self.assertLess(gate, injector)
        self.assertLess(injector, allocate)
        self.assertLess(allocate, sync)
        self.assertLess(sync, publish)

    def test_solver_eager_setup_uses_the_shared_checked_helper(self) -> None:
        body = routine(SOLVER, "thoalloc")
        call = body.index("Call gpu_ensure_gogny_zrho_workspace(")
        self.assertIn(
            "allow_fault_injection=.False.", body[call : call + 320]
        )
        self.assertNotIn("sz_zrho", body)
        self.assertNotIn("n_nzac", body)
        eager_section = body.split(
            "! Eagerly establish the checked finite-range Zrho workspace.", 1
        )[1].split("Call Flush(6)", 1)[0]
        self.assertNotIn("Call gpu_allocate_matrices(", eager_section)
        self.assertNotIn("Call gpu_free(Main_State%d_work_zrho)", eager_section)

    def test_constants_reseed_frees_before_nulling_and_clears_metadata(self) -> None:
        body = self.constants
        reseed = body.split(
            "If(block_residual_broyden_constant_reseed .And.", 1
        )[1].split("block_residual_broyden_constants_reseeded = .True.", 1)[0]
        free = reseed.index("Call gpu_free(Main_State%d_work_zrho)")
        null = reseed.index("Main_State%d_work_zrho = C_NULL_PTR")
        capacity = reseed.index("Main_State%d_work_zrho_capacity = 0_i8")
        nrx = reseed.index("Main_State%d_work_zrho_nrx = -1_ipr")
        nox = reseed.index("Main_State%d_work_zrho_nox = -1_ipr")
        gaussian = reseed.index("Main_State%d_work_zrho_n_g_all = -1_ipr")
        self.assertLess(free, null)
        self.assertLess(null, capacity)
        self.assertLess(capacity, nrx)
        self.assertLess(nrx, nox)
        self.assertLess(nox, gaussian)


if __name__ == "__main__":
    unittest.main()
