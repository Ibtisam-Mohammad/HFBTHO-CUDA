#!/usr/bin/env python3
"""Clean alternating CPU/GPU timing campaign for the reference-16 corpus."""

from __future__ import annotations

import argparse
from dataclasses import replace
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import random
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from typing import Any, Iterable


ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_truth_set  # noqa: E402
import hfbtho_build_manifest  # noqa: E402
import hfbtho_reference16_oracle as oracle  # noqa: E402


DEFAULT_OUTPUT = Path(tempfile.gettempdir()) / (
    "hfbtho_reference16_benchmark_"
    + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
)
DEFAULT_PAIRS = 5
DEFAULT_SHORT_PAIRS = 9
DEFAULT_BOOTSTRAP_SAMPLES = 10_000
DEFAULT_SEED = 3060
RELEASE_MIN_PAIRS = 5
RELEASE_MIN_SHORT_PAIRS = 9
DEFAULT_REQUIRED_GPU_MODEL = "NVIDIA GeForce RTX 3060"
NOISY_RELATIVE_MAD_THRESHOLD = 0.03
SHORT_CASE_SECONDS = 20.0
LONG_CASE_MIN_SPEEDUP = 1.5
SHORT_CASE_MAX_SLOWDOWN = 1.05
AGGREGATE_MIN_SPEEDUP = 2.0
TIMING_ENV_REMOVALS = {
    "CUDA_INJECTION64_PATH",
    "CUDA_LAUNCH_BLOCKING",
    "LD_PRELOAD",
    "NSYS_NVTX_PROFILER_REGISTER_ONLY",
    "NVTX_INJECTION64_PATH",
}
TIMING_GPU_ENV_FORBIDDEN_REGISTRY_STATUSES = frozenset(
    ("audit-infrastructure",)
)
GPU_BACKEND_LINE = re.compile(
    r"^\[HFBTHO_GPU_BACKEND\]\s+build=gpu\s+backend=cuda\s+device=(\d+)\s+"
    r"name=(.*?)\s+cc=(\d+)\.(\d+)\s+arch=sm_(\d+)\s+fallback=0\s*$",
    re.MULTILINE,
)
RESTART_READ_PATTERN = re.compile(
    r"^\s*Reading from wel_file:\s*hfbtho_output\.hel\s*$", re.MULTILINE
)


class BenchmarkError(RuntimeError):
    """A timing campaign cannot produce valid evidence."""


def _correctness_manifest_view(
    manifest: oracle.OracleManifest, cases: Iterable[oracle.CaseSpec]
) -> oracle.OracleManifest:
    """Keep archive identity while limiting certificate inventory to timed cases."""
    return replace(manifest, cases=tuple(cases))


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def percentile(values: Iterable[float], probability: float) -> float:
    ordered = sorted(float(value) for value in values)
    if not ordered:
        raise ValueError("percentile requires at least one value")
    if not 0.0 <= probability <= 1.0:
        raise ValueError("probability must be in [0, 1]")
    position = probability * (len(ordered) - 1)
    lower = math.floor(position)
    upper = math.ceil(position)
    if lower == upper:
        return ordered[lower]
    weight = position - lower
    return ordered[lower] * (1.0 - weight) + ordered[upper] * weight


def speedup(cpu_seconds: Iterable[float], gpu_seconds: Iterable[float]) -> float:
    cpu = list(cpu_seconds)
    gpu = list(gpu_seconds)
    if not cpu or len(cpu) != len(gpu) or min(cpu + gpu) <= 0.0:
        raise ValueError("paired positive CPU/GPU timings are required")
    return statistics.median(cpu) / statistics.median(gpu)


def bootstrap_speedup_interval(
    cpu_seconds: Iterable[float],
    gpu_seconds: Iterable[float],
    *,
    samples: int = DEFAULT_BOOTSTRAP_SAMPLES,
    seed: int = DEFAULT_SEED,
) -> tuple[float, float]:
    cpu = list(cpu_seconds)
    gpu = list(gpu_seconds)
    if samples <= 0:
        raise ValueError("samples must be positive")
    if not cpu or len(cpu) != len(gpu) or min(cpu + gpu) <= 0.0:
        raise ValueError("paired positive CPU/GPU timings are required")
    generator = random.Random(seed)
    estimates: list[float] = []
    for _ in range(samples):
        indices = [generator.randrange(len(cpu)) for _ in cpu]
        estimates.append(
            statistics.median(cpu[index] for index in indices)
            / statistics.median(gpu[index] for index in indices)
        )
    return percentile(estimates, 0.025), percentile(estimates, 0.975)


def aggregate_speedup(case_samples: Iterable[dict[str, list[float]]]) -> float:
    samples = list(case_samples)
    if not samples:
        raise ValueError("aggregate speedup requires cases")
    cpu_total = sum(statistics.median(item["cpu"]) for item in samples)
    gpu_total = sum(statistics.median(item["gpu"]) for item in samples)
    if cpu_total <= 0.0 or gpu_total <= 0.0:
        raise ValueError("aggregate timings must be positive")
    return cpu_total / gpu_total


def relative_median_absolute_deviation(values: Iterable[float]) -> float:
    samples = [float(value) for value in values]
    if not samples or min(samples) <= 0.0:
        raise ValueError("positive samples are required")
    center = statistics.median(samples)
    return statistics.median(abs(value - center) for value in samples) / center


def timing_samples_are_noisy(
    cpu_seconds: list[float],
    gpu_seconds: list[float],
    *,
    threshold: float = NOISY_RELATIVE_MAD_THRESHOLD,
) -> tuple[bool, dict[str, float]]:
    if (
        threshold < 0.0
        or not cpu_seconds
        or len(cpu_seconds) != len(gpu_seconds)
        or min(cpu_seconds + gpu_seconds) <= 0.0
    ):
        raise ValueError("paired positive timing samples and a nonnegative threshold are required")
    paired_speedups = [
        cpu_value / gpu_value
        for cpu_value, gpu_value in zip(cpu_seconds, gpu_seconds)
    ]
    metrics = {
        "cpu_relative_mad": relative_median_absolute_deviation(cpu_seconds),
        "gpu_relative_mad": relative_median_absolute_deviation(gpu_seconds),
        "paired_speedup_relative_mad": relative_median_absolute_deviation(
            paired_speedups
        ),
        "threshold": threshold,
    }
    return any(value > threshold for key, value in metrics.items() if key != "threshold"), metrics


def bootstrap_aggregate_interval(
    case_samples: Iterable[dict[str, list[float]]],
    *,
    samples: int = DEFAULT_BOOTSTRAP_SAMPLES,
    seed: int = DEFAULT_SEED,
) -> tuple[float, float]:
    cases = list(case_samples)
    if samples <= 0 or not cases:
        raise ValueError("positive samples and at least one case are required")
    for item in cases:
        if (
            not item["cpu"]
            or len(item["cpu"]) != len(item["gpu"])
            or min(item["cpu"] + item["gpu"]) <= 0.0
        ):
            raise ValueError("each case requires paired positive timings")
    generator = random.Random(seed)
    estimates: list[float] = []
    for _ in range(samples):
        cpu_total = 0.0
        gpu_total = 0.0
        for item in cases:
            indices = [generator.randrange(len(item["cpu"])) for _ in item["cpu"]]
            cpu_total += statistics.median(item["cpu"][index] for index in indices)
            gpu_total += statistics.median(item["gpu"][index] for index in indices)
        estimates.append(cpu_total / gpu_total)
    return percentile(estimates, 0.025), percentile(estimates, 0.975)


def evaluate_aggregate_gate(
    case_samples: Iterable[dict[str, list[float]]],
    *,
    complete_corpus: bool,
    bootstrap_samples: int,
    seed: int,
    source_unchanged: bool = True,
    correctness_evidence_unchanged: bool = True,
) -> dict[str, Any]:
    samples = list(case_samples)
    observed = aggregate_speedup(samples)
    interval = bootstrap_aggregate_interval(
        samples, samples=bootstrap_samples, seed=seed
    )
    reasons: list[str] = []
    # The 2x target is defined over the reference-16 corpus.  A selected-case
    # diagnostic can establish a positive timing result, but cannot establish
    # or refute this corpus-wide threshold.
    if complete_corpus and observed < AGGREGATE_MIN_SPEEDUP:
        reasons.append("aggregate_speedup_below_2")
    if interval[0] <= 1.0:
        reasons.append("aggregate_bootstrap_95_lower_bound_not_above_1")
    if not source_unchanged:
        reasons.append("source_changed_during_campaign")
    if not correctness_evidence_unchanged:
        reasons.append("correctness_evidence_changed_during_campaign")
    return {
        "passed": not reasons,
        "reasons": reasons,
        "speedup_cpu_over_gpu": observed,
        "bootstrap_95_interval": list(interval),
        "required_speedup": AGGREGATE_MIN_SPEEDUP,
        "corpus_speedup_contract_applies": complete_corpus,
    }


def evaluate_case_gate(
    cpu_seconds: list[float],
    gpu_seconds: list[float],
    *,
    bootstrap_samples: int,
    seed: int,
) -> dict[str, Any]:
    cpu_median = statistics.median(cpu_seconds)
    gpu_median = statistics.median(gpu_seconds)
    observed = speedup(cpu_seconds, gpu_seconds)
    lower, upper = bootstrap_speedup_interval(
        cpu_seconds, gpu_seconds, samples=bootstrap_samples, seed=seed
    )
    long_case = cpu_median >= SHORT_CASE_SECONDS
    contract_threshold = (
        LONG_CASE_MIN_SPEEDUP if long_case else 1.0 / SHORT_CASE_MAX_SLOWDOWN
    )
    reasons: list[str] = []
    if lower <= 1.0:
        reasons.append("bootstrap_95_lower_bound_not_above_1")
    if observed < contract_threshold:
        reasons.append("long_case_speedup_below_1.5" if long_case else "short_case_regressed_over_5pct")
    return {
        "passed": not reasons,
        "reasons": reasons,
        "pair_count": len(cpu_seconds),
        "cpu_median_sec": cpu_median,
        "gpu_median_sec": gpu_median,
        "speedup_cpu_over_gpu": observed,
        "bootstrap_95_interval": [lower, upper],
        "bootstrap_95_lower_must_exceed": 1.0,
        "case_class": "long" if long_case else "short",
        "contract_speedup_threshold": contract_threshold,
    }


def _timing_gpu_mode(
    case: oracle.CaseSpec, pass_name: str, gpu_policy: str
) -> str:
    if gpu_policy in {"auto", "required"}:
        return gpu_policy
    if gpu_policy == "manifest":
        expectation = oracle._gpu_expectation_for_pass(case, pass_name)
        return (
            "required"
            if expectation
            in {"device_required", "stage_required", "planned_cpu"}
            else "auto"
        )
    raise ValueError(f"unknown timing GPU policy: {gpu_policy}")


def missing_release_stage_inventories(
    manifest: oracle.OracleManifest,
) -> list[str]:
    """Return case/pass keys whose release ownership boundary is incomplete.

    A topology-planned CPU pass deliberately has no device-stage contract.  It
    remains a release candidate only through the oracle's stricter required-
    mode planned-CPU audit.  Fallback-allowed passes are incomplete regardless
    of whether they happen to carry a partial stage contract.
    """
    return [
        f"{case.name}:{pass_name}"
        for case in manifest.cases
        for pass_name, _ in oracle.PASS_DEFINITIONS
        if (
            oracle._gpu_expectation_for_pass(case, pass_name)
            == "fallback_allowed"
            or (
                oracle._gpu_expectation_for_pass(case, pass_name)
                in {"device_required", "stage_required"}
                and not case.gpu_stage_contracts.get(pass_name, ())
            )
        )
    ]


def _release_pass_audit_summary_valid(
    pass_audit: object, expectation: str
) -> bool:
    """Validate the expectation-specific claims copied into a certificate."""

    if not isinstance(pass_audit, dict):
        return False
    common_valid = bool(
        pass_audit.get("passed", False)
        and pass_audit.get("expected_mode") == "required"
        and not pass_audit.get("fallback_observed", False)
        and not pass_audit.get("heavy_fallback_observed", False)
        and not pass_audit.get("policy_invalid_observed", False)
        and not pass_audit.get("error_observed", False)
    )
    if not common_valid:
        return False
    if expectation == "device_required":
        return bool(pass_audit.get("heavy_commit_observed", False))
    if expectation == "stage_required":
        accepted, _ = oracle._stage_required_device_authority(pass_audit)
        return accepted
    if expectation == "planned_cpu":
        return bool(
            pass_audit.get("gpu_expectation") == "planned_cpu"
            and pass_audit.get("planned_cpu_selection_observed", False)
            and not pass_audit.get("backend_selected_observed", False)
            and not pass_audit.get("device_transfer_observed", False)
            and not pass_audit.get("heavy_commit_observed", False)
        )
    return False


def _timing_gpu_pass_record(
    case: oracle.CaseSpec, pass_name: str, stdout_path: Path
) -> dict[str, Any]:
    """Return selected-device evidence or an explicit planned-CPU marker."""

    expectation = oracle._gpu_expectation_for_pass(case, pass_name)
    if expectation == "planned_cpu":
        return {"status": "planned_cpu", "gpu_expectation": expectation}
    selected = parse_selected_gpu(stdout_path)
    selected["status"] = "selected"
    selected["gpu_expectation"] = expectation
    return selected


def expected_selected_cuda_record_count(
    case: oracle.CaseSpec, gpu_workflow_count: int
) -> int:
    """Return the CUDA banner count for completed GPU workflows.

    A fallback-allowed pass still starts the CUDA binary and must select the
    requested device before it can make an audited per-stage fallback
    decision.  Only a topology-planned CPU pass deliberately has no CUDA
    selection record.
    """

    if gpu_workflow_count < 0:
        raise ValueError("gpu_workflow_count must be nonnegative")
    cuda_selected_passes = sum(
        oracle._gpu_expectation_for_pass(case, pass_name) != "planned_cpu"
        for pass_name, _ in oracle.PASS_DEFINITIONS
    )
    return cuda_selected_passes * gpu_workflow_count


def _validate_timing_gpu_env_overrides(
    overrides: dict[str, str] | None,
) -> dict[str, str]:
    """Apply the oracle switch policy plus the clean-timing instrumentation ban."""

    validated = oracle._validate_gpu_env_overrides(overrides)
    try:
        registry = json.loads(
            oracle.GPU_ENV_SWITCH_REGISTRY.read_text(encoding="utf-8")
        )
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise BenchmarkError(f"unable to load GPU environment registry: {exc}") from exc
    switches = registry.get("switches")
    if not isinstance(switches, dict):
        raise BenchmarkError("GPU environment registry has an invalid schema")
    forbidden = sorted(
        key
        for key in validated
        if isinstance(switches.get(key), dict)
        and switches[key].get("status")
        in TIMING_GPU_ENV_FORBIDDEN_REGISTRY_STATUSES
    )
    if forbidden:
        raise BenchmarkError(
            "clean timing --gpu-env may not enable instrumentation: "
            + ",".join(forbidden)
        )
    return validated


def _clean_environment_details(
    backend: str,
    omp_threads: int,
    gpu_mode: str,
    gpu_env_overrides: dict[str, str] | None = None,
) -> tuple[dict[str, str], dict[str, str], list[str]]:
    validated_gpu_env = _validate_timing_gpu_env_overrides(gpu_env_overrides)
    if backend == "cpu":
        delta = gogny_truth_set.mode_env("cpu-gogny")
        delta["HFBTHO_GOGNY_GPU_CONSTRAINED"] = "0"
        delta["HFBTHO_GPU_MODE"] = "off"
    elif backend == "gpu":
        delta = gogny_truth_set.mode_env("gpu-default")
        delta["HFBTHO_GPU_MODE"] = gpu_mode
        delta.update(validated_gpu_env)
    else:
        raise ValueError(f"unknown backend: {backend}")
    delta["HFBTHO_GOGNY_RESIDENCY_TRACE"] = "0"
    delta["OMP_NUM_THREADS"] = str(omp_threads)
    environment, removed = gogny_truth_set.sanitized_run_environment(delta)
    environment.pop("HFBTHO_GPU_AUDIT_FILE", None)
    for key in TIMING_ENV_REMOVALS:
        environment.pop(key, None)
    relevant = oracle._relevant_runtime_environment(environment, delta)
    return environment, relevant, sorted(removed)


def clean_environment(
    backend: str,
    omp_threads: int,
    gpu_mode: str,
    gpu_env_overrides: dict[str, str] | None = None,
) -> dict[str, str]:
    environment, _, _ = _clean_environment_details(
        backend, omp_threads, gpu_mode, gpu_env_overrides
    )
    return environment


def _attach_gpu_env_provenance(
    provenance: dict[str, Any],
    backend: str,
    gpu_env_overrides: dict[str, str],
) -> None:
    """Record explicit timing switches only on the GPU workflow."""

    if backend == "gpu" and gpu_env_overrides:
        provenance["gpu_env_overrides"] = dict(gpu_env_overrides)
        provenance["gpu_env_overrides_digest"] = (
            hfbtho_build_manifest.canonical_digest(gpu_env_overrides)
        )


def _accelerator_has_model(accelerator: dict[str, Any], required_model: str) -> bool:
    return bool(
        accelerator.get("status") == "available"
        and any(
            item.get("model") == required_model
            for item in accelerator.get("gpus", [])
            if isinstance(item, dict)
        )
    )


def _load_json_object(path: Path, description: str) -> dict[str, Any]:
    if path.is_symlink() or not path.is_file():
        raise BenchmarkError(f"{description} must be a regular non-symlink file: {path}")
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise BenchmarkError(f"cannot read {description} {path}: {exc}") from exc
    if not isinstance(value, dict):
        raise BenchmarkError(f"{description} must contain a JSON object: {path}")
    return value


def _assert_executable_snapshot(path: Path, expected_sha256: str, context: str) -> None:
    if path.is_symlink() or not path.is_file():
        raise BenchmarkError(f"{context}: executable snapshot is not a regular file")
    if path.stat().st_mode & 0o222:
        raise BenchmarkError(f"{context}: executable snapshot is writable")
    actual_sha256 = oracle.file_sha256(path)
    if actual_sha256 != expected_sha256:
        raise BenchmarkError(
            f"{context}: executable snapshot hash changed: "
            f"expected={expected_sha256} actual={actual_sha256}"
        )


def parse_selected_gpu(path: Path) -> dict[str, Any]:
    text_value = path.read_text(encoding="utf-8", errors="replace")
    matches = list(GPU_BACKEND_LINE.finditer(text_value))
    if len(matches) != 1:
        raise BenchmarkError(
            f"{path}: expected exactly one selected CUDA backend record, found {len(matches)}"
        )
    match = matches[0]
    major = int(match.group(3))
    minor = int(match.group(4))
    return {
        "logical_device": int(match.group(1)),
        "model": match.group(2).strip(),
        "compute_capability": f"{major}.{minor}",
        "compiled_arch": int(match.group(5)),
    }


def exact_pass_evidence_path(
    raw_path: str, run_dir: Path, pass_name: str, filename: str
) -> Path:
    """Resolve only the oracle-owned artifact for one named solver pass."""
    if not isinstance(raw_path, str) or not raw_path:
        raise BenchmarkError("pass evidence path is missing")
    unresolved = Path(raw_path)
    expected = (run_dir / "passes" / pass_name / filename).resolve()
    if unresolved.is_symlink() or unresolved.resolve() != expected:
        raise BenchmarkError(
            f"pass evidence is not bound to passes/{pass_name}/{filename}"
        )
    return expected


def validate_correctness_certificate(
    path: Path,
    manifest: oracle.OracleManifest,
    builds: dict[str, dict[str, Any]],
    accelerator_runtime: dict[str, Any],
    required_gpu_model: str,
    gpu_env_overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Validate separate correctness/audit evidence for the exact timed binaries."""
    expected_gpu_env = _validate_timing_gpu_env_overrides(gpu_env_overrides)
    if path.is_symlink():
        raise BenchmarkError(f"correctness certificate must not be a symlink: {path}")
    path = path.resolve()
    summary = _load_json_object(path, "correctness certificate")
    expected_cases = [case.name for case in manifest.cases]
    case_by_name = {case.name: case for case in manifest.cases}
    reasons: list[str] = []
    for missing_inventory in missing_release_stage_inventories(manifest):
        reasons.append(
            f"correctness_required_stage_inventory_missing:{missing_inventory}"
        )
    if summary.get("schema_version") != 1:
        reasons.append("correctness_schema_invalid")
    if summary.get("manifest_sha256") != manifest.sha256:
        reasons.append("correctness_manifest_mismatch")
    if summary.get("mode") != "both" or not summary.get(
        "authoritative_cpu_gpu_oracle", False
    ):
        reasons.append("correctness_not_authoritative_cpu_gpu")
    expected_concurrency_policy = {
        "required_USE_OPENMP": oracle.ORACLE_USE_OPENMP,
        "required_OMP_NUM_THREADS": oracle.ORACLE_OMP_NUM_THREADS,
        "projection_openmp_build_role": "benchmark_only",
    }
    if summary.get("correctness_concurrency_policy") != expected_concurrency_policy:
        reasons.append("correctness_concurrency_policy_invalid")
    for backend in ("cpu", "gpu"):
        timed_build = builds.get(backend, {})
        timed_config = (
            timed_build.get("build_config", {})
            if isinstance(timed_build, dict)
            else {}
        )
        if (
            not isinstance(timed_config, dict)
            or timed_config.get("USE_OPENMP") != oracle.ORACLE_USE_OPENMP
        ):
            reasons.append(f"correctness_timed_build_not_serial:{backend}")
    if not summary.get("passed", False):
        reasons.append("correctness_summary_failed")

    tolerances = summary.get("tolerances")
    tolerance_limits = {
        "energy": oracle.DEFAULT_ENERGY_TOL,
        "standard_observables": oracle.DEFAULT_OBSERVABLE_TOL,
        "iteration_row_numeric": oracle.DEFAULT_ROW_NUMERIC_TOL,
        "projection": oracle.DEFAULT_PROJECTION_TOL,
        "density": oracle.DEFAULT_DENSITY_TOL,
        "collective_fission": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
        "pairing_regularization": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
        "lipkin_nogami": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
    }
    if not isinstance(tolerances, dict):
        reasons.append("correctness_tolerances_missing")
    else:
        for name, limit in tolerance_limits.items():
            value = tolerances.get(name)
            if (
                not isinstance(value, (int, float))
                or isinstance(value, bool)
                or not math.isfinite(float(value))
                or float(value) < 0.0
                or float(value) > limit
            ):
                reasons.append(f"correctness_tolerance_too_loose:{name}")

    runs = summary.get("runs")
    run_map: dict[tuple[str, str], dict[str, Any]] = {}
    if not isinstance(runs, list):
        reasons.append("correctness_runs_missing")
        runs = []
    for item in runs:
        if not isinstance(item, dict):
            reasons.append("correctness_run_invalid")
            continue
        key = (str(item.get("case", "")), str(item.get("backend", "")))
        if key in run_map:
            reasons.append(f"correctness_run_duplicate:{key[0]}:{key[1]}")
        run_map[key] = item
    expected_run_keys = {
        (case_name, backend)
        for case_name in expected_cases
        for backend in ("cpu", "gpu")
    }
    if set(run_map) != expected_run_keys:
        reasons.append("correctness_run_inventory_incomplete")

    comparison_items = summary.get("cpu_gpu_comparisons")
    comparison_map: dict[str, dict[str, Any]] = {}
    if not isinstance(comparison_items, list):
        reasons.append("correctness_cross_comparisons_missing")
        comparison_items = []
    for item in comparison_items:
        if not isinstance(item, dict):
            reasons.append("correctness_cross_comparison_invalid")
            continue
        name = str(item.get("case", ""))
        if name in comparison_map:
            reasons.append(f"correctness_cross_comparison_duplicate:{name}")
        comparison_map[name] = item
    if set(comparison_map) != set(expected_cases):
        reasons.append("correctness_cross_comparison_inventory_incomplete")
    for case_name in expected_cases:
        if not comparison_map.get(case_name, {}).get("passed", False):
            reasons.append(f"correctness_cross_comparison_failed:{case_name}")

    certificate_root = path.parent.resolve()
    accelerator_digest = hfbtho_build_manifest.canonical_digest(accelerator_runtime)
    evidence_files_by_path: dict[str, dict[str, str]] = {}

    def record_evidence_file(
        candidate: Path, kind: str, case_name: str, backend: str
    ) -> bool:
        if candidate.is_symlink() or not candidate.is_file():
            reasons.append(
                f"correctness_evidence_file_invalid:{case_name}:{backend}:{kind}"
            )
            return False
        resolved = candidate.resolve()
        try:
            resolved.relative_to(certificate_root)
        except ValueError:
            reasons.append(
                f"correctness_evidence_file_outside_certificate:"
                f"{case_name}:{backend}:{kind}"
            )
            return False
        existing = evidence_files_by_path.get(str(resolved))
        logical_role = (case_name, backend, kind)
        if existing is not None and (
            existing["case"], existing["backend"], existing["kind"]
        ) != logical_role:
            reasons.append(
                f"correctness_evidence_path_reused:{case_name}:{backend}:{kind}"
            )
            return False
        evidence_files_by_path[str(resolved)] = {
            "case": case_name,
            "backend": backend,
            "kind": kind,
            "path": str(resolved),
            "sha256": oracle.file_sha256(resolved),
        }
        return True

    def validate_gpu_env_provenance(
        payload: dict[str, Any], case_name: str, backend: str, context: str
    ) -> None:
        override_present = "gpu_env_overrides" in payload
        digest_present = "gpu_env_overrides_digest" in payload
        if backend == "cpu":
            if override_present or digest_present:
                reasons.append(
                    f"correctness_cpu_gpu_env_provenance_forbidden:"
                    f"{case_name}:{context}"
                )
            return

        recorded = payload.get("gpu_env_overrides", {})
        if not isinstance(recorded, dict) or recorded != expected_gpu_env:
            reasons.append(
                f"correctness_gpu_env_overrides_mismatch:{case_name}:{context}"
            )
            return
        expected_digest = hfbtho_build_manifest.canonical_digest(expected_gpu_env)
        if expected_gpu_env:
            if payload.get("gpu_env_overrides_digest") != expected_digest:
                reasons.append(
                    f"correctness_gpu_env_overrides_digest_mismatch:"
                    f"{case_name}:{context}"
                )
        elif digest_present:
            reasons.append(
                f"correctness_unexpected_gpu_env_overrides_digest:"
                f"{case_name}:{context}"
            )
        runtime_environment = payload.get("runtime_environment", {})
        if not isinstance(runtime_environment, dict) or any(
            runtime_environment.get(key) != value
            for key, value in expected_gpu_env.items()
        ):
            reasons.append(
                f"correctness_gpu_env_runtime_mismatch:{case_name}:{context}"
            )

    for key in sorted(expected_run_keys):
        item = run_map.get(key)
        if item is None:
            continue
        case_name, backend = key
        if not item.get("passed", False):
            reasons.append(f"correctness_run_failed:{case_name}:{backend}")
        run_dir_raw = item.get("run_dir")
        if not isinstance(run_dir_raw, str) or not run_dir_raw:
            reasons.append(f"correctness_run_dir_missing:{case_name}:{backend}")
            continue
        run_dir = Path(run_dir_raw).resolve()
        try:
            run_dir.relative_to(certificate_root)
        except ValueError:
            reasons.append(f"correctness_run_dir_outside_certificate:{case_name}:{backend}")
            continue
        provenance_path = run_dir / "provenance.json"
        try:
            provenance = _load_json_object(
                provenance_path, f"{case_name}/{backend} provenance"
            )
        except BenchmarkError as exc:
            reasons.append(f"correctness_provenance_invalid:{case_name}:{backend}:{exc}")
            continue
        record_evidence_file(provenance_path, "workflow_provenance", case_name, backend)
        validate_gpu_env_provenance(
            provenance, case_name, backend, "workflow"
        )
        if provenance.get("manifest_sha256") != manifest.sha256:
            reasons.append(f"correctness_provenance_manifest_mismatch:{case_name}:{backend}")
        if provenance.get("workflow") != "reference16_two_pass_scratch_then_restart":
            reasons.append(f"correctness_workflow_mismatch:{case_name}:{backend}")
        input_info = provenance.get("input", {})
        expected_input_sha = case_by_name[case_name].hashes["hfbtho_NAMELIST.dat"]
        if not isinstance(input_info, dict) or input_info.get(
            "executed_copy_sha256"
        ) != expected_input_sha:
            reasons.append(f"correctness_input_mismatch:{case_name}:{backend}")
        binary = provenance.get("binary", {})
        expected_binary_sha = builds[backend]["manifest_binary_sha256"]
        if not isinstance(binary, dict) or binary.get(
            "executed_snapshot_sha256"
        ) != expected_binary_sha:
            reasons.append(f"correctness_binary_mismatch:{case_name}:{backend}")
        snapshot_path_raw = (
            binary.get("executed_snapshot_path", "")
            if isinstance(binary, dict)
            else ""
        )
        if not isinstance(snapshot_path_raw, str) or not snapshot_path_raw:
            reasons.append(f"correctness_snapshot_path_missing:{case_name}:{backend}")
        else:
            snapshot_path_unresolved = Path(snapshot_path_raw)
            snapshot_path = snapshot_path_unresolved.resolve()
            try:
                if snapshot_path_unresolved.is_symlink():
                    raise ValueError("snapshot is a symlink")
                snapshot_path.relative_to(run_dir)
                _assert_executable_snapshot(
                    snapshot_path,
                    expected_binary_sha,
                    f"correctness/{case_name}/{backend}",
                )
            except (ValueError, BenchmarkError):
                reasons.append(f"correctness_snapshot_invalid:{case_name}:{backend}")
            else:
                record_evidence_file(
                    snapshot_path, "executable_snapshot", case_name, backend
                )
        recorded_build = provenance.get("build", {})
        if not isinstance(recorded_build, dict) or recorded_build.get(
            "manifest_binary_sha256"
        ) != expected_binary_sha:
            reasons.append(f"correctness_build_mismatch:{case_name}:{backend}")
        recorded_config = (
            recorded_build.get("build_config", {})
            if isinstance(recorded_build, dict)
            else {}
        )
        recorded_policy = (
            recorded_build.get("openmp_oracle_policy", {})
            if isinstance(recorded_build, dict)
            else {}
        )
        if (
            not isinstance(recorded_config, dict)
            or recorded_config.get("USE_OPENMP") != oracle.ORACLE_USE_OPENMP
            or not isinstance(recorded_policy, dict)
            or recorded_policy.get("status") != "verified"
            or recorded_policy.get("enforced_for_campaign") is not True
            or recorded_policy.get("required_USE_OPENMP")
            != oracle.ORACLE_USE_OPENMP
            or recorded_policy.get("required_OMP_NUM_THREADS")
            != oracle.ORACLE_OMP_NUM_THREADS
        ):
            reasons.append(
                f"correctness_build_concurrency_invalid:{case_name}:{backend}"
            )
        runtime_environment = provenance.get("runtime_environment", {})
        if (
            not isinstance(runtime_environment, dict)
            or runtime_environment.get("OMP_NUM_THREADS")
            != oracle.ORACLE_OMP_NUM_THREADS
        ):
            reasons.append(
                f"correctness_runtime_concurrency_invalid:{case_name}:{backend}"
            )
        if backend == "gpu":
            recorded_accelerator = provenance.get("accelerator_runtime", {})
            if not isinstance(recorded_accelerator, dict) or (
                hfbtho_build_manifest.canonical_digest(recorded_accelerator)
                != accelerator_digest
            ):
                reasons.append(f"correctness_accelerator_mismatch:{case_name}")
            pass_expectations = item.get("gpu_pass_expectations", {})
            expected_pass_expectations = {
                pass_name: oracle._gpu_expectation_for_pass(
                    case_by_name[case_name], pass_name
                )
                for pass_name, _ in oracle.PASS_DEFINITIONS
            }
            if pass_expectations != expected_pass_expectations:
                reasons.append(f"correctness_pass_expectations_mismatch:{case_name}")
            if any(
                expectation == "fallback_allowed"
                for expectation in expected_pass_expectations.values()
            ):
                reasons.append(f"correctness_not_fully_promoted:{case_name}")
            ownership = item.get("gpu_pass_ownership", {})
            passes = item.get("passes", {})
            if not item.get("ownership_passed", False) or not isinstance(
                ownership, dict
            ) or not isinstance(passes, dict):
                reasons.append(f"correctness_ownership_failed:{case_name}")
            else:
                for pass_name, _ in oracle.PASS_DEFINITIONS:
                    expectation = expected_pass_expectations[pass_name]
                    owner_item = ownership.get(pass_name, {})
                    pass_item = passes.get(pass_name, {})
                    pass_audit = (
                        pass_item.get("gpu_audit", {})
                        if isinstance(pass_item, dict)
                        else {}
                    )
                    if (
                        not isinstance(owner_item, dict)
                        or not owner_item.get("passed", False)
                        or owner_item.get("gpu_expectation") != expectation
                    ):
                        reasons.append(
                            f"correctness_pass_ownership_failed:{case_name}:{pass_name}"
                        )
                    stdout_path_raw = (
                        pass_item.get("stdout_path", "")
                        if isinstance(pass_item, dict)
                        else ""
                    )
                    if not isinstance(stdout_path_raw, str) or not stdout_path_raw:
                        reasons.append(
                            f"correctness_gpu_stdout_missing:{case_name}:{pass_name}"
                        )
                    elif expectation in {"device_required", "stage_required"}:
                        try:
                            stdout_path = exact_pass_evidence_path(
                                stdout_path_raw, run_dir, pass_name, "run.log"
                            )
                            selected = parse_selected_gpu(stdout_path)
                        except BenchmarkError:
                            reasons.append(
                                f"correctness_selected_gpu_invalid:{case_name}:{pass_name}"
                            )
                        else:
                            if (
                                selected["logical_device"] != 0
                                or selected["model"] != required_gpu_model
                            ):
                                reasons.append(
                                    f"correctness_selected_gpu_mismatch:{case_name}:{pass_name}"
                                )
                    if not _release_pass_audit_summary_valid(
                        pass_audit, expectation
                    ):
                        reasons.append(
                            f"correctness_required_audit_failed:{case_name}:{pass_name}"
                        )
                    else:
                        audit_path_raw = pass_audit.get("path")
                        if not isinstance(audit_path_raw, str) or not audit_path_raw:
                            reasons.append(
                                f"correctness_audit_path_missing:{case_name}:{pass_name}"
                            )
                        else:
                            audit_unresolved = Path(audit_path_raw)
                            audit_path = audit_unresolved.resolve()
                            expected_audit_path = (
                                run_dir
                                / f"{Path(oracle.GPU_AUDIT_FILENAME).stem}."
                                f"{pass_name}.jsonl"
                            ).resolve()
                            try:
                                if (
                                    audit_unresolved.is_symlink()
                                    or audit_path != expected_audit_path
                                ):
                                    raise ValueError(
                                        "audit is not the exact pass audit artifact"
                                    )
                            except ValueError:
                                reasons.append(
                                    f"correctness_audit_path_invalid:{case_name}:{pass_name}"
                                )
                            else:
                                trajectory_artifact = (
                                    run_dir
                                    / "passes"
                                    / pass_name
                                    / oracle.GPU_TRAJECTORY_ARTIFACT
                                )
                                artifact_inventory = (
                                    pass_item.get("artifacts", {})
                                    if isinstance(pass_item, dict)
                                    else {}
                                )
                                trajectory_snapshot = (
                                    artifact_inventory.get(
                                        oracle.GPU_TRAJECTORY_ARTIFACT, {}
                                    ).get("snapshot", {})
                                    if isinstance(artifact_inventory, dict)
                                    and isinstance(
                                        artifact_inventory.get(
                                            oracle.GPU_TRAJECTORY_ARTIFACT, {}
                                        ),
                                        dict,
                                    )
                                    else {}
                                )
                                actual_trajectory_sha = (
                                    oracle.file_sha256(trajectory_artifact)
                                    if trajectory_artifact.is_file()
                                    and not trajectory_artifact.is_symlink()
                                    else ""
                                )
                                if (
                                    not isinstance(trajectory_snapshot, dict)
                                    or not trajectory_snapshot.get("regular", False)
                                    or Path(str(trajectory_snapshot.get("path", ""))).is_symlink()
                                    or Path(str(trajectory_snapshot.get("path", ""))).resolve()
                                    != trajectory_artifact.resolve()
                                    or trajectory_snapshot.get("sha256")
                                    != actual_trajectory_sha
                                ):
                                    reasons.append(
                                        f"correctness_trajectory_snapshot_invalid:"
                                        f"{case_name}:{pass_name}"
                                    )
                                actual_audit = oracle.validate_gpu_audit_jsonl(
                                    audit_path,
                                    "required",
                                    case_by_name[case_name].gpu_stage_contracts[
                                        pass_name
                                    ],
                                    trajectory_artifact,
                                    gpu_expectation=expectation,
                                )
                                if not actual_audit.get("passed", False):
                                    reasons.append(
                                        f"correctness_audit_revalidation_failed:"
                                        f"{case_name}:{pass_name}:{actual_audit.get('reason', '')}"
                                    )
                                if pass_audit.get("sha256") != actual_audit.get(
                                    "sha256"
                                ):
                                    reasons.append(
                                        f"correctness_audit_hash_mismatch:{case_name}:{pass_name}"
                                    )
                                record_evidence_file(
                                    audit_path,
                                    f"{pass_name}_gpu_audit",
                                    case_name,
                                    backend,
                                )

        pass_results = item.get("passes")
        if not isinstance(pass_results, dict) or set(pass_results) != {
            name for name, _ in oracle.PASS_DEFINITIONS
        }:
            reasons.append(f"correctness_pass_inventory_invalid:{case_name}:{backend}")
        else:
            for pass_name, _ in oracle.PASS_DEFINITIONS:
                pass_result = pass_results[pass_name]
                if (
                    not isinstance(pass_result, dict)
                    or not pass_result.get("executed", False)
                    or not pass_result.get("passed", False)
                    or pass_result.get("timed_out", True)
                    or pass_result.get("return_code") != 0
                ):
                    reasons.append(
                        f"correctness_process_failed:{case_name}:{backend}:{pass_name}"
                    )
                if isinstance(pass_result, dict):
                    for path_key in ("stdout_path", "stderr_path", "provenance_path"):
                        raw_path = pass_result.get(path_key)
                        if not isinstance(raw_path, str) or not raw_path:
                            reasons.append(
                                f"correctness_pass_evidence_missing:"
                                f"{case_name}:{backend}:{pass_name}:{path_key}"
                            )
                            continue
                        exact_filename = {
                            "stdout_path": "run.log",
                            "stderr_path": "stderr.log",
                            "provenance_path": "provenance.json",
                        }[path_key]
                        try:
                            exact_path = exact_pass_evidence_path(
                                raw_path, run_dir, pass_name, exact_filename
                            )
                        except BenchmarkError:
                            reasons.append(
                                f"correctness_pass_evidence_path_invalid:"
                                f"{case_name}:{backend}:{pass_name}:{path_key}"
                            )
                            continue
                        record_evidence_file(
                            exact_path,
                            f"{pass_name}_{path_key}",
                            case_name,
                            backend,
                        )
                        if path_key == "provenance_path":
                            try:
                                pass_provenance = _load_json_object(
                                    exact_path,
                                    f"{case_name}/{backend}/{pass_name} provenance",
                                )
                            except BenchmarkError:
                                reasons.append(
                                    f"correctness_pass_provenance_invalid:"
                                    f"{case_name}:{backend}:{pass_name}"
                                )
                            else:
                                validate_gpu_env_provenance(
                                    pass_provenance,
                                    case_name,
                                    backend,
                                    pass_name,
                                )
        checkpoint = run_dir / oracle.CHECKPOINT_FILENAME
        if checkpoint.is_symlink() or not checkpoint.is_file() or checkpoint.stat().st_size <= 0:
            reasons.append(f"correctness_checkpoint_invalid:{case_name}:{backend}")
        thoout = run_dir / "thoout.dat"
        if thoout.is_file():
            tho_text = thoout.read_text(encoding="utf-8", errors="replace")
            if (
                RESTART_READ_PATTERN.search(tho_text) is None
                or "STARTING FROM SCRATCH WITH ININ=IABS(ININ)!" in tho_text
                or " is corrupted!" in tho_text
            ):
                reasons.append(f"correctness_restart_not_consumed:{case_name}:{backend}")
        else:
            reasons.append(f"correctness_thoout_missing:{case_name}:{backend}")
        for artifact in oracle._case_output_artifacts(case_by_name[case_name]):
            record_evidence_file(
                run_dir / artifact, f"canonical_{artifact}", case_name, backend
            )
            for pass_name, _ in oracle.PASS_DEFINITIONS:
                pass_artifact = run_dir / "passes" / pass_name / artifact
                if pass_artifact.exists() or pass_artifact.is_symlink():
                    record_evidence_file(
                        pass_artifact,
                        f"{pass_name}_{artifact}",
                        case_name,
                        backend,
                    )
        record_evidence_file(checkpoint, "restart_checkpoint", case_name, backend)

    for case in manifest.cases:
        cpu_run = run_map.get((case.name, "cpu"))
        gpu_run = run_map.get((case.name, "gpu"))
        if cpu_run is None or gpu_run is None:
            continue
        cpu_root = Path(str(cpu_run.get("run_dir", ""))).resolve()
        gpu_root = Path(str(gpu_run.get("run_dir", ""))).resolve()
        try:
            for backend, run_root in (("cpu", cpu_root), ("gpu", gpu_root)):
                archive_comparison = oracle.compare_case_to_root(
                    case,
                    run_root,
                    energy_tol=oracle.DEFAULT_ENERGY_TOL,
                    observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                    row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                    contract_tolerances=oracle.DEFAULT_CONTRACT_TOLERANCES,
                    enforce_archive_rows=False,
                )
                if not archive_comparison["passed"]:
                    reasons.append(
                        f"correctness_archive_revalidation_failed:{case.name}:{backend}"
                    )
            cross_comparison = oracle.compare_run_roots(
                case,
                cpu_root,
                gpu_root,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
                contract_tolerances=oracle.DEFAULT_CONTRACT_TOLERANCES,
            )
            if not cross_comparison["passed"]:
                reasons.append(f"correctness_fresh_cross_revalidation_failed:{case.name}")
        except (OSError, oracle.OracleError, ValueError) as exc:
            reasons.append(f"correctness_output_revalidation_error:{case.name}:{exc}")

    if not _accelerator_has_model(accelerator_runtime, required_gpu_model):
        reasons.append("benchmark_required_gpu_model_missing")
    summary_sha256 = oracle.file_sha256(path)
    evidence_files = sorted(
        evidence_files_by_path.values(),
        key=lambda item: (item["case"], item["backend"], item["kind"], item["path"]),
    )
    evidence_digest = hfbtho_build_manifest.canonical_digest(
        {"summary_sha256": summary_sha256, "evidence_files": evidence_files}
    )
    return {
        "status": "valid" if not reasons else "invalid",
        "passed": not reasons,
        "path": str(path),
        "sha256": summary_sha256,
        "evidence_digest": evidence_digest,
        "evidence_files": evidence_files,
        "required_gpu_model": required_gpu_model,
        "case_count": len(expected_cases),
        "reasons": reasons,
    }


def _run_pass(
    executable: Path,
    expected_executable_sha256: str,
    run_dir: Path,
    environment: dict[str, str],
    pass_name: str,
    timeout_sec: int,
) -> tuple[float, int, float]:
    stdout_path = run_dir / f"{pass_name}.stdout.log"
    stderr_path = run_dir / f"{pass_name}.stderr.log"
    context = f"{run_dir.name}/{pass_name}"
    _assert_executable_snapshot(executable, expected_executable_sha256, context)
    lock_mode = (
        "cpu-gogny"
        if environment.get("HFBTHO_GPU_MODE", "off") == "off"
        else "gpu-default"
    )
    try:
        with gogny_truth_set.gpu_execution_lock(lock_mode) as lock_wait_sec:
            with stdout_path.open("w", encoding="utf-8") as stdout, stderr_path.open(
                "w", encoding="utf-8"
            ) as stderr:
                start = time.monotonic()
                process = subprocess.run(
                    [str(executable)],
                    cwd=run_dir,
                    env=environment,
                    stdout=stdout,
                    stderr=stderr,
                    timeout=timeout_sec,
                    check=False,
                )
                elapsed = time.monotonic() - start
    except subprocess.TimeoutExpired as exc:
        raise BenchmarkError(f"{run_dir.name}/{pass_name}: timed out") from exc
    finally:
        _assert_executable_snapshot(executable, expected_executable_sha256, context)
    return elapsed, process.returncode, float(lock_wait_sec)


def execute_workflow(
    case: oracle.CaseSpec,
    backend: str,
    executable: Path,
    run_dir: Path,
    *,
    timeout_sec: int,
    omp_threads: int,
    gpu_policy: str,
    build_provenance: dict[str, Any],
    accelerator_runtime: dict[str, Any],
    gpu_env_overrides: dict[str, str] | None = None,
) -> dict[str, Any]:
    if run_dir.exists():
        raise BenchmarkError(f"refusing to reuse run directory: {run_dir}")
    run_dir.mkdir(parents=True)
    shutil.copy2(case.namelist, run_dir / "hfbtho_NAMELIST.dat")
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    expected_namelist_sha = case.hashes["hfbtho_NAMELIST.dat"]
    if oracle.file_sha256(copied_namelist) != expected_namelist_sha:
        raise BenchmarkError(f"{case.name}/{backend}: copied namelist hash mismatch")
    copied_namelist.chmod(copied_namelist.stat().st_mode & ~0o222)
    artifacts = oracle._case_output_artifacts(case)
    expected_executable_sha256 = build_provenance["manifest_binary_sha256"]
    validated_gpu_env = _validate_timing_gpu_env_overrides(gpu_env_overrides)

    pass1_gpu_mode = (
        "off" if backend == "cpu" else _timing_gpu_mode(case, "pass1", gpu_policy)
    )
    pass1_environment, pass1_relevant_environment, pass1_removed = (
        _clean_environment_details(
            backend, omp_threads, pass1_gpu_mode, validated_gpu_env
        )
    )

    pass1_elapsed, pass1_code, pass1_gpu_lock_wait = _run_pass(
        executable,
        expected_executable_sha256,
        run_dir,
        pass1_environment,
        "pass1",
        timeout_sec,
    )
    pass1_output = run_dir / "hfbtho.out"
    checkpoint = run_dir / oracle.CHECKPOINT_FILENAME
    pass1_completed = (
        pass1_output.is_file()
        and oracle.COMPLETION_MARKER in pass1_output.read_text(errors="replace")
    )
    checkpoint_valid = bool(
        not checkpoint.is_symlink()
        and checkpoint.is_file()
        and checkpoint.stat().st_size > 0
    )
    pass1_input_unchanged = oracle.file_sha256(copied_namelist) == expected_namelist_sha
    if (
        pass1_code != 0
        or not pass1_completed
        or not checkpoint_valid
        or not pass1_input_unchanged
    ):
        raise BenchmarkError(
            f"{case.name}/{backend}/pass1 failed code={pass1_code} "
            f"completed={pass1_completed} checkpoint_nonempty={checkpoint_valid} "
            f"input_unchanged={pass1_input_unchanged}"
        )
    shutil.copy2(pass1_output, run_dir / "pass1.hfbtho.out")
    pass1_energy, pass1_energy_kind = oracle.parse_total_energy(pass1_output)
    checkpoint_before_pass2_sha256 = oracle.file_sha256(checkpoint)
    pass1_selected_gpu = (
        _timing_gpu_pass_record(case, "pass1", run_dir / "pass1.stdout.log")
        if backend == "gpu"
        else {"status": "not_applicable"}
    )
    oracle._clear_current_outputs(run_dir, artifacts)

    pass2_gpu_mode = (
        "off" if backend == "cpu" else _timing_gpu_mode(case, "pass2", gpu_policy)
    )
    pass2_environment, pass2_relevant_environment, pass2_removed = (
        _clean_environment_details(
            backend, omp_threads, pass2_gpu_mode, validated_gpu_env
        )
    )

    pass2_elapsed, pass2_code, pass2_gpu_lock_wait = _run_pass(
        executable,
        expected_executable_sha256,
        run_dir,
        pass2_environment,
        "pass2",
        timeout_sec,
    )
    pass2_output = run_dir / "thoout.dat"
    pass2_text = pass2_output.read_text(errors="replace") if pass2_output.is_file() else ""
    pass2_completed = (
        pass2_output.is_file()
        and oracle.COMPLETION_MARKER in pass2_text
    )
    restart_consumed = bool(
        RESTART_READ_PATTERN.search(pass2_text)
        and "STARTING FROM SCRATCH WITH ININ=IABS(ININ)!" not in pass2_text
        and " is corrupted!" not in pass2_text
    )
    pass2_input_unchanged = oracle.file_sha256(copied_namelist) == expected_namelist_sha
    if (
        pass2_code != 0
        or not pass2_completed
        or not pass2_input_unchanged
        or not restart_consumed
    ):
        raise BenchmarkError(
            f"{case.name}/{backend}/pass2 failed code={pass2_code} "
            f"completed={pass2_completed} input_unchanged={pass2_input_unchanged} "
            f"restart_consumed={restart_consumed}"
        )
    shutil.copy2(pass2_output, run_dir / "pass2.thoout.dat")
    pass2_energy, pass2_energy_kind = oracle.parse_total_energy(pass2_output)
    pass2_selected_gpu = (
        _timing_gpu_pass_record(case, "pass2", run_dir / "pass2.stdout.log")
        if backend == "gpu"
        else {"status": "not_applicable"}
    )
    if backend == "gpu":
        expected_arch = int(build_provenance["build_config"]["GPU_ARCH"])
        for pass_name, selected in (
            ("pass1", pass1_selected_gpu),
            ("pass2", pass2_selected_gpu),
        ):
            if (
                selected.get("status") == "selected"
                and selected["compiled_arch"] != expected_arch
            ):
                raise BenchmarkError(
                    f"{case.name}/{backend}/{pass_name}: selected backend arch mismatch"
                )
    provenance = {
        "recorded_at": utc_now(),
        "input": {
            "archived_path": str(case.namelist),
            "archived_sha256": oracle.file_sha256(case.namelist),
            "executed_copy_path": str(copied_namelist),
            "executed_copy_sha256": oracle.file_sha256(copied_namelist),
            "unchanged_after_pass1": pass1_input_unchanged,
            "unchanged_after_pass2": pass2_input_unchanged,
        },
        "binary": {
            "executed_snapshot_path": str(executable),
            "executed_snapshot_sha256": oracle.file_sha256(executable),
            "verified_build_manifest_sha256": build_provenance.get(
                "manifest_sha256", ""
            ),
            "verified_build_config_digest": build_provenance.get(
                "build_config_digest", ""
            ),
        },
        "runtime_environment_policy": "reference16-clean-timing-allowlist-v1",
        "runtime_environment": {
            "pass1": pass1_relevant_environment,
            "pass2": pass2_relevant_environment,
        },
        "runtime_environment_digest": {
            "pass1": hfbtho_build_manifest.canonical_digest(
                pass1_relevant_environment
            ),
            "pass2": hfbtho_build_manifest.canonical_digest(
                pass2_relevant_environment
            ),
        },
        "sanitized_ambient_key_names": {
            "pass1": pass1_removed,
            "pass2": pass2_removed,
        },
        "accelerator_runtime": accelerator_runtime,
        "cuda_toolkit": build_provenance.get("cuda_toolkit", {}),
        "checkpoint": {
            "path": str(checkpoint),
            "size_bytes": checkpoint.stat().st_size,
            "sha256": oracle.file_sha256(checkpoint),
            "sha256_before_pass2": checkpoint_before_pass2_sha256,
            "consumed_by_pass2": restart_consumed,
        },
    }
    _attach_gpu_env_provenance(provenance, backend, validated_gpu_env)
    return {
        "case": case.name,
        "backend": backend,
        "elapsed_sec": pass1_elapsed + pass2_elapsed,
        "pass1_elapsed_sec": pass1_elapsed,
        "pass2_elapsed_sec": pass2_elapsed,
        "gpu_lock_wait_sec": {
            "pass1": pass1_gpu_lock_wait,
            "pass2": pass2_gpu_lock_wait,
        },
        "pass1_energy": pass1_energy,
        "pass1_energy_kind": pass1_energy_kind,
        "pass2_energy": pass2_energy,
        "pass2_energy_kind": pass2_energy_kind,
        "run_dir": str(run_dir),
        "gpu_policy": gpu_policy if backend == "gpu" else "off",
        "gpu_modes": {"pass1": pass1_gpu_mode, "pass2": pass2_gpu_mode},
        "selected_gpu": {
            "pass1": pass1_selected_gpu,
            "pass2": pass2_selected_gpu,
        },
        "restart_consumed": restart_consumed,
        "audit_enabled": False,
        "residency_trace_enabled": False,
        "provenance": provenance,
    }


def _validate_repetition_energies(
    case: oracle.CaseSpec, repetitions: list[dict[str, Any]], tolerance: float
) -> None:
    reference_hfb, reference_hfb_kind = oracle.parse_total_energy(
        case.reference_dir / "hfbtho.out"
    )
    reference_tho, reference_tho_kind = oracle.parse_total_energy(
        case.reference_dir / "thoout.dat"
    )
    for item in repetitions:
        if item["pass1_energy_kind"] != reference_hfb_kind or abs(
            item["pass1_energy"] - reference_hfb
        ) > tolerance:
            raise BenchmarkError(
                f"{case.name}/{item['backend']}: pass1 energy changed during timing"
            )
        if item["pass2_energy_kind"] != reference_tho_kind or abs(
            item["pass2_energy"] - reference_tho
        ) > tolerance:
            raise BenchmarkError(
                f"{case.name}/{item['backend']}: pass2 energy changed during timing"
            )


def _run_pair(
    case: oracle.CaseSpec,
    pair_index: int,
    output_root: Path,
    executables: dict[str, Path],
    *,
    timeout_sec: int,
    omp_threads: int,
    gpu_policy: str,
    builds: dict[str, dict[str, Any]],
    accelerator_runtime: dict[str, Any],
    gpu_env_overrides: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    order = ("cpu", "gpu") if pair_index % 2 == 0 else ("gpu", "cpu")
    results: list[dict[str, Any]] = []
    for backend in order:
        run_dir = output_root / case.name / f"pair_{pair_index + 1:02d}" / backend
        result = execute_workflow(
            case,
            backend,
            executables[backend],
            run_dir,
            timeout_sec=timeout_sec,
            omp_threads=omp_threads,
            gpu_policy=gpu_policy,
            build_provenance=builds[backend],
            accelerator_runtime=accelerator_runtime,
            gpu_env_overrides=gpu_env_overrides,
        )
        results.append(result)
        print(
            f"{case.name} pair={pair_index + 1} {backend} "
            f"elapsed={result['elapsed_sec']:.3f}s",
            flush=True,
        )
    return results


def command_run(args: argparse.Namespace) -> int:
    gpu_env_overrides = _validate_timing_gpu_env_overrides(
        oracle.parse_gpu_env_overrides(getattr(args, "gpu_env", None))
    )
    if args.output_root.exists():
        raise BenchmarkError(f"refusing to reuse output root: {args.output_root}")
    if args.omp_threads <= 0 or args.pairs <= 0 or args.short_pairs < args.pairs:
        raise BenchmarkError("invalid thread or pair counts")
    if args.campaign_kind == "release":
        if args.case:
            raise BenchmarkError("release campaign must run the complete manifest corpus")
        if args.pairs < RELEASE_MIN_PAIRS or args.short_pairs < RELEASE_MIN_SHORT_PAIRS:
            raise BenchmarkError(
                "release campaign requires at least five base pairs and nine short-case pairs"
            )
        if args.gpu_mode != "required":
            raise BenchmarkError("release campaign requires uniform GPU mode=required")
        if args.required_gpu_model != DEFAULT_REQUIRED_GPU_MODEL:
            raise BenchmarkError(
                f"release campaign GPU target is fixed to {DEFAULT_REQUIRED_GPU_MODEL!r}"
            )
        if args.omp_threads != int(oracle.ORACLE_OMP_NUM_THREADS):
            raise BenchmarkError(
                f"release campaign requires OMP_NUM_THREADS={oracle.ORACLE_OMP_NUM_THREADS}"
            )
        if args.bootstrap_samples < DEFAULT_BOOTSTRAP_SAMPLES:
            raise BenchmarkError(
                f"release campaign requires at least {DEFAULT_BOOTSTRAP_SAMPLES} bootstrap samples"
            )
        if (
            not math.isfinite(args.energy_tol)
            or args.energy_tol < 0.0
            or args.energy_tol > oracle.DEFAULT_ENERGY_TOL
        ):
            raise BenchmarkError("release campaign energy tolerance exceeds oracle policy")
        if args.correctness_summary is None:
            raise BenchmarkError(
                "release campaign requires --correctness-summary from a separate oracle run"
            )
    manifest = oracle.load_manifest(args.manifest)
    cases = oracle.select_cases(manifest, args.case)
    correctness_manifest = _correctness_manifest_view(manifest, cases)
    if args.campaign_kind == "release":
        missing_inventories = missing_release_stage_inventories(manifest)
        if missing_inventories:
            raise BenchmarkError(
                "release campaign requires nonempty GPU stage inventories for "
                "every case/pass: " + ",".join(missing_inventories)
            )

    original_executables = {
        "cpu": args.cpu_exe.resolve(),
        "gpu": args.gpu_exe.resolve(),
    }
    builds = {
        backend: oracle._verified_build_provenance(
            executable,
            backend,
            allow_unverified=False,
            require_correctness_configuration=False,
        )
        for backend, executable in original_executables.items()
    }
    accelerator_runtime = oracle._runtime_accelerator_provenance()
    if args.campaign_kind == "release" and not _accelerator_has_model(
        accelerator_runtime, args.required_gpu_model
    ):
        raise BenchmarkError(
            f"release campaign requires visible GPU model {args.required_gpu_model!r}"
        )
    if args.correctness_summary is None:
        correctness_certificate = {
            "status": "not_supplied",
            "passed": False,
            "path": "",
            "sha256": "",
            "evidence_digest": "",
            "evidence_files": [],
            "required_gpu_model": args.required_gpu_model,
            "case_count": 0,
            "reasons": ["correctness_certificate_not_supplied"],
        }
    else:
        correctness_certificate = validate_correctness_certificate(
            args.correctness_summary,
            correctness_manifest,
            builds,
            accelerator_runtime,
            args.required_gpu_model,
            gpu_env_overrides,
        )
    if args.campaign_kind == "release" and not correctness_certificate["passed"]:
        raise BenchmarkError(
            "correctness certificate rejected: "
            + ",".join(correctness_certificate["reasons"])
        )

    args.output_root.mkdir(parents=True)
    executables: dict[str, Path] = {}
    for backend, source in original_executables.items():
        snapshot = args.output_root / f"hfbtho_{backend}.snapshot"
        shutil.copy2(source, snapshot)
        snapshot.chmod(snapshot.stat().st_mode & ~0o222)
        if oracle.file_sha256(snapshot) != builds[backend]["manifest_binary_sha256"]:
            raise BenchmarkError(f"{backend} executable changed while snapshotting")
        _assert_executable_snapshot(
            snapshot,
            builds[backend]["manifest_binary_sha256"],
            f"{backend}/campaign_snapshot",
        )
        executables[backend] = snapshot.resolve()

    campaign_start_source = oracle._current_source_provenance()
    case_results: list[dict[str, Any]] = []
    for case_index, case in enumerate(cases):
        timeout_sec = args.timeout if args.timeout is not None else case.timeout_sec
        warmups: list[dict[str, Any]] = []
        for backend in ("cpu", "gpu"):
            warmup = execute_workflow(
                case,
                backend,
                executables[backend],
                args.output_root / case.name / "warmup" / backend,
                timeout_sec=timeout_sec,
                omp_threads=args.omp_threads,
                gpu_policy=args.gpu_mode,
                build_provenance=builds[backend],
                accelerator_runtime=accelerator_runtime,
                gpu_env_overrides=gpu_env_overrides,
            )
            warmups.append(warmup)
            print(
                f"{case.name} warmup {backend} elapsed={warmup['elapsed_sec']:.3f}s",
                flush=True,
            )

        repetitions: list[dict[str, Any]] = []
        for pair_index in range(args.pairs):
            repetitions.extend(
                _run_pair(
                    case,
                    pair_index,
                    args.output_root,
                    executables,
                    timeout_sec=timeout_sec,
                    omp_threads=args.omp_threads,
                    gpu_policy=args.gpu_mode,
                    builds=builds,
                    accelerator_runtime=accelerator_runtime,
                    gpu_env_overrides=gpu_env_overrides,
                )
            )
        cpu_initial = [
            item["elapsed_sec"] for item in repetitions if item["backend"] == "cpu"
        ]
        gpu_initial = [
            item["elapsed_sec"] for item in repetitions if item["backend"] == "gpu"
        ]
        preliminary_noisy, preliminary_noise_metrics = timing_samples_are_noisy(
            cpu_initial, gpu_initial
        )
        preliminary_short = statistics.median(cpu_initial) < SHORT_CASE_SECONDS
        pair_target = (
            args.short_pairs
            if preliminary_short or preliminary_noisy
            else args.pairs
        )
        for pair_index in range(args.pairs, pair_target):
            repetitions.extend(
                _run_pair(
                    case,
                    pair_index,
                    args.output_root,
                    executables,
                    timeout_sec=timeout_sec,
                    omp_threads=args.omp_threads,
                    gpu_policy=args.gpu_mode,
                    builds=builds,
                    accelerator_runtime=accelerator_runtime,
                    gpu_env_overrides=gpu_env_overrides,
                )
            )
        _validate_repetition_energies(case, warmups + repetitions, args.energy_tol)
        cpu = [item["elapsed_sec"] for item in repetitions if item["backend"] == "cpu"]
        gpu = [item["elapsed_sec"] for item in repetitions if item["backend"] == "gpu"]
        gate = evaluate_case_gate(
            cpu,
            gpu,
            bootstrap_samples=args.bootstrap_samples,
            seed=args.seed + case_index,
        )
        selected_gpu_records = [
            selected
            for item in warmups + repetitions
            if item["backend"] == "gpu"
            for selected in item["selected_gpu"].values()
            if selected.get("status") == "selected"
        ]
        expected_selected_gpu_records = expected_selected_cuda_record_count(
            case,
            sum(item["backend"] == "gpu" for item in warmups + repetitions),
        )
        selected_gpu_matches_target = bool(
            len(selected_gpu_records) == expected_selected_gpu_records
            and all(
                selected["logical_device"] == 0
                and selected["model"] == args.required_gpu_model
                for selected in selected_gpu_records
            )
        )
        if not selected_gpu_matches_target:
            gate["passed"] = False
            gate["reasons"].append("executed_gpu_did_not_match_required_model")
        gate["selected_gpu_matches_target"] = selected_gpu_matches_target
        gate["expected_selected_gpu_record_count"] = expected_selected_gpu_records
        gate["selected_gpu_record_count"] = len(selected_gpu_records)
        gate["selected_gpu_models"] = sorted(
            {selected["model"] for selected in selected_gpu_records}
        )
        case_results.append(
            {
                "case": case.name,
                "warmups": warmups,
                "repetitions": repetitions,
                "samples": {"cpu": cpu, "gpu": gpu},
                "pair_escalation": {
                    "preliminary_short": preliminary_short,
                    "preliminary_noisy": preliminary_noisy,
                    "preliminary_noise_metrics": preliminary_noise_metrics,
                    "target_pair_count": pair_target,
                },
                "gate": gate,
            }
        )

    campaign_end_source = oracle._current_source_provenance()
    for backend, snapshot in executables.items():
        _assert_executable_snapshot(
            snapshot,
            builds[backend]["manifest_binary_sha256"],
            f"{backend}/campaign_end",
        )
    source_unchanged = campaign_start_source == campaign_end_source
    if args.correctness_summary is None:
        correctness_evidence_unchanged = True
    else:
        end_certificate = validate_correctness_certificate(
            args.correctness_summary,
            correctness_manifest,
            builds,
            accelerator_runtime,
            args.required_gpu_model,
            gpu_env_overrides,
        )
        correctness_evidence_unchanged = bool(
            end_certificate["passed"] == correctness_certificate["passed"]
            and end_certificate["evidence_digest"]
            == correctness_certificate["evidence_digest"]
        )
    complete_corpus = [item["case"] for item in case_results] == [
        case.name for case in manifest.cases
    ]
    aggregate_samples = [item["samples"] for item in case_results]
    aggregate_gate = evaluate_aggregate_gate(
        aggregate_samples,
        complete_corpus=complete_corpus,
        bootstrap_samples=args.bootstrap_samples,
        seed=args.seed,
        source_unchanged=source_unchanged,
        correctness_evidence_unchanged=correctness_evidence_unchanged,
    )
    measurement_passed = aggregate_gate["passed"] and all(
        item["gate"]["passed"] for item in case_results
    )
    release_reasons: list[str] = []
    if args.campaign_kind != "release":
        release_reasons.append("diagnostic_campaign")
    if not complete_corpus:
        release_reasons.append("incomplete_reference16_corpus")
    if args.pairs < RELEASE_MIN_PAIRS or args.short_pairs < RELEASE_MIN_SHORT_PAIRS:
        release_reasons.append("insufficient_pair_counts")
    if args.gpu_mode != "required":
        release_reasons.append("gpu_policy_not_uniform_required")
    if args.required_gpu_model != DEFAULT_REQUIRED_GPU_MODEL:
        release_reasons.append("non_rtx3060_release_target")
    if args.omp_threads != int(oracle.ORACLE_OMP_NUM_THREADS):
        release_reasons.append("non_oracle_openmp_thread_count")
    if args.bootstrap_samples < DEFAULT_BOOTSTRAP_SAMPLES:
        release_reasons.append("insufficient_bootstrap_samples")
    if (
        not math.isfinite(args.energy_tol)
        or args.energy_tol < 0.0
        or args.energy_tol > oracle.DEFAULT_ENERGY_TOL
    ):
        release_reasons.append("timing_energy_tolerance_too_loose")
    if not correctness_certificate["passed"]:
        release_reasons.append("correctness_certificate_invalid")
    missing_stage_inventories = missing_release_stage_inventories(manifest)
    if missing_stage_inventories:
        release_reasons.append("required_stage_inventories_incomplete")
    release_contract_passed = not release_reasons
    passed = measurement_passed and release_contract_passed
    timing_policy = {
        "workflow": "two_pass_scratch_then_restart",
        "warmups_per_backend": 1,
        "base_pairs": args.pairs,
        "short_case_pairs": args.short_pairs,
        "noisy_case_pairs": args.short_pairs,
        "noisy_relative_mad_threshold": NOISY_RELATIVE_MAD_THRESHOLD,
        "alternating_order": True,
        "solver_subprocess_time_only": True,
        "gpu_audit_enabled": False,
        "residency_trace_enabled": False,
        "omp_threads": args.omp_threads,
        "gpu_policy": args.gpu_mode,
        "aggregate_definition": "sum(case CPU medians) / sum(case GPU medians)",
        "bootstrap_samples": args.bootstrap_samples,
        "bootstrap_seed": args.seed,
    }
    if gpu_env_overrides:
        timing_policy["gpu_env_overrides"] = gpu_env_overrides
        timing_policy["gpu_env_overrides_digest"] = (
            hfbtho_build_manifest.canonical_digest(gpu_env_overrides)
        )
    summary = {
        "schema_version": 2,
        "generated_at": utc_now(),
        "passed": passed,
        "measurement_passed": measurement_passed,
        "campaign_kind": args.campaign_kind,
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "timing_policy": timing_policy,
        "builds": builds,
        "accelerator_runtime": accelerator_runtime,
        "correctness_certificate": correctness_certificate,
        "correctness_evidence_unchanged": correctness_evidence_unchanged,
        "source_unchanged": source_unchanged,
        "campaign_start_source": campaign_start_source,
        "campaign_end_source": campaign_end_source,
        "aggregate": aggregate_gate,
        "release_contract": {
            "passed": release_contract_passed,
            "reasons": release_reasons,
            "complete_corpus": complete_corpus,
            "required_case_count": len(manifest.cases),
            "measured_case_count": len(case_results),
            "minimum_base_pairs": RELEASE_MIN_PAIRS,
            "minimum_short_case_pairs": RELEASE_MIN_SHORT_PAIRS,
            "minimum_bootstrap_samples": DEFAULT_BOOTSTRAP_SAMPLES,
            "required_gpu_policy": "required",
            "required_omp_threads": int(oracle.ORACLE_OMP_NUM_THREADS),
            "required_gpu_model": args.required_gpu_model,
            "separate_correctness_audit_required": True,
            "missing_required_stage_inventories": missing_stage_inventories,
        },
        "cases": case_results,
    }
    (args.output_root / "benchmark_summary.json").write_text(
        json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    return 0 if (passed or (args.campaign_kind == "diagnostic" and measurement_passed)) else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=oracle.DEFAULT_MANIFEST)
    parser.add_argument("--case", action="append")
    parser.add_argument("--cpu-exe", type=Path, default=oracle.DEFAULT_CPU_EXE)
    parser.add_argument("--gpu-exe", type=Path, default=oracle.DEFAULT_GPU_EXE)
    parser.add_argument("--output-root", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--timeout", type=int)
    parser.add_argument(
        "--omp-threads",
        type=int,
        default=int(oracle.ORACLE_OMP_NUM_THREADS),
    )
    parser.add_argument(
        "--campaign-kind", choices=("release", "diagnostic"), default="release"
    )
    parser.add_argument(
        "--gpu-mode", choices=("auto", "required", "manifest"), default="required"
    )
    parser.add_argument(
        "--gpu-env",
        action="append",
        default=[],
        metavar="KEY=VALUE",
        help=(
            "validated GPU-only solver switch; repeat for multiple switches "
            "(clean-timing instrumentation and policy keys are forbidden)"
        ),
    )
    parser.add_argument(
        "--correctness-summary",
        type=Path,
        help="oracle_summary.json from a separate same-binary CPU/GPU audit campaign",
    )
    parser.add_argument(
        "--required-gpu-model", default=DEFAULT_REQUIRED_GPU_MODEL
    )
    parser.add_argument("--pairs", type=int, default=DEFAULT_PAIRS)
    parser.add_argument("--short-pairs", type=int, default=DEFAULT_SHORT_PAIRS)
    parser.add_argument("--bootstrap-samples", type=int, default=DEFAULT_BOOTSTRAP_SAMPLES)
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED)
    parser.add_argument("--energy-tol", type=float, default=oracle.DEFAULT_ENERGY_TOL)
    parser.set_defaults(func=command_run)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return int(args.func(args))
    except (BenchmarkError, oracle.OracleError, OSError, ValueError) as exc:
        print(f"reference16 benchmark error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
