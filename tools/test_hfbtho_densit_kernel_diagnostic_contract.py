#!/usr/bin/env python3
"""Fail-closed contracts for device-side density diagnostics."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


def source(name: str) -> str:
    return (SRC / name).read_text(encoding="utf-8", errors="strict")


def c_body(text: str, signature: str) -> str:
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
    raise AssertionError(f"unterminated C/CUDA function: {signature}")


class DensitKernelDiagnosticContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.densit = source("hfbtho_densit_gpu.f90")
        cls.bridge = source("hfbtho_gpu_bridge.f90")

    def test_status_values_and_device_bits_are_stable(self) -> None:
        for declaration in (
            "DENSIT_CHECKED_FAILURE = 0",
            "DENSIT_CHECKED_SUCCESS = 1",
            "DENSIT_CHECKED_QHLA_OOB = -1",
            "DENSIT_CHECKED_NONFINITE_INPUT = -2",
            "DENSIT_CHECKED_MULTIPLE_DIAGNOSTICS = -3",
            "DENSIT_CHECKED_INVALID_BLOCK_BOUNDS = -4",
            "DENSIT_CHECKED_INVALID_QP_BOUNDS = -5",
            "DENSIT_DIAGNOSTIC_QHLA_OOB = 1",
            "DENSIT_DIAGNOSTIC_NONFINITE_INPUT = 2",
            "DENSIT_DIAGNOSTIC_INVALID_BLOCK_BOUNDS = 4",
            "DENSIT_DIAGNOSTIC_INVALID_QP_BOUNDS = 8",
        ):
            with self.subTest(declaration=declaration):
                self.assertIn(declaration, self.kernels)

        for declaration in (
            "densit_checked_qhla_oob = -1_C_Int",
            "densit_checked_nonfinite_input = -2_C_Int",
            "densit_checked_multiple_diagnostics = -3_C_Int",
            "densit_checked_invalid_block_bounds = -4_C_Int",
            "densit_checked_invalid_qp_bounds = -5_C_Int",
        ):
            with self.subTest(declaration=declaration):
                self.assertIn(declaration, self.densit)

    def test_common_body_records_every_existing_oob_or_nonfinite_diagnostic(self) -> None:
        body = c_body(self.kernels, "__device__ DensitAccum densit_compute_body(")
        self.assertEqual(body.count("densit_record_first_diagnostic("), 13)
        self.assertEqual(body.count("DENSIT_DIAGNOSTIC_QHLA_OOB"), 2)
        self.assertEqual(body.count("DENSIT_DIAGNOSTIC_NONFINITE_INPUT"), 6)
        self.assertEqual(body.count("DENSIT_DIAGNOSTIC_INVALID_BLOCK_BOUNDS"), 1)
        self.assertEqual(body.count("DENSIT_DIAGNOSTIC_INVALID_QP_BOUNDS"), 4)
        self.assertEqual(body.count("!isfinite(qhla)"), 2)
        self.assertIn("!isfinite(val_v)", body)
        self.assertIn("!isfinite(val_v) || !isfinite(val_u)", body)
        self.assertNotIn("isnan(", body)
        self.assertEqual(body.count("JA < 1 || JA > qhla_stride"), 2)
        self.assertIn("kd_val > n_states - ka_val", body)
        self.assertIn("ND > qhla_stride - IM", body)
        self.assertIn("blocked_k0 > kd_val", body)
        metadata_guard = body.index("DENSIT_DIAGNOSTIC_INVALID_BLOCK_BOUNDS")
        self.assertLess(metadata_guard, body.index("d_kpwi[K_global - 1]"))
        self.assertLess(metadata_guard, body.index("d_fn_T[K_global_abs - 1]"))
        self.assertEqual(body.count("ND > rv_max - kpwi_val"), 2)
        self.assertEqual(body.count("rv_idx >= 0 && rv_idx < rv_max"), 2)

        # d_ns shares the QHLA basis-row extent.  It must not be dereferenced
        # until the per-column JA bound (not merely the flattened bound) passes.
        for branch in body.split("JA < 1 || JA > qhla_stride")[1:]:
            self.assertLess(branch.index("continue;"), branch.index("d_ns[JA - 1]"))

    def test_single_pair_and_fixed_block_variants_share_the_guarded_body(self) -> None:
        single = c_body(self.kernels, "__global__ void k_densit(")
        pair = c_body(self.kernels, "__global__ void k_densit_pair(")
        fixed_block = c_body(
            self.kernels, "__global__ void k_densit_pair_fixed_block_partials("
        )
        self.assertEqual(single.count("densit_accumulate_body("), 1)
        self.assertEqual(pair.count("densit_accumulate_body("), 2)
        self.assertEqual(fixed_block.count("densit_compute_body("), 2)

    def test_checked_wrappers_reset_launch_complete_and_decode_before_success(self) -> None:
        for operation, launches in (
            ("gpu_launch_densit_checked", ("k_densit<<<",)),
            (
                "gpu_launch_densit_pair_checked",
                (
                    "k_densit_pair<<<",
                    "k_densit_pair_fixed_block_partials<<<",
                    "k_densit_pair_fixed_block_merge<<<",
                ),
            ),
        ):
            with self.subTest(operation=operation):
                body = c_body(self.kernels, f"int {operation}(")
                prepare = body.index("densit_prepare_diagnostic_flags()")
                completion = body.index("densit_complete_diagnostic_flags(")
                self.assertIn(f'"{operation}"', body[completion:])
                launch_check = body.index("cudaGetLastError()")
                lock = body.index("densit_diagnostic_lock_acquire()")
                self.assertLess(lock, prepare)
                self.assertEqual(body.count("densit_diagnostic_lock_acquire()"), 1)
                expected_releases = (
                    5 if operation == "gpu_launch_densit_pair_checked" else 3
                )
                self.assertEqual(
                    body.count("densit_diagnostic_lock_release()"),
                    expected_releases,
                )
                self.assertLess(prepare, launch_check)
                self.assertLess(launch_check, completion)
                for launch in launches:
                    self.assertLess(prepare, body.index(launch))
                    self.assertLess(body.index(launch), completion)

        completion = c_body(
            self.kernels, "static int densit_complete_diagnostic_flags("
        )
        self.assertIn("gpu_kernel_audited_memcpy(", completion)
        self.assertIn('cudaMemcpyDeviceToHost, "D2H", "densit.kernel_diagnostic_flags"', completion)
        self.assertIn("hfbtho_gpu_quarantine_cuda_context", completion)
        self.assertIn("DENSIT_CHECKED_QHLA_OOB", completion)
        self.assertIn("DENSIT_CHECKED_NONFINITE_INPUT", completion)
        self.assertIn("DENSIT_CHECKED_INVALID_BLOCK_BOUNDS", completion)
        self.assertIn("DENSIT_CHECKED_INVALID_QP_BOUNDS", completion)
        self.assertIn("DENSIT_CHECKED_MULTIPLE_DIAGNOSTICS", completion)

        prepare = c_body(
            self.kernels, "static int densit_prepare_diagnostic_flags("
        )
        self.assertIn("cudaMemsetAsync(", prepare)
        self.assertIn("d_densit_diagnostic_flags_address, 0, sizeof(int), 0", prepare)

    def test_host_scalars_are_validated_before_device_metadata_can_be_indexed(self) -> None:
        single = c_body(self.kernels, "int gpu_launch_densit_checked(")
        for guard in (
            "switch_temp < 0 || switch_temp > 1",
            "it < 1 || it > 2",
            "is_proton < 0 || is_proton > 1",
            "parity < 0 || parity > 1",
            "local_ro_dj_only < 0",
            "local_ro_dj_only > 1",
            "it == 1 && is_proton == 0 && offset == 0",
            "it == 2 && is_proton == 1 && offset == nghl",
        ):
            with self.subTest(single_guard=guard):
                self.assertIn(guard, single)
        self.assertLess(single.index("it < 1 || it > 2"), single.index("k_densit<<<"))

        pair = c_body(self.kernels, "int gpu_launch_densit_pair_checked(")
        for guard in (
            "switch_temp < 0 || switch_temp > 1",
            "parity < 0 || parity > 1",
            "local_ro_dj_only < 0 || local_ro_dj_only > 1",
        ):
            with self.subTest(pair_guard=guard):
                self.assertIn(guard, pair)
        self.assertLess(pair.index("switch_temp < 0"), pair.index("k_densit_pair"))

    def test_fortran_aborts_density_transaction_with_specific_reason(self) -> None:
        for reason in (
            "density_qhla_index_oob",
            "density_nonfinite_input",
            "density_multiple_device_diagnostics",
            "density_pair_qhla_index_oob",
            "density_pair_nonfinite_input",
            "density_pair_multiple_device_diagnostics",
            "density_invalid_block_bounds",
            "density_invalid_qp_bounds",
            "density_pair_invalid_block_bounds",
            "density_pair_invalid_qp_bounds",
        ):
            with self.subTest(reason=reason):
                self.assertIn(reason, self.densit)
        self.assertEqual(self.densit.count("Select Case(operation_status)"), 2)
        self.assertEqual(
            self.densit.count("Case(densit_checked_qhla_oob)"), 2
        )
        self.assertEqual(
            self.densit.count("Case(densit_checked_nonfinite_input)"), 2
        )
        self.assertEqual(
            self.densit.count("Case(densit_checked_multiple_diagnostics)"), 2
        )
        self.assertEqual(
            self.densit.count("Case(densit_checked_invalid_block_bounds)"), 2
        )
        self.assertEqual(
            self.densit.count("Case(densit_checked_invalid_qp_bounds)"), 2
        )
        compute = self.densit.split("Subroutine compute_densit_gpu(", 1)[1].split(
            "End Subroutine compute_densit_gpu", 1
        )[0]
        first_launch = compute.index("gpu_launch_densit_checked(")
        first_status = compute.index("If(operation_status /= 1_C_Int)", first_launch)
        pair_launch = compute.index("gpu_launch_densit_pair_checked(")
        pair_status = compute.index("If(operation_status /= 1_C_Int)", pair_launch)
        publication = compute.index("gpu_state_commit_density_publication(")
        self.assertLess(first_launch, first_status)
        self.assertLess(first_status, publication)
        self.assertLess(pair_launch, pair_status)
        self.assertLess(pair_status, publication)

    def test_public_abi_is_unchanged_and_generated_cpu_stub_table_is_current(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        for operation in ("gpu_launch_densit", "gpu_launch_densit_pair"):
            checked = bindings[f"{operation}_checked"]
            legacy = bindings[operation]
            self.assertEqual(checked.return_type, "int")
            self.assertEqual(legacy.return_type, "void")
            self.assertEqual(checked.arguments, legacy.arguments)

        abi_table = source("hfbtho_gpu_abi.inc")
        for operation, return_type in (
            ("gpu_launch_densit", "void"),
            ("gpu_launch_densit_checked", "int"),
            ("gpu_launch_densit_pair", "void"),
            ("gpu_launch_densit_pair_checked", "int"),
        ):
            self.assertIn(
                f"HFBTHO_GPU_ABI({return_type}, {operation},", abi_table
            )
        stub = source("hfbtho_gpu_cpu_stub.c")
        self.assertIn('#include "hfbtho_gpu_abi.inc"', stub)


if __name__ == "__main__":
    unittest.main()
