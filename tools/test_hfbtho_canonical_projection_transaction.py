#!/usr/bin/env python3
"""Contracts for fail-closed canonical projection bridge publication."""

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


def fortran_subroutine(text: str, name: str) -> str:
    start = text.index(f"Subroutine {name}(")
    end_marker = f"End Subroutine {name}"
    end = text.index(end_marker, start) + len(end_marker)
    return text[start:end]


class CanonicalProjectionTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.canonical = source("hfbtho_canonical.f90")
        cls.wrapper = fortran_subroutine(
            cls.bridge, "gpu_canonical_project_ekdk_from_brin"
        )
        cls.canonical_caller = fortran_subroutine(cls.canonical, "Canonical")
        cls.bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(cls.bridge)
        }

    def test_checked_c_binding_preserves_legacy_argument_abi(self) -> None:
        legacy = self.bindings["gpu_project_canonical_ekdk_from_brin"]
        checked = self.bindings["gpu_project_canonical_ekdk_from_brin_checked"]
        self.assertEqual(legacy.return_type, "void")
        self.assertEqual(checked.return_type, "int")
        self.assertEqual(checked.arguments, legacy.arguments)

    def test_outputs_and_optional_status_are_invalidated_before_validation(self) -> None:
        output_init = self.wrapper.index("h_ek = 0.0_8")
        delta_init = self.wrapper.index("h_dk = 0.0_8")
        status_init = self.wrapper.index(
            "If(Present(success)) success = .False."
        )
        validation = self.wrapper.index("If(nd <= 0")
        first_fault = self.wrapper.index("canonical.allocation")
        self.assertLess(output_init, validation)
        self.assertLess(delta_init, validation)
        self.assertLess(status_init, validation)
        self.assertLess(validation, first_fault)
        self.assertIn("Logical, Intent(Out), Optional :: success", self.wrapper)
        self.assertIn("h_ekdk(1:ekdk_size) = 0.0_C_Double", self.wrapper)

    def test_wrapper_checks_host_shape_pointer_and_integer_extent_contracts(self) -> None:
        for condition in (
            "nd <= 0",
            "ibro_start < 0",
            "nhhph < 0",
            "nhhpp < 0",
            "ld_hfbcan < nd",
            ".Not. C_Associated(d_brin)",
            "nd_i8 > c_int_max",
            "nd_i8 > c_int_max / nd_i8",
            "ekdk_size_i8 > c_int_max",
            "h_max_i8 > c_int_max",
            "d_max_i8 > c_int_max",
        ):
            self.assertIn(condition, self.wrapper)
        self.assertIn("packed_max_i8", self.wrapper)

    def test_wrapper_uses_only_checked_transaction_operations(self) -> None:
        self.assertEqual(
            self.wrapper.count("gpu_allocate_matrices_checked("), 2
        )
        for operation in (
            "gpu_copy_matrix_h2d_checked(",
            "gpu_project_canonical_ekdk_from_brin_checked_c(",
            "gpu_get_matrix_d2h_checked(",
            "gpu_default_stream_synchronize_checked()",
        ):
            self.assertEqual(self.wrapper.count(operation), 1)

        for legacy_call in (
            "Call gpu_allocate_matrices(",
            "Call gpu_copy_matrix_h2d(",
            "Call gpu_project_canonical_ekdk_from_brin_c(",
            "Call gpu_get_matrix_d2h(",
            "Call gpu_default_stream_synchronize()",
        ):
            self.assertNotIn(legacy_call, self.wrapper)

    def test_fault_boundaries_are_distinct_and_launch_is_cuda_owned(self) -> None:
        expected_counts = {
            "canonical.allocation": 2,
            "canonical.h2d": 1,
            "canonical.d2h": 1,
            "canonical.async": 1,
        }
        for stage, count in expected_counts.items():
            self.assertEqual(
                self.wrapper.count(
                    f"gpu_transaction_fault_should_fail(C_CHAR_'{stage}'"
                ),
                count,
            )
        self.assertNotIn(
            "gpu_transaction_fault_should_fail(C_CHAR_'canonical.launch'",
            self.wrapper,
        )
        self.assertEqual(
            self.kernels.count(
                'gpu_transaction_fault_should_fail("canonical.launch")'
            ),
            1,
        )

    def test_checked_stage_order_precedes_atomic_output_publication(self) -> None:
        allocation = self.wrapper.rindex("gpu_allocate_matrices_checked(")
        h2d = self.wrapper.index("gpu_copy_matrix_h2d_checked(")
        launch = self.wrapper.index(
            "gpu_project_canonical_ekdk_from_brin_checked_c("
        )
        d2h = self.wrapper.index("gpu_get_matrix_d2h_checked(")
        synchronize = self.wrapper.index(
            "gpu_default_stream_synchronize_checked()"
        )
        publish_ek = self.wrapper.index("h_ek(1:nd) = h_ekdk(1:nd)")
        publish_dk = self.wrapper.index("h_dk(1:nd) = h_ekdk(nd+1:2*nd)")
        publish_status = self.wrapper.index(
            "If(Present(success)) success = .True."
        )
        self.assertLess(allocation, h2d)
        self.assertLess(h2d, launch)
        self.assertLess(launch, d2h)
        self.assertLess(d2h, synchronize)
        self.assertLess(synchronize, publish_ek)
        self.assertLess(publish_ek, publish_dk)
        self.assertLess(publish_dk, publish_status)

    def test_generated_cpu_abi_contains_checked_canonical_symbol(self) -> None:
        generated = source("hfbtho_gpu_abi.inc")
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_project_canonical_ekdk_from_brin_checked,",
            generated,
        )

    def test_canonical_caller_consumes_status_and_reports_legal_fallback(self) -> None:
        call = self.canonical_caller.index(
            "Call gpu_canonical_project_ekdk_from_brin("
        )
        status = self.canonical_caller.index(
            "success=canonical_gpu_projection_success", call
        )
        publish = self.canonical_caller.index(
            "canonical_gpu_projection_ready = canonical_gpu_projection_success",
            status,
        )
        fallback = self.canonical_caller.index(
            "gpu_runtime_policy_report_stage_fallback('canonical_projection'",
            publish,
        )
        cpu_rebuild = self.canonical_caller.index(
            "If(icanon /= 0 .And. (.Not. canonical_gpu_projection_ready)",
            fallback,
        )
        self.assertLess(call, status)
        self.assertLess(status, publish)
        self.assertLess(publish, fallback)
        self.assertLess(fallback, cpu_rebuild)
        self.assertIn("'host_brin'", self.canonical_caller[fallback:cpu_rebuild])
        self.assertIn("canonical_gpu_projection_must_stop", self.canonical_caller)
        self.assertNotIn("canonical_gpu_projection_ready = .True.", self.canonical_caller)


if __name__ == "__main__":
    unittest.main()
