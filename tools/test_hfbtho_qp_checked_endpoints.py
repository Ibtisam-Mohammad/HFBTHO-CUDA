#!/usr/bin/env python3
"""Focused contracts for checked QP packet and thermal endpoints."""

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


class HFBTHOQPCheckedEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.hfbdiag = source("hfbtho_gpu_hfbdiag.cu")
        cls.reductions = source("hfbtho_gpu_reductions.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")

    def test_checked_bindings_match_legacy_arguments_and_generated_stub(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        pairs = (
            ("gpu_copy_matrix_offset_d2d", "gpu_copy_matrix_offset_d2d_checked"),
            (
                "gpu_copy_final_canonical_packet_cached_to_device",
                "gpu_copy_final_canonical_packet_cached_to_device_checked",
            ),
            (
                "gpu_pack_small_final_metadata_pair",
                "gpu_pack_small_final_metadata_pair_checked",
            ),
            (
                "gpu_compute_thermal_ft_from_metadata",
                "gpu_compute_thermal_ft_from_metadata_checked",
            ),
        )
        abi = source("hfbtho_gpu_abi.inc")
        for legacy_name, checked_name in pairs:
            with self.subTest(checked=checked_name):
                self.assertEqual(bindings[legacy_name].return_type, "void")
                self.assertEqual(bindings[checked_name].return_type, "int")
                self.assertEqual(
                    bindings[legacy_name].arguments,
                    bindings[checked_name].arguments,
                )
                self.assertIn(f"HFBTHO_GPU_ABI(int, {checked_name},", abi)

    def test_offset_d2d_validates_ranges_overflow_pointers_and_copy_status(self) -> None:
        checked = c_function(
            self.kernels,
            "int gpu_copy_matrix_offset_d2d_checked(",
        )
        for guard in (
            "count < 0",
            "src_offset < 0",
            "dst_offset < 0",
            "d_src == NULL",
            "d_dst == NULL",
            "src_offset > INT_MAX - count",
            "dst_offset > INT_MAX - count",
            "SIZE_MAX / sizeof(double)",
            "(size_t)src_offset > max_elements - count_size",
            "(size_t)dst_offset > max_elements - count_size",
        ):
            self.assertIn(guard, checked)
        self.assertIn("if (count == 0) return 1;", checked)
        self.assertIn("cudaMemcpy(", checked)
        self.assertIn("err != cudaSuccess", checked)
        self.assertNotIn("CHECK_CUDA", checked)

    def test_cached_packet_copy_checks_source_capacity_and_destination_range(self) -> None:
        checked = c_function(
            self.hfbdiag,
            "int gpu_copy_final_canonical_packet_cached_to_device_checked(",
        )
        for guard in (
            "packet_size < 0",
            "dst_offset < 0",
            "d_hfbdiag_qp_vu_cols_cached == nullptr",
            "d_dst == nullptr",
            "dst_offset > INT_MAX - packet_size",
            "SIZE_MAX / sizeof(double)",
            "(size_t)packet_size > d_hfbdiag_qp_vu_cols_size_cached",
        ):
            self.assertIn(guard, checked)
        self.assertIn("if (packet_size == 0) return 1;", checked)
        self.assertIn("cudaMemcpy(", checked)
        self.assertIn("err != cudaSuccess", checked)
        fault = checked.index(
            'gpu_transaction_fault_should_fail("qp.final_packet_d2d")'
        )
        copy = checked.index("cudaMemcpy(")
        self.assertLess(fault, copy)
        self.assertIn("Destination capacity is a caller-owned ABI precondition", checked)
        self.assertNotIn("CHECK_CUDA", checked)

    def test_metadata_pair_checks_two_element_extent_and_both_copy_statuses(self) -> None:
        checked = c_function(
            self.hfbdiag,
            "int gpu_pack_small_final_metadata_pair_checked(",
        )
        for guard in (
            "count < 0",
            "d_pn == nullptr",
            "d_eval == nullptr",
            "d_pair == nullptr",
            "count > INT_MAX / 2",
            "SIZE_MAX / (2U * sizeof(double))",
        ):
            self.assertIn(guard, checked)
        self.assertIn("if (count == 0) return 1;", checked)
        self.assertEqual(checked.count("cudaMemcpy("), 2)
        self.assertGreaterEqual(checked.count("err != cudaSuccess"), 2)
        self.assertNotIn("CHECK_CUDA", checked)

    def test_thermal_launch_validates_inputs_without_changing_temperature_semantics(self) -> None:
        checked = c_function(
            self.hfbdiag,
            "int gpu_compute_thermal_ft_from_metadata_checked(",
        )
        for guard in (
            "kl < 0",
            "!isfinite(al_ref)",
            "!isfinite(al_curr)",
            "!isfinite(temper)",
            "d_pn_all == nullptr",
            "d_qp_eval_all == nullptr",
            "d_fT == nullptr",
            "SIZE_MAX / sizeof(double)",
        ):
            self.assertIn(guard, checked)
        self.assertIn("if (kl == 0) return 1;", checked)
        self.assertNotIn("temper <=", checked)
        self.assertNotIn("temper < 0", checked)
        self.assertIn("const int blocks = 1 + (kl - 1) / threads;", checked)

    def test_thermal_endpoint_is_enqueue_only_and_preserves_async_errors(self) -> None:
        checked = c_function(
            self.hfbdiag,
            "int gpu_compute_thermal_ft_from_metadata_checked(",
        )
        launch = checked.index("k_compute_thermal_ft_from_metadata<<<blocks, threads>>>")
        status = checked.index("cudaGetLastError()")
        self.assertLess(launch, status)
        self.assertEqual(checked.count("cudaGetLastError()"), 1)
        self.assertNotIn("cudaDeviceSynchronize", checked)
        self.assertNotIn("cudaStreamSynchronize", checked)
        self.assertNotIn("cudaPeekAtLastError", checked)
        self.assertNotIn("CHECK_CUDA", checked)
        self.assertIn("one final checked sync", checked)

    def test_only_final_packet_d2d_owns_the_pre_mutation_qp_fault(self) -> None:
        final_copy = c_function(
            self.hfbdiag,
            "int gpu_copy_final_canonical_packet_cached_to_device_checked(",
        )
        self.assertEqual(
            final_copy.count(
                'gpu_transaction_fault_should_fail("qp.final_packet_d2d")'
            ),
            1,
        )
        checked_bodies = (
            c_function(self.kernels, "int gpu_copy_matrix_offset_d2d_checked("),
            c_function(
                self.hfbdiag,
                "int gpu_pack_small_final_metadata_pair_checked(",
            ),
            c_function(
                self.hfbdiag,
                "int gpu_compute_thermal_ft_from_metadata_checked(",
            ),
        )
        for body in checked_bodies:
            self.assertNotIn("gpu_transaction_fault_should_fail", body)

    def test_final_packet_bridge_wrappers_propagate_checked_d2d_failure(self) -> None:
        for procedure in (
            "gpu_diagonalize_brin_block_qp_columns_to_device",
            "gpu_diagonalize_brin_block_final_canonical_packet_to_device",
        ):
            with self.subTest(procedure=procedure):
                body = self.bridge.split(f"Subroutine {procedure}(", 1)[1].split(
                    f"End Subroutine {procedure}", 1
                )[0]
                self.assertIn(
                    "gpu_copy_final_canonical_packet_cached_to_device_checked(",
                    body,
                )
                self.assertIn("If(c_copy_status == 0_C_Int) Then", body)
                self.assertIn("info = -1", body)
                self.assertNotIn(
                    "Call gpu_copy_final_canonical_packet_cached_to_device(",
                    body,
                )

    def test_all_cached_solver_info_d2h_copies_are_checked_and_faultable(self) -> None:
        helper = c_function(
            self.hfbdiag, "static int hfbdiag_solver_info_d2h_checked("
        )
        self.assertIn("gpu_transaction_fault_should_fail(fault_stage)", helper)
        self.assertIn("hfbdiag_audited_memcpy(", helper)
        self.assertIn("cudaMemcpyDeviceToHost", helper)
        self.assertIn("hfbdiag_qp_completion_latch_internal_error", helper)
        self.assertIn("hfbdiag_qp_completion_latch_cuda_error", helper)
        self.assertIn("*info = failure_info", helper)
        self.assertNotIn("CHECK_CUDA", helper)

        qp_columns = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_block_qp_columns_cached_device(",
        )
        final_packet = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_block_final_canonical_packet_cached_device(",
        )
        self.assertIn('"qp.qp_columns_solver_info_d2h"', qp_columns)
        self.assertIn('"qp.final_hfb_solver_info_d2h"', final_packet)
        self.assertIn('"qp.final_canonical_solver_info_d2h"', final_packet)
        self.assertNotIn(
            "CHECK_CUDA(cudaMemcpy(info, d_info_cached", qp_columns
        )
        self.assertNotIn(
            "CHECK_CUDA(cudaMemcpy(info, d_info_cached", final_packet
        )

    def test_last_bound_metadata_has_a_checked_authoritative_endpoint(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        self.assertEqual(
            bindings["gpu_qp_last_bound_zero_temp_checked"].return_type,
            "int",
        )
        self.assertEqual(
            bindings["gpu_qp_last_bound_zero_temp_checked"].arguments,
            bindings["gpu_qp_last_bound_zero_temp"].arguments,
        )
        checked = c_function(
            self.reductions, "int gpu_qp_last_bound_zero_temp_checked("
        )
        for evidence in (
            "cudaFree(",
            "cudaMalloc(",
            "cudaGetLastError()",
            "cudaMemcpy(",
            "return 0;",
            "return 1;",
        ):
            self.assertIn(evidence, checked)
        legacy = c_function(
            self.reductions, "void gpu_qp_last_bound_zero_temp("
        )
        self.assertIn("gpu_qp_last_bound_zero_temp_checked(", legacy)

        metadata = self.bridge.split(
            "Subroutine gpu_qp_last_bound_zero_temp_metadata_checked(", 1
        )[1].split(
            "End Subroutine gpu_qp_last_bound_zero_temp_metadata_checked", 1
        )[0]
        self.assertIn("Logical, Intent(Out) :: success", metadata)
        self.assertIn("status_c = gpu_qp_last_bound_zero_temp_checked(", metadata)
        self.assertIn("success = (status_c /= 0_C_Int)", metadata)

    def test_legacy_void_symbols_only_delegate_to_checked_implementations(self) -> None:
        sources = {
            "gpu_copy_matrix_offset_d2d": self.kernels,
            "gpu_copy_final_canonical_packet_cached_to_device": self.hfbdiag,
            "gpu_pack_small_final_metadata_pair": self.hfbdiag,
            "gpu_compute_thermal_ft_from_metadata": self.hfbdiag,
        }
        for legacy_name, text in sources.items():
            with self.subTest(legacy=legacy_name):
                body = c_function(text, f"void {legacy_name}(")
                self.assertIn(f"(void){legacy_name}_checked(", body)
                self.assertNotIn("cudaMemcpy", body)
                self.assertNotIn("<<<", body)
                self.assertNotIn("CHECK_CUDA", body)


if __name__ == "__main__":
    unittest.main()
