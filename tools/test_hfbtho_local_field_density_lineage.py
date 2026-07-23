#!/usr/bin/env python3
"""Focused contracts for density-linked local-field authority."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(encoding="utf-8")
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(encoding="utf-8")


def routine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0)


def logical_function(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Logical\s+Function\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Function\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing function {name}")
    return match.group(0)


class LocalFieldDensityLineageTests(unittest.TestCase):
    def test_unchecked_density_compatibility_publisher_is_gone(self) -> None:
        self.assertNotIn("gpu_state_mark_density_ready", STATE)

    def test_exact_density_predicate_covers_generation_iteration_and_shape(self) -> None:
        body = logical_function(STATE, "gpu_state_density_publication_is_current")
        for token in (
            "density_generation_inflight == 0_i8",
            "density_generation_published == expected_generation",
            "density_generation_iteration == expected_iteration",
            "current_nghl == expected_rows",
            "gpu_state_density_storage_ready()",
        ):
            self.assertIn(token, body)

    def test_field_commit_rechecks_dependency_and_storage_identity(self) -> None:
        body = routine(STATE, "gpu_state_commit_local_field_publication")
        for token in (
            "gpu_state_density_publication_is_current",
            "local_field_storage_revision /= local_field_inflight_storage_revision",
            "C_Associated(d_ro_persist, local_field_inflight_density_ptr)",
            "C_Associated(d_vn_persist, local_field_inflight_output_ptr)",
        ):
            self.assertIn(token, body)
        dependency = body.index("gpu_state_density_publication_is_current")
        publish = body.index("local_field_generation_published = generation")
        self.assertLess(dependency, publish)

    def test_density_mutation_and_storage_free_revoke_field_authority(self) -> None:
        self.assertIn(
            "Call gpu_state_mark_local_field_dirty()",
            routine(STATE, "gpu_state_begin_density_publication"),
        )
        free = routine(STATE, "gpu_state_free")
        self.assertLess(
            free.index("Call gpu_state_mark_local_field_dirty()"),
            free.index("Call gpu_free(d_ro_persist)"),
        )
        self.assertIn("Call gpu_state_advance_local_field_storage_revision()", free)

    def test_field_producer_and_gamdel_consumer_use_exact_transaction(self) -> None:
        field = routine(SOLVER, "field")
        begin = field.index("Call gpu_state_begin_local_field_publication")
        launch = field.index("gpu_launch_field_skyrme_d1s_no_pair_compact_checked", begin)
        sync = field.index("field_commit_status = gpu_default_stream_synchronize_checked()", launch)
        commit = field.index("Call gpu_state_commit_local_field_publication", sync)
        self.assertLess(begin, launch)
        self.assertLess(launch, sync)
        self.assertLess(sync, commit)
        self.assertGreaterEqual(field.count("Call gpu_state_abort_local_field_publication"), 4)

        gamdel = routine(SOLVER, "gamdel")
        acquire = gamdel.index("gpu_state_local_field_publication_is_current")
        first_runtime_consumer = gamdel.index("gogny_large_gpu_field_runtime_is_active()", acquire)
        self.assertLess(acquire, first_runtime_consumer)
        self.assertIn("'density_linked_field_publication_stale'", gamdel)


if __name__ == "__main__":
    unittest.main()
