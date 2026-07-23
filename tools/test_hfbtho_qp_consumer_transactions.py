#!/usr/bin/env python3
"""Source contracts for exact QP consumer ownership and staged recovery."""

from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOLVER = ROOT / "code" / "src" / "hfbtho_solver.f90"
DENSIT = ROOT / "code" / "src" / "hfbtho_densit_gpu.f90"


def subroutine(source: str, name: str) -> str:
    return source.split(f"Subroutine {name}", 1)[1].split(
        f"End Subroutine {name}", 1
    )[0]


class QPConsumerTransactionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.solver = SOLVER.read_text(encoding="utf-8")
        cls.densit_source = DENSIT.read_text(encoding="utf-8")
        cls.hfbdiag = subroutine(cls.solver, "hfbdiag")
        cls.expect = subroutine(cls.solver, "expect")
        cls.recovery = subroutine(
            cls.solver, "recover_constrained_qp_host_mirror"
        )
        cls.lagrange = subroutine(cls.solver, "getLagrange")
        cls.resu = subroutine(cls.solver, "resu")
        cls.densit = subroutine(cls.densit_source, "compute_densit_gpu")

    def test_inflight_hfbdiag_gates_use_exact_root_token_and_local_mask(self) -> None:
        for keyword in (
            "transaction_generation=qp_cycle_generation",
            "transaction_lineage=qp_cycle_lineage",
            "expected_iteration=iiter",
            "expected_stage=qp_producing_stage",
        ):
            self.assertGreaterEqual(self.hfbdiag.count(keyword), 6, keyword)

        final_rkak = self.hfbdiag.split(
            "hfb756_force_family_final_rkak_device_publish =", 1
        )[1].split("If(hfb756_force_family_final_rkak_device_publish)", 1)[0]
        self.assertIn("qp_produced_device_component_mask", final_rkak)
        self.assertIn("gpu_qp_component_amplitudes", final_rkak)
        self.assertIn("gpu_qp_component_structure", final_rkak)
        self.assertIn("gpu_qp_component_temperature", final_rkak)

        hfb992 = self.hfbdiag.split(
            "If(constrained_d1s_hfbdiag_qp_bridge .And. qpvec_device_sync_enabled .And. (kl > 0)", 1
        )[1].split("Then", 1)[0]
        self.assertIn("gpu_qp_component_all", hfb992)
        self.assertIn("gpu_state_qp_is_ready", hfb992)
        self.assertIn("gpu_state_qp_scalar_metadata_is_ready", hfb992)

        hfb109 = self.hfbdiag.split("[HFB109_DEVICE_ALAMBDA_GATE]", 1)[0][-2200:]
        self.assertIn("gpu_qp_component_eigenvalues", hfb109)
        self.assertIn("gpu_qp_component_scalar_pn", hfb109)
        self.assertIn("transaction_generation=qp_cycle_generation", hfb109)

    def test_expect_acquires_one_committed_iteration_or_final_token(self) -> None:
        self.assertEqual(
            self.expect.count("Call gpu_state_acquire_qp_publication"), 1
        )
        self.assertIn(
            "Merge(gpu_qp_stage_final, gpu_qp_stage_iteration, lpr)", self.expect
        )
        for keyword in (
            "expected_lineage=qp_publication_lineage",
            "expected_iteration=iiter",
            "expected_stage=qp_expected_stage",
            "expected_uv_count=",
            "expected_qp_count=",
            "exact_active_count=",
        ):
            self.assertIn(keyword, self.expect)
        self.assertIn("gpu_qp_component_all", self.expect)
        self.assertIn("gpu_qp_component_core", self.expect)
        self.assertNotIn("gpu_state_qp_host_publish_epoch_matches", self.expect)
        self.assertNotIn("gpu_state_qp_is_ready", self.expect)
        self.assertNotIn("gpu_state_qp_scalar_metadata_is_ready", self.expect)

    def test_densit_never_resizes_or_legacy_syncs_qp_storage(self) -> None:
        signature = self.densit.split("Implicit None", 1)[0]
        self.assertIn("qp_generation", signature)
        self.assertIn("qp_lineage", signature)
        self.assertIn("qp_stage", signature)
        self.assertNotIn("gpu_state_ensure_qp_capacity", self.densit)
        self.assertNotIn("gpu_state_sync_qp_host_to_device", self.densit)
        self.assertNotIn("gpu_state_qp_is_ready", self.densit)
        self.assertIn(
            "Call gpu_state_promote_qp_host_to_device_components", self.densit
        )
        self.assertIn("gpu_state_qp_host_mirror_matches", self.densit)
        self.assertIn("gpu_state_qp_device_mirror_matches", self.densit)
        self.assertIn("gpu_qp_component_density_inputs", self.densit)
        self.assertIn("exact_active_count=qp_active_count", self.densit)

    def test_amplitude_recovery_stages_revalidates_then_commits(self) -> None:
        for name in ("staged_rv_n", "staged_ru_n", "staged_rv_p", "staged_ru_p"):
            self.assertIn(name, self.recovery)
        first_copy = self.recovery.index("d_RVqpN_persist, staged_rv_n")
        barrier = self.recovery.index("gpu_default_stream_synchronize_checked()")
        first_assign = self.recovery.index("RVqpN = staged_rv_n")
        first_publish = self.recovery.index(
            "Call gpu_state_commit_qp_host_mirror_components"
        )
        clear_flags = self.recovery.index(
            "constrained_qp_host_mirror_skipped = .False."
        )
        self.assertLess(first_copy, barrier)
        self.assertLess(barrier, first_assign)
        self.assertLess(first_assign, first_publish)
        self.assertLess(first_publish, clear_flags)
        between = self.recovery[barrier:first_assign]
        self.assertIn("gpu_state_qp_device_mirror_matches", between)
        self.assertIn("expected_lineage=qp_lineage", between)
        self.assertNotIn("d_RVqpN_persist, RVqpN", self.recovery)
        self.assertNotIn("gpu_state_mark_qp_host_mirror_components", self.recovery)

    def test_getlagrange_acquires_iteration_token_and_stages_both_eval_copies(self) -> None:
        acquire = self.lagrange.split(
            "Call gpu_state_acquire_qp_publication", 1
        )[1].split(")", 1)[0]
        self.assertIn("iiter", acquire)
        self.assertNotIn("ite,", acquire)
        self.assertIn("gpu_qp_stage_iteration", acquire)
        self.assertIn("gpu_qp_component_all", self.lagrange)
        self.assertIn("gpu_qp_component_core", self.lagrange)
        self.assertNotIn("gpu_state_qp_eval_capacity_at_least", self.lagrange)
        self.assertNotIn("gpu_state_mark_qp_host_mirror_components", self.lagrange)

        n_copy = self.lagrange.index("d_qp_evalN_persist, staged_EqpN")
        p_copy = self.lagrange.index("d_qp_evalP_persist, staged_EqpP")
        barrier = self.lagrange.index("gpu_default_stream_synchronize_checked()")
        n_assign = self.lagrange.index("REqpN(1:lagrange_qp_active_count(1))")
        p_assign = self.lagrange.index("REqpP(1:lagrange_qp_active_count(2))")
        clear_flags = self.lagrange.index(
            "constrained_qp_eval_host_mirror_skipped = .False."
        )
        self.assertLess(n_copy, barrier)
        self.assertLess(p_copy, barrier)
        self.assertLess(barrier, n_assign)
        self.assertLess(barrier, p_assign)
        self.assertLess(n_assign, clear_flags)
        self.assertLess(p_assign, clear_flags)
        self.assertIn(
            "Call gpu_state_commit_qp_host_mirror_components", self.lagrange
        )

    def test_resu_proves_exact_final_host_core_before_output_consumers(self) -> None:
        commit = self.resu.index("Call gpu_state_commit_qp_publication")
        acquire = self.resu.index("Call gpu_state_acquire_qp_publication")
        host_check = self.resu.index("gpu_state_qp_host_mirror_matches", acquire)
        output = self.resu.index("Call inout(3")
        self.assertLess(commit, acquire)
        self.assertLess(acquire, host_check)
        self.assertLess(host_check, output)
        final_check = self.resu[acquire:output]
        for token in (
            "gpu_qp_component_core",
            "gpu_qp_layout_block_full_active_metadata",
            "expected_lineage=qp_final_lineage",
            "expected_iteration=iiter",
            "expected_stage=gpu_qp_stage_final",
            "expected_uv_count=",
            "expected_qp_count=",
            "exact_active_count=",
            "final_host_core_owner_missing",
        ):
            self.assertIn(token, final_check)


if __name__ == "__main__":
    unittest.main()
