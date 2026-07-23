#!/usr/bin/env python3
"""Same-binary A/B benchmark for the default-off HFB1023 phase-2 owner."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import time
from typing import Any, Iterable


ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_truth_set  # noqa: E402
import hfbtho_reference16_benchmark as reference_benchmark  # noqa: E402
import hfbtho_reference16_oracle as oracle  # noqa: E402


SCHEMA = "hfbtho.hfb1023.owner-benchmark.v2"
OWNER_ENV = gogny_truth_set.HFB1023_OWNER_ENV
OWNER_MARKER = "[HFB1023_PHASE2_TERMORDER_OWNER]"
DEFAULT_CASE = "run_000014"
DEFAULT_OUTPUT = ROOT / "audit_runs" / "hfb1023_owner_benchmark"
DEFAULT_PAIRS = 5
DEFAULT_BOOTSTRAP_SAMPLES = 10_000
DEFAULT_SEED = 1023
PROMOTION_MIN_SPEEDUP = 1.05

# These switches are deliberately present with a false value in both arms.
# Presence-only diagnostics are instead removed by sanitized_run_environment.
CONFLICT_OFF_ENVS = tuple(
    dict.fromkeys(
        (
            *gogny_truth_set.HFB1023_OWNER_CONFLICT_ENVS,
            "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW_ITER",
        )
    )
)
TIMING_OFF_ENVS = (
    "HFBTHO_GPU_TRANSFER_AUDIT",
    "HFBTHO_HFB314_TIMING_PROFILE",
)
PRESENCE_ONLY_ENV_REMOVALS = (
    "HFBTHO_GOGNY_GPU_SYNC_DEBUG",
    "HFBTHO_GOGNY_GPU_SYNC_DEBUG_ITER",
    "HFBTHO_GPU_AUDIT_FILE",
)


class BenchmarkError(RuntimeError):
    """The A/B campaign cannot produce valid promotion evidence."""


def _json_digest(value: Any) -> str:
    payload = json.dumps(value, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def normalize_case_name(raw: str) -> str:
    value = raw.strip()
    if value.startswith("run_"):
        return value
    if value.isdigit():
        return f"run_{int(value):06d}"
    raise BenchmarkError(f"invalid reference16 case name: {raw!r}")


def resolve_pass_policy(
    case: oracle.CaseSpec, pass_name: str, requested_gpu_mode: str
) -> dict[str, Any]:
    """Resolve the manifest boundary for one workflow pass.

    HFB1023 is a scratch-path optimization, so pass1 must already be declared
    device-required.  Restart is retained as an untimed scientific validation
    pass.  A manifest-declared fallback boundary runs in AUTO even when the
    scratch campaign uses REQUIRED, allowing the restart to exercise its
    documented host fallback without weakening pass1.
    """
    if requested_gpu_mode not in {"auto", "required"}:
        raise BenchmarkError(f"invalid GPU mode: {requested_gpu_mode}")
    expectation = oracle._gpu_expectation_for_pass(case, pass_name)
    if expectation == "stage_required":
        raise BenchmarkError(
            f"{case.name}/{pass_name}: HFB1023 marker-only benchmarking cannot "
            "certify stage_required structured-audit contracts"
        )
    owner_required = pass_name == "pass1"
    if owner_required and expectation != "device_required":
        raise BenchmarkError(
            f"{case.name}/{pass_name}: HFB1023 scratch benchmark requires "
            f"manifest expectation device_required, got {expectation}"
        )
    if pass_name == "pass2" and expectation == "device_required":
        raise BenchmarkError(
            f"{case.name}/{pass_name}: HFB1023 is a scratch-only owner; "
            "a device-required restart must be benchmarked by a restart owner"
        )
    effective_gpu_mode = (
        "auto" if expectation == "fallback_allowed" else requested_gpu_mode
    )
    owner_environment_policy = "arm_ab" if owner_required else "forced_off"
    return {
        "pass": pass_name,
        "expectation": expectation,
        "effective_gpu_mode": effective_gpu_mode,
        "timed": owner_required,
        "owner_validation": "required" if owner_required else "not_required",
        "owner_environment_policy": owner_environment_policy,
        "require_fallback_free": expectation in {"device_required", "planned_cpu"},
        "require_device_authority": expectation == "device_required",
        "forbid_device_authority": expectation == "planned_cpu",
    }


def _environment_for_pass(
    environment_info: dict[str, Any], pass_policy: dict[str, Any]
) -> dict[str, Any]:
    """Return a provenance-complete environment for the resolved pass policy."""
    environment = dict(environment_info["environment"])
    delta = dict(environment_info["delta"])
    effective_gpu_mode = str(pass_policy["effective_gpu_mode"])
    environment["HFBTHO_GPU_MODE"] = effective_gpu_mode
    delta["HFBTHO_GPU_MODE"] = effective_gpu_mode
    owner_environment_policy = str(pass_policy["owner_environment_policy"])
    if owner_environment_policy == "forced_off":
        environment[OWNER_ENV] = "0"
        delta[OWNER_ENV] = "0"
    elif owner_environment_policy != "arm_ab":
        raise BenchmarkError(
            f"invalid HFB1023 owner environment policy: {owner_environment_policy}"
        )
    return {
        "environment": environment,
        "delta": delta,
        "sanitized_ambient_hfbtho_keys": list(
            environment_info["sanitized_ambient_hfbtho_keys"]
        ),
        "relevant_runtime_environment": oracle._relevant_runtime_environment(
            environment, delta
        ),
        "owner_environment_policy": owner_environment_policy,
        "effective_owner_value": environment.get(OWNER_ENV, ""),
    }


def build_arm_environments(
    *,
    omp_threads: int,
    gpu_mode: str,
    ambient: dict[str, str] | None = None,
) -> dict[str, dict[str, Any]]:
    """Return two sanitized environments whose only difference is OWNER_ENV."""
    if omp_threads <= 0:
        raise BenchmarkError("OMP thread count must be positive")
    if gpu_mode not in {"auto", "required"}:
        raise BenchmarkError(f"invalid GPU mode: {gpu_mode}")
    captured_ambient = dict(os.environ if ambient is None else ambient)
    base_delta = gogny_truth_set.mode_env("gpu-default") | {
        "HFBTHO_GPU_MODE": gpu_mode,
        "HFBTHO_GOGNY_GPU": "1",
        "HFBTHO_GOGNY_RESIDENCY_TRACE": "1",
        "OMP_NUM_THREADS": str(omp_threads),
    }
    for name in CONFLICT_OFF_ENVS:
        base_delta[name] = "0"
    for name in TIMING_OFF_ENVS:
        base_delta[name] = "0"

    arms: dict[str, dict[str, Any]] = {}
    for arm, owner_value in (("control", "0"), ("candidate", "1")):
        delta = dict(base_delta)
        delta[OWNER_ENV] = owner_value
        environment, removed = gogny_truth_set.sanitized_run_environment(
            delta, captured_ambient
        )
        for name in reference_benchmark.TIMING_ENV_REMOVALS:
            environment.pop(name, None)
        for name in PRESENCE_ONLY_ENV_REMOVALS:
            environment.pop(name, None)
        arms[arm] = {
            "environment": environment,
            "delta": delta,
            "sanitized_ambient_hfbtho_keys": list(removed),
            "relevant_runtime_environment": oracle._relevant_runtime_environment(
                environment, delta
            ),
        }

    control_environment = arms["control"]["environment"]
    candidate_environment = arms["candidate"]["environment"]
    difference = sorted(
        key
        for key in set(control_environment) | set(candidate_environment)
        if control_environment.get(key) != candidate_environment.get(key)
    )
    if difference != [OWNER_ENV]:
        raise BenchmarkError(
            "control/candidate environment differs outside the owner flag: "
            + ",".join(difference)
        )
    for name in PRESENCE_ONLY_ENV_REMOVALS:
        if name in control_environment or name in candidate_environment:
            raise BenchmarkError(f"presence-only timing diagnostic was not removed: {name}")
    arms["contract"] = {
        "only_difference": OWNER_ENV,
        "difference_keys": difference,
        "conflicts_forced_off": list(CONFLICT_OFF_ENVS),
        "timing_instrumentation_forced_off": list(TIMING_OFF_ENVS),
        "presence_only_diagnostics_removed": list(PRESENCE_ONLY_ENV_REMOVALS),
        "control_delta_sha256": _json_digest(arms["control"]["delta"]),
        "candidate_delta_sha256": _json_digest(arms["candidate"]["delta"]),
    }
    return arms


def evaluate_promotion_gate(
    control_seconds: Iterable[float],
    candidate_seconds: Iterable[float],
    *,
    bootstrap_samples: int,
    seed: int,
) -> dict[str, Any]:
    control = list(control_seconds)
    candidate = list(candidate_seconds)
    observed = reference_benchmark.speedup(control, candidate)
    lower, upper = reference_benchmark.bootstrap_speedup_interval(
        control, candidate, samples=bootstrap_samples, seed=seed
    )
    reasons: list[str] = []
    if observed < PROMOTION_MIN_SPEEDUP:
        reasons.append("whole_run_speedup_below_1.05")
    if lower <= 1.0:
        reasons.append("bootstrap_95_lower_bound_not_above_1")
    return {
        "passed": not reasons,
        "reasons": reasons,
        "pair_count": len(control),
        "control_median_sec": statistics.median(control),
        "candidate_median_sec": statistics.median(candidate),
        "speedup_control_over_candidate": observed,
        "bootstrap_95_interval": [lower, upper],
        "bootstrap_95_lower_must_exceed": 1.0,
        "whole_run_speedup_must_reach": PROMOTION_MIN_SPEEDUP,
    }


def _expected_snapshot_sha256(build: dict[str, Any]) -> str:
    digest = str(
        build.get("manifest_binary_sha256") or build.get("executable_sha256") or ""
    )
    if not digest:
        raise BenchmarkError("build provenance does not contain an executable digest")
    return digest


def snapshot_executable(
    executable: Path, output_root: Path, build: dict[str, Any]
) -> tuple[Path, str]:
    source = executable.resolve()
    expected = _expected_snapshot_sha256(build)
    if oracle.file_sha256(source) != expected:
        raise BenchmarkError("GPU executable changed after provenance verification")
    snapshot = output_root / "hfbtho_gpu.hfb1023.snapshot"
    shutil.copy2(source, snapshot)
    actual = oracle.file_sha256(snapshot)
    if actual != expected:
        raise BenchmarkError("GPU executable changed while taking immutable snapshot")
    snapshot.chmod(snapshot.stat().st_mode & ~0o222)
    return snapshot.resolve(), actual


def _owner_validation(
    arm: str,
    env_delta: dict[str, str],
    pass_dir: Path,
    *,
    required: bool,
) -> dict[str, Any]:
    stdout_path = pass_dir / "run.log"
    stderr_path = pass_dir / "stderr.log"
    stdout_text = stdout_path.read_text(errors="replace")
    stderr_text = stderr_path.read_text(errors="replace")
    marker_present = OWNER_MARKER in stdout_text or OWNER_MARKER in stderr_text
    if not required:
        return {
            "passed": True,
            "reason": "",
            "requirement": "not_required",
            "marker_observed": marker_present,
        }
    if arm == "candidate":
        reason = gogny_truth_set.requested_hfb1023_owner_status(env_delta, pass_dir)
        return {
            "passed": not reason,
            "reason": reason,
            "requirement": "required",
            "required_marker": OWNER_MARKER,
            "marker_observed": marker_present,
        }
    if arm != "control":
        raise BenchmarkError(f"unknown benchmark arm: {arm}")
    return {
        "passed": not marker_present,
        "reason": "control_owner_marker_present" if marker_present else "",
        "requirement": "forbidden",
        "forbidden_marker": OWNER_MARKER,
        "marker_observed": marker_present,
    }


def _runtime_validation(
    pass_policy: dict[str, Any], runtime_evidence: dict[str, str]
) -> dict[str, Any]:
    fallback_free = (
        runtime_evidence["fallback_observed"] == "false"
        and runtime_evidence["structured_nonzero_pack_fallback_observed"] == "false"
    )
    device_authority = (
        runtime_evidence["terminal_device_authority_observed"] == "true"
    )
    reasons: list[str] = []
    if pass_policy["require_fallback_free"] and not fallback_free:
        reasons.append("fallback_observed")
    if pass_policy["require_device_authority"] and not device_authority:
        reasons.append("terminal_device_authority_missing")
    if pass_policy["forbid_device_authority"] and device_authority:
        reasons.append("unexpected_terminal_device_authority")
    return {
        "passed": not reasons,
        "reasons": reasons,
        "expectation": pass_policy["expectation"],
        "fallback_free": fallback_free,
        "device_authority": device_authority,
        "fallback_accepted": bool(
            pass_policy["expectation"] == "fallback_allowed" and not fallback_free
        ),
    }


def _write_json(path: Path, payload: Any) -> None:
    path.write_text(
        json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )


def _run_solver_pass(
    *,
    manifest: oracle.OracleManifest,
    case: oracle.CaseSpec,
    arm: str,
    run_kind: str,
    run_index: int,
    pass_name: str,
    pass_role: str,
    executable_snapshot: Path,
    snapshot_sha256: str,
    build: dict[str, Any],
    run_dir: Path,
    environment_info: dict[str, Any],
    timeout_sec: int,
    artifacts: tuple[str, ...],
) -> dict[str, Any]:
    pass_policy = resolve_pass_policy(
        case, pass_name, str(environment_info["delta"]["HFBTHO_GPU_MODE"])
    )
    pass_environment_info = _environment_for_pass(environment_info, pass_policy)
    pass_dir = run_dir / "passes" / pass_name
    pass_dir.mkdir(parents=True)
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    input_before = oracle._regular_file_state(
        copied_namelist, case.hashes["hfbtho_NAMELIST.dat"]
    )
    if not input_before["regular"] or not input_before["matches_expected"]:
        raise BenchmarkError(f"{case.name}/{arm}/{pass_name}: input pin changed")
    snapshot_before = oracle.file_sha256(executable_snapshot)
    if snapshot_before != snapshot_sha256:
        raise BenchmarkError(f"{case.name}/{arm}/{pass_name}: snapshot changed before run")

    provenance_path = pass_dir / "provenance.json"
    provenance: dict[str, Any] = {
        "schema": SCHEMA,
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "case": case.name,
        "case_namelist_sha256": case.hashes["hfbtho_NAMELIST.dat"],
        "arm": arm,
        "run_kind": run_kind,
        "run_index": run_index,
        "pass": pass_name,
        "pass_role": pass_role,
        "executable_snapshot": str(executable_snapshot),
        "executable_snapshot_sha256": snapshot_sha256,
        "build": build,
        "pass_policy": pass_policy,
        "owner_environment_policy": pass_environment_info[
            "owner_environment_policy"
        ],
        "effective_owner_value": pass_environment_info["effective_owner_value"],
        "environment_delta": pass_environment_info["delta"],
        "environment_delta_sha256": _json_digest(pass_environment_info["delta"]),
        "relevant_runtime_environment": pass_environment_info[
            "relevant_runtime_environment"
        ],
        "sanitized_ambient_hfbtho_keys": pass_environment_info[
            "sanitized_ambient_hfbtho_keys"
        ],
        "process": {"status": "not_started"},
    }
    _write_json(provenance_path, provenance)

    stdout_path = pass_dir / "run.log"
    stderr_path = pass_dir / "stderr.log"
    timed_out = False
    return_code = 0
    with gogny_truth_set.gpu_execution_lock("gpu-default") as gpu_lock_wait_sec:
        # Queueing for the shared GPU is campaign overhead, not solver time.
        started_at = oracle.utc_now()
        start = time.monotonic()
        try:
            with stdout_path.open("w", encoding="utf-8") as stdout, stderr_path.open(
                "w", encoding="utf-8"
            ) as stderr:
                process = subprocess.run(
                    [str(executable_snapshot)],
                    cwd=run_dir,
                    env=pass_environment_info["environment"],
                    stdout=stdout,
                    stderr=stderr,
                    timeout=timeout_sec,
                    check=False,
                )
                return_code = process.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            return_code = 124
        elapsed = time.monotonic() - start
        ended_at = oracle.utc_now()

    snapshot_after = oracle.file_sha256(executable_snapshot)
    input_after = oracle._regular_file_state(
        copied_namelist, case.hashes["hfbtho_NAMELIST.dat"]
    )
    artifact_snapshot = oracle._snapshot_pass_artifacts(run_dir, pass_dir, artifacts)
    expected_output_name = "hfbtho.out" if pass_name == "pass1" else "thoout.dat"
    expected_output = pass_dir / expected_output_name
    solver_status = gogny_truth_set.solver_status(expected_output, pass_dir)
    owner_validation = _owner_validation(
        arm,
        pass_environment_info["delta"],
        pass_dir,
        required=bool(pass_policy["owner_validation"] == "required"),
    )
    runtime_evidence = gogny_truth_set.parse_observed_runtime_evidence(
        stdout_path, stderr_path
    )
    runtime_validation = _runtime_validation(pass_policy, runtime_evidence)
    passed = bool(
        return_code == 0
        and not timed_out
        and solver_status == "ended_without_errors"
        and input_after["regular"]
        and input_after["matches_expected"]
        and snapshot_after == snapshot_sha256
        and owner_validation["passed"]
        and runtime_validation["passed"]
    )
    result = {
        "name": pass_name,
        "role": pass_role,
        "executed": True,
        "passed": passed,
        "started_at": started_at,
        "ended_at": ended_at,
        "elapsed_sec": elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "timeout_sec": timeout_sec,
        "timed_out": timed_out,
        "return_code": return_code,
        "solver_status": solver_status,
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "snapshot_sha256_before": snapshot_before,
        "snapshot_sha256_after": snapshot_after,
        "input_before": input_before,
        "input_after": input_after,
        "artifacts": artifact_snapshot,
        "pass_policy": pass_policy,
        "owner_environment_policy": pass_environment_info[
            "owner_environment_policy"
        ],
        "effective_owner_value": pass_environment_info["effective_owner_value"],
        "gpu_expectation": pass_policy["expectation"],
        "gpu_mode": pass_policy["effective_gpu_mode"],
        "owner_validation": owner_validation,
        "runtime_evidence": runtime_evidence,
        "runtime_validation": runtime_validation,
        "fallback_free": runtime_validation["fallback_free"],
        "device_authority": runtime_validation["device_authority"],
        "provenance_path": str(provenance_path),
    }
    provenance["process"] = {
        key: result[key]
        for key in (
            "started_at",
            "ended_at",
            "elapsed_sec",
            "gpu_lock_wait_sec",
            "timeout_sec",
            "timed_out",
            "return_code",
            "solver_status",
            "passed",
        )
    }
    provenance["snapshot_sha256_after"] = snapshot_after
    provenance["input_after"] = input_after
    provenance["artifacts"] = artifact_snapshot
    provenance["owner_validation"] = owner_validation
    provenance["runtime_evidence"] = runtime_evidence
    provenance["runtime_validation"] = runtime_validation
    _write_json(provenance_path, provenance)
    _write_json(pass_dir / "pass_result.json", result)
    return result


def execute_workflow(
    *,
    manifest: oracle.OracleManifest,
    case: oracle.CaseSpec,
    arm: str,
    run_kind: str,
    run_index: int,
    executable_snapshot: Path,
    snapshot_sha256: str,
    build: dict[str, Any],
    run_dir: Path,
    environment_info: dict[str, Any],
    timeout_sec: int,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float,
) -> dict[str, Any]:
    if run_dir.exists():
        raise BenchmarkError(f"refusing to reuse run directory: {run_dir}")
    run_dir.mkdir(parents=True)
    shutil.copy2(case.namelist, run_dir / "hfbtho_NAMELIST.dat")
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    if oracle.file_sha256(copied_namelist) != case.hashes["hfbtho_NAMELIST.dat"]:
        raise BenchmarkError(f"{case.name}/{arm}: copied namelist is not pinned")
    copied_namelist.chmod(copied_namelist.stat().st_mode & ~0o222)
    oracle._assert_archive_namelist_pin(case)
    checkpoint = run_dir / oracle.CHECKPOINT_FILENAME
    if checkpoint.exists() or checkpoint.is_symlink():
        raise BenchmarkError(f"{case.name}/{arm}: scratch run already has a checkpoint")

    artifacts = oracle._case_output_artifacts(case)
    pass1 = _run_solver_pass(
        manifest=manifest,
        case=case,
        arm=arm,
        run_kind=run_kind,
        run_index=run_index,
        pass_name="pass1",
        pass_role="scratch",
        executable_snapshot=executable_snapshot,
        snapshot_sha256=snapshot_sha256,
        build=build,
        run_dir=run_dir,
        environment_info=environment_info,
        timeout_sec=timeout_sec,
        artifacts=artifacts,
    )
    checkpoint_state = oracle._regular_file_state(checkpoint)
    if not pass1["passed"]:
        raise BenchmarkError(
            f"{case.name}/{arm}/{run_kind}_{run_index}/pass1 validation failed"
        )
    if not checkpoint_state["regular"] or checkpoint_state["size_bytes"] <= 0:
        raise BenchmarkError(f"{case.name}/{arm}: pass1 checkpoint is missing or empty")

    oracle._clear_current_outputs(run_dir, artifacts)
    pass2 = _run_solver_pass(
        manifest=manifest,
        case=case,
        arm=arm,
        run_kind=run_kind,
        run_index=run_index,
        pass_name="pass2",
        pass_role="restart",
        executable_snapshot=executable_snapshot,
        snapshot_sha256=snapshot_sha256,
        build=build,
        run_dir=run_dir,
        environment_info=environment_info,
        timeout_sec=timeout_sec,
        artifacts=artifacts,
    )
    if not pass2["passed"]:
        raise BenchmarkError(
            f"{case.name}/{arm}/{run_kind}_{run_index}/pass2 validation failed"
        )

    artifact_mapping = oracle._materialize_canonical_artifacts(run_dir, artifacts)
    aggregate_stdout = oracle._combine_pass_logs(
        run_dir, {"pass1": pass1, "pass2": pass2}, "run.log"
    )
    aggregate_stderr = oracle._combine_pass_logs(
        run_dir, {"pass1": pass1, "pass2": pass2}, "stderr.log"
    )
    archive_comparison = oracle.compare_case_to_root(
        case,
        run_dir,
        energy_tol=energy_tol,
        observable_tol=observable_tol,
        row_numeric_tol=row_numeric_tol,
        enforce_archive_rows=False,
    )
    elapsed = pass1["elapsed_sec"]
    validation_elapsed = pass1["elapsed_sec"] + pass2["elapsed_sec"]
    result = {
        "case": case.name,
        "arm": arm,
        "run_kind": run_kind,
        "run_index": run_index,
        "elapsed_sec": elapsed,
        "timed_pass": "pass1",
        "validation_elapsed_sec": validation_elapsed,
        "untimed_restart_elapsed_sec": pass2["elapsed_sec"],
        "solver_subprocess_count": 2,
        "run_dir": str(run_dir),
        "passes": {"pass1": pass1, "pass2": pass2},
        "canonical_artifact_mapping": artifact_mapping,
        "archive_comparison": archive_comparison,
        "aggregate_stdout": str(aggregate_stdout),
        "aggregate_stderr": str(aggregate_stderr),
        "snapshot_sha256": snapshot_sha256,
    }
    result["passed"] = bool(archive_comparison["passed"])
    _write_json(run_dir / "run_result.json", result)
    if not result["passed"]:
        raise BenchmarkError(
            f"{case.name}/{arm}/{run_kind}_{run_index}: golden comparison failed"
        )
    return result


def _compare_arms(
    case: oracle.CaseSpec,
    control: dict[str, Any],
    candidate: dict[str, Any],
    *,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float,
) -> dict[str, Any]:
    comparison = oracle.compare_run_roots(
        case,
        Path(control["run_dir"]),
        Path(candidate["run_dir"]),
        energy_tol=energy_tol,
        observable_tol=observable_tol,
        row_numeric_tol=row_numeric_tol,
    )
    if not comparison["passed"]:
        raise BenchmarkError(
            f"{case.name}: control/candidate same-source trajectory comparison failed"
        )
    return comparison


def _run_pair(
    *,
    case: oracle.CaseSpec,
    pair_index: int,
    output_root: Path,
    manifest: oracle.OracleManifest,
    executable_snapshot: Path,
    snapshot_sha256: str,
    build: dict[str, Any],
    environments: dict[str, dict[str, Any]],
    timeout_sec: int,
    energy_tol: float,
    observable_tol: float,
    row_numeric_tol: float,
) -> dict[str, Any]:
    order = ("control", "candidate") if pair_index % 2 == 0 else (
        "candidate",
        "control",
    )
    arms: dict[str, dict[str, Any]] = {}
    for arm in order:
        arms[arm] = execute_workflow(
            manifest=manifest,
            case=case,
            arm=arm,
            run_kind="pair",
            run_index=pair_index + 1,
            executable_snapshot=executable_snapshot,
            snapshot_sha256=snapshot_sha256,
            build=build,
            run_dir=(
                output_root
                / case.name
                / f"pair_{pair_index + 1:02d}"
                / arm
            ),
            environment_info=environments[arm],
            timeout_sec=timeout_sec,
            energy_tol=energy_tol,
            observable_tol=observable_tol,
            row_numeric_tol=row_numeric_tol,
        )
        print(
            f"{case.name} pair={pair_index + 1} arm={arm} "
            f"scratch_elapsed={arms[arm]['elapsed_sec']:.3f}s",
            flush=True,
        )
    comparison = _compare_arms(
        case,
        arms["control"],
        arms["candidate"],
        energy_tol=energy_tol,
        observable_tol=observable_tol,
        row_numeric_tol=row_numeric_tol,
    )
    return {
        "pair_index": pair_index + 1,
        "execution_order": list(order),
        "arms": arms,
        "control_candidate_comparison": comparison,
    }


def command_run(args: argparse.Namespace) -> int:
    if args.output_root.exists():
        raise BenchmarkError(f"refusing to reuse output root: {args.output_root}")
    if args.pairs <= 0 or args.bootstrap_samples <= 0:
        raise BenchmarkError("pair and bootstrap sample counts must be positive")
    case_name = normalize_case_name(args.case)
    manifest = oracle.load_manifest(args.manifest)
    selected = oracle.select_cases(manifest, [case_name])
    if len(selected) != 1:
        raise BenchmarkError("HFB1023 benchmark requires exactly one selected case")
    case = selected[0]
    pass_policies = {
        pass_name: resolve_pass_policy(case, pass_name, args.gpu_mode)
        for pass_name, _ in oracle.PASS_DEFINITIONS
    }

    args.output_root.mkdir(parents=True)
    build = oracle._verified_build_provenance(
        args.gpu_exe.resolve(),
        "gpu",
        allow_unverified=args.allow_unverified_build_provenance,
    )
    executable_snapshot, snapshot_sha256 = snapshot_executable(
        args.gpu_exe, args.output_root, build
    )
    environments = build_arm_environments(
        omp_threads=args.omp_threads, gpu_mode=args.gpu_mode
    )
    timeout_sec = args.timeout if args.timeout is not None else case.timeout_sec
    source_start = oracle._current_source_provenance()

    warmups: dict[str, dict[str, Any]] = {}
    for arm in ("control", "candidate"):
        warmups[arm] = execute_workflow(
            manifest=manifest,
            case=case,
            arm=arm,
            run_kind="warmup",
            run_index=1,
            executable_snapshot=executable_snapshot,
            snapshot_sha256=snapshot_sha256,
            build=build,
            run_dir=args.output_root / case.name / "warmup" / arm,
            environment_info=environments[arm],
            timeout_sec=timeout_sec,
            energy_tol=args.energy_tol,
            observable_tol=args.observable_tol,
            row_numeric_tol=args.row_numeric_tol,
        )
        print(
            f"{case.name} warmup arm={arm} "
            f"scratch_elapsed={warmups[arm]['elapsed_sec']:.3f}s",
            flush=True,
        )
    warmup_comparison = _compare_arms(
        case,
        warmups["control"],
        warmups["candidate"],
        energy_tol=args.energy_tol,
        observable_tol=args.observable_tol,
        row_numeric_tol=args.row_numeric_tol,
    )

    pairs = [
        _run_pair(
            case=case,
            pair_index=pair_index,
            output_root=args.output_root,
            manifest=manifest,
            executable_snapshot=executable_snapshot,
            snapshot_sha256=snapshot_sha256,
            build=build,
            environments=environments,
            timeout_sec=timeout_sec,
            energy_tol=args.energy_tol,
            observable_tol=args.observable_tol,
            row_numeric_tol=args.row_numeric_tol,
        )
        for pair_index in range(args.pairs)
    ]
    control_samples = [
        item["arms"]["control"]["elapsed_sec"] for item in pairs
    ]
    candidate_samples = [
        item["arms"]["candidate"]["elapsed_sec"] for item in pairs
    ]
    gate = evaluate_promotion_gate(
        control_samples,
        candidate_samples,
        bootstrap_samples=args.bootstrap_samples,
        seed=args.seed,
    )
    source_end = oracle._current_source_provenance()
    source_unchanged = source_start == source_end
    snapshot_final_sha256 = oracle.file_sha256(executable_snapshot)
    snapshot_unchanged = snapshot_final_sha256 == snapshot_sha256
    campaign_reasons: list[str] = []
    if build.get("status") != "verified":
        campaign_reasons.append("unverified_build_provenance")
    if args.gpu_mode != "required":
        campaign_reasons.append("gpu_mode_not_required")
    if not source_unchanged:
        campaign_reasons.append("source_changed_during_campaign")
    if not snapshot_unchanged:
        campaign_reasons.append("executable_snapshot_changed_during_campaign")
    if not gate["passed"]:
        campaign_reasons.extend(gate["reasons"])
    passed = not campaign_reasons
    summary = {
        "schema": SCHEMA,
        "passed": passed,
        "promoted": passed,
        "reasons": campaign_reasons,
        "case": case.name,
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "build": build,
        "executable": {
            "source_path": str(args.gpu_exe.resolve()),
            "snapshot_path": str(executable_snapshot),
            "snapshot_sha256": snapshot_sha256,
            "snapshot_final_sha256": snapshot_final_sha256,
            "snapshot_unchanged": snapshot_unchanged,
        },
        "runtime_accelerator": oracle._runtime_accelerator_provenance(),
        "environment_contract": environments["contract"],
        "pass_policies": pass_policies,
        "timing_policy": {
            "workflow": "scratch_timed_restart_validation",
            "timed_passes": ["pass1"],
            "untimed_validation_passes": ["pass2"],
            "restart_elapsed_excluded_from_samples": True,
            "warmups_per_arm": 1,
            "pair_count": args.pairs,
            "alternating_pair_order": True,
            "fresh_subprocess_per_pass": True,
            "solver_subprocess_time_only": True,
            "gpu_mode": args.gpu_mode,
            "omp_threads": args.omp_threads,
            "bootstrap_samples": args.bootstrap_samples,
            "bootstrap_seed": args.seed,
            "owner_marker_required_on_candidate_passes": ["pass1"],
            "owner_marker_forbidden_on_control_passes": ["pass1"],
            "owner_marker_not_required_on_passes": ["pass2"],
            "owner_environment_ab_passes": ["pass1"],
            "owner_environment_forced_off_passes": ["pass2"],
        },
        "warmups": warmups,
        "warmup_control_candidate_comparison": warmup_comparison,
        "pairs": pairs,
        "samples": {
            "control": control_samples,
            "candidate": candidate_samples,
        },
        "promotion_gate": gate,
        "source_unchanged": source_unchanged,
        "campaign_start_source": source_start,
        "campaign_end_source": source_end,
    }
    _write_json(args.output_root / "benchmark_summary.json", summary)
    return 0 if passed else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=oracle.DEFAULT_MANIFEST)
    parser.add_argument("--case", default=DEFAULT_CASE)
    parser.add_argument("--gpu-exe", type=Path, default=oracle.DEFAULT_GPU_EXE)
    parser.add_argument("--output-root", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--timeout", type=int)
    parser.add_argument("--omp-threads", type=int, default=4)
    parser.add_argument("--gpu-mode", choices=("auto", "required"), default="required")
    parser.add_argument("--pairs", type=int, default=DEFAULT_PAIRS)
    parser.add_argument(
        "--bootstrap-samples", type=int, default=DEFAULT_BOOTSTRAP_SAMPLES
    )
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED)
    parser.add_argument("--energy-tol", type=float, default=oracle.DEFAULT_ENERGY_TOL)
    parser.add_argument(
        "--observable-tol", type=float, default=oracle.DEFAULT_OBSERVABLE_TOL
    )
    parser.add_argument(
        "--row-numeric-tol", type=float, default=oracle.DEFAULT_ROW_NUMERIC_TOL
    )
    parser.add_argument("--allow-unverified-build-provenance", action="store_true")
    parser.set_defaults(func=command_run)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return int(args.func(args))
    except (BenchmarkError, oracle.OracleError, OSError, ValueError) as exc:
        print(f"HFB1023 owner benchmark error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
