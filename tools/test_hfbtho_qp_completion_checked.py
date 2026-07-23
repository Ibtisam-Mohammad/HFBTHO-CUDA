#!/usr/bin/env python3
"""Focused contracts for the checked HFBdiag QP completion boundary."""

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


class HFBTHOQPCompletionCheckedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.hfbdiag = source("hfbtho_gpu_hfbdiag.cu")
        cls.bridge = source("hfbtho_gpu_bridge.f90")

    def test_checked_completion_is_in_the_fortran_and_generated_cpu_abi(self) -> None:
        bindings = {
            binding.name: binding
            for binding in abi_generator.parse_bindings(self.bridge)
        }
        completion = bindings["gpu_hfbdiag_qp_complete_checked"]
        self.assertEqual(completion.return_type, "int")
        self.assertEqual(completion.arguments, ())
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_hfbdiag_qp_complete_checked,",
            source("hfbtho_gpu_abi.inc"),
        )

    def test_completion_orders_all_worker_syncs_before_default_and_deferred_drain(self) -> None:
        completion = c_function(
            self.hfbdiag, "int gpu_hfbdiag_qp_complete_checked()"
        )
        for contract in (
            "hfbdiag_qp_completion_begin_consume(&lane_count)",
            "lane_count > streams_initialized_count",
            "for (int lane = 0; lane < lane_count; ++lane)",
            "streams[lane] == nullptr",
            "cudaStreamSynchronize(streams[lane])",
            "cudaStreamSynchronize(0)",
            "hfb990_check_deferred_info_status(true)",
            "hfbdiag_qp_completion_snapshot_and_reset(&snapshot)",
        ):
            self.assertIn(contract, completion)

        worker = completion.index("cudaStreamSynchronize(streams[lane])")
        default = completion.index("cudaStreamSynchronize(0)")
        drain = completion.index("hfb990_check_deferred_info_status(true)")
        snapshot = completion.index(
            "hfbdiag_qp_completion_snapshot_and_reset(&snapshot)"
        )
        self.assertLess(worker, default)
        self.assertLess(default, drain)
        self.assertLess(drain, snapshot)
        self.assertNotIn("CHECK_CUDA", completion)
        self.assertNotIn("cudaDeviceSynchronize", completion)
        self.assertNotIn("cudaGetLastError", completion)

    def test_first_failure_latches_are_mutex_serialized_until_atomic_consume(self) -> None:
        cuda_latch = c_function(
            self.hfbdiag,
            "static void hfbdiag_qp_completion_latch_cuda_error(",
        )
        internal_latch = c_function(
            self.hfbdiag,
            "static void hfbdiag_qp_completion_latch_internal_error(",
        )
        info_latch = c_function(
            self.hfbdiag,
            "static void hfbdiag_qp_completion_latch_solver_info(",
        )
        for latch in (cuda_latch, internal_latch, info_latch):
            lock = latch.index(
                "pthread_mutex_lock(&hfbdiag_qp_completion_mutex)"
            )
            guard = latch.index(
                "hfbdiag_qp_completion_first_failure == "
                "HFBDIAG_QP_COMPLETION_OK"
            )
            assignment = latch.rindex("hfbdiag_qp_completion_first_failure =")
            unlock = latch.index(
                "pthread_mutex_unlock(&hfbdiag_qp_completion_mutex)"
            )
            self.assertLess(lock, guard)
            self.assertLess(guard, assignment)
            self.assertLess(assignment, unlock)

        note = c_function(
            self.hfbdiag,
            "static void hfbdiag_qp_completion_note_worker_lanes(",
        )
        self.assertIn(
            "pthread_mutex_lock(&hfbdiag_qp_completion_mutex)", note
        )
        self.assertIn(
            "pthread_mutex_unlock(&hfbdiag_qp_completion_mutex)", note
        )

        consume = c_function(
            self.hfbdiag,
            "static void hfbdiag_qp_completion_snapshot_and_reset(",
        )
        lock = consume.index(
            "pthread_mutex_lock(&hfbdiag_qp_completion_mutex)"
        )
        snapshot = consume.index(
            "snapshot->first_failure = hfbdiag_qp_completion_first_failure"
        )
        reset = consume.index("hfbdiag_qp_completion_reset_status_locked()")
        unlock = consume.index(
            "pthread_mutex_unlock(&hfbdiag_qp_completion_mutex)"
        )
        self.assertLess(lock, snapshot)
        self.assertLess(snapshot, reset)
        self.assertLess(reset, unlock)
        self.assertIn(
            "static pthread_mutex_t hfbdiag_qp_completion_mutex = "
            "PTHREAD_MUTEX_INITIALIZER;",
            self.hfbdiag,
        )

        completion = c_function(
            self.hfbdiag, "int gpu_hfbdiag_qp_complete_checked()"
        )
        self.assertIn(
            "return (first_failure == HFBDIAG_QP_COMPLETION_OK) ? 1 : 0;",
            completion,
        )

    def test_per_block_metadata_producer_fail_closes_every_publication_step(self) -> None:
        metadata = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_block_device_metadata_cached(",
        )
        self.assertNotIn("CHECK_CUDA", metadata)
        for contract in (
            "fill_launch_error = cudaGetLastError()",
            "*info = -6;",
            '"hfbdiag.metadata_fill_launch"',
            "info_copy_error = hfbdiag_audited_memcpy(",
            "*info = -7;",
            '"hfbdiag.metadata_devinfo_d2h"',
            '"hfbdiag.metadata_cusolver_info"',
            "metadata_launch_error = cudaGetLastError()",
            "*info = -8;",
            '"hfbdiag.metadata_publish_launch"',
        ):
            with self.subTest(contract=contract):
                self.assertIn(contract, metadata)
        self.assertGreaterEqual(
            metadata.count("hfbdiag_qp_completion_latch_cuda_error("), 4
        )
        self.assertGreaterEqual(
            metadata.count("hfbdiag_qp_completion_latch_internal_error("), 4
        )
        self.assertIn(
            "hfbdiag_qp_completion_latch_solver_info(", metadata
        )

    def test_batch_metadata_producer_does_not_consume_cuda_errors_outside_latch(self) -> None:
        batch = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_blocks_device_metadata_cached(",
        )
        grouped = c_function(
            self.hfbdiag,
            "static bool hfb912_try_syevj_grouped_batch(",
        )

        # cudaGetLastError clears the per-thread launch status.  Every launch
        # in either authoritative batch producer must feed the transaction
        # latch before the root completion consumer can publish QP state.
        self.assertNotIn("CHECK_CUDA(cudaGetLastError())", batch)
        self.assertNotIn("CHECK_CUDA(cudaGetLastError())", grouped)
        for stage in (
            "hfbdiag.batch_fill_launch",
            "hfbdiag.batch_metadata_launch",
            "hfbdiag.queue_fill_launch",
            "hfbdiag.queue_metadata_launch",
            "hfbdiag.wave_fill_launch",
            "hfbdiag.wave_metadata_launch",
            "hfbdiag.grouped_fill_launch",
            "hfbdiag.grouped_metadata_launch",
            "hfbdiag.grouped_info_scatter_launch",
        ):
            with self.subTest(stage=stage):
                self.assertIn(f'"{stage}"', self.hfbdiag)

        self.assertGreaterEqual(
            batch.count("hfbdiag_qp_completion_latch_cuda_error("), 10
        )
        self.assertGreaterEqual(
            grouped.count("hfbdiag_qp_completion_latch_cuda_error("), 8
        )

    def test_batch_launch_fault_selectors_fail_through_the_completion_latch(self) -> None:
        batch = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_blocks_device_metadata_cached(",
        )
        grouped = c_function(
            self.hfbdiag,
            "static bool hfb912_try_syevj_grouped_batch(",
        )
        worker = c_function(
            self.hfbdiag,
            "static void* hfb936_hfbdiag_submit_lane_worker(",
        )
        self.assertIn(
            "extern int gpu_transaction_fault_should_fail(const char* stage);",
            self.hfbdiag,
        )
        for producer in (batch, grouped, worker):
            with self.subTest(producer=producer.split("(", 1)[0]):
                self.assertGreaterEqual(
                    producer.count("gpu_transaction_fault_should_fail("),
                    2,
                )
                self.assertIn('"hfbdiag.fill_launch"', producer)
                self.assertIn('"hfbdiag.metadata_launch"', producer)
                self.assertIn("cudaErrorLaunchFailure", producer)
                self.assertIn(
                    "hfbdiag_qp_completion_latch_cuda_error(", producer
                )

        for value in ("-7", "-8"):
            self.assertIn(f"set_host_infos(nb, h_info, {value});", batch)
            self.assertIn(f"set_host_infos(nb, h_info, {value});", grouped)

    def test_batch_setup_and_cusolver_submission_fail_closed(self) -> None:
        batch = c_function(
            self.hfbdiag,
            "void gpu_diagonalize_brin_blocks_device_metadata_cached(",
        )
        grouped = c_function(
            self.hfbdiag,
            "static bool hfb912_try_syevj_grouped_batch(",
        )
        worker = c_function(
            self.hfbdiag,
            "static void* hfb936_hfbdiag_submit_lane_worker(",
        )

        for stage in (
            "hfbdiag.batch_cusolver_submit",
            "hfbdiag.queue_cusolver_submit",
            "hfbdiag.wave_cusolver_submit",
        ):
            self.assertIn(f'"{stage}"', batch)
        for stage in (
            "hfbdiag.grouped_syevj_submit",
            "hfbdiag.grouped_syevd_submit",
        ):
            self.assertIn(f'"{stage}"', grouped)
        self.assertIn('"hfbdiag.queue_cusolver_submit"', worker)

        for stage in (
            "hfbdiag.grouped_allibro_h2d",
            "hfbdiag.grouped_block_index_h2d",
            "hfbdiag.grouped_qp_offsets_h2d",
            "hfbdiag.grouped_uv_offsets_h2d",
            "hfbdiag.grouped_info_memset",
        ):
            self.assertIn(f'"{stage}"', grouped)
        self.assertNotIn("CHECK_CUDA(cudaMemcpyAsync", grouped)
        self.assertNotIn("CHECK_CUDA(cudaMemset", grouped)

        self.assertIn(
            '"hfbdiag.default_cusolver_info"', batch
        )
        self.assertIn(
            '"hfbdiag.grouped_cusolver_info"', grouped
        )
        self.assertIn(
            '"hfbdiag.queue_cusolver_info"', batch
        )
        self.assertIn(
            '"hfbdiag.wave_cusolver_info"', batch
        )

        creation_start = batch.index("if (event_timing_enabled) {")
        creation_end = batch.index("if (nb <= 0) return;", creation_start)
        diagnostic_creation = batch[creation_start:creation_end]
        self.assertIn("cudaEventCreate(&stage_start)", diagnostic_creation)
        self.assertIn("cudaEventCreate(&stage_end)", diagnostic_creation)
        self.assertNotIn(
            "hfbdiag_qp_completion_latch_cuda_error(", diagnostic_creation
        )

    def test_deferred_info_drain_propagates_event_and_cusolver_failures(self) -> None:
        drain = c_function(
            self.hfbdiag,
            "static void hfb990_check_deferred_info_status(bool synchronize)",
        )
        for contract in (
            "cudaEventSynchronize(h_hfb990_deferred_info_status_event)",
            "cudaEventQuery(h_hfb990_deferred_info_status_event)",
            "hfbdiag_qp_completion_latch_internal_error(",
            "hfbdiag_qp_completion_latch_cuda_error(",
            "hfbdiag_qp_completion_latch_deferred_info(",
            "hfb990_deferred_info_status_pending = false;",
        ):
            self.assertIn(contract, drain)
        info = drain.index("hfbdiag_qp_completion_latch_deferred_info(")
        final_clear = drain.rindex(
            "hfb990_deferred_info_status_pending = false;"
        )
        self.assertLess(info, final_clear)

        enqueue = c_function(
            self.hfbdiag,
            "static bool hfb990_enqueue_deferred_info_status(int nb)",
        )
        self.assertIn("cudaGetLastError()", enqueue)
        self.assertIn("hfbdiag_audited_memcpy_async(", enqueue)
        self.assertIn('"hfbdiag.deferred_info_status", false', enqueue)
        self.assertIn("hfb990_deferred_info_transfer_audit_pending", enqueue)
        self.assertIn("cudaEventRecord(", enqueue)
        self.assertGreaterEqual(
            enqueue.count("hfbdiag_qp_completion_latch_cuda_error("), 3
        )
        self.assertNotIn("CHECK_CUDA", enqueue)

    def test_worker_lane_and_join_events_feed_the_same_completion_latch(self) -> None:
        init_streams = c_function(self.hfbdiag, "void init_streams(int count)")
        note = init_streams.index("hfbdiag_qp_completion_note_worker_lanes(count)")
        early_return = init_streams.index(
            "if (count <= streams_initialized_count) return;"
        )
        self.assertLess(note, early_return)
        self.assertIn(
            '"hfbdiag.worker_stream_create"', init_streams
        )

        for stage in (
            "hfbdiag.default_ready_event_create",
            "hfbdiag.default_ready_event_record",
            "hfbdiag.worker_wait_default_event",
            "hfbdiag.lane_done_event_create",
            "hfbdiag.grouped_lane_done_event_record",
            "hfbdiag.grouped_lane_done_event_wait",
            "hfbdiag.queue_lane_done_event_record",
            "hfbdiag.queue_lane_done_event_wait",
            "hfbdiag.queue_worker_stream_sync_fallback",
            "hfbdiag.wave_worker_stream_sync",
        ):
            with self.subTest(stage=stage):
                self.assertIn(f'"{stage}"', self.hfbdiag)

        join = self.hfbdiag.index(
            "int join_status = pthread_join(submit_threads[lane], nullptr);"
        )
        next_task = self.hfbdiag.index(
            "queue_enqueue_ops += submit_tasks[lane].enqueue_ops;", join
        )
        join_block = self.hfbdiag[join:next_task]
        self.assertIn("if (join_status != 0)", join_block)
        self.assertIn(
            '"hfbdiag.threaded_submit_thread_join"', join_block
        )
        self.assertIn(
            "hfbdiag_qp_completion_latch_internal_error(", join_block
        )


if __name__ == "__main__":
    unittest.main()
