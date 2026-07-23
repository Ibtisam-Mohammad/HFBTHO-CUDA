#!/usr/bin/env python3
"""Static contracts for the HFB1049 run-000004 AMP density owner."""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code" / "src"
ENV_NAME = "HFBTHO_HFB1049_RUN004_AMP_PROJECTION_DENSITY_GPU"


def source(name: str) -> str:
    return (CODE / name).read_text(encoding="utf-8", errors="strict")


class HFB1049Run004AmpProjectionDensityOwnerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.utilities = source("hfbtho_utilities.f90")
        cls.projections = source("hfbtho_projections.f90")
        cls.bridge = source("hfbtho_gpu_bridge.f90")
        cls.abi = source("hfbtho_gpu_abi.inc")
        cls.cuda = source("hfbtho_gpu_projection.cu")
        cls.kernel = cls.cuda.split(
            "__global__ void projection_density_tensor_ordered_kernel(", 1
        )[1].split("template <typename T>", 1)[0]
        cls.endpoint = cls.cuda.split(
            'extern "C" int gpu_projection_density_sly5_tensor_checked(', 1
        )[1]

    def test_switch_is_default_off_cpu_clamped_and_registered(self) -> None:
        self.assertIn(
            "hfb1049_run004_amp_projection_density_gpu_enabled = .False.",
            self.utilities,
        )
        self.assertIn(f"'{ENV_NAME}', .False.", self.utilities)
        self.assertIn(
            "hfbtho_gpu_build_enabled .And. &\n"
            "         hfb1049_run004_amp_projection_density_gpu_enabled",
            self.utilities,
        )
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"][ENV_NAME]
        self.assertEqual(registry["status"], "experimental-opt-in")
        self.assertEqual(registry["stage"], "projection_density")
        patterns = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )["patterns"]
        matches = [row for row in patterns if row["pattern"] == f"^{ENV_NAME}$"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "validation-opt-in")

    def test_owner_is_pinned_to_the_exact_run004_amp_envelope(self) -> None:
        envelope = self.projections.split(
            "hfb1049_envelope = (n00 == 8)", 1
        )[1].split("If(hfb1044_requested .And.", 1)[0]
        for token in (
            "(nt == 165)",
            "(nghl == 3200)",
            "(ngphi == 31)",
            "(maxphi_eff == 1)",
            "(beta_size == 15)",
            "(PNP_is_on == 0)",
            "(AMP_is_on == 1)",
            "(Trim(skyrme) == 'SLY5')",
            "(icou == 0)",
            "tz(1) - 26.0_pr",
            "tz(2) - 24.0_pr",
            "use_j2terms",
        ):
            with self.subTest(token=token):
                self.assertIn(token, envelope)
        self.assertIn(
            "Error Stop 'HFB1049 projection density request outside exact run-000004 AMP envelope'",
            self.projections,
        )

    def test_checked_tensor_bridge_exists_in_every_abi_layer(self) -> None:
        token = "gpu_projection_density_sly5_tensor_checked"
        self.assertIn(token, self.projections)
        self.assertIn(token, self.cuda)
        self.assertIn(token, self.bridge)
        self.assertIn(token, self.abi)

    def test_base_and_tensor_transactions_must_both_commit(self) -> None:
        owner = self.projections.split(
            "hfb1044_status = gpu_projection_density_siii_checked", 1
        )[1].split("If(.Not. hfb1044_gpu_committed) Then", 1)[0]
        ordered = (
            "hfb1049_status = gpu_projection_density_sly5_tensor_checked",
            "hfb1044_gpu_committed = hfb1044_status == 1_C_Int .And. &",
            "rotated_ro(iphi,:,it_field) = hfb1044_outputs",
            "rotated_sfiz(iphi,:,it_field) = hfb1049_tensor_outputs",
            "'hfb1049_checked_amp_tensor_density_owner'",
        )
        positions = [owner.index(token) for token in ordered]
        self.assertEqual(positions, sorted(positions))
        self.assertIn("hfb1049_status == 1_C_Int", owner)
        self.assertIn(
            "[HFB1049_RUN004_AMP_PROJECTION_DENSITY_GPU]", owner
        )
        self.assertIn("phase_name=Trim(hfb1044_projection_phase)", owner)
        self.assertIn(
            "'hfb1049_base_or_tensor_transaction_failed'", owner
        )
        self.assertIn(
            "Error Stop 'HFB1049 AMP projection density transaction failed'",
            owner,
        )

    def test_host_packet_allocation_failure_has_amp_identity(self) -> None:
        self.assertIn(
            "'hfb1049_host_packet_allocation_failed'", self.projections
        )
        self.assertIn(
            "Error Stop 'HFB1049 AMP projection density host allocation failed'",
            self.projections,
        )

    def test_tensor_kernel_preserves_host_pair_order_without_atomics(self) -> None:
        for token in (
            "ComplexAccumulator neutron[kTensorOutputFields] = {}",
            "for (int contribution = 0; contribution < contribution_count;",
            "const int iosc1 = iosc1_contributing[contribution_index] - 1",
            "const int iosc2 = iosc2_contributing[contribution_index] - 1",
            "for (int field = 0; field < kTensorOutputFields; ++field)",
        ):
            self.assertIn(token, self.kernel)
        self.assertNotRegex(self.kernel, r"\batomic(?:Add|CAS)\b")
        self.assertIn("__dadd_rn", self.cuda)
        self.assertIn("__dmul_rn", self.cuda)

    def test_all_twelve_tensor_fields_are_computed_and_published(self) -> None:
        for index in range(12):
            self.assertIn(f"neutron[{index}]", self.kernel)
            self.assertIn(f"proton[{index}]", self.kernel)
            self.assertIn(
                f"hfb1049_tensor_outputs(:,iphi,it_field,{index + 1})",
                self.projections,
            )
        for factor in (
            "sfiz",
            "sfir",
            "srfi",
            "szfi",
            "szz",
            "srz",
            "srr",
            "szr",
            "sfifi",
            "stauz",
            "staur",
            "staufi",
        ):
            self.assertRegex(self.kernel, rf"const double {factor}\s*=")

    def test_tensor_cuda_mutations_are_checked_and_fault_injectable(self) -> None:
        for stage in (
            "projection_tensor.allocation",
            "projection_tensor.h2d",
            "projection_tensor.launch",
            "projection_tensor.async_sync",
            "projection_tensor.d2h",
        ):
            self.assertIn(f'"{stage}"', self.endpoint)
        for operation in (
            "checked_malloc",
            "checked_copy_h2d",
            "cudaGetLastError",
            "cudaDeviceSynchronize",
            "cudaMemcpy(",
            "checked_free",
        ):
            self.assertIn(operation, self.endpoint)
        self.assertRegex(self.endpoint, r"return\s+success\s*;")

    def test_audit_bytes_include_the_separate_tensor_transaction(self) -> None:
        accounting = self.projections.split(
            "If(Allocated(hfb1049_tensor_outputs)) Then", 1
        )[1].split("If(hfb1044_gpu_committed) Then", 1)[0]
        for token in (
            "Size(hfb1044_inputs)",
            "Size(hfb1049_tensor_outputs)",
            "Size(iosc1_contributing)",
            "3_i8*Int(nt,i8)*Int(nghl,i8)",
            "2*hfb1044_max_harmonic+1",
        ):
            self.assertIn(token, accounting)


if __name__ == "__main__":
    unittest.main()
