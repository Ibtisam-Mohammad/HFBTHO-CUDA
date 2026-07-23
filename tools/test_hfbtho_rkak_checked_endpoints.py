#!/usr/bin/env python3
"""Focused source contracts for checked rk/ak construction endpoints."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


def c_function(text: str, signature: str) -> str:
    start = text.index(signature)
    opening = text.index("{", start)
    depth = 0
    for index in range(opening, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start : index + 1]
    raise AssertionError(f"unterminated C function: {signature}")


def fortran_subroutine(text: str, name: str) -> str:
    start = text.index(f"    Subroutine {name}(")
    end = text.index(f"    End Subroutine {name}", start)
    return text[start:end]


class HFBTHORKAKCheckedEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.solver = source("hfbtho_solver.f90")

    def test_checked_bindings_match_legacy_arguments_and_generated_stub(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        pairs = (
            ("gpu_build_rkak_block", "gpu_build_rkak_block_checked"),
            (
                "gpu_build_rkak_block_cpu_arith",
                "gpu_build_rkak_block_cpu_arith_checked",
            ),
            ("gpu_build_rkak_into_full", "gpu_build_rkak_into_full_checked"),
            (
                "gpu_build_rkak_into_full_cpu_arith",
                "gpu_build_rkak_into_full_cpu_arith_checked",
            ),
        )
        abi = source("hfbtho_gpu_abi.inc")
        for legacy_name, checked_name in pairs:
            self.assertEqual(bindings[legacy_name].return_type, "void")
            self.assertEqual(bindings[checked_name].return_type, "int")
            self.assertEqual(
                bindings[legacy_name].arguments,
                bindings[checked_name].arguments,
            )
            self.assertIn(f"HFBTHO_GPU_ABI(int, {checked_name},", abi)

    def test_validation_covers_dimensions_pointers_ranges_and_offsets(self) -> None:
        validation = c_function(
            self.kernels,
            "static int gpu_validate_rkak_checked_arguments(",
        )
        for condition in (
            "nd <= 0",
            "k1 < 1",
            "k2 < k1 - 1",
            "blocked_k < 0",
            "switch_temp != 0 && switch_temp != 1",
            "d_RVqp == NULL",
            "d_RUqp == NULL",
            "d_Kpwi == NULL",
            "d_Kqp == NULL",
            "d_fT == NULL",
            "d_rk == NULL",
            "d_ak == NULL",
            "blocked_k < k1",
            "blocked_k > k2",
            "nd_square > INT_MAX",
            "pair_count > INT_MAX",
            "SIZE_MAX / nd_size",
            "SIZE_MAX / sizeof(double)",
            "ld_rk < (int)nd_square",
            "column_offset < 0",
            "column_offset % ld_rk != 0",
            "column_offset > INT_MAX",
        ):
            self.assertIn(condition, validation)

    def test_checked_implementations_check_zeroing_launch_and_status(self) -> None:
        block = c_function(
            self.kernels,
            "static int gpu_build_rkak_block_checked_impl(",
        )
        full = c_function(
            self.kernels,
            "static int gpu_build_rkak_into_full_checked_impl(",
        )
        for body, launch in (
            (block, "k_build_rkak_block<<<blocks, threads>>>") ,
            (full, "k_build_rkak_into_full<<<blocks, threads>>>") ,
        ):
            self.assertEqual(
                body.count('gpu_transaction_fault_should_fail("rkak.launch")'),
                1,
            )
            self.assertEqual(body.count("cudaMemset("), 2)
            self.assertGreaterEqual(body.count("err != cudaSuccess"), 3)
            self.assertIn(launch, body)
            self.assertIn("cudaGetLastError()", body)
            self.assertNotIn("CHECK_CUDA", body)
            self.assertNotIn("cudaDeviceSynchronize", body)
            self.assertNotIn("cudaStreamSynchronize", body)
        self.assertEqual(self.kernels.count('"rkak.launch"'), 2)
        self.assertNotIn('"rkak.allocation"', self.kernels)
        self.assertNotIn('"rkak.h2d"', self.kernels)
        self.assertNotIn('"rkak.d2h"', self.kernels)

    def test_empty_range_is_a_checked_zero_only_success(self) -> None:
        validation = c_function(
            self.kernels,
            "static int gpu_validate_rkak_checked_arguments(",
        )
        self.assertIn("const int empty_range = (k2 == k1 - 1);", validation)
        for signature in (
            "static int gpu_build_rkak_block_checked_impl(",
            "static int gpu_build_rkak_into_full_checked_impl(",
        ):
            body = c_function(self.kernels, signature)
            self.assertIn("if (k2 < k1) return 1;", body)
            self.assertLess(
                body.index("if (k2 < k1) return 1;"),
                body.index('gpu_transaction_fault_should_fail("rkak.launch")'),
            )

    def test_cpu_arithmetic_and_normal_endpoints_share_checked_core(self) -> None:
        expected = {
            "int gpu_build_rkak_block_checked(": (
                "gpu_build_rkak_block_checked_impl(",
                '"gpu_build_rkak_block_checked", 0',
            ),
            "int gpu_build_rkak_block_cpu_arith_checked(": (
                "gpu_build_rkak_block_checked_impl(",
                '"gpu_build_rkak_block_cpu_arith_checked", 1',
            ),
            "int gpu_build_rkak_into_full_checked(": (
                "gpu_build_rkak_into_full_checked_impl(",
                '"gpu_build_rkak_into_full_checked", 0',
            ),
            "int gpu_build_rkak_into_full_cpu_arith_checked(": (
                "gpu_build_rkak_into_full_checked_impl(",
                '"gpu_build_rkak_into_full_cpu_arith_checked", 1',
            ),
        }
        for signature, needles in expected.items():
            body = c_function(self.kernels, signature)
            for needle in needles:
                self.assertIn(needle, body)

    def test_legacy_void_symbols_delegate(self) -> None:
        for legacy_name, checked_name in (
            ("gpu_build_rkak_block", "gpu_build_rkak_block_checked"),
            (
                "gpu_build_rkak_block_cpu_arith",
                "gpu_build_rkak_block_cpu_arith_checked",
            ),
            ("gpu_build_rkak_into_full", "gpu_build_rkak_into_full_checked"),
            (
                "gpu_build_rkak_into_full_cpu_arith",
                "gpu_build_rkak_into_full_cpu_arith_checked",
            ),
        ):
            body = c_function(self.kernels, f"void {legacy_name}(")
            self.assertIn(f"(void){checked_name}(", body)
            self.assertNotIn("<<<", body)

    def test_shadow_bridges_stage_outputs_and_check_whole_transaction(self) -> None:
        for name, checked_kernel in (
            ("gpu_build_rkak_shadow", "gpu_build_rkak_block_checked"),
            (
                "gpu_build_rkak_shadow_cpu_arith",
                "gpu_build_rkak_block_cpu_arith_checked",
            ),
        ):
            body = fortran_subroutine(self.bridge, name)
            self.assertIn("Logical, Intent(Out), Optional :: success", body)
            self.assertIn("If(Present(success)) success = .False.", body)
            self.assertEqual(body.count("gpu_allocate_matrices_checked"), 2)
            self.assertIn(checked_kernel, body)
            self.assertEqual(body.count("gpu_get_matrix_d2h_checked"), 2)
            self.assertIn("gpu_default_stream_synchronize_checked()", body)
            self.assertIn("transaction_ok = .True.", body)
            commit = body.index("If(transaction_ok) Then")
            self.assertGreater(commit, body.index("gpu_default_stream_synchronize_checked()"))
            self.assertIn("h_rk_block(1:Int(block_elems_i8)) = Real(rk_stage, pr)", body)
            self.assertIn("h_ak_block(1:Int(block_elems_i8)) = Real(ak_stage, pr)", body)

    def test_device_column_bridges_return_enqueue_status_without_publication(self) -> None:
        for name, checked_kernel in (
            (
                "gpu_build_rkak_device_column",
                "gpu_build_rkak_into_full_checked",
            ),
            (
                "gpu_build_rkak_device_column_cpu_arith",
                "gpu_build_rkak_into_full_cpu_arith_checked",
            ),
        ):
            body = fortran_subroutine(self.bridge, name)
            self.assertIn("Logical, Intent(Out), Optional :: success", body)
            self.assertIn("If(Present(success)) success = .False.", body)
            self.assertIn(checked_kernel, body)
            self.assertIn(
                "If(Present(success)) success = transaction_status == 1_C_Int",
                body,
            )
            self.assertNotIn("gpu_default_stream_synchronize", body)
            self.assertNotIn("mark_rkak", body.lower())

    def test_kernel_pair_count_uses_widened_intermediate(self) -> None:
        block_kernel = c_function(self.kernels, "__global__ void k_build_rkak_block(")
        full_kernel = c_function(self.kernels, "__global__ void k_build_rkak_into_full(")
        widened = "(long long)nd * ((long long)nd + 1LL)"
        self.assertIn(widened, block_kernel)
        self.assertIn(widened, full_kernel)

    def test_all_device_column_callers_consume_checked_status(self) -> None:
        calls = []
        lines = self.solver.splitlines()
        for index, line in enumerate(lines):
            if "Call gpu_build_rkak_device_column" not in line:
                continue
            call = "\n".join(lines[index : index + 5])
            calls.append(call)
            self.assertIn("success=rkak_column_success", call)
        self.assertEqual(len(calls), 8)
        self.assertGreaterEqual(
            self.solver.count("rkak_transaction_success = .False."), 4
        )

    def test_rkak_publication_requires_checked_two_species_transactions(self) -> None:
        hfbdiag = self.solver.split("  Subroutine hfbdiag(", 1)[1].split(
            "  End Subroutine hfbdiag", 1
        )[0]
        self.assertEqual(
            hfbdiag.count("Call gpu_rkak_prepare_species_transaction"), 5
        )
        self.assertEqual(
            hfbdiag.count("Call gpu_rkak_complete_species_transaction"), 5
        )
        self.assertNotIn("Call gpu_state_mark_rkak_ready()", hfbdiag)
        self.assertGreaterEqual(
            hfbdiag.count("gpu_default_stream_synchronize_checked()"), 5
        )
        self.assertGreaterEqual(
            hfbdiag.count("Call gpu_state_abort_rkak_publication"), 10
        )
        self.assertIn("report_rkak_transaction_error", hfbdiag)
        helper = self.solver.split(
            "  Subroutine report_rkak_transaction_error", 1
        )[1].split("  End Subroutine report_rkak_transaction_error", 1)[0]
        self.assertIn("Call gpu_state_mark_rkak_dirty()", helper)
        self.assertIn(
            "gpu_runtime_policy_report_stage_fallback('rkak'", helper
        )
        self.assertIn("'no_valid_owner'", helper)


if __name__ == "__main__":
    unittest.main()
