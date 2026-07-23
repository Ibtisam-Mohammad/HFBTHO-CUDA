#!/usr/bin/env python3
"""Focused source-contract tests for fail-closed GPU publications."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"


def read_source(name: str) -> str:
    return (SRC / name).read_text(encoding="utf-8", errors="ignore")


def fortran_calls(source: str, routine: str) -> list[str]:
    """Return complete CALL statements, including continuation lines."""

    calls: list[str] = []
    pattern = re.compile(rf"\bCall\s+{re.escape(routine)}\s*\(", re.IGNORECASE)
    for match in pattern.finditer(source):
        depth = 0
        quote: str | None = None
        index = match.end() - 1
        while index < len(source):
            char = source[index]
            if quote is not None:
                if char == quote:
                    if index + 1 < len(source) and source[index + 1] == quote:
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
                    calls.append(source[match.start() : index + 1])
                    break
            index += 1
        else:
            raise AssertionError(f"unterminated call to {routine}")
    return calls


class FailClosedGpuPublicationTests(unittest.TestCase):
    def test_checked_allocators_cleanup_failed_initialization_and_keep_void_abi(self) -> None:
        kernels = read_source("hfbtho_gpu_kernels.cu")
        bridge = read_source("hfbtho_gpu_bridge.f90")

        for kind, wrapper in (("matrices", "rows, cols, ptr"), ("integers", "size, ptr")):
            with self.subTest(kind=kind):
                checked = kernels.split(f"int gpu_allocate_{kind}_checked", 1)[1].split(
                    f"void gpu_allocate_{kind}", 1
                )[0]
                self.assertIn("cudaMemset(allocation, 0,", checked)
                memset_failure = checked.split("if (err != cudaSuccess)", 2)[2]
                self.assertIn("cudaFree(allocation)", memset_failure)
                self.assertIn("*ptr = NULL;", memset_failure)
                self.assertIn("return 0;", memset_failure)
                self.assertIn(f"(void)gpu_allocate_{kind}_checked({wrapper});", kernels)
                self.assertIn(f"Function gpu_allocate_{kind}_checked", bridge)

    def test_finite_range_field_allocation_is_one_six_buffer_transaction(self) -> None:
        gogny = read_source("hfbtho_gogny.f90")
        body = gogny.split("Subroutine allocate_fr(success)", 1)[1].split(
            "End Subroutine allocate_fr", 1
        )[0]
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertIn("If(gpu_runtime_policy_allows_gpu()) Then", body)
        self.assertIn("Else\n       ! Runtime policy-off", body)
        self.assertEqual(body.count("gpu_allocate_matrices_checked("), 6)
        for pointer in (
            "d_gamma_g_dir",
            "d_gamma_g_exc",
            "d_delta_g_dir",
            "d_coulf_g_dir",
            "d_coulf_g_exc",
            "d_coulf_d_dir",
        ):
            with self.subTest(pointer=pointer):
                self.assertIn(f"{pointer} = next_{pointer[2:]}", body)
                self.assertIn(f"{pointer} = C_NULL_PTR", body)
        commit = body.index("d_gamma_g_dir = next_gamma_g_dir")
        last_allocate = body.rindex("gpu_allocate_matrices_checked(")
        self.assertLess(last_allocate, commit)
        self.assertLess(commit, body.index("success = .True.", commit))
        invalidate = body.index("gogny_fields_device_authoritative = .False.")
        host_mutation = body.index("If(Allocated(gamma_g_dir)) Deallocate")
        self.assertLess(invalidate, host_mutation)
        self.assertEqual(
            body.count("C_CHAR_'gogny.allocation'//C_NULL_CHAR"),
            6,
        )

    def test_gogny_constants_publish_only_after_checked_copy_cache_and_sync(self) -> None:
        gogny = read_source("hfbtho_gogny.f90")
        body = gogny.split("Subroutine gpu_copy_gogny_constants(success)", 1)[1].split(
            "End Subroutine gpu_copy_gogny_constants", 1
        )[0]
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertIn("If(.Not. gpu_runtime_policy_allows_gpu()) Then", body)
        mutation = body.index("If(block_residual_broyden_constant_reseed")
        invalidate = body.index("gogny_gpu_constants_copied_revision = -1", body.index("! Invalidate"))
        self.assertLess(invalidate, mutation)
        self.assertIn("gpu_replace_gogny_integer_constant", body)
        self.assertIn("gpu_replace_gogny_real_constant", body)
        force_cache = body.rindex("gpu_prepare_gogny_force_constants")
        sync = body.rindex("gpu_default_stream_synchronize_checked")
        publish = body.rindex("gogny_gpu_constants_copied_revision = gogny_gpu_constants_host_revision")
        success = body.rindex("success = .True.")
        self.assertLess(force_cache, sync)
        self.assertLess(sync, publish)
        self.assertLess(publish, success)

        matrix_elements = gogny.split("Subroutine gogny_matrix_elements()", 1)[1].split(
            "End Subroutine gogny_matrix_elements", 1
        )[0]
        self.assertNotIn("Call gpu_copy_gogny_constants", matrix_elements)

    def test_every_gogny_setup_publication_observes_required_success(self) -> None:
        combined = read_source("hfbtho_solver.f90") + read_source("hfbtho_gogny.f90")
        calls = fortran_calls(combined, "gpu_copy_gogny_constants")
        self.assertGreater(len(calls), 0)
        for call in calls:
            with self.subTest(call=call):
                self.assertRegex(call, r"(?i)success")

        allocation_calls = fortran_calls(combined, "allocate_fr")
        self.assertEqual(len(allocation_calls), 3)
        for call in allocation_calls:
            with self.subTest(call=call):
                self.assertIn("field_allocation_success", call)

    def test_every_host_qp_publication_observes_the_success_result(self) -> None:
        calls: list[str] = []
        for name in ("hfbtho_solver.f90", "hfbtho_densit_gpu.f90"):
            calls.extend(fortran_calls(read_source(name), "gpu_state_sync_qp_host_to_device"))

        self.assertGreater(len(calls), 0)
        for call in calls:
            with self.subTest(call=call.splitlines()[0].strip()):
                self.assertRegex(call, r"(?i)\bsuccess\s*=")

    def test_qp_state_invalidates_before_copy_and_publishes_after_checks(self) -> None:
        state = read_source("hfbtho_gpu_state.f90")
        body = state.split("Subroutine gpu_state_sync_qp_host_to_device", 1)[1].split(
            "End Subroutine gpu_state_sync_qp_host_to_device", 1
        )[0]

        invalidate = body.index("qp_ready(it) = .False.")
        first_copy = body.index("gpu_copy_matrix_h2d_checked")
        publish = body.index("qp_ready(it) = .True.")
        success = body.index("success = .True.")
        self.assertLess(invalidate, first_copy)
        self.assertLess(first_copy, publish)
        self.assertLess(publish, success)
        self.assertIn("If (copy_status /= 1_C_INT) Return", body)
        self.assertIn("qp_host_publish_epoch(it) = -1_ipr", body[:first_copy])
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertNotIn("Optional :: success", body)

    def test_every_qp_metadata_publication_is_checked(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        calls = fortran_calls(solver, "gpu_state_sync_qp_metadata_host_to_device")

        # The final HFB655 packet is a fourth metadata-only publication: its
        # V/U amplitudes are already authoritative on the device, while the
        # compact Kpwi/Kqp/f_T metadata still needs a checked publication.
        self.assertEqual(len(calls), 4)
        for call in calls:
            with self.subTest(call=call.splitlines()[0].strip()):
                self.assertRegex(call, r"(?i)\bsuccess\s*=")

        state = read_source("hfbtho_gpu_state.f90")
        body = state.split("Subroutine gpu_state_sync_qp_metadata_host_to_device", 1)[1].split(
            "End Subroutine gpu_state_sync_qp_metadata_host_to_device", 1
        )[0]
        invalidate = body.index("qp_ready(it) = .False.")
        integer_copy = body.index("gpu_copy_integers_h2d_checked")
        temperature_copy = body.index("gpu_copy_matrix_h2d_checked")
        commit_sync = body.index("gpu_default_stream_synchronize_checked")
        publish = body.index("qp_ready(it) = .True.")
        success = body.index("success = .True.")
        self.assertLess(invalidate, integer_copy)
        self.assertLess(invalidate, temperature_copy)
        self.assertLess(integer_copy, commit_sync)
        self.assertLess(temperature_copy, commit_sync)
        self.assertLess(commit_sync, publish)
        self.assertLess(publish, success)
        self.assertIn("Else If (struct_pair_status /= 1_C_INT) Then", body)
        self.assertIn("Logical, Intent(Out) :: success", body)

    def test_rkak_host_publication_commits_only_after_checked_completion(self) -> None:
        state = read_source("hfbtho_gpu_state.f90")
        body = state.split("Subroutine gpu_state_sync_rkak_host_to_device", 1)[1].split(
            "End Subroutine gpu_state_sync_rkak_host_to_device", 1
        )[0]
        invalidate = body.index("Call gpu_state_mark_rkak_dirty()")
        begin = body.index("Call gpu_state_begin_rkak_publication")
        first_copy = body.index("gpu_copy_matrix_h2d_checked")
        sync = body.index("gpu_default_stream_synchronize_checked")
        neutron = body.index("gpu_rkak_species_neutron")
        proton = body.index("gpu_rkak_species_proton")
        publish = body.index("Call gpu_state_commit_rkak_publication")
        abort = body.index("Call gpu_state_abort_rkak_publication")
        self.assertLess(invalidate, begin)
        self.assertLess(begin, first_copy)
        self.assertLess(invalidate, first_copy)
        self.assertLess(first_copy, sync)
        self.assertLess(sync, neutron)
        self.assertLess(neutron, proton)
        self.assertLess(proton, publish)
        self.assertLess(publish, abort)
        self.assertIn("Logical, Intent(Out) :: success", body)
        self.assertNotIn("Optional :: success", body)

        calls: list[str] = []
        for name in ("hfbtho_solver.f90", "hfbtho_gogny.f90"):
            calls.extend(fortran_calls(read_source(name), "gpu_state_sync_rkak_host_to_device"))
        # Eight established publications, the validation-only constrained WEL
        # restart rehydration, HFB1033's exact-stage run-000009 bootstrap, and
        # HFB1030's run-000016 LN pack publication. Keep this inventory exact
        # so a new host publication cannot bypass the checked endpoint.
        self.assertEqual(len(calls), 11)
        for publication in calls:
            with self.subTest(call=publication.splitlines()[0].strip()):
                self.assertRegex(publication, r"(?i)\bsuccess\s*=")

        restart_publications = [
            publication
            for publication in calls
            if "'wel.constrained_restart_rehydrate'" in publication
        ]
        self.assertEqual(len(restart_publications), 1)
        exact_field_publications = [
            publication
            for publication in calls
            if "'hfb1033.exact_field_rkak'" in publication
        ]
        self.assertEqual(len(exact_field_publications), 1)
        self.assertIn(
            "producing_stage=hfb1033_rkak_host_stage",
            exact_field_publications[0],
        )
        ln_pack_publications = [
            publication
            for publication in calls
            if "'hfb1030.ln_pack_rkak'" in publication
        ]
        self.assertEqual(len(ln_pack_publications), 1)
        self.assertIn(
            "producing_stage=gpu_rkak_stage_iteration",
            ln_pack_publications[0],
        )

        gogny = read_source("hfbtho_gogny.f90")
        call = next(
            item
            for item in fortran_calls(gogny, "gpu_state_sync_rkak_host_to_device")
            if "'gamdel_fallback'" in item
        )
        self.assertIn("success=rkak_transaction_success", call)
        restart_call = next(
            item
            for item in fortran_calls(gogny, "gpu_state_sync_rkak_host_to_device")
            if "'wel.constrained_restart_rehydrate'" in item
        )
        self.assertIn("success=rkak_transaction_success", restart_call)
        selection = gogny.index("rkak_transaction_success = .False.")
        rejection = gogny[selection:].split("If(hfb378_trace_active)", 1)[0]
        self.assertLess(rejection.index(restart_call), rejection.index("If(.Not. rkak_transaction_success) Then"))
        self.assertLess(rejection.index(call), rejection.index("If(.Not. rkak_transaction_success) Then"))
        self.assertIn("If(.Not. rkak_transaction_success) Then", rejection)
        self.assertIn("Return", rejection)

    def test_hfbdiag_rejects_failed_qp_publish_before_exposing_consumers(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        calls = fortran_calls(solver, "gpu_state_sync_qp_host_to_device")
        call = next(item for item in calls if "'hfbdiag'" in item)
        self.assertIn("success=qp_host_publish_success", call)
        call_end = solver.index(call) + len(call)
        rejection = solver[call_end:].split("If (it == 1) Then", 1)[0]
        self.assertIn("If(.Not. qp_host_publish_success) Then", rejection)
        self.assertIn("[GPU_QP_PUBLICATION_FAILED]", rejection)
        self.assertIn(
            "Call report_qp_transaction_error(iiter, it, "
            "'checked_hfbdiag_qp_publication_failed'",
            rejection,
        )
        self.assertIn("Return", rejection)

        reporter = solver.split(
            "Subroutine report_qp_transaction_error", 1
        )[1].split("End Subroutine report_qp_transaction_error", 1)[0]
        self.assertIn("ierror_flag = ierror_flag + 1", reporter)
        self.assertIn("ierror_info(ierror_flag)", reporter)

    def test_blocking_qp_publication_rejects_before_scientific_consumers(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        start = solver.index(
            "If(block_hfbdiag_wel_device_proton_qp_sync"
        )
        body = solver[start:].split("#endif", 1)[0]
        calls = [
            call
            for name in (
                "gpu_state_sync_qp_metadata_host_to_device",
                "gpu_state_sync_qp_host_to_device",
            )
            for call in fortran_calls(body, name)
        ]
        self.assertEqual(len(calls), 2)
        for call in calls:
            self.assertRegex(call, r"(?i)\bsuccess\s*=\s*qp_host_publish_success")
        guard = body.index("If(.Not. qp_host_publish_success) Then")
        rejection_return = body.index("Return", guard)
        publish_mask = body.index("qp_produced_device_component_mask", guard)
        trace_consumer = body.index("[BLOCK_DEVICE_DENSITY_PROTON_SYNC]", guard)
        self.assertLess(guard, rejection_return)
        self.assertLess(rejection_return, publish_mask)
        self.assertLess(rejection_return, trace_consumer)

    def test_thermal_qp_publication_rejects_before_alias_or_consumer(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        start = solver.index(
            "If(thermal_rkak_device_build_enabled_local .And. "
            "(.Not. use_device_hfb_build)) Then"
        )
        body = solver[start:].split("#endif", 1)[0]
        calls = fortran_calls(body, "gpu_state_sync_qp_host_to_device")
        self.assertEqual(len(calls), 4)
        for call in calls:
            self.assertRegex(call, r"(?i)\bsuccess\s*=\s*qp_host_publish_success")
        last_call = max(body.index(call) + len(call) for call in calls)
        guard = body.index("If(.Not. qp_host_publish_success) Then", last_call)
        rejection_return = body.index("Return", guard)
        first_alias = body.index("d_RVqp_shadow =", guard)
        publish_mask = body.index("qp_produced_device_component_mask", guard)
        self.assertLess(last_call, guard)
        self.assertLess(guard, rejection_return)
        self.assertLess(rejection_return, first_alias)
        self.assertLess(first_alias, publish_mask)

    def test_gogny_field_authority_is_a_checked_transaction(self) -> None:
        gogny = read_source("hfbtho_gogny.f90")
        body = gogny.split(
            "Subroutine gamdel_gogny(success, force_cpu_diagnostic)", 1
        )[1].split(
            "End Subroutine gamdel_gogny", 1
        )[0]

        invalidate = body.index("Call gpu_state_mark_gogny_fields_dirty()")
        force_cache = body.index("gogny_force_cache_status = gpu_prepare_gogny_force_constants")
        begin = body.index("Call gpu_state_begin_gogny_field_publication(")
        zero = body.index("gpu_zero_gogny_fields_checked")
        launch = body.index("Call gpu_launch_gogny_kernel")
        pack = body.index("gpu_pack_brout_checked")
        sync = body.index("gogny_sync_status = gpu_default_stream_synchronize_checked()")
        commit = body.index("Call gpu_state_commit_gogny_field_publication(", sync)
        publish = body.index(
            "gogny_fields_device_authoritative = gpu_state_gogny_field_publication_is_current()",
            commit,
        )

        self.assertLess(invalidate, force_cache)
        self.assertLess(force_cache, begin)
        self.assertLess(begin, zero)
        self.assertLess(zero, launch)
        self.assertLess(launch, pack)
        self.assertLess(pack, sync)
        self.assertLess(sync, commit)
        self.assertLess(commit, publish)
        for status in (
            "gogny_force_cache_status == 0_C_Int",
            "gogny_zero_status /= 1_C_Int",
            "gogny_launch_status /= 1_C_Int",
            "gogny_pack_status /= 1_C_Int",
            "gogny_sync_status /= 1_C_Int",
        ):
            with self.subTest(status=status):
                rejection = body.split(f"If({status}) Then", 1)[1].split("End If", 1)[0]
                self.assertIn("Return", rejection)
        for failure in (
            "gogny_zero_status /= 1_C_Int",
            "gogny_launch_status /= 1_C_Int",
            "gogny_pack_status /= 1_C_Int",
            "gogny_sync_status /= 1_C_Int",
        ):
            with self.subTest(abort=failure):
                rejection = body.split(f"If({failure}) Then", 1)[1].split("End If", 1)[0]
                self.assertIn("gpu_state_abort_gogny_field_publication", rejection)
        self.assertEqual(
            body.count(
                "gogny_fields_device_authoritative = gpu_state_gogny_field_publication_is_current()"
            ),
            1,
        )

    def test_cuda_gogny_helpers_expose_launch_and_completion_status(self) -> None:
        kernels = read_source("hfbtho_gpu_kernels.cu")
        bridge = read_source("hfbtho_gpu_bridge.f90")
        launch = kernels.split("void gpu_launch_gogny_kernel(", 1)[1].split(
            "// PACK BROUT KERNEL", 1
        )[0]

        self.assertIn("*launch_status = 0;", launch)
        self.assertEqual(launch.count("*launch_status = 1;"), 3)
        self.assertIn("int gpu_zero_gogny_fields_checked", kernels)
        self.assertIn("int gpu_pack_brout_checked", kernels)
        self.assertIn("int gpu_default_stream_synchronize_checked", kernels)
        for symbol in (
            "gpu_zero_gogny_fields_checked",
            "gpu_pack_brout_checked",
            "gpu_default_stream_synchronize_checked",
        ):
            with self.subTest(symbol=symbol):
                self.assertIn(f"Function {symbol}", bridge)

    def test_local_field_launch_and_coulomb_cache_publish_checked_status(self) -> None:
        field = read_source("hfbtho_gpu_field.cu")
        reductions = read_source("hfbtho_gpu_reductions.cu")
        bridge = read_source("hfbtho_gpu_bridge.f90")

        checked_symbols = (
            "gpu_launch_field_skyrme_checked",
            "gpu_launch_field_skyrme_d1s_no_pair_compact_checked",
            "gpu_launch_field_skyrme_with_coulomb_checked",
            "gpu_launch_field_skyrme_with_coulomb_cached_checked",
            "gpu_launch_field_skyrme_with_coulomb_cached_zero_hartree_checked",
            "gpu_launch_field_skyrme_with_device_coulomb_zero_hartree_checked",
        )
        for symbol in checked_symbols:
            with self.subTest(symbol=symbol):
                self.assertIn(f"int {symbol}(", field)
                self.assertIn(f'Name="{symbol}"', bridge)

        launch = field.split("static int gpu_launch_field_skyrme_internal_checked(", 1)[1].split(
            "#define HFBTHO_FIELD_INPUT_ARGUMENTS", 1
        )[0]
        self.assertIn('gpu_transaction_fault_should_fail("field.launch")', launch)
        self.assertIn("cudaGetLastError()", launch)
        self.assertIn("return 0;", launch)
        self.assertIn("return 1;", launch)

        cache = reductions.split("static int gpu_coulomb_cache_sync_labeled_checked(", 1)[1].split(
            "static int gpu_coulomb_cache_sync_cou_only_labeled_checked", 1
        )[0]
        invalidate = cache.index("gpu_coulomb_cache_invalidate();")
        first_copy = cache.index("cudaMemcpy(")
        sync = cache.index("cudaStreamSynchronize(0)")
        publish = cache.index("coulomb_cache_valid = true;")
        self.assertLess(invalidate, first_copy)
        self.assertLess(first_copy, sync)
        self.assertLess(sync, publish)
        self.assertIn('gpu_transaction_fault_should_fail("field.allocation")', reductions)
        self.assertIn('gpu_transaction_fault_should_fail("field.h2d")', cache)
        self.assertIn('gpu_transaction_fault_should_fail("field.async_sync")', cache)

    def test_gamdel_work_and_brout_allocations_are_checked(self) -> None:
        gogny = read_source("hfbtho_gogny.f90")
        body = gogny.split(
            "Subroutine gamdel_gogny(success, force_cpu_diagnostic)", 1
        )[1].split(
            "End Subroutine gamdel_gogny", 1
        )[0]
        self.assertNotIn("Call gpu_allocate_matrices(", body)
        self.assertIn("stage=work_allocation status=rejected", body)
        self.assertIn("stage=brout_allocation status=rejected", body)
        self.assertIn("finite_range_field_tuple_allocation_failed", body)
        self.assertIn("resident_rkak_tuple_unavailable", body)

    def test_transaction_fault_injector_is_exact_one_shot_and_default_inert(self) -> None:
        kernels = read_source("hfbtho_gpu_kernels.cu")
        helper = kernels.split("int gpu_transaction_fault_should_fail(const char* stage)", 1)[1].split(
            "double *d_work_cached", 1
        )[0]
        self.assertIn('getenv("HFBTHO_GPU_TRANSACTION_FAULT_STAGE")', helper)
        self.assertIn('getenv("HFBTHO_GPU_TRANSACTION_FAULT_OCCURRENCE")', helper)
        self.assertIn("strcmp(stage, gpu_transaction_fault_stage) != 0", helper)
        self.assertIn("gpu_transaction_fault_consumed", helper)
        self.assertIn("gpu_transaction_fault_matching_calls !=", helper)
        self.assertIn("[GPU_TRANSACTION_FAULT]", helper)
        self.assertIn("status=injected one_shot=1", helper)
        configured = helper.index("configured_stage != NULL && configured_stage[0] != '\\0'")
        enabled = helper.index("gpu_transaction_fault_enabled = 1;")
        self.assertLess(configured, enabled)

        bridge = read_source("hfbtho_gpu_bridge.f90")
        self.assertIn("Function gpu_transaction_fault_should_fail(stage)", bridge)

    def test_transaction_fault_stages_cover_current_transfer_boundaries(self) -> None:
        state = read_source("hfbtho_gpu_state.f90")
        solver = read_source("hfbtho_solver.f90")
        gogny = read_source("hfbtho_gogny.f90")
        combined = state + solver + gogny
        for stage in (
            "qp.allocation",
            "qp.h2d",
            "qp.launch",
            "qp.async_sync",
            "qp.d2h",
            "rkak.h2d",
            "rkak.async_sync",
            "gogny.allocation",
            "gogny.h2d",
            "gogny.launch",
            "gogny.d2h",
            "gogny.async_sync",
        ):
            with self.subTest(stage=stage):
                self.assertIn(f"C_CHAR_'{stage}'//C_NULL_CHAR", combined)

    def test_gamdel_caller_rejects_failed_field_before_broyden_consumers(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        handoff = solver.split("Call gamdel_gogny(gogny_field_transaction_success)", 1)[1].split(
            "If(hfb642_host_pack_device_broyden_bridge", 1
        )[0]
        self.assertIn("If(.Not. gogny_field_transaction_success) Then", handoff)
        self.assertIn("gogny_fields_device_authoritative = .False.", handoff)
        self.assertIn("ierror_flag = ierror_flag + 1", handoff)
        self.assertIn("Return", handoff)

    def test_broad_gpu_density_dispatch_excludes_unported_pairing_and_ln(self) -> None:
        solver = read_source("hfbtho_solver.f90")
        dispatch = solver.split(
            "If(basis == 1 .And. ((n00 <= 12) .Or. densit_gpu_large_is_enabled())", 1
        )[1].split("! PRODUCTION MODE: GPU Densit Only", 1)[0]
        self.assertIn("(.Not. pairing_regularization)", dispatch)
        self.assertIn("(use_TMR_pairing == 0)", dispatch)
        self.assertIn("(kindhfb >= 0)", dispatch)


if __name__ == "__main__":
    unittest.main()
