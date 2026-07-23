#!/usr/bin/env python3
"""Source contracts for fail-closed CUDA pack-geometry producers."""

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


GEOMETRY_OPERATIONS = (
    "gpu_seed_pack_geometry_ho_from_nodes",
    "gpu_seed_pack_geometry_ho_from_nodes_device_basis",
)

GEOMETRY_POINTERS = {
    "gpu_seed_pack_geometry_ho_from_nodes": (
        "h_xh",
        "h_wh",
        "h_xl",
        "h_wl",
        "h_nz",
        "h_nr",
        "h_nl",
        "d_QHLA",
        "d_FI2D",
        "d_FI1Z",
        "d_FI1R",
        "d_y",
    ),
    "gpu_seed_pack_geometry_ho_from_nodes_device_basis": (
        "h_xh",
        "h_wh",
        "h_xl",
        "h_wl",
        "d_nz",
        "d_nr",
        "d_nl",
        "d_QHLA",
        "d_FI2D",
        "d_FI1Z",
        "d_FI1R",
        "d_y",
    ),
}

PACK_POINTERS = (
    "d_id",
    "d_ia",
    "d_ns",
    "d_allibro",
    "d_y",
    "d_QHLA",
    "d_FI1R",
    "d_FI1Z",
    "d_FI2D",
    "d_vn",
    "d_vp",
    "d_dvn",
    "d_dvp",
    "d_vrn",
    "d_vrp",
    "d_vzn",
    "d_vzp",
    "d_vdn",
    "d_vdp",
    "d_vsn",
    "d_vsp",
    "d_vhbn",
    "d_vhbp",
    "d_vSZFIn",
    "d_vSFIZn",
    "d_vSRFIn",
    "d_vSFIRn",
    "d_vSZFIp",
    "d_vSFIZp",
    "d_vSRFIp",
    "d_vSFIRp",
    "d_brout",
)

PACK_OPERATIONS = (
    "gpu_launch_pack_skyrme",
    "gpu_launch_pack_skyrme_compensated",
    "gpu_launch_pack_skyrme_cpu_order",
)


class PackGeometryCheckedBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.pack = source("hfbtho_gpu_pack_skyrme.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(cls.bridge)
        }

    def test_checked_fortran_bindings_preserve_legacy_argument_abis(self) -> None:
        checked_operations = (
            "gpu_seed_pack_geometry_ho_from_nodes_checked",
            "gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked",
            "gpu_launch_pack_skyrme_checked",
            "gpu_launch_pack_skyrme_compensated_checked",
            "gpu_launch_pack_skyrme_cpu_order_checked",
            "gpu_copy_matrix_d2d_checked",
        )
        for checked_name in checked_operations:
            with self.subTest(operation=checked_name):
                legacy_name = checked_name.removesuffix("_checked")
                checked = self.bindings[checked_name]
                legacy = self.bindings[legacy_name]
                self.assertEqual(checked.return_type, "int")
                self.assertEqual(legacy.return_type, "void")
                self.assertEqual(checked.arguments, legacy.arguments)

    def test_geometry_void_abi_wrappers_delegate_to_checked_companions(self) -> None:
        for operation in GEOMETRY_OPERATIONS:
            with self.subTest(operation=operation):
                checked = function_body(self.kernels, f"int {operation}_checked(")
                wrapper = function_body(self.kernels, f"void {operation}(")
                self.assertIn("return 0;", checked)
                self.assertIn("return 1;", checked)
                self.assertIn(f"{operation}_checked(", wrapper)

    def test_geometry_checked_entries_validate_extents_scalars_and_pointers(self) -> None:
        for operation in GEOMETRY_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.kernels, f"int {operation}_checked(")
                validation = body.split(
                    'gpu_transaction_fault_should_fail("pack_geometry.allocation")',
                    1,
                )[0]
                for dimension in ("ngh <= 0", "ngl <= 0", "ntx <= 0"):
                    self.assertIn(dimension, validation)
                self.assertIn("ngh > INT_MAX / ngl", validation)
                self.assertIn("ntx > INT_MAX / (ngh * ngl)", validation)
                for scalar in ("!isfinite(bz)", "!isfinite(bp)", "bz <= 0.0", "bp <= 0.0"):
                    self.assertIn(scalar, validation)
                for pointer in GEOMETRY_POINTERS[operation]:
                    self.assertIn(f"{pointer} == NULL", validation)

    def test_geometry_entries_propagate_owned_failure_boundaries(self) -> None:
        for operation in GEOMETRY_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.kernels, f"int {operation}_checked(")
                for stage in ("allocation", "h2d", "launch"):
                    self.assertIn(
                        f'gpu_transaction_fault_should_fail("pack_geometry.{stage}")',
                        body,
                    )
                self.assertIn("ensure_seed_geometry_cache(", body)
                self.assertIn("upload_seed_geometry_x_values(", body)
                self.assertIn("upload_seed_geometry_w_values(", body)
                self.assertIn("cudaGetLastError()", body)
                self.assertNotIn("CHECK_CUDA", body)

    def test_host_basis_uploads_are_individually_status_checked(self) -> None:
        body = function_body(
            self.kernels,
            "int gpu_seed_pack_geometry_ho_from_nodes_checked(",
        )
        self.assertEqual(body.count("cudaMemcpy("), 3)
        for cache, host in (("d_seed_nz_cached", "h_nz"),
                            ("d_seed_nr_cached", "h_nr"),
                            ("d_seed_nl_cached", "h_nl")):
            self.assertIn(f"cudaMemcpy({cache}, {host}", body)
        self.assertGreaterEqual(body.count("err != cudaSuccess"), 4)
        self.assertEqual(
            body.count("seed_geometry_last_copy_bytes += (long long)bytes_ntx_i;"),
            3,
        )

    def test_pack_checked_entry_validates_dimensions_and_all_required_pointers(self) -> None:
        for operation in PACK_OPERATIONS:
            with self.subTest(operation=operation):
                body = function_body(self.pack, f"int {operation}_checked(")
                validation = body.split(
                    'gpu_transaction_fault_should_fail("pack_geometry.launch")', 1
                )[0]
                for dimension in (
                    "nghl <= 0",
                    "nbx <= 0",
                    "nhhdim <= 0",
                    "brout_size <= 0",
                    "qhla_stride <= 0",
                    "rk_stride < 0",
                    "nhhdim > INT_MAX / 4",
                    "brout_size < 4 * nhhdim",
                ):
                    self.assertIn(dimension, validation)
                for pointer in PACK_POINTERS:
                    self.assertIn(f"{pointer} == nullptr", validation)
                self.assertIn("kindhfb < 0", validation)
                self.assertIn("rk_stride <= 0 || d_rk == nullptr", validation)

    def test_pack_launch_propagates_immediate_status_and_void_wrapper_delegates(self) -> None:
        kernels = {
            "gpu_launch_pack_skyrme": "k_pack_skyrme<<<blocks, threads>>>",
            "gpu_launch_pack_skyrme_compensated":
                "k_pack_skyrme_compensated<<<blocks, threads>>>",
            "gpu_launch_pack_skyrme_cpu_order":
                "k_pack_skyrme_cpu_order<<<nbx, 1>>>",
        }
        for operation in PACK_OPERATIONS:
            with self.subTest(operation=operation):
                checked = function_body(self.pack, f"int {operation}_checked(")
                wrapper = function_body(self.pack, f"void {operation}(")
                self.assertIn(
                    'gpu_transaction_fault_should_fail("pack_geometry.launch")',
                    checked,
                )
                self.assertIn(kernels[operation], checked)
                self.assertIn("cudaGetLastError()", checked)
                self.assertIn("return 0;", checked)
                self.assertIn("return 1;", checked)
                self.assertIn(f"{operation}_checked(", wrapper)

    def test_enqueue_bridges_leave_async_completion_to_transaction_owner(self) -> None:
        checked_bodies = [
            function_body(self.kernels, f"int {operation}_checked(")
            for operation in GEOMETRY_OPERATIONS
        ]
        checked_bodies.extend(
            function_body(self.pack, f"int {operation}_checked(")
            for operation in PACK_OPERATIONS
        )
        for body in checked_bodies:
            self.assertNotIn("cudaStreamSynchronize", body)
            self.assertNotIn("cudaDeviceSynchronize", body)
            self.assertNotIn('"pack_geometry.async_sync"', body)

    def test_pack_unit_uses_the_shared_one_shot_fault_injector(self) -> None:
        self.assertIn(
            'extern "C" int gpu_transaction_fault_should_fail(const char* stage);',
            self.pack,
        )


if __name__ == "__main__":
    unittest.main()
