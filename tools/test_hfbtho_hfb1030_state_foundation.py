#!/usr/bin/env python3
"""Focused contracts for HFB1030 density and pack-basis state ownership."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)


def procedure(name: str, kind: str = "Subroutine") -> str:
    match = re.search(
        rf"(?ims)^\s*{re.escape(kind)}\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+{re.escape(kind.split()[-1])}\s+{re.escape(name)}\b",
        STATE,
    )
    if match is None:
        raise AssertionError(f"missing {kind.lower()} {name}")
    return match.group(0)


class HFB1030StateFoundationTests(unittest.TestCase):
    def test_public_api_and_storage_are_independent_of_gogny_constants(self) -> None:
        for pointer in (
            "d_pack_id_persist",
            "d_pack_ia_persist",
            "d_pack_ns_persist",
            "d_pack_allibro_persist",
        ):
            self.assertRegex(
                STATE,
                rf"(?i)Type\(C_PTR\),\s*Save,\s*Public\s*::\s*{pointer}\s*=\s*C_NULL_PTR",
            )
        for api in (
            "gpu_state_acquire_density_publication",
            "gpu_state_ensure_pack_basis_metadata",
            "gpu_state_pack_basis_generation_matches",
        ):
            self.assertRegex(STATE, rf"(?i)Public\s*::\s*{api}")

        ensure = procedure("gpu_state_ensure_pack_basis_metadata")
        self.assertNotIn("Main_State", ensure)
        for forbidden in ("d_id", "d_ia", "d_ns", "d_allibro"):
            self.assertNotRegex(ensure, rf"Main_State%{forbidden}\b")

    def test_density_accessor_returns_only_an_exact_qp_bound_tuple(self) -> None:
        body = procedure("gpu_state_acquire_density_publication")
        signature = " ".join(body.splitlines()[:3])
        for name in (
            "expected_iteration",
            "expected_rows",
            "density_generation",
            "qp_generation",
            "qp_lineage",
            "qp_stage",
            "success",
        ):
            self.assertIn(name, signature)
        self.assertIn("If(.Not. density_published_qp_source_bound) Return", body)
        call = body.index("gpu_state_density_publication_is_current")
        publish = body.rindex("success = .True.")
        self.assertLess(call, publish)
        for snapshot in (
            "density_snapshot",
            "qp_generation_snapshot",
            "qp_lineage_snapshot",
            "qp_stage_snapshot",
        ):
            self.assertIn(snapshot, body)
        self.assertIn("density_snapshot /= density_generation_published", body)
        self.assertIn("qp_generation_snapshot /= density_published_qp_generation", body)
        self.assertIn("qp_lineage_snapshot /= density_published_qp_lineage", body)
        self.assertIn("qp_stage_snapshot /= density_published_qp_stage", body)

    def test_metadata_validation_covers_shape_indices_and_triangular_offsets(self) -> None:
        body = procedure("gpu_state_ensure_pack_basis_metadata")
        for contract in (
            "expected_nbx /= expected_nb",
            "Size(h_ia, Kind=i8) /= nb_i8",
            "Size(h_allibro, Kind=i8) /= nb_i8",
            "ns_count_i8 <= 0_i8",
            "nd_i8 <= 0_i8",
            "h_ia(ib) < 0_ipr",
            "ia_endpoint_i8 > ns_count_i8",
            "ia_endpoint_i8 > Int(pack_geometry_published_rows, i8)",
            "Int(h_allibro(ib), i8) /= expected_offset_i8",
            "expected_offset_i8 /= Int(expected_nhhdim, i8)",
        ):
            with self.subTest(contract=contract):
                self.assertIn(contract, body)
        self.assertIn("nd_i8 * (nd_i8 + 1_i8) / 2_i8", body)

    def test_no_copy_path_requires_exact_cached_arrays(self) -> None:
        body = procedure("gpu_state_ensure_pack_basis_metadata")
        match = body.index("gpu_state_pack_basis_generation_matches")
        success = body.index("success = .True.", match)
        exact = body[match:success]
        for pair in (
            "pack_basis_id_cache == h_id",
            "pack_basis_ia_cache == h_ia",
            "pack_basis_ns_cache == h_ns",
            "pack_basis_allibro_cache == h_allibro",
        ):
            self.assertIn(pair, exact)

        generation_match = procedure(
            "gpu_state_pack_basis_generation_matches", "Logical Function"
        )
        for token in (
            "generation == pack_basis_generation_published",
            "pack_basis_generation_inflight == 0_i8",
            "geometry_generation == pack_basis_published_geometry_generation",
            "gpu_state_pack_basis_geometry_is_current(geometry_generation)",
            "gpu_state_pack_basis_storage_ready()",
        ):
            self.assertIn(token, generation_match)

    def test_replacement_uses_scratch_checked_copies_and_closed_audits(self) -> None:
        body = procedure("gpu_state_ensure_pack_basis_metadata")
        self.assertEqual(body.count("gpu_allocate_integers_checked"), 4)
        self.assertEqual(body.count("gpu_copy_integers_h2d_checked"), 4)
        for stage in (
            "pack_basis.allocation",
            "pack_basis.h2d",
            "pack_basis.async_sync",
        ):
            self.assertIn(stage, body)
        for member in ("id", "ia", "ns", "allibro"):
            with self.subTest(member=member):
                copy = body.index(f"gpu_copy_integers_h2d_checked", 0)
                self.assertIn(f"'state.pack_basis.{member}'", body)
                self.assertIn(f"failure_reason='pack_basis_{member}_h2d_failed'", body)
        self.assertGreaterEqual(body.count("gpu_transfer_audit_begin(audit_t0)"), 4)
        self.assertGreaterEqual(body.count("gpu_transfer_audit_end('state.pack_basis."), 4)
        self.assertNotRegex(
            body,
            r"gpu_allocate_integers_checked\s*\([^\n]*d_pack_(?:id|ia|ns|allibro)_persist",
        )

    def test_publish_happens_after_sync_geometry_recheck_and_pointer_swap(self) -> None:
        body = procedure("gpu_state_ensure_pack_basis_metadata")
        sync = body.index("gpu_default_stream_synchronize_checked()")
        geometry_recheck = body.index(
            "gpu_state_pack_basis_geometry_is_current(expected_geometry_generation)",
            sync,
        )
        pointer_swap = body.index("d_pack_id_persist = staged_id", geometry_recheck)
        publish = body.index(
            "pack_basis_generation_published = transaction_generation", pointer_swap
        )
        succeed = body.index("success = .True.", publish)
        self.assertLess(sync, geometry_recheck)
        self.assertLess(geometry_recheck, pointer_swap)
        self.assertLess(pointer_swap, publish)
        self.assertLess(publish, succeed)

    def test_failed_attempt_preserves_prior_publication_and_frees_only_scratch(self) -> None:
        body = procedure("gpu_state_ensure_pack_basis_metadata")
        failure = body[body.index("900 Continue") :]
        for pointer in ("staged_id", "staged_ia", "staged_ns", "staged_allibro"):
            self.assertIn(f"Call gpu_free({pointer})", failure)
        for forbidden in (
            "Call gpu_state_release_pack_basis_metadata",
            "pack_basis_generation_published = 0_i8",
            "d_pack_id_persist = C_NULL_PTR",
            "d_pack_ia_persist = C_NULL_PTR",
            "d_pack_ns_persist = C_NULL_PTR",
            "d_pack_allibro_persist = C_NULL_PTR",
        ):
            self.assertNotIn(forbidden, failure)
        self.assertIn("pack_basis_generation_inflight = 0_i8", failure)
        self.assertIn("generation = 0_i8", failure)

    def test_geometry_restart_basis_and_free_revoke_metadata(self) -> None:
        release_geometry = procedure("gpu_state_release_pack_geometry")
        self.assertIn("Call gpu_state_release_pack_basis_metadata()", release_geometry)
        self.assertLess(
            release_geometry.index("gpu_state_release_pack_basis_metadata"),
            release_geometry.index("gpu_free(d_QHLA_persist)"),
        )
        basis_invalidate = procedure("gpu_state_invalidate_basis_publications")
        self.assertIn("Call gpu_state_invalidate_pack_basis_publication()", basis_invalidate)
        basis_transition = procedure("gpu_state_begin_basis_transition")
        self.assertIn(
            "If(sync_status == 1_C_INT) Call gpu_state_release_pack_basis_metadata()",
            basis_transition,
        )
        restart = procedure("gpu_state_mark_restart_read_dirty")
        self.assertIn("Call gpu_state_mark_pack_geometry_dirty()", restart)
        free = procedure("gpu_state_free")
        self.assertIn("Call gpu_state_release_pack_geometry()", free)


if __name__ == "__main__":
    unittest.main()
