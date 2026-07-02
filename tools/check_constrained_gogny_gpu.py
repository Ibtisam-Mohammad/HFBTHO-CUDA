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


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_GPU_EXE = ROOT / "code" / "src" / "hfbtho_gpu"
REFERENCE_ROOT = ROOT / "data" / "outputs" / "reference_extracted" / "run_000009"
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


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gpu-exe", type=Path, default=DEFAULT_GPU_EXE, help=f"GPU executable. Default: {DEFAULT_GPU_EXE}")
    parser.add_argument(
        "--output-root",
        type=Path,
        default=Path("/tmp/hfbtho_constrained_gogny_gpu_check"),
        help="Scratch output root.",
    )
    parser.add_argument("--timeout-sec", type=int, default=180, help="Per-run timeout in seconds.")
    parser.add_argument("--tolerance", type=float, default=5.0e-6, help="Observable comparison tolerance.")
    parser.add_argument("--keep-existing", action="store_true", help="Do not delete the output root before running.")
    parser.add_argument(
        "--no-optout",
        action="store_true",
        help="Only run the source-default GPU-field case; skip HFBTHO_GOGNY_GPU_CONSTRAINED=0.",
    )
    parser.add_argument(
        "--accepted-hfb1002-stack",
        action="store_true",
        help="Run the accepted default-off HFB992-HFB1002 constrained stack and validate its audit markers.",
    )
    parser.add_argument(
        "--hfb995-constrained-densit-gpu-bridge-stack",
        action="store_true",
        help="Run the HFB995 constrained densit QP-consumer stack and validate that GPU densit still keeps the RV/RU mirror.",
    )
    parser.add_argument(
        "--hfb996-constrained-qp-mirror-skip-stack",
        action="store_true",
        help="Run the HFB995+HFB996 constrained stack and validate that the RV/RU mirror is skipped.",
    )
    parser.add_argument(
        "--hfb1005-constrained-local-density-mirror-stack",
        action="store_true",
        help="Run the HFB1005 constrained compact local-density mirror stack and validate its audit markers.",
    )
    parser.add_argument(
        "--hfb1006-constrained-density-kinetic-packet-stack",
        action="store_true",
        help="Run the HFB1006 constrained density+kinetic packet stack and validate its audit markers.",
    )
    parser.add_argument(
        "--hfb1007-constrained-finite-range-jx-packet-stack",
        action="store_true",
        help="Run the HFB1007 constrained finite-range+Jx packet stack and validate its audit markers.",
    )
    parser.add_argument(
        "--hfb1009-constrained-initial-rkak-bootstrap-stack",
        action="store_true",
        help="Run the HFB1009 constrained initial rk/ak bootstrap stack and validate its audit markers.",
    )
    parser.add_argument(
        "--hfb1012-constrained-local-field-shadow-stack",
        action="store_true",
        help="Run the HFB1012 pure constrained local-field shadow on the HFB1009 stack.",
    )
    parser.add_argument(
        "--hfb1013-constrained-central-field-correction-shadow-stack",
        action="store_true",
        help="Run the HFB1013 constrained central-field correction shadow on the HFB1012 stack.",
    )
    parser.add_argument(
        "--hfb1014-constrained-local-field-owner-repair-stack",
        action="store_true",
        help="Run the HFB1014 repaired constrained local-field owner on the HFB1009 stack.",
    )
    parser.add_argument(
        "--hfb1015-constrained-quadrupole-correction-device-stack",
        action="store_true",
        help="Run the HFB1015 device-generated constrained quadrupole correction on the HFB1014 stack.",
    )
    parser.add_argument(
        "--hfb1016-constrained-finite-range-jx-csr-stack",
        action="store_true",
        help="Run the HFB1016 CSR finite-range/Jx reduction on the HFB1015 stack.",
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


def count_audit_label(path: Path, label: str) -> int:
    if not path.exists():
        return 0
    count = 0
    for line in path.read_text(errors="replace").splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[0] == "[GPU_AUDIT]" and parts[2] == label:
            count += 1
    return count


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


def run_case(label: str, exe: Path, output_root: Path, env_delta: dict[str, str], timeout_sec: int) -> Path:
    run_dir = output_root / label
    if run_dir.exists():
        shutil.rmtree(run_dir)
    run_dir.mkdir(parents=True)
    shutil.copy2(REFERENCE_ROOT / "hfbtho_NAMELIST.dat", run_dir / "hfbtho_NAMELIST.dat")

    env = os.environ.copy()
    env.pop("HFBTHO_GOGNY_GPU_CONSTRAINED", None)
    env.update(
        {
            "HFBTHO_GOGNY_RESIDENCY_TRACE": "1",
            "HFBTHO_HFB314_TIMING_PROFILE": "1",
        }
    )
    env.update(env_delta)

    with (run_dir / "run.log").open("w") as stdout, (run_dir / "stderr.log").open("w") as stderr:
        for key in sorted(env_delta):
            stdout.write(f"[CHECKER_ENV] {key}={env_delta[key]}\n")
        stdout.flush()
        try:
            completed = subprocess.run(
                [str(exe)],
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
    }
    if label in profile_required_labels and "[GPU_PROFILE] hfb314_gogny_kernel_enqueue_wall" not in text:
        raise RuntimeError(f"{label}: missing Gogny GPU kernel timing marker; constrained field may have fallen back")
    energy = final_energy(run_dir / "thoout.dat") or final_energy(run_dir / "hfbtho.out")
    print(f"{label}: ok energy={energy} dir={run_dir}")
    return run_dir


def compare(label: str, baseline_label: str, baseline: Path, candidate_label: str, candidate: Path, tolerance: float) -> None:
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
            "--hfb1016-constrained-finite-range-jx-csr-stack"
        )
    if not args.gpu_exe.exists():
        raise SystemExit(f"missing GPU executable: {args.gpu_exe}")
    if not args.keep_existing and args.output_root.exists():
        shutil.rmtree(args.output_root)
    args.output_root.mkdir(parents=True, exist_ok=True)

    if args.hfb1016_constrained_finite_range_jx_csr_stack:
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

    default_run = run_case(default_label, args.gpu_exe, args.output_root, stack_env, args.timeout_sec)
    if args.hfb1016_constrained_finite_range_jx_csr_stack:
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
    golden_dir = args.output_root / "golden"
    golden_dir.mkdir(exist_ok=True)
    shutil.copy2(REFERENCE_ROOT / "thoout.dat", golden_dir / "thoout.dat")
    compare("default_vs_golden", "golden", golden_dir, default_label, default_run, args.tolerance)

    if not args.no_optout:
        optout_run = run_case(
            "constrained_optout_fallback",
            args.gpu_exe,
            args.output_root,
            stack_env | {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"},
            args.timeout_sec,
        )
        compare("optout_vs_golden", "golden", golden_dir, "constrained_optout_fallback", optout_run, args.tolerance)
        compare(
            "default_vs_optout",
            "constrained_optout_fallback",
            optout_run,
            default_label,
            default_run,
            args.tolerance,
        )

    print(f"constrained Gogny GPU check passed: {args.output_root}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
