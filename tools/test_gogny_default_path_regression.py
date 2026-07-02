#!/usr/bin/env python3
"""CI-style regression checks for default-safe Gogny campaign planning."""

from __future__ import annotations

import csv
import json
import unittest
from pathlib import Path

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"

PROMOTED_ICOUP2_EVIDENCE = {
    "cr50_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_cr50_icou_p2_stable_default_cpu_gate.tsv",
    "ca48_d1s_n08_icou_p2": ROOT / "metadata" / "hfb302_ca48_icou_p2_stable_default_cpu_gate.tsv",
    "ni56_d1s_n08_icou_p2": ROOT / "metadata" / "hfb303_ni56_icou_p2_stable_default_cpu_gate.tsv",
}
PROMOTED_LARGE_D1S_EVIDENCE = {
    "zr100_n20_gogny_nocoul": ROOT / "metadata" / "hfb268_zr100_repeated_timing_promotion_gate.tsv",
    "sn120_n20_gogny_data": ROOT / "metadata" / "hfb273_sn120_current_head_repeat2_promotion_gate.tsv",
}
PROMOTED_DEFAULT_EVIDENCE = PROMOTED_ICOUP2_EVIDENCE | PROMOTED_LARGE_D1S_EVIDENCE
CONSTRAINED_D1S_FIELD_GATE = ROOT / "metadata" / "phase4e_dy152_constrained_gpu_field_repeat2_gate.tsv"
CONSTRAINED_D1S_BROYDEN_EVIDENCE = ROOT / "metadata" / "phase4e_constrained_device_broyden_20260701.json"
CONSTRAINED_D1S_RKAK_PUBLISH_EVIDENCE = ROOT / "metadata" / "phase4e_constrained_rkak_publish_20260701.json"
CONSTRAINED_D1S_FINAL_RKAK_PUBLISH_EVIDENCE = ROOT / "metadata" / "phase4e_constrained_final_rkak_publish_20260701.json"
CONSTRAINED_D1S_ZERO_TEMP_FT_SKIP_EVIDENCE = ROOT / "metadata" / "phase4e_constrained_zero_temp_ft_skip_20260701.json"
CONSTRAINED_D1S_LAGRANGE_RESULT_BATCH_EVIDENCE = (
    ROOT / "metadata" / "phase4e_constrained_lagrange_result_batch_20260701.json"
)
CONSTRAINED_D1S_SKIP_ITER_J_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4e_constrained_skip_iter_j_rejection_20260701.json"
)
CONSTRAINED_D1S_ALAMBDA_PACKET_BATCH_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4e_constrained_alambda_packet_batch_rejection_20260701.json"
)
CONSTRAINED_D1S_NOEMIN_ALAMBDA_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4e_constrained_noemin_alambda_rejection_20260701.json"
)
CONSTRAINED_D1S_DENSITY_BOUNDARY_AUDIT_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_density_boundary_audit_20260701.json"
)
CONSTRAINED_D1S_DENSIT_QP_BRIDGE_EVIDENCE = (
    ROOT / "metadata" / "phase4e_constrained_densit_qp_bridge_20260702.json"
)
CONSTRAINED_D1S_LOCAL_DENSITY_MIRROR_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_local_density_mirror_20260701.json"
)
CONSTRAINED_D1S_DENSITY_KINETIC_PACKET_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_density_kinetic_packet_20260701.json"
)
CONSTRAINED_D1S_FINITE_RANGE_JX_PACKET_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_finite_range_jx_packet_20260701.json"
)
CONSTRAINED_D1S_INITIAL_RKAK_BOOTSTRAP_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_initial_rkak_bootstrap_20260702.json"
)
CONSTRAINED_D1S_FINAL_NO_MIXING_BRIN_D2D_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_final_no_mixing_brin_d2d_rejection_20260702.json"
)
CONSTRAINED_D1S_RO_ONLY_SPIN_DEVICE_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_ro_only_spin_device_rejection_20260702.json"
)
CONSTRAINED_D1S_LOCAL_FIELD_SHADOW_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_local_field_shadow_20260702.json"
)
CONSTRAINED_D1S_CENTRAL_FIELD_CORRECTION_SHADOW_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_central_field_correction_shadow_20260702.json"
)
CONSTRAINED_D1S_LOCAL_FIELD_OWNER_REPAIR_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_local_field_owner_repair_20260702.json"
)
CONSTRAINED_D1S_QUADRUPOLE_CORRECTION_DEVICE_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_quadrupole_correction_device_20260702.json"
)
CONSTRAINED_D1S_FINITE_RANGE_JX_CSR_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_finite_range_jx_csr_20260702.json"
)
CONSTRAINED_D1S_HFBDIAG_POOL_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_hfbdiag_pool_rejection_20260702.json"
)
CONSTRAINED_D1S_BROYDEN_DEVICE_GAMMA_REJECTION_EVIDENCE = (
    ROOT / "metadata" / "phase4f_constrained_broyden_device_gamma_rejection_20260701.json"
)
CPU_ORACLE_QUICK_EVIDENCE = ROOT / "metadata" / "phase4_oracle_quick_cpu_gpu_cpu_mode_20260701.json"
PROJECTION_OPENMP_EVIDENCE = ROOT / "metadata" / "phase4f_projection_openmp_validation_20260701.json"
FORCE_FAMILY_FALLBACK_OPTOUT_EVIDENCE = (
    ROOT / "metadata" / "phase4f_force_family_fallback_planner_optout_20260701.json"
)


class GognyDefaultPathRegressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.cases = {case.name: case for case in gogny_truth_set.load_cases(MANIFEST)}
        cls.catalog = gogny_truth_set.load_reference_catalog(CATALOG)
        cls.plans = {
            name: gogny_truth_set.resolve_campaign_plan(case, "stable-core", cls.catalog)
            for name, case in cls.cases.items()
        }

    def read_gate_row(self, path: Path) -> dict[str, str]:
        with path.open(newline="") as handle:
            rows = list(csv.DictReader(handle, delimiter="\t"))
        self.assertEqual(len(rows), 1, path)
        return rows[0]

    def test_only_checked_promoted_defaults_exist_in_stable_core_manifest(self) -> None:
        promoted = {
            name
            for name, plan in self.plans.items()
            if plan.support_tier.startswith("promoted-default-gpu")
        }
        self.assertEqual(promoted, set(PROMOTED_DEFAULT_EVIDENCE))

    def test_unpromoted_force_family_plans_cannot_silently_enter_hfb755_default_chain(self) -> None:
        with FORCE_FAMILY_FALLBACK_OPTOUT_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["status"], "accepted-planner-guardrail")
        self.assertEqual(
            evidence["fix"]["planner_env"]["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"],
            "0",
        )
        for name in ("cr50_d1_n08_nocoul", "cr50_d1p_n08_nocoul", "cr50_d1n_n08_nocoul"):
            with self.subTest(case=name):
                plan = self.plans[name]
                env = dict(plan.extra_env)
                self.assertEqual(plan.mode, "gpu-audit")
                self.assertEqual(plan.capability_class, "unpromoted-gogny-force-family")
                self.assertEqual(plan.support_tier, "unpromoted-runtime-fallback")
                self.assertTrue(plan.fallback_expected)
                self.assertEqual(env["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"], "0")
                self.assertIn("CPU-owned force-family path", plan.note)

    def test_promoted_icou2_defaults_use_exact_guarded_device_chain(self) -> None:
        for name in PROMOTED_ICOUP2_EVIDENCE:
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.mode, "gpu-audit")
                self.assertEqual(plan.capability_class, "coulomb-substitution-icou2-final-expect")
                self.assertEqual(plan.support_tier, "promoted-default-gpu-with-branch-limits")
                self.assertFalse(plan.fallback_expected)
                self.assertTrue(plan.compare_rows)
                self.assertIsNotNone(plan.reference_root)
                self.assertEqual(tuple(plan.extra_env), ())
                self.assertIn("source-default", plan.note)
                self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_SELECT", dict(plan.extra_env))

    def test_promoted_large_d1s_defaults_use_exact_guarded_device_chain(self) -> None:
        expected_env = tuple(gogny_truth_set.LARGE_D1S_PROMOTED_ENV)
        for name in PROMOTED_LARGE_D1S_EVIDENCE:
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
                self.assertEqual(plan.capability_class, "large-even-even-fast-eligible")
                self.assertEqual(plan.support_tier, "promoted-default-gpu-with-large-branch-limits")
                self.assertFalse(plan.fallback_expected)
                self.assertTrue(plan.compare_rows)
                self.assertIsNotNone(plan.reference_root)
                self.assertEqual(tuple(plan.extra_env), expected_env)
                self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", dict(plan.extra_env))
                self.assertIn("HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED", dict(plan.extra_env))
                self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK", dict(plan.extra_env))
                self.assertNotIn("HFBTHO_GOGNY_LARGE_MIRROR_NONE_UNSTABLE_OK", dict(plan.extra_env))

    def test_promoted_defaults_have_repeat_promotion_gate_evidence(self) -> None:
        for name, gate_path in PROMOTED_DEFAULT_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertEqual(row["case"], name)
                self.assertEqual(row["decision"], "promote")
                self.assertEqual(row["capability_gate"], "pass")
                self.assertEqual(row["physics_gate"], "pass")
                self.assertEqual(row["residency_gate"], "pass")
                self.assertEqual(row["performance_gate"], "pass")
                self.assertEqual(row["telemetry_gate"], "pass")
                self.assertEqual(row["reference_gate"], "pass")
                self.assertEqual(row["direct_rows_status"], "0")
                self.assertGreaterEqual(int(row["candidate_run_count"]), 2)
                self.assertGreater(float(row["speedup"]), 1.0)
                self.assertLessEqual(abs(float(row["final_observable_diff"])), 5.0e-6)
                self.assertLessEqual(abs(float(row["component_energy_diff"])), 5.0e-6)

    def test_promoted_large_defaults_have_large_transfer_gate(self) -> None:
        for name, gate_path in PROMOTED_LARGE_D1S_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertEqual(row["case"], name)
                self.assertEqual(row["decision"], "promote")
                self.assertGreaterEqual(int(row["candidate_run_count"]), 2)
                self.assertGreater(float(row["speedup"]), 1.0)
                self.assertLessEqual(float(row["candidate_transfer_mib"]), 6.000)
                self.assertEqual(row["direct_rows_status"], "0")

    def test_promoted_icou2_defaults_keep_small_transfer_gate(self) -> None:
        for name, gate_path in PROMOTED_ICOUP2_EVIDENCE.items():
            with self.subTest(case=name):
                row = self.read_gate_row(gate_path)
                self.assertLessEqual(float(row["candidate_transfer_mib"]), 0.350)

    def test_every_stable_core_case_has_existing_reference_root(self) -> None:
        if not (ROOT / "audit_runs").exists():
            with CPU_ORACLE_QUICK_EVIDENCE.open() as handle:
                evidence = json.load(handle)
            self.assertFalse(evidence["reference_roots_available_in_checkout"])
            self.skipTest("historical audit_runs reference roots are not present in this checkout")

        for name, plan in self.plans.items():
            with self.subTest(case=name):
                self.assertIsNotNone(plan.reference_root)
                self.assertTrue(plan.reference_root.exists(), plan.reference_root)

    def test_pb208_coulomb_gaussian_uses_current_cpu_reference_but_stays_unpromoted(self) -> None:
        expected_roots = {
            "pb208_coul_exact": ROOT / "audit_runs" / "hfb310_pb208_icou_m4_cpu_20260507" / "cpu-gogny",
            "cr50_d1s_n08_icou_m4": ROOT / "audit_runs" / "hfb338_cr50_icou_m4_cpu_rebuilt_20260507" / "cpu-gogny",
        }
        for name, expected_root in expected_roots.items():
            with self.subTest(case=name):
                plan = self.plans[name]
                self.assertEqual(plan.reference_root, expected_root)
                self.assertEqual(plan.capability_class, "coulomb-gaussian-icou-4")
                self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
                self.assertFalse(plan.fallback_expected)
                self.assertEqual(tuple(plan.extra_env), ())

    def test_unpromoted_boundaries_do_not_receive_default_speed_or_icou2_env(self) -> None:
        excluded = set(PROMOTED_DEFAULT_EVIDENCE)
        for name, plan in self.plans.items():
            if name in excluded:
                continue
            with self.subTest(case=name):
                env = dict(plan.extra_env)
                self.assertFalse(plan.support_tier.startswith("promoted-default-gpu"))
                self.assertNotIn("HFBTHO_HFB300_ICOUP2_FINAL_EXPECT", env)
                self.assertNotIn("HFBTHO_GOGNY_LARGE_FINAL_EXPECT", env)

    def test_constrained_d1s_field_repeat_evidence_is_physics_clean_but_not_promoted(self) -> None:
        row = self.read_gate_row(CONSTRAINED_D1S_FIELD_GATE)
        self.assertEqual(row["case"], "dy152_d1s_n14_q20_data")
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["physics_gate"], "pass")
        self.assertEqual(row["residency_gate"], "pass")
        self.assertEqual(row["telemetry_gate"], "pass")
        self.assertEqual(row["reference_gate"], "pass")
        self.assertEqual(row["candidate_run_count"], "2")
        self.assertEqual(row["direct_rows_status"], "near_threshold_tail")
        self.assertLessEqual(abs(float(row["direct_energy_diff"])), 5.0e-6)
        self.assertLessEqual(abs(float(row["final_observable_diff"])), 5.0e-6)
        self.assertLessEqual(abs(float(row["component_energy_diff"])), 5.0e-6)
        self.assertIn("unpromotable_support_tier=validated-default-gpu-field", row["reason"])
        self.assertIn("speedup=0.996", row["reason"])

        plan = self.plans["dy152_d1s_n14_q20_data"]
        self.assertEqual(plan.capability_class, "constrained-d1s-field")
        self.assertEqual(plan.support_tier, "validated-default-gpu-field")
        self.assertFalse(plan.fallback_expected)

    def test_constrained_d1s_device_broyden_reduces_fallback_mix_without_promotion(self) -> None:
        with CONSTRAINED_D1S_BROYDEN_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["decision"],
            "accept_guarded_transfer_reduction_not_publication_promotion",
        )
        repeat = evidence["validation"]["candidate_repeat"]
        self.assertEqual(repeat["repeat_count"], 2)
        self.assertEqual(repeat["status"], ["ended_without_errors", "ended_without_errors"])
        self.assertLessEqual(max(abs(value) for value in repeat["energy_diff_vs_golden_values"]), 5.0e-6)
        self.assertLessEqual(abs(repeat["final_observable_diff_vs_golden"]), 5.0e-6)
        self.assertEqual(repeat["rows_values"], [40, 40])
        self.assertLess(repeat["transfer_total_mib_median"], evidence["previous_phase4e_baseline"]["candidate_transfer_total_mib"])
        self.assertIn(
            "D2H:gamdel.constrained_brin_after_broyden:10.3MiB/38x",
            repeat["top_transfer_labels"],
        )
        self.assertNotIn(
            "D2H:gamdel.brout_cpu_fallback_mix:11.9MiB/44x",
            repeat["top_transfer_labels"],
        )
        optout = evidence["validation"]["optout_regression"]
        self.assertEqual(optout["env"], {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"})
        self.assertEqual(optout["transfer_h2d_mib"], 0.0)
        self.assertEqual(optout["transfer_d2h_mib"], 0.0)

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        self.assertIn("constrained_device_broyden_active = finite_range .And. (numberCons > 0)", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (icou == 0) .And. (.Not. coulomb_gaussian)", solver)
        self.assertIn("gogny_fields_device_authoritative .And. C_Associated(Main_State%d_brout)", solver)
        self.assertIn("Call gpu_transfer_audit_end('gamdel.constrained_brin_after_broyden'", solver)
        constraint_append = solver.split("! Append constraints to the GPU brout array directly", 1)[1].split(
            "device_no_mixing_brin_copy", 1
        )[0]
        self.assertIn("numberCons > 0 .And. gogny_fields_device_authoritative", constraint_append)
        self.assertNotIn("(.Not. used_cpu_pack_fallback)", constraint_append)

    def test_constrained_d1s_rkak_publish_reduces_expect_fr_without_promotion(self) -> None:
        with CONSTRAINED_D1S_RKAK_PUBLISH_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["decision"],
            "accept_guarded_rkak_publish_transfer_reduction_not_publication_promotion",
        )
        repeat = evidence["validation"]["candidate_repeat"]
        self.assertEqual(repeat["repeat_count"], 2)
        self.assertEqual(repeat["status"], ["ended_without_errors", "ended_without_errors"])
        self.assertLessEqual(max(abs(value) for value in repeat["energy_diff_vs_golden_values"]), 5.0e-6)
        self.assertLessEqual(abs(repeat["final_observable_diff_vs_golden"]), 5.0e-6)
        self.assertEqual(repeat["rows_values"], [40, 40])
        self.assertLess(
            repeat["transfer_total_mib_median"],
            evidence["previous_phase4e_broyden_baseline"]["candidate_transfer_total_mib"],
        )
        self.assertLess(
            repeat["transfer_h2d_mib_values"][0],
            evidence["previous_phase4e_broyden_baseline"]["candidate_transfer_h2d_mib"],
        )
        self.assertEqual(repeat["recurring_expect_fr_counts"], {"expect_fr.rk": 1, "expect_fr.ak": 1})
        self.assertIn("H2D:hfbdiag.RVqp:10.0MiB/76x", repeat["top_transfer_labels"])
        self.assertIn("H2D:hfbdiag.RUqp:10.0MiB/76x", repeat["top_transfer_labels"])
        self.assertNotIn("H2D:expect_fr.rk:40.1MiB/39x", repeat["top_transfer_labels"])
        self.assertEqual(
            evidence["transfer_delta_vs_constrained_device_broyden"]["recurring_expect_fr_rk_count"],
            "39 -> 1",
        )
        self.assertEqual(
            evidence["transfer_delta_vs_constrained_device_broyden"]["recurring_expect_fr_ak_count"],
            "39 -> 1",
        )

        optout = evidence["validation"]["optout_regression"]
        self.assertEqual(optout["env"], {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"})
        self.assertEqual(optout["transfer_h2d_mib"], 0.0)
        self.assertEqual(optout["transfer_d2h_mib"], 0.0)

        buildoff = evidence["validation"]["device_build_disabled_control"]
        self.assertEqual(buildoff["env"], {"HFBTHO_RKAK_DEVICE_BUILD": "0"})
        self.assertEqual(buildoff["transfer_h2d_mib"], evidence["previous_phase4e_broyden_baseline"]["candidate_transfer_h2d_mib"])
        self.assertIn("H2D:expect_fr.rk:40.1MiB/39x", buildoff["top_transfer_labels"])
        self.assertIn("H2D:expect_fr.ak:40.1MiB/39x", buildoff["top_transfer_labels"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        self.assertIn("constrained_d1s_rkak_device_publish = rkak_device_build_is_enabled() .And. finite_range", solver)
        self.assertIn("gogny_fields_device_authoritative .And. C_Associated(Main_State%d_rk)", solver)
        self.assertIn("((numberCons == 0) .Or. constrained_d1s_rkak_device_publish .Or. &", solver)
        build_gate = solver.split("If ((use_device_hfb_build .Or. constrained_d1s_rkak_device_publish .Or. &", 1)[
            1
        ].split("thermal_device_ft_active =", 1)[0]
        self.assertIn("constrained_d1s_final_rkak_device_publish", build_gate)
        self.assertIn("constrained_d1s_initial_rkak_bootstrap", build_gate)
        self.assertIn("(.Not. projection_like_runtime)", build_gate)
        self.assertIn("(.Not. pairing_regularization) .And.", solver)
        self.assertIn("(use_TMR_pairing == 0) .And.", solver)

    def test_constrained_d1s_final_rkak_publish_removes_final_expect_fr_without_promotion(self) -> None:
        with CONSTRAINED_D1S_FINAL_RKAK_PUBLISH_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["decision"],
            "accept_guarded_final_canonical_rkak_publish_transfer_reduction_not_publication_promotion",
        )
        repeat = evidence["validation"]["candidate_repeat"]
        self.assertEqual(repeat["repeat_count"], 2)
        self.assertEqual(repeat["status"], ["ended_without_errors", "ended_without_errors"])
        self.assertLessEqual(max(abs(value) for value in repeat["energy_diff_vs_golden_values"]), 5.0e-6)
        self.assertLessEqual(abs(repeat["final_observable_diff_vs_golden"]), 5.0e-6)
        self.assertEqual(repeat["rows_values"], [40, 40])
        self.assertEqual(repeat["expect_fr_counts"], {"expect_fr.rk": 0, "expect_fr.ak": 0})
        self.assertLess(
            repeat["transfer_h2d_mib_values"][0],
            evidence["previous_phase4e_rkak_publish_baseline"]["candidate_transfer_h2d_mib"],
        )

        single = evidence["validation"]["candidate_single"]
        self.assertIn("H2D:hfbdiag.RVqp:10.2MiB/78x", single["top_transfer_labels"])
        self.assertIn("H2D:hfbdiag.RUqp:10.2MiB/78x", single["top_transfer_labels"])
        self.assertEqual(single["expect_fr_counts"], {"expect_fr.rk": 0, "expect_fr.ak": 0})
        self.assertEqual(
            evidence["transfer_delta_vs_previous_rkak_publish"]["recurring_expect_fr_rk_count"],
            "1 -> 0",
        )
        self.assertEqual(
            evidence["transfer_delta_vs_previous_rkak_publish"]["recurring_expect_fr_ak_count"],
            "1 -> 0",
        )
        self.assertEqual(
            evidence["transfer_delta_vs_previous_rkak_publish"]["hfbdiag_rvqp_count"],
            "76 -> 78",
        )

        optout = evidence["validation"]["optout_regression"]
        self.assertEqual(optout["env"], {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"})
        self.assertEqual(optout["transfer_h2d_mib"], 0.0)
        self.assertEqual(optout["transfer_d2h_mib"], 0.0)

        buildoff = evidence["validation"]["device_build_disabled_control"]
        self.assertEqual(buildoff["env"], {"HFBTHO_RKAK_DEVICE_BUILD": "0"})
        self.assertGreater(buildoff["transfer_h2d_mib"], single["transfer_h2d_mib"])
        self.assertIn("H2D:expect_fr.rk:40.1MiB/39x", buildoff["top_transfer_labels"])
        self.assertIn("H2D:expect_fr.ak:40.1MiB/39x", buildoff["top_transfer_labels"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        self.assertIn(
            "constrained_d1s_final_rkak_device_publish = rkak_device_build_is_enabled() .And. finite_range",
            solver,
        )
        self.assertIn("(icanon /= 0) .And. debug_solver < 2", solver)
        self.assertIn("(.Not. canonical_wavefunctions) .And.", solver)
        self.assertIn("((icanon == 0) .Or. constrained_d1s_final_rkak_device_publish) .And.", solver)
        self.assertIn("constrained_d1s_rkak_device_publish .Or. &", solver)
        build_gate = solver.split("If ((use_device_hfb_build .Or. constrained_d1s_rkak_device_publish .Or. &", 1)[
            1
        ].split("thermal_device_ft_active =", 1)[0]
        self.assertIn("constrained_d1s_final_rkak_device_publish", build_gate)
        self.assertIn("constrained_d1s_initial_rkak_bootstrap", build_gate)
        self.assertIn("(.Not. projection_like_runtime)", build_gate)

    def test_constrained_d1s_zero_temperature_ft_skip_removes_unused_hfbdiag_ft_upload(self) -> None:
        with CONSTRAINED_D1S_ZERO_TEMP_FT_SKIP_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["decision"],
            "accept_zero_temperature_hfbdiag_ft_skip_transfer_reduction_not_publication_promotion",
        )

        single = evidence["validation"]["candidate_single"]
        self.assertEqual(single["solver_status"], "ended_without_errors")
        self.assertLessEqual(abs(single["energy_diff_vs_golden"]), 5.0e-6)
        self.assertLessEqual(abs(single["final_observable_diff_vs_golden"]), 5.0e-6)
        self.assertEqual(single["rows"], "40/45")
        self.assertEqual(single["transfer_h2d_mib"], 23.127)
        self.assertEqual(single["transfer_d2h_mib"], 10.532)
        self.assertIn("H2D:hfbdiag.fT", single["transfer_summary_absent_labels"])
        self.assertIn("H2D:hfbdiag.RVqp:10.2MiB/78x", single["top_transfer_labels"])
        self.assertIn("H2D:hfbdiag.RUqp:10.2MiB/78x", single["top_transfer_labels"])
        self.assertEqual(single["hfbdiag_qp_counts"]["hfbdiag.fT"], 0)

        repeat = evidence["validation"]["candidate_repeat"]
        self.assertEqual(repeat["repeat_count"], 2)
        self.assertEqual(repeat["status"], ["ended_without_errors", "ended_without_errors"])
        self.assertLessEqual(max(abs(value) for value in repeat["energy_diff_vs_golden_values"]), 5.0e-6)
        self.assertEqual(repeat["rows_values"], [40, 40])
        self.assertEqual(repeat["transfer_h2d_mib_values"], [23.127, 23.127])
        self.assertEqual(repeat["transfer_d2h_mib_values"], [10.532, 10.532])
        self.assertEqual(repeat["hfbdiag_qp_counts"]["hfbdiag.fT"], 0)

        delta = evidence["transfer_delta_vs_final_rkak_publish"]
        self.assertEqual(delta["candidate_h2d_mib"], "23.427 -> 23.127")
        self.assertEqual(delta["hfbdiag_ft_count"], "78 -> 0")
        self.assertEqual(delta["hfbdiag_rvqp_count"], "78 -> 78")

        rejected = evidence["rejected_hfbdiag_boundary_probe"]
        self.assertEqual(rejected["status"], "not_accepted")
        self.assertGreater(rejected["full_qp_column_attempt"]["transfer_d2h_mib"], 180.0)
        self.assertEqual(rejected["metadata_only_attempt"]["solver_status"], "error_marker")

    def test_constrained_d1s_lagrange_result_batch_replaces_scalar_d2h_without_promotion(self) -> None:
        with CONSTRAINED_D1S_LAGRANGE_RESULT_BATCH_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB1002 constrained D1S Lagrange scalar-result batching")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(
            evidence["environment_switch"],
            "HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH",
        )

        probe = evidence["validation"]["runtime_probe"]
        self.assertEqual(probe["result"], "pass")
        self.assertLessEqual(abs(probe["overall_max_abs_diff_vs_golden"]), probe["threshold"])
        self.assertLessEqual(abs(probe["energy"] - (-1816.287881)), 5.0e-6)

        checker_probe = evidence["validation"]["checker_runtime_probe"]
        self.assertEqual(checker_probe["result"], "pass")
        self.assertIn("--accepted-hfb1002-stack", checker_probe["command"])
        self.assertEqual(
            checker_probe["audit_validation"]["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"],
            38,
        )
        self.assertEqual(
            checker_probe["audit_validation"]["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"],
            76,
        )
        self.assertEqual(
            checker_probe["audit_validation"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"],
            0,
        )
        self.assertEqual(
            checker_probe["audit_validation"]["device_constrained_local_field"],
            0,
        )

        audit = evidence["transfer_audit"]
        self.assertEqual(audit["markers"]["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 38)
        self.assertEqual(audit["markers"]["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 76)
        self.assertEqual(audit["markers"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(audit["markers"]["device_constrained_local_field"], 0)
        labels = audit["labels"]
        self.assertEqual(labels["hfb1002.lagrange.cnsmat_batch"], {"count": 38, "bytes": 14592})
        self.assertEqual(labels["hfb1000.lagrange.cnsmat"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["hfb992.constrained_qp_bridge.REqp"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["densit.full_bulk_with_norm_sums"]["count"], 38)
        self.assertTrue(any("not promoted" in note for note in evidence["notes"]))

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        self.assertIn("constrained_lagrange_result_batch_active = constrained_lagrange_field_cache_active .And. &", solver)
        self.assertIn("hfb1002_constrained_lagrange_result_batch_is_enabled()", solver)
        self.assertIn("Call gpu_constrained_lagrange_result_batch_reset", solver)
        self.assertIn("Call gpu_lagrange_cached_field_batch_result", solver)
        self.assertIn("Call gpu_constrained_lagrange_result_batch_d2h", solver)
        self.assertIn("[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH]", solver)

        bridge = (ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90").read_text()
        self.assertIn("Subroutine gpu_constrained_lagrange_result_batch_reset", bridge)
        self.assertIn("Subroutine gpu_lagrange_cached_field_batch_result", bridge)
        self.assertIn("Subroutine gpu_constrained_lagrange_result_batch_d2h", bridge)

        kernels = (ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu").read_text()
        self.assertIn("gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result", kernels)
        self.assertIn('"hfb1002.lagrange.cnsmat_batch"', kernels)

    def test_constrained_d1s_skip_iter_j_probe_is_rejected_for_trajectory_regression(self) -> None:
        with CONSTRAINED_D1S_SKIP_ITER_J_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["candidate"],
            "Constrained D1S EXPECT_SKIP_ITER_J on top of the HFB1002 result-batch stack",
        )
        self.assertEqual(evidence["decision"], "rejected-no-constrained-default")
        self.assertEqual(evidence["existing_switch"], "HFBTHO_EXPECT_SKIP_ITER_J")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("fixed-point trajectory", evidence["reason"])

        probe = evidence["validation"]["runtime_probe"]
        self.assertEqual(probe["result"], "pass")
        self.assertLessEqual(abs(probe["overall_max_abs_diff_vs_golden"]), probe["threshold"])

        delta = evidence["audit_delta_vs_hfb1002"]
        self.assertEqual(delta["iteration_steps"], "38 -> 44")
        self.assertEqual(delta["total_cpu_time_minutes"], "0.484 -> 0.596")
        self.assertEqual(delta["gogny_timing_rows"], "39 -> 45")
        self.assertEqual(delta["gogny_timing_total_sec"], "29.017 -> 35.731")
        self.assertEqual(delta["multipole_jx_from_rkak"]["count"], "39 -> 1")
        self.assertEqual(delta["hfb1002_lagrange_cnsmat_batch_markers"], "38 -> 44")
        self.assertEqual(delta["hfb1001_qp_eval_mirror_skip_markers"], "76 -> 88")
        self.assertEqual(
            delta["hfb820_qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet"]["count"],
            "661 -> 913",
        )
        self.assertEqual(delta["densit_full_bulk_with_norm_sums"]["count"], "38 -> 44")
        self.assertIn("Do not source-default", evidence["next_decision"])
        self.assertIn("tools/check_constrained_gogny_gpu.py", evidence["next_decision"])

    def test_constrained_d1s_hfb820_packet_batch_is_rejected_as_control_loop_target(self) -> None:
        with CONSTRAINED_D1S_ALAMBDA_PACKET_BATCH_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1004 constrained D1S HFB820 ALambda scalar packet batching")
        self.assertEqual(evidence["decision"], "rejected-design-blocked-no-source-change")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("immediately feeds the host zero-temperature ALambda/norm loop", evidence["reason"])
        self.assertEqual(evidence["validated_frontier"]["hfb820_packets"]["count"], 661)
        self.assertEqual(evidence["validated_frontier"]["hfb1002_iteration_steps"], 38)
        self.assertIn("true device-side ALambda/norm-loop owner", evidence["next_decision"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        self.assertIn("Call gpu_qp_static_ztemp_alambda_noalnorm_metadata", solver)
        self.assertIn("zero_temp_static_alambda_fused_ready = (zero_temp_static_alambda_fused_status == 0)", solver)
        self.assertIn("sumnz(it) = two*gpu_sum_pn - tz(it)", solver)

        reductions = (ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu").read_text()
        self.assertIn("void gpu_qp_static_ztemp_alambda_noalnorm", reductions)
        self.assertIn("hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet", reductions)

        forbidden_token = "HFBTHO_HFB1004_CONSTRAINED_ALAMBDA_PACKET_BATCH"
        live_paths = (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_utilities.f90",
            ROOT / "tools" / "gogny_solver_env_policy.json",
            ROOT / "tools" / "test_gogny_solver_env_policy.py",
        )
        for path in live_paths:
            with self.subTest(path=path.name):
                self.assertNotIn(forbidden_token, path.read_text())

    def test_constrained_d1s_noemin_alambda_probe_is_rejected_and_not_live(self) -> None:
        with CONSTRAINED_D1S_NOEMIN_ALAMBDA_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1003 constrained D1S no-emin ALambda packet")
        self.assertEqual(evidence["decision"], "rejected-no-go")
        self.assertFalse(evidence["code_retained"])

        prototype = evidence["prototype"]
        self.assertEqual(
            prototype["environment_switch"],
            "HFBTHO_HFB1003_CONSTRAINED_NOEMIN_ALAMBDA_PACKET",
        )
        self.assertIn("removed after the no-go audit", prototype["cleanup"])

        probe = evidence["validation"]["runtime_probe_before_cleanup"]
        self.assertEqual(probe["result"], "pass")
        self.assertLessEqual(abs(probe["overall_max_abs_diff_vs_golden"]), probe["threshold"])

        delta = evidence["audit_delta_vs_hfb1002"]
        self.assertEqual(
            delta["hfb820_qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet"]["count"],
            "661 -> 0",
        )
        self.assertEqual(
            delta["hfb823_qp_static_alambda_zero_temp_sum_al_packet"]["count"],
            "0 -> 936",
        )
        self.assertEqual(delta["hfb1002_lagrange_cnsmat_batch_markers"], "38 -> 45")
        self.assertEqual(delta["hfb1001_qp_eval_mirror_skip_markers"], "76 -> 90")
        self.assertEqual(delta["densit_full_bulk_with_norm_sums"]["count"], "38 -> 45")
        self.assertEqual(delta["multipole_jx_from_rkak"]["count"], "39 -> 46")
        self.assertIn("Do not reintroduce", evidence["next_decision"])

        forbidden_tokens = (
            "HFBTHO_HFB1003_CONSTRAINED_NOEMIN_ALAMBDA_PACKET",
            "hfb1003_constrained_noemin_alambda_packet",
            "constrained_d1s_noemin_alambda_packet",
        )
        live_paths = (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_utilities.f90",
            ROOT / "tools" / "gogny_solver_env_policy.json",
            ROOT / "tools" / "test_gogny_solver_env_policy.py",
        )
        for path in live_paths:
            source = path.read_text()
            for token in forbidden_tokens:
                with self.subTest(path=path.name, token=token):
                    self.assertNotIn(token, source)

    def test_constrained_d1s_density_boundary_audit_keeps_next_target_honest(self) -> None:
        with CONSTRAINED_D1S_DENSITY_BOUNDARY_AUDIT_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["decision"], "hold-full-density-mirror-until-density-consumer-moves")
        self.assertEqual(evidence["accepted_frontier"]["target"], "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
        self.assertEqual(evidence["boundary"]["first_host_qp_consumer"], "expect(.False.) -> densit()")
        qp_pack_evidence = "\n".join(evidence["source_evidence"]["densit_host_qp_pack"])
        self.assertIn("ompan(J)=RVqpN(I)", qp_pack_evidence)
        self.assertIn("ompank(J)=RUqpP(I)", qp_pack_evidence)
        self.assertEqual(
            evidence["accepted_hfb1002_audit"]["markers"]["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"],
            38,
        )
        self.assertEqual(
            evidence["accepted_hfb1002_audit"]["markers"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"],
            0,
        )
        self.assertEqual(
            evidence["accepted_hfb1002_audit"]["labels"]["densit.full_bulk_with_norm_sums"]["count"],
            38,
        )
        latest_probe = evidence["latest_runtime_probe"]
        self.assertEqual(latest_probe["result"], "pass")
        self.assertLessEqual(latest_probe["overall_max_abs_diff_vs_golden"], latest_probe["threshold"])
        self.assertEqual(latest_probe["markers"]["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 43)
        self.assertEqual(latest_probe["markers"]["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 86)
        self.assertEqual(latest_probe["markers"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(latest_probe["markers"]["device_constrained_local_field"], 0)
        self.assertEqual(latest_probe["labels"]["hfb1000.lagrange.cnsmat"]["count"], 0)
        self.assertEqual(latest_probe["labels"]["hfb992.constrained_qp_bridge.REqp"]["count"], 0)
        self.assertEqual(latest_probe["labels"]["densit.full_bulk_with_norm_sums"]["count"], 43)
        self.assertEqual(evidence["rejected_neighbors"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"]["marker_count"], 0)
        self.assertIn("true device-side density consumer", evidence["next_target"])

    def test_constrained_d1s_densit_qp_bridge_eliminates_full_qp_mirror(self) -> None:
        with CONSTRAINED_D1S_DENSIT_QP_BRIDGE_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB995 constrained D1S densit QP-consumer bridge")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["decision"], "accept-hfb995-plus-hfb996-rvru-mirror-skip")
        self.assertEqual(evidence["source_contract"]["default"], "off")
        self.assertIn("HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE", evidence["source_contract"]["env"])
        self.assertIn("HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP", evidence["source_contract"]["mirror_skip_env"])

        hfb995 = evidence["validation"]["hfb995_only"]
        hfb996 = evidence["validation"]["hfb995_hfb996"]
        self.assertEqual(hfb995["result"], "pass")
        self.assertEqual(hfb996["result"], "pass")
        self.assertIn("--hfb995-constrained-densit-gpu-bridge-stack", hfb995["command"])
        self.assertIn("--hfb996-constrained-qp-mirror-skip-stack", hfb996["command"])
        self.assertLessEqual(hfb995["overall_max_abs_diff_vs_golden"], hfb995["threshold"])
        self.assertLessEqual(hfb996["overall_max_abs_diff_vs_golden"], hfb996["threshold"])
        self.assertLessEqual(hfb996["overall_max_abs_diff_vs_optout"], hfb996["threshold"])

        before = evidence["transfer_audit"]["hfb995_only"]
        after = evidence["transfer_audit"]["hfb995_hfb996"]
        self.assertEqual(before["labels"]["hfb992.constrained_qp_bridge.RVqp"], {"count": 76, "bytes": 10439360})
        self.assertEqual(before["labels"]["hfb992.constrained_qp_bridge.RUqp"], {"count": 76, "bytes": 10439360})
        self.assertEqual(after["labels"]["hfb992.constrained_qp_bridge.RVqp"], {"count": 0, "bytes": 0})
        self.assertEqual(after["labels"]["hfb992.constrained_qp_bridge.RUqp"], {"count": 0, "bytes": 0})
        self.assertGreater(before["total_d2h_mib"], after["total_d2h_mib"])
        self.assertGreaterEqual(evidence["transfer_audit"]["rv_ru_d2h_reduction_mib"], 19.9)
        self.assertIn("runtime was unchanged within noise", evidence["wall_clock"]["interpretation"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()
        self.assertIn("[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE]", solver)
        self.assertIn("source=device_resident_qp_density", solver)
        self.assertIn("--hfb995-constrained-densit-gpu-bridge-stack", checker)
        self.assertIn("--hfb996-constrained-qp-mirror-skip-stack", checker)

    def test_constrained_d1s_local_density_mirror_replaces_full_bulk_mirror(self) -> None:
        with CONSTRAINED_D1S_LOCAL_DENSITY_MIRROR_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB1005 constrained D1S compact local-density mirror")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["source_contract"]["default"], "off")
        self.assertEqual(evidence["source_contract"]["mirror_mode"], "densit_host_mirror_d1s_local_no_tau")
        self.assertIn(
            "HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR",
            evidence["source_contract"]["env"],
        )

        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertIn("--hfb1005-constrained-local-density-mirror-stack", runtime["command"])

        markers = evidence["audit"]["markers"]
        self.assertEqual(markers["HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], 38)
        self.assertEqual(markers["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 38)
        self.assertEqual(markers["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 76)
        self.assertEqual(markers["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(markers["device_constrained_local_field"], 0)

        labels = evidence["audit"]["labels"]
        self.assertEqual(labels["densit.full_bulk_with_norm_sums"]["count"], 0)
        self.assertEqual(labels["densit.ro_dj_bulk_with_norm_sums"], {"count": 38, "bytes": 1946816})
        self.assertEqual(labels["hfb1002.lagrange.cnsmat_batch"], {"count": 38, "bytes": 14592})
        self.assertGreaterEqual(evidence["delta_vs_hfb1002_density_boundary_probe"]["density_mirror_d2h_byte_reduction_fraction"], 0.81)
        self.assertIn("without enabling the rejected HFB998", evidence["next_target"])

    def test_constrained_d1s_density_kinetic_packet_removes_basic_expect_packet(self) -> None:
        with CONSTRAINED_D1S_DENSITY_KINETIC_PACKET_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB1006 constrained D1S density kinetic packet")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["source_contract"]["default"], "off")
        self.assertEqual(evidence["source_contract"]["packet_label"], "densit.ro_dj_kinetic_bulk_with_norm_sums")
        self.assertIn("HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET", evidence["source_contract"]["env"])

        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertIn("--hfb1006-constrained-density-kinetic-packet-stack", runtime["command"])

        markers = evidence["audit"]["markers"]
        self.assertEqual(markers["HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], 38)
        self.assertEqual(markers["HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], 38)
        self.assertEqual(markers["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 38)
        self.assertEqual(markers["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 76)
        self.assertEqual(markers["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(markers["device_constrained_local_field"], 0)

        labels = evidence["audit"]["labels"]
        self.assertEqual(labels["densit.ro_dj_kinetic_bulk_with_norm_sums"], {"count": 38, "bytes": 1947424})
        self.assertEqual(labels["densit.ro_dj_bulk_with_norm_sums"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["densit.full_bulk_with_norm_sums"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["expect.basic_reductions"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["hfb1002.lagrange.cnsmat_batch"], {"count": 38, "bytes": 14592})
        self.assertEqual(evidence["delta_vs_hfb1005_local_density_mirror"]["net_selected_d2h_byte_reduction"], 2432)
        self.assertIn("without enabling rejected HFB998", evidence["next_target"])

    def test_constrained_d1s_finite_range_jx_packet_fuses_tiny_expect_packets(self) -> None:
        with CONSTRAINED_D1S_FINITE_RANGE_JX_PACKET_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB1007 constrained D1S finite-range plus Jx packet")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["source_contract"]["default"], "off")
        self.assertEqual(evidence["source_contract"]["packet_label"], "gogny.trace_finite_range_jx_packet")
        self.assertIn("HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET", evidence["source_contract"]["env"])

        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertIn("--hfb1007-constrained-finite-range-jx-packet-stack", runtime["command"])

        markers = evidence["audit"]["markers"]
        self.assertEqual(markers["HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"], 39)
        self.assertEqual(markers["HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], 38)
        self.assertEqual(markers["HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], 38)
        self.assertEqual(markers["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 38)
        self.assertEqual(markers["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 76)
        self.assertEqual(markers["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(markers["device_constrained_local_field"], 0)

        labels = evidence["audit"]["labels"]
        self.assertEqual(labels["gogny.trace_finite_range_jx_packet"], {"count": 39, "bytes": 4368})
        self.assertEqual(labels["gogny.trace_finite_range_packet"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["multipole.jx_from_rkak"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["densit.ro_dj_kinetic_bulk_with_norm_sums"], {"count": 38, "bytes": 1947424})
        self.assertEqual(labels["expect.basic_reductions"], {"count": 0, "bytes": 0})

        delta = evidence["delta_vs_hfb1006_density_kinetic_packet"]
        self.assertEqual(delta["gogny_trace_finite_range_packet"]["count"], "39 -> 0")
        self.assertEqual(delta["multipole_jx_from_rkak"]["count"], "39 -> 0")
        self.assertEqual(delta["gogny_trace_finite_range_jx_packet"]["count"], "0 -> 39")
        self.assertEqual(delta["net_selected_d2h_byte_reduction"], 0)
        self.assertIn("without enabling rejected HFB998", evidence["next_target"])

    def test_constrained_d1s_initial_rkak_bootstrap_removes_gamdel_seed_upload(self) -> None:
        with CONSTRAINED_D1S_INITIAL_RKAK_BOOTSTRAP_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["target"], "HFB1009 constrained D1S initial RKAK bootstrap")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["source_contract"]["default"], "off")
        self.assertEqual(
            evidence["source_contract"]["env"],
            "HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP",
        )
        self.assertIn(
            "HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET",
            evidence["source_contract"]["requires"],
        )

        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertIn("--hfb1009-constrained-initial-rkak-bootstrap-stack", runtime["command"])
        self.assertEqual(runtime["audit_ok"]["initial_bootstrap_markers"], 2)

        optout = evidence["validation"]["optout_checker"]
        self.assertEqual(optout["result"], "pass")
        self.assertLessEqual(optout["hfb1009_overall_max_abs_diff_vs_golden"], optout["threshold"])
        self.assertLessEqual(optout["optout_overall_max_abs_diff_vs_golden"], optout["threshold"])
        self.assertLessEqual(optout["hfb1009_overall_max_abs_diff_vs_optout"], optout["threshold"])

        markers = evidence["audit"]["markers"]
        self.assertEqual(markers["HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP"], 2)
        self.assertEqual(markers["HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"], 39)
        self.assertEqual(markers["HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], 38)
        self.assertEqual(markers["HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], 38)
        self.assertEqual(markers["HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH"], 38)
        self.assertEqual(markers["HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP"], 76)
        self.assertEqual(markers["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(markers["device_constrained_local_field"], 0)

        labels = evidence["audit"]["labels"]
        self.assertEqual(labels["gamdel_fallback.rk"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["gamdel_fallback.ak"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["multipole.jx_from_rkak"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["gogny.trace_finite_range_packet"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["gogny.trace_finite_range_jx_packet"], {"count": 39, "bytes": 4368})
        self.assertEqual(labels["hfbdiag.RVqp"], {"count": 4, "bytes": 549440})
        self.assertEqual(labels["hfbdiag.RUqp"], {"count": 4, "bytes": 549440})
        self.assertEqual(labels["qp.K_struct_pair"], {"count": 4, "bytes": 16128})
        self.assertEqual(labels["densit.ro_dj_kinetic_bulk_with_norm_sums"], {"count": 38, "bytes": 1947424})
        self.assertEqual(labels["expect.basic_reductions"], {"count": 0, "bytes": 0})

        delta = evidence["delta_vs_hfb1007_finite_range_jx_packet"]
        self.assertEqual(delta["gamdel_fallback_rk"]["count"], "1 -> 0")
        self.assertEqual(delta["gamdel_fallback_ak"]["count"], "1 -> 0")
        self.assertEqual(delta["net_selected_h2d_byte_reduction"], 1042304)
        self.assertIn("true density/field owner boundary", evidence["next_target"])
        self.assertIn("without enabling rejected HFB998 or HFB1008", evidence["next_target"])

    def test_constrained_d1s_final_no_mixing_brin_d2d_probe_is_rejected_as_label_move(self) -> None:
        with CONSTRAINED_D1S_FINAL_NO_MIXING_BRIN_D2D_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1010 constrained D1S final no-mixing brout-to-brin D2D")
        self.assertEqual(evidence["decision"], "rejected-design-blocked-no-source-change-retained")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("only moves the D2H boundary", evidence["reason"])

        source_evidence = evidence["source_evidence"]
        self.assertIn("numberCons == 0", source_evidence["validated_d2d_envelope"])
        self.assertIn("resu.constrained_brin_before_final_hfbdiag", source_evidence["resu_final_sync"])
        self.assertIn("icanon == 0", source_evidence["hfbdiag_final_gap"])

        labels = evidence["current_hfb1009_audit"]["labels"]
        self.assertEqual(labels["gamdel.brout_no_mixing_fallback"], {"count": 1, "bytes": 282784})
        self.assertEqual(labels["resu.constrained_brin_before_final_hfbdiag"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["densit.ro_dj_kinetic_bulk_with_norm_sums"]["count"], 38)

        forbidden = evidence["forbidden_standalone_target"]["environment_switch"]
        self.assertEqual(forbidden, "HFBTHO_HFB1010_CONSTRAINED_FINAL_NO_MIXING_BRIN_D2D")
        live_paths = (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_utilities.f90",
            ROOT / "tools" / "gogny_solver_env_policy.json",
            ROOT / "tools" / "check_constrained_gogny_gpu.py",
            ROOT / "tools" / "test_gogny_solver_env_policy.py",
            ROOT / "tools" / "test_gogny_validation_hygiene.py",
        )
        for path in live_paths:
            with self.subTest(path=path.name):
                self.assertNotIn(forbidden, path.read_text())

        next_decision = evidence["next_decision"]
        self.assertIn("final constrained canonical device-brin owner", next_decision)
        self.assertIn("constrained density/field owner boundary", next_decision)

    def test_constrained_d1s_ro_only_spin_device_probe_is_rejected_until_field_owner_exists(self) -> None:
        with CONSTRAINED_D1S_RO_ONLY_SPIN_DEVICE_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1011 constrained D1S ro-only spin-device density mirror")
        self.assertEqual(evidence["decision"], "rejected-design-blocked-no-source-change-retained")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("without a constrained field owner", evidence["reason"])

        source_evidence = evidence["source_evidence"]
        self.assertIn("numberCons == 0", source_evidence["ro_only_spin_field_gate"])
        self.assertIn("DJ_0", source_evidence["cpu_field_loop"])
        self.assertIn("UrhonablaJ", source_evidence["cpu_field_loop"])
        self.assertIn("2_C_INT", source_evidence["ro_only_packet_shape"])
        self.assertIn("hfb998_constrained_local_field_device_unsafe_ok_is_enabled()", source_evidence["hfb998_device_field_owner"])
        self.assertIn("densit_host_mirror_full", source_evidence["hfb998_device_field_owner"])

        labels = evidence["current_hfb1009_audit"]["labels"]
        self.assertEqual(labels["densit.ro_dj_kinetic_bulk_with_norm_sums"], {"count": 38, "bytes": 1947424})
        self.assertEqual(labels["expect.basic_reductions"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], {"count": 0, "bytes": 0})
        self.assertEqual(labels["device_constrained_local_field"], {"count": 0, "bytes": 0})

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        constrained_branch_start = solver.index("Else If(constrained_d1s_local_density_mirror_active) Then")
        constrained_branch_end = solver.index(
            "Else If(constrained_d1s_densit_gpu_bridge_active) Then",
            constrained_branch_start,
        )
        constrained_branch = solver[constrained_branch_start:constrained_branch_end]
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_no_tau)", constrained_branch)
        self.assertNotIn("densit_host_mirror_d1s_local_ro_only_spin_device", constrained_branch)

        ro_only_gate_start = solver.index("hfb659_field_tur_capture_active =")
        ro_only_gate_end = solver.index("If(hfb659_field_tur_capture_active) Then", ro_only_gate_start)
        ro_only_gate = solver[ro_only_gate_start:ro_only_gate_end]
        self.assertIn("(numberCons == 0)", ro_only_gate)
        self.assertIn("densit_host_mirror_d1s_local_ro_only_spin_device", ro_only_gate)

        cpu_field_start = solver.index("DJ_0   =   dj(ihli,1)  +dj(ihli,2)")
        cpu_field_end = solver.index("! J\\nabla\\rho", cpu_field_start)
        cpu_field_spin_orbit = solver[cpu_field_start:cpu_field_end]
        self.assertIn("DJ_1   =   dj(ihli,1)  -dj(ihli,2)", cpu_field_spin_orbit)
        self.assertIn("UrhonablaJ", cpu_field_spin_orbit)
        self.assertIn("tUDj", cpu_field_spin_orbit)

        hfb998_gate_start = solver.index("constrained_d1s_local_field_device_active =")
        hfb998_gate_end = solver.index("hfb670_small_nocoul_residual_tail_now", hfb998_gate_start)
        hfb998_gate = solver[hfb998_gate_start:hfb998_gate_end]
        self.assertIn("hfb998_constrained_local_field_device_unsafe_ok_is_enabled()", hfb998_gate)
        self.assertIn("(get_densit_host_mirror_mode() == densit_host_mirror_full)", hfb998_gate)

        densit_gpu = (ROOT / "code" / "src" / "hfbtho_densit_gpu.f90").read_text()
        ro_only_packet_start = densit_gpu.index("Else If(d1s_ro_only_spin_device_active) Then")
        ro_only_packet_end = densit_gpu.index("Else If(full_density_mirror_bulk_active) Then", ro_only_packet_start)
        ro_only_packet = densit_gpu[ro_only_packet_start:ro_only_packet_end]
        self.assertIn("2_C_INT", ro_only_packet)
        self.assertIn("ro(:,1)", ro_only_packet)
        self.assertNotIn("dj(:,1)", ro_only_packet)

        forbidden = evidence["forbidden_standalone_target"]["environment_switch"]
        self.assertEqual(forbidden, "HFBTHO_HFB1011_CONSTRAINED_RO_ONLY_SPIN_DEVICE")
        live_paths = (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_utilities.f90",
            ROOT / "tools" / "gogny_solver_env_policy.json",
            ROOT / "tools" / "check_constrained_gogny_gpu.py",
            ROOT / "tools" / "test_gogny_solver_env_policy.py",
            ROOT / "tools" / "test_gogny_validation_hygiene.py",
        )
        for path in live_paths:
            with self.subTest(path=path.name):
                self.assertNotIn(forbidden, path.read_text())

        next_decision = evidence["next_decision"]
        self.assertIn("true constrained local-field owner", next_decision)
        self.assertIn("pure field-shadow diagnostic", next_decision)

    def test_constrained_d1s_local_field_shadow_is_pure_default_off_diagnostic(self) -> None:
        with CONSTRAINED_D1S_LOCAL_FIELD_SHADOW_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1012 constrained D1S pure local-field shadow")
        self.assertEqual(evidence["status"], "accepted-diagnostic-default-off")
        self.assertEqual(
            evidence["decision"],
            "keep-default-off-pure-shadow-diagnostic-no-field-owner-promotion",
        )

        contract = evidence["source_contract"]
        self.assertEqual(contract["environment_switch"], "HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW")
        self.assertEqual(contract["default"], "off")
        self.assertEqual(contract["policy_status"], "audit-telemetry")
        self.assertIn("HFBTHO_GOGNY_FIELD_SHADOW", contract["requires"])
        self.assertIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", contract["forbidden"])
        self.assertIn("CPU constrained field arrays", contract["kept_authoritative"])

        self.assertEqual(evidence["validation"]["scratch_gpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["scratch_cpu_build"]["result"], "pass")
        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertIn("--hfb1012-constrained-local-field-shadow-stack", runtime["command"])
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertEqual(runtime["audit_ok"]["hfb1009_initial_bootstrap_markers"], 2)
        self.assertEqual(runtime["audit_ok"]["finite_jx_markers"], 39)
        self.assertGreater(runtime["audit_ok"]["hfb1012_shadow_markers"], 0)
        self.assertGreater(runtime["audit_ok"]["field_reports"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb998_rejected_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["device_constrained_local_field_markers"], 0)

        observation = evidence["shadow_observation"]
        self.assertTrue(observation["requested"])
        self.assertTrue(observation["active"])
        self.assertFalse(observation["field_runtime"])
        self.assertGreater(observation["max_d_vn"], 50.0)
        self.assertGreater(observation["max_d_vp"], 50.0)
        self.assertLessEqual(observation["max_d_vsn"], 1.0e-12)
        self.assertLessEqual(observation["max_d_vsp"], 1.0e-12)
        self.assertEqual(observation["max_d_vhbn"], 0.0)
        self.assertEqual(observation["max_d_vhbp"], 0.0)
        self.assertIn("constrained central pUr/Lagrange contribution", observation["interpretation"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()

        self.assertIn('"pattern": "^HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW$"', policy)
        self.assertIn('"status": "audit-telemetry"', policy)
        self.assertIn(
            "Call Get_Environment_Variable('HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW'",
            solver,
        )
        self.assertIn(
            "constrained_d1s_local_field_shadow_active = hfb1012_constrained_local_field_shadow_requested .And. &",
            solver,
        )
        shadow_gate = solver.split(
            "constrained_d1s_local_field_shadow_active = hfb1012_constrained_local_field_shadow_requested .And. &",
            1,
        )[1].split("hfb670_small_nocoul_residual_tail_now", 1)[0]
        self.assertIn("gogny_large_gpu_field_shadow_in_range(iiter)", shadow_gate)
        self.assertIn("(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())", shadow_gate)
        self.assertIn("hfb1009_constrained_initial_rkak_bootstrap_is_enabled()", shadow_gate)
        self.assertIn("(Trim(skyrme) == 'D1S')", shadow_gate)
        self.assertIn("(icou == 0)", shadow_gate)
        self.assertNotIn("device_constrained_local_field", shadow_gate)

        self.assertIn(
            "field_shadow_density_sync_active = do_large_gogny_field_shadow .And. &",
            solver,
        )
        self.assertIn("(.Not. constrained_d1s_local_field_shadow_active)", solver)
        self.assertIn(
            "If(.Not. (block_wel_field_parity_trace .Or. constrained_d1s_local_field_shadow_active)) Then",
            solver,
        )
        self.assertIn("field_runtime=', .False.", solver)
        self.assertIn("source=constrained_d1s_device_field_shadow_cpu_field_authoritative", solver)

        hfb1012_env = checker.split("def hfb1012_constrained_local_field_shadow_env()", 1)[1].split(
            "def final_energy", 1
        )[0]
        self.assertIn('env[HFB1012_ENV_KEY] = "1"', hfb1012_env)
        self.assertIn('"HFBTHO_GOGNY_FIELD_SHADOW"', hfb1012_env)
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", hfb1012_env)
        self.assertIn("validate_hfb1012_audit", checker)

        self.assertIn("repair the constrained local-field owner", evidence["next_target"])
        self.assertIn("before enabling any HFB998 takeover", evidence["next_target"])

    def test_constrained_d1s_central_field_correction_shadow_closes_local_field_gap(self) -> None:
        with CONSTRAINED_D1S_CENTRAL_FIELD_CORRECTION_SHADOW_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1013 constrained D1S central-field correction shadow")
        self.assertEqual(evidence["status"], "accepted-diagnostic-default-off")
        self.assertEqual(
            evidence["decision"],
            "keep-default-off-pure-shadow-diagnostic-before-hfb998-field-owner-repair",
        )

        contract = evidence["source_contract"]
        self.assertEqual(
            contract["environment_switch"],
            "HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW",
        )
        self.assertEqual(contract["default"], "off")
        self.assertEqual(contract["policy_status"], "audit-telemetry")
        self.assertIn("HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW", contract["requires"])
        self.assertIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", contract["forbidden"])
        self.assertIn("CPU constrained field arrays", contract["kept_authoritative"])

        self.assertEqual(evidence["validation"]["scratch_gpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["scratch_cpu_build"]["result"], "pass")
        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertIn("--hfb1013-constrained-central-field-correction-shadow-stack", runtime["command"])
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertGreater(runtime["audit_ok"]["hfb1013_correction_markers"], 0)
        self.assertGreater(runtime["audit_ok"]["hfb1012_shadow_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb998_rejected_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["device_constrained_local_field_markers"], 0)

        observation = evidence["shadow_observation"]
        self.assertTrue(observation["requested"])
        self.assertTrue(observation["active"])
        self.assertFalse(observation["field_runtime"])
        self.assertEqual(observation["numberCons"], 1)
        self.assertEqual(observation["lambda1"], 2)
        self.assertGreater(observation["max_abs_correction"], 50.0)
        self.assertLessEqual(observation["max_d_vn_after_correction"], 5.0e-8)
        self.assertLessEqual(observation["max_d_vp_after_correction"], 5.0e-8)
        self.assertLessEqual(observation["max_d_vsn_after_correction"], 5.0e-10)
        self.assertLessEqual(observation["max_d_vsp_after_correction"], 5.0e-10)
        self.assertIn("exactly explains the HFB1012 vn/vp gap", observation["interpretation"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()
        kernels = (ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu").read_text()
        self.assertIn("HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW", solver)
        self.assertIn("constrained_d1s_central_field_correction_shadow_active = &", solver)
        self.assertIn("constrained_d1s_local_field_shadow_active", solver)
        self.assertIn("Call moments_valueMesh(z, rrr, Qval)", solver)
        self.assertIn("Call gpu_state_apply_constrained_central_field_correction", solver)
        self.assertIn("[HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW]", solver)
        self.assertIn("gpu_apply_constrained_central_field_correction", kernels)
        self.assertIn("validate_hfb1013_audit", checker)
        self.assertIn("central_max > 5.0e-8", checker)

        self.assertIn("guarded HFB998 local-field owner repair", evidence["next_target"])

    def test_constrained_d1s_local_field_owner_repair_promotes_hfb998_safely(self) -> None:
        with CONSTRAINED_D1S_LOCAL_FIELD_OWNER_REPAIR_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1014 constrained D1S local-field owner repair")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(
            evidence["decision"],
            "accept-default-off-repaired-hfb998-owner-without-unsafe-override",
        )
        self.assertIn("HFB998 remains fail-closed", evidence["summary"])

        contract = evidence["source_contract"]
        self.assertEqual(
            contract["environment_switch"],
            "HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR",
        )
        self.assertEqual(contract["default"], "off")
        self.assertEqual(contract["policy_status"], "validation-opt-in")
        self.assertIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE", contract["requires"])
        self.assertIn("HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP", contract["requires"])
        self.assertIn("densit_host_mirror_d1s_local_no_tau", contract["requires"])
        self.assertIn(
            "HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK",
            contract["forbidden"],
        )
        self.assertIn(
            "HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW",
            contract["forbidden"],
        )
        self.assertIn("device_constrained_local_field", contract["authoritative_paths"])
        self.assertIn(
            "Main_State%d_brout remains authoritative while gogny_large_gpu_field_runtime_is_active()",
            contract["authoritative_paths"],
        )

        issue = evidence["issue_resolution"]
        self.assertEqual(issue["pre_fix_failure"]["result"], "failed-physics-validation")
        self.assertEqual(issue["pre_fix_failure"]["energy"], 15815.764028)
        self.assertGreater(issue["pre_fix_failure"]["max_abs_correction_observed"], 4.0e8)
        self.assertIn("stale host brout", issue["root_cause"])
        self.assertIn("overwrote the repaired device-local pack", issue["root_cause"])
        self.assertIn("gogny_large_gpu_field_runtime_is_active", issue["fix"])
        self.assertIn("(.Not. gogny_large_gpu_field_runtime_is_active())", issue["guard"])

        self.assertEqual(evidence["validation"]["scratch_gpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["scratch_cpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["focused_static_tests"]["result"], "pass")
        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertIn("--hfb1014-constrained-local-field-owner-repair-stack", runtime["command"])
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertGreater(runtime["audit_ok"]["hfb1014_repair_markers"], 0)
        self.assertGreater(runtime["audit_ok"]["hfb998_device_owner_markers"], 0)
        self.assertGreater(runtime["audit_ok"]["device_constrained_local_field_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["unsafe_override_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb1012_shadow_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb1013_shadow_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["generic_field_shadow_markers"], 0)

        observation = evidence["runtime_observation"]
        self.assertTrue(observation["field_runtime"])
        self.assertEqual(observation["final_energy"], -1816.28788)
        self.assertGreater(observation["correction_count_in_thoout"], 0)
        self.assertLess(observation["correction_max"], 60.0)
        self.assertGreater(observation["marker_counts_without_checker_env"]["HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR"], 0)
        self.assertGreater(observation["marker_counts_without_checker_env"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertGreater(observation["marker_counts_without_checker_env"]["device_constrained_local_field"], 0)
        self.assertEqual(observation["marker_counts_without_checker_env"]["HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW"], 0)
        self.assertEqual(observation["marker_counts_without_checker_env"]["HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW"], 0)
        self.assertEqual(observation["marker_counts_without_checker_env"]["GOGNY_FIELD_SHADOW"], 0)
        self.assertIn("density, finite-range trace, central-correction, or final brout", evidence["next_target"])
        self.assertIn("do not promote the old HFB998 unsafe", evidence["next_target"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        gogny = (ROOT / "code" / "src" / "hfbtho_gogny.f90").read_text()
        utilities = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()

        self.assertIn("HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR", utilities)
        self.assertIn("constrained_d1s_local_field_device_repaired_active = &", solver)
        self.assertIn("constrained_local_field_device_pack_repaired_active = &", solver)
        self.assertIn("constrained_d1s_central_field_correction_apply_active = &", solver)
        self.assertIn("[HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR]", solver)
        self.assertIn("source=constrained_central_correction_device_field_owner", solver)
        self.assertIn("(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())", solver)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_no_tau", solver)
        self.assertIn("Trim(gogny_last_field_source_label) == 'device_constrained_local_field'", solver)
        self.assertIn("gogny_large_gpu_field_runtime_is_active", gogny)
        self.assertIn("(.Not. gogny_large_gpu_field_runtime_is_active())", gogny)
        self.assertIn("--hfb1014-constrained-local-field-owner-repair-stack", checker)
        self.assertIn("validate_hfb1014_audit", checker)
        self.assertIn("allow_constrained_device_field=True", checker)

    def test_constrained_d1s_quadrupole_correction_device_removes_vector_upload(self) -> None:
        with CONSTRAINED_D1S_QUADRUPOLE_CORRECTION_DEVICE_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1015 constrained D1S quadrupole correction device path")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(
            evidence["decision"],
            "accept-default-off-device-generated-quadrupole-correction-on-hfb1014",
        )
        self.assertIn("CPU-vector correction path as fallback", evidence["summary"])

        contract = evidence["source_contract"]
        self.assertEqual(
            contract["environment_switch"],
            "HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE",
        )
        self.assertEqual(contract["default"], "off")
        self.assertEqual(contract["policy_status"], "validation-opt-in")
        self.assertIn("HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR", contract["requires"])
        self.assertIn("multLambda(1)=2", contract["requires"])
        self.assertIn("resident mesh arrays via gpu_state_mesh_is_ready()", contract["requires"])
        self.assertIn(
            "HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK",
            contract["forbidden"],
        )
        self.assertIn("field.constrained_central_correction_shadow", contract["replaced_labels"])
        self.assertIn("field.constrained_quadrupole_correction_device", contract["new_labels"])

        implementation = evidence["implementation"]
        self.assertEqual(implementation["kernel"], "gpu_apply_constrained_quadrupole_field_correction")
        self.assertIn("(2*z*z - rho*rho) / 100", implementation["formula"])
        self.assertIn("existing CPU-built correction vector", implementation["fallback"])

        self.assertEqual(evidence["validation"]["scratch_gpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["scratch_cpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["focused_static_tests"]["result"], "pass")
        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertIn("--hfb1015-constrained-quadrupole-correction-device-stack", runtime["command"])
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertGreater(runtime["audit_ok"]["hfb1015_quadrupole_markers"], 0)
        self.assertGreater(runtime["audit_ok"]["device_corrections"], 0)
        self.assertEqual(runtime["audit_ok"]["central_correction_vector_uploads"], 0)
        self.assertEqual(runtime["audit_ok"]["unsafe_override_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb1012_shadow_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["hfb1013_shadow_markers"], 0)
        self.assertEqual(runtime["audit_ok"]["generic_field_shadow_markers"], 0)

        observation = evidence["runtime_observation"]
        self.assertTrue(observation["field_runtime"])
        self.assertLessEqual(abs(observation["final_energy"] - -1816.287881), 1.0e-9)
        self.assertGreater(observation["correction_count_in_thoout"], 0)
        self.assertLess(observation["correction_max"], 60.0)
        self.assertEqual(observation["audit_labels"]["field.constrained_central_correction_shadow"]["count"], 0)
        self.assertGreater(
            observation["audit_labels"]["field.constrained_quadrupole_correction_device"]["count"],
            0,
        )
        self.assertGreater(observation["last_iterative_cumulative_transfer"]["h2d_bytes"], 0)
        self.assertIn("remaining compact density packet", evidence["next_target"])
        self.assertIn("multipole-generalized central correction as a separate future target", evidence["next_target"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        gpu_state = (ROOT / "code" / "src" / "hfbtho_gpu_state.f90").read_text()
        gpu_bridge = (ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90").read_text()
        kernels = (ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()

        self.assertIn("constrained_d1s_quadrupole_correction_device_active = &", solver)
        self.assertIn("constrained_d1s_local_field_device_repaired_active .And.", solver)
        self.assertIn("(multLambda(1) == 2)", solver)
        self.assertIn("gpu_state_mesh_is_ready()", solver)
        self.assertIn("gpu_state_apply_constrained_quadrupole_field_correction(multLag(2))", solver)
        self.assertIn("[HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE]", solver)
        self.assertIn("field.constrained_quadrupole_correction_device", gpu_state)
        self.assertIn("gpu_apply_constrained_quadrupole_field_correction", gpu_bridge)
        self.assertIn("k_apply_constrained_quadrupole_field_correction", kernels)
        self.assertIn("validate_hfb1015_audit", checker)
        self.assertIn('vector_uploads != 0', checker)

    def test_constrained_d1s_finite_range_jx_csr_replaces_dense_jx_scan(self) -> None:
        with CONSTRAINED_D1S_FINITE_RANGE_JX_CSR_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1016 constrained D1S finite-range/Jx CSR reduction")
        self.assertEqual(evidence["status"], "accepted-validation-opt-in")
        self.assertEqual(evidence["decision"], "accept-default-off-csr-jx-reduction-on-hfb1015")
        self.assertIn("CSR row-pointer and basis-map cache", evidence["summary"])

        contract = evidence["source_contract"]
        self.assertEqual(contract["environment_switch"], "HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR")
        self.assertEqual(contract["default"], "off")
        self.assertEqual(contract["policy_status"], "validation-opt-in")
        self.assertEqual(contract["packet_label"], "gogny.trace_finite_range_jx_packet")
        self.assertEqual(contract["success_info"], 1016)
        self.assertIn("HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE", contract["requires"])
        self.assertIn("HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET", contract["requires"])
        self.assertIn("HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR", contract["new_markers"])
        self.assertIn("HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET", contract["kept_markers"])
        self.assertIn("existing HFB1007 dense packet reduction", contract["fallback"])

        implementation = evidence["implementation"]
        self.assertEqual(implementation["metadata_builder"], "gpu_jx_fill_csr_metadata_int")
        self.assertEqual(implementation["kernel"], "k_jx_from_rkak_reduce_all_csr")
        self.assertIn("d_jx_row_ptr_cached", implementation["device_cache"])
        self.assertIn("original row array", implementation["sparse_trace"])

        self.assertEqual(evidence["validation"]["scratch_gpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["scratch_cpu_build"]["result"], "pass")
        self.assertEqual(evidence["validation"]["runtime_checker"]["result"], "pass")
        self.assertEqual(evidence["validation"]["same_binary_hfb1015_control"]["result"], "pass")
        self.assertEqual(evidence["validation"]["same_binary_compare"]["result"], "pass")
        runtime = evidence["validation"]["runtime_checker"]
        self.assertIn("--hfb1016-constrained-finite-range-jx-csr-stack", runtime["command"])
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertEqual(
            runtime["audit_ok"]["hfb1016_csr_markers"],
            runtime["audit_ok"]["finite_jx_markers"],
        )

        observation = evidence["runtime_observation"]
        self.assertTrue(observation["field_runtime"])
        self.assertLessEqual(abs(observation["final_energy"] - -1816.287881), 1.0e-9)
        self.assertEqual(observation["marker_counts"]["HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR"], 39)
        self.assertEqual(observation["marker_counts"]["HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"], 39)
        self.assertEqual(observation["audit_labels"]["gogny.trace_finite_range_jx_packet"]["count"], 39)
        self.assertLess(
            observation["audit_labels"]["gogny.trace_finite_range_jx_packet"]["seconds"],
            1.0,
        )
        self.assertEqual(observation["audit_labels"]["multipole.jx_cache.packet"]["bytes"], 122704)
        self.assertEqual(observation["audit_labels"]["multipole.jx_cache.compact16_packet"]["count"], 0)

        delta = evidence["same_binary_delta_vs_hfb1015"]
        self.assertEqual(delta["gogny_trace_finite_range_jx_packet"]["seconds"], "47.660432 -> 0.208906")
        self.assertEqual(delta["gogny_trace_finite_range_jx_packet"]["count"], "45 -> 39")
        self.assertLessEqual(delta["overall_max_abs_diff_vs_hfb1015"], 0.000005)
        self.assertEqual(delta["jx_cache_metadata"]["hfb1016_bytes"], 122704)

        rejected = evidence["rejected_shortcut"]
        self.assertEqual(rejected["decision"], "rejected-without-source-change")
        self.assertIn("fresh RV/RU/K_struct uploads", rejected["reason"])
        self.assertIn("remaining density packet", evidence["next_target"])

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        utilities = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text()
        reductions = (ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()

        self.assertIn("HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR", utilities)
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_is_enabled", solver)
        self.assertIn("constrained_finite_range_jx_csr_active = constrained_finite_range_jx_packet_active .And.", solver)
        self.assertIn("fr_jx_packet_info == 1016_C_Int", solver)
        self.assertIn("[HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR]", solver)
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_enabled_c", reductions)
        self.assertIn("gpu_jx_fill_csr_metadata_int", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all_csr", reductions)
        self.assertIn("jx_cache_csr_ready", reductions)
        self.assertIn("const bool build_csr = hfb1016_constrained_finite_range_jx_csr_enabled_c() != 0", reductions)
        self.assertIn("if (use_csr) *info = 1016;", reductions)
        self.assertIn("--hfb1016-constrained-finite-range-jx-csr-stack", checker)
        self.assertIn("validate_hfb1016_audit", checker)
        self.assertIn('env[HFB1016_ENV_KEY] = "1"', checker)

    def test_constrained_d1s_hfbdiag_pool_probe_is_rejected(self) -> None:
        with CONSTRAINED_D1S_HFBDIAG_POOL_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1017 constrained D1S HFBdiag persistent submit pool wrapper")
        self.assertEqual(evidence["status"], "rejected-no-source-change-retained")
        self.assertEqual(evidence["decision"], "reject-constrained-hfbdiag-pool-wrapper-on-hfb1016")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("changed the constrained fixed-point row history", evidence["summary"])

        probe = evidence["probe"]
        self.assertEqual(probe["existing_env"], "HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT=1")
        self.assertIsNone(probe["new_env_added"])
        self.assertIn("--hfb1016-constrained-finite-range-jx-csr-stack", probe["command"])

        runtime = evidence["validation"]["runtime_checker"]
        self.assertEqual(runtime["result"], "pass")
        self.assertLessEqual(runtime["overall_max_abs_diff_vs_golden"], runtime["threshold"])
        self.assertEqual(runtime["audit_ok"]["finite_jx_markers"], 45)
        self.assertEqual(runtime["audit_ok"]["hfb1016_csr_markers"], 45)
        self.assertEqual(runtime["audit_ok"]["hfb1015_quadrupole_markers"], 88)

        compare = evidence["validation"]["observable_compare_vs_hfb1016"]
        self.assertEqual(compare["result"], "pass")
        self.assertLessEqual(compare["overall_max_abs_diff_vs_hfb1016"], compare["threshold"])

        rows = evidence["validation"]["iteration_rows_compare_vs_hfb1016"]
        self.assertEqual(rows["result"], "trajectory-changed")
        self.assertEqual(rows["hfb1016"]["rows"], 40)
        self.assertEqual(rows["hfb937_pool"]["rows"], 46)
        self.assertEqual(rows["hfb1016"]["converged_after"], 38)
        self.assertEqual(rows["hfb937_pool"]["converged_after"], 44)
        self.assertEqual(rows["matching_prefix_rows"], 37)
        self.assertEqual(rows["first_iteration_mismatch_row"], 39)
        self.assertEqual(rows["max_abs_diff_column"], "xmix")

        delta = evidence["same_binary_delta_vs_hfb1016"]
        self.assertEqual(delta["hfb1016"]["finite_jx_markers"], 39)
        self.assertEqual(delta["hfb937_pool"]["finite_jx_markers"], 45)
        self.assertEqual(delta["hfb1016"]["density_packets"], 38)
        self.assertEqual(delta["hfb937_pool"]["density_packets"], 44)
        self.assertLess(
            delta["hfb937_pool"]["hfb314_hfbdiag_host_submit"]["avg_seconds"],
            delta["hfb1016"]["hfb314_hfbdiag_host_submit"]["avg_seconds"],
        )
        self.assertGreater(
            delta["hfb937_pool"]["hfb314_hfbdiag_host_submit"]["count"],
            delta["hfb1016"]["hfb314_hfbdiag_host_submit"]["count"],
        )
        self.assertIn("not a row-preserving residency result", delta["interpretation"])
        self.assertIn("must not be promoted", evidence["reason"])
        self.assertIn("Do not add a HFB1017 constrained HFBdiag pool wrapper on this evidence.", evidence["guardrail"])

        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()
        hfb1016_env = checker.split(
            "def hfb1016_constrained_finite_range_jx_csr_env() -> dict[str, str]:",
            1,
        )[1].split("\n\ndef ", 1)[0]
        self.assertIn('env[HFB1016_ENV_KEY] = "1"', hfb1016_env)
        self.assertNotIn("HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT", hfb1016_env)

        hfbdiag = (ROOT / "code" / "src" / "hfbtho_gpu_hfbdiag.cu").read_text()
        self.assertIn("HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT", hfbdiag)
        for path in (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_gpu_hfbdiag.cu",
            ROOT / "tools" / "check_constrained_gogny_gpu.py",
            ROOT / "tools" / "gogny_solver_env_policy.json",
        ):
            with self.subTest(path=path.name):
                self.assertNotIn("HFB1017_CONSTRAINED_HFBDIAG_POOL", path.read_text())

    def test_constrained_d1s_broyden_device_gamma_probe_is_rejected_and_not_live(self) -> None:
        with CONSTRAINED_D1S_BROYDEN_DEVICE_GAMMA_REJECTION_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(evidence["candidate"], "HFB1008 constrained D1S Broyden device-gamma context")
        self.assertEqual(evidence["decision"], "rejected-no-source-change-retained")
        self.assertFalse(evidence["source_change_retained"])
        self.assertIn("net D2H regression", evidence["reason"])

        comparison = evidence["same_binary_comparison"]
        self.assertEqual(comparison["hfb1007_result_batch_markers"], 42)
        self.assertEqual(comparison["hfb1008_result_batch_markers"], 44)
        self.assertEqual(comparison["broyden_beta_work_dot_packet"]["count"], "41 -> 0")
        self.assertEqual(comparison["total_d2h_mib"], "2.382 -> 2.473")
        self.assertGreater(comparison["net_d2h_bytes_delta"], 0)

        forbidden = "HFBTHO_HFB1008_CONSTRAINED_BROYDEN_DEVICE_GAMMA"
        live_paths = (
            ROOT / "code" / "src" / "hfbtho_solver.f90",
            ROOT / "code" / "src" / "hfbtho_utilities.f90",
            ROOT / "tools" / "gogny_solver_env_policy.json",
            ROOT / "tools" / "check_constrained_gogny_gpu.py",
            ROOT / "tools" / "test_gogny_solver_env_policy.py",
            ROOT / "tools" / "test_gogny_validation_hygiene.py",
        )
        for path in live_paths:
            with self.subTest(path=path.name):
                self.assertNotIn(forbidden, path.read_text())

    def test_cpu_oracle_quick_evidence_is_self_consistent_but_not_independent(self) -> None:
        with CPU_ORACLE_QUICK_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["status"],
            "accepted-current-source-self-consistency-not-independent-golden",
        )
        self.assertFalse(evidence["reference_roots_available_in_checkout"])

        cpu_parity = evidence["current_cpu_vs_gpu_cpu_mode"]
        self.assertEqual(cpu_parity["mode"], "cpu-gogny")
        self.assertLessEqual(cpu_parity["max_energy_diff_abs"], 5.0e-7)
        self.assertEqual(cpu_parity["max_rows_diff_abs"], 0)
        self.assertEqual(set(cpu_parity["cases"]), {
            "cr50_d1_n08_nocoul",
            "cr50_d1p_n08_nocoul",
            "cr50_d1n_n08_nocoul",
            "cr50_d1s_n08_icou_m5",
        })
        for case_name, row in cpu_parity["cases"].items():
            with self.subTest(case=case_name):
                self.assertLessEqual(row["energy_diff_abs"], 5.0e-7)
                self.assertEqual(row["rows_cpu_binary"], row["rows_gpu_binary_cpu_mode"])

        icoum5_default = evidence["gpu_default_icoum5_probe"]
        self.assertEqual(icoum5_default["case"], "cr50_d1s_n08_icou_m5")
        self.assertLessEqual(icoum5_default["energy_diff_abs_vs_cpu_gogny"], 5.0e-7)
        self.assertEqual(icoum5_default["rows"], 29)

        hazard = evidence["manual_partial_override_hazard"]
        self.assertEqual(hazard["manual_env_override"], "HFBTHO_GOGNY_GPU=0")
        self.assertGreater(hazard["energy_diff_abs_vs_cpu_gogny"], 1000.0)
        self.assertEqual(hazard["safe_cpu_oracle_mode"], "cpu-gogny")
        self.assertIn("not a CPU oracle mode", hazard["interpretation"])

    def test_projection_openmp_evidence_is_opt_in_and_not_tho_promotion(self) -> None:
        with PROJECTION_OPENMP_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        self.assertEqual(
            evidence["decision"],
            "accept_opt_in_projection_openmp_build_not_default_promotion",
        )
        self.assertTrue(
            any("USE_OPENMP defaults to 0" in item for item in evidence["acceptance"]["not_accepted"])
        )

        cases = evidence["validation"]["cases"]
        for case_name in ("cr50_n08_pnp", "cr50_n12_pnp", "cr50_amp"):
            with self.subTest(case=case_name):
                self.assertEqual(cases[case_name]["status"], 0)
                self.assertEqual(cases[case_name]["solver_status"], "ended_without_errors")
                self.assertEqual(cases[case_name]["rows_status"], 0)
                self.assertEqual(cases[case_name]["energy_diff"], 0.0)

        self.assertGreater(cases["cr50_n08_pnp"]["wall_speedup_vs_serial"], 2.0)
        self.assertGreater(cases["cr50_n12_pnp"]["projection_subtime_speedup"], 3.0)
        self.assertGreater(cases["cr50_amp"]["projection_subtime_speedup"], 4.0)
        self.assertEqual(cases["ni90_n20_tho"]["status"], 0)
        self.assertEqual(cases["ni90_n20_tho"]["rows_status"], 1)
        self.assertIn("row-mismatch boundary", cases["ni90_n20_tho"]["interpretation"])

    def test_projection_openmp_build_stays_scoped_to_projection_object(self) -> None:
        makefile = (ROOT / "code" / "src" / "Makefile").read_text()
        self.assertIn("USE_OPENMP ?= 0", makefile)
        self.assertIn("OPENMP_LDFLAGS = -fopenmp", makefile)
        self.assertIn("$(HFBTHO_PROJECTIONS_OBJ): FFLAGS += -fopenmp", makefile)
        self.assertNotIn("FFLAGS += -fopenmp", makefile.replace("$(HFBTHO_PROJECTIONS_OBJ): FFLAGS += -fopenmp", ""))

        projection = (ROOT / "code" / "src" / "hfbtho_projections.f90").read_text()
        self.assertNotIn("THREADPRIVATE(nz_sim", projection)
        self.assertNotIn("THREADPRIVATE(xl_ihil", projection)
        self.assertIn("Do iphin_iphip=1,maxphi*maxphi", projection)
        self.assertIn("FIRSTPRIVATE(cou_rotated_tmp,rotated_ro_tmp)", projection)


if __name__ == "__main__":
    unittest.main()
