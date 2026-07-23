#!/usr/bin/env python3
"""Focused unit tests for the executable GPU transaction-fault campaign."""

from __future__ import annotations

import argparse
import errno
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
import types
import unittest
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_gpu_fault_campaign as campaign
import hfbtho_reference16_oracle as oracle


def audit_record(
    *, mode: str, stage: str, status: str, fallback: bool = False
) -> dict[str, object]:
    return {
        "requested_mode": mode,
        "event": stage,
        "stage": stage,
        "status": status,
        "fallback": fallback,
    }


def strict_audit_record(
    sequence: int,
    mode: str,
    *,
    event: str = "runtime_policy",
    stage: str | None = None,
    phase: str | None = None,
    status: str = "active",
    fallback: bool = False,
    owner: str = "runtime_policy",
    iteration: int = -1,
    species: str = "",
    generation: int = -1,
    reason: str = "test_fixture",
    direction: str = "",
    policy_valid: bool = True,
) -> dict[str, object]:
    selected = event == "backend_selection" and status == "selected"
    if event not in {"runtime_policy", "backend_selection"}:
        selected = True
    return {
        "schema": oracle.GPU_AUDIT_SCHEMA,
        "sequence": sequence,
        "timestamp": "2026-07-18T00:00:00.000+0000",
        "event": event,
        "stage": event if stage is None else stage,
        "phase": event if phase is None else phase,
        "iteration": iteration,
        "species": species,
        "generation": generation,
        "owner": owner,
        "direction": direction,
        "bytes": 0,
        "transferred_bytes": 0,
        "status": status,
        "fallback": fallback,
        "reason": reason,
        "fallback_reason": reason if fallback else "",
        "requested_mode": mode,
        "effective_mode": mode,
        "build_gpu": True,
        "policy_valid": policy_valid,
        "backend_known": event != "runtime_policy",
        "backend_available": selected,
        "backend_selected": selected,
    }


def policy_log_line(
    record: dict[str, object], *, host_state_valid: bool, must_stop: bool
) -> str:
    return (
        f"{campaign.STAGE_FALLBACK_MARKER} "
        f"stage={record['stage']} species={record['species']} "
        f"owner={record['owner']} status={record['status']} "
        f"reason={record['reason']} iteration={record['iteration']} "
        f"host_state_valid={'T' if host_state_valid else 'F'} "
        f"must_stop={'T' if must_stop else 'F'}\n"
    )


class FaultCampaignTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        manifest = oracle.load_manifest()
        cls.run5 = next(case for case in manifest.cases if case.name == "run_000005")

    def validate_records(
        self,
        records: list[dict[str, object]],
        *,
        mode: str,
        spec: campaign.FaultSpec,
        expected_outcome: str,
    ) -> tuple[dict[str, object], dict[str, object]]:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            base = oracle.validate_gpu_audit_jsonl(path, mode)
            result = campaign.validate_fault_audit(
                records=[dict(record) for record in records],
                base_result=base,
                mode=mode,
                spec=spec,
                expected_outcome=expected_outcome,
                case=self.run5,
            )
        return base, result

    def copied_archive_manifest(
        self, root: Path
    ) -> tuple[Path, Path, oracle.OracleManifest]:
        archive = root / "reference_extracted"
        shutil.copytree(
            campaign.ROOT / "data" / "outputs" / "reference_extracted", archive
        )
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(archive)
        manifest_path = root / "manifest.json"
        manifest_path.write_text(json.dumps(raw), encoding="utf-8")
        return archive, manifest_path, oracle.load_manifest(manifest_path)

    def profile(self, name: str) -> campaign.FaultFixtureProfile:
        return next(
            value for value in campaign.CERTIFICATION_PROFILES if value.name == name
        )

    def copy_trajectory_prefix(
        self, source: Path, destination: Path, row_count: int
    ) -> None:
        seen = 0
        lines: list[str] = []
        for line in source.read_text(encoding="utf-8").splitlines(keepends=True):
            if re.match(r"^\s*\d+[A-Z]\b", line):
                seen += 1
                if seen > row_count:
                    continue
            lines.append(line)
        destination.write_text("".join(lines), encoding="utf-8")

    def integrity_guard(
        self,
        *,
        root: Path,
        manifest: oracle.OracleManifest,
        output_root: Path,
    ) -> campaign.CampaignIntegrityGuard:
        gpu_snapshot = root / "gpu.snapshot"
        cpu_snapshot = root / "cpu.snapshot"
        gpu_snapshot.write_bytes(b"gpu-test-snapshot")
        cpu_snapshot.write_bytes(b"cpu-test-snapshot")
        return campaign.CampaignIntegrityGuard(
            manifest=manifest,
            gpu_snapshot=gpu_snapshot,
            gpu_snapshot_sha256=campaign.file_sha256(gpu_snapshot),
            cpu_snapshot=cpu_snapshot,
            cpu_snapshot_sha256=campaign.file_sha256(cpu_snapshot),
            output_root=output_root,
        )

    def policy_prelude(self, mode: str) -> list[dict[str, object]]:
        return [
            strict_audit_record(1, mode),
            strict_audit_record(
                2,
                mode,
                event="backend_selection",
                status="selected",
                owner="gpu_backend",
                reason="backend_selected",
            ),
        ]

    def terminal_fault_records(
        self,
        *,
        mode: str = "required",
        owner: str = "no_valid_owner",
        fallback: bool = False,
        reason: str = "finite_range_kernel_launch_failed",
    ) -> list[dict[str, object]]:
        return self.policy_prelude(mode) + [
            strict_audit_record(
                3,
                mode,
                event="finite_range_field",
                stage="finite_range_field",
                phase="finite_range_field",
                status="error",
                fallback=fallback,
                owner=owner,
                iteration=1,
                species="both",
                generation=1,
                reason=reason,
            )
        ]

    def nested_terminal_fault_records(
        self, *, mode: str = "required"
    ) -> list[dict[str, object]]:
        records = self.terminal_fault_records(mode=mode)
        records.append(
            strict_audit_record(
                4,
                mode,
                event="brout",
                stage="brout",
                phase="brout",
                status="error",
                fallback=False,
                owner="no_valid_owner",
                iteration=1,
                species="both",
                generation=1,
                reason="brout_finite_range_producer_failed",
            )
        )
        return records

    def generic_terminal_fault_records(
        self,
        *,
        mode: str = "required",
        owner: str = "no_valid_owner",
        fallback: bool = False,
        reason: str = "hfbdiag_block_eigensolver_failed",
    ) -> list[dict[str, object]]:
        return self.policy_prelude(mode) + [
            strict_audit_record(
                3,
                mode,
                event="hfbdiag",
                stage="hfbdiag",
                phase="hfbdiag",
                status="error",
                fallback=fallback,
                owner=owner,
                iteration=1,
                species="neutron",
                generation=1,
                reason=reason,
            )
        ]

    def recoverable_fault_records(self) -> list[dict[str, object]]:
        records = self.policy_prelude("auto") + [
            strict_audit_record(
                3,
                "auto",
                event="pack_geometry",
                stage="pack_geometry",
                phase="pack_geometry",
                status="fallback",
                fallback=True,
                owner="cpu_pack_geometry",
                iteration=0,
                species="both",
                generation=1,
                reason="pack_geometry_seed_transaction_failed",
            ),
            strict_audit_record(
                4,
                "auto",
                event="backend_selection",
                stage="backend_selection",
                phase="runtime_fallback",
                status=oracle.GPU_AUTO_RUNTIME_CPU_BACKEND_STATUS,
                owner="cpu_nonlinear_frontier",
                iteration=0,
                species="both",
                generation=2,
                reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
            ),
            strict_audit_record(
                5,
                "auto",
                event="workload_owner_selection",
                stage="workload_owner_selection",
                phase="runtime_fallback",
                status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
                owner="cpu_nonlinear_frontier",
                iteration=0,
                species="both",
                generation=2,
                reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
            ),
        ]
        for record in records[3:]:
            record.update(
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                backend_selected=False,
            )
        return records

    def test_default_faults_cover_all_required_failure_classes(self) -> None:
        self.assertEqual(
            campaign.DEFAULT_FAULTS,
            (
                "broyden.allocation:1",
                "broyden.zero:1",
                "broyden.h2d:1",
                "broyden.async_sync:1",
                "pack_geometry.allocation:1",
                "pack_geometry.h2d:1",
                "qp.final_packet_d2d:1",
                "qp.final_packet_d2h:1",
                "qp.alast_metadata_d2h:1",
                "qp.final_hfb_solver_info_d2h:1",
                "qp.final_canonical_solver_info_d2h:1",
                "qp.final_host_allocation:1",
                "qp.final_host_d2h:1",
                "qp.final_host_async_sync:1",
                "pack_geometry.launch:1",
                "pack_geometry.launch:2",
                "pack_geometry.async_sync:1",
                "pack_geometry.async_sync:2",
                "hfbdiag.fill_launch:1",
                "hfbdiag.metadata_launch:1",
                "gogny.serial.memset:1",
                "gogny.serial.phase1_launch:1",
                "gogny.serial.phase2_launch:1",
                "gogny.field_async_sync:1",
            ),
        )

    def test_certification_profiles_partition_reachable_specs_and_pin_deferrals(
        self,
    ) -> None:
        validation = campaign.validate_certification_profile_partition()
        self.assertTrue(validation["passed"])
        self.assertEqual(validation["expected_spec_count"], 35)
        self.assertEqual(validation["selected_spec_count"], 35)
        self.assertEqual(
            validation["profile_names"],
            [
                "cr50_core_n1",
                "cr50_brin_recovery_n1",
                "cr50_canonical_n1",
                "wel_brin_staged",
            ],
        )
        expected_counts = {
            "cr50_core_n1": 24,
            "cr50_brin_recovery_n1": 2,
            "cr50_canonical_n1": 3,
            "wel_brin_staged": 6,
        }
        self.assertEqual(
            {profile.name: len(profile.specs) for profile in campaign.CERTIFICATION_PROFILES},
            expected_counts,
        )
        flattened = [
            spec
            for profile in campaign.CERTIFICATION_PROFILES
            for spec in profile.specs
        ]
        self.assertEqual(len(flattened), len(set(flattened)))
        self.assertEqual(
            {f"{spec.stage}:{spec.occurrence}" for spec in flattened},
            set(campaign.CERTIFICATION_FAULTS),
        )
        for profile in campaign.CERTIFICATION_PROFILES:
            self.assertTrue(profile.pre_row_specs.issubset(set(profile.specs)))
        self.assertEqual(
            validation["deferred_unreachable_specs"],
            list(campaign.DEFERRED_UNREACHABLE_FAULTS),
        )
        self.assertEqual(
            validation["deferred_unreachable_reason"],
            campaign.DEFERRED_UNREACHABLE_FAULT_REASON,
        )
        self.assertEqual(validation["deferred_overlap_specs"], [])
        self.assertEqual(validation["deferred_spec_count"], 3)
        self.assertEqual(validation["accounted_spec_count"], 38)
        self.assertTrue(validation["deferred_contract_satisfied"])
        self.assertEqual(
            validation["deferred_unreachable_blocker"],
            campaign.DEFERRED_UNREACHABLE_FAULT_BLOCKER,
        )
        self.assertEqual(
            self.profile("wel_brin_staged").runner_kind, "native_harness"
        )

    def test_profile_partition_rejects_duplicate_missing_and_invalid_metadata(
        self,
    ) -> None:
        profiles = list(campaign.CERTIFICATION_PROFILES)
        # Construct adversarial variants explicitly; profile_provenance is not
        # accepted as a constructor payload because its digest is evidence,
        # not mutable profile input.
        duplicate = campaign.FaultFixtureProfile(
            name="duplicate_harness",
            runner_kind="native_harness",
            base_case="",
            namelist_edits=(),
            gpu_env=(),
            control_mode="auto",
            specs=profiles[-1].specs,
            pre_row_specs=profiles[-1].pre_row_specs,
            minimum_late_prefix_rows=0,
        )
        result = campaign.validate_certification_profile_partition(
            (*profiles, duplicate)
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["duplicate_specs"], sorted(campaign.WEL_SNAPSHOT_FAULTS)
        )

        result = campaign.validate_certification_profile_partition(profiles[:-1])
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["missing_specs"], sorted(campaign.WEL_SNAPSHOT_FAULTS)
        )

        invalid = campaign.FaultFixtureProfile(
            name="invalid",
            runner_kind="integration",
            base_case="",
            namelist_edits=(),
            gpu_env=(),
            control_mode="auto",
            specs=profiles[-1].specs,
            pre_row_specs=frozenset(),
        )
        result = campaign.validate_certification_profile_partition(
            (*profiles[:-1], invalid)
        )
        self.assertFalse(result["passed"])
        self.assertIn("invalid:missing_base_case", result["invalid_profiles"])

        deferred_spec = campaign.parse_fault_spec(
            campaign.DEFERRED_UNREACHABLE_FAULTS[0]
        )
        deferred_overlap = campaign.FaultFixtureProfile(
            name=profiles[0].name,
            runner_kind=profiles[0].runner_kind,
            base_case=profiles[0].base_case,
            namelist_edits=profiles[0].namelist_edits,
            gpu_env=profiles[0].gpu_env,
            control_mode=profiles[0].control_mode,
            specs=(*profiles[0].specs[1:], deferred_spec),
            pre_row_specs=frozenset(
                spec
                for spec in profiles[0].pre_row_specs
                if spec in profiles[0].specs[1:]
            ),
        )
        result = campaign.validate_certification_profile_partition(
            (deferred_overlap, *profiles[1:])
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["deferred_overlap_specs"],
            [campaign.DEFERRED_UNREACHABLE_FAULTS[0]],
        )

    def test_deferred_final_brin_reachability_assumptions_are_source_pinned(
        self,
    ) -> None:
        solver = (campaign.ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
            encoding="utf-8"
        )
        regular_predicate = solver.split("device_no_mixing_brin_copy =", 1)[1].split(
            "device_no_mixing_final_canonical_nocoul_default_brin =", 1
        )[0]
        canonical_predicate = solver.split(
            "device_no_mixing_final_canonical_device_brin =", 1
        )[1].split("If(device_no_mixing_brin_copy) Then", 1)[0]
        self.assertIn("(numberCons == 0)", regular_predicate)
        self.assertIn("(numberCons == 0)", canonical_predicate)

        no_mixing_host_branch = solver.split("bbroyden='N'", 1)[1].split(
            "If(debug_solver >= 1)", 1
        )[0]
        host_copy = no_mixing_host_branch.index("brin=brout")
        revoke = no_mixing_host_branch.index("Call gpu_state_mark_brin_dirty()")
        self.assertLess(host_copy, revoke)

        resu_guard = solver.split(
            "If(hfb993_constrained_brin_tail_sync_is_enabled()", 1
        )[1].split("Block", 1)[0]
        self.assertIn("(numberCons == 1)", resu_guard)
        self.assertIn("gpu_state_brin_is_ready()", resu_guard)
        self.assertEqual(solver.count("Call iter(.True., .False.)"), 3)

    def test_default_pack_faults_cover_seed_and_production_transactions(self) -> None:
        self.assertIn("pack_geometry.launch:1", campaign.DEFAULT_FAULTS)
        self.assertIn("pack_geometry.launch:2", campaign.DEFAULT_FAULTS)
        self.assertIn("pack_geometry.async_sync:1", campaign.DEFAULT_FAULTS)
        self.assertIn("pack_geometry.async_sync:2", campaign.DEFAULT_FAULTS)
        for stage in ("pack_geometry.launch", "pack_geometry.async_sync"):
            with self.subTest(stage=stage, occurrence=1):
                self.assertEqual(
                    campaign.audit_stage_for_fault(stage, 1), "pack_geometry"
                )
                self.assertEqual(
                    campaign.expected_outcome_for_fault(stage, 1), "recoverable"
                )
            with self.subTest(stage=stage, occurrence=7):
                self.assertEqual(campaign.audit_stage_for_fault(stage, 7), "brout")
                self.assertEqual(campaign.expected_outcome_for_fault(stage, 7), "fatal")
        self.assertEqual(
            campaign.audit_stage_for_fault("pack_geometry.launch", 2), "brout"
        )
        self.assertEqual(
            campaign.expected_outcome_for_fault("pack_geometry.launch", 2),
            "fatal",
        )
        self.assertEqual(
            campaign.FAULT_POLICY_CONTRACTS[("pack_geometry.launch", 2)].owners,
            frozenset(("no_valid_owner",)),
        )
        self.assertEqual(
            campaign.audit_stage_for_fault("pack_geometry.async_sync", 2),
            "brout",
        )
        self.assertEqual(
            campaign.expected_outcome_for_fault("pack_geometry.async_sync", 2),
            "fatal",
        )
        self.assertEqual(
            campaign.FAULT_POLICY_CONTRACTS[
                ("pack_geometry.async_sync", 2)
            ].owners,
            frozenset(("no_valid_owner",)),
        )

    def test_default_broyden_faults_pin_the_bootstrap_occurrence(self) -> None:
        for stage in (
            "broyden.allocation",
            "broyden.zero",
            "broyden.h2d",
            "broyden.async_sync",
        ):
            self.assertIn(f"{stage}:1", campaign.DEFAULT_FAULTS)
            self.assertEqual(campaign.audit_stage_for_fault(stage, 1), "broyden")
            self.assertEqual(
                campaign.expected_outcome_for_fault(stage, 1), "recoverable"
            )

    def test_parse_fault_spec_defaults_and_validates_occurrence(self) -> None:
        self.assertEqual(
            campaign.parse_fault_spec("canonical.d2h"),
            campaign.FaultSpec("canonical.d2h", 1),
        )
        self.assertEqual(
            campaign.parse_fault_spec("pack_geometry.launch:7"),
            campaign.FaultSpec("pack_geometry.launch", 7),
        )
        for invalid in (
            "",
            ":1",
            "canonical.d2h:0",
            "canonical.d2h:-1",
            "x:y",
            "x y:1",
        ):
            with self.subTest(invalid=invalid):
                with self.assertRaises(argparse.ArgumentTypeError):
                    campaign.parse_fault_spec(invalid)

    def test_derived_profile_namelists_are_exact_hashed_and_archive_immutable(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, _, manifest = self.copied_archive_manifest(root)
            archive_before = campaign.artifact_tree_snapshot(archive)
            derived_hashes: set[str] = set()
            for profile in campaign.CERTIFICATION_PROFILES:
                if profile.runner_kind != "integration":
                    continue
                case = next(
                    value for value in manifest.cases if value.name == profile.base_case
                )
                destination_root = root / "fixtures" / profile.name
                destination_root.mkdir(parents=True)
                destination = destination_root / "hfbtho_NAMELIST.dat"
                provenance = campaign.derive_profile_namelist(
                    profile=profile,
                    case=case,
                    destination=destination,
                )
                self.assertEqual(
                    provenance["base_sha256"],
                    case.hashes["hfbtho_NAMELIST.dat"],
                )
                self.assertEqual(
                    provenance["derived_sha256"], campaign.file_sha256(destination)
                )
                self.assertFalse(destination.stat().st_mode & 0o222)
                self.assertEqual(
                    len(provenance["edits"]), len(profile.namelist_edits)
                )
                self.assertTrue(
                    all(edit["derived_cardinality"] == 1 for edit in provenance["edits"])
                )
                derived_hashes.add(provenance["derived_sha256"])
                with self.assertRaises(campaign.FaultCampaignError):
                    campaign.derive_profile_namelist(
                        profile=profile,
                        case=case,
                        destination=destination,
                    )
            # The core and Broyden-recovery lanes intentionally share the
            # same one-iteration namelist; their reachability difference is
            # an environment opt-out.  The canonical lane adds one namelist
            # feature, so the three integration profiles produce exactly two
            # distinct immutable inputs.
            self.assertEqual(len(derived_hashes), 2)
            self.assertEqual(campaign.artifact_tree_snapshot(archive), archive_before)

    def test_targeted_diagnostic_profile_pins_fixture_and_provenance(self) -> None:
        profile = campaign.resolve_targeted_diagnostic_profile(
            "cr50_canonical_n1"
        )
        assert profile is not None
        self.assertEqual(profile.base_case, "run_000005")
        self.assertEqual(profile.runner_kind, "integration")
        spec = campaign.FaultSpec("qp.qp_columns_solver_info_d2h", 1)
        campaign.validate_targeted_profile_specs(profile, (spec,))
        with self.assertRaisesRegex(
            campaign.FaultCampaignError, "not assigned to profile"
        ):
            campaign.validate_targeted_profile_specs(
                profile, (campaign.FaultSpec("pack_geometry.allocation", 1),)
            )
        with self.assertRaisesRegex(
            campaign.FaultCampaignError, "require an integration profile"
        ):
            campaign.resolve_targeted_diagnostic_profile("wel_brin_staged")

        manifest = oracle.load_manifest()
        case = next(value for value in manifest.cases if value.name == profile.base_case)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            destination_root = root / "targeted_input"
            destination_root.mkdir()
            destination = destination_root / "hfbtho_NAMELIST.dat"
            input_provenance = campaign.derive_profile_namelist(
                profile=profile,
                case=case,
                destination=destination,
            )
            profile_provenance = campaign.profile_provenance(profile)
            self.assertEqual(input_provenance["profile"], profile.name)
            self.assertEqual(input_provenance["base_case"], "run_000005")
            self.assertEqual(
                input_provenance["derived_sha256"], campaign.file_sha256(destination)
            )
            self.assertEqual(profile_provenance["name"], profile.name)
            self.assertTrue(profile_provenance["profile_sha256"])
            environment, _, _ = campaign.profile_run_environment(
                profile,
                role="gpu_injected",
                mode="required",
                audit_path=root / "audit.jsonl",
                spec=spec,
                ambient={"PATH": os.environ.get("PATH", "")},
            )
            self.assertEqual(
                environment[campaign.GPU_WORKLOAD_FORCE_OWNER_ENV], "gpu"
            )
            self.assertEqual(environment[campaign.FAULT_ENV_STAGE], spec.stage)

    def test_namelist_transform_rejects_ambiguous_or_colliding_edits(self) -> None:
        source = (
            "&HFBTHO_ITERATIONS\n number_iterations = 200, accuracy = 1e-9 /\n"
            "&HFBTHO_FEATURES\n localization_functions = F /\n"
        )
        transformed, reports = campaign.transform_namelist_text(
            source,
            (
                campaign.NamelistEdit(
                    "HFBTHO_ITERATIONS", "number_iterations", "1"
                ),
                campaign.NamelistEdit(
                    "HFBTHO_FEATURES",
                    "canonical_wavefunctions",
                    "T",
                    operation="insert",
                ),
            ),
        )
        self.assertIn("number_iterations = 1,", transformed)
        self.assertIn("canonical_wavefunctions = T", transformed)
        self.assertEqual([report["source_cardinality"] for report in reports], [1, 0])
        adversarial = (
            source.replace(
                "number_iterations = 200,",
                "number_iterations = 200, number_iterations = 7,",
            ),
            source.replace(
                "localization_functions = F",
                "localization_functions = F, canonical_wavefunctions = F",
            ),
        )
        with self.assertRaises(campaign.FaultCampaignError):
            campaign.transform_namelist_text(
                adversarial[0],
                (
                    campaign.NamelistEdit(
                        "HFBTHO_ITERATIONS", "number_iterations", "1"
                    ),
                ),
            )
        with self.assertRaises(campaign.FaultCampaignError):
            campaign.transform_namelist_text(
                adversarial[1],
                (
                    campaign.NamelistEdit(
                        "HFBTHO_FEATURES",
                        "canonical_wavefunctions",
                        "T",
                        operation="insert",
                    ),
                ),
            )
        with self.assertRaises(campaign.FaultCampaignError):
            campaign.transform_namelist_text(
                source,
                (
                    campaign.NamelistEdit(
                        "HFBTHO_ITERATIONS", "missing_key", "1"
                    ),
                ),
            )

    def test_derived_namelist_cannot_be_created_inside_archive(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, _, manifest = self.copied_archive_manifest(root)
            profile = self.profile("cr50_core_n1")
            case = next(value for value in manifest.cases if value.name == profile.base_case)
            with self.assertRaises(campaign.FaultCampaignError):
                campaign.derive_profile_namelist(
                    profile=profile,
                    case=case,
                    destination=case.reference_dir / "derived.dat",
                )

    def test_fault_marker_requires_exact_stage_occurrence_and_canonical_shape(
        self,
    ) -> None:
        canonical = (
            "prefix\n[GPU_TRANSACTION_FAULT] stage=pack_geometry.launch "
            "occurrence=2 status=injected one_shot=1\nsuffix\n"
        )
        self.assertEqual(
            campaign.parse_fault_markers(canonical),
            (campaign.FaultSpec("pack_geometry.launch", 2),),
        )
        self.assertNotEqual(
            campaign.parse_fault_markers(canonical),
            (campaign.FaultSpec("pack_geometry.launch", 1),),
        )
        malformed = (
            "[GPU_TRANSACTION_FAULT] stage=pack_geometry.launch occurrence=2 "
            "status=injected\n"
            "[GPU_TRANSACTION_FAULT] occurrence=2 stage=pack_geometry.launch "
            "status=injected one_shot=1\n"
        )
        self.assertEqual(campaign.parse_fault_markers(malformed), ())

        validation = campaign.validate_fault_injection_marker(
            canonical, campaign.FaultSpec("pack_geometry.launch", 2)
        )
        self.assertTrue(validation["passed"])
        canonical_plus_malformed = canonical + malformed.splitlines(keepends=True)[0]
        validation = campaign.validate_fault_injection_marker(
            canonical_plus_malformed, campaign.FaultSpec("pack_geometry.launch", 2)
        )
        self.assertFalse(validation["passed"])
        self.assertEqual(validation["raw_marker_count"], 2)
        self.assertEqual(validation["marker_count"], 1)

    def test_termination_classifier_accepts_error_stop_and_rejects_runtime_crashes(
        self,
    ) -> None:
        controlled, markers = campaign.classify_controlled_termination(
            1,
            "ERROR STOP 1\nError termination. Backtrace:\n#0  0x1234",
        )
        self.assertTrue(controlled)
        self.assertEqual(markers, ())

        for log in (
            "",
            "ERROR STOP checked GPU transaction failed\n",
            "ERROR STOP 2\n",
        ):
            with self.subTest(noncanonical_checked_stop=log):
                controlled, markers = campaign.classify_controlled_termination(1, log)
                self.assertFalse(controlled)
                self.assertIn("canonical_checked_stop_missing", markers)

        cases = (
            (-11, "", "signal_return_code:11"),
            (2, "", "unexpected_return_code:2"),
            (130, "", "signal_style_return_code:130"),
            (131, "", "signal_style_return_code:131"),
            (133, "", "signal_style_return_code:133"),
            (139, "", "signal_style_return_code:139"),
            (141, "", "signal_style_return_code:141"),
            (152, "", "signal_style_return_code:152"),
            (1, "Fortran runtime error: End of record", "fortran_runtime_error"),
            (1, "Fortran runtime error: End of record", "fortran_end_of_record"),
            (1, "Program received signal SIGSEGV", "signal_marker"),
            (1, "Program received signal SIGPIPE", "signal_marker"),
            (1, "Segmentation fault (core dumped)", "fatal_signal_description"),
            (1, "Segmentation fault (core dumped)", "core_dump_marker"),
            (1, "Aborted", "fatal_signal_description"),
            (1, "Killed", "fatal_signal_description"),
            (1, "Broken pipe", "fatal_signal_description"),
        )
        for return_code, log, expected_marker in cases:
            with self.subTest(return_code=return_code, marker=expected_marker):
                controlled, markers = campaign.classify_controlled_termination(
                    return_code, log
                )
                self.assertFalse(controlled)
                self.assertIn(expected_marker, markers)

    def test_source_inventory_has_explicit_reachability_and_default_parity(
        self,
    ) -> None:
        source = set(campaign.source_fault_selector_inventory())
        defaults = tuple(
            campaign.parse_fault_spec(value) for value in campaign.DEFAULT_FAULTS
        )
        non_run5 = tuple(
            campaign.parse_fault_spec(value) for value in campaign.NON_RUN5_FAULTS
        )
        deferred = tuple(
            campaign.parse_fault_spec(value)
            for value in campaign.DEFERRED_UNREACHABLE_FAULTS
        )
        self.assertTrue({value.stage for value in defaults}.issubset(source))
        self.assertTrue({value.stage for value in non_run5}.issubset(source))
        self.assertTrue({value.stage for value in deferred}.issubset(source))
        diagnostic_inventory = campaign.fault_inventory_payload(
            defaults,
            case_name=campaign.DEFAULT_CASE,
            modes=("auto", "required"),
            keep_going=True,
        )
        self.assertEqual(diagnostic_inventory["source_selector_count"], len(source))
        self.assertEqual(
            {entry["selector"] for entry in diagnostic_inventory["entries"]}, source
        )
        self.assertFalse(diagnostic_inventory["full_profile_selection"])
        self.assertFalse(diagnostic_inventory["full_profile_keep_going"])
        self.assertFalse(diagnostic_inventory["comprehensive_source_selection"])
        self.assertTrue(diagnostic_inventory["uncovered_source_selectors"])
        self.assertEqual(diagnostic_inventory["unknown_selected_selectors"], [])
        deferred_entries = {
            entry["selector"]: entry
            for entry in diagnostic_inventory["entries"]
            if entry["deferred_occurrences"]
        }
        self.assertEqual(set(deferred_entries), {value.stage for value in deferred})
        self.assertTrue(
            all(
                entry["reachability"] == "deferred_unreachable"
                and entry["deferred_reason"]
                == campaign.DEFERRED_UNREACHABLE_FAULT_REASON
                and entry["deferred_blocker"]
                == campaign.DEFERRED_UNREACHABLE_FAULT_BLOCKER
                for entry in deferred_entries.values()
            )
        )

        certification_specs = tuple(
            spec
            for profile in campaign.CERTIFICATION_PROFILES
            for spec in profile.specs
        )
        inventory = campaign.fault_inventory_payload(
            certification_specs,
            case_name="multi_profile",
            modes=("auto", "required"),
            keep_going=True,
        )
        self.assertTrue(inventory["full_profile_selection"])
        self.assertTrue(inventory["full_profile_keep_going"])
        self.assertTrue(inventory["certification_profile_partition"]["passed"])
        self.assertTrue(inventory["deferred_accounting_satisfied"])
        self.assertEqual(inventory["accounted_fault_spec_count"], 38)

    def test_custom_subset_cannot_receive_m0_or_comprehensive_certification(
        self,
    ) -> None:
        subset = (campaign.parse_fault_spec(campaign.DEFAULT_FAULTS[0]),)
        inventory = campaign.fault_inventory_payload(
            subset,
            case_name=campaign.DEFAULT_CASE,
            modes=("auto", "required"),
            keep_going=True,
        )
        self.assertFalse(inventory["full_m0_selection"])
        self.assertFalse(inventory["comprehensive_source_selection"])
        self.assertEqual(
            campaign.certification_flags(
                passed=True,
                verified_builds=True,
                inventory=inventory,
                m0_categories_complete=True,
            ),
            (False, False),
        )

    def test_certification_requires_passed_verified_builds_and_all_integrity_flags(
        self,
    ) -> None:
        inventory = {
            "full_profile_keep_going": True,
            "certification_profile_partition": {"passed": True},
            "deferred_accounting_satisfied": True,
            "native_harness_contract_satisfied": True,
            "comprehensive_source_selection": True,
        }
        complete_integrity = {flag: True for flag in campaign.CAMPAIGN_INTEGRITY_FLAGS}
        self.assertTrue(campaign.campaign_integrity_passed(complete_integrity))
        self.assertEqual(
            campaign.certification_flags(
                passed=campaign.campaign_integrity_passed(complete_integrity),
                verified_builds=True,
                inventory=inventory,
                m0_categories_complete=True,
            ),
            (True, True),
        )
        for flag in campaign.CAMPAIGN_INTEGRITY_FLAGS:
            with self.subTest(integrity_flag=flag):
                damaged = dict(complete_integrity)
                damaged[flag] = False
                passed = campaign.campaign_integrity_passed(damaged)
                self.assertFalse(passed)
                self.assertEqual(
                    campaign.certification_flags(
                        passed=passed,
                        verified_builds=True,
                        inventory=inventory,
                        m0_categories_complete=True,
                    ),
                    (False, False),
                )
        for passed, verified in ((False, True), (True, False)):
            self.assertEqual(
                campaign.certification_flags(
                    passed=passed,
                    verified_builds=verified,
                    inventory=inventory,
                    m0_categories_complete=True,
                ),
                (False, False),
            )

    def test_campaign_pass_requires_verified_builds_and_every_expected_run(
        self,
    ) -> None:
        passing = mock.Mock(passed=True)
        arguments = {
            "results": (passing,),
            "expected_result_count": 1,
            "cpu_baseline_passed": True,
            "clean_gpu_baseline_passed": True,
            "integrity_passed": True,
            "verified_builds": True,
        }
        self.assertTrue(campaign.campaign_passes(**arguments))
        for field, value in (
            ("results", (mock.Mock(passed=False),)),
            ("expected_result_count", 2),
            ("cpu_baseline_passed", False),
            ("clean_gpu_baseline_passed", False),
            ("integrity_passed", False),
            ("verified_builds", False),
        ):
            with self.subTest(field=field):
                damaged = dict(arguments)
                damaged[field] = value
                self.assertFalse(campaign.campaign_passes(**damaged))
        self.assertFalse(
            campaign.campaign_passes(
                **{**arguments, "results": (), "expected_result_count": 0}
            )
        )

    def test_integrity_guard_detects_extra_top_level_archive_entry(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, _, manifest = self.copied_archive_manifest(root)
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=root / "campaign-output",
            )
            with self.assertRaisesRegex(
                campaign.FaultCampaignError,
                "golden archive top-level inventory changed",
            ):
                with guard:
                    (archive / "unexpected_top_level_entry").mkdir()

    def test_integrity_guard_rejects_symlinked_output_root_into_archive(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, _, manifest = self.copied_archive_manifest(root)
            alias = root / "archive-alias"
            alias.symlink_to(archive, target_is_directory=True)
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=alias / "run_000005" / "campaign-output",
            )
            with self.assertRaisesRegex(
                campaign.FaultCampaignError,
                "immutable golden archive",
            ):
                with guard:
                    pass

    def test_integrity_guard_latches_source_before_campaign_setup(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, _, manifest = self.copied_archive_manifest(root)
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=root / "campaign-output",
            )
            guard.source_latch = {"captured": "at-entry"}
            with mock.patch.object(
                campaign, "_source_snapshot", return_value={"captured": "after-setup"}
            ):
                with self.assertRaisesRegex(
                    campaign.FaultCampaignError,
                    "campaign source changed before integrity guard",
                ):
                    with guard:
                        pass

    def test_integrity_guard_rejects_snapshot_mutation_at_entry(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, _, manifest = self.copied_archive_manifest(root)
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=root / "campaign-output",
            )
            guard.gpu_snapshot.write_bytes(b"mutated-before-entry")
            with self.assertRaisesRegex(
                campaign.FaultCampaignError,
                "GPU snapshot changed before integrity guard",
            ):
                with guard:
                    pass

    def test_integrity_guard_rehashes_registered_evidence_on_exit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, _, manifest = self.copied_archive_manifest(root)
            output_root = root / "campaign-output"
            evidence = output_root / "cpu_baseline"
            evidence.mkdir(parents=True)
            artifact = evidence / "run.log"
            artifact.write_text("authoritative output\n", encoding="utf-8")
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=output_root,
            )
            with self.assertRaisesRegex(
                campaign.FaultCampaignError,
                "evidence_unchanged",
            ):
                with guard as active:
                    active.register_evidence_tree(evidence)
                    artifact.write_text("mutated output\n", encoding="utf-8")

    def test_checked_call_rechecks_and_rejects_mutated_comparison_inputs(self) -> None:
        guard = campaign.CampaignIntegrityGuard.__new__(campaign.CampaignIntegrityGuard)
        guard._check_operation_authorities = mock.Mock(return_value=None)
        guard.recheck = mock.Mock(
            side_effect=AssertionError("operation boundary used comprehensive recheck")
        )
        self.assertEqual(guard.checked_call("success", lambda: 17), 17)
        self.assertEqual(guard._check_operation_authorities.call_count, 2)
        guard.recheck.assert_not_called()

        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            artifact = root / "trajectory.out"
            artifact.write_text("before\n", encoding="utf-8")

            def mutate() -> None:
                artifact.write_text("after\n", encoding="utf-8")

            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "evidence changed during mutation"
            ):
                guard.checked_call("mutation", mutate, evidence_roots=(root,))

        def explode() -> None:
            raise RuntimeError("operation failed")

        before = guard._check_operation_authorities.call_count
        with self.assertRaisesRegex(RuntimeError, "operation failed"):
            guard.checked_call("exception", explode)
        self.assertEqual(
            guard._check_operation_authorities.call_count, before + 2
        )
        guard.recheck.assert_not_called()

    def test_checked_call_rejects_mutated_declared_snapshot_immediately(self) -> None:
        guard = campaign.CampaignIntegrityGuard.__new__(campaign.CampaignIntegrityGuard)
        guard.control_before = {}
        guard.loaded_control_before = {}
        with tempfile.TemporaryDirectory() as temporary:
            snapshot = Path(temporary) / "solver.snapshot"
            snapshot.write_bytes(b"entry-pinned executable")
            expected = campaign.file_sha256(snapshot)

            def mutate_snapshot() -> None:
                snapshot.write_bytes(b"mutated executable")

            with (
                mock.patch.object(campaign, "_control_file_snapshot", return_value={}),
                mock.patch.object(
                    campaign,
                    "loaded_control_module_provenance",
                    return_value={},
                ),
                self.assertRaisesRegex(
                    campaign.FaultCampaignError, "operation authority changed"
                ),
            ):
                guard.checked_call(
                    "snapshot mutation",
                    mutate_snapshot,
                    authority_files={snapshot: expected},
                )

    def test_checked_call_rejects_control_mutation_immediately(self) -> None:
        guard = campaign.CampaignIntegrityGuard.__new__(campaign.CampaignIntegrityGuard)
        guard.control_before = {"control.py": "entry"}
        guard.loaded_control_before = {"digest": "entry"}
        with (
            mock.patch.object(
                campaign,
                "_control_file_snapshot",
                side_effect=(
                    {"control.py": "entry"},
                    {"control.py": "mutated"},
                ),
            ),
            mock.patch.object(
                campaign,
                "loaded_control_module_provenance",
                return_value={"digest": "entry"},
            ),
            self.assertRaisesRegex(
                campaign.FaultCampaignError, "campaign controls changed"
            ),
        ):
            guard.checked_call("control mutation", lambda: None)

    def test_integrity_guard_detects_source_mutation_on_exit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, _, manifest = self.copied_archive_manifest(root)
            guard = self.integrity_guard(
                root=root,
                manifest=manifest,
                output_root=root / "campaign-output",
            )
            with (
                mock.patch.object(
                    campaign,
                    "_source_snapshot",
                    side_effect=(
                        {"captured": "entry"},
                        {"captured": "mutated"},
                    ),
                ),
                self.assertRaisesRegex(
                    campaign.FaultCampaignError, "source_unchanged"
                ),
            ):
                with guard:
                    pass

    def test_integrity_evaluation_does_not_rehash_archive_via_manifest_reload(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            manifest_path = root / "manifest.json"
            manifest_path.write_text("{}\n", encoding="utf-8")
            gpu_snapshot = root / "gpu.snapshot"
            cpu_snapshot = root / "cpu.snapshot"
            gpu_snapshot.write_bytes(b"gpu")
            cpu_snapshot.write_bytes(b"cpu")
            guard = campaign.CampaignIntegrityGuard.__new__(
                campaign.CampaignIntegrityGuard
            )
            guard.manifest = types.SimpleNamespace(
                path=manifest_path,
                sha256=campaign.file_sha256(manifest_path),
            )
            guard.gpu_snapshot = gpu_snapshot
            guard.gpu_snapshot_sha256 = campaign.file_sha256(gpu_snapshot)
            guard.cpu_snapshot = cpu_snapshot
            guard.cpu_snapshot_sha256 = campaign.file_sha256(cpu_snapshot)
            guard.output_root = root / "output"
            guard.source_before = {"source": "pinned"}
            guard.control_before = {"control": "pinned"}
            guard.loaded_control_before = {"loaded": "pinned"}
            guard.archive_before = {"archive": "pinned"}
            guard.evidence_before = {}
            with (
                mock.patch.object(
                    campaign, "_source_snapshot", return_value=guard.source_before
                ),
                mock.patch.object(
                    campaign,
                    "_control_file_snapshot",
                    return_value=guard.control_before,
                ),
                mock.patch.object(
                    campaign,
                    "loaded_control_module_provenance",
                    return_value=guard.loaded_control_before,
                ),
                mock.patch.object(
                    campaign.oracle,
                    "_capture_pinned_archive_state",
                    return_value=guard.archive_before,
                ) as archive_capture,
                mock.patch.object(
                    campaign.oracle,
                    "load_manifest",
                    side_effect=AssertionError("duplicate archive verification"),
                ) as manifest_reload,
                mock.patch.object(
                    campaign.oracle, "_assert_destination_outside_archive"
                ),
            ):
                result = guard._evaluate()
            self.assertTrue(result["archive_unchanged"])
            archive_capture.assert_called_once_with(guard.manifest)
            manifest_reload.assert_not_called()

    def test_snapshot_executable_uses_one_hash_for_storage_and_verification(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "solver"
            source.write_bytes(b"verified executable")
            build = {"status": "verified", "manifest_binary_sha256": "expected"}
            with mock.patch.object(
                campaign, "file_sha256", side_effect=("malicious", "expected")
            ) as digest:
                with self.assertRaisesRegex(
                    campaign.FaultCampaignError, "GPU binary changed"
                ):
                    campaign.snapshot_executable(
                        source, root / "snapshot", build, label="GPU"
                    )
            digest.assert_called_once()

    def test_summary_is_self_hashed_and_removed_on_post_publish_failure(self) -> None:
        class Guard:
            def __init__(self, fail_on: int = 0) -> None:
                self.calls = 0
                self.fail_on = fail_on
                self.registered: list[Path] = []

            def recheck(self) -> dict[str, object]:
                self.calls += 1
                if self.calls == self.fail_on:
                    raise campaign.FaultCampaignError("post-publication failure")
                return {flag: True for flag in campaign.CAMPAIGN_INTEGRITY_FLAGS}

            def register_evidence_tree(self, root: Path) -> None:
                self.registered.append(root)

        with tempfile.TemporaryDirectory() as temporary:
            output_root = Path(temporary)
            guard = Guard()
            digest = campaign.publish_campaign_summary(
                output_root=output_root,
                summary={"schema_version": 1, "passed": True, "verified_builds": True},
                integrity_guard=guard,  # type: ignore[arg-type]
            )
            summary_path = output_root / "fault_campaign_summary.json"
            self.assertEqual(campaign.verify_campaign_summary(summary_path), digest)
            self.assertEqual(guard.registered, [output_root])
            payload = json.loads(summary_path.read_text(encoding="utf-8"))
            payload["passed"] = False
            summary_path.write_text(json.dumps(payload), encoding="utf-8")
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "payload digest mismatch"
            ):
                campaign.verify_campaign_summary(summary_path)

        with tempfile.TemporaryDirectory() as temporary:
            output_root = Path(temporary)
            guard = Guard(fail_on=2)
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "post-publication failure"
            ):
                campaign.publish_campaign_summary(
                    output_root=output_root,
                    summary={"schema_version": 1, "passed": True},
                    integrity_guard=guard,  # type: ignore[arg-type]
                )
            self.assertFalse((output_root / "fault_campaign_summary.json").exists())

    def test_runtime_environment_provenance_is_allowlisted_and_content_hashed(
        self,
    ) -> None:
        delta = {
            "HFBTHO_GPU_MODE": "required",
            "HFBTHO_GPU_AUDIT_FILE": "/tmp/audit-one.jsonl",
        }
        environment = {
            **delta,
            "OMP_NUM_THREADS": "1",
            "UNRELATED_SECRET": "must-not-be-recorded",
        }
        first = campaign.runtime_environment_provenance(
            environment, delta, ("HFBTHO_STALE_SELECTOR",)
        )
        self.assertNotIn("UNRELATED_SECRET", first["runtime_environment"])
        self.assertEqual(first["runtime_environment"]["HFBTHO_GPU_MODE"], "required")
        self.assertEqual(first["runtime_environment"]["OMP_NUM_THREADS"], "1")
        second = campaign.runtime_environment_provenance(
            {**environment, "HFBTHO_GPU_AUDIT_FILE": "/tmp/audit-two.jsonl"},
            {**delta, "HFBTHO_GPU_AUDIT_FILE": "/tmp/audit-two.jsonl"},
            ("HFBTHO_STALE_SELECTOR",),
        )
        self.assertNotEqual(
            first["runtime_environment_digest"],
            second["runtime_environment_digest"],
        )
        self.assertNotEqual(
            first["runtime_env_delta_digest"], second["runtime_env_delta_digest"]
        )
        self.assertEqual(first["sanitized_ambient_hfbtho_key_count"], 1)
        secret_changed = campaign.runtime_environment_provenance(
            {**environment, "UNRELATED_SECRET": "different-secret"},
            delta,
            ("HFBTHO_STALE_SELECTOR",),
        )
        self.assertNotEqual(
            first["full_runtime_environment_digest"],
            secret_changed["full_runtime_environment_digest"],
        )
        self.assertEqual(
            first["runtime_env_delta_digest"],
            secret_changed["runtime_env_delta_digest"],
        )
        self.assertNotIn("UNRELATED_SECRET", secret_changed["runtime_environment"])

    def test_profile_environments_force_only_integration_gpu_and_scrub_cpu(
        self,
    ) -> None:
        ambient = {
            "PATH": os.environ.get("PATH", ""),
            campaign.GPU_WORKLOAD_FORCE_OWNER_ENV: "cpu",
            campaign.FAULT_ENV_STAGE: "spoof.stage",
            campaign.FAULT_ENV_OCCURRENCE: "99",
            "HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE": "spoof",
        }
        profile = self.profile("cr50_core_n1")
        cpu, cpu_delta, sanitized = campaign.profile_run_environment(
            profile, role="cpu_control", ambient=ambient
        )
        self.assertEqual(cpu["HFBTHO_GPU_MODE"], "off")
        self.assertNotIn(campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, cpu)
        self.assertNotIn(campaign.FAULT_ENV_STAGE, cpu)
        self.assertNotIn(campaign.FAULT_ENV_OCCURRENCE, cpu)
        self.assertNotIn("HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE", cpu)
        self.assertIn(campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, sanitized)
        self.assertNotIn(campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, cpu_delta)

        audit = Path("/tmp/profile-audit.jsonl")
        gpu, delta, _ = campaign.profile_run_environment(
            profile,
            role="gpu_control",
            mode="auto",
            audit_path=audit,
            ambient=ambient,
        )
        self.assertEqual(gpu[campaign.GPU_WORKLOAD_FORCE_OWNER_ENV], "gpu")
        self.assertEqual(delta[campaign.GPU_WORKLOAD_FORCE_OWNER_ENV], "gpu")
        self.assertNotIn(
            "HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE", gpu
        )
        self.assertNotIn(campaign.FAULT_ENV_STAGE, gpu)

        spec = profile.specs[0]
        injected, _, _ = campaign.profile_run_environment(
            profile,
            role="gpu_injected",
            mode="required",
            audit_path=audit,
            spec=spec,
            ambient=ambient,
        )
        self.assertEqual(injected[campaign.FAULT_ENV_STAGE], spec.stage)
        self.assertEqual(injected[campaign.FAULT_ENV_OCCURRENCE], "1")

        harness = self.profile("wel_brin_staged")
        harness_env, _, _ = campaign.profile_run_environment(
            harness,
            role="native_harness",
            mode="auto",
            audit_path=audit,
            spec=harness.specs[0],
            ambient=ambient,
        )
        self.assertNotIn(campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, harness_env)

    def test_single_case_diagnostic_reuses_profile_force_owner_environment(
        self,
    ) -> None:
        ambient = {
            "PATH": os.environ.get("PATH", ""),
            campaign.GPU_WORKLOAD_FORCE_OWNER_ENV: "cpu",
            campaign.FAULT_ENV_STAGE: "spoof.stage",
            campaign.FAULT_ENV_OCCURRENCE: "99",
            "HFBTHO_GPU_AUDIT_FILE": "/tmp/spoof-audit.jsonl",
        }
        profile = self.profile("cr50_core_n1")
        spec = campaign.FaultSpec("pack_geometry.allocation", 1)
        audit = Path("/tmp/diagnostic-force-owner-audit.jsonl")

        diagnostic_cpu = campaign.profile_run_environment(
            None, role="cpu_control", ambient=ambient
        )
        profile_cpu = campaign.profile_run_environment(
            profile, role="cpu_control", ambient=ambient
        )
        self.assertEqual(diagnostic_cpu, profile_cpu)
        self.assertEqual(diagnostic_cpu[0]["HFBTHO_GPU_MODE"], "off")
        self.assertNotIn(
            campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, diagnostic_cpu[0]
        )
        self.assertNotIn(campaign.FAULT_ENV_STAGE, diagnostic_cpu[0])
        self.assertNotIn(campaign.FAULT_ENV_OCCURRENCE, diagnostic_cpu[0])
        self.assertNotIn("HFBTHO_GPU_AUDIT_FILE", diagnostic_cpu[0])
        self.assertIn(campaign.GPU_WORKLOAD_FORCE_OWNER_ENV, diagnostic_cpu[2])

        diagnostic_control = campaign.profile_run_environment(
            None,
            role="gpu_control",
            mode="auto",
            audit_path=audit,
            ambient=ambient,
        )
        profile_control = campaign.profile_run_environment(
            profile,
            role="gpu_control",
            mode="auto",
            audit_path=audit,
            ambient=ambient,
        )
        self.assertEqual(diagnostic_control, profile_control)
        self.assertEqual(
            diagnostic_control[0][campaign.GPU_WORKLOAD_FORCE_OWNER_ENV], "gpu"
        )
        self.assertEqual(
            diagnostic_control[1][campaign.GPU_WORKLOAD_FORCE_OWNER_ENV], "gpu"
        )
        self.assertNotIn(campaign.FAULT_ENV_STAGE, diagnostic_control[0])

        diagnostic_injected = campaign.profile_run_environment(
            None,
            role="gpu_injected",
            mode="required",
            audit_path=audit,
            spec=spec,
            ambient=ambient,
        )
        profile_injected = campaign.profile_run_environment(
            profile,
            role="gpu_injected",
            mode="required",
            audit_path=audit,
            spec=spec,
            ambient=ambient,
        )
        self.assertEqual(diagnostic_injected, profile_injected)
        self.assertEqual(
            diagnostic_injected[0][campaign.FAULT_ENV_STAGE], spec.stage
        )
        self.assertEqual(
            diagnostic_injected[0][campaign.FAULT_ENV_OCCURRENCE], "1"
        )

    def test_single_case_gpu_control_requires_force_owner_audit(self) -> None:
        valid_audit = {
            "passed": True,
            "backend_selected_observed": True,
            "heavy_commit_observed": True,
            "heavy_fallback_observed": False,
            "error_observed": False,
        }
        forced_selection = strict_audit_record(
            1,
            "auto",
            event="workload_owner_selection",
            stage="workload_owner_selection",
            phase="basis_boundary",
            status="planned_gpu",
            owner="gpu_nonlinear_frontier",
            generation=1,
            reason=(
                "model=basis_topology_frontier;selection_basis=validation_force_gpu;"
                "force_override=gpu"
            ),
        )
        self.assertEqual(
            campaign.integration_gpu_control_ownership_status(
                valid_audit, [forced_selection], None
            ),
            (True, True),
        )
        self.assertEqual(
            campaign.integration_gpu_control_ownership_status(valid_audit, [], None),
            (True, False),
        )

        # An ordinary certification profile retains the same two independent
        # ownership checks; unifying the diagnostic path must not weaken it.
        profile = self.profile("cr50_core_n1")
        self.assertEqual(
            campaign.integration_gpu_control_ownership_status(
                valid_audit, [forced_selection], profile
            ),
            (True, True),
        )

    def test_forced_workload_audit_requires_exact_validation_owner_reason(self) -> None:
        base = strict_audit_record(
            1,
            "auto",
            event="workload_owner_selection",
            stage="workload_owner_selection",
            phase="basis_boundary",
            status="planned_gpu",
            owner="gpu_nonlinear_frontier",
            generation=1,
            reason=(
                "model=basis_topology_frontier;selection_basis=validation_force_gpu;"
                "force_override=gpu"
            ),
        )
        self.assertTrue(campaign.forced_gpu_workload_audit_valid([base]))
        required = {
            **base,
            "requested_mode": "required",
            "effective_mode": "required",
        }
        self.assertTrue(campaign.forced_gpu_workload_audit_valid([required]))
        for requested_mode, effective_mode in (
            ("auto", "required"),
            ("required", "auto"),
            ("required", ""),
            ("off", "required"),
        ):
            with self.subTest(
                requested_mode=requested_mode,
                effective_mode=effective_mode,
            ):
                self.assertFalse(
                    campaign.forced_gpu_workload_audit_valid(
                        [
                            {
                                **base,
                                "requested_mode": requested_mode,
                                "effective_mode": effective_mode,
                            }
                        ]
                    )
                )
        for mutation in (
            {"phase": "wrong"},
            {"owner": "cpu_nonlinear_frontier"},
            {"status": "planned_cpu"},
            {"fallback": True},
            {"reason": "selection_basis=validation_force_gpu"},
        ):
            with self.subTest(mutation=mutation):
                self.assertFalse(
                    campaign.forced_gpu_workload_audit_valid([{**base, **mutation}])
                )

        transition = strict_audit_record(
            2,
            "auto",
            event="workload_owner_selection",
            stage="workload_owner_selection",
            phase="runtime_fallback",
            status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
            owner="cpu_nonlinear_frontier",
            generation=2,
            reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
        )
        transition.update(
            effective_mode="off",
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        later_cpu = strict_audit_record(
            3,
            "auto",
            event="workload_owner_selection",
            stage="workload_owner_selection",
            phase="basis_boundary",
            status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
            owner="cpu_nonlinear_frontier",
            generation=3,
            reason=(
                "model=basis_topology_frontier;"
                "selection_basis=runtime_stage_auto_fallback;force_override=gpu"
            ),
        )
        later_cpu.update(
            effective_mode="off",
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        self.assertTrue(
            campaign.forced_gpu_workload_audit_valid([base, transition, later_cpu])
        )
        self.assertFalse(
            campaign.forced_gpu_workload_audit_valid(
                [
                    required,
                    {
                        **transition,
                        "requested_mode": "required",
                    },
                ]
            )
        )
        self.assertFalse(
            campaign.forced_gpu_workload_audit_valid(
                [base, transition, {**base, "sequence": 3, "generation": 3}]
            )
        )

    def test_artifact_inventory_hashes_content_and_rejects_symlinks(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            artifact = root / "hfbtho.out"
            artifact.write_text("first trajectory\n", encoding="utf-8")
            first = campaign.artifact_tree_snapshot(root)
            self.assertEqual(first["file_count"], 1)
            artifact.write_text("second trajectory\n", encoding="utf-8")
            second = campaign.artifact_tree_snapshot(root)
            self.assertNotEqual(first["digest"], second["digest"])
            alias = root / "alias.out"
            alias.symlink_to(artifact)
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "evidence path is a symlink"
            ):
                campaign.artifact_tree_snapshot(root)

    def test_file_hash_uses_bounded_buffer_and_retries_transient_enomem(self) -> None:
        payload = (b"transaction-integrity\0" * 5000) + b"tail"

        class FlakyReader:
            def __init__(self, failures: int) -> None:
                self.failures = failures
                self.position = 0
                self.buffer_sizes: list[int] = []

            def __enter__(self) -> "FlakyReader":
                return self

            def __exit__(self, *_args: object) -> None:
                return None

            def readinto(self, buffer: bytearray) -> int:
                self.buffer_sizes.append(len(buffer))
                if self.failures:
                    self.failures -= 1
                    raise OSError(errno.ENOMEM, "injected transient pressure")
                if self.position == len(payload):
                    return 0
                count = min(len(buffer), len(payload) - self.position)
                buffer[:count] = payload[self.position : self.position + count]
                self.position += count
                return count

        reader = FlakyReader(failures=2)
        with mock.patch.object(Path, "open", return_value=reader):
            actual = campaign.file_sha256(Path("bounded-hash-fixture"))
        self.assertEqual(actual, hashlib.sha256(payload).hexdigest())
        self.assertTrue(reader.buffer_sizes)
        self.assertLessEqual(
            max(reader.buffer_sizes), campaign.FILE_HASH_BUFFER_BYTES
        )

        exhausted = FlakyReader(failures=campaign.FILE_HASH_ENOMEM_RETRIES + 1)
        with mock.patch.object(Path, "open", return_value=exhausted):
            with self.assertRaises(OSError) as raised:
                campaign.file_sha256(Path("persistent-pressure-fixture"))
        self.assertEqual(raised.exception.errno, errno.ENOMEM)

    def test_campaign_authorities_and_both_build_inputs_are_source_latched(
        self,
    ) -> None:
        controls = set(campaign.CAMPAIGN_CONTROL_FILES)
        self.assertTrue(
            {
                "tools/gogny_truth_set.py",
                "tools/hfbtho_build_manifest.py",
                "tools/hfbtho_reference16_oracle.py",
                "tools/hfbtho_reference16_manifest.json",
                "code/tests/hfbtho_gpu_wel_brin_fault_fixture.f90",
            }.issubset(controls)
        )
        with mock.patch.object(
            campaign.hfbtho_build_manifest,
            "capture_source_provenance",
            return_value={"digest": "test"},
        ) as capture:
            self.assertEqual(campaign._source_snapshot(), {"digest": "test"})
        captured_root, captured_inputs = capture.call_args.args
        self.assertEqual(captured_root, campaign.ROOT)
        self.assertTrue(
            campaign.hfbtho_build_manifest.GPU_COMPILED_INPUTS.issubset(captured_inputs)
        )
        self.assertTrue(
            campaign.hfbtho_build_manifest.CPU_COMPILED_INPUTS.issubset(captured_inputs)
        )
        self.assertTrue(controls.issubset(captured_inputs))

    def test_loaded_control_modules_are_bound_to_pinned_source_and_bytecode(
        self,
    ) -> None:
        controls = campaign._control_file_snapshot()
        provenance = campaign.loaded_control_module_provenance(controls)
        self.assertIn("compare_thoout_observables", provenance["modules"])

        with mock.patch.object(
            campaign.gogny_truth_set, "__file__", "/tmp/foreign-gogny-truth-set.py"
        ):
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "origin (?:is invalid|mismatch)"
            ):
                campaign.loaded_control_module_provenance(controls)

        original_code = campaign.gogny_truth_set.mode_env.__code__

        with mock.patch.object(campaign.gogny_truth_set, "mode_env", object()):
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "bytecode/source mismatch"
            ):
                campaign.loaded_control_module_provenance(controls)

        def substituted_code() -> None:
            return None

        forged_code = substituted_code.__code__.replace(
            co_filename=original_code.co_filename,
            co_name=original_code.co_name,
            co_qualname=original_code.co_qualname,
            co_firstlineno=original_code.co_firstlineno,
        )
        campaign.gogny_truth_set.mode_env.__code__ = forged_code
        try:
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "bytecode/source mismatch"
            ):
                campaign.loaded_control_module_provenance(controls)
        finally:
            campaign.gogny_truth_set.mode_env.__code__ = original_code

        with mock.patch.object(campaign.oracle, "extract_last", object()):
            with self.assertRaisesRegex(
                campaign.FaultCampaignError, "bindings are incoherent"
            ):
                campaign.loaded_control_module_provenance(controls)

    def test_fault_family_maps_to_the_reported_promoted_stage(self) -> None:
        self.assertEqual(
            campaign.audit_stage_for_fault("canonical.d2h"), "canonical_projection"
        )
        self.assertEqual(
            campaign.audit_stage_for_fault("pack_geometry.h2d"), "pack_geometry"
        )
        self.assertEqual(campaign.audit_stage_for_fault("field.launch"), "field")
        self.assertEqual(
            campaign.audit_stage_for_fault("gogny.field_async_sync"),
            "finite_range_field",
        )
        self.assertEqual(
            campaign.audit_stage_for_fault("gogny.serial.phase2_launch"),
            "finite_range_field",
        )
        self.assertEqual(
            campaign.audit_stage_for_fault("hfbdiag.fill_launch"),
            "hfbdiag",
        )
        for stage in (
            "qp.final_packet_d2d",
            "qp.final_packet_d2h",
            "qp.alast_metadata_d2h",
            "qp.final_hfb_solver_info_d2h",
            "qp.final_canonical_solver_info_d2h",
            "qp.qp_columns_solver_info_d2h",
        ):
            self.assertEqual(campaign.audit_stage_for_fault(stage), "hfbdiag")
        for stage in (
            "qp.final_host_allocation",
            "qp.final_host_d2h",
            "qp.final_host_async_sync",
        ):
            self.assertEqual(
                campaign.audit_stage_for_fault(stage), "hfbdiag_qp_consumer"
            )
        self.assertEqual(campaign.audit_stage_for_fault("brout.d2h"), "brout")
        self.assertEqual(
            campaign.audit_stage_for_fault("brin.final_d2h"),
            "hfbdiag_qp_state",
        )
        self.assertEqual(
            campaign.audit_stage_for_fault("wel.density_d2h"), "wel_snapshot"
        )

    def test_nonrecoverable_brout_faults_are_explicitly_classified(self) -> None:
        for stage in ("brout.constraints_h2d", "brout.d2h", "brout.async_sync"):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        for stage in (
            "broyden.host_allocation",
            "broyden.d2h",
            "brout.host_allocation",
            "brin.final_host_allocation",
            "brin.final_d2h",
            "brin.final_async_sync",
        ):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        for stage in (
            "wel.host_allocation",
            "wel.density_d2h",
            "wel.field_d2h",
            "wel.rkak_d2h",
            "wel.brin_d2h",
            "wel.async_sync",
        ):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        for stage in ("hfbdiag.fill_launch", "hfbdiag.metadata_launch"):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        for stage in (
            "qp.final_packet_d2d",
            "qp.final_packet_d2h",
            "qp.alast_metadata_d2h",
            "qp.final_hfb_solver_info_d2h",
            "qp.final_canonical_solver_info_d2h",
            "qp.qp_columns_solver_info_d2h",
            "qp.final_host_allocation",
            "qp.final_host_d2h",
            "qp.final_host_async_sync",
        ):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        self.assertEqual(
            campaign.expected_outcome_for_fault("gogny.field_async_sync"),
            "fatal",
        )
        for stage in (
            "gogny.serial.memset",
            "gogny.serial.phase1_launch",
            "gogny.serial.phase2_launch",
        ):
            self.assertEqual(campaign.expected_outcome_for_fault(stage), "fatal")
        self.assertEqual(
            campaign.expected_outcome_for_fault("pack_geometry.h2d"), "recoverable"
        )

    def test_nondefault_selectors_have_explicit_bounded_profile_reachability(self) -> None:
        self.assertEqual(
            campaign.NON_RUN5_FAULTS,
            (
                "qp.qp_columns_solver_info_d2h:1",
                "broyden.host_allocation:1",
                "broyden.d2h:1",
                "brout.host_allocation:1",
                "brout.d2h:1",
            ),
        )
        self.assertEqual(
            campaign.DEFERRED_UNREACHABLE_FAULTS,
            (
                "brin.final_host_allocation:1",
                "brin.final_d2h:1",
                "brin.final_async_sync:1",
            ),
        )
        for selector in campaign.DEFERRED_UNREACHABLE_FAULTS:
            with self.subTest(selector=selector):
                with self.assertRaisesRegex(
                    campaign.FaultCampaignError,
                    "deferred_unreachable.*reason=.*blocker=",
                ):
                    campaign.reject_deferred_unreachable_specs(
                        (campaign.parse_fault_spec(selector),)
                    )
        self.assertNotIn("qp.qp_columns_solver_info_d2h:1", campaign.DEFAULT_FAULTS)
        for fault in campaign.NON_RUN5_FAULTS[1:]:
            self.assertNotIn(fault, campaign.DEFAULT_FAULTS)
        assignments = {
            f"{spec.stage}:{spec.occurrence}": profile.name
            for profile in campaign.CERTIFICATION_PROFILES
            for spec in profile.specs
        }
        self.assertEqual(
            assignments["qp.qp_columns_solver_info_d2h:1"],
            "cr50_canonical_n1",
        )
        self.assertNotIn("brin.final_d2h:1", assignments)
        self.assertEqual(assignments["wel.brin_d2h:1"], "wel_brin_staged")
        for selector in campaign.WEL_SNAPSHOT_FAULTS:
            self.assertEqual(assignments[selector], "wel_brin_staged")

    def test_policy_match_requires_the_correlated_stage_and_mode(self) -> None:
        records = [
            strict_audit_record(
                1,
                "auto",
                event="unrelated",
                stage="unrelated",
                status="fallback",
                fallback=True,
            ),
            strict_audit_record(
                2,
                "required",
                event="pack_geometry",
                stage="pack_geometry",
                phase="pack_geometry",
                status="error",
                owner="cpu_pack_geometry",
                reason="pack_geometry_seed_transaction_failed",
            ),
            strict_audit_record(
                3,
                "auto",
                event="pack_geometry",
                stage="pack_geometry",
                phase="pack_geometry",
                status="fallback",
                fallback=True,
                owner="cpu_pack_geometry",
                reason="pack_geometry_seed_transaction_failed",
            ),
        ]
        self.assertEqual(
            campaign.matching_policy_records(
                records, mode="auto", fault_stage="pack_geometry.h2d"
            ),
            (False, True),
        )
        self.assertEqual(
            campaign.matching_policy_records(
                records, mode="required", fault_stage="pack_geometry.h2d"
            ),
            (True, False),
        )
        self.assertEqual(
            campaign.matching_policy_records(
                records, mode="auto", fault_stage="broyden.h2d"
            ),
            (False, False),
        )

        production_records = [
            strict_audit_record(
                1,
                "auto",
                event="pack_geometry",
                stage="pack_geometry",
                phase="pack_geometry",
                status="fallback",
                fallback=True,
                owner="cpu_pack_geometry",
                reason="pack_geometry_seed_transaction_failed",
            ),
            strict_audit_record(
                2,
                "auto",
                event="brout",
                stage="brout",
                phase="brout",
                status="error",
                owner="no_valid_owner",
                reason="brout_pack_async_completion_failed",
            ),
        ]
        self.assertEqual(
            campaign.matching_policy_records(
                production_records,
                mode="auto",
                fault_stage="pack_geometry.async_sync",
                occurrence=2,
            ),
            (True, False),
        )
        launch_failure = [
            strict_audit_record(
                1,
                "auto",
                event="brout",
                stage="brout",
                phase="brout",
                status="error",
                owner="no_valid_owner",
                reason="brout_pack_launch_failed",
            )
        ]
        self.assertEqual(
            campaign.matching_policy_records(
                launch_failure,
                mode="auto",
                fault_stage="pack_geometry.launch",
                occurrence=2,
            ),
            (True, False),
        )

    def test_terminal_fault_requires_full_oracle_validation_and_exact_policy(
        self,
    ) -> None:
        spec = campaign.FaultSpec("hfbdiag.fill_launch", 1)
        base, result = self.validate_records(
            self.generic_terminal_fault_records(),
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertEqual(base["reason"], "audit_error_observed")
        self.assertEqual(base["record_count"], 3)
        self.assertTrue(result["passed"])
        self.assertEqual(result["status"], "valid_terminal_fault")
        self.assertTrue(result["publication_proof_valid"])
        self.assertEqual(result["correlated_policy_record"]["sequence"], 3)

        malformed = self.generic_terminal_fault_records()
        malformed.append({"schema": oracle.GPU_AUDIT_SCHEMA, "sequence": 4})
        base, result = self.validate_records(
            malformed,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertEqual(base["reason"], "audit_fields_missing:4")
        self.assertFalse(result["passed"])

    def test_every_accounted_selector_has_an_exact_promoted_policy_contract(
        self,
    ) -> None:
        specs = tuple(
            campaign.parse_fault_spec(value)
            for value in campaign.ACCOUNTED_FAULTS
        )
        self.assertEqual(
            {(spec.stage, spec.occurrence) for spec in specs},
            set(campaign.FAULT_POLICY_CONTRACTS),
        )
        for spec in specs:
            with self.subTest(selector=spec.stage, occurrence=spec.occurrence):
                contract = campaign.FAULT_POLICY_CONTRACTS[
                    (spec.stage, spec.occurrence)
                ]
                self.assertTrue(contract.phases)
                self.assertTrue(contract.reasons)
                self.assertTrue(contract.owners)

    def test_same_promoted_stage_with_unrelated_reason_cannot_spoof_selector(
        self,
    ) -> None:
        records = self.generic_terminal_fault_records(
            reason="totally_unrelated_failure"
        )
        base, result = self.validate_records(
            records,
            mode="required",
            spec=campaign.FaultSpec("hfbdiag.fill_launch", 1),
            expected_outcome="fatal",
        )
        self.assertEqual(base["reason"], "audit_error_observed")
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_selector_policy_contract_mismatch"
        )

    def test_event_stage_disagreement_cannot_bypass_host_owner_allowlist(self) -> None:
        records = self.recoverable_fault_records()
        records[2].update(
            event="broyden",
            stage="pack_geometry",
            phase="broyden",
            owner="cpu_pack_geometry",
            reason="brin_zero_seed_transaction_failed",
            fallback_reason="brin_zero_seed_transaction_failed",
        )
        base, result = self.validate_records(
            records,
            mode="auto",
            spec=campaign.FaultSpec("broyden.allocation", 1),
            expected_outcome="recoverable",
        )
        self.assertTrue(base["passed"])
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_correlated_fallback_count:0")

    def test_terminal_run_rejects_unrelated_fallback_flag_on_any_record(self) -> None:
        for field in ("fallback", "fallback_reason"):
            with self.subTest(field=field):
                records = self.generic_terminal_fault_records()
                unrelated = strict_audit_record(
                    3,
                    "required",
                    event="density",
                    stage="density",
                    phase="density",
                    status="observed",
                    fallback=field == "fallback",
                    owner="cpu_density",
                    iteration=1,
                    species="both",
                    generation=1,
                    reason="unrelated_density_fallback",
                )
                if field == "fallback_reason":
                    unrelated["fallback_reason"] = "unrelated_density_fallback"
                records = records[:2] + [unrelated, {**records[2], "sequence": 4}]
                base, result = self.validate_records(
                    records,
                    mode="required",
                    spec=campaign.FaultSpec("hfbdiag.fill_launch", 1),
                    expected_outcome="fatal",
                )
                self.assertFalse(result["passed"])
                if field == "fallback_reason":
                    self.assertEqual(
                        base["reason"], "audit_unexpected_fallback_reason:3"
                    )
                    self.assertEqual(
                        result["reason"],
                        "fault_audit_base_invalid:"
                        "audit_unexpected_fallback_reason:3",
                    )
                else:
                    self.assertEqual(base["reason"], "audit_error_observed")
                    self.assertEqual(
                        result["reason"],
                        "fault_audit_terminal_error_sets_fallback_flag",
                    )

    def test_direct_final_qp_consumer_error_uses_exact_audit_without_policy_marker(
        self,
    ) -> None:
        records = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="hfbdiag_qp_consumer",
                stage="hfbdiag_qp_consumer",
                phase="final_root",
                status="error",
                owner="device_final_qp",
                iteration=50,
                species="both",
                generation=52,
                reason="final_qp_host_allocation_fault_injected",
            )
        ]
        base, result = self.validate_records(
            records,
            mode="required",
            spec=campaign.FaultSpec("qp.final_host_allocation", 1),
            expected_outcome="fatal",
        )
        self.assertEqual(base["reason"], "audit_error_observed")
        self.assertTrue(result["passed"])
        self.assertFalse(result["policy_marker_required"])
        policy = campaign.validate_policy_log_markers(
            records,
            "ERROR STOP 1\n",
            terminal_error_expected=True,
            marker_exempt_events=("hfbdiag_qp_consumer",),
        )
        self.assertTrue(policy["passed"])
        checked = campaign.validate_checked_termination(
            return_code=1,
            combined_log="ERROR STOP 1\n",
            policy_log_result=policy,
            terminal_error_expected=True,
            policy_marker_required=False,
        )
        self.assertTrue(checked["passed"])

    def test_pre_begin_qp_error_allows_source_defined_zero_generation(self) -> None:
        records = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="hfbdiag_qp_state",
                stage="hfbdiag_qp_state",
                phase="final_pre_begin",
                status="error",
                owner="no_valid_owner",
                iteration=50,
                species="both",
                generation=0,
                reason="constrained_final_brin_d2h_fault_injected",
            )
        ]
        base, result = self.validate_records(
            records,
            mode="required",
            spec=campaign.FaultSpec("brin.final_d2h", 1),
            expected_outcome="fatal",
        )
        self.assertEqual(base["reason"], "audit_error_observed")
        self.assertTrue(result["passed"])

    def test_terminal_policy_log_requires_every_exact_flushed_runtime_marker(
        self,
    ) -> None:
        records = self.nested_terminal_fault_records()
        log = "".join(
            policy_log_line(record, host_state_valid=False, must_stop=True)
            for record in records[2:]
        )
        valid = campaign.validate_policy_log_markers(
            records, log, terminal_error_expected=True
        )
        self.assertTrue(valid["passed"])
        self.assertEqual(valid["marker_count"], 2)

        wrong_reason = log.replace(
            "reason=finite_range_kernel_launch_failed",
            "reason=unrelated_failure",
            1,
        )
        wrong_host_validity = log.replace("host_state_valid=F", "host_state_valid=T", 1)
        wrong_stop = log.replace("must_stop=T", "must_stop=F", 1)
        reordered = "".join(
            policy_log_line(record, host_state_valid=False, must_stop=True)
            for record in reversed(records[2:])
        )
        malformed = log.replace(" must_stop=T", "", 1)
        for label, damaged in (
            ("missing", ""),
            ("wrong_reason", wrong_reason),
            ("wrong_host_validity", wrong_host_validity),
            ("wrong_stop", wrong_stop),
            ("reordered", reordered),
            ("malformed", malformed),
        ):
            with self.subTest(label=label):
                result = campaign.validate_policy_log_markers(
                    records, damaged, terminal_error_expected=True
                )
                self.assertFalse(result["passed"])

        checked = campaign.validate_checked_termination(
            return_code=1,
            combined_log=log + "ERROR STOP 1\n",
            policy_log_result=valid,
            terminal_error_expected=True,
        )
        self.assertTrue(checked["passed"])
        for return_code, checked_log in (
            (1, log),
            (1, log + "ERROR STOP 2\n"),
            (2, log + "ERROR STOP 1\n"),
        ):
            with self.subTest(return_code=return_code, checked_log=checked_log):
                damaged = campaign.validate_checked_termination(
                    return_code=return_code,
                    combined_log=checked_log,
                    policy_log_result=valid,
                    terminal_error_expected=True,
                )
                self.assertFalse(damaged["passed"])

    def test_recoverable_policy_log_requires_exact_host_fallback_marker(self) -> None:
        records = self.recoverable_fault_records()
        log = policy_log_line(records[2], host_state_valid=True, must_stop=False)
        valid = campaign.validate_policy_log_markers(
            records, log, terminal_error_expected=False
        )
        self.assertTrue(valid["passed"])
        self.assertEqual(valid["marker_count"], 1)

        for damaged in (
            log.replace("owner=cpu_pack_geometry", "owner=cpu_pack_geometry_spoof"),
            log.replace("host_state_valid=T", "host_state_valid=F"),
            log.replace("must_stop=F", "must_stop=T"),
            log + log,
        ):
            with self.subTest(log=damaged):
                result = campaign.validate_policy_log_markers(
                    records, damaged, terminal_error_expected=False
                )
                self.assertFalse(result["passed"])

    def test_gogny_terminal_error_requires_enclosing_brout_propagation(self) -> None:
        _, result = self.validate_records(
            self.terminal_fault_records(),
            mode="required",
            spec=campaign.FaultSpec("gogny.serial.memset", 1),
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_nested_brout_missing")

    def test_every_gogny_fault_selector_uses_its_source_defined_nested_reason(
        self,
    ) -> None:
        for selector, expected_reason in campaign.GOGNY_FAULT_POLICY_REASONS.items():
            with self.subTest(selector=selector):
                records = self.nested_terminal_fault_records()
                records[2]["reason"] = expected_reason
                _, result = self.validate_records(
                    records,
                    mode="required",
                    spec=campaign.FaultSpec(selector, 1),
                    expected_outcome="fatal",
                )
                self.assertTrue(result["passed"])

    def test_nested_finite_range_brout_terminal_chain_is_one_valid_fault(self) -> None:
        spec = campaign.FaultSpec("gogny.serial.memset", 1)
        for mode in ("required", "auto"):
            with self.subTest(mode=mode):
                base, result = self.validate_records(
                    self.nested_terminal_fault_records(mode=mode),
                    mode=mode,
                    spec=spec,
                    expected_outcome="fatal",
                )
                self.assertEqual(base["reason"], "audit_error_observed")
                self.assertTrue(result["passed"])
                self.assertTrue(result["nested_propagation_observed"])
                self.assertEqual(
                    result["correlated_policy_record"]["event"],
                    "finite_range_field",
                )
                self.assertEqual(result["terminal_policy_record"]["event"], "brout")
                self.assertEqual(result["terminal_policy_record"]["sequence"], 4)

        transactional = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="field_pack",
                stage="field_pack",
                phase="brout_transaction",
                status="selected",
                owner="device_candidate",
                iteration=2,
                species="both",
                generation=7,
                reason="brout_transaction_begun",
            ),
            strict_audit_record(
                4,
                "required",
                event="finite_range_field",
                stage="finite_range_field",
                status="selected",
                owner="device_candidate",
                iteration=2,
                species="both",
                generation=7,
                reason="field_transaction_started",
            ),
            strict_audit_record(
                5,
                "required",
                event="finite_range_field",
                stage="finite_range_field",
                status="error",
                owner="no_valid_owner",
                iteration=2,
                species="both",
                generation=7,
                reason="finite_range_kernel_launch_failed",
            ),
            strict_audit_record(
                6,
                "required",
                event="field_pack",
                stage="field_pack",
                phase="brout_transaction",
                status="aborted",
                owner="no_valid_owner",
                iteration=2,
                species="both",
                generation=7,
                reason="brout_finite_range_producer_failed",
            ),
            strict_audit_record(
                7,
                "required",
                event="brout",
                stage="brout",
                status="error",
                owner="no_valid_owner",
                iteration=2,
                species="both",
                generation=7,
                reason="brout_finite_range_producer_failed",
            ),
        ]
        _, result = self.validate_records(
            transactional,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertTrue(result["passed"])
        self.assertEqual(result["open_publications_at_policy"], [])

        missing_outer_abort = transactional[:5] + [
            {**transactional[6], "sequence": 6}
        ]
        _, result = self.validate_records(
            missing_outer_abort,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_pre_error_publication_unclosed"
        )

    def test_pack_output_fault_closes_source_named_field_pack_publication(
        self,
    ) -> None:
        spec = campaign.FaultSpec("pack_geometry.launch", 2)
        records = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="field_pack",
                stage="field_pack",
                phase="brout_transaction",
                status="selected",
                owner="device_candidate",
                iteration=1,
                species="both",
                generation=4,
                reason="brout_transaction_begun",
            ),
            strict_audit_record(
                4,
                "required",
                event="field_pack",
                stage="field_pack",
                phase="brout_transaction",
                status="aborted",
                owner="no_valid_owner",
                iteration=1,
                species="both",
                generation=4,
                reason="brout_pack_launch_failed",
            ),
            strict_audit_record(
                5,
                "required",
                event="brout",
                stage="brout",
                phase="brout",
                status="error",
                owner="no_valid_owner",
                iteration=1,
                species="both",
                generation=4,
                reason="brout_pack_launch_failed",
            ),
        ]
        _, result = self.validate_records(
            records,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertTrue(result["passed"])
        self.assertEqual(result["open_publications_at_policy"], [])

        wrong_generation = [dict(record) for record in records]
        wrong_generation[3]["generation"] = 5
        _, result = self.validate_records(
            wrong_generation,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_pre_error_publication_unclosed"
        )

    def test_nested_terminal_chain_requires_exact_identity_shape_and_policy(
        self,
    ) -> None:
        spec = campaign.FaultSpec("gogny.serial.memset", 1)
        mutations = {
            "iteration": lambda records: records[3].update(iteration=2),
            "species": lambda records: records[3].update(species="neutrons"),
            "generation": lambda records: records[3].update(generation=2),
            "event": lambda records: records[3].update(event="hfbdiag"),
            "stage": lambda records: records[3].update(stage="hfbdiag"),
            "fallback": lambda records: records[3].update(
                fallback=True, fallback_reason="illegal_fallback"
            ),
            "missing_underlying_reason": lambda records: records[2].update(reason=""),
            "missing_wrapper_reason": lambda records: records[3].update(reason=""),
            "wrong_underlying_reason": lambda records: records[2].update(
                reason="unrelated_field_failure"
            ),
            "wrong_wrapper_reason": lambda records: records[3].update(
                reason="unrelated_brout_failure"
            ),
            "wrong_underlying_phase": lambda records: records[2].update(
                phase="producer_commit"
            ),
            "wrong_wrapper_phase": lambda records: records[3].update(
                phase="producer_propagation"
            ),
            "requested_mode": lambda records: records[3].update(requested_mode="auto"),
            "effective_mode": lambda records: records[3].update(effective_mode="auto"),
        }
        for label, mutate in mutations.items():
            with self.subTest(label=label):
                records = self.nested_terminal_fault_records()
                mutate(records)
                _, result = self.validate_records(
                    records,
                    mode="required",
                    spec=spec,
                    expected_outcome="fatal",
                )
                self.assertFalse(result["passed"])

    def test_nested_terminal_chain_must_be_adjacent_unique_and_final(self) -> None:
        spec = campaign.FaultSpec("gogny.serial.memset", 1)
        field = self.nested_terminal_fault_records()[2]
        brout = self.nested_terminal_fault_records()[3]
        observation = strict_audit_record(
            4,
            "required",
            event="transfer",
            stage="transfer",
            phase="cleanup",
            status="observed",
            owner="device",
            reason="",
        )
        not_adjacent = self.policy_prelude("required") + [
            field,
            observation,
            {**brout, "sequence": 5},
        ]
        later_record = self.nested_terminal_fault_records() + [
            {**observation, "sequence": 5}
        ]
        extra_error = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="transfer",
                stage="transfer",
                status="error",
                owner="host",
                reason="extra_error",
            ),
            {**field, "sequence": 4},
            {**brout, "sequence": 5},
        ]
        duplicate_wrapper = self.nested_terminal_fault_records() + [
            {**brout, "sequence": 5, "reason": "duplicate_propagation"}
        ]
        for label, records in (
            ("not_adjacent", not_adjacent),
            ("later_record", later_record),
            ("extra_error", extra_error),
            ("duplicate_wrapper", duplicate_wrapper),
        ):
            with self.subTest(label=label):
                _, result = self.validate_records(
                    records,
                    mode="required",
                    spec=spec,
                    expected_outcome="fatal",
                )
                self.assertFalse(result["passed"])

    def test_terminal_error_rejects_wrong_selector_owner_without_fallback(self) -> None:
        records = self.generic_terminal_fault_records(owner="cpu_brin")
        _, result = self.validate_records(
            records,
            mode="required",
            spec=campaign.FaultSpec("hfbdiag.fill_launch", 1),
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_selector_policy_contract_mismatch"
        )

    def test_terminal_error_rejects_fallback_flag_status_and_missing_reason(
        self,
    ) -> None:
        spec = campaign.FaultSpec("gogny.serial.memset", 1)
        cases = []
        flagged = self.terminal_fault_records(fallback=True)
        cases.append((flagged, "fallback flag"))
        fallback_status = self.terminal_fault_records()
        fallback_status[2]["status"] = "fallback"
        fallback_status[2]["fallback"] = True
        fallback_status[2]["fallback_reason"] = fallback_status[2]["reason"]
        cases.append((fallback_status, "fallback status"))
        missing_reason = self.terminal_fault_records(reason="")
        cases.append((missing_reason, "missing reason"))
        for records, label in cases:
            with self.subTest(label=label):
                _, result = self.validate_records(
                    records,
                    mode="required",
                    spec=spec,
                    expected_outcome="fatal",
                )
                self.assertFalse(result["passed"])

    def test_terminal_error_rejects_unclosed_and_post_error_device_publication(
        self,
    ) -> None:
        spec = campaign.FaultSpec("hfbdiag.fill_launch", 1)
        unclosed = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="density",
                stage="density",
                phase="density",
                status="selected",
                owner="device",
                iteration=1,
                species="both",
                generation=1,
                reason="transaction_started",
            ),
            strict_audit_record(
                4,
                "required",
                event="hfbdiag",
                stage="hfbdiag",
                phase="hfbdiag",
                status="error",
                owner="no_valid_owner",
                iteration=1,
                species="neutron",
                generation=2,
                reason="hfbdiag_block_eigensolver_failed",
            ),
        ]
        _, result = self.validate_records(
            unclosed,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_pre_error_publication_unclosed")

        post_error = self.generic_terminal_fault_records()
        post_error.append(
            strict_audit_record(
                4,
                "required",
                event="hfbdiag",
                stage="hfbdiag",
                phase="hfbdiag",
                status="committed",
                owner="device",
                iteration=1,
                species="neutron",
                generation=1,
                reason="invalid_post_error_commit",
            )
        )
        _, result = self.validate_records(
            post_error,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_post_error_device_publication")

        post_error_observation = self.generic_terminal_fault_records()
        post_error_observation.append(
            strict_audit_record(
                4,
                "required",
                event="transfer",
                stage="transfer",
                phase="unexpected_cleanup",
                status="observed",
                owner="device",
                direction="H2D",
                reason="",
            )
        )
        _, result = self.validate_records(
            post_error_observation,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_terminal_error_not_final")

    def test_aggregate_qp_root_commit_closes_before_terminal_error(self) -> None:
        spec = campaign.FaultSpec("hfbdiag.fill_launch", 1)
        records = self.policy_prelude("required") + [
            strict_audit_record(
                3,
                "required",
                event="hfbdiag_qp_root",
                stage="hfbdiag_qp_root",
                phase="final_root",
                status="selected",
                owner="aggregate_transaction",
                iteration=50,
                species="both",
                generation=52,
                reason="final_qp_root_begun",
            ),
            strict_audit_record(
                4,
                "required",
                event="hfbdiag_qp_root",
                stage="hfbdiag_qp_root",
                phase="final_root",
                status="committed",
                owner="aggregate_transaction",
                iteration=50,
                species="both",
                generation=52,
                reason="final_qp_root_committed",
            ),
            strict_audit_record(
                5,
                "required",
                event="hfbdiag",
                stage="hfbdiag",
                phase="hfbdiag",
                status="error",
                owner="no_valid_owner",
                iteration=51,
                species="neutron",
                generation=53,
                reason="hfbdiag_block_eigensolver_failed",
            ),
        ]
        _, result = self.validate_records(
            records,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertTrue(result["passed"])

        post_error = self.generic_terminal_fault_records()
        post_error.append(
            strict_audit_record(
                4,
                "required",
                event="hfbdiag_qp_root",
                stage="hfbdiag_qp_root",
                phase="final_root",
                status="committed",
                owner="aggregate_transaction",
                iteration=1,
                species="both",
                generation=1,
                reason="invalid_post_error_root_commit",
            )
        )
        _, result = self.validate_records(
            post_error,
            mode="required",
            spec=spec,
            expected_outcome="fatal",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_post_error_device_publication")

    def test_auxiliary_transfer_error_must_be_unique_and_immediately_precede_policy(
        self,
    ) -> None:
        spec = campaign.FaultSpec("broyden.h2d", 1)

        def transfer(sequence: int) -> dict[str, object]:
            return strict_audit_record(
                sequence,
                "required",
                event="transfer",
                stage="transfer",
                phase="gamdel.brin_cpu_mix",
                status="error",
                owner="device",
                direction="H2D",
                iteration=0,
                species="",
                generation=-1,
                reason="brin_host_seed_h2d_fault_injected",
            )

        policy = strict_audit_record(
            4,
            "required",
            event="broyden",
            stage="broyden",
            phase="broyden",
            status="error",
            owner="cpu_brin",
            iteration=0,
            species="both",
            generation=2,
            reason="brin_host_seed_transaction_failed",
        )
        valid = self.policy_prelude("required") + [
            transfer(3),
            {**policy, "sequence": 4},
        ]
        _, result = self.validate_records(
            valid,
            mode="required",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertTrue(result["passed"])

        intervening = self.policy_prelude("required") + [
            transfer(3),
            strict_audit_record(
                4,
                "required",
                event="transfer",
                stage="transfer",
                phase="unrelated",
                status="observed",
                owner="device",
                direction="H2D",
                reason="",
            ),
            {**policy, "sequence": 5},
        ]
        duplicate = self.policy_prelude("required") + [
            transfer(3),
            {**transfer(4), "phase": "second"},
            {**policy, "sequence": 5},
        ]
        for records in (intervening, duplicate):
            _, result = self.validate_records(
                records,
                mode="required",
                spec=spec,
                expected_outcome="recoverable",
            )
            self.assertFalse(result["passed"])
            self.assertEqual(result["reason"], "fault_audit_unexpected_error_records")

    def test_auxiliary_transfer_must_correlate_to_the_injected_selector(self) -> None:
        spec = campaign.FaultSpec("broyden.h2d", 1)
        transfer = strict_audit_record(
            3,
            "auto",
            event="transfer",
            stage="transfer",
            phase="gamdel.brin_cpu_mix",
            status="error",
            owner="device",
            direction="H2D",
            iteration=0,
            species="both",
            generation=2,
            reason="requested_bytes=42720;brin_host_seed_h2d_fault_injected",
        )
        policy = strict_audit_record(
            4,
            "auto",
            event="broyden",
            stage="broyden",
            phase="broyden",
            status="fallback",
            fallback=True,
            owner="cpu_brin",
            iteration=0,
            species="both",
            generation=2,
            reason="brin_host_seed_transaction_failed",
        )
        self.assertTrue(
            campaign._auxiliary_transfer_matches_fault(
                transfer, policy_record=policy, spec=spec, mode="auto"
            )
        )
        mutations = {
            "event": {"event": "unrelated"},
            "stage": {"stage": "broyden"},
            "requested_mode": {"requested_mode": "required"},
            "effective_mode": {"effective_mode": "required"},
            "phase": {"phase": "unrelated_copy"},
            "direction": {"direction": "D2H"},
            "owner": {"owner": "host"},
            "iteration": {"iteration": 99},
            "generation": {"generation": 99},
            "species": {"species": "proton"},
            "reason": {"reason": "unrelated_copy_failed"},
            "fallback": {
                "fallback": True,
                "fallback_reason": "illegal_transfer_fallback",
            },
        }
        for label, changes in mutations.items():
            with self.subTest(label=label):
                self.assertFalse(
                    campaign._auxiliary_transfer_matches_fault(
                        {**transfer, **changes},
                        policy_record=policy,
                        spec=spec,
                        mode="auto",
                    )
                )
        self.assertFalse(
            campaign._auxiliary_transfer_matches_fault(
                transfer,
                policy_record=policy,
                spec=campaign.FaultSpec("pack_geometry.h2d", 1),
                mode="auto",
            )
        )

    def test_seed_auxiliary_transfer_cannot_spoof_pack_production_occurrence(
        self,
    ) -> None:
        transfer = strict_audit_record(
            3,
            "required",
            event="transfer",
            stage="transfer",
            phase="state.pack_geometry_ho_nodes_seed",
            status="error",
            owner="device",
            direction="H2D",
            iteration=2,
            species="both",
            generation=7,
            reason="pack_geometry_ho_nodes_enqueue_failed",
        )
        policy = strict_audit_record(
            4,
            "required",
            event="brout",
            stage="brout",
            phase="brout",
            status="error",
            owner="no_valid_owner",
            iteration=2,
            species="both",
            generation=7,
            reason="brout_pack_launch_failed",
        )
        self.assertTrue(
            campaign._auxiliary_transfer_matches_fault(
                transfer,
                policy_record={
                    **policy,
                    "event": "pack_geometry",
                    "stage": "pack_geometry",
                },
                spec=campaign.FaultSpec("pack_geometry.launch", 1),
                mode="required",
            )
        )
        self.assertFalse(
            campaign._auxiliary_transfer_matches_fault(
                transfer,
                policy_record=policy,
                spec=campaign.FaultSpec("pack_geometry.launch", 2),
                mode="required",
            )
        )

    def test_auxiliary_transfer_reasons_match_the_source_wrappers_exactly(self) -> None:
        contracts = {
            "broyden.h2d": (
                "broyden",
                "cpu_brin",
                "gamdel.brin_cpu_mix",
                "brin_host_seed_h2d_fault_injected",
            ),
            "pack_geometry.h2d": (
                "pack_geometry",
                "cpu_pack_geometry",
                "state.pack_geometry_ho_nodes_seed",
                "pack_geometry_ho_nodes_enqueue_failed",
            ),
            "pack_geometry.launch": (
                "pack_geometry",
                "cpu_pack_geometry",
                "state.pack_geometry_ho_nodes_seed",
                "pack_geometry_ho_nodes_enqueue_failed",
            ),
            "pack_geometry.async_sync": (
                "pack_geometry",
                "cpu_pack_geometry",
                "state.pack_geometry_ho_nodes_seed",
                "pack_geometry_ho_nodes_async_completion_failed",
            ),
        }
        for selector, (stage, owner, phase, reason) in contracts.items():
            with self.subTest(selector=selector):
                transfer = strict_audit_record(
                    3,
                    "auto",
                    event="transfer",
                    stage="transfer",
                    phase=phase,
                    status="error",
                    owner="device",
                    direction="H2D",
                    iteration=0,
                    species="",
                    generation=-1,
                    reason=f"requested_bytes=8;{reason}",
                )
                policy = strict_audit_record(
                    4,
                    "auto",
                    event=stage,
                    stage=stage,
                    phase=stage,
                    status="fallback",
                    fallback=True,
                    owner=owner,
                    iteration=0,
                    species="both",
                    generation=2,
                    reason=f"{stage}_transaction_failed",
                )
                self.assertTrue(
                    campaign._auxiliary_transfer_matches_fault(
                        transfer,
                        policy_record=policy,
                        spec=campaign.FaultSpec(selector, 1),
                        mode="auto",
                    )
                )
                self.assertFalse(
                    campaign._auxiliary_transfer_matches_fault(
                        {**transfer, "reason": f"requested_bytes=8;{reason}_spoof"},
                        policy_record=policy,
                        spec=campaign.FaultSpec(selector, 1),
                        mode="auto",
                    )
                )

    def test_recoverable_transfer_error_requires_full_normalized_oracle_pass(
        self,
    ) -> None:
        spec = campaign.FaultSpec("broyden.h2d", 1)
        transfer = strict_audit_record(
            3,
            "auto",
            event="transfer",
            stage="transfer",
            phase="gamdel.brin_cpu_mix",
            status="error",
            owner="device",
            direction="H2D",
            reason="requested_bytes=42720;brin_host_seed_h2d_fault_injected",
        )
        fallback = strict_audit_record(
            4,
            "auto",
            event="broyden",
            stage="broyden",
            phase="broyden",
            status="fallback",
            fallback=True,
            owner="cpu_brin",
            iteration=0,
            species="both",
            generation=2,
            reason="brin_host_seed_transaction_failed",
        )
        backend_transition = strict_audit_record(
            5,
            "auto",
            event="backend_selection",
            stage="backend_selection",
            phase="runtime_fallback",
            status=oracle.GPU_AUTO_RUNTIME_CPU_BACKEND_STATUS,
            owner="cpu_nonlinear_frontier",
            iteration=0,
            species="both",
            generation=3,
            reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
        )
        workload_transition = strict_audit_record(
            6,
            "auto",
            event="workload_owner_selection",
            stage="workload_owner_selection",
            phase="runtime_fallback",
            status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
            owner="cpu_nonlinear_frontier",
            iteration=0,
            species="both",
            generation=3,
            reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
        )
        for record in (backend_transition, workload_transition):
            record.update(
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                backend_selected=False,
            )
        records = self.policy_prelude("auto") + [
            transfer,
            fallback,
            backend_transition,
            workload_transition,
        ]
        base, result = self.validate_records(
            records,
            mode="auto",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertEqual(base["reason"], "audit_error_observed")
        self.assertTrue(result["passed"])
        self.assertTrue(result["normalized_auxiliary_transfer_base"]["passed"])

        malformed_tail = records + [{"schema": oracle.GPU_AUDIT_SCHEMA, "sequence": 7}]
        base, result = self.validate_records(
            malformed_tail,
            mode="auto",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertEqual(base["reason"], "audit_fields_missing:7")
        self.assertFalse(result["passed"])

    def test_auto_recovery_requires_explicit_host_publication(self) -> None:
        spec = campaign.FaultSpec("pack_geometry.allocation", 1)
        base, result = self.validate_records(
            self.recoverable_fault_records(),
            mode="auto",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertTrue(base["passed"])
        self.assertTrue(result["passed"])
        self.assertTrue(result["host_publication_valid"])
        self.assertTrue(result["runtime_cpu_transition_valid"])
        self.assertEqual(
            result["runtime_cpu_transition_sequences"],
            {"trigger": 3, "backend": 4, "workload": 5},
        )

        transition_missing = self.recoverable_fault_records()[:3]
        base, result = self.validate_records(
            transition_missing,
            mode="auto",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertTrue(base["passed"], base)
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_runtime_cpu_transition_invalid"
        )

        invalid = self.recoverable_fault_records()
        invalid[2]["owner"] = "no_valid_owner"
        _, result = self.validate_records(
            invalid,
            mode="auto",
            spec=spec,
            expected_outcome="recoverable",
        )
        self.assertFalse(result["passed"])
        self.assertEqual(
            result["reason"], "fault_audit_selector_policy_contract_mismatch"
        )

    def test_auto_recovery_rejects_every_unrelated_fallback(self) -> None:
        records = self.recoverable_fault_records()
        unrelated = strict_audit_record(
            3,
            "auto",
            event="density",
            stage="density",
            phase="density",
            status="fallback",
            fallback=True,
            owner="cpu_density",
            iteration=1,
            species="both",
            generation=2,
            reason="unrelated_density_fallback",
        )
        records = records[:2] + [unrelated] + [dict(record) for record in records[2:]]
        for sequence, record in enumerate(records, start=1):
            record["sequence"] = sequence
        base, result = self.validate_records(
            records,
            mode="auto",
            spec=campaign.FaultSpec("pack_geometry.allocation", 1),
            expected_outcome="recoverable",
        )
        self.assertTrue(base["passed"])
        self.assertFalse(result["passed"])
        self.assertEqual(result["reason"], "fault_audit_unexpected_fallback_records")
        self.assertEqual(result["unexpected_fallback_sequences"], [3])

    def test_recoverable_host_owner_uses_exact_stage_allowlist(self) -> None:
        for owner in ("no_cpu_state", "invalid_host_owner", "device_cpu_candidate"):
            with self.subTest(owner=owner):
                records = self.recoverable_fault_records()
                records[2]["owner"] = owner
                _, result = self.validate_records(
                    records,
                    mode="auto",
                    spec=campaign.FaultSpec("pack_geometry.allocation", 1),
                    expected_outcome="recoverable",
                )
                self.assertFalse(result["passed"])
                self.assertEqual(
                    result["reason"], "fault_audit_selector_policy_contract_mismatch"
                )

    def test_malformed_audit_is_a_closed_failure_not_a_driver_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text('{"valid": true}\n{not-json}\n', encoding="utf-8")
            self.assertEqual(campaign.read_audit_records(path), [])

    def test_auto_contract_requires_reported_fallback_and_golden_result(self) -> None:
        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=True,
            golden_passed=True,
        )
        self.assertTrue(passed)
        self.assertEqual(reasons, ())

        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=False,
            golden_passed=False,
        )
        self.assertFalse(passed)
        self.assertIn("auto_fallback_not_reported", reasons)
        self.assertIn("auto_golden_mismatch", reasons)

    def test_clean_gpu_control_requires_audited_device_ownership_and_both_oracles(
        self,
    ) -> None:
        valid_audit = {
            "passed": True,
            "backend_selected_observed": True,
            "heavy_commit_observed": True,
            "heavy_fallback_observed": False,
            "error_observed": False,
        }
        self.assertTrue(campaign.clean_gpu_audit_ownership_valid(valid_audit))
        for field, value in (
            ("passed", False),
            ("backend_selected_observed", False),
            ("heavy_commit_observed", False),
            ("heavy_fallback_observed", True),
            ("error_observed", True),
        ):
            with self.subTest(audit_field=field):
                damaged = dict(valid_audit)
                damaged[field] = value
                self.assertFalse(campaign.clean_gpu_audit_ownership_valid(damaged))

        valid = {
            "return_code": 0,
            "timed_out": False,
            "controlled_termination": True,
            "fault_marker_observed": False,
            "policy_log_valid": True,
            "audit_valid": True,
            "ownership_valid": True,
            "golden_passed": True,
            "cpu_trajectory_passed": True,
            "input_unchanged": True,
        }
        passed, reasons = campaign.assess_clean_gpu_baseline(**valid)
        self.assertTrue(passed)
        self.assertEqual(reasons, ())
        failures = {
            "return_code": (1, "clean_gpu_nonzero_exit"),
            "timed_out": (True, "clean_gpu_timeout"),
            "controlled_termination": (
                False,
                "clean_gpu_uncontrolled_termination",
            ),
            "fault_marker_observed": (True, "clean_gpu_fault_marker_observed"),
            "policy_log_valid": (False, "clean_gpu_policy_log_invalid"),
            "audit_valid": (False, "clean_gpu_audit_invalid"),
            "ownership_valid": (False, "clean_gpu_ownership_invalid"),
            "golden_passed": (False, "clean_gpu_golden_mismatch"),
            "cpu_trajectory_passed": (
                False,
                "clean_gpu_cpu_trajectory_mismatch",
            ),
            "input_unchanged": (False, "clean_gpu_input_mutated"),
        }
        for field, (value, expected_reason) in failures.items():
            with self.subTest(control_field=field):
                damaged = dict(valid)
                damaged[field] = value
                passed, reasons = campaign.assess_clean_gpu_baseline(**damaged)
                self.assertFalse(passed)
                self.assertIn(expected_reason, reasons)

        not_run = campaign._not_run_clean_gpu_baseline("cpu_baseline_failed")
        self.assertFalse(not_run["passed"])
        self.assertEqual(not_run["failure_code"], "clean_gpu_baseline_mismatch")

    def test_auto_contract_requires_strict_fresh_cpu_trajectory(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            cpu_root = root / "cpu"
            gpu_root = root / "gpu"
            shutil.copytree(self.run5.reference_dir, cpu_root)
            shutil.copytree(self.run5.reference_dir, gpu_root)
            identical = oracle.compare_run_roots(
                self.run5,
                cpu_root,
                gpu_root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )
            self.assertTrue(identical["passed"])
            trajectory = gpu_root / "hfbtho.out"
            text = trajectory.read_text(encoding="utf-8")
            self.assertIn("34.98024093", text)
            trajectory.write_text(
                text.replace("34.98024093", "34.98034093", 1),
                encoding="utf-8",
            )
            mismatch = oracle.compare_run_roots(
                self.run5,
                cpu_root,
                gpu_root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )
            self.assertFalse(mismatch["passed"])
            self.assertFalse(mismatch["channels"]["hfbtho.out"]["rows"]["passed"])

        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=True,
            golden_passed=True,
            cpu_trajectory_passed=False,
            host_publication_valid=True,
            publication_proof_valid=True,
        )
        self.assertFalse(passed)
        self.assertIn("auto_cpu_trajectory_mismatch", reasons)

        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=True,
            golden_passed=True,
            cpu_trajectory_passed=True,
            clean_gpu_trajectory_passed=False,
            host_publication_valid=True,
            publication_proof_valid=True,
        )
        self.assertFalse(passed)
        self.assertIn("auto_clean_gpu_trajectory_mismatch", reasons)

    def test_bounded_named_phase_comparison_keeps_channels_independent(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            reference = self.run5.reference_dir
            candidate = root / "candidate"
            candidate.mkdir()
            for name in oracle.STANDARD_ARTIFACTS:
                shutil.copy2(reference / name, candidate / name)
            complete = campaign.compare_bounded_trajectory_channels(
                reference,
                candidate,
                allow_empty=False,
                minimum_rows=1,
                require_complete=True,
            )
            self.assertTrue(complete["passed"])
            self.assertEqual(
                complete["channels"]["hfbtho.out"]["candidate_rows"], 53
            )
            self.assertEqual(
                complete["channels"]["thoout.dat"]["candidate_rows"], 7
            )

            text = (candidate / "hfbtho.out").read_text(encoding="utf-8")
            (candidate / "hfbtho.out").write_text(
                text.replace("60.09601793", "60.09611793", 1),
                encoding="utf-8",
            )
            mismatch = campaign.compare_bounded_trajectory_channels(
                reference,
                candidate,
                allow_empty=False,
                minimum_rows=1,
                require_complete=True,
            )
            self.assertFalse(mismatch["passed"])
            self.assertFalse(mismatch["channels"]["hfbtho.out"]["passed"])
            self.assertTrue(mismatch["channels"]["thoout.dat"]["passed"])

    def test_named_phase_prefix_rejects_structure_extra_rows_and_nonfinite_values(
        self,
    ) -> None:
        source = self.run5.reference_dir / "hfbtho.out"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            prefix = root / "prefix.out"
            self.copy_trajectory_prefix(source, prefix, 2)
            result = campaign.compare_named_iteration_prefix(
                source,
                prefix,
                allow_empty=False,
                minimum_rows=1,
                require_complete=False,
            )
            self.assertTrue(result["passed"])
            self.assertEqual(result["candidate_rows"], 2)

            structural = root / "structural.out"
            structural.write_text(
                prefix.read_text(encoding="utf-8").replace("0L", "0N", 1),
                encoding="utf-8",
            )
            result = campaign.compare_named_iteration_prefix(
                source,
                structural,
                allow_empty=False,
                require_complete=False,
            )
            self.assertFalse(result["passed"])
            self.assertTrue(
                any("mixing_label" in value or "label" in value for value in result["mismatches"])
            )

            shape = root / "shape.out"
            shape.write_text(
                prefix.read_text(encoding="utf-8").replace(" | ", "   ", 1),
                encoding="utf-8",
            )
            result = campaign.compare_named_iteration_prefix(
                source,
                shape,
                allow_empty=False,
                require_complete=False,
            )
            self.assertFalse(result["passed"])

            nonfinite = root / "nonfinite.out"
            nonfinite.write_text(
                prefix.read_text(encoding="utf-8").replace(
                    "60.09601793", "NaN", 1
                ),
                encoding="utf-8",
            )
            result = campaign.compare_named_iteration_prefix(
                source,
                nonfinite,
                allow_empty=False,
                require_complete=False,
            )
            self.assertFalse(result["passed"])
            self.assertRegex(result["reason"], r"non-(?:finite|numeric)")

            extra = root / "extra.out"
            original = source.read_text(encoding="utf-8")
            first_row = next(
                line
                for line in original.splitlines()
                if re.match(r"^\s*\d+[A-Z]\b", line)
            )
            extra.write_text(original + "\n" + first_row + "\n", encoding="utf-8")
            result = campaign.compare_named_iteration_prefix(
                source,
                extra,
                allow_empty=False,
                require_complete=False,
            )
            self.assertFalse(result["passed"])
            self.assertIn("candidate_has_extra_rows", result["reason"])

    def test_injected_prefix_allows_zero_rows_only_for_declared_pre_row_faults(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            injected = Path(temporary) / "injected"
            injected.mkdir()
            core = self.profile("cr50_core_n1")
            pre_row = campaign.FaultSpec("pack_geometry.allocation", 1)
            result = campaign.compare_injected_trajectory_prefixes(
                cpu_control_root=self.run5.reference_dir,
                gpu_control_root=self.run5.reference_dir,
                injected_root=injected,
                profile=core,
                spec=pre_row,
            )
            self.assertTrue(result["passed"])
            self.assertTrue(result["pre_row_selector"])

            partial = Path(temporary) / "partial"
            partial.mkdir()
            for channel in oracle.STANDARD_ARTIFACTS:
                self.copy_trajectory_prefix(
                    self.run5.reference_dir / channel,
                    partial / channel,
                    1,
                )
            complete_recovery = campaign.compare_injected_trajectory_prefixes(
                cpu_control_root=self.run5.reference_dir,
                gpu_control_root=self.run5.reference_dir,
                injected_root=partial,
                profile=core,
                spec=pre_row,
                require_complete=True,
            )
            self.assertFalse(complete_recovery["passed"])
            self.assertTrue(complete_recovery["require_complete"])
            for channel in oracle.STANDARD_ARTIFACTS:
                self.assertIn(
                    "bounded_control_row_count_mismatch",
                    complete_recovery["cpu_control_prefix"]["channels"][channel][
                        "reason"
                    ],
                )

            late = campaign.FaultSpec("hfbdiag.fill_launch", 1)
            result = campaign.compare_injected_trajectory_prefixes(
                cpu_control_root=self.run5.reference_dir,
                gpu_control_root=self.run5.reference_dir,
                injected_root=injected,
                profile=core,
                spec=late,
            )
            self.assertFalse(result["passed"])
            self.assertFalse(result["pre_row_selector"])
            for channel in oracle.STANDARD_ARTIFACTS:
                self.assertIn(
                    "candidate_zero_rows_not_pre_row_selector",
                    result["cpu_control_prefix"]["channels"][channel]["mismatches"],
                )

    def test_uncontrolled_process_failure_cannot_pass_fault_assessment(self) -> None:
        passed, reasons = campaign.assess_run(
            mode="required",
            return_code=1,
            timed_out=False,
            controlled_termination=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=True,
            matching_fallback_observed=False,
            golden_passed=False,
        )
        self.assertFalse(passed)
        self.assertIn("uncontrolled_termination", reasons)

        passed, reasons = campaign.assess_run(
            mode="required",
            return_code=1,
            timed_out=False,
            controlled_termination=True,
            checked_stop_valid=True,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=True,
            matching_fallback_observed=False,
            golden_passed=False,
        )
        self.assertTrue(passed)
        self.assertEqual(reasons, ())

        passed, reasons = campaign.assess_run(
            mode="required",
            return_code=1,
            timed_out=False,
            controlled_termination=True,
            policy_log_valid=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=True,
            matching_fallback_observed=False,
            golden_passed=False,
        )
        self.assertFalse(passed)
        self.assertIn("policy_log_invalid", reasons)

        for return_code in (2, 130, 139):
            with self.subTest(return_code=return_code):
                passed, reasons = campaign.assess_run(
                    mode="required",
                    return_code=return_code,
                    timed_out=False,
                    controlled_termination=False,
                    policy_log_valid=False,
                    injection_observed=True,
                    audit_valid=True,
                    matching_error_observed=True,
                    matching_fallback_observed=False,
                    golden_passed=False,
                )
                self.assertFalse(passed)
                self.assertIn("required_checked_exit_missing", reasons)
                self.assertIn("uncontrolled_termination", reasons)

    def test_required_contract_requires_reported_error_and_nonzero_exit(self) -> None:
        passed, reasons = campaign.assess_run(
            mode="required",
            return_code=1,
            timed_out=False,
            checked_stop_valid=True,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=True,
            matching_fallback_observed=False,
            golden_passed=False,
        )
        self.assertTrue(passed)
        self.assertEqual(reasons, ())

        passed, reasons = campaign.assess_run(
            mode="required",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=True,
            golden_passed=False,
        )
        self.assertFalse(passed)
        self.assertIn("required_error_not_reported", reasons)
        self.assertIn("required_zero_exit", reasons)
        self.assertIn("required_reported_legal_fallback", reasons)

    def test_auto_fatal_contract_requires_reported_error_and_nonzero_exit(self) -> None:
        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=1,
            timed_out=False,
            checked_stop_valid=True,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=True,
            matching_fallback_observed=False,
            golden_passed=False,
            expected_outcome="fatal",
        )
        self.assertTrue(passed)
        self.assertEqual(reasons, ())

        passed, reasons = campaign.assess_run(
            mode="auto",
            return_code=0,
            timed_out=False,
            injection_observed=True,
            audit_valid=True,
            matching_error_observed=False,
            matching_fallback_observed=True,
            golden_passed=True,
            expected_outcome="fatal",
        )
        self.assertFalse(passed)
        self.assertIn("auto_fatal_zero_exit", reasons)
        self.assertIn("auto_fatal_error_not_reported", reasons)
        self.assertIn("auto_fatal_reported_legal_fallback", reasons)

    def test_parser_exposes_explicit_cpu_oracle_executable(self) -> None:
        parser = campaign.build_parser()
        args = parser.parse_args(["--cpu-exe", "/tmp/test-hfbtho-cpu"])
        self.assertEqual(args.cpu_exe, Path("/tmp/test-hfbtho-cpu"))
        self.assertEqual(
            args.native_harness_exe, campaign.DEFAULT_NATIVE_HARNESS_EXE
        )
        self.assertEqual(
            args.native_harness_attestation,
            campaign.DEFAULT_NATIVE_HARNESS_ATTESTATION,
        )

    def test_parser_restricts_targeted_profiles_to_integration_lanes(self) -> None:
        parser = campaign.build_parser()
        profile_action = next(
            action for action in parser._actions if action.dest == "profile"
        )
        self.assertEqual(
            tuple(profile_action.choices or ()),
            campaign.INTEGRATION_CERTIFICATION_PROFILE_NAMES,
        )
        self.assertNotIn("wel_brin_staged", profile_action.choices or ())
        args = parser.parse_args(
            [
                "--profile",
                "cr50_core_n1",
                "--fault",
                "pack_geometry.allocation:1",
            ]
        )
        self.assertEqual(args.profile, "cr50_core_n1")
        self.assertEqual(
            args.fault, [campaign.FaultSpec("pack_geometry.allocation", 1)]
        )

    def test_native_harness_static_contract_is_build_bound_and_fail_closed(
        self,
    ) -> None:
        profile = self.profile("wel_brin_staged")
        absent = campaign.validate_native_harness_contract(None, None, profile=profile)
        self.assertFalse(absent["passed"])
        self.assertIn("native_harness_executable_absent", absent["reasons"])
        self.assertIn("native_harness_attestation_absent", absent["reasons"])

        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source_root = root / "code" / "src"
            source_root.mkdir(parents=True)
            fixture_source = root / "code" / "tests" / (
                "hfbtho_gpu_wel_brin_fault_fixture.f90"
            )
            fixture_source.parent.mkdir(parents=True)
            fixture_source.write_text("program native_fixture\nend program\n")
            executable = source_root / "fixture"
            executable.write_bytes(b"native-harness-test")
            executable.chmod(0o500)
            build_flavor = "gpu-sm86-test"
            build_root = source_root / "build" / build_flavor
            archive = build_root / "lib" / "libhfbtho_gpu.a"
            archive.parent.mkdir(parents=True)
            archive.write_bytes(b"static-production-library")
            production_object = build_root / "obj" / "gpu_state.o"
            production_object.parent.mkdir(parents=True)
            production_object.write_bytes(b"production-object")
            compile_state = build_root / ".compile-config"
            compile_state.write_text("USE_GPU=1\n", encoding="utf-8")
            link_state = build_root / ".link-config"
            link_state.write_text("USE_GPU=1\n", encoding="utf-8")
            build_manifest = root / "gpu.build-manifest.json"
            build_manifest_payload = {
                "build_binding": {
                    "compile_state_sha256": campaign.file_sha256(compile_state),
                    "link_state_sha256": campaign.file_sha256(link_state),
                }
            }
            build_manifest.write_text(
                json.dumps(build_manifest_payload), encoding="utf-8"
            )
            production_build = {
                "status": "verified",
                "build_flavor": build_flavor,
                "manifest_path": str(build_manifest),
                "manifest_sha256": campaign.file_sha256(build_manifest),
            }
            object_records = [
                {
                    "path": production_object.relative_to(source_root).as_posix(),
                    "sha256": campaign.file_sha256(production_object),
                }
            ]
            object_set_sha256 = hashlib.sha256(
                json.dumps(
                    object_records, sort_keys=True, separators=(",", ":")
                ).encode("utf-8")
            ).hexdigest()
            attestation = source_root / "attestation.json"
            payload = {
                "schema": campaign.NATIVE_HARNESS_SCHEMA,
                "profile": profile.name,
                "runner_kind": "native_harness",
                "selectors": list(campaign.NATIVE_HARNESS_SELECTORS),
                "token_contracts": campaign.NATIVE_HARNESS_TOKEN_CONTRACTS,
                "authority_contracts": campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS,
                "transaction_entrypoint": (
                    "gpu_state_snapshot_wel_pre_hfbdiag_to_host"
                ),
                "invariants": sorted(campaign._NATIVE_HARNESS_INVARIANTS),
                "source": "../tests/hfbtho_gpu_wel_brin_fault_fixture.f90",
                "source_sha256": campaign.file_sha256(fixture_source),
                "executable": executable.relative_to(source_root).as_posix(),
                "executable_sha256": campaign.file_sha256(executable),
                "build_flavor": build_flavor,
                "production_static_library": archive.relative_to(
                    source_root
                ).as_posix(),
                "production_static_library_sha256": campaign.file_sha256(archive),
                "production_object_set_sha256": object_set_sha256,
                "production_objects": object_records,
                "compile_config_sha256": campaign.file_sha256(compile_state),
                "link_config_sha256": campaign.file_sha256(link_state),
            }
            attestation.write_text(json.dumps(payload), encoding="utf-8")
            with mock.patch.object(campaign, "ROOT", root), mock.patch.object(
                campaign, "DEFAULT_NATIVE_HARNESS_SOURCE", fixture_source
            ):
                valid = campaign.validate_native_harness_contract(
                    executable,
                    attestation,
                    profile=profile,
                    production_build=production_build,
                )
                self.assertTrue(valid["passed"], valid["reasons"])

                snapshot = root / "campaign-fixture.snapshot"
                shutil.copy2(executable, snapshot)
                snapshot.chmod(0o500)
                snapshotted = campaign.validate_native_harness_contract(
                    snapshot,
                    attestation,
                    profile=profile,
                    production_build=production_build,
                    attested_path_base=source_root,
                )
                self.assertTrue(snapshotted["passed"], snapshotted["reasons"])

                executable.chmod(0o700)
                executable.write_bytes(b"mutated")
                invalid = campaign.validate_native_harness_contract(
                    executable,
                    attestation,
                    profile=profile,
                    production_build=production_build,
                )
                self.assertFalse(invalid["passed"])
                self.assertIn(
                    "native_harness_attestation_executable_hash_mismatch",
                    invalid["reasons"],
                )
                payload["invariants"] = payload["invariants"][:-1]
                payload["executable_sha256"] = campaign.file_sha256(executable)
                attestation.write_text(json.dumps(payload), encoding="utf-8")
                invalid = campaign.validate_native_harness_contract(
                    executable,
                    attestation,
                    profile=profile,
                    production_build=production_build,
                )
                self.assertFalse(invalid["passed"])
                self.assertIn(
                    "native_harness_attestation_invariants_mismatch",
                    invalid["reasons"],
                )

    def test_native_runtime_attestation_rejects_mutation_or_publication(self) -> None:
        profile = self.profile("wel_brin_staged")
        spec = next(value for value in profile.specs if value.stage == "wel.brin_d2h")
        publication_tokens = {
            token_name: index
            for index, token_name in enumerate(
                campaign.NATIVE_HARNESS_TOKEN_CONTRACTS, start=1
            )
        }
        payload = {
            "schema": campaign.NATIVE_HARNESS_SCHEMA,
            "profile": profile.name,
            "selectors": list(campaign.NATIVE_HARNESS_SELECTORS),
            "selector": spec.stage,
            "occurrence": spec.occurrence,
            "mode": "required",
            "transaction_entrypoint": (
                "gpu_state_snapshot_wel_pre_hfbdiag_to_host"
            ),
            "failure_observed": True,
            "device_snapshot_used": True,
            "host_sentinels_unchanged": True,
            "publication_tokens_unchanged": True,
            "failure_reason": "wel_brin_d2h_fault_injected",
            "policy_owner": "no_valid_owner",
            "checked_error_stop": 1,
            "fresh_subprocess": True,
            "post_fault_cuda_call_count": 0,
            "token_contracts": campaign.NATIVE_HARNESS_TOKEN_CONTRACTS,
            "authority_contracts": campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS,
            "selected_authority_contract": "retained_after_staged_failure",
            "host_sentinel_sha256_before": "a" * 64,
            "host_sentinel_sha256_after": "a" * 64,
            "publication_tokens_before": publication_tokens,
            "publication_tokens_after": publication_tokens,
            "publication_authority_after": {
                "density": True,
                "field": True,
                "rkak": True,
                "brin": True,
            },
        }
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / campaign.NATIVE_HARNESS_RUNTIME_ATTESTATION
            for candidate in profile.specs:
                with self.subTest(selector=candidate.stage):
                    candidate_payload = {
                        **payload,
                        "selector": candidate.stage,
                        "failure_reason": campaign.NATIVE_HARNESS_FAILURE_REASONS[
                            candidate.stage
                        ],
                        "selected_authority_contract": (
                            campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS[
                                f"{candidate.stage}:{candidate.occurrence}"
                            ]
                        ),
                        "publication_authority_after": {
                            name: candidate.stage != "wel.async_sync"
                            for name in ("density", "field", "rkak", "brin")
                        },
                    }
                    path.write_text(json.dumps(candidate_payload), encoding="utf-8")
                    valid = campaign.validate_native_harness_runtime_attestation(
                        path, profile=profile, spec=candidate, mode="required"
                    )
                    self.assertTrue(valid["passed"], valid["mismatches"])
                    if candidate.stage == "wel.async_sync":
                        path.write_text(
                            json.dumps(
                                {
                                    **candidate_payload,
                                    "publication_authority_after": {
                                        name: True
                                        for name in (
                                            "density",
                                            "field",
                                            "rkak",
                                            "brin",
                                        )
                                    },
                                }
                            ),
                            encoding="utf-8",
                        )
                        invalid = campaign.validate_native_harness_runtime_attestation(
                            path, profile=profile, spec=candidate, mode="required"
                        )
                        self.assertFalse(invalid["passed"])
            mutations = (
                {"host_sentinels_unchanged": False},
                {"host_sentinel_sha256_after": "b" * 64},
                {
                    "publication_tokens_after": {
                        **publication_tokens,
                        "rkak_generation": 99,
                    }
                },
                {"token_contracts": {"density_generation": "ignored"}},
                {"authority_contracts": {"wel.brin_d2h:1": "ignored"}},
                {"selected_authority_contract": "revoked_after_async_quarantine"},
                {
                    "publication_authority_after": {
                        "density": True,
                        "field": True,
                        "rkak": False,
                        "brin": True,
                    }
                },
                {"selectors": list(campaign.NATIVE_HARNESS_SELECTORS[:-1])},
                {"failure_reason": "wrong"},
                {"policy_owner": "device"},
                {"fresh_subprocess": False},
                {"post_fault_cuda_call_count": 1},
                {"extra_claim": True},
            )
            for mutation in mutations:
                with self.subTest(mutation=mutation):
                    path.write_text(
                        json.dumps({**payload, **mutation}), encoding="utf-8"
                    )
                    invalid = campaign.validate_native_harness_runtime_attestation(
                        path, profile=profile, spec=spec, mode="required"
                    )
                    self.assertFalse(invalid["passed"])

    def test_native_wel_fixture_requests_complete_tuple_and_stops_cuda_after_fault(
        self,
    ) -> None:
        source = campaign.DEFAULT_NATIVE_HARNESS_SOURCE.read_text(
            encoding="utf-8", errors="strict"
        )
        main_program = source.split("Contains", 1)[0]
        for operation in (
            "gpu_state_register_rkak_storage(",
            "gpu_state_begin_rkak_publication(",
            "gpu_state_mark_rkak_species_complete(",
            "gpu_state_commit_rkak_publication(",
        ):
            self.assertIn(operation, main_program)
        self.assertIn(
            ".True., h_rk, h_ak, d_rk, d_ak, &", main_program
        )
        self.assertIn(
            ".True., h_brin, d_brin, snapshot_success, device_snapshot_used, &",
            main_program,
        )
        for selector in campaign.NATIVE_HARNESS_SELECTORS:
            stage = selector.rsplit(":", 1)[0]
            self.assertIn(f"Case('{stage}')", source)
            self.assertIn(
                f"failure_reason = '{campaign.NATIVE_HARNESS_FAILURE_REASONS[stage]}'",
                source,
            )
        post_snapshot = main_program[main_program.index("density_generation_after =") :]
        for cuda_endpoint in (
            "gpu_init(",
            "gpu_allocate_matrices_checked(",
            "gpu_copy_matrix_h2d_checked(",
            "gpu_default_stream_synchronize_checked(",
        ):
            self.assertNotIn(cuda_endpoint, post_snapshot)
        self.assertIn("post_fault_cuda_call_count\":0", source)
        self.assertIn("fresh_subprocess\":true", source)
        self.assertIn(
            "async_quarantine_expected = Trim(selector_name) == 'wel.async_sync'",
            main_program,
        )
        self.assertIn(
            "async quarantine did not revoke every device publication authority",
            main_program,
        )
        self.assertIn(
            "staged WEL failure unexpectedly revoked device publication authority",
            main_program,
        )

    def test_native_harness_v3_contract_is_exact(self) -> None:
        profile = self.profile("wel_brin_staged")
        self.assertEqual(campaign.NATIVE_HARNESS_SCHEMA.rsplit(".", 1)[-1], "v3")
        self.assertEqual(
            [f"{spec.stage}:{spec.occurrence}" for spec in profile.specs],
            list(campaign.NATIVE_HARNESS_SELECTORS),
        )
        self.assertEqual(
            set(campaign.NATIVE_HARNESS_TOKEN_CONTRACTS),
            {
                "density_generation",
                "field_generation",
                "field_lineage",
                "rkak_generation",
                "rkak_lineage",
                "brin_generation",
                "brin_lineage",
            },
        )
        for spec in profile.specs:
            self.assertEqual(spec.occurrence, 1)
            self.assertEqual(
                campaign.FAULT_POLICY_CONTRACTS[(spec.stage, 1)].reasons,
                frozenset((campaign.NATIVE_HARNESS_FAILURE_REASONS[spec.stage],)),
            )
        self.assertEqual(
            campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS[
                "wel.async_sync:1"
            ],
            "revoked_after_async_quarantine",
        )
        self.assertEqual(
            {
                value
                for key, value in campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS.items()
                if key != "wel.async_sync:1"
            },
            {"retained_after_staged_failure"},
        )
        runner_source = campaign.inspect.getsource(campaign._run_native_harness_one)
        self.assertIn("subprocess.run(", runner_source)
        self.assertNotIn("subprocess.Popen", runner_source)
        makefile = (campaign.ROOT / "code" / "src" / "Makefile").read_text(
            encoding="utf-8", errors="strict"
        )
        recipe = makefile.split(
            "$(HFBTHO_GPU_WEL_BRIN_FAULT_FIXTURE_ATTESTATION):", 1
        )[1].split("\nendif", 1)[0]
        self.assertIn(f'"schema":"{campaign.NATIVE_HARNESS_SCHEMA}"', recipe)
        for selector in campaign.NATIVE_HARNESS_SELECTORS:
            self.assertIn(f'"{selector}"', recipe)
        for token_name, contract in campaign.NATIVE_HARNESS_TOKEN_CONTRACTS.items():
            self.assertIn(f'"{token_name}":"{contract}"', recipe)
        for selector, contract in campaign.NATIVE_HARNESS_AUTHORITY_CONTRACTS.items():
            self.assertIn(f'"{selector}":"{contract}"', recipe)

    def test_default_dispatch_never_silently_uses_legacy_single_case_matrix(
        self,
    ) -> None:
        parser = campaign.build_parser()
        certification_args = parser.parse_args(["--keep-going"])
        with (
            mock.patch.object(campaign, "_run_profile_campaign", return_value=17) as multi,
            mock.patch.object(
                campaign, "_run_single_case_diagnostic_campaign", return_value=23
            ) as legacy,
        ):
            self.assertEqual(campaign.run_campaign(certification_args), 17)
            multi.assert_called_once_with(certification_args)
            legacy.assert_not_called()

        diagnostic_args = parser.parse_args(
            ["--fault", "pack_geometry.allocation:1"]
        )
        with (
            mock.patch.object(campaign, "_run_profile_campaign", return_value=17) as multi,
            mock.patch.object(
                campaign, "_run_single_case_diagnostic_campaign", return_value=23
            ) as legacy,
        ):
            self.assertEqual(campaign.run_campaign(diagnostic_args), 23)
            legacy.assert_called_once_with(diagnostic_args)
            multi.assert_not_called()

        targeted_args = parser.parse_args(
            [
                "--profile",
                "cr50_core_n1",
                "--fault",
                "pack_geometry.allocation:1",
            ]
        )
        with (
            mock.patch.object(campaign, "_run_profile_campaign", return_value=17) as multi,
            mock.patch.object(
                campaign, "_run_single_case_diagnostic_campaign", return_value=23
            ) as targeted,
        ):
            self.assertEqual(campaign.run_campaign(targeted_args), 23)
            targeted.assert_called_once_with(targeted_args)
            multi.assert_not_called()

        profile_without_fault = parser.parse_args(
            ["--profile", "cr50_core_n1"]
        )
        with self.assertRaisesRegex(campaign.FaultCampaignError, "requires at least"):
            campaign.run_campaign(profile_without_fault)

    def test_certification_label_requires_native_harness_contract(self) -> None:
        inventory = {
            "full_profile_keep_going": True,
            "certification_profile_partition": {"passed": True},
            "comprehensive_source_selection": False,
        }
        self.assertEqual(
            campaign.certification_flags(
                passed=True,
                verified_builds=True,
                inventory=inventory,
                m0_categories_complete=True,
            ),
            (False, False),
        )
        inventory["native_harness_contract_satisfied"] = True
        self.assertEqual(
            campaign.certification_flags(
                passed=True,
                verified_builds=True,
                inventory=inventory,
                m0_categories_complete=True,
            ),
            (False, False),
        )
        inventory["deferred_accounting_satisfied"] = True
        self.assertEqual(
            campaign.certification_flags(
                passed=True,
                verified_builds=True,
                inventory=inventory,
                m0_categories_complete=True,
            ),
            (True, False),
        )


if __name__ == "__main__":
    unittest.main()
