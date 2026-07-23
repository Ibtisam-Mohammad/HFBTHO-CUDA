#!/usr/bin/env python3
"""Run and summarize Gogny truth-set cases one by one.

The first job of the Gogny residency branch is to make every future timing
claim reproducible.  This tool keeps the mechanics boring on purpose: copy one
namelist into an isolated run directory, launch one executable, sample GPU
state, parse the standard HFBTHO output, and write machine-readable summaries.
"""

from __future__ import annotations

import argparse
import contextlib
import csv
import fcntl
import hashlib
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable

import hfbtho_build_manifest


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_GPU_EXE = ROOT / "code" / "src" / "hfbtho_gpu"
DEFAULT_CPU_EXE = ROOT / "code" / "src" / "hfbtho_cpu"
# Backward-compatible name used by existing callers/tests: --exe is the GPU
# executable, while cpu-gogny is routed through DEFAULT_CPU_EXE.
DEFAULT_EXE = DEFAULT_GPU_EXE
DEFAULT_OUTPUT_ROOT = ROOT / "audit_runs" / f"gogny_truth_set_{datetime.now(timezone.utc):%Y%m%d}"
DEFAULT_REFERENCE_CATALOG = ROOT / "tools" / "gogny_reference_catalog.json"
DEFAULT_GPU_LOCK_PATH = Path("/tmp/hfbtho-review-gpu.lock")
RUN_OUTPUT_ARTIFACTS = (
    "hfbtho_executable.snapshot",
    "hfbtho.out",
    "thoout.dat",
    "hfbtho_output.hel",
    "run.log",
    "stderr.log",
    "gpu_samples.csv",
    "summary.tsv",
    "transfer_summary.tsv",
    "gpu_profile_summary.tsv",
    "current_rows_physics.txt",
    "reference_rows_physics.txt",
)


@dataclass
class CaseSpec:
    name: str
    namelist: Path
    description: str
    tags: tuple[str, ...] = field(default_factory=tuple)
    timeout_sec: int = 900
    plan_mode: str | None = None
    reference_root: Path | None = None
    extra_env: tuple[tuple[str, str], ...] = field(default_factory=tuple)
    compare_rows: bool | None = None
    seed_from_case: str | None = None
    seed_file: str = "hfbtho_output.hel"
    seed_from_reference_root: bool = False


@dataclass(frozen=True)
class ReferenceSpec:
    case: str
    reference_root: Path
    compare_rows: bool = True
    note: str = ""


@dataclass(frozen=True)
class PlannedRun:
    case: CaseSpec
    mode: str
    reference_root: Path | None
    extra_env: tuple[tuple[str, str], ...]
    compare_rows: bool
    profile: str
    note: str
    capability_class: str
    support_tier: str
    fallback_expected: bool
    fallback_reason: str
    planner_source: str


@dataclass(frozen=True)
class CoverageTarget:
    category: str
    target: str
    description: str


DEFAULT_CASES: tuple[CaseSpec, ...] = (
    CaseSpec(
        name="cr50_d1s_n08_nocoul",
        namelist=ROOT / "code" / "tests" / "gogny_5_Cr50.dat",
        description="Small even-even D1S no-Coulomb smoke case",
        tags=("even-even", "zero-temp", "no-coulomb", "small"),
        timeout_sec=300,
    ),
    CaseSpec(
        name="dy152_d1s_n14_q20",
        namelist=ROOT / "code" / "tests" / "gogny_8_Dy152.dat",
        description="Deformed constrained D1S case",
        tags=("even-even", "constrained", "deformed", "medium"),
        timeout_sec=1200,
    ),
    CaseSpec(
        name="sn120_d1s_n20_nocoul",
        namelist=ROOT / "data" / "hfbtho_NAMELIST_Sn120_N20_gogny.dat",
        description="Large even-even D1S no-Coulomb performance target",
        tags=("even-even", "zero-temp", "no-coulomb", "large", "performance"),
        timeout_sec=2400,
    ),
    CaseSpec(
        name="pb208_d1s_n12_coul_gauss",
        namelist=ROOT / "code" / "tests" / "gogny_12_Pb208.dat",
        description="Heavy D1S Coulomb-Gaussian case",
        tags=("even-even", "coulomb-gaussian", "heavy"),
        timeout_sec=1200,
    ),
)


GOGNY_FORCE_FAMILIES = frozenset(("D1", "D1P", "D1S", "D1N", "READ"))
STREAM4_ENV = (("HFBTHO_HFBDIAG_BATCH_STREAMS", "4"),)
STREAM4_BALANCED_ENV = (
    ("HFBTHO_HFBDIAG_BATCH_STREAMS", "4"),
    ("HFBTHO_HFBDIAG_BATCH_QUEUE_ALL", "1"),
    ("HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE", "1"),
)
STREAM8_ENV = (("HFBTHO_HFBDIAG_BATCH_STREAMS", "8"),)
STREAM8_BALANCED_ENV = (
    ("HFBTHO_HFBDIAG_BATCH_STREAMS", "8"),
    ("HFBTHO_HFBDIAG_BATCH_QUEUE_ALL", "1"),
    ("HFBTHO_HFBDIAG_BATCH_QUEUE_BALANCE", "1"),
)
LARGE_D1S_PROMOTED_ENV = (
    ("HFBTHO_GOGNY_LARGE_GPU_FIELD", "1"),
    ("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", "1"),
    ("HFBTHO_GOGNY_LARGE_FINAL_EXPECT", "1"),
    ("HFBTHO_GOGNY_LARGE_MIRROR_NONE_PROMOTED", "1"),
) + STREAM8_BALANCED_ENV
# HFB-423 promotes the guarded small-D1S icou=2 chain to source defaults.
# Campaign planning must not re-enable it through profile env, otherwise
# default-behavior evidence can be accidentally masked by launch-time switches.
ICOUP2_FINAL_EXPECT_ENV: tuple[tuple[str, str], ...] = ()
ICOUM4_COULGAUSS_RESIDENT_ENV = (
    ("HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT", "1"),
    ("HFBTHO_HFB314_TIMING_PROFILE", "1"),
    ("HFBTHO_HFB479_J_DEVICE_RKAK", "1"),
    ("HFBTHO_EXPECT_SKIP_ITER_J", "1"),
    ("HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET", "1"),
)
FORCE_FAMILY_FALLBACK_ENV = (
    ("HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT", "0"),
)
SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV = (
    ("HFBTHO_HFB471_SMALL_NOCOUL_FIELD_TAKEOVER", "1"),
    ("HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD", "1"),
    ("HFBTHO_HFB476_SMALL_NOCOUL_FINAL_EXPECT", "1"),
    ("HFBTHO_HFB478_J_FROM_RKAK", "1"),
    ("HFBTHO_HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET", "1"),
    ("HFBTHO_HFB479_J_DEVICE_RKAK", "1"),
    ("HFBTHO_EXPECT_SKIP_ITER_J", "1"),
    ("HFBTHO_HFB480_SMALL_NOCOUL_FINAL_METADATA", "1"),
    ("HFBTHO_HFB481_SMALL_NOCOUL_BULK_METADATA", "1"),
    ("HFBTHO_HFB482_SMALL_NOCOUL_BULK_FINAL_PACKET", "1"),
    ("HFBTHO_HFB483_SMALL_NOCOUL_FINAL_BRIN_D2D", "1"),
    ("HFBTHO_HFB484_SMALL_NOCOUL_FUSED_METADATA", "1"),
    ("HFBTHO_HFB487_SMALL_NOCOUL_SCALAR_METADATA", "1"),
    ("HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET", "1"),
    ("HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET", "1"),
)


DEFAULT_COVERAGE_TARGETS: tuple[CoverageTarget, ...] = (
    CoverageTarget("force-family", "D1", "Gogny finite-range force D1"),
    CoverageTarget("force-family", "D1p", "Gogny finite-range force D1p"),
    CoverageTarget("force-family", "D1S", "Gogny finite-range force D1S"),
    CoverageTarget("force-family", "D1N", "Gogny finite-range force D1N"),
    CoverageTarget("force-family", "READ", "User-supplied Gogny force read from input"),
    CoverageTarget("coulomb", "icou=-5", "Gogny Coulomb Gaussian branch icou=-5"),
    CoverageTarget("coulomb", "icou=-4", "Gogny Coulomb Gaussian branch icou=-4"),
    CoverageTarget("coulomb", "icou=-3", "Gogny Coulomb Gaussian branch icou=-3"),
    CoverageTarget("coulomb", "icou=-2", "Gogny Coulomb Gaussian branch icou=-2"),
    CoverageTarget("coulomb", "icou=-1", "Gogny Coulomb Gaussian branch icou=-1"),
    CoverageTarget("coulomb", "icou=0", "Gogny no-Coulomb branch"),
    CoverageTarget("coulomb", "icou=1", "Gogny Coulomb substitution branch icou=1"),
    CoverageTarget("coulomb", "icou=2", "Gogny Coulomb substitution branch icou=2"),
    CoverageTarget("physics-variant", "small-even-even", "Small even-even zero-temperature Gogny smoke case"),
    CoverageTarget("physics-variant", "large-even-even", "Large even-even zero-temperature Gogny performance case"),
    CoverageTarget("physics-variant", "deformed-constrained", "Constrained or deformed Gogny trajectory"),
    CoverageTarget("physics-variant", "neck-fission", "Neck, collective-inertia, or fission-fragment Gogny path"),
    CoverageTarget("physics-variant", "odd-neutron", "Odd-neutron or neutron-blocked Gogny case"),
    CoverageTarget("physics-variant", "odd-proton", "Odd-proton or proton-blocked Gogny case"),
    CoverageTarget("physics-variant", "odd-odd", "Odd-odd or proton-plus-neutron-blocked Gogny case"),
    CoverageTarget("physics-variant", "finite-temperature", "Finite-temperature Gogny occupations and entropy path"),
    CoverageTarget("physics-variant", "restart", "Gogny WEL/restart rehydration path"),
    CoverageTarget("physics-variant", "weak-pairing", "Weak-pairing or pairing-regularized Gogny path"),
    CoverageTarget("physics-variant", "tho-projection", "THO or particle-number projection Gogny workflow"),
    CoverageTarget("physics-variant", "final-observables", "Completed Gogny run with final observable comparison baseline"),
)


SUMMARY_FIELDS = (
    "case",
    "mode",
    "plan_profile",
    "plan_note",
    "capability_class",
    "support_tier",
    "fallback_expected",
    "fallback_reason",
    "device_ownership_observed",
    "device_ownership_markers",
    "device_ownership_evidence",
    "terminal_residency_iter",
    "terminal_field_iter",
    "terminal_brin_owner",
    "terminal_rkak_owner",
    "terminal_density_owner",
    "terminal_fields_owner",
    "terminal_broyden_owner",
    "terminal_field_path_owner",
    "terminal_field_source",
    "terminal_pack_fallback",
    "terminal_device_authority_observed",
    "terminal_device_authority_evidence",
    "structured_nonzero_pack_fallback_observed",
    "structured_nonzero_pack_fallback_markers",
    "structured_nonzero_pack_fallback_evidence",
    "fallback_observed",
    "fallback_markers",
    "fallback_evidence",
    "host_only_observed",
    "planner_source",
    "git_commit",
    "git_dirty",
    "executable_sha256",
    "executed_snapshot_path",
    "executed_snapshot_sha256",
    "manifest_binary_sha256",
    "build_manifest_path",
    "build_manifest_schema",
    "build_manifest_status",
    "build_manifest_reason",
    "build_manifest_override",
    "build_flavor",
    "build_config",
    "build_config_digest",
    "compiled_input_count",
    "compiled_inputs_digest",
    "build_recipe_input_count",
    "build_recipe_inputs_digest",
    "namelist_sha256",
    "run_env_delta",
    "run_env_delta_digest",
    "tracked_runtime_env",
    "tracked_runtime_env_digest",
    "reference_root",
    "rows_policy",
    "restart_seed_from_case",
    "restart_seed_policy",
    "restart_seed_source",
    "restart_seed_sha256",
    "status",
    "process_status",
    "solver_status",
    "start",
    "end",
    "elapsed_sec",
    "functional",
    "n_shells",
    "n_protons",
    "n_neutrons",
    "icou",
    "variant",
    "temperature_on",
    "temperature",
    "constraints_on",
    "blocking_on",
    "restart_file",
    "tho_on",
    "projection_on",
    "collective_inertia",
    "fission_fragments",
    "neck_on",
    "current_energy",
    "reference_energy",
    "energy_diff",
    "final_observable_diff",
    "final_observable_diff_reason",
    "current_rows",
    "reference_rows",
    "rows_physics_diff_status",
    "rows_physics_diff_reason",
    "gpu_samples",
    "gpu_active_pct",
    "gpu_active10_pct",
    "gpu_mean_util_pct",
    "gpu_max_util_pct",
    "gpu_min_mem_mib",
    "gpu_max_mem_mib",
    "gpu_mem_delta_mib",
    "gpu_burst_count",
    "gpu_longest_idle_samples",
    "gpu_shape",
    "gpu_lock_path",
    "gpu_lock_wait_sec",
    "transfer_h2d_mib",
    "transfer_d2h_mib",
    "transfer_time_sec",
    "top_transfer_1",
    "top_transfer_2",
    "top_transfer_3",
    "gpu_profile_time_sec",
    "top_gpu_profile_1",
    "top_gpu_profile_2",
    "top_gpu_profile_3",
    "run_dir",
)

NEAR_THRESHOLD_ROW_STATUS = "near_threshold_tail"
TERMINAL_ROW_ENERGY_TOL = 5.0e-6
NEAR_THRESHOLD_ROW_SI_MAX = 1.0e-7
NEAR_THRESHOLD_ROW_PAYLOAD_TOL = 5.0e-6
NEAR_THRESHOLD_ROW_DELTA_MAX = 25


TRUE_VALUES = frozenset(("1", "t", "true", "y", "yes", "on"))
FALSE_VALUES = frozenset(("0", "f", "false", "n", "no", "off"))
TRACKED_RUNTIME_ENV_PREFIXES = ("HFBTHO_", "CUDA_", "OMP_", "RUN_")

DEVICE_OWNERSHIP_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "resident_component_device",
        re.compile(
            r"^\[GOGNY_RESIDENCY\].*\b(?:field_path|brin|rkak|density|fields)\s*=\s*device\b",
            re.IGNORECASE,
        ),
    ),
    (
        "resident_broyden_gpu",
        re.compile(r"^\[GOGNY_RESIDENCY\].*\bbroyden\s*=\s*gpu\b", re.IGNORECASE),
    ),
)

HOST_OWNERSHIP_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "resident_component_host",
        re.compile(
            r"^\[GOGNY_RESIDENCY\].*\b(?:field_path|brin|rkak|density|fields)\s*=\s*(?:host|cpu)\b",
            re.IGNORECASE,
        ),
    ),
    (
        "resident_broyden_cpu",
        re.compile(r"^\[GOGNY_RESIDENCY\].*\bbroyden\s*=\s*cpu\b", re.IGNORECASE),
    ),
)

FALLBACK_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("explicit_fallback_marker", re.compile(r"\[[^\]]*FALLBACK[^\]]*\]", re.IGNORECASE)),
    (
        "fallback_transfer",
        re.compile(r"^\[GPU_AUDIT\].*\b[A-Za-z0-9_.-]*fallback[A-Za-z0-9_.-]*\b", re.IGNORECASE),
    ),
    (
        "fallback_taken",
        re.compile(r"\bfallback\s+(?:occurred|activated|switching|taken|used)\b", re.IGNORECASE),
    ),
    (
        "termcache_layout_fallback_status",
        re.compile(
            r"^\[HFB(?:982_PHASE2_TERMCACHE_U24|1021_PHASE2_TERMCACHE_U24_WORDPACK|1022_PHASE2_TERMCACHE_TEMPLATE_INTERN|1023_PHASE2_TERMORDER_OWNER|1024_PHASE2_KIND_CENSUS|1024_PHASE2_KIND2_ZERO_DIRECT(?:_OWNER)?)\].*\bstatus\s*=\s*fallback\b",
            re.IGNORECASE,
        ),
    ),
)


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def parsed_bool(value: str | None) -> bool | None:
    if value is None:
        return None
    normalized = value.strip().lower()
    if normalized in TRUE_VALUES:
        return True
    if normalized in FALSE_VALUES:
        return False
    return None


def sanitized_run_environment(
    env_delta: dict[str, str],
    ambient: dict[str, str] | None = None,
) -> tuple[dict[str, str], tuple[str, ...]]:
    """Build a child environment without inheriting solver HFBTHO switches."""
    source = os.environ if ambient is None else ambient
    removed = tuple(sorted(key for key in source if key.startswith("HFBTHO_")))
    env = {key: value for key, value in source.items() if not key.startswith("HFBTHO_")}
    env.update(env_delta)
    return env, removed


def tracked_runtime_environment(effective_env: dict[str, str]) -> dict[str, str]:
    return {
        key: value
        for key, value in sorted(effective_env.items())
        if key.startswith(TRACKED_RUNTIME_ENV_PREFIXES)
    }


def mode_uses_gpu(mode: str) -> bool:
    return mode != "cpu-gogny"


def executable_for_mode(mode: str, gpu_exe: Path, cpu_exe: Path) -> Path:
    return gpu_exe if mode_uses_gpu(mode) else cpu_exe


def clear_previous_run_outputs(run_dir: Path) -> None:
    """Remove only known solver/validator outputs before every process launch."""
    for name in RUN_OUTPUT_ARTIFACTS:
        path = run_dir / name
        if not path.exists() and not path.is_symlink():
            continue
        if path.is_dir() and not path.is_symlink():
            raise RuntimeError(f"validation output path is unexpectedly a directory: {path}")
        path.unlink()


@contextlib.contextmanager
def gpu_execution_lock(mode: str, lock_path: Path | None = DEFAULT_GPU_LOCK_PATH) -> Iterable[float]:
    """Serialize GPU runs across truth-set and review processes via flock."""
    if not mode_uses_gpu(mode) or lock_path is None:
        yield 0.0
        return

    lock_path.parent.mkdir(parents=True, exist_ok=True)
    wait_start = time.monotonic()
    with lock_path.open("a+") as lock_handle:
        fcntl.flock(lock_handle.fileno(), fcntl.LOCK_EX)
        wait_sec = time.monotonic() - wait_start
        try:
            yield wait_sec
        finally:
            fcntl.flock(lock_handle.fileno(), fcntl.LOCK_UN)


def _matched_evidence(
    lines: list[str],
    patterns: tuple[tuple[str, re.Pattern[str]], ...],
) -> tuple[int, str]:
    marker_count = 0
    counts: dict[str, int] = {}
    for line in lines:
        matched_labels = {label for label, pattern in patterns if pattern.search(line)}
        if not matched_labels:
            continue
        marker_count += 1
        for label in matched_labels:
            counts[label] = counts.get(label, 0) + 1
    evidence = ",".join(f"{label}:{counts[label]}" for label in sorted(counts))
    return marker_count, evidence


RESIDENCY_RECORD = re.compile(r"^\[GOGNY_RESIDENCY\]\s+(?P<payload>.*)$", re.IGNORECASE)
RESIDENCY_FIELD = re.compile(r"\b(?P<key>[A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?P<value>[^\s]+)")


def _residency_fields(line: str) -> dict[str, str] | None:
    match = RESIDENCY_RECORD.search(line)
    if match is None:
        return None
    return {
        item.group("key").lower(): item.group("value").strip().lower()
        for item in RESIDENCY_FIELD.finditer(match.group("payload"))
    }


def parse_observed_runtime_evidence(
    run_log: Path,
    stderr_log: Path | None = None,
) -> dict[str, str]:
    stdout_lines = run_log.read_text(errors="replace").splitlines() if run_log.exists() else []
    if stderr_log is None:
        sibling_stderr = run_log.with_name("stderr.log")
        stderr_log = sibling_stderr if sibling_stderr != run_log else None
    stderr_lines = (
        stderr_log.read_text(errors="replace").splitlines()
        if stderr_log is not None and stderr_log.exists()
        else []
    )
    combined_lines = stdout_lines + stderr_lines
    # Residency is emitted on the solver's normal output stream.  Do not let a
    # diagnostic (or injected text) on stderr manufacture positive ownership.
    device_count, device_evidence = _matched_evidence(stdout_lines, DEVICE_OWNERSHIP_PATTERNS)
    host_count, _ = _matched_evidence(stdout_lines, HOST_OWNERSHIP_PATTERNS)

    # Preserve the last record of each authoritative lane.  Aggregate marker
    # counts prove only that a GPU helper ran at some point; promotion requires
    # the terminal fixed-point and field records to remain device-owned.
    terminal_iter_record: dict[str, str] | None = None
    terminal_field_record: dict[str, str] | None = None
    structured_nonzero_pack_fallback_iters: list[str] = []
    for line in stdout_lines:
        fields = _residency_fields(line)
        if fields is None:
            continue
        if "gamdel_iter" in fields:
            terminal_field_record = fields
            gamdel_iter = fields.get("gamdel_iter", "")
            if (
                re.fullmatch(r"[1-9][0-9]*", gamdel_iter) is not None
                and fields.get("pack_fallback", "") == "yes"
            ):
                structured_nonzero_pack_fallback_iters.append(gamdel_iter)
        elif "iter" in fields:
            terminal_iter_record = fields

    terminal_iter_record = terminal_iter_record or {}
    terminal_field_record = terminal_field_record or {}
    terminal_fields_owner = terminal_iter_record.get("fields", "")
    terminal_field_path_owner = terminal_field_record.get("field_path", "")
    terminal_device_authority = (
        terminal_fields_owner == "device" and terminal_field_path_owner == "device"
    )
    terminal_device_evidence = ",".join(
        f"{key}={value}"
        for key, value in (
            ("iter", terminal_iter_record.get("iter", "")),
            ("brin", terminal_iter_record.get("brin", "")),
            ("rkak", terminal_iter_record.get("rkak", "")),
            ("density", terminal_iter_record.get("density", "")),
            ("fields", terminal_fields_owner),
            ("broyden", terminal_iter_record.get("broyden", "")),
            ("gamdel_iter", terminal_field_record.get("gamdel_iter", "")),
            ("field_path", terminal_field_path_owner),
            ("field_source", terminal_field_record.get("field_source", terminal_iter_record.get("field_source", ""))),
            ("pack_fallback", terminal_field_record.get("pack_fallback", "")),
        )
        if value
    )
    # The solver labels its iteration-zero host seed as pack_fallback=yes before
    # device state exists.  It is an initialization boundary, not a runtime
    # fallback from an active GPU owner.  Later occurrences remain disqualifying.
    fallback_lines = [
        line
        for line in combined_lines
        if not (
            re.search(r"\bgamdel_iter\s*=\s*0\b", line, re.IGNORECASE)
            and re.search(r"\bfield_path\s*=\s*host\b", line, re.IGNORECASE)
            and re.search(r"\bpack_fallback\s*=\s*yes\b", line, re.IGNORECASE)
        )
    ]
    fallback_count, fallback_evidence = _matched_evidence(fallback_lines, FALLBACK_PATTERNS)
    return {
        "device_ownership_observed": str(device_count > 0).lower(),
        "device_ownership_markers": str(device_count),
        "device_ownership_evidence": device_evidence,
        "terminal_residency_iter": terminal_iter_record.get("iter", ""),
        "terminal_field_iter": terminal_field_record.get("gamdel_iter", ""),
        "terminal_brin_owner": terminal_iter_record.get("brin", ""),
        "terminal_rkak_owner": terminal_iter_record.get("rkak", ""),
        "terminal_density_owner": terminal_iter_record.get("density", ""),
        "terminal_fields_owner": terminal_fields_owner,
        "terminal_broyden_owner": terminal_iter_record.get("broyden", ""),
        "terminal_field_path_owner": terminal_field_path_owner,
        "terminal_field_source": terminal_field_record.get(
            "field_source", terminal_iter_record.get("field_source", "")
        ),
        "terminal_pack_fallback": terminal_field_record.get("pack_fallback", ""),
        "terminal_device_authority_observed": str(terminal_device_authority).lower(),
        "terminal_device_authority_evidence": terminal_device_evidence,
        "structured_nonzero_pack_fallback_observed": str(
            bool(structured_nonzero_pack_fallback_iters)
        ).lower(),
        "structured_nonzero_pack_fallback_markers": str(
            len(structured_nonzero_pack_fallback_iters)
        ),
        "structured_nonzero_pack_fallback_evidence": ",".join(
            f"gamdel_iter={iteration}"
            for iteration in structured_nonzero_pack_fallback_iters
        ),
        "fallback_observed": str(fallback_count > 0).lower(),
        "fallback_markers": str(fallback_count),
        "fallback_evidence": fallback_evidence,
        "host_only_observed": str(
            host_count > 0
            and not terminal_device_authority
            and terminal_fields_owner in {"host", "cpu"}
            and terminal_field_path_owner in {"", "host", "cpu"}
        ).lower(),
    }


def relpath(path: Path) -> str:
    try:
        return str(path.resolve().relative_to(ROOT))
    except ValueError:
        return str(path)


def git_value(args: list[str], default: str = "") -> str:
    try:
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True, stderr=subprocess.DEVNULL).strip()
    except (OSError, subprocess.SubprocessError):
        return default


def git_metadata() -> dict[str, str]:
    dirty = "unknown"
    try:
        status = subprocess.check_output(
            ["git", "status", "--porcelain"],
            cwd=ROOT,
            text=True,
            stderr=subprocess.DEVNULL,
        )
        dirty = "true" if status.strip() else "false"
    except (OSError, subprocess.SubprocessError):
        pass
    return {
        "git_commit": git_value(["rev-parse", "HEAD"], "unknown"),
        "git_dirty": dirty,
    }


def same_path(lhs: Path, rhs: Path) -> bool:
    try:
        return lhs.resolve() == rhs.resolve()
    except OSError:
        return lhs.absolute() == rhs.absolute()


def inspect_executable_build_provenance(
    exe: Path,
    mode: str,
    allow_unverified: bool = False,
) -> dict[str, str]:
    """Require and verify the Make-generated sidecar for the selected backend."""
    expected_kind = "gpu" if mode_uses_gpu(mode) else "cpu"
    expected_exe = DEFAULT_GPU_EXE if expected_kind == "gpu" else DEFAULT_CPU_EXE
    manifest_path = hfbtho_build_manifest.manifest_path_for_executable(exe)
    reason = ""
    manifest: dict[str, object] | None = None
    try:
        if not same_path(exe, expected_exe):
            raise hfbtho_build_manifest.BuildManifestError(
                f"custom_executable_not_allowed:expected={expected_exe}:actual={exe}"
            )
        manifest = hfbtho_build_manifest.load_verified_manifest(
            manifest_path,
            root=ROOT,
            binary=exe,
            expected_build_kind=expected_kind,
        )
    except (OSError, ValueError, hfbtho_build_manifest.BuildManifestError) as exc:
        reason = str(exc) or exc.__class__.__name__
        if not allow_unverified:
            raise RuntimeError(
                f"[HFBTHO_BUILD_PROVENANCE_REJECTED] executable={exe} reason={reason}; "
                "rebuild through code/src/Makefile or pass "
                "--allow-unverified-build-provenance for an explicitly recorded diagnostic override"
            ) from exc

    if manifest is None:
        return {
            "build_manifest_path": relpath(manifest_path),
            "build_manifest_schema": "",
            "build_manifest_status": "override",
            "build_manifest_reason": reason,
            "build_manifest_override": "true",
            "manifest_binary_sha256": "",
            "build_flavor": "",
            "build_config": "",
            "build_config_digest": "",
            "compiled_input_count": "",
            "compiled_inputs_digest": "",
            "build_recipe_input_count": "",
            "build_recipe_inputs_digest": "",
        }

    build_config = manifest["build_config"]
    return {
        "build_manifest_path": relpath(manifest_path),
        "build_manifest_schema": str(manifest["schema"]),
        "build_manifest_status": "verified",
        "build_manifest_reason": "",
        "build_manifest_override": "false",
        "manifest_binary_sha256": str(manifest["binary_sha256"]),
        "build_flavor": str(manifest["build_flavor"]),
        "build_config": hfbtho_build_manifest.canonical_json(build_config),
        "build_config_digest": str(manifest["build_config_digest"]),
        "compiled_input_count": str(manifest["compiled_input_count"]),
        "compiled_inputs_digest": str(manifest["compiled_inputs_digest"]),
        "build_recipe_input_count": str(manifest["build_recipe_input_count"]),
        "build_recipe_inputs_digest": str(manifest["build_recipe_inputs_digest"]),
    }


def file_sha256(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def parse_bool(value: str | None) -> bool:
    if value is None:
        return False
    return value.strip().strip(",").upper().startswith("T")


def scalar(text: str, name: str, default: str = "") -> str:
    match = re.search(rf"\b{name}\s*=\s*([^,\n/]+)", text, flags=re.IGNORECASE)
    if not match:
        return default
    return match.group(1).strip().strip("'\"")


def scalar_int(text: str, name: str, default: int = 0) -> int:
    raw = scalar(text, name, "")
    try:
        return int(float(raw.replace("D", "E").replace("d", "e")))
    except ValueError:
        return default


def scalar_float(text: str, name: str, default: float = 0.0) -> float:
    raw = scalar(text, name, "")
    try:
        return float(raw.replace("D", "E").replace("d", "e"))
    except ValueError:
        return default


def array_values(text: str, name: str) -> list[str]:
    match = re.search(
        rf"\b{name}\s*=\s*(.*?)(?=(?:,\s*|\n\s*)[A-Za-z_][A-Za-z0-9_]*\s*=|/)",
        text,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if not match:
        return []
    values = re.split(r"[,\s]+", match.group(1).strip())
    return [value for value in values if value]


def any_nonzero(values: Iterable[str]) -> bool:
    for value in values:
        try:
            if abs(float(value.replace("D", "E").replace("d", "e"))) > 0:
                return True
        except ValueError:
            continue
    return False


def active_multipole_metadata(
    lambda_values: list[str], lambda_active: list[str]
) -> tuple[list[int], int, bool]:
    """Parse active multipoles without letting malformed metadata become promotion evidence."""
    active_lambdas: list[int] = []
    active_flag_count = 0
    metadata_valid = True
    for index, active_value in enumerate(lambda_active):
        try:
            active = abs(float(active_value.replace("D", "E").replace("d", "e"))) > 0
        except ValueError:
            metadata_valid = False
            continue
        if not active:
            continue
        active_flag_count += 1
        if index >= len(lambda_values):
            metadata_valid = False
            continue
        try:
            lambda_float = float(lambda_values[index].replace("D", "E").replace("d", "e"))
        except ValueError:
            metadata_valid = False
            continue
        lambda_int = int(lambda_float)
        if float(lambda_int) == lambda_float:
            active_lambdas.append(lambda_int)
        else:
            metadata_valid = False
    if len(active_lambdas) != active_flag_count:
        metadata_valid = False
    return active_lambdas, active_flag_count, metadata_valid


def parse_namelist(path: Path) -> dict[str, str]:
    text = path.read_text(errors="replace")
    n_protons = scalar_int(text, "proton_number")
    n_neutrons = scalar_int(text, "neutron_number")
    icou = scalar_int(text, "type_of_coulomb")
    temperature_on = parse_bool(scalar(text, "set_temperature"))
    lambda_values = array_values(text, "lambda_values")
    lambda_active = array_values(text, "lambda_active")
    active_lambdas, active_flag_count, active_metadata_valid = active_multipole_metadata(
        lambda_values, lambda_active
    )
    # Unknown active-token syntax is a constraint boundary, never evidence for
    # the unconstrained or single-quadrupole promoted paths.
    constraints_on = any_nonzero(lambda_active) or not active_metadata_valid
    proton_blocking_on = any_nonzero(array_values(text, "proton_blocking"))
    neutron_blocking_on = any_nonzero(array_values(text, "neutron_blocking"))
    blocking_on = proton_blocking_on or neutron_blocking_on
    neck_on = parse_bool(scalar(text, "set_neck_constrain"))
    tho_on = scalar_int(text, "switch_to_THO") != 0
    projection_on = scalar_int(text, "projection_is_on") != 0 or scalar_int(text, "PNP_is_on") != 0
    collective_inertia = parse_bool(scalar(text, "collective_inertia"))
    fission_fragments = parse_bool(scalar(text, "fission_fragments"))
    pairing_regularization = parse_bool(scalar(text, "pairing_regularization"))
    use_tmr_pairing = scalar_int(text, "use_TMR_pairing")

    parity = "even-even"
    if n_protons % 2 and n_neutrons % 2:
        parity = "odd-odd"
    elif n_protons % 2:
        parity = "odd-proton"
    elif n_neutrons % 2:
        parity = "odd-neutron"

    variant_parts = [parity]
    variant_parts.append("finite-temp" if temperature_on else "zero-temp")
    if blocking_on:
        variant_parts.append("blocking")
    if constraints_on or neck_on:
        variant_parts.append("constrained")
    if icou < 0:
        variant_parts.append("coulomb-gaussian")
    elif icou > 0:
        variant_parts.append("coulomb-substitution")
    else:
        variant_parts.append("no-coulomb")
    if tho_on:
        variant_parts.append("tho")
    if projection_on:
        variant_parts.append("projection")
    if collective_inertia:
        variant_parts.append("collective-inertia")
    if fission_fragments:
        variant_parts.append("fission-fragments")

    return {
        "functional": scalar(text, "functional", "unknown"),
        "n_shells": str(scalar_int(text, "number_of_shells")),
        "n_protons": str(n_protons),
        "n_neutrons": str(n_neutrons),
        "icou": str(icou),
        "variant": "+".join(variant_parts),
        "temperature_on": str(temperature_on).lower(),
        "temperature": f"{scalar_float(text, 'temperature'):.12g}",
        "constraints_on": str(constraints_on or neck_on).lower(),
        "active_multipole_count": str(active_flag_count),
        "active_multipole_mapped_count": str(len(active_lambdas)),
        "active_multipole_lambdas": ",".join(str(value) for value in active_lambdas),
        "active_multipole_metadata_valid": str(active_metadata_valid).lower(),
        "blocking_on": str(blocking_on).lower(),
        "proton_blocking_on": str(proton_blocking_on).lower(),
        "neutron_blocking_on": str(neutron_blocking_on).lower(),
        "restart_file": str(scalar_int(text, "restart_file", -1)),
        "tho_on": str(tho_on).lower(),
        "projection_on": str(projection_on).lower(),
        "collective_inertia": str(collective_inertia).lower(),
        "fission_fragments": str(fission_fragments).lower(),
        "neck_on": str(neck_on).lower(),
        "pairing_regularization": str(pairing_regularization).lower(),
        "use_tmr_pairing": str(use_tmr_pairing),
    }


def normalized_force_family(functional: str) -> str:
    force = functional.strip().strip("'\"").upper()
    if force == "D1P":
        return "D1P"
    return force


def is_gogny_force(metadata: dict[str, str]) -> bool:
    return normalized_force_family(metadata.get("functional", "")) in GOGNY_FORCE_FAMILIES


def mode_env(mode: str) -> dict[str, str]:
    trace_base = {"HFBTHO_GOGNY_RESIDENCY_TRACE": "1"}
    forced_gpu_base = trace_base | {
        "HFBTHO_RKAK_DEVICE_BUILD": "1",
        "HFBTHO_GOGNY_GPU_BROYDEN": "1",
    }
    if mode == "gpu-default":
        return trace_base
    if mode == "gpu-audit":
        return trace_base | {"HFBTHO_GPU_TRANSFER_AUDIT": "1"}
    large_device_qp = {
        "HFBTHO_DENSIT_GPU_LARGE": "1",
        "HFBTHO_HFBDIAG_GPU_LARGE": "1",
        "HFBTHO_HFBDIAG_GPU_LARGE_DEVICE_QP": "1",
    }
    if mode == "gpu-large-device":
        return forced_gpu_base | large_device_qp
    if mode == "gpu-large-device-audit":
        return forced_gpu_base | large_device_qp | {"HFBTHO_GPU_TRANSFER_AUDIT": "1"}
    if mode == "gpu-large-device-trace":
        return forced_gpu_base | large_device_qp | {
            "HFBTHO_GPU_TRANSFER_AUDIT": "1",
            "HFBTHO_HFBDIAG_TRACE": "1",
        }
    large_device_expect = large_device_qp | {
        "HFBTHO_GOGNY_LARGE_GPU_EXPECT": "1",
        "HFBTHO_EXPECT_SKIP_ITER_J": "1",
    }
    if mode == "gpu-large-device-expect":
        return forced_gpu_base | large_device_expect
    if mode == "gpu-large-device-expect-audit":
        return forced_gpu_base | large_device_expect | {"HFBTHO_GPU_TRANSFER_AUDIT": "1"}
    if mode == "gpu-large-device-expect-trace":
        return forced_gpu_base | large_device_expect | {
            "HFBTHO_GPU_TRANSFER_AUDIT": "1",
            "HFBTHO_HFBDIAG_TRACE": "1",
        }
    if mode == "cpu-gogny":
        return trace_base | {
            "HFBTHO_EXPECT_GPU_TAKEOVER": "0",
            "HFBTHO_FORCE_CPU_DENSIT": "1",
            "HFBTHO_GOGNY_GPU": "0",
            "HFBTHO_BRPACK_GPU_LARGE": "0",
            "HFBTHO_HFBDIAG_GPU": "0",
            "HFBTHO_DENSIT_GPU_LARGE": "0",
            "HFBTHO_HFBDIAG_GPU_LARGE": "0",
            "HFBTHO_HFBDIAG_GPU_LARGE_DEVICE_QP": "0",
            "HFBTHO_RKAK_DEVICE_BUILD": "0",
            "HFBTHO_GOGNY_GPU_BROYDEN": "0",
        }
    raise ValueError(f"unknown mode: {mode}")


LARGE_D1S_DIRECT_PROMOTED_MODES = {
    "gpu-large-device-expect",
    "gpu-large-device-expect-audit",
    "gpu-large-device-expect-trace",
}


def case_mode_env(mode: str, case: CaseSpec | None = None, metadata: dict[str, str] | None = None) -> dict[str, str]:
    env_delta = mode_env(mode)
    case_metadata = metadata
    if case is not None and case_metadata is None and case.namelist.exists():
        case_metadata = parse_namelist(case.namelist)
    if (
        case_metadata is not None
        and mode in LARGE_D1S_DIRECT_PROMOTED_MODES
        and normalized_force_family(case_metadata.get("functional", "")) == "D1S"
        and eligible_large_fast_combined(case_metadata)
    ):
        env_delta.update(dict(LARGE_D1S_PROMOTED_ENV))
    return env_delta


def append_env_unique(
    base: tuple[tuple[str, str], ...],
    additions: tuple[tuple[str, str], ...],
) -> tuple[tuple[str, str], ...]:
    """Append planner env defaults without duplicating explicit case overrides."""
    present = {key for key, _ in base}
    merged = list(base)
    for key, value in additions:
        if key not in present:
            merged.append((key, value))
            present.add(key)
    return tuple(merged)


def force_env_values(
    base: tuple[tuple[str, str], ...],
    required: tuple[tuple[str, str], ...],
) -> tuple[tuple[str, str], ...]:
    """Replace safety-critical planner values even when a manifest supplied them."""
    required_keys = {key for key, _ in required}
    return tuple((key, value) for key, value in base if key not in required_keys) + required


def parse_env_overrides(values: list[str] | None) -> dict[str, str]:
    """Parse explicit KEY=VALUE run overrides applied after mode defaults."""
    overrides: dict[str, str] = {}
    for raw in values or []:
        if "=" not in raw:
            raise ValueError(f"invalid --env override {raw!r}; expected KEY=VALUE")
        key, value = raw.split("=", 1)
        key = key.strip()
        if not key:
            raise ValueError(f"invalid --env override {raw!r}; empty key")
        overrides[key] = value
    return overrides


def load_cases(manifest: Path | None) -> list[CaseSpec]:
    if manifest is None:
        return list(DEFAULT_CASES)
    raw = json.loads(manifest.read_text())
    cases = []
    for item in raw.get("cases", raw if isinstance(raw, list) else []):
        extra_env_raw = item.get("extra_env", {})
        extra_env = tuple(sorted((str(key), str(value)) for key, value in extra_env_raw.items()))
        reference_root = item.get("reference_root")
        cases.append(
            CaseSpec(
                name=item["name"],
                namelist=(manifest.parent / item["namelist"]).resolve()
                if not Path(item["namelist"]).is_absolute()
                else Path(item["namelist"]),
                description=item.get("description", ""),
                tags=tuple(item.get("tags", ())),
                timeout_sec=int(item.get("timeout_sec", 900)),
                plan_mode=item.get("mode"),
                reference_root=(manifest.parent / reference_root).resolve()
                if reference_root and not Path(reference_root).is_absolute()
                else (Path(reference_root) if reference_root else None),
                extra_env=extra_env,
                compare_rows=(bool(item["compare_rows"]) if "compare_rows" in item else None),
                seed_from_case=item.get("seed_from_case"),
                seed_file=str(item.get("seed_file", "hfbtho_output.hel")),
                seed_from_reference_root=bool(item.get("seed_from_reference_root", False)),
            )
        )
    return cases


def load_reference_catalog(path: Path | None) -> dict[str, ReferenceSpec]:
    if path is None or not path.exists():
        return {}
    raw = json.loads(path.read_text())
    entries = raw.get("cases", raw if isinstance(raw, list) else {})
    result: dict[str, ReferenceSpec] = {}
    if isinstance(entries, dict):
        iterable = [{"case": key, **value} for key, value in entries.items()]
    else:
        iterable = list(entries)
    for item in iterable:
        case = str(item["case"])
        raw_root = Path(item["reference_root"])
        reference_root = (path.parent / raw_root).resolve() if not raw_root.is_absolute() else raw_root
        result[case] = ReferenceSpec(
            case=case,
            reference_root=reference_root,
            compare_rows=bool(item.get("compare_rows", True)),
            note=str(item.get("note", "")),
        )
    return result


def resolve_reference_spec(
    case: CaseSpec,
    catalog: dict[str, ReferenceSpec],
    *,
    prefer_catalog: bool = False,
) -> ReferenceSpec | None:
    catalog_spec = catalog.get(case.name)
    if prefer_catalog and catalog_spec is not None:
        return catalog_spec
    if case.reference_root is not None:
        return ReferenceSpec(
            case=case.name,
            reference_root=case.reference_root,
            compare_rows=True if case.compare_rows is None else case.compare_rows,
            note="manifest override",
        )
    return catalog_spec


def metadata_bool(metadata: dict[str, str], key: str) -> bool:
    return metadata.get(key, "").lower() == "true"


def metadata_int(metadata: dict[str, str], key: str, default: int = 0) -> int:
    try:
        return int(metadata.get(key, default))
    except ValueError:
        return default


def is_even_even(metadata: dict[str, str]) -> bool:
    return metadata_int(metadata, "n_protons") % 2 == 0 and metadata_int(metadata, "n_neutrons") % 2 == 0


def has_constraints(metadata: dict[str, str]) -> bool:
    return metadata_bool(metadata, "constraints_on")


def has_blocking(metadata: dict[str, str]) -> bool:
    return metadata_bool(metadata, "blocking_on")


def is_zero_temperature(metadata: dict[str, str]) -> bool:
    return not metadata_bool(metadata, "temperature_on")


def has_restart(metadata: dict[str, str]) -> bool:
    return metadata.get("restart_file", "-1") not in {"-1", "0"}


def is_coulomb_gaussian(metadata: dict[str, str]) -> bool:
    return metadata_int(metadata, "icou") < 0


def is_coulomb_substitution(metadata: dict[str, str]) -> bool:
    return metadata_int(metadata, "icou") > 0


def coulomb_flag(metadata: dict[str, str]) -> int:
    return metadata_int(metadata, "icou")


def is_cpu_owned_negative_coulomb_gaussian(metadata: dict[str, str]) -> bool:
    return coulomb_flag(metadata) in {-3, -2, -1}


def is_projection_like(metadata: dict[str, str]) -> bool:
    return metadata_bool(metadata, "projection_on") or metadata_bool(metadata, "tho_on")


def is_pairing_regularized(metadata: dict[str, str]) -> bool:
    return metadata_bool(metadata, "pairing_regularization")


def is_collective_or_fission(metadata: dict[str, str]) -> bool:
    return metadata_bool(metadata, "collective_inertia") or metadata_bool(metadata, "fission_fragments")


def is_large_even_even_core(metadata: dict[str, str]) -> bool:
    return (
        is_even_even(metadata)
        and is_zero_temperature(metadata)
        and metadata.get("icou") == "0"
        and metadata_int(metadata, "n_shells") > 12
        and not has_constraints(metadata)
        and not has_blocking(metadata)
        and not has_restart(metadata)
    )


def eligible_large_fast_combined(metadata: dict[str, str]) -> bool:
    return (
        is_large_even_even_core(metadata)
        and not metadata_bool(metadata, "pairing_regularization")
        and metadata_int(metadata, "use_tmr_pairing") == 0
    )


def eligible_icou2_final_expect_candidate(metadata: dict[str, str]) -> bool:
    return (
        normalized_force_family(metadata.get("functional", "")) == "D1S"
        and is_even_even(metadata)
        and is_zero_temperature(metadata)
        and metadata.get("icou") == "2"
        and metadata_int(metadata, "n_shells") <= 12
        and not has_constraints(metadata)
        and not has_blocking(metadata)
        and not has_restart(metadata)
        and not is_projection_like(metadata)
        and not is_collective_or_fission(metadata)
        and not metadata_bool(metadata, "pairing_regularization")
        and metadata_int(metadata, "use_tmr_pairing") == 0
    )


def eligible_icoum4_coulgauss_resident_candidate(metadata: dict[str, str]) -> bool:
    return (
        normalized_force_family(metadata.get("functional", "")) == "D1S"
        and is_even_even(metadata)
        and is_zero_temperature(metadata)
        and metadata.get("icou") == "-4"
        and metadata_int(metadata, "n_shells") <= 12
        and not has_constraints(metadata)
        and not has_blocking(metadata)
        and not has_restart(metadata)
        and not is_projection_like(metadata)
        and not is_collective_or_fission(metadata)
        and not metadata_bool(metadata, "pairing_regularization")
        and metadata_int(metadata, "use_tmr_pairing") == 0
    )


def is_small_d1s_preflight_boundary(metadata: dict[str, str]) -> bool:
    return (
        normalized_force_family(metadata.get("functional", "")) == "D1S"
        and is_even_even(metadata)
        and is_zero_temperature(metadata)
        and metadata.get("icou") == "0"
        and metadata_int(metadata, "n_shells") <= 12
        and not has_constraints(metadata)
        and not has_blocking(metadata)
        and not has_restart(metadata)
        and not is_projection_like(metadata)
        and not is_collective_or_fission(metadata)
    )


def eligible_constrained_d1s_field_default(metadata: dict[str, str]) -> bool:
    return (
        normalized_force_family(metadata.get("functional", "")) == "D1S"
        and is_even_even(metadata)
        and is_zero_temperature(metadata)
        and metadata.get("icou") == "0"
        and metadata_int(metadata, "n_shells") > 12
        and has_constraints(metadata)
        and metadata_bool(metadata, "active_multipole_metadata_valid")
        and metadata_int(metadata, "active_multipole_count") == 1
        and metadata_int(metadata, "active_multipole_mapped_count") == 1
        and metadata.get("active_multipole_lambdas") == "2"
        and not metadata_bool(metadata, "neck_on")
        and not has_blocking(metadata)
        and not has_restart(metadata)
        and not is_projection_like(metadata)
        and not is_collective_or_fission(metadata)
        and not is_pairing_regularized(metadata)
        and metadata_int(metadata, "use_tmr_pairing") == 0
    )


def classify_capability(metadata: dict[str, str]) -> tuple[str, str, bool, str]:
    force_family = normalized_force_family(metadata.get("functional", ""))
    if force_family in GOGNY_FORCE_FAMILIES and force_family != "D1S":
        return (
            "unpromoted-gogny-force-family",
            "unpromoted-runtime-fallback",
            True,
            f"{force_family} finite-range GPU path is not promoted",
        )
    if has_restart(metadata):
        return ("restart-path", "unpromoted-runtime-fallback", True, "restart/WEL path is not promoted")
    if metadata_bool(metadata, "temperature_on"):
        return ("finite-temperature", "unpromoted-runtime-fallback", True, "finite-temperature path is not promoted")
    if has_blocking(metadata):
        return ("odd-blocking", "unpromoted-runtime-fallback", True, "blocking path is not promoted")
    if is_projection_like(metadata):
        return ("tho-or-projection", "unpromoted-runtime-fallback", True, "THO/projection-like path is not promoted")
    if is_collective_or_fission(metadata):
        return ("collective-or-fission", "unpromoted-runtime-fallback", True, "collective-inertia/fission path is not promoted")
    if eligible_constrained_d1s_field_default(metadata):
        return (
            "constrained-d1s-field",
            "validated-default-gpu-field",
            False,
            "",
        )
    if has_constraints(metadata):
        return ("constrained", "runtime-fallback-expected", True, "constraint path currently relies on fallback behavior")
    if is_pairing_regularized(metadata):
        return ("pairing-regularized", "runtime-fallback-expected", True, "pairing-regularized path is outside the promoted GPU set")
    if eligible_icou2_final_expect_candidate(metadata):
        return ("coulomb-substitution-icou2-final-expect", "promoted-default-gpu-with-branch-limits", False, "")
    if is_small_d1s_preflight_boundary(metadata):
        return (
            "small-d1s-preflight-blocked",
            "preflight-blocked",
            True,
            "current-source small D1S no-Coulomb path is blocked by strict row/tail drift and iterative density D2H",
        )
    if eligible_large_fast_combined(metadata):
        return ("large-even-even-fast-eligible", "promoted-default-gpu-with-large-branch-limits", False, "")
    if is_large_even_even_core(metadata):
        return ("large-even-even-stable", "stable-large-baseline", False, "")
    if is_even_even(metadata) and is_zero_temperature(metadata) and is_cpu_owned_negative_coulomb_gaussian(metadata):
        return (
            f"coulomb-gaussian-icou{coulomb_flag(metadata)}-cpu-owned",
            "unpromoted-runtime-fallback",
            True,
            f"icou={coulomb_flag(metadata)} Gaussian Coulomb branch is CPU-owned until branch-local trajectory drift is resolved",
        )
    if is_even_even(metadata) and is_zero_temperature(metadata) and is_coulomb_substitution(metadata):
        icou = coulomb_flag(metadata)
        return (
            f"coulomb-substitution-icou{icou}",
            "branch-specific-gpu-audit-required",
            False,
            f"icou={icou} Coulomb substitution branch requires strict row, component, final-observable, and timing evidence before default promotion",
        )
    if is_even_even(metadata) and is_zero_temperature(metadata) and not is_coulomb_gaussian(metadata):
        return ("small-or-medium-even-even", "promoted-default-gpu", False, "")
    if is_even_even(metadata) and is_zero_temperature(metadata) and is_coulomb_gaussian(metadata):
        icou = coulomb_flag(metadata)
        return (
            f"coulomb-gaussian-icou{icou}",
            "branch-specific-gpu-audit-required",
            False,
            f"icou={icou} Gaussian Coulomb branch requires branch-local observable/component promotion evidence",
        )
    return ("generic-gogny", "runtime-fallback-expected", True, "feature combination is outside the promoted GPU set")


def resolve_campaign_plan(
    case: CaseSpec,
    profile: str,
    reference_catalog: dict[str, ReferenceSpec],
    *,
    prefer_reference_catalog: bool = False,
) -> PlannedRun:
    metadata = parse_namelist(case.namelist)
    reference_spec = resolve_reference_spec(
        case,
        reference_catalog,
        prefer_catalog=prefer_reference_catalog,
    )
    if case.seed_from_case:
        capability_class = "restart-path"
        support_tier = "unpromoted-runtime-fallback"
        fallback_expected = True
        fallback_reason = "restart/WEL path is not promoted"
    else:
        capability_class, support_tier, fallback_expected, fallback_reason = classify_capability(metadata)
    compare_rows = case.compare_rows if case.compare_rows is not None else (reference_spec.compare_rows if reference_spec else True)
    if support_tier == "preflight-blocked" and case.compare_rows is None:
        compare_rows = False
    reference_root = reference_spec.reference_root if reference_spec is not None else None
    if case.plan_mode is not None:
        manifest_extra_env = case.extra_env
        manifest_note = "manifest override"
        if capability_class == "unpromoted-gogny-force-family":
            manifest_extra_env = force_env_values(manifest_extra_env, FORCE_FAMILY_FALLBACK_ENV)
            manifest_note += "; HFB755 source-default chain disabled"
        return PlannedRun(
            case=case,
            mode=case.plan_mode,
            reference_root=reference_root,
            extra_env=manifest_extra_env,
            compare_rows=compare_rows,
            profile=profile,
            note=manifest_note,
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=fallback_expected,
            fallback_reason=fallback_reason,
            planner_source="manifest_override",
        )

    if profile == "stable-core":
        if fallback_expected:
            reason = fallback_reason if fallback_reason else "selected broad GPU mode with capability-gated runtime fallback"
            fallback_mode = "gpu-audit"
            fallback_note = "CPU-owned physics path with audited GPU synchronization traffic"
            fallback_extra_env: tuple[tuple[str, str], ...] = ()
            if capability_class == "unpromoted-gogny-force-family":
                fallback_note = "CPU-owned force-family path with HFB755 source-default chain disabled"
                fallback_extra_env = force_env_values(case.extra_env, FORCE_FAMILY_FALLBACK_ENV)
            if capability_class == "constrained":
                fallback_mode = "gpu-large-device-expect-audit"
                fallback_note = "single workflow path with expected capability fallback"
            if capability_class == "small-d1s-preflight-blocked":
                fallback_note = "preflight-blocked resident GPU audit chain; not promotion evidence"
                return PlannedRun(
                    case=case,
                    mode=fallback_mode,
                    reference_root=reference_root,
                    extra_env=append_env_unique(case.extra_env, SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV),
                    compare_rows=compare_rows,
                    profile=profile,
                    note=fallback_note,
                    capability_class=capability_class,
                    support_tier=support_tier,
                    fallback_expected=True,
                    fallback_reason=reason,
                    planner_source="capability_resolver",
                )
            return PlannedRun(
                case=case,
                mode=fallback_mode,
                reference_root=reference_root,
                extra_env=fallback_extra_env,
                compare_rows=compare_rows,
                profile=profile,
                note=fallback_note,
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=True,
                fallback_reason=reason,
                planner_source="capability_resolver",
            )
        if support_tier == "branch-specific-gpu-audit-required":
            return PlannedRun(
                case=case,
                mode="gpu-audit",
                reference_root=reference_root,
                extra_env=(),
                compare_rows=compare_rows,
                profile=profile,
                note="branch-specific GPU audit path; not default promotion evidence",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason=fallback_reason,
                planner_source="capability_resolver",
            )
        if eligible_constrained_d1s_field_default(metadata):
            return PlannedRun(
                case=case,
                mode="gpu-large-device-expect-audit",
                reference_root=reference_root,
                extra_env=(),
                compare_rows=compare_rows,
                profile=profile,
                note="validated source-default constrained D1S finite-range GPU field; constraint tail remains host-owned",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason="",
                planner_source="capability_resolver",
            )
        if eligible_icou2_final_expect_candidate(metadata):
            return PlannedRun(
                case=case,
                mode="gpu-audit",
                reference_root=reference_root,
                extra_env=append_env_unique(case.extra_env, ICOUP2_FINAL_EXPECT_ENV),
                compare_rows=compare_rows,
                profile=profile,
                note="branch-limited source-default positive-Coulomb final-expect GPU path",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason="",
                planner_source="capability_resolver",
            )
        if is_large_even_even_core(metadata):
            return PlannedRun(
                case=case,
                mode="gpu-large-device-expect-audit",
                reference_root=reference_root,
                extra_env=append_env_unique(case.extra_env, LARGE_D1S_PROMOTED_ENV),
                compare_rows=compare_rows,
                profile=profile,
                note="branch-limited promoted large-D1S stream8 field/final-expect/mirror-none GPU path",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=fallback_expected,
                fallback_reason=fallback_reason,
                planner_source="capability_resolver",
            )
        return PlannedRun(
            case=case,
            mode="gpu-audit",
            reference_root=reference_root,
            extra_env=(),
            compare_rows=compare_rows,
            profile=profile,
            note="default promoted GPU path",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=fallback_expected,
            fallback_reason=fallback_reason,
            planner_source="capability_resolver",
        )

    if profile == "fast-large-candidate":
        if eligible_large_fast_combined(metadata) and not fallback_expected:
            return PlannedRun(
                case=case,
                mode="gpu-large-device-expect-audit",
                reference_root=reference_root,
                extra_env=(
                    ("HFBTHO_GOGNY_LARGE_GPU_FIELD", "1"),
                    ("HFBTHO_GOGNY_LARGE_GPU_FIELD_UNSTABLE_OK", "1"),
                    ("HFBTHO_GOGNY_LARGE_FINAL_EXPECT", "1"),
                ),
                compare_rows=compare_rows,
                profile=profile,
                note="fast combined large-expect plus large-field plus final-expect candidate",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason="",
                planner_source="capability_resolver",
            )
        stable = resolve_campaign_plan(
            case,
            "stable-core",
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        return PlannedRun(
            case=stable.case,
            mode=stable.mode,
            reference_root=stable.reference_root,
            extra_env=stable.extra_env,
            compare_rows=stable.compare_rows,
            profile=profile,
            note=f"fallback to stable-core: {stable.note}",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=stable.fallback_expected,
            fallback_reason=stable.fallback_reason if stable.fallback_expected else "",
            planner_source="capability_resolver",
        )

    if profile == "icou2-final-expect-candidate":
        if eligible_icou2_final_expect_candidate(metadata):
            return PlannedRun(
                case=case,
                mode="gpu-audit",
                reference_root=reference_root,
                extra_env=append_env_unique(case.extra_env, ICOUP2_FINAL_EXPECT_ENV),
                compare_rows=compare_rows,
                profile=profile,
                note="guarded source-default positive-Coulomb final-expect path under branch-limited support tier",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason=fallback_reason,
                planner_source="capability_resolver",
            )
        stable = resolve_campaign_plan(
            case,
            "stable-core",
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        return PlannedRun(
            case=stable.case,
            mode=stable.mode,
            reference_root=stable.reference_root,
            extra_env=stable.extra_env,
            compare_rows=stable.compare_rows,
            profile=profile,
            note=f"fallback to stable-core: {stable.note}",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=stable.fallback_expected,
            fallback_reason=stable.fallback_reason,
            planner_source="capability_resolver",
        )

    if profile == "icou-m4-coulgauss-resident-candidate":
        if eligible_icoum4_coulgauss_resident_candidate(metadata):
            return PlannedRun(
                case=case,
                mode="gpu-audit",
                reference_root=reference_root,
                extra_env=append_env_unique(case.extra_env, ICOUM4_COULGAUSS_RESIDENT_ENV),
                compare_rows=compare_rows,
                profile=profile,
                note="guarded HFB-336 Coulomb-Gaussian icou=-4 resident candidate; not stable-core promotion evidence",
                capability_class=capability_class,
                support_tier=support_tier,
                fallback_expected=False,
                fallback_reason=fallback_reason,
                planner_source="capability_resolver",
            )
        stable = resolve_campaign_plan(
            case,
            "stable-core",
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        return PlannedRun(
            case=stable.case,
            mode=stable.mode,
            reference_root=stable.reference_root,
            extra_env=stable.extra_env,
            compare_rows=stable.compare_rows,
            profile=profile,
            note=f"fallback to stable-core: {stable.note}",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=stable.fallback_expected,
            fallback_reason=stable.fallback_reason,
            planner_source="capability_resolver",
        )

    if profile == "stream4-large-hfb-candidate":
        stable = resolve_campaign_plan(
            case,
            "stable-core",
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        return PlannedRun(
            case=stable.case,
            mode=stable.mode,
            reference_root=stable.reference_root,
            extra_env=tuple(stable.extra_env) + (("HFBTHO_HFBDIAG_BATCH_STREAMS", "4"),),
            compare_rows=stable.compare_rows,
            profile=profile,
            note=f"stream4 large-HFB candidate on top of stable-core: {stable.note}",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=stable.fallback_expected,
            fallback_reason=stable.fallback_reason,
            planner_source="capability_resolver",
        )

    if profile == "stream4-fast-large-candidate":
        fast = resolve_campaign_plan(
            case,
            "fast-large-candidate",
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        stream_env = (
            STREAM4_BALANCED_ENV
            if eligible_large_fast_combined(metadata) and not fast.fallback_expected
            else STREAM4_ENV
        )
        stream_note = (
            "stream4 queue-balanced large-HFB candidate"
            if stream_env == STREAM4_BALANCED_ENV
            else "stream4 large-HFB candidate"
        )
        return PlannedRun(
            case=fast.case,
            mode=fast.mode,
            reference_root=fast.reference_root,
            extra_env=append_env_unique(tuple(fast.extra_env), stream_env),
            compare_rows=fast.compare_rows,
            profile=profile,
            note=f"{stream_note} on top of fast-large-candidate: {fast.note}",
            capability_class=capability_class,
            support_tier=support_tier,
            fallback_expected=fast.fallback_expected,
            fallback_reason=fast.fallback_reason,
            planner_source="capability_resolver",
        )

    raise ValueError(f"unknown campaign profile: {profile}")


def gpu_sample_once() -> tuple[float, float, float, float, float] | None:
    cmd = [
        "nvidia-smi",
        "--query-gpu=utilization.gpu,memory.used,memory.total,power.draw,temperature.gpu",
        "--format=csv,noheader,nounits",
    ]
    try:
        out = subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return None
    line = out.splitlines()[0] if out.splitlines() else ""
    parts = [part.strip() for part in line.split(",")]
    if len(parts) < 5:
        return None
    try:
        return tuple(float(part) for part in parts[:5])  # type: ignore[return-value]
    except ValueError:
        return None


def monitor_gpu(path: Path, stop: threading.Event, interval_sec: float) -> None:
    with path.open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(("epoch", "util_pct", "mem_used_mib", "mem_total_mib", "power_w", "temp_c"))
        while not stop.is_set():
            sample = gpu_sample_once()
            if sample is not None:
                writer.writerow((f"{time.time():.6f}", *[f"{value:.3f}" for value in sample]))
                handle.flush()
            stop.wait(interval_sec)


def summarize_gpu_samples(path: Path) -> dict[str, str]:
    if not path.exists():
        return empty_gpu_summary("no_samples")
    rows = []
    with path.open(newline="") as handle:
        for row in csv.DictReader(handle):
            try:
                rows.append(
                    {
                        "util": float(row["util_pct"]),
                        "mem": float(row["mem_used_mib"]),
                    }
                )
            except (KeyError, ValueError):
                continue
    if not rows:
        return empty_gpu_summary("no_samples")

    utils = [row["util"] for row in rows]
    mems = [row["mem"] for row in rows]
    active = sum(1 for util in utils if util > 0)
    active10 = sum(1 for util in utils if util >= 10)
    bursts = 0
    in_burst = False
    longest_idle = 0
    current_idle = 0
    for util in utils:
        if util >= 10:
            if not in_burst:
                bursts += 1
            in_burst = True
            current_idle = 0
        else:
            in_burst = False
            current_idle += 1
            longest_idle = max(longest_idle, current_idle)

    active_pct = 100.0 * active / len(rows)
    active10_pct = 100.0 * active10 / len(rows)
    if active10_pct >= 70.0:
        shape = "sustained"
    elif active10_pct >= 10.0:
        shape = "bursty"
    elif active_pct > 0.0:
        shape = "tiny_bursts"
    else:
        shape = "idle"

    return {
        "gpu_samples": str(len(rows)),
        "gpu_active_pct": f"{active_pct:.1f}",
        "gpu_active10_pct": f"{active10_pct:.1f}",
        "gpu_mean_util_pct": f"{sum(utils) / len(utils):.1f}",
        "gpu_max_util_pct": f"{max(utils):.0f}",
        "gpu_min_mem_mib": f"{min(mems):.0f}",
        "gpu_max_mem_mib": f"{max(mems):.0f}",
        "gpu_mem_delta_mib": f"{max(mems) - min(mems):.0f}",
        "gpu_burst_count": str(bursts),
        "gpu_longest_idle_samples": str(longest_idle),
        "gpu_shape": shape,
    }


def empty_gpu_summary(shape: str) -> dict[str, str]:
    return {
        "gpu_samples": "0",
        "gpu_active_pct": "0.0",
        "gpu_active10_pct": "0.0",
        "gpu_mean_util_pct": "0.0",
        "gpu_max_util_pct": "0",
        "gpu_min_mem_mib": "0",
        "gpu_max_mem_mib": "0",
        "gpu_mem_delta_mib": "0",
        "gpu_burst_count": "0",
        "gpu_longest_idle_samples": "0",
        "gpu_shape": shape,
    }


def parse_energy(output: Path) -> str:
    if not output.exists():
        return ""
    energy = ""
    for line in output.read_text(errors="replace").splitlines():
        if "tEnergy: ehfb" in line:
            parts = line.split()
            if parts:
                energy = parts[-1]
    return energy


def is_finite_number(value: str) -> bool:
    try:
        return math.isfinite(float(value.replace("D", "E").replace("d", "e")))
    except ValueError:
        return False


def count_iteration_rows(output: Path) -> int:
    if not output.exists():
        return 0
    pattern = re.compile(r"^\s*\d+[A-Z]")
    return sum(1 for line in output.read_text(errors="replace").splitlines() if pattern.search(line))


def raw_iteration_rows(output: Path) -> list[str]:
    if not output.exists():
        return []
    rows: list[str] = []
    pattern = re.compile(r"^\s*\d+[A-Z]")
    for line in output.read_text(errors="replace").splitlines():
        if pattern.search(line):
            rows.append(line.rstrip())
    return rows


def terminal_normal_iteration_energy(output: Path) -> float | None:
    rows = raw_iteration_rows(output)
    if not rows:
        return None
    parts = rows[-1].split()
    if not parts or not parts[0].endswith("N") or len(parts) <= 4:
        return None
    try:
        return float(parts[4].replace("D", "E").replace("d", "e"))
    except ValueError:
        return None


def normalized_iteration_row(row: str) -> str:
    parts = row.rstrip().split()
    if len(parts) > 4:
        # HFBTHO iteration rows carry a wall-clock/timing column after the
        # residual. It is useful telemetry, not a physics trajectory value.
        parts = parts[:2] + parts[3:]
    return " ".join(parts[:-2] if len(parts) > 2 else parts)


def normalized_iteration_rows(output: Path) -> list[str]:
    return [normalized_iteration_row(row) for row in raw_iteration_rows(output)]


def iteration_row_values(row: str) -> list[float]:
    values: list[float] = []
    for token in row.split()[1:]:
        if token == "|":
            continue
        try:
            values.append(float(token.replace("D", "E").replace("d", "e")))
        except ValueError:
            continue
    return values


def iteration_row_residual(row: str) -> float | None:
    values = iteration_row_values(row)
    return abs(values[0]) if values else None


def iteration_row_payload_values(row: str) -> list[float]:
    values = iteration_row_values(row)
    if len(values) <= 2:
        return []
    # Drop residual, timing, and the historical trailing row telemetry columns;
    # keep the physics payload, including rounded energy, particle number,
    # shape, gaps, and chemical potentials.
    return values[2:-2] if len(values) > 4 else values[2:]


def max_abs_pair_diff(lhs: list[float], rhs: list[float]) -> float | None:
    if len(lhs) != len(rhs):
        return None
    return max((abs(left - right) for left, right in zip(lhs, rhs)), default=0.0)


def classify_iteration_row_status(current_rows: list[str], reference_rows: list[str]) -> tuple[str, str]:
    current_norm = [normalized_iteration_row(row) for row in current_rows]
    reference_norm = [normalized_iteration_row(row) for row in reference_rows]
    if current_norm == reference_norm:
        return "0", f"exact_rows={len(current_norm)}"
    near_status, near_reason = classify_near_threshold_tail(current_rows, reference_rows, current_norm, reference_norm)
    if near_status:
        return near_status, near_reason
    return "1", f"rows_mismatch:current={len(current_norm)},reference={len(reference_norm)}"


def classify_near_threshold_tail(
    current_rows: list[str],
    reference_rows: list[str],
    current_norm: list[str],
    reference_norm: list[str],
) -> tuple[str, str]:
    if not current_rows or not reference_rows:
        return "", "missing_iteration_rows"
    row_delta = abs(len(current_rows) - len(reference_rows))
    if row_delta > NEAR_THRESHOLD_ROW_DELTA_MAX:
        return "", f"row_delta={row_delta}>{NEAR_THRESHOLD_ROW_DELTA_MAX}"
    current_final_label = current_rows[-1].split()[0] if current_rows[-1].split() else ""
    reference_final_label = reference_rows[-1].split()[0] if reference_rows[-1].split() else ""
    if not (current_final_label.endswith("N") and reference_final_label.endswith("N")):
        return "", "final_rows_not_normal_convergence"
    current_payload = iteration_row_payload_values(current_rows[-1])
    reference_payload = iteration_row_payload_values(reference_rows[-1])
    final_payload_diff = max_abs_pair_diff(current_payload, reference_payload)
    if final_payload_diff is None:
        return "", "final_payload_shape_mismatch"
    if final_payload_diff > NEAR_THRESHOLD_ROW_PAYLOAD_TOL:
        return "", f"final_payload_diff={final_payload_diff:.12g}>{NEAR_THRESHOLD_ROW_PAYLOAD_TOL:g}"

    first_mismatch = next(
        (
            index
            for index, (current_row, reference_row) in enumerate(zip(current_norm, reference_norm))
            if current_row != reference_row
        ),
        min(len(current_norm), len(reference_norm)),
    )
    tail_rows = current_rows[first_mismatch:] + reference_rows[first_mismatch:]
    residuals = [value for value in (iteration_row_residual(row) for row in tail_rows) if value is not None]
    max_si = max(residuals, default=float("inf"))
    if max_si > NEAR_THRESHOLD_ROW_SI_MAX:
        return "", f"tail_si={max_si:.12g}>{NEAR_THRESHOLD_ROW_SI_MAX:g}"
    return (
        NEAR_THRESHOLD_ROW_STATUS,
        (
            f"near_threshold_tail:first_mismatch={first_mismatch},row_delta={row_delta},"
            f"tail_si={max_si:.12g},final_payload_diff={final_payload_diff:.12g}"
        ),
    )


FATAL_GPU_MARKERS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\[GPU_ERROR\]", re.IGNORECASE),
    re.compile(r"\[HFBTHO_GPU_BACKEND_ERROR\]", re.IGNORECASE),
    re.compile(r"\bCUDA\s+Error\b", re.IGNORECASE),
    re.compile(r"\billegal memory access\b", re.IGNORECASE),
    re.compile(r"\bcuSolver error\b", re.IGNORECASE),
    re.compile(r"\bcusolver\w*\s+failed\b", re.IGNORECASE),
    re.compile(r"\bCUSOLVER_STATUS_[A-Z_]+", re.IGNORECASE),
    re.compile(r"\bCUBLAS_STATUS_[A-Z_]+", re.IGNORECASE),
    re.compile(r"\bgpu_dsyevd\b.*\binfo\s*=\s*[-+]?[1-9]\d*\b", re.IGNORECASE),
    re.compile(r"\bcuSolver\b.*\binfo\s*=\s*[-+]?[1-9]\d*\b", re.IGNORECASE),
)
NONFINITE_MARKER = re.compile(r"\b(?:nan|NaN|Inf|Infinity)\b")


def validation_log_paths(output: Path, run_dir: Path | None = None) -> list[Path]:
    paths = [output]
    if run_dir is not None:
        for name in ("hfbtho.out", "thoout.dat", "run.log", "stderr.log"):
            path = run_dir / name
            if path not in paths:
                paths.append(path)
    return paths


def validation_failure_status(output: Path, run_dir: Path | None = None) -> str:
    for path in validation_log_paths(output, run_dir):
        if not path.exists():
            continue
        text = path.read_text(errors="replace")
        if any(pattern.search(text) for pattern in FATAL_GPU_MARKERS):
            return "fatal_marker_seen"
        if NONFINITE_MARKER.search(text):
            return "nan_marker_seen"
    return ""


TERMCACHE_LAYOUT_ACTIVATION_PRIORITY: tuple[tuple[str, str, str], ...] = (
    (
        "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN",
        "HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN",
        "hfb1022",
    ),
    (
        "HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK",
        "HFB1021_PHASE2_TERMCACHE_U24_WORDPACK",
        "hfb1021",
    ),
    (
        "HFBTHO_HFB982_PHASE2_TERMCACHE_U24",
        "HFB982_PHASE2_TERMCACHE_U24",
        "hfb982",
    ),
)


def requested_termcache_layout_status(
    env_delta: dict[str, str], run_dir: Path
) -> str:
    selected: tuple[str, str, str] | None = next(
        (
            spec
            for spec in TERMCACHE_LAYOUT_ACTIVATION_PRIORITY
            if parsed_bool(env_delta.get(spec[0])) is True
        ),
        None,
    )
    if selected is None:
        return ""
    run_log = run_dir / "run.log"
    if not run_log.exists():
        return f"{selected[2]}_activation_missing"
    lines = run_log.read_text(errors="replace").splitlines()
    layout_lines = {
        marker: [line for line in lines if line.startswith(f"[{marker}]")]
        for _, marker, _ in TERMCACHE_LAYOUT_ACTIVATION_PRIORITY
    }
    selected_lines = layout_lines[selected[1]]
    if len(selected_lines) != 1:
        return f"{selected[2]}_activation_count_{len(selected_lines)}"
    fields = {
        item.group("key").lower(): item.group("value").strip().lower()
        for item in RESIDENCY_FIELD.finditer(selected_lines[0])
    }
    if fields.get("status") != "active":
        return f"{selected[2]}_activation_{fields.get('status', 'missing_status')}"
    competing_markers = [
        marker
        for marker, marker_lines in layout_lines.items()
        if marker != selected[1]
        and marker_lines
    ]
    if competing_markers:
        return f"{selected[2]}_competing_layout_marker"

    if selected[2] == "hfb1022":
        try:
            active_pairs = int(fields["active_pairs"])
            total_terms = int(fields["total_terms"])
            unique_templates = int(fields["unique_templates"])
            unique_terms = int(fields["unique_terms"])
            replication = float(fields["replication"])
            max_reuse = int(fields["max_reuse"])
            kind1_pairs = int(fields["kind1_pairs"])
            kind2_pairs = int(fields["kind2_pairs"])
            kind1_terms = int(fields["kind1_terms"])
            kind2_terms = int(fields["kind2_terms"])
            verified_terms = int(fields["verified_terms"])
            compact_mib = float(fields["compact_mib"])
            saved_mib = float(fields["saved_mib"])
        except (KeyError, ValueError):
            return "hfb1022_activation_telemetry_malformed"
        telemetry_ok = (
            active_pairs > 0
            and total_terms > 0
            and 0 < unique_templates <= active_pairs
            and 0 < unique_terms <= total_terms
            and math.isfinite(replication)
            and replication >= 1.0
            and math.isclose(
                replication,
                total_terms / unique_terms,
                rel_tol=1.0e-6,
                abs_tol=1.0e-12,
            )
            and 1 <= max_reuse <= active_pairs
            and kind1_pairs >= 0
            and kind2_pairs >= 0
            and kind1_terms >= 0
            and kind2_terms >= 0
            and kind1_pairs + kind2_pairs == active_pairs
            and kind1_terms + kind2_terms == total_terms
            and verified_terms == total_terms
            and math.isfinite(compact_mib)
            and compact_mib > 0.0
            and math.isfinite(saved_mib)
            and saved_mib > 0.0
        )
        if not telemetry_ok:
            return "hfb1022_activation_telemetry_inconsistent"
    elif selected[2] == "hfb1021":
        try:
            total_terms = int(fields["total_terms"])
            verified_values = int(fields["verified_values"])
        except (KeyError, ValueError):
            return "hfb1021_activation_telemetry_malformed"
        if total_terms <= 0 or verified_values != 7 * total_terms:
            return "hfb1021_activation_telemetry_inconsistent"
    return ""


def requested_hfb1023_shadow_status(
    env_delta: dict[str, str], run_dir: Path
) -> str:
    """Require every requested HFB1023 shadow pass to be complete and bit-exact."""
    if parsed_bool(
        env_delta.get("HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW")
    ) is not True:
        return ""
    run_log = run_dir / "run.log"
    if not run_log.exists():
        return "hfb1023_shadow_marker_missing"
    marker = "[HFB1023_PHASE2_TERMORDER_OWNER]"
    lines = [
        line
        for line in run_log.read_text(errors="replace").splitlines()
        if line.startswith(marker)
    ]
    if not lines:
        return "hfb1023_shadow_marker_missing"

    expected_shape: tuple[int, int, int, int] | None = None
    previous_iteration = 0
    previous_epoch = 0
    previous_epoch_calls = 0

    def parse_ratio(raw: str) -> tuple[int, int]:
        numerator, denominator = raw.split("/", 1)
        return int(numerator), int(denominator)

    for call_index, line in enumerate(lines, 1):
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1023_shadow_fallback"
        if status == "rejected":
            return "hfb1023_shadow_rejected"
        if status != "verified":
            return "hfb1023_shadow_status_malformed"
        try:
            iteration = int(fields["iter"])
            epoch = int(fields["epoch"])
            epoch_calls = int(fields["epoch_calls"])
            exact_calls = int(fields["exact_calls"])
            pairs = parse_ratio(fields["pairs"])
            terms = parse_ratio(fields["terms"])
            claims = parse_ratio(fields["claims"])
            duplicate_claims = int(fields["duplicate_claims"])
            mismatches = int(fields["mismatches"])
            checked_values = int(fields["checked_values"])
            first_field = int(fields["first_field"])
            first_index = int(fields["first_index"])
            production_bits = fields["production_bits"]
            shadow_bits = fields["shadow_bits"]
            int(production_bits, 16)
            int(shadow_bits, 16)
        except (KeyError, ValueError):
            return "hfb1023_shadow_telemetry_malformed"
        shape = (pairs[1], terms[1], claims[1], checked_values)
        same_epoch = epoch == previous_epoch
        next_epoch = epoch == previous_epoch + 1
        epoch_sequence_ok = (
            (same_epoch and epoch_calls == previous_epoch_calls + 1)
            or (next_epoch and epoch_calls == 1)
        )
        consistent = (
            fields.get("mode") == "shadow"
            and iteration >= previous_iteration
            and iteration > 0
            and epoch > 0
            and epoch_sequence_ok
            and exact_calls == call_index
            and pairs[0] == pairs[1]
            and pairs[1] > 0
            and terms[0] == terms[1]
            and terms[1] > 0
            and claims[0] == claims[1]
            and claims[1] == 2 * pairs[1]
            and duplicate_claims == 0
            and mismatches == 0
            and checked_values > 0
            and checked_values % 3 == 0
            and first_field == (1 << 64) - 1
            and first_index == (1 << 64) - 1
            and re.fullmatch(r"[0-9a-f]{16}", production_bits) is not None
            and re.fullmatch(r"[0-9a-f]{16}", shadow_bits) is not None
            and production_bits == "0000000000000000"
            and shadow_bits == "0000000000000000"
            and (not same_epoch or expected_shape is None or shape == expected_shape)
        )
        if not consistent:
            return "hfb1023_shadow_telemetry_inconsistent"
        expected_shape = shape
        previous_iteration = iteration
        previous_epoch = epoch
        previous_epoch_calls = epoch_calls
    return ""


def requested_hfb1024_shadow_status(
    env_delta: dict[str, str], run_dir: Path
) -> str:
    """Require the selected HFB1024 raw-field shadow to be complete and exact."""
    if parsed_bool(
        env_delta.get("HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW")
    ) is not True:
        return ""
    run_log = run_dir / "run.log"
    if not run_log.exists():
        return "hfb1024_shadow_marker_missing"
    text = run_log.read_text(errors="replace")
    census_marker = "[HFB1024_PHASE2_KIND_CENSUS]"
    shadow_marker = "[HFB1024_PHASE2_KIND2_ZERO_DIRECT]"
    census_lines = [line for line in text.splitlines() if census_marker in line]
    shadow_lines = [line for line in text.splitlines() if shadow_marker in line]
    if not census_lines:
        return "hfb1024_census_marker_missing"
    if not shadow_lines:
        return "hfb1024_shadow_marker_missing"

    target_iteration = 1
    target_raw = env_delta.get(
        "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW_ITER"
    )
    if target_raw is not None:
        normalized = target_raw.strip()
        if re.fullmatch(r"[+-]?\d+", normalized):
            parsed_target = int(normalized)
            if 0 <= parsed_target <= (1 << 31) - 1:
                target_iteration = parsed_target

    census_shape: tuple[int, int, int, int, int, int, int] | None = None
    for line in census_lines:
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1024_census_fallback"
        if status == "rejected":
            return "hfb1024_census_rejected"
        if status != "active":
            return "hfb1024_census_status_malformed"
        try:
            active_pairs = int(fields["active_pairs"])
            total_terms = int(fields["total_terms"])
            visited_pairs = int(fields["visited_pairs"])
            zero_pairs = int(fields["zero_pairs"])
            kind1_pairs = int(fields["kind1_pairs"])
            kind2_pairs = int(fields["kind2_pairs"])
            mixed_pairs = int(fields["mixed_pairs"])
            invalid_pairs = int(fields["invalid_pairs"])
            kind1_terms = int(fields["kind1_terms"])
            kind2_terms = int(fields["kind2_terms"])
            observed_terms = int(fields["observed_terms"])
            mapped_pairs = int(fields["mapped_pairs"])
            owner_claims = int(fields["owner_claims"])
            duplicate_claims = int(fields["duplicate_claims"])
            executable_kind1_terms = int(fields["executable_kind1_terms"])
            executable_kind2_terms = int(fields["executable_kind2_terms"])
            pair_dispatch_errors = int(fields["pair_dispatch_errors"])
            pruned_atomic_updates = int(fields["pruned_atomic_updates"])
        except (KeyError, ValueError):
            return "hfb1024_census_telemetry_malformed"
        shape = (
            active_pairs,
            zero_pairs,
            kind1_pairs,
            kind2_pairs,
            kind1_terms,
            kind2_terms,
            pruned_atomic_updates,
        )
        consistent = (
            active_pairs > 0
            and total_terms > 0
            and visited_pairs == active_pairs
            and zero_pairs >= 0
            and kind1_pairs >= 0
            and kind2_pairs > 0
            and zero_pairs + kind1_pairs + kind2_pairs == active_pairs
            and mixed_pairs == 0
            and invalid_pairs == 0
            and kind1_terms >= 0
            and kind2_terms > 0
            and kind1_terms + kind2_terms == total_terms
            and observed_terms == total_terms
            and mapped_pairs == active_pairs
            and owner_claims == 2 * (active_pairs - zero_pairs)
            and duplicate_claims == 0
            and executable_kind1_terms == kind1_terms
            and executable_kind2_terms == kind2_terms
            and pair_dispatch_errors == 0
            and pruned_atomic_updates == 4 * executable_kind2_terms
            and (census_shape is None or census_shape == shape)
        )
        if not consistent:
            return "hfb1024_census_telemetry_inconsistent"
        census_shape = shape

    assert census_shape is not None
    previous_epoch = 0
    expected_checked_values: int | None = None
    for call_index, line in enumerate(shadow_lines, 1):
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1024_shadow_fallback"
        if status == "rejected":
            return "hfb1024_shadow_rejected"
        if status != "verified":
            return "hfb1024_shadow_status_malformed"
        try:
            iteration = int(fields["iter"])
            epoch = int(fields["epoch"])
            exact_calls = int(fields["exact_calls"])
            active_pairs = int(fields["active_pairs"])
            zero_pairs = int(fields["zero_pairs"])
            kind1_pairs = int(fields["kind1_pairs"])
            kind2_pairs = int(fields["kind2_pairs"])
            kind1_terms = int(fields["kind1_terms"])
            kind2_terms = int(fields["kind2_terms"])
            mapped_pairs = int(fields["mapped_pairs"])
            owner_claims = int(fields["owner_claims"])
            duplicate_claims = int(fields["duplicate_claims"])
            pair_dispatch_errors = int(fields["pair_dispatch_errors"])
            pruned_atomic_updates = int(fields["pruned_atomic_updates"])
            stats_prefix_nonzero = int(fields["stats_prefix_nonzero"])
            mismatches = int(fields["mismatches"])
            checked_values = int(fields["checked_values"])
            first_field = int(fields["first_field"])
            first_index = int(fields["first_index"])
            production_bits = fields["production_bits"]
            shadow_bits = fields["shadow_bits"]
            int(production_bits, 16)
            int(shadow_bits, 16)
        except (KeyError, ValueError):
            return "hfb1024_shadow_telemetry_malformed"
        shape = (
            active_pairs,
            zero_pairs,
            kind1_pairs,
            kind2_pairs,
            kind1_terms,
            kind2_terms,
            pruned_atomic_updates,
        )
        consistent = (
            fields.get("mode") == "shadow"
            and iteration == target_iteration
            and epoch > 0
            and epoch >= previous_epoch
            and exact_calls == call_index
            and shape == census_shape
            and mapped_pairs == active_pairs
            and owner_claims == 2 * (active_pairs - zero_pairs)
            and duplicate_claims == 0
            and pair_dispatch_errors == 0
            and stats_prefix_nonzero == 0
            and mismatches == 0
            and checked_values > 0
            and checked_values % 3 == 0
            and (
                expected_checked_values is None
                or checked_values == expected_checked_values
            )
            and first_field == (1 << 64) - 1
            and first_index == (1 << 64) - 1
            and re.fullmatch(r"[0-9a-f]{16}", production_bits) is not None
            and re.fullmatch(r"[0-9a-f]{16}", shadow_bits) is not None
            and production_bits == "0000000000000000"
            and shadow_bits == "0000000000000000"
        )
        if not consistent:
            return "hfb1024_shadow_telemetry_inconsistent"
        previous_epoch = epoch
        expected_checked_values = checked_values
    return ""


HFB1023_OWNER_ENV = "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER"
HFB1023_OWNER_CONFLICT_ENVS = (
    "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW",
    "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW",
    "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER",
    "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN",
    "HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK",
    "HFBTHO_HFB982_PHASE2_TERMCACHE_U24",
    "HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2",
    "HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE",
    "HFBTHO_HFB343_ZRHO_POINT_TRACE",
    "HFBTHO_HFB979_GOGNY_PHASE_GRAPH",
)


def requested_hfb1023_owner_status(
    env_delta: dict[str, str], run_dir: Path
) -> str:
    """Require the requested HFB1023 owner to cover every device-field call."""
    raw_owner = env_delta.get(HFB1023_OWNER_ENV)
    owner_enabled = parsed_bool(raw_owner)
    if raw_owner is None or owner_enabled is False:
        return ""
    if owner_enabled is not True:
        return "hfb1023_owner_env_malformed"
    if any(parsed_bool(env_delta.get(name)) is True for name in HFB1023_OWNER_CONFLICT_ENVS):
        return "hfb1023_owner_conflicting_switch"

    run_log = run_dir / "run.log"
    if not run_log.exists():
        return "hfb1023_owner_marker_missing"
    lines = run_log.read_text(errors="replace").splitlines()
    marker = "[HFB1023_PHASE2_TERMORDER_OWNER]"
    owner_lines = []
    for line in lines:
        if marker not in line:
            continue
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        if fields.get("mode") == "owner":
            owner_lines.append((line, fields))
    if not owner_lines:
        return "hfb1023_owner_marker_missing"

    def parse_ratio(raw: str) -> tuple[int, int]:
        numerator, denominator = raw.split("/", 1)
        return int(numerator), int(denominator)

    owner_iterations: list[int] = []
    previous_iteration = 0
    expected_shape: tuple[int, int] | None = None
    for call_index, (_, fields) in enumerate(owner_lines, 1):
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1023_owner_fallback"
        if status == "rejected":
            return "hfb1023_owner_rejected"
        if status != "owned":
            return "hfb1023_owner_status_malformed"
        try:
            iteration = int(fields["iter"])
            owner_calls = int(fields["owner_calls"])
            launches = parse_ratio(fields["launches"])
            active_pairs = parse_ratio(fields["active_pairs"])
            census_epoch = int(fields["census_epoch"])
            visited_pairs = int(fields["visited_pairs"])
            zero_pairs = int(fields["zero_pairs"])
            mapped_pairs = int(fields["mapped_pairs"])
            owner_claims = int(fields["owner_claims"])
            duplicate_claims = int(fields["duplicate_claims"])
            pair_dispatch_errors = int(fields["pair_dispatch_errors"])
        except (KeyError, ValueError):
            return "hfb1023_owner_telemetry_malformed"
        shape = (launches[1], active_pairs[1], census_epoch)
        consistent = (
            fields.get("path") in {"pipeline", "serial"}
            and iteration > 0
            and iteration >= previous_iteration
            and owner_calls == call_index
            and launches[0] == launches[1]
            and launches[1] > 0
            and active_pairs[0] == active_pairs[1]
            and active_pairs[1] > 0
            and census_epoch > 0
            and visited_pairs == active_pairs[1]
            and zero_pairs == 0
            and mapped_pairs == active_pairs[1]
            and owner_claims == 2 * active_pairs[1]
            and duplicate_claims == 0
            and pair_dispatch_errors == 0
            and (expected_shape is None or shape == expected_shape)
        )
        if not consistent:
            return "hfb1023_owner_telemetry_inconsistent"
        owner_iterations.append(iteration)
        previous_iteration = iteration
        expected_shape = shape

    residency_iterations: list[int] = []
    for line in lines:
        fields = _residency_fields(line)
        if fields is None or "gamdel_iter" not in fields:
            continue
        try:
            iteration = int(fields["gamdel_iter"])
        except ValueError:
            return "hfb1023_owner_residency_telemetry_malformed"
        if iteration <= 0:
            continue
        if (
            fields.get("field_path") != "device"
            or fields.get("field_source") != "device_field_kernel"
            or fields.get("pack_fallback") != "no"
            or fields.get("brout_d2h_for_cpu_mix") != "no"
            or fields.get("brin_h2d_after_cpu_mix") != "no"
            or fields.get("broyden") not in {"gpu", "cpu"}
        ):
            return "hfb1023_owner_residency_inconsistent"
        residency_iterations.append(iteration)
    if not residency_iterations:
        return "hfb1023_owner_residency_marker_missing"
    if owner_iterations != residency_iterations:
        return "hfb1023_owner_call_coverage_inconsistent"
    return ""


HFB1024_OWNER_ENV = "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER"
HFB1024_OWNER_CONFLICT_ENVS = (
    "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW",
    "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW",
    "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER",
    "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN",
    "HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK",
    "HFBTHO_HFB982_PHASE2_TERMCACHE_U24",
    "HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2",
    "HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE",
    "HFBTHO_HFB343_ZRHO_POINT_TRACE",
)


def requested_hfb1024_owner_status(
    env_delta: dict[str, str], run_dir: Path
) -> str:
    """Require the requested HFB1024 owner to cover every device-field call."""
    raw_owner = env_delta.get(HFB1024_OWNER_ENV)
    owner_enabled = parsed_bool(raw_owner)
    if raw_owner is None or owner_enabled is False:
        return ""
    if owner_enabled is not True:
        return "hfb1024_owner_env_malformed"
    if any(parsed_bool(env_delta.get(name)) is True for name in HFB1024_OWNER_CONFLICT_ENVS):
        return "hfb1024_owner_conflicting_switch"

    run_log = run_dir / "run.log"
    if not run_log.exists():
        return "hfb1024_owner_marker_missing"
    lines = run_log.read_text(errors="replace").splitlines()
    owner_marker = "[HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER]"
    owner_lines = [line for line in lines if owner_marker in line]
    if not owner_lines:
        return "hfb1024_owner_marker_missing"

    # Surface an explicit runtime fallback/rejection before asking for the
    # detailed census that an out-of-envelope request cannot produce.
    for line in owner_lines:
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1024_owner_fallback"
        if status == "rejected":
            return "hfb1024_owner_rejected"
        if status != "active":
            return "hfb1024_owner_status_malformed"

    census_marker = "[HFB1024_PHASE2_KIND_CENSUS]"
    census_lines = [line for line in lines if census_marker in line]
    if not census_lines:
        return "hfb1024_census_marker_missing"
    census: dict[str, int] | None = None
    census_epochs: list[int] = []
    census_keys = (
        "active_pairs",
        "total_terms",
        "visited_pairs",
        "zero_pairs",
        "kind1_pairs",
        "kind2_pairs",
        "mixed_pairs",
        "invalid_pairs",
        "kind1_terms",
        "kind2_terms",
        "observed_terms",
        "mapped_pairs",
        "owner_claims",
        "duplicate_claims",
        "executable_kind1_terms",
        "executable_kind2_terms",
        "pair_dispatch_errors",
        "pruned_atomic_updates",
    )
    for line in census_lines:
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        status = fields.get("status", "")
        if status == "fallback":
            return "hfb1024_census_fallback"
        if status == "rejected":
            return "hfb1024_census_rejected"
        if status != "active":
            return "hfb1024_census_status_malformed"
        try:
            census_epoch = int(fields["epoch"])
            current = {key: int(fields[key]) for key in census_keys}
        except (KeyError, ValueError):
            return "hfb1024_census_telemetry_malformed"
        active_pairs = current["active_pairs"]
        total_terms = current["total_terms"]
        zero_pairs = current["zero_pairs"]
        kind1_pairs = current["kind1_pairs"]
        kind2_pairs = current["kind2_pairs"]
        kind1_terms = current["kind1_terms"]
        kind2_terms = current["kind2_terms"]
        consistent = (
            active_pairs > 0
            and total_terms > 0
            and current["visited_pairs"] == active_pairs
            and zero_pairs >= 0
            and kind1_pairs >= 0
            and kind2_pairs > 0
            and zero_pairs + kind1_pairs + kind2_pairs == active_pairs
            and current["mixed_pairs"] == 0
            and current["invalid_pairs"] == 0
            and kind1_terms >= 0
            and kind2_terms > 0
            and kind1_terms + kind2_terms == total_terms
            and current["observed_terms"] == total_terms
            and current["mapped_pairs"] == active_pairs
            and current["owner_claims"] == 2 * (active_pairs - zero_pairs)
            and current["duplicate_claims"] == 0
            and current["executable_kind1_terms"] == kind1_terms
            and current["executable_kind2_terms"] == kind2_terms
            and current["pair_dispatch_errors"] == 0
            and current["pruned_atomic_updates"] == 4 * kind2_terms
            and census_epoch > 0
            and (
                not census_epochs
                or census_epoch == census_epochs[-1] + 1
            )
            and (census is None or current == census)
        )
        if not consistent:
            return "hfb1024_census_telemetry_inconsistent"
        census = current
        census_epochs.append(census_epoch)
    assert census is not None

    def parse_ratio(raw: str) -> tuple[int, int]:
        numerator, denominator = raw.split("/", 1)
        return int(numerator), int(denominator)

    owner_iterations: list[int] = []
    previous_iteration = 0
    previous_census_epoch = 0
    previous_epoch_calls = 0
    owner_shape_keys = (
        "active_pairs",
        "total_terms",
        "zero_pairs",
        "kind1_pairs",
        "kind2_pairs",
        "kind1_terms",
        "kind2_terms",
        "mapped_pairs",
        "owner_claims",
        "duplicate_claims",
        "pair_dispatch_errors",
        "pruned_atomic_updates",
    )
    for call_index, line in enumerate(owner_lines, 1):
        fields = {
            item.group("key").lower(): item.group("value").strip().lower()
            for item in RESIDENCY_FIELD.finditer(line)
        }
        try:
            iteration = int(fields["iter"])
            owner_calls = int(fields["owner_calls"])
            epoch_calls = int(fields["epoch_calls"])
            census_epoch = int(fields["census_epoch"])
            launches = parse_ratio(fields["launches"])
            pairs = parse_ratio(fields["pairs"])
            candidate_launches = int(fields["candidate_launches"])
            expected_launches = int(fields["expected_launches"])
            canonical_launches = int(fields["canonical_launches"])
            dispatched_active_pairs = int(fields["dispatched_active_pairs"])
            expected_active_pairs = int(fields["expected_active_pairs"])
            owner_shape = {key: int(fields[key]) for key in owner_shape_keys}
        except (KeyError, ValueError):
            return "hfb1024_owner_telemetry_malformed"
        same_epoch = census_epoch == previous_census_epoch
        next_epoch = census_epoch > previous_census_epoch
        epoch_sequence_ok = (
            same_epoch and epoch_calls == previous_epoch_calls + 1
        ) or (
            next_epoch
            and census_epoch in census_epochs
            and epoch_calls == 1
        )
        consistent = (
            fields.get("mode") == "owner"
            and fields.get("status") == "active"
            and fields.get("path") in {"pipeline", "serial"}
            and fields.get("graph") in {"0", "off", "false"}
            and iteration > 0
            and iteration >= previous_iteration
            and owner_calls == call_index
            and epoch_sequence_ok
            and launches[0] == launches[1]
            and launches[1] > 0
            and launches == (candidate_launches, expected_launches)
            and pairs[0] == pairs[1]
            and pairs[1] == census["active_pairs"]
            and pairs == (dispatched_active_pairs, expected_active_pairs)
            and canonical_launches == 0
            and all(owner_shape[key] == census[key] for key in owner_shape_keys)
        )
        if not consistent:
            return "hfb1024_owner_telemetry_inconsistent"
        owner_iterations.append(iteration)
        previous_iteration = iteration
        previous_census_epoch = census_epoch
        previous_epoch_calls = epoch_calls

    residency_iterations: list[int] = []
    for line in lines:
        fields = _residency_fields(line)
        if fields is None or "gamdel_iter" not in fields:
            continue
        try:
            iteration = int(fields["gamdel_iter"])
        except ValueError:
            return "hfb1024_owner_residency_telemetry_malformed"
        if iteration <= 0:
            continue
        if (
            fields.get("field_path") != "device"
            or fields.get("field_source") != "device_field_kernel"
            or fields.get("pack_fallback") != "no"
            or fields.get("brout_d2h_for_cpu_mix") != "no"
            or fields.get("brin_h2d_after_cpu_mix") != "no"
            or fields.get("broyden") not in {"gpu", "cpu"}
        ):
            return "hfb1024_owner_residency_inconsistent"
        residency_iterations.append(iteration)
    if not residency_iterations:
        return "hfb1024_owner_residency_marker_missing"
    if owner_iterations != residency_iterations:
        return "hfb1024_owner_call_coverage_inconsistent"
    return ""


def solver_status(output: Path, run_dir: Path | None = None) -> str:
    validation_status = validation_failure_status(output, run_dir)
    if validation_status:
        return validation_status
    if not output.exists():
        return "missing"
    text = output.read_text(errors="replace")
    if "HFBTHO_SOLVER ended without errors" in text:
        final_energy = parse_energy(output)
        if not is_finite_number(final_energy):
            return "missing_final_energy"
        final_energy_value = float(final_energy.replace("D", "E").replace("d", "e"))
        terminal_energy = terminal_normal_iteration_energy(output)
        if raw_iteration_rows(output) and terminal_energy is None:
            return "missing_terminal_normal_iteration_energy"
        if terminal_energy is not None and abs(terminal_energy - final_energy_value) > TERMINAL_ROW_ENERGY_TOL:
            return "terminal_row_energy_mismatch"
        return "ended_without_errors"
    if "ERROR" in text or "STOP" in text:
        return "error_marker_seen"
    return "ended_marker_missing"


def compare_reference(run_output: Path, reference_output: Path | None, run_dir: Path) -> dict[str, str]:
    return compare_reference_with_policy(run_output, reference_output, run_dir, compare_rows=True)


def compare_reference_with_policy(
    run_output: Path,
    reference_output: Path | None,
    run_dir: Path,
    compare_rows: bool,
) -> dict[str, str]:
    current_energy = parse_energy(run_output)
    current_rows = count_iteration_rows(run_output)
    if reference_output is None or not reference_output.exists():
        return {
            "current_energy": current_energy,
            "reference_energy": "",
            "energy_diff": "nan",
            "final_observable_diff": "",
            "final_observable_diff_reason": "missing_reference_output",
            "current_rows": str(current_rows),
            "reference_rows": "0",
            "rows_physics_diff_status": "no_reference",
            "rows_physics_diff_reason": "missing_reference_output",
        }

    reference_energy = parse_energy(reference_output)
    try:
        energy_diff = f"{float(current_energy) - float(reference_energy):.12g}"
    except ValueError:
        energy_diff = "nan"

    current_raw = raw_iteration_rows(run_output)
    reference_raw = raw_iteration_rows(reference_output)
    current_norm = [normalized_iteration_row(row) for row in current_raw]
    reference_norm = [normalized_iteration_row(row) for row in reference_raw]
    rows_status, rows_reason = classify_iteration_row_status(current_raw, reference_raw)
    if not compare_rows:
        rows_status = "skip_policy"
        rows_reason = "row_compare_disabled_by_policy"
    (run_dir / "current_rows_physics.txt").write_text("\n".join(current_norm) + ("\n" if current_norm else ""))
    (run_dir / "reference_rows_physics.txt").write_text("\n".join(reference_norm) + ("\n" if reference_norm else ""))
    run_observable_output = run_output.with_name("thoout.dat")
    reference_observable_output = reference_output.with_name("thoout.dat")
    if run_observable_output.exists() and reference_observable_output.exists():
        observable_diff, observable_reason = output_observable_diff(
            reference_observable_output, run_observable_output
        )
    else:
        observable_diff, observable_reason = output_observable_diff(reference_output, run_output)

    return {
        "current_energy": current_energy,
        "reference_energy": reference_energy,
        "energy_diff": energy_diff,
        "final_observable_diff": "" if observable_diff is None else f"{observable_diff:.6e}",
        "final_observable_diff_reason": observable_reason,
        "current_rows": str(current_rows),
        "reference_rows": str(count_iteration_rows(reference_output)),
        "rows_physics_diff_status": rows_status,
        "rows_physics_diff_reason": rows_reason,
    }


def reference_comparison_failed(summary: dict[str, str]) -> bool:
    """Return true when an available reference disproves the run result.

    A missing reference keeps manual smoke runs usable, but once a reference is
    present the run command must not reduce validation to process completion.
    The near-threshold row classifier is an intentional numerical-tail
    allowance; an ordinary row mismatch remains a hard failure.
    """
    row_status = summary.get("rows_physics_diff_status", "")
    if row_status == "no_reference":
        return False
    if not summary.get("reference_energy", ""):
        return True
    try:
        energy_diff = float(summary.get("energy_diff", "nan"))
    except ValueError:
        return True
    if not math.isfinite(energy_diff) or abs(energy_diff) > TERMINAL_ROW_ENERGY_TOL:
        return True

    if row_status not in {"0", "skip_policy", NEAR_THRESHOLD_ROW_STATUS}:
        return True

    observable_raw = summary.get("final_observable_diff", "")
    if observable_raw:
        try:
            observable_diff = float(observable_raw)
        except ValueError:
            return True
        if not math.isfinite(observable_diff) or observable_diff > TERMINAL_ROW_ENERGY_TOL:
            return True
    return False


def parse_transfer_audit(run_log: Path, out_path: Path) -> dict[str, str]:
    pattern = re.compile(r"^\[GPU_AUDIT\]\s+(H2D|D2H)\s+(\S+)\s+(\d+)\s+bytes\s+([0-9.Ee+-]+)\s+s")
    totals: dict[tuple[str, str], dict[str, float]] = {}
    if run_log.exists():
        for line in run_log.read_text(errors="replace").splitlines():
            match = pattern.search(line)
            if not match:
                continue
            direction, label, bytes_raw, seconds_raw = match.groups()
            key = (direction, label)
            entry = totals.setdefault(key, {"count": 0.0, "bytes": 0.0, "seconds": 0.0})
            entry["count"] += 1
            entry["bytes"] += float(bytes_raw)
            entry["seconds"] += float(seconds_raw)

    with out_path.open("w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t")
        writer.writerow(("direction", "label", "count", "mib", "seconds"))
        for (direction, label), entry in sorted(totals.items(), key=lambda item: item[1]["bytes"], reverse=True):
            writer.writerow(
                (
                    direction,
                    label,
                    f"{int(entry['count'])}",
                    f"{entry['bytes'] / (1024.0 * 1024.0):.3f}",
                    f"{entry['seconds']:.6f}",
                )
            )

    h2d = sum(entry["bytes"] for (direction, _), entry in totals.items() if direction == "H2D")
    d2h = sum(entry["bytes"] for (direction, _), entry in totals.items() if direction == "D2H")
    seconds = sum(entry["seconds"] for entry in totals.values())
    top = []
    for (direction, label), entry in sorted(totals.items(), key=lambda item: item[1]["bytes"], reverse=True)[:3]:
        top.append(f"{direction}:{label}:{entry['bytes'] / (1024.0 * 1024.0):.1f}MiB/{int(entry['count'])}x")
    while len(top) < 3:
        top.append("")
    return {
        "transfer_h2d_mib": f"{h2d / (1024.0 * 1024.0):.3f}",
        "transfer_d2h_mib": f"{d2h / (1024.0 * 1024.0):.3f}",
        "transfer_time_sec": f"{seconds:.6f}",
        "top_transfer_1": top[0],
        "top_transfer_2": top[1],
        "top_transfer_3": top[2],
    }


def parse_gpu_profile_audit(run_log: Path, out_path: Path) -> dict[str, str]:
    pattern = re.compile(r"^\[GPU_PROFILE\]\s+(\S+)\s+.*\bseconds=\s*([0-9.Ee+-]+)")
    totals: dict[str, dict[str, float]] = {}
    if run_log.exists():
        for line in run_log.read_text(errors="replace").splitlines():
            match = pattern.search(line)
            if not match:
                continue
            label, seconds_raw = match.groups()
            entry = totals.setdefault(label, {"count": 0.0, "seconds": 0.0})
            entry["count"] += 1
            entry["seconds"] += float(seconds_raw)

    with out_path.open("w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t")
        writer.writerow(("label", "count", "seconds"))
        for label, entry in sorted(totals.items(), key=lambda item: item[1]["seconds"], reverse=True):
            writer.writerow((label, f"{int(entry['count'])}", f"{entry['seconds']:.6f}"))

    total_wall_entries = [
        entry["seconds"] for label, entry in totals.items() if label.endswith("_total_wall")
    ]
    seconds = sum(total_wall_entries) if total_wall_entries else sum(entry["seconds"] for entry in totals.values())
    top = []
    for label, entry in sorted(totals.items(), key=lambda item: item[1]["seconds"], reverse=True)[:3]:
        top.append(f"{label}:{entry['seconds']:.3f}s/{int(entry['count'])}x")
    while len(top) < 3:
        top.append("")
    return {
        "gpu_profile_time_sec": f"{seconds:.6f}",
        "top_gpu_profile_1": top[0],
        "top_gpu_profile_2": top[1],
        "top_gpu_profile_3": top[2],
    }


def find_reference(case: CaseSpec, reference_root: Path | None) -> Path | None:
    if reference_root is None:
        return None
    direct_candidates = [
        reference_root,
        reference_root / "hfbtho.out",
        reference_root / "thoout.dat",
    ]
    for candidate in direct_candidates:
        if candidate.is_file():
            return candidate
    candidates = [
        reference_root / case.name / "hfbtho.out",
        reference_root / case.name / "thoout.dat",
        reference_root / "data" / "outputs" / "reference_extracted" / case.name / "hfbtho.out",
        reference_root / "data" / "outputs" / "reference_extracted" / case.name / "thoout.dat",
        reference_root / case.name,
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def find_reference_seed(seed_case: str, seed_file: str, reference_root: Path | None) -> Path | None:
    if reference_root is None:
        return None
    candidates = [
        reference_root / seed_case / seed_file,
        reference_root / "data" / "outputs" / "reference_extracted" / seed_case / seed_file,
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def coverage_inventory(cases: list[CaseSpec], catalog: dict[str, ReferenceSpec]) -> list[dict[str, object]]:
    inventory: list[dict[str, object]] = []
    for case in cases:
        metadata = parse_namelist(case.namelist) if case.namelist.exists() else {}
        reference_spec = resolve_reference_spec(case, catalog)
        reference_root = reference_spec.reference_root if reference_spec is not None else None
        reference_output = find_reference(case, reference_root)
        inventory.append(
            {
                "case": case,
                "metadata": metadata,
                "reference_spec": reference_spec,
                "reference_root": reference_root,
                "reference_output": reference_output,
            }
        )
    return inventory


def has_tag(case: CaseSpec, tag: str) -> bool:
    return tag in case.tags


def coverage_target_matches(
    target: CoverageTarget,
    case: CaseSpec,
    metadata: dict[str, str],
    scope: str,
) -> bool:
    if not metadata:
        return False

    force_family = normalized_force_family(metadata.get("functional", ""))
    if target.category == "force-family":
        return force_family == normalized_force_family(target.target)

    require_gogny = scope == "gogny"
    if require_gogny and not is_gogny_force(metadata):
        return False

    icou = metadata_int(metadata, "icou")
    n_shells = metadata_int(metadata, "n_shells")
    target_name = target.target
    if target.category == "coulomb":
        try:
            return icou == int(target_name.split("=", 1)[1])
        except (IndexError, ValueError):
            return False

    if target.category != "physics-variant":
        return False

    if target_name == "small-even-even":
        return is_even_even(metadata) and is_zero_temperature(metadata) and n_shells <= 12 and not has_blocking(metadata)
    if target_name == "large-even-even":
        return is_large_even_even_core(metadata)
    if target_name == "deformed-constrained":
        return has_constraints(metadata) or has_tag(case, "deformed") or has_tag(case, "constrained")
    if target_name == "neck-fission":
        return metadata_bool(metadata, "neck_on") or is_collective_or_fission(metadata)
    if target_name == "odd-neutron":
        return (
            metadata_int(metadata, "n_neutrons") % 2 == 1
            or metadata_bool(metadata, "neutron_blocking_on")
            or has_tag(case, "odd-neutron")
        )
    if target_name == "odd-proton":
        return (
            metadata_int(metadata, "n_protons") % 2 == 1
            or metadata_bool(metadata, "proton_blocking_on")
            or has_tag(case, "odd-proton")
        )
    if target_name == "odd-odd":
        return (
            (metadata_int(metadata, "n_protons") % 2 == 1 and metadata_int(metadata, "n_neutrons") % 2 == 1)
            or (metadata_bool(metadata, "proton_blocking_on") and metadata_bool(metadata, "neutron_blocking_on"))
            or has_tag(case, "odd-odd")
        )
    if target_name == "finite-temperature":
        return metadata_bool(metadata, "temperature_on") or has_tag(case, "finite-temp")
    if target_name == "restart":
        return has_restart(metadata) or has_tag(case, "restart") or has_tag(case, "wel")
    if target_name == "weak-pairing":
        return is_pairing_regularized(metadata) or has_tag(case, "weak-pairing") or has_tag(case, "pairing-regularized")
    if target_name == "tho-projection":
        return is_projection_like(metadata) or has_tag(case, "tho") or has_tag(case, "projection") or has_tag(case, "pnp")
    if target_name == "final-observables":
        return True
    return False


def coverage_reference_ready(target: CoverageTarget, reference_output: object) -> bool:
    if not isinstance(reference_output, Path) or not reference_output.exists():
        return False
    if target.target == "final-observables":
        return solver_status(reference_output) == "ended_without_errors"
    return True


def coverage_rows(
    cases: list[CaseSpec],
    catalog: dict[str, ReferenceSpec],
    scope: str,
) -> list[dict[str, str]]:
    inventory = coverage_inventory(cases, catalog)
    rows: list[dict[str, str]] = []
    for target in DEFAULT_COVERAGE_TARGETS:
        matches = [
            entry
            for entry in inventory
            if coverage_target_matches(target, entry["case"], entry["metadata"], scope)  # type: ignore[arg-type]
        ]
        baseline_matches = [
            entry for entry in matches if coverage_reference_ready(target, entry.get("reference_output"))
        ]
        configured_matches = [entry for entry in matches if entry.get("reference_spec") is not None]
        if baseline_matches:
            status = "ready"
        elif matches:
            status = "missing_reference"
        else:
            status = "missing_case"

        rows.append(
            {
                "category": target.category,
                "target": target.target,
                "scope": scope,
                "status": status,
                "case_count": str(len(matches)),
                "configured_reference_count": str(len(configured_matches)),
                "usable_baseline_count": str(len(baseline_matches)),
                "cases": ",".join(str(entry["case"].name) for entry in matches),  # type: ignore[union-attr]
                "usable_baseline_cases": ",".join(str(entry["case"].name) for entry in baseline_matches),  # type: ignore[union-attr]
                "description": target.description,
            }
        )
    return rows


def write_key_value_tsv(path: Path, values: dict[str, str]) -> None:
    with path.open("w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        for field_name in SUMMARY_FIELDS:
            writer.writerow((field_name, values.get(field_name, "")))


def append_suite_summary(path: Path, values: dict[str, str]) -> None:
    exists = path.exists()
    with path.open("a", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=SUMMARY_FIELDS, delimiter="\t", lineterminator="\n")
        if not exists:
            writer.writeheader()
        writer.writerow({field_name: values.get(field_name, "") for field_name in SUMMARY_FIELDS})


def repeated_output_root(output_root: Path, repeat_index: int, repeat_count: int) -> Path:
    if repeat_count <= 1:
        return output_root
    return output_root / f"repeat_{repeat_index:02d}"


def write_repeat_summary_index(output_root: Path, repeat_count: int) -> None:
    if repeat_count <= 1:
        return
    with (output_root / "repeat_summaries.tsv").open("w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(("repeat", "suite_summary"))
        for repeat_index in range(1, repeat_count + 1):
            repeat_root = repeated_output_root(output_root, repeat_index, repeat_count)
            writer.writerow((str(repeat_index), relpath(repeat_root / "suite_summary.tsv")))


def write_env(
    path: Path,
    exe: Path,
    mode: str,
    env_delta: dict[str, str],
    timeout_sec: int,
    effective_env: dict[str, str],
    sanitized_hfbtho_keys: tuple[str, ...],
    build_provenance: dict[str, str],
) -> None:
    lines = [
        f"exe={exe}",
        f"mode={mode}",
        f"timeout_sec={timeout_sec}",
        "env_delta:",
    ]
    lines.extend(f"  {key}={value}" for key, value in sorted(env_delta.items()))
    lines.append("sanitized_ambient_hfbtho_keys:")
    lines.extend(f"  {key}" for key in sanitized_hfbtho_keys)
    lines.append("build_provenance:")
    lines.extend(f"  {key}={value}" for key, value in sorted(build_provenance.items()))
    lines.append("effective_env:")
    for key, value in tracked_runtime_environment(effective_env).items():
        lines.append(f"  {key}={value}")
    path.write_text("\n".join(lines) + "\n")


def run_case(
    case: CaseSpec,
    mode: str,
    exe: Path,
    output_root: Path,
    timeout_override: int | None,
    sample_interval: float,
    reference_root: Path | None,
    keep_existing: bool,
    extra_env: dict[str, str] | None = None,
    compare_rows: bool = True,
    plan_profile: str = "",
    plan_note: str = "",
    capability_class: str = "",
    support_tier: str = "",
    fallback_expected: bool = False,
    fallback_reason: str = "",
    planner_source: str = "",
    allow_unverified_build_provenance: bool = False,
    gpu_lock_path: Path | None = DEFAULT_GPU_LOCK_PATH,
) -> dict[str, str]:
    if not case.namelist.exists():
        raise FileNotFoundError(f"missing namelist for {case.name}: {case.namelist}")
    if not exe.exists():
        raise FileNotFoundError(f"missing executable: {exe}")
    build_provenance = inspect_executable_build_provenance(
        exe,
        mode,
        allow_unverified=allow_unverified_build_provenance,
    )

    run_dir = output_root / mode / case.name
    if run_dir.exists() and not keep_existing:
        shutil.rmtree(run_dir)
    run_dir.mkdir(parents=True, exist_ok=True)
    # --keep-existing preserves unrelated diagnostics, never outputs that could
    # make a no-op/crashed process look like a successful fresh calculation.
    clear_previous_run_outputs(run_dir)
    executed_snapshot = run_dir / "hfbtho_executable.snapshot"
    snapshot_temporary = executed_snapshot.with_name(
        f".{executed_snapshot.name}.tmp.{os.getpid()}"
    )
    try:
        shutil.copy2(exe, snapshot_temporary)
        os.replace(snapshot_temporary, executed_snapshot)
    except OSError:
        try:
            snapshot_temporary.unlink()
        except OSError:
            pass
        raise
    executed_snapshot_sha256 = file_sha256(executed_snapshot)
    manifest_binary_sha256 = build_provenance.get("manifest_binary_sha256", "")
    if (
        build_provenance.get("build_manifest_status") == "verified"
        and executed_snapshot_sha256 != manifest_binary_sha256
    ):
        raise RuntimeError(
            "[HFBTHO_BUILD_PROVENANCE_REJECTED] executable changed while creating "
            f"immutable run snapshot: expected={manifest_binary_sha256} "
            f"actual={executed_snapshot_sha256}"
        )
    build_provenance["executed_snapshot_path"] = relpath(executed_snapshot)
    build_provenance["executed_snapshot_sha256"] = executed_snapshot_sha256
    copied_namelist = run_dir / "hfbtho_NAMELIST.dat"
    shutil.copy2(case.namelist, copied_namelist)
    namelist_sha256 = file_sha256(copied_namelist)
    restart_seed_policy = ""
    restart_seed_source = ""
    restart_seed_sha256 = ""
    if case.seed_from_case:
        if case.seed_from_reference_root and reference_root is not None:
            seed_source = find_reference_seed(case.seed_from_case, case.seed_file, reference_root)
            restart_seed_policy = "reference_root"
            if seed_source is None:
                raise FileNotFoundError(
                    f"missing reference restart seed for {case.name}: "
                    f"seed_from_case={case.seed_from_case!r} seed_file={case.seed_file!r} "
                    f"reference_root={reference_root}"
                )
        else:
            seed_source = output_root / mode / case.seed_from_case / case.seed_file
            restart_seed_policy = "same_mode_output"
        if not seed_source.exists():
            raise FileNotFoundError(
                f"missing restart seed for {case.name}: {seed_source} "
                f"(run seed_from_case={case.seed_from_case!r} first in mode={mode})"
            )
        shutil.copy2(seed_source, run_dir / case.seed_file)
        restart_seed_source = relpath(seed_source)
        restart_seed_sha256 = file_sha256(seed_source)

    # Derive launch policy from the exact immutable namelist copy that the
    # solver will consume, closing a source-path mutation race.
    metadata = parse_namelist(copied_namelist)
    env_delta = case_mode_env(mode, case, metadata)
    if extra_env:
        env_delta.update(extra_env)
    env, sanitized_hfbtho_keys = sanitized_run_environment(env_delta)
    canonical_env_delta = hfbtho_build_manifest.canonical_json(env_delta)
    run_env_delta_digest = hfbtho_build_manifest.canonical_digest(env_delta)
    tracked_runtime_env = tracked_runtime_environment(env)
    canonical_tracked_runtime_env = hfbtho_build_manifest.canonical_json(
        tracked_runtime_env
    )
    tracked_runtime_env_digest = hfbtho_build_manifest.canonical_digest(
        tracked_runtime_env
    )
    timeout_sec = timeout_override if timeout_override is not None else case.timeout_sec

    write_env(
        run_dir / "env.txt",
        exe,
        mode,
        env_delta,
        timeout_sec,
        env,
        sanitized_hfbtho_keys,
        build_provenance,
    )
    provenance = git_metadata()
    # All run evidence is bound to the immutable per-run copy.  The public
    # compatibility executable may be atomically republished while a process is
    # waiting for the GPU lock; launching it by path would otherwise create a
    # binary/provenance TOCTOU.
    provenance["executable_sha256"] = executed_snapshot_sha256
    provenance.update(build_provenance)

    gpu_stop = threading.Event()
    gpu_thread = threading.Thread(
        target=monitor_gpu,
        args=(run_dir / "gpu_samples.csv", gpu_stop, sample_interval),
        daemon=True,
    )

    status = 0
    timed_out = False
    gpu_thread_started = False
    gpu_lock_wait_sec = 0.0
    with gpu_execution_lock(mode, gpu_lock_path) as gpu_lock_wait_sec:
        start_iso = utc_now()
        start = time.monotonic()
        try:
            with (run_dir / "run.log").open("w") as stdout, (run_dir / "stderr.log").open("w") as stderr:
                if mode_uses_gpu(mode):
                    gpu_thread.start()
                    gpu_thread_started = True
                process = subprocess.Popen(
                    [str(executed_snapshot)],
                    cwd=run_dir,
                    stdout=stdout,
                    stderr=stderr,
                    env=env,
                    text=True,
                )
                try:
                    status = process.wait(timeout=timeout_sec)
                except subprocess.TimeoutExpired:
                    timed_out = True
                    process.terminate()
                    try:
                        status = process.wait(timeout=20)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        status = process.wait()
        finally:
            process_end = time.monotonic()
            end_iso = utc_now()
            gpu_stop.set()
            if gpu_thread_started:
                gpu_thread.join(timeout=max(2.0, sample_interval + 1.0))
        elapsed = process_end - start

    if timed_out:
        status = 124

    run_output = run_dir / "hfbtho.out"
    if not run_output.exists() and (run_dir / "thoout.dat").exists():
        run_output = run_dir / "thoout.dat"

    run_solver_status = solver_status(run_output, run_dir)
    if run_solver_status == "ended_without_errors":
        layout_status = requested_termcache_layout_status(env_delta, run_dir)
        if layout_status:
            run_solver_status = layout_status
    if run_solver_status == "ended_without_errors":
        hfb1023_owner_status = requested_hfb1023_owner_status(env_delta, run_dir)
        if hfb1023_owner_status:
            run_solver_status = hfb1023_owner_status
    if run_solver_status == "ended_without_errors":
        hfb1024_owner_status = requested_hfb1024_owner_status(env_delta, run_dir)
        if hfb1024_owner_status:
            run_solver_status = hfb1024_owner_status
    if run_solver_status == "ended_without_errors":
        hfb1023_status = requested_hfb1023_shadow_status(env_delta, run_dir)
        if hfb1023_status:
            run_solver_status = hfb1023_status
    if run_solver_status == "ended_without_errors":
        hfb1024_status = requested_hfb1024_shadow_status(env_delta, run_dir)
        if hfb1024_status:
            run_solver_status = hfb1024_status
    process_status = status
    validated_status = process_status if process_status != 0 else (0 if run_solver_status == "ended_without_errors" else 1)

    summary: dict[str, str] = {
        "case": case.name,
        "mode": mode,
        "plan_profile": plan_profile,
        "plan_note": plan_note,
        "capability_class": capability_class,
        "support_tier": support_tier,
        "fallback_expected": str(fallback_expected).lower(),
        "fallback_reason": fallback_reason,
        "planner_source": planner_source,
        **provenance,
        "namelist_sha256": namelist_sha256,
        "run_env_delta": canonical_env_delta,
        "run_env_delta_digest": run_env_delta_digest,
        "tracked_runtime_env": canonical_tracked_runtime_env,
        "tracked_runtime_env_digest": tracked_runtime_env_digest,
        "reference_root": relpath(reference_root) if reference_root is not None else "",
        "rows_policy": "compare" if compare_rows else "skip",
        "restart_seed_from_case": case.seed_from_case or "",
        "restart_seed_policy": restart_seed_policy,
        "restart_seed_source": restart_seed_source,
        "restart_seed_sha256": restart_seed_sha256,
        "status": str(validated_status),
        "process_status": str(process_status),
        "solver_status": run_solver_status,
        "start": start_iso,
        "end": end_iso,
        "elapsed_sec": f"{elapsed:.1f}",
        "gpu_lock_path": str(gpu_lock_path) if mode_uses_gpu(mode) and gpu_lock_path is not None else "",
        "gpu_lock_wait_sec": f"{gpu_lock_wait_sec:.6f}",
        "run_dir": str(run_dir),
    }
    summary.update(metadata)
    summary.update(compare_reference_with_policy(run_output, find_reference(case, reference_root), run_dir, compare_rows=compare_rows))
    if summary["status"] == "0" and reference_comparison_failed(summary):
        summary["status"] = "1"
    summary.update(summarize_gpu_samples(run_dir / "gpu_samples.csv"))
    summary.update(parse_observed_runtime_evidence(run_dir / "run.log", run_dir / "stderr.log"))
    summary.update(parse_transfer_audit(run_dir / "run.log", run_dir / "transfer_summary.tsv"))
    summary.update(parse_gpu_profile_audit(run_dir / "run.log", run_dir / "gpu_profile_summary.tsv"))
    write_key_value_tsv(run_dir / "summary.tsv", summary)
    append_suite_summary(output_root / "suite_summary.tsv", summary)
    return summary


def print_cases(cases: list[CaseSpec]) -> None:
    for case in cases:
        metadata = parse_namelist(case.namelist) if case.namelist.exists() else {}
        tags = ",".join(case.tags)
        print(
            f"{case.name}\t{relpath(case.namelist)}\t{metadata.get('variant', 'unknown')}\t"
            f"timeout={case.timeout_sec}\ttags={tags}\t{case.description}"
        )


def command_list(args: argparse.Namespace) -> int:
    print_cases(load_cases(args.manifest))
    return 0


def command_run(args: argparse.Namespace) -> int:
    cases = load_cases(args.manifest)
    if args.case:
        wanted = set(args.case)
        cases = [case for case in cases if case.name in wanted]
        missing = wanted - {case.name for case in cases}
        if missing:
            raise SystemExit(f"unknown case(s): {', '.join(sorted(missing))}")
    if not cases:
        raise SystemExit("no truth-set cases selected")
    repeat_count = max(1, int(getattr(args, "repeat", 1)))
    run_env_overrides = parse_env_overrides(getattr(args, "env", None))
    args.output_root.mkdir(parents=True, exist_ok=True)
    write_repeat_summary_index(args.output_root, repeat_count)

    worst_status = 0
    suite_summary_paths: list[Path] = []
    for repeat_index in range(1, repeat_count + 1):
        repeat_root = repeated_output_root(args.output_root, repeat_index, repeat_count)
        repeat_root.mkdir(parents=True, exist_ok=True)
        suite_summary_paths.append(repeat_root / "suite_summary.tsv")
        for mode in args.mode:
            for case in cases:
                selected_exe = executable_for_mode(
                    mode,
                    args.exe,
                    getattr(args, "cpu_exe", DEFAULT_CPU_EXE),
                )
                repeat_label = f" repeat={repeat_index}/{repeat_count}" if repeat_count > 1 else ""
                print(f"===== {case.name} mode={mode}{repeat_label} =====", flush=True)
                try:
                    summary = run_case(
                        case=case,
                        mode=mode,
                        exe=selected_exe,
                        output_root=repeat_root,
                        timeout_override=args.timeout_sec,
                        sample_interval=args.sample_interval,
                        reference_root=args.reference_root,
                        keep_existing=args.keep_existing,
                        extra_env=run_env_overrides,
                        compare_rows=True,
                        plan_profile="manual-run",
                        plan_note="explicit mode run",
                        capability_class="manual-run",
                        support_tier="manual-run",
                        fallback_expected=False,
                        fallback_reason="",
                        planner_source="explicit_mode",
                        allow_unverified_build_provenance=bool(
                            getattr(args, "allow_unverified_build_provenance", False)
                        ),
                        gpu_lock_path=getattr(args, "gpu_lock_file", DEFAULT_GPU_LOCK_PATH),
                    )
                except Exception as exc:  # Keep one bad setup from hiding the rest.
                    print(f"[truth-set-error] {case.name} {mode}: {exc}", file=sys.stderr, flush=True)
                    worst_status = 1
                    continue
                print(
                    f"{case.name}\t{mode}\tstatus={summary['status']}\tsolver={summary['solver_status']}\t"
                    f"elapsed={summary['elapsed_sec']}s\tenergy={summary['current_energy'] or 'nan'}\t"
                    f"rows={summary['current_rows']}/{summary['reference_rows']}\t"
                    f"row_status={summary['rows_physics_diff_status']}\t"
                    f"gpu={summary['gpu_shape']}\tH2D={summary['transfer_h2d_mib']}MiB\t"
                    f"D2H={summary['transfer_d2h_mib']}MiB",
                    flush=True,
                )
                failed_solver = summary["solver_status"] != "ended_without_errors"
                if (summary["status"] != "0" or failed_solver) and worst_status == 0:
                    worst_status = int(summary["status"]) if summary["status"].isdigit() and summary["status"] != "0" else 1
    if repeat_count > 1:
        print(f"Repeat summary index: {args.output_root / 'repeat_summaries.tsv'}")
        for path in suite_summary_paths:
            print(f"Suite summary: {path}")
    else:
        print(f"Suite summary: {args.output_root / 'suite_summary.tsv'}")
    return worst_status


def write_campaign_plan(path: Path, plans: list[PlannedRun]) -> None:
    with path.open("w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(
            (
                "case",
                "profile",
                "mode",
                "capability_class",
                "support_tier",
                "fallback_expected",
                "fallback_reason",
                "planner_source",
                "reference_root",
                "rows_policy",
                "extra_env",
                "note",
            )
        )
        for plan in plans:
            extra_env = ",".join(f"{key}={value}" for key, value in plan.extra_env)
            writer.writerow(
                (
                    plan.case.name,
                    plan.profile,
                    plan.mode,
                    plan.capability_class,
                    plan.support_tier,
                    str(plan.fallback_expected).lower(),
                    plan.fallback_reason,
                    plan.planner_source,
                    relpath(plan.reference_root) if plan.reference_root is not None else "",
                    "compare" if plan.compare_rows else "skip",
                    extra_env,
                    plan.note,
                )
            )


def command_campaign(args: argparse.Namespace) -> int:
    cases = load_cases(args.manifest)
    reference_catalog_path = args.reference_catalog or DEFAULT_REFERENCE_CATALOG
    if args.reference_catalog is not None and not reference_catalog_path.exists():
        raise SystemExit(f"explicit reference catalog does not exist: {reference_catalog_path}")
    reference_catalog = load_reference_catalog(reference_catalog_path)
    prefer_reference_catalog = args.reference_catalog is not None
    if args.case:
        wanted = set(args.case)
        cases = [case for case in cases if case.name in wanted]
        missing = wanted - {case.name for case in cases}
        if missing:
            raise SystemExit(f"unknown case(s): {', '.join(sorted(missing))}")
    if not cases:
        raise SystemExit("no truth-set cases selected")
    plans = [
        resolve_campaign_plan(
            case,
            args.profile,
            reference_catalog,
            prefer_reference_catalog=prefer_reference_catalog,
        )
        for case in cases
    ]
    args.output_root.mkdir(parents=True, exist_ok=True)
    write_campaign_plan(args.output_root / "campaign_plan.tsv", plans)
    repeat_count = max(1, int(getattr(args, "repeat", 1)))
    write_repeat_summary_index(args.output_root, repeat_count)

    print("case\tprofile\tmode\tcapability_class\tsupport_tier\tfallback_expected\trows_policy\treference_root\tnote")
    for plan in plans:
        print(
            "\t".join(
                (
                    plan.case.name,
                    plan.profile,
                    plan.mode,
                    plan.capability_class,
                    plan.support_tier,
                    str(plan.fallback_expected).lower(),
                    "compare" if plan.compare_rows else "skip",
                    relpath(plan.reference_root) if plan.reference_root is not None else "",
                    plan.note,
                )
            ),
            flush=True,
        )
    if args.dry_run:
        print(f"Campaign plan: {args.output_root / 'campaign_plan.tsv'}")
        if repeat_count > 1:
            print(f"Repeat summary index: {args.output_root / 'repeat_summaries.tsv'}")
        return 0

    worst_status = 0
    suite_summary_paths: list[Path] = []
    for repeat_index in range(1, repeat_count + 1):
        repeat_root = repeated_output_root(args.output_root, repeat_index, repeat_count)
        repeat_root.mkdir(parents=True, exist_ok=True)
        suite_summary_paths.append(repeat_root / "suite_summary.tsv")
        if repeat_count > 1:
            write_campaign_plan(repeat_root / "campaign_plan.tsv", plans)
        for plan in plans:
            selected_exe = executable_for_mode(
                plan.mode,
                args.exe,
                getattr(args, "cpu_exe", DEFAULT_CPU_EXE),
            )
            repeat_label = f" repeat={repeat_index}/{repeat_count}" if repeat_count > 1 else ""
            print(f"===== {plan.case.name} profile={plan.profile} mode={plan.mode}{repeat_label} =====", flush=True)
            try:
                summary = run_case(
                    case=plan.case,
                    mode=plan.mode,
                    exe=selected_exe,
                    output_root=repeat_root,
                    timeout_override=args.timeout_sec,
                    sample_interval=args.sample_interval,
                    reference_root=plan.reference_root,
                    keep_existing=args.keep_existing,
                    extra_env=dict(plan.extra_env),
                    compare_rows=plan.compare_rows,
                    plan_profile=plan.profile,
                    plan_note=plan.note,
                    capability_class=plan.capability_class,
                    support_tier=plan.support_tier,
                    fallback_expected=plan.fallback_expected,
                    fallback_reason=plan.fallback_reason,
                    planner_source=plan.planner_source,
                    allow_unverified_build_provenance=bool(
                        getattr(args, "allow_unverified_build_provenance", False)
                    ),
                    gpu_lock_path=getattr(args, "gpu_lock_file", DEFAULT_GPU_LOCK_PATH),
                )
            except Exception as exc:
                print(f"[truth-set-error] {plan.case.name} {plan.mode}: {exc}", file=sys.stderr, flush=True)
                worst_status = 1
                continue
            print(
                f"{plan.case.name}\t{plan.mode}\tstatus={summary['status']}\tsolver={summary['solver_status']}\t"
                f"elapsed={summary['elapsed_sec']}s\tenergy={summary['current_energy'] or 'nan'}\t"
                f"rows={summary['current_rows']}/{summary['reference_rows']}\t"
                f"row_status={summary['rows_physics_diff_status']}\tgpu={summary['gpu_shape']}\t"
                f"H2D={summary['transfer_h2d_mib']}MiB\tD2H={summary['transfer_d2h_mib']}MiB",
                flush=True,
            )
            failed_solver = summary["solver_status"] != "ended_without_errors"
            if (summary["status"] != "0" or failed_solver) and worst_status == 0:
                worst_status = int(summary["status"]) if summary["status"].isdigit() and summary["status"] != "0" else 1
    print(f"Campaign plan: {args.output_root / 'campaign_plan.tsv'}")
    if repeat_count > 1:
        print(f"Repeat summary index: {args.output_root / 'repeat_summaries.tsv'}")
        for path in suite_summary_paths:
            print(f"Suite summary: {path}")
    else:
        print(f"Suite summary: {args.output_root / 'suite_summary.tsv'}")
    return worst_status


def command_summarize(args: argparse.Namespace) -> int:
    summary = args.output_root / "suite_summary.tsv"
    if not summary.exists():
        raise SystemExit(f"missing suite summary: {summary}")
    with summary.open(newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    if not rows:
        print("No rows.")
        return 0
    print(
        "case\tmode\tstatus\telapsed_sec\tenergy_diff\trows\trow_status\tgpu_shape\tactive10\tmax_mem\tH2D\tD2H\ttop_transfer\ttop_gpu_profile"
    )
    for row in rows:
        rows_text = f"{row.get('current_rows', '')}/{row.get('reference_rows', '')}"
        print(
            "\t".join(
                (
                    row.get("case", ""),
                    row.get("mode", ""),
                    row.get("status", ""),
                    row.get("elapsed_sec", ""),
                    row.get("energy_diff", ""),
                    rows_text,
                    row.get("rows_physics_diff_status", ""),
                    row.get("gpu_shape", ""),
                    row.get("gpu_active10_pct", ""),
                    row.get("gpu_max_mem_mib", ""),
                    row.get("transfer_h2d_mib", ""),
                    row.get("transfer_d2h_mib", ""),
                    row.get("top_transfer_1", ""),
                    row.get("top_gpu_profile_1", ""),
                )
            )
        )
    return 0


def read_summary_rows(path: Path) -> list[dict[str, str]]:
    if path.is_dir():
        path = path / "suite_summary.tsv"
    if not path.exists():
        raise SystemExit(f"missing summary: {path}")
    with path.open(newline="") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def summary_argument_paths(raw: Path | str | Iterable[Path | str]) -> list[Path]:
    if isinstance(raw, (str, Path)):
        return [Path(raw)]
    return [Path(path) for path in raw]


def format_float_values(values: Iterable[float]) -> str:
    return ",".join(f"{value:.3f}" for value in values)


def row_float(row: dict[str, str], key: str) -> float | None:
    try:
        return float(row.get(key, ""))
    except ValueError:
        return None


def finite_abs_leq(value: str, limit: float) -> bool:
    try:
        return abs(float(value)) <= limit
    except ValueError:
        return False


def finite_float(value: str) -> float | None:
    try:
        parsed = float(value)
    except ValueError:
        return None
    return parsed if math.isfinite(parsed) else None


VALIDATION_SEMANTIC_BUILD_CONFIG_KEYS = (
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
)


def validation_semantic_build_config(
    row: dict[str, str],
    *,
    label: str,
) -> tuple[dict[str, str] | None, str]:
    """Extract the binary selectors that must agree across validation peers.

    ``USE_GPU`` and ``BUILD_KIND`` intentionally are not part of this tuple: a
    CPU/GPU validation pair must differ in those values.  GPU code-generation
    details such as ``GPU_ARCH`` likewise are provenance, not physics semantics
    for the CPU oracle.  Every selector that can change the compiled HFBTHO
    workflow or finite-range matrix-element implementation is fail-closed here.
    """
    try:
        config = json.loads(row.get("build_config", ""))
    except (TypeError, json.JSONDecodeError):
        return None, f"{label}_build_config_missing_or_invalid"
    if not isinstance(config, dict) or any(
        not isinstance(key, str) or not isinstance(value, str)
        for key, value in config.items()
    ):
        return None, f"{label}_build_config_missing_or_invalid"

    missing = [
        key for key in VALIDATION_SEMANTIC_BUILD_CONFIG_KEYS if key not in config
    ]
    if missing:
        return None, f"{label}_semantic_build_config_missing:{','.join(missing)}"

    semantic = {
        key: config[key] for key in VALIDATION_SEMANTIC_BUILD_CONFIG_KEYS
    }
    invalid: list[str] = []
    for key, value in semantic.items():
        supported = {"0", "1", "2"} if key == "USE_MPI" else {"0", "1"}
        if value not in supported:
            invalid.append(f"{key}={value or '<empty>'}")
    if invalid:
        return None, f"{label}_semantic_build_config_invalid:{','.join(invalid)}"
    return semantic, ""


def validation_semantic_build_configs_compatible(
    baseline: dict[str, str],
    candidates: Iterable[dict[str, str]],
) -> tuple[bool, str]:
    """Require one exact non-GPU selector tuple for a validation comparison."""
    baseline_semantic, reason = validation_semantic_build_config(
        baseline, label="baseline"
    )
    if baseline_semantic is None:
        return False, reason

    candidate_rows = list(candidates)
    if not candidate_rows:
        return False, "candidate_semantic_build_config_missing"

    mismatches: list[str] = []
    for index, row in enumerate(candidate_rows, start=1):
        candidate_semantic, reason = validation_semantic_build_config(
            row, label=f"candidate[{index}]"
        )
        if candidate_semantic is None:
            return False, reason
        for key in VALIDATION_SEMANTIC_BUILD_CONFIG_KEYS:
            baseline_value = baseline_semantic[key]
            candidate_value = candidate_semantic[key]
            if candidate_value != baseline_value:
                mismatches.append(
                    f"{key}:baseline={baseline_value}:candidate[{index}]={candidate_value}"
                )
    if mismatches:
        return False, "semantic_build_config_mismatch:" + ",".join(mismatches)
    return True, "semantic_build_config_match:" + hfbtho_build_manifest.canonical_json(
        baseline_semantic
    )


def transfer_total(row: dict[str, str]) -> float | None:
    h2d = row_float(row, "transfer_h2d_mib")
    d2h = row_float(row, "transfer_d2h_mib")
    if h2d is None or d2h is None:
        return None
    return h2d + d2h


PROMOTABLE_SUPPORT_TIERS = {
    "promoted-default-gpu",
    "promoted-default-gpu-with-branch-limits",
    "promoted-default-gpu-with-large-branch-limits",
    "stable-large-baseline",
    "stable-large-with-experimental-fast-option",
}


# Terminal labels independently observed on the promoted unconstrained Cr/Sn/Pb
# routes.  Keep this exact: a label that merely begins with ``device`` can still
# describe a device-to-host transition or CPU packing boundary.
PROMOTABLE_UNCONSTRAINED_DEVICE_FIELD_SOURCES = frozenset(
    (
        "device_field_kernel",
        "device_tail_compact_no_pair_field",
    )
)

# Specialized field owners are only meaningful inside the capability envelope
# that constructs them.  Do not add these to the generic allowlist: doing so
# would let an unrelated branch claim promotion from a mislabeled terminal
# marker.
PROMOTABLE_CAPABILITY_DEVICE_FIELD_SOURCES: dict[str, frozenset[str]] = {
    "coulomb-substitution-icou2-final-expect": frozenset(
        ("device_coulomb_zero_hartree_field",)
    ),
    "coulomb-gaussian-icou-5": frozenset(
        ("device_icoum5_compact_no_pair_field",)
    ),
}


def promotion_gpu_telemetry_ok(cand: dict[str, str]) -> tuple[bool, str]:
    samples = row_float(cand, "gpu_samples")
    shape = cand.get("gpu_shape", "")
    active10 = row_float(cand, "gpu_active10_pct")
    max_util = row_float(cand, "gpu_max_util_pct")
    max_mem = row_float(cand, "gpu_max_mem_mib")
    if samples is None or samples <= 0:
        return False, "missing_gpu_samples"
    if not shape or shape == "no_samples":
        return False, "missing_gpu_shape"
    if active10 is None or max_util is None:
        return False, "missing_gpu_utilization"
    if max_mem is None or max_mem <= 0:
        return False, "missing_gpu_memory"
    return True, f"gpu_samples={samples:.0f},shape={shape},active10={active10:.1f},max_mem={max_mem:.0f}MiB"


def promotion_observed_ownership_ok(cand: dict[str, str]) -> tuple[bool, str]:
    fallback_observed = parsed_bool(cand.get("fallback_observed"))
    host_only_observed = parsed_bool(cand.get("host_only_observed"))
    device_observed = parsed_bool(cand.get("device_ownership_observed"))
    device_markers = row_float(cand, "device_ownership_markers")
    device_evidence = cand.get("device_ownership_evidence", "").strip()
    terminal_device_authority = parsed_bool(cand.get("terminal_device_authority_observed"))
    terminal_evidence = cand.get("terminal_device_authority_evidence", "").strip()
    structured_nonzero_pack_fallback = parsed_bool(
        cand.get("structured_nonzero_pack_fallback_observed")
    )

    if fallback_observed is None:
        return False, "missing_observed_fallback_status"
    if fallback_observed:
        evidence = cand.get("fallback_evidence", "").strip()
        suffix = f":{evidence}" if evidence else ""
        return False, f"fallback_observed{suffix}"
    if host_only_observed is None:
        return False, "missing_observed_host_only_status"
    if host_only_observed:
        return False, "host_only_execution_observed"
    if device_observed is not True:
        return False, "missing_positive_device_ownership"
    if device_markers is None or device_markers <= 0 or not device_evidence:
        return False, "missing_positive_device_ownership_evidence"
    if terminal_device_authority is not True:
        suffix = f":{terminal_evidence}" if terminal_evidence else ""
        return False, f"terminal_device_authority_not_proven{suffix}"

    capability_class = cand.get("capability_class", "").strip()
    if capability_class.startswith("constrained"):
        required_terminal = {
            "fields": cand.get("terminal_fields_owner", ""),
            "field_path": cand.get("terminal_field_path_owner", ""),
        }
        expected = "device"
    else:
        if structured_nonzero_pack_fallback is None:
            return False, "missing_structured_nonzero_pack_fallback_status"
        if structured_nonzero_pack_fallback:
            evidence = cand.get(
                "structured_nonzero_pack_fallback_evidence", ""
            ).strip()
            suffix = f":{evidence}" if evidence else ""
            return False, f"structured_nonzero_pack_fallback_observed{suffix}"
        required_terminal = {
            "brin": cand.get("terminal_brin_owner", ""),
            "rkak": cand.get("terminal_rkak_owner", ""),
            "density": cand.get("terminal_density_owner", ""),
            "fields": cand.get("terminal_fields_owner", ""),
            "field_path": cand.get("terminal_field_path_owner", ""),
            "pack_fallback": cand.get("terminal_pack_fallback", ""),
        }
        expected = "device"
        required_terminal["broyden"] = cand.get("terminal_broyden_owner", "")

    wrong = [
        f"{component}={owner or 'missing'}"
        for component, owner in required_terminal.items()
        if owner.lower()
        != (
            "gpu"
            if component == "broyden"
            else "no"
            if component == "pack_fallback"
            else expected
        )
    ]
    if wrong:
        return False, "terminal_authoritative_components_not_device:" + ",".join(wrong)
    if not capability_class.startswith("constrained"):
        field_source = cand.get("terminal_field_source", "").strip().lower()
        allowed_field_sources = PROMOTABLE_CAPABILITY_DEVICE_FIELD_SOURCES.get(
            capability_class,
            PROMOTABLE_UNCONSTRAINED_DEVICE_FIELD_SOURCES,
        )
        if field_source not in allowed_field_sources:
            return False, f"terminal_field_source_not_promotable_device:{field_source or 'missing'}"
    return True, (
        f"device_ownership={device_markers:.0f}:{device_evidence};"
        f"terminal={terminal_evidence}"
    )


def promotion_capability_ok(cand: dict[str, str]) -> tuple[bool, str]:
    support_tier = cand.get("support_tier", "")
    capability_class = cand.get("capability_class", "")
    fallback_expected = cand.get("fallback_expected", "").strip().lower()
    fallback_reason = cand.get("fallback_reason", "")
    if fallback_expected in {"1", "t", "true", "y", "yes"}:
        suffix = f":{fallback_reason}" if fallback_reason else ""
        return False, f"fallback_expected{suffix}"
    if not support_tier or not capability_class:
        return False, "missing_capability_metadata"
    if support_tier not in PROMOTABLE_SUPPORT_TIERS:
        return False, f"unpromotable_support_tier={support_tier}"
    return True, f"capability={capability_class},support_tier={support_tier}"


def promotion_build_provenance_ok(row: dict[str, str]) -> tuple[bool, str]:
    if row.get("build_manifest_status", "") != "verified":
        reason = row.get("build_manifest_reason", "").strip()
        suffix = f":{reason}" if reason else ""
        return False, f"build_manifest_not_verified{suffix}"
    if parsed_bool(row.get("build_manifest_override")) is not False:
        return False, "build_manifest_override_used_or_missing"
    if row.get("build_manifest_schema", "") != hfbtho_build_manifest.SCHEMA:
        return False, "build_manifest_schema_missing_or_mismatched"

    executable_sha = row.get("executable_sha256", "")
    manifest_binary_sha = row.get("manifest_binary_sha256", "")
    if re.fullmatch(r"[0-9a-f]{64}", executable_sha) is None:
        return False, "executable_sha256_missing_or_invalid"
    if re.fullmatch(r"[0-9a-f]{64}", manifest_binary_sha) is None:
        return False, "manifest_binary_sha256_missing_or_invalid"
    if executable_sha != manifest_binary_sha:
        return False, "summary_executable_manifest_binary_mismatch"

    expected_kind = "cpu" if row.get("mode", "") == "cpu-gogny" else "gpu"
    flavor = row.get("build_flavor", "")
    try:
        config = json.loads(row.get("build_config", ""))
    except (TypeError, json.JSONDecodeError):
        return False, "build_config_missing_or_invalid"
    if not isinstance(config, dict) or any(
        not isinstance(key, str) or not isinstance(value, str)
        for key, value in config.items()
    ):
        return False, "build_config_missing_or_invalid"
    missing_config = sorted(hfbtho_build_manifest.REQUIRED_BUILD_CONFIG_KEYS - config.keys())
    if missing_config:
        return False, f"build_config_missing:{','.join(missing_config)}"
    if config.get("BUILD_KIND") != expected_kind:
        return False, "build_config_backend_mismatch"
    try:
        expected_flavor = hfbtho_build_manifest.expected_build_flavor(config)
    except hfbtho_build_manifest.BuildManifestError as exc:
        return False, f"build_config_invalid:{exc}"
    if flavor != expected_flavor:
        return False, f"build_flavor_mismatch:expected={expected_flavor}:actual={flavor or 'missing'}"
    config_digest = row.get("build_config_digest", "")
    if config_digest != hfbtho_build_manifest.canonical_digest(config):
        return False, "build_config_digest_mismatch"

    for key in ("compiled_inputs_digest", "build_recipe_inputs_digest"):
        if re.fullmatch(r"[0-9a-f]{64}", row.get(key, "")) is None:
            return False, f"{key}_missing_or_invalid"
    expected_counts = {
        "compiled_input_count": len(hfbtho_build_manifest.expected_compiled_inputs(config)),
        "build_recipe_input_count": len(
            hfbtho_build_manifest.expected_build_recipe_inputs(config)
        ),
    }
    for key, expected_count in expected_counts.items():
        value = row_float(row, key)
        if value is None or not value.is_integer() or int(value) != expected_count:
            return False, f"{key}_mismatch:expected={expected_count}:actual={row.get(key, 'missing')}"
    return True, f"verified_build={flavor}"


PROMOTION_CANDIDATE_BUILD_IDENTITY_FIELDS = (
    "executable_sha256",
    "manifest_binary_sha256",
    "build_flavor",
    "build_config_digest",
    "compiled_inputs_digest",
    "build_recipe_inputs_digest",
)

PROMOTION_CANDIDATE_RUNTIME_IDENTITY_FIELDS = (
    "mode",
    "namelist_sha256",
    "run_env_delta_digest",
    "tracked_runtime_env_digest",
)


def promotion_candidate_builds_consistent(rows: list[dict[str, str]]) -> tuple[bool, str]:
    if not rows:
        return False, "missing_candidate_builds"
    for index, row in enumerate(rows, start=1):
        namelist_sha = row.get("namelist_sha256", "")
        if re.fullmatch(r"[0-9a-f]{64}", namelist_sha) is None:
            return False, f"candidate_namelist_sha256_missing_or_invalid:repeat={index}"
        for payload_field, digest_field in (
            ("run_env_delta", "run_env_delta_digest"),
            ("tracked_runtime_env", "tracked_runtime_env_digest"),
        ):
            try:
                payload = json.loads(row.get(payload_field, ""))
            except (TypeError, json.JSONDecodeError):
                return False, f"candidate_{payload_field}_missing_or_invalid:repeat={index}"
            if not isinstance(payload, dict) or any(
                not isinstance(key, str) or not isinstance(value, str)
                for key, value in payload.items()
            ):
                return False, f"candidate_{payload_field}_missing_or_invalid:repeat={index}"
            if row.get(digest_field, "") != hfbtho_build_manifest.canonical_digest(payload):
                return False, f"candidate_{digest_field}_mismatch:repeat={index}"
    for field_name in PROMOTION_CANDIDATE_BUILD_IDENTITY_FIELDS:
        values = [row.get(field_name, "") for row in rows]
        if any(not value for value in values):
            return False, f"candidate_build_identity_missing:{field_name}"
        if len(set(values)) != 1:
            return False, f"candidate_build_identity_mismatch:{field_name}"
    for field_name in PROMOTION_CANDIDATE_RUNTIME_IDENTITY_FIELDS:
        values = [row.get(field_name, "") for row in rows]
        if any(not value for value in values):
            return False, f"candidate_runtime_identity_missing:{field_name}"
        if len(set(values)) != 1:
            return False, f"candidate_runtime_identity_mismatch:{field_name}"
    return True, f"same_candidate_binary={rows[0]['executable_sha256']}"


COMPONENT_OBSERVABLE_KEYS = (
    "kinetic_energy",
    "pairing_energy",
    "finite_range_direct",
    "finite_range_exchange",
    "finite_range_total",
    "finite_range_pairing",
    "coulomb_total",
    "coulomb_direct",
    "coulomb_exchange",
    "coulomb_pairing",
    "total_energy",
)


def summary_path(raw: str) -> Path | None:
    if not raw:
        return None
    path = Path(raw)
    return path if path.is_absolute() else ROOT / path


def promotion_repeat_provenance_ok(
    candidate_summary_paths: Iterable[Path],
    candidate_rows: Iterable[dict[str, str]],
) -> tuple[bool, str]:
    paths = list(candidate_summary_paths)
    rows = list(candidate_rows)
    if len(paths) != len(rows):
        return False, "candidate_repeat_path_row_count_mismatch"

    resolved_summaries: list[Path] = []
    for path in paths:
        normalized = path / "suite_summary.tsv" if path.is_dir() else path
        resolved_summaries.append(normalized.resolve())
    if len(set(resolved_summaries)) != len(resolved_summaries):
        return False, "duplicate_candidate_summary_path"

    resolved_run_dirs: list[Path] = []
    starts: list[str] = []
    for index, row in enumerate(rows, start=1):
        run_dir = summary_path(row.get("run_dir", ""))
        start = row.get("start", "").strip()
        if run_dir is None:
            return False, f"missing_candidate_repeat_run_dir:repeat={index}"
        if not start:
            return False, f"missing_candidate_repeat_start:repeat={index}"
        resolved_run_dirs.append(run_dir.resolve())
        starts.append(start)
    if len(set(resolved_run_dirs)) != len(resolved_run_dirs):
        return False, "duplicate_candidate_repeat_run_dir"
    if len(set(starts)) != len(starts):
        return False, "duplicate_candidate_repeat_start"
    return True, f"unique_candidate_repeats={len(rows)}"


def output_from_summary(row: dict[str, str]) -> Path | None:
    run_dir = summary_path(row.get("run_dir", ""))
    if run_dir is None:
        return None
    for candidate in (run_dir / "thoout.dat", run_dir / "hfbtho.out"):
        if candidate.is_file():
            return candidate
    return None


def reference_output_from_summary(row: dict[str, str], case: str) -> Path | None:
    reference_root = summary_path(row.get("reference_root", ""))
    if reference_root is None:
        return None
    candidates = (
        reference_root,
        reference_root / "thoout.dat",
        reference_root / "hfbtho.out",
        reference_root / case / "thoout.dat",
        reference_root / case / "hfbtho.out",
        reference_root / "data" / "outputs" / "reference_extracted" / case / "thoout.dat",
        reference_root / "data" / "outputs" / "reference_extracted" / case / "hfbtho.out",
    )
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    return None


def same_reference_root(base: dict[str, str], cand: dict[str, str]) -> bool:
    base_ref = summary_path(base.get("reference_root", ""))
    cand_ref = summary_path(cand.get("reference_root", ""))
    if base_ref is None or cand_ref is None:
        return False
    try:
        return base_ref.resolve() == cand_ref.resolve()
    except OSError:
        return base_ref == cand_ref


def output_observable_diff(lhs: Path, rhs: Path, keys: Iterable[str] | None = None) -> tuple[float | None, str]:
    try:
        from compare_thoout_observables import PATTERNS, extract_last
    except ImportError as exc:
        return None, f"observable_parser_unavailable:{exc}"

    lhs_text = lhs.read_text(errors="replace")
    rhs_text = rhs.read_text(errors="replace")
    selected_keys = tuple(PATTERNS) if keys is None else tuple(keys)
    worst = 0.0
    missing: list[str] = []
    for key in selected_keys:
        pattern = PATTERNS.get(key)
        if pattern is None:
            missing.append(key)
            continue
        try:
            lhs_values = extract_last(pattern, lhs_text)
            rhs_values = extract_last(pattern, rhs_text)
        except ValueError:
            missing.append(key)
            continue
        worst = max(worst, max(abs(a - b) for a, b in zip(lhs_values, rhs_values)))
    if missing:
        preview = ",".join(missing[:6])
        suffix = "" if len(missing) <= 6 else f",+{len(missing) - 6}"
        return None, f"missing_observables:{preview}{suffix}"
    return worst, ""


def max_required_observable_diff(paths: tuple[Path, ...], keys: Iterable[str] | None = None) -> tuple[float | None, str]:
    if len(paths) < 2:
        return None, "missing_observable_paths"
    worst = 0.0
    for lhs_index, lhs in enumerate(paths):
        for rhs in paths[lhs_index + 1 :]:
            diff, reason = output_observable_diff(lhs, rhs, keys=keys)
            if diff is None:
                return None, reason
            worst = max(worst, diff)
    return worst, ""


def direct_output_rows_status(lhs: Path | None, rhs: Path | None) -> tuple[str, str]:
    if lhs is None or rhs is None:
        missing = []
        if lhs is None:
            missing.append("baseline_output")
        if rhs is None:
            missing.append("candidate_output")
        return "missing", "missing_" + "_".join(missing)
    lhs_raw = raw_iteration_rows(lhs)
    rhs_raw = raw_iteration_rows(rhs)
    lhs_rows = [normalized_iteration_row(row) for row in lhs_raw]
    rhs_rows = [normalized_iteration_row(row) for row in rhs_raw]
    if not lhs_rows or not rhs_rows:
        return "missing", f"missing_iteration_rows:baseline={len(lhs_rows)},candidate={len(rhs_rows)}"
    status, reason = classify_iteration_row_status(rhs_raw, lhs_raw)
    if status == "0":
        return "0", f"direct_rows={len(lhs_rows)}"
    if status == NEAR_THRESHOLD_ROW_STATUS:
        return status, "direct_" + reason
    return "1", f"direct_rows_mismatch:baseline={len(lhs_rows)},candidate={len(rhs_rows)}"


def promotion_residency_ok(
    base: dict[str, str],
    cand: dict[str, str],
    args: argparse.Namespace,
) -> tuple[bool, str]:
    policy = args.residency_policy
    if policy == "none":
        return True, "residency_not_checked"

    base_total = transfer_total(base)
    cand_total = transfer_total(cand)
    base_h2d = row_float(base, "transfer_h2d_mib")
    cand_h2d = row_float(cand, "transfer_h2d_mib")
    base_d2h = row_float(base, "transfer_d2h_mib")
    cand_d2h = row_float(cand, "transfer_d2h_mib")

    if policy == "total-transfer-reduction":
        if base_total is None or cand_total is None:
            return False, "missing_total_transfer"
        return cand_total < base_total, f"total_transfer {base_total:.3f}->{cand_total:.3f} MiB"
    if policy == "h2d-reduction":
        if base_h2d is None or cand_h2d is None:
            return False, "missing_h2d_transfer"
        return cand_h2d < base_h2d, f"H2D {base_h2d:.3f}->{cand_h2d:.3f} MiB"
    if policy == "h2d-reduction-total-nonregression":
        if base_h2d is None or cand_h2d is None:
            return False, "missing_h2d_transfer"
        if base_total is None or cand_total is None:
            return False, "missing_total_transfer"
        return cand_h2d < base_h2d and cand_total <= base_total, (
            f"H2D {base_h2d:.3f}->{cand_h2d:.3f} MiB; "
            f"total_transfer {base_total:.3f}->{cand_total:.3f} MiB"
        )
    if policy == "d2h-reduction":
        if base_d2h is None or cand_d2h is None:
            return False, "missing_d2h_transfer"
        return cand_d2h < base_d2h, f"D2H {base_d2h:.3f}->{cand_d2h:.3f} MiB"
    if policy == "d2h-reduction-total-nonregression":
        if base_d2h is None or cand_d2h is None:
            return False, "missing_d2h_transfer"
        if base_total is None or cand_total is None:
            return False, "missing_total_transfer"
        return cand_d2h < base_d2h and cand_total <= base_total, (
            f"D2H {base_d2h:.3f}->{cand_d2h:.3f} MiB; "
            f"total_transfer {base_total:.3f}->{cand_total:.3f} MiB"
        )
    if policy == "candidate-total-ceiling":
        if cand_total is None or args.max_candidate_transfer_mib is None:
            return False, "missing_candidate_total_or_ceiling"
        return cand_total <= args.max_candidate_transfer_mib, (
            f"candidate_total {cand_total:.3f} <= {args.max_candidate_transfer_mib:.3f} MiB"
        )
    if policy == "candidate-h2d-ceiling":
        if cand_h2d is None or args.max_candidate_h2d_mib is None:
            return False, "missing_candidate_h2d_or_ceiling"
        return cand_h2d <= args.max_candidate_h2d_mib, (
            f"candidate_H2D {cand_h2d:.3f} <= {args.max_candidate_h2d_mib:.3f} MiB"
        )
    if policy == "candidate-d2h-ceiling":
        if cand_d2h is None or args.max_candidate_d2h_mib is None:
            return False, "missing_candidate_d2h_or_ceiling"
        return cand_d2h <= args.max_candidate_d2h_mib, (
            f"candidate_D2H {cand_d2h:.3f} <= {args.max_candidate_d2h_mib:.3f} MiB"
        )
    raise ValueError(f"unknown residency policy: {policy}")


def command_promotion_gate(args: argparse.Namespace) -> int:
    baseline_rows = read_summary_rows(args.baseline_summary)
    candidate_summary_paths = summary_argument_paths(args.candidate_summary)
    if not candidate_summary_paths:
        raise SystemExit("at least one candidate summary is required")
    baseline_by_case = {row["case"]: row for row in baseline_rows}
    candidate_by_case_repeats = [
        {row["case"]: row for row in read_summary_rows(path)}
        for path in candidate_summary_paths
    ]
    candidate_by_case = candidate_by_case_repeats[0]
    cases = sorted(set(args.case or []) or (set(baseline_by_case) & set(candidate_by_case)))
    if not cases:
        raise SystemExit("no common cases to evaluate")
    baseline_is_reference = getattr(args, "baseline_is_reference", False)
    min_timing_repeats = max(1, int(getattr(args, "min_timing_repeats", 1)))

    fieldnames = (
        "case",
        "decision",
        "provenance_gate",
        "semantic_config_gate",
        "capability_gate",
        "ownership_gate",
        "physics_gate",
        "residency_gate",
        "performance_gate",
        "telemetry_gate",
        "speedup",
        "candidate_run_count",
        "candidate_sec_values",
        "candidate_sec_median",
        "candidate_sec_best",
        "candidate_sec_worst",
        "baseline_energy_diff",
        "candidate_energy_diff",
        "direct_energy_diff",
        "final_observable_diff",
        "component_energy_diff",
        "reference_mode",
        "reference_gate",
        "baseline_rows_status",
        "candidate_rows_status",
        "direct_rows_status",
        "baseline_transfer_mib",
        "candidate_transfer_mib",
        "reason",
    )
    rows: list[dict[str, str]] = []
    worst = 0

    for case in cases:
        base = baseline_by_case.get(case)
        candidate_rows_for_case = [by_case.get(case) for by_case in candidate_by_case_repeats]
        missing_candidate_count = sum(1 for row in candidate_rows_for_case if row is None)
        candidate_repeats = [row for row in candidate_rows_for_case if row is not None]
        cand = candidate_repeats[0] if candidate_repeats else None
        if base is None or cand is None or missing_candidate_count:
            row = {field: "" for field in fieldnames}
            row.update(
                {
                    "case": case,
                    "decision": "reject",
                    "provenance_gate": "fail",
                    "semantic_config_gate": "fail",
                    "capability_gate": "fail",
                    "ownership_gate": "fail",
                    "physics_gate": "fail",
                    "residency_gate": "fail",
                    "performance_gate": "fail",
                    "telemetry_gate": "fail",
                    "reference_gate": "fail",
                    "reference_mode": "baseline-output" if baseline_is_reference else "shared-reference-root",
                    "candidate_run_count": str(len(candidate_repeats)),
                    "reason": "missing_case_in_baseline_or_candidate",
                }
            )
            rows.append(row)
            worst = 1
            continue

        base_ok = base.get("status") == "0" and base.get("solver_status") == "ended_without_errors"
        cand_ok = all(
            row.get("status") == "0" and row.get("solver_status") == "ended_without_errors"
            for row in candidate_repeats
        )
        base_current = finite_float(base.get("current_energy", "nan"))
        cand_currents = [finite_float(row.get("current_energy", "nan")) for row in candidate_repeats]
        direct_energy_diff = ""
        direct_energy_values: list[float] = []
        if base_current is not None:
            direct_energy_values = [
                cand_current - base_current
                for cand_current in cand_currents
                if cand_current is not None
            ]
        direct_energy_ok = (
            base_current is not None
            and len(direct_energy_values) == len(candidate_repeats)
            and all(abs(value) <= args.energy_tolerance for value in direct_energy_values)
        )
        if direct_energy_values:
            direct_energy_diff = f"{max(abs(value) for value in direct_energy_values):.12g}"
        if baseline_is_reference:
            base_energy_ok = base_current is not None
            cand_energy_ok = all(value is not None for value in cand_currents) and direct_energy_ok
        else:
            base_energy_ok = finite_abs_leq(base.get("energy_diff", "nan"), args.energy_tolerance)
            cand_energy_ok = all(
                finite_abs_leq(row.get("energy_diff", "nan"), args.energy_tolerance)
                for row in candidate_repeats
            )

        base_row_summary_status = base.get("rows_physics_diff_status", "")
        cand_row_summary_statuses = [row.get("rows_physics_diff_status", "") for row in candidate_repeats]

        base_output = output_from_summary(base)
        cand_outputs = [output_from_summary(row) for row in candidate_repeats]
        direct_row_checks = [direct_output_rows_status(base_output, cand_output) for cand_output in cand_outputs]
        direct_row_status = next((status for status, _ in direct_row_checks if status != "0"), "0")
        direct_row_reason = next((reason for status, reason in direct_row_checks if status != "0"), "direct_rows=all")
        if baseline_is_reference:
            base_row_status = "baseline_reference"
            cand_row_status = "direct:" + ",".join(status for status, _ in direct_row_checks)
            allow_near_threshold_tail = bool(getattr(args, "allow_near_threshold_tail_rows", False))
            rows_ok = all(
                status == "0" or (allow_near_threshold_tail and status == NEAR_THRESHOLD_ROW_STATUS)
                for status, _ in direct_row_checks
            )
        else:
            base_row_status = base_row_summary_status
            cand_row_status = ",".join(cand_row_summary_statuses)
            allow_near_threshold_tail = bool(getattr(args, "allow_near_threshold_tail_rows", False))
            base_rows_ok = (
                base_row_status == "0"
                or (args.allow_skip_rows and base_row_status == "skip_policy")
                or (allow_near_threshold_tail and base_row_status == NEAR_THRESHOLD_ROW_STATUS)
            )
            cand_rows_ok = all(
                status == "0"
                or (args.allow_skip_rows and status == "skip_policy")
                or (allow_near_threshold_tail and status == NEAR_THRESHOLD_ROW_STATUS)
                for status in cand_row_summary_statuses
            )
            rows_ok = base_rows_ok and cand_rows_ok

        reference_output = base_output if baseline_is_reference else reference_output_from_summary(cand, case)
        reference_energy_base = finite_float(base.get("reference_energy", "nan"))
        reference_energy_cands = [finite_float(row.get("reference_energy", "nan")) for row in candidate_repeats]
        reference_energy_ok = False
        if baseline_is_reference:
            reference_energy_ok = base_current is not None and all(value is not None for value in cand_currents) and direct_energy_ok
        elif reference_energy_base is not None and all(value is not None for value in reference_energy_cands):
            reference_energy_ok = all(
                abs(value - reference_energy_base) <= args.energy_tolerance
                for value in reference_energy_cands
                if value is not None
            )
        if baseline_is_reference:
            reference_ok = base_output is not None and all(path is not None for path in cand_outputs) and reference_energy_ok
            reference_mode = "baseline-output"
        else:
            # A shared raw-output path proves neither the build selectors that
            # produced it nor the integrity of the files.  It remains useful
            # for diagnostics, but it cannot authorize promotion.  Use a
            # provenance-verified baseline summary as the explicit reference.
            reference_ok = False
            reference_mode = "unattested-shared-reference"

        final_diff = None
        final_reason = "not_checked"
        component_diff = None
        component_reason = "not_checked"
        observable_paths = (
            (base_output, *cand_outputs)
            if baseline_is_reference
            else (reference_output, base_output, *cand_outputs)
        )
        if all(path is not None for path in observable_paths):
            checked_paths = tuple(path for path in observable_paths if path is not None)
            final_diff, final_reason = max_required_observable_diff(checked_paths)
            component_diff, component_reason = max_required_observable_diff(
                checked_paths,
                keys=COMPONENT_OBSERVABLE_KEYS,
            )
        else:
            missing_paths = []
            if reference_output is None:
                missing_paths.append("reference_output")
            if base_output is None:
                missing_paths.append("baseline_output")
            if any(path is None for path in cand_outputs):
                missing_paths.append("candidate_output")
            final_reason = "missing_" + "_".join(missing_paths)
            component_reason = final_reason

        final_ok = final_diff is not None and final_diff <= args.observable_tolerance
        component_ok = component_diff is not None and component_diff <= args.component_tolerance
        physics_ok = (
            base_ok
            and cand_ok
            and base_energy_ok
            and cand_energy_ok
            and direct_energy_ok
            and rows_ok
            and reference_ok
            and final_ok
            and component_ok
        )

        residency_results = [promotion_residency_ok(base, row, args) for row in candidate_repeats]
        residency_ok = all(ok for ok, _ in residency_results)
        residency_reason = ";".join(reason for ok, reason in residency_results if not ok)
        if not residency_reason:
            residency_reason = residency_results[0][1]
        telemetry_results = [promotion_gpu_telemetry_ok(row) for row in candidate_repeats]
        telemetry_ok = all(ok for ok, _ in telemetry_results)
        telemetry_reason = ";".join(reason for ok, reason in telemetry_results if not ok)
        if not telemetry_reason:
            telemetry_reason = telemetry_results[0][1]
        capability_results = [promotion_capability_ok(row) for row in candidate_repeats]
        capability_ok = all(ok for ok, _ in capability_results)
        capability_reason = ";".join(reason for ok, reason in capability_results if not ok)
        if not capability_reason:
            capability_reason = capability_results[0][1]
        provenance_results = [promotion_build_provenance_ok(base)] + [
            promotion_build_provenance_ok(row) for row in candidate_repeats
        ]
        repeat_provenance_ok, repeat_provenance_reason = promotion_repeat_provenance_ok(
            candidate_summary_paths, candidate_repeats
        )
        candidate_builds_consistent, candidate_builds_reason = (
            promotion_candidate_builds_consistent(candidate_repeats)
        )
        semantic_config_ok, semantic_config_reason = (
            validation_semantic_build_configs_compatible(base, candidate_repeats)
        )
        provenance_ok = (
            all(ok for ok, _ in provenance_results)
            and repeat_provenance_ok
            and candidate_builds_consistent
            and semantic_config_ok
        )
        provenance_reason = ";".join(reason for ok, reason in provenance_results if not ok)
        if not repeat_provenance_ok:
            provenance_reason = ";".join(
                reason
                for reason in (provenance_reason, repeat_provenance_reason)
                if reason
            )
        if not candidate_builds_consistent:
            provenance_reason = ";".join(
                reason
                for reason in (provenance_reason, candidate_builds_reason)
                if reason
            )
        if not semantic_config_ok:
            provenance_reason = ";".join(
                reason
                for reason in (provenance_reason, semantic_config_reason)
                if reason
            )
        if not provenance_reason:
            provenance_reason = ";".join(
                [reason for _, reason in provenance_results]
                + [
                    repeat_provenance_reason,
                    candidate_builds_reason,
                    semantic_config_reason,
                ]
            )
        ownership_results = [promotion_observed_ownership_ok(row) for row in candidate_repeats]
        ownership_ok = all(ok for ok, _ in ownership_results)
        ownership_reason = ";".join(reason for ok, reason in ownership_results if not ok)
        if not ownership_reason:
            ownership_reason = ownership_results[0][1]

        base_sec = row_float(base, "elapsed_sec")
        candidate_secs = [row_float(row, "elapsed_sec") for row in candidate_repeats]
        valid_candidate_secs = [value for value in candidate_secs if value is not None]
        candidate_run_count = len(candidate_repeats)
        candidate_sec_values = format_float_values(valid_candidate_secs)
        candidate_sec_median = statistics.median(valid_candidate_secs) if len(valid_candidate_secs) == candidate_run_count else None
        candidate_sec_best = min(valid_candidate_secs) if valid_candidate_secs else None
        candidate_sec_worst = max(valid_candidate_secs) if valid_candidate_secs else None
        speedup = ""
        performance_ok = False
        timing_repeats_ok = candidate_run_count >= min_timing_repeats
        if base_sec is not None and candidate_sec_median is not None and candidate_sec_median > 0:
            speedup_value = base_sec / candidate_sec_median
            speedup = f"{speedup_value:.3f}"
            performance_ok = (
                timing_repeats_ok
                and candidate_sec_median < base_sec
                and speedup_value >= args.min_speedup
            )

        base_transfer = transfer_total(base)
        candidate_transfers = [transfer_total(row) for row in candidate_repeats]
        valid_candidate_transfers = [value for value in candidate_transfers if value is not None]
        cand_transfer = max(valid_candidate_transfers) if len(valid_candidate_transfers) == candidate_run_count else None
        reasons = []
        if not base_ok:
            reasons.append("baseline_not_clean")
        if not cand_ok:
            reasons.append("candidate_not_clean")
        if not base_energy_ok:
            reasons.append(f"baseline_energy_diff_exceeds_{args.energy_tolerance:g}")
        if not cand_energy_ok:
            reasons.append(f"candidate_energy_diff_exceeds_{args.energy_tolerance:g}")
        if not direct_energy_ok:
            reasons.append(f"direct_energy_diff_exceeds_{args.energy_tolerance:g}")
        if not rows_ok:
            if baseline_is_reference:
                reasons.append(direct_row_reason)
            else:
                reasons.append(
                    f"rows_status=baseline:{base_row_status or 'missing'},candidate:{cand_row_status or 'missing'}"
                )
        if not reference_ok:
            reasons.append(
                "reference_provenance_invalid"
                if baseline_is_reference
                else "shared_reference_root_unattested"
            )
        if not final_ok:
            if final_diff is None:
                reasons.append(final_reason)
            else:
                reasons.append(f"final_observable_diff_exceeds_{args.observable_tolerance:g}")
        if not component_ok:
            if component_diff is None:
                reasons.append(component_reason)
            else:
                reasons.append(f"component_energy_diff_exceeds_{args.component_tolerance:g}")
        if not capability_ok:
            reasons.append(capability_reason)
        if not provenance_ok:
            reasons.append(provenance_reason)
        if not ownership_ok:
            reasons.append(ownership_reason)
        if not residency_ok:
            reasons.append(residency_reason)
        if not telemetry_ok:
            reasons.append(telemetry_reason)
        if len(valid_candidate_secs) != candidate_run_count:
            reasons.append("missing_candidate_elapsed_sec")
        if not timing_repeats_ok:
            reasons.append(f"candidate_run_count={candidate_run_count}<min_timing_repeats={min_timing_repeats}")
        if not performance_ok:
            reasons.append(f"speedup={speedup or 'missing'}")

        decision = (
            "promote"
            if provenance_ok
            and capability_ok
            and ownership_ok
            and physics_ok
            and residency_ok
            and performance_ok
            and telemetry_ok
            else "reject"
        )
        if decision != "promote":
            worst = 1
        rows.append(
            {
                "case": case,
                "decision": decision,
                "provenance_gate": "pass" if provenance_ok else "fail",
                "semantic_config_gate": "pass" if semantic_config_ok else "fail",
                "capability_gate": "pass" if capability_ok else "fail",
                "ownership_gate": "pass" if ownership_ok else "fail",
                "physics_gate": "pass" if physics_ok else "fail",
                "residency_gate": "pass" if residency_ok else "fail",
                "performance_gate": "pass" if performance_ok else "fail",
                "telemetry_gate": "pass" if telemetry_ok else "fail",
                "speedup": speedup,
                "candidate_run_count": str(candidate_run_count),
                "candidate_sec_values": candidate_sec_values,
                "candidate_sec_median": "" if candidate_sec_median is None else f"{candidate_sec_median:.3f}",
                "candidate_sec_best": "" if candidate_sec_best is None else f"{candidate_sec_best:.3f}",
                "candidate_sec_worst": "" if candidate_sec_worst is None else f"{candidate_sec_worst:.3f}",
                "baseline_energy_diff": base.get("energy_diff", ""),
                "candidate_energy_diff": ",".join(row.get("energy_diff", "") for row in candidate_repeats),
                "direct_energy_diff": direct_energy_diff,
                "final_observable_diff": "" if final_diff is None else f"{final_diff:.6e}",
                "component_energy_diff": "" if component_diff is None else f"{component_diff:.6e}",
                "reference_mode": reference_mode,
                "reference_gate": "pass" if reference_ok else "fail",
                "baseline_rows_status": base_row_status,
                "candidate_rows_status": cand_row_status,
                "direct_rows_status": direct_row_status,
                "baseline_transfer_mib": "" if base_transfer is None else f"{base_transfer:.3f}",
                "candidate_transfer_mib": "" if cand_transfer is None else f"{cand_transfer:.3f}",
                "reason": ";".join(reasons) if reasons else residency_reason,
            }
        )

    if args.output is not None:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter="\t", lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)

    print("\t".join(fieldnames))
    for row in rows:
        print("\t".join(row[field] for field in fieldnames))
    if args.output is not None:
        print(f"Promotion gate report: {args.output}")
    return worst


def command_compare(args: argparse.Namespace) -> int:
    baseline_rows = read_summary_rows(args.baseline_summary)
    candidate_rows = read_summary_rows(args.candidate_summary)
    baseline_by_case = {row["case"]: row for row in baseline_rows}
    candidate_by_case = {row["case"]: row for row in candidate_rows}
    cases = sorted(set(baseline_by_case) & set(candidate_by_case))
    if not cases:
        raise SystemExit("no common cases to compare")

    print(
        "case\tbaseline_mode\tcandidate_mode\tbaseline_status\tcandidate_status\t"
        "baseline_sec\tcandidate_sec\tspeedup\tbaseline_energy\tcandidate_energy\t"
        "delta_energy\trows\tphysics\tphysics_reason\t"
        "semantic_config\tsemantic_config_reason\t"
        "candidate_gpu_shape\tcandidate_active10\tcandidate_max_mem\t"
        "candidate_H2D\tcandidate_D2H"
    )
    worst = 0
    for case in cases:
        base = baseline_by_case[case]
        cand = candidate_by_case[case]
        base_sec = row_float(base, "elapsed_sec")
        cand_sec = row_float(cand, "elapsed_sec")
        base_energy = row_float(base, "current_energy")
        cand_energy = row_float(cand, "current_energy")
        speedup = ""
        delta_energy = "nan"
        if base_sec is not None and cand_sec is not None and cand_sec > 0:
            speedup = f"{base_sec / cand_sec:.3f}"
        if base_energy is not None and cand_energy is not None:
            delta_energy = f"{cand_energy - base_energy:.12g}"
        rows = f"{cand.get('current_rows', '')}/{base.get('current_rows', '')}"
        base_ok = base.get("status") == "0" and base.get("solver_status") == "ended_without_errors"
        cand_ok = cand.get("status") == "0" and cand.get("solver_status") == "ended_without_errors"
        energy_tolerance = float(getattr(args, "energy_tolerance", TERMINAL_ROW_ENERGY_TOL))
        observable_tolerance = float(
            getattr(args, "observable_tolerance", TERMINAL_ROW_ENERGY_TOL)
        )
        direct_energy_ok = (
            base_energy is not None
            and cand_energy is not None
            and abs(cand_energy - base_energy) <= energy_tolerance
        )
        base_output = output_from_summary(base)
        cand_output = output_from_summary(cand)
        direct_row_status, direct_row_reason = direct_output_rows_status(
            base_output, cand_output
        )
        allow_near_threshold_tail = bool(
            getattr(args, "allow_near_threshold_tail_rows", False)
        )
        direct_rows_ok = direct_row_status == "0" or (
            allow_near_threshold_tail
            and direct_row_status == NEAR_THRESHOLD_ROW_STATUS
        )
        if base_output is None or cand_output is None:
            direct_observable_diff = None
            direct_observable_reason = "missing_baseline_or_candidate_output"
        else:
            direct_observable_diff, direct_observable_reason = (
                max_required_observable_diff((base_output, cand_output))
            )
        direct_observable_ok = (
            direct_observable_diff is not None
            and direct_observable_diff <= observable_tolerance
        )
        physics_reasons: list[str] = []
        if not direct_energy_ok:
            physics_reasons.append(
                f"direct_energy_diff_exceeds_{energy_tolerance:g}"
            )
        if not direct_rows_ok:
            physics_reasons.append(
                f"direct_rows_status={direct_row_status}:{direct_row_reason}"
            )
        if not direct_observable_ok:
            if direct_observable_diff is None:
                physics_reasons.append(
                    f"direct_observable_invalid:{direct_observable_reason}"
                )
            else:
                physics_reasons.append(
                    f"direct_observable_diff_exceeds_{observable_tolerance:g}:"
                    f"{direct_observable_diff:.6e}"
                )
        physics_ok = direct_energy_ok and direct_rows_ok and direct_observable_ok
        physics_reason = (
            "direct_cpu_gpu_physics_match"
            if physics_ok
            else ";".join(physics_reasons)
        )
        semantic_config_ok, semantic_config_reason = (
            validation_semantic_build_configs_compatible(base, (cand,))
        )
        if not base_ok or not cand_ok or not physics_ok or not semantic_config_ok:
            worst = 1
        print(
            "\t".join(
                (
                    case,
                    base.get("mode", ""),
                    cand.get("mode", ""),
                    base.get("solver_status", base.get("status", "")),
                    cand.get("solver_status", cand.get("status", "")),
                    base.get("elapsed_sec", ""),
                    cand.get("elapsed_sec", ""),
                    speedup,
                    base.get("current_energy", ""),
                    cand.get("current_energy", ""),
                    delta_energy,
                    rows,
                    "match" if physics_ok else "mismatch",
                    physics_reason,
                    "match" if semantic_config_ok else "mismatch",
                    semantic_config_reason,
                    cand.get("gpu_shape", ""),
                    cand.get("gpu_active10_pct", ""),
                    cand.get("gpu_max_mem_mib", ""),
                    cand.get("transfer_h2d_mib", ""),
                    cand.get("transfer_d2h_mib", ""),
                )
            )
        )
    return worst


def write_coverage_tsv(path: Path, rows: list[dict[str, str]]) -> None:
    fieldnames = (
        "category",
        "target",
        "scope",
        "status",
        "case_count",
        "configured_reference_count",
        "usable_baseline_count",
        "cases",
        "usable_baseline_cases",
        "description",
    )
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({field: row.get(field, "") for field in fieldnames})


def command_coverage(args: argparse.Namespace) -> int:
    cases = load_cases(args.manifest)
    catalog = load_reference_catalog(args.reference_catalog)
    rows = coverage_rows(cases, catalog, args.scope)
    if args.output is not None:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        write_coverage_tsv(args.output, rows)

    print(
        "category\ttarget\tscope\tstatus\tcase_count\tconfigured_reference_count\t"
        "usable_baseline_count\tcases\tusable_baseline_cases\tdescription"
    )
    for row in rows:
        print(
            "\t".join(
                (
                    row["category"],
                    row["target"],
                    row["scope"],
                    row["status"],
                    row["case_count"],
                    row["configured_reference_count"],
                    row["usable_baseline_count"],
                    row["cases"],
                    row["usable_baseline_cases"],
                    row["description"],
                )
            )
        )
    missing_count = sum(1 for row in rows if row["status"] != "ready")
    print(f"Coverage gaps: {missing_count}/{len(rows)}")
    if args.output is not None:
        print(f"Coverage report: {args.output}")
    return 1 if args.fail_on_missing and missing_count else 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, help="JSON manifest with a 'cases' array.")
    sub = parser.add_subparsers(dest="command", required=True)

    list_parser = sub.add_parser("list", help="List configured Gogny truth-set cases.")
    list_parser.set_defaults(func=command_list)

    run_parser = sub.add_parser("run", help="Run cases sequentially.")
    run_parser.add_argument("--case", action="append", help="Case name to run. Repeatable. Defaults to all cases.")
    run_parser.add_argument(
        "--mode",
        action="append",
        choices=(
            "gpu-default",
            "gpu-audit",
            "gpu-large-device",
            "gpu-large-device-audit",
            "gpu-large-device-trace",
            "gpu-large-device-expect",
            "gpu-large-device-expect-audit",
            "gpu-large-device-expect-trace",
            "cpu-gogny",
        ),
        default=None,
        help=(
            "Execution mode. Repeatable. gpu-default adds residency tracing only; "
            "gpu-audit adds tracing and transfer audit without forcing GPU ownership. "
            "Default: gpu-audit."
        ),
    )
    run_parser.add_argument(
        "--exe", "--gpu-exe", dest="exe", type=Path, default=DEFAULT_GPU_EXE,
        help=f"GPU executable path. Default: {DEFAULT_GPU_EXE}",
    )
    run_parser.add_argument(
        "--cpu-exe", type=Path, default=DEFAULT_CPU_EXE,
        help=f"CPU executable used only for cpu-gogny mode. Default: {DEFAULT_CPU_EXE}",
    )
    run_parser.add_argument("--output-root", type=Path, default=DEFAULT_OUTPUT_ROOT, help="Audit output directory.")
    run_parser.add_argument("--timeout-sec", type=int, help="Override per-case timeout.")
    run_parser.add_argument("--sample-interval", type=float, default=1.0, help="GPU sample interval in seconds.")
    run_parser.add_argument(
        "--gpu-lock-file",
        type=Path,
        default=DEFAULT_GPU_LOCK_PATH,
        help=f"Cross-process GPU execution lock. Default: {DEFAULT_GPU_LOCK_PATH}",
    )
    run_parser.add_argument("--reference-root", type=Path, help="Optional root containing reference outputs.")
    run_parser.add_argument("--keep-existing", action="store_true", help="Do not delete an existing case run directory.")
    run_parser.add_argument(
        "--allow-unverified-build-provenance",
        action="store_true",
        help=(
            "Explicitly run despite missing, mismatched, custom, or unreadable build provenance. "
            "The override and rejection reason are recorded in env.txt and every summary row."
        ),
    )
    run_parser.add_argument(
        "--env",
        action="append",
        default=None,
        metavar="KEY=VALUE",
        help="Explicit environment override applied after mode defaults. Repeatable; intended for guarded diagnostics.",
    )
    run_parser.add_argument(
        "--repeat",
        type=int,
        default=1,
        help="Run the selected case/mode set this many serialized times. Repeats write repeat_XX/suite_summary.tsv. Default: 1.",
    )
    run_parser.set_defaults(func=command_run)

    campaign_parser = sub.add_parser("campaign", help="Run a single central campaign plan sequentially.")
    campaign_parser.add_argument("--case", action="append", help="Case name to run. Repeatable. Defaults to all cases.")
    campaign_parser.add_argument(
        "--profile",
        choices=(
            "stable-core",
            "fast-large-candidate",
            "icou2-final-expect-candidate",
            "icou-m4-coulgauss-resident-candidate",
            "stream4-large-hfb-candidate",
            "stream4-fast-large-candidate",
        ),
        default="stable-core",
        help="Central run-selection profile. Default: stable-core.",
    )
    campaign_parser.add_argument(
        "--exe", "--gpu-exe", dest="exe", type=Path, default=DEFAULT_GPU_EXE,
        help=f"GPU executable path. Default: {DEFAULT_GPU_EXE}",
    )
    campaign_parser.add_argument(
        "--cpu-exe", type=Path, default=DEFAULT_CPU_EXE,
        help=f"CPU executable used only for cpu-gogny plans. Default: {DEFAULT_CPU_EXE}",
    )
    campaign_parser.add_argument("--output-root", type=Path, default=DEFAULT_OUTPUT_ROOT, help="Audit output directory.")
    campaign_parser.add_argument("--timeout-sec", type=int, help="Override per-case timeout.")
    campaign_parser.add_argument("--sample-interval", type=float, default=1.0, help="GPU sample interval in seconds.")
    campaign_parser.add_argument(
        "--gpu-lock-file",
        type=Path,
        default=DEFAULT_GPU_LOCK_PATH,
        help=f"Cross-process GPU execution lock. Default: {DEFAULT_GPU_LOCK_PATH}",
    )
    campaign_parser.add_argument(
        "--reference-catalog",
        type=Path,
        default=None,
        help=(
            f"JSON reference catalog. Default: {DEFAULT_REFERENCE_CATALOG}. "
            "When supplied explicitly, matching catalog entries override manifest reference roots."
        ),
    )
    campaign_parser.add_argument("--keep-existing", action="store_true", help="Do not delete an existing case run directory.")
    campaign_parser.add_argument(
        "--allow-unverified-build-provenance",
        action="store_true",
        help=(
            "Explicitly run despite missing, mismatched, custom, or unreadable build provenance. "
            "The override and rejection reason are recorded in env.txt and every summary row."
        ),
    )
    campaign_parser.add_argument(
        "--repeat",
        type=int,
        default=1,
        help="Run the resolved campaign this many serialized times. Repeats write repeat_XX/suite_summary.tsv. Default: 1.",
    )
    campaign_parser.add_argument("--dry-run", action="store_true", help="Print the resolved campaign plan without running it.")
    campaign_parser.set_defaults(func=command_campaign)

    summarize_parser = sub.add_parser("summarize", help="Print a compact table from a suite_summary.tsv.")
    summarize_parser.add_argument("--output-root", type=Path, required=True, help="Output root containing suite_summary.tsv.")
    summarize_parser.set_defaults(func=command_summarize)

    compare_parser = sub.add_parser("compare", help="Compare candidate suite summary against a baseline summary.")
    compare_parser.add_argument("--baseline-summary", type=Path, required=True, help="Baseline suite_summary.tsv.")
    compare_parser.add_argument("--candidate-summary", type=Path, required=True, help="Candidate suite_summary.tsv.")
    compare_parser.add_argument(
        "--energy-tolerance",
        type=float,
        default=TERMINAL_ROW_ENERGY_TOL,
        help="Maximum direct CPU/GPU final-energy difference. Default: 5e-6.",
    )
    compare_parser.add_argument(
        "--observable-tolerance",
        type=float,
        default=TERMINAL_ROW_ENERGY_TOL,
        help="Maximum direct CPU/GPU final-observable difference. Default: 5e-6.",
    )
    compare_parser.add_argument(
        "--allow-near-threshold-tail-rows",
        action="store_true",
        help=(
            "Allow the reviewed near-threshold convergence-tail row classification; "
            "ordinary row mismatches remain fatal."
        ),
    )
    compare_parser.set_defaults(func=command_compare)

    promotion_parser = sub.add_parser(
        "promotion-gate",
        help="Evaluate whether a candidate summary may be promoted to a Gogny default.",
    )
    promotion_parser.add_argument("--baseline-summary", type=Path, required=True, help="Current default/baseline summary.")
    promotion_parser.add_argument(
        "--candidate-summary",
        type=Path,
        action="append",
        required=True,
        help=(
            "Candidate summary to gate. Repeat for serialized repeated timing runs; "
            "the performance gate uses median candidate elapsed_sec while physics/residency/telemetry gates must pass for every candidate."
        ),
    )
    promotion_parser.add_argument("--case", action="append", help="Case name to evaluate. Repeatable. Defaults to common cases.")
    promotion_parser.add_argument(
        "--energy-tolerance",
        type=float,
        default=5.0e-6,
        help="Maximum absolute candidate energy_diff versus its reference. Default: 5e-6.",
    )
    promotion_parser.add_argument(
        "--observable-tolerance",
        type=float,
        default=5.0e-6,
        help="Maximum final-observable diff across reference, baseline, and candidate outputs. Default: 5e-6.",
    )
    promotion_parser.add_argument(
        "--component-tolerance",
        type=float,
        default=5.0e-6,
        help="Maximum component-energy diff across reference, baseline, and candidate outputs. Default: 5e-6.",
    )
    promotion_parser.add_argument(
        "--allow-skip-rows",
        action="store_true",
        help="Allow candidate rows_physics_diff_status=skip_policy to satisfy the physics gate.",
    )
    promotion_parser.add_argument(
        "--allow-near-threshold-tail-rows",
        action="store_true",
        help=(
            "Allow rows_physics_diff_status=near_threshold_tail to satisfy the physics gate. "
            "This is for reviewed GPU convergence-tail equivalence only; it does not allow skip_policy rows."
        ),
    )
    promotion_parser.add_argument(
        "--baseline-is-reference",
        action="store_true",
        help=(
            "Treat the baseline output as the authoritative reference artifact. "
            "This keeps strict direct energy, row, final-observable, component, and semantic-build checks against the baseline. "
            "Promotion rejects unattested shared raw-reference roots."
        ),
    )
    promotion_parser.add_argument(
        "--min-speedup",
        type=float,
        default=1.0,
        help="Minimum baseline/candidate elapsed-time speedup. Candidate must also be strictly faster. Default: 1.0.",
    )
    promotion_parser.add_argument(
        "--min-timing-repeats",
        type=int,
        default=1,
        help="Minimum number of candidate summaries required for the performance gate. Default: 1.",
    )
    promotion_parser.add_argument(
        "--residency-policy",
        choices=(
            "total-transfer-reduction",
            "h2d-reduction",
            "h2d-reduction-total-nonregression",
            "d2h-reduction",
            "d2h-reduction-total-nonregression",
            "candidate-total-ceiling",
            "candidate-h2d-ceiling",
            "candidate-d2h-ceiling",
            "none",
        ),
        default="total-transfer-reduction",
        help="Residency evidence required for promotion. Default: total-transfer-reduction.",
    )
    promotion_parser.add_argument("--max-candidate-transfer-mib", type=float, help="Ceiling for candidate total transfer MiB.")
    promotion_parser.add_argument("--max-candidate-h2d-mib", type=float, help="Ceiling for candidate H2D transfer MiB.")
    promotion_parser.add_argument("--max-candidate-d2h-mib", type=float, help="Ceiling for candidate D2H transfer MiB.")
    promotion_parser.add_argument("--output", type=Path, help="Optional TSV path for the gate report.")
    promotion_parser.set_defaults(func=command_promotion_gate)

    coverage_parser = sub.add_parser("coverage", help="Report missing truth-set cases and usable baselines.")
    coverage_parser.add_argument(
        "--reference-catalog",
        type=Path,
        default=DEFAULT_REFERENCE_CATALOG,
        help=f"JSON reference catalog. Default: {DEFAULT_REFERENCE_CATALOG}",
    )
    coverage_parser.add_argument(
        "--scope",
        choices=("gogny", "all"),
        default="gogny",
        help="Coverage scope for physics-variant targets. Default: gogny.",
    )
    coverage_parser.add_argument("--output", type=Path, help="Optional TSV path for the coverage report.")
    coverage_parser.add_argument("--fail-on-missing", action="store_true", help="Return nonzero if any target is missing.")
    coverage_parser.set_defaults(func=command_coverage)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if getattr(args, "mode", None) is None:
        args.mode = ["gpu-audit"]
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
