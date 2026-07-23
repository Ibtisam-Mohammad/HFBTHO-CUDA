#!/usr/bin/env python3
"""Source contracts for end-to-end transactional GPU density ownership."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
DENSIT = (SRC / "hfbtho_densit_gpu.f90").read_text(
    encoding="utf-8", errors="strict"
)
SOLVER = (SRC / "hfbtho_solver.f90").read_text(
    encoding="utf-8", errors="strict"
)


def subroutine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\s*\(.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\s*$",
        source,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class DensityPublicationTransactionTests(unittest.TestCase):
    def test_compute_has_one_exact_transaction_and_no_post_begin_return(self) -> None:
        body = subroutine(DENSIT, "compute_densit_gpu")
        self.assertEqual(body.count("gpu_state_begin_density_publication("), 1)
        policy = body.index("If(.Not. gpu_runtime_policy_allows_gpu()) Return")
        begin_match = re.search(
            r"(?i)Call\s+gpu_state_begin_density_publication\s*\(\s*"
            r"iiter\s*,\s*density_generation\b",
            body,
        )
        self.assertIsNotNone(begin_match)
        begin = begin_match.start()
        selected = body.index("gpu_runtime_audit_stage_event('density'", begin)
        first_device_setup = body.index("Call gpu_state_ensure_capacity")
        self.assertLess(policy, begin)
        self.assertLess(begin, selected)
        self.assertLess(selected, first_device_setup)

        after_begin = body[begin:]
        self.assertNotRegex(after_begin, r"(?im)^\s*Return\s*$")
        self.assertIn("End Block density_transaction", after_begin)
        cleanup = after_begin.index("If(.Not. success) Then")
        abort = after_begin.index(
            "Call gpu_state_abort_density_publication(density_generation)", cleanup
        )
        self.assertLess(cleanup, abort)
        self.assertNotIn("gpu_state_mark_density_ready", body)

    def test_immediate_publication_syncs_then_commits_then_audits(self) -> None:
        body = subroutine(DENSIT, "compute_densit_gpu")
        finalization = body.split("If(density_norm_sums_deferred_pending) Then", 1)[1]
        sync = finalization.index("gpu_default_stream_synchronize_checked()")
        commit = finalization.index(
            "gpu_state_commit_density_publication(density_generation, iiter, commit_success)"
        )
        success = finalization.index("success = .True.", commit)
        audit = finalization.index("gpu_runtime_audit_stage_event('density'", success)
        self.assertLess(sync, commit)
        self.assertLess(commit, success)
        self.assertLess(success, audit)
        self.assertEqual(body.count("gpu_runtime_audit_stage_event('density'"), 3)
        self.assertIn("'device_candidate', 0_i8, 'selected'", body)
        self.assertIn("'device_inflight', 0_i8, 'staged'", body)
        self.assertIn("'device', 0_i8, 'committed'", body)

    def test_deferred_completion_uses_the_exact_token_and_checked_sync(self) -> None:
        body = subroutine(DENSIT, "complete_densit_gpu_deferred_norm_from_sums")
        self.assertIn("Integer(i8), Intent(In) :: expected_generation", body)
        mismatch = body.index("If(deferred_generation /= expected_generation) Then")
        inflight = body.index(
            "gpu_state_density_publication_inflight(deferred_generation, deferred_iteration)"
        )
        sync = body.index("gpu_default_stream_synchronize_checked()")
        commit = body.index(
            "gpu_state_commit_density_publication(deferred_generation, deferred_iteration, commit_success)"
        )
        publish_host = body.index("drhoi = drhoi_pending")
        audit = body.index("gpu_runtime_audit_stage_event('density'", publish_host)
        self.assertLess(mismatch, inflight)
        self.assertLess(inflight, sync)
        self.assertLess(sync, commit)
        self.assertLess(commit, publish_host)
        self.assertLess(publish_host, audit)
        self.assertIn(
            "Call gpu_state_abort_density_publication(deferred_generation)", body
        )
        self.assertNotIn("gpu_state_mark_density_ready", body)
        self.assertEqual(body.count("gpu_runtime_audit_stage_event('density'"), 1)
        self.assertIn("'device', 0_i8, 'committed'", body)

    def test_exact_deferred_cancel_clears_all_staged_consumers(self) -> None:
        body = subroutine(DENSIT, "cancel_densit_gpu_deferred_norm")
        self.assertIn("Integer(i8), Intent(In) :: expected_generation", body)
        self.assertIn("deferred_generation /= expected_generation", body)
        self.assertIn(
            "gpu_state_density_publication_inflight(deferred_generation, deferred_iteration)",
            body,
        )
        self.assertIn(
            "Call gpu_state_abort_density_publication(deferred_generation)", body
        )
        self.assertIn("density_norm_sums_deferred_pending = .False.", body)
        self.assertIn("compact_density_kinetic_packet_pending = .False.", body)
        self.assertIn("compact_density_kinetic_packet_generation = 0_i8", body)
        self.assertIn("compact_density_kinetic_packet_values = 0.0_pr", body)

    def test_solver_reports_exact_completion_failure_and_cancels_packet_errors(self) -> None:
        expect = subroutine(SOLVER, "expect")
        completion_calls = re.findall(
            r"(?is)Call\s+complete_densit_gpu_deferred_norm_from_sums\s*\(.*?\)",
            expect,
        )
        self.assertEqual(len(completion_calls), 2)
        for call in completion_calls:
            with self.subTest(call=call.splitlines()[0].strip()):
                self.assertIn("density_attempt_generation", call)
                self.assertIn("failure_reason=density_deferred_failure_reason", call)

        for reason in (
            "post_density_ierror",
            "final_field_publication_failed",
            "fused_deferred_packet_failed",
            "deferred_expect_d2h_failed",
        ):
            with self.subTest(reason=reason):
                self.assertIn(
                    f"'{reason}')",
                    expect,
                )
        self.assertEqual(
            expect.count(
                "Call report_density_transaction_error(iiter, density_attempt_generation"
            ),
            3,
        )

    def test_compact_kinetic_staging_is_generation_tagged(self) -> None:
        compute = subroutine(DENSIT, "compute_densit_gpu")
        consume = subroutine(DENSIT, "consume_densit_gpu_compact_kinetic")
        expect = subroutine(SOLVER, "expect")
        self.assertIn(
            "compact_density_kinetic_packet_generation = density_generation", compute
        )
        self.assertIn("Integer(i8), Intent(In) :: expected_generation", consume)
        self.assertIn(
            "Logical, Intent(Out), Optional :: generation_mismatch", consume
        )
        self.assertIn(
            "compact_density_kinetic_packet_generation /= expected_generation",
            consume,
        )
        self.assertIn(
            "density_attempt_generation, compact_density_kinetic_success", SOLVER
        )
        self.assertIn(
            "generation_mismatch=compact_density_kinetic_generation_mismatch",
            expect,
        )
        mismatch = expect.index("If(compact_density_kinetic_generation_mismatch) Then")
        reason = expect.index("'compact_density_generation_mismatch'", mismatch)
        fail_closed_return = expect.index("Return", reason)
        direct_fallback = expect.index("Call gpu_expect_basic_reductions(", mismatch)
        self.assertLess(mismatch, reason)
        self.assertLess(reason, fail_closed_return)
        self.assertLess(fail_closed_return, direct_fallback)

    def test_deferred_c_packet_calls_carry_the_density_generation(self) -> None:
        compute = subroutine(DENSIT, "compute_densit_gpu")
        expect = subroutine(SOLVER, "expect")
        producer = compute.split(
            "Call gpu_sum_and_normalize_density_pair_deferred(", 1
        )[1].split("If(deferred_norm_status", 1)[0]
        self.assertIn("Int(density_generation, C_Long_Long)", producer)
        staged = compute.index("'device_inflight', 0_i8, 'staged'")
        inflight_success = compute.index(
            "success = .True.",
            compute.rindex("If(density_norm_sums_deferred_pending) Then"),
        )
        self.assertLess(staged, inflight_success)

        for operation in (
            "gpu_expect_fused_nocoul_reductions_with_deferred_norm",
            "gpu_expect_basic_reductions_with_deferred_norm",
        ):
            with self.subTest(operation=operation):
                call = expect.split(f"Call {operation}(", 1)[1].split(
                    "If(density_norm_deferred_status", 1
                )[0]
                self.assertIn(
                    "Int(density_attempt_generation, C_Long_Long)", call
                )

    def test_cpu_fallback_requires_complete_same_iteration_qp_authority(self) -> None:
        expect = subroutine(SOLVER, "expect")
        failure = expect.split("If(.Not. densit_gpu_success) Then", 1)[1].split(
            "If(densit_gpu_success .And. constrained_d1s_densit_gpu_bridge_active)",
            1,
        )[0]
        self.assertNotIn("gpu_state_qp_host_publish_epoch_matches", failure)
        self.assertIn("qp_publication_acquired", failure)
        self.assertIn("qp_host_density_exact(1)", failure)
        self.assertIn("qp_host_density_exact(2)", failure)
        self.assertIn("gpu_state_qp_host_mirror_matches(1", expect)
        self.assertIn("gpu_state_qp_host_mirror_matches(2", expect)
        for exact_metadata in (
            "expected_lineage=qp_publication_lineage",
            "expected_iteration=iiter",
            "expected_stage=qp_expected_stage",
            "expected_uv_count=",
            "expected_qp_count=",
            "exact_active_count=",
        ):
            self.assertIn(exact_metadata, expect)
        self.assertIn("gpu_runtime_policy_requires_gpu()", failure)
        self.assertIn("constrained_d1s_densit_gpu_bridge_active", failure)
        self.assertIn("recover_constrained_qp_host_mirror", failure)
        self.assertIn("density_fallback_owner = 'no_valid_owner'", failure)
        self.assertIn("density_fallback_owner = 'cpu_density'", failure)
        reporter = failure.index("gpu_runtime_policy_report_stage_fallback")
        cpu_densit = failure.index("Call densit()")
        self.assertLess(reporter, cpu_densit)


if __name__ == "__main__":
    unittest.main()
