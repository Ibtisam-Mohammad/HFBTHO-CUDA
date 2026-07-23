#!/usr/bin/env python3
"""Focused contracts for checked field-state H2D and unpack endpoints."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


OPERATIONS = (
    "gpu_copy_matrix_h2d_async",
    "gpu_seed_vhb_constants",
    "gpu_unpack_d1s_compact_fields",
    "gpu_unpack_d1s_no_pair_fields",
    "gpu_unpack_force_family_no_pair_fields",
    "gpu_unpack_d1s_no_pair_fields_device_spin",
    "gpu_unpack_d1s_no_pair_fields_rho_power_device_spin",
    "gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin",
    "gpu_build_d1s_no_pair_tur01_density_packet",
)

UNPACK_AND_SEED_OPERATIONS = OPERATIONS[1:-1]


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


class FieldSyncCheckedBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.field = source("hfbtho_gpu_field.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.abi = source("hfbtho_gpu_abi.inc")
        cls.bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(cls.bridge)
        }

    def test_checked_companions_preserve_legacy_abi_arguments(self) -> None:
        for operation in OPERATIONS:
            with self.subTest(operation=operation):
                checked = f"{operation}_checked"
                self.assertEqual(self.bindings[operation].return_type, "void")
                self.assertEqual(self.bindings[checked].return_type, "int")
                self.assertEqual(
                    self.bindings[operation].arguments,
                    self.bindings[checked].arguments,
                )
                self.assertIn(f"HFBTHO_GPU_ABI(int, {checked},", self.abi)

    def test_async_h2d_validates_extent_pointer_and_size_before_copy(self) -> None:
        body = c_function(
            self.kernels, "int gpu_copy_matrix_h2d_async_checked("
        )
        for guard in (
            "rows <= 0",
            "cols <= 0",
            "h_ptr == NULL",
            "d_ptr == NULL",
            "SIZE_MAX / (size_t)cols / sizeof(double)",
        ):
            self.assertIn(guard, body)
        size = body.index(
            "size_t size = (size_t)rows * (size_t)cols * sizeof(double);"
        )
        validation = body.index("rows <= 0")
        overflow = body.index("SIZE_MAX / (size_t)cols / sizeof(double)")
        self.assertLess(validation, size)
        self.assertLess(overflow, size)
        self.assertIn("cudaMemcpy(", body)
        self.assertIn("cudaMemcpyAsync(", body)
        self.assertIn("err != cudaSuccess", body)
        self.assertIn("return 0;", body)
        self.assertIn("return 1;", body)
        self.assertNotIn("CHECK_CUDA", body)

    def test_unpack_launch_status_is_consumed_without_synchronizing(self) -> None:
        helper = c_function(
            self.kernels, "static int gpu_field_endpoint_launch_status("
        )
        self.assertEqual(helper.count("cudaGetLastError()"), 1)
        self.assertIn("err != cudaSuccess", helper)

        for operation in UNPACK_AND_SEED_OPERATIONS:
            with self.subTest(operation=operation):
                body = c_function(self.kernels, f"int {operation}_checked(")
                self.assertIn("gpu_field_endpoint_extent_valid(", body)
                self.assertIn("gpu_field_endpoint_launch_status(endpoint)", body)
                self.assertIn("== NULL", body)
                self.assertNotIn("cudaStreamSynchronize", body)
                self.assertNotIn("cudaDeviceSynchronize", body)
                self.assertNotIn("CHECK_CUDA", body)

    def test_tur01_density_packet_builder_is_checked_and_faultable(self) -> None:
        body = c_function(
            self.field,
            "int gpu_build_d1s_no_pair_tur01_density_packet_checked(",
        )
        for guard in (
            "nghl <= 0",
            "nghl > INT_MAX / 2",
            "d_scalars == nullptr",
            "d_ro == nullptr",
            "d_packet == nullptr",
        ):
            self.assertIn(guard, body)
        self.assertIn('gpu_transaction_fault_should_fail("field.launch")', body)
        self.assertIn("cudaGetLastError()", body)
        self.assertIn("return 0;", body)
        self.assertIn("return 1;", body)
        self.assertNotIn("cudaStreamSynchronize", body)
        self.assertNotIn("CHECK_CUDA", body)

    def test_scalar_and_flag_validation_covers_spin_field_variants(self) -> None:
        seed = c_function(
            self.kernels, "int gpu_seed_vhb_constants_checked("
        )
        self.assertIn("!isfinite(hb0n)", seed)
        self.assertIn("!isfinite(hb0p)", seed)

        spin = c_function(
            self.kernels,
            "int gpu_unpack_d1s_no_pair_fields_device_spin_checked(",
        )
        for guard in (
            "add_central_spin != 0 && add_central_spin != 1",
            "packet_is_iso != 0 && packet_is_iso != 1",
            "!isfinite(crdj0)",
            "!isfinite(crdj1)",
            "add_central_spin != 0 && d_dj == NULL",
        ):
            self.assertIn(guard, spin)

        for operation in (
            "gpu_unpack_d1s_no_pair_fields_rho_power_device_spin",
            "gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin",
        ):
            with self.subTest(operation=operation):
                body = c_function(self.kernels, f"int {operation}_checked(")
                self.assertIn("!isfinite(crdj0)", body)
                self.assertIn("!isfinite(crdj1)", body)
                self.assertIn("d_scalars == NULL", body)
                self.assertIn("d_ro == NULL", body)
                self.assertIn("d_dj == NULL", body)

    def test_legacy_symbols_only_delegate_to_checked_companions(self) -> None:
        for operation in OPERATIONS:
            with self.subTest(operation=operation):
                implementation = (
                    self.field
                    if operation == "gpu_build_d1s_no_pair_tur01_density_packet"
                    else self.kernels
                )
                body = c_function(implementation, f"void {operation}(")
                self.assertIn(f"(void){operation}_checked(", body)
                self.assertNotIn("cudaMemcpy", body)
                self.assertNotIn("<<<", body)
                self.assertNotIn("CHECK_CUDA", body)


if __name__ == "__main__":
    unittest.main()
