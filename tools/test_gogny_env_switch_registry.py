#!/usr/bin/env python3
"""Regression checks for Gogny campaign environment-switch governance."""

from __future__ import annotations

import json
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
REGISTRY = ROOT / "tools" / "gogny_env_switch_registry.json"

PROFILES = (
    "stable-core",
    "fast-large-candidate",
    "icou2-final-expect-candidate",
    "icou-m4-coulgauss-resident-candidate",
    "stream4-large-hfb-candidate",
    "stream4-fast-large-candidate",
)
MODES = (
    "gpu-default",
    "gpu-audit",
    "gpu-large-device",
    "gpu-large-device-audit",
    "gpu-large-device-trace",
    "gpu-large-device-expect",
    "gpu-large-device-expect-audit",
    "gpu-large-device-expect-trace",
    "cpu-gogny",
)
STABLE_CORE_EXTRA_ENV_ALLOWED = {
    "promoted-branch-limited",
    "promoted-large-limited",
    "fallback-safety-control",
}
PREFLIGHT_AUDIT_EXTRA_ENV_ALLOWED = {"experimental-opt-in", "stable-expect-runtime-gated"}


class GognyEnvSwitchRegistryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.cases = {case.name: case for case in gogny_truth_set.load_cases(MANIFEST)}
        cls.catalog = gogny_truth_set.load_reference_catalog(CATALOG)
        with REGISTRY.open(encoding="utf-8") as handle:
            cls.registry = json.load(handle)
        cls.switches = cls.registry["switches"]

    def planned_env_keys(self) -> dict[tuple[str, str], set[str]]:
        keys: dict[tuple[str, str], set[str]] = {}
        for profile in PROFILES:
            for name, case in self.cases.items():
                plan = gogny_truth_set.resolve_campaign_plan(case, profile, self.catalog)
                keys[(profile, name)] = {key for key, _ in plan.extra_env}
        return keys

    def test_registry_entries_have_required_labels(self) -> None:
        valid_statuses = set(self.registry["status_definitions"])
        for name, spec in self.switches.items():
            with self.subTest(switch=name):
                self.assertTrue(name.startswith("HFBTHO_"))
                self.assertIn(spec["status"], valid_statuses)
                self.assertTrue(spec.get("owner"))
                self.assertTrue(spec.get("note"))

    def test_all_runner_mode_switches_are_registered(self) -> None:
        for mode in MODES:
            with self.subTest(mode=mode):
                missing = set(gogny_truth_set.mode_env(mode)) - set(self.switches)
                self.assertEqual(missing, set())

    def test_all_campaign_profile_switches_are_registered(self) -> None:
        missing: set[str] = set()
        for keys in self.planned_env_keys().values():
            missing.update(keys - set(self.switches))
        self.assertEqual(missing, set())

    def test_rejected_no_go_switches_are_not_emitted_by_runner_or_profiles(self) -> None:
        rejected = {
            name
            for name, spec in self.switches.items()
            if spec["status"] == "rejected-no-go"
        }
        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertEqual(rejected & emitted, set())

    def test_stable_core_extra_env_is_only_branch_limited_promoted_chain(self) -> None:
        preflight_audit_keys = {key for key, _ in gogny_truth_set.SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV}
        for name, case in self.cases.items():
            plan = gogny_truth_set.resolve_campaign_plan(case, "stable-core", self.catalog)
            for key, _ in plan.extra_env:
                with self.subTest(case=name, switch=key):
                    status = self.switches[key]["status"]
                    if plan.capability_class == "small-d1s-preflight-blocked":
                        self.assertIn(key, preflight_audit_keys)
                        self.assertIn(status, PREFLIGHT_AUDIT_EXTRA_ENV_ALLOWED)
                        self.assertEqual(plan.support_tier, "preflight-blocked")
                        self.assertTrue(plan.fallback_expected)
                    else:
                        self.assertIn(status, STABLE_CORE_EXTRA_ENV_ALLOWED)

    def test_candidate_only_large_switches_are_not_stable_core_extra_env(self) -> None:
        preflight_audit_keys = {key for key, _ in gogny_truth_set.SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV}
        candidate_only = {
            name
            for name, spec in self.switches.items()
            if spec["status"] in {"large-fast-candidate", "experimental-opt-in"}
        }
        stable_core_emitted = set()
        for name, case in self.cases.items():
            plan = gogny_truth_set.resolve_campaign_plan(case, "stable-core", self.catalog)
            stable_core_emitted.update(key for key, _ in plan.extra_env)
        self.assertEqual((candidate_only & stable_core_emitted) - preflight_audit_keys, set())

    def test_hfb1023_owner_is_manual_validation_only(self) -> None:
        name = "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER"
        self.assertEqual(self.switches[name]["status"], "experimental-opt-in")
        self.assertEqual(self.switches[name]["owner"], "manual_validation_env")
        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertNotIn(name, emitted)

    def test_hfb1024_owner_is_manual_validation_only(self) -> None:
        name = "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER"
        self.assertEqual(self.switches[name]["status"], "experimental-opt-in")
        self.assertEqual(self.switches[name]["owner"], "manual_validation_env")
        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertNotIn(name, emitted)

    def test_hfb1025_failure_injection_is_unsafe_manual_validation_only(self) -> None:
        name = "HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT"
        self.assertEqual(self.switches[name]["status"], "unsafe-probe")
        self.assertEqual(self.switches[name]["owner"], "manual_validation_env")
        self.assertIn("numberCons=1, lambda=2", self.switches[name]["note"])
        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertNotIn(name, emitted)

    def test_hfb1026_hybrid_owner_is_manual_validation_only(self) -> None:
        name = "HFBTHO_HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU"
        spec = self.switches[name]
        self.assertEqual(spec["status"], "experimental-opt-in")
        self.assertEqual(spec["owner"], "manual_validation_env")
        for phrase in (
            "numberCons=1, lambda=2",
            "CPU hfbdiag",
            "CPU getLagrange",
            "same-iteration host-QP publish epoch",
            "full GPU density mirror",
            "never be emitted",
            "source default",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, spec["note"])

        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertNotIn(name, emitted)

    def test_constrained_restart_owner_is_manual_validation_only(self) -> None:
        name = "HFBTHO_GOGNY_GPU_CONSTRAINED_RESTART"
        spec = self.switches[name]
        self.assertEqual(spec["status"], "experimental-opt-in")
        self.assertEqual(spec["owner"], "manual_validation_env")
        for phrase in (
            "Default-off",
            "single-rank",
            "version-5 WEL fingerprint",
            "numberCons=1, lambda=2",
            "CPU hfbdiag and density remain authoritative",
            "never be emitted",
            "production promotion evidence",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, spec["note"])

        emitted: set[str] = set()
        for mode in MODES:
            emitted.update(gogny_truth_set.mode_env(mode))
        for keys in self.planned_env_keys().values():
            emitted.update(keys)
        self.assertNotIn(name, emitted)


if __name__ == "__main__":
    unittest.main()
