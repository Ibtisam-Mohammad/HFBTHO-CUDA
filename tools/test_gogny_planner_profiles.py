#!/usr/bin/env python3
"""Regression tests for Gogny campaign profile planning."""

from __future__ import annotations

import tempfile
import sys
import unittest
from pathlib import Path


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools" / "gogny_truth_set_broad_matrix_manifest.json"
CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"


class GognyPlannerProfileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.cases = {case.name: case for case in gogny_truth_set.load_cases(MANIFEST)}
        cls.catalog = gogny_truth_set.load_reference_catalog(CATALOG)

    def test_stream4_fast_large_profile_uses_queue_balance_for_eligible_large_case(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["zr100_n20_gogny_nocoul"],
            "stream4-fast-large-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "4")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_ALL"], "1")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_FINAL_EXPECT"], "1")
        self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_SELECT", env)
        self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_NTH", env)
        self.assertNotIn("HFBTHO_HFBDIAG_SKIP_ZERO_MATRIX", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_HEAVY_FIRST", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_GLOBAL_BUILD", env)

    def test_stable_core_large_profile_uses_promoted_stream8_queue_balance(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["zr100_n20_gogny_nocoul"],
            "stable-core",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
        self.assertEqual(plan.support_tier, "promoted-default-gpu-with-large-branch-limits")
        self.assertIn("stream8", plan.note)
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "8")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_ALL"], "1")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED"], "1")
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_HEAVY_FIRST", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_GLOBAL_BUILD", env)

    def test_direct_large_expect_mode_uses_promoted_large_d1s_env(self) -> None:
        env = gogny_truth_set.case_mode_env(
            "gpu-large-device-expect-audit",
            self.cases["sn120_n20_gogny_data"],
        )
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_GPU_FIELD"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_FINAL_EXPECT"], "1")
        self.assertEqual(env["HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED"], "1")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "8")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_ALL"], "1")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE"], "1")

    def test_direct_large_expect_mode_keeps_small_d1s_boundary_unpromoted(self) -> None:
        env = gogny_truth_set.case_mode_env(
            "gpu-large-device-expect-audit",
            self.cases["cr50_d1s_n08_nocoul_data"],
        )
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", env)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED", env)

    def test_stream4_fast_large_profile_keeps_fallback_cases_stream4_only(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["ca49_weak_pairing"],
            "stream4-fast-large-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(env["HFBTHO_HFBDIAG_BATCH_STREAMS"], "4")
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_ALL", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE", env)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_FINAL_EXPECT", env)
        self.assertNotIn("HFBTHO_HFBDIAG_SKIP_ZERO_MATRIX", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_QUEUE_HEAVY_FIRST", env)
        self.assertNotIn("HFBTHO_HFBDIAG_BATCH_GLOBAL_BUILD", env)

    def test_icou1_coulomb_substitution_remains_branch_specific_audit(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_p1"],
            "stream4-fast-large-candidate",
            self.catalog,
        )
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-substitution-icou1")
        self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
        self.assertFalse(plan.fallback_expected)
        self.assertIn("not default promotion evidence", plan.note)
        self.assertIsNotNone(plan.reference_root)
        self.assertIn("hfb276_cr50_icou_p1p2_current_cpu_repeat2", str(plan.reference_root))

    def test_stable_core_promotes_icou2_final_expect_chain_by_default(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_p2"],
            "stable-core",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-substitution-icou2-final-expect")
        self.assertEqual(plan.support_tier, "promoted-default-gpu-with-branch-limits")
        self.assertFalse(plan.fallback_expected)
        self.assertIn("branch-limited source-default", plan.note)
        self.assertIn("source-default", plan.note)
        self.assertNotIn("HFBTHO_HFB300_ICOUP2_FINAL_EXPECT", env)
        self.assertNotIn("HFBTHO_HFB294_ICOUP2_GPU_VC_TAKEOVER", env)
        self.assertNotIn("HFBTHO_HFB295_ICOUP2_VC_PROFILE", env)
        self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_SELECT", env)
        self.assertIsNotNone(plan.reference_root)
        self.assertIn("hfb276_cr50_icou_p1p2_current_cpu_repeat2", str(plan.reference_root))

    def test_stable_core_uses_resident_audit_chain_for_small_nocoul_preflight_blocker(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_nocoul_data"],
            "stable-core",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "small-d1s-preflight-blocked")
        self.assertEqual(plan.support_tier, "preflight-blocked")
        self.assertTrue(plan.fallback_expected)
        self.assertFalse(plan.compare_rows)
        self.assertIn("resident GPU audit chain", plan.note)
        self.assertEqual(tuple(plan.extra_env), gogny_truth_set.SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV)
        self.assertEqual(env["HFBTHO_HFB471_SMALL_NOCOUL_FIELD_TAKEOVER"], "1")
        self.assertEqual(env["HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD"], "1")
        self.assertEqual(env["HFBTHO_HFB487_SMALL_NOCOUL_SCALAR_METADATA"], "1")
        self.assertEqual(env["HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET"], "1")
        self.assertEqual(env["HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET"], "1")

    def test_stable_core_force_family_fallback_disables_hfb755_source_default(self) -> None:
        for case_name in ("cr50_d1_n08_nocoul", "cr50_d1p_n08_nocoul", "cr50_d1n_n08_nocoul"):
            with self.subTest(case=case_name):
                plan = gogny_truth_set.resolve_campaign_plan(
                    self.cases[case_name],
                    "stable-core",
                    self.catalog,
                )
                env = dict(plan.extra_env)
                self.assertEqual(plan.mode, "gpu-audit")
                self.assertEqual(plan.capability_class, "unpromoted-gogny-force-family")
                self.assertEqual(plan.support_tier, "unpromoted-runtime-fallback")
                self.assertTrue(plan.fallback_expected)
                self.assertEqual(env["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"], "0")
                self.assertIn("HFB755 source-default chain disabled", plan.note)

    def test_manifest_mode_cannot_bypass_force_family_hfb755_fallback(self) -> None:
        original = self.cases["cr50_d1_n08_nocoul"]
        for extra_env in (
            (),
            (("HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT", "1"),),
        ):
            with self.subTest(extra_env=extra_env):
                case = gogny_truth_set.CaseSpec(
                    name=original.name,
                    namelist=original.namelist,
                    description=original.description,
                    tags=original.tags,
                    timeout_sec=original.timeout_sec,
                    plan_mode="gpu-audit",
                    extra_env=extra_env,
                )
                plan = gogny_truth_set.resolve_campaign_plan(
                    case,
                    "stable-core",
                    self.catalog,
                )
                self.assertEqual(plan.planner_source, "manifest_override")
                self.assertTrue(plan.fallback_expected)
                self.assertEqual(
                    dict(plan.extra_env)["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"],
                    "0",
                )
                self.assertIn("HFB755 source-default chain disabled", plan.note)

    def test_stable_force_family_safety_value_replaces_case_override(self) -> None:
        original = self.cases["cr50_d1_n08_nocoul"]
        case = gogny_truth_set.CaseSpec(
            name=original.name,
            namelist=original.namelist,
            description=original.description,
            tags=original.tags,
            timeout_sec=original.timeout_sec,
            extra_env=(("HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT", "1"),),
        )
        plan = gogny_truth_set.resolve_campaign_plan(case, "stable-core", self.catalog)
        self.assertEqual(
            dict(plan.extra_env)["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"],
            "0",
        )

    def test_candidate_profiles_preserve_force_family_fallback_optout(self) -> None:
        for profile in (
            "fast-large-candidate",
            "stream4-large-hfb-candidate",
            "stream4-fast-large-candidate",
        ):
            with self.subTest(profile=profile):
                plan = gogny_truth_set.resolve_campaign_plan(
                    self.cases["cr50_d1_n08_nocoul"],
                    profile,
                    self.catalog,
                )
                env = dict(plan.extra_env)
                self.assertEqual(plan.capability_class, "unpromoted-gogny-force-family")
                self.assertTrue(plan.fallback_expected)
                self.assertEqual(env["HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT"], "0")

    def test_stable_core_uses_default_gpu_field_for_plain_constrained_d1s(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["dy152_d1s_n14_q20_data"],
            "stable-core",
            self.catalog,
        )
        self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
        self.assertEqual(plan.capability_class, "constrained-d1s-field")
        self.assertEqual(plan.support_tier, "validated-default-gpu-field")
        self.assertFalse(plan.fallback_expected)
        self.assertEqual(tuple(plan.extra_env), ())
        self.assertIn("constrained D1S finite-range GPU field", plan.note)

    def test_stable_core_routes_lambda4_constraint_to_expected_fallback(self) -> None:
        case = self.cases["dy152_d1s_n14_q40_boundary"]
        metadata = gogny_truth_set.parse_namelist(case.namelist)
        self.assertEqual(metadata["active_multipole_count"], "1")
        self.assertEqual(metadata["active_multipole_lambdas"], "4")

        plan = gogny_truth_set.resolve_campaign_plan(case, "stable-core", self.catalog)
        self.assertEqual(plan.mode, "gpu-large-device-expect-audit")
        self.assertEqual(plan.capability_class, "constrained")
        self.assertEqual(plan.support_tier, "runtime-fallback-expected")
        self.assertTrue(plan.fallback_expected)
        self.assertIn("expected capability fallback", plan.note)

    def test_constrained_field_eligibility_fails_closed_on_constraint_metadata(self) -> None:
        template = """&HFBTHO_GENERAL
 number_of_shells = 14, proton_number = 66, neutron_number = 86 /
&HFBTHO_ITERATIONS
 restart_file = -1 /
&HFBTHO_FUNCTIONAL
 functional = 'D1S', type_of_coulomb = 0 /
&HFBTHO_CONSTRAINTS
 lambda_values = {lambda_values},
 lambda_active = {lambda_active} /
&HFBTHO_NECK
 set_neck_constrain = {neck_on} /
&HFBTHO_TEMPERATURE
 set_temperature = F /
"""
        cases = (
            ("q2", "1, 2, 3, 4", "0, 1, 0, 0", "F", True, True, "2", "1"),
            ("q4", "1, 2, 3, 4", "0, 0, 0, 1", "F", True, False, "4", "1"),
            ("q2_q4", "1, 2, 3, 4", "0, 1, 0, 1", "F", True, False, "2,4", "2"),
            ("missing_mapping", "1, 2", "0, 1, 0, 1", "F", False, False, "2", "2"),
            ("malformed_active", "1, 2, 3", "0, 1, nope", "F", False, False, "2", "1"),
            ("malformed_lambda", "1, 2, nope, 4", "0, 0, 1, 0", "F", False, False, "", "1"),
            ("q2_with_neck", "1, 2, 3, 4", "0, 1, 0, 0", "T", True, False, "2", "1"),
        )
        with tempfile.TemporaryDirectory() as tmp:
            for name, lambda_values, lambda_active, neck_on, valid, eligible, lambdas, count in cases:
                with self.subTest(case=name):
                    path = Path(tmp) / f"{name}.dat"
                    path.write_text(
                        template.format(
                            lambda_values=lambda_values,
                            lambda_active=lambda_active,
                            neck_on=neck_on,
                        ),
                        encoding="utf-8",
                    )
                    metadata = gogny_truth_set.parse_namelist(path)
                    self.assertEqual(metadata["active_multipole_metadata_valid"], str(valid).lower())
                    self.assertEqual(metadata["active_multipole_count"], count)
                    self.assertEqual(metadata["active_multipole_lambdas"], lambdas)
                    self.assertEqual(
                        gogny_truth_set.eligible_constrained_d1s_field_default(metadata), eligible
                    )

    def test_collective_fission_constrained_d1s_stays_unpromoted(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["dy152_d1s_n14_q20_fragments"],
            "stable-core",
            self.catalog,
        )
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "collective-or-fission")
        self.assertEqual(plan.support_tier, "unpromoted-runtime-fallback")
        self.assertTrue(plan.fallback_expected)

    def test_icou2_final_expect_profile_is_source_default_alias(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_p2"],
            "icou2-final-expect-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-substitution-icou2-final-expect")
        self.assertEqual(plan.support_tier, "promoted-default-gpu-with-branch-limits")
        self.assertFalse(plan.fallback_expected)
        self.assertIn("source-default", plan.note)
        self.assertEqual(env, {})
        self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_SELECT", env)
        self.assertNotIn("HFBTHO_LAST_BOUND_DEVICE_NTH", env)

    def test_icou2_final_expect_profile_does_not_inject_for_icou1(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_p1"],
            "icou2-final-expect-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-substitution-icou1")
        self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
        self.assertIn("fallback to stable-core", plan.note)
        self.assertNotIn("HFBTHO_HFB300_ICOUP2_FINAL_EXPECT", env)
        self.assertNotIn("HFBTHO_HFB294_ICOUP2_GPU_VC_TAKEOVER", env)

    def test_icoum4_resident_profile_injects_hfb336_chain_for_independent_case(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_m4"],
            "icou-m4-coulgauss-resident-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-gaussian-icou-4")
        self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
        self.assertFalse(plan.fallback_expected)
        self.assertIn("HFB-336", plan.note)
        self.assertEqual(env["HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT"], "1")
        self.assertEqual(env["HFBTHO_HFB314_TIMING_PROFILE"], "1")
        self.assertEqual(env["HFBTHO_HFB479_J_DEVICE_RKAK"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "1")
        self.assertEqual(env["HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET"], "1")
        self.assertNotIn("HFBTHO_HFB311_COULGAUSS_EXPECT_TAKEOVER", env)
        self.assertNotIn("HFBTHO_HFB329_PHASE2_COMPACT", env)
        self.assertIsNotNone(plan.reference_root)
        self.assertIn("hfb338_cr50_icou_m4_cpu", str(plan.reference_root))

    def test_icoum4_resident_profile_does_not_inject_for_other_coulomb_gaussian(self) -> None:
        plan = gogny_truth_set.resolve_campaign_plan(
            self.cases["cr50_d1s_n08_icou_m5"],
            "icou-m4-coulgauss-resident-candidate",
            self.catalog,
        )
        env = dict(plan.extra_env)
        self.assertEqual(plan.mode, "gpu-audit")
        self.assertEqual(plan.capability_class, "coulomb-gaussian-icou-5")
        self.assertEqual(plan.support_tier, "branch-specific-gpu-audit-required")
        self.assertIn("fallback to stable-core", plan.note)
        self.assertNotIn("HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT", env)

    def test_cpu_gogny_mode_is_the_full_cpu_oracle_switch_bundle(self) -> None:
        env = gogny_truth_set.case_mode_env(
            "cpu-gogny",
            self.cases["cr50_d1s_n08_icou_m5"],
        )
        self.assertEqual(env["HFBTHO_GOGNY_GPU"], "0")
        self.assertEqual(env["HFBTHO_EXPECT_GPU_TAKEOVER"], "0")
        self.assertEqual(env["HFBTHO_FORCE_CPU_DENSIT"], "1")
        self.assertEqual(env["HFBTHO_BRPACK_GPU_LARGE"], "0")
        self.assertEqual(env["HFBTHO_HFBDIAG_GPU"], "0")
        self.assertEqual(env["HFBTHO_DENSIT_GPU_LARGE"], "0")
        self.assertEqual(env["HFBTHO_HFBDIAG_GPU_LARGE"], "0")
        self.assertEqual(env["HFBTHO_HFBDIAG_GPU_LARGE_DEVICE_QP"], "0")
        self.assertEqual(env["HFBTHO_RKAK_DEVICE_BUILD"], "0")
        self.assertEqual(env["HFBTHO_GOGNY_GPU_BROYDEN"], "0")
        self.assertEqual(env["HFBTHO_GOGNY_RESIDENCY_TRACE"], "1")

    def test_gpu_audit_mode_is_not_a_cpu_oracle_alias(self) -> None:
        env = gogny_truth_set.case_mode_env(
            "gpu-audit",
            self.cases["cr50_d1s_n08_icou_m5"],
        )
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertNotIn("HFBTHO_RKAK_DEVICE_BUILD", env)
        self.assertNotIn("HFBTHO_GOGNY_GPU_BROYDEN", env)
        self.assertNotIn("HFBTHO_GOGNY_GPU", env)
        self.assertNotIn("HFBTHO_FORCE_CPU_DENSIT", env)
        self.assertNotIn("HFBTHO_EXPECT_GPU_TAKEOVER", env)

    def test_explicit_reference_catalog_can_override_manifest_reference_root(self) -> None:
        case = self.cases["sn120_n20_gogny_data"]
        self.assertIsNotNone(case.reference_root)
        with tempfile.TemporaryDirectory() as tmp:
            fresh_root = Path(tmp) / "fresh-cpu"
            catalog = {
                case.name: gogny_truth_set.ReferenceSpec(
                    case=case.name,
                    reference_root=fresh_root,
                    compare_rows=True,
                    note="fresh current-source reference",
                )
            }

            default_plan = gogny_truth_set.resolve_campaign_plan(
                case,
                "stream4-fast-large-candidate",
                catalog,
            )
            explicit_plan = gogny_truth_set.resolve_campaign_plan(
                case,
                "stream4-fast-large-candidate",
                catalog,
                prefer_reference_catalog=True,
            )

        self.assertEqual(default_plan.reference_root, case.reference_root)
        self.assertEqual(explicit_plan.reference_root, fresh_root)


if __name__ == "__main__":
    unittest.main()
