#!/usr/bin/env python3
"""Manifest-driven oracle for the 16 extracted HFBTHO reference cases."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import math
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterable

import gogny_truth_set
import hfbtho_build_manifest
from compare_thoout_observables import PATTERNS, extract_last


ROOT = Path(__file__).resolve().parents[1]
LOCAL_CAMPAIGN_ROOT = Path(tempfile.gettempdir())
DEFAULT_MANIFEST = Path(__file__).with_name("hfbtho_reference16_manifest.json")
DEFAULT_CPU_EXE = ROOT / "code" / "src" / "hfbtho_cpu"
DEFAULT_GPU_EXE = ROOT / "code" / "src" / "hfbtho_gpu"
GPU_ENV_SWITCH_REGISTRY = Path(__file__).with_name(
    "gogny_env_switch_registry.json"
)
GPU_ENV_SOLVER_POLICY = Path(__file__).with_name("gogny_solver_env_policy.json")
STANDARD_ARTIFACTS = ("hfbtho.out", "thoout.dat")
CONTRACT_KINDS = frozenset(
    (
        "projection",
        "density",
        "collective_fission",
        "pairing_regularization",
        "lipkin_nogami",
    )
)
GPU_EXPECTATIONS = frozenset(
    ("device_required", "stage_required", "fallback_allowed", "planned_cpu")
)
SHA256_RE = re.compile(r"[0-9a-f]{64}")
FLOAT = r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[EeDd][-+]?\d+)?"
COMPLETION_MARKER = "HFBTHO_SOLVER ended without errors"
DEFAULT_ENERGY_TOL = 5.0e-6
DEFAULT_OBSERVABLE_TOL = 5.0e-6
DEFAULT_ROW_NUMERIC_TOL = 5.0e-7
DEFAULT_PROJECTION_TOL = 5.0e-8
DEFAULT_DENSITY_TOL = 5.0e-7
DEFAULT_EMBEDDED_ARTIFACT_TOL = 5.0e-6
DEFAULT_LN_FEEDBACK_TOL = 5.0e-4
# The QP/canonical gaps and overlaps are printed with only four decimals.
DEFAULT_QP_CANONICAL_COARSE_TOL = 1.0e-4
RUN000016_ARCHIVE_PASS2_PROFILE_ID = (
    "run000016_pass2_missing_restart_checkpoint_v1"
)
RUN000016_ARCHIVE_PASS2_PROFILE_REASON = (
    "The archived restart checkpoint is absent, and archive versus same-commit "
    "tracked pass-2 output already exceeds 5e-6."
)
# This is deliberately a single, closed archive exception rather than a generic
# field-tolerance mechanism.  load_manifest() requires the JSON object to equal
# this specification exactly, so changing any boundary requires a manifest and
# source review together.
RUN000016_ARCHIVE_PASS2_PROFILE_SPEC: dict[str, Any] = {
    "id": RUN000016_ARCHIVE_PASS2_PROFILE_ID,
    "scope": "archive_only",
    "reason": RUN000016_ARCHIVE_PASS2_PROFILE_REASON,
    "completion_required": True,
    "default_numeric_tolerance": 5.0e-6,
    "field_numeric_tolerances": {
        "jx2_rho": 5.0e-5,
        "jx2_kappa": 5.0e-5,
        "kinetic_energy": 5.0e-5,
        "rho_tau": 5.0e-5,
        "volume_energy": 5.0e-5,
        "pairing_energy": 1.0e-5,
        "canonical_fine_energy": 5.0e-5,
        "energy_weighted_sum": 1.0e-4,
        "printed_4dp_gap_overlap": 1.00000001e-4,
    },
    "required_totals": ["qp_total_energy", "ln_total_energy"],
    "ln_semantics": "two_stage_negative_temporary_constraint_cleared",
    "candidate_identity": ["species", "block", "state", "global_index"],
    "qp_exact_counts": [
        "quasiparticle_active",
        "quasiparticle_total",
        "canonical_nonzero_v2",
    ],
    "allowed_structural_drift": [
        "canonical_zero_v2_total_rows",
        "dominant_ho_labels",
        "candidate_diagnostic_rank",
    ],
}
# Canonical() uses this pairing-energy boundary to choose density-matrix
# diagonalization instead of the collapsed-pairing/HF-state path.
CANONICAL_PAIRING_ENERGY_THRESHOLD = 1.0e-4
DEFAULT_CONTRACT_TOLERANCES = {
    "projection": DEFAULT_PROJECTION_TOL,
    "density": DEFAULT_DENSITY_TOL,
    "collective_fission": DEFAULT_EMBEDDED_ARTIFACT_TOL,
    "pairing_regularization": DEFAULT_EMBEDDED_ARTIFACT_TOL,
    "lipkin_nogami": DEFAULT_EMBEDDED_ARTIFACT_TOL,
}
GPU_AUDIT_SCHEMA = "hfbtho.gpu.audit.v1"
GPU_AUDIT_FILENAME = "gpu_runtime_audit.jsonl"
GPU_AUDIT_MAX_SPECIES_LENGTH = 64
GPU_WORKLOAD_MODEL = "basis_topology_frontier"
GPU_WORKLOAD_MODEL_VERSION = 2
GPU_WORKLOAD_CPU_MAX_NTX = 256
GPU_WORKLOAD_CPU_MAX_NUV = 4096
GPU_WORKLOAD_CPU_MAX_NDX = 32
GPU_WORKLOAD_PLANNED_CPU_BACKEND_REASON = "topology_planned_cpu_frontier"
GPU_WORKLOAD_PLANNED_CPU_SELECTION_BASIS = "deterministic_topology_frontier"
GPU_AUTO_BACKEND_FALLBACK_REASONS = frozenset(
    (
        "cuda_backend_initialization_failed",
        "cuda_backend_previous_initialization_failed",
    )
)
GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON = "runtime_stage_auto_cpu_fallback"
GPU_AUTO_RUNTIME_CPU_BACKEND_STATUS = "runtime_fallback"
GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS = "runtime_cpu"
GPU_WORKLOAD_REASON_KEYS = frozenset(
    (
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
)
GPU_WORKLOAD_NUMERIC_REASON_KEYS = frozenset(
    (
        "model_version",
        "generation",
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
    )
)
FORTRAN_I8_MAX = (1 << 63) - 1
CHECKPOINT_FILENAME = "hfbtho_output.hel"
RESTART_READ_PATTERN = re.compile(
    r"^\s*Reading from wel_file:\s*hfbtho_output\.hel\s*$", re.MULTILINE
)
RESTART_SCRATCH_FALLBACK = "STARTING FROM SCRATCH WITH ININ=IABS(ININ)!"
RESTART_CORRUPTION_MARKER = " is corrupted!"
# Correctness is intentionally pinned to the serial solver trajectory.  The
# projection-only OpenMP build is a distinct performance configuration and is
# never an authoritative reference-16 CPU/GPU oracle.
ORACLE_USE_OPENMP = "0"
ORACLE_OMP_NUM_THREADS = "1"
PASS_DEFINITIONS = (
    ("pass1", "scratch"),
    ("pass2", "restart"),
)
GPU_AUDIT_REQUIRED_FIELDS = frozenset(
    (
        "schema",
        "sequence",
        "timestamp",
        "event",
        "stage",
        "phase",
        "iteration",
        "species",
        "generation",
        "owner",
        "direction",
        "bytes",
        "transferred_bytes",
        "status",
        "fallback",
        "reason",
        "fallback_reason",
        "requested_mode",
        "effective_mode",
        "build_gpu",
        "policy_valid",
        "backend_known",
        "backend_available",
        "backend_selected",
    )
)
GPU_AUDIT_DEVICE_COMMIT_STATUSES = frozenset(
    ("committed", "complete", "completed", "ok", "published", "success")
)
GPU_AUDIT_DEVICE_COMMIT_OWNERS = frozenset(("device", "gpu"))
GPU_AUDIT_NON_STAGE_EVENTS = frozenset(
    ("runtime_policy", "backend_selection", "transfer")
)
# These are additional, source-defined publication records which can accompany
# a required hfbdiag species-owner contract.  Keep the tuples exact: validation
# and host aliases must never become promotion evidence merely because their
# owner contains the word "device".
GPU_AUDIT_REQUIRED_SUPPLEMENTAL_COMMITS = frozenset(
    (
        ("hfbdiag", "hfbdiag", "qp_publication", "neutron", "device", "committed"),
        ("hfbdiag", "hfbdiag", "qp_publication", "proton", "device", "committed"),
    )
)
# A validation-only owner may declare a pass-local host operation that is part
# of its reviewed envelope rather than a failed CUDA attempt.  Keep this list
# exact and closed: generic ``unsupported`` records are not sufficient audit
# evidence, and required-mode promotion must never consume these records.
GPU_AUDIT_DECLARED_HOST_NOOPS = frozenset(
    (
        (
            "finite_range_field",
            "finite_range_field",
            "producer_selection",
            "both",
            "host",
            "unsupported",
            "hfb1033_wel_restart_declared_noop",
        ),
        (
            "field_pack",
            "field_pack",
            "skyrme_host_field_device_pack",
            "both",
            "host",
            "unsupported",
            "hfb1030_lipkin_nogami_companion_default_off_declared_noop",
        ),
    )
)
GPU_STAGE_COVERAGE = frozenset(("once", "trajectory"))
GPU_TRAJECTORY_ARTIFACT = "hfbtho.out"
SAFE_AMBIENT_RUNTIME_ENV_KEYS = frozenset(
    (
        "BLIS_NUM_THREADS",
        "CUDA_CACHE_DISABLE",
        "CUDA_CACHE_MAXSIZE",
        "CUDA_DEVICE_MAX_CONNECTIONS",
        "CUDA_DEVICE_ORDER",
        "CUDA_DISABLE_PTX_JIT",
        "CUDA_FORCE_PTX_JIT",
        "CUDA_LAUNCH_BLOCKING",
        "CUDA_MODULE_LOADING",
        "CUDA_VISIBLE_DEVICES",
        "MKL_DYNAMIC",
        "MKL_NUM_THREADS",
        "NVIDIA_DRIVER_CAPABILITIES",
        "NVIDIA_VISIBLE_DEVICES",
        "OMP_DYNAMIC",
        "OMP_MAX_ACTIVE_LEVELS",
        "OMP_NUM_THREADS",
        "OMP_PLACES",
        "OMP_PROC_BIND",
        "OMP_SCHEDULE",
        "OMP_STACKSIZE",
        "OMP_WAIT_POLICY",
        "OPENBLAS_NUM_THREADS",
        "VECLIB_MAXIMUM_THREADS",
    )
)
GPU_ENV_RESERVED_KEYS = frozenset(
    (
        "HFBTHO_GPU_MODE",
        "HFBTHO_GPU_AUDIT_FILE",
        # The compatibility alias must not bypass ownership of the canonical
        # per-pass audit destination.
        "HFBTHO_GPU_AUDIT_JSONL",
        "OMP_NUM_THREADS",
    )
)
GPU_ENV_FORBIDDEN_REGISTRY_STATUSES = frozenset(
    ("unsafe-probe", "rejected-no-go")
)
GPU_ENV_FORBIDDEN_POLICY_STATUSES = frozenset(
    ("unsafe-probe", "rejected-no-go")
)


class OracleError(RuntimeError):
    pass


@dataclass(frozen=True)
class ArtifactContract:
    kind: str
    artifact: str
    current_artifact: str
    source_pass: str
    archive_comparison_profile: str | None = None


@dataclass(frozen=True)
class GPUStageContract:
    event: str
    stage: str
    phase: str
    species: str
    owner: str
    status: str
    generation: str
    coverage: str
    iteration: int | None = None
    trajectory_phase: str | None = None


@dataclass(frozen=True)
class CaseSpec:
    name: str
    family: str
    reference_dir: Path
    namelist: Path
    timeout_sec: int
    gpu_expectation: str
    hashes: dict[str, str]
    contracts: tuple[ArtifactContract, ...]
    gpu_pass_expectations: dict[str, str] = field(default_factory=dict)
    gpu_stage_contracts: dict[str, tuple[GPUStageContract, ...]] = field(
        default_factory=dict
    )


@dataclass(frozen=True)
class OracleManifest:
    path: Path
    sha256: str
    schema_version: int
    archive_provenance: dict[str, str]
    input_artifact: str
    standard_artifacts: tuple[str, ...]
    cases: tuple[CaseSpec, ...]


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _safe_artifact_name(raw: Any, context: str) -> str:
    name = str(raw)
    if not name or Path(name).name != name or name in {".", ".."}:
        raise OracleError(f"{context}: artifact must be a plain filename: {name!r}")
    return name


def _resolved_gpu_pass_expectations(case: CaseSpec) -> dict[str, str]:
    """Return the two-pass policy, deriving it from the legacy scalar if absent."""
    expected_passes = {name for name, _ in PASS_DEFINITIONS}
    if case.gpu_expectation not in GPU_EXPECTATIONS:
        raise OracleError(
            f"{case.name}: invalid gpu_expectation {case.gpu_expectation!r}"
        )
    if not case.gpu_pass_expectations:
        return {name: case.gpu_expectation for name, _ in PASS_DEFINITIONS}
    actual_passes = set(case.gpu_pass_expectations)
    if actual_passes != expected_passes:
        raise OracleError(
            f"{case.name}: gpu_pass_expectations must contain exactly "
            f"{','.join(name for name, _ in PASS_DEFINITIONS)}"
        )
    resolved = {
        name: str(case.gpu_pass_expectations[name]) for name, _ in PASS_DEFINITIONS
    }
    for pass_name, expectation in resolved.items():
        if expectation not in GPU_EXPECTATIONS:
            raise OracleError(
                f"{case.name}: invalid gpu_pass_expectations[{pass_name!r}] "
                f"{expectation!r}"
            )
    return resolved


def _gpu_expectation_for_pass(case: CaseSpec, pass_name: str) -> str:
    if pass_name not in {name for name, _ in PASS_DEFINITIONS}:
        raise OracleError(f"unknown oracle pass: {pass_name}")
    expectation = _resolved_gpu_pass_expectations(case)[pass_name]
    if (
        expectation == "stage_required"
        and not case.gpu_stage_contracts.get(pass_name, ())
    ):
        raise OracleError(
            f"{case.name}: stage_required gpu_stage_contracts[{pass_name!r}] "
            "must be nonempty"
        )
    return expectation


def gpu_stage_contract_payload(contract: GPUStageContract) -> dict[str, Any]:
    payload: dict[str, Any] = {
        "event": contract.event,
        "stage": contract.stage,
        "phase": contract.phase,
        "species": contract.species,
        "owner": contract.owner,
        "status": contract.status,
        "generation": contract.generation,
        "coverage": contract.coverage,
    }
    if contract.iteration is not None:
        payload["iteration"] = contract.iteration
    if contract.trajectory_phase is not None:
        payload["trajectory_phase"] = contract.trajectory_phase
    return payload


def _gpu_stage_contract_payloads(
    contracts: Iterable[GPUStageContract],
) -> list[dict[str, Any]]:
    return [gpu_stage_contract_payload(contract) for contract in contracts]


def load_manifest(path: Path = DEFAULT_MANIFEST, *, verify_hashes: bool = True) -> OracleManifest:
    path = path.resolve()
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise OracleError(f"cannot load manifest {path}: {exc}") from exc
    if not isinstance(raw, dict) or raw.get("schema_version") != 3:
        raise OracleError("reference16 manifest schema_version must be 3")

    input_artifact = _safe_artifact_name(raw.get("input_artifact"), "manifest")
    standard_artifacts = tuple(
        _safe_artifact_name(value, "manifest") for value in raw.get("standard_artifacts", ())
    )
    if standard_artifacts != STANDARD_ARTIFACTS:
        raise OracleError(
            "standard_artifacts must preserve the independent hfbtho.out and thoout.dat channels"
        )
    reference_base_raw = Path(str(raw.get("reference_base", "")))
    reference_base = (
        reference_base_raw
        if reference_base_raw.is_absolute()
        else (path.parent / reference_base_raw).resolve()
    )
    archive_provenance = raw.get("archive_provenance")
    if not isinstance(archive_provenance, dict):
        raise OracleError("archive_provenance must explicitly describe the archive provenance gap")

    cases_raw = raw.get("cases")
    if not isinstance(cases_raw, list):
        raise OracleError("manifest cases must be a list")
    expected_names = [f"run_{index:06d}" for index in range(1, 17)]
    actual_names = [str(item.get("name", "")) for item in cases_raw if isinstance(item, dict)]
    if actual_names != expected_names:
        raise OracleError(
            "manifest must contain run_000001 through run_000016 exactly once and in order"
        )

    cases: list[CaseSpec] = []
    for item in cases_raw:
        assert isinstance(item, dict)
        name = str(item["name"])
        reference_dir = (reference_base / name).resolve()
        try:
            reference_dir.relative_to(reference_base)
        except ValueError as exc:
            raise OracleError(f"{name}: reference directory escapes reference_base") from exc
        family = str(item.get("family", "")).strip()
        if not family:
            raise OracleError(f"{name}: family is required")
        gpu_expectation = str(item.get("gpu_expectation", ""))
        if gpu_expectation not in GPU_EXPECTATIONS:
            raise OracleError(f"{name}: invalid gpu_expectation {gpu_expectation!r}")
        if "gpu_pass_expectations" not in item:
            gpu_pass_expectations = {
                pass_name: gpu_expectation for pass_name, _ in PASS_DEFINITIONS
            }
        else:
            gpu_pass_expectations_raw = item["gpu_pass_expectations"]
            if not isinstance(gpu_pass_expectations_raw, dict):
                raise OracleError(f"{name}: gpu_pass_expectations must be an object")
            expected_passes = {pass_name for pass_name, _ in PASS_DEFINITIONS}
            actual_passes = set(gpu_pass_expectations_raw)
            if actual_passes != expected_passes:
                raise OracleError(
                    f"{name}: gpu_pass_expectations must contain exactly "
                    f"{','.join(pass_name for pass_name, _ in PASS_DEFINITIONS)}"
                )
            gpu_pass_expectations = {}
            for pass_name, _ in PASS_DEFINITIONS:
                pass_expectation = gpu_pass_expectations_raw[pass_name]
                if (
                    not isinstance(pass_expectation, str)
                    or pass_expectation not in GPU_EXPECTATIONS
                ):
                    raise OracleError(
                        f"{name}: invalid gpu_pass_expectations[{pass_name!r}] "
                        f"{pass_expectation!r}"
                    )
                gpu_pass_expectations[pass_name] = pass_expectation
        timeout_sec = int(item.get("timeout_sec", 0))
        if timeout_sec <= 0:
            raise OracleError(f"{name}: timeout_sec must be positive")

        stage_contracts_raw = item.get("gpu_stage_contracts")
        expected_passes = {pass_name for pass_name, _ in PASS_DEFINITIONS}
        if (
            not isinstance(stage_contracts_raw, dict)
            or set(stage_contracts_raw) != expected_passes
        ):
            raise OracleError(
                f"{name}: gpu_stage_contracts must contain exactly "
                f"{','.join(pass_name for pass_name, _ in PASS_DEFINITIONS)}"
            )
        gpu_stage_contracts: dict[str, tuple[GPUStageContract, ...]] = {}
        for pass_name, _ in PASS_DEFINITIONS:
            raw_contracts = stage_contracts_raw[pass_name]
            if not isinstance(raw_contracts, list):
                raise OracleError(
                    f"{name}: invalid gpu_stage_contracts[{pass_name!r}]"
                )
            parsed_contracts: list[GPUStageContract] = []
            identities: set[tuple[Any, ...]] = set()
            for contract_index, contract_raw in enumerate(raw_contracts):
                context = (
                    f"{name}: gpu_stage_contracts[{pass_name!r}]"
                    f"[{contract_index}]"
                )
                if not isinstance(contract_raw, dict):
                    raise OracleError(f"{context} must be an object")
                expected_keys = {
                    "event",
                    "stage",
                    "phase",
                    "species",
                    "owner",
                    "status",
                    "generation",
                    "coverage",
                }
                optional_keys = {"iteration", "trajectory_phase"}
                if not expected_keys.issubset(contract_raw) or (
                    set(contract_raw) - expected_keys - optional_keys
                ):
                    raise OracleError(f"{context} has invalid fields")
                string_values = {
                    key: contract_raw[key]
                    for key in expected_keys
                }
                if any(
                    not isinstance(value, str)
                    or not value
                    or any(ord(character) < 32 for character in value)
                    for value in string_values.values()
                ):
                    raise OracleError(f"{context} has invalid string values")
                generation = str(contract_raw["generation"])
                coverage = str(contract_raw["coverage"])
                if generation != "positive":
                    raise OracleError(f"{context} generation must be 'positive'")
                if coverage not in GPU_STAGE_COVERAGE:
                    raise OracleError(f"{context} has invalid coverage {coverage!r}")
                iteration_raw = contract_raw.get("iteration")
                trajectory_phase_raw = contract_raw.get("trajectory_phase")
                if (
                    iteration_raw is not None
                    and (
                        not isinstance(iteration_raw, int)
                        or isinstance(iteration_raw, bool)
                        or iteration_raw < -1
                    )
                ):
                    raise OracleError(f"{context} has invalid iteration")
                if coverage == "trajectory" and iteration_raw is not None:
                    raise OracleError(
                        f"{context} trajectory coverage cannot pin one iteration"
                    )
                if trajectory_phase_raw is not None and (
                    not isinstance(trajectory_phase_raw, str)
                    or not trajectory_phase_raw
                    or any(
                        ord(character) < 32 or ord(character) == 127
                        for character in trajectory_phase_raw
                    )
                ):
                    raise OracleError(f"{context} has invalid trajectory_phase")
                if trajectory_phase_raw is not None and coverage != "trajectory":
                    raise OracleError(
                        f"{context} trajectory_phase requires trajectory coverage"
                    )
                contract = GPUStageContract(
                    event=str(contract_raw["event"]),
                    stage=str(contract_raw["stage"]),
                    phase=str(contract_raw["phase"]),
                    species=str(contract_raw["species"]),
                    owner=str(contract_raw["owner"]),
                    status=str(contract_raw["status"]),
                    generation=generation,
                    coverage=coverage,
                    iteration=iteration_raw,
                    trajectory_phase=trajectory_phase_raw,
                )
                identity = tuple(contract_raw.get(key) for key in sorted(expected_keys)) + (
                    iteration_raw,
                    trajectory_phase_raw,
                )
                if identity in identities:
                    raise OracleError(f"{context} duplicates another contract")
                identities.add(identity)
                parsed_contracts.append(contract)
            if (
                gpu_pass_expectations[pass_name] == "planned_cpu"
                and parsed_contracts
            ):
                raise OracleError(
                    f"{name}: planned_cpu gpu_stage_contracts[{pass_name!r}] "
                    "must be empty"
                )
            if (
                gpu_pass_expectations[pass_name] == "stage_required"
                and not parsed_contracts
            ):
                raise OracleError(
                    f"{name}: stage_required gpu_stage_contracts[{pass_name!r}] "
                    "must be nonempty"
                )
            gpu_stage_contracts[pass_name] = tuple(parsed_contracts)

        hashes_raw = item.get("hashes")
        if not isinstance(hashes_raw, dict):
            raise OracleError(f"{name}: hashes must be an object")
        hashes: dict[str, str] = {}
        for artifact_raw, digest_raw in hashes_raw.items():
            artifact = _safe_artifact_name(artifact_raw, name)
            digest = str(digest_raw)
            if SHA256_RE.fullmatch(digest) is None:
                raise OracleError(f"{name}/{artifact}: invalid SHA-256")
            hashes[artifact] = digest

        contracts_raw = item.get("contracts", [])
        if not isinstance(contracts_raw, list):
            raise OracleError(f"{name}: contracts must be a list")
        contracts: list[ArtifactContract] = []
        seen_contracts: set[tuple[str, str, str, str]] = set()
        for contract_raw in contracts_raw:
            if not isinstance(contract_raw, dict):
                raise OracleError(f"{name}: malformed artifact contract")
            allowed_contract_fields = {
                "kind",
                "artifact",
                "current_artifact",
                "source_pass",
                "archive_comparison_profile",
            }
            if set(contract_raw) - allowed_contract_fields:
                raise OracleError(f"{name}: artifact contract has invalid fields")
            kind = str(contract_raw.get("kind", ""))
            artifact = _safe_artifact_name(contract_raw.get("artifact"), name)
            current_artifact = _safe_artifact_name(
                contract_raw.get("current_artifact"), name
            )
            source_pass = str(contract_raw.get("source_pass", ""))
            if kind not in CONTRACT_KINDS:
                raise OracleError(f"{name}: unknown contract kind {kind!r}")
            if source_pass not in {"canonical", *[value[0] for value in PASS_DEFINITIONS]}:
                raise OracleError(
                    f"{name}/{artifact}: invalid source_pass {source_pass!r}"
                )
            identity = (kind, artifact, current_artifact, source_pass)
            if identity in seen_contracts:
                raise OracleError(f"{name}: duplicate artifact contract {identity!r}")
            seen_contracts.add(identity)
            archive_profile_raw = contract_raw.get("archive_comparison_profile")
            archive_profile: str | None = None
            if archive_profile_raw is not None:
                expected_identity = (
                    "run_000016",
                    "lipkin_nogami",
                    "thoout.dat",
                    "thoout.dat",
                    "pass2",
                )
                if (name, *identity) != expected_identity:
                    raise OracleError(
                        f"{name}/{artifact}: archive comparison profile is only "
                        "valid for run_000016 pass2 thoout.dat"
                    )
                if archive_profile_raw != RUN000016_ARCHIVE_PASS2_PROFILE_SPEC:
                    raise OracleError(
                        f"{name}/{artifact}: archive comparison profile is not "
                        "the pinned run_000016 pass2 specification"
                    )
                archive_profile = RUN000016_ARCHIVE_PASS2_PROFILE_ID
            contracts.append(
                ArtifactContract(
                    kind=kind,
                    artifact=artifact,
                    current_artifact=current_artifact,
                    source_pass=source_pass,
                    archive_comparison_profile=archive_profile,
                )
            )

        required_artifacts = {input_artifact, *standard_artifacts}
        required_artifacts.update(contract.artifact for contract in contracts)
        missing_hashes = sorted(required_artifacts - hashes.keys())
        if missing_hashes:
            raise OracleError(f"{name}: unpinned artifacts: {','.join(missing_hashes)}")
        if not reference_dir.is_dir():
            raise OracleError(f"{name}: missing archive directory {reference_dir}")
        archive_entries = list(reference_dir.iterdir())
        invalid_entries = sorted(
            entry.name
            for entry in archive_entries
            if entry.is_symlink() or not entry.is_file()
        )
        if invalid_entries:
            raise OracleError(
                f"{name}: archive contains non-regular entries: {','.join(invalid_entries)}"
            )
        actual_artifacts = {entry.name for entry in archive_entries}
        declared_artifacts = set(hashes)
        if actual_artifacts != declared_artifacts:
            raise OracleError(
                f"{name}: archive inventory does not match hashes; "
                f"unlisted={sorted(actual_artifacts - declared_artifacts)} "
                f"missing={sorted(declared_artifacts - actual_artifacts)}"
            )
        for artifact in sorted(declared_artifacts):
            artifact_path = reference_dir / artifact
            if verify_hashes:
                actual_digest = file_sha256(artifact_path)
                if actual_digest != hashes[artifact]:
                    raise OracleError(
                        f"{name}/{artifact}: archive hash mismatch: "
                        f"expected={hashes[artifact]} actual={actual_digest}"
                    )
        if name == "run_000016":
            pinned_profiles = [
                contract.archive_comparison_profile
                for contract in contracts
                if contract.archive_comparison_profile is not None
            ]
            if pinned_profiles != [RUN000016_ARCHIVE_PASS2_PROFILE_ID]:
                raise OracleError(
                    "run_000016 must pin exactly one archive-only pass2 profile"
                )

        cases.append(
            CaseSpec(
                name=name,
                family=family,
                reference_dir=reference_dir,
                namelist=reference_dir / input_artifact,
                timeout_sec=timeout_sec,
                gpu_expectation=gpu_expectation,
                hashes=hashes,
                contracts=tuple(contracts),
                gpu_pass_expectations=gpu_pass_expectations,
                gpu_stage_contracts=gpu_stage_contracts,
            )
        )

    return OracleManifest(
        path=path,
        sha256=file_sha256(path),
        schema_version=3,
        archive_provenance={str(key): str(value) for key, value in archive_provenance.items()},
        input_artifact=input_artifact,
        standard_artifacts=standard_artifacts,
        cases=tuple(cases),
    )


def _numeric_values(values: Iterable[str]) -> tuple[list[float], bool]:
    parsed: list[float] = []
    valid = True
    for raw in values:
        try:
            value = float(raw.replace("D", "E").replace("d", "e"))
        except ValueError:
            valid = False
            continue
        if not math.isfinite(value):
            valid = False
            continue
        parsed.append(value)
    return parsed, valid


def _mapped_lambdas(
    lambda_values: list[str], lambda_active: list[str]
) -> tuple[list[int], list[int], bool]:
    persistent: list[int] = []
    kickoff: list[int] = []
    metadata_valid = True
    for index, raw_active in enumerate(lambda_active):
        try:
            active = float(raw_active.replace("D", "E").replace("d", "e"))
        except ValueError:
            metadata_valid = False
            continue
        if not math.isfinite(active) or active == 0.0:
            metadata_valid = metadata_valid and math.isfinite(active)
            continue
        if index >= len(lambda_values):
            metadata_valid = False
            continue
        try:
            lambda_float = float(lambda_values[index].replace("D", "E").replace("d", "e"))
        except ValueError:
            metadata_valid = False
            continue
        lambda_int = int(lambda_float)
        if not math.isfinite(lambda_float) or float(lambda_int) != lambda_float:
            metadata_valid = False
            continue
        if active > 0.0:
            persistent.append(lambda_int)
        else:
            kickoff.append(lambda_int)
    return persistent, kickoff, metadata_valid


def parse_namelist_semantics(path: Path) -> dict[str, Any]:
    text = path.read_text(errors="replace")
    lambda_values = gogny_truth_set.array_values(text, "lambda_values")
    lambda_active = gogny_truth_set.array_values(text, "lambda_active")
    persistent, kickoff, lambda_metadata_valid = _mapped_lambdas(
        lambda_values, lambda_active
    )
    proton_blocking = gogny_truth_set.any_nonzero(
        gogny_truth_set.array_values(text, "proton_blocking")
    )
    neutron_blocking = gogny_truth_set.any_nonzero(
        gogny_truth_set.array_values(text, "neutron_blocking")
    )
    neck = gogny_truth_set.parse_bool(gogny_truth_set.scalar(text, "set_neck_constrain"))
    legacy_projection = gogny_truth_set.scalar_int(text, "projection_is_on") != 0
    pnp = gogny_truth_set.scalar_int(text, "PNP_is_on") != 0
    amp = gogny_truth_set.scalar_int(text, "AMP_is_on") != 0
    projection_modes = [
        name
        for name, active in (
            ("legacy", legacy_projection),
            ("PNP", pnp),
            ("AMP", amp),
        )
        if active
    ]
    temperature_on = gogny_truth_set.parse_bool(
        gogny_truth_set.scalar(text, "set_temperature")
    )
    pairing_regularization = gogny_truth_set.parse_bool(
        gogny_truth_set.scalar(text, "pairing_regularization")
    )
    n_protons = gogny_truth_set.scalar_int(text, "proton_number")
    n_neutrons = gogny_truth_set.scalar_int(text, "neutron_number")
    type_of_calculation = gogny_truth_set.scalar_int(text, "type_of_calculation")
    return {
        "functional": gogny_truth_set.scalar(text, "functional", "unknown"),
        "number_of_shells": gogny_truth_set.scalar_int(text, "number_of_shells"),
        "proton_number": n_protons,
        "neutron_number": n_neutrons,
        "type_of_calculation": type_of_calculation,
        "type_of_coulomb": gogny_truth_set.scalar_int(text, "type_of_coulomb"),
        "temperature_on": temperature_on,
        "temperature": gogny_truth_set.scalar_float(text, "temperature"),
        "persistent_constraint_lambdas": persistent,
        "kickoff_constraint_lambdas": kickoff,
        "lambda_metadata_valid": lambda_metadata_valid,
        "constraints_on": bool(persistent) or neck,
        "kickoff_constraints_on": bool(kickoff),
        "initial_constraints_on": bool(persistent or kickoff) or neck,
        "neck_on": neck,
        "proton_blocking_on": proton_blocking,
        "neutron_blocking_on": neutron_blocking,
        "blocking_on": proton_blocking or neutron_blocking,
        "restart_file": gogny_truth_set.scalar_int(text, "restart_file", -1),
        "tho_on": gogny_truth_set.scalar_int(text, "switch_to_THO") != 0,
        "legacy_projection_on": legacy_projection,
        "pnp_on": pnp,
        "amp_on": amp,
        "projection_on": bool(projection_modes),
        "projection_modes": projection_modes,
        "collective_inertia": gogny_truth_set.parse_bool(
            gogny_truth_set.scalar(text, "collective_inertia")
        ),
        "fission_fragments": gogny_truth_set.parse_bool(
            gogny_truth_set.scalar(text, "fission_fragments")
        ),
        "pairing_regularization": pairing_regularization,
        "lipkin_nogami": type_of_calculation == -1,
    }


def _as_float(raw: str) -> float:
    value = float(raw.replace("D", "E").replace("d", "e"))
    if not math.isfinite(value):
        raise OracleError(f"non-finite numeric value: {raw}")
    return value


def _last_groups(pattern: str, text: str, *, flags: int = re.MULTILINE) -> tuple[str, ...]:
    matches = list(re.finditer(pattern, text, flags=flags))
    if not matches:
        raise OracleError(f"required output pattern not found: {pattern}")
    return matches[-1].groups()


def _optional_last_groups(
    pattern: str, text: str, *, flags: int = re.MULTILINE
) -> tuple[str, ...] | None:
    matches = list(re.finditer(pattern, text, flags=flags))
    return matches[-1].groups() if matches else None


def _on_off(pattern: str, text: str) -> bool:
    value = _last_groups(pattern, text, flags=re.MULTILINE | re.IGNORECASE)[0]
    return value.upper() == "ON"


def parse_projection(path: Path) -> dict[str, Any]:
    text = path.read_text(errors="replace")
    amp_on = _on_off(r"^\s*Angular momentum projection is\s+(on|off)\.", text)
    pnp_on = _on_off(r"^\s*Particle number projection is\s+(on|off)\.", text)
    parity_raw = _last_groups(r"^\s*Parity enforced:\s*([TF])\s*$", text)[0]
    functional = _last_groups(r"^\s*Energy functional:\s*(\S+)\s*$", text)[0]

    counts: dict[str, int] = {}
    count_patterns = {
        "rotational_angles_given": r"^\s*Number of rotational angles given:\s*(\d+)\s*$",
        "rotational_angles_considered": r"^\s*Number of rotational angles considered:\s*(\d+)\s*$",
        "rotational_angles_calculated": r"^\s*Number of rotational angles calculated:\s*(\d+)\s*$",
        "maximal_angular_momentum": r"^\s*Maximal angular momentum considered:\s*(\d+)\s*$",
        "gauge_angles_given": r"^\s*Number of gauge angles given:\s*(\d+)\s*$",
        "gauge_angles_considered": r"^\s*Number of gauge angles considered:\s*(\d+)\s*$",
        "gauge_angles_calculated": r"^\s*Number of gauge angles calculated:\s*(\d+)\s*$",
    }
    for key, pattern in count_patterns.items():
        match = _optional_last_groups(pattern, text)
        if match is not None:
            counts[key] = int(match[0])

    rotational_mesh: list[list[Any]] = []
    gauge_mesh: list[list[Any]] = []
    angular_content: list[list[Any]] = []
    particle_content: list[list[float]] = []
    section = ""
    rotational_row = re.compile(
        rf"^\s*(\d+)\s+({FLOAT})\s+(\d+)\s+({FLOAT})\s+({FLOAT})i\s+({FLOAT})\s+({FLOAT})i\s*$"
    )
    gauge_row = re.compile(
        rf"^\s*(\d+)\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})i\s+({FLOAT})\s+({FLOAT})i\s*$"
    )
    angular_row = re.compile(rf"^\s*(\d+)\s+({FLOAT})\s+({FLOAT})\s*$")
    particle_row = re.compile(
        rf"^\s*({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$"
    )
    for line in text.splitlines():
        if "Mesh in rotational angle beta" in line:
            section = "rotational_mesh"
            continue
        if "Mesh in gauge angle phi" in line:
            section = "gauge_mesh"
            continue
        if "Angular momentum content of an HFB state" in line:
            section = "angular_content"
            continue
        if "Particle-number decomposition of an HFB state" in line:
            section = "particle_content"
            continue
        if "Symmetry-projected energies" in line:
            section = ""
            continue
        if section == "rotational_mesh":
            match = rotational_row.match(line)
            if match:
                rotational_mesh.append(
                    [int(match[1]), _as_float(match[2]), int(match[3])]
                    + [_as_float(value) for value in match.groups()[3:]]
                )
        elif section == "gauge_mesh":
            match = gauge_row.match(line)
            if match:
                gauge_mesh.append(
                    [int(match[1]), *(_as_float(value) for value in match.groups()[1:])]
                )
        elif section == "angular_content":
            match = angular_row.match(line)
            if match:
                angular_content.append(
                    [int(match[1]), _as_float(match[2]), _as_float(match[3])]
                )
        elif section == "particle_content":
            match = particle_row.match(line)
            if match:
                particle_content.append([_as_float(value) for value in match.groups()])

    projected_energies: list[dict[str, Any]] = []
    component_tables: list[dict[str, Any]] = []
    current_sector = "PNP"
    current_components: list[dict[str, Any]] = []
    projection_section = False
    component_row = re.compile(
        rf"^\s*(?P<label>.*?)\s+(?P<leader>[.-]+)\s+"
        rf"(?P<values>{FLOAT}(?:\s+{FLOAT})*)\s*$"
    )

    def finish_sector(energy: float, line_number: int) -> None:
        nonlocal current_components
        if not current_components:
            raise OracleError(
                f"{path}:{line_number}: projected sector {current_sector} has no component rows"
            )
        if any(table["sector"] == current_sector for table in component_tables):
            raise OracleError(
                f"{path}:{line_number}: duplicate projected sector {current_sector}"
            )
        component_tables.append(
            {"sector": current_sector, "components": current_components}
        )
        projected_energies.append({"sector": current_sector, "energy": energy})
        current_components = []

    for line_number, line in enumerate(text.splitlines(), start=1):
        if "Symmetry-projected energies" in line:
            projection_section = True
            continue
        if not projection_section:
            continue
        if "System clock times" in line:
            break
        sector = re.search(r"\|\s*J\s*=\s*(\d+)\s*\|", line)
        if sector:
            if current_components:
                raise OracleError(
                    f"{path}:{line_number}: projected sector {current_sector} is missing its total energy"
                )
            current_sector = f"J={int(sector.group(1))}"
            continue
        row = component_row.match(line)
        if row:
            values = [_as_float(value) for value in row.group("values").split()]
            label = row.group("label").strip()
            if label == "Projected Energy":
                if len(values) != 1:
                    raise OracleError(
                        f"{path}:{line_number}: projected total must contain one value"
                    )
                finish_sector(values[0], line_number)
            else:
                current_components.append({"label": label, "values": values})
            continue
        if re.search(FLOAT, line):
            raise OracleError(
                f"{path}:{line_number}: malformed projection component row"
            )

    if current_components:
        raise OracleError(
            f"{path}: projected sector {current_sector} is missing its total energy"
        )

    if not amp_on and not pnp_on:
        raise OracleError(f"{path}: projection artifact has no active projection mode")
    if amp_on and (not rotational_mesh or not angular_content):
        raise OracleError(f"{path}: incomplete AMP mesh/content")
    if pnp_on and (not gauge_mesh or not particle_content):
        raise OracleError(f"{path}: incomplete PNP mesh/content")
    if not projected_energies:
        raise OracleError(f"{path}: missing projected energies")
    if len(component_tables) != len(projected_energies):
        raise OracleError(f"{path}: projected component/energy sector count mismatch")
    return {
        "amp_on": amp_on,
        "pnp_on": pnp_on,
        "parity_enforced": parity_raw == "T",
        "functional": functional,
        "counts": counts,
        "rotational_mesh": rotational_mesh,
        "gauge_mesh": gauge_mesh,
        "angular_content": angular_content,
        "particle_content": particle_content,
        "component_tables": component_tables,
        "projected_energies": projected_energies,
    }


def parse_density(path: Path) -> dict[str, Any]:
    rows: list[list[float]] = []
    columns: int | None = None
    for line_number, line in enumerate(path.read_text(errors="replace").splitlines(), start=1):
        stripped = line.strip()
        if not stripped:
            continue
        values, valid = _numeric_values(stripped.split())
        if not valid or len(values) != len(stripped.split()):
            raise OracleError(f"{path}:{line_number}: non-numeric density row")
        if columns is None:
            columns = len(values)
        if not values or len(values) != columns:
            raise OracleError(f"{path}:{line_number}: inconsistent density shape")
        rows.append(values)
    if not rows or columns is None:
        raise OracleError(f"{path}: empty density artifact")
    return {"row_count": len(rows), "column_count": columns, "values": rows}


def parse_collective_fission(path: Path) -> dict[str, Any]:
    text = path.read_text(errors="replace")
    collective_on = _on_off(r"^\s*Collective inertia is .*?:\s*(ON|OFF)\s*$", text)
    fission_on = _on_off(r"^\s*Fission fragments are .*?:\s*(ON|OFF)\s*$", text)
    zpe: dict[str, list[float]] = {}
    for label in ("ATDHFB", "GCM"):
        values = _last_groups(
            rf"^\s*ZPE \({label}\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$",
            text,
        )
        zpe[label] = [_as_float(value) for value in values]

    inertia: dict[str, dict[str, Any]] = {}
    for match in re.finditer(
        rf"^\s*(M_\d\d)\s+({FLOAT})\s+({FLOAT})\s+(\S.*?)\s*$", text, re.MULTILINE
    ):
        inertia[match[1]] = {
            "values": [_as_float(match[2]), _as_float(match[3])],
            "units": " ".join(match[4].split()),
        }
    metric: dict[str, dict[str, Any]] = {}
    for match in re.finditer(
        rf"^\s*(G_\d\d)\s+({FLOAT})\s+(\S.*?)\s*$", text, re.MULTILINE
    ):
        metric[match[1]] = {
            "value": _as_float(match[2]),
            "units": " ".join(match[3].split()),
        }

    fragment_patterns = {
        "gaussian_neck": r"^\s*Gaussian neck\s+\.{2,}\s+",
        "centers_of_mass": r"^\s*Centers of mass\s+\.{2,}\s+",
        "charge_z": r"^\s*Charge Z\s+\.{2,}\s+",
        "mass_a": r"^\s*Mass A\s+\.{2,}\s+",
        "q10": r"^\s*q10 \[b\^1/2\]\s+\.{2,}\s+",
        "q20": r"^\s*q20 \[b\]\s+\.{2,}\s+",
        "q30": r"^\s*q30 \[b\^3/2\]\s+\.{2,}\s+",
        "q40": r"^\s*q40 \[b\^2\]\s+\.{2,}\s+",
        "q50": r"^\s*q50 \[b\^5/2\]\s+\.{2,}\s+",
        "q60": r"^\s*q60 \[b\^3\]\s+\.{2,}\s+",
        "q70": r"^\s*q70 \[b\^7/2\]\s+\.{2,}\s+",
        "q80": r"^\s*q80 \[b\^4\]\s+\.{2,}\s+",
        "jx2_rho": r"^\s*<Jx\^2> from rho\s+\.{2,}\s+",
        "jx2_kappa": r"^\s*<Jx\^2> from kappa\s+\.{2,}\s+",
        "j2": r"^\s*<J\^2>=2\*<Jx\^2>\s+\.{2,}\s+",
    }
    fragments: dict[str, list[float]] = {}
    for key, prefix in fragment_patterns.items():
        values = _last_groups(prefix + rf"({FLOAT})\s+({FLOAT})\s*$", text)
        fragments[key] = [_as_float(value) for value in values]
    if not collective_on or not fission_on or not inertia or not metric:
        raise OracleError(f"{path}: incomplete collective/fission output")
    return {
        "collective_inertia_on": collective_on,
        "fission_fragments_on": fission_on,
        "zpe": zpe,
        "inertia": inertia,
        "metric": metric,
        "fragments": fragments,
    }


def parse_qp_canonical_tables(path: Path) -> dict[str, Any]:
    """Parse the complete neutron/proton QP and canonical table contract."""
    species_names = ("neutrons", "protons")

    def empty_qp() -> dict[str, Any]:
        return {
            "present": False,
            "marker_order": [],
            "fermi_energy_alast": None,
            "active_count": None,
            "total_count": None,
            "cutoff": None,
            "particle_number": None,
            "rows": [],
        }

    def empty_canonical() -> dict[str, Any]:
        return {
            "present": False,
            "marker_order": [],
            "fermi_energy": None,
            "average_gap": None,
            "sum_energy_v2": None,
            "rows": [],
        }

    def empty_payload() -> dict[str, Any]:
        return {
            "present": False,
            "section_order": [],
            "species": {
                species: {
                    "quasiparticle": empty_qp(),
                    "canonical": empty_canonical(),
                }
                for species in species_names
            },
        }

    payload = empty_payload()
    payload["generation_count"] = 0
    payload["generations"] = []
    lines = path.read_text(errors="replace").splitlines()
    heading_pattern = re.compile(
        r"^\s*#(quasiparticle energies|canonical s\.p\. energies)\s+"
        r"(neutrons|protons)\s*$",
        re.IGNORECASE,
    )
    headings = [
        (line_number, match.groups())
        for line_number, line in enumerate(lines, start=1)
        if (match := heading_pattern.match(line))
    ]
    if not headings:
        return payload

    expected_section_order = [
        ("quasiparticle", "neutrons"),
        ("canonical", "neutrons"),
        ("quasiparticle", "protons"),
        ("canonical", "protons"),
    ]
    if len(headings) % len(expected_section_order) != 0:
        raise OracleError(
            f"{path}: QP/canonical heading count {len(headings)} does not form quartets"
        )
    generations: list[dict[str, Any]] = []
    heading_generation: dict[int, int] = {}
    for offset in range(0, len(headings), len(expected_section_order)):
        heading_chunk = headings[offset : offset + len(expected_section_order)]
        actual_sections: list[tuple[str, str]] = []
        for line_number, (raw_kind, raw_species) in heading_chunk:
            kind = (
                "quasiparticle"
                if raw_kind.lower().startswith("quasi")
                else "canonical"
            )
            actual_sections.append((kind, raw_species.lower()))
            heading_generation[line_number] = len(generations)
        if actual_sections != expected_section_order:
            raise OracleError(
                f"{path}: QP/canonical generation {len(generations)} section order "
                f"{actual_sections} does not match {expected_section_order}"
            )
        generation = empty_payload()
        generation["generation_index"] = len(generations)
        generation["heading_line"] = heading_chunk[0][0]
        generation["section_order"] = [
            {"section": kind, "species": species}
            for kind, species in actual_sections
        ]
        generations.append(generation)

    qp_row_pattern = re.compile(
        rf"^\s*(\d+)\s+(\d+)\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+"
        rf"({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+"
        r"(\d+)\s*([+-])\s*\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*$"
    )
    canonical_row_pattern = re.compile(
        rf"^\s*(\d+)\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+"
        rf"({FLOAT})\s+({FLOAT})\s+"
        r"(\d+)\s*([+-])\s*\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*$"
    )
    qp_fermi_pattern = re.compile(rf"^\s*fermi energy alast=\s*({FLOAT})\s*$", re.I)
    canonical_fermi_pattern = re.compile(rf"^\s*fermi energy=\s*({FLOAT})\s*$", re.I)
    average_gap_pattern = re.compile(rf"^\s*average cdelt=\s*({FLOAT})\s*$", re.I)
    qp_count_pattern = re.compile(
        r"^\s*#all active are\s+(\d+)\s+q\.p\. states out of\s+(\d+)\s*$",
        re.I,
    )
    cutoff_pattern = re.compile(
        rf"^\s*#since the cut off is pwi=\s*({FLOAT})\s*$", re.I
    )
    particle_pattern = re.compile(
        rf"^\s*#check: number of (neutrons|protons)\s*=\s*({FLOAT})\s*$",
        re.I,
    )
    canonical_sum_pattern = re.compile(
        rf"^\s*Sum canonical e_v\*V\^2_k=\s*({FLOAT})\s*$", re.I
    )

    current_kind: str | None = None
    current_species: str | None = None
    current_payload: dict[str, Any] | None = None
    qp_state_by_block: dict[int, int] = {}
    for line_number, line in enumerate(lines, start=1):
        heading = heading_pattern.match(line)
        if heading:
            raw_kind, raw_species = heading.groups()
            current_kind = (
                "quasiparticle" if raw_kind.lower().startswith("quasi") else "canonical"
            )
            current_species = raw_species.lower()
            current_payload = generations[heading_generation[line_number]]
            section = current_payload["species"][current_species][current_kind]
            section["present"] = True
            section["marker_order"].append("heading")
            qp_state_by_block = {}
            continue
        if current_kind is None or current_species is None or current_payload is None:
            continue

        section = current_payload["species"][current_species][current_kind]
        if current_kind == "quasiparticle":
            if match := qp_fermi_pattern.match(line):
                if section["fermi_energy_alast"] is not None:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate QP Fermi energy"
                    )
                section["fermi_energy_alast"] = _as_float(match[1])
                section["marker_order"].append("fermi_energy_alast")
                continue
            if match := qp_count_pattern.match(line):
                if section["active_count"] is not None:
                    raise OracleError(f"{path}:{line_number}: duplicate QP count")
                section["active_count"] = int(match[1])
                section["total_count"] = int(match[2])
                section["marker_order"].append("active_count")
                continue
            if match := cutoff_pattern.match(line):
                if section["cutoff"] is not None:
                    raise OracleError(f"{path}:{line_number}: duplicate QP cutoff")
                section["cutoff"] = _as_float(match[1])
                section["marker_order"].append("cutoff")
                continue
            if match := particle_pattern.match(line):
                if match[1].lower() != current_species:
                    raise OracleError(
                        f"{path}:{line_number}: particle-count species does not "
                        f"match {current_species} QP section"
                    )
                if section["particle_number"] is not None:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate QP particle number"
                    )
                section["particle_number"] = _as_float(match[2])
                section["marker_order"].append("particle_number")
                current_kind = None
                current_species = None
                continue
            if match := qp_row_pattern.match(line):
                index = int(match[1])
                if index != len(section["rows"]) + 1:
                    raise OracleError(
                        f"{path}:{line_number}: QP row index {index} is not the "
                        f"expected {len(section['rows']) + 1}"
                    )
                if not section["rows"]:
                    section["marker_order"].append("rows")
                block = int(match[2])
                state_within_block = qp_state_by_block.get(block, 0) + 1
                qp_state_by_block[block] = state_within_block
                numeric = [_as_float(value) for value in match.groups()[2:9]]
                section["rows"].append(
                    {
                        "species": current_species,
                        "section": current_kind,
                        "row_index": len(section["rows"]),
                        "labels": {
                            "index": index,
                            "block": block,
                            "state_within_block": state_within_block,
                            "two_omega": int(match[10]),
                            "parity": match[11],
                            "nn": int(match[12]),
                            "nz": int(match[13]),
                            "nl": int(match[14]),
                        },
                        "values": {
                            "qp_energy": numeric[0],
                            "reference_sp_energy": numeric[1],
                            "weighted_energy": numeric[2],
                            "decay": numeric[3],
                            "occupation": numeric[4],
                            "gap": numeric[5],
                            "overlap": numeric[6],
                        },
                    }
                )
                continue
        else:
            if match := canonical_fermi_pattern.match(line):
                if section["fermi_energy"] is not None:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate canonical Fermi energy"
                    )
                section["fermi_energy"] = _as_float(match[1])
                section["marker_order"].append("fermi_energy")
                continue
            if match := average_gap_pattern.match(line):
                if section["average_gap"] is not None:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate canonical average gap"
                    )
                section["average_gap"] = _as_float(match[1])
                section["marker_order"].append("average_gap")
                continue
            if match := canonical_sum_pattern.match(line):
                if section["sum_energy_v2"] is not None:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate canonical energy sum"
                    )
                section["sum_energy_v2"] = _as_float(match[1])
                section["marker_order"].append("sum_energy_v2")
                current_kind = None
                current_species = None
                continue
            if match := canonical_row_pattern.match(line):
                index = int(match[1])
                if (
                    section["rows"]
                    and index <= section["rows"][-1]["labels"]["index"]
                ):
                    raise OracleError(
                        f"{path}:{line_number}: canonical row index {index} is not "
                        "strictly increasing"
                    )
                if not section["rows"]:
                    section["marker_order"].append("rows")
                numeric = [_as_float(value) for value in match.groups()[1:7]]
                section["rows"].append(
                    {
                        "species": current_species,
                        "section": current_kind,
                        "row_index": len(section["rows"]),
                        "labels": {
                            "index": index,
                            "two_omega": int(match[8]),
                            "parity": match[9],
                            "nn": int(match[10]),
                            "nz": int(match[11]),
                            "nl": int(match[12]),
                        },
                        "values": {
                            "canonical_qp_energy": numeric[0],
                            "canonical_sp_energy": numeric[1],
                            "v2": numeric[2],
                            "uv": numeric[3],
                            "gap": numeric[4],
                            "overlap": numeric[5],
                        },
                    }
                )
                continue

        if re.match(r"^\s*\d+\s+", line):
            raise OracleError(
                f"{path}:{line_number}: malformed numeric row in "
                f"{current_species} {current_kind} section"
            )

    required_metadata = {
        "quasiparticle": (
            "fermi_energy_alast",
            "active_count",
            "total_count",
            "cutoff",
            "particle_number",
        ),
        "canonical": ("fermi_energy", "average_gap", "sum_energy_v2"),
    }
    required_marker_order = {
        "quasiparticle": [
            "heading",
            "fermi_energy_alast",
            "rows",
            "active_count",
            "cutoff",
            "particle_number",
        ],
        "canonical": [
            "heading",
            "fermi_energy",
            "average_gap",
            "rows",
            "sum_energy_v2",
        ],
    }
    for generation in generations:
        for species in species_names:
            for kind in ("quasiparticle", "canonical"):
                section = generation["species"][species][kind]
                missing = [
                    key for key in required_metadata[kind] if section[key] is None
                ]
                if missing or not section["rows"]:
                    raise OracleError(
                        f"{path}: incomplete generation "
                        f"{generation['generation_index']} {species} {kind} table; "
                        f"missing={missing}, rows={len(section['rows'])}"
                    )
                if section["marker_order"] != required_marker_order[kind]:
                    raise OracleError(
                        f"{path}: generation {generation['generation_index']} "
                        f"{species} {kind} marker order {section['marker_order']} "
                        f"does not match {required_marker_order[kind]}"
                    )
                if kind == "quasiparticle" and section["active_count"] != len(
                    section["rows"]
                ):
                    raise OracleError(
                        f"{path}: generation {generation['generation_index']} "
                        f"{species} QP active count {section['active_count']} "
                        f"does not match parsed rows {len(section['rows'])}"
                    )
        generation["present"] = True

    # Preserve the established single-generation API at the top level while
    # publishing every ordered quartet for blocking and HO/THO workflows.
    payload = dict(generations[-1])
    payload["generation_count"] = len(generations)
    payload["generations"] = generations
    return payload


def parse_pairing_regularization_diagnostic(path: Path) -> dict[str, Any]:
    """Parse the ordered run header and final regularized HFB result section."""
    lines = path.read_text(errors="replace").splitlines()
    marker_patterns: list[tuple[str, re.Pattern[str]]] = [
        (
            "pairing_cutoff_header",
            re.compile(
                rf"^\s*Pairing cutoff energy .*?:\s*({FLOAT})\s*MeV\s*$"
            ),
        ),
        (
            "regularization_status_header",
            re.compile(
                r"^\s*Pairing regularization is .*?:\s*(ON|OFF)\s*$",
                re.IGNORECASE,
            ),
        ),
        (
            "unprojected_results",
            re.compile(r"^\s*NB! From expect \(UNPROJECTED RESULTS\)\s*$"),
        ),
        (
            "pairing_couplings",
            re.compile(
                rf"^\s*pairing: CpV0,CpV1,\.\.\.\s+({FLOAT})\s+({FLOAT})\s+"
                rf"({FLOAT})\s+({FLOAT})\s*$"
            ),
        ),
        ("functional", re.compile(r"^\s*forces:\s*(\S+)\s*$")),
        (
            "requested_particle_numbers",
            re.compile(
                rf"^\s*Requested part\.numbs\.\s+({FLOAT})\s+({FLOAT})\s+"
                rf"({FLOAT})\s*$"
            ),
        ),
        (
            "unprojected_particle_numbers",
            re.compile(
                rf"^\s*UnPj\(av\)\s+part\.numbs\s+\.\s+({FLOAT})\s+"
                rf"({FLOAT})\s+({FLOAT})\s*$"
            ),
        ),
        (
            "basis_lengths",
            re.compile(
                rf"^\s*b0, bz, bp\s+\.+\s+({FLOAT})\s+({FLOAT})\s+"
                rf"({FLOAT})\s*$"
            ),
        ),
        (
            "lambda_ala",
            re.compile(
                rf"^\s*lambda \(ala\)\s+\.+\s+({FLOAT})\s+({FLOAT})\s*$"
            ),
        ),
        (
            "lambda_alast",
            re.compile(
                rf"^\s*Lambda \(alast\)\s+\.+\s+({FLOAT})\s+({FLOAT})\s*$"
            ),
        ),
        (
            "delta_and_window",
            re.compile(
                rf"^\s*delta\(n,p\), pwi\s+\.+\s+({FLOAT})\s+({FLOAT})\s+"
                rf"({FLOAT})\s*$"
            ),
        ),
        (
            "pairing_energy",
            re.compile(
                rf"^\s*pairing energy\s+\.+\s+({FLOAT})\s+({FLOAT})\s+"
                rf"({FLOAT})\s*$"
            ),
        ),
        (
            "total_energy",
            re.compile(
                rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\.+\s*({FLOAT})\s*$"
            ),
        ),
    ]
    occurrences: dict[str, tuple[int, tuple[str, ...]]] = {}
    for marker, pattern in marker_patterns:
        matches = [
            (line_number, match.groups())
            for line_number, line in enumerate(lines, start=1)
            if (match := pattern.match(line))
        ]
        if len(matches) != 1:
            raise OracleError(
                f"{path}: pairing-regularization marker {marker!r} occurs "
                f"{len(matches)} times; expected exactly once"
            )
        occurrences[marker] = matches[0]

    expected_order = [marker for marker, _ in marker_patterns]
    actual_order = [
        marker
        for marker, _ in sorted(
            occurrences.items(), key=lambda item: item[1][0]
        )
    ]
    if actual_order != expected_order:
        raise OracleError(
            f"{path}: pairing-regularization section order {actual_order} does "
            f"not match {expected_order}"
        )

    def numeric(marker: str) -> list[float]:
        return [_as_float(value) for value in occurrences[marker][1]]

    active = occurrences["regularization_status_header"][1][0].upper() == "ON"
    if not active:
        raise OracleError(f"{path}: pairing regularization is not active")
    cutoff = numeric("pairing_cutoff_header")[0]
    requested = numeric("requested_particle_numbers")
    unprojected = numeric("unprojected_particle_numbers")
    delta_and_window = numeric("delta_and_window")
    pairing_energy = numeric("pairing_energy")
    consistency = {
        "cutoff_matches_window": abs(cutoff - delta_and_window[2]) <= 5.0e-6,
        "requested_matches_unprojected": all(
            abs(left - right) <= 5.0e-6
            for left, right in zip(requested, unprojected)
        ),
        "requested_total_is_sum": (
            abs(requested[0] + requested[1] - requested[2]) <= 5.0e-6
        ),
        "pairing_total_is_sum": (
            abs(pairing_energy[0] + pairing_energy[1] - pairing_energy[2])
            <= 5.0e-6
        ),
    }
    failed_consistency = [
        key for key, passed in consistency.items() if not passed
    ]
    if failed_consistency:
        raise OracleError(
            f"{path}: inconsistent pairing-regularization diagnostic: "
            f"{failed_consistency}"
        )
    return {
        "active": active,
        "section_order": actual_order,
        "functional": occurrences["functional"][1][0],
        "cutoff_header": cutoff,
        "couplings": numeric("pairing_couplings"),
        "requested_particle_numbers": requested,
        "unprojected_particle_numbers": unprojected,
        "basis_lengths": numeric("basis_lengths"),
        "lambda_ala": numeric("lambda_ala"),
        "lambda_alast": numeric("lambda_alast"),
        "delta_and_window": delta_and_window,
        "pairing_energy": pairing_energy,
        "total_energy": numeric("total_energy")[0],
        "consistency": consistency,
    }


def parse_pairing_regularization(path: Path) -> dict[str, Any]:
    text = path.read_text(errors="replace")
    active = _on_off(r"^\s*Pairing regularization is .*?:\s*(ON|OFF)\s*$", text)
    couplings = _last_groups(
        rf"^\s*pairing: CpV0,CpV1,\.\.\.\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    delta = _last_groups(
        rf"^\s*delta\(n,p\), pwi\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    pairing = _last_groups(
        rf"^\s*pairing energy\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    ala = _last_groups(
        rf"^\s*lambda \(ala\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$", text
    )
    alast = _last_groups(
        rf"^\s*Lambda \(alast\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    if not active:
        raise OracleError(f"{path}: pairing regularization contract is not active")
    return {
        "active": active,
        "couplings": [_as_float(value) for value in couplings],
        "ala": [_as_float(value) for value in ala],
        "alast": [_as_float(value) for value in alast],
        "delta_and_window": [_as_float(value) for value in delta],
        "pairing_energy": [_as_float(value) for value in pairing],
        "qp_canonical_tables": parse_qp_canonical_tables(path),
    }


def parse_lipkin_nogami_feedback(path: Path) -> list[dict[str, Any]]:
    """Parse ordered, printed-precision LN feedback with its producer row."""
    feedback_pattern = re.compile(
        rf"^\s*f:\s*ala2\(n,p\)=\s*({FLOAT})\s+({FLOAT})\s+"
        rf"#eln\(n,p,t\)=\s*({FLOAT})\s+({FLOAT})\s+({FLOAT})\s+"
        rf"#del\+ala2=\s*({FLOAT})\s+({FLOAT})\s*$",
        re.IGNORECASE,
    )
    row_pattern = re.compile(r"^\s*(\d+)([A-Z])\b")
    current_stage = "unspecified"
    current_phase: str | None = None
    current_phase_index = -1
    current_row: str | None = None
    current_phase_row_index = -1
    phase_terminated = False
    records: list[dict[str, Any]] = []
    published_rows: set[tuple[int, int]] = set()

    for line_number, line in enumerate(
        path.read_text(errors="replace").splitlines(), start=1
    ):
        if re.search(r"###\s*INITIAL STAGE", line, re.IGNORECASE):
            current_stage = "initial"
            current_phase = None
            current_row = None
            current_phase_row_index = -1
            continue
        if re.search(r"###\s*REGULAR STAGE", line, re.IGNORECASE):
            current_stage = "regular"
            current_phase = None
            current_row = None
            current_phase_row_index = -1
            continue
        if re.search(r"\|HFB\+HO>", line, re.IGNORECASE):
            current_phase_index += 1
            current_phase = {
                "initial": "hfb_ln_kickoff",
                "regular": "hfb_ln_regular",
            }.get(current_stage, "hfb_ho")
            current_row = None
            current_phase_row_index = -1
            phase_terminated = False
            continue

        row_match = row_pattern.match(line)
        if row_match:
            current_row = f"{int(row_match[1])}{row_match[2]}"
            current_phase_row_index += 1
            continue
        if re.search(
            r"\*\s+(?:iteration converged|iterations limit interrupt)",
            line,
            re.IGNORECASE,
        ):
            phase_terminated = True
            continue

        feedback_match = feedback_pattern.match(line)
        if feedback_match:
            if current_phase is None or current_row is None:
                raise OracleError(
                    f"{path}:{line_number}: LN feedback has no associated phase/row"
                )
            publication_key = (current_phase_index, current_phase_row_index)
            if publication_key in published_rows:
                raise OracleError(
                    f"{path}:{line_number}: duplicate LN feedback for "
                    f"{current_phase} row index {current_phase_row_index}"
                )
            published_rows.add(publication_key)
            values = [_as_float(value) for value in feedback_match.groups()]
            records.append(
                {
                    "sequence": len(records),
                    "phase_index": current_phase_index,
                    "phase": current_phase,
                    "phase_row_index": current_phase_row_index,
                    "row_label": current_row,
                    "role": "final_expect" if phase_terminated else "iteration",
                    "lambda2": values[0:2],
                    "energies": values[2:5],
                    "delta_plus_lambda2": values[5:7],
                }
            )
        elif "f: ala2(n,p)=" in line.lower():
            raise OracleError(f"{path}:{line_number}: malformed LN feedback row")
    if not records:
        raise OracleError(f"{path}: no per-iteration LN feedback rows")
    return records


def parse_lipkin_nogami(path: Path) -> dict[str, Any]:
    text = path.read_text(errors="replace")
    active = _on_off(r"^\s*Lipkin-Nogami procedure is .*?:\s*(ON|OFF)\s*$", text)
    lambda2 = _last_groups(
        rf"^\s*LN lambda_2 .*?\s+({FLOAT})\s+({FLOAT})\s*$", text
    )
    energies = _last_groups(
        rf"^\s*LN energies\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    delta_plus = _last_groups(
        rf"^\s*delta\(n,p\)\+ala2\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    geff = _last_groups(
        rf"^\s*Geff\(n,p\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$", text
    )
    qp_total = _last_groups(
        rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\.{{2,}}\s*({FLOAT})\s*$", text
    )
    corrected_total = _last_groups(
        rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\+\s*LN\s+({FLOAT})\s*$", text
    )
    couplings = _last_groups(
        rf"^\s*pairing: CpV0,CpV1,\.\.\.\s+({FLOAT})\s+({FLOAT})\s+"
        rf"({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    ala = _last_groups(
        rf"^\s*lambda \(ala\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$", text
    )
    alast = _last_groups(
        rf"^\s*Lambda \(alast\)\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s*$",
        text,
    )
    delta = _last_groups(
        rf"^\s*delta\(n,p\), pwi\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+"
        rf"({FLOAT})\s*$",
        text,
    )
    pairing = _last_groups(
        rf"^\s*pairing energy\s+\.{{2,}}\s+({FLOAT})\s+({FLOAT})\s+"
        rf"({FLOAT})\s*$",
        text,
    )
    if "With Lipkin-Nogami Corrections" not in text:
        raise OracleError(f"{path}: missing LN-corrected observable block")
    corrected_tail = text.rsplit("With Lipkin-Nogami Corrections", 1)[1]
    corrected_patterns = {
        "rms_radius": (r"^\s*rms-radius\s+\.{2,}\s+", 3),
        "charge_radius_r0": (r"^\s*charge-radius, r0\s+\.{2,}\s+", 2),
        "deformation_beta": (r"^\s*deformation beta\s+\.{2,}\s+", 3),
        "quadrupole": (r"^\s*quadrupole moment\[b\]\s+", 3),
        "hexadecapole": (r"^\s*hexadecapole moment\s+\.\s+", 3),
    }
    corrected_observables: dict[str, list[float]] = {}
    for key, (prefix, count) in corrected_patterns.items():
        groups = "\\s+".join(f"({FLOAT})" for _ in range(count))
        values = _last_groups(prefix + groups + r"\s*$", corrected_tail)
        corrected_observables[key] = [_as_float(value) for value in values]
    if not active:
        raise OracleError(f"{path}: Lipkin-Nogami contract is not active")
    return {
        "active": active,
        "couplings": [_as_float(value) for value in couplings],
        "ala": [_as_float(value) for value in ala],
        "alast": [_as_float(value) for value in alast],
        "delta_and_window": [_as_float(value) for value in delta],
        "pairing_energy": [_as_float(value) for value in pairing],
        "lambda2": [_as_float(value) for value in lambda2],
        "energies": [_as_float(value) for value in energies],
        "delta_plus_lambda2": [_as_float(value) for value in delta_plus],
        "geff": [_as_float(value) for value in geff],
        "qp_total_energy": _as_float(qp_total[0]),
        "corrected_total_energy": _as_float(corrected_total[0]),
        "corrected_observables": corrected_observables,
        "iteration_feedback": parse_lipkin_nogami_feedback(path),
        "qp_canonical_tables": parse_qp_canonical_tables(path),
    }


ARTIFACT_PARSERS: dict[str, Callable[[Path], dict[str, Any]]] = {
    "projection": parse_projection,
    "density": parse_density,
    "collective_fission": parse_collective_fission,
    "pairing_regularization": parse_pairing_regularization,
    "lipkin_nogami": parse_lipkin_nogami,
}


def compare_payload(
    reference: Any,
    current: Any,
    *,
    abs_tol: float = DEFAULT_EMBEDDED_ARTIFACT_TOL,
) -> dict[str, Any]:
    mismatches: list[str] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0

    def visit(lhs: Any, rhs: Any, location: str) -> None:
        nonlocal max_abs_diff, compared_numeric_values
        if isinstance(lhs, bool) or isinstance(rhs, bool):
            if type(lhs) is not type(rhs) or lhs != rhs:
                mismatches.append(f"{location}: {lhs!r} != {rhs!r}")
            return
        if isinstance(lhs, float) or isinstance(rhs, float):
            try:
                lhs_float = float(lhs)
                rhs_float = float(rhs)
            except (TypeError, ValueError):
                mismatches.append(f"{location}: incompatible numeric values")
                return
            compared_numeric_values += 1
            if not math.isfinite(lhs_float) or not math.isfinite(rhs_float):
                mismatches.append(f"{location}: non-finite value")
                return
            difference = abs(lhs_float - rhs_float)
            max_abs_diff = max(max_abs_diff, difference)
            if difference > abs_tol:
                mismatches.append(
                    f"{location}: abs_diff={difference:.6e} exceeds {abs_tol:.6e}"
                )
            return
        if isinstance(lhs, dict) and isinstance(rhs, dict):
            lhs_keys = set(lhs)
            rhs_keys = set(rhs)
            if lhs_keys != rhs_keys:
                missing = sorted(lhs_keys - rhs_keys)
                extra = sorted(rhs_keys - lhs_keys)
                mismatches.append(f"{location}: keys missing={missing} extra={extra}")
            for key in sorted(lhs_keys & rhs_keys):
                visit(lhs[key], rhs[key], f"{location}.{key}")
            return
        if isinstance(lhs, (list, tuple)) and isinstance(rhs, (list, tuple)):
            if len(lhs) != len(rhs):
                mismatches.append(f"{location}: length {len(lhs)} != {len(rhs)}")
            for index, (left_value, right_value) in enumerate(zip(lhs, rhs)):
                visit(left_value, right_value, f"{location}[{index}]")
            return
        if type(lhs) is not type(rhs) or lhs != rhs:
            mismatches.append(f"{location}: {lhs!r} != {rhs!r}")

    visit(reference, current, "root")
    return {
        "passed": not mismatches,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
    }


def _compare_payload_with_tolerance_selector(
    reference: Any,
    current: Any,
    tolerance_for_location: Callable[[str], float],
) -> dict[str, Any]:
    """Compare one pinned payload while selecting tolerances by full field path."""
    mismatches: list[str] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0

    def visit(lhs: Any, rhs: Any, location: str) -> None:
        nonlocal max_abs_diff, compared_numeric_values
        if isinstance(lhs, bool) or isinstance(rhs, bool):
            if type(lhs) is not type(rhs) or lhs != rhs:
                mismatches.append(f"{location}: {lhs!r} != {rhs!r}")
            return
        if isinstance(lhs, float) or isinstance(rhs, float):
            try:
                lhs_float = float(lhs)
                rhs_float = float(rhs)
            except (TypeError, ValueError):
                mismatches.append(f"{location}: incompatible numeric values")
                return
            compared_numeric_values += 1
            if not math.isfinite(lhs_float) or not math.isfinite(rhs_float):
                mismatches.append(f"{location}: non-finite value")
                return
            difference = abs(lhs_float - rhs_float)
            max_abs_diff = max(max_abs_diff, difference)
            tolerance = tolerance_for_location(location)
            if difference > tolerance:
                mismatches.append(
                    f"{location}: abs_diff={difference:.6e} exceeds "
                    f"{tolerance:.6e}"
                )
            return
        if isinstance(lhs, dict) and isinstance(rhs, dict):
            lhs_keys = set(lhs)
            rhs_keys = set(rhs)
            if lhs_keys != rhs_keys:
                mismatches.append(
                    f"{location}: keys missing={sorted(lhs_keys - rhs_keys)} "
                    f"extra={sorted(rhs_keys - lhs_keys)}"
                )
            for key in sorted(lhs_keys & rhs_keys, key=str):
                visit(lhs[key], rhs[key], f"{location}.{key}")
            return
        if isinstance(lhs, (list, tuple)) and isinstance(rhs, (list, tuple)):
            if len(lhs) != len(rhs):
                mismatches.append(f"{location}: length {len(lhs)} != {len(rhs)}")
            for index, (left_value, right_value) in enumerate(zip(lhs, rhs)):
                visit(left_value, right_value, f"{location}[{index}]")
            return
        if type(lhs) is not type(rhs) or lhs != rhs:
            mismatches.append(f"{location}: {lhs!r} != {rhs!r}")

    visit(reference, current, "root")
    return {
        "passed": not mismatches,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
    }


def compare_candidate_tables_by_physical_identity(
    reference: list[dict[str, Any]],
    current: list[dict[str, Any]],
    *,
    abs_tol: float,
) -> dict[str, Any]:
    """Compare candidates by physical identity, excluding diagnostic rank."""

    def semantic_view(tables: list[dict[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for table in tables:
            species = str(table["species"])
            if species in result:
                raise OracleError(f"duplicate blocking-candidate species {species}")
            rows: dict[tuple[str, int, int, int], dict[str, Any]] = {}
            for row in table["rows"]:
                identity = (
                    species,
                    int(row["block"]),
                    int(row["state"]),
                    int(row["global_index"]),
                )
                if identity in rows:
                    raise OracleError(
                        f"duplicate blocking-candidate physical identity {identity}"
                    )
                rows[identity] = {
                    key: value
                    for key, value in row.items()
                    if key
                    not in {
                        "candidate_index",
                        "block",
                        "state",
                        "global_index",
                    }
                }
            result[species] = {
                "eqpmin": table["eqpmin"],
                "pwiblo": table["pwiblo"],
                "rows": rows,
            }
        return result

    try:
        comparison = compare_payload(
            semantic_view(reference), semantic_view(current), abs_tol=abs_tol
        )
    except (KeyError, TypeError, ValueError, OracleError) as exc:
        comparison = {
            "passed": False,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }
    comparison.update(
        {
            "numeric_tolerance": abs_tol,
            "identity": ["species", "block", "state", "global_index"],
            "ignored_field": "candidate_index",
        }
    )
    return comparison


def compare_run000016_archive_pass2_candidate_tables(
    reference: list[dict[str, Any]],
    current: list[dict[str, Any]],
) -> dict[str, Any]:
    """Apply the pinned pass-2 physical-candidate comparison policy."""
    comparison = compare_candidate_tables_by_physical_identity(
        reference,
        current,
        abs_tol=float(
            RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["default_numeric_tolerance"]
        ),
    )
    comparison["identity"] = list(
        RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["candidate_identity"]
    )
    return comparison


def compare_run000016_archive_pass2_qp_tables(
    reference: dict[str, Any],
    current: dict[str, Any],
) -> dict[str, Any]:
    """Apply the closed run-16 archive QP/canonical comparison policy."""
    profile_tolerances = RUN000016_ARCHIVE_PASS2_PROFILE_SPEC[
        "field_numeric_tolerances"
    ]
    assert isinstance(profile_tolerances, dict)
    default_tol = float(
        RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["default_numeric_tolerance"]
    )
    canonical_energy_tol = float(profile_tolerances["canonical_fine_energy"])
    weighted_sum_tol = float(profile_tolerances["energy_weighted_sum"])
    coarse_tol = float(profile_tolerances["printed_4dp_gap_overlap"])
    mismatches: list[str] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0
    ignored_dominant_ho_label_differences = 0

    def mismatch(message: str) -> None:
        mismatches.append(message)

    def exact(location: str, lhs: Any, rhs: Any) -> None:
        if type(lhs) is not type(rhs) or lhs != rhs:
            mismatch(f"{location}: {lhs!r} != {rhs!r}")

    def numeric(location: str, lhs: Any, rhs: Any, tolerance: float) -> None:
        nonlocal max_abs_diff, compared_numeric_values
        try:
            left = float(lhs)
            right = float(rhs)
        except (TypeError, ValueError):
            mismatch(f"{location}: incompatible numeric values")
            return
        compared_numeric_values += 1
        if not math.isfinite(left) or not math.isfinite(right):
            mismatch(f"{location}: non-finite value")
            return
        difference = abs(left - right)
        max_abs_diff = max(max_abs_diff, difference)
        if difference > tolerance:
            mismatch(
                f"{location}: abs_diff={difference:.6e} exceeds {tolerance:.6e}"
            )

    def exact_key_sets(location: str, lhs: dict[Any, Any], rhs: dict[Any, Any]) -> None:
        lhs_keys = set(lhs)
        rhs_keys = set(rhs)
        if lhs_keys != rhs_keys:
            mismatch(
                f"{location}: keys missing={sorted(lhs_keys - rhs_keys)} "
                f"extra={sorted(rhs_keys - lhs_keys)}"
            )

    reference_generations = reference.get("generations", [])
    current_generations = current.get("generations", [])
    exact("root.present", reference.get("present"), current.get("present"))
    exact(
        "root.generation_count",
        reference.get("generation_count"),
        current.get("generation_count"),
    )
    exact(
        "root.generations.length",
        len(reference_generations),
        len(current_generations),
    )
    canonical_row_counts: dict[str, list[dict[str, int]]] = {
        "neutrons": [],
        "protons": [],
    }

    for generation_index, (reference_generation, current_generation) in enumerate(
        zip(reference_generations, current_generations)
    ):
        generation_location = f"root.generations[{generation_index}]"
        exact(
            f"{generation_location}.generation_index",
            reference_generation.get("generation_index"),
            current_generation.get("generation_index"),
        )
        exact(
            f"{generation_location}.section_order",
            reference_generation.get("section_order"),
            current_generation.get("section_order"),
        )
        for species in ("neutrons", "protons"):
            species_location = f"{generation_location}.species.{species}"
            reference_sections = reference_generation["species"][species]
            current_sections = current_generation["species"][species]
            reference_qp = reference_sections["quasiparticle"]
            current_qp = current_sections["quasiparticle"]
            qp_location = f"{species_location}.quasiparticle"
            exact(
                f"{qp_location}.present",
                reference_qp["present"],
                current_qp["present"],
            )
            exact(
                f"{qp_location}.marker_order",
                reference_qp["marker_order"],
                current_qp["marker_order"],
            )
            for key in ("active_count", "total_count"):
                exact(
                    f"{qp_location}.{key}", reference_qp[key], current_qp[key]
                )
            exact(
                f"{qp_location}.row_count",
                len(reference_qp["rows"]),
                len(current_qp["rows"]),
            )
            for key in (
                "fermi_energy_alast",
                "cutoff",
                "particle_number",
            ):
                numeric(
                    f"{qp_location}.{key}",
                    reference_qp[key],
                    current_qp[key],
                    default_tol,
                )

            def qp_rows(section: dict[str, Any]) -> dict[tuple[int, int, int], dict[str, Any]]:
                rows: dict[tuple[int, int, int], dict[str, Any]] = {}
                for row in section["rows"]:
                    labels = row["labels"]
                    identity = (
                        int(labels["index"]),
                        int(labels["block"]),
                        int(labels["state_within_block"]),
                    )
                    if identity in rows:
                        raise OracleError(f"duplicate QP physical identity {identity}")
                    rows[identity] = row
                return rows

            reference_qp_rows = qp_rows(reference_qp)
            current_qp_rows = qp_rows(current_qp)
            exact_key_sets(
                f"{qp_location}.rows", reference_qp_rows, current_qp_rows
            )
            for identity in sorted(reference_qp_rows.keys() & current_qp_rows.keys()):
                reference_row = reference_qp_rows[identity]
                current_row = current_qp_rows[identity]
                row_location = f"{qp_location}.rows.{identity}"
                for key in ("two_omega", "parity"):
                    exact(
                        f"{row_location}.labels.{key}",
                        reference_row["labels"][key],
                        current_row["labels"][key],
                    )
                for key in ("nn", "nz", "nl"):
                    if reference_row["labels"][key] != current_row["labels"][key]:
                        ignored_dominant_ho_label_differences += 1
                for key in (
                    "qp_energy",
                    "reference_sp_energy",
                    "weighted_energy",
                    "decay",
                    "occupation",
                    "gap",
                    "overlap",
                ):
                    tolerance = coarse_tol if key in {"gap", "overlap"} else default_tol
                    numeric(
                        f"{row_location}.values.{key}",
                        reference_row["values"][key],
                        current_row["values"][key],
                        tolerance,
                    )

            reference_canonical = reference_sections["canonical"]
            current_canonical = current_sections["canonical"]
            canonical_location = f"{species_location}.canonical"
            exact(
                f"{canonical_location}.present",
                reference_canonical["present"],
                current_canonical["present"],
            )
            exact(
                f"{canonical_location}.marker_order",
                reference_canonical["marker_order"],
                current_canonical["marker_order"],
            )
            for key in ("fermi_energy", "average_gap"):
                numeric(
                    f"{canonical_location}.{key}",
                    reference_canonical[key],
                    current_canonical[key],
                    default_tol,
                )
            numeric(
                f"{canonical_location}.sum_energy_v2",
                reference_canonical["sum_energy_v2"],
                current_canonical["sum_energy_v2"],
                weighted_sum_tol,
            )

            def nonzero_canonical_rows(
                section: dict[str, Any],
            ) -> dict[int, dict[str, Any]]:
                rows: dict[int, dict[str, Any]] = {}
                for row in section["rows"]:
                    if row["values"]["v2"] == 0.0:
                        continue
                    identity = int(row["labels"]["index"])
                    if identity in rows:
                        raise OracleError(
                            f"duplicate nonzero-v2 canonical identity {identity}"
                        )
                    rows[identity] = row
                return rows

            reference_nonzero = nonzero_canonical_rows(reference_canonical)
            current_nonzero = nonzero_canonical_rows(current_canonical)
            exact(
                f"{canonical_location}.nonzero_v2_count",
                len(reference_nonzero),
                len(current_nonzero),
            )
            exact_key_sets(
                f"{canonical_location}.nonzero_v2_rows",
                reference_nonzero,
                current_nonzero,
            )
            canonical_row_counts[species].append(
                {
                    "reference_total": len(reference_canonical["rows"]),
                    "current_total": len(current_canonical["rows"]),
                    "reference_nonzero_v2": len(reference_nonzero),
                    "current_nonzero_v2": len(current_nonzero),
                }
            )
            for identity in sorted(reference_nonzero.keys() & current_nonzero.keys()):
                reference_row = reference_nonzero[identity]
                current_row = current_nonzero[identity]
                row_location = f"{canonical_location}.rows.{identity}"
                for key in ("two_omega", "parity"):
                    exact(
                        f"{row_location}.labels.{key}",
                        reference_row["labels"][key],
                        current_row["labels"][key],
                    )
                for key in ("nn", "nz", "nl"):
                    if reference_row["labels"][key] != current_row["labels"][key]:
                        ignored_dominant_ho_label_differences += 1
                for key in (
                    "canonical_qp_energy",
                    "canonical_sp_energy",
                    "v2",
                    "uv",
                    "gap",
                    "overlap",
                ):
                    if key in {"canonical_qp_energy", "canonical_sp_energy"}:
                        tolerance = canonical_energy_tol
                    elif key in {"gap", "overlap"}:
                        tolerance = coarse_tol
                    else:
                        tolerance = default_tol
                    numeric(
                        f"{row_location}.values.{key}",
                        reference_row["values"][key],
                        current_row["values"][key],
                        tolerance,
                    )

    return {
        "passed": not mismatches,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
        "numeric_tolerances": {
            "default": default_tol,
            "canonical_fine_energy": canonical_energy_tol,
            "energy_weighted_sum": weighted_sum_tol,
            "printed_4dp_gap_overlap": coarse_tol,
        },
        "exact_counts": list(
            RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["qp_exact_counts"]
        ),
        "canonical_total_row_policy": "zero_v2_null_space_only",
        "canonical_row_counts": canonical_row_counts,
        "ignored_dominant_ho_label_differences": (
            ignored_dominant_ho_label_differences
        ),
    }


def compare_qp_canonical_tables(
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
    coarse_abs_tol: float = DEFAULT_QP_CANONICAL_COARSE_TOL,
    paired_species: Iterable[str] = (),
    tolerance_for_location: Callable[[str], float] | None = None,
) -> dict[str, Any]:
    """Compare QP tables strictly and canonical tables by physical ownership.

    A paired canonical basis comes from diagonalizing the density matrix.  Its
    exactly zero-occupation eigenspace is not unique, and the output energy
    cutoff can therefore print a different subset of those zero-weight states.
    Compare occupation-carrying rows by canonical index while retaining strict
    full-table comparison for QP and collapsed-pairing/HF canonical sections.
    """
    mismatches: list[str] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0
    coarse_numeric_values = 0
    paired = frozenset(paired_species)
    unknown_species = paired - {"neutrons", "protons"}
    if unknown_species:
        raise ValueError(f"unknown paired canonical species: {sorted(unknown_species)}")

    def physical_row(row: dict[str, Any], label_keys: Iterable[str]) -> dict[str, Any]:
        # nn/nz/nl identify one maximal HO component. Equal-amplitude ties can
        # change that diagnostic label without changing the QP/canonical state.
        return {
            "species": row["species"],
            "section": row["section"],
            "labels": {
                key: row["labels"][key] for key in label_keys
            },
            "values": row["values"],
        }

    def generation_view(payload: dict[str, Any]) -> dict[str, Any]:
        species_view: dict[str, Any] = {}
        for species in ("neutrons", "protons"):
            sections = payload["species"][species]
            quasiparticle = sections["quasiparticle"]
            quasiparticle_view = {
                key: value for key, value in quasiparticle.items() if key != "rows"
            }
            quasiparticle_view["rows"] = [
                physical_row(
                    row,
                    (
                        "index",
                        "block",
                        "state_within_block",
                        "two_omega",
                        "parity",
                    ),
                )
                for row in quasiparticle["rows"]
            ]
            canonical = sections["canonical"]
            canonical_rows = [
                physical_row(row, ("index", "two_omega", "parity"))
                for row in canonical["rows"]
            ]
            if species in paired:
                canonical_view = {
                    key: value for key, value in canonical.items() if key != "rows"
                }
                canonical_view["rows"] = {
                    row["labels"]["index"]: row
                    for row in canonical_rows
                    if row["values"]["v2"] != 0.0
                }
            else:
                canonical_view = {
                    key: value for key, value in canonical.items() if key != "rows"
                }
                canonical_view["rows"] = canonical_rows
            species_view[species] = {
                "quasiparticle": quasiparticle_view,
                "canonical": canonical_view,
            }
        result = {
            "present": payload["present"],
            "section_order": payload["section_order"],
            "species": species_view,
        }
        if "generation_index" in payload:
            result["generation_index"] = payload["generation_index"]
        return result

    def semantic_view(payload: dict[str, Any]) -> dict[str, Any]:
        generations = payload.get("generations", [])
        if generations:
            return {
                "present": payload["present"],
                "generation_count": payload.get("generation_count", len(generations)),
                "generations": [generation_view(value) for value in generations],
            }
        return generation_view(payload)

    reference_view = semantic_view(reference)
    current_view = semantic_view(current)

    def visit(lhs: Any, rhs: Any, location: str) -> None:
        nonlocal max_abs_diff, compared_numeric_values, coarse_numeric_values
        if isinstance(lhs, bool) or isinstance(rhs, bool):
            if type(lhs) is not type(rhs) or lhs != rhs:
                mismatches.append(f"{location}: {lhs!r} != {rhs!r}")
            return
        if isinstance(lhs, float) or isinstance(rhs, float):
            try:
                lhs_float = float(lhs)
                rhs_float = float(rhs)
            except (TypeError, ValueError):
                mismatches.append(f"{location}: incompatible numeric values")
                return
            compared_numeric_values += 1
            coarse_field = location.endswith(".values.gap") or location.endswith(
                ".values.overlap"
            )
            tolerance = (
                tolerance_for_location(location)
                if tolerance_for_location is not None
                else (coarse_abs_tol if coarse_field else abs_tol)
            )
            if coarse_field:
                coarse_numeric_values += 1
            if not math.isfinite(lhs_float) or not math.isfinite(rhs_float):
                mismatches.append(f"{location}: non-finite value")
                return
            difference = abs(lhs_float - rhs_float)
            max_abs_diff = max(max_abs_diff, difference)
            if difference > tolerance:
                mismatches.append(
                    f"{location}: abs_diff={difference:.6e} exceeds "
                    f"{tolerance:.6e}"
                )
            return
        if isinstance(lhs, dict) and isinstance(rhs, dict):
            lhs_keys = set(lhs)
            rhs_keys = set(rhs)
            if lhs_keys != rhs_keys:
                mismatches.append(
                    f"{location}: keys missing={sorted(lhs_keys - rhs_keys)} "
                    f"extra={sorted(rhs_keys - lhs_keys)}"
                )
            for key in sorted(lhs_keys & rhs_keys):
                visit(lhs[key], rhs[key], f"{location}.{key}")
            return
        if isinstance(lhs, (list, tuple)) and isinstance(rhs, (list, tuple)):
            if len(lhs) != len(rhs):
                mismatches.append(f"{location}: length {len(lhs)} != {len(rhs)}")
            for index, (left_value, right_value) in enumerate(zip(lhs, rhs)):
                visit(left_value, right_value, f"{location}[{index}]")
            return
        if type(lhs) is not type(rhs) or lhs != rhs:
            mismatches.append(f"{location}: {lhs!r} != {rhs!r}")

    visit(reference_view, current_view, "root")
    paired_row_counts = {
        species: {
            "reference_total": len(reference["species"][species]["canonical"]["rows"]),
            "current_total": len(current["species"][species]["canonical"]["rows"]),
            "reference_nonzero_v2": sum(
                row["values"]["v2"] != 0.0
                for row in reference["species"][species]["canonical"]["rows"]
            ),
            "current_nonzero_v2": sum(
                row["values"]["v2"] != 0.0
                for row in current["species"][species]["canonical"]["rows"]
            ),
        }
        for species in sorted(paired)
    }
    return {
        "passed": not mismatches,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "coarse_numeric_values": coarse_numeric_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
        "numeric_tolerance": abs_tol,
        "coarse_numeric_tolerance": coarse_abs_tol,
        "canonical_row_policy": {
            "paired": "nonzero_printed_v2_by_canonical_index",
            "unpaired": (
                "strict_full_rows_except_diagnostic_dominant_ho_labels"
            ),
        },
        "paired_canonical_species": sorted(paired),
        "paired_canonical_row_counts": paired_row_counts,
    }


def _standard_result_paired_species(result: dict[str, Any]) -> tuple[str, ...]:
    fields = result["fields"]
    pairing = fields["pairing_energy"]
    pairing_values = pairing["values"]
    delta_values = fields["delta_and_window"]
    entropy_values = fields["entropy"]
    paired: list[str] = []
    for species in ("neutrons", "protons"):
        if pairing.get("shape") == "species_total":
            pairing_active = (
                abs(float(pairing_values[species]))
                >= CANONICAL_PAIRING_ENERGY_THRESHOLD
            )
        else:
            pairing_active = (
                abs(float(delta_values[species]))
                >= CANONICAL_PAIRING_ENERGY_THRESHOLD
            )
        thermal_active = abs(float(entropy_values[species])) > 0.0
        if pairing_active or thermal_active:
            paired.append(species)
    return tuple(paired)


def compare_standard_qp_generations(
    reference_scientific: dict[str, Any],
    current_scientific: dict[str, Any],
    reference_qp: dict[str, Any],
    current_qp: dict[str, Any],
    *,
    abs_tol: float,
    coarse_abs_tol: float = DEFAULT_QP_CANONICAL_COARSE_TOL,
    tolerance_for_location: Callable[[str], float] | None = None,
) -> dict[str, Any]:
    """Compare every QP generation with its physical canonical branch."""

    mismatches: list[str] = []
    total_mismatch_count = 0
    generation_results: list[dict[str, Any]] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0
    coarse_numeric_values = 0
    reference_generations = _qp_generations(reference_qp)
    current_generations = _qp_generations(current_qp)
    reference_results = reference_scientific["results"]
    current_results = current_scientific["results"]

    def mismatch(message: str) -> None:
        nonlocal total_mismatch_count
        total_mismatch_count += 1
        mismatches.append(message)

    if bool(reference_qp.get("present")) != bool(current_qp.get("present")):
        mismatch(
            "root.present: "
            f"{bool(reference_qp.get('present'))} != "
            f"{bool(current_qp.get('present'))}"
        )
    if len(reference_generations) != len(current_generations):
        mismatch(
            "root.generations: length "
            f"{len(reference_generations)} != {len(current_generations)}"
        )
    if reference_generations and len(reference_results) != len(reference_generations):
        mismatch(
            "root.reference_result_generation_count: "
            f"{len(reference_results)} != {len(reference_generations)}"
        )
    if current_generations and len(current_results) != len(current_generations):
        mismatch(
            "root.current_result_generation_count: "
            f"{len(current_results)} != {len(current_generations)}"
        )

    comparable_count = min(
        len(reference_generations),
        len(current_generations),
        len(reference_results),
        len(current_results),
    )
    reference_branches: list[list[str]] = []
    current_branches: list[list[str]] = []
    for generation_index in range(comparable_count):
        reference_branch = _standard_result_paired_species(
            reference_results[generation_index]
        )
        current_branch = _standard_result_paired_species(
            current_results[generation_index]
        )
        reference_branches.append(list(reference_branch))
        current_branches.append(list(current_branch))
        if reference_branch != current_branch:
            mismatch(
                f"root.generations[{generation_index}].paired_species: "
                f"{list(reference_branch)} != {list(current_branch)}"
            )

        local_selector: Callable[[str], float] | None = None
        if tolerance_for_location is not None:
            prefix = f"root.generations[{generation_index}]"

            def local_selector(
                location: str, *, _prefix: str = prefix
            ) -> float:
                suffix = location[4:] if location.startswith("root") else location
                return tolerance_for_location(_prefix + suffix)

        comparison = compare_qp_canonical_tables(
            reference_generations[generation_index],
            current_generations[generation_index],
            abs_tol=abs_tol,
            coarse_abs_tol=coarse_abs_tol,
            paired_species=reference_branch,
            tolerance_for_location=local_selector,
        )
        generation_results.append(comparison)
        max_abs_diff = max(max_abs_diff, comparison["max_abs_diff"])
        compared_numeric_values += comparison["compared_numeric_values"]
        coarse_numeric_values += comparison["coarse_numeric_values"]
        total_mismatch_count += comparison["mismatch_count"]
        mismatches.extend(
            f"generation[{generation_index}]: {value}"
            for value in comparison["mismatches"]
        )

    return {
        "passed": not mismatches,
        "enforced": True,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "coarse_numeric_values": coarse_numeric_values,
        "mismatch_count": total_mismatch_count,
        "mismatches": mismatches[:20],
        "generation_count": len(generation_results),
        "generations": generation_results,
        "reference_paired_species": reference_branches,
        "current_paired_species": current_branches,
        "pairing_branch_source": (
            "species_pairing_energy_or_gogny_delta_plus_finite_temperature_entropy"
        ),
        "diagnostic_dominant_ho_labels": "not_enforced",
        "canonical_row_policy": {
            "paired": "nonzero_printed_v2_by_canonical_index",
            "collapsed": (
                "strict_full_rows_except_diagnostic_dominant_ho_labels"
            ),
        },
    }


def canonical_pairing_branches(pairing_energy: list[float]) -> dict[str, bool]:
    """Return the source-equivalent final canonical branch for each species."""
    if len(pairing_energy) < 2:
        raise ValueError("pairing energy must contain neutron and proton values")
    return {
        species: abs(pairing_energy[index]) >= CANONICAL_PAIRING_ENERGY_THRESHOLD
        for index, species in enumerate(("neutrons", "protons"))
    }


def compare_pairing_regularization_payload(
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    final_abs_tol: float,
) -> dict[str, Any]:
    reference_final = {
        key: value
        for key, value in reference.items()
        if key != "qp_canonical_tables"
    }
    current_final = {
        key: value for key, value in current.items() if key != "qp_canonical_tables"
    }
    reference_branches = canonical_pairing_branches(reference["pairing_energy"])
    current_branches = canonical_pairing_branches(current["pairing_energy"])
    reference_final["canonical_pairing_branches"] = reference_branches
    current_final["canonical_pairing_branches"] = current_branches
    final_comparison = compare_payload(
        reference_final, current_final, abs_tol=final_abs_tol
    )
    table_comparison = compare_qp_canonical_tables(
        reference["qp_canonical_tables"],
        current["qp_canonical_tables"],
        abs_tol=final_abs_tol,
        paired_species={
            species
            for species in ("neutrons", "protons")
            if reference_branches[species] or current_branches[species]
        },
    )
    mismatches = [
        *(f"final_block: {value}" for value in final_comparison["mismatches"]),
        *(
            f"qp_canonical_tables: {value}"
            for value in table_comparison["mismatches"]
        ),
    ]
    return {
        "passed": bool(final_comparison["passed"] and table_comparison["passed"]),
        "max_abs_diff": max(
            final_comparison["max_abs_diff"], table_comparison["max_abs_diff"]
        ),
        "compared_numeric_values": (
            final_comparison["compared_numeric_values"]
            + table_comparison["compared_numeric_values"]
        ),
        "mismatch_count": (
            final_comparison["mismatch_count"] + table_comparison["mismatch_count"]
        ),
        "mismatches": mismatches[:20],
        "final_numeric_tolerance": final_abs_tol,
        "qp_canonical_coarse_numeric_tolerance": (
            DEFAULT_QP_CANONICAL_COARSE_TOL
        ),
        "final_block": final_comparison,
        "qp_canonical_tables": table_comparison,
    }


def compare_lipkin_nogami_payload(
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    final_abs_tol: float,
    feedback_abs_tol: float = DEFAULT_LN_FEEDBACK_TOL,
    enforce_feedback_trajectory: bool = True,
) -> dict[str, Any]:
    specialized_keys = {"iteration_feedback", "qp_canonical_tables"}
    reference_final = {
        key: value for key, value in reference.items() if key not in specialized_keys
    }
    current_final = {
        key: value for key, value in current.items() if key not in specialized_keys
    }
    reference_branches = canonical_pairing_branches(reference["pairing_energy"])
    current_branches = canonical_pairing_branches(current["pairing_energy"])
    reference_final["canonical_pairing_branches"] = reference_branches
    current_final["canonical_pairing_branches"] = current_branches
    final_comparison = compare_payload(
        reference_final, current_final, abs_tol=final_abs_tol
    )
    if enforce_feedback_trajectory:
        feedback_comparison = compare_payload(
            reference["iteration_feedback"],
            current["iteration_feedback"],
            abs_tol=feedback_abs_tol,
        )
        feedback_comparison["enforced"] = True
    else:
        # Archive row histories have no executable/compiler provenance and are
        # not the iteration oracle.  Both files are still subjected to the LN
        # phase/feedback-association semantic validator by compare_artifact;
        # exact ordered feedback equality belongs only to fresh CPU/GPU roots.
        feedback_comparison = {
            "passed": True,
            "enforced": False,
            "reason": "archive feedback trajectory is non-authoritative",
            "reference_count": len(reference["iteration_feedback"]),
            "current_count": len(current["iteration_feedback"]),
            "max_abs_diff": 0.0,
            "compared_numeric_values": 0,
            "mismatch_count": 0,
            "mismatches": [],
        }
    table_comparison = compare_qp_canonical_tables(
        reference["qp_canonical_tables"],
        current["qp_canonical_tables"],
        abs_tol=final_abs_tol,
        paired_species={
            species
            for species in ("neutrons", "protons")
            if reference_branches[species] or current_branches[species]
        },
    )
    mismatches = [
        *(f"final_block: {value}" for value in final_comparison["mismatches"]),
        *(
            f"iteration_feedback: {value}"
            for value in feedback_comparison["mismatches"]
        ),
        *(
            f"qp_canonical_tables: {value}"
            for value in table_comparison["mismatches"]
        ),
    ]
    return {
        "passed": bool(
            final_comparison["passed"]
            and feedback_comparison["passed"]
            and table_comparison["passed"]
        ),
        "max_abs_diff": max(
            final_comparison["max_abs_diff"],
            feedback_comparison["max_abs_diff"],
            table_comparison["max_abs_diff"],
        ),
        "compared_numeric_values": (
            final_comparison["compared_numeric_values"]
            + feedback_comparison["compared_numeric_values"]
            + table_comparison["compared_numeric_values"]
        ),
        "mismatch_count": (
            final_comparison["mismatch_count"]
            + feedback_comparison["mismatch_count"]
            + table_comparison["mismatch_count"]
        ),
        "mismatches": mismatches[:20],
        "final_numeric_tolerance": final_abs_tol,
        "feedback_numeric_tolerance": feedback_abs_tol,
        "feedback_trajectory_enforced": enforce_feedback_trajectory,
        "qp_canonical_coarse_numeric_tolerance": (
            DEFAULT_QP_CANONICAL_COARSE_TOL
        ),
        "final_block": final_comparison,
        "iteration_feedback": feedback_comparison,
        "qp_canonical_tables": table_comparison,
    }


def compare_run000016_archive_pass2_lipkin_nogami_payload(
    reference: dict[str, Any],
    current: dict[str, Any],
) -> dict[str, Any]:
    """Compare only the pinned archive pass-2 LN final-state contract."""
    profile_tolerances = RUN000016_ARCHIVE_PASS2_PROFILE_SPEC[
        "field_numeric_tolerances"
    ]
    assert isinstance(profile_tolerances, dict)
    default_tol = float(
        RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["default_numeric_tolerance"]
    )
    pairing_tol = float(profile_tolerances["pairing_energy"])
    specialized_keys = {"iteration_feedback", "qp_canonical_tables"}
    reference_final = {
        key: value for key, value in reference.items() if key not in specialized_keys
    }
    current_final = {
        key: value for key, value in current.items() if key not in specialized_keys
    }

    def tolerance_for_location(location: str) -> float:
        return pairing_tol if ".pairing_energy" in location else default_tol

    final_comparison = _compare_payload_with_tolerance_selector(
        reference_final, current_final, tolerance_for_location
    )
    table_comparison = compare_run000016_archive_pass2_qp_tables(
        reference["qp_canonical_tables"], current["qp_canonical_tables"]
    )
    mismatches = [
        *(f"final_block: {value}" for value in final_comparison["mismatches"]),
        *(
            f"qp_canonical_tables: {value}"
            for value in table_comparison["mismatches"]
        ),
    ]
    return {
        "passed": bool(final_comparison["passed"] and table_comparison["passed"]),
        "max_abs_diff": max(
            final_comparison["max_abs_diff"], table_comparison["max_abs_diff"]
        ),
        "compared_numeric_values": (
            final_comparison["compared_numeric_values"]
            + table_comparison["compared_numeric_values"]
        ),
        "mismatch_count": (
            final_comparison["mismatch_count"]
            + table_comparison["mismatch_count"]
        ),
        "mismatches": mismatches[:20],
        "final_numeric_tolerance": default_tol,
        "pairing_energy_numeric_tolerance": pairing_tol,
        "feedback_trajectory_enforced": False,
        "iteration_feedback": {
            "passed": True,
            "enforced": False,
            "reason": "archive feedback trajectory is non-authoritative",
            "reference_count": len(reference["iteration_feedback"]),
            "current_count": len(current["iteration_feedback"]),
        },
        "final_block": final_comparison,
        "qp_canonical_tables": table_comparison,
        "archive_comparison_profile": RUN000016_ARCHIVE_PASS2_PROFILE_SPEC,
    }


def compare_artifact(
    kind: str,
    reference_path: Path,
    current_path: Path,
    *,
    abs_tol: float | None = None,
    case_name: str | None = None,
    enforce_trajectory: bool = True,
    archive_comparison_profile: str | None = None,
) -> dict[str, Any]:
    tolerance = DEFAULT_CONTRACT_TOLERANCES[kind] if abs_tol is None else abs_tol
    result: dict[str, Any] = {
        "kind": kind,
        "reference_path": str(reference_path),
        "current_path": str(current_path),
        "numeric_tolerance": tolerance,
        "passed": False,
    }
    if not reference_path.is_file() or not current_path.is_file():
        result["reason"] = (
            f"missing artifact: reference={reference_path.is_file()} current={current_path.is_file()}"
        )
        return result
    try:
        reference_payload = ARTIFACT_PARSERS[kind](reference_path)
        current_payload = ARTIFACT_PARSERS[kind](current_path)
        if kind == "density":
            result.update(
                compare_density_payload(
                    reference_payload, current_payload, value_abs_tol=tolerance
                )
            )
        elif kind == "pairing_regularization":
            result.update(
                compare_pairing_regularization_payload(
                    reference_payload,
                    current_payload,
                    final_abs_tol=tolerance,
                )
            )
        elif (
            kind == "collective_fission"
            and case_name == "run_000013"
            and not enforce_trajectory
        ):
            result.update(
                compare_run000013_archive_collective_fission_payload(
                    reference_payload,
                    current_payload,
                    default_abs_tol=tolerance,
                )
            )
        elif kind == "lipkin_nogami":
            if archive_comparison_profile is not None:
                if (
                    archive_comparison_profile
                    != RUN000016_ARCHIVE_PASS2_PROFILE_ID
                    or case_name != "run_000016"
                    or enforce_trajectory
                    or reference_path.name != "thoout.dat"
                ):
                    raise OracleError(
                        "run_000016 pass2 archive profile used outside its pinned scope"
                    )
                result.update(
                    compare_run000016_archive_pass2_lipkin_nogami_payload(
                        reference_payload, current_payload
                    )
                )
                result["numeric_tolerance"] = float(
                    RUN000016_ARCHIVE_PASS2_PROFILE_SPEC[
                        "default_numeric_tolerance"
                    ]
                )
            else:
                result.update(
                    compare_lipkin_nogami_payload(
                        reference_payload,
                        current_payload,
                        final_abs_tol=tolerance,
                        enforce_feedback_trajectory=enforce_trajectory,
                    )
                )
            if case_name == "run_000016":
                reference_semantics = validate_run000016_lipkin_nogami_semantics(
                    reference_path
                )
                current_semantics = validate_run000016_lipkin_nogami_semantics(
                    current_path
                )
                semantics_passed = bool(
                    reference_semantics["passed"] and current_semantics["passed"]
                )
                result["semantic_contract"] = {
                    "enforced": True,
                    "reference": reference_semantics,
                    "current": current_semantics,
                    "passed": semantics_passed,
                }
                result["passed"] = bool(result["passed"] and semantics_passed)
                if not semantics_passed:
                    semantic_mismatches = [
                        *(
                            f"reference_semantics: {value}"
                            for value in reference_semantics["violations"]
                        ),
                        *(
                            f"current_semantics: {value}"
                            for value in current_semantics["violations"]
                        ),
                    ]
                    result["mismatch_count"] += len(semantic_mismatches)
                    result["mismatches"] = [
                        *result["mismatches"],
                        *semantic_mismatches,
                    ][:20]
        else:
            result.update(
                compare_payload(reference_payload, current_payload, abs_tol=tolerance)
            )
    except (OSError, OracleError, ValueError, KeyError, TypeError) as exc:
        result["reason"] = str(exc)
    return result


def compare_run000013_archive_collective_fission_payload(
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    default_abs_tol: float,
) -> dict[str, Any]:
    """Apply closed archive tolerances to BLAS-order fragment reductions."""

    angular_tolerances = {
        "jx2_rho": 7.0e-5,
        "jx2_kappa": 1.0e-5,
        "j2": 1.2e-4,
    }
    relation_tolerance = 3.0e-6

    def tolerance_for_location(location: str) -> float:
        for field, tolerance in angular_tolerances.items():
            if f".fragments.{field}[" in location:
                return tolerance
        return default_abs_tol

    fields = _compare_payload_with_tolerance_selector(
        reference, current, tolerance_for_location
    )
    relation_mismatches: list[str] = []
    relation_max_abs = 0.0
    relation_values = 0
    relation_residuals: dict[str, list[float]] = {}
    for role, payload in (("reference", reference), ("current", current)):
        fragments = payload["fragments"]
        if not all(len(fragments[field]) == 2 for field in angular_tolerances):
            relation_mismatches.append(f"{role}: angular fragment shape mismatch")
            continue
        residuals: list[float] = []
        for index in range(2):
            residual = float(fragments["j2"][index]) - 2.0 * (
                float(fragments["jx2_rho"][index])
                + float(fragments["jx2_kappa"][index])
            )
            residuals.append(residual)
            relation_values += 1
            relation_max_abs = max(relation_max_abs, abs(residual))
            if abs(residual) > relation_tolerance:
                relation_mismatches.append(
                    f"{role}.fragment[{index}].j2_relation="
                    f"{residual:.6e}"
                )
        relation_residuals[role] = residuals
    relation = {
        "passed": not relation_mismatches,
        "numeric_tolerance": relation_tolerance,
        "max_abs_residual": relation_max_abs,
        "compared_numeric_values": relation_values,
        "mismatch_count": len(relation_mismatches),
        "mismatches": relation_mismatches,
        "residuals": relation_residuals,
    }
    mismatches = [
        *(f"fields: {value}" for value in fields["mismatches"]),
        *(f"j2_relation: {value}" for value in relation_mismatches),
    ]
    return {
        "passed": bool(fields["passed"] and relation["passed"]),
        "max_abs_diff": max(fields["max_abs_diff"], relation_max_abs),
        "compared_numeric_values": (
            fields["compared_numeric_values"] + relation_values
        ),
        "mismatch_count": fields["mismatch_count"] + len(relation_mismatches),
        "mismatches": mismatches[:20],
        "fields": fields,
        "j2_relation": relation,
        "archive_semantic_policy": {
            "id": "run000013_fragment_reduction_archive_v1",
            "scope": "archive_only",
            "default_numeric_tolerance": default_abs_tol,
            "field_numeric_tolerances": angular_tolerances,
            "j2_relation_tolerance": relation_tolerance,
        },
    }


def compare_density_payload(
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    value_abs_tol: float = DEFAULT_DENSITY_TOL,
) -> dict[str, Any]:
    mismatches: list[str] = []
    max_value_abs_diff = 0.0
    coordinate_mismatch_count = 0
    if reference["row_count"] != current["row_count"]:
        mismatches.append(
            f"row_count: {reference['row_count']} != {current['row_count']}"
        )
    if reference["column_count"] != current["column_count"]:
        mismatches.append(
            f"column_count: {reference['column_count']} != {current['column_count']}"
        )
    compared_values = 0
    for row_index, (reference_row, current_row) in enumerate(
        zip(reference["values"], current["values"])
    ):
        if len(reference_row) != len(current_row):
            mismatches.append(
                f"row[{row_index}] column count: {len(reference_row)} != {len(current_row)}"
            )
            continue
        if reference_row[0] != current_row[0]:
            coordinate_mismatch_count += 1
            if len(mismatches) < 20:
                mismatches.append(
                    f"row[{row_index}] coordinate: {reference_row[0]!r} != {current_row[0]!r}"
                )
        for column_index, (reference_value, current_value) in enumerate(
            zip(reference_row[1:], current_row[1:]), start=1
        ):
            compared_values += 1
            difference = abs(reference_value - current_value)
            max_value_abs_diff = max(max_value_abs_diff, difference)
            if difference > value_abs_tol and len(mismatches) < 20:
                mismatches.append(
                    f"row[{row_index}][{column_index}]: abs_diff={difference:.6e} "
                    f"exceeds {value_abs_tol:.6e}"
                )
    return {
        "passed": not mismatches and coordinate_mismatch_count == 0,
        "coordinates_exact": coordinate_mismatch_count == 0,
        "coordinate_mismatch_count": coordinate_mismatch_count,
        "max_abs_diff": max_value_abs_diff,
        "compared_numeric_values": compared_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
    }


def parse_total_energy(path: Path) -> tuple[float, str]:
    text = path.read_text(errors="replace")
    corrected = list(
        re.finditer(
            rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\+\s*LN\s+({FLOAT})\s*$",
            text,
            re.MULTILINE | re.IGNORECASE,
        )
    )
    if corrected:
        return _as_float(corrected[-1].group(1)), "lipkin_nogami_corrected"
    qp = list(
        re.finditer(
            rf"^\s*tEnergy:\s*ehfb\s*\(qp\)\s*\.{{2,}}\s*({FLOAT})\s*$",
            text,
            re.MULTILINE | re.IGNORECASE,
        )
    )
    if qp:
        return _as_float(qp[-1].group(1)), "quasiparticle"
    generic = list(
        re.finditer(
            rf"^\s*tEnergy:\s*ehfb.*?\s+({FLOAT})\s*$",
            text,
            re.MULTILINE | re.IGNORECASE,
        )
    )
    if generic:
        return _as_float(generic[-1].group(1)), "generic"
    raise OracleError(f"{path}: no final total energy")


def extract_optional_observables(path: Path) -> dict[str, list[float]]:
    text = path.read_text(errors="replace")
    values: dict[str, list[float]] = {}
    for key, pattern in PATTERNS.items():
        try:
            values[key] = list(extract_last(pattern, text))
        except ValueError:
            continue
    return values


def _scientific_value(names: tuple[str, ...], raw: Iterable[str]) -> dict[str, float]:
    parsed = [_as_float(value) for value in raw]
    if len(parsed) != len(names):
        raise AssertionError("scientific value shape does not match its field names")
    return dict(zip(names, parsed))


_SPECIES_TOTAL = ("neutrons", "protons", "total")
_SPECIES_PAIR = ("neutrons", "protons")
_RESULT_FIELD_SPECS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    (
        "pairing_couplings",
        r"pairing:\s*CpV0,CpV1,\.\.\.",
        ("CpV0_neutrons", "CpV0_protons", "CpV1_neutrons", "CpV1_protons"),
    ),
    ("hfb_decay_constants", r"hfb decay const\. ass", _SPECIES_PAIR),
    ("requested_particle_numbers", r"Requested part\.numbs\.", _SPECIES_TOTAL),
    ("unprojected_particle_numbers", r"UnPj\(av\) part\.numbs\s+\.", _SPECIES_TOTAL),
    ("basis_lengths", r"b0, bz, bp\s+\.{2,}", ("b0", "bz", "bp")),
    ("lambda_ala", r"lambda \(ala\)\s+\.{2,}", _SPECIES_PAIR),
    ("lambda_alast", r"Lambda \(alast\)\s+\.{2,}", _SPECIES_PAIR),
    ("delta_and_window", r"delta\(n,p\), pwi\s+\.{2,}", ("neutrons", "protons", "window")),
    ("ln_lambda2", r"LN lambda_2\s+\.\.\.\s+ala2", _SPECIES_PAIR),
    ("ln_energies", r"LN energies\s+\.{2,}", _SPECIES_TOTAL),
    ("delta_plus_lambda2", r"delta\(n,p\)\+ala2\s+\.{2,}", _SPECIES_PAIR),
    ("effective_pairing_coupling", r"Geff\(n,p\)\s+\.{2,}", _SPECIES_PAIR),
    ("rms_radius", r"rms-radius\s+\.{2,}", _SPECIES_TOTAL),
    ("charge_radius_r0", r"charge-radius, r0\s+\.{2,}", ("charge_radius", "r0")),
    ("deformation_beta2", r"deformation beta2\.{4}", _SPECIES_TOTAL),
    ("dipole", r"dipole moment\[fm\]\s+\.{2,}", _SPECIES_TOTAL),
    ("quadrupole", r"quadrupole moment\[b\]", _SPECIES_TOTAL),
    ("octupole", r"octupole moment\s+\.{2,}", _SPECIES_TOTAL),
    ("hexadecapole", r"hexadecapole moment\s+\.", _SPECIES_TOTAL),
    ("q5", r"q5\s+\.{2,}", _SPECIES_TOTAL),
    ("q6", r"q6\s+\.{2,}", _SPECIES_TOTAL),
    ("q7", r"q7\s+\.{2,}", _SPECIES_TOTAL),
    ("q8", r"q8\s+\.{2,}", _SPECIES_TOTAL),
    ("jx2_rho", r"<Jx\^2> from rho\s+\.{2,}", _SPECIES_TOTAL),
    ("jx2_kappa", r"<Jx\^2> from kappa\s+\.{2,}", _SPECIES_TOTAL),
    ("j2", r"<J\^2>\s*=\s*2\*<Jx\^2>\s+\.{2,}", _SPECIES_TOTAL),
    ("kinetic_energy", r"kinetic energy\s+\.{2,}", _SPECIES_TOTAL),
    ("volume_energy", r"volume energy\s+\.{2,}", ("total",)),
    ("rho_tau", r"rho_tau\s+\.{2,}", ("total",)),
    ("rho_rho", r"rho_rho\s+\.{2,}", ("total",)),
    ("surface_energy", r"surface energy\s+\.{2,}", ("total",)),
    ("rho_delta_rho", r"rho_DELTA_rho\s+\.{2,}", ("total",)),
    ("nabla_rho_squared", r"\(NABLA_rho\)\^2\s+\.{2,}", ("total",)),
    ("spin_orbit_energy", r"spin-orbit energy\s+\.{2,}", ("total",)),
    ("rho_nabla_j", r"rho_NABLA_J\s+\.{2,}", ("total",)),
    ("nabla_rho_j", r"NABLA_rho_J\s+\.{2,}", ("total",)),
    ("finite_range_direct", r"finite range direct\.{3}", ("total",)),
    ("finite_range_exchange", r"finite range exchange\.", ("total",)),
    ("finite_range_total", r"finite range total\.{4}", ("total",)),
    ("finite_range_pairing", r"finite range pairing\.{2}", ("total",)),
    ("coulomb_energy", r"coulomb energy\s+\.{2,}", ("total",)),
    ("coulomb_direct", r"direct\s+\.{2,}", ("total",)),
    ("coulomb_exchange", r"exchange\s+\.{2,}", ("total",)),
    ("coulomb_pairing", r"pairing\s+\.{2,}", ("total",)),
    ("tensor_energy", r"tensor energy\s+\.{2,}", ("total",)),
    ("direct_hartree_energy", r"direct Hartree E\s+\.{2,}", ("total",)),
    ("extra_energy", r"Extra E\s+\.{2,}", ("total",)),
    ("external_field_energy", r"External field E\s+\.{2,}", ("total",)),
    ("entropy", r"Entropy\s+\.{2,}", _SPECIES_TOTAL),
    ("qp_total_energy", r"tEnergy:\s*ehfb\s*\(qp\)\s*\.{2,}", ("total",)),
    ("ln_total_energy", r"tEnergy:\s*ehfb\s*\(qp\)\s*\+\s*LN", ("total",)),
)
_CORRECTION_FIELD_SPECS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    ("cmc_diagonal", r"cmc-diagonal part\s+\.{2,}", _SPECIES_TOTAL),
    ("cmc_hfb", r"cmc-hfb\s+\.{2,}", _SPECIES_TOTAL),
    ("cranking_rotational", r"cranking rot corr\s+\.{2,}", _SPECIES_TOTAL),
    ("squj", r"SQUJ\s+\.{2,}", _SPECIES_TOTAL),
    ("cran_x4", r"CRAN x 4\s+\.{2,}", _SPECIES_TOTAL),
    ("rigid_body", r"Rigit Body\s+\.{2,}", _SPECIES_TOTAL),
)


def _parse_scientific_fields(
    path: Path,
    lines: list[str],
    line_offset: int,
    specs: tuple[tuple[str, str, tuple[str, ...]], ...],
    *,
    context: str,
    allow_result_headers: bool = False,
) -> dict[str, Any]:
    values: dict[str, Any] = {}
    for local_index, line in enumerate(lines):
        line_number = line_offset + local_index + 1
        stripped = line.strip()
        if not stripped or stripped == "neutrons         protons         total":
            continue
        if set(stripped) <= {"=", "-", "_"}:
            continue
        if allow_result_headers:
            force = re.fullmatch(r"\s*forces:\s*(\S(?:.*?\S)?)\s*", line)
            if force:
                if "functional" in values:
                    raise OracleError(f"{path}:{line_number}: duplicate functional")
                values["functional"] = force[1]
                continue
            blocked = re.fullmatch(
                r"\s*Blocked\s+(neutron|proton)\s+block\s+(\d+)\s*",
                line,
                re.IGNORECASE,
            )
            if blocked:
                selected = values.setdefault("blocked", {})
                species = blocked[1].lower()
                if species in selected:
                    raise OracleError(
                        f"{path}:{line_number}: duplicate blocked {species} declaration"
                    )
                selected[species] = int(blocked[2])
                continue
        matched = False
        for key, prefix, names in specs:
            pattern = r"^\s*" + prefix + r"\s+" + r"\s+".join(
                f"({FLOAT})" for _ in names
            ) + r"\s*$"
            match = re.fullmatch(pattern, line, re.IGNORECASE)
            if match is None:
                continue
            if key in values:
                raise OracleError(f"{path}:{line_number}: duplicate {context} field {key}")
            values[key] = _scientific_value(names, match.groups())
            matched = True
            break
        if matched:
            continue
        pairing_prefix = r"^\s*pairing energy\s+\.{2,}\s+"
        triplet = re.fullmatch(
            pairing_prefix + r"\s+".join(f"({FLOAT})" for _ in range(3)) + r"\s*$",
            line,
            re.IGNORECASE,
        )
        scalar = re.fullmatch(
            pairing_prefix + rf"({FLOAT})\s*$", line, re.IGNORECASE
        )
        if triplet or scalar:
            if "pairing_energy" in values:
                raise OracleError(f"{path}:{line_number}: duplicate pairing energy")
            if triplet:
                values["pairing_energy"] = {
                    "shape": "species_total",
                    "values": _scientific_value(_SPECIES_TOTAL, triplet.groups()),
                }
            else:
                assert scalar is not None
                values["pairing_energy"] = {
                    "shape": "total",
                    "values": _scientific_value(("total",), scalar.groups()),
                }
            continue
        raise OracleError(
            f"{path}:{line_number}: unrecognized numeric/scientific line in "
            f"{context}: {stripped!r}"
        )
    return values


def _parse_blocking_candidate_tables(
    path: Path, lines: list[str], line_offset: int
) -> list[dict[str, Any]]:
    header = re.compile(r"^\s*Blocking candidates are:\s*$", re.IGNORECASE)
    species_header = re.compile(
        rf"^\s*(neutron|proton)\s+eqpmin=\s*({FLOAT})\s+pwiblo=\s*({FLOAT})\s*$",
        re.IGNORECASE,
    )
    row = re.compile(
        rf"^\s*num=\s*(\d+)\s+block=\s*(\d+)\s+state=\s*(\d+)\s+"
        rf"(\d+)\s+Eqp=\s*({FLOAT})\s+\(1-2N\)E=\s*({FLOAT})\s+"
        rf"overl=\s*({FLOAT})\s+(\d+)\s*([+-])\s*"
        r"\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*$",
        re.IGNORECASE,
    )
    tables: list[dict[str, Any]] = []
    index = 0
    while index < len(lines):
        if not header.match(lines[index]):
            index += 1
            continue
        table_line = line_offset + index + 1
        index += 1
        while index < len(lines) and not lines[index].strip():
            index += 1
        if index >= len(lines) or (match := species_header.match(lines[index])) is None:
            raise OracleError(f"{path}:{table_line}: malformed blocking-candidate header")
        table = {
            "species": match[1].lower(),
            "eqpmin": _as_float(match[2]),
            "pwiblo": _as_float(match[3]),
            "rows": [],
        }
        index += 1
        while index < len(lines):
            candidate = row.match(lines[index])
            if candidate is None:
                break
            groups = candidate.groups()
            table["rows"].append(
                {
                    "candidate_index": int(groups[0]),
                    "block": int(groups[1]),
                    "state": int(groups[2]),
                    "global_index": int(groups[3]),
                    "qp_energy": _as_float(groups[4]),
                    "weighted_energy": _as_float(groups[5]),
                    "overlap": _as_float(groups[6]),
                    "two_omega": int(groups[7]),
                    "parity": groups[8],
                    "nn": int(groups[9]),
                    "nz": int(groups[10]),
                    "nl": int(groups[11]),
                }
            )
            index += 1
        tables.append(table)
    return tables


_PAV_FIELD_SPECS: tuple[tuple[str, str, tuple[str, ...]], ...] = (
    ("pairing_couplings_window", r"pairing:\s*CpV0,CpV1,pwi\.\.\.", ("CpV0_neutrons", "CpV0_protons", "CpV1_neutrons", "CpV1_protons", "window")),
    ("requested_particle_numbers", r"Requested part\.numbs\.", _SPECIES_TOTAL),
    ("projected_particle_numbers", r"Projected part\.numbs\.", _SPECIES_TOTAL),
    ("particle_number_dispersion", r"Dispersion dN2\s+\.{2,}", _SPECIES_PAIR),
    ("basis_lengths", r"b0, bz, bp\s+\.{2,}", ("b0", "bz", "bp")),
    ("lambda_ala", r"lambda \(ala\)\s+\.{2,}", _SPECIES_PAIR),
    ("lambda_alast", r"Lambda \(alast\)\s+\.{2,}", _SPECIES_PAIR),
    ("delta", r"delta\(n,p\)\s+\.{2,}", _SPECIES_PAIR),
    ("pairing_energy", r"pairing energy\s+\.{2,}", _SPECIES_TOTAL),
    ("rms_radius", r"rms-radius\s+\.{2,}", _SPECIES_TOTAL),
    ("charge_radius_r0", r"charge-radius, r0\s+\.{2,}", ("charge_radius", "r0")),
    ("deformation_beta2", r"deformation beta2\s+\.{2,}", _SPECIES_TOTAL),
    ("quadrupole", r"quadrupole moment\[b\]", _SPECIES_TOTAL),
    ("hexadecapole", r"hexadecapole moment\s+\.", _SPECIES_TOTAL),
    ("kinetic_energy", r"kinetic energy\s+\.{2,}", _SPECIES_TOTAL),
    ("cmc_diagonal", r"cmc-diagonal part\s+\.{2,}", _SPECIES_TOTAL),
    ("cmc_pav", r"cmc-PAV\s+\.{2,}", _SPECIES_TOTAL),
    ("rho_tau", r"rho_tau\s+\.{2,}", ("total",)),
    ("rho_rho", r"rho_rho\s+\.{2,}", ("total",)),
    ("surface_energy", r"surface energy\s+\.{2,}", ("total",)),
    ("spin_orbit_energy", r"spin-orbit energy\s+\.{2,}", ("total",)),
    ("coulomb_direct", r"coulomb direct\s+\.{2,}", ("total",)),
    ("coulomb_exchange", r"coulomb exchange\s+\.{2,}", ("total",)),
    ("tensor_energy", r"tensor energy\s+\.{2,}", ("total",)),
    ("energy_qp", r"Energy:\s*ehfb\(qp\)\s+\.{2,}", ("total",)),
    ("energy_canonical_projected", r"Energy:\s*ehfb\(can,pj\)\.", ("total",)),
    ("energy_qp_minus_canonical", r"ehfb\(qp\)-ehfb\(can,pj\)", ("total",)),
    ("energy_epj_minus_canonical", r"Epj-ehfb\(can,pj\)\s+\.{2,}", ("total",)),
    ("energy_pav", r"Energy:\s*Epj=E\(PAV\)\s+\.{2,}", ("total",)),
)


def _parse_legacy_pav(path: Path, lines: list[str]) -> list[dict[str, Any]]:
    marker_pattern = re.compile(
        r"^\s*NB! From expectpj \(PNP PAV RESULTS\)\s*$", re.IGNORECASE
    )
    markers = [index for index, line in enumerate(lines) if marker_pattern.match(line)]
    records: list[dict[str, Any]] = []
    pj_pattern = re.compile(
        rf"^\s*pj/unpj\s+s=\s*({FLOAT})\s+({FLOAT})\s+pj/unpj\s+sd=\s*"
        rf"({FLOAT})\s+({FLOAT})\s+ala1=\s*({FLOAT})\s+inner=\s*(\d+)\s*$",
        re.IGNORECASE,
    )
    norm_pattern = re.compile(
        rf"^\s*Norm overlap:\s*({FLOAT})\s+({FLOAT})\s*$", re.IGNORECASE
    )
    for marker_index in markers:
        previous_result = max(
            (
                index
                for index in range(marker_index)
                if "NB! From expect (UNPROJECTED RESULTS)" in lines[index]
            ),
            default=-1,
        )
        preamble = lines[previous_result + 1 : marker_index]
        pj_matches = [match for line in preamble if (match := pj_pattern.match(line))]
        norm_matches = [match for line in preamble if (match := norm_pattern.match(line))]
        if len(pj_matches) != 2 or len(norm_matches) != 1:
            raise OracleError(
                f"{path}:{marker_index + 1}: PAV requires two pj/unpj records and one norm"
            )
        projected_species = []
        for species, match in zip(("neutrons", "protons"), pj_matches):
            projected_species.append(
                {
                    "species": species,
                    "projected_s": _as_float(match[1]),
                    "unprojected_s": _as_float(match[2]),
                    "projected_sd": _as_float(match[3]),
                    "unprojected_sd": _as_float(match[4]),
                    "ala1": _as_float(match[5]),
                    "inner": int(match[6]),
                }
            )
        end = next(
            (
                index
                for index in range(marker_index + 1, len(lines))
                if COMPLETION_MARKER in lines[index]
                or marker_pattern.match(lines[index])
            ),
            len(lines),
        )
        body = lines[marker_index + 1 : end]
        fields: dict[str, Any] = {}
        volumes: list[dict[str, float]] = []
        for local_index, line in enumerate(body):
            line_number = marker_index + local_index + 2
            stripped = line.strip()
            if not stripped or stripped == "neutrons         protons         total":
                continue
            force = re.fullmatch(
                r"\s*forces:\s*(\S(?:.*?\S)?)\s*,\s*Gauge points:\s*(\d+)\s+(\d+)\s*",
                line,
                re.IGNORECASE,
            )
            if force:
                fields["functional"] = force[1]
                fields["gauge_points"] = {
                    "neutrons": int(force[2]),
                    "protons": int(force[3]),
                }
                continue
            volume = re.fullmatch(
                rf"\s*volume energy\s+\.{{2,}}\s+({FLOAT})\s*",
                line,
                re.IGNORECASE,
            )
            if volume:
                volumes.append({"total": _as_float(volume[1])})
                continue
            matched = False
            for key, prefix, names in _PAV_FIELD_SPECS:
                pattern = r"^\s*" + prefix + r"\s+" + r"\s+".join(
                    f"({FLOAT})" for _ in names
                ) + r"\s*$"
                match = re.fullmatch(pattern, line, re.IGNORECASE)
                if match is None:
                    continue
                if key in fields:
                    raise OracleError(f"{path}:{line_number}: duplicate PAV field {key}")
                fields[key] = _scientific_value(names, match.groups())
                matched = True
                break
            if not matched:
                raise OracleError(
                    f"{path}:{line_number}: unrecognized PAV scientific line {stripped!r}"
                )
        if len(volumes) != 2:
            raise OracleError(f"{path}:{marker_index + 1}: PAV volume must occur twice")
        if abs(volumes[0]["total"] - volumes[1]["total"]) > DEFAULT_OBSERVABLE_TOL:
            raise OracleError(f"{path}:{marker_index + 1}: inconsistent repeated PAV volume")
        fields["volume_energy_occurrences"] = volumes
        records.append(
            {
                "projected_species": projected_species,
                "norm_overlap": {
                    "real": _as_float(norm_matches[0][1]),
                    "imaginary": _as_float(norm_matches[0][2]),
                },
                "fields": fields,
            }
        )
    return records


def parse_scientific_channel(path: Path) -> dict[str, Any]:
    """Parse every ordered printed result block without flattening phases."""
    lines = path.read_text(errors="replace").splitlines()
    starts = [
        index
        for index, line in enumerate(lines)
        if re.fullmatch(
            r"\s*NB! From expect \(UNPROJECTED RESULTS\)\s*", line, re.IGNORECASE
        )
    ]
    if not starts:
        raise OracleError(f"{path}: no unprojected scientific result block")
    phases = parse_named_phases(path)
    if len(starts) > len(phases):
        raise OracleError(
            f"{path}: {len(starts)} result blocks cannot be associated with {len(phases)} phases"
        )
    phase_offset = len(phases) - len(starts)
    results: list[dict[str, Any]] = []
    for result_index, start in enumerate(starts):
        end = starts[result_index + 1] if result_index + 1 < len(starts) else len(lines)
        correction_indices = [
            index
            for index in range(start + 1, end)
            if re.fullmatch(
                r"\s*Calculated but not added corrections\s*",
                lines[index],
                re.IGNORECASE,
            )
        ]
        if len(correction_indices) != 1:
            raise OracleError(
                f"{path}:{start + 1}: result block requires one corrections section"
            )
        correction_start = correction_indices[0]
        fields = _parse_scientific_fields(
            path,
            lines[start + 1 : correction_start],
            start + 1,
            _RESULT_FIELD_SPECS,
            context="unprojected result",
            allow_result_headers=True,
        )
        rigid_index = next(
            (
                index
                for index in range(correction_start + 1, end)
                if re.match(r"^\s*Rigit Body\b", lines[index], re.IGNORECASE)
            ),
            None,
        )
        if rigid_index is None:
            raise OracleError(f"{path}:{correction_start + 1}: incomplete corrections")
        corrections = _parse_scientific_fields(
            path,
            lines[correction_start + 1 : rigid_index + 1],
            correction_start + 1,
            _CORRECTION_FIELD_SPECS,
            context="not-added corrections",
        )
        required_corrections = {value[0] for value in _CORRECTION_FIELD_SPECS}
        if set(corrections) != required_corrections:
            raise OracleError(
                f"{path}:{correction_start + 1}: corrections keys "
                f"{sorted(corrections)} do not match {sorted(required_corrections)}"
            )
        phase = phases[phase_offset + result_index]
        results.append(
            {
                "result_index": result_index,
                "phase": phase["phase"],
                "basis": phase["basis"],
                "stage": phase["stage"],
                "fields": fields,
                "corrections": corrections,
                "blocking_candidate_tables": _parse_blocking_candidate_tables(
                    path, lines[rigid_index + 1 : end], rigid_index + 1
                ),
            }
        )

    qp = parse_qp_canonical_tables(path)
    generation_summaries = []
    for generation in qp.get("generations", []):
        generation_summaries.append(
            {
                "generation_index": generation["generation_index"],
                "species": {
                    species: {
                        "qp_row_count": len(
                            generation["species"][species]["quasiparticle"]["rows"]
                        ),
                        "canonical_row_count": len(
                            generation["species"][species]["canonical"]["rows"]
                        ),
                        "canonical_sum_energy_v2": generation["species"][species][
                            "canonical"
                        ]["sum_energy_v2"],
                    }
                    for species in ("neutrons", "protons")
                },
            }
        )
    if generation_summaries and len(generation_summaries) != len(results):
        raise OracleError(
            f"{path}: {len(generation_summaries)} QP generations do not match "
            f"{len(results)} result blocks"
        )
    for index, result in enumerate(results):
        result["qp_generation_index"] = index if generation_summaries else None
    return {
        "results": results,
        "qp_generation_summaries": generation_summaries,
        "legacy_pav": _parse_legacy_pav(path, lines),
    }


def parse_named_phases(path: Path) -> list[dict[str, Any]]:
    """Segment iteration rows by the solver's named HO/THO/kickoff/blocking stages."""
    lines = path.read_text(errors="replace").splitlines()
    lipkin_nogami_on = any(
        re.search(r"Lipkin-Nogami procedure is .*?:\s*ON\s*$", line, re.IGNORECASE)
        for line in lines
    )
    current_stage = "unspecified"
    current_stage_heading = ""
    current_stage_constrained = False
    current: dict[str, Any] | None = None
    phases: list[dict[str, Any]] = []
    row_pattern = re.compile(r"^\s*(\d+)([A-Z])\b")
    blocking_pattern = re.compile(
        r"^\s*(neutron|proton)\s+Blocking:\s+block=\s*(\d+)\s+state=\s*(\d+)"
        rf"\s+Eqp=\s*({FLOAT})\s+Dqpe=\s*({FLOAT})\s+Ovlp=\s*({FLOAT})"
        r"\s+(\d+)\s*/\s*(\d+)\s+(\d+)\s*([+-])\s*"
        r"\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*$",
        re.IGNORECASE,
    )
    selected_block_pattern = re.compile(
        r"^\s*Blocked\s+(neutron|proton)\s+block\s+(\d+)\s*$", re.IGNORECASE
    )

    def begin(base_name: str, basis: str, heading: str) -> None:
        nonlocal current
        finish()
        if base_name == "hfb_ho" and current_stage == "initial":
            phase_name = "hfb_ln_kickoff" if lipkin_nogami_on else "hfb_kickoff"
        elif base_name == "hfb_ho" and current_stage == "regular" and lipkin_nogami_on:
            phase_name = "hfb_ln_regular"
        else:
            phase_name = base_name
        current = {
            "phase": phase_name,
            "basis": basis,
            "stage": current_stage,
            "stage_heading": current_stage_heading,
            "stage_constrained": current_stage_constrained,
            "heading": " ".join(heading.strip().split()),
            "rows": [],
            "blocking_candidates": [],
            "blocking_history": [],
            "selected_blocks": [],
            "termination": "unknown",
            "termination_ho": None,
            "termination_tho": None,
        }

    def finish() -> None:
        nonlocal current
        if current is None:
            return
        if current["rows"]:
            rows = current.pop("rows")
            current["row_count"] = len(rows)
            current["first_row"] = rows[0]
            current["last_row"] = rows[-1]
            current["row_labels"] = rows
            current["blocking_candidates"] = sorted(
                current["blocking_candidates"],
                key=lambda value: (
                    value["species"],
                    value["candidate_index"],
                    value["block"],
                    value["state"],
                ),
            )
            current["selected_blocks"] = sorted(
                current["selected_blocks"], key=lambda value: value["species"]
            )
            phases.append(current)
        current = None

    for line in lines:
        if re.search(r"###\s*INITIAL STAGE", line, re.IGNORECASE):
            current_stage = "initial"
            current_stage_heading = " ".join(line.strip().split())
            current_stage_constrained = bool(
                re.search(r"\bconstrained calculations\b", line, re.IGNORECASE)
                and not re.search(
                    r"\bunconstrained calculations\b", line, re.IGNORECASE
                )
            )
            continue
        if re.search(r"###\s*REGULAR STAGE", line, re.IGNORECASE):
            current_stage = "regular"
            current_stage_heading = " ".join(line.strip().split())
            current_stage_constrained = bool(
                re.search(r"\bconstrained calculations\b", line, re.IGNORECASE)
                and not re.search(
                    r"\bunconstrained calculations\b", line, re.IGNORECASE
                )
            )
            continue
        if re.search(r"\|Preliminary HFB\+HO>", line, re.IGNORECASE):
            begin("preliminary_ho", "HO", line)
            continue
        if re.search(r"\|HFB\+THO>", line, re.IGNORECASE):
            begin("tho", "THO", line)
            continue
        if re.search(r"\|HFB\+HO>", line, re.IGNORECASE):
            begin("hfb_ho", "HO", line)
            continue

        row_match = row_pattern.match(line)
        if row_match:
            if current is None:
                begin("unclassified", "unknown", "missing phase heading")
            assert current is not None
            current["rows"].append(f"{int(row_match[1])}{row_match[2]}")
            continue
        if current is None:
            continue

        blocking_match = blocking_pattern.match(line)
        if blocking_match:
            descriptor = {
                "species": blocking_match[1].lower(),
                "block": int(blocking_match[2]),
                "state": int(blocking_match[3]),
                "candidate_index": int(blocking_match[7]),
                "candidate_total": int(blocking_match[8]),
            }
            if descriptor not in current["blocking_candidates"]:
                current["blocking_candidates"].append(descriptor)
            current["blocking_history"].append(
                {
                    **descriptor,
                    "qp_energy": _as_float(blocking_match[4]),
                    "delta_qp_energy": _as_float(blocking_match[5]),
                    "overlap": _as_float(blocking_match[6]),
                    "two_omega": int(blocking_match[9]),
                    "parity": blocking_match[10],
                    "nn": int(blocking_match[11]),
                    "nz": int(blocking_match[12]),
                    "nl": int(blocking_match[13]),
                }
            )
            continue
        selected_match = selected_block_pattern.match(line)
        if selected_match:
            descriptor = {
                "species": selected_match[1].lower(),
                "block": int(selected_match[2]),
            }
            if descriptor not in current["selected_blocks"]:
                current["selected_blocks"].append(descriptor)
            continue
        termination = re.search(
            r"\*\s+(iteration converged|iterations limit interrupt).*?"
            r"ho=\s*(-?\d+)\s+tho=\s*(-?\d+)",
            line,
            re.IGNORECASE,
        )
        if termination:
            current["termination"] = termination[1].lower().replace(" ", "_")
            current["termination_ho"] = int(termination[2])
            current["termination_tho"] = int(termination[3])

    finish()
    blocking_indices = [
        index for index, phase in enumerate(phases) if phase["blocking_candidates"]
    ]
    for index in blocking_indices:
        phases[index]["phase"] = "blocking_candidate"
        phases[index]["selection_role"] = "candidate"
    if blocking_indices:
        selected_index = blocking_indices[-1]
        phases[selected_index]["phase"] = "blocking_selected"
        phases[selected_index]["selection_role"] = "selected_final_output"
    return phases


def validate_run000016_lipkin_nogami_semantics(path: Path) -> dict[str, Any]:
    """Validate the archived negative-lambda kickoff contract from runtime output."""
    text = path.read_text(errors="replace")
    constraint_states = [
        match.group(1).upper()
        for match in re.finditer(
            r"^\s*Constraint calculation is .*?:\s*(ON|OFF)\s*$",
            text,
            re.MULTILINE | re.IGNORECASE,
        )
    ]
    constraint_state = (
        constraint_states[0]
        if len(constraint_states) == 1
        else ("MISSING" if not constraint_states else "INVALID")
    )
    phases = parse_named_phases(path)
    phase_names = [phase["phase"] for phase in phases]
    phase_stages = [phase["stage"] for phase in phases]
    phase_constraint_modes = [phase["stage_constrained"] for phase in phases]
    terminations = [phase["termination"] for phase in phases]
    expected_names = ["hfb_ln_kickoff", "hfb_ln_regular"]
    expected_stages = ["initial", "regular"]
    violations: list[str] = []

    persistent_constraints_off = constraint_states == ["OFF"]
    if not persistent_constraints_off:
        violations.append(
            f"persistent_constraint_headers={constraint_states} expected=['OFF']"
        )
    if phase_names != expected_names:
        violations.append(f"phase_sequence={phase_names} expected={expected_names}")
    if phase_stages != expected_stages:
        violations.append(f"stage_sequence={phase_stages} expected={expected_stages}")
    if len(phase_constraint_modes) < 1 or not phase_constraint_modes[0]:
        violations.append("kickoff_temporary_constraint_heading_missing")
    if len(phase_constraint_modes) < 2 or phase_constraint_modes[1]:
        violations.append("persistent_constraint_carried_into_regular_stage")
    if len(terminations) < 1 or terminations[0] != "iterations_limit_interrupt":
        actual = terminations[0] if terminations else "missing"
        violations.append(
            f"kickoff_termination={actual} expected=iterations_limit_interrupt"
        )
    if len(terminations) < 2 or terminations[1] != "iteration_converged":
        actual = terminations[1] if len(terminations) >= 2 else "missing"
        violations.append(
            f"regular_termination={actual} expected=iteration_converged"
        )

    no_carried_persistent_constraint = bool(
        persistent_constraints_off
        and phase_names == expected_names
        and phase_stages == expected_stages
        and phase_constraint_modes == [True, False]
    )
    if not no_carried_persistent_constraint:
        violations.append("temporary_kickoff_constraint_not_cleared_before_regular")

    feedback = parse_lipkin_nogami_feedback(path)
    expected_feedback_associations: list[tuple[str, int, str, str]] = []
    if phase_names == expected_names:
        for phase in phases:
            expected_feedback_associations.extend(
                (phase["phase"], row_index, row_label, "iteration")
                for row_index, row_label in enumerate(phase["row_labels"][:-1])
            )
        if phases[1]["row_labels"]:
            expected_feedback_associations.append(
                (
                    "hfb_ln_regular",
                    len(phases[1]["row_labels"]) - 1,
                    phases[1]["row_labels"][-1],
                    "final_expect",
                )
            )
    actual_feedback_associations = [
        (
            record["phase"],
            record["phase_row_index"],
            record["row_label"],
            record["role"],
        )
        for record in feedback
    ]
    feedback_associations_match = bool(
        expected_feedback_associations
        and actual_feedback_associations == expected_feedback_associations
    )
    if not feedback_associations_match:
        violations.append(
            "LN_feedback_phase_row_associations_do_not_match_iteration_phases"
        )

    return {
        "passed": not violations,
        "persistent_constraint_header": constraint_state,
        "persistent_constraint_headers": constraint_states,
        "persistent_constraints_off": persistent_constraints_off,
        "phase_names": phase_names,
        "phase_stages": phase_stages,
        "phase_constraint_modes": phase_constraint_modes,
        "terminations": terminations,
        "no_carried_persistent_constraint": no_carried_persistent_constraint,
        "feedback_count": len(feedback),
        "feedback_associations_match": feedback_associations_match,
        "violations": violations,
    }


def compare_run000016_archive_pass2_scientific_channel(
    reference: dict[str, Any],
    current: dict[str, Any],
    reference_qp: dict[str, Any],
    current_qp: dict[str, Any],
) -> dict[str, Any]:
    """Compare run-16 pass-2 science without importing archive row history."""
    profile_tolerances = RUN000016_ARCHIVE_PASS2_PROFILE_SPEC[
        "field_numeric_tolerances"
    ]
    assert isinstance(profile_tolerances, dict)
    default_tol = float(
        RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["default_numeric_tolerance"]
    )
    loose_fields = {
        key: float(profile_tolerances[key])
        for key in (
            "jx2_rho",
            "jx2_kappa",
            "kinetic_energy",
            "rho_tau",
            "volume_energy",
        )
    }
    pairing_tol = float(profile_tolerances["pairing_energy"])

    def core_view(payload: dict[str, Any]) -> dict[str, Any]:
        results = []
        for result in payload["results"]:
            results.append(
                {
                    key: value
                    for key, value in result.items()
                    if key != "blocking_candidate_tables"
                }
            )
        return {
            "results": results,
            "qp_generation_indices": [
                summary["generation_index"]
                for summary in payload["qp_generation_summaries"]
            ],
            "legacy_pav": payload["legacy_pav"],
        }

    def tolerance_for_location(location: str) -> float:
        for field, tolerance in loose_fields.items():
            if f".fields.{field}." in location:
                return tolerance
        if ".fields.pairing_energy." in location:
            return pairing_tol
        return default_tol

    core_comparison = _compare_payload_with_tolerance_selector(
        core_view(reference), core_view(current), tolerance_for_location
    )
    candidate_comparisons: list[dict[str, Any]] = []
    for index, (reference_result, current_result) in enumerate(
        zip(reference["results"], current["results"])
    ):
        candidate = compare_run000016_archive_pass2_candidate_tables(
            reference_result["blocking_candidate_tables"],
            current_result["blocking_candidate_tables"],
        )
        candidate["result_index"] = index
        candidate_comparisons.append(candidate)
    qp_comparison = compare_run000016_archive_pass2_qp_tables(
        reference_qp, current_qp
    )
    candidate_passed = bool(
        len(reference["results"]) == len(current["results"])
        and all(value["passed"] for value in candidate_comparisons)
    )
    candidate_mismatch_count = sum(
        value["mismatch_count"] for value in candidate_comparisons
    )
    if len(reference["results"]) != len(current["results"]):
        candidate_mismatch_count += 1
    candidate_mismatches = [
        f"result[{value['result_index']}]: {mismatch}"
        for value in candidate_comparisons
        for mismatch in value["mismatches"]
    ]
    if len(reference["results"]) != len(current["results"]):
        candidate_mismatches.insert(
            0,
            "result count prevents complete blocking-candidate comparison: "
            f"{len(reference['results'])} != {len(current['results'])}",
        )
    mismatches = [
        *(f"scientific_fields: {value}" for value in core_comparison["mismatches"]),
        *(f"blocking_candidates: {value}" for value in candidate_mismatches),
        *(
            f"qp_canonical_tables: {value}"
            for value in qp_comparison["mismatches"]
        ),
    ]
    max_candidate_diff = max(
        (value["max_abs_diff"] for value in candidate_comparisons), default=0.0
    )
    return {
        "passed": bool(
            core_comparison["passed"]
            and candidate_passed
            and qp_comparison["passed"]
        ),
        "max_abs_diff": max(
            core_comparison["max_abs_diff"],
            max_candidate_diff,
            qp_comparison["max_abs_diff"],
        ),
        "compared_numeric_values": (
            core_comparison["compared_numeric_values"]
            + sum(
                value["compared_numeric_values"]
                for value in candidate_comparisons
            )
            + qp_comparison["compared_numeric_values"]
        ),
        "mismatch_count": (
            core_comparison["mismatch_count"]
            + candidate_mismatch_count
            + qp_comparison["mismatch_count"]
        ),
        "mismatches": mismatches[:20],
        "scientific_fields": core_comparison,
        "blocking_candidate_tables": candidate_comparisons,
        "qp_canonical_tables": qp_comparison,
        "numeric_tolerances": {
            "default": default_tol,
            **loose_fields,
            "pairing_energy": pairing_tol,
        },
        "archive_comparison_profile": RUN000016_ARCHIVE_PASS2_PROFILE_SPEC,
    }


def compare_run000016_archive_pass2_standard_channel(
    reference_path: Path,
    current_path: Path,
) -> dict[str, Any]:
    """Evaluate the manifest-pinned archive-only standard-channel profile."""
    default_tol = float(
        RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["default_numeric_tolerance"]
    )
    result: dict[str, Any] = {
        "reference_path": str(reference_path),
        "current_path": str(current_path),
        "passed": False,
        "archive_comparison_profile": RUN000016_ARCHIVE_PASS2_PROFILE_SPEC,
    }
    if reference_path.name != "thoout.dat":
        result["reason"] = (
            "run_000016 pass2 archive profile requires reference thoout.dat"
        )
        return result
    if not reference_path.is_file() or not current_path.is_file():
        result["reason"] = (
            f"missing standard channel: reference={reference_path.is_file()} "
            f"current={current_path.is_file()}"
        )
        return result
    try:
        reference_energy, reference_energy_kind = parse_total_energy(reference_path)
        current_energy, current_energy_kind = parse_total_energy(current_path)
        energy_diff = abs(reference_energy - current_energy)
        reference_text = reference_path.read_text(errors="replace")
        current_text = current_path.read_text(errors="replace")
        completion_ok = (
            COMPLETION_MARKER in reference_text and COMPLETION_MARKER in current_text
        )
        reference_semantics = validate_run000016_lipkin_nogami_semantics(
            reference_path
        )
        current_semantics = validate_run000016_lipkin_nogami_semantics(current_path)
        semantics_ok = bool(
            reference_semantics["passed"] and current_semantics["passed"]
        )
        semantic_contract = {
            "enforced": True,
            "passed": semantics_ok,
            "required": RUN000016_ARCHIVE_PASS2_PROFILE_SPEC["ln_semantics"],
            "reference": reference_semantics,
            "current": current_semantics,
        }
        reference_scientific = parse_scientific_channel(reference_path)
        current_scientific = parse_scientific_channel(current_path)
        observable_comparison = (
            compare_run000016_archive_pass2_scientific_channel(
                reference_scientific,
                current_scientific,
                parse_qp_canonical_tables(reference_path),
                parse_qp_canonical_tables(current_path),
            )
        )
        result.update(
            {
                "reference_energy": reference_energy,
                "current_energy": current_energy,
                "reference_energy_kind": reference_energy_kind,
                "current_energy_kind": current_energy_kind,
                "energy_abs_diff": energy_diff,
                "energy_tolerance": default_tol,
                "completion_ok": completion_ok,
                "reference_rows": len(
                    gogny_truth_set.raw_iteration_rows(reference_path)
                ),
                "current_rows": len(gogny_truth_set.raw_iteration_rows(current_path)),
                "rows_status": "not_enforced",
                "rows_reason": (
                    "archive trajectories are phase/compiler dependent"
                ),
                "rows": {
                    "enforced": False,
                    "numeric_tolerance": DEFAULT_ROW_NUMERIC_TOL,
                },
                "phase_trajectory": {
                    "enforced": True,
                    "trajectory_rows_enforced": False,
                    "reference_phase_names": reference_semantics["phase_names"],
                    "current_phase_names": current_semantics["phase_names"],
                    "semantic_contract": semantic_contract,
                },
                "semantic_contract": semantic_contract,
                "observables": observable_comparison,
                "reference_result_count": len(reference_scientific["results"]),
                "current_result_count": len(current_scientific["results"]),
            }
        )
        result["passed"] = bool(
            completion_ok
            and reference_energy_kind == current_energy_kind
            and energy_diff <= default_tol
            and semantics_ok
            and observable_comparison["passed"]
        )
    except (OSError, OracleError, ValueError, KeyError, TypeError) as exc:
        result["reason"] = str(exc)
    return result


def compare_named_phases(
    reference_path: Path,
    current_path: Path,
    *,
    row_numeric_tol: float = DEFAULT_ROW_NUMERIC_TOL,
) -> dict[str, Any]:
    reference_phases = parse_named_phases(reference_path)
    current_phases = parse_named_phases(current_path)
    # parse_named_phases keeps structural identities as integers/strings and
    # trajectory/history measurements as floats.  compare_payload therefore
    # preserves phase, candidate, ordering, and tie-break metadata exactly while
    # applying the row tolerance only to the floating history measurements.
    comparison = compare_payload(
        reference_phases, current_phases, abs_tol=row_numeric_tol
    )
    comparison.update(
        {
            "numeric_tolerance": row_numeric_tol,
            "reference_phase_count": len(reference_phases),
            "current_phase_count": len(current_phases),
            "reference_phase_names": [phase["phase"] for phase in reference_phases],
            "current_phase_names": [phase["phase"] for phase in current_phases],
        }
    )
    return comparison


def _comparable_iteration_row(row: str) -> dict[str, Any]:
    tokens = row.split()
    if not tokens or re.fullmatch(r"\d+[A-Z]", tokens[0]) is None:
        raise OracleError(f"malformed iteration row label: {row!r}")
    label_match = re.fullmatch(r"(\d+)([A-Z])", tokens[0])
    assert label_match is not None
    # The final two columns are CPU/GPU timing telemetry.  Every preceding
    # numeric column, including the mixing coefficient, is trajectory state.
    payload_tokens = tokens[1:-2] if len(tokens) > 3 else tokens[1:]
    values: list[float] = []
    shape: list[str] = []
    for token in payload_tokens:
        if token == "|":
            shape.append("|")
            continue
        if re.fullmatch(r"\*+", token):
            # Fortran overflow fields are not numeric evidence.  Preserve the
            # exact sentinel width so CPU/GPU must overflow identically.
            shape.append(f"overflow:{token}")
            continue
        try:
            value = _as_float(token)
        except (ValueError, OracleError) as exc:
            raise OracleError(f"non-numeric iteration payload token {token!r}") from exc
        shape.append("number")
        values.append(value)
    return {
        "label": tokens[0],
        "iteration": int(label_match[1]),
        "mixing_label": label_match[2],
        "shape": shape,
        "values": values,
    }


def compare_iteration_rows_numeric(
    reference_path: Path,
    current_path: Path,
    *,
    abs_tol: float = DEFAULT_ROW_NUMERIC_TOL,
) -> dict[str, Any]:
    reference_raw = gogny_truth_set.raw_iteration_rows(reference_path)
    current_raw = gogny_truth_set.raw_iteration_rows(current_path)
    mismatches: list[str] = []
    max_abs_diff = 0.0
    compared_numeric_values = 0
    if len(reference_raw) != len(current_raw):
        mismatches.append(
            f"row_count: reference={len(reference_raw)} current={len(current_raw)}"
        )
    try:
        reference_rows = [_comparable_iteration_row(row) for row in reference_raw]
        current_rows = [_comparable_iteration_row(row) for row in current_raw]
    except OracleError as exc:
        return {
            "passed": False,
            "status": "1",
            "reason": str(exc),
            "reference_rows": len(reference_raw),
            "current_rows": len(current_raw),
            "numeric_tolerance": abs_tol,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }

    for row_index, (reference_row, current_row) in enumerate(
        zip(reference_rows, current_rows)
    ):
        if reference_row["label"] != current_row["label"]:
            mismatches.append(
                f"row[{row_index}] iteration/mixing label: "
                f"{reference_row['label']} != {current_row['label']}"
            )
        if reference_row["shape"] != current_row["shape"]:
            mismatches.append(
                f"row[{row_index}] payload shape mismatch: "
                f"{reference_row['shape']} != {current_row['shape']}"
            )
            continue
        for value_index, (reference_value, current_value) in enumerate(
            zip(reference_row["values"], current_row["values"])
        ):
            compared_numeric_values += 1
            difference = abs(reference_value - current_value)
            max_abs_diff = max(max_abs_diff, difference)
            if difference > abs_tol and len(mismatches) < 20:
                mismatches.append(
                    f"row[{row_index}].value[{value_index}]: "
                    f"abs_diff={difference:.6e} exceeds {abs_tol:.6e}"
                )
    passed = not mismatches
    return {
        "passed": passed,
        "status": "0" if passed else "1",
        "reason": (
            f"strict_rows={len(reference_raw)} max_abs_diff={max_abs_diff:.6e}"
            if passed
            else mismatches[0]
        ),
        "reference_rows": len(reference_raw),
        "current_rows": len(current_raw),
        "numeric_tolerance": abs_tol,
        "max_abs_diff": max_abs_diff,
        "compared_numeric_values": compared_numeric_values,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
    }


def summarize_channel(path: Path) -> dict[str, Any]:
    energy, energy_kind = parse_total_energy(path)
    text = path.read_text(errors="replace")
    return {
        "path": str(path),
        "sha256": file_sha256(path),
        "completed": COMPLETION_MARKER in text,
        "energy": energy,
        "energy_kind": energy_kind,
        "iteration_rows": len(gogny_truth_set.raw_iteration_rows(path)),
        "observable_keys": sorted(extract_optional_observables(path)),
    }


def _qp_generations(payload: dict[str, Any]) -> list[dict[str, Any]]:
    values = payload.get("generations", [])
    if values:
        return list(values)
    return [payload] if payload.get("present") else []


def compare_archive_paired_canonical_scientific_channel(
    reference_path: Path,
    current_path: Path,
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
    paired_species: Iterable[str],
    policy_id: str,
    enforce_full_qp_tables: bool,
    tolerance_for_location: Callable[[str], float] | None = None,
    qp_tolerance_for_location: Callable[[str], float] | None = None,
    qp_tolerance_profile: str = "default",
) -> dict[str, Any]:
    """Use occupation-carrying canonical states for one archive channel."""

    paired = frozenset(paired_species)
    if not paired or paired - {"neutrons", "protons"}:
        raise OracleError(f"{policy_id}: invalid paired species {sorted(paired)}")
    reference_qp = parse_qp_canonical_tables(reference_path)
    current_qp = parse_qp_canonical_tables(current_path)

    def semantic_view(
        scientific: dict[str, Any], qp_payload: dict[str, Any]
    ) -> tuple[dict[str, Any], dict[str, dict[str, int]]]:
        view = copy.deepcopy(scientific)
        qp_values = _qp_generations(qp_payload)
        summaries = view["qp_generation_summaries"]
        if len(qp_values) != len(summaries):
            raise OracleError(
                f"{policy_id}: canonical generation/summary count mismatch: "
                f"{len(qp_values)} != {len(summaries)}"
            )
        raw_counts: dict[str, dict[str, int]] = {}
        for summary, generation in zip(summaries, qp_values):
            generation_index = str(summary["generation_index"])
            raw_counts[generation_index] = {}
            for species in ("neutrons", "protons"):
                rows = generation["species"][species]["canonical"]["rows"]
                printed_count = len(rows)
                recorded_count = summary["species"][species][
                    "canonical_row_count"
                ]
                if recorded_count != printed_count:
                    raise OracleError(
                        f"{policy_id}: canonical parser count mismatch: "
                        f"generation={generation_index} species={species} "
                        f"summary={recorded_count} rows={printed_count}"
                    )
                raw_counts[generation_index][species] = printed_count
                if species in paired:
                    del summary["species"][species]["canonical_row_count"]
                    summary["species"][species][
                        "canonical_nonzero_v2_row_count"
                    ] = sum(row["values"]["v2"] != 0.0 for row in rows)
        view["paired_canonical_species"] = sorted(paired)
        return view, raw_counts

    try:
        reference_view, reference_raw_counts = semantic_view(reference, reference_qp)
        current_view, current_raw_counts = semantic_view(current, current_qp)
        if tolerance_for_location is None:
            scientific = compare_payload(
                reference_view, current_view, abs_tol=abs_tol
            )
        else:
            scientific = _compare_payload_with_tolerance_selector(
                reference_view, current_view, tolerance_for_location
            )
        if enforce_full_qp_tables:
            qp_tables = compare_qp_canonical_tables(
                reference_qp,
                current_qp,
                abs_tol=abs_tol,
                paired_species=paired,
                tolerance_for_location=qp_tolerance_for_location,
            )
            qp_tables["enforced"] = True
        else:
            qp_tables = {
                "passed": True,
                "enforced": False,
                "reason": "standard channel retains summary/table-owner policy",
                "max_abs_diff": 0.0,
                "compared_numeric_values": 0,
                "mismatch_count": 0,
                "mismatches": [],
            }
    except (KeyError, TypeError, ValueError, OracleError) as exc:
        scientific = {
            "passed": False,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }
        qp_tables = {
            "passed": False,
            "enforced": enforce_full_qp_tables,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }
        reference_raw_counts = {}
        current_raw_counts = {}

    mismatches = [
        *(f"scientific_fields: {value}" for value in scientific["mismatches"]),
        *(f"qp_canonical_tables: {value}" for value in qp_tables["mismatches"]),
    ]
    return {
        "passed": bool(scientific["passed"] and qp_tables["passed"]),
        "max_abs_diff": max(
            scientific["max_abs_diff"], qp_tables["max_abs_diff"]
        ),
        "compared_numeric_values": (
            scientific["compared_numeric_values"]
            + qp_tables["compared_numeric_values"]
        ),
        "mismatch_count": (
            scientific["mismatch_count"] + qp_tables["mismatch_count"]
        ),
        "mismatches": mismatches[:20],
        "scientific_fields": scientific,
        "qp_canonical_tables": qp_tables,
        "archive_semantic_policy": {
            "id": policy_id,
            "scope": "archive_only",
            "paired_species": sorted(paired),
            "paired_count": "canonical_nonzero_v2_row_count",
            "unpaired_count": "canonical_row_count",
            "full_qp_tables_enforced": enforce_full_qp_tables,
            "qp_tolerance_profile": qp_tolerance_profile,
            "reference_raw_canonical_row_counts": reference_raw_counts,
            "current_raw_canonical_row_counts": current_raw_counts,
        },
    }


def compare_run000007_archive_null_state_covariance(
    reference_path: Path,
    current_path: Path,
) -> dict[str, Any]:
    """Require the one accepted tiny-v2 energy drift to remain coherent."""

    tolerance = 2.0e-6

    def row(path: Path) -> dict[str, Any]:
        generations = _qp_generations(parse_qp_canonical_tables(path))
        if len(generations) != 1:
            raise OracleError(
                f"run_000007 requires one QP generation: {path}"
            )
        matches = [
            value
            for value in generations[0]["species"]["neutrons"]["canonical"][
                "rows"
            ]
            if int(value["labels"]["index"]) == 203
        ]
        if len(matches) != 1:
            raise OracleError(
                f"run_000007 requires neutron canonical index 203: {path}"
            )
        return matches[0]

    try:
        reference_row = row(reference_path)
        current_row = row(current_path)
        qp_delta = float(current_row["values"]["canonical_qp_energy"]) - float(
            reference_row["values"]["canonical_qp_energy"]
        )
        sp_delta = float(current_row["values"]["canonical_sp_energy"]) - float(
            reference_row["values"]["canonical_sp_energy"]
        )
        covariance_residual = abs(qp_delta - sp_delta)
        mismatches = (
            []
            if covariance_residual <= tolerance
            else [
                "neutron canonical index 203 energy covariance residual="
                f"{covariance_residual:.6e} exceeds {tolerance:.6e}"
            ]
        )
    except (KeyError, TypeError, ValueError, OracleError) as exc:
        qp_delta = math.inf
        sp_delta = math.inf
        covariance_residual = math.inf
        mismatches = [str(exc)]
    return {
        "passed": not mismatches,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches,
        "canonical_index": 203,
        "canonical_qp_energy_delta": qp_delta,
        "canonical_sp_energy_delta": sp_delta,
        "covariance_residual": covariance_residual,
        "numeric_tolerance": tolerance,
    }


def compare_run000015_archive_scientific_channel(
    reference_path: Path,
    current_path: Path,
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
) -> dict[str, Any]:
    """Compare run-15 archive science using the paired canonical state.

    Canonical states with exactly zero printed occupation span a non-unique
    null space.  The specialized pairing contract compares occupation-carrying
    rows by canonical index and all unpaired rows strictly; this standard
    channel view must use the same physical count instead of independently
    enforcing the compiler-sensitive number of printed zero-weight rows.
    """

    reference_pairing = parse_pairing_regularization(reference_path)
    current_pairing = parse_pairing_regularization(current_path)
    reference_branches = canonical_pairing_branches(
        reference_pairing["pairing_energy"]
    )
    current_branches = canonical_pairing_branches(current_pairing["pairing_energy"])
    paired_species = {
        species
        for species in ("neutrons", "protons")
        if reference_branches[species] or current_branches[species]
    }

    def generations(payload: dict[str, Any]) -> list[dict[str, Any]]:
        values = payload.get("generations", [])
        if values:
            return list(values)
        return [payload] if payload.get("present") else []

    def semantic_view(
        scientific: dict[str, Any],
        pairing: dict[str, Any],
        branches: dict[str, bool],
    ) -> tuple[dict[str, Any], dict[str, dict[str, int]]]:
        view = copy.deepcopy(scientific)
        qp_generations = generations(pairing["qp_canonical_tables"])
        summaries = view["qp_generation_summaries"]
        if len(qp_generations) != len(summaries):
            raise OracleError(
                "run_000015 canonical generation/summary count mismatch: "
                f"{len(qp_generations)} != {len(summaries)}"
            )
        raw_counts: dict[str, dict[str, int]] = {}
        for summary, generation in zip(summaries, qp_generations):
            generation_index = str(summary["generation_index"])
            raw_counts[generation_index] = {}
            for species in ("neutrons", "protons"):
                canonical_rows = generation["species"][species]["canonical"]["rows"]
                printed_count = len(canonical_rows)
                recorded_count = summary["species"][species]["canonical_row_count"]
                if recorded_count != printed_count:
                    raise OracleError(
                        "run_000015 canonical parser count mismatch: "
                        f"generation={generation_index} species={species} "
                        f"summary={recorded_count} rows={printed_count}"
                    )
                raw_counts[generation_index][species] = printed_count
                if branches[species]:
                    nonzero_count = sum(
                        row["values"]["v2"] != 0.0 for row in canonical_rows
                    )
                    del summary["species"][species]["canonical_row_count"]
                    summary["species"][species][
                        "canonical_nonzero_v2_row_count"
                    ] = nonzero_count
        view["canonical_pairing_branches"] = branches
        return view, raw_counts

    try:
        reference_view, reference_raw_counts = semantic_view(
            reference, reference_pairing, reference_branches
        )
        current_view, current_raw_counts = semantic_view(
            current, current_pairing, current_branches
        )
        comparison = compare_payload(reference_view, current_view, abs_tol=abs_tol)
    except (KeyError, TypeError, ValueError, OracleError) as exc:
        comparison = {
            "passed": False,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }
        reference_raw_counts = {}
        current_raw_counts = {}
    comparison["archive_semantic_policy"] = {
        "id": "run000015_paired_canonical_nonzero_v2_v1",
        "scope": "archive_only",
        "paired_species": sorted(paired_species),
        "paired_count": "canonical_nonzero_v2_row_count",
        "unpaired_count": "canonical_row_count",
        "reference_raw_canonical_row_counts": reference_raw_counts,
        "current_raw_canonical_row_counts": current_raw_counts,
    }
    return comparison


def compare_run000001_archive_scientific_channel(
    reference_path: Path,
    current_path: Path,
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
) -> dict[str, Any]:
    """Compare the archived blocked state with one collapsed proton control."""

    if len(reference["results"]) != len(current["results"]):
        raise OracleError("run_000001 result count mismatch")
    final_index = len(reference["results"]) - 1
    reference_final = reference["results"][final_index]
    current_final = current["results"][final_index]
    if (
        reference_final["phase"] != "blocking_selected"
        or current_final["phase"] != "blocking_selected"
    ):
        raise OracleError("run_000001 archive policy requires blocking_selected")
    for role, final in (("reference", reference_final), ("current", current_final)):
        blocked = final["fields"].get("blocked", {})
        if "neutron" not in blocked or "proton" in blocked:
            raise OracleError(
                f"run_000001 archive policy requires neutron-only blocking: {role}"
            )
        pairing = final["fields"]["pairing_energy"]["values"]["protons"]
        if abs(pairing) >= CANONICAL_PAIRING_ENERGY_THRESHOLD:
            raise OracleError(
                f"run_000001 proton pairing is not collapsed: {role}={pairing}"
            )

    def proton_table_index(result: dict[str, Any]) -> int:
        matches = [
            index
            for index, table in enumerate(result["blocking_candidate_tables"])
            if table["species"] == "proton"
        ]
        if len(matches) != 1:
            raise OracleError("run_000001 requires one proton candidate table")
        return matches[0]

    reference_proton_index = proton_table_index(reference_final)
    current_proton_index = proton_table_index(current_final)
    if reference_proton_index != current_proton_index:
        raise OracleError("run_000001 proton candidate-table order mismatch")
    ala_location = f"root.results[{final_index}].fields.lambda_ala.protons"
    eqp_location = (
        f"root.results[{final_index}].blocking_candidate_tables"
        f"[{reference_proton_index}].eqpmin"
    )

    def tolerance_for_location(location: str) -> float:
        return 1.0e-5 if location in {ala_location, eqp_location} else abs_tol

    reference_qp = parse_qp_canonical_tables(reference_path)
    reference_qp_generations = _qp_generations(reference_qp)
    if reference_qp.get("generations"):
        final_proton_qp_prefix = (
            f"root.generations[{len(reference_qp_generations) - 1}]"
            ".species.protons."
        )
    else:
        final_proton_qp_prefix = "root.species.protons."

    def qp_tolerance_for_location(location: str) -> float:
        if location.endswith(".values.gap") or location.endswith(
            ".values.overlap"
        ):
            return DEFAULT_QP_CANONICAL_COARSE_TOL
        if location.startswith(final_proton_qp_prefix):
            if location.endswith(".values.canonical_qp_energy"):
                return 1.5e-5
            if location.endswith(".values.qp_energy") or location.endswith(
                ".values.weighted_energy"
            ):
                return 1.0e-5
        return abs_tol

    comparison = compare_archive_paired_canonical_scientific_channel(
        reference_path,
        current_path,
        reference,
        current,
        abs_tol=abs_tol,
        paired_species=("neutrons",),
        policy_id="run000001_blocked_archive_control_v1",
        enforce_full_qp_tables=False,
        tolerance_for_location=tolerance_for_location,
    )

    current_qp = parse_qp_canonical_tables(current_path)
    qp_tables = compare_standard_qp_generations(
        reference,
        current,
        reference_qp,
        current_qp,
        abs_tol=abs_tol,
        tolerance_for_location=qp_tolerance_for_location,
    )

    invariant_tolerances = {
        "qp_abs_weighted_residual": 5.0e-7,
        "canonical_qp_relation_residual": 1.1e-6,
    }

    def final_proton_qp_invariants(
        scientific: dict[str, Any],
        qp_payload: dict[str, Any],
        role: str,
    ) -> tuple[list[str], dict[str, float]]:
        generations = _qp_generations(qp_payload)
        if not generations:
            return [], {
                "qp_max_abs_weighted_residual": 0.0,
                "canonical_max_relation_residual": 0.0,
            }
        ala = float(scientific["results"][-1]["fields"]["lambda_ala"]["protons"])
        proton = generations[-1]["species"]["protons"]
        qp_residuals = [
            abs(
                float(row["values"]["qp_energy"])
                - abs(float(row["values"]["weighted_energy"]))
            )
            for row in proton["quasiparticle"]["rows"]
        ]
        canonical_residuals = [
            abs(
                float(row["values"]["canonical_qp_energy"])
                - (
                    abs(float(row["values"]["canonical_sp_energy"]) - ala)
                    + ala
                )
            )
            for row in proton["canonical"]["rows"]
        ]
        qp_max = max(qp_residuals, default=0.0)
        canonical_max = max(canonical_residuals, default=0.0)
        violations = []
        if qp_max > invariant_tolerances["qp_abs_weighted_residual"]:
            violations.append(
                f"{role}.final_proton_qp_abs_weighted_residual={qp_max:.6e}"
            )
        if canonical_max > invariant_tolerances[
            "canonical_qp_relation_residual"
        ]:
            violations.append(
                f"{role}.final_proton_canonical_qp_relation_residual="
                f"{canonical_max:.6e}"
            )
        return violations, {
            "qp_max_abs_weighted_residual": qp_max,
            "canonical_max_relation_residual": canonical_max,
        }

    reference_qp_violations, reference_qp_invariants = final_proton_qp_invariants(
        reference, reference_qp, "reference"
    )
    current_qp_violations, current_qp_invariants = final_proton_qp_invariants(
        current, current_qp, "current"
    )
    qp_invariant_mismatches = [
        *reference_qp_violations,
        *current_qp_violations,
    ]
    qp_invariants = {
        "passed": not qp_invariant_mismatches,
        "mismatch_count": len(qp_invariant_mismatches),
        "mismatches": qp_invariant_mismatches,
        "numeric_tolerances": invariant_tolerances,
        "reference": reference_qp_invariants,
        "current": current_qp_invariants,
    }
    qp_tables["final_collapsed_proton_invariants"] = qp_invariants
    qp_tables["passed"] = bool(qp_tables["passed"] and qp_invariants["passed"])
    qp_tables["mismatch_count"] += qp_invariants["mismatch_count"]
    qp_tables["mismatches"] = [
        *qp_tables["mismatches"],
        *(
            f"final_collapsed_proton_invariants: {value}"
            for value in qp_invariant_mismatches
        ),
    ][:20]
    comparison["qp_canonical_tables"] = qp_tables
    comparison["passed"] = bool(comparison["passed"] and qp_tables["passed"])
    comparison["max_abs_diff"] = max(
        comparison["max_abs_diff"], qp_tables["max_abs_diff"]
    )
    comparison["compared_numeric_values"] += qp_tables[
        "compared_numeric_values"
    ]
    comparison["mismatch_count"] += qp_tables["mismatch_count"]
    comparison["mismatches"] = [
        *comparison["mismatches"],
        *(f"qp_canonical_tables: {value}" for value in qp_tables["mismatches"]),
    ][:20]
    comparison["archive_semantic_policy"].update(
        {
            "full_qp_tables_enforced": True,
            "qp_tolerance_profile": "final_collapsed_proton_gauge_caps_v1",
        }
    )

    def collapsed_control(result: dict[str, Any]) -> dict[str, float]:
        fields = result["fields"]
        table = result["blocking_candidate_tables"][reference_proton_index]
        ala = float(fields["lambda_ala"]["protons"])
        alast = float(fields["lambda_alast"]["protons"])
        eqpmin = float(table["eqpmin"])
        return {
            "ala": ala,
            "alast": alast,
            "eqpmin": eqpmin,
            "shell_gap_relation_residual": abs(alast - ala) - eqpmin,
        }

    reference_control = collapsed_control(reference_final)
    current_control = collapsed_control(current_final)
    relation_tolerance = 5.0e-7
    relation_mismatches = [
        f"{role}.shell_gap_relation_residual={values['shell_gap_relation_residual']:.6e}"
        for role, values in (
            ("reference", reference_control),
            ("current", current_control),
        )
        if abs(values["shell_gap_relation_residual"]) > relation_tolerance
    ]
    relation = {
        "passed": not relation_mismatches,
        "numeric_tolerance": relation_tolerance,
        "reference": reference_control,
        "current": current_control,
        "mismatch_count": len(relation_mismatches),
        "mismatches": relation_mismatches,
    }
    comparison["collapsed_proton_control"] = relation
    comparison["passed"] = bool(comparison["passed"] and relation["passed"])
    comparison["mismatch_count"] += relation["mismatch_count"]
    comparison["mismatches"] = [
        *comparison["mismatches"],
        *(f"collapsed_proton_control: {value}" for value in relation_mismatches),
    ][:20]
    comparison["archive_semantic_policy"].update(
        {
            "collapsed_proton_direct_tolerance": 1.0e-5,
            "final_proton_qp_energy_tolerance": 1.0e-5,
            "final_proton_canonical_qp_energy_tolerance": 1.5e-5,
            "shell_gap_relation_tolerance": relation_tolerance,
            "blocking_identity_and_order": "strict",
        }
    )
    return comparison


def compare_run000011_archive_scientific_channel(
    reference_path: Path,
    current_path: Path,
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
) -> dict[str, Any]:
    """Compare collapsed-proton THO output through gauge-invariant relations."""

    reference_qp = parse_qp_canonical_tables(reference_path)
    current_qp = parse_qp_canonical_tables(current_path)
    invariant_tolerances = {
        "candidate_sp_energy": 1.1e-6,
        "candidate_qp_abs": 1.0e-6,
        "candidate_eqpmin": 5.0e-8,
        "canonical_qp_relation": 1.1e-6,
        "qp_decay_scale": 2.0e-7,
        "decay_covariance": 5.0e-7,
        "shell_gap": 5.0e-6,
        "ala_cross_run": 3.0e-4,
    }

    def proton_table(result: dict[str, Any]) -> dict[str, Any]:
        matches = [
            table
            for table in result["blocking_candidate_tables"]
            if table["species"] == "proton"
        ]
        if len(matches) != 1 or not matches[0]["rows"]:
            raise OracleError("run_000011 requires one populated proton table")
        return matches[0]

    def scientific_view(
        payload: dict[str, Any], role: str
    ) -> tuple[dict[str, Any], list[dict[str, Any]], list[str]]:
        view = copy.deepcopy(payload)
        controls: list[dict[str, Any]] = []
        violations: list[str] = []
        for index, result in enumerate(view["results"]):
            pairing = float(
                result["fields"]["pairing_energy"]["values"]["protons"]
            )
            if abs(pairing) >= CANONICAL_PAIRING_ENERGY_THRESHOLD:
                raise OracleError(
                    f"run_000011 proton pairing is not collapsed: "
                    f"{role}[{index}]={pairing}"
                )
            ala = float(result["fields"]["lambda_ala"].pop("protons"))
            alast = float(result["fields"]["lambda_alast"]["protons"])
            table = proton_table(result)
            eqpmin = float(table.pop("eqpmin"))
            minimum_qp = min(float(row["qp_energy"]) for row in table["rows"])
            eqpmin_residual = eqpmin - minimum_qp
            table["eqpmin_candidate_residual"] = eqpmin_residual
            if abs(eqpmin_residual) > invariant_tolerances["candidate_eqpmin"]:
                violations.append(
                    f"{role}.result[{index}].eqpmin_residual="
                    f"{eqpmin_residual:.6e}"
                )
            for row_index, row in enumerate(table["rows"]):
                qp_energy = float(row.pop("qp_energy"))
                weighted_energy = float(row.pop("weighted_energy"))
                sp_energy = weighted_energy + ala
                qp_residual = qp_energy - abs(weighted_energy)
                row["sp_energy_from_weighted"] = sp_energy
                row["qp_abs_weighted_residual"] = qp_residual
                if abs(qp_residual) > invariant_tolerances["candidate_qp_abs"]:
                    violations.append(
                        f"{role}.result[{index}].candidate[{row_index}]"
                        f".qp_abs_residual={qp_residual:.6e}"
                    )
            decay = None
            if "hfb_decay_constants" in result["fields"]:
                decay = float(
                    result["fields"]["hfb_decay_constants"].pop("protons")
                )
            controls.append(
                {
                    "ala": ala,
                    "alast": alast,
                    "eqpmin": eqpmin,
                    "proton_decay": decay,
                }
            )
        return view, controls, violations

    def qp_view(
        payload: dict[str, Any],
        controls: list[dict[str, Any]],
        role: str,
    ) -> tuple[dict[str, Any], list[dict[str, float]], list[str]]:
        view = copy.deepcopy(payload)
        view.pop("heading_line", None)
        generations = _qp_generations(view)
        if len(generations) != len(controls):
            raise OracleError(
                f"run_000011 result/QP generation mismatch: "
                f"{role} {len(controls)} != {len(generations)}"
            )
        gaps: list[dict[str, float]] = []
        violations: list[str] = []
        for index, (generation, control) in enumerate(zip(generations, controls)):
            generation.pop("heading_line", None)
            ala = control["ala"]
            proton = generation["species"]["protons"]
            for row_index, row in enumerate(proton["quasiparticle"]["rows"]):
                values = row["values"]
                qp_energy = float(values.pop("qp_energy"))
                weighted_energy = float(values.pop("weighted_energy"))
                decay = float(values.pop("decay"))
                sp_energy = weighted_energy + ala
                qp_residual = qp_energy - abs(weighted_energy)
                decay_denominator = abs(qp_energy - ala)
                if decay_denominator == 0.0:
                    raise OracleError(
                        f"run_000011 zero QP decay denominator: "
                        f"{role}[{index}][{row_index}]"
                    )
                values["sp_energy_from_weighted"] = sp_energy
                values["qp_abs_weighted_residual"] = qp_residual
                values["decay_scale"] = decay**2 / decay_denominator
                if abs(qp_residual) > invariant_tolerances["candidate_qp_abs"]:
                    violations.append(
                        f"{role}.generation[{index}].qp[{row_index}]"
                        f".qp_abs_residual={qp_residual:.6e}"
                    )
            occupied: list[float] = []
            empty: list[float] = []
            for row_index, row in enumerate(proton["canonical"]["rows"]):
                values = row["values"]
                v2 = float(values["v2"])
                if v2 not in {0.0, 1.0}:
                    raise OracleError(
                        f"run_000011 non-binary proton occupation: "
                        f"{role}[{index}][{row_index}]={v2}"
                    )
                sp_energy = float(values["canonical_sp_energy"])
                canonical_qp = float(values.pop("canonical_qp_energy"))
                relation_residual = canonical_qp - (
                    abs(sp_energy - ala) + ala
                )
                values["canonical_qp_relation_residual"] = relation_residual
                if (
                    abs(relation_residual)
                    > invariant_tolerances["canonical_qp_relation"]
                ):
                    violations.append(
                        f"{role}.generation[{index}].canonical[{row_index}]"
                        f".qp_relation_residual={relation_residual:.6e}"
                    )
                (occupied if v2 == 1.0 else empty).append(sp_energy)
            if not occupied or not empty:
                raise OracleError(
                    f"run_000011 incomplete collapsed proton spectrum: "
                    f"{role}[{index}]"
                )
            lower = max(occupied)
            upper = min(empty)
            if not (
                lower - invariant_tolerances["shell_gap"]
                <= ala
                <= upper + invariant_tolerances["shell_gap"]
            ):
                violations.append(
                    f"{role}.generation[{index}].ala_outside_gap="
                    f"{lower:.6f}<={ala:.6f}<={upper:.6f}"
                )
            gaps.append({"occupied_max": lower, "ala": ala, "empty_min": upper})
        return view, gaps, violations

    try:
        reference_view, reference_controls, reference_violations = scientific_view(
            reference, "reference"
        )
        current_view, current_controls, current_violations = scientific_view(
            current, "current"
        )
        scientific = compare_payload(reference_view, current_view, abs_tol=abs_tol)
        reference_qp_generations = _qp_generations(reference_qp)
        current_qp_generations = _qp_generations(current_qp)
        if not reference_qp_generations and not current_qp_generations:
            reference_gaps = []
            current_gaps = []
            reference_qp_violations = []
            current_qp_violations = []
            qp_tables = {
                "passed": True,
                "enforced": False,
                "reason": "channel contains no printed QP/canonical tables",
                "max_abs_diff": 0.0,
                "compared_numeric_values": 0,
                "mismatch_count": 0,
                "mismatches": [],
            }
        else:
            if not reference_qp_generations or not current_qp_generations:
                raise OracleError("run_000011 QP table presence mismatch")
            reference_qp_view, reference_gaps, reference_qp_violations = qp_view(
                reference_qp, reference_controls, "reference"
            )
            current_qp_view, current_gaps, current_qp_violations = qp_view(
                current_qp, current_controls, "current"
            )

            def qp_tolerance(location: str) -> float:
                if location.endswith(".values.gap") or location.endswith(
                    ".values.overlap"
                ):
                    return DEFAULT_QP_CANONICAL_COARSE_TOL
                if location.endswith(".canonical_qp_relation_residual"):
                    return invariant_tolerances["canonical_qp_relation"]
                if location.endswith(".sp_energy_from_weighted"):
                    return invariant_tolerances["candidate_sp_energy"]
                if location.endswith(".decay_scale"):
                    return invariant_tolerances["qp_decay_scale"]
                return abs_tol

            qp_tables = _compare_payload_with_tolerance_selector(
                reference_qp_view, current_qp_view, qp_tolerance
            )
        decay_mismatches: list[str] = []
        decay_max_diff = 0.0
        decay_values = 0
        for index, (reference_control, current_control) in enumerate(
            zip(reference_controls, current_controls)
        ):
            reference_decay = reference_control["proton_decay"]
            current_decay = current_control["proton_decay"]
            if reference_decay is None and current_decay is None:
                continue
            if reference_decay is None or current_decay is None:
                decay_mismatches.append(
                    f"result[{index}]: proton decay presence mismatch"
                )
                continue
            expected_current = reference_decay * math.sqrt(
                current_control["eqpmin"] / reference_control["eqpmin"]
            )
            difference = abs(current_decay - expected_current)
            decay_values += 1
            decay_max_diff = max(decay_max_diff, difference)
            if difference > invariant_tolerances["decay_covariance"]:
                decay_mismatches.append(
                    f"result[{index}]: decay covariance abs_diff="
                    f"{difference:.6e}"
                )
        gauge_shift_mismatches = []
        for index, (reference_control, current_control) in enumerate(
            zip(reference_controls, current_controls)
        ):
            gauge_shift = current_control["ala"] - reference_control["ala"]
            if abs(gauge_shift) > invariant_tolerances["ala_cross_run"]:
                gauge_shift_mismatches.append(
                    f"result[{index}]: ala cross-run shift="
                    f"{gauge_shift:.6e} exceeds "
                    f"{invariant_tolerances['ala_cross_run']:.6e}"
                )
        invariant_mismatches = [
            *reference_violations,
            *current_violations,
            *reference_qp_violations,
            *current_qp_violations,
            *decay_mismatches,
            *gauge_shift_mismatches,
        ]
    except (KeyError, TypeError, ValueError, OracleError, ZeroDivisionError) as exc:
        scientific = {
            "passed": False,
            "max_abs_diff": math.inf,
            "compared_numeric_values": 0,
            "mismatch_count": 1,
            "mismatches": [str(exc)],
        }
        qp_tables = dict(scientific)
        reference_controls = []
        current_controls = []
        reference_gaps = []
        current_gaps = []
        decay_mismatches = []
        decay_max_diff = math.inf
        decay_values = 0
        gauge_shift_mismatches = []
        invariant_mismatches = [str(exc)]

    invariants = {
        "passed": not invariant_mismatches,
        "mismatch_count": len(invariant_mismatches),
        "mismatches": invariant_mismatches[:20],
        "decay_compared_values": decay_values,
        "decay_max_abs_diff": decay_max_diff,
        "reference_controls": reference_controls,
        "current_controls": current_controls,
        "reference_shell_gaps": reference_gaps,
        "current_shell_gaps": current_gaps,
        "numeric_tolerances": invariant_tolerances,
    }
    mismatches = [
        *(f"scientific_fields: {value}" for value in scientific["mismatches"]),
        *(f"qp_canonical_tables: {value}" for value in qp_tables["mismatches"]),
        *(f"collapsed_proton_invariants: {value}" for value in invariant_mismatches),
    ]
    return {
        "passed": bool(
            scientific["passed"] and qp_tables["passed"] and invariants["passed"]
        ),
        "max_abs_diff": max(
            scientific["max_abs_diff"],
            qp_tables["max_abs_diff"],
            decay_max_diff,
        ),
        "compared_numeric_values": (
            scientific["compared_numeric_values"]
            + qp_tables["compared_numeric_values"]
            + decay_values
        ),
        "mismatch_count": (
            scientific["mismatch_count"]
            + qp_tables["mismatch_count"]
            + len(invariant_mismatches)
        ),
        "mismatches": mismatches[:20],
        "scientific_fields": scientific,
        "qp_canonical_tables": qp_tables,
        "collapsed_proton_invariants": invariants,
        "archive_semantic_policy": {
            "id": "run000011_collapsed_proton_gauge_v1",
            "scope": "archive_only",
            "gauge_owner": "lambda_alast_and_single_particle_spectrum",
            "candidate_identity_and_order": "strict",
            "density_contract": "independent_exact_coordinates_and_5e-7_values",
            "numeric_tolerances": invariant_tolerances,
        },
    }


def compare_run000016_archive_pass1_scientific_channel(
    reference_path: Path,
    current_path: Path,
    reference: dict[str, Any],
    current: dict[str, Any],
    *,
    abs_tol: float,
) -> dict[str, Any]:
    """Compare even-even run-16 pass-1 candidate diagnostics by identity."""

    for role, path in (("reference", reference_path), ("current", current_path)):
        phases = parse_named_phases(path)
        if any(
            phase["blocking_candidates"]
            or phase["blocking_history"]
            or phase["selected_blocks"]
            for phase in phases
        ):
            raise OracleError(
                "run_000016 archive candidate-rank policy requires an "
                f"unblocked phase history: {role}"
            )

    def core_view(payload: dict[str, Any]) -> dict[str, Any]:
        view = copy.deepcopy(payload)
        for result in view["results"]:
            del result["blocking_candidate_tables"]
        return view

    core_comparison = compare_payload(
        core_view(reference), core_view(current), abs_tol=abs_tol
    )
    candidate_comparisons: list[dict[str, Any]] = []
    for index, (reference_result, current_result) in enumerate(
        zip(reference["results"], current["results"])
    ):
        candidate = compare_candidate_tables_by_physical_identity(
            reference_result["blocking_candidate_tables"],
            current_result["blocking_candidate_tables"],
            abs_tol=abs_tol,
        )
        candidate["result_index"] = index
        candidate_comparisons.append(candidate)

    result_counts_match = len(reference["results"]) == len(current["results"])
    candidate_passed = bool(
        result_counts_match
        and all(value["passed"] for value in candidate_comparisons)
    )
    candidate_mismatch_count = sum(
        value["mismatch_count"] for value in candidate_comparisons
    )
    candidate_mismatches = [
        f"result[{value['result_index']}]: {mismatch}"
        for value in candidate_comparisons
        for mismatch in value["mismatches"]
    ]
    if not result_counts_match:
        candidate_mismatch_count += 1
        candidate_mismatches.insert(
            0,
            "result count prevents complete blocking-candidate comparison: "
            f"{len(reference['results'])} != {len(current['results'])}",
        )
    mismatches = [
        *(f"scientific_fields: {value}" for value in core_comparison["mismatches"]),
        *(f"blocking_candidates: {value}" for value in candidate_mismatches),
    ]
    return {
        "passed": bool(core_comparison["passed"] and candidate_passed),
        "max_abs_diff": max(
            core_comparison["max_abs_diff"],
            max(
                (value["max_abs_diff"] for value in candidate_comparisons),
                default=0.0,
            ),
        ),
        "compared_numeric_values": (
            core_comparison["compared_numeric_values"]
            + sum(
                value["compared_numeric_values"]
                for value in candidate_comparisons
            )
        ),
        "mismatch_count": (
            core_comparison["mismatch_count"] + candidate_mismatch_count
        ),
        "mismatches": mismatches[:20],
        "scientific_fields": core_comparison,
        "blocking_candidate_tables": candidate_comparisons,
        "archive_semantic_policy": {
            "id": "run000016_even_even_candidate_identity_v1",
            "scope": "archive_only_pass1",
            "identity": ["species", "block", "state", "global_index"],
            "ignored_field": "candidate_index",
            "unblocked_phase_history_required": True,
        },
    }


def compare_standard_channel(
    reference_path: Path,
    current_path: Path,
    *,
    energy_tol: float = DEFAULT_ENERGY_TOL,
    observable_tol: float = DEFAULT_OBSERVABLE_TOL,
    row_policy: str = "none",
    row_numeric_tol: float = DEFAULT_ROW_NUMERIC_TOL,
    case_name: str | None = None,
) -> dict[str, Any]:
    result: dict[str, Any] = {
        "reference_path": str(reference_path),
        "current_path": str(current_path),
        "passed": False,
    }
    if not reference_path.is_file() or not current_path.is_file():
        result["reason"] = (
            f"missing standard channel: reference={reference_path.is_file()} "
            f"current={current_path.is_file()}"
        )
        return result
    try:
        reference_energy, reference_energy_kind = parse_total_energy(reference_path)
        current_energy, current_energy_kind = parse_total_energy(current_path)
        energy_diff = abs(reference_energy - current_energy)
        reference_text = reference_path.read_text(errors="replace")
        current_text = current_path.read_text(errors="replace")
        completion_ok = (
            COMPLETION_MARKER in reference_text and COMPLETION_MARKER in current_text
        )
        reference_scientific = parse_scientific_channel(reference_path)
        current_scientific = parse_scientific_channel(current_path)
        reference_qp = parse_qp_canonical_tables(reference_path)
        current_qp = parse_qp_canonical_tables(current_path)

        def archive_qp_tolerance(location: str) -> float:
            if location.endswith(".values.gap") or location.endswith(
                ".values.overlap"
            ):
                return DEFAULT_QP_CANONICAL_COARSE_TOL
            if case_name == "run_000001":
                final_generation = len(_qp_generations(reference_qp)) - 1
                final_proton_prefix = (
                    f"root.generations[{final_generation}].species.protons."
                )
                if location.startswith(final_proton_prefix):
                    if location.endswith(".values.canonical_qp_energy"):
                        return 1.5e-5
                    if location.endswith(".values.qp_energy") or location.endswith(
                        ".values.weighted_energy"
                    ):
                        return 1.0e-5
            run7_null_state_fields = {
                "root.generations[0].species.neutrons.canonical.rows.203"
                ".values.canonical_qp_energy",
                "root.generations[0].species.neutrons.canonical.rows.203"
                ".values.canonical_sp_energy",
            }
            if case_name == "run_000007" and location in run7_null_state_fields:
                return 2.0e-5
            return observable_tol
        if (
            row_policy == "none"
            and case_name == "run_000001"
        ):
            observable_comparison = compare_run000001_archive_scientific_channel(
                reference_path,
                current_path,
                reference_scientific,
                current_scientific,
                abs_tol=observable_tol,
            )
        elif (
            row_policy == "none"
            and case_name in {
                "run_000006",
                "run_000007",
                "run_000008",
                "run_000013",
            }
            and reference_path.name == "thoout.dat"
        ):
            full_qp_cases = {
                "run_000006",
                "run_000007",
                "run_000008",
                "run_000013",
            }
            assert case_name is not None

            def paired_qp_tolerance(location: str) -> float:
                if location.endswith(".values.gap") or location.endswith(
                    ".values.overlap"
                ):
                    return DEFAULT_QP_CANONICAL_COARSE_TOL
                run7_null_state_fields = {
                    "root.generations[0].species.neutrons.canonical.rows.203"
                    ".values.canonical_qp_energy",
                    "root.generations[0].species.neutrons.canonical.rows.203"
                    ".values.canonical_sp_energy",
                }
                if case_name == "run_000007" and location in run7_null_state_fields:
                    return 2.0e-5
                return observable_tol

            observable_comparison = (
                compare_archive_paired_canonical_scientific_channel(
                    reference_path,
                    current_path,
                    reference_scientific,
                    current_scientific,
                    abs_tol=observable_tol,
                    paired_species=("neutrons", "protons"),
                    policy_id=(
                        f"{case_name.replace('_', '')}_paired_canonical_archive_v1"
                    ),
                    enforce_full_qp_tables=case_name in full_qp_cases,
                    qp_tolerance_for_location=paired_qp_tolerance,
                    qp_tolerance_profile=(
                        "run7_neutron_index203_null_state_v1"
                        if case_name == "run_000007"
                        else "default"
                    ),
                )
            )
            if case_name == "run_000007":
                covariance = compare_run000007_archive_null_state_covariance(
                    reference_path, current_path
                )
                qp_tables = observable_comparison["qp_canonical_tables"]
                qp_tables["null_state_energy_covariance"] = covariance
                qp_tables["passed"] = bool(
                    qp_tables["passed"] and covariance["passed"]
                )
                qp_tables["mismatch_count"] += covariance["mismatch_count"]
                qp_tables["mismatches"] = [
                    *qp_tables["mismatches"],
                    *(
                        f"null_state_energy_covariance: {value}"
                        for value in covariance["mismatches"]
                    ),
                ][:20]
                observable_comparison["passed"] = bool(
                    observable_comparison["passed"] and covariance["passed"]
                )
                observable_comparison["mismatch_count"] += covariance[
                    "mismatch_count"
                ]
                observable_comparison["mismatches"] = [
                    *observable_comparison["mismatches"],
                    *(
                        f"qp_canonical_tables.null_state_energy_covariance: "
                        f"{value}"
                        for value in covariance["mismatches"]
                    ),
                ][:20]
        elif (
            row_policy == "none"
            and case_name == "run_000011"
        ):
            observable_comparison = compare_run000011_archive_scientific_channel(
                reference_path,
                current_path,
                reference_scientific,
                current_scientific,
                abs_tol=observable_tol,
            )
        elif (
            row_policy == "none"
            and case_name == "run_000015"
            and reference_path.name == "thoout.dat"
        ):
            observable_comparison = compare_run000015_archive_scientific_channel(
                reference_path,
                current_path,
                reference_scientific,
                current_scientific,
                abs_tol=observable_tol,
            )
        elif (
            row_policy == "none"
            and case_name == "run_000016"
            and reference_path.name == "hfbtho.out"
        ):
            observable_comparison = (
                compare_run000016_archive_pass1_scientific_channel(
                    reference_path,
                    current_path,
                    reference_scientific,
                    current_scientific,
                    abs_tol=observable_tol,
                )
            )
        else:
            reference_scientific_core = copy.deepcopy(reference_scientific)
            current_scientific_core = copy.deepcopy(current_scientific)
            reference_scientific_core.pop("qp_generation_summaries", None)
            current_scientific_core.pop("qp_generation_summaries", None)
            observable_comparison = compare_payload(
                reference_scientific_core,
                current_scientific_core,
                abs_tol=observable_tol,
            )
        semantic_contract: dict[str, Any] = {"enforced": False, "passed": True}
        semantics_ok = True
        if case_name == "run_000016":
            reference_semantics = validate_run000016_lipkin_nogami_semantics(
                reference_path
            )
            current_semantics = validate_run000016_lipkin_nogami_semantics(
                current_path
            )
            semantics_ok = bool(
                reference_semantics["passed"] and current_semantics["passed"]
            )
            semantic_contract = {
                "enforced": True,
                "passed": semantics_ok,
                "reference": reference_semantics,
                "current": current_semantics,
            }
        if row_policy == "strict":
            qp_canonical_comparison = compare_standard_qp_generations(
                reference_scientific,
                current_scientific,
                reference_qp,
                current_qp,
                abs_tol=observable_tol,
                coarse_abs_tol=observable_tol,
            )
            qp_canonical_ok = bool(qp_canonical_comparison["passed"])
            row_comparison = compare_iteration_rows_numeric(
                reference_path, current_path, abs_tol=row_numeric_tol
            )
            row_status = row_comparison["status"]
            row_reason = row_comparison["reason"]
            rows_ok = bool(row_comparison["passed"])
            phase_comparison = compare_named_phases(
                reference_path,
                current_path,
                row_numeric_tol=row_numeric_tol,
            )
            phases_ok = bool(phase_comparison["passed"] and semantics_ok)
            phase_comparison["semantic_contract"] = semantic_contract
        elif row_policy == "none":
            if (
                case_name in {"run_000001", "run_000011"}
                or (
                    case_name == "run_000007"
                    and reference_path.name == "thoout.dat"
                )
            ):
                qp_canonical_comparison = observable_comparison[
                    "qp_canonical_tables"
                ]
                qp_canonical_comparison["enforced"] = bool(
                    _qp_generations(reference_qp) or _qp_generations(current_qp)
                )
            elif (
                case_name == "run_000016"
                and reference_path.name == "thoout.dat"
            ):
                qp_canonical_comparison = (
                    compare_run000016_archive_pass2_qp_tables(
                        reference_qp, current_qp
                    )
                )
                qp_canonical_comparison["enforced"] = True
            else:
                qp_canonical_comparison = compare_standard_qp_generations(
                    reference_scientific,
                    current_scientific,
                    reference_qp,
                    current_qp,
                    abs_tol=observable_tol,
                    tolerance_for_location=archive_qp_tolerance,
                )
            qp_canonical_ok = bool(qp_canonical_comparison["passed"])
            row_status = "not_enforced"
            row_reason = "archive trajectories are phase/compiler dependent"
            rows_ok = True
            phases_ok = semantics_ok
            row_comparison = {
                "enforced": False,
                "numeric_tolerance": row_numeric_tol,
            }
            phase_comparison = {
                "enforced": bool(semantic_contract["enforced"]),
                "trajectory_rows_enforced": False,
                "reference_phase_names": [
                    phase["phase"] for phase in parse_named_phases(reference_path)
                ],
                "current_phase_names": [
                    phase["phase"] for phase in parse_named_phases(current_path)
                ],
                "semantic_contract": semantic_contract,
            }
        else:
            raise OracleError(f"unknown row policy: {row_policy}")
        result.update(
            {
                "reference_energy": reference_energy,
                "current_energy": current_energy,
                "reference_energy_kind": reference_energy_kind,
                "current_energy_kind": current_energy_kind,
                "energy_abs_diff": energy_diff,
                "energy_tolerance": energy_tol,
                "completion_ok": completion_ok,
                "reference_rows": len(gogny_truth_set.raw_iteration_rows(reference_path)),
                "current_rows": len(gogny_truth_set.raw_iteration_rows(current_path)),
                "rows_status": row_status,
                "rows_reason": row_reason,
                "rows": row_comparison,
                "phase_trajectory": phase_comparison,
                "qp_canonical_tables": qp_canonical_comparison,
                "semantic_contract": semantic_contract,
                "observables": observable_comparison,
                "reference_result_count": len(reference_scientific["results"]),
                "current_result_count": len(current_scientific["results"]),
            }
        )
        result["passed"] = bool(
            completion_ok
            and reference_energy_kind == current_energy_kind
            and energy_diff <= energy_tol
            and rows_ok
            and phases_ok
            and qp_canonical_ok
            and observable_comparison["passed"]
        )
    except (OSError, OracleError, ValueError, KeyError, TypeError) as exc:
        result["reason"] = str(exc)
    return result


def qp_canonical_table_summary(payload: dict[str, Any]) -> dict[str, Any]:
    summary: dict[str, Any] = {"present": payload["present"], "species": {}}
    for species in ("neutrons", "protons"):
        qp = payload["species"][species]["quasiparticle"]
        canonical = payload["species"][species]["canonical"]
        summary["species"][species] = {
            "quasiparticle_present": qp["present"],
            "quasiparticle_rows": len(qp["rows"]),
            "canonical_present": canonical["present"],
            "canonical_rows": len(canonical["rows"]),
            "canonical_sum_energy_v2": canonical["sum_energy_v2"],
        }
    return summary


def payload_summary(kind: str, payload: dict[str, Any]) -> dict[str, Any]:
    if kind == "projection":
        return {
            "amp_on": payload["amp_on"],
            "pnp_on": payload["pnp_on"],
            "rotational_mesh_rows": len(payload["rotational_mesh"]),
            "gauge_mesh_rows": len(payload["gauge_mesh"]),
            "angular_content_rows": len(payload["angular_content"]),
            "particle_content_rows": len(payload["particle_content"]),
            "component_sectors": [
                {
                    "sector": table["sector"],
                    "component_rows": len(table["components"]),
                }
                for table in payload["component_tables"]
            ],
            "projected_energies": payload["projected_energies"],
        }
    if kind == "density":
        return {
            "row_count": payload["row_count"],
            "column_count": payload["column_count"],
            "first_row": payload["values"][0],
            "last_row": payload["values"][-1],
        }
    if kind == "collective_fission":
        return {
            "zpe": payload["zpe"],
            "inertia_keys": sorted(payload["inertia"]),
            "metric_keys": sorted(payload["metric"]),
            "fragment_keys": sorted(payload["fragments"]),
        }
    if kind == "pairing_regularization":
        return {
            "active": payload["active"],
            "couplings": payload["couplings"],
            "ala": payload["ala"],
            "alast": payload["alast"],
            "delta_and_window": payload["delta_and_window"],
            "pairing_energy": payload["pairing_energy"],
            "qp_canonical_tables": qp_canonical_table_summary(
                payload["qp_canonical_tables"]
            ),
        }
    if kind == "lipkin_nogami":
        return {
            "couplings": payload["couplings"],
            "ala": payload["ala"],
            "alast": payload["alast"],
            "delta_and_window": payload["delta_and_window"],
            "pairing_energy": payload["pairing_energy"],
            "lambda2": payload["lambda2"],
            "energies": payload["energies"],
            "qp_total_energy": payload["qp_total_energy"],
            "corrected_total_energy": payload["corrected_total_energy"],
            "corrected_observables": payload["corrected_observables"],
            "iteration_feedback_count": len(payload["iteration_feedback"]),
            "iteration_feedback_first": payload["iteration_feedback"][0],
            "iteration_feedback_last": payload["iteration_feedback"][-1],
            "qp_canonical_tables": qp_canonical_table_summary(
                payload["qp_canonical_tables"]
            ),
        }
    raise OracleError(f"unknown artifact kind: {kind}")


def inventory_case(case: CaseSpec) -> dict[str, Any]:
    contracts: list[dict[str, Any]] = []
    for contract in case.contracts:
        artifact_path = case.reference_dir / contract.artifact
        payload = ARTIFACT_PARSERS[contract.kind](artifact_path)
        contracts.append(
            {
                "kind": contract.kind,
                "artifact": contract.artifact,
                "current_artifact": contract.current_artifact,
                "source_pass": contract.source_pass,
                "archive_comparison_profile": (
                    RUN000016_ARCHIVE_PASS2_PROFILE_SPEC
                    if contract.archive_comparison_profile
                    == RUN000016_ARCHIVE_PASS2_PROFILE_ID
                    else None
                ),
                "sha256": file_sha256(artifact_path),
                "summary": payload_summary(contract.kind, payload),
            }
        )
    return {
        "name": case.name,
        "family": case.family,
        "gpu_expectation": case.gpu_expectation,
        "gpu_pass_expectations": _resolved_gpu_pass_expectations(case),
        "gpu_stage_contracts": {
            pass_name: _gpu_stage_contract_payloads(
                case.gpu_stage_contracts[pass_name]
            )
            for pass_name, _ in PASS_DEFINITIONS
        },
        "namelist": str(case.namelist),
        "namelist_sha256": file_sha256(case.namelist),
        "metadata": parse_namelist_semantics(case.namelist),
        "channels": {
            artifact: summarize_channel(case.reference_dir / artifact)
            for artifact in STANDARD_ARTIFACTS
        },
        "contracts": contracts,
    }


def archive_inventory(manifest: OracleManifest, cases: Iterable[CaseSpec]) -> dict[str, Any]:
    selected = list(cases)
    return {
        "schema_version": 2,
        "generated_at": utc_now(),
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "archive_provenance": manifest.archive_provenance,
        "channel_policy": "hfbtho.out and thoout.dat are independent reference channels",
        "case_count": len(selected),
        "cases": [inventory_case(case) for case in selected],
    }


def _manifest_reference_base(manifest: OracleManifest) -> Path:
    if not manifest.cases:
        raise OracleError("reference16 manifest contains no archive cases")
    reference_base = manifest.cases[0].reference_dir.parent.resolve()
    if any(case.reference_dir.parent.resolve() != reference_base for case in manifest.cases):
        raise OracleError("reference16 archive cases do not share one reference_base")
    return reference_base


def _capture_pinned_archive_state(manifest: OracleManifest) -> dict[str, Any]:
    """Capture the exact manifest-pinned archive inventory without writing it."""
    reference_base = _manifest_reference_base(manifest)
    expected_cases = [case.name for case in manifest.cases]
    if not reference_base.is_dir() or reference_base.is_symlink():
        raise OracleError(f"golden archive base is not a physical directory: {reference_base}")
    base_entries = list(reference_base.iterdir())
    invalid_base_entries = sorted(
        entry.name for entry in base_entries if entry.is_symlink() or not entry.is_dir()
    )
    actual_cases = sorted(entry.name for entry in base_entries)
    if invalid_base_entries or actual_cases != sorted(expected_cases):
        raise OracleError(
            "golden archive top-level inventory changed: "
            f"invalid={invalid_base_entries} "
            f"missing={sorted(set(expected_cases) - set(actual_cases))} "
            f"extra={sorted(set(actual_cases) - set(expected_cases))}"
        )

    cases: dict[str, Any] = {}
    for case in manifest.cases:
        if not case.reference_dir.is_dir() or case.reference_dir.is_symlink():
            raise OracleError(
                f"{case.name}: golden archive case is not a physical directory"
            )
        entries = list(case.reference_dir.iterdir())
        invalid_entries = sorted(
            entry.name
            for entry in entries
            if entry.is_symlink() or not entry.is_file()
        )
        actual_artifacts = {entry.name for entry in entries}
        expected_artifacts = set(case.hashes)
        if invalid_entries or actual_artifacts != expected_artifacts:
            raise OracleError(
                f"{case.name}: golden archive inventory changed: "
                f"invalid={invalid_entries} "
                f"missing={sorted(expected_artifacts - actual_artifacts)} "
                f"extra={sorted(actual_artifacts - expected_artifacts)}"
            )
        artifacts: dict[str, Any] = {}
        for artifact in sorted(expected_artifacts):
            path = case.reference_dir / artifact
            digest = file_sha256(path)
            expected_digest = case.hashes[artifact]
            if digest != expected_digest:
                raise OracleError(
                    f"{case.name}/{artifact}: golden archive hash changed: "
                    f"expected={expected_digest} actual={digest}"
                )
            artifacts[artifact] = {
                "sha256": digest,
                "size_bytes": path.stat().st_size,
            }
        cases[case.name] = {"artifacts": artifacts}
    return {
        "reference_base": str(reference_base),
        "case_names": expected_cases,
        "cases": cases,
    }


def _verify_pinned_archive_unchanged(
    manifest: OracleManifest, before: dict[str, Any], *, context: str
) -> None:
    try:
        after = _capture_pinned_archive_state(manifest)
    except (OSError, OracleError) as exc:
        raise OracleError(
            f"golden archive immutability violation after {context}: {exc}"
        ) from exc
    if after != before:
        raise OracleError(
            f"golden archive immutability violation after {context}: "
            "pinned inventory state changed"
        )


def _physical_destination(path: Path) -> tuple[Path, Path]:
    """Return a realpath candidate and its nearest existing physical ancestor."""
    absolute = Path(os.path.abspath(os.fspath(path)))
    physical = Path(os.path.realpath(os.fspath(absolute)))
    existing = physical
    while not existing.exists():
        parent = existing.parent
        if parent == existing:
            raise OracleError(f"cannot resolve an existing ancestor for output: {path}")
        existing = parent
    try:
        existing = existing.resolve(strict=True)
    except OSError as exc:
        raise OracleError(f"cannot resolve output destination {path}: {exc}") from exc
    return physical, existing


def _assert_destination_outside_archive(
    manifest: OracleManifest, destination: Path, *, option: str
) -> None:
    """Reject direct, symlinked, case-aliased, and not-yet-created archive paths."""
    reference_base = _manifest_reference_base(manifest)
    physical, nearest_existing = _physical_destination(destination)
    try:
        physical.relative_to(reference_base)
    except ValueError:
        pass
    else:
        raise OracleError(
            f"{option} must be outside immutable golden archive {reference_base}: "
            f"{destination}"
        )

    # samefile closes case-alias and bind/symlink alias gaps which lexical
    # realpath containment alone cannot reliably detect on every workspace FS.
    archive_anchors = (reference_base, *(case.reference_dir for case in manifest.cases))
    for ancestor in (nearest_existing, *nearest_existing.parents):
        if not ancestor.exists():
            continue
        for anchor in archive_anchors:
            try:
                aliases_archive = os.path.samefile(ancestor, anchor)
            except OSError as exc:
                raise OracleError(
                    f"cannot prove {option} is outside the golden archive: {exc}"
                ) from exc
            if aliases_archive:
                raise OracleError(
                    f"{option} resolves inside immutable golden archive "
                    f"{reference_base}: {destination}"
                )


def _verified_build_provenance(
    executable: Path,
    backend: str,
    *,
    allow_unverified: bool,
    require_correctness_configuration: bool = True,
) -> dict[str, Any]:
    executable = executable.resolve()
    if not executable.is_file():
        raise OracleError(f"missing {backend} executable: {executable}")
    manifest_path = hfbtho_build_manifest.manifest_path_for_executable(executable)
    try:
        build_manifest = hfbtho_build_manifest.load_verified_manifest(
            manifest_path,
            root=ROOT,
            binary=executable,
            expected_build_kind=backend,
        )
    except (OSError, ValueError, hfbtho_build_manifest.BuildManifestError) as exc:
        if not allow_unverified:
            raise OracleError(
                f"{backend} build provenance rejected for {executable}: {exc}; "
                "use --allow-unverified-build-provenance only for a recorded diagnostic run"
            ) from exc
        return {
            "status": "unverified_override",
            "reason": str(exc),
            "manifest_path": str(manifest_path),
            "executable_path": str(executable),
            "executable_sha256": file_sha256(executable),
            "openmp_oracle_policy": {
                "status": (
                    "unverified_diagnostic_override"
                    if require_correctness_configuration
                    else "unverified_benchmark_override"
                ),
                "enforced_for_campaign": require_correctness_configuration,
                "required_USE_OPENMP": ORACLE_USE_OPENMP,
                "required_OMP_NUM_THREADS": ORACLE_OMP_NUM_THREADS,
                "projection_openmp_build_role": "benchmark_only",
            },
        }
    use_openmp = build_manifest["build_config"].get("USE_OPENMP")
    if (
        require_correctness_configuration
        and use_openmp != ORACLE_USE_OPENMP
        and not allow_unverified
    ):
        raise OracleError(
            f"{backend} build provenance rejected for {executable}: reference16 "
            f"correctness oracle requires USE_OPENMP={ORACLE_USE_OPENMP}, "
            f"manifest records {use_openmp!r}; projection-only OpenMP builds "
            "are benchmark-only; "
            "use --allow-unverified-build-provenance only for a recorded diagnostic run"
        )
    openmp_policy = {
        "status": (
            "verified"
            if use_openmp == ORACLE_USE_OPENMP
            else (
                "diagnostic_override"
                if require_correctness_configuration
                else "benchmark_only"
            )
        ),
        "enforced_for_campaign": require_correctness_configuration,
        "manifest_USE_OPENMP": use_openmp,
        "required_USE_OPENMP": ORACLE_USE_OPENMP,
        "required_OMP_NUM_THREADS": ORACLE_OMP_NUM_THREADS,
        "projection_openmp_build_role": "benchmark_only",
    }
    return {
        "status": "verified",
        "reason": "",
        "manifest_path": str(manifest_path),
        "manifest_sha256": file_sha256(manifest_path),
        "manifest_schema": build_manifest["schema"],
        "build_flavor": build_manifest["build_flavor"],
        "build_config": build_manifest["build_config"],
        "build_config_digest": build_manifest["build_config_digest"],
        "compiled_inputs_digest": build_manifest["compiled_inputs_digest"],
        "build_recipe_inputs_digest": build_manifest["build_recipe_inputs_digest"],
        "source": build_manifest["source"],
        "compiler_versions": build_manifest["compiler_versions"],
        "compiler_versions_digest": build_manifest["compiler_versions_digest"],
        "cuda_toolkit": build_manifest["cuda_toolkit"],
        "manifest_binary_sha256": build_manifest["binary_sha256"],
        "executable_path": str(executable),
        "executable_sha256": file_sha256(executable),
        "openmp_oracle_policy": openmp_policy,
    }


def _runtime_accelerator_provenance() -> dict[str, Any]:
    try:
        query = subprocess.run(
            [
                "nvidia-smi",
                "--query-gpu=index,name,driver_version",
                "--format=csv,noheader,nounits",
            ],
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=10,
        )
    except FileNotFoundError:
        return {"status": "unavailable", "reason": "nvidia_smi_not_found"}
    except (OSError, subprocess.SubprocessError):
        return {"status": "unavailable", "reason": "nvidia_smi_probe_failed"}
    if query.returncode != 0:
        return {
            "status": "unavailable",
            "reason": f"nvidia_smi_returncode_{query.returncode}",
        }
    gpus: list[dict[str, Any]] = []
    for raw_line in query.stdout.splitlines():
        parts = [part.strip() for part in raw_line.split(",", 2)]
        if len(parts) != 3 or not parts[0].isdigit():
            return {"status": "unavailable", "reason": "nvidia_smi_query_invalid"}
        if (
            not parts[1]
            or len(parts[1]) > 256
            or any(ord(character) < 32 for character in parts[1])
            or re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,3}", parts[2]) is None
        ):
            return {"status": "unavailable", "reason": "nvidia_smi_query_invalid"}
        gpus.append({"index": int(parts[0]), "model": parts[1], "driver_version": parts[2]})
    if not gpus:
        return {"status": "unavailable", "reason": "no_visible_nvidia_gpu"}

    runtime_visible_version = ""
    try:
        banner = subprocess.run(
            ["nvidia-smi"],
            check=False,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=10,
        )
        if banner.returncode == 0:
            match = re.search(
                r"CUDA Version:\s*([0-9]+(?:\.[0-9]+){1,2})", banner.stdout
            )
            if match is not None:
                runtime_visible_version = match.group(1)
    except (OSError, subprocess.SubprocessError):
        pass
    return {
        "status": "available",
        "runtime_visible_cuda_version": runtime_visible_version,
        "gpus": gpus,
    }


def _current_source_provenance() -> dict[str, object]:
    relevant_inputs = (
        hfbtho_build_manifest.COMMON_COMPILED_INPUTS
        | hfbtho_build_manifest.GPU_COMPILED_INPUTS
        | hfbtho_build_manifest.CPU_COMPILED_INPUTS
        | hfbtho_build_manifest.COMMON_BUILD_RECIPE_INPUTS
        | hfbtho_build_manifest.CPU_BUILD_RECIPE_INPUTS
    )
    try:
        return hfbtho_build_manifest.capture_source_provenance(ROOT, relevant_inputs)
    except hfbtho_build_manifest.BuildManifestError as exc:
        raise OracleError(f"source provenance capture failed: {exc}") from exc


def _relevant_runtime_environment(
    environment: dict[str, str], env_delta: dict[str, str]
) -> dict[str, str]:
    keys = set(env_delta) | SAFE_AMBIENT_RUNTIME_ENV_KEYS
    return {key: environment[key] for key in sorted(keys) if key in environment}


def _validate_gpu_env_overrides(
    overrides: dict[str, str] | None,
) -> dict[str, str]:
    """Validate explicit GPU-only solver switches against both policy catalogs."""
    if not overrides:
        return {}

    normalized: dict[str, str] = {}
    for key, value in overrides.items():
        if not isinstance(key, str) or not isinstance(value, str):
            raise OracleError("--gpu-env keys and values must be strings")
        if key in GPU_ENV_RESERVED_KEYS:
            raise OracleError(f"--gpu-env may not override reserved key {key}")
        if not key.startswith("HFBTHO_"):
            raise OracleError(
                f"--gpu-env key {key!r} is not an HFBTHO solver switch"
            )
        if "\x00" in value:
            raise OracleError(f"--gpu-env value for {key} contains a NUL byte")
        normalized[key] = value

    try:
        registry = json.loads(GPU_ENV_SWITCH_REGISTRY.read_text(encoding="utf-8"))
        policy = json.loads(GPU_ENV_SOLVER_POLICY.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise OracleError(f"unable to load GPU environment policy: {exc}") from exc

    switches = registry.get("switches")
    patterns = policy.get("patterns")
    if not isinstance(switches, dict) or not isinstance(patterns, list):
        raise OracleError("GPU environment registry/policy has an invalid schema")

    for key in sorted(normalized):
        registry_entry = switches.get(key)
        if not isinstance(registry_entry, dict):
            raise OracleError(
                f"--gpu-env key {key!r} is not in the environment switch registry"
            )
        registry_status = registry_entry.get("status")
        if registry_status in GPU_ENV_FORBIDDEN_REGISTRY_STATUSES:
            raise OracleError(
                f"--gpu-env key {key!r} is forbidden by registry status "
                f"{registry_status!r}"
            )

        matching_statuses: set[str] = set()
        for entry in patterns:
            if not isinstance(entry, dict):
                raise OracleError("GPU environment solver policy has an invalid entry")
            pattern = entry.get("pattern")
            status = entry.get("status")
            if not isinstance(pattern, str) or not isinstance(status, str):
                raise OracleError("GPU environment solver policy has an invalid entry")
            try:
                matched = re.fullmatch(pattern, key) is not None
            except re.error as exc:
                raise OracleError(
                    f"GPU environment solver policy has an invalid pattern: {pattern!r}"
                ) from exc
            if matched:
                matching_statuses.add(status)
        if not matching_statuses:
            raise OracleError(
                f"--gpu-env key {key!r} is not covered by the solver environment policy"
            )
        forbidden_statuses = (
            matching_statuses & GPU_ENV_FORBIDDEN_POLICY_STATUSES
        )
        if forbidden_statuses:
            raise OracleError(
                f"--gpu-env key {key!r} is forbidden by solver policy status "
                f"{','.join(sorted(forbidden_statuses))!r}"
            )
    return dict(sorted(normalized.items()))


def parse_gpu_env_overrides(values: list[str] | None) -> dict[str, str]:
    """Parse repeatable ``--gpu-env KEY=VALUE`` command-line options."""
    overrides: dict[str, str] = {}
    for raw in values or []:
        if "=" not in raw:
            raise OracleError(
                f"invalid --gpu-env override {raw!r}; expected KEY=VALUE"
            )
        key, value = raw.split("=", 1)
        if not key or key != key.strip():
            raise OracleError(
                f"invalid --gpu-env override {raw!r}; key must be nonempty "
                "and contain no surrounding whitespace"
            )
        if key in overrides:
            raise OracleError(f"duplicate --gpu-env override for {key}")
        overrides[key] = value
    return _validate_gpu_env_overrides(overrides)


def _runtime_environment(
    case: CaseSpec,
    backend: str,
    run_dir: Path,
    pass_name: str = "pass1",
    gpu_env_overrides: dict[str, str] | None = None,
) -> tuple[dict[str, str], dict[str, str], list[str], Path | None]:
    if pass_name not in {name for name, _ in PASS_DEFINITIONS}:
        raise OracleError(f"unknown oracle pass: {pass_name}")
    validated_gpu_env = _validate_gpu_env_overrides(gpu_env_overrides)
    if backend == "cpu":
        delta = gogny_truth_set.mode_env("cpu-gogny")
        delta["HFBTHO_GOGNY_GPU_CONSTRAINED"] = "0"
        delta["HFBTHO_GPU_MODE"] = "off"
        audit_path = None
    elif backend == "gpu":
        delta = gogny_truth_set.mode_env("gpu-default")
        pass_expectation = _gpu_expectation_for_pass(case, pass_name)
        delta["HFBTHO_GPU_MODE"] = (
            "required"
            if pass_expectation
            in {"device_required", "stage_required", "planned_cpu"}
            else "auto"
        )
        audit_path = (
            run_dir / f"{Path(GPU_AUDIT_FILENAME).stem}.{pass_name}.jsonl"
        ).resolve()
        delta["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
        delta.update(validated_gpu_env)
    else:
        raise OracleError(f"unknown backend: {backend}")
    delta["OMP_NUM_THREADS"] = ORACLE_OMP_NUM_THREADS
    environment, removed = gogny_truth_set.sanitized_run_environment(delta)
    return environment, delta, list(removed), audit_path


def _run_provenance(
    manifest: OracleManifest,
    case: CaseSpec,
    backend: str,
    executable: Path,
    snapshot: Path,
    build: dict[str, Any],
    environment: dict[str, str],
    env_delta: dict[str, str],
    sanitized_keys: list[str],
    audit_path: Path | None,
    pass_name: str,
    pass_role: str,
    gpu_env_overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    relevant_environment = _relevant_runtime_environment(environment, env_delta)
    sorted_delta = dict(sorted(env_delta.items()))
    sorted_sanitized_keys = sorted(sanitized_keys)
    payload = {
        "schema_version": 3,
        "recorded_at": utc_now(),
        "case": case.name,
        "backend": backend,
        "pass": pass_name,
        "pass_role": pass_role,
        "gpu_expectation": case.gpu_expectation,
        "gpu_pass_expectation": _gpu_expectation_for_pass(case, pass_name),
        "gpu_pass_expectations": _resolved_gpu_pass_expectations(case),
        "gpu_stage_contracts": _gpu_stage_contract_payloads(
            case.gpu_stage_contracts[pass_name]
        ),
        "manifest_path": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "reference_provenance": manifest.archive_provenance,
        "reference_dir": str(case.reference_dir),
        "reference_hashes": case.hashes,
        "archived_namelist_path": str(case.namelist),
        "archived_namelist_sha256": file_sha256(case.namelist),
        "copied_namelist_sha256": file_sha256(snapshot.parent / "hfbtho_NAMELIST.dat"),
        "input": {
            "archived_path": str(case.namelist),
            "archived_sha256": file_sha256(case.namelist),
            "executed_copy_path": str(snapshot.parent / "hfbtho_NAMELIST.dat"),
            "executed_copy_sha256": file_sha256(snapshot.parent / "hfbtho_NAMELIST.dat"),
        },
        "original_executable_path": str(executable.resolve()),
        "executed_snapshot_path": str(snapshot),
        "executed_snapshot_sha256": file_sha256(snapshot),
        "binary": {
            "original_path": str(executable.resolve()),
            "original_sha256": file_sha256(executable.resolve()),
            "executed_snapshot_path": str(snapshot),
            "executed_snapshot_sha256": file_sha256(snapshot),
        },
        "build": build,
        "source": _current_source_provenance(),
        "runtime_env_delta": sorted_delta,
        "runtime_env_delta_digest": hfbtho_build_manifest.canonical_digest(sorted_delta),
        "runtime_environment_policy": "reference16-explicit-allowlist-v1",
        "runtime_environment": relevant_environment,
        "runtime_environment_digest": hfbtho_build_manifest.canonical_digest(
            relevant_environment
        ),
        "sanitized_ambient": {
            "hfbtho_key_count": len(sorted_sanitized_keys),
            "hfbtho_key_names_digest": hfbtho_build_manifest.canonical_digest(
                sorted_sanitized_keys
            ),
        },
        "gpu_audit": (
            {
                "status": "planned",
                "path": str(audit_path),
                "expected_schema": GPU_AUDIT_SCHEMA,
                "expected_mode": env_delta["HFBTHO_GPU_MODE"],
                "required_stage_contracts": _gpu_stage_contract_payloads(
                    case.gpu_stage_contracts[pass_name]
                ),
            }
            if audit_path is not None
            else {"status": "not_applicable"}
        ),
        "accelerator_runtime": _runtime_accelerator_provenance(),
        "host": {
            "hostname": platform.node(),
            "platform": platform.platform(),
            "python": sys.version.split()[0],
        },
    }
    if backend == "gpu" and gpu_env_overrides:
        sorted_gpu_env = dict(sorted(gpu_env_overrides.items()))
        payload["gpu_env_overrides"] = sorted_gpu_env
        payload["gpu_env_overrides_digest"] = (
            hfbtho_build_manifest.canonical_digest(sorted_gpu_env)
        )
    return payload


def _gpu_audit_failure(path: Path, expected_mode: str, reason: str) -> dict[str, Any]:
    return {
        "status": "invalid",
        "passed": False,
        "reason": reason,
        "path": str(path),
        "expected_schema": GPU_AUDIT_SCHEMA,
        "expected_mode": expected_mode,
        "record_count": 0,
        "fallback_observed": False,
        "fallback_sequences": [],
        "policy_invalid_observed": False,
        "policy_invalid_sequences": [],
        "backend_selected_observed": False,
        "backend_selected_sequences": [],
        "backend_selection_observed": False,
        "backend_selection_sequences": [],
        "heavy_fallback_observed": False,
        "heavy_fallback_sequences": [],
        "heavy_commit_observed": False,
        "heavy_commit_sequences": [],
        "heavy_commit_stages": [],
        "declared_host_noop_observed": False,
        "declared_host_noop_sequences": [],
        "declared_host_noop_stages": [],
        "device_transfer_observed": False,
        "device_transfer_sequences": [],
        "error_observed": False,
        "error_sequences": [],
        "required_stage_contracts": [],
        "stage_contract_results": [],
        "missing_required_stage_contracts": [],
        "invalid_required_stage_contracts": [],
        "open_publication_transaction_sequences": [],
        "trajectory_artifact": "",
        "trajectory_artifact_sha256": "",
        "trajectory_phase_count": 0,
        "trajectory_phase": "",
        "trajectory_phase_names": [],
        "trajectory_phase_iterations": {},
        "trajectory_iterations": [],
    }


def _gpu_workload_v2_fingerprint(values: dict[str, int]) -> str:
    return (
        f"wp{GPU_WORKLOAD_MODEL_VERSION}:nbx={values['nbx']}:ntx={values['ntx']}"
        f":ndx={values['ndx']}:nqp={values['nqp']}:nuv={values['nuv']}"
        f":cubic={values['block_cubic_work']}:mesh={values['mesh_points']}"
        f":cpu_max_ntx={GPU_WORKLOAD_CPU_MAX_NTX}"
        f":cpu_max_nuv={GPU_WORKLOAD_CPU_MAX_NUV}"
        f":cpu_max_ndx={GPU_WORKLOAD_CPU_MAX_NDX}"
    )


def _parse_gpu_workload_v2_reason(
    raw_reason: str,
) -> tuple[dict[str, str], dict[str, int], str]:
    """Parse and validate the exact source-defined workload-plan v2 payload."""

    reason_parts: dict[str, str] = {}
    for item in raw_reason.split(";"):
        key, separator, value = item.partition("=")
        if not separator or not key or key in reason_parts:
            return {}, {}, "invalid"
        reason_parts[key] = value
    if set(reason_parts) != GPU_WORKLOAD_REASON_KEYS:
        return reason_parts, {}, "fields_invalid"

    numeric_reason: dict[str, int] = {}
    for key in GPU_WORKLOAD_NUMERIC_REASON_KEYS:
        value = reason_parts[key]
        if re.fullmatch(r"(?:0|[1-9][0-9]*)", value) is None:
            return reason_parts, {}, "numeric_invalid"
        numeric_reason[key] = int(value)
    if any(value > FORTRAN_I8_MAX for value in numeric_reason.values()):
        return reason_parts, numeric_reason, "numeric_invalid"

    if (
        reason_parts["model"] != GPU_WORKLOAD_MODEL
        or numeric_reason["model_version"] != GPU_WORKLOAD_MODEL_VERSION
        or reason_parts["selection_basis"]
        != GPU_WORKLOAD_PLANNED_CPU_SELECTION_BASIS
        or reason_parts["force_override"] != "none"
        or reason_parts["backend_init_attempted"] != "false"
    ):
        return reason_parts, numeric_reason, "contract_invalid"

    positive_keys = (
        "generation",
        "nbx",
        "ntx",
        "ndx",
        "nqp",
        "nuv",
        "block_cubic_work",
        "mesh_points",
        "telemetry_score",
    )
    if any(numeric_reason[key] <= 0 for key in positive_keys):
        return reason_parts, numeric_reason, "topology_invalid"
    if (
        numeric_reason["nqp"] != numeric_reason["ntx"]
        or numeric_reason["nbx"] > numeric_reason["ntx"]
        or numeric_reason["ndx"] > numeric_reason["ntx"]
        or numeric_reason["nuv"] < numeric_reason["nqp"]
    ):
        return reason_parts, numeric_reason, "topology_invalid"

    expected_limits = {
        "cpu_max_ntx": GPU_WORKLOAD_CPU_MAX_NTX,
        "cpu_max_nuv": GPU_WORKLOAD_CPU_MAX_NUV,
        "cpu_max_ndx": GPU_WORKLOAD_CPU_MAX_NDX,
    }
    if any(numeric_reason[key] != value for key, value in expected_limits.items()):
        return reason_parts, numeric_reason, "frontier_invalid"
    if (
        numeric_reason["ntx"] > GPU_WORKLOAD_CPU_MAX_NTX
        or numeric_reason["nuv"] > GPU_WORKLOAD_CPU_MAX_NUV
        or numeric_reason["ndx"] > GPU_WORKLOAD_CPU_MAX_NDX
    ):
        return reason_parts, numeric_reason, "frontier_invalid"

    expected_score = (
        numeric_reason["block_cubic_work"]
        + 8 * numeric_reason["nuv"]
        + 4 * numeric_reason["nqp"]
        + 2 * numeric_reason["ntx"]
        + 2 * numeric_reason["ndx"]
        + numeric_reason["nbx"]
        + numeric_reason["mesh_points"]
    )
    if (
        expected_score > FORTRAN_I8_MAX
        or numeric_reason["telemetry_score"] != expected_score
    ):
        return reason_parts, numeric_reason, "telemetry_invalid"
    if reason_parts["fingerprint"] != _gpu_workload_v2_fingerprint(numeric_reason):
        return reason_parts, numeric_reason, "fingerprint_invalid"
    return reason_parts, numeric_reason, ""


def _validate_planned_cpu_gpu_audit_jsonl(
    path: Path,
    expected_mode: str,
    required_contracts: Iterable[GPUStageContract],
) -> dict[str, Any]:
    """Validate a required-mode run deliberately assigned to the CPU frontier."""

    required_contract_list, contracts_valid = _valid_gpu_stage_contracts(
        required_contracts
    )
    if not contracts_valid:
        return _gpu_audit_failure(
            path, expected_mode, "invalid_required_stage_contracts"
        )
    if required_contract_list:
        result = _gpu_audit_failure(
            path, expected_mode, "audit_planned_cpu_stage_contracts_forbidden"
        )
        result["required_stage_contracts"] = _gpu_stage_contract_payloads(
            required_contract_list
        )
        return result
    if expected_mode != "required":
        return _gpu_audit_failure(
            path, expected_mode, "audit_planned_cpu_requires_requested_mode_required"
        )
    if path.is_symlink():
        return _gpu_audit_failure(path, expected_mode, "audit_path_is_symlink")
    try:
        stat = path.stat()
    except FileNotFoundError:
        return _gpu_audit_failure(path, expected_mode, "audit_file_missing")
    except OSError:
        return _gpu_audit_failure(path, expected_mode, "audit_file_stat_failed")
    if not path.is_file():
        return _gpu_audit_failure(path, expected_mode, "audit_path_not_regular_file")
    if stat.st_size > 256 * 1024 * 1024:
        return _gpu_audit_failure(path, expected_mode, "audit_file_too_large")

    record_count = 0
    events: set[str] = set()
    runtime_policy_sequences: list[int] = []
    backend_selection_sequences: list[int] = []
    backend_selected_sequences: list[int] = []
    planned_backend_by_generation: dict[int, dict[str, Any]] = {}
    planned_owner_by_generation: dict[int, dict[str, Any]] = {}
    fallback_sequences: list[int] = []
    invalid_policy_sequences: list[int] = []
    device_transfer_sequences: list[int] = []
    heavy_commit_sequences: list[int] = []
    error_sequences: list[int] = []

    def failure(reason: str) -> dict[str, Any]:
        result = _gpu_audit_failure(path, expected_mode, reason)
        result.update(
            record_count=record_count,
            fallback_observed=bool(fallback_sequences),
            fallback_sequences=list(fallback_sequences),
            policy_invalid_observed=bool(invalid_policy_sequences),
            policy_invalid_sequences=list(invalid_policy_sequences),
            backend_selected_observed=bool(backend_selected_sequences),
            backend_selected_sequences=list(backend_selected_sequences),
            backend_selection_observed=bool(backend_selection_sequences),
            backend_selection_sequences=list(backend_selection_sequences),
            heavy_commit_observed=bool(heavy_commit_sequences),
            heavy_commit_sequences=list(heavy_commit_sequences),
            device_transfer_observed=bool(device_transfer_sequences),
            device_transfer_sequences=list(device_transfer_sequences),
            error_observed=bool(error_sequences),
            error_sequences=list(error_sequences),
            gpu_expectation="planned_cpu",
            planned_cpu_selection_observed=bool(planned_owner_by_generation),
            planned_cpu_selection_sequences=[
                int(record["sequence"])
                for _, record in sorted(planned_owner_by_generation.items())
            ],
            planned_cpu_generations=sorted(planned_owner_by_generation),
            reusable_backend_context_observed=False,
            reusable_backend_context_sequence=None,
        )
        return result

    string_fields = {
        "schema",
        "timestamp",
        "event",
        "stage",
        "phase",
        "species",
        "owner",
        "direction",
        "status",
        "reason",
        "fallback_reason",
        "requested_mode",
        "effective_mode",
    }
    integer_fields = {
        "sequence",
        "iteration",
        "generation",
        "bytes",
        "transferred_bytes",
    }
    boolean_fields = {
        "fallback",
        "build_gpu",
        "policy_valid",
        "backend_known",
        "backend_available",
        "backend_selected",
    }
    try:
        with path.open("r", encoding="utf-8", errors="strict") as handle:
            for line_number, line in enumerate(handle, start=1):
                if len(line) > 1024 * 1024:
                    return failure(f"audit_line_too_large:{line_number}")
                try:
                    record = json.loads(line)
                except json.JSONDecodeError:
                    return failure(f"audit_json_invalid:{line_number}")
                if not isinstance(record, dict):
                    return failure(f"audit_record_not_object:{line_number}")
                if not GPU_AUDIT_REQUIRED_FIELDS.issubset(record):
                    return failure(f"audit_fields_missing:{line_number}")
                if any(not isinstance(record[field], str) for field in string_fields):
                    return failure(f"audit_string_field_invalid:{line_number}")
                if any(
                    not isinstance(record[field], int) or isinstance(record[field], bool)
                    for field in integer_fields
                ):
                    return failure(f"audit_integer_field_invalid:{line_number}")
                if any(not isinstance(record[field], bool) for field in boolean_fields):
                    return failure(f"audit_boolean_field_invalid:{line_number}")
                if record["schema"] != GPU_AUDIT_SCHEMA:
                    return failure(f"audit_schema_mismatch:{line_number}")
                if record["sequence"] != line_number:
                    return failure(f"audit_sequence_invalid:{line_number}")
                if record["requested_mode"] != "required":
                    return failure(f"audit_requested_mode_mismatch:{line_number}")
                if not record["build_gpu"]:
                    return failure(f"audit_build_gpu_false:{line_number}")
                if not record["stage"].strip() or not record["phase"].strip():
                    return failure(f"audit_stage_or_phase_empty:{line_number}")
                if (
                    record["bytes"] != 0
                    or record["transferred_bytes"] != 0
                    or record["bytes"] != record["transferred_bytes"]
                ):
                    device_transfer_sequences.append(record["sequence"])
                    return failure(
                        f"audit_planned_cpu_transfer_bytes_observed:{line_number}"
                    )

                record_count += 1
                events.add(record["event"])
                status = record["status"].strip().lower()
                if record["fallback"] or status == "fallback":
                    fallback_sequences.append(record["sequence"])
                    return failure(f"audit_planned_cpu_fallback_observed:{line_number}")
                if record["fallback_reason"]:
                    return failure(f"audit_unexpected_fallback_reason:{line_number}")
                if status == "error":
                    error_sequences.append(record["sequence"])
                    return failure(f"audit_error_observed:{line_number}")
                if not record["policy_valid"]:
                    invalid_policy_sequences.append(record["sequence"])
                    return failure(f"audit_policy_invalid_observed:{line_number}")
                if record["event"] == "transfer":
                    device_transfer_sequences.append(record["sequence"])
                    return failure(
                        f"audit_planned_cpu_device_transfer_observed:{line_number}"
                    )
                owner = record["owner"].strip().lower()
                if (
                    owner in GPU_AUDIT_DEVICE_COMMIT_OWNERS
                    and status in GPU_AUDIT_DEVICE_COMMIT_STATUSES
                ):
                    heavy_commit_sequences.append(record["sequence"])
                    return failure(
                        f"audit_planned_cpu_heavy_device_commit_observed:{line_number}"
                    )

                event = record["event"]
                backend_state = (
                    record["backend_known"],
                    record["backend_available"],
                    record["backend_selected"],
                )
                if event == "runtime_policy":
                    runtime_policy_sequences.append(record["sequence"])
                    if len(runtime_policy_sequences) != 1:
                        return failure(
                            f"audit_planned_cpu_runtime_policy_duplicate:{line_number}"
                        )
                    if (
                        line_number != 1
                        or record["effective_mode"] != "required"
                        or record["stage"] != "runtime_policy"
                        or record["phase"] != "runtime_policy"
                        or status != "active"
                        or record["generation"] != -1
                        or record["iteration"] != -1
                        or record["species"] != ""
                        or record["owner"] != ""
                        or backend_state != (False, False, False)
                    ):
                        return failure(
                            f"audit_planned_cpu_runtime_policy_invalid:{line_number}"
                        )
                    continue

                if not runtime_policy_sequences:
                    return failure(
                        f"audit_planned_cpu_selection_precedes_policy:{line_number}"
                    )
                if event == "backend_selection" and status == "selected":
                    backend_selected_sequences.append(record["sequence"])
                    return failure(
                        f"audit_planned_cpu_reusable_context_forbidden:{line_number}"
                    )

                expected_planned_backend_state = (False, False, False)
                if event == "backend_selection":
                    generation = record["generation"]
                    if (
                        record["effective_mode"] != "off"
                        or record["stage"] != "backend_selection"
                        or record["phase"] != "workload_plan"
                        or status != "not_attempted"
                        or record["iteration"] != -1
                        or record["species"] != "both"
                        or generation <= 0
                        or record["owner"] != "cpu_nonlinear_frontier"
                        or record["reason"]
                        != GPU_WORKLOAD_PLANNED_CPU_BACKEND_REASON
                        or backend_state != expected_planned_backend_state
                    ):
                        return failure(
                            f"audit_planned_cpu_backend_selection_invalid:{line_number}"
                        )
                    if generation in planned_backend_by_generation:
                        return failure(
                            f"audit_planned_cpu_backend_selection_duplicate:{line_number}"
                        )
                    if (
                        planned_backend_by_generation
                        and generation <= max(planned_backend_by_generation)
                    ):
                        return failure(
                            f"audit_planned_cpu_generation_not_increasing:{line_number}"
                        )
                    if generation != len(planned_backend_by_generation) + 1:
                        return failure(
                            f"audit_planned_cpu_generation_not_contiguous:{line_number}"
                        )
                    planned_backend_by_generation[generation] = record
                    backend_selection_sequences.append(record["sequence"])
                    continue

                if event == "workload_owner_selection":
                    generation = record["generation"]
                    if (
                        record["effective_mode"] != "off"
                        or record["stage"] != "workload_owner_selection"
                        or record["phase"] != "basis_boundary"
                        or status != "planned_cpu"
                        or record["iteration"] != -1
                        or record["species"] != "both"
                        or generation <= 0
                        or record["owner"] != "cpu_nonlinear_frontier"
                        or backend_state != expected_planned_backend_state
                    ):
                        return failure(
                            f"audit_planned_cpu_owner_selection_invalid:{line_number}"
                        )
                    if generation in planned_owner_by_generation:
                        return failure(
                            f"audit_planned_cpu_owner_selection_duplicate:{line_number}"
                        )
                    backend_record = planned_backend_by_generation.get(generation)
                    if (
                        backend_record is None
                        or int(backend_record["sequence"]) + 1 != record["sequence"]
                    ):
                        return failure(
                            f"audit_planned_cpu_selection_pair_inconsistent:{line_number}"
                        )
                    _, numeric_reason, reason_error = _parse_gpu_workload_v2_reason(
                        record["reason"]
                    )
                    if reason_error:
                        return failure(
                            f"audit_planned_cpu_reason_{reason_error}:{line_number}"
                        )
                    if numeric_reason["generation"] != generation:
                        return failure(
                            f"audit_planned_cpu_reason_generation_mismatch:{line_number}"
                        )
                    planned_owner_by_generation[generation] = record
                    continue

                if (
                    not planned_owner_by_generation
                    or record["effective_mode"] != "off"
                    or backend_state != expected_planned_backend_state
                    or "device" in owner
                    or owner == "gpu"
                    or owner.startswith("gpu_")
                ):
                    return failure(
                        f"audit_planned_cpu_unexpected_event:{line_number}"
                    )
    except (OSError, UnicodeError):
        return failure("audit_file_read_failed")

    if record_count == 0:
        return failure("audit_file_empty")
    if len(runtime_policy_sequences) != 1:
        return failure("audit_runtime_policy_event_missing")
    if not planned_backend_by_generation:
        return failure("audit_planned_cpu_backend_selection_missing")
    if not planned_owner_by_generation:
        return failure("audit_planned_cpu_owner_selection_missing")
    if set(planned_backend_by_generation) != set(planned_owner_by_generation):
        return failure("audit_planned_cpu_selection_generations_inconsistent")

    result = failure("")
    result.update(
        status="valid",
        passed=True,
        reason="",
        sha256=file_sha256(path),
        events=sorted(events),
        backend_selected_observed=bool(backend_selected_sequences),
        backend_selected_sequences=backend_selected_sequences,
        backend_selection_observed=True,
        backend_selection_sequences=backend_selection_sequences,
        planned_cpu_selection_observed=True,
        planned_cpu_selection_sequences=[
            int(record["sequence"])
            for _, record in sorted(planned_owner_by_generation.items())
        ],
        planned_cpu_generations=sorted(planned_owner_by_generation),
        reusable_backend_context_observed=False,
        reusable_backend_context_sequence=None,
    )
    return result


def _trajectory_iteration_evidence(path: Path) -> tuple[dict[str, Any], str]:
    evidence: dict[str, Any] = {
        "trajectory_artifact": str(path),
        "trajectory_artifact_sha256": "",
        "trajectory_phase_count": 0,
        "trajectory_phase": "",
        "trajectory_phase_names": [],
        "trajectory_phase_iterations": {},
        "trajectory_iterations": [],
    }
    if path.is_symlink():
        return evidence, "audit_trajectory_artifact_is_symlink"
    try:
        stat = path.stat()
    except FileNotFoundError:
        return evidence, "audit_trajectory_artifact_missing"
    except OSError:
        return evidence, "audit_trajectory_artifact_stat_failed"
    if not path.is_file() or stat.st_size <= 0:
        return evidence, "audit_trajectory_artifact_not_regular_nonempty_file"
    try:
        phases = parse_named_phases(path)
        rows = [
            _comparable_iteration_row(row)
            for row in gogny_truth_set.raw_iteration_rows(path)
        ]
        evidence["trajectory_artifact_sha256"] = file_sha256(path)
    except (OSError, UnicodeError, OracleError):
        return evidence, "audit_trajectory_artifact_parse_failed"
    evidence["trajectory_phase_count"] = len(phases)
    if not phases:
        return evidence, "audit_trajectory_named_phase_missing"
    phase_names = [str(phase["phase"]) for phase in phases]
    phase_iterations: dict[str, list[int]] = {}
    for phase in phases:
        phase_name = str(phase["phase"])
        iterations = {
            int(label_match[1])
            for label in phase["row_labels"]
            if (label_match := re.fullmatch(r"(\d+)[A-Z]", label)) is not None
            and int(label_match[1]) > 0
        }
        phase_iterations.setdefault(phase_name, [])
        phase_iterations[phase_name] = sorted(
            set(phase_iterations[phase_name]) | iterations
        )
    evidence["trajectory_phase_names"] = phase_names
    evidence["trajectory_phase_iterations"] = phase_iterations
    if len(phases) == 1:
        evidence["trajectory_phase"] = phase_names[0]
    # A terminal row can be printed twice with different mixing labels (for
    # example 50B and 50N).  Audit records carry the integer iteration only,
    # so compare against the independently parsed set of positive iterations.
    iterations = sorted({row["iteration"] for row in rows if row["iteration"] > 0})
    evidence["trajectory_iterations"] = iterations
    if not iterations:
        return evidence, "audit_trajectory_positive_iterations_missing"
    return evidence, ""


def _valid_gpu_stage_contracts(
    contracts: Iterable[GPUStageContract],
) -> tuple[list[GPUStageContract], bool]:
    values = list(contracts)
    identities: set[tuple[Any, ...]] = set()
    for contract in values:
        if not isinstance(contract, GPUStageContract):
            return values, False
        payload = gpu_stage_contract_payload(contract)
        if (
            contract.generation != "positive"
            or contract.coverage not in GPU_STAGE_COVERAGE
            or any(
                not isinstance(payload[field], str) or not payload[field]
                for field in (
                    "event",
                    "stage",
                    "phase",
                    "species",
                    "owner",
                    "status",
                )
            )
            or (
                contract.coverage == "trajectory"
                and contract.iteration is not None
            )
            or (
                contract.trajectory_phase is not None
                and (
                    contract.coverage != "trajectory"
                    or not isinstance(contract.trajectory_phase, str)
                    or not contract.trajectory_phase
                    or any(
                        ord(character) < 32 or ord(character) == 127
                        for character in contract.trajectory_phase
                    )
                )
            )
            or (
                contract.iteration is not None
                and (
                    not isinstance(contract.iteration, int)
                    or isinstance(contract.iteration, bool)
                    or contract.iteration < -1
                )
            )
        ):
            return values, False
        identity = tuple(payload.get(key) for key in sorted(payload))
        if identity in identities:
            return values, False
        identities.add(identity)
    return values, True


def _is_auto_backend_fallback_transition(
    record: dict[str, Any], status: str
) -> bool:
    """Recognize the source's only valid AUTO effective-mode transition."""

    return bool(
        record["event"] == "backend_selection"
        and record["stage"] == "backend_selection"
        and record["phase"] == "backend_selection"
        and record["iteration"] == -1
        and record["species"] == ""
        and record["generation"] == -1
        and record["owner"] == "runtime_policy"
        and record["direction"] == ""
        and record["bytes"] == 0
        and record["transferred_bytes"] == 0
        and status == "fallback"
        and record["fallback"]
        and record["reason"] in GPU_AUTO_BACKEND_FALLBACK_REASONS
        and record["fallback_reason"] == record["reason"]
        and record["policy_valid"]
        and record["backend_known"]
        and not record["backend_available"]
        and not record["backend_selected"]
    )


def _is_auto_runtime_cpu_backend_transition(
    record: dict[str, Any], status: str
) -> bool:
    """Recognize the one-way AUTO GPU-frontier transfer to a CPU owner."""

    return bool(
        record["requested_mode"] == "auto"
        and record["effective_mode"] == "off"
        and record["event"] == "backend_selection"
        and record["stage"] == "backend_selection"
        and record["phase"] == "runtime_fallback"
        and record["iteration"] >= -1
        and record["species"] == "both"
        and record["generation"] > 0
        and record["owner"] == "cpu_nonlinear_frontier"
        and record["direction"] == ""
        and record["bytes"] == 0
        and record["transferred_bytes"] == 0
        and status == GPU_AUTO_RUNTIME_CPU_BACKEND_STATUS
        and not record["fallback"]
        and record["reason"] == GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON
        and record["fallback_reason"] == ""
        and record["policy_valid"]
        and record["backend_known"]
        and not record["backend_available"]
        and not record["backend_selected"]
    )


def _is_auto_runtime_cpu_trigger(record: dict[str, Any]) -> bool:
    """Require a recoverable heavyweight fallback immediately before transfer."""

    status = str(record["status"]).strip().lower()
    return bool(
        record["requested_mode"] == "auto"
        and record["effective_mode"] == "auto"
        and record["event"]
        not in {
            "runtime_policy",
            "backend_selection",
            "transfer",
            "workload_owner_selection",
        }
        and status == "fallback"
        and record["fallback"]
        and bool(str(record["reason"]).strip())
        and record["fallback_reason"] == record["reason"]
        and record["policy_valid"]
        and record["backend_known"]
        and record["backend_available"]
        and record["backend_selected"]
    )


def _is_auto_runtime_cpu_workload_transition(
    record: dict[str, Any], status: str, backend_transition: dict[str, Any]
) -> bool:
    """Recognize the exact workload-owner half of a runtime CPU transfer."""

    return bool(
        record["requested_mode"] == "auto"
        and record["effective_mode"] == "off"
        and record["event"] == "workload_owner_selection"
        and record["stage"] == "workload_owner_selection"
        and record["phase"] == "runtime_fallback"
        and record["iteration"] == backend_transition["iteration"]
        and record["species"] == "both"
        and record["generation"] == backend_transition["generation"]
        and record["owner"] == "cpu_nonlinear_frontier"
        and record["direction"] == ""
        and record["bytes"] == 0
        and record["transferred_bytes"] == 0
        and status == GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS
        and not record["fallback"]
        and record["reason"] == GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON
        and record["fallback_reason"] == ""
        and record["policy_valid"]
        and record["backend_known"]
        and not record["backend_available"]
        and not record["backend_selected"]
    )


def _gpu_audit_runtime_cpu_forbidden_device_activity(
    record: dict[str, Any], status: str
) -> bool:
    """Fail closed if any device work is attempted after the frontier transfer."""

    owner = str(record["owner"]).strip().lower()
    owner_tokens = tuple(token for token in re.split(r"[^a-z0-9]+", owner) if token)
    owner_is_device = (
        owner in GPU_AUDIT_DEVICE_COMMIT_OWNERS
        or "device" in owner_tokens
        or "gpu" in owner_tokens
        or owner.endswith("device_candidate")
        or owner == "aggregate_transaction"
    )
    return bool(
        record["event"] in {"transfer", "backend_selection"}
        or record["backend_available"]
        or record["backend_selected"]
        or owner_is_device
    )


def validate_gpu_audit_jsonl(
    path: Path,
    expected_mode: str,
    required_contracts: Iterable[GPUStageContract] = (),
    trajectory_artifact: Path | None = None,
    *,
    gpu_expectation: str | None = None,
) -> dict[str, Any]:
    if expected_mode not in {"off", "auto", "required"}:
        return _gpu_audit_failure(path, expected_mode, "invalid_expected_mode")
    if gpu_expectation is not None and gpu_expectation not in GPU_EXPECTATIONS:
        return _gpu_audit_failure(path, expected_mode, "invalid_gpu_expectation")
    if gpu_expectation == "planned_cpu":
        return _validate_planned_cpu_gpu_audit_jsonl(
            path, expected_mode, required_contracts
        )
    required_contract_list, contracts_valid = _valid_gpu_stage_contracts(
        required_contracts
    )
    if not contracts_valid:
        return _gpu_audit_failure(
            path, expected_mode, "invalid_required_stage_contracts"
        )
    if gpu_expectation == "stage_required":
        if expected_mode != "required":
            return _gpu_audit_failure(
                path,
                expected_mode,
                "audit_stage_required_requires_requested_mode_required",
            )
        if not required_contract_list:
            return _gpu_audit_failure(
                path, expected_mode, "audit_stage_required_contracts_missing"
            )
    contract_payloads = _gpu_stage_contract_payloads(required_contract_list)
    trajectory_evidence = {
        "trajectory_artifact": "",
        "trajectory_artifact_sha256": "",
        "trajectory_phase_count": 0,
        "trajectory_phase": "",
        "trajectory_phase_names": [],
        "trajectory_phase_iterations": {},
        "trajectory_iterations": [],
    }
    if any(contract.coverage == "trajectory" for contract in required_contract_list):
        if trajectory_artifact is None:
            result = _gpu_audit_failure(
                path, expected_mode, "audit_trajectory_artifact_required"
            )
            result["required_stage_contracts"] = contract_payloads
            return result
        trajectory_evidence, trajectory_reason = _trajectory_iteration_evidence(
            trajectory_artifact
        )
        if trajectory_reason:
            result = _gpu_audit_failure(path, expected_mode, trajectory_reason)
            result.update(trajectory_evidence)
            result["required_stage_contracts"] = contract_payloads
            return result
        trajectory_contracts = [
            contract
            for contract in required_contract_list
            if contract.coverage == "trajectory"
        ]
        phase_count = int(trajectory_evidence["trajectory_phase_count"])
        phase_names = list(trajectory_evidence["trajectory_phase_names"])
        if phase_count > 1 and any(
            contract.trajectory_phase is None
            for contract in trajectory_contracts
        ):
            result = _gpu_audit_failure(
                path,
                expected_mode,
                f"audit_trajectory_multi_phase_unsupported:{phase_count}",
            )
            result.update(trajectory_evidence)
            result["required_stage_contracts"] = contract_payloads
            return result
        for contract_index, contract in enumerate(required_contract_list):
            if contract.coverage != "trajectory" or contract.trajectory_phase is None:
                continue
            matching_phase_count = phase_names.count(contract.trajectory_phase)
            if matching_phase_count == 1:
                continue
            phase_status = "missing" if matching_phase_count == 0 else "ambiguous"
            result = _gpu_audit_failure(
                path,
                expected_mode,
                f"audit_trajectory_contract_phase_{phase_status}:"
                f"{contract_index}:{contract.trajectory_phase}",
            )
            result.update(trajectory_evidence)
            result["required_stage_contracts"] = contract_payloads
            return result
    if path.is_symlink():
        return _gpu_audit_failure(path, expected_mode, "audit_path_is_symlink")
    try:
        stat = path.stat()
    except FileNotFoundError:
        return _gpu_audit_failure(path, expected_mode, "audit_file_missing")
    except OSError:
        return _gpu_audit_failure(path, expected_mode, "audit_file_stat_failed")
    if not path.is_file():
        return _gpu_audit_failure(path, expected_mode, "audit_path_not_regular_file")
    if stat.st_size > 256 * 1024 * 1024:
        return _gpu_audit_failure(path, expected_mode, "audit_file_too_large")

    fallback_sequences: list[int] = []
    invalid_policy_sequences: list[int] = []
    backend_selection_sequences: list[int] = []
    backend_selected_sequences: list[int] = []
    heavy_fallback_sequences: list[int] = []
    heavy_commit_sequences: list[int] = []
    heavy_commit_stages: set[str] = set()
    declared_host_noop_sequences: list[int] = []
    declared_host_noop_stages: set[str] = set()
    device_transfer_sequences: list[int] = []
    error_sequences: list[int] = []
    contract_matches: list[list[tuple[int, int, int, str]]] = [
        [] for _ in required_contract_list
    ]
    contract_unexpected_iteration_matches: list[
        list[tuple[int, int, int, str]]
    ] = [
        [] for _ in required_contract_list
    ]
    backend_state: tuple[bool, bool, bool] | None = None
    backend_selection_reference: tuple[bool, bool, bool, str] | None = None
    runtime_cpu_backend_transition_sequence: int | None = None
    runtime_cpu_workload_transition_sequence: int | None = None
    runtime_cpu_transition_trigger_sequence: int | None = None
    runtime_cpu_transition_generation: int | None = None
    pending_runtime_cpu_workload_transition: dict[str, Any] | None = None
    runtime_cpu_transition_complete = False
    workload_generation_max = 0
    previous_record: dict[str, Any] | None = None
    open_publication_transactions: dict[tuple[str, str, int, str, int], int] = {}
    publication_begin_last_generation: dict[tuple[str, str, str], int] = {}
    events: set[str] = set()
    record_count = 0
    effective_mode_state = expected_mode
    trajectory_phase_count = int(trajectory_evidence["trajectory_phase_count"])
    trajectory_phase_iterations = trajectory_evidence[
        "trajectory_phase_iterations"
    ]
    contract_trajectory_iteration_sets = [
        frozenset(
            trajectory_phase_iterations[contract.trajectory_phase]
            if contract.trajectory_phase is not None
            else trajectory_evidence["trajectory_iterations"]
        )
        if contract.coverage == "trajectory"
        else frozenset()
        for contract in required_contract_list
    ]
    required_commit_tuples = {
        (
            contract.event,
            contract.stage,
            contract.phase,
            contract.species,
            contract.owner,
            contract.status,
        )
        for contract in required_contract_list
    }
    promoted_pairs = {
        (contract.event, contract.stage) for contract in required_contract_list
    }
    promoted_events = {contract.event for contract in required_contract_list}
    promoted_stages = {contract.stage for contract in required_contract_list}
    string_fields = {
        "schema",
        "timestamp",
        "event",
        "stage",
        "phase",
        "species",
        "owner",
        "direction",
        "status",
        "reason",
        "fallback_reason",
        "requested_mode",
        "effective_mode",
    }
    integer_fields = {
        "sequence",
        "iteration",
        "generation",
        "bytes",
        "transferred_bytes",
    }
    boolean_fields = {
        "fallback",
        "build_gpu",
        "policy_valid",
        "backend_known",
        "backend_available",
        "backend_selected",
    }
    try:
        with path.open("r", encoding="utf-8", errors="strict") as handle:
            for line_number, line in enumerate(handle, start=1):
                if len(line) > 1024 * 1024:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_line_too_large:{line_number}"
                    )
                try:
                    record = json.loads(line)
                except json.JSONDecodeError:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_json_invalid:{line_number}"
                    )
                if not isinstance(record, dict):
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_record_not_object:{line_number}"
                    )
                if not GPU_AUDIT_REQUIRED_FIELDS.issubset(record):
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_fields_missing:{line_number}"
                    )
                if any(not isinstance(record[field], str) for field in string_fields):
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_string_field_invalid:{line_number}"
                    )
                record_trajectory_phase = record.get("trajectory_phase", "")
                if (
                    not isinstance(record_trajectory_phase, str)
                    or any(
                        ord(character) < 32 or ord(character) == 127
                        for character in record_trajectory_phase
                    )
                ):
                    return _gpu_audit_failure(
                        path,
                        expected_mode,
                        f"audit_trajectory_phase_invalid:{line_number}",
                    )
                if any(
                    not isinstance(record[field], int) or isinstance(record[field], bool)
                    for field in integer_fields
                ):
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_integer_field_invalid:{line_number}"
                    )
                if any(not isinstance(record[field], bool) for field in boolean_fields):
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_boolean_field_invalid:{line_number}"
                    )
                if record["schema"] != GPU_AUDIT_SCHEMA:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_schema_mismatch:{line_number}"
                    )
                if record["sequence"] != line_number:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_sequence_invalid:{line_number}"
                    )
                if record["requested_mode"] != expected_mode:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_requested_mode_mismatch:{line_number}"
                    )
                status = record["status"].strip().lower()
                if record["effective_mode"] != effective_mode_state:
                    if (
                        effective_mode_state == "auto"
                        and "runtime_policy" in events
                        and record["effective_mode"] == "off"
                        and (
                            _is_auto_backend_fallback_transition(record, status)
                            or _is_auto_runtime_cpu_backend_transition(record, status)
                        )
                    ):
                        effective_mode_state = "off"
                    else:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_effective_mode_mismatch:{line_number}",
                        )
                if not record["build_gpu"]:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_build_gpu_false:{line_number}"
                    )
                if not record["stage"].strip() or not record["phase"].strip():
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_stage_or_phase_empty:{line_number}"
                    )
                if (
                    record["bytes"] < 0
                    or record["transferred_bytes"] < 0
                    or record["bytes"] != record["transferred_bytes"]
                ):
                    return _gpu_audit_failure(
                        path,
                        expected_mode,
                        f"audit_transfer_bytes_inconsistent:{line_number}",
                    )
                if status == "error":
                    error_sequences.append(record["sequence"])
                if status == "fallback" and not record["fallback"]:
                    return _gpu_audit_failure(
                        path, expected_mode, f"audit_fallback_flag_missing:{line_number}"
                    )
                if record["fallback"]:
                    if (
                        not record["fallback_reason"].strip()
                        or record["fallback_reason"] != record["reason"]
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_fallback_reason_invalid:{line_number}",
                        )
                elif record["fallback_reason"]:
                    return _gpu_audit_failure(
                        path,
                        expected_mode,
                        f"audit_unexpected_fallback_reason:{line_number}",
                    )
                if record["event"] == "transfer":
                    expected_owner = {"H2D": "device", "D2H": "host"}.get(
                        record["direction"]
                    )
                    species = record["species"]
                    if (
                        expected_owner is None
                        or record["owner"] != expected_owner
                        or record["generation"] < -1
                        or len(species) > GPU_AUDIT_MAX_SPECIES_LENGTH
                        or any(
                            ord(character) < 32 or ord(character) == 127
                            for character in species
                        )
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_transfer_metadata_invalid:{line_number}",
                        )
                    device_transfer_sequences.append(record["sequence"])
                if pending_runtime_cpu_workload_transition is not None:
                    if not _is_auto_runtime_cpu_workload_transition(
                        record, status, pending_runtime_cpu_workload_transition
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_runtime_cpu_workload_transition_invalid:{line_number}",
                        )
                    runtime_cpu_workload_transition_sequence = record["sequence"]
                    pending_runtime_cpu_workload_transition = None
                    runtime_cpu_transition_complete = True
                elif runtime_cpu_transition_complete and (
                    _gpu_audit_runtime_cpu_forbidden_device_activity(record, status)
                ):
                    return _gpu_audit_failure(
                        path,
                        expected_mode,
                        f"audit_runtime_cpu_device_activity_observed:{line_number}",
                    )
                record_count += 1
                events.add(record["event"])
                record_is_fallback = record["fallback"] or status == "fallback"
                if record_is_fallback:
                    fallback_sequences.append(record["sequence"])
                if not record["policy_valid"]:
                    invalid_policy_sequences.append(record["sequence"])
                if record["event"] == "backend_selection":
                    is_runtime_cpu_transition = (
                        _is_auto_runtime_cpu_backend_transition(record, status)
                    )
                    if (
                        expected_mode == "auto"
                        and record["effective_mode"] == "off"
                        and not _is_auto_backend_fallback_transition(record, status)
                        and not is_runtime_cpu_transition
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_auto_backend_fallback_invalid:{line_number}",
                        )
                    if not record["backend_known"]:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_backend_selection_unknown:{line_number}",
                        )
                    if record["backend_selected"] and not record["backend_available"]:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_backend_selection_inconsistent:{line_number}",
                        )
                    if (status == "selected") != record["backend_selected"]:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_backend_status_inconsistent:{line_number}",
                        )
                    selection_snapshot = (
                        record["backend_known"],
                        record["backend_available"],
                        record["backend_selected"],
                        status,
                    )
                    if is_runtime_cpu_transition:
                        if runtime_cpu_backend_transition_sequence is not None:
                            return _gpu_audit_failure(
                                path,
                                expected_mode,
                                f"audit_runtime_cpu_backend_transition_duplicate:{line_number}",
                            )
                        if (
                            backend_selection_reference
                            != (True, True, True, "selected")
                        ):
                            return _gpu_audit_failure(
                                path,
                                expected_mode,
                                f"audit_runtime_cpu_backend_transition_origin_invalid:{line_number}",
                            )
                        if record["generation"] <= workload_generation_max:
                            return _gpu_audit_failure(
                                path,
                                expected_mode,
                                f"audit_runtime_cpu_generation_not_advanced:{line_number}",
                            )
                        if (
                            previous_record is None
                            or previous_record["sequence"] + 1 != record["sequence"]
                            or previous_record["iteration"] != record["iteration"]
                            or not _is_auto_runtime_cpu_trigger(previous_record)
                        ):
                            return _gpu_audit_failure(
                                path,
                                expected_mode,
                                f"audit_runtime_cpu_trigger_invalid:{line_number}",
                            )
                        runtime_cpu_backend_transition_sequence = record["sequence"]
                        runtime_cpu_transition_trigger_sequence = previous_record[
                            "sequence"
                        ]
                        runtime_cpu_transition_generation = record["generation"]
                        pending_runtime_cpu_workload_transition = dict(record)
                        backend_selection_reference = selection_snapshot
                    elif backend_selection_reference is None:
                        backend_selection_reference = selection_snapshot
                    elif selection_snapshot != backend_selection_reference:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_backend_selection_changed:{line_number}",
                        )
                    backend_state = (
                        record["backend_known"],
                        record["backend_available"],
                        record["backend_selected"],
                    )
                    backend_selection_sequences.append(record["sequence"])
                elif record["event"] == "runtime_policy":
                    if any(
                        (
                            record["backend_known"],
                            record["backend_available"],
                            record["backend_selected"],
                        )
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_runtime_policy_backend_state_invalid:{line_number}",
                        )
                else:
                    record_backend_state = (
                        record["backend_known"],
                        record["backend_available"],
                        record["backend_selected"],
                    )
                    if backend_state is None:
                        if expected_mode != "off" or any(record_backend_state):
                            return _gpu_audit_failure(
                                path,
                                expected_mode,
                                f"audit_stage_precedes_backend_selection:{line_number}",
                            )
                    elif record_backend_state != backend_state:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_backend_state_inconsistent:{line_number}",
                        )
                if (
                    record["event"] == "backend_selection"
                    and record["backend_selected"]
                    and record["policy_valid"]
                ):
                    backend_selected_sequences.append(record["sequence"])
                if (
                    record_is_fallback
                    and record["event"] not in {"runtime_policy", "transfer"}
                    and status != "hybrid_control"
                ):
                    heavy_fallback_sequences.append(record["sequence"])
                owner = record["owner"].strip().lower()
                owner_is_device = owner in GPU_AUDIT_DEVICE_COMMIT_OWNERS
                if (
                    not record_is_fallback
                    and record["event"] not in GPU_AUDIT_NON_STAGE_EVENTS
                    and status in GPU_AUDIT_DEVICE_COMMIT_STATUSES
                    and owner_is_device
                    and record["generation"] > 0
                ):
                    heavy_commit_sequences.append(record["sequence"])
                    heavy_commit_stages.add(record["stage"])

                record_commit_tuple = (
                    record["event"],
                    record["stage"],
                    record["phase"],
                    record["species"],
                    record["owner"],
                    record["status"],
                )
                declared_host_noop_tuple = (
                    record["event"],
                    record["stage"],
                    record["phase"],
                    record["species"],
                    record["owner"],
                    record["status"],
                    record["reason"],
                )
                if (
                    declared_host_noop_tuple in GPU_AUDIT_DECLARED_HOST_NOOPS
                    and record["generation"] > 0
                    and record["iteration"] >= 0
                ):
                    declared_host_noop_sequences.append(record["sequence"])
                    declared_host_noop_stages.add(record["stage"])
                touches_promoted_stage = (
                    record["event"] in promoted_events
                    or record["stage"] in promoted_stages
                )
                if (
                    expected_mode == "required"
                    and required_contract_list
                    and status in GPU_AUDIT_DEVICE_COMMIT_STATUSES
                    and touches_promoted_stage
                ):
                    if record["generation"] <= 0:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_promoted_stage_generation_invalid:{line_number}",
                        )
                    if (
                        record_commit_tuple not in required_commit_tuples
                        and record_commit_tuple
                        not in GPU_AUDIT_REQUIRED_SUPPLEMENTAL_COMMITS
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_unmatched_promoted_stage_commit:{line_number}",
                        )

                transaction_pair = (record["event"], record["stage"])
                direct_contract_selection = any(
                    record["event"] == contract.event
                    and record["stage"] == contract.stage
                    and record["phase"] == contract.phase
                    and record["species"] == contract.species
                    and record["owner"] == contract.owner
                    for contract in required_contract_list
                )
                transaction_is_in_scope = (
                    transaction_pair in promoted_pairs
                    or transaction_pair
                    == ("hfbdiag_qp_root", "hfbdiag_qp_root")
                )
                transaction_key = (
                    record["event"],
                    record["stage"],
                    record["iteration"],
                    record["species"],
                    record["generation"],
                )
                begins_publication = (
                    expected_mode == "required"
                    and required_contract_list
                    and transaction_is_in_scope
                    and status == "selected"
                    and (
                        owner.endswith("device_candidate")
                        or owner == "aggregate_transaction"
                        or direct_contract_selection
                    )
                )
                if begins_publication:
                    if record["generation"] <= 0:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_publication_begin_generation_invalid:{line_number}",
                        )
                    publication_stream = (
                        record["event"],
                        record["stage"],
                        record["species"],
                    )
                    previous_generation = publication_begin_last_generation.get(
                        publication_stream
                    )
                    if (
                        previous_generation is not None
                        and record["generation"] <= previous_generation
                    ):
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_publication_begin_generation_not_increasing:{line_number}",
                        )
                    if transaction_key in open_publication_transactions:
                        return _gpu_audit_failure(
                            path,
                            expected_mode,
                            f"audit_publication_begin_duplicate:{line_number}",
                        )
                    publication_begin_last_generation[publication_stream] = record[
                        "generation"
                    ]
                    open_publication_transactions[transaction_key] = record["sequence"]
                elif (
                    expected_mode == "required"
                    and transaction_is_in_scope
                    and status in GPU_AUDIT_DEVICE_COMMIT_STATUSES
                ):
                    open_publication_transactions.pop(transaction_key, None)

                for contract_index, contract in enumerate(required_contract_list):
                    matches_contract_identity = (
                        record["event"] == contract.event
                        and record["stage"] == contract.stage
                        and record["phase"] == contract.phase
                        and record["species"] == contract.species
                        and record["owner"] == contract.owner
                        and record["status"] == contract.status
                        and record["generation"] > 0
                    )
                    if not matches_contract_identity:
                        continue
                    match = (
                        record["sequence"],
                        record["iteration"],
                        record["generation"],
                        record_trajectory_phase,
                    )
                    if contract.coverage == "trajectory":
                        if contract.trajectory_phase is None:
                            phase_matches = True
                        elif trajectory_phase_count > 1:
                            # In a multi-phase run, numeric iterations are not
                            # identities: kickoff iteration 10 and regular
                            # iteration 10 are distinct publications.  Require
                            # the source-provided discriminator fail-closed.
                            phase_matches = (
                                record_trajectory_phase
                                == contract.trajectory_phase
                            )
                        else:
                            # A single named phase remains backward-compatible
                            # with audit records written before the optional
                            # discriminator existed.
                            phase_matches = record_trajectory_phase in {
                                "",
                                contract.trajectory_phase,
                            }
                        if (
                            phase_matches
                            and record["iteration"]
                            in contract_trajectory_iteration_sets[contract_index]
                        ):
                            contract_matches[contract_index].append(match)
                        else:
                            contract_unexpected_iteration_matches[contract_index].append(
                                match
                            )
                    elif (
                        contract.iteration is None
                        or record["iteration"] == contract.iteration
                    ):
                        contract_matches[contract_index].append(match)
                    else:
                        contract_unexpected_iteration_matches[contract_index].append(
                            match
                        )
                if (
                    record["event"] == "workload_owner_selection"
                    and record["generation"] > 0
                ):
                    workload_generation_max = max(
                        workload_generation_max, record["generation"]
                    )
                previous_record = record
    except (OSError, UnicodeError):
        return _gpu_audit_failure(path, expected_mode, "audit_file_read_failed")
    if record_count == 0:
        return _gpu_audit_failure(path, expected_mode, "audit_file_empty")
    if "runtime_policy" not in events:
        return _gpu_audit_failure(path, expected_mode, "audit_runtime_policy_event_missing")
    if expected_mode in {"auto", "required"} and not backend_selection_sequences:
        return _gpu_audit_failure(
            path, expected_mode, "audit_backend_selection_event_missing"
        )
    if pending_runtime_cpu_workload_transition is not None:
        return _gpu_audit_failure(
            path, expected_mode, "audit_runtime_cpu_workload_transition_missing"
        )
    runtime_cpu_transition_evidence = {
        "runtime_cpu_transition_observed": (
            runtime_cpu_backend_transition_sequence is not None
            and runtime_cpu_workload_transition_sequence is not None
        ),
        "runtime_cpu_transition_trigger_sequence": runtime_cpu_transition_trigger_sequence,
        "runtime_cpu_backend_transition_sequence": runtime_cpu_backend_transition_sequence,
        "runtime_cpu_workload_transition_sequence": runtime_cpu_workload_transition_sequence,
        "runtime_cpu_transition_generation": runtime_cpu_transition_generation,
    }
    if error_sequences:
        result = _gpu_audit_failure(path, expected_mode, "audit_error_observed")
        result.update(
            record_count=record_count,
            error_observed=True,
            error_sequences=error_sequences,
            fallback_observed=bool(fallback_sequences),
            fallback_sequences=fallback_sequences,
            heavy_fallback_observed=bool(heavy_fallback_sequences),
            heavy_fallback_sequences=heavy_fallback_sequences,
            heavy_commit_observed=bool(heavy_commit_sequences),
            heavy_commit_sequences=heavy_commit_sequences,
            heavy_commit_stages=sorted(heavy_commit_stages),
            declared_host_noop_observed=bool(declared_host_noop_sequences),
            declared_host_noop_sequences=declared_host_noop_sequences,
            declared_host_noop_stages=sorted(declared_host_noop_stages),
            device_transfer_observed=bool(device_transfer_sequences),
            device_transfer_sequences=device_transfer_sequences,
            required_stage_contracts=contract_payloads,
            **runtime_cpu_transition_evidence,
            **trajectory_evidence,
        )
        return result
    if invalid_policy_sequences:
        result = _gpu_audit_failure(path, expected_mode, "audit_policy_invalid_observed")
        result.update(
            record_count=record_count,
            policy_invalid_observed=True,
            policy_invalid_sequences=invalid_policy_sequences,
            required_stage_contracts=contract_payloads,
            **runtime_cpu_transition_evidence,
            **trajectory_evidence,
        )
        return result
    if open_publication_transactions:
        open_sequences = sorted(open_publication_transactions.values())
        result = _gpu_audit_failure(
            path,
            expected_mode,
            "audit_publication_transaction_unclosed:"
            + ",".join(str(value) for value in open_sequences),
        )
        result.update(
            record_count=record_count,
            required_stage_contracts=contract_payloads,
            open_publication_transaction_sequences=open_sequences,
            **runtime_cpu_transition_evidence,
            **trajectory_evidence,
        )
        return result
    stage_contract_results: list[dict[str, Any]] = []
    missing_required_stage_contracts: list[int] = []
    invalid_required_stage_contracts: list[int] = []
    for contract_index, (contract, matches, unexpected_matches) in enumerate(
        zip(
            required_contract_list,
            contract_matches,
            contract_unexpected_iteration_matches,
        )
    ):
        trajectory_iterations = set(
            contract_trajectory_iteration_sets[contract_index]
        )
        covered = sorted(
            {
                iteration
                for _, iteration, _, _ in matches
                if iteration in trajectory_iterations
            }
        )
        missing_iterations = (
            sorted(trajectory_iterations - set(covered))
            if contract.coverage == "trajectory"
            else []
        )
        seen_commit_keys: set[tuple[int, int]] = set()
        duplicate_commit_keys: list[dict[str, int]] = []
        for _, iteration, generation, _ in matches:
            commit_key = (iteration, generation)
            if commit_key in seen_commit_keys:
                duplicate_commit_keys.append(
                    {"iteration": iteration, "generation": generation}
                )
            seen_commit_keys.add(commit_key)
        generations = [generation for _, _, generation, _ in matches]
        generation_strictly_increasing = all(
            later > earlier for earlier, later in zip(generations, generations[1:])
        )
        unexpected_iterations = sorted(
            {iteration for _, iteration, _, _ in unexpected_matches}
        )
        unexpected_trajectory_phases = sorted(
            {
                trajectory_phase or "<missing>"
                for _, _, _, trajectory_phase in unexpected_matches
            }
        )
        cardinality_ok = (
            len(matches) == 1 if contract.coverage == "once" else bool(matches)
        )
        evidence_valid = (
            not unexpected_matches
            and not duplicate_commit_keys
            and generation_strictly_increasing
        )
        passed = cardinality_ok and not missing_iterations and evidence_valid
        if not passed:
            missing_required_stage_contracts.append(contract_index)
        if not evidence_valid or (contract.coverage == "once" and len(matches) > 1):
            invalid_required_stage_contracts.append(contract_index)
        stage_contract_results.append(
            {
                "contract_index": contract_index,
                "contract": gpu_stage_contract_payload(contract),
                "passed": passed,
                "matched_sequences": [
                    sequence for sequence, _, _, _ in matches
                ],
                "matched_iterations": sorted(
                    {iteration for _, iteration, _, _ in matches}
                ),
                "matched_trajectory_phases": sorted(
                    {
                        trajectory_phase
                        for _, _, _, trajectory_phase in matches
                        if trajectory_phase
                    }
                ),
                "matched_generations": generations,
                "match_count": len(matches),
                "generation_strictly_increasing": generation_strictly_increasing,
                "duplicate_commit_keys": duplicate_commit_keys,
                "unexpected_match_sequences": [
                    sequence for sequence, _, _, _ in unexpected_matches
                ],
                "unexpected_trajectory_iterations": unexpected_iterations,
                "unexpected_trajectory_phases": unexpected_trajectory_phases,
                "missing_trajectory_phase_sequences": [
                    sequence
                    for sequence, _, _, trajectory_phase in unexpected_matches
                    if not trajectory_phase
                ],
                "covered_trajectory_iterations": covered,
                "missing_trajectory_iterations": missing_iterations,
            }
        )
    result = {
        "status": "valid",
        "passed": True,
        "reason": "",
        "path": str(path),
        "sha256": file_sha256(path),
        "expected_schema": GPU_AUDIT_SCHEMA,
        "expected_mode": expected_mode,
        "record_count": record_count,
        "events": sorted(events),
        "fallback_observed": bool(fallback_sequences),
        "fallback_sequences": fallback_sequences,
        "policy_invalid_observed": bool(invalid_policy_sequences),
        "policy_invalid_sequences": invalid_policy_sequences,
        "backend_selected_observed": bool(backend_selected_sequences),
        "backend_selected_sequences": backend_selected_sequences,
        "backend_selection_observed": bool(backend_selection_sequences),
        "backend_selection_sequences": backend_selection_sequences,
        "heavy_fallback_observed": bool(heavy_fallback_sequences),
        "heavy_fallback_sequences": heavy_fallback_sequences,
        "heavy_commit_observed": bool(heavy_commit_sequences),
        "heavy_commit_sequences": heavy_commit_sequences,
        "heavy_commit_stages": sorted(heavy_commit_stages),
        "declared_host_noop_observed": bool(declared_host_noop_sequences),
        "declared_host_noop_sequences": declared_host_noop_sequences,
        "declared_host_noop_stages": sorted(declared_host_noop_stages),
        "device_transfer_observed": bool(device_transfer_sequences),
        "device_transfer_sequences": device_transfer_sequences,
        "error_observed": False,
        "error_sequences": [],
        "required_stage_contracts": contract_payloads,
        "stage_contract_results": stage_contract_results,
        "missing_required_stage_contracts": missing_required_stage_contracts,
        "invalid_required_stage_contracts": invalid_required_stage_contracts,
        "open_publication_transaction_sequences": [],
        **runtime_cpu_transition_evidence,
        **trajectory_evidence,
    }
    if missing_required_stage_contracts:
        result.update(
            status="invalid",
            passed=False,
            reason="audit_required_stage_contract_unsatisfied:"
            + ",".join(str(value) for value in missing_required_stage_contracts),
        )
        return result
    if expected_mode == "off":
        if backend_selected_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_off_backend_selected",
            )
            return result
        if device_transfer_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_off_device_transfer_observed",
            )
            return result
        if heavy_commit_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_off_heavy_device_commit_observed",
            )
            return result
    if expected_mode == "required":
        if not backend_selected_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_required_backend_not_selected",
            )
            return result
        if backend_state != (True, True, True):
            result.update(
                status="invalid",
                passed=False,
                reason="audit_required_backend_not_terminally_selected",
            )
            return result
        if heavy_fallback_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_required_heavy_fallback_observed",
            )
            return result
        if not heavy_commit_sequences:
            result.update(
                status="invalid",
                passed=False,
                reason="audit_required_heavy_commit_missing",
            )
            return result
    declared_host_noop_is_allowed = bool(
        gpu_expectation == "fallback_allowed" and declared_host_noop_sequences
    )
    if expected_mode == "auto" and not (
        heavy_fallback_sequences
        or heavy_commit_sequences
        or declared_host_noop_is_allowed
    ):
        result.update(
            status="invalid",
            passed=False,
            reason="audit_heavy_evidence_missing",
        )
    return result


def _required_terminal_device_authority(
    gpu_audit: dict[str, Any], runtime_evidence: dict[str, Any]
) -> tuple[bool, str]:
    """Require one coherent, fully device-owned terminal fixed-point snapshot."""

    iterations = gpu_audit.get("trajectory_iterations")
    if (
        not isinstance(iterations, list)
        or not iterations
        or any(
            not isinstance(value, int) or isinstance(value, bool) or value <= 0
            for value in iterations
        )
    ):
        return False, "terminal_trajectory_iteration_missing"
    expected_iteration = str(max(iterations))
    terminal_residency_iteration = str(
        runtime_evidence.get("terminal_residency_iter", "")
    )
    terminal_field_iteration = str(runtime_evidence.get("terminal_field_iter", ""))
    if (
        terminal_residency_iteration != expected_iteration
        or terminal_field_iteration != expected_iteration
    ):
        return (
            False,
            "terminal_iteration_mismatch:"
            f"expected={expected_iteration},"
            f"residency={terminal_residency_iteration or 'missing'},"
            f"field={terminal_field_iteration or 'missing'}",
        )

    expected_owners = {
        "brin": ("terminal_brin_owner", "device"),
        "rkak": ("terminal_rkak_owner", "device"),
        "density": ("terminal_density_owner", "device"),
        "fields": ("terminal_fields_owner", "device"),
        "broyden": ("terminal_broyden_owner", "gpu"),
        "field_path": ("terminal_field_path_owner", "device"),
    }
    wrong = [
        f"{lane}={str(runtime_evidence.get(field, '')).strip() or 'missing'}"
        for lane, (field, expected_owner) in expected_owners.items()
        if str(runtime_evidence.get(field, "")).strip().lower() != expected_owner
    ]
    if wrong:
        return False, "terminal_owner_mismatch:" + ",".join(wrong)
    return True, f"terminal_iteration={expected_iteration},all_heavy_lanes=device"


def _stage_required_device_authority(
    gpu_audit: dict[str, Any],
) -> tuple[bool, str]:
    """Certify declared device stages without claiming the full fixed point.

    ``device_required`` remains the stronger whole-frontier contract.  This
    check is deliberately based only on a required-mode structured audit and
    its exact manifest contracts; legacy terminal residency markers are not a
    valid requirement for a hybrid, stage-scoped owner.
    """

    if (
        not isinstance(gpu_audit, dict)
        or gpu_audit.get("status") != "valid"
        or not gpu_audit.get("passed", False)
    ):
        return False, "stage_audit_invalid"
    if gpu_audit.get("expected_mode") != "required":
        return False, "stage_requested_mode_not_required"
    if not gpu_audit.get("backend_selected_observed", False):
        return False, "stage_backend_not_selected"
    if not gpu_audit.get("heavy_commit_observed", False):
        return False, "stage_heavy_commit_missing"
    forbidden_evidence = (
        ("fallback_observed", "stage_fallback_observed"),
        ("heavy_fallback_observed", "stage_heavy_fallback_observed"),
        ("policy_invalid_observed", "stage_policy_invalid_observed"),
        ("error_observed", "stage_error_observed"),
    )
    for field, reason in forbidden_evidence:
        if gpu_audit.get(field, False):
            return False, reason
    if gpu_audit.get("open_publication_transaction_sequences", []):
        return False, "stage_publication_transaction_open"
    if gpu_audit.get("missing_required_stage_contracts", []):
        return False, "stage_contract_missing"
    if gpu_audit.get("invalid_required_stage_contracts", []):
        return False, "stage_contract_invalid"

    contracts = gpu_audit.get("required_stage_contracts")
    results = gpu_audit.get("stage_contract_results")
    if not isinstance(contracts, list) or not contracts:
        return False, "stage_contract_inventory_missing"
    if not isinstance(results, list) or len(results) != len(contracts):
        return False, "stage_contract_result_inventory_mismatch"

    trajectory_iterations = gpu_audit.get("trajectory_iterations")
    trajectory_phase_iterations = gpu_audit.get("trajectory_phase_iterations")
    for contract_index, (contract, result) in enumerate(zip(contracts, results)):
        if not isinstance(contract, dict) or not isinstance(result, dict):
            return False, f"stage_contract_result_invalid:{contract_index}"
        if (
            result.get("contract_index") != contract_index
            or result.get("contract") != contract
            or result.get("passed") is not True
            or not isinstance(result.get("match_count"), int)
            or isinstance(result.get("match_count"), bool)
            or result["match_count"] <= 0
            or result.get("generation_strictly_increasing") is not True
            or result.get("duplicate_commit_keys") != []
            or result.get("unexpected_match_sequences") != []
            or result.get("unexpected_trajectory_iterations") != []
            or result.get("missing_trajectory_iterations") != []
        ):
            return False, f"stage_contract_result_invalid:{contract_index}"
        coverage = contract.get("coverage")
        if coverage == "trajectory":
            expected_iterations = trajectory_iterations
            contract_trajectory_phase = contract.get("trajectory_phase")
            if contract_trajectory_phase is not None:
                if (
                    not isinstance(contract_trajectory_phase, str)
                    or not contract_trajectory_phase
                    or not isinstance(trajectory_phase_iterations, dict)
                    or not isinstance(
                        trajectory_phase_iterations.get(contract_trajectory_phase),
                        list,
                    )
                    or result.get("unexpected_trajectory_phases") != []
                    or result.get("missing_trajectory_phase_sequences") != []
                ):
                    return False, f"stage_trajectory_phase_invalid:{contract_index}"
                expected_iterations = trajectory_phase_iterations[
                    contract_trajectory_phase
                ]
            if (
                not isinstance(expected_iterations, list)
                or not expected_iterations
                or result.get("covered_trajectory_iterations")
                != expected_iterations
            ):
                return False, f"stage_trajectory_coverage_invalid:{contract_index}"
        elif coverage == "once":
            if result["match_count"] != 1:
                return False, f"stage_once_coverage_invalid:{contract_index}"
        else:
            return False, f"stage_coverage_invalid:{contract_index}"
    return True, f"declared_stage_contracts_satisfied={len(contracts)}"


def _stage_required_pass_ownership(
    pass_result: dict[str, Any],
) -> tuple[bool, bool, str]:
    """Apply the scoped ownership contract to one completed solver pass."""

    if not isinstance(pass_result, dict):
        return False, False, "stage_pass_result_invalid"
    gpu_audit = pass_result.get("gpu_audit")
    runtime_evidence = pass_result.get("runtime_evidence")
    if not isinstance(gpu_audit, dict) or not isinstance(runtime_evidence, dict):
        return False, False, "stage_pass_evidence_invalid"
    stage_authority_ok, stage_authority_reason = (
        _stage_required_device_authority(gpu_audit)
    )
    passed = bool(
        pass_result.get("executed", False)
        and pass_result.get("execution_passed", False)
        and gpu_audit.get("passed", False)
        and runtime_evidence.get("fallback_observed") == "false"
        and runtime_evidence.get("structured_nonzero_pack_fallback_observed")
        == "false"
        and stage_authority_ok
    )
    return passed, stage_authority_ok, stage_authority_reason


def compare_case_to_root(
    case: CaseSpec,
    current_root: Path,
    *,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float = DEFAULT_ROW_NUMERIC_TOL,
    contract_tolerances: dict[str, float] | None = None,
    enforce_archive_rows: bool = False,
) -> dict[str, Any]:
    tolerances = DEFAULT_CONTRACT_TOLERANCES | (contract_tolerances or {})
    archive_profiles = {
        contract.artifact: contract.archive_comparison_profile
        for contract in case.contracts
        if contract.archive_comparison_profile is not None
    }
    channels: dict[str, dict[str, Any]] = {}
    for artifact in STANDARD_ARTIFACTS:
        archive_profile = archive_profiles.get(artifact)
        if archive_profile is not None and not enforce_archive_rows:
            channels[artifact] = (
                compare_run000016_archive_pass2_standard_channel(
                    case.reference_dir / artifact, current_root / artifact
                )
            )
        else:
            channels[artifact] = compare_standard_channel(
                case.reference_dir / artifact,
                current_root / artifact,
                energy_tol=energy_tol,
                observable_tol=observable_tol,
                row_policy="strict" if enforce_archive_rows else "none",
                row_numeric_tol=row_numeric_tol,
                case_name=case.name,
            )
    current_is_archive = current_root.resolve() == case.reference_dir.resolve()
    contracts = [
        compare_artifact(
            contract.kind,
            case.reference_dir / contract.artifact,
            (
                current_root / contract.artifact
                if current_is_archive
                else _contract_current_path(current_root, contract)
            ),
            abs_tol=tolerances[contract.kind],
            case_name=case.name,
            enforce_trajectory=False,
            archive_comparison_profile=contract.archive_comparison_profile,
        )
        for contract in case.contracts
    ]
    return {
        "passed": all(value["passed"] for value in channels.values())
        and all(value["passed"] for value in contracts),
        "channels": channels,
        "contracts": contracts,
    }


def compare_run_roots(
    case: CaseSpec,
    reference_root: Path,
    current_root: Path,
    *,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float = DEFAULT_ROW_NUMERIC_TOL,
    contract_tolerances: dict[str, float] | None = None,
) -> dict[str, Any]:
    tolerances = DEFAULT_CONTRACT_TOLERANCES | (contract_tolerances or {})
    channels = {
        artifact: compare_standard_channel(
            reference_root / artifact,
            current_root / artifact,
            energy_tol=energy_tol,
            observable_tol=observable_tol,
            row_policy="strict",
            row_numeric_tol=row_numeric_tol,
            case_name=case.name,
        )
        for artifact in STANDARD_ARTIFACTS
    }
    reference_is_archive = reference_root.resolve() == case.reference_dir.resolve()
    contracts = [
        compare_artifact(
            contract.kind,
            (
                reference_root / contract.artifact
                if reference_is_archive
                else _contract_current_path(reference_root, contract)
            ),
            _contract_current_path(current_root, contract),
            abs_tol=tolerances[contract.kind],
            case_name=case.name,
        )
        for contract in case.contracts
    ]
    return {
        "passed": all(value["passed"] for value in channels.values())
        and all(value["passed"] for value in contracts),
        "channels": channels,
        "contracts": contracts,
    }


def _case_output_artifacts(case: CaseSpec) -> tuple[str, ...]:
    return tuple(
        sorted(
            set(STANDARD_ARTIFACTS)
            | {contract.current_artifact for contract in case.contracts}
        )
    )


def _contract_current_path(root: Path, contract: ArtifactContract) -> Path:
    if contract.source_pass == "canonical":
        return root / contract.current_artifact
    return root / "passes" / contract.source_pass / contract.current_artifact


def _regular_file_state(path: Path, expected_sha256: str | None = None) -> dict[str, Any]:
    state: dict[str, Any] = {
        "path": str(path),
        "present": False,
        "regular": False,
        "symlink": path.is_symlink(),
        "size_bytes": 0,
        "sha256": "",
        "expected_sha256": expected_sha256 or "",
        "matches_expected": False,
    }
    if state["symlink"] or not path.exists() or not path.is_file():
        return state
    state["present"] = True
    state["regular"] = True
    state["size_bytes"] = path.stat().st_size
    state["sha256"] = file_sha256(path)
    state["matches_expected"] = (
        expected_sha256 is None or state["sha256"] == expected_sha256
    )
    return state


def _assert_executable_snapshot(
    snapshot: Path, expected_sha256: str, context: str
) -> dict[str, Any]:
    state = _regular_file_state(snapshot, expected_sha256)
    writable_bits = snapshot.stat().st_mode & 0o222 if state["regular"] else 0
    if (
        state["symlink"]
        or not state["regular"]
        or not state["matches_expected"]
        or writable_bits
    ):
        raise OracleError(
            f"{context}: executable snapshot integrity failure: "
            f"regular={state['regular']} symlink={state['symlink']} "
            f"matches_expected={state['matches_expected']} writable_bits={writable_bits:o}"
        )
    state["writable_bits"] = writable_bits
    return state


def _assert_archive_namelist_pin(case: CaseSpec) -> None:
    expected = case.hashes["hfbtho_NAMELIST.dat"]
    state = _regular_file_state(case.namelist, expected)
    if not state["regular"] or not state["matches_expected"]:
        raise OracleError(f"{case.name}: archived namelist changed during oracle run")


def _restart_consumption_evidence(path: Path, *, required: bool) -> dict[str, Any]:
    evidence: dict[str, Any] = {
        "required": required,
        "path": str(path),
        "regular": False,
        "read_marker_count": 0,
        "scratch_fallback_observed": False,
        "corruption_observed": False,
        "consumed": False,
        "passed": not required,
        "reason": "not_applicable" if not required else "restart_output_missing",
    }
    if not required:
        return evidence
    state = _regular_file_state(path)
    evidence["regular"] = state["regular"]
    if not state["regular"]:
        return evidence
    try:
        text = path.read_text(encoding="utf-8", errors="strict")
    except (OSError, UnicodeError):
        evidence["reason"] = "restart_output_unreadable"
        return evidence
    marker_count = len(RESTART_READ_PATTERN.findall(text))
    scratch_fallback = RESTART_SCRATCH_FALLBACK in text
    corruption = RESTART_CORRUPTION_MARKER in text
    consumed = marker_count > 0 and not scratch_fallback and not corruption
    evidence.update(
        read_marker_count=marker_count,
        scratch_fallback_observed=scratch_fallback,
        corruption_observed=corruption,
        consumed=consumed,
        passed=(consumed if required else True),
        reason=(
            "restart_checkpoint_read"
            if consumed
            else (
                "restart_checkpoint_corrupt"
                if corruption
                else (
                    "restart_fell_back_to_scratch"
                    if scratch_fallback
                    else "restart_read_marker_missing"
                )
            )
        ),
    )
    return evidence


def _clear_current_outputs(run_dir: Path, artifacts: Iterable[str]) -> None:
    for artifact in artifacts:
        path = run_dir / artifact
        if not path.exists() and not path.is_symlink():
            continue
        if path.is_symlink() or not path.is_file():
            raise OracleError(f"refusing unexpected output path before restart: {path}")
        path.unlink()


def _snapshot_pass_artifacts(
    run_dir: Path, pass_dir: Path, artifacts: Iterable[str]
) -> dict[str, dict[str, Any]]:
    snapshot: dict[str, dict[str, Any]] = {}
    for artifact in artifacts:
        source = run_dir / artifact
        source_state = _regular_file_state(source)
        if source_state["symlink"] or (source.exists() and not source_state["regular"]):
            raise OracleError(f"refusing unexpected solver artifact path: {source}")
        target = pass_dir / artifact
        if source_state["regular"]:
            shutil.copy2(source, target)
            target_state = _regular_file_state(target, source_state["sha256"])
        else:
            target_state = _regular_file_state(target)
        snapshot[artifact] = {
            "source": source_state,
            "snapshot": target_state,
        }
    return snapshot


def _snapshot_pass_checkpoint(
    run_dir: Path,
    pass_dir: Path,
    checkpoint_state: dict[str, Any],
    *,
    enabled: bool,
) -> dict[str, Any]:
    source = run_dir / CHECKPOINT_FILENAME
    target = pass_dir / CHECKPOINT_FILENAME
    evidence: dict[str, Any] = {
        "enabled": enabled,
        "copied": False,
        "source": checkpoint_state,
        "snapshot": _regular_file_state(target),
        "live_after_snapshot": checkpoint_state,
        "reason": "opt_in_disabled" if not enabled else "checkpoint_missing",
    }
    if not enabled:
        return evidence
    if checkpoint_state["symlink"] or (
        source.exists() and not checkpoint_state["regular"]
    ):
        raise OracleError(f"refusing unexpected checkpoint source path: {source}")
    if target.exists() or target.is_symlink():
        raise OracleError(f"refusing existing checkpoint snapshot path: {target}")
    if not checkpoint_state["regular"]:
        return evidence

    shutil.copy2(source, target)
    target_state = _regular_file_state(target, checkpoint_state["sha256"])
    live_state = _regular_file_state(source, checkpoint_state["sha256"])
    if not target_state["regular"] or not target_state["matches_expected"]:
        raise OracleError(f"checkpoint snapshot integrity failure: {target}")
    if not live_state["regular"] or not live_state["matches_expected"]:
        raise OracleError(
            f"live checkpoint changed while taking pass snapshot: {source}"
        )
    evidence.update(
        copied=True,
        snapshot=target_state,
        live_after_snapshot=live_state,
        reason="checkpoint_snapshotted",
    )
    return evidence


def _execute_solver_pass(
    manifest: OracleManifest,
    case: CaseSpec,
    backend: str,
    executable: Path,
    snapshot: Path,
    snapshot_sha256: str,
    build: dict[str, Any],
    run_dir: Path,
    pass_name: str,
    pass_role: str,
    artifacts: tuple[str, ...],
    timeout_sec: int,
    gpu_env_overrides: dict[str, str] | None = None,
    preserve_checkpoints: bool = False,
) -> tuple[dict[str, Any], dict[str, Any]]:
    pass_dir = run_dir / "passes" / pass_name
    pass_dir.mkdir(parents=True)
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    expected_namelist_sha = case.hashes["hfbtho_NAMELIST.dat"]
    snapshot_before = _assert_executable_snapshot(
        snapshot, snapshot_sha256, f"{case.name}/{backend}/{pass_name}/before"
    )
    input_before = _regular_file_state(copied_namelist, expected_namelist_sha)
    if not input_before["regular"] or not input_before["matches_expected"]:
        raise OracleError(f"{case.name}/{backend}/{pass_name}: copied namelist is not pinned")
    _assert_archive_namelist_pin(case)
    checkpoint_before = _regular_file_state(run_dir / CHECKPOINT_FILENAME)
    if pass_role == "scratch" and (
        checkpoint_before["present"] or checkpoint_before["symlink"]
    ):
        raise OracleError(
            f"{case.name}/{backend}/{pass_name}: scratch pass unexpectedly has a checkpoint"
        )

    environment, env_delta, sanitized_keys, audit_path = _runtime_environment(
        case,
        backend,
        run_dir,
        pass_name,
        gpu_env_overrides=gpu_env_overrides,
    )
    provenance = _run_provenance(
        manifest,
        case,
        backend,
        executable,
        snapshot,
        build,
        environment,
        env_delta,
        sanitized_keys,
        audit_path,
        pass_name,
        pass_role,
        gpu_env_overrides=gpu_env_overrides,
    )
    provenance_path = pass_dir / "provenance.json"
    provenance_path.write_text(
        json.dumps(provenance, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )

    stdout_path = pass_dir / "run.log"
    stderr_path = pass_dir / "stderr.log"
    timed_out = False
    return_code = 0
    lock_mode = "gpu-default" if backend == "gpu" else "cpu-gogny"
    with gogny_truth_set.gpu_execution_lock(lock_mode) as gpu_lock_wait_sec:
        # Queueing for the shared GPU is campaign overhead, not solver wall time.
        started_at = utc_now()
        start = time.monotonic()
        try:
            with stdout_path.open("w", encoding="utf-8") as stdout, stderr_path.open(
                "w", encoding="utf-8"
            ) as stderr:
                process = subprocess.run(
                    [str(snapshot)],
                    cwd=run_dir,
                    env=environment,
                    stdout=stdout,
                    stderr=stderr,
                    timeout=timeout_sec,
                    check=False,
                )
                return_code = process.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            return_code = 124
        ended_at = utc_now()
        elapsed = time.monotonic() - start

    snapshot_after = _assert_executable_snapshot(
        snapshot, snapshot_sha256, f"{case.name}/{backend}/{pass_name}/after"
    )
    _assert_archive_namelist_pin(case)
    input_after = _regular_file_state(copied_namelist, expected_namelist_sha)
    checkpoint_after = _regular_file_state(run_dir / CHECKPOINT_FILENAME)
    checkpoint_snapshot = _snapshot_pass_checkpoint(
        run_dir,
        pass_dir,
        checkpoint_after,
        enabled=preserve_checkpoints,
    )
    artifact_snapshot = _snapshot_pass_artifacts(
        run_dir, pass_dir, artifacts
    )
    if backend == "gpu":
        if audit_path is None:
            raise OracleError(f"{case.name}/{backend}/{pass_name}: GPU audit path missing")
        gpu_audit = validate_gpu_audit_jsonl(
            audit_path,
            env_delta["HFBTHO_GPU_MODE"],
            case.gpu_stage_contracts[pass_name],
            pass_dir / GPU_TRAJECTORY_ARTIFACT,
            gpu_expectation=_gpu_expectation_for_pass(case, pass_name),
        )
    else:
        gpu_audit = {"status": "not_applicable", "passed": True}
    runtime_evidence = (
        gogny_truth_set.parse_observed_runtime_evidence(stdout_path, stderr_path)
        if backend == "gpu"
        else {}
    )
    input_unchanged = bool(
        input_after["regular"] and input_after["matches_expected"]
    )
    restart_consumption = _restart_consumption_evidence(
        run_dir / "thoout.dat", required=pass_role == "restart"
    )
    pass_result = {
        "name": pass_name,
        "role": pass_role,
        "gpu_expectation": _gpu_expectation_for_pass(case, pass_name),
        "gpu_stage_contracts": _gpu_stage_contract_payloads(
            case.gpu_stage_contracts[pass_name]
        ),
        "executed": True,
        "started_at": started_at,
        "ended_at": ended_at,
        "elapsed_sec": elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "timeout_sec": timeout_sec,
        "timed_out": timed_out,
        "return_code": return_code,
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "provenance_path": str(provenance_path),
        "input_before": input_before,
        "input_after": input_after,
        "input_unchanged": input_unchanged,
        "executable_snapshot_before": snapshot_before,
        "executable_snapshot_after": snapshot_after,
        "checkpoint_before": checkpoint_before,
        "checkpoint_after": checkpoint_after,
        "checkpoint_snapshot": checkpoint_snapshot,
        "artifacts": artifact_snapshot,
        "gpu_audit": gpu_audit,
        "runtime_evidence": runtime_evidence,
        "restart_consumption": restart_consumption,
    }
    # Keep process/restart viability separate from ownership certification.
    # An otherwise successful GPU pass can fail its audit solely because an
    # unpromoted workflow produced neither a heavy device commit nor an
    # explicit heavyweight fallback.  Its checkpoint is still needed for the
    # independent restart-phase science comparison; the workflow remains
    # failed overall because ``passed`` continues to require the audit.
    pass_result["execution_passed"] = bool(
        return_code == 0
        and not timed_out
        and input_unchanged
        and restart_consumption["passed"]
    )
    pass_result["passed"] = bool(
        pass_result["execution_passed"] and gpu_audit["passed"]
    )
    if not restart_consumption["passed"]:
        pass_result["reason"] = restart_consumption["reason"]
    provenance["gpu_audit"] = gpu_audit
    provenance["process"] = {
        "started_at": started_at,
        "ended_at": ended_at,
        "elapsed_sec": elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "timeout_sec": timeout_sec,
        "timed_out": timed_out,
        "return_code": return_code,
    }
    provenance["input_integrity"] = {
        "before": input_before,
        "after": input_after,
        "unchanged": input_unchanged,
    }
    provenance["executable_snapshot_integrity"] = {
        "before": snapshot_before,
        "after": snapshot_after,
        "expected_sha256": snapshot_sha256,
    }
    provenance["checkpoint"] = {
        "before": checkpoint_before,
        "after": checkpoint_after,
        "snapshot": checkpoint_snapshot,
        "restart_consumption": restart_consumption,
    }
    provenance["artifacts"] = artifact_snapshot
    provenance_path.write_text(
        json.dumps(provenance, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    return pass_result, provenance


def _not_run_pass(
    pass_name: str,
    pass_role: str,
    reason: str,
    gpu_expectation: str,
    gpu_stage_contracts: Iterable[GPUStageContract] = (),
) -> dict[str, Any]:
    return {
        "name": pass_name,
        "role": pass_role,
        "gpu_expectation": gpu_expectation,
        "gpu_stage_contracts": _gpu_stage_contract_payloads(gpu_stage_contracts),
        "executed": False,
        "execution_passed": False,
        "passed": False,
        "reason": reason,
        "started_at": "",
        "ended_at": "",
        "elapsed_sec": 0.0,
        "gpu_lock_wait_sec": 0.0,
        "timeout_sec": 0,
        "timed_out": False,
        "return_code": None,
        "gpu_audit": {"status": "not_run", "passed": False, "reason": reason},
        "runtime_evidence": {},
        "restart_consumption": {
            "required": pass_role == "restart",
            "consumed": False,
            "passed": False,
            "reason": "pass_not_run",
        },
        "artifacts": {},
    }


def _aggregate_gpu_audits(
    backend: str, passes: dict[str, dict[str, Any]]
) -> dict[str, Any]:
    if backend != "gpu":
        return {"status": "not_applicable", "passed": True, "passes": {}}
    per_pass = {name: value["gpu_audit"] for name, value in passes.items()}
    complete = all(
        passes[name]["executed"] and per_pass[name].get("passed")
        for name, _ in PASS_DEFINITIONS
    )
    fallback_locations = [
        {"pass": name, "sequence": sequence}
        for name, audit in per_pass.items()
        for sequence in audit.get("fallback_sequences", [])
    ]
    invalid_policy_locations = [
        {"pass": name, "sequence": sequence}
        for name, audit in per_pass.items()
        for sequence in audit.get("policy_invalid_sequences", [])
    ]
    heavy_fallback_locations = [
        {"pass": name, "sequence": sequence}
        for name, audit in per_pass.items()
        for sequence in audit.get("heavy_fallback_sequences", [])
    ]
    heavy_commit_locations = [
        {"pass": name, "sequence": sequence}
        for name, audit in per_pass.items()
        for sequence in audit.get("heavy_commit_sequences", [])
    ]
    declared_host_noop_locations = [
        {"pass": name, "sequence": sequence}
        for name, audit in per_pass.items()
        for sequence in audit.get("declared_host_noop_sequences", [])
    ]
    return {
        "status": "valid" if complete else "invalid",
        "passed": complete,
        "reason": "" if complete else "both pass audits must be independently valid",
        "sequence_scope": "independent_per_pass",
        "passes": per_pass,
        "record_count": sum(
            int(audit.get("record_count", 0)) for audit in per_pass.values()
        ),
        "fallback_observed": bool(fallback_locations),
        "fallback_locations": fallback_locations,
        "policy_invalid_observed": bool(invalid_policy_locations),
        "policy_invalid_locations": invalid_policy_locations,
        "heavy_fallback_observed": bool(heavy_fallback_locations),
        "heavy_fallback_locations": heavy_fallback_locations,
        "heavy_commit_observed": bool(heavy_commit_locations),
        "heavy_commit_locations": heavy_commit_locations,
        "declared_host_noop_observed": bool(declared_host_noop_locations),
        "declared_host_noop_locations": declared_host_noop_locations,
    }


def _materialize_canonical_artifacts(
    run_dir: Path, artifacts: tuple[str, ...]
) -> dict[str, dict[str, Any]]:
    _clear_current_outputs(run_dir, artifacts)
    mapping: dict[str, dict[str, Any]] = {}
    for artifact in artifacts:
        source_pass = "pass1" if artifact == "hfbtho.out" else "pass2"
        source = run_dir / "passes" / source_pass / artifact
        target = run_dir / artifact
        source_state = _regular_file_state(source)
        if source_state["symlink"] or (source.exists() and not source_state["regular"]):
            raise OracleError(f"refusing unexpected pass artifact path: {source}")
        if source_state["regular"]:
            shutil.copy2(source, target)
        target_state = _regular_file_state(target, source_state["sha256"] or None)
        mapping[artifact] = {
            "source_pass": source_pass,
            "source_path": str(source),
            "target_path": str(target),
            "materialized": bool(
                source_state["regular"] and target_state["matches_expected"]
            ),
            "source": source_state,
            "target": target_state,
        }
    return mapping


def _combine_pass_logs(
    run_dir: Path, passes: dict[str, dict[str, Any]], filename: str
) -> Path:
    destination = run_dir / filename
    with destination.open("w", encoding="utf-8") as output:
        for pass_name, _ in PASS_DEFINITIONS:
            item = passes[pass_name]
            output.write(f"[ORACLE_PASS] {pass_name} role={item['role']}\n")
            if not item["executed"]:
                output.write(f"[ORACLE_PASS] not_run reason={item['reason']}\n")
                continue
            source_key = "stdout_path" if filename == "run.log" else "stderr_path"
            source = Path(item[source_key])
            text = source.read_text(encoding="utf-8", errors="replace")
            output.write(text)
            if text and not text.endswith("\n"):
                output.write("\n")
    return destination


def execute_case(
    manifest: OracleManifest,
    case: CaseSpec,
    backend: str,
    executable: Path,
    run_dir: Path,
    *,
    timeout_override: int | None,
    allow_unverified_build_provenance: bool,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float,
    contract_tolerances: dict[str, float] | None,
    enforce_archive_rows: bool,
    gpu_env_overrides: dict[str, str] | None = None,
    preserve_checkpoints: bool = False,
) -> dict[str, Any]:
    if run_dir.exists():
        raise OracleError(f"refusing to reuse existing run directory: {run_dir}")
    build = _verified_build_provenance(
        executable, backend, allow_unverified=allow_unverified_build_provenance
    )
    run_dir.mkdir(parents=True)
    snapshot = run_dir / "hfbtho_executable.snapshot"
    shutil.copy2(executable, snapshot)
    snapshot_digest = file_sha256(snapshot)
    if build["status"] == "verified" and snapshot_digest != build["manifest_binary_sha256"]:
        raise OracleError(
            f"{case.name}/{backend}: executable changed while taking immutable snapshot"
        )
    snapshot.chmod(snapshot.stat().st_mode & ~0o222)
    _assert_executable_snapshot(
        snapshot, snapshot_digest, f"{case.name}/{backend}/campaign_start"
    )
    shutil.copy2(case.namelist, run_dir / "hfbtho_NAMELIST.dat")
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    copied_digest = file_sha256(copied_namelist)
    if copied_digest != case.hashes["hfbtho_NAMELIST.dat"]:
        raise OracleError(f"{case.name}/{backend}: copied namelist does not match archive pin")
    copied_namelist.chmod(copied_namelist.stat().st_mode & ~0o222)
    _assert_archive_namelist_pin(case)
    timeout_sec = timeout_override if timeout_override is not None else case.timeout_sec
    workflow_start = time.monotonic()
    pass_results: dict[str, dict[str, Any]] = {}
    pass1, pass1_provenance = _execute_solver_pass(
        manifest,
        case,
        backend,
        executable,
        snapshot,
        snapshot_digest,
        build,
        run_dir,
        "pass1",
        "scratch",
        _case_output_artifacts(case),
        timeout_sec,
        gpu_env_overrides=gpu_env_overrides,
        preserve_checkpoints=preserve_checkpoints,
    )
    pass_results["pass1"] = pass1
    pass1_hfb = pass1["artifacts"].get("hfbtho.out", {}).get("snapshot", {})
    checkpoint = pass1["checkpoint_after"]
    restart_gate_reasons: list[str] = []
    if not pass1["execution_passed"]:
        restart_gate_reasons.append("pass1_execution_failed")
    if not pass1_hfb.get("regular"):
        restart_gate_reasons.append("pass1_hfbtho_output_missing")
    if not checkpoint["regular"] or checkpoint["size_bytes"] <= 0:
        restart_gate_reasons.append("pass1_checkpoint_missing_or_empty")

    artifacts = _case_output_artifacts(case)
    if restart_gate_reasons:
        pass_results["pass2"] = _not_run_pass(
            "pass2",
            "restart",
            ",".join(restart_gate_reasons),
            _gpu_expectation_for_pass(case, "pass2"),
            case.gpu_stage_contracts["pass2"],
        )
    else:
        _clear_current_outputs(run_dir, artifacts)
        pass2, _ = _execute_solver_pass(
            manifest,
            case,
            backend,
            executable,
            snapshot,
            snapshot_digest,
            build,
            run_dir,
            "pass2",
            "restart",
            artifacts,
            timeout_sec,
            gpu_env_overrides=gpu_env_overrides,
            preserve_checkpoints=preserve_checkpoints,
        )
        pass_results["pass2"] = pass2

    _assert_executable_snapshot(
        snapshot, snapshot_digest, f"{case.name}/{backend}/campaign_end"
    )

    artifact_mapping = _materialize_canonical_artifacts(run_dir, artifacts)
    aggregate_stdout = _combine_pass_logs(run_dir, pass_results, "run.log")
    aggregate_stderr = _combine_pass_logs(run_dir, pass_results, "stderr.log")
    elapsed = sum(item["elapsed_sec"] for item in pass_results.values())
    gpu_lock_wait_sec = sum(
        float(item.get("gpu_lock_wait_sec", 0.0)) for item in pass_results.values()
    )
    workflow_elapsed = max(
        0.0, time.monotonic() - workflow_start - gpu_lock_wait_sec
    )
    started_at = pass1["started_at"]
    ended_at = (
        pass_results["pass2"]["ended_at"]
        if pass_results["pass2"]["executed"]
        else pass1["ended_at"]
    )
    timed_out = any(item["timed_out"] for item in pass_results.values())
    if pass1["return_code"] != 0:
        return_code = pass1["return_code"]
    elif pass_results["pass2"]["executed"]:
        return_code = pass_results["pass2"]["return_code"]
    else:
        return_code = 125

    gpu_audit = _aggregate_gpu_audits(backend, pass_results)
    audit_passed = bool(gpu_audit["passed"])

    archive_comparison = compare_case_to_root(
        case,
        run_dir,
        energy_tol=energy_tol,
        observable_tol=observable_tol,
        row_numeric_tol=row_numeric_tol,
        contract_tolerances=contract_tolerances,
        enforce_archive_rows=enforce_archive_rows,
    )
    if backend == "gpu":
        evidence = gogny_truth_set.parse_observed_runtime_evidence(
            aggregate_stdout, aggregate_stderr
        )
        evidence["structured_audit_fallback_observed"] = str(
            gpu_audit["fallback_observed"]
        ).lower()
        evidence["structured_audit_fallback_sequences"] = ",".join(
            f"{item['pass']}:{item['sequence']}"
            for item in gpu_audit["fallback_locations"]
        )
        evidence["structured_audit_policy_invalid_observed"] = str(
            gpu_audit["policy_invalid_observed"]
        ).lower()
        evidence["structured_audit_heavy_fallback_observed"] = str(
            gpu_audit["heavy_fallback_observed"]
        ).lower()
        evidence["structured_audit_heavy_commit_observed"] = str(
            gpu_audit["heavy_commit_observed"]
        ).lower()
        evidence["structured_audit_declared_host_noop_observed"] = str(
            gpu_audit["declared_host_noop_observed"]
        ).lower()
        evidence["passes"] = {
            name: item["runtime_evidence"] for name, item in pass_results.items()
        }
        pass_expectations = _resolved_gpu_pass_expectations(case)
        pass_ownership: dict[str, dict[str, Any]] = {}
        for pass_name, _ in PASS_DEFINITIONS:
            item = pass_results[pass_name]
            expectation = pass_expectations[pass_name]
            pass_audit = item["gpu_audit"]
            pass_evidence = item["runtime_evidence"]
            if expectation == "device_required":
                terminal_authority_ok, terminal_authority_reason = (
                    _required_terminal_device_authority(pass_audit, pass_evidence)
                )
                passed = bool(
                    item["executed"]
                    and pass_audit.get("passed")
                    and pass_evidence.get("terminal_device_authority_observed")
                    == "true"
                    and pass_evidence.get("fallback_observed") == "false"
                    and pass_evidence.get(
                        "structured_nonzero_pack_fallback_observed"
                    )
                    == "false"
                    and not pass_audit.get("fallback_observed", False)
                    and not pass_audit.get("policy_invalid_observed", False)
                    and terminal_authority_ok
                )
                reason = (
                    "terminal device authority without legacy or structured-audit fallback"
                    if passed
                    else (
                        "device_required pass lacked terminal device authority, valid audit, "
                        "or observed fallback"
                    )
                )
            elif expectation == "stage_required":
                passed, stage_authority_ok, stage_authority_reason = (
                    _stage_required_pass_ownership(item)
                )
                terminal_authority_ok = True
                terminal_authority_reason = "not_required_for_stage_scoped_owner"
                reason = (
                    "required-mode declared GPU stage ownership without fallback"
                    if passed
                    else (
                        "stage_required pass lacked valid execution, complete declared "
                        "stage ownership, or observed fallback"
                    )
                )
            elif expectation == "fallback_allowed":
                terminal_authority_ok = True
                terminal_authority_reason = "not_required"
                passed = bool(
                    item["executed"]
                    and pass_audit.get("passed")
                    and not pass_audit.get("policy_invalid_observed", False)
                )
                reason = (
                    "explicit auto-mode fallback, device commit, or declared host-noop "
                    "audit evidence accepted"
                    if passed
                    else (
                        "fallback_allowed pass lacked valid explicit auto-mode fallback, "
                        "device commit, or declared host-noop audit evidence"
                    )
                )
            else:
                terminal_authority_ok = True
                terminal_authority_reason = "planned_cpu_frontier"
                passed = bool(
                    item["executed"]
                    and pass_audit.get("passed")
                    and pass_audit.get("planned_cpu_selection_observed")
                    and not pass_audit.get("fallback_observed", False)
                    and not pass_audit.get("policy_invalid_observed", False)
                    and not pass_audit.get("device_transfer_observed", False)
                    and not pass_audit.get("heavy_commit_observed", False)
                    and not pass_audit.get("error_observed", False)
                )
                reason = (
                    "required-mode topology-planned coherent CPU nonlinear frontier"
                    if passed
                    else (
                        "planned_cpu pass lacked a valid non-fallback CPU owner "
                        "selection or observed device work"
                    )
                )
            ownership_item = {
                "gpu_expectation": expectation,
                "passed": passed,
                "reason": reason,
                "terminal_authority_ok": terminal_authority_ok,
                "terminal_authority_reason": terminal_authority_reason,
            }
            if expectation == "stage_required":
                ownership_item.update(
                    stage_authority_ok=stage_authority_ok,
                    stage_authority_reason=stage_authority_reason,
                )
            pass_ownership[pass_name] = ownership_item
            item["ownership_passed"] = passed
            item["ownership_reason"] = reason
        ownership_passed = audit_passed and all(
            item["passed"] for item in pass_ownership.values()
        )
        unique_expectations = set(pass_expectations.values())
        if unique_expectations == {"device_required"}:
            ownership_reason = (
                "terminal device authority without legacy or structured-audit fallback"
                if ownership_passed
                else (
                    "device_required case lacked terminal device authority, valid audit, "
                    "or observed fallback"
                )
            )
        elif unique_expectations == {"stage_required"}:
            ownership_reason = (
                "required-mode declared GPU stage ownership without fallback"
                if ownership_passed
                else (
                    "stage_required case lacked valid execution or complete declared "
                    "stage ownership"
                )
            )
        elif unique_expectations == {"fallback_allowed"}:
            ownership_reason = (
                "fallback allowed for this unsupported/non-Gogny oracle family"
                if ownership_passed
                else (
                    "fallback_allowed case lacked explicit fallback, device commit, "
                    "or declared host-noop audit evidence"
                )
            )
        elif unique_expectations == {"planned_cpu"}:
            ownership_reason = (
                "required-mode topology-planned coherent CPU nonlinear frontier"
                if ownership_passed
                else "planned_cpu case lacked valid explicit CPU owner selection"
            )
        else:
            ownership_reason = (
                "all pass-specific GPU ownership expectations satisfied"
                if ownership_passed
                else "one or more pass-specific GPU ownership expectations failed"
            )
    else:
        evidence = {}
        pass_ownership = {}
        ownership_passed = True
        ownership_reason = "CPU backend"
    process_passed = all(item["passed"] for item in pass_results.values())
    provenance = dict(pass1_provenance)
    for pass_specific_key in (
        "pass",
        "pass_role",
        "artifacts",
        "checkpoint",
        "input_integrity",
    ):
        provenance.pop(pass_specific_key, None)
    provenance["schema_version"] = 5
    provenance["workflow"] = "reference16_two_pass_scratch_then_restart"
    provenance["gpu_expectation"] = case.gpu_expectation
    provenance["gpu_pass_expectations"] = _resolved_gpu_pass_expectations(case)
    provenance["gpu_stage_contracts"] = {
        pass_name: _gpu_stage_contract_payloads(
            case.gpu_stage_contracts[pass_name]
        )
        for pass_name, _ in PASS_DEFINITIONS
    }
    provenance["gpu_pass_ownership"] = pass_ownership
    provenance["canonical_artifact_mapping"] = artifact_mapping
    provenance["preserve_checkpoints"] = preserve_checkpoints
    provenance["passes"] = {
        name: {
            "role": item["role"],
            "gpu_expectation": item["gpu_expectation"],
            "gpu_stage_contracts": item["gpu_stage_contracts"],
            "executed": item["executed"],
            "passed": item["passed"],
            "reason": item.get("reason", ""),
            "provenance_path": item.get("provenance_path", ""),
            "process": {
                key: item[key]
                for key in (
                    "started_at",
                    "ended_at",
                    "elapsed_sec",
                    "gpu_lock_wait_sec",
                    "timeout_sec",
                    "timed_out",
                    "return_code",
                )
            },
            "gpu_audit": item["gpu_audit"],
            "restart_consumption": item["restart_consumption"],
            "checkpoint_snapshot": item.get("checkpoint_snapshot", {}),
        }
        for name, item in pass_results.items()
    }
    provenance["gpu_audit"] = gpu_audit
    provenance["process"] = {
        "started_at": started_at,
        "ended_at": ended_at,
        "elapsed_sec": elapsed,
        "workflow_elapsed_sec": workflow_elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "timeout_sec_per_pass": timeout_sec,
        "timed_out": timed_out,
        "return_code": return_code,
    }
    (run_dir / "provenance.json").write_text(
        json.dumps(provenance, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    result = {
        "case": case.name,
        "backend": backend,
        "started_at": started_at,
        "ended_at": ended_at,
        "elapsed_sec": elapsed,
        "workflow_elapsed_sec": workflow_elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "timeout_sec_per_pass": timeout_sec,
        "timed_out": timed_out,
        "return_code": return_code,
        "run_dir": str(run_dir),
        "archive_comparison": archive_comparison,
        "gpu_expectation": case.gpu_expectation,
        "gpu_pass_expectations": _resolved_gpu_pass_expectations(case),
        "gpu_stage_contracts": {
            pass_name: _gpu_stage_contract_payloads(
                case.gpu_stage_contracts[pass_name]
            )
            for pass_name, _ in PASS_DEFINITIONS
        },
        "gpu_pass_ownership": pass_ownership,
        "ownership_passed": ownership_passed,
        "ownership_reason": ownership_reason,
        "runtime_evidence": evidence,
        "gpu_audit": gpu_audit,
        "passes": pass_results,
        "canonical_artifact_mapping": artifact_mapping,
        "preserve_checkpoints": preserve_checkpoints,
    }
    result["passed"] = bool(
        process_passed
        and return_code == 0
        and not timed_out
        and archive_comparison["passed"]
        and ownership_passed
        and audit_passed
    )
    (run_dir / "oracle_result.json").write_text(
        json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    return result


def select_cases(manifest: OracleManifest, names: list[str] | None) -> list[CaseSpec]:
    if not names:
        return list(manifest.cases)
    by_name = {case.name: case for case in manifest.cases}
    unknown = sorted(set(names) - by_name.keys())
    if unknown:
        raise OracleError(f"unknown cases: {','.join(unknown)}")
    seen: set[str] = set()
    selected: list[CaseSpec] = []
    for name in names:
        if name not in seen:
            selected.append(by_name[name])
            seen.add(name)
    return selected


def _command_archive_loaded(args: argparse.Namespace, manifest: OracleManifest) -> int:
    cases = select_cases(manifest, args.case)
    inventory = archive_inventory(manifest, cases)
    rendered = json.dumps(inventory, indent=2, sort_keys=True) + "\n"
    if args.output:
        _assert_destination_outside_archive(
            manifest, args.output, option="archive --output"
        )
        args.output.parent.mkdir(parents=True, exist_ok=True)
        _assert_destination_outside_archive(
            manifest, args.output, option="archive --output"
        )
        args.output.write_text(rendered, encoding="utf-8")
    if args.verbose:
        sys.stdout.write(rendered)
    else:
        destination = f" output={args.output}" if args.output else ""
        print(
            f"reference16 archive verified: cases={len(cases)} "
            f"manifest_sha256={manifest.sha256}{destination}"
        )
        for item in inventory["cases"]:
            hfb = item["channels"]["hfbtho.out"]
            tho = item["channels"]["thoout.dat"]
            contracts = ",".join(
                f"{contract['kind']}:{contract['artifact']}"
                for contract in item["contracts"]
            ) or "none"
            print(
                f"{item['name']} hfbtho={hfb['energy']:.6f}/{hfb['iteration_rows']} "
                f"thoout={tho['energy']:.6f}/{tho['iteration_rows']} contracts={contracts}"
            )
    return 0


def command_archive(args: argparse.Namespace) -> int:
    manifest = load_manifest(args.manifest)
    archive_before = _capture_pinned_archive_state(manifest)
    try:
        return _command_archive_loaded(args, manifest)
    finally:
        _verify_pinned_archive_unchanged(
            manifest, archive_before, context="archive verification"
        )


def _command_run_loaded(args: argparse.Namespace, manifest: OracleManifest) -> int:
    gpu_env_overrides = parse_gpu_env_overrides(
        getattr(args, "gpu_env", None)
    )
    cases = select_cases(manifest, args.case)
    _assert_destination_outside_archive(
        manifest, args.output_root, option="run --output-root"
    )
    output_root = args.output_root.resolve()
    if output_root.exists():
        raise OracleError(f"refusing to reuse existing output root: {output_root}")
    output_root.mkdir(parents=True)
    _assert_destination_outside_archive(
        manifest, output_root, option="run --output-root"
    )
    backends = ("cpu", "gpu") if args.mode == "both" else (args.mode,)
    executables = {"cpu": args.cpu_exe.resolve(), "gpu": args.gpu_exe.resolve()}
    contract_tolerances = {
        "projection": args.projection_tol,
        "density": args.density_tol,
        "collective_fission": args.embedded_artifact_tol,
        "pairing_regularization": args.embedded_artifact_tol,
        "lipkin_nogami": args.embedded_artifact_tol,
    }
    runs: list[dict[str, Any]] = []
    cross_comparisons: list[dict[str, Any]] = []
    for case in cases:
        case_root = output_root / case.name
        per_backend: dict[str, dict[str, Any]] = {}
        for backend in backends:
            result = execute_case(
                manifest,
                case,
                backend,
                executables[backend],
                case_root / backend,
                timeout_override=args.timeout,
                allow_unverified_build_provenance=args.allow_unverified_build_provenance,
                energy_tol=args.energy_tol,
                observable_tol=args.observable_tol,
                row_numeric_tol=args.row_tol,
                contract_tolerances=contract_tolerances,
                enforce_archive_rows=args.enforce_archive_rows,
                gpu_env_overrides=(
                    gpu_env_overrides if backend == "gpu" else None
                ),
                preserve_checkpoints=getattr(args, "preserve_checkpoints", False),
            )
            runs.append(result)
            per_backend[backend] = result
            print(
                f"{case.name} {backend}: {'PASS' if result['passed'] else 'FAIL'} "
                f"elapsed={result['elapsed_sec']:.2f}s",
                flush=True,
            )
        if args.mode == "both":
            cross = compare_run_roots(
                case,
                Path(per_backend["cpu"]["run_dir"]),
                Path(per_backend["gpu"]["run_dir"]),
                energy_tol=args.energy_tol,
                observable_tol=args.observable_tol,
                row_numeric_tol=args.row_tol,
                contract_tolerances=contract_tolerances,
            )
            cross_comparisons.append({"case": case.name, **cross})
            print(
                f"{case.name} cpu-vs-gpu: {'PASS' if cross['passed'] else 'FAIL'}",
                flush=True,
            )

    passed = all(result["passed"] for result in runs) and all(
        result["passed"] for result in cross_comparisons
    )
    summary = {
        "schema_version": 1,
        "generated_at": utc_now(),
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "mode": args.mode,
        "tolerances": {
            "energy": args.energy_tol,
            "standard_observables": args.observable_tol,
            "iteration_row_numeric": args.row_tol,
            **contract_tolerances,
        },
        "archive_rows_enforced": args.enforce_archive_rows,
        "preserve_checkpoints": getattr(args, "preserve_checkpoints", False),
        "cpu_gpu_rows_policy": (
            "exact row count and iteration/mixing labels; numeric rows within tolerance; "
            "named phase identity/counts exact"
        ),
        "correctness_concurrency_policy": {
            "required_USE_OPENMP": ORACLE_USE_OPENMP,
            "required_OMP_NUM_THREADS": ORACLE_OMP_NUM_THREADS,
            "projection_openmp_build_role": "benchmark_only",
        },
        "authoritative_cpu_gpu_oracle": bool(
            args.mode == "both" and not args.allow_unverified_build_provenance
        ),
        "passed": passed,
        "runs": runs,
        "cpu_gpu_comparisons": cross_comparisons,
    }
    (output_root / "oracle_summary.json").write_text(
        json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    return 0 if passed else 1


def command_run(args: argparse.Namespace) -> int:
    manifest = load_manifest(args.manifest)
    archive_before = _capture_pinned_archive_state(manifest)
    try:
        return _command_run_loaded(args, manifest)
    finally:
        _verify_pinned_archive_unchanged(
            manifest, archive_before, context="reference16 run campaign"
        )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    subparsers = parser.add_subparsers(dest="command", required=True)

    archive_parser = subparsers.add_parser(
        "archive", help="verify pinned archive hashes and parse all declared contracts"
    )
    archive_parser.add_argument("--case", action="append")
    archive_parser.add_argument("--output", type=Path)
    archive_parser.add_argument("--verbose", action="store_true")
    archive_parser.set_defaults(func=command_archive)

    run_parser = subparsers.add_parser(
        "run", help="run archived namelists in isolated directories and compare outputs"
    )
    run_parser.add_argument("--mode", choices=("cpu", "gpu", "both"), default="both")
    run_parser.add_argument("--case", action="append")
    run_parser.add_argument("--cpu-exe", type=Path, default=DEFAULT_CPU_EXE)
    run_parser.add_argument("--gpu-exe", type=Path, default=DEFAULT_GPU_EXE)
    default_stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_parser.add_argument(
        "--output-root",
        type=Path,
        default=LOCAL_CAMPAIGN_ROOT / f"hfbtho_reference16_{default_stamp}",
    )
    run_parser.add_argument("--timeout", type=int)
    run_parser.add_argument("--energy-tol", type=float, default=DEFAULT_ENERGY_TOL)
    run_parser.add_argument(
        "--observable-tol", type=float, default=DEFAULT_OBSERVABLE_TOL
    )
    run_parser.add_argument("--row-tol", type=float, default=DEFAULT_ROW_NUMERIC_TOL)
    run_parser.add_argument(
        "--projection-tol", type=float, default=DEFAULT_PROJECTION_TOL
    )
    run_parser.add_argument("--density-tol", type=float, default=DEFAULT_DENSITY_TOL)
    run_parser.add_argument(
        "--embedded-artifact-tol",
        type=float,
        default=DEFAULT_EMBEDDED_ARTIFACT_TOL,
    )
    run_parser.add_argument(
        "--enforce-archive-rows",
        action="store_true",
        help="diagnostic opt-in; archive trajectories are not enforced by default",
    )
    run_parser.add_argument(
        "--preserve-checkpoints",
        action="store_true",
        help=(
            "copy each pass checkpoint into its pass evidence directory; disabled "
            "by default because checkpoints can substantially increase campaign size"
        ),
    )
    run_parser.add_argument("--allow-unverified-build-provenance", action="store_true")
    run_parser.add_argument(
        "--gpu-env",
        action="append",
        metavar="KEY=VALUE",
        help=(
            "repeatable, registry-governed HFBTHO environment override applied "
            "only to GPU runs"
        ),
    )
    run_parser.set_defaults(func=command_run)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except OracleError as exc:
        print(f"reference16 oracle error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
