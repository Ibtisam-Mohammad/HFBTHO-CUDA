#!/usr/bin/env python3
"""Focused contracts for provisional and committed QP state ownership."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)


def routine(name: str, kind: str = "Subroutine") -> str:
    match = re.search(
        rf"(?ims)^\s*(?:Logical\s+)?{kind}\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+{kind}\s+{re.escape(name)}\b",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing {kind.lower()} {name}")
    return match.group(0)


class QPCommittedStateTests(unittest.TestCase):
    def test_provisional_queries_require_the_complete_exact_token_tuple(self) -> None:
        for name, telemetry in (
            ("gpu_state_qp_is_ready", "qp_ready(it)"),
            (
                "gpu_state_qp_scalar_metadata_is_ready",
                "qp_scalar_metadata_ready(it)",
            ),
        ):
            body = routine(name, "Function")
            for argument in (
                "transaction_generation",
                "transaction_lineage",
                "expected_iteration",
                "expected_stage",
            ):
                self.assertIn(f"Present({argument})", body)
            self.assertIn("If(.Not. any_exact_query) Then", body)
            self.assertIn(f"= {telemetry}", body)
            self.assertIn("If(.Not. all_exact_query", body)
            self.assertIn(
                "transaction_generation /= qp_generation_inflight", body
            )
            self.assertIn(
                "transaction_lineage /= qp_inflight_lineage_epoch", body
            )
            self.assertIn(
                "expected_iteration /= qp_inflight_iteration", body
            )
            self.assertIn("expected_stage /= qp_inflight_stage", body)
            self.assertIn(
                "IAnd(qp_inflight_completed_species_mask, species_bit) "
                "/= 0_C_INT",
                body,
            )

    def test_committed_acquisition_rejects_partial_and_phase_mismatch(self) -> None:
        body = routine("gpu_state_acquire_qp_publication")
        generation_write = body.index("generation = qp_generation_published")
        for guard in (
            "gpu_state_qp_publication_is_ready(required_species_mask)",
            "qp_published_completed_species_mask /= "
            "qp_published_required_species_mask",
            "qp_published_iteration /= expected_iteration",
            "qp_published_stage /= expected_stage",
        ):
            self.assertIn(guard, body)
            self.assertLess(body.index(guard), generation_write)
        self.assertIn("generation = 0_i8", body)
        self.assertIn("lineage = 0_i8", body)
        self.assertIn("success = .False.", body)

    def test_one_completed_species_is_not_a_public_consumer_token(self) -> None:
        complete = routine("gpu_state_complete_qp_species")
        acquire = routine("gpu_state_acquire_qp_publication")
        self.assertIn(
            "qp_inflight_completed_species_mask = IOr(", complete
        )
        self.assertNotIn("qp_generation_published = generation", complete)
        self.assertIn(
            "qp_published_completed_species_mask /= "
            "qp_published_required_species_mask",
            acquire,
        )

    def test_mirror_queries_validate_each_metadata_dimension_independently(self) -> None:
        for name, mirror in (
            ("gpu_state_qp_host_mirror_matches", "qp_host_mirror_generation"),
            (
                "gpu_state_qp_device_mirror_matches",
                "qp_device_mirror_generation",
            ),
        ):
            body = routine(name, "Function")
            self.assertIn(
                "IAnd(required_component_mask, gpu_qp_component_all) "
                "/= required_component_mask",
                body,
            )
            self.assertIn("gpu_state_qp_publication_is_ready(species_bit)", body)
            self.assertIn(f"{mirror}(it) == generation", body)
            if name == "gpu_state_qp_host_mirror_matches":
                self.assertNotIn(
                    "gpu_state_qp_canonical_storage_matches", body
                )
            else:
                self.assertIn(
                    "gpu_state_qp_canonical_storage_matches", body
                )
            for option, evidence in (
                ("required_layout", "qp_published_layout(it)"),
                ("required_active_count", "qp_published_active_count(it) >="),
                ("expected_lineage", "qp_published_lineage_epoch =="),
                ("expected_iteration", "qp_published_iteration =="),
                ("expected_stage", "qp_published_stage =="),
                ("expected_uv_count", "qp_published_uv_count(it) =="),
                ("expected_qp_count", "qp_published_qp_count(it) =="),
                ("exact_active_count", "qp_published_active_count(it) =="),
            ):
                self.assertIn(f"If(Present({option}))", body)
                self.assertIn(evidence, body)

    def test_canonical_storage_identity_is_snapshotted_and_revalidated(self) -> None:
        complete = routine("gpu_state_complete_qp_species")
        commit = routine("gpu_state_commit_qp_publication")
        match = routine("gpu_state_qp_canonical_storage_matches", "Function")
        clear = routine("gpu_state_clear_qp_publication")
        for stem in ("rv", "ru", "kpwi", "kqp", "ft", "eval", "pn"):
            self.assertIn(f"qp_inflight_{stem}_ptr", complete)
            self.assertIn(
                f"qp_published_{stem}_ptr = qp_inflight_{stem}_ptr", commit
            )
            self.assertIn(f"qp_published_{stem}_ptr", match)
            self.assertIn(f"qp_published_{stem}_ptr = C_NULL_PTR", clear)
        self.assertIn(
            "current_nuv /= qp_published_storage_nuv_capacity(it)", match
        )
        self.assertIn(
            "current_nqp /= qp_published_storage_nqp_capacity(it)", match
        )
        self.assertGreaterEqual(match.count("C_Associated("), 7)

    def test_exact_host_mirror_commit_proves_device_source_before_mutation(self) -> None:
        body = routine("gpu_state_commit_qp_host_mirror_components")
        metadata = body.index("gpu_state_qp_committed_metadata_matches")
        source = body.index("gpu_state_qp_device_mirror_matches")
        mutate = body.index("qp_published_host_component_mask(it) =")
        self.assertLess(metadata, source)
        self.assertLess(source, mutate)
        for token in (
            "generation",
            "lineage",
            "expected_iteration",
            "expected_stage",
            "expected_layout",
            "expected_uv_count",
            "expected_qp_count",
            "exact_active_count",
        ):
            self.assertIn(token, body)

        legacy = routine("gpu_state_mark_qp_host_mirror_components")
        self.assertNotIn("qp_published_host_component_mask", legacy)
        self.assertNotIn("qp_host_mirror_generation", legacy)
        self.assertIn("success = .False.", legacy)

    def test_checked_h2d_promotion_is_atomic_at_the_component_mask(self) -> None:
        body = routine("gpu_state_promote_qp_host_to_device_components")
        metadata = body.index("gpu_state_qp_committed_metadata_matches")
        source = body.index("gpu_state_qp_host_mirror_matches")
        first_copy = min(
            body.index("gpu_copy_matrix_h2d_checked"),
            body.index("gpu_copy_integers_h2d_checked"),
        )
        sync = body.index("gpu_default_stream_synchronize_checked()")
        revalidate = body.rindex("gpu_state_qp_host_mirror_matches")
        mutate = body.index("qp_published_device_component_mask(it) =")
        self.assertLess(metadata, source)
        self.assertLess(source, first_copy)
        self.assertLess(first_copy, sync)
        self.assertLess(sync, revalidate)
        self.assertLess(revalidate, mutate)
        self.assertIn(
            "copy_mask = IAnd(component_mask, "
            "Not(qp_published_device_component_mask(it)))",
            body,
        )
        self.assertGreaterEqual(body.count("gpu_copy_matrix_h2d_checked"), 3)
        self.assertGreaterEqual(body.count("gpu_copy_integers_h2d_checked"), 2)
        self.assertNotIn("gpu_state_ensure_qp_capacity", body)
        self.assertNotIn("gpu_state_mark_qp_dirty", body)
        self.assertNotIn("gpu_state_free_qp_buffers", body)

    def test_restart_reallocation_and_new_transaction_revoke_mirror_tokens(self) -> None:
        begin = routine("gpu_state_begin_qp_publication")
        restart = routine("gpu_state_mark_restart_read_dirty")
        ensure = routine("gpu_state_ensure_qp_capacity")
        clear = routine("gpu_state_clear_qp_publication")
        self.assertLess(
            begin.index("Call gpu_state_clear_qp_publication()"),
            begin.index("qp_generation_inflight = qp_generation_counter"),
        )
        self.assertIn("Call gpu_state_mark_qp_dirty()", restart)
        self.assertLess(
            ensure.index("gpu_state_qp_authority_is_visible()"),
            ensure.index("Call gpu_state_free_qp_buffers()"),
        )
        for token in (
            "qp_host_mirror_generation = 0_i8",
            "qp_device_mirror_generation = 0_i8",
            "qp_published_storage_nuv_capacity = 0_C_INT",
            "qp_published_storage_nqp_capacity = 0_C_INT",
        ):
            self.assertIn(token, clear)


if __name__ == "__main__":
    unittest.main()
