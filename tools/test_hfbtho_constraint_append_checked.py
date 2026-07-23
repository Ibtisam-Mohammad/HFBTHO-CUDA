#!/usr/bin/env python3
"""Focused source contracts for the checked constraint-tail H2D append."""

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


class HFBTHOConstraintAppendCheckedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_broyden_bridge.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.checked = c_function(
            cls.kernels, "int gpu_append_constraints_to_brout_checked("
        )
        cls.legacy = c_function(
            cls.kernels, "void gpu_append_constraints_to_brout("
        )

    def test_checked_binding_and_generated_stub_have_capacity_abi(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        checked = bindings["gpu_append_constraints_to_brout_checked"]
        legacy = bindings["gpu_append_constraints_to_brout"]
        self.assertEqual(checked.return_type, "int")
        self.assertEqual(
            checked.arguments,
            (
                ("void *", "d_brout"),
                ("int", "brout_capacity"),
                ("int", "offset"),
                ("int", "n_constraints"),
                ("void *", "h_constraints"),
            ),
        )
        self.assertEqual(legacy.return_type, "void")
        self.assertEqual(
            legacy.arguments,
            (
                ("void *", "d_brout"),
                ("int", "offset"),
                ("int", "n_constraints"),
                ("void *", "h_constraints"),
            ),
        )
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_append_constraints_to_brout_checked,",
            source("hfbtho_gpu_abi.inc"),
        )

    def test_validation_covers_nulls_capacity_bounds_and_overflow(self) -> None:
        fault = self.checked.index(
            'gpu_transaction_fault_should_fail("brout.constraints_h2d")'
        )
        validation = self.checked[:fault]
        for condition in (
            "d_brout == nullptr",
            "h_constraints == nullptr",
            "brout_capacity <= 0",
            "offset < 0",
            "n_constraints <= 0",
            "offset > brout_capacity",
            "n_constraints > brout_capacity - offset",
            "(size_t)brout_capacity > SIZE_MAX / sizeof(double)",
            "(size_t)offset > SIZE_MAX / sizeof(double)",
            "(size_t)n_constraints > SIZE_MAX / sizeof(double)",
        ):
            self.assertIn(condition, validation)
        self.assertNotIn("offset + n_constraints", validation)

    def test_fault_is_single_and_precedes_authoritative_mutation(self) -> None:
        fault = 'gpu_transaction_fault_should_fail("brout.constraints_h2d")'
        self.assertEqual(self.checked.count(fault), 1)
        self.assertLess(self.checked.index(fault), self.checked.index("cudaMemcpy("))

    def test_copy_and_default_stream_completion_are_checked(self) -> None:
        self.assertIn(
            "const size_t byte_offset = (size_t)offset * sizeof(double);",
            self.checked,
        )
        self.assertIn("(unsigned char*)d_brout + byte_offset", self.checked)
        self.assertIn("cudaError_t err = cudaMemcpy(", self.checked)
        self.assertIn("cudaMemcpyHostToDevice", self.checked)
        self.assertIn("if (err != cudaSuccess)", self.checked)
        sync = self.checked.index("err = cudaStreamSynchronize(0);")
        self.assertGreater(sync, self.checked.index("cudaMemcpy("))
        self.assertLess(sync, self.checked.rindex("return 1;"))
        self.assertGreaterEqual(self.checked.count("if (err != cudaSuccess)"), 2)

    def test_legacy_void_wrapper_delegates_with_overflow_safe_capacity(self) -> None:
        self.assertIn("offset > INT_MAX - n_constraints", self.legacy)
        self.assertIn("return;", self.legacy)
        self.assertIn("nominal_capacity = offset + n_constraints;", self.legacy)
        self.assertIn(
            "(void)gpu_append_constraints_to_brout_checked(", self.legacy
        )
        self.assertEqual(self.legacy.count("cudaMemcpy("), 0)


if __name__ == "__main__":
    unittest.main()
