#!/usr/bin/env python3
"""Run one bounded, provenance-complete HFBTHO GPU experiment.

The experiment description is declarative JSON.  Commands never execute in the
source tree: ``{repo}`` and ``{run}`` placeholders resolve to absolute paths,
while every subprocess has the unique experiment directory as its working
directory.  GPU commands share the repository-wide review lock unless the
invoked campaign is itself a recognized lock owner.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable, Mapping, Sequence


ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import gogny_truth_set  # noqa: E402
import hfbtho_build_manifest  # noqa: E402
import hfbtho_reference16_oracle as oracle  # noqa: E402


SCHEMA = "hfbtho.gpu-experiment.v1"
SPEC_SCHEMA_VERSION = 1
DEFAULT_EVIDENCE_ROOT = ROOT / "evidence" / "experiments"
DEFAULT_LEDGER = ROOT / "metadata" / "gpu_experiment_ledger.jsonl"
EXPERIMENT_ID_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,95}$")
GATES = tuple(f"T{index}" for index in range(8))
MAX_COMMAND_TIMEOUT_SEC = 24 * 60 * 60
LOCK_OWNING_TOOLS = frozenset(
    {
        "gogny_truth_set.py",
        "hfbtho_gpu_fault_campaign.py",
        "hfbtho_hfb1023_owner_benchmark.py",
        "hfbtho_reference16_benchmark.py",
        "hfbtho_reference16_oracle.py",
    }
)


class ExperimentError(RuntimeError):
    """The experiment specification or execution contract is invalid."""


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def canonical_digest(value: object) -> str:
    return hfbtho_build_manifest.canonical_digest(value)


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def atomic_write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    try:
        temporary.write_text(
            json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8"
        )
        os.replace(temporary, path)
    finally:
        if temporary.exists():
            temporary.unlink()


def append_jsonl(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+", encoding="utf-8") as handle:
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            handle.seek(0, os.SEEK_END)
            handle.write(json.dumps(value, sort_keys=True) + "\n")
            handle.flush()
            os.fsync(handle.fileno())
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


def _git(*arguments: str) -> bytes:
    completed = subprocess.run(
        ["git", *arguments],
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if completed.returncode != 0:
        detail = completed.stderr.decode("utf-8", errors="replace").strip()
        raise ExperimentError(f"git {' '.join(arguments)} failed: {detail}")
    return completed.stdout


def git_commit() -> str:
    return _git("rev-parse", "--verify", "HEAD^{commit}").decode("ascii").strip()


def source_provenance() -> dict[str, object]:
    """Hash tracked changes and non-ignored untracked files without modifying Git."""
    commit = git_commit()
    status = _git("status", "--porcelain=v1", "-z", "--untracked-files=all")
    diff = _git("diff", "--binary", "HEAD", "--")
    untracked_raw = _git("ls-files", "--others", "--exclude-standard", "-z", "--")
    untracked: list[dict[str, object]] = []
    for raw in untracked_raw.split(b"\0"):
        if not raw:
            continue
        relative = raw.decode("utf-8", errors="strict")
        path = ROOT / relative
        if path.is_symlink():
            payload = os.readlink(path).encode("utf-8")
            kind = "symlink"
        elif path.is_file():
            payload = path.read_bytes()
            kind = "file"
        else:
            raise ExperimentError(f"unsupported untracked source path: {relative}")
        untracked.append(
            {
                "path": relative,
                "kind": kind,
                "bytes": len(payload),
                "sha256": hashlib.sha256(payload).hexdigest(),
            }
        )
    patch_payload = {
        "commit": commit,
        "status_sha256": hashlib.sha256(status).hexdigest(),
        "tracked_diff_sha256": hashlib.sha256(diff).hexdigest(),
        "untracked": untracked,
    }
    return {
        **patch_payload,
        "dirty": bool(status),
        "dirty_patch_fingerprint": canonical_digest(patch_payload),
    }


def _require_mapping(value: object, label: str) -> dict[str, Any]:
    if not isinstance(value, dict) or any(not isinstance(key, str) for key in value):
        raise ExperimentError(f"{label} must be a JSON object with string keys")
    return dict(value)


def _require_string(value: object, label: str, *, maximum: int = 1000) -> str:
    if not isinstance(value, str) or not value.strip() or len(value) > maximum:
        raise ExperimentError(f"{label} must be a nonempty string of at most {maximum} characters")
    if "\x00" in value:
        raise ExperimentError(f"{label} contains a NUL byte")
    return value


def _require_positive_number(
    value: object, label: str, *, maximum: float = MAX_COMMAND_TIMEOUT_SEC
) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ExperimentError(f"{label} must be a positive number")
    result = float(value)
    if not 0.0 < result <= maximum:
        raise ExperimentError(f"{label} must be in the range (0, {maximum}]")
    return result


def _safe_relative_path(value: object, label: str) -> str:
    text = _require_string(value, label, maximum=500)
    path = Path(text)
    if path.is_absolute() or not path.parts or any(part in {"", ".", ".."} for part in path.parts):
        raise ExperimentError(f"{label} must be a safe relative path")
    return path.as_posix()


def _expanded(value: str, run_dir: Path) -> str:
    return value.replace("{repo}", str(ROOT)).replace("{run}", str(run_dir))


def _resolve_command_executable(argv: Sequence[str], environment: Mapping[str, str]) -> Path | None:
    command = argv[0]
    if os.sep in command:
        candidate = Path(command)
        if not candidate.is_absolute():
            candidate = ROOT / candidate
        candidate = candidate.resolve()
        return candidate if candidate.is_file() else None
    found = shutil.which(command, path=environment.get("PATH"))
    return Path(found).resolve() if found else None


def _command_lock_owner(argv: Sequence[str]) -> str:
    for token in argv[:3]:
        name = Path(token).name
        if name in LOCK_OWNING_TOOLS:
            return name
    return ""


def _validate_environment(
    raw: object, *, kind: str, gpu_mode: str, audit_path: Path
) -> tuple[dict[str, str], dict[str, str]]:
    supplied = _require_mapping(raw, "command env") if raw is not None else {}
    normalized: dict[str, str] = {}
    for key, value in supplied.items():
        if not key or not isinstance(value, str) or "\x00" in key or "\x00" in value:
            raise ExperimentError("command environment keys and values must be NUL-free strings")
        normalized[key] = value

    hfbtho_overrides = {
        key: value for key, value in normalized.items() if key.startswith("HFBTHO_")
    }
    if kind == "cpu" and hfbtho_overrides:
        raise ExperimentError("CPU experiment commands may not supply HFBTHO_* overrides")
    if kind == "gpu":
        try:
            oracle._validate_gpu_env_overrides(hfbtho_overrides)
        except oracle.OracleError as exc:
            raise ExperimentError(str(exc)) from exc

    environment = dict(os.environ)
    sanitized = sorted(key for key in environment if key.startswith("HFBTHO_"))
    for key in sanitized:
        environment.pop(key, None)
    environment.update(normalized)
    if kind == "cpu":
        environment["HFBTHO_GPU_MODE"] = "off"
    else:
        environment["HFBTHO_GPU_MODE"] = gpu_mode
        environment["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
    delta = dict(sorted(normalized.items()))
    delta["HFBTHO_GPU_MODE"] = environment["HFBTHO_GPU_MODE"]
    if kind == "gpu":
        delta["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
    return environment, {
        "delta": dict(sorted(delta.items())),
        "sanitized_ambient_hfbtho_keys": sanitized,
    }


def validate_spec(raw: object) -> dict[str, Any]:
    spec = _require_mapping(raw, "experiment specification")
    allowed = {
        "schema_version",
        "experiment_id",
        "experiment_kind",
        "hypothesis",
        "target",
        "base_commit",
        "predecessor_winner",
        "budget",
        "inputs",
        "commands",
        "artifacts",
    }
    unknown = sorted(set(spec) - allowed)
    if unknown:
        raise ExperimentError(f"unknown experiment specification keys: {', '.join(unknown)}")
    if spec.get("schema_version") != SPEC_SCHEMA_VERSION:
        raise ExperimentError(f"schema_version must be {SPEC_SCHEMA_VERSION}")
    experiment_id = _require_string(spec.get("experiment_id"), "experiment_id", maximum=96)
    if EXPERIMENT_ID_RE.fullmatch(experiment_id) is None:
        raise ExperimentError("experiment_id must match [a-z0-9][a-z0-9._-]{0,95}")
    experiment_kind = spec.get("experiment_kind", "candidate")
    if experiment_kind not in {"baseline", "profile", "candidate"}:
        raise ExperimentError(
            "experiment_kind must be baseline, profile, or candidate"
        )
    hypothesis = _require_string(spec.get("hypothesis"), "hypothesis", maximum=1000)
    base_commit = _require_string(spec.get("base_commit"), "base_commit", maximum=64)
    target = _require_mapping(spec.get("target"), "target")
    if set(target) != {"case", "pass", "stage"}:
        raise ExperimentError("target must contain exactly case, pass, and stage")
    for key in ("case", "stage"):
        target[key] = _require_string(target[key], f"target.{key}", maximum=128)
    if target["pass"] not in {"pass1", "pass2", "both", "not_applicable"}:
        raise ExperimentError("target.pass must be pass1, pass2, both, or not_applicable")

    predecessor = spec.get("predecessor_winner")
    if predecessor is not None:
        predecessor = _require_string(predecessor, "predecessor_winner", maximum=128)
    budget = _require_mapping(spec.get("budget"), "budget")
    if set(budget) != {"max_wall_seconds"}:
        raise ExperimentError("budget must contain exactly max_wall_seconds")
    max_wall = _require_positive_number(budget["max_wall_seconds"], "budget.max_wall_seconds")

    inputs_raw = spec.get("inputs", [])
    if not isinstance(inputs_raw, list):
        raise ExperimentError("inputs must be a JSON array")
    inputs = [_safe_relative_path(value, f"inputs[{index}]") for index, value in enumerate(inputs_raw)]
    if len(set(inputs)) != len(inputs):
        raise ExperimentError("inputs contains duplicates")

    artifacts_raw = spec.get("artifacts", [])
    if not isinstance(artifacts_raw, list):
        raise ExperimentError("artifacts must be a JSON array")
    artifacts = [
        _safe_relative_path(value, f"artifacts[{index}]")
        for index, value in enumerate(artifacts_raw)
    ]
    if len(set(artifacts)) != len(artifacts):
        raise ExperimentError("artifacts contains duplicates")

    commands_raw = spec.get("commands")
    if not isinstance(commands_raw, list) or not commands_raw:
        raise ExperimentError("commands must be a nonempty JSON array")
    commands: list[dict[str, Any]] = []
    names: set[str] = set()
    previous_gate = -1
    for index, raw_command in enumerate(commands_raw):
        command = _require_mapping(raw_command, f"commands[{index}]")
        allowed_command = {
            "name",
            "gate",
            "kind",
            "argv",
            "timeout_seconds",
            "env",
            "gpu_mode",
            "lock",
            "expected_exit_codes",
        }
        unknown_command = sorted(set(command) - allowed_command)
        if unknown_command:
            raise ExperimentError(
                f"commands[{index}] has unknown keys: {', '.join(unknown_command)}"
            )
        name = _require_string(command.get("name"), f"commands[{index}].name", maximum=96)
        if EXPERIMENT_ID_RE.fullmatch(name) is None or name in names:
            raise ExperimentError(f"commands[{index}].name is invalid or duplicated")
        names.add(name)
        gate = command.get("gate")
        if gate not in GATES:
            raise ExperimentError(f"commands[{index}].gate must be one of {', '.join(GATES)}")
        gate_index = GATES.index(gate)
        if gate_index < previous_gate:
            raise ExperimentError("command gates must be nondecreasing")
        previous_gate = gate_index
        kind = command.get("kind")
        if kind not in {"cpu", "gpu"}:
            raise ExperimentError(f"commands[{index}].kind must be cpu or gpu")
        argv_raw = command.get("argv")
        if not isinstance(argv_raw, list) or not argv_raw:
            raise ExperimentError(f"commands[{index}].argv must be a nonempty array")
        argv = [
            _require_string(value, f"commands[{index}].argv[{item}]", maximum=4096)
            for item, value in enumerate(argv_raw)
        ]
        timeout = _require_positive_number(
            command.get("timeout_seconds"), f"commands[{index}].timeout_seconds"
        )
        gpu_mode = command.get("gpu_mode", "required")
        if kind == "gpu" and gpu_mode not in {"auto", "required"}:
            raise ExperimentError(f"commands[{index}].gpu_mode must be auto or required")
        if kind == "cpu" and "gpu_mode" in command:
            raise ExperimentError(f"commands[{index}] CPU command may not set gpu_mode")
        lock = command.get("lock", "runner")
        if kind == "gpu" and lock not in {"runner", "command"}:
            raise ExperimentError(f"commands[{index}].lock must be runner or command")
        if kind == "cpu" and "lock" in command:
            raise ExperimentError(f"commands[{index}] CPU command may not set lock")
        expected_raw = command.get("expected_exit_codes", [0])
        if (
            not isinstance(expected_raw, list)
            or not expected_raw
            or any(isinstance(value, bool) or not isinstance(value, int) for value in expected_raw)
        ):
            raise ExperimentError(
                f"commands[{index}].expected_exit_codes must be a nonempty integer array"
            )
        expected = sorted(set(expected_raw))
        commands.append(
            {
                "name": name,
                "gate": gate,
                "kind": kind,
                "argv": argv,
                "timeout_seconds": timeout,
                "env": _require_mapping(command.get("env", {}), f"commands[{index}].env"),
                "gpu_mode": gpu_mode if kind == "gpu" else "off",
                "lock": lock if kind == "gpu" else "none",
                "expected_exit_codes": expected,
            }
        )

    return {
        "schema_version": SPEC_SCHEMA_VERSION,
        "experiment_id": experiment_id,
        "experiment_kind": experiment_kind,
        "hypothesis": hypothesis,
        "target": target,
        "base_commit": base_commit,
        "predecessor_winner": predecessor,
        "budget": {"max_wall_seconds": max_wall},
        "inputs": inputs,
        "commands": commands,
        "artifacts": artifacts,
    }


def load_spec(path: Path) -> dict[str, Any]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise ExperimentError(f"unable to read experiment specification: {exc}") from exc
    return validate_spec(raw)


def input_inventory(paths: Iterable[str]) -> list[dict[str, object]]:
    inventory: list[dict[str, object]] = []
    for relative in paths:
        path = (ROOT / relative).resolve()
        try:
            path.relative_to(ROOT.resolve())
        except ValueError as exc:
            raise ExperimentError(f"input escapes repository: {relative}") from exc
        if not path.is_file() or path.is_symlink():
            raise ExperimentError(f"input is not a regular file: {relative}")
        inventory.append(
            {
                "path": relative,
                "bytes": path.stat().st_size,
                "sha256": file_sha256(path),
            }
        )
    return inventory


def accelerator_snapshot() -> dict[str, object]:
    return oracle._runtime_accelerator_provenance()


def _run_command(
    command: Mapping[str, Any],
    run_dir: Path,
    remaining_budget: float,
) -> dict[str, object]:
    command_dir = run_dir / "commands" / str(command["name"])
    command_dir.mkdir(parents=True, exist_ok=False)
    audit_path = command_dir / "gpu_audit.jsonl"
    argv = [_expanded(value, run_dir) for value in command["argv"]]
    expanded_env = {
        key: _expanded(value, run_dir) for key, value in command["env"].items()
    }
    environment, environment_record = _validate_environment(
        expanded_env,
        kind=str(command["kind"]),
        gpu_mode=str(command["gpu_mode"]),
        audit_path=audit_path,
    )
    executable = _resolve_command_executable(argv, environment)
    if executable is None:
        raise ExperimentError(f"{command['name']}: command executable was not found: {argv[0]}")
    executable_record = {
        "path": str(executable),
        "bytes": executable.stat().st_size,
        "sha256": file_sha256(executable),
    }
    lock_owner = _command_lock_owner(argv)
    if command["kind"] == "gpu" and command["lock"] == "command" and not lock_owner:
        raise ExperimentError(
            f"{command['name']}: lock=command requires a recognized lock-owning campaign"
        )
    if command["kind"] == "gpu" and command["lock"] == "runner" and lock_owner:
        raise ExperimentError(
            f"{command['name']}: {lock_owner} owns its GPU lock; set lock=command"
        )

    timeout = min(float(command["timeout_seconds"]), remaining_budget)
    if timeout <= 0.0:
        raise ExperimentError("experiment wall-time budget was exhausted")
    stdout_path = command_dir / "stdout.log"
    stderr_path = command_dir / "stderr.log"
    started_at = utc_now()
    started = time.monotonic()
    timed_out = False
    lock_wait = 0.0

    def execute() -> int:
        nonlocal timed_out
        try:
            with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
                completed = subprocess.run(
                    argv,
                    cwd=run_dir,
                    env=environment,
                    stdout=stdout,
                    stderr=stderr,
                    timeout=timeout,
                    check=False,
                )
            return int(completed.returncode)
        except subprocess.TimeoutExpired:
            timed_out = True
            return 124

    if command["kind"] == "gpu" and command["lock"] == "runner":
        with gogny_truth_set.gpu_execution_lock(
            "gpu-default", gogny_truth_set.DEFAULT_GPU_LOCK_PATH
        ) as waited:
            lock_wait = float(waited)
            return_code = execute()
    else:
        return_code = execute()

    elapsed = time.monotonic() - started
    passed = return_code in command["expected_exit_codes"] and not timed_out
    output_inventory = {
        name: {
            "path": str(path),
            "bytes": path.stat().st_size,
            "sha256": file_sha256(path),
        }
        for name, path in (("stdout", stdout_path), ("stderr", stderr_path))
    }
    return {
        "name": command["name"],
        "gate": command["gate"],
        "kind": command["kind"],
        "argv": argv,
        "timeout_seconds": timeout,
        "expected_exit_codes": command["expected_exit_codes"],
        "return_code": return_code,
        "timed_out": timed_out,
        "passed": passed,
        "started_at": started_at,
        "ended_at": utc_now(),
        "elapsed_seconds": elapsed,
        "gpu_lock_policy": command["lock"],
        "gpu_lock_owner": lock_owner or ("runner" if command["kind"] == "gpu" else ""),
        "gpu_lock_wait_seconds": lock_wait,
        "environment": environment_record,
        "environment_digest": canonical_digest(environment_record),
        "executable": executable_record,
        "outputs": output_inventory,
        "audit": {
            "path": str(audit_path),
            "present": audit_path.is_file(),
            "sha256": file_sha256(audit_path) if audit_path.is_file() else "",
        },
    }


def artifact_inventory(run_dir: Path, artifacts: Iterable[str]) -> list[dict[str, object]]:
    inventory: list[dict[str, object]] = []
    for relative in artifacts:
        path = (run_dir / relative).resolve()
        try:
            path.relative_to(run_dir.resolve())
        except ValueError as exc:
            raise ExperimentError(f"artifact escapes run directory: {relative}") from exc
        present = path.is_file() and not path.is_symlink()
        inventory.append(
            {
                "path": relative,
                "present": present,
                "bytes": path.stat().st_size if present else 0,
                "sha256": file_sha256(path) if present else "",
            }
        )
    return inventory


def run_experiment(
    spec: Mapping[str, Any],
    *,
    evidence_root: Path = DEFAULT_EVIDENCE_ROOT,
    ledger_path: Path = DEFAULT_LEDGER,
) -> tuple[int, dict[str, object]]:
    current_commit = git_commit()
    try:
        resolved_base = _git("rev-parse", "--verify", f"{spec['base_commit']}^{{commit}}").decode(
            "ascii"
        ).strip()
    except ExperimentError as exc:
        raise ExperimentError(f"base_commit is not a valid commit: {spec['base_commit']}") from exc
    if resolved_base != current_commit:
        raise ExperimentError(
            f"base_commit {resolved_base} does not match current HEAD {current_commit}"
        )

    run_dir = (evidence_root / str(spec["experiment_id"])).resolve()
    if run_dir.exists():
        raise ExperimentError(f"experiment directory already exists: {run_dir}")
    run_dir.mkdir(parents=True)
    started_at = utc_now()
    started = time.monotonic()
    results: list[dict[str, object]] = []
    failure_reason = ""

    provenance = source_provenance()
    inputs = input_inventory(spec["inputs"])
    atomic_write_json(run_dir / "spec.resolved.json", spec)
    for command in spec["commands"]:
        remaining = float(spec["budget"]["max_wall_seconds"]) - (time.monotonic() - started)
        if remaining <= 0.0:
            failure_reason = "experiment_wall_time_budget_exhausted"
            break
        try:
            result = _run_command(command, run_dir, remaining)
        except (ExperimentError, OSError) as exc:
            failure_reason = f"{command['name']}: {exc}"
            break
        results.append(result)
        if not result["passed"]:
            failure_reason = (
                f"{command['name']}: return_code={result['return_code']} "
                f"timed_out={result['timed_out']}"
            )
            break

    artifacts = artifact_inventory(run_dir, spec["artifacts"])
    missing_artifacts = [item["path"] for item in artifacts if not item["present"]]
    if not failure_reason and missing_artifacts:
        failure_reason = f"missing_declared_artifacts:{','.join(missing_artifacts)}"
    passed = not failure_reason and len(results) == len(spec["commands"])
    if not passed:
        verdict = "rejected"
    elif spec["experiment_kind"] == "candidate":
        verdict = "candidate_passed_gates"
    else:
        verdict = "measured"
    summary: dict[str, object] = {
        "schema": SCHEMA,
        "experiment_id": spec["experiment_id"],
        "experiment_kind": spec["experiment_kind"],
        "hypothesis": spec["hypothesis"],
        "target": spec["target"],
        "base_commit": resolved_base,
        "predecessor_winner": spec["predecessor_winner"],
        "started_at": started_at,
        "ended_at": utc_now(),
        "elapsed_seconds": time.monotonic() - started,
        "budget": spec["budget"],
        "source": provenance,
        "source_digest": canonical_digest(provenance),
        "inputs": inputs,
        "inputs_digest": canonical_digest(inputs),
        "accelerator": accelerator_snapshot(),
        "commands": results,
        "artifacts": artifacts,
        "passed": passed,
        "verdict": verdict,
        "failure_reason": failure_reason,
        "run_dir": str(run_dir),
    }
    summary_path = run_dir / "summary.json"
    atomic_write_json(summary_path, summary)
    summary_sha256 = file_sha256(summary_path)
    append_jsonl(
        ledger_path,
        {
            "schema": SCHEMA,
            "experiment_id": spec["experiment_id"],
            "experiment_kind": spec["experiment_kind"],
            "hypothesis": spec["hypothesis"],
            "target": spec["target"],
            "base_commit": resolved_base,
            "dirty_patch_fingerprint": provenance["dirty_patch_fingerprint"],
            "predecessor_winner": spec["predecessor_winner"],
            "verdict": summary["verdict"],
            "failure_reason": failure_reason,
            "elapsed_seconds": summary["elapsed_seconds"],
            "summary_path": str(summary_path),
            "summary_sha256": summary_sha256,
            "recorded_at": utc_now(),
        },
    )
    return (0 if passed else 1), summary


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("spec", type=Path, help="Version-1 JSON experiment specification.")
    parser.add_argument("--evidence-root", type=Path, default=DEFAULT_EVIDENCE_ROOT)
    parser.add_argument("--ledger", type=Path, default=DEFAULT_LEDGER)
    parser.add_argument(
        "--validate-only",
        action="store_true",
        help="Validate and print the normalized specification without executing commands.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        spec = load_spec(args.spec)
        if args.validate_only:
            print(json.dumps(spec, indent=2, sort_keys=True))
            return 0
        status, summary = run_experiment(
            spec,
            evidence_root=args.evidence_root,
            ledger_path=args.ledger,
        )
        print(json.dumps(summary, indent=2, sort_keys=True))
        return status
    except ExperimentError as exc:
        print(f"GPU experiment error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
