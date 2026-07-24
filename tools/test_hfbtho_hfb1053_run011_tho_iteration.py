#!/usr/bin/env python3
"""Static contracts for the coupled run-000011 HO/THO validation owner."""

from __future__ import annotations

import json
import pathlib
import re
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
SOLVER = (ROOT / "code" / "src" / "hfbtho_solver.f90").read_text(encoding="utf-8")
DENSIT = (ROOT / "code" / "src" / "hfbtho_densit_gpu.f90").read_text(encoding="utf-8")
UTILITIES = (ROOT / "code" / "src" / "hfbtho_utilities.f90").read_text(encoding="utf-8")
def procedure(source: str, name: str, kind: str = "subroutine") -> str:
    end_kind = "function" if "function" in kind else kind
    match = re.search(
        rf"(?ims)^\s*{kind}\s+{re.escape(name)}\b.*?"
        rf"^\s*end\s+{end_kind}\s+{re.escape(name)}\b",
        source,
    )
    if match is None:
        raise AssertionError(f"missing {kind} {name}")
    return re.sub(r"\s+", " ", match.group(0).lower())


class Run011ThoIterationContract(unittest.TestCase):
    def test_switch_is_gpu_build_only_and_default_off(self) -> None:
        init = procedure(UTILITIES, "init_hfb1053_run011_tho_iteration_gpu")
        query = procedure(
            UTILITIES,
            "hfb1053_run011_tho_iteration_gpu_is_enabled",
            kind="logical function",
        )
        self.assertIn("'hfbtho_hfb1053_run011_tho_iteration_gpu'", init)
        self.assertIn(".false.", init)
        self.assertIn("hfbtho_gpu_build_enabled .and.", query)

    def test_density_owner_is_exact_and_spans_both_basis_phases(self) -> None:
        expect = procedure(SOLVER, "expect")
        envelope = expect[
            expect.index("hfb1053_scientific_envelope =") :
            expect.index("hfb1053_host_qp_exact =")
        ]
        for term in (
            "n00 == 20",
            "npr_ini(1) == 62",
            "npr_ini(2) == 28",
            "trim(skyrme) == 'sly4'",
            "ilst == -1",
            "pnp_is_on == 0",
            "amp_is_on == 0",
            ".not. basis_hfodd",
            "nstate == 500",
        ):
            with self.subTest(term=term):
                self.assertIn(term, envelope)
        self.assertNotIn("ilst1 ==", envelope)
        self.assertIn(
            "hfb1053_owner_active=hfb1053_run011_tho_iteration_gpu_active",
            expect,
        )
        self.assertIn(
            "hfb1053_run011_tho_iteration_gpu_active .or.",
            expect[expect.index("#ifdef use_gpu") :],
        )

    def test_density_bulk_mirror_has_independent_exact_envelope(self) -> None:
        density = procedure(DENSIT, "compute_densit_gpu")
        self.assertIn("logical, intent(in), optional :: hfb1053_owner_active", density)
        self.assertIn(
            "hfb1053_run011_tho_full_density_mirror_bulk_active",
            density,
        )
        self.assertIn("'hfb1053_density_owner_envelope_mismatch'", density)
        self.assertGreaterEqual(
            density.count("hfb1053_run011_tho_full_density_mirror_bulk_active"),
            5,
        )

    def test_field_pack_requires_same_companion_and_exact_envelope(self) -> None:
        gamdel = procedure(SOLVER, "gamdel")
        self.assertIn("hfb1030_run11_base_envelope =", gamdel)
        companion = gamdel[
            gamdel.index("hfb1030_companion_eligible =") :
            gamdel.index("hfb1030_requested = hfb1030_requested .and.")
        ]
        self.assertIn("hfb1030_run11_base_envelope", companion)
        self.assertIn("hfb1053_run011_tho_iteration_gpu_is_enabled()", companion)
        self.assertIn(
            "hfb1030_run11_base_envelope .or. hfb1030_run13_base_envelope",
            gamdel,
        )
        self.assertNotIn(
            "hfb1030_run11_base_envelope .and. (ilst1 ==",
            gamdel,
        )
        launch = gamdel[
            gamdel.index("hfb1030_pack_status = gpu_launch_pack_skyrme_checked(") :
            gamdel.index("if(hfb1030_pack_status /= 1_c_int) then")
        ]
        self.assertIn("gpu_launch_pack_skyrme_checked", launch)
        self.assertNotIn("gpu_launch_pack_skyrme_cpu_order_checked", launch)

    def test_runtime_registry_classifies_only_validation_opt_in(self) -> None:
        registry = json.loads(
            (ROOT / "tools" / "gogny_env_switch_registry.json").read_text()
        )["switches"]["HFBTHO_HFB1053_RUN011_THO_ITERATION_GPU"]
        self.assertEqual(registry["status"], "rejected-no-go")
        policy = json.loads(
            (ROOT / "tools" / "gogny_solver_env_policy.json").read_text()
        )
        matches = [
            item
            for item in policy["patterns"]
            if "HFB1053_RUN011_THO_ITERATION_GPU" in item["pattern"]
        ]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["status"], "rejected-no-go")


if __name__ == "__main__":
    unittest.main()
