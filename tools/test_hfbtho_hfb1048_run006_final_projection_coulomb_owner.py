#!/usr/bin/env python3
"""Static ownership contracts for the coupled HFB1048 run-000006 owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1048_RUN006_FINAL_PROJECTION_COULOMB_GPU"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


class HFB1048Run006FinalProjectionCoulombOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.solver = source("hfbtho_solver.f90")
        cls.projections = source("hfbtho_projections.f90")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.abi = source("hfbtho_gpu_abi.inc")
        cls.cuda = source("hfbtho_gpu_reductions.cu")
        cls.endpoint = cls.cuda.split(
            'extern "C" int gpu_hfb1048_projection_coulomb_checked(', 1
        )[1].split("static int next_power_of_two_int", 1)[0]
        cls.kernel = cls.cuda.split(
            "__global__ static void k_hfb1048_projection_coulomb_ordered(", 1
        )[1].split(
            "static bool hfb1048_complex_values_are_finite", 1
        )[0]

    def test_switch_is_default_off_cpu_clamped_and_registered(self) -> None:
        self.assertIn(
            "hfb1048_run006_final_projection_coulomb_gpu_enabled = .False.",
            self.utilities,
        )
        self.assertIn(f"'{ENV_NAME}', .False.", self.utilities)
        self.assertIn(
            "hfbtho_gpu_build_enabled .And. &\n"
            "         hfb1048_run006_final_projection_coulomb_gpu_enabled",
            self.utilities,
        )
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"][ENV_NAME]
        self.assertEqual(registry["status"], "experimental-opt-in")
        self.assertEqual(registry["stage"], "projection_coulomb")
        policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]
        matches = [row for row in policy if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")

    def test_exact_envelope_and_companion_owners_are_required(self) -> None:
        owner_setup = self.projections.split(
            "hfb1048_requested = &", 1
        )[1].split("If(hfb1044_requested .And.", 1)[0]
        self.assertIn("hfb1048_envelope = hfb1045_envelope", owner_setup)
        for token in (
            "hfb1045_requested",
            "hfb1047_run006_iteration_density_gpu_is_enabled()",
            "hfb1029_icou2_coulomb_gpu_is_enabled()",
        ):
            self.assertIn(token, owner_setup)
        self.assertIn(
            "Error Stop 'HFB1048 projection Coulomb request outside exact run-000006 envelope'",
            self.projections,
        )
        self.assertIn(
            "Error Stop 'HFB1048 projection density publication missing'",
            self.projections,
        )

    def test_final_density_exception_is_only_available_to_full_composition(self) -> None:
        setup = self.solver.split("hfb1047_requested =", 1)[1].split(
            "hfb1047_host_qp_exact =", 1
        )[0]
        for token in (
            "hfb1048_requested",
            "hfb1047_requested",
            "hfb1029_icou2_coulomb_gpu_is_enabled()",
            "hfb1045_projection_density_gpu_is_enabled()",
            "((.Not. lpr) .Or. hfb1048_final_owner_dependencies)",
        ):
            self.assertIn(token, setup)
        publication = self.solver.split(
            "If(densit_gpu_success .And. hfb1047_run006_iteration_density_gpu_active)",
            1,
        )[1].split(
            "[HFB1047_RUN006_ITERATION_DENSIT_GPU]", 1
        )[0]
        self.assertIn(
            "ro_normalization(1,it) = tz(it)/(two*DNFactor(it))",
            publication,
        )
        self.assertNotIn("ro_normalization = ro", publication)
        self.assertIn("'run006_final_density'", self.solver)

    def test_checked_abi_and_resident_vc_fingerprint_are_enforced(self) -> None:
        self.assertIn(
            "Integer(C_Int) Function gpu_hfb1048_projection_coulomb_checked",
            self.bridge,
        )
        self.assertIn(
            'Bind(C, Name="gpu_hfb1048_projection_coulomb_checked")',
            self.bridge,
        )
        self.assertIn(
            "HFBTHO_GPU_ABI(int, gpu_hfb1048_projection_coulomb_checked,",
            self.abi,
        )
        for token in (
            "source_mode != 1047",
            "!hfb1029_vc_valid",
            "hfb1029_storage_nghl != nghl",
            "hfb1029_fingerprint_source_mode != source_mode",
            "d_hfb1029_vc == nullptr",
        ):
            self.assertIn(token, self.endpoint)

    def test_kernel_has_one_ordered_owner_per_output_and_no_atomics(self) -> None:
        for token in (
            "const int output = blockIdx.x * blockDim.x + threadIdx.x",
            "for (int iphicyl = 0; iphicyl < ngphi; ++iphicyl)",
            "for (int ihil2 = 0; ihil2 < nghl; ++ihil2)",
            "vc[ihil + (size_t)nghl * (size_t)ihil2]",
            "cou_rotated[output] = make_cuDoubleComplex",
        ):
            self.assertIn(token, self.kernel)
        self.assertLess(
            self.kernel.index("for (int iphicyl"),
            self.kernel.index("for (int ihil2"),
        )
        self.assertNotRegex(self.kernel, r"\batomic(?:Add|CAS)\b")

    def test_mutating_cuda_boundaries_are_checked_and_fault_injectable(self) -> None:
        for stage in (
            "projection_coulomb.allocation",
            "projection_coulomb.h2d",
            "projection_coulomb.launch",
            "projection_coulomb.async_sync",
            "projection_coulomb.d2h",
            "projection_coulomb.d2h_async_sync",
        ):
            self.assertIn(f'"{stage}"', self.endpoint)
        for operation in (
            "cudaMalloc",
            "cudaMemcpy(",
            "cudaGetLastError",
            "gpu_default_stream_synchronize_checked",
            "cudaMemcpyAsync(",
            "cudaFree",
        ):
            self.assertIn(operation, self.endpoint)
        for status in range(-9, 0):
            self.assertRegex(self.endpoint, rf"return\s+{status}\s*;")
        self.assertIn(
            "hfb1048_complex_values_are_finite(h_cou, output_count)",
            self.endpoint,
        )

    def test_projection_skips_cpu_coulomb_only_after_checked_commit(self) -> None:
        transaction = self.projections.split(
            "! Calculation of the Coulomb field", 1
        )[1].split("! Energy calculation", 1)[0]
        call = transaction.index(
            "hfb1048_status = gpu_hfb1048_projection_coulomb_checked"
        )
        commit = transaction.index(
            "hfb1048_gpu_committed = hfb1048_status == 1_C_Int"
        )
        cpu_guard = transaction.index("If(.Not. hfb1048_gpu_committed) Then")
        self.assertLess(call, commit)
        self.assertLess(commit, cpu_guard)
        self.assertIn(
            "Error Stop 'HFB1048 projection Coulomb transaction failed'",
            transaction,
        )
        self.assertIn(
            "'hfb1048_checked_resident_vc_owner'", transaction
        )
        self.assertNotIn("atomic", transaction.lower())


if __name__ == "__main__":
    unittest.main()
