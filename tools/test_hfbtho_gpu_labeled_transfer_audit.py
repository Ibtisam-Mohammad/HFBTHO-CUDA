#!/usr/bin/env python3
"""Static contracts for labeled CUDA-to-Fortran transfer audit events."""

from __future__ import annotations

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


class LabeledTransferAuditTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.kernels = source("hfbtho_gpu_kernels.cu")
        cls.reductions = source("hfbtho_gpu_reductions.cu")
        cls.field = source("hfbtho_gpu_field.cu")
        cls.hfbdiag = source("hfbtho_gpu_hfbdiag.cu")

    def test_callback_has_separate_event_and_legacy_predicates(self) -> None:
        self.assertIn("gpu_transfer_audit_event_is_enabled_c", self.utilities)
        self.assertIn("gpu_transfer_audit_record_labeled_c", self.utilities)
        self.assertIn("gpu_transfer_audit_record_error_labeled_c", self.utilities)
        event_query = self.utilities.split(
            "Function gpu_transfer_audit_event_is_enabled_c", 1
        )[1].split("End Function gpu_transfer_audit_event_is_enabled_c", 1)[0]
        self.assertIn("gpu_transfer_audit_enabled .Or. gpu_runtime_audit_enabled", event_query)
        self.assertLess(
            event_query.index("Call init_gpu_runtime_policy()"),
            event_query.index("Call init_gpu_runtime_audit()"),
        )
        labeled = self.utilities.split(
            "Subroutine gpu_transfer_audit_record_labeled_c", 1
        )[1].split("End Subroutine gpu_transfer_audit_record_labeled_c", 1)[0]
        self.assertLess(
            labeled.index("Call init_gpu_runtime_policy()"),
            labeled.index("Call init_gpu_transfer_audit()"),
        )
        self.assertIn("If(gpu_transfer_audit_enabled)", labeled)
        self.assertIn("gpu_runtime_audit_stage_event('transfer'", labeled)
        self.assertIn("phase_name=Trim(label_value)", labeled)
        self.assertIn("event_iteration = Int(iteration, ipr)", labeled)
        self.assertIn("gpu_transfer_audit_iteration_snapshot()", labeled)
        self.assertIn(
            "gpu_transfer_audit_accumulate_c(direction_code, nbytes, elapsed, event_iteration)",
            labeled,
        )
        self.assertIn("Int(generation, i8)", labeled)

        failed = self.utilities.split(
            "Subroutine gpu_transfer_audit_record_error_labeled_c", 1
        )[1].split(
            "End Subroutine gpu_transfer_audit_record_error_labeled_c", 1
        )[0]
        self.assertNotIn("gpu_transfer_audit_accumulate_c", failed)
        self.assertIn("0_i8,", failed)
        self.assertIn("'error'", failed)
        self.assertIn("requested_bytes=", failed)

    def test_kernel_memcpy_failure_emits_labeled_zero_byte_error(self) -> None:
        wrapper = self.kernels.split(
            "static cudaError_t gpu_kernel_audited_memcpy", 1
        )[1].split("/* A real asynchronous", 1)[0]
        self.assertIn("gpu_transfer_audit_record_error_labeled_c(", wrapper)
        self.assertIn('"cuda_memcpy_failed"', wrapper)
        self.assertLess(
            wrapper.index("if (err == cudaSuccess)"),
            wrapper.index("gpu_transfer_audit_record_error_labeled_c("),
        )

    def test_each_cuda_owner_uses_the_single_labeled_sink(self) -> None:
        for name, text in (
            ("kernels", self.kernels),
            ("reductions", self.reductions),
            ("field", self.field),
            ("hfbdiag", self.hfbdiag),
        ):
            with self.subTest(owner=name):
                self.assertIn("gpu_transfer_audit_event_is_enabled_c", text)
                self.assertIn("gpu_transfer_audit_record_labeled_c", text)
        self.assertNotIn("gpu_transfer_audit_record_c(", self.kernels)
        self.assertNotIn("gpu_transfer_audit_record_c(", self.reductions)

    def test_json_only_audit_enters_the_memcpy_wrappers(self) -> None:
        kernel_wrapper = self.kernels.split(
            "static cudaError_t gpu_kernel_audited_memcpy", 1
        )[1].split("/* A real asynchronous", 1)[0]
        self.assertIn("gpu_kernel_transfer_event_enabled_c()", kernel_wrapper)
        self.assertIn("gpu_transfer_audit_record_labeled_c(", kernel_wrapper)
        self.assertIn("gpu_kernel_transfer_audit_print_c(", kernel_wrapper)

        hfbdiag_wrapper = self.hfbdiag.split(
            "static cudaError_t hfbdiag_audited_memcpy(", 1
        )[1].split("// Global state for streams", 1)[0]
        self.assertIn("gpu_transfer_audit_event_is_enabled_c()", hfbdiag_wrapper)
        self.assertIn("hfbdiag_record_transfer(", hfbdiag_wrapper)

    def test_promoted_hfbdiag_host_copies_are_labeled(self) -> None:
        for label in (
            "qp.final_hfb_solver_info_d2h",
            "qp.final_canonical_solver_info_d2h",
            "hfbdiag.metadata_solver_info",
            "hfbdiag.deferred_info_status",
            "hfbdiag.default_info",
            "hfbdiag.queue_info",
            "hfbdiag.wave_info",
        ):
            with self.subTest(label=label):
                self.assertIn(label, self.hfbdiag)

        # Outside the two wrapper implementations, raw host/device copies are
        # forbidden; the remaining direct copies must be device-to-device.
        body = self.hfbdiag.split("// Global state for streams", 1)[1]
        direct = re.findall(
            r"cudaMemcpy(?:Async)?\([^;]+?cudaMemcpy(HostToDevice|DeviceToHost)",
            body,
            flags=re.DOTALL,
        )
        self.assertEqual(direct, [])

    def test_hfb990_async_transfer_is_published_only_after_completion(self) -> None:
        self.assertIn("gpu_transfer_audit_record_error_labeled_c", self.hfbdiag)
        enqueue = self.hfbdiag.split(
            "static bool hfb990_enqueue_deferred_info_status", 1
        )[1].split("static void release_hfb990_deferred_info_status", 1)[0]
        completion = self.hfbdiag.split(
            "static void hfb990_check_deferred_info_status", 1
        )[1].split("static bool hfb990_enqueue_deferred_info_status", 1)[0]
        self.assertIn('"hfbdiag.deferred_info_status", false', enqueue)
        self.assertNotIn("hfbdiag_record_transfer(\n", enqueue)
        self.assertIn("hfbdiag_record_transfer(\n", completion)
        self.assertIn("cudaEventSynchronize", completion)
        self.assertIn("cudaEventQuery", completion)
        self.assertIn("hfb990_fail_deferred_info_transfer_audit", completion)
        self.assertLess(
            completion.index("if (err != cudaSuccess)"),
            completion.index("hfbdiag_record_transfer(\n"),
        )

    def test_legacy_stdout_remains_separate_from_json_event_selection(self) -> None:
        for name, text in (
            ("kernels", self.kernels),
            ("reductions", self.reductions),
            ("field", self.field),
            ("hfbdiag", self.hfbdiag),
        ):
            with self.subTest(owner=name):
                self.assertIn("gpu_transfer_audit_is_enabled_c", text)
                self.assertIn("[GPU_AUDIT]", text)


if __name__ == "__main__":
    unittest.main()
