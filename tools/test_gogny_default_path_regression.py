#!/usr/bin/env python3
"""CI-style regression checks for default-safe Gogny campaign planning."""

from __future__ import annotations

import csv
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_truth_set
import hfbtho_build_manifest


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"
DEFAULT_PHYSICS_FLAVOR_SUFFIX = "-pes0-mass0-drip0-sym1-hyper1-qrpa0-essl0"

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

    def make_database(self, **assignments: object) -> str:
        command = [
            "make",
            "--no-print-directory",
            "-f",
            "Makefile",
            "-pn",
            "build-mode",
            *(f"{name}={value}" for name, value in assignments.items()),
        ]
        result = subprocess.run(
            command,
            cwd=ROOT / "code" / "src",
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def make_variable(self, database: str, name: str) -> str:
        match = re.search(rf"^{re.escape(name)}\s*(?::|\?)?=\s*(.*)$", database, re.MULTILINE)
        self.assertIsNotNone(match, name)
        assert match is not None
        return match.group(1).strip()

    def test_sn120_production_cpu_oracle_timeout_covers_observed_runtime(self) -> None:
        default_cases = {case.name: case for case in gogny_truth_set.DEFAULT_CASES}
        self.assertGreaterEqual(
            default_cases["sn120_d1s_n20_nocoul"].timeout_sec,
            2400,
        )

    def test_fused_gaussian_coulomb_trace_survives_coordinate_packet_publish(self) -> None:
        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        publish = re.search(
            r"If\(\(\.Not\. gogny_finite_coulomb_trace_ready\) \.Or\. "
            r"\(\.Not\. coulomb_gaussian\)\) Then\s*"
            r"ecodi = expect_coulomb_gpu\(1\)\s*"
            r"ecoex = expect_coulomb_gpu\(2\)\s*"
            r"End If\s*"
            r"E_HARTREE_DIR = expect_coulomb_gpu\(3\)",
            solver,
        )
        self.assertIsNotNone(publish)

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

    def test_manifest_declared_archive_references_exist(self) -> None:
        archive_root = (ROOT / "data" / "outputs" / "reference_extracted").resolve()
        archive_cases = 0
        for name, plan in self.plans.items():
            if plan.reference_root is None:
                continue
            reference = plan.reference_root.resolve()
            if not reference.is_relative_to(archive_root):
                # Historical audit roots are optional external evidence and are
                # intentionally not recreated in this checkout.
                continue
            archive_cases += 1
            with self.subTest(case=name):
                self.assertTrue(reference.exists(), reference)
        self.assertGreater(archive_cases, 0)

    def test_pb208_coulomb_gaussian_uses_current_cpu_reference_but_stays_unpromoted(self) -> None:
        expected_roots = {
            "pb208_coul_exact": ROOT / "data" / "outputs" / "reference_extracted" / "run_000014",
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
        self.assertIn("constrained_device_broyden_active = finite_range .And. (n00 > 12)", solver)
        self.assertIn("(numberCons == 1) .And. (multLambda(1) == 2) .And. &", solver)
        self.assertIn("(.Not. neck_constraints) .And. (debug_solver < 2)", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (icou == 0) .And. (.Not. coulomb_gaussian)", solver)
        self.assertIn("gogny_gpu_broyden_is_enabled() .And. brout_device_owner .And. &", solver)
        self.assertIn("gpu_state_gogny_field_publication_is_current() .And. &", solver)
        self.assertIn("C_Associated(Main_State%d_brout) .And. (.Not. switch_on_temperature)", solver)
        self.assertIn("Call gpu_brin_copy_to_host_transaction(brin, iiter, &", solver)
        self.assertIn("'gamdel.constrained_brin_after_broyden'", solver)
        constrained_sync = solver.split(
            "If(constrained_device_broyden_active) Then", 1
        )[1].split("If(hfb526_broyden_seed_update_trace_in_range", 1)[0]
        self.assertIn("gpu_brin_copy_segment_to_host_transaction", constrained_sync)
        self.assertIn("If(.Not. brin_host_sync_success) Return", constrained_sync)
        self.assertNotIn("gpu_get_matrix_d2h", constrained_sync)
        self.assertNotIn("gpu_get_vector_segment_d2h", constrained_sync)
        constraint_append = solver.split("! Complete the single d_brout publication.", 1)[1].split(
            "device_no_mixing_brin_copy", 1
        )[0]
        self.assertIn("If(brout_transaction_active .And. numberCons > 0 .And. &", constraint_append)
        self.assertIn("gpu_state_gogny_field_publication_is_current() .And. &", constraint_append)
        self.assertIn("C_Associated(Main_State%d_brout) .And. &", constraint_append)
        self.assertIn("Call gpu_state_commit_brout_publication", constraint_append)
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
        self.assertIn("(numberCons == 1) .And. (multLambda(1) == 2) .And. &", solver)
        self.assertIn(
            "gpu_state_gogny_field_publication_is_current() .And. C_Associated(Main_State%d_rk)",
            solver,
        )
        self.assertIn("C_Associated(Main_State%d_ak) .And. &", solver)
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
        final_publish_gate = solver.split(
            "constrained_d1s_final_rkak_device_publish = rkak_device_build_is_enabled() .And. finite_range .And. &",
            1,
        )[1].split("constrained_d1s_initial_rkak_bootstrap =", 1)[0]
        self.assertIn("(numberCons == 1)", final_publish_gate)
        self.assertIn("(multLambda(1) == 2)", final_publish_gate)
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
        bridge = (ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90").read_text()
        reductions = (ROOT / "code" / "src" / "hfbtho_gpu_reductions.cu").read_text()
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text()

        self.assertIn("HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR", utilities)
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_is_enabled", solver)
        self.assertIn("constrained_finite_range_jx_csr_active = constrained_finite_range_jx_packet_active .And.", solver)
        self.assertIn("fr_jx_packet_info == 1016_C_Int", solver)
        self.assertIn("[HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR]", solver)
        self.assertIn("Merge(1_C_Int, 0_C_Int, constrained_finite_range_jx_csr_active)", solver)
        self.assertIn("Integer(C_Int), Value :: nb, nbx, ndx, nt, ld_rk, nnz, request_csr", bridge)
        self.assertNotIn("hfb1016_constrained_finite_range_jx_csr_enabled_c", reductions)
        self.assertNotIn('getenv("HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR")', reductions)
        self.assertIn("gpu_jx_fill_csr_metadata_int", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all_csr", reductions)
        self.assertIn("jx_cache_csr_ready", reductions)
        self.assertIn("const bool build_csr = request_csr != 0", reductions)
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

    def test_build_backend_selectors_reject_values_outside_the_supported_domain(self) -> None:
        src_dir = ROOT / "code" / "src"
        accepted = (
            ("USE_GPU", "0"),
            ("USE_GPU", "1"),
            ("USE_MPI", "0"),
            ("USE_MPI", "1"),
            ("USE_OPENMP", "0"),
            ("USE_OPENMP", "1"),
            ("READ_FUNCTIONAL", "0"),
            ("READ_FUNCTIONAL", "1"),
            ("DO_PES", "0"),
            ("DO_MASSTABLE", "0"),
            ("DRIP_LINES", "0"),
            ("GOGNY_SYMMETRIES", "0"),
            ("GOGNY_SYMMETRIES", "1"),
            ("GOGNY_HYPER", "0"),
            ("GOGNY_HYPER", "1"),
            ("USE_QRPA", "0"),
            ("USE_QRPA", "1"),
            ("USE_ESSL", "0"),
            ("USE_ESSL", "1"),
        )
        for name, value in accepted:
            with self.subTest(name=name, value=value, accepted=True):
                result = subprocess.run(
                    ["make", "--no-print-directory", "-f", "Makefile", "-n", "FORCE", f"{name}={value}"],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)

        rejected = (
            ("USE_GPU", "", "USE_GPU must be exactly 0 or 1"),
            ("USE_GPU", "2", "USE_GPU must be exactly 0 or 1"),
            ("USE_GPU", "true", "USE_GPU must be exactly 0 or 1"),
            ("USE_GPU", "0 1", "USE_GPU must be exactly 0 or 1"),
            ("USE_MPI", "", "USE_MPI must be exactly 0, 1, or 2"),
            ("USE_MPI", "3", "USE_MPI must be exactly 0, 1, or 2"),
            ("USE_MPI", "-1", "USE_MPI must be exactly 0, 1, or 2"),
            ("USE_MPI", "0 1", "USE_MPI must be exactly 0, 1, or 2"),
            ("USE_OPENMP", "", "USE_OPENMP must be exactly 0 or 1"),
            ("USE_OPENMP", "2", "USE_OPENMP must be exactly 0 or 1"),
            ("USE_OPENMP", "0 1", "USE_OPENMP must be exactly 0 or 1"),
            ("READ_FUNCTIONAL", "", "READ_FUNCTIONAL must be exactly 0 or 1"),
            ("READ_FUNCTIONAL", "2", "READ_FUNCTIONAL must be exactly 0 or 1"),
            ("READ_FUNCTIONAL", "0 1", "READ_FUNCTIONAL must be exactly 0 or 1"),
            ("DO_PES", "2", "DO_PES must be exactly 0 or 1"),
            ("DO_MASSTABLE", "true", "DO_MASSTABLE must be exactly 0 or 1"),
            ("DRIP_LINES", "0 1", "DRIP_LINES must be exactly 0 or 1"),
            ("GOGNY_SYMMETRIES", "", "GOGNY_SYMMETRIES must be exactly 0 or 1"),
            ("GOGNY_HYPER", "2", "GOGNY_HYPER must be exactly 0 or 1"),
            ("USE_QRPA", "-1", "USE_QRPA must be exactly 0 or 1"),
            ("USE_ESSL", "0 1", "USE_ESSL must be exactly 0 or 1"),
        )
        for name, value, diagnostic in rejected:
            with self.subTest(name=name, value=value, accepted=False):
                result = subprocess.run(
                    ["make", "--no-print-directory", "-f", "Makefile", "-n", "FORCE", f"{name}={value}"],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(diagnostic, result.stderr)

        valid_batch_modes = (
            ("DO_PES=1", "USE_MPI=2"),
            ("DO_MASSTABLE=1", "USE_MPI=2"),
            ("DRIP_LINES=1", "USE_MPI=2"),
        )
        for assignments in valid_batch_modes:
            with self.subTest(assignments=assignments, accepted=True):
                result = subprocess.run(
                    ["make", "--no-print-directory", "-f", "Makefile", "-n", "FORCE", *assignments],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)

        invalid_batch_modes = (
            (("USE_MPI=2",), "USE_MPI=2 requires exactly one"),
            (("DO_PES=1",), "require USE_MPI=2"),
            (("DO_PES=1", "DO_MASSTABLE=1", "USE_MPI=2"), "mutually exclusive"),
        )
        for assignments, diagnostic in invalid_batch_modes:
            with self.subTest(assignments=assignments, accepted=False):
                result = subprocess.run(
                    ["make", "--no-print-directory", "-f", "Makefile", "-n", "FORCE", *assignments],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(diagnostic, result.stderr)

    def test_cpu_and_gpu_build_artifacts_are_configuration_isolated(self) -> None:
        cpu_database = self.make_database(USE_GPU=0, USE_MPI=0, USE_OPENMP=0, READ_FUNCTIONAL=0)
        gpu_database = self.make_database(USE_GPU=1, USE_MPI=0, USE_OPENMP=0, READ_FUNCTIONAL=0, GPU_ARCH=86)
        cpu_flavor = "cpu-omp0-mpi0-read0" + DEFAULT_PHYSICS_FLAVOR_SUFFIX
        gpu_flavor = "gpu-sm86-omp0-mpi0-read0" + DEFAULT_PHYSICS_FLAVOR_SUFFIX

        expected = {
            "cpu": {
                "BUILDDIR": f"build/{cpu_flavor}",
                "OBJDIR": f"build/{cpu_flavor}/obj",
                "MODDIR": f"build/{cpu_flavor}/mod",
                "CONFIG_STAMP": f"build/{cpu_flavor}/.compile-config",
                "LINK_CONFIG_STAMP": f"build/{cpu_flavor}/.link-config",
                "FLAVOR_EXE": f"build/{cpu_flavor}/hfbtho_cpu",
                "FLAVOR_SHARED_LIB": f"build/{cpu_flavor}/lib/libhfbtho_cpu.so",
                "FLAVOR_STATIC_LIB": f"build/{cpu_flavor}/lib/libhfbtho_cpu.a",
                "MODE_SHARED_LIB": "lib/libhfbtho_cpu.so",
                "MODE_STATIC_LIB": "lib/libhfbtho_cpu.a",
                "HFBTHO_EXE": "hfbtho_cpu",
                "HFBTHO_BUILD_MANIFEST": "hfbtho_cpu.build-manifest.json",
            },
            "gpu": {
                "BUILDDIR": f"build/{gpu_flavor}",
                "OBJDIR": f"build/{gpu_flavor}/obj",
                "MODDIR": f"build/{gpu_flavor}/mod",
                "CONFIG_STAMP": f"build/{gpu_flavor}/.compile-config",
                "LINK_CONFIG_STAMP": f"build/{gpu_flavor}/.link-config",
                "FLAVOR_EXE": f"build/{gpu_flavor}/hfbtho_gpu",
                "FLAVOR_SHARED_LIB": f"build/{gpu_flavor}/lib/libhfbtho_gpu.so",
                "FLAVOR_STATIC_LIB": f"build/{gpu_flavor}/lib/libhfbtho_gpu.a",
                "MODE_SHARED_LIB": "lib/libhfbtho_gpu.so",
                "MODE_STATIC_LIB": "lib/libhfbtho_gpu.a",
                "HFBTHO_EXE": "hfbtho_gpu",
                "HFBTHO_BUILD_MANIFEST": "hfbtho_gpu.build-manifest.json",
            },
        }
        for kind, database in (("cpu", cpu_database), ("gpu", gpu_database)):
            with self.subTest(kind=kind):
                for variable, value in expected[kind].items():
                    self.assertEqual(self.make_variable(database, variable), value)

                objects = self.make_variable(database, "HFBTHO_BUILD_OBJECTS").split()
                self.assertTrue(objects)
                self.assertTrue(all(item.startswith(expected[kind]["OBJDIR"] + "/") for item in objects))

        cpu_objects = self.make_variable(cpu_database, "HFBTHO_BUILD_OBJECTS").split()
        gpu_objects = self.make_variable(gpu_database, "HFBTHO_BUILD_OBJECTS").split()
        self.assertIn(f"build/{cpu_flavor}/obj/hfbtho_gpu_cpu_stub.o", cpu_objects)
        self.assertNotIn(f"build/{cpu_flavor}/obj/hfbtho_gpu_kernels.o", cpu_objects)
        self.assertIn(f"build/{gpu_flavor}/obj/hfbtho_gpu_kernels.o", gpu_objects)
        self.assertNotIn(f"build/{gpu_flavor}/obj/hfbtho_gpu_cpu_stub.o", gpu_objects)

        cpu_sources = set(self.make_variable(cpu_database, "HFBTHO_COMPILED_SOURCES").split())
        gpu_sources = set(self.make_variable(gpu_database, "HFBTHO_COMPILED_SOURCES").split())
        self.assertSetEqual(
            {"hfbtho_gpu_cpu_stub.c", "hfbtho_gpu_abi.h", "hfbtho_gpu_abi.inc"},
            {item for item in cpu_sources if item.startswith("hfbtho_gpu_") and not item.endswith(".f90")},
        )
        self.assertIn("hfbtho_gpu_kernels.cu", gpu_sources)
        self.assertNotIn("hfbtho_gpu_cpu_stub.c", gpu_sources)
        self.assertNotIn("hfbtho_gpu_abi.inc", gpu_sources)

        cpu_omp_database = self.make_database(
            USE_GPU=0,
            USE_MPI=0,
            USE_OPENMP=1,
            READ_FUNCTIONAL=0,
        )
        for variable in ("BUILDDIR", "FLAVOR_EXE", "FLAVOR_SHARED_LIB", "FLAVOR_STATIC_LIB"):
            with self.subTest(variable=variable, flavor="cpu-omp1"):
                self.assertNotEqual(
                    self.make_variable(cpu_database, variable),
                    self.make_variable(cpu_omp_database, variable),
                )
        for variable in ("HFBTHO_EXE", "MODE_SHARED_LIB", "MODE_STATIC_LIB"):
            with self.subTest(variable=variable, publication="cpu-compatible"):
                self.assertEqual(
                    self.make_variable(cpu_database, variable),
                    self.make_variable(cpu_omp_database, variable),
                )

        optional_database = self.make_database(
            USE_GPU=0,
            USE_MPI=1,
            USE_OPENMP=0,
            READ_FUNCTIONAL=1,
        )
        optional_sources = set(self.make_variable(optional_database, "HFBTHO_COMPILED_SOURCES").split())
        self.assertIn("hfbtho_large_scale.f90", optional_sources)
        self.assertIn("hfbtho_read_functional.f90", optional_sources)

        makefile = (ROOT / "code" / "src" / "Makefile").read_text()
        self.assertIn("override SHELL := /bin/bash", makefile)
        self.assertIn("override .SHELLFLAGS := -eu -o pipefail -c", makefile)
        self.assertIn("override BACKEND_CPPFLAGS := -UUSE_GPU", makefile)
        self.assertIn("override BACKEND_CPPFLAGS += -DUSE_GPU=1", makefile)
        self.assertNotIn("BACKEND_CPPFLAGS += -DUSE_GPU=0", makefile)
        self.assertIn("GOGNY_HYPER ?= 1", makefile)
        self.assertIn("-UGOGNY_HYPER -DGOGNY_HYPER=$(GOGNY_HYPER)", makefile)
        self.assertIn("-UGOGNY_SYMMETRIES -DGOGNY_SYMMETRIES=$(GOGNY_SYMMETRIES)", makefile)
        self.assertIn("-UDO_PES -DDO_PES=$(DO_PES)", makefile)
        self.assertIn("$(eval $(object_variable) := $(addprefix $(OBJDIR)/,$($(object_variable))))", makefile)
        self.assertIn('-J"$(abspath $(MODDIR))" -I"$(abspath $(MODDIR))"', makefile)
        self.assertIn(
            "$(HFBTHO_OPENMP_OBJECTS): private override FFLAGS += $(OPENMP_COMPILE_FLAGS)",
            makefile,
        )

        top_makefile = (ROOT / "code" / "Makefile").read_text()
        for selector in (
            "USE_OPENMP",
            "USE_MPI",
            "READ_FUNCTIONAL",
            "DO_PES",
            "DO_MASSTABLE",
            "DRIP_LINES",
            "GOGNY_SYMMETRIES",
            "GOGNY_HYPER",
            "USE_QRPA",
            "USE_ESSL",
        ):
            with self.subTest(selector=selector, top_level_export=True):
                self.assertRegex(top_makefile, rf"(?m)^export {selector}$")

        legacy_transform_database = self.make_database(
            USE_GPU=0,
            USE_MPI=0,
            USE_OPENMP=0,
            READ_FUNCTIONAL=0,
            GOGNY_HYPER=0,
        )
        self.assertNotEqual(
            self.make_variable(cpu_database, "BUILDDIR"),
            self.make_variable(legacy_transform_database, "BUILDDIR"),
        )
        self.assertTrue(
            self.make_variable(legacy_transform_database, "BUILDDIR").endswith(
                "-sym1-hyper0-qrpa0-essl0"
            )
        )

    def test_mode_static_library_is_recreated_atomically_from_an_empty_archive(self) -> None:
        makefile = (ROOT / "code" / "src" / "Makefile").read_text()
        rule = re.search(
            r"^\$\(FLAVOR_STATIC_LIB\):[^\n]*\n(?P<recipe>(?:\t[^\n]*\n)+)",
            makefile,
            re.MULTILINE,
        )
        self.assertIsNotNone(rule)
        assert rule is not None
        recipe = rule.group("recipe")
        remove_at = recipe.index('rm -f -- "$$tmp";')
        archive_at = recipe.index('$(AR) $(STATIC_ARFLAGS) "$$tmp"')
        publish_at = recipe.index('mv -f -- "$$tmp" "$@"')
        self.assertLess(remove_at, archive_at)
        self.assertLess(archive_at, publish_at)
        self.assertIn('$@.tmp.$$$$', recipe)
        self.assertNotIn('$(AR) $(STATIC_ARFLAGS) "$@"', recipe)

    def test_failed_compiler_cannot_publish_or_reuse_a_partial_object(self) -> None:
        src_dir = ROOT / "code" / "src"
        makefile = (src_dir / "Makefile").read_text()
        self.assertIn(".DELETE_ON_ERROR:", makefile)
        compile_rules = (
            ("$(OBJDIR)/%.o: %.cu", "$(OBJDIR)/%.o: %.f90"),
            ("$(OBJDIR)/%.o: %.f90", "$(OBJDIR)/%.o: %.F90"),
            ("$(OBJDIR)/%.o: %.F90", "# Keep the checked-in ABI table"),
            ("$(HFBTHO_GPU_CPU_STUB_OBJ):", "# Native process-wide audit lock"),
            ("$(HFBTHO_AUDIT_LOCK_OBJ):", "# HFBTHO: flavor-owned executable"),
        )
        for start_marker, end_marker in compile_rules:
            with self.subTest(rule=start_marker):
                block = makefile[makefile.index(start_marker) : makefile.index(end_marker)]
                self.assertEqual(block.count('-o "$$tmp"'), 2)
                self.assertEqual(block.count('mv -f -- "$$tmp" "$(abspath $@)"'), 2)
                self.assertNotIn('-o "$(abspath $@)"', block)

        with tempfile.TemporaryDirectory(prefix=".hfbtho-compile-failure-", dir=src_dir) as temporary:
            work = Path(temporary)
            compiler = work / "fake-compiler"
            log = work / "calls.log"
            compiler.write_text(
                f"#!{sys.executable}\n"
                "import os, pathlib, sys\n"
                "args = sys.argv[1:]\n"
                "if '--version' in args:\n"
                "    print('hfbtho fake compiler 1.0')\n"
                "    raise SystemExit(0)\n"
                "output = pathlib.Path(args[args.index('-o') + 1])\n"
                "output.write_bytes(b'partial-object\\n')\n"
                f"with pathlib.Path({str(log)!r}).open('a', encoding='utf-8') as handle:\n"
                "    handle.write(str(output) + '\\n')\n"
                "if os.environ.get('HFBTHO_FAKE_COMPILER_FAIL') == '1':\n"
                "    raise SystemExit(23)\n"
                "output.write_bytes(b'complete-object\\n')\n",
                encoding="utf-8",
            )
            compiler.chmod(0o755)
            target = work / "obj" / "hfbtho_version.o"
            stamp = work / "compile.config"
            command = [
                "make",
                "--no-print-directory",
                "-f",
                "Makefile",
                str(target),
                "USE_GPU=0",
                "USE_MPI=0",
                "USE_OPENMP=0",
                "READ_FUNCTIONAL=0",
                f"OBJDIR={work / 'obj'}",
                f"MODDIR={work / 'mod'}",
                f"CONFIG_STAMP={stamp}",
                "LINK_CONFIG_STAMP=",
                f"HFBTHO_BUILD_OBJECTS={target}",
                "HFBTHO_COMPILED_SOURCES=hfbtho_version.f90",
                f"FORTRAN_MPI={compiler}",
                "LEGACY_SOURCE_MODS=",
                "HFBTHO_BUILD_LOCK_HELD=1",
            ]
            failing_env = {**os.environ, "HFBTHO_FAKE_COMPILER_FAIL": "1"}
            failed = subprocess.run(
                command,
                cwd=src_dir,
                env=failing_env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            self.assertNotEqual(failed.returncode, 0)
            self.assertFalse(target.exists(), "failed compiler published its output")
            self.assertEqual(list(work.rglob("*.tmp.*")), [])

            succeeded = subprocess.run(
                command,
                cwd=src_dir,
                env={**os.environ, "HFBTHO_FAKE_COMPILER_FAIL": "0"},
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            self.assertEqual(succeeded.returncode, 0, succeeded.stderr)
            self.assertEqual(target.read_bytes(), b"complete-object\n")
            self.assertEqual(len(log.read_text().splitlines()), 2)
            self.assertEqual(list(work.rglob("*.tmp.*")), [])

    def test_flavor_publication_is_a_to_b_to_a_safe_and_cpu_gpu_concurrent(self) -> None:
        src_dir = ROOT / "code" / "src"
        # One publication deliberately captures the large dirty-tree source
        # fingerprint three times in its locked manifest-helper call. On the
        # supported /mnt workspace that takes roughly 12 seconds without I/O
        # contention; the global lock serializes concurrent CPU/GPU publishers,
        # which can therefore exceed the old 30-second per-process timeout.
        publication_timeout = 90
        source_lists = {
            use_gpu: self.make_variable(
                self.make_database(
                    USE_GPU=use_gpu,
                    USE_MPI=0,
                    USE_OPENMP=0,
                    READ_FUNCTIONAL=0,
                    GPU_ARCH=86,
                ),
                "HFBTHO_COMPILED_SOURCES",
            )
            for use_gpu in (0, 1)
        }

        def publication_command(
            use_gpu: int,
            source: Path,
            public: Path,
            *,
            use_openmp: int = 0,
            publication_lock: Path | None = None,
        ) -> list[str]:
            manifest = public.with_name(public.name + ".build-manifest.json")
            flavor_shared = source.with_name(source.name + ".shared.so")
            flavor_static = source.with_name(source.name + ".static.a")
            flavor_shared.write_bytes(source.read_bytes())
            flavor_static.write_bytes(source.read_bytes())
            mode_shared = public.with_name(public.name + ".mode.so")
            mode_static = public.with_name(public.name + ".mode.a")
            generic_shared = public.with_name(public.name + ".generic.so")
            generic_static = public.with_name(public.name + ".generic.a")
            command = [
                "make",
                "--no-print-directory",
                "-f",
                "Makefile",
                str(manifest),
                f"USE_GPU={use_gpu}",
                "USE_MPI=0",
                f"USE_OPENMP={use_openmp}",
                "READ_FUNCTIONAL=0",
                "HFBTHO_BUILD_LOCK_HELD=1",
                "GPU_ARCH=86",
                f"FLAVOR_EXE={source}",
                f"FLAVOR_SHARED_LIB={flavor_shared}",
                f"FLAVOR_STATIC_LIB={flavor_static}",
                f"HFBTHO_EXE={public}",
                f"HFBTHO_BUILD_MANIFEST={manifest}",
                f"MODE_SHARED_LIB={mode_shared}",
                f"MODE_STATIC_LIB={mode_static}",
                f"GENERIC_SHARED_ALIAS={generic_shared}",
                f"GENERIC_STATIC_ALIAS={generic_static}",
                f"GLOBAL_PUBLICATION_LOCK={public.parent / 'global-publication.lock'}",
                "HFBTHO_BUILD_OBJECTS=",
                "HFBTHO_LIBRARY_OBJECTS=",
                f"HFBTHO_COMPILED_SOURCES={source_lists[use_gpu]}",
                "CONFIG_STAMP=",
                "LINK_CONFIG_STAMP=",
            ]
            if publication_lock is not None:
                command.append(f"PUBLICATION_LOCK={publication_lock}")
            return command

        def run_publication(use_gpu: int, source: Path, public: Path) -> None:
            result = subprocess.run(
                publication_command(use_gpu, source, public),
                cwd=src_dir,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stderr)

        with tempfile.TemporaryDirectory(prefix=".hfbtho-publication-", dir=src_dir) as temporary:
            work = Path(temporary)
            source_a = work / "flavor-a"
            source_b = work / "flavor-b"
            public = work / "hfbtho_cpu"
            source_a.write_bytes(b"flavor-a\n")
            source_b.write_bytes(b"flavor-b\n")
            os.utime(source_a, (1, 1))
            os.utime(source_b, (2, 2))

            run_publication(0, source_a, public)
            self.assertEqual(public.read_bytes(), b"flavor-a\n")
            run_publication(0, source_b, public)
            self.assertEqual(public.read_bytes(), b"flavor-b\n")
            self.assertLess(source_a.stat().st_mtime_ns, public.stat().st_mtime_ns)
            run_publication(0, source_a, public)
            self.assertEqual(public.read_bytes(), b"flavor-a\n")
            manifest = json.loads(
                public.with_name(public.name + ".build-manifest.json").read_text()
            )
            self.assertEqual(manifest["build_config"]["BUILD_KIND"], "cpu")
            self.assertEqual(
                manifest["build_flavor"],
                "cpu-omp0-mpi0-read0" + DEFAULT_PHYSICS_FLAVOR_SUFFIX,
            )

            cpu_source = work / "cpu-flavor"
            gpu_source = work / "gpu-flavor"
            cpu_public = work / "concurrent-hfbtho_cpu"
            gpu_public = work / "concurrent-hfbtho_gpu"
            cpu_source.write_bytes(b"cpu\n")
            gpu_source.write_bytes(b"gpu\n")
            processes = [
                subprocess.Popen(
                    publication_command(0, cpu_source, cpu_public),
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                ),
                subprocess.Popen(
                    publication_command(1, gpu_source, gpu_public),
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                ),
            ]
            for process in processes:
                stdout, stderr = process.communicate(timeout=publication_timeout)
                self.assertEqual(process.returncode, 0, stdout + stderr)
            self.assertEqual(cpu_public.read_bytes(), b"cpu\n")
            self.assertEqual(gpu_public.read_bytes(), b"gpu\n")
            for kind, published in (("cpu", cpu_public), ("gpu", gpu_public)):
                sidecar = published.with_name(published.name + ".build-manifest.json")
                self.assertEqual(json.loads(sidecar.read_text())["build_config"]["BUILD_KIND"], kind)

            # Force the old false-pass interleaving: publisher A has replaced the
            # public binary but sleeps before hashing it; publisher B then tries to
            # publish a different CPU flavor.  The per-backend lock must keep B out
            # until A's sidecar is complete, after which B publishes a coherent pair.
            fake_bin = work / "fake-bin"
            fake_bin.mkdir()
            race_marker = work / "publisher-a-in-manifest-helper"
            python_wrapper = fake_bin / "python3"
            python_wrapper.write_text(
                f"#!{sys.executable}\n"
                "import os, pathlib, sys, time\n"
                "args = sys.argv[1:]\n"
                "flavor = args[args.index('--build-flavor') + 1] if '--build-flavor' in args else ''\n"
                f"marker = pathlib.Path({str(race_marker)!r})\n"
                f"if flavor == {'cpu-omp0-mpi0-read0' + DEFAULT_PHYSICS_FLAVOR_SUFFIX!r}:\n"
                "    marker.touch()\n"
                "    time.sleep(1.0)\n"
                f"os.execv({sys.executable!r}, [{sys.executable!r}, *args])\n",
                encoding="utf-8",
            )
            python_wrapper.chmod(0o755)
            race_source_a = work / "race-cpu-omp0"
            race_source_b = work / "race-cpu-omp1"
            race_public = work / "race-hfbtho_cpu"
            race_lock = work / "race-cpu-publication.lock"
            race_source_a.write_bytes(b"race-a\n")
            race_source_b.write_bytes(b"race-b\n")
            race_env = {**os.environ, "PATH": str(fake_bin) + os.pathsep + os.environ["PATH"]}
            publisher_a = subprocess.Popen(
                publication_command(
                    0,
                    race_source_a,
                    race_public,
                    use_openmp=0,
                    publication_lock=race_lock,
                ),
                cwd=src_dir,
                env=race_env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            deadline = time.monotonic() + publication_timeout
            while not race_marker.exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue(race_marker.exists(), "publisher A never entered manifest generation")
            publisher_b = subprocess.Popen(
                publication_command(
                    0,
                    race_source_b,
                    race_public,
                    use_openmp=1,
                    publication_lock=race_lock,
                ),
                cwd=src_dir,
                env=race_env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            for process in (publisher_a, publisher_b):
                stdout, stderr = process.communicate(timeout=publication_timeout)
                self.assertEqual(process.returncode, 0, stdout + stderr)
            published_bytes = race_public.read_bytes()
            self.assertIn(published_bytes, (b"race-a\n", b"race-b\n"))
            race_sidecar = race_public.with_name(race_public.name + ".build-manifest.json")
            verified = hfbtho_build_manifest.load_verified_manifest(
                race_sidecar,
                root=ROOT,
                binary=race_public,
                expected_build_kind="cpu",
            )
            expected_openmp = "0" if published_bytes == b"race-a\n" else "1"
            self.assertEqual(verified["build_config"]["USE_OPENMP"], expected_openmp)
            self.assertEqual(list(work.rglob("*.tmp.*")), [])

    def test_compile_and_link_stamps_capture_every_effective_override(self) -> None:
        src_dir = ROOT / "code" / "src"
        with tempfile.TemporaryDirectory(prefix=".hfbtho-stamps-", dir=src_dir) as temporary:
            work = Path(temporary)
            compile_stamp = work / "compile.config"
            link_stamp = work / "link.config"
            compiled_source = work / "compiled-input.f90"
            compiled_source.write_text("program stamp_a\nend program stamp_a\n")

            def version_tool(name: str) -> Path:
                path = work / name
                path.write_text(
                    f"#!{sys.executable}\n"
                    "import sys\n"
                    "if '--version' in sys.argv[1:]:\n"
                    "    print('hfbtho stamp tool 1.0')\n"
                    "    raise SystemExit(0)\n"
                    "raise SystemExit(2)\n",
                    encoding="utf-8",
                )
                path.chmod(0o755)
                return path

            test_fortran = version_tool("test-fortran")
            test_nvcc = version_tool("test-nvcc")
            test_cc = version_tool("test-cc")
            test_cc_2 = version_tool("test-cc-2")
            assignments = {
                "USE_GPU": 0,
                "USE_MPI": 0,
                "USE_OPENMP": 0,
                "READ_FUNCTIONAL": 0,
                "DO_PES": 0,
                "DO_MASSTABLE": 0,
                "DRIP_LINES": 0,
                "GOGNY_SYMMETRIES": 1,
                "GOGNY_HYPER": 1,
                "USE_QRPA": 0,
                "USE_ESSL": 0,
                "COMPILER": "TEST_FAMILY",
                "FORTRAN_MPI": test_fortran,
                "NVC": test_nvcc,
                "CC": test_cc,
                "FFLAGS": "-O0 -f-test",
                "FORMAT_F90": "-ffree-test",
                "OPTIONS": "-DSTAMP_TEST=1",
                "BACKEND_CPPFLAGS": "-UUSE_GPU -DSTAMP_BACKEND=1",
                "CUDA_FLAGS": "-cuda-flags-test",
                "CUDA_GENCODE": "-cuda-gencode-test",
                "CUDA_BACKEND_CPPFLAGS": "-DCUDA_BACKEND_TEST=1",
                "GPU_CPU_STUB_CFLAGS": "-O0 -fPIC -stub-test",
                "LINEAR_ALGEBRA": "-ltest-lapack",
                "CUDA_LIBS": "-ltest-cuda",
                "OPENMP_LDFLAGS": "-openmp-link-test",
                "AR": "test-ar",
                "STATIC_ARFLAGS": "rcs-test",
                "CONFIG_STAMP": compile_stamp,
                "LINK_CONFIG_STAMP": link_stamp,
                "OBJDIR": work / "obj",
                "MODDIR": work / "mod",
                "LEGACY_SOURCE_MODS": "",
                "HFBTHO_COMPILED_SOURCES": compiled_source,
            }
            canonical_backend_cppflags = hfbtho_build_manifest.expected_backend_cppflags(
                {name: str(value) for name, value in assignments.items()}
            )

            def run_stamp(target: Path, **overrides: object) -> None:
                effective = {**assignments, **overrides}
                result = subprocess.run(
                    [
                        "make",
                        "--no-print-directory",
                        "-f",
                        "Makefile",
                        str(target),
                        *(f"{name}={value}" for name, value in effective.items()),
                    ],
                    cwd=src_dir,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    check=False,
                )
                self.assertEqual(result.returncode, 0, result.stderr)

            run_stamp(compile_stamp)
            compile_text = compile_stamp.read_text()
            for expected_line in (
                "BUILD_KIND=cpu",
                "BUILD_FLAVOR=cpu-omp0-mpi0-read0" + DEFAULT_PHYSICS_FLAVOR_SUFFIX,
                "COMPILER=TEST_FAMILY",
                f"FORTRAN_MPI={test_fortran}",
                f"NVC={test_nvcc}",
                f"CC={test_cc}",
                "DO_PES=0",
                "DO_MASSTABLE=0",
                "DRIP_LINES=0",
                "GOGNY_SYMMETRIES=1",
                "GOGNY_HYPER=1",
                "USE_QRPA=0",
                "USE_ESSL=0",
                "FFLAGS=-O0 -f-test",
                "FORMAT_F90=-ffree-test",
                "OPTIONS=-DSTAMP_TEST=1",
                f"BACKEND_CPPFLAGS={canonical_backend_cppflags}",
                "CUDA_FLAGS=-cuda-flags-test",
                "CUDA_GENCODE=-cuda-gencode-test",
                "CUDA_BACKEND_CPPFLAGS=-DHFBTHO_GPU_ARCH=86",
                "GPU_CPU_STUB_CFLAGS=-O0 -fPIC -stub-test",
                "GPU_ABI_GENERATOR=../../tools/generate_hfbtho_gpu_abi.py",
                "OPENMP_SCOPE=off",
                "OPENMP_COMPILE_FLAGS=",
                "HFBTHO_OPENMP_OBJECTS=",
            ):
                self.assertIn(expected_line + "\n", compile_text)
            self.assertNotIn("STAMP_BACKEND", compile_text)
            self.assertNotIn("CUDA_BACKEND_TEST", compile_text)
            original_mtime = compile_stamp.stat().st_mtime_ns
            run_stamp(compile_stamp)
            self.assertEqual(compile_stamp.stat().st_mtime_ns, original_mtime)

            original_source_stat = compiled_source.stat()
            original_stamp_text = compile_stamp.read_text()
            compiled_source.write_text("program stamp_b\nend program stamp_b\n")
            os.utime(
                compiled_source,
                ns=(original_source_stat.st_atime_ns, original_source_stat.st_mtime_ns),
            )
            run_stamp(compile_stamp)
            self.assertNotEqual(compile_stamp.read_text(), original_stamp_text)
            self.assertIn(f"COMPILED_SOURCE_SHA256[{compiled_source}]=", compile_stamp.read_text())

            run_stamp(compile_stamp, CC=test_cc_2)
            self.assertIn(f"CC={test_cc_2}\n", compile_stamp.read_text())

            run_stamp(link_stamp)
            link_text = link_stamp.read_text()
            for expected_line in (
                f"FORTRAN_MPI={test_fortran}",
                "DO_PES=0",
                "DO_MASSTABLE=0",
                "DRIP_LINES=0",
                "GOGNY_SYMMETRIES=1",
                "GOGNY_HYPER=1",
                "USE_QRPA=0",
                "USE_ESSL=0",
                "FFLAGS=-O0 -f-test",
                "FORMAT_F90=-ffree-test",
                "OPTIONS=-DSTAMP_TEST=1",
                f"BACKEND_CPPFLAGS={canonical_backend_cppflags}",
                "LINEAR_ALGEBRA=-ltest-lapack",
                "CUDA_LIBS=-ltest-cuda",
                "OPENMP_LDFLAGS=",
                "AR=test-ar",
                "STATIC_ARFLAGS=rcs-test",
            ):
                self.assertIn(expected_line + "\n", link_text)
            self.assertNotIn("STAMP_BACKEND", link_text)
            self.assertNotIn("openmp-link-test", compile_text + link_text)
            self.assertEqual(list(work.rglob("*.tmp.*")), [])

    def test_cpu_fail_fast_stub_covers_every_fortran_gpu_binding(self) -> None:
        bridge = (ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90").read_text()
        abi_table = (ROOT / "code" / "src" / "hfbtho_gpu_abi.inc").read_text()

        bind_names = re.findall(
            r'Bind\s*\(\s*C\s*,\s*Name\s*=\s*["\']([^"\']+)',
            bridge,
            re.IGNORECASE,
        )
        stub_names = re.findall(
            r"HFBTHO_GPU_ABI\([^,]+,\s*(gpu_[A-Za-z0-9_]+)\s*,",
            abi_table,
        )

        self.assertTrue(bind_names)
        self.assertEqual(len(bind_names), len(set(bind_names)), "duplicate Fortran BIND(C) names")
        self.assertEqual(len(stub_names), len(set(stub_names)), "duplicate CPU GPU-trap symbols")
        self.assertSetEqual(set(bind_names), set(stub_names))

    def test_gpu_init_has_one_status_abi_and_solver_fails_closed_on_rejection(self) -> None:
        bridge = (ROOT / "code" / "src" / "hfbtho_gpu_bridge.f90").read_text()
        self.assertRegex(
            bridge,
            r'Integer\(C_Int\) Function gpu_init\(device_id\) Bind\(C, Name="gpu_init"\)\s+'
            r"Use Iso_C_Binding\s+Integer\(C_Int\), Value :: device_id\s+End Function gpu_init",
        )

        kernels = (ROOT / "code" / "src" / "hfbtho_gpu_kernels.cu").read_text()
        init_match = re.search(
            r"^int gpu_init\(int device_id\) \{(?P<body>.*?)^\}",
            kernels,
            re.MULTILINE | re.DOTALL,
        )
        self.assertIsNotNone(init_match)
        assert init_match is not None
        init_body = init_match.group("body")
        # The six fail-closed exits cover a quarantined context plus each CUDA
        # discovery/selection/context/property failure.
        self.assertEqual(init_body.count("return 0;"), 6)
        self.assertEqual(init_body.count("return 1;"), 1)
        self.assertIn("hfbtho_gpu_cuda_context_is_quarantined()", init_body)
        self.assertIn("cudaGetDeviceCount(&device_count)", init_body)
        self.assertIn("cudaSetDevice(device_id)", init_body)
        self.assertIn("cudaFree(0)", init_body)
        self.assertIn("[HFBTHO_GPU_BACKEND]", init_body)
        self.assertIn("fallback=0", init_body)

        solver = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text()
        startup = re.search(
            r"gpu_init_status = gpu_init\(0_C_Int\)(?P<body>.*?)#endif",
            solver,
            re.DOTALL,
        )
        self.assertIsNotNone(startup)
        assert startup is not None
        startup_body = startup.group("body")
        self.assertIn("If(gpu_init_status /= 1_C_Int) Then", startup_body)
        self.assertIn("gpu_runtime_policy_record_backend(.False., .False.", startup_body)
        self.assertIn("cuda_backend_initialization_failed", startup_body)

        # Backend probing now precedes the transactional workload-owner commit.
        # AUTO may explicitly commit a CPU fallback, while REQUIRED reaches the
        # common failed-commit gate and returns a nonzero solver error.  Requiring
        # an inline return inside the CUDA preprocessor arm would bypass that
        # ownership transaction and make AUTO fallback unauditable.
        self.assertIn(
            "Else If(policy_valid .And. requested_mode == HFBTHO_GPU_MODE_AUTO) Then",
            solver,
        )
        failed_commit = solver.index("If(.Not. workload_commit_success) Then")
        audit_commit = solver.index(
            "Call gpu_workload_plan_audit_selection(backend_init_attempted)"
        )
        self.assertLess(failed_commit, audit_commit)
        failed_commit_body = solver[failed_commit:audit_commit]
        self.assertIn("ierror_flag=ierror_flag+1", failed_commit_body)
        self.assertIn("gpu_runtime_policy_requires_gpu()", failed_commit_body)
        self.assertIn(
            "STOP: required CUDA workload owner could not be committed",
            failed_commit_body,
        )
        self.assertIn("Return", failed_commit_body)

    def test_solver_errors_reach_a_nonzero_program_exit_and_cpu_gpu_calls_abort(self) -> None:
        library = (ROOT / "code" / "src" / "hfbtho_library.f90").read_text()
        self.assertIn("Call HFBTHO_DFT_SOLVER(filename_binary)", library)
        self.assertGreaterEqual(library.count("task_error = 1"), 2)

        main = (ROOT / "code" / "src" / "hfbtho_main.f90").read_text()
        self.assertGreaterEqual(main.count("task_error,ierror_flag, &"), 2)
        self.assertIn("If(task_error /= 0 .Or. ierror_flag /= 0) Error Stop 1", main)
        self.assertGreater(
            main.index("If(task_error /= 0 .Or. ierror_flag /= 0) Error Stop 1"),
            main.index("Call Main_Program"),
        )

        stub = (ROOT / "code" / "src" / "hfbtho_gpu_cpu_stub.c").read_text()
        abi_table = (ROOT / "code" / "src" / "hfbtho_gpu_abi.inc").read_text()
        self.assertIn("#define HFBTHO_GPU_ABI(return_type, name, parameters, unused_parameters)", stub)
        self.assertIn("static _Noreturn void gpu_cpu_fail_fast(const char *name)", stub)
        self.assertIn("CPU build attempted GPU ABI call: %s", stub)
        self.assertIn("abort();", stub)
        self.assertIn("HFBTHO_GPU_ABI(int, gpu_init,", abi_table)
        self.assertNotIn("return 0", stub)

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
        self.assertIn("override OPENMP_LDFLAGS := -fopenmp", makefile)
        self.assertIn("override OPENMP_SCOPE := projection", makefile)
        self.assertIn(
            "$(HFBTHO_OPENMP_OBJECTS): private override FFLAGS += $(OPENMP_COMPILE_FLAGS)",
            makefile,
        )
        for object_variable in (
            "HFBTHO_UTILITIES_OBJ",
            "HFBTHO_UNEDF_OBJ",
            "HFBTHO_VERSION_OBJ",
            "HFBTHO_VARIABLES_OBJ",
            "HFBTHO_MATH_OBJ",
            "HFBTHO_GAUSS_OBJ",
            "HFBTHO_GPU_BRIDGE_OBJ",
            "HFBTHO_GPU_STATE_OBJ",
            "HFBTHO_MULTIPOLE_MOMENTS_OBJ",
            "HFBTHO_FISSION_OBJ",
            "HFBTHO_PROJECTIONS_OBJ",
        ):
            self.assertIn(f"$({object_variable})", makefile)
        compile_rules = makefile[
            makefile.index("$(OBJDIR)/%.o: %.f90") : makefile.index(
                "# Keep the checked-in ABI table"
            )
        ]
        self.assertNotIn("$(OPENMP_LDFLAGS)", compile_rules)

        projection = (ROOT / "code" / "src" / "hfbtho_projections.f90").read_text()
        self.assertNotIn("THREADPRIVATE(nz_sim", projection)
        self.assertNotIn("THREADPRIVATE(xl_ihil", projection)
        self.assertIn("Do iphin_iphip=1,maxphi*maxphi", projection)
        self.assertIn("FIRSTPRIVATE(cou_rotated_tmp,rotated_ro_tmp)", projection)


if __name__ == "__main__":
    unittest.main()
