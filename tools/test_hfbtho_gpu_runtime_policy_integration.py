#!/usr/bin/env python3
"""Source contracts for operational HFBTHO_GPU_MODE routing.

These tests intentionally stay independent of a CUDA installation.  They verify
that the centralized runtime policy dominates the solver entry point and every
early, unconditional device route which can run before the narrower physics
envelopes are selected.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"


def read_source(name: str) -> str:
    return (SRC / name).read_text(encoding="utf-8", errors="ignore")


def subroutine(source: str, name: str) -> str:
    """Return one named Fortran subroutine, case-insensitively."""

    start = re.search(rf"(?im)^\s*subroutine\s+{re.escape(name)}\b", source)
    if start is None:
        raise AssertionError(f"missing subroutine {name}")
    end = re.search(
        rf"(?im)^\s*end\s+subroutine\s+{re.escape(name)}\b", source[start.end() :]
    )
    if end is None:
        raise AssertionError(f"unterminated subroutine {name}")
    return source[start.start() : start.end() + end.end()]


def normalized(source: str) -> str:
    """Collapse Fortran continuations and insignificant whitespace."""

    source = re.sub(r"!.*$", "", source, flags=re.MULTILINE)
    source = re.sub(r"&\s*\n\s*&?", " ", source)
    return re.sub(r"\s+", " ", source).strip().lower()


def logical_lines(source: str) -> list[str]:
    """Return simple logical Fortran lines, joining ampersand continuations."""

    result: list[str] = []
    pending = ""
    for physical in source.splitlines():
        line = re.sub(r"!.*$", "", physical).strip()
        if not line:
            continue
        if pending:
            line = line.lstrip("&").lstrip()
            pending = f"{pending} {line}"
        else:
            pending = line
        if pending.rstrip().endswith("&"):
            pending = pending.rstrip()[:-1].rstrip()
            continue
        result.append(re.sub(r"\s+", " ", pending).strip().lower())
        pending = ""
    if pending:
        result.append(re.sub(r"\s+", " ", pending).strip().lower())
    return result


def positively_allows_gpu(condition: str) -> bool:
    compact = re.sub(r"\s+", "", condition.lower())
    token = "gpu_runtime_policy_allows_gpu()"
    location = compact.find(token)
    if location < 0:
        return False
    prefix = compact[max(0, location - 8) : location]
    return ".not." not in prefix and "not(" not in prefix


def unguarded_calls(source: str, routine_names: tuple[str, ...]) -> list[str]:
    """Find calls which are not dominated by a positive runtime-policy IF."""

    targets = tuple(name.lower() for name in routine_names)
    # Each stack item records the IF condition and whether execution is in its
    # true branch.  A policy IF's ELSE must not count as a positive guard.
    stack: list[tuple[str, bool]] = []
    failures: list[str] = []
    for line in logical_lines(source):
        if re.match(r"^end\s*if\b", line):
            if stack:
                stack.pop()
            continue
        if re.match(r"^else\s*if\b", line):
            if stack:
                stack[-1] = (line, True)
            continue
        if re.match(r"^else\b", line):
            if stack:
                condition, true_branch = stack[-1]
                stack[-1] = (condition, not true_branch)
            continue

        called = [name for name in targets if re.search(rf"\bcall\s+{re.escape(name)}\b", line)]
        if called:
            direct_guard = bool(
                re.match(
                    r"^if\s*\(\s*gpu_runtime_policy_allows_gpu\(\)\s*\)\s*call\b",
                    line,
                )
            )
            enclosing_guard = any(
                true_branch and positively_allows_gpu(condition)
                for condition, true_branch in stack
            )
            if not (direct_guard or enclosing_guard):
                failures.append(line)

        match = re.match(r"^if\s*\((.*)\)\s*then\s*$", line)
        if match:
            stack.append((match.group(1), True))
    return failures


def assert_final_false_clamp(
    testcase: unittest.TestCase,
    body: str,
    selector: str,
    *,
    after_last_true: bool = True,
) -> int:
    """Require an explicit fail-closed selector clamp and return its position."""

    text = normalized(body)
    clamp_pattern = re.compile(
        rf"if\s*\(\s*\.not\.\s*gpu_runtime_policy_allows_gpu\(\)\s*\)\s*"
        rf"{re.escape(selector.lower())}\s*=\s*\.false\."
    )
    clamps = list(clamp_pattern.finditer(text))
    testcase.assertTrue(
        clamps,
        f"{selector} must have an explicit final HFBTHO_GPU_MODE fail-closed clamp",
    )
    clamp = clamps[-1].start()
    if after_last_true:
        true_assignments = list(
            re.finditer(rf"\b{re.escape(selector.lower())}\s*=\s*\.true\.", text)
        )
        if true_assignments:
            testcase.assertGreater(
                clamp,
                true_assignments[-1].start(),
                f"{selector} policy clamp can be overwritten by a later true assignment",
            )
    return clamp


class GpuRuntimePolicyIntegrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.solver = read_source("hfbtho_solver.f90")
        cls.gogny = read_source("hfbtho_gogny.f90")
        cls.state = read_source("hfbtho_gpu_state.f90")
        cls.densit = read_source("hfbtho_densit_gpu.f90")
        cls.multipole = read_source("hfbtho_multipole_moments.f90")
        cls.utilities = read_source("hfbtho_utilities.f90")

    def test_solver_entry_rejects_invalid_policy_before_lazy_base0_cuda(self) -> None:
        entry = normalized(subroutine(self.solver, "HFBTHO_DFT_SOLVER"))
        initialize = entry.find("call init_gpu_runtime_policy()")
        validity = entry.find("gpu_runtime_policy_is_valid()")
        first_preparer = entry.find("call preparer(")
        self.assertGreaterEqual(initialize, 0, "solver entry never initializes HFBTHO_GPU_MODE")
        self.assertGreater(validity, initialize, "policy validity must be checked after initialization")
        self.assertGreater(first_preparer, validity, "invalid policy must be rejected before base0")
        self.assertNotIn("gpu_init(", entry, "CUDA initialization must remain lazy until base0")

        invalid_check = re.search(
            r"if\s*\(\s*\.not\.\s*gpu_runtime_policy_is_valid\(\)\s*\)\s*then",
            entry,
        )
        self.assertIsNotNone(invalid_check, "invalid policy needs a dedicated fail-closed branch")
        assert invalid_check is not None
        # Slice to the first preparer rather than the first END IF: the
        # error-buffer bounds check is itself a nested IF in normal solver style.
        invalid_path = entry[invalid_check.end() : first_preparer]
        self.assertIn("ierror", invalid_path)
        self.assertIn("return", invalid_path)

    def test_off_plans_cpu_and_skips_lazy_cuda_init(self) -> None:
        plan = normalized(subroutine(self.utilities, "gpu_workload_plan_select"))
        off_clamp = plan.find("requested_mode == hfbtho_gpu_mode_off")
        owner_false = plan.find("gpu_owner = .false.", off_clamp)
        self.assertGreaterEqual(off_clamp, 0, "workload plan does not recognize off mode")
        self.assertGreater(owner_false, off_clamp, "off mode does not select the CPU frontier")

        base0 = normalized(subroutine(self.solver, "base0"))
        owner_branch = base0.find("if(workload_gpu_owner) then")
        cuda_init = base0.find("gpu_init(0_c_int)")
        planned_cpu = base0.find("gpu_runtime_policy_record_planned_cpu")
        self.assertGreaterEqual(owner_branch, 0)
        self.assertGreater(cuda_init, owner_branch, "gpu_init escaped the planned-GPU branch")
        self.assertGreater(planned_cpu, owner_branch, "planned CPU ownership is not recorded")

    def test_off_clamps_jx_device_owner_after_all_auto_routes(self) -> None:
        body = subroutine(self.multipole, "J_computeValue")
        clamp = assert_final_false_clamp(self, body, "j_device_rkak")
        device_dispatch = normalized(body).find(
            "if(j_device_rkak .and. gpu_runtime_policy_allows_gpu()) then"
        )
        self.assertGreater(device_dispatch, clamp)

    def test_init_failure_is_auto_fallback_but_required_mode_is_fatal(self) -> None:
        entry = normalized(subroutine(self.solver, "base0"))
        failure = re.search(
            r"if\s*\(\s*gpu_init_status\s*/=\s*1_c_int\s*\)\s*then"
            r"(?P<body>.*?)\s+else\s+",
            entry,
        )
        self.assertIsNotNone(failure, "gpu_init needs explicit failure and success branches")
        assert failure is not None
        body = failure.group("body")
        fallback_record = re.search(
            r"call\s+gpu_runtime_policy_record_backend\s*\(\s*\.false\.\s*,"
            r"\s*\.false\.\s*,\s*'[^']*(?:fail|unavailable)[^']*'\s*\)",
            body,
        )
        self.assertIsNotNone(fallback_record, "CUDA init failure must be reported as fallback")
        self.assertNotIn(
            "return",
            body,
            "auto mode must continue on the CPU after a recorded CUDA init failure",
        )

        success_tail = entry[failure.end() :]
        self.assertRegex(
            success_tail,
            r"call\s+gpu_runtime_policy_record_backend\s*\(\s*\.true\.\s*,\s*\.true\.",
            "a successful CUDA initialization must publish selected backend ownership",
        )
        final_validity = success_tail.find(".not. gpu_runtime_policy_is_valid()")
        required = success_tail.find("gpu_runtime_policy_requires_gpu()", final_validity)
        self.assertGreaterEqual(final_validity, 0, "backend result is never checked fail-closed")
        self.assertGreater(required, final_validity, "required mode is not distinguished from auto mode")
        required_tail = success_tail[required:]
        self.assertIn("ierror", required_tail)
        self.assertIn("return", required_tail)

    def test_declared_initial_woods_saxon_pack_is_not_a_heavy_fallback(self) -> None:
        body = normalized(subroutine(self.solver, "gamdel"))
        promoted = re.search(
            r"promoted_field_pack_envelope\s*=\s*(?P<guard>.*?)\s+"
            r"initial_small_d1s_ws_cpu_pack_hybrid\s*=",
            body,
        )
        self.assertIsNotNone(
            promoted,
            "gamdel must define the promoted D1S field-pack envelope before the hybrid",
        )
        assert promoted is not None
        promoted_guard = promoted.group("guard")
        assignment = re.search(
            r"initial_small_d1s_ws_cpu_pack_hybrid\s*=\s*(?P<guard>.*?)\s+"
            r"allow_gpu_skyrme_pack\s*=",
            body,
        )
        self.assertIsNotNone(
            assignment,
            "gamdel must explicitly classify its trajectory-sensitive iteration-zero CPU pack",
        )
        assert assignment is not None
        guard = assignment.group("guard")
        for contract in (
            "iiter == 0",
            "woodssaxon",
            "n00 <= 12",
            "promoted_field_pack_envelope",
            "pack_geometry_host_valid",
        ):
            with self.subTest(contract=contract):
                self.assertIn(contract, guard)
        self.assertIn("(.not. coulomb_gaussian) .and. (icou == 0)", guard)
        self.assertIn("coulomb_gaussian .and. (icou == -4)", guard)
        self.assertNotIn("icou == -5", guard)

        # The hybrid deliberately inherits the complete scientific boundary
        # from the promoted envelope.  Verify that factoring instead of
        # requiring duplicated predicates which can drift independently.
        for contract in (
            "finite_range",
            "trim(skyrme) == 'd1s'",
            "numbercons == 0",
            ".not. any(nkblo_ini /= 0)",
            ".not. switch_on_temperature",
            ".not. projection_like_runtime",
            ".not. pairing_regularization",
            "use_tmr_pairing == 0",
            ".not. wel_file_read_attempted",
        ):
            with self.subTest(contract=contract):
                self.assertIn(contract, promoted_guard)

        missing_storage = body.index(
            "if (.not. c_associated(d_vn_persist)) then", assignment.end()
        )
        missing = body[missing_storage:]
        hybrid = missing.index("if(initial_small_d1s_ws_cpu_pack_hybrid) then")
        heavy = missing.index("call gpu_runtime_policy_report_stage_fallback('field_pack_state'")
        branch = missing[hybrid:heavy]
        self.assertIn("call gpu_runtime_policy_report_hybrid_control(", branch)
        self.assertIn("'initial_woods_saxon_cpu_pack'", branch)
        self.assertIn("used_cpu_pack_fallback = .true.", branch)
        self.assertIn("goto 7779", branch)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback", branch)
        self.assertLess(hybrid, heavy)

    def test_density_runtime_latch_is_derived_from_effective_policy(self) -> None:
        entry = normalized(subroutine(self.solver, "HFBTHO_DFT_SOLVER"))
        assignments = list(
            re.finditer(
                r"densit_gpu_runtime_disabled\s*=\s*\.not\.\s*"
                r"gpu_runtime_policy_allows_gpu\(\)",
                entry,
            )
        )
        self.assertTrue(
            assignments,
            "densit_gpu_runtime_disabled must reflect the effective policy/backend result",
        )
        backend_records = list(re.finditer(r"call\s+gpu_runtime_policy_record_backend", entry))
        self.assertTrue(backend_records)
        self.assertGreater(
            assignments[-1].start(),
            backend_records[0].start(),
            "the density latch must be refreshed after backend selection can force auto fallback",
        )

    def test_runtime_auto_cpu_transition_is_one_way_and_ordered_after_stage_report(self) -> None:
        transition = normalized(
            subroutine(self.utilities, "gpu_runtime_policy_commit_auto_cpu_frontier")
        )
        for precondition in (
            "gpu_runtime_requested_mode /= hfbtho_gpu_mode_auto",
            "gpu_workload_plan_selected",
            "gpu_workload_plan_gpu_owner",
            "gpu_runtime_backend_selected",
        ):
            self.assertIn(precondition, transition)
        publish = transition.index("gpu_runtime_auto_cpu_fallback_committed = .true.")
        backend_event = transition.index(
            "call gpu_runtime_audit_stage_event('backend_selection'", publish
        )
        workload_event = transition.index(
            "call gpu_runtime_audit_stage_event('workload_owner_selection'", backend_event
        )
        self.assertLess(publish, backend_event)
        self.assertLess(backend_event, workload_event)
        self.assertIn("'runtime_fallback', .false.", transition[backend_event:workload_event])
        self.assertIn("'runtime_cpu', .false.", transition[workload_event:])

        reporter = normalized(
            subroutine(self.solver, "gpu_brin_record_transaction_failure")
        )
        stage_report = reporter.index("gpu_runtime_policy_report_stage_fallback('broyden'")
        owner_transition = reporter.index(
            "gpu_runtime_policy_commit_auto_cpu_frontier('broyden'"
        )
        self.assertLess(stage_report, owner_transition)
        self.assertIn("host_state_valid", reporter[stage_report:owner_transition])

    def test_start_rechecks_policy_between_recoverable_seed_transactions(self) -> None:
        start = normalized(subroutine(self.solver, "start"))
        ws_seed = start.index("call gpu_state_seed_ws_fields_from_gauss(")
        ws_report = start.index(
            "call gpu_runtime_policy_report_stage_fallback('local_field_seed'", ws_seed
        )
        ws_transition = start.index(
            "call gpu_runtime_policy_commit_auto_cpu_frontier('local_field_seed'",
            ws_report,
        )
        pack_guard = start.index(
            "if(gpu_runtime_policy_allows_gpu() .and. seed_pack_geometry_ho_on_device) then",
            ws_seed,
        )
        pack_report = start.index(
            "call gpu_runtime_policy_report_stage_fallback('pack_geometry'", pack_guard
        )
        transition = start.index(
            "call gpu_runtime_policy_commit_auto_cpu_frontier('pack_geometry'", pack_report
        )
        brin_guard = start.index("if(gpu_runtime_policy_allows_gpu()) then", transition)
        zero_seed = start.index("call gpu_brin_publish_zero_transaction(", brin_guard)
        self.assertLess(ws_seed, ws_report)
        self.assertLess(ws_report, ws_transition)
        self.assertLess(ws_transition, pack_guard)
        self.assertLess(pack_report, transition)
        self.assertLess(transition, brin_guard)
        self.assertLess(brin_guard, zero_seed)
        self.assertIn("pack_geometry_seed_host_valid", start[pack_guard:transition])
        self.assertIn(
            "densit_gpu_runtime_disabled = .true.",
            start[ws_transition:pack_guard],
        )

    def test_runtime_cpu_broyden_never_reuploads_mixed_host_state(self) -> None:
        gamdel = normalized(subroutine(self.solver, "gamdel"))
        publication = gamdel.index("'gamdel.brin_cpu_mix'")
        policy_guard = gamdel.rfind(
            "if(gpu_runtime_policy_allows_gpu()) then", 0, publication
        )
        self.assertGreaterEqual(policy_guard, 0)
        else_branch = gamdel.index("else", publication)
        block_end = gamdel.index("end if", else_branch)
        runtime_cpu = gamdel[else_branch:block_end]
        self.assertIn("call gpu_state_mark_brin_dirty()", runtime_cpu)
        self.assertIn("brin_seed_must_stop = .false.", runtime_cpu)
        self.assertNotIn("gpu_allocate_pinned_double", runtime_cpu)
        self.assertNotIn("gpu_brin_publish_host_transaction", runtime_cpu)

    def test_gogny_runtime_cpu_owner_continues_without_repeated_fallback(self) -> None:
        gogny = normalized(subroutine(self.gogny, "gamdel_gogny"))
        query = gogny.index(
            "gpu_workload_runtime_cpu_owner = gpu_workload_plan_runtime_cpu_is_selected()"
        )
        branch = gogny.index("else if(gpu_workload_runtime_cpu_owner) then", query)
        next_branch = gogny.index("else if", branch + len("else if"))
        runtime_owner = gogny[branch:next_branch]
        self.assertIn("use_gpu_gogny_path = .false.", runtime_owner)
        self.assertIn("'runtime_cpu', .false.", runtime_owner)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback", runtime_owner)
        self.assertNotIn("report_gogny_cpu_fallback", runtime_owner)

    def test_cuda_quarantine_callback_only_latches_physical_context(self) -> None:
        callback = normalized(
            subroutine(self.utilities, "hfbtho_gpu_runtime_context_quarantined_c")
        )
        self.assertIn("gpu_runtime_backend_context_quarantined = .true.", callback)
        for forbidden in (
            "gpu_runtime_effective_mode =",
            "gpu_runtime_backend_available =",
            "gpu_runtime_backend_selected =",
            "gpu_runtime_auto_cpu_fallback_committed =",
            "gpu_runtime_audit_stage_event",
        ):
            self.assertNotIn(forbidden, callback)

    def test_heavyweight_selectors_have_final_policy_clamps(self) -> None:
        hfbdiag = subroutine(self.solver, "hfbdiag")
        hfbdiag_text = normalized(hfbdiag)
        hfbdiag_clamp = assert_final_false_clamp(self, hfbdiag, "use_device_hfb_build")
        first_hfb_use = re.search(
            r"if\s*\(\s*use_device_hfb_build\b", hfbdiag_text[hfbdiag_clamp:]
        )
        self.assertIsNotNone(first_hfb_use)

        gogny = subroutine(self.gogny, "gamdel_gogny")
        gogny_text = normalized(gogny)
        gogny_clamp = assert_final_false_clamp(self, gogny, "use_gpu_gogny_path")
        first_gogny_use = re.search(
            r"if\s*\(\s*use_gpu_gogny_path\b", gogny_text[gogny_clamp:]
        )
        self.assertIsNotNone(first_gogny_use)

        gamdel = subroutine(self.solver, "gamdel")
        gamdel_text = normalized(gamdel)
        broyden_clamp = assert_final_false_clamp(
            self, gamdel, "allow_gogny_gpu_broyden", after_last_true=False
        )
        broyden_use = re.search(
            r"if\s*\(\s*finite_range\s*\.and\.\s*allow_gogny_gpu_broyden\s*\)",
            gamdel_text[broyden_clamp:],
        )
        self.assertIsNotNone(
            broyden_use,
            "Broyden policy clamp must precede the authoritative GPU branch",
        )

    def test_early_allocations_and_start_seeds_are_policy_dominated(self) -> None:
        allocation_contracts = {
            "thoalloc": ("gpu_allocate_matrices",),
            "realloc": ("gpu_allocate_matrices",),
            "base": ("gpu_allocate_matrices",),
            "hfbdiag": ("gpu_solver_init",),
        }
        for routine, calls in allocation_contracts.items():
            with self.subTest(routine=routine):
                body = subroutine(self.solver, routine)
                failures = unguarded_calls(body, calls)
                self.assertEqual(
                    failures,
                    [],
                    f"{routine} has device allocation/init calls outside the runtime policy",
                )

        start = subroutine(self.solver, "start")
        failures = unguarded_calls(
            start,
            (
                "gpu_state_seed_pack_geometry_ho_from_nodes",
                "gpu_state_seed_ws_fields_from_gauss",
                "gpu_zero_matrix",
            ),
        )
        self.assertEqual(
            failures,
            [],
            "start() device seeds must be directly dominated by the runtime policy",
        )

    def test_iteration_cuda_error_probes_are_policy_dominated(self) -> None:
        body = subroutine(self.solver, "iter")
        self.assertEqual(normalized(body).count("call gpu_debug_last_error"), 5)
        self.assertEqual(
            unguarded_calls(body, ("gpu_debug_last_error",)),
            [],
            "iter() must not probe CUDA after a published CPU frontier or quarantine",
        )

    def test_gpu_state_entry_points_retain_defensive_policy_guards(self) -> None:
        guarded_routines = (
            "gpu_state_ensure_capacity",
            "gpu_state_ensure_qp_capacity",
            "gpu_state_ensure_qp_thermal_stage_capacity",
            "gpu_state_ensure_qp_active_tuple_capacity",
            "gpu_state_ensure_qp_lambda_history_capacity",
            "gpu_state_sync_field_arrays",
            "gpu_state_sync_field_scalars",
            "gpu_state_ensure_pack_geometry",
            "gpu_state_seed_pack_geometry_ho_from_basis",
            "gpu_state_seed_pack_geometry_ho_from_nodes",
            "gpu_state_sync_wdcori",
            "gpu_state_seed_wdcori_from_gauss",
            "gpu_state_sync_mesh_arrays",
            "gpu_state_seed_mesh_arrays_from_gauss",
            "gpu_state_seed_ws_fields_from_gauss",
        )
        for routine in guarded_routines:
            with self.subTest(routine=routine):
                body = normalized(subroutine(self.state, routine))
                guard = body.find("if (.not. gpu_runtime_policy_allows_gpu())")
                if guard < 0:
                    guard = body.find("if(.not. gpu_runtime_policy_allows_gpu())")
                self.assertGreaterEqual(guard, 0, f"{routine} lost its defensive mode-off guard")
                device_operations = [
                    position
                    for token in (
                        "call gpu_allocate_",
                        "call gpu_copy_",
                        "call gpu_seed_",
                        "call gpu_state_ensure_",
                    )
                    if (position := body.find(token)) >= 0
                ]
                if device_operations:
                    self.assertLess(
                        guard,
                        min(device_operations),
                        f"{routine} performs device work before checking HFBTHO_GPU_MODE",
                    )

    def test_compute_densit_gpu_checks_policy_before_transaction_or_device_work(self) -> None:
        body = normalized(subroutine(self.densit, "compute_densit_gpu"))
        guard = body.find("if(.not. gpu_runtime_policy_allows_gpu()) return")
        begin = body.find("call gpu_state_begin_density_publication")
        first_device_setup = body.find("call gpu_state_ensure_capacity")
        self.assertGreaterEqual(guard, 0)
        self.assertGreater(begin, guard)
        self.assertGreater(first_device_setup, begin)
        self.assertNotIn("gpu_state_mark_density_ready", body)


if __name__ == "__main__":
    unittest.main()
