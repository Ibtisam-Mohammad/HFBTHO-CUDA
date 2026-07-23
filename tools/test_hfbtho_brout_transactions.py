#!/usr/bin/env python3
"""Focused source contracts for transactional resident ``d_brout`` authority."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"


def source(name: str) -> str:
    return (SRC / name).read_text(encoding="utf-8", errors="strict")


def routine(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*(?:subroutine|logical\s+function|integer(?:\([^)]*\))?\s+function)\s+"
        rf"{re.escape(name)}\b.*?^\s*end\s+(?:subroutine|function)\s+{re.escape(name)}\b",
        text,
    )
    if match is None:
        raise AssertionError(f"missing routine {name}")
    return match.group(0)


def assignment_section(text: str, variable: str) -> str:
    """Return the substantive continued assignment, excluding initializers."""

    matches = list(re.finditer(
        rf"(?ims)^\s*{re.escape(variable)}\s*=.*?(?=^\s*[a-z][a-z0-9_]*\s*=|"
        rf"^\s*(?:if|call|do|end|block|goto|#)|\Z)",
        text,
    ))
    if not matches:
        raise AssertionError(f"missing assignment to {variable}")
    return max((match.group(0) for match in matches), key=len)


def required_index(text: str, needle: str) -> int:
    try:
        return text.index(needle)
    except ValueError as exc:
        raise AssertionError(f"missing source contract: {needle}") from exc


def required_regex(text: str, pattern: str, message: str) -> re.Match[str]:
    match = re.search(pattern, text)
    if match is None:
        raise AssertionError(message)
    return match


class BroutTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.state = source("hfbtho_gpu_state.f90")
        cls.solver = source("hfbtho_solver.f90")

    def test_state_has_independent_generation_lineage_shape_and_owner(self) -> None:
        declarations = (
            "brout_generation_counter",
            "brout_generation_inflight",
            "brout_generation_published",
            "brout_lineage_epoch",
            "brout_inflight_lineage_epoch",
            "brout_published_lineage_epoch",
            "brout_inflight_extent",
            "brout_published_extent",
            "brout_inflight_capacity",
            "brout_published_capacity",
            "brout_inflight_iteration",
            "brout_published_iteration",
            "brout_inflight_ptr",
            "brout_published_ptr",
        )
        missing = [name for name in declarations if name not in self.state]
        self.assertFalse(
            missing,
            f"missing independent d_brout state declarations: {', '.join(missing)}",
        )

        self.assertNotRegex(
            self.state,
            r"(?im)^\s*logical[^\n]*::[^\n]*\bbrout_(?:ready|authoritative)\b",
        )

    def test_begin_revokes_old_authority_before_any_device_mutation(self) -> None:
        body = routine(self.state, "gpu_state_begin_brout_publication").lower()
        clear = required_index(body, "call gpu_state_clear_brout_publication()")
        issue = required_index(
            body,
            "brout_generation_counter = brout_generation_counter + 1_i8"
        )
        self.assertLess(clear, issue)
        self.assertIn("brout_generation_counter == huge(brout_generation_counter)", body)
        for rejection in (
            "vector_extent <= 0_c_int",
            "storage_capacity < vector_extent",
            ".not. c_associated(d_brout)",
        ):
            self.assertIn(rejection, body)
            self.assertLess(body.index(rejection), issue)
        for capture in (
            "brout_inflight_lineage_epoch = brout_lineage_epoch",
            "brout_inflight_extent = vector_extent",
            "brout_inflight_capacity = storage_capacity",
            "brout_inflight_iteration = producing_iteration",
            "brout_inflight_ptr = d_brout",
        ):
            self.assertIn(capture, body)
        self.assertLess(issue, body.index("success = .true."))

    def test_commit_abort_and_acquire_use_the_exact_transaction_token(self) -> None:
        commit = routine(self.state, "gpu_state_commit_brout_publication").lower()
        publication = required_index(commit, "brout_generation_published = generation")
        for check in (
            "generation /= brout_generation_inflight",
            "lineage_epoch /= brout_lineage_epoch",
            "lineage_epoch /= brout_inflight_lineage_epoch",
            "vector_extent /= brout_inflight_extent",
            "storage_capacity /= brout_inflight_capacity",
            "producing_iteration /= brout_inflight_iteration",
            ".not. c_associated(d_brout, brout_inflight_ptr)",
        ):
            self.assertIn(check, commit)
            self.assertLess(commit.index(check), publication)
        for capture in (
            "brout_published_lineage_epoch = lineage_epoch",
            "brout_published_extent = vector_extent",
            "brout_published_capacity = storage_capacity",
            "brout_published_iteration = producing_iteration",
            "brout_published_ptr = d_brout",
        ):
            self.assertIn(capture, commit)
            self.assertGreater(commit.index(capture), publication)
        self.assertLess(publication, commit.index("success = .true."))

        abort = routine(self.state, "gpu_state_abort_brout_publication").lower()
        self.assertIn("call gpu_state_clear_brout_publication()", abort)
        self.assertIn("call gpu_state_advance_brout_lineage(lineage_ok)", abort)

        acquire = routine(
            self.state, "gpu_state_brout_generation_matches"
        ).lower()
        for exact_match in (
            "generation == brout_generation_published",
            "lineage_epoch == brout_published_lineage_epoch",
            "vector_extent == brout_published_extent",
            "storage_capacity == brout_published_capacity",
            "producing_iteration == brout_published_iteration",
            "c_associated(d_brout, brout_published_ptr)",
        ):
            self.assertIn(exact_match, acquire)
        self.assertIn("brout_generation_inflight == 0_i8", acquire)
        self.assertIn("brout_published_lineage_epoch == brout_lineage_epoch", acquire)

    def test_restart_free_and_storage_replacement_invalidate_brout(self) -> None:
        dirty = routine(self.state, "gpu_state_mark_brout_dirty").lower()
        self.assertLess(
            dirty.index("call gpu_state_clear_brout_publication()"),
            dirty.index("call gpu_state_advance_brout_lineage(lineage_ok)"),
        )
        restart = routine(self.state, "gpu_state_mark_restart_read_dirty").lower()
        free = routine(self.state, "gpu_state_free").lower()
        self.assertIn("call gpu_state_mark_brout_dirty()", restart)
        self.assertIn("call gpu_state_mark_brout_dirty()", free)

        ensure = routine(self.solver, "gpu_brout_ensure_storage_capacity").lower()
        for checked_boundary in (
            "gpu_allocate_matrices_checked",
            "brout.allocation",
            "call gpu_state_mark_brout_dirty()",
        ):
            self.assertIn(checked_boundary, ensure)
        self.assertIn("type(c_ptr) :: replacement_brout", ensure)
        self.assertIn("requested_size > int(huge(0_c_int), i8)", ensure)
        swap = ensure.index("main_state%d_brout = replacement_brout")
        allocation = ensure.index("gpu_allocate_matrices_checked")
        capacity = ensure.index("gpu_brout_storage_capacity = requested_size")
        success = ensure.index("success = .true.")
        self.assertLess(allocation, swap)
        self.assertLess(swap, capacity)
        self.assertLess(capacity, success)
        self.assertNotRegex(
            ensure,
            r"(?im)^\s*call\s+gpu_allocate_matrices\s*\(",
        )

    def test_pack_constraint_and_completion_form_one_publication(self) -> None:
        body = routine(self.solver, "gamdel").lower()
        begin = required_index(body, "call gpu_state_begin_brout_publication(")
        pack = re.search(
            r"(?im)^\s*pack_launch_status\s*=\s*gpu_launch_pack_skyrme(?:_compensated|_cpu_order)?_checked\s*\(",
            body,
        )
        if pack is None:
            self.fail("missing checked production pack into d_brout")
        append = required_index(body, "gpu_append_constraints_to_brout_checked(")
        final_sync_relative = required_index(
            body[append:],
            "brout_commit_status = gpu_default_stream_synchronize_checked()",
        )
        final_sync = append + final_sync_relative
        commit = final_sync + required_index(
            body[final_sync:], "call gpu_state_commit_brout_publication("
        )
        for earlier, later in (
            (begin, pack.start()),
            (pack.start(), append),
            (append, final_sync),
            (final_sync, commit),
        ):
            self.assertLess(earlier, later)
        self.assertIn("brout.async_sync", body[append:commit])
        self.assertIn("call gpu_state_abort_brout_publication(", body[commit:])

        after_commit = body[commit:]
        exact_acquire = required_index(
            after_commit, "gpu_state_brout_generation_matches("
        )
        first_consumer = min(
            required_index(after_commit, "gpu_brin_publish_d2d_transaction("),
            required_index(after_commit, "gpu_broyden_update_checked("),
        )
        self.assertLess(exact_acquire, first_consumer)

    def test_promoted_constrained_cpu_pack_enters_the_brout_transaction(self) -> None:
        body = routine(self.solver, "gamdel").lower()
        bridge = assignment_section(
            body, "constrained_cpu_pack_gpu_field_bridge_active"
        )
        for contract in (
            "gpu_runtime_policy_allows_gpu()",
            "gogny_gpu_requested",
            "constrained_gogny_gpu_requested",
            ".not. gogny_gpu_shadow_requested",
            ".not. gpu_workload_plan_cpu_is_selected()",
            ".not. gpu_workload_plan_runtime_cpu_is_selected()",
            "finite_range",
            "n00 > 12",
            "numbercons == 1",
            "multlambda(1) == 2",
            ".not. neck_constraints",
            "trim(skyrme) == 'd1s'",
            "icou == 0",
            ".not. coulomb_gaussian",
            ".not. switch_on_temperature",
            ".not. wel_file_read_attempted",
            ".not. any(nkblo_ini /= 0)",
            "ilst == 0",
            "iproj_ini == 0",
            "pnp_is_on <= 0",
            "amp_is_on <= 0",
            ".not. pairing_regularization",
            "use_tmr_pairing == 0",
            ".not. do_fitt",
            ".not. collective_inertia",
            ".not. fission_fragments",
            "kindhfb >= 0",
            "debug_solver < 2",
        ):
            with self.subTest(contract=contract):
                self.assertIn(contract, bridge)
        self.assertNotIn("force_cpu_densit_is_enabled", bridge)
        self.assertNotIn("projection_like_runtime", bridge)

        prefinite = body.split(
            "if(used_cpu_pack_fallback .and. finite_range", 1
        )[1].split("then", 1)[0]
        self.assertIn(
            "(numbercons == 0) .or. constrained_cpu_pack_gpu_field_bridge_active",
            prefinite,
        )

        begin = body.index(
            "call gpu_state_begin_brout_publication(",
            body.index("if(used_cpu_pack_fallback .and. finite_range"),
        )
        gogny = body.index("call gamdel_gogny(", begin)
        append = body.index("gpu_append_constraints_to_brout_checked(", gogny)
        commit = body.index("call gpu_state_commit_brout_publication(", append)
        cpu_mirror = body.index("'gamdel.brout_cpu_mix'", commit)
        self.assertLess(begin, gogny)
        self.assertLess(gogny, append)
        self.assertLess(append, commit)
        self.assertLess(commit, cpu_mirror)
        append_gate = body[body.rfind("if(brout_transaction_active", gogny, append):append]
        self.assertIn(
            "((.not.wel_file_read_attempted).or.constrained_restart_validation_active)",
            "".join(append_gate.split()),
        )

    def test_every_active_brout_abort_closes_the_field_pack_audit(self) -> None:
        helper = routine(
            self.solver, "gpu_brout_audit_field_pack_abort"
        ).lower()
        self.assertIn("gpu_runtime_audit_stage_event('field_pack'", helper)
        self.assertIn("'no_valid_owner'", helper)
        self.assertIn("'aborted'", helper)
        self.assertIn("phase_name='brout_transaction'", helper)

        body = routine(self.solver, "gamdel").lower()
        state_aborts = body.count("call gpu_state_abort_brout_publication(")
        audit_aborts = body.count("call gpu_brout_audit_field_pack_abort(")
        # HFB1031 adds a fail-closed diagnostic abort, and HFB1033 adds the
        # explicit host-continuation abort after a successful shadow field.
        self.assertEqual(state_aborts, 12)
        self.assertEqual(audit_aborts, state_aborts)
        for reason in (
            "brout_pack_launch_failed",
            "brout_pack_async_completion_failed",
            "brout_finite_range_producer_failed",
        ):
            with self.subTest(reason=reason):
                self.assertRegex(
                    body,
                    rf"(?s)call gpu_state_abort_brout_publication\(.*?"
                    rf"call gpu_brout_audit_field_pack_abort\(.*?'{reason}'\).*?"
                    rf"call gpu_brout_record_transaction_failure\(.*?'{reason}'",
                )

    def test_pack_enqueue_and_async_failures_revoke_host_authority(self) -> None:
        body = routine(self.solver, "gamdel").lower()
        launch_failure = body.split("7767  continue", 1)[1].split(
            "7768  continue", 1
        )[0]
        self.assertRegex(
            launch_failure,
            r"(?s)gpu_brout_record_transaction_failure\s*\([^)]*"
            r"\.false\.\s*,\s*'brout_pack_launch_failed'",
        )

        async_failure = body.split("7768  continue", 1)[1]
        self.assertRegex(
            async_failure,
            r"(?s)gpu_brout_record_transaction_failure\s*\([^)]*"
            r"\.false\.\s*,\s*'brout_pack_async_completion_failed'",
        )

    def test_gogny_terminal_legacy_message_is_bounded_assignment(self) -> None:
        body = routine(self.solver, "gamdel")
        normalized = " ".join(body.split())
        self.assertNotIn(
            "Write(ierror_info(ierror_flag),"
            "'(\"STOP: finite-range Gogny field transaction failed at "
            "iteration \",i0)') iiter",
            normalized,
        )
        assignment = required_regex(
            body,
            r"(?im)^\s*ierror_info\(ierror_flag\)\s*=\s*"
            r"'(STOP: finite-range Gogny field transaction failed)'\s*$",
            "missing bounded legacy Gogny failure assignment",
        )
        self.assertEqual(
            assignment.group(1),
            "STOP: finite-range Gogny field transaction failed",
        )
        self.assertLessEqual(len(assignment.group(1)), 60)
        self.assertIn("'brout_finite_range_producer_failed'", body)

    def test_constraint_tail_uses_checked_capacity_aware_abi(self) -> None:
        body = routine(self.solver, "gamdel").lower()
        self.assertIsNone(
            re.search(
                r"(?im)^\s*call\s+gpu_append_constraints_to_brout\s*\(", body
            )
        )
        call = re.search(
            r"(?im)^\s*constraint_append_status\s*=\s*"
            r"gpu_append_constraints_to_brout_checked\s*\(",
            body,
        )
        if call is None:
            self.fail("constraint append must capture checked endpoint status")
        depth = 1
        close = call.end()
        while close < len(body) and depth:
            if body[close] == "(":
                depth += 1
            elif body[close] == ")":
                depth -= 1
            close += 1
        self.assertEqual(depth, 0, "unterminated checked constraint append call")
        arguments = " ".join(body[call.end() : close - 1].split())
        self.assertIn("main_state%d_brout", arguments)
        self.assertIn("int(size(brout), c_int)", arguments)
        self.assertIn("c_offset", arguments)
        self.assertIn("c_n_const", arguments)
        audit_begin = body.rfind("call gpu_transfer_audit_begin(audit_t0)", 0, call.start())
        self.assertGreaterEqual(audit_begin, 0)
        audit_end = body.index("call gpu_transfer_audit_end('gamdel.brout_constraints'", close)
        self.assertLess(call.start(), audit_end)
        self.assertIn("int(c_n_const, i8) * 8_i8", body[audit_end : audit_end + 300])
        failure = body[close : body.index("call gpu_state_commit_brout_publication(")]
        self.assertRegex(failure, r"constraint_append_status\s*/=\s*1_c_int")
        self.assertIn("call gpu_state_abort_brout_publication(", failure)
        self.assertIn("'brout_constraint_append_failed'", failure)

    def test_authoritative_host_mirrors_are_checked_and_staged(self) -> None:
        mirror = routine(
            self.solver, "gpu_brout_copy_to_host_transaction"
        ).lower()
        self.assertRegex(
            mirror,
            r"real\([^)]*\),\s*allocatable\s*::\s*brout_stage\s*\(:\)",
        )
        self.assertGreaterEqual(
            mirror.count("gpu_state_brout_generation_matches("), 2
        )
        self.assertIn("brout.d2h", mirror)
        checked_copy = mirror.index("gpu_get_matrix_d2h_checked(")
        self.assertIn("brout_stage", mirror[checked_copy : checked_copy + 500])
        assign = re.search(
            r"(?im)^\s*host_brout\s*\([^\n]*\)\s*=\s*brout_stage", mirror
        )
        if assign is None:
            self.fail("host brout must be assigned only from a completed staging buffer")
        last_acquire = mirror.rindex("gpu_state_brout_generation_matches(")
        self.assertLess(checked_copy, last_acquire)
        self.assertLess(last_acquire, assign.start())
        self.assertNotRegex(
            mirror,
            r"(?is)gpu_get_matrix_d2h_checked\s*\([^)]*,\s*host_brout\s*\)",
        )

        gamdel = routine(self.solver, "gamdel").lower()
        for audit_label in (
            "gamdel.brout_no_mixing",
            "gamdel.brout_cpu_fallback_mix",
            "gamdel.brout_cpu_mix",
            "gamdel.brout_no_mixing_fallback",
        ):
            with self.subTest(audit_label=audit_label):
                self.assertRegex(
                    gamdel,
                    rf"(?is)gpu_brout_copy_to_host_transaction\s*\([^)]*'{re.escape(audit_label)}'",
                )
        self.assertIsNone(
            re.search(
                r"(?is)gpu_get_matrix_d2h(?:_checked)?\s*\([^)]*"
                r"main_state%d_brout\s*,\s*brout\s*\)",
                gamdel,
            )
        )

    def test_consumers_use_brout_token_not_field_authority_as_a_proxy(self) -> None:
        compatibility = routine(
            self.solver, "gpu_brout_publication_is_compatible"
        ).lower()
        self.assertIn("gpu_state_brout_generation_matches(", compatibility)
        self.assertNotIn("gogny_fields_device_authoritative", compatibility)
        self.assertNotRegex(compatibility, r"c_associated\s*\([^)]*d_brout\s*\)\s*$")

        gamdel = routine(self.solver, "gamdel").lower()
        self.assertIn(
            "brout_device_owner = gpu_brout_publication_is_compatible(", gamdel
        )
        for gate in (
            "device_no_mixing_brin_copy",
            "device_no_mixing_final_canonical_device_brin",
            "constrained_device_broyden_active",
        ):
            with self.subTest(gate=gate):
                self.assertIn("brout_device_owner", assignment_section(gamdel, gate))

    def test_incomplete_host_state_is_fatal_even_in_auto_mode(self) -> None:
        failure = routine(
            self.solver, "gpu_brout_record_transaction_failure"
        ).lower()
        self.assertIn("gpu_runtime_policy_report_stage_fallback('brout'", failure)
        self.assertIn("must_stop = must_stop .or. (.not. host_state_valid)", failure)
        self.assertIn("ierror_flag = ierror_flag + 1", failure)

        mirror = routine(
            self.solver, "gpu_brout_copy_to_host_transaction"
        ).lower()
        failed_copy = mirror[mirror.index("gpu_get_matrix_d2h_checked(") :]
        self.assertRegex(
            failed_copy,
            r"gpu_brout_record_transaction_failure\s*\([^)]*\.false\.[^)]*"
            r"trim\(transaction_failure_reason\)",
        )
        self.assertIn("brout_d2h_checked_copy_failed", failed_copy)

        gamdel = routine(self.solver, "gamdel").lower()
        append = required_index(gamdel, "gpu_append_constraints_to_brout_checked(")
        commit = append + required_index(
            gamdel[append:], "call gpu_state_commit_brout_publication("
        )
        append_failure = gamdel[append:commit]
        self.assertRegex(
            append_failure,
            r"gpu_brout_record_transaction_failure\s*\([^)]*\.false\.[^)]*"
            r"brout_constraint_append_failed",
        )
        self.assertIn("if(brout_fallback_must_stop) return", append_failure)


if __name__ == "__main__":
    unittest.main()
