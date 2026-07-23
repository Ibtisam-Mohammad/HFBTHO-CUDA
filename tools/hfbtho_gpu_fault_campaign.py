#!/usr/bin/env python3
"""Run bounded, fail-closed GPU transaction faults with immutable controls."""

from __future__ import annotations

import argparse
import ast
import errno
import hashlib
import importlib.machinery
import inspect
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import types
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable, Mapping


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import gogny_truth_set  # noqa: E402
import hfbtho_build_manifest  # noqa: E402
import hfbtho_reference16_oracle as oracle  # noqa: E402


DEFAULT_CASE = "run_000005"
DEFAULT_CPU_EXE = oracle.DEFAULT_CPU_EXE
DEFAULT_NATIVE_HARNESS_EXE = (
    ROOT / "code" / "src" / "hfbtho_gpu_wel_brin_fault_fixture"
)
DEFAULT_NATIVE_HARNESS_SOURCE = (
    ROOT / "code" / "tests" / "hfbtho_gpu_wel_brin_fault_fixture.f90"
)
DEFAULT_NATIVE_HARNESS_ATTESTATION = (
    ROOT
    / "code"
    / "src"
    / "hfbtho_gpu_wel_brin_fault_fixture.attestation.json"
)
DEFAULT_FAULTS = (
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
)
# These selectors need a different bounded transaction fixture than the
# source-default run-000005 owner.  ``NON_RUN5_FAULTS`` remains a public alias
# for older diagnostic callers; certification assigns every item below to one
# immutable named profile further down in this file.
NON_RUN5_FAULTS = (
    "qp.qp_columns_solver_info_d2h:1",
    "broyden.host_allocation:1",
    "broyden.d2h:1",
    "brout.host_allocation:1",
    "brout.d2h:1",
)
# These source selectors are deliberately excluded from executable M0
# certification.  The constrained final no-mixing pass invalidates device
# brin before resu, so no production reference workflow can reach them while
# preserving the real ownership contract.  Keep them explicit until a shared
# production transaction entrypoint/native harness or a genuine device owner
# makes them reachable; never manufacture readiness merely to inject a fault.
DEFERRED_UNREACHABLE_FAULTS = (
    "brin.final_host_allocation:1",
    "brin.final_d2h:1",
    "brin.final_async_sync:1",
)
DEFERRED_UNREACHABLE_FAULT_REASON = (
    "normal_constrained_final_no_mixing_revokes_device_brin_before_resu_guard"
)
DEFERRED_UNREACHABLE_FAULT_BLOCKER = (
    "validated_constrained_final_canonical_device_brin_owner_or_real_native_entrypoint"
)
WEL_SNAPSHOT_FAULTS = (
    "wel.host_allocation:1",
    "wel.density_d2h:1",
    "wel.field_d2h:1",
    "wel.rkak_d2h:1",
    "wel.brin_d2h:1",
    "wel.async_sync:1",
)
CERTIFICATION_FAULTS = DEFAULT_FAULTS + NON_RUN5_FAULTS + WEL_SNAPSHOT_FAULTS
ACCOUNTED_FAULTS = CERTIFICATION_FAULTS + DEFERRED_UNREACHABLE_FAULTS
GPU_WORKLOAD_FORCE_OWNER_ENV = "HFBTHO_GPU_WORKLOAD_FORCE_OWNER"
GPU_WORKLOAD_FORCE_GPU_VALUE = "gpu"
NATIVE_HARNESS_SCHEMA = "hfbtho.gpu.native-fault-harness.v3"
NATIVE_HARNESS_RUNTIME_ATTESTATION = "native_fault_attestation.json"
NATIVE_HARNESS_SELECTORS = WEL_SNAPSHOT_FAULTS
NATIVE_HARNESS_TOKEN_CONTRACTS = {
    "density_generation": "unchanged_on_failure",
    "field_generation": "unchanged_on_failure",
    "field_lineage": "unchanged_on_failure",
    "rkak_generation": "unchanged_on_failure",
    "rkak_lineage": "unchanged_on_failure",
    "brin_generation": "unchanged_on_failure",
    "brin_lineage": "unchanged_on_failure",
}
NATIVE_HARNESS_FAILURE_REASONS = {
    "wel.host_allocation": "wel_host_allocation_fault_injected",
    "wel.density_d2h": "wel_density_d2h_fault_injected",
    "wel.field_d2h": "wel_field_d2h_fault_injected",
    "wel.rkak_d2h": "wel_rkak_d2h_fault_injected",
    "wel.brin_d2h": "wel_brin_d2h_fault_injected",
    "wel.async_sync": "wel_async_completion_failed",
}
NATIVE_HARNESS_AUTHORITY_CONTRACTS = {
    "wel.host_allocation:1": "retained_after_staged_failure",
    "wel.density_d2h:1": "retained_after_staged_failure",
    "wel.field_d2h:1": "retained_after_staged_failure",
    "wel.rkak_d2h:1": "retained_after_staged_failure",
    "wel.brin_d2h:1": "retained_after_staged_failure",
    "wel.async_sync:1": "revoked_after_async_quarantine",
}
FILE_HASH_BUFFER_BYTES = 64 * 1024
FILE_HASH_ENOMEM_RETRIES = 3
FAULT_ENV_STAGE = "HFBTHO_GPU_TRANSACTION_FAULT_STAGE"
FAULT_ENV_OCCURRENCE = "HFBTHO_GPU_TRANSACTION_FAULT_OCCURRENCE"
FAULT_MARKER = "[GPU_TRANSACTION_FAULT]"
FAULT_MARKER_RE = re.compile(
    r"^\[GPU_TRANSACTION_FAULT\]\s+stage=(?P<stage>\S+)\s+"
    r"occurrence=(?P<occurrence>[1-9][0-9]*)\s+"
    r"status=injected\s+one_shot=1\s*$",
    re.MULTILINE,
)
STAGE_FALLBACK_MARKER = "[HFBTHO_GPU_STAGE_FALLBACK]"
STAGE_FALLBACK_MARKER_RE = re.compile(
    r"^\[HFBTHO_GPU_STAGE_FALLBACK\]\s+"
    r"stage=(?P<stage>\S+)\s+species=(?P<species>\S+)\s+"
    r"owner=(?P<owner>\S+)\s+status=(?P<status>error|fallback)\s+"
    r"reason=(?P<reason>.*?)\s+iteration=(?P<iteration>-?[0-9]+)\s+"
    r"host_state_valid=(?P<host_state_valid>[TF])\s+"
    r"must_stop=(?P<must_stop>[TF])\s*$",
    re.MULTILINE,
)
CHECKED_FAILURE_RETURN_CODE = 1
CHECKED_STOP_RE = re.compile(r"^ERROR STOP 1\s*$", re.MULTILINE)
RAW_CHECKED_STOP_RE = re.compile(r"^ERROR STOP\b.*$", re.MULTILINE)
UNCONTROLLED_TERMINATION_PATTERNS = (
    (
        "fortran_runtime_error",
        re.compile(r"\bFortran runtime error\b", re.IGNORECASE),
    ),
    ("fortran_end_of_record", re.compile(r"\bEnd of record\b", re.IGNORECASE)),
    (
        "signal_marker",
        re.compile(
            r"\b(?:program\s+received\s+signal|received\s+signal|"
            r"terminated\s+by\s+signal|killed\s+by\s+signal)\b|"
            r"\bSIG[A-Z0-9]+\b",
            re.IGNORECASE,
        ),
    ),
    (
        "fatal_signal_description",
        re.compile(
            r"\b(?:segmentation fault|bus error|floating point exception|"
            r"illegal instruction|aborted|killed|broken pipe|alarm clock|"
            r"trace/breakpoint trap)\b",
            re.IGNORECASE,
        ),
    ),
    ("core_dump_marker", re.compile(r"\bcore[- ]?dump(?:ed)?\b", re.IGNORECASE)),
)
# Direct subprocess execution reports a signal as a negative return code.  Keep
# the conventional shell encodings fail-closed as well in case a future binary
# launcher interposes a shell or MPI process manager.
SIGNAL_STYLE_RETURN_CODES = frozenset(range(129, 193))
FAULT_AUDIT_STAGES = {
    "canonical": "canonical_projection",
    "pack_geometry": "pack_geometry",
    "gogny": "finite_range_field",
    "hfbdiag": "hfbdiag",
    "qp": "hfbdiag",
    "brout": "brout",
    "brin": "hfbdiag_qp_state",
    "wel": "wel_snapshot",
}
FATAL_FAULT_STAGES = frozenset(
    (
        "gogny.field_async_sync",
        "gogny.serial.memset",
        "gogny.serial.phase1_launch",
        "gogny.serial.phase2_launch",
        "hfbdiag.fill_launch",
        "hfbdiag.metadata_launch",
        "qp.final_packet_d2d",
        "qp.final_packet_d2h",
        "qp.alast_metadata_d2h",
        "qp.final_hfb_solver_info_d2h",
        "qp.final_canonical_solver_info_d2h",
        "qp.final_host_allocation",
        "qp.final_host_d2h",
        "qp.final_host_async_sync",
        "qp.qp_columns_solver_info_d2h",
        "broyden.host_allocation",
        "broyden.d2h",
        "brout.constraints_h2d",
        "brout.host_allocation",
        "brout.d2h",
        "brout.async_sync",
        "brin.final_host_allocation",
        "brin.final_d2h",
        "brin.final_async_sync",
        "wel.host_allocation",
        "wel.density_d2h",
        "wel.field_d2h",
        "wel.rkak_d2h",
        "wel.brin_d2h",
        "wel.async_sync",
    )
)
# In run 000005 the first pack launch/completion boundary belongs to the
# recoverable startup geometry seed.  The second occurrence belongs to a
# resident brout producer.  Neither a checked enqueue failure nor an
# asynchronous-completion failure proves the complete canonical host
# field/RK/fixed-point frontier required for a CPU brout fallback.  Both are
# therefore terminal even in AUTO.  The audit policy depends on both the
# low-level selector and its occurrence.
PACK_OUTPUT_FAULT_STAGES = frozenset(
    ("pack_geometry.launch", "pack_geometry.async_sync")
)

M0_REQUIRED_FAULT_CATEGORIES = frozenset(
    ("allocation", "h2d", "d2h", "launch", "async_completion")
)
RUN5_DEFAULT_SPECS = tuple(
    # Parse lazily below as well; this immutable spelling is useful when
    # proving that a result set is the complete M0 campaign rather than a
    # passing diagnostic subset.
    DEFAULT_FAULTS
)

_DIRECT_FAULT_SELECTOR_RE = re.compile(
    r"gpu_transaction_fault_(?:should_fail|launch_async_if_requested)\s*\(\s*"
    r"(?:&\s*)?(?:C_CHAR_)?[\"']([a-z][a-z0-9_.]+)",
    re.IGNORECASE | re.DOTALL,
)
_DYNAMIC_FAULT_SELECTOR_RESOLVERS = (
    re.compile(
        r"hfbdiag_solver_info_d2h_checked\s*\([^,]+,\s*[\"']([a-z][a-z0-9_.]+)",
        re.IGNORECASE | re.DOTALL,
    ),
    re.compile(
        r"gogny_serial_operation_result\s*\(\s*[\"']([a-z][a-z0-9_.]+)",
        re.IGNORECASE | re.DOTALL,
    ),
)
CAMPAIGN_CONTROL_FILES = (
    "tools/hfbtho_gpu_fault_campaign.py",
    "tools/test_hfbtho_gpu_fault_campaign.py",
    "tools/gogny_truth_set.py",
    "tools/hfbtho_build_manifest.py",
    "tools/hfbtho_reference16_oracle.py",
    "tools/compare_thoout_observables.py",
    "tools/hfbtho_reference16_manifest.json",
    "code/tests/hfbtho_gpu_wel_brin_fault_fixture.f90",
)
CAMPAIGN_INTEGRITY_FLAGS = (
    "source_unchanged",
    "control_files_unchanged",
    "loaded_control_modules_unchanged",
    "archive_unchanged",
    "snapshot_unchanged",
    "cpu_snapshot_unchanged",
    "evidence_unchanged",
    "output_root_outside_archive",
)

RECOVERABLE_HOST_OWNERS = {
    "broyden": frozenset(("cpu_brin",)),
    "pack_geometry": frozenset(("cpu_pack_geometry",)),
}

CONTROL_MODULE_PATHS = {
    "compare_thoout_observables": "tools/compare_thoout_observables.py",
    "gogny_truth_set": "tools/gogny_truth_set.py",
    "hfbtho_build_manifest": "tools/hfbtho_build_manifest.py",
    "hfbtho_reference16_oracle": "tools/hfbtho_reference16_oracle.py",
}

GOGNY_FAULT_POLICY_REASONS = {
    "gogny.serial.memset": "finite_range_kernel_launch_failed",
    "gogny.serial.phase1_launch": "finite_range_kernel_launch_failed",
    "gogny.serial.phase2_launch": "finite_range_kernel_launch_failed",
    "gogny.field_async_sync": "finite_range_field_async_completion_failed",
}


@dataclass(frozen=True)
class FaultPolicyContract:
    audit_stage: str
    phases: frozenset[str]
    reasons: frozenset[str]
    owners: frozenset[str]
    policy_marker_required: bool = True
    allow_zero_generation: bool = False


def _policy_contract(
    audit_stage: str,
    phase: str,
    reason: str | Iterable[str],
    owner: str | Iterable[str],
    *,
    policy_marker_required: bool = True,
    allow_zero_generation: bool = False,
) -> FaultPolicyContract:
    reasons = frozenset((reason,)) if isinstance(reason, str) else frozenset(reason)
    owners = frozenset((owner,)) if isinstance(owner, str) else frozenset(owner)
    return FaultPolicyContract(
        audit_stage=audit_stage,
        phases=frozenset((phase,)),
        reasons=reasons,
        owners=owners,
        policy_marker_required=policy_marker_required,
        allow_zero_generation=allow_zero_generation,
    )


# These are source-defined promoted audit contracts, not merely family-level
# mappings.  A selector marker cannot be certified by a different failure that
# happens to report through the same promoted stage.
FAULT_POLICY_CONTRACTS: dict[tuple[str, int], FaultPolicyContract] = {
    ("broyden.allocation", 1): _policy_contract(
        "broyden", "broyden", "brin_zero_seed_transaction_failed", "cpu_brin"
    ),
    ("broyden.zero", 1): _policy_contract(
        "broyden", "broyden", "brin_zero_seed_transaction_failed", "cpu_brin"
    ),
    ("broyden.h2d", 1): _policy_contract(
        "broyden", "broyden", "brin_host_seed_transaction_failed", "cpu_brin"
    ),
    ("broyden.async_sync", 1): _policy_contract(
        "broyden", "broyden", "brin_zero_seed_transaction_failed", "cpu_brin"
    ),
    ("pack_geometry.allocation", 1): _policy_contract(
        "pack_geometry",
        "pack_geometry",
        "pack_geometry_seed_transaction_failed",
        "cpu_pack_geometry",
    ),
    ("pack_geometry.h2d", 1): _policy_contract(
        "pack_geometry",
        "pack_geometry",
        "pack_geometry_seed_transaction_failed",
        "cpu_pack_geometry",
    ),
    ("pack_geometry.launch", 1): _policy_contract(
        "pack_geometry",
        "pack_geometry",
        "pack_geometry_seed_transaction_failed",
        "cpu_pack_geometry",
    ),
    ("pack_geometry.async_sync", 1): _policy_contract(
        "pack_geometry",
        "pack_geometry",
        "pack_geometry_seed_transaction_failed",
        "cpu_pack_geometry",
    ),
    ("pack_geometry.launch", 2): _policy_contract(
        "brout", "brout", "brout_pack_launch_failed", "no_valid_owner"
    ),
    ("pack_geometry.async_sync", 2): _policy_contract(
        "brout", "brout", "brout_pack_async_completion_failed", "no_valid_owner"
    ),
    ("qp.final_packet_d2d", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("qp.final_packet_d2h", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "final_packet_d2h_fault_injected", "no_valid_owner"
    ),
    ("qp.alast_metadata_d2h", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "alast_metadata_d2h_fault_injected", "no_valid_owner"
    ),
    ("qp.final_hfb_solver_info_d2h", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("qp.final_canonical_solver_info_d2h", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("qp.qp_columns_solver_info_d2h", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("hfbdiag.fill_launch", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("hfbdiag.metadata_launch", 1): _policy_contract(
        "hfbdiag", "hfbdiag", "hfbdiag_block_eigensolver_failed", "no_valid_owner"
    ),
    ("qp.final_host_allocation", 1): _policy_contract(
        "hfbdiag_qp_consumer",
        "final_root",
        "final_qp_host_allocation_fault_injected",
        "device_final_qp",
        policy_marker_required=False,
    ),
    ("qp.final_host_d2h", 1): _policy_contract(
        "hfbdiag_qp_consumer",
        "final_root",
        "final_qp_host_d2h_fault_injected",
        "device_final_qp",
        policy_marker_required=False,
    ),
    ("qp.final_host_async_sync", 1): _policy_contract(
        "hfbdiag_qp_consumer",
        "final_root",
        "final_qp_host_async_completion_failed",
        "device_final_qp",
        policy_marker_required=False,
    ),
    ("wel.host_allocation", 1): _policy_contract(
        "wel_snapshot",
        "pre_hfbdiag",
        "wel_host_allocation_fault_injected",
        "no_valid_owner",
    ),
    ("wel.density_d2h", 1): _policy_contract(
        "wel_snapshot",
        "pre_hfbdiag",
        "wel_density_d2h_fault_injected",
        "no_valid_owner",
    ),
    ("wel.field_d2h", 1): _policy_contract(
        "wel_snapshot", "pre_hfbdiag", "wel_field_d2h_fault_injected", "no_valid_owner"
    ),
    ("wel.rkak_d2h", 1): _policy_contract(
        "wel_snapshot", "pre_hfbdiag", "wel_rkak_d2h_fault_injected", "no_valid_owner"
    ),
    ("wel.brin_d2h", 1): _policy_contract(
        "wel_snapshot", "pre_hfbdiag", "wel_brin_d2h_fault_injected", "no_valid_owner"
    ),
    ("wel.async_sync", 1): _policy_contract(
        "wel_snapshot", "pre_hfbdiag", "wel_async_completion_failed", "no_valid_owner"
    ),
    ("gogny.serial.memset", 1): _policy_contract(
        "finite_range_field",
        "finite_range_field",
        "finite_range_kernel_launch_failed",
        "no_valid_owner",
    ),
    ("gogny.serial.phase1_launch", 1): _policy_contract(
        "finite_range_field",
        "finite_range_field",
        "finite_range_kernel_launch_failed",
        "no_valid_owner",
    ),
    ("gogny.serial.phase2_launch", 1): _policy_contract(
        "finite_range_field",
        "finite_range_field",
        "finite_range_kernel_launch_failed",
        "no_valid_owner",
    ),
    ("gogny.field_async_sync", 1): _policy_contract(
        "finite_range_field",
        "finite_range_field",
        "finite_range_field_async_completion_failed",
        "no_valid_owner",
    ),
    ("broyden.host_allocation", 1): _policy_contract(
        "broyden",
        "broyden",
        (
            "broyden_host_stage_allocation_fault_injected",
            "broyden_host_segment_allocation_fault_injected",
        ),
        "no_valid_owner",
    ),
    ("broyden.d2h", 1): _policy_contract(
        "broyden",
        "broyden",
        ("broyden_d2h_fault_injected", "broyden_segment_d2h_fault_injected"),
        "no_valid_owner",
    ),
    ("brout.host_allocation", 1): _policy_contract(
        "brout", "brout", "brout_host_stage_allocation_fault_injected", "no_valid_owner"
    ),
    ("brout.d2h", 1): _policy_contract(
        "brout", "brout", "brout_d2h_fault_injected", "no_valid_owner"
    ),
    ("brin.final_host_allocation", 1): _policy_contract(
        "hfbdiag_qp_state",
        "final_pre_begin",
        "constrained_final_brin_host_stage_allocation_fault_injected",
        "no_valid_owner",
        allow_zero_generation=True,
    ),
    ("brin.final_d2h", 1): _policy_contract(
        "hfbdiag_qp_state",
        "final_pre_begin",
        "constrained_final_brin_d2h_fault_injected",
        "no_valid_owner",
        allow_zero_generation=True,
    ),
    ("brin.final_async_sync", 1): _policy_contract(
        "hfbdiag_qp_state",
        "final_pre_begin",
        "constrained_final_brin_async_completion_failed",
        "no_valid_owner",
        allow_zero_generation=True,
    ),
}

# A failed checked transfer is allowed to precede a stage policy record only
# when its source-defined phase, direction, and reason identify the same
# injected selector.  The optional requested_bytes prefix is emitted by native
# CUDA callbacks; the Fortran wrapper emits the bare reason.
AUXILIARY_TRANSFER_CONTRACTS = {
    ("broyden.h2d", 1): (
        re.compile(r"^gamdel\.brin_cpu_mix$"),
        "H2D",
        re.compile(r"^(?:requested_bytes=[0-9]+;)?brin_host_seed_h2d_fault_injected$"),
    ),
    ("pack_geometry.h2d", 1): (
        re.compile(r"^state\.pack_geometry_ho_nodes_seed$"),
        "H2D",
        re.compile(
            r"^(?:requested_bytes=[0-9]+;)?"
            r"pack_geometry_ho_nodes_enqueue_failed$"
        ),
    ),
    ("pack_geometry.launch", 1): (
        re.compile(r"^state\.pack_geometry_ho_nodes_seed$"),
        "H2D",
        re.compile(
            r"^(?:requested_bytes=[0-9]+;)?"
            r"pack_geometry_ho_nodes_enqueue_failed$"
        ),
    ),
    ("pack_geometry.async_sync", 1): (
        re.compile(r"^state\.pack_geometry_ho_nodes_seed$"),
        "H2D",
        re.compile(
            r"^(?:requested_bytes=[0-9]+;)?"
            r"pack_geometry_ho_nodes_async_completion_failed$"
        ),
    ),
    ("qp.final_host_d2h", 1): (
        re.compile(
            r"^resu\.final_qp\."
            r"(?:RVqp|RUqp|Kpwi|Kqp|fT|REqp)[NP]$"
        ),
        "D2H",
        re.compile(r"^(?:requested_bytes=[0-9]+;)?final_qp_host_d2h_fault_injected$"),
    ),
    ("qp.final_host_async_sync", 1): (
        re.compile(r"^resu\.final_qp\.completion$"),
        "D2H",
        re.compile(
            r"^(?:requested_bytes=[0-9]+;)?"
            r"final_qp_host_async_completion_failed$"
        ),
    ),
    ("broyden.d2h", 1): (
        re.compile(
            r"^gamdel\."
            r"(?:read_wel_device_broyden_brin|block_brin_cpu_entry_sync|"
            r"brin_cpu_fallback_recovery|constrained_brin_tail_after_broyden|"
            r"constrained_brin_after_broyden|brin_after_broyden|brin_constraints)$"
        ),
        "D2H",
        re.compile(
            r"^(?:requested_bytes=[0-9]+;)?"
            r"broyden(?:_segment)?_d2h_fault_injected$"
        ),
    ),
    ("brout.d2h", 1): (
        re.compile(
            r"^gamdel\.brout_(?:no_mixing|cpu_fallback_mix|cpu_mix|"
            r"no_mixing_fallback)$"
        ),
        "D2H",
        re.compile(r"^(?:requested_bytes=[0-9]+;)?brout_d2h_fault_injected$"),
    ),
}


class FaultCampaignError(RuntimeError):
    pass


@dataclass(frozen=True)
class FaultSpec:
    stage: str
    occurrence: int = 1

    @property
    def slug(self) -> str:
        safe = "".join(char if char.isalnum() else "-" for char in self.stage)
        return f"{safe.strip('-')}-n{self.occurrence}"


@dataclass(frozen=True)
class NamelistEdit:
    """One cardinality-checked edit to a derived validation namelist."""

    group: str
    key: str
    value: str
    operation: str = "replace"


@dataclass(frozen=True)
class FaultFixtureProfile:
    """Immutable reachability contract for a bounded fault-fixture lane."""

    name: str
    runner_kind: str
    base_case: str
    namelist_edits: tuple[NamelistEdit, ...]
    gpu_env: tuple[tuple[str, str], ...]
    control_mode: str
    specs: tuple[FaultSpec, ...]
    pre_row_specs: frozenset[FaultSpec]
    minimum_late_prefix_rows: int = 1
    allowed_control_fallbacks: tuple[tuple[str, str], ...] = ()

    @property
    def gpu_environment(self) -> dict[str, str]:
        return dict(self.gpu_env)


def _fault_specs(values: Iterable[str]) -> tuple[FaultSpec, ...]:
    """Construct trusted module constants without argparse error translation."""

    specs: list[FaultSpec] = []
    for value in values:
        stage, occurrence = value.rsplit(":", 1)
        specs.append(FaultSpec(stage=stage, occurrence=int(occurrence, 10)))
    return tuple(specs)


_CORE_PROFILE_SPECS = _fault_specs(DEFAULT_FAULTS)
_BRIN_RECOVERY_PROFILE_SPECS = _fault_specs(
    ("broyden.host_allocation:1", "broyden.d2h:1")
)
_CANONICAL_PROFILE_SPECS = _fault_specs(
    (
        "brout.host_allocation:1",
        "brout.d2h:1",
        "qp.qp_columns_solver_info_d2h:1",
    )
)
_WEL_BRIN_HARNESS_SPECS = _fault_specs(WEL_SNAPSHOT_FAULTS)

# A missing row is acceptable only when the selected transaction is known to
# execute before the first scientific iteration is printed.  Late selectors
# must provide at least one independently comparable CPU/GPU row.
_CORE_PRE_ROW_SPECS = frozenset(
    _fault_specs(
        (
            "broyden.allocation:1",
            "broyden.zero:1",
            "broyden.h2d:1",
            "broyden.async_sync:1",
            "pack_geometry.allocation:1",
            "pack_geometry.h2d:1",
            "pack_geometry.launch:1",
            "pack_geometry.launch:2",
            "pack_geometry.async_sync:1",
            "pack_geometry.async_sync:2",
            "gogny.serial.memset:1",
            "gogny.serial.phase1_launch:1",
            "gogny.serial.phase2_launch:1",
            "gogny.field_async_sync:1",
        )
    )
)

CERTIFICATION_PROFILES: tuple[FaultFixtureProfile, ...] = (
    FaultFixtureProfile(
        name="cr50_core_n1",
        runner_kind="integration",
        base_case="run_000005",
        namelist_edits=(
            NamelistEdit("HFBTHO_ITERATIONS", "number_iterations", "1"),
        ),
        gpu_env=(),
        control_mode="auto",
        specs=_CORE_PROFILE_SPECS,
        pre_row_specs=_CORE_PRE_ROW_SPECS,
    ),
    FaultFixtureProfile(
        name="cr50_brin_recovery_n1",
        runner_kind="integration",
        base_case="run_000005",
        namelist_edits=(
            NamelistEdit("HFBTHO_ITERATIONS", "number_iterations", "1"),
        ),
        gpu_env=(("HFBTHO_GOGNY_GPU_BROYDEN", "0"),),
        control_mode="auto",
        specs=_BRIN_RECOVERY_PROFILE_SPECS,
        pre_row_specs=frozenset(_BRIN_RECOVERY_PROFILE_SPECS),
        allowed_control_fallbacks=(("broyden", "gogny_gpu_broyden_optout"),),
    ),
    FaultFixtureProfile(
        name="cr50_canonical_n1",
        runner_kind="integration",
        base_case="run_000005",
        namelist_edits=(
            NamelistEdit("HFBTHO_ITERATIONS", "number_iterations", "1"),
            NamelistEdit(
                "HFBTHO_FEATURES",
                "canonical_wavefunctions",
                "T",
                operation="insert",
            ),
        ),
        gpu_env=(),
        control_mode="auto",
        specs=_CANONICAL_PROFILE_SPECS,
        pre_row_specs=frozenset(),
    ),
    FaultFixtureProfile(
        name="wel_brin_staged",
        runner_kind="native_harness",
        base_case="",
        namelist_edits=(),
        gpu_env=(),
        control_mode="auto",
        specs=_WEL_BRIN_HARNESS_SPECS,
        pre_row_specs=frozenset(_WEL_BRIN_HARNESS_SPECS),
        minimum_late_prefix_rows=0,
    ),
)

INTEGRATION_CERTIFICATION_PROFILE_NAMES: tuple[str, ...] = tuple(
    profile.name
    for profile in CERTIFICATION_PROFILES
    if profile.runner_kind == "integration"
)


def resolve_targeted_diagnostic_profile(
    profile_name: str | None,
) -> FaultFixtureProfile | None:
    """Resolve an optional named integration lane for a targeted fault run."""

    if profile_name is None:
        return None
    matches = tuple(
        profile for profile in CERTIFICATION_PROFILES if profile.name == profile_name
    )
    if len(matches) != 1:
        raise FaultCampaignError(
            f"targeted diagnostic profile must resolve exactly once: {profile_name}"
        )
    profile = matches[0]
    if profile.runner_kind != "integration":
        raise FaultCampaignError(
            "targeted --fault diagnostics require an integration profile; "
            f"{profile.name} uses {profile.runner_kind}"
        )
    return profile


def validate_targeted_profile_specs(
    profile: FaultFixtureProfile | None, specs: Iterable[FaultSpec]
) -> None:
    """Fail before execution when a selector belongs to another profile lane."""

    if profile is None:
        return
    unassigned = sorted(
        f"{spec.stage}:{spec.occurrence}"
        for spec in specs
        if spec not in profile.specs
    )
    if unassigned:
        raise FaultCampaignError(
            f"fault selector is not assigned to profile {profile.name}: "
            + ",".join(unassigned)
        )


def reject_deferred_unreachable_specs(specs: Iterable[FaultSpec]) -> None:
    """Reject latent selectors before provenance work or process execution."""

    deferred = set(_fault_specs(DEFERRED_UNREACHABLE_FAULTS))
    selected = sorted(
        f"{spec.stage}:{spec.occurrence}" for spec in specs if spec in deferred
    )
    if selected:
        raise FaultCampaignError(
            "selected fault selector is explicitly deferred_unreachable: "
            + ",".join(selected)
            + ";reason="
            + DEFERRED_UNREACHABLE_FAULT_REASON
            + ";blocker="
            + DEFERRED_UNREACHABLE_FAULT_BLOCKER
        )


def validate_certification_profile_partition(
    profiles: Iterable[FaultFixtureProfile] = CERTIFICATION_PROFILES,
) -> dict[str, Any]:
    """Prove the immutable profile matrix partitions every reachable selector."""

    selected_profiles = tuple(profiles)
    expected = _fault_specs(CERTIFICATION_FAULTS)
    deferred = _fault_specs(DEFERRED_UNREACHABLE_FAULTS)
    accounted = _fault_specs(ACCOUNTED_FAULTS)
    expected_set = set(expected)
    deferred_set = set(deferred)
    flattened = tuple(spec for profile in selected_profiles for spec in profile.specs)
    selected_set = set(flattened)
    duplicate_specs = sorted(
        f"{spec.stage}:{spec.occurrence}"
        for spec in selected_set
        if flattened.count(spec) != 1
    )
    missing = sorted(
        f"{spec.stage}:{spec.occurrence}" for spec in expected_set - selected_set
    )
    extra = sorted(
        f"{spec.stage}:{spec.occurrence}" for spec in selected_set - expected_set
    )
    deferred_overlap = sorted(
        f"{spec.stage}:{spec.occurrence}" for spec in selected_set & deferred_set
    )
    source_selectors = set(source_fault_selector_inventory())
    deferred_contract_satisfied = bool(
        len(deferred) == 3
        and len(deferred_set) == len(deferred)
        and expected_set.isdisjoint(deferred_set)
        and len(accounted) == 38
        and len(set(accounted)) == len(accounted)
        and set(accounted) == expected_set | deferred_set
        and all(spec.stage in source_selectors for spec in deferred)
        and all(
            (spec.stage, spec.occurrence) in FAULT_POLICY_CONTRACTS
            and spec.stage in FATAL_FAULT_STAGES
            for spec in deferred
        )
        and bool(DEFERRED_UNREACHABLE_FAULT_REASON)
        and bool(DEFERRED_UNREACHABLE_FAULT_BLOCKER)
    )
    invalid_profiles: list[str] = []
    names = [profile.name for profile in selected_profiles]
    if len(names) != len(set(names)):
        invalid_profiles.append("duplicate_profile_name")
    for profile in selected_profiles:
        if profile.runner_kind not in {"integration", "native_harness"}:
            invalid_profiles.append(f"{profile.name}:invalid_runner_kind")
        if profile.control_mode not in {"auto", "required"}:
            invalid_profiles.append(f"{profile.name}:invalid_control_mode")
        if not profile.specs:
            invalid_profiles.append(f"{profile.name}:empty_specs")
        if not profile.pre_row_specs.issubset(set(profile.specs)):
            invalid_profiles.append(f"{profile.name}:pre_row_not_in_profile")
        if profile.minimum_late_prefix_rows < 0:
            invalid_profiles.append(f"{profile.name}:negative_prefix_minimum")
        if len(profile.allowed_control_fallbacks) != len(
            set(profile.allowed_control_fallbacks)
        ):
            invalid_profiles.append(f"{profile.name}:duplicate_control_fallback")
        if profile.runner_kind == "integration" and not profile.base_case:
            invalid_profiles.append(f"{profile.name}:missing_base_case")
        if profile.runner_kind == "native_harness" and (
            profile.base_case or profile.namelist_edits
        ):
            invalid_profiles.append(f"{profile.name}:harness_has_namelist")
    passed = bool(
        len(expected) == 35
        and len(flattened) == len(expected)
        and not duplicate_specs
        and not missing
        and not extra
        and not deferred_overlap
        and deferred_contract_satisfied
        and not invalid_profiles
    )
    return {
        "passed": passed,
        "expected_spec_count": len(expected),
        "selected_spec_count": len(flattened),
        "profile_count": len(selected_profiles),
        "profile_names": names,
        "duplicate_specs": duplicate_specs,
        "missing_specs": missing,
        "extra_specs": extra,
        "deferred_unreachable_specs": [
            f"{spec.stage}:{spec.occurrence}" for spec in deferred
        ],
        "deferred_spec_count": len(deferred),
        "deferred_unreachable_reason": DEFERRED_UNREACHABLE_FAULT_REASON,
        "deferred_unreachable_blocker": DEFERRED_UNREACHABLE_FAULT_BLOCKER,
        "deferred_overlap_specs": deferred_overlap,
        "deferred_contract_satisfied": deferred_contract_satisfied,
        "accounted_spec_count": len(accounted),
        "invalid_profiles": invalid_profiles,
        "partition_digest": hfbtho_build_manifest.canonical_digest(
            {
                "profiles": [
                    {
                        "name": profile.name,
                        "runner_kind": profile.runner_kind,
                        "base_case": profile.base_case,
                        "namelist_edits": [
                            asdict(edit) for edit in profile.namelist_edits
                        ],
                        "gpu_env": list(profile.gpu_env),
                        "control_mode": profile.control_mode,
                        "specs": [
                            f"{spec.stage}:{spec.occurrence}"
                            for spec in profile.specs
                        ],
                        "pre_row_specs": sorted(
                            f"{spec.stage}:{spec.occurrence}"
                            for spec in profile.pre_row_specs
                        ),
                        "minimum_late_prefix_rows": (
                            profile.minimum_late_prefix_rows
                        ),
                        "allowed_control_fallbacks": list(
                            profile.allowed_control_fallbacks
                        ),
                    }
                    for profile in selected_profiles
                ],
                "deferred_unreachable_specs": list(
                    DEFERRED_UNREACHABLE_FAULTS
                ),
                "deferred_unreachable_reason": (
                    DEFERRED_UNREACHABLE_FAULT_REASON
                ),
                "deferred_unreachable_blocker": (
                    DEFERRED_UNREACHABLE_FAULT_BLOCKER
                ),
            }
        ),
    }


@dataclass(frozen=True)
class StageFallbackMarker:
    stage: str
    species: str
    owner: str
    status: str
    reason: str
    iteration: int
    host_state_valid: bool
    must_stop: bool


@dataclass(frozen=True)
class FaultRunResult:
    stage: str
    occurrence: int
    expected_outcome: str
    mode: str
    return_code: int
    timed_out: bool
    controlled_termination: bool
    uncontrolled_termination_markers: tuple[str, ...]
    checked_stop_valid: bool
    checked_stop_reason: str
    checked_stop_marker_count: int
    policy_log_valid: bool
    policy_log_reason: str
    policy_log_marker_count: int
    elapsed_sec: float
    injection_observed: bool
    fault_marker_raw_count: int
    audit_valid: bool
    matching_error_observed: bool
    matching_fallback_observed: bool
    golden_passed: bool
    cpu_trajectory_passed: bool
    clean_gpu_trajectory_passed: bool
    host_publication_valid: bool
    publication_proof_valid: bool
    correlated_policy_sequence: int
    correlated_policy_iteration: int
    correlated_policy_generation: int
    correlated_policy_species: str
    correlated_policy_owner: str
    passed: bool
    reasons: tuple[str, ...]
    run_dir: str
    audit_path: str
    stdout_path: str
    stderr_path: str
    artifact_inventory_digest: str
    artifact_count: int
    profile: str = ""
    profile_sha256: str = ""
    runner_kind: str = "integration"
    base_input_sha256: str = ""
    derived_input_sha256: str = ""
    cpu_control_sha256: str = ""
    gpu_control_sha256: str = ""
    trajectory_prefix_passed: bool = False
    forced_owner_valid: bool = False


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def file_sha256(path: Path) -> str:
    """Hash one file with bounded memory and transient-pressure recovery."""

    digest = hashlib.sha256()
    buffer = bytearray(FILE_HASH_BUFFER_BYTES)
    view = memoryview(buffer)
    enomem_retries = 0
    with path.open("rb") as handle:
        while True:
            try:
                count = handle.readinto(buffer)
            except OSError as exc:
                if (
                    exc.errno != errno.ENOMEM
                    or enomem_retries >= FILE_HASH_ENOMEM_RETRIES
                ):
                    raise
                enomem_retries += 1
                time.sleep(0.05 * enomem_retries)
                continue
            if count == 0:
                break
            enomem_retries = 0
            digest.update(view[:count])
    return digest.hexdigest()


def _normalized_code_value(value: object) -> object:
    """Return a deterministic representation of constants embedded in code."""

    if isinstance(value, types.CodeType):
        return _normalized_code(value)
    if isinstance(value, tuple):
        return ("tuple", tuple(_normalized_code_value(item) for item in value))
    if isinstance(value, frozenset):
        items = (_normalized_code_value(item) for item in value)
        return ("frozenset", tuple(sorted(items, key=repr)))
    if isinstance(value, (str, bytes, int, float, complex, bool, type(None))):
        return (type(value).__name__, repr(value))
    return (type(value).__name__, repr(value))


def _normalized_code(code: types.CodeType) -> tuple[object, ...]:
    """Describe executable Python code without relying on mutable pyc metadata."""

    return (
        code.co_argcount,
        code.co_posonlyargcount,
        code.co_kwonlyargcount,
        code.co_nlocals,
        code.co_stacksize,
        code.co_flags,
        code.co_code.hex(),
        tuple(_normalized_code_value(value) for value in code.co_consts),
        code.co_names,
        code.co_varnames,
        code.co_filename,
        code.co_name,
        code.co_qualname,
        code.co_firstlineno,
        code.co_linetable.hex(),
        code.co_exceptiontable.hex(),
        code.co_freevars,
        code.co_cellvars,
    )


def _code_digest(code: types.CodeType) -> str:
    return hashlib.sha256(repr(_normalized_code(code)).encode("utf-8")).hexdigest()


def _compiled_code_inventory(path: Path) -> frozenset[tuple[str, int, str]]:
    source = path.read_text(encoding="utf-8", errors="strict")
    root_code = compile(
        source,
        str(path),
        "exec",
        dont_inherit=True,
        optimize=sys.flags.optimize,
    )
    inventory: set[tuple[str, int, str]] = set()

    def visit(code: types.CodeType) -> None:
        inventory.add((code.co_qualname, code.co_firstlineno, _code_digest(code)))
        for value in code.co_consts:
            if isinstance(value, types.CodeType):
                visit(value)

    visit(root_code)
    return frozenset(inventory)


def _source_loadable_qualnames(path: Path) -> frozenset[str]:
    """Name every source function that should remain reachable after import."""

    tree = ast.parse(path.read_text(encoding="utf-8", errors="strict"))
    qualnames: set[str] = set()

    def visit_scope(body: Iterable[ast.stmt], prefix: str = "") -> None:
        for node in body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                qualnames.add(f"{prefix}{node.name}")
            elif isinstance(node, ast.ClassDef):
                visit_scope(node.body, f"{prefix}{node.name}.")

    visit_scope(tree.body)
    return frozenset(qualnames)


def _loaded_code_inventory(
    module: types.ModuleType, expected_path: Path
) -> frozenset[tuple[str, int, str]]:
    inventory: set[tuple[str, int, str]] = set()

    def add(value: object) -> None:
        seen: set[int] = set()
        while value is not None and id(value) not in seen:
            seen.add(id(value))
            code = getattr(value, "__code__", None)
            if isinstance(code, types.CodeType):
                try:
                    origin = Path(code.co_filename).resolve(strict=True)
                except (OSError, RuntimeError):
                    origin = None
                if origin == expected_path:
                    inventory.add(
                        (code.co_qualname, code.co_firstlineno, _code_digest(code))
                    )
            # contextlib/functools decorators retain the source function here.
            value = getattr(value, "__wrapped__", None)

    for value in vars(module).values():
        add(value)
        if (
            inspect.isclass(value)
            and getattr(value, "__module__", None) == module.__name__
        ):
            for member in vars(value).values():
                add(member)
                add(getattr(member, "__func__", None))
    return frozenset(inventory)


def loaded_control_module_provenance(
    control_hashes: dict[str, str],
) -> dict[str, Any]:
    """Bind imported helper code to the exact source files pinned on disk.

    Python can otherwise reuse an already-populated ``sys.modules`` entry or a
    stale timestamp-based pyc.  Requiring the canonical source loader/origin
    and proving every loaded source-defined function against a fresh compile
    rejects those common substitutions.  This cannot defend against an
    attacker able to mutate this interpreter's memory; that is outside the
    filesystem-integrity boundary enforced by this campaign.
    """

    modules: dict[str, dict[str, Any]] = {}
    for module_name, relative in sorted(CONTROL_MODULE_PATHS.items()):
        module = sys.modules.get(module_name)
        if not isinstance(module, types.ModuleType):
            raise FaultCampaignError(
                f"campaign control module is not loaded: {module_name}"
            )
        expected = (ROOT / relative).resolve(strict=True)
        raw_origin = getattr(getattr(module, "__spec__", None), "origin", None)
        raw_file = getattr(module, "__file__", None)
        loader = getattr(module, "__loader__", None)
        try:
            origin = Path(str(raw_origin)).resolve(strict=True)
            module_file = Path(str(raw_file)).resolve(strict=True)
        except (OSError, RuntimeError, ValueError) as exc:
            raise FaultCampaignError(
                f"campaign control module origin is invalid: {module_name}"
            ) from exc
        if origin != expected or module_file != expected:
            raise FaultCampaignError(
                f"campaign control module origin mismatch: {module_name}"
            )
        if not isinstance(loader, importlib.machinery.SourceFileLoader):
            raise FaultCampaignError(
                f"campaign control module loader is not source-backed: {module_name}"
            )
        source_sha256 = file_sha256(expected)
        if source_sha256 != control_hashes.get(relative):
            raise FaultCampaignError(
                f"campaign control module source is not entry-pinned: {module_name}"
            )
        loadable_qualnames = _source_loadable_qualnames(expected)
        compiled = frozenset(
            value
            for value in _compiled_code_inventory(expected)
            if value[0] in loadable_qualnames
        )
        loaded = _loaded_code_inventory(module, expected)
        if not loaded or loaded != compiled:
            raise FaultCampaignError(
                f"campaign control module bytecode/source mismatch: {module_name}"
            )
        cached = getattr(module, "__cached__", None)
        cached_path = Path(cached).resolve() if cached else None
        modules[module_name] = {
            "source_path": str(expected),
            "source_sha256": source_sha256,
            "loader": type(loader).__name__,
            "loaded_code_count": len(loaded),
            "loaded_code_digest": hfbtho_build_manifest.canonical_digest(
                sorted(loaded)
            ),
            "cached_path": str(cached_path) if cached_path is not None else "",
            "cached_sha256": (
                file_sha256(cached_path)
                if cached_path is not None and cached_path.is_file()
                else ""
            ),
        }
    compare_module = sys.modules.get("compare_thoout_observables")
    if (
        getattr(oracle, "hfbtho_build_manifest", None) is not hfbtho_build_manifest
        or getattr(gogny_truth_set, "hfbtho_build_manifest", None)
        is not hfbtho_build_manifest
        or not isinstance(compare_module, types.ModuleType)
        or getattr(oracle, "extract_last", None)
        is not getattr(compare_module, "extract_last", None)
        or getattr(oracle, "PATTERNS", None)
        is not getattr(compare_module, "PATTERNS", None)
    ):
        raise FaultCampaignError("campaign control module bindings are incoherent")
    return {
        "modules": modules,
        "digest": hfbtho_build_manifest.canonical_digest(modules),
    }


def runtime_environment_provenance(
    environment: dict[str, str],
    env_delta: dict[str, str],
    sanitized_keys: Iterable[str],
) -> dict[str, Any]:
    """Record only solver-relevant runtime settings and content digests."""

    relevant_keys = set(env_delta) | set(oracle.SAFE_AMBIENT_RUNTIME_ENV_KEYS)
    relevant_environment = {
        key: environment[key] for key in sorted(relevant_keys) if key in environment
    }
    complete_environment = dict(sorted(environment.items()))
    sorted_delta = dict(sorted(env_delta.items()))
    sorted_sanitized = sorted(sanitized_keys)
    return {
        "policy": "fault-campaign-explicit-allowlist-v1",
        "runtime_env_delta": sorted_delta,
        "runtime_env_delta_digest": hfbtho_build_manifest.canonical_digest(
            sorted_delta
        ),
        "runtime_environment": relevant_environment,
        # The displayed mapping stays allowlisted so result files do not expose
        # unrelated secrets.  The digest, count, and names cover the complete
        # environment actually supplied to subprocess.run.
        "runtime_environment_digest": hfbtho_build_manifest.canonical_digest(
            complete_environment
        ),
        "full_runtime_environment_digest": hfbtho_build_manifest.canonical_digest(
            complete_environment
        ),
        "runtime_environment_key_count": len(complete_environment),
        "full_runtime_environment_key_count": len(complete_environment),
        "runtime_environment_key_names_digest": (
            hfbtho_build_manifest.canonical_digest(sorted(complete_environment))
        ),
        "full_runtime_environment_key_names_digest": (
            hfbtho_build_manifest.canonical_digest(sorted(complete_environment))
        ),
        "runtime_environment_redacted_key_count": (
            len(complete_environment) - len(relevant_environment)
        ),
        "sanitized_ambient_hfbtho_key_count": len(sorted_sanitized),
        "sanitized_ambient_hfbtho_key_names_digest": (
            hfbtho_build_manifest.canonical_digest(sorted_sanitized)
        ),
    }


def artifact_tree_snapshot(
    root: Path, *, exclude: Iterable[str] = ()
) -> dict[str, Any]:
    """Capture a fail-closed content inventory for one completed run tree."""

    excluded = frozenset(Path(value).as_posix() for value in exclude)
    if root.is_symlink() or not root.is_dir():
        raise FaultCampaignError(f"evidence root is not a regular directory: {root}")
    files: dict[str, dict[str, Any]] = {}
    directories: list[str] = []
    for path in sorted(root.rglob("*"), key=lambda value: value.as_posix()):
        relative = path.relative_to(root).as_posix()
        if relative in excluded:
            continue
        if path.is_symlink():
            raise FaultCampaignError(f"evidence path is a symlink: {path}")
        if path.is_dir():
            directories.append(relative)
            continue
        if not path.is_file():
            raise FaultCampaignError(f"evidence path is not regular: {path}")
        stat = path.stat()
        files[relative] = {
            "sha256": file_sha256(path),
            "size": stat.st_size,
        }
    payload = {"directories": directories, "files": files}
    return {
        **payload,
        "file_count": len(files),
        "digest": hfbtho_build_manifest.canonical_digest(payload),
    }


def _atomic_write_json(path: Path, payload: dict[str, Any]) -> None:
    descriptor, temporary_raw = tempfile.mkstemp(
        prefix=f".{path.name}.", suffix=".tmp", dir=path.parent
    )
    temporary = Path(temporary_raw)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write(json.dumps(payload, indent=2, sort_keys=True) + "\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        directory_fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


_NAMELIST_GROUP_START_RE_TEMPLATE = r"(?im)^[ \t]*&{group}\b"
_NAMELIST_GROUP_END_RE = re.compile(r"(?m)/[ \t]*(?:!.*)?$")


def _namelist_group_span(text: str, group: str) -> tuple[int, int, int, int]:
    starts = list(
        re.finditer(
            _NAMELIST_GROUP_START_RE_TEMPLATE.format(group=re.escape(group)),
            text,
        )
    )
    if len(starts) != 1:
        raise FaultCampaignError(
            f"namelist group {group} cardinality is {len(starts)}, expected 1"
        )
    start = starts[0]
    end = _NAMELIST_GROUP_END_RE.search(text, start.end())
    if end is None:
        raise FaultCampaignError(f"namelist group {group} has no closing slash")
    next_group = re.search(r"(?im)^[ \t]*&[A-Za-z][A-Za-z0-9_]*\b", text[start.end() :])
    if next_group is not None and start.end() + next_group.start() < end.start():
        raise FaultCampaignError(f"namelist group {group} is not closed")
    return start.start(), start.end(), end.start(), end.end()


def transform_namelist_text(
    source_text: str, edits: Iterable[NamelistEdit]
) -> tuple[str, tuple[dict[str, Any], ...]]:
    """Apply exact group/key-aware edits and reject ambiguous transformations."""

    transformed = source_text
    reports: list[dict[str, Any]] = []
    seen_targets: set[tuple[str, str]] = set()
    for edit in edits:
        target = (edit.group.upper(), edit.key.lower())
        if target in seen_targets:
            raise FaultCampaignError(
                f"duplicate namelist edit target: {edit.group}.{edit.key}"
            )
        seen_targets.add(target)
        if edit.operation not in {"replace", "insert"}:
            raise FaultCampaignError(
                f"invalid namelist edit operation: {edit.operation}"
            )
        _, body_start, body_end, _ = _namelist_group_span(transformed, edit.group)
        body = transformed[body_start:body_end]
        key_re = re.compile(
            rf"(?im)(?P<prefix>\b{re.escape(edit.key)}\s*=\s*)"
            r"(?P<value>[^,/\n]+)"
        )
        matches = list(key_re.finditer(body))
        before_value = ""
        if edit.operation == "replace":
            if len(matches) != 1:
                raise FaultCampaignError(
                    f"namelist key {edit.group}.{edit.key} cardinality is "
                    f"{len(matches)}, expected 1"
                )
            match = matches[0]
            before_value = match.group("value").strip()
            absolute_start = body_start + match.start("value")
            absolute_end = body_start + match.end("value")
            transformed = (
                transformed[:absolute_start]
                + edit.value
                + transformed[absolute_end:]
            )
        else:
            if matches:
                raise FaultCampaignError(
                    f"insert target already exists: {edit.group}.{edit.key}"
                )
            prefix = transformed[:body_end]
            suffix = transformed[body_end:]
            if not prefix.rstrip():
                raise FaultCampaignError(f"empty namelist group: {edit.group}")
            separator = "" if prefix.rstrip().endswith(",") else ","
            transformed = (
                prefix.rstrip()
                + separator
                + f"\n {edit.key} = {edit.value} "
                + suffix
            )

        # Reparse after every mutation.  This catches accidental edits that
        # change group boundaries or introduce another assignment.
        _, check_start, check_end, _ = _namelist_group_span(transformed, edit.group)
        check_body = transformed[check_start:check_end]
        check_matches = list(key_re.finditer(check_body))
        if len(check_matches) != 1:
            raise FaultCampaignError(
                f"derived namelist key {edit.group}.{edit.key} cardinality is "
                f"{len(check_matches)}, expected 1"
            )
        actual_value = check_matches[0].group("value").strip()
        if actual_value != edit.value:
            raise FaultCampaignError(
                f"derived namelist value mismatch for {edit.group}.{edit.key}: "
                f"{actual_value!r} != {edit.value!r}"
            )
        reports.append(
            {
                "group": edit.group,
                "key": edit.key,
                "operation": edit.operation,
                "before": before_value,
                "after": edit.value,
                "source_cardinality": len(matches),
                "derived_cardinality": len(check_matches),
            }
        )
    return transformed, tuple(reports)


def derive_profile_namelist(
    *,
    profile: FaultFixtureProfile,
    case: oracle.CaseSpec,
    destination: Path,
) -> dict[str, Any]:
    """Create a read-only, hashed fixture input without touching its archive."""

    if profile.runner_kind != "integration" or profile.base_case != case.name:
        raise FaultCampaignError(
            f"profile/case mismatch: {profile.name}/{case.name}"
        )
    source = case.namelist.resolve(strict=True)
    destination = destination.resolve()
    reference_root = case.reference_dir.resolve(strict=True)
    if destination == reference_root or reference_root in destination.parents:
        raise FaultCampaignError(
            f"derived namelist must be outside archived reference: {destination}"
        )
    if destination.exists() or destination.is_symlink():
        raise FaultCampaignError(f"refusing to reuse derived namelist: {destination}")
    if not destination.parent.is_dir() or destination.parent.is_symlink():
        raise FaultCampaignError(
            f"derived namelist parent is not a regular directory: {destination.parent}"
        )
    if source.is_symlink() or not source.is_file():
        raise FaultCampaignError(f"archive namelist is not regular: {source}")
    source_sha256 = file_sha256(source)
    expected_source_sha256 = case.hashes.get("hfbtho_NAMELIST.dat", "")
    if source_sha256 != expected_source_sha256:
        raise FaultCampaignError(f"archive namelist hash mismatch: {source}")
    source_text = source.read_text(encoding="utf-8", errors="strict")
    transformed, edit_reports = transform_namelist_text(
        source_text, profile.namelist_edits
    )
    descriptor, temporary_raw = tempfile.mkstemp(
        prefix=f".{destination.name}.", suffix=".tmp", dir=destination.parent
    )
    temporary = Path(temporary_raw)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="") as handle:
            handle.write(transformed)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, destination)
        destination.chmod(destination.stat().st_mode & ~0o222)
    except BaseException:
        temporary.unlink(missing_ok=True)
        destination.unlink(missing_ok=True)
        raise
    derived_sha256 = file_sha256(destination)
    source_after_sha256 = file_sha256(source)
    if source_after_sha256 != source_sha256:
        raise FaultCampaignError(f"archive namelist changed during derivation: {source}")
    if destination.stat().st_mode & 0o222:
        raise FaultCampaignError(f"derived namelist is writable: {destination}")
    return {
        "profile": profile.name,
        "base_case": case.name,
        "base_path": str(source),
        "base_sha256": source_sha256,
        "derived_path": str(destination),
        "derived_sha256": derived_sha256,
        "derived_size": destination.stat().st_size,
        "read_only": True,
        "edits": list(edit_reports),
        "edit_digest": hfbtho_build_manifest.canonical_digest(edit_reports),
    }


def profile_run_environment(
    profile: FaultFixtureProfile | None,
    *,
    role: str,
    mode: str = "auto",
    audit_path: Path | None = None,
    spec: FaultSpec | None = None,
    ambient: dict[str, str] | None = None,
) -> tuple[dict[str, str], dict[str, str], tuple[str, ...]]:
    """Build a role-specific environment and prove force-owner isolation.

    ``profile=None`` is the explicit single-case diagnostic contract.  It uses
    the same force-GPU workload selection as an integration certification
    profile, but does not add profile-specific feature switches.  Keeping the
    diagnostic path here prevents a normally CPU-planned case (notably Cr50)
    from producing a clean CPU control that is mislabeled as a GPU control.
    """

    if role == "cpu_control":
        delta = gogny_truth_set.mode_env("cpu-gogny")
        delta["HFBTHO_GPU_MODE"] = "off"
    elif role in {"gpu_control", "gpu_injected"}:
        if profile is not None and profile.runner_kind != "integration":
            raise FaultCampaignError(
                "force-GPU environment requires integration profile"
            )
        if mode not in {"auto", "required"}:
            raise FaultCampaignError(f"invalid GPU mode: {mode}")
        delta = gogny_truth_set.mode_env("gpu-default")
        if profile is not None:
            delta.update(profile.gpu_environment)
        delta.update(
            {
                "HFBTHO_GPU_MODE": mode,
                GPU_WORKLOAD_FORCE_OWNER_ENV: GPU_WORKLOAD_FORCE_GPU_VALUE,
            }
        )
        if audit_path is None:
            raise FaultCampaignError("GPU integration run requires an audit path")
        delta["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path.resolve())
        if role == "gpu_injected":
            if spec is None or (
                profile is not None and spec not in profile.specs
            ):
                raise FaultCampaignError("fault is not assigned to integration profile")
            delta[FAULT_ENV_STAGE] = spec.stage
            delta[FAULT_ENV_OCCURRENCE] = str(spec.occurrence)
        elif spec is not None:
            raise FaultCampaignError("clean GPU control cannot carry a fault selector")
    elif role == "native_harness":
        if (
            profile is None
            or profile.runner_kind != "native_harness"
            or spec not in profile.specs
        ):
            raise FaultCampaignError("invalid native harness profile/spec")
        if mode not in {"auto", "required"} or audit_path is None:
            raise FaultCampaignError("native harness requires mode and audit path")
        delta = {
            "HFBTHO_GPU_MODE": mode,
            "HFBTHO_GPU_AUDIT_FILE": str(audit_path.resolve()),
            FAULT_ENV_STAGE: spec.stage,
            FAULT_ENV_OCCURRENCE: str(spec.occurrence),
        }
    else:
        raise FaultCampaignError(f"invalid campaign environment role: {role}")
    delta["OMP_NUM_THREADS"] = oracle.ORACLE_OMP_NUM_THREADS
    environment, sanitized = gogny_truth_set.sanitized_run_environment(
        delta, ambient=ambient
    )
    if role == "cpu_control":
        cpu_clamp_keys = set(gogny_truth_set.mode_env("cpu-gogny"))
        profile_gpu_environment = (
            profile.gpu_environment if profile is not None else {}
        )
        forbidden = {
            GPU_WORKLOAD_FORCE_OWNER_ENV,
            FAULT_ENV_STAGE,
            FAULT_ENV_OCCURRENCE,
            "HFBTHO_GPU_AUDIT_FILE",
            *(
                key
                for key in profile_gpu_environment
                if key not in cpu_clamp_keys
            ),
        }
        leaked = sorted(key for key in forbidden if key in environment)
        if leaked:
            raise FaultCampaignError(
                "CPU control retained GPU-only environment: " + ",".join(leaked)
            )
    elif role.startswith("gpu_"):
        if environment.get(GPU_WORKLOAD_FORCE_OWNER_ENV) != "gpu":
            raise FaultCampaignError("integration GPU run is not force-owned")
    elif GPU_WORKLOAD_FORCE_OWNER_ENV in environment:
        raise FaultCampaignError("native harness must not emulate workload ownership")
    return environment, delta, sanitized


def parse_named_iteration_rows(path: Path) -> list[dict[str, Any]]:
    """Attach each comparable numeric row to its independent named phase."""

    if not path.exists():
        return []
    if path.is_symlink() or not path.is_file():
        raise FaultCampaignError(f"trajectory channel is not regular: {path}")
    try:
        phases = oracle.parse_named_phases(path)
        raw_rows = gogny_truth_set.raw_iteration_rows(path)
    except (OSError, UnicodeError, oracle.OracleError) as exc:
        raise FaultCampaignError(f"cannot parse trajectory channel {path}: {exc}") from exc
    phase_row_count = sum(int(phase.get("row_count", 0)) for phase in phases)
    if phase_row_count != len(raw_rows):
        raise FaultCampaignError(
            f"trajectory phase/row count mismatch in {path}: "
            f"{phase_row_count} != {len(raw_rows)}"
        )
    records: list[dict[str, Any]] = []
    raw_index = 0
    for phase_index, phase in enumerate(phases):
        labels = list(phase.get("row_labels", []))
        for phase_row_index, expected_label in enumerate(labels):
            try:
                comparable = oracle._comparable_iteration_row(  # type: ignore[attr-defined]
                    raw_rows[raw_index]
                )
            except (IndexError, ValueError, oracle.OracleError) as exc:
                raise FaultCampaignError(
                    f"malformed trajectory row {raw_index} in {path}: {exc}"
                ) from exc
            if comparable["label"] != expected_label:
                raise FaultCampaignError(
                    f"named phase label mismatch in {path}: "
                    f"{comparable['label']} != {expected_label}"
                )
            values = list(comparable["values"])
            if not all(math.isfinite(float(value)) for value in values):
                raise FaultCampaignError(
                    f"non-finite trajectory value in {path} row {raw_index}"
                )
            records.append(
                {
                    "phase_index": phase_index,
                    "phase": phase.get("phase"),
                    "basis": phase.get("basis"),
                    "stage": phase.get("stage"),
                    "stage_constrained": phase.get("stage_constrained"),
                    "phase_row_index": phase_row_index,
                    "row_index": raw_index,
                    "label": comparable["label"],
                    "iteration": comparable["iteration"],
                    "mixing_label": comparable["mixing_label"],
                    "shape": comparable["shape"],
                    "values": values,
                }
            )
            raw_index += 1
    return records


def compare_named_iteration_prefix(
    reference_path: Path,
    candidate_path: Path,
    *,
    allow_empty: bool,
    minimum_rows: int = 1,
    require_complete: bool = False,
    abs_tol: float = oracle.DEFAULT_ROW_NUMERIC_TOL,
) -> dict[str, Any]:
    """Compare a complete bounded trajectory or a fail-stop row prefix."""

    try:
        reference = parse_named_iteration_rows(reference_path)
        candidate = parse_named_iteration_rows(candidate_path)
    except FaultCampaignError as exc:
        return {
            "passed": False,
            "reason": str(exc),
            "reference_rows": 0,
            "candidate_rows": 0,
            "numeric_tolerance": abs_tol,
        }
    mismatches: list[str] = []
    if not reference:
        mismatches.append("reference_has_no_named_iteration_rows")
    if not candidate and not allow_empty:
        mismatches.append("candidate_zero_rows_not_pre_row_selector")
    if len(candidate) < minimum_rows:
        mismatches.append(
            f"candidate_rows_below_minimum:{len(candidate)}<{minimum_rows}"
        )
    if len(candidate) > len(reference):
        mismatches.append(
            f"candidate_has_extra_rows:{len(candidate)}>{len(reference)}"
        )
    if require_complete and len(candidate) != len(reference):
        mismatches.append(
            f"bounded_control_row_count_mismatch:{len(reference)}!={len(candidate)}"
        )
    comparison = oracle.compare_payload(
        reference[: len(candidate)], candidate, abs_tol=abs_tol
    )
    if not comparison.get("passed"):
        mismatches.extend(str(value) for value in comparison.get("mismatches", ()))
    passed = not mismatches
    return {
        "passed": passed,
        "reason": "" if passed else mismatches[0],
        "reference_rows": len(reference),
        "candidate_rows": len(candidate),
        "compared_rows": min(len(reference), len(candidate)),
        "require_complete": require_complete,
        "allow_empty": allow_empty,
        "minimum_rows": minimum_rows,
        "numeric_tolerance": abs_tol,
        "max_abs_diff": comparison.get("max_abs_diff", math.inf),
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
    }


def compare_bounded_trajectory_channels(
    reference_root: Path,
    candidate_root: Path,
    *,
    allow_empty: bool,
    minimum_rows: int,
    require_complete: bool,
) -> dict[str, Any]:
    """Keep hfbtho.out and thoout.dat as separate trajectory authorities."""

    channels = {
        name: compare_named_iteration_prefix(
            reference_root / name,
            candidate_root / name,
            allow_empty=allow_empty,
            minimum_rows=minimum_rows,
            require_complete=require_complete,
            abs_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
        )
        for name in oracle.STANDARD_ARTIFACTS
    }
    return {
        "passed": all(result["passed"] for result in channels.values()),
        "channels": channels,
        "numeric_tolerance": oracle.DEFAULT_ROW_NUMERIC_TOL,
        "comparison": "named_phase_complete" if require_complete else "named_phase_prefix",
    }


def compare_injected_trajectory_prefixes(
    *,
    cpu_control_root: Path,
    gpu_control_root: Path,
    injected_root: Path,
    profile: FaultFixtureProfile,
    spec: FaultSpec,
    require_complete: bool = False,
) -> dict[str, Any]:
    """Require injected rows to be the same prefix of both clean controls."""

    if spec not in profile.specs:
        raise FaultCampaignError(f"fault is not assigned to profile {profile.name}")
    pre_row = spec in profile.pre_row_specs
    minimum = 0 if pre_row else profile.minimum_late_prefix_rows
    cpu = compare_bounded_trajectory_channels(
        cpu_control_root,
        injected_root,
        allow_empty=pre_row and not require_complete,
        minimum_rows=minimum,
        require_complete=require_complete,
    )
    gpu = compare_bounded_trajectory_channels(
        gpu_control_root,
        injected_root,
        allow_empty=pre_row and not require_complete,
        minimum_rows=minimum,
        require_complete=require_complete,
    )
    return {
        "passed": bool(cpu["passed"] and gpu["passed"]),
        "profile": profile.name,
        "selector": f"{spec.stage}:{spec.occurrence}",
        "pre_row_selector": pre_row,
        "minimum_rows": minimum,
        "require_complete": require_complete,
        "cpu_control_prefix": cpu,
        "gpu_control_prefix": gpu,
    }


def profile_provenance(profile: FaultFixtureProfile) -> dict[str, Any]:
    payload = {
        "name": profile.name,
        "runner_kind": profile.runner_kind,
        "base_case": profile.base_case,
        "namelist_edits": [asdict(edit) for edit in profile.namelist_edits],
        "gpu_env": dict(profile.gpu_env),
        "control_mode": profile.control_mode,
        "specs": [f"{spec.stage}:{spec.occurrence}" for spec in profile.specs],
        "pre_row_specs": sorted(
            f"{spec.stage}:{spec.occurrence}" for spec in profile.pre_row_specs
        ),
        "minimum_late_prefix_rows": profile.minimum_late_prefix_rows,
        "allowed_control_fallbacks": [
            list(value) for value in profile.allowed_control_fallbacks
        ],
    }
    return {
        **payload,
        "profile_sha256": hfbtho_build_manifest.canonical_digest(payload),
    }


_NATIVE_HARNESS_INVARIANTS = frozenset(
    (
        "real_wel_snapshot_entrypoint",
        "host_sentinels_unchanged_on_failure",
        "density_field_rkak_brin_tokens_unchanged_on_failure",
        "staged_failures_retain_device_publication_authority",
        "async_quarantine_revokes_device_publication_authority",
        "fresh_subprocess_per_selector_mode",
        "no_cuda_call_after_async_trap",
        "checked_policy_error_stop",
    )
)


def validate_native_harness_contract(
    executable: Path | None,
    attestation_path: Path | None,
    *,
    profile: FaultFixtureProfile | None = None,
    production_build: dict[str, Any] | None = None,
    attested_path_base: Path | None = None,
) -> dict[str, Any]:
    """Bind a native fixture executable to a reviewed build attestation."""

    selected = profile or next(
        value
        for value in CERTIFICATION_PROFILES
        if value.runner_kind == "native_harness"
    )
    reasons: list[str] = []
    payload: dict[str, Any] = {}
    executable_path = executable.resolve() if executable is not None else None
    attestation = attestation_path.resolve() if attestation_path is not None else None
    if executable_path is None:
        reasons.append("native_harness_executable_absent")
    elif executable_path.is_symlink() or not executable_path.is_file():
        reasons.append("native_harness_executable_not_regular")
    elif not os.access(executable_path, os.X_OK):
        reasons.append("native_harness_executable_not_executable")
    if attestation is None:
        reasons.append("native_harness_attestation_absent")
    elif attestation.is_symlink() or not attestation.is_file():
        reasons.append("native_harness_attestation_not_regular")
    else:
        try:
            loaded = json.loads(attestation.read_text(encoding="utf-8", errors="strict"))
            if not isinstance(loaded, dict):
                raise ValueError("attestation must be a JSON object")
            payload = loaded
        except (OSError, UnicodeError, json.JSONDecodeError, ValueError) as exc:
            reasons.append(f"native_harness_attestation_malformed:{exc}")
    expected_selectors = [
        f"{spec.stage}:{spec.occurrence}" for spec in selected.specs
    ]
    if expected_selectors != list(NATIVE_HARNESS_SELECTORS):
        reasons.append("native_harness_profile_selector_contract_mismatch")
    if payload:
        exact_keys = {
            "schema",
            "profile",
            "runner_kind",
            "selectors",
            "token_contracts",
            "authority_contracts",
            "transaction_entrypoint",
            "invariants",
            "source",
            "source_sha256",
            "executable",
            "executable_sha256",
            "build_flavor",
            "production_static_library",
            "production_static_library_sha256",
            "production_object_set_sha256",
            "production_objects",
            "compile_config_sha256",
            "link_config_sha256",
        }
        if set(payload) != exact_keys:
            reasons.append("native_harness_attestation_key_set_mismatch")
        expected_scalars = {
            "schema": NATIVE_HARNESS_SCHEMA,
            "profile": selected.name,
            "runner_kind": "native_harness",
            "transaction_entrypoint": (
                "gpu_state_snapshot_wel_pre_hfbdiag_to_host"
            ),
        }
        for key, expected in expected_scalars.items():
            if payload.get(key) != expected:
                reasons.append(f"native_harness_attestation_{key}_mismatch")
        if payload.get("selectors") != expected_selectors:
            reasons.append("native_harness_attestation_selectors_mismatch")
        if payload.get("token_contracts") != NATIVE_HARNESS_TOKEN_CONTRACTS:
            reasons.append("native_harness_attestation_token_contracts_mismatch")
        if payload.get("authority_contracts") != NATIVE_HARNESS_AUTHORITY_CONTRACTS:
            reasons.append("native_harness_attestation_authority_contracts_mismatch")
        invariants = payload.get("invariants")
        if not isinstance(invariants, list) or set(invariants) != set(
            _NATIVE_HARNESS_INVARIANTS
        ):
            reasons.append("native_harness_attestation_invariants_mismatch")
        source_sha256 = str(payload.get("source_sha256", ""))
        if re.fullmatch(r"[0-9a-f]{64}", source_sha256) is None:
            reasons.append("native_harness_attestation_source_hash_invalid")
        path_base = (
            attested_path_base.resolve(strict=True)
            if attested_path_base is not None
            else attestation.parent.resolve(strict=True)
        )

        def resolve_attested_path(raw: object) -> Path | None:
            if not isinstance(raw, str) or not raw:
                return None
            candidate = Path(raw)
            return (
                candidate.resolve()
                if candidate.is_absolute()
                else (path_base / candidate).resolve()
            )

        source_path = resolve_attested_path(payload.get("source"))
        expected_source = DEFAULT_NATIVE_HARNESS_SOURCE.resolve()
        if source_path != expected_source:
            reasons.append("native_harness_attestation_source_path_mismatch")
        elif source_path.is_symlink() or not source_path.is_file():
            reasons.append("native_harness_attestation_source_not_regular")
        elif file_sha256(source_path) != source_sha256:
            reasons.append("native_harness_attestation_source_hash_mismatch")
        attested_executable = resolve_attested_path(payload.get("executable"))
        if (
            attested_executable is None
            or attested_executable.is_symlink()
            or not attested_executable.is_file()
        ):
            reasons.append("native_harness_attestation_executable_not_regular")
        elif payload.get("executable_sha256") != file_sha256(attested_executable):
            reasons.append("native_harness_attestation_attested_executable_hash_mismatch")
        # A copied attestation deliberately continues to name the original
        # post-link executable.  ``attested_path_base`` opts into validating an
        # immutable campaign snapshot with the same attested content hash.
        if (
            attested_path_base is None
            and executable_path is not None
            and attested_executable != executable_path
        ):
            reasons.append("native_harness_attestation_executable_path_mismatch")
        if executable_path is not None and executable_path.is_file():
            actual_executable_sha256 = file_sha256(executable_path)
            if payload.get("executable_sha256") != actual_executable_sha256:
                reasons.append("native_harness_attestation_executable_hash_mismatch")
        archive_path = resolve_attested_path(payload.get("production_static_library"))
        if archive_path is None or archive_path.is_symlink() or not archive_path.is_file():
            reasons.append("native_harness_attestation_archive_not_regular")
        elif payload.get("production_static_library_sha256") != file_sha256(
            archive_path
        ):
            reasons.append("native_harness_attestation_archive_hash_mismatch")

        object_payload = payload.get("production_objects")
        normalized_objects: list[dict[str, str]] = []
        object_paths: list[Path] = []
        if not isinstance(object_payload, list) or not object_payload:
            reasons.append("native_harness_attestation_objects_invalid")
        else:
            for index, item in enumerate(object_payload):
                if not isinstance(item, dict) or set(item) != {"path", "sha256"}:
                    reasons.append(
                        f"native_harness_attestation_object_record_invalid:{index}"
                    )
                    continue
                object_path = resolve_attested_path(item.get("path"))
                object_hash = str(item.get("sha256", ""))
                if object_path is None or object_path.is_symlink() or not object_path.is_file():
                    reasons.append(
                        f"native_harness_attestation_object_not_regular:{index}"
                    )
                    continue
                if re.fullmatch(r"[0-9a-f]{64}", object_hash) is None or file_sha256(
                    object_path
                ) != object_hash:
                    reasons.append(
                        f"native_harness_attestation_object_hash_mismatch:{index}"
                    )
                    continue
                object_paths.append(object_path)
                normalized_objects.append(
                    {"path": str(item["path"]), "sha256": object_hash}
                )
            if len(object_paths) != len(set(object_paths)):
                reasons.append("native_harness_attestation_object_paths_duplicate")
            object_set_sha256 = hashlib.sha256(
                json.dumps(
                    normalized_objects,
                    sort_keys=True,
                    separators=(",", ":"),
                ).encode("utf-8")
            ).hexdigest()
            if payload.get("production_object_set_sha256") != object_set_sha256:
                reasons.append("native_harness_attestation_object_set_hash_mismatch")

        if production_build is None or production_build.get("status") != "verified":
            reasons.append("native_harness_production_build_unverified")
        else:
            build_flavor = production_build.get("build_flavor")
            if payload.get("build_flavor") != build_flavor:
                reasons.append("native_harness_attestation_build_flavor_mismatch")
            expected_build_root = (
                ROOT / "code" / "src" / "build" / str(build_flavor)
            ).resolve()
            expected_archive = (
                expected_build_root / "lib" / "libhfbtho_gpu.a"
            ).resolve()
            if archive_path != expected_archive:
                reasons.append("native_harness_attestation_archive_path_mismatch")
            expected_object_root = (expected_build_root / "obj").resolve()
            for index, object_path in enumerate(object_paths):
                try:
                    object_path.relative_to(expected_object_root)
                except ValueError:
                    reasons.append(
                        f"native_harness_attestation_object_path_mismatch:{index}"
                    )
                if object_path.suffix != ".o":
                    reasons.append(
                        f"native_harness_attestation_object_suffix_mismatch:{index}"
                    )
            manifest_path_raw = production_build.get("manifest_path")
            try:
                build_manifest_path = Path(str(manifest_path_raw)).resolve(strict=True)
                build_manifest = json.loads(
                    build_manifest_path.read_text(encoding="utf-8", errors="strict")
                )
            except (OSError, UnicodeError, json.JSONDecodeError, ValueError):
                reasons.append("native_harness_production_manifest_unreadable")
            else:
                if (
                    file_sha256(build_manifest_path)
                    != production_build.get("manifest_sha256")
                ):
                    reasons.append("native_harness_production_manifest_hash_mismatch")
                binding = build_manifest.get("build_binding", {})
                if not isinstance(binding, dict):
                    reasons.append("native_harness_production_binding_invalid")
                else:
                    if payload.get("compile_config_sha256") != binding.get(
                        "compile_state_sha256"
                    ):
                        reasons.append("native_harness_compile_config_hash_mismatch")
                    if payload.get("link_config_sha256") != binding.get(
                        "link_state_sha256"
                    ):
                        reasons.append("native_harness_link_config_hash_mismatch")
    passed = not reasons
    return {
        "passed": passed,
        "reasons": reasons,
        "profile": selected.name,
        "selectors": expected_selectors,
        "executable": str(executable_path) if executable_path is not None else "",
        "executable_sha256": (
            file_sha256(executable_path)
            if executable_path is not None and executable_path.is_file()
            else ""
        ),
        "attestation_path": str(attestation) if attestation is not None else "",
        "attestation_sha256": (
            file_sha256(attestation)
            if attestation is not None and attestation.is_file()
            else ""
        ),
        "attestation": payload,
    }


def validate_native_harness_runtime_attestation(
    path: Path,
    *,
    profile: FaultFixtureProfile,
    spec: FaultSpec,
    mode: str,
) -> dict[str, Any]:
    """Validate mutation and authority invariants emitted by one harness run."""

    if path.is_symlink() or not path.is_file():
        return {"passed": False, "reason": "runtime_attestation_absent"}
    try:
        payload = json.loads(path.read_text(encoding="utf-8", errors="strict"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        return {"passed": False, "reason": f"runtime_attestation_malformed:{exc}"}
    failure_reason = NATIVE_HARNESS_FAILURE_REASONS.get(spec.stage)
    selector_id = f"{spec.stage}:{spec.occurrence}"
    authority_contract = NATIVE_HARNESS_AUTHORITY_CONTRACTS.get(selector_id)
    if failure_reason is None or authority_contract is None or spec.occurrence != 1:
        return {
            "passed": False,
            "reason": "runtime_attestation_selector_not_in_native_contract",
            "mismatches": ["selector_not_in_native_contract"],
            "payload": payload,
            "sha256": file_sha256(path),
        }
    expected = {
        "schema": NATIVE_HARNESS_SCHEMA,
        "profile": profile.name,
        "selectors": list(NATIVE_HARNESS_SELECTORS),
        "selector": spec.stage,
        "occurrence": spec.occurrence,
        "mode": mode,
        "transaction_entrypoint": "gpu_state_snapshot_wel_pre_hfbdiag_to_host",
        "failure_observed": True,
        "device_snapshot_used": True,
        "host_sentinels_unchanged": True,
        "publication_tokens_unchanged": True,
        "failure_reason": failure_reason,
        "policy_owner": "no_valid_owner",
        "checked_error_stop": 1,
        "fresh_subprocess": True,
        "post_fault_cuda_call_count": 0,
        "token_contracts": NATIVE_HARNESS_TOKEN_CONTRACTS,
        "authority_contracts": NATIVE_HARNESS_AUTHORITY_CONTRACTS,
        "selected_authority_contract": authority_contract,
    }
    mismatches = [
        f"{key}:{payload.get(key)!r}!={value!r}"
        for key, value in expected.items()
        if payload.get(key) != value
    ]
    exact_keys = set(expected) | {
        "host_sentinel_sha256_before",
        "host_sentinel_sha256_after",
        "publication_tokens_before",
        "publication_tokens_after",
        "publication_authority_after",
    }
    if set(payload) != exact_keys:
        missing = sorted(exact_keys - set(payload))
        extra = sorted(set(payload) - exact_keys)
        if missing:
            mismatches.append("missing_keys:" + ",".join(missing))
        if extra:
            mismatches.append("unexpected_keys:" + ",".join(extra))
    before = payload.get("host_sentinel_sha256_before")
    after = payload.get("host_sentinel_sha256_after")
    if (
        re.fullmatch(r"[0-9a-f]{64}", str(before)) is None
        or before != after
    ):
        mismatches.append("host_sentinel_digest_mismatch")
    tokens_before = payload.get("publication_tokens_before")
    tokens_after = payload.get("publication_tokens_after")
    expected_token_names = set(NATIVE_HARNESS_TOKEN_CONTRACTS)
    if not isinstance(tokens_before, dict) or set(tokens_before) != expected_token_names:
        mismatches.append("publication_tokens_before_contract_mismatch")
    if not isinstance(tokens_after, dict) or set(tokens_after) != expected_token_names:
        mismatches.append("publication_tokens_after_contract_mismatch")
    if isinstance(tokens_before, dict) and isinstance(tokens_after, dict):
        for token_name in NATIVE_HARNESS_TOKEN_CONTRACTS:
            before_value = tokens_before.get(token_name)
            after_value = tokens_after.get(token_name)
            if (
                not isinstance(before_value, int)
                or isinstance(before_value, bool)
                or before_value < 1
                or after_value != before_value
            ):
                mismatches.append(f"publication_token_mismatch:{token_name}")
    authority_after = payload.get("publication_authority_after")
    authority_names = {"density", "field", "rkak", "brin"}
    expected_authority = authority_contract == "retained_after_staged_failure"
    if not isinstance(authority_after, dict) or set(authority_after) != authority_names:
        mismatches.append("publication_authority_contract_mismatch")
    elif any(
        not isinstance(authority_after[name], bool)
        or authority_after[name] is not expected_authority
        for name in authority_names
    ):
        mismatches.append("publication_authority_state_mismatch")
    return {
        "passed": not mismatches,
        "reason": "" if not mismatches else mismatches[0],
        "mismatches": mismatches,
        "payload": payload,
        "sha256": file_sha256(path),
    }


def parse_fault_spec(raw: str) -> FaultSpec:
    value = raw.strip()
    if not value:
        raise argparse.ArgumentTypeError("fault stage cannot be empty")
    stage, separator, occurrence_raw = value.rpartition(":")
    if not separator:
        stage = value
        occurrence = 1
    else:
        if not stage:
            raise argparse.ArgumentTypeError("fault stage cannot be empty")
        try:
            occurrence = int(occurrence_raw, 10)
        except ValueError as exc:
            raise argparse.ArgumentTypeError(
                f"fault occurrence must be an integer: {occurrence_raw!r}"
            ) from exc
    if occurrence <= 0:
        raise argparse.ArgumentTypeError("fault occurrence must be positive")
    if any(char.isspace() for char in stage) or "\x00" in stage:
        raise argparse.ArgumentTypeError("fault stage cannot contain whitespace or NUL")
    return FaultSpec(stage=stage, occurrence=occurrence)


def parse_fault_markers(text: str) -> tuple[FaultSpec, ...]:
    """Return only complete, canonical one-shot injection markers."""

    return tuple(
        FaultSpec(match.group("stage"), int(match.group("occurrence"), 10))
        for match in FAULT_MARKER_RE.finditer(text)
    )


def validate_fault_injection_marker(text: str, spec: FaultSpec) -> dict[str, Any]:
    """Require exactly one raw marker and one matching canonical parse."""

    markers = parse_fault_markers(text)
    raw_count = text.count(FAULT_MARKER)
    passed = raw_count == len(markers) == 1 and markers == (spec,)
    return {
        "passed": passed,
        "reason": "" if passed else "fault_injection_marker_invalid",
        "raw_marker_count": raw_count,
        "marker_count": len(markers),
        "markers": [asdict(marker) for marker in markers],
    }


def parse_stage_fallback_markers(text: str) -> tuple[StageFallbackMarker, ...]:
    """Parse only the exact policy marker flushed by the Fortran reporter."""

    return tuple(
        StageFallbackMarker(
            stage=match.group("stage"),
            species=match.group("species"),
            owner=match.group("owner"),
            status=match.group("status"),
            reason=match.group("reason"),
            iteration=int(match.group("iteration"), 10),
            host_state_valid=match.group("host_state_valid") == "T",
            must_stop=match.group("must_stop") == "T",
        )
        for match in STAGE_FALLBACK_MARKER_RE.finditer(text)
    )


def validate_policy_log_markers(
    records: Iterable[dict[str, Any]],
    combined_log: str,
    *,
    terminal_error_expected: bool,
    marker_exempt_events: Iterable[str] = (),
) -> dict[str, Any]:
    """Correlate every stage policy audit with its flushed stdout marker.

    ``gpu_runtime_policy_report_stage_fallback`` writes the JSONL event first,
    then emits and flushes this marker.  Fatal paths subsequently reach the
    program's exact ``ERROR STOP 1``.  Requiring both representations prevents
    an unrelated process failure from masquerading as a checked policy stop.
    """

    markers = parse_stage_fallback_markers(combined_log)
    raw_marker_count = combined_log.count(STAGE_FALLBACK_MARKER)
    if raw_marker_count != len(markers):
        return {
            "passed": False,
            "reason": "policy_log_marker_malformed",
            "raw_marker_count": raw_marker_count,
            "marker_count": len(markers),
            "markers": [asdict(marker) for marker in markers],
        }
    desired_status = "error" if terminal_error_expected else "fallback"
    exempt_events = {str(value).strip().lower() for value in marker_exempt_events}
    policy_records = [
        record
        for record in records
        if str(record.get("status", "")).strip().lower() == desired_status
        and str(record.get("event", "")).strip().lower() != "transfer"
        and str(record.get("event", "")).strip().lower() not in exempt_events
    ]
    expected = [
        StageFallbackMarker(
            stage=str(record.get("stage", "")).strip(),
            species=str(record.get("species", "")).strip(),
            owner=str(record.get("owner", "")).strip(),
            status=desired_status,
            reason=str(record.get("reason", "")).strip(),
            iteration=int(record.get("iteration", -1)),
            host_state_valid=(
                _host_owner_is_explicit(
                    record.get("owner"), str(record.get("stage", ""))
                )
                if desired_status == "fallback"
                else str(record.get("owner", "")).strip().lower()
                not in {"", "none", "invalid", "no_valid_owner"}
            ),
            must_stop=terminal_error_expected,
        )
        for record in policy_records
    ]
    if list(markers) != expected:
        return {
            "passed": False,
            "reason": "policy_log_marker_audit_mismatch",
            "raw_marker_count": raw_marker_count,
            "marker_count": len(markers),
            "markers": [asdict(marker) for marker in markers],
            "expected_markers": [asdict(marker) for marker in expected],
        }
    return {
        "passed": True,
        "reason": "",
        "raw_marker_count": raw_marker_count,
        "marker_count": len(markers),
        "markers": [asdict(marker) for marker in markers],
        "expected_markers": [asdict(marker) for marker in expected],
    }


def validate_checked_termination(
    *,
    return_code: int,
    combined_log: str,
    policy_log_result: dict[str, Any],
    terminal_error_expected: bool,
    policy_marker_required: bool = True,
) -> dict[str, Any]:
    """Tie an exact checked stop to the exact terminal policy markers."""

    exact_count = len(CHECKED_STOP_RE.findall(combined_log))
    raw_count = len(RAW_CHECKED_STOP_RE.findall(combined_log))
    if terminal_error_expected:
        policy_markers = policy_log_result.get("markers", [])
        if return_code != CHECKED_FAILURE_RETURN_CODE:
            reason = "checked_stop_return_code_invalid"
        elif raw_count != 1 or exact_count != 1:
            reason = "checked_stop_marker_invalid"
        elif not bool(policy_log_result.get("passed")):
            reason = "checked_stop_policy_marker_missing"
        elif policy_marker_required and not policy_markers:
            reason = "checked_stop_policy_marker_missing"
        elif not policy_marker_required and policy_markers:
            reason = "checked_stop_unexpected_policy_marker"
        elif any(
            not isinstance(marker, dict)
            or marker.get("status") != "error"
            or marker.get("must_stop") is not True
            for marker in policy_markers
        ):
            reason = "checked_stop_policy_marker_not_terminal"
        else:
            reason = ""
    else:
        reason = (
            "" if raw_count == 0 and exact_count == 0 else "unexpected_checked_stop"
        )
    return {
        "passed": not reason,
        "reason": reason,
        "raw_marker_count": raw_count,
        "marker_count": exact_count,
    }


def classify_controlled_termination(
    return_code: int, combined_log: str
) -> tuple[bool, tuple[str, ...]]:
    """Classify solver termination without rejecting normal ``ERROR STOP``.

    A checked fail-closed path normally exits with status 1 and may emit an
    ``ERROR STOP`` backtrace.  That remains controlled.  Runtime-I/O failures,
    fatal signals, core dumps, and signal-style process return codes are never
    valid evidence for a transaction-fault campaign.
    """

    markers: list[str] = []
    if return_code < 0:
        markers.append(f"signal_return_code:{-return_code}")
    elif return_code in SIGNAL_STYLE_RETURN_CODES:
        markers.append(f"signal_style_return_code:{return_code}")
    elif return_code not in {0, CHECKED_FAILURE_RETURN_CODE}:
        markers.append(f"unexpected_return_code:{return_code}")
    for label, pattern in UNCONTROLLED_TERMINATION_PATTERNS:
        if pattern.search(combined_log):
            markers.append(label)
    checked_stop_count = len(CHECKED_STOP_RE.findall(combined_log))
    raw_checked_stop_count = len(RAW_CHECKED_STOP_RE.findall(combined_log))
    if return_code == CHECKED_FAILURE_RETURN_CODE:
        if checked_stop_count != 1 or raw_checked_stop_count != 1:
            markers.append("canonical_checked_stop_missing")
    elif raw_checked_stop_count or checked_stop_count:
        markers.append("unexpected_checked_stop_marker")
    unique = tuple(dict.fromkeys(markers))
    return not unique, unique


def source_fault_selector_inventory(root: Path = ROOT) -> tuple[str, ...]:
    """Extract every source-declared selector, including dynamic wrappers.

    Selector strings passed through the HFBdiag solver-info and serialized
    Gogny completion wrappers are not direct injector arguments, so those two
    checked wrappers have explicit resolvers.  A selector absent from this
    inventory cannot be certified merely because it was supplied on the CLI.
    """

    relative_inputs = sorted(
        hfbtho_build_manifest.COMMON_COMPILED_INPUTS
        | hfbtho_build_manifest.GPU_COMPILED_INPUTS
    )
    selectors: set[str] = set()
    for relative in relative_inputs:
        path = root / relative
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="strict")
        selectors.update(_DIRECT_FAULT_SELECTOR_RE.findall(text))
        for resolver in _DYNAMIC_FAULT_SELECTOR_RESOLVERS:
            selectors.update(resolver.findall(text))
    return tuple(sorted(selectors))


def fault_category(spec: FaultSpec) -> str:
    stage = spec.stage.lower()
    if "allocation" in stage:
        return "allocation"
    if stage.endswith("h2d") or ".h2d" in stage:
        return "h2d"
    if stage.endswith("d2h") or ".d2h" in stage:
        return "d2h"
    if stage.endswith("d2d") or ".d2d" in stage:
        return "d2d"
    if "async" in stage:
        return "async_completion"
    if any(token in stage for token in ("launch", "memset", ".zero")):
        return "launch"
    return "other"


def fault_inventory_payload(
    specs: Iterable[FaultSpec],
    *,
    case_name: str,
    modes: Iterable[str],
    keep_going: bool,
) -> dict[str, Any]:
    selected = tuple(specs)
    source_selectors = source_fault_selector_inventory()
    source_set = set(source_selectors)
    default_specs = tuple(parse_fault_spec(value) for value in DEFAULT_FAULTS)
    non_run5_specs = tuple(parse_fault_spec(value) for value in NON_RUN5_FAULTS)
    deferred_specs = tuple(
        parse_fault_spec(value) for value in DEFERRED_UNREACHABLE_FAULTS
    )
    certification_specs = tuple(
        spec for profile in CERTIFICATION_PROFILES for spec in profile.specs
    )
    certification_set = {
        (value.stage, value.occurrence) for value in certification_specs
    }
    selected_set = {(value.stage, value.occurrence) for value in selected}
    non_run5_set = {(value.stage, value.occurrence) for value in non_run5_specs}
    deferred_set = {(value.stage, value.occurrence) for value in deferred_specs}
    assigned_selectors = {value.stage for value in certification_specs}
    deferred_selectors = {value.stage for value in deferred_specs}
    uncovered = sorted(source_set - assigned_selectors - deferred_selectors)
    unknown_selected = sorted({value.stage for value in selected} - source_set)
    duplicate_specs = len(selected_set) != len(selected)
    mode_tuple = tuple(modes)
    full_m0_selection = (
        selected_set == certification_set
        and len(selected) == len(certification_specs) == len(CERTIFICATION_FAULTS)
        and set(mode_tuple) == {"auto", "required"}
        and len(mode_tuple) == 2
    )
    comprehensive_source_selection = (
        not unknown_selected
        and {value.stage for value in selected} == source_set
        and not uncovered
        and not duplicate_specs
    )
    entries = []
    for selector in source_selectors:
        default_occurrences = sorted(
            value.occurrence for value in default_specs if value.stage == selector
        )
        non_run5_occurrences = sorted(
            value.occurrence for value in non_run5_specs if value.stage == selector
        )
        profile_assignments = [
            {
                "profile": profile.name,
                "runner_kind": profile.runner_kind,
                "occurrences": sorted(
                    spec.occurrence
                    for spec in profile.specs
                    if spec.stage == selector
                ),
            }
            for profile in CERTIFICATION_PROFILES
            if any(spec.stage == selector for spec in profile.specs)
        ]
        deferred_occurrences = sorted(
            value.occurrence for value in deferred_specs if value.stage == selector
        )
        if profile_assignments:
            reachability = "bounded_profile_assigned"
        elif deferred_occurrences:
            reachability = "deferred_unreachable"
        else:
            reachability = "source_declared_unassigned"
        entries.append(
            {
                "selector": selector,
                "reachability": reachability,
                "default_occurrences": default_occurrences,
                "non_run5_occurrences": non_run5_occurrences,
                "profile_assignments": profile_assignments,
                "deferred_occurrences": deferred_occurrences,
                "deferred_reason": (
                    DEFERRED_UNREACHABLE_FAULT_REASON
                    if deferred_occurrences
                    else ""
                ),
                "deferred_blocker": (
                    DEFERRED_UNREACHABLE_FAULT_BLOCKER
                    if deferred_occurrences
                    else ""
                ),
                "selected_occurrences": sorted(
                    value.occurrence for value in selected if value.stage == selector
                ),
            }
        )
    return {
        "source_selector_count": len(source_selectors),
        "source_selectors": list(source_selectors),
        "entries": entries,
        "selected_specs": [f"{value.stage}:{value.occurrence}" for value in selected],
        "selected_spec_count": len(selected),
        "selected_unique_selector_count": len({value.stage for value in selected}),
        "default_m0_specs": list(DEFAULT_FAULTS),
        "non_run5_specs": list(NON_RUN5_FAULTS),
        "deferred_unreachable_specs": list(DEFERRED_UNREACHABLE_FAULTS),
        "deferred_unreachable_reason": DEFERRED_UNREACHABLE_FAULT_REASON,
        "deferred_unreachable_blocker": DEFERRED_UNREACHABLE_FAULT_BLOCKER,
        "native_harness_specs": list(WEL_SNAPSHOT_FAULTS),
        "certification_specs": list(CERTIFICATION_FAULTS),
        "certification_profile_partition": validate_certification_profile_partition(),
        "accounted_fault_specs": list(ACCOUNTED_FAULTS),
        "accounted_fault_spec_count": len(ACCOUNTED_FAULTS),
        "deferred_accounting_satisfied": bool(
            len(DEFERRED_UNREACHABLE_FAULTS) == 3
            and len(ACCOUNTED_FAULTS) == 38
            and not (certification_set & deferred_set)
            and certification_set | deferred_set
            == {
                (value.stage, value.occurrence)
                for value in _fault_specs(ACCOUNTED_FAULTS)
            }
        ),
        "uncovered_source_selectors": uncovered,
        "all_source_selectors_accounted": not uncovered,
        "unknown_selected_selectors": unknown_selected,
        "duplicate_selected_specs": duplicate_specs,
        "full_m0_selection": full_m0_selection,
        "full_m0_keep_going": bool(full_m0_selection and keep_going),
        "full_profile_selection": full_m0_selection,
        "full_profile_keep_going": bool(full_m0_selection and keep_going),
        "comprehensive_source_selection": comprehensive_source_selection,
        "selected_non_run5_specs": sorted(
            f"{stage}:{occurrence}" for stage, occurrence in selected_set & non_run5_set
        ),
        "selected_deferred_unreachable_specs": sorted(
            f"{stage}:{occurrence}" for stage, occurrence in selected_set & deferred_set
        ),
    }


def _host_owner_is_explicit(owner: object, stage: object) -> bool:
    normalized = str(owner).strip().lower()
    normalized_stage = str(stage).strip().lower()
    return normalized in RECOVERABLE_HOST_OWNERS.get(normalized_stage, frozenset())


def _device_commit(record: dict[str, Any]) -> bool:
    status = str(record.get("status", "")).strip().lower()
    owner = str(record.get("owner", "")).strip().lower()
    return (
        not bool(record.get("fallback", False))
        and status in oracle.GPU_AUDIT_DEVICE_COMMIT_STATUSES
        and (
            owner in oracle.GPU_AUDIT_DEVICE_COMMIT_OWNERS
            or owner == "aggregate_transaction"
        )
        and int(record.get("generation", -1)) > 0
    )


def _publication_commit(record: dict[str, Any]) -> bool:
    """Recognize an in-scope publication close independently of owner spelling."""

    return (
        not bool(record.get("fallback", False))
        and str(record.get("status", "")).strip().lower()
        in oracle.GPU_AUDIT_DEVICE_COMMIT_STATUSES
        and int(record.get("generation", -1)) > 0
    )


def _publication_key(record: dict[str, Any]) -> tuple[str, str, int, str, int]:
    return (
        str(record.get("event", "")),
        str(record.get("stage", "")),
        int(record.get("iteration", -1)),
        str(record.get("species", "")),
        int(record.get("generation", -1)),
    )


def _same_publication(
    lhs: tuple[str, str, int, str, int],
    rhs: tuple[str, str, int, str, int],
) -> bool:
    if lhs[:3] != rhs[:3] or lhs[4] != rhs[4]:
        return False
    return (
        lhs[3] == rhs[3]
        or lhs[3] in {"", "both", "aggregate"}
        or rhs[3]
        in {
            "",
            "both",
            "aggregate",
        }
    )


def _validate_normalized_auxiliary_transfer(
    records: list[dict[str, Any]],
    *,
    mode: str,
    error_record: dict[str, Any],
    required_contracts: Iterable[oracle.GPUStageContract] = (),
    trajectory_artifact: Path | None = None,
) -> dict[str, Any]:
    """Re-run the generic oracle after neutralizing one proven transfer error.

    A recoverable checked copy reports the low-level transfer failure followed
    immediately by the stage-level host fallback.  The generic validator must
    still inspect the complete backend/publication stream after that pair, so
    only the already schema-validated auxiliary record is normalized to an
    observation in a temporary copy.  The authoritative audit is never edited.
    """

    normalized: list[dict[str, Any]] = []
    for record in records:
        value = dict(record)
        if record is error_record:
            value.update(status="observed", fallback=False, fallback_reason="")
        normalized.append(value)
    with tempfile.TemporaryDirectory(prefix="hfbtho-fault-audit-") as temporary:
        path = Path(temporary) / "normalized.jsonl"
        path.write_text(
            "".join(json.dumps(record, sort_keys=True) + "\n" for record in normalized),
            encoding="utf-8",
        )
        return oracle.validate_gpu_audit_jsonl(
            path, mode, required_contracts, trajectory_artifact
        )


def _auxiliary_transfer_matches_fault(
    record: dict[str, Any],
    *,
    policy_record: dict[str, Any],
    spec: FaultSpec,
    mode: str,
) -> bool:
    contract = AUXILIARY_TRANSFER_CONTRACTS.get((spec.stage, spec.occurrence))
    if contract is None:
        return False
    phase_pattern, expected_direction, reason_pattern = contract
    policy_iteration = int(policy_record.get("iteration", -2))
    policy_generation = int(policy_record.get("generation", -2))
    transfer_iteration = int(record.get("iteration", -3))
    transfer_generation = int(record.get("generation", -3))
    transfer_species = str(record.get("species", ""))
    policy_species = str(policy_record.get("species", ""))
    return bool(
        record.get("event") == "transfer"
        and record.get("stage") == "transfer"
        and record.get("requested_mode") == mode
        and record.get("effective_mode") == mode
        and phase_pattern.fullmatch(str(record.get("phase", ""))) is not None
        and record.get("direction") == expected_direction
        and record.get("owner") == ("device" if expected_direction == "H2D" else "host")
        and transfer_iteration in {-1, policy_iteration}
        and transfer_generation in {-1, policy_generation}
        and transfer_species in {"", policy_species}
        and reason_pattern.fullmatch(str(record.get("reason", ""))) is not None
        and record.get("fallback") is False
        and not str(record.get("fallback_reason", ""))
    )


def _nested_finite_range_brout_propagation(
    *,
    records: list[dict[str, Any]],
    policy_record: dict[str, Any],
    mode: str,
    spec: FaultSpec,
) -> tuple[dict[str, Any] | None, str, bool]:
    """Validate the one legal enclosing error after a finite-range failure.

    ``gamdel_gogny`` reports the authoritative producer failure first.  When
    the enclosing resident-brout transaction is active, it next closes the
    source-named ``field_pack`` publication with an explicit abort and then
    emits exactly one ``brout`` propagation error.  A validation-only field
    failure with no outer publication retains the direct two-error chain.  The
    brout record is evidence for the same failed generation, not an
    independent fault.  Any deviation from these exact shapes remains an
    unexpected audit error.
    """

    try:
        policy_index = next(
            index for index, record in enumerate(records) if record is policy_record
        )
    except StopIteration:
        return None, "fault_audit_nested_policy_record_missing", True

    trailing_brout = [
        record
        for record in records[policy_index + 1 :]
        if "brout"
        in {
            str(record.get("event", "")).strip().lower(),
            str(record.get("stage", "")).strip().lower(),
        }
        and str(record.get("status", "")).strip().lower() in {"error", "fallback"}
    ]
    if not trailing_brout:
        return None, "fault_audit_nested_brout_missing", True
    if len(trailing_brout) != 1:
        return None, "fault_audit_nested_brout_error_count", True

    propagation = trailing_brout[0]
    propagation_index = next(
        index for index, record in enumerate(records) if record is propagation
    )
    field_pack_abort: dict[str, Any] | None = None
    expected_propagation_index = policy_index + 1
    if expected_propagation_index < len(records):
        candidate_abort = records[expected_propagation_index]
        if (
            str(candidate_abort.get("event", "")).strip().lower()
            == "field_pack"
            and str(candidate_abort.get("stage", "")).strip().lower()
            == "field_pack"
            and str(candidate_abort.get("status", "")).strip().lower()
            == "aborted"
        ):
            field_pack_abort = candidate_abort
            expected_propagation_index += 1
    if (
        propagation_index != expected_propagation_index
        or int(propagation.get("sequence", -1))
        != int(policy_record.get("sequence", -1))
        + (2 if field_pack_abort is not None else 1)
    ):
        return None, "fault_audit_nested_brout_not_immediate", True

    if field_pack_abort is not None:
        if (
            int(field_pack_abort.get("sequence", -1))
            != int(policy_record.get("sequence", -1)) + 1
            or str(field_pack_abort.get("phase", "")).strip()
            != "brout_transaction"
            or str(field_pack_abort.get("owner", "")).strip().lower()
            != "no_valid_owner"
            or field_pack_abort.get("requested_mode") != mode
            or field_pack_abort.get("effective_mode") != mode
            or bool(field_pack_abort.get("fallback", False))
            or bool(str(field_pack_abort.get("fallback_reason", "")).strip())
            or str(field_pack_abort.get("reason", "")).strip()
            != "brout_finite_range_producer_failed"
        ):
            return None, "fault_audit_nested_field_pack_abort_shape_invalid", True
        for key in ("iteration", "species", "generation"):
            if policy_record.get(key) != field_pack_abort.get(key):
                return (
                    None,
                    f"fault_audit_nested_field_pack_abort_{key}_mismatch",
                    True,
                )
        matching_outer_selections = [
            record
            for record in records[:policy_index]
            if (
                str(record.get("event", "")).strip().lower() == "field_pack"
                and str(record.get("stage", "")).strip().lower() == "field_pack"
                and str(record.get("status", "")).strip().lower() == "selected"
                and str(record.get("phase", "")).strip() == "brout_transaction"
                and "candidate"
                in str(record.get("owner", "")).strip().lower()
                and record.get("requested_mode") == mode
                and record.get("effective_mode") == mode
                and not bool(record.get("fallback", False))
                and all(
                    record.get(key) == field_pack_abort.get(key)
                    for key in ("iteration", "species", "generation")
                )
            )
        ]
        if len(matching_outer_selections) != 1:
            return None, "fault_audit_nested_field_pack_selection_count", True

    for record, expected_name in (
        (policy_record, "finite_range_field"),
        (propagation, "brout"),
    ):
        if (
            str(record.get("event", "")).strip().lower() != expected_name
            or str(record.get("stage", "")).strip().lower() != expected_name
            or str(record.get("status", "")).strip().lower() != "error"
            or str(record.get("owner", "")).strip().lower() != "no_valid_owner"
        ):
            return None, "fault_audit_nested_error_shape_invalid", True
        if record.get("requested_mode") != mode or record.get("effective_mode") != mode:
            return None, "fault_audit_nested_error_mode_mismatch", True
        if bool(record.get("fallback", False)) or bool(
            str(record.get("fallback_reason", "")).strip()
        ):
            return None, "fault_audit_nested_error_sets_fallback", True
        if not str(record.get("reason", "")).strip():
            return None, "fault_audit_nested_error_reason_missing", True

    expected_policy_reason = GOGNY_FAULT_POLICY_REASONS.get(spec.stage)
    if expected_policy_reason is None:
        return None, "fault_audit_nested_selector_contract_missing", True
    if str(policy_record.get("phase", "")).strip() != "finite_range_field":
        return None, "fault_audit_nested_field_phase_invalid", True
    if str(policy_record.get("reason", "")).strip() != expected_policy_reason:
        return None, "fault_audit_nested_field_reason_invalid", True
    if str(propagation.get("phase", "")).strip() != "brout":
        return None, "fault_audit_nested_brout_phase_invalid", True
    if (
        str(propagation.get("reason", "")).strip()
        != "brout_finite_range_producer_failed"
    ):
        return None, "fault_audit_nested_brout_reason_invalid", True

    for key in ("iteration", "species", "generation"):
        if policy_record.get(key) != propagation.get(key):
            return None, f"fault_audit_nested_error_{key}_mismatch", True

    all_errors = [
        record
        for record in records
        if str(record.get("status", "")).strip().lower() == "error"
    ]
    if all_errors != [policy_record, propagation]:
        return None, "fault_audit_nested_error_chain_not_exact", True
    if propagation_index != len(records) - 1:
        return None, "fault_audit_nested_brout_not_final", True
    return propagation, "", True


def validate_fault_audit(
    *,
    records: list[dict[str, Any]],
    base_result: dict[str, Any],
    mode: str,
    spec: FaultSpec,
    expected_outcome: str,
    case: oracle.CaseSpec,
    required_contracts: Iterable[oracle.GPUStageContract] = (),
    trajectory_artifact: Path | None = None,
) -> dict[str, Any]:
    """Apply fault-specific policy and publication proofs after schema parsing.

    The normal oracle remains fail-closed for every error.  Its
    ``audit_error_observed`` result is accepted here only as evidence that it
    parsed the complete JSONL stream and passed every per-record schema and
    backend-state check before observing the expected terminal error.
    """

    result: dict[str, Any] = {
        "status": "invalid",
        "passed": False,
        "reason": "",
        "base": base_result,
        "correlated_policy_record": {},
        "terminal_policy_record": {},
        "nested_propagation_record": {},
        "nested_propagation_observed": False,
        "publication_proof_valid": False,
        "host_publication_valid": False,
        "open_publications_at_policy": [],
        "post_policy_device_publications": [],
        "unexpected_fallback_sequences": [],
        "runtime_cpu_transition_valid": False,
        "runtime_cpu_transition_generation": None,
        "policy_marker_required": True,
    }
    terminal_error_expected = mode == "required" or expected_outcome == "fatal"
    base_reason = str(base_result.get("reason", ""))
    if not bool(base_result.get("passed")) and base_reason != "audit_error_observed":
        result["reason"] = f"fault_audit_base_invalid:{base_reason or 'unknown'}"
        return result
    if any(not bool(record.get("policy_valid", False)) for record in records):
        result["reason"] = "fault_audit_policy_invalid"
        return result
    selected_backend = [
        record
        for record in records
        if record.get("event") == "backend_selection"
        and record.get("status") == "selected"
        and record.get("backend_known") is True
        and record.get("backend_available") is True
        and record.get("backend_selected") is True
    ]
    if not selected_backend:
        result["reason"] = "fault_audit_backend_not_selected"
        return result

    contract = FAULT_POLICY_CONTRACTS.get((spec.stage, spec.occurrence))
    if contract is None:
        result["reason"] = "fault_audit_selector_contract_missing"
        return result
    expected_stage = contract.audit_stage.lower()
    result["policy_marker_required"] = contract.policy_marker_required
    matching = [
        record
        for record in records
        if record.get("requested_mode") == mode
        and record.get("effective_mode") == mode
        and str(record.get("event", "")).strip().lower() == expected_stage
        and str(record.get("stage", "")).strip().lower() == expected_stage
    ]
    desired_status = "error" if terminal_error_expected else "fallback"
    correlated = [
        record
        for record in matching
        if str(record.get("status", "")).strip().lower() == desired_status
    ]
    if len(correlated) != 1:
        result["reason"] = (
            f"fault_audit_correlated_{desired_status}_count:{len(correlated)}"
        )
        return result
    policy_record = correlated[0]
    policy_sequence = int(policy_record["sequence"])
    policy_key = _publication_key(policy_record)
    terminal_sequence = policy_sequence
    terminal_key = policy_key
    result["correlated_policy_record"] = dict(policy_record)
    result["terminal_policy_record"] = dict(policy_record)
    if (
        str(policy_record.get("phase", "")).strip() not in contract.phases
        or str(policy_record.get("reason", "")).strip() not in contract.reasons
        or str(policy_record.get("owner", "")).strip() not in contract.owners
    ):
        result["reason"] = "fault_audit_selector_policy_contract_mismatch"
        return result
    if (
        policy_key[2] < 0
        or (policy_key[4] < 0 if contract.allow_zero_generation else policy_key[4] <= 0)
        or not policy_key[3].strip()
    ):
        result["reason"] = "fault_audit_policy_transaction_identity_invalid"
        return result

    all_errors = [
        record
        for record in records
        if str(record.get("status", "")).strip().lower() == "error"
    ]
    propagation_record: dict[str, Any] | None = None
    if terminal_error_expected and expected_stage == "finite_range_field":
        propagation_record, nested_reason, nested_observed = (
            _nested_finite_range_brout_propagation(
                records=records, policy_record=policy_record, mode=mode, spec=spec
            )
        )
        result["nested_propagation_observed"] = nested_observed
        if nested_observed and nested_reason:
            result["reason"] = nested_reason
            return result
        if propagation_record is not None:
            terminal_sequence = int(propagation_record["sequence"])
            terminal_key = _publication_key(propagation_record)
            result["terminal_policy_record"] = dict(propagation_record)
            result["nested_propagation_record"] = dict(propagation_record)

    auxiliary_errors = [
        record
        for record in all_errors
        if record is not policy_record and record is not propagation_record
    ]
    auxiliary_valid = not auxiliary_errors or (
        len(auxiliary_errors) == 1
        and int(auxiliary_errors[0].get("sequence", -1)) == policy_sequence - 1
        and _auxiliary_transfer_matches_fault(
            auxiliary_errors[0],
            policy_record=policy_record,
            spec=spec,
            mode=mode,
        )
    )
    if not auxiliary_valid:
        result["reason"] = "fault_audit_unexpected_error_records"
        result["unexpected_error_sequences"] = [
            int(record["sequence"]) for record in auxiliary_errors
        ]
        return result

    structurally_valid = bool(base_result.get("passed")) or (
        terminal_error_expected and base_reason == "audit_error_observed"
    )
    if (
        not terminal_error_expected
        and base_reason == "audit_error_observed"
        and len(all_errors) == 1
        and len(auxiliary_errors) == 1
        and auxiliary_valid
    ):
        normalized_base = _validate_normalized_auxiliary_transfer(
            records,
            mode=mode,
            error_record=auxiliary_errors[0],
            required_contracts=required_contracts,
            trajectory_artifact=trajectory_artifact,
        )
        result["normalized_auxiliary_transfer_base"] = normalized_base
        structurally_valid = bool(normalized_base.get("passed"))
    if not structurally_valid:
        normalized_reason = str(
            result.get("normalized_auxiliary_transfer_base", {}).get("reason", "")
        )
        result["reason"] = (
            "fault_audit_normalized_base_invalid:"
            f"{normalized_reason or base_reason or 'unknown'}"
        )
        return result

    if terminal_error_expected:
        if any(
            bool(record.get("fallback", False))
            or bool(str(record.get("fallback_reason", "")).strip())
            for record in records
        ):
            result["reason"] = "fault_audit_terminal_error_sets_fallback_flag"
            return result
        if any(
            str(record.get("status", "")).strip().lower() == "fallback"
            for record in records
        ):
            result["reason"] = "fault_audit_terminal_error_with_fallback"
            return result
        # A required-mode failure may still name the last complete host owner
        # (for example the Broyden bootstrap's ``cpu_brin``).  That is not an
        # executed fallback: the terminal contract is expressed by
        # ``status=error``, ``fallback=false``, and process termination.  The
        # campaign-level return-code check proves the latter.
    else:
        fallback_records = [
            record
            for record in records
            if (
                str(record.get("status", "")).strip().lower() == "fallback"
                or bool(record.get("fallback", False))
            )
            and str(record.get("status", "")).strip().lower() != "error"
        ]
        unexpected_fallbacks = [
            record for record in fallback_records if record is not policy_record
        ]
        if unexpected_fallbacks:
            result["reason"] = "fault_audit_unexpected_fallback_records"
            result["unexpected_fallback_sequences"] = [
                int(record.get("sequence", -1)) for record in unexpected_fallbacks
            ]
            return result
        host_valid = (
            bool(policy_record.get("fallback", False))
            and _host_owner_is_explicit(
                policy_record.get("owner"), policy_record.get("stage")
            )
            and bool(str(policy_record.get("reason", "")).strip())
        )
        result["host_publication_valid"] = host_valid
        if not host_valid:
            result["reason"] = "fault_audit_host_publication_invalid"
            return result
        transition_trigger = base_result.get(
            "runtime_cpu_transition_trigger_sequence"
        )
        transition_backend = base_result.get(
            "runtime_cpu_backend_transition_sequence"
        )
        transition_workload = base_result.get(
            "runtime_cpu_workload_transition_sequence"
        )
        transition_generation = base_result.get("runtime_cpu_transition_generation")
        transition_valid = bool(
            base_result.get("runtime_cpu_transition_observed")
            and transition_trigger == policy_sequence
            and transition_backend == policy_sequence + 1
            and transition_workload == policy_sequence + 2
            and isinstance(transition_generation, int)
            and not isinstance(transition_generation, bool)
            and transition_generation > 0
        )
        result["runtime_cpu_transition_valid"] = transition_valid
        result["runtime_cpu_transition_generation"] = transition_generation
        result["runtime_cpu_transition_sequences"] = {
            "trigger": transition_trigger,
            "backend": transition_backend,
            "workload": transition_workload,
        }
        if not transition_valid:
            result["reason"] = "fault_audit_runtime_cpu_transition_invalid"
            return result

    contracts = tuple(case.gpu_stage_contracts.get("pass1", ()))
    promoted_pairs = {(contract.event, contract.stage) for contract in contracts}
    promoted_pairs.add(("hfbdiag_qp_root", "hfbdiag_qp_root"))
    if propagation_record is not None:
        promoted_pairs.add(("brout", "brout"))
    promoted_events = {event for event, _ in promoted_pairs}
    promoted_stages = {stage for _, stage in promoted_pairs}
    promoted_events.add(expected_stage)
    promoted_stages.add(expected_stage)
    open_publications: dict[tuple[str, str, int, str, int], int] = {}
    for record in records:
        sequence = int(record["sequence"])
        if sequence > terminal_sequence:
            break
        status = str(record["status"]).strip().lower()
        owner = str(record["owner"]).strip().lower()
        key = _publication_key(record)
        begins = status == "selected" and (
            owner.endswith("device_candidate")
            or owner == "aggregate_transaction"
            or "candidate" in owner
            or owner in oracle.GPU_AUDIT_DEVICE_COMMIT_OWNERS
        )
        if begins:
            open_publications[key] = sequence
            continue
        if _publication_commit(record) or status in {
            "error",
            "fallback",
            "aborted",
            "cancelled",
            "canceled",
        }:
            for candidate in list(open_publications):
                if _same_publication(candidate, key):
                    open_publications.pop(candidate, None)
    if open_publications:
        result["reason"] = "fault_audit_pre_error_publication_unclosed"
        result["open_publications_at_policy"] = [
            {"key": list(key), "begin_sequence": sequence}
            for key, sequence in sorted(open_publications.items())
        ]
        return result

    post_publications: list[dict[str, Any]] = []
    for record in records:
        if int(record["sequence"]) <= terminal_sequence:
            continue
        status = str(record["status"]).strip().lower()
        owner = str(record["owner"]).strip().lower()
        key = _publication_key(record)
        candidate_publication = status == "selected" and (
            owner.endswith("device_candidate")
            or owner == "aggregate_transaction"
            or "candidate" in owner
            or owner in oracle.GPU_AUDIT_DEVICE_COMMIT_OWNERS
        )
        commit = _device_commit(record)
        same_transaction = _same_publication(terminal_key, key)
        touches_promoted = (
            str(record["event"]) in promoted_events
            or str(record["stage"]) in promoted_stages
        )
        forbidden = (commit or candidate_publication) and (
            same_transaction
            or (terminal_error_expected and touches_promoted)
            or terminal_error_expected
        )
        if forbidden:
            post_publications.append(
                {
                    "sequence": int(record["sequence"]),
                    "event": str(record["event"]),
                    "stage": str(record["stage"]),
                    "iteration": int(record["iteration"]),
                    "species": str(record["species"]),
                    "generation": int(record["generation"]),
                    "owner": str(record["owner"]),
                    "status": str(record["status"]),
                }
            )
    if post_publications:
        result["reason"] = "fault_audit_post_error_device_publication"
        result["post_policy_device_publications"] = post_publications
        return result
    if terminal_error_expected and any(
        int(record["sequence"]) > terminal_sequence for record in records
    ):
        result["reason"] = "fault_audit_terminal_error_not_final"
        result["post_policy_sequences"] = [
            int(record["sequence"])
            for record in records
            if int(record["sequence"]) > terminal_sequence
        ]
        return result

    result.update(
        status="valid_terminal_fault"
        if terminal_error_expected
        else "valid_host_fallback",
        passed=True,
        reason="",
        publication_proof_valid=True,
        host_publication_valid=(
            True if terminal_error_expected else result["host_publication_valid"]
        ),
        expected_fault_stage=spec.stage,
        expected_fault_occurrence=spec.occurrence,
        expected_audit_stage=expected_stage,
    )
    return result


def read_audit_records(path: Path) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not path.is_file() or path.is_symlink():
        return records
    try:
        with path.open("r", encoding="utf-8", errors="strict") as handle:
            for line in handle:
                value = json.loads(line)
                if isinstance(value, dict):
                    records.append(value)
    except (OSError, UnicodeError, json.JSONDecodeError):
        # The authoritative validator reports the precise structural failure.
        # Keep the campaign assessment on its normal fail-closed path instead
        # of letting a damaged audit file abort the whole campaign driver.
        return []
    return records


def audit_stage_for_fault(fault_stage: str, occurrence: int = 1) -> str:
    """Map a low-level injected transaction point to its promoted stage event."""
    contract = FAULT_POLICY_CONTRACTS.get((fault_stage, occurrence))
    if contract is not None:
        return contract.audit_stage
    if fault_stage in PACK_OUTPUT_FAULT_STAGES and occurrence >= 2:
        return "brout"
    family = fault_stage.split(".", 1)[0]
    return FAULT_AUDIT_STAGES.get(family, family)


def expected_outcome_for_fault(fault_stage: str, occurrence: int = 1) -> str:
    if fault_stage in PACK_OUTPUT_FAULT_STAGES and occurrence >= 2:
        return "fatal"
    return "fatal" if fault_stage in FATAL_FAULT_STAGES else "recoverable"


def matching_policy_records(
    records: Iterable[dict[str, Any]],
    *,
    mode: str,
    fault_stage: str,
    occurrence: int = 1,
) -> tuple[bool, bool]:
    contract = FAULT_POLICY_CONTRACTS.get((fault_stage, occurrence))
    if contract is None:
        return False, False
    expected_stage = contract.audit_stage
    error = False
    fallback = False
    for record in records:
        if record.get("requested_mode") != mode or record.get("effective_mode") != mode:
            continue
        status = str(record.get("status", "")).strip().lower()
        event = str(record.get("event", "")).strip().lower()
        stage = str(record.get("stage", "")).strip().lower()
        if event != expected_stage.lower() or stage != expected_stage.lower():
            continue
        if (
            str(record.get("phase", "")).strip() not in contract.phases
            or str(record.get("reason", "")).strip() not in contract.reasons
            or str(record.get("owner", "")).strip() not in contract.owners
        ):
            continue
        error = error or status == "error"
        fallback = fallback or status == "fallback"
    return error, fallback


def nonterminal_fallback_observed(records: Iterable[dict[str, Any]]) -> bool:
    """Distinguish a legal CPU fallback from a terminal error report.

    The shared stage-fallback reporter currently sets the JSONL ``fallback``
    flag on both ``fallback`` and ``error`` statuses.  Only the former means
    that execution actually substituted a host owner and continued.
    """

    for record in records:
        status = str(record.get("status", "")).strip().lower()
        fallback_flag = bool(record.get("fallback", False))
        if status == "fallback" or (fallback_flag and status != "error"):
            return True
    return False


def clean_gpu_audit_ownership_valid(audit: dict[str, Any]) -> bool:
    """Require a structured, selected, heavyweight device-owned control run."""

    return bool(
        audit.get("passed")
        and audit.get("backend_selected_observed")
        and audit.get("heavy_commit_observed")
        and not audit.get("heavy_fallback_observed")
        and not audit.get("error_observed")
    )


def forced_gpu_workload_audit_valid(records: Iterable[dict[str, Any]]) -> bool:
    """Require force-GPU until an exact one-way AUTO CPU transition occurs."""

    selections = [
        record
        for record in records
        if str(record.get("event", "")).strip() == "workload_owner_selection"
    ]
    if not selections:
        return False
    runtime_transition_seen = False
    for record in selections:
        reason = str(record.get("reason", ""))
        phase = str(record.get("phase", "")).strip()
        owner = str(record.get("owner", "")).strip()
        status = str(record.get("status", "")).strip()
        requested_mode = str(record.get("requested_mode", "")).strip()
        effective_mode = str(record.get("effective_mode", "")).strip()
        if bool(record.get("fallback", False)):
            return False
        if not runtime_transition_seen and phase == "runtime_fallback":
            if (
                requested_mode != "auto"
                or effective_mode != "off"
                or owner != "cpu_nonlinear_frontier"
                or status != oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS
                or reason != oracle.GPU_AUTO_RUNTIME_CPU_FALLBACK_REASON
                or record.get("backend_known") is not True
                or record.get("backend_available") is not False
                or record.get("backend_selected") is not False
            ):
                return False
            runtime_transition_seen = True
            continue
        if runtime_transition_seen:
            if (
                requested_mode != "auto"
                or effective_mode != "off"
                or phase != "basis_boundary"
                or owner != "cpu_nonlinear_frontier"
                or status != oracle.GPU_AUTO_RUNTIME_CPU_WORKLOAD_STATUS
                or ";selection_basis=runtime_stage_auto_fallback" not in reason
                or ";force_override=gpu" not in reason
                or record.get("backend_known") is not True
                or record.get("backend_available") is not False
                or record.get("backend_selected") is not False
            ):
                return False
            continue
        if (
            phase != "basis_boundary"
            or owner != "gpu_nonlinear_frontier"
            or status != "planned_gpu"
            or not (
                (requested_mode == "auto" and effective_mode in {"", "auto"})
                or (
                    requested_mode == "required" and effective_mode == "required"
                )
            )
            or ";selection_basis=validation_force_gpu" not in reason
            or ";force_override=gpu" not in reason
        ):
            return False
    return True


def profile_clean_audit_ownership_valid(
    audit: dict[str, Any],
    records: Iterable[dict[str, Any]],
    profile: FaultFixtureProfile,
) -> bool:
    """Allow only a profile-declared control fallback, never an implicit one."""

    selected_records = tuple(records)
    if not audit.get("passed") or audit.get("error_observed"):
        return False
    if not audit.get("backend_selected_observed") or not audit.get(
        "heavy_commit_observed"
    ):
        return False
    allowed = set(profile.allowed_control_fallbacks)
    observed: list[tuple[str, str]] = []
    for record in selected_records:
        status = str(record.get("status", "")).strip().lower()
        if status != "fallback" and not (
            bool(record.get("fallback", False)) and status != "error"
        ):
            continue
        observed.append(
            (
                str(record.get("stage", "")).strip(),
                str(record.get("reason", "")).strip(),
            )
        )
    return set(observed).issubset(allowed) and set(observed) == allowed


def integration_gpu_control_ownership_status(
    audit: dict[str, Any],
    records: Iterable[dict[str, Any]],
    profile: FaultFixtureProfile | None,
) -> tuple[bool, bool]:
    """Return stage ownership and force-owner evidence for a GPU control.

    Both bounded profiles and explicit single-case diagnostics promise a
    device-owned control.  The latter used to validate only heavyweight audit
    commits, which let a normally CPU-planned workload bypass the intended
    fault site.  Keep the two independent checks visible so the result retains
    its precise ``ownership_valid`` and ``forced_owner_valid`` failure reasons.
    """

    selected_records = tuple(records)
    if profile is None:
        stage_ownership_valid = clean_gpu_audit_ownership_valid(audit)
    else:
        stage_ownership_valid = profile_clean_audit_ownership_valid(
            audit, selected_records, profile
        )
    return (
        stage_ownership_valid,
        forced_gpu_workload_audit_valid(selected_records),
    )


def assess_clean_gpu_baseline(
    *,
    return_code: int,
    timed_out: bool,
    controlled_termination: bool,
    fault_marker_observed: bool,
    audit_valid: bool,
    ownership_valid: bool,
    golden_passed: bool,
    cpu_trajectory_passed: bool,
    input_unchanged: bool = True,
    policy_log_valid: bool = True,
    forced_owner_valid: bool = True,
) -> tuple[bool, tuple[str, ...]]:
    """Certify the no-fault GPU control before any injected execution."""

    reasons: list[str] = []
    if timed_out:
        reasons.append("clean_gpu_timeout")
    if return_code != 0:
        reasons.append("clean_gpu_nonzero_exit")
    if not controlled_termination:
        reasons.append("clean_gpu_uncontrolled_termination")
    if fault_marker_observed:
        reasons.append("clean_gpu_fault_marker_observed")
    if not policy_log_valid:
        reasons.append("clean_gpu_policy_log_invalid")
    if not input_unchanged:
        reasons.append("clean_gpu_input_mutated")
    if not audit_valid:
        reasons.append("clean_gpu_audit_invalid")
    if not ownership_valid:
        reasons.append("clean_gpu_ownership_invalid")
    if not forced_owner_valid:
        reasons.append("clean_gpu_forced_owner_invalid")
    if not golden_passed:
        reasons.append("clean_gpu_golden_mismatch")
    if not cpu_trajectory_passed:
        reasons.append("clean_gpu_cpu_trajectory_mismatch")
    return not reasons, tuple(reasons)


def assess_run(
    *,
    mode: str,
    return_code: int,
    timed_out: bool,
    controlled_termination: bool = True,
    checked_stop_valid: bool = False,
    policy_log_valid: bool = True,
    injection_observed: bool,
    audit_valid: bool,
    matching_error_observed: bool,
    matching_fallback_observed: bool,
    golden_passed: bool,
    cpu_trajectory_passed: bool = True,
    clean_gpu_trajectory_passed: bool = True,
    host_publication_valid: bool = True,
    publication_proof_valid: bool = True,
    expected_outcome: str = "recoverable",
    trajectory_prefix_passed: bool = True,
    forced_owner_valid: bool = True,
) -> tuple[bool, tuple[str, ...]]:
    reasons: list[str] = []
    if timed_out:
        reasons.append("timeout")
    if not controlled_termination:
        reasons.append("uncontrolled_termination")
    if not policy_log_valid:
        reasons.append("policy_log_invalid")
    if not injection_observed:
        reasons.append("fault_not_reached")
    if not audit_valid:
        reasons.append("audit_invalid")
    if not publication_proof_valid:
        reasons.append("publication_proof_invalid")
    if not trajectory_prefix_passed:
        reasons.append("trajectory_prefix_invalid")
    if not forced_owner_valid:
        reasons.append("forced_owner_invalid")
    if mode == "auto":
        if expected_outcome == "fatal":
            if not checked_stop_valid:
                reasons.append("auto_fatal_checked_stop_invalid")
            if return_code != CHECKED_FAILURE_RETURN_CODE:
                reasons.append("auto_fatal_checked_exit_missing")
            if return_code == 0:
                reasons.append("auto_fatal_zero_exit")
            if not matching_error_observed:
                reasons.append("auto_fatal_error_not_reported")
            if matching_fallback_observed:
                reasons.append("auto_fatal_reported_legal_fallback")
        elif expected_outcome == "recoverable":
            if return_code != 0:
                reasons.append("auto_nonzero_exit")
            if not matching_fallback_observed:
                reasons.append("auto_fallback_not_reported")
            if matching_error_observed:
                reasons.append("auto_reported_error")
            if not golden_passed:
                reasons.append("auto_golden_mismatch")
            if not cpu_trajectory_passed:
                reasons.append("auto_cpu_trajectory_mismatch")
            if not clean_gpu_trajectory_passed:
                reasons.append("auto_clean_gpu_trajectory_mismatch")
            if not host_publication_valid:
                reasons.append("auto_host_publication_invalid")
        else:
            reasons.append("invalid_expected_outcome")
    elif mode == "required":
        if not checked_stop_valid:
            reasons.append("required_checked_stop_invalid")
        if not matching_error_observed:
            reasons.append("required_error_not_reported")
        if return_code != CHECKED_FAILURE_RETURN_CODE:
            reasons.append("required_checked_exit_missing")
        if return_code == 0:
            reasons.append("required_zero_exit")
        if matching_fallback_observed:
            reasons.append("required_reported_legal_fallback")
    else:
        reasons.append("invalid_mode")
    return not reasons, tuple(reasons)


def _source_snapshot() -> dict[str, object]:
    inputs = (
        hfbtho_build_manifest.COMMON_COMPILED_INPUTS
        | hfbtho_build_manifest.GPU_COMPILED_INPUTS
        | hfbtho_build_manifest.CPU_COMPILED_INPUTS
        | hfbtho_build_manifest.COMMON_BUILD_RECIPE_INPUTS
        | hfbtho_build_manifest.CPU_BUILD_RECIPE_INPUTS
        | frozenset(CAMPAIGN_CONTROL_FILES)
    )
    return hfbtho_build_manifest.capture_source_provenance(ROOT, inputs)


def _control_file_snapshot() -> dict[str, str]:
    return {
        relative: file_sha256(ROOT / relative) for relative in CAMPAIGN_CONTROL_FILES
    }


class CampaignIntegrityGuard:
    """Recheck source, archive, controls, and snapshots even on exceptions."""

    def __init__(
        self,
        *,
        manifest: oracle.OracleManifest,
        gpu_snapshot: Path,
        gpu_snapshot_sha256: str,
        cpu_snapshot: Path,
        cpu_snapshot_sha256: str,
        output_root: Path,
        source_latch: dict[str, object] | None = None,
        control_latch: dict[str, str] | None = None,
        loaded_control_latch: dict[str, Any] | None = None,
    ) -> None:
        self.manifest = manifest
        self.gpu_snapshot = gpu_snapshot
        self.gpu_snapshot_sha256 = gpu_snapshot_sha256
        self.cpu_snapshot = cpu_snapshot
        self.cpu_snapshot_sha256 = cpu_snapshot_sha256
        self.output_root = output_root
        self.source_latch = source_latch
        self.control_latch = control_latch
        self.loaded_control_latch = loaded_control_latch
        self.source_before: dict[str, object] = {}
        self.control_before: dict[str, str] = {}
        self.loaded_control_before: dict[str, Any] = {}
        self.archive_before: dict[str, Any] = {}
        self.evidence_before: dict[str, dict[str, Any]] = {}
        self.result: dict[str, Any] = {}

    def __enter__(self) -> "CampaignIntegrityGuard":
        current_source = _source_snapshot()
        current_controls = _control_file_snapshot()
        current_loaded_controls = loaded_control_module_provenance(current_controls)
        if self.source_latch is not None and current_source != self.source_latch:
            raise FaultCampaignError("campaign source changed before integrity guard")
        if self.control_latch is not None and current_controls != self.control_latch:
            raise FaultCampaignError("campaign controls changed before integrity guard")
        if (
            self.loaded_control_latch is not None
            and current_loaded_controls != self.loaded_control_latch
        ):
            raise FaultCampaignError(
                "loaded campaign controls changed before integrity guard"
            )
        self.source_before = self.source_latch or current_source
        self.control_before = self.control_latch or current_controls
        self.loaded_control_before = (
            self.loaded_control_latch or current_loaded_controls
        )
        self.archive_before = oracle._capture_pinned_archive_state(  # type: ignore[attr-defined]
            self.manifest
        )
        if file_sha256(self.manifest.path) != self.manifest.sha256:
            raise FaultCampaignError(
                "campaign manifest changed before integrity guard"
            )
        if file_sha256(self.gpu_snapshot) != self.gpu_snapshot_sha256:
            raise FaultCampaignError("GPU snapshot changed before integrity guard")
        if file_sha256(self.cpu_snapshot) != self.cpu_snapshot_sha256:
            raise FaultCampaignError("CPU snapshot changed before integrity guard")
        try:
            oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
                self.manifest, self.output_root, option="--output-root"
            )
        except oracle.OracleError as exc:
            raise FaultCampaignError(str(exc)) from exc
        return self

    def register_evidence_tree(self, root: Path) -> None:
        resolved = root.resolve(strict=True)
        oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
            self.manifest, resolved, option="evidence-root"
        )
        key = str(resolved)
        if key in self.evidence_before:
            raise FaultCampaignError(f"evidence root registered twice: {resolved}")
        self.evidence_before[key] = artifact_tree_snapshot(resolved)

    def _evaluate(self) -> dict[str, Any]:
        source_after = _source_snapshot()
        control_after = _control_file_snapshot()
        loaded_control_after = loaded_control_module_provenance(control_after)
        archive_state_after = oracle._capture_pinned_archive_state(  # type: ignore[attr-defined]
            self.manifest
        )
        # ``_capture_pinned_archive_state`` has already hashed every manifest-
        # pinned archive artifact.  Reloading the manifest with its default
        # ``verify_hashes=True`` repeated that complete archive pass during
        # every integrity evaluation.  Hash the manifest itself here instead;
        # its parsed contract remains the entry-pinned ``self.manifest``.
        archive_manifest_sha256_after = file_sha256(self.manifest.path)
        oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
            self.manifest, self.output_root, option="--output-root"
        )
        evidence_after: dict[str, dict[str, Any]] = {}
        evidence_errors: dict[str, str] = {}
        for root in sorted(self.evidence_before):
            try:
                evidence_after[root] = artifact_tree_snapshot(Path(root))
            except Exception as exc:  # Preserve the damaged-tree reason in evidence.
                evidence_errors[root] = str(exc)
        return {
            "source_unchanged": self.source_before == source_after,
            "source_before": self.source_before,
            "source_after": source_after,
            "control_files_unchanged": self.control_before == control_after,
            "control_files_before": self.control_before,
            "control_files_after": control_after,
            "loaded_control_modules_unchanged": (
                self.loaded_control_before == loaded_control_after
            ),
            "loaded_control_modules_before": self.loaded_control_before,
            "loaded_control_modules_after": loaded_control_after,
            "archive_unchanged": (
                archive_manifest_sha256_after == self.manifest.sha256
                and archive_state_after == self.archive_before
            ),
            "archive_state_before": self.archive_before,
            "archive_state_after": archive_state_after,
            "archive_manifest_sha256_before": self.manifest.sha256,
            "archive_manifest_sha256_after": archive_manifest_sha256_after,
            "snapshot_unchanged": (
                file_sha256(self.gpu_snapshot) == self.gpu_snapshot_sha256
            ),
            "cpu_snapshot_unchanged": (
                file_sha256(self.cpu_snapshot) == self.cpu_snapshot_sha256
            ),
            "evidence_unchanged": (
                not evidence_errors and evidence_after == self.evidence_before
            ),
            "evidence_before": self.evidence_before,
            "evidence_after": evidence_after,
            "evidence_errors": evidence_errors,
            "output_root_outside_archive": True,
        }

    def recheck(self) -> dict[str, Any]:
        result = self._evaluate()
        failed = sorted(
            key for key in CAMPAIGN_INTEGRITY_FLAGS if result.get(key) is not True
        )
        if failed:
            raise FaultCampaignError(
                "campaign integrity violation: " + ",".join(failed)
            )
        return result

    def _check_operation_authorities(
        self,
        *,
        authority_files: Mapping[Path, str],
    ) -> None:
        """Check only authorities that one sensitive operation can consume.

        Complete source, archive, executable, loaded-code, and registered-evidence
        inventories are still rehashed at guard entry, guard exit, and final
        summary publication.  Repeating that whole campaign inventory around
        every parser/comparator made the bounded multi-profile campaign quadratic in
        accumulated evidence.  At an operation boundary we instead prove the
        control source files plus each explicitly declared immutable file.
        Loaded Python code cannot be changed by an external filesystem writer;
        its source/bytecode coherence remains part of every comprehensive
        boundary check.  Comparison inputs retain their independent tree
        latches in ``checked_call`` below.
        """

        control_after = _control_file_snapshot()
        if control_after != self.control_before:
            raise FaultCampaignError("campaign controls changed during operation")
        for raw_path, expected_sha256 in authority_files.items():
            path = Path(raw_path)
            if path.is_symlink() or not path.is_file():
                raise FaultCampaignError(
                    f"operation authority is not a regular file: {path}"
                )
            actual_sha256 = file_sha256(path)
            if actual_sha256 != expected_sha256:
                raise FaultCampaignError(
                    f"operation authority changed: {path}"
                )

    def checked_call(
        self,
        label: str,
        operation: Any,
        *,
        evidence_roots: Iterable[Path] = (),
        evidence_latches: dict[str, dict[str, Any]] | None = None,
        authority_files: Mapping[Path, str] | None = None,
    ) -> Any:
        """Prove the exact inputs consumed immediately around a sensitive call."""

        roots = tuple(Path(root).resolve(strict=True) for root in evidence_roots)
        declared_authorities = dict(authority_files or {})
        self._check_operation_authorities(authority_files=declared_authorities)
        evidence_before = {str(root): artifact_tree_snapshot(root) for root in roots}
        expected_evidence = evidence_latches or evidence_before
        if evidence_before != expected_evidence:
            raise FaultCampaignError(f"campaign evidence changed before {label}")
        operation_error: BaseException | None = None
        try:
            return operation()
        except BaseException as exc:
            operation_error = exc
            raise
        finally:
            integrity_error: Exception | None = None
            try:
                evidence_after = {
                    str(root): artifact_tree_snapshot(root) for root in roots
                }
                if evidence_after != expected_evidence:
                    raise FaultCampaignError(
                        f"campaign evidence changed during {label}"
                    )
            except Exception as integrity_exc:
                integrity_error = integrity_exc
            try:
                self._check_operation_authorities(
                    authority_files=declared_authorities
                )
            except Exception as integrity_exc:
                integrity_error = integrity_error or integrity_exc
            if integrity_error is not None:
                prefix = (
                    "campaign integrity failed after"
                    if operation_error is not None
                    else "campaign integrity failed during"
                )
                raise FaultCampaignError(
                    f"{prefix} {label}: {integrity_error}"
                ) from integrity_error

    def __exit__(self, exc_type: object, exc: object, traceback: object) -> bool:
        try:
            self.result = self.recheck()
        except Exception as integrity_exc:
            raise FaultCampaignError(
                f"campaign integrity recheck failed: {integrity_exc}"
            ) from integrity_exc
        return False


def campaign_integrity_passed(integrity: dict[str, Any]) -> bool:
    """Return true only when every immutable campaign boundary was rechecked."""

    return all(integrity.get(flag) is True for flag in CAMPAIGN_INTEGRITY_FLAGS)


def copy_immutable_evidence_tree(source: Path, destination: Path) -> dict[str, Any]:
    """Copy a completed baseline and make the copied pathname read-only."""

    source = source.resolve(strict=True)
    if destination.exists() or destination.is_symlink():
        raise FaultCampaignError(f"refusing to reuse evidence snapshot: {destination}")
    source_inventory = artifact_tree_snapshot(source)
    shutil.copytree(source, destination, symlinks=True)
    try:
        destination_inventory = artifact_tree_snapshot(destination)
        if destination_inventory != source_inventory:
            raise FaultCampaignError(
                f"evidence snapshot content mismatch: {destination}"
            )
        for path in sorted(
            destination.rglob("*"), key=lambda value: len(value.parts), reverse=True
        ):
            if path.is_dir():
                path.chmod(0o500)
            elif path.is_file():
                path.chmod(0o400)
        destination.chmod(0o500)
        return destination_inventory
    except BaseException:
        # The destination is new and campaign-owned.  Restore directory write
        # permission only so shutil can remove a failed partial snapshot.
        if destination.exists() and not destination.is_symlink():
            for path in sorted(
                destination.rglob("*"),
                key=lambda value: len(value.parts),
                reverse=True,
            ):
                if path.is_dir():
                    path.chmod(path.stat().st_mode | stat.S_IWUSR | stat.S_IXUSR)
            destination.chmod(destination.stat().st_mode | stat.S_IWUSR | stat.S_IXUSR)
            shutil.rmtree(destination)
        raise


def snapshot_executable(
    source: Path,
    destination: Path,
    build: dict[str, Any],
    *,
    label: str,
) -> str:
    """Copy and verify an executable using one authoritative destination hash."""

    if destination.exists() or destination.is_symlink():
        raise FaultCampaignError(f"refusing to reuse {label} snapshot: {destination}")
    shutil.copy2(source, destination)
    destination.chmod((destination.stat().st_mode & ~0o222) | 0o500)
    snapshot_sha256 = file_sha256(destination)
    if build.get("status") == "verified" and snapshot_sha256 != build.get(
        "manifest_binary_sha256"
    ):
        raise FaultCampaignError(
            f"{label} binary changed while taking immutable snapshot"
        )
    return snapshot_sha256


def _summary_payload_digest(payload: dict[str, Any]) -> str:
    unsigned = dict(payload)
    unsigned.pop("summary_payload_sha256", None)
    return hfbtho_build_manifest.canonical_digest(unsigned)


def verify_campaign_summary(path: Path, expected_file_sha256: str = "") -> str:
    """Verify the summary's embedded payload digest and optional file digest."""

    if path.is_symlink() or not path.is_file():
        raise FaultCampaignError(f"campaign summary is not a regular file: {path}")
    try:
        payload = json.loads(path.read_text(encoding="utf-8", errors="strict"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise FaultCampaignError(f"campaign summary is malformed: {path}") from exc
    if not isinstance(payload, dict):
        raise FaultCampaignError(f"campaign summary is not an object: {path}")
    expected_payload_digest = str(payload.get("summary_payload_sha256", ""))
    if (
        not expected_payload_digest
        or _summary_payload_digest(payload) != expected_payload_digest
    ):
        raise FaultCampaignError(f"campaign summary payload digest mismatch: {path}")
    actual_file_sha256 = file_sha256(path)
    if expected_file_sha256 and actual_file_sha256 != expected_file_sha256:
        raise FaultCampaignError(f"campaign summary file digest mismatch: {path}")
    return actual_file_sha256


def publish_campaign_summary(
    *,
    output_root: Path,
    summary: dict[str, Any],
    integrity_guard: CampaignIntegrityGuard,
) -> str:
    """Publish one self-hashed summary only across passing integrity checks."""

    path = output_root / "fault_campaign_summary.json"
    staged = output_root / f".fault_campaign_summary.{os.getpid()}.staged"
    payload = dict(summary)
    payload["summary_payload_sha256"] = _summary_payload_digest(payload)
    expected_file_sha256 = ""
    try:
        if path.exists() or path.is_symlink() or staged.exists() or staged.is_symlink():
            raise FaultCampaignError("campaign summary publication path already exists")
        _atomic_write_json(staged, payload)
        expected_file_sha256 = verify_campaign_summary(staged)
        integrity_guard.recheck()
        verify_campaign_summary(staged, expected_file_sha256)
        os.replace(staged, path)
        directory_fd = os.open(output_root, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
        verify_campaign_summary(path, expected_file_sha256)
        # Register the complete campaign root after publication.  This closes
        # the previous gap in which only child run directories were inventoried
        # and the authoritative summary itself remained outside the guard.
        integrity_guard.register_evidence_tree(output_root)
        integrity_guard.recheck()
        verify_campaign_summary(path, expected_file_sha256)
    except BaseException:
        staged.unlink(missing_ok=True)
        try:
            path.unlink(missing_ok=True)
        except OSError:
            # Never leave a stale PASS claim when removal is denied.  A compact
            # failure replacement is preferable to a misleading certificate.
            try:
                _atomic_write_json(
                    path,
                    {
                        "schema_version": 1,
                        "passed": False,
                        "reasons": ["post_publication_integrity_failed"],
                    },
                )
            except OSError:
                pass
        raise
    return expected_file_sha256


def certification_flags(
    *,
    passed: bool,
    verified_builds: bool,
    inventory: dict[str, Any],
    m0_categories_complete: bool,
) -> tuple[bool, bool]:
    """Compute certification labels independently of diagnostic subset success."""

    partition = inventory.get("certification_profile_partition", {})
    m0_certified = bool(
        passed
        and verified_builds
        and inventory.get("full_profile_keep_going") is True
        and isinstance(partition, dict)
        and partition.get("passed") is True
        and inventory.get("deferred_accounting_satisfied") is True
        and inventory.get("native_harness_contract_satisfied") is True
        and m0_categories_complete
    )
    comprehensive = bool(
        passed
        and verified_builds
        and inventory.get("comprehensive_source_selection") is True
    )
    return m0_certified, comprehensive


def campaign_passes(
    *,
    results: Iterable[FaultRunResult],
    expected_result_count: int,
    cpu_baseline_passed: bool,
    clean_gpu_baseline_passed: bool,
    integrity_passed: bool,
    verified_builds: bool,
) -> bool:
    selected = tuple(results)
    return bool(
        selected
        and len(selected) == expected_result_count
        and all(result.passed for result in selected)
        and cpu_baseline_passed
        and clean_gpu_baseline_passed
        and integrity_passed
        and verified_builds
    )


def _case_by_name(manifest: oracle.OracleManifest, name: str) -> oracle.CaseSpec:
    matches = [case for case in manifest.cases if case.name == name]
    if len(matches) != 1:
        raise FaultCampaignError(f"reference case must resolve exactly once: {name}")
    return matches[0]


def _golden_scratch_comparison(case: oracle.CaseSpec, run_dir: Path) -> dict[str, Any]:
    return oracle.compare_case_to_root(
        case,
        run_dir,
        energy_tol=oracle.DEFAULT_ENERGY_TOL,
        observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
        row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
        enforce_archive_rows=False,
    )


def _case_archive_authority_files(case: oracle.CaseSpec) -> dict[Path, str]:
    """Return the exact manifest-pinned files a golden comparison may read."""

    return {
        case.reference_dir / artifact: digest
        for artifact, digest in case.hashes.items()
    }


def _run_cpu_baseline(
    *,
    case: oracle.CaseSpec,
    executable_snapshot: Path,
    output_root: Path,
    timeout_sec: int,
    integrity_guard: CampaignIntegrityGuard,
    profile: FaultFixtureProfile | None = None,
    namelist_source: Path | None = None,
    run_name: str = "cpu_baseline",
) -> dict[str, Any]:
    run_dir = output_root / run_name
    run_dir.mkdir(parents=True, exist_ok=False)
    namelist = run_dir / "hfbtho_NAMELIST.dat"
    source_namelist = (namelist_source or case.namelist).resolve(strict=True)
    shutil.copy2(source_namelist, namelist)
    namelist.chmod(namelist.stat().st_mode & ~0o222)
    input_before = file_sha256(namelist)
    stdout_path = run_dir / "run.log"
    stderr_path = run_dir / "stderr.log"
    environment, delta, sanitized_keys = profile_run_environment(
        profile, role="cpu_control"
    )
    environment_provenance = runtime_environment_provenance(
        environment, delta, sanitized_keys
    )
    started_at = utc_now()
    started = time.monotonic()
    timed_out = False
    return_code = 0
    try:

        def execute() -> subprocess.CompletedProcess[Any]:
            with (
                stdout_path.open("w", encoding="utf-8") as stdout,
                stderr_path.open("w", encoding="utf-8") as stderr,
            ):
                return subprocess.run(
                    [str(executable_snapshot)],
                    cwd=run_dir,
                    env=environment,
                    stdout=stdout,
                    stderr=stderr,
                    check=False,
                    timeout=timeout_sec,
                )

        completed = integrity_guard.checked_call(
            "CPU baseline subprocess",
            execute,
            authority_files={
                executable_snapshot: integrity_guard.cpu_snapshot_sha256
            },
        )
        return_code = completed.returncode
    except subprocess.TimeoutExpired:
        timed_out = True
        return_code = 124
    elapsed = time.monotonic() - started
    run_evidence_latch = {str(run_dir.resolve()): artifact_tree_snapshot(run_dir)}
    input_unchanged = file_sha256(namelist) == input_before
    combined_log = "\n".join(
        path.read_text(encoding="utf-8", errors="replace")
        for path in (stdout_path, stderr_path)
    )
    controlled_termination, uncontrolled_markers = classify_controlled_termination(
        return_code, combined_log
    )
    policy_log_markers = parse_stage_fallback_markers(combined_log)
    policy_log_valid = (
        combined_log.count(STAGE_FALLBACK_MARKER) == 0 and not policy_log_markers
    )
    controlled_termination = controlled_termination and policy_log_valid
    if file_sha256(case.namelist) != case.hashes["hfbtho_NAMELIST.dat"]:
        raise FaultCampaignError(f"archive namelist changed: {case.namelist}")
    if (
        return_code == 0
        and not timed_out
        and controlled_termination
        and input_unchanged
    ):
        if profile is None:
            golden = integrity_guard.checked_call(
                "CPU baseline golden comparison",
                lambda: _golden_scratch_comparison(case, run_dir),
                evidence_roots=(run_dir,),
                evidence_latches=run_evidence_latch,
                authority_files=_case_archive_authority_files(case),
            )
        else:
            golden = {
                "passed": True,
                "reason": "not_applicable_derived_transaction_fixture",
            }
    else:
        golden = {"passed": False, "reason": "cpu_baseline_process_failed"}
    artifact_inventory = artifact_tree_snapshot(run_dir, exclude=("result.json",))
    if artifact_inventory != run_evidence_latch[str(run_dir.resolve())]:
        raise FaultCampaignError("CPU baseline evidence changed after validation")
    result = {
        "started_at": started_at,
        "run_dir": str(run_dir),
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "return_code": return_code,
        "timed_out": timed_out,
        "controlled_termination": controlled_termination,
        "uncontrolled_termination_markers": list(uncontrolled_markers),
        "policy_log_valid": policy_log_valid,
        "policy_log_markers": [asdict(marker) for marker in policy_log_markers],
        "elapsed_sec": elapsed,
        "input_unchanged": input_unchanged,
        "profile": profile.name if profile is not None else "",
        "profile_sha256": (
            profile_provenance(profile)["profile_sha256"]
            if profile is not None
            else ""
        ),
        "input_source": str(source_namelist),
        "input_source_sha256": file_sha256(source_namelist),
        "input_sha256": input_before,
        "golden": golden,
        "runtime_environment_provenance": environment_provenance,
        "artifact_inventory": artifact_inventory,
        "control_sha256": str(artifact_inventory["digest"]),
        "passed": bool(
            return_code == 0
            and not timed_out
            and controlled_termination
            and input_unchanged
            and golden.get("passed")
        ),
    }
    _atomic_write_json(run_dir / "result.json", result)
    return result


def _not_run_clean_gpu_baseline(reason: str) -> dict[str, Any]:
    return {
        "executed": False,
        "passed": False,
        "failure_code": "clean_gpu_baseline_mismatch",
        "reasons": [reason],
        "controlled_termination": False,
        "uncontrolled_termination_markers": [],
        "policy_log_valid": False,
        "policy_log_markers": [],
        "golden": {"passed": False, "reason": "not_run"},
        "fresh_cpu_trajectory": {"passed": False, "reason": "not_run"},
        "audit": {"passed": False, "reason": "not_run"},
        "ownership_valid": False,
        "runtime_environment_provenance": {},
        "artifact_inventory": {},
    }


def _run_clean_gpu_baseline(
    *,
    case: oracle.CaseSpec,
    executable_snapshot: Path,
    output_root: Path,
    timeout_sec: int,
    cpu_baseline_root: Path,
    integrity_guard: CampaignIntegrityGuard,
    profile: FaultFixtureProfile | None = None,
    namelist_source: Path | None = None,
    run_name: str = "clean_gpu_baseline",
) -> dict[str, Any]:
    """Run and certify an uninjected auto-mode GPU control."""

    run_dir = output_root / run_name
    run_dir.mkdir(parents=True, exist_ok=False)
    namelist = run_dir / "hfbtho_NAMELIST.dat"
    source_namelist = (namelist_source or case.namelist).resolve(strict=True)
    shutil.copy2(source_namelist, namelist)
    namelist.chmod(namelist.stat().st_mode & ~0o222)
    input_before = file_sha256(namelist)
    audit_path = (run_dir / "gpu_audit.jsonl").resolve()
    stdout_path = run_dir / "run.log"
    stderr_path = run_dir / "stderr.log"
    selected_mode = profile.control_mode if profile is not None else "auto"
    environment, delta, sanitized_keys = profile_run_environment(
        profile,
        role="gpu_control",
        mode=selected_mode,
        audit_path=audit_path,
    )
    environment_provenance = runtime_environment_provenance(
        environment, delta, sanitized_keys
    )
    if FAULT_ENV_STAGE in environment or FAULT_ENV_OCCURRENCE in environment:
        raise FaultCampaignError("clean GPU baseline retained a fault selector")

    timed_out = False
    return_code = 0
    with gogny_truth_set.gpu_execution_lock("gpu-default") as gpu_lock_wait_sec:
        started_at = utc_now()
        started = time.monotonic()
        try:

            def execute() -> subprocess.CompletedProcess[Any]:
                with (
                    stdout_path.open("w", encoding="utf-8") as stdout,
                    stderr_path.open("w", encoding="utf-8") as stderr,
                ):
                    return subprocess.run(
                        [str(executable_snapshot)],
                        cwd=run_dir,
                        env=environment,
                        stdout=stdout,
                        stderr=stderr,
                        check=False,
                        timeout=timeout_sec,
                    )

            completed = integrity_guard.checked_call(
                "clean GPU subprocess",
                execute,
                authority_files={
                    executable_snapshot: integrity_guard.gpu_snapshot_sha256
                },
            )
            return_code = completed.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            return_code = 124
        elapsed = time.monotonic() - started
    run_evidence_latch = {str(run_dir.resolve()): artifact_tree_snapshot(run_dir)}
    comparison_latches = {
        **run_evidence_latch,
        str(cpu_baseline_root.resolve(strict=True)): artifact_tree_snapshot(
            cpu_baseline_root.resolve(strict=True)
        ),
    }

    input_unchanged = file_sha256(namelist) == input_before
    if file_sha256(case.namelist) != case.hashes["hfbtho_NAMELIST.dat"]:
        raise FaultCampaignError(f"archive namelist changed: {case.namelist}")
    combined_log = "\n".join(
        path.read_text(encoding="utf-8", errors="replace")
        for path in (stdout_path, stderr_path)
    )
    controlled_termination, uncontrolled_markers = classify_controlled_termination(
        return_code, combined_log
    )
    policy_log_markers = parse_stage_fallback_markers(combined_log)
    policy_log_valid = (
        combined_log.count(STAGE_FALLBACK_MARKER) == 0 and not policy_log_markers
    )
    controlled_termination = controlled_termination and policy_log_valid
    fault_markers = parse_fault_markers(combined_log)
    fault_marker_observed = FAULT_MARKER in combined_log
    audit_result = integrity_guard.checked_call(
        "clean GPU audit validation",
        lambda: oracle.validate_gpu_audit_jsonl(
            audit_path,
            selected_mode,
            case.gpu_stage_contracts.get("pass1", ()) if profile is None else (),
            run_dir / oracle.GPU_TRAJECTORY_ARTIFACT if profile is None else None,
        ),
        evidence_roots=(run_dir,),
        evidence_latches=run_evidence_latch,
    )
    audit_valid = bool(audit_result.get("passed"))
    audit_records = read_audit_records(audit_path)
    if profile is not None:
        profile_policy_log = validate_policy_log_markers(
            audit_records,
            combined_log,
            terminal_error_expected=False,
        )
        policy_log_valid = bool(profile_policy_log.get("passed"))
        process_termination_valid, uncontrolled_markers = (
            classify_controlled_termination(return_code, combined_log)
        )
        controlled_termination = process_termination_valid and policy_log_valid
    ownership_valid, forced_owner_valid = integration_gpu_control_ownership_status(
        audit_result, audit_records, profile
    )
    process_valid = bool(
        return_code == 0
        and not timed_out
        and controlled_termination
        and input_unchanged
        and not fault_marker_observed
    )
    if process_valid:
        if profile is None:
            golden_result = integrity_guard.checked_call(
                "clean GPU golden comparison",
                lambda: _golden_scratch_comparison(case, run_dir),
                evidence_roots=(run_dir,),
                evidence_latches=run_evidence_latch,
                authority_files=_case_archive_authority_files(case),
            )
            trajectory_operation = lambda: oracle.compare_run_roots(
                case,
                cpu_baseline_root,
                run_dir,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            )
        else:
            golden_result = {
                "passed": True,
                "reason": "not_applicable_derived_transaction_fixture",
            }
            trajectory_operation = lambda: compare_bounded_trajectory_channels(
                cpu_baseline_root,
                run_dir,
                allow_empty=False,
                minimum_rows=1,
                require_complete=True,
            )
        trajectory_result = integrity_guard.checked_call(
            "clean GPU CPU trajectory comparison",
            trajectory_operation,
            evidence_roots=(cpu_baseline_root, run_dir),
            evidence_latches=comparison_latches,
        )
    else:
        golden_result = {"passed": False, "reason": "clean_gpu_process_failed"}
        trajectory_result = {"passed": False, "reason": "clean_gpu_process_failed"}
    passed, reasons = assess_clean_gpu_baseline(
        return_code=return_code,
        timed_out=timed_out,
        controlled_termination=controlled_termination,
        fault_marker_observed=fault_marker_observed,
        audit_valid=audit_valid,
        ownership_valid=ownership_valid,
        golden_passed=bool(golden_result.get("passed")),
        cpu_trajectory_passed=bool(trajectory_result.get("passed")),
        input_unchanged=input_unchanged,
        policy_log_valid=policy_log_valid,
        forced_owner_valid=forced_owner_valid,
    )
    artifact_inventory = artifact_tree_snapshot(run_dir, exclude=("result.json",))
    if artifact_inventory != run_evidence_latch[str(run_dir.resolve())]:
        raise FaultCampaignError("clean GPU evidence changed after validation")
    result = {
        "executed": True,
        "started_at": started_at,
        "run_dir": str(run_dir),
        "audit_path": str(audit_path),
        "stdout_path": str(stdout_path),
        "stderr_path": str(stderr_path),
        "return_code": return_code,
        "timed_out": timed_out,
        "controlled_termination": controlled_termination,
        "uncontrolled_termination_markers": list(uncontrolled_markers),
        "policy_log_valid": policy_log_valid,
        "policy_log_markers": [asdict(marker) for marker in policy_log_markers],
        "elapsed_sec": elapsed,
        "gpu_lock_wait_sec": gpu_lock_wait_sec,
        "input_unchanged": input_unchanged,
        "profile": profile.name if profile is not None else "",
        "profile_sha256": (
            profile_provenance(profile)["profile_sha256"]
            if profile is not None
            else ""
        ),
        "input_source": str(source_namelist),
        "input_source_sha256": file_sha256(source_namelist),
        "input_sha256": input_before,
        "fault_marker_observed": fault_marker_observed,
        "fault_markers": [asdict(marker) for marker in fault_markers],
        "fault_selectors_sanitized": sorted(
            key
            for key in sanitized_keys
            if key in {FAULT_ENV_STAGE, FAULT_ENV_OCCURRENCE}
        ),
        "audit": audit_result,
        "ownership_valid": ownership_valid,
        "forced_owner_valid": forced_owner_valid,
        "golden": golden_result,
        "fresh_cpu_trajectory": trajectory_result,
        "runtime_environment_provenance": environment_provenance,
        "artifact_inventory": artifact_inventory,
        "control_sha256": str(artifact_inventory["digest"]),
        "failure_code": "" if passed else "clean_gpu_baseline_mismatch",
        "reasons": list(reasons),
        "passed": passed,
    }
    _atomic_write_json(run_dir / "result.json", result)
    return result


def _run_one(
    *,
    case: oracle.CaseSpec,
    executable_snapshot: Path,
    spec: FaultSpec,
    mode: str,
    output_root: Path,
    timeout_sec: int,
    cpu_baseline_root: Path,
    clean_gpu_baseline_root: Path,
    integrity_guard: CampaignIntegrityGuard,
    profile: FaultFixtureProfile | None = None,
    namelist_source: Path | None = None,
) -> FaultRunResult:
    run_dir = output_root / spec.slug / mode
    run_dir.mkdir(parents=True, exist_ok=False)
    namelist = run_dir / "hfbtho_NAMELIST.dat"
    source_namelist = (namelist_source or case.namelist).resolve(strict=True)
    shutil.copy2(source_namelist, namelist)
    namelist.chmod(namelist.stat().st_mode & ~0o222)
    input_before = file_sha256(namelist)

    audit_path = (run_dir / "gpu_audit.jsonl").resolve()
    stdout_path = run_dir / "run.log"
    stderr_path = run_dir / "stderr.log"
    environment, delta, sanitized_keys = profile_run_environment(
        profile,
        role="gpu_injected",
        mode=mode,
        audit_path=audit_path,
        spec=spec,
    )
    environment_provenance = runtime_environment_provenance(
        environment, delta, sanitized_keys
    )

    timed_out = False
    return_code = 0
    with gogny_truth_set.gpu_execution_lock("gpu-default") as gpu_lock_wait_sec:
        started_at = utc_now()
        started = time.monotonic()
        try:

            def execute() -> subprocess.CompletedProcess[Any]:
                with (
                    stdout_path.open("w", encoding="utf-8") as stdout,
                    stderr_path.open("w", encoding="utf-8") as stderr,
                ):
                    return subprocess.run(
                        [str(executable_snapshot)],
                        cwd=run_dir,
                        env=environment,
                        stdout=stdout,
                        stderr=stderr,
                        check=False,
                        timeout=timeout_sec,
                    )

            completed = integrity_guard.checked_call(
                f"fault {spec.slug} {mode} subprocess",
                execute,
                authority_files={
                    executable_snapshot: integrity_guard.gpu_snapshot_sha256
                },
            )
            return_code = completed.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            return_code = 124
        elapsed = time.monotonic() - started
    run_evidence_latch = {str(run_dir.resolve()): artifact_tree_snapshot(run_dir)}
    comparison_latches = {
        **run_evidence_latch,
        str(cpu_baseline_root.resolve(strict=True)): artifact_tree_snapshot(
            cpu_baseline_root.resolve(strict=True)
        ),
        str(clean_gpu_baseline_root.resolve(strict=True)): artifact_tree_snapshot(
            clean_gpu_baseline_root.resolve(strict=True)
        ),
    }

    if file_sha256(namelist) != input_before:
        raise FaultCampaignError(f"solver mutated pinned input: {run_dir}")
    if file_sha256(case.namelist) != case.hashes["hfbtho_NAMELIST.dat"]:
        raise FaultCampaignError(f"archive namelist changed: {case.namelist}")

    combined_log = "\n".join(
        path.read_text(encoding="utf-8", errors="replace")
        for path in (stdout_path, stderr_path)
    )
    controlled_termination, uncontrolled_markers = classify_controlled_termination(
        return_code, combined_log
    )
    fault_marker_result = validate_fault_injection_marker(combined_log, spec)
    markers = parse_fault_markers(combined_log)
    raw_fault_marker_count = int(fault_marker_result["raw_marker_count"])
    injection_observed = bool(fault_marker_result["passed"])
    records = read_audit_records(audit_path)
    matching_error, matching_fallback = matching_policy_records(
        records, mode=mode, fault_stage=spec.stage, occurrence=spec.occurrence
    )
    expected_outcome = expected_outcome_for_fault(spec.stage, spec.occurrence)
    recoverable_auto = mode == "auto" and expected_outcome == "recoverable"
    required_contracts = (
        case.gpu_stage_contracts.get("pass1", ())
        if recoverable_auto and profile is None
        else ()
    )
    trajectory_artifact = (
        run_dir / oracle.GPU_TRAJECTORY_ARTIFACT
        if recoverable_auto and profile is None
        else None
    )
    base_audit_result = integrity_guard.checked_call(
        f"fault {spec.slug} {mode} base audit validation",
        lambda: oracle.validate_gpu_audit_jsonl(
            audit_path, mode, required_contracts, trajectory_artifact
        ),
        evidence_roots=(run_dir,),
        evidence_latches=run_evidence_latch,
    )
    audit_result = integrity_guard.checked_call(
        f"fault {spec.slug} {mode} fault audit validation",
        lambda: validate_fault_audit(
            records=records,
            base_result=base_audit_result,
            mode=mode,
            spec=spec,
            expected_outcome=expected_outcome,
            case=case,
            required_contracts=required_contracts,
            trajectory_artifact=trajectory_artifact,
        ),
        evidence_roots=(run_dir,),
        evidence_latches=run_evidence_latch,
    )
    audit_valid = bool(audit_result.get("passed"))
    forced_owner_valid = forced_gpu_workload_audit_valid(records)
    terminal_error_expected = mode == "required" or expected_outcome == "fatal"
    policy_marker_required = bool(audit_result.get("policy_marker_required", True))
    marker_exempt_events = (
        (audit_stage_for_fault(spec.stage, spec.occurrence),)
        if terminal_error_expected and not policy_marker_required
        else ()
    )
    policy_log_result = validate_policy_log_markers(
        records,
        combined_log,
        terminal_error_expected=terminal_error_expected,
        marker_exempt_events=marker_exempt_events,
    )
    policy_log_valid = bool(policy_log_result.get("passed"))
    checked_stop_result = validate_checked_termination(
        return_code=return_code,
        combined_log=combined_log,
        policy_log_result=policy_log_result,
        terminal_error_expected=terminal_error_expected,
        policy_marker_required=policy_marker_required,
    )
    checked_stop_valid = bool(checked_stop_result.get("passed"))
    controlled_termination = (
        controlled_termination and policy_log_valid and checked_stop_valid
    )
    if profile is not None:
        golden_result = {
            "passed": True,
            "reason": "not_applicable_derived_transaction_fixture",
        }
    elif mode == "auto" and return_code == 0 and not timed_out:
        golden_result = integrity_guard.checked_call(
            f"fault {spec.slug} {mode} golden comparison",
            lambda: _golden_scratch_comparison(case, run_dir),
            evidence_roots=(run_dir,),
            evidence_latches=run_evidence_latch,
            authority_files=_case_archive_authority_files(case),
        )
    else:
        golden_result = {"passed": False, "reason": "not_applicable"}
    golden_passed = (
        bool(golden_result.get("passed"))
        if mode == "auto" or profile is not None
        else False
    )
    if profile is not None:
        prefix_result = integrity_guard.checked_call(
            f"fault {spec.slug} {mode} bounded trajectory prefix comparison",
            lambda: compare_injected_trajectory_prefixes(
                cpu_control_root=cpu_baseline_root,
                gpu_control_root=clean_gpu_baseline_root,
                injected_root=run_dir,
                profile=profile,
                spec=spec,
                require_complete=(
                    mode == "auto" and expected_outcome == "recoverable"
                ),
            ),
            evidence_roots=(cpu_baseline_root, clean_gpu_baseline_root, run_dir),
            evidence_latches=comparison_latches,
        )
        trajectory_result = prefix_result["cpu_control_prefix"]
        clean_trajectory_result = prefix_result["gpu_control_prefix"]
    elif (
        mode == "auto"
        and expected_outcome == "recoverable"
        and return_code == 0
        and not timed_out
    ):
        trajectory_result = integrity_guard.checked_call(
            f"fault {spec.slug} {mode} CPU trajectory comparison",
            lambda: oracle.compare_run_roots(
                case,
                cpu_baseline_root,
                run_dir,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            ),
            evidence_roots=(cpu_baseline_root, run_dir),
            evidence_latches={
                key: comparison_latches[key]
                for key in (
                    str(cpu_baseline_root.resolve(strict=True)),
                    str(run_dir.resolve()),
                )
            },
        )
    else:
        trajectory_result = {
            "passed": expected_outcome != "recoverable" or mode != "auto",
            "reason": "not_applicable",
        }
    cpu_trajectory_passed = bool(trajectory_result.get("passed"))
    if profile is not None:
        pass
    elif (
        mode == "auto"
        and expected_outcome == "recoverable"
        and return_code == 0
        and not timed_out
        and controlled_termination
    ):
        clean_trajectory_result = integrity_guard.checked_call(
            f"fault {spec.slug} {mode} clean GPU trajectory comparison",
            lambda: oracle.compare_run_roots(
                case,
                clean_gpu_baseline_root,
                run_dir,
                energy_tol=oracle.DEFAULT_ENERGY_TOL,
                observable_tol=oracle.DEFAULT_OBSERVABLE_TOL,
                row_numeric_tol=oracle.DEFAULT_ROW_NUMERIC_TOL,
            ),
            evidence_roots=(clean_gpu_baseline_root, run_dir),
            evidence_latches={
                key: comparison_latches[key]
                for key in (
                    str(clean_gpu_baseline_root.resolve(strict=True)),
                    str(run_dir.resolve()),
                )
            },
        )
    else:
        clean_trajectory_result = {
            "passed": expected_outcome != "recoverable" or mode != "auto",
            "reason": "not_applicable",
        }
    clean_gpu_trajectory_passed = bool(clean_trajectory_result.get("passed"))
    trajectory_prefix_passed = bool(
        prefix_result.get("passed") if profile is not None else True
    )
    host_publication_valid = bool(audit_result.get("host_publication_valid"))
    publication_proof_valid = bool(audit_result.get("publication_proof_valid"))
    policy_record = audit_result.get("correlated_policy_record", {})
    if not isinstance(policy_record, dict):
        policy_record = {}
    passed, reasons = assess_run(
        mode=mode,
        return_code=return_code,
        timed_out=timed_out,
        controlled_termination=controlled_termination,
        checked_stop_valid=checked_stop_valid,
        policy_log_valid=policy_log_valid,
        injection_observed=injection_observed,
        audit_valid=audit_valid,
        matching_error_observed=matching_error,
        matching_fallback_observed=matching_fallback,
        golden_passed=golden_passed,
        cpu_trajectory_passed=cpu_trajectory_passed,
        clean_gpu_trajectory_passed=clean_gpu_trajectory_passed,
        host_publication_valid=host_publication_valid,
        publication_proof_valid=publication_proof_valid,
        expected_outcome=expected_outcome,
        trajectory_prefix_passed=trajectory_prefix_passed,
        forced_owner_valid=forced_owner_valid,
    )
    artifact_inventory = artifact_tree_snapshot(run_dir, exclude=("result.json",))
    if artifact_inventory != run_evidence_latch[str(run_dir.resolve())]:
        raise FaultCampaignError(
            f"fault evidence changed after validation: {spec.slug}/{mode}"
        )
    result = FaultRunResult(
        stage=spec.stage,
        occurrence=spec.occurrence,
        expected_outcome=expected_outcome,
        mode=mode,
        return_code=return_code,
        timed_out=timed_out,
        controlled_termination=controlled_termination,
        uncontrolled_termination_markers=uncontrolled_markers,
        checked_stop_valid=checked_stop_valid,
        checked_stop_reason=str(checked_stop_result.get("reason", "")),
        checked_stop_marker_count=int(checked_stop_result.get("marker_count", 0)),
        policy_log_valid=policy_log_valid,
        policy_log_reason=str(policy_log_result.get("reason", "")),
        policy_log_marker_count=int(policy_log_result.get("marker_count", 0)),
        elapsed_sec=elapsed,
        injection_observed=injection_observed,
        fault_marker_raw_count=raw_fault_marker_count,
        audit_valid=audit_valid,
        matching_error_observed=matching_error,
        matching_fallback_observed=matching_fallback,
        golden_passed=golden_passed,
        cpu_trajectory_passed=cpu_trajectory_passed,
        clean_gpu_trajectory_passed=clean_gpu_trajectory_passed,
        host_publication_valid=host_publication_valid,
        publication_proof_valid=publication_proof_valid,
        correlated_policy_sequence=int(policy_record.get("sequence", -1)),
        correlated_policy_iteration=int(policy_record.get("iteration", -1)),
        correlated_policy_generation=int(policy_record.get("generation", -1)),
        correlated_policy_species=str(policy_record.get("species", "")),
        correlated_policy_owner=str(policy_record.get("owner", "")),
        passed=passed,
        reasons=reasons,
        run_dir=str(run_dir),
        audit_path=str(audit_path),
        stdout_path=str(stdout_path),
        stderr_path=str(stderr_path),
        artifact_inventory_digest=str(artifact_inventory["digest"]),
        artifact_count=int(artifact_inventory["file_count"]),
        profile=profile.name if profile is not None else "",
        profile_sha256=(
            str(profile_provenance(profile)["profile_sha256"])
            if profile is not None
            else ""
        ),
        runner_kind=profile.runner_kind if profile is not None else "integration",
        base_input_sha256=case.hashes["hfbtho_NAMELIST.dat"],
        derived_input_sha256=file_sha256(source_namelist),
        cpu_control_sha256=str(
            artifact_tree_snapshot(cpu_baseline_root)["digest"]
        ),
        gpu_control_sha256=str(
            artifact_tree_snapshot(clean_gpu_baseline_root)["digest"]
        ),
        trajectory_prefix_passed=trajectory_prefix_passed,
        forced_owner_valid=forced_owner_valid,
    )
    _atomic_write_json(
        run_dir / "result.json",
        {
            **asdict(result),
            "audit": audit_result,
            "base_audit": base_audit_result,
            "golden": golden_result,
            "fresh_cpu_trajectory": trajectory_result,
            "clean_gpu_trajectory": clean_trajectory_result,
            "bounded_trajectory_prefix": (
                prefix_result if profile is not None else {"passed": True, "reason": "legacy_full_run"}
            ),
            "fault_markers": [asdict(marker) for marker in markers],
            "fault_marker_validation": fault_marker_result,
            "policy_log": policy_log_result,
            "checked_stop": checked_stop_result,
            "runtime_environment_provenance": environment_provenance,
            "artifact_inventory": artifact_inventory,
            "started_at": started_at,
            "gpu_lock_wait_sec": gpu_lock_wait_sec,
            "profile_provenance": (
                profile_provenance(profile) if profile is not None else {}
            ),
            "input_source": str(source_namelist),
            "input_source_sha256": file_sha256(source_namelist),
            "input_sha256": input_before,
            "fault_environment": {
                FAULT_ENV_STAGE: spec.stage,
                FAULT_ENV_OCCURRENCE: str(spec.occurrence),
                "HFBTHO_GPU_MODE": mode,
            },
        },
    )
    return result


def _run_native_harness_one(
    *,
    executable_snapshot: Path,
    executable_sha256: str,
    static_contract: dict[str, Any],
    profile: FaultFixtureProfile,
    spec: FaultSpec,
    mode: str,
    output_root: Path,
    timeout_sec: int,
    integrity_guard: CampaignIntegrityGuard,
    case_for_audit_contract: oracle.CaseSpec,
) -> FaultRunResult:
    """Execute the real WEL snapshot bridge fixture and verify its attestation."""

    if profile.runner_kind != "native_harness" or spec not in profile.specs:
        raise FaultCampaignError("native harness runner/profile mismatch")
    if not static_contract.get("passed"):
        raise FaultCampaignError("native harness static contract is not valid")
    if file_sha256(executable_snapshot) != executable_sha256:
        raise FaultCampaignError("native harness snapshot changed before execution")
    run_dir = output_root / profile.name / spec.slug / mode
    run_dir.mkdir(parents=True, exist_ok=False)
    audit_path = (run_dir / "gpu_audit.jsonl").resolve()
    stdout_path = run_dir / "run.log"
    stderr_path = run_dir / "stderr.log"
    runtime_attestation_path = run_dir / NATIVE_HARNESS_RUNTIME_ATTESTATION
    environment, delta, sanitized_keys = profile_run_environment(
        profile,
        role="native_harness",
        mode=mode,
        audit_path=audit_path,
        spec=spec,
    )
    environment["HFBTHO_GPU_NATIVE_ATTESTATION_FILE"] = str(
        runtime_attestation_path.resolve()
    )
    delta["HFBTHO_GPU_NATIVE_ATTESTATION_FILE"] = str(
        runtime_attestation_path.resolve()
    )
    environment_provenance = runtime_environment_provenance(
        environment, delta, sanitized_keys
    )
    timed_out = False
    return_code = 0
    with gogny_truth_set.gpu_execution_lock("gpu-default") as gpu_lock_wait_sec:
        started_at = utc_now()
        started = time.monotonic()
        try:

            def execute() -> subprocess.CompletedProcess[Any]:
                with (
                    stdout_path.open("w", encoding="utf-8") as stdout,
                    stderr_path.open("w", encoding="utf-8") as stderr,
                ):
                    return subprocess.run(
                        [str(executable_snapshot)],
                        cwd=run_dir,
                        env=environment,
                        stdout=stdout,
                        stderr=stderr,
                        check=False,
                        timeout=timeout_sec,
                    )

            completed = integrity_guard.checked_call(
                f"native harness {spec.slug} {mode} subprocess",
                execute,
                authority_files={executable_snapshot: executable_sha256},
            )
            return_code = completed.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            return_code = 124
        elapsed = time.monotonic() - started
    if file_sha256(executable_snapshot) != executable_sha256:
        raise FaultCampaignError("native harness snapshot changed during execution")
    run_evidence_latch = {str(run_dir.resolve()): artifact_tree_snapshot(run_dir)}
    combined_log = "\n".join(
        path.read_text(encoding="utf-8", errors="replace")
        for path in (stdout_path, stderr_path)
    )
    controlled_termination, uncontrolled_markers = classify_controlled_termination(
        return_code, combined_log
    )
    marker_result = validate_fault_injection_marker(combined_log, spec)
    markers = parse_fault_markers(combined_log)
    records = read_audit_records(audit_path)
    matching_error, matching_fallback = matching_policy_records(
        records, mode=mode, fault_stage=spec.stage, occurrence=spec.occurrence
    )
    base_audit = integrity_guard.checked_call(
        f"native harness {spec.slug} {mode} base audit validation",
        lambda: oracle.validate_gpu_audit_jsonl(audit_path, mode, (), None),
        evidence_roots=(run_dir,),
        evidence_latches=run_evidence_latch,
    )
    fault_audit = integrity_guard.checked_call(
        f"native harness {spec.slug} {mode} fault audit validation",
        lambda: validate_fault_audit(
            records=records,
            base_result=base_audit,
            mode=mode,
            spec=spec,
            expected_outcome="fatal",
            case=case_for_audit_contract,
            required_contracts=(),
            trajectory_artifact=None,
        ),
        evidence_roots=(run_dir,),
        evidence_latches=run_evidence_latch,
    )
    policy_log_result = validate_policy_log_markers(
        records,
        combined_log,
        terminal_error_expected=True,
    )
    checked_stop_result = validate_checked_termination(
        return_code=return_code,
        combined_log=combined_log,
        policy_log_result=policy_log_result,
        terminal_error_expected=True,
        policy_marker_required=True,
    )
    runtime_attestation = validate_native_harness_runtime_attestation(
        runtime_attestation_path,
        profile=profile,
        spec=spec,
        mode=mode,
    )
    controlled_termination = bool(
        controlled_termination
        and policy_log_result.get("passed")
        and checked_stop_result.get("passed")
    )
    passed, reasons = assess_run(
        mode=mode,
        return_code=return_code,
        timed_out=timed_out,
        controlled_termination=controlled_termination,
        checked_stop_valid=bool(checked_stop_result.get("passed")),
        policy_log_valid=bool(policy_log_result.get("passed")),
        injection_observed=bool(marker_result.get("passed")),
        audit_valid=bool(fault_audit.get("passed")),
        matching_error_observed=matching_error,
        matching_fallback_observed=matching_fallback,
        golden_passed=True,
        cpu_trajectory_passed=True,
        clean_gpu_trajectory_passed=True,
        host_publication_valid=bool(fault_audit.get("host_publication_valid")),
        publication_proof_valid=bool(
            fault_audit.get("publication_proof_valid")
            and runtime_attestation.get("passed")
        ),
        expected_outcome="fatal",
        trajectory_prefix_passed=True,
        forced_owner_valid=True,
    )
    if not runtime_attestation.get("passed"):
        reasons = tuple((*reasons, "native_runtime_attestation_invalid"))
        passed = False
    policy_record = fault_audit.get("correlated_policy_record", {})
    if not isinstance(policy_record, dict):
        policy_record = {}
    artifact_inventory = artifact_tree_snapshot(run_dir, exclude=("result.json",))
    if artifact_inventory != run_evidence_latch[str(run_dir.resolve())]:
        raise FaultCampaignError("native harness evidence changed after validation")
    result = FaultRunResult(
        stage=spec.stage,
        occurrence=spec.occurrence,
        expected_outcome="fatal",
        mode=mode,
        return_code=return_code,
        timed_out=timed_out,
        controlled_termination=controlled_termination,
        uncontrolled_termination_markers=uncontrolled_markers,
        checked_stop_valid=bool(checked_stop_result.get("passed")),
        checked_stop_reason=str(checked_stop_result.get("reason", "")),
        checked_stop_marker_count=int(checked_stop_result.get("marker_count", 0)),
        policy_log_valid=bool(policy_log_result.get("passed")),
        policy_log_reason=str(policy_log_result.get("reason", "")),
        policy_log_marker_count=int(policy_log_result.get("marker_count", 0)),
        elapsed_sec=elapsed,
        injection_observed=bool(marker_result.get("passed")),
        fault_marker_raw_count=int(marker_result.get("raw_marker_count", 0)),
        audit_valid=bool(fault_audit.get("passed")),
        matching_error_observed=matching_error,
        matching_fallback_observed=matching_fallback,
        golden_passed=True,
        cpu_trajectory_passed=True,
        clean_gpu_trajectory_passed=True,
        host_publication_valid=bool(fault_audit.get("host_publication_valid")),
        publication_proof_valid=bool(
            fault_audit.get("publication_proof_valid")
            and runtime_attestation.get("passed")
        ),
        correlated_policy_sequence=int(policy_record.get("sequence", -1)),
        correlated_policy_iteration=int(policy_record.get("iteration", -1)),
        correlated_policy_generation=int(policy_record.get("generation", -1)),
        correlated_policy_species=str(policy_record.get("species", "")),
        correlated_policy_owner=str(policy_record.get("owner", "")),
        passed=passed,
        reasons=reasons,
        run_dir=str(run_dir),
        audit_path=str(audit_path),
        stdout_path=str(stdout_path),
        stderr_path=str(stderr_path),
        artifact_inventory_digest=str(artifact_inventory["digest"]),
        artifact_count=int(artifact_inventory["file_count"]),
        profile=profile.name,
        profile_sha256=str(profile_provenance(profile)["profile_sha256"]),
        runner_kind="native_harness",
        trajectory_prefix_passed=True,
        forced_owner_valid=True,
    )
    _atomic_write_json(
        run_dir / "result.json",
        {
            **asdict(result),
            "profile_provenance": profile_provenance(profile),
            "static_harness_contract": static_contract,
            "runtime_harness_attestation": runtime_attestation,
            "base_audit": base_audit,
            "audit": fault_audit,
            "fault_markers": [asdict(marker) for marker in markers],
            "fault_marker_validation": marker_result,
            "policy_log": policy_log_result,
            "checked_stop": checked_stop_result,
            "runtime_environment_provenance": environment_provenance,
            "artifact_inventory": artifact_inventory,
            "started_at": started_at,
            "gpu_lock_wait_sec": gpu_lock_wait_sec,
        },
    )
    return result


def _run_single_case_diagnostic_campaign(args: argparse.Namespace) -> int:
    profile = resolve_targeted_diagnostic_profile(getattr(args, "profile", None))
    specs = tuple(args.fault or (parse_fault_spec(item) for item in DEFAULT_FAULTS))
    reject_deferred_unreachable_specs(specs)
    validate_targeted_profile_specs(profile, specs)
    # Reject latent/unassigned selectors before hashing authorities, loading
    # manifests, or inspecting executable provenance.  A direct diagnostic
    # request must not make an unreachable selector look partly executed.
    entry_source_latch = _source_snapshot()
    entry_control_latch = _control_file_snapshot()
    entry_loaded_control_latch = loaded_control_module_provenance(entry_control_latch)
    manifest = oracle.load_manifest(args.manifest)
    case_name = profile.base_case if profile is not None else args.case
    case = _case_by_name(manifest, case_name)
    executable = args.gpu_exe.resolve()
    cpu_executable = args.cpu_exe.resolve()
    build = oracle._verified_build_provenance(  # type: ignore[attr-defined]
        executable,
        "gpu",
        allow_unverified=args.allow_unverified_build_provenance,
    )
    cpu_build = oracle._verified_build_provenance(  # type: ignore[attr-defined]
        cpu_executable,
        "cpu",
        allow_unverified=args.allow_unverified_build_provenance,
    )
    modes = ("auto", "required") if args.mode == "both" else (args.mode,)
    inventory = fault_inventory_payload(
        specs, case_name=case.name, modes=modes, keep_going=args.keep_going
    )
    if inventory["unknown_selected_selectors"]:
        raise FaultCampaignError(
            "selected fault selector is not source-declared: "
            + ",".join(inventory["unknown_selected_selectors"])
        )
    if inventory["duplicate_selected_specs"]:
        raise FaultCampaignError("duplicate fault specifications are not permitted")
    runnable_specs = {
        (value.stage, value.occurrence)
        for value in (
            *(parse_fault_spec(item) for item in DEFAULT_FAULTS),
            *(parse_fault_spec(item) for item in NON_RUN5_FAULTS),
        )
    }
    unclassified = sorted(
        f"{value.stage}:{value.occurrence}"
        for value in specs
        if (value.stage, value.occurrence) not in runnable_specs
    )
    if unclassified:
        raise FaultCampaignError(
            "selected source fault lacks explicit outcome/reachability metadata: "
            + ",".join(unclassified)
        )
    if inventory["full_m0_selection"] and not args.keep_going:
        raise FaultCampaignError(
            "the full M0 campaign requires --keep-going so every declared M0 "
            "specification is exercised"
        )
    output_root = args.output_root.resolve()
    oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
        manifest, output_root, option="--output-root"
    )
    if output_root.exists() or output_root.is_symlink():
        raise FaultCampaignError(f"refusing to reuse output root: {output_root}")
    output_root.mkdir(parents=True)
    oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
        manifest, output_root, option="--output-root"
    )
    snapshot = output_root / "hfbtho_gpu.snapshot"
    cpu_snapshot = output_root / "hfbtho_cpu.snapshot"
    snapshot_hash = snapshot_executable(executable, snapshot, build, label="GPU")
    cpu_snapshot_hash = snapshot_executable(
        cpu_executable, cpu_snapshot, cpu_build, label="CPU"
    )
    profile_provenance_payload = (
        profile_provenance(profile) if profile is not None else {}
    )
    input_provenance: dict[str, Any] = {}
    namelist_source: Path | None = None

    with CampaignIntegrityGuard(
        manifest=manifest,
        gpu_snapshot=snapshot,
        gpu_snapshot_sha256=snapshot_hash,
        cpu_snapshot=cpu_snapshot,
        cpu_snapshot_sha256=cpu_snapshot_hash,
        output_root=output_root,
        source_latch=entry_source_latch,
        control_latch=entry_control_latch,
        loaded_control_latch=entry_loaded_control_latch,
    ) as integrity_guard:
        if profile is not None:
            input_root = output_root / "input"
            input_root.mkdir()
            namelist_source = input_root / "hfbtho_NAMELIST.dat"
            input_provenance = integrity_guard.checked_call(
                f"derive targeted input for {profile.name}",
                lambda: derive_profile_namelist(
                    profile=profile,
                    case=case,
                    destination=namelist_source,
                ),
                authority_files={
                    case.namelist: case.hashes["hfbtho_NAMELIST.dat"]
                },
            )
            input_provenance_path = input_root / "input_provenance.json"
            _atomic_write_json(input_provenance_path, input_provenance)
            input_provenance_path.chmod(
                input_provenance_path.stat().st_mode & ~0o222
            )
            integrity_guard.register_evidence_tree(input_root)
        cpu_baseline = _run_cpu_baseline(
            case=case,
            executable_snapshot=cpu_snapshot,
            output_root=output_root,
            timeout_sec=args.timeout or case.timeout_sec,
            integrity_guard=integrity_guard,
            profile=profile,
            namelist_source=namelist_source,
        )
        integrity_guard.register_evidence_tree(Path(str(cpu_baseline["run_dir"])))
        cpu_baseline_snapshot = output_root / "cpu_baseline.pinned"
        integrity_guard.checked_call(
            "CPU baseline immutable copy",
            lambda: copy_immutable_evidence_tree(
                Path(str(cpu_baseline["run_dir"])), cpu_baseline_snapshot
            ),
            evidence_roots=(Path(str(cpu_baseline["run_dir"])),),
        )
        integrity_guard.register_evidence_tree(cpu_baseline_snapshot)
        results: list[FaultRunResult] = []
        clean_gpu_baseline = _not_run_clean_gpu_baseline("cpu_baseline_failed")
        clean_gpu_baseline_snapshot: Path | None = None
        if cpu_baseline["passed"]:
            clean_gpu_baseline = _run_clean_gpu_baseline(
                case=case,
                executable_snapshot=snapshot,
                output_root=output_root,
                timeout_sec=args.timeout or case.timeout_sec,
                cpu_baseline_root=cpu_baseline_snapshot,
                integrity_guard=integrity_guard,
                profile=profile,
                namelist_source=namelist_source,
            )
            clean_state = "PASS" if clean_gpu_baseline["passed"] else "FAIL"
            print(
                f"[{clean_state}] clean_gpu_baseline mode=auto "
                f"return_code={clean_gpu_baseline['return_code']} "
                f"reasons={','.join(clean_gpu_baseline['reasons']) or '-'}"
            )
            integrity_guard.register_evidence_tree(
                Path(str(clean_gpu_baseline["run_dir"]))
            )
            clean_gpu_baseline_snapshot = output_root / "clean_gpu_baseline.pinned"
            integrity_guard.checked_call(
                "clean GPU baseline immutable copy",
                lambda: copy_immutable_evidence_tree(
                    Path(str(clean_gpu_baseline["run_dir"])),
                    clean_gpu_baseline_snapshot,
                ),
                evidence_roots=(Path(str(clean_gpu_baseline["run_dir"])),),
            )
            integrity_guard.register_evidence_tree(clean_gpu_baseline_snapshot)
        if clean_gpu_baseline["passed"]:
            if clean_gpu_baseline_snapshot is None:
                raise FaultCampaignError("clean GPU baseline snapshot is missing")
            for spec in specs:
                for mode in modes:
                    result = _run_one(
                        case=case,
                        executable_snapshot=snapshot,
                        spec=spec,
                        mode=mode,
                        output_root=output_root,
                        timeout_sec=args.timeout or case.timeout_sec,
                        cpu_baseline_root=cpu_baseline_snapshot,
                        clean_gpu_baseline_root=clean_gpu_baseline_snapshot,
                        integrity_guard=integrity_guard,
                        profile=profile,
                        namelist_source=namelist_source,
                    )
                    results.append(result)
                    integrity_guard.register_evidence_tree(Path(result.run_dir))
                    state = "PASS" if result.passed else "FAIL"
                    print(
                        f"[{state}] stage={spec.stage} occurrence={spec.occurrence} "
                        f"mode={mode} return_code={result.return_code} "
                        f"reasons={','.join(result.reasons) or '-'}"
                    )
                    if not result.passed and not args.keep_going:
                        break
                if results and not results[-1].passed and not args.keep_going:
                    break

    integrity = integrity_guard.result
    source_unchanged = bool(integrity["source_unchanged"])
    archive_unchanged = bool(integrity["archive_unchanged"])
    snapshot_unchanged = bool(integrity["snapshot_unchanged"])
    cpu_snapshot_unchanged = bool(integrity["cpu_snapshot_unchanged"])
    evidence_unchanged = bool(integrity["evidence_unchanged"])
    control_files_unchanged = bool(integrity["control_files_unchanged"])
    output_root_outside_archive = bool(integrity["output_root_outside_archive"])
    expected_result_count = len(specs) * len(modes)
    all_selected_executed = len(results) == expected_result_count
    selected_categories = sorted({fault_category(value) for value in specs})
    passed_categories = sorted(
        category
        for category in selected_categories
        if any(
            result.passed
            and fault_category(FaultSpec(result.stage, result.occurrence)) == category
            for result in results
        )
    )
    fully_passed_categories = sorted(
        category
        for category in selected_categories
        if (
            any(
                fault_category(FaultSpec(result.stage, result.occurrence)) == category
                for result in results
            )
            and all(
                result.passed
                for result in results
                if fault_category(FaultSpec(result.stage, result.occurrence))
                == category
            )
        )
    )
    m0_categories_complete = M0_REQUIRED_FAULT_CATEGORIES.issubset(
        fully_passed_categories
    )
    verified_builds = (
        build.get("status") == "verified" and cpu_build.get("status") == "verified"
    )
    integrity_passed = campaign_integrity_passed(integrity)
    campaign_reasons: list[str] = []
    if not cpu_baseline["passed"]:
        campaign_reasons.append("cpu_baseline_mismatch")
    if not clean_gpu_baseline["passed"]:
        campaign_reasons.append("clean_gpu_baseline_mismatch")
    if not all_selected_executed:
        campaign_reasons.append("selected_fault_runs_incomplete")
    if any(not result.passed for result in results):
        campaign_reasons.append("fault_run_failed")
    if not integrity_passed:
        campaign_reasons.append("campaign_integrity_failed")
    if not verified_builds:
        campaign_reasons.append("build_provenance_unverified")
    passed = campaign_passes(
        results=results,
        expected_result_count=expected_result_count,
        cpu_baseline_passed=bool(cpu_baseline["passed"]),
        clean_gpu_baseline_passed=bool(clean_gpu_baseline["passed"]),
        integrity_passed=integrity_passed,
        verified_builds=verified_builds,
    )
    m0_certified, comprehensive_source_inventory_certified = certification_flags(
        passed=passed,
        verified_builds=verified_builds,
        inventory=inventory,
        m0_categories_complete=m0_categories_complete,
    )
    summary = {
        "schema_version": 1,
        "generated_at": utc_now(),
        "case": case.name,
        "diagnostic_route": (
            "targeted_profile" if profile is not None else "legacy_single_case"
        ),
        "profile_provenance": profile_provenance_payload,
        "input_provenance": input_provenance,
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "gpu_executable": str(executable),
        "gpu_snapshot": str(snapshot),
        "gpu_snapshot_sha256": snapshot_hash,
        "build": build,
        "cpu_executable": str(cpu_executable),
        "cpu_snapshot": str(cpu_snapshot),
        "cpu_snapshot_sha256": cpu_snapshot_hash,
        "cpu_build": cpu_build,
        "cpu_baseline": cpu_baseline,
        "clean_gpu_baseline": clean_gpu_baseline,
        "source_unchanged": source_unchanged,
        "archive_unchanged": archive_unchanged,
        "snapshot_unchanged": snapshot_unchanged,
        "cpu_snapshot_unchanged": cpu_snapshot_unchanged,
        "evidence_unchanged": evidence_unchanged,
        "control_files_unchanged": control_files_unchanged,
        "output_root_outside_archive": output_root_outside_archive,
        "integrity_passed": integrity_passed,
        "integrity": integrity,
        "verified_builds": verified_builds,
        "inventory": inventory,
        "selected_fault_categories": selected_categories,
        "passed_fault_categories": passed_categories,
        "fully_passed_fault_categories": fully_passed_categories,
        "required_m0_fault_categories": sorted(M0_REQUIRED_FAULT_CATEGORIES),
        "m0_categories_complete": m0_categories_complete,
        "expected_result_count": expected_result_count,
        "executed_result_count": len(results),
        "all_selected_executed": all_selected_executed,
        "m0_certified": m0_certified,
        "comprehensive_source_inventory_certified": (
            comprehensive_source_inventory_certified
        ),
        "reasons": campaign_reasons,
        "passed": passed,
        "results": [asdict(result) for result in results],
    }
    # ``publish_campaign_summary`` performs comprehensive checks immediately
    # before and after atomic publication.  Repeating one here would hash the
    # same complete evidence corpus three consecutive times.
    publish_campaign_summary(
        output_root=output_root,
        summary=summary,
        integrity_guard=integrity_guard,
    )
    return 0 if passed else 1


def _run_profile_campaign(args: argparse.Namespace) -> int:
    """Run the exact bounded reachable-selector certification matrix."""

    if args.mode != "both":
        raise FaultCampaignError(
            "bounded profile certification requires --mode both"
        )
    if not args.keep_going:
        raise FaultCampaignError(
            "bounded profile certification requires --keep-going"
        )
    partition = validate_certification_profile_partition()
    if not partition["passed"]:
        partition_errors = (
            partition["duplicate_specs"]
            + partition["missing_specs"]
            + partition["extra_specs"]
            + partition["deferred_overlap_specs"]
            + partition["invalid_profiles"]
        )
        if not partition["deferred_contract_satisfied"]:
            partition_errors.append("deferred_contract_unsatisfied")
        raise FaultCampaignError(
            "certification profile partition invalid: "
            + ",".join(partition_errors)
        )
    entry_source_latch = _source_snapshot()
    entry_control_latch = _control_file_snapshot()
    entry_loaded_control_latch = loaded_control_module_provenance(entry_control_latch)
    manifest = oracle.load_manifest(args.manifest)
    harness_profile = next(
        profile
        for profile in CERTIFICATION_PROFILES
        if profile.runner_kind == "native_harness"
    )
    executable = args.gpu_exe.resolve()
    cpu_executable = args.cpu_exe.resolve()
    build = oracle._verified_build_provenance(  # type: ignore[attr-defined]
        executable,
        "gpu",
        allow_unverified=args.allow_unverified_build_provenance,
    )
    cpu_build = oracle._verified_build_provenance(  # type: ignore[attr-defined]
        cpu_executable,
        "cpu",
        allow_unverified=args.allow_unverified_build_provenance,
    )
    native_contract = validate_native_harness_contract(
        getattr(args, "native_harness_exe", None),
        getattr(args, "native_harness_attestation", None),
        profile=harness_profile,
        production_build=build,
    )
    if not native_contract["passed"]:
        raise FaultCampaignError(
            "native WEL-brin harness contract unavailable: "
            + ",".join(native_contract["reasons"])
        )

    output_root = args.output_root.resolve()
    oracle._assert_destination_outside_archive(  # type: ignore[attr-defined]
        manifest, output_root, option="--output-root"
    )
    if output_root.exists() or output_root.is_symlink():
        raise FaultCampaignError(f"refusing to reuse output root: {output_root}")
    output_root.mkdir(parents=True)
    snapshot = output_root / "hfbtho_gpu.snapshot"
    cpu_snapshot = output_root / "hfbtho_cpu.snapshot"
    snapshot_hash = snapshot_executable(executable, snapshot, build, label="GPU")
    cpu_snapshot_hash = snapshot_executable(
        cpu_executable, cpu_snapshot, cpu_build, label="CPU"
    )
    harness_assets = output_root / "native_harness_assets"
    harness_assets.mkdir()
    harness_snapshot = harness_assets / "hfbtho_gpu_wel_brin_fault_fixture.snapshot"
    harness_source = Path(str(native_contract["executable"]))
    shutil.copy2(harness_source, harness_snapshot)
    harness_snapshot.chmod((harness_snapshot.stat().st_mode & ~0o222) | 0o500)
    harness_snapshot_sha256 = file_sha256(harness_snapshot)
    if harness_snapshot_sha256 != native_contract["executable_sha256"]:
        raise FaultCampaignError("native harness changed while taking snapshot")
    harness_attestation_snapshot = harness_assets / "build_attestation.json"
    source_attestation = Path(str(native_contract["attestation_path"]))
    shutil.copy2(source_attestation, harness_attestation_snapshot)
    harness_attestation_snapshot.chmod(
        harness_attestation_snapshot.stat().st_mode & ~0o222
    )
    snapshot_native_contract = validate_native_harness_contract(
        harness_snapshot,
        harness_attestation_snapshot,
        profile=harness_profile,
        production_build=build,
        attested_path_base=source_attestation.parent,
    )
    if not snapshot_native_contract["passed"]:
        raise FaultCampaignError("snapshotted native harness contract is invalid")

    all_specs = tuple(
        spec for profile in CERTIFICATION_PROFILES for spec in profile.specs
    )
    modes = ("auto", "required")
    inventory = fault_inventory_payload(
        all_specs,
        case_name="multi_profile",
        modes=modes,
        keep_going=True,
    )
    inventory["native_harness_contract_satisfied"] = True
    inventory["native_harness_contract"] = snapshot_native_contract
    if not inventory["full_profile_keep_going"]:
        raise FaultCampaignError("full profile inventory contract is not satisfied")

    results: list[FaultRunResult] = []
    profile_results: list[dict[str, Any]] = []
    controls_passed = True
    with CampaignIntegrityGuard(
        manifest=manifest,
        gpu_snapshot=snapshot,
        gpu_snapshot_sha256=snapshot_hash,
        cpu_snapshot=cpu_snapshot,
        cpu_snapshot_sha256=cpu_snapshot_hash,
        output_root=output_root,
        source_latch=entry_source_latch,
        control_latch=entry_control_latch,
        loaded_control_latch=entry_loaded_control_latch,
    ) as integrity_guard:
        integrity_guard.register_evidence_tree(harness_assets)
        for profile in CERTIFICATION_PROFILES:
            provenance = profile_provenance(profile)
            if profile.runner_kind == "native_harness":
                harness_results: list[FaultRunResult] = []
                audit_case = _case_by_name(manifest, DEFAULT_CASE)
                for spec in profile.specs:
                    for mode in modes:
                        result = _run_native_harness_one(
                            executable_snapshot=harness_snapshot,
                            executable_sha256=harness_snapshot_sha256,
                            static_contract=snapshot_native_contract,
                            profile=profile,
                            spec=spec,
                            mode=mode,
                            output_root=output_root,
                            timeout_sec=args.timeout or 10,
                            integrity_guard=integrity_guard,
                            case_for_audit_contract=audit_case,
                        )
                        results.append(result)
                        harness_results.append(result)
                        integrity_guard.register_evidence_tree(Path(result.run_dir))
                        state = "PASS" if result.passed else "FAIL"
                        print(
                            f"[{state}] profile={profile.name} stage={spec.stage} "
                            f"occurrence={spec.occurrence} mode={mode} "
                            f"return_code={result.return_code} "
                            f"reasons={','.join(result.reasons) or '-'}"
                        )
                profile_results.append(
                    {
                        "profile": provenance,
                        "runner_kind": "native_harness",
                        "native_contract": snapshot_native_contract,
                        "controls_passed": True,
                        "result_count": len(harness_results),
                        "passed": bool(
                            len(harness_results) == len(profile.specs) * len(modes)
                            and all(result.passed for result in harness_results)
                        ),
                    }
                )
                continue

            case = _case_by_name(manifest, profile.base_case)
            profile_root = output_root / "profiles" / profile.name
            input_root = profile_root / "input"
            input_root.mkdir(parents=True)
            derived_namelist = input_root / "hfbtho_NAMELIST.dat"
            input_provenance = integrity_guard.checked_call(
                f"derive input for {profile.name}",
                lambda: derive_profile_namelist(
                    profile=profile,
                    case=case,
                    destination=derived_namelist,
                ),
                authority_files={
                    case.namelist: case.hashes["hfbtho_NAMELIST.dat"]
                },
            )
            _atomic_write_json(input_root / "input_provenance.json", input_provenance)
            (input_root / "input_provenance.json").chmod(
                (input_root / "input_provenance.json").stat().st_mode & ~0o222
            )
            integrity_guard.register_evidence_tree(input_root)

            cpu_control = _run_cpu_baseline(
                case=case,
                executable_snapshot=cpu_snapshot,
                output_root=profile_root,
                timeout_sec=args.timeout or case.timeout_sec,
                integrity_guard=integrity_guard,
                profile=profile,
                namelist_source=derived_namelist,
                run_name="cpu_control",
            )
            integrity_guard.register_evidence_tree(Path(str(cpu_control["run_dir"])))
            cpu_pinned = profile_root / "cpu_control.pinned"
            integrity_guard.checked_call(
                f"pin CPU control for {profile.name}",
                lambda: copy_immutable_evidence_tree(
                    Path(str(cpu_control["run_dir"])), cpu_pinned
                ),
                evidence_roots=(Path(str(cpu_control["run_dir"])),),
            )
            integrity_guard.register_evidence_tree(cpu_pinned)
            cpu_control_authority_sha256 = str(
                artifact_tree_snapshot(cpu_pinned)["digest"]
            )
            cpu_control["pinned_control_sha256"] = cpu_control_authority_sha256
            gpu_control = _not_run_clean_gpu_baseline("cpu_control_failed")
            gpu_pinned: Path | None = None
            gpu_control_authority_sha256 = ""
            if cpu_control["passed"]:
                gpu_control = _run_clean_gpu_baseline(
                    case=case,
                    executable_snapshot=snapshot,
                    output_root=profile_root,
                    timeout_sec=args.timeout or case.timeout_sec,
                    cpu_baseline_root=cpu_pinned,
                    integrity_guard=integrity_guard,
                    profile=profile,
                    namelist_source=derived_namelist,
                    run_name="gpu_control",
                )
                integrity_guard.register_evidence_tree(
                    Path(str(gpu_control["run_dir"]))
                )
                gpu_pinned = profile_root / "gpu_control.pinned"
                integrity_guard.checked_call(
                    f"pin GPU control for {profile.name}",
                    lambda: copy_immutable_evidence_tree(
                        Path(str(gpu_control["run_dir"])), gpu_pinned
                    ),
                    evidence_roots=(Path(str(gpu_control["run_dir"])),),
                )
                integrity_guard.register_evidence_tree(gpu_pinned)
                gpu_control_authority_sha256 = str(
                    artifact_tree_snapshot(gpu_pinned)["digest"]
                )
                gpu_control["pinned_control_sha256"] = (
                    gpu_control_authority_sha256
                )

            profile_fault_results: list[FaultRunResult] = []
            profile_controls_ok = bool(
                cpu_control["passed"] and gpu_control.get("passed")
            )
            controls_passed = controls_passed and profile_controls_ok
            if profile_controls_ok:
                assert gpu_pinned is not None
                fault_root = profile_root / "faults"
                fault_root.mkdir()
                for spec in profile.specs:
                    for mode in modes:
                        result = _run_one(
                            case=case,
                            executable_snapshot=snapshot,
                            spec=spec,
                            mode=mode,
                            output_root=fault_root,
                            timeout_sec=args.timeout or case.timeout_sec,
                            cpu_baseline_root=cpu_pinned,
                            clean_gpu_baseline_root=gpu_pinned,
                            integrity_guard=integrity_guard,
                            profile=profile,
                            namelist_source=derived_namelist,
                        )
                        results.append(result)
                        profile_fault_results.append(result)
                        integrity_guard.register_evidence_tree(Path(result.run_dir))
                        state = "PASS" if result.passed else "FAIL"
                        print(
                            f"[{state}] profile={profile.name} stage={spec.stage} "
                            f"occurrence={spec.occurrence} mode={mode} "
                            f"return_code={result.return_code} "
                            f"reasons={','.join(result.reasons) or '-'}"
                        )
            profile_results.append(
                {
                    "profile": provenance,
                    "runner_kind": "integration",
                    "input": input_provenance,
                    "cpu_control": cpu_control,
                    "gpu_control": gpu_control,
                    "cpu_control_sha256": cpu_control_authority_sha256,
                    "gpu_control_sha256": gpu_control_authority_sha256,
                    "controls_passed": profile_controls_ok,
                    "expected_result_count": len(profile.specs) * len(modes),
                    "result_count": len(profile_fault_results),
                    "passed": bool(
                        profile_controls_ok
                        and len(profile_fault_results)
                        == len(profile.specs) * len(modes)
                        and all(result.passed for result in profile_fault_results)
                    ),
                }
            )

    integrity = integrity_guard.result
    expected_result_count = len(CERTIFICATION_FAULTS) * len(modes)
    all_selected_executed = len(results) == expected_result_count
    verified_builds = (
        build.get("status") == "verified" and cpu_build.get("status") == "verified"
    )
    integrity_passed = campaign_integrity_passed(integrity)
    categories = sorted(
        {fault_category(FaultSpec(result.stage, result.occurrence)) for result in results}
    )
    fully_passed_categories = sorted(
        category
        for category in categories
        if all(
            result.passed
            for result in results
            if fault_category(FaultSpec(result.stage, result.occurrence)) == category
        )
    )
    m0_categories_complete = M0_REQUIRED_FAULT_CATEGORIES.issubset(
        fully_passed_categories
    )
    passed = campaign_passes(
        results=results,
        expected_result_count=expected_result_count,
        cpu_baseline_passed=controls_passed,
        clean_gpu_baseline_passed=controls_passed,
        integrity_passed=integrity_passed,
        verified_builds=verified_builds,
    ) and all(profile.get("passed") for profile in profile_results)
    m0_certified, comprehensive = certification_flags(
        passed=passed,
        verified_builds=verified_builds,
        inventory=inventory,
        m0_categories_complete=m0_categories_complete,
    )
    reasons: list[str] = []
    if not controls_passed:
        reasons.append("profile_control_failed")
    if not all_selected_executed:
        reasons.append("selected_fault_runs_incomplete")
    if any(not result.passed for result in results):
        reasons.append("fault_run_failed")
    if not integrity_passed:
        reasons.append("campaign_integrity_failed")
    if not verified_builds:
        reasons.append("build_provenance_unverified")
    if not m0_certified:
        reasons.append("bounded_profile_certification_incomplete")
    summary = {
        "schema_version": 2,
        "campaign_kind": "bounded_multi_profile_transaction_faults",
        "generated_at": utc_now(),
        "manifest": str(manifest.path),
        "manifest_sha256": manifest.sha256,
        "profile_partition": partition,
        "profile_partition_sha256": partition["partition_digest"],
        "profiles": profile_results,
        "gpu_executable": str(executable),
        "gpu_snapshot": str(snapshot),
        "gpu_snapshot_sha256": snapshot_hash,
        "build": build,
        "cpu_executable": str(cpu_executable),
        "cpu_snapshot": str(cpu_snapshot),
        "cpu_snapshot_sha256": cpu_snapshot_hash,
        "cpu_build": cpu_build,
        "native_harness_snapshot": str(harness_snapshot),
        "native_harness_snapshot_sha256": harness_snapshot_sha256,
        "native_harness_contract": snapshot_native_contract,
        "inventory": inventory,
        "expected_result_count": expected_result_count,
        "executed_result_count": len(results),
        "all_selected_executed": all_selected_executed,
        "profile_controls_passed": controls_passed,
        "selected_fault_categories": categories,
        "fully_passed_fault_categories": fully_passed_categories,
        "required_m0_fault_categories": sorted(M0_REQUIRED_FAULT_CATEGORIES),
        "m0_categories_complete": m0_categories_complete,
        "verified_builds": verified_builds,
        "integrity": integrity,
        "integrity_passed": integrity_passed,
        "m0_certified": m0_certified,
        "comprehensive_source_inventory_certified": comprehensive,
        "reasons": reasons,
        "passed": passed,
        "results": [asdict(result) for result in results],
    }
    # Publication performs the final pre/post comprehensive checks itself.
    publish_campaign_summary(
        output_root=output_root,
        summary=summary,
        integrity_guard=integrity_guard,
    )
    return 0 if passed else 1


def run_campaign(args: argparse.Namespace) -> int:
    """Preserve explicit ``--fault`` diagnostics; certify profiles by default."""

    if getattr(args, "profile", None) is not None and not args.fault:
        raise FaultCampaignError("--profile requires at least one --fault selector")
    if args.fault:
        return _run_single_case_diagnostic_campaign(args)
    return _run_profile_campaign(args)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=oracle.DEFAULT_MANIFEST)
    parser.add_argument("--case", default=DEFAULT_CASE)
    parser.add_argument("--gpu-exe", type=Path, default=oracle.DEFAULT_GPU_EXE)
    parser.add_argument("--cpu-exe", type=Path, default=DEFAULT_CPU_EXE)
    parser.add_argument(
        "--native-harness-exe",
        type=Path,
        default=DEFAULT_NATIVE_HARNESS_EXE,
    )
    parser.add_argument(
        "--native-harness-attestation",
        type=Path,
        default=DEFAULT_NATIVE_HARNESS_ATTESTATION,
    )
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    parser.add_argument(
        "--output-root",
        type=Path,
        default=Path(tempfile.gettempdir()) / f"hfbtho_gpu_fault_campaign_{stamp}",
    )
    parser.add_argument("--mode", choices=("auto", "required", "both"), default="both")
    parser.add_argument("--fault", action="append", type=parse_fault_spec)
    parser.add_argument(
        "--profile",
        choices=INTEGRATION_CERTIFICATION_PROFILE_NAMES,
        help=(
            "run selected --fault selectors with the named integration "
            "certification fixture"
        ),
    )
    parser.add_argument("--timeout", type=int)
    parser.add_argument("--keep-going", action="store_true")
    parser.add_argument("--allow-unverified-build-provenance", action="store_true")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return run_campaign(args)
    except (
        FaultCampaignError,
        oracle.OracleError,
        hfbtho_build_manifest.BuildManifestError,
    ) as exc:
        print(f"GPU fault campaign error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
