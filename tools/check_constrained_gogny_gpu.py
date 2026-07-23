#!/usr/bin/env python3
"""Check the constrained D1S Gogny GPU-field default on Dy152 run_000009."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import gogny_truth_set


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CPU_EXE = ROOT / "code" / "src" / "hfbtho_cpu"
DEFAULT_GPU_EXE = ROOT / "code" / "src" / "hfbtho_gpu"
REFERENCE_ROOT = ROOT / "data" / "outputs" / "reference_extracted" / "run_000009"
DEFAULT_NAMELIST = REFERENCE_ROOT / "hfbtho_NAMELIST.dat"
Q40_BOUNDARY_NAMELIST = ROOT / "data" / "hfbtho_NAMELIST_Dy152_N14_gogny_q40.dat"
COMPARE = ROOT / "tools" / "compare_thoout_observables.py"
ERROR_RE = re.compile(
    r"CUDA Error|GPU_ERROR|illegal memory|STOP:|failed to compute eigenvalues|did not converge",
    re.IGNORECASE,
)
OVERALL_RE = re.compile(r"overall_max_abs_diff_vs_[^=]+=(?P<value>[0-9.eE+-]+)")
HFB1012_SHADOW_RE = re.compile(
    r"\[HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW\].*?"
    r"max_d_vn=\s*(?P<vn>[0-9.eE+-]+).*?"
    r"max_d_vp=\s*(?P<vp>[0-9.eE+-]+).*?"
    r"max_d_vsn=\s*(?P<vsn>[0-9.eE+-]+).*?"
    r"max_d_vsp=\s*(?P<vsp>[0-9.eE+-]+)",
)
ACCEPTED_HFB1002_STACK_KEYS = (
    "HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE",
    "HFBTHO_HFB993_CONSTRAINED_BRIN_TAIL_SYNC",
    "HFBTHO_HFB994_CONSTRAINED_LAGRANGE_QP_BRIDGE",
    "HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE",
    "HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP",
    "HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK",
    "HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE",
    "HFBTHO_HFB999_CONSTRAINED_LAGRANGE_DEVICE_METADATA",
    "HFBTHO_HFB1000_CONSTRAINED_LAGRANGE_FIELD_CACHE",
    "HFBTHO_HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP",
    "HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH",
)
HFB995_STACK_KEYS = ACCEPTED_HFB1002_STACK_KEYS[:4]
HFB996_ENV_KEY = "HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP"
HFB995_REQUIRED_AUDIT_LABELS = (
    "densit.ro",
    "densit.tau",
    "hfb994.lagrange.cnsmat",
)
HFB995_REQUIRED_FULL_QP_MIRROR_LABELS = (
    "hfb992.constrained_qp_bridge.RVqp",
    "hfb992.constrained_qp_bridge.RUqp",
)
HFB996_REQUIRED_AUDIT_LABELS = HFB995_REQUIRED_AUDIT_LABELS + (
    "hfb992.constrained_qp_bridge.REqp",
)
HFB996_FORBIDDEN_AUDIT_LABELS = HFB995_REQUIRED_FULL_QP_MIRROR_LABELS
HFB1002_REQUIRED_AUDIT_LABELS = (
    "hfb1002.lagrange.cnsmat_batch",
    "densit.full_bulk_with_norm_sums",
)
HFB1002_FORBIDDEN_AUDIT_LABELS = (
    "hfb1000.lagrange.cnsmat",
    "hfb992.constrained_qp_bridge.RVqp",
    "hfb992.constrained_qp_bridge.RUqp",
    "hfb992.constrained_qp_bridge.REqp",
)
HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS = (
    "HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE",
    "device_constrained_local_field",
)
HFB1005_ENV_KEY = "HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"
HFB1005_REQUIRED_AUDIT_LABELS = (
    "hfb1002.lagrange.cnsmat_batch",
)
HFB1005_REQUIRED_DENSITY_LABELS = (
    "densit.ro_dj_bulk_with_norm_sums",
    "densit.ro_dj_bulk",
)
HFB1005_FORBIDDEN_AUDIT_LABELS = HFB1002_FORBIDDEN_AUDIT_LABELS + (
    "densit.full_bulk_with_norm_sums",
)
HFB1006_ENV_KEY = "HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"
HFB1006_REQUIRED_AUDIT_LABELS = (
    "hfb1002.lagrange.cnsmat_batch",
    "densit.ro_dj_kinetic_bulk_with_norm_sums",
)
HFB1006_FORBIDDEN_AUDIT_LABELS = HFB1002_FORBIDDEN_AUDIT_LABELS + (
    "densit.full_bulk_with_norm_sums",
    "densit.ro_dj_bulk_with_norm_sums",
    "densit.ro_dj_bulk",
    "expect.basic_reductions",
)
HFB1007_ENV_KEY = "HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"
HFB1007_REQUIRED_AUDIT_LABELS = HFB1006_REQUIRED_AUDIT_LABELS + (
    "gogny.trace_finite_range_jx_packet",
)
HFB1007_FORBIDDEN_AUDIT_LABELS = HFB1006_FORBIDDEN_AUDIT_LABELS + (
    "gogny.trace_finite_range_packet",
    "multipole.jx_from_rkak",
)
HFB1009_ENV_KEY = "HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP"
HFB1009_REQUIRED_AUDIT_LABELS = HFB1007_REQUIRED_AUDIT_LABELS
HFB1009_FORBIDDEN_AUDIT_LABELS = HFB1007_FORBIDDEN_AUDIT_LABELS + (
    "gamdel_fallback.rk",
    "gamdel_fallback.ak",
)
HFB1012_ENV_KEY = "HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW"
HFB1013_ENV_KEY = "HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW"
HFB1014_ENV_KEY = "HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR"
HFB1015_ENV_KEY = "HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE"
HFB1016_ENV_KEY = "HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR"
HFB1025_ENV_KEY = "HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT"
HFB1026_ENV_KEY = "HFBTHO_HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU"
HFB1026_MARKER = "HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU"
HFB1026_FULL_DENSITY_AUDIT_LABEL = "densit.full_bulk_with_norm_sums"
HFB1026_QP_AUDIT_LABELS = (
    "hfbdiag.RVqp",
    "hfbdiag.RUqp",
)
HFB1026_FORBIDDEN_DENSIT_FALLBACK_LABELS = (
    "densit_fallback.RVqp",
    "densit_fallback.RUqp",
)
HFB1025_RECOVERY_AUDIT_LABELS = (
    "hfb996.host_recovery.RVqpN",
    "hfb996.host_recovery.RUqpN",
    "hfb996.host_recovery.RVqpP",
    "hfb996.host_recovery.RUqpP",
    "hfb1001.lagrange_recovery.REqpN",
    "hfb1001.lagrange_recovery.REqpP",
)
HFB1025_POST_RECOVERY_MIRROR_LABELS = (
    "hfb992.constrained_qp_bridge.RVqp",
    "hfb992.constrained_qp_bridge.RUqp",
    "hfb992.constrained_qp_bridge.REqp",
)
CHECKER_BASE_ENV = {
    "HFBTHO_GOGNY_RESIDENCY_TRACE": "1",
    "HFBTHO_HFB314_TIMING_PROFILE": "1",
}
CONSTRAINED_OPTIN_MARKER_RE = re.compile(
    r"\[(?P<marker>HFB(?:99[2-9]|100[0-9]|101[0-6]|102[5-6])_CONSTRAINED[A-Z0-9_]*)\]"
)
CONSTRAINED_OPTOUT_FORBIDDEN_PROFILE_MARKERS = (
    "[GPU_PROFILE] hfb314_gogny_kernel_enqueue_wall",
    "[GPU_PROFILE] hfb314_gogny_pack_enqueue_wall",
)
Q40_ALLOWED_INACTIVE_GATE_MARKERS = (
    "HFB992_CONSTRAINED_HFBDIAG_GATE",
    "HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE",
)
Q40_GATE_ACTIVE_RE = re.compile(r"\bactive\s*=\s*(?P<active>[TF])\b", re.IGNORECASE)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cpu-exe", type=Path, default=DEFAULT_CPU_EXE, help=f"CPU oracle executable. Default: {DEFAULT_CPU_EXE}")
    parser.add_argument("--gpu-exe", type=Path, default=DEFAULT_GPU_EXE, help=f"GPU executable. Default: {DEFAULT_GPU_EXE}")
    parser.add_argument(
        "--output-root",
        type=Path,
        default=Path("/tmp/hfbtho_constrained_gogny_gpu_check"),
        help="Scratch output root.",
    )
    parser.add_argument("--timeout-sec", type=int, default=180, help="Per-run timeout in seconds.")
    parser.add_argument("--tolerance", type=float, default=5.0e-6, help="Observable comparison tolerance.")
    parser.add_argument(
        "--allow-near-threshold-tail-rows",
        action="store_true",
        help=(
            "Accept only the truth-set classifier's narrowly bounded near-threshold "
            "convergence-tail status. Exact normalized CPU/GPU rows remain the default."
        ),
    )
    parser.add_argument("--keep-existing", action="store_true", help="Do not delete the output root before running.")
    parser.add_argument(
        "--no-optout",
        action="store_true",
        help="Only run the source-default GPU-field case; skip HFBTHO_GOGNY_GPU_CONSTRAINED=0.",
    )
    stack_group = parser.add_mutually_exclusive_group()
    stack_group.add_argument(
        "--accepted-hfb1002-stack",
        action="store_true",
        help="Run the accepted default-off HFB992-HFB1002 constrained stack and validate its audit markers.",
    )
    stack_group.add_argument(
        "--hfb995-constrained-densit-gpu-bridge-stack",
        action="store_true",
        help="Run the HFB995 constrained densit QP-consumer stack and validate that GPU densit still keeps the RV/RU mirror.",
    )
    stack_group.add_argument(
        "--hfb996-constrained-qp-mirror-skip-stack",
        action="store_true",
        help="Run the HFB995+HFB996 constrained stack and validate that the RV/RU mirror is skipped.",
    )
    stack_group.add_argument(
        "--hfb1005-constrained-local-density-mirror-stack",
        action="store_true",
        help="Run the HFB1005 constrained compact local-density mirror stack and validate its audit markers.",
    )
    stack_group.add_argument(
        "--hfb1006-constrained-density-kinetic-packet-stack",
        action="store_true",
        help="Run the HFB1006 constrained density+kinetic packet stack and validate its audit markers.",
    )
    stack_group.add_argument(
        "--hfb1007-constrained-finite-range-jx-packet-stack",
        action="store_true",
        help="Run the HFB1007 constrained finite-range+Jx packet stack and validate its audit markers.",
    )
    stack_group.add_argument(
        "--hfb1009-constrained-initial-rkak-bootstrap-stack",
        action="store_true",
        help="Run the HFB1009 constrained initial rk/ak bootstrap stack and validate its audit markers.",
    )
    stack_group.add_argument(
        "--hfb1012-constrained-local-field-shadow-stack",
        action="store_true",
        help="Run the HFB1012 pure constrained local-field shadow on the HFB1009 stack.",
    )
    stack_group.add_argument(
        "--hfb1013-constrained-central-field-correction-shadow-stack",
        action="store_true",
        help="Run the HFB1013 constrained central-field correction shadow on the HFB1012 stack.",
    )
    stack_group.add_argument(
        "--hfb1014-constrained-local-field-owner-repair-stack",
        action="store_true",
        help="Run the HFB1014 repaired constrained local-field owner on the HFB1009 stack.",
    )
    stack_group.add_argument(
        "--hfb1015-constrained-quadrupole-correction-device-stack",
        action="store_true",
        help="Run the HFB1015 device-generated constrained quadrupole correction on the HFB1014 stack.",
    )
    stack_group.add_argument(
        "--hfb1016-constrained-finite-range-jx-csr-stack",
        action="store_true",
        help="Run the HFB1016 CSR finite-range/Jx reduction on the HFB1015 stack.",
    )
    stack_group.add_argument(
        "--hfb1025-constrained-densit-recovery-inject-stack",
        action="store_true",
        help="Inject one guarded soft GPU-density failure on HFB1002 and validate RV/RU plus RE host recovery.",
    )
    stack_group.add_argument(
        "--q40-lambda-boundary",
        action="store_true",
        help=(
            "Run the Dy152 single-lambda=4 fail-closed boundary: fresh CPU, "
            "source-default GPU, and forced full HFB1016 GPU stack."
        ),
    )
    stack_group.add_argument(
        "--hfb1026-constrained-cpu-hfbdiag-densit-gpu",
        action="store_true",
        help=(
            "Run the default-off Dy152 Q20 slice with CPU hfbdiag/getLagrange, "
            "same-iteration host-QP publication, and full-mirror GPU density."
        ),
    )
    return parser.parse_args()


def accepted_hfb1002_env() -> dict[str, str]:
    env = {key: "1" for key in ACCEPTED_HFB1002_STACK_KEYS}
    env["HFBTHO_GPU_TRANSFER_AUDIT"] = "1"
    env["HFBTHO_EXPECT_SKIP_ITER_J"] = "0"
    return env


def hfb995_constrained_densit_gpu_bridge_env() -> dict[str, str]:
    env = {key: "1" for key in HFB995_STACK_KEYS}
    env["HFBTHO_GPU_TRANSFER_AUDIT"] = "1"
    env["HFBTHO_EXPECT_SKIP_ITER_J"] = "0"
    return env


def hfb996_constrained_qp_mirror_skip_env() -> dict[str, str]:
    env = hfb995_constrained_densit_gpu_bridge_env()
    env[HFB996_ENV_KEY] = "1"
    return env


def hfb1005_constrained_local_density_mirror_env() -> dict[str, str]:
    env = accepted_hfb1002_env()
    env[HFB1005_ENV_KEY] = "1"
    return env


def hfb1006_constrained_density_kinetic_packet_env() -> dict[str, str]:
    env = hfb1005_constrained_local_density_mirror_env()
    env[HFB1006_ENV_KEY] = "1"
    return env


def hfb1007_constrained_finite_range_jx_packet_env() -> dict[str, str]:
    env = hfb1006_constrained_density_kinetic_packet_env()
    env[HFB1007_ENV_KEY] = "1"
    return env


def hfb1009_constrained_initial_rkak_bootstrap_env() -> dict[str, str]:
    env = hfb1007_constrained_finite_range_jx_packet_env()
    env[HFB1009_ENV_KEY] = "1"
    return env


def hfb1012_constrained_local_field_shadow_env() -> dict[str, str]:
    env = hfb1009_constrained_initial_rkak_bootstrap_env()
    env[HFB1012_ENV_KEY] = "1"
    env["HFBTHO_GOGNY_FIELD_SHADOW"] = "1"
    env["HFBTHO_GOGNY_FIELD_ITER"] = "2"
    env["HFBTHO_GOGNY_FIELD_ITER_END"] = "2"
    return env


def hfb1013_constrained_central_field_correction_shadow_env() -> dict[str, str]:
    env = hfb1012_constrained_local_field_shadow_env()
    env[HFB1013_ENV_KEY] = "1"
    return env


def hfb1014_constrained_local_field_owner_repair_env() -> dict[str, str]:
    env = hfb1009_constrained_initial_rkak_bootstrap_env()
    env[HFB1014_ENV_KEY] = "1"
    return env


def hfb1015_constrained_quadrupole_correction_device_env() -> dict[str, str]:
    env = hfb1014_constrained_local_field_owner_repair_env()
    env[HFB1015_ENV_KEY] = "1"
    return env


def hfb1016_constrained_finite_range_jx_csr_env() -> dict[str, str]:
    env = hfb1015_constrained_quadrupole_correction_device_env()
    env[HFB1016_ENV_KEY] = "1"
    return env


def q40_forced_hfb1016_env() -> dict[str, str]:
    """Request every accepted constrained owner while preserving the lambda gate."""

    env = hfb1016_constrained_finite_range_jx_csr_env()
    env["HFBTHO_GOGNY_GPU_CONSTRAINED"] = "1"
    return env


def hfb1025_constrained_densit_recovery_inject_env() -> dict[str, str]:
    env = accepted_hfb1002_env()
    env[HFB1025_ENV_KEY] = "1"
    return env


def hfb1026_source_default_control_env() -> dict[str, str]:
    """Enable only transfer accounting on the source-default GPU control."""

    return {"HFBTHO_GPU_TRANSFER_AUDIT": "1"}


def hfb1026_constrained_cpu_hfbdiag_densit_gpu_env() -> dict[str, str]:
    """Request HFB1026 without enabling any HFB992-HFB1025 owner."""

    env = hfb1026_source_default_control_env()
    env[HFB1026_ENV_KEY] = "1"
    return env


def constrained_optout_env() -> dict[str, str]:
    """Return a clean source-default constrained-field opt-out control."""

    return {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"}


def checker_environment(env_delta: dict[str, str]) -> dict[str, str]:
    """Build a deterministic process environment for one checker run.

    Ambient HFBTHO switches are deliberately excluded.  Otherwise a shell
    export can silently turn a supposedly default or fallback control into a
    different experimental ownership stack.
    """

    env = {key: value for key, value in os.environ.items() if not key.startswith("HFBTHO_")}
    env.update(CHECKER_BASE_ENV)
    env.update(env_delta)
    return env


def final_energy(path: Path) -> str:
    energy = ""
    if not path.exists():
        return energy
    for line in path.read_text(errors="replace").splitlines():
        if "tEnergy: ehfb" in line:
            parts = line.split()
            if parts:
                energy = parts[-1]
    return energy


def combined_log(run_dir: Path) -> str:
    chunks: list[str] = []
    for name in ("run.log", "stderr.log", "hfbtho.out", "thoout.dat"):
        path = run_dir / name
        if path.exists():
            chunks.append(path.read_text(errors="replace"))
    return "\n".join(chunks)


def solver_log_text(run_dir: Path) -> str:
    return "\n".join(
        line for line in combined_log(run_dir).splitlines()
        if not line.startswith("[CHECKER_ENV]")
    )


def file_text_without_checker_env(path: Path) -> str:
    if not path.exists():
        return ""
    return "\n".join(
        line for line in path.read_text(errors="replace").splitlines()
        if not line.startswith("[CHECKER_ENV]")
    )


def count_in_file(path: Path, pattern: str) -> int:
    if not path.exists():
        return 0
    return path.read_text(errors="replace").count(pattern)


def count_in_file_without_checker_env(path: Path, pattern: str) -> int:
    return file_text_without_checker_env(path).count(pattern)


def count_in_solver_log(run_dir: Path, pattern: str) -> int:
    return solver_log_text(run_dir).count(pattern)


def constrained_optin_markers(run_dir: Path) -> list[str]:
    text = solver_log_text(run_dir)
    markers = {match.group("marker") for match in CONSTRAINED_OPTIN_MARKER_RE.finditer(text)}
    if "device_constrained_local_field" in text:
        markers.add("device_constrained_local_field")
    return sorted(markers)


def count_audit_label(path: Path, label: str) -> int:
    if not path.exists():
        return 0
    count = 0
    for line in path.read_text(errors="replace").splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[0] == "[GPU_AUDIT]" and parts[2] == label:
            count += 1
    return count


def audit_transfer_totals(path: Path, direction: str, label: str) -> tuple[int, int]:
    """Return an exact audit-record count and byte sum for one transfer label."""

    if not path.exists():
        return 0, 0
    expected_direction = direction.upper()
    count = 0
    byte_total = 0
    for line in path.read_text(errors="replace").splitlines():
        parts = line.split()
        if (
            len(parts) >= 3
            and parts[0] == "[GPU_AUDIT]"
            and parts[1].upper() == expected_direction
            and parts[2] == label
        ):
            if len(parts) < 5 or parts[4] != "bytes":
                raise RuntimeError(f"{path.parent.name}: malformed GPU audit record for {label}: {line}")
            try:
                transfer_bytes = int(parts[3])
            except ValueError as exc:
                raise RuntimeError(
                    f"{path.parent.name}: non-integral GPU audit byte count for {label}: {line}"
                ) from exc
            if transfer_bytes < 0:
                raise RuntimeError(f"{path.parent.name}: negative GPU audit byte count for {label}: {line}")
            count += 1
            byte_total += transfer_bytes
    return count, byte_total


def validate_hfb995_common_audit(run_dir: Path) -> int:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB995 audit validation")

    hfb995_markers = count_in_solver_log(run_dir, "HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE")
    if hfb995_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB995 constrained densit GPU bridge marker")
    if count_in_solver_log(run_dir, "GPU_DENSIT_FALLBACK") > 0:
        raise RuntimeError(f"{run_dir.name}: GPU density fallback occurred under HFB995")

    for label in HFB995_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    if count_in_file_without_checker_env(run_log, "HFBTHO_EXPECT_SKIP_ITER_J") > 0:
        raise RuntimeError(f"{run_dir.name}: rejected skip-J switch leaked into HFB995 stack")
    return hfb995_markers


def validate_hfb995_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    hfb995_markers = validate_hfb995_common_audit(run_dir)
    hfb996_markers = count_in_solver_log(run_dir, "HFB996_CONSTRAINED_QP_MIRROR_SKIP")
    if hfb996_markers != 0:
        raise RuntimeError(f"{run_dir.name}: HFB996 mirror-skip marker present in HFB995-only stack")
    for label in HFB995_REQUIRED_FULL_QP_MIRROR_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: expected pre-HFB996 full-QP mirror label missing: {label}")

    mirror_counts = {
        label: count_audit_label(run_log, label)
        for label in HFB995_REQUIRED_FULL_QP_MIRROR_LABELS
    }
    print(
        f"{run_dir.name}: HFB995 audit ok "
        f"densit_markers={hfb995_markers} full_qp_mirror_counts={mirror_counts}"
    )


def validate_hfb996_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    hfb995_markers = validate_hfb995_common_audit(run_dir)
    hfb996_markers = count_in_solver_log(run_dir, "HFB996_CONSTRAINED_QP_MIRROR_SKIP")
    if hfb996_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB996 mirror-skip trace marker")
    for label in HFB996_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    for label in HFB996_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden full-QP mirror audit label still present: {label}")

    print(
        f"{run_dir.name}: HFB996 audit ok "
        f"densit_markers={hfb995_markers} mirror_skip_markers={hfb996_markers}"
    )


def validate_hfb1002_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1002 audit validation")

    hfb1002_markers = count_in_file_without_checker_env(run_log, "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
    hfb1001_markers = count_in_file_without_checker_env(run_log, "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP")
    if hfb1002_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1002 result-batch trace marker")
    if hfb1001_markers < hfb1002_markers:
        raise RuntimeError(
            f"{run_dir.name}: HFB1001 mirror-skip markers {hfb1001_markers} "
            f"less than HFB1002 result-batch markers {hfb1002_markers}"
        )

    for label in HFB1002_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    for label in HFB1002_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden fallback audit label still present: {label}")
    for marker in HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS:
        if count_in_solver_log(run_dir, marker) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden rejected-path marker present: {marker}")
    if count_in_file_without_checker_env(run_log, "HFBTHO_EXPECT_SKIP_ITER_J") > 0:
        raise RuntimeError(f"{run_dir.name}: rejected skip-J switch leaked into accepted HFB1002 stack")

    print(
        f"{run_dir.name}: HFB1002 audit ok "
        f"result_batch_markers={hfb1002_markers} qp_eval_skip_markers={hfb1001_markers}"
    )


def validate_hfb1005_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1005 audit validation")

    hfb1002_markers = count_in_file_without_checker_env(run_log, "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
    hfb1001_markers = count_in_file_without_checker_env(run_log, "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP")
    hfb1005_markers = count_in_file_without_checker_env(run_log, "HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR")
    if hfb1002_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1002 result-batch trace marker")
    if hfb1001_markers < hfb1002_markers:
        raise RuntimeError(
            f"{run_dir.name}: HFB1001 mirror-skip markers {hfb1001_markers} "
            f"less than HFB1002 result-batch markers {hfb1002_markers}"
        )
    if hfb1005_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1005 compact-density mirror trace marker")

    for label in HFB1005_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    if not any(count_audit_label(run_log, label) > 0 for label in HFB1005_REQUIRED_DENSITY_LABELS):
        labels = ", ".join(HFB1005_REQUIRED_DENSITY_LABELS)
        raise RuntimeError(f"{run_dir.name}: missing required compact density audit label; expected one of {labels}")
    for label in HFB1005_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden fallback audit label still present: {label}")
    for marker in HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS:
        if count_in_solver_log(run_dir, marker) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden rejected-path marker present: {marker}")
    if count_in_file_without_checker_env(run_log, "HFBTHO_EXPECT_SKIP_ITER_J") > 0:
        raise RuntimeError(f"{run_dir.name}: rejected skip-J switch leaked into HFB1005 stack")

    density_labels = {
        label: count_audit_label(run_log, label)
        for label in HFB1005_REQUIRED_DENSITY_LABELS
    }
    print(
        f"{run_dir.name}: HFB1005 audit ok "
        f"result_batch_markers={hfb1002_markers} compact_density_markers={hfb1005_markers} "
        f"density_labels={density_labels}"
    )


def validate_hfb1006_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1006 audit validation")

    hfb1002_markers = count_in_file_without_checker_env(run_log, "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
    hfb1001_markers = count_in_file_without_checker_env(run_log, "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP")
    hfb1005_markers = count_in_file_without_checker_env(run_log, "HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR")
    hfb1006_markers = count_in_file_without_checker_env(run_log, "HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET")
    if hfb1002_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1002 result-batch trace marker")
    if hfb1001_markers < hfb1002_markers:
        raise RuntimeError(
            f"{run_dir.name}: HFB1001 mirror-skip markers {hfb1001_markers} "
            f"less than HFB1002 result-batch markers {hfb1002_markers}"
        )
    if hfb1005_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1005 compact-density mirror trace marker")
    if hfb1006_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1006 density-kinetic packet trace marker")

    for label in HFB1006_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    for label in HFB1006_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden fallback audit label still present: {label}")
    for marker in HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS:
        if count_in_solver_log(run_dir, marker) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden rejected-path marker present: {marker}")
    if count_in_file_without_checker_env(run_log, "HFBTHO_EXPECT_SKIP_ITER_J") > 0:
        raise RuntimeError(f"{run_dir.name}: rejected skip-J switch leaked into HFB1006 stack")

    print(
        f"{run_dir.name}: HFB1006 audit ok "
        f"result_batch_markers={hfb1002_markers} compact_density_markers={hfb1005_markers} "
        f"kinetic_packet_markers={hfb1006_markers}"
    )


def validate_hfb1007_audit(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1007 audit validation")

    hfb1002_markers = count_in_file_without_checker_env(run_log, "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
    hfb1001_markers = count_in_file_without_checker_env(run_log, "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP")
    hfb1005_markers = count_in_file_without_checker_env(run_log, "HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR")
    hfb1006_markers = count_in_file_without_checker_env(run_log, "HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET")
    hfb1007_markers = count_in_file_without_checker_env(run_log, "HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET")
    if hfb1002_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1002 result-batch trace marker")
    if hfb1001_markers < hfb1002_markers:
        raise RuntimeError(
            f"{run_dir.name}: HFB1001 mirror-skip markers {hfb1001_markers} "
            f"less than HFB1002 result-batch markers {hfb1002_markers}"
        )
    if hfb1005_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1005 compact-density mirror trace marker")
    if hfb1006_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1006 density-kinetic packet trace marker")
    if hfb1007_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1007 finite-range/Jx packet trace marker")

    for label in HFB1007_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    for label in HFB1007_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden fallback audit label still present: {label}")
    for marker in HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS:
        if count_in_solver_log(run_dir, marker) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden rejected-path marker present: {marker}")
    if count_in_file_without_checker_env(run_log, "HFBTHO_EXPECT_SKIP_ITER_J") > 0:
        raise RuntimeError(f"{run_dir.name}: rejected skip-J switch leaked into HFB1007 stack")

    print(
        f"{run_dir.name}: HFB1007 audit ok "
        f"result_batch_markers={hfb1002_markers} compact_density_markers={hfb1005_markers} "
        f"kinetic_packet_markers={hfb1006_markers} finite_jx_markers={hfb1007_markers}"
    )


def validate_hfb1009_audit(run_dir: Path, *, allow_constrained_device_field: bool = False) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1009 audit validation")

    hfb1009_markers = count_in_file_without_checker_env(run_log, "HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP")
    hfb1007_markers = count_in_file_without_checker_env(run_log, "HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET")
    if hfb1009_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1009 initial-rkak bootstrap trace marker")
    if hfb1007_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1007 finite-range/Jx packet trace marker")

    for label in HFB1009_REQUIRED_AUDIT_LABELS:
        if count_audit_label(run_log, label) <= 0:
            raise RuntimeError(f"{run_dir.name}: missing required audit label {label}")
    for label in HFB1009_FORBIDDEN_AUDIT_LABELS:
        if count_audit_label(run_log, label) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden fallback audit label still present: {label}")
    for marker in HFB1002_FORBIDDEN_REJECTED_PATH_MARKERS:
        if allow_constrained_device_field:
            continue
        if count_in_solver_log(run_dir, marker) > 0:
            raise RuntimeError(f"{run_dir.name}: forbidden rejected-path marker present: {marker}")

    print(
        f"{run_dir.name}: HFB1009 audit ok "
        f"initial_bootstrap_markers={hfb1009_markers} finite_jx_markers={hfb1007_markers}"
    )


def validate_hfb1012_audit(run_dir: Path) -> None:
    validate_hfb1009_audit(run_dir)
    run_log = run_dir / "run.log"
    hfb1012_markers = count_in_solver_log(run_dir, "HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW")
    field_shadow_reports = count_in_solver_log(run_dir, "GOGNY_FIELD_SHADOW")
    rejected_hfb998 = count_in_solver_log(run_dir, "HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE")
    rejected_device_field = count_in_solver_log(run_dir, "device_constrained_local_field")
    if hfb1012_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1012 constrained local-field shadow marker")
    if field_shadow_reports <= 0:
        raise RuntimeError(f"{run_dir.name}: missing generic GOGNY_FIELD_SHADOW comparison reports")
    if rejected_hfb998 != 0 or rejected_device_field != 0:
        raise RuntimeError(
            f"{run_dir.name}: HFB1012 shadow leaked rejected field ownership "
            f"HFB998={rejected_hfb998} device_constrained_local_field={rejected_device_field}"
        )
    print(
        f"{run_dir.name}: HFB1012 audit ok "
        f"shadow_markers={hfb1012_markers} field_reports={field_shadow_reports}"
    )


def hfb1012_shadow_max_diffs(run_dir: Path) -> dict[str, float]:
    matches = list(HFB1012_SHADOW_RE.finditer(solver_log_text(run_dir)))
    if not matches:
        return {}
    return {
        name: max(float(match.group(name)) for match in matches)
        for name in ("vn", "vp", "vsn", "vsp")
    }


def validate_hfb1013_audit(run_dir: Path) -> None:
    validate_hfb1012_audit(run_dir)
    correction_markers = count_in_solver_log(run_dir, "HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW")
    if correction_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1013 constrained central correction shadow marker")
    diffs = hfb1012_shadow_max_diffs(run_dir)
    if not diffs:
        raise RuntimeError(f"{run_dir.name}: missing parseable HFB1012 field-shadow diffs")
    central_max = max(diffs["vn"], diffs["vp"])
    spin_max = max(diffs["vsn"], diffs["vsp"])
    if central_max > 5.0e-8:
        raise RuntimeError(
            f"{run_dir.name}: HFB1013 central correction did not close HFB1012 gap "
            f"central_max={central_max:.3e}"
        )
    if spin_max > 5.0e-10:
        raise RuntimeError(
            f"{run_dir.name}: HFB1013 perturbed spin fields spin_max={spin_max:.3e}"
        )
    print(
        f"{run_dir.name}: HFB1013 audit ok "
        f"correction_markers={correction_markers} central_max={central_max:.3e} spin_max={spin_max:.3e}"
    )


def validate_hfb1014_audit(run_dir: Path) -> None:
    validate_hfb1009_audit(run_dir, allow_constrained_device_field=True)
    run_log = run_dir / "run.log"
    hfb1014_markers = count_in_solver_log(run_dir, "HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR")
    hfb998_markers = count_in_solver_log(run_dir, "HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE")
    device_field_markers = count_in_solver_log(run_dir, "device_constrained_local_field")
    hfb1012_markers = count_in_solver_log(run_dir, "HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW")
    hfb1013_markers = count_in_solver_log(run_dir, "HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW")
    field_shadow_reports = count_in_solver_log(run_dir, "GOGNY_FIELD_SHADOW")
    unsafe_switch = count_in_file_without_checker_env(
        run_log, "HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK"
    )
    if hfb1014_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1014 repaired owner marker")
    if hfb998_markers <= 0 or device_field_markers <= 0:
        raise RuntimeError(
            f"{run_dir.name}: HFB1014 did not activate constrained device ownership "
            f"HFB998={hfb998_markers} device_field={device_field_markers}"
        )
    if unsafe_switch != 0:
        raise RuntimeError(f"{run_dir.name}: unsafe HFB998 override leaked into HFB1014 stack")
    if hfb1012_markers != 0 or hfb1013_markers != 0 or field_shadow_reports != 0:
        raise RuntimeError(
            f"{run_dir.name}: HFB1014 owner repair unexpectedly ran shadow diagnostics "
            f"HFB1012={hfb1012_markers} HFB1013={hfb1013_markers} field_shadow={field_shadow_reports}"
        )
    solver_text = solver_log_text(run_dir)
    if "field_runtime=T" not in solver_text and "field_runtime= T" not in solver_text:
        raise RuntimeError(f"{run_dir.name}: HFB1014 marker did not report device field runtime")

    print(
        f"{run_dir.name}: HFB1014 audit ok "
        f"repair_markers={hfb1014_markers} hfb998_markers={hfb998_markers} "
        f"device_field_markers={device_field_markers}"
    )


def validate_hfb1015_audit(run_dir: Path) -> None:
    validate_hfb1014_audit(run_dir)
    run_log = run_dir / "run.log"
    hfb1015_markers = count_in_solver_log(run_dir, "HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE")
    vector_uploads = count_audit_label(run_log, "field.constrained_central_correction_shadow")
    device_corrections = count_audit_label(run_log, "field.constrained_quadrupole_correction_device")
    if hfb1015_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1015 constrained quadrupole correction marker")
    if vector_uploads != 0:
        raise RuntimeError(
            f"{run_dir.name}: HFB1015 still uploaded correction vectors count={vector_uploads}"
        )
    if device_corrections <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1015 device correction audit label")

    print(
        f"{run_dir.name}: HFB1015 audit ok "
        f"quadrupole_markers={hfb1015_markers} device_corrections={device_corrections}"
    )


def validate_hfb1016_audit(run_dir: Path) -> None:
    validate_hfb1015_audit(run_dir)
    hfb1007_markers = count_in_solver_log(run_dir, "HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET")
    hfb1016_markers = count_in_solver_log(run_dir, "HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR")
    if hfb1016_markers <= 0:
        raise RuntimeError(f"{run_dir.name}: missing HFB1016 finite-range/Jx CSR marker")
    if hfb1016_markers != hfb1007_markers:
        raise RuntimeError(
            f"{run_dir.name}: not all finite-range/Jx packets used CSR "
            f"HFB1016={hfb1016_markers} HFB1007={hfb1007_markers}"
        )

    print(
        f"{run_dir.name}: HFB1016 audit ok "
        f"csr_markers={hfb1016_markers} finite_jx_markers={hfb1007_markers}"
    )


def validate_hfb1025_recovery_injection(run_dir: Path) -> None:
    run_log = run_dir / "run.log"
    if not run_log.exists():
        raise RuntimeError(f"{run_dir.name}: missing run.log for HFB1025 recovery validation")

    lines = file_text_without_checker_env(run_log).splitlines()

    def positions(token: str) -> list[int]:
        return [index for index, line in enumerate(lines) if token in line]

    def unique_position(token: str, description: str) -> int:
        found = positions(token)
        if len(found) != 1:
            raise RuntimeError(
                f"{run_dir.name}: expected exactly one {description}; found {len(found)}"
            )
        return found[0]

    inject_pos = unique_position(
        "[HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT]", "HFB1025 injection marker"
    )
    injection_line = lines[inject_pos]
    for field in (
        "stage=post_density_epoch_invalidation",
        "rvru_n=T",
        "rvru_p=T",
        "re_n=T",
        "re_p=T",
    ):
        if field not in injection_line:
            raise RuntimeError(f"{run_dir.name}: HFB1025 marker missing contract field {field}")

    for marker in (
        "HFB996_CONSTRAINED_QP_MIRROR_SKIP",
        "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP",
    ):
        for species in (1, 2):
            matching = [
                index
                for index, line in enumerate(lines)
                if marker in line and f"it={species}" in line
            ]
            if not matching or min(matching) >= inject_pos:
                raise RuntimeError(
                    f"{run_dir.name}: missing pre-injection {marker} evidence for it={species}"
                )

    fallback_pos = unique_position("[GPU_DENSIT_FALLBACK]", "GPU density fallback marker")
    rvru_recovery_pos = unique_position(
        "[HFB996_CONSTRAINED_QP_MIRROR_RECOVERY] consumer=cpu_densit_fallback",
        "HFB996 CPU-densit recovery marker",
    )
    eval_recovery_pos = unique_position(
        "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY] consumer=cpu_getLagrange",
        "HFB1001 CPU-Lagrange recovery marker",
    )
    if not inject_pos < fallback_pos < rvru_recovery_pos < eval_recovery_pos:
        raise RuntimeError(f"{run_dir.name}: HFB1025 recovery markers are out of order")

    recovery_positions: dict[str, int] = {}
    for label in HFB1025_RECOVERY_AUDIT_LABELS:
        audit_pos = unique_position(
            f"[GPU_AUDIT] D2H {label} ", f"recovery audit label {label}"
        )
        recovery_positions[label] = audit_pos
    if any(
        not fallback_pos < recovery_positions[label] < rvru_recovery_pos
        for label in HFB1025_RECOVERY_AUDIT_LABELS[:4]
    ):
        raise RuntimeError(f"{run_dir.name}: RV/RU recovery audit occurred outside CPU-densit recovery")
    if any(
        not rvru_recovery_pos < recovery_positions[label] < eval_recovery_pos
        for label in HFB1025_RECOVERY_AUDIT_LABELS[4:]
    ):
        raise RuntimeError(f"{run_dir.name}: RE recovery audit occurred outside CPU-Lagrange recovery")

    for label in HFB1025_POST_RECOVERY_MIRROR_LABELS:
        later = positions(f"[GPU_AUDIT] D2H {label} ")
        if not any(index > eval_recovery_pos for index in later):
            raise RuntimeError(
                f"{run_dir.name}: no ordinary post-recovery HFB992 mirror publication for {label}"
            )

    pre_injection_residency = [
        line
        for index, line in enumerate(lines)
        if index < inject_pos and line.startswith("[GOGNY_RESIDENCY]") and "gamdel_iter=" in line
    ]
    post_injection_residency = [
        line
        for index, line in enumerate(lines)
        if index > eval_recovery_pos and line.startswith("[GOGNY_RESIDENCY]") and "gamdel_iter=" in line
    ]
    post_injection_state = [
        line
        for index, line in enumerate(lines)
        if index > eval_recovery_pos
        and line.startswith("[GOGNY_RESIDENCY]")
        and "gamdel_iter=" not in line
        and re.search(r"\biter=\d+", line)
    ]
    if not any("field_path=device" in line and "broyden=gpu" in line for line in pre_injection_residency):
        raise RuntimeError(f"{run_dir.name}: HFB1025 had no pre-injection device ownership evidence")
    if not any("field_path=device" in line and "broyden=gpu" in line for line in post_injection_residency):
        raise RuntimeError(
            f"{run_dir.name}: HFB1025 did not preserve the independent device field/Broyden owner"
        )
    if any("field_path=host" in line for line in post_injection_residency):
        raise RuntimeError(f"{run_dir.name}: HFB1025 unexpectedly disabled the device field owner")
    if not post_injection_state or any("density=host" not in line for line in post_injection_state):
        raise RuntimeError(
            f"{run_dir.name}: HFB1025 did not latch density ownership to the CPU after recovery"
        )
    for marker in (
        "HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE",
        "HFB996_CONSTRAINED_QP_MIRROR_SKIP",
        "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP",
    ):
        if any(index > inject_pos and marker in line for index, line in enumerate(lines)):
            raise RuntimeError(
                f"{run_dir.name}: HFB1025 re-entered disabled post-recovery owner {marker}"
            )

    forbidden = (
        "HFB996_CONSTRAINED_QP_MIRROR_RECOVERY_FAILED",
        "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY_GUARD",
        "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY_FAILED",
        "[GPU_ERROR]",
        "CUDA Error",
        "Error Stop",
        "STOP:",
    )
    text = "\n".join(lines)
    for marker in forbidden:
        if marker in text:
            raise RuntimeError(f"{run_dir.name}: forbidden HFB1025 failure marker present: {marker}")
    if "HFBTHO_SOLVER ended without errors" not in combined_log(run_dir):
        raise RuntimeError(f"{run_dir.name}: HFB1025 recovery run did not complete cleanly")

    print(
        f"{run_dir.name}: HFB1025 recovery injection ok "
        f"recovery_audits={len(HFB1025_RECOVERY_AUDIT_LABELS)}"
    )


def validate_hfb1026_audit(candidate_run: Path, source_default_control: Path) -> None:
    """Validate the narrow CPU-hfbdiag/GPU-densit ownership and transfer contract."""

    candidate_log = candidate_run / "run.log"
    control_log = source_default_control / "run.log"
    if not candidate_log.exists():
        raise RuntimeError(f"{candidate_run.name}: missing run.log for HFB1026 validation")
    if not control_log.exists():
        raise RuntimeError(
            f"{source_default_control.name}: missing source-default run.log for HFB1026 transfer control"
        )

    candidate_text = file_text_without_checker_env(candidate_log)
    candidate_lines = candidate_text.splitlines()
    marker_lines = [line for line in candidate_lines if f"[{HFB1026_MARKER}]" in line]
    if not marker_lines:
        raise RuntimeError(f"{candidate_run.name}: missing positive HFB1026 ownership marker")

    marker_iterations: list[int] = []
    for line in marker_lines:
        parsed_fields: dict[str, int] = {}
        for field in ("iter", "epoch", "mirror_mode"):
            values = re.findall(rf"\b{field}\s*=\s*(\d+)\b", line)
            if len(values) != 1:
                raise RuntimeError(
                    f"{candidate_run.name}: HFB1026 marker has invalid {field} field: {line}"
                )
            parsed_fields[field] = int(values[0])
        if parsed_fields["iter"] != parsed_fields["epoch"]:
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 marker iter/epoch mismatch: {line}"
            )
        if parsed_fields["iter"] < 2:
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 activated before iteration 2: {line}"
            )
        if parsed_fields["mirror_mode"] != 1:
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 did not request the full density mirror: {line}"
            )
        marker_iterations.append(parsed_fields["iter"])

    if "GPU_DENSIT_FALLBACK" in solver_log_text(candidate_run):
        raise RuntimeError(f"{candidate_run.name}: GPU density fallback occurred under HFB1026")
    error_match = ERROR_RE.search(solver_log_text(candidate_run))
    if error_match:
        raise RuntimeError(
            f"{candidate_run.name}: HFB1026 log contains failure marker {error_match.group(0)!r}"
        )

    observed_markers = set(constrained_optin_markers(candidate_run))
    allowed_markers = {HFB1026_MARKER, *Q40_ALLOWED_INACTIVE_GATE_MARKERS}
    leaked_markers = sorted(observed_markers - allowed_markers)
    if leaked_markers:
        raise RuntimeError(
            f"{candidate_run.name}: HFB1026 activated old constrained-stack/recovery marker(s): "
            f"{', '.join(leaked_markers)}"
        )
    solver_lines = solver_log_text(candidate_run).splitlines()
    for gate_marker in Q40_ALLOWED_INACTIVE_GATE_MARKERS:
        for line in solver_lines:
            if f"[{gate_marker}]" not in line:
                continue
            active_values = Q40_GATE_ACTIVE_RE.findall(line)
            if not active_values or any(value.upper() != "F" for value in active_values):
                raise RuntimeError(
                    f"{candidate_run.name}: HFB1026 observed positive or malformed old gate marker: {line}"
                )

    forbidden_audit_prefixes = (
        "hfb992.",
        "hfb994.",
        "hfb996.",
        "hfb1000.",
        "hfb1001.",
        "hfb1002.",
    )
    for line in candidate_lines:
        parts = line.split()
        if len(parts) >= 3 and parts[0] == "[GPU_AUDIT]" and parts[2].startswith(forbidden_audit_prefixes):
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 emitted old constrained-stack/recovery audit: {parts[2]}"
            )

    density_count, density_bytes = audit_transfer_totals(
        candidate_log, "D2H", HFB1026_FULL_DENSITY_AUDIT_LABEL
    )
    if density_count != len(marker_lines):
        raise RuntimeError(
            f"{candidate_run.name}: HFB1026 full-density mirror count {density_count} "
            f"does not equal marker count {len(marker_lines)}"
        )
    if density_bytes <= 0:
        raise RuntimeError(f"{candidate_run.name}: HFB1026 full-density mirror moved no bytes")

    for label in HFB1026_FORBIDDEN_DENSIT_FALLBACK_LABELS:
        if count_audit_label(candidate_log, label) > 0:
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 redundantly uploaded QP data through {label}"
            )

    qp_totals: dict[str, tuple[int, int]] = {}
    for label in HFB1026_QP_AUDIT_LABELS:
        control_total = audit_transfer_totals(control_log, "H2D", label)
        candidate_total = audit_transfer_totals(candidate_log, "H2D", label)
        if control_total[0] <= 0 or control_total[1] <= 0:
            raise RuntimeError(
                f"{source_default_control.name}: source-default control has no audited {label} publication"
            )
        if candidate_total != control_total:
            raise RuntimeError(
                f"{candidate_run.name}: HFB1026 changed {label} H2D count/bytes "
                f"control={control_total} candidate={candidate_total}"
            )
        qp_totals[label] = candidate_total

    print(
        f"{candidate_run.name}: HFB1026 audit ok markers={len(marker_lines)} "
        f"iterations={min(marker_iterations)}..{max(marker_iterations)} "
        f"full_density_d2h=({density_count}, {density_bytes}) hfbdiag_h2d={qp_totals}"
    )


def gogny_residency_lines(run_dir: Path) -> list[str]:
    return [
        line
        for line in solver_log_text(run_dir).splitlines()
        if line.startswith("[GOGNY_RESIDENCY]") and "gamdel_iter=" in line
    ]


def gogny_boundary_lines(run_dir: Path) -> list[str]:
    return [
        line
        for line in solver_log_text(run_dir).splitlines()
        if line.startswith("[GOGNY_BOUNDARY]") and "gamdel_iter=" in line
    ]


def validate_source_default_constrained_gpu_field(
    run_dir: Path,
    *,
    allow_optin_stack: bool = False,
) -> None:
    residency = gogny_residency_lines(run_dir)
    steady_residency = [
        line
        for line in residency
        if re.search(r"\bgamdel_iter=0(?:\s|$)", line) is None
    ]
    device_field_rows = [line for line in steady_residency if "field_path=device" in line]
    device_broyden_rows = [line for line in steady_residency if "broyden=gpu" in line]
    host_field_rows = [line for line in steady_residency if "field_path=host" in line]
    boundary = gogny_boundary_lines(run_dir)
    steady_boundary = [
        line
        for line in boundary
        if re.search(r"\bgamdel_iter=0(?:\s|$)", line) is None
    ]
    if not device_field_rows:
        raise RuntimeError(
            f"{run_dir.name}: constrained source-default run never reported field_path=device"
        )
    if host_field_rows:
        raise RuntimeError(
            f"{run_dir.name}: constrained source-default returned to field_path=host "
            f"after initialization count={len(host_field_rows)}"
        )
    if not device_broyden_rows:
        raise RuntimeError(
            f"{run_dir.name}: constrained source-default run never reported broyden=gpu"
        )
    if not steady_boundary:
        raise RuntimeError(f"{run_dir.name}: constrained source-default emitted no steady boundary evidence")
    if any("fields_device=T" not in line for line in steady_boundary):
        raise RuntimeError(
            f"{run_dir.name}: constrained source-default boundary lost fields_device=T"
        )
    if not allow_optin_stack:
        leaked = constrained_optin_markers(run_dir)
        if leaked:
            raise RuntimeError(
                f"{run_dir.name}: source-default run leaked default-off constrained-stack markers: "
                f"{', '.join(leaked)}"
            )
    print(
        f"{run_dir.name}: constrained source-default ownership ok "
        f"device_field_rows={len(device_field_rows)} device_broyden_rows={len(device_broyden_rows)}"
    )


def validate_constrained_optout_fallback(run_dir: Path) -> None:
    residency = gogny_residency_lines(run_dir)
    boundary = gogny_boundary_lines(run_dir)
    if not residency:
        raise RuntimeError(f"{run_dir.name}: constrained opt-out emitted no residency evidence")
    if any("field_path=device" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: constrained opt-out still reported field_path=device")
    if any("broyden=gpu" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: constrained opt-out still reported broyden=gpu")
    if not any("field_path=host" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: constrained opt-out never reported field_path=host")
    if not boundary:
        raise RuntimeError(f"{run_dir.name}: constrained opt-out emitted no boundary evidence")
    if any("fields_device=F" not in line for line in boundary):
        raise RuntimeError(f"{run_dir.name}: constrained opt-out boundary reported device fields")
    leaked_profiles = [
        marker
        for marker in CONSTRAINED_OPTOUT_FORBIDDEN_PROFILE_MARKERS
        if count_in_solver_log(run_dir, marker) > 0
    ]
    if leaked_profiles:
        raise RuntimeError(
            f"{run_dir.name}: constrained opt-out still launched profiled Gogny GPU work: "
            f"{', '.join(leaked_profiles)}"
        )

    leaked = constrained_optin_markers(run_dir)
    if leaked:
        raise RuntimeError(
            f"{run_dir.name}: constrained opt-out leaked device-stack markers: {', '.join(leaked)}"
        )

    print(
        f"{run_dir.name}: constrained opt-out ownership ok "
        f"host_residency_rows={sum('field_path=host' in line for line in residency)}"
    )


def validate_q40_lambda_boundary_fallback(
    run_dir: Path,
    *,
    require_hfb992_gate_diagnostics: bool = False,
) -> None:
    """Require the unsupported lambda=4 constrained path to remain CPU-owned."""

    residency = gogny_residency_lines(run_dir)
    boundary = gogny_boundary_lines(run_dir)
    if not residency:
        raise RuntimeError(f"{run_dir.name}: Q40 boundary emitted no residency evidence")
    if any("field_path=device" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: Q40 boundary activated a device Gogny field")
    if not any("field_path=host" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: Q40 boundary never reported a host Gogny field")
    if any("broyden=gpu" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: Q40 boundary activated GPU Broyden")
    if not any("broyden=cpu" in line for line in residency):
        raise RuntimeError(f"{run_dir.name}: Q40 boundary never reported CPU Broyden")
    if not boundary:
        raise RuntimeError(f"{run_dir.name}: Q40 boundary emitted no ownership boundary evidence")
    if any("fields_device=F" not in line for line in boundary):
        raise RuntimeError(f"{run_dir.name}: Q40 boundary reported device-authoritative fields")

    leaked_profiles = [
        marker
        for marker in CONSTRAINED_OPTOUT_FORBIDDEN_PROFILE_MARKERS
        if count_in_solver_log(run_dir, marker) > 0
    ]
    if leaked_profiles:
        raise RuntimeError(
            f"{run_dir.name}: Q40 boundary launched profiled Gogny GPU work: "
            f"{', '.join(leaked_profiles)}"
        )

    observed_markers = set(constrained_optin_markers(run_dir))
    allowed_gates = set(Q40_ALLOWED_INACTIVE_GATE_MARKERS)
    positive_markers = sorted(observed_markers - allowed_gates)
    if positive_markers:
        raise RuntimeError(
            f"{run_dir.name}: Q40 boundary activated constrained owner marker(s): "
            f"{', '.join(positive_markers)}"
        )

    log_lines = solver_log_text(run_dir).splitlines()
    for marker in Q40_ALLOWED_INACTIVE_GATE_MARKERS:
        gate_lines = [line for line in log_lines if f"[{marker}]" in line]
        if require_hfb992_gate_diagnostics and not gate_lines:
            raise RuntimeError(
                f"{run_dir.name}: Q40 full-stack boundary emitted no {marker} diagnostic"
            )
        for line in gate_lines:
            active_values = Q40_GATE_ACTIVE_RE.findall(line)
            if not active_values:
                raise RuntimeError(
                    f"{run_dir.name}: Q40 {marker} diagnostic omitted active=F"
                )
            if any(active.upper() != "F" for active in active_values):
                raise RuntimeError(
                    f"{run_dir.name}: Q40 {marker} diagnostic reported active=T"
                )

    print(
        f"{run_dir.name}: Q40 lambda boundary fallback ok "
        f"host_field_rows={sum('field_path=host' in line for line in residency)} "
        f"cpu_broyden_rows={sum('broyden=cpu' in line for line in residency)}"
    )


def verify_executable_pair(
    cpu_exe: Path,
    gpu_exe: Path,
) -> tuple[dict[str, str], dict[str, str]]:
    """Verify canonical manifests and the non-GPU build semantics once per suite."""
    cpu_provenance = gogny_truth_set.inspect_executable_build_provenance(
        cpu_exe, "cpu-gogny"
    )
    gpu_provenance = gogny_truth_set.inspect_executable_build_provenance(
        gpu_exe, "gpu-audit"
    )
    compatible, reason = gogny_truth_set.validation_semantic_build_configs_compatible(
        cpu_provenance, [gpu_provenance]
    )
    if not compatible:
        raise RuntimeError(
            "[HFBTHO_BUILD_PROVENANCE_REJECTED] constrained CPU/GPU executables "
            f"are not validation peers: {reason}"
        )
    print(
        "constrained CPU/GPU build provenance verified: "
        f"cpu_sha256={cpu_provenance['manifest_binary_sha256']} "
        f"gpu_sha256={gpu_provenance['manifest_binary_sha256']} {reason}"
    )
    return cpu_provenance, gpu_provenance


def run_case(
    label: str,
    exe: Path,
    output_root: Path,
    env_delta: dict[str, str],
    timeout_sec: int,
    *,
    namelist_path: Path = DEFAULT_NAMELIST,
    expected_sha256: str = "",
) -> Path:
    # subprocess changes into the isolated run directory below.  Resolve the
    # executable first so a caller-supplied repository-relative path keeps the
    # same meaning after that directory change.
    exe = exe.expanduser().resolve()
    namelist_path = namelist_path.expanduser().resolve()
    if not namelist_path.is_file():
        raise RuntimeError(f"{label}: missing namelist: {namelist_path}")
    run_dir = (output_root / label).expanduser().resolve()
    if run_dir.exists():
        shutil.rmtree(run_dir)
    run_dir.mkdir(parents=True)
    executed_snapshot = run_dir / "hfbtho_executable.snapshot"
    snapshot_temporary = executed_snapshot.with_name(
        f".{executed_snapshot.name}.tmp.{os.getpid()}"
    )
    try:
        shutil.copy2(exe, snapshot_temporary)
        os.replace(snapshot_temporary, executed_snapshot)
    except OSError:
        snapshot_temporary.unlink(missing_ok=True)
        raise
    executed_sha256 = gogny_truth_set.file_sha256(executed_snapshot)
    if expected_sha256 and executed_sha256 != expected_sha256:
        raise RuntimeError(
            "[HFBTHO_BUILD_PROVENANCE_REJECTED] executable changed while creating "
            f"immutable run snapshot: expected={expected_sha256} "
            f"actual={executed_sha256}"
        )
    shutil.copy2(namelist_path, run_dir / "hfbtho_NAMELIST.dat")

    env = checker_environment(env_delta)

    with (run_dir / "run.log").open("w") as stdout, (run_dir / "stderr.log").open("w") as stderr:
        stdout.write(
            f"[CHECKER_BUILD] source={exe} snapshot={executed_snapshot} "
            f"sha256={executed_sha256}\n"
        )
        stdout.write(f"[CHECKER_INPUT] namelist={namelist_path}\n")
        for key in sorted(key for key in env if key.startswith("HFBTHO_")):
            stdout.write(f"[CHECKER_ENV] {key}={env[key]}\n")
        stdout.flush()
        try:
            completed = subprocess.run(
                [str(executed_snapshot)],
                cwd=run_dir,
                env=env,
                stdout=stdout,
                stderr=stderr,
                text=True,
                timeout=timeout_sec,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError(f"{label}: timed out after {timeout_sec}s") from exc

    text = combined_log(run_dir)
    if completed.returncode != 0:
        raise RuntimeError(f"{label}: executable exited with status {completed.returncode}")
    if "HFBTHO_SOLVER ended without errors" not in text:
        raise RuntimeError(f"{label}: solver did not report clean completion")
    match = ERROR_RE.search(text)
    if match:
        raise RuntimeError(f"{label}: found error marker {match.group(0)!r}")
    profile_required_labels = {
        "default_gpu_field",
        "accepted_hfb1002_stack",
        "hfb995_constrained_densit_gpu_bridge_stack",
        "hfb996_constrained_qp_mirror_skip_stack",
        "hfb1005_constrained_local_density_mirror_stack",
        "hfb1006_constrained_density_kinetic_packet_stack",
        "hfb1007_constrained_finite_range_jx_packet_stack",
        "hfb1009_constrained_initial_rkak_bootstrap_stack",
        "hfb1014_constrained_local_field_owner_repair_stack",
        "hfb1015_constrained_quadrupole_correction_device_stack",
        "hfb1016_constrained_finite_range_jx_csr_stack",
        "hfb1025_constrained_densit_recovery_inject_stack",
        "accepted_hfb1002_recovery_control",
        "hfb1026_source_default_gpu_control",
        "hfb1026_constrained_cpu_hfbdiag_densit_gpu_candidate",
    }
    if label in profile_required_labels and "[GPU_PROFILE] hfb314_gogny_kernel_enqueue_wall" not in text:
        raise RuntimeError(f"{label}: missing Gogny GPU kernel timing marker; constrained field may have fallen back")
    energy = final_energy(run_dir / "thoout.dat") or final_energy(run_dir / "hfbtho.out")
    print(f"{label}: ok energy={energy} dir={run_dir}")
    return run_dir


def compare(
    label: str,
    baseline_label: str,
    baseline: Path,
    candidate_label: str,
    candidate: Path,
    tolerance: float,
    *,
    require_rows: bool = False,
    allow_near_threshold_tail: bool = False,
) -> None:
    cmd = [
        sys.executable,
        str(COMPARE),
        "--run",
        f"{baseline_label}={baseline / 'thoout.dat'}",
        "--run",
        f"{candidate_label}={candidate / 'thoout.dat'}",
    ]
    completed = subprocess.run(cmd, cwd=ROOT, text=True, capture_output=True, check=False)
    if completed.returncode != 0:
        raise RuntimeError(f"{label}: compare failed\n{completed.stdout}\n{completed.stderr}")
    print(completed.stdout.rstrip())
    matches = OVERALL_RE.findall(completed.stdout)
    if not matches:
        raise RuntimeError(f"{label}: missing overall observable diff")
    diff = float(matches[-1])
    if diff > tolerance:
        raise RuntimeError(f"{label}: overall observable diff {diff:.3e} exceeds {tolerance:.3e}")
    print(f"{label}: diff={diff:.3e} <= {tolerance:.3e}")
    if not require_rows:
        return

    row_status, row_reason = gogny_truth_set.direct_output_rows_status(
        baseline / "thoout.dat", candidate / "thoout.dat"
    )
    if row_status == "0":
        print(f"{label}: normalized iteration rows exact ({row_reason})")
        return
    if (
        allow_near_threshold_tail
        and row_status == gogny_truth_set.NEAR_THRESHOLD_ROW_STATUS
    ):
        print(f"{label}: explicitly accepted {row_status} ({row_reason})")
        return
    opt_in = (
        " (rerun with --allow-near-threshold-tail-rows only after reviewing the tail)"
        if row_status == gogny_truth_set.NEAR_THRESHOLD_ROW_STATUS
        else ""
    )
    raise RuntimeError(
        f"{label}: normalized iteration rows are not exact: "
        f"status={row_status} reason={row_reason}{opt_in}"
    )


def run_q40_lambda_boundary_suite(
    *,
    cpu_exe: Path,
    gpu_exe: Path,
    output_root: Path,
    timeout_sec: int,
    tolerance: float,
    cpu_sha256: str,
    gpu_sha256: str,
) -> int:
    """Run the unsupported lambda=4 constraint against both GPU entry points."""

    cpu_label = "q40_fresh_cpu_oracle"
    default_label = "q40_source_default_gpu_fallback"
    forced_label = "q40_forced_hfb1016_gpu_fallback"
    cpu_run = run_case(
        cpu_label,
        cpu_exe,
        output_root,
        {},
        timeout_sec,
        namelist_path=Q40_BOUNDARY_NAMELIST,
        expected_sha256=cpu_sha256,
    )
    default_run = run_case(
        default_label,
        gpu_exe,
        output_root,
        {},
        timeout_sec,
        namelist_path=Q40_BOUNDARY_NAMELIST,
        expected_sha256=gpu_sha256,
    )
    forced_run = run_case(
        forced_label,
        gpu_exe,
        output_root,
        q40_forced_hfb1016_env(),
        timeout_sec,
        namelist_path=Q40_BOUNDARY_NAMELIST,
        expected_sha256=gpu_sha256,
    )

    validate_q40_lambda_boundary_fallback(default_run)
    validate_q40_lambda_boundary_fallback(
        forced_run,
        require_hfb992_gate_diagnostics=True,
    )
    compare(
        "q40_default_vs_fresh_cpu",
        cpu_label,
        cpu_run,
        default_label,
        default_run,
        tolerance,
        require_rows=True,
    )
    compare(
        "q40_forced_hfb1016_vs_fresh_cpu",
        cpu_label,
        cpu_run,
        forced_label,
        forced_run,
        tolerance,
        require_rows=True,
    )
    compare(
        "q40_forced_hfb1016_vs_default",
        default_label,
        default_run,
        forced_label,
        forced_run,
        tolerance,
        require_rows=True,
    )
    print(f"Q40 constrained lambda boundary check passed: {output_root}")
    return 0


def run_hfb1026_constrained_cpu_hfbdiag_densit_gpu_suite(
    *,
    cpu_exe: Path,
    gpu_exe: Path,
    output_root: Path,
    timeout_sec: int,
    tolerance: float,
    cpu_sha256: str,
    gpu_sha256: str,
) -> int:
    """Run fresh CPU, source-default GPU, and the isolated HFB1026 candidate."""

    cpu_label = "hfb1026_fresh_cpu_oracle"
    control_label = "hfb1026_source_default_gpu_control"
    candidate_label = "hfb1026_constrained_cpu_hfbdiag_densit_gpu_candidate"
    cpu_run = run_case(
        cpu_label,
        cpu_exe,
        output_root,
        {},
        timeout_sec,
        expected_sha256=cpu_sha256,
    )
    control_run = run_case(
        control_label,
        gpu_exe,
        output_root,
        hfb1026_source_default_control_env(),
        timeout_sec,
        expected_sha256=gpu_sha256,
    )
    candidate_run = run_case(
        candidate_label,
        gpu_exe,
        output_root,
        hfb1026_constrained_cpu_hfbdiag_densit_gpu_env(),
        timeout_sec,
        expected_sha256=gpu_sha256,
    )

    validate_source_default_constrained_gpu_field(control_run)
    validate_source_default_constrained_gpu_field(candidate_run, allow_optin_stack=True)
    validate_hfb1026_audit(candidate_run, control_run)
    compare(
        "hfb1026_control_vs_fresh_cpu",
        cpu_label,
        cpu_run,
        control_label,
        control_run,
        tolerance,
        require_rows=True,
    )
    compare(
        "hfb1026_candidate_vs_fresh_cpu",
        cpu_label,
        cpu_run,
        candidate_label,
        candidate_run,
        tolerance,
        require_rows=True,
    )
    compare(
        "hfb1026_candidate_vs_source_default_control",
        control_label,
        control_run,
        candidate_label,
        candidate_run,
        tolerance,
        require_rows=True,
    )
    print(f"HFB1026 constrained CPU-hfbdiag/GPU-density check passed: {output_root}")
    return 0


def main() -> int:
    args = parse_args()
    stack_flags = (
        args.accepted_hfb1002_stack,
        args.hfb995_constrained_densit_gpu_bridge_stack,
        args.hfb996_constrained_qp_mirror_skip_stack,
        args.hfb1005_constrained_local_density_mirror_stack,
        args.hfb1006_constrained_density_kinetic_packet_stack,
        args.hfb1007_constrained_finite_range_jx_packet_stack,
        args.hfb1009_constrained_initial_rkak_bootstrap_stack,
        args.hfb1012_constrained_local_field_shadow_stack,
        args.hfb1013_constrained_central_field_correction_shadow_stack,
        args.hfb1014_constrained_local_field_owner_repair_stack,
        args.hfb1015_constrained_quadrupole_correction_device_stack,
        args.hfb1016_constrained_finite_range_jx_csr_stack,
        args.hfb1025_constrained_densit_recovery_inject_stack,
        args.q40_lambda_boundary,
        args.hfb1026_constrained_cpu_hfbdiag_densit_gpu,
    )
    if sum(1 for enabled in stack_flags if enabled) > 1:
        raise SystemExit(
            "choose only one stack flag: --accepted-hfb1002-stack, "
            "--hfb995-constrained-densit-gpu-bridge-stack, or "
            "--hfb996-constrained-qp-mirror-skip-stack, or "
            "--hfb1005-constrained-local-density-mirror-stack, or "
            "--hfb1006-constrained-density-kinetic-packet-stack, or "
            "--hfb1007-constrained-finite-range-jx-packet-stack, or "
            "--hfb1009-constrained-initial-rkak-bootstrap-stack, or "
            "--hfb1012-constrained-local-field-shadow-stack, or "
            "--hfb1013-constrained-central-field-correction-shadow-stack, or "
            "--hfb1014-constrained-local-field-owner-repair-stack, or "
            "--hfb1015-constrained-quadrupole-correction-device-stack, or "
            "--hfb1016-constrained-finite-range-jx-csr-stack, or "
            "--hfb1025-constrained-densit-recovery-inject-stack, or "
            "--q40-lambda-boundary, or "
            "--hfb1026-constrained-cpu-hfbdiag-densit-gpu"
        )
    cpu_exe = args.cpu_exe.expanduser().resolve()
    gpu_exe = args.gpu_exe.expanduser().resolve()
    if not cpu_exe.exists():
        raise SystemExit(f"missing CPU executable: {cpu_exe}")
    if not gpu_exe.exists():
        raise SystemExit(f"missing GPU executable: {gpu_exe}")
    cpu_provenance, gpu_provenance = verify_executable_pair(cpu_exe, gpu_exe)
    if not args.keep_existing and args.output_root.exists():
        shutil.rmtree(args.output_root)
    args.output_root.mkdir(parents=True, exist_ok=True)

    if args.q40_lambda_boundary:
        return run_q40_lambda_boundary_suite(
            cpu_exe=cpu_exe,
            gpu_exe=gpu_exe,
            output_root=args.output_root,
            timeout_sec=args.timeout_sec,
            tolerance=args.tolerance,
            cpu_sha256=cpu_provenance["manifest_binary_sha256"],
            gpu_sha256=gpu_provenance["manifest_binary_sha256"],
        )

    if args.hfb1026_constrained_cpu_hfbdiag_densit_gpu:
        return run_hfb1026_constrained_cpu_hfbdiag_densit_gpu_suite(
            cpu_exe=cpu_exe,
            gpu_exe=gpu_exe,
            output_root=args.output_root,
            timeout_sec=args.timeout_sec,
            tolerance=args.tolerance,
            cpu_sha256=cpu_provenance["manifest_binary_sha256"],
            gpu_sha256=gpu_provenance["manifest_binary_sha256"],
        )

    if args.hfb1025_constrained_densit_recovery_inject_stack:
        stack_env = hfb1025_constrained_densit_recovery_inject_env()
        default_label = "hfb1025_constrained_densit_recovery_inject_stack"
    elif args.hfb1016_constrained_finite_range_jx_csr_stack:
        stack_env = hfb1016_constrained_finite_range_jx_csr_env()
        default_label = "hfb1016_constrained_finite_range_jx_csr_stack"
    elif args.hfb1015_constrained_quadrupole_correction_device_stack:
        stack_env = hfb1015_constrained_quadrupole_correction_device_env()
        default_label = "hfb1015_constrained_quadrupole_correction_device_stack"
    elif args.hfb1014_constrained_local_field_owner_repair_stack:
        stack_env = hfb1014_constrained_local_field_owner_repair_env()
        default_label = "hfb1014_constrained_local_field_owner_repair_stack"
    elif args.hfb1013_constrained_central_field_correction_shadow_stack:
        stack_env = hfb1013_constrained_central_field_correction_shadow_env()
        default_label = "hfb1013_constrained_central_field_correction_shadow_stack"
    elif args.hfb1012_constrained_local_field_shadow_stack:
        stack_env = hfb1012_constrained_local_field_shadow_env()
        default_label = "hfb1012_constrained_local_field_shadow_stack"
    elif args.hfb1009_constrained_initial_rkak_bootstrap_stack:
        stack_env = hfb1009_constrained_initial_rkak_bootstrap_env()
        default_label = "hfb1009_constrained_initial_rkak_bootstrap_stack"
    elif args.hfb1007_constrained_finite_range_jx_packet_stack:
        stack_env = hfb1007_constrained_finite_range_jx_packet_env()
        default_label = "hfb1007_constrained_finite_range_jx_packet_stack"
    elif args.hfb1006_constrained_density_kinetic_packet_stack:
        stack_env = hfb1006_constrained_density_kinetic_packet_env()
        default_label = "hfb1006_constrained_density_kinetic_packet_stack"
    elif args.hfb1005_constrained_local_density_mirror_stack:
        stack_env = hfb1005_constrained_local_density_mirror_env()
        default_label = "hfb1005_constrained_local_density_mirror_stack"
    elif args.hfb996_constrained_qp_mirror_skip_stack:
        stack_env = hfb996_constrained_qp_mirror_skip_env()
        default_label = "hfb996_constrained_qp_mirror_skip_stack"
    elif args.hfb995_constrained_densit_gpu_bridge_stack:
        stack_env = hfb995_constrained_densit_gpu_bridge_env()
        default_label = "hfb995_constrained_densit_gpu_bridge_stack"
    elif args.accepted_hfb1002_stack:
        stack_env = accepted_hfb1002_env()
        default_label = "accepted_hfb1002_stack"
    else:
        stack_env = {}
        default_label = "default_gpu_field"

    cpu_run = run_case(
        "fresh_cpu_oracle",
        cpu_exe,
        args.output_root,
        {},
        args.timeout_sec,
        expected_sha256=cpu_provenance["manifest_binary_sha256"],
    )
    default_run = run_case(
        default_label,
        gpu_exe,
        args.output_root,
        stack_env,
        args.timeout_sec,
        expected_sha256=gpu_provenance["manifest_binary_sha256"],
    )
    if not args.hfb1025_constrained_densit_recovery_inject_stack:
        validate_source_default_constrained_gpu_field(default_run, allow_optin_stack=bool(stack_env))
    if args.hfb1025_constrained_densit_recovery_inject_stack:
        validate_hfb1025_recovery_injection(default_run)
    elif args.hfb1016_constrained_finite_range_jx_csr_stack:
        validate_hfb1016_audit(default_run)
    elif args.hfb1015_constrained_quadrupole_correction_device_stack:
        validate_hfb1015_audit(default_run)
    elif args.hfb1014_constrained_local_field_owner_repair_stack:
        validate_hfb1014_audit(default_run)
    elif args.hfb1013_constrained_central_field_correction_shadow_stack:
        validate_hfb1013_audit(default_run)
    elif args.hfb1012_constrained_local_field_shadow_stack:
        validate_hfb1012_audit(default_run)
    elif args.hfb1009_constrained_initial_rkak_bootstrap_stack:
        validate_hfb1009_audit(default_run)
    elif args.hfb1007_constrained_finite_range_jx_packet_stack:
        validate_hfb1007_audit(default_run)
    elif args.hfb1006_constrained_density_kinetic_packet_stack:
        validate_hfb1006_audit(default_run)
    elif args.hfb1005_constrained_local_density_mirror_stack:
        validate_hfb1005_audit(default_run)
    elif args.hfb996_constrained_qp_mirror_skip_stack:
        validate_hfb996_audit(default_run)
    elif args.hfb995_constrained_densit_gpu_bridge_stack:
        validate_hfb995_audit(default_run)
    elif args.accepted_hfb1002_stack:
        validate_hfb1002_audit(default_run)
    compare(
        "default_vs_fresh_cpu",
        "fresh_cpu_oracle",
        cpu_run,
        default_label,
        default_run,
        args.tolerance,
        require_rows=True,
        allow_near_threshold_tail=args.allow_near_threshold_tail_rows,
    )
    golden_dir = args.output_root / "golden"
    golden_dir.mkdir(exist_ok=True)
    shutil.copy2(REFERENCE_ROOT / "thoout.dat", golden_dir / "thoout.dat")
    compare("default_vs_golden", "golden", golden_dir, default_label, default_run, args.tolerance)

    if args.hfb1025_constrained_densit_recovery_inject_stack:
        control_label = "accepted_hfb1002_recovery_control"
        control_run = run_case(
            control_label,
            gpu_exe,
            args.output_root,
            accepted_hfb1002_env(),
            args.timeout_sec,
            expected_sha256=gpu_provenance["manifest_binary_sha256"],
        )
        validate_source_default_constrained_gpu_field(control_run, allow_optin_stack=True)
        validate_hfb1002_audit(control_run)
        compare(
            "hfb1002_control_vs_fresh_cpu",
            "fresh_cpu_oracle",
            cpu_run,
            control_label,
            control_run,
            args.tolerance,
            require_rows=True,
            allow_near_threshold_tail=args.allow_near_threshold_tail_rows,
        )
        compare("hfb1002_control_vs_golden", "golden", golden_dir, control_label, control_run, args.tolerance)
        compare(
            "hfb1025_injected_vs_hfb1002_control",
            control_label,
            control_run,
            default_label,
            default_run,
            args.tolerance,
            require_rows=True,
            allow_near_threshold_tail=args.allow_near_threshold_tail_rows,
        )

    if not args.no_optout:
        optout_run = run_case(
            "constrained_optout_fallback",
            gpu_exe,
            args.output_root,
            constrained_optout_env(),
            args.timeout_sec,
            expected_sha256=gpu_provenance["manifest_binary_sha256"],
        )
        validate_constrained_optout_fallback(optout_run)
        compare(
            "optout_vs_fresh_cpu",
            "fresh_cpu_oracle",
            cpu_run,
            "constrained_optout_fallback",
            optout_run,
            args.tolerance,
            require_rows=True,
            allow_near_threshold_tail=args.allow_near_threshold_tail_rows,
        )
        compare("optout_vs_golden", "golden", golden_dir, "constrained_optout_fallback", optout_run, args.tolerance)
        compare(
            "default_vs_optout",
            "constrained_optout_fallback",
            optout_run,
            default_label,
            default_run,
            args.tolerance,
            require_rows=True,
            allow_near_threshold_tail=args.allow_near_threshold_tail_rows,
        )

    print(f"constrained Gogny GPU check passed: {args.output_root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
