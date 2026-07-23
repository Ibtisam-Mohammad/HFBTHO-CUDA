#!/usr/bin/env python3
"""Static contracts for immutable species-level GPU HFBdiag ownership.

The resident-QP transaction proves that a coherent QP tuple was published.  It
does not, by itself, prove that every HFB block for a species was diagonalized
on the GPU.  These contracts keep those two claims separate and prevent a
selected device owner from quietly becoming a per-block CPU/GPU hybrid.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)


def subroutine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


def normalized(source: str) -> str:
    source = re.sub(r"!.*$", "", source, flags=re.MULTILINE)
    source = re.sub(r"&\s*\n\s*&?", " ", source)
    return re.sub(r"\s+", " ", source).strip().lower()


def audit_event(source: str, status: str) -> tuple[int, str]:
    """Return the HFBdiag audit call carrying one requested status."""

    pattern = re.compile(
        r"call\s+gpu_runtime_audit_stage_event\s*\(\s*'hfbdiag'"
    )
    for match in pattern.finditer(source):
        window = source[match.start() : match.start() + 800]
        if f"'{status.lower()}'" in window:
            return match.start(), window
    raise AssertionError(f"missing hfbdiag audit event with status={status}")


def required_index(
    testcase: unittest.TestCase, source: str, token: str, message: str
) -> int:
    location = source.find(token)
    testcase.assertGreaterEqual(location, 0, message)
    return location


class HFBdiagSpeciesOwnerContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.hfbdiag = normalized(subroutine(SOLVER, "hfbdiag"))

    def test_species_device_choice_and_expected_coverage_are_latched(self) -> None:
        selected = "hfbdiag_species_device_selected = use_device_hfb_build"
        expected = "hfbdiag_species_expected_blocks = qp_expected_blocks"
        selected_at = required_index(
            self,
            self.hfbdiag,
            selected,
            "the final species-level device choice needs an immutable latch",
        )
        expected_at = required_index(
            self,
            self.hfbdiag,
            expected,
            "expected block coverage must be snapshotted with the owner choice",
        )

        bounds_at = self.hfbdiag.rindex("if(brin_block_max_index >")
        self.assertLess(selected_at, bounds_at)
        self.assertLess(expected_at, bounds_at)
        self.assertEqual(self.hfbdiag.count(selected), 1)
        self.assertEqual(self.hfbdiag.count(expected), 1)

    def test_device_coverage_comes_only_from_eigensolver_submissions(self) -> None:
        normalization_loop = self.hfbdiag.index("do while(norm_to_improve)")
        attempt_reset = required_index(
            self,
            self.hfbdiag,
            "hfbdiag_attempt_device_completed_blocks = 0_c_int",
            "each normalization attempt needs a fresh device-only block count",
        )
        batch_submit = self.hfbdiag.index(
            "call gpu_diagonalize_brin_blocks_device_metadata("
        )
        batch_count = required_index(
            self,
            self.hfbdiag,
            "hfbdiag_attempt_device_completed_blocks = "
            "hfbdiag_attempt_device_completed_blocks + int(nb, c_int)",
            "a successful all-device batch must account for exactly nb blocks",
        )
        batch_publish = self.hfbdiag.index(
            "qp_block_info(1:nb) = hfbdiag_batch_info(1:nb)"
        )
        self.assertLess(normalization_loop, attempt_reset)
        self.assertLess(attempt_reset, batch_submit)
        self.assertLess(batch_submit, batch_count)
        self.assertLess(batch_count, batch_publish)

        per_block_count = (
            "if(ier == 0) hfbdiag_attempt_device_completed_blocks = "
            "hfbdiag_attempt_device_completed_blocks + 1_c_int"
        )
        self.assertGreaterEqual(
            self.hfbdiag.count(per_block_count),
            1,
            "successful per-block GPU submissions need device-only coverage accounting",
        )
        self.assertNotRegex(
            self.hfbdiag,
            r"hfbdiag_attempt_device_completed_blocks\s*=\s*"
            r"(?:qp_completed_blocks|count\s*\(\s*qp_block_info)",
            "CPU-success metadata cannot be reused as GPU ownership evidence",
        )

        final_accept = required_index(
            self,
            self.hfbdiag,
            "if(.not. norm_to_improve) then",
            "the final accepted normalization pass needs an explicit coverage latch",
        )
        final_latch = required_index(
            self,
            self.hfbdiag,
            "hfbdiag_species_device_completed_blocks = "
            "hfbdiag_attempt_device_completed_blocks",
            "device-only coverage must be latched from the accepted normalization pass",
        )
        self.assertLess(final_accept, final_latch)

    def test_selected_species_cannot_be_demoted_to_per_block_cpu(self) -> None:
        selected = "hfbdiag_species_device_selected = use_device_hfb_build"
        selected_at = required_index(
            self,
            self.hfbdiag,
            selected,
            "missing immutable species-level device-owner latch",
        )
        selected_tail = self.hfbdiag[selected_at:]
        mutable_demotion = re.search(
            r"\buse_device_hfb_build\s*=\s*\.false\.", selected_tail
        )
        self.assertIsNone(
            mutable_demotion,
            "post-selection failures must terminate/restart the species, not mutate its owner",
        )
        single_block_jump = re.search(r"\bgoto\s+7536\b", selected_tail)
        self.assertIsNone(
            single_block_jump,
            "jumping into one CPU block is not a whole-species CPU restart",
        )

    def test_block_bounds_failure_reports_and_fails_the_whole_species(self) -> None:
        start = self.hfbdiag.rindex("if(brin_block_max_index >")
        end = self.hfbdiag.index("else if", start)
        failure = self.hfbdiag[start:end]
        self.assertNotIn("use_device_hfb_build = .false.", failure)
        self.assertIn(
            "call report_hfbdiag_species_device_failure(",
            failure,
            "bounds rejection needs the common species-owner failure reporter",
        )
        self.assertIn(
            "return",
            failure,
            "auto mode may fail closed here; continuing the block loop is unsafe",
        )

    def test_species_failure_report_is_a_heavy_hfbdiag_failure(self) -> None:
        reporter_source = subroutine(
            SOLVER, "report_hfbdiag_species_device_failure"
        )
        reporter = normalized(reporter_source)
        signature_match = re.search(
            r"subroutine\s+report_hfbdiag_species_device_failure\s*"
            r"\(([^)]*)\)",
            reporter,
        )
        self.assertIsNotNone(signature_match)
        signature = signature_match.group(1)
        for argument in (
            "generation",
            "lineage",
            "root_phase",
            "reason",
        ):
            self.assertIn(
                argument,
                signature,
                f"the species failure reporter must receive the root {argument} evidence",
            )

        helper_call_at = required_index(
            self,
            reporter,
            "call abort_qp_root_transaction(iteration, generation, lineage, root_phase, reason)",
            "a failed device species must use the exact-token root unwinder first",
        )
        helper_source = subroutine(SOLVER, "abort_qp_root_transaction")
        helper = normalized(helper_source)
        abort_at = required_index(
            self,
            helper,
            "call gpu_state_abort_qp_publication(generation, lineage, root_aborted)",
            "the shared root unwinder must request proof that the exact token was revoked",
        )
        success_guard_at = required_index(
            self,
            helper,
            "if(.not. root_aborted) return",
            "stale or already-closed tokens must not earn an aborted audit event",
        )
        root_audit_at = required_index(
            self,
            helper,
            "call gpu_runtime_audit_stage_event('hfbdiag_qp_root'",
            "the root transaction needs an explicit aborted terminal event",
        )
        policy_at = required_index(
            self,
            reporter,
            "gpu_runtime_policy_report_stage_fallback('hfbdiag'",
            "the heavyweight HFBdiag policy failure must follow root unwind",
        )
        root_audit = helper[root_audit_at:]
        self.assertIn("'both'", root_audit)
        self.assertIn("generation", root_audit)
        self.assertIn("trim(qp_root_audit_owner())", root_audit)
        self.assertIn("'aborted'", root_audit)
        self.assertIn(".false.", root_audit)
        self.assertIn("phase_name=trim(root_phase)", root_audit)

        self.assertIn(
            "gpu_runtime_policy_report_stage_fallback('hfbdiag'",
            reporter,
        )
        self.assertIn("'no_valid_owner'", reporter)
        self.assertIn(".false.", reporter)
        self.assertIn(
            "ierror_flag",
            reporter,
            "without a pristine whole-species restart snapshot, auto and required must fail closed",
        )
        self.assertNotRegex(
            reporter_source,
            r"(?i)write\s*\(\s*ierror_info",
            "an internal WRITE must not overflow the fixed Character(60) error record",
        )
        bounded_error = re.search(
            r"(?i)ierror_info\s*\(\s*ierror_flag\s*\)\s*=\s*(['\"])([^'\"]*)\1",
            reporter_source,
        )
        self.assertIsNotNone(
            bounded_error,
            "the terminal policy error needs a bounded direct assignment",
        )
        self.assertLessEqual(
            len(bounded_error.group(2)),
            60,
            "ierror_info is Character(60)",
        )
        error_at = reporter_source.lower().index(
            bounded_error.group(0).lower()
        )
        policy_source_at = reporter_source.lower().index(
            "gpu_runtime_policy_report_stage_fallback('hfbdiag'"
        )
        self.assertLess(abort_at, success_guard_at)
        self.assertLess(success_guard_at, root_audit_at)
        self.assertLess(helper_call_at, policy_at)
        self.assertLess(policy_source_at, error_at)
        error_tail = normalized(reporter_source[error_at:])
        self.assertNotIn("trim(reason)", error_tail)
        self.assertNotIn("//", error_tail)

    def test_all_species_failure_sites_forward_the_root_transaction(self) -> None:
        calls = re.findall(
            r"call\s+report_hfbdiag_species_device_failure\s*\((.*?)\)",
            self.hfbdiag,
        )
        self.assertGreater(
            len(calls),
            0,
            "selected species failures must use the common root unwind",
        )
        for call in calls:
            with self.subTest(call=call):
                self.assertIn("qp_cycle_generation", call)
                self.assertIn("qp_cycle_lineage", call)
                self.assertIn("qp_root_phase_name", call)

        reporter = normalized(
            subroutine(SOLVER, "report_hfbdiag_species_device_failure")
        )
        abort = reporter.index("call abort_qp_root_transaction(")
        policy = reporter.index(
            "call gpu_runtime_policy_report_stage_fallback('hfbdiag'"
        )
        self.assertLess(abort, policy)
        self.assertIn("generation, lineage, root_phase, reason", reporter[abort:policy])
        self.assertIn(
            "'final_packet_producer_coverage_incomplete'", self.hfbdiag
        )

    def test_qp_capacity_failure_uses_the_same_root_unwind(self) -> None:
        start = self.hfbdiag.index("if(.not. qp_capacity_success) then")
        end = self.hfbdiag.index("if (it == 1) then", start)
        failure = self.hfbdiag[start:end]
        self.assertIn(
            "call report_hfbdiag_species_device_failure(",
            failure,
            "capacity loss occurs inside an open QP root and must use its common unwind",
        )
        self.assertIn("qp_cycle_generation", failure)
        self.assertIn("qp_cycle_lineage", failure)
        self.assertIn("qp_root_phase_name", failure)
        self.assertIn("'qp_state_capacity_allocation_failed'", failure)
        self.assertIn("return", failure)
        self.assertNotIn("gpu_runtime_policy_report_stage_fallback(", failure)
        self.assertNotRegex(failure, r"write\s*\(\s*ierror_info")

    def test_selected_and_committed_events_have_device_owner_evidence(self) -> None:
        selected_latch = required_index(
            self,
            self.hfbdiag,
            "hfbdiag_species_device_selected = use_device_hfb_build",
            "missing immutable species-level device-owner latch",
        )
        selected_event, selected_call = audit_event(self.hfbdiag, "selected")
        bounds = self.hfbdiag.index("if(brin_block_max_index >")
        self.assertLess(selected_latch, selected_event)
        self.assertLess(selected_event, bounds)
        self.assertIn("qp_cycle_generation", selected_call)
        self.assertIn("'device'", selected_call)

        checked_completion = self.hfbdiag.index(
            "qp_completion_status = gpu_hfbdiag_qp_complete_checked()"
        )
        exact_coverage = required_index(
            self,
            self.hfbdiag,
            "if(hfbdiag_species_device_completed_blocks /= "
            "hfbdiag_species_expected_blocks) then",
            "device-owned commit needs exact device-only block coverage",
        )
        committed_event, committed_call = audit_event(
            self.hfbdiag, "committed"
        )
        qp_species_commit = self.hfbdiag.index(
            "call gpu_state_complete_qp_species"
        )

        self.assertLess(checked_completion, exact_coverage)
        self.assertLess(exact_coverage, committed_event)
        owner_guard_relative = required_index(
            self,
            self.hfbdiag[checked_completion:],
            "if(hfbdiag_species_device_selected) then",
            "the committed event must be guarded by the immutable device selection",
        )
        owner_guard = checked_completion + owner_guard_relative
        self.assertLess(owner_guard, exact_coverage)
        self.assertLess(
            committed_event,
            qp_species_commit,
            "GPU HFBdiag completion must remain distinct from resident-QP publication",
        )
        self.assertIn("qp_cycle_generation", committed_call)
        self.assertIn("hfbdiag_species_expected_blocks", committed_call)
        self.assertIn(
            "hfbdiag_species_device_completed_blocks", committed_call
        )
        self.assertNotIn("qp_completed_blocks", committed_call)
        self.assertNotIn("qp_device_work_may_be_pending", committed_call)
        self.assertIn("'device'", committed_call)

    def test_root_qp_commit_is_not_used_as_hfbdiag_owner_evidence(self) -> None:
        iteration = normalized(subroutine(SOLVER, "iter"))
        self.assertIn("call gpu_state_commit_qp_publication", iteration)
        self.assertNotIn(
            "gpu_runtime_audit_stage_event('hfbdiag'",
            iteration,
            "the root QP commit is a residency event, not a GPU-diagonalization event",
        )


if __name__ == "__main__":
    unittest.main()
