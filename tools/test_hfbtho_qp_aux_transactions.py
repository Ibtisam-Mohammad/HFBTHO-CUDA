#!/usr/bin/env python3
"""Contracts for the optional resident QP tuple/history publications."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)


def subroutine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class QPAuxiliaryTransactionTests(unittest.TestCase):
    def test_auxiliary_storage_records_and_resets_exact_capacity(self) -> None:
        for capacity, free_name in (
            ("qp_active_tuple_capacity", "gpu_state_free_qp_active_tuple_buffers"),
            ("qp_lambda_history_capacity", "gpu_state_free_qp_lambda_history_buffers"),
        ):
            self.assertIn(capacity, STATE)
            self.assertIn(f"{capacity} = 0_C_INT", subroutine(free_name))

    def test_auxiliary_publications_are_bound_to_root_generation_and_extent(self) -> None:
        for prefix, free_name in (
            ("qp_active_tuple", "gpu_state_free_qp_active_tuple_buffers"),
            ("qp_lambda_history", "gpu_state_free_qp_lambda_history_buffers"),
        ):
            free = subroutine(free_name)
            for suffix, reset in (
                ("generation", "0_i8"),
                ("lineage", "0_i8"),
                ("active_count", "0_C_INT"),
                ("iteration", "-1_ipr"),
                ("stage", "-1_ipr"),
            ):
                name = f"{prefix}_{suffix}"
                self.assertIn(name, STATE)
                self.assertIn(f"{name} = {reset}", free)

    def test_auxiliary_capacity_replacement_is_checked_before_publication(self) -> None:
        for name, capacity, dirty in (
            (
                "gpu_state_ensure_qp_active_tuple_capacity",
                "qp_active_tuple_capacity",
                "qp_active_tuple_ready = (/ .False., .False. /)",
            ),
            (
                "gpu_state_ensure_qp_lambda_history_capacity",
                "qp_lambda_history_capacity",
                "qp_lambda_history_ready = (/ .False., .False. /)",
            ),
        ):
            body = subroutine(name)
            self.assertIn("Logical, Intent(Out), Optional :: success", body)
            self.assertIn("If(Present(success)) success = .False.", body)
            self.assertIn(f"{capacity} >= nqp", body)
            self.assertLess(body.index(dirty), body.index("Call gpu_state_free_qp_"))
            self.assertGreaterEqual(
                body.count("gpu_allocate_matrices_checked("), 12
            )
            self.assertGreaterEqual(body.count("gpu_zero_matrix_checked("), 12)
            sync = body.index("gpu_default_stream_synchronize_checked()")
            publish_capacity = body.rindex(f"{capacity} = nqp")
            publish_success = body.rindex("If(Present(success)) success = .True.")
            self.assertLess(sync, publish_capacity)
            self.assertLess(publish_capacity, publish_success)

    def test_tuple_and_history_publishers_commit_only_after_checked_sync(self) -> None:
        for name, dirty_call, ready_call, minimum_copies in (
            (
                "gpu_state_publish_qp_active_tuple",
                "Call gpu_state_mark_qp_active_tuple_dirty(it)",
                "Call gpu_state_mark_qp_active_tuple_ready(it)",
                6,
            ),
            (
                "gpu_state_publish_qp_lambda_history_tuple",
                "Call gpu_state_mark_qp_lambda_history_dirty(it)",
                "Call gpu_state_mark_qp_lambda_history_ready(it)",
                6,
            ),
            (
                "gpu_state_publish_qp_lambda_history_sums",
                "Call gpu_state_mark_qp_lambda_history_dirty(it)",
                "Call gpu_state_mark_qp_lambda_history_ready(it)",
                1,
            ),
        ):
            body = subroutine(name)
            self.assertIn("Logical, Intent(Out), Optional :: success", body)
            self.assertIn("If(Present(success)) success = .False.", body)
            dirty = body.index(dirty_call)
            first_copy = body.index("gpu_copy_matrix_h2d_checked(")
            sync = body.index("gpu_default_stream_synchronize_checked()")
            ready = body.index(ready_call)
            self.assertLess(dirty, first_copy)
            self.assertLess(first_copy, sync)
            self.assertLess(sync, ready)
            self.assertGreaterEqual(
                body.count("gpu_copy_matrix_h2d_checked("), minimum_copies
            )
            self.assertNotIn("Call gpu_copy_matrix_h2d(", body)
            self.assertLess(
                ready, body.index("If(Present(success)) success = .True.")
            )

    def test_auxiliary_publishers_revalidate_root_token_before_commit(self) -> None:
        for name, prefix, count_source in (
            (
                "gpu_state_publish_qp_active_tuple",
                "qp_active_tuple",
                "c_kl",
            ),
            (
                "gpu_state_publish_qp_lambda_history_tuple",
                "qp_lambda_history",
                "c_kl",
            ),
            (
                "gpu_state_publish_qp_lambda_history_sums",
                "qp_lambda_history",
                "publication_active_count",
            ),
        ):
            body = subroutine(name)
            self.assertIn("transaction_generation", body)
            self.assertIn("transaction_lineage", body)
            self.assertGreaterEqual(
                body.count("gpu_state_qp_aux_mutation_tokens_match("), 2
            )
            sync = body.index("gpu_default_stream_synchronize_checked()")
            generation = body.rindex(
                f"{prefix}_generation(it) = publication_generation"
            )
            lineage = body.rindex(
                f"{prefix}_lineage(it) = publication_lineage"
            )
            extent = body.rindex(
                f"{prefix}_active_count(it) = {count_source}"
            )
            self.assertLess(sync, generation)
            self.assertLess(generation, lineage)
            self.assertLess(lineage, extent)

    def test_auxiliary_ready_queries_require_current_root_lineage(self) -> None:
        for name, prefix in (
            ("gpu_state_qp_active_tuple_is_ready", "qp_active_tuple"),
            ("gpu_state_qp_lambda_history_is_ready", "qp_lambda_history"),
        ):
            match = re.search(
                rf"(?ims)^\s*Logical\s+Function\s+{name}\b.*?"
                rf"^\s*End\s+Function\s+{name}\b",
                STATE,
            )
            self.assertIsNotNone(match)
            body = match.group(0)
            self.assertIn(f"{prefix}_generation(it) == qp_generation_inflight", body)
            self.assertIn(f"{prefix}_lineage(it) == qp_lineage_epoch", body)
            self.assertIn(f"{prefix}_generation(it) == qp_generation_published", body)
            self.assertIn(f"{prefix}_active_count(it) <= 0_C_INT", body)


if __name__ == "__main__":
    unittest.main()
