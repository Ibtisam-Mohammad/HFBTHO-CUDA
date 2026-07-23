#!/usr/bin/env python3
"""Source contracts for deterministic finite-range Gogny trace reduction."""

from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu"
BRIDGE = ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90"
ABI = ROOT / "code" / "src" / "hfbtho_gpu_abi.inc"
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


def braced_body(source: str, marker: str) -> str:
    """Return the brace-balanced definition beginning at marker."""
    start = source.find(marker)
    if start < 0:
        raise AssertionError(f"missing source marker: {marker}")
    open_brace = source.find("{", start)
    if open_brace < 0:
        raise AssertionError(f"missing opening brace after: {marker}")
    depth = 0
    for index in range(open_brace, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return source[start : index + 1]
    raise AssertionError(f"unterminated definition: {marker}")


class GognyFiniteRangeTraceDeterminismTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = SOURCE.read_text(encoding="utf-8", errors="strict")
        cls.bridge = BRIDGE.read_text(encoding="utf-8", errors="strict")
        cls.abi = ABI.read_text(encoding="utf-8", errors="strict")
        cls.solver = SOLVER.read_text(encoding="utf-8", errors="strict")

    def test_producer_writes_block_indexed_partials_without_global_atomics(self) -> None:
        producer = braced_body(
            self.source, "__global__ void k_gogny_finite_range_trace_packet("
        )
        self.assertNotIn("atomicAdd(", producer)
        self.assertIn("const size_t partial_base = (size_t)(ib - 1) * 6U;", producer)
        for component in range(6):
            self.assertIn(
                f"d_partials[partial_base + {component}] = s{component}[0];",
                producer,
            )

    def test_finalizer_owns_each_output_and_visits_blocks_in_fixed_order(self) -> None:
        finalizer = braced_body(
            self.source,
            "__global__ void k_finalize_gogny_finite_range_trace_packet(",
        )
        self.assertIn("const int component = (int)threadIdx.x;", finalizer)
        self.assertIn("if (blockIdx.x != 0 || component >= 6) return;", finalizer)
        self.assertIn("for (int ib = 0; ib < nb; ++ib)", finalizer)
        self.assertIn(
            "sum += d_partials[(size_t)ib * 6U + (size_t)component];",
            finalizer,
        )
        self.assertIn("d_out[component] = sum;", finalizer)
        self.assertNotIn("atomicAdd(", finalizer)

    def test_workspace_is_cached_sized_and_released(self) -> None:
        allocator = braced_body(
            self.source,
            "static double* gpu_gogny_finite_range_trace_partial_buffer(",
        )
        cleanup = braced_body(self.source, "void gpu_reductions_scratch_finalize()")
        self.assertIn(
            "static double* d_gogny_finite_range_trace_partials_cached = nullptr;",
            self.source,
        )
        self.assertIn("return components * (size_t)nb;", self.source)
        self.assertIn("count * sizeof(double)", allocator)
        self.assertIn("cudaMalloc", allocator)
        self.assertIn("cudaFree(d_gogny_finite_range_trace_partials_cached)", cleanup)
        self.assertIn(
            "d_gogny_finite_range_trace_partials_count_cached = 0;", cleanup
        )

    def test_every_six_output_call_site_runs_checked_producer_and_finalizer(self) -> None:
        callers = (
            "void gpu_launch_gogny_finite_range_traces(",
            "void gpu_launch_gogny_finite_range_jx_traces(",
            "void gpu_expect_fused_nocoul_reductions(",
            "void gpu_expect_fused_nocoul_reductions_with_deferred_norm(",
        )
        for marker in callers:
            with self.subTest(caller=marker):
                body = braced_body(self.source, marker)
                self.assertIn("gpu_gogny_finite_range_trace_partial_buffer(nb)", body)
                self.assertIn("k_gogny_finite_range_trace_packet<<<", body)
                self.assertIn(
                    "k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>", body
                )
                self.assertGreaterEqual(body.count("cudaGetLastError()"), 2)
                self.assertNotIn("cudaDeviceSynchronize()", body)

        self.assertEqual(
            self.source.count("k_gogny_finite_range_trace_packet<<<"), 4
        )
        self.assertEqual(
            self.source.count(
                "k_finalize_gogny_finite_range_trace_packet<<<1, 32>>>"
            ),
            4,
        )

    def test_fused_transaction_paths_fault_inject_new_workspace_allocation(self) -> None:
        for marker in (
            "void gpu_expect_fused_nocoul_reductions(",
            "void gpu_expect_fused_nocoul_reductions_with_deferred_norm(",
        ):
            with self.subTest(caller=marker):
                body = braced_body(self.source, marker)
                self.assertIn("trace_partial_allocation_needed", body)
                self.assertIn(
                    "gpu_gogny_finite_range_trace_partial_allocation_needed(nb)",
                    body,
                )
                self.assertIn(
                    'gpu_transaction_fault_should_fail("densit.allocation")', body
                )

    def test_plain_endpoint_has_distinct_checked_statuses(self) -> None:
        endpoint = braced_body(
            self.source, "void gpu_launch_gogny_finite_range_traces("
        )
        self.assertIn("double* out_vals, int* status", endpoint)
        self.assertIn("if (status == nullptr) return;", endpoint)
        self.assertIn("*status = -1;", endpoint)
        for status in range(-2, -7, -1):
            with self.subTest(status=status):
                self.assertIn(f"*status = {status};", endpoint)
        self.assertEqual(endpoint.count("*status = 0;"), 1)
        self.assertLess(
            endpoint.index("for (int i = 0; i < 6; ++i) out_vals[i] = 0.0;"),
            endpoint.index("if (status == nullptr) return;"),
        )
        self.assertLess(
            endpoint.index("for (int i = 0; i < 6; ++i) out_vals[i] = h_trace_product_out_cached[i];"),
            endpoint.rindex("*status = 0;"),
        )

    def test_checked_status_is_carried_through_bridge_and_generated_abi(self) -> None:
        bridge_endpoint = self.bridge.split(
            "Subroutine gpu_launch_gogny_finite_range_traces(", 1
        )[1].split("End Subroutine gpu_launch_gogny_finite_range_traces", 1)[0]
        self.assertIn("d_delta_dir, d_rk, d_ak, out_vals, status)", bridge_endpoint)
        self.assertIn("Integer(C_Int), Intent(Out) :: status", bridge_endpoint)

        abi_endpoint = self.abi.split(
            "HFBTHO_GPU_ABI(void, gpu_launch_gogny_finite_range_traces,", 1
        )[1].split("HFBTHO_GPU_ABI(", 1)[0]
        self.assertIn("double *out_vals, int *status", abi_endpoint)
        self.assertIn("(void)out_vals, (void)status", abi_endpoint)

    def test_solver_fails_closed_before_consuming_plain_trace_outputs(self) -> None:
        trace_section = self.solver.split("! Finite range traces", 1)[1].split(
            "! Coulomb Gaussians traces", 1
        )[0]
        self.assertEqual(
            trace_section.count("Call gpu_launch_gogny_finite_range_traces"), 1
        )
        call_and_tail = trace_section.split(
            "Call gpu_launch_gogny_finite_range_traces", 1
        )[1]
        self.assertIn("fr_trace_vals, fr_trace_status)", call_and_tail)
        status_check = call_and_tail.index("If(fr_trace_status /= 0_C_Int) Then")
        first_consumer = call_and_tail.index(
            "e_gamma_fr_dir = Real(fr_trace_vals(1), pr)"
        )
        failure_path = call_and_tail[status_check:first_consumer]
        self.assertIn(
            "gpu_runtime_policy_report_stage_fallback('finite_range_trace'",
            failure_path,
        )
        self.assertIn("'no_valid_owner', 0_i8, .False.", failure_path)
        self.assertIn("[GPU_FINITE_RANGE_TRACE_FAILED]", failure_path)
        self.assertIn("Return", failure_path)
        for reason in (
            "invalid_arguments",
            "allocation_failed",
            "memset_failed",
            "producer_launch_failed",
            "finalizer_launch_failed",
            "d2h_failed",
        ):
            with self.subTest(reason=reason):
                self.assertIn(
                    f"checked_finite_range_trace_{reason}", failure_path
                )


if __name__ == "__main__":
    unittest.main()
