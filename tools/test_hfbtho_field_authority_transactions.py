#!/usr/bin/env python3
"""Focused source contracts for checked GPU field publication boundaries."""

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


class FieldAuthorityTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.solver = (SRC / "hfbtho_solver.f90").read_text(encoding="utf-8", errors="ignore")
        cls.state = (SRC / "hfbtho_gpu_state.f90").read_text(encoding="utf-8", errors="ignore")
        cls.gogny = (SRC / "hfbtho_gogny.f90").read_text(encoding="utf-8", errors="ignore")
        cls.field_cuda = (SRC / "hfbtho_gpu_field.cu").read_text(
            encoding="utf-8", errors="ignore"
        )

    def test_field_scalar_packet_publishes_only_after_checked_copy(self) -> None:
        body = subroutine(self.state, "gpu_state_sync_field_scalars")
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertNotIn("Logical, Intent(Out), Optional :: success", body)
        self.assertIn("gpu_allocate_matrices_checked", body)
        self.assertIn("gpu_copy_matrix_h2d_checked", body)
        self.assertIn("field.allocation", body)
        self.assertIn("field.h2d", body)
        invalidate = body.index("field_scalars_cache_valid = .False.", body.index("If(copy_required)"))
        checked_copy = body.index("gpu_copy_matrix_h2d_checked", invalidate)
        publish = body.index("field_scalars_cache_valid = .True.", checked_copy)
        self.assertLess(invalidate, checked_copy)
        self.assertLess(checked_copy, publish)
        self.assertIn("success = .True.", body[publish:])

        calls = re.findall(
            r"(?is)call\s+gpu_state_sync_field_scalars\s*\((.*?)\)",
            self.solver,
        )
        self.assertGreater(len(calls), 0)
        for call in calls:
            self.assertIn("success=", call.lower())

    def test_host_field_upload_variants_publish_success_only_after_checked_completion(self) -> None:
        routines = (
            "gpu_state_sync_field_arrays",
            "gpu_state_sync_d1s_compact_field_arrays",
            "gpu_state_sync_force_family_compact_no_pair_field_arrays",
            "gpu_state_sync_d1s_compact_no_pair_field_arrays",
            "gpu_state_sync_d1s_compact_no_pair_rho_power_field",
            "gpu_state_sync_d1s_compact_no_pair_tur0_relation_field",
        )
        for name in routines:
            with self.subTest(routine=name):
                body = subroutine(self.state, name)
                self.assertIn("Logical, Intent(Out), Optional :: success", body)
                self.assertIn("field.h2d", body)
                self.assertIn("field.async_sync", body)
                self.assertIn("gpu_default_stream_synchronize_checked()", body)
                publish = body.rindex("If(Present(success)) success = .True.")
                completion = body.rindex(
                    "gpu_default_stream_synchronize_checked()", 0, publish
                )
                self.assertLess(completion, publish)
                self.assertNotIn("Call gpu_copy_matrix_h2d_async(", body)
                self.assertNotIn("Call gpu_copy_matrix_h2d(", body)

        compact = subroutine(
            self.state, "gpu_state_sync_d1s_compact_field_arrays"
        )
        no_pair = subroutine(
            self.state, "gpu_state_sync_d1s_compact_no_pair_field_arrays"
        )
        self.assertIn("gpu_unpack_d1s_compact_fields_checked", compact)
        self.assertIn("gpu_seed_vhb_constants_checked", compact)
        force_family = subroutine(
            self.state,
            "gpu_state_sync_force_family_compact_no_pair_field_arrays",
        )
        self.assertIn("gpu_unpack_force_family_no_pair_fields_checked", force_family)
        for checked in (
            "gpu_unpack_d1s_no_pair_fields_checked",
            "gpu_unpack_d1s_no_pair_fields_device_spin_checked",
            "gpu_seed_vhb_constants_checked",
        ):
            self.assertIn(checked, no_pair)

    def test_full_field_upload_closes_its_aggregate_audit_on_every_checked_failure(self) -> None:
        body = subroutine(self.state, "gpu_state_sync_field_arrays")
        members = (
            "vn", "vp", "dvn", "dvp", "vrn", "vrp", "vzn", "vzp",
            "vdn", "vdp", "vsn", "vsp", "vhbn", "vhbp", "vszfin",
            "vsfizn", "vsrfin", "vsfirn", "vszfip", "vsfizp", "vsrfip",
            "vsfirp",
        )

        self.assertEqual(body.count("gpu_transfer_audit_begin(audit_t0)"), 1)
        self.assertEqual(body.count("gpu_copy_matrix_h2d_checked"), len(members))
        audit_begin = body.index("gpu_transfer_audit_begin(audit_t0)")
        injected_fault = body.index("field.h2d", audit_begin)
        self.assertLess(audit_begin, injected_fault)
        self.assertIn("'field_arrays_fault_injected_h2d_failed'", body)

        for member in members:
            with self.subTest(member=member):
                copy_and_failure = re.compile(
                    rf"(?is)op_status\s*=\s*gpu_copy_matrix_h2d_checked\s*\("
                    rf".*?h_{re.escape(member)}\s*,\s*d_{re.escape(member)}_persist\s*\)"
                    rf"\s*If\s*\(op_status\s*/=\s*1_C_INT\)\s*Then"
                    rf"\s*audit_failure_reason\s*=\s*'field_arrays_{re.escape(member)}_h2d_failed'"
                    rf"\s*Goto\s+900\s*End\s+If"
                )
                self.assertIsNotNone(copy_and_failure.search(body))

        self.assertRegex(
            body,
            r"(?is)gpu_transaction_fault_launch_async_if_requested\s*\(.*?"
            r"field\.async_sync.*?If\s*\(op_status\s*/=\s*1_C_INT\)\s*Then\s*"
            r"audit_failure_reason\s*=\s*'field_arrays_async_launch_failed'\s*"
            r"Goto\s+900\s*End\s+If",
        )
        self.assertRegex(
            body,
            r"(?is)op_status\s*=\s*gpu_default_stream_synchronize_checked\(\)\s*"
            r"If\s*\(op_status\s*/=\s*1_C_INT\)\s*Then\s*"
            r"audit_failure_reason\s*=\s*'field_arrays_async_completion_failed'\s*"
            r"Goto\s+900\s*End\s+If",
        )

        failure = body.index("900 Continue")
        success_end = body.index(
            "gpu_transfer_audit_end('state.field_arrays'", audit_begin, failure
        )
        success_publication = body.index(
            "If(Present(success)) success = .True.", success_end, failure
        )
        success_return = body.index("Return", success_publication, failure)
        self.assertLess(success_end, success_publication)
        self.assertLess(success_publication, success_return)
        self.assertEqual(body.count("gpu_transfer_audit_end('state.field_arrays'"), 2)
        failure_tail = body[failure:]
        self.assertIn("success=.False.", failure_tail)
        self.assertIn("failure_reason=Trim(audit_failure_reason)", failure_tail)
        self.assertNotIn("If(Present(success)) success = .True.", failure_tail)

    def test_gamdel_never_labels_a_host_field_upload_without_success(self) -> None:
        body = subroutine(self.solver, "gamdel")
        start = body.index("field_arrays_sync_success = .False.")
        failure = body.index("If(.Not. field_arrays_sync_success) Then", start)
        publication = body.index(
            "fields_synced_for_pack = field_arrays_sync_success", failure
        )
        region = body[start:publication]
        for name in (
            "gpu_state_sync_field_arrays",
            "gpu_state_sync_d1s_compact_field_arrays",
            "gpu_state_sync_force_family_compact_no_pair_field_arrays",
            "gpu_state_sync_d1s_compact_no_pair_field_arrays",
            "gpu_state_sync_d1s_compact_no_pair_rho_power_field",
            "gpu_state_sync_d1s_compact_no_pair_tur0_relation_field",
        ):
            with self.subTest(routine=name):
                call = region.index(f"Call {name}")
                tail = region[call : region.find("\n", call) + 500]
                self.assertIn("success=field_arrays_sync_success", tail)
        self.assertIn("host_field_upload_transaction_failed", body[failure:publication])
        self.assertLess(failure, publication)

    def test_run5_tail_field_builder_checks_every_producer_before_success(self) -> None:
        body = subroutine(
            self.state, "gpu_state_build_d1s_no_pair_device_tur01_field"
        )
        builder = body.index(
            "gpu_build_d1s_no_pair_tur01_density_packet_checked("
        )
        unpack = body.index(
            "gpu_unpack_d1s_no_pair_fields_device_spin_checked(", builder
        )
        seed = body.index("gpu_seed_vhb_constants_checked(", unpack)
        sync = body.index("gpu_default_stream_synchronize_checked()", seed)
        publish = body.index("If(Present(success)) success = .True.", sync)
        self.assertLess(builder, unpack)
        self.assertLess(unpack, seed)
        self.assertLess(seed, sync)
        self.assertLess(sync, publish)
        self.assertNotIn("Call gpu_build_d1s_no_pair_tur01_density_packet(", body)
        self.assertNotIn("Call gpu_unpack_d1s_no_pair_fields_device_spin(", body)
        self.assertNotIn("Call gpu_seed_vhb_constants(", body)
        self.assertNotIn("C_CHAR_'field.launch'", body)

    def test_ws_seed_is_a_checked_completion_transaction(self) -> None:
        state_body = subroutine(self.state, "gpu_state_seed_ws_fields_from_gauss")
        start_body = subroutine(self.solver, "start")
        self.assertIn("Logical, Intent(Out), Optional :: success", state_body)
        for fault_stage in ("field.allocation", "field.h2d", "field.seed_launch", "field.async_sync"):
            self.assertIn(fault_stage, state_body)
        self.assertIn("gpu_seed_ws_fields_from_gauss_checked_c", state_body)
        self.assertNotIn("Call gpu_seed_ws_fields_from_gauss_c(", state_body)
        checked_seed = state_body.index("op_status = gpu_seed_ws_fields_from_gauss_checked_c")
        checked_seed_status = state_body.index("If(op_status /= 1_C_INT) Return", checked_seed)
        checked_sync = state_body.index("gpu_default_stream_synchronize_checked()", checked_seed_status)
        publication = state_body.index("If(Present(success)) success = .True.", checked_sync)
        self.assertLess(checked_seed, checked_seed_status)
        self.assertLess(checked_seed_status, checked_sync)
        self.assertLess(checked_sync, publication)
        self.assertIn("gpu_default_stream_synchronize_checked()", state_body)
        self.assertLess(
            state_body.index("gpu_default_stream_synchronize_checked()"),
            state_body.index("If(Present(success)) success = .True."),
        )
        self.assertIn("success=ws_seed_success", start_body)
        self.assertIn("seed_ws_fields_on_device .And. ws_seed_success .And.", start_body)
        self.assertIn("(.Not. pack_geometry_start_seed_failed)", start_body)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('local_field_seed'", start_body)

    def test_field_owner_uses_checked_launches_and_commit_barrier(self) -> None:
        body = subroutine(self.solver, "field")
        for companion in (
            "gpu_launch_field_skyrme_checked",
            "gpu_launch_field_skyrme_d1s_no_pair_compact_checked",
            "gpu_launch_field_skyrme_with_coulomb_checked",
            "gpu_launch_field_skyrme_with_coulomb_cached_checked",
            "gpu_field_skyrme_with_coulomb_cached_zero_hartree_checked",
            "gpu_field_skyrme_with_device_coulomb_zero_hartree_checked",
        ):
            self.assertIn(companion, body)
        self.assertIsNone(re.search(r"(?im)^\s*call\s+gpu_launch_field_skyrme(?:_d1s_no_pair_compact)?\s*\(", body))
        self.assertIn("success=field_scalars_sync_success", body)
        self.assertIn("field_commit_status = gpu_default_stream_synchronize_checked()", body)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('local_field'", body)
        self.assertIn("If(field_gpu_transaction_success) Then", body)
        commit = body.index("field_gpu_transaction_success = .True.")
        for publication in re.finditer(r"set_gogny_large_gpu_field_runtime_active\(\.True\.\)", body):
            self.assertLess(commit, publication.start())

    def test_promoted_icoum4_tail_publishes_density_linked_field_authority(self) -> None:
        body = subroutine(self.solver, "field")
        envelope = body.index("promoted_icoum4_tail_local_field_envelope =")
        selection = body.index("promoted_icoum4_tail_local_field_selected =", envelope)
        combined = body.index(
            "promoted_d1s_tail_local_field_transaction_selected =", selection
        )
        begin_gate = body.index(
            "If(promoted_d1s_tail_local_field_transaction_selected) Then", combined
        )
        begin = body.index("Call gpu_state_begin_local_field_publication", begin_gate)
        launch = body.index(
            "gpu_launch_field_skyrme_d1s_no_pair_compact_checked", begin
        )
        commit = body.index("Call gpu_state_commit_local_field_publication", launch)
        self.assertLess(envelope, selection)
        self.assertLess(selection, combined)
        self.assertLess(combined, begin_gate)
        self.assertLess(begin_gate, begin)
        self.assertLess(begin, launch)
        self.assertLess(launch, commit)
        envelope_body = body[envelope:selection]
        for exact_guard in (
            "coulomb_gaussian",
            "(icou == -4)",
            "hfb581_d1s_tail_mirror_none_active(iiter)",
            "(.Not. wel_file_read_attempted)",
            "(numberCons == 0)",
        ):
            with self.subTest(guard=exact_guard):
                self.assertIn(exact_guard, envelope_body)
        self.assertNotIn("icou == -5", envelope_body)
        combined_body = body[combined:begin_gate]
        self.assertIn("promoted_small_nocoul_local_field_selected", combined_body)
        self.assertIn("promoted_icoum4_tail_local_field_selected", combined_body)
        self.assertIn("promoted_icoum4_local_field_not_selected", body)

        gamdel = subroutine(self.solver, "gamdel")
        consumer = gamdel.index("promoted_icoum4_tail_local_field_consumer =")
        consumer_gate = gamdel.index(
            "If(promoted_d1s_tail_local_field_consumer .And. local_field_device_owner_current) Then",
            consumer,
        )
        acquire = gamdel.index(
            "gpu_state_local_field_publication_is_current", consumer_gate
        )
        consumer_body = gamdel[consumer:consumer_gate]
        for exact_guard in (
            "coulomb_gaussian",
            "(icou == -4)",
            "hfb581_d1s_tail_mirror_none_active(iiter)",
            "compact_d1s_no_pair_field_sync_active",
            "(.Not. wel_file_read_attempted)",
        ):
            with self.subTest(consumer_guard=exact_guard):
                self.assertIn(exact_guard, consumer_body)
        self.assertNotIn("icou == -5", consumer_body)
        self.assertLess(consumer_gate, acquire)

    def test_incomplete_generic_skyrme_field_is_fail_closed(self) -> None:
        body = subroutine(self.solver, "field")
        owner = body.index(
            "If(gpu_runtime_policy_allows_gpu() .And. &",
            body.index("promoted_small_nocoul_local_field_selected"),
        )
        owner_block = body.index("field_gpu_owner: Block", owner)
        admission = body[owner:owner_block]
        self.assertNotIn(".Not. finite_range", admission)
        self.assertNotIn("n00 <= 12", admission)
        for explicit_owner in (
            "large_gogny_gpu_field_active",
            "hfb287_icou2_field_shadow_active",
            "hfb288_icou2_field_takeover_active",
            "hfb768_force_family_compact_field_active",
        ):
            self.assertIn(explicit_owner, admission)

        wrapper = re.search(
            r"(?ms)^\s*int\s+gpu_launch_field_skyrme_checked\s*\(.*?^\s*}\s*$",
            self.field_cuda,
        )
        self.assertIsNotNone(wrapper)
        self.assertIn(
            "HFBTHO_FIELD_INPUT_VALUES, nullptr, nullptr, 0.0, 0, 0",
            wrapper.group(0),
        )

    def test_incomplete_generic_skyrme_expect_takeover_is_fail_closed(self) -> None:
        body = subroutine(self.solver, "expect")
        start = body.index(
            "hfb106_force_family_device_field_requested_expect ="
        )
        first_explicit_owner = body.index(
            "gpu_expect_takeover_active = gpu_expect_takeover_active .Or.", start
        )
        admission = body[start:first_explicit_owner]
        self.assertIn("gpu_expect_takeover_active = .False.", admission)
        self.assertNotIn("expect_gpu_takeover_is_enabled()", admission)
        self.assertNotIn(".Not. finite_range", admission)

    def test_gamdel_field_refreshes_check_launch_and_completion(self) -> None:
        body = subroutine(self.solver, "gamdel")
        self.assertIn("gpu_launch_field_skyrme_checked", body)
        self.assertIn("gpu_launch_field_skyrme_d1s_no_pair_compact_checked", body)
        self.assertNotIn("Call gpu_launch_field_skyrme(c_nghl", body)
        self.assertNotIn("Call gpu_launch_field_skyrme_d1s_no_pair_compact(c_nghl", body)
        self.assertGreaterEqual(body.count("success=field_scalars_sync_success"), 4)
        self.assertGreaterEqual(body.count("success=shadow_field_scalars_sync_success"), 2)
        self.assertGreaterEqual(body.count("field_commit_status = gpu_default_stream_synchronize_checked()"), 2)
        self.assertIn("pack_commit_status = gpu_default_stream_synchronize_checked()", body)
        self.assertIn("pack_geometry.async_sync", body)
        self.assertIn("'blocking_field_completion_failed'", body)
        self.assertIn("'tail_field_completion_failed'", body)
        self.assertIn("'pack_geometry_async_completion_failed'", body)
        self.assertIn("'pack_geometry_generation_changed'", body)

    def test_gogny_authority_requires_a_completed_producer(self) -> None:
        gamdel_body = subroutine(self.solver, "gamdel")
        finite_field_body = subroutine(self.gogny, "gamdel_gogny")
        expect_body = subroutine(self.solver, "expect")
        self.assertIn("field_commit_status = gpu_default_stream_synchronize_checked()", gamdel_body)
        pack_sync = gamdel_body.index("pack_commit_status = gpu_default_stream_synchronize_checked()")
        pack_recheck = gamdel_body.index("gpu_state_pack_geometry_generation_matches", pack_sync)
        self.assertLess(pack_sync, pack_recheck)
        self.assertNotIn(
            "If(WoodsSaxon .And. finite_range) gogny_fields_device_authoritative = .True.",
            gamdel_body,
        )
        field_sync = finite_field_body.index("gogny_sync_status = gpu_default_stream_synchronize_checked()")
        field_commit = finite_field_body.index(
            "Call gpu_state_commit_gogny_field_publication(", field_sync
        )
        field_publication = finite_field_body.index(
            "gogny_fields_device_authoritative = gpu_state_gogny_field_publication_is_current()",
            field_commit,
        )
        self.assertLess(field_sync, field_commit)
        self.assertLess(field_commit, field_publication)
        shadow = finite_field_body.rsplit("If(gogny_gpu_shadow) Then", 1)[1].split(
            "Else", 1
        )[0]
        self.assertIn("gpu_state_abort_gogny_field_publication", shadow)
        self.assertNotIn("gpu_state_commit_gogny_field_publication", shadow)
        self.assertNotIn("gogny_fields_device_authoritative = C_Associated(d_gamma_g_dir)", expect_body)
        self.assertIn("Call gamdel_gogny(gogny_final_field_success)", expect_body)
        self.assertIn("(.Not. gogny_final_field_success) .Or. (.Not. gogny_fields_device_authoritative)", expect_body)


if __name__ == "__main__":
    unittest.main()
