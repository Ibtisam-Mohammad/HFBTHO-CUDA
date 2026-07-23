#!/usr/bin/env python3
"""Focused source contracts for the default-off HFB1036 direct-QP Jx owner."""

from __future__ import annotations

import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1036_LIPKIN_NOGAMI_QP_JX_GPU"


class HFB1036DirectQPJxOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = (SRC / "hfbtho_utilities.f90").read_text()
        cls.bridge = (SRC / "hfbtho_gpu_bridge.f90").read_text()
        cls.densit = (SRC / "hfbtho_densit_gpu.f90").read_text()
        cls.reductions = (SRC / "hfbtho_gpu_reductions.cu").read_text()
        cls.solver = (SRC / "hfbtho_solver.f90").read_text()
        cls.switches = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"]
        cls.policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]

    def test_switch_is_default_off_and_gpu_build_clamped(self) -> None:
        init = self.utilities.split(
            "Subroutine init_hfb1036_lipkin_nogami_qp_jx_gpu()", 1
        )[1].split(
            "End Subroutine init_hfb1036_lipkin_nogami_qp_jx_gpu", 1
        )[0]
        self.assertIn(f"'{ENV_NAME}'", init)
        self.assertIn("Call load_gpu_owner_logical_env", init)
        self.assertIn(".False.", init)
        selector = self.utilities.split(
            "Logical Function hfb1036_lipkin_nogami_qp_jx_gpu_is_enabled()", 1
        )[1].split(
            "End Function hfb1036_lipkin_nogami_qp_jx_gpu_is_enabled", 1
        )[0]
        self.assertIn("hfbtho_gpu_build_enabled", selector)

    def test_bridge_consumes_resident_qp_arrays(self) -> None:
        interface = self.bridge.split(
            "Subroutine gpu_jx_from_qp_reductions", 1
        )[1].split("End Subroutine gpu_jx_from_qp_reductions", 1)[0]
        for token in (
            "d_ka",
            "d_kd",
            "d_kpwi_n",
            "d_kpwi_p",
            "d_rv_n",
            "d_ru_n",
            "d_rv_p",
            "d_ru_p",
        ):
            self.assertIn(token, interface.lower())

    def test_device_algorithm_reconstructs_vv_and_vu_in_qp_order(self) -> None:
        kernel = self.reductions.split(
            "__global__ void k_jx_qp_build_matrices", 1
        )[1].split("__global__ void k_jx_qp_build_aux", 1)[0]
        self.assertIn("for (int k = 0; k < nqp; ++k)", kernel)
        self.assertIn("d_rv[qp_base + local_row]", kernel)
        self.assertIn("d_ru[qp_base + local_col]", kernel)
        self.assertIn("value += left * right", kernel)
        self.assertNotIn("d_rk", kernel)
        self.assertNotIn("d_ak", kernel)

    def test_sparse_operator_and_final_trace_have_fixed_order(self) -> None:
        aux = self.reductions.split(
            "__global__ void k_jx_qp_build_aux", 1
        )[1].split("__global__ void k_jx_qp_trace_partials", 1)[0]
        trace = self.reductions.split(
            "__global__ void k_jx_qp_trace_merge_exact", 1
        )[1].split("__global__ void k_jx_from_rkak_reduce", 1)[0]
        partials = self.reductions.split(
            "__global__ void k_jx_qp_trace_partials", 1
        )[1].split("__global__ void k_jx_qp_trace_merge_exact", 1)[0]
        self.assertIn("d_jx_row_ptr[row]", aux)
        self.assertIn("for (int edge =", aux)
        self.assertIn("threadIdx.x != 0", trace)
        self.assertIn("for (int edge = 0; edge < nnz; ++edge)", trace)
        self.assertIn("for (long long dense = begin; dense < end; ++dense)", partials)
        self.assertIn("for (int chunk = 0; chunk < chunks_per_matrix; ++chunk)", trace)
        self.assertNotIn("atomicAdd", trace)
        self.assertNotIn("atomicAdd", partials)

    def test_publication_composes_with_hfb1035_at_consumer_boundary(self) -> None:
        self.assertIn(
            "hfb1035_lipkin_nogami_full_density_mirror_bulk_active .And. &",
            self.densit,
        )
        capture = self.densit.split(
            "Subroutine hfb1036_capture_qp_jx", 1
        )[1].split("End Subroutine hfb1036_capture_qp_jx", 1)[0]
        self.assertIn("gpu_state_density_buffers_ready()", capture)
        self.assertIn("Call gpu_jx_from_qp_reductions", capture)
        self.assertIn("Call constrained_device_jx_packet_capture", capture)
        consumer = self.solver.split(
            "! expectation value of angular momentum", 1
        )[1].split("! ATDHFB and GCM+GOA", 1)[0]
        self.assertLess(
            consumer.index("Call hfb1036_capture_qp_jx()"),
            consumer.index("Call J_computeValue()"),
        )

    def test_environment_registries_classify_validation_owner(self) -> None:
        entry = self.switches[ENV_NAME]
        self.assertEqual(entry["status"], "experimental-opt-in")
        self.assertEqual(entry["stage"], "angular_momentum")
        matches = [
            item for item in self.policy
            if item["pattern"] == f"^{ENV_NAME}$"
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")


if __name__ == "__main__":
    unittest.main()
