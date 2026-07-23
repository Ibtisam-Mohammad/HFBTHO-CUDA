#!/usr/bin/env python3
"""Focused source contracts for transactional resident rk/ak authority."""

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


class RKAKAuthorityTransactionTests(unittest.TestCase):
    def test_boolean_ready_is_not_an_authority_contract(self) -> None:
        self.assertNotRegex(STATE, r"(?im)^\s*Logical\s*,\s*Save\s*::\s*rkak_ready\b")
        legacy = subroutine(STATE, "gpu_state_mark_rkak_ready")
        self.assertIn("Call gpu_state_mark_rkak_dirty()", legacy)
        self.assertNotIn("= .True.", legacy)

    def test_state_tracks_generation_lineage_shape_stage_and_pointer_identity(self) -> None:
        for token in (
            "rkak_generation_counter",
            "rkak_generation_inflight",
            "rkak_generation_published",
            "rkak_lineage_epoch",
            "rkak_inflight_required_mask",
            "rkak_inflight_completed_mask",
            "rkak_inflight_iteration",
            "rkak_inflight_stage",
            "rkak_inflight_rk_ptr",
            "rkak_inflight_ak_ptr",
            "rkak_storage_rows",
            "rkak_storage_cols_capacity",
            "rkak_storage_rk_ptr",
            "rkak_storage_ak_ptr",
        ):
            self.assertIn(token, STATE)

    def test_begin_revokes_old_owner_and_requires_both_species(self) -> None:
        body = subroutine(STATE, "gpu_state_begin_rkak_publication")
        clear = body.index("Call gpu_state_clear_rkak_publication()")
        lineage = body.index("Call gpu_state_advance_rkak_lineage")
        validate = body.index("gpu_state_rkak_storage_matches")
        self.assertLess(clear, validate)
        self.assertLess(lineage, validate)
        self.assertIn(
            "If(required_species_mask /= gpu_rkak_species_both) Return", body
        )
        self.assertIn("rkak_generation_counter = rkak_generation_counter + 1_i8", body)

    def test_species_two_can_only_join_species_one_transaction(self) -> None:
        body = subroutine(STATE, "gpu_state_join_rkak_publication")
        self.assertIn("producing_iteration /= rkak_inflight_iteration", body)
        self.assertIn("producing_stage /= rkak_inflight_stage", body)
        self.assertIn(
            "Iand(rkak_inflight_completed_mask, gpu_rkak_species_neutron) == 0_C_INT",
            body,
        )
        self.assertIn(
            "Iand(rkak_inflight_completed_mask, gpu_rkak_species_proton) /= 0_C_INT",
            body,
        )
        self.assertNotIn("gpu_state_begin_rkak_publication", body)

    def test_commit_requires_exact_two_species_completion(self) -> None:
        mark = subroutine(STATE, "gpu_state_mark_rkak_species_complete")
        commit = subroutine(STATE, "gpu_state_commit_rkak_publication")
        self.assertIn(
            "rkak_inflight_completed_mask = Ior(rkak_inflight_completed_mask, species)",
            mark,
        )
        self.assertIn(
            "If(rkak_inflight_required_mask /= gpu_rkak_species_both) Return",
            commit,
        )
        self.assertIn(
            "If(rkak_inflight_completed_mask /= rkak_inflight_required_mask) Return",
            commit,
        )
        self.assertIn("rkak_generation_published = generation", commit)

    def test_ready_query_derives_from_token_masks_and_registered_storage(self) -> None:
        body = re.search(
            r"(?ims)^\s*Logical Function gpu_state_rkak_is_ready\(\).*?"
            r"^\s*End Function gpu_state_rkak_is_ready",
            STATE,
        )
        self.assertIsNotNone(body)
        text = body.group(0)
        for token in (
            "rkak_generation_published > 0_i8",
            "rkak_generation_inflight == 0_i8",
            "rkak_published_lineage_epoch == rkak_lineage_epoch",
            "rkak_published_required_mask == gpu_rkak_species_both",
            "rkak_published_completed_mask == rkak_published_required_mask",
            "gpu_state_rkak_storage_matches",
        ):
            self.assertIn(token, text)

    def test_host_upload_is_one_checked_transaction(self) -> None:
        body = subroutine(STATE, "gpu_state_sync_rkak_host_to_device")
        invalidate = body.index("Call gpu_state_mark_rkak_dirty()")
        begin = body.index("Call gpu_state_begin_rkak_publication")
        first_copy = body.index("gpu_copy_matrix_h2d_checked")
        sync = body.index("gpu_default_stream_synchronize_checked")
        neutron = body.index("gpu_rkak_species_neutron")
        proton = body.index("gpu_rkak_species_proton")
        commit = body.index("Call gpu_state_commit_rkak_publication")
        abort = body.index("Call gpu_state_abort_rkak_publication")
        self.assertLess(invalidate, begin)
        self.assertLess(begin, first_copy)
        self.assertLess(first_copy, sync)
        self.assertLess(sync, neutron)
        self.assertLess(neutron, proton)
        self.assertLess(proton, commit)
        self.assertLess(commit, abort)
        self.assertEqual(body.count("gpu_copy_matrix_h2d_checked"), 2)
        self.assertIn("producing_iteration", body)
        self.assertIn("producing_stage", body)

    def test_host_mutation_revokes_authority_and_exact_device_mirror_claim(self) -> None:
        body = subroutine(STATE, "gpu_state_mark_rkak_host_dirty")
        authority = body.index("Call gpu_state_clear_rkak_host_authority()")
        lineage = body.index("Call gpu_state_advance_rkak_host_lineage")
        self.assertLess(authority, lineage)
        for reset in (
            "rkak_host_mirror_generation = 0_i8",
            "rkak_host_mirror_lineage = 0_i8",
            "rkak_host_mirror_rows = 0_C_INT",
            "rkak_host_mirror_cols = 0_C_INT",
            "rkak_host_mirror_iteration = -1_ipr",
            "rkak_host_mirror_stage = -1_ipr",
        ):
            with self.subTest(reset=reset):
                self.assertIn(reset, body)
                self.assertLess(body.index(reset), lineage)

    def test_failed_h2d_keeps_device_revoked_and_republishes_exact_host_owner(self) -> None:
        body = subroutine(STATE, "gpu_state_sync_rkak_host_to_device")
        host_validate = body.index("If(rk_rows /= ak_rows")
        first_host_publish = body.index("Call gpu_state_publish_rkak_host_authority")
        pointer_gate = body.index("If (.Not. C_Associated(d_rk)")
        begin = body.index("Call gpu_state_begin_rkak_publication")
        failure = body.index("900 Continue")
        abort = body.index("Call gpu_state_abort_rkak_publication", failure)
        restore = body.index("Call gpu_state_publish_rkak_host_authority", failure)
        self.assertLess(host_validate, first_host_publish)
        self.assertLess(first_host_publish, pointer_gate)
        self.assertLess(pointer_gate, begin)
        self.assertLess(failure, abort)
        self.assertLess(abort, restore)
        self.assertNotIn("Call gpu_state_commit_rkak_publication", body[failure:])

        commit = body.index("Call gpu_state_commit_rkak_publication")
        success_host_publish = body.index(
            "Call gpu_state_publish_rkak_host_authority", commit
        )
        success_mirror = body.index(
            "rkak_host_mirror_generation = generation", success_host_publish
        )
        self.assertLess(commit, success_host_publish)
        self.assertLess(success_host_publish, success_mirror)
        self.assertLess(success_mirror, failure)

    def test_d2h_recovery_publishes_host_only_after_checked_exact_revalidation(self) -> None:
        body = subroutine(STATE, "gpu_state_recover_rkak_host_mirror")
        dirty = body.index("Call gpu_state_mark_rkak_host_dirty()")
        first_copy = body.index("gpu_get_matrix_d2h_checked")
        second_copy = body.rindex("gpu_get_matrix_d2h_checked")
        sync = body.index("gpu_default_stream_synchronize_checked")
        revalidate = body.index("If(.Not. gpu_state_rkak_is_ready()", sync)
        publish = body.index("Call gpu_state_publish_rkak_host_authority", revalidate)
        mirror = body.index("rkak_host_mirror_generation = generation", publish)
        success = body.index("success = .True.", mirror)
        self.assertLess(dirty, first_copy)
        self.assertLess(first_copy, second_copy)
        self.assertLess(second_copy, sync)
        self.assertLess(sync, revalidate)
        self.assertLess(revalidate, publish)
        self.assertLess(publish, mirror)
        self.assertLess(mirror, success)

    def test_storage_pair_is_allocated_checked_before_old_pair_is_freed(self) -> None:
        body = subroutine(SOLVER, "gpu_rkak_ensure_storage_capacity")
        self.assertIn("requested_rows > Int(Huge(0_C_INT), i8)", body)
        self.assertIn("requested_cols > Int(Huge(0_C_INT), i8)", body)
        self.assertEqual(body.count("gpu_allocate_matrices_checked"), 2)
        second_alloc = body.rindex("gpu_allocate_matrices_checked")
        invalidate = body.index("Call gpu_state_invalidate_rkak_storage()")
        first_free = body.index("Call gpu_free(Main_State%d_rk)")
        self.assertLess(second_alloc, invalidate)
        self.assertLess(invalidate, first_free)
        self.assertIn("gpu_state_register_rkak_storage", body)
        registration = subroutine(STATE, "gpu_state_register_rkak_storage")
        self.assertLess(
            registration.index("Call gpu_state_mark_rkak_dirty()"),
            registration.index("If(rows <= 0_C_INT"),
        )

    def test_all_five_direct_publishers_use_two_species_transactions(self) -> None:
        hfbdiag = subroutine(SOLVER, "hfbdiag")
        self.assertEqual(hfbdiag.count("Call gpu_rkak_prepare_species_transaction"), 5)
        self.assertEqual(hfbdiag.count("Call gpu_rkak_complete_species_transaction"), 5)
        self.assertNotIn("Call gpu_state_mark_rkak_ready()", hfbdiag)
        self.assertGreaterEqual(
            hfbdiag.count("Call gpu_state_abort_rkak_publication"), 10
        )
        self.assertIn(
            "rkak_producing_stage = Merge(gpu_rkak_stage_final, "
            "gpu_rkak_stage_iteration, icanon /= 0)",
            hfbdiag,
        )

    def test_consumers_require_published_authority_not_pointer_association(self) -> None:
        noak_start = SOLVER.index(
            "hfb775_force_family_noak_final_packet_active = "
            "hfb747_force_family_final_packet_active"
        )
        noak_text = SOLVER[noak_start : SOLVER.index("\n    If(", noak_start)]
        tail_gate = re.search(
            r"constrained_brin_tail_sync_active\s*=.*?\(\.Not\. qpvec_shadow_is_enabled\(\)\)",
            SOLVER,
            re.DOTALL,
        )
        self.assertIsNotNone(tail_gate)
        self.assertIn("gpu_state_rkak_is_ready()", noak_text)
        self.assertIn("gpu_state_rkak_is_ready()", tail_gate.group(0))

    def test_host_publishers_carry_iteration_and_distinct_stage(self) -> None:
        self.assertIn("producing_stage=gpu_rkak_stage_iteration", SOLVER)
        self.assertGreaterEqual(
            SOLVER.count("producing_stage=gpu_rkak_stage_expect"), 5
        )
        self.assertIn("producing_stage=rkak_producing_stage", SOLVER)

    def test_coulom_openmp_region_copies_threadprivate_vc_pointer(self) -> None:
        coulom = subroutine(SOLVER, "coulom")
        parallel = coulom.split("!$OMP PARALLEL DO", 1)[1].split("Do i=1,nghl", 1)[0]
        self.assertIn("!$OMP& COPYIN(vc)", parallel)


if __name__ == "__main__":
    unittest.main()
