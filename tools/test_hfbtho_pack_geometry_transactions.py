#!/usr/bin/env python3
"""Focused source contracts for transactional GPU pack-geometry ownership."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"


def subroutine(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*subroutine\s+{re.escape(name)}\b.*?^\s*end\s+subroutine\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"subroutine {name} not found")
    return match.group(0)


def function(source: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*(?:[a-z0-9_()]+\s+)?function\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+function\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"function {name} not found")
    return match.group(0)


class PackGeometryTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.state = (SRC / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        cls.solver = (SRC / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        cls.densit = (SRC / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8", errors="ignore")

    def test_authority_is_exact_generation_and_shape_not_pointer_association(self) -> None:
        for declaration in (
            "pack_geometry_generation_counter",
            "pack_geometry_generation_inflight",
            "pack_geometry_generation_published",
            "pack_geometry_inflight_rows",
            "pack_geometry_inflight_cols",
            "pack_geometry_inflight_nghl",
            "pack_geometry_published_rows",
            "pack_geometry_published_cols",
            "pack_geometry_published_nghl",
        ):
            self.assertIn(declaration, self.state)

        body = function(self.state, "gpu_state_pack_geometry_generation_matches")
        self.assertIn("generation > 0_i8", body)
        self.assertIn("generation == pack_geometry_generation_published", body)
        self.assertIn("pack_geometry_generation_inflight == 0_i8", body)
        for dimension in ("rows", "cols", "nghl"):
            self.assertIn(f"{dimension} == pack_geometry_published_{dimension}", body)
        self.assertIn("gpu_state_pack_geometry_storage_ready()", body)

        consumers = self.solver + self.densit
        self.assertNotIn("gpu_state_pack_geometry_storage_ready()", consumers)
        self.assertGreaterEqual(consumers.count("gpu_state_pack_geometry_generation_matches"), 4)

    def test_release_invalidates_and_frees_the_complete_tuple(self) -> None:
        body = subroutine(self.state, "gpu_state_release_pack_geometry")
        for pointer in ("d_QHLA_persist", "d_FI2D_persist", "d_FI1Z_persist", "d_FI1R_persist", "d_y_opt_persist"):
            self.assertIn(f"Call gpu_free({pointer})", body)
            self.assertIn(f"{pointer} = C_NULL_PTR", body)
        self.assertIn("pack_geometry_generation_inflight = 0_i8", body)
        self.assertIn("pack_geometry_generation_published = 0_i8", body)
        for suffix in ("inflight_rows", "inflight_cols", "inflight_nghl", "published_rows", "published_cols", "published_nghl"):
            self.assertIn(f"pack_geometry_{suffix} = 0_C_INT", body)

        begin = subroutine(self.state, "gpu_state_begin_pack_geometry_publication")
        self.assertLess(begin.index("gpu_state_release_pack_geometry"), begin.index("pack_geometry_generation_inflight ="))

    def test_host_tuple_ensure_is_checked_and_commits_only_after_sync(self) -> None:
        body = subroutine(self.state, "gpu_state_ensure_pack_geometry")
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertIn("Integer(i8), Intent(Out) :: generation", body)
        self.assertIn("cols_i8 /= nghl_i8", body)
        for field in ("h_FI2D", "h_FI1Z", "h_FI1R"):
            self.assertIn(f"Size({field}, 1, Kind=i8) /= rows_i8", body)
            self.assertIn(f"Size({field}, 2, Kind=i8) /= cols_i8", body)
        for stage in ("pack_geometry.allocation", "pack_geometry.h2d", "pack_geometry.async_sync"):
            self.assertIn(stage, body)
        self.assertEqual(body.count("gpu_allocate_matrices_checked"), 5)
        self.assertEqual(body.count("gpu_copy_matrix_h2d_checked"), 5)
        begin = body.index("gpu_state_begin_pack_geometry_publication")
        sync = body.index("gpu_default_stream_synchronize_checked()", begin)
        commit = body.index("gpu_state_commit_pack_geometry_publication", sync)
        publish_success = body.index("success = .True.", commit)
        self.assertLess(begin, sync)
        self.assertLess(sync, commit)
        self.assertLess(commit, publish_success)
        failure = body.index("900 Continue")
        self.assertIn("gpu_state_release_pack_geometry", body[failure:])
        self.assertIn("generation = 0_i8", body[failure:])

    def test_host_tuple_copy_audits_close_before_each_failure_branch(self) -> None:
        body = subroutine(self.state, "gpu_state_ensure_pack_geometry")
        members = (
            ("QHLA", "qhla"),
            ("FI2D", "fi2d"),
            ("FI1Z", "fi1z"),
            ("FI1R", "fi1r"),
            ("y", "y"),
        )

        self.assertEqual(body.count("gpu_transfer_audit_begin(audit_t0)"), len(members))
        self.assertEqual(body.count("gpu_transfer_audit_end('state.pack_geometry."), len(members))
        for host_member, label_member in members:
            with self.subTest(member=label_member):
                copy_and_closed_audit = re.compile(
                    rf"(?is)op_status\s*=\s*gpu_copy_matrix_h2d_checked\s*\("
                    rf".*?h_{re.escape(host_member)}\s*,\s*d_{re.escape(host_member)}(?:_opt)?_persist\s*\)"
                    rf"\s*Call\s+gpu_transfer_audit_end\s*\("
                    rf"'state\.pack_geometry\.{re.escape(label_member)}'.*?"
                    rf"success\s*=\s*op_status\s*==\s*1_C_INT\s*,\s*"
                    rf"failure_reason\s*=\s*'pack_geometry_{re.escape(label_member)}_h2d_failed'\s*\)"
                    rf"\s*If\s*\(op_status\s*/=\s*1_C_INT\)\s*Goto\s+900"
                )
                self.assertIsNotNone(copy_and_closed_audit.search(body))

    def test_host_tuple_ensure_preserves_the_attempt_token_on_failure(self) -> None:
        body = subroutine(self.state, "gpu_state_ensure_pack_geometry")
        self.assertIn("attempt_generation", " ".join(body.splitlines()[:2]))
        initialize = body.index(
            "If(Present(attempt_generation)) attempt_generation = 0_i8"
        )
        begin = body.index("gpu_state_begin_pack_geometry_publication")
        begin_check = body.index("If(.Not. begin_success) Goto 900", begin)
        expose = body.index(
            "If(Present(attempt_generation)) attempt_generation = transaction_generation",
            begin_check,
        )
        first_fault = body.index("pack_geometry.allocation", expose)
        failure = body.index("900 Continue", first_fault)
        self.assertLess(initialize, begin)
        self.assertLess(begin, begin_check)
        self.assertLess(begin_check, expose)
        self.assertLess(expose, first_fault)
        self.assertNotIn("attempt_generation =", body[failure:])

        gamdel = subroutine(self.solver, "gamdel")
        self.assertIn("pack_geometry_attempt_generation_token", gamdel)
        self.assertIn(
            "attempt_generation=pack_geometry_attempt_generation_token", gamdel
        )
        self.assertIn("shadow_pack_geometry_attempt_generation", gamdel)
        self.assertIn(
            "attempt_generation=shadow_pack_geometry_attempt_generation", gamdel
        )
        self.assertIn(
            "pack_geometry_attempt_generation_token > 0_i8", gamdel
        )
        self.assertIn(
            "shadow_pack_geometry_attempt_generation > 0_i8", gamdel
        )

    def test_pack_generation_issuance_fails_closed_at_overflow(self) -> None:
        begin = subroutine(self.state, "gpu_state_begin_pack_geometry_publication")
        self.assertIn("pack_geometry_generation_overflow", self.state)
        self.assertIn(
            "pack_geometry_generation_counter == Huge(pack_geometry_generation_counter)",
            begin,
        )
        self.assertIn("pack_geometry_generation_overflow = .True.", begin)
        self.assertIn("generation = 0_i8", begin)
        self.assertIn("If(Present(success)) success = .False.", begin)
        self.assertNotIn(
            "pack_geometry_generation_counter <= 0_i8) "
            "pack_geometry_generation_counter = 1_i8",
            begin,
        )

    def test_node_seed_is_checked_and_legacy_basis_seed_is_non_authoritative(self) -> None:
        checked = subroutine(self.state, "gpu_state_seed_pack_geometry_ho_from_nodes")
        self.assertIn("success, generation, attempt_generation", checked[:500])
        self.assertEqual(checked.count("gpu_allocate_matrices_checked"), 5)
        self.assertIn("gpu_seed_pack_geometry_ho_from_nodes_checked_c", checked)
        self.assertIn("gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked_c", checked)
        self.assertIn("gpu_default_stream_synchronize_checked()", checked)
        self.assertLess(
            checked.index("gpu_default_stream_synchronize_checked()"),
            checked.index("gpu_state_commit_pack_geometry_publication"),
        )
        self.assertIn("gpu_state_release_pack_geometry", checked[checked.index("900 Continue"):])

        legacy = subroutine(self.state, "gpu_state_seed_pack_geometry_ho_from_basis")
        self.assertIn("legacy CUDA endpoint has no checked status", legacy)
        self.assertIn("gpu_state_mark_pack_geometry_dirty", legacy)
        self.assertNotIn("gpu_state_commit_pack_geometry_publication", legacy)

    def test_node_seed_distinguishes_attempt_from_published_generation(self) -> None:
        body = subroutine(self.state, "gpu_state_seed_pack_geometry_ho_from_nodes")
        initialize_attempt = body.index(
            "If(Present(attempt_generation)) attempt_generation = 0_i8"
        )
        cache_match = body.index("gpu_state_pack_geometry_generation_matches")
        begin = body.index("gpu_state_begin_pack_geometry_publication", cache_match)
        expose_attempt = body.index(
            "If(Present(attempt_generation)) attempt_generation = transaction_generation",
            begin,
        )
        allocation_fault = body.index("pack_geometry.allocation", begin)
        async_fault = body.index("pack_geometry.async_sync", begin)
        producer = min(
            body.index("gpu_seed_pack_geometry_ho_from_nodes_checked_c", begin),
            body.index(
                "gpu_seed_pack_geometry_ho_from_nodes_device_basis_checked_c", begin
            ),
        )
        async_launch = body.index(
            "gpu_transaction_fault_launch_async_if_requested", producer
        )
        sync = body.index("gpu_default_stream_synchronize_checked()", async_launch)
        commit = body.index("gpu_state_commit_pack_geometry_publication", sync)
        publish_generation = body.index(
            "If(Present(generation)) generation = transaction_generation", commit
        )
        failure = body.index("900 Continue", publish_generation)
        release = body.index("gpu_state_release_pack_geometry", failure)

        self.assertLess(initialize_attempt, cache_match)
        self.assertLess(begin, expose_attempt)
        self.assertLess(expose_attempt, allocation_fault)
        self.assertLess(expose_attempt, producer)
        self.assertLess(expose_attempt, async_fault)
        self.assertLess(producer, async_launch)
        self.assertLess(async_launch, sync)
        self.assertLess(sync, commit)
        self.assertLess(commit, publish_generation)
        self.assertLess(failure, release)
        self.assertNotIn(
            "If(Present(generation)) generation = transaction_generation",
            body[begin:commit],
        )
        self.assertNotIn("If(Present(generation)) generation =", body[failure:])
        self.assertNotIn("attempt_generation =", body[failure:])
        self.assertNotIn("gpu_transaction_fault_should_fail", body[producer:sync])

        cached = body[cache_match:begin]
        self.assertIn("If(Present(success)) success = .True.", cached)
        self.assertIn(
            "If(Present(generation)) generation = transaction_generation", cached
        )
        self.assertNotIn("attempt_generation = transaction_generation", cached)

    def test_start_gates_activation_on_checked_seed_and_reports_exact_stage(self) -> None:
        body = subroutine(self.solver, "start")
        self.assertIn("Call gpu_state_mark_pack_geometry_dirty()", body)
        self.assertIn("success=pack_geometry_seed_success", body)
        self.assertIn("generation=pack_geometry_seed_generation", body)
        self.assertIn("pack_geometry_start_seed_failed = .True.", body)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('pack_geometry'", body)
        self.assertIn("pack_geometry_seed_host_valid", body)
        self.assertIn("Merge('cpu_pack_geometry', 'no_valid_owner", body)
        self.assertIn("'pack_geometry_seed_transaction_failed'", body)
        self.assertIn("If(pack_geometry_seed_fallback_must_stop) Then", body)
        activation = body.index("Call set_gogny_large_gpu_field_runtime_active(.True.)")
        seed_gate = body.rindex("(.Not. pack_geometry_start_seed_failed)", 0, activation)
        self.assertLess(seed_gate, activation)

    def test_densit_consumes_state_token_and_never_owns_geometry_storage(self) -> None:
        body = subroutine(self.densit, "compute_densit_gpu")
        self.assertIn("gpu_state_ensure_pack_geometry", body)
        self.assertIn("gpu_state_pack_geometry_generation_matches", body)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('pack_geometry'", body)
        self.assertIn("'densit_pack_geometry_transaction_failed'", body)
        self.assertIn("constants_pack_geometry_generation", body)

        pointers = r"d_(?:QHLA|FI2D|FI1Z|FI1R|y_opt)_persist"
        forbidden = re.compile(
            rf"(?im)^\s*(?:call\s+gpu_(?:allocate_matrices|copy_matrix_h2d|free)|"
            rf"\w+\s*=\s*gpu_(?:allocate_matrices_checked|copy_matrix_h2d_checked))[^\n]*{pointers}"
        )
        self.assertIsNone(forbidden.search(body))

    def test_all_pack_producers_are_checked_and_revalidate_after_completion(self) -> None:
        body = subroutine(self.solver, "gamdel")
        for endpoint in (
            "gpu_launch_pack_skyrme_checked",
            "gpu_launch_pack_skyrme_compensated_checked",
            "gpu_launch_pack_skyrme_cpu_order_checked",
        ):
            self.assertIn(endpoint, body)
        self.assertIsNone(
            re.search(r"(?im)^\s*call\s+gpu_launch_pack_skyrme(?:_compensated|_cpu_order)?\s*\(", body)
        )
        self.assertIn("gpu_state_ensure_pack_geometry", body)
        self.assertIn("pack_geometry.async_sync", body)
        self.assertIn("pack_geometry_tuple_host_valid", body)
        self.assertIn("WoodsSaxon .Or. (.Not. gogny_large_gpu_field_runtime_is_active())", body)
        sync = body.index("pack_commit_status = gpu_default_stream_synchronize_checked()")
        recheck = body.index("gpu_state_pack_geometry_generation_matches", sync)
        self.assertLess(sync, recheck)
        for reason in (
            "pack_geometry_transaction_failed",
            "pack_geometry_launch_failed",
            "pack_geometry_async_completion_failed",
            "pack_geometry_generation_changed",
        ):
            self.assertIn(f"'{reason}'", body)

    def test_every_geometry_fallback_event_uses_the_pack_geometry_stage(self) -> None:
        sources = (
            subroutine(self.solver, "start"),
            subroutine(self.solver, "gamdel"),
            subroutine(self.densit, "compute_densit_gpu"),
        )
        geometry_reasons = (
            "pack_geometry_seed_transaction_failed",
            "pack_geometry_transaction_failed",
            "pack_geometry_launch_failed",
            "pack_geometry_async_completion_failed",
            "pack_geometry_generation_changed",
            "densit_pack_geometry_transaction_failed",
        )
        for source in sources:
            for match in re.finditer(r"(?is)gpu_runtime_policy_report_stage_fallback\s*\((.*?)\)", source):
                call = match.group(1)
                if any(reason in call for reason in geometry_reasons):
                    self.assertRegex(call.lstrip(), r"^'pack_geometry'")

    def test_selected_pack_cannot_silently_fallback_when_field_storage_is_missing(self) -> None:
        body = subroutine(self.solver, "gamdel")
        # The blocking-residual capacity guard has a narrower
        # ``d_vn_persist`` predicate earlier in this routine.  Select the
        # exact generic missing-storage branch instead of relying on the first
        # textual occurrence of the shared condition.
        marker = "! Ensure persistent arrays are alive"
        self.assertIn(marker, body)
        branch = body.split(marker, 1)[1].split(
            "If(block_field_buffer_owner_active) Then", 1
        )[0]
        missing_storage = branch.split(
            "! Geometry is already a published transaction", 1
        )[1]
        self.assertIn(
            "gpu_runtime_policy_report_stage_fallback('field_pack_state'", missing_storage
        )
        self.assertIn("pack_geometry_generation_token", missing_storage)
        self.assertIn("pack_geometry_host_valid", missing_storage)
        self.assertIn("'field_pack_storage_missing'", missing_storage)
        self.assertIn("If(field_fallback_must_stop) Then", missing_storage)
        self.assertLess(
            missing_storage.index("gpu_runtime_policy_report_stage_fallback"),
            missing_storage.index("used_cpu_pack_fallback = .True."),
        )

    def test_shadow_failure_demotes_and_republishes_host_pack_transactionally(self) -> None:
        body = subroutine(self.solver, "gamdel")
        shadow_failure = body.split("If(.Not. shadow_pack_geometry_success) Then", 1)[1].split(
            "Else\n             Call brpack_shadow_report", 1
        )[0]
        self.assertIn("gogny_fields_device_authoritative = .False.", shadow_failure)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('pack_geometry'", shadow_failure)
        self.assertIn("shadow_pack_geometry_host_valid", shadow_failure)
        self.assertIn("used_cpu_pack_fallback = .True.", shadow_failure)
        self.assertLess(
            shadow_failure.index("gpu_runtime_policy_report_stage_fallback"),
            shadow_failure.index("used_cpu_pack_fallback = .True."),
        )

        shadow_setup = body.split("shadow_pack_geometry_host_valid =", 1)[1].split(
            "Call gpu_state_ensure_pack_geometry", 1
        )[0]
        self.assertIn("Size(brout) >= nhhdim4", shadow_setup)
        self.assertIn(".Not. gogny_large_gpu_field_runtime_is_active()", shadow_setup)

        publication = body.split(
            "If(used_cpu_pack_fallback .And. finite_range .And. gogny_gpu_requested", 1
        )[1].split("End Block", 1)[0]
        for checked_endpoint in (
            "gpu_allocate_matrices_checked",
            "gpu_copy_matrix_h2d_checked",
            "gpu_default_stream_synchronize_checked",
        ):
            self.assertIn(checked_endpoint, publication)
        for fault_stage in (
            "pack_geometry.allocation",
            "pack_geometry.h2d",
            "pack_geometry.async_sync",
        ):
            self.assertIn(fault_stage, publication)
        self.assertIn("Type(C_PTR) :: replacement_brout", publication)
        self.assertIn("'cpu_pack_device_publication_failed'", publication)
        self.assertIn("Main_State%d_brout = replacement_brout", publication)
        self.assertNotIn("Call gpu_allocate_matrices(", publication)
        self.assertNotIn("Call gpu_copy_matrix_h2d(", publication)
        self.assertLess(
            publication.index("gpu_copy_matrix_h2d_checked"),
            publication.index("gpu_default_stream_synchronize_checked()"),
        )
        self.assertLess(
            publication.index("gpu_default_stream_synchronize_checked()"),
            publication.index("Main_State%d_brout = replacement_brout"),
        )

    def test_restart_and_free_invalidate_geometry_publication(self) -> None:
        restart = subroutine(self.state, "gpu_state_mark_restart_read_dirty")
        free = subroutine(self.state, "gpu_state_free")
        self.assertIn("gpu_state_mark_pack_geometry_dirty", restart)
        self.assertGreaterEqual(free.count("gpu_state_release_pack_geometry"), 2)


if __name__ == "__main__":
    unittest.main()
