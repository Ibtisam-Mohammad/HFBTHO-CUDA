#!/usr/bin/env python3
"""Focused contracts for finite-range Gogny field publication state."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)


def routine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*(?:subroutine|logical\s+function|integer(?:\([^)]*\))?\s+function)\s+"
        rf"{re.escape(name)}\b.*?^\s*end\s+(?:subroutine|function)\s+{re.escape(name)}\b",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0).lower()


def before(body: str, first: str, second: str) -> None:
    try:
        first_index = body.index(first.lower())
        second_index = body.index(second.lower())
    except ValueError as exc:
        raise AssertionError(f"missing ordering contract: {first!r} -> {second!r}") from exc
    if first_index >= second_index:
        raise AssertionError(f"incorrect ordering: {first!r} must precede {second!r}")


class GognyFieldStateTests(unittest.TestCase):
    def test_registry_has_private_generation_lineage_and_no_boolean_authority(self) -> None:
        for name in (
            "gogny_field_generation_counter",
            "gogny_field_generation_inflight",
            "gogny_field_generation_published",
            "gogny_field_lineage_epoch",
            "gogny_field_inflight_lineage_epoch",
            "gogny_field_published_lineage_epoch",
        ):
            self.assertRegex(
                STATE,
                rf"(?im)^\s*integer\(i8\)\s*,[^\n]*\bprivate\b[^\n]*::\s*{name}\b",
            )
        self.assertNotRegex(
            STATE,
            r"(?im)^\s*logical[^\n]*::[^\n]*\bgogny_field_(?:ready|authoritative)\b",
        )
        for api in (
            "gpu_state_begin_gogny_field_publication",
            "gpu_state_commit_gogny_field_publication",
            "gpu_state_abort_gogny_field_publication",
            "gpu_state_mark_gogny_fields_dirty",
            "gpu_state_gogny_field_generation_matches",
            "gpu_state_acquire_gogny_field_publication",
            "gpu_state_gogny_field_publication_is_current",
            "gpu_state_acquire_current_gogny_field_publication",
            "gpu_state_gogny_field_generation",
            "gpu_state_gogny_field_lineage",
        ):
            self.assertRegex(STATE, rf"(?im)^\s*public\s*::[^\n]*\b{api}\b")

    def test_begin_revokes_and_advances_before_accepting_any_input(self) -> None:
        body = routine("gpu_state_begin_gogny_field_publication")
        before(body, "call gpu_state_clear_gogny_field_publication()", "call gpu_state_advance_gogny_field_lineage")
        before(body, "call gpu_state_advance_gogny_field_lineage", "gpu_runtime_policy_allows_gpu()")
        before(body, "call gpu_state_advance_gogny_field_lineage", "gpu_state_gogny_field_rkak_dependency_current(")
        before(body, "call gpu_state_advance_gogny_field_lineage", "gpu_state_gogny_field_metadata_valid(")
        before(
            body,
            "call gpu_state_advance_gogny_field_lineage",
            "gogny_field_generation_counter = gogny_field_generation_counter + 1_i8",
        )

    def test_begin_captures_exact_rkak_generation_lineage_extent_and_owner(self) -> None:
        body = routine("gpu_state_begin_gogny_field_publication")
        self.assertIn("expected_rkak_generation", body)
        self.assertIn("expected_rkak_lineage", body)
        for capture in (
            "gogny_field_inflight_rkak_generation = expected_rkak_generation",
            "gogny_field_inflight_rkak_lineage = expected_rkak_lineage",
            "gogny_field_inflight_rkak_rows = rkak_published_rows",
            "gogny_field_inflight_rkak_cols = rkak_published_cols",
            "gogny_field_inflight_rkak_iteration = rkak_published_iteration",
            "gogny_field_inflight_rkak_stage = rkak_published_stage",
            "gogny_field_inflight_rk_ptr = d_rk",
            "gogny_field_inflight_ak_ptr = d_ak",
        ):
            self.assertIn(capture, body)
        dependency = routine("gpu_state_gogny_field_rkak_dependency_current")
        for exact_check in (
            "gpu_state_rkak_is_ready()",
            "expected_generation == rkak_generation_published",
            "expected_lineage == rkak_published_lineage_epoch",
            "rkak_published_lineage_epoch == rkak_lineage_epoch",
            "expected_rows == rkak_published_rows",
            "expected_cols == rkak_published_cols",
            "expected_iteration == rkak_published_iteration",
            "expected_stage == rkak_published_stage",
            "c_associated(d_rk, rkak_published_rk_ptr)",
            "c_associated(d_ak, rkak_published_ak_ptr)",
            "gpu_state_rkak_storage_matches",
        ):
            self.assertIn(exact_check, dependency)
        self.assertIn("producing_iteration /= rkak_published_iteration", body)

    def test_stale_rkak_source_is_rejected_at_begin_and_commit(self) -> None:
        begin = routine("gpu_state_begin_gogny_field_publication")
        commit = routine("gpu_state_commit_gogny_field_publication")
        matches = routine("gpu_state_gogny_field_generation_matches")
        self.assertIn("gpu_state_gogny_field_rkak_dependency_current(", begin)
        self.assertIn("gpu_state_gogny_field_rkak_dependency_current(", commit)
        self.assertNotIn("gpu_state_gogny_field_rkak_dependency_current(", matches)
        self.assertIn(
            "producing_iteration /= gogny_field_inflight_rkak_iteration",
            commit,
        )
        self.assertIn(
            "gogny_field_inflight_rkak_iteration, gogny_field_inflight_rkak_stage",
            commit,
        )
        self.assertIn(
            "requested_iteration /= gogny_field_published_rkak_iteration",
            matches,
        )
        self.assertIn("expected_rkak_generation /= gogny_field_published_rkak_generation", matches)
        self.assertIn("expected_rkak_lineage /= gogny_field_published_rkak_lineage", matches)

    def test_commit_before_begin_and_stale_transaction_tokens_are_rejected(self) -> None:
        body = routine("gpu_state_commit_gogny_field_publication")
        publication = body.index("gogny_field_generation_published = generation")
        for rejection in (
            "generation <= 0_i8",
            "generation /= gogny_field_generation_inflight",
            "lineage_epoch /= gogny_field_lineage_epoch",
            "lineage_epoch /= gogny_field_inflight_lineage_epoch",
        ):
            self.assertIn(rejection, body)
            self.assertLess(body.index(rejection), publication)
        self.assertLess(publication, body.index("success = .true.", publication))

    def test_iteration_stage_constants_and_dimensions_must_repeat_exactly(self) -> None:
        commit = routine("gpu_state_commit_gogny_field_publication")
        matches = routine("gpu_state_gogny_field_generation_matches")
        for body, prefix in ((commit, "inflight"), (matches, "published")):
            self.assertRegex(
                body,
                rf"(?:producing|requested)_iteration\s*/=\s*gogny_field_{prefix}_iteration",
            )
            self.assertRegex(
                body,
                rf"(?:producing|requested)_stage\s*/=\s*gogny_field_{prefix}_stage",
            )
            self.assertIn(
                f"constants_host_revision /= gogny_field_{prefix}_constants_revision",
                body,
            )
            for dim in ("nzx", "nrx", "nlx", "nbx", "ntx", "nttx", "n_g_all", "icou"):
                self.assertIn(f"{dim} /= gogny_field_{prefix}_{dim}", body)

    def test_six_field_pointers_work_pointer_and_rkak_pair_use_identity(self) -> None:
        commit = routine("gpu_state_commit_gogny_field_publication")
        matches = routine("gpu_state_gogny_field_generation_matches")
        pointer_contracts = (
            ("d_gamma_g_dir", "gamma_dir_ptr"),
            ("d_gamma_g_exc", "gamma_exc_ptr"),
            ("d_delta_g_dir", "delta_dir_ptr"),
            ("d_coulf_g_dir", "coul_dir_ptr"),
            ("d_coulf_g_exc", "coul_exc_ptr"),
            ("d_coulf_d_dir", "coul_pair_ptr"),
            ("d_work_zrho", "work_zrho_ptr"),
            ("d_rk", "rk_ptr"),
            ("d_ak", "ak_ptr"),
        )
        for body, prefix in ((commit, "inflight"), (matches, "published")):
            for argument, stored in pointer_contracts:
                self.assertIn(
                    f"c_associated({argument}, gogny_field_{prefix}_{stored})",
                    body,
                )

    def test_zrho_required_extent_and_declared_capacity_are_exact(self) -> None:
        valid = routine("gpu_state_gogny_field_metadata_valid")
        self.assertIn("zrho_required_elements > 0_i8", valid)
        self.assertIn("zrho_capacity >= zrho_required_elements", valid)
        for body, prefix in (
            (routine("gpu_state_commit_gogny_field_publication"), "inflight"),
            (routine("gpu_state_gogny_field_generation_matches"), "published"),
        ):
            self.assertIn(
                f"zrho_required_elements /= gogny_field_{prefix}_zrho_required",
                body,
            )
            self.assertIn(
                f"zrho_capacity /= gogny_field_{prefix}_zrho_capacity",
                body,
            )

    def test_matches_and_acquire_check_captured_provenance_and_inflight_state(self) -> None:
        matches = routine("gpu_state_gogny_field_generation_matches")
        self.assertIn("gogny_field_generation_inflight /= 0_i8", matches)
        self.assertIn(
            "gogny_field_published_lineage_epoch /= gogny_field_lineage_epoch",
            matches,
        )
        self.assertNotIn("gpu_state_gogny_field_rkak_dependency_current(", matches)
        self.assertIn(
            "expected_rkak_generation /= gogny_field_published_rkak_generation",
            matches,
        )
        self.assertIn(
            "expected_rkak_lineage /= gogny_field_published_rkak_lineage",
            matches,
        )
        self.assertIn("c_associated(d_rk, gogny_field_published_rk_ptr)", matches)
        self.assertIn("c_associated(d_ak, gogny_field_published_ak_ptr)", matches)
        self.assertIn("gpu_state_gogny_field_metadata_valid(", matches)

        acquire = routine("gpu_state_acquire_gogny_field_publication")
        check = acquire.index("gpu_state_gogny_field_generation_matches(")
        publish = acquire.index("generation = gogny_field_generation_published", check)
        self.assertLess(check, publish)
        self.assertLess(publish, acquire.index("success = .true.", publish))
        before(acquire, "generation = 0_i8", "gpu_state_gogny_field_generation_matches(")
        before(acquire, "lineage_epoch = 0_i8", "gpu_state_gogny_field_generation_matches(")

    def test_general_consumer_acquires_materialized_publication_without_source_or_iteration_input(self) -> None:
        current = routine("gpu_state_gogny_field_publication_is_current")
        self.assertNotIn("gpu_state_gogny_field_rkak_dependency_current(", current)
        self.assertNotIn("gpu_state_rkak_is_ready()", current)
        self.assertNotIn("requested_iteration", current)
        self.assertIn("gogny_field_generation_published <= 0_i8", current)
        self.assertIn("gogny_field_generation_inflight /= 0_i8", current)
        self.assertIn(
            "gogny_field_published_lineage_epoch /= gogny_field_lineage_epoch",
            current,
        )
        self.assertIn("gpu_state_rkak_storage_matches(", current)
        self.assertIn("gpu_state_gogny_field_metadata_valid(", current)

        acquire = routine("gpu_state_acquire_current_gogny_field_publication")
        self.assertNotIn("intent(in)", acquire)
        check = acquire.index("gpu_state_gogny_field_publication_is_current()")
        publish = acquire.index("generation = gogny_field_generation_published", check)
        self.assertLess(check, publish)
        self.assertIn(
            "source_rkak_generation = gogny_field_published_rkak_generation",
            acquire,
        )
        self.assertIn(
            "source_rkak_lineage = gogny_field_published_rkak_lineage",
            acquire,
        )
        self.assertLess(publish, acquire.index("success = .true.", publish))

    def test_dirty_abort_restart_and_free_revoke_before_storage_changes(self) -> None:
        for name in (
            "gpu_state_mark_gogny_fields_dirty",
            "gpu_state_abort_gogny_field_publication",
        ):
            body = routine(name)
            before(body, "call gpu_state_clear_gogny_field_publication()", "call gpu_state_advance_gogny_field_lineage")

        restart = routine("gpu_state_mark_restart_read_dirty")
        self.assertIn("call gpu_state_mark_gogny_fields_dirty()", restart)

        free = routine("gpu_state_free")
        revoke = free.index("call gpu_state_mark_gogny_fields_dirty()")
        first_free = free.index("call gpu_free(")
        self.assertLess(revoke, first_free)

        begin = routine("gpu_state_begin_gogny_field_publication")
        before(
            begin,
            "call gpu_state_clear_gogny_field_publication()",
            "gogny_field_generation_inflight = gogny_field_generation_counter",
        )

    def test_committed_field_survives_ordinary_rkak_value_turnover(self) -> None:
        for name in ("gpu_state_begin_rkak_publication", "gpu_state_abort_rkak_publication"):
            body = routine(name)
            self.assertNotIn("call gpu_state_mark_gogny_fields_dirty()", body)
            self.assertIn("call gpu_state_clear_rkak_publication()", body)

        # The combined invalidator is deliberately factored so host and device
        # authority can evolve independently.  Follow the device helper instead
        # of requiring the implementation detail to remain duplicated here.
        dirty = routine("gpu_state_mark_rkak_dirty")
        self.assertNotIn("call gpu_state_mark_gogny_fields_dirty()", dirty)
        self.assertIn("call gpu_state_mark_rkak_device_dirty()", dirty)
        device_dirty = routine("gpu_state_mark_rkak_device_dirty")
        self.assertNotIn("call gpu_state_mark_gogny_fields_dirty()", device_dirty)
        self.assertIn("call gpu_state_clear_rkak_publication()", device_dirty)

        matches = routine("gpu_state_gogny_field_generation_matches")
        self.assertNotIn("gpu_state_gogny_field_rkak_dependency_current(", matches)
        self.assertIn(
            "expected_rkak_generation /= gogny_field_published_rkak_generation",
            matches,
        )
        self.assertIn(
            "expected_rkak_lineage /= gogny_field_published_rkak_lineage",
            matches,
        )
        current = routine("gpu_state_gogny_field_publication_is_current")
        self.assertNotIn("gpu_state_gogny_field_rkak_dependency_current(", current)
        self.assertNotIn("gpu_state_rkak_is_ready()", current)

    def test_rkak_storage_registration_and_invalidation_revoke_fields(self) -> None:
        for name in (
            "gpu_state_register_rkak_storage",
            "gpu_state_invalidate_rkak_storage",
        ):
            body = routine(name)
            before(
                body,
                "call gpu_state_mark_gogny_fields_dirty()",
                "call gpu_state_mark_rkak_dirty()",
            )

    def test_generation_and_lineage_overflow_fail_closed(self) -> None:
        advance = routine("gpu_state_advance_gogny_field_lineage")
        self.assertIn("gogny_field_lineage_overflow", advance)
        self.assertIn("gogny_field_lineage_epoch == huge(gogny_field_lineage_epoch)", advance)
        before(
            advance,
            "gogny_field_lineage_epoch == huge(gogny_field_lineage_epoch)",
            "gogny_field_lineage_epoch = gogny_field_lineage_epoch + 1_i8",
        )

        begin = routine("gpu_state_begin_gogny_field_publication")
        self.assertIn("gogny_field_generation_overflow", begin)
        self.assertIn(
            "gogny_field_generation_counter == huge(gogny_field_generation_counter)",
            begin,
        )
        before(
            begin,
            "gogny_field_generation_counter == huge(gogny_field_generation_counter)",
            "gogny_field_generation_counter = gogny_field_generation_counter + 1_i8",
        )


if __name__ == "__main__":
    unittest.main()
