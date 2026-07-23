#!/usr/bin/env python3
"""Focused contracts for topology-planned CPU/GPU nonlinear ownership."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
UTILITIES = ROOT / "code" / "src" / "hfbtho_utilities.f90"
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"
GPU_STATE = ROOT / "code" / "src" / "hfbtho_gpu_state.f90"


def routine(source: str, name: str, kind: str = "subroutine") -> str:
    start = re.search(rf"(?im)^\s*(?:pure\s+)?{kind}\s+{re.escape(name)}\b", source)
    if start is None:
        raise AssertionError(f"missing {kind} {name}")
    end_kind = "function" if "function" in kind else kind
    end = re.search(
        rf"(?im)^\s*end\s+{end_kind}\s+{re.escape(name)}\b", source[start.end() :]
    )
    if end is None:
        raise AssertionError(f"unterminated {kind} {name}")
    return source[start.start() : start.end() + end.end()]


def normalized(source: str) -> str:
    source = re.sub(r"!.*$", "", source, flags=re.MULTILINE)
    source = re.sub(r"&\s*\n\s*&?", " ", source)
    return re.sub(r"\s+", " ", source).strip().lower()


PROBE_SOURCE = r"""
Program gpu_workload_plan_probe
  Use, Intrinsic :: Iso_C_Binding, Only : C_Int
  Use HFBTHO_utilities, Only : i8, HFBTHO_GPU_WORKLOAD_CPU_MAX_NTX, &
       HFBTHO_GPU_WORKLOAD_CPU_MAX_NUV, HFBTHO_GPU_WORKLOAD_CPU_MAX_NDX, &
       gpu_workload_plan_begin_phase, gpu_workload_plan_select, &
       gpu_workload_plan_commit_selection, gpu_workload_plan_commit_auto_cpu_fallback, &
       gpu_workload_plan_snapshot, gpu_workload_plan_audit_selection, &
       gpu_workload_plan_cpu_is_selected, gpu_workload_plan_runtime_cpu_is_selected, &
       gpu_workload_compute_telemetry_score, gpu_workload_frontier_selects_gpu, &
       gpu_workload_checked_mul_i8, gpu_runtime_policy_record_planned_cpu, &
       gpu_runtime_policy_record_backend, &
       gpu_runtime_policy_snapshot, gpu_runtime_policy_allows_gpu, &
       gpu_runtime_policy_requests_gpu, gpu_runtime_policy_report_stage_fallback, &
       gpu_runtime_policy_commit_auto_cpu_frontier, &
       gpu_runtime_policy_requires_gpu, gpu_runtime_audit_close
  Implicit None

  Character(Len=32) :: action
  Character(Len=128) :: policy_reason
  Character(Len=512) :: fingerprint1, fingerprint2
  Character(Len=64) :: basis1, basis2
  Integer(C_Int) :: requested_mode, effective_mode
  Integer(i8) :: generation1, generation2, score1, score2, product
  Logical :: owner, changed, success, selected, pending
  Logical :: commit_changed, commit_success
  Logical :: must_stop, transition_success
  Logical :: valid, build_gpu, backend_known, backend_available, backend_selected

  action = ''
  Call Get_Command_Argument(1, action)
  Select Case(Trim(action))
  Case('boundary')
     Write(*,'(7(a,l1,1x),3(a,i0,1x))') &
          'at_limit=', gpu_workload_frontier_selects_gpu( &
               HFBTHO_GPU_WORKLOAD_CPU_MAX_NTX, HFBTHO_GPU_WORKLOAD_CPU_MAX_NUV, &
               HFBTHO_GPU_WORKLOAD_CPU_MAX_NDX), &
          'ntx_over=', gpu_workload_frontier_selects_gpu(257_i8, 4096_i8, 32_i8), &
          'nuv_over=', gpu_workload_frontier_selects_gpu(256_i8, 4097_i8, 32_i8), &
          'ndx_over=', gpu_workload_frontier_selects_gpu(256_i8, 4096_i8, 33_i8), &
          'deformed_nuv=', gpu_workload_frontier_selects_gpu(220_i8, 6000_i8, 30_i8), &
          'deformed_ndx=', gpu_workload_frontier_selects_gpu(200_i8, 3000_i8, 48_i8), &
          'all_small=', gpu_workload_frontier_selects_gpu(165_i8, 2501_i8, 25_i8), &
          'max_ntx=', HFBTHO_GPU_WORKLOAD_CPU_MAX_NTX, &
          'max_nuv=', HFBTHO_GPU_WORKLOAD_CPU_MAX_NUV, &
          'max_ndx=', HFBTHO_GPU_WORKLOAD_CPU_MAX_NDX
  Case('telemetry')
     Call gpu_workload_compute_telemetry_score(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, score1, success)
     If(.Not. success) Error Stop 'small score failed'
     Call gpu_workload_compute_telemetry_score(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, score2, success)
     If(.Not. success) Error Stop 'large score failed'
     Write(*,'(2(a,i0,1x))') 'small_score=', score1, 'large_score=', score2
  Case('fresh')
     Write(*,'(3(a,l1,1x))') 'allows=', gpu_runtime_policy_allows_gpu(), &
          'requests=', gpu_runtime_policy_requests_gpu(), &
          'requires=', gpu_runtime_policy_requires_gpu()
  Case('required-cpu')
     Call gpu_workload_plan_begin_phase()
     Write(*,'(a,l1,1x)',Advance='no') 'preplan_allows=', gpu_runtime_policy_allows_gpu()
     Call gpu_workload_plan_select(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'small plan failed'
     Write(*,'(a,l1,1x)',Advance='no') 'staged_allows=', gpu_runtime_policy_allows_gpu()
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'small commit failed'
     Call gpu_runtime_policy_record_planned_cpu('topology_planned_cpu_frontier')
     Call gpu_runtime_policy_snapshot(requested_mode, effective_mode, valid, build_gpu, &
          backend_known, backend_available, backend_selected, policy_reason)
     Write(*,'(2(a,i0,1x),9(a,l1,1x),a,a)') &
          'requested=', requested_mode, 'effective=', effective_mode, &
          'owner_gpu=', owner, 'changed=', commit_changed, 'valid=', valid, &
          'allows=', gpu_runtime_policy_allows_gpu(), &
          'planned_cpu=', gpu_workload_plan_cpu_is_selected(), &
          'requires=', gpu_runtime_policy_requires_gpu(), 'backend_known=', backend_known, &
          'backend_available=', backend_available, 'backend_selected=', backend_selected, &
          'reason=', Trim(policy_reason)
  Case('repeat')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'first plan failed'
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'first commit failed'
     Call gpu_runtime_policy_record_planned_cpu('topology_planned_cpu_frontier')
     Call gpu_workload_plan_snapshot(generation1, score1, owner, selected, pending, &
          fingerprint1, basis1)
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'second plan failed'
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'second commit failed'
     Call gpu_runtime_policy_record_planned_cpu('topology_planned_cpu_frontier')
     Call gpu_workload_plan_snapshot(generation2, score2, owner, selected, pending, &
          fingerprint2, basis2)
     Write(*,'(2(a,i0,1x),3(a,l1,1x))') 'generation1=', generation1, &
          'generation2=', generation2, 'changed=', commit_changed, &
          'fingerprint_same=', Trim(fingerprint1) == Trim(fingerprint2), &
          'basis_same=', Trim(basis1) == Trim(basis2)
  Case('owner')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, owner, changed, success)
     Write(*,'(3(a,l1,1x))') 'owner_gpu=', owner, 'changed=', changed, 'success=', success
  Case('large-owner')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, owner, changed, success)
     Call gpu_runtime_policy_snapshot(requested_mode, effective_mode, valid, build_gpu, &
          backend_known, backend_available, backend_selected, policy_reason)
     Write(*,'(5(a,l1,1x),a,a)') 'owner_gpu=', owner, 'changed=', changed, &
          'success=', success, 'valid=', valid, 'backend_known=', backend_known, &
          'reason=', Trim(policy_reason)
  Case('gpu-two-phase')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'gpu stage failed'
     Write(*,'(a,l1,1x)',Advance='no') 'staged_allows=', gpu_runtime_policy_allows_gpu()
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     Write(*,'(a,l1,1x)',Advance='no') 'unproved_commit=', commit_success
     Call gpu_runtime_policy_record_backend(.True., .True., 'probe_backend_proved')
     Write(*,'(a,l1,1x)',Advance='no') 'proved_pending_allows=', gpu_runtime_policy_allows_gpu()
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     Call gpu_workload_plan_snapshot(generation1, score1, owner, selected, pending, &
          fingerprint1, basis1)
     Write(*,'(5(a,l1,1x),a,i0)') 'commit=', commit_success, &
          'changed=', commit_changed, 'selected=', selected, 'pending=', pending, &
          'allows=', gpu_runtime_policy_allows_gpu(), 'generation=', generation1
  Case('auto-fallback')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'fallback stage failed'
     Call gpu_runtime_policy_record_backend(.False., .False., 'probe_backend_failed')
     Call gpu_workload_plan_commit_auto_cpu_fallback(commit_changed, commit_success)
     Call gpu_workload_plan_snapshot(generation1, score1, owner, selected, pending, &
          fingerprint1, basis1)
     Write(*,'(6(a,l1,1x),a,a)') 'commit=', commit_success, 'owner_gpu=', owner, &
          'selected=', selected, 'pending=', pending, 'allows=', gpu_runtime_policy_allows_gpu(), &
          'planned_cpu=', gpu_workload_plan_cpu_is_selected(), &
          'basis=', Trim(basis1)
  Case('runtime-fallback')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'runtime fallback stage failed'
     Call gpu_runtime_policy_record_backend(.True., .True., 'probe_backend_proved')
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'runtime GPU commit failed'
     Call gpu_workload_plan_snapshot(generation1, score1, owner, selected, pending, &
          fingerprint1, basis1)
     Call gpu_runtime_policy_report_stage_fallback('pack_geometry', 7, 'both', &
          41_i8, 'cpu_pack_geometry', 0_i8, .True., &
          'pack_geometry_seed_transaction_failed', must_stop)
     If(must_stop) Error Stop 'AUTO fallback unexpectedly terminal'
     Call gpu_runtime_policy_commit_auto_cpu_frontier('pack_geometry', 7, &
          'pack_geometry_seed_transaction_failed', transition_success)
     If(.Not. transition_success) Error Stop 'runtime CPU transition failed'
     ! Both direct re-selection and a later forced-GPU basis phase must remain
     ! unable to resurrect the abandoned device frontier.
     Call gpu_runtime_policy_record_backend(.True., .True., 'illegal_reentry')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(25_i8, 455_i8, 49_i8, 455_i8, 13447_i8, &
          3792568_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'runtime CPU restage failed'
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'runtime CPU recommit failed'
     Call gpu_runtime_policy_record_planned_cpu('must_not_relabel_runtime_cpu')
     Call gpu_workload_plan_audit_selection(.False.)
     Call gpu_workload_plan_snapshot(generation2, score2, owner, selected, pending, &
          fingerprint2, basis2)
     Call gpu_runtime_policy_snapshot(requested_mode, effective_mode, valid, build_gpu, &
          backend_known, backend_available, backend_selected, policy_reason)
     Write(*,'(2(a,i0,1x),13(a,l1,1x),2(a,i0,1x),a,a)') &
          'requested=', requested_mode, 'effective=', effective_mode, &
          'transition=', transition_success, 'must_stop=', must_stop, &
          'runtime_cpu=', gpu_workload_plan_runtime_cpu_is_selected(), &
          'planned_cpu=', gpu_workload_plan_cpu_is_selected(), &
          'owner_gpu=', owner, 'selected=', selected, 'pending=', pending, &
          'allows=', gpu_runtime_policy_allows_gpu(), &
          'requests=', gpu_runtime_policy_requests_gpu(), 'valid=', valid, &
          'backend_known=', backend_known, 'backend_available=', backend_available, &
          'backend_selected=', backend_selected, &
          'generation1=', generation1, 'generation2=', generation2, &
          'basis=', Trim(basis2)
     Call gpu_runtime_audit_close()
  Case('audit')
     Call gpu_workload_plan_begin_phase()
     Call gpu_workload_plan_select(17_i8, 165_i8, 25_i8, 165_i8, 2501_i8, &
          362472_i8, 1600_i8, owner, changed, success)
     If(.Not. success) Error Stop 'audit plan failed'
     Call gpu_workload_plan_commit_selection(commit_changed, commit_success)
     If(.Not. commit_success) Error Stop 'audit commit failed'
     Call gpu_runtime_policy_record_planned_cpu('topology_planned_cpu_frontier')
     Call gpu_workload_plan_audit_selection(.False.)
     Call gpu_runtime_audit_close()
  Case('overflow')
     Call gpu_workload_checked_mul_i8(Huge(0_i8), 2_i8, product, success)
     Write(*,'(a,l1,1x,a,i0)') 'success=', success, 'product=', product
  Case Default
     Error Stop 'unknown action'
  End Select
End Program gpu_workload_plan_probe
"""


def parse_summary(stdout: str) -> dict[str, str]:
    result: dict[str, str] = {}
    for token in stdout.replace("\n", " ").split():
        if "=" not in token:
            continue
        key, value = token.split("=", 1)
        result[key] = value
    return result


class GpuWorkloadPlanSourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = UTILITIES.read_text(encoding="utf-8")
        cls.solver = SOLVER.read_text(encoding="utf-8")
        cls.gpu_state = GPU_STATE.read_text(encoding="utf-8")

    def test_model_is_dimension_topology_only(self) -> None:
        body = normalized(routine(self.utilities, "gpu_workload_plan_select"))
        for metric in (
            "nbx",
            "ntx",
            "ndx",
            "nqp",
            "nuv",
            "block_cubic_work",
            "mesh_points",
        ):
            self.assertIn(metric, body)
        for forbidden in ("npr", "nucleus", "neutron", "proton", "skyrme", "n00"):
            with self.subTest(forbidden=forbidden):
                self.assertNotIn(forbidden, body)

    def test_entry_clamps_before_policy_or_any_base0_path(self) -> None:
        entry = normalized(routine(self.solver, "HFBTHO_DFT_SOLVER"))
        begin = entry.index("call gpu_workload_plan_begin_phase()")
        policy = entry.index("call init_gpu_runtime_policy()")
        first_preparer = entry.index("call preparer(")
        self.assertLess(begin, policy)
        self.assertLess(policy, first_preparer)
        self.assertNotIn("gpu_init(", entry)
        self.assertIn(
            "densit_gpu_runtime_disabled = .not. gpu_runtime_policy_allows_gpu()",
            entry[begin:first_preparer],
        )

    def test_base0_owns_lazy_initialization_after_complete_host_sizing(self) -> None:
        body = normalized(routine(self.solver, "base0"))
        stage = body.index("call gpu_workload_plan_select(")
        initialize = body.index("gpu_init(0_c_int)")
        commit = body.index("call gpu_workload_plan_commit_selection(")
        topology_done = body.index("nbx=ib; ntx=ilauf")
        self.assertLess(topology_done, stage)
        self.assertLess(stage, initialize)
        self.assertLess(initialize, commit)
        self.assertIn("if(.not. backend_known) then", body[stage:commit])
        self.assertIn("backend_init_attempted = .true.", body[stage:commit])
        self.assertGreaterEqual(
            body[stage:commit].count("if(gpu_runtime_policy_allows_gpu()) then"), 2
        )

    def test_every_preparer_and_post_read_base0_uses_same_owner_boundary(self) -> None:
        entry = normalized(routine(self.solver, "HFBTHO_DFT_SOLVER"))
        preparer = normalized(routine(self.solver, "preparer"))
        self.assertEqual(entry.count("call base0("), 2)
        self.assertEqual(preparer.count("call base0("), 1)
        base0 = normalized(routine(self.solver, "base0"))
        self.assertIn("call gpu_workload_plan_begin_phase()", base0)
        self.assertIn("call gpu_workload_plan_select(", base0)
        self.assertIn("call gpu_state_begin_basis_transition(", base0)

    def test_coherent_clamp_is_part_of_the_central_allows_contract(self) -> None:
        body = normalized(
            routine(self.utilities, "gpu_runtime_policy_allows_gpu", kind="logical function")
        )
        for contract in (
            "gpu_runtime_backend_known",
            "gpu_runtime_backend_available",
            "gpu_runtime_backend_selected",
            "gpu_workload_plan_enforced",
            ".not. gpu_workload_plan_pending",
            "gpu_workload_plan_selected",
            "gpu_workload_plan_gpu_owner",
        ):
            self.assertIn(contract, body)

    def test_planned_cpu_query_excludes_backend_fallback(self) -> None:
        body = normalized(
            routine(
                self.utilities,
                "gpu_workload_plan_cpu_is_selected",
                kind="logical function",
            )
        )
        for contract in (
            "gpu_workload_plan_enforced",
            ".not. gpu_workload_plan_pending",
            "gpu_workload_plan_selected",
            ".not. gpu_workload_plan_gpu_owner",
            ".not. gpu_workload_plan_backend_fallback",
        ):
            self.assertIn(contract, body)

    def test_staging_cannot_advance_generation_or_publish_owner(self) -> None:
        stage = normalized(routine(self.utilities, "gpu_workload_plan_select"))
        commit = normalized(routine(self.utilities, "gpu_workload_plan_commit_selection"))
        self.assertNotIn("gpu_workload_plan_generation = next_generation", stage)
        self.assertIn("gpu_workload_plan_pending = .true.", stage)
        self.assertIn("gpu_workload_plan_selected = .false.", stage)
        self.assertIn("gpu_workload_plan_gpu_owner = .false.", stage)
        self.assertIn(
            "call gpu_workload_checked_add_i8(gpu_workload_plan_generation, 1_i8",
            commit,
        )
        self.assertIn("if(gpu_workload_candidate_gpu_owner) then", commit)
        for proof in ("backend_known", "backend_available", "backend_selected"):
            self.assertIn(proof, commit)

    def test_workload_audit_has_complete_existing_schema_payload(self) -> None:
        body = normalized(routine(self.utilities, "gpu_workload_plan_audit_selection"))
        for field in (
            "workload_owner_selection",
            "model=",
            "model_version=",
            "fingerprint=",
            "nbx=",
            "ntx=",
            "ndx=",
            "nqp=",
            "nuv=",
            "block_cubic_work=",
            "mesh_points=",
            "telemetry_score=",
            "cpu_max_ntx=",
            "cpu_max_nuv=",
            "cpu_max_ndx=",
            "force_override=",
            "backend_init_attempted=",
            "gpu_workload_plan_backend_fallback",
        ):
            with self.subTest(field=field):
                self.assertIn(field, body)

    def test_validation_override_is_explicit_and_default_absent(self) -> None:
        body = normalized(routine(self.utilities, "gpu_workload_read_force_owner"))
        self.assertIn("hfbtho_gpu_workload_force_owner", body)
        self.assertIn("force_owner = hfbtho_gpu_workload_force_model", body)
        self.assertIn("case('cpu')", body)
        self.assertIn("case('gpu')", body)

    def test_frontier_is_conjunctive_cpu_envelope_not_score_threshold(self) -> None:
        select = normalized(routine(self.utilities, "gpu_workload_plan_select"))
        frontier = normalized(
            routine(
                self.utilities,
                "gpu_workload_frontier_selects_gpu",
                kind="logical function",
            )
        )
        self.assertIn("gpu_workload_frontier_selects_gpu(ntx, nuv, ndx)", select)
        self.assertNotIn("gpu_workload_candidate_score >=", select)
        for term in (
            "ntx > hfbtho_gpu_workload_cpu_max_ntx",
            "nuv > hfbtho_gpu_workload_cpu_max_nuv",
            "ndx > hfbtho_gpu_workload_cpu_max_ndx",
        ):
            self.assertIn(term, frontier)

    def test_required_force_cpu_cannot_override_model_gpu(self) -> None:
        select = normalized(routine(self.utilities, "gpu_workload_plan_select"))
        forbidden = select.index("required_model_gpu_force_cpu_forbidden")
        self.assertLess(forbidden, select.index("gpu_workload_candidate_ready = .true."))
        self.assertIn("model_gpu_owner", select[:forbidden])
        self.assertIn("hfbtho_gpu_mode_required", select[:forbidden])

    def test_basis_transition_syncs_then_revokes_complete_authority_set(self) -> None:
        transition = normalized(
            routine(self.gpu_state, "gpu_state_begin_basis_transition")
        )
        invalidate = normalized(
            routine(self.gpu_state, "gpu_state_invalidate_basis_publications")
        )
        self.assertLess(
            transition.index("gpu_device_synchronize_checked()"),
            transition.index("call gpu_state_invalidate_basis_publications()"),
        )
        self.assertLess(
            transition.index("call gpu_invalidate_gogny_basis_metadata_caches()"),
            transition.index("call gpu_state_invalidate_basis_publications()"),
        )
        self.assertNotIn("gpu_default_stream_synchronize_checked()", transition)
        self.assertIn("gpu_runtime_policy_has_backend_context()", transition)
        for revoker in (
            "gpu_state_mark_gogny_fields_dirty",
            "gpu_state_mark_qp_dirty",
            "gpu_state_clear_qp_structure_cache",
            "gpu_state_mark_rkak_dirty",
            "gpu_state_mark_brin_dirty",
            "gpu_state_mark_brout_dirty",
            "gpu_state_mark_density_dirty",
            "pack_geometry_generation_published = 0_i8",
            "wdcori_ready = .false.",
            "mesh_ready = .false.",
            "field_scalars_cache_valid = .false.",
        ):
            with self.subTest(revoker=revoker):
                self.assertIn(revoker, invalidate)

    def test_every_same_size_base0_transition_advances_and_exposes_snapshot(self) -> None:
        transition = normalized(
            routine(self.gpu_state, "gpu_state_begin_basis_transition")
        )
        snapshot = normalized(
            routine(self.gpu_state, "gpu_state_basis_transition_snapshot")
        )
        revoked = normalized(
            routine(
                self.gpu_state,
                "gpu_state_basis_publications_revoked",
                kind="logical function",
            )
        )
        self.assertIn("next_generation = basis_transition_generation + 1_i8", transition)
        publish = transition.index("basis_transition_generation = next_generation")
        self.assertLess(
            transition.index("if(sync_status /= 1_c_int) return"), publish
        )
        self.assertLess(
            transition.index("if(.not. gpu_state_basis_publications_revoked()) return"),
            publish,
        )
        self.assertNotIn("if(trim(fingerprint) ==", transition)
        self.assertIn("fingerprint = basis_transition_fingerprint", snapshot)
        for token in (
            "qp_generation_published == 0_i8",
            "rkak_generation_published == 0_i8",
            "density_generation_published == 0_i8",
            "local_field_generation_published == 0_i8",
            "gogny_field_generation_published == 0_i8",
            "brin_generation_published == 0_i8",
            "brout_generation_published == 0_i8",
            "pack_geometry_generation_published == 0_i8",
        ):
            self.assertIn(token, revoked)


class GpuWorkloadPlanRuntimeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        compiler = shutil.which("gfortran")
        if compiler is None:
            raise unittest.SkipTest("gfortran is unavailable")
        cls._tmp = tempfile.TemporaryDirectory()
        cls.tmp = Path(cls._tmp.name)
        source = cls.tmp / "gpu_workload_plan_probe.f90"
        module = cls.tmp / "hfbtho_utilities.o"
        cls.probe = cls.tmp / "gpu_workload_plan_probe"
        source.write_text(PROBE_SOURCE, encoding="utf-8")
        subprocess.run(
            [
                compiler,
                "-c",
                str(UTILITIES),
                "-O0",
                "-cpp",
                "-DUSE_GPU=1",
                "-ffree-line-length-none",
                f"-J{cls.tmp}",
                "-o",
                str(module),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                compiler,
                str(source),
                str(module),
                f"-I{cls.tmp}",
                "-o",
                str(cls.probe),
            ],
            check=True,
            text=True,
            capture_output=True,
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def run_probe(
        self,
        action: str,
        *,
        mode: str = "auto",
        force_owner: str | None = None,
        audit: Path | None = None,
    ) -> tuple[dict[str, str], subprocess.CompletedProcess[str]]:
        environment = os.environ.copy()
        environment["HFBTHO_GPU_MODE"] = mode
        environment.pop("HFBTHO_GPU_WORKLOAD_FORCE_OWNER", None)
        environment.pop("HFBTHO_GPU_AUDIT_FILE", None)
        environment.pop("HFBTHO_GPU_AUDIT_JSONL", None)
        if force_owner is not None:
            environment["HFBTHO_GPU_WORKLOAD_FORCE_OWNER"] = force_owner
        if audit is not None:
            environment["HFBTHO_GPU_AUDIT_FILE"] = str(audit)
        completed = subprocess.run(
            [str(self.probe), action],
            env=environment,
            check=True,
            text=True,
            capture_output=True,
        )
        return parse_summary(completed.stdout), completed

    def test_deterministic_frontier_and_each_independent_limit(self) -> None:
        summary, _ = self.run_probe("boundary")
        self.assertEqual(summary["at_limit"], "F")
        self.assertEqual(summary["ntx_over"], "T")
        self.assertEqual(summary["nuv_over"], "T")
        self.assertEqual(summary["ndx_over"], "T")
        self.assertEqual(summary["deformed_nuv"], "T")
        self.assertEqual(summary["deformed_ndx"], "T")
        self.assertEqual(summary["all_small"], "F")
        self.assertEqual(summary["max_ntx"], "256")
        self.assertEqual(summary["max_nuv"], "4096")
        self.assertEqual(summary["max_ndx"], "32")

    def test_score_is_stable_telemetry_not_owner_boundary(self) -> None:
        summary, _ = self.run_probe("telemetry")
        self.assertEqual(summary["small_score"], "385137")
        self.assertEqual(summary["large_score"], "3904597")

    def test_fresh_auto_policy_never_authorizes_gpu_without_backend_or_plan(self) -> None:
        summary, _ = self.run_probe("fresh", mode="auto")
        self.assertEqual(summary["allows"], "F")
        self.assertEqual(summary["requests"], "T")
        self.assertEqual(summary["requires"], "F")

    def test_required_mode_accepts_planned_cpu_without_backend_probe(self) -> None:
        summary, _ = self.run_probe("required-cpu", mode="required")
        self.assertEqual(summary["preplan_allows"], "F")
        self.assertEqual(summary["staged_allows"], "F")
        self.assertEqual(summary["owner_gpu"], "F")
        self.assertEqual(summary["valid"], "T")
        self.assertEqual(summary["allows"], "F")
        self.assertEqual(summary["planned_cpu"], "T")
        self.assertEqual(summary["requires"], "F")
        self.assertEqual(summary["backend_known"], "F")
        self.assertEqual(summary["backend_available"], "F")
        self.assertEqual(summary["backend_selected"], "F")
        self.assertEqual(summary["reason"], "topology_planned_cpu_frontier")

    def test_identical_topology_advances_generation_not_fingerprint(self) -> None:
        summary, _ = self.run_probe("repeat")
        self.assertEqual(int(summary["generation2"]), int(summary["generation1"]) + 1)
        self.assertEqual(summary["changed"], "T")
        self.assertEqual(summary["fingerprint_same"], "T")
        self.assertEqual(summary["basis_same"], "T")

    def test_force_override_is_validation_only_and_policy_clamped(self) -> None:
        forced_gpu, _ = self.run_probe("owner", force_owner="gpu")
        self.assertEqual(forced_gpu["owner_gpu"], "T")
        forced_cpu, _ = self.run_probe("owner", force_owner="cpu")
        self.assertEqual(forced_cpu["owner_gpu"], "F")
        off, _ = self.run_probe("owner", mode="off", force_owner="gpu")
        self.assertEqual(off["owner_gpu"], "F")

    def test_required_force_cpu_on_model_gpu_fails_before_backend_work(self) -> None:
        summary, _ = self.run_probe(
            "large-owner", mode="required", force_owner="cpu"
        )
        self.assertEqual(summary["success"], "F")
        self.assertEqual(summary["valid"], "F")
        self.assertEqual(summary["backend_known"], "F")
        self.assertEqual(summary["reason"], "required_model_gpu_force_cpu_forbidden")

    def test_gpu_owner_is_published_only_after_backend_proof(self) -> None:
        summary, _ = self.run_probe("gpu-two-phase", mode="auto")
        self.assertEqual(summary["staged_allows"], "F")
        self.assertEqual(summary["unproved_commit"], "F")
        self.assertEqual(summary["proved_pending_allows"], "F")
        self.assertEqual(summary["commit"], "T")
        self.assertEqual(summary["selected"], "T")
        self.assertEqual(summary["pending"], "F")
        self.assertEqual(summary["allows"], "T")
        self.assertEqual(summary["generation"], "1")

    def test_auto_backend_failure_commits_explicit_cpu_fallback(self) -> None:
        summary, _ = self.run_probe("auto-fallback", mode="auto")
        self.assertEqual(summary["commit"], "T")
        self.assertEqual(summary["owner_gpu"], "F")
        self.assertEqual(summary["selected"], "T")
        self.assertEqual(summary["pending"], "F")
        self.assertEqual(summary["allows"], "F")
        self.assertEqual(summary["planned_cpu"], "F")
        self.assertEqual(summary["basis"], "cuda_backend_auto_fallback")

    def test_stage_auto_fallback_is_one_way_and_audited_as_an_owner_transition(self) -> None:
        audit = self.tmp / "runtime-stage-fallback.jsonl"
        summary, _ = self.run_probe(
            "runtime-fallback", mode="auto", force_owner="gpu", audit=audit
        )
        self.assertEqual(summary["requested"], "1")
        self.assertEqual(summary["effective"], "0")
        self.assertEqual(summary["transition"], "T")
        self.assertEqual(summary["must_stop"], "F")
        self.assertEqual(summary["runtime_cpu"], "T")
        self.assertEqual(summary["planned_cpu"], "F")
        self.assertEqual(summary["owner_gpu"], "F")
        self.assertEqual(summary["selected"], "T")
        self.assertEqual(summary["pending"], "F")
        self.assertEqual(summary["allows"], "F")
        self.assertEqual(summary["requests"], "F")
        self.assertEqual(summary["valid"], "T")
        self.assertEqual(summary["backend_known"], "T")
        self.assertEqual(summary["backend_available"], "F")
        self.assertEqual(summary["backend_selected"], "F")
        self.assertEqual(int(summary["generation2"]), int(summary["generation1"]) + 2)
        self.assertEqual(summary["basis"], "runtime_stage_auto_fallback")

        records = [json.loads(line) for line in audit.read_text(encoding="utf-8").splitlines()]
        fallback = next(record for record in records if record["event"] == "pack_geometry")
        self.assertTrue(fallback["fallback"])
        self.assertEqual(fallback["status"], "fallback")
        transition_index = records.index(fallback) + 1
        backend_transition, workload_transition = records[transition_index : transition_index + 2]
        self.assertEqual(
            (backend_transition["event"], backend_transition["phase"], backend_transition["status"]),
            ("backend_selection", "runtime_fallback", "runtime_fallback"),
        )
        self.assertEqual(
            (workload_transition["event"], workload_transition["phase"], workload_transition["status"]),
            ("workload_owner_selection", "runtime_fallback", "runtime_cpu"),
        )
        self.assertEqual(backend_transition["generation"], workload_transition["generation"])
        for event in (backend_transition, workload_transition):
            self.assertFalse(event["fallback"])
            self.assertEqual(event["owner"], "cpu_nonlinear_frontier")
            self.assertEqual(event["reason"], "runtime_stage_auto_cpu_fallback")
            self.assertEqual(event["effective_mode"], "off")
            self.assertTrue(event["backend_known"])
            self.assertFalse(event["backend_available"])
            self.assertFalse(event["backend_selected"])

        later = records[transition_index + 2]
        self.assertEqual(later["event"], "workload_owner_selection")
        self.assertEqual(later["phase"], "basis_boundary")
        self.assertEqual(later["status"], "runtime_cpu")
        self.assertFalse(later["fallback"])
        self.assertIn("selection_basis=runtime_stage_auto_fallback", later["reason"])
        self.assertEqual(
            [record["event"] for record in records[transition_index + 2 :] ].count(
                "backend_selection"
            ),
            0,
        )

    def test_invalid_or_truncated_force_override_fails_closed(self) -> None:
        invalid, _ = self.run_probe("owner", force_owner="device")
        self.assertEqual(invalid["success"], "F")
        truncated, _ = self.run_probe("owner", force_owner="g" * 64)
        self.assertEqual(truncated["success"], "F")

    def test_overflow_is_rejected_without_wrapping(self) -> None:
        summary, _ = self.run_probe("overflow")
        self.assertEqual(summary["success"], "F")
        self.assertEqual(summary["product"], "0")

    def test_jsonl_selection_is_planned_cpu_not_fallback(self) -> None:
        audit = self.tmp / "workload-selection.jsonl"
        self.run_probe("audit", mode="required", audit=audit)
        records = [json.loads(line) for line in audit.read_text(encoding="utf-8").splitlines()]
        event = next(record for record in records if record["event"] == "workload_owner_selection")
        self.assertEqual(event["owner"], "cpu_nonlinear_frontier")
        self.assertEqual(event["status"], "planned_cpu")
        self.assertFalse(event["fallback"])
        self.assertEqual(event["fallback_reason"], "")
        self.assertIn("model=basis_topology_frontier", event["reason"])
        self.assertIn("telemetry_score=", event["reason"])
        self.assertIn("cpu_max_ntx=256", event["reason"])
        self.assertIn("backend_init_attempted=false", event["reason"])
        self.assertIn("force_override=none", event["reason"])


if __name__ == "__main__":
    unittest.main()
