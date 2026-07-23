#!/usr/bin/env python3
"""Static contracts for the HFB1033 run-000009 exact field owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
GOGNY = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8")
SOLVER = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8")
UTILITIES = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8")
BRIDGE = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8")
KERNELS = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8")
ABI = (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8")
MAKEFILE = (CODE / "Makefile").read_text(encoding="utf-8")
REGISTRY = json.loads(
    (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(encoding="utf-8")
)
POLICY = json.loads(
    (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
)

ENV_NAME = "HFBTHO_HFB1033_CONSTRAINED_EXACT_FIELD_OWNER"


def fortran_procedure(source: str, name: str, kind: str = "Subroutine") -> str:
    end_kind = "Function" if kind.lower().endswith("function") else kind
    match = re.search(
        rf"(?ims)^\s*{re.escape(kind)}\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+{re.escape(end_kind)}\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing {kind} {name}")
    return match.group(0)


class HFB1033ConstrainedExactFieldOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.gamdel = fortran_procedure(GOGNY, "gamdel_gogny")
        cls.driver_gamdel = fortran_procedure(SOLVER, "gamdel")
        cls.hfbdiag = fortran_procedure(SOLVER, "hfbdiag")
        cls.init = fortran_procedure(
            UTILITIES, "init_hfb1033_constrained_exact_field_owner"
        )
        cls.accessor = fortran_procedure(
            UTILITIES,
            "hfb1033_constrained_exact_field_owner_is_enabled",
            "Logical Function",
        )
        cls.fallback = fortran_procedure(GOGNY, "report_gogny_cpu_fallback")
        cls.recovery = fortran_procedure(GOGNY, "report_gogny_shadow_failure")

    def test_default_off_strict_parser_and_cpu_build_clamp(self) -> None:
        self.assertIn(
            "hfb1033_constrained_exact_field_owner_enabled = .False.", self.init
        )
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", self.init)
        self.assertIn("Call load_gpu_owner_logical_env", self.init)
        self.assertIn(f"'{ENV_NAME}', .False.", self.init)
        self.assertIn("hfbtho_gpu_build_enabled .And.", self.accessor)
        self.assertIn(
            "hfb1033_constrained_exact_field_owner_enabled", self.accessor
        )

    def test_registry_and_policy_are_manual_validation_only(self) -> None:
        entry = REGISTRY["switches"][ENV_NAME]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["owner"], "manual_validation_env")
        self.assertEqual(entry["stage"], "finite_range_field")
        for phrase in (
            "Default-off",
            "run-000009-only",
            "one transaction",
            "AUTO",
            "REQUIRED",
            "field shadow",
            "WEL replay is the sole explicit audited no-op",
            "never be campaign-emitted",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, entry["note"])

        matches = [
            item
            for item in POLICY["patterns"]
            if item["pattern"] == f"^{ENV_NAME}$"
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")
        self.assertEqual(matches[0]["stage"], "finite_range_field")

    def test_exact_scientific_and_scratch_envelope(self) -> None:
        guard = self.gamdel.split(
            "HFB1033 is a validation-only whole-field owner", 1
        )[1].split("Revalidate the optional marker", 1)[0]
        self.assertIn(
            "hfb1033_constrained_exact_field_owner_is_enabled()", self.gamdel
        )
        for token in (
            "finite_range",
            "(.Not. coulomb_gaussian)",
            "(icou == 0)",
            "(Trim(skyrme) == 'D1S')",
            "(n_g == 2)",
            "(n_g_all == 2)",
            "(n00 == 14)",
            "(npr_INI(1) == 86)",
            "(npr_INI(2) == 66)",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. switch_on_temperature)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. DO_FITT)",
            "(iLST == 0)",
            "(iproj_INI == 0)",
            "(iproj == 0)",
            "(PNP_is_on <= 0)",
            "(AMP_is_on <= 0)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. fragment_properties)",
            "(.Not. localization_functions)",
            "(.Not. read_wel_case)",
            "gpu_runtime_policy_allows_gpu()",
        ):
            with self.subTest(token=token):
                self.assertIn(token, guard)

        gogny_deps = MAKEFILE.split("HFBTHO_GOGNY_DEPS =", 1)[1].split(
            "HFBTHO_LOCALIZATION_DEPS", 1
        )[0]
        self.assertIn("$(HFBTHO_PNP_OBJ)", gogny_deps)

    def test_current_or_checked_bootstrap_rkak_and_device_frontier(self) -> None:
        guard = self.gamdel.split(
            "HFB1033 is a validation-only whole-field owner", 1
        )[1].split("Revalidate the optional marker", 1)[0]
        for token in (
            "hfb1033_rkak_resident_valid = gpu_state_rkak_is_ready()",
            "gpu_state_rkak_iteration() == iiter",
            "gpu_state_rkak_rows()",
            "gpu_state_rkak_cols()",
            "(.Not. gpu_state_rkak_is_ready())",
            "gpu_state_rkak_host_authority_matches(iiter, 0_ipr",
            "gpu_state_rkak_host_authority_matches(iiter, 1_ipr",
            "gpu_state_rkak_host_authority_matches(iiter, 2_ipr",
            "hfb1033_rkak_resident_valid .Or. hfb1033_rkak_bootstrap_selected",
            "gpu_state_brin_is_ready()",
            "C_Associated(Main_State%d_brin)",
            "C_Associated(Main_State%d_brout)",
            "hfb1033_rkak_authority_unavailable",
            "hfb1033_rkak_device_storage_unavailable",
            "hfb1033_brin_authority_unavailable",
            "hfb1033_broyden_device_storage_unavailable",
            "hfb1033_resident_frontier_contract_inconsistent",
        ):
            with self.subTest(token=token):
                self.assertIn(token, guard)
        selection = self.gamdel.split("Else If(hfb1033_owner_active) Then", 1)[1]
        selection = selection.split("Else If(gpu_mode_explicitly_off)", 1)[0]
        self.assertIn("hfb1033_checked_host_rkak_bootstrap", selection)
        self.assertIn("phase_name='rkak_bootstrap'", selection)
        self.assertIn("direction_name='H2D'", selection)

    def test_checked_brin_seed_precedes_field_and_pack_transactions(self) -> None:
        seed = self.driver_gamdel.split(
            "HFB1033 consumes the complete resident nonlinear frontier", 1
        )[1].split("constrained_local_field_device_pack_unsafe_active", 1)[0]
        for token in (
            "hfb1033_constrained_exact_field_owner_is_enabled()",
            "(.Not. WoodsSaxon)",
            "(n_g == 2)",
            "(n_g_all == 2)",
            "(n00 == 14)",
            "(numberCons == 1)",
            "(.Not. gpu_state_brin_is_ready())",
            "Call gpu_brin_publish_host_transaction(brin, iiter",
            "gpu_brin_stage_pre_mix_input",
            "hfb1033.pre_field_brin",
            "hfb1033_checked_host_brin_seed",
            "Error Stop 'HFB1033 checked host brin seed failed'",
        ):
            with self.subTest(token=token):
                self.assertIn(token, seed)
        self.assertLess(
            self.driver_gamdel.index("hfb1033.pre_field_brin"),
            self.driver_gamdel.index("Call gamdel_gogny"),
        )

    def test_exact_owner_uses_device_rkak_with_cpu_order_arithmetic(self) -> None:
        selection = self.hfbdiag.split(
            "HFB1033's exact finite-range field is only trajectory-exact", 1
        )[1].split("gpu_scalar_metadata_enabled", 1)[0]
        for token in (
            "hfb1033_constrained_exact_field_owner_is_enabled()",
            "hfb1033_constrained_rkak_cpu_arith_local",
            "finite_range",
            "(.Not. coulomb_gaussian)",
            "(icou == 0)",
            "(Trim(skyrme) == 'D1S')",
            "(n00 == 14)",
            "(npr_INI(1) == 86)",
            "(npr_INI(2) == 66)",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. wel_file_read_attempted)",
        ):
            with self.subTest(token=token):
                self.assertIn(token, selection)

        device_build = self.hfbdiag.split(
            "If (rkak_device_build_enabled_local .And. (.Not. takeover_enabled)) Then",
            1,
        )[1].split("If (hfb513_qp_rkak_trace_active", 1)[0]
        exact_branch = device_build.split(
            "If(hfb509_icoum4_rkak_cpu_arith_local .Or.", 1
        )[1].split("Else", 1)[0]
        self.assertIn("hfb1033_constrained_rkak_cpu_arith_local", exact_branch)
        self.assertIn("gpu_build_rkak_device_column_cpu_arith", exact_branch)

    def test_exact_owner_does_not_use_trajectory_changing_device_broyden(self) -> None:
        selection = self.driver_gamdel.split(
            "! BROYDEN/LINEAR MIXING", 1
        )[1].split(
            "constrained_device_broyden_active =", 1
        )[1].split("constrained_brin_tail_sync_active", 1)[0]
        self.assertIn("(.Not. hfb1033_brin_seed_active)", selection)

    def test_successful_shadow_retires_outer_brout_candidate(self) -> None:
        continuation = self.driver_gamdel.split(
            "A successful HFB1033 shadow deliberately aborts", 1
        )[1].split("! Lagrange parameters", 1)[0]
        for token in (
            "brout_transaction_active",
            "hfb1033_brin_seed_active",
            "(.Not. gogny_fields_device_authoritative)",
            "(.Not. gpu_state_gogny_field_publication_is_current())",
            "Call gpu_state_abort_brout_publication",
            "hfb1033_successful_shadow_host_continuation",
            "brout_transaction_active = .False.",
            "brout_device_owner = .False.",
            "used_cpu_pack_fallback = .True.",
        ):
            with self.subTest(token=token):
                self.assertIn(token, continuation)

    def test_checked_rkak_bootstrap_preserves_matched_host_stage(self) -> None:
        contract = self.gamdel.split(
            "HFB1033 is a validation-only whole-field owner", 1
        )[1].split("Revalidate the optional marker", 1)[0]
        for stage in range(3):
            with self.subTest(stage=stage):
                self.assertIn(
                    f"hfb1033_rkak_host_stage = {stage}_ipr", contract
                )
        bootstrap = self.gamdel.split("Else If(hfb1033_owner_active) Then", 2)[2]
        bootstrap = bootstrap.split("Else", 1)[0]
        self.assertIn("'hfb1033.exact_field_rkak'", bootstrap)
        self.assertIn(
            "producing_stage=hfb1033_rkak_host_stage", bootstrap
        )
        self.assertNotIn("producing_stage=0_ipr", bootstrap)
        postcheck = self.gamdel.split(
            "If(hfb1033_owner_active .And. rkak_transaction_success) Then", 1
        )[1].split("End If", 1)[0]
        for token in (
            "gpu_state_rkak_is_ready()",
            "gpu_state_rkak_iteration() == iiter",
            "gpu_state_rkak_stage() == hfb1033_rkak_host_stage",
            "gpu_state_rkak_rows()",
            "gpu_state_rkak_cols()",
        ):
            with self.subTest(token=token):
                self.assertIn(token, postcheck)

    def test_shadow_is_supported_but_required_shadow_is_rejected(self) -> None:
        contract = self.gamdel.split(
            "HFB1033 is a validation-only whole-field owner", 1
        )[1].split("Revalidate the optional marker", 1)[0]
        guard = contract.split("hfb1033_scratch_envelope =", 1)[1].split(
            "hfb1033_rkak_resident_valid =", 1
        )[0]
        self.assertNotIn("(.Not. gogny_gpu_shadow) .And.", guard)
        self.assertIn(
            "((.Not. gogny_gpu_shadow) .Or. (.Not. gpu_runtime_policy_requires_gpu()))",
            guard,
        )
        selection = self.gamdel.split("Else If(hfb1033_owner_active) Then", 1)[1]
        selection = selection.split("Else If(gpu_mode_explicitly_off)", 1)[0]
        self.assertIn("gogny_field_validation_selected = .True.", selection)
        self.assertIn("gogny_field_shadow_selected = .True.", selection)
        self.assertIn("device_exact_candidate", selection)

    def test_wel_is_explicit_noop_and_other_rejections_never_reach_pack(self) -> None:
        selection = self.gamdel.split("If(hfb1031_force_cpu_diagnostic) Then", 1)[1]
        selection = selection.split("debug_gogny_sums = .False.", 1)[0]
        noop = selection.split("Else If(hfb1033_wel_declared_noop) Then", 1)[1]
        noop = noop.split("Else If(hfb1033_request_rejected)", 1)[0]
        self.assertIn("use_gpu_gogny_path = .False.", noop)
        self.assertIn("'unsupported'", noop)
        self.assertIn("hfb1033_wel_restart_declared_noop", noop)
        self.assertIn("phase_name='producer_selection'", noop)

        rejection = selection.split("Else If(hfb1033_request_rejected) Then", 1)[1]
        rejection = rejection.split("Else If(hfb1033_owner_active)", 1)[0]
        self.assertIn("use_gpu_gogny_path = .False.", rejection)
        self.assertIn("no_valid_owner", rejection)
        self.assertIn("phase_name='owner_rejection'", rejection)
        self.assertIn("Error Stop", rejection)
        self.assertNotIn("report_gogny_cpu_fallback", rejection)
        self.assertLess(
            self.gamdel.index("Else If(hfb1033_request_rejected) Then"),
            self.gamdel.index("gpu_pack_brout_checked"),
        )

    def test_auto_fallback_is_host_certified_and_required_stops(self) -> None:
        self.assertIn("Call ensure_gogny_host_rkak_current", self.fallback)
        self.assertIn(".Not. gpu_runtime_policy_requires_gpu()", self.fallback)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", self.fallback)
        self.assertIn(
            "failure_required = gpu_runtime_policy_requires_gpu()", self.recovery
        )
        self.assertIn("If(host_valid .And. (.Not. failure_required))", self.recovery)
        self.assertIn("terminal_phase_name", self.recovery)
        unwind = self.gamdel.split("8998 Continue", 1)[1].split(
            "#endif", 1
        )[0]
        self.assertIn("If(hfb1033_owner_active) Then", unwind)
        self.assertIn("terminal_phase_name='owner_rejection'", unwind)

    def test_phase1_phase2_pack_and_publication_are_one_transaction(self) -> None:
        self.assertIn("hfb1033_competing_partial_field_owner", self.gamdel)
        self.assertIn("gpu_launch_gogny_kernel", self.gamdel)
        self.assertIn("If(gogny_launch_status /= 1_C_Int) Then", self.gamdel)
        self.assertIn("hfb1033_phase1_phase2_owner_rejected", self.gamdel)
        self.assertIn("gpu_pack_brout_checked", self.gamdel)
        self.assertIn("If(gogny_pack_status /= 1_C_Int) Then", self.gamdel)
        self.assertIn("hfb1033_exact_brout_pack_rejected", self.gamdel)
        self.assertIn("gpu_default_stream_synchronize_checked()", self.gamdel)
        self.assertIn("gpu_state_commit_gogny_field_publication", self.gamdel)
        self.assertIn("gpu_state_gogny_field_publication_is_current()", self.gamdel)
        commit_reason = "hfb1033_phase1_phase2_pack_transaction_committed"
        self.assertIn(commit_reason, self.gamdel)
        launch = self.gamdel.index("gpu_launch_gogny_kernel", self.gamdel.index("! 3. Launch Kernel"))
        pack = self.gamdel.index("gpu_pack_brout_checked", launch)
        commit = self.gamdel.index("Call gpu_state_commit_gogny_field_publication", pack)
        self.assertLess(launch, pack)
        self.assertLess(pack, commit)
        self.assertLess(commit, self.gamdel.index(commit_reason, commit))

    def test_fortran_explicitly_authorizes_both_exact_cuda_stages(self) -> None:
        launch = fortran_procedure(BRIDGE, "gpu_launch_gogny_kernel")
        pack = fortran_procedure(
            BRIDGE, "gpu_pack_brout_checked", "Integer(C_Int) Function"
        )
        reset = fortran_procedure(
            BRIDGE,
            "gpu_hfb1033_exact_field_transaction_reset_checked",
            "Integer(C_Int) Function",
        )
        self.assertIn("hfb1033_owner_active", launch)
        self.assertIn("hfb1033_owner_active", pack)
        self.assertIn("hfb1033_owner_iteration", pack)
        self.assertIn(
            "Bind(C, Name=\"gpu_hfb1033_exact_field_transaction_reset_checked\")",
            reset,
        )
        for binding in (
            "gpu_launch_gogny_kernel",
            "gpu_pack_brout_checked",
            "gpu_hfb1033_exact_field_transaction_reset_checked",
        ):
            with self.subTest(binding=binding):
                self.assertIn(binding, ABI)

        launch_call = self.gamdel.split("Call gpu_launch_gogny_kernel", 1)[1]
        launch_call = launch_call.split("If(hfb1023_owner_status", 1)[0]
        pack_call = self.gamdel.split("gogny_pack_status = gpu_pack_brout_checked", 1)[1]
        pack_call = pack_call.split("If(gogny_pack_status", 1)[0]
        authorization = "Merge(1_C_Int, 0_C_Int, hfb1033_owner_active)"
        self.assertIn(authorization, launch_call)
        self.assertIn(authorization, pack_call)
        self.assertIn("Int(iiter,C_Int)", pack_call)

    def test_exact_cuda_field_batches_all_axial_pairs_in_two_launches(self) -> None:
        for token in (
            "d_hfb1034_batched_zrho_cached",
            "ensure_hfb1034_batched_zrho",
            "free_hfb1034_batched_zrho",
            "hfb1034.batched_phase1_launch",
            "hfb1034.batched_phase2_launch",
            "hfb1033_owner_expected_launches = 1ULL",
            "phase1=batched_exact_rn_output_owner",
            "phase2=batched_exact_rn_term_owner",
            "workspace_bytes=%zu",
        ):
            with self.subTest(token=token):
                self.assertIn(token, KERNELS)

        serial_region = KERNELS.split(
            "gogny_serial_completion_latch serial_completion", 1
        )[1]
        launch_region = serial_region.split(
            "if (request_hfb1033_exact_field) {", 1
        )[1].split("} else {", 1)[0]
        self.assertIn(
            "dim3 grid_p1_exact(\n"
            "            (unsigned int)((hfb1034_pair_points + 127LL) / 128LL),\n"
            "            (unsigned int)n_z_pairs, 1);",
            launch_region,
        )
        self.assertEqual(
            launch_region.count(
                "k_hfb1033_phase1_zrho_exact_owner<<<"
            ),
            1,
        )
        self.assertEqual(
            launch_region.count(
                "k_hfb1033_phase2_gamma_exact_owner<<<"
            ),
            1,
        )

    def test_in_place_exact_pack_failure_revokes_and_fails_closed(self) -> None:
        unwind = self.gamdel.split("8998 Continue", 1)[1].split("#endif", 1)[0]
        exact = unwind.split("If(hfb1033_cuda_transaction_started) Then", 1)[1]
        exact = exact.split("If(gogny_shadow_failure_pending) Then", 1)[0]
        self.assertIn("gpu_state_abort_gogny_field_publication", exact)
        self.assertIn(
            "gpu_hfb1033_exact_field_transaction_reset_checked()", exact
        )
        self.assertIn("If(hfb1033_reset_status /= 1_C_Int) Then", exact)
        self.assertIn("hfb1033_pending_transaction_reset_failed", exact)
        self.assertIn("'_device_transaction_revoked'", exact)
        self.assertIn("Error Stop", exact)
        self.assertNotIn("report_gogny_shadow_failure", exact)

        selection = self.gamdel.index("hfb1033_cuda_transaction_started = .True.")
        launch = self.gamdel.index("Call gpu_launch_gogny_kernel", selection)
        pack = self.gamdel.index("gpu_pack_brout_checked", launch)
        shadow_success = self.gamdel.index(
            "If(hfb1033_owner_active) hfb1033_cuda_transaction_started = .False.",
            pack,
        )
        postcommit_success = self.gamdel.index(
            "If(hfb1033_owner_active) hfb1033_cuda_transaction_started = .False.",
            shadow_success + 1,
        )
        self.assertLess(selection, launch)
        self.assertLess(launch, pack)
        self.assertLess(pack, shadow_success)
        self.assertLess(shadow_success, postcommit_success)

    def test_structured_selection_mapping_commit_and_rejection(self) -> None:
        for token in (
            "hfb1033_phase1_phase2_pack_transaction",
            "phase_name='producer_selection'",
            "device_exact_candidate",
            "'mapped'",
            "phase_name='producer_transaction'",
            "device_exact",
            "'committed'",
            "phase_name='producer_commit'",
            "phase_name='owner_rejection'",
            "no_valid_owner",
        ):
            with self.subTest(token=token):
                self.assertIn(token, self.gamdel)


if __name__ == "__main__":
    unittest.main()
