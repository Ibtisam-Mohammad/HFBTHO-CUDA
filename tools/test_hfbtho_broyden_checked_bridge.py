#!/usr/bin/env python3
"""Focused checks for the transactional GPU Broyden publication boundary."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
sys.path.insert(0, str(ROOT / "tools"))

import generate_hfbtho_gpu_abi as abi_generator  # noqa: E402


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8")


class HFBTHOBroydenCheckedBridgeTests(unittest.TestCase):
    def setUp(self) -> None:
        self.kernels = source("hfbtho_gpu_kernels.cu")
        self.bridge = source("hfbtho_gpu_bridge.f90")
        self.solver = source("hfbtho_solver.f90")

    def checked_wrapper(self) -> str:
        return self.kernels.split("int gpu_broyden_update_checked(", 1)[1].split(
            "void gpu_broyden_update(", 1
        )[0]

    def checked_impl(self) -> str:
        return self.kernels.split(
            "static int gpu_broyden_update_checked_impl(int n, int m, int iter, double alpha,",
            2,
        )[2].split("// Cleanup function for Broyden history", 1)[0]

    def test_checked_bind_c_signature_and_generated_stub_are_exact(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        checked = bindings["gpu_broyden_update_checked"]
        legacy = bindings["gpu_broyden_update"]
        self.assertEqual(checked.return_type, "int")
        self.assertEqual(checked.arguments, legacy.arguments)
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_broyden_update_checked,",
            source("hfbtho_gpu_abi.inc"),
        )

    def test_single_fault_boundary_precedes_all_authoritative_mutation(self) -> None:
        wrapper = self.checked_wrapper()
        self.assertEqual(wrapper.count('gpu_transaction_fault_should_fail("brin.broyden")'), 1)
        self.assertLess(
            wrapper.index('gpu_transaction_fault_should_fail("brin.broyden")'),
            wrapper.index("gpu_broyden_update_checked_impl("),
        )

    def test_checked_completion_precedes_success_publication(self) -> None:
        wrapper = self.checked_wrapper()
        self.assertIn("m < 0", wrapper)
        self.assertIn("cudaPeekAtLastError()", wrapper)
        self.assertIn("cudaStreamSynchronize(0)", wrapper)
        self.assertLess(wrapper.index("cudaStreamSynchronize(0)"), wrapper.rindex("return 1;"))
        self.assertGreaterEqual(wrapper.count("broyden_checked_failure_invalidate();"), 4)

    def test_failure_invalidation_discards_partial_history_publication(self) -> None:
        invalidation = self.kernels.split(
            "static void broyden_checked_failure_invalidate() {", 1
        )[1].split("static int gpu_broyden_update_checked_impl", 1)[0]
        self.assertIn("broyden_release_history_device_buffers_checked()", invalidation)
        self.assertIn("h_broyden_history_source_iter = NULL;", invalidation)
        self.assertIn("broyden_n_cached = 0;", invalidation)
        self.assertIn("broyden_m_cached = 0;", invalidation)
        self.assertIn("read_wel_broyden_cpu_numerics_free();", invalidation)

    def test_legacy_void_abi_delegates_to_checked_endpoint(self) -> None:
        legacy = self.kernels.split("void gpu_broyden_update(", 1)[1].split(
            "static int broyden_cublas_operation_ok", 1
        )[0]
        self.assertIn("(void)gpu_broyden_update_checked(", legacy)

    def test_authoritative_cublas_results_are_checked(self) -> None:
        impl = self.checked_impl()
        assignments = [
            line.strip()
            for line in impl.splitlines()
            if line.strip().startswith("cstat = cublas")
        ]
        self.assertGreaterEqual(len(assignments), 20)
        for assignment in assignments:
            tail = impl.split(assignment, 1)[1].lstrip().splitlines()[:2]
            self.assertTrue(
                any("broyden_cublas_operation_ok(cstat" in line for line in tail),
                assignment,
            )

    def test_history_allocation_and_zeroing_are_checked_before_cache_publish(self) -> None:
        impl = self.checked_impl()
        for stage in (
            "history_alloc_df",
            "history_alloc_dv",
            "history_alloc_curv",
            "history_alloc_work",
            "history_zero_df",
            "history_zero_dv",
        ):
            self.assertIn(f'"{stage}"', impl)
        publish = impl.index("broyden_n_cached = n;")
        for stage in ("history_alloc_df", "history_alloc_dv", "history_zero_df"):
            self.assertLess(impl.index(f'"{stage}"'), publish)

    def test_only_factorization_failure_is_a_successful_linear_fallback(self) -> None:
        impl = self.checked_impl()
        for stage in (
            "linear_dsytrf_failed",
            "linear_dpotrf_failed",
            "linear_dpotri_failed",
        ):
            branch = impl.split(
                f'if (!broyden_final_sync("{stage}")) return 0;', 1
            )[1]
            self.assertTrue(branch.lstrip().startswith("return 1;"), stage)
        self.assertNotIn("linear_hfb691_device_gamma_failed", impl)
        self.assertNotIn("linear_fused_curv_failed", impl)
        self.assertNotIn("linear_broyden_dot_packet_alloc_failed", impl)

    def test_pointer_mode_restore_and_parallel_workspace_zero_are_checked(self) -> None:
        self.assertIn(
            "static int broyden_cublas_pointer_mode_restore",
            self.kernels,
        )
        self.assertEqual(
            self.kernels.count(
                "int restore_ok = broyden_cublas_pointer_mode_restore(previous_mode);"
            ),
            7,
        )
        parallel = self.kernels.split(
            "static int broyden_parallel_beta_matrix_host", 1
        )[1].split("static int broyden_parallel_work_vector_host", 1)[0]
        self.assertIn("cudaError_t err = cudaMemset", parallel)
        self.assertIn("status=memset_failed", parallel)

    def test_every_solver_broyden_owner_uses_checked_publication(self) -> None:
        self.assertNotIn("Call gpu_broyden_update(", self.solver)
        self.assertEqual(
            self.solver.count("gpu_broyden_status = gpu_broyden_update_checked("),
            6,
        )
        self.assertEqual(
            self.solver.count(
                "If(gpu_broyden_status /= 1_C_INT .Or. (.Not. brin_transaction_commit_success)) Then"
            ),
            3,
        )
        for boundary in (
            "Call gpu_state_begin_brin_publication(",
            "Call gpu_state_commit_brin_publication(",
            "Call gpu_state_abort_brin_publication(",
        ):
            self.assertEqual(self.solver.count(boundary), 6)
        self.assertNotIn("Call gpu_state_mark_brin_ready()", self.solver)

    def test_solver_fails_closed_when_checked_broyden_loses_ownership(self) -> None:
        gamdel = self.solver.split("Subroutine gamdel", 1)[1]
        for reason in (
            "read_wel_broyden_owner_invalid",
            "read_wel_broyden_update_failed",
            "device_broyden_owner_invalid",
            "device_broyden_update_failed",
            "broyden_source_role_invalid",
            "initial_ws_bootstrap_publication_invalid",
            "broyden_owner_invalid",
            "broyden_update_failed",
        ):
            self.assertIn(f"'{reason}'", gamdel)
        self.assertEqual(
            gamdel.count("Call gpu_brin_record_transaction_failure("),
            8,
        )
        reporter = self.solver.split(
            "Subroutine gpu_brin_record_transaction_failure", 1
        )[1].split("End Subroutine gpu_brin_record_transaction_failure", 1)[0]
        self.assertIn("gpu_runtime_policy_report_stage_fallback('broyden'", reporter)
        self.assertIn("'no_valid_owner'", reporter)
        self.assertIn("must_stop = must_stop .Or. (.Not. host_state_valid)", reporter)

    def test_cpu_recovery_proves_exact_extent_and_drains_async_work(self) -> None:
        recovery = self.solver.split(
            "Subroutine gpu_brin_copy_to_host_transaction", 1
        )[1].split("End Subroutine gpu_brin_copy_to_host_transaction", 1)[0]
        self.assertIn("expected_vector_size", recovery.splitlines()[0:4].__str__())
        self.assertIn("Integer(ipr), Intent(In), Optional :: expected_vector_size", recovery)
        extent = recovery.index("If(Present(expected_vector_size)) Then")
        d2h = recovery.index("gpu_get_matrix_d2h_checked", extent)
        self.assertLess(extent, d2h)
        self.assertIn("vector_size /= expected_vector_size", recovery[extent:d2h])
        self.assertIn("'broyden_host_recovery_extent_mismatch'", recovery[extent:d2h])

        launch = recovery.index("gpu_transaction_fault_launch_async_if_requested", d2h)
        sync = recovery.index("gpu_default_stream_synchronize_checked()", launch)
        host_commit = recovery.index("host_brin(1:vector_size) = brin_stage", sync)
        cleanup = recovery.index("900 Continue", host_commit)
        self.assertLess(d2h, launch)
        self.assertLess(launch, sync)
        self.assertLess(sync, host_commit)
        self.assertLess(host_commit, cleanup)

        gamdel = self.solver.split("Subroutine gamdel", 1)[1].split(
            "End Subroutine gamdel", 1
        )[0]
        self.assertIn("broyden_source_stage = gpu_state_brin_stage()", gamdel)
        self.assertIn(
            "broyden_source_stage == gpu_brin_stage_pre_mix_input", gamdel
        )
        self.assertIn("broyden_source_iteration == iiter", gamdel)
        self.assertIn("iiter > 0", gamdel)
        self.assertIn(
            "broyden_source_stage == gpu_brin_stage_post_mix_output", gamdel
        )
        self.assertIn("broyden_source_iteration == iiter - 1", gamdel)
        self.assertIn("'broyden_source_role_invalid'", gamdel)
        recovery_call = gamdel.split(
            "Call gpu_brin_copy_to_host_transaction(brin, broyden_source_iteration", 1
        )[1].split(")", 1)[0]
        self.assertIn("broyden_source_stage", recovery_call)
        self.assertIn("expected_vector_size=Merge(nhhdim4+lambdaMax+2", recovery_call)


if __name__ == "__main__":
    unittest.main()
