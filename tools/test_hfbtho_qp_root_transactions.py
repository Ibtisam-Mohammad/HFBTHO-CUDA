#!/usr/bin/env python3
"""Focused source contracts for aggregate transactional QP publication."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)


def subroutine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


def function(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Logical\s+Function\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Function\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing function {name}")
    return match.group(0)


class QPRootTransactionTests(unittest.TestCase):
    def test_state_tracks_root_generation_lineage_phase_and_exact_coverage(self) -> None:
        for token in (
            "qp_generation_inflight",
            "qp_generation_published",
            "qp_lineage_epoch",
            "qp_inflight_required_species_mask",
            "qp_inflight_completed_species_mask",
            "qp_inflight_iteration",
            "qp_inflight_stage",
            "qp_inflight_expected_blocks",
            "qp_inflight_completed_blocks",
            "qp_inflight_uv_count",
            "qp_inflight_qp_count",
            "qp_inflight_active_count",
            "qp_inflight_layout",
            "qp_inflight_host_component_mask",
            "qp_inflight_device_component_mask",
            "qp_host_mirror_generation",
            "qp_device_mirror_generation",
            "gpu_qp_layout_block_full_active_metadata",
        ):
            self.assertIn(token, STATE)

    def test_begin_revokes_old_publication_before_validating_new_cycle(self) -> None:
        body = subroutine(STATE, "gpu_state_begin_qp_publication")
        clear = body.index("Call gpu_state_clear_qp_publication()")
        lineage = body.index("Call gpu_state_advance_qp_lineage")
        validate = body.index("If(required_species_mask <= 0_C_INT")
        issue = body.index("qp_generation_inflight = qp_generation_counter")
        self.assertLess(clear, lineage)
        self.assertLess(lineage, validate)
        self.assertLess(validate, issue)
        self.assertIn("qp_ready = (/ .False., .False. /)", body)

    def test_species_completion_requires_exact_layout_and_core_owner(self) -> None:
        body = subroutine(STATE, "gpu_state_complete_qp_species").lower()
        for contract in (
            "completed_blocks /= expected_blocks",
            "completed_uv_count /= expected_uv_count",
            "completed_qp_count /= expected_qp_count",
            "active_count > expected_qp_count",
            "storage_layout /= gpu_qp_layout_block_full_active_metadata",
            "owner_component_mask",
            "gpu_qp_component_core",
            "qp_inflight_completed_species_mask = ior(",
        ):
            self.assertIn(contract, body)

    def test_root_commit_requires_every_requested_species(self) -> None:
        body = subroutine(STATE, "gpu_state_commit_qp_publication")
        self.assertIn(
            "qp_inflight_completed_species_mask /= "
            "qp_inflight_required_species_mask",
            body,
        )
        self.assertIn("qp_generation_published = generation", body)
        self.assertIn("qp_host_mirror_generation(it) = generation", body)
        self.assertIn("qp_device_mirror_generation(it) = generation", body)

    def test_iteration_and_final_cycles_begin_complete_then_commit(self) -> None:
        for name, stage in (
            ("iter", "gpu_qp_stage_iteration"),
            ("resu", "gpu_qp_stage_final"),
        ):
            body = subroutine(SOLVER, name)
            begin = body.index("Call gpu_state_begin_qp_publication")
            diag = body.index("Call hfbdiag(")
            commit = body.index("Call gpu_state_commit_qp_publication")
            self.assertLess(begin, diag)
            self.assertLess(diag, commit)
            self.assertIn(stage, body)
            self.assertIn("Call abort_qp_root_transaction", body)
            self.assertNotIn("Call gpu_state_abort_qp_publication", body)

    def test_exact_abort_proof_controls_the_single_terminal_audit(self) -> None:
        state_abort = subroutine(STATE, "gpu_state_abort_qp_publication")
        self.assertIn("Logical, Intent(Out), Optional :: success", state_abort)
        initialize = state_abort.index("If(Present(success)) success = .False.")
        caller_positive = state_abort.index(
            "If(generation <= 0_i8 .Or. lineage_epoch <= 0_i8) Return"
        )
        active_positive = state_abort.index(
            "If(qp_generation_inflight <= 0_i8 .Or. "
            "qp_inflight_lineage_epoch <= 0_i8) Return"
        )
        exact_match = state_abort.index(
            "If(generation /= qp_generation_inflight .Or."
        )
        clear = state_abort.index("Call gpu_state_clear_qp_publication()")
        publish = state_abort.index("If(Present(success)) success = .True.")
        self.assertLess(initialize, caller_positive)
        self.assertLess(caller_positive, active_positive)
        self.assertLess(active_positive, exact_match)
        self.assertLess(exact_match, clear)
        self.assertLess(clear, publish)

        helper = subroutine(SOLVER, "abort_qp_root_transaction")
        abort = helper.index(
            "Call gpu_state_abort_qp_publication(generation, lineage, root_aborted)"
        )
        guard = helper.index("If(.Not. root_aborted) Return")
        audit = helper.index(
            "Call gpu_runtime_audit_stage_event('hfbdiag_qp_root'"
        )
        self.assertLess(abort, guard)
        self.assertLess(guard, audit)
        for token in (
            "generation",
            "Trim(qp_root_audit_owner())",
            "'aborted'",
            "phase_name=Trim(root_phase)",
        ):
            self.assertIn(token, helper[audit:])

    def test_root_audit_owner_tracks_the_effective_runtime_frontier(self) -> None:
        match = re.search(
            r"(?ims)^\s*Function\s+qp_root_audit_owner\b.*?"
            r"^\s*End\s+Function\s+qp_root_audit_owner\b",
            SOLVER,
        )
        self.assertIsNotNone(match)
        owner = match.group(0)
        self.assertIn("gpu_workload_plan_gpu_is_selected()", owner)
        self.assertIn("owner = 'aggregate_transaction'", owner)
        self.assertIn("owner = 'host_aggregate_transaction'", owner)

        self.assertEqual(
            SOLVER.count("Trim(qp_root_audit_owner())"),
            5,
            "every selected, committed, and aborted root event needs the "
            "runtime-accurate owner",
        )
        self.assertNotRegex(
            SOLVER,
            r"(?is)gpu_runtime_audit_stage_event\s*\(\s*'hfbdiag_qp_root'"
            r".{0,180}'aggregate_transaction'",
        )

    def test_postcommit_final_qp_consumer_failure_preserves_the_root_owner(self) -> None:
        reporter = subroutine(SOLVER, "report_final_qp_consumer_error")
        self.assertIn("'hfbdiag_qp_consumer'", reporter)
        self.assertIn("'device_final_qp'", reporter)
        self.assertIn("'error'", reporter)
        self.assertNotIn("abort_qp_root_transaction", reporter)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback", reporter)

        resu = subroutine(SOLVER, "resu")
        committed = resu.index("'final_qp_root_committed'")
        consumer_region = resu[committed:]
        reasons = (
            "final_host_core_acquire_failed",
            "final_missing_host_core_has_no_device_owner",
            "qp_final_snapshot_reason",
            "final_host_snapshot_not_selected",
            "final_host_core_owner_missing",
            "qp_final_candidates_reason",
        )
        for reason in reasons:
            at = consumer_region.index(reason)
            call = consumer_region.rfind(
                "Call report_final_qp_consumer_error", 0, at
            )
            self.assertGreaterEqual(call, 0, reason)
        self.assertNotIn(
            "Call report_qp_transaction_error", consumer_region[
                : consumer_region.index("#endif")
            ]
        )

    def test_hfbdiag_internal_errors_use_the_transaction_reporter(self) -> None:
        body = subroutine(SOLVER, "hfbdiag")
        self.assertNotRegex(
            body,
            r"(?i)write\s*\(\s*ierror_info",
            "internal formatted writes can overflow the fixed Character(60) record",
        )
        self.assertGreaterEqual(
            body.count("Call report_qp_transaction_error("),
            40,
            "all internal QP rejection paths should route through the bounded reporter",
        )

    def test_checked_async_boundaries_precede_species_publication(self) -> None:
        body = subroutine(SOLVER, "hfbdiag")
        completion = body.index("gpu_hfbdiag_qp_complete_checked()")
        thermal = body.index("gpu_compute_thermal_ft_from_metadata_checked(")
        final_sync = body.rindex("gpu_default_stream_synchronize_checked()")
        species = body.index("Call gpu_state_complete_qp_species")
        self.assertLess(completion, thermal)
        self.assertLess(thermal, final_sync)
        self.assertLess(final_sync, species)
        self.assertNotIn("Call gpu_compute_thermal_ft_from_metadata(", body)

    def test_final_pass_counts_only_successful_eigensolver_blocks(self) -> None:
        body = subroutine(SOLVER, "hfbdiag")
        self.assertIn("qp_block_info = Huge(0_C_INT)", body)
        self.assertIn("qp_block_info(1:nb) = hfbdiag_batch_info(1:nb)", body)
        self.assertGreaterEqual(
            body.count("qp_block_info(ib) = Int(ier, C_INT)"), 4
        )
        self.assertIn("If(Any(qp_block_info /= 0_C_INT)) Then", body)
        self.assertIn(
            "qp_completed_blocks = Int(Count(qp_block_info == 0_C_INT), C_INT)",
            body,
        )
        self.assertNotIn(
            "qp_completed_blocks = qp_completed_blocks + 1_C_INT", body
        )
        completion = body[body.index("Call gpu_state_complete_qp_species") :]
        for token in (
            "qp_completed_blocks",
            "Int(i_uv, C_INT)",
            "Int(i_eqp, C_INT)",
            "Int(kl, C_INT)",
            "gpu_qp_layout_block_full_active_metadata",
        ):
            self.assertIn(token, completion)

    def test_root_component_evidence_does_not_use_legacy_ready_queries(self) -> None:
        body = subroutine(SOLVER, "hfbdiag")
        mask_begin = body.index(
            "qp_host_component_mask = gpu_qp_component_structure"
        )
        species = body.index("Call gpu_state_complete_qp_species")
        mask_region = body[mask_begin:species]
        self.assertIn(
            "qp_device_component_mask = qp_produced_device_component_mask",
            mask_region,
        )
        self.assertNotIn("gpu_state_qp_is_ready", mask_region)
        self.assertNotIn("gpu_state_qp_scalar_metadata_is_ready", mask_region)
        self.assertIn("gpu_default_stream_synchronize_checked()", mask_region)

    def test_manual_scalar_metadata_copies_are_checked_before_evidence(self) -> None:
        body = subroutine(SOLVER, "hfbdiag")
        self.assertNotIn(
            "Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_pn",
            body,
        )
        self.assertNotIn(
            "Call gpu_copy_matrix_h2d(Int(kl, C_Int), 1_C_INT, qp_mirror_eval",
            body,
        )
        self.assertGreaterEqual(
            body.count("qp_copy_status = gpu_copy_matrix_h2d_checked("), 4
        )
        self.assertGreaterEqual(
            body.count(
                "gpu_qp_component_eigenvalues + gpu_qp_component_scalar_pn"
            ),
            4,
        )

    def test_restart_reallocation_and_checked_recovery_update_lineage(self) -> None:
        restart = subroutine(STATE, "gpu_state_mark_restart_read_dirty")
        realloc = subroutine(SOLVER, "realloc")
        recover = subroutine(SOLVER, "recover_constrained_qp_host_mirror")
        lagrange = subroutine(SOLVER, "getLagrange")
        self.assertIn("Call gpu_state_mark_qp_dirty()", restart)
        self.assertIn("Call gpu_state_mark_qp_dirty()", realloc)
        self.assertNotIn("gpu_state_mark_qp_host_mirror_components", recover)
        self.assertIn("gpu_state_commit_qp_host_mirror_components", recover)
        self.assertIn("gpu_qp_component_amplitudes", recover)
        self.assertNotIn("gpu_state_mark_qp_host_mirror_components", lagrange)
        self.assertIn("gpu_state_commit_qp_host_mirror_components", lagrange)
        self.assertIn("gpu_qp_component_eigenvalues", lagrange)

    def test_qp_storage_replacement_revokes_published_generation(self) -> None:
        free = subroutine(STATE, "gpu_state_free_qp_buffers")
        ensure = subroutine(STATE, "gpu_state_ensure_qp_capacity")
        authorize = function(STATE, "gpu_state_qp_mutation_tokens_match")
        first_free = ensure.index("Call gpu_state_free_qp_buffers()")
        first_alloc = ensure.index("gpu_allocate_matrices_checked(")
        self.assertNotIn("preserve_qp_publication", free)
        self.assertLess(first_free, first_alloc)
        for contract in (
            "transaction_generation /= qp_generation_inflight",
            "transaction_lineage /= qp_lineage_epoch",
            "transaction_lineage /= qp_inflight_lineage_epoch",
        ):
            self.assertIn(contract, authorize)
        self.assertIn(
            "If(preserve_inflight_transaction .And. "
            "qp_inflight_completed_species_mask /= 0_C_INT) Return",
            ensure,
        )
        self.assertIn("gpu_state_qp_authority_is_visible()", ensure)
        self.assertNotIn(
            "qp_generation_inflight > 0_i8 .And. "
            ".Not. preserve_inflight_transaction",
            ensure,
        )

    def test_rejected_qp_tokens_do_not_revoke_newer_authority(self) -> None:
        authorize = function(STATE, "gpu_state_qp_mutation_tokens_match")
        self.assertIn(
            "If(Present(transaction_generation) .Neqv. "
            "Present(transaction_lineage)) Return",
            authorize,
        )
        self.assertIn("If(token_pair_present) Return", authorize)
        self.assertNotIn("gpu_state_mark_qp_dirty", authorize)
        self.assertNotIn("gpu_state_free_qp", authorize)

    def test_full_free_revokes_qp_before_first_qp_allocation_release(self) -> None:
        body = subroutine(STATE, "gpu_state_free")
        initialized_path = body[body.index("keep_density_publication = .False.") :]
        dirty = initialized_path.index("Call gpu_state_mark_qp_dirty()")
        aux_free = initialized_path.index(
            "Call gpu_state_free_qp_active_tuple_buffers()"
        )
        root_free = initialized_path.index("Call gpu_free(d_RVqpN_persist)")
        self.assertLess(dirty, aux_free)
        self.assertLess(dirty, root_free)
        self.assertEqual(
            initialized_path.count("Call gpu_state_mark_qp_dirty()"), 1
        )

    def test_exact_resize_token_is_threaded_through_hfbdiag_sync_helpers(self) -> None:
        ensure = subroutine(STATE, "gpu_state_ensure_qp_capacity")
        host_sync = subroutine(STATE, "gpu_state_sync_qp_host_to_device")
        metadata_sync = subroutine(
            STATE, "gpu_state_sync_qp_metadata_host_to_device"
        )
        hfbdiag = subroutine(SOLVER, "hfbdiag")
        for body in (ensure, host_sync, metadata_sync):
            self.assertIn("transaction_generation", body)
            self.assertIn("transaction_lineage", body)
        self.assertIn(
            "transaction_generation=qp_cycle_generation", hfbdiag
        )
        self.assertIn("transaction_lineage=qp_cycle_lineage", hfbdiag)

    def test_capacity_hit_and_sync_entry_reject_stale_root_tokens(self) -> None:
        ensure = subroutine(STATE, "gpu_state_ensure_qp_capacity")
        host_sync = subroutine(STATE, "gpu_state_sync_qp_host_to_device")
        metadata_sync = subroutine(
            STATE, "gpu_state_sync_qp_metadata_host_to_device"
        )

        # A capacity hit is still a mutation authorization boundary.  Token
        # validation must precede its fast return, not merely the resize path.
        validate = ensure.index("gpu_state_qp_mutation_tokens_match(")
        fast_path = ensure.index("If (current_nuv == nuv")
        self.assertLess(validate, fast_path)

        # Metadata sync has a skip_ensure mode, so both public writers must
        # independently reject a stale or missing token before invalidating or
        # overwriting any component of an active root QP transaction.
        for body in (host_sync, metadata_sync):
            validate = body.index("gpu_state_qp_mutation_tokens_match(")
            invalidate = body.index("qp_ready(it) = .False.")
            self.assertLess(validate, invalidate)
            self.assertIn("If(.Not. mutation_authorized) Return", body)

    def test_active_metadata_layout_and_thermal_extent_are_explicit(self) -> None:
        complete = subroutine(STATE, "gpu_state_complete_qp_species")
        hfbdiag = subroutine(SOLVER, "hfbdiag")
        self.assertIn("storage_layout", complete)
        self.assertIn("qp_inflight_layout(it) = storage_layout", complete)
        self.assertIn(
            "Logical Function gpu_state_qp_device_mirror_matches", STATE
        )
        self.assertIn("required_layout, required_active_count", STATE)
        self.assertIn("Call gpu_state_mark_qp_temperature_dirty(it)", hfbdiag)
        self.assertIn(
            "gpu_qp_layout_block_full_active_metadata", hfbdiag
        )


if __name__ == "__main__":
    unittest.main()
