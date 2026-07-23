#!/usr/bin/env python3
"""Focused contracts for fail-closed CUDA density bridge entry points."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


OPERATIONS = (
    "gpu_zero_densities",
    "gpu_launch_densit",
    "gpu_launch_densit_pair",
    "gpu_sum_density_columns",
    "gpu_sum_and_normalize_density_pair",
    "gpu_normalize_density_pair",
    "gpu_pack_density_ro_dj_bulk",
    "gpu_max_abs_matrix",
    "gpu_seed_wdcori_from_gauss",
    "gpu_seed_mesh_arrays_from_gauss",
    "gpu_get_vector_segment_d2h",
    "gpu_copy_integers_d2h",
)

SEED_OPERATIONS = (
    "gpu_seed_wdcori_from_gauss",
    "gpu_seed_mesh_arrays_from_gauss",
)

D2H_OPERATIONS = (
    "gpu_get_vector_segment_d2h",
    "gpu_copy_integers_d2h",
)

KERNEL_OPERATIONS = (
    "gpu_zero_densities",
    "gpu_launch_densit",
    "gpu_launch_densit_pair",
    "gpu_normalize_density_pair",
    "gpu_pack_density_ro_dj_bulk",
    *SEED_OPERATIONS,
)

REDUCTION_OPERATIONS = (
    "gpu_sum_density_columns",
    "gpu_sum_and_normalize_density_pair",
    "gpu_max_abs_matrix",
)


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


def function_body(text: str, signature: str) -> str:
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
    raise AssertionError(f"unterminated function: {signature}")


class DensityCheckedBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.reductions = source("hfbtho_gpu_reductions.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(cls.bridge)
        }

    def test_void_abi_is_preserved_and_checked_companions_return_status(self) -> None:
        for operation in OPERATIONS:
            with self.subTest(operation=operation):
                self.assertEqual(self.bindings[operation].return_type, "void")
                self.assertEqual(
                    self.bindings[f"{operation}_checked"].return_type,
                    "int",
                )
                self.assertEqual(
                    self.bindings[f"{operation}_checked"].arguments,
                    self.bindings[operation].arguments,
                )

    def test_void_wrappers_delegate_to_checked_implementations(self) -> None:
        for operation in KERNEL_OPERATIONS:
            with self.subTest(operation=operation):
                implementation = self.kernels
                wrapper = function_body(implementation, f"void {operation}(")
                self.assertIn(f"{operation}_checked(", wrapper)
        for operation in D2H_OPERATIONS:
            with self.subTest(operation=operation):
                wrapper = function_body(self.kernels, f"void {operation}(")
                self.assertIn(f"{operation}_checked(", wrapper)
        for operation in REDUCTION_OPERATIONS:
            with self.subTest(operation=operation):
                wrapper = function_body(self.reductions, f"void {operation}(")
                self.assertIn(f"{operation}_checked(", wrapper)

    def test_checked_kernel_launches_consume_immediate_errors(self) -> None:
        for operation in KERNEL_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.kernels, f"int {operation}_checked(")
                self.assertIn('gpu_transaction_fault_should_fail("densit.launch")', body)
                self.assertIn("cudaGetLastError()", body)
                self.assertIn("return 0;", body)
                self.assertIn("return 1;", body)

    def test_checked_seed_bridges_own_one_h2d_and_one_launch_fault_boundary(self) -> None:
        for operation in SEED_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.kernels, f"int {operation}_checked(")
                self.assertEqual(
                    body.count('gpu_transaction_fault_should_fail("densit.h2d")'),
                    1,
                )
                self.assertEqual(
                    body.count('gpu_transaction_fault_should_fail("densit.launch")'),
                    1,
                )
                self.assertIn("cudaGetLastError()", body)

    def test_checked_diagnostic_d2h_bridges_initialize_outputs_and_report_failure(self) -> None:
        vector = function_body(
            self.kernels, "int gpu_get_vector_segment_d2h_checked("
        )
        integers = function_body(
            self.kernels, "int gpu_copy_integers_d2h_checked("
        )
        for body in (vector, integers):
            self.assertIn('gpu_transaction_fault_should_fail("densit.d2h")', body)
            self.assertIn("cudaMemcpy(", body)
            self.assertIn("return 0;", body)
            self.assertIn("return 1;", body)
        self.assertIn("h_ptr[i] = 0.0", vector)
        self.assertIn("h_data[i] = 0", integers)

    def test_selected_qp_shadow_is_an_optional_checked_transaction(self) -> None:
        body = self.bridge.split("Subroutine gpu_qp_selected_column_shadow(", 1)[1].split(
            "End Subroutine gpu_qp_selected_column_shadow", 1
        )[0]
        self.assertIn("Logical, Intent(Out), Optional :: success", body)
        self.assertEqual(body.count("gpu_get_vector_segment_d2h_checked("), 4)
        self.assertIn("h_v_col = 0.0_8", body)
        self.assertIn("h_u_col = 0.0_8", body)
        last_copy = body.rindex("gpu_get_vector_segment_d2h_checked(")
        scalar_publish = body.index("h_pn = h_pn_pending")
        success = body.index("If(Present(success)) success = .True.")
        self.assertLess(last_copy, scalar_publish)
        self.assertLess(scalar_publish, success)

    def test_checked_reductions_cover_all_owned_failure_boundaries(self) -> None:
        for operation in REDUCTION_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"int {operation}_checked(")
                for stage in ("densit.allocation", "densit.launch", "densit.d2h"):
                    self.assertIn(
                        f'gpu_transaction_fault_should_fail("{stage}")',
                        body,
                    )
                self.assertIn("cudaGetLastError()", body)
                self.assertIn("cudaMemcpy(", body)
                self.assertIn("return 0;", body)
                self.assertIn("return 1;", body)

    def test_scalar_results_are_initialized_before_failure_can_return(self) -> None:
        sum_columns = function_body(
            self.reductions, "int gpu_sum_density_columns_checked("
        )
        fused = function_body(
            self.reductions,
            "int gpu_sum_and_normalize_density_pair_checked(",
        )
        maximum = function_body(
            self.reductions, "int gpu_max_abs_matrix_checked("
        )
        for body in (sum_columns, fused):
            for index in range(4):
                self.assertIn(f"sums_out[{index}] = 0.0;", body)
        self.assertIn("*max_abs_out = 0.0;", maximum)

    def test_status_density_reductions_expose_fault_injection_boundaries(self) -> None:
        full_boundary = (
            "gpu_sum_and_normalize_density_pair_deferred",
            "gpu_sum_normalize_pack_density_mirror",
            "gpu_sum_normalize_pack_density_mirror_with_kinetic",
        )
        for operation in full_boundary:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                self.assertIn('gpu_transaction_fault_should_fail("densit.allocation")', body)
                self.assertIn('gpu_transaction_fault_should_fail("densit.launch")', body)
                if operation != "gpu_sum_and_normalize_density_pair_deferred":
                    self.assertIn('gpu_transaction_fault_should_fail("densit.d2h")', body)

        deferred_consumers = (
            "gpu_density_normalization_sums_deferred_d2h",
            "gpu_expect_basic_reductions_with_deferred_norm",
            "gpu_expect_fused_nocoul_reductions",
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
        )
        for operation in deferred_consumers:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                self.assertIn('gpu_transaction_fault_should_fail("densit.d2h")', body)
                if operation != "gpu_density_normalization_sums_deferred_d2h":
                    self.assertIn('gpu_transaction_fault_should_fail("densit.launch")', body)

        fused_consumers = (
            "gpu_expect_fused_nocoul_reductions",
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
        )
        for operation in fused_consumers:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                self.assertIn(
                    'gpu_transaction_fault_should_fail("densit.allocation")',
                    body,
                )
                self.assertEqual(
                    body.count('gpu_transaction_fault_should_fail("densit.h2d")'),
                    2,
                )

    def test_fused_expect_cache_publication_is_transactional(self) -> None:
        operations = (
            "gpu_expect_fused_nocoul_reductions",
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
        )
        for operation in operations:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                scalar_copy = body.index(
                    "cudaMemcpy(d_scalars, h_local_scalars, scalar_bytes,"
                )
                scalar_check = body.index("if (copy_err != cudaSuccess)", scalar_copy)
                scalar_publish = body.index(
                    "h_expect_local_scalars_cache_valid = true", scalar_check
                )
                q_copy = body.index("cudaMemcpy(d_q_units, h_q_units, q_unit_bytes,")
                q_check = body.index("if (copy_err != cudaSuccess)", q_copy)
                q_publish = body.index("h_expect_q_units_cache_valid = true", q_check)
                self.assertLess(scalar_copy, scalar_check)
                self.assertLess(scalar_check, scalar_publish)
                self.assertLess(q_copy, q_check)
                self.assertLess(q_check, q_publish)
                self.assertIn("h_expect_local_scalars_cache_valid = false", body)
                self.assertIn("h_expect_q_units_cache_valid = false", body)
                self.assertNotIn(
                    "cudaMemcpy(d_scalars, h_local_scalars, scalar_bytes, cudaMemcpyHostToDevice);",
                    body,
                )
                self.assertNotIn(
                    "cudaMemcpy(d_q_units, h_q_units, q_unit_bytes, cudaMemcpyHostToDevice);",
                    body,
                )

    def test_fused_expect_failures_initialize_outputs_and_report_status(self) -> None:
        operations = (
            "gpu_expect_fused_nocoul_reductions",
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
        )
        for operation in operations:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                self.assertIn("*status = 0;", body)
                self.assertIn("*status = -1;", body)
                self.assertIn("out_vals[i] = 0.0;", body)
                self.assertIn("*status = -3;", body)
                self.assertIn("*status = -14;", body)
                self.assertIn("out_allocation_needed &&", body)
                self.assertIn("host_out_allocation_needed &&", body)

    def test_deferred_normalization_has_an_explicit_discard_bridge(self) -> None:
        body = function_body(
            self.reductions,
            "void gpu_discard_density_normalization_sums_deferred(",
        )
        self.assertIn("long long expected_generation", body)
        self.assertIn(
            "density_norm_sums_deferred_generation != expected_generation",
            body,
        )
        self.assertIn("density_norm_sums_deferred_blocks = 0;", body)
        self.assertIn("density_norm_sums_deferred_valid = false;", body)
        self.assertIn("density_norm_sums_deferred_generation = 0;", body)
        binding = self.bindings["gpu_discard_density_normalization_sums_deferred"]
        self.assertEqual(binding.return_type, "void")
        self.assertEqual(
            binding.arguments,
            (("long long", "expected_generation"),),
        )

    def test_deferred_normalization_packet_requires_one_exact_generation(self) -> None:
        producer = function_body(
            self.reductions,
            "void gpu_sum_and_normalize_density_pair_deferred(",
        )
        self.assertIn("long long generation", producer)
        reject = producer.index(
            "density_norm_sums_deferred_generation != generation"
        )
        invalidate = producer.index("density_norm_sums_deferred_valid = false;")
        publish_generation = producer.rindex(
            "density_norm_sums_deferred_generation = generation;"
        )
        publish_valid = producer.rindex("density_norm_sums_deferred_valid = true;")
        self.assertLess(reject, invalidate)
        self.assertLess(publish_generation, publish_valid)
        self.assertIn(
            ("long long", "generation"),
            self.bindings[
                "gpu_sum_and_normalize_density_pair_deferred"
            ].arguments,
        )

        consumers = (
            "gpu_density_normalization_sums_deferred_d2h",
            "gpu_expect_basic_reductions_with_deferred_norm",
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
        )
        for operation in consumers:
            with self.subTest(operation=operation):
                body = function_body(self.reductions, f"void {operation}(")
                self.assertIn("long long expected_generation", body)
                mismatch = body.index(
                    "density_norm_sums_deferred_generation != expected_generation"
                )
                mismatch_status = body.index("*status = -15;", mismatch)
                mismatch_return = body.index("return;", mismatch_status)
                first_invalidate = body.index(
                    "density_norm_sums_deferred_valid = false;"
                )
                self.assertLess(mismatch, mismatch_status)
                self.assertLess(mismatch_status, mismatch_return)
                self.assertLess(mismatch_return, first_invalidate)
                self.assertIn(
                    ("long long", "expected_generation"),
                    self.bindings[operation].arguments,
                )


if __name__ == "__main__":
    unittest.main()
