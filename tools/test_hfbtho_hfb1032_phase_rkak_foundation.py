#!/usr/bin/env python3
"""Focused source contracts for the HFB1032 phase/RKAK foundation."""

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
UTILITIES = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text(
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


def logical_function(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Logical\s+Function\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Function\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing logical function {name}")
    return match.group(0)


class HFB1032PhaseRKAKFoundationTests(unittest.TestCase):
    def test_public_surface_is_state_only_and_not_integrated_early(self) -> None:
        for name in (
            "gpu_state_begin_solver_phase",
            "gpu_state_acquire_solver_phase",
            "gpu_state_prepare_and_acquire_host_rkak",
        ):
            with self.subTest(name=name):
                self.assertIn(f"Public :: {name}", STATE)
                self.assertNotIn(name, SOLVER)
                self.assertNotIn(name, UTILITIES)

    def test_phase_id_and_epoch_are_private_monotonic_tokens(self) -> None:
        for constant in (
            "gpu_solver_phase_kind_none = 0_ipr",
            "gpu_solver_phase_kind_bootstrap = 1_ipr",
            "gpu_solver_phase_kind_kickoff = 2_ipr",
            "gpu_solver_phase_kind_ln_regular = 3_ipr",
        ):
            with self.subTest(constant=constant):
                self.assertIn(constant, STATE)
        for declaration in (
            "Integer(i8), Save, Private :: solver_phase_id_counter = 0_i8",
            "Integer(i8), Save, Private :: solver_phase_epoch_counter = 0_i8",
            "Integer(i8), Save, Private :: solver_phase_id_published = 0_i8",
            "Integer(i8), Save, Private :: solver_phase_epoch_published = 0_i8",
            "Logical, Save, Private :: solver_phase_id_overflow = .False.",
            "Logical, Save, Private :: solver_phase_epoch_overflow = .False.",
        ):
            with self.subTest(declaration=declaration):
                self.assertIn(declaration, STATE)

        invalidate = subroutine(STATE, "gpu_state_invalidate_solver_phase")
        self.assertIn(
            "solver_phase_epoch_counter == Huge(solver_phase_epoch_counter)",
            invalidate,
        )
        self.assertIn(
            "solver_phase_epoch_counter = solver_phase_epoch_counter + 1_i8",
            invalidate,
        )

        begin = subroutine(STATE, "gpu_state_begin_solver_phase")
        self.assertIn(
            "solver_phase_id_counter == Huge(solver_phase_id_counter)", begin
        )
        self.assertIn("next_phase_id = solver_phase_id_counter + 1_i8", begin)
        self.assertNotIn("solver_phase_id_counter = 0_i8", begin)
        self.assertNotIn("solver_phase_epoch_counter = 0_i8", begin)

    def test_phase_begin_drains_then_revokes_then_publishes_last(self) -> None:
        begin = subroutine(STATE, "gpu_state_begin_solver_phase")
        invalid_reject = begin.index("If(.Not. phase_kind_valid)")
        policy_read = begin.index(
            "gpu_policy_allowed = gpu_runtime_policy_allows_gpu()"
        )
        policy_reject = begin.index("If(.Not. gpu_policy_allowed)")
        transition = begin.index("solver_phase_transition_inflight = .True.")
        fault = begin.index("solver_phase.async_sync")
        sync = begin.index("gpu_device_synchronize_checked")
        revoke = begin.index("Call gpu_state_revoke_solver_phase_transients()")
        invalidate = begin.index("Call gpu_state_invalidate_solver_phase")
        epoch_publish = begin.index("solver_phase_epoch_published = next_phase_epoch")
        kind_publish = begin.index(
            "solver_phase_kind_published = requested_phase_kind"
        )
        id_publish = begin.index("solver_phase_id_published = next_phase_id")
        output_publish = begin.index("phase_id = next_phase_id", id_publish)
        self.assertLess(invalid_reject, policy_read)
        self.assertLess(policy_read, policy_reject)
        self.assertLess(policy_reject, transition)
        self.assertLess(transition, fault)
        self.assertLess(fault, sync)
        self.assertLess(sync, revoke)
        self.assertLess(revoke, invalidate)
        self.assertLess(invalidate, epoch_publish)
        self.assertLess(epoch_publish, kind_publish)
        self.assertLess(kind_publish, id_publish)
        self.assertLess(id_publish, output_publish)
        self.assertIn("phase_id = 0_i8", begin)
        self.assertIn("phase_epoch = 0_i8", begin)
        self.assertIn("success = .False.", begin)
        for allowed_kind in (
            "requested_phase_kind == gpu_solver_phase_kind_bootstrap",
            "requested_phase_kind == gpu_solver_phase_kind_kickoff",
            "requested_phase_kind == gpu_solver_phase_kind_ln_regular",
        ):
            self.assertIn(allowed_kind, begin)
        self.assertIn("solver_phase_kind_invalid", begin)
        self.assertIn("solver_phase_gpu_policy_disabled", begin)

    def test_invalid_kind_and_disabled_policy_reject_before_mutation(self) -> None:
        begin = subroutine(STATE, "gpu_state_begin_solver_phase")
        first_mutation = begin.index("solver_phase_transition_inflight = .True.")
        for guard in (
            "If(.Not. phase_kind_valid)",
            "If(.Not. gpu_policy_allowed)",
        ):
            with self.subTest(guard=guard):
                guard_start = begin.index(guard)
                guard_return = begin.index("Return", guard_start)
                self.assertLess(guard_start, guard_return)
                self.assertLess(guard_return, first_mutation)

        matches = logical_function(STATE, "gpu_state_solver_phase_matches")
        self.assertIn("gpu_runtime_policy_allows_gpu()", matches)

    def test_phase_boundary_revokes_transients_but_preserves_geometry(self) -> None:
        revoke = subroutine(STATE, "gpu_state_revoke_solver_phase_transients")
        for call in (
            "Call gpu_state_mark_gogny_fields_dirty()",
            "Call gpu_state_mark_qp_dirty()",
            "Call gpu_state_clear_qp_structure_cache()",
            "Call gpu_state_mark_rkak_dirty()",
            "Call gpu_state_mark_brin_dirty()",
            "Call gpu_state_mark_brout_dirty()",
            "Call gpu_state_mark_density_dirty()",
        ):
            with self.subTest(call=call):
                self.assertIn(call, revoke)
        for forbidden in (
            "Call gpu_state_mark_pack_geometry_dirty",
            "Call gpu_state_release_pack_geometry",
            "Call gpu_state_invalidate_pack_basis_publication",
            "Call gpu_state_release_pack_basis_metadata",
        ):
            with self.subTest(forbidden=forbidden):
                self.assertNotIn(forbidden, revoke)
        density_dirty = subroutine(STATE, "gpu_state_mark_density_dirty")
        self.assertIn("Call gpu_state_mark_local_field_dirty()", density_dirty)

    def test_phase_acquire_snapshots_and_rechecks_exact_token(self) -> None:
        acquire = subroutine(STATE, "gpu_state_acquire_solver_phase")
        for token in (
            "phase_kind_snapshot = solver_phase_kind_published",
            "phase_id_snapshot = solver_phase_id_published",
            "phase_epoch_snapshot = solver_phase_epoch_published",
            "gpu_state_solver_phase_matches(expected_phase_kind, expected_phase_id",
            "phase_kind_snapshot /= expected_phase_kind",
            "phase_kind_snapshot /= solver_phase_kind_published",
            "phase_id_snapshot /= solver_phase_id_published",
            "phase_epoch_snapshot /= solver_phase_epoch_published",
            "solver_phase_transition_inflight",
            "solver_phase_epoch_counter /= phase_epoch_snapshot",
        ):
            with self.subTest(token=token):
                self.assertIn(token, acquire)
        self.assertLess(acquire.index("success = .False."), acquire.index("success = .True."))

    def test_kickoff_token_cannot_satisfy_ln_regular_acquire_at_same_iteration(self) -> None:
        matches = logical_function(STATE, "gpu_state_solver_phase_matches")
        acquire = subroutine(STATE, "gpu_state_acquire_solver_phase")
        prepare = subroutine(STATE, "gpu_state_prepare_and_acquire_host_rkak")
        self.assertIn(
            "solver_phase_kind_published == expected_phase_kind", matches
        )
        self.assertIn(
            "expected_phase_kind /= gpu_solver_phase_kind_none", matches
        )
        self.assertIn("expected_phase_kind", acquire)
        self.assertNotIn("producing_iteration", acquire)
        self.assertIn(
            "Integer(ipr), Intent(In) :: producing_iteration, producing_stage, "
            "expected_phase_kind",
            prepare,
        )
        self.assertGreaterEqual(
            prepare.count(
                "gpu_state_acquire_solver_phase(expected_phase_kind, expected_phase_id"
            ),
            3,
        )

    def test_restart_basis_and_free_revoke_phase_tokens(self) -> None:
        restart = subroutine(STATE, "gpu_state_mark_restart_read_dirty")
        basis = subroutine(STATE, "gpu_state_invalidate_basis_publications")
        free = subroutine(STATE, "gpu_state_free")
        for body in (restart, basis, free):
            self.assertIn("Call gpu_state_invalidate_solver_phase()", body)
        self.assertNotIn("solver_phase_id_counter = 0_i8", restart)
        self.assertNotIn("solver_phase_epoch_counter = 0_i8", restart)

    def test_restart_whole_device_drain_guards_geometry_release(self) -> None:
        restart = subroutine(STATE, "gpu_state_mark_restart_read_dirty")
        self.assertIn("sync_status = 1_C_INT", restart)
        self.assertIn("gpu_device_synchronize_checked", restart)
        self.assertNotIn("gpu_default_stream_synchronize_checked", restart)
        self.assertNotIn("Error Stop", restart)
        sync = restart.index("gpu_device_synchronize_checked")
        release_guard = restart.index("If(sync_status == 1_C_INT)")
        release = restart.index("Call gpu_state_mark_pack_geometry_dirty()")
        retain = restart.index(
            "Call gpu_state_invalidate_pack_geometry_publication()"
        )
        self.assertLess(sync, release_guard)
        self.assertLess(release_guard, release)
        self.assertLess(release, retain)

        invalidate = subroutine(
            STATE, "gpu_state_invalidate_pack_geometry_publication"
        )
        self.assertIn("Call gpu_state_invalidate_pack_basis_publication()", invalidate)
        self.assertIn("pack_geometry_generation_inflight = 0_i8", invalidate)
        self.assertIn("pack_geometry_generation_published = 0_i8", invalidate)
        self.assertNotIn("gpu_free", invalidate)

    def test_basis_revocation_predicate_includes_solver_phase(self) -> None:
        revoked = logical_function(STATE, "gpu_state_basis_publications_revoked")
        for token in (
            "solver_phase_id_published == 0_i8",
            "solver_phase_epoch_published == 0_i8",
            "solver_phase_kind_published == gpu_solver_phase_kind_none",
            "(.Not. solver_phase_transition_inflight)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, revoked)

    def test_exact_host_certificate_binds_phase_pointers_and_both_species(self) -> None:
        bind = subroutine(STATE, "gpu_state_bind_exact_host_rkak")
        matches = logical_function(STATE, "gpu_state_exact_host_rkak_matches")
        for token in (
            "gpu_state_solver_phase_matches(phase_kind, phase_id, phase_epoch)",
            "C_Associated(h_rk_ptr)",
            "C_Associated(h_ak_ptr)",
            "rkak_host_published_required_mask /= gpu_rkak_species_both",
            "rkak_host_published_completed_mask /= gpu_rkak_species_both",
            "rkak_host_published_rows /= rows",
            "rkak_host_published_cols /= cols",
            "rkak_host_published_iteration /= producing_iteration",
            "rkak_host_published_stage /= producing_stage",
            "exact_host_rkak_generation = rkak_host_generation_published",
            "exact_host_rkak_lineage = rkak_host_published_lineage_epoch",
        ):
            with self.subTest(token=token):
                self.assertIn(token, bind)
        for token in (
            "exact_host_rkak_phase_id == expected_phase_id",
            "exact_host_rkak_phase_epoch == expected_phase_epoch",
            "exact_host_rkak_phase_kind == expected_phase_kind",
            "exact_host_rkak_required_mask == gpu_rkak_species_both",
            "exact_host_rkak_completed_mask == gpu_rkak_species_both",
            "C_Associated(h_rk_ptr, exact_host_rkak_rk_ptr)",
            "C_Associated(h_ak_ptr, exact_host_rkak_ak_ptr)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, matches)
        clear_host = subroutine(STATE, "gpu_state_clear_rkak_host_authority")
        self.assertIn("Call gpu_state_clear_exact_host_rkak()", clear_host)

    def test_capacity_replacement_is_checked_and_pair_transactional(self) -> None:
        capacity = subroutine(STATE, "gpu_state_ensure_exact_rkak_capacity")
        self.assertIn("rkak.prepare.allocation", capacity)
        self.assertIn("rkak.prepare_capacity.async_sync", capacity)
        self.assertEqual(capacity.count("gpu_allocate_matrices_checked"), 2)
        first_alloc = capacity.index("gpu_allocate_matrices_checked")
        second_alloc = capacity.rindex("gpu_allocate_matrices_checked")
        sync = capacity.index("gpu_device_synchronize_checked")
        invalidate = capacity.index("Call gpu_state_invalidate_rkak_storage()")
        first_free = capacity.index("Call gpu_free(d_rk)")
        register = capacity.index("Call gpu_state_register_rkak_storage")
        self.assertLess(first_alloc, second_alloc)
        self.assertLess(second_alloc, sync)
        self.assertLess(sync, invalidate)
        self.assertLess(invalidate, first_free)
        self.assertLess(first_free, register)
        failure = capacity.index("900 Continue")
        self.assertIn("Call gpu_free(replacement_rk)", capacity[failure:])
        self.assertIn("Call gpu_free(replacement_ak)", capacity[failure:])

    def test_prepare_reuses_only_exact_mirror_or_runs_checked_upload(self) -> None:
        prepare = subroutine(STATE, "gpu_state_prepare_and_acquire_host_rkak")
        phase = prepare.index("Call gpu_state_acquire_solver_phase")
        mirror = prepare.index("gpu_state_exact_host_rkak_mirror_matches")
        revoke_device = prepare.index("Call gpu_state_mark_rkak_device_dirty()")
        host_publish = prepare.index("Call gpu_state_publish_rkak_host_authority")
        capacity = prepare.index("Call gpu_state_ensure_exact_rkak_capacity")
        upload = prepare.index("Call gpu_state_sync_rkak_host_to_device")
        postcheck = prepare.index("800 Continue")
        positive_output = prepare.index("generation = candidate_generation", postcheck)
        self.assertLess(phase, mirror)
        self.assertLess(mirror, revoke_device)
        self.assertLess(revoke_device, host_publish)
        self.assertLess(host_publish, capacity)
        self.assertLess(capacity, upload)
        self.assertLess(upload, postcheck)
        self.assertLess(postcheck, positive_output)
        for token in (
            "Target, Contiguous :: h_rk(:,:), h_ak(:,:)",
            "h_rk_ptr = C_Loc(h_rk(1,1))",
            "h_ak_ptr = C_Loc(h_ak(1,1))",
            "Size(h_rk, 1) /= Size(h_ak, 1)",
            "Size(h_rk, 2) /= Size(h_ak, 2)",
            "Int(Size(h_rk, 1), i8) > Int(Huge(0_C_INT), i8)",
            "rkak_published_required_mask /= gpu_rkak_species_both",
            "rkak_published_completed_mask /= gpu_rkak_species_both",
            "rkak_published_iteration /= producing_iteration",
            "rkak_published_stage /= producing_stage",
            "expected_phase_kind",
            "candidate_generation /= rkak_generation_published",
            "candidate_lineage /= rkak_published_lineage_epoch",
            "candidate_lineage /= rkak_lineage_epoch",
            "C_Associated(d_rk_snapshot, rkak_published_rk_ptr)",
            "C_Associated(d_ak_snapshot, rkak_published_ak_ptr)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, prepare)

    def test_failure_returns_no_token_and_restores_host_only(self) -> None:
        prepare = subroutine(STATE, "gpu_state_prepare_and_acquire_host_rkak")
        failure = prepare.split("900 Continue", 1)[1].split("990 Continue", 1)[0]
        terminal = prepare.split("990 Continue", 1)[1]
        for token in (
            "Call gpu_state_mark_rkak_device_dirty()",
            "Call gpu_state_acquire_solver_phase",
            "Call gpu_state_publish_rkak_host_authority",
            "gpu_state_bind_exact_host_rkak",
            ".False., bind_success",
        ):
            with self.subTest(token=token):
                self.assertIn(token, failure)
        self.assertNotIn("generation = candidate_generation", failure)
        self.assertIn("generation = 0_i8", terminal)
        self.assertIn("lineage_epoch = 0_i8", terminal)
        self.assertIn("success = .False.", terminal)
        self.assertIn(
            "If(Present(host_fallback_ready)) host_fallback_ready = "
            "host_fallback_certified",
            terminal,
        )

    def test_host_fallback_output_requires_exact_certificate_postcheck(self) -> None:
        prepare = subroutine(STATE, "gpu_state_prepare_and_acquire_host_rkak")
        self.assertIn(
            "Logical, Intent(Out), Optional :: host_fallback_ready", prepare
        )
        self.assertIn(
            "If(Present(host_fallback_ready)) host_fallback_ready = .False.",
            prepare,
        )
        success_postcheck = prepare.index(
            "rkak_prepare_host_fallback_postcheck_failed"
        )
        success_certify = prepare.index(
            "host_fallback_certified = .True.", success_postcheck
        )
        success_return = prepare.index("success = .True.", success_certify)
        self.assertLess(success_postcheck, success_certify)
        self.assertLess(success_certify, success_return)

        failure = prepare.split("900 Continue", 1)[1].split("990 Continue", 1)[0]
        for token in (
            "host_fallback_certified = .False.",
            "Call gpu_state_publish_rkak_host_authority",
            "gpu_state_bind_exact_host_rkak",
            "Call gpu_state_acquire_solver_phase",
            "gpu_state_exact_host_rkak_matches",
            "host_fallback_certified = phase_success .And.",
        ):
            with self.subTest(token=token):
                self.assertIn(token, failure)

    def test_free_drains_whole_device_and_callers_check_failure(self) -> None:
        free = subroutine(STATE, "gpu_state_free")
        self.assertIn("Logical, Intent(Out), Optional :: success", free)
        sync = free.index("gpu_device_synchronize_checked")
        failure = free.index("If(sync_status /= 1_C_INT)")
        revoke = free.index("Call gpu_state_invalidate_basis_publications()", failure)
        failure_return = free.index("Return", revoke)
        first_free = free.index("Call gpu_free", failure_return)
        self.assertLess(sync, failure)
        self.assertLess(failure, revoke)
        self.assertLess(revoke, failure_return)
        self.assertLess(failure_return, first_free)
        self.assertIn("If(Present(success)) success = .True.", free)

        ensure = subroutine(STATE, "gpu_state_ensure_capacity")
        self.assertIn(
            "Call gpu_state_free(preserve_density_publication=.True., "
            "success=free_success)",
            ensure,
        )
        self.assertIn("If(.Not. free_success) Return", ensure)

    def test_upload_faults_are_checked_by_the_atomic_dependency(self) -> None:
        prepare = subroutine(STATE, "gpu_state_prepare_and_acquire_host_rkak")
        upload = subroutine(STATE, "gpu_state_sync_rkak_host_to_device")
        self.assertIn("Call gpu_state_sync_rkak_host_to_device", prepare)
        self.assertIn("rkak.h2d", upload)
        self.assertIn("rkak.async_sync", upload)
        self.assertEqual(upload.count("gpu_copy_matrix_h2d_checked"), 2)
        self.assertIn("gpu_default_stream_synchronize_checked", upload)
        failure = upload.split("900 Continue", 1)[1]
        self.assertIn("Call gpu_state_abort_rkak_publication", failure)
        self.assertIn("Call gpu_state_publish_rkak_host_authority", failure)


if __name__ == "__main__":
    unittest.main()
