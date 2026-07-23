#!/usr/bin/env python3
"""Focused source contracts for transactional resident-density state."""

from __future__ import annotations

import unittest
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="ignore"
)


def routine(name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\s*\(.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\s*$",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0)


class DensityStateTransactionTests(unittest.TestCase):
    def test_abort_only_invalidates_the_exact_active_token(self) -> None:
        body = routine("gpu_state_abort_density_publication")
        guard = body.index("If(density_generation_inflight /= generation) Return")
        invalidate = body.index("density_generation_published = 0_i8")
        self.assertLess(guard, invalidate)
        self.assertNotIn("Call gpu_state_mark_density_dirty()", body)

        query = STATE.split(
            "Logical Function gpu_state_density_publication_inflight", 1
        )[1].split("End Function gpu_state_density_publication_inflight", 1)[0]
        self.assertIn("density_generation_inflight == generation", query)
        self.assertIn("density_generation_inflight_iteration == iteration", query)

    def test_capacity_publications_are_checked_and_report_optional_success(self) -> None:
        density = routine("gpu_state_ensure_capacity")
        qp = routine("gpu_state_ensure_qp_capacity")
        for body in (density, qp):
            with self.subTest(routine=body.splitlines()[0].strip()):
                self.assertIn("Logical, Intent(Out), Optional :: success", body)
                self.assertIn("gpu_allocate_matrices_checked", body)
                sync = body.index("gpu_default_stream_synchronize_checked")
                publish = body.rindex("If(Present(success)) success = .True.")
                self.assertLess(sync, publish)
        self.assertIn("gpu_allocate_integers_checked", qp)
        self.assertIn(
            "Call gpu_state_free(preserve_density_publication=.True., "
            "success=free_success)",
            density,
        )
        self.assertIn("If(.Not. free_success) Return", density)

    def test_resize_free_can_preserve_the_active_density_transaction(self) -> None:
        body = routine("gpu_state_free")
        dirty = body.index("Call gpu_state_mark_density_dirty()")
        restore = body.index("density_generation_inflight = saved_density_generation")
        self.assertLess(dirty, restore)
        self.assertIn("density_generation_inflight_iteration = saved_density_iteration", body)

    def test_wdcori_and_mesh_publish_only_after_checked_completion(self) -> None:
        for name, publication in (
            ("gpu_state_sync_wdcori", "wdcori_ready = .True."),
            ("gpu_state_seed_wdcori_from_gauss", "wdcori_ready = .True."),
            ("gpu_state_sync_mesh_arrays", "mesh_ready = .True."),
            ("gpu_state_seed_mesh_arrays_from_gauss", "mesh_ready = .True."),
        ):
            body = routine(name)
            with self.subTest(routine=name):
                self.assertIn("Logical, Intent(Out), Optional :: success", body)
                sync = body.index("gpu_default_stream_synchronize_checked")
                publish = body.rindex(publication)
                success = body.rindex("If(Present(success)) success = .True.")
                self.assertLess(sync, publish)
                self.assertLess(publish, success)

        wdcori_seed = routine("gpu_state_seed_wdcori_from_gauss")
        mesh_seed = routine("gpu_state_seed_mesh_arrays_from_gauss")
        self.assertIn("gpu_seed_wdcori_from_gauss_checked_c", wdcori_seed)
        self.assertNotIn("Call gpu_seed_wdcori_from_gauss_c", wdcori_seed)
        self.assertIn("gpu_seed_mesh_arrays_from_gauss_checked_c", mesh_seed)
        self.assertNotIn("Call gpu_seed_mesh_arrays_from_gauss_c", mesh_seed)


if __name__ == "__main__":
    unittest.main()
