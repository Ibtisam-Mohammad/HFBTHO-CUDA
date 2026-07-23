#!/usr/bin/env python3
"""Focused contracts for the checked HFB1030 run-000015/000016 pack owner."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)
STATE = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text(
    encoding="utf-8", errors="strict"
)
UTILITIES = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text(
    encoding="utf-8", errors="strict"
)


def owner_slice() -> str:
    start = "! HFB1030 is the first pure-Skyrme consumer"
    end = "! Source-promoted D1S field-pack envelope."
    if start not in SOLVER or end not in SOLVER:
        raise AssertionError("missing bounded HFB1030 solver integration")
    return SOLVER.split(start, 1)[1].split(end, 1)[0]


class HFB1030SkyrmePackOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.owner = owner_slice()

    def test_switch_is_guarded_source_default_with_explicit_opt_out(self) -> None:
        init = UTILITIES.split(
            "Subroutine init_hfb1030_skyrme_pack_gpu()", 1
        )[1].split("End Subroutine init_hfb1030_skyrme_pack_gpu", 1)[0]
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertRegex(
            init,
            r"'HFBTHO_HFB1030_SKYRME_PACK_GPU',\s*\.True\.",
        )
        explicit = UTILITIES.split(
            "Logical Function hfb1030_skyrme_pack_gpu_is_explicit()", 1
        )[1].split(
            "End Function hfb1030_skyrme_pack_gpu_is_explicit", 1
        )[0]
        self.assertIn("hfb1030_skyrme_pack_gpu_explicit", explicit)

    def test_exact_run15_envelope_and_companion_owner(self) -> None:
        for token in (
            "hfb1030_skyrme_pack_gpu_is_enabled()",
            "hfb1027_pairing_regularization_densit_gpu_is_enabled()",
            "(n00 == 20)",
            "(npr_INI(1) == 70)",
            "(npr_INI(2) == 50)",
            "(Trim(skyrme) == 'SLY4')",
            "(.Not. finite_range)",
            "(.Not. coulomb_gaussian)",
            "(icou == 2)",
            "pairing_regularization",
            "(use_TMR_pairing == 0)",
            "(.Not. switch_on_temperature)",
            "(numberCons == 0)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. canonical_wavefunctions)",
            "(.Not. DO_FITT)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "(kindhfb == 1)",
            "(debug_solver < 2)",
            "basis_HFODD",
            "Parity",
            "(nstate == 1771)",
            "(ngh == 40)",
            "(ngl == 40)",
            "(nleg == 80)",
            "(.Not. wel_file_read_attempted)",
            "(.Not. WoodsSaxon)",
            "Trim(gogny_last_field_source_label) == 'host_field_cpu_loop'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.owner)

        # `basis` is local to expect() and cannot be imported from HFBTHO in
        # gamdel().  The owner excludes THO/projection work through the live
        # projection_like_runtime predicate instead.
        gamdel_prefix = SOLVER.split(
            "Subroutine gamdel(WoodsSaxon,DoMixing,force_cpu_diagnostic)", 1
        )[1].split("! HFB1030 is the first pure-Skyrme consumer", 1)[0]
        self.assertIn(
            "projection_like_runtime = (iLST /= 0)",
            gamdel_prefix,
        )
        gamdel_use_hfbtho = gamdel_prefix.split("Use HFBTHO, Only :", 1)[1].split(
            "Use, Intrinsic :: IEEE_ARITHMETIC", 1
        )[0]
        self.assertNotRegex(gamdel_use_hfbtho, r"\bbasis\b")

    def test_exact_run16_envelope_and_checked_ln_rkak_dependency(self) -> None:
        for token in (
            "hfb1035_lipkin_nogami_densit_gpu_is_enabled()",
            "hfb1030_run16_base_envelope",
            "(npr_INI(1) == 82)",
            "(npr_INI(2) == 50)",
            "(Trim(skyrme) == 'UNE1')",
            "(.Not. pairing_regularization)",
            "((numberCons == 1) .And. (multLambda(1) == 2))",
            "(kindhfb < 0)",
            "(.Not. basis_HFODD)",
            "(nstate == 500)",
            "All(Shape(rk, Kind=ipr) == Shape(ak, Kind=ipr))",
            "All(IEEE_Is_Finite(rk))",
            "All(IEEE_Is_Finite(ak))",
            "gpu_rkak_ensure_storage_capacity",
            "gpu_state_sync_rkak_host_to_device",
            "'hfb1030.ln_pack_rkak'",
            "gpu_state_rkak_is_ready()",
            "gpu_state_rkak_iteration() == iiter",
            "gpu_state_rkak_stage() == gpu_rkak_stage_iteration",
            "'hfb1030_ln_rkak_storage_failed'",
            "'hfb1030_ln_rkak_publication_failed'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.owner)

    def test_wel_and_woods_saxon_are_declared_hybrid_not_fallbacks(self) -> None:
        selection = self.owner.split("If(hfb1030_owner_active) Then", 1)[0]
        hybrid_selection = selection.split(
            "! Prove the complete CPU fallback tuple", 1
        )[0]
        self.assertIn("hfb1030_wel_restart_declared_hybrid", selection)
        self.assertIn("hfb1030_initial_woods_saxon_declared_hybrid", selection)
        self.assertEqual(
            hybrid_selection.count("gpu_runtime_policy_report_hybrid_control('field_pack'"),
            2,
        )
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback", hybrid_selection)

    def test_explicit_request_is_separate_from_companion_eligibility(self) -> None:
        request = self.owner.split("hfb1030_requested =", 1)[1].split(
            "hfb1030_companion_eligible =", 1
        )[0]
        self.assertIn("hfb1030_skyrme_pack_gpu_is_enabled()", request)
        self.assertIn("gpu_runtime_policy_allows_gpu()", request)
        self.assertIn("(.Not. hfb1030_skyrme_pack_runtime_disabled)", request)
        self.assertNotIn(
            "hfb1027_pairing_regularization_densit_gpu_is_enabled()", request
        )

        companion = self.owner.split("hfb1030_companion_eligible =", 1)[1].split(
            "hfb1030_run15_base_envelope =", 1
        )[0]
        self.assertIn(
            "hfb1027_pairing_regularization_densit_gpu_is_enabled()", companion
        )
        self.assertIn(
            "hfb1035_lipkin_nogami_densit_gpu_is_enabled()", companion
        )
        self.assertIn("hfb1030_run15_base_envelope .And.", companion)
        self.assertIn("hfb1030_run16_base_envelope .And.", companion)
        self.assertIn(
            "(hfb1030_companion_eligible .Or. hfb1030_explicit_request)",
            self.owner,
        )
        for token in (
            "hfb1030_lipkin_nogami_companion_default_off_declared_noop",
            "gpu_runtime_audit_stage_event('field_pack'",
            "phase_name='skyrme_host_field_device_pack'",
            "'host'",
            "'unsupported'",
        ):
            self.assertIn(token, self.owner)
        owner = self.owner.split("hfb1030_owner_active =", 1)[1].split(
            "If(hfb1030_requested", 1
        )[0]
        self.assertIn("hfb1030_requested", owner)
        self.assertIn("hfb1030_companion_eligible", owner)

    def test_missing_companion_is_structured_and_fail_closed(self) -> None:
        reason = "'hfb1030_density_companion_unavailable'"
        reason_position = self.owner.index(reason)
        gate_start = self.owner.rfind("If(hfb1030_requested", 0, reason_position)
        gate_end = self.owner.index("If(hfb1030_owner_active) Then", reason_position)
        gate = self.owner[gate_start:gate_end]

        for token in (
            "hfb1030_scientific_envelope",
            "(.Not. WoodsSaxon)",
            "(.Not. hfb1030_companion_eligible)",
            "gpu_runtime_policy_report_stage_fallback('field_pack'",
            "Merge('cpu_field_pack', 'no_valid_owner', hfb1030_host_tuple_valid)",
            "0_i8, hfb1030_host_tuple_valid",
            reason,
            "phase_name='skyrme_host_field_device_pack'",
            "If(hfb1030_fallback_must_stop) Then",
            "Call gpu_state_mark_local_field_dirty()",
            "Call gpu_state_mark_brout_dirty()",
            "used_cpu_pack_fallback = .True.",
            "Goto 7779",
        ):
            with self.subTest(token=token):
                self.assertIn(token, gate)
        self.assertLess(gate.index("Return"), gate.index("used_cpu_pack_fallback = .True."))
        self.assertLess(
            self.owner.index("! Prove the complete CPU fallback tuple"), gate_start
        )
        self.assertNotIn("hfb1030_skyrme_pack_runtime_disabled = .True.", gate)

        policy = re.search(
            r"(?ims)^\s*Subroutine\s+gpu_runtime_policy_report_stage_fallback\b.*?"
            r"^\s*End\s+Subroutine\s+gpu_runtime_policy_report_stage_fallback\b",
            UTILITIES,
        )
        self.assertIsNotNone(policy)
        self.assertIn(
            "must_stop = (.Not. host_state_valid) .Or. gpu_runtime_policy_requires_gpu()",
            policy.group(0),
        )

    def test_density_and_local_field_are_one_checked_dependency_chain(self) -> None:
        sequence = (
            "gpu_state_acquire_density_publication",
            "gpu_state_begin_local_field_publication",
            "gpu_state_sync_field_arrays",
            "gpu_state_commit_local_field_publication",
            "gpu_state_local_field_publication_is_current",
            "gpu_state_ensure_pack_geometry",
            "gpu_state_ensure_pack_basis_metadata",
        )
        positions = [self.owner.index(token) for token in sequence]
        self.assertEqual(positions, sorted(positions))
        for token in (
            "hfb1030_density_generation",
            "hfb1030_qp_generation",
            "hfb1030_qp_lineage",
            "hfb1030_qp_stage",
            "gpu_state_local_field_generation() == hfb1030_field_generation",
            "gpu_state_local_field_lineage() == hfb1030_field_lineage",
        ):
            self.assertIn(token, self.owner)

        sync_call = self.owner.split("Call gpu_state_sync_field_arrays", 1)[1].split(
            "success=hfb1030_field_sync_success", 1
        )[0]
        for field in (
            "vn",
            "vp",
            "dvn",
            "dvp",
            "vrn",
            "vrp",
            "vzn",
            "vzp",
            "vdn",
            "vdp",
            "vsn",
            "vsp",
            "vhbn",
            "vhbp",
            "vSZFIn",
            "vSFIZn",
            "vSRFIn",
            "vSFIRn",
            "vSZFIp",
            "vSFIZp",
            "vSRFIp",
            "vSFIRp",
        ):
            with self.subTest(field=field):
                self.assertRegex(sync_call, rf"\b{re.escape(field)}\b")

    def test_complete_host_fallback_proof_requires_finite_geometry(self) -> None:
        proof = self.owner.split(
            "! Prove the complete CPU fallback tuple", 1
        )[1].split("If(.Not. hfb1030_host_tuple_valid) Then", 1)[0]
        for geometry in (
            "y_opt",
            "QHLA_opt",
            "FI1R_opt",
            "FI1Z_opt",
            "FI2D_opt",
        ):
            with self.subTest(geometry=geometry):
                self.assertIn(
                    f"All(IEEE_Is_Finite({geometry}))",
                    proof,
                )
        self.assertLess(
            self.owner.index("All(IEEE_Is_Finite(y_opt))"),
            self.owner.index("gpu_state_acquire_density_publication"),
        )

    def test_pack_uses_independent_basis_metadata_and_checked_boundaries(self) -> None:
        launch = self.owner.split(
            "hfb1030_pack_status = gpu_launch_pack_skyrme_checked", 1
        )[1].split("If(hfb1030_pack_status /= 1_C_Int)", 1)[0]
        for pointer in (
            "d_pack_id_persist",
            "d_pack_ia_persist",
            "d_pack_ns_persist",
            "d_pack_allibro_persist",
        ):
            self.assertIn(pointer, launch)
        for forbidden in (
            "Main_State%d_id",
            "Main_State%d_ia",
            "Main_State%d_ns",
            "Main_State%d_allibro",
        ):
            self.assertNotIn(forbidden, launch)
        self.assertIn("Main_State%d_rk", launch)
        self.assertIn("Main_State%d_brout", launch)
        for token in (
            "gpu_transaction_fault_launch_async_if_requested",
            "gpu_default_stream_synchronize_checked()",
            "gpu_get_matrix_d2h_checked",
            "'hfb1030.skyrme_host_field_device_pack.brout'",
            "failure_reason='hfb1030_checked_brout_d2h_failed'",
        ):
            self.assertIn(token, self.owner)

    def test_every_token_is_reacquired_before_host_publication(self) -> None:
        publication = self.owner.index("brout(1:nhhdim4) = hfb1030_brout_candidate")
        second_density = self.owner.rindex("gpu_state_acquire_density_publication")
        second_field = self.owner.rindex("gpu_state_local_field_publication_is_current")
        second_geometry = self.owner.rindex("gpu_state_pack_geometry_generation_matches")
        second_basis = self.owner.rindex("gpu_state_pack_basis_generation_matches")
        finite = self.owner.index(
            "All(IEEE_Is_Finite(hfb1030_brout_candidate))"
        )
        for position in (
            second_density,
            second_field,
            second_geometry,
            second_basis,
            finite,
        ):
            self.assertLess(position, publication)
        self.assertEqual(
            self.owner.count("brout(1:nhhdim4) = hfb1030_brout_candidate"), 1
        )
        self.assertNotIn("gpu_state_begin_brout_publication", self.owner)
        self.assertNotIn("gpu_state_commit_brout_publication", self.owner)

    def test_success_keeps_downstream_host_frontier_and_audits_owner(self) -> None:
        success = self.owner.split(
            "brout(1:nhhdim4) = hfb1030_brout_candidate", 1
        )[1].split("7750      Continue", 1)[0]
        for token in (
            "fields_synced_for_pack = .True.",
            "hfb1030_downstream_host_frontier = .True.",
            "brout_device_owner = .False.",
            "gpu_runtime_audit_stage_event('field_pack'",
            "'device'",
            "'committed'",
            "phase_name='skyrme_host_field_device_pack'",
            "lineage=hfb1030_field_lineage",
            "'[HFB1030_SKYRME_PACK_GPU]'",
            "Goto 7778",
        ):
            self.assertIn(token, success)
        self.assertNotIn("used_cpu_pack_fallback = .True.", success)
        self.assertEqual(
            success.count("gpu_runtime_audit_stage_event('field_pack'"), 1
        )
        self.assertEqual(
            self.owner.count("gpu_runtime_audit_stage_event('field_pack'"), 2
        )
        self.assertEqual(
            self.owner.count("gpu_runtime_policy_report_stage_fallback('field_pack'"),
            2,
        )

    def test_run15_success_reaches_cpu_broyden_without_small_pack_h2d(self) -> None:
        # HFB1030 intentionally publishes the packed vector on the host.  The
        # legacy host-pack mirror is restricted to small bases, so n00=20 must
        # bypass it and enter the explicit pure-Skyrme CPU-Broyden frontier.
        mirror = SOLVER.split(
            "If(used_cpu_pack_fallback .And. (.Not. finite_range)", 1
        )[1].split("#endif", 1)[0]
        self.assertIn("(n00 <= 12)", mirror)
        self.assertIn("'gamdel.brout_cpu_fallback'", mirror)

        broyden = SOLVER.split(
            "If((.Not. finite_range) .And. &", 1
        )[1].split("brin_transaction_size_i8 =", 1)[0]
        self.assertIn(
            "(used_cpu_pack_fallback .Or. hfb1030_downstream_host_frontier)",
            broyden,
        )
        self.assertEqual(broyden.count("Call broyden_min("), 2)
        self.assertIn("Call gpu_state_mark_brin_dirty()", broyden)
        self.assertIn("goto 7780", broyden)

        success = self.owner.split(
            "brout(1:nhhdim4) = hfb1030_brout_candidate", 1
        )[1].split("7750      Continue", 1)[0]
        self.assertLess(
            success.index("hfb1030_downstream_host_frontier = .True."),
            success.index("Goto 7778"),
        )
        no_mixing_device_copy = SOLVER.split(
            "Else If((.Not. DoMixing) .And. (.Not. used_cpu_pack_fallback)", 1
        )[1].split("Call gpu_brout_copy_to_host_transaction", 1)[0]
        self.assertIn("(.Not. hfb1030_downstream_host_frontier)", no_mixing_device_copy)
        self.assertLess(
            SOLVER.index("Goto 7778", SOLVER.index("! HFB1030 is the first")),
            SOLVER.index("! Source-promoted D1S field-pack envelope."),
        )

    def test_success_telemetry_distinguishes_pack_owner_from_cpu_frontier(self) -> None:
        declarations = SOLVER.split(
            "Subroutine gamdel(WoodsSaxon,DoMixing,force_cpu_diagnostic)", 1
        )[1].split("If(neck_constraints) Call QNFIND()", 1)[0]
        self.assertIn("Logical :: hfb1030_downstream_host_frontier", declarations)
        initialization = SOLVER.split("If(neck_constraints) Call QNFIND()", 1)[1].split(
            "fields_synced_for_pack = .False.", 1
        )[0]
        self.assertIn("used_cpu_pack_fallback = .False.", initialization)
        self.assertIn("hfb1030_downstream_host_frontier = .False.", initialization)

        residency = SOLVER.split("'gamdel_iter=', iiter", 1)[1].split(
            "Call Flush(6)", 1
        )[0]
        self.assertIn(
            "'pack_fallback=', Trim(Merge('yes', 'no ', used_cpu_pack_fallback))",
            residency,
        )
        self.assertIn("(.Not. hfb1030_downstream_host_frontier)", residency)

    def test_failure_revokes_publications_latches_and_fails_closed(self) -> None:
        failure = self.owner.split("7750      Continue", 1)[1]
        for token in (
            "gpu_state_abort_local_field_publication",
            "gpu_state_mark_local_field_dirty()",
            "gpu_state_mark_brout_dirty()",
            "hfb1030_skyrme_pack_runtime_disabled = .True.",
            "gpu_runtime_policy_report_stage_fallback('field_pack'",
            "phase_name='skyrme_host_field_device_pack'",
            "If(hfb1030_fallback_must_stop) Then",
            "Return",
            "Goto 7779",
        ):
            self.assertIn(token, failure)
        self.assertLess(failure.index("Return"), failure.index("Goto 7779"))

    def test_state_apis_and_dedicated_metadata_pointers_exist(self) -> None:
        for token in (
            "Subroutine gpu_state_acquire_density_publication",
            "Subroutine gpu_state_ensure_pack_basis_metadata",
            "Logical Function gpu_state_pack_basis_generation_matches",
            "d_pack_id_persist",
            "d_pack_ia_persist",
            "d_pack_ns_persist",
            "d_pack_allibro_persist",
        ):
            self.assertIn(token, STATE)


if __name__ == "__main__":
    unittest.main()
