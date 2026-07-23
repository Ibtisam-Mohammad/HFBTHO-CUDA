#!/usr/bin/env python3
"""Focused source contracts for the default-off HFB1029 icou=2 owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1029_ICOUP2_COULOMB_GPU"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


def fortran_subroutine(text: str, name: str) -> str:
    match = re.search(
        rf"(?ims)^\s*Subroutine\s+{re.escape(name)}\b.*?"
        rf"^\s*End\s+Subroutine\s+{re.escape(name)}\b",
        text,
    )
    if match is None:
        raise AssertionError(f"missing subroutine {name}")
    return match.group(0)


class HFB1029Icoup2CoulombOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.state = source("hfbtho_gpu_state.f90")
        cls.densit = source("hfbtho_densit_gpu.f90")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.cuda = source("hfbtho_gpu_reductions.cu")
        cls.endpoint = cls.cuda.split(
            'extern "C" int gpu_hfb1029_icou2_coulomb_checked(', 1
        )[1].split(
            "__global__ static void k_hfb1048_projection_coulomb_ordered(", 1
        )[0]

    def test_switch_is_source_default_registry_owned_and_cpu_clamped(self) -> None:
        init = fortran_subroutine(
            self.utilities, "init_hfb1029_icou2_coulomb_gpu"
        )
        self.assertIn("hfb1029_icou2_coulomb_gpu_enabled = .False.", init)
        self.assertIn("#if defined(USE_GPU) && (USE_GPU == 1)", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(f"'{ENV_NAME}'", init)
        self.assertIn(f"'{ENV_NAME}', .True.", init)
        accessor = self.utilities.split(
            "Logical Function hfb1029_icou2_coulomb_gpu_is_enabled()", 1
        )[1].split(
            "End Function hfb1029_icou2_coulomb_gpu_is_enabled", 1
        )[0]
        self.assertIn("hfbtho_gpu_build_enabled .And.", accessor)
        explicit = self.utilities.split(
            "Logical Function hfb1029_icou2_coulomb_gpu_is_explicit()", 1
        )[1].split(
            "End Function hfb1029_icou2_coulomb_gpu_is_explicit", 1
        )[0]
        self.assertIn("hfb1029_icou2_coulomb_gpu_explicit", explicit)
        request = self.solver.split(
            "hfb1029_requested = hfb1029_requested .And.", 1
        )[1].split("hfb1029_icou2_coulomb_gpu_active =", 1)[0]
        for token in (
            "hfb1027_scientific_envelope",
            "hfb1028_scientific_envelope",
            "hfb1035_scientific_envelope",
            "hfb1029_explicit_request",
        ):
            self.assertIn(token, request)
        cpu_clamp = self.solver.split(
            "hfb1028_finite_temperature_densit_gpu_active = .False.", 1
        )[1].split("#endif", 1)[0]
        self.assertIn("hfb1029_requested = .False.", cpu_clamp)
        self.assertIn("hfb1029_icou2_coulomb_gpu_active = .False.", cpu_clamp)

        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"][ENV_NAME]
        self.assertEqual(registry["status"], "promoted-branch-limited")
        self.assertEqual(registry["owner"], "source-default-opt-out")
        policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]
        matches = [r for r in policy if r["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "promoted-branch-limited")

    def test_checked_abi_returns_status_and_cpu_stub_is_generated(self) -> None:
        binding = self.bridge.split(
            "Integer(C_Int) Function gpu_hfb1029_icou2_coulomb_checked", 1
        )[1].split("End Function gpu_hfb1029_icou2_coulomb_checked", 1)[0]
        for token in (
            'Bind(C, Name="gpu_hfb1029_icou2_coulomb_checked")',
            "Integer(C_Long_Long), Value :: density_generation, density_lineage",
            "Integer(C_Int), Intent(Out) :: cache_rebuilt",
            "Real(C_Double), Intent(Out) :: h_cou(*)",
        ):
            self.assertIn(token, binding)
        abi = source("hfbtho_gpu_abi.inc")
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_hfb1029_icou2_coulomb_checked,", abi
        )

    def test_vc_cache_has_exact_full_fingerprint_and_owned_geometry(self) -> None:
        cache = self.cuda.split(
            "static double* d_hfb1029_vc", 1
        )[1].split('extern "C" int gpu_hfb1029_icou2_coulomb_checked(', 1)[0]
        for token in (
            "d_hfb1029_fh",
            "d_hfb1029_fl",
            "d_hfb1029_wdcor",
            "hfb1029_storage_nghl",
            "hfb1029_storage_nleg",
            "hfb1029_fingerprint_parity",
            "hfb1029_fingerprint_source_mode",
            "hfb1029_fingerprint_chargee2",
            "memcmp(h_hfb1029_xleg, h_xleg",
            "memcmp(h_hfb1029_wleg, h_wleg",
            "memcmp(h_hfb1029_fh, h_fh",
            "memcmp(h_hfb1029_fl, h_fl",
            "memcmp(h_hfb1029_wdcor, h_wdcor",
        ):
            self.assertIn(token, cache)
        for label in ("xleg", "wleg", "fh", "fl", "wdcor"):
            self.assertIn(f'"hfb1029.coulomb.{label}"', self.endpoint)
        self.assertIn(
            "d_hfb1029_fh, d_hfb1029_fl, d_hfb1029_wdcor, d_hfb1029_vc",
            self.endpoint,
        )

    def test_publications_are_transactional_and_generation_lineage_keyed(self) -> None:
        self.assertNotIn("iiter", self.endpoint)
        for token in (
            "hfb1029_result_density_generation == density_generation",
            "hfb1029_result_density_lineage == density_lineage",
            "hfb1029_invalidate_vc_and_result();",
            "hfb1029_invalidate_result();",
            "hfb1029_result_valid = true;",
        ):
            self.assertIn(token, self.endpoint)
        sync = self.endpoint.index("gpu_default_stream_synchronize_checked()")
        publish_vc = self.endpoint.index("hfb1029_publish_fingerprint(")
        self.assertLess(sync, publish_vc)
        d2h = self.endpoint.index("cudaMemcpyAsync(h_cou")
        publish_result = self.endpoint.rindex("hfb1029_result_valid = true;")
        self.assertLess(d2h, publish_result)
        self.assertIn("hfb1029_values_are_finite(h_cou, nghl)", self.endpoint)
        for name in ("h_xleg", "h_wleg", "h_fh", "h_fl", "h_wdcor"):
            self.assertIn(f"hfb1029_values_are_finite({name}", self.endpoint)

    def test_every_mutating_cuda_boundary_has_status_and_fault_injection(self) -> None:
        transaction = self.cuda.split(
            "static int hfb1029_ensure_storage_checked", 1
        )[1].split("static int next_power_of_two_int", 1)[0]
        for stage in (
            "coulomb.allocation",
            "coulomb.h2d",
            "coulomb.memset",
            "coulomb.launch",
            "coulomb.async_sync",
            "coulomb.d2h",
            "coulomb.d2h_async_sync",
        ):
            self.assertIn(f'"{stage}"', transaction)
        for operation in (
            "cudaMalloc",
            "cudaMemcpy(",
            "cudaMemset",
            "cudaGetLastError",
            "gpu_default_stream_synchronize_checked",
            "cudaMemcpyAsync(h_cou",
        ):
            self.assertIn(operation, transaction)
        for status in range(-14, 0):
            self.assertRegex(transaction, rf"return\s+{status}\s*;")

    def test_solver_requires_exact_density_root_and_only_copies_cou_back(self) -> None:
        owner = self.solver.split(
            "If(hfb1029_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("Else If(icou2_device_coulomb_active) Then", 1)[0]
        for token in (
            "hfb1027_pairing_regularization_densit_gpu_active",
            "hfb1028_finite_temperature_densit_gpu_active",
            "hfb1035_lipkin_nogami_densit_gpu_active",
            "gpu_state_density_publication_is_current",
            "density_attempt_generation",
            "qp_publication_lineage",
            "C_Associated(d_ro_persist)",
            "get_densit_host_mirror_mode() == densit_host_mirror_full",
            "gpu_hfb1029_icou2_coulomb_checked",
        ):
            self.assertIn(token, owner)
        self.assertIn("cudaMemcpyAsync(h_cou", self.endpoint)
        d2h_calls = re.findall(
            r"cudaMemcpyAsync\(([^,]+),[^;]+cudaMemcpyDeviceToHost", self.endpoint
        )
        self.assertEqual(d2h_calls, ["h_cou"])

    def test_lipkin_nogami_density_is_an_explicit_companion_mode(self) -> None:
        envelope = self.solver.split(
            "hfb1029_scientific_envelope =", 1
        )[1].split("non_d1s_builtin_force_cpu_boundary =", 1)[0]
        for token in (
            "hfb1035_scientific_envelope",
            "hfb1029_source_mode = 1035_C_Int",
            "hfb1035_lipkin_nogami_densit_gpu_active",
        ):
            self.assertIn(token, envelope)

        owner = self.solver.split(
            "If(hfb1029_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("Else If(icou2_device_coulomb_active) Then", 1)[0]
        self.assertIn(
            "hfb1035_lipkin_nogami_densit_gpu_active", owner
        )
        for token in (
            "source_mode != 1027 && source_mode != 1028 &&",
            "source_mode != 1035 && source_mode != 1047",
        ):
            self.assertIn(token, self.endpoint)

    def test_single_authoritative_audit_and_fail_closed_fallback(self) -> None:
        owner = self.solver.split(
            "If(hfb1029_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("Else If(icou2_device_coulomb_active) Then", 1)[0]
        self.assertEqual(owner.count("gpu_runtime_audit_stage_event('coulomb'"), 1)
        self.assertIn("phase_name='skyrme_icou2_coulomb'", owner)
        self.assertIn("lineage=qp_publication_lineage", owner)
        self.assertIn("'[HFB1029_ICOUP2_COULOMB_GPU]'", owner)
        self.assertIn("gpu_runtime_policy_report_stage_fallback('coulomb'", owner)
        self.assertIn("hfb1029_host_density_valid", owner)
        self.assertIn("If(hfb1029_fallback_must_stop) Then", owner)
        self.assertIn("hfb1029_runtime_disabled = .True.", owner)
        self.assertIn("Call coulom()", owner)

    def test_density_publication_binds_and_checks_exact_qp_source(self) -> None:
        begin = fortran_subroutine(
            self.state, "gpu_state_begin_density_publication"
        )
        for token in (
            "source_qp_generation",
            "source_qp_lineage",
            "source_qp_stage",
            "gpu_state_density_qp_source_is_current",
            "density_inflight_qp_generation = source_qp_generation",
            "density_inflight_qp_lineage = source_qp_lineage",
            "density_inflight_qp_stage = source_qp_stage",
        ):
            self.assertIn(token, begin)

        source_check = self.state.split(
            "Logical Function gpu_state_density_qp_source_is_current", 1
        )[1].split(
            "End Function gpu_state_density_qp_source_is_current", 1
        )[0]
        for token in (
            "qp_generation_published == expected_generation",
            "qp_published_lineage_epoch == expected_lineage",
            "qp_lineage_epoch == expected_lineage",
            "qp_published_iteration == expected_iteration",
            "qp_published_stage == expected_stage",
        ):
            self.assertIn(token, source_check)

        commit = fortran_subroutine(
            self.state, "gpu_state_commit_density_publication"
        )
        self.assertIn("If(density_inflight_qp_source_bound) Then", commit)
        self.assertIn("gpu_state_density_qp_source_is_current", commit)
        self.assertIn(
            "density_published_qp_lineage = density_inflight_qp_lineage",
            commit,
        )

        current = self.state.split(
            "Logical Function gpu_state_density_publication_is_current", 1
        )[1].split(
            "End Function gpu_state_density_publication_is_current", 1
        )[0]
        for token in (
            "expected_qp_generation",
            "expected_qp_lineage",
            "expected_qp_stage",
            "density_published_qp_generation /= expected_qp_generation",
            "density_published_qp_lineage /= expected_qp_lineage",
            "density_published_qp_stage /= expected_qp_stage",
        ):
            self.assertIn(token, current)

        density_call = self.densit.split(
            "Call gpu_state_begin_density_publication(iiter, density_generation", 1
        )[1].split("Call gpu_runtime_audit_stage_event", 1)[0]
        self.assertIn("source_qp_generation=qp_generation", density_call)
        self.assertIn("source_qp_lineage=qp_lineage", density_call)
        self.assertIn("source_qp_stage=qp_stage", density_call)
        self.assertIn("density_qp_source_binding_rejected", density_call)

        owner = self.solver.split(
            "If(hfb1029_requested .And. gpu_runtime_policy_allows_gpu()", 1
        )[1].split("Else If(icou2_device_coulomb_active) Then", 1)[0]
        self.assertIn(
            "expected_qp_generation=qp_publication_generation", owner
        )
        self.assertIn("expected_qp_lineage=qp_publication_lineage", owner)
        self.assertIn("expected_qp_stage=qp_expected_stage", owner)

    def test_scratch_finalize_checked_releases_every_hfb1029_cache(self) -> None:
        release = self.cuda.split(
            "static bool hfb1029_release_storage_checked()", 1
        )[1].split("static int hfb1029_ensure_storage_checked", 1)[0]
        for name in (
            "d_hfb1029_vc",
            "d_hfb1029_cou",
            "d_hfb1029_xleg",
            "d_hfb1029_wleg",
            "d_hfb1029_leg_y1",
            "d_hfb1029_leg_weight",
            "d_hfb1029_fh",
            "d_hfb1029_fl",
            "d_hfb1029_wdcor",
        ):
            self.assertIn(f"hfb1029_device_free_checked(&{name})", release)
        for name in (
            "h_hfb1029_xleg",
            "h_hfb1029_wleg",
            "h_hfb1029_fh",
            "h_hfb1029_fl",
            "h_hfb1029_wdcor",
        ):
            self.assertIn(f"free({name})", release)
            self.assertIn(f"{name} = nullptr", release)
        for token in (
            "hfb1029_storage_nghl = -1",
            "hfb1029_storage_nleg = -1",
            "hfb1029_fingerprint_parity = -1",
            "hfb1029_fingerprint_source_mode = -1",
            "hfb1029_invalidate_vc_and_result()",
            "return free_ok",
        ):
            self.assertIn(token, release)

        finalize = self.cuda.split(
            "void gpu_reductions_scratch_finalize()", 1
        )[1].split("long long gpu_qp_last_bound_zero_temp_last_copy_bytes", 1)[0]
        self.assertIn("if (!hfb1029_release_storage_checked())", finalize)
        self.assertIn("HFB1029 Coulomb cache finalize cudaFree failed", finalize)

    def test_failed_hfb1029_transfers_emit_labeled_error_events(self) -> None:
        self.assertIn(
            'extern "C" void gpu_transfer_audit_record_error_labeled_c(',
            self.cuda,
        )
        helper = self.cuda.split(
            "static void hfb1029_transfer_audit_error_c", 1
        )[1].split("static bool gpu_prepare_expect_local_scalars_cached", 1)[0]
        self.assertIn("gpu_transfer_audit_record_error_labeled_c(", helper)
        self.assertIn('"proton", 6, generation', helper)
        self.assertIn("[GPU_AUDIT] ERROR", helper)

        # Five H2D packets each have injected/native error exits; the sole D2H
        # packet has injected, enqueue, and completion error exits.
        self.assertEqual(
            self.endpoint.count("hfb1029_transfer_audit_error_c("), 13
        )
        for label in ("xleg", "wleg", "fh", "fl", "wdcor", "cou"):
            self.assertGreaterEqual(
                self.endpoint.count(f'"hfb1029.coulomb.{label}"'), 3
            )
        for reason in (
            "fault_injected_h2d",
            "cuda_memcpy_failed",
            "fault_injected_d2h",
            "cuda_memcpy_enqueue_failed",
            "fault_injected_d2h_completion",
            "cuda_memcpy_completion_failed",
        ):
            self.assertIn(reason, self.endpoint)


if __name__ == "__main__":
    unittest.main()
