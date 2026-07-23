#!/usr/bin/env python3
"""Focused tests for the manifest-driven 16-case HFBTHO oracle."""

from __future__ import annotations

import argparse
import copy
import json
import os
import re
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_reference16_oracle as oracle


ROOT = Path(__file__).resolve().parents[1]


class Reference16OracleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.manifest = oracle.load_manifest()
        cls.by_name = {case.name: case for case in cls.manifest.cases}

    def case(self, name: str) -> oracle.CaseSpec:
        return self.by_name[name]

    def audit_record(
        self,
        sequence: int,
        mode: str,
        *,
        event: str = "runtime_policy",
        status: str = "active",
        fallback: bool = False,
        policy_valid: bool = True,
        backend_selected: bool = False,
        owner: str = "runtime_policy",
        stage: str | None = None,
        phase: str | None = None,
        species: str = "",
        generation: int = -1,
        iteration: int = -1,
        effective_mode: str | None = None,
        backend_known: bool | None = None,
        backend_available: bool | None = None,
        reason: str = "test_fixture",
        trajectory_phase: str | None = None,
    ) -> dict[str, object]:
        backend_state_selected = backend_selected
        if event not in {"runtime_policy", "backend_selection"}:
            # Stage/transfer records in these fixtures follow a selected backend.
            backend_state_selected = True
        resolved_backend_known = event != "runtime_policy"
        resolved_backend_available = backend_state_selected
        if backend_known is not None:
            resolved_backend_known = backend_known
        if backend_available is not None:
            resolved_backend_available = backend_available
        record: dict[str, object] = {
            "schema": oracle.GPU_AUDIT_SCHEMA,
            "sequence": sequence,
            "timestamp": "2026-07-17T00:00:00.000+0000",
            "event": event,
            "stage": event if stage is None else stage,
            "phase": event if phase is None else phase,
            "iteration": iteration,
            "species": species,
            "generation": generation,
            "owner": owner,
            "direction": "",
            "bytes": 0,
            "transferred_bytes": 0,
            "status": status,
            "fallback": fallback,
            "reason": reason,
            "fallback_reason": reason if fallback else "",
            "requested_mode": mode,
            "effective_mode": mode if effective_mode is None else effective_mode,
            "build_gpu": True,
            "policy_valid": policy_valid,
            "backend_known": resolved_backend_known,
            "backend_available": resolved_backend_available,
            "backend_selected": backend_state_selected,
        }
        if trajectory_phase is not None:
            record["trajectory_phase"] = trajectory_phase
        return record

    def planned_cpu_reason(
        self, generation: int, **overrides: object
    ) -> str:
        values: dict[str, object] = {
            "model": "basis_topology_frontier",
            "model_version": 2,
            "generation": generation,
            "nbx": 17,
            "ntx": 165,
            "ndx": 25,
            "nqp": 165,
            "nuv": 2501,
            "block_cubic_work": 362472,
            "mesh_points": 1600,
            "cpu_max_ntx": 256,
            "cpu_max_nuv": 4096,
            "cpu_max_ndx": 32,
            "selection_basis": "deterministic_topology_frontier",
            "force_override": "none",
            "backend_init_attempted": "false",
        }
        values.update(overrides)
        if "fingerprint" not in overrides:
            values["fingerprint"] = (
                f"wp2:nbx={values['nbx']}:ntx={values['ntx']}:ndx={values['ndx']}"
                f":nqp={values['nqp']}:nuv={values['nuv']}"
                f":cubic={values['block_cubic_work']}:mesh={values['mesh_points']}"
                f":cpu_max_ntx={values['cpu_max_ntx']}"
                f":cpu_max_nuv={values['cpu_max_nuv']}"
                f":cpu_max_ndx={values['cpu_max_ndx']}"
            )
        if "telemetry_score" not in overrides:
            values["telemetry_score"] = (
                int(values["block_cubic_work"])
                + 8 * int(values["nuv"])
                + 4 * int(values["nqp"])
                + 2 * int(values["ntx"])
                + 2 * int(values["ndx"])
                + int(values["nbx"])
                + int(values["mesh_points"])
            )
        source_order = (
            "model",
            "model_version",
            "generation",
            "fingerprint",
            "nbx",
            "ntx",
            "ndx",
            "nqp",
            "nuv",
            "block_cubic_work",
            "mesh_points",
            "telemetry_score",
            "cpu_max_ntx",
            "cpu_max_nuv",
            "cpu_max_ndx",
            "selection_basis",
            "force_override",
            "backend_init_attempted",
        )
        return ";".join(f"{key}={values[key]}" for key in source_order)

    def planned_cpu_audit_records(
        self,
        generations: tuple[int, ...] = (1,),
        *,
        reusable_context: bool = False,
    ) -> list[dict[str, object]]:
        records = [
            self.audit_record(
                1,
                "required",
                owner="",
                reason="environment",
            )
        ]
        if reusable_context:
            records.append(
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                    owner="runtime_policy",
                    reason="initialized",
                )
            )
        for generation in generations:
            sequence = len(records) + 1
            records.append(
                self.audit_record(
                    sequence,
                    "required",
                    event="backend_selection",
                    phase="workload_plan",
                    species="both",
                    generation=generation,
                    status="not_attempted",
                    owner="cpu_nonlinear_frontier",
                    effective_mode="off",
                    backend_known=reusable_context,
                    backend_available=reusable_context,
                    reason="topology_planned_cpu_frontier",
                )
            )
            owner_record = self.audit_record(
                sequence + 1,
                "required",
                event="workload_owner_selection",
                phase="basis_boundary",
                species="both",
                generation=generation,
                status="planned_cpu",
                owner="cpu_nonlinear_frontier",
                effective_mode="off",
                backend_known=reusable_context,
                backend_available=reusable_context,
                reason=self.planned_cpu_reason(generation),
            )
            owner_record["backend_selected"] = False
            records.append(owner_record)
        return records

    def runtime_cpu_transition_records(self) -> list[dict[str, object]]:
        """Exact AUTO GPU-to-CPU frontier transfer used by audit tests."""

        records = [
            self.audit_record(1, "auto", owner="", reason="environment"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="selected",
                backend_selected=True,
                reason="cuda_backend_selected",
            ),
            self.audit_record(
                3,
                "auto",
                event="workload_owner_selection",
                phase="basis_boundary",
                species="both",
                generation=1,
                status="planned_gpu",
                owner="gpu_nonlinear_frontier",
                reason=self.planned_cpu_reason(
                    1,
                    selection_basis="validation_force_gpu",
                    force_override="gpu",
                    backend_init_attempted="true",
                ),
            ),
            self.audit_record(
                4,
                "auto",
                event="pack_geometry",
                phase="startup_seed",
                species="both",
                generation=1,
                iteration=0,
                status="fallback",
                fallback=True,
                owner="host_geometry",
                reason="pack_geometry_allocation_fault_injected",
            ),
            self.audit_record(
                5,
                "auto",
                event="backend_selection",
                phase="runtime_fallback",
                species="both",
                generation=2,
                iteration=0,
                status=oracle.GPU_AUTO_RUNTIME_CPU_BACKEND_STATUS,
                owner="cpu_nonlinear_frontier",
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
            ),
            self.audit_record(
                6,
                "auto",
                event="workload_owner_selection",
                phase="runtime_fallback",
                species="both",
                generation=2,
                iteration=0,
                status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
                owner="cpu_nonlinear_frontier",
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                reason=oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON,
            ),
            self.audit_record(
                7,
                "auto",
                event="workload_owner_selection",
                phase="basis_boundary",
                species="both",
                generation=3,
                status=oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS,
                owner="cpu_nonlinear_frontier",
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                reason=self.planned_cpu_reason(
                    3,
                    selection_basis="runtime_stage_auto_fallback",
                    force_override="gpu",
                    backend_init_attempted="false",
                ),
            ),
        ]
        for record in records[4:]:
            record.update(
                backend_known=True,
                backend_available=False,
                backend_selected=False,
            )
        return records

    def stage_contract_records(
        self,
        mode: str,
        contracts: tuple[oracle.GPUStageContract, ...],
        iterations: tuple[int, ...],
        *,
        start_sequence: int = 3,
    ) -> list[dict[str, object]]:
        records: list[dict[str, object]] = []
        sequence = start_sequence
        for contract in contracts:
            contract_iterations = (
                iterations
                if contract.coverage == "trajectory"
                else ((contract.iteration if contract.iteration is not None else 0),)
            )
            for iteration in contract_iterations:
                records.append(
                    self.audit_record(
                        sequence,
                        mode,
                        event=contract.event,
                        stage=contract.stage,
                        phase=contract.phase,
                        species=contract.species,
                        owner=contract.owner,
                        status=contract.status,
                        generation=max(1, sequence - 2),
                        iteration=iteration,
                        trajectory_phase=contract.trajectory_phase,
                    )
                )
                sequence += 1
        return records

    def write_trajectory_artifact(
        self,
        path: Path,
        iterations: tuple[int, ...],
        *,
        duplicate_terminal: bool = False,
        second_phase: bool = False,
    ) -> None:
        lines = ["### REGULAR STAGE", "|HFB+HO> iterations(test)"]
        lines.extend(f"{iteration}B 0 0 0" for iteration in iterations)
        if duplicate_terminal and iterations:
            lines.append(f"{iterations[-1]}N 0 0 0")
        if second_phase:
            lines.extend(("|HFB+THO> iterations(test)", "1B 0 0 0"))
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    def write_ln_trajectory_artifact(
        self,
        path: Path,
        kickoff_iterations: tuple[int, ...],
        regular_iterations: tuple[int, ...],
    ) -> None:
        lines = [
            "Lipkin-Nogami procedure is active: ON",
            "### INITIAL STAGE(constrained calculations)",
            "|HFB+HO> iterations(test)",
            *(f"{iteration}B 0 0 0" for iteration in kickoff_iterations),
            "### REGULAR STAGE (reflection symmetry imposed)",
            "|HFB+HO> iterations(test)",
            *(f"{iteration}L 0 0 0" for iteration in regular_iterations),
        ]
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    def copied_with_replacement(
        self, source: Path, root: Path, old: str, new: str
    ) -> Path:
        target = root / source.name
        text = source.read_text(errors="replace")
        self.assertIn(old, text)
        target.write_text(text.replace(old, new, 1), encoding="utf-8")
        return target

    def copied_with_numeric_delta(
        self,
        source: Path,
        root: Path,
        pattern: str,
        delta: float,
    ) -> Path:
        root.mkdir(parents=True, exist_ok=True)
        text = source.read_text(errors="replace")
        match = re.search(pattern, text, re.MULTILINE | re.IGNORECASE)
        self.assertIsNotNone(match, pattern)
        assert match is not None
        raw = match.group("value")
        decimals = len(raw.lower().split("e", 1)[0].partition(".")[2])
        replacement = f"{float(raw.replace('D', 'E').replace('d', 'e')) + delta:.{decimals}f}"
        start, end = match.span("value")
        target = root / source.name
        target.write_text(text[:start] + replacement + text[end:], encoding="utf-8")
        return target

    def copied_without_canonical_row(
        self,
        source: Path,
        root: Path,
        *,
        species: str,
        zero_v2: bool,
    ) -> Path:
        root.mkdir(parents=True, exist_ok=True)
        lines = source.read_text(errors="replace").splitlines()
        marker = f"#canonical s.p. energies {species}"
        marker_index = next(
            index for index, line in enumerate(lines) if marker in line
        )
        row_index = next(
            index
            for index in range(marker_index + 1, len(lines))
            if (
                len(lines[index].split()) >= 8
                and lines[index].split()[0].isdigit()
                and (float(lines[index].split()[3]) == 0.0) == zero_v2
            )
        )
        del lines[row_index]
        target = root / source.name
        target.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return target

    def copied_with_first_qp_energy_delta(
        self,
        source: Path,
        root: Path,
        *,
        species: str,
        delta: float,
        last_generation: bool = False,
    ) -> Path:
        root.mkdir(parents=True, exist_ok=True)
        lines = source.read_text(errors="replace").splitlines()
        marker = f"#quasiparticle energies {species}"
        marker_indices = [
            index for index, line in enumerate(lines) if marker in line
        ]
        marker_index = marker_indices[-1 if last_generation else 0]
        row_index = next(
            index
            for index in range(marker_index + 1, len(lines))
            if len(lines[index].split()) >= 10 and lines[index].split()[0].isdigit()
        )
        fields = lines[row_index].split()
        fields[2] = f"{float(fields[2]) + delta:.6f}"
        lines[row_index] = " ".join(fields)
        target = root / source.name
        target.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return target

    def copied_with_canonical_qp_energy_delta(
        self,
        source: Path,
        root: Path,
        *,
        species: str,
        canonical_index: int,
        delta: float,
        last_generation: bool = False,
    ) -> Path:
        root.mkdir(parents=True, exist_ok=True)
        lines = source.read_text(errors="replace").splitlines()
        marker = f"#canonical s.p. energies {species}"
        marker_indices = [
            index for index, line in enumerate(lines) if marker in line
        ]
        marker_index = marker_indices[-1 if last_generation else 0]
        row_index = next(
            index
            for index in range(marker_index + 1, len(lines))
            if (
                len(lines[index].split()) >= 8
                and lines[index].split()[0].isdigit()
                and int(lines[index].split()[0]) == canonical_index
            )
        )
        fields = lines[row_index].split()
        fields[1] = f"{float(fields[1]) + delta:.6f}"
        lines[row_index] = " ".join(fields)
        target = root / source.name
        target.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return target

    def copied_case_outputs_with_replacement(
        self,
        case: oracle.CaseSpec,
        root: Path,
        artifact: str,
        old: str,
        new: str,
    ) -> Path:
        root.mkdir(parents=True, exist_ok=True)
        for name in oracle.STANDARD_ARTIFACTS:
            text = (case.reference_dir / name).read_text(errors="replace")
            if name == artifact:
                self.assertIn(old, text)
                text = text.replace(old, new, 1)
            (root / name).write_text(text, encoding="utf-8")
        for contract in case.contracts:
            if contract.source_pass == "canonical":
                continue
            pass_dir = root / "passes" / contract.source_pass
            pass_dir.mkdir(parents=True, exist_ok=True)
            source = (
                root / contract.artifact
                if contract.artifact in oracle.STANDARD_ARTIFACTS
                else case.reference_dir / contract.artifact
            )
            (pass_dir / contract.current_artifact).write_bytes(source.read_bytes())
        return root

    def copied_archive_manifest(
        self, root: Path
    ) -> tuple[Path, Path, oracle.OracleManifest]:
        archive = root / "reference_extracted"
        shutil.copytree(
            ROOT / "data" / "outputs" / "reference_extracted", archive
        )
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(archive)
        manifest_path = root / "manifest.json"
        manifest_path.write_text(json.dumps(raw), encoding="utf-8")
        return archive, manifest_path, oracle.load_manifest(manifest_path)

    def test_manifest_pins_all_sixteen_archived_inputs_and_both_channels(self) -> None:
        self.assertEqual(
            [case.name for case in self.manifest.cases],
            [f"run_{index:06d}" for index in range(1, 17)],
        )
        for case in self.manifest.cases:
            self.assertEqual(
                set(case.gpu_pass_expectations), {"pass1", "pass2"}
            )
            self.assertEqual(case.namelist.parent, case.reference_dir)
            self.assertEqual(case.namelist.name, "hfbtho_NAMELIST.dat")
            for artifact in ("hfbtho_NAMELIST.dat", "hfbtho.out", "thoout.dat"):
                self.assertEqual(
                    oracle.file_sha256(case.reference_dir / artifact),
                    case.hashes[artifact],
                )

        mixed_cases = {
            case.name: case.gpu_pass_expectations
            for case in self.manifest.cases
            if case.gpu_expectation == "device_required"
        }
        self.assertEqual(
            mixed_cases,
            {
                name: {
                    "pass1": "device_required",
                    "pass2": "fallback_allowed",
                }
                for name in (
                    "run_000012",
                    "run_000014",
                )
            },
        )
        self.assertEqual(
            self.case("run_000005").gpu_pass_expectations,
            {"pass1": "planned_cpu", "pass2": "planned_cpu"},
        )

    def test_manifest_scalar_gpu_expectation_remains_a_compatible_default(self) -> None:
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        for item in raw["cases"]:
            item.pop("gpu_pass_expectations", None)
        with tempfile.TemporaryDirectory() as temporary:
            manifest_path = Path(temporary) / "legacy.json"
            manifest_path.write_text(json.dumps(raw), encoding="utf-8")
            legacy = oracle.load_manifest(manifest_path, verify_hashes=False)
        for case in legacy.cases:
            self.assertEqual(
                case.gpu_pass_expectations,
                {"pass1": case.gpu_expectation, "pass2": case.gpu_expectation},
            )

    def test_manifest_rejects_malformed_gpu_pass_expectation_maps(self) -> None:
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        invalid_maps = (
            None,
            {"pass1": "device_required"},
            {
                "pass1": "device_required",
                "pass2": "fallback_allowed",
                "pass3": "fallback_allowed",
            },
            {"pass1": "invalid", "pass2": "fallback_allowed"},
            {"pass1": 1, "pass2": "fallback_allowed"},
        )
        with tempfile.TemporaryDirectory() as temporary:
            manifest_path = Path(temporary) / "invalid.json"
            for invalid_map in invalid_maps:
                with self.subTest(invalid_map=invalid_map):
                    candidate = json.loads(json.dumps(raw))
                    candidate["cases"][0]["gpu_pass_expectations"] = invalid_map
                    manifest_path.write_text(json.dumps(candidate), encoding="utf-8")
                    with self.assertRaisesRegex(
                        oracle.OracleError, "gpu_pass_expectations"
                    ):
                        oracle.load_manifest(manifest_path, verify_hashes=False)

            candidate = json.loads(json.dumps(raw))
            run5 = next(
                item for item in candidate["cases"] if item["name"] == "run_000005"
            )
            run12 = next(
                item for item in candidate["cases"] if item["name"] == "run_000012"
            )
            run5["gpu_stage_contracts"]["pass1"] = run12[
                "gpu_stage_contracts"
            ]["pass1"]
            manifest_path.write_text(json.dumps(candidate), encoding="utf-8")
            with self.assertRaisesRegex(
                oracle.OracleError, "planned_cpu.*must be empty"
            ):
                oracle.load_manifest(manifest_path, verify_hashes=False)

    def test_stage_required_manifest_requires_nonempty_pass_contracts(self) -> None:
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        run15 = next(
            item for item in raw["cases"] if item["name"] == "run_000015"
        )
        run12 = next(
            item for item in raw["cases"] if item["name"] == "run_000012"
        )
        density_contract = copy.deepcopy(
            next(
                contract
                for contract in run12["gpu_stage_contracts"]["pass1"]
                if contract["event"] == "density"
            )
        )
        run15["gpu_expectation"] = "stage_required"
        run15["gpu_pass_expectations"] = {
            "pass1": "stage_required",
            "pass2": "stage_required",
        }
        run15["gpu_stage_contracts"] = {
            "pass1": [copy.deepcopy(density_contract)],
            "pass2": [copy.deepcopy(density_contract)],
        }
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "stage-required.json"
            path.write_text(json.dumps(raw), encoding="utf-8")
            manifest = oracle.load_manifest(path, verify_hashes=False)
            case = next(item for item in manifest.cases if item.name == "run_000015")
            self.assertEqual(
                case.gpu_pass_expectations,
                {"pass1": "stage_required", "pass2": "stage_required"},
            )
            self.assertTrue(case.gpu_stage_contracts["pass1"])
            _, delta, _, _ = oracle._runtime_environment(
                case, "gpu", Path(temporary) / "run", "pass1"
            )
            self.assertEqual(delta["HFBTHO_GPU_MODE"], "required")

            run15["gpu_stage_contracts"]["pass2"] = []
            path.write_text(json.dumps(raw), encoding="utf-8")
            with self.assertRaisesRegex(
                oracle.OracleError,
                r"stage_required gpu_stage_contracts\['pass2'\] must be nonempty",
            ):
                oracle.load_manifest(path, verify_hashes=False)

    def test_manifest_parses_phase_scoped_trajectory_stage_contract(self) -> None:
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        run12 = next(
            item for item in raw["cases"] if item["name"] == "run_000012"
        )
        run16 = next(
            item for item in raw["cases"] if item["name"] == "run_000016"
        )
        density_contract = copy.deepcopy(
            next(
                contract
                for contract in run12["gpu_stage_contracts"]["pass1"]
                if contract["event"] == "density"
            )
        )
        density_contract["trajectory_phase"] = "hfb_ln_regular"
        run16["gpu_stage_contracts"]["pass1"] = [density_contract]
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "phase-scoped.json"
            path.write_text(json.dumps(raw), encoding="utf-8")
            manifest = oracle.load_manifest(path, verify_hashes=False)
            case = next(item for item in manifest.cases if item.name == "run_000016")
            contract = case.gpu_stage_contracts["pass1"][0]
            self.assertEqual(contract.trajectory_phase, "hfb_ln_regular")
            self.assertEqual(
                oracle.gpu_stage_contract_payload(contract)["trajectory_phase"],
                "hfb_ln_regular",
            )

            density_contract["coverage"] = "once"
            path.write_text(json.dumps(raw), encoding="utf-8")
            with self.assertRaisesRegex(
                oracle.OracleError,
                "trajectory_phase requires trajectory coverage",
            ):
                oracle.load_manifest(path, verify_hashes=False)

    def test_manifest_hash_verification_fails_closed_without_touching_archive(self) -> None:
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        raw["cases"][0]["hashes"]["hfbtho.out"] = "0" * 64
        with tempfile.TemporaryDirectory() as temporary:
            manifest_path = Path(temporary) / "tampered.json"
            manifest_path.write_text(json.dumps(raw), encoding="utf-8")
            with self.assertRaisesRegex(oracle.OracleError, "archive hash mismatch"):
                oracle.load_manifest(manifest_path)

    def test_output_destinations_cannot_resolve_inside_golden_archive(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, manifest_path, manifest = self.copied_archive_manifest(root)
            alias = root / "archive-alias"
            alias.symlink_to(archive, target_is_directory=True)
            unsafe_destinations = (
                archive,
                archive / "not-created" / "result.json",
                archive / "run_000005" / "not-created" / "result.json",
                alias / "not-created" / "result.json",
            )
            for destination in unsafe_destinations:
                with self.subTest(destination=destination), self.assertRaisesRegex(
                    oracle.OracleError, "immutable golden archive"
                ):
                    oracle._assert_destination_outside_archive(
                        manifest, destination, option="test output"
                    )

            safe = root / "safe" / "result.json"
            oracle._assert_destination_outside_archive(
                manifest, safe, option="test output"
            )

            archive_output = archive / "run_000005" / "inventory.json"
            archive_args = argparse.Namespace(
                manifest=manifest_path,
                case=["run_000005"],
                output=archive_output,
                verbose=False,
            )
            with self.assertRaisesRegex(oracle.OracleError, "immutable golden archive"):
                oracle.command_archive(archive_args)
            self.assertFalse(archive_output.exists())

            run_root = alias / "new-campaign"
            run_args = argparse.Namespace(
                manifest=manifest_path,
                case=["run_000005"],
                output_root=run_root,
            )
            with self.assertRaisesRegex(oracle.OracleError, "immutable golden archive"):
                oracle.command_run(run_args)
            self.assertFalse(run_root.exists())

    def test_archive_state_covers_exact_full_inventory_and_hashes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, _, manifest = self.copied_archive_manifest(root)
            before = oracle._capture_pinned_archive_state(manifest)
            self.assertEqual(len(before["cases"]), 16)
            self.assertEqual(
                sum(
                    len(case["artifacts"])
                    for case in before["cases"].values()
                ),
                54,
            )

            target = archive / "run_000005" / "hfbtho.out"
            original = target.read_bytes()
            target.write_bytes(original + b"mutated\n")
            with self.assertRaisesRegex(
                oracle.OracleError, "golden archive hash changed"
            ):
                oracle._verify_pinned_archive_unchanged(
                    manifest, before, context="test mutation"
                )
            target.write_bytes(original)

            extra = archive / "run_000005" / "undeclared.out"
            extra.write_text("extra\n", encoding="utf-8")
            with self.assertRaisesRegex(
                oracle.OracleError, "golden archive inventory changed"
            ):
                oracle._verify_pinned_archive_unchanged(
                    manifest, before, context="test extra"
                )
            extra.unlink()
            oracle._verify_pinned_archive_unchanged(
                manifest, before, context="restored synthetic archive"
            )

    def test_archive_guard_verifies_after_failed_campaign(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            archive, manifest_path, _ = self.copied_archive_manifest(root)
            target = archive / "run_000005" / "hfbtho.out"

            def mutate_then_fail(
                args: argparse.Namespace, manifest: oracle.OracleManifest
            ) -> int:
                del args, manifest
                target.write_bytes(target.read_bytes() + b"changed during failure\n")
                raise RuntimeError("synthetic campaign failure")

            args = argparse.Namespace(
                manifest=manifest_path,
                case=["run_000005"],
                output=None,
                verbose=False,
            )
            with mock.patch.object(
                oracle, "_command_archive_loaded", side_effect=mutate_then_fail
            ), self.assertRaisesRegex(
                oracle.OracleError,
                "golden archive immutability violation after archive verification",
            ):
                oracle.command_archive(args)

    def test_safe_archive_output_preserves_cli_behavior(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            _, manifest_path, manifest = self.copied_archive_manifest(root)
            before = oracle._capture_pinned_archive_state(manifest)
            output = root / "safe" / "inventory.json"
            args = argparse.Namespace(
                manifest=manifest_path,
                case=["run_000005"],
                output=output,
                verbose=False,
            )
            self.assertEqual(oracle.command_archive(args), 0)
            self.assertTrue(output.is_file())
            inventory = json.loads(output.read_text(encoding="utf-8"))
            self.assertEqual(inventory["case_count"], 1)
            self.assertEqual(inventory["cases"][0]["name"], "run_000005")
            oracle._verify_pinned_archive_unchanged(
                manifest, before, context="safe archive output"
            )

    def test_run008_uses_its_archived_unconstrained_temperature_input(self) -> None:
        case = self.case("run_000008")
        metadata = oracle.parse_namelist_semantics(case.namelist)
        self.assertEqual(
            case.namelist,
            ROOT
            / "data"
            / "outputs"
            / "reference_extracted"
            / "run_000008"
            / "hfbtho_NAMELIST.dat",
        )
        self.assertTrue(metadata["temperature_on"])
        self.assertEqual(metadata["temperature"], 1.5)
        self.assertFalse(metadata["constraints_on"])
        self.assertFalse(metadata["kickoff_constraints_on"])
        old_fixture = ROOT / "data" / "hfbtho_NAMELIST_Cr50_N12_temp.dat"
        self.assertTrue(old_fixture.is_file())
        self.assertNotEqual(
            oracle.file_sha256(case.namelist), oracle.file_sha256(old_fixture)
        )

    def test_amp_is_a_projection_mode_even_when_legacy_projection_flag_is_zero(self) -> None:
        metadata = oracle.parse_namelist_semantics(self.case("run_000004").namelist)
        self.assertFalse(metadata["legacy_projection_on"])
        self.assertFalse(metadata["pnp_on"])
        self.assertTrue(metadata["amp_on"])
        self.assertTrue(metadata["projection_on"])
        self.assertEqual(metadata["projection_modes"], ["AMP"])

    def test_negative_lambda_is_kickoff_not_persistent_constraint(self) -> None:
        metadata = oracle.parse_namelist_semantics(self.case("run_000016").namelist)
        self.assertEqual(metadata["persistent_constraint_lambdas"], [])
        self.assertEqual(metadata["kickoff_constraint_lambdas"], [2])
        self.assertFalse(metadata["constraints_on"])
        self.assertTrue(metadata["kickoff_constraints_on"])
        self.assertTrue(metadata["initial_constraints_on"])
        self.assertTrue(metadata["lipkin_nogami"])

    def test_archive_inventory_keeps_standard_channels_separate(self) -> None:
        inventory = oracle.archive_inventory(self.manifest, self.manifest.cases)
        self.assertEqual(inventory["case_count"], 16)
        run13 = next(item for item in inventory["cases"] if item["name"] == "run_000013")
        self.assertEqual(set(run13["channels"]), {"hfbtho.out", "thoout.dat"})
        self.assertEqual(run13["channels"]["hfbtho.out"]["energy"], -2632.453445)
        self.assertEqual(run13["channels"]["thoout.dat"]["energy"], -2632.453446)
        self.assertEqual(run13["channels"]["hfbtho.out"]["iteration_rows"], 71)
        self.assertEqual(run13["channels"]["thoout.dat"]["iteration_rows"], 5)
        run5 = next(item for item in inventory["cases"] if item["name"] == "run_000005")
        self.assertEqual(
            run5["gpu_pass_expectations"],
            {"pass1": "planned_cpu", "pass2": "planned_cpu"},
        )

    def test_ln_energy_parser_selects_corrected_total_per_channel(self) -> None:
        case = self.case("run_000016")
        hfb_energy, hfb_kind = oracle.parse_total_energy(case.reference_dir / "hfbtho.out")
        tho_energy, tho_kind = oracle.parse_total_energy(case.reference_dir / "thoout.dat")
        self.assertEqual(hfb_kind, "lipkin_nogami_corrected")
        self.assertEqual(tho_kind, "lipkin_nogami_corrected")
        self.assertEqual(hfb_energy, -1101.525812)
        self.assertEqual(tho_energy, -1101.525804)
        self.assertNotEqual(hfb_energy, tho_energy)
        comparison = oracle.compare_standard_channel(
            case.reference_dir / "hfbtho.out",
            case.reference_dir / "thoout.dat",
            row_policy="none",
        )
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["energy_abs_diff"], oracle.DEFAULT_ENERGY_TOL)

    def test_projection_parser_covers_amp_and_particle_number_projection(self) -> None:
        amp_case = self.case("run_000004")
        amp = oracle.parse_projection(amp_case.reference_dir / "projections.out")
        self.assertTrue(amp["amp_on"])
        self.assertFalse(amp["pnp_on"])
        self.assertEqual(len(amp["rotational_mesh"]), 15)
        self.assertEqual(len(amp["angular_content"]), 6)
        self.assertEqual(
            [item["sector"] for item in amp["projected_energies"]],
            ["J=0", "J=2", "J=4", "J=6", "J=8", "J=10"],
        )
        self.assertEqual(
            [table["sector"] for table in amp["component_tables"]],
            ["J=0", "J=2", "J=4", "J=6", "J=8", "J=10"],
        )
        self.assertEqual(
            [len(table["components"]) for table in amp["component_tables"]],
            [23, 23, 23, 23, 23, 23],
        )
        self.assertEqual(
            amp["component_tables"][0]["components"][0],
            {
                "label": "rms-radius",
                "values": [3.555220, 3.504003, 3.530657],
            },
        )

        for case_name, particle_rows in (("run_000006", 1), ("run_000007", 49)):
            with self.subTest(case_name=case_name):
                pnp_case = self.case(case_name)
                pnp = oracle.parse_projection(
                    pnp_case.reference_dir / "projections.out"
                )
                self.assertFalse(pnp["amp_on"])
                self.assertTrue(pnp["pnp_on"])
                self.assertEqual(len(pnp["gauge_mesh"]), 15)
                self.assertEqual(len(pnp["particle_content"]), particle_rows)
                self.assertEqual(pnp["projected_energies"][0]["sector"], "PNP")
                self.assertEqual(
                    [table["sector"] for table in pnp["component_tables"]],
                    ["PNP"],
                )
                self.assertEqual(
                    len(pnp["component_tables"][0]["components"]), 21
                )

    def test_projection_comparator_rejects_projected_energy_drift(self) -> None:
        source = self.case("run_000004").reference_dir / "projections.out"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "-532.307952", "-532.207952"
            )
            comparison = oracle.compare_artifact(
                "projection", source, changed, abs_tol=1.0e-6
            )
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)

    def test_projection_comparator_rejects_amp_component_drift(self) -> None:
        source = self.case("run_000004").reference_dir / "projections.out"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "475.811944", "475.911944"
            )
            comparison = oracle.compare_artifact("projection", source, changed)
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)
        self.assertTrue(
            any("component_tables" in item for item in comparison["mismatches"]),
            comparison,
        )

    def test_projection_comparator_rejects_pnp_component_drift(self) -> None:
        source = self.case("run_000007").reference_dir / "projections.out"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "-1500.346077", "-1500.246077"
            )
            comparison = oracle.compare_artifact("projection", source, changed)
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)
        self.assertTrue(
            any("component_tables" in item for item in comparison["mismatches"]),
            comparison,
        )

    def test_density_parser_and_comparator_preserve_shape_and_values(self) -> None:
        source = self.case("run_000011").reference_dir / "density.dat"
        density = oracle.parse_density(source)
        self.assertEqual(density["row_count"], 1991)
        self.assertEqual(density["column_count"], 2)
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "0.917007E-01", "0.817007E-01"
            )
            comparison = oracle.compare_artifact(
                "density", source, changed, abs_tol=1.0e-8
            )
        self.assertFalse(comparison["passed"])
        self.assertAlmostEqual(comparison["max_abs_diff"], 0.01)

    def test_contract_defaults_use_projection_and_density_specific_tolerances(self) -> None:
        projection = self.case("run_000004").reference_dir / "projections.out"
        projection_result = oracle.compare_artifact(
            "projection", projection, projection
        )
        self.assertTrue(projection_result["passed"])
        self.assertEqual(
            projection_result["numeric_tolerance"], oracle.DEFAULT_PROJECTION_TOL
        )

        density = self.case("run_000011").reference_dir / "density.dat"
        density_result = oracle.compare_artifact("density", density, density)
        self.assertTrue(density_result["passed"])
        self.assertTrue(density_result["coordinates_exact"])
        self.assertEqual(
            density_result["numeric_tolerance"], oracle.DEFAULT_DENSITY_TOL
        )

    def test_density_coordinates_are_exact_even_below_value_tolerance(self) -> None:
        source = self.case("run_000011").reference_dir / "density.dat"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "0.100000E+00", "0.100001E+00"
            )
            comparison = oracle.compare_artifact("density", source, changed)
        self.assertFalse(comparison["passed"])
        self.assertFalse(comparison["coordinates_exact"])
        self.assertEqual(comparison["coordinate_mismatch_count"], 1)

    def test_collective_fission_parser_and_comparator_cover_embedded_artifact(self) -> None:
        source = self.case("run_000013").reference_dir / "hfbtho.out"
        payload = oracle.parse_collective_fission(source)
        self.assertEqual(payload["zpe"]["ATDHFB"], [1.518871, 2.144402, 1.661844])
        self.assertEqual(sorted(payload["inertia"]), ["M_22", "M_32", "M_33"])
        self.assertEqual(payload["fragments"]["mass_a"], [159.462, 80.538])
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "1.518871", "1.618871"
            )
            comparison = oracle.compare_artifact(
                "collective_fission", source, changed, abs_tol=1.0e-6
            )
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)

    def test_pairing_regularization_parser_and_comparator_cover_final_block(self) -> None:
        source = self.case("run_000015").reference_dir / "hfbtho.out"
        payload = oracle.parse_pairing_regularization(source)
        self.assertTrue(payload["active"])
        self.assertEqual(payload["couplings"], [-370.2, -370.2, 0.5, 0.5])
        self.assertEqual(payload["pairing_energy"], [-11.920339, -0.0, -11.920339])
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source, Path(temporary), "-11.920339", "-11.820339"
            )
            comparison = oracle.compare_artifact(
                "pairing_regularization", source, changed, abs_tol=1.0e-6
            )
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)

    def test_qp_canonical_parser_covers_both_species_and_both_channels(self) -> None:
        expected = {
            "run_000015": {
                "neutrons": (995, 978, -1670.6546785859803),
                "protons": (871, 1745, -1125.7900619968034),
            },
            "run_000016": {
                "neutrons": (780, 530, -1252.8481022727424),
                "protons": (680, 356, -1102.2119920599998),
            },
        }
        for case_name, species_expected in expected.items():
            case = self.case(case_name)
            with self.subTest(case=case_name, artifact="hfbtho.out"):
                hfb_tables = oracle.parse_qp_canonical_tables(
                    case.reference_dir / "hfbtho.out"
                )
                self.assertFalse(hfb_tables["present"])
                for species in ("neutrons", "protons"):
                    self.assertFalse(
                        hfb_tables["species"][species]["quasiparticle"]["present"]
                    )
                    self.assertEqual(
                        hfb_tables["species"][species]["canonical"]["rows"], []
                    )
            with self.subTest(case=case_name, artifact="thoout.dat"):
                tables = oracle.parse_qp_canonical_tables(
                    case.reference_dir / "thoout.dat"
                )
                self.assertTrue(tables["present"])
                for species, (qp_rows, canonical_rows, energy_sum) in (
                    species_expected.items()
                ):
                    qp = tables["species"][species]["quasiparticle"]
                    canonical = tables["species"][species]["canonical"]
                    self.assertEqual(len(qp["rows"]), qp_rows)
                    self.assertEqual(qp["active_count"], qp_rows)
                    self.assertEqual(len(canonical["rows"]), canonical_rows)
                    self.assertEqual(canonical["sum_energy_v2"], energy_sum)

        run15 = oracle.parse_qp_canonical_tables(
            self.case("run_000015").reference_dir / "thoout.dat"
        )
        neutron_qp = run15["species"]["neutrons"]["quasiparticle"]["rows"][0]
        proton_canonical = run15["species"]["protons"]["canonical"]["rows"][0]
        self.assertEqual(
            neutron_qp["labels"],
            {
                "index": 1,
                "block": 1,
                "state_within_block": 1,
                "two_omega": 1,
                "parity": "+",
                "nn": 4,
                "nz": 1,
                "nl": 1,
            },
        )
        self.assertEqual(neutron_qp["values"]["occupation"], 0.69375734)
        self.assertEqual(proton_canonical["labels"]["index"], 1)
        self.assertEqual(
            proton_canonical["values"]["canonical_qp_energy"], -5.340903
        )

    def test_run15_archive_channel_uses_paired_canonical_physics(self) -> None:
        case = self.case("run_000015")
        reference = case.reference_dir / "thoout.dat"
        zero_row = (
            "   3   72.276566   72.276015   0.00000000   0.00000000"
            "   0.2975   0.6793  1+[16,16, 0]"
        )
        proton_row = (
            "   1   -5.340903  -11.139747   1.00000000   0.00000000"
            "  -0.0000   0.6009  1+[ 4, 2, 0]"
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary) / "current"
            root.mkdir()
            for artifact in oracle.STANDARD_ARTIFACTS:
                (root / artifact).write_bytes(
                    (case.reference_dir / artifact).read_bytes()
                )
            text = (root / "thoout.dat").read_text(errors="replace")
            self.assertEqual(text.count(zero_row), 1)
            (root / "thoout.dat").write_text(
                text.replace(zero_row + "\n", "", 1), encoding="utf-8"
            )
            for contract in case.contracts:
                pass_dir = root / "passes" / contract.source_pass
                pass_dir.mkdir(parents=True, exist_ok=True)
                (pass_dir / contract.current_artifact).write_bytes(
                    (root / contract.artifact).read_bytes()
                )

            standard = oracle.compare_standard_channel(
                reference,
                root / "thoout.dat",
                row_policy="none",
                case_name=case.name,
            )
            strict = oracle.compare_standard_channel(
                reference,
                root / "thoout.dat",
                row_policy="strict",
                case_name=case.name,
            )
            complete = oracle.compare_case_to_root(
                case,
                root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )

            nonzero = Path(temporary) / "nonzero"
            nonzero.mkdir()
            nonzero_path = nonzero / "thoout.dat"
            nonzero_path.write_text(
                reference.read_text(errors="replace").replace(
                    zero_row,
                    zero_row.replace("0.00000000", "0.00000001", 1),
                    1,
                ),
                encoding="utf-8",
            )
            unpaired = Path(temporary) / "unpaired"
            unpaired.mkdir()
            unpaired_path = unpaired / "thoout.dat"
            reference_text = reference.read_text(errors="replace")
            self.assertEqual(reference_text.count(proton_row), 1)
            unpaired_path.write_text(
                reference_text.replace(proton_row + "\n", "", 1),
                encoding="utf-8",
            )
            nonzero_result = oracle.compare_standard_channel(
                reference,
                nonzero_path,
                row_policy="none",
                case_name=case.name,
            )
            unpaired_result = oracle.compare_standard_channel(
                reference,
                unpaired_path,
                row_policy="none",
                case_name=case.name,
            )

        self.assertTrue(standard["passed"], standard)
        policy = standard["observables"]["archive_semantic_policy"]
        self.assertEqual(policy["paired_species"], ["neutrons"])
        self.assertEqual(
            policy["reference_raw_canonical_row_counts"]["0"]["neutrons"],
            978,
        )
        self.assertEqual(
            policy["current_raw_canonical_row_counts"]["0"]["neutrons"],
            977,
        )
        self.assertTrue(strict["passed"], strict)
        self.assertEqual(
            strict["qp_canonical_tables"]["canonical_row_policy"]["paired"],
            "nonzero_printed_v2_by_canonical_index",
        )
        self.assertTrue(complete["passed"], complete)
        self.assertFalse(nonzero_result["passed"])
        self.assertFalse(unpaired_result["passed"])

    def test_archive_paired_canonical_policies_are_case_scoped(self) -> None:
        full_qp_cases = {
            "run_000006",
            "run_000007",
            "run_000008",
            "run_000013",
        }
        for case_name in (
            "run_000006",
            "run_000007",
            "run_000008",
            "run_000013",
        ):
            with self.subTest(case=case_name), tempfile.TemporaryDirectory() as temporary:
                source = self.case(case_name).reference_dir / "thoout.dat"
                root = Path(temporary)
                changed = self.copied_without_canonical_row(
                    source,
                    root / "zero-row",
                    species="protons",
                    zero_v2=True,
                )
                archive_result = oracle.compare_standard_channel(
                    source,
                    changed,
                    row_policy="none",
                    case_name=case_name,
                )
                strict_result = oracle.compare_standard_channel(
                    source,
                    changed,
                    row_policy="strict",
                    case_name=case_name,
                )
                policy = archive_result["observables"]["archive_semantic_policy"]
                self.assertTrue(archive_result["passed"], archive_result)
                self.assertTrue(strict_result["passed"], strict_result)
                self.assertEqual(policy["paired_species"], ["neutrons", "protons"])
                self.assertEqual(
                    policy["full_qp_tables_enforced"],
                    case_name in full_qp_cases,
                )

                if case_name in full_qp_cases:
                    qp_changed = self.copied_with_first_qp_energy_delta(
                        source,
                        root / "qp-drift",
                        species="neutrons",
                        delta=0.01,
                    )
                    qp_result = oracle.compare_standard_channel(
                        source,
                        qp_changed,
                        row_policy="none",
                        case_name=case_name,
                    )
                    self.assertFalse(qp_result["passed"], qp_result)
                    self.assertFalse(
                        qp_result["observables"]["qp_canonical_tables"]["passed"]
                    )
                    if case_name == "run_000007":
                        incoherent = self.copied_with_canonical_qp_energy_delta(
                            source,
                            root / "incoherent-null-state",
                            species="neutrons",
                            canonical_index=203,
                            delta=1.9e-5,
                        )
                        incoherent_result = oracle.compare_standard_channel(
                            source,
                            incoherent,
                            row_policy="none",
                            case_name=case_name,
                        )
                        self.assertFalse(incoherent_result["passed"])
                        self.assertFalse(
                            incoherent_result["qp_canonical_tables"]["passed"]
                        )
                        covariance = incoherent_result["observables"][
                            "qp_canonical_tables"
                        ]["null_state_energy_covariance"]
                        self.assertFalse(covariance["passed"], covariance)

    def test_run001_archive_control_policy_keeps_blocking_strict(self) -> None:
        source = self.case("run_000001").reference_dir / "hfbtho.out"
        qp_source = self.case("run_000001").reference_dir / "thoout.dat"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            text = source.read_text(errors="replace")
            coherent = root / "coherent.out"
            coherent.write_text(
                text.replace(
                    "lambda (ala) ........      -9.536052     -11.775942",
                    "lambda (ala) ........      -9.536052     -11.775948",
                    1,
                ).replace(
                    "proton  eqpmin=   1.5249739019808151",
                    "proton  eqpmin=   1.5249676964789547",
                    1,
                ),
                encoding="utf-8",
            )
            archive_result = oracle.compare_standard_channel(
                source,
                coherent,
                row_policy="none",
                case_name="run_000001",
            )
            strict_result = oracle.compare_standard_channel(
                source,
                coherent,
                row_policy="strict",
                case_name="run_000001",
            )

            broken_relation = root / "broken-relation.out"
            broken_relation.write_text(
                text.replace(
                    "proton  eqpmin=   1.5249739019808151",
                    "proton  eqpmin=   1.5249689019808151",
                    1,
                ),
                encoding="utf-8",
            )
            broken_result = oracle.compare_standard_channel(
                source,
                broken_relation,
                row_policy="none",
                case_name="run_000001",
            )

            changed_block = root / "changed-block.out"
            self.assertIn(
                "num=   1 block=   2 state=   2    27",
                text,
            )
            changed_block.write_text(
                text.replace(
                    "num=   1 block=   2 state=   2    27",
                    "num=   1 block=  99 state=   2    27",
                    1,
                ),
                encoding="utf-8",
            )
            blocked_result = oracle.compare_standard_channel(
                source,
                changed_block,
                row_policy="none",
                case_name="run_000001",
            )
            qp_changed = self.copied_with_first_qp_energy_delta(
                qp_source,
                root / "qp-drift",
                species="neutrons",
                delta=0.01,
            )
            qp_result = oracle.compare_standard_channel(
                qp_source,
                qp_changed,
                row_policy="none",
                case_name="run_000001",
            )
            incoherent_qp = self.copied_with_first_qp_energy_delta(
                qp_source,
                root / "incoherent-final-proton-qp",
                species="protons",
                delta=9.0e-6,
                last_generation=True,
            )
            incoherent_qp_result = oracle.compare_standard_channel(
                qp_source,
                incoherent_qp,
                row_policy="none",
                case_name="run_000001",
            )
            incoherent_canonical = self.copied_with_canonical_qp_energy_delta(
                qp_source,
                root / "incoherent-final-proton-canonical",
                species="protons",
                canonical_index=1,
                delta=1.0e-5,
                last_generation=True,
            )
            incoherent_canonical_result = oracle.compare_standard_channel(
                qp_source,
                incoherent_canonical,
                row_policy="none",
                case_name="run_000001",
            )
            early_zero_removed = self.copied_without_canonical_row(
                qp_source,
                root / "early-collapsed-zero-row",
                species="neutrons",
                zero_v2=True,
            )
            early_zero_result = oracle.compare_standard_channel(
                qp_source,
                early_zero_removed,
                row_policy="none",
                case_name="run_000001",
            )

        self.assertTrue(archive_result["passed"], archive_result)
        self.assertFalse(strict_result["passed"])
        self.assertTrue(
            archive_result["observables"]["collapsed_proton_control"]["passed"]
        )
        self.assertFalse(broken_result["passed"])
        self.assertFalse(blocked_result["passed"])
        self.assertFalse(qp_result["passed"])
        self.assertTrue(
            qp_result["observables"]["qp_canonical_tables"]["enforced"]
        )
        for incoherent_result in (
            incoherent_qp_result,
            incoherent_canonical_result,
        ):
            self.assertFalse(incoherent_result["passed"])
            self.assertFalse(incoherent_result["qp_canonical_tables"]["passed"])
            invariants = incoherent_result["observables"][
                "qp_canonical_tables"
            ]["final_collapsed_proton_invariants"]
            self.assertFalse(invariants["passed"], invariants)
        self.assertFalse(early_zero_result["passed"])
        self.assertEqual(
            early_zero_result["qp_canonical_tables"][
                "reference_paired_species"
            ],
            [[], [], [], [], ["neutrons"], ["neutrons"]],
        )

    def test_generic_archive_qp_owner_is_full_and_ignores_only_diagnostic_ho_labels(
        self,
    ) -> None:
        source = self.case("run_000005").reference_dir / "thoout.dat"
        qp_row = (
            "  57    3    43.293613   31.116068   43.291995    3.304263"
            "    0.00001869   0.3744   0.4764  3+[ 6, 2, 2]"
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            qp_changed = self.copied_with_first_qp_energy_delta(
                source,
                root / "qp-energy",
                species="neutrons",
                delta=0.01,
            )
            qp_result = oracle.compare_standard_channel(
                source,
                qp_changed,
                row_policy="none",
                case_name="run_000005",
            )
            (root / "diagnostic-label").mkdir()
            diagnostic_changed = self.copied_with_replacement(
                source,
                root / "diagnostic-label",
                qp_row,
                qp_row.replace("[ 6, 2, 2]", "[ 6, 4, 2]"),
            )
            diagnostic_result = oracle.compare_standard_channel(
                source,
                diagnostic_changed,
                row_policy="none",
                case_name="run_000005",
            )
            (root / "physical-label").mkdir()
            physical_changed = self.copied_with_replacement(
                source,
                root / "physical-label",
                qp_row,
                qp_row.replace("  57    3", "  57    4"),
            )
            physical_result = oracle.compare_standard_channel(
                source,
                physical_changed,
                row_policy="none",
                case_name="run_000005",
            )

        self.assertFalse(qp_result["passed"])
        self.assertTrue(qp_result["qp_canonical_tables"]["enforced"])
        self.assertFalse(qp_result["qp_canonical_tables"]["passed"])
        self.assertTrue(diagnostic_result["passed"], diagnostic_result)
        self.assertEqual(
            diagnostic_result["qp_canonical_tables"][
                "diagnostic_dominant_ho_labels"
            ],
            "not_enforced",
        )
        self.assertFalse(physical_result["passed"])

    def test_run011_archive_gauge_policy_fails_closed(self) -> None:
        source = self.case("run_000011").reference_dir / "thoout.dat"
        self_result = oracle.compare_standard_channel(
            source,
            source,
            row_policy="none",
            case_name="run_000011",
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            changed_eqpmin = self.copied_with_numeric_delta(
                source,
                root / "eqpmin",
                rf"^\s*proton\s+eqpmin=\s*(?P<value>{oracle.FLOAT})",
                1.0e-4,
            )
            eqpmin_result = oracle.compare_standard_channel(
                source,
                changed_eqpmin,
                row_policy="none",
                case_name="run_000011",
            )
            (root / "pairing").mkdir()
            changed_pairing = self.copied_with_replacement(
                source,
                root / "pairing",
                "pairing energy ......     -58.593263      -0.000000     -58.593263",
                "pairing energy ......     -58.593263      -0.100000     -58.693263",
            )
            pairing_result = oracle.compare_standard_channel(
                source,
                changed_pairing,
                row_policy="none",
                case_name="run_000011",
            )
            (root / "ala-shift").mkdir()
            changed_ala = self.copied_with_replacement(
                source,
                root / "ala-shift",
                "lambda (ala) ........      -0.183580     -30.247915",
                "lambda (ala) ........      -0.183580     -30.246915",
            )
            ala_result = oracle.compare_standard_channel(
                source,
                changed_ala,
                row_policy="none",
                case_name="run_000011",
            )

        self.assertTrue(self_result["passed"], self_result)
        self.assertEqual(
            self_result["observables"]["archive_semantic_policy"]["id"],
            "run000011_collapsed_proton_gauge_v1",
        )
        self.assertTrue(
            self_result["observables"]["collapsed_proton_invariants"]["passed"]
        )
        self.assertFalse(eqpmin_result["passed"])
        self.assertFalse(pairing_result["passed"])
        self.assertFalse(ala_result["passed"])
        self.assertTrue(
            any(
                "ala cross-run shift" in mismatch
                for mismatch in ala_result["observables"][
                    "collapsed_proton_invariants"
                ]["mismatches"]
            ),
            ala_result,
        )

    def test_strict_standard_channel_enforces_full_qp_tables(self) -> None:
        for case_name, artifact in (
            ("run_000001", "thoout.dat"),
            ("run_000007", "thoout.dat"),
            ("run_000011", "thoout.dat"),
            ("run_000015", "thoout.dat"),
            ("run_000016", "thoout.dat"),
        ):
            with self.subTest(case=case_name), tempfile.TemporaryDirectory() as temporary:
                source = self.case(case_name).reference_dir / artifact
                changed = self.copied_with_first_qp_energy_delta(
                    source,
                    Path(temporary),
                    species="neutrons",
                    delta=0.01,
                )
                result = oracle.compare_standard_channel(
                    source,
                    changed,
                    row_policy="strict",
                    case_name=case_name,
                )
                self.assertFalse(result["passed"], result)
                self.assertTrue(result["qp_canonical_tables"]["enforced"])
                self.assertFalse(result["qp_canonical_tables"]["passed"])

    def test_run013_archive_fragment_profile_is_closed_and_relational(self) -> None:
        source = self.case("run_000013").reference_dir / "hfbtho.out"
        reference = oracle.parse_collective_fission(source)

        within = copy.deepcopy(reference)
        within["fragments"]["jx2_rho"][0] += 5.0e-5
        within["fragments"]["j2"][0] += 1.0e-4
        within_result = oracle.compare_run000013_archive_collective_fission_payload(
            reference,
            within,
            default_abs_tol=oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
        )

        outside = copy.deepcopy(reference)
        outside["fragments"]["jx2_rho"][0] += 7.1e-5
        outside["fragments"]["j2"][0] += 1.42e-4
        outside_result = oracle.compare_run000013_archive_collective_fission_payload(
            reference,
            outside,
            default_abs_tol=oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
        )

        broken_relation = copy.deepcopy(reference)
        broken_relation["fragments"]["j2"][0] += 1.0e-5
        relation_result = oracle.compare_run000013_archive_collective_fission_payload(
            reference,
            broken_relation,
            default_abs_tol=oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
        )

        non_angular = copy.deepcopy(reference)
        non_angular["fragments"]["q10"][0] += 6.0e-6
        non_angular_result = (
            oracle.compare_run000013_archive_collective_fission_payload(
                reference,
                non_angular,
                default_abs_tol=oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
            )
        )

        self.assertTrue(within_result["passed"], within_result)
        self.assertFalse(outside_result["passed"])
        self.assertFalse(relation_result["passed"])
        self.assertFalse(non_angular_result["passed"])
        self.assertFalse(
            oracle.compare_payload(
                reference,
                within,
                abs_tol=oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
            )["passed"]
        )

    def test_pairing_table_contract_rejects_each_species_rows_and_sums(self) -> None:
        source = self.case("run_000015").reference_dir / "thoout.dat"
        mutations = (
            (
                "neutron_qp_row",
                "   1    1     1.173154   -8.479282",
                "   1    1     1.273154   -8.479282",
            ),
            (
                "proton_qp_row",
                "   1    1     2.899422  -11.139747",
                "   1    1     2.999422  -11.139747",
            ),
            (
                "neutron_canonical_row",
                " 537    4.290034    4.216829",
                " 537    4.390034    4.216829",
            ),
            (
                "proton_canonical_row",
                "   1   -5.340903  -11.139747",
                "   1   -5.240903  -11.139747",
            ),
            (
                "neutron_canonical_sum",
                "-1670.6546785859803",
                "-1670.5546785859803",
            ),
            (
                "neutron_canonical_fermi",
                "fermi energy=  -8.0246674663108610",
                "fermi energy=  -8.1246674663108610",
            ),
            (
                "neutron_canonical_average_gap",
                "average cdelt=   1.2616834775105739",
                "average cdelt=   1.3616834775105739",
            ),
            (
                "proton_canonical_sum",
                "-1125.7900619968034",
                "-1125.6900619968034",
            ),
        )
        for label, old, new in mutations:
            with self.subTest(mutation=label), tempfile.TemporaryDirectory() as temporary:
                changed = self.copied_with_replacement(
                    source, Path(temporary), old, new
                )
                comparison = oracle.compare_artifact(
                    "pairing_regularization", source, changed, abs_tol=1.0e-6
                )
                self.assertFalse(comparison["passed"])
                self.assertTrue(comparison["final_block"]["passed"])
                self.assertFalse(comparison["qp_canonical_tables"]["passed"])

    def test_pairing_table_contract_exempts_only_paired_zero_v2_null_space(self) -> None:
        source = self.case("run_000015").reference_dir / "thoout.dat"
        allowed_mutations = (
            (
                "paired_zero_row_numeric",
                "   3   72.276566   72.276015",
                "   3   72.376566   72.276015",
            ),
            (
                "paired_zero_row_removed",
                "   3   72.276566   72.276015   0.00000000   0.00000000"
                "   0.2975   0.6793  1+[16,16, 0]",
                "",
            ),
            (
                "paired_occupied_tied_ho_label",
                " 537    4.290034    4.216829   0.00296101   0.05433451"
                "   1.3408   0.5739  5+[ 6, 2, 2]",
                " 537    4.290034    4.216829   0.00296101   0.05433451"
                "   1.3408   0.5739  5+[ 6, 4, 2]",
            ),
        )
        rejected_mutations = (
            (
                "paired_zero_row_becomes_occupied",
                "   3   72.276566   72.276015   0.00000000",
                "   3   72.276566   72.276015   0.00000001",
            ),
            (
                "paired_occupied_symmetry_label",
                " 537    4.290034    4.216829   0.00296101   0.05433451"
                "   1.3408   0.5739  5+[ 6, 2, 2]",
                " 537    4.290034    4.216829   0.00296101   0.05433451"
                "   1.3408   0.5739  7+[ 6, 2, 2]",
            ),
            (
                "unpaired_proton_zero_row_numeric",
                "  50   52.819860   52.819860   0.00000000",
                "  50   52.919860   52.819860   0.00000000",
            ),
        )
        for label, old, new in allowed_mutations:
            with self.subTest(mutation=label), tempfile.TemporaryDirectory() as temporary:
                changed = self.copied_with_replacement(
                    source, Path(temporary), old, new
                )
                comparison = oracle.compare_artifact(
                    "pairing_regularization", source, changed, abs_tol=1.0e-6
                )
                self.assertTrue(comparison["passed"], comparison)
                self.assertTrue(comparison["final_block"]["passed"])
                self.assertTrue(comparison["qp_canonical_tables"]["passed"])

        for label, old, new in rejected_mutations:
            with self.subTest(mutation=label), tempfile.TemporaryDirectory() as temporary:
                changed = self.copied_with_replacement(
                    source, Path(temporary), old, new
                )
                comparison = oracle.compare_artifact(
                    "pairing_regularization", source, changed, abs_tol=1.0e-6
                )
                self.assertFalse(comparison["passed"], comparison)
                self.assertTrue(comparison["final_block"]["passed"])
                self.assertFalse(comparison["qp_canonical_tables"]["passed"])

    def test_pairing_final_contract_rejects_all_printed_components(self) -> None:
        source = self.case("run_000015").reference_dir / "hfbtho.out"
        mutations = (
            (
                "coupling",
                "-370.200000    -370.200000       0.500000       0.500000",
                "-370.100000    -370.200000       0.500000       0.500000",
            ),
            (
                "ala",
                "lambda (ala) ........      -8.024667      -8.240325",
                "lambda (ala) ........      -8.124667      -8.240325",
            ),
            (
                "alast",
                "Lambda (alast) ......      -8.024667     -11.139747",
                "Lambda (alast) ......      -8.124667     -11.139747",
            ),
            (
                "delta",
                "delta(n,p), pwi .....       1.261683      -0.000000      80.000000",
                "delta(n,p), pwi .....       1.361683      -0.000000      80.000000",
            ),
            (
                "window",
                "delta(n,p), pwi .....       1.261683      -0.000000      80.000000",
                "delta(n,p), pwi .....       1.261683      -0.000000      79.000000",
            ),
            (
                "pairing",
                "pairing energy ......     -11.920339      -0.000000     -11.920339",
                "pairing energy ......     -11.820339      -0.000000     -11.920339",
            ),
        )
        for label, old, new in mutations:
            with self.subTest(mutation=label), tempfile.TemporaryDirectory() as temporary:
                changed = self.copied_with_replacement(
                    source, Path(temporary), old, new
                )
                comparison = oracle.compare_artifact(
                    "pairing_regularization", source, changed, abs_tol=1.0e-6
                )
                self.assertFalse(comparison["passed"])
                self.assertFalse(comparison["final_block"]["passed"])
                self.assertTrue(comparison["qp_canonical_tables"]["passed"])

    def test_qp_canonical_coarse_columns_use_printed_precision_tolerance(self) -> None:
        source = self.case("run_000015").reference_dir / "thoout.dat"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            within_root = root / "within"
            outside_root = root / "outside"
            within_root.mkdir()
            outside_root.mkdir()
            within = self.copied_with_replacement(
                source, within_root, "1.0815   0.4586", "1.0815   0.4587"
            )
            outside = self.copied_with_replacement(
                source, outside_root, "1.0815   0.4586", "1.0815   0.4588"
            )
            within_result = oracle.compare_artifact(
                "pairing_regularization", source, within
            )
            outside_result = oracle.compare_artifact(
                "pairing_regularization", source, outside
            )
        self.assertTrue(within_result["passed"], within_result)
        self.assertEqual(
            within_result["qp_canonical_coarse_numeric_tolerance"],
            oracle.DEFAULT_QP_CANONICAL_COARSE_TOL,
        )
        self.assertFalse(outside_result["passed"])
        self.assertFalse(outside_result["qp_canonical_tables"]["passed"])

    def test_lipkin_nogami_contract_includes_qp_canonical_tables(self) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        payload = oracle.parse_lipkin_nogami(source)
        self.assertTrue(payload["qp_canonical_tables"]["present"])
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source,
                Path(temporary),
                "-1102.2119920599998",
                "-1102.1119920599998",
            )
            comparison = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                changed,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
        self.assertFalse(comparison["passed"])
        self.assertTrue(comparison["final_block"]["passed"])
        self.assertTrue(comparison["iteration_feedback"]["passed"])
        self.assertFalse(comparison["qp_canonical_tables"]["passed"])
        self.assertTrue(comparison["semantic_contract"]["passed"])

    def test_lipkin_nogami_contract_exempts_paired_zero_v2_rows(self) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source,
                Path(temporary),
                "  54   57.802973   57.802906   0.00000000",
                "  54   57.902973   57.802906   0.00000000",
            )
            comparison = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                changed,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
        self.assertTrue(comparison["passed"], comparison)
        self.assertTrue(comparison["final_block"]["passed"])
        self.assertTrue(comparison["iteration_feedback"]["passed"])
        self.assertTrue(comparison["qp_canonical_tables"]["passed"])
        self.assertEqual(
            comparison["qp_canonical_tables"]["paired_canonical_species"],
            ["neutrons", "protons"],
        )
        self.assertTrue(comparison["semantic_contract"]["passed"])

    def test_lipkin_nogami_parser_and_comparator_cover_corrected_block(self) -> None:
        source = self.case("run_000016").reference_dir / "hfbtho.out"
        payload = oracle.parse_lipkin_nogami(source)
        self.assertTrue(payload["active"])
        self.assertEqual(payload["lambda2"], [0.614733, 0.701901])
        self.assertEqual(payload["qp_total_energy"], -1099.059986)
        self.assertEqual(payload["corrected_total_energy"], -1101.525812)
        self.assertEqual(len(payload["iteration_feedback"]), 84)
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source,
                Path(temporary),
                "tEnergy: ehfb(qp)+LN                                  -1101.525812",
                "tEnergy: ehfb(qp)+LN                                  -1101.425812",
            )
            comparison = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                changed,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
        self.assertFalse(comparison["passed"])
        self.assertGreater(comparison["max_abs_diff"], 0.09)

    def test_lipkin_nogami_feedback_is_ordered_and_bound_to_producer_rows(self) -> None:
        case = self.case("run_000016")
        expected_counts = {"hfbtho.out": 84, "thoout.dat": 104}
        for artifact, expected_count in expected_counts.items():
            with self.subTest(artifact=artifact):
                source = case.reference_dir / artifact
                feedback = oracle.parse_lipkin_nogami_feedback(source)
                semantics = oracle.validate_run000016_lipkin_nogami_semantics(source)
                self.assertEqual(len(feedback), expected_count)
                self.assertEqual(
                    (feedback[0]["phase"], feedback[0]["phase_row_index"]),
                    ("hfb_ln_kickoff", 0),
                )
                self.assertEqual(
                    feedback[0]["row_label"],
                    "0L" if artifact == "hfbtho.out" else "0N",
                )
                self.assertEqual(feedback[0]["role"], "iteration")
                self.assertEqual(feedback[-1]["phase"], "hfb_ln_regular")
                self.assertEqual(feedback[-1]["role"], "final_expect")
                self.assertEqual(
                    feedback[-1]["phase_row_index"],
                    73 if artifact == "hfbtho.out" else 93,
                )
                self.assertTrue(semantics["passed"], semantics)
                self.assertEqual(semantics["phase_constraint_modes"], [True, False])
                self.assertTrue(semantics["feedback_associations_match"])

    def test_lipkin_nogami_feedback_uses_explicit_printed_precision_tolerance(self) -> None:
        source = self.case("run_000016").reference_dir / "hfbtho.out"
        text = source.read_text(errors="replace")
        needle = "f: ala2(n,p)=   0.022"
        self.assertIn(needle, text)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            within = root / "within.out"
            outside = root / "outside.out"
            missing = root / "missing.out"
            reordered = root / "reordered.out"
            within.write_text(
                text.replace(needle, "f: ala2(n,p)=   0.0224", 1),
                encoding="utf-8",
            )
            outside.write_text(
                text.replace(needle, "f: ala2(n,p)=   0.0226", 1),
                encoding="utf-8",
            )
            lines = text.splitlines()
            feedback_indices = [
                index for index, line in enumerate(lines) if "f: ala2(n,p)=" in line
            ]
            missing_lines = list(lines)
            del missing_lines[feedback_indices[0]]
            missing.write_text("\n".join(missing_lines) + "\n", encoding="utf-8")
            reordered_lines = list(lines)
            first_feedback = reordered_lines.pop(feedback_indices[0])
            second_feedback_index = next(
                index
                for index, line in enumerate(reordered_lines)
                if "f: ala2(n,p)=" in line
            )
            reordered_lines.insert(second_feedback_index + 1, first_feedback)
            reordered.write_text(
                "\n".join(reordered_lines) + "\n", encoding="utf-8"
            )

            within_result = oracle.compare_artifact(
                "lipkin_nogami", source, within, case_name="run_000016"
            )
            outside_result = oracle.compare_artifact(
                "lipkin_nogami", source, outside, case_name="run_000016"
            )
            missing_result = oracle.compare_artifact(
                "lipkin_nogami", source, missing, case_name="run_000016"
            )
            reordered_result = oracle.compare_artifact(
                "lipkin_nogami", source, reordered, case_name="run_000016"
            )

        self.assertTrue(within_result["passed"], within_result)
        self.assertEqual(
            within_result["feedback_numeric_tolerance"],
            oracle.DEFAULT_LN_FEEDBACK_TOL,
        )
        self.assertFalse(outside_result["passed"])
        self.assertGreater(
            outside_result["iteration_feedback"]["max_abs_diff"],
            oracle.DEFAULT_LN_FEEDBACK_TOL,
        )
        self.assertFalse(missing_result["passed"])
        self.assertFalse(
            missing_result["semantic_contract"]["current"][
                "feedback_associations_match"
            ]
        )
        self.assertFalse(reordered_result["passed"])
        self.assertIn("duplicate LN feedback", reordered_result["reason"])

    def test_run016_semantics_are_enforced_when_archive_rows_are_not(self) -> None:
        source = self.case("run_000016").reference_dir / "hfbtho.out"
        text = source.read_text(errors="replace")
        mutations = {
            "constraint_header": (
                "Constraint calculation is ..:  OFF",
                "Constraint calculation is ..:   ON",
                "persistent_constraint_headers",
            ),
            "phase_sequence": (
                "### REGULAR STAGE (reflection symmetry imposed)",
                "### INITIAL STAGE (reflection symmetry imposed)",
                "phase_sequence",
            ),
            "kickoff_termination": (
                "iterations limit interrupt",
                "iteration converged",
                "kickoff_termination",
            ),
            "persistent_constraint_carry": (
                "### REGULAR STAGE (reflection symmetry imposed)",
                "### REGULAR STAGE (constrained calculations, reflection symmetry imposed)",
                "persistent_constraint_carried_into_regular_stage",
            ),
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            results: dict[str, tuple[dict[str, object], str]] = {}
            for name, (old, new, violation) in mutations.items():
                self.assertIn(old, text)
                changed = root / f"{name}.out"
                changed.write_text(text.replace(old, new, 1), encoding="utf-8")
                comparison = oracle.compare_standard_channel(
                    source,
                    changed,
                    row_policy="none",
                    case_name="run_000016",
                )
                results[name] = (comparison, violation)

        for name, (comparison, violation) in results.items():
            with self.subTest(mutation=name):
                self.assertEqual(comparison["rows_status"], "not_enforced")
                self.assertTrue(comparison["phase_trajectory"]["enforced"])
                self.assertFalse(comparison["passed"])
                current_violations = comparison["semantic_contract"]["current"][
                    "violations"
                ]
                self.assertTrue(
                    any(violation in item for item in current_violations),
                    current_violations,
                )

    def test_lipkin_nogami_feedback_is_ordered_and_phase_associated(self) -> None:
        case = self.case("run_000016")
        expected = {
            "hfbtho.out": (84, "0L", "81N", [0.022, 0.009]),
            "thoout.dat": (104, "0N", "101N", [3.013, 3.411]),
        }
        for artifact, (count, first_label, last_label, first_lambda2) in expected.items():
            with self.subTest(artifact=artifact):
                path = case.reference_dir / artifact
                feedback = oracle.parse_lipkin_nogami_feedback(path)
                semantics = oracle.validate_run000016_lipkin_nogami_semantics(path)
                self.assertEqual(len(feedback), count)
                self.assertEqual(
                    (feedback[0]["sequence"], feedback[0]["phase"]),
                    (0, "hfb_ln_kickoff"),
                )
                self.assertEqual(feedback[0]["row_label"], first_label)
                self.assertEqual(feedback[0]["role"], "iteration")
                self.assertEqual(feedback[0]["lambda2"], first_lambda2)
                self.assertEqual(feedback[-1]["phase"], "hfb_ln_regular")
                self.assertEqual(feedback[-1]["row_label"], last_label)
                self.assertEqual(feedback[-1]["role"], "final_expect")
                self.assertTrue(semantics["passed"], semantics)
                self.assertTrue(semantics["persistent_constraints_off"])
                self.assertTrue(semantics["no_carried_persistent_constraint"])
                self.assertTrue(semantics["feedback_associations_match"])

    def test_lipkin_nogami_feedback_uses_printed_precision_tolerance(self) -> None:
        source = self.case("run_000016").reference_dir / "hfbtho.out"
        prefix = "f: ala2(n,p)=   0.022   0.009"
        feedback_line = next(
            line for line in source.read_text(errors="replace").splitlines() if prefix in line
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for directory in (root / "within", root / "outside", root / "missing"):
                directory.mkdir()
            within = self.copied_with_replacement(
                source,
                root / "within",
                prefix,
                "f: ala2(n,p)=   0.0224  0.009",
            )
            outside = self.copied_with_replacement(
                source,
                root / "outside",
                prefix,
                "f: ala2(n,p)=   0.023   0.009",
            )
            missing = self.copied_with_replacement(
                source,
                root / "missing",
                feedback_line + "\n",
                "",
            )
            within_result = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                within,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
            outside_result = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                outside,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
            archive_relaxed_result = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                outside,
                abs_tol=1.0e-6,
                case_name="run_000016",
                enforce_trajectory=False,
            )
            missing_result = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                missing,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
        self.assertTrue(within_result["passed"], within_result)
        self.assertEqual(
            within_result["feedback_numeric_tolerance"],
            oracle.DEFAULT_LN_FEEDBACK_TOL,
        )
        self.assertTrue(within_result["final_block"]["passed"])
        self.assertFalse(outside_result["passed"])
        self.assertTrue(outside_result["final_block"]["passed"])
        self.assertFalse(outside_result["iteration_feedback"]["passed"])
        self.assertTrue(archive_relaxed_result["passed"], archive_relaxed_result)
        self.assertFalse(archive_relaxed_result["feedback_trajectory_enforced"])
        self.assertFalse(archive_relaxed_result["iteration_feedback"]["enforced"])
        self.assertFalse(missing_result["passed"])
        self.assertFalse(missing_result["iteration_feedback"]["passed"])
        self.assertFalse(missing_result["semantic_contract"]["current"]["passed"])

    def test_archive_ln_feedback_history_is_relaxed_but_fresh_cpu_gpu_is_strict(self) -> None:
        case = self.case("run_000016")
        prefix = "f: ala2(n,p)=   0.022   0.009"
        with tempfile.TemporaryDirectory() as temporary:
            current_root = self.copied_case_outputs_with_replacement(
                case,
                Path(temporary),
                "hfbtho.out",
                prefix,
                "f: ala2(n,p)=   0.023   0.009",
            )
            archive_result = oracle.compare_case_to_root(
                case,
                current_root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )
            fresh_result = oracle.compare_run_roots(
                case,
                case.reference_dir,
                current_root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )
        self.assertTrue(archive_result["passed"], archive_result)
        archive_hfb = next(
            contract
            for contract in archive_result["contracts"]
            if Path(contract["current_path"]).name == "hfbtho.out"
        )
        self.assertFalse(archive_hfb["feedback_trajectory_enforced"])
        self.assertFalse(fresh_result["passed"])
        fresh_hfb = next(
            contract
            for contract in fresh_result["contracts"]
            if Path(contract["current_path"]).name == "hfbtho.out"
        )
        self.assertTrue(fresh_hfb["feedback_trajectory_enforced"])
        self.assertFalse(fresh_hfb["iteration_feedback"]["passed"])

    def test_lipkin_nogami_final_block_keeps_tighter_tolerance(self) -> None:
        source = self.case("run_000016").reference_dir / "hfbtho.out"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source,
                Path(temporary),
                "tEnergy: ehfb(qp)+LN                                  -1101.525812",
                "tEnergy: ehfb(qp)+LN                                  -1101.525412",
            )
            comparison = oracle.compare_artifact(
                "lipkin_nogami",
                source,
                changed,
                abs_tol=1.0e-6,
                case_name="run_000016",
            )
        self.assertFalse(comparison["passed"])
        self.assertFalse(comparison["final_block"]["passed"])
        self.assertTrue(comparison["iteration_feedback"]["passed"])
        self.assertEqual(comparison["final_numeric_tolerance"], 1.0e-6)
        self.assertEqual(
            comparison["feedback_numeric_tolerance"],
            oracle.DEFAULT_LN_FEEDBACK_TOL,
        )

    def test_run16_semantics_are_enforced_when_archive_rows_are_not(self) -> None:
        case = self.case("run_000016")
        mutations = (
            (
                "persistent_header",
                "Constraint calculation is ..:  OFF",
                "Constraint calculation is ..:   ON",
                "persistent_constraint_headers=['ON']",
            ),
            (
                "missing_initial_stage",
                "### INITIAL STAGE",
                "### KICKOFF STAGE",
                "phase_sequence=",
            ),
            (
                "carried_kickoff_stage",
                "### REGULAR STAGE",
                "### INITIAL STAGE",
                "temporary_kickoff_constraint_not_cleared_before_regular",
            ),
            (
                "kickoff_converged",
                "iterations limit interrupt after  10 steps",
                "iteration converged   after  10 steps",
                "kickoff_termination=iteration_converged",
            ),
            (
                "regular_not_converged",
                "iteration converged   after  81 steps",
                "iterations limit interrupt after  81 steps",
                "regular_termination=iterations_limit_interrupt",
            ),
        )
        for label, old, new, expected_violation in mutations:
            with self.subTest(mutation=label), tempfile.TemporaryDirectory() as temporary:
                current_root = self.copied_case_outputs_with_replacement(
                    case,
                    Path(temporary),
                    "hfbtho.out",
                    old,
                    new,
                )
                comparison = oracle.compare_case_to_root(
                    case,
                    current_root,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    enforce_archive_rows=False,
                )
                hfb_contract = next(
                    contract
                    for contract in comparison["contracts"]
                    if contract["current_path"].endswith("hfbtho.out")
                )
                current_semantics = hfb_contract["semantic_contract"]["current"]
                self.assertFalse(comparison["channels"]["hfbtho.out"]["passed"])
                self.assertEqual(
                    comparison["channels"]["hfbtho.out"]["rows_status"],
                    "not_enforced",
                )
                self.assertFalse(
                    comparison["channels"]["hfbtho.out"]["semantic_contract"][
                        "passed"
                    ]
                )
                self.assertFalse(hfb_contract["passed"])
                self.assertFalse(current_semantics["passed"])
                self.assertTrue(
                    any(
                        expected_violation in violation
                        for violation in current_semantics["violations"]
                    ),
                    current_semantics,
                )
                self.assertFalse(comparison["passed"])

    def test_self_comparison_passes_all_standard_and_specialized_contracts(self) -> None:
        for case in self.manifest.cases:
            with self.subTest(case=case.name):
                comparison = oracle.compare_case_to_root(
                    case,
                    case.reference_dir,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    enforce_archive_rows=True,
                )
                self.assertTrue(comparison["passed"], comparison)
                self.assertEqual(set(comparison["channels"]), {"hfbtho.out", "thoout.dat"})

    def test_named_phase_parser_segments_tho_kickoff_and_blocking_stages(self) -> None:
        tho_phases = oracle.parse_named_phases(
            self.case("run_000011").reference_dir / "hfbtho.out"
        )
        self.assertEqual(
            [phase["phase"] for phase in tho_phases], ["preliminary_ho", "tho"]
        )
        self.assertEqual([phase["row_count"] for phase in tho_phases], [48, 55])

        ln_phases = oracle.parse_named_phases(
            self.case("run_000016").reference_dir / "hfbtho.out"
        )
        self.assertEqual(
            [phase["phase"] for phase in ln_phases],
            ["hfb_ln_kickoff", "hfb_ln_regular"],
        )
        self.assertEqual([phase["row_count"] for phase in ln_phases], [11, 74])

        blocking_phases = oracle.parse_named_phases(
            self.case("run_000001").reference_dir / "hfbtho.out"
        )
        self.assertEqual(blocking_phases[0]["phase"], "hfb_ho")
        self.assertEqual(
            [phase["phase"] for phase in blocking_phases[1:]],
            ["blocking_candidate"] * 5 + ["blocking_selected"],
        )
        self.assertEqual(
            [
                phase["blocking_candidates"][0]["candidate_index"]
                for phase in blocking_phases[1:]
            ],
            [1, 2, 3, 4, 5, 6],
        )

    def test_archive_rows_are_not_enforced_but_fresh_strict_rows_are(self) -> None:
        source = self.case("run_000005").reference_dir / "hfbtho.out"
        with tempfile.TemporaryDirectory() as temporary:
            target = Path(temporary) / "hfbtho.out"
            lines = source.read_text(errors="replace").splitlines()
            row_index = next(
                index
                for index, line in enumerate(lines)
                if re.match(r"^\s*\d+[A-Z]", line)
            )
            del lines[row_index]
            target.write_text("\n".join(lines) + "\n", encoding="utf-8")
            archive_comparison = oracle.compare_standard_channel(
                source, target, row_policy="none"
            )
            strict_comparison = oracle.compare_standard_channel(
                source, target, row_policy="strict"
            )
        self.assertTrue(archive_comparison["passed"], archive_comparison)
        self.assertEqual(archive_comparison["rows_status"], "not_enforced")
        self.assertFalse(strict_comparison["passed"])
        self.assertNotEqual(strict_comparison["rows_status"], "0")

    def test_strict_rows_use_numeric_tolerance_and_exact_iteration_mixing_labels(self) -> None:
        source = self.case("run_000005").reference_dir / "hfbtho.out"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            within = root / "within.out"
            outside = root / "outside.out"
            wrong_label = root / "wrong-label.out"
            text = source.read_text(errors="replace")
            within.write_text(
                text.replace("60.09601793", "60.09601833", 1), encoding="utf-8"
            )
            outside.write_text(
                text.replace("60.09601793", "60.09601853", 1), encoding="utf-8"
            )
            wrong_label.write_text(
                text.replace("   0L  60.09601793", "   0B  60.09601793", 1),
                encoding="utf-8",
            )
            within_result = oracle.compare_iteration_rows_numeric(source, within)
            outside_result = oracle.compare_iteration_rows_numeric(source, outside)
            label_result = oracle.compare_iteration_rows_numeric(source, wrong_label)
        self.assertTrue(within_result["passed"], within_result)
        self.assertAlmostEqual(within_result["max_abs_diff"], 4.0e-7, places=12)
        self.assertFalse(outside_result["passed"])
        self.assertGreater(
            outside_result["max_abs_diff"], oracle.DEFAULT_ROW_NUMERIC_TOL
        )
        self.assertFalse(label_result["passed"])
        self.assertIn("iteration/mixing label", label_result["reason"])

    def test_named_phase_history_uses_row_tolerance_but_keeps_candidate_identity(
        self,
    ) -> None:
        source = self.case("run_000001").reference_dir / "hfbtho.out"
        history_value = "Eqp=   2.19529550"
        candidate_identity = "1/  6  1-[ 3, 1, 0]"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for directory in (root / "within", root / "outside", root / "candidate"):
                directory.mkdir()
            within = self.copied_with_replacement(
                source,
                root / "within",
                history_value,
                "Eqp=   2.19529590",
            )
            outside = self.copied_with_replacement(
                source,
                root / "outside",
                history_value,
                "Eqp=   2.19529610",
            )
            changed_candidate = self.copied_with_replacement(
                source,
                root / "candidate",
                candidate_identity,
                "2/  6  1-[ 3, 1, 0]",
            )
            within_result = oracle.compare_standard_channel(
                source,
                within,
                row_policy="strict",
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )
            outside_result = oracle.compare_standard_channel(
                source,
                outside,
                row_policy="strict",
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )
            candidate_result = oracle.compare_standard_channel(
                source,
                changed_candidate,
                row_policy="strict",
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )

        self.assertTrue(within_result["passed"], within_result)
        self.assertEqual(within_result["rows_status"], "0")
        self.assertTrue(within_result["phase_trajectory"]["passed"])
        self.assertEqual(
            within_result["phase_trajectory"]["numeric_tolerance"],
            oracle.DEFAULT_ROW_NUMERIC_TOL,
        )
        self.assertAlmostEqual(
            within_result["phase_trajectory"]["max_abs_diff"], 4.0e-7, places=12
        )

        self.assertFalse(outside_result["passed"])
        self.assertEqual(outside_result["rows_status"], "0")
        self.assertFalse(outside_result["phase_trajectory"]["passed"])
        self.assertGreater(
            outside_result["phase_trajectory"]["max_abs_diff"],
            oracle.DEFAULT_ROW_NUMERIC_TOL,
        )

        self.assertFalse(candidate_result["passed"])
        self.assertEqual(candidate_result["rows_status"], "0")
        self.assertFalse(candidate_result["phase_trajectory"]["passed"])
        self.assertTrue(
            any(
                "candidate_index" in mismatch
                for mismatch in candidate_result["phase_trajectory"]["mismatches"]
            ),
            candidate_result,
        )

    def test_strict_rows_also_require_named_phase_identity(self) -> None:
        source = self.case("run_000011").reference_dir / "hfbtho.out"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_replacement(
                source,
                Path(temporary),
                "|HFB+THO> iterations",
                "|HFB+HO> iterations",
            )
            comparison = oracle.compare_standard_channel(
                source, changed, row_policy="strict"
            )
        self.assertEqual(comparison["rows_status"], "0")
        self.assertFalse(comparison["phase_trajectory"]["passed"])
        self.assertFalse(comparison["passed"])

    def test_runtime_policy_is_explicit_per_backend_and_gpu_case(self) -> None:
        with tempfile.TemporaryDirectory() as temporary, mock.patch.dict(
            os.environ,
            {
                "HFBTHO_UNTRUSTED_AMBIENT": "do-not-inherit",
                "OMP_NUM_THREADS": "3",
                "AWS_SECRET_ACCESS_KEY": "must-not-be-recorded",
            },
            clear=True,
        ):
            root = Path(temporary)
            cpu_env, cpu_delta, removed, cpu_audit = oracle._runtime_environment(
                self.case("run_000005"), "cpu", root / "cpu"
            )
            required_env, required_delta, _, required_audit = oracle._runtime_environment(
                self.case("run_000005"), "gpu", root / "required"
            )
            restart_env, restart_delta, _, restart_audit = oracle._runtime_environment(
                self.case("run_000005"), "gpu", root / "restart", "pass2"
            )
            auto_env, auto_delta, _, auto_audit = oracle._runtime_environment(
                self.case("run_000001"), "gpu", root / "auto"
            )

        self.assertEqual(cpu_delta["HFBTHO_GPU_MODE"], "off")
        self.assertIsNone(cpu_audit)
        self.assertIn("HFBTHO_UNTRUSTED_AMBIENT", removed)
        self.assertNotIn("HFBTHO_UNTRUSTED_AMBIENT", cpu_env)
        self.assertEqual(required_delta["HFBTHO_GPU_MODE"], "required")
        self.assertEqual(restart_delta["HFBTHO_GPU_MODE"], "required")
        self.assertEqual(auto_delta["HFBTHO_GPU_MODE"], "auto")
        self.assertEqual(
            required_delta["HFBTHO_GPU_AUDIT_FILE"], str(required_audit)
        )
        self.assertEqual(auto_delta["HFBTHO_GPU_AUDIT_FILE"], str(auto_audit))
        self.assertEqual(
            restart_delta["HFBTHO_GPU_AUDIT_FILE"], str(restart_audit)
        )
        relevant = oracle._relevant_runtime_environment(required_env, required_delta)
        self.assertEqual(relevant["OMP_NUM_THREADS"], "1")
        self.assertEqual(cpu_delta["OMP_NUM_THREADS"], "1")
        self.assertTrue(str(required_audit).endswith("gpu_runtime_audit.pass1.jsonl"))
        self.assertTrue(str(restart_audit).endswith("gpu_runtime_audit.pass2.jsonl"))
        self.assertTrue(str(auto_audit).endswith("gpu_runtime_audit.pass1.jsonl"))
        self.assertNotIn("AWS_SECRET_ACCESS_KEY", relevant)
        self.assertNotIn("HFBTHO_UNTRUSTED_AMBIENT", relevant)

    def test_gpu_env_cli_is_repeatable_and_registry_governed(self) -> None:
        first = "HFBTHO_HFB314_TIMING_PROFILE=1"
        second = "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU=0"
        args = oracle.build_parser().parse_args(
            ["run", "--gpu-env", first, "--gpu-env", second]
        )
        self.assertEqual(args.gpu_env, [first, second])
        self.assertEqual(
            oracle.parse_gpu_env_overrides(args.gpu_env),
            {
                "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU": "0",
                "HFBTHO_HFB314_TIMING_PROFILE": "1",
            },
        )
        self.assertIsNone(
            oracle.build_parser().parse_args(["run"]).gpu_env
        )

    def test_checkpoint_preservation_cli_is_explicitly_opt_in(self) -> None:
        parser = oracle.build_parser()
        self.assertFalse(parser.parse_args(["run"]).preserve_checkpoints)
        self.assertTrue(
            parser.parse_args(["run", "--preserve-checkpoints"]).preserve_checkpoints
        )

    def test_gpu_env_rejects_reserved_unknown_and_unsafe_keys(self) -> None:
        rejected = (
            ("HFBTHO_GPU_MODE=off", "reserved key"),
            ("HFBTHO_GPU_AUDIT_FILE=/tmp/spoof", "reserved key"),
            ("HFBTHO_GPU_AUDIT_JSONL=/tmp/spoof", "reserved key"),
            ("OMP_NUM_THREADS=8", "reserved key"),
            ("CUDA_VISIBLE_DEVICES=0", "not an HFBTHO solver switch"),
            (
                "HFBTHO_NOT_A_REGISTERED_SWITCH=1",
                "not in the environment switch registry",
            ),
            ("HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT=1", "forbidden"),
            ("HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR=1", "forbidden"),
            ("HFBTHO_HFB314_TIMING_PROFILE", "expected KEY=VALUE"),
        )
        for raw, reason in rejected:
            with self.subTest(raw=raw), self.assertRaisesRegex(
                oracle.OracleError, reason
            ):
                oracle.parse_gpu_env_overrides([raw])
        with self.assertRaisesRegex(oracle.OracleError, "duplicate --gpu-env"):
            oracle.parse_gpu_env_overrides(
                [
                    "HFBTHO_HFB314_TIMING_PROFILE=1",
                    "HFBTHO_HFB314_TIMING_PROFILE=0",
                ]
            )

    def test_gpu_env_requires_solver_policy_coverage(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            registry = root / "registry.json"
            policy = root / "policy.json"
            registry.write_text(
                json.dumps(
                    {
                        "switches": {
                            "HFBTHO_TEST_REGISTERED_ONLY": {
                                "status": "experimental-opt-in"
                            }
                        }
                    }
                ),
                encoding="utf-8",
            )
            policy.write_text(json.dumps({"patterns": []}), encoding="utf-8")
            with mock.patch.object(
                oracle, "GPU_ENV_SWITCH_REGISTRY", registry
            ), mock.patch.object(oracle, "GPU_ENV_SOLVER_POLICY", policy):
                with self.assertRaisesRegex(
                    oracle.OracleError, "not covered by the solver environment policy"
                ):
                    oracle.parse_gpu_env_overrides(
                        ["HFBTHO_TEST_REGISTERED_ONLY=1"]
                    )

    def test_gpu_env_applies_only_to_gpu_and_preserves_default_environment(
        self,
    ) -> None:
        key = "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU"
        overrides = oracle.parse_gpu_env_overrides([f"{key}=1"])
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            cpu_default = oracle._runtime_environment(
                self.case("run_000015"), "cpu", root / "cpu"
            )
            cpu_override = oracle._runtime_environment(
                self.case("run_000015"),
                "cpu",
                root / "cpu",
                gpu_env_overrides=overrides,
            )
            gpu_default = oracle._runtime_environment(
                self.case("run_000015"), "gpu", root / "gpu"
            )
            gpu_override = oracle._runtime_environment(
                self.case("run_000015"),
                "gpu",
                root / "gpu",
                gpu_env_overrides=overrides,
            )
            gpu_restart = oracle._runtime_environment(
                self.case("run_000015"),
                "gpu",
                root / "gpu",
                "pass2",
                gpu_env_overrides=overrides,
            )

        self.assertEqual(cpu_default, cpu_override)
        self.assertNotIn(key, cpu_override[0])
        self.assertNotIn(key, cpu_override[1])
        self.assertNotIn(key, gpu_default[0])
        self.assertNotIn(key, gpu_default[1])
        self.assertEqual(gpu_override[0][key], "1")
        self.assertEqual(gpu_override[1][key], "1")
        self.assertEqual(gpu_restart[0][key], "1")
        self.assertEqual(gpu_restart[1][key], "1")
        self.assertEqual(
            gpu_override[1]["HFBTHO_GPU_AUDIT_FILE"], str(gpu_override[3])
        )
        self.assertEqual(gpu_override[1]["OMP_NUM_THREADS"], "1")

    def test_gpu_env_is_recorded_in_gpu_provenance_only(self) -> None:
        key = "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU"
        overrides = oracle.parse_gpu_env_overrides([f"{key}=1"])
        case = self.case("run_000015")
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            executable = run_dir / "hfbtho_gpu"
            snapshot = run_dir / "hfbtho_executable.snapshot"
            executable.write_bytes(b"fake executable\n")
            snapshot.write_bytes(executable.read_bytes())
            shutil.copy2(case.namelist, run_dir / "hfbtho_NAMELIST.dat")
            environment, delta, removed, audit_path = oracle._runtime_environment(
                case,
                "gpu",
                run_dir,
                gpu_env_overrides=overrides,
            )
            with mock.patch.object(
                oracle, "_current_source_provenance", return_value={"test": True}
            ), mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                provenance = oracle._run_provenance(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    snapshot,
                    {"status": "test"},
                    environment,
                    delta,
                    removed,
                    audit_path,
                    "pass1",
                    "scratch",
                    gpu_env_overrides=overrides,
                )
                default_provenance = oracle._run_provenance(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    snapshot,
                    {"status": "test"},
                    environment,
                    delta,
                    removed,
                    audit_path,
                    "pass1",
                    "scratch",
                )

        self.assertEqual(provenance["runtime_env_delta"][key], "1")
        self.assertEqual(provenance["runtime_environment"][key], "1")
        self.assertEqual(provenance["gpu_env_overrides"], {key: "1"})
        self.assertEqual(
            provenance["gpu_env_overrides_digest"],
            oracle.hfbtho_build_manifest.canonical_digest({key: "1"}),
        )
        self.assertNotIn("gpu_env_overrides", default_provenance)
        self.assertNotIn("gpu_env_overrides_digest", default_provenance)

    def test_required_terminal_authority_rejects_spoofed_lanes_and_iterations(
        self,
    ) -> None:
        audit = {"trajectory_iterations": [1, 2, 3]}
        evidence = {
            "terminal_residency_iter": "3",
            "terminal_field_iter": "3",
            "terminal_brin_owner": "device",
            "terminal_rkak_owner": "device",
            "terminal_density_owner": "device",
            "terminal_fields_owner": "device",
            "terminal_broyden_owner": "gpu",
            "terminal_field_path_owner": "device",
        }
        accepted, reason = oracle._required_terminal_device_authority(
            audit, evidence
        )
        self.assertTrue(accepted, reason)

        host_density = dict(evidence, terminal_density_owner="host")
        accepted, reason = oracle._required_terminal_device_authority(
            audit, host_density
        )
        self.assertFalse(accepted)
        self.assertEqual(reason, "terminal_owner_mismatch:density=host")

        stale_field = dict(evidence, terminal_field_iter="2")
        accepted, reason = oracle._required_terminal_device_authority(
            audit, stale_field
        )
        self.assertFalse(accepted)
        self.assertEqual(
            reason,
            "terminal_iteration_mismatch:expected=3,residency=3,field=2",
        )

    def test_stage_required_uses_exact_contracts_without_terminal_markers(self) -> None:
        contract = oracle.GPUStageContract(
            event="density",
            stage="density",
            phase="pairing_regularization_density",
            species="both",
            owner="device",
            status="committed",
            generation="positive",
            coverage="trajectory",
        )
        records = [
            self.audit_record(1, "required"),
            self.audit_record(
                2,
                "required",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            ),
            *self.stage_contract_records("required", (contract,), (1, 2)),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            audit_path = root / "audit.jsonl"
            trajectory_path = root / "hfbtho.out"
            audit_path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            self.write_trajectory_artifact(trajectory_path, (1, 2))
            audit = oracle.validate_gpu_audit_jsonl(
                audit_path,
                "required",
                (contract,),
                trajectory_path,
                gpu_expectation="stage_required",
            )
            self.assertTrue(audit["passed"], audit)

            wrong_mode = oracle.validate_gpu_audit_jsonl(
                audit_path,
                "auto",
                (contract,),
                trajectory_path,
                gpu_expectation="stage_required",
            )
            self.assertEqual(
                wrong_mode["reason"],
                "audit_stage_required_requires_requested_mode_required",
            )
            missing_contract = oracle.validate_gpu_audit_jsonl(
                audit_path,
                "required",
                (),
                trajectory_path,
                gpu_expectation="stage_required",
            )
            self.assertEqual(
                missing_contract["reason"],
                "audit_stage_required_contracts_missing",
            )

        runtime_evidence = {
            "fallback_observed": "false",
            "structured_nonzero_pack_fallback_observed": "false",
        }
        pass_result = {
            "executed": True,
            "execution_passed": True,
            "gpu_audit": audit,
            "runtime_evidence": runtime_evidence,
        }
        passed, stage_ok, reason = oracle._stage_required_pass_ownership(
            pass_result
        )
        self.assertTrue(passed, reason)
        self.assertTrue(stage_ok, reason)
        self.assertEqual(reason, "declared_stage_contracts_satisfied=1")
        terminal_ok, _ = oracle._required_terminal_device_authority(
            audit, runtime_evidence
        )
        self.assertFalse(terminal_ok)

        fallback_audit = copy.deepcopy(audit)
        fallback_audit["fallback_observed"] = True
        rejected, reason = oracle._stage_required_device_authority(fallback_audit)
        self.assertFalse(rejected)
        self.assertEqual(reason, "stage_fallback_observed")

        incomplete = copy.deepcopy(audit)
        incomplete["stage_contract_results"][0][
            "covered_trajectory_iterations"
        ] = [1]
        rejected, reason = oracle._stage_required_device_authority(incomplete)
        self.assertFalse(rejected)
        self.assertEqual(reason, "stage_trajectory_coverage_invalid:0")

    def test_gpu_audit_validator_is_schema_strict_for_required_commit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            records = [
                self.audit_record(1, "required"),
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                ),
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="published",
                    owner="device",
                    generation=1,
                ),
            ]
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            result = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertTrue(result["passed"], result)
            self.assertTrue(result["backend_selected_observed"])
            self.assertTrue(result["heavy_commit_observed"])
            self.assertFalse(result["fallback_observed"])

            records[0]["schema"] = "wrong.schema"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            rejected = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(rejected["passed"])
            self.assertIn("audit_schema_mismatch", rejected["reason"])

    def test_gpu_audit_transfer_accepts_exact_species_and_generation_labels(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            transfer = self.audit_record(
                4,
                "required",
                event="transfer",
                status="complete",
                owner="host",
            )
            transfer.update(
                direction="D2H",
                species="neutron",
                generation=17,
                bytes=4096,
                transferred_bytes=4096,
            )
            records = [
                self.audit_record(1, "required"),
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                ),
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=1,
                ),
                transfer,
            ]
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            accepted = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertTrue(accepted["passed"], accepted)

            for species, generation in (
                ("neutron", -2),
                ("x" * (oracle.GPU_AUDIT_MAX_SPECIES_LENGTH + 1), 17),
                ("neutron\x00", 17),
            ):
                with self.subTest(species=species, generation=generation):
                    records[-1]["species"] = species
                    records[-1]["generation"] = generation
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    rejected = oracle.validate_gpu_audit_jsonl(path, "required")
                    self.assertFalse(rejected["passed"])
                    self.assertEqual(
                        rejected["reason"], "audit_transfer_metadata_invalid:4"
                    )

    def test_gpu_audit_validator_accepts_explicit_off_mode(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            record = self.audit_record(1, "off")
            record["effective_mode"] = "off"
            path.write_text(json.dumps(record) + "\n", encoding="utf-8")

            result = oracle.validate_gpu_audit_jsonl(path, "off")

            self.assertTrue(result["passed"], result)
            self.assertFalse(result["fallback_observed"])
            self.assertFalse(result["backend_selected_observed"])

    def test_planned_cpu_audit_accepts_fresh_context_and_rejects_reusable_backend(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            records = self.planned_cpu_audit_records((1, 2))
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            result = oracle.validate_gpu_audit_jsonl(
                path, "required", gpu_expectation="planned_cpu"
            )
            self.assertTrue(result["passed"], result)
            self.assertTrue(result["planned_cpu_selection_observed"])
            self.assertEqual(result["planned_cpu_generations"], [1, 2])
            self.assertFalse(result["reusable_backend_context_observed"])
            self.assertFalse(result["fallback_observed"])
            self.assertFalse(result["device_transfer_observed"])
            self.assertFalse(result["heavy_commit_observed"])

            reusable = self.planned_cpu_audit_records(reusable_context=True)
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in reusable),
                encoding="utf-8",
            )
            rejected = oracle.validate_gpu_audit_jsonl(
                path, "required", gpu_expectation="planned_cpu"
            )
            self.assertFalse(rejected["passed"])
            self.assertEqual(
                rejected["reason"],
                "audit_planned_cpu_reusable_context_forbidden:2",
            )

            fresh = self.planned_cpu_audit_records()
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in fresh),
                encoding="utf-8",
            )
            device_validator = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(device_validator["passed"])
            self.assertEqual(
                device_validator["reason"], "audit_effective_mode_mismatch:2"
            )

    def test_planned_cpu_audit_rejects_adversarial_owner_evidence(self) -> None:
        def appended_record(
            records: list[dict[str, object]],
            *,
            event: str,
            status: str,
            owner: str,
            fallback: bool = False,
        ) -> None:
            record = self.audit_record(
                len(records) + 1,
                "required",
                event=event,
                status=status,
                owner=owner,
                fallback=fallback,
                generation=3,
                effective_mode="off",
                backend_known=False,
                backend_available=False,
            )
            record["backend_selected"] = False
            records.append(record)

        scenarios: list[tuple[str, list[dict[str, object]], str]] = []

        missing_backend = self.planned_cpu_audit_records()
        missing_backend.pop(1)
        missing_backend[1]["sequence"] = 2
        scenarios.append(
            (
                "missing_backend",
                missing_backend,
                "audit_planned_cpu_selection_pair_inconsistent:",
            )
        )

        missing_owner = self.planned_cpu_audit_records()[:-1]
        scenarios.append(
            (
                "missing_owner",
                missing_owner,
                "audit_planned_cpu_owner_selection_missing",
            )
        )

        duplicate_backend = self.planned_cpu_audit_records()
        duplicate = dict(duplicate_backend[1])
        duplicate["sequence"] = 4
        duplicate_backend.append(duplicate)
        scenarios.append(
            (
                "duplicate_backend",
                duplicate_backend,
                "audit_planned_cpu_backend_selection_duplicate:",
            )
        )

        duplicate_owner = self.planned_cpu_audit_records()
        duplicate = dict(duplicate_owner[2])
        duplicate["sequence"] = 4
        duplicate_owner.append(duplicate)
        scenarios.append(
            (
                "duplicate_owner",
                duplicate_owner,
                "audit_planned_cpu_owner_selection_duplicate:",
            )
        )

        forged_backend_state = self.planned_cpu_audit_records()
        for record in forged_backend_state[1:]:
            record.update(backend_known=True, backend_available=True)
        scenarios.append(
            (
                "forged_backend_state",
                forged_backend_state,
                "audit_planned_cpu_backend_selection_invalid:",
            )
        )

        zero_generation = self.planned_cpu_audit_records()
        zero_generation[1]["generation"] = 0
        scenarios.append(
            (
                "zero_generation",
                zero_generation,
                "audit_planned_cpu_backend_selection_invalid:",
            )
        )

        nonempty_fallback_reason = self.planned_cpu_audit_records()
        nonempty_fallback_reason[2]["fallback_reason"] = "forged"
        scenarios.append(
            (
                "fallback_reason",
                nonempty_fallback_reason,
                "audit_unexpected_fallback_reason:",
            )
        )

        fallback = self.planned_cpu_audit_records()
        fallback[2].update(
            status="fallback",
            fallback=True,
            reason="forged_fallback",
            fallback_reason="forged_fallback",
        )
        scenarios.append(
            (
                "fallback",
                fallback,
                "audit_planned_cpu_fallback_observed:",
            )
        )

        error = self.planned_cpu_audit_records()
        error[2]["status"] = "error"
        scenarios.append(("error", error, "audit_error_observed:"))

        invalid_policy = self.planned_cpu_audit_records()
        invalid_policy[2]["policy_valid"] = False
        scenarios.append(
            ("invalid_policy", invalid_policy, "audit_policy_invalid_observed:")
        )

        transfer = self.planned_cpu_audit_records()
        appended_record(
            transfer, event="transfer", status="complete", owner="host"
        )
        scenarios.append(
            (
                "transfer",
                transfer,
                "audit_planned_cpu_device_transfer_observed:",
            )
        )

        device_commit = self.planned_cpu_audit_records()
        appended_record(
            device_commit, event="density", status="committed", owner="device"
        )
        scenarios.append(
            (
                "device_commit",
                device_commit,
                "audit_planned_cpu_heavy_device_commit_observed:",
            )
        )

        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for label, records, reason in scenarios:
                with self.subTest(label=label):
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(
                        path, "required", gpu_expectation="planned_cpu"
                    )
                    self.assertFalse(result["passed"], result)
                    self.assertTrue(result["reason"].startswith(reason), result)

    def test_planned_cpu_audit_enforces_exact_v2_workload_contract(self) -> None:
        old_v1_reason = (
            "model=basis_topology_cubic;model_version=1;generation=1;"
            "fingerprint=test;nbx=17;ntx=165;ndx=25;nqp=165;nuv=2501;"
            "block_cubic_work=362472;mesh_points=165;score=362637;"
            "crossover=1000000;selection_basis=model;force_override=none;"
            "backend_init_attempted=false"
        )
        reason_scenarios = (
            ("old_v1", old_v1_reason, "fields_invalid"),
            (
                "model",
                self.planned_cpu_reason(1, model="basis_topology_cubic"),
                "contract_invalid",
            ),
            (
                "model_version",
                self.planned_cpu_reason(1, model_version=1),
                "contract_invalid",
            ),
            (
                "ntx_frontier",
                self.planned_cpu_reason(1, ntx=257, nqp=257),
                "frontier_invalid",
            ),
            (
                "nuv_frontier",
                self.planned_cpu_reason(1, nuv=4097),
                "frontier_invalid",
            ),
            (
                "ndx_frontier",
                self.planned_cpu_reason(1, ndx=33),
                "frontier_invalid",
            ),
            (
                "frontier_constant",
                self.planned_cpu_reason(1, cpu_max_ntx=257),
                "frontier_invalid",
            ),
            (
                "telemetry",
                self.planned_cpu_reason(1, telemetry_score=385138),
                "telemetry_invalid",
            ),
            (
                "fingerprint",
                self.planned_cpu_reason(1, fingerprint="wp2:forged"),
                "fingerprint_invalid",
            ),
            (
                "selection_basis",
                self.planned_cpu_reason(1, selection_basis="validation_force_cpu"),
                "contract_invalid",
            ),
            (
                "force_override",
                self.planned_cpu_reason(1, force_override="cpu"),
                "contract_invalid",
            ),
            (
                "backend_init",
                self.planned_cpu_reason(1, backend_init_attempted="true"),
                "contract_invalid",
            ),
            (
                "zero_topology",
                self.planned_cpu_reason(1, nbx=0),
                "topology_invalid",
            ),
            (
                "extra_field",
                self.planned_cpu_reason(1) + ";legacy=accepted",
                "fields_invalid",
            ),
            (
                "noncanonical_numeric",
                self.planned_cpu_reason(1).replace("model_version=2", "model_version=+2"),
                "numeric_invalid",
            ),
            (
                "integer_overflow",
                self.planned_cpu_reason(1, mesh_points=1 << 63),
                "numeric_invalid",
            ),
        )
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for label, reason, expected_reason in reason_scenarios:
                with self.subTest(label=label):
                    records = self.planned_cpu_audit_records()
                    records[2]["reason"] = reason
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(
                        path, "required", gpu_expectation="planned_cpu"
                    )
                    self.assertFalse(result["passed"], result)
                    self.assertEqual(
                        result["reason"],
                        f"audit_planned_cpu_reason_{expected_reason}:3",
                    )

            wrong_backend_reason = self.planned_cpu_audit_records()
            wrong_backend_reason[1]["reason"] = "cpu_build_planned_frontier"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in wrong_backend_reason),
                encoding="utf-8",
            )
            backend_result = oracle.validate_gpu_audit_jsonl(
                path, "required", gpu_expectation="planned_cpu"
            )
            self.assertFalse(backend_result["passed"], backend_result)
            self.assertEqual(
                backend_result["reason"],
                "audit_planned_cpu_backend_selection_invalid:2",
            )

            generation_mismatch = self.planned_cpu_audit_records()
            generation_mismatch[2]["reason"] = self.planned_cpu_reason(2)
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in generation_mismatch),
                encoding="utf-8",
            )
            generation_result = oracle.validate_gpu_audit_jsonl(
                path, "required", gpu_expectation="planned_cpu"
            )
            self.assertFalse(generation_result["passed"], generation_result)
            self.assertEqual(
                generation_result["reason"],
                "audit_planned_cpu_reason_generation_mismatch:3",
            )

    def test_planned_cpu_audit_requires_contiguous_generations_from_one(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for generations, line_number in (((2,), 2), ((1, 3), 4)):
                with self.subTest(generations=generations):
                    records = self.planned_cpu_audit_records(generations)
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(
                        path, "required", gpu_expectation="planned_cpu"
                    )
                    self.assertFalse(result["passed"], result)
                    self.assertEqual(
                        result["reason"],
                        f"audit_planned_cpu_generation_not_contiguous:{line_number}",
                    )

    def test_gpu_audit_validator_requires_backend_selection_for_gpu_modes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                json.dumps(self.audit_record(1, "required")) + "\n",
                encoding="utf-8",
            )

            result = oracle.validate_gpu_audit_jsonl(path, "required")

            self.assertFalse(result["passed"])
            self.assertEqual(result["reason"], "audit_backend_selection_event_missing")

    def test_required_gpu_audit_requires_selected_backend_and_heavy_commit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            records = [
                self.audit_record(1, "required"),
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="disabled",
                ),
            ]
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            backend_missing = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(backend_missing["passed"])
            self.assertEqual(
                backend_missing["reason"], "audit_required_backend_not_selected"
            )

            records[1] = self.audit_record(
                2,
                "required",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            commit_missing = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(commit_missing["passed"])
            self.assertEqual(
                commit_missing["reason"], "audit_required_heavy_commit_missing"
            )

            records.append(
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=1,
                )
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            committed = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertTrue(committed["passed"], committed)

    def test_required_gpu_audit_rejects_heavy_fallback_and_error_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for status in ("fallback", "error"):
                with self.subTest(status=status):
                    records = [
                        self.audit_record(1, "required"),
                        self.audit_record(
                            2,
                            "required",
                            event="backend_selection",
                            status="selected",
                            backend_selected=True,
                        ),
                        self.audit_record(
                            3,
                            "required",
                            event="density",
                            status="committed",
                            owner="device",
                            generation=1,
                        ),
                        self.audit_record(
                            4,
                            "required",
                            event="finite_range_field",
                            status=status,
                            fallback=True,
                            owner="no_valid_owner",
                        ),
                    ]
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    rejected = oracle.validate_gpu_audit_jsonl(path, "required")
                    self.assertFalse(rejected["passed"])
                    self.assertEqual(
                        rejected["reason"],
                        (
                            "audit_error_observed"
                            if status == "error"
                            else "audit_required_heavy_fallback_observed"
                        ),
                    )
                    self.assertEqual(rejected["heavy_fallback_sequences"], [4])

    def test_auto_gpu_audit_requires_explicit_heavy_fallback_or_commit(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            records = [
                self.audit_record(1, "auto"),
                self.audit_record(
                    2,
                    "auto",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                ),
            ]
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            missing = oracle.validate_gpu_audit_jsonl(path, "auto")
            self.assertFalse(missing["passed"])
            self.assertEqual(missing["reason"], "audit_heavy_evidence_missing")

            records.append(
                self.audit_record(
                    3,
                    "auto",
                    event="density",
                    status="published",
                    owner="device",
                    generation=1,
                )
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            committed = oracle.validate_gpu_audit_jsonl(path, "auto")
            self.assertTrue(committed["passed"], committed)
            self.assertTrue(committed["heavy_commit_observed"])
            self.assertFalse(committed["heavy_fallback_observed"])

    def test_fallback_allowed_accepts_only_exact_declared_hfb1033_wel_noop(
        self,
    ) -> None:
        records = [
            self.audit_record(1, "auto"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            ),
            self.audit_record(
                3,
                "auto",
                event="finite_range_field",
                stage="finite_range_field",
                phase="producer_selection",
                species="both",
                status="unsupported",
                owner="host",
                generation=1,
                iteration=0,
                reason="hfb1033_wel_restart_declared_noop",
            ),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            accepted = oracle.validate_gpu_audit_jsonl(
                path,
                "auto",
                gpu_expectation="fallback_allowed",
            )
            self.assertTrue(accepted["passed"], accepted)
            self.assertTrue(accepted["declared_host_noop_observed"])
            self.assertEqual(accepted["declared_host_noop_sequences"], [3])
            self.assertEqual(
                accepted["declared_host_noop_stages"],
                ["finite_range_field"],
            )
            self.assertFalse(accepted["heavy_fallback_observed"])
            self.assertFalse(accepted["heavy_commit_observed"])

            generic = oracle.validate_gpu_audit_jsonl(path, "auto")
            self.assertFalse(generic["passed"], generic)
            self.assertEqual(generic["reason"], "audit_heavy_evidence_missing")

            records[-1]["reason"] = "generic_unsupported_host_path"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            rejected = oracle.validate_gpu_audit_jsonl(
                path,
                "auto",
                gpu_expectation="fallback_allowed",
            )
            self.assertFalse(rejected["passed"], rejected)
            self.assertEqual(rejected["reason"], "audit_heavy_evidence_missing")

    def test_fallback_allowed_accepts_exact_hfb1030_ln_default_off_noop(
        self,
    ) -> None:
        records = [
            self.audit_record(1, "auto"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            ),
            self.audit_record(
                3,
                "auto",
                event="field_pack",
                stage="field_pack",
                phase="skyrme_host_field_device_pack",
                species="both",
                status="unsupported",
                owner="host",
                generation=1,
                iteration=1,
                reason=(
                    "hfb1030_lipkin_nogami_companion_default_off_declared_noop"
                ),
            ),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            accepted = oracle.validate_gpu_audit_jsonl(
                path,
                "auto",
                gpu_expectation="fallback_allowed",
            )
        self.assertTrue(accepted["passed"], accepted)
        self.assertTrue(accepted["declared_host_noop_observed"])
        self.assertEqual(accepted["declared_host_noop_sequences"], [3])
        self.assertEqual(accepted["declared_host_noop_stages"], ["field_pack"])
        self.assertFalse(accepted["fallback_observed"])
        self.assertFalse(accepted["heavy_commit_observed"])

    def test_auto_gpu_audit_accepts_source_backend_failure_transition_to_off(self) -> None:
        records = [
            self.audit_record(1, "auto", owner="", reason="environment"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="fallback",
                fallback=True,
                effective_mode="off",
                reason="cuda_backend_initialization_failed",
            ),
            self.audit_record(
                3,
                "auto",
                event="workload_owner_selection",
                phase="basis_boundary",
                species="both",
                generation=1,
                status="fallback_cpu",
                fallback=True,
                owner="cpu_nonlinear_frontier",
                effective_mode="off",
                reason=self.planned_cpu_reason(
                    1,
                    nbx=25,
                    ntx=455,
                    ndx=49,
                    nqp=455,
                    nuv=13447,
                    block_cubic_work=3792568,
                    selection_basis="cuda_backend_auto_fallback",
                    backend_init_attempted="true",
                ),
            ),
        ]
        records[2].update(
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            result = oracle.validate_gpu_audit_jsonl(path, "auto")
        self.assertTrue(result["passed"], result)
        self.assertEqual(result["backend_selection_sequences"], [2])
        self.assertEqual(result["heavy_fallback_sequences"], [2, 3])
        self.assertFalse(result["backend_selected_observed"])

    def test_auto_gpu_audit_accepts_exact_runtime_cpu_frontier_transition(self) -> None:
        records = self.runtime_cpu_transition_records()
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            result = oracle.validate_gpu_audit_jsonl(path, "auto")

        self.assertTrue(result["passed"], result)
        self.assertEqual(result["fallback_sequences"], [4])
        self.assertEqual(result["heavy_fallback_sequences"], [4])
        self.assertTrue(result["runtime_cpu_transition_observed"])
        self.assertEqual(result["runtime_cpu_transition_trigger_sequence"], 4)
        self.assertEqual(result["runtime_cpu_backend_transition_sequence"], 5)
        self.assertEqual(result["runtime_cpu_workload_transition_sequence"], 6)
        self.assertEqual(result["runtime_cpu_transition_generation"], 2)

    def test_runtime_cpu_qp_root_requires_explicit_host_aggregate_owner(self) -> None:
        def root_record(
            sequence: int, status: str, owner: str
        ) -> dict[str, object]:
            record = self.audit_record(
                sequence,
                "auto",
                event="hfbdiag_qp_root",
                stage="hfbdiag_qp_root",
                phase="iteration_root",
                species="both",
                generation=3,
                iteration=1,
                status=status,
                owner=owner,
                effective_mode="off",
                backend_known=True,
                backend_available=False,
                reason=f"iteration_qp_root_{status}",
            )
            record["backend_selected"] = False
            return record

        host_records = self.runtime_cpu_transition_records() + [
            root_record(8, "selected", "host_aggregate_transaction"),
            root_record(9, "committed", "host_aggregate_transaction"),
        ]
        ambiguous_records = [dict(record) for record in host_records]
        ambiguous_records[7]["owner"] = "aggregate_transaction"
        ambiguous_records[8]["owner"] = "aggregate_transaction"

        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in host_records),
                encoding="utf-8",
            )
            host_result = oracle.validate_gpu_audit_jsonl(path, "auto")
            self.assertTrue(host_result["passed"], host_result)
            self.assertTrue(host_result["runtime_cpu_transition_observed"])
            self.assertFalse(host_result["heavy_commit_observed"])

            path.write_text(
                "".join(json.dumps(record) + "\n" for record in ambiguous_records),
                encoding="utf-8",
            )
            ambiguous_result = oracle.validate_gpu_audit_jsonl(path, "auto")
            self.assertFalse(ambiguous_result["passed"], ambiguous_result)
            self.assertEqual(
                ambiguous_result["reason"],
                "audit_runtime_cpu_device_activity_observed:8",
            )

    def test_auto_gpu_audit_rejects_incomplete_or_forged_runtime_cpu_transition(
        self,
    ) -> None:
        base = self.runtime_cpu_transition_records()

        missing_pair = [dict(record) for record in base[:5]]

        wrong_pair_generation = [dict(record) for record in base]
        wrong_pair_generation[5]["generation"] = 3

        missing_trigger = [dict(record) for record in base]
        del missing_trigger[3]

        generation_not_advanced = [dict(record) for record in base]
        generation_not_advanced[4]["generation"] = 1
        generation_not_advanced[5]["generation"] = 1

        post_transition_transfer = [dict(record) for record in base[:6]]
        transfer = self.audit_record(
            7,
            "auto",
            event="transfer",
            stage="transfer",
            phase="forged.post_transition",
            owner="device",
            effective_mode="off",
            backend_known=True,
            backend_available=False,
        )
        transfer.update(
            direction="H2D",
            bytes=8,
            transferred_bytes=8,
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        post_transition_transfer.append(transfer)

        post_transition_reenable = [dict(record) for record in base[:6]]
        post_transition_reenable.append(
            self.audit_record(
                7,
                "auto",
                event="backend_selection",
                status="selected",
                backend_selected=True,
                effective_mode="off",
                reason="forged_gpu_reenable",
            )
        )

        scenarios = (
            (
                "missing_pair",
                missing_pair,
                "audit_runtime_cpu_workload_transition_missing",
            ),
            (
                "wrong_pair_generation",
                wrong_pair_generation,
                "audit_runtime_cpu_workload_transition_invalid:6",
            ),
            (
                "missing_trigger",
                missing_trigger,
                "audit_runtime_cpu_trigger_invalid:4",
            ),
            (
                "generation_not_advanced",
                generation_not_advanced,
                "audit_runtime_cpu_generation_not_advanced:5",
            ),
            (
                "post_transition_transfer",
                post_transition_transfer,
                "audit_runtime_cpu_device_activity_observed:7",
            ),
            (
                "post_transition_reenable",
                post_transition_reenable,
                "audit_runtime_cpu_device_activity_observed:7",
            ),
        )
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for label, records, expected_reason in scenarios:
                with self.subTest(label=label):
                    for sequence, record in enumerate(records, start=1):
                        record["sequence"] = sequence
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(path, "auto")
                    self.assertFalse(result["passed"], result)
                    self.assertEqual(result["reason"], expected_reason)

    def test_auto_gpu_audit_rejects_no_probe_planned_cpu_and_invalid_transitions(self) -> None:
        no_probe = self.planned_cpu_audit_records()
        for record in no_probe:
            record["requested_mode"] = "auto"
        no_probe[0]["effective_mode"] = "auto"

        wrong_reason = [
            self.audit_record(1, "auto", owner="", reason="environment"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="fallback",
                fallback=True,
                effective_mode="off",
                reason="unrecognized_backend_failure",
            ),
        ]

        fallback_before_policy = [
            self.audit_record(
                1,
                "auto",
                event="backend_selection",
                status="fallback",
                fallback=True,
                effective_mode="off",
                reason="cuda_backend_initialization_failed",
            ),
            self.audit_record(2, "auto", owner="", reason="environment"),
        ]

        valid_then_reenabled = [
            self.audit_record(1, "auto", owner="", reason="environment"),
            self.audit_record(
                2,
                "auto",
                event="backend_selection",
                status="fallback",
                fallback=True,
                effective_mode="off",
                reason="cuda_backend_initialization_failed",
            ),
            self.audit_record(
                3,
                "auto",
                event="density",
                status="fallback",
                fallback=True,
                owner="cpu_density",
                effective_mode="auto",
                reason="forged_mode_reenable",
            ),
        ]
        valid_then_reenabled[2].update(
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )

        scenarios = (
            ("no_probe_planned_cpu", no_probe, "audit_effective_mode_mismatch:2"),
            ("wrong_backend_reason", wrong_reason, "audit_effective_mode_mismatch:2"),
            ("fallback_before_policy", fallback_before_policy, "audit_effective_mode_mismatch:1"),
            ("mode_reenabled", valid_then_reenabled, "audit_effective_mode_mismatch:3"),
        )
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for label, records, expected_reason in scenarios:
                with self.subTest(label=label):
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(path, "auto")
                    self.assertFalse(result["passed"], result)
                    self.assertEqual(result["reason"], expected_reason)

    def test_fallback_allowed_gpu_case_does_not_require_device_ownership(self) -> None:
        case = self.case("run_000001")
        audit_lines = [
            json.dumps(self.audit_record(1, "auto")),
            json.dumps(
                self.audit_record(
                    2,
                    "auto",
                    event="backend_selection",
                    status="fallback",
                    fallback=True,
                    effective_mode="off",
                    reason="cuda_backend_initialization_failed",
                )
            ),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "printf 'checkpoint\\n' > hfbtho_output.hel\n"
                f"printf '%s\\n' '{audit_lines[0]}' '{audit_lines[1]}' "
                '> "$HFBTHO_GPU_AUDIT_FILE"\n',
                encoding="utf-8",
            )
            executable.chmod(0o755)
            lock_context = mock.MagicMock()
            lock_context.__enter__.return_value = 3.25
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ), mock.patch.object(
                oracle.gogny_truth_set,
                "gpu_execution_lock",
                return_value=lock_context,
            ) as gpu_lock:
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    root / "isolated" / "gpu",
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
        self.assertTrue(result["passed"], result)
        self.assertEqual(gpu_lock.call_count, 2)
        self.assertEqual(
            [call.args for call in gpu_lock.call_args_list],
            [("gpu-default",), ("gpu-default",)],
        )
        self.assertEqual(result["gpu_lock_wait_sec"], 6.5)
        self.assertEqual(
            [result["passes"][name]["gpu_lock_wait_sec"] for name in ("pass1", "pass2")],
            [3.25, 3.25],
        )
        self.assertTrue(result["ownership_passed"])
        self.assertEqual(
            result["ownership_reason"],
            "fallback allowed for this unsupported/non-Gogny oracle family",
        )
        self.assertTrue(result["gpu_audit"]["passed"])
        self.assertEqual(set(result["gpu_audit"]["passes"]), {"pass1", "pass2"})
        self.assertEqual(
            [
                result["gpu_audit"]["passes"][name]["record_count"]
                for name in ("pass1", "pass2")
            ],
            [2, 2],
        )

    def test_planned_cpu_gpu_passes_remain_required_without_device_work(self) -> None:
        case = self.case("run_000005")
        audit_lines = [
            json.dumps(record) for record in self.planned_cpu_audit_records()
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "printf '%s\\n' \"$HFBTHO_GPU_MODE\" >> observed_modes.log\n"
                "if test -s hfbtho_output.hel; then\n"
                "  test \"$HFBTHO_GPU_MODE\" = required || exit 92\n"
                f"  cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "  printf 'checkpoint-pass2\\n' > hfbtho_output.hel\n"
                "else\n"
                "  test \"$HFBTHO_GPU_MODE\" = required || exit 91\n"
                f"  cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "  printf 'checkpoint-pass1\\n' > hfbtho_output.hel\n"
                "fi\n"
                "printf '%s\\n' "
                + " ".join(f"'{line}'" for line in audit_lines)
                + " > \"$HFBTHO_GPU_AUDIT_FILE\"\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "gpu"
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    run_dir,
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
            provenance = json.loads((run_dir / "provenance.json").read_text())
            pass1_provenance = json.loads(
                (run_dir / "passes" / "pass1" / "provenance.json").read_text()
            )
            pass2_provenance = json.loads(
                (run_dir / "passes" / "pass2" / "provenance.json").read_text()
            )
            observed_modes = (run_dir / "observed_modes.log").read_text().splitlines()

        expected = {
            "pass1": "planned_cpu",
            "pass2": "planned_cpu",
        }
        self.assertTrue(result["passed"], result)
        self.assertEqual(result["gpu_expectation"], "planned_cpu")
        self.assertEqual(result["gpu_pass_expectations"], expected)
        self.assertEqual(provenance["gpu_pass_expectations"], expected)
        self.assertEqual(
            [result["passes"][name]["gpu_expectation"] for name in ("pass1", "pass2")],
            ["planned_cpu", "planned_cpu"],
        )
        self.assertEqual(
            [
                result["passes"][name]["gpu_audit"]["expected_mode"]
                for name in ("pass1", "pass2")
            ],
            ["required", "required"],
        )
        self.assertTrue(result["gpu_pass_ownership"]["pass1"]["passed"])
        self.assertTrue(result["gpu_pass_ownership"]["pass2"]["passed"])
        self.assertFalse(result["gpu_audit"]["heavy_fallback_observed"])
        self.assertFalse(result["gpu_audit"]["heavy_commit_observed"])
        self.assertFalse(result["gpu_audit"]["fallback_observed"])
        self.assertEqual(
            pass1_provenance["gpu_pass_expectation"], "planned_cpu"
        )
        self.assertEqual(
            pass2_provenance["gpu_pass_expectation"], "planned_cpu"
        )
        self.assertEqual(observed_modes, ["required", "required"])

    def test_structured_audit_fallback_rejects_planned_cpu_case(self) -> None:
        case = self.case("run_000005")
        records = self.planned_cpu_audit_records()
        fallback = self.audit_record(
            len(records) + 1,
            "required",
            event="probe_stage",
            status="fallback",
            fallback=True,
            effective_mode="off",
            backend_known=False,
            backend_available=False,
        )
        fallback["backend_selected"] = False
        records.append(fallback)
        audit_lines = [json.dumps(record) for record in records]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "printf 'checkpoint\\n' > hfbtho_output.hel\n"
                "printf '%s\\n' "
                + " ".join(f"'{line}'" for line in audit_lines)
                + ' > "$HFBTHO_GPU_AUDIT_FILE"\n',
                encoding="utf-8",
            )
            executable.chmod(0o755)
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    root / "isolated" / "gpu",
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
        self.assertFalse(result["passed"])
        self.assertFalse(result["ownership_passed"])
        self.assertEqual(
            result["runtime_evidence"]["structured_audit_fallback_observed"],
            "true",
        )

    def test_isolated_runner_uses_archived_namelist_and_records_override_provenance(self) -> None:
        case = self.case("run_000004")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "test \"$OMP_NUM_THREADS\" = 1 || exit 91\n"
                "if test -s hfbtho_output.hel; then\n"
                "  printf 'pass2-hfb-must-not-be-canonical\\n' > hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                f"  cp '{case.reference_dir / 'projections.out'}' projections.out\n"
                "  printf 'checkpoint-pass2\\n' > hfbtho_output.hel\n"
                "  printf 'pass2\\n'\n"
                "else\n"
                f"  cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                "  printf 'pass1-tho-must-not-be-canonical\\n' > thoout.dat\n"
                f"  cp '{case.reference_dir / 'projections.out-bak'}' projections.out\n"
                "  printf 'checkpoint-pass1\\n' > hfbtho_output.hel\n"
                "  printf 'pass1\\n'\n"
                "fi\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "cpu"
            with mock.patch.dict(os.environ, {"HFBTHO_UNTRUSTED_AMBIENT": "1"}):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "cpu",
                    executable,
                    run_dir,
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
            provenance = json.loads((run_dir / "provenance.json").read_text())
            self.assertTrue(result["passed"], result)
            self.assertEqual(
                oracle.file_sha256(run_dir / "hfbtho_NAMELIST.dat"),
                case.hashes["hfbtho_NAMELIST.dat"],
            )
            self.assertEqual(
                oracle.file_sha256(run_dir / "hfbtho.out"),
                case.hashes["hfbtho.out"],
            )
            self.assertEqual(
                oracle.file_sha256(run_dir / "thoout.dat"),
                case.hashes["thoout.dat"],
            )
            self.assertEqual(
                oracle.file_sha256(run_dir / "projections.out"),
                case.hashes["projections.out"],
            )
            self.assertEqual(
                (run_dir / "passes" / "pass1" / "thoout.dat").read_text(),
                "pass1-tho-must-not-be-canonical\n",
            )
            self.assertEqual(
                (run_dir / "passes" / "pass2" / "hfbtho.out").read_text(),
                "pass2-hfb-must-not-be-canonical\n",
            )
            self.assertEqual(
                result["canonical_artifact_mapping"]["hfbtho.out"]["source_pass"],
                "pass1",
            )
            self.assertEqual(
                result["canonical_artifact_mapping"]["thoout.dat"]["source_pass"],
                "pass2",
            )
            self.assertEqual(
                result["canonical_artifact_mapping"]["projections.out"]["source_pass"],
                "pass2",
            )
            self.assertEqual(set(result["passes"]), {"pass1", "pass2"})
            self.assertTrue(result["passes"]["pass1"]["executed"])
            self.assertTrue(result["passes"]["pass2"]["executed"])
            self.assertFalse(result["preserve_checkpoints"])
            self.assertFalse(
                (run_dir / "passes" / "pass1" / oracle.CHECKPOINT_FILENAME).exists()
            )
            self.assertFalse(
                (run_dir / "passes" / "pass2" / oracle.CHECKPOINT_FILENAME).exists()
            )
            self.assertEqual(provenance["build"]["status"], "unverified_override")
            self.assertGreaterEqual(
                provenance["sanitized_ambient"]["hfbtho_key_count"], 1
            )
            self.assertNotIn(
                "HFBTHO_UNTRUSTED_AMBIENT",
                (run_dir / "provenance.json").read_text(encoding="utf-8"),
            )
            self.assertEqual(
                provenance["runtime_environment"]["HFBTHO_GPU_MODE"], "off"
            )
            self.assertEqual(provenance["runtime_environment"]["OMP_NUM_THREADS"], "1")
            self.assertEqual(
                provenance["workflow"],
                "reference16_two_pass_scratch_then_restart",
            )
            self.assertEqual(set(provenance["passes"]), {"pass1", "pass2"})
            self.assertTrue(
                (run_dir / "passes" / "pass1" / "provenance.json").is_file()
            )
            self.assertTrue(
                (run_dir / "passes" / "pass2" / "provenance.json").is_file()
            )
            self.assertEqual(
                provenance["runtime_environment_digest"],
                oracle.hfbtho_build_manifest.canonical_digest(
                    provenance["runtime_environment"]
                ),
            )
            self.assertEqual(
                provenance["input"]["archived_sha256"],
                provenance["input"]["executed_copy_sha256"],
            )
            self.assertEqual(
                provenance["binary"]["original_sha256"],
                provenance["binary"]["executed_snapshot_sha256"],
            )
            self.assertRegex(
                provenance["source"]["dirty_patch_fingerprint"], r"^[0-9a-f]{64}$"
            )
            self.assertEqual(
                set(result["archive_comparison"]["channels"]),
                {"hfbtho.out", "thoout.dat"},
            )

    def test_density_contract_is_snapshotted_and_materialized_from_pass2(self) -> None:
        case = self.case("run_000011")
        artifacts = oracle._case_output_artifacts(case)
        self.assertIn("density.dat", artifacts)
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            for pass_name in ("pass1", "pass2"):
                (run_dir / "passes" / pass_name).mkdir(parents=True)
            (run_dir / "passes" / "pass1" / "hfbtho.out").write_text(
                "pass1-hfb\n", encoding="utf-8"
            )
            (run_dir / "passes" / "pass1" / "density.dat").write_text(
                "pass1-density\n", encoding="utf-8"
            )
            (run_dir / "passes" / "pass2" / "thoout.dat").write_text(
                "pass2-tho\n", encoding="utf-8"
            )
            (run_dir / "passes" / "pass2" / "density.dat").write_text(
                "pass2-density\n", encoding="utf-8"
            )
            mapping = oracle._materialize_canonical_artifacts(run_dir, artifacts)
            self.assertEqual((run_dir / "hfbtho.out").read_text(), "pass1-hfb\n")
            self.assertEqual((run_dir / "thoout.dat").read_text(), "pass2-tho\n")
            self.assertEqual((run_dir / "density.dat").read_text(), "pass2-density\n")
            self.assertEqual(mapping["density.dat"]["source_pass"], "pass2")

    def test_two_pass_runner_stops_after_pass1_failure(self) -> None:
        case = self.case("run_000005")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "printf 'invoked\\n' >> invocations.log\n"
                "printf 'pass1 failed\\n'\n"
                "exit 7\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "cpu"
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "cpu",
                    executable,
                    run_dir,
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
            invocations = (run_dir / "invocations.log").read_text().splitlines()
        self.assertFalse(result["passed"])
        self.assertEqual(result["passes"]["pass1"]["return_code"], 7)
        self.assertFalse(result["passes"]["pass1"]["execution_passed"])
        self.assertFalse(result["passes"]["pass2"]["executed"])
        self.assertIn("pass1_execution_failed", result["passes"]["pass2"]["reason"])
        self.assertEqual(invocations, ["invoked"])

    def test_two_pass_runner_records_pass2_failure_without_losing_pass1_channel(self) -> None:
        case = self.case("run_000005")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "printf 'invoked\\n' >> invocations.log\n"
                "if test -s hfbtho_output.hel; then\n"
                "  printf 'failed-pass2-hfb\\n' > hfbtho.out\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "  exit 9\n"
                "fi\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                "printf 'pass1-only-tho\\n' > thoout.dat\n"
                "printf 'checkpoint-pass1\\n' > hfbtho_output.hel\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "cpu"
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "cpu",
                    executable,
                    run_dir,
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
            self.assertFalse(result["passed"])
            self.assertEqual(result["passes"]["pass2"]["return_code"], 9)
            self.assertEqual(
                (run_dir / "invocations.log").read_text().splitlines(),
                ["invoked", "invoked"],
            )
            self.assertEqual(
                oracle.file_sha256(run_dir / "hfbtho.out"),
                case.hashes["hfbtho.out"],
            )

    def test_two_pass_runner_requires_a_nonempty_pass1_checkpoint(self) -> None:
        case = self.case("run_000005")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                "printf 'invoked\\n' >> invocations.log\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            run_dir = root / "isolated" / "cpu"
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "cpu",
                    executable,
                    run_dir,
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
            self.assertTrue(result["passes"]["pass1"]["passed"])
            self.assertFalse(result["passes"]["pass2"]["executed"])
            self.assertIn(
                "pass1_checkpoint_missing_or_empty",
                result["passes"]["pass2"]["reason"],
            )
            self.assertEqual(
                (run_dir / "invocations.log").read_text().splitlines(), ["invoked"]
            )
            self.assertFalse(result["passed"])

    def test_manifest_pins_exact_archive_inventory_and_pass_stage_contracts(self) -> None:
        self.assertEqual(self.manifest.schema_version, 3)
        self.assertEqual(sum(len(case.hashes) for case in self.manifest.cases), 54)
        required_cases = {
            "run_000008",
            "run_000012",
            "run_000014",
            "run_000015",
        }
        for case in self.manifest.cases:
            physical = {
                path.name
                for path in case.reference_dir.iterdir()
                if path.is_file() and not path.is_symlink()
            }
            self.assertEqual(set(case.hashes), physical)
            contracts = case.gpu_stage_contracts["pass1"]
            expected_count = {
                "run_000008": 2,
                "run_000012": 7,
                "run_000014": 7,
                "run_000015": 3,
            }.get(case.name, 0)
            self.assertEqual(len(contracts), expected_count)
            if case.name in {"run_000012", "run_000014"}:
                self.assertEqual(
                    [(value.event, value.species, value.coverage) for value in contracts],
                    [
                        ("hfbdiag", "neutron", "trajectory"),
                        ("hfbdiag", "proton", "trajectory"),
                        ("density", "both", "trajectory"),
                        ("finite_range_field", "both", "trajectory"),
                        ("field_pack", "both", "trajectory"),
                        ("broyden", "both", "trajectory"),
                        ("broyden", "both", "once"),
                    ],
                )
                self.assertTrue(
                    all(value.generation == "positive" for value in contracts)
                )
                self.assertEqual(contracts[-1].iteration, 0)
            expected_pass2_count = 2 if case.name in {"run_000008", "run_000015"} else 0
            self.assertEqual(len(case.gpu_stage_contracts["pass2"]), expected_pass2_count)

        for case_name in ("run_000004", "run_000006"):
            case = self.case(case_name)
            self.assertIn("projections.out-bak", case.hashes)
            projection_contracts = {
                (contract.artifact, contract.current_artifact, contract.source_pass)
                for contract in case.contracts
                if contract.kind == "projection"
            }
            self.assertEqual(
                projection_contracts,
                {
                    ("projections.out-bak", "projections.out", "pass1"),
                    ("projections.out", "projections.out", "pass2"),
                },
            )

        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        raw["cases"][0]["hashes"]["undeclared-physical-file.out"] = "0" * 64
        with tempfile.TemporaryDirectory() as temporary:
            manifest_path = Path(temporary) / "extra-pin.json"
            manifest_path.write_text(json.dumps(raw), encoding="utf-8")
            with self.assertRaisesRegex(oracle.OracleError, "archive inventory"):
                oracle.load_manifest(manifest_path, verify_hashes=False)

    def test_projection_contracts_are_bound_to_their_producer_pass(self) -> None:
        case = self.case("run_000004")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for artifact in oracle.STANDARD_ARTIFACTS:
                (root / artifact).write_bytes(
                    (case.reference_dir / artifact).read_bytes()
                )
            for pass_name, archive_name in (
                ("pass1", "projections.out-bak"),
                ("pass2", "projections.out"),
            ):
                pass_dir = root / "passes" / pass_name
                pass_dir.mkdir(parents=True)
                (pass_dir / "projections.out").write_bytes(
                    (case.reference_dir / archive_name).read_bytes()
                )
            correct = oracle.compare_case_to_root(
                case,
                root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )
            pass1 = root / "passes" / "pass1" / "projections.out"
            pass2 = root / "passes" / "pass2" / "projections.out"
            pass1_bytes, pass2_bytes = pass1.read_bytes(), pass2.read_bytes()
            pass1.write_bytes(pass2_bytes)
            pass2.write_bytes(pass1_bytes)
            swapped = oracle.compare_case_to_root(
                case,
                root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )
        self.assertTrue(correct["passed"], correct)
        self.assertFalse(swapped["passed"])
        self.assertTrue(any(not item["passed"] for item in swapped["contracts"]))

    def test_standard_channel_rejects_nonfinal_and_special_scientific_drift(self) -> None:
        mutations = (
            (
                "run_000001",
                "hfbtho.out",
                "volume energy .......                                 -1405.188778",
                "volume energy .......                                 -1405.088778",
            ),
            (
                "run_000005",
                "hfbtho.out",
                "Extra E .............                                     0.000000",
                "Extra E .............                                     0.100000",
            ),
            (
                "run_000005",
                "hfbtho.out",
                "cmc-hfb .............       0.000000       0.000000       0.000000",
                "cmc-hfb .............       0.100000       0.000000       0.000000",
            ),
            (
                "run_000011",
                "thoout.dat",
                "hfb decay const. ass        0.597743       0.664114",
                "hfb decay const. ass        0.697743       0.664114",
            ),
            (
                "run_000013",
                "hfbtho.out",
                "q8 ..................     249.903374     144.406137     394.309511",
                "q8 ..................     249.803374     144.406137     394.309511",
            ),
            (
                "run_000006",
                "hfbtho.out",
                "volume energy .......                                 -1477.742303",
                "volume energy .......                                 -1477.642303",
            ),
            (
                "run_000005",
                "hfbtho.out",
                "pairing energy ......     -12.433015",
                "pairing energy ......     -12.433015       0.000000       0.000000",
            ),
        )
        for case_name, artifact, old, new in mutations:
            with self.subTest(case=case_name, artifact=artifact, old=old), tempfile.TemporaryDirectory() as temporary:
                source = self.case(case_name).reference_dir / artifact
                changed = self.copied_with_replacement(
                    source, Path(temporary), old, new
                )
                comparison = oracle.compare_standard_channel(
                    source, changed, row_policy="none", case_name=case_name
                )
                self.assertFalse(comparison["passed"], comparison)

    def test_qp_tables_preserve_all_ordered_generations(self) -> None:
        for case_name, artifact, expected_count in (
            ("run_000001", "thoout.dat", 6),
            ("run_000011", "thoout.dat", 2),
        ):
            with self.subTest(case=case_name):
                path = self.case(case_name).reference_dir / artifact
                payload = oracle.parse_qp_canonical_tables(path)
                self.assertEqual(payload["generation_count"], expected_count)
                self.assertEqual(len(payload["generations"]), expected_count)
                self.assertEqual(
                    [item["generation_index"] for item in payload["generations"]],
                    list(range(expected_count)),
                )
                self.assertEqual(
                    payload["species"], payload["generations"][-1]["species"]
                )
                scientific = oracle.parse_scientific_channel(path)
                self.assertEqual(
                    len(scientific["qp_generation_summaries"]), expected_count
                )

    def test_blocking_history_keeps_iteration_level_selection_details(self) -> None:
        phases = oracle.parse_named_phases(
            self.case("run_000001").reference_dir / "hfbtho.out"
        )
        candidate = phases[1]
        self.assertEqual(len(candidate["blocking_history"]), 19)
        self.assertEqual(
            candidate["blocking_history"][0],
            {
                "species": "neutron",
                "block": 2,
                "state": 2,
                "candidate_index": 1,
                "candidate_total": 6,
                "qp_energy": 2.1952955,
                "delta_qp_energy": -0.06808288,
                "overlap": 1.0,
                "two_omega": 1,
                "parity": "-",
                "nn": 3,
                "nz": 1,
                "nl": 0,
            },
        )
        self.assertEqual(candidate["selected_blocks"], [{"species": "neutron", "block": 2}])

    def test_gpu_audit_rejects_forged_modes_backend_state_and_error_status(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"

            effective = self.audit_record(1, "required")
            effective["effective_mode"] = "auto"
            path.write_text(json.dumps(effective) + "\n", encoding="utf-8")
            self.assertEqual(
                oracle.validate_gpu_audit_jsonl(path, "required")["reason"],
                "audit_effective_mode_mismatch:1",
            )

            records = [
                self.audit_record(1, "required"),
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                ),
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=1,
                ),
            ]
            records[-1].update(
                backend_known=False,
                backend_available=False,
                backend_selected=False,
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            self.assertEqual(
                oracle.validate_gpu_audit_jsonl(path, "required")["reason"],
                "audit_backend_state_inconsistent:3",
            )

            records[-1] = self.audit_record(
                3,
                "required",
                event="finite_range_field",
                status="error",
                fallback=False,
                owner="device",
            )
            records.append(
                self.audit_record(
                    4,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=2,
                )
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in records),
                encoding="utf-8",
            )
            error = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(error["passed"])
            self.assertEqual(error["reason"], "audit_error_observed")
            self.assertEqual(error["error_sequences"], [3])

            terminal_deselection = [
                self.audit_record(1, "required"),
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                ),
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=1,
                ),
                self.audit_record(
                    4,
                    "required",
                    event="backend_selection",
                    status="disabled",
                    backend_selected=False,
                ),
            ]
            terminal_deselection[-1].update(
                backend_known=True,
                backend_available=True,
                backend_selected=False,
            )
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in terminal_deselection),
                encoding="utf-8",
            )
            deselected = oracle.validate_gpu_audit_jsonl(path, "required")
            self.assertFalse(deselected["passed"])
            self.assertEqual(
                deselected["reason"], "audit_backend_selection_changed:4"
            )

    def test_gpu_audit_phase_scopes_ln_regular_trajectory_contract(self) -> None:
        contract = oracle.GPUStageContract(
            event="density",
            stage="density",
            phase="pairing_regularization_density",
            species="both",
            owner="device",
            status="committed",
            generation="positive",
            coverage="trajectory",
            trajectory_phase="hfb_ln_regular",
        )
        kickoff_iterations = tuple(range(1, 11))
        regular_iterations = (10, 11, 12)
        base = [
            self.audit_record(1, "required"),
            self.audit_record(
                2,
                "required",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            ),
        ]
        complete_records = base + self.stage_contract_records(
            "required", (contract,), regular_iterations
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            audit_path = root / "audit.jsonl"
            trajectory_path = root / "hfbtho.out"
            self.write_ln_trajectory_artifact(
                trajectory_path,
                kickoff_iterations,
                regular_iterations,
            )

            def validate(records: list[dict[str, object]]) -> dict[str, object]:
                for sequence, record in enumerate(records, start=1):
                    record["sequence"] = sequence
                audit_path.write_text(
                    "".join(json.dumps(record) + "\n" for record in records),
                    encoding="utf-8",
                )
                return oracle.validate_gpu_audit_jsonl(
                    audit_path,
                    "required",
                    (contract,),
                    trajectory_path,
                    gpu_expectation="stage_required",
                )

            complete = validate([dict(record) for record in complete_records])
            self.assertTrue(complete["passed"], complete)
            self.assertEqual(
                complete["trajectory_phase_names"],
                ["hfb_ln_kickoff", "hfb_ln_regular"],
            )
            self.assertEqual(
                complete["trajectory_phase_iterations"],
                {
                    "hfb_ln_kickoff": list(kickoff_iterations),
                    "hfb_ln_regular": list(regular_iterations),
                },
            )
            result = complete["stage_contract_results"][0]
            self.assertEqual(
                result["covered_trajectory_iterations"],
                list(regular_iterations),
            )
            self.assertEqual(
                result["matched_trajectory_phases"], ["hfb_ln_regular"]
            )

            # Numeric iteration 10 exists in both phases.  A kickoff-tagged
            # publication cannot satisfy the regular-stage iteration 10 slot.
            kickoff_collision = [dict(record) for record in complete_records]
            regular_ten = next(
                record
                for record in kickoff_collision
                if record.get("event") == "density"
                and record.get("iteration") == 10
            )
            regular_ten["trajectory_phase"] = "hfb_ln_kickoff"
            collision = validate(kickoff_collision)
            self.assertFalse(collision["passed"])
            collision_result = collision["stage_contract_results"][0]
            self.assertEqual(
                collision_result["missing_trajectory_iterations"], [10]
            )
            self.assertEqual(
                collision_result["unexpected_trajectory_phases"],
                ["hfb_ln_kickoff"],
            )

            missing_regular = [
                dict(record)
                for record in complete_records
                if not (
                    record.get("event") == "density"
                    and record.get("iteration") == 11
                )
            ]
            missing = validate(missing_regular)
            self.assertFalse(missing["passed"])
            self.assertEqual(
                missing["stage_contract_results"][0][
                    "missing_trajectory_iterations"
                ],
                [11],
            )

            unexpected_kickoff = dict(
                next(
                    record
                    for record in complete_records
                    if record.get("event") == "density"
                    and record.get("iteration") == 10
                )
            )
            unexpected_kickoff["trajectory_phase"] = "hfb_ln_kickoff"
            unexpected_kickoff["generation"] = 100
            unexpected = validate(
                [dict(record) for record in complete_records]
                + [unexpected_kickoff]
            )
            self.assertFalse(unexpected["passed"])
            self.assertEqual(
                unexpected["stage_contract_results"][0][
                    "unexpected_trajectory_phases"
                ],
                ["hfb_ln_kickoff"],
            )

            missing_discriminator = [dict(record) for record in complete_records]
            missing_discriminator[-1].pop("trajectory_phase")
            missing_phase = validate(missing_discriminator)
            self.assertFalse(missing_phase["passed"])
            self.assertEqual(
                missing_phase["stage_contract_results"][0][
                    "missing_trajectory_phase_sequences"
                ],
                [len(missing_discriminator)],
            )

            duplicate_generation = [dict(record) for record in complete_records]
            density_records = [
                record
                for record in duplicate_generation
                if record.get("event") == "density"
            ]
            density_records[-1]["generation"] = density_records[-2]["generation"]
            duplicate = validate(duplicate_generation)
            self.assertFalse(duplicate["passed"])
            self.assertFalse(
                duplicate["stage_contract_results"][0][
                    "generation_strictly_increasing"
                ]
            )

    def test_gpu_audit_enforces_exact_per_trajectory_stage_contracts(self) -> None:
        contracts = self.case("run_000012").gpu_stage_contracts["pass1"]
        iterations = tuple(range(1, 51))
        base = [
            self.audit_record(1, "required"),
            self.audit_record(
                2,
                "required",
                event="backend_selection",
                status="selected",
                backend_selected=True,
            ),
        ]
        complete_records = base + self.stage_contract_records(
            "required", contracts, iterations
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            path = root / "audit.jsonl"
            trajectory = root / "hfbtho.out"
            self.write_trajectory_artifact(
                trajectory, iterations, duplicate_terminal=True
            )

            def validate(records: list[dict[str, object]]) -> dict[str, object]:
                for sequence, record in enumerate(records, start=1):
                    record["sequence"] = sequence
                path.write_text(
                    "".join(json.dumps(record) + "\n" for record in records),
                    encoding="utf-8",
                )
                return oracle.validate_gpu_audit_jsonl(
                    path, "required", contracts, trajectory
                )

            complete = validate([dict(record) for record in complete_records])
            self.assertTrue(complete["passed"], complete)
            self.assertEqual(complete["trajectory_iterations"], list(iterations))
            self.assertEqual(len(complete["stage_contract_results"]), 7)
            self.assertTrue(all(item["passed"] for item in complete["stage_contract_results"]))

            duplicate_density_record = next(
                dict(record)
                for record in complete_records
                if record["event"] == "density" and record["iteration"] == 23
            )
            duplicate_density = validate(
                [dict(record) for record in complete_records]
                + [duplicate_density_record]
            )
            self.assertFalse(duplicate_density["passed"])
            self.assertEqual(
                duplicate_density["stage_contract_results"][2][
                    "duplicate_commit_keys"
                ],
                [
                    {
                        "iteration": 23,
                        "generation": duplicate_density_record["generation"],
                    }
                ],
            )

            constant_generations = [dict(record) for record in complete_records]
            for record in constant_generations:
                if record["event"] not in {"runtime_policy", "backend_selection"}:
                    record["generation"] = 1
            constant_result = validate(constant_generations)
            self.assertFalse(constant_result["passed"])
            self.assertFalse(
                constant_result["stage_contract_results"][0][
                    "generation_strictly_increasing"
                ]
            )

            unexpected_iteration_record = dict(duplicate_density_record)
            unexpected_iteration_record["iteration"] = 999
            unexpected_iteration_record["generation"] = 10000
            unexpected_iteration = validate(
                [dict(record) for record in complete_records]
                + [unexpected_iteration_record]
            )
            self.assertFalse(unexpected_iteration["passed"])
            self.assertEqual(
                unexpected_iteration["stage_contract_results"][2][
                    "unexpected_trajectory_iterations"
                ],
                [999],
            )

            for invalid_generation in (0, -1):
                with self.subTest(invalid_generation=invalid_generation):
                    invalid_generation_record = dict(duplicate_density_record)
                    invalid_generation_record["generation"] = invalid_generation
                    invalid_generation_result = validate(
                        [dict(record) for record in complete_records]
                        + [invalid_generation_record]
                    )
                    self.assertFalse(invalid_generation_result["passed"])
                    self.assertTrue(
                        invalid_generation_result["reason"].startswith(
                            "audit_promoted_stage_generation_invalid:"
                        ),
                        invalid_generation_result,
                    )

            repeated_terminal = dict(
                next(
                    record
                    for record in complete_records
                    if record["event"] == "hfbdiag"
                    and record["species"] == "neutron"
                    and record["iteration"] == iterations[-1]
                )
            )
            repeated_terminal["generation"] = 10000
            terminal_result = validate(
                [dict(record) for record in complete_records] + [repeated_terminal]
            )
            self.assertTrue(terminal_result["passed"], terminal_result)

            dangling_publication = self.audit_record(
                999,
                "required",
                event="density",
                stage="density",
                phase="density",
                species="both",
                owner="device_candidate",
                status="selected",
                generation=10001,
                iteration=iterations[-1],
            )
            dangling_result = validate(
                [dict(record) for record in complete_records]
                + [dangling_publication]
            )
            self.assertFalse(dangling_result["passed"])
            self.assertTrue(
                dangling_result["reason"].startswith(
                    "audit_publication_transaction_unclosed:"
                ),
                dangling_result,
            )

            root_begin = self.audit_record(
                999,
                "required",
                event="hfbdiag_qp_root",
                stage="hfbdiag_qp_root",
                phase="iteration_root",
                species="both",
                owner="aggregate_transaction",
                status="selected",
                generation=1,
                iteration=1,
            )
            root_commit = dict(root_begin)
            root_commit.update(status="committed", reason="root_committed")
            reused_root_begin = dict(root_begin)
            reused_root_begin["iteration"] = 2
            root_generation_result = validate(
                [dict(record) for record in complete_records]
                + [root_begin, root_commit, reused_root_begin]
            )
            self.assertFalse(root_generation_result["passed"])
            self.assertTrue(
                root_generation_result["reason"].startswith(
                    "audit_publication_begin_generation_not_increasing:"
                ),
                root_generation_result,
            )

            # A legacy five-name presence inventory is not trajectory evidence.
            five_dummy = base + [
                dict(record)
                for record in self.stage_contract_records(
                    "required", contracts[:5], (1,)
                )
            ]
            self.assertFalse(validate(five_dummy)["passed"])

            missing_proton = [
                dict(record)
                for record in complete_records
                if not (
                    record["event"] == "hfbdiag"
                    and record["species"] == "proton"
                    and record["iteration"] == 23
                )
            ]
            proton_result = validate(missing_proton)
            self.assertFalse(proton_result["passed"])
            self.assertEqual(
                proton_result["stage_contract_results"][1][
                    "missing_trajectory_iterations"
                ],
                [23],
            )

            missing_density = [
                dict(record)
                for record in complete_records
                if not (
                    record["event"] == "density" and record["iteration"] == 31
                )
            ]
            density_result = validate(missing_density)
            self.assertFalse(density_result["passed"])
            self.assertEqual(
                density_result["stage_contract_results"][2][
                    "missing_trajectory_iterations"
                ],
                [31],
            )

            validation_owner = [dict(record) for record in complete_records]
            for record in validation_owner:
                if record["event"] == "density" and record["iteration"] == 17:
                    record["owner"] = "device_validation"
            owner_result = validate(validation_owner)
            self.assertFalse(owner_result["passed"])
            self.assertEqual(
                owner_result["reason"],
                "audit_unmatched_promoted_stage_commit:119",
            )

            validation_phase = [dict(record) for record in complete_records]
            for record in validation_phase:
                if record["event"] == "field_pack" and record["iteration"] == 19:
                    record["phase"] = "validation_commit"
            phase_result = validate(validation_phase)
            self.assertFalse(phase_result["passed"])
            self.assertEqual(
                phase_result["reason"],
                "audit_unmatched_promoted_stage_commit:221",
            )

            zero_generation = [dict(record) for record in complete_records]
            for record in zero_generation:
                if record["event"] == "broyden" and record["iteration"] == 29:
                    record["generation"] = 0
            generation_result = validate(zero_generation)
            self.assertFalse(generation_result["passed"])
            self.assertEqual(
                generation_result["reason"],
                "audit_promoted_stage_generation_invalid:281",
            )

            # The iteration-0 bootstrap has coverage=once and is independently
            # required even though it is outside the positive trajectory set.
            without_bootstrap = [
                dict(record)
                for record in complete_records
                if record["phase"] != "bootstrap"
            ]
            bootstrap_result = validate(without_bootstrap)
            self.assertFalse(bootstrap_result["passed"])
            self.assertEqual(
                bootstrap_result["missing_required_stage_contracts"], [6]
            )

            duplicate_bootstrap_record = next(
                dict(record)
                for record in complete_records
                if record["phase"] == "bootstrap"
            )
            duplicate_bootstrap_record["generation"] += 1
            duplicate_bootstrap = validate(
                [dict(record) for record in complete_records]
                + [duplicate_bootstrap_record]
            )
            self.assertFalse(duplicate_bootstrap["passed"])
            self.assertEqual(
                duplicate_bootstrap["stage_contract_results"][6]["match_count"], 2
            )

            wrong_iteration_bootstrap = dict(duplicate_bootstrap_record)
            wrong_iteration_bootstrap["iteration"] = 999
            wrong_iteration_bootstrap["generation"] += 1
            wrong_bootstrap_result = validate(
                [dict(record) for record in complete_records]
                + [wrong_iteration_bootstrap]
            )
            self.assertFalse(wrong_bootstrap_result["passed"])
            self.assertEqual(
                wrong_bootstrap_result["stage_contract_results"][6][
                    "unexpected_trajectory_iterations"
                ],
                [999],
            )

            self.write_trajectory_artifact(
                trajectory, iterations, second_phase=True
            )
            multi_phase = validate([dict(record) for record in complete_records])
            self.assertFalse(multi_phase["passed"])
            self.assertEqual(
                multi_phase["reason"], "audit_trajectory_multi_phase_unsupported:2"
            )

            once_records = base + self.stage_contract_records(
                "required", (contracts[-1],), iterations
            )
            # A once-only setup/projection contract needs no trajectory artifact.
            path.write_text(
                "".join(json.dumps(record) + "\n" for record in once_records),
                encoding="utf-8",
            )
            once_result = oracle.validate_gpu_audit_jsonl(
                path, "required", (contracts[-1],)
            )
            self.assertTrue(once_result["passed"], once_result)

    def test_off_gpu_audit_forbids_backend_device_commit_and_transfer(self) -> None:
        scenarios = []
        scenarios.append(
            (
                "selected",
                [
                    self.audit_record(1, "off"),
                    self.audit_record(
                        2,
                        "off",
                        event="backend_selection",
                        status="selected",
                        backend_selected=True,
                    ),
                ],
                "audit_off_backend_selected",
            )
        )
        disabled = self.audit_record(
            2, "off", event="backend_selection", status="disabled"
        )
        transfer = self.audit_record(
            3, "off", event="transfer", status="complete", owner="host"
        )
        transfer.update(
            direction="D2H",
            species="neutron",
            generation=1,
            bytes=8,
            transferred_bytes=8,
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        scenarios.append(
            (
                "transfer",
                [self.audit_record(1, "off"), disabled, transfer],
                "audit_off_device_transfer_observed",
            )
        )
        commit = self.audit_record(
            3,
            "off",
            event="density",
            status="committed",
            owner="device",
            generation=1,
        )
        commit.update(
            backend_known=True,
            backend_available=False,
            backend_selected=False,
        )
        scenarios.append(
            (
                "commit",
                [self.audit_record(1, "off"), disabled, commit],
                "audit_off_heavy_device_commit_observed",
            )
        )
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "audit.jsonl"
            for label, records, reason in scenarios:
                with self.subTest(label=label):
                    path.write_text(
                        "".join(json.dumps(record) + "\n" for record in records),
                        encoding="utf-8",
                    )
                    result = oracle.validate_gpu_audit_jsonl(path, "off")
                    self.assertFalse(result["passed"])
                    self.assertEqual(result["reason"], reason)

    def test_required_stage_contracts_are_enforced_by_execute_case(self) -> None:
        case = self.case("run_000012")
        audit_lines = [
            json.dumps(self.audit_record(1, "required")),
            json.dumps(
                self.audit_record(
                    2,
                    "required",
                    event="backend_selection",
                    status="selected",
                    backend_selected=True,
                )
            ),
            json.dumps(
                self.audit_record(
                    3,
                    "required",
                    event="density",
                    status="committed",
                    owner="device",
                    generation=1,
                )
            ),
        ]
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "printf 'checkpoint\\n' > hfbtho_output.hel\n"
                "printf '%s\\n' '[GOGNY_RESIDENCY] iter=1 brin=device rkak=device "
                "density=device fields=device broyden=device'\n"
                "printf '%s\\n' '[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=device_field_kernel pack_fallback=no broyden=gpu'\n"
                f"printf '%s\\n' '{audit_lines[0]}' '{audit_lines[1]}' "
                f"'{audit_lines[2]}' > \"$HFBTHO_GPU_AUDIT_FILE\"\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            with mock.patch.object(
                oracle,
                "_runtime_accelerator_provenance",
                return_value={"status": "unavailable", "reason": "test"},
            ):
                result = oracle.execute_case(
                    self.manifest,
                    case,
                    "gpu",
                    executable,
                    root / "isolated" / "gpu",
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )
        pass1 = result["passes"]["pass1"]
        self.assertFalse(pass1["passed"])
        self.assertTrue(pass1["execution_passed"])
        self.assertEqual(
            pass1["gpu_audit"]["reason"],
            "audit_unmatched_promoted_stage_commit:3",
        )
        # Ownership/audit failure must not suppress the independent restart
        # phase when the solver and checkpoint transaction succeeded.
        self.assertTrue(result["passes"]["pass2"]["executed"])
        self.assertTrue(result["passes"]["pass2"]["execution_passed"])
        self.assertFalse(result["passes"]["pass2"]["passed"])

    def test_restart_pass_fails_when_checkpoint_read_marker_is_missing(self) -> None:
        case = self.case("run_000005")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                "if test -s hfbtho_output.hel; then\n"
                f"  sed '/Reading from wel_file: hfbtho_output.hel/d' "
                f"'{case.reference_dir / 'thoout.dat'}' > thoout.dat\n"
                "else\n"
                f"  cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "fi\n"
                "printf 'checkpoint\\n' > hfbtho_output.hel\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            result = oracle.execute_case(
                self.manifest,
                case,
                "cpu",
                executable,
                root / "isolated" / "cpu",
                timeout_override=10,
                allow_unverified_build_provenance=True,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                contract_tolerances=None,
                enforce_archive_rows=False,
            )
        pass2 = result["passes"]["pass2"]
        self.assertTrue(pass2["executed"])
        self.assertFalse(pass2["passed"])
        self.assertEqual(pass2["reason"], "restart_read_marker_missing")
        self.assertFalse(pass2["restart_consumption"]["consumed"])
        self.assertFalse(result["passed"])

    def test_run016_archive_pass2_profile_is_exactly_pinned_in_manifest(self) -> None:
        case = self.case("run_000016")
        profiles = [
            contract
            for contract in case.contracts
            if contract.archive_comparison_profile is not None
        ]
        self.assertEqual(len(profiles), 1)
        self.assertEqual(profiles[0].artifact, "thoout.dat")
        self.assertEqual(profiles[0].source_pass, "pass2")
        self.assertEqual(
            profiles[0].archive_comparison_profile,
            oracle.RUN000016_ARCHIVE_PASS2_PROFILE_ID,
        )
        raw = json.loads(oracle.DEFAULT_MANIFEST.read_text(encoding="utf-8"))
        run16 = next(item for item in raw["cases"] if item["name"] == "run_000016")
        pass2 = next(
            item for item in run16["contracts"] if item["source_pass"] == "pass2"
        )
        self.assertEqual(
            pass2["archive_comparison_profile"],
            oracle.RUN000016_ARCHIVE_PASS2_PROFILE_SPEC,
        )
        self.assertIn(
            "restart checkpoint is absent",
            pass2["archive_comparison_profile"]["reason"],
        )
        self.assertIn(
            "same-commit tracked pass-2 output already exceeds 5e-6",
            pass2["archive_comparison_profile"]["reason"],
        )

        raw["reference_base"] = str(
            ROOT / "data" / "outputs" / "reference_extracted"
        )
        pass2["archive_comparison_profile"]["field_numeric_tolerances"][
            "rho_tau"
        ] = 5.1e-5
        with tempfile.TemporaryDirectory() as temporary:
            manifest_path = Path(temporary) / "tampered-profile.json"
            manifest_path.write_text(json.dumps(raw), encoding="utf-8")
            with self.assertRaisesRegex(oracle.OracleError, "not the pinned"):
                oracle.load_manifest(manifest_path, verify_hashes=False)

    def test_run016_archive_pass2_scientific_exempt_fields_have_closed_bounds(
        self,
    ) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        field_patterns = {
            "jx2_rho": rf"^\s*<Jx\^2> from rho\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
            "jx2_kappa": rf"^\s*<Jx\^2> from kappa\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
            "kinetic_energy": rf"^\s*kinetic energy\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
            "rho_tau": rf"^\s*rho_tau\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
            "volume_energy": rf"^\s*volume energy\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
        }
        pairing_pattern = (
            rf"^\s*pairing energy\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})"
        )
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for field, pattern in field_patterns.items():
                with self.subTest(field=field, boundary="inside"):
                    inside = self.copied_with_numeric_delta(
                        source, root / field / "inside", pattern, 4.9e-5
                    )
                    result = oracle.compare_run000016_archive_pass2_standard_channel(
                        source, inside
                    )
                    self.assertTrue(result["passed"], result)
                with self.subTest(field=field, boundary="outside"):
                    outside = self.copied_with_numeric_delta(
                        source, root / field / "outside", pattern, 5.1e-5
                    )
                    result = oracle.compare_run000016_archive_pass2_standard_channel(
                        source, outside
                    )
                    self.assertFalse(result["passed"])
                    self.assertTrue(
                        any(field in value for value in result["observables"]["mismatches"]),
                        result,
                    )

            pairing_inside = self.copied_with_numeric_delta(
                source, root / "pairing" / "inside", pairing_pattern, 9.0e-6
            )
            pairing_outside = self.copied_with_numeric_delta(
                source, root / "pairing" / "outside", pairing_pattern, 1.1e-5
            )
            self.assertTrue(
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, pairing_inside
                )["passed"]
            )
            pairing_result = oracle.compare_run000016_archive_pass2_standard_channel(
                source, pairing_outside
            )
            self.assertFalse(pairing_result["passed"])
            self.assertTrue(
                any(
                    "pairing_energy" in value
                    for value in pairing_result["observables"]["mismatches"]
                ),
                pairing_result,
            )

            non_exempt = self.copied_with_numeric_delta(
                source,
                root / "rho_rho" / "outside",
                rf"^\s*rho_rho\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
                6.0e-6,
            )
            non_exempt_result = (
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, non_exempt
                )
            )
            self.assertFalse(non_exempt_result["passed"])
            self.assertTrue(
                any(
                    "rho_rho" in value
                    for value in non_exempt_result["observables"]["mismatches"]
                ),
                non_exempt_result,
            )

    def test_run016_archive_pass2_candidates_are_physical_sets_not_ranks(self) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        tables = oracle.parse_scientific_channel(source)["results"][0][
            "blocking_candidate_tables"
        ]
        reordered = copy.deepcopy(tables)
        for table in reordered:
            table["rows"].reverse()
            for rank, row in enumerate(table["rows"], start=101):
                row["candidate_index"] = rank
        reordered_result = oracle.compare_run000016_archive_pass2_candidate_tables(
            tables, reordered
        )
        self.assertTrue(reordered_result["passed"], reordered_result)

        inside = copy.deepcopy(tables)
        inside[0]["rows"][0]["qp_energy"] += 4.9e-6
        outside = copy.deepcopy(tables)
        outside[0]["rows"][0]["qp_energy"] += 5.1e-6
        self.assertTrue(
            oracle.compare_run000016_archive_pass2_candidate_tables(
                tables, inside
            )["passed"]
        )
        self.assertFalse(
            oracle.compare_run000016_archive_pass2_candidate_tables(
                tables, outside
            )["passed"]
        )

        omitted = copy.deepcopy(tables)
        omitted[0]["rows"].pop()
        omitted_result = oracle.compare_run000016_archive_pass2_candidate_tables(
            tables, omitted
        )
        self.assertFalse(omitted_result["passed"])
        self.assertTrue(
            any("keys missing" in value for value in omitted_result["mismatches"]),
            omitted_result,
        )

    def test_run016_archive_pass1_candidate_rank_is_diagnostic_only(self) -> None:
        case = self.case("run_000016")
        source = case.reference_dir / "hfbtho.out"
        source_lines = source.read_text(errors="replace").splitlines()
        first_index = next(
            index
            for index, line in enumerate(source_lines)
            if "num=   1 block=   6 state=   1   293" in line
        )
        second_index = first_index + 1
        self.assertIn(
            "num=   2 block=   4 state=   1   187",
            source_lines[second_index],
        )

        def with_rank(line: str, rank: int) -> str:
            return re.sub(r"num=\s+\d+", f"num={rank:4d}", line, count=1)

        reordered_lines = list(source_lines)
        reordered_lines[first_index] = with_rank(source_lines[second_index], 1)
        reordered_lines[second_index] = with_rank(source_lines[first_index], 2)
        reordered_text = "\n".join(reordered_lines) + "\n"

        with tempfile.TemporaryDirectory() as temporary:
            temporary_root = Path(temporary)
            current = temporary_root / "current"
            current.mkdir()
            (current / "hfbtho.out").write_text(
                reordered_text, encoding="utf-8"
            )
            (current / "thoout.dat").write_bytes(
                (case.reference_dir / "thoout.dat").read_bytes()
            )
            for contract in case.contracts:
                pass_dir = current / "passes" / contract.source_pass
                pass_dir.mkdir(parents=True, exist_ok=True)
                (pass_dir / contract.current_artifact).write_bytes(
                    (current / contract.artifact).read_bytes()
                )

            archive_result = oracle.compare_standard_channel(
                source,
                current / "hfbtho.out",
                row_policy="none",
                case_name=case.name,
            )
            strict_result = oracle.compare_standard_channel(
                source,
                current / "hfbtho.out",
                row_policy="strict",
                case_name=case.name,
            )
            complete = oracle.compare_case_to_root(
                case,
                current,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
            )

            omitted = temporary_root / "omitted.out"
            omitted_lines = list(reordered_lines)
            del omitted_lines[first_index]
            omitted.write_text("\n".join(omitted_lines) + "\n", encoding="utf-8")

            changed_identity = temporary_root / "identity.out"
            identity_lines = list(reordered_lines)
            identity_lines[first_index] = identity_lines[first_index].replace(
                "   187 Eqp=", "   999 Eqp=", 1
            )
            changed_identity.write_text(
                "\n".join(identity_lines) + "\n", encoding="utf-8"
            )

            changed_value = temporary_root / "value.out"
            value_lines = list(reordered_lines)
            value_lines[first_index] = value_lines[first_index].replace(
                "Eqp=   0.81576727", "Eqp=   0.81577727", 1
            )
            changed_value.write_text(
                "\n".join(value_lines) + "\n", encoding="utf-8"
            )

            invalid_results = [
                oracle.compare_standard_channel(
                    source,
                    path,
                    row_policy="none",
                    case_name=case.name,
                )
                for path in (omitted, changed_identity, changed_value)
            ]

            blocking_source = (
                self.case("run_000001").reference_dir / "hfbtho.out"
            )
            blocking_text = blocking_source.read_text(errors="replace")
            blocking_changed = temporary_root / "blocking.out"
            blocking_changed.write_text(
                blocking_text.replace(
                    "num=   1 block=   2 state=   2    27",
                    "num=   1 block=  99 state=   2    27",
                    1,
                ),
                encoding="utf-8",
            )
            blocking_result = oracle.compare_standard_channel(
                blocking_source,
                blocking_changed,
                row_policy="none",
                case_name="run_000001",
            )

        self.assertTrue(archive_result["passed"], archive_result)
        self.assertEqual(
            archive_result["observables"]["archive_semantic_policy"]["id"],
            "run000016_even_even_candidate_identity_v1",
        )
        self.assertFalse(strict_result["passed"])
        self.assertTrue(complete["passed"], complete)
        self.assertTrue(all(not value["passed"] for value in invalid_results))
        self.assertFalse(blocking_result["passed"])

    def test_run016_archive_pass2_qp_profile_has_only_pinned_drift(self) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        tables = oracle.parse_qp_canonical_tables(source)

        def comparison(mutator: object) -> dict[str, object]:
            current = copy.deepcopy(tables)
            assert callable(mutator)
            mutator(current)
            return oracle.compare_run000016_archive_pass2_qp_tables(tables, current)

        def first_nonzero(payload: dict[str, object]) -> dict[str, object]:
            species = payload["generations"][0]["species"]["neutrons"]
            return next(
                row
                for row in species["canonical"]["rows"]
                if row["values"]["v2"] != 0.0
            )

        inside_energy = comparison(
            lambda payload: first_nonzero(payload)["values"].__setitem__(
                "canonical_qp_energy",
                first_nonzero(payload)["values"]["canonical_qp_energy"] + 4.9e-5,
            )
        )
        outside_energy = comparison(
            lambda payload: first_nonzero(payload)["values"].__setitem__(
                "canonical_qp_energy",
                first_nonzero(payload)["values"]["canonical_qp_energy"] + 5.1e-5,
            )
        )
        self.assertTrue(inside_energy["passed"], inside_energy)
        self.assertFalse(outside_energy["passed"])

        inside_sum = comparison(
            lambda payload: payload["generations"][0]["species"]["neutrons"][
                "canonical"
            ].__setitem__(
                "sum_energy_v2",
                payload["generations"][0]["species"]["neutrons"]["canonical"][
                    "sum_energy_v2"
                ]
                + 9.9e-5,
            )
        )
        outside_sum = comparison(
            lambda payload: payload["generations"][0]["species"]["neutrons"][
                "canonical"
            ].__setitem__(
                "sum_energy_v2",
                payload["generations"][0]["species"]["neutrons"]["canonical"][
                    "sum_energy_v2"
                ]
                + 1.01e-4,
            )
        )
        self.assertTrue(inside_sum["passed"], inside_sum)
        self.assertFalse(outside_sum["passed"])

        coarse_tol = oracle.RUN000016_ARCHIVE_PASS2_PROFILE_SPEC[
            "field_numeric_tolerances"
        ]["printed_4dp_gap_overlap"]
        inside_gap = comparison(
            lambda payload: payload["generations"][0]["species"]["protons"][
                "quasiparticle"
            ]["rows"][0]["values"].__setitem__(
                "gap",
                payload["generations"][0]["species"]["protons"][
                    "quasiparticle"
                ]["rows"][0]["values"]["gap"]
                + coarse_tol * 0.999999,
            )
        )
        outside_gap = comparison(
            lambda payload: payload["generations"][0]["species"]["protons"][
                "quasiparticle"
            ]["rows"][0]["values"].__setitem__(
                "gap",
                payload["generations"][0]["species"]["protons"][
                    "quasiparticle"
                ]["rows"][0]["values"]["gap"]
                + coarse_tol * 1.000001,
            )
        )
        self.assertTrue(inside_gap["passed"], inside_gap)
        self.assertFalse(outside_gap["passed"])

        count_changed = comparison(
            lambda payload: payload["generations"][0]["species"]["neutrons"][
                "quasiparticle"
            ].__setitem__(
                "total_count",
                payload["generations"][0]["species"]["neutrons"][
                    "quasiparticle"
                ]["total_count"]
                + 1,
            )
        )
        self.assertFalse(count_changed["passed"])

        nonzero_removed = comparison(
            lambda payload: first_nonzero(payload)["values"].__setitem__("v2", 0.0)
        )
        self.assertFalse(nonzero_removed["passed"])

        def add_zero_null_row(payload: dict[str, object]) -> None:
            canonical = payload["generations"][0]["species"]["neutrons"][
                "canonical"
            ]
            zero_row = copy.deepcopy(
                next(row for row in canonical["rows"] if row["values"]["v2"] == 0.0)
            )
            zero_row["labels"]["index"] = max(
                row["labels"]["index"] for row in canonical["rows"]
            ) + 1
            canonical["rows"].append(zero_row)

        zero_row_result = comparison(add_zero_null_row)
        self.assertTrue(zero_row_result["passed"], zero_row_result)

        dominant_label = comparison(
            lambda payload: first_nonzero(payload)["labels"].__setitem__(
                "nz", first_nonzero(payload)["labels"]["nz"] + 1
            )
        )
        physical_label = comparison(
            lambda payload: first_nonzero(payload)["labels"].__setitem__(
                "two_omega", first_nonzero(payload)["labels"]["two_omega"] + 2
            )
        )
        self.assertTrue(dominant_label["passed"], dominant_label)
        self.assertFalse(physical_label["passed"])

    def test_run016_archive_profile_does_not_relax_pass1_or_fresh_comparison(
        self,
    ) -> None:
        case = self.case("run_000016")
        pass1 = case.reference_dir / "hfbtho.out"
        scoped = oracle.compare_artifact(
            "lipkin_nogami",
            pass1,
            pass1,
            case_name=case.name,
            enforce_trajectory=False,
            archive_comparison_profile=oracle.RUN000016_ARCHIVE_PASS2_PROFILE_ID,
        )
        self.assertFalse(scoped["passed"])
        self.assertIn("outside its pinned scope", scoped["reason"])

        source = case.reference_dir / "thoout.dat"
        with tempfile.TemporaryDirectory() as temporary:
            changed = self.copied_with_numeric_delta(
                source,
                Path(temporary),
                rf"^\s*<Jx\^2> from rho\s+\.{{2,}}\s+(?P<value>{oracle.FLOAT})",
                4.9e-5,
            )
            archive_result = (
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, changed
                )
            )
            fresh_result = oracle.compare_standard_channel(
                source,
                changed,
                row_policy="strict",
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                case_name=case.name,
            )
        self.assertTrue(archive_result["passed"], archive_result)
        self.assertFalse(fresh_result["passed"])
        self.assertFalse(fresh_result["observables"]["passed"])
        self.assertNotIn("archive_comparison_profile", fresh_result)

    def test_run016_archive_pass2_completion_and_totals_remain_tight(self) -> None:
        source = self.case("run_000016").reference_dir / "thoout.dat"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "completion").mkdir()
            no_completion = self.copied_with_replacement(
                source,
                root / "completion",
                oracle.COMPLETION_MARKER,
                "HFBTHO_SOLVER did not complete",
            )
            self.assertFalse(
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, no_completion
                )["passed"]
            )
            qp_outside = self.copied_with_numeric_delta(
                source,
                root / "qp",
                rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\.{{2,}}\s*(?P<value>{oracle.FLOAT})",
                6.0e-6,
            )
            ln_outside = self.copied_with_numeric_delta(
                source,
                root / "ln",
                rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\+\s*LN\s+(?P<value>{oracle.FLOAT})",
                6.0e-6,
            )
            self.assertFalse(
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, qp_outside
                )["passed"]
            )
            self.assertFalse(
                oracle.compare_run000016_archive_pass2_standard_channel(
                    source, ln_outside
                )["passed"]
            )

    def test_executable_snapshot_replacement_is_detected_after_launch(self) -> None:
        case = self.case("run_000005")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text(
                "#!/bin/sh\n"
                f"cp '{case.reference_dir / 'hfbtho.out'}' hfbtho.out\n"
                f"cp '{case.reference_dir / 'thoout.dat'}' thoout.dat\n"
                "printf 'checkpoint\\n' > hfbtho_output.hel\n"
                "printf '#!/bin/sh\\nexit 0\\n' > \"$0.replacement\"\n"
                "chmod 0555 \"$0.replacement\"\n"
                "mv -f \"$0.replacement\" \"$0\"\n",
                encoding="utf-8",
            )
            executable.chmod(0o755)
            with self.assertRaisesRegex(
                oracle.OracleError, "executable snapshot integrity failure"
            ):
                oracle.execute_case(
                    self.manifest,
                    case,
                    "cpu",
                    executable,
                    root / "isolated" / "cpu",
                    timeout_override=10,
                    allow_unverified_build_provenance=True,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=None,
                    enforce_archive_rows=False,
                )

    def test_projection_openmp_build_requires_explicit_diagnostic_override(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            executable = root / "fake_hfbtho"
            executable.write_text("#!/bin/sh\n", encoding="utf-8")
            executable.chmod(0o755)
            manifest_path = oracle.hfbtho_build_manifest.manifest_path_for_executable(
                executable
            )
            manifest_path.write_text("{}\n", encoding="utf-8")
            binary_sha = oracle.file_sha256(executable)
            verified = {
                "schema": "test",
                "build_flavor": "cpu-omp1",
                "build_config": {"USE_OPENMP": "1"},
                "build_config_digest": "config",
                "compiled_inputs_digest": "inputs",
                "build_recipe_inputs_digest": "recipes",
                "source": {},
                "compiler_versions": {},
                "compiler_versions_digest": "compilers",
                "cuda_toolkit": {},
                "binary_sha256": binary_sha,
            }
            with mock.patch.object(
                oracle.hfbtho_build_manifest,
                "load_verified_manifest",
                return_value=verified,
            ):
                with self.assertRaisesRegex(
                    oracle.OracleError,
                    "requires USE_OPENMP=0.*benchmark-only",
                ):
                    oracle._verified_build_provenance(
                        executable, "cpu", allow_unverified=False
                    )
                diagnostic = oracle._verified_build_provenance(
                    executable, "cpu", allow_unverified=True
                )
                benchmark = oracle._verified_build_provenance(
                    executable,
                    "cpu",
                    allow_unverified=False,
                    require_correctness_configuration=False,
                )
        self.assertEqual(
            diagnostic["openmp_oracle_policy"]["status"], "diagnostic_override"
        )
        self.assertEqual(
            diagnostic["openmp_oracle_policy"]["required_USE_OPENMP"], "0"
        )
        self.assertEqual(
            diagnostic["openmp_oracle_policy"]["required_OMP_NUM_THREADS"], "1"
        )
        self.assertEqual(
            diagnostic["openmp_oracle_policy"]["projection_openmp_build_role"],
            "benchmark_only",
        )
        self.assertEqual(
            benchmark["openmp_oracle_policy"]["status"], "benchmark_only"
        )
        self.assertFalse(
            benchmark["openmp_oracle_policy"]["enforced_for_campaign"]
        )

    def test_serial_openmp0_build_is_the_verified_correctness_oracle(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            executable = Path(temporary) / "fake_hfbtho"
            executable.write_text("#!/bin/sh\n", encoding="utf-8")
            executable.chmod(0o755)
            oracle.hfbtho_build_manifest.manifest_path_for_executable(
                executable
            ).write_text("{}\n", encoding="utf-8")
            verified = {
                "schema": "test",
                "build_flavor": "cpu-omp0",
                "build_config": {"USE_OPENMP": "0"},
                "build_config_digest": "config",
                "compiled_inputs_digest": "inputs",
                "build_recipe_inputs_digest": "recipes",
                "source": {},
                "compiler_versions": {},
                "compiler_versions_digest": "compilers",
                "cuda_toolkit": {},
                "binary_sha256": oracle.file_sha256(executable),
            }
            with mock.patch.object(
                oracle.hfbtho_build_manifest,
                "load_verified_manifest",
                return_value=verified,
            ):
                provenance = oracle._verified_build_provenance(
                    executable, "cpu", allow_unverified=False
                )
        self.assertEqual(provenance["openmp_oracle_policy"]["status"], "verified")
        self.assertEqual(
            provenance["openmp_oracle_policy"]["required_USE_OPENMP"], "0"
        )


if __name__ == "__main__":
    unittest.main()
