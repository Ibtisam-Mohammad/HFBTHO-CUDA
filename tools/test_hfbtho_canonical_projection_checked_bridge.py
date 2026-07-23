#!/usr/bin/env python3
"""Source contracts for the checked canonical-projection CUDA enqueue."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
KERNELS_PATH = ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu"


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


class CanonicalProjectionCheckedBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = KERNELS_PATH.read_text(encoding="utf-8", errors="strict")
        cls.checked = function_body(
            cls.kernels,
            "int gpu_project_canonical_ekdk_from_brin_checked(",
        )
        cls.wrapper = function_body(
            cls.kernels,
            "void gpu_project_canonical_ekdk_from_brin(",
        )

    def test_checked_endpoint_validates_all_dimensions_and_pointers(self) -> None:
        validation = self.checked.split(
            'gpu_transaction_fault_should_fail("canonical.launch")', 1
        )[0]
        for condition in (
            "nd <= 0",
            "ibro_start < 0",
            "nhhph < 0",
            "nhhpp < 0",
            "d_brin == NULL",
            "d_hfbcan == NULL",
            "d_ekdk == NULL",
        ):
            self.assertIn(condition, validation)

    def test_checked_endpoint_guards_every_kernel_index_product_and_offset(self) -> None:
        validation = self.checked.split(
            'gpu_transaction_fault_should_fail("canonical.launch")', 1
        )[0]
        for guard in (
            "nd > INT_MAX / nd",
            "nd > INT_MAX / 2",
            "nd_size > SIZE_MAX / nd_size",
            "nd_size * nd_size > SIZE_MAX / sizeof(double)",
            "nd_size > SIZE_MAX / 2",
            "2 * nd_size > SIZE_MAX / sizeof(double)",
            "h_max > INT_MAX",
            "d_max > INT_MAX",
            "SIZE_MAX / sizeof(double)",
        ):
            self.assertIn(guard, validation)
        self.assertIn("packed_max", validation)
        self.assertIn("ibro_start", validation)

    def test_checked_endpoint_has_one_canonical_launch_fault_boundary(self) -> None:
        self.assertEqual(
            self.checked.count(
                'gpu_transaction_fault_should_fail("canonical.launch")'
            ),
            1,
        )
        self.assertNotIn("canonical.allocation", self.checked)
        self.assertNotIn("canonical.h2d", self.checked)
        self.assertNotIn("canonical.d2h", self.checked)
        self.assertNotIn("canonical.async_sync", self.checked)

    def test_checked_endpoint_propagates_immediate_launch_status(self) -> None:
        fault = self.checked.index(
            'gpu_transaction_fault_should_fail("canonical.launch")'
        )
        launch = self.checked.index(
            "k_project_canonical_ekdk_from_brin<<<blocks, threads>>>"
        )
        status = self.checked.index("cudaGetLastError()")
        self.assertLess(fault, launch)
        self.assertLess(launch, status)
        self.assertIn("err != cudaSuccess", self.checked)
        self.assertIn("return 0;", self.checked)
        self.assertIn("return 1;", self.checked)
        self.assertNotIn("CHECK_CUDA", self.checked)

    def test_checked_endpoint_is_enqueue_only(self) -> None:
        self.assertNotIn("cudaStreamSynchronize", self.checked)
        self.assertNotIn("cudaDeviceSynchronize", self.checked)
        self.assertNotIn("cudaMemcpy", self.checked)
        self.assertNotIn("cudaMalloc", self.checked)

    def test_legacy_void_symbol_delegates_to_checked_endpoint(self) -> None:
        self.assertIn(
            "gpu_project_canonical_ekdk_from_brin_checked(",
            self.wrapper,
        )
        self.assertNotIn("k_project_canonical_ekdk_from_brin<<<", self.wrapper)


if __name__ == "__main__":
    unittest.main()
