#!/usr/bin/env python3
"""Static contracts for the default-stream Gogny producer completion latch."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
KERNELS = ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu"


class GognySerialCompletionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.source = KERNELS.read_text(encoding="utf-8", errors="ignore")
        launch = cls.source.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// PACK BROUT KERNEL", 1
        )[0]
        cls.serial = launch.split(
            "gogny_serial_completion_latch serial_completion", 1
        )[1]

    def test_first_error_latch_cannot_be_overwritten(self) -> None:
        helper = self.source.split(
            "static void gogny_serial_latch_first_error(", 1
        )[1].split("static void gogny_serial_record_timing_event(", 1)[0]
        self.assertIn("latch->error != cudaSuccess", helper)
        self.assertIn("operation_error == cudaSuccess", helper)
        self.assertEqual(helper.count("latch->error = operation_error;"), 1)
        self.assertEqual(helper.count("latch->operation = operation;"), 1)
        self.assertEqual(helper.count("latch->pair_index = pair_index;"), 1)

    def test_internal_operation_faults_are_exact_and_post_operation(self) -> None:
        injector = self.source.split(
            "static cudaError_t gogny_serial_operation_result(", 1
        )[1].split("static void gogny_serial_latch_first_error(", 1)[0]
        self.assertIn("operation_error == cudaSuccess", injector)
        self.assertIn("gpu_transaction_fault_should_fail(fault_stage)", injector)
        self.assertIn("return cudaErrorUnknown;", injector)

        for stage in (
            "gogny.serial.memset",
            "gogny.serial.phase1_launch",
            "gogny.serial.phase2_launch",
        ):
            with self.subTest(stage=stage):
                self.assertIn(f'"{stage}"', self.serial)

        memset = self.serial.split('"gogny.serial.memset"', 1)[1].split(
            "if (serial_completion.error", 1
        )[0]
        self.assertIn("cudaMemset(d_work_zrho", memset)
        self.assertIn("gogny_serial_latch_first_error(", memset)

    def test_phase1_dispatch_is_latched_before_diagnostics(self) -> None:
        phase1 = self.serial.split("if (use_phase1_deterministic)", 1)[1].split(
            "if (use_hfb343_zrho_trace)", 1
        )[0]
        for kernel in (
            "k_phase1_zrho_deterministic_owner<<<",
            "k_phase1_zrho_compact<<<",
            "k_phase1_zrho<<<",
        ):
            with self.subTest(kernel=kernel):
                self.assertIn(kernel, phase1)
                self.assertLess(
                    phase1.index(kernel),
                    phase1.index('"gogny.serial.phase1_launch"'),
                )
        self.assertIn("cudaGetLastError()", phase1)
        self.assertIn("gogny_serial_latch_first_error(", phase1)
        self.assertIn("if (serial_completion.error != cudaSuccess) break;", phase1)

    def test_every_phase2_selection_marks_a_canonical_dispatch(self) -> None:
        phase2 = self.serial.split("int serial_phase2_dispatched = 0;", 1)[1].split(
            "if (use_hfb377_phase2_shadow &&", 1
        )[0]
        canonical_launches = (
            "k_phase2_gamma_deterministic<<<",
            "k_phase2_gamma_termcache_lanepack_u24<<<",
            "k_hfb1024_phase2_gamma_kind2_zero_direct<<<",
            "k_phase2_gamma_termcache_lanepack_termorder_owner<false><<<",
            "k_phase2_gamma_termcache_lanepack<<<",
            "k_phase2_gamma_termcache<<<",
            "k_phase2_gamma<<<",
        )
        for kernel in canonical_launches:
            with self.subTest(kernel=kernel):
                self.assertIn(kernel, phase2)
        # Nine mutually selected per-pair dispatch sites: deterministic
        # compact/full, compact24, two prior owner variants, lane-pack,
        # non-lane term cache, compact, and full. HFB1033 is intentionally
        # outside this loop because HFB1034 batches every pair in one launch.
        self.assertEqual(phase2.count("serial_phase2_dispatched = 1;"), 9)
        batched_exact = self.serial.split(
            "if (request_hfb1033_exact_field) {", 1
        )[1].split("} else {", 1)[0]
        self.assertIn(
            "k_hfb1033_phase2_gamma_exact_owner<<<", batched_exact
        )
        self.assertNotIn(
            "k_hfb1033_phase2_gamma_exact_owner<<<", phase2
        )
        self.assertEqual(phase2.count('"gogny.serial.phase2_launch"'), 2)
        self.assertEqual(phase2.count("cudaGetLastError()"), 4)

    def test_canonical_latch_precedes_inline_and_column_shadows(self) -> None:
        phase2 = self.serial.split("int serial_phase2_dispatched = 0;", 1)[1].split(
            "gogny_serial_record_timing_event(\n            &serial_phase_timing_ready,\n            gogny_phase2_end_events", 1
        )[0]
        canonical = phase2.index("k_phase2_gamma_termcache_lanepack<<<")
        inline_latch = phase2.index(
            '"gogny.serial.phase2_launch"', canonical
        )
        inline_shadow = phase2.index(
            "k_phase2_gamma_termcache_lanepack_termorder_owner<true><<<"
        )
        self.assertLess(canonical, inline_latch)
        self.assertLess(inline_latch, inline_shadow)

        last_generic = phase2.rindex("k_phase2_gamma<<<")
        common_latch = phase2.rindex('"gogny.serial.phase2_launch"')
        column_shadow = phase2.index(
            "if (use_hfb377_phase2_shadow &&"
        )
        self.assertLess(last_generic, common_latch)
        self.assertLess(common_latch, column_shadow)

    def test_diagnostic_launch_errors_are_separate(self) -> None:
        trace = self.serial.split("k_hfb343_zrho_point_compare<<<", 1)[1].split(
            "int serial_phase2_dispatched", 1
        )[0]
        self.assertIn("trace_launch_error = cudaGetLastError()", trace)
        self.assertNotIn("gogny_serial_latch_first_error", trace)

        shadow = self.serial.split(
            "k_phase2_gamma_termcache_lanepack_termorder_owner<true><<<", 1
        )[1].split("if (use_hfb1024_phase2_kind2_zero_direct_shadow)", 1)[0]
        self.assertIn("shadow_launch_err = cudaGetLastError()", shadow)
        self.assertNotIn("gogny_serial_latch_first_error", shadow)

        column = self.serial.split("int shadow_dispatched = 0;", 1)[1].split(
            '"phase2_end", pair_index', 1
        )[0]
        self.assertIn("shadow_launch_error = cudaGetLastError()", column)
        self.assertNotIn("gogny_serial_latch_first_error", column)

    def test_failure_drains_stream_and_blocks_publication(self) -> None:
        sync = self.serial.index("cudaError_t serial_sync_error = cudaStreamSynchronize(0);")
        publish = self.serial.rindex("*launch_status = 1;")
        self.assertNotIn("return;", self.serial[:sync])
        self.assertIn(
            "gogny_serial_latch_first_error(\n        &serial_completion, serial_sync_error",
            self.serial[sync:publish],
        )
        reject = self.serial.index(
            "if (serial_completion.error != cudaSuccess)", sync
        )
        self.assertLess(sync, reject)
        self.assertLess(reject, publish)
        self.assertIn("return;", self.serial[reject:publish])

    def test_timing_status_cannot_modify_canonical_latch(self) -> None:
        timing = self.source.split(
            "static void gogny_serial_record_timing_event(", 1
        )[1].split("static int ensure_gogny_force_cache(", 1)[0]
        self.assertIn("*timing_ready = 0;", timing)
        self.assertNotIn("gogny_serial_completion_latch", timing)
        self.assertNotIn("gogny_serial_latch_first_error", timing)

    def test_pair_event_arrays_are_never_indexed_when_timing_is_disabled(self) -> None:
        """C++ evaluates an indexed event argument before entering its helper."""
        guard = "if (serial_phase_timing_ready) {"
        guarded_ranges: list[tuple[int, int]] = []
        search_from = 0
        while True:
            guard_at = self.serial.find(guard, search_from)
            if guard_at < 0:
                break
            open_at = self.serial.find("{", guard_at)
            depth = 1
            cursor = open_at + 1
            while depth and cursor < len(self.serial):
                if self.serial[cursor] == "{":
                    depth += 1
                elif self.serial[cursor] == "}":
                    depth -= 1
                cursor += 1
            self.assertEqual(depth, 0, "unterminated serial timing guard")
            guarded_ranges.append((open_at, cursor))
            search_from = cursor

        indexed_event = re.compile(
            r"gogny_(?:memset|phase1|phase2)_(?:start|end)_events"
            r"\s*\[\s*pair_index\s*\]"
        )
        matches = list(indexed_event.finditer(self.serial))
        self.assertEqual(len(matches), 12)
        for match in matches:
            with self.subTest(event=match.group(0), offset=match.start()):
                self.assertTrue(
                    any(start < match.start() < end for start, end in guarded_ranges),
                    "profiling-off execution would dereference a null event array",
                )


if __name__ == "__main__":
    unittest.main()
