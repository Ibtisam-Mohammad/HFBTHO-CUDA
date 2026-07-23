#!/usr/bin/env python3
"""Static contracts for the promoted Gogny field audit transaction."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "code" / "src" / "hfbtho_gogny.f90").read_text(
    encoding="utf-8", errors="strict"
)
UTILITIES = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text(
    encoding="utf-8", errors="strict"
)
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)
GAMDEL = SOURCE.split(
    "Subroutine gamdel_gogny(success, force_cpu_diagnostic)", 1
)[1].split(
    "End Subroutine gamdel_gogny", 1
)[0]
LOWER = GAMDEL.lower()
FAILURE_HELPER = SOURCE.split(
    "Subroutine report_gogny_field_failure_if_selected", 1
)[1].split("End Subroutine report_gogny_field_failure_if_selected", 1)[0].lower()
TRANSFER_HELPER = SOURCE.split(
    "Subroutine report_gogny_field_transfer_failure_if_selected", 1
)[1].split("End Subroutine report_gogny_field_transfer_failure_if_selected", 1)[0].lower()
HOST_CURRENT_HELPER = SOURCE.split(
    "Subroutine ensure_gogny_host_rkak_current", 1
)[1].split("End Subroutine ensure_gogny_host_rkak_current", 1)[0].lower()
CPU_FALLBACK_HELPER = SOURCE.split(
    "Subroutine report_gogny_cpu_fallback", 1
)[1].split("End Subroutine report_gogny_cpu_fallback", 1)[0].lower()
SHADOW_FAILURE_HELPER = SOURCE.split(
    "Subroutine report_gogny_shadow_failure", 1
)[1].split("End Subroutine report_gogny_shadow_failure", 1)[0].lower()


def call_containing(routine: str, marker: str) -> str:
    """Return the complete Fortran CALL containing marker."""

    pattern = re.compile(rf"\bcall\s+{re.escape(routine)}\s*\(", re.IGNORECASE)
    for match in pattern.finditer(GAMDEL):
        depth = 0
        quote: str | None = None
        index = match.end() - 1
        while index < len(GAMDEL):
            char = GAMDEL[index]
            if quote is not None:
                if char == quote:
                    if index + 1 < len(GAMDEL) and GAMDEL[index + 1] == quote:
                        index += 1
                    else:
                        quote = None
            elif char in ("'", '"'):
                quote = char
            elif char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth == 0:
                    call = GAMDEL[match.start() : index + 1]
                    if marker.lower() in call.lower():
                        return call.lower()
                    break
            index += 1
    raise AssertionError(f"missing {routine} call containing {marker!r}")


class GognyRuntimeAuditTests(unittest.TestCase):
    failure_reasons = (
        "finite_range_field_tuple_allocation_failed",
        "resident_rkak_tuple_unavailable",
        "finite_range_constants_transaction_failed",
        "finite_range_force_cache_prepare_failed",
        "finite_range_rkak_publication_failed",
        "finite_range_zrho_workspace_failed",
        "field_transaction_begin_rejected",
        "finite_range_zero_failed",
        "finite_range_phase2_termorder_owner_rejected",
        "finite_range_phase2_zero_direct_owner_rejected",
        "finite_range_kernel_launch_failed",
        "finite_range_debug_d2h_failed",
        "finite_range_brout_allocation_failed",
        "finite_range_brout_h2d_failed",
        "finite_range_read_wel_diagnostic_d2h_failed",
        "finite_range_block_diagnostic_d2h_failed",
        "finite_range_brout_pack_failed",
        "finite_range_shadow_diagnostic_d2h_failed",
        "finite_range_field_async_completion_failed",
        "field_transaction_commit_rejected",
        "field_publication_post_commit_validation_failed",
        "finite_range_transaction_unwound_without_commit",
    )

    def test_stable_audit_and_policy_apis_are_imported(self) -> None:
        self.assertIn("gpu_runtime_audit_stage_event", LOWER)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", LOWER)

    def test_promoted_envelope_is_explicit_and_not_broadened(self) -> None:
        envelope = LOWER.rsplit(
            "gogny_promoted_unconstrained_envelope =", 1
        )[1].split("gogny_promoted_production_envelope =", 1)[0]
        for guard in (
            "finite_range",
            "trim(skyrme) == 'd1s'",
            "numbercons == 0",
            ".not. neck_constraints",
            ".not. read_wel_case",
            ".not. any(nkblo_ini /= 0)",
            ".not. switch_on_temperature",
            ".not. pairing_regularization",
            "use_tmr_pairing == 0",
            ".not. do_fitt",
            "ilst == 0",
            "iproj_ini == 0",
            "pnp_is_on <= 0",
            "amp_is_on <= 0",
            ".not. collective_inertia",
            ".not. fission_fragments",
            "kindhfb >= 0",
            "debug_solver < 2",
        ):
            with self.subTest(guard=guard):
                self.assertIn(guard, envelope)
        allowed_icou = {
            int(value) for value in re.findall(r"\bicou\s*==\s*(-?\d+)", envelope)
        }
        self.assertEqual(allowed_icou, {-5, -4, 0, 1, 2})
        for forbidden in (-3, -2, -1):
            self.assertNotRegex(envelope, rf"\bicou\s*==\s*{forbidden}\b")
        production = LOWER.rsplit(
            "gogny_promoted_production_envelope =", 1
        )[1].split("! every invocation has", 1)[0]
        self.assertIn("constrained_gpu_default_ok .or.", production)
        self.assertIn("gogny_promoted_unconstrained_envelope", production)
        self.assertIn(
            "if(gogny_gpu_env_opt_out) use_gpu_gogny_path = .false.", production
        )
        self.assertIn(
            "if(gogny_constrained_env_opt_out .and. numbercons > 0) "
            "use_gpu_gogny_path = .false.",
            production,
        )

    def test_selector_distinguishes_off_fallback_validation_and_production(self) -> None:
        selector = LOWER.split("! every invocation has", 1)[1].split(
            "debug_gogny_sums =", 1
        )[0]
        self.assertNotIn("merge(", selector)
        self.assertNotIn("-1_i8", selector)
        self.assertIn("gpu_mode_explicitly_off", selector)
        self.assertIn("gpu_workload_cpu_owner_planned", selector)
        disabled = call_containing("gpu_runtime_audit_stage_event", "gpu_mode_off")
        self.assertIn("gogny_field_attempt_generation", disabled)
        self.assertIn("'host'", disabled)
        self.assertIn("'disabled', .false.", disabled)
        planned = call_containing(
            "gpu_runtime_audit_stage_event", "workload_planned_cpu_frontier"
        )
        self.assertIn("gogny_field_attempt_generation", planned)
        self.assertIn("'host'", planned)
        self.assertIn("'planned_cpu', .false.", planned)
        self.assertNotIn("report_gogny_cpu_fallback", planned)
        shadow = call_containing("report_gogny_cpu_fallback", "diagnostic_shadow_cpu_owner")
        self.assertIn("gogny_field_attempt_generation", shadow)
        self.assertIn("rk, ak", shadow)
        self.assertNotIn(".true.", shadow)
        self.assertIn("outside_promoted_production_envelope", selector)
        outside_cpu = call_containing(
            "report_gogny_cpu_fallback", "outside_promoted_production_envelope"
        )
        self.assertIn("gogny_field_attempt_generation", outside_cpu)
        self.assertIn("rk, ak", outside_cpu)
        self.assertNotIn(".true.", outside_cpu)
        self.assertIn("gogny_field_validation_selected = .true.", selector)
        self.assertIn(
            "if(use_gpu_gogny_path .and. gogny_field_validation_requested) then",
            selector,
        )
        validation = call_containing(
            "gpu_runtime_audit_stage_event", "explicit_validation_device_path"
        )
        self.assertIn("gogny_field_attempt_generation", validation)
        self.assertIn("'device_validation_candidate'", validation)
        self.assertIn("phase_name='validation_selection'", validation)
        required_validation = call_containing(
            "gpu_runtime_policy_report_stage_fallback",
            "validation_only_device_path_not_promoted",
        )
        self.assertIn("gogny_field_attempt_generation", required_validation)
        self.assertIn("gpu_runtime_policy_requires_gpu()", selector)
        self.assertIn("gogny_field_production_selected = .true.", selector)
        selected = call_containing(
            "gpu_runtime_audit_stage_event", "device_candidate"
        )
        self.assertIn("gogny_field_attempt_generation", selected)
        self.assertIn("'device_candidate'", selected)
        self.assertIn("'selected'", selected)
        self.assertIn("phase_name='producer_selection'", selected)
        self.assertNotIn(".true.,", selected)
        unavailable = call_containing(
            "report_gogny_cpu_fallback", "promoted_field_selected_path_unavailable"
        )
        self.assertIn("gogny_field_attempt_generation", unavailable)
        self.assertIn("rk, ak", unavailable)
        self.assertNotIn(".true.", unavailable)
        self.assertIn("if(gogny_field_fallback_must_stop) return", selector)

    def test_outside_envelope_device_work_requires_explicit_validation(self) -> None:
        request = LOWER.rsplit("gogny_field_validation_requested =", 1)[1].split(
            "! the production finite-range gpu path", 1
        )[0]
        for flag in (
            "read_wel_device_field_enabled",
            "hfb106_force_family_device_field_source_default_gogny",
            "hfb106_d1_device_field_requested",
            "hfb106_d1p_device_field_requested",
            "hfb106_d1n_device_field_requested",
        ):
            with self.subTest(flag=flag):
                self.assertIn(flag, request)
        self.assertNotIn("gogny_gpu_shadow", request)
        self.assertNotIn("gogny_gpu_env", request)
        selector = LOWER.split("! every invocation has", 1)[1].split(
            "debug_gogny_sums =", 1
        )[0]
        outside = selector.split(
            "else if(.not. gogny_promoted_production_envelope) then", 1
        )[1].split("else if(use_gpu_gogny_path) then", 1)[0]
        self.assertIn(
            "if(use_gpu_gogny_path .and. gogny_field_validation_requested) then",
            outside,
        )
        self.assertIn("use_gpu_gogny_path = .false.", outside)
        self.assertIn("outside_promoted_production_envelope", outside)

    def test_promoted_explicit_opt_outs_are_policy_checked_once(self) -> None:
        selector = LOWER.split("! every invocation has", 1)[1].split(
            "debug_gogny_sums =", 1
        )[0]
        self.assertLess(
            selector.index("gogny_gpu_env_opt_out"),
            selector.index("gogny_constrained_env_opt_out"),
        )
        for reason in (
            "gogny_gpu_explicitly_disabled",
            "constrained_gogny_gpu_explicitly_disabled",
        ):
            with self.subTest(reason=reason):
                call = call_containing("report_gogny_cpu_fallback", reason)
                self.assertIn("gogny_field_attempt_generation", call)
                self.assertIn("rk, ak", call)
                self.assertNotIn(".true.", call)
                self.assertEqual(LOWER.count(f"'{reason}'"), 1)
        self.assertGreaterEqual(
            selector.count("if(gogny_field_fallback_must_stop) return"), 6
        )

    def test_attempt_identity_is_unique_and_precedes_selection(self) -> None:
        counter = LOWER.index(
            "gogny_field_audit_attempt_counter = "
            "gogny_field_audit_attempt_counter + 1_i8"
        )
        captured = LOWER.index(
            "gogny_field_attempt_generation = gogny_field_audit_attempt_counter",
            counter,
        )
        selection = LOWER.index("'promoted_production_envelope'", captured)
        self.assertLess(counter, captured)
        self.assertLess(captured, selection)
        self.assertIn("!$omp critical(hfbtho_gogny_field_audit_attempt_lock)", LOWER)
        selector = LOWER.split("! every invocation has", 1)[1].split(
            "debug_gogny_sums =", 1
        )[0]
        for match in re.finditer(
            r"call\s+gpu_runtime_policy_report_stage_fallback\s*\(", selector
        ):
            tail = selector[match.start() : selector.find(")", match.start()) + 1]
            self.assertIn("gogny_field_attempt_generation", tail)
        for match in re.finditer(r"call\s+report_gogny_cpu_fallback\s*\(", selector):
            tail = selector[match.start() : selector.find(")", match.start()) + 1]
            self.assertIn("gogny_field_attempt_generation", tail)

    def test_every_selected_failure_has_one_guarded_audit_reason(self) -> None:
        self.assertIn("if(.not. selected) return", FAILURE_HELPER)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", FAILURE_HELPER)
        self.assertIn("if(production_selected) then", FAILURE_HELPER)
        self.assertIn("'no_valid_owner', 0_i8, .false.", FAILURE_HELPER)
        self.assertIn("phase_name='validation_terminal'", FAILURE_HELPER)
        self.assertIn("if(.not. selected) return", TRANSFER_HELPER)
        self.assertIn("gpu_runtime_audit_stage_event", TRANSFER_HELPER)
        for reason in self.failure_reasons:
            with self.subTest(reason=reason):
                marker = f"'{reason}'"
                # Ordinary device faults have one selected-device report and
                # one shadow-terminal routing assignment.  Explicit unsafe
                # owner rejections remain immediate fail-closed diagnostics.
                self.assertIn(LOWER.count(marker), (1, 2))
                routine = (
                    "report_gogny_field_transfer_failure_if_selected"
                    if "d2h" in reason or "brout_h2d" in reason
                    else "report_gogny_field_failure_if_selected"
                )
                if reason == "finite_range_kernel_launch_failed":
                    self.assertIn(
                        "hfb1033_rejection_reason = " + marker, LOWER
                    )
                    call = call_containing(routine, "hfb1033_rejection_reason")
                else:
                    call = call_containing(routine, reason)
                self.assertIn("gogny_field_device_audit_selected", call)
                self.assertIn("gogny_field_production_selected", call)
                self.assertIn("gogny_field_attempt_generation", call)

                if LOWER.count(marker) == 2:
                    assignment = "gogny_shadow_failure_reason = " + marker
                    dynamic_assignment = (
                        "hfb1033_rejection_reason = "
                        + marker
                        + "\n"
                    )
                    self.assertTrue(
                        assignment in LOWER
                        or (
                            dynamic_assignment in LOWER
                            and "gogny_shadow_failure_reason = "
                            "trim(hfb1033_rejection_reason)" in LOWER
                        ),
                        reason,
                    )

    def test_missing_selected_rkak_has_no_host_fallback_claim(self) -> None:
        missing = LOWER.split(
            "if ((.not. c_associated(main_state%d_rk)) .or. "
            "(.not. c_associated(main_state%d_ak))) then",
            1,
        )[1].split("if(hfb1033_owner_active .and.", 1)[0]
        self.assertIn("resident_rkak_tuple_unavailable", missing)
        self.assertIn("gogny_field_device_audit_selected", missing)
        self.assertIn("if(gogny_field_device_audit_selected) return", missing)
        self.assertIn("gogny_shadow_failure_pending = .true.", missing)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback", missing)
        self.assertNotIn("'host'", missing)

    def test_cpu_fallback_requires_exact_host_authority_or_checked_recovery(self) -> None:
        for token_check in (
            "gpu_state_rkak_host_authority_matches",
            "gpu_state_rkak_is_ready()",
            "gpu_state_rkak_generation()",
            "gpu_state_rkak_lineage()",
            "gpu_state_rkak_iteration()",
            "gpu_state_rkak_stage()",
            "gpu_state_rkak_rows()",
            "gpu_state_rkak_cols()",
            "gpu_state_recover_rkak_host_mirror",
            "gpu_state_rkak_host_mirror_matches",
        ):
            with self.subTest(token_check=token_check):
                self.assertIn(token_check, HOST_CURRENT_HELPER)
        self.assertIn("device_iteration /= expected_iteration", HOST_CURRENT_HELPER)
        self.assertIn("do candidate_stage = 0_ipr, 2_ipr", HOST_CURRENT_HELPER)
        self.assertIn("device_stage < 0_ipr .or. device_stage > 2_ipr", HOST_CURRENT_HELPER)
        self.assertIn("device_rows /= rows", HOST_CURRENT_HELPER)
        self.assertIn("device_cols /= cols", HOST_CURRENT_HELPER)
        self.assertIn("generation /= snapshot_generation", HOST_CURRENT_HELPER)
        self.assertIn("lineage_epoch /= snapshot_lineage", HOST_CURRENT_HELPER)
        self.assertIn("failure_reason = 'rkak_recovery_postcondition_failed'", HOST_CURRENT_HELPER)

        self.assertIn(".not. gpu_runtime_policy_requires_gpu()", CPU_FALLBACK_HELPER)
        self.assertIn("call ensure_gogny_host_rkak_current", CPU_FALLBACK_HELPER)
        self.assertIn("if(host_valid) then", CPU_FALLBACK_HELPER)
        self.assertIn("owner = 'host'", CPU_FALLBACK_HELPER)
        self.assertIn("owner = 'no_valid_owner'", CPU_FALLBACK_HELPER)
        self.assertIn("host_valid", CPU_FALLBACK_HELPER)
        self.assertIn("gpu_runtime_policy_report_stage_fallback", CPU_FALLBACK_HELPER)
        self.assertNotIn("0_i8, .true.", CPU_FALLBACK_HELPER)
        self.assertIn("phase_name='fallback_source_recovery'", CPU_FALLBACK_HELPER)
        self.assertIn("direction_name='d2h'", CPU_FALLBACK_HELPER)

    def test_shadow_failures_have_one_truthful_terminal_boundary(self) -> None:
        self.assertIn("call ensure_gogny_host_rkak_current", SHADOW_FAILURE_HELPER)
        self.assertIn("if(host_valid) then", SHADOW_FAILURE_HELPER)
        self.assertIn("'host', 0_i8, 'fallback', .true.", SHADOW_FAILURE_HELPER)
        self.assertIn("'no_valid_owner', 0_i8, 'error'", SHADOW_FAILURE_HELPER)
        self.assertIn("terminal_phase = 'shadow_terminal'", SHADOW_FAILURE_HELPER)
        self.assertIn(
            "phase_name=trim(terminal_phase)", SHADOW_FAILURE_HELPER
        )
        self.assertIn("cpu_continue = .true.", SHADOW_FAILURE_HELPER)
        self.assertIn("cpu_continue = .false.", SHADOW_FAILURE_HELPER)
        self.assertIn("present(force_failure)", SHADOW_FAILURE_HELPER)
        self.assertIn("host_valid .and. (.not. failure_required)", SHADOW_FAILURE_HELPER)
        self.assertIn("'host', 0_i8, 'error', .false.", SHADOW_FAILURE_HELPER)
        self.assertIn("phase_name='shadow_source_recovery'", SHADOW_FAILURE_HELPER)
        self.assertIn("direction_name='d2h'", SHADOW_FAILURE_HELPER)
        owner_pointer = call_containing(
            "report_gogny_shadow_failure",
            "finite_range_explicit_owner_pointer_rejected",
        )
        self.assertIn("force_failure=.true.", owner_pointer)
        for owner_reason in (
            "finite_range_phase2_termorder_owner_rejected",
            "finite_range_phase2_zero_direct_owner_rejected",
        ):
            owner_branch = LOWER.split(
                f"gogny_shadow_failure_reason = '{owner_reason}'", 1
            )[1][:500]
            self.assertIn("report_gogny_shadow_failure", owner_branch)
            self.assertIn("force_failure=.true.", owner_branch)

        terminal = LOWER.split("8998 continue", 1)[1].split("#endif", 1)[0]
        self.assertIn("report_gogny_shadow_failure", terminal)
        self.assertIn("if(.not. gogny_shadow_cpu_continue) return", terminal)
        self.assertIn("gogny_gpu_shadow = .false.", terminal)
        self.assertIn("use_gpu_gogny_path = .false.", terminal)

    def test_transaction_failures_use_attempt_generation_and_revoke_state_token(self) -> None:
        post_begin = (
            "finite_range_zero_failed",
            "finite_range_phase2_termorder_owner_rejected",
            "finite_range_phase2_zero_direct_owner_rejected",
            "finite_range_kernel_launch_failed",
            "finite_range_debug_d2h_failed",
            "finite_range_brout_allocation_failed",
            "finite_range_brout_h2d_failed",
            "finite_range_read_wel_diagnostic_d2h_failed",
            "finite_range_block_diagnostic_d2h_failed",
            "finite_range_brout_pack_failed",
            "finite_range_shadow_diagnostic_d2h_failed",
            "finite_range_field_async_completion_failed",
            "field_transaction_commit_rejected",
            "field_publication_post_commit_validation_failed",
            "finite_range_transaction_unwound_without_commit",
        )
        for reason in post_begin:
            with self.subTest(reason=reason):
                routine = (
                    "report_gogny_field_transfer_failure_if_selected"
                    if "d2h" in reason or "brout_h2d" in reason
                    else "report_gogny_field_failure_if_selected"
                )
                call = call_containing(
                    routine,
                    "hfb1033_rejection_reason"
                    if reason == "finite_range_kernel_launch_failed"
                    else reason,
                )
                self.assertIn("gogny_field_attempt_generation", call)
                self.assertNotIn("gogny_field_generation", call)

        zero_failure = LOWER.split("if(gogny_zero_status /= 1_c_int) then", 1)[1].split(
            "if(gpu_stage_trace_enabled)", 1
        )[0]
        self.assertIn("gpu_state_abort_gogny_field_publication", zero_failure)
        self.assertIn("gogny_field_transaction_active = .false.", zero_failure)
        post_commit = LOWER.split(
            "if(.not. gogny_fields_device_authoritative) then", 1
        )[1].split("end if", 2)[0]
        self.assertIn("gpu_state_mark_gogny_fields_dirty()", post_commit)

    def test_attempt_to_state_generation_mapping_is_explicit(self) -> None:
        begin = LOWER.index("call gpu_state_begin_gogny_field_publication")
        mapped = LOWER.index("'state_generation='", begin)
        event = LOWER.index("phase_name='producer_transaction'", mapped)
        zero = LOWER.index("gpu_zero_gogny_fields_checked", event)
        self.assertLess(begin, mapped)
        self.assertLess(mapped, event)
        self.assertLess(event, zero)
        mapping_call = call_containing(
            "gpu_runtime_audit_stage_event", "gogny_field_audit_mapping_reason"
        )
        self.assertIn("gogny_field_attempt_generation", mapping_call)
        self.assertNotIn("gogny_field_generation", mapping_call)
        self.assertIn(
            "gpu_state_abort_gogny_field_publication(gogny_field_generation, "
            "gogny_field_lineage)",
            LOWER,
        )

    def test_transfer_failures_carry_phase_and_direction_without_duplicates(self) -> None:
        for reason, direction in (
            ("finite_range_debug_d2h_failed", "d2h"),
            ("finite_range_brout_h2d_failed", "h2d"),
            ("finite_range_read_wel_diagnostic_d2h_failed", "d2h"),
            ("finite_range_block_diagnostic_d2h_failed", "d2h"),
            ("finite_range_shadow_diagnostic_d2h_failed", "d2h"),
        ):
            with self.subTest(reason=reason):
                call = call_containing(
                    "report_gogny_field_transfer_failure_if_selected", reason
                )
                self.assertIn(f"'{direction}'", call)
        self.assertIn("phase_name=phase_name", TRANSFER_HELPER)
        self.assertIn("direction_name=direction_name", TRANSFER_HELPER)
        self.assertIn("'error', production_selected", TRANSFER_HELPER)

    def test_commit_event_follows_token_commit_and_current_validation(self) -> None:
        commit = LOWER.index("call gpu_state_commit_gogny_field_publication")
        current = LOWER.index(
            "gpu_state_gogny_field_publication_is_current()", commit
        )
        event = LOWER.index("'field_transaction_committed'", current)
        self.assertLess(commit, current)
        self.assertLess(current, event)
        committed = call_containing(
            "gpu_runtime_audit_stage_event", "field_transaction_committed"
        )
        self.assertIn("gogny_field_attempt_generation", committed)
        self.assertNotIn("gogny_field_generation", committed)
        self.assertIn("'device'", committed)
        self.assertIn("'committed', .false.", committed)
        self.assertIn("phase_name='producer_commit'", committed)
        validation = call_containing(
            "gpu_runtime_audit_stage_event", "validation_field_transaction_committed"
        )
        self.assertIn("gogny_field_attempt_generation", validation)
        self.assertIn("'device_validation'", validation)
        self.assertIn("phase_name='validation_commit'", validation)

    def test_force_family_paths_are_validation_only(self) -> None:
        self.assertIn(
            "hfb106_force_family_device_field_source_default_gogny = "
            "hfb755_force_family_chain_source_default_gogny",
            GAMDEL,
        )
        self.assertIn("hfb755_force_family_chain_source_default_gogny", LOWER)
        self.assertIn("[hfb755_force_family_device_field]", LOWER)
        envelope = LOWER.rsplit(
            "gogny_promoted_unconstrained_envelope =", 1
        )[1].split("gogny_promoted_production_envelope =", 1)[0]
        for force in ("d1'", "d1p'", "d1n'"):
            self.assertNotIn(force, envelope)
        self.assertIn("trim(skyrme) == 'd1s'", envelope)

    def test_ownership_logicals_use_shared_exact_fail_closed_parser(self) -> None:
        helper = UTILITIES.split(
            "Subroutine load_gpu_owner_logical_env", 1
        )[1].split("End Subroutine load_gpu_owner_logical_env", 1)[0].lower()
        self.assertIn("apply_logical_env_value", helper)
        self.assertIn("if(.not. parsed_valid) then", helper)
        self.assertIn("error stop", helper)
        self.assertNotIn("subroutine load_gogny_owner_logical_env", SOURCE.lower())
        for name in (
            "HFBTHO_GOGNY_GPU",
            "HFBTHO_GOGNY_GPU_CONSTRAINED",
            "HFBTHO_GOGNY_GPU_SHADOW",
            "HFBTHO_GOGNY_READ_WEL_SHADOW",
            "HFBTHO_GOGNY_READ_WEL_DEVICE_FIELD",
            "HFBTHO_BLOCK_HFBDIAG_WEL_GAMDEL_TRACE",
            "HFBTHO_HFB106_D1_DEVICE_FIELD",
            "HFBTHO_HFB106_D1P_DEVICE_FIELD",
            "HFBTHO_HFB106_D1N_DEVICE_FIELD",
        ):
            with self.subTest(name=name):
                call = call_containing("load_gpu_owner_logical_env", name)
                self.assertIn(name.lower(), call)
        for name in (
            "HFBTHO_GOGNY_GPU",
            "HFBTHO_GOGNY_GPU_SHADOW",
            "HFBTHO_HFB106_D1_DEVICE_FIELD",
            "HFBTHO_HFB106_D1P_DEVICE_FIELD",
            "HFBTHO_HFB106_D1N_DEVICE_FIELD",
        ):
            with self.subTest(shared_solver_consumer=name):
                self.assertRegex(
                    SOLVER,
                    rf"Call\s+load_gpu_owner_logical_env\('{name}'",
                )
        for name in (
            "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER",
            "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER",
        ):
            with self.subTest(name=name):
                position = GAMDEL.index(name)
                exact_parse = GAMDEL[position : position + 850].lower()
                self.assertIn("apply_logical_env_value", exact_parse)
                self.assertIn("error stop", exact_parse)


if __name__ == "__main__":
    unittest.main()
