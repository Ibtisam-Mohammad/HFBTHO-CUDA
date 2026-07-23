#!/usr/bin/env python3
"""Static invariants for the M0 authority and transfer-audit closeout."""

from __future__ import annotations

from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"


def fortran_subroutine(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        text,
    )
    if not match:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


def fortran_function(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*(?:\w+(?:\([^\n]*?\))?\s+)?Function\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Function\s+{re.escape(name)}\b",
        text,
    )
    if not match:
        raise AssertionError(f"missing function {name}")
    return match.group(0)


class M0AuthorityCloseoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.state = (SRC / "hfbtho_gpu_state.f90").read_text(encoding="utf-8")
        cls.solver = (SRC / "hfbtho_solver.f90").read_text(encoding="utf-8")
        cls.gogny = (SRC / "hfbtho_gogny.f90").read_text(encoding="utf-8")
        cls.densit = (SRC / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8")

    def test_final_qp_snapshot_has_all_fault_and_completion_boundaries(self) -> None:
        body = fortran_subroutine(
            self.state, "gpu_state_snapshot_final_qp_core_to_host"
        )
        for selector in (
            "qp.final_host_allocation",
            "qp.final_host_d2h",
            "qp.final_host_async_sync",
        ):
            self.assertIn(selector, body)
        self.assertIn("gpu_default_stream_synchronize_checked()", body)
        self.assertIn("gpu_state_acquire_qp_publication", body)
        self.assertIn("final_device_component_current", body)
        self.assertIn("success=.False.", body)
        self.assertIn("final_neutron_thermal_recovery_unsupported", body)
        self.assertIn("final_neutron_partial_active_recovery_unsupported", body)
        self.assertIn("final_neutron_nonidentity_kqp_unsupported", body)

    def test_host_qp_authority_does_not_require_device_storage(self) -> None:
        host = fortran_function(
            self.state, "gpu_state_qp_host_mirror_matches"
        )
        device = fortran_function(
            self.state, "gpu_state_qp_device_mirror_matches"
        )
        self.assertNotIn("gpu_state_qp_canonical_storage_matches", host)
        self.assertIn("gpu_state_qp_canonical_storage_matches", device)

    def test_final_qp_canonical_assignment_and_token_publish_are_last(self) -> None:
        body = fortran_subroutine(
            self.state, "gpu_state_snapshot_final_qp_core_to_host"
        )
        sync = body.index("gpu_default_stream_synchronize_checked()")
        revalidate = body.index("final_neutron_device_owner_changed_after_copy")
        assign = body.index("h_RVqpN = rv_n_stage")
        mask_publish = body.index("qp_published_host_component_mask = new_host_masks")
        generation_publish = body.index("qp_host_mirror_generation(1)")
        self.assertLess(sync, revalidate)
        self.assertLess(revalidate, assign)
        self.assertLess(assign, mask_publish)
        self.assertLess(mask_publish, generation_publish)

    def test_resu_recovers_exact_final_root_before_host_consumers(self) -> None:
        body = fortran_subroutine(self.solver, "resu")
        acquire = body.index("gpu_state_acquire_qp_publication")
        recover = body.index("gpu_state_snapshot_final_qp_core_to_host")
        strict_check = body.rindex("final_host_core_owner_missing")
        output_loop = body.index("#quasiparticle energies")
        self.assertLess(acquire, recover)
        self.assertLess(recover, strict_check)
        self.assertLess(strict_check, output_loop)
        self.assertIn("hfbdiag_qp_host_snapshot", body)

    def test_resu_recovers_only_when_every_missing_component_is_on_device(self) -> None:
        body = fortran_subroutine(self.solver, "resu")
        component_probe = body.index("qp_final_component_masks")
        device_probe = body.index("gpu_state_qp_device_mirror_matches", component_probe)
        availability_gate = body.index("If(.Not. qp_final_device_recovery_available)")
        recover = body.index("gpu_state_snapshot_final_qp_core_to_host", availability_gate)
        self.assertLess(component_probe, device_probe)
        self.assertLess(device_probe, availability_gate)
        self.assertLess(availability_gate, recover)

    def test_final_candidate_packet_is_derived_transactionally_from_recovered_qp(self) -> None:
        resu = fortran_subroutine(self.solver, "resu")
        strict_owner = resu.rindex("final_host_core_owner_missing")
        rebuild = resu.index("rebuild_final_blocking_candidates_from_host_qp")
        output_loop = resu.index("#quasiparticle energies")
        self.assertLess(strict_owner, rebuild)
        self.assertLess(rebuild, output_loop)
        self.assertIn("final_qp_candidate_rebuild_selected", resu)
        self.assertIn("final_qp_candidates_rebuilt", resu)

        body = fortran_subroutine(
            self.solver, "rebuild_final_blocking_candidates_from_host_qp"
        )
        validation = body.index("final_qp_candidate_rebuild_kqp_invalid")
        publish = body.index("bloblo = staged_bloblo")
        self.assertLess(validation, publish)
        for staged in (
            "staged_bloblo",
            "staged_blo123",
            "staged_blok1k2",
            "staged_bloqpdif",
            "staged_blomax",
        ):
            self.assertIn(staged, body)

    def test_qp_legacy_error_message_is_bounded_and_reason_stays_in_audit(self) -> None:
        body = fortran_subroutine(self.solver, "report_qp_transaction_error")
        self.assertIn("Trim(reason), must_stop", body)
        self.assertIn('"STOP: QP publication failed i="', body)
        self.assertNotIn('" species ",a,": ",a', body)

    def test_cpu_density_qp_recovery_error_uses_bounded_assignment(self) -> None:
        body = fortran_subroutine(
            self.solver, "recover_constrained_qp_host_mirror"
        )
        self.assertIn("ierror_info(ierror_flag) =", body)
        self.assertIn("STOP: incomplete QP host recovery:", body)
        self.assertNotIn("Write(ierror_info(ierror_flag)", body)

    def test_iteration_zero_broyden_hybrid_is_exact_and_republished(self) -> None:
        gamdel = fortran_subroutine(self.solver, "gamdel")
        predicate = gamdel.index(
            "initial_small_d1s_ws_cpu_pack_hybrid .And. used_cpu_pack_fallback"
        )
        valid_host = gamdel.index("broyden_host_state_valid", predicate)
        hybrid = gamdel.index("initial_ws_cpu_pack_bootstrap", valid_host)
        cpu_mix = gamdel.index("Call broyden_min", hybrid)
        republish = gamdel.index("'gamdel.brin_cpu_mix'", cpu_mix)
        compatible = gamdel.index("gpu_brin_publication_is_compatible", republish)
        committed = gamdel.index("initial_ws_cpu_pack_bootstrap_committed", compatible)
        self.assertLess(predicate, valid_host)
        self.assertLess(valid_host, hybrid)
        self.assertLess(hybrid, cpu_mix)
        self.assertLess(cpu_mix, republish)
        self.assertLess(republish, compatible)
        self.assertLess(compatible, committed)

    def test_iteration_zero_brin_h2d_failure_keeps_auto_host_recovery(self) -> None:
        gamdel = fortran_subroutine(self.solver, "gamdel")
        failed = gamdel.index(
            "If(initial_small_d1s_ws_broyden_hybrid .And. (.Not. brin_seed_success))"
        )
        failed_end = gamdel.index("End If", failed)
        failure_branch = gamdel[failed:failed_end]
        self.assertIn("If(brin_seed_must_stop) Return", failure_branch)
        self.assertNotIn("ierror_flag", failure_branch)
        self.assertIn(
            "If(initial_small_d1s_ws_broyden_hybrid .And. brin_seed_success)",
            gamdel[failed_end:],
        )
        publish = fortran_subroutine(
            self.solver, "gpu_brin_publish_host_transaction"
        )
        abort = publish.index("gpu_state_abort_brin_publication")
        report = publish.rindex("gpu_brin_record_transaction_failure")
        self.assertLess(abort, report)

    def test_brin_h2d_audit_is_finalized_after_checked_completion(self) -> None:
        body = fortran_subroutine(
            self.solver, "gpu_brin_publish_host_transaction"
        )
        enqueue = body.index("gpu_copy_matrix_h2d_checked")
        sync = body.index("gpu_default_stream_synchronize_checked", enqueue)
        audit = body.index("gpu_transfer_audit_end", sync)
        self.assertLess(enqueue, sync)
        self.assertLess(sync, audit)
        self.assertIn("success=operation_status == 1_C_INT", body)
        self.assertIn("failure_reason=Trim(audit_failure_reason)", body)

    def test_brin_failure_diagnostic_is_bounded(self) -> None:
        body = fortran_subroutine(
            self.solver, "gpu_brin_record_transaction_failure"
        )
        self.assertIn("ierror_info(ierror_flag) =", body)
        self.assertIn("STOP: resident Broyden failed:", body)
        self.assertNotIn("Write(ierror_info(ierror_flag)", body)

    def test_brout_failure_diagnostic_is_bounded(self) -> None:
        body = fortran_subroutine(
            self.solver, "gpu_brout_record_transaction_failure"
        )
        self.assertIn("ierror_info(ierror_flag) =", body)
        self.assertIn("STOP: resident brout failed:", body)
        self.assertNotIn("Write(ierror_info(ierror_flag)", body)

    def test_brin_and_brout_host_recovery_stage_and_audit_failures(self) -> None:
        for name, allocation_key, d2h_key in (
            ("gpu_brin_copy_to_host_transaction", "broyden.host_allocation", "broyden.d2h"),
            ("gpu_brout_copy_to_host_transaction", "brout.host_allocation", "brout.d2h"),
        ):
            with self.subTest(name=name):
                body = fortran_subroutine(self.solver, name)
                self.assertIn(allocation_key, body)
                self.assertIn("Stat=allocation_status", body)
                self.assertIn(d2h_key, body)
                if name == "gpu_brin_copy_to_host_transaction":
                    copy = body.index("gpu_get_matrix_d2h_checked")
                    sync = body.index(
                        "gpu_default_stream_synchronize_checked()", copy
                    )
                    audit = body.index("gpu_transfer_audit_end", sync)
                    self.assertLess(copy, sync)
                    self.assertLess(sync, audit)
                    self.assertIn("success=.True.", body[audit:])
                else:
                    self.assertIn("success=copy_status == 1_C_INT", body)
                self.assertIn("success=.False.", body)

    def test_gogny_constant_helpers_label_only_confirmed_copies(self) -> None:
        integer = fortran_subroutine(
            self.gogny, "gpu_replace_gogny_integer_constant"
        )
        real = fortran_subroutine(self.gogny, "gpu_replace_gogny_real_constant")
        for body in (integer, real):
            self.assertIn("audit_label", body)
            self.assertIn("success=operation_status == 1_C_Int", body)
            self.assertIn("success=.False.", body)
        for label in (
            "gogny.constants.nz",
            "gogny.constants.allibro",
            "gogny.constants.VzGogny",
            "gogny.constants.ib_zrls",
            "gogny.constants.NBlock",
            "gogny.constants.nzz",
            "gogny.constants.noo",
        ):
            self.assertIn(label, self.gogny)

    def test_density_initial_and_changed_metadata_have_checked_audit_status(self) -> None:
        for label in (
            "densit.initial.ka",
            "densit.initial.kd",
            "densit.initial.id",
            "densit.initial.ia",
            "densit.initial.ns",
        ):
            self.assertIn(label, self.densit)
        for reason in (
            "ka_h2d_failed",
            "kd_h2d_failed",
            "blocked_k0_h2d_failed",
        ):
            self.assertRegex(
                self.densit,
                rf"(?s)gpu_transfer_audit_end\(.*?{re.escape(reason)}",
            )

    def test_pack_geometry_seed_audit_is_finalized_after_completion(self) -> None:
        body = fortran_subroutine(
            self.state, "gpu_state_seed_pack_geometry_ho_from_nodes"
        )
        enqueue = body.index("gpu_seed_pack_geometry_ho_from_nodes_checked_c")
        sync = body.index("gpu_default_stream_synchronize_checked()", enqueue)
        observed = body.index("success=.True.", sync)
        self.assertLess(enqueue, sync)
        self.assertLess(sync, observed)
        self.assertIn("pack_geometry_ho_nodes_async_completion_failed", body)


if __name__ == "__main__":
    unittest.main()
