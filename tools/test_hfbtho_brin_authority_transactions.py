#!/usr/bin/env python3
"""Focused source contracts for transactional resident ``d_brin`` authority."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
STATE = (SRC / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="ignore"
)
SOLVER = (SRC / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="ignore"
)


def routine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*(?:subroutine|logical\s+function|integer(?:\([^)]*\))?\s+function)\s+"
        rf"{re.escape(name)}\b.*?^\s*end\s+(?:subroutine|function)\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"routine {name} not found")
    return match.group(0)


class BrinAuthorityTransactionTests(unittest.TestCase):
    def test_state_uses_generation_and_lineage_tokens(self) -> None:
        for declaration in (
            "brin_generation_counter",
            "brin_generation_inflight",
            "brin_generation_published",
            "brin_lineage_epoch",
            "brin_inflight_lineage_epoch",
            "brin_published_lineage_epoch",
            "brin_inflight_size",
            "brin_published_size",
            "brin_inflight_iteration",
            "brin_published_iteration",
            "brin_inflight_stage",
            "brin_published_stage",
        ):
            self.assertIn(declaration, STATE)
        self.assertNotRegex(STATE, r"(?im)^\s*logical[^\n]*::[^\n]*\bbrin_ready\b")

        begin = routine(STATE, "gpu_state_begin_brin_publication")
        self.assertLess(
            begin.index("Call gpu_state_clear_brin_publication()"),
            begin.index("brin_generation_counter = brin_generation_counter + 1_i8"),
        )
        self.assertIn("brin_generation_counter == Huge(brin_generation_counter)", begin)
        self.assertIn("brin_inflight_lineage_epoch = brin_lineage_epoch", begin)
        self.assertIn("brin_inflight_size = vector_size", begin)
        self.assertIn("brin_inflight_iteration = producing_iteration", begin)
        self.assertIn("producing_stage /= gpu_brin_stage_pre_mix_input", begin)
        self.assertIn("producing_stage /= gpu_brin_stage_post_mix_output", begin)
        self.assertIn("brin_inflight_stage = producing_stage", begin)

    def test_state_token_carries_the_exact_broyden_producer_stage(self) -> None:
        self.assertIn(
            "gpu_brin_stage_pre_mix_input = 0_ipr", STATE
        )
        self.assertIn(
            "gpu_brin_stage_post_mix_output = 1_ipr", STATE
        )
        clear = routine(STATE, "gpu_state_clear_brin_publication")
        self.assertIn("brin_inflight_stage = -1_ipr", clear)
        self.assertIn("brin_published_stage = -1_ipr", clear)

        commit = routine(STATE, "gpu_state_commit_brin_publication")
        self.assertIn("producing_stage /= brin_inflight_stage", commit)
        self.assertIn("brin_published_stage = producing_stage", commit)
        matcher = routine(STATE, "gpu_state_brin_generation_matches")
        self.assertIn("producing_stage == brin_published_stage", matcher)
        getter = routine(STATE, "gpu_state_brin_stage")
        self.assertIn("gpu_state_brin_stage = brin_published_stage", getter)

    def test_commit_validates_the_exact_transaction(self) -> None:
        body = routine(STATE, "gpu_state_commit_brin_publication")
        checks = (
            "generation /= brin_generation_inflight",
            "lineage_epoch /= brin_lineage_epoch",
            "lineage_epoch /= brin_inflight_lineage_epoch",
            "vector_size /= brin_inflight_size",
            "producing_iteration /= brin_inflight_iteration",
            "producing_stage /= brin_inflight_stage",
            ".Not. C_Associated(d_brin)",
        )
        publication = body.index("brin_generation_published = generation")
        for check in checks:
            self.assertIn(check, body)
            self.assertLess(body.index(check), publication)
        self.assertLess(publication, body.index("success = .True."))

        query = routine(STATE, "gpu_state_brin_is_ready")
        self.assertIn("brin_generation_published > 0_i8", query)
        self.assertIn("brin_generation_inflight == 0_i8", query)
        self.assertIn("brin_published_lineage_epoch == brin_lineage_epoch", query)
        self.assertIn("brin_published_size > 0_C_INT", query)
        self.assertIn("brin_published_iteration >= 0_ipr", query)
        self.assertIn("brin_published_stage == gpu_brin_stage_pre_mix_input", query)
        self.assertIn("brin_published_stage == gpu_brin_stage_post_mix_output", query)

    def test_invalidation_advances_lineage_and_legacy_ready_cannot_publish(self) -> None:
        dirty = routine(STATE, "gpu_state_mark_brin_dirty")
        self.assertLess(
            dirty.index("Call gpu_state_clear_brin_publication()"),
            dirty.index("Call gpu_state_advance_brin_lineage(lineage_ok)"),
        )
        abort = routine(STATE, "gpu_state_abort_brin_publication")
        self.assertIn("Call gpu_state_clear_brin_publication()", abort)
        self.assertIn("Call gpu_state_advance_brin_lineage(lineage_ok)", abort)
        restart = routine(STATE, "gpu_state_mark_restart_read_dirty")
        self.assertIn("Call gpu_state_mark_brin_dirty()", restart)
        free = routine(STATE, "gpu_state_free")
        self.assertGreaterEqual(free.count("Call gpu_state_mark_brin_dirty()"), 2)

        legacy = routine(STATE, "gpu_state_mark_brin_ready")
        self.assertIn("Call gpu_state_mark_brin_dirty()", legacy)
        self.assertNotIn("brin_generation_published =", legacy)

    def test_seed_and_d2d_helpers_publish_only_after_checked_completion(self) -> None:
        capacity = routine(SOLVER, "gpu_brin_ensure_storage_capacity")
        compatibility = routine(SOLVER, "gpu_brin_publication_is_compatible")
        host = routine(SOLVER, "gpu_brin_publish_host_transaction")
        zero = routine(SOLVER, "gpu_brin_publish_zero_transaction")
        d2d = routine(SOLVER, "gpu_brin_publish_d2d_transaction")

        self.assertIn("gpu_brin_storage_capacity", SOLVER)
        self.assertIn("gpu_allocate_matrices_checked", capacity)
        self.assertIn("broyden.allocation", capacity)
        self.assertIn("gpu_brin_storage_capacity >= Int(vector_size, i8)", capacity)
        self.assertIn("gpu_brin_storage_capacity < requested_size", compatibility)
        self.assertIn("gpu_state_brin_size() /= Int(requested_size, C_INT)", compatibility)

        for body, producer in (
            (host, "gpu_copy_matrix_h2d_checked"),
            (zero, "gpu_zero_matrix_checked"),
            (d2d, "gpu_copy_matrix_d2d_checked"),
        ):
            with self.subTest(producer=producer):
                self.assertIn("gpu_brin_ensure_storage_capacity", body)
                self.assertIn(producer, body)
                self.assertIn("gpu_default_stream_synchronize_checked", body)
                self.assertIn("gpu_state_begin_brin_publication", body)
                self.assertIn("gpu_state_commit_brin_publication", body)
                self.assertIn("gpu_state_abort_brin_publication", body)
                self.assertLess(
                    body.index(producer),
                    body.index("Call gpu_state_commit_brin_publication"),
                )

        for fault_stage in (
            "broyden.allocation",
            "broyden.h2d",
            "broyden.zero",
            "broyden.d2d",
            "broyden.async_sync",
        ):
            self.assertIn(fault_stage, capacity + host + zero + d2d)

        self.assertIn("Size(host_brin, Kind=i8)", host)
        self.assertIn("requested_size > Int(Huge(0_C_INT), i8)", zero)
        self.assertIn("requested_size > Int(Huge(0_C_INT), i8)", d2d)

    def test_every_solver_brin_publication_uses_a_transaction(self) -> None:
        self.assertNotIn("Call gpu_state_mark_brin_ready()", SOLVER)
        self.assertIsNone(
            re.search(
                r"(?im)^\s*call\s+gpu_(?:copy_matrix_h2d|copy_matrix_d2d|zero_matrix)\s*\([^\n]*Main_State%d_brin",
                SOLVER,
            )
        )
        for label in (
            "iter.brin",
            "hfb747.force_family.final_brin_sync",
            "hfbdiag.blocking_brin_seed",
            "hfb101.block_brin_selected_hfbdiag_sync",
            "gamdel.read_wel_device_broyden_seed",
            "gamdel.constrained_brin_seed",
            "gamdel.brin_cpu_mix",
        ):
            self.assertIn(label, SOLVER)

        start = routine(SOLVER, "start")
        self.assertIn("gpu_brin_publish_zero_transaction", start)
        self.assertRegex(start, r"gpu_brin_publish_zero_transaction\s*\([^\n]*\n?[^\n]*0_ipr")
        gamdel = routine(SOLVER, "gamdel")
        self.assertEqual(gamdel.count("gpu_brin_publish_d2d_transaction("), 2)
        for marker in (
            "gpu_brin_publish_host_transaction(brin, iiter, gpu_brin_stage_pre_mix_input",
            "gpu_brin_publish_zero_transaction(Size(brin, Kind=i8), 0_ipr,",
            "gpu_brin_stage_post_mix_output, brin_d2d_success",
            "'gamdel.brin_cpu_mix'",
        ):
            self.assertIn(marker, SOLVER)
        self.assertRegex(
            SOLVER,
            r"gpu_brin_stage_post_mix_output,\s*&\s*'gamdel\.brin_cpu_mix'",
        )

        hfbdiag = routine(SOLVER, "hfbdiag")
        self.assertIn(
            "brin_producing_stage = Merge(gpu_brin_stage_post_mix_output", hfbdiag
        )
        self.assertEqual(
            hfbdiag.count(
                "gpu_brin_publish_host_transaction(brin, iiter, brin_producing_stage"
            ),
            4,
        )

    def test_all_broyden_mutations_are_transactional_and_reset_contexts(self) -> None:
        body = routine(SOLVER, "gamdel")
        self.assertEqual(body.count("gpu_broyden_update_checked("), 6)
        self.assertEqual(body.count("gpu_brin_publication_is_compatible("), 4)
        self.assertEqual(body.count("Call gpu_state_begin_brin_publication("), 3)
        self.assertEqual(body.count("Call gpu_state_commit_brin_publication("), 3)
        self.assertEqual(body.count("Call gpu_state_abort_brin_publication("), 3)

        segments = body.split("Call gpu_state_begin_brin_publication(")[1:]
        self.assertEqual(len(segments), 3)
        for segment in segments:
            mutation = segment.index("gpu_broyden_update_checked(")
            commit = segment.index("Call gpu_state_commit_brin_publication(")
            abort = segment.index("Call gpu_state_abort_brin_publication(")
            report = segment.index("Call gpu_brin_record_transaction_failure(")
            reset = segment.index("gpu_broyden_device_gamma_context(0_C_Int)")
            self.assertLess(mutation, reset)
            self.assertLess(reset, commit)
            self.assertLess(commit, abort)
            self.assertLess(abort, report)

        validation_segments = body.split("If(.Not. gpu_brin_publication_is_compatible(")[1:]
        self.assertEqual(len(validation_segments), 4)
        for segment in (
            validation_segments[0],
            validation_segments[1],
            validation_segments[3],
        ):
            self.assertLess(
                segment.index("Call gpu_brin_record_transaction_failure("),
                segment.index("Call gpu_state_begin_brin_publication("),
            )
        bootstrap_validation = validation_segments[2]
        self.assertIn("initial_ws_bootstrap_publication_invalid", bootstrap_validation)
        self.assertIn("initial_ws_cpu_pack_bootstrap_committed", bootstrap_validation)

        wel_segment = segments[0]
        self.assertLess(
            wel_segment.index("gpu_broyden_point_trace_context(0_C_Int)"),
            wel_segment.index("Call gpu_state_commit_brin_publication("),
        )
        self.assertLess(
            wel_segment.index("gpu_broyden_summary_trace_context(0_C_Int"),
            wel_segment.index("Call gpu_state_commit_brin_publication("),
        )

    def test_failures_report_broyden_and_no_owner_is_fatal(self) -> None:
        body = routine(SOLVER, "gpu_brin_record_transaction_failure")
        self.assertIn("gpu_runtime_policy_report_stage_fallback('broyden'", body)
        self.assertIn("must_stop = must_stop .Or. (.Not. host_state_valid)", body)
        self.assertIn("ierror_flag = ierror_flag + 1", body)

        hfbdiag = routine(SOLVER, "hfbdiag")
        gpu_gate = hfbdiag.index("If(hfbdiag_gpu_is_enabled() .And.")
        gpu_gate_end = hfbdiag.index(
            "! Non-D1S built-in Gogny forces stay CPU-authoritative", gpu_gate
        )
        gate_body = hfbdiag[gpu_gate:gpu_gate_end]
        self.assertIn("gpu_brin_publish_host_transaction", gate_body)
        self.assertIn("use_device_hfb_build = gpu_state_brin_is_ready()", gate_body)

    def test_post_broyden_host_mirrors_are_checked_generation_transactions(self) -> None:
        full = routine(SOLVER, "gpu_brin_copy_to_host_transaction")
        segment = routine(SOLVER, "gpu_brin_copy_segment_to_host_transaction")

        for body, copy_endpoint in (
            (full, "gpu_get_matrix_d2h_checked"),
            (segment, "gpu_get_vector_segment_d2h_checked"),
        ):
            with self.subTest(copy_endpoint=copy_endpoint):
                copy = body.index(copy_endpoint)
                sync = body.index("gpu_default_stream_synchronize_checked()", copy)
                revalidate = body.index("gpu_state_brin_generation_matches", sync)
                audit = body.index("gpu_transfer_audit_end", revalidate)
                publish = body.index("host_brin(", audit)
                self.assertLess(copy, sync)
                self.assertLess(sync, revalidate)
                self.assertLess(revalidate, audit)
                self.assertLess(audit, publish)
                self.assertIn("gpu_brin_record_transaction_failure", body)
                self.assertNotRegex(
                    body,
                    r"(?im)^\s*call\s+gpu_(?:get_matrix|get_vector_segment)_d2h\s*\(",
                )

        gamdel = routine(SOLVER, "gamdel")
        constrained = gamdel.split(
            "If(constrained_device_broyden_active) Then", 1
        )[1].split("If(hfb526_broyden_seed_update_trace_in_range", 1)[0]
        self.assertIn("gpu_brin_copy_segment_to_host_transaction", constrained)
        self.assertIn("gpu_brin_copy_to_host_transaction", constrained)
        self.assertIn("If(.Not. brin_host_sync_success) Return", constrained)
        self.assertNotIn("gpu_get_vector_segment_d2h", constrained)
        self.assertNotIn("gpu_get_matrix_d2h", constrained)

        general = gamdel.split("If(debug_solver >= 2) Then", 1)[1].split(
            "7780   continue", 1
        )[0]
        self.assertIn("gpu_brin_copy_to_host_transaction", general)
        self.assertIn("gpu_brin_copy_segment_to_host_transaction", general)
        self.assertEqual(general.count("If(.Not. brin_host_sync_success) Return"), 2)
        self.assertNotIn("gpu_get_vector_segment_d2h", general)
        self.assertNotIn("gpu_get_matrix_d2h", general)

        for label in (
            "gamdel.read_wel_device_broyden_brin",
            "gamdel.block_brin_cpu_entry_sync",
        ):
            with self.subTest(label=label):
                label_at = gamdel.index(label)
                call_at = gamdel.rfind(
                    "Call gpu_brin_copy_to_host_transaction", 0, label_at
                )
                self.assertGreater(call_at, 0)
                failure_at = gamdel.index(
                    "If(.Not. brin_host_sync_success) Return", label_at
                )
                self.assertLess(label_at, failure_at)

        blocking = gamdel.split(
            "If(block_brin_cpu_entry_sync_active) Then", 1
        )[1].split("If(hfb354_trace_active) Then", 1)[0]
        self.assertIn("Call gpu_state_mark_brin_dirty()", blocking)
        self.assertLess(
            blocking.index("If(.Not. brin_host_sync_success) Return"),
            blocking.index("Call gpu_state_mark_brin_dirty()"),
        )
        self.assertNotIn("gpu_get_matrix_d2h", blocking)

    def test_promoted_cpu_recovery_accepts_only_the_intended_mix_stage(self) -> None:
        gamdel = routine(SOLVER, "gamdel")
        recovery = gamdel.split("broyden_source_iteration = gpu_state_brin_iteration()", 1)[1].split(
            "Call gpu_state_mark_brin_dirty()", 1
        )[0]
        self.assertIn("broyden_source_stage = gpu_state_brin_stage()", recovery)
        self.assertIn(
            "broyden_source_stage == gpu_brin_stage_pre_mix_input", recovery
        )
        self.assertIn("broyden_source_iteration == iiter", recovery)
        self.assertIn("iiter > 0", recovery)
        self.assertIn(
            "broyden_source_stage == gpu_brin_stage_post_mix_output", recovery
        )
        self.assertIn("broyden_source_iteration == iiter - 1", recovery)
        self.assertIn("'broyden_source_role_invalid'", recovery)
        self.assertIn(
            "gpu_brin_copy_to_host_transaction(brin, broyden_source_iteration", recovery
        )
        self.assertIn("broyden_source_stage", recovery)


if __name__ == "__main__":
    unittest.main()
