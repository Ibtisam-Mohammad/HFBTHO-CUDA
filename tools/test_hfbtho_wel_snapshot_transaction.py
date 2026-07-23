#!/usr/bin/env python3
"""Contracts for the atomic device-to-host pre-HFBdiag WEL snapshot."""

from __future__ import annotations

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
STATE = ROOT / "code" / "src" / "hfbtho_gpu_state.f90"
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"


class WelSnapshotTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        state = STATE.read_text(encoding="utf-8", errors="strict")
        cls.snapshot = state.split(
            "Subroutine gpu_state_snapshot_wel_pre_hfbdiag_to_host", 1
        )[1].split(
            "End Subroutine gpu_state_snapshot_wel_pre_hfbdiag_to_host", 1
        )[0]
        solver = SOLVER.read_text(encoding="utf-8", errors="strict")
        cls.resu = solver.split("Subroutine resu(filename_binary)", 1)[1].split(
            "End Subroutine resu", 1
        )[0]
        cls.reporter = solver.split(
            "Subroutine report_wel_snapshot_error", 1
        )[1].split("End Subroutine report_wel_snapshot_error", 1)[0]

    def test_every_requested_token_is_captured_before_the_first_copy(self) -> None:
        first_copy = self.snapshot.index("gpu_get_matrix_d2h_checked(")
        required = (
            "density_generation_snapshot = density_generation_published",
            "gpu_state_density_publication_is_current(",
            "field_generation_snapshot = local_field_generation_published",
            "field_lineage_snapshot = local_field_published_lineage_epoch",
            "gpu_state_local_field_publication_is_current(",
            "rkak_generation_snapshot = rkak_generation_published",
            "rkak_lineage_snapshot = rkak_published_lineage_epoch",
            "brin_generation_snapshot = brin_generation_published",
            "brin_lineage_snapshot = brin_published_lineage_epoch",
            "device_snapshot_used = .True.",
        )
        for contract in required:
            with self.subTest(contract=contract):
                self.assertLess(self.snapshot.index(contract), first_copy)

    def test_completion_and_all_post_copy_revalidation_precede_publication(self) -> None:
        sync = self.snapshot.index("gpu_default_stream_synchronize_checked()")
        density_recheck = self.snapshot.index(
            "wel_density_publication_changed_during_snapshot"
        )
        field_recheck = self.snapshot.index(
            "wel_local_field_publication_changed_during_snapshot"
        )
        rkak_recheck = self.snapshot.index(
            "wel_rkak_publication_changed_during_snapshot"
        )
        brin_recheck = self.snapshot.index(
            "wel_brin_publication_changed_during_snapshot"
        )
        first_assignment = self.snapshot.index("h_ro = density_stage(:, 1:2)")
        self.assertLess(sync, density_recheck)
        self.assertLess(density_recheck, field_recheck)
        self.assertLess(field_recheck, rkak_recheck)
        self.assertLess(rkak_recheck, brin_recheck)
        self.assertLess(brin_recheck, first_assignment)

    def test_no_canonical_assignment_occurs_before_all_checked_copies_and_sync(self) -> None:
        first_assignment = self.snapshot.index("h_ro = density_stage(:, 1:2)")
        self.assertLess(
            self.snapshot.rindex("gpu_get_matrix_d2h_checked(", 0, first_assignment),
            self.snapshot.index("gpu_default_stream_synchronize_checked()"),
        )
        for canonical in (
            "h_ro =",
            "h_aka =",
            "h_vn =",
            "h_vp =",
            "h_rk =",
            "h_ak =",
            "h_brin =",
        ):
            with self.subTest(canonical=canonical):
                self.assertGreaterEqual(self.snapshot.index(canonical), first_assignment)

    def test_rkak_host_authority_is_published_after_every_canonical_assignment(self) -> None:
        publish = self.snapshot.index("Call gpu_state_publish_rkak_host_authority(")
        for assignment in (
            "h_ro = density_stage(:, 1:2)",
            "h_aka = density_stage(:, 3:4)",
            "h_dvp = field_stage(:, 22)",
            "h_rk = rk_stage",
            "h_ak = ak_stage",
            "h_brin = brin_stage",
        ):
            with self.subTest(assignment=assignment):
                self.assertLess(self.snapshot.index(assignment), publish)
        self.assertLess(publish, self.snapshot.index("success = .True."))

    def test_optional_brin_requires_the_exact_pointer_bound_token(self) -> None:
        brin_block = self.snapshot.split("If(snapshot_brin) Then", 2)[2].split(
            "End If", 1
        )[0]
        self.assertIn("gpu_state_brin_generation_matches(", brin_block)
        self.assertIn("expected_iteration, &", brin_block)
        self.assertIn("gpu_brin_stage_post_mix_output, d_brin", brin_block)
        self.assertIn("Int(Size(h_brin), C_INT)", brin_block)

    def test_all_fault_boundaries_are_explicit_and_semantically_audited(self) -> None:
        for stage in (
            "wel.host_allocation",
            "wel.density_d2h",
            "wel.field_d2h",
            "wel.rkak_d2h",
            "wel.brin_d2h",
            "wel.async_sync",
        ):
            with self.subTest(stage=stage):
                self.assertIn(stage, self.snapshot)
        for label in (
            "wel.pre_hfbdiag.ro",
            "wel.pre_hfbdiag.aka",
            "wel.pre_hfbdiag.local_field",
            "wel.pre_hfbdiag.rk",
            "wel.pre_hfbdiag.ak",
            "wel.pre_hfbdiag.brin",
        ):
            with self.subTest(label=label):
                self.assertIn(label, self.snapshot)
        self.assertNotIn("gpu_get_matrix_d2h(", self.snapshot)

    def test_solver_snapshot_commits_before_the_pre_diagonalization_write(self) -> None:
        call = self.resu.index("Call gpu_state_snapshot_wel_pre_hfbdiag_to_host(")
        selected = self.resu.index("'selected'", call)
        committed = self.resu.index("'committed'", selected)
        write = self.resu.index("Call inout(2,iexit,filename_binary)", committed)
        self.assertLess(call, selected)
        self.assertLess(selected, committed)
        self.assertLess(committed, write)
        self.assertIn("full_HFB_matrix, brin, Main_State%d_brin", self.resu)
        self.assertIn("finite_range .Or. coulomb_gaussian, rk, ak", self.resu)

    def test_source_default_mirror_none_selection_cannot_silently_continue(self) -> None:
        self.assertIn(
            "get_densit_host_mirror_mode() == densit_host_mirror_none", self.resu
        )
        self.assertIn("Call report_wel_snapshot_error(", self.resu)
        failure = self.resu.index("Call report_wel_snapshot_error(")
        self.assertLess(failure, self.resu.index("Return", failure))
        self.assertIn("'wel_snapshot'", self.reporter)
        self.assertIn("'no_valid_owner'", self.reporter)
        self.assertIn(".False.", self.reporter)
        self.assertIn("ierror_flag = ierror_flag + 1", self.reporter)


if __name__ == "__main__":
    unittest.main()
