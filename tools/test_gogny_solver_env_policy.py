#!/usr/bin/env python3
"""Regression checks for solver-facing HFBTHO environment switch policy."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
POLICY = ROOT / "tools" / "gogny_solver_env_policy.json"
CAMPAIGN_REGISTRY = ROOT / "tools" / "gogny_env_switch_registry.json"

ENV_CALL_PATTERNS = (
    re.compile(r"Get_Environment_Variable\('(?P<name>HFBTHO_[A-Z0-9_]+)'"),
    re.compile(r"load_rkak_golden_(?:logical|integer)_env\('(?P<name>HFBTHO_[A-Z0-9_]+)'"),
    re.compile(r'getenv\("(?P<name>HFBTHO_[A-Z0-9_]+)"'),
    re.compile(r'read_wel_broyden_trace_env_(?:true|int)\("(?P<name>HFBTHO_[A-Z0-9_]+)"'),
)
REJECTED_NO_GO = {
    "HFBTHO_HFBDIAG_SKIP_ZERO_MATRIX",
    "HFBTHO_HFBDIAG_BATCH_QUEUE_HEAVY_FIRST",
    "HFBTHO_HFBDIAG_BATCH_GLOBAL_BUILD",
    "HFBTHO_LAST_BOUND_DEVICE_SELECT",
    "HFBTHO_LAST_BOUND_DEVICE_NTH",
    "HFBTHO_HFB286_ICOUP2_EXPECT_RO_MIRROR",
    "HFBTHO_HFB113_SMALL_GOGNY_EXPECT",
    "HFBTHO_HFB311_COULGAUSS_EXPECT_TAKEOVER",
}


def fortran_procedure(text: str, name: str, kind: str = "Subroutine") -> str:
    """Return a complete Fortran procedure without pinning its argument list."""
    start = re.search(
        rf"(?im)^\s*{re.escape(kind)}\s+{re.escape(name)}\b[^\n]*$",
        text,
    )
    if start is None:
        raise AssertionError(f"missing Fortran {kind.lower()} {name}")
    end = re.search(
        rf"(?im)^\s*End\s+{re.escape(kind)}\s+{re.escape(name)}\b[^\n]*$",
        text[start.end() :],
    )
    if end is None:
        raise AssertionError(f"unterminated Fortran {kind.lower()} {name}")
    return text[start.start() : start.end() + end.end()]


def compact_source(text: str) -> str:
    """Normalize formatting while retaining source-token ordering."""
    return re.sub(r"\s+", "", text)


class GognySolverEnvPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        with POLICY.open(encoding="utf-8") as handle:
            cls.policy = json.load(handle)
        with CAMPAIGN_REGISTRY.open(encoding="utf-8") as handle:
            cls.campaign_registry = json.load(handle)
        cls.compiled_patterns = [
            (entry, re.compile(entry["pattern"]))
            for entry in cls.policy["patterns"]
        ]
        cls.env_names = cls.extract_solver_env_names()

    @classmethod
    def extract_solver_env_names(cls) -> set[str]:
        names: set[str] = set()
        for path in CODE.glob("*"):
            if path.suffix.lower() not in {".f90", ".cu"}:
                continue
            text = path.read_text(encoding="utf-8", errors="ignore")
            for pattern in ENV_CALL_PATTERNS:
                names.update(match.group("name") for match in pattern.finditer(text))
        return names

    def matching_policy_entries(self, name: str) -> list[dict[str, str]]:
        return [
            entry
            for entry, pattern in self.compiled_patterns
            if pattern.fullmatch(name)
        ]

    def test_policy_patterns_compile_and_have_required_metadata(self) -> None:
        valid_statuses = set(self.policy["status_definitions"])
        self.assertGreater(len(self.compiled_patterns), 0)
        for entry, _ in self.compiled_patterns:
            with self.subTest(pattern=entry["pattern"]):
                self.assertIn(entry["status"], valid_statuses)
                self.assertTrue(entry.get("note"))

    def test_every_solver_env_call_has_policy_label(self) -> None:
        missing = {
            name
            for name in self.env_names
            if not self.matching_policy_entries(name)
        }
        self.assertEqual(missing, set())

    def test_campaign_registry_switches_are_covered_by_solver_policy(self) -> None:
        missing = {
            name
            for name in self.campaign_registry["switches"]
            if not self.matching_policy_entries(name)
        }
        self.assertEqual(missing, set())

    def test_rejected_no_go_switches_are_labeled_rejected_when_present(self) -> None:
        for name in REJECTED_NO_GO:
            with self.subTest(switch=name):
                statuses = {entry["status"] for entry in self.matching_policy_entries(name)}
                self.assertIn("rejected-no-go", statuses)

    def test_unsafe_blocking_wel_device_family_is_labeled_unsafe(self) -> None:
        unsafe = {
            name
            for name in self.env_names
            if name.startswith("HFBTHO_BLOCK_HFBDIAG_WEL_DEVICE_")
            or name
            in {
                "HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_RESTORE",
                "HFBTHO_BLOCK_HFBDIAG_WEL_BRIN_PROTON_PRE_BROYDEN_RESTORE",
                "HFBTHO_BLOCK_HFBDIAG_WEL_SELECTED_ORACLE",
            }
        }
        self.assertGreater(len(unsafe), 0)
        for name in unsafe:
            with self.subTest(switch=name):
                statuses = {entry["status"] for entry in self.matching_policy_entries(name)}
                self.assertIn("unsafe-probe", statuses)

    def test_fixed_point_trace_supports_only_device_capable_gaussian_coulomb(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn(
            "negative_coulomb_cpu_owned = finite_range .And. (icou == -3 .Or. icou == -2 .Or. icou == -1)",
            solver,
        )
        self.assertIn("fixed_txn_coulomb_trace_supported", solver)
        self.assertIn("(icou >= 0) .Or. (icou == -4) .Or. (icou == -5)", solver)
        self.assertNotIn("(icou == -3) .Or. (icou == -4) .Or. (icou == -5)", solver)

    def test_xmix_trace_exposes_device_broyden_entry_pair(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("gpu_broyden_last_residual_pair", bridge)
        self.assertIn("gpu_broyden_last_residual_pair", kernels)
        self.assertIn("hfb101_broyden_last_brout_pre", kernels)
        self.assertIn("hfb101_broyden_last_brin_pre", kernels)
        self.assertIn("gpu_broyden_last_residual_pair", solver)
        self.assertIn("'dev_brout_pre='", solver)
        self.assertIn("'dev_brin_pre='", solver)
        self.assertIn("'dev_residual_check='", solver)

    def test_hfb526_broyden_seed_trace_carries_dynamic_max_lane(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Function hfb494_host_residual_max_idx", solver)
        self.assertIn("Function hfb494_device_residual_max_idx", solver)
        self.assertIn("Subroutine hfb526_broyden_seed_points", solver)
        self.assertIn("Call hfb526_broyden_seed_points(iteration, 'cpu'", solver)
        self.assertIn("Call hfb526_broyden_seed_points(iteration, 'gpu'", solver)
        self.assertIn("hfb526_broyden_seed_iter(slot) /= iteration", solver)
        self.assertIn("hfb526_broyden_seed_idx(slot)", solver)

    def test_hfb342_phase2_deterministic_probe_is_default_off_gpu_resident(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2", kernels)
        self.assertIn("hfb342_phase2_deterministic_enabled", kernels)
        self.assertIn(
            "request_hfb342_phase2_deterministic =\n"
            "        hfb342_phase2_deterministic_enabled()",
            kernels,
        )
        self.assertIn("use_phase2_deterministic =", kernels)
        self.assertIn(
            "request_hfb342_phase2_deterministic || deterministic_override",
            kernels,
        )
        self.assertIn("k_phase2_gamma_deterministic", kernels)
        self.assertIn("k_phase2_gamma<<<", kernels)

    def test_hfb343_zrho_point_trace_is_targeted_audit_only(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB343_ZRHO_POINT_TRACE", kernels)
        self.assertIn("k_hfb343_zrho_point_compare", kernels)
        self.assertIn("[HFB343_ZRHO_TRACE]", kernels)
        self.assertIn("hfb343.zrho.stats", kernels)

    def test_hfb512_phase1_deterministic_probe_is_default_off_gpu_resident(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1")
        }
        self.assertIn("HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1", kernels)
        self.assertIn("hfb512_phase1_deterministic_enabled", kernels)
        self.assertIn(
            "request_hfb512_phase1_deterministic =\n"
            "        hfb512_phase1_deterministic_enabled()",
            kernels,
        )
        self.assertIn("use_phase1_deterministic =", kernels)
        self.assertIn(
            "request_hfb512_phase1_deterministic || deterministic_override",
            kernels,
        )
        self.assertIn("k_phase1_zrho_deterministic_owner", kernels)
        self.assertIn("k_phase1_zrho<<<", kernels)
        self.assertRegex(
            compact_source(kernels),
            r"if\(!use_phase1_deterministic\)\{[^{}]*"
            r"cudaMemset\(d_work_zrho,0,zrho_total_size\)",
        )
        self.assertIn("validation-opt-in", statuses)

    def test_hfb553_density_deterministic_probe_is_default_off_gpu_resident(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB553_DETERMINISTIC_DENSIT")
        }
        self.assertIn("HFBTHO_HFB553_DETERMINISTIC_DENSIT", kernels)
        self.assertIn("hfb553_densit_deterministic_enabled", kernels)
        self.assertIn("k_densit_pair_fixed_block_partials", kernels)
        self.assertIn("k_densit_pair_fixed_block_merge", kernels)
        self.assertIn("ensure_densit_block_partials", kernels)
        self.assertIn("k_densit_pair<<<", kernels)
        self.assertIn("validation-opt-in", statuses)

    def test_hfb941_density_profile_is_audit_telemetry_only(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB941_DENSIT_PROFILE")
        }
        self.assertIn("HFBTHO_HFB941_DENSIT_PROFILE", kernels)
        self.assertIn("HFBTHO_HFB941_DENSIT_PROFILE", reductions)
        self.assertIn("hfb941_densit_profile_enabled", kernels)
        self.assertIn("hfb941_densit_profile_enabled_c", reductions)
        self.assertIn("[GPU_PROFILE] %s call=%d nghl=%d nb=%d", kernels)
        self.assertIn("densit.pair_kernel", kernels)
        self.assertIn("densit.norm_deferred_sum_kernel", reductions)
        self.assertIn("densit.norm_deferred_finalize_kernel", reductions)
        self.assertIn("densit.norm_deferred_apply_kernel", reductions)
        self.assertIn("audit-telemetry", statuses)

    def test_hfb345_gogny_input_trace_is_audit_only(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB345_GOGNY_INPUT_TRACE", gogny)
        self.assertIn("hfb345_trace_matrix_delta_report", gogny)
        self.assertIn("[HFB345_GOGNY_INPUT]", gogny)
        self.assertIn("It never", gogny)

    def test_hfb363_field_producer_reuses_residual_trace_gate(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_GOGNY_RESIDUAL_POINT_TRACE", solver)
        self.assertIn("HFBTHO_GOGNY_RESIDUAL_POINT_IDX", utilities)
        self.assertIn("[HFB363_FIELD_PRODUCER]", solver)
        self.assertIn("term_vp=", solver)
        self.assertIn("block_trace_lane = (block_field_state_target_idx - 1) / nhhdim", solver)
        self.assertIn("'local_idx=', block_trace_idx", solver)
        self.assertIn("trace_gate=', 'HFBTHO_GOGNY_RESIDUAL_POINT_TRACE'", solver)
        self.assertIn("HFBTHO_GOGNY_RESIDUAL_POINT_", policy)
        self.assertIn("TRACE(_START|_END)?|IDX", policy)

    def test_hfb558_coulgauss_hybrid_default_has_tail_cpu_boundary(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT", utilities)
        self.assertIn("hfb558_coulgauss_hybrid_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START", utilities)
        self.assertIn("hfb556_safe_tail_start = 12_ipr", utilities)
        self.assertIn("hfb556_coulgauss_tail_cpu_start = hfb556_safe_tail_start", utilities)
        self.assertIn("hfb556_coulgauss_tail_cpu_is_enabled()", utilities)
        self.assertIn("hfb311_coulgauss_expect_enabled = hfb311_coulgauss_expect_enabled .Or. &", utilities)
        self.assertIn("hfb312_coulgauss_field_enabled = hfb312_coulgauss_field_enabled .Or. &", utilities)
        self.assertIn("hfb556_coulgauss_field_tail_cpu_active(iiter)", solver)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", solver)
        self.assertIn("coulg_full_device_density_active", solver)
        self.assertIn("hfb312_coulgauss_field_active", solver)
        self.assertIn("[GOGNY_BOUNDARY]", solver)
        self.assertIn("density_mirror_mode=", solver)
        self.assertIn("hfb580_tail_field=", solver)
        self.assertIn("hfb581_tail_mirror_none=", solver)
        self.assertIn("HFBTHO_HFB556_COULGAUSS_FIELD_TAIL_CPU_START", policy)
        self.assertIn("HFBTHO_HFB558_COULGAUSS_HYBRID_DEFAULT", policy)
        self.assertIn("production-or-runner-mode", policy)

    def test_hfb559_icoum4_compact_final_packet_is_hybrid_scoped(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB559_ICOUM4_COMPACT_FINAL_PACKET", utilities)
        self.assertIn("hfb559_icoum4_compact_final_packet_enabled = .False.", utilities)
        self.assertIn("hfb559_icoum4_compact_final_packet_is_enabled", solver)
        self.assertIn("small_final_icoum4_compact_default_chain .And. &", solver)
        self.assertIn("hfb559_icoum4_compact_final_packet_is_enabled())", solver)
        self.assertIn("HFBTHO_HFB559_ICOUM4_COMPACT_FINAL_PACKET", policy)

    def test_hfb560_icoum4_full_final_packet_requires_device_j(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET", utilities)
        self.assertIn("HFBTHO_HFB479_J_DEVICE_RKAK", utilities)
        self.assertIn("HFBTHO_EXPECT_SKIP_ITER_J=1", utilities)
        self.assertIn("[HFB560_ICOUM4_FULL_FINAL_PACKET_REJECTED]", utilities)
        self.assertIn("small_final_icoum4_full_packet_chain = small_final_icoum4_compact_default_chain .And. &", solver)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled()", solver)
        self.assertIn("small_final_icoum4_full_packet_chain)", solver)
        self.assertIn("HFBTHO_HFB560_ICOUM4_FULL_FINAL_PACKET", policy)

    def test_hfb561_icoum4_full_packet_bulk_requires_hfb560(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB561_ICOUM4_FULL_PACKET_BULK", utilities)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled()", utilities)
        self.assertIn("[HFB561_ICOUM4_FULL_PACKET_BULK_REJECTED]", utilities)
        self.assertIn("small_final_icoum4_full_packet_bulk_chain = small_final_icoum4_full_packet_chain .And. &", solver)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled()", solver)
        self.assertIn("(Abs(ept(it)) >= 0.0001_pr)", solver)
        self.assertIn("nd*nd + nd*(nd+1)/2 + 7*nd", solver)
        self.assertIn("allhfb(ib)%arr(n1,nd+n2)", solver)
        self.assertIn("HFBTHO_HFB561_ICOUM4_FULL_PACKET_BULK", policy)

    def test_hfb562_icoum4_vanishing_packet_bulk_requires_hfb560(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB562_ICOUM4_VANISHING_PACKET_BULK", utilities)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled()", utilities)
        self.assertIn("[HFB562_ICOUM4_VANISHING_PACKET_BULK_REJECTED]", utilities)
        self.assertIn("small_final_icoum4_vanishing_packet_bulk_chain = small_final_icoum4_full_packet_chain .And. &", solver)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()", solver)
        self.assertIn("(Abs(ept(it)) < 0.0001_pr)", solver)
        self.assertIn("nd*nd + 4*nd", solver)
        self.assertIn("allhfb(ib)%arr(n1,n2)", solver)
        self.assertIn("HFBTHO_HFB562_ICOUM4_VANISHING_PACKET_BULK", policy)

    def test_hfb594_icoum4_final_packet_chain_is_source_default_scoped(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB594_ICOUM4_FINAL_PACKET_DEFAULT")
        }

        self.assertIn("hfb594_icoum4_final_packet_default_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB594_ICOUM4_FINAL_PACKET_DEFAULT", utilities)
        self.assertIn("hfb594_icoum4_final_packet_default_is_enabled()", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain = small_final_icoum4_compact_default_chain .And. &", solver)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .Or. &", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain) .And. (Abs(ept(it)) >= 0.0001_pr)", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain) .And. (Abs(ept(it)) < 0.0001_pr)", solver)
        self.assertIn("hfb594_icoum4_final_packet_default_is_enabled()) Then", multipole)
        self.assertIn("j_device_rkak = .True.", multipole)
        self.assertIn("hfb594_icoum4_final_packet_default_is_enabled() .And. &", solver)
        self.assertIn("average_J = .False.", solver)
        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("small_final_icoum5_qp_vu_eval_bulk = small_final_canonical_qp_columns .And. &", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. coulomb_gaussian .And. (icou == -5)", solver)
        self.assertIn("thermal_final_qp_vu_eval_bulk = small_final_icoum5_qp_vu_eval_bulk .Or. &", solver)

    def test_hfb655_small_nocoul_final_packet_default_is_final_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB655_SMALL_NOCOUL_FINAL_PACKET_DEFAULT")
        }

        self.assertIn("hfb655_small_nocoul_final_packet_default_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB655_SMALL_NOCOUL_FINAL_PACKET_DEFAULT", utilities)
        self.assertIn("small_final_nocoul_packet_default_chain = (icou == 0) .And. (.Not. coulomb_gaussian) .And. &", solver)
        self.assertIn("hfb655_small_nocoul_final_packet_default_is_enabled() .And. &", solver)
        self.assertIn("small_final_nocoul_packet_default_chain", solver)
        self.assertIn("HFB-658: the HFB-655 default final packet envelope has the same", solver)
        self.assertIn("small_final_nocoul_packet_default_chain .Or. &", solver)
        nocoul_default_assignments = solver.split(
            "small_final_nocoul_packet_default_chain = (icou == 0) .And. (.Not. coulomb_gaussian) .And. &"
        )[1:]
        self.assertGreaterEqual(len(nocoul_default_assignments), 3)
        for assignment in nocoul_default_assignments:
            assignment_body = assignment.split("small_final_nocoul_min_packet_default_chain", 1)[0]
            self.assertIn("(.Not. switch_on_temperature) .And. &", assignment_body)
        self.assertIn("small_final_canonical_scalar_metadata_pass = small_final_canonical_metadata_only .And. &", solver)
        self.assertIn("small_nocoul_final_expect_source_default = basis == 1 .And. (n00 <= 12) .And. lpr", solver)
        self.assertIn("small_nocoul_final_expect_active = small_nocoul_final_expect_active .Or. &", solver)
        self.assertIn("device_no_mixing_final_canonical_nocoul_default_brin = finite_range .And. &", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (.Not. coulomb_gaussian) .And. (icou == 0) .And. &", solver)
        self.assertIn("[HFB657_SMALL_NOCOUL_FINAL_BRIN_D2D]", solver)
        self.assertIn("hfb471_small_nocoul_field_takeover_is_enabled() .And. &", solver)
        self.assertIn("hfb655_small_nocoul_final_packet_default_is_enabled()) Then", multipole)
        self.assertIn("production-or-runner-mode", policy_statuses)

    def test_hfb708_small_nocoul_min_final_packet_default_is_final_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB708_SMALL_NOCOUL_MIN_FINAL_PACKET_DEFAULT")
        }

        self.assertIn("hfb708_small_nocoul_min_final_packet_default_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB708_SMALL_NOCOUL_MIN_FINAL_PACKET_DEFAULT", utilities)
        self.assertIn("small_final_nocoul_min_packet_default_chain", solver)
        self.assertIn("hfb708_small_nocoul_min_final_packet_default_is_enabled() .And. &", solver)
        self.assertIn("gpu_state_rkak_is_ready() .And. C_Associated(Main_State%d_rk)", solver)
        self.assertIn("small_final_canonical_packet_no_rho = small_final_canonical_packet_no_ak .And. &", solver)
        self.assertIn("small_final_nocoul_min_packet_default_chain .Or. &", solver)
        self.assertIn(
            "small_final_icoum4_final_packet_default_chain .Or. small_final_icou2_packet_chain .Or. &",
            solver,
        )
        self.assertIn("If(hfb708_small_nocoul_min_final_packet_default_is_enabled()) j_device_rkak = .True.", multipole)
        self.assertIn("production-or-runner-mode", policy_statuses)

    def test_hfb710_small_nocoul_tail_device_gamma_is_guarded_source_default(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB710_SMALL_NOCOUL_TAIL_BROYDEN_DEVICE_GAMMA")
        }

        self.assertIn("hfb710_small_nocoul_tail_broyden_device_gamma_enabled = .True.", utilities)
        self.assertIn("hfb710_small_nocoul_tail_broyden_device_gamma_start = 46", utilities)
        self.assertIn("HFBTHO_HFB710_SMALL_NOCOUL_TAIL_BROYDEN_DEVICE_GAMMA", utilities)
        self.assertIn("hfb710_small_nocoul_tail_broyden_device_gamma_is_enabled()", solver)
        self.assertIn("(n00 <= 12) .And. (Trim(skyrme) == 'D1S') .And. (icou == 0) .And. &", solver)
        self.assertIn("(.Not. coulomb_gaussian) .And. (.Not. wel_file_read_attempted) .And. &", solver)
        self.assertIn("(numberCons == 0) .And. (.Not. Any(nkblo_INI /= 0)) .And. (.Not. projection_like_runtime) .And. &", solver)
        self.assertIn("iiter >= hfb710_small_nocoul_tail_broyden_device_gamma_start_iter()", solver)
        self.assertIn("small_nocoul_tail_broyden_device_gamma_active", solver)
        self.assertIn("promoted-guarded-d1s-limited", policy_statuses)
        self.assertNotIn("validation-opt-in", policy_statuses)

    def test_hfb885_small_nocoul_full_device_field_is_validation_opt_in(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB885_SMALL_NOCOUL_FULL_DEVICE_FIELD")
        }

        self.assertIn("hfb885_small_nocoul_full_device_field_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB885_SMALL_NOCOUL_FULL_DEVICE_FIELD", utilities)
        self.assertIn("hfb885_small_nocoul_full_device_field_in_range(iiter)", solver)
        self.assertIn("hfb885_small_nocoul_full_device_field_active = finite_range .And. (n00 <= 12) .And. &", solver)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb919_device_tur01_packet_is_validation_opt_in(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        field = (CODE / "hfbtho_gpu_field.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB919_SMALL_NOCOUL_DEVICE_TUR01_PACKET")
        }

        self.assertIn("hfb919_small_nocoul_device_tur01_packet_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB919_SMALL_NOCOUL_DEVICE_TUR01_PACKET", utilities)
        self.assertIn("hfb919_small_nocoul_device_tur01_packet_active = hfb885_small_nocoul_full_device_field_active", solver)
        self.assertIn("gpu_state_build_d1s_no_pair_device_tur01_field", solver)
        self.assertIn("device_small_nocoul_tur01_packet_field", solver)
        self.assertIn("hfb931_tur01_packet_parity_active = hfb886_small_nocoul_field_parity_active", solver)
        self.assertIn("[HFB931_SMALL_NOCOUL_TUR01_PACKET_PARITY]", solver)
        self.assertIn("d_d1s_no_pair_field_bulk_persist", solver)
        self.assertIn("gpu_build_d1s_no_pair_tur01_density_packet", state)
        self.assertIn("Bind(C, Name=\"gpu_build_d1s_no_pair_tur01_density_packet\")", bridge)
        self.assertIn("k_build_d1s_no_pair_tur01_density_packet", field)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb872_boundary_packet_trace_is_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB872_BOUNDARY_PACKET_TRACE")
        }

        self.assertIn("HFBTHO_HFB872_BOUNDARY_PACKET_TRACE", solver)
        self.assertIn("HFBTHO_HFB872_BOUNDARY_PACKET_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB872_BOUNDARY_PACKET_TRACE_END", solver)
        self.assertIn("[HFB872_BOUNDARY_PACKET]", solver)
        self.assertIn("stage=device_density_field_stats", solver)
        self.assertIn("gpu_matrix_column_stats_d2h", solver)
        self.assertIn("gpu_matrix_global_stats_d2h", solver)
        self.assertIn("hfb872_device_stats_valid", solver)
        self.assertEqual(policy_statuses, {"audit-telemetry"})

    def test_hfb858_icoum4_tail_device_gamma_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB858_ICOUM4_TAIL_BROYDEN_DEVICE_GAMMA")
        }

        self.assertIn("hfb858_icoum4_tail_broyden_device_gamma_enabled = .True.", utilities)
        self.assertIn("hfb858_icoum4_tail_broyden_device_gamma_start = 32", utilities)
        self.assertIn("HFBTHO_HFB858_ICOUM4_TAIL_BROYDEN_DEVICE_GAMMA", utilities)
        self.assertIn("hfb858_icoum4_tail_broyden_device_gamma_is_enabled()", solver)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter) .And. &", solver)
        self.assertIn("iiter >= hfb858_icoum4_tail_broyden_device_gamma_start_iter()", solver)
        self.assertIn("icoum4_tail_broyden_device_gamma_active", solver)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})

    def test_hfb862_icoum4_pretail_device_gamma_is_hfb827_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB862_ICOUM4_PRETAIL_BROYDEN_DEVICE_GAMMA")
        }

        self.assertIn("hfb862_icoum4_pretail_broyden_device_gamma_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB862_ICOUM4_PRETAIL_BROYDEN_DEVICE_GAMMA", utilities)
        self.assertIn("hfb862_icoum4_pretail_broyden_device_gamma_is_enabled()", solver)
        self.assertIn("icoum4_pretail_broyden_device_gamma_active", solver)
        self.assertIn("hfb827_icoum4_pretail_ro_only_spin_device_active(iiter) .And. &", solver)
        self.assertIn("hfb858_icoum4_tail_broyden_device_gamma_is_enabled() .And. &", solver)
        self.assertIn("iiter + 1_ipr >= hfb858_icoum4_tail_broyden_device_gamma_start_iter()", solver)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})

    def test_hfb568_icoum4_final_brin_d2d_requires_full_packet_chain(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D", utilities)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .And. &", utilities)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled() .And. &", utilities)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()) Then", utilities)
        self.assertIn("[HFB568_ICOUM4_FINAL_BRIN_D2D_REJECTED]", utilities)
        self.assertIn("hfb568_icoum4_final_brin_d2d_is_enabled", solver)
        self.assertIn("hfb568_icoum4_final_brin_d2d_is_enabled() .And. &", solver)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .And. &", solver)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled() .And. &", solver)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()", solver)
        self.assertIn("HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D", policy)

    def test_hfb563_d1s_ro_dj_bulk_mirror_is_default_on_and_packed(self) -> None:
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB563_D1S_RO_DJ_BULK_MIRROR")
        }
        self.assertIn("HFBTHO_HFB563_D1S_RO_DJ_BULK_MIRROR", utilities)
        self.assertIn("hfb563_d1s_ro_dj_bulk_mirror_enabled = .True.", utilities)
        self.assertIn("source-default after Cr50/Pb208 validation", utilities)
        self.assertIn("previous two-copy mirror path", utilities)
        self.assertIn("host_mirror_mode == densit_host_mirror_d1s_local_no_tau", densit_gpu)
        self.assertIn("hfb563_d1s_ro_dj_bulk_mirror_is_enabled()", densit_gpu)
        self.assertIn("gpu_pack_density_ro_dj_bulk", gpu_bridge)
        self.assertIn("k_pack_density_ro_dj_bulk", kernels)
        self.assertIn("densit.ro_dj_bulk", densit_gpu)
        self.assertIn(
            "gpu_allocate_matrices_checked(c_nghl, 4_C_Int, d_d1s_ro_dj_mirror_persist)",
            densit_gpu,
        )
        self.assertIn("HFBTHO_HFB563_D1S_RO_DJ_BULK_MIRROR", policy)
        self.assertEqual(policy_statuses, {"production-or-runner-mode"})

    def test_hfb564_d1s_no_pair_field_bulk_is_source_default_and_packed(self) -> None:
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB564_D1S_NO_PAIR_FIELD_BULK", utilities)
        self.assertIn("hfb564_d1s_no_pair_field_bulk_enabled = .True.", utilities)
        self.assertIn("hfb564_d1s_no_pair_field_bulk_is_enabled()", gpu_state)
        self.assertIn("gpu_unpack_d1s_no_pair_fields", gpu_bridge)
        self.assertIn("k_unpack_d1s_no_pair_fields", kernels)
        self.assertIn("state.field_arrays_d1s_compact_no_pair_bulk", gpu_state)
        self.assertIn("audit_label = 'state.field_arrays_d1s_compact_no_pair'", gpu_state)
        self.assertIn("gpu_transfer_audit_end(Trim(audit_label), 'H2D'", gpu_state)
        self.assertIn("HFBTHO_HFB564_D1S_NO_PAIR_FIELD_BULK", policy)

    def test_hfb653_d1s_spin_orbit_device_unpack_is_source_default(self) -> None:
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB653_D1S_SPIN_ORBIT_DEVICE_UNPACK")
        }
        self.assertIn("HFBTHO_HFB653_D1S_SPIN_ORBIT_DEVICE_UNPACK", utilities)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_enabled = .True.", utilities)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_is_enabled()", gpu_state)
        self.assertIn("gpu_unpack_d1s_no_pair_fields_device_spin", gpu_bridge)
        self.assertIn("k_unpack_d1s_no_pair_fields_device_spin", kernels)
        self.assertIn("double t_udj0 = crdj0 * rho0", kernels)
        self.assertIn("state.field_arrays_d1s_compact_no_pair_vnvp_spin_device", gpu_state)
        self.assertIn("Int(c_nghl, i8) * 2_i8 * 8_i8", gpu_state)
        self.assertIn("Crdj(0), Crdj(1), &", solver)
        self.assertIn("((.Not. coulomb_gaussian) .And. (icou == 0))", solver)
        self.assertIn("allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled()", gpu_state)
        self.assertEqual(policy_statuses, {"production-or-runner-mode"})

    def test_hfb825_icoum4_late_spin_device_unpack_is_validation_only(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_UNPACK")
        }
        start_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_START")
        }

        self.assertIn("HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_UNPACK", utilities)
        self.assertIn("HFBTHO_HFB825_ICOUM4_LATE_SPIN_DEVICE_START", utilities)
        self.assertIn("hfb825_icoum4_late_spin_device_unpack_enabled = .False.", utilities)
        self.assertIn("hfb825_icoum4_late_spin_device_start = 31_ipr", utilities)
        self.assertIn("(iteration == hfb825_icoum4_late_spin_device_start)", utilities)
        self.assertIn("HFB-737 rejected broad Coulomb-Gaussian two-column spin unpack", utilities)
        self.assertIn("hfb825_icoum4_late_spin_device_unpack_active(iiter)", solver)
        self.assertIn("coulomb_gaussian .And. (icou == -4)", solver)
        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertEqual(start_statuses, {"validation-opt-in"})

    def test_hfb826_icoum4_pretail_spin_device_is_source_default(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB826_ICOUM4_PRETAIL_SPIN_DEVICE_DEFAULT")
        }

        self.assertIn("HFBTHO_HFB826_ICOUM4_PRETAIL_SPIN_DEVICE_DEFAULT", utilities)
        self.assertIn("hfb826_icoum4_pretail_spin_device_enabled = .True.", utilities)
        self.assertIn("hfb596_d1s_residual_tail_default_is_enabled()", utilities)
        self.assertIn("iteration + 1_ipr == hfb596_d1s_residual_tail_min_iter", utilities)
        self.assertIn("residual <= hfb596_d1s_residual_tail_threshold", utilities)
        self.assertIn("hfb826_icoum4_pretail_spin_device_active(iiter, si)", solver)
        self.assertIn("hfb825_icoum4_late_spin_device_unpack_active(iiter) .Or. &", solver)
        self.assertEqual(policy_statuses, {"production-or-runner-mode"})

    def test_hfb827_icoum4_pretail_ro_only_spin_device_is_source_default(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB827_ICOUM4_PRETAIL_RO_ONLY_SPIN_DEVICE_DEFAULT")
        }

        self.assertIn("HFBTHO_HFB827_ICOUM4_PRETAIL_RO_ONLY_SPIN_DEVICE_DEFAULT", utilities)
        self.assertIn("hfb827_icoum4_pretail_ro_only_spin_device_enabled = .True.", utilities)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_is_enabled()", utilities)
        self.assertIn("hfb596_d1s_residual_pretail_ready", utilities)
        self.assertIn("hfb826_icoum4_pretail_spin_device_enabled", utilities)
        self.assertIn("hfb827_icoum4_pretail_ro_only_spin_device_active(iiter)", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_ro_only_spin_device)", solver)
        self.assertEqual(policy_statuses, {"production-or-runner-mode"})

    def test_hfb865_icoum4_exact_ro_only_spin_device_is_validation_only(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_UNPACK")
        }
        start_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_START")
        }

        self.assertIn("HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_UNPACK", utilities)
        self.assertIn("HFBTHO_HFB865_ICOUM4_EXACT_RO_ONLY_SPIN_DEVICE_START", utilities)
        self.assertIn("hfb865_icoum4_exact_ro_only_spin_device_enabled = .False.", utilities)
        self.assertIn("hfb865_icoum4_exact_ro_only_spin_device_start = 30_ipr", utilities)
        self.assertIn("HFB-825", utilities)
        self.assertIn("hfb865_icoum4_exact_ro_only_spin_device_active(iiter)", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_ro_only_spin_device)", solver)
        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertEqual(start_statuses, {"validation-opt-in"})

    def test_hfb837_icoum5_ro_only_spin_device_uses_resident_dj(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("(icou == -5) .And. &", solver)
        self.assertIn("hfb659_d1s_ro_only_spin_device_is_enabled() .And. &", solver)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &", solver)
        self.assertIn("(coulomb_gaussian .And. (icou == -5) .And. &", solver)
        self.assertIn(
            "get_densit_host_mirror_mode()==densit_host_mirror_d1s_local_ro_only_spin_device",
            compact_source(solver),
        )
        self.assertIn("coulg_d1s_no_tau_kinetic_active .And. &", solver)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_none) .And. (.Not. lpr)", solver)
        self.assertIn("ESO_rho_NABLA_J = expect_local_edf_gpu(5)", solver)
        self.assertIn("ESO_NABLA_rho_J = expect_local_edf_gpu(6)", solver)
        self.assertIn("state.field_arrays_d1s_compact_no_pair_vnvp_spin_device", (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("d1s_ro_only_spin_device_active = host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))

    def test_hfb840_icoum5_final_packet_uses_compact_ak_and_rkak_j(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("small_final_icoum5_compact_ak_packet_chain = (icou == -5) .And. coulomb_gaussian .And. &", solver)
        self.assertIn("small_final_icoum5_compact_ak_packet_chain .Or. &", solver)
        self.assertIn("small_final_nocoul_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum5_compact_ak_packet_chain) .And. &", solver)
        self.assertIn("(.Not. small_final_icoum5_compact_ak_packet_chain)", solver)
        self.assertIn("coulomb_gaussian .And. (icou == -5) .And. (n00 <= 12) .And. &", solver)
        self.assertIn("(icou == -5) .And. (n00 <= 12) .And. (.Not. switch_on_temperature)", multipole)
        self.assertIn("(.Not. canonical_wavefunctions)) j_from_rkak = .True.", multipole)

    def test_hfb841_icoum5_field_uses_one_column_tur0_relation(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb841_icoum5_tur0_relation_capture_active = finite_range .And. (Trim(skyrme) == 'D1S') .And. &", solver)
        self.assertIn("(n00 <= 12) .And. coulomb_gaussian .And. (icou == -5) .And. &", solver)
        self.assertIn("(get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_ro_only_spin_device) .And. &", solver)
        self.assertIn("hfb659_field_tur_capture_active = (finite_range .And. (Trim(skyrme) == 'D1S') .And. &", solver)
        self.assertIn("hfb841_icoum5_tur0_relation_capture_active", solver)
        self.assertIn("hfb841_icoum5_tur0_relation_field_now = &", solver)
        self.assertIn("hfb706_small_nocoul_tur0_relation_field_now .Or. hfb841_icoum5_tur0_relation_field_now", solver)
        self.assertIn("Call gpu_state_sync_d1s_compact_no_pair_tur0_relation_field( &", solver)
        self.assertIn("hfb659_field_tur0, Crdj(0), Crdj(1), &", solver)
        self.assertIn("success=shadow_field_scalars_sync_success", solver)

    def test_large_d1s_field_takeover_respects_force_cpu_densit(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        def assignment_window(marker: str, width: int = 3500) -> str:
            start = solver.index(marker)
            return solver[start : start + width]

        large_field_body = assignment_window(
            "large_gogny_gpu_field_active = gpu_runtime_policy_allows_gpu() .And. &"
        )
        thermal_field_body = assignment_window(
            "thermal_gogny_gpu_field_active = (n00 <= 12) .And. finite_range"
        )
        small_tail_body = assignment_window("hfb471_small_nocoul_field_takeover_active = &")
        gamdel_large_body = assignment_window(
            "gamdel_large_d1s_nocoul_source_default = (n00 > 12) .And. finite_range"
        )
        gamdel_thermal_body = assignment_window(
            "thermal_gogny_device_residency_active = finite_range .And. switch_on_temperature"
        )
        gamdel_broyden_body = assignment_window(
            "allow_gogny_gpu_broyden = constrained_device_broyden_active .Or. &"
        )
        gamdel_device_gamma_body = assignment_window(
            "thermal_broyden_device_gamma_active = thermal_broyden_device_gamma_active .Or. &"
        )

        self.assertIn("(.Not. force_cpu_densit_is_enabled())", large_field_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", thermal_field_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", small_tail_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", gamdel_large_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", gamdel_thermal_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", gamdel_broyden_body)
        self.assertIn("thermal_broyden_device_gamma_active = thermal_broyden_device_gamma_active .And. &", gamdel_device_gamma_body)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", gamdel_device_gamma_body)

    def test_hfb842_icoum5_full_device_field_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB842_ICOUM5_FULL_DEVICE_FIELD")
        }

        self.assertIn("HFBTHO_HFB842_ICOUM5_FULL_DEVICE_FIELD", utilities)
        self.assertIn("hfb842_icoum5_full_device_field_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("hfb842_icoum5_full_device_density_active = coulg_d1s_local_density_mirror_active .And. &", solver)
        self.assertIn("hfb842_icoum5_full_device_field_active = finite_range .And. coulomb_gaussian .And. (n00 <= 12) .And. &", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (icou == -5) .And. &", solver)
        self.assertIn("(get_densit_host_mirror_mode() == densit_host_mirror_none) .And. &", solver)
        self.assertIn("large_gogny_gpu_field_active = large_gogny_gpu_field_active .Or. hfb842_icoum5_full_device_field_active", solver)
        self.assertIn("[HFB842_ICOUM5_FULL_DEVICE_FIELD]", solver)

    def test_hfb843_icoum5_final_mirror_none_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB843_ICOUM5_FINAL_MIRROR_NONE")
        }

        self.assertIn("HFBTHO_HFB843_ICOUM5_FINAL_MIRROR_NONE", utilities)
        self.assertIn("hfb843_icoum5_final_mirror_none_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("hfb843_icoum5_final_mirror_none_is_enabled", solver)
        self.assertIn("((.Not. lpr) .Or. hfb843_icoum5_final_mirror_none_is_enabled()) .And. &", solver)
        self.assertIn("[HFB843_ICOUM5_FINAL_MIRROR_NONE]", solver)

    def test_hfb844_icoum5_final_brin_d2d_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB844_ICOUM5_FINAL_BRIN_D2D")
        }

        final_refresh = solver.split("device_no_mixing_final_canonical_device_brin = ", 1)[1].split(
            "Else If((.Not. DoMixing)", 1
        )[0]
        self.assertIn("HFBTHO_HFB844_ICOUM5_FINAL_BRIN_D2D", utilities)
        self.assertIn("hfb844_icoum5_final_brin_d2d_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("device_no_mixing_final_canonical_icoum5_brin", solver)
        self.assertIn("hfb842_icoum5_full_device_field_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb843_icoum5_final_mirror_none_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb844_icoum5_final_brin_d2d_is_enabled() .And. &", final_refresh)
        self.assertIn("device_no_mixing_final_canonical_icoum5_brin)) .Or. &", final_refresh)
        self.assertIn("[HFB844_ICOUM5_FINAL_BRIN_D2D]", solver)
        self.assertIn("'gamdel.brout_no_mixing', brout_mirror_success", solver)

    def test_hfb845_icoum5_deferred_norm_is_source_default_guarded(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB845_ICOUM5_DEFERRED_NORM")
        }

        self.assertIn("HFBTHO_HFB845_ICOUM5_DEFERRED_NORM", utilities)
        self.assertIn("hfb845_icoum5_deferred_norm_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("hfb845_icoum5_deferred_norm_is_enabled", densit)
        self.assertIn("((icou == -5) .And. hfb842_icoum5_full_device_field_is_enabled() .And. &", densit)
        self.assertIn("hfb843_icoum5_final_mirror_none_is_enabled() .And. &", densit)
        self.assertIn("hfb844_icoum5_final_brin_d2d_is_enabled() .And. &", densit)
        self.assertIn("hfb845_icoum5_deferred_norm_is_enabled())) .And. (n00 <= 12) .And. &", densit)

    def test_hfb846_icoum5_noemin_alambda_packet_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB846_ICOUM5_NOEMIN_ALAMBDA_PACKET")
        }

        self.assertIn("HFBTHO_HFB846_ICOUM5_NOEMIN_ALAMBDA_PACKET", utilities)
        self.assertIn("hfb846_icoum5_noemin_alambda_packet_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("hfb846_icoum5_noemin_alambda_packet_is_enabled", solver)
        self.assertIn("((icou == -5) .And. coulomb_gaussian .And. &", solver)
        self.assertIn("hfb842_icoum5_full_device_field_is_enabled() .And. &", solver)
        self.assertIn("hfb845_icoum5_deferred_norm_is_enabled() .And. &", solver)
        self.assertIn("hfb846_icoum5_noemin_alambda_packet_is_enabled()) .Or. &", solver)
        self.assertIn("zero_temp_static_alambda_noemin_allowed = ((icanon == 0) .Or. &", solver)
        self.assertIn("small_final_nocoul_min_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain) .And. &", solver)
        self.assertIn("Call gpu_qp_static_ztemp_alambda_sum_al_noemin_metadata", solver)

    def test_hfb847_icoum5_broyden_device_gamma_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB847_ICOUM5_BROYDEN_DEVICE_GAMMA")
        }

        self.assertIn("HFBTHO_HFB847_ICOUM5_BROYDEN_DEVICE_GAMMA", utilities)
        self.assertIn("hfb847_icoum5_broyden_device_gamma_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("icoum5_broyden_device_gamma_active = finite_range .And. (.Not. switch_on_temperature) .And. &", solver)
        self.assertIn("(n00 <= 12) .And. (Trim(skyrme) == 'D1S') .And. (icou == -5) .And. coulomb_gaussian .And. &", solver)
        self.assertIn("hfb842_icoum5_full_device_field_is_enabled() .And. &", solver)
        self.assertIn("hfb846_icoum5_noemin_alambda_packet_is_enabled() .And. &", solver)
        self.assertIn("hfb847_icoum5_broyden_device_gamma_is_enabled()", solver)
        self.assertIn("icou2_broyden_device_gamma_active .Or. &", solver)
        self.assertIn("icoum5_broyden_device_gamma_active .Or. icoum4_tail_broyden_device_gamma_active .Or. &", solver)
        self.assertIn("small_nocoul_tail_broyden_device_gamma_active", solver)

    def test_hfb848_icoum5_ws_field_seed_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB848_ICOUM5_WS_FIELD_SEED")
        }

        self.assertIn("HFBTHO_HFB848_ICOUM5_WS_FIELD_SEED", utilities)
        self.assertIn("hfb848_icoum5_ws_field_seed_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("seed_ws_icoum5_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == -5) .And. &", solver)
        self.assertIn("hfb842_icoum5_full_device_field_is_enabled() .And. &", solver)
        self.assertIn("hfb847_icoum5_broyden_device_gamma_is_enabled() .And. &", solver)
        self.assertIn("hfb848_icoum5_ws_field_seed_is_enabled() .And. (.Not. switch_on_temperature) .And. &", solver)
        self.assertIn("seed_ws_icoum5_on_device .Or. seed_ws_force_family_on_device", solver)

    def test_hfb856_icoum4_ws_field_seed_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB856_ICOUM4_WS_FIELD_SEED")
        }

        self.assertIn("HFBTHO_HFB856_ICOUM4_WS_FIELD_SEED", utilities)
        self.assertIn("hfb856_icoum4_ws_field_seed_enabled = .False.", utilities)
        self.assertEqual(policy_statuses, {"unsafe-probe"})
        self.assertIn("seed_ws_icoum4_hfb856_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == -4) .And. &", solver)
        self.assertIn("coulomb_gaussian .And. (n00 <= 12) .And. hfbdiag_gpu_is_enabled() .And. &", solver)
        self.assertIn("gogny_gpu_broyden_is_enabled() .And. hfb558_coulgauss_hybrid_is_enabled() .And. &", solver)
        self.assertIn("hfb856_icoum4_ws_field_seed_is_enabled() .And. (.Not. switch_on_temperature) .And. &", solver)
        self.assertIn("seed_ws_icoum4_on_device = seed_ws_icoum4_hfb336_on_device .Or. seed_ws_icoum4_hfb856_on_device", solver)
        self.assertIn("seed_ws_small_nocoul_on_device .Or. seed_ws_icoum4_on_device .Or. &", solver)

    def test_hfb849_icoum5_tiny_final_packet_is_source_default_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB849_ICOUM5_TINY_FINAL_PACKET")
        }

        self.assertIn("HFBTHO_HFB849_ICOUM5_TINY_FINAL_PACKET", utilities)
        self.assertIn("hfb849_icoum5_tiny_final_packet_enabled = .True.", utilities)
        self.assertEqual(policy_statuses, {"promoted-guarded-d1s-limited"})
        self.assertIn("hfb849_icoum5_tiny_final_packet_is_enabled", solver)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain = &", solver)
        self.assertIn("small_final_icoum5_compact_ak_packet_chain .And. &", solver)
        self.assertIn("hfb849_icoum5_tiny_final_packet_is_enabled()", solver)
        self.assertIn("((nd >= 3) .Or. hfb747_force_family_final_packet_active .Or. &", solver)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain) .And. &", solver)
        self.assertIn("Else If(small_final_icoum5_tiny_full_packet_chain .And. nd < 3) Then", solver)
        self.assertIn("2*small_final_canonical_packet_rho_size", solver)
        self.assertIn("packet_paired_evvk=small_final_packet_bulk(", solver)

    def test_hfb659_d1s_ro_only_spin_device_is_source_default_and_repairs_central_spin(self) -> None:
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB659_D1S_RO_ONLY_SPIN_DEVICE")
        }

        self.assertIn("HFBTHO_HFB659_D1S_RO_ONLY_SPIN_DEVICE", utilities)
        self.assertIn("hfb659_d1s_ro_only_spin_device_enabled = .True.", utilities)
        self.assertIn("Source-default after HFB-672", utilities)
        self.assertIn("HFBTHO_HFB661_D1S_PRE_BROYDEN_SYNC", utilities)
        self.assertIn("hfb661_d1s_pre_broyden_sync_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD", utilities)
        self.assertIn("hfb662_small_nocoul_compact_field_enabled = .False.", utilities)
        self.assertIn("densit_host_mirror_d1s_local_ro_only_spin_device = 6_ipr", utilities)
        self.assertIn("hfb659_d1s_ro_only_spin_device_is_enabled()", solver)
        self.assertIn("hfb671_field_tur_capture_default_active", solver)
        self.assertIn("hfb659_d1s_ro_only_spin_device_is_enabled() .Or. hfb671_field_tur_capture_default_active", solver)
        self.assertIn("hfb671_small_nocoul_ro_only_spin_default_active", solver)
        self.assertIn("hfb659_ro_only_spin_device_requested = hfb659_d1s_ro_only_spin_device_is_enabled() .Or. &", solver)
        self.assertIn("hfb471_small_nocoul_field_takeover_is_enabled() .And. &", solver)
        self.assertIn("hfb662_small_nocoul_compact_field_is_enabled() .And. &", solver)
        self.assertIn("hfb670_small_nocoul_residual_tail_is_enabled() .And. &", solver)
        self.assertIn("hfb661_d1s_pre_broyden_sync_is_enabled()", solver)
        self.assertIn("Call gpu_default_stream_synchronize()", solver)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_is_enabled()", solver)
        self.assertIn("gpu_expect_takeover_active = gpu_expect_takeover_active .Or. &", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_ro_only_spin_device)", solver)
        self.assertIn("hfb659_ro_only_spin_device_active = hfb659_ro_only_spin_device_requested .And. &", solver)
        self.assertIn("gpu_expect_local_edf_reductions", solver)
        self.assertIn("hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &", solver)
        self.assertIn("d1s_ro_only_spin_device_active = host_mirror_mode == densit_host_mirror_d1s_local_ro_only_spin_device", densit_gpu)
        self.assertIn("dj = zero", densit_gpu)
        self.assertIn("device_spin_central_repair", gpu_state)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_ro_only_spin_device", gpu_state)
        self.assertIn("d_dj_persist, Merge(1_C_INT, 0_C_INT, device_spin_central_repair)", gpu_state)
        self.assertIn("input_is_iso_fields", gpu_state)
        self.assertIn("packet_is_iso", gpu_bridge)
        self.assertIn("hfb659_field_tur_ready", solver)
        self.assertIn("hfb659_field_tur0(ihli) = tUr(1)", solver)
        self.assertIn("add_central_spin", gpu_bridge)
        self.assertIn("double dj0 = __dadd_rn(dj_n, dj_p);", kernels)
        self.assertIn("double t_ur0 = __dmul_rn(crdj0, dj0);", kernels)
        self.assertIn("if (packet_is_iso != 0) {", kernels)
        self.assertIn("double t0 = __dadd_rn(vn, t_ur0);", kernels)
        self.assertIn("vn = __dadd_rn(vn, __dadd_rn(t_ur0, t_ur1));", kernels)
        self.assertIn("vp = __dadd_rn(vp, __dadd_rn(t_ur0, -t_ur1));", kernels)
        hfb661_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB661_D1S_PRE_BROYDEN_SYNC")
        }
        hfb662_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD")
        }
        self.assertEqual(policy_statuses, {"production-or-runner-mode"})
        self.assertEqual(hfb661_statuses, {"validation-opt-in"})
        self.assertEqual(hfb662_statuses, {"validation-opt-in"})

    def test_hfb676_small_nocoul_rho_power_field_is_opt_in_one_column_probe(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB676_SMALL_NOCOUL_RHO_POWER_FIELD")
        }

        self.assertIn("HFBTHO_HFB676_SMALL_NOCOUL_RHO_POWER_FIELD", utilities)
        self.assertIn("hfb676_small_nocoul_rho_power_field_enabled = .False.", utilities)
        self.assertIn("hfb676_field_rho0_sigma", solver)
        self.assertIn("hfb676_field_rho0_sigma(ihli) = RHO_0**sigma", solver)
        self.assertIn("gpu_state_sync_d1s_compact_no_pair_rho_power_field", solver)
        self.assertIn("state.field_arrays_d1s_compact_no_pair_rho_power", gpu_state)
        self.assertIn("Int(c_nghl, i8) * 8_i8", gpu_state)
        self.assertIn("gpu_unpack_d1s_no_pair_fields_rho_power_device_spin", bridge)
        self.assertIn("k_unpack_d1s_no_pair_fields_rho_power_device_spin", kernels)
        self.assertIn("double rho0_sigma = d_rho0_sigma[idx];", kernels)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb706_small_nocoul_tur0_relation_field_is_opt_in_one_column_probe(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_FIELD")
        }
        hfb785_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB785_D1S_TUR0_CPU_DENOMINATOR")
        }

        self.assertIn("HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_FIELD", utilities)
        self.assertIn("HFBTHO_HFB706_SMALL_NOCOUL_TUR0_RELATION_MAX_ITER", utilities)
        self.assertIn("hfb706_small_nocoul_tur0_relation_field_enabled = .False.", utilities)
        self.assertIn("hfb706_small_nocoul_tur0_relation_field_active(iiter)", solver)
        self.assertIn("gpu_state_sync_d1s_compact_no_pair_tur0_relation_field", solver)
        self.assertIn("state.field_arrays_d1s_compact_no_pair_tur0_relation", gpu_state)
        self.assertIn("Int(c_nghl, i8) * 8_i8", gpu_state)
        self.assertIn("gpu_unpack_d1s_no_pair_fields_tur0_relation_device_spin", bridge)
        self.assertIn("k_unpack_d1s_no_pair_fields_tur0_relation_device_spin", kernels)
        self.assertIn("HFBTHO_HFB785_D1S_TUR0_CPU_DENOMINATOR", kernels)
        self.assertIn("hfb785_d1s_tur0_cpu_denominator_is_enabled", kernels)
        self.assertIn("d1s_tur1_from_tur0_compact_relation", kernels)
        self.assertIn("d1s_tur1_from_tur0_cpu_denominator_order", kernels)
        self.assertIn("__dadd_rn(rho0, eps)", kernels)
        self.assertIn("__dadd_rn(__dmul_rn(2.0, rho0), density_rearrangement)", kernels)
        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertEqual(hfb785_statuses, {"validation-opt-in"})

    def test_hfb806_converged_tur0_relation_is_residual_gated_opt_in_probe(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION")
        }

        self.assertIn("HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION", utilities)
        self.assertIn("HFBTHO_HFB806_SMALL_NOCOUL_CONVERGED_TUR0_RELATION_SI_MAX", utilities)
        self.assertIn("hfb806_small_nocoul_converged_tur0_relation_enabled = .False.", utilities)
        self.assertIn("Abs(residual) <= hfb806_small_nocoul_converged_tur0_relation_si_max", utilities)
        self.assertIn("hfb806_small_nocoul_converged_tur0_relation_active(iiter, si)", solver)
        self.assertIn("gpu_state_sync_d1s_compact_no_pair_tur0_relation_field", solver)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb707_small_nocoul_tur_relation_stats_is_tiny_opt_in_probe(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS")
        }

        self.assertIn("HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS", utilities)
        self.assertIn("HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS_START", utilities)
        self.assertIn("HFBTHO_HFB707_SMALL_NOCOUL_TUR_RELATION_STATS_END", utilities)
        self.assertIn("hfb707_small_nocoul_tur_relation_stats_in_range(iiter)", solver)
        self.assertIn("[HFB707_TUR_RELATION_STATS]", solver)
        self.assertIn("gpu_state_d1s_tur0_relation_stats", gpu_state)
        self.assertIn("gpu_d1s_tur0_relation_stats_d2h", bridge)
        self.assertIn("k_d1s_tur0_relation_stats", kernels)
        self.assertIn("hfb707.d1s_tur_relation_stats", kernels)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb716_compact_field_rn_is_default_off_validation_probe(self) -> None:
        field = (CODE / "hfbtho_gpu_field.cu").read_text(encoding="utf-8", errors="ignore")
        rn_kernel = field.split("__global__ void k_field_skyrme_rn_probe(", 1)[1].split(
            "extern \"C\" {", 1
        )[0]
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB716_COMPACT_FIELD_RN")
        }

        self.assertIn("HFBTHO_HFB716_COMPACT_FIELD_RN", field)
        self.assertIn("hfb716_compact_field_rn_enabled_c()", field)
        self.assertIn("k_field_skyrme_rn_probe<<<blocks, threads>>>", field)
        self.assertIn("k_build_d1s_no_pair_tur01_density_packet<<<blocks, threads>>>", field)
        self.assertIn(
            "int compact_field_rn = (compact_no_pair != 0 && hfb716_compact_field_rn_enabled_c()) ? 1 : 0;",
            field,
        )
        self.assertIn("int compact_field_rn = hfb716_compact_field_rn_enabled_c() ? 1 : 0;", field)
        self.assertIn("int compact_no_pair, int compact_field_rn,", rn_kernel)
        self.assertIn("if (compact_no_pair && compact_field_rn) {", rn_kernel)
        self.assertIn("if (compact_field_rn != 0) {", field)
        self.assertIn("tUr0 = __dadd_rn(tUr0, __dmul_rn(__dmul_rn(2.0, Urhorho_0_0), RHO_0));", field)
        self.assertIn("__dadd_rn", rn_kernel)
        self.assertIn("__dmul_rn", rn_kernel)
        self.assertIn("__ddiv_rn", rn_kernel)
        self.assertEqual(policy_statuses, {"validation-opt-in"})

    def test_hfb705_small_nocoul_rho_power_pretail_hybrid_is_opt_in(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_PRETAIL")
        }
        max_iter_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_MAX_ITER")
        }

        self.assertIn("HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_PRETAIL", utilities)
        self.assertIn("HFBTHO_HFB705_SMALL_NOCOUL_RHO_POWER_MAX_ITER", utilities)
        self.assertIn("hfb705_small_nocoul_rho_power_pretail_enabled = .False.", utilities)
        self.assertIn("hfb705_small_nocoul_rho_power_max_iter = 28_ipr", utilities)
        self.assertIn("hfb705_small_nocoul_rho_power_pretail_active(iteration)", utilities)
        self.assertIn("hfb705_small_nocoul_rho_power_pretail_is_enabled()", solver)
        self.assertIn("hfb705_small_nocoul_rho_power_pretail_active(iiter)", solver)
        self.assertIn("hfb676_small_nocoul_rho_power_field_is_enabled() .Or. &", solver)
        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertEqual(max_iter_statuses, {"validation-opt-in"})

    def test_hfb662_small_nocoul_compact_field_refines_hfb471_only(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("HFBTHO_HFB662_SMALL_NOCOUL_COMPACT_FIELD", utilities)
        self.assertIn("hfb662_small_nocoul_compact_field_enabled = .False.", utilities)
        self.assertIn("hfb662_small_nocoul_compact_field_is_enabled()", solver)
        self.assertIn(
            "(hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_now) .And. &",
            solver,
        )
        self.assertIn("early fixed-point iterations", solver)
        self.assertIn(
            "hfb662_small_nocoul_compact_field_active = hfb471_small_nocoul_field_takeover_active .And. &",
            solver,
        )
        self.assertIn("(get_densit_host_mirror_mode() == densit_host_mirror_none) .And. &", solver)
        self.assertIn("hfb662_small_nocoul_compact_field_active) .And. &", solver)
        self.assertIn("[HFB662_SMALL_NOCOUL_COMPACT_FIELD]", solver)
        self.assertIn(
            "Call set_gogny_small_nocoul_compact_field_runtime_active(hfb662_small_nocoul_compact_field_active)",
            solver,
        )
        self.assertNotIn("Call set_gogny_small_nocoul_compact_field_runtime_active(.True.)", solver)
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("gogny_small_nocoul_compact_field_runtime_is_active())", gogny)
        self.assertNotIn("compact_field_deterministic_override", gogny)

    def test_small_nocoul_audit_profile_does_not_force_deterministic_gogny_producers(self) -> None:
        truth_set = (ROOT / "tools" / "gogny_truth_set.py").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV", truth_set)
        profile_src = truth_set.split("SMALL_D1S_NOCOUL_RESIDENT_AUDIT_ENV = (", 1)[1].split(")\n\n", 1)[0]
        self.assertNotIn("HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2", profile_src)
        self.assertNotIn("HFBTHO_HFB512_DETERMINISTIC_GOGNY_PHASE1", profile_src)
        self.assertNotIn("HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR", profile_src)
        self.assertNotIn("HFBTHO_HFB473_SMALL_NOCOUL_EXPECT_MIRROR_NONE", profile_src)

    def test_gogny_residency_trace_reports_field_source_not_just_ready_device(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("gogny_last_field_source_label", solver)
        self.assertIn("gogny_field_source_label", solver)
        self.assertIn("gogny_last_field_source_label = gogny_field_source_label", solver)
        self.assertIn("'field_source=', Trim(gogny_last_field_source_label)", solver)
        self.assertIn("[GOGNY_FIELD_SOURCE_TXN]", solver)
        self.assertIn("field_source=", solver)
        self.assertIn("device_small_nocoul_compact_field", solver)
        self.assertIn("host_compact_no_pair_field_h2d", solver)
        self.assertIn("host_rho_power_device_unpack", solver)
        self.assertIn("host_tur0_device_unpack", solver)
        self.assertIn("host_field_cpu_loop", solver)
        self.assertIn("host_field_cpu_loop_shadow", solver)

    def test_gogny_field_shadow_syncs_resident_density_and_restores_device_fields(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_GOGNY_FIELD_ITER_END", utilities)
        self.assertIn("gogny_large_gpu_field_shadow_in_range", utilities)
        self.assertIn("gogny_large_gpu_field_shadow_in_range(iiter)", solver)
        self.assertIn("GOGNY_FIELD_ITER_END", policy)
        self.assertIn("field_shadow_density_sync_active = do_large_gogny_field_shadow", solver)
        self.assertIn("If(field_shadow_density_sync_active) Then", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_ro_persist, ro)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 2_C_Int, d_dj_persist, dj)", solver)
        self.assertIn(
            "If(.Not. (block_wel_field_parity_trace .Or. constrained_d1s_local_field_shadow_active)) Then",
            solver,
        )
        self.assertIn("vn = gpu_field_shadow(:, 1)", solver)
        self.assertIn("ro = trace_ro_save", solver)

    def test_gogny_broyden_shadow_uses_iteration_range(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")

        self.assertIn("HFBTHO_GOGNY_BROYDEN_ITER_END", utilities)
        self.assertIn("gogny_broyden_shadow_end_iteration", utilities)
        self.assertIn("gogny_broyden_shadow_history_active", utilities)
        self.assertIn("gogny_broyden_shadow_in_range", utilities)
        self.assertIn("do_gogny_broyden_shadow = gogny_broyden_shadow_history_active(iiter)", solver)
        self.assertIn("report_gogny_broyden_shadow = gogny_broyden_shadow_in_range(iiter)", solver)
        self.assertIn("If(do_gogny_broyden_shadow) Then", solver)
        self.assertIn("If(report_gogny_broyden_shadow) Then", solver)
        self.assertNotIn("iiter == gogny_broyden_shadow_target_iteration()", solver)
        self.assertIn("GOGNY_BROYDEN_ITER_END", policy)

    def test_hfb364_density_producer_reuses_residual_trace_gate(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("[HFB364_DENSITY_PRODUCER]", solver)
        self.assertIn("[HFB364_DENSITY_PRODUCER]", densit_gpu)
        self.assertIn("'source='//Trim(source)", densit_gpu)
        self.assertIn("hfb364_local_idx = hfb364_target_idx - hfb364_lane * nhhdim", solver)
        self.assertIn("'final_ro_n=', block_density_final_ro(1)", solver)
        self.assertIn("trace_gate=', 'HFBTHO_GOGNY_RESIDUAL_POINT_TRACE'", solver)
        self.assertIn("HFBTHO_GOGNY_DENSITY_POINT_IHLI", policy)
        self.assertIn("HFBTHO_GOGNY_RESIDUAL_POINT_", policy)

    def test_hfb365_density_sum_audit_reuses_residual_trace_gate(self) -> None:
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("[HFB365_DENSITY_SUM_AUDIT]", densit_gpu)
        self.assertIn("host_density_sums(1) = Sum(trace_raw_ro(:,1))", densit_gpu)
        self.assertIn("'delta_ro_n=', density_sums(1) - host_density_sums(1)", densit_gpu)
        self.assertIn("densit.hfb365_raw_ro", densit_gpu)
        self.assertIn("densit.hfb365_raw_dro", densit_gpu)
        self.assertIn("trace_gate=', 'HFBTHO_GOGNY_RESIDUAL_POINT_TRACE'", densit_gpu)
        self.assertIn("HFBTHO_GOGNY_RESIDUAL_POINT_", policy)

    def test_hfb367_qp_trajectory_full_columns_is_default_off_audit(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_GOGNY_QP_TRAJECTORY_FULL", utilities)
        self.assertIn("gogny_qp_trajectory_trace_full_columns = .False.", utilities)
        self.assertIn("gogny_qp_trajectory_trace_full()", solver)
        self.assertIn("gogny_qp_trajectory_trace_full()", densit_gpu)
        self.assertIn("full_columns=", solver)
        self.assertIn("full_columns=", densit_gpu)
        self.assertIn("HFBTHO_GOGNY_(XMIX_TRACE", policy)
        self.assertIn("QP_[A-Z0-9_]+", policy)

    def test_hfb368_density_k_contrib_uses_full_qp_trace_gate(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("[HFB368_DENSITY_K_CONTRIB]", solver)
        self.assertIn("[HFB368_DENSITY_K_CONTRIB]", densit_gpu)
        self.assertIn("qp_trace_full_columns .And. ihil == block_density_trace_ihli", solver)
        self.assertIn("trace_k_contrib = gogny_qp_trajectory_trace_full()", densit_gpu)
        self.assertIn("'raw_ro=', TEMP2", solver)
        self.assertIn("'raw_ro=', temp2", densit_gpu)

    def test_hfb369_qp_trajectory_reports_anchor_and_gap(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("'anchor_kind=', qp_trace_anchor_kind", solver)
        self.assertIn("'anchor_value=', qp_trace_anchor_value", solver)
        self.assertIn("'gap_prev=', qp_trace_gap_prev", solver)
        self.assertIn("'anchor_kind=', qp_trace_anchor_kind", densit_gpu)
        self.assertIn("'anchor_value=', qp_trace_anchor_value", densit_gpu)
        self.assertIn("'gap_prev=', qp_trace_gap_prev", densit_gpu)

    def test_hfb347_stop_trace_is_even_even_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB347_STOP_TRACE", solver)
        self.assertIn("HFBTHO_HFB347_STOP_BUFFER_TRACE", solver)
        self.assertIn("[HFB347_STOP_WINDOW]", solver)
        self.assertIn("[HFB347_STOP_BUFFER]", solver)
        self.assertIn("hfb347_stop_trace_supported", solver)
        self.assertIn("hfb347_stop_trace_enabled) Call Flush(6)", solver)

    def test_hfb348_broyden_point_trace_is_cpu_gpu_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB348_BROYDEN_POINT_TRACE", solver)
        self.assertIn("HFBTHO_HFB348_BROYDEN_POINT_TRACE", kernels)
        self.assertIn("HFBTHO_HFB348_BROYDEN_HISTORY_TRACE", solver)
        self.assertIn("HFBTHO_HFB348_BROYDEN_HISTORY_TRACE", kernels)
        self.assertIn("[HFB348_BROYDEN_POINT]", solver)
        self.assertIn("[HFB348_BROYDEN_POINT]", kernels)
        self.assertIn("1096", solver)
        self.assertIn("1096", kernels)

    def test_hfb349_brout_brin_trace_is_selected_lane_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfb349_device = solver.split("Subroutine hfb349_brout_brin_trace_device", 1)[1].split(
            "End Subroutine hfb349_brout_brin_trace_device", 1
        )[0]
        self.assertIn("HFBTHO_HFB349_BROUT_BRIN_TRACE", solver)
        self.assertIn("HFBTHO_HFB349_BROUT_BRIN_TRACE_EXTRA_IDX", solver)
        self.assertIn("[HFB349_BROUT_BRIN]", solver)
        self.assertIn("device_after_local_pack", solver)
        self.assertIn("device_after_gogny_pre_broyden", solver)
        self.assertIn("device_pre_broyden", solver)
        self.assertIn("host_pre_broyden", solver)
        self.assertIn("gpu_get_vector_points_d2h", solver)
        self.assertIn("Use HFBTHO_GPU, Only : gpu_get_vector_points_d2h", hfb349_device)
        self.assertIn("Call gpu_get_vector_points_d2h", hfb349_device)
        self.assertNotIn("Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h", hfb349_device)
        self.assertIn("Do iw=lout,lfile", solver)
        self.assertIn("1661", solver)

    def test_hfb350_brin_seed_trace_is_brin_only_audit(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfb350_report = solver.split("Subroutine hfb350_brin_seed_trace_report", 1)[1].split(
            "End Subroutine hfb350_brin_seed_trace_report", 1
        )[0]
        self.assertIn("HFBTHO_HFB350_BRIN_SEED_TRACE", solver)
        self.assertIn("HFBTHO_HFB350_BRIN_SEED_TRACE_EXTRA_IDX", solver)
        self.assertIn("[HFB350_BRIN_SEED]", solver)
        self.assertIn("device_post_broyden_brin_seed", solver)
        self.assertIn("iter_pre_hfbdiag_brin", solver)
        self.assertIn("cpu_broyden_h2d_post_brin_seed", solver)
        self.assertIn("transforms d_brout into residual workspace", solver)
        self.assertIn("gpu_get_vector_points_d2h", solver)
        self.assertIn("1661", solver)
        self.assertIn("Do iw=lout,lfile", hfb350_report)
        self.assertIn("Call Flush(lout)", hfb350_report)
        self.assertIn("Call Flush(lfile)", hfb350_report)

    def test_scalar_residual_traces_import_segment_helper(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        fixed_seed = solver.split("Subroutine gogny_fixed_point_seed_trace_report", 1)[1].split(
            "End Subroutine gogny_fixed_point_seed_trace_report", 1
        )[0]
        residual_device = solver.split("Subroutine gogny_residual_point_trace_device", 1)[1].split(
            "End Subroutine gogny_residual_point_trace_device", 1
        )[0]
        self.assertIn("Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h", fixed_seed)
        self.assertIn("Call gpu_get_vector_segment_d2h", fixed_seed)
        self.assertNotIn("Use HFBTHO_GPU, Only : gpu_get_vector_points_d2h", fixed_seed)
        self.assertIn("Use HFBTHO_GPU, Only : gpu_get_vector_segment_d2h", residual_device)
        self.assertIn("Call gpu_get_vector_segment_d2h", residual_device)
        self.assertNotIn("Use HFBTHO_GPU, Only : gpu_get_vector_points_d2h", residual_device)

    def test_hfb395_active_feedback_trace_is_combined_snapshot_audit(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB395_ACTIVE_FEEDBACK_TRACE", solver)
        self.assertIn("HFBTHO_HFB395_ACTIVE_FEEDBACK_TRACE_EXTRA_IDX", solver)
        self.assertIn("[HFB395_ACTIVE_FEEDBACK_MAX]", solver)
        self.assertIn("[HFB395_ACTIVE_FEEDBACK_POINT]", solver)
        self.assertIn("sumnz_n=", solver)
        self.assertIn("inner_n=", solver)
        self.assertIn("gpu_broyden_feedback_snapshot_d2h", solver)
        self.assertIn("gpu_broyden_feedback_snapshot_d2h", bridge)
        self.assertIn("k_broyden_feedback_snapshot", kernels)
        self.assertIn("hfb395.broyden_feedback_snapshot", kernels)
        self.assertIn("d_broyden_feedback_snapshot_cached", kernels)
        self.assertIn("free_broyden_feedback_snapshot_cache", kernels)
        self.assertIn("HFBTHO_HFB395_ACTIVE_FEEDBACK_TRACE", policy)
        self.assertIn("1661", solver)

    def test_hfb605_broyden_max_history_trace_is_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE", solver)
        self.assertIn("HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE", kernels)
        self.assertIn("[HFB605_BROYDEN_MAX_HISTORY]", solver)
        self.assertIn("[HFB605_BROYDEN_MAX_HISTORY]", kernels)
        self.assertIn("hfb605_broyden_max_history_active", solver)
        self.assertIn("hfb605_broyden_max_history_enabled_for_iter", kernels)
        self.assertIn("hfb605_max_history_trace", kernels)
        self.assertIn("residual_max_pair_required", kernels)
        self.assertIn("^HFBTHO_HFB605_BROYDEN_MAX_HISTORY_TRACE(_START|_END)?$", policy)
        self.assertIn('"status": "audit-telemetry"', policy)
        self.assertIn("not promotion evidence", policy)

    def test_hfb491_broyden_stage_trace_is_compact_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB491_BROYDEN_STAGE_TRACE", solver)
        self.assertIn("HFBTHO_HFB491_BROYDEN_STAGE_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB491_BROYDEN_STAGE_TRACE_END", solver)
        self.assertIn("[HFB491_BROYDEN_STAGE_TRACE]", solver)
        self.assertIn("device_after_local_pack", solver)
        self.assertIn("host_after_local_pack", solver)
        self.assertIn("device_after_gogny_pre_constraints", solver)
        self.assertIn("host_after_gogny_pre_constraints", solver)
        self.assertIn("device_pre_broyden", solver)
        self.assertIn("host_pre_broyden", solver)
        self.assertIn("gpu_broyden_residual_triplet_stats_d2h", solver)
        self.assertIn("HFBTHO_HFB491_BROYDEN_STAGE_TRACE", policy)

    def test_hfb494_broyden_stage_points_trace_is_scalar_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB494_BROYDEN_STAGE_POINTS_TRACE", solver)
        self.assertIn("[HFB494_BROYDEN_STAGE_POINT]", solver)
        self.assertIn("1018_ipr", solver)
        self.assertIn("1348_ipr", solver)
        self.assertIn("residual_max_idx", solver)
        self.assertIn("Int(stats(21), Kind=ipr)", solver)
        self.assertIn("Integer(ipr), Intent(Out) :: points(:), point_count", solver)
        self.assertIn("Integer(ipr) :: points(16), point_count", solver)
        self.assertIn("gpu_get_vector_points_d2h", solver)
        self.assertIn("HFBTHO_HFB494_BROYDEN_STAGE_POINTS_TRACE", policy)

    def test_hfb505_local_pack_source_trace_is_default_off_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB505_LOCAL_PACK_SOURCE_TRACE", solver)
        self.assertIn("HFBTHO_HFB505_LOCAL_PACK_SOURCE_EXTRA_IDX", solver)
        self.assertIn("hfb505_local_pack_source_trace_enabled", solver)
        self.assertIn("hfb505_local_pack_source_extra_idx", solver)
        self.assertIn("[HFB505_LOCAL_PACK_SOURCE]", solver)
        self.assertIn("[HFB505_DEVICE_PACK_SOURCE]", solver)
        self.assertIn("gpu_trace_pack_skyrme_input", solver)
        self.assertIn("local_reconstructed=", solver)
        self.assertIn("point_count < Size(points)", solver)
        self.assertIn("block_brout_source_trace_report", solver)
        self.assertIn("Index(stage, 'after_local_pack') > 0", solver)
        self.assertIn("host_field_rebuild_against_stage_scalar", solver)
        self.assertIn("device_pack_source_record", solver)
        self.assertIn("HFBTHO_HFB505_LOCAL_PACK_SOURCE(_TRACE|_EXTRA_IDX)", policy)

    def test_hfb524_gogny_increment_trace_is_selected_point_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        hfb494_print_gate = solver.find("If(.Not. hfb494_broyden_stage_points_enabled) Return")
        self.assertIn("HFBTHO_HFB524_GOGNY_INCREMENT_TRACE", solver)
        self.assertIn("HFBTHO_HFB524_GOGNY_INCREMENT_TRACE_EXTRA_IDX", solver)
        self.assertIn("hfb524_gogny_increment_trace_enabled", solver)
        self.assertIn("hfb524_gogny_increment_trace_point", solver)
        self.assertIn("hfb524_gogny_increment_snapshot_store_host", solver)
        self.assertIn("hfb854.gogny_increment_local_snapshot", solver)
        self.assertIn("[HFB524_GOGNY_INCREMENT_LOCAL]", solver)
        self.assertIn("[HFB524_GOGNY_INCREMENT_POINT]", solver)
        self.assertIn("local_snapshot=", solver)
        self.assertIn("(.Not. hfb524_gogny_increment_trace_enabled())", solver)
        self.assertNotEqual(hfb494_print_gate, -1)
        self.assertLess(
            solver.find("Call hfb524_gogny_increment_trace_point"),
            hfb494_print_gate,
        )
        self.assertIn("gogny_increment=", solver)
        self.assertIn("Index(stage, 'after_local_pack') > 0", solver)
        self.assertIn("Index(stage, 'after_gogny') > 0", solver)
        self.assertIn("HFBTHO_HFB524_GOGNY_INCREMENT_TRACE(_EXTRA_IDX)?", policy)

    def test_hfb525_brin_provenance_trace_is_selected_point_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB525_BRIN_PROVENANCE_TRACE", solver)
        self.assertIn("HFBTHO_HFB525_BRIN_PROVENANCE_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB525_BRIN_PROVENANCE_TRACE_END", solver)
        self.assertIn("HFBTHO_HFB525_BRIN_PROVENANCE_TRACE_EXTRA_IDX", solver)
        self.assertIn("hfb525_brin_provenance_trace_point", solver)
        self.assertIn("[HFB525_BRIN_PROVENANCE]", solver)
        self.assertIn("iter_pre_hfbdiag_brin", solver)
        self.assertIn("post_broyden_brin_seed", solver)
        self.assertIn("Index(stage, 'after_local_pack') > 0", solver)
        self.assertIn("delta_to_prior_post=", solver)
        self.assertIn("delta_to_pre=", solver)
        self.assertIn("gpu_get_vector_points_d2h", solver)
        self.assertIn("HFBTHO_HFB525_BRIN_PROVENANCE_TRACE(_START|_END|_EXTRA_IDX)?", policy)

    def test_hfb526_broyden_seed_update_trace_is_selected_point_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE", solver)
        self.assertIn("HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE_END", solver)
        self.assertIn("HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE_EXTRA_IDX", solver)
        self.assertIn("hfb526_broyden_seed_update_trace_device", solver)
        self.assertIn("hfb526_broyden_seed_update_trace_host", solver)
        self.assertIn("[HFB526_BROYDEN_SEED_UPDATE]", solver)
        self.assertIn("device_pre_broyden_seed", solver)
        self.assertIn("device_post_broyden_seed", solver)
        self.assertIn("host_pre_broyden_seed", solver)
        self.assertIn("host_post_broyden_seed", solver)
        self.assertIn("update_delta=", solver)
        self.assertIn("gpu_get_vector_points_d2h", solver)
        self.assertIn("HFBTHO_HFB526_BROYDEN_SEED_UPDATE_TRACE(_START|_END|_EXTRA_IDX)?", policy)

    def test_hfb495_icoum4_final_packet_uses_existing_compact_gate(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("hfb336_coulgauss_icoum4_resident_is_enabled", hfbdiag)
        self.assertIn("small_final_canonical_compact_ak_packet_chain = small_final_canonical_qp_columns", hfbdiag)
        self.assertIn("small_final_icoum4_compact_default_chain", hfbdiag)
        self.assertIn("small_final_icoum4_metadata_chain", hfbdiag)
        self.assertIn("small_final_icoum4_device_chain = (icou == -4) .And. coulomb_gaussian .And. &", hfbdiag)
        self.assertIn("(n00 <= 12) .And. hfb336_coulgauss_icoum4_resident_is_enabled()", hfbdiag)
        self.assertIn("(n00 <= 12) .And. (small_final_icoum4_device_chain .Or. &", hfbdiag)
        self.assertIn("small_final_icoum4_compact_default_chain)", hfbdiag)
        self.assertIn("small_final_nocoul_packet_chain = (icou == 0) .And. (.Not. coulomb_gaussian) .And. &", hfbdiag)
        self.assertIn("small_final_icou2_packet_chain = small_final_icou2_device_chain", hfbdiag)
        self.assertNotIn("(small_final_nocoul_packet_chain .Or. small_final_icoum4_device_chain .Or. &", hfbdiag)
        self.assertIn("small_final_icou2_vanishing_device_chain .Or. &", hfbdiag)
        self.assertIn("hfb482_small_nocoul_bulk_final_packet_is_enabled()) .And.", hfbdiag)

    def test_hfb497_icoum4_final_metadata_uses_existing_bulk_gate(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("small_final_canonical_metadata_only = small_final_canonical_qp_columns .And. norm_to_improve", hfbdiag)
        self.assertIn("small_final_icoum4_device_chain = (icou == -4) .And. coulomb_gaussian .And. &", hfbdiag)
        self.assertIn("small_final_icoum4_metadata_chain .Or.", hfbdiag)
        self.assertIn("(.Not. DO_FITT) .And. (.Not. collective_inertia) .And. (.Not. fission_fragments)", hfbdiag)
        self.assertIn("small_final_nocoul_metadata_chain = (icou == 0) .And. (.Not. coulomb_gaussian) .And. &", hfbdiag)
        self.assertIn("small_final_icou2_metadata_chain = &", hfbdiag)
        self.assertIn("(small_final_nocoul_metadata_chain .Or. small_final_icoum4_metadata_chain .Or. &", hfbdiag)
        self.assertIn("small_final_icou2_metadata_chain .Or. small_final_icoum5_compact_ak_packet_chain) .And. &", hfbdiag)
        self.assertIn("small_final_canonical_bulk_metadata = small_final_canonical_metadata_only .And. &", hfbdiag)
        self.assertIn("hfb481_small_nocoul_bulk_metadata_is_enabled() .And. &", hfbdiag)

    def test_hfb508_icoum4_direct_rkak_avoids_shadow_takeover(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("small_icoum4_direct_rkak_metadata", hfbdiag)
        self.assertIn("hfb336_coulgauss_icoum4_resident_is_enabled() .And. rkak_device_build_enabled_local", hfbdiag)
        self.assertIn("If(small_icoum4_direct_rkak_metadata) Then", hfbdiag)
        self.assertIn("takeover_enabled = .False.", hfbdiag)
        self.assertIn("If(small_icoum4_direct_rkak_metadata .And. (.Not. takeover_enabled)) Then", hfbdiag)
        self.assertIn("cpu_rkak_reference_needed = .False.", hfbdiag)
        self.assertIn("small_icoum4_direct_rkak_metadata .Or. &", hfbdiag)
        self.assertIn("constrained_d1s_hfbdiag_qp_bridge) .And. finite_range", hfbdiag)

    def test_hfb879_hfb336_compound_fails_closed_with_cpu_tail_boundary(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_notes = {
            entry["note"]
            for entry in self.matching_policy_entries("HFBTHO_HFB336_COULGAUSS_ICOUM4_RESIDENT")
        }
        self.assertIn("hfb336_requested", utilities)
        self.assertIn(
            "hfb336_coulgauss_icoum4_resident_enabled = hfb336_requested .And. &",
            utilities,
        )
        self.assertIn("(.Not. hfb556_coulgauss_tail_cpu_is_enabled())", utilities)
        self.assertIn("hfb604_d1s_unsafe_early_tail_ok_is_enabled())", utilities)
        self.assertIn("[HFB879_HFB336_TAIL_GUARD]", utilities)
        self.assertTrue(
            any(
                "fail-closes while the HFB556 CPU-tail boundary is active unless HFB604 unsafe-tail classification is explicitly enabled"
                in note
                for note in policy_notes
            )
        )

    def test_hfb509_icoum4_rkak_cpu_arith_probe_is_opt_in(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB509_ICOUM4_RKAK_CPU_ARITH")
        }
        self.assertIn("HFBTHO_HFB509_ICOUM4_RKAK_CPU_ARITH", utilities)
        self.assertIn("hfb509_icoum4_rkak_cpu_arith_is_enabled", solver)
        self.assertIn("hfb509_icoum4_rkak_cpu_arith_local = small_icoum4_direct_rkak_metadata .And. &", solver)
        self.assertIn("Call gpu_build_rkak_device_column_cpu_arith", solver)
        self.assertIn("cpu_arith=", solver)
        self.assertIn("gpu_build_rkak_into_full_cpu_arith", bridge)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb511_broyden_serial_reductions_probe_is_gpu_resident(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS")
        }
        self.assertIn("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS", kernels)
        self.assertIn("k_broyden_serial_dot", kernels)
        self.assertIn("k_broyden_serial_beta_matrix", kernels)
        self.assertIn("k_broyden_serial_work_vector", kernels)
        self.assertIn("k_broyden_serial_beta_work_packet", kernels)
        self.assertIn("k_broyden_serial_beta_work_packet_parallel_dots", kernels)
        self.assertIn("k_broyden_serial_curvature_mix_decision_packet", kernels)
        self.assertIn("k_broyden_serial_normalize", kernels)
        self.assertIn("broyden_serial_beta_matrix_host(n, m, iter_used", kernels)
        self.assertIn("broyden_serial_work_vector_host(n, iter_used", kernels)
        self.assertIn("broyden_serial_beta_work_packet_host(n, m, iter_used", kernels)
        self.assertIn("broyden_serial_curvature_mix_deferred_packet_host(", kernels)
        self.assertIn("broyden_serial_normalize_device(n, d_df_col, d_dv_col)", kernels)
        self.assertIn("broyden_serial_dot_host(n, d_vout, d_curv_global", kernels)
        self.assertIn("hfb511.broyden_serial_norm", kernels)
        self.assertIn("hfb511.broyden_serial_beta_matrix", kernels)
        self.assertIn("hfb511.broyden_serial_work_vector", kernels)
        self.assertIn("hfb609.broyden_serial_beta_work_packet", kernels)
        self.assertIn("const size_t beta_count = (size_t)iter_used * (size_t)(iter_used + 1) / 2", kernels)
        self.assertIn("const size_t packet_count = beta_count + (size_t)iter_used", kernels)
        self.assertIn("hfb610.broyden_serial_si_mix_packet_deferred", kernels)
        self.assertIn("HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT", kernels)
        self.assertIn("HFBTHO_HFB608_BROYDEN_SERIAL_DEVICE_NORM", kernels)
        self.assertIn("HFBTHO_HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET", kernels)
        self.assertIn("HFBTHO_HFB610_BROYDEN_SERIAL_CURVATURE_DEFERRED_PACKET", kernels)
        self.assertIn("HFBTHO_HFB611_BROYDEN_SERIAL_PACKET_PARALLEL_DOTS", kernels)
        self.assertIn("read_wel_broyden_trace_env_bool_default", kernels)
        self.assertIn('"HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT", 0', kernels)
        self.assertIn('getenv("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS")', kernels)
        self.assertIn('read_wel_broyden_trace_env_true("HFBTHO_HFB529_BROYDEN_PARALLEL_REDUCTIONS")', kernels)
        self.assertNotIn("HFBTHO_HFB511_BROYDEN_SERIAL_REDUCTIONS\") &&\n           read_wel_broyden_debug_bridge_enabled", kernels)
        self.assertIn("production-or-runner-mode", policy_statuses)

        default_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB607_BROYDEN_CPU_ORDER_REDUCTIONS_DEFAULT")
        }
        self.assertIn("production-or-runner-mode", default_policy_statuses)

        device_norm_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB608_BROYDEN_SERIAL_DEVICE_NORM")
        }
        self.assertIn("production-or-runner-mode", device_norm_policy_statuses)

        beta_work_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB609_BROYDEN_SERIAL_BETA_WORK_PACKET")
        }
        self.assertIn("production-or-runner-mode", beta_work_policy_statuses)

        curvature_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB610_BROYDEN_SERIAL_CURVATURE_DEFERRED_PACKET")
        }
        self.assertIn("production-or-runner-mode", curvature_policy_statuses)

        parallel_dot_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB611_BROYDEN_SERIAL_PACKET_PARALLEL_DOTS")
        }
        self.assertIn("production-or-runner-mode", parallel_dot_policy_statuses)

    def test_hfb529_broyden_parallel_reductions_probe_is_gpu_resident(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB529_BROYDEN_PARALLEL_REDUCTIONS")
        }
        self.assertIn("HFBTHO_HFB529_BROYDEN_PARALLEL_REDUCTIONS", kernels)
        self.assertIn("k_broyden_parallel_dot", kernels)
        self.assertIn("k_broyden_parallel_beta_matrix", kernels)
        self.assertIn("k_broyden_parallel_work_vector", kernels)
        self.assertIn("broyden_parallel_beta_matrix_host(n, m, iter_used", kernels)
        self.assertIn("broyden_parallel_work_vector_host(n, iter_used", kernels)
        self.assertIn("broyden_parallel_dot_host(n, d_vout, d_curv_global", kernels)
        self.assertIn("hfb529.broyden_parallel_beta_matrix", kernels)
        self.assertIn("hfb529.broyden_parallel_work_vector", kernels)
        self.assertIn("hfb529.broyden_parallel_curvature", kernels)
        self.assertIn("used_parallel_beta_matrix || used_serial_beta_matrix", kernels)
        self.assertIn("used_parallel_work_vector) && (!used_serial_work_vector", kernels)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_gpu_broyden_history_resets_on_first_iteration_like_cpu(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("If(iter == 1) Then", solver)
        self.assertIn("If(Allocated(df)) Deallocate(curv,df,dv,beta,work,iwork,history_source_iter)", solver)
        self.assertIn("d_df_global == NULL || broyden_n_cached != n || broyden_m_cached != m || iter == 1", kernels)
        self.assertIn("cudaMemset(d_df_global, 0, (size_t)n * m * sizeof(double));", kernels)
        self.assertIn("cudaMemset(d_dv_global, 0, (size_t)n * m * sizeof(double));", kernels)
        self.assertIn("free(h_broyden_history_source_iter); h_broyden_history_source_iter = NULL;", kernels)

    def test_broyden_cpu_debug_bridges_use_audited_transfers(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn('"broyden.si_max_packet"', kernels)
        self.assertIn("k_broyden_residual_max_packet", kernels)
        self.assertIn("broyden_residual_max_packet_host(n, d_vout, &max_idx, &max_val, &max_abs)", kernels)
        self.assertIn("broyden_cublas_beta_matrix_device_result_host", kernels)
        self.assertIn("broyden_cublas_work_vector_device_result_host", kernels)
        self.assertIn("broyden_cublas_beta_work_device_result_host", kernels)
        self.assertIn("broyden_cublas_dot_device_result_host", kernels)
        self.assertIn("cublasSetPointerMode(cublasH, CUBLAS_POINTER_MODE_DEVICE)", kernels)
        self.assertIn("iter_used * (size_t)(iter_used + 1) / 2", kernels)
        self.assertIn("pair_offset += 1;", kernels)
        self.assertIn('"broyden.beta_dot_matrix"', kernels)
        self.assertIn('"broyden.work_dot_vector"', kernels)
        self.assertIn('"broyden.beta_work_dot_packet"', kernels)
        self.assertIn("allocate_broyden_dot_packet", kernels)
        self.assertIn("cudaHostAlloc((void**)&h_broyden_dot_packet", kernels)
        self.assertIn("release_broyden_dot_packet()", kernels)
        self.assertIn("broyden_si_host_packet_ready", kernels)
        self.assertIn("cudaHostAlloc((void**)&h_broyden_si_packet", kernels)
        self.assertIn("release_broyden_si_packet()", kernels)
        self.assertIn('"broyden.curvature_dot"', kernels)
        self.assertIn('"broyden.curvature_mix_decision"', kernels)
        self.assertIn("k_broyden_curvature_mix_decision", kernels)
        self.assertIn("k_broyden_curvature_mix_decision_packet", kernels)
        self.assertIn("#define BROYDEN_SI_MIX_PACKET_FIELDS 3", kernels)
        self.assertIn("packet[2] = (curvature[0] > -1.0) ? idx : -idx;", kernels)
        self.assertIn("int packet_idx = (int)(fabs(packet_idx_signed) + 0.5);", kernels)
        self.assertIn("curvature_host_required", kernels)
        self.assertIn("broyden_cublas_curvature_mix_decision_host", kernels)
        self.assertIn("broyden_cublas_curvature_mix_deferred_packet_host", kernels)
        self.assertIn('"broyden.si_mix_packet_deferred"', kernels)
        self.assertIn("if (curvature_mix_is_broyden)", kernels)
        self.assertIn("(!used_cublas_device_work_vector)) {\n        used_cublas_device_work_vector", kernels)
        self.assertIn("HFBTHO_HFB566_BROYDEN_FINAL_STREAM_SYNC", kernels)
        self.assertIn("hfb566_broyden_final_stream_sync_is_enabled", kernels)
        self.assertIn("broyden_final_sync(\"post_update\")", kernels)
        self.assertIn("cudaStreamSynchronize(0)", kernels)
        self.assertIn("cudaDeviceSynchronize()", kernels)
        self.assertIn("HFBTHO_HFB567_BROYDEN_DEFER_SI_PACKET", kernels)
        self.assertIn("hfb567_broyden_defer_si_packet_is_enabled", kernels)
        self.assertIn("hfb567_fortran_broyden_diagnostic_env_is_active", kernels)
        diagnostic_env = kernels.split("static int hfb567_fortran_broyden_diagnostic_env_is_active()", 1)[
            1
        ].split("static void broyden_final_sync", 1)[0]
        self.assertNotIn("HFBTHO_GOGNY_FIXED_POINT_TRANSACTION_TRACE", diagnostic_env)
        self.assertIn("HFBTHO_HFB574_BROYDEN_FINAL_SYNC", kernels)
        self.assertIn("hfb574_broyden_final_sync_is_enabled", kernels)
        self.assertIn("hfb574_broyden_final_sync_enabled = 0;", kernels)
        self.assertIn("if (!hfb574_broyden_final_sync_is_enabled())", kernels)
        self.assertIn("cudaPeekAtLastError()", kernels)
        self.assertIn("HFBTHO_HFB575_BROYDEN_FUSED_CURV", kernels)
        self.assertIn("hfb575_broyden_fused_curv_is_enabled", kernels)
        self.assertIn("hfb575_broyden_fused_curv_enabled = 1;", kernels)
        self.assertIn("k_broyden_apply_curvature_history", kernels)
        self.assertIn("BroydenGammaPacket", kernels)
        self.assertIn("k_broyden_apply_curvature_history_host_gamma", kernels)
        self.assertNotIn('"broyden.gamma_vector"', kernels)
        self.assertIn("HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA", kernels)
        self.assertIn("hfb691_broyden_device_gamma_is_enabled", kernels)
        self.assertIn("hfb691_broyden_device_gamma_enabled = 0;", kernels)
        self.assertIn("hfb691_broyden_device_gamma_env_override", kernels)
        self.assertIn("hfb691_broyden_device_gamma_context_enabled", kernels)
        self.assertIn("void gpu_broyden_device_gamma_context(int active)", kernels)
        self.assertIn("return hfb691_broyden_device_gamma_context_enabled;", kernels)
        self.assertIn("BROYDEN_DEVICE_GAMMA_MAX_M", kernels)
        self.assertIn("k_broyden_solve_gamma_cholesky", kernels)
        self.assertIn("broyden_cublas_beta_work_gamma_device", kernels)
        self.assertIn("used_device_gamma", kernels)
        self.assertIn("!hfb511_serial_reductions", kernels)
        self.assertIn("!hfb529_parallel_reductions", kernels)
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Subroutine gpu_broyden_device_gamma_context(active)", bridge)
        self.assertIn("large_nocoul_broyden_device_gamma_active = finite_range .And. (.Not. switch_on_temperature)", solver)
        self.assertIn("gamdel_large_hfbdiag_enabled_local .And. gogny_gpu_broyden_is_enabled() .And. &", solver)
        self.assertIn("(n00 > 12) .And. (Trim(skyrme) == 'D1S') .And. (icou == 0) .And.", solver)
        self.assertIn("icou2_broyden_device_gamma_active = finite_range .And. (.Not. switch_on_temperature)", solver)
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (icou == 2) .And.", solver)
        self.assertIn("hfb286_icou2_expect_scalar_takeover_is_enabled() .And. &", solver)
        self.assertIn("hfb288_icou2_field_takeover_is_enabled() .And. hfb289_icou2_coulomb_cache_is_enabled() .And. &", solver)
        self.assertIn("hfb300_icou2_final_expect_is_enabled()", solver)
        self.assertIn(
            "large_nocoul_broyden_device_gamma_active .Or. icou2_broyden_device_gamma_active",
            solver,
        )
        self.assertIn("Call gpu_broyden_device_gamma_context(Merge(1_C_Int, 0_C_Int, thermal_broyden_device_gamma_active))", solver)
        self.assertIn("Call gpu_broyden_device_gamma_context(0_C_Int)", solver)
        hfb691_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB691_BROYDEN_DEVICE_GAMMA")
        }
        self.assertIn("promoted-guarded-d1s-limited", hfb691_statuses)
        self.assertIn("residual_max_pair_required", kernels)
        self.assertIn("int fetch_brin_pair", kernels)
        self.assertIn("if (fetch_brin_pair)", kernels)
        self.assertIn("broyden_residual_max_packet_launch", kernels)
        self.assertIn("broyden_residual_max_packet_fetch", kernels)
        self.assertIn('"broyden.si_max_packet_deferred"', kernels)
        self.assertIn("si_packet_pending = 0;", kernels)
        beta_work_packet = kernels.split(
            "static int broyden_cublas_beta_work_device_result_host", 1
        )[1].split("static int broyden_cublas_dot_device_result_host", 1)[0]
        self.assertNotIn("cudaMemset", beta_work_packet)
        broyden_update = kernels.split("void gpu_broyden_update", 1)[1].split(
            "// Cleanup function for Broyden history", 1
        )[0]
        self.assertNotIn("cudaDeviceSynchronize();", broyden_update)
        self.assertIn("broyden_final_sync(\"linear_m_le_zero\")", broyden_update)
        self.assertIn("broyden_final_sync(\"linear_iter_zero\")", broyden_update)
        self.assertIn("broyden_final_sync(\"post_update\")", broyden_update)
        self.assertIn("use_fused_curv_history", broyden_update)
        self.assertIn("!hfb383_history_point_trace", broyden_update)
        self.assertIn("!hfb384_history_lineage_trace", broyden_update)
        self.assertIn("!hfb385_gamma_trace", broyden_update)
        self.assertIn("residual_max_host_required", broyden_update)
        self.assertIn("defer_si_packet", broyden_update)
        self.assertIn("broyden_residual_max_packet_launch(n, d_vout)", broyden_update)
        self.assertIn("broyden_publish_residual_max_host", broyden_update)
        self.assertIn('"broyden.cpu_numerics.vout"', kernels)
        self.assertIn('"broyden.cpu_numerics.vin"', kernels)
        self.assertIn('"broyden.cpu_numerics.vin_post"', kernels)
        self.assertIn('"broyden.cpu_norm.df"', kernels)
        self.assertIn('"broyden.cpu_norm.dv"', kernels)
        self.assertIn('"broyden.cpu_norm.df_scaled"', kernels)
        self.assertIn('"broyden.cpu_norm.dv_scaled"', kernels)
        self.assertIn("static int ensure_broyden_factor_workspace(int m)", kernels)
        self.assertIn("static void release_broyden_factor_workspace()", kernels)
        cpu_numerics = kernels.split("static int gpu_broyden_update_cpu_numerics", 1)[1].split(
            "void gpu_broyden_update", 1
        )[0]
        self.assertNotIn("cudaMemcpy(", cpu_numerics)
        broyden_update = kernels.split("void gpu_broyden_update", 1)[1].split(
            "// Cleanup function for Broyden history", 1
        )[0]
        self.assertNotIn("cublasIdamax", broyden_update)
        self.assertIn("release_broyden_factor_workspace();", broyden_update)
        dsytrf_branch = broyden_update.split("if (use_dsytrf) {", 1)[1].split(
            "    } else {", 1
        )[0]
        self.assertIn("ensure_broyden_factor_workspace(m)", dsytrf_branch)
        self.assertNotIn("malloc(", dsytrf_branch)
        self.assertNotIn("free(", dsytrf_branch)

    def test_hfb513_qp_rkak_trace_is_audit_telemetry(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB513_QP_RKAK_TRACE")
        }
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("HFBTHO_HFB513_QP_RKAK_TRACE", utilities)
        self.assertIn("HFBTHO_HFB513_QP_RKAK_TRACE_START", utilities)
        self.assertIn("HFBTHO_HFB513_QP_RKAK_TRACE_END", utilities)
        self.assertIn("hfb513_qp_rkak_trace_in_range", hfbdiag)
        self.assertIn("gpu_matrix_global_stats_d2h", hfbdiag)
        self.assertIn("[HFB513_QP_RKAK_TRACE]", hfbdiag)
        self.assertIn("[HFB513_QP_RKAK_TRACE_RK]", hfbdiag)
        self.assertIn("audit-telemetry", policy_statuses)

    def test_hfb616_rkak_sync_trace_is_audit_telemetry(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB616_RKAK_SYNC_TRACE")
        }
        iteration = solver.split("Subroutine iter(lpr,history)", 1)[1].split("End Subroutine iter", 1)[0]
        self.assertIn("HFBTHO_HFB616_RKAK_SYNC_TRACE", utilities)
        self.assertIn("HFBTHO_HFB616_RKAK_SYNC_TRACE_START", utilities)
        self.assertIn("HFBTHO_HFB616_RKAK_SYNC_TRACE_END", utilities)
        self.assertIn("hfb616_rkak_sync_trace_in_range", iteration)
        self.assertIn("gpu_matrix_global_stats_d2h", iteration)
        self.assertIn("[HFB616_RKAK_SYNC_TRACE]", iteration)
        self.assertIn("[HFB616_RKAK_SYNC_TRACE_RK]", iteration)
        self.assertIn("[HFB616_RKAK_SYNC_TRACE_AK]", iteration)
        self.assertIn("audit-telemetry", policy_statuses)

    def test_hfb501_icou2_final_packet_reuses_guarded_device_chain(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("small_final_icou2_device_chain = (icou == 2) .And. (.Not. coulomb_gaussian) .And. &", hfbdiag)
        self.assertIn("hfb286_icou2_expect_scalar_takeover_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb288_icou2_field_takeover_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb289_icou2_coulomb_cache_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb290_icou2_zero_hartree_cache_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb291_icou2_device_coulomb_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb294_icou2_gpu_vc_takeover_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb298_icou2_bootstrap_device_coulomb_is_enabled() .And. &", hfbdiag)
        self.assertIn("hfb300_icou2_final_expect_is_enabled()", hfbdiag)
        self.assertIn("(Abs(ept(it)) >= 0.0001_pr)", hfbdiag)
        self.assertIn("small_final_icou2_packet_chain = small_final_icou2_device_chain", hfbdiag)
        self.assertIn("small_final_icou2_metadata_chain = &\n\t\t\t            small_final_icou2_device_chain .Or. small_final_icou2_vanishing_device_chain", hfbdiag)
        self.assertIn("small_final_icoum4_device_chain .Or. &", hfbdiag)
        self.assertIn("small_final_icou2_packet_chain .Or. &", hfbdiag)
        self.assertIn("small_final_icoum5_compact_ak_packet_chain) .And. &", hfbdiag)
        self.assertIn("small_final_canonical_packet_bulk = (small_final_canonical_qp_columns .And. (.Not. norm_to_improve) .And. &", hfbdiag)
        self.assertIn("small_final_canonical_packet_bulk = (small_final_canonical_compact_ak_packet_chain .Or. &", hfbdiag)

    def test_hfb502_icou2_weak_pairing_uses_vanishing_packet(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = fortran_procedure(solver, "hfbdiag")
        self.assertIn("small_final_icou2_vanishing_device_chain = (icou == 2) .And. (.Not. coulomb_gaussian) .And. &", hfbdiag)
        self.assertIn("(Abs(ept(it)) < 0.0001_pr)", hfbdiag)
        self.assertIn("small_final_canonical_vanishing_packet_chain = small_final_canonical_qp_columns .And. &", hfbdiag)
        self.assertIn("(nd > 0) .And. finite_range .And. gogny_small_final_force_ok .And. &", hfbdiag)
        self.assertNotIn("(nd >= 3) .And. finite_range .And. (Trim(skyrme) == 'D1S') .And. &\n\t\t\t                  small_final_icou2_vanishing_device_chain", hfbdiag)
        self.assertIn("small_final_icou2_vanishing_device_chain .And. &", hfbdiag)
        self.assertIn("small_final_icou2_metadata_chain = &\n\t\t\t            small_final_icou2_device_chain .Or. small_final_icou2_vanishing_device_chain", hfbdiag)
        self.assertIn("small_final_canonical_vanishing_packet_chain) .And. &", hfbdiag)
        self.assertIn("(.Not. small_final_canonical_vanishing_packet_chain) .And. &", hfbdiag)
        self.assertIn("If(nd > 0) Then", hfbdiag)
        self.assertIn("Else If(small_final_canonical_vanishing_packet_chain) Then", hfbdiag)
        self.assertIn("Else If((nd >= 3) .Or. hfb747_force_family_final_packet_active .Or. &", hfbdiag)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain) Then", hfbdiag)
        self.assertIn("small_final_canonical_packet_bulk_size = small_final_canonical_packet_bulk_size + 6*nd", hfbdiag)
        self.assertIn("If(small_final_canonical_vanishing_packet_chain) final_canonical_packet_mode = 5", hfbdiag)
        self.assertIn("small_final_canonical_packet_entry_size = 6*nd", hfbdiag)
        self.assertIn("packet_vanishing_vx=allevvk(ib)%arr(1:nd)", hfbdiag)
        self.assertIn("packet_vanishing_ovmax=allhfb(ib)%arr(1:nd,1)", hfbdiag)

    def test_densit_zeroes_density_family_with_one_launch(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Subroutine gpu_zero_densities", bridge)
        self.assertIn("__global__ void k_zero_density_family", kernels)
        self.assertIn("void gpu_zero_densities", kernels)
        self.assertIn("gpu_zero_densities_checked(c_nghl", densit)
        self.assertNotIn("Call gpu_zero_matrix(c_nghl, 2, d_ro_persist)", densit)
        self.assertNotIn("Call gpu_zero_matrix(c_nghl, 2, d_sfir_persist)", densit)

    def test_gogny_field_outputs_zero_with_one_launch(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        zero_body = gogny.split("! 2. Zero Output Arrays on GPU", 1)[1].split(
            "! [FIX] Zero Zrho Workspace", 1
        )[0]
        self.assertIn("Subroutine gpu_zero_gogny_fields", bridge)
        self.assertIn("__global__ void k_zero_gogny_fields", kernels)
        self.assertIn("void gpu_zero_gogny_fields", kernels)
        self.assertIn(
            "gpu_zero_gogny_fields_checked(n_rows * n_cols, zrho_sz, Main_State%d_work_zrho",
            zero_body,
        )
        self.assertNotIn("Call gpu_zero_matrix(n_rows, n_cols, d_gamma_g_dir)", zero_body)
        self.assertNotIn("Call gpu_zero_integers(n_rows * n_cols, d_exc_count)", zero_body)
        self.assertNotIn("Call gpu_zero_matrix(zrho_sz", zero_body)

    def test_local_pack_direct_writes_without_production_prezero(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        pack = (CODE / "hfbtho_gpu_pack_skyrme.cu").read_text(encoding="utf-8", errors="ignore")
        production_pack = "gpu_launch_pack_skyrme owns every local packed lane directly" + solver.split(
            "gpu_launch_pack_skyrme owns every local packed lane directly", 1
        )[1].split(
            "If(hfb314_timing_profile_is_enabled()) Then", 1
        )[0]
        self.assertIn("gpu_launch_pack_skyrme owns every local packed lane directly", production_pack)
        self.assertIn("pack_launch_status = gpu_launch_pack_skyrme_checked", production_pack)
        self.assertIn("If(pack_launch_status /= 1_C_Int) Goto 7767", production_pack)
        self.assertNotIn("Call gpu_zero_matrix(c_brout_size", production_pack)
        self.assertNotIn("atomicAdd(&d_brout", pack)
        self.assertIn("d_brout[i0] = sum_i0;", pack)
        self.assertIn("if (i3 >= brout_size) return;", pack)

    def test_local_pack_gpu_includes_lipkin_nogami_ph_term(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        pack = (CODE / "hfbtho_gpu_pack_skyrme.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        production_pack = "gpu_launch_pack_skyrme owns every local packed lane directly" + solver.split(
            "gpu_launch_pack_skyrme owns every local packed lane directly", 1
        )[1].split(
            "If(hfb314_timing_profile_is_enabled()) Then", 1
        )[0]
        launch_signature = pack.split("void gpu_launch_pack_skyrme(", 1)[1].split(") {", 1)[0]
        launch_call = pack.split("k_pack_skyrme<<<blocks, threads>>>(", 1)[1].split(");", 1)[0]
        self.assertIn("int parity_flag, int kindhfb, int rk_stride, double ala2n, double ala2p", pack)
        self.assertIn("int laplus = (parity_flag != 0) ? (ib + 1) / 2 : ib;", pack)
        self.assertIn("if (kindhfb < 0 && d_rk != nullptr && rk_stride > 0)", pack)
        self.assertIn("int n12_idx = (N1 - 1) + (N2 - 1) * nd;", pack)
        self.assertIn("long long rk_n = n12_idx + (ib - 1) * (long long)rk_stride;", pack)
        self.assertIn("long long rk_p = n12_idx + (ib + nbx - 1) * (long long)rk_stride;", pack)
        self.assertIn("sum_i0 += 2.0 * (ala2n * d_rk[rk_n] + diag_n);", pack)
        self.assertIn("sum_i1 += 2.0 * (ala2p * d_rk[rk_p] + diag_p);", pack)
        self.assertIn("parity_flag, kindhfb, rk_stride, ala2n, ala2p", launch_call)
        self.assertIn("int* d_id, int* d_ia, int* d_ns, int* d_allibro, double* d_y,\n        int parity_flag", launch_signature)
        self.assertIn("parity_flag, kindhfb, rk_stride, ala2n, ala2p", bridge)
        self.assertIn("c_parity_flag, c_kindhfb, c_rk_stride, c_ala2n, c_ala2p", production_pack)
        self.assertIn("c_parity_flag = Merge(1_C_Int, 0_C_Int, Parity)", solver)
        self.assertIn("Main_State%d_rk, Main_State%d_brout", production_pack)

    def test_gamdel_cpu_prefinite_seed_uploads_only_packed_hfb_lanes(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        prefinite = solver.split(
            "If(used_cpu_pack_fallback .And. finite_range", 1
        )[1].split("Call system_clock(t1", 1)[0]
        self.assertIn("gpu_copy_matrix_h2d_checked", prefinite)
        self.assertIn("Int(nhhdim4, C_Int), 1_C_Int, brout, replacement_brout", prefinite)
        self.assertIn("gpu_default_stream_synchronize_checked", prefinite)
        self.assertIn("Main_State%d_brout = replacement_brout", prefinite)
        self.assertIn("Int(nhhdim4, i8) * 8_i8", solver.split("gamdel.brout_cpu_prefinite", 1)[1].split("End Block", 1)[0])
        self.assertNotIn("gpu_copy_matrix_h2d(Int(Size(brout), C_Int), 1_C_Int, brout, Main_State%d_brout)", prefinite)

    def test_densit_normalizes_isospins_with_one_launch(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Subroutine gpu_normalize_density_pair", bridge)
        self.assertIn("__global__ void k_normalize_density_pair", kernels)
        self.assertIn("void gpu_normalize_density_pair", kernels)
        self.assertIn("gpu_normalize_density_pair_checked", densit)
        self.assertIn("trace_norm_piu(1), trace_norm_piu(2)", densit)
        self.assertNotIn("Call gpu_normalize_density(d_ro_persist", densit)

    def test_densit_raw_launch_does_not_force_device_sync(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        launch = kernels.split("int gpu_launch_densit_checked(", 1)[1].split(
            "void gpu_launch_densit(", 1
        )[0]
        self.assertIn("k_densit<<<blocks, threads, shared_mem>>>", launch)
        self.assertIn("cudaGetLastError()", launch)
        self.assertNotIn("cudaDeviceSynchronize()", launch)

    def test_densit_pair_launch_fuses_neutron_proton_accumulation(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        pair_launch = kernels.split("int gpu_launch_densit_pair_checked(", 1)[1].split(
            "void gpu_launch_densit_pair(", 1
        )[0]
        self.assertIn("Subroutine gpu_launch_densit_pair", bridge)
        self.assertIn("__global__ void k_densit_pair", kernels)
        self.assertIn("dim3 blocks(nghl, nb, 2)", pair_launch)
        self.assertIn("densit_pair_launch = npr_INI(1) > 0 .And. npr_INI(2) > 0", densit)
        self.assertIn("If(.Not. densit_pair_launch) Then", densit)
        self.assertIn("gpu_launch_densit_pair_checked", densit)
        self.assertNotIn("cudaDeviceSynchronize()", pair_launch)

    def test_c_cuda_transfer_audit_updates_iteration_counters(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn('Bind(C, Name="gpu_transfer_audit_record_c")', utilities)
        self.assertIn("gpu_transfer_iter_h2d_bytes = gpu_transfer_iter_h2d_bytes + audit_bytes", utilities)
        self.assertIn("gpu_transfer_iter_d2h_bytes = gpu_transfer_iter_d2h_bytes + audit_bytes", utilities)
        self.assertIn('extern "C" void gpu_transfer_audit_record_labeled_c', kernels)
        self.assertIn("gpu_transfer_audit_record_labeled_c(", kernels)
        self.assertIn("gpu_transfer_audit_record_error_labeled_c(", kernels)
        self.assertIn('strcmp(direction, "H2D") == 0', kernels)
        self.assertIn('extern "C" void gpu_transfer_audit_record_labeled_c', reductions)
        self.assertIn("gpu_transfer_audit_record_labeled_c(", reductions)

    def test_qp_structure_metadata_reuses_identical_isospin_structure_on_device(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Function gpu_copy_integers_d2d", bridge)
        self.assertIn("int gpu_copy_integers_d2d", kernels)
        self.assertIn("qp_structure_cache_owner", state)
        self.assertIn("gpu_state_qp_structure_cache_matches", state)
        self.assertIn("gpu_state_store_qp_structure_cache", state)
        self.assertIn("keep_structure .And. qp_structure_ready(other_it)", state)
        self.assertIn("struct_d2d_status = gpu_copy_integers_d2d(c_nstruct", state)
        self.assertIn("struct_d2d_status = gpu_copy_integers_d2d(c_nqp", state)

    def test_thermal_rkak_device_build_is_default_enabled_but_overridable(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        init_body = utilities.split("Subroutine init_thermal_rkak_device_build()", 1)[1].split(
            "End Subroutine init_thermal_rkak_device_build", 1
        )[0]
        self.assertIn("thermal_rkak_device_build_enabled = .True.", init_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_THERMAL_RKAK_DEVICE_BUILD', thermal_rkak_device_build_enabled)",
            init_body,
        )

    def test_thermal_hfbdiag_gpu_is_default_enabled_but_guarded(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        init_body = utilities.split("Subroutine init_thermal_hfbdiag_gpu()", 1)[1].split(
            "End Subroutine init_thermal_hfbdiag_gpu", 1
        )[0]
        self.assertIn("thermal_hfbdiag_gpu_enabled = .True.", init_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_THERMAL_HFBDIAG_GPU', thermal_hfbdiag_gpu_enabled)",
            init_body,
        )
        self.assertIn("thermal_hfbdiag_gpu_active = switch_on_temperature .And. thermal_hfbdiag_gpu_is_enabled()", solver)
        self.assertIn(
            "large_nocoul_broyden_device_gamma_active .Or. icou2_broyden_device_gamma_active",
            solver,
        )
        self.assertIn("(Trim(skyrme) == 'D1S') .And. (icou == 0) .And. (.Not. coulomb_gaussian)", solver)
        ft_body = utilities.split("Subroutine init_thermal_device_ft()", 1)[1].split(
            "End Subroutine init_thermal_device_ft", 1
        )[0]
        self.assertIn("thermal_device_ft_enabled = .True.", ft_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_FT', thermal_device_ft_enabled)",
            ft_body,
        )
        self.assertIn("thermal_device_ft_is_enabled()", solver)
        self.assertIn("gpu_compute_thermal_ft_from_metadata", solver)
        alambda_body = utilities.split("Subroutine init_thermal_device_alambda()", 1)[1].split(
            "End Subroutine init_thermal_device_alambda", 1
        )[0]
        self.assertIn("thermal_device_alambda_enabled = .True.", alambda_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_ALAMBDA', thermal_device_alambda_enabled)",
            alambda_body,
        )
        self.assertIn("thermal_device_alambda_is_enabled()", solver)
        self.assertIn("thermal_device_alambda_active = switch_on_temperature .And. thermal_device_alambda_is_enabled()", solver)
        self.assertIn("finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("Call gpu_qp_static_thermal_metadata", solver)
        self.assertIn("Call ALambda_gpu_thermal", solver)
        self.assertIn("Subroutine gpu_qp_static_thermal_metadata", (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("k_qp_alambda_thermal_reduction_cpu_order", (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("preserve_scalar_metadata=((gpu_scalar_metadata_enabled .Or. thermal_device_alambda_active .Or. &", solver)
        ft_trace_body = utilities.split("Subroutine init_thermal_device_ft_trace()", 1)[1].split(
            "End Subroutine init_thermal_device_ft_trace", 1
        )[0]
        self.assertIn("thermal_device_ft_trace_enabled = .False.", ft_trace_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_THERMAL_DEVICE_FT_TRACE', thermal_device_ft_trace_enabled)",
            ft_trace_body,
        )
        self.assertIn("thermal_device_ft_trace_is_enabled()", solver)
        self.assertIn("HFB431_THERMAL_DEVICE_FT_TRACE", solver)
        self.assertIn("Subroutine ALambda(al,it,kl,al_fT_out)", solver)
        self.assertIn("If(Present(al_fT_out)) al_fT_out = al", solver)
        self.assertIn("thermal_device_ft_lambda", solver)
        self.assertIn("Real(thermal_device_ft_lambda, C_Double)", solver)
        self.assertIn("((.Not. switch_on_temperature) .Or. thermal_hfbdiag_gpu_active)", solver)
        self.assertIn("thermal_metadata_only_block = thermal_hfbdiag_gpu_active .And. thermal_rkak_device_build_enabled_local", solver)
        self.assertIn("((.Not. switch_on_temperature) .Or. thermal_metadata_only_block)", solver)
        self.assertIn("thermal_hfbdiag_densit_gpu_active = basis == 1 .And. switch_on_temperature", solver)
        self.assertIn("thermal_gogny_gpu_field_active = (n00 <= 12) .And. finite_range .And. switch_on_temperature", solver)
        self.assertIn("thermal_gogny_device_residency_active = finite_range .And. switch_on_temperature", solver)
        self.assertIn("iter_thermal_broyden_device_owner = field_device_owner .And. switch_on_temperature", solver)
        self.assertIn("iter_thermal_broyden_device_owner .Or. &", solver)
        self.assertIn("thermal_hfbdiag_densit_gpu_active .And. &", solver)
        self.assertIn("((.Not. switch_on_temperature) .Or. thermal_gogny_device_residency_active)", solver)
        self.assertIn("seed_pack_geometry_thermal_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == 0)", solver)
        self.assertIn("seed_pack_geometry_small_nocoul_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == 0)", solver)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", solver)
        self.assertIn("seed_ws_icoum4_hfb336_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == -4)", solver)
        self.assertIn("hfb336_coulgauss_icoum4_resident_is_enabled() .And. (.Not. switch_on_temperature)", solver)
        self.assertIn("seed_ws_icoum4_on_device = seed_ws_icoum4_hfb336_on_device .Or. seed_ws_icoum4_hfb856_on_device", solver)
        self.assertIn("seed_pack_geometry_icoum4_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == -4)", solver)
        self.assertIn("seed_pack_geometry_icoum5_on_device = finite_range .And. Trim(skyrme) == 'D1S' .And. (icou == -5)", solver)
        self.assertIn("(.Not. switch_on_temperature) .And. (.Not. wel_file_read_attempted)", solver)
        self.assertIn("seed_ws_force_family_on_device = finite_range .And. &", solver)
        self.assertIn("hfb755_force_family_builtin_source_default_is_enabled() .And. &", solver)
        self.assertIn("seed_pack_geometry_ho_on_device = seed_ws_fields_on_device .Or. seed_pack_geometry_thermal_on_device .Or. &", solver)
        self.assertIn("seed_pack_geometry_icoum4_on_device .Or. seed_pack_geometry_icoum5_on_device .Or. &", solver)
        self.assertIn("seed_pack_geometry_small_nocoul_on_device", solver)
        self.assertIn("seed_ws_thermal_on_device = seed_pack_geometry_thermal_on_device", solver)
        self.assertIn("seed_ws_small_nocoul_on_device = .False.", solver)
        self.assertIn("tail-only field-owner probe", solver)
        self.assertIn("(icou == -4 .Or. icou == -5)", solver)
        self.assertIn("(icou == -4 .Or. icou == -5) .And. &", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_no_tau)", solver)
        self.assertIn("hfb472_small_nocoul_expect_ro_mirror_is_enabled() .And. &", solver)
        self.assertIn("hfb471_small_nocoul_field_takeover_is_enabled() .And. &", solver)
        self.assertIn("hfb473_small_nocoul_expect_mirror_none_is_enabled()", solver)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB475_SMALL_NOCOUL_NO_MIXING_D2D")}
        self.assertIn("rejected-no-go", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB476_SMALL_NOCOUL_FINAL_EXPECT")}
        self.assertIn("validation-opt-in", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB472_SMALL_NOCOUL_EXPECT_RO_MIRROR")}
        self.assertIn("rejected-no-go", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB473_SMALL_NOCOUL_EXPECT_MIRROR_NONE")}
        self.assertIn("rejected-no-go", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET")}
        self.assertIn("validation-opt-in", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB478_J_FROM_RKAK")}
        self.assertIn("validation-opt-in", statuses)
        self.assertIn("small_nocoul_final_expect_active = basis == 1 .And. (n00 <= 12) .And. lpr", solver)
        self.assertIn("hfb476_small_nocoul_final_expect_is_enabled() .And. &", solver)
        self.assertIn("small_nocoul_expect_mirror_none_active = small_nocoul_expect_mirror_none_active .Or. small_nocoul_final_expect_active", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_none)", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_ro_only)", solver)
        self.assertIn("densit_host_mirror_d1s_local", solver)
        self.assertIn("densit_host_mirror_d1s_local_no_tau", solver)
        self.assertIn("coulg_d1s_local_density_mirror_active = basis == 1 .And. (n00 <= 12) .And. &", solver)
        self.assertNotIn("coulg_d1s_local_density_mirror_active = basis == 1 .And. (n00 <= 12) .And. (.Not. lpr)", solver)
        self.assertIn("coulg_full_device_density_active = coulg_d1s_local_density_mirror_active .And. &", solver)
        self.assertIn("coulg_expect_takeover_active .And. hfb312_coulgauss_field_is_enabled() .And. &", solver)
        self.assertIn("Else If(coulg_full_device_density_active) Then", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local)", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_no_tau)", solver)
        self.assertIn("coulg_d1s_no_tau_kinetic_active = coulg_d1s_local_density_mirror_active", solver)
        self.assertNotIn("coulg_d1s_no_tau_kinetic_active = coulg_d1s_local_density_mirror_active .And. (.Not. lpr)", solver)
        self.assertIn("EKIN_N = expect_basic_gpu(9)", solver)
        self.assertIn("EKIN_P = expect_basic_gpu(10)", solver)
        self.assertIn("seed_ws_thermal_on_device .Or. seed_ws_small_nocoul_on_device .Or. seed_ws_icoum4_on_device .Or. &", solver)
        self.assertIn("seed_ws_force_family_on_device", solver)
        self.assertIn(
            "If(gpu_runtime_policy_allows_gpu() .And. seed_pack_geometry_ho_on_device) Then",
            solver,
        )
        self.assertIn("If(seed_ws_fields_on_device) Then", solver)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_THERMAL_HFBDIAG_GPU")}
        self.assertIn("promoted-thermal-d1s-limited", statuses)
        trace_statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_THERMAL_DEVICE_FT_TRACE")}
        self.assertIn("audit-telemetry", trace_statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_THERMAL_DEVICE_FT")}
        self.assertIn("promoted-thermal-d1s-limited", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_THERMAL_DEVICE_ALAMBDA")}
        self.assertIn("promoted-thermal-d1s-limited", statuses)
        packet_body = utilities.split("Subroutine init_hfb680_thermal_final_packet()", 1)[1].split(
            "End Subroutine init_hfb680_thermal_final_packet", 1
        )[0]
        self.assertIn("hfb680_thermal_final_packet_enabled = .True.", packet_body)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB680_THERMAL_FINAL_PACKET',",
            packet_body,
        )
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB680_THERMAL_FINAL_PACKET")}
        self.assertIn("promoted-thermal-d1s-limited", statuses)
        metadata_body = solver.split(
            "thermal_final_canonical_metadata_only = thermal_final_canonical_qp_columns", 1
        )[1].split("thermal_final_canonical_scalar_metadata_pass", 1)[0]
        self.assertIn("norm_to_improve", metadata_body)
        self.assertIn("switch_on_temperature", metadata_body)
        self.assertIn("finite_range .And. (Trim(skyrme) == 'D1S')", metadata_body)
        self.assertNotIn("Abs(ept(it)) >= 0.0001_pr", metadata_body)
        compact_assignments = solver.split(
            "thermal_final_canonical_compact_ak_packet_chain = thermal_final_canonical_qp_columns"
        )[1:]
        self.assertGreaterEqual(len(compact_assignments), 2)
        prealloc_compact_body = compact_assignments[0].split("small_final_canonical_packet_bulk", 1)[0]
        self.assertIn("(.Not. norm_to_improve)", prealloc_compact_body)
        self.assertIn("(Abs(ept(it)) >= 0.0001_pr)", prealloc_compact_body)
        self.assertNotIn("(nd >= 3)", prealloc_compact_body)
        for compact_body in compact_assignments[1:]:
            guarded_compact_body = compact_body.split("small_final_canonical_vanishing_packet_chain", 1)[0]
            self.assertIn("(.Not. norm_to_improve)", guarded_compact_body)
            self.assertIn("(nd >= 3)", guarded_compact_body)
            self.assertIn("(Abs(ept(it)) >= 0.0001_pr)", guarded_compact_body)
        full_packet_assignments = solver.split(
            "thermal_final_canonical_full_ak_packet_chain = thermal_final_canonical_qp_columns"
        )[1:]
        self.assertGreaterEqual(len(full_packet_assignments), 2)
        for full_packet_body in full_packet_assignments[1:]:
            guarded_full_body = full_packet_body.split("thermal_final_qp_vu_eval_bulk", 1)[0]
            self.assertIn("(.Not. norm_to_improve)", guarded_full_body)
            self.assertIn("nd > 0", guarded_full_body)
            self.assertIn("(Abs(ept(it)) < 0.0001_pr)", guarded_full_body)
            self.assertIn("(nd < 3 .And. (Abs(ept(it)) >= 0.0001_pr))", guarded_full_body)
        self.assertIn("packet_paired_orbitals=Reshape(small_final_packet_bulk", solver)
        self.assertIn("thermal_final_canonical_full_noak_packet_chain = thermal_final_canonical_full_ak_packet_chain", solver)
        self.assertIn("(.Not. thermal_final_canonical_full_noak_packet_chain)", solver)
        tiny_full_assignments = solver.split(
            "small_final_canonical_tiny_full_packet_chain = small_final_canonical_qp_columns"
        )[1:]
        self.assertGreaterEqual(len(tiny_full_assignments), 2)
        for tiny_body in tiny_full_assignments[1:]:
            guarded_tiny_body = tiny_body.split("thermal_final_qp_vu_eval_bulk", 1)[0]
            self.assertIn("(.Not. switch_on_temperature)", guarded_tiny_body)
            self.assertIn("(nd < 3)", guarded_tiny_body)
            self.assertIn("small_final_icoum4_final_packet_default_chain", guarded_tiny_body)
            self.assertIn("small_final_icou2_packet_chain", guarded_tiny_body)
            self.assertIn("small_final_nocoul_min_packet_default_chain", guarded_tiny_body)
            self.assertNotIn("small_final_icoum4_min_packet_default_chain", guarded_tiny_body)
            self.assertTrue(
                "C_Associated(d_small_final_packet_bulk)" in guarded_tiny_body
                or "small_final_canonical_packet_bulk_ready" in guarded_tiny_body
            )
        self.assertIn("If(small_final_canonical_tiny_full_packet_chain) final_canonical_packet_mode = 11", solver)
        self.assertIn("small_final_canonical_tiny_full_packet_chain) Then", solver)
        self.assertIn("((nd >= 3) .Or. small_final_canonical_tiny_full_packet_chain .Or. &", solver)
        weakpair_bulk_body = solver.split(
            "thermal_final_qp_vu_eval_bulk = small_final_icoum5_qp_vu_eval_bulk .Or. &", 1
        )[1].split("small_final_canonical_vanishing_packet_chain", 1)[0]
        self.assertIn("thermal_final_canonical_qp_columns", weakpair_bulk_body)
        self.assertIn("(.Not. norm_to_improve)", weakpair_bulk_body)
        self.assertIn("(Abs(ept(it)) < 0.0001_pr)", weakpair_bulk_body)
        self.assertIn("hfb680_thermal_final_packet_is_enabled()", weakpair_bulk_body)
        self.assertNotIn("thermal_final_canonical_compact_ak_packet_chain", weakpair_bulk_body)

    def test_promoted_icou2_takeovers_are_default_enabled_and_guarded(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        default_on = {
            "hfb286_icou2_expect_scalar_takeover": "HFBTHO_HFB286_ICOUP2_EXPECT_SCALAR_TAKEOVER",
            "hfb288_icou2_field_takeover": "HFBTHO_HFB288_ICOUP2_FIELD_TAKEOVER",
            "hfb288_icou2_ro_mirror": "HFBTHO_HFB288_ICOUP2_RO_MIRROR",
            "hfb289_icou2_coulomb_cache": "HFBTHO_HFB289_ICOUP2_COULOMB_CACHE",
            "hfb290_icou2_zero_hartree_cache": "HFBTHO_HFB290_ICOUP2_ZERO_HARTREE_CACHE",
            "hfb291_icou2_device_coulomb": "HFBTHO_HFB291_ICOUP2_DEVICE_COULOMB",
            "hfb294_icou2_gpu_vc_takeover": "HFBTHO_HFB294_ICOUP2_GPU_VC_TAKEOVER",
            "hfb298_icou2_bootstrap_device_coulomb": "HFBTHO_HFB298_ICOUP2_BOOTSTRAP_DEVICE_COULOMB",
            "hfb300_icou2_final_expect": "HFBTHO_HFB300_ICOUP2_FINAL_EXPECT",
        }
        for stem, env_name in default_on.items():
            with self.subTest(stem=stem):
                init_body = utilities.split(f"Subroutine init_{stem}()", 1)[1].split(
                    f"End Subroutine init_{stem}", 1
                )[0]
                self.assertIn(f"{stem}_enabled = .True.", init_body)
                self.assertIn(f"Call load_rkak_golden_logical_env('{env_name}'", init_body)

        field_gate = solver.split("hfb288_icou2_field_takeover_active = finite_range", 1)[1].split(
            "hfb289_icou2_coulomb_cache_active", 1
        )[0]
        for guard in (
            "(.Not. DO_FITT)",
            "(iLST == 0)",
            "(iproj == 0)",
            "(PNP_is_on <= 0)",
            "(AMP_is_on <= 0)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(kindhfb >= 0)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, field_gate)

    def test_thermal_rkak_full_qp_sync_reuses_structure_metadata(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        sync_body = state.split("Subroutine gpu_state_sync_qp_host_to_device(", 1)[1].split(
            "End Subroutine gpu_state_sync_qp_host_to_device", 1
        )[0]
        self.assertIn("Logical, Intent(In), Optional :: reuse_structure", sync_body)
        self.assertIn("Logical, Intent(In), Optional :: sync_temperature", sync_body)
        self.assertIn("If (Present(reuse_structure)) keep_structure = reuse_structure", sync_body)
        self.assertIn("upload_temperature = .True.", sync_body)
        self.assertIn("If (Present(sync_temperature)) upload_temperature = sync_temperature", sync_body)
        self.assertIn("structure_was_ready = qp_structure_ready(it)", sync_body)
        self.assertIn("upload_structure = (.Not. keep_structure) .Or. (.Not. structure_was_ready)", sync_body)
        self.assertIn("If (upload_structure) Then", sync_body)
        self.assertIn("thermal_stage_sync = Trim(label_base) == 'thermal_rkak'", sync_body)
        self.assertIn("h_qp_thermal_stage(1:n_uv) = h_RVqp", sync_body)
        self.assertIn("Trim(label_base)//'.RVU_fT'", sync_body)
        self.assertIn("copy_status = gpu_scatter_thermal_qp_stage_checked", sync_body)
        self.assertIn("If (.Not. thermal_stage_sync .And. upload_temperature) Then", sync_body)
        self.assertIn("Call gpu_transfer_audit_end(Trim(label_base)//'.fT'", sync_body)
        self.assertIn("Else If (.Not. thermal_stage_sync .And. (.Not. qp_temperature_zeroed(it))) Then", sync_body)
        self.assertIn("copy_status = gpu_zero_matrix_checked(c_nqp, 1_C_INT, d_fT)", sync_body)
        self.assertIn("__global__ void k_scatter_thermal_qp_stage", kernels)
        self.assertIn("Subroutine gpu_scatter_thermal_qp_stage", bridge)
        self.assertIn("'thermal_rkak', reuse_structure=.True.", solver)

        hfbdiag_sync = solver.split("thermal_device_ft_active = switch_on_temperature", 1)[1].split(
            "If (it == 1) Then", 1
        )[0]
        self.assertIn(
            "sync_temperature=(switch_on_temperature .And. temper > 1.e-12_pr .And. (.Not. thermal_device_ft_active))",
            hfbdiag_sync,
        )
        self.assertIn(
            "Call gpu_state_sync_qp_host_to_device(it, VqpPo, UqpPo, KpwiPo, KqpPo, f_T, 'hfbdiag', &",
            hfbdiag_sync,
        )
        self.assertIn(
            "sync_temperature=(switch_on_temperature .And. temper > 1.e-12_pr), publish_epoch=iiter, &",
            hfbdiag_sync,
        )
        self.assertIn("success=qp_host_publish_success", hfbdiag_sync)

    def test_hfb992_constrained_hfbdiag_qp_bridge_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb992_constrained_hfbdiag_qp_bridge_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE'",
            utilities,
        )

        hfbdiag_gate = solver.split(
            "constrained_d1s_hfbdiag_qp_bridge = hfb992_constrained_hfbdiag_qp_bridge_is_enabled() .And. &",
            1,
        )[1].split("If(hfbdiag_gpu_is_enabled()", 1)[0]
        for guard in (
            "finite_range",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. coulomb_gaussian)",
            "(icanon == 0)",
            "(.Not. switch_on_temperature)",
            "(.Not. wel_file_read_attempted)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. force_cpu_densit_is_enabled())",
            "gpu_state_gogny_field_publication_is_current()",
            "C_Associated(Main_State%d_brin)",
            "gpu_state_brin_is_ready()",
            "C_Associated(Main_State%d_rk)",
            "C_Associated(Main_State%d_ak)",
            "rkak_device_build_is_enabled()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, hfbdiag_gate)

        self.assertIn(
            "((numberCons == 0) .Or. constrained_d1s_hfbdiag_qp_bridge) .And.",
            solver,
        )
        self.assertIn(
            "((n00 <= 12) .Or. large_hfbdiag_enabled_local .Or. constrained_d1s_hfbdiag_qp_bridge)",
            solver,
        )
        self.assertIn(
            "small_icoum4_direct_rkak_metadata .Or. &\n\t\t         constrained_d1s_hfbdiag_qp_bridge",
            solver,
        )
        self.assertIn(
            "(.Not. large_device_qp_enabled_local) .And. (.Not. constrained_d1s_hfbdiag_qp_bridge)",
            solver,
        )
        self.assertIn("If(constrained_d1s_hfbdiag_qp_bridge .And. use_device_hfb_build) Then", solver)
        self.assertIn("qpvec_device_sync_enabled = qpvec_device_sync_is_enabled()", solver)
        self.assertIn("[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE]", solver)
        self.assertIn(
            "((numberCons == 0) .Or. constrained_d1s_hfbdiag_qp_bridge) .And. &\n\t                  (.Not. qpvec_shadow_enabled)",
            solver,
        )
        self.assertGreaterEqual(
            solver.count("((numberCons == 0) .Or. constrained_d1s_hfbdiag_qp_bridge) .And."),
            2,
        )
        self.assertIn("[HFB992_CONSTRAINED_HFBDIAG_GATE]", solver)

        bridge_body = solver.split(
            "If(constrained_d1s_hfbdiag_qp_bridge .And. qpvec_device_sync_enabled .And. (kl > 0)",
            1,
        )[1].split("If (thermal_device_ft_active)", 1)[0]
        self.assertIn("gpu_get_matrix_d2h_checked( &", bridge_body)
        self.assertIn("Int(Size(VqpPo), C_Int), 1_C_Int", bridge_body)
        self.assertIn("Int(Size(UqpPo), C_Int), 1_C_Int", bridge_body)
        self.assertIn("Int(kl, C_Int), 1_C_Int", bridge_body)
        self.assertIn("'hfb992.constrained_qp_bridge.RVqp'", bridge_body)
        self.assertIn("'hfb992.constrained_qp_bridge.RUqp'", bridge_body)
        self.assertIn("'hfb992.constrained_qp_bridge.REqp'", bridge_body)
        self.assertIn("Call gpu_state_mark_qp_device_published(it, .True.)", bridge_body)
        self.assertNotIn("gpu_copy_matrix_h2d", bridge_body)

        self.assertIn("'gamdel.constrained_brin_after_broyden'", solver)
        self.assertIn("gpu_get_matrix_d2h_checked( &\n               Int(Size(brin), C_Int)", solver)

    def test_hfb993_constrained_brin_tail_sync_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB993_CONSTRAINED_BRIN_TAIL_SYNC")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb993_constrained_brin_tail_sync_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB993_CONSTRAINED_BRIN_TAIL_SYNC'",
            utilities,
        )

        tail_guard = solver.split(
            "constrained_brin_tail_sync_active = constrained_device_broyden_active .And. &",
            1,
        )[1].split("#endif", 1)[0]
        for guard in (
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "hfbdiag_gpu_is_enabled()",
            "qpvec_device_sync_is_enabled()",
            "rkak_device_build_is_enabled()",
            "(debug_solver < 2)",
            "C_Associated(Main_State%d_brin)",
            "C_Associated(Main_State%d_rk)",
            "C_Associated(Main_State%d_ak)",
            "(.Not. rkak_shadow_all_is_enabled())",
            "(.Not. rkak_golden_mode_is_enabled())",
            "(.Not. metadata_rkak_shadow_is_enabled())",
            "(.Not. qpvec_shadow_is_enabled())",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, tail_guard)

        gamdel_brin_body = solver.rsplit("If(constrained_device_broyden_active) Then", 1)[1].split(
            "If(hfb526_broyden_seed_update_trace_in_range(iiter))", 1
        )[0]
        self.assertIn("If(constrained_brin_tail_sync_active) Then", gamdel_brin_body)
        self.assertIn("Call gpu_brin_copy_segment_to_host_transaction(brin, nhhdim4+1", gamdel_brin_body)
        self.assertIn("Merge(lambdaMax+2, lambdaMax, neck_constraints)", gamdel_brin_body)
        self.assertIn("'gamdel.constrained_brin_tail_after_broyden'", gamdel_brin_body)
        self.assertIn("'gamdel.constrained_brin_after_broyden'", gamdel_brin_body)
        self.assertIn("Call gpu_brin_copy_to_host_transaction(brin, iiter", gamdel_brin_body)
        self.assertIn("If(.Not. brin_host_sync_success) Return", gamdel_brin_body)

        resu_restore = solver.split(
            "If(hfb993_constrained_brin_tail_sync_is_enabled() .And. &",
            1,
        )[1].split("! Get the SOLUTION", 1)[0]
        self.assertIn("hfb992_constrained_hfbdiag_qp_bridge_is_enabled()", resu_restore)
        self.assertIn("(numberCons == 1)", resu_restore)
        self.assertIn("(multLambda(1) == 2)", resu_restore)
        self.assertIn("C_Associated(Main_State%d_brin)", resu_restore)
        self.assertIn("gpu_state_brin_is_ready()", resu_restore)
        self.assertIn("'resu.constrained_brin_before_final_hfbdiag'", resu_restore)
        self.assertIn("gpu_get_matrix_d2h_checked( &", resu_restore)
        self.assertIn("Int(Size(brin), C_Int), 1_C_Int", resu_restore)

    def test_hfb994_constrained_lagrange_qp_bridge_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB994_CONSTRAINED_LAGRANGE_QP_BRIDGE")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb994_constrained_lagrange_qp_bridge_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB994_CONSTRAINED_LAGRANGE_QP_BRIDGE'",
            utilities,
        )

        hfbdiag_gate = solver.split(
            "constrained_d1s_lagrange_qp_bridge = constrained_d1s_hfbdiag_qp_bridge .And. &",
            1,
        )[1].split("If(hfb992_constrained_hfbdiag_qp_bridge_is_enabled()", 1)[0]
        for guard in (
            "hfb994_constrained_lagrange_qp_bridge_is_enabled()",
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, hfbdiag_gate)

        hfbdiag_bridge = solver.split(
            "If(constrained_d1s_hfbdiag_qp_bridge .And. qpvec_device_sync_enabled .And. (kl > 0)",
            1,
        )[1].split("If (thermal_device_ft_active)", 1)[0]
        self.assertNotIn("If(.Not. constrained_d1s_lagrange_qp_bridge) Then", hfbdiag_bridge)
        self.assertIn("host consumers still require the HFB992 RV/RU mirror", hfbdiag_bridge)
        self.assertIn("'hfb992.constrained_qp_bridge.RVqp'", hfbdiag_bridge)
        self.assertIn("'hfb992.constrained_qp_bridge.RUqp'", hfbdiag_bridge)
        self.assertIn("'hfb992.constrained_qp_bridge.REqp'", hfbdiag_bridge)
        self.assertIn("'compact_lagrange=', constrained_d1s_lagrange_qp_bridge", hfbdiag_bridge)

        lagrange_guard = solver.split("constrained_lagrange_qp_bridge_requested = &", 1)[1].split(
            "! proceeding to determine", 1
        )[0]
        for guard in (
            "hfb994_constrained_lagrange_qp_bridge_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "hfbdiag_gpu_is_enabled()",
            "qpvec_device_sync_is_enabled()",
            "rkak_device_build_is_enabled()",
            "gpu_state_density_buffers_ready()",
            "C_Associated(d_vn_persist)",
            "finite_range",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. switch_on_temperature)",
            "(.Not. neck_constraints)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. force_cpu_densit_is_enabled())",
            "(.Not. rkak_shadow_all_is_enabled())",
            "(.Not. rkak_golden_mode_is_enabled())",
            "(.Not. metadata_rkak_shadow_is_enabled())",
            "(.Not. qpvec_shadow_is_enabled())",
            "gpu_state_gogny_field_publication_is_current()",
            "gpu_state_brin_is_ready()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, lagrange_guard)
        self.assertIn("Call gpu_state_acquire_qp_publication", solver)
        self.assertIn("lagrange_qp_acquired .And. lagrange_device_all_n .And. lagrange_device_all_p", solver)

        recovery_gate = solver.split(
            "If((constrained_lagrange_qp_bridge_requested .Or. Any(constrained_qp_host_mirror_skipped) .Or. &",
            1,
        )[1].split("Then", 1)[0]
        self.assertIn("Any(constrained_qp_eval_host_mirror_skipped)", recovery_gate)
        self.assertIn("(.Not. constrained_lagrange_qp_bridge_active)", recovery_gate)
        compact_body = solver.split("If(constrained_lagrange_qp_bridge_active) Then", 1)[1].split(
            "If((constrained_lagrange_qp_bridge_requested .Or. Any(constrained_qp_host_mirror_skipped) .Or. &",
            1,
        )[0]
        self.assertIn("Call moments_computeField(lambda,ib,multMatElems)", compact_body)
        self.assertIn("Call gpu_constrained_lagrange_correlation_one", compact_body)
        self.assertIn("cnsmat(1,1,bb)=cnsmat(1,1,bb)+lagrange_block_result", compact_body)
        self.assertIn("If(.Not. constrained_lagrange_qp_bridge_active) Then", solver)
        self.assertIn(
            "Call recover_constrained_qp_host_mirror('cpu_getLagrange', lagrange_host_recovery_success, &",
            solver,
        )
        self.assertIn("qp_generation=lagrange_qp_generation", solver)
        self.assertIn("qp_lineage=lagrange_qp_lineage", solver)
        self.assertIn("qp_stage=gpu_qp_stage_iteration", solver)
        self.assertIn("If(.Not. lagrange_host_recovery_success) Return", solver)
        for recovery_label in (
            "'hfb996.host_recovery.RVqpN'",
            "'hfb996.host_recovery.RUqpN'",
            "'hfb996.host_recovery.RVqpP'",
            "'hfb996.host_recovery.RUqpP'",
        ):
            with self.subTest(recovery_label=recovery_label):
                self.assertIn(recovery_label, solver)
        self.assertIn("[HFB996_CONSTRAINED_QP_MIRROR_RECOVERY_FAILED]", solver)
        self.assertIn("Integer(C_Int) Function gpu_get_matrix_d2h_checked", bridge)
        self.assertIn("int gpu_get_matrix_d2h_checked", kernels)
        recovery = fortran_procedure(solver, "recover_constrained_qp_host_mirror")
        self.assertIn("rv_n_status = gpu_get_matrix_d2h_checked", recovery)
        self.assertIn("ru_n_status = gpu_get_matrix_d2h_checked", recovery)
        self.assertIn("rv_p_status = gpu_get_matrix_d2h_checked", recovery)
        self.assertIn("ru_p_status = gpu_get_matrix_d2h_checked", recovery)
        self.assertIn("sync_status = gpu_default_stream_synchronize_checked()", recovery)
        self.assertIn("RVqpN = staged_rv_n", recovery)
        self.assertIn("RUqpP = staged_ru_p", recovery)
        self.assertIn("Call gpu_state_commit_qp_host_mirror_components(1", recovery)
        self.assertIn("Call gpu_state_commit_qp_host_mirror_components(2", recovery)
        self.assertIn("success = recovered_n .And. recovered_p", recovery)
        self.assertIn("If(success) constrained_qp_host_mirror_skipped = .False.", recovery)

        self.assertIn("Subroutine gpu_constrained_lagrange_correlation_one", bridge)
        self.assertIn("void gpu_constrained_lagrange_correlation_one", kernels)
        self.assertIn("k_constrained_lagrange_correlation_one<<<blocks, threads>>>", kernels)
        self.assertIn('"hfb994.lagrange.field"', kernels)
        self.assertIn('"hfb994.lagrange.eval"', kernels)
        self.assertIn('"hfb994.lagrange.kpwi"', kernels)
        self.assertIn('"hfb994.lagrange.cnsmat"', kernels)

    def test_hfb995_constrained_densit_gpu_bridge_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb995_constrained_densit_gpu_bridge_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE'",
            utilities,
        )

        densit_guard = solver.split(
            "constrained_d1s_densit_gpu_bridge_active = hfb995_constrained_densit_gpu_bridge_is_enabled() .And. &",
            1,
        )[1].split("densit_gpu_success = .False.", 1)[0]
        for guard in (
            "hfb994_constrained_lagrange_qp_bridge_is_enabled()",
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "hfbdiag_gpu_is_enabled()",
            "qpvec_device_sync_is_enabled()",
            "rkak_device_build_is_enabled()",
            "basis == 1",
            "(.Not. lpr)",
            "finite_range",
            "(n00 > 12)",
            "densit_gpu_large_is_enabled()",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. neck_constraints)",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. coulomb_gaussian)",
            "(.Not. switch_on_temperature)",
            "(.Not. wel_file_read_attempted)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(.Not. force_cpu_densit_is_enabled())",
            "gpu_state_gogny_field_publication_is_current()",
            "C_Associated(Main_State%d_brin)",
            "gpu_state_brin_is_ready()",
            "C_Associated(Main_State%d_rk)",
            "C_Associated(Main_State%d_ak)",
            "gpu_state_rkak_is_ready()",
            "qp_publication_acquired",
            "qp_device_all_exact(1)",
            "qp_device_all_exact(2)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, densit_guard)

        self.assertIn("constrained_d1s_densit_gpu_bridge_active = .False.", solver)
        self.assertIn(
            "constrained_d1s_densit_gpu_bridge_active = constrained_d1s_densit_gpu_bridge_active .And. &",
            solver,
        )
        self.assertNotIn(
            "gpu_expect_takeover_active = gpu_expect_takeover_active .Or. constrained_d1s_densit_gpu_bridge_active",
            solver,
        )
        mirror_body = solver.split("Else If(constrained_d1s_densit_gpu_bridge_active) Then", 1)[1].split(
            "Else If(gpu_expect_takeover_active) Then", 1
        )[0]
        self.assertIn("HFB-995 only moves the constrained QP-consuming density construction", mirror_body)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_full)", mirror_body)
        densit_dispatch = solver.split("! PRODUCTION MODE: GPU Densit Only", 1)[0].rsplit("#ifdef USE_GPU", 1)[1]
        self.assertIn("constrained_d1s_densit_gpu_bridge_active .Or. &", densit_dispatch)
        self.assertIn("hfb1026_constrained_cpu_hfbdiag_densit_gpu_active .Or. &", densit_dispatch)
        self.assertIn("hfb1035_lipkin_nogami_densit_gpu_active)) .Or. &", densit_dispatch)
        self.assertIn("block_wel_device_densit_active", densit_dispatch)
        self.assertIn("Call compute_densit_gpu(densit_gpu_success", solver)
        self.assertIn("attempt_generation=density_attempt_generation", solver)
        self.assertIn("failure_reason=density_failure_reason", solver)
        self.assertIn("[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE]", solver)
        self.assertIn("source=device_resident_qp_density", solver)

    def test_hfb996_constrained_qp_mirror_skip_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb996_constrained_qp_mirror_skip_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP'",
            utilities,
        )

        mirror_skip_gate = "constrained_d1s_lagrange_qp_bridge" + solver.split(
            "constrained_d1s_qp_mirror_skip_bridge = constrained_d1s_lagrange_qp_bridge .And. &",
            1,
        )[1].split("If(hfb992_constrained_hfbdiag_qp_bridge_is_enabled()", 1)[0]
        for guard in (
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb995_constrained_densit_gpu_bridge_is_enabled()",
            "constrained_d1s_lagrange_qp_bridge",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, mirror_skip_gate)

        hfbdiag_bridge = solver.split(
            "If(constrained_d1s_hfbdiag_qp_bridge .And. qpvec_device_sync_enabled .And. (kl > 0)",
            1,
        )[1].split("If (thermal_device_ft_active)", 1)[0]
        self.assertIn("If(constrained_d1s_qp_mirror_skip_bridge) Then", hfbdiag_bridge)
        skip_branch = hfbdiag_bridge.split("If(constrained_d1s_qp_mirror_skip_bridge) Then", 1)[1].split(
            "Else", 1
        )[0]
        self.assertIn("[HFB996_CONSTRAINED_QP_MIRROR_SKIP]", skip_branch)
        self.assertIn("HFB994 owns getLagrange and HFB995 owns densit's QP consumer", skip_branch)
        self.assertNotIn("Int(Size(VqpPo), C_Int), 1_C_Int", skip_branch)
        self.assertNotIn("Int(Size(UqpPo), C_Int), 1_C_Int", skip_branch)
        self.assertNotIn("'hfb992.constrained_qp_bridge.RVqp'", skip_branch)
        self.assertNotIn("'hfb992.constrained_qp_bridge.RUqp'", skip_branch)

        fallback_branch = hfbdiag_bridge.split("Else", 1)[1].split(
            "Call gpu_transfer_audit_begin(audit_t0)\n\t             qp_copy_status = gpu_get_matrix_d2h_checked( &\n\t                  Int(kl, C_Int)",
            1,
        )[0]
        self.assertIn("host consumers still require the HFB992 RV/RU mirror", fallback_branch)
        self.assertIn("Int(Size(VqpPo), C_Int), 1_C_Int", fallback_branch)
        self.assertIn("Int(Size(UqpPo), C_Int), 1_C_Int", fallback_branch)
        self.assertIn("'hfb992.constrained_qp_bridge.RVqp'", fallback_branch)
        self.assertIn("'hfb992.constrained_qp_bridge.RUqp'", fallback_branch)

        reqp_tail = hfbdiag_bridge.split(
            "Int(kl, C_Int), 1_C_Int, d_qp_eval_active, EqpPo)",
            1,
        )[1].split("Call gpu_state_mark_qp_device_published(it, .True.)", 1)[0]
        self.assertIn("'hfb992.constrained_qp_bridge.REqp'", reqp_tail)

        expect_return = solver.split("Call expect(.False.) ! expectation values", 1)[1].split(
            "Call system_clock(wct_tmp2", 1
        )[0]
        self.assertIn("If(ierror_flag /= 0) Return", expect_return)

    def test_hfb997_constrained_full_density_mirror_bulk_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb997_constrained_full_density_mirror_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK'",
            utilities,
        )
        self.assertNotIn("HFB997_CONSTRAINED_EXPECT_MIRROR_NONE", solver)
        self.assertNotIn("hfb997_constrained_expect_mirror_none", utilities)

        constrained_bulk_gate = densit.split(
            "constrained_d1s_full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &",
            1,
        )[1].split("full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &", 1)[0]
        for guard in (
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "finite_range",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. coulomb_gaussian)",
            "(n00 > 12)",
            "densit_gpu_large_is_enabled()",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. neck_constraints)",
            "(.Not. switch_on_temperature)",
            "(.Not. wel_file_read_attempted)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. projection_like_runtime)",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. DO_FITT)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(kindhfb >= 0)",
            "(.Not. force_cpu_densit_is_enabled())",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, constrained_bulk_gate)

        self.assertIn("constrained_d1s_full_density_mirror_bulk_active = .False.", densit)
        self.assertGreaterEqual(densit.count("constrained_d1s_full_density_mirror_bulk_active)"), 2)
        self.assertIn("Call ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)", densit)
        self.assertIn("Call unpack_full_density_mirror_host_packet(nghl, d1s_ro_dj_bulk_mirror_host, density_sums)", densit)
        self.assertIn("density_mirror_fused_with_sums = .True.", densit)
        self.assertIn('"densit.full_bulk_with_norm_sums"', reductions)

        hfb995_branch = solver.split("Else If(constrained_d1s_densit_gpu_bridge_active) Then", 1)[1].split(
            "Else If(gpu_expect_takeover_active) Then", 1
        )[0]
        self.assertIn("HFB-995 only moves the constrained QP-consuming density construction", hfb995_branch)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_full)", hfb995_branch)

    def test_hfb998_constrained_local_field_device_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE")
        }
        unsafe_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertEqual(unsafe_policy_statuses, {"unsafe-probe"})
        self.assertIn("hfb998_constrained_local_field_device_enabled = .False.", utilities)
        self.assertIn("hfb998_constrained_local_field_device_unsafe_ok_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE'",
            utilities,
        )
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK'",
            utilities,
        )
        self.assertIn("constrained_d1s_local_field_device_active = .False.", solver)

        unsafe_field_gate = solver.split(
            "constrained_d1s_local_field_device_unsafe_active = hfb998_constrained_local_field_device_is_enabled() .And. &",
            1,
        )[1].split("constrained_d1s_local_field_device_repaired_active =", 1)[0]
        for guard in (
            "hfb998_constrained_local_field_device_unsafe_ok_is_enabled()",
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb995_constrained_densit_gpu_bridge_is_enabled()",
            "hfb994_constrained_lagrange_qp_bridge_is_enabled()",
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "hfbdiag_gpu_is_enabled()",
            "qpvec_device_sync_is_enabled()",
            "rkak_device_build_is_enabled()",
            "finite_range",
            "(n00 > 12)",
            "densit_gpu_large_is_enabled()",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. coulomb_gaussian)",
            "get_densit_host_mirror_mode() == densit_host_mirror_full",
            "(.Not. force_cpu_densit_is_enabled())",
            "(.Not. switch_on_temperature)",
            "(.Not. wel_file_read_attempted)",
            "(.Not. Any(nkblo_INI /= 0))",
            "(.Not. pairing_regularization)",
            "(use_TMR_pairing == 0)",
            "(.Not. DO_FITT)",
            "(iLST == 0)",
            "(iproj == 0)",
            "(PNP_is_on <= 0)",
            "(AMP_is_on <= 0)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
            "(kindhfb >= 0)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, unsafe_field_gate)
        self.assertNotIn("densit_host_mirror_none", unsafe_field_gate)

        repaired_field_gate = solver.split(
            "constrained_d1s_local_field_device_repaired_active = &",
            1,
        )[1].split(
            "constrained_d1s_local_field_device_active = constrained_d1s_local_field_device_unsafe_active .Or. &",
            1,
        )[0]
        for guard in (
            "hfb1014_constrained_local_field_owner_repair_is_enabled()",
            "(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())",
            "hfb1009_constrained_initial_rkak_bootstrap_is_enabled()",
            "hfb1007_constrained_finite_range_jx_packet_is_enabled()",
            "hfb1006_constrained_density_kinetic_packet_is_enabled()",
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "hfb1001_constrained_qp_eval_mirror_skip_is_enabled()",
            "get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_no_tau",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
            "(multLambda(1) == 2)",
        ):
            with self.subTest(repaired_guard=guard):
                self.assertIn(guard, repaired_field_gate)
        self.assertIn(
            "constrained_d1s_local_field_device_active = constrained_d1s_local_field_device_unsafe_active .Or. &",
            solver,
        )

        self.assertIn(
            "large_gogny_gpu_field_active = large_gogny_gpu_field_active .Or. constrained_d1s_local_field_device_active",
            solver,
        )
        self.assertIn("field_device_source_label = 'device_constrained_local_field'", solver)
        self.assertIn("[HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE]", solver)

        unsafe_pack_gate = solver.split(
            "constrained_local_field_device_pack_unsafe_active = hfb998_constrained_local_field_device_is_enabled() .And. &",
            1,
        )[1].split("constrained_local_field_device_pack_repaired_active =", 1)[0]
        for guard in (
            "hfb998_constrained_local_field_device_unsafe_ok_is_enabled()",
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb995_constrained_densit_gpu_bridge_is_enabled()",
            "hfb994_constrained_lagrange_qp_bridge_is_enabled()",
            "hfb993_constrained_brin_tail_sync_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "brpack_gpu_large_enabled",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
            "get_densit_host_mirror_mode() == densit_host_mirror_full",
            "gogny_large_gpu_field_runtime_is_active()",
            "gpu_state_density_buffers_ready()",
            "C_Associated(d_vn_persist)",
            "Trim(gogny_last_field_source_label) == 'device_constrained_local_field'",
        ):
            with self.subTest(pack_guard=guard):
                self.assertIn(guard, unsafe_pack_gate)
        self.assertNotIn("densit_host_mirror_none", unsafe_pack_gate)

        repaired_pack_gate = solver.split(
            "constrained_local_field_device_pack_repaired_active = &",
            1,
        )[1].split(
            "constrained_local_field_device_pack_active = constrained_local_field_device_pack_unsafe_active .Or. &",
            1,
        )[0]
        for guard in (
            "hfb1014_constrained_local_field_owner_repair_is_enabled()",
            "(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())",
            "hfb1009_constrained_initial_rkak_bootstrap_is_enabled()",
            "hfb1007_constrained_finite_range_jx_packet_is_enabled()",
            "hfb1006_constrained_density_kinetic_packet_is_enabled()",
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "hfb1001_constrained_qp_eval_mirror_skip_is_enabled()",
            "get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_no_tau",
            "gogny_large_gpu_field_runtime_is_active()",
            "Trim(gogny_last_field_source_label) == 'device_constrained_local_field'",
        ):
            with self.subTest(repaired_pack_guard=guard):
                self.assertIn(guard, repaired_pack_gate)
        self.assertIn(
            "constrained_local_field_device_pack_active = constrained_local_field_device_pack_unsafe_active .Or. &",
            solver,
        )
        self.assertIn("allow_gpu_skyrme_pack = allow_gpu_skyrme_pack .Or. &", solver)
        self.assertIn("constrained_local_field_device_pack_active", solver)
        self.assertIn("((numberCons > 0) .And. (.Not. constrained_local_field_device_pack_active))", solver)

    def test_constrained_density_boundary_keeps_full_density_mirror_after_qp_consumer_moves(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")

        hfb995_branch = solver.split("Else If(constrained_d1s_densit_gpu_bridge_active) Then", 1)[1].split(
            "Else If(gpu_expect_takeover_active) Then", 1
        )[0]
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_full)", hfb995_branch)
        self.assertNotIn("densit_host_mirror_none", hfb995_branch)
        self.assertNotIn(
            "gpu_expect_takeover_active = gpu_expect_takeover_active .Or. constrained_d1s_densit_gpu_bridge_active",
            solver,
        )
        self.assertIn("[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE]", solver)
        self.assertIn("source=device_resident_qp_density", solver)
        self.assertIn("Call compute_densit_gpu(densit_gpu_success", solver)
        self.assertIn("attempt_generation=density_attempt_generation", solver)

        self.assertIn("ompan(J)=densit_rvqpn_owner(I)", solver)
        self.assertIn("ompank(J)=densit_ruqpn_owner(I)", solver)
        self.assertIn("ompan(J)=densit_rvqpp_owner(I)", solver)
        self.assertIn("ompank(J)=densit_ruqpp_owner(I)", solver)
        self.assertIn("constrained_d1s_full_density_mirror_bulk_active", densit)
        self.assertIn("Call ensure_d1s_ro_dj_bulk_mirror_host_packet(22_ipr*nghl + 4_ipr)", densit)
        self.assertIn("Call unpack_full_density_mirror_host_packet(nghl, d1s_ro_dj_bulk_mirror_host, density_sums)", densit)

    def test_hfb999_constrained_lagrange_device_metadata_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB999_CONSTRAINED_LAGRANGE_DEVICE_METADATA")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb999_constrained_lagrange_device_metadata_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB999_CONSTRAINED_LAGRANGE_DEVICE_METADATA'",
            utilities,
        )
        self.assertIn("constrained_lagrange_device_metadata_active = .False.", solver)

        metadata_gate = solver.split(
            "constrained_lagrange_device_metadata_active = constrained_lagrange_qp_bridge_active .And. &",
            1,
        )[1].split("#endif", 1)[0]
        for guard in (
            "hfb999_constrained_lagrange_device_metadata_is_enabled()",
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb995_constrained_densit_gpu_bridge_is_enabled()",
            "C_Associated(d_KpwiN_persist)",
            "C_Associated(d_KpwiP_persist)",
            "C_Associated(d_KqpN_persist)",
            "C_Associated(d_KqpP_persist)",
            "C_Associated(d_qp_evalN_persist)",
            "C_Associated(d_qp_evalP_persist)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, metadata_gate)

        self.assertIn("gpu_constrained_lagrange_correlation_one_device_metadata", solver)
        self.assertIn("d_KqpN_persist, d_qp_evalN_persist, d_KpwiN_persist", solver)
        self.assertIn("d_KqpP_persist, d_qp_evalP_persist, d_KpwiP_persist", solver)
        self.assertIn("Subroutine gpu_constrained_lagrange_correlation_one_device_metadata", bridge)
        self.assertIn("k_constrained_lagrange_correlation_one_device_metadata<<<blocks, threads>>>", kernels)
        self.assertIn('"hfb999.lagrange.field"', kernels)
        self.assertIn('"hfb999.lagrange.cnsmat"', kernels)
        self.assertNotIn('"hfb999.lagrange.eval"', kernels)
        self.assertNotIn('"hfb999.lagrange.kpwi"', kernels)

    def test_hfb1000_constrained_lagrange_field_cache_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1000_CONSTRAINED_LAGRANGE_FIELD_CACHE")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1000_constrained_lagrange_field_cache_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1000_CONSTRAINED_LAGRANGE_FIELD_CACHE'",
            utilities,
        )
        self.assertIn("constrained_lagrange_field_cache_active = .False.", solver)

        field_cache_gate = solver.split(
            "constrained_lagrange_field_cache_active = constrained_lagrange_device_metadata_active .And. &",
            1,
        )[1].split("#endif", 1)[0]
        self.assertIn("hfb1000_constrained_lagrange_field_cache_is_enabled()", field_cache_gate)
        self.assertIn("If(constrained_lagrange_field_cache_active .And. (ite == mini)) Then", field_cache_gate)
        self.assertIn("Call gpu_constrained_lagrange_field_cache_reset()", field_cache_gate)

        self.assertIn("gpu_constrained_lagrange_correlation_one_cached_field_metadata", solver)
        self.assertIn("Int(ib - 1, C_Int)", solver)
        self.assertIn("d_KqpN_persist, d_qp_evalN_persist", solver)
        self.assertIn("d_KqpP_persist, d_qp_evalP_persist", solver)
        self.assertIn("Subroutine gpu_constrained_lagrange_field_cache_reset", bridge)
        self.assertIn("Subroutine gpu_constrained_lagrange_correlation_one_cached_field_metadata", bridge)
        self.assertIn("gpu_constrained_lagrange_field_cache_reset", kernels)
        self.assertIn("ensure_lagrange_field_cache_slot(field_slot, nd, h_field)", kernels)
        self.assertIn("k_constrained_lagrange_correlation_one_device_metadata<<<blocks, threads>>>", kernels)
        self.assertIn('"hfb1000.lagrange.field_cache_seed"', kernels)
        self.assertIn('"hfb1000.lagrange.cnsmat"', kernels)
        self.assertNotIn('"hfb1000.lagrange.eval"', kernels)
        self.assertNotIn('"hfb1000.lagrange.kpwi"', kernels)

    def test_hfb1001_constrained_qp_eval_mirror_skip_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1001_constrained_qp_eval_mirror_skip_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP'",
            utilities,
        )
        self.assertIn("constrained_d1s_qp_eval_mirror_skip_bridge = .False.", solver)

        skip_gate = solver.split(
            "constrained_d1s_qp_eval_mirror_skip_bridge = constrained_d1s_qp_mirror_skip_bridge .And. &",
            1,
        )[1].split("If(hfb992_constrained_hfbdiag_qp_bridge_is_enabled()", 1)[0]
        for guard in (
            "hfb1001_constrained_qp_eval_mirror_skip_is_enabled()",
            "hfb1000_constrained_lagrange_field_cache_is_enabled()",
            "hfb999_constrained_lagrange_device_metadata_is_enabled()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, skip_gate)

        skip_body = solver.split("If(constrained_d1s_qp_eval_mirror_skip_bridge) Then", 1)[1].split(
            "Call gpu_state_mark_qp_device_published(it, .True.)",
            1,
        )[0]
        self.assertIn("[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP]", skip_body)
        self.assertIn("Else", skip_body)
        self.assertIn("gpu_get_matrix_d2h_checked( &", skip_body)
        self.assertIn("Int(kl, C_Int), 1_C_Int, d_qp_eval_active, EqpPo)", skip_body)
        self.assertIn("'hfb992.constrained_qp_bridge.REqp'", skip_body)
        self.assertLess(
            skip_body.index("[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP]"),
            skip_body.index("Else"),
        )
        self.assertLess(
            skip_body.index("Else"),
            skip_body.index("gpu_get_matrix_d2h_checked( &"),
        )
        eval_recovery = solver.split("eval_recovery_requested = Any(constrained_qp_eval_host_mirror_skipped)", 1)[1].split(
            "If(.Not. (eval_recovered_n .And. eval_recovered_p)) Then", 1
        )[0]
        self.assertIn("lagrange_recovery_status_n = gpu_get_matrix_d2h_checked", eval_recovery)
        self.assertIn("lagrange_recovery_status_p = gpu_get_matrix_d2h_checked", eval_recovery)
        self.assertIn("d_qp_evalN_persist, staged_EqpN", eval_recovery)
        self.assertIn("d_qp_evalP_persist, staged_EqpP", eval_recovery)
        self.assertIn("lagrange_recovery_sync_status = gpu_default_stream_synchronize_checked()", eval_recovery)
        self.assertIn("gpu_state_qp_device_mirror_matches(1", eval_recovery)
        self.assertIn("gpu_state_qp_device_mirror_matches(2", eval_recovery)
        self.assertIn("REqpN(1:lagrange_qp_active_count(1)) = staged_EqpN", eval_recovery)
        self.assertIn("REqpP(1:lagrange_qp_active_count(2)) = staged_EqpP", eval_recovery)
        self.assertIn("Call gpu_state_commit_qp_host_mirror_components(1", eval_recovery)
        self.assertIn("Call gpu_state_commit_qp_host_mirror_components(2", eval_recovery)
        self.assertIn("gpu_state_qp_host_mirror_matches(1", eval_recovery)
        self.assertIn("gpu_state_qp_host_mirror_matches(2", eval_recovery)
        self.assertIn("constrained_qp_eval_host_mirror_skipped = .False.", eval_recovery)

    def test_hfb1025_constrained_density_recovery_injection_is_default_off_and_exactly_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT"
            )
        }

        self.assertEqual(policy_statuses, {"unsafe-probe"})
        self.assertIn("hfb1025_constrained_densit_recovery_inject_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT'",
            utilities,
        )
        self.assertIn("hfb1025_constrained_densit_recovery_inject_fired = .False.", solver)

        outer_gate = solver.split(
            "If(hfb1025_constrained_densit_recovery_inject_is_enabled() .And. &",
            1,
        )[1].split("End If", 1)[0]
        self.assertIn("(.Not. hfb1025_constrained_densit_recovery_inject_fired)", outer_gate)
        for guard in (
            "(iiter > 1)",
            "constrained_d1s_densit_gpu_bridge_active",
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb1001_constrained_qp_eval_mirror_skip_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "All(constrained_qp_host_mirror_skipped)",
            "All(constrained_qp_eval_host_mirror_skipped)",
            "C_Associated(d_RVqpN_persist)",
            "C_Associated(d_RUqpP_persist)",
            "C_Associated(d_qp_evalN_persist)",
            "qp_publication_acquired",
            "qp_device_all_exact(1)",
            "qp_device_all_exact(2)",
            "constrained_qp_eval_recovery_layout_is_valid(KqpN, REqpN, &",
            "constrained_qp_eval_recovery_layout_is_valid(KqpP, REqpP, &",
            "Int(qp_active_count(1), ipr)",
            "Int(qp_active_count(2), ipr)",
            "get_densit_host_mirror_mode() == densit_host_mirror_full",
            "ierror_flag == 0",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, outer_gate)
        self.assertNotIn(
            "constrained_qp_eval_recovery_layout_is_valid(KqpN, REqpN, &",
            solver.split(
                "If(hfb1025_constrained_densit_recovery_inject_is_enabled() .And. &",
                1,
            )[0].split("Subroutine expect(lpr,type_basis)", 1)[1],
        )
        self.assertIn(
            "inject_soft_failure=hfb1025_constrained_densit_recovery_inject_active",
            solver,
        )

        injection_body = fortran_procedure(densit_gpu, "compute_densit_gpu").split(
            "trace_env_value = ''", 1
        )[0]
        self.assertIn("Logical, Intent(In), Optional :: inject_soft_failure", injection_body)
        density_begin = re.search(
            r"(?i)Call\s+gpu_state_begin_density_publication\s*\(\s*"
            r"iiter\s*,\s*density_generation\b",
            injection_body,
        )
        self.assertIsNotNone(density_begin)
        self.assertIn("[HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT]", injection_body)
        self.assertIn("stage=post_density_epoch_invalidation", injection_body)
        self.assertLess(
            density_begin.start(),
            injection_body.index("[HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT]"),
        )

        layout_guard = solver.split(
            "Logical Function constrained_qp_eval_recovery_layout_is_valid", 1
        )[1].split("End Function constrained_qp_eval_recovery_layout_is_valid", 1)[0]
        self.assertIn("If(count <= 0 .Or. Size(reqp) < count .Or. Size(kqp) < count) Return", layout_guard)
        self.assertIn("If(kqp(idx) /= idx) Return", layout_guard)
        self.assertIn("Logical Function gpu_state_qp_eval_capacity_at_least", gpu_state)
        self.assertIn("current_nqp < Int(nqp, C_INT)", gpu_state)
        self.assertIn("Logical Function gpu_state_qp_vector_capacity_at_least", gpu_state)
        self.assertIn("current_nuv < Int(nuv, C_INT)", gpu_state)

        eval_recovery = solver.split(
            "eval_recovery_requested = Any(constrained_qp_eval_host_mirror_skipped)", 1
        )[1].split("If(.Not. (eval_recovered_n .And. eval_recovered_p)) Then", 1)[0]
        self.assertIn("eval_recovery_layout_n", eval_recovery)
        self.assertIn("eval_recovery_layout_p", eval_recovery)
        self.assertIn("gpu_state_qp_device_mirror_matches", eval_recovery)
        self.assertIn("[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY_GUARD]", eval_recovery)

        rvru_recovery = solver.split("Subroutine recover_constrained_qp_host_mirror", 1)[1].split(
            "End Subroutine recover_constrained_qp_host_mirror", 1
        )[0]
        self.assertIn("gpu_state_qp_device_mirror_matches(1, qp_generation", rvru_recovery)
        self.assertIn("gpu_state_qp_device_mirror_matches(2, qp_generation", rvru_recovery)
        self.assertIn("gpu_state_commit_qp_host_mirror_components", rvru_recovery)

    def test_hfb1026_cpu_hfbdiag_gpu_density_reuses_only_checked_current_qp_epoch(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        densit_gpu = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb1026_constrained_cpu_hfbdiag_densit_gpu_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU'",
            utilities,
        )
        gate = solver.split(
            "hfb1026_constrained_cpu_hfbdiag_densit_gpu_active = &", 1
        )[1].split("constrained_d1s_local_density_mirror_active =", 1)[0]
        for guard in (
            "(.Not. hfb992_constrained_hfbdiag_qp_bridge_is_enabled())",
            "(.Not. hfb994_constrained_lagrange_qp_bridge_is_enabled())",
            "(.Not. hfb995_constrained_densit_gpu_bridge_is_enabled())",
            "(.Not. hfb996_constrained_qp_mirror_skip_is_enabled())",
            "(iiter > 1)",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. neck_constraints)",
            "gpu_state_gogny_field_publication_is_current()",
            "gpu_state_rkak_is_ready()",
            "qp_publication_acquired",
            "qp_host_core_exact(1)",
            "qp_host_core_exact(2)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, gate)

        self.assertIn("Call gpu_state_acquire_qp_publication", solver)
        self.assertIn("gpu_state_qp_host_mirror_matches", solver)
        self.assertIn("expected_lineage=qp_publication_lineage", solver)

        self.assertIn("publish_epoch=iiter", solver)
        self.assertIn("Integer(ipr), Save :: qp_host_publish_epoch(2)", state)
        self.assertIn("Logical Function gpu_state_qp_host_publish_epoch_matches", state)
        sync = state.split("Subroutine gpu_state_sync_qp_host_to_device", 1)[1].split(
            "End Subroutine gpu_state_sync_qp_host_to_device", 1
        )[0]
        self.assertIn("qp_ready(it) = .False.", sync)
        self.assertIn("qp_host_publish_epoch(it) = -1_ipr", sync)
        self.assertIn("gpu_copy_matrix_h2d_checked", sync)
        self.assertIn("If (copy_status /= 1_C_INT) Return", sync)
        self.assertIn("If (Present(publish_epoch)) qp_host_publish_epoch(it) = publish_epoch", sync)
        self.assertLess(sync.index("qp_ready(it) = .False."), sync.index("gpu_copy_matrix_h2d_checked"))
        self.assertLess(sync.rindex("gpu_copy_matrix_h2d_checked"), sync.index("qp_ready(it) = .True."))

        self.assertIn("Function gpu_copy_matrix_h2d_checked", bridge)
        checked_copy = kernels.split("int gpu_copy_matrix_h2d_checked", 1)[1].split(
            "void gpu_copy_matrix_h2d", 1
        )[0]
        self.assertIn("cudaMemcpyHostToDevice", checked_copy)
        self.assertIn("return 0;", checked_copy)
        self.assertIn("return 1;", checked_copy)
        self.assertIn("[GPU_DENSIT_FALLBACK] exact committed QP publication failed", densit_gpu)
        self.assertIn(
            "hfb1026_constrained_cpu_hfbdiag_densit_gpu_is_enabled()) .And. &",
            densit_gpu,
        )
        self.assertIn("[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU]", solver)
        self.assertIn("hfb1026_constrained_cpu_hfbdiag_densit_gpu_active = .False.", solver)

    def test_hfb1002_constrained_lagrange_result_batch_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1002_constrained_lagrange_result_batch_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH'",
            utilities,
        )
        self.assertIn("constrained_lagrange_result_batch_active = .False.", solver)

        batch_gate = solver.split(
            "constrained_lagrange_result_batch_active = constrained_lagrange_field_cache_active .And. &",
            1,
        )[1].split("If(constrained_lagrange_field_cache_active .And. (ite == mini)) Then", 1)[0]
        self.assertIn("hfb1002_constrained_lagrange_result_batch_is_enabled()", batch_gate)

        batch_body = solver.split("If(constrained_lagrange_result_batch_active) Then", 1)[1].split(
            "Else If(constrained_lagrange_field_cache_active) Then",
            1,
        )[0]
        self.assertIn("Call gpu_constrained_lagrange_result_batch_reset", batch_body)
        self.assertIn("gpu_lagrange_cached_field_batch_result", batch_body)
        self.assertIn("Int(lagrange_result_slot, C_Int)", batch_body)
        self.assertIn("d_KqpN_persist, d_qp_evalN_persist, d_KpwiN_persist", batch_body)
        self.assertIn("d_KqpP_persist, d_qp_evalP_persist, d_KpwiP_persist", batch_body)

        result_publish = solver.split("Call gpu_constrained_lagrange_result_batch_d2h", 1)[1].split(
            "End If",
            1,
        )[0]
        self.assertIn("lagrange_block_results", result_publish)
        self.assertIn("cnsmat(1,1,bb) = cnsmat(1,1,bb) +", result_publish)
        self.assertIn("[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH]", solver)

        self.assertIn("Subroutine gpu_constrained_lagrange_result_batch_reset", bridge)
        self.assertIn("Subroutine gpu_lagrange_cached_field_batch_result", bridge)
        self.assertIn('Bind(C, Name="gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result")', bridge)
        self.assertIn("Subroutine gpu_constrained_lagrange_result_batch_d2h", bridge)
        self.assertIn("ensure_lagrange_result_batch_cache", kernels)
        self.assertIn("void gpu_constrained_lagrange_correlation_one_cached_field_metadata_batch_result", kernels)
        self.assertIn("d_lagrange_result_batch_cached + result_slot", kernels)
        self.assertIn('"hfb1002.lagrange.cnsmat_batch"', kernels)
        self.assertIn('"hfb1000.lagrange.cnsmat"', kernels)

    def test_hfb1005_constrained_local_density_mirror_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1005_constrained_local_density_mirror_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR'",
            utilities,
        )

        mirror_gate = solver.split(
            "constrained_d1s_local_density_mirror_active = constrained_d1s_densit_gpu_bridge_active .And. &",
            1,
        )[1].split("densit_gpu_success = .False.", 1)[0]
        for guard in (
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "hfb996_constrained_qp_mirror_skip_is_enabled()",
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "hfb563_d1s_ro_dj_bulk_mirror_is_enabled()",
            "Abs(Ctau(0)) <= 1.0e-12_pr",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, mirror_gate)

        no_tau_gate = solver.split(
            "d1s_nocoul_no_tau_kinetic_active = d1s_nocoul_local_density_mirror_active .Or. &",
            1,
        )[1].split("force_family_ro_dj_density_active =", 1)[0]
        self.assertIn("constrained_d1s_local_density_mirror_active", no_tau_gate)

        dispatch = solver.split("Else If(constrained_d1s_local_density_mirror_active) Then", 1)[1].split(
            "Else If(constrained_d1s_densit_gpu_bridge_active) Then",
            1,
        )[0]
        self.assertIn("densit_host_mirror_d1s_local_no_tau", dispatch)
        self.assertIn("CPU field/expect consumers authoritative", dispatch)
        self.assertIn("[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR]", solver)
        self.assertNotIn(
            "gpu_expect_takeover_active = gpu_expect_takeover_active .Or. constrained_d1s_local_density_mirror_active",
            solver,
        )
        self.assertIn('"densit.ro_dj_bulk_with_norm_sums"', reductions)
        self.assertIn('"densit.full_bulk_with_norm_sums"', reductions)

    def test_hfb1006_constrained_density_kinetic_packet_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        stub = (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1006_constrained_density_kinetic_packet_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET'",
            utilities,
        )

        self.assertIn("__global__ void k_sum_normalize_pack_density_mirror_local_oneblock_exact_with_kinetic", reductions)
        self.assertIn("void gpu_sum_normalize_pack_density_mirror_with_kinetic", reductions)
        self.assertIn('"densit.ro_dj_kinetic_bulk_with_norm_sums"', reductions)
        self.assertIn("Subroutine gpu_sum_normalize_pack_density_mirror_with_kinetic", bridge)
        self.assertIn("gpu_sum_normalize_pack_density_mirror_with_kinetic", stub)
        packet_bridge = bridge.split(
            "Subroutine gpu_sum_normalize_pack_density_mirror_with_kinetic", 1
        )[1].split("End Subroutine gpu_sum_normalize_pack_density_mirror_with_kinetic", 1)[0]
        self.assertIn("Integer(C_Int), Intent(Out) :: status", packet_bridge)
        packet_producer = reductions.split(
            "void gpu_sum_normalize_pack_density_mirror_with_kinetic", 1
        )[1].split("void gpu_max_abs_matrix", 1)[0]
        self.assertIn("if (status != nullptr) *status = 0;", packet_producer)
        self.assertIn("if (status == nullptr || mirror_out == nullptr) return;", packet_producer)
        self.assertIn("*status = 1;", packet_producer)

        kinetic_gate = densit.split(
            "constrained_density_kinetic_packet_active = d1s_ro_dj_bulk_mirror_active .And. &",
            1,
        )[1].split("constrained_d1s_full_density_mirror_bulk_active =", 1)[0]
        for guard in (
            "host_mirror_mode == densit_host_mirror_d1s_local_no_tau",
            "hfb1006_constrained_density_kinetic_packet_is_enabled()",
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "numberCons == 1",
            "multLambda(1) == 2",
            "nghl <= 4096",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, kinetic_gate)

        self.assertIn("compact_density_kinetic_packet_pending", densit)
        self.assertIn("densit_gpu_compact_kinetic_pending", densit)
        self.assertIn("consume_densit_gpu_compact_kinetic", densit)
        self.assertIn("Call gpu_state_seed_mesh_arrays_from_gauss", densit)
        self.assertIn("Call ensure_d1s_ro_dj_bulk_mirror_host_packet(4_ipr*nghl + 6_ipr)", densit)
        self.assertIn("Call gpu_sum_normalize_pack_density_mirror_with_kinetic", densit)
        self.assertIn("d1s_ro_dj_bulk_mirror_host(4*nghl+5:4*nghl+6)", densit)
        self.assertIn("[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET]", densit)
        packet_consumer = densit.split(
            "Call gpu_sum_normalize_pack_density_mirror_with_kinetic", 1
        )[1].split("Else", 1)[0]
        self.assertIn("If(density_kinetic_packet_status /= 1_C_Int) Then", packet_consumer)
        self.assertIn("[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET_FALLBACK]", packet_consumer)
        self.assertLess(
            packet_consumer.index("Exit density_transaction"),
            packet_consumer.index("compact_density_kinetic_packet_pending = .True."),
        )

        self.assertIn("densit_gpu_compact_kinetic_pending", solver)
        self.assertIn("consume_densit_gpu_compact_kinetic", solver)
        self.assertIn("If(densit_gpu_compact_kinetic_pending()) Then", solver)
        self.assertIn("EKIN_N = compact_density_kinetic_gpu(1)", solver)
        self.assertIn("EKIN_P = compact_density_kinetic_gpu(2)", solver)
        self.assertIn("Call gpu_expect_basic_reductions", solver)
        kinetic_override = solver.split(
            "If((.Not. gpu_expect_takeover_active) .And. densit_gpu_success .And. &", 1
        )[1].split("End If", 1)[0]
        self.assertIn("densit_gpu_compact_kinetic_pending()", kinetic_override)

        self.assertIn("Logical, Save :: density_values_current = .False.", state)
        self.assertIn("Logical Function gpu_state_density_storage_ready()", state)
        density_storage_body = state.split(
            "Logical Function gpu_state_density_storage_ready()", 1
        )[1].split("End Function gpu_state_density_storage_ready", 1)[0]
        self.assertIn("C_Associated(d_wdcori_persist)", density_storage_body)
        self.assertIn("C_Associated(d_wdcor_persist)", density_storage_body)
        self.assertIn(
            "gpu_state_density_buffers_ready = density_values_current .And. &",
            state,
        )
        self.assertIn("(density_generation_published > 0_i8) .And. gpu_state_density_storage_ready()", state)
        self.assertIn("Subroutine gpu_state_mark_density_dirty()", state)
        self.assertNotIn("Subroutine gpu_state_mark_density_ready()", state)
        compute_body = fortran_procedure(densit, "compute_densit_gpu")
        self.assertIn("success = .False.", compute_body)
        self.assertRegex(
            compute_body,
            r"(?i)Call\s+gpu_state_begin_density_publication\s*\(\s*"
            r"iiter\s*,\s*density_generation\b",
        )
        self.assertIn("source_qp_generation=qp_generation", compute_body)
        self.assertIn("source_qp_lineage=qp_lineage", compute_body)
        self.assertIn("source_qp_stage=qp_stage", compute_body)
        self.assertIn("gpu_state_density_storage_ready()", compute_body)
        self.assertIn(
            "Call gpu_state_commit_density_publication(density_generation, iiter, commit_success)",
            compute_body,
        )
        cpu_densit_body = solver.split("Subroutine densit()", 1)[1].split(
            "End Subroutine densit", 1
        )[0]
        self.assertIn("gpu_state_qp_is_ready, gpu_state_mark_density_dirty", cpu_densit_body)
        self.assertIn("Call gpu_state_mark_density_dirty()", cpu_densit_body)
        self.assertLess(
            cpu_densit_body.index("Call gpu_state_mark_density_dirty()"),
            cpu_densit_body.index("ro=zero; tau=zero"),
        )

    def test_hfb1007_constrained_finite_range_jx_packet_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        stub = (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1007_constrained_finite_range_jx_packet_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET'",
            utilities,
        )

        self.assertIn("void gpu_launch_gogny_finite_range_jx_traces", reductions)
        self.assertIn("k_gogny_finite_range_trace_packet<<<", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all<<<", reductions)
        self.assertIn('"gogny.trace_finite_range_jx_packet"', reductions)
        self.assertIn("Subroutine gpu_launch_gogny_finite_range_jx_traces", bridge)
        self.assertIn("gpu_launch_gogny_finite_range_jx_traces", stub)

        self.assertIn("constrained_device_jx_packet_reset", multipole)
        self.assertIn("constrained_device_jx_packet_capture", multipole)
        self.assertIn(
            "If(gpu_runtime_policy_allows_gpu() .And. constrained_device_jx_packet_ready) Then",
            multipole,
        )

        gate = solver.split(
            "constrained_finite_range_jx_packet_active = hfb1007_constrained_finite_range_jx_packet_is_enabled() .And. &",
            1,
        )[1].split("densit_gpu_success = .False.", 1)[0]
        for guard in (
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "hfb1006_constrained_density_kinetic_packet_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "average_J",
            "gpu_state_gogny_field_publication_is_current()",
            "gpu_state_rkak_is_ready()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, gate)

        self.assertIn("Call constrained_device_jx_packet_reset()", solver)
        self.assertIn("Call gpu_launch_gogny_finite_range_jx_traces", solver)
        self.assertIn("Call constrained_device_jx_packet_capture", solver)
        self.assertIn("[HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET]", solver)
        self.assertIn("Call gpu_launch_gogny_finite_range_traces", solver)

    def test_hfb1009_constrained_initial_rkak_bootstrap_is_default_off_and_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP")
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1009_constrained_initial_rkak_bootstrap_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP'",
            utilities,
        )
        self.assertIn("hfb1009_constrained_initial_rkak_bootstrap_is_enabled", solver)

        hfb992_gate = solver.split(
            "constrained_d1s_hfbdiag_qp_bridge = hfb992_constrained_hfbdiag_qp_bridge_is_enabled() .And. &",
            1,
        )[1].split("constrained_d1s_lagrange_qp_bridge =", 1)[0]
        self.assertIn("gpu_state_gogny_field_publication_is_current()", hfb992_gate)
        self.assertNotIn("hfb1009_constrained_initial_rkak_bootstrap_is_enabled()", hfb992_gate)

        bootstrap_gate = solver.split(
            "constrained_d1s_initial_rkak_bootstrap = hfb1009_constrained_initial_rkak_bootstrap_is_enabled() .And. &",
            1,
        )[1].split("rkak_device_build_enabled_local =", 1)[0]
        for guard in (
            "rkak_device_build_is_enabled()",
            "numberCons == 1",
            "multLambda(1) == 2",
            "Trim(skyrme) == 'D1S'",
            ".Not. gpu_state_gogny_field_publication_is_current()",
            "C_Associated(Main_State%d_rk)",
            "C_Associated(Main_State%d_ak)",
            ".Not. qpvec_shadow_is_enabled()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, bootstrap_gate)
        self.assertNotIn("gpu_state_rkak_is_ready()", bootstrap_gate)

        build_gate = solver.split(
            "If ((use_device_hfb_build .Or. constrained_d1s_rkak_device_publish .Or. &",
            1,
        )[1].split("thermal_device_ft_active =", 1)[0]
        self.assertIn("constrained_d1s_initial_rkak_bootstrap", build_gate)
        self.assertIn("[HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP]", solver)
        jx_auto_gate = multipole.split(
            "If(gpu_runtime_policy_allows_gpu() .And. gpu_state_rkak_is_ready() .And. &",
            1,
        )[1].split("If(switch_on_temperature .And. finite_range", 1)[0]
        for guard in (
            "Trim(skyrme) == 'D1S'",
            ".Not. coulomb_gaussian",
            "icou == 0",
            "numberCons > 0",
        ):
            with self.subTest(jx_auto_guard=guard):
                self.assertIn(guard, jx_auto_gate)
        self.assertIn("--hfb1009-constrained-initial-rkak-bootstrap-stack", checker)
        self.assertIn('"gamdel_fallback.rk"', checker)
        self.assertIn('"gamdel_fallback.ak"', checker)

    def test_hfb1012_constrained_local_field_shadow_is_pure_audit_path(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW")
        }

        self.assertEqual(policy_statuses, {"audit-telemetry"})
        self.assertIn("hfb1012_constrained_local_field_shadow_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW'",
            utilities,
        )
        self.assertIn("hfb1012_constrained_local_field_shadow_requested = .False.", solver)
        self.assertIn(
            "Call Get_Environment_Variable('HFBTHO_HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW'",
            solver,
        )
        self.assertIn(
            "constrained_d1s_local_field_shadow_active = hfb1012_constrained_local_field_shadow_requested .And. &",
            solver,
        )
        self.assertIn("constrained_d1s_local_field_shadow_active = .False.", solver)

        shadow_gate = solver.split(
            "constrained_d1s_local_field_shadow_active = hfb1012_constrained_local_field_shadow_requested .And. &",
            1,
        )[1].split("hfb670_small_nocoul_residual_tail_now", 1)[0]
        for guard in (
            "gogny_large_gpu_field_shadow_in_range(iiter)",
            "(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())",
            "hfb1009_constrained_initial_rkak_bootstrap_is_enabled()",
            "hfb1007_constrained_finite_range_jx_packet_is_enabled()",
            "hfb1006_constrained_density_kinetic_packet_is_enabled()",
            "hfb1005_constrained_local_density_mirror_is_enabled()",
            "hfb1002_constrained_lagrange_result_batch_is_enabled()",
            "hfb1001_constrained_qp_eval_mirror_skip_is_enabled()",
            "hfb997_constrained_full_density_mirror_bulk_is_enabled()",
            "hfb992_constrained_hfbdiag_qp_bridge_is_enabled()",
            "(n00 > 12)",
            "densit_gpu_large_is_enabled()",
            "(Trim(skyrme) == 'D1S')",
            "(icou == 0)",
            "(.Not. coulomb_gaussian)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, shadow_gate)
        self.assertNotIn("device_constrained_local_field", shadow_gate)

        self.assertIn(
            "large_gogny_gpu_field_active = large_gogny_gpu_field_active .Or. constrained_d1s_local_field_shadow_active",
            solver,
        )
        self.assertIn(
            "do_large_gogny_field_shadow = do_large_gogny_field_shadow .Or. constrained_d1s_local_field_shadow_active",
            solver,
        )
        self.assertIn(
            "(.Not. constrained_d1s_local_field_shadow_active)",
            solver,
        )
        self.assertIn(
            "If(.Not. (block_wel_field_parity_trace .Or. constrained_d1s_local_field_shadow_active)) Then",
            solver,
        )
        self.assertIn("[HFB1012_CONSTRAINED_LOCAL_FIELD_SHADOW]", solver)
        self.assertIn("source=constrained_d1s_device_field_shadow_cpu_field_authoritative", solver)

        self.assertIn("--hfb1012-constrained-local-field-shadow-stack", checker)
        self.assertIn("HFB1012_ENV_KEY", checker)
        self.assertIn('"HFBTHO_GOGNY_FIELD_SHADOW"', checker)
        self.assertIn("validate_hfb1012_audit", checker)
        self.assertIn("device_constrained_local_field", checker)

    def test_hfb1013_constrained_central_field_correction_shadow_is_pure_audit_path(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        stub = (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW"
            )
        }

        self.assertEqual(policy_statuses, {"audit-telemetry"})
        self.assertIn(
            "hfb1013_constrained_central_field_correction_shadow_enabled = .False.",
            utilities,
        )
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW'",
            utilities,
        )
        self.assertIn(
            "Call Get_Environment_Variable('HFBTHO_HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW'",
            solver,
        )
        self.assertIn(
            "constrained_d1s_central_field_correction_shadow_active = &",
            solver,
        )
        correction_gate = solver.split(
            "constrained_d1s_central_field_correction_shadow_active = &",
            1,
        )[1].split("If(gogny_large_gpu_field_shadow_in_range(iiter)) Then", 1)[0]
        for guard in (
            "hfb1013_constrained_central_field_correction_shadow_requested",
            "constrained_d1s_local_field_shadow_active",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
            "(multLambda(1) >= 1)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, correction_gate)

        self.assertIn("Call moments_valueMesh(z, rrr, Qval)", solver)
        self.assertIn("constrained_central_field_correction(ihli) - multLag(lambda) * Qval(lambda)", solver)
        self.assertIn("Call gpu_state_apply_constrained_central_field_correction", solver)
        self.assertIn("[HFB1013_CONSTRAINED_CENTRAL_FIELD_CORRECTION_SHADOW]", solver)
        self.assertIn("'field_runtime=', .False.", solver)
        self.assertIn("source=cpu_constraint_central_correction_applied_to_shadow_device_fields", solver)
        self.assertIn(
            "If(.Not. (block_wel_field_parity_trace .Or. constrained_d1s_local_field_shadow_active)) Then",
            solver,
        )

        self.assertIn("gpu_apply_constrained_central_field_correction", bridge)
        self.assertIn("gpu_state_apply_constrained_central_field_correction", gpu_state)
        self.assertIn("field.constrained_central_correction_shadow", gpu_state)
        self.assertIn("k_apply_constrained_central_field_correction", kernels)
        self.assertIn("d_vn[idx] = __dadd_rn(d_vn[idx], correction)", kernels)
        self.assertIn("d_vp[idx] = __dadd_rn(d_vp[idx], correction)", kernels)
        self.assertIn("gpu_apply_constrained_central_field_correction", stub)

        self.assertIn("--hfb1013-constrained-central-field-correction-shadow-stack", checker)
        self.assertIn("HFB1013_ENV_KEY", checker)
        self.assertIn("validate_hfb1013_audit", checker)
        self.assertIn("central_max > 5.0e-8", checker)

    def test_hfb1014_constrained_local_field_owner_repair_is_guarded_owner_path(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(
            encoding="utf-8", errors="ignore"
        )
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR"
            )
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1014_constrained_local_field_owner_repair_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR'",
            utilities,
        )
        self.assertIn("hfb1014_constrained_local_field_owner_repair_is_enabled", solver)
        self.assertIn("constrained_d1s_local_field_device_repaired_active = &", solver)
        self.assertIn("constrained_local_field_device_pack_repaired_active = &", solver)
        self.assertIn("constrained_d1s_central_field_correction_apply_active = &", solver)
        self.assertIn("constrained_d1s_local_field_device_repaired_active", solver)
        self.assertIn("[HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR]", solver)
        self.assertIn("'field_runtime=', .True.", solver)
        self.assertIn("source=constrained_central_correction_device_field_owner", solver)
        self.assertIn("gogny_large_gpu_field_runtime_is_active", gogny)
        self.assertIn("(.Not. gogny_large_gpu_field_runtime_is_active())", gogny)

        repaired_field_gate = solver.split(
            "constrained_d1s_local_field_device_repaired_active = &",
            1,
        )[1].split(
            "constrained_d1s_local_field_device_active = constrained_d1s_local_field_device_unsafe_active .Or. &",
            1,
        )[0]
        for guard in (
            "hfb998_constrained_local_field_device_is_enabled()",
            "hfb1014_constrained_local_field_owner_repair_is_enabled()",
            "(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())",
            "hfb1009_constrained_initial_rkak_bootstrap_is_enabled()",
            "get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_no_tau",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "C_Associated(d_vn_persist)",
        ):
            with self.subTest(field_guard=guard):
                self.assertIn(guard, repaired_field_gate)

        repaired_pack_gate = solver.split(
            "constrained_local_field_device_pack_repaired_active = &",
            1,
        )[1].split(
            "constrained_local_field_device_pack_active = constrained_local_field_device_pack_unsafe_active .Or. &",
            1,
        )[0]
        for guard in (
            "hfb1014_constrained_local_field_owner_repair_is_enabled()",
            "(.Not. hfb998_constrained_local_field_device_unsafe_ok_is_enabled())",
            "hfb1009_constrained_initial_rkak_bootstrap_is_enabled()",
            "get_densit_host_mirror_mode() == densit_host_mirror_d1s_local_no_tau",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "gogny_large_gpu_field_runtime_is_active()",
            "Trim(gogny_last_field_source_label) == 'device_constrained_local_field'",
        ):
            with self.subTest(pack_guard=guard):
                self.assertIn(guard, repaired_pack_gate)

        hfb1014_env = checker.split(
            "def hfb1014_constrained_local_field_owner_repair_env() -> dict[str, str]:",
            1,
        )[1].split("\n\ndef ", 1)[0]
        self.assertIn("env = hfb1009_constrained_initial_rkak_bootstrap_env()", hfb1014_env)
        self.assertIn('env[HFB1014_ENV_KEY] = "1"', hfb1014_env)
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", hfb1014_env)
        self.assertNotIn("HFBTHO_GOGNY_FIELD_SHADOW", hfb1014_env)
        self.assertIn("--hfb1014-constrained-local-field-owner-repair-stack", checker)
        self.assertIn("validate_hfb1014_audit", checker)
        self.assertIn("allow_constrained_device_field=True", checker)

    def test_hfb1015_constrained_quadrupole_correction_device_is_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        gpu_bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        stub = (CODE / "hfbtho_gpu_abi.inc").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(
            encoding="utf-8", errors="ignore"
        )
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE"
            )
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn(
            "hfb1015_constrained_quadrupole_correction_device_enabled = .False.",
            utilities,
        )
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE'",
            utilities,
        )
        self.assertIn("hfb1015_constrained_quadrupole_correction_device_is_enabled", solver)
        self.assertIn("constrained_d1s_quadrupole_correction_device_active = &", solver)
        quadrupole_gate = solver.split(
            "constrained_d1s_quadrupole_correction_device_active = &",
            1,
        )[1].split("If(gogny_large_gpu_field_shadow_in_range(iiter)) Then", 1)[0]
        for guard in (
            "constrained_d1s_local_field_device_repaired_active",
            "hfb1015_constrained_quadrupole_correction_device_is_enabled()",
            "(numberCons == 1)",
            "(.Not. neck_constraints)",
            "(multLambda(1) == 2)",
            "gpu_state_mesh_is_ready()",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, quadrupole_gate)

        self.assertIn("gpu_state_apply_constrained_quadrupole_field_correction(multLag(2))", solver)
        self.assertIn("[HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE]", solver)
        self.assertIn("source=device_quadrupole_correction_no_vector_upload", solver)
        self.assertIn("Abs(-multLag(2) * (two*z*z - rrr) / 100.0_pr)", solver)
        self.assertIn("gpu_apply_constrained_quadrupole_field_correction", gpu_bridge)
        self.assertIn("gpu_state_apply_constrained_quadrupole_field_correction", gpu_state)
        self.assertIn("field.constrained_quadrupole_correction_device", gpu_state)
        self.assertIn("k_apply_constrained_quadrupole_field_correction", kernels)
        self.assertIn("double q2 = __dmul_rn(0.01", kernels)
        self.assertIn("double correction = __dmul_rn(-mult_lag2, q2);", kernels)
        self.assertIn("gpu_apply_constrained_quadrupole_field_correction", stub)

        hfb1015_env = checker.split(
            "def hfb1015_constrained_quadrupole_correction_device_env() -> dict[str, str]:",
            1,
        )[1].split("\n\ndef ", 1)[0]
        self.assertIn("env = hfb1014_constrained_local_field_owner_repair_env()", hfb1015_env)
        self.assertIn('env[HFB1015_ENV_KEY] = "1"', hfb1015_env)
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", hfb1015_env)
        self.assertNotIn("HFBTHO_GOGNY_FIELD_SHADOW", hfb1015_env)
        self.assertIn("--hfb1015-constrained-quadrupole-correction-device-stack", checker)
        self.assertIn("validate_hfb1015_audit", checker)
        self.assertIn('count_audit_label(run_log, "field.constrained_central_correction_shadow")', checker)
        self.assertIn("field.constrained_quadrupole_correction_device", checker)

    def test_hfb1016_constrained_finite_range_jx_csr_is_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        checker = (ROOT / "tools" / "check_constrained_gogny_gpu.py").read_text(
            encoding="utf-8", errors="ignore"
        )
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR"
            )
        }

        self.assertEqual(policy_statuses, {"validation-opt-in"})
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR'",
            utilities,
        )
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_is_enabled", solver)
        self.assertIn(
            "constrained_finite_range_jx_csr_active = constrained_finite_range_jx_packet_active .And. &",
            solver,
        )
        self.assertIn("hfb1016_constrained_finite_range_jx_csr_is_enabled()", solver)
        self.assertIn(
            "fr_jx_packet_success = (fr_jx_packet_info == 0_C_Int .Or. fr_jx_packet_info == 1016_C_Int)",
            solver,
        )
        self.assertIn(
            "If(constrained_finite_range_jx_csr_active .And. fr_jx_packet_info == 1016_C_Int) Then",
            solver,
        )
        self.assertIn("[HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR]", solver)

        self.assertNotIn("hfb1016_constrained_finite_range_jx_csr_enabled_c", reductions)
        self.assertNotIn('getenv("HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR")', reductions)
        self.assertIn("Integer(C_Int), Value :: nb, nbx, ndx, nt, ld_rk, nnz, request_csr", bridge)
        self.assertIn("Merge(1_C_Int, 0_C_Int, constrained_finite_range_jx_csr_active)", solver)
        self.assertIn("d_jx_row_ptr_cached", reductions)
        self.assertIn("d_jx_basis_block_cached", reductions)
        self.assertIn("d_jx_basis_local_cached", reductions)
        self.assertIn("jx_cache_csr_layout", reductions)
        self.assertIn("jx_cache_csr_ready", reductions)
        self.assertIn("gpu_jx_fill_csr_metadata_int", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all_csr", reductions)
        self.assertIn("const bool build_csr = request_csr != 0;", reductions)
        self.assertIn("const bool use_csr = build_csr && jx_cache_csr_ready &&", reductions)
        self.assertIn("if (use_csr) *info = 1016;", reductions)
        self.assertIn("const bool build_csr = false;", reductions)

        hfb1016_env = checker.split(
            "def hfb1016_constrained_finite_range_jx_csr_env() -> dict[str, str]:",
            1,
        )[1].split("\n\ndef ", 1)[0]
        self.assertIn("env = hfb1015_constrained_quadrupole_correction_device_env()", hfb1016_env)
        self.assertIn('env[HFB1016_ENV_KEY] = "1"', hfb1016_env)
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", hfb1016_env)
        self.assertNotIn("HFBTHO_GOGNY_FIELD_SHADOW", hfb1016_env)
        self.assertIn("--hfb1016-constrained-finite-range-jx-csr-stack", checker)
        self.assertIn("validate_hfb1016_audit", checker)
        self.assertIn(
            "if hfb1016_markers != hfb1007_markers:",
            checker,
        )

    def test_rkak_full_column_build_avoids_per_block_device_sync(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        full_column_checked = kernels.split(
            "static int gpu_build_rkak_into_full_checked_impl(", 1
        )[1].split("int gpu_build_rkak_into_full_checked(", 1)[0]
        full_column = kernels.split("void gpu_build_rkak_into_full(", 1)[1].split(
            "int gpu_build_rkak_into_full_cpu_arith_checked", 1
        )[0]
        full_column_cpu = kernels.split("void gpu_build_rkak_into_full_cpu_arith(", 1)[1].split(
            "void gpu_trace_rkak_contrib", 1
        )[0]
        self.assertIn("k_build_rkak_into_full<<<blocks, threads>>>", full_column_checked)
        self.assertIn("cudaGetLastError()", full_column_checked)
        self.assertNotIn("cudaDeviceSynchronize", full_column_checked)
        self.assertNotIn("cudaStreamSynchronize", full_column_checked)
        self.assertIn("gpu_build_rkak_into_full_checked(", full_column)
        self.assertIn("gpu_build_rkak_into_full_cpu_arith_checked(", full_column_cpu)
        self.assertNotIn("cudaDeviceSynchronize", full_column)
        self.assertNotIn("cudaDeviceSynchronize", full_column_cpu)

    def test_gogny_serial_kernel_requires_checked_final_stream_sync(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        serial = launch.split(
            "gogny_serial_completion_latch serial_completion", 1
        )[1]
        sync = serial.index(
            "cudaError_t serial_sync_error = cudaStreamSynchronize(0);"
        )
        publish = serial.rindex("*launch_status = 1;")
        self.assertEqual(serial.count("cudaStreamSynchronize(0)"), 1)
        self.assertLess(sync, publish)
        self.assertIn(
            "gogny_serial_latch_first_error(\n"
            "        &serial_completion, serial_sync_error",
            serial[sync:publish],
        )
        self.assertNotIn(
            "cudaError_t serial_sync_error = cudaDeviceSynchronize();",
            serial,
        )

    def test_large_promoted_gogny_phase2_compact_is_guarded(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split("static int hfb943_large_phase2_compact_enabled()", 1)[1].split(
            "static int hfb342_phase2_deterministic_enabled", 1
        )[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", helper)
        self.assertIn("HFBTHO_HFB943_LARGE_PHASE2_COMPACT_DISABLE", helper)
        self.assertIn("(void)field_requested; (void)promoted_requested;", helper)
        self.assertIn("hfb943_large_phase2_compact_env_enabled = !disabled", helper)
        self.assertIn("hfb943_large_phase2_compact_enabled() && icou == 0 && n_coul == 0 && nzx > 12", launch)
        self.assertIn(
            "hfb329_phase2_compact_enabled() || use_large_promoted_phase2_compact",
            launch,
        )

    def test_gogny_phase1_compact_probe_is_default_off(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split("static int hfb956_phase1_compact_enabled()", 1)[1].split(
            "static int hfb959_phase2_term_cache_enabled", 1
        )[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        self.assertIn("HFBTHO_HFB956_PHASE1_COMPACT", helper)
        self.assertIn("hfb956_phase1_compact_env_enabled = (env != NULL", helper)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)
        self.assertIn("hfb956_phase1_compact_enabled() &&", launch)
        self.assertNotIn("use_large_promoted_phase1_compact", launch)
        self.assertIn("ensure_gogny_phase1_compact_cache(nttx, n_rlx_cutoff, d_nrr, d_nll, d_noo)", launch)
        self.assertIn("k_phase1_zrho_compact<<<", launch)

    def test_gogny_phase2_term_cache_probe_has_default_on_large_helper(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split("static int hfb959_phase2_term_cache_enabled()", 1)[1].split(
            "static int hfb959_large_phase2_term_cache_enabled", 1
        )[0]
        promoted_helper = kernels.split("static int hfb959_large_phase2_term_cache_enabled()", 1)[1].split(
            "static int hfb329_phase2_compact_enabled", 1
        )[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        self.assertIn("HFBTHO_HFB959_PHASE2_TERM_CACHE", helper)
        self.assertIn("hfb959_phase2_term_cache_env_enabled = (env != NULL", helper)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", promoted_helper)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", promoted_helper)
        self.assertIn("HFBTHO_HFB959_PHASE2_TERM_CACHE_DISABLE", promoted_helper)
        self.assertIn("(void)field_requested; (void)promoted_requested;", promoted_helper)
        self.assertIn("hfb959_large_phase2_term_cache_env_enabled = !disabled", promoted_helper)
        self.assertIn("hfb959_large_phase2_term_cache_enabled() && icou == 0 && n_coul == 0 && nzx > 12", launch)
        self.assertIn(
            "hfb959_phase2_term_cache_enabled() ||\n"
            "         use_large_promoted_phase2_term_cache",
            launch,
        )
        self.assertIn("icou == 0 && n_coul == 0 && n_g == n_g_all", launch)
        self.assertIn("ensure_gogny_phase2_term_cache", launch)
        self.assertIn("k_phase2_gamma_termcache<<<", launch)
        self.assertIn("hfb961_pack_zbase_flags", kernels)
        self.assertIn("hfb961_unpack_zbase", kernels)
        self.assertIn("hfb961_unpack_flags", kernels)
        self.assertNotIn("d_gogny_phase2_term_flags_cached", kernels)

    def test_gogny_phase2_termcache_lanepack_probe_has_default_on_large_helper(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split("static int hfb962_phase2_termcache_lanepack_enabled()", 1)[1].split(
            "static int hfb962_large_phase2_termcache_lanepack_enabled", 1
        )[0]
        promoted_helper = kernels.split("static int hfb962_large_phase2_termcache_lanepack_enabled()", 1)[1].split(
            "static int hfb329_phase2_compact_enabled", 1
        )[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK")}
        self.assertEqual(statuses, {"validation-opt-in"})
        disable_statuses = {
            entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK_DISABLE")
        }
        self.assertEqual(disable_statuses, {"production-or-runner-mode"})
        self.assertIn("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK", helper)
        self.assertIn("hfb962_phase2_termcache_lanepack_env_enabled = (env != NULL", helper)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", promoted_helper)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", promoted_helper)
        self.assertIn("HFBTHO_HFB962_PHASE2_TERMCACHE_LANEPACK_DISABLE", promoted_helper)
        self.assertIn("(void)field_requested; (void)promoted_requested;", promoted_helper)
        self.assertIn("hfb962_large_phase2_termcache_lanepack_env_enabled = !disabled", promoted_helper)
        self.assertIn("use_large_promoted_phase2_termcache_lanepack", launch)
        self.assertIn("use_phase2_term_cache &&", launch)
        self.assertIn("hfb962_phase2_termcache_lanepack_enabled() ||", launch)
        self.assertIn("use_large_promoted_phase2_termcache_lanepack) &&", launch)
        self.assertIn("n_g == 2 && n_g_all == 2", launch)
        self.assertIn("k_phase2_gamma_termcache_lanepack<<<", launch)
        self.assertIn("blockIdx.x * (blockDim.x / 2) + (lane >> 1)", kernels)

    def test_gogny_phase2_termcache_u24_probe_is_default_off(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split("static int hfb982_phase2_termcache_u24_enabled()", 1)[1].split(
            "static int hfb972_gogny_phase_pipeline_enabled", 1
        )[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB982_PHASE2_TERMCACHE_U24")}
        self.assertEqual(statuses, {"validation-opt-in"})
        self.assertIn("HFBTHO_HFB982_PHASE2_TERMCACHE_U24", helper)
        self.assertIn("hfb982_phase2_termcache_u24_env_enabled = (env != NULL", helper)
        self.assertIn("request_phase2_termcache_u24", launch)
        self.assertIn("hfb982_phase2_termcache_u24_enabled()", launch)
        self.assertIn("hfb962_phase2_termcache_lanepack_enabled() ||", launch)
        self.assertIn("ensure_gogny_phase2_term_cache", launch)
        self.assertIn("request_phase2_termcache_u24", launch)
        self.assertIn("use_phase2_termcache_u24", launch)
        self.assertIn("k_phase2_gamma_termcache_lanepack_u24<<<", launch)
        self.assertIn("hfb982_store_u24", kernels)
        self.assertIn("status=fallback reason=overflow", kernels)

    def test_hfb1021_phase2_termcache_u24_wordpack_is_verified_default_off(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split(
            "static int hfb1021_phase2_termcache_u24_wordpack_enabled()", 1
        )[1].split("static int hfb1020_phase2_pair_delta16_census_enabled", 1)[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        ensure = kernels.split("static int ensure_gogny_phase2_term_cache(", 1)[1].split(
            "static void destroy_gogny_event_array", 1
        )[0]

        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK"
            )
        }
        self.assertEqual(statuses, {"validation-opt-in"})
        self.assertIn('getenv("HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK")', helper)
        self.assertIn("env != NULL && env[0] != '\\0' && env[0] != '0'", helper)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)

        self.assertIn("else if (request_u24_wordpack)", ensure)
        self.assertIn("request_u24 = 0;", ensure)
        self.assertIn("k_phase2_term_pack_u24_wordpack<<<", ensure)
        self.assertIn("k_phase2_term_verify_u24_wordpack<<<", ensure)
        self.assertIn("reason=roundtrip_verification", ensure)
        self.assertIn("status=fallback reason=allocation_failed", ensure)
        self.assertIn("status=fallback reason=overflow", ensure)
        self.assertIn("[GPU_ERROR] [HFB1021_PHASE2_TERMCACHE_U24_WORDPACK]", ensure)
        self.assertIn("verified_values=%lld", ensure)

        self.assertIn("request_phase2_termcache_u24_wordpack", launch)
        self.assertIn("!request_phase2_termcache_u24_wordpack", launch)
        self.assertIn("use_phase2_termcache_compact24", launch)
        self.assertIn("!use_phase2_termcache_compact24", launch)
        self.assertEqual(
            launch.count("k_phase2_gamma_termcache_lanepack_u24<<<"), 2
        )
        self.assertGreaterEqual(
            launch.count("use_phase2_termcache_u24_wordpack ? 1 : 0"), 2
        )

        self.assertIn("packed_word0 = d_word0[term]", kernels)
        self.assertIn("packed_word1 = d_word1[term]", kernels)
        self.assertIn("packed_word2 = d_word2[term]", kernels)
        self.assertIn("if (sa_eq_sb)", kernels)
        self.assertIn("if ((word2 >> 40) != 0ULL)", kernels)

    def test_hfb1022_phase2_termcache_template_intern_is_exact_default_off(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split(
            "static int hfb1022_phase2_termcache_template_intern_enabled()", 1
        )[1].split("static int hfb1020_phase2_pair_delta16_census_enabled", 1)[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        ensure = kernels.split("static int ensure_gogny_phase2_term_cache(", 1)[1].split(
            "static void destroy_gogny_event_array", 1
        )[0]
        intern = kernels.split(
            "static hfb1022_template_result hfb1022_build_phase2_template_intern(", 1
        )[1].split("static int hfb968_exclusive_scan_counts_device", 1)[0]

        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN"
            )
        }
        self.assertEqual(statuses, {"validation-opt-in"})
        self.assertIn('getenv("HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN")', helper)
        self.assertIn("env != NULL && env[0] != '\\0' && env[0] != '0'", helper)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)

        self.assertIn("int key[6]", kernels)
        for field in (
            "key[0] = ra",
            "key[1] = la",
            "key[2] = sa",
            "key[3] = rc",
            "key[4] = lc",
            "key[5] = sc",
        ):
            self.assertIn(field, intern)
        self.assertIn("qsort(h_entries", intern)
        self.assertNotIn("unordered_map", intern)
        self.assertIn("k_hfb1022_phase2_template_copy<<<", intern)
        self.assertIn("k_hfb1022_phase2_template_verify<<<", intern)
        self.assertIn("h_verified_terms != (unsigned long long)total_terms", intern)
        self.assertIn("reason=copy_or_full_verify", intern)
        self.assertIn("reason=device_allocation_failed err=%s", intern)
        self.assertIn(
            "allocation_err == cudaErrorMemoryAllocation", intern
        )
        self.assertIn(
            "recoverable_oom ? HFB1022_TEMPLATE_FALLBACK : HFB1022_TEMPLATE_FATAL",
            intern,
        )
        self.assertIn("(void)cudaGetLastError();", intern)
        self.assertIn("kind1_terms=%llu kind2_terms=%llu", intern)
        self.assertIn("verified_terms=%llu", intern)
        self.assertIn("storage_order=first_active status=active", intern)

        self.assertIn("if (request_template_intern)", ensure)
        self.assertIn("request_u24_wordpack = 0", ensure)
        self.assertIn("request_u24 = 0", ensure)
        self.assertIn("HFB1022_TEMPLATE_FATAL", ensure)
        self.assertIn("free_gogny_phase2_term_cache();", ensure)

        self.assertIn("request_phase2_termcache_template_intern", launch)
        self.assertIn("use_phase2_termcache_template_intern", launch)
        self.assertIn("!use_phase2_termcache_template_intern", launch)
        self.assertEqual(
            launch.count("use_phase2_termcache_template_intern ? 1 : 0"), 7
        )
        self.assertGreaterEqual(
            kernels.count("int2 span = d_template_spans[list_idx]"), 2
        )

    def test_hfb1023_phase2_termorder_owner_is_fail_closed_opt_in(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(
            encoding="utf-8", errors="ignore"
        )
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(
            encoding="utf-8", errors="ignore"
        )
        gogny = (CODE / "hfbtho_gogny.f90").read_text(
            encoding="utf-8", errors="ignore"
        )
        helper = kernels.split(
            "static int hfb1023_phase2_termorder_shadow_enabled()", 1
        )[1].split("static int hfb1020_phase2_pair_delta16_census_enabled", 1)[0]
        candidate = kernels.split(
            "__global__ void k_phase2_gamma_termcache_lanepack_termorder_owner(", 1
        )[1].split("__global__ void k_hfb1023_compare_phase2_fields", 1)[0]
        compare = kernels.split(
            "__global__ void k_hfb1023_compare_phase2_fields(", 1
        )[1].split("__global__ void k_phase2_gamma_termcache_lanepack_u24", 1)[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        lifecycle = kernels.split(
            "static void hfb1023_free_phase2_shadow_buffers()", 1
        )[1].split("static void free_gogny_phase2_compact_cache", 1)[0]

        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW"
            )
        }
        self.assertEqual(statuses, {"audit-telemetry"})
        owner_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER"
            )
        }
        self.assertEqual(owner_statuses, {"validation-opt-in"})
        self.assertIn(
            'getenv("HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW")', helper
        )
        self.assertIn('getenv("HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER")', helper)
        self.assertIn("hfb102x_env_exact_truthy(env)", helper)
        self.assertIn('hfb102x_env_token_equals(value, "on")', kernels)
        self.assertIn('hfb102x_env_token_equals(value, ".true.")', kernels)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)

        self.assertIn(
            "unsigned int pair_mask = __activemask() & (3u << (lane & ~1));",
            candidate,
        )
        self.assertGreaterEqual(candidate.count("__shfl_xor_sync"), 6)
        self.assertGreaterEqual(candidate.count("__dadd_rn"), 12)
        self.assertNotIn("atomicAdd(&d_gamma_g_", candidate)
        self.assertIn("template <bool HFB1023_VERIFY_OWNERSHIP>", kernels)
        self.assertIn("if (HFB1023_VERIFY_OWNERSHIP && ig == 0)", candidate)
        self.assertIn("atomicCAS(&d_owner_slots[idx_gamma]", candidate)
        self.assertIn("d_gamma_g_dir[idx_gamma] = gamma_n_sum", candidate)

        self.assertIn("__double_as_longlong(prod[index])", compare)
        self.assertIn("__double_as_longlong(shadow[index])", compare)
        self.assertIn("atomicAdd(&d_verify_stats[4], 1ULL)", compare)
        self.assertIn("hfb1023_free_phase2_shadow_buffers();", lifecycle)
        self.assertIn("duplicate_claims=%llu mismatches=%llu", lifecycle)
        self.assertIn("stats[0] == expected_pair_count", lifecycle)
        self.assertIn("stats[1] == expected_term_count", lifecycle)
        self.assertIn("stats[2] == expected_claims", lifecycle)

        self.assertIn("hfb1023_phase2_termorder_envelope", launch)
        self.assertIn("!use_phase2_termcache_compact24", launch)
        self.assertIn("!use_phase2_termcache_template_intern", launch)
        self.assertIn("!request_phase2_termcache_u24_wordpack", launch)
        self.assertIn("!request_phase2_termcache_template_intern", launch)
        self.assertIn("!hfb377_phase2_shadow_env_enabled", launch)
        self.assertIn("!hfb343_zrho_trace_env_enabled", launch)
        self.assertEqual(
            launch.count(
                "k_phase2_gamma_termcache_lanepack_termorder_owner<true><<<"
            ),
            2,
        )
        self.assertEqual(
            launch.count(
                "k_phase2_gamma_termcache_lanepack_termorder_owner<false><<<"
            ),
            2,
        )
        self.assertIn("owner_shadow_conflict", launch)
        self.assertIn("ownership_census_or_dispatch_mismatch", kernels)
        self.assertIn("hfb1024_ensure_phase2_kind_census(", launch)
        self.assertIn("HFB1024_CENSUS_ZERO_PAIRS] != 0ULL", launch)
        self.assertIn("census[HFB1024_CENSUS_VISITED_PAIRS]", lifecycle)
        self.assertIn("census[HFB1024_CENSUS_OWNER_CLAIMS]", lifecycle)
        self.assertIn("census_epoch=%llu", lifecycle)
        self.assertIn("request_hfb1023_phase2_termorder_production", launch)
        self.assertIn("!use_hfb1023_phase2_termorder_shadow", launch)
        self.assertEqual(launch.count("hfb1023_verify_phase2_shadow("), 2)
        self.assertIn(
            "Integer(C_Int), Intent(Out) :: hfb1023_owner_status, hfb1024_owner_status",
            bridge,
        )
        self.assertIn(
            "hfb1023_owner_status = Merge(-1_C_Int, 0_C_Int, hfb1023_owner_requested)",
            gogny,
        )
        self.assertIn("If(hfb1023_owner_status < 0_C_Int) Then", gogny)
        self.assertIn("reason=gpu_field_path_unavailable", gogny)
        self.assertIn("reason=gpu_build_unavailable", gogny)
        self.assertIn("reason=malformed_environment_value", gogny)

    def test_hfb1024_kind2_zero_direct_shadow_and_owner_fail_closed(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(
            encoding="utf-8", errors="ignore"
        )
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(
            encoding="utf-8", errors="ignore"
        )
        gogny = (CODE / "hfbtho_gogny.f90").read_text(
            encoding="utf-8", errors="ignore"
        )
        helper = kernels.split(
            "static int hfb1024_phase2_kind2_zero_direct_shadow_enabled", 1
        )[1].split("static int hfb1020_phase2_pair_delta16_census_enabled", 1)[0]
        candidate = kernels.split(
            "template <bool HFB1024_PRUNE_KIND2_ZERO_DIRECT>", 1
        )[1].split("/* HFB1023 validation candidate.", 1)[0]
        census = kernels.split(
            "__global__ void k_hfb1024_phase2_kind_census(", 1
        )[1].split("static int gogny_coulomb_values_cached", 1)[0]
        lifecycle = kernels.split(
            "static void hfb1023_free_phase2_shadow_buffers()", 1
        )[1].split("static void free_gogny_phase2_compact_cache", 1)[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]

        shadow_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW"
            )
        }
        iter_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW_ITER"
            )
        }
        self.assertEqual(shadow_statuses, {"audit-telemetry"})
        self.assertEqual(iter_statuses, {"audit-telemetry"})
        self.assertIn(
            'getenv("HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW")',
            helper,
        )
        self.assertIn(
            'getenv("HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW_ITER")',
            helper,
        )
        self.assertIn(
            'getenv("HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER")',
            helper,
        )
        self.assertIn("hfb102x_env_exact_truthy(env)", helper)

        self.assertEqual(
            candidate.count(
                "if (!HFB1024_PRUNE_KIND2_ZERO_DIRECT || kind != 2)"
            ),
            2,
        )
        self.assertNotIn("gamma_n_inc !=", candidate)
        self.assertNotIn("gamma_p_inc !=", candidate)
        self.assertEqual(candidate.count("atomicAdd(&d_gamma_g_dir"), 2)
        self.assertEqual(candidate.count("atomicAdd(&d_gamma_g_exc"), 2)
        self.assertEqual(candidate.count("atomicAdd(&d_delta_g_dir"), 2)
        self.assertIn("blockDim.x < 2", candidate)

        self.assertIn("d_pair_offsets", census)
        self.assertIn("d_active_ita", census)
        self.assertIn("atomicCAS(&d_owner_slots[idx_gamma]", census)
        self.assertIn("HFB1024_CENSUS_DUPLICATE_CLAIMS", census)
        self.assertIn("HFB1024_CENSUS_PAIR_DISPATCH_ERRORS", census)
        self.assertIn("stats[HFB1024_CENSUS_EXEC_KIND2_TERMS]", lifecycle)
        self.assertIn("stats_prefix_nonzero == 0ULL", lifecycle)
        self.assertIn("hfb1024_phase2_kind_census_fatal_cached = 0", lifecycle)
        self.assertIn("int* rejected_state, int require_owner_slots", lifecycle)

        self.assertEqual(
            launch.count("k_phase2_gamma_termcache_lanepack<<<"), 2
        )
        self.assertEqual(
            launch.count("k_hfb1024_phase2_gamma_kind2_zero_direct<<<"), 4
        )
        self.assertIn("hfb1024_phase2_kind2_zero_direct_envelope", launch)
        self.assertIn("dim3 block_p2(32, 1, 1)", launch)
        self.assertIn("!request_phase2_termcache_u24", launch)
        self.assertIn("!request_phase2_termcache_u24_wordpack", launch)
        self.assertIn("!request_phase2_termcache_template_intern", launch)
        self.assertIn("!hfb377_phase2_shadow_env_enabled", launch)
        self.assertIn("!hfb343_zrho_trace_env_enabled", launch)
        self.assertIn("!request_hfb1024_phase2_kind2_zero_direct_shadow", launch)
        self.assertIn("hfb1024_phase2_kind2_zero_direct_owner_envelope", launch)
        self.assertIn(
            "Logical :: hfb1023_owner_requested, hfb1024_owner_requested", gogny
        )
        self.assertIn("reason=gpu_field_path_unavailable", gogny)
        self.assertIn("reason=gpu_field_device_pointers_unavailable", gogny)
        self.assertIn("host_pair_partition_hash", lifecycle)
        self.assertIn("census_key.gamma_stride = gamma_stride", lifecycle)
        self.assertIn("census_key.gamma_elems = gamma_elems", lifecycle)
        self.assertIn("census_key.pointers[7] = d_id", lifecycle)
        self.assertIn("census_key.pointers[8] = d_ia", lifecycle)
        self.assertIn("memcmp(&census_key", lifecycle)
        self.assertIn("!request_hfb979_phase_graph", launch)
        self.assertIn("reason=owner_shadow_conflict", launch)
        self.assertIn("reason=pipeline_prepare_failed", launch)
        self.assertIn("reason=candidate_launch_failed path=pipeline", launch)
        self.assertIn("reason=candidate_launch_failed path=serial", launch)
        self.assertIn("int* hfb1024_owner_status", launch)
        self.assertIn("? -1 : 0", launch)
        self.assertEqual(
            launch.count("hfb1024_owner_canonical_launches += 1ULL"), 2
        )
        self.assertEqual(
            launch.count("hfb1024_finish_phase2_kind2_zero_direct_owner("), 2
        )
        self.assertIn('iteration, "pipeline"', launch)
        self.assertIn('iteration, "serial"', launch)
        self.assertIn("cudaStreamSynchronize(0)", launch)
        self.assertIn("canonical_launches == 0ULL", lifecycle)
        self.assertIn("launches=%llu/%llu pairs=%llu/%llu", lifecycle)
        self.assertIn("*owner_status = 1", lifecycle)
        self.assertIn("HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER", kernels)
        self.assertIn(
            "Integer(C_Int), Intent(Out) :: hfb1023_owner_status, hfb1024_owner_status",
            bridge,
        )
        self.assertIn(
            "hfb1024_owner_status = Merge(-1_C_Int, 0_C_Int, hfb1024_owner_requested)",
            gogny,
        )
        owner_guard = gogny.index("If(hfb1024_owner_status < 0_C_Int) Then")
        owner_stop = gogny.index(
            "Error Stop 'HFB1024 phase2 kind2 zero-direct owner failed closed'",
            owner_guard,
        )
        pack_start = gogny.index("gogny_pack_status = gpu_pack_brout_checked", owner_guard)
        self.assertLess(
            owner_guard,
            owner_stop,
        )
        self.assertLess(owner_stop, pack_start)
        self.assertEqual(
            launch.count(
                "hfb1024_verify_phase2_kind2_zero_direct_shadow("
            ),
            2,
        )

    def test_hfb1020_pair_delta16_census_is_read_only_and_term_cache_fails_closed(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        helper = kernels.split(
            "static int hfb1020_phase2_pair_delta16_census_enabled()", 1
        )[1].split("static int hfb972_gogny_phase_pipeline_enabled", 1)[0]
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        ensure = kernels.split("static int ensure_gogny_phase2_term_cache(", 1)[1].split(
            "static void destroy_gogny_event_array", 1
        )[0]
        census = kernels.split(
            "static hfb1020_pair_delta16_census_result hfb1020_report_phase2_pair_delta16_census(",
            1,
        )[1].split("static int hfb968_exclusive_scan_counts_device", 1)[0]
        scan = kernels.split("static int hfb968_exclusive_scan_counts_device", 1)[1].split(
            "static int ensure_gogny_phase2_compact_cache", 1
        )[0]

        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries(
                "HFBTHO_HFB1020_PHASE2_PAIR_DELTA16_CENSUS"
            )
        }
        self.assertEqual(statuses, {"audit-telemetry"})
        self.assertIn('getenv("HFBTHO_HFB1020_PHASE2_PAIR_DELTA16_CENSUS")', helper)
        self.assertIn("hfb1020_phase2_pair_delta16_census_env_enabled =", helper)
        self.assertNotIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", helper)

        self.assertIn("unsigned long long hfb959_count_terms_for_pair", kernels)
        self.assertIn("hfb959_atomic_add_capped_u64", kernels)
        self.assertIn("d_total_terms_checked", ensure)
        self.assertIn("h_total_terms_checked > (unsigned long long)INT_MAX", ensure)
        self.assertIn("reason=term_count_overflow", ensure)
        self.assertIn("reason=term_count_scan_mismatch", ensure)
        self.assertIn("hfb959_radial_index_in_bounds", kernels)
        self.assertIn("max_vr_idx, d_stats", ensure)
        self.assertIn("reason=radial_index_bounds", ensure)
        self.assertIn("gogny_phase2_term_max_vr_idx_cached == max_vr_idx", ensure)
        self.assertIn("max_vr_idx, request_phase2_termcache_u24", launch)

        self.assertIn("k_hfb1020_phase2_pair_delta16_census", kernels)
        self.assertIn("UINT_MAX - (unsigned int)active_idx", kernels)
        self.assertIn("active_idx == 0 && begin != 0", kernels)
        self.assertIn("active_idx == total_active - 1 && end != total_terms", kernels)
        self.assertEqual(kernels.count("[HFB1020_PHASE2_PAIR_DELTA16_CENSUS]"), 1)
        self.assertIn("HFB1020_CENSUS_UNAVAILABLE = 0", kernels)
        self.assertIn("HFB1020_CENSUS_COMPLETE = 1", kernels)
        self.assertIn("HFB1020_CENSUS_FATAL_CUDA = -1", kernels)
        self.assertIn(
            "hfb1020_pair_delta16_census_result result = HFB1020_CENSUS_UNAVAILABLE;",
            census,
        )
        self.assertIn('reason = "kernel_launch_failed";', census)
        self.assertIn('reason = "kernel_sync_failed";', census)
        self.assertEqual(census.count("result = HFB1020_CENSUS_FATAL_CUDA;"), 2)
        self.assertEqual(census.count("result = HFB1020_CENSUS_COMPLETE;"), 1)
        self.assertIn('reason = "stats_allocation_failed";', census)
        self.assertIn('reason = "stats_zero_failed";', census)
        self.assertIn('reason = "stats_copy_failed";', census)
        self.assertIn("return result;", census)

        self.assertIn("const long long n_blocks_wide =", scan)
        self.assertIn("(long long)n + (long long)scan_block - 1LL", scan)
        self.assertIn("n_blocks_wide > (long long)INT_MAX", scan)
        self.assertIn("SIZE_MAX / sizeof(int)", scan)
        self.assertIn("int n_blocks = (int)n_blocks_wide;", scan)
        self.assertNotIn("n + scan_block - 1) / scan_block", scan)

        census_call = ensure.index("hfb1020_report_phase2_pair_delta16_census(")
        u24_pack = ensure.index("if (request_u24)")
        self.assertLess(census_call, u24_pack)
        fatal_census = ensure.split(
            "if (census_result == HFB1020_CENSUS_FATAL_CUDA)", 1
        )[1].split("gogny_phase2_term_u24_requested_cached", 1)[0]
        self.assertIn("free_gogny_phase2_term_cache();", fatal_census)
        self.assertIn("return 0;", fatal_census)
        self.assertIn("[GPU_ERROR]", fatal_census)
        self.assertIn("reason=fatal_cuda_execution", fatal_census)
        for field in (
            "max_span=%llu,%llu,%llu,%llu,%llu,%llu",
            "worst_pair=%d,%d,%d,%d,%d,%d",
            "overflow_pairs=%llu",
            "overflow_channels=%llu",
            "invalid_values=%llu",
            "invalid_offset_pairs=%llu",
            "status=%s reason=%s",
        ):
            with self.subTest(marker_field=field):
                self.assertIn(field, kernels)

        self.assertNotIn("k_phase2_gamma_termcache_lanepack_delta16", kernels)
        self.assertNotIn("use_phase2_pair_delta16", launch)

    def test_compact_gogny_skips_empty_z_pairs_without_trace_shadow(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        self.assertIn("compact_active_count = h_gogny_phase2_pair_counts_cached[pair_index]", launch)
        self.assertIn("compact_active_count <= 0", launch)
        self.assertIn("!use_hfb343_zrho_trace && !use_hfb377_phase2_shadow", launch)
        self.assertIn("cudaEventRecord(gogny_phase2_end_events[pair_index], 0)", launch)
        self.assertIn("continue;", launch)

    def test_gpu_stage_errors_fail_closed_by_default(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        iter_body = solver.split("Subroutine iter(lpr,history)", 1)[1].split(
            "End Subroutine iter", 1
        )[0]
        self.assertIn("Call gpu_debug_last_error(1_C_Int, gpu_stage_ierr)", iter_body)
        for stage in ("post_diag", "post_expect", "post_field", "post_gamdel"):
            with self.subTest(stage=stage):
                prefix, block = iter_body.split(
                    f"gpu_stage_error_report(iiter, '{stage}'", 1
                )
                guarded_block = prefix.rsplit("#if(USE_GPU==1)", 1)[1]
                self.assertIn(
                    "If(gpu_runtime_policy_allows_gpu()) Then",
                    guarded_block,
                )
                block = block.split("#endif", 1)[0]
                self.assertIn("If(gpu_stage_ierr /= 0_C_Int) Then", block)
                self.assertIn("ierror_flag = ierror_flag + 1", block)
                self.assertIn("STOP: CUDA error after", block)
                self.assertIn("Return", block)

    def test_finite_range_cpu_fallback_does_not_seed_dead_device_brout(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        fallback_seed = solver.split("gamdel.brout_cpu_fallback", 1)[0].rsplit(
            "If(used_cpu_pack_fallback", 1
        )[1]
        self.assertIn("(.Not. finite_range)", fallback_seed)
        self.assertIn("gpu_copy_matrix_h2d_checked( &", fallback_seed)
        self.assertIn("Int(Size(brout), C_Int), 1_C_Int, brout, Main_State%d_brout", fallback_seed)

    def test_cpu_pack_field_mirror_is_shadow_only_and_audited(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        post_cpu_pack = solver.split("7778 continue", 1)[1].split(
            "If(finite_range .And. wel_file_read_attempted", 1
        )[0]
        field_sync = state.split("Subroutine gpu_state_sync_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_field_arrays", 1
        )[0]
        compact_field_sync = state.split("Subroutine gpu_state_sync_d1s_compact_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_field_arrays", 1
        )[0]
        compact_no_pair_sync = state.split("Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1
        )[0]
        self.assertIn("(numberCons == 0) .And. do_brpack_shadow", post_cpu_pack)
        self.assertNotIn("If(do_brpack_shadow) Then", post_cpu_pack)
        self.assertIn("Call gpu_transfer_audit_begin(audit_t0)", field_sync)
        self.assertIn("'state.field_arrays', 'H2D'", field_sync)
        self.assertIn("densit_host_mirror_d1s_local = 4_ipr", (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("densit_host_mirror_d1s_local_no_tau = 5_ipr", (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("host_mirror_mode == densit_host_mirror_d1s_local", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("host_mirror_mode == densit_host_mirror_d1s_local_no_tau", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("Use UNEDF, Only : CpV0", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("d1s_local_pairing_inactive", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("(CpV0(0) == zero) .And. (CpV0(1) == zero)", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn(
            "gpu_max_abs_matrix_checked(2_C_Int * c_nghl, d_aka_persist, aka_max_abs)",
            (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"),
        )
        self.assertIn("'densit.aka_max_abs', 'D2H'", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("If(aka_max_abs == zero) Then", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("void gpu_max_abs_matrix", (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("gpu_max_abs_matrix", (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("tau = zero", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("dro = zero", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("nablar = zero", (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore"))
        self.assertIn("compact_d1s_field_sync_active = finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("((.Not. coulomb_gaussian) .And. (icou == 0))", solver)
        self.assertIn("coulomb_gaussian .And. (icou == -4) .And. hfb581_d1s_tail_mirror_none_active(iiter)", solver)
        self.assertIn("d1s_nocoul_local_density_mirror_active = basis == 1 .And. finite_range", solver)
        self.assertIn("Else If(d1s_nocoul_local_density_mirror_active) Then", solver)
        self.assertIn("d1s_nocoul_no_tau_kinetic_active = d1s_nocoul_local_density_mirror_active", solver)
        self.assertIn(
            "(hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_active(iiter)) .And. &",
            solver,
        )
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_d1s_local_no_tau)", solver)
        self.assertIn("If((.Not. gpu_expect_takeover_active) .And. &", solver)
        self.assertIn("(coulg_d1s_no_tau_kinetic_active .Or. d1s_nocoul_no_tau_kinetic_active .Or. &", solver)
        self.assertIn("(hfb659_ro_only_spin_device_active .Or. force_family_ro_dj_density_active) .And. densit_gpu_success) Then", solver)
        self.assertIn("compact_d1s_no_pair_field_sync_active = compact_d1s_field_sync_active .And.", solver)
        self.assertIn("(CpV0(0) == zero) .And. (CpV0(1) == zero)", solver)
        self.assertIn("Call gpu_state_sync_d1s_compact_no_pair_field_arrays(vn, vp, vsn, vsp, vhbn, vhbp, Crdj(0), Crdj(1), &", solver)
        self.assertIn("Call gpu_state_sync_d1s_compact_field_arrays(vn, vp, dvn, dvp, vsn, vsp, vhbn, vhbp, &", solver)
        self.assertIn("'state.field_arrays_d1s_compact', 'H2D'", compact_field_sync)
        self.assertIn("publish_vhb_seed = .False.", compact_field_sync)
        self.assertIn("publish_vhb_seed = .True.", compact_field_sync)
        self.assertIn("transfer_bytes = transfer_bytes + Int(c_nghl, i8) * 2_i8 * 8_i8", compact_field_sync)
        self.assertIn("d1s_compact_vhb_seeded", compact_field_sync)
        self.assertIn("Int(c_nghl, i8) * 6_i8 * 8_i8", compact_field_sync)
        self.assertIn("gpu_unpack_d1s_compact_fields_checked", compact_field_sync)
        self.assertIn("d_d1s_compact_field_bulk_persist", compact_field_sync)
        self.assertNotIn("Call gpu_zero_matrix(c_nghl, 1_C_INT, d_vrn_persist)", compact_field_sync)
        self.assertNotIn("h_vrn", compact_field_sync)
        self.assertIn("audit_label = 'state.field_arrays_d1s_compact_no_pair'", compact_no_pair_sync)
        self.assertIn("Call gpu_transfer_audit_end(Trim(audit_label), 'H2D', transfer_bytes", compact_no_pair_sync)
        self.assertIn("publish_vhb_seed = .True.", compact_no_pair_sync)
        self.assertIn("transfer_bytes = transfer_bytes + Int(c_nghl, i8) * 2_i8 * 8_i8", compact_no_pair_sync)
        self.assertIn("Int(c_nghl, i8) * 4_i8 * 8_i8", compact_no_pair_sync)
        self.assertIn("gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_dvn_persist)", compact_no_pair_sync)
        self.assertIn("gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_dvp_persist)", compact_no_pair_sync)
        self.assertNotIn("h_dvn", compact_no_pair_sync)
        self.assertNotIn("h_dvp", compact_no_pair_sync)

    def test_hfb580_d1s_tail_device_field_refresh_is_default_off_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB580_D1S_TAIL_DEVICE_FIELD", policy)
        self.assertIn("hfb580_d1s_tail_device_field_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB580_D1S_TAIL_DEVICE_FIELD", utilities)
        self.assertIn("HFBTHO_HFB580_D1S_TAIL_DEVICE_FIELD_START", utilities)
        self.assertIn("hfb580_d1s_tail_device_field_start = 40_ipr", utilities)
        self.assertIn("hfb580_d1s_tail_device_field_active", utilities)
        self.assertIn("hfb580_d1s_tail_device_field_is_enabled", solver)
        self.assertIn("hfb580_d1s_tail_device_field_active(iiter)", solver)
        self.assertIn("hfb556_coulgauss_field_tail_cpu_active(iiter)", solver)
        self.assertIn("compact_d1s_no_pair_field_sync_active .And. hfb580_d1s_tail_device_field_active(iiter)", solver)
        self.assertIn("gpu_state_density_buffers_ready()", solver)
        self.assertIn("field_launch_status = gpu_launch_field_skyrme_d1s_no_pair_compact_checked", solver)
        self.assertIn("field_commit_status = gpu_default_stream_synchronize_checked()", solver)
        self.assertIn("gogny_large_gpu_field_shadow_in_range(iiter)", solver)
        self.assertIn("hfb580_vn", solver)
        self.assertIn("hfb580_vhbp", solver)
        self.assertIn("Call set_gogny_large_gpu_field_runtime_active(.True.)", solver)
        self.assertIn("[HFB580_D1S_TAIL_DEVICE_FIELD]", solver)

    def test_hfb581_d1s_tail_mirror_none_probe_is_default_off_and_coupled_to_field_owner(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB581_D1S_TAIL_MIRROR_NONE", policy)
        self.assertIn("hfb581_d1s_tail_mirror_none_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB581_D1S_TAIL_MIRROR_NONE_START", utilities)
        self.assertIn("hfb581_d1s_tail_mirror_none_start = 35_ipr", utilities)
        self.assertIn("hfb581_d1s_tail_mirror_none_active", utilities)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter)", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_none)", solver)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_none", solver)
        self.assertIn("hfb581_d1s_tail_mirror_none_field_active", solver)
        self.assertIn("coulomb_gaussian .And. (icou == -4) .And. hfb581_d1s_tail_mirror_none_active(iiter)", solver)
        self.assertIn("(.Not. coulomb_gaussian) .And. (icou == 0) .And. &", solver)
        self.assertIn("hfb312_d1s_compact_no_pair_field_active", solver)
        self.assertIn("large_gogny_gpu_field_active = large_gogny_gpu_field_active .Or. hfb581_d1s_tail_mirror_none_field_active", solver)
        self.assertIn("[HFB581_D1S_TAIL_MIRROR_NONE]", solver)

    def test_hfb642_d1s_device_field_host_pack_probe_preserves_cpu_pack_order(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB642_D1S_TAIL_DEVICE_FIELD_HOST_PACK", policy)
        self.assertIn("hfb642_d1s_tail_device_field_host_pack_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB642_D1S_TAIL_DEVICE_FIELD_HOST_PACK", utilities)
        self.assertIn("hfb642_d1s_tail_device_field_host_pack_is_enabled", solver)
        self.assertIn("If(hfb642_d1s_tail_device_field_host_pack_is_enabled()) Then", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vn_persist, vn)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vp_persist, vp)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vsn_persist, vsn)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vsp_persist, vsp)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vhbn_persist, vhbn)", solver)
        self.assertIn("Call gpu_get_matrix_d2h(c_nghl, 1_C_INT, d_vhbp_persist, vhbp)", solver)
        self.assertIn("state.field_arrays_d1s_no_pair_host_pack", solver)
        self.assertIn("field.d1s_no_pair_host_pack", solver)
        self.assertIn("dvn = zero", solver)
        self.assertIn("dvp = zero", solver)
        self.assertIn("vSZFIn = zero", solver)
        self.assertIn("vSFIRp = zero", solver)
        self.assertIn("source=field_device_to_host_cpu_pack_order", solver)
        self.assertIn("source=gamdel_cpu_pack_gogny_order", solver)
        self.assertIn("source=device_gogny_gpu_broyden_bridge", solver)
        self.assertIn("hfb642_host_pack_device_broyden_bridge", solver)
        self.assertIn("used_cpu_pack_fallback = .True.", solver)
        self.assertIn("goto 7779", solver)
        self.assertIn("[HFB642_D1S_TAIL_DEVICE_FIELD_HOST_PACK]", solver)

    def test_hfb643_d1s_cpu_order_pack_probe_is_default_off_and_device_resident(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        pack = (CODE / "hfbtho_gpu_pack_skyrme.cu").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB643_D1S_TAIL_CPU_ORDER_PACK", policy)
        self.assertIn("hfb643_d1s_tail_cpu_order_pack_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB643_D1S_TAIL_CPU_ORDER_PACK", utilities)
        self.assertIn("hfb643_d1s_tail_cpu_order_pack_is_enabled", solver)
        self.assertIn("hfb643_d1s_tail_cpu_order_pack_active", solver)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter)", solver)
        self.assertIn("hfb556_coulgauss_field_tail_cpu_active(iiter)", solver)
        self.assertIn("gogny_large_gpu_field_runtime_is_active()", solver)
        self.assertIn("pack_launch_status = gpu_launch_pack_skyrme_cpu_order_checked", solver)
        self.assertIn("If(pack_launch_status /= 1_C_Int) Goto 7767", solver)
        self.assertIn("[HFB643_D1S_TAIL_CPU_ORDER_PACK]", solver)
        self.assertIn('Bind(C, Name="gpu_launch_pack_skyrme_cpu_order")', bridge)
        self.assertIn("__global__ void k_pack_skyrme_cpu_order", pack)
        self.assertIn("__dadd_rn", pack)
        self.assertIn("__dmul_rn", pack)
        self.assertIn("k_pack_skyrme_cpu_order<<<nbx, 1>>>", pack)
        self.assertIn("for (int ihil = 1; ihil <= nghl; ++ihil)", pack)
        self.assertIn("for (int N1 = 1; N1 <= nd; ++N1)", pack)
        self.assertIn("for (int N2 = 1; N2 <= N1; ++N2)", pack)

    def test_hfb704_d1s_compensated_pack_probe_is_default_off(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        pack = (CODE / "hfbtho_gpu_pack_skyrme.cu").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB704_D1S_TAIL_COMPENSATED_PACK", policy)
        self.assertIn("hfb704_d1s_tail_compensated_pack_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB704_D1S_TAIL_COMPENSATED_PACK", utilities)
        self.assertIn("hfb704_d1s_tail_compensated_pack_is_enabled", solver)
        self.assertIn("hfb704_d1s_tail_compensated_pack_active", solver)
        self.assertIn("coulomb_gaussian .And. (icou == -4)", solver)
        self.assertIn("pack_launch_status = gpu_launch_pack_skyrme_compensated_checked", solver)
        self.assertIn("If(pack_launch_status /= 1_C_Int) Goto 7767", solver)
        self.assertIn("[HFB704_D1S_TAIL_COMPENSATED_PACK]", solver)
        self.assertIn('Bind(C, Name="gpu_launch_pack_skyrme_compensated")', bridge)
        self.assertIn("__global__ void k_pack_skyrme_compensated", pack)
        self.assertIn("__device__ __forceinline__ void kahan_add", pack)
        self.assertIn("k_pack_skyrme_compensated<<<blocks, threads>>>", pack)

    def test_hfb644_d1s_pack_equivalence_trace_is_default_off_and_selected_lane(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB644_D1S_PACK_EQUIV_TRACE", policy)
        self.assertIn("hfb644_pack_equiv_enabled = .False.", solver)
        self.assertIn("hfb644_d1s_pack_equiv_trace_active", solver)
        self.assertIn("hfb644_d1s_pack_equiv_trace_idx", solver)
        self.assertIn("hfb644_pack_index_map", solver)
        self.assertIn("hfb644_d1s_no_pair_pack_equiv_report", solver)
        self.assertIn("[HFB644_D1S_PACK_EQUIV_TRACE]", solver)
        self.assertIn("hfb644.d1s_pack_equiv.fields", solver)
        self.assertIn("hfb644.d1s_pack_equiv.brout", solver)
        self.assertIn("hfb644.d1s_pack_equiv.rk_pair", solver)
        self.assertIn("HFBTHO_HFB644_D1S_PACK_EQUIV_TRACE(_START|_END|_IDX)?", policy)
        self.assertIn("hfb643_d1s_tail_cpu_order_pack_active", solver)

    def test_hfb645_d1s_pack_equivalence_scan_is_default_off_and_reuses_field_snapshot(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB645_D1S_PACK_EQUIV_SCAN", policy)
        self.assertIn("HFBTHO_HFB645_D1S_PACK_EQUIV_SCAN(_START|_END)?", policy)
        self.assertIn("hfb645_pack_equiv_scan_enabled = .False.", solver)
        self.assertIn("hfb645_d1s_pack_equiv_scan_active", solver)
        self.assertIn("hfb645_d1s_pack_equiv_scan_points", solver)
        self.assertIn("default_offsets(4) = (/ 1_ipr, 326_ipr, 328_ipr, 1018_ipr /)", solver)
        self.assertIn("candidate = lane * nhhdim + default_offsets(p)", solver)
        self.assertIn("hfb645_scan_active = hfb645_d1s_pack_equiv_scan_active(iiter)", solver)
        self.assertIn("Call hfb645_d1s_pack_equiv_scan_points", solver)
        self.assertIn("hfb644_point_count > 0", solver)
        self.assertIn("hfb644.d1s_pack_equiv.fields", solver)
        self.assertIn("hfb644_dvn", solver)
        self.assertIn("hfb644_dvp", solver)

    def test_hfb613_gpu_field_scalar_packet_is_cached(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("Subroutine gpu_state_sync_field_scalars", state)
        self.assertIn("field_scalars_cache_valid", state)
        self.assertIn("field_scalars_cache(32)", state)
        self.assertIn("Any(scalar_packet /= field_scalars_cache)", state)
        self.assertIn("'field.scalars', 'H2D'", state)
        self.assertIn("scalar_packet(18) = 0.0_pr", state)
        self.assertIn("scalar_packet(19) = 0.0_pr", state)
        self.assertNotIn("If(compact_no_pair_active) Then", state)
        self.assertIn("field_scalars_cache_valid = .False.", state)
        self.assertIn("field_scalars_cache = scalar_packet", state)
        self.assertIn("Call gpu_state_sync_field_scalars(gpu_scalars, &", solver)
        self.assertIn(
            "hfb312_d1s_compact_no_pair_field_active .Or. hfb768_force_family_compact_field_active",
            solver,
        )
        self.assertIn(
            "Call gpu_state_sync_field_scalars(field_scalars, .True., success=field_scalars_sync_success)",
            solver,
        )
        for call in re.findall(
            r"(?is)call\s+gpu_state_sync_field_scalars\s*\((.*?)\)", solver
        ):
            self.assertIn("success=", call.lower())

    def test_hfb582_d1s_final_mirror_none_probe_composes_with_hfb581_and_gpu_expect(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB582_D1S_FINAL_MIRROR_NONE", policy)
        self.assertIn("hfb582_d1s_final_mirror_none_enabled = .False.", utilities)
        self.assertIn("hfb582_d1s_final_mirror_none_is_enabled", utilities)
        self.assertIn("hfb582_d1s_final_mirror_none_is_enabled", solver)
        self.assertIn("lpr .And. hfb582_d1s_final_mirror_none_is_enabled()", solver)
        self.assertIn("coulg_expect_takeover_active", solver)
        self.assertIn("[HFB582_D1S_FINAL_MIRROR_NONE]", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_none)", solver)

    def test_hfb584_d1s_tail_final_brin_d2d_composes_with_hfb581_and_hfb582(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")

        self.assertIn("HFBTHO_HFB584_D1S_TAIL_FINAL_BRIN_D2D", policy)
        self.assertIn("hfb584_d1s_tail_final_brin_d2d_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB584_D1S_TAIL_FINAL_BRIN_D2D", utilities)
        self.assertIn("hfb584_d1s_tail_final_brin_d2d_is_enabled", utilities)
        self.assertIn("hfb584_d1s_tail_final_brin_d2d_is_enabled", solver)
        self.assertIn("device_no_mixing_final_canonical_hfb584_brin", solver)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter)", solver)
        self.assertIn("hfb582_d1s_final_mirror_none_is_enabled()", solver)
        self.assertIn("hfb556_coulgauss_field_tail_cpu_active(iiter)", solver)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .And. &", solver)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled() .And. &", solver)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()", solver)
        self.assertIn("[HFB584_D1S_TAIL_FINAL_BRIN_D2D]", solver)
        self.assertIn(
            "Call gpu_brin_publish_d2d_transaction(Main_State%d_brout, Size(brin, Kind=i8), &",
            solver,
        )
        self.assertIn("'gamdel.brout_no_mixing', brout_mirror_success", solver)

    def test_hfb595_d1s_late_tail_chain_is_source_default_and_opt_out(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB595_D1S_LATE_TAIL_DEFAULT")
        }

        self.assertIn("hfb595_d1s_late_tail_default_enabled = .True.", utilities)
        self.assertIn("HFBTHO_HFB595_D1S_LATE_TAIL_DEFAULT", utilities)
        self.assertIn("hfb595_d1s_late_tail_default_is_enabled()", utilities)
        self.assertIn("hfb580_d1s_tail_device_field_enabled .Or. &", utilities)
        self.assertIn("hfb581_d1s_tail_mirror_none_enabled .Or. &", utilities)
        self.assertIn("hfb582_d1s_final_mirror_none_enabled .Or. &", utilities)
        self.assertIn("hfb584_d1s_tail_final_brin_d2d_enabled .Or. &", utilities)
        self.assertIn("hfb594_icoum4_final_packet_default_is_enabled", solver)
        self.assertIn("hfb594_icoum4_final_packet_default_is_enabled())", solver)
        self.assertIn("production-or-runner-mode", policy_statuses)

    def test_hfb596_d1s_residual_tail_gate_updates_from_iteration_driver(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB596_D1S_RESIDUAL_TAIL_DEFAULT")
        }

        self.assertIn("hfb596_d1s_residual_tail_default_enabled = .True.", utilities)
        self.assertIn("hfb596_d1s_residual_tail_min_iter = 32_ipr", utilities)
        self.assertIn("hfb596_d1s_residual_tail_threshold = 1.0e-6_pr", utilities)
        self.assertIn("HFBTHO_HFB596_D1S_RESIDUAL_TAIL_THRESHOLD", utilities)
        self.assertIn("HFBTHO_HFB596_D1S_RESIDUAL_TAIL_MIN_ITER", utilities)
        self.assertIn("hfb596_d1s_residual_tail_min_iter < 32_ipr", utilities)
        self.assertIn("earlier than the validated residual-tail boundary 32", utilities)
        self.assertIn("hfb595_d1s_late_tail_default_is_enabled()", utilities)
        self.assertIn("hfb596_d1s_residual_tail_default_active(iteration)", utilities)
        self.assertIn("hfb596_d1s_residual_tail_default_update(iiter, si)", solver)
        self.assertIn("hfb596_d1s_residual_tail_default_update", solver)
        self.assertIn("production-or-runner-mode", policy_statuses)

    def test_hfb670_small_nocoul_residual_tail_is_scoped_to_nocoul(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL")
        }

        self.assertIn("hfb670_small_nocoul_residual_tail_enabled = .True.", utilities)
        self.assertIn("hfb670_small_nocoul_residual_tail_min_iter = 31_ipr", utilities)
        self.assertIn("HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_MIN_ITER", utilities)
        self.assertIn("HFBTHO_HFB670_SMALL_NOCOUL_RESIDUAL_TAIL_THRESHOLD", utilities)
        self.assertIn("hfb670_small_nocoul_residual_tail_min_iter < 31_ipr", utilities)
        self.assertIn("validated no-Coulomb boundary 31", utilities)
        self.assertIn("hfb670_small_nocoul_residual_tail_active(iiter)", solver)
        self.assertIn("hfb670_small_nocoul_residual_tail_now", solver)
        self.assertIn("(hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_now) .And. &", solver)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_active(iiter)", solver)
        self.assertIn("production-or-runner-mode", policy_statuses)

    def test_hfb604_d1s_early_tail_takeover_requires_unsafe_override(self) -> None:
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK")
        }

        self.assertIn("HFBTHO_HFB604_D1S_UNSAFE_EARLY_TAIL_OK", utilities)
        self.assertIn("hfb604_d1s_unsafe_early_tail_ok = .False.", utilities)
        self.assertIn("hfb604_d1s_unsafe_early_tail_ok_is_enabled()", utilities)
        self.assertIn("hfb604_d1s_early_tail_probe_guarded()", utilities)
        self.assertIn("If(guarded_start < 35_ipr .And. (.Not. hfb604_d1s_unsafe_early_tail_ok_is_enabled()))", utilities)
        self.assertIn("hfb556_safe_tail_start = 12_ipr", utilities)
        self.assertIn("hfb556_coulgauss_tail_cpu_start > hfb556_safe_tail_start", utilities)
        self.assertIn("[HFB604_D1S_EARLY_TAIL_GUARD]", utilities)
        self.assertIn("(.Not. hfb604_d1s_early_tail_probe_guarded())", utilities)
        self.assertIn("hfb596_d1s_residual_tail_default_active(iteration)", utilities)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb585_gogny_constants_copy_is_revision_cached(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        copy_body = gogny.split("Subroutine gpu_copy_gogny_constants(success)", 1)[1].split(
            "End Subroutine gpu_copy_gogny_constants", 1
        )[0]
        invalidate_body = kernels.split(
            'extern "C" void gpu_invalidate_gogny_basis_metadata_caches()', 1
        )[1].split("void gpu_gogny_kernel_scratch_finalize", 1)[0]
        gpu_free_body = kernels.split("void gpu_free(void* ptr)", 1)[1].split(
            "void gpu_allocate_pinned_double", 1
        )[0]
        pointer_owner_body = kernels.split(
            "static int gogny_basis_metadata_caches_reference_pointer(const void* ptr) {", 1
        )[1].split("static int hfb314_gogny_profile_enabled", 1)[0]

        self.assertIn("gogny_gpu_constants_host_revision", gogny)
        self.assertIn("gogny_gpu_constants_copied_revision", gogny)
        self.assertIn("gogny_gpu_constants_copied_revision = -1", gogny)
        self.assertIn("gogny_gpu_constants_host_revision = gogny_gpu_constants_host_revision + 1", gogny)
        self.assertIn("constants_resident = C_Associated(Main_State%d_nz)", gogny)
        self.assertIn(
            "If((.Not. block_residual_broyden_constant_reseed) .And. constants_resident .And. &",
            gogny,
        )
        self.assertIn("gogny_gpu_constants_copied_revision == gogny_gpu_constants_host_revision", gogny)
        self.assertIn("gogny_gpu_constants_nzx == nzx", gogny)
        self.assertIn("gogny_gpu_constants_copied_revision = gogny_gpu_constants_host_revision", gogny)
        self.assertEqual(
            gogny.count("Call gpu_replace_gogny_integer_constant(sz, nz, Main_State%d_nz, &"),
            1,
        )
        self.assertEqual(
            gogny.count("Call gpu_replace_gogny_integer_constant(sz, id, Main_State%d_id, &"),
            1,
        )
        replace_integer_body = gogny.split(
            "Subroutine gpu_replace_gogny_integer_constant", 1
        )[1].split("End Subroutine gpu_replace_gogny_integer_constant", 1)[0]
        self.assertIn("gpu_copy_integers_h2d_checked", replace_integer_body)
        self.assertIn("If(operation_status /= 1_C_Int) Then", replace_integer_body)
        self.assertIn(
            'Bind(C, Name="gpu_invalidate_gogny_basis_metadata_caches")', bridge
        )
        self.assertNotIn("Call gpu_invalidate_gogny_basis_metadata_caches()", copy_body)
        self.assertIn(
            "gogny_basis_metadata_caches_reference_pointer(ptr)", gpu_free_body
        )
        self.assertLess(
            gpu_free_body.index("gpu_invalidate_gogny_basis_metadata_caches();"),
            gpu_free_body.index("cudaFree(ptr)"),
        )
        for owner_pointer in (
            "gogny_phase1_compact_d_nrr_cached",
            "gogny_phase1_compact_d_nll_cached",
            "gogny_phase1_compact_d_noo_cached",
            "gogny_phase2_compact_d_nz_cached",
            "gogny_phase2_compact_d_nr_cached",
            "gogny_phase2_compact_d_nl_cached",
            "gogny_phase2_compact_d_ns_cached",
            "gogny_phase2_compact_d_ib_zrls_cached",
            "gogny_phase2_term_d_NBlock_cached",
        ):
            self.assertIn(owner_pointer, pointer_owner_body)
        self.assertIn("hfb979_phase_graph_key_cached.ptrs[i] == ptr", pointer_owner_body)
        self.assertLess(
            invalidate_body.index("free_hfb979_gogny_phase_graph();"),
            invalidate_body.index("free_gogny_phase1_compact_cache();"),
        )
        self.assertLess(
            invalidate_body.index("free_gogny_phase1_compact_cache();"),
            invalidate_body.index("free_gogny_phase2_compact_cache();"),
        )
        phase2_free = kernels.split("static void free_gogny_phase2_compact_cache()", 1)[1].split(
            "__global__ void k_phase1_compact_count_serial", 1
        )[0]
        self.assertIn("free_gogny_phase2_term_cache();", phase2_free)

    def test_hfb587_gpu_gogny_zero_path_has_no_device_debug_exc_count(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        self.assertNotIn("d_exc_count", gogny)
        self.assertNotIn("d_exc_count", bridge.split("Subroutine gpu_zero_gogny_fields", 1)[1].split(
            "End Subroutine gpu_zero_gogny_fields", 1
        )[0])
        self.assertNotIn("d_exc_count", kernels.split("void gpu_zero_gogny_fields(", 1)[1].split(
            "void gpu_zero_integers(", 1
        )[0])
        self.assertIn("* 6_i8 * 8_i8", gogny)

    def test_hfb588_d1s_no_pair_bulk_unpack_fuses_inactive_field_zeroes(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        sync = state.split("Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1
        )[0]
        bulk_branch = sync.split("If(hfb564_d1s_no_pair_field_bulk_is_enabled()) Then", 1)[1].split(
            "Else", 1
        )[0]
        fallback_zero_branch = sync.split("If(.Not. hfb564_d1s_no_pair_field_bulk_is_enabled()) Then", 1)[1]

        self.assertIn("d_dvn_persist, d_dvp_persist, d_vrn_persist, d_vrp_persist", bulk_branch)
        self.assertIn("d_vSZFIn_persist, d_vSFIZn_persist, d_vSRFIn_persist", bulk_branch)
        self.assertNotIn("Call gpu_zero_matrix", bulk_branch)
        self.assertIn("gpu_zero_matrix_checked(c_nghl, 1_C_INT, d_dvn_persist)", fallback_zero_branch)
        self.assertIn("If(op_status /= 1_C_INT) Goto 900", fallback_zero_branch)
        self.assertIn("d_vSZFIp, d_vSFIZp, d_vSRFIp, d_vSFIRp", bridge)
        self.assertIn("d_dvn[idx] = 0.0;", kernels)
        self.assertIn("d_vSFIRp[idx] = 0.0;", kernels)

    def test_hfb589_d1s_compact_unpack_fuses_inactive_field_zeroes(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        sync = state.split("Subroutine gpu_state_sync_d1s_compact_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_field_arrays", 1
        )[0]
        self.assertIn("d_d1s_compact_field_bulk_persist", state)
        self.assertIn("Call gpu_state_ensure_d1s_compact_field_host_packet(6_ipr*Size(h_vn))", sync)
        self.assertIn("gpu_copy_matrix_h2d_async_checked(c_nghl, 6_C_INT, &", sync)
        self.assertIn("gpu_unpack_d1s_compact_fields_checked", sync)
        self.assertNotIn("Call gpu_zero_matrix", sync)
        self.assertIn("gpu_allocate_matrices_checked(c_nghl, 6_C_INT, d_d1s_compact_field_bulk_persist)", sync)
        self.assertIn("Subroutine gpu_unpack_d1s_compact_fields", bridge)
        self.assertIn("void gpu_unpack_d1s_compact_fields", kernels)
        self.assertIn("d_dvn[idx] = d_packet[2 * nghl + idx];", kernels)
        self.assertIn("d_vSFIRp[idx] = 0.0;", kernels)

    def test_hfb590_packet_scratch_buffers_are_lazy_allocated(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        ensure = state.split("Subroutine gpu_state_ensure_capacity", 1)[1].split(
            "End Subroutine gpu_state_ensure_capacity", 1
        )[0]
        no_pair_sync = state.split("Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1
        )[0]
        compact_sync = state.split("Subroutine gpu_state_sync_d1s_compact_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_field_arrays", 1
        )[0]
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertNotIn("d_d1s_ro_dj_mirror_persist)", ensure)
        self.assertNotIn("d_d1s_compact_field_bulk_persist)", ensure)
        self.assertNotIn("d_d1s_no_pair_field_bulk_persist)", ensure)
        self.assertIn("bytes_total = Int(nghl, i8) * 50_i8 * 8_i8", ensure)
        self.assertIn(
            "gpu_allocate_matrices_checked(c_nghl, 4_C_Int, d_d1s_ro_dj_mirror_persist)",
            densit,
        )
        self.assertIn("gpu_allocate_matrices_checked(c_nghl, 6_C_INT, d_d1s_compact_field_bulk_persist)", compact_sync)
        self.assertIn("gpu_allocate_matrices_checked(c_nghl, 2_C_INT, d_d1s_no_pair_field_bulk_persist)", no_pair_sync)
        self.assertIn("gpu_allocate_matrices_checked(c_nghl, 4_C_INT, d_d1s_no_pair_field_bulk_persist)", no_pair_sync)

    def test_hfb591_d1s_boundary_packets_use_pinned_host_staging(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("Subroutine gpu_allocate_pinned_double", bridge)
        self.assertIn("void gpu_allocate_pinned_double", kernels)
        self.assertIn("cudaHostAlloc", kernels)
        self.assertIn("cudaFreeHost", kernels)
        self.assertIn("ensure_d1s_ro_dj_bulk_mirror_host_packet", densit)
        self.assertIn("Call gpu_allocate_pinned_double(Int(nvalues, C_INT), d1s_ro_dj_bulk_mirror_host_ptr)", densit)
        self.assertIn("Call C_F_POINTER(d1s_ro_dj_bulk_mirror_host_ptr, d1s_ro_dj_bulk_mirror_host", densit)
        self.assertIn("d1s_ro_dj_bulk_mirror_fallback", densit)
        self.assertIn("d1s_density_mirror_host_nvalues", densit)
        self.assertNotIn("d1s_ro_dj_bulk_mirror_nghl", densit)
        self.assertNotIn("nvalues / 4_ipr", densit)
        self.assertIn("Call ensure_d1s_ro_dj_bulk_mirror_host_packet(2_ipr*nghl)", densit)
        self.assertIn("gpu_get_matrix_d2h_checked(c_nghl, 2_C_Int, &", densit)
        self.assertIn("d_ro_persist, d1s_ro_dj_bulk_mirror_host", densit)
        self.assertIn("gpu_state_ensure_d1s_compact_field_host_packet", state)
        self.assertIn("gpu_state_ensure_d1s_no_pair_field_host_packet", state)
        self.assertIn("Call gpu_free_pinned_double(d1s_compact_field_bulk_host_ptr)", state)
        self.assertIn("Call gpu_free_pinned_double(d1s_no_pair_field_bulk_host_ptr)", state)

    def test_hfb627_qp_structure_pair_upload_keeps_fallback(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("gpu_copy_qp_structure_pair_h2d", bridge)
        self.assertIn("gpu_copy_qp_structure_pair_h2d", state)
        self.assertIn("k_unpack_qp_structure_pair", kernels)
        self.assertIn('"H2D", "qp.K_struct_pair"', kernels)
        self.assertIn("free_qp_structure_pair_cache()", kernels)
        self.assertIn("cudaHostAlloc((void**)&h_qp_structure_pair_packet", kernels)
        self.assertIn("cudaFreeHost(h_qp_structure_pair_packet)", kernels)
        self.assertIn("struct_pair_status == 0_C_INT", state)
        self.assertIn("Trim(label_base)//'.Kpwi'", state)
        self.assertIn("Trim(label_base)//'.Kqp'", state)

    def test_hfb592_d1s_compact_field_packets_enqueue_async_h2d_safely(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        compact_sync = state.split("Subroutine gpu_state_sync_d1s_compact_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_field_arrays", 1
        )[0]
        no_pair_sync = state.split("Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1
        )[0]
        compact_ensure = state.split("Subroutine gpu_state_ensure_d1s_compact_field_host_packet", 1)[1].split(
            "End Subroutine gpu_state_ensure_d1s_compact_field_host_packet", 1
        )[0]
        no_pair_ensure = state.split("Subroutine gpu_state_ensure_d1s_no_pair_field_host_packet", 1)[1].split(
            "End Subroutine gpu_state_ensure_d1s_no_pair_field_host_packet", 1
        )[0]
        free_state = state.split(
            "Subroutine gpu_state_free(preserve_density_publication, success)", 1
        )[1].split(
            "End Subroutine gpu_state_free", 1
        )[0]

        self.assertIn("Subroutine gpu_copy_matrix_h2d_async", bridge)
        self.assertIn("Subroutine gpu_default_stream_synchronize", bridge)
        self.assertIn("void gpu_copy_matrix_h2d_async", kernels)
        self.assertIn("gpu_kernel_transfer_audit_enabled_c()", kernels)
        self.assertIn("cudaMemcpy(d_ptr, h_ptr, size, cudaMemcpyHostToDevice)", kernels)
        self.assertIn("cudaMemcpyAsync", kernels)
        self.assertIn("void gpu_default_stream_synchronize", kernels)
        self.assertIn("cudaStreamSynchronize(0)", kernels)
        self.assertIn("gpu_transfer_audit_enabled", state)
        self.assertIn("gpu_copy_matrix_h2d_async_checked(c_nghl, 6_C_INT, &", compact_sync)
        self.assertIn("d1s_compact_field_bulk_async_pending = .True.", compact_sync)
        self.assertIn("gpu_copy_matrix_h2d_async_checked(c_nghl, 2_C_INT, &", no_pair_sync)
        self.assertIn("gpu_copy_matrix_h2d_async_checked(c_nghl, 4_C_INT, &", no_pair_sync)
        self.assertIn("d1s_no_pair_field_bulk_async_pending = .True.", no_pair_sync)
        self.assertIn("If(d1s_compact_field_bulk_async_pending) Then", compact_ensure)
        self.assertIn("If(d1s_no_pair_field_bulk_async_pending) Then", no_pair_ensure)
        self.assertIn("Call gpu_default_stream_synchronize()", compact_ensure)
        self.assertIn("Call gpu_default_stream_synchronize()", no_pair_ensure)
        self.assertIn("If(d1s_compact_field_bulk_async_pending) Then", free_state)
        self.assertIn("If(d1s_no_pair_field_bulk_async_pending) Then", free_state)

    def test_hfb614_d1s_vhb_constants_seed_on_device_with_fallback(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        compact_sync = state.split("Subroutine gpu_state_sync_d1s_compact_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_field_arrays", 1
        )[0]
        no_pair_sync = state.split("Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1)[1].split(
            "End Subroutine gpu_state_sync_d1s_compact_no_pair_field_arrays", 1
        )[0]
        const_check = state.split("Logical Function d1s_vhb_arrays_are_constant", 1)[1].split(
            "End Function d1s_vhb_arrays_are_constant", 1
        )[0]

        self.assertIn("Subroutine gpu_seed_vhb_constants", bridge)
        self.assertIn('Bind(C, Name="gpu_seed_vhb_constants")', bridge)
        self.assertIn("void gpu_seed_vhb_constants", kernels)
        self.assertIn("k_seed_vhb_constants<<<blocks, threads>>>", kernels)
        self.assertIn("gpu_seed_vhb_constants_checked(c_nghl", compact_sync)
        self.assertIn("gpu_seed_vhb_constants_checked(c_nghl", no_pair_sync)
        self.assertIn("Maxval(Abs(h_vhbn - h_vhbn(1))) <= vhbn_tol", const_check)
        self.assertIn("Maxval(Abs(h_vhbp - h_vhbp(1))) <= vhbp_tol", const_check)
        for sync in (compact_sync, no_pair_sync):
            with self.subTest(sync="compact" if sync is compact_sync else "no_pair"):
                self.assertIn("publish_vhb_seed = .True.", sync)
                self.assertIn("gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbn", sync)
                self.assertIn("gpu_copy_matrix_h2d_checked(c_nghl, 1_C_INT, h_vhbp", sync)
                self.assertIn(
                    "transfer_bytes = transfer_bytes + Int(c_nghl, i8) * 2_i8 * 8_i8",
                    sync,
                )
                self.assertIn("If(publish_vhb_seed) d1s_compact_vhb_seeded = .True.", sync)
        self.assertIn(
            "Call gpu_transfer_audit_end('state.field_arrays_d1s_compact', 'H2D', transfer_bytes",
            compact_sync,
        )
        self.assertIn("Call gpu_transfer_audit_end(Trim(audit_label), 'H2D', transfer_bytes", no_pair_sync)

    def test_hfb593_d1s_field_density_power_is_single_source(self) -> None:
        field = (CODE / "hfbtho_gpu_field.cu").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        kernel = field.split("__global__ void k_field_skyrme(", 1)[1].split(
            "__global__ void k_field_skyrme_rn_probe(", 1
        )[0]
        local_edf = reductions.split("__global__ void k_expect_local_edf_reductions(", 1)[1].split(
            "__global__ void k_expect_ro_scalar_reductions", 1
        )[0]

        self.assertEqual(kernel.count("pow(RHO_0, sigma)"), 1)
        self.assertIn("double rho0_sigma = pow(RHO_0, sigma);", kernel)
        self.assertIn("double Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;", kernel)
        self.assertIn("double Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;", kernel)
        self.assertIn("double Urhorho_0_1 = sigma * Cdrho0 * rho0_sigma / (RHO_0 + eps);", kernel)
        self.assertIn("double Urhorho_1_1 = sigma * Cdrho1 * rho0_sigma / (RHO_0 + eps);", kernel)
        self.assertNotIn("__dadd_rn", kernel)
        self.assertNotIn("__dmul_rn", kernel)
        self.assertNotIn("__ddiv_rn", kernel)
        self.assertEqual(local_edf.count("pow(RHO_0, sigma)"), 1)
        self.assertIn("double rho0_sigma = pow(RHO_0, sigma);", local_edf)
        self.assertIn("double Urhorho_0_0 = Crho0 + Cdrho0 * rho0_sigma;", local_edf)
        self.assertIn("double Urhorho_1_0 = Crho1 + Cdrho1 * rho0_sigma;", local_edf)

    def test_hfb598_d1s_compact_no_pair_device_field_matches_host_contract(self) -> None:
        field = (CODE / "hfbtho_gpu_field.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernel = field.split("__global__ void k_field_skyrme(", 1)[1].split(
            "__global__ void k_field_skyrme_rn_probe(", 1
        )[0]

        self.assertIn("gpu_launch_field_skyrme_d1s_no_pair_compact", field)
        self.assertIn('Bind(C, Name="gpu_launch_field_skyrme_d1s_no_pair_compact")', bridge)
        self.assertIn("int compact_no_pair", kernel)
        self.assertIn("double tau_n = compact_no_pair ? 0.0 : d_tau[in];", kernel)
        self.assertIn("double dro_n = compact_no_pair ? 0.0 : d_dro[in];", kernel)
        self.assertIn("double aka_n = compact_no_pair ? 0.0 : d_aka[in];", kernel)
        self.assertIn("double dj_n = d_dj[in]; double dj_p = d_dj[ip];", kernel)
        self.assertIn("if (compact_no_pair) {", kernel)
        self.assertIn("pUDr1 = 0.0;", kernel)
        self.assertIn("pUDr2 = 0.0;", kernel)
        self.assertIn("hfb312_d1s_compact_no_pair_field_active", solver)
        self.assertIn("hfb662_small_nocoul_compact_field_active", solver)
        self.assertIn(
            "Else If(hfb312_d1s_compact_no_pair_field_active) Then\n"
            "             field_launch_status = gpu_launch_field_skyrme_d1s_no_pair_compact_checked",
            solver,
        )
        self.assertIn("field_launch_status = gpu_launch_field_skyrme_d1s_no_pair_compact_checked", solver)

    def test_resident_field_and_pack_launches_avoid_host_sync_barriers(self) -> None:
        field = (CODE / "hfbtho_gpu_field.cu").read_text(encoding="utf-8", errors="ignore")
        pack = (CODE / "hfbtho_gpu_pack_skyrme.cu").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        field_launch = field.split("static int gpu_launch_field_skyrme_internal_checked(", 1)[1].split(
            "#define HFBTHO_FIELD_INPUT_ARGUMENTS", 1
        )[0]
        local_pack_launch = pack.split("int gpu_launch_pack_skyrme_checked(", 1)[1].split(
            "void gpu_launch_pack_skyrme(", 1
        )[0]
        gogny_pack_launch = kernels.split("int gpu_pack_brout_checked(", 1)[1].split(
            "void gpu_pack_brout(", 1
        )[0]
        self.assertIn("k_field_skyrme<<<blocks, threads>>>", field_launch)
        self.assertIn("cudaGetLastError()", field_launch)
        self.assertNotIn("cudaDeviceSynchronize()", field_launch)
        self.assertIn("density-independent tensor couplings contribute to spin", field)
        self.assertNotIn("+ UJJ_0_0*J2_0", field)
        self.assertNotIn("+ UJJ_1_0*J2_1", field)
        self.assertIn("k_pack_skyrme<<<blocks, threads>>>", local_pack_launch)
        self.assertIn("cudaGetLastError()", local_pack_launch)
        self.assertNotIn("cudaDeviceSynchronize()", local_pack_launch)
        self.assertIn("k_pack_brout<<<blocks, threads>>>", gogny_pack_launch)
        self.assertIn("cudaGetLastError()", gogny_pack_launch)
        self.assertNotIn("cudaDeviceSynchronize()", gogny_pack_launch)

    def test_gogny_finite_range_pack_uses_single_owner_direct_updates(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        pack_kernel = kernels.split("__global__ void k_pack_brout(", 1)[1].split(
            "void gpu_pack_brout(", 1
        )[0]
        self.assertIn("Each triangular HFB matrix lane is owned by exactly one (ita,itc) thread", pack_kernel)
        self.assertNotIn("atomicAdd(&d_brout", pack_kernel)
        self.assertIn("d_brout[i-1]  += gamma_n;", pack_kernel)
        self.assertIn("d_brout[i1-1] += gamma_p;", pack_kernel)
        self.assertIn("d_brout[i2-1] += delta_n;", pack_kernel)
        self.assertIn("d_brout[i3-1] += delta_p;", pack_kernel)

    def test_density_sum_reuses_scratch_and_avoids_explicit_sync(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        kernel = reductions.split("__global__ void k_sum_density_columns", 1)[1].split(
            "__global__ void k_expect_basic_reductions", 1
        )[0]
        body = reductions.split("void gpu_sum_density_columns(", 1)[1].split(
            "void gpu_expect_basic_reductions", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_density_sums_cached", reductions)
        self.assertIn("d_density_sums_cached == nullptr", body)
        self.assertIn("k_finalize_density_columns", reductions)
        self.assertIn("d_density_sums_count_cached", reductions)
        self.assertNotIn("atomicAdd", kernel)
        self.assertIn("cudaGetLastError()", body)
        self.assertIn("cudaMemcpy(h_out, d_density_sums_cached", body)
        self.assertIn("memcpy(sums_out, h_out", body)
        self.assertIn("cudaFree(d_density_sums_cached)", finalizer)
        self.assertNotIn("cudaDeviceSynchronize()", body)
        self.assertNotIn("cudaFree(d_out)", body)

    def test_large_last_bound_selector_uses_scalar_insertion_path(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_qp_last_bound_zero_temp(", 1)[1].split(
            "void gpu_launch_trace_product", 1
        )[0]
        self.assertIn("LAST_BOUND_INSERT_MAX_NTH", reductions)
        self.assertIn("k_qp_last_bound_zero_temp_select_insert", reductions)
        self.assertIn("(kl <= 4096) && (nth_next <= LAST_BOUND_INSERT_MAX_NTH)", body)
        self.assertIn("last_bound_copy_bytes = (long long)(2 * sizeof(double))", body)
        self.assertIn("if (use_insert_device_select)", body)

    def test_trace_product_wrappers_reuse_cached_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        trace_body = reductions.split("void gpu_launch_trace_product(", 1)[1].split(
            "void gpu_launch_trace_product_2", 1
        )[0]
        trace2_body = reductions.split("void gpu_launch_trace_product_2(", 1)[1].split(
            "void gpu_jx_from_rkak_reductions", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_trace_product_out_cached", reductions)
        self.assertIn("static double* h_trace_product_out_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_trace_product_out_cached", reductions)
        self.assertIn("gpu_trace_product_buffers(count)", trace_body)
        self.assertIn("gpu_trace_product_buffers(count)", trace2_body)
        self.assertIn("gogny.trace_product_packet", trace_body)
        self.assertIn("gogny.trace_product2_packet", trace2_body)
        self.assertIn("gpu_trace_product_release_host_out_buffer();", finalizer)
        self.assertIn("cudaFree(d_trace_product_out_cached)", finalizer)
        for body in (trace_body, trace2_body):
            self.assertIn("cudaGetLastError()", body)
            self.assertIn("h_trace_product_out_cached", body)
            self.assertNotIn("cudaMalloc(&d_tr", body)
            self.assertNotIn("cudaFree(d_tr", body)
            self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_finite_range_traces_are_fused_into_one_kernel_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        fused_body = reductions.split("void gpu_launch_gogny_finite_range_traces(", 1)[1].split(
            "void gpu_launch_gogny_coulomb_gaussian_traces", 1
        )[0]
        finite_range_body = solver.split("! Finite range traces", 1)[1].split(
            "! Coulomb Gaussians traces", 1
        )[0]
        finite_range_gpu_body = finite_range_body.split(
            "If(gpu_state_gogny_field_publication_is_current() .And.", 1
        )[1]
        self.assertIn("const size_t count = 6;", fused_body)
        self.assertIn("gpu_trace_product_buffers(count)", fused_body)
        self.assertIn("k_gogny_finite_range_trace_packet<<<", fused_body)
        self.assertIn("6 * threads * sizeof(double)", fused_body)
        self.assertNotIn("k_trace_product<<<", fused_body)
        self.assertNotIn("k_trace_product_2<<<", fused_body)
        self.assertIn("cudaMemcpy(h_trace_product_out_cached, d_out", fused_body)
        self.assertIn("gogny.trace_finite_range_packet", fused_body)
        self.assertNotIn("cudaDeviceSynchronize()", fused_body)
        self.assertIn("Subroutine gpu_launch_gogny_finite_range_traces", bridge)
        self.assertIn("Bind(C, Name=\"gpu_launch_gogny_finite_range_traces\")", bridge)
        self.assertIn("Call gpu_launch_gogny_finite_range_traces", finite_range_gpu_body)
        self.assertNotIn("Call gpu_launch_trace_product(", finite_range_gpu_body)
        self.assertNotIn("Call gpu_launch_trace_product_2(", finite_range_gpu_body)

    def test_coulomb_gaussian_traces_are_fused_into_one_kernel_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        fused_body = reductions.split("void gpu_launch_gogny_coulomb_gaussian_traces(", 1)[1].split(
            "void gpu_launch_gogny_finite_coulomb_traces", 1
        )[0]
        coulomb_body = solver.split("! Coulomb Gaussians traces", 1)[1].split(
            "! after the integration", 1
        )[0]
        coulomb_gpu_body = coulomb_body.split(
            "Else If(gpu_state_gogny_field_publication_is_current()) Then", 1
        )[1].split("Else", 1)[0]
        self.assertIn("const size_t count = 6;", fused_body)
        self.assertIn("gpu_trace_product_buffers(count)", fused_body)
        self.assertIn("(do_dir != 0 && d_coul_g_dir == nullptr)", fused_body)
        self.assertIn("(do_exc != 0 && d_coul_g_exc == nullptr)", fused_body)
        self.assertIn("k_gogny_coulomb_gaussian_trace_packet<<<", fused_body)
        self.assertIn("6 * threads * sizeof(double)", fused_body)
        self.assertNotIn("k_trace_product<<<", fused_body)
        self.assertNotIn("k_trace_product_2<<<", fused_body)
        self.assertIn("cudaMemcpy(h_trace_product_out_cached, d_out", fused_body)
        self.assertIn("gogny.trace_coulomb_gaussian_packet", fused_body)
        self.assertNotIn("cudaDeviceSynchronize()", fused_body)
        self.assertIn("Subroutine gpu_launch_gogny_coulomb_gaussian_traces", bridge)
        self.assertIn("Bind(C, Name=\"gpu_launch_gogny_coulomb_gaussian_traces\")", bridge)
        self.assertIn("coul_trace_do_dir = Merge(1_C_Int, 0_C_Int, icou == -1 .Or. icou <= -3)", coulomb_body)
        self.assertIn("coul_trace_do_exc = Merge(1_C_Int, 0_C_Int, icou == -2 .Or. icou <= -4)", coulomb_body)
        self.assertIn("Call gpu_launch_gogny_coulomb_gaussian_traces", coulomb_body)
        self.assertNotIn("Call gpu_launch_trace_product(", coulomb_gpu_body)
        self.assertNotIn("Call gpu_launch_trace_product_2(", coulomb_gpu_body)

    def test_finite_and_coulomb_traces_share_one_kernel_packet_when_both_active(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        fused_body = reductions.split("void gpu_launch_gogny_finite_coulomb_traces(", 1)[1].split(
            "void gpu_jx_from_rkak_reductions", 1
        )[0]
        finite_range_body = solver.split("! Finite range traces", 1)[1].split(
            "! Coulomb Gaussians traces", 1
        )[0]
        coulomb_body = solver.split("! Coulomb Gaussians traces", 1)[1].split(
            "! after the integration", 1
        )[0]
        self.assertIn("const size_t count = 12;", fused_body)
        self.assertIn("gpu_trace_product_buffers(count)", fused_body)
        self.assertIn("k_gogny_finite_coulomb_trace_packet<<<", fused_body)
        self.assertIn("12 * threads * sizeof(double)", fused_body)
        self.assertNotIn("k_trace_product<<<", fused_body)
        self.assertNotIn("k_trace_product_2<<<", fused_body)
        self.assertIn("cudaMemcpy(h_trace_product_out_cached, d_out", fused_body)
        self.assertIn("gogny.trace_finite_coulomb_packet", fused_body)
        self.assertNotIn("cudaDeviceSynchronize()", fused_body)
        self.assertIn("Subroutine gpu_launch_gogny_finite_coulomb_traces", bridge)
        self.assertIn("Bind(C, Name=\"gpu_launch_gogny_finite_coulomb_traces\")", bridge)
        self.assertIn(
            "gpu_state_gogny_field_publication_is_current() .And. &\n"
            "            coulomb_gaussian .And. (.Not. expect_trace_enabled)",
            finite_range_body,
        )
        self.assertIn("Call gpu_launch_gogny_finite_coulomb_traces", finite_range_body)
        self.assertIn("gogny_finite_coulomb_trace_ready = .True.", finite_range_body)
        self.assertIn("If(gogny_finite_coulomb_trace_ready) Then", coulomb_body)
        self.assertIn("Else If(gpu_state_gogny_field_publication_is_current()) Then", coulomb_body)

    def test_expect_scalar_reductions_reuse_output_buffer(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        helper = reductions.split("static double* gpu_expect_scalar_out_buffer", 1)[1].split(
            "static int next_power_of_two_int", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        expect_body = reductions.split("void gpu_expect_ro_scalar_reductions(", 1)[1].split(
            "void gpu_expect_multipole_reductions", 1
        )[0]
        self.assertIn("static double* d_expect_scalar_out_cached", reductions)
        self.assertIn("static double* h_expect_scalar_out_cached", reductions)
        self.assertIn("d_expect_scalar_out_count_cached < count", helper)
        self.assertIn("gpu_expect_host_out_buffer((size_t)nout)", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_expect_scalar_out_cached", reductions)
        self.assertIn("cudaFreeHost(h_expect_scalar_out_cached)", reductions)
        self.assertIn("gpu_expect_release_host_out_buffer();", finalizer)
        self.assertIn("memcpy(out_vals, h_out, out_bytes)", reductions)
        self.assertIn("cudaFree(d_expect_scalar_out_cached)", finalizer)
        self.assertIn("gpu_expect_scalar_out_buffer((size_t)3 * ((size_t)blocks + 1))", expect_body)
        self.assertIn("k_finalize_expect_scalar_reductions", reductions)
        self.assertIn("gpu_expect_finalize_and_copy", reductions)
        self.assertNotIn("cudaFree(d_out)", expect_body)

    def test_expect_reduction_wrappers_reuse_scratch_and_avoid_explicit_sync(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        expect_body = reductions.split("void gpu_expect_basic_reductions(", 1)[1].split(
            "void gpu_qp_static_zero_temp_reductions", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_expect_geff_inv_cached", reductions)
        self.assertIn("static double* d_expect_local_scalars_cached", reductions)
        self.assertIn("static double* d_expect_q_units_cached", reductions)
        self.assertIn("static double* d_expect_cou_cached", reductions)
        self.assertIn("static double* d_expect_vdhartree_cached", reductions)
        self.assertIn("gpu_expect_scalar_out_buffer((size_t)10 * ((size_t)blocks + 1))", expect_body)
        self.assertIn("gpu_expect_scalar_out_buffer((size_t)n_out * ((size_t)blocks + 1))", expect_body)
        self.assertIn("gpu_expect_device_buffer(&d_expect_geff_inv_cached", expect_body)
        self.assertIn("gpu_expect_device_buffer(&d_expect_local_scalars_cached", expect_body)
        self.assertIn("gpu_expect_device_buffer(&d_expect_q_units_cached", expect_body)
        self.assertIn("gpu_expect_device_buffer(&d_expect_cou_cached", expect_body)
        self.assertIn("gpu_expect_device_buffer(&d_expect_vdhartree_cached", expect_body)
        self.assertIn("gpu_expect_finalize_and_copy", expect_body)
        self.assertIn("void gpu_expect_basic_reductions_with_deferred_norm", expect_body)
        self.assertIn("expect.basic_deferred_norm_packet", expect_body)
        self.assertIn("cudaGetLastError()", expect_body)
        self.assertIn("cudaFree(d_expect_geff_inv_cached)", finalizer)
        self.assertIn("cudaFree(d_expect_local_scalars_cached)", finalizer)
        self.assertIn("cudaFree(d_expect_q_units_cached)", finalizer)
        self.assertIn("cudaFree(d_expect_cou_cached)", finalizer)
        self.assertIn("cudaFree(d_expect_vdhartree_cached)", finalizer)
        self.assertNotIn("cudaMalloc(&d_out", expect_body)
        self.assertNotIn("cudaMalloc(&d_cou", expect_body)
        self.assertNotIn("cudaMalloc(&d_vdhartree", expect_body)
        self.assertNotIn("cudaFree(d_out)", expect_body)
        self.assertNotIn("cudaDeviceSynchronize()", expect_body)

    def test_density_normalization_scalar_packet_uses_cached_pinned_host_buffer(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("int gpu_sum_density_columns_checked(", 1)[1].split(
            "void gpu_sum_density_columns(", 1
        )[0]
        max_abs_body = reductions.split("int gpu_max_abs_matrix_checked(", 1)[1].split(
            "void gpu_max_abs_matrix(", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* h_density_scalar_out_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_density_scalar_out_cached", reductions)
        self.assertIn("cudaFreeHost(h_density_scalar_out_cached)", reductions)
        self.assertIn("gpu_density_scalar_host_out_buffer(4)", body)
        self.assertIn("h_out, d_density_sums_cached + 4 * blocks", body)
        self.assertIn("densit.normalize_sums_packet", body)
        self.assertIn("memcpy(sums_out, h_out, out_bytes)", body)
        self.assertIn("gpu_density_scalar_host_out_buffer(1)", max_abs_body)
        self.assertIn("*max_abs_out = h_out[0];", max_abs_body)
        self.assertIn("gpu_density_scalar_release_host_out_buffer();", finalizer)
        self.assertNotIn("cudaMemcpy(sums_out", body)
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_density_sum_device_normalize_removes_cpu_roundtrip_on_default_path(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("int gpu_sum_and_normalize_density_pair_checked(", 1)[1].split(
            "void gpu_sum_and_normalize_density_pair(", 1
        )[0]
        self.assertIn("Subroutine gpu_sum_and_normalize_density_pair", bridge)
        self.assertIn("gpu_sum_and_normalize_density_pair_checked", densit)
        self.assertIn("density_normalized_on_device = .True.", densit)
        self.assertIn("If(gogny_densit_point_trace) Then", densit)
        self.assertIn("If(.Not. density_normalized_on_device) Then", densit)
        self.assertIn("k_finalize_density_columns_and_norm_factors", reductions)
        self.assertIn("k_normalize_density_pair_from_device_factors", reductions)
        self.assertIn("isfinite(sd_n)", reductions)
        self.assertIn("isfinite(sd_p)", reductions)
        self.assertIn("densit.normalize_sums_device_norm_packet", body)
        self.assertLess(
            body.index("k_normalize_density_pair_from_device_factors"),
            body.index("cudaMemcpy(h_out, d_density_sums_cached + 4 * blocks"),
        )
        self.assertIn("d_density_sums_cached + 4 * blocks + 4", body)
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_hfb774_force_family_deferred_density_norm_publishes_after_expect_sync(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("density_norm_sums_deferred_valid", reductions)
        self.assertIn("void gpu_sum_and_normalize_density_pair_deferred", reductions)
        self.assertIn("void gpu_density_normalization_sums_deferred_d2h", reductions)
        self.assertIn("void gpu_expect_basic_reductions_with_deferred_norm", reductions)
        self.assertIn("void gpu_expect_fused_nocoul_reductions_with_deferred_norm", reductions)
        self.assertIn("static bool gpu_prepare_expect_local_scalars_cached", reductions)
        self.assertIn("static bool gpu_prepare_expect_q_units_cached", reductions)
        self.assertIn("void gpu_prepare_expect_local_edf_scalars", reductions)
        self.assertIn("void gpu_prepare_expect_multipole_q_units", reductions)
        self.assertIn("k_finalize_expect_basic_deferred_norm_packet", reductions)
        self.assertIn("k_append_deferred_norm_tail", reductions)
        self.assertIn("densit.normalize_sums_deferred_expect_packet", reductions)
        self.assertIn("expect.basic_deferred_norm_packet", reductions)
        self.assertIn("expect.full_deferred_norm_packet", reductions)
        self.assertNotIn("cudaMemcpy(d_out + out_offset + basic_count", reductions)
        self.assertNotIn("D2D append failed", reductions)
        self.assertIn("Subroutine gpu_sum_and_normalize_density_pair_deferred", bridge)
        self.assertIn("Subroutine gpu_density_normalization_sums_deferred_d2h", bridge)
        self.assertIn("Subroutine gpu_expect_basic_reductions_with_deferred_norm", bridge)
        self.assertIn("Subroutine gpu_prepare_expect_local_edf_scalars", bridge)
        self.assertIn("Subroutine gpu_prepare_expect_multipole_q_units", bridge)
        self.assertIn("Subroutine gpu_expect_fused_nocoul_reductions_with_deferred_norm", bridge)
        self.assertIn("density_norm_deferred_active = (host_mirror_mode == densit_host_mirror_none)", densit)
        self.assertIn("hfb755_force_family_full_density_bulk_default .Or. d1s_small_nocoul_deferred_norm_active", densit)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter) .Or. hfb670_small_nocoul_residual_tail_active(iiter)", densit)
        self.assertIn("d1s_small_coulgauss_deferred_norm_active", densit)
        self.assertIn("coulomb_gaussian .And. &", densit)
        self.assertIn("((icou == -5) .And. hfb842_icoum5_full_device_field_is_enabled() .And. &", densit)
        self.assertIn("d1s_thermal_deferred_norm_active", densit)
        self.assertIn("d1s_large_nocoul_deferred_norm_active", densit)
        self.assertIn("d1s_icou2_deferred_norm_active", densit)
        self.assertIn("hfb291_icou2_device_coulomb_is_enabled() .And. &", densit)
        self.assertIn("hfb300_icou2_final_expect_is_enabled() .And. (nleg >= 0) .And. &", densit)
        self.assertIn("(.Not. force_cpu_densit_is_enabled())", densit)
        self.assertIn("densit_gpu_large_is_enabled() .And. (.Not. switch_on_temperature)", densit)
        self.assertIn("switch_on_temperature .And. thermal_hfbdiag_gpu_is_enabled()", densit)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter)", densit)
        self.assertIn("Call gpu_sum_and_normalize_density_pair_deferred", densit)
        self.assertIn("density_norm_sums_deferred_pending = .True.", densit)
        self.assertIn("Logical Function densit_gpu_deferred_norm_pending", densit)
        self.assertIn("Subroutine complete_densit_gpu_deferred_norm_from_sums", densit)
        self.assertIn("densit_gpu_deferred_norm_pending", solver)
        self.assertIn("gpu_expect_basic_reductions_with_deferred_norm", solver)
        self.assertIn("gpu_expect_fused_nocoul_reductions_with_deferred_norm", solver)
        self.assertIn("expect_final_fusion_path_active = lpr .And. small_nocoul_final_expect_active", solver)
        self.assertIn("expect_force_family_fusion_path_active = hfb769_force_family_mirror_none_active .And. &", solver)
        self.assertIn("hfb755_force_family_builtin_family .And. (icou == 0) .And. &", solver)
        self.assertIn("expect_large_nocoul_fusion_path_active = large_d1s_nocoul_expect_source_default .And. &", solver)
        self.assertIn("expect_icou2_fusion_path_active = icou2_device_coulomb_active .And. finite_range .And. &", solver)
        self.assertIn("(.Not. coulomb_gaussian) .And. (icou == 2) .And. (n00 <= 12) .And. &", solver)
        self.assertIn("expect_force_family_fusion_path_active .Or. expect_large_nocoul_fusion_path_active .Or. &", solver)
        self.assertIn("expect_final_fusion_path_active .Or. &", solver)
        self.assertIn("expect_force_family_fusion_path_active .Or. large_gogny_final_expect_active .Or. &", solver)
        self.assertIn("icou2_final_expect_active))", solver)
        self.assertIn("hfb755_force_family_chain_source_default .And. hfb755_force_family_builtin_family .And. &", solver)
        self.assertIn("((icou == 2) .And. (.Not. coulomb_gaussian) .And. icou2_device_coulomb_active)", solver)
        self.assertIn("Call gpu_prepare_expect_local_edf_scalars(local_edf_scalars)", solver)
        self.assertIn("Call gpu_prepare_expect_multipole_q_units(q_units)", solver)
        self.assertIn("expect_basic_deferred_packet(11:14)", solver)
        self.assertIn("expect_fused_deferred_packet(22+multipole_count:25+multipole_count)", solver)
        self.assertNotIn("Call gpu_density_normalization_sums_deferred_d2h", solver)
        self.assertIn("Call complete_densit_gpu_deferred_norm_from_sums", solver)
        first_deferred_expect_sync = min(
            solver.index("Call gpu_expect_basic_reductions_with_deferred_norm"),
            solver.index("Call gpu_expect_fused_nocoul_reductions_with_deferred_norm"),
        )
        self.assertLess(
            first_deferred_expect_sync,
            solver.index("Call complete_densit_gpu_deferred_norm_from_sums"),
        )

    def test_density_mirror_can_fuse_normalization_sums_tail(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_sum_normalize_pack_density_mirror(", 1)[1].split(
            "void gpu_max_abs_matrix", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("Subroutine gpu_sum_normalize_pack_density_mirror", bridge)
        self.assertIn("Call gpu_sum_normalize_pack_density_mirror", densit)
        self.assertIn("density_mirror_fused_with_sums = .True.", densit)
        self.assertIn(".Not. density_mirror_fused_with_sums", densit)
        self.assertIn("d1s_ro_dj_bulk_mirror_host(4*nghl+1:4*nghl+4)", densit)
        self.assertIn("d1s_ro_dj_bulk_mirror_host(2*nghl+1:2*nghl+4)", densit)
        self.assertIn("static double* d_density_mirror_sums_cached", reductions)
        self.assertIn("static double* h_density_mirror_packet_cached", reductions)
        self.assertIn("cudaFree(d_density_mirror_sums_cached)", finalizer)
        self.assertIn("gpu_density_mirror_release_host_packet();", finalizer)
        self.assertIn("cudaHostAlloc((void**)&h_density_mirror_packet_cached", reductions)
        self.assertIn("k_pack_density_mirror_with_sums", reductions)
        self.assertIn("k_normalize_pack_density_mirror_with_sums", reductions)
        self.assertIn("k_sum_normalize_pack_density_mirror_local_oneblock_exact", reductions)
        self.assertIn("HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS", reductions)
        self.assertIn("hfb807_density_mirror_local_threads_cached = 256;", reductions)
        self.assertIn("requested == 32 || requested == 64 || requested == 128 || requested == 256", reductions)
        self.assertIn("const bool use_local_oneblock = ((mirror_cols == 2 || mirror_cols == 4) && nghl <= 4096);", body)
        self.assertIn("int threads = use_local_oneblock ? hfb807_density_mirror_local_threads() : 256;", body)
        self.assertIn("if (use_local_oneblock)", body)
        self.assertIn("densit.ro_with_norm_sums", body)
        self.assertIn("densit.ro_dj_bulk_with_norm_sums", body)
        self.assertIn("k_sum_normalize_pack_density_mirror_local_oneblock_exact<<<", body)
        self.assertIn("d_packet[(size_t)total_density + (size_t)global_idx] = d_dj[global_idx];", reductions)
        self.assertIn("k_normalize_pack_density_mirror_with_sums<<<", body)
        self.assertIn("const bool direct_host_packet = gpu_host_pointer_is_pinned(mirror_out);", body)
        self.assertIn("double* h_packet = direct_host_packet ? nullptr : gpu_density_mirror_host_packet(packet_count);", body)
        self.assertIn("memcpy(mirror_out, h_packet, out_bytes);", body)
        self.assertNotIn("k_normalize_density_pair_from_device_factors<<<", body)
        self.assertNotIn("k_pack_density_mirror_with_sums<<<", body)
        self.assertLess(
            body.index("k_sum_normalize_pack_density_mirror_local_oneblock_exact<<<"),
            body.index("cudaMemcpy(copy_target"),
        )
        self.assertLess(body.index("k_normalize_pack_density_mirror_with_sums"), body.index("cudaMemcpy(copy_target"))
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_hfb807_density_mirror_thread_override_is_unsafe_probe(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS")
        }

        self.assertIn("HFBTHO_HFB807_DENSITY_MIRROR_LOCAL_THREADS", reductions)
        self.assertIn("hfb807_density_mirror_local_threads_cached = 256;", reductions)
        self.assertIn("requested == 32 || requested == 64 || requested == 128 || requested == 256", reductions)
        self.assertEqual(statuses, {"unsafe-probe"})

    def test_density_mirror_ro_only_spin_skips_inactive_local_normalization(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        kernel = reductions.split("void k_sum_normalize_pack_density_mirror_local_oneblock_exact(", 1)[1].split(
            "__global__ void k_max_abs_values", 1
        )[0]
        self.assertIn("const bool mirror_ro_only_spin = (mirror_cols == 2);", kernel)
        self.assertLess(kernel.index("d_ro[global_idx] *= factor;"), kernel.index("if (!mirror_ro_only_spin)"))
        self.assertLess(kernel.index("d_tau[global_idx] *= factor;"), kernel.index("if (!mirror_ro_only_spin)"))
        self.assertLess(kernel.index("d_dro[global_idx] *= factor2;"), kernel.index("if (!mirror_ro_only_spin)"))
        self.assertLess(kernel.index("d_dj[global_idx] *= factor2;"), kernel.index("if (!mirror_ro_only_spin)"))
        inactive_block = kernel.split("if (!mirror_ro_only_spin)", 1)[1].split("d_packet[global_idx]", 1)[0]
        for inactive_density in (
            "d_aka[global_idx]",
            "d_szfi[global_idx]",
            "d_sfiz[global_idx]",
            "d_srfi[global_idx]",
            "d_sfir[global_idx]",
            "d_nablar[global_idx]",
            "d_nablaz[global_idx]",
        ):
            self.assertIn(inactive_density, inactive_block)

    def test_ro_only_spin_density_skips_inactive_local_accumulation(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        densit_body = kernels.split("__device__ DensitAccum densit_compute_body(", 1)[1].split(
            "__device__ void densit_accumulate_body", 1
        )[0]
        accumulate_body = kernels.split("__device__ void densit_accumulate_body(", 1)[1].split(
            "__global__ void k_densit", 1
        )[0]
        self.assertIn("Ctau, CrDr, Cnrho, Cjdr, CJ", densit)
        self.assertIn("host_mirror_mode == densit_host_mirror_d1s_local_no_tau", densit)
        self.assertIn("d1s_large_nocoul_mirror_none_density_active", densit)
        self.assertIn("(host_mirror_mode == densit_host_mirror_none) .And. &", densit)
        self.assertIn("(n00 > 12) .And. densit_gpu_large_is_enabled()", densit)
        self.assertIn("d1s_local_pairing_inactive = (d1s_local_no_tau_mirror_active .Or. &", densit)
        self.assertIn("local_ro_dj_density_active = (d1s_local_no_tau_mirror_active .Or. &", densit)
        self.assertIn("All(Abs(Cnrho) <= 1.0e-12_pr)", densit)
        self.assertIn("All(Abs(Cjdr) <= 1.0e-12_pr)", densit)
        self.assertIn("All(Abs(CJ) <= 1.0e-12_pr)", densit)
        self.assertIn("Merge(1_C_Int, 0_C_Int, local_ro_dj_density_active)", densit)
        self.assertIn("local_ro_dj_only", bridge)
        self.assertIn("int local_ro_dj_only", kernels)
        self.assertIn("dim3 threads(local_ro_dj_only ? 64 : 256);", kernels)
        self.assertIn("const bool skip_u_terms = (local_ro_dj_only != 0) && (switch_temp == 0) && (blocked_k0 <= 0);", densit_body)
        self.assertIn("if (skip_u_terms) {", densit_body)
        v_only_body = densit_body.split("if (skip_u_terms) {", 1)[1].split("// [RESET]", 1)[0]
        normal_body = densit_body.split("// [RESET]", 1)[1]
        self.assertIn("double val_v = d_RVqp[rv_idx];", v_only_body)
        self.assertIn("my_troihil += temp2;", v_only_body)
        self.assertIn("my_tdjihil += term_v_j;", v_only_body)
        self.assertIn("out.ro = my_troihil;", v_only_body)
        self.assertIn("return out;", v_only_body)
        self.assertNotIn("__ldg(&d_RVqp", densit_body)
        self.assertNotIn("d_RUqp", v_only_body)
        self.assertNotIn("sum_pf", v_only_body)
        self.assertIn("double val_u = d_RUqp[rv_idx];", normal_body)
        self.assertIn("if (!local_ro_dj_only)", densit_body)
        self.assertIn("if (acc.ro != 0.0 || acc.tau != 0.0 || acc.dro != 0.0 || acc.dj != 0.0)", accumulate_body)
        self.assertIn("atomicAdd(&d_ro[ihil + offset], acc.ro);", accumulate_body)
        inactive_atomic_block = accumulate_body.split("if (!local_ro_dj_only)", 1)[1]
        self.assertIn("acc.aka != 0.0 || acc.nablar != 0.0 || acc.nablaz != 0.0", inactive_atomic_block)
        for inactive_density in (
            "d_aka[ihil + offset]",
            "d_nablar[ihil + offset]",
            "d_nablaz[ihil + offset]",
            "d_szfi[ihil + offset]",
            "d_sfiz[ihil + offset]",
            "d_sfir[ihil + offset]",
            "d_srfi[ihil + offset]",
        ):
            self.assertIn(inactive_density, inactive_atomic_block)

    def test_qp_static_zero_temp_reductions_reuse_cached_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_qp_static_zero_temp_reductions(", 1)[1].split(
            "void gpu_qp_static_zero_temp_reductions_segment", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_qp_static_reduction_out_cached", reductions)
        self.assertIn("static double* h_qp_static_reduction_out_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_qp_static_reduction_out_cached", reductions)
        self.assertIn("gpu_qp_static_reduction_buffers(count)", body)
        self.assertIn("hfbdiag.qp_static_zero_temp_reduction_packet", body)
        self.assertIn("gpu_qp_static_release_host_out_buffer();", finalizer)
        self.assertIn("cudaFree(d_qp_static_reduction_out_cached)", finalizer)
        self.assertNotIn("cudaMalloc(&d_sum", body)
        self.assertNotIn("cudaMalloc(&d_min_eval", body)
        self.assertNotIn("cudaMalloc(&d_min_alnorm", body)
        self.assertNotIn("cudaFree(d_sum)", body)
        self.assertNotIn("cudaFree(d_min_eval)", body)
        self.assertNotIn("cudaFree(d_min_alnorm)", body)
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_gogny_force_constants_cache_uses_pinned_host_packet(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        cache_body = kernels.split("static int ensure_gogny_force_cache(", 1)[1].split(
            "void gpu_gogny_kernel_scratch_finalize", 1
        )[0]
        release_body = kernels.split("static void free_gogny_force_cache()", 1)[1].split(
            "static int create_gogny_event_array", 1
        )[0]
        prezero_body = gogny.split("! The finite-range kernel uses a small immutable W/B/H/M(+Coulomb)", 1)[1].split(
            "gpu_zero_gogny_fields_checked", 1
        )[0]
        copy_constants_body = gogny.split("Subroutine gpu_copy_gogny_constants(success)", 1)[1].split(
            "End Subroutine gpu_copy_gogny_constants", 1
        )[0]

        self.assertIn("static int h_gogny_force_constants_pinned_cached = 0;", kernels)
        self.assertIn("cudaHostAlloc((void**)&h_gogny_force_constants_cached", cache_body)
        self.assertIn("h_gogny_force_constants_pinned_cached = 1;", cache_body)
        self.assertIn("h_gogny_force_constants_cached = (double*)malloc(force_packet_bytes);", cache_body)
        self.assertIn("if (h_gogny_force_constants_pinned_cached) cudaFreeHost(h_gogny_force_constants_cached);", release_body)
        self.assertIn("h_gogny_force_constants_pinned_cached = 0;", release_body)
        self.assertIn('"H2D", "gogny.force.constants"', cache_body)
        self.assertIn("extern \"C\" int gpu_prepare_gogny_force_constants", kernels)
        self.assertIn("Function gpu_prepare_gogny_force_constants", bridge)
        self.assertIn("Use UNEDF, Only : n_g, n_g_all", copy_constants_body)
        self.assertIn("gpu_copy_gogny_constants could not preseed Gogny force constants", copy_constants_body)
        self.assertIn("Call set_all_gaussians(n_g_coul)", prezero_body)
        self.assertIn("gpu_prepare_gogny_force_constants(Int(n_g, C_Int), Int(n_g_all, C_Int)", prezero_body)

    def test_qp_static_alambda_zero_temp_fused_oneblock_packet_is_guarded(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_qp_static_zero_temp_alambda_solve_oneblock(", 1)[1].split(
            "void gpu_qp_alambda_zero_temp_reduction", 1
        )[0]
        self.assertIn("static int qp_oneblock_threads_for_kl(int kl)", reductions)
        self.assertIn("if (kl <= 512) return 512;", reductions)
        self.assertIn("if (kl <= 1024) return 1024;", reductions)
        self.assertIn("int threads = qp_oneblock_threads_for_kl(kl);", body)
        self.assertIn("const bool use_strided_oneblock =", body)
        self.assertIn("hfb963_large_alambda_strided_oneblock_enabled()", body)
        self.assertIn("if (use_strided_oneblock) threads = 1024;", body)
        self.assertGreaterEqual(body.count("hfb963_large_alambda_strided_oneblock_enabled()"), 3)
        self.assertGreaterEqual(body.count("if (blocks != 1 && !use_strided_oneblock) return;"), 3)
        self.assertIn("if (threads <= 0) return;", body)
        self.assertIn("if (blocks != 1 && !use_strided_oneblock) return;", body)
        self.assertIn("const size_t count = 5;", body)
        self.assertIn("k_qp_static_zero_temp_alambda_solve_oneblock<<<1, threads", body)
        self.assertNotIn("k_qp_static_zero_temp_reductions<<<1, threads", body)
        self.assertNotIn("k_qp_alambda_zero_temp_solve_oneblock<<<1, threads", body)
        self.assertIn("hfbdiag.qp_static_alambda_zero_temp_solve_oneblock_packet", body)
        self.assertIn("for (int i = 0; i < 5; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];", body)
        self.assertIn("void gpu_qp_static_ztemp_alambda_noalnorm", body)
        self.assertIn("const size_t count = 4;", body)
        self.assertIn("hfb820.qp_static_alambda_zero_temp_solve_oneblock_noalnorm_packet", body)
        self.assertIn("void gpu_qp_static_ztemp_alambda_sum_al_noemin", body)
        self.assertIn("const size_t count = 3;", body)
        self.assertIn("const size_t copy_count = 2;", body)
        self.assertIn("d_out[1] = (s_status == 0) ? s_al : NAN;", reductions)
        self.assertIn("if (std::isfinite(out_vals[1]))", body)
        self.assertIn("hfb823.qp_static_alambda_zero_temp_sum_al_packet", body)
        self.assertIn("Subroutine gpu_qp_static_zero_temp_alambda_solve_oneblock_metadata", bridge)
        self.assertIn("Subroutine gpu_qp_static_ztemp_alambda_noalnorm_metadata", bridge)
        self.assertIn("Subroutine gpu_qp_static_ztemp_alambda_sum_al_noemin_metadata", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_zero_temp_alambda_solve_oneblock\")", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_ztemp_alambda_noalnorm\")", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_ztemp_alambda_sum_al_noemin\")", bridge)
        self.assertIn("zero_temp_static_alambda_fused_allowed = (gpu_scalar_metadata_enabled .Or.", solver)
        self.assertIn("large_final_canonical_scalar_metadata_pass .Or. small_final_canonical_scalar_metadata_pass", solver)
        self.assertIn("iparenti(it) == 0", solver)
        self.assertIn("(.Not. hfbdiag_trace_enabled_local)", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_alambda_solve_oneblock_metadata", solver)
        self.assertIn("Call gpu_qp_static_ztemp_alambda_noalnorm_metadata", solver)
        self.assertIn("zero_temp_static_alambda_noemin_allowed = ((icanon == 0) .Or. &", solver)
        self.assertIn("small_final_nocoul_min_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain) .And. &", solver)
        self.assertIn("((icou == 2) .And. (.Not. coulomb_gaussian) .And. &", solver)
        self.assertIn("hfb291_icou2_device_coulomb_is_enabled() .And. &", solver)
        self.assertIn("hfb300_icou2_final_expect_is_enabled() .And. &", solver)
        self.assertIn("(.Not. force_cpu_densit_is_enabled()))) .And. &", solver)
        self.assertIn("(n00 <= 12) .And. (.Not. wel_file_read_attempted)", solver)
        self.assertIn("((icou == -4) .And. coulomb_gaussian)", solver)
        self.assertIn("Call gpu_qp_static_ztemp_alambda_sum_al_noemin_metadata", solver)
        self.assertIn("gpu_emin = eqpmin(it)", solver)
        self.assertIn("If(kindhfb >= 0 .And. zero_temp_static_alambda_noemin_allowed) Then", solver)
        self.assertIn("Else If(kindhfb >= 0) Then", solver)
        self.assertIn("If(.Not. zero_temp_static_alambda_fused_ready) Then", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_metadata", solver)
        self.assertIn("Call ALambda_gpu_zero_temp", solver)
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_hfb314_hfbdiag_profile_device_events_are_explicit(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB314_HFBDIAG_DEVICE_EVENTS", hfbdiag)
        self.assertIn(
            "const bool event_timing_enabled = trace_enabled || launch_gap_trace_enabled || hfb314_device_events_enabled;",
            hfbdiag,
        )
        self.assertIn("if (event_timing_enabled) {", hfbdiag)
        self.assertIn("if (hfb314_profile_enabled) {", hfbdiag)
        self.assertLess(
            hfbdiag.index("if (hfb314_profile_enabled) {"),
            hfbdiag.index("if (event_timing_enabled) {\n                hfb314_gpu_profile_report(\"hfb314_hfbdiag_device_path\""),
        )

    def test_hfb912_hfbdiag_syevj_batched_is_default_off_probe(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB912_HFBDIAG_SYEVJ_BATCHED", hfbdiag)
        self.assertIn("HFBTHO_HFB912_HFBDIAG_SYEVJ_MAX_ND", hfbdiag)
        self.assertIn("hfb912_hfbdiag_syevj_batched_cached = false", hfbdiag)
        self.assertIn("hfb912_hfbdiag_syevj_max_nd_cached = 999999", hfbdiag)
        self.assertIn("cusolverDnDsyevjBatched", hfbdiag)
        self.assertIn("[HFBDIAG_TRACE_BATCH_SYEVJ]", hfbdiag)
        self.assertIn("^HFBTHO_HFB912_HFBDIAG_SYEVJ_(BATCHED|MAX_ND)$", policy)
        self.assertIn("validation-opt-in", policy)

    def test_hfb981_hfbdiag_syevdx_positive_is_default_off_probe(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")

        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB981_HFBDIAG_SYEVDX_POSITIVE")}
        self.assertEqual(statuses, {"validation-opt-in"})
        self.assertIn("getenv(\"HFBTHO_HFB981_HFBDIAG_SYEVDX_POSITIVE\")", hfbdiag)
        self.assertIn("hfb981_hfbdiag_syevdx_positive_cached = false", hfbdiag)
        self.assertIn("cusolverDnDsyevdx", hfbdiag)
        self.assertIn("CUSOLVER_EIG_RANGE_I", hfbdiag)
        self.assertIn("k_extract_vu_and_store_qp_metadata_block_positive_subset", hfbdiag)
        self.assertIn("meig != nd", hfbdiag)

    def test_qp_alambda_zero_temp_reduction_reuses_cached_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_qp_alambda_zero_temp_reduction(", 1)[1].split(
            "void gpu_qp_alambda_zero_temp_solve_oneblock", 1
        )[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_qp_alambda_reduction_out_cached", reductions)
        self.assertIn("static double* h_qp_alambda_reduction_out_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_qp_alambda_reduction_out_cached", reductions)
        self.assertIn("gpu_qp_alambda_reduction_buffers(count)", body)
        self.assertIn("hfbdiag.qp_alambda_zero_temp_reduction_packet", body)
        self.assertIn("gpu_qp_alambda_release_host_out_buffer();", finalizer)
        self.assertIn("cudaFree(d_qp_alambda_reduction_out_cached)", finalizer)
        self.assertNotIn("cudaMalloc(&d_sn", body)
        self.assertNotIn("cudaMalloc(&d_dez", body)
        self.assertNotIn("malloc(blocks", body)
        self.assertNotIn("free(h_sn)", body)
        self.assertNotIn("free(h_dez)", body)
        self.assertNotIn("cudaFree(d_sn)", body)
        self.assertNotIn("cudaFree(d_dez)", body)
        self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_qp_alambda_zero_temp_oneblock_solve_preserves_reduction_topology(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        kernel = reductions.split("__global__ void k_qp_alambda_zero_temp_solve_oneblock", 1)[1].split(
            "__global__ void k_qp_alambda_zero_temp_reduction_cpu_order", 1
        )[0]
        wrapper = reductions.split("void gpu_qp_alambda_zero_temp_solve_oneblock(", 1)[1].split(
            "void gpu_qp_alambda_zero_temp_reduction_cpu_order", 1
        )[0]
        solver_body = solver.split("Subroutine ALambda_gpu_zero_temp", 1)[1].split(
            "End Subroutine ALambda_gpu_zero_temp", 1
        )[0]
        self.assertIn("static int qp_oneblock_threads_for_kl(int kl)", reductions)
        self.assertIn("if (kl <= 512) return 512;", reductions)
        self.assertIn("if (kl <= 1024) return 1024;", reductions)
        self.assertIn("HFBTHO_HFB950_ALAMBDA_STRIDED_ONEBLOCK", reductions)
        self.assertIn("HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE", reductions)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD", reductions)
        self.assertIn("HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED", reductions)
        self.assertEqual(
            {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB963_LARGE_ALAMBDA_STRIDED_ONEBLOCK_DISABLE")},
            {"production-or-runner-mode"},
        )
        self.assertIn("int threads = qp_oneblock_threads_for_kl(kl);", wrapper)
        self.assertIn("const bool use_strided_oneblock =", wrapper)
        self.assertIn("hfb963_large_alambda_strided_oneblock_enabled()", wrapper)
        self.assertIn("if (use_strided_oneblock) threads = 1024;", wrapper)
        self.assertIn("if (threads <= 0) return;", wrapper)
        self.assertIn("if (blocks != 1 && !use_strided_oneblock) return;", wrapper)
        self.assertIn("const size_t count = 2;", wrapper)
        self.assertIn("hfbdiag.qp_alambda_zero_temp_solve_oneblock_packet", wrapper)
        self.assertIn("gpu_qp_cpu_order_reduction_buffers(count)", wrapper)
        self.assertIn("for (int i = tid; i < kl; i += blockDim.x)", kernel)
        self.assertIn("for (int offset = blockDim.x / 2; offset > 0; offset >>= 1)", kernel)
        self.assertIn("absez <= 1.0e-10", kernel)
        self.assertIn("(s_xsup - s_xinf) < 1.0e-7", kernel)
        self.assertIn("Subroutine gpu_qp_alambda_zero_temp_solve_oneblock_metadata", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_alambda_zero_temp_solve_oneblock\")", bridge)
        self.assertIn("Real(C_Double) :: out_vals(2)", bridge)
        self.assertIn("gpu_qp_alambda_zero_temp_solve_oneblock_metadata", solver_body)
        self.assertIn("If(.Not. use_cpu_order) Then", solver_body)
        self.assertIn("If(solve_status == 0) Return", solver_body)
        self.assertIn("al = al_start", solver_body)
        self.assertNotIn("cudaDeviceSynchronize()", wrapper)

    def test_qp_alambda_cpu_order_reductions_reuse_cached_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        pn_body = reductions.split("void gpu_qp_alambda_zero_temp_reduction_cpu_order(", 1)[1].split(
            "void gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order", 1
        )[0]
        erdr_body = reductions.split(
            "void gpu_qp_alambda_zero_temp_erdr_reduction_cpu_order(", 1
        )[1].split("void gpu_qp_static_thermal_reduction_cpu_order", 1)[0]
        finalizer = reductions.split("void gpu_reductions_scratch_finalize()", 1)[1].split(
            "void gpu_qp_last_bound_zero_temp", 1
        )[0]
        self.assertIn("static double* d_qp_cpu_order_reduction_out_cached", reductions)
        self.assertIn("static double* h_qp_cpu_order_reduction_out_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_qp_cpu_order_reduction_out_cached", reductions)
        self.assertIn("gpu_qp_cpu_order_release_host_out_buffer();", finalizer)
        self.assertIn("cudaFree(d_qp_cpu_order_reduction_out_cached)", finalizer)
        for body in (pn_body, erdr_body):
            self.assertIn("const size_t count = 2;", body)
            self.assertIn("gpu_qp_cpu_order_reduction_buffers(count)", body)
            self.assertIn("d_qp_cpu_order_reduction_out_cached", body)
            self.assertIn("h_qp_cpu_order_reduction_out_cached", body)
            self.assertIn("cudaGetLastError()", body)
            self.assertNotIn("cudaMalloc(&d_out", body)
            self.assertNotIn("cudaMemset(d_out", body)
            self.assertNotIn("cudaFree(d_out)", body)
            self.assertNotIn("cudaDeviceSynchronize()", body)
        self.assertIn("hfbdiag.qp_alambda_zero_temp_cpu_order_packet", pn_body)
        self.assertIn("hfbdiag.qp_alambda_zero_temp_erdr_cpu_order_packet", erdr_body)

    def test_qp_thermal_cpu_order_reductions_reuse_cached_packet(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        static_body = reductions.split("void gpu_qp_static_thermal_reduction_cpu_order(", 1)[1].split(
            "void gpu_qp_static_thermal_alambda_solve_cpu_order", 1
        )[0]
        fused_body = reductions.split("void gpu_qp_static_thermal_alambda_solve_cpu_order(", 1)[1].split(
            "void gpu_qp_alambda_thermal_reduction_cpu_order", 1
        )[0]
        alambda_body = reductions.split("void gpu_qp_alambda_thermal_reduction_cpu_order(", 1)[1].split(
            "void gpu_qp_alambda_thermal_solve_cpu_order", 1
        )[0]
        alambda_solve_body = reductions.split("void gpu_qp_alambda_thermal_solve_cpu_order(", 1)[1].split(
            "void gpu_qp_selected_blocking_scalar", 1
        )[0]
        self.assertIn("const size_t count = 4;", static_body)
        self.assertIn("hfbdiag.qp_static_thermal_cpu_order_packet", static_body)
        self.assertIn("out_vals[3] = h_qp_cpu_order_reduction_out_cached[3];", static_body)
        self.assertIn("const size_t count = 7;", fused_body)
        self.assertIn("THERMAL_ALAMBDA_SHARED_KL_MAX", reductions)
        parallel_kernel = reductions.split("k_qp_static_thermal_alambda_solve_parallel_packet", 1)[1].split(
            "__global__ void k_qp_selected_blocking_scalar", 1
        )[0]
        self.assertIn("for (int i = tid; i < kl; i += blockDim.x)", parallel_kernel)
        self.assertIn("const double pn = pn_cache[i];", parallel_kernel)
        self.assertIn("const double eqp = eqp_cache[i];", parallel_kernel)
        self.assertLess(
            parallel_kernel.index("for (int i = tid; i < kl; i += blockDim.x)"),
            parallel_kernel.index("if (tid == 0)"),
        )
        self.assertIn("int threads = 256;", fused_body)
        self.assertIn("if (kl <= 64) {", fused_body)
        self.assertIn("threads = 64;", fused_body)
        self.assertIn("else if (kl <= 128) {", fused_body)
        self.assertIn("threads = 128;", fused_body)
        self.assertIn("const bool use_parallel_packet", fused_body)
        self.assertIn("const size_t shared_bytes =", fused_body)
        self.assertIn("k_qp_static_thermal_alambda_solve_parallel_packet<<<1, threads, shared_bytes>>>", fused_body)
        self.assertIn("k_qp_static_thermal_alambda_solve_cpu_order<<<1, 1, shared_bytes>>>", fused_body)
        self.assertIn("cache_qp_invariants", reductions)
        self.assertNotIn("k_qp_static_thermal_reduction_cpu_order<<<1, 1>>>", fused_body)
        self.assertNotIn("k_qp_alambda_thermal_solve_cpu_order<<<1, 1>>>", fused_body)
        self.assertIn("hfb816.qp_static_alambda_thermal_cachefill_packet", fused_body)
        self.assertIn("for (int i = 0; i < 7; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];", fused_body)
        self.assertIn("const size_t count = 2;", alambda_body)
        self.assertIn("hfbdiag.qp_alambda_thermal_cpu_order_packet", alambda_body)
        self.assertIn("k_qp_alambda_thermal_solve_cpu_order", reductions)
        self.assertIn("const size_t count = 8;", alambda_solve_body)
        self.assertIn("hfbdiag.qp_alambda_thermal_solve_cpu_order_packet", alambda_solve_body)
        self.assertIn("for (int i = 0; i < 8; ++i) out_vals[i] = h_qp_cpu_order_reduction_out_cached[i];", alambda_solve_body)
        for body in (static_body, fused_body, alambda_body, alambda_solve_body):
            self.assertIn("gpu_qp_cpu_order_reduction_buffers(count)", body)
            self.assertIn("d_qp_cpu_order_reduction_out_cached", body)
            self.assertIn("h_qp_cpu_order_reduction_out_cached", body)
            self.assertIn("cudaGetLastError()", body)
            self.assertNotIn("cudaMalloc(&d_out", body)
            self.assertNotIn("cudaMemset(d_out", body)
            self.assertNotIn("cudaFree(d_out)", body)
            self.assertNotIn("cudaDeviceSynchronize()", body)

    def test_thermal_alambda_loop_is_solved_on_device_once(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        body = solver.split("Subroutine ALambda_gpu_thermal", 1)[1].split(
            "End Subroutine ALambda_gpu_thermal", 1
        )[0]
        self.assertIn("gpu_qp_alambda_thermal_solve_metadata", body)
        self.assertIn("al_start = al", body)
        self.assertIn("solve_status == 0", body)
        self.assertNotIn("gpu_qp_alambda_thermal_metadata", body)
        self.assertNotIn("Do lit=1,500", body)
        self.assertIn("Subroutine gpu_qp_alambda_thermal_solve_metadata", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_alambda_thermal_solve_cpu_order\")", bridge)

    def test_thermal_static_alambda_packets_are_fused_with_safe_fallback(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("Subroutine gpu_qp_static_thermal_alambda_solve_metadata", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_thermal_alambda_solve_cpu_order\")", bridge)
        self.assertIn("thermal_static_alambda_fused_allowed = switch_on_temperature", solver)
        self.assertIn("iparenti(it) == 0", solver)
        self.assertIn("(.Not. hfbdiag_trace_enabled_local)", solver)
        self.assertIn("Call gpu_qp_static_thermal_alambda_solve_metadata", solver)
        self.assertIn("thermal_static_alambda_fused_ready = (thermal_static_alambda_fused_status == 0)", solver)
        self.assertIn("Call gpu_qp_static_thermal_metadata", solver)
        self.assertIn("If(.Not. thermal_static_alambda_fused_ready) Then", solver)
        self.assertIn("Call ALambda_gpu_thermal", solver)

    def test_expect_reduction_kernels_are_deterministic_block_partials(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        kernel_names = [
            "k_expect_basic_reductions",
            "k_expect_pairing_reductions",
            "k_expect_local_edf_reductions",
            "k_expect_ro_scalar_reductions",
            "k_expect_coulomb_ro_reductions",
            "k_expect_multipole_reductions",
        ]
        for idx, name in enumerate(kernel_names):
            start = reductions.index(f"__global__ void {name}")
            if idx + 1 < len(kernel_names):
                end = reductions.index(f"__global__ void {kernel_names[idx + 1]}", start + 1)
            else:
                end = reductions.index("__global__ void k_qp_static_zero_temp_reductions", start + 1)
            kernel = reductions[start:end]
            self.assertNotIn("atomicAdd", kernel, name)
            self.assertIn("gridDim.x", kernel, name)
            self.assertIn("blockIdx.x", kernel, name)

    def test_coulomb_profile_helper_does_not_sync_when_profile_disabled(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        helper = reductions.split("static void gpu_coulomb_profile_kernel_end", 1)[1].split(
            "cudaEventRecord(ev_stop", 1
        )[0]
        self.assertIn("if (!gpu_coulomb_profile_enabled_c())", helper)
        self.assertIn("cudaGetLastError()", helper)
        self.assertNotIn("cudaDeviceSynchronize()", helper)

    def test_ho_node_seed_reuses_temporary_device_buffers(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        body = kernels.split("int gpu_seed_pack_geometry_ho_from_nodes_checked(", 1)[1].split(
            "void gpu_seed_pack_geometry_ho_from_nodes(", 1
        )[0]
        finalizer = kernels.split("void gpu_solver_finalize()", 1)[1].split(
            "// ----------------------------------------------------------------------", 1
        )[0]
        self.assertIn("static double *d_seed_xh_cached", kernels)
        self.assertIn("ensure_seed_geometry_cache(ngh, ngl, ntx)", body)
        self.assertIn("free_seed_geometry_cache();", finalizer)
        self.assertNotIn("cudaMalloc((void**)&d_xh", body)
        self.assertNotIn("cudaFree(d_xh)", body)

    def test_gauss_seed_inputs_are_cached_across_setup_kernels(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        mesh_body = kernels.split("int gpu_seed_mesh_arrays_from_gauss_checked(", 1)[1].split(
            "void gpu_seed_mesh_arrays_from_gauss(", 1
        )[0]
        ws_body = kernels.split("int gpu_seed_ws_fields_from_gauss_checked(", 1)[1].split(
            "void gpu_seed_ws_fields_from_gauss(", 1
        )[0]
        ws_wrapper = kernels.split("void gpu_seed_ws_fields_from_gauss(", 1)[1].split(
            "__global__ void k_seed_pack_geometry_ho_from_basis", 1
        )[0]
        self.assertIn("seed_x_values_ready", kernels)
        self.assertIn("seed_w_values_ready", kernels)
        self.assertIn("upload_seed_geometry_x_values", mesh_body)
        self.assertIn("upload_seed_geometry_w_values", mesh_body)
        self.assertIn("upload_seed_geometry_x_values", ws_body)
        self.assertNotIn("cudaMalloc((void**)&d_xh", mesh_body)
        self.assertNotIn("cudaMalloc((void**)&d_xh", ws_body)
        self.assertNotIn("cudaMalloc((void**)&d_r0v", ws_body)
        self.assertNotIn("cudaMemcpy(d_r0v", ws_body)
        self.assertIn("h_r0v[0], h_r0v[1]", ws_body)
        self.assertIn("gpu_seed_ws_fields_from_gauss_checked(", ws_wrapper)
        self.assertIn("gpu_seed_geometry_cache_last_copy_bytes_c", state)
        self.assertIn("seed_bytes = Int(gpu_seed_geometry_cache_last_copy_bytes_c(), i8)", state)

    def test_ho_node_seed_can_reuse_resident_basis_quantum_numbers(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        body = state.split("Subroutine gpu_state_seed_pack_geometry_ho_from_nodes", 1)[1].split(
            "End Subroutine gpu_state_seed_pack_geometry_ho_from_nodes", 1
        )[0]
        device_body = kernels.split("void gpu_seed_pack_geometry_ho_from_nodes_device_basis", 1)[1].split(
            "__global__ void k_zero_density_family", 1
        )[0]
        self.assertIn("gpu_seed_pack_geometry_ho_from_nodes_device_basis", kernels)
        self.assertIn("d_basis_nz", body)
        self.assertIn("use_device_basis", body)
        self.assertIn("C_Associated(d_basis_nz)", body)
        self.assertIn("gpu_seed_geometry_cache_last_copy_bytes_c", body)
        self.assertIn("d_nz, d_nr, d_nl", device_body)
        self.assertNotIn("cudaMemcpy(d_seed_nz_cached", device_body)
        self.assertIn("Main_State%d_nz, Main_State%d_nr, Main_State%d_nl", solver)

    def test_final_no_mixing_keeps_brin_device_owned_for_canonical_projection(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        canonical = (CODE / "hfbtho_canonical.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        final_refresh = solver.split("device_no_mixing_final_canonical_device_brin = ", 1)[1].split(
            "Else If((.Not. DoMixing)", 1
        )[0]
        final_branch = solver.split("Else If(device_no_mixing_final_canonical_device_brin) Then", 1)[1].split(
            "Else If((.Not. DoMixing)", 1
        )[0]
        self.assertIn("(n00 > 12)", final_refresh)
        self.assertIn("(Trim(skyrme) == 'D1S')", final_refresh)
        self.assertIn("(icou == 0)", final_refresh)
        self.assertIn("gogny_large_gpu_field_runtime_is_active()", final_refresh)
        self.assertIn("(n00 <= 12) .And. hfb471_small_nocoul_field_takeover_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb472_small_nocoul_expect_ro_mirror_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb473_small_nocoul_expect_mirror_none_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb475_small_nocoul_no_mixing_d2d_is_enabled()", final_refresh)
        self.assertIn("hfb476_small_nocoul_final_expect_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb477_small_nocoul_compact_ak_packet_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb480_small_nocoul_final_metadata_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb481_small_nocoul_bulk_metadata_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb482_small_nocoul_bulk_final_packet_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb483_small_nocoul_final_brin_d2d_is_enabled()", final_refresh)
        self.assertIn("device_no_mixing_final_canonical_nocoul_brin", final_refresh)
        self.assertIn("device_no_mixing_final_canonical_icoum4_brin", final_refresh)
        self.assertIn("coulomb_gaussian .And. (icou == -4)", final_refresh)
        self.assertNotIn("hfb336_coulgauss_icoum4_resident_is_enabled() .Or. &", final_refresh)
        self.assertIn("hfb568_icoum4_final_brin_d2d_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()", final_refresh)
        self.assertIn("device_no_mixing_final_canonical_hfb584_brin", final_refresh)
        self.assertIn("hfb584_d1s_tail_final_brin_d2d_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb581_d1s_tail_mirror_none_active(iiter) .And. &", final_refresh)
        self.assertIn("hfb582_d1s_final_mirror_none_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb560_icoum4_full_final_packet_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb561_icoum4_full_packet_bulk_is_enabled() .And. &", final_refresh)
        self.assertIn("hfb562_icoum4_vanishing_packet_bulk_is_enabled()", final_refresh)
        self.assertIn("(.Not. canonical_wavefunctions)", final_refresh)
        self.assertIn("HFBTHO_HFB475_SMALL_NOCOUL_NO_MIXING_D2D", utilities)
        self.assertIn("HFBTHO_HFB483_SMALL_NOCOUL_FINAL_BRIN_D2D", utilities)
        self.assertIn("HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D", utilities)
        self.assertIn("HFBTHO_HFB584_D1S_TAIL_FINAL_BRIN_D2D", utilities)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB483_SMALL_NOCOUL_FINAL_BRIN_D2D")}
        self.assertIn("validation-opt-in", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB568_ICOUM4_FINAL_BRIN_D2D")}
        self.assertIn("validation-opt-in", statuses)
        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB584_D1S_TAIL_FINAL_BRIN_D2D")}
        self.assertIn("validation-opt-in", statuses)
        self.assertIn(
            "Call gpu_brin_publish_d2d_transaction(Main_State%d_brout, Size(brin, Kind=i8)",
            final_branch,
        )
        self.assertNotIn("Call gpu_get_matrix_d2h(Int(Size(brin), C_Int)", final_branch)
        self.assertNotIn("'gamdel.brin_final_canonical'", final_branch)
        self.assertIn("gpu_canonical_project_ekdk_from_brin", canonical)
        self.assertIn("canonical_gpu_projection_ready", canonical)
        self.assertIn("'canonical.hfbcan_projection'", bridge)
        self.assertIn("'canonical.ekdk_projection'", bridge)
        self.assertIn("k_project_canonical_ekdk_from_brin", kernels)

    def test_large_final_canonical_uses_qp_column_bridge(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("large_final_canonical_qp_columns = use_device_hfb_build .And. (icanon /= 0)", solver)
        self.assertIn("small_final_canonical_qp_columns = use_device_hfb_build .And. (icanon /= 0) .And. &", solver)
        self.assertIn("(.Not. large_final_canonical_qp_columns) .And. (n00 <= 12)", solver)
        self.assertIn("small_final_canonical_packet_chain = small_final_canonical_qp_columns .And. (.Not. norm_to_improve) .And. &", solver)
        self.assertIn("hfb471_small_nocoul_field_takeover_is_enabled() .And. &", solver)
        self.assertIn("hfb472_small_nocoul_expect_ro_mirror_is_enabled() .And. &", solver)
        self.assertIn("hfb473_small_nocoul_expect_mirror_none_is_enabled() .And. &", solver)
        self.assertIn("hfb474_small_nocoul_final_canonical_packet_is_enabled()", solver)
        self.assertIn("small_final_canonical_compact_ak_packet_chain = small_final_canonical_qp_columns .And. &", solver)
        self.assertIn("hfb476_small_nocoul_final_expect_is_enabled() .And. &", solver)
        self.assertIn("hfb477_small_nocoul_compact_ak_packet_is_enabled() .And. &", solver)
        self.assertIn("[HFB477_SMALL_NOCOUL_COMPACT_AK_PACKET_REJECTED]", utilities)
        self.assertIn("HFBTHO_HFB478_J_FROM_RKAK", utilities)
        multipoles = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB478_J_FROM_RKAK", multipoles)
        self.assertIn("(icou == 2) .And. hfb286_icou2_expect_scalar_takeover_is_enabled()", multipoles)
        self.assertIn("hfb300_icou2_final_expect_is_enabled()) Then", multipoles)
        self.assertIn("j_from_rkak = .True.", multipoles)
        self.assertIn("j_device_rkak = .True.", multipoles)
        self.assertIn("rhoN(iosc1,iosc2) = half*rk(n12,m)", multipoles)
        self.assertIn("kappaN(iosc1,iosc2) = -ak(n12,m)", multipoles)
        self.assertIn("large_final_canonical_packet_block = large_final_canonical_packet_block .Or. &", solver)
        self.assertIn("large_final_canonical_tiny_full_packet_bulk = large_final_canonical_qp_columns .And. &", solver)
        self.assertIn("large_final_canonical_tiny_full_packet_bulk .Or. &", solver)
        self.assertIn("small_final_canonical_packet_bulk = large_final_canonical_tiny_full_packet_bulk .Or. &", solver)
        self.assertIn("large_final_canonical_report_only_packet_bulk = large_final_canonical_qp_columns .And. &", solver)
        self.assertIn("large_final_canonical_report_only_packet_bulk .Or. &", solver)
        self.assertIn("large_final_canonical_compact_report_block .Or. &", solver)
        self.assertIn("large_final_canonical_report_only_block .Or. &", solver)
        self.assertIn("hfbdiag.large_final_packet_bulk", solver)
        self.assertIn("small_final_canonical_packet_chain", solver)
        self.assertIn("small_final_canonical_compact_ak_packet_chain", solver)
        self.assertIn("final_canonical_packet_mode = 6", solver)
        self.assertIn("final_canonical_packet_mode = 7", solver)
        self.assertIn("final_canonical_packet_mode = 8", solver)
        self.assertIn("final_canonical_packet_mode = 10", solver)
        self.assertIn("final_canonical_packet_mode = 11", solver)
        self.assertIn("h_ak=qp_packet_ak", solver)
        self.assertIn("ak(n12,m)=qp_packet_ak(n1,n2); ak(n21,m)=qp_packet_ak(n2,n1)", solver)
        self.assertIn("thermal_final_canonical_qp_columns = use_device_hfb_build .And. (icanon /= 0) .And. &", solver)
        self.assertIn("thermal_hfbdiag_gpu_active .And. thermal_rkak_device_build_is_enabled()", solver)
        self.assertIn("large_hfbdiag_enabled_local .And. large_device_qp_enabled_local .And. &", solver)
        self.assertIn("densit_gpu_large_is_enabled() .And. finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("large_d1s_nocoul_source_default = (n00 > 12) .And. finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("large_hfbdiag_enabled_local = hfbdiag_gpu_large_is_enabled() .Or. large_d1s_nocoul_source_default", solver)
        self.assertIn("large_device_qp_enabled_local = hfbdiag_gpu_large_device_qp_is_enabled() .Or. large_d1s_nocoul_source_default", solver)
        self.assertIn("gamdel_large_hfbdiag_enabled_local = hfbdiag_gpu_large_is_enabled() .Or. gamdel_large_d1s_nocoul_source_default", solver)
        self.assertIn("large_d1s_nocoul_expect_source_default = (n00 > 12) .And. finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("(gogny_large_gpu_expect_is_enabled() .Or. large_d1s_nocoul_expect_source_default)", solver)
        self.assertIn("(gogny_large_final_expect_is_enabled() .Or. large_d1s_nocoul_expect_source_default)", solver)
        self.assertIn("large_d1s_nocoul_source_default) .And. &", solver)
        self.assertIn("(gogny_large_gpu_field_is_enabled() .Or. large_d1s_nocoul_expect_source_default) .And. &", solver)
        self.assertIn("gogny_large_mirror_none_unstable_is_enabled() .Or. large_d1s_nocoul_expect_source_default", solver)
        self.assertIn("If (qpvec_device_sync_enabled .Or. large_final_canonical_qp_columns .Or. &", solver)
        self.assertIn("small_final_canonical_qp_columns .Or. thermal_final_canonical_qp_columns) Then", solver)
        self.assertIn("large_final_canonical_metadata_only = large_final_canonical_qp_columns .And. norm_to_improve", solver)
        self.assertIn("large_final_canonical_scalar_metadata_pass = large_final_canonical_metadata_only .And. &", solver)
        self.assertIn("Call gpu_diagonalize_brin_block_device_metadata(nd, ibro, nhhph, nhhpp, buffer, Main_State%d_brin, ier, &", solver)
        self.assertIn("d_qp_pn_active, d_qp_eval_active, qpmeta_diag_offset)", solver)
        self.assertIn("qp_metadata_only_block = large_final_canonical_metadata_only .Or.", solver)
        self.assertIn("If(large_final_canonical_metadata_only .Or. small_final_canonical_metadata_only) Then", solver)
        self.assertIn("HFBTHO_HFB480_SMALL_NOCOUL_FINAL_METADATA", solver + utilities + json.dumps(self.policy))
        self.assertIn("HFBTHO_HFB481_SMALL_NOCOUL_BULK_METADATA", solver + utilities + json.dumps(self.policy))
        self.assertIn("hfbdiag.small_final_metadata_pn_bulk", solver)
        self.assertIn("HFBTHO_HFB482_SMALL_NOCOUL_BULK_FINAL_PACKET", solver + utilities + json.dumps(self.policy))
        self.assertIn("hfbdiag.small_final_packet_bulk", solver)
        self.assertIn("thermal_final_canonical_compact_ak_packet_chain .Or. &", solver)
        self.assertIn("thermal_final_canonical_full_ak_packet_chain .Or. &", solver)
        self.assertIn("thermal_final_canonical_full_noak_packet_chain .Or. &", solver)
        self.assertIn("thermal_final_qp_vu_eval_bulk", solver)
        self.assertIn("Call gpu_diagonalize_brin_block_qp_columns_to_device", solver)
        self.assertIn("hfbdiag.qp_vu_eval_bulk", solver)
        self.assertIn("Subroutine gpu_diagonalize_brin_block_qp_columns_to_device", bridge)
        self.assertIn("c_packet_mode == 10_C_Int", bridge)
        self.assertIn("c_packet_mode == 11_C_Int", bridge)
        self.assertIn(
            "k_pack_thermal_final_paired_canonical_full_report_ak_packet_block",
            (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore"),
        )
        self.assertIn(
            "k_pack_thermal_final_paired_canonical_full_report_noak_packet_block",
            (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore"),
        )
        bulk_call_body = solver.split(
            "Call gpu_diagonalize_brin_block_final_canonical_packet_to_device", 1
        )[1].split("If(ier == 0)", 1)[0]
        self.assertIn("thermal_temperature=Merge(temper, zero, &", bulk_call_body)
        self.assertIn("thermal_final_canonical_compact_ak_packet_chain .Or. &", bulk_call_body)
        self.assertIn("thermal_final_canonical_full_ak_packet_chain .Or. &", bulk_call_body)
        self.assertIn("thermal_final_canonical_full_noak_packet_chain), &", bulk_call_body)
        self.assertIn("d_Vqp=d_RVqp_active, d_Uqp=d_RUqp_active", bulk_call_body)
        self.assertIn("d_pn_all=d_qp_pn_active, d_qp_eval_all=d_qp_eval_active", bulk_call_body)
        self.assertIn("Integer(ipr), Save :: small_final_packet_bulk_capacity = 0", solver)
        self.assertIn("small_final_packet_bulk_host_capacity", solver)
        self.assertIn("Type(C_PTR), Save :: d_small_final_packet_bulk = C_NULL_PTR", solver)
        self.assertIn("Type(C_PTR), Save :: small_final_packet_bulk_host_ptr = C_NULL_PTR", solver)
        self.assertIn("Call gpu_allocate_pinned_double(Int(small_final_canonical_packet_bulk_size, C_INT),", solver)
        self.assertIn("Call C_F_POINTER(small_final_packet_bulk_host_ptr, small_final_packet_bulk,", solver)
        self.assertIn("small_final_packet_bulk_capacity < small_final_canonical_packet_bulk_size", solver)
        self.assertIn("gamdel_brin_cpu_mix_host_capacity", solver)
        self.assertIn("Type(C_PTR), Save :: gamdel_brin_cpu_mix_host_ptr = C_NULL_PTR", solver)
        self.assertIn("Call gpu_allocate_pinned_double(Int(Size(brin), C_INT), gamdel_brin_cpu_mix_host_ptr)", solver)
        self.assertIn("Call C_F_POINTER(gamdel_brin_cpu_mix_host_ptr, gamdel_brin_cpu_mix_host, [Size(brin)])", solver)
        self.assertIn("gamdel_brin_cpu_mix_host(1:Size(brin)) = brin", solver)
        self.assertIn(
            "Call gpu_brin_publish_host_transaction(gamdel_brin_cpu_mix_host(1:Size(brin)), iiter, &",
            solver,
        )
        self.assertIn("'gamdel.brin_cpu_mix', brin_seed_success, brin_seed_must_stop", solver)
        self.assertIn("[HFB450_FINAL_CANONICAL_METADATA]", solver)
        self.assertIn("If (((icanon == 0) .Or. large_final_canonical_qp_columns .Or. &", solver)
        self.assertIn("small_final_canonical_qp_columns .Or. thermal_final_canonical_qp_columns) .And. &", solver)
        self.assertIn("' final_canonical=', large_final_canonical_qp_columns .Or. &", solver)
        self.assertIn("small_final_canonical_qp_columns .Or. thermal_final_canonical_qp_columns", solver)
        self.assertIn("'hfbdiag.full_eigenvectors'", bridge)
        self.assertIn("'hfbdiag.full_eigenvalues'", bridge)
        self.assertIn("gpu_diagonalize_brin_block_qp_columns_cached_c", bridge)
        self.assertIn("gpu_hfbdiag_qp_vu_columns_cached_device", bridge)
        self.assertIn("'hfbdiag.qp_vu_eval'", bridge)
        self.assertIn("c_packet_mode == 6_C_Int", bridge)
        self.assertIn("c_packet_mode == 7_C_Int", bridge)
        self.assertIn("h_ak(i,j) = h_packet_flat(matrix_size + idx)", bridge)
        kernels = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("k_pack_final_paired_canonical_report_ak_packet_block", kernels)
        self.assertIn("k_pack_final_paired_canonical_compact_report_ak_packet_block", kernels)
        self.assertIn("d_packet[idx] = -0.5 * kappa", kernels)
        self.assertNotIn("'hfbdiag.qp_eigenvalues'", bridge)
        self.assertNotIn("'hfbdiag.qp_vu_columns'", bridge)
        self.assertNotIn("'hfbdiag.qp_v_columns'", bridge)
        self.assertNotIn("'hfbdiag.qp_u_columns'", bridge)

    def test_hfbdiag_qp_column_publication_packs_vu_before_d2h(self) -> None:
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("__global__ void k_pack_vu_columns_block", hfbdiag)
        self.assertIn("d_vu_cols[idx] = d_eigenvectors[n + col * nhfb]", hfbdiag)
        self.assertIn("d_vu_cols[uv_size + idx] = d_eigenvectors[(nd + n) + col * nhfb]", hfbdiag)
        self.assertIn("__global__ void k_pack_vu_columns_eval_block", hfbdiag)
        self.assertIn("d_vu_eval[2 * uv_size + idx] = d_eigenvalues[nd + idx]", hfbdiag)
        self.assertIn("static double* d_hfbdiag_qp_vu_cols_cached", hfbdiag)
        self.assertIn("ensure_hfbdiag_qp_vu_cols", hfbdiag)
        self.assertIn("cudaFree(d_hfbdiag_qp_vu_cols_cached)", hfbdiag)
        self.assertIn("void gpu_diagonalize_brin_block_qp_columns_cached_device", hfbdiag)
        self.assertIn("k_pack_vu_columns_eval_block<<<((nd * nd) + 255) / 256, 256>>>", hfbdiag)
        qp_columns = bridge.split("Subroutine gpu_diagonalize_brin_block_qp_columns(nd", 1)[1].split(
            "End Subroutine gpu_diagonalize_brin_block_qp_columns", 1
        )[0]
        self.assertIn("Call gpu_diagonalize_brin_block_qp_columns_cached_c", qp_columns)
        self.assertIn("d_VUcols = gpu_hfbdiag_qp_vu_columns_cached_device()", qp_columns)
        self.assertNotIn("gpu_hfbdiag_eigenvalues_cached_device", bridge)
        self.assertIn("vu_eval_size = 2*nd*nd + nd", qp_columns)
        self.assertIn("Call gpu_get_matrix_d2h(Int(vu_eval_size, C_Int), 1_C_Int, d_VUcols, h_vu_eval_flat)", qp_columns)
        self.assertIn("Call gpu_transfer_audit_end('hfbdiag.qp_vu_eval', 'D2H', Int(vu_eval_size, i8) * 8_i8, audit_t0)", qp_columns)
        self.assertIn("h_qp_cols(1:nd,1:nd) = Reshape(h_vu_eval_flat(1:nd*nd), (/ nd, nd /))", qp_columns)
        self.assertIn("h_qp_cols(nd+1:2*nd,1:nd) = Reshape(h_vu_eval_flat(nd*nd+1:2*nd*nd), (/ nd, nd /))", qp_columns)
        self.assertIn("h_qp_eval(1:nd) = h_vu_eval_flat(2*nd*nd+1:2*nd*nd+nd)", qp_columns)
        self.assertNotIn("Call gpu_allocate_matrices(c_nhfb, c_nhfb, d_A)", qp_columns)
        self.assertNotIn("Call gpu_allocate_matrices(Int(2*nd*nd, C_Int), 1_C_Int, d_VUcols)", qp_columns)
        self.assertNotIn("Call gpu_get_vector_segment_d2h(c_nd, c_nd", qp_columns)
        self.assertNotIn("Call gpu_free(d_VUcols)", qp_columns)
        self.assertNotIn("Call gpu_free(d_A)", qp_columns)
        self.assertNotIn("Call gpu_free(d_W)", qp_columns)

    def test_hfbdiag_queue_all_timing_uses_cached_events(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        finalizer = hfbdiag.split("void gpu_hfbdiag_scratch_finalize()", 1)[1].split(
            "void gpu_diagonalize_brin_blocks_device_metadata_cached", 1
        )[0]
        self.assertIn("h_hfbdiag_queue_build_start_events_cached", hfbdiag)
        self.assertIn("ensure_hfbdiag_queue_timing_event_cache", hfbdiag)
        self.assertIn("release_hfbdiag_queue_timing_event_cache", hfbdiag)
        self.assertIn("resize_hfbdiag_queue_event_array", hfbdiag)
        self.assertIn("hfbdiag queue-all timing disabled for this batch", hfbdiag)
        self.assertIn("release_hfbdiag_queue_timing_event_cache();", finalizer)
        self.assertIn("ensure_hfbdiag_queue_timing_event_cache(nb)", hfbdiag)
        self.assertNotIn("calloc((size_t)nb, sizeof(cudaEvent_t))", hfbdiag)
        self.assertNotIn("cleanup_hfbdiag_queue_timing_events", hfbdiag)

    def test_hfbdiag_default_stream_count_is_twenty_four_with_env_override(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        stream_count = hfbdiag.split("static int hfbdiag_batch_stream_count()", 1)[1].split(
            "static bool hfbdiag_batch_queue_all_enabled()", 1
        )[0]
        self.assertIn("const char* env = getenv(\"HFBTHO_HFBDIAG_BATCH_STREAMS\")", stream_count)
        self.assertIn("int requested = 16;", stream_count)
        self.assertIn("requested = atoi(env);", stream_count)

    def test_hfbdiag_cusolver_devinfo_is_not_prezeroed_per_block(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("d_hfbdiag_info_batch_cached + ib", hfbdiag)
        self.assertNotIn("cudaMemset(d_hfbdiag_info_batch_cached", hfbdiag)
        self.assertNotIn("cudaMemsetAsync(d_hfbdiag_info_stream_cached", hfbdiag)
        self.assertNotIn("cudaMemset(d_info_cached, 0, sizeof(int))", hfbdiag)

    def test_hfbdiag_queue_all_writes_devinfo_directly_to_batch_slot(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("d_hfbdiag_work_stream_cached[lane], lwork, d_hfbdiag_info_batch_cached + ib", hfbdiag)
        self.assertNotIn("cudaMemcpyAsync(\n                    d_hfbdiag_info_batch_cached + ib", hfbdiag)

    def test_hfbdiag_single_handle_solver_workspace_is_cached(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        helper = hfbdiag.split("static bool ensure_hfbdiag_default_solver_workspace", 1)[1].split(
            "static bool ensure_hfbdiag_canonical_scratch", 1
        )[0]
        qp_columns = hfbdiag.split("void gpu_diagonalize_brin_block_qp_columns_cached_device", 1)[1].split(
            "void gpu_diagonalize_brin_block_final_canonical_packet_cached_device", 1
        )[0]
        final_packet = hfbdiag.split("void gpu_diagonalize_brin_block_final_canonical_packet_cached_device", 1)[1].split(
            "void gpu_diagonalize_brin_block_device_metadata_cached", 1
        )[0]
        metadata = hfbdiag.split("void gpu_diagonalize_brin_block_device_metadata_cached", 1)[1].split(
            "static bool ensure_hfbdiag_info_batch", 1
        )[0]
        batch_single_lane = hfbdiag.split("if (lane_count <= 1) {", 1)[1].split(
            "        } else {", 1
        )[0]
        eigensolver = hfbdiag.split("void gpu_hfbdiag_eigensolver", 1)[1].split(
            "void gpu_extract_vu_from_eigensystem", 1
        )[0]
        finalizer = hfbdiag.split("void gpu_hfbdiag_scratch_finalize()", 1)[1].split(
            "for (int lane = 0; lane < MAX_STREAMS; ++lane)", 1
        )[0]

        self.assertIn("hfbdiag_default_lwork_cached", hfbdiag)
        self.assertIn("hfbdiag_default_lwork_nhfb_cached", hfbdiag)
        self.assertIn("cusolverDnDsyevd_bufferSize", helper)
        self.assertIn("hfbdiag_default_lwork_nhfb_cached < nhfb", helper)
        self.assertIn("d_work_size_cached < required_bytes", helper)
        self.assertIn("hfbdiag_default_lwork_cached = 0;", finalizer)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(nhfb, &lwork", qp_columns)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(nhfb, &lwork", final_packet)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(nd, &can_lwork", final_packet)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(nhfb, &lwork", metadata)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(max_nhfb, &batch_lwork", batch_single_lane)
        self.assertIn("ensure_hfbdiag_default_solver_workspace(nhfb, &lwork", eigensolver)
        self.assertNotIn("cusolverDnDsyevd_bufferSize", qp_columns)
        self.assertNotIn("cusolverDnDsyevd_bufferSize", final_packet)
        self.assertNotIn("cusolverDnDsyevd_bufferSize", metadata)
        self.assertNotIn("cusolverDnDsyevd_bufferSize", batch_single_lane)
        self.assertNotIn("cusolverDnDsyevd_bufferSize", eigensolver)

    def test_hfbdiag_queue_all_uses_lane_events_before_info_copy(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        finalizer = hfbdiag.split("void gpu_hfbdiag_scratch_finalize()", 1)[1].split(
            "void gpu_diagonalize_brin_blocks_device_metadata_cached", 1
        )[0]
        queue_all = hfbdiag.split("const bool queue_all_blocks = hfbdiag_batch_queue_all_enabled();", 1)[1].split(
            "        } else {\n        for (int base = 0; base < nb; base += lane_count)", 1
        )[0]
        queue_wait = queue_all.split("if (ensure_hfbdiag_lane_done_event_cache(lane_count))", 1)[1].split(
            "} else {\n                for (int lane = 0; lane < lane_count; ++lane) {", 1
        )[0]
        self.assertIn("h_hfbdiag_lane_done_events_cached[MAX_STREAMS]", hfbdiag)
        self.assertIn("cudaEventCreateWithFlags(&h_hfbdiag_lane_done_events_cached[lane]", hfbdiag)
        self.assertIn("cudaEventDisableTiming", hfbdiag)
        self.assertIn("release_hfbdiag_lane_done_event_cache();", finalizer)
        compact_queue_wait = "".join(queue_wait.split())
        self.assertIn(
            "cudaEventRecord(h_hfbdiag_lane_done_events_cached[lane],streams[lane])",
            compact_queue_wait,
        )
        self.assertIn(
            "cudaStreamWaitEvent(0,h_hfbdiag_lane_done_events_cached[lane],0)",
            compact_queue_wait,
        )
        self.assertIn(
            "hfbdiag_audited_memcpy(h_info,d_hfbdiag_info_batch_cached",
            compact_queue_wait,
        )
        error_join = compact_queue_wait.index("if(!queue_join_ok)")
        recovery_sync = compact_queue_wait.index(
            "cudaStreamSynchronize(streams[lane])", error_join
        )
        info_copy = compact_queue_wait.index(
            "hfbdiag_audited_memcpy(h_info,d_hfbdiag_info_batch_cached"
        )
        self.assertLess(error_join, recovery_sync)
        self.assertLess(recovery_sync, info_copy)

    def test_hfbdiag_nonblocking_streams_have_explicit_default_dependency(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")
        finalizer = hfbdiag.split("void gpu_hfbdiag_scratch_finalize()", 1)[1].split(
            "void gpu_diagonalize_brin_blocks_device_metadata_cached", 1
        )[0]
        init_streams = hfbdiag.split("void init_streams(int count)", 1)[1].split(
            "static bool ensure_hfbdiag_stream_scratch", 1
        )[0]
        batch_parallel = hfbdiag.split("} else {\n        init_streams(lane_count);", 1)[1].split(
            "        if (!ensure_hfbdiag_host_int_scratch", 1
        )[0]

        self.assertIn("HFBTHO_HFB578_HFBDIAG_NONBLOCKING_STREAMS", hfbdiag)
        self.assertIn("HFBTHO_HFB578_HFBDIAG_NONBLOCKING_STREAMS", policy)
        self.assertIn("hfb578_hfbdiag_nonblocking_streams_cached = true", hfbdiag)
        compact_hfbdiag = "".join(hfbdiag.split())
        self.assertIn(
            "cudaStreamCreateWithFlags(&streams[i],cudaStreamNonBlocking)",
            "".join(init_streams.split()),
        )
        self.assertIn("h_hfbdiag_default_ready_event_cached", hfbdiag)
        self.assertIn(
            "cudaEventCreateWithFlags(&h_hfbdiag_default_ready_event_cached",
            compact_hfbdiag,
        )
        self.assertIn(
            "cudaEventRecord(h_hfbdiag_default_ready_event_cached,0)",
            compact_hfbdiag,
        )
        self.assertIn(
            "cudaStreamWaitEvent(streams[lane],h_hfbdiag_default_ready_event_cached,0)",
            compact_hfbdiag,
        )
        self.assertIn(
            "if(!hfbdiag_worker_streams_wait_for_default(lane_count))",
            compact_source(batch_parallel),
        )
        self.assertIn(
            "cudaEventDestroy(h_hfbdiag_default_ready_event_cached)",
            "".join(finalizer.split()),
        )

    def test_hfbdiag_queue_all_lane_plan_is_cached_with_opt_out(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        policy = POLICY.read_text(encoding="utf-8")
        queue_all = hfbdiag.split("const bool queue_all_blocks = hfbdiag_batch_queue_all_enabled();", 1)[1].split(
            "} else {\n        for (int base = 0; base < nb; base += lane_count)", 1
        )[0]
        finalizer = hfbdiag.split("void gpu_hfbdiag_scratch_finalize()", 1)[1].split(
            "static bool ensure_hfbdiag_scratch", 1
        )[0]

        self.assertIn("HFBTHO_HFB579_HFBDIAG_PLAN_CACHE", hfbdiag)
        self.assertIn("HFBTHO_HFB579_HFBDIAG_PLAN_CACHE", policy)
        self.assertIn("hfb579_hfbdiag_plan_cache_cached = true", hfbdiag)
        self.assertIn("hfbdiag_lane_plan_cache_matches(nb, lane_count, queue_balance, h_id)", queue_all)
        self.assertIn("hfbdiag_lane_plan_cache_store(nb, lane_count, queue_balance, h_id, lane_max_nhfb)", queue_all)
        self.assertIn("plan_cache_hit=%d", queue_all)
        self.assertIn("h_hfbdiag_lane_plan_id_cached[ib] != h_id[ib]", hfbdiag)
        self.assertIn("free(h_hfbdiag_lane_plan_id_cached);", finalizer)
        self.assertIn("invalidate_hfbdiag_lane_plan_cache();", finalizer)

    def test_gamdel_gogny_has_no_dead_debug_counter_copy(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        gamdel = gogny.split(
            "Subroutine gamdel_gogny(success, force_cpu_diagnostic)", 1
        )[1].split(
            "End Subroutine gamdel_gogny", 1
        )[0]
        self.assertNotIn("d_debug_count", gamdel)
        self.assertNotIn("debug_count_gpu", gamdel)
        self.assertNotIn("debug_event_count", gamdel)
        self.assertNotIn("gpu_copy_integers_d2h(1", gamdel)
        self.assertNotIn("COUNTER-STRIKE", gamdel)

    def test_constrained_source_default_field_envelope_is_explicitly_finite_range_without_coulomb_gaussian(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        envelope = gogny.split("constrained_gpu_default_ok =", 1)[1].split(
            "allow_gpu_constrained =", 1
        )[0]

        for guard in (
            "finite_range",
            "(.Not. coulomb_gaussian)",
            "Trim(skyrme) == 'D1S'",
            "icou == 0",
            "(numberCons == 1)",
            "(multLambda(1) == 2)",
            "(.Not. neck_constraints)",
            "(.Not. switch_on_temperature)",
            "(.Not. pairing_regularization)",
            "(.Not. collective_inertia)",
            "(.Not. fission_fragments)",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, envelope)

        override = gogny.split(
            "Call load_gpu_owner_logical_env('HFBTHO_GOGNY_GPU_CONSTRAINED'", 1
        )[1].split("If(gogny_constrained_env_opt_out .And. numberCons > 0)", 1)[0]
        self.assertIn("allow_gpu_constrained = constrained_gpu_default_ok", override)
        self.assertNotIn("allow_gpu_constrained = .True.", override)

    def test_constrained_owner_policy_metadata_names_exact_quadrupole_envelope(self) -> None:
        exact_owner_switches = (
            "HFBTHO_HFB992_CONSTRAINED_HFBDIAG_QP_BRIDGE",
            "HFBTHO_HFB993_CONSTRAINED_BRIN_TAIL_SYNC",
            "HFBTHO_HFB994_CONSTRAINED_LAGRANGE_QP_BRIDGE",
            "HFBTHO_HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE",
            "HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP",
            "HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK",
            "HFBTHO_HFB999_CONSTRAINED_LAGRANGE_DEVICE_METADATA",
            "HFBTHO_HFB1000_CONSTRAINED_LAGRANGE_FIELD_CACHE",
            "HFBTHO_HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP",
            "HFBTHO_HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH",
            "HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR",
            "HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET",
            "HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET",
            "HFBTHO_HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP",
            "HFBTHO_HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR",
            "HFBTHO_HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE",
            "HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR",
        )
        for name in exact_owner_switches:
            with self.subTest(switch=name):
                entries = self.matching_policy_entries(name)
                self.assertEqual(len(entries), 1)
                self.assertIn("lambda=2", entries[0]["note"])

        constrained_control = self.matching_policy_entries("HFBTHO_GOGNY_GPU_CONSTRAINED")
        self.assertEqual(len(constrained_control), 1)
        self.assertIn("cannot force other constraint orders", constrained_control[0]["note"])

        support = json.loads((ROOT / "tools" / "gogny_support_matrix.json").read_text(encoding="utf-8"))
        capability_note = support["capability_classes"]["constrained-d1s-field"]
        self.assertIn("numberCons=1, lambda=2", capability_note)

    def test_hfb1026_hybrid_owner_policy_is_validation_only(self) -> None:
        name = "HFBTHO_HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU"
        entries = self.matching_policy_entries(name)
        self.assertEqual(len(entries), 1)
        entry = entries[0]
        self.assertEqual(entry["status"], "validation-opt-in")
        for phrase in (
            "Default-off",
            "numberCons=1, lambda=2",
            "source-default device field/rk-ak/Broyden",
            "CPU hfbdiag",
            "CPU getLagrange",
            "same-iteration host-QP publish epoch",
            "full GPU density mirror",
            "never be campaign-emitted",
            "source default",
        ):
            with self.subTest(phrase=phrase):
                self.assertIn(phrase, entry["note"])

    def test_constrained_authoritative_gpu_owners_are_quadrupole_only(self) -> None:
        """A single constraint is not sufficient: only the validated lambda=2 path owns GPU state."""
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")

        gates = {
            "source-default field": gogny.split("constrained_gpu_default_ok =", 1)[1].split(
                "allow_gpu_constrained =", 1
            )[0],
            "HFB992 QP bridge": solver.split(
                "constrained_d1s_hfbdiag_qp_bridge = hfb992_constrained_hfbdiag_qp_bridge_is_enabled() .And. &",
                1,
            )[1].split("constrained_d1s_lagrange_qp_bridge =", 1)[0],
            "resident rkak publish": solver.split(
                "constrained_d1s_rkak_device_publish = rkak_device_build_is_enabled() .And. finite_range .And. &",
                1,
            )[1].split("constrained_d1s_final_rkak_device_publish =", 1)[0],
            "final rkak publish": solver.split(
                "constrained_d1s_final_rkak_device_publish = rkak_device_build_is_enabled() .And. finite_range .And. &",
                1,
            )[1].split("constrained_d1s_initial_rkak_bootstrap =", 1)[0],
            "initial rkak bootstrap": solver.split(
                "constrained_d1s_initial_rkak_bootstrap = hfb1009_constrained_initial_rkak_bootstrap_is_enabled() .And. &",
                1,
            )[1].split("rkak_device_build_enabled_local =", 1)[0],
            "device Broyden": solver.split("constrained_device_broyden_active = finite_range", 1)[1].split(
                "constrained_brin_tail_sync_active =", 1
            )[0],
            "HFB995 density bridge": solver.split(
                "constrained_d1s_densit_gpu_bridge_active = hfb995_constrained_densit_gpu_bridge_is_enabled() .And. &",
                1,
            )[1].split("constrained_d1s_local_density_mirror_active =", 1)[0],
            "HFB1007 finite-range Jx packet": solver.split(
                "constrained_finite_range_jx_packet_active = hfb1007_constrained_finite_range_jx_packet_is_enabled() .And. &",
                1,
            )[1].split("constrained_finite_range_jx_csr_active =", 1)[0],
            "HFB994 Lagrange bridge": solver.split("constrained_lagrange_qp_bridge_requested = &", 1)[1].split(
                "constrained_lagrange_qp_bridge_active =", 1
            )[0],
            "HFB1006 density/kinetic packet": densit.split(
                "constrained_density_kinetic_packet_active = d1s_ro_dj_bulk_mirror_active .And. &",
                1,
            )[1].split("constrained_d1s_full_density_mirror_bulk_active =", 1)[0],
            "HFB997 full density mirror": densit.split(
                "constrained_d1s_full_density_mirror_bulk_active = host_mirror_mode == densit_host_mirror_full .And. &",
                1,
            )[1].split("full_density_mirror_bulk_active =", 1)[0],
        }
        for owner, gate in gates.items():
            with self.subTest(owner=owner):
                self.assertIn("(numberCons == 1)", gate)
                self.assertIn("(multLambda(1) == 2)", gate)

        q40 = (ROOT / "data" / "hfbtho_NAMELIST_Dy152_N14_gogny_q40.dat").read_text(
            encoding="utf-8", errors="ignore"
        )
        constraints = q40.split("&HFBTHO_CONSTRAINTS", 1)[1].split("/", 1)[0]
        self.assertIn("lambda_values = 1, 2, 3, 4, 5, 6, 7, 8", constraints)
        self.assertIn("lambda_active = 0, 0, 0, 1, 0, 0, 0, 0", constraints)

    def test_hfbdiag_fuses_vu_extract_and_qp_metadata_when_vu_requested(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("__global__ void k_extract_vu_and_store_qp_metadata_block", hfbdiag)
        self.assertIn("d_Uqp[uv_offset + idx]", hfbdiag)
        self.assertIn("d_Vqp[uv_offset + idx]", hfbdiag)
        self.assertIn("d_pn_all[qp_offset + k] = sum", hfbdiag)
        self.assertIn("d_qp_eval_all[qp_offset + k] = d_eigenvalues[nd + k]", hfbdiag)
        self.assertGreaterEqual(hfbdiag.count("k_extract_vu_and_store_qp_metadata_block<<<"), 4)

    def test_hfbdiag_fuses_matrix_zero_and_construction(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("__global__ void k_fill_hfbmat_block", hfbdiag)
        self.assertIn("CUBLAS_FILL_MODE_LOWER", hfbdiag)
        self.assertIn("d_hfbmat[n1_0 + n2_0 * nhfb] = hla", hfbdiag)
        self.assertIn("d_hfbmat[nd2_0 + n1_0 * nhfb] = dla", hfbdiag)
        self.assertIn("d_hfbmat[nd1_0 + n2_0 * nhfb] = dla", hfbdiag)
        self.assertIn("d_hfbmat[nd1_0 + nd2_0 * nhfb] = -hla", hfbdiag)
        self.assertIn("hfbdiag_fill_grid", hfbdiag)
        self.assertIn("k_fill_hfbmat_block<<<", hfbdiag)
        self.assertNotIn("cudaMemsetAsync(d_hfbdiag_A_stream_cached", hfbdiag)
        self.assertNotIn("cudaMemset(d_hfbdiag_A_cached", hfbdiag)

    def test_hfbdiag_batch_info_memset_is_invalid_block_guard_only(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("int valid_hfb_blocks = 0", hfbdiag)
        self.assertIn("valid_hfb_blocks += 1", hfbdiag)
        self.assertIn("if (valid_hfb_blocks < nb)", hfbdiag)
        self.assertIn("while (assigned_blocks < valid_hfb_blocks)", hfbdiag)
        self.assertNotIn("int valid_blocks = 0", hfbdiag)

    def test_hfb353_gogny_field_point_trace_is_low_copy_audit_only(self) -> None:
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE", gogny)
        self.assertIn("HFBTHO_HFB353_GOGNY_FIELD_POINT_TRACE_EXTRA_IDX", gogny)
        self.assertIn("[HFB353_GOGNY_FIELD_POINT]", gogny)
        self.assertIn("hfb353_capture_device_vector_points", gogny)
        self.assertIn("gpu_get_vector_segment_d2h(Int(lo_idx - 1", gogny)
        self.assertIn("increment_minus_packed", gogny)
        self.assertIn("Do iw=lout,lfile", gogny)
        self.assertIn("1661", gogny)

    def test_hfb354_broyden_entry_trace_is_low_copy_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB354_BROYDEN_ENTRY_TRACE", solver)
        self.assertIn("HFBTHO_HFB354_BROYDEN_ENTRY_TRACE_EXTRA_IDX", solver)
        self.assertIn("[HFB354_BROYDEN_ENTRY_GATE]", solver)
        self.assertIn("[HFB354_BROYDEN_ENTRY_POINT]", solver)
        self.assertIn("[HFB354_BROYDEN_ENTRY_MAX]", solver)
        self.assertIn("hfb354_capture_device_points", solver)
        self.assertIn("gpu_get_vector_segment_d2h(Int(lo_idx - 1", solver)
        self.assertIn("gpu_broyden_last_residual_pair", solver)
        self.assertIn("max_only", solver)
        self.assertIn("1661", solver)

    def test_hfb355_decision_trace_is_preserved_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("HFBTHO_HFB355_DECISION_TRACE", solver)
        self.assertIn("HFBTHO_HFB355_DECISION_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB355_DECISION_TRACE_END", solver)
        self.assertIn("[HFB355_ROW_EMIT]", solver)
        self.assertIn("[HFB355_STOP_DECISION]", solver)
        self.assertIn("[HFB355_XMIX_DECISION]", solver)
        self.assertIn("host_residual_source=", solver)
        self.assertIn("brout_workspace", solver)
        self.assertIn("host_brout_minus_brin_at_idx", solver)
        self.assertIn(
            "hfb355_decision_trace_enabled = hfb355_decision_trace_enabled .And. hfb347_stop_trace_supported",
            solver,
        )

    def test_hfb356_broyden_latch_trace_is_low_perturbation_audit_only(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE", kernels)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_START", kernels)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_END", kernels)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE", solver)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE_END", solver)
        self.assertIn("[HFB356_BROYDEN_LATCH_SUMMARY]", kernels)
        self.assertIn("[HFB356_BROYDEN_LATCH_POINT]", kernels)
        self.assertIn("hfb356_broyden_latch_record", kernels)
        self.assertIn("gpu_broyden_latch_config", bridge)
        self.assertIn("gpu_broyden_latch_config", solver)
        self.assertIn("gpu_broyden_latch_report", bridge)
        self.assertIn("gpu_broyden_latch_report", solver)
        self.assertIn("HFBTHO_HFB356_BROYDEN_LATCH_TRACE", policy)
        self.assertIn("gpu_broyden_last_residual", solver)
        self.assertIn("gpu_broyden_last_residual_pair", solver)

    def test_hfb357_cpu_broyden_latch_trace_matches_hfb356_shape(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB357_CPU_BROYDEN_LATCH_TRACE", solver)
        self.assertIn("HFBTHO_HFB357_CPU_BROYDEN_LATCH_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB357_CPU_BROYDEN_LATCH_TRACE_END", solver)
        self.assertIn("[HFB357_CPU_BROYDEN_LATCH_SUMMARY]", solver)
        self.assertIn("[HFB357_CPU_BROYDEN_LATCH_POINT]", solver)
        self.assertIn("hfb357_cpu_broyden_latch_record", solver)
        self.assertIn("hfb357_cpu_broyden_latch_report", solver)
        self.assertIn("hfb357_cpu_broyden_latch_capacity", solver)
        self.assertIn("residual_check=", solver)
        self.assertIn("HFBTHO_HFB357_CPU_BROYDEN_LATCH_TRACE", policy)

    def test_hfb361_local_pack_shadow_is_default_off_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB361_LOCAL_PACK_SHADOW", solver)
        self.assertIn("HFBTHO_HFB361_LOCAL_PACK_SHADOW_START", solver)
        self.assertIn("HFBTHO_HFB361_LOCAL_PACK_SHADOW_END", solver)
        self.assertIn("HFBTHO_HFB361_LOCAL_PACK_SHADOW_EXTRA_IDX", solver)
        self.assertIn("[HFB361_LOCAL_PACK_SHADOW]", solver)
        self.assertIn("do_hfb361_local_pack_shadow", solver)
        self.assertIn("hfb361_local_pack_shadow_report", solver)
        self.assertIn("1018_ipr, 1334_ipr, 1348_ipr, 1661_ipr", solver)
        self.assertIn("trace_gate=', 'HFBTHO_HFB361_LOCAL_PACK_SHADOW'", solver)
        self.assertIn("HFBTHO_HFB361_LOCAL_PACK_SHADOW", policy)

    def test_hfb362_field_state_trace_is_default_off_audit_only(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_HFB362_FIELD_STATE_TRACE", solver)
        self.assertIn("HFBTHO_HFB362_FIELD_STATE_TRACE_START", solver)
        self.assertIn("HFBTHO_HFB362_FIELD_STATE_TRACE_END", solver)
        self.assertIn("HFBTHO_HFB362_FIELD_STATE_TRACE_EXTRA_IDX", solver)
        self.assertIn("[HFB362_FIELD_STATE_TRACE]", solver)
        self.assertIn("[HFB362_FIELD_STATE_GATE]", solver)
        self.assertIn("do_hfb362_field_state_trace", solver)
        self.assertIn("hfb362_field_state_trace_report", solver)
        self.assertIn("1018_ipr, 1334_ipr, 1348_ipr, 1661_ipr", solver)
        self.assertIn("trace_gate=', 'HFBTHO_HFB362_FIELD_STATE_TRACE'", solver)
        self.assertIn("HFBTHO_HFB362_FIELD_STATE_TRACE", policy)

    def test_expect_skip_iter_j_is_unconstrained_and_final_preserving(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        registry = (ROOT / "tools" / "gogny_env_switch_registry.json").read_text(encoding="utf-8")
        self.assertIn("HFBTHO_EXPECT_SKIP_ITER_J", utilities)
        self.assertIn(
            "If(expect_skip_iter_j_is_enabled() .And. (.Not. lpr) .And. (numberCons == 0)) average_J = .False.",
            solver,
        )
        self.assertNotIn("expect_skip_iter_j_is_enabled() .And. n00 > 12 .And. (.Not. lpr)", solver)
        self.assertIn("final/report expect() still computes <J^2>", registry)

    def test_cpu_hfbdiag_initializes_every_common_gpu_policy_consumer_fail_closed(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        cpu_policy = solver.split(
            "! These policy variables are consumed by the common CPU diagonalization", 1
        )[1].split("#endif", 1)[0]
        for flag in (
            "block_hfbdiag_wel_qp_bridge_trace",
            "block_device_alambda_active",
            "hfb743_force_family_scalar_cpu_order_active",
            "hfb744_force_family_scalar_host_packet_active",
            "hfb745_force_family_scalar_host_packet_bulk_active",
            "hfb746_force_family_scalar_pair_bulk_active",
            "hfb747_force_family_final_packet_active",
            "hfb748_force_family_device_scalar_norm_active",
            "hfb748_force_family_device_scalar_norm_pass",
            "hfb750_force_family_canonical_norm_qp_bulk_active",
            "hfb754_force_family_packet_source_default",
            "hfb772_force_family_zero_pairing_norm_shortcut_active",
            "hfb803_small_nocoul_scalar_cpu_order_active",
            "thermal_rkak_input_trace_enabled_local",
            "thermal_rkak_contrib_trace_enabled_local",
        ):
            with self.subTest(flag=flag):
                self.assertIn(f"{flag} = .False.", cpu_policy)
        self.assertIn("gogny_small_final_force_ok = (Trim(skyrme) == 'D1S')", cpu_policy)

    def test_cpu_expect_clamps_all_device_ownership_and_forces_full_density_mirror(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        cpu_policy = solver.split(
            "CPU-only build: environment opt-ins and source-default predicates", 1
        )[1].split("#endif", 1)[0]

        self.assertIn("average_J = .True.", cpu_policy)
        for flag in (
            "gpu_expect_takeover_active",
            "small_nocoul_expect_mirror_none_active",
            "hfb842_icoum5_full_device_density_active",
            "hfb885_small_nocoul_full_device_density_active",
            "coulg_full_device_density_active",
            "d1s_nocoul_local_density_mirror_active",
            "hfb659_ro_only_spin_device_requested",
            "block_wel_device_densit_active",
            "hfb769_force_family_mirror_none_active",
            "constrained_d1s_densit_gpu_bridge_active",
            "hfb1026_constrained_cpu_hfbdiag_densit_gpu_active",
            "constrained_finite_range_jx_csr_active",
        ):
            with self.subTest(flag=flag):
                self.assertIn(f"{flag} = .False.", cpu_policy)

        final_assertion = solver.split(
            "Final assertion at the ownership boundary", 1
        )[1].split("#endif", 1)[0]
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_full)", final_assertion)

    def test_hfb479_device_j_from_resident_rkak_is_policy_tracked(self) -> None:
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy = (ROOT / "tools" / "gogny_solver_env_policy.json").read_text(encoding="utf-8")
        body = reductions.split("void gpu_jx_from_rkak_reductions", 1)[1].split(
            "void gpu_jx_from_thermal_packet_reductions", 1
        )[0]
        self.assertIn("HFBTHO_HFB479_J_DEVICE_RKAK", multipole)
        self.assertIn("gpu_state_rkak_is_ready()", multipole)
        self.assertIn("gpu_jx_from_rkak_reductions", bridge)
        self.assertIn("k_jx_from_rkak_reduce", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all", reductions)
        self.assertIn("k_jx_from_rkak_reduce_all<<<", body)
        self.assertNotIn("k_jx_from_rkak_reduce<<<", body)
        self.assertIn("jx_cache_ready", reductions)
        self.assertIn("gpu_jx_cache_signature", reductions)
        self.assertIn("gpu_jx_packet_buffer", reductions)
        self.assertIn("gpu_jx_compact_packet_buffer", reductions)
        self.assertIn("gpu_jx_u16_metadata_fits", reductions)
        self.assertIn("k_jx_expand_u16_packet", reductions)
        self.assertIn("gpu_jx_refresh_cache_packet", reductions)
        self.assertIn("gpu_jx_release_host_packet", reductions)
        self.assertIn("gpu_jx_release_compact_host_packet", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_jx_packet_cached", reductions)
        self.assertIn("cudaHostAlloc((void**)&h_jx_compact_packet_cached", reductions)
        self.assertIn('"multipole.jx_cache.packet"', reductions)
        self.assertIn('"multipole.jx_cache.compact16_packet"', reductions)
        self.assertNotIn('"multipole.jx_cache.val"', reductions)
        self.assertIn("HFBTHO_HFB479_J_DEVICE_RKAK", policy)
        self.assertIn("j_device_rkak = .True.", multipole)
        self.assertIn("Subroutine ensure_jx_tot_c_cache()", multipole)
        self.assertIn("jx_tot_cache_row0_c", multipole)
        self.assertIn("jx_tot_cache_id_c", multipole)
        self.assertIn("Call ensure_jx_tot_c_cache()", multipole)
        self.assertNotIn("Allocate(jx_row0_c", multipole)

    def test_hfb713_thermal_packet_device_j_uses_final_packet_semantics(self) -> None:
        multipole = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        body = reductions.split("void gpu_jx_from_thermal_packet_reductions", 1)[1].split(
            "void gpu_expect_multipole_reductions", 1
        )[0]
        self.assertIn("gpu_jx_from_thermal_packet_reductions", bridge)
        self.assertIn("k_jx_from_thermal_packet_reduce", reductions)
        self.assertIn("k_jx_from_thermal_packet_reduce_all", reductions)
        self.assertIn("k_jx_from_thermal_packet_reduce_all<<<", body)
        self.assertNotIn("k_jx_from_thermal_packet_reduce<<<", body)
        self.assertIn("jx_thermal_packet_matrix_value", reductions)
        self.assertIn('"multipole.jx_from_thermal_packet"', reductions)
        self.assertIn("thermal_packet_device_j_reset", multipole)
        self.assertIn("thermal_packet_device_j_capture", multipole)
        self.assertIn("All(thermal_packet_device_j_ready)", multipole)
        self.assertIn("thermal_packet_device_j_rho(1)", multipole)
        self.assertIn("thermal_packet_device_j_kappa(2)", multipole)
        self.assertIn("Call thermal_packet_device_j_capture(it, d_small_final_packet_bulk", solver)
        self.assertIn("switch_on_temperature .And. finite_range .And. (Trim(skyrme) == 'D1S')", solver)
        self.assertIn("hfb680_thermal_final_packet_is_enabled()) Then", solver)
        self.assertIn("Abs(ept(it)) >= 0.0001_pr", solver)

    def test_hfb714_thermal_min_packet_compacts_after_device_j_capture(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("gpu_copy_matrix_offset_d2d", bridge)
        self.assertIn("gpu_copy_matrix_offset_d2d", kernels)
        self.assertIn("d_small_final_packet_compact_bulk", solver)
        self.assertIn("thermal_final_canonical_compact_min_packet_chain", solver)
        self.assertIn("thermal_final_full_entry_size = nd*(nd+10)", solver)
        self.assertIn("thermal_final_min_entry_size = 9*nd", solver)
        self.assertIn("thermal_final_min_meta_offset = thermal_final_min_src_offset + nd*(nd+1)", solver)
        self.assertIn("hfbdiag.thermal_min_final_packet_bulk", solver)
        self.assertIn("thermal_final_canonical_compact_min_packet_chain) Then", solver)
        capture_idx = solver.index("Call thermal_packet_device_j_capture(it, d_small_final_packet_bulk")
        d2h_idx = solver.index("hfbdiag.thermal_min_final_packet_bulk")
        self.assertLess(capture_idx, d2h_idx)

    def test_hfb715_weakpair_thermal_min_packet_probe_stays_rejected(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")
        self.assertIn("If(Abs(ept(it)) >= 0.0001_pr) Then", solver)
        self.assertNotIn("thermal_final_canonical_noak_min_packet_chain", solver)
        self.assertNotIn("gpu_compact_thermal_noak_packet_d2d", bridge)
        self.assertNotIn("k_compact_thermal_noak_packet", kernels)

    def test_hfb484_small_final_metadata_fuses_pn_eval_copy(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB484_SMALL_NOCOUL_FUSED_METADATA")
        }
        self.assertIn("HFBTHO_HFB484_SMALL_NOCOUL_FUSED_METADATA", utilities)
        self.assertIn("hfb483_small_nocoul_final_brin_d2d_is_enabled() .And. &", solver)
        self.assertIn("hfb484_small_nocoul_fused_metadata_is_enabled()", solver)
        self.assertIn("'hfbdiag.small_final_metadata_pair_bulk'", solver)
        self.assertIn("small_final_metadata_pair(1:small_final_canonical_bulk_metadata_count)", solver)
        self.assertIn("Integer(ipr), Save :: small_final_metadata_pair_capacity = 0", solver)
        self.assertIn("Type(C_PTR), Save :: d_small_final_metadata_pair = C_NULL_PTR", solver)
        self.assertIn("small_final_metadata_pair_capacity < 2*small_final_canonical_bulk_metadata_count", solver)
        self.assertNotIn(
            "small_final_metadata_pair(small_final_canonical_bulk_metadata_count+1: &\n"
            "\t                     2*small_final_canonical_bulk_metadata_count)\n"
            "\t                Call gpu_free(d_small_final_metadata_pair)",
            solver,
        )
        self.assertIn("gpu_pack_small_final_metadata_pair", bridge)
        self.assertIn("cudaMemcpy(d_pair, d_pn", hfbdiag)
        self.assertIn("cudaMemcpy(d_pair + count, d_eval", hfbdiag)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb487_small_final_scalar_metadata_uses_device_alambda(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB487_SMALL_NOCOUL_SCALAR_METADATA")
        }
        self.assertIn("HFBTHO_HFB487_SMALL_NOCOUL_SCALAR_METADATA", utilities)
        self.assertIn("hfb487_small_nocoul_scalar_metadata_is_enabled", solver)
        self.assertIn("hfb483_small_nocoul_final_brin_d2d_is_enabled() .And. &", solver)
        self.assertIn("hfb484_small_nocoul_fused_metadata_is_enabled())) .And. &", solver)
        self.assertIn("small_final_icoum4_device_chain .Or. &", solver)
        self.assertIn("small_final_canonical_scalar_metadata_pass = small_final_canonical_metadata_only .And. &", solver)
        self.assertIn("(.Not. small_final_canonical_scalar_metadata_pass) .And. &", solver)
        self.assertIn("(.Not. large_final_canonical_scalar_metadata_pass) .And. &", solver)
        self.assertIn("(.Not. small_final_canonical_scalar_metadata_pass) .And. &", solver)
        self.assertIn("(.Not. thermal_final_canonical_scalar_metadata_pass) .And. &", solver)
        self.assertIn("(.Not. hfb758_force_family_final_norm_scalar_metadata_pass) .And. &", solver)
        self.assertIn("(.Not. hfb759_force_family_active_scalar_metadata_pass)) Then", solver)
        self.assertIn("Call ALambda_gpu_zero_temp(al,it,kl,al_ref_hfb,d_qp_pn_active,d_qp_eval_active,0_ipr, &", solver)
        self.assertIn("hfb758_force_family_final_norm_scalar_metadata_pass .Or. &", solver)
        self.assertIn("hfb759_force_family_active_scalar_metadata_pass, &", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_pass .And. &", solver)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb803_small_nocoul_scalar_cpu_order_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB803_SMALL_NOCOUL_SCALAR_CPU_ORDER")
        }

        self.assertIn("hfb803_small_nocoul_scalar_cpu_order_enabled = .False.", utilities)
        self.assertIn("HFBTHO_HFB803_SMALL_NOCOUL_SCALAR_CPU_ORDER", utilities)
        self.assertIn("hfb803_small_nocoul_scalar_cpu_order_active", solver)
        self.assertIn("(.Not. hfb803_small_nocoul_scalar_cpu_order_active) .And. &", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_metadata_cpu_order", solver)
        self.assertIn("Call ALambda_gpu_zero_temp(al, it, kl, al_ref_hfb", solver)
        self.assertIn("Subroutine gpu_qp_static_zero_temp_metadata_cpu_order", bridge)
        self.assertIn("gpu_qp_static_zero_temp_reductions_cpu_order", reductions)
        self.assertIn("hfbdiag.qp_static_zero_temp_cpu_order_packet", reductions)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb488_small_final_packet_can_skip_host_ak_only_with_device_j(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET")
        }
        self.assertIn("HFBTHO_HFB488_SMALL_NOCOUL_NOAK_PACKET", utilities)
        self.assertIn("HFBTHO_HFB479_J_DEVICE_RKAK", utilities)
        self.assertIn("HFBTHO_EXPECT_SKIP_ITER_J=1", utilities)
        self.assertIn("expect_skip_iter_j_is_enabled()", utilities)
        self.assertIn("[HFB488_SMALL_NOCOUL_NOAK_PACKET_REJECTED]", utilities)
        self.assertIn("hfb488_small_nocoul_noak_packet_is_enabled", solver)
        self.assertIn("small_final_canonical_packet_no_ak = small_final_canonical_packet_bulk .And. &", solver)
        self.assertIn("hfb487_small_nocoul_scalar_metadata_is_enabled() .And. &", solver)
        self.assertIn("If(small_final_canonical_packet_no_ak) final_canonical_packet_mode = 3", solver)
        self.assertIn("small_final_canonical_packet_entry_size = nd*(nd+1)/2 + 9*nd", solver)
        self.assertIn("small_final_canonical_packet_bulk_size = small_final_canonical_packet_bulk_size + &", solver)
        self.assertIn("ak(n12,m)=zero", solver)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb490_small_final_packet_can_skip_host_rho_only_after_hfb488(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET")
        }
        self.assertIn("HFBTHO_HFB490_SMALL_NOCOUL_NORHO_PACKET", utilities)
        self.assertIn("hfb488_small_nocoul_noak_packet_is_enabled()", utilities)
        self.assertIn("[HFB490_SMALL_NOCOUL_NORHO_PACKET_REJECTED]", utilities)
        self.assertIn("hfb490_small_nocoul_norho_packet_is_enabled", solver)
        self.assertIn("small_final_canonical_packet_no_rho = small_final_canonical_packet_no_ak .And. &", solver)
        self.assertIn("If(small_final_canonical_packet_no_rho) final_canonical_packet_mode = 4", solver)
        self.assertIn("small_final_canonical_packet_entry_size = 9*nd", solver)
        self.assertIn("rk(n12,m)=zero", solver)
        self.assertIn("hfbcan(n1,n2)=zero", solver)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb539_icou2_source_default_uses_minimal_final_packet(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        hfbdiag = solver.split("Subroutine hfbdiag", 1)[1].split(
            "End Subroutine hfbdiag", 1
        )[0]
        self.assertIn("small_final_icou2_packet_chain = small_final_icou2_device_chain", hfbdiag)
        self.assertIn("small_final_icou2_packet_chain .And. gpu_state_rkak_is_ready() .And. &", hfbdiag)
        self.assertIn("C_Associated(Main_State%d_rk) .And. C_Associated(Main_State%d_ak)", hfbdiag)
        self.assertIn("hfb300_icou2_final_expect_is_enabled()) average_J = .False.", solver)
        self.assertIn("If(small_final_canonical_packet_no_rho) final_canonical_packet_mode = 4", solver)
        self.assertIn("small_final_canonical_packet_entry_size = 9*nd", solver)
        self.assertIn("hfb300_icou2_final_expect_is_enabled()", solver)

    def test_hfb523_icoum4_min_final_packet_requires_resident_device_j(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET")
        }
        self.assertIn("HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET", utilities)
        self.assertIn("Call load_rkak_golden_logical_env('HFBTHO_HFB523_ICOUM4_MIN_FINAL_PACKET'", utilities)
        self.assertIn("hfb336_coulgauss_icoum4_resident_is_enabled()", utilities)
        self.assertIn("HFBTHO_HFB479_J_DEVICE_RKAK", utilities)
        self.assertIn("expect_skip_iter_j_is_enabled()", utilities)
        self.assertIn("[HFB523_ICOUM4_MIN_FINAL_PACKET_REJECTED]", utilities)
        self.assertIn("hfb523_icoum4_min_final_packet_is_enabled", solver)
        self.assertIn("small_final_icoum4_device_chain .And. hfb523_icoum4_min_final_packet_is_enabled()", solver)
        self.assertIn("If(small_final_canonical_packet_no_rho) final_canonical_packet_mode = 4", solver)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb615_icoum4_min_packet_default_is_rejected_hfb594_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT")
        }

        self.assertIn("HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT", utilities)
        self.assertIn("Call load_rkak_golden_logical_env('HFBTHO_HFB615_ICOUM4_MIN_PACKET_DEFAULT'", utilities)
        self.assertIn("hfb615_icoum4_min_packet_default_is_enabled", solver)
        self.assertIn("small_final_icoum4_min_packet_default_chain = small_final_icoum4_final_packet_default_chain .And. &", solver)
        self.assertIn("hfb615_icoum4_min_packet_default_is_enabled()", solver)
        self.assertIn("(.Not. small_final_icoum4_min_packet_default_chain)", solver)
        self.assertIn("small_final_icoum4_min_packet_default_chain .Or. &", solver)
        self.assertIn("If(small_final_canonical_packet_no_rho) final_canonical_packet_mode = 4", solver)
        self.assertIn("((nd >= 3) .Or. small_final_canonical_tiny_full_packet_chain .Or. &", solver)
        self.assertIn(
            "(small_final_icoum4_final_packet_default_chain .Or. small_final_icou2_packet_chain .Or. &",
            solver,
        )
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb824_icoum4_default_final_packet_can_skip_host_ak_with_resident_rkak(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        hfbdiag = fortran_procedure(solver, "hfbdiag")
        readiness_start = hfbdiag.index(
            "small_final_icoum4_full_noak_packet_bulk_ready = &"
        )
        readiness_end = hfbdiag.index(
            "small_final_icoum4_full_noak_packet_bulk_chain = .False.",
            readiness_start,
        )
        readiness = hfbdiag[readiness_start:readiness_end]
        self.assertNotRegex(
            readiness,
            r"\bnd\b",
            "species-level packet readiness must not read an uninitialized or stale block dimension",
        )
        self.assertIn("small_final_icoum4_full_packet_bulk_chain .And. &", readiness)
        self.assertIn("small_final_icoum4_final_packet_default_chain .And. &", readiness)
        self.assertIn(
            "gpu_state_rkak_is_ready() .And. C_Associated(Main_State%d_rk) .And. &",
            readiness,
        )
        self.assertIn("C_Associated(Main_State%d_ak)", readiness)

        block_classifier = re.compile(
            r"small_final_icoum4_full_noak_packet_bulk_chain\s*=\s*&\s*"
            r"small_final_icoum4_full_packet_bulk_chain\s*\.And\.\s*&\s*"
            r"\(nd\s*>=\s*3\)\s*\.And\.\s*&\s*"
            r"small_final_icoum4_full_noak_packet_bulk_ready",
            re.I,
        )
        classifiers = list(block_classifier.finditer(hfbdiag))
        self.assertEqual(
            len(classifiers),
            3,
            "sizing, producer, and consumer must use the same block-local no-ak classifier",
        )
        sizing_loop = hfbdiag.index("If(small_final_canonical_packet_bulk) Then", readiness_end)
        sizing_nd = hfbdiag.index("nd=id(ib)", sizing_loop)
        self.assertLess(sizing_nd, classifiers[0].start())
        main_block_nd = [
            match.start()
            for match in re.finditer(r"nd=id\(ib\);\s*nhfb=nd\+nd", hfbdiag, re.I)
        ]
        self.assertGreaterEqual(len(main_block_nd), 2)
        self.assertLess(main_block_nd[0], classifiers[1].start())
        self.assertLess(main_block_nd[1], classifiers[2].start())
        self.assertNotIn(
            "(.Not. small_final_icoum4_full_noak_packet_bulk_chain)",
            hfbdiag[readiness_start:classifiers[0].start()],
            "the species-level paired base must not be destructively split using a stale nd",
        )

        sizing_end = hfbdiag.index(
            "If(small_final_canonical_packet_bulk_size > 0) Then", sizing_loop
        )
        sizing = hfbdiag[sizing_loop:sizing_end]
        noak_size = sizing.index(
            "Else If(small_final_icoum4_full_noak_packet_bulk_chain) Then"
        )
        full_size = sizing.index(
            "Else If(small_final_icoum4_full_packet_bulk_chain) Then"
        )
        self.assertLess(noak_size, full_size)
        self.assertIn("nd*nd + 7*nd", sizing[noak_size:full_size])
        self.assertIn("nd*nd + nd*(nd+1)/2 + 7*nd", sizing[full_size:])

        self.assertIn("small_final_icoum4_full_noak_packet_bulk_chain", solver)
        self.assertIn("small_final_icoum4_full_noak_packet_bulk_chain = &", solver)
        self.assertIn("(nd >= 3) .And. &", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain .And. &", solver)
        self.assertIn("gpu_state_rkak_is_ready() .And. C_Associated(Main_State%d_rk) .And. &", solver)
        self.assertIn("C_Associated(Main_State%d_ak)", solver)
        self.assertIn("(.Not. small_final_icoum4_full_noak_packet_bulk_chain)", solver)
        self.assertIn(
            "If(small_final_icoum4_full_noak_packet_bulk_chain) final_canonical_packet_mode = 2",
            solver,
        )
        self.assertRegex(
            solver,
            r"Else If\(small_final_icoum4_full_noak_packet_bulk_chain\) Then\s+"
            r"small_final_canonical_packet_entry_size = nd\*nd \+ 7\*nd",
        )
        self.assertIn(
            "Else If(small_final_icoum4_full_packet_bulk_chain .Or. &",
            solver,
        )
        self.assertIn(
            "small_final_icoum4_full_noak_packet_bulk_chain) Then",
            solver,
        )
        self.assertIn(
            "small_final_canonical_packet_meta_offset = small_final_canonical_packet_block_offset + nd*nd",
            solver,
        )
        self.assertRegex(
            solver,
            re.compile(
                r"If\(small_final_icoum4_full_packet_bulk_chain\) Then.*?"
                r"Else\s+! This packet is report-only: the resident device ak is authoritative\..*?"
                r"small_final_canonical_packet_meta_offset = small_final_canonical_packet_block_offset \+ nd\*nd",
                re.S,
            ),
        )
        noak_decode_tail = solver.split(
            "! This packet is report-only: the resident device ak is authoritative.",
            1,
        )[1].split("End If", 1)[0]
        self.assertNotIn("ak(n12,m)=zero", noak_decode_tail)

    def test_hfb824_mixed_block_packet_layout_is_independent_of_prior_nd(self) -> None:
        def packet_layout(
            block_dimensions: tuple[int, ...], prior_nd: int, noak_ready: bool = True
        ) -> tuple[tuple[int, int], ...]:
            # The prior value is deliberately irrelevant: every decision is
            # made only after loading the current block dimension.
            _ = prior_nd
            layout: list[tuple[int, int]] = []
            for nd in block_dimensions:
                noak_block = noak_ready and nd >= 3
                mode = 2 if noak_block else 6
                entry_size = nd * nd + 7 * nd
                if not noak_block:
                    entry_size += nd * (nd + 1) // 2
                layout.append((mode, entry_size))
            return tuple(layout)

        expected_by_dimension = {
            1: (6, 9),
            2: (6, 21),
            3: (2, 30),
            5: (2, 60),
        }
        orders = (
            (1, 3, 2, 5),
            (5, 2, 3, 1),
            (3, 1, 5, 2),
        )
        for prior_nd in (-(2**31), 0, 2, 3, 2**31 - 1):
            for dimensions in orders:
                with self.subTest(prior_nd=prior_nd, dimensions=dimensions):
                    layout = packet_layout(dimensions, prior_nd)
                    self.assertEqual(
                        layout,
                        tuple(expected_by_dimension[nd] for nd in dimensions),
                    )
                    self.assertEqual(sum(entry for _, entry in layout), 120)

        full_layout = packet_layout((1, 3, 2, 5), prior_nd=2**31 - 1, noak_ready=False)
        self.assertEqual(full_layout, ((6, 9), (6, 36), (6, 21), (6, 75)))
        self.assertEqual(sum(entry for _, entry in full_layout), 141)

    def test_hfb641_fixed_point_input_trace_uses_device_global_stats(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        helper = solver.split("Subroutine gogny_fixed_point_input_device_stats_report", 1)[1].split(
            "End Subroutine gogny_fixed_point_input_device_stats_report", 1
        )[0]

        self.assertIn("gpu_broyden_residual_triplet_stats_d2h", helper)
        self.assertIn("[GOGNY_FIXED_POINT_INPUT_DEVICE_STATS]", helper)
        self.assertIn("HFBTHO_GOGNY_FIXED_POINT_INPUT_OWNER_TRACE", helper)
        self.assertIn("C_Associated(Main_State%d_brout)", helper)
        self.assertIn("C_Associated(Main_State%d_brin)", helper)
        self.assertIn("'label=', Trim(labels(k))", helper)
        self.assertIn("'idx=', Int(stats(base+7), Kind=ipr)", helper)
        self.assertIn("Do iw=lout,lfile", helper)
        self.assertIn("Write(iw,", helper)
        self.assertIn("Call Flush(lout)", helper)
        self.assertIn("gogny_fixed_point_input_device_stats_report('iter_entry'", solver)
        self.assertIn("gogny_fixed_point_input_device_stats_report('brin_pre_hfbdiag'", solver)

    def test_hfb740_non_d1s_builtin_force_family_keeps_cpu_boundary(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        boundary_assignment = (
            "non_d1s_builtin_force_cpu_boundary = finite_range .And. "
            "(Trim(skyrme) /= 'D1S') .And. &"
        )

        self.assertGreaterEqual(solver.count(boundary_assignment), 2)
        self.assertIn(
            "If(non_d1s_builtin_force_cpu_boundary) use_device_hfb_build = .False.",
            solver,
        )
        self.assertIn("(.Not. non_d1s_builtin_force_cpu_boundary) .And. &", solver)
        self.assertIn("(.Not. hfb742_force_family_trajectory_probe_is_enabled())", solver)

    def test_hfb742_force_family_trajectory_probe_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB742_FORCE_FAMILY_TRAJECTORY_PROBE")
        }

        self.assertIn("hfb742_force_family_trajectory_probe_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB742_FORCE_FAMILY_TRAJECTORY_PROBE'",
            utilities,
        )
        self.assertIn("hfb742_force_family_trajectory_probe_is_enabled", solver)
        self.assertGreaterEqual(
            solver.count("(.Not. hfb742_force_family_trajectory_probe_is_enabled())"),
            2,
        )
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb742_force_family_host_qp_republish_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB742_FORCE_FAMILY_HOST_QP_REPUBLISH")
        }

        self.assertIn("hfb742_force_family_host_qp_republish_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB742_FORCE_FAMILY_HOST_QP_REPUBLISH'",
            utilities,
        )
        self.assertIn("hfb742_force_family_host_qp_republish_active", solver)
        self.assertIn("qpvec_device_sync_enabled = .False.", solver)
        self.assertIn("HFB742_FORCE_FAMILY_HOST_QP_REPUBLISH", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb743_force_family_scalar_cpu_order_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB743_FORCE_FAMILY_SCALAR_CPU_ORDER")
        }

        self.assertIn("hfb743_force_family_scalar_cpu_order_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB743_FORCE_FAMILY_SCALAR_CPU_ORDER'",
            utilities,
        )
        self.assertIn("hfb743_force_family_scalar_cpu_order_active", solver)
        self.assertIn("ALambda_gpu_zero_temp(al, it, kl, al_ref_hfb", solver)
        self.assertIn("HFB743_FORCE_FAMILY_SCALAR_CPU_ORDER", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb744_force_family_scalar_host_packet_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB744_FORCE_FAMILY_SCALAR_HOST_PACKET")
        }

        self.assertIn("hfb744_force_family_scalar_host_packet_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB744_FORCE_FAMILY_SCALAR_HOST_PACKET'",
            utilities,
        )
        self.assertIn("hfb744_force_family_scalar_host_packet_active", solver)
        self.assertIn("hfb744.force_family_scalar.pn", solver)
        self.assertIn("HFB744_FORCE_FAMILY_SCALAR_HOST_PACKET", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb745_force_family_scalar_host_packet_bulk_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB745_FORCE_FAMILY_SCALAR_HOST_PACKET_BULK")
        }

        self.assertIn("hfb745_force_family_scalar_host_packet_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB745_FORCE_FAMILY_SCALAR_HOST_PACKET_BULK'",
            utilities,
        )
        self.assertIn("hfb745_force_family_scalar_host_packet_bulk_active", solver)
        self.assertIn("hfb745.force_family_scalar.pn_bulk", solver)
        self.assertIn("HFB745_FORCE_FAMILY_SCALAR_HOST_PACKET_BULK", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb746_force_family_scalar_pair_bulk_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB746_FORCE_FAMILY_SCALAR_PAIR_BULK")
        }

        self.assertIn("hfb746_force_family_scalar_pair_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB746_FORCE_FAMILY_SCALAR_PAIR_BULK'",
            utilities,
        )
        self.assertIn("hfb746_force_family_scalar_pair_bulk_active", solver)
        self.assertIn("hfb759_force_family_active_scalar_metadata_pass", solver)
        self.assertIn("(.Not. hfb759_force_family_active_scalar_metadata_pass) .And. &", solver)
        self.assertIn("hfb759_force_family_active_scalar_metadata_pass .Or. &", solver)
        self.assertIn("hfb746.force_family_scalar.pair_bulk", solver)
        self.assertIn("HFB746_FORCE_FAMILY_SCALAR_PAIR_BULK", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb747_force_family_final_packet_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        moments = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB747_FORCE_FAMILY_FINAL_PACKET")
        }

        self.assertIn("hfb747_force_family_final_packet_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB747_FORCE_FAMILY_FINAL_PACKET'",
            utilities,
        )
        self.assertIn("hfb747_force_family_final_packet_active", solver)
        self.assertIn("gogny_small_final_force_ok = (Trim(skyrme) == 'D1S') .Or. hfb747_force_family_final_packet_active", solver)
        self.assertIn("hfb775_force_family_noak_final_packet_active", solver)
        self.assertIn("hfb821_force_family_norho_final_packet_active", solver)
        self.assertIn("((.Not. hfb747_force_family_final_packet_active) .Or. &", solver)
        self.assertIn("hfb775_force_family_noak_final_packet_active .Or. &", solver)
        self.assertIn("small_final_canonical_packet_no_ak .And. &", solver)
        self.assertIn("hfb821_force_family_norho_final_packet_active", solver)
        self.assertIn("If(small_final_canonical_packet_no_ak) final_canonical_packet_mode = 3", solver)
        self.assertIn("If(small_final_canonical_packet_no_rho) final_canonical_packet_mode = 4", solver)
        self.assertIn("[HFB775_FORCE_FAMILY_NOAK_FINAL_PACKET]", solver)
        self.assertIn("[HFB821_FORCE_FAMILY_NORHO_FINAL_PACKET]", solver)
        self.assertIn("C_Associated(Main_State%d_rk) .And. &", solver)
        self.assertIn("small_final_canonical_tiny_full_packet_chain .Or. &", solver)
        self.assertIn("((nd >= 3) .Or. hfb747_force_family_final_packet_active .Or. &", solver)
        self.assertIn("small_final_icoum4_final_packet_default_chain .Or. &", solver)
        self.assertIn("small_final_icoum5_tiny_full_packet_chain) .And. &", solver)
        self.assertIn("Else If(hfb747_force_family_final_packet_active) Then", solver)
        self.assertIn("Merge(0_ipr, nd*(nd+1)/2, small_final_canonical_packet_no_rho)", solver)
        self.assertIn("small_final_canonical_packet_meta_offset = &", solver)
        self.assertIn("packet_paired_evvk=small_final_packet_bulk( &", solver)
        self.assertIn("packet_paired_ovmax=small_final_packet_bulk( &", solver)
        self.assertIn("packet_paired_numax=small_final_packet_bulk( &", solver)
        self.assertIn("If(hfb747_force_family_final_packet_active) Then", solver)
        self.assertIn("Call gpu_state_mark_brin_dirty()", solver)
        self.assertIn("If(.Not. gpu_state_brin_is_ready()) Then", solver)
        self.assertIn("hfb747.force_family.final_brin_sync", solver)
        self.assertIn("hfb747_force_family_final_packet_is_enabled()", moments)
        self.assertIn("(Trim(skyrme) /= 'D1S')", moments)
        self.assertIn("j_device_rkak = .True.", moments)
        self.assertIn("HFB747_FORCE_FAMILY_FINAL_PACKET", solver)
        self.assertNotIn("HFB747_PACKET_CPU_SHADOW", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb748_force_family_device_scalar_norm_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB748_FORCE_FAMILY_DEVICE_SCALAR_NORM")
        }

        self.assertIn("hfb748_force_family_device_scalar_norm_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB748_FORCE_FAMILY_DEVICE_SCALAR_NORM'",
            utilities,
        )
        self.assertIn("hfb748_force_family_device_scalar_norm_active", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_pass", solver)
        self.assertIn("(.Not. hfb748_force_family_device_scalar_norm_pass)", solver)
        self.assertIn("hfbdiag.alambda_zero_pairing_nth", solver)
        self.assertIn("gpu_qp_last_bound_zero_temp_metadata_checked(kl, al_ref_hfb, ntz", solver)
        self.assertIn("HFB748_FORCE_FAMILY_DEVICE_SCALAR_NORM_PASS", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb749_force_family_full_density_mirror_bulk_is_default_off_unsafe_probe(self) -> None:
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB749_FORCE_FAMILY_FULL_DENSITY_MIRROR_BULK")
        }

        self.assertIn("hfb749_force_family_full_density_mirror_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB749_FORCE_FAMILY_FULL_DENSITY_MIRROR_BULK'",
            utilities,
        )
        self.assertIn("hfb749_force_family_full_density_mirror_bulk_is_enabled()", densit)
        self.assertIn("host_mirror_mode == densit_host_mirror_full", densit)
        self.assertIn("22_C_INT", densit)
        self.assertIn("unpack_full_density_mirror_host_packet", densit)
        self.assertIn("mirror_cols == 22", reductions)
        self.assertIn("densit.full_bulk_with_norm_sums", reductions)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb750_force_family_canonical_norm_qp_bulk_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB750_FORCE_FAMILY_CANONICAL_NORM_QP_BULK")
        }

        self.assertIn("hfb750_force_family_canonical_norm_qp_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB750_FORCE_FAMILY_CANONICAL_NORM_QP_BULK'",
            utilities,
        )
        self.assertIn("hfb750_force_family_canonical_norm_qp_bulk_active", solver)
        self.assertIn("hfb747_force_family_final_packet_active .And. &", solver)
        self.assertIn("(hfb750_force_family_canonical_norm_qp_bulk_active .And. norm_to_improve .And. &", solver)
        self.assertIn("hfb758_force_family_final_norm_scalar_metadata_pass", solver)
        self.assertIn("(.Not. hfb758_force_family_final_norm_scalar_metadata_pass)", solver)
        self.assertIn("hfb758_force_family_final_norm_scalar_metadata_pass .Or. &", solver)
        self.assertIn("hfb750.force_family_canonical_norm_qp_bulk", solver)
        self.assertIn("gpu_diagonalize_brin_block_qp_columns_to_device", solver)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb751_force_family_zero_pairing_alambda_pair_bulk_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB751_FORCE_FAMILY_ZERO_PAIRING_ALAMBDA_PAIR_BULK")
        }

        self.assertIn("hfb751_force_family_zero_pairing_alambda_pair_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB751_FORCE_FAMILY_ZERO_PAIRING_ALAMBDA_PAIR_BULK'",
            utilities,
        )
        self.assertIn("hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_pass .And. &", solver)
        self.assertIn("zero_pairing_pair_bulk", solver)
        self.assertIn("hfb751.alambda_zero_pairing_pair_bulk", solver)
        self.assertIn("gpu_qp_last_bound_zero_temp_pair_metadata", bridge)
        self.assertIn("gpu_qp_last_bound_zero_temp_pair", reductions)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb752_force_family_static_alambda_pair_bulk_is_default_off_unsafe_probe(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB752_FORCE_FAMILY_STATIC_ALAMBDA_PAIR_BULK")
        }

        self.assertIn("hfb752_force_family_static_alambda_pair_bulk_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB752_FORCE_FAMILY_STATIC_ALAMBDA_PAIR_BULK'",
            utilities,
        )
        self.assertIn("hfb752_force_family_static_alambda_pair_bulk_is_enabled", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_pass .Or. &", solver)
        self.assertIn("hfb758_force_family_final_norm_scalar_metadata_pass .Or. &", solver)
        self.assertIn("hfb759_force_family_active_scalar_metadata_pass) .And. &", solver)
        self.assertIn("hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled() .Or. &", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_alambda_pair_metadata", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_alambda_pair_al_metadata", solver)
        self.assertIn("Call gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin_metadata", solver)
        self.assertIn("gpu_emin = eqpmin(it)", solver)
        self.assertIn("hfb752.static_alambda_pair_bulk", reductions)
        self.assertIn("hfb812.static_alambda_pair_al_bulk", reductions)
        self.assertIn("hfb822.static_alambda_pair_al_noalnorm_bulk", reductions)
        self.assertIn("hfb870.static_alambda_pair_sum_al_noemin_bulk", reductions)
        self.assertIn("gpu_qp_static_zero_temp_alambda_pair_metadata", bridge)
        self.assertIn("gpu_qp_static_zero_temp_alambda_pair_al_metadata", bridge)
        self.assertIn("gpu_qp_static_zero_temp_alambda_pair_al_noalnorm_metadata", bridge)
        self.assertIn("gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin_metadata", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_zero_temp_alambda_pair_al_noalnorm\")", bridge)
        self.assertIn("Bind(C, Name=\"gpu_qp_static_zero_temp_alambda_pair_sum_al_noemin\")", bridge)
        self.assertIn("k_qp_static_zero_temp_alambda_pair", reductions)
        self.assertIn("double* s_bound = omit_min_metadata ? &sdata[blockDim.x] : &sdata[3 * blockDim.x];", reductions)
        self.assertIn("for (int size = 2; size <= blockDim.x; size <<= 1)", reductions)
        self.assertIn("if (size > warpSize)", reductions)
        self.assertIn("__syncwarp();", reductions)
        self.assertIn("kl, al_ref, nth, 0, d_pn_all, d_qp_eval_all", reductions)
        self.assertIn("kl, al_ref, nth, 1, d_pn_all, d_qp_eval_all", reductions)
        self.assertIn("kl, al_ref, nth, 3, d_pn_all, d_qp_eval_all", reductions)
        self.assertIn("const size_t count = 2;", reductions)
        self.assertIn("2 * 256 * sizeof(double)", reductions)
        self.assertIn("unsafe-probe", policy_statuses)

    def test_hfb754_force_family_packetization_is_source_default_under_existing_probe_chain(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb754_force_family_packet_source_default_is_enabled", utilities)
        self.assertIn("hfb742_force_family_trajectory_probe_is_enabled() .And. &", utilities)
        self.assertIn("hfb747_force_family_final_packet_is_enabled()", utilities)
        self.assertIn("hfb754_force_family_packet_source_default", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_is_enabled() .Or. &", solver)
        self.assertIn("hfb750_force_family_canonical_norm_qp_bulk_is_enabled() .Or. &", solver)
        self.assertIn("hfb751_force_family_zero_pairing_alambda_pair_bulk_is_enabled() .Or. &", solver)
        self.assertIn("hfb752_force_family_static_alambda_pair_bulk_is_enabled() .Or. &", solver)
        self.assertIn("hfb749_force_family_full_density_mirror_bulk_is_enabled() .Or. &", densit)

    def test_hfb755_builtin_force_family_chain_is_guarded_validation_opt_in(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        moments = (CODE / "hfbtho_multipole_moments.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT")
        }

        self.assertIn("hfb755_force_family_builtin_source_default_enabled = .False.", utilities)
        self.assertIn(
            "Call load_gpu_owner_logical_env('HFBTHO_HFB755_FORCE_FAMILY_BUILTIN_SOURCE_DEFAULT'",
            utilities,
        )
        self.assertIn(".False., hfb755_force_family_builtin_source_default_enabled, owner_env_present", utilities)
        self.assertIn("hfb755_force_family_chain_source_default", solver)
        self.assertIn("hfb755_force_family_builtin_family = (Trim(skyrme) == 'D1')", solver)
        self.assertIn("(.Not. hfb755_force_family_chain_source_default)", solver)
        self.assertIn("hfb755_force_family_chain_active", solver)
        self.assertIn("hfb755_force_family_full_density_bulk_default", densit)
        self.assertIn("hfb755_force_family_builtin_source_default_is_enabled() .And. &", densit)
        self.assertIn("hfb755_force_family_builtin_source_default_is_enabled() .And. &", moments)
        self.assertIn("validation-opt-in", policy_statuses)

    def test_hfb773_force_family_hfb106_device_field_is_hfb755_source_default(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        gogny = (CODE / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb755_force_family_chain_source_default_gamdel", solver)
        self.assertIn("hfb106_force_family_device_field_source_default_gamdel", solver)
        self.assertIn("hfb106_force_family_device_field_source_default_expect", solver)
        self.assertIn("hfb755_force_family_chain_source_default_gogny", gogny)
        self.assertIn("hfb106_force_family_device_field_source_default_gogny", gogny)
        self.assertIn(
            "hfb755_force_family_chain_source_default_gamdel = hfb755_force_family_builtin_source_default_is_enabled() .And. &",
            solver,
        )
        self.assertIn(
            "hfb755_force_family_chain_source_default_gogny = hfb755_force_family_builtin_source_default_is_enabled() .And. &",
            gogny,
        )
        self.assertIn("(.Not. pairing_regularization) .And. &\n         (use_TMR_pairing == 0)", solver)
        self.assertIn("hfb106_force_family_device_field_source_default_gamdel = hfb755_force_family_chain_source_default_gamdel", solver)
        self.assertIn("hfb106_force_family_device_field_source_default_gogny = hfb755_force_family_chain_source_default_gogny", gogny)
        self.assertIn("If(hfb106_force_family_device_field_source_default_gamdel) Then", solver)
        self.assertIn("If(hfb106_force_family_device_field_source_default_gogny) Then", gogny)
        self.assertIn("If(hfb106_force_family_device_field_source_default_expect) Then", solver)
        self.assertIn("hfb106_d1_final_field_refresh_active = hfb106_d1_final_field_refresh_active .Or. lpr", solver)
        self.assertIn("hfb106_d1p_final_field_requested = hfb106_d1p_final_field_requested .Or. lpr", solver)
        self.assertIn("hfb106_d1n_final_field_requested = hfb106_d1n_final_field_requested .Or. lpr", solver)
        self.assertIn("force_family_broyden_device_gamma_active = &", solver)
        self.assertIn("hfb106_force_family_device_field_requested_expect = hfb106_d1_device_field_requested_expect .Or. &", solver)

    def test_hfb756_force_family_final_rkak_uses_device_publish_under_hfb755(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb756_force_family_final_rkak_device_publish", solver)
        hfb756_publish = solver.split(
            "hfb756_force_family_final_rkak_device_publish = &", 1
        )[1].split("If(hfb756_force_family_final_rkak_device_publish) Then", 1)[0]
        self.assertIn("hfb755_force_family_chain_source_default", hfb756_publish)
        self.assertIn("qp_produced_device_component_mask", hfb756_publish)
        self.assertIn("gpu_state_qp_is_ready(it, transaction_generation=qp_cycle_generation", hfb756_publish)
        self.assertIn("transaction_lineage=qp_cycle_lineage", hfb756_publish)
        self.assertIn("expected_iteration=iiter", hfb756_publish)
        self.assertIn("expected_stage=qp_producing_stage", hfb756_publish)
        self.assertIn("Call gpu_build_rkak_device_column(nd, kaib, kdib, shadow_blocked, 0, &", solver)
        self.assertIn("Call gpu_state_sync_rkak_host_to_device(rk, ak, Main_State%d_rk, Main_State%d_ak, &", solver)
        self.assertIn("'hfb747.final_packet_rkak'", solver)
        self.assertIn("[HFB756_FINAL_PACKET_RKAK_PUBLISH]", solver)

    def test_hfb762_hfb106_final_expect_restores_device_field_authority(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        for flag in (
            "hfb106_d1_final_field_refresh_active",
            "hfb106_d1p_final_field_requested",
            "hfb106_d1n_final_field_requested",
        ):
            with self.subTest(flag=flag):
                match = re.search(rf"{flag} = lpr .*?End Select", solver, re.DOTALL)
                self.assertIsNotNone(match)
                self.assertNotIn("gogny_fields_device_authoritative", match.group(0))

        self.assertIn("Trim(hfb106_final_rkak_label)", solver)
        self.assertIn("Use Iso_C_Binding, Only : C_Associated", solver)
        self.assertIn("Call gamdel_gogny(gogny_final_field_success)", solver)
        self.assertIn("(.Not. gogny_final_field_success) .Or. (.Not. gogny_fields_device_authoritative)", solver)
        self.assertNotIn("gogny_fields_device_authoritative = C_Associated(d_gamma_g_dir)", solver)
        self.assertIn("'authoritative=', gogny_fields_device_authoritative", solver)

    def test_hfb763_hfb106_force_family_compact_field_packet_is_zero_omission_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("gpu_state_sync_force_family_compact_no_pair_field_arrays", solver)
        self.assertIn("hfb106_d1_device_field_requested .Or. hfb106_d1p_device_field_requested", solver)
        self.assertIn("force_family_compact_field_omitted_max = Max( &", solver)
        self.assertIn("compact_force_family_no_pair_field_sync_active = (force_family_compact_field_omitted_max == zero)", solver)
        self.assertIn("Subroutine gpu_state_sync_force_family_compact_no_pair_field_arrays", state)
        self.assertIn("state.field_arrays_force_family_compact_no_pair_bulk", state)
        self.assertIn("gpu_unpack_force_family_no_pair_fields", state)
        self.assertIn("Bind(C, Name=\"gpu_unpack_force_family_no_pair_fields\")", bridge)
        self.assertIn("k_unpack_force_family_no_pair_fields", kernels)
        self.assertIn("d_vhbn[idx] = d_packet[4 * nghl + idx];", kernels)
        self.assertIn("d_vhbp[idx] = d_packet[5 * nghl + idx];", kernels)

    def test_hfb766_hfb106_force_family_vhb_constant_seed_keeps_fallback(self) -> None:
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("vhb_constant_seed = d1s_vhb_arrays_are_constant(h_vhbn, h_vhbp)", state)
        self.assertIn("If(vhb_constant_seed) Then", state)
        self.assertIn("op_status = gpu_unpack_d1s_no_pair_fields_checked(c_nghl, d_d1s_no_pair_field_bulk_persist, &", state)
        self.assertIn("op_status = gpu_seed_vhb_constants_checked(c_nghl, Real(h_vhbn(1), C_DOUBLE), &", state)
        self.assertIn("If(op_status /= 1_C_INT) Goto 900", state)
        self.assertIn("state.field_arrays_force_family_compact_no_pair_vhb_seed", state)
        self.assertIn("Int(c_nghl, i8) * 4_i8 * 8_i8", state)
        self.assertIn("state.field_arrays_force_family_compact_no_pair_bulk", state)
        self.assertIn("Int(c_nghl, i8) * 6_i8 * 8_i8", state)

    def test_hfb767_hfb106_force_family_spin_device_unpack_is_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        state = (CODE / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("device_spin_unpack = allow_device_spin_unpack .And. hfb653_d1s_spin_orbit_device_unpack_is_enabled() .And. &", state)
        self.assertIn("If(vhb_constant_seed .And. device_spin_unpack) Then", state)
        self.assertIn("op_status = gpu_unpack_d1s_no_pair_fields_device_spin_checked(c_nghl, &", state)
        self.assertIn("d_d1s_no_pair_field_bulk_persist, d_ro_persist, d_dj_persist, &", state)
        self.assertIn("0_C_INT, 0_C_INT, Real(crdj0, C_DOUBLE), Real(crdj1, C_DOUBLE), &", state)
        self.assertIn("state.field_arrays_force_family_compact_no_pair_vnvp_spin_vhb_seed", state)
        self.assertIn("Int(c_nghl, i8) * 2_i8 * 8_i8", state)
        self.assertIn("Crdj(0), Crdj(1), ((.Not. coulomb_gaussian) .And. (icou == 0))", solver)

    def test_hfb768_force_family_field_shadow_keeps_cpu_authority(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("HFBTHO_HFB768_FORCE_FAMILY_FIELD_SHADOW", solver)
        self.assertIn("HFBTHO_HFB768_FORCE_FAMILY_DEVICE_FIELD", solver)
        self.assertIn("HFBTHO_HFB769_FORCE_FAMILY_MIRROR_NONE", solver)
        self.assertIn("HFBTHO_HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE", solver)
        self.assertIn("HFBTHO_HFB771_FORCE_FAMILY_FINAL_BRIN_D2D", solver)
        self.assertIn("hfb768_force_family_field_shadow_active", solver)
        self.assertIn("hfb768_force_family_device_field_active", solver)
        self.assertIn("hfb768_force_family_field_envelope", solver)
        self.assertIn("hfb768_force_family_compact_field_active", solver)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_force_family_ro_dj", solver)
        self.assertIn("get_densit_host_mirror_mode() == densit_host_mirror_none", solver)
        self.assertIn("gogny_large_gpu_field_shadow_in_range(iiter)", solver)
        self.assertIn(
            "hfb312_d1s_compact_no_pair_field_active .Or. hfb768_force_family_compact_field_active",
            solver,
        )
        self.assertIn("Else If(hfb768_force_family_compact_field_active) Then", solver)
        self.assertIn("field_launch_status = gpu_launch_field_skyrme_d1s_no_pair_compact_checked", solver)
        self.assertIn("field_shadow_density_sync_active = do_large_gogny_field_shadow .And. &", solver)
        self.assertIn("(.Not. hfb768_force_family_field_shadow_active)", solver)
        self.assertIn("Call set_gogny_large_gpu_field_runtime_active(.True.)", solver)
        self.assertIn("If(.Not. do_large_gogny_field_shadow) Then", solver)
        self.assertIn("! Skip CPU loop", solver)
        self.assertIn("gogny_last_field_source_label = 'host_field_cpu_loop_shadow'", solver)
        self.assertIn("[HFB768_FORCE_FAMILY_FIELD_SHADOW]", solver)
        self.assertIn("source=compact_no_pair_device_shadow_cpu_field_authoritative", solver)
        self.assertIn("[HFB768_FORCE_FAMILY_DEVICE_FIELD]", solver)
        self.assertIn("source=compact_no_pair_device_field_cpu_loop_skipped", solver)

    def test_hfb769_force_family_mirror_none_removes_ro_dj_density_boundary(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("HFBTHO_HFB769_FORCE_FAMILY_MIRROR_NONE", solver)
        self.assertIn("hfb769_force_family_mirror_none_enabled = .True.", solver)
        self.assertIn("hfb769_force_family_mirror_none_active = hfb769_force_family_mirror_none_enabled .And. &", solver)
        self.assertIn("hfb768_force_family_device_field_enabled_expect .And. &", solver)
        self.assertIn("(.Not. hfb768_force_family_field_shadow_requested_expect) .And. &", solver)
        self.assertIn("force_family_ro_dj_density_active", solver)
        self.assertIn("gpu_expect_takeover_active = gpu_expect_takeover_active .Or. hfb769_force_family_mirror_none_active", solver)
        self.assertIn("hfb769_force_family_mirror_none_active = hfb769_force_family_mirror_none_active .And. &", solver)
        self.assertIn("Else If(hfb769_force_family_mirror_none_active) Then", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_none)", solver)
        self.assertIn("[HFB769_FORCE_FAMILY_MIRROR_NONE]", solver)
        self.assertIn("source=resident_density_no_host_ro_dj", solver)
        self.assertIn("hfb769_force_family_mirror_none_enabled .And. hfb768_force_family_device_field_enabled .And. &", solver)
        self.assertIn("(.Not. hfb768_force_family_field_shadow_active) .And. &", solver)

    def test_hfb770_force_family_final_rkak_reuses_resident_device_owner(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE")
        }

        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("HFBTHO_HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE", solver)
        self.assertIn("hfb770_force_family_final_rkak_reuse_enabled = .True.", solver)
        self.assertIn(
            "hfb770_force_family_final_rkak_reuse_active = hfb770_force_family_final_rkak_reuse_enabled .And. &",
            solver,
        )
        self.assertIn("hfb106_d1_final_field_refresh_active .And. &", solver)
        self.assertIn("hfb769_force_family_mirror_none_active", solver)
        self.assertIn("gpu_state_rkak_is_ready() .And. C_Associated(Main_State%d_rk) .And. &", solver)
        self.assertIn("C_Associated(Main_State%d_ak)", solver)
        self.assertIn("If(hfb770_final_rkak_reused) Then", solver)
        self.assertIn("hfb106_final_rkak_source = 'resident_final_rkak'", solver)
        self.assertIn("[HFB770_FORCE_FAMILY_FINAL_RKAK_REUSE]", solver)
        self.assertIn("Trim(hfb106_final_rkak_label)", solver)
        self.assertIn("hfb106_final_rkak_source = 'device_field_expect_rkak_sync'", solver)

    def test_hfb771_force_family_final_brin_d2d_reuses_no_mixing_device_handoff(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB771_FORCE_FAMILY_FINAL_BRIN_D2D")
        }

        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("HFBTHO_HFB771_FORCE_FAMILY_FINAL_BRIN_D2D", solver)
        self.assertIn("hfb771_force_family_final_brin_d2d_enabled = .True.", solver)
        self.assertIn("hfb770_force_family_final_rkak_reuse_enabled_gamdel .And. &", solver)
        self.assertIn("hfb769_force_family_mirror_none_enabled_gamdel .And. &", solver)
        self.assertIn("hfb768_force_family_device_field_enabled_gamdel .And. &", solver)
        self.assertIn("(.Not. hfb768_force_family_field_shadow_requested_gamdel) .And. &", solver)
        self.assertIn("hfb755_force_family_builtin_source_default_is_enabled() .And. &", solver)
        self.assertIn("force_family_broyden_device_gamma_active .And. &", solver)
        self.assertIn("device_no_mixing_final_canonical_force_family_brin", solver)
        self.assertIn(
            "Call gpu_brin_publish_d2d_transaction(Main_State%d_brout, Size(brin, Kind=i8), &",
            solver,
        )
        self.assertIn("[HFB771_FORCE_FAMILY_FINAL_BRIN_D2D]", solver)
        self.assertIn("'gamdel.brout_no_mixing', brout_mirror_success", solver)

    def test_hfb772_force_family_zero_pairing_norm_shortcut_is_guarded_and_opt_out(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT")
        }

        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("hfb772_force_family_zero_pairing_norm_shortcut_enabled = .True.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT'",
            utilities,
        )
        self.assertIn("hfb772_force_family_zero_pairing_norm_shortcut_is_enabled", solver)
        self.assertIn("hfb772_force_family_zero_pairing_norm_shortcut_active = &", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_active .And. &", solver)
        self.assertIn("hfb776_force_family_final_norm_shortcut_active = &", solver)
        self.assertIn("hfb750_force_family_canonical_norm_qp_bulk_active .And. &", solver)
        self.assertIn("hfb754_force_family_packet_source_default .And. &", solver)
        self.assertLess(
            solver.index(
                "hfb750_force_family_canonical_norm_qp_bulk_active = hfb747_force_family_final_packet_active .And. &"
            ),
            solver.index("hfb776_force_family_final_norm_shortcut_active = &"),
        )
        self.assertIn("hfb755_force_family_chain_source_default .And. &", solver)
        self.assertIn("(CpV0(it-1) == zero) .And. (Abs(si) <= 1.0e-8_pr)", solver)
        self.assertIn("hfb772_force_family_zero_pairing_norm_shortcut_active .Or. &", solver)
        self.assertIn("hfb752_force_family_static_alambda_pair_bulk_pass .And. norm_to_improve", solver)
        self.assertIn("hfb772_force_family_original_sumnz = sumnz(it)", solver)
        self.assertIn("sumnz(it) = zero", solver)
        self.assertIn("[HFB772_FORCE_FAMILY_ZERO_PAIRING_NORM_SHORTCUT]", solver)
        self.assertIn("[HFB776_FORCE_FAMILY_FINAL_NORM_SHORTCUT]", solver)

    def test_hfb934_force_family_stagnant_norm_shortcut_is_guarded_and_opt_out(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB934_FORCE_FAMILY_STAGNANT_NORM_SHORTCUT")
        }

        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("hfb934_force_family_stagnant_norm_shortcut_enabled = .True.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB934_FORCE_FAMILY_STAGNANT_NORM_SHORTCUT'",
            utilities,
        )
        self.assertIn("hfb934_force_family_stagnant_norm_shortcut_is_enabled", solver)
        self.assertIn("hfb934_force_family_stagnant_norm_shortcut_active = &", solver)
        self.assertIn("hfb748_force_family_device_scalar_norm_active .And. &", solver)
        self.assertIn("hfb755_force_family_chain_source_default .And. &", solver)
        self.assertIn("(CpV0(it-1) == zero)", solver)
        self.assertIn("hfb934_force_family_previous_sumnz = Huge(one)", solver)
        self.assertIn("hfb934_force_family_previous_al = Huge(one)", solver)
        self.assertIn("hfb752_force_family_static_alambda_pair_bulk_pass .And. norm_to_improve .And. &", solver)
        self.assertIn("(inner(it) >= 5_ipr)", solver)
        self.assertIn("hfb934_force_family_stagnant_norm_shortcut_candidate = &", solver)
        self.assertIn("Abs(hfb934_force_family_current_sumnz - hfb934_force_family_previous_sumnz)", solver)
        self.assertIn("Abs(al - hfb934_force_family_previous_al)", solver)
        self.assertIn("[HFB934_FORCE_FAMILY_STAGNANT_NORM_SHORTCUT]", solver)

    def test_hfb935_d1s_stagnant_norm_shortcut_is_guarded_and_opt_out(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB935_D1S_STAGNANT_NORM_SHORTCUT")
        }

        self.assertIn("validation-opt-in", policy_statuses)
        self.assertIn("hfb935_d1s_stagnant_norm_shortcut_enabled = .False.", utilities)
        self.assertIn(
            "Call load_rkak_golden_logical_env('HFBTHO_HFB935_D1S_STAGNANT_NORM_SHORTCUT'",
            utilities,
        )
        self.assertIn("hfb935_d1s_stagnant_norm_shortcut_is_enabled", solver)
        self.assertIn("zero_temp_static_alambda_noemin_allowed .And. zero_temp_static_alambda_fused_ready", solver)
        self.assertIn("finite_range .And. (Trim(skyrme) == 'D1S') .And. (icanon == 0)", solver)
        self.assertIn("(CpV0(it-1) == zero) .And. norm_to_improve .And. (inner(it) >= 5_ipr)", solver)
        self.assertIn("hfb935_d1s_stagnant_norm_shortcut_candidate = &", solver)
        self.assertIn("Abs(hfb934_force_family_current_sumnz - hfb934_force_family_previous_sumnz)", solver)
        self.assertIn("Abs(hfb934_force_family_current_sumnz) <= 1.0e-8_pr", solver)
        self.assertIn("Abs(al - hfb934_force_family_previous_al)", solver)
        self.assertIn("[HFB935_D1S_STAGNANT_NORM_SHORTCUT]", solver)

    def test_hfb936_hfbdiag_threaded_submit_is_validation_opt_in(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        makefile = (CODE / "Makefile").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB936_HFBDIAG_THREADED_SUBMIT")
        }

        self.assertIn("validation-opt-in", policy_statuses)
        self.assertIn("hfb936_hfbdiag_threaded_submit_cached = false", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_HFB936_HFBDIAG_THREADED_SUBMIT\")", hfbdiag)
        self.assertIn("pthread_create(&submit_threads[lane]", hfbdiag)
        self.assertIn("hfb936_hfbdiag_submit_lane_worker", hfbdiag)
        self.assertIn("cusolverDnDsyevd(", hfbdiag)
        self.assertIn("!event_timing_enabled", hfbdiag)
        self.assertIn("block_trace_ready == nullptr", hfbdiag)
        self.assertIn("CUDA_LIBS = -lcudart -lcublas -lcusolver -pthread", makefile)
        self.assertIn("CUDA_GENCODE ?= -gencode arch=compute_$(GPU_ARCH),code=sm_$(GPU_ARCH)", makefile)
        self.assertIn("CUDA_FLAGS = -O3 -c $(CUDA_GENCODE) -Xcompiler -fPIC -Xcompiler -pthread", makefile)

    def test_hfb937_hfbdiag_thread_pool_submit_is_validation_opt_in(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        bridge = (CODE / "hfbtho_gpu_bridge.f90").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT")
        }
        disable_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE")
        }
        small_disable_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE")
        }
        icou2_disable_policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE")
        }

        self.assertIn("validation-opt-in", policy_statuses)
        self.assertIn("production-or-runner-mode", disable_policy_statuses)
        self.assertIn("production-or-runner-mode", small_disable_policy_statuses)
        self.assertIn("production-or-runner-mode", icou2_disable_policy_statuses)
        self.assertIn("hfb937_hfbdiag_thread_pool_submit_explicit_value = false", hfbdiag)
        self.assertIn("explicit_env = getenv(\"HFBTHO_HFB937_HFBDIAG_THREAD_POOL_SUBMIT\")", hfbdiag)
        self.assertIn("explicit_env != nullptr && explicit_env[0] != '\\0'", hfbdiag)
        self.assertIn("hfbdiag_env_truthy(explicit_env)", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_GOGNY_LARGE_GPU_FIELD\")", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_GOGNY_LARGE_GPU_FIELD_PROMOTED\")", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_HFB944_LARGE_HFBDIAG_POOL_DISABLE\")", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_HFB983_SMALL_D1S_HFBDIAG_POOL_DISABLE\")", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_HFB985_ICOUP2_HFBDIAG_POOL_DISABLE\")", hfbdiag)
        self.assertIn("!hfbdiag_env_truthy(disable_env)", hfbdiag)
        self.assertIn("hfb983_small_d1s_hfbdiag_pool_context", hfbdiag)
        self.assertIn("[HFB983_SMALL_D1S_HFBDIAG_POOL]", hfbdiag)
        self.assertIn("hfb985_icou2_hfbdiag_pool_context", hfbdiag)
        self.assertIn("hfb985_icou2_hfbdiag_pool_enabled_for_batch", hfbdiag)
        self.assertIn("valid_hfb_blocks < min_blocks", hfbdiag)
        self.assertIn("[HFB985_ICOUP2_HFBDIAG_POOL]", hfbdiag)
        self.assertIn("gpu_hfbdiag_set_small_d1s_pool_context", bridge)
        self.assertIn("gpu_hfbdiag_set_icou2_pool_context", bridge)
        self.assertIn("hfb983_small_d1s_hfbdiag_pool_context = hfbdiag_metadata_batch_is_enabled() .And.", solver)
        self.assertIn("large_metadata_batch_enabled = large_metadata_batch_enabled .Or. hfb983_small_d1s_hfbdiag_pool_context", solver)
        self.assertIn("hfb985_icou2_hfbdiag_pool_context = large_metadata_batch_enabled", solver)
        self.assertIn("((icou == -4) .And. coulomb_gaussian)", solver)
        self.assertIn("Call gpu_hfbdiag_set_small_d1s_pool_context", solver)
        self.assertIn("Call gpu_hfbdiag_set_icou2_pool_context", solver)
        self.assertIn("hfb937_hfbdiag_pool_worker_loop", hfbdiag)
        self.assertIn("hfb937_hfbdiag_pool_submit_and_wait", hfbdiag)
        self.assertIn("pthread_cond_wait", hfbdiag)
        self.assertIn("pthread_detach", hfbdiag)
        self.assertIn("hfb937_thread_pool_submit_active", hfbdiag)
        self.assertIn("hfb937_pool_requested", hfbdiag)
        self.assertIn("!event_timing_enabled", hfbdiag)
        self.assertIn("block_trace_ready == nullptr", hfbdiag)
        self.assertIn("lane_count > 1", hfbdiag)
        self.assertIn("valid_hfb_blocks > 1", hfbdiag)
        self.assertIn("cusolverDnDsyevd(", hfbdiag)

    def test_hfb990_hfbdiag_deferred_info_is_guarded_status_only(self) -> None:
        hfbdiag = (CODE / "hfbtho_gpu_hfbdiag.cu").read_text(encoding="utf-8", errors="ignore")
        policy_statuses = {
            entry["status"]
            for entry in self.matching_policy_entries("HFBTHO_HFB990_HFBDIAG_DEFER_INFO_DISABLE")
        }

        self.assertIn("production-or-runner-mode", policy_statuses)
        self.assertIn("static bool hfb990_hfbdiag_defer_info_enabled(bool event_timing_enabled)", hfbdiag)
        self.assertIn("if (event_timing_enabled) return false;", hfbdiag)
        self.assertIn("getenv(\"HFBTHO_HFB990_HFBDIAG_DEFER_INFO_DISABLE\")", hfbdiag)
        self.assertIn("hfb983_small_d1s_hfbdiag_pool_context || hfb985_icou2_hfbdiag_pool_context", hfbdiag)
        self.assertIn("__global__ void k_hfbdiag_info_summary", hfbdiag)
        self.assertIn("cudaHostAlloc((void**)&h_hfb990_deferred_info_status_host", hfbdiag)
        self.assertIn(
            "hfbdiag_audited_memcpy_async(\n        h_hfb990_deferred_info_status_host",
            hfbdiag,
        )
        self.assertIn("cudaEventRecord(h_hfb990_deferred_info_status_event, 0)", hfbdiag)
        self.assertIn("hfb990_check_deferred_info_status(true)", hfbdiag)
        self.assertIn("release_hfb990_deferred_info_status();", hfbdiag)
        self.assertIn("CUSOLVER Error: HFB990 deferred hfbdiag metadata batch reported", hfbdiag)

    def test_hfb764_hfb106_force_family_density_ro_dj_mirror_is_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        densit = (CODE / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")
        utilities = (CODE / "hfbtho_utilities.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("densit_host_mirror_force_family_ro_dj = 7_ipr", utilities)
        self.assertIn("densit_host_mirror_force_family_ro_dj", solver)
        self.assertIn("force_family_ro_dj_density_active", solver)
        self.assertIn("hfb106_d1_device_field_requested_expect .Or. &", solver)
        self.assertIn("hfb106_d1p_device_field_requested_expect", solver)
        self.assertIn("hfb106_d1n_device_field_requested_expect", solver)
        self.assertIn("hfb755_force_family_chain_source_default .And. &", solver)
        self.assertIn("Abs(Ctau(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Abs(CpV0(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Abs(CrDr(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Abs(CJ(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Abs(Cnrho(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Abs(Cjdr(0)) <= 1.0e-12_pr", solver)
        self.assertIn("Call set_densit_host_mirror_mode(densit_host_mirror_force_family_ro_dj)", solver)
        self.assertIn("(.Not. gpu_expect_takeover_active) .And. densit_gpu_success .And. &", solver)
        self.assertIn("force_family_ro_dj_density_active)) Then", solver)
        self.assertIn("hfb659_ro_only_spin_device_active .Or. force_family_ro_dj_density_active", solver)
        self.assertIn(
            "force_family_ro_dj_mirror_active = host_mirror_mode == densit_host_mirror_force_family_ro_dj",
            densit,
        )
        self.assertIn(
            "force_family_ro_dj_mirror_active) .And. &",
            densit,
        )

    def test_hfb765_hfb106_force_family_broyden_device_gamma_is_guarded(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("force_family_broyden_device_gamma_active", solver)
        self.assertIn("force_family_broyden_device_gamma_active = &", solver)
        self.assertIn("hfb106_d1_device_field_requested .Or. hfb106_d1p_device_field_requested", solver)
        self.assertIn("hfb106_d1n_device_field_requested) .And. &", solver)
        self.assertIn("hfbdiag_gpu_is_enabled() .And. gogny_gpu_broyden_is_enabled() .And. &", solver)
        self.assertIn("(n00 <= 12) .And. (icou == 0) .And. (.Not. coulomb_gaussian) .And. &", solver)
        self.assertIn("(.Not. pairing_regularization) .And. (use_TMR_pairing == 0) .And. &", solver)
        self.assertIn("(.Not. DO_FITT) .And. (.Not. collective_inertia) .And. (.Not. fission_fragments) .And. &", solver)
        self.assertIn("thermal_broyden_device_gamma_active = thermal_broyden_device_gamma_active .Or. &", solver)
        self.assertIn("force_family_broyden_device_gamma_active", solver)

    def test_hfb757_force_family_compact_final_packet_feeds_canonical(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("If(hfb747_force_family_final_packet_active .And. nd >= 3) Then", solver)
        self.assertIn("packet_paired_evvk=allhfb(ib)%arr(1:nd,nd+1)", solver)
        self.assertIn("packet_paired_ek=allhfb(ib)%arr(1:nd,nd+2)", solver)
        self.assertIn("packet_paired_dk=allhfb(ib)%arr(1:nd,nd+3)", solver)
        self.assertIn("packet_paired_ovmax=allhfb(ib)%arr(nd+1:nhfb,3)", solver)
        self.assertIn("Else If(hfb747_force_family_final_packet_active) Then", solver)

    def test_hfb753_force_family_iter_j_is_source_default_under_existing_probe_chain(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("hfb753_force_family_iter_j_source_default", solver)
        self.assertIn("Trim(skyrme) /= 'D1S'", solver)
        self.assertIn("hfb742_force_family_trajectory_probe_is_enabled() .And. &", solver)
        self.assertIn("hfb744_force_family_scalar_host_packet_is_enabled() .And. &", solver)
        self.assertIn("hfb745_force_family_scalar_host_packet_bulk_is_enabled() .And. &", solver)
        self.assertIn("hfb746_force_family_scalar_pair_bulk_is_enabled() .And. &", solver)
        self.assertIn("hfb747_force_family_final_packet_is_enabled()", solver)
        self.assertIn("If(hfb753_force_family_iter_j_source_default .And. (.Not. lpr)) average_J = .False.", solver)

    def test_hfb741_hfb106_force_family_geometry_uses_compact_seed(self) -> None:
        solver = (CODE / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")

        self.assertIn("seed_ws_force_family_on_device", solver)
        self.assertIn("((Trim(skyrme) == 'D1') .Or. (Trim(skyrme) == 'D1p')", solver)
        self.assertIn("(iLST == 0) .And. (iproj == 0)", solver)
        self.assertIn("seed_pack_geometry_ho_on_device = seed_ws_fields_on_device", solver)
        self.assertIn("Call gpu_state_seed_pack_geometry_ho_from_nodes(Int(ngh, C_Int)", solver)
        self.assertIn("success=pack_geometry_seed_success, generation=pack_geometry_seed_generation", solver)
        self.assertIn("Call gpu_state_ensure_pack_geometry(QHLA_opt, FI2D_opt, FI1Z_opt, FI1R_opt, y_opt, &", solver)
        self.assertIn("pack_geometry_generation_token", solver)
        self.assertNotIn("hfb106_force_family_geometry_seed_active", solver)

    def test_hfb979_gogny_phase_graph_is_validation_only_and_profile_safe(self) -> None:
        kernels = (CODE / "hfbtho_gpu_kernels.cu").read_text(encoding="utf-8", errors="ignore")

        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB979_GOGNY_PHASE_GRAPH")}
        self.assertEqual(statuses, {"validation-opt-in"})
        self.assertIn("getenv(\"HFBTHO_HFB979_GOGNY_PHASE_GRAPH\")", kernels)
        self.assertIn("hfb979_gogny_phase_graph_enabled() && !phase_timing_ready", kernels)
        self.assertIn("cudaStreamBeginCapture(hfb972_phase1_stream, cudaStreamCaptureModeGlobal)", kernels)
        self.assertIn("cudaGraphLaunch(hfb979_phase_graph_exec, 0)", kernels)
        self.assertIn("free_hfb979_gogny_phase_graph();", kernels)

    def test_hfb980_expect_subprofile_is_audit_telemetry_only(self) -> None:
        reductions = (CODE / "hfbtho_gpu_reductions.cu").read_text(encoding="utf-8", errors="ignore")

        statuses = {entry["status"] for entry in self.matching_policy_entries("HFBTHO_HFB980_EXPECT_SUBPROFILE")}
        self.assertEqual(statuses, {"audit-telemetry"})
        self.assertIn("getenv(\"HFBTHO_HFB980_EXPECT_SUBPROFILE\")", reductions)
        self.assertIn("hfb980_expect_subprofile_begin_c", reductions)
        self.assertIn("hfb980_expect_trace_tail", reductions)
        self.assertIn("gpu_expect_fused_nocoul_reductions_with_deferred_norm", reductions)


if __name__ == "__main__":
    unittest.main()
