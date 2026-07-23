#!/usr/bin/env python3
"""Focused contracts for the checked Woods-Saxon field seed enqueue."""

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


class HFBTHOWSFieldSeedCheckedBridgeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.checked = function_body(
            cls.kernels,
            "int gpu_seed_ws_fields_from_gauss_checked(",
        )
        cls.legacy = function_body(
            cls.kernels,
            "void gpu_seed_ws_fields_from_gauss(",
        )

    def test_checked_binding_has_exact_legacy_arguments_and_generated_stub(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        checked = bindings["gpu_seed_ws_fields_from_gauss_checked"]
        legacy = bindings["gpu_seed_ws_fields_from_gauss"]
        self.assertEqual(checked.return_type, "int")
        self.assertEqual(legacy.return_type, "void")
        self.assertEqual(checked.arguments, legacy.arguments)
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_seed_ws_fields_from_gauss_checked,",
            source("hfbtho_gpu_abi.inc"),
        )

    def test_checked_entry_validates_extent_and_launch_arithmetic(self) -> None:
        validation = self.checked.split(
            "if (!upload_seed_geometry_x_values", 1
        )[0]
        for guard in (
            "ngh <= 0",
            "ngl <= 0",
            "ngh > INT_MAX / ngl",
            "SIZE_MAX / (size_t)ngl",
            "SIZE_MAX / sizeof(double)",
            "!isfinite(bz)",
            "!isfinite(bp)",
            "bz <= 0.0",
            "bp <= 0.0",
            "!isfinite(amas)",
            "amas <= 0.0",
            "!isfinite(amu)",
            "amu <= 0.0",
            "npr_n < 0",
            "npr_p < 0",
        ):
            self.assertIn(guard, validation)
        self.assertIn("const int blocks = 1 + (nghl - 1) / threads;", self.checked)

    def test_all_host_and_device_pointers_are_rejected_when_null(self) -> None:
        validation = self.checked.split(
            "if (!upload_seed_geometry_x_values", 1
        )[0]
        host_pointers = (
            "h_xh",
            "h_xl",
            "h_r0v",
            "h_av",
            "h_vso",
            "h_rso",
            "h_aso",
        )
        device_pointers = (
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
        )
        for pointer in host_pointers + device_pointers:
            self.assertIn(f"{pointer} == NULL", validation)

    def test_species_parameters_are_finite_and_positive_where_required(self) -> None:
        validation = self.checked.split(
            "if (!upload_seed_geometry_x_values", 1
        )[0]
        for parameter in ("h_r0v", "h_av", "h_vso", "h_rso", "h_aso"):
            self.assertIn(f"!isfinite({parameter}[it])", validation)
        for parameter in ("h_av", "h_aso"):
            self.assertIn(f"{parameter}[it] <= 0.0", validation)
        for parameter in ("h_r0v", "h_rso"):
            self.assertIn(f"{parameter}[it] < 0.0", validation)

    def test_upload_and_launch_failures_propagate_without_clearing_status(self) -> None:
        self.assertIn(
            "if (!upload_seed_geometry_x_values(ngh, ngl, h_xh, h_xl))",
            self.checked,
        )
        upload = self.checked.index("if (!upload_seed_geometry_x_values")
        launch = self.checked.index("k_seed_ws_fields_from_gauss<<<blocks, threads>>>")
        status = self.checked.index("cudaGetLastError()", launch)
        success = self.checked.rindex("return 1;")
        self.assertLess(upload, launch)
        self.assertLess(launch, status)
        self.assertLess(status, success)
        self.assertGreaterEqual(self.checked.count("return 0;"), 4)
        self.assertIn("err != cudaSuccess", self.checked)
        self.assertNotIn("CHECK_CUDA", self.checked)

    def test_endpoint_is_enqueue_only_and_does_not_duplicate_state_faults(self) -> None:
        self.assertNotIn("cudaDeviceSynchronize", self.checked)
        self.assertNotIn("cudaStreamSynchronize", self.checked)
        self.assertNotIn("gpu_default_stream_synchronize", self.checked)
        self.assertNotIn("gpu_transaction_fault_should_fail", self.checked)
        for stage in ("field.h2d", "field.seed_launch", "field.async_sync"):
            self.assertNotIn(stage, self.checked)

    def test_legacy_void_endpoint_delegates_without_direct_cuda_status_macro(self) -> None:
        self.assertIn(
            "(void)gpu_seed_ws_fields_from_gauss_checked(",
            self.legacy,
        )
        self.assertNotIn("k_seed_ws_fields_from_gauss<<<", self.legacy)
        self.assertNotIn("CHECK_CUDA", self.legacy)
        self.assertNotIn("cudaGetLastError", self.legacy)

    def test_state_transaction_consumes_checked_status_before_completion_publish(self) -> None:
        state = source("hfbtho_gpu_state.f90")
        state_body = state.split(
            "Subroutine gpu_state_seed_ws_fields_from_gauss(", 1
        )[1].split("End Subroutine gpu_state_seed_ws_fields_from_gauss", 1)[0]
        self.assertIn(
            "gpu_seed_ws_fields_from_gauss_checked_c => gpu_seed_ws_fields_from_gauss_checked",
            state,
        )
        self.assertNotIn(
            "gpu_seed_ws_fields_from_gauss_c => gpu_seed_ws_fields_from_gauss,",
            state,
        )
        self.assertIn("Int(ngh, i8) * Int(ngl, i8) > Int(Huge(0_C_INT), i8)", state_body)
        self.assertIn("Size(h_xh) < ngh", state_body)
        self.assertIn("Size(h_xl) < ngl", state_body)
        for species_array in ("h_r0v", "h_av", "h_vso", "h_rso", "h_aso"):
            self.assertIn(f"Size({species_array}) < 2", state_body)
        enqueue = state_body.index(
            "op_status = gpu_seed_ws_fields_from_gauss_checked_c("
        )
        enqueue_status = state_body.index(
            "If(op_status /= 1_C_INT) Return", enqueue
        )
        completion = state_body.index(
            "op_status = gpu_default_stream_synchronize_checked()", enqueue_status
        )
        completion_status = state_body.index(
            "If(op_status /= 1_C_INT) Return", completion
        )
        publication = state_body.index(
            "If(Present(success)) success = .True.", completion_status
        )
        self.assertLess(enqueue, enqueue_status)
        self.assertLess(enqueue_status, completion)
        self.assertLess(completion, completion_status)
        self.assertLess(completion_status, publication)


if __name__ == "__main__":
    unittest.main()
