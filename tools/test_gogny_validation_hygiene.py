#!/usr/bin/env python3
"""Failure-path checks for Gogny truth-set validation hygiene."""

from __future__ import annotations

import argparse
import contextlib
import csv
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import check_constrained_gogny_gpu
import gogny_truth_set
import hfbtho_build_manifest


ROOT = Path(__file__).resolve().parents[1]
HFB1002_HFB998_FAIL_CLOSED_EVIDENCE = (
    ROOT / "metadata" / "phase4f_hfb1002_checker_hfb998_fail_closed_guard_20260701.json"
)
ENDED = " HFBTHO_SOLVER ended without errors\n"
ENERGY = " tEnergy: ehfb -542.724908\n"
MINIMAL_THOOUT = (
    ENDED
    + ENERGY
    + "  1N  -542.724908  -0.100000  0.200000  0.300000\n"
    + " Sum canonical e_v*V^2_k=     1.000000\n"
    + " Requested part.numbs.       50.000000    50.000000   100.000000\n"
    + " UnPj(av) part.numbs .       50.000000    50.000000   100.000000\n"
    + " b0, bz, bp ..........        1.000000     1.000000     1.000000\n"
    + " lambda (ala) ........       -7.000000    -6.000000\n"
    + " Lambda (alast) ......       -7.000000    -6.000000\n"
    + " delta(n,p), pwi .....        1.000000     1.000000     0.000000\n"
    + " pairing energy ......      -10.000000\n"
    + " rms-radius ..........        4.000000     4.000000     4.000000\n"
    + " charge-radius, r0 ...        4.000000     1.200000\n"
    + " deformation beta2....        0.000000     0.000000     0.000000\n"
    + " quadrupole moment[b]         0.000000     0.000000     0.000000\n"
    + " hexadecapole moment .        0.000000     0.000000     0.000000\n"
    + " <Jx^2> from rho .....        0.000000     0.000000     0.000000\n"
    + " <Jx^2> from kappa ...        0.000000     0.000000     0.000000\n"
    + " <J^2> = 2*<Jx^2> ....        0.000000     0.000000     0.000000\n"
    + " kinetic energy ......      100.000000   100.000000   200.000000\n"
    + " volume energy .......        0.000000\n"
    + " rho_tau .......              0.000000\n"
    + " rho_rho .......              0.000000\n"
    + " surface energy ......        0.000000\n"
    + " rho_DELTA_rho ......         0.000000\n"
    + " (NABLA_rho)^2 ......         0.000000\n"
    + " spin-orbit energy ...        0.000000\n"
    + " rho_NABLA_J ...              0.000000\n"
    + " NABLA_rho_J ...              0.000000\n"
    + " finite range direct...    -300.000000\n"
    + " finite range exchange.    -200.000000\n"
    + " finite range total....    -500.000000\n"
    + " finite range pairing..     -20.000000\n"
    + " coulomb energy ......        0.000000\n"
    + "   direct ......              0.000000\n"
    + "   exchange ....              0.000000\n"
    + "   pairing .....              0.000000\n"
    + " Entropy ......               0.000000     0.000000     0.000000\n"
    + " tEnergy: ehfb (qp)...     -542.724908\n"
)


class ValidationHygieneTests(unittest.TestCase):
    def write_run(
        self,
        root: Path,
        *,
        output_text: str = ENDED + ENERGY,
        stderr_text: str = "",
        run_log_text: str = "",
        thoout_text: str = "",
    ) -> Path:
        (root / "hfbtho.out").write_text(output_text, encoding="utf-8")
        (root / "stderr.log").write_text(stderr_text, encoding="utf-8")
        (root / "run.log").write_text(run_log_text, encoding="utf-8")
        if thoout_text:
            (root / "thoout.dat").write_text(thoout_text, encoding="utf-8")
        return root / "hfbtho.out"

    def hfb1024_census_marker(self) -> str:
        return (
            "[HFB1024_PHASE2_KIND_CENSUS] status=active epoch=1 "
            "active_pairs=72031 total_terms=88965100 "
            "visited_pairs=72031 zero_pairs=0 kind1_pairs=36697 "
            "kind2_pairs=35334 mixed_pairs=0 invalid_pairs=0 "
            "kind1_terms=45504280 kind2_terms=43460820 "
            "observed_terms=88965100 mapped_pairs=72031 "
            "owner_claims=144062 duplicate_claims=0 "
            "executable_kind1_terms=45504280 "
            "executable_kind2_terms=43460820 pair_dispatch_errors=0 "
            "pruned_atomic_updates=173843280\n"
        )

    def hfb1023_owner_marker(
        self,
        iteration: int,
        owner_calls: int,
        *,
        status: str = "owned",
        path: str = "pipeline",
        launches: str = "210/210",
        active_pairs: str = "72031/72031",
    ) -> str:
        return (
            "[HFB1023_PHASE2_TERMORDER_OWNER] "
            f"iter={iteration} mode=owner status={status} owner_calls={owner_calls} "
            f"path={path} launches={launches} active_pairs={active_pairs} "
            "census_epoch=1 visited_pairs=72031 zero_pairs=0 "
            "mapped_pairs=72031 owner_claims=144062 duplicate_claims=0 "
            "pair_dispatch_errors=0\n"
        )

    def hfb1024_owner_marker(
        self,
        iteration: int,
        owner_calls: int,
        *,
        path: str = "pipeline",
        canonical_launches: int = 0,
    ) -> str:
        return (
            "[HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER] "
            f"iter={iteration} mode=owner status=active owner_calls={owner_calls} "
            f"epoch_calls={owner_calls} path={path} graph=0 "
            "launches=210/210 pairs=72031/72031 "
            "candidate_launches=210 expected_launches=210 "
            f"canonical_launches={canonical_launches} dispatched_active_pairs=72031 "
            "expected_active_pairs=72031 census_epoch=1 "
            "active_pairs=72031 total_terms=88965100 zero_pairs=0 "
            "kind1_pairs=36697 kind2_pairs=35334 "
            "kind1_terms=45504280 kind2_terms=43460820 "
            "mapped_pairs=72031 owner_claims=144062 duplicate_claims=0 "
            "pair_dispatch_errors=0 "
            "pruned_atomic_updates=173843280\n"
        )

    def hfb1024_residency_marker(self, iteration: int) -> str:
        return (
            f"[GOGNY_RESIDENCY] gamdel_iter={iteration} field_path=device "
            "field_source=device_field_kernel pack_fallback=no "
            "brout_d2h_for_cpu_mix=no brin_h2d_after_cpu_mix=no broyden=gpu\n"
        )

    def build_config(self, kind: str = "gpu") -> dict[str, str]:
        config = {
            "BUILD_KIND": kind,
            "COMPILER": "GFORTRAN",
            "CC": "cc",
            "FORTRAN_MPI": "gfortran",
            "NVC": "nvcc",
            "USE_GPU": "1" if kind == "gpu" else "0",
            "USE_OPENMP": "0",
            "USE_MPI": "0",
            "READ_FUNCTIONAL": "0",
            "DO_PES": "0",
            "DO_MASSTABLE": "0",
            "DRIP_LINES": "0",
            "GOGNY_SYMMETRIES": "1",
            "GOGNY_HYPER": "1",
            "USE_QRPA": "0",
            "USE_ESSL": "0",
            "GPU_ARCH": "86",
            "FFLAGS": "-O3 -cpp",
            "FORMAT_F90": "",
            "OPTIONS": "-DGOGNY_SYMMETRIES=1 -DGOGNY_HYPER=1",
            "BACKEND_CPPFLAGS": "",
            "CUDA_FLAGS": "-O3 -c",
            "CUDA_GENCODE": "-gencode arch=compute_86,code=sm_86",
            "CUDA_BACKEND_CPPFLAGS": "-DHFBTHO_GPU_ARCH=86",
            "GPU_CPU_STUB_CFLAGS": "-O2 -fPIC -std=c11",
            "LINEAR_ALGEBRA": "-llapack -lblas",
            "CUDA_LIBS": "-lcudart" if kind == "gpu" else "",
            "OPENMP_LDFLAGS": "",
            "AR": "ar",
            "STATIC_ARFLAGS": "rcsD",
        }
        config["BACKEND_CPPFLAGS"] = hfbtho_build_manifest.expected_backend_cppflags(config)
        return config

    def write_valid_build_manifest(self, binary: Path, kind: str = "gpu") -> Path:
        config = self.build_config(kind)
        inputs = [ROOT / path for path in hfbtho_build_manifest.expected_compiled_inputs(config)]
        recipe_inputs = [
            ROOT / path for path in hfbtho_build_manifest.expected_build_recipe_inputs(config)
        ]
        manifest = hfbtho_build_manifest.create_manifest(
            root=ROOT,
            binary=binary,
            build_flavor=hfbtho_build_manifest.expected_build_flavor(config),
            config=config,
            compiled_inputs=inputs,
            build_recipe_inputs=recipe_inputs,
            compiler_version_outputs={
                "c": "cc (GCC) 13.2.0\n",
                "fortran": "GNU Fortran (GCC) 13.2.0\n",
                **(
                    {
                        "cuda": (
                            "Cuda compilation tools, release 12.4, V12.4.131\n"
                        )
                    }
                    if kind == "gpu"
                    else {}
                ),
            },
        )
        path = hfbtho_build_manifest.manifest_path_for_executable(binary)
        hfbtho_build_manifest.write_manifest(path, manifest)
        return path

    def run_fake_golden(self, root: Path, executable_body: str) -> subprocess.CompletedProcess[str]:
        reference = root / "reference" / "run_000001"
        reference.mkdir(parents=True)
        (reference / "hfbtho_NAMELIST.dat").write_text(
            "&HFBTHO_GENERAL\n functional='D1S', type_of_coulomb=0 /\n",
            encoding="utf-8",
        )
        (reference / "hfbtho.out").write_text(ENDED + ENERGY, encoding="utf-8")
        (reference / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
        executable = root / "fake_hfbtho.sh"
        executable.write_text("#!/bin/sh\n" + executable_body, encoding="utf-8")
        executable.chmod(0o755)
        comparator = root / "fake_compare.py"
        comparator.write_text(
            "#!/usr/bin/env python3\nprint('overall_max_abs_diff=0.000e+00')\n",
            encoding="utf-8",
        )
        env = os.environ.copy()
        env.update(
            {
                "ROOT": str(ROOT),
                "REF": str(root / "reference"),
                "CMP": str(comparator),
                "OUT": str(root / "output"),
                "GPU_EXE": str(executable),
                "GPU_LOCK": str(root / "gpu.lock"),
                "ORDER": "1",
                "EXPECTED_CASES": "1",
                "TIMEOUT": "10",
            }
        )
        return subprocess.run(
            ["bash", str(ROOT / "tools" / "golden_regression16.sh")],
            env=env,
            check=False,
            capture_output=True,
            text=True,
        )

    def test_legacy_golden_runner_shares_the_gpu_lock_and_does_not_redefine_home(self) -> None:
        runner = (ROOT / "tools" / "golden_regression16.sh").read_text(encoding="utf-8")

        self.assertIn('GPU_LOCK="${GPU_LOCK:-/tmp/hfbtho-review-gpu.lock}"', runner)
        self.assertIn("env -i PATH=/usr/bin:/bin:/usr/local/cuda/bin", runner)
        self.assertNotIn('HOME="$d"', runner)
        self.assertIn('/usr/bin/time -f "%e" -o timing.txt', runner)
        self.assertIn('"$EXE" >out.log 2>stderr.log', runner)
        self.assertIn('cat "$d/out.log" "$d/stderr.log"', runner)
        self.assertIn("\\[GPU_ERROR\\]", runner)
        self.assertIn("\\[HFBTHO_GPU_BACKEND_ERROR\\]", runner)
        self.assertIn('elif [ "$rc" -ne 0 ]; then verdict="EXIT(${rc})"', runner)
        self.assertIn('if [ "$case_count" -ne "$EXPECTED_CASES" ] || [ "$failure_count" -ne 0 ]', runner)

    def test_legacy_golden_runner_rejects_nonzero_exit_despite_valid_output(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            result = self.run_fake_golden(
                root,
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "printf 'placeholder\\n' > thoout.dat\n"
                "exit 7\n",
            )

            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("EXIT(7)", (root / "output" / "results.tsv").read_text())

    def test_legacy_golden_runner_rejects_gpu_error_in_stdout(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            result = self.run_fake_golden(
                root,
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "printf 'placeholder\\n' > thoout.dat\n"
                "echo '[GPU_ERROR] launch failed'\n"
                "exit 0\n",
            )

            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("GPU_ERROR(1)", (root / "output" / "results.tsv").read_text())

    def test_legacy_golden_runner_rejects_backend_error_in_stderr_and_separates_timing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            result = self.run_fake_golden(
                root,
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "printf 'placeholder\\n' > thoout.dat\n"
                "echo '[HFBTHO_GPU_BACKEND_ERROR] stage=context_init' >&2\n"
                "exit 0\n",
            )

            run_dir = root / "output" / "run_000001"
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("GPU_ERROR(1)", (root / "output" / "results.tsv").read_text())
            self.assertIn("HFBTHO_GPU_BACKEND_ERROR", (run_dir / "stderr.log").read_text())
            self.assertRegex((run_dir / "timing.txt").read_text().strip(), r"^\d+(?:\.\d+)?$")

    def test_constrained_hfb1002_checker_env_is_explicit_and_keeps_skip_j_off(self) -> None:
        with HFB1002_HFB998_FAIL_CLOSED_EVIDENCE.open() as handle:
            evidence = json.load(handle)

        env = check_constrained_gogny_gpu.accepted_hfb1002_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)
        self.assertNotIn("HFBTHO_HFB1003_CONSTRAINED_NOEMIN_ALAMBDA_PACKET", env)
        self.assertEqual(evidence["status"], "accepted-checker-guardrail")
        self.assertEqual(evidence["evidence"]["counts"]["HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], 0)
        self.assertEqual(evidence["evidence"]["counts"]["device_constrained_local_field"], 0)

    def test_constrained_hfb995_checker_env_stops_before_qp_mirror_skip(self) -> None:
        env = check_constrained_gogny_gpu.hfb995_constrained_densit_gpu_bridge_env()

        for key in check_constrained_gogny_gpu.HFB995_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertNotIn("HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP", env)
        self.assertNotIn("HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK", env)

    def test_constrained_hfb996_checker_env_layers_only_qp_mirror_skip_on_hfb995(self) -> None:
        env = check_constrained_gogny_gpu.hfb996_constrained_qp_mirror_skip_env()

        for key in check_constrained_gogny_gpu.HFB995_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB996_CONSTRAINED_QP_MIRROR_SKIP"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertNotIn("HFBTHO_HFB997_CONSTRAINED_FULL_DENSITY_MIRROR_BULK", env)

    def test_constrained_hfb1025_checker_env_layers_only_on_accepted_hfb1002(self) -> None:
        env = check_constrained_gogny_gpu.hfb1025_constrained_densit_recovery_inject_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env[check_constrained_gogny_gpu.HFB1025_ENV_KEY], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1026_checker_env_isolated_from_old_owner_stack(self) -> None:
        control = check_constrained_gogny_gpu.hfb1026_source_default_control_env()
        candidate = check_constrained_gogny_gpu.hfb1026_constrained_cpu_hfbdiag_densit_gpu_env()

        self.assertEqual(control, {"HFBTHO_GPU_TRANSFER_AUDIT": "1"})
        self.assertEqual(
            candidate,
            {
                "HFBTHO_GPU_TRANSFER_AUDIT": "1",
                check_constrained_gogny_gpu.HFB1026_ENV_KEY: "1",
            },
        )
        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertNotIn(key, candidate)
        self.assertNotIn(check_constrained_gogny_gpu.HFB1025_ENV_KEY, candidate)

    def test_constrained_hfb1005_checker_env_layers_on_accepted_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1005_constrained_local_density_mirror_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1006_checker_env_layers_on_hfb1005_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1006_constrained_density_kinetic_packet_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_hfb1007_checker_env_layers_on_hfb1006_stack(self) -> None:
        env = check_constrained_gogny_gpu.hfb1007_constrained_finite_range_jx_packet_env()

        for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS:
            with self.subTest(key=key):
                self.assertEqual(env[key], "1")
        self.assertEqual(env["HFBTHO_HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR"], "1")
        self.assertEqual(env["HFBTHO_HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET"], "1")
        self.assertEqual(env["HFBTHO_HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET"], "1")
        self.assertEqual(env["HFBTHO_GPU_TRANSFER_AUDIT"], "1")
        self.assertEqual(env["HFBTHO_EXPECT_SKIP_ITER_J"], "0")
        self.assertEqual(env["HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE"], "1")
        self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", env)

    def test_constrained_checker_scrubs_ambient_hfbtho_switches(self) -> None:
        captured_env: dict[str, str] = {}

        def fake_run(command, *, cwd, env, stdout, stderr, text, timeout, check):
            del cwd, stderr, text, timeout, check
            captured_env.update(env)
            stdout.write(ENDED)
            stdout.flush()
            return subprocess.CompletedProcess(command, 0)

        with tempfile.TemporaryDirectory() as tmp:
            fake_executable = Path(tmp) / "fake-hfbtho"
            fake_executable.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            fake_executable.chmod(0o755)
            with mock.patch.dict(
                os.environ,
                {
                    "HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK": "1",
                    "HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR": "1",
                    "NON_HFBTHO_SENTINEL": "preserved",
                },
                clear=False,
            ):
                with mock.patch.object(
                    check_constrained_gogny_gpu.subprocess,
                    "run",
                    side_effect=fake_run,
                ):
                    run_dir = check_constrained_gogny_gpu.run_case(
                        "unit_environment_isolation",
                        fake_executable,
                        Path(tmp),
                        check_constrained_gogny_gpu.constrained_optout_env(),
                        1,
                    )

            self.assertEqual(captured_env["NON_HFBTHO_SENTINEL"], "preserved")
            self.assertEqual(captured_env["HFBTHO_GOGNY_GPU_CONSTRAINED"], "0")
            self.assertEqual(captured_env["HFBTHO_GOGNY_RESIDENCY_TRACE"], "1")
            self.assertEqual(captured_env["HFBTHO_HFB314_TIMING_PROFILE"], "1")
            self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", captured_env)
            self.assertNotIn("HFBTHO_HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR", captured_env)
            checker_log = (run_dir / "run.log").read_text(encoding="utf-8")
            self.assertIn("[CHECKER_ENV] HFBTHO_GOGNY_GPU_CONSTRAINED=0", checker_log)
            self.assertNotIn("HFBTHO_HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE_UNSAFE_OK", checker_log)

    def test_constrained_checker_resolves_executable_before_changing_directory(self) -> None:
        captured_command: list[str] = []

        def fake_run(command, *, cwd, env, stdout, stderr, text, timeout, check):
            del cwd, env, stderr, text, timeout, check
            captured_command.extend(command)
            stdout.write(ENDED)
            stdout.flush()
            return subprocess.CompletedProcess(command, 0)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            executable = root / "relative-gpu"
            executable.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            executable.chmod(0o755)
            relative_executable = Path(os.path.relpath(executable, Path.cwd()))
            expected_executable = relative_executable.resolve()
            with mock.patch.object(check_constrained_gogny_gpu.subprocess, "run", side_effect=fake_run):
                run_dir = check_constrained_gogny_gpu.run_case(
                    "unit_relative_executable",
                    relative_executable,
                    root / "runs",
                    check_constrained_gogny_gpu.constrained_optout_env(),
                    1,
                )

            expected_snapshot = (run_dir / "hfbtho_executable.snapshot").resolve()
            self.assertEqual(captured_command, [str(expected_snapshot)])
            self.assertTrue(Path(captured_command[0]).is_absolute())
            self.assertIn(f"source={expected_executable}", (run_dir / "run.log").read_text())

    def test_constrained_checker_run_case_copies_selected_namelist(self) -> None:
        def fake_run(command, *, cwd, env, stdout, stderr, text, timeout, check):
            del command, cwd, env, stderr, text, timeout, check
            stdout.write(ENDED)
            stdout.flush()
            return subprocess.CompletedProcess(["fake-hfbtho"], 0)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            executable = root / "hfbtho_gpu"
            executable.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            executable.chmod(0o755)
            selected_namelist = root / "selected_q40.dat"
            selected_namelist.write_text("&HFBTHO_CONSTRAINTS\n lambda_active=0,0,0,1 /\n")

            with mock.patch.object(
                check_constrained_gogny_gpu.subprocess,
                "run",
                side_effect=fake_run,
            ):
                run_dir = check_constrained_gogny_gpu.run_case(
                    "unit_selected_namelist",
                    executable,
                    root / "runs",
                    {},
                    1,
                    namelist_path=selected_namelist,
                )

            self.assertEqual(
                (run_dir / "hfbtho_NAMELIST.dat").read_text(encoding="utf-8"),
                selected_namelist.read_text(encoding="utf-8"),
            )
            self.assertIn(
                f"[CHECKER_INPUT] namelist={selected_namelist.resolve()}",
                (run_dir / "run.log").read_text(encoding="utf-8"),
            )

    def test_constrained_checker_rejects_snapshot_hash_change(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            executable = root / "hfbtho_gpu"
            executable.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            executable.chmod(0o755)

            with self.assertRaisesRegex(RuntimeError, "executable changed while creating"):
                check_constrained_gogny_gpu.run_case(
                    "unit_snapshot_hash_mismatch",
                    executable,
                    root / "runs",
                    check_constrained_gogny_gpu.constrained_optout_env(),
                    1,
                    expected_sha256="not-the-real-sha256",
                )

    def test_constrained_checker_compare_requires_exact_normalized_rows(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "cpu"
            candidate = root / "gpu"
            baseline.mkdir()
            candidate.mkdir()
            row = " 1N 1.000000E-08 9.9 -1816.287881 152.0 0.0 7.0 8.0\n"
            (baseline / "thoout.dat").write_text(row, encoding="utf-8")
            (candidate / "thoout.dat").write_text(row, encoding="utf-8")
            completed = subprocess.CompletedProcess(
                ["compare"],
                0,
                stdout="overall_max_abs_diff_vs_cpu=0.000000e+00\n",
                stderr="",
            )
            with mock.patch.object(
                check_constrained_gogny_gpu.subprocess, "run", return_value=completed
            ), contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.compare(
                    "exact_rows",
                    "cpu",
                    baseline,
                    "gpu",
                    candidate,
                    5.0e-6,
                    require_rows=True,
                )

                (candidate / "thoout.dat").write_text(
                    row.replace("-1816.287881", "-1816.200000"), encoding="utf-8"
                )
                with self.assertRaisesRegex(RuntimeError, "normalized iteration rows are not exact"):
                    check_constrained_gogny_gpu.compare(
                        "mismatched_rows",
                        "cpu",
                        baseline,
                        "gpu",
                        candidate,
                        5.0e-6,
                        require_rows=True,
                    )

    def test_constrained_checker_near_tail_requires_explicit_opt_in(self) -> None:
        completed = subprocess.CompletedProcess(
            ["compare"],
            0,
            stdout="overall_max_abs_diff_vs_cpu=0.000000e+00\n",
            stderr="",
        )
        with tempfile.TemporaryDirectory() as tmp:
            baseline = Path(tmp) / "cpu"
            candidate = Path(tmp) / "gpu"
            baseline.mkdir()
            candidate.mkdir()
            with mock.patch.object(
                check_constrained_gogny_gpu.subprocess, "run", return_value=completed
            ), mock.patch.object(
                check_constrained_gogny_gpu.gogny_truth_set,
                "direct_output_rows_status",
                return_value=("near_threshold_tail", "direct_near_threshold_tail"),
            ), contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaisesRegex(RuntimeError, "allow-near-threshold-tail-rows"):
                    check_constrained_gogny_gpu.compare(
                        "strict_tail",
                        "cpu",
                        baseline,
                        "gpu",
                        candidate,
                        5.0e-6,
                        require_rows=True,
                    )
                check_constrained_gogny_gpu.compare(
                    "opted_in_tail",
                    "cpu",
                    baseline,
                    "gpu",
                    candidate,
                    5.0e-6,
                    require_rows=True,
                    allow_near_threshold_tail=True,
                )

    def test_constrained_checker_rejects_semantic_build_mismatch(self) -> None:
        cpu = {"manifest_binary_sha256": "cpu-sha"}
        gpu = {"manifest_binary_sha256": "gpu-sha"}
        with mock.patch.object(
            check_constrained_gogny_gpu.gogny_truth_set,
            "inspect_executable_build_provenance",
            side_effect=(cpu, gpu),
        ), mock.patch.object(
            check_constrained_gogny_gpu.gogny_truth_set,
            "validation_semantic_build_configs_compatible",
            return_value=(False, "semantic_build_config_mismatch:GOGNY_HYPER"),
        ):
            with self.assertRaisesRegex(RuntimeError, "not validation peers"):
                check_constrained_gogny_gpu.verify_executable_pair(
                    check_constrained_gogny_gpu.DEFAULT_CPU_EXE,
                    check_constrained_gogny_gpu.DEFAULT_GPU_EXE,
                )

    def test_constrained_optout_env_does_not_reuse_candidate_stack(self) -> None:
        optout = check_constrained_gogny_gpu.constrained_optout_env()

        self.assertEqual(optout, {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"})
        self.assertTrue(set(optout).isdisjoint(check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS))
        self.assertNotIn(check_constrained_gogny_gpu.HFB1016_ENV_KEY, optout)
        self.assertNotIn(check_constrained_gogny_gpu.HFB1025_ENV_KEY, optout)

    def test_q40_boundary_flag_is_mutually_exclusive_with_owner_stacks(self) -> None:
        with mock.patch.object(
            sys,
            "argv",
            [
                "check_constrained_gogny_gpu.py",
                "--q40-lambda-boundary",
                "--hfb1016-constrained-finite-range-jx-csr-stack",
            ],
        ), contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                check_constrained_gogny_gpu.parse_args()

    def test_hfb1026_flag_is_mutually_exclusive_with_old_owner_stacks(self) -> None:
        with mock.patch.object(
            sys,
            "argv",
            [
                "check_constrained_gogny_gpu.py",
                "--hfb1026-constrained-cpu-hfbdiag-densit-gpu",
                "--accepted-hfb1002-stack",
            ],
        ), contextlib.redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit):
                check_constrained_gogny_gpu.parse_args()

    def test_q40_boundary_forced_env_requests_full_hfb1016_stack(self) -> None:
        env = check_constrained_gogny_gpu.q40_forced_hfb1016_env()

        expected = check_constrained_gogny_gpu.hfb1016_constrained_finite_range_jx_csr_env()
        expected["HFBTHO_GOGNY_GPU_CONSTRAINED"] = "1"
        self.assertEqual(env, expected)
        self.assertEqual(env["HFBTHO_GOGNY_GPU_CONSTRAINED"], "1")
        self.assertEqual(env[check_constrained_gogny_gpu.HFB1016_ENV_KEY], "1")

    def test_q40_boundary_main_wires_strict_fallback_suite_without_golden(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cpu_exe = root / "hfbtho_cpu"
            gpu_exe = root / "hfbtho_gpu"
            cpu_exe.touch()
            gpu_exe.touch()
            output_root = root / "output"
            args = argparse.Namespace(
                cpu_exe=cpu_exe,
                gpu_exe=gpu_exe,
                output_root=output_root,
                timeout_sec=1,
                tolerance=5.0e-6,
                allow_near_threshold_tail_rows=True,
                keep_existing=False,
                no_optout=False,
                accepted_hfb1002_stack=False,
                hfb995_constrained_densit_gpu_bridge_stack=False,
                hfb996_constrained_qp_mirror_skip_stack=False,
                hfb1005_constrained_local_density_mirror_stack=False,
                hfb1006_constrained_density_kinetic_packet_stack=False,
                hfb1007_constrained_finite_range_jx_packet_stack=False,
                hfb1009_constrained_initial_rkak_bootstrap_stack=False,
                hfb1012_constrained_local_field_shadow_stack=False,
                hfb1013_constrained_central_field_correction_shadow_stack=False,
                hfb1014_constrained_local_field_owner_repair_stack=False,
                hfb1015_constrained_quadrupole_correction_device_stack=False,
                hfb1016_constrained_finite_range_jx_csr_stack=False,
                hfb1025_constrained_densit_recovery_inject_stack=False,
                q40_lambda_boundary=True,
                hfb1026_constrained_cpu_hfbdiag_densit_gpu=False,
            )
            run_calls: list[tuple[str, dict[str, str], Path]] = []

            def fake_run_case(
                label,
                exe,
                selected_root,
                env_delta,
                timeout_sec,
                *,
                namelist_path=check_constrained_gogny_gpu.DEFAULT_NAMELIST,
                expected_sha256="",
            ):
                del exe, timeout_sec, expected_sha256
                run_calls.append((label, dict(env_delta), namelist_path))
                run_dir = selected_root / label
                run_dir.mkdir(parents=True, exist_ok=True)
                return run_dir

            with (
                mock.patch.object(check_constrained_gogny_gpu, "parse_args", return_value=args),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "verify_executable_pair",
                    return_value=(
                        {"manifest_binary_sha256": "cpu-sha"},
                        {"manifest_binary_sha256": "gpu-sha"},
                    ),
                ),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "run_case",
                    side_effect=fake_run_case,
                ),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "validate_q40_lambda_boundary_fallback",
                ) as validate_fallback,
                mock.patch.object(check_constrained_gogny_gpu, "compare") as compare_runs,
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(check_constrained_gogny_gpu.main(), 0)

            self.assertEqual(
                [label for label, _, _ in run_calls],
                [
                    "q40_fresh_cpu_oracle",
                    "q40_source_default_gpu_fallback",
                    "q40_forced_hfb1016_gpu_fallback",
                ],
            )
            self.assertTrue(
                all(
                    namelist == check_constrained_gogny_gpu.Q40_BOUNDARY_NAMELIST
                    for _, _, namelist in run_calls
                )
            )
            self.assertEqual(run_calls[0][1], {})
            self.assertEqual(run_calls[1][1], {})
            self.assertEqual(
                run_calls[2][1],
                check_constrained_gogny_gpu.q40_forced_hfb1016_env(),
            )
            self.assertEqual(validate_fallback.call_count, 2)
            self.assertEqual(validate_fallback.call_args_list[0].kwargs, {})
            self.assertEqual(
                validate_fallback.call_args_list[1].kwargs,
                {"require_hfb992_gate_diagnostics": True},
            )
            self.assertEqual(compare_runs.call_count, 3)
            self.assertTrue(
                all(call.kwargs == {"require_rows": True} for call in compare_runs.call_args_list)
            )
            self.assertNotIn(
                "golden",
                " ".join(str(value) for call in compare_runs.call_args_list for value in call.args),
            )
            self.assertFalse((output_root / "golden").exists())

    def test_constrained_checker_main_wires_a_clean_second_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cpu_exe = root / "hfbtho_cpu"
            gpu_exe = root / "hfbtho_gpu"
            cpu_exe.touch()
            gpu_exe.touch()
            output_root = root / "output"
            args = mock.Mock(
                cpu_exe=cpu_exe,
                gpu_exe=gpu_exe,
                output_root=output_root,
                timeout_sec=1,
                tolerance=5.0e-6,
                allow_near_threshold_tail_rows=False,
                keep_existing=False,
                no_optout=False,
                accepted_hfb1002_stack=False,
                hfb995_constrained_densit_gpu_bridge_stack=False,
                hfb996_constrained_qp_mirror_skip_stack=False,
                hfb1005_constrained_local_density_mirror_stack=False,
                hfb1006_constrained_density_kinetic_packet_stack=False,
                hfb1007_constrained_finite_range_jx_packet_stack=False,
                hfb1009_constrained_initial_rkak_bootstrap_stack=False,
                hfb1012_constrained_local_field_shadow_stack=False,
                hfb1013_constrained_central_field_correction_shadow_stack=False,
                hfb1014_constrained_local_field_owner_repair_stack=False,
                hfb1015_constrained_quadrupole_correction_device_stack=False,
                hfb1016_constrained_finite_range_jx_csr_stack=False,
                hfb1025_constrained_densit_recovery_inject_stack=False,
                q40_lambda_boundary=False,
                hfb1026_constrained_cpu_hfbdiag_densit_gpu=False,
            )
            run_envs: list[tuple[str, dict[str, str]]] = []

            def fake_run_case(label, exe, selected_root, env_delta, timeout_sec, *, expected_sha256=""):
                del exe, timeout_sec, expected_sha256
                run_envs.append((label, dict(env_delta)))
                run_dir = selected_root / label
                run_dir.mkdir(parents=True, exist_ok=True)
                return run_dir

            with (
                mock.patch.object(check_constrained_gogny_gpu, "parse_args", return_value=args),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "verify_executable_pair",
                    return_value=(
                        {"manifest_binary_sha256": "cpu-sha"},
                        {"manifest_binary_sha256": "gpu-sha"},
                    ),
                ),
                mock.patch.object(check_constrained_gogny_gpu, "run_case", side_effect=fake_run_case),
                mock.patch.object(check_constrained_gogny_gpu, "compare"),
                mock.patch.object(check_constrained_gogny_gpu, "validate_source_default_constrained_gpu_field"),
                mock.patch.object(check_constrained_gogny_gpu, "validate_constrained_optout_fallback"),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(check_constrained_gogny_gpu.main(), 0)

            self.assertEqual(run_envs[0], ("fresh_cpu_oracle", {}))
            self.assertEqual(run_envs[1], ("default_gpu_field", {}))
            self.assertEqual(
                run_envs[2],
                ("constrained_optout_fallback", {"HFBTHO_GOGNY_GPU_CONSTRAINED": "0"}),
            )

    def test_constrained_checker_main_wires_hfb1025_and_uninjected_control(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cpu_exe = root / "hfbtho_cpu"
            gpu_exe = root / "hfbtho_gpu"
            cpu_exe.touch()
            gpu_exe.touch()
            output_root = root / "output"
            args = mock.Mock(
                cpu_exe=cpu_exe,
                gpu_exe=gpu_exe,
                output_root=output_root,
                timeout_sec=1,
                tolerance=5.0e-6,
                allow_near_threshold_tail_rows=False,
                keep_existing=False,
                no_optout=True,
                accepted_hfb1002_stack=False,
                hfb995_constrained_densit_gpu_bridge_stack=False,
                hfb996_constrained_qp_mirror_skip_stack=False,
                hfb1005_constrained_local_density_mirror_stack=False,
                hfb1006_constrained_density_kinetic_packet_stack=False,
                hfb1007_constrained_finite_range_jx_packet_stack=False,
                hfb1009_constrained_initial_rkak_bootstrap_stack=False,
                hfb1012_constrained_local_field_shadow_stack=False,
                hfb1013_constrained_central_field_correction_shadow_stack=False,
                hfb1014_constrained_local_field_owner_repair_stack=False,
                hfb1015_constrained_quadrupole_correction_device_stack=False,
                hfb1016_constrained_finite_range_jx_csr_stack=False,
                hfb1025_constrained_densit_recovery_inject_stack=True,
                q40_lambda_boundary=False,
                hfb1026_constrained_cpu_hfbdiag_densit_gpu=False,
            )
            run_envs: list[tuple[str, dict[str, str]]] = []

            def fake_run_case(label, exe, selected_root, env_delta, timeout_sec, *, expected_sha256=""):
                del exe, timeout_sec, expected_sha256
                run_envs.append((label, dict(env_delta)))
                run_dir = selected_root / label
                run_dir.mkdir(parents=True, exist_ok=True)
                return run_dir

            with (
                mock.patch.object(check_constrained_gogny_gpu, "parse_args", return_value=args),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "verify_executable_pair",
                    return_value=(
                        {"manifest_binary_sha256": "cpu-sha"},
                        {"manifest_binary_sha256": "gpu-sha"},
                    ),
                ),
                mock.patch.object(check_constrained_gogny_gpu, "run_case", side_effect=fake_run_case),
                mock.patch.object(check_constrained_gogny_gpu, "compare"),
                mock.patch.object(check_constrained_gogny_gpu, "validate_source_default_constrained_gpu_field"),
                mock.patch.object(check_constrained_gogny_gpu, "validate_hfb1025_recovery_injection"),
                mock.patch.object(check_constrained_gogny_gpu, "validate_hfb1002_audit"),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(check_constrained_gogny_gpu.main(), 0)

            self.assertEqual(run_envs[0], ("fresh_cpu_oracle", {}))
            injected_label, injected_env = run_envs[1]
            control_label, control_env = run_envs[2]
            self.assertEqual(injected_label, "hfb1025_constrained_densit_recovery_inject_stack")
            self.assertEqual(injected_env[check_constrained_gogny_gpu.HFB1025_ENV_KEY], "1")
            self.assertEqual(control_label, "accepted_hfb1002_recovery_control")
            self.assertNotIn(check_constrained_gogny_gpu.HFB1025_ENV_KEY, control_env)
            self.assertEqual(
                {key: injected_env[key] for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS},
                {key: "1" for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS},
            )
            self.assertEqual(
                {key: control_env[key] for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS},
                {key: "1" for key in check_constrained_gogny_gpu.ACCEPTED_HFB1002_STACK_KEYS},
            )

    def test_constrained_checker_main_wires_strict_hfb1026_three_run_suite(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cpu_exe = root / "hfbtho_cpu"
            gpu_exe = root / "hfbtho_gpu"
            cpu_exe.touch()
            gpu_exe.touch()
            output_root = root / "output"
            args = argparse.Namespace(
                cpu_exe=cpu_exe,
                gpu_exe=gpu_exe,
                output_root=output_root,
                timeout_sec=1,
                tolerance=5.0e-6,
                allow_near_threshold_tail_rows=True,
                keep_existing=False,
                no_optout=False,
                accepted_hfb1002_stack=False,
                hfb995_constrained_densit_gpu_bridge_stack=False,
                hfb996_constrained_qp_mirror_skip_stack=False,
                hfb1005_constrained_local_density_mirror_stack=False,
                hfb1006_constrained_density_kinetic_packet_stack=False,
                hfb1007_constrained_finite_range_jx_packet_stack=False,
                hfb1009_constrained_initial_rkak_bootstrap_stack=False,
                hfb1012_constrained_local_field_shadow_stack=False,
                hfb1013_constrained_central_field_correction_shadow_stack=False,
                hfb1014_constrained_local_field_owner_repair_stack=False,
                hfb1015_constrained_quadrupole_correction_device_stack=False,
                hfb1016_constrained_finite_range_jx_csr_stack=False,
                hfb1025_constrained_densit_recovery_inject_stack=False,
                q40_lambda_boundary=False,
                hfb1026_constrained_cpu_hfbdiag_densit_gpu=True,
            )
            run_calls: list[tuple[str, dict[str, str]]] = []

            def fake_run_case(label, exe, selected_root, env_delta, timeout_sec, *, expected_sha256=""):
                del exe, timeout_sec, expected_sha256
                run_calls.append((label, dict(env_delta)))
                run_dir = selected_root / label
                run_dir.mkdir(parents=True, exist_ok=True)
                return run_dir

            with (
                mock.patch.object(check_constrained_gogny_gpu, "parse_args", return_value=args),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "verify_executable_pair",
                    return_value=(
                        {"manifest_binary_sha256": "cpu-sha"},
                        {"manifest_binary_sha256": "gpu-sha"},
                    ),
                ),
                mock.patch.object(check_constrained_gogny_gpu, "run_case", side_effect=fake_run_case),
                mock.patch.object(
                    check_constrained_gogny_gpu,
                    "validate_source_default_constrained_gpu_field",
                ) as validate_source_default,
                mock.patch.object(check_constrained_gogny_gpu, "validate_hfb1026_audit") as validate_hfb1026,
                mock.patch.object(check_constrained_gogny_gpu, "compare") as compare_runs,
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(check_constrained_gogny_gpu.main(), 0)

            self.assertEqual(
                run_calls,
                [
                    ("hfb1026_fresh_cpu_oracle", {}),
                    (
                        "hfb1026_source_default_gpu_control",
                        check_constrained_gogny_gpu.hfb1026_source_default_control_env(),
                    ),
                    (
                        "hfb1026_constrained_cpu_hfbdiag_densit_gpu_candidate",
                        check_constrained_gogny_gpu.hfb1026_constrained_cpu_hfbdiag_densit_gpu_env(),
                    ),
                ],
            )
            self.assertEqual(validate_source_default.call_count, 2)
            self.assertEqual(validate_source_default.call_args_list[0].kwargs, {})
            self.assertEqual(
                validate_source_default.call_args_list[1].kwargs,
                {"allow_optin_stack": True},
            )
            candidate_dir = output_root / "hfb1026_constrained_cpu_hfbdiag_densit_gpu_candidate"
            control_dir = output_root / "hfb1026_source_default_gpu_control"
            validate_hfb1026.assert_called_once_with(candidate_dir, control_dir)
            self.assertEqual(compare_runs.call_count, 3)
            self.assertTrue(
                all(call.kwargs == {"require_rows": True} for call in compare_runs.call_args_list)
            )
            self.assertFalse((output_root / "golden").exists())
            self.assertNotIn("constrained_optout_fallback", [label for label, _ in run_calls])

    def test_constrained_checker_validates_default_and_clean_optout_ownership(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=host_field_cpu_loop broyden=gpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=T\n",
                encoding="utf-8",
            )
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_source_default_constrained_gpu_field(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=host_field_cpu_loop broyden=gpu\n"
                "[GOGNY_RESIDENCY] gamdel_iter=2 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "returned to field_path=host"):
                check_constrained_gogny_gpu.validate_source_default_constrained_gpu_field(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=host_field_cpu_loop broyden=gpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=T\n"
                "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=1\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "leaked default-off constrained-stack markers"):
                check_constrained_gogny_gpu.validate_source_default_constrained_gpu_field(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n",
                encoding="utf-8",
            )
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_constrained_optout_fallback(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=host_field_cpu_loop broyden=gpu\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "still reported field_path=device"):
                check_constrained_gogny_gpu.validate_constrained_optout_fallback(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
                "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=1\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "leaked device-stack markers"):
                check_constrained_gogny_gpu.validate_constrained_optout_fallback(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
                "[GPU_PROFILE] hfb314_gogny_kernel_enqueue_wall call=1 sec=0.1\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "still launched profiled Gogny GPU work"):
                check_constrained_gogny_gpu.validate_constrained_optout_fallback(run_dir)

            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "never reported field_path=device"):
                check_constrained_gogny_gpu.validate_source_default_constrained_gpu_field(run_dir)

    def test_q40_boundary_validator_accepts_only_inactive_hfb992_gate_diagnostics(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field_cpu_loop broyden=cpu\n"
                "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
                "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=F fields=F\n"
                "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=F use_device=F\n",
                encoding="utf-8",
            )

            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(
                    run_dir,
                    require_hfb992_gate_diagnostics=True,
                )

    def test_q40_boundary_validator_rejects_active_or_incomplete_hfb992_gates(self) -> None:
        base_lines = (
            "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
            "field_source=host_field_cpu_loop broyden=cpu\n"
            "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
            "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=F fields=F\n"
            "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=F use_device=F\n"
        )
        mutations = {
            "hfbdiag_active": (
                "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=F",
                "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=T",
                "reported active=T",
            ),
            "sync_active": (
                "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=F",
                "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=T",
                "reported active=T",
            ),
            "missing_active": (
                "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=F",
                "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 enabled=F",
                "omitted active=F",
            ),
        }

        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            for name, (old, new, error) in mutations.items():
                with self.subTest(name=name):
                    (run_dir / "run.log").write_text(
                        base_lines.replace(old, new),
                        encoding="utf-8",
                    )
                    with self.assertRaisesRegex(RuntimeError, error):
                        check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(
                            run_dir,
                            require_hfb992_gate_diagnostics=True,
                        )

            (run_dir / "run.log").write_text(
                base_lines.replace(
                    "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=F use_device=F\n",
                    "",
                ),
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "emitted no HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE"):
                check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(
                    run_dir,
                    require_hfb992_gate_diagnostics=True,
                )

    def test_q40_boundary_validator_rejects_every_positive_constrained_owner_class(self) -> None:
        base_log = (
            "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
            "field_source=host_field_cpu_loop broyden=cpu\n"
            "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
            "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=1 active=F\n"
            "[HFB992_CONSTRAINED_HFBDIAG_SYNC_GATE] iter=1 active=F\n"
        )
        positive_markers = (
            "HFB992_CONSTRAINED_QP_BRIDGE",
            "HFB996_CONSTRAINED_QP_MIRROR_SKIP",
            "HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP",
            "HFB1009_CONSTRAINED_INITIAL_RKAK_BOOTSTRAP",
            "HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE",
            "HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR",
            "HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET",
            "HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET",
            "HFB1016_CONSTRAINED_FINITE_RANGE_JX_CSR",
            "HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH",
            "HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE",
            "HFB1014_CONSTRAINED_LOCAL_FIELD_OWNER_REPAIR",
            "HFB1015_CONSTRAINED_QUADRUPOLE_CORRECTION_DEVICE",
            "HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT",
            "HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU",
        )

        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            for marker in positive_markers:
                with self.subTest(marker=marker):
                    (run_dir / "run.log").write_text(
                        base_log + f"[{marker}] iter=2\n",
                        encoding="utf-8",
                    )
                    with self.assertRaisesRegex(RuntimeError, "activated constrained owner marker"):
                        check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(
                            run_dir,
                            require_hfb992_gate_diagnostics=True,
                        )

            (run_dir / "run.log").write_text(
                base_log + "field_source=device_constrained_local_field\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "activated constrained owner marker"):
                check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(
                    run_dir,
                    require_hfb992_gate_diagnostics=True,
                )

    def test_q40_boundary_validator_rejects_gpu_field_broyden_boundary_and_profiles(self) -> None:
        base_log = (
            "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
            "field_source=host_field_cpu_loop broyden=cpu\n"
            "[GOGNY_BOUNDARY] gamdel_iter=1 fields_device=F\n"
        )
        mutations = {
            "device_field": ("field_path=host", "field_path=device", "device Gogny field"),
            "gpu_broyden": ("broyden=cpu", "broyden=gpu", "GPU Broyden"),
            "device_boundary": ("fields_device=F", "fields_device=T", "device-authoritative fields"),
            "kernel_profile": (
                "",
                "[GPU_PROFILE] hfb314_gogny_kernel_enqueue_wall call=1 sec=0.1\n",
                "profiled Gogny GPU work",
            ),
            "pack_profile": (
                "",
                "[GPU_PROFILE] hfb314_gogny_pack_enqueue_wall call=1 sec=0.1\n",
                "profiled Gogny GPU work",
            ),
        }

        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            for name, (old, new, error) in mutations.items():
                with self.subTest(name=name):
                    candidate = base_log.replace(old, new, 1) if old else base_log + new
                    (run_dir / "run.log").write_text(candidate, encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, error):
                        check_constrained_gogny_gpu.validate_q40_lambda_boundary_fallback(run_dir)

    def test_constrained_hfb1002_checker_audit_validator_requires_batch_and_rejects_fallbacks(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 281632 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H hfb1000.lagrange.cnsmat 8 bytes 0.000001 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "[HFB998_CONSTRAINED_LOCAL_FIELD_DEVICE] source=device_constrained_local_field\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden rejected-path marker"):
                check_constrained_gogny_gpu.validate_hfb1002_audit(run_dir)

    def test_constrained_hfb995_checker_audit_validator_requires_gpu_densit_with_full_qp_mirror(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=2 mirror_mode=1 source=device_resident_qp_density",
                    "[GPU_AUDIT] D2H densit.ro 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.tau 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb994.lagrange.cnsmat 8 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RVqp 137360 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RUqp 137360 bytes 0.000001 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("hfb992.constrained_qp_bridge.RVqp", "hfb992.constrained_qp_bridge.REqp"),
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "expected pre-HFB996 full-QP mirror label missing"):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

            (run_dir / "run.log").write_text(good_log + "\n[GPU_DENSIT_FALLBACK] switching\n", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "GPU density fallback"):
                check_constrained_gogny_gpu.validate_hfb995_audit(run_dir)

    def test_constrained_hfb996_checker_audit_validator_requires_rv_ru_mirror_elimination(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=2 mirror_mode=1 source=device_resident_qp_density",
                    "[HFB996_CONSTRAINED_QP_MIRROR_SKIP] iter=2 it=1",
                    "[GPU_AUDIT] D2H densit.ro 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.tau 25600 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb994.lagrange.cnsmat 8 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.REqp 4032 bytes 0.000001 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RVqp 137360 bytes 0.000001 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden full-QP mirror audit label"):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

            (run_dir / "run.log").write_text(good_log.replace("HFB996_CONSTRAINED_QP_MIRROR_SKIP", ""), encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "missing HFB996 mirror-skip"):
                check_constrained_gogny_gpu.validate_hfb996_audit(run_dir)

    def test_constrained_hfb1025_validator_requires_ordered_full_host_recovery(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_lines = [
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device broyden=gpu",
                "[HFB996_CONSTRAINED_QP_MIRROR_SKIP] iter=2 it=1",
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2 it=1",
                "[HFB996_CONSTRAINED_QP_MIRROR_SKIP] iter=2 it=2",
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2 it=2",
                "[HFB1025_CONSTRAINED_DENSIT_RECOVERY_INJECT] iter=2 "
                "stage=post_density_epoch_invalidation rvru_n=T rvru_p=T re_n=T re_p=T",
                "[GPU_DENSIT_FALLBACK] switching to CPU density for remaining run at iteration 2",
                "[GPU_AUDIT] D2H hfb996.host_recovery.RVqpN 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb996.host_recovery.RUqpN 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb996.host_recovery.RVqpP 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb996.host_recovery.RUqpP 8 bytes 0.000001 s",
                "[HFB996_CONSTRAINED_QP_MIRROR_RECOVERY] consumer=cpu_densit_fallback",
                "[GPU_AUDIT] D2H hfb1001.lagrange_recovery.REqpN 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb1001.lagrange_recovery.REqpP 8 bytes 0.000001 s",
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY] consumer=cpu_getLagrange",
                "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RVqp 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.RUqp 8 bytes 0.000001 s",
                "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.REqp 8 bytes 0.000001 s",
                "[GOGNY_RESIDENCY] gamdel_iter=2 field_path=device broyden=gpu",
                "[GOGNY_RESIDENCY] iter=2 brin=device rkak=device density=host fields=device broyden=cpu",
                "HFBTHO_SOLVER ended without errors",
            ]
            good_log = "\n".join(good_lines) + "\n"
            (run_dir / "run.log").write_text(good_log, encoding="utf-8")

            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1025_recovery_injection(run_dir)

            missing_re = good_log.replace(
                "[GPU_AUDIT] D2H hfb1001.lagrange_recovery.REqpP 8 bytes 0.000001 s\n", ""
            )
            (run_dir / "run.log").write_text(missing_re, encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "recovery audit label"):
                check_constrained_gogny_gpu.validate_hfb1025_recovery_injection(run_dir)

            missing_later_mirror = good_log.replace(
                "[GPU_AUDIT] D2H hfb992.constrained_qp_bridge.REqp 8 bytes 0.000001 s\n", ""
            )
            (run_dir / "run.log").write_text(missing_later_mirror, encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "post-recovery HFB992 mirror"):
                check_constrained_gogny_gpu.validate_hfb1025_recovery_injection(run_dir)

            guard_failure = good_log.replace(
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY] consumer=cpu_getLagrange\n",
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY] consumer=cpu_getLagrange\n"
                "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_RECOVERY_GUARD] neutron_layout=F\n",
            )
            (run_dir / "run.log").write_text(guard_failure, encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "forbidden HFB1025 failure marker"):
                check_constrained_gogny_gpu.validate_hfb1025_recovery_injection(run_dir)

            reentered_skip = good_log.replace(
                "[GOGNY_RESIDENCY] gamdel_iter=2 field_path=device broyden=gpu\n",
                "[HFB996_CONSTRAINED_QP_MIRROR_SKIP] iter=3 it=1\n"
                "[GOGNY_RESIDENCY] gamdel_iter=2 field_path=device broyden=gpu\n",
            )
            (run_dir / "run.log").write_text(reentered_skip, encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "re-entered disabled post-recovery owner"):
                check_constrained_gogny_gpu.validate_hfb1025_recovery_injection(run_dir)

    def test_constrained_hfb1026_validator_accepts_exact_owner_and_transfer_contract(self) -> None:
        candidate_log = "\n".join(
            (
                "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s",
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU] iter=2 epoch=2 mirror_mode=1",
                "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 200 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RVqp 120 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 120 bytes 0.000001 s",
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU] iter=3 epoch=3 mirror_mode=1",
                "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 200 bytes 0.000001 s",
            )
        ) + "\n"
        control_log = "\n".join(
            (
                "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RVqp 120 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 120 bytes 0.000001 s",
            )
        ) + "\n"

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            candidate = root / "candidate"
            control = root / "control"
            candidate.mkdir()
            control.mkdir()
            (candidate / "run.log").write_text(candidate_log, encoding="utf-8")
            (control / "run.log").write_text(control_log, encoding="utf-8")

            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1026_audit(candidate, control)

            self.assertEqual(
                check_constrained_gogny_gpu.audit_transfer_totals(
                    candidate / "run.log", "H2D", "hfbdiag.RVqp"
                ),
                (2, 220),
            )

    def test_constrained_hfb1026_validator_rejects_false_owner_evidence(self) -> None:
        good_candidate = "\n".join(
            (
                "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s",
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU] iter=2 epoch=2 mirror_mode=1",
                "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 200 bytes 0.000001 s",
            )
        ) + "\n"
        control_log = (
            "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s\n"
            "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s\n"
        )
        mutations = {
            "early_iteration": (
                good_candidate.replace("iter=2 epoch=2", "iter=1 epoch=1"),
                "activated before iteration 2",
            ),
            "epoch_mismatch": (
                good_candidate.replace("epoch=2", "epoch=3"),
                "iter/epoch mismatch",
            ),
            "compact_mirror": (
                good_candidate.replace("mirror_mode=1", "mirror_mode=0"),
                "full density mirror",
            ),
            "missing_density_mirror": (
                good_candidate.replace(
                    "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 200 bytes 0.000001 s\n",
                    "",
                ),
                "does not equal marker count",
            ),
            "density_fallback": (
                good_candidate + "[GPU_DENSIT_FALLBACK] switching to CPU\n",
                "GPU density fallback",
            ),
            "cuda_failure": (
                good_candidate + "CUDA Error: invalid value\n",
                "failure marker",
            ),
            "old_owner_marker": (
                good_candidate + "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] iter=2\n",
                "old constrained-stack/recovery marker",
            ),
            "old_hfb992_owner_marker": (
                good_candidate + "[HFB992_CONSTRAINED_QP_BRIDGE] iter=2\n",
                "old constrained-stack/recovery marker",
            ),
            "active_hfb992_gate": (
                good_candidate + "[HFB992_CONSTRAINED_HFBDIAG_GATE] iter=2 active=T\n",
                "positive or malformed old gate marker",
            ),
            "old_recovery_marker": (
                good_candidate + "[HFB996_CONSTRAINED_QP_MIRROR_RECOVERY] consumer=cpu_densit\n",
                "old constrained-stack/recovery marker",
            ),
            "old_lagrange_audit": (
                good_candidate + "[GPU_AUDIT] D2H hfb994.lagrange.cnsmat 8 bytes 0.000001 s\n",
                "old constrained-stack/recovery audit",
            ),
            "densit_fallback_upload": (
                good_candidate + "[GPU_AUDIT] H2D densit_fallback.RVqp 100 bytes 0.000001 s\n",
                "redundantly uploaded QP data",
            ),
        }

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            candidate = root / "candidate"
            control = root / "control"
            candidate.mkdir()
            control.mkdir()
            (control / "run.log").write_text(control_log, encoding="utf-8")
            for name, (candidate_text, expected_error) in mutations.items():
                with self.subTest(name=name):
                    (candidate / "run.log").write_text(candidate_text, encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, expected_error):
                        check_constrained_gogny_gpu.validate_hfb1026_audit(candidate, control)

    def test_constrained_hfb1026_validator_rejects_extra_or_changed_hfbdiag_upload(self) -> None:
        good_candidate = "\n".join(
            (
                "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s",
                "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s",
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU] iter=2 epoch=2 mirror_mode=1",
                "[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 200 bytes 0.000001 s",
            )
        ) + "\n"
        good_control = (
            "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s\n"
            "[GPU_AUDIT] H2D hfbdiag.RUqp 100 bytes 0.000001 s\n"
        )
        mutations = {
            "extra_upload": good_candidate.replace(
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU]",
                "[GPU_AUDIT] H2D hfbdiag.RVqp 100 bytes 0.000001 s\n"
                "[HFB1026_CONSTRAINED_CPU_HFBDIAG_DENSIT_GPU]",
            ),
            "changed_bytes": good_candidate.replace("hfbdiag.RUqp 100 bytes", "hfbdiag.RUqp 104 bytes"),
        }

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            candidate = root / "candidate"
            control = root / "control"
            candidate.mkdir()
            control.mkdir()
            (control / "run.log").write_text(good_control, encoding="utf-8")
            for name, candidate_text in mutations.items():
                with self.subTest(name=name):
                    (candidate / "run.log").write_text(candidate_text, encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, "changed hfbdiag.*count/bytes"):
                        check_constrained_gogny_gpu.validate_hfb1026_audit(candidate, control)

            (candidate / "run.log").write_text(good_candidate, encoding="utf-8")
            (control / "run.log").write_text("", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "has no audited hfbdiag.RVqp publication"):
                check_constrained_gogny_gpu.validate_hfb1026_audit(candidate, control)

    def test_constrained_hfb1005_checker_audit_validator_requires_compact_density(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_bulk_with_norm_sums 51208 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("densit.ro_dj_bulk_with_norm_sums", "densit.full_bulk_with_norm_sums") + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required compact density audit label"):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H densit.full_bulk_with_norm_sums 281632 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1005_audit(run_dir)

    def test_constrained_hfb1006_checker_audit_validator_requires_fused_kinetic_packet(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET] iter=2 source=ro_dj_density_packet_kinetic_tail",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_kinetic_bulk_with_norm_sums 51224 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("densit.ro_dj_kinetic_bulk_with_norm_sums", "densit.ro_dj_bulk_with_norm_sums")
                + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required audit label"):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H expect.basic_reductions 80 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1006_audit(run_dir)

    def test_constrained_hfb1007_checker_audit_validator_requires_finite_range_jx_packet(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            good_log = "\n".join(
                (
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1001_CONSTRAINED_QP_EVAL_MIRROR_SKIP] iter=2",
                    "[HFB1002_CONSTRAINED_LAGRANGE_RESULT_BATCH] ite=2 slots=48",
                    "[HFB1005_CONSTRAINED_LOCAL_DENSITY_MIRROR] iter=2 source=cpu_field_authoritative_ro_dj_compact_density",
                    "[HFB1006_CONSTRAINED_DENSITY_KINETIC_PACKET] iter=2 source=ro_dj_density_packet_kinetic_tail",
                    "[HFB1007_CONSTRAINED_FINITE_RANGE_JX_PACKET] iter=2 source=finite_range_trace_plus_jx_packet",
                    "[GPU_AUDIT] D2H hfb1002.lagrange.cnsmat_batch 384 bytes 0.000001 s",
                    "[GPU_AUDIT] D2H densit.ro_dj_kinetic_bulk_with_norm_sums 51224 bytes 0.001000 s",
                    "[GPU_AUDIT] D2H gogny.trace_finite_range_jx_packet 112 bytes 0.001000 s",
                )
            )
            (run_dir / "run.log").write_text(good_log + "\n", encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log.replace("gogny.trace_finite_range_jx_packet", "gogny.trace_finite_range_packet") + "\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "missing required audit label"):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

            (run_dir / "run.log").write_text(
                good_log + "\n[GPU_AUDIT] D2H multipole.jx_from_rkak 64 bytes 0.001000 s\n",
                encoding="utf-8",
            )
            with self.assertRaisesRegex(RuntimeError, "forbidden fallback audit label"):
                check_constrained_gogny_gpu.validate_hfb1007_audit(run_dir)

    def test_iteration_row_normalization_ignores_timing_column(self) -> None:
        slow = "  29B 0.00000000 0.22 -0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 | -12.176 -14.870"
        fast = "  29B 0.00000000 0.20 -0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 | -12.176 -14.870"

        self.assertEqual(
            gogny_truth_set.normalized_iteration_row(slow),
            gogny_truth_set.normalized_iteration_row(fast),
        )

    def test_compare_reference_classifies_near_threshold_tail_without_passing_as_exact_rows(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run_dir = root / "run"
            run_dir.mkdir()
            reference = root / "reference.out"
            candidate = run_dir / "hfbtho.out"
            common_payload = "-0.000 -542.724908 50.0 3.520 3.482 | -10.877 3.600 -13.989 4.166 | -12.176 -14.870"
            reference.write_text(
                "\n".join(
                    (
                        f"  1B 0.00000001 0.20 {common_payload}",
                        f"  1N 0.00000000 0.20 {common_payload}",
                        " tEnergy: ehfb (qp)... -542.724908",
                    )
                )
                + "\n",
                encoding="utf-8",
            )
            candidate.write_text(
                "\n".join(
                    (
                        f"  1B 0.00000001 0.31 {common_payload}",
                        f"  2B 0.00000001 0.33 {common_payload}",
                        f"  2N 0.00000000 0.33 {common_payload}",
                        " tEnergy: ehfb (qp)... -542.724908",
                    )
                )
                + "\n",
                encoding="utf-8",
            )

            summary = gogny_truth_set.compare_reference_with_policy(
                candidate,
                reference,
                run_dir,
                compare_rows=True,
            )

        self.assertEqual(summary["rows_physics_diff_status"], gogny_truth_set.NEAR_THRESHOLD_ROW_STATUS)
        self.assertIn("near_threshold_tail", summary["rows_physics_diff_reason"])
        self.assertEqual(summary["current_rows"], "3")
        self.assertEqual(summary["reference_rows"], "2")

    def test_reference_comparison_failure_policy_preserves_only_intentional_allowances(self) -> None:
        matching = {
            "reference_energy": "-542.724908",
            "energy_diff": "0",
            "final_observable_diff": "0",
            "rows_physics_diff_status": "0",
        }

        accepted = {
            "unreferenced_smoke": {
                "reference_energy": "",
                "energy_diff": "nan",
                "final_observable_diff": "",
                "rows_physics_diff_status": "no_reference",
            },
            "row_skip_policy": {**matching, "rows_physics_diff_status": "skip_policy"},
            "near_threshold_tail": {
                **matching,
                "rows_physics_diff_status": gogny_truth_set.NEAR_THRESHOLD_ROW_STATUS,
            },
        }
        for label, summary in accepted.items():
            with self.subTest(label=label):
                self.assertFalse(gogny_truth_set.reference_comparison_failed(summary))

        rejected = {
            "reported_energy_delta": {**matching, "energy_diff": "2.1e-5"},
            "ordinary_row_mismatch": {**matching, "rows_physics_diff_status": "1"},
            "available_reference_missing_energy": {**matching, "reference_energy": ""},
        }
        for label, summary in rejected.items():
            with self.subTest(label=label):
                self.assertTrue(gogny_truth_set.reference_comparison_failed(summary))

    def test_gpu_profile_audit_summary_records_top_kernel_timing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run_log = root / "run.log"
            out_path = root / "gpu_profile_summary.tsv"
            run_log.write_text(
                "\n".join(
                    (
                        "[GPU_PROFILE] coulomb.vc_build_kernel epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.125000",
                        "[GPU_PROFILE] coulomb.vc_matvec_kernel epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.002000",
                        "[GPU_PROFILE] coulomb.vc_matvec_kernel epoch=3 nghl=1600 nleg=30 cache=cached seconds=  0.003000",
                        "[GPU_PROFILE] coulomb.vc_takeover_total_wall epoch=2 nghl=1600 nleg=30 cache=build seconds=  0.140000",
                    )
                )
                + "\n",
                encoding="utf-8",
            )

            summary = gogny_truth_set.parse_gpu_profile_audit(run_log, out_path)

            self.assertEqual(summary["gpu_profile_time_sec"], "0.140000")
            self.assertEqual(summary["top_gpu_profile_1"], "coulomb.vc_takeover_total_wall:0.140s/1x")
            self.assertEqual(summary["top_gpu_profile_2"], "coulomb.vc_build_kernel:0.125s/1x")
            with out_path.open(newline="") as handle:
                rows = list(csv.DictReader(handle, delimiter="\t"))
            self.assertEqual(rows[0]["label"], "coulomb.vc_takeover_total_wall")
            self.assertEqual(rows[2]["count"], "2")

    def test_sanitized_run_environment_drops_ambient_hfbtho_switches(self) -> None:
        env, removed = gogny_truth_set.sanitized_run_environment(
            {"HFBTHO_EXPLICIT": "1", "OMP_NUM_THREADS": "4"},
            {
                "PATH": "/usr/bin",
                "CUDA_VISIBLE_DEVICES": "0",
                "HFBTHO_AMBIENT_LEAK": "1",
                "HFBTHO_EXPLICIT": "ambient-value",
            },
        )

        self.assertEqual(removed, ("HFBTHO_AMBIENT_LEAK", "HFBTHO_EXPLICIT"))
        self.assertNotIn("HFBTHO_AMBIENT_LEAK", env)
        self.assertEqual(env["HFBTHO_EXPLICIT"], "1")
        self.assertEqual(env["OMP_NUM_THREADS"], "4")
        self.assertEqual(env["CUDA_VISIBLE_DEVICES"], "0")

    def test_source_default_gpu_modes_do_not_force_ownership_switches(self) -> None:
        self.assertEqual(
            gogny_truth_set.mode_env("gpu-default"),
            {"HFBTHO_GOGNY_RESIDENCY_TRACE": "1"},
        )
        self.assertEqual(
            gogny_truth_set.mode_env("gpu-audit"),
            {
                "HFBTHO_GOGNY_RESIDENCY_TRACE": "1",
                "HFBTHO_GPU_TRANSFER_AUDIT": "1",
            },
        )
        for mode in ("gpu-large-device", "gpu-large-device-expect"):
            with self.subTest(mode=mode):
                env = gogny_truth_set.mode_env(mode)
                self.assertEqual(env["HFBTHO_RKAK_DEVICE_BUILD"], "1")
                self.assertEqual(env["HFBTHO_GOGNY_GPU_BROYDEN"], "1")

    def test_gpu_execution_lock_blocks_another_process(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            lock_path = Path(tmp) / "gpu.lock"
            probe = (
                "import fcntl, sys; "
                "handle = open(sys.argv[1], 'a+'); "
                "blocked = False; "
                "\ntry:\n fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)"
                "\nexcept BlockingIOError:\n blocked = True"
                "\nsys.exit(0 if blocked else 1)\n"
            )
            with gogny_truth_set.gpu_execution_lock("gpu-audit", lock_path):
                result = subprocess.run(
                    [sys.executable, "-c", probe, str(lock_path)],
                    check=False,
                    capture_output=True,
                    text=True,
                )

            self.assertEqual(result.returncode, 0, result.stderr)

    def test_runtime_evidence_parser_records_device_ownership_without_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=0 field_path=host pack_fallback=yes broyden=cpu\n"
                "[GOGNY_RESIDENCY] iter=2 brin=device rkak=device density=device fields=device broyden=gpu\n"
                "[HFB995_CONSTRAINED_DENSIT_GPU_BRIDGE] source=device_resident_qp_density\n"
                "[GOGNY_RESIDENCY] pack_fallback=no\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)

            self.assertEqual(evidence["device_ownership_observed"], "true")
            self.assertGreater(int(evidence["device_ownership_markers"]), 0)
            self.assertIn("resident_component_device", evidence["device_ownership_evidence"])
            self.assertEqual(evidence["terminal_residency_iter"], "2")
            self.assertEqual(evidence["terminal_field_iter"], "0")
            self.assertEqual(evidence["terminal_fields_owner"], "device")
            self.assertEqual(evidence["terminal_field_path_owner"], "host")
            self.assertEqual(evidence["terminal_device_authority_observed"], "false")
            self.assertEqual(evidence["fallback_observed"], "false")
            self.assertEqual(evidence["host_only_observed"], "false")

    def test_runtime_evidence_parser_records_host_only_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] iter=2 brin=host rkak=host density=host fields=host broyden=cpu\n"
                "[GPU_DENSIT_FALLBACK] switching to host density\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)

            self.assertEqual(evidence["device_ownership_observed"], "false")
            self.assertEqual(evidence["fallback_observed"], "true")
            self.assertGreater(int(evidence["fallback_markers"]), 0)
            self.assertEqual(evidence["host_only_observed"], "true")

    def test_hfb1022_requested_layout_requires_consistent_active_marker(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                "[HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN] "
                "active_pairs=72031 total_terms=88965100 unique_templates=1411 "
                "unique_terms=1742680 replication=5.105074e+01 max_reuse=221 "
                "kind1_pairs=36697 kind2_pairs=35334 kind1_terms=45504280 "
                "kind2_terms=43460820 verified_terms=88965100 status=active "
                "compact_mib=47.084 saved_mib=2328.540\n",
                encoding="utf-8",
            )
            status = gogny_truth_set.requested_termcache_layout_status(
                {"HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1"},
                run_dir,
            )
            self.assertEqual(status, "")

    def test_hfb1022_requested_layout_fallback_is_visible_and_invalid(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            run_log = run_dir / "run.log"
            run_log.write_text(
                "[HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN] active_pairs=72031 "
                "total_terms=88965100 status=fallback reason=device_allocation_failed\n",
                encoding="utf-8",
            )
            status = gogny_truth_set.requested_termcache_layout_status(
                {"HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1"},
                run_dir,
            )
            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
            self.assertEqual(status, "hfb1022_activation_fallback")
            self.assertEqual(evidence["fallback_observed"], "true")
            self.assertIn("termcache_layout_fallback_status", evidence["fallback_evidence"])

    def test_hfb1022_requested_layout_missing_or_competing_marker_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text("", encoding="utf-8")
            env = {"HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1"}
            self.assertEqual(
                gogny_truth_set.requested_termcache_layout_status(env, run_dir),
                "hfb1022_activation_count_0",
            )
            (run_dir / "run.log").write_text(
                "[HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN] active_pairs=1 total_terms=1 "
                "unique_templates=1 unique_terms=1 replication=1.0 max_reuse=1 "
                "kind1_pairs=1 kind2_pairs=0 "
                "kind1_terms=1 kind2_terms=0 verified_terms=1 status=active "
                "compact_mib=1 saved_mib=1\n"
                "[HFB1021_PHASE2_TERMCACHE_U24_WORDPACK] active_pairs=1 total_terms=1 "
                "status=fallback reason=allocation_failed\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_termcache_layout_status(env, run_dir),
                "hfb1022_competing_layout_marker",
            )

    def test_hfb1022_requested_layout_rejects_malformed_or_inconsistent_telemetry(self) -> None:
        base_fields = {
            "active_pairs": "4",
            "total_terms": "20",
            "unique_templates": "2",
            "unique_terms": "5",
            "replication": "4.0",
            "max_reuse": "3",
            "kind1_pairs": "2",
            "kind2_pairs": "2",
            "kind1_terms": "12",
            "kind2_terms": "8",
            "verified_terms": "20",
            "status": "active",
            "compact_mib": "1.0",
            "saved_mib": "2.0",
        }
        env = {"HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1"}
        cases = {
            "missing_max_reuse": (
                {key: value for key, value in base_fields.items() if key != "max_reuse"},
                "hfb1022_activation_telemetry_malformed",
            ),
            "negative_partition": (
                base_fields | {"kind1_pairs": "-1", "kind2_pairs": "5"},
                "hfb1022_activation_telemetry_inconsistent",
            ),
            "nonfinite_saved": (
                base_fields | {"saved_mib": "inf"},
                "hfb1022_activation_telemetry_inconsistent",
            ),
            "wrong_replication": (
                base_fields | {"replication": "3.0"},
                "hfb1022_activation_telemetry_inconsistent",
            ),
            "reuse_out_of_bounds": (
                base_fields | {"max_reuse": "5"},
                "hfb1022_activation_telemetry_inconsistent",
            ),
        }
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            for name, (fields, expected) in cases.items():
                with self.subTest(name=name):
                    payload = " ".join(f"{key}={value}" for key, value in fields.items())
                    (run_dir / "run.log").write_text(
                        f"[HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN] {payload}\n",
                        encoding="utf-8",
                    )
                    self.assertEqual(
                        gogny_truth_set.requested_termcache_layout_status(env, run_dir),
                        expected,
                    )

    def test_hfb1023_requested_shadow_requires_every_call_bit_exact(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            payload = (
                "mode=shadow status=verified pairs=72031/72031 "
                "terms=88965100/88965100 claims=144062/144062 "
                "duplicate_claims=0 mismatches=0 checked_values=3468750 "
                "first_field=18446744073709551615 "
                "first_index=18446744073709551615 "
                "production_bits=0000000000000000 shadow_bits=0000000000000000"
            )
            (run_dir / "run.log").write_text(
                "[HFB1023_PHASE2_TERMORDER_OWNER] iter=1 epoch=1 "
                "epoch_calls=1 exact_calls=1 "
                + payload
                + "\n"
                + "[HFB1023_PHASE2_TERMORDER_OWNER] iter=2 epoch=1 "
                "epoch_calls=2 exact_calls=2 "
                + payload
                + "\n",
                encoding="utf-8",
            )
            status = gogny_truth_set.requested_hfb1023_shadow_status(
                {"HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW": "1"},
                run_dir,
            )
            self.assertEqual(status, "")

    def test_hfb1023_requested_shadow_rejects_fallback_and_missing_marker(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            env = {"HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW": "1"}
            (run_dir / "run.log").write_text("", encoding="utf-8")
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_shadow_status(
                    {"HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW": "false"},
                    run_dir,
                ),
                "",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_shadow_status(env, run_dir),
                "hfb1023_shadow_marker_missing",
            )
            (run_dir / "run.log").write_text(
                "[HFB1023_PHASE2_TERMORDER_OWNER] iter=1 mode=shadow "
                "status=fallback reason=outside_exact_int_termcache_envelope\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_shadow_status(env, run_dir),
                "hfb1023_shadow_fallback",
            )
            evidence = gogny_truth_set.parse_observed_runtime_evidence(
                run_dir / "run.log"
            )
            self.assertEqual(evidence["fallback_observed"], "true")
            (run_dir / "run.log").write_text(
                "[GPU_ERROR] [HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER] "
                "iter=1 mode=owner status=rejected reason=candidate_launch_failed\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {gogny_truth_set.HFB1024_OWNER_ENV: "1"}, run_dir
                ),
                "hfb1024_owner_rejected",
            )

    def test_hfb1023_requested_shadow_rejects_incomplete_telemetry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                "[HFB1023_PHASE2_TERMORDER_OWNER] iter=1 mode=shadow "
                "status=verified epoch=1 epoch_calls=1 exact_calls=1 "
                "pairs=72030/72031 "
                "terms=88965100/88965100 claims=144060/144062 "
                "duplicate_claims=0 mismatches=0 checked_values=3468750 "
                "first_field=18446744073709551615 "
                "first_index=18446744073709551615 "
                "production_bits=0000000000000000 shadow_bits=0000000000000000\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_shadow_status(
                    {"HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW": "1"},
                    run_dir,
                ),
                "hfb1023_shadow_telemetry_inconsistent",
            )

    def test_hfb1024_requested_shadow_requires_census_and_raw_exactness(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            census = (
                "[HFB1024_PHASE2_KIND_CENSUS] status=active "
                "active_pairs=72031 total_terms=88965100 "
                "visited_pairs=72031 zero_pairs=0 kind1_pairs=36697 "
                "kind2_pairs=35334 mixed_pairs=0 invalid_pairs=0 "
                "kind1_terms=45504280 kind2_terms=43460820 "
                "observed_terms=88965100 mapped_pairs=72031 "
                "owner_claims=144062 duplicate_claims=0 "
                "executable_kind1_terms=45504280 "
                "executable_kind2_terms=43460820 pair_dispatch_errors=0 "
                "pruned_atomic_updates=173843280\n"
            )
            payload = (
                "mode=shadow status=verified epoch=1 "
                "active_pairs=72031 zero_pairs=0 kind1_pairs=36697 "
                "kind2_pairs=35334 kind1_terms=45504280 "
                "kind2_terms=43460820 mapped_pairs=72031 "
                "owner_claims=144062 duplicate_claims=0 "
                "pair_dispatch_errors=0 pruned_atomic_updates=173843280 "
                "stats_prefix_nonzero=0 mismatches=0 checked_values=3468750 "
                "first_field=18446744073709551615 "
                "first_index=18446744073709551615 "
                "production_bits=0000000000000000 "
                "shadow_bits=0000000000000000"
            )
            (run_dir / "run.log").write_text(
                census
                + "[HFB1024_PHASE2_KIND2_ZERO_DIRECT] iter=92 exact_calls=1 "
                + payload
                + "\n"
                + "[HFB1024_PHASE2_KIND2_ZERO_DIRECT] iter=92 exact_calls=2 "
                + payload
                + "\n",
                encoding="utf-8",
            )
            status = gogny_truth_set.requested_hfb1024_shadow_status(
                {
                    "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW": "yes",
                    "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW_ITER": "92",
                },
                run_dir,
            )
            self.assertEqual(status, "")

    def test_hfb1024_requested_shadow_rejects_missing_or_fallback_census(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            env = {"HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW": "1"}
            (run_dir / "run.log").write_text("", encoding="utf-8")
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_shadow_status(
                    {"HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW": "off"},
                    run_dir,
                ),
                "",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_shadow_status(env, run_dir),
                "hfb1024_census_marker_missing",
            )
            (run_dir / "run.log").write_text(
                "[HFB1024_PHASE2_KIND_CENSUS] status=fallback "
                "reason=allocation_failed\n"
                "[HFB1024_PHASE2_KIND2_ZERO_DIRECT] iter=1 mode=shadow "
                "status=fallback reason=census_unavailable\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_shadow_status(env, run_dir),
                "hfb1024_census_fallback",
            )
            evidence = gogny_truth_set.parse_observed_runtime_evidence(
                run_dir / "run.log"
            )
            self.assertEqual(evidence["fallback_observed"], "true")

    def test_hfb1024_requested_shadow_rejects_ownership_inconsistency(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                "[HFB1024_PHASE2_KIND_CENSUS] status=active "
                "active_pairs=2 total_terms=10 visited_pairs=2 zero_pairs=0 "
                "kind1_pairs=1 kind2_pairs=1 mixed_pairs=0 invalid_pairs=0 "
                "kind1_terms=6 kind2_terms=4 observed_terms=10 "
                "mapped_pairs=2 owner_claims=4 duplicate_claims=1 "
                "executable_kind1_terms=6 executable_kind2_terms=4 "
                "pair_dispatch_errors=0 pruned_atomic_updates=16\n"
                "[HFB1024_PHASE2_KIND2_ZERO_DIRECT] iter=1 mode=shadow "
                "status=verified epoch=1 exact_calls=1 active_pairs=2 "
                "zero_pairs=0 kind1_pairs=1 kind2_pairs=1 kind1_terms=6 "
                "kind2_terms=4 mapped_pairs=2 owner_claims=4 "
                "duplicate_claims=1 pair_dispatch_errors=0 "
                "pruned_atomic_updates=16 stats_prefix_nonzero=0 "
                "mismatches=0 checked_values=12 "
                "first_field=18446744073709551615 "
                "first_index=18446744073709551615 "
                "production_bits=0000000000000000 "
                "shadow_bits=0000000000000000\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_shadow_status(
                    {"HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW": "1"},
                    run_dir,
                ),
                "hfb1024_census_telemetry_inconsistent",
            )

    def test_hfb1023_requested_owner_requires_complete_call_coverage(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1)
                + self.hfb1024_residency_marker(1)
                + self.hfb1023_owner_marker(2, 2, path="serial")
                + self.hfb1024_residency_marker(2),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(
                    {gogny_truth_set.HFB1023_OWNER_ENV: "yes"}, run_dir
                ),
                "",
            )

    def test_hfb1023_requested_owner_rejects_invalid_env_every_conflict_and_missing_marker(
        self,
    ) -> None:
        expected_conflicts = {
            "HFBTHO_HFB1023_PHASE2_TERMORDER_OWNER_SHADOW",
            "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW",
            "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER",
            "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN",
            "HFBTHO_HFB1021_PHASE2_TERMCACHE_U24_WORDPACK",
            "HFBTHO_HFB982_PHASE2_TERMCACHE_U24",
            "HFBTHO_HFB342_DETERMINISTIC_GOGNY_PHASE2",
            "HFBTHO_HFB377_PHASE2_SHADOW_COLUMN_TRACE",
            "HFBTHO_HFB343_ZRHO_POINT_TRACE",
            "HFBTHO_HFB979_GOGNY_PHASE_GRAPH",
        }
        self.assertEqual(
            set(gogny_truth_set.HFB1023_OWNER_CONFLICT_ENVS), expected_conflicts
        )
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text("", encoding="utf-8")
            owner = gogny_truth_set.HFB1023_OWNER_ENV
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(
                    {owner: "off"}, run_dir
                ),
                "",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(
                    {owner: "maybe"}, run_dir
                ),
                "hfb1023_owner_env_malformed",
            )
            for conflict in sorted(expected_conflicts):
                with self.subTest(conflict=conflict):
                    self.assertEqual(
                        gogny_truth_set.requested_hfb1023_owner_status(
                            {owner: "1", conflict: "true"}, run_dir
                        ),
                        "hfb1023_owner_conflicting_switch",
                    )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(
                    {owner: "1"}, run_dir
                ),
                "hfb1023_owner_marker_missing",
            )

    def test_hfb1023_requested_owner_rejects_fallback_and_rejection(self) -> None:
        owner_env = {gogny_truth_set.HFB1023_OWNER_ENV: "1"}
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1, status="fallback"),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_fallback",
            )
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1, status="rejected"),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_rejected",
            )

    def test_hfb1023_requested_owner_rejects_malformed_and_inconsistent_dispatch(
        self,
    ) -> None:
        owner_env = {gogny_truth_set.HFB1023_OWNER_ENV: "1"}
        malformed = (
            "[HFB1023_PHASE2_TERMORDER_OWNER] iter=1 mode=owner status=owned "
            "owner_calls=1 path=pipeline launches=210/210\n"
        )
        inconsistent_markers = {
            "wrong_path": self.hfb1023_owner_marker(1, 1, path="graph"),
            "wrong_call_counter": self.hfb1023_owner_marker(1, 2),
            "launch_mismatch": self.hfb1023_owner_marker(
                1, 1, launches="209/210"
            ),
            "active_pair_mismatch": self.hfb1023_owner_marker(
                1, 1, active_pairs="72030/72031"
            ),
            "zero_launches": self.hfb1023_owner_marker(1, 1, launches="0/0"),
        }
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(malformed, encoding="utf-8")
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_telemetry_malformed",
            )
            for name, marker in inconsistent_markers.items():
                with self.subTest(name=name):
                    (run_dir / "run.log").write_text(marker, encoding="utf-8")
                    self.assertEqual(
                        gogny_truth_set.requested_hfb1023_owner_status(
                            owner_env, run_dir
                        ),
                        "hfb1023_owner_telemetry_inconsistent",
                    )
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1)
                + self.hfb1024_residency_marker(1)
                + self.hfb1023_owner_marker(
                    2, 2, launches="211/211", active_pairs="72032/72032"
                )
                + self.hfb1024_residency_marker(2),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_telemetry_inconsistent",
            )

    def test_hfb1023_requested_owner_rejects_residency_and_call_coverage_gaps(
        self,
    ) -> None:
        owner_env = {gogny_truth_set.HFB1023_OWNER_ENV: "1"}
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1), encoding="utf-8"
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_residency_marker_missing",
            )

            invalid_residency = (
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=device_field_kernel pack_fallback=no "
                "brout_d2h_for_cpu_mix=yes brin_h2d_after_cpu_mix=no broyden=gpu\n"
            )
            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1) + invalid_residency,
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_residency_inconsistent",
            )

            (run_dir / "run.log").write_text(
                self.hfb1023_owner_marker(1, 1)
                + self.hfb1024_residency_marker(1)
                + self.hfb1024_residency_marker(2),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1023_owner_status(owner_env, run_dir),
                "hfb1023_owner_call_coverage_inconsistent",
            )

    def test_hfb1024_requested_owner_requires_complete_candidate_call_coverage(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                self.hfb1024_census_marker()
                + self.hfb1024_owner_marker(1, 1)
                + self.hfb1024_residency_marker(1)
                + self.hfb1024_owner_marker(2, 2, path="serial")
                + self.hfb1024_residency_marker(2),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {gogny_truth_set.HFB1024_OWNER_ENV: "yes"}, run_dir
                ),
                "",
            )

    def test_hfb1024_requested_owner_rejects_invalid_env_conflict_and_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text("", encoding="utf-8")
            owner = gogny_truth_set.HFB1024_OWNER_ENV
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {owner: "off"}, run_dir
                ),
                "",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {owner: "maybe"}, run_dir
                ),
                "hfb1024_owner_env_malformed",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {
                        owner: "1",
                        "HFBTHO_HFB1024_PHASE2_KIND2_ZERO_DIRECT_SHADOW": "1",
                    },
                    run_dir,
                ),
                "hfb1024_owner_conflicting_switch",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {owner: "1"}, run_dir
                ),
                "hfb1024_owner_marker_missing",
            )
            (run_dir / "run.log").write_text(
                "[HFB1024_PHASE2_KIND2_ZERO_DIRECT_OWNER] iter=1 mode=owner "
                "status=fallback reason=outside_exact_int_termcache_envelope\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    {owner: "1"}, run_dir
                ),
                "hfb1024_owner_fallback",
            )
            evidence = gogny_truth_set.parse_observed_runtime_evidence(
                run_dir / "run.log"
            )
            self.assertEqual(evidence["fallback_observed"], "true")

    def test_hfb1024_requested_owner_rejects_dispatch_and_residency_inconsistency(self) -> None:
        owner_env = {gogny_truth_set.HFB1024_OWNER_ENV: "1"}
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            (run_dir / "run.log").write_text(
                self.hfb1024_census_marker()
                + self.hfb1024_owner_marker(1, 1, canonical_launches=1)
                + self.hfb1024_residency_marker(1),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    owner_env, run_dir
                ),
                "hfb1024_owner_telemetry_inconsistent",
            )

            (run_dir / "run.log").write_text(
                self.hfb1024_census_marker()
                + self.hfb1024_owner_marker(1, 1)
                + self.hfb1024_residency_marker(1)
                + self.hfb1024_residency_marker(2),
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    owner_env, run_dir
                ),
                "hfb1024_owner_call_coverage_inconsistent",
            )

            (run_dir / "run.log").write_text(
                self.hfb1024_census_marker()
                + self.hfb1024_owner_marker(1, 1)
                + "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=host "
                "field_source=host_field pack_fallback=yes\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    owner_env, run_dir
                ),
                "hfb1024_owner_residency_inconsistent",
            )

            # Device-field ownership is insufficient if the iteration still
            # crosses the CPU-mixing boundary.  Require the complete residency
            # packet rather than silently accepting missing or host values.
            for mixing_packet in (
                "brout_d2h_for_cpu_mix=yes brin_h2d_after_cpu_mix=yes broyden=cpu",
                "brout_d2h_for_cpu_mix=no brin_h2d_after_cpu_mix=no",
                "",
            ):
                (run_dir / "run.log").write_text(
                    self.hfb1024_census_marker()
                    + self.hfb1024_owner_marker(1, 1)
                    + "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                    "field_source=device_field_kernel pack_fallback=no "
                    + mixing_packet
                    + "\n",
                    encoding="utf-8",
                )
                self.assertEqual(
                    gogny_truth_set.requested_hfb1024_owner_status(
                        owner_env, run_dir
                    ),
                    "hfb1024_owner_residency_inconsistent",
                )

            # The terminal no-mixing pass reports broyden=cpu even when it
            # performs no host mix and crosses neither transfer boundary.
            # Treat the explicit transfer flags as the ownership boundary.
            (run_dir / "run.log").write_text(
                self.hfb1024_census_marker()
                + self.hfb1024_owner_marker(1, 1)
                + "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=device_field_kernel pack_fallback=no "
                "brout_d2h_for_cpu_mix=no brin_h2d_after_cpu_mix=no "
                "broyden=cpu\n",
                encoding="utf-8",
            )
            self.assertEqual(
                gogny_truth_set.requested_hfb1024_owner_status(
                    owner_env, run_dir
                ),
                "",
            )

    def test_transient_rkak_build_marker_cannot_promote_host_only_execution(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[RKAK_DEVICE_BUILD] iter=2 it=1 blocks=24 cpu_arith=F\n"
                "[GOGNY_RESIDENCY] iter=2 brin=host rkak=host density=host fields=host "
                "broyden=cpu pack_fallback=no\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
            ok, reason = gogny_truth_set.promotion_observed_ownership_ok(evidence)

            self.assertEqual(evidence["device_ownership_observed"], "false")
            self.assertEqual(evidence["device_ownership_markers"], "0")
            self.assertEqual(evidence["host_only_observed"], "true")
            self.assertFalse(ok)
            self.assertEqual(reason, "host_only_execution_observed")

    def test_explicit_device_field_with_host_pack_is_not_a_whole_solver_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=4 field_path=device "
                "pack_fallback=yes brout_d2h_for_cpu_mix=no brin_h2d_after_cpu_mix=no broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=4 brin=device rkak=device density=host fields=device broyden=cpu\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
            evidence["capability_class"] = "constrained-d1s-field"
            ok, _ = gogny_truth_set.promotion_observed_ownership_ok(evidence)

            self.assertEqual(evidence["device_ownership_observed"], "true")
            self.assertEqual(evidence["fallback_observed"], "false")
            self.assertEqual(
                evidence["structured_nonzero_pack_fallback_observed"], "true"
            )
            self.assertTrue(ok)

    def test_terminal_host_transition_cannot_be_promoted_after_device_activity(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=3 field_path=device broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=3 brin=device rkak=device density=device fields=device broyden=gpu\n"
                "[GOGNY_RESIDENCY] gamdel_iter=4 field_path=host broyden=cpu\n"
                "[GOGNY_RESIDENCY] iter=4 brin=host rkak=host density=host fields=host broyden=cpu\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
            ok, reason = gogny_truth_set.promotion_observed_ownership_ok(evidence)

            self.assertEqual(evidence["device_ownership_observed"], "true")
            self.assertEqual(evidence["terminal_device_authority_observed"], "false")
            self.assertEqual(evidence["host_only_observed"], "true")
            self.assertFalse(ok)
            self.assertEqual(reason, "host_only_execution_observed")

    def test_stderr_only_fallback_disqualifies_terminal_device_ownership(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run_log = root / "run.log"
            stderr_log = root / "stderr.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=4 field_path=device broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=4 brin=device rkak=device density=device fields=device broyden=gpu\n",
                encoding="utf-8",
            )
            stderr_log.write_text("[GPU_DENSIT_FALLBACK] switching to host\n", encoding="utf-8")

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log, stderr_log)
            ok, reason = gogny_truth_set.promotion_observed_ownership_ok(evidence)

            self.assertEqual(evidence["terminal_device_authority_observed"], "true")
            self.assertEqual(evidence["fallback_observed"], "true")
            self.assertFalse(ok)
            self.assertIn("fallback_observed", reason)

    def test_unconstrained_terminal_host_field_source_or_pack_cannot_promote(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            template = (
                "[GOGNY_RESIDENCY] gamdel_iter=4 field_path=device "
                "field_source={source} pack_fallback={pack} broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=4 brin=device rkak=device density=device "
                "fields=device field_source={source} broyden=gpu\n"
            )
            for source, pack, expected_reason in (
                ("host_field_cpu_loop", "no", "terminal_field_source_not_promotable_device"),
                ("device_field_d2h_host_pack", "no", "terminal_field_source_not_promotable_device"),
                ("device_field_cpu_pack_gogny_order", "no", "terminal_field_source_not_promotable_device"),
                ("device_field_kernel", "yes", "structured_nonzero_pack_fallback_observed"),
            ):
                with self.subTest(source=source, pack=pack):
                    run_log.write_text(template.format(source=source, pack=pack), encoding="utf-8")
                    evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
                    evidence["capability_class"] = "large-even-even-stable"
                    ok, reason = gogny_truth_set.promotion_observed_ownership_ok(evidence)
                    self.assertFalse(ok)
                    self.assertIn(expected_reason, reason)

    def test_transient_nonzero_pack_fallback_rejects_unconstrained_promotion(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_log = Path(tmp) / "run.log"
            run_log.write_text(
                "[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
                "field_source=device_field_kernel pack_fallback=yes broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=1 brin=device rkak=device density=device "
                "fields=device broyden=gpu\n"
                "[GOGNY_RESIDENCY] gamdel_iter=2 field_path=device "
                "field_source=device_field_kernel pack_fallback=no broyden=gpu\n"
                "[GOGNY_RESIDENCY] iter=2 brin=device rkak=device density=device "
                "fields=device broyden=gpu\n",
                encoding="utf-8",
            )

            evidence = gogny_truth_set.parse_observed_runtime_evidence(run_log)
            evidence["capability_class"] = "large-even-even-fast-eligible"
            ok, reason = gogny_truth_set.promotion_observed_ownership_ok(evidence)

            self.assertEqual(evidence["fallback_observed"], "false")
            self.assertEqual(
                evidence["structured_nonzero_pack_fallback_observed"], "true"
            )
            self.assertEqual(evidence["structured_nonzero_pack_fallback_markers"], "1")
            self.assertFalse(ok)
            self.assertIn("structured_nonzero_pack_fallback_observed", reason)

    def write_promotion_summary(self, path: Path, row: dict[str, str]) -> None:
        fields = [
            "case",
            "mode",
            "capability_class",
            "support_tier",
            "fallback_expected",
            "fallback_reason",
            "device_ownership_observed",
            "device_ownership_markers",
            "device_ownership_evidence",
            "terminal_device_authority_observed",
            "terminal_device_authority_evidence",
            "terminal_brin_owner",
            "terminal_rkak_owner",
            "terminal_density_owner",
            "terminal_fields_owner",
            "terminal_broyden_owner",
            "terminal_field_path_owner",
            "terminal_field_source",
            "terminal_pack_fallback",
            "structured_nonzero_pack_fallback_observed",
            "structured_nonzero_pack_fallback_markers",
            "structured_nonzero_pack_fallback_evidence",
            "fallback_observed",
            "fallback_markers",
            "fallback_evidence",
            "host_only_observed",
            "executable_sha256",
            "executed_snapshot_path",
            "executed_snapshot_sha256",
            "manifest_binary_sha256",
            "build_manifest_status",
            "build_manifest_reason",
            "build_manifest_override",
            "build_manifest_schema",
            "build_flavor",
            "build_config",
            "build_config_digest",
            "compiled_input_count",
            "compiled_inputs_digest",
            "build_recipe_input_count",
            "build_recipe_inputs_digest",
            "namelist_sha256",
            "run_env_delta",
            "run_env_delta_digest",
            "tracked_runtime_env",
            "tracked_runtime_env_digest",
            "status",
            "solver_status",
            "start",
            "elapsed_sec",
            "current_energy",
            "energy_diff",
            "rows_physics_diff_status",
            "reference_root",
            "reference_energy",
            "transfer_h2d_mib",
            "transfer_d2h_mib",
            "gpu_samples",
            "gpu_shape",
            "gpu_active10_pct",
            "gpu_max_util_pct",
            "gpu_max_mem_mib",
            "run_dir",
        ]
        promotion_config = self.build_config("gpu")
        promotion_executable_sha = "e" * 64
        promotion_env: dict[str, str] = {}
        defaults = {
            "mode": "gpu-audit",
            "device_ownership_observed": "true",
            "device_ownership_markers": "1",
            "device_ownership_evidence": "resident_component_device:1",
            "terminal_device_authority_observed": "true",
            "terminal_device_authority_evidence": "iter=4,brin=device,rkak=device,density=device,fields=device,broyden=gpu,gamdel_iter=4,field_path=device",
            "terminal_brin_owner": "device",
            "terminal_rkak_owner": "device",
            "terminal_density_owner": "device",
            "terminal_fields_owner": "device",
            "terminal_broyden_owner": "gpu",
            "terminal_field_path_owner": "device",
            "terminal_field_source": "device_field_kernel",
            "terminal_pack_fallback": "no",
            "structured_nonzero_pack_fallback_observed": "false",
            "structured_nonzero_pack_fallback_markers": "0",
            "structured_nonzero_pack_fallback_evidence": "",
            "fallback_observed": "false",
            "fallback_markers": "0",
            "fallback_evidence": "",
            "host_only_observed": "false",
            "executable_sha256": promotion_executable_sha,
            "executed_snapshot_path": "/tmp/fake-executable.snapshot",
            "executed_snapshot_sha256": promotion_executable_sha,
            "manifest_binary_sha256": promotion_executable_sha,
            "build_manifest_status": "verified",
            "build_manifest_reason": "",
            "build_manifest_override": "false",
            "build_manifest_schema": hfbtho_build_manifest.SCHEMA,
            "build_flavor": hfbtho_build_manifest.expected_build_flavor(
                promotion_config
            ),
            "build_config": hfbtho_build_manifest.canonical_json(promotion_config),
            "build_config_digest": hfbtho_build_manifest.canonical_digest(
                promotion_config
            ),
            "compiled_input_count": str(
                len(hfbtho_build_manifest.expected_compiled_inputs(promotion_config))
            ),
            "compiled_inputs_digest": "2" * 64,
            "build_recipe_input_count": str(
                len(
                    hfbtho_build_manifest.expected_build_recipe_inputs(
                        promotion_config
                    )
                )
            ),
            "build_recipe_inputs_digest": "3" * 64,
            "namelist_sha256": "4" * 64,
            "run_env_delta": hfbtho_build_manifest.canonical_json(promotion_env),
            "run_env_delta_digest": hfbtho_build_manifest.canonical_digest(
                promotion_env
            ),
            "tracked_runtime_env": hfbtho_build_manifest.canonical_json(
                promotion_env
            ),
            "tracked_runtime_env_digest": hfbtho_build_manifest.canonical_digest(
                promotion_env
            ),
            "start": "2026-07-17T00:00:00+00:00",
        }
        with path.open("w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
            writer.writeheader()
            values = defaults | row
            writer.writerow({field: values.get(field, "") for field in fields})

    def promotion_args(
        self,
        baseline: Path,
        candidate: Path,
        *,
        baseline_is_reference: bool = False,
    ) -> argparse.Namespace:
        return argparse.Namespace(
            baseline_summary=baseline,
            candidate_summary=candidate,
            case=["fake_case"],
            energy_tolerance=5.0e-6,
            observable_tolerance=5.0e-6,
            component_tolerance=5.0e-6,
            allow_skip_rows=False,
            baseline_is_reference=baseline_is_reference,
            min_speedup=1.0,
            min_timing_repeats=1,
            residency_policy="candidate-total-ceiling",
            max_candidate_transfer_mib=5.0,
            max_candidate_h2d_mib=None,
            max_candidate_d2h_mib=None,
            output=None,
        )

    def residency_args(self, policy: str) -> argparse.Namespace:
        return argparse.Namespace(
            residency_policy=policy,
            max_candidate_transfer_mib=None,
            max_candidate_h2d_mib=None,
            max_candidate_d2h_mib=None,
        )

    def test_d2h_reduction_policy_can_hide_h2d_regression(self) -> None:
        baseline = {"transfer_h2d_mib": "0.463", "transfer_d2h_mib": "1.172"}
        candidate = {"transfer_h2d_mib": "19.701", "transfer_d2h_mib": "0.586"}

        ok, reason = gogny_truth_set.promotion_residency_ok(
            baseline, candidate, self.residency_args("d2h-reduction")
        )

        self.assertTrue(ok)
        self.assertIn("D2H 1.172->0.586", reason)

    def test_d2h_reduction_total_nonregression_rejects_h2d_regression(self) -> None:
        baseline = {"transfer_h2d_mib": "0.463", "transfer_d2h_mib": "1.172"}
        candidate = {"transfer_h2d_mib": "19.701", "transfer_d2h_mib": "0.586"}

        ok, reason = gogny_truth_set.promotion_residency_ok(
            baseline, candidate, self.residency_args("d2h-reduction-total-nonregression")
        )

        self.assertFalse(ok)
        self.assertIn("D2H 1.172->0.586", reason)
        self.assertIn("total_transfer 1.635->20.287", reason)

    def test_clean_ended_run_with_finite_energy_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir)
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "ended_without_errors")

    def test_terminal_normal_iteration_energy_must_match_final_energy(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                output_text=(
                    "  37N  0.00000000 0.90  0.000 -2447.526481  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    f"{ENDED} tEnergy: ehfb (qp)... -1648.700670\n"
                ),
            )
            self.assertEqual(
                gogny_truth_set.solver_status(output, run_dir),
                "terminal_row_energy_mismatch",
            )

    def test_terminal_normal_iteration_energy_accepts_print_precision(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                output_text=(
                    "  37N  0.00000000 0.90  0.000 -1648.700669  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    f"{ENDED} tEnergy: ehfb (qp)... -1648.700670\n"
                ),
            )
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "ended_without_errors")

    def test_terminal_energy_in_fortran_d_notation_is_supported(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                output_text=(
                    "  37N  0.00000000 0.90  0.000 -1.648700670D+03  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    f"{ENDED} tEnergy: ehfb (qp)... -1.648700670D+03\n"
                ),
            )
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "ended_without_errors")

    def test_last_iteration_row_must_be_parseable_normal_row(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                output_text=(
                    "  37N  0.00000000 0.90  0.000 -2447.526481  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    "  38B  0.00000000 0.90  0.000 -1648.700670  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    f"{ENDED} tEnergy: ehfb (qp)... -1648.700670\n"
                ),
            )
            self.assertEqual(
                gogny_truth_set.solver_status(output, run_dir),
                "missing_terminal_normal_iteration_energy",
            )

    def test_malformed_terminal_normal_energy_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                output_text=(
                    "  37N  0.00000000 0.90  0.000 malformed  208.0  5.578  5.438 |"
                    " 0.000 0.000 0.000 0.000 | -7.977 -9.632 0.300 0.003\n"
                    f"{ENDED} tEnergy: ehfb (qp)... -1648.700670\n"
                ),
            )
            self.assertEqual(
                gogny_truth_set.solver_status(output, run_dir),
                "missing_terminal_normal_iteration_energy",
            )

    def test_cuda_error_in_stderr_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                stderr_text="CUDA Error: an illegal memory access was encountered\n",
            )
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_gpu_error_marker_in_stdout_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, run_log_text="[GPU_ERROR] kernel launch failed\n")
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_gpu_backend_error_marker_in_stderr_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(
                run_dir,
                stderr_text="[HFBTHO_GPU_BACKEND_ERROR] stage=device_select requested=2\n",
            )
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_cusolver_error_in_run_log_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, run_log_text="[GPU] cuSolver error: 7\n")
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "fatal_marker_seen")

    def test_nan_energy_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, output_text=ENDED + " tEnergy: ehfb NaN\n")
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "nan_marker_seen")

    def test_ended_run_without_final_energy_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            run_dir = Path(tmp)
            output = self.write_run(run_dir, output_text=ENDED)
            self.assertEqual(gogny_truth_set.solver_status(output, run_dir), "missing_final_energy")

    def test_run_case_summary_rejects_contaminated_successful_process(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "echo 'CUDA Error: an illegal memory access was encountered' >&2\n"
                "exit 0\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_cuda_error",
                namelist=namelist,
                description="fake validation failure",
                timeout_sec=30,
            )
            summary = gogny_truth_set.run_case(
                case=case,
                mode="gpu-audit",
                exe=exe,
                output_root=root / "audit",
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                allow_unverified_build_provenance=True,
            )
            self.assertEqual(summary["status"], "1")
            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["solver_status"], "fatal_marker_seen")
            self.assertEqual(summary["build_manifest_status"], "override")
            self.assertEqual(summary["build_manifest_override"], "true")
            self.assertIn("custom_executable_not_allowed", summary["build_manifest_reason"])
            env_text = (root / "audit" / "gpu-audit" / "fake_cuda_error" / "env.txt").read_text()
            self.assertIn("build_manifest_status=override", env_text)
            self.assertIn("build_manifest_override=true", env_text)

    def test_run_case_summary_propagates_hfb1022_activation_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "echo '[HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN] "
                "active_pairs=4 total_terms=20 unique_templates=2 unique_terms=5 "
                "replication=4.0 max_reuse=3 kind1_pairs=2 kind2_pairs=2 "
                "kind1_terms=12 kind2_terms=8 verified_terms=19 status=active "
                "compact_mib=1.0 saved_mib=2.0'\n"
                "exit 0\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_hfb1022_activation_failure",
                namelist=namelist,
                description="HFB1022 activation contract propagation",
                timeout_sec=30,
            )
            summary = gogny_truth_set.run_case(
                case=case,
                mode="gpu-audit",
                exe=exe,
                output_root=root / "audit",
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                extra_env={
                    "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1"
                },
                allow_unverified_build_provenance=True,
            )

            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["status"], "1")
            self.assertEqual(
                summary["solver_status"],
                "hfb1022_activation_telemetry_inconsistent",
            )

    def test_run_case_summary_rejects_requested_hfb1023_owner_without_telemetry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "exit 0\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24, neutron_number = 26,\n"
                " number_of_shells = 8, type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_hfb1023_owner_missing",
                namelist=namelist,
                description="HFB1023 owner telemetry propagation",
                timeout_sec=30,
            )
            summary = gogny_truth_set.run_case(
                case=case,
                mode="gpu-audit",
                exe=exe,
                output_root=root / "audit",
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                extra_env={gogny_truth_set.HFB1023_OWNER_ENV: "1"},
                allow_unverified_build_provenance=True,
            )

            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["status"], "1")
            self.assertEqual(
                summary["solver_status"], "hfb1023_owner_marker_missing"
            )

    def test_run_case_summary_rejects_requested_hfb1024_owner_without_telemetry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n"
                "exit 0\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24, neutron_number = 26,\n"
                " number_of_shells = 8, type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_hfb1024_owner_missing",
                namelist=namelist,
                description="HFB1024 owner telemetry propagation",
                timeout_sec=30,
            )
            summary = gogny_truth_set.run_case(
                case=case,
                mode="gpu-audit",
                exe=exe,
                output_root=root / "audit",
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                extra_env={gogny_truth_set.HFB1024_OWNER_ENV: "1"},
                allow_unverified_build_provenance=True,
            )

            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["status"], "1")
            self.assertEqual(
                summary["solver_status"], "hfb1024_owner_marker_missing"
            )

    def test_run_case_executes_verified_immutable_snapshot_after_publication_changes(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".snapshot-race-test-", dir=ROOT) as tmp:
            root = Path(tmp)
            exe = root / "hfbtho_gpu"

            def executable_body(energy: str) -> str:
                return (
                    "#!/bin/sh\n"
                    "cat > hfbtho.out <<'OUT'\n"
                    f"{ENDED} tEnergy: ehfb {energy}\n"
                    "OUT\n"
                    "exit 0\n"
                )

            exe.write_text(executable_body("-101.000000"), encoding="utf-8")
            exe.chmod(0o755)
            self.write_valid_build_manifest(exe)
            original_sha = gogny_truth_set.file_sha256(exe)

            namelist = root / "input.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n proton_number=24, neutron_number=26, "
                "number_of_shells=8, type_of_coulomb=0, functional='D1S' /\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_snapshot_race",
                namelist=namelist,
                description="immutable executable snapshot",
                timeout_sec=30,
            )
            original_write_env = gogny_truth_set.write_env

            def write_env_then_republish(*args: object, **kwargs: object) -> None:
                original_write_env(*args, **kwargs)
                exe.write_text(executable_body("-202.000000"), encoding="utf-8")

            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", exe), mock.patch.object(
                gogny_truth_set,
                "write_env",
                side_effect=write_env_then_republish,
            ):
                summary = gogny_truth_set.run_case(
                    case=case,
                    mode="gpu-audit",
                    exe=exe,
                    output_root=root / "audit",
                    timeout_override=30,
                    sample_interval=0.01,
                    reference_root=None,
                    keep_existing=False,
                )

            self.assertEqual(summary["status"], "0")
            self.assertEqual(summary["current_energy"], "-101.000000")
            self.assertEqual(summary["executable_sha256"], original_sha)
            self.assertEqual(summary["executed_snapshot_sha256"], original_sha)
            self.assertEqual(summary["manifest_binary_sha256"], original_sha)
            self.assertNotEqual(gogny_truth_set.file_sha256(exe), original_sha)
            snapshot = gogny_truth_set.summary_path(summary["executed_snapshot_path"])
            self.assertIsNotNone(snapshot)
            assert snapshot is not None
            self.assertEqual(gogny_truth_set.file_sha256(snapshot), original_sha)

    def test_keep_existing_cannot_reuse_stale_solver_output_or_gpu_samples(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "noop.sh"
            exe.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            exe.chmod(0o755)
            namelist = root / "input.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n proton_number=24, neutron_number=26, number_of_shells=8, "
                "type_of_coulomb=0, functional='D1S' /\n",
                encoding="utf-8",
            )
            case = gogny_truth_set.CaseSpec(
                name="fake_stale",
                namelist=namelist,
                description="stale-output rejection",
                timeout_sec=30,
            )
            output_root = root / "audit"
            run_dir = output_root / "cpu-gogny" / case.name
            run_dir.mkdir(parents=True)
            (run_dir / "hfbtho.out").write_text(ENDED + ENERGY, encoding="utf-8")
            (run_dir / "gpu_samples.csv").write_text(
                "epoch,util_pct,mem_used_mib,mem_total_mib,power_w,temp_c\n"
                "1,100,4096,8192,100,60\n",
                encoding="utf-8",
            )
            (run_dir / "hfbtho_output.hel").write_text("stale restart", encoding="utf-8")

            summary = gogny_truth_set.run_case(
                case=case,
                mode="cpu-gogny",
                exe=exe,
                output_root=output_root,
                timeout_override=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=True,
                allow_unverified_build_provenance=True,
            )

            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["status"], "1")
            self.assertEqual(summary["solver_status"], "missing")
            self.assertEqual(summary["current_energy"], "")
            self.assertEqual(summary["gpu_samples"], "0")
            self.assertEqual(summary["gpu_shape"], "no_samples")
            self.assertFalse((run_dir / "hfbtho_output.hel").exists())

    def test_command_run_repeat_writes_separate_serialized_summaries(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_repeat",
                                "namelist": str(namelist),
                                "description": "repeat smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["gpu-audit"],
                exe=exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                repeat=2,
                allow_unverified_build_provenance=True,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_run(args)

            self.assertEqual(status, 0)
            self.assertTrue((output_root / "repeat_summaries.tsv").is_file())
            self.assertFalse((output_root / "suite_summary.tsv").exists())
            for repeat_name in ("repeat_01", "repeat_02"):
                summary = output_root / repeat_name / "suite_summary.tsv"
                run_output = output_root / repeat_name / "gpu-audit" / "fake_repeat" / "hfbtho.out"
                self.assertTrue(summary.is_file())
                self.assertTrue(run_output.is_file())
            self.assertIn("repeat=1/2", captured.getvalue())
            self.assertIn("repeat=2/2", captured.getvalue())

    def test_command_run_returns_nonzero_for_reference_energy_and_row_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            case_name = "fake_reference_mismatch"
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                "  1N 0.00000000 0.10 -0.000 -1385.166912 120.0 4.000 4.000 | -8.000 1.000 | -7.000 -6.000\n"
                f"{ENDED}"
                " tEnergy: ehfb -1385.166912\n"
                "OUT\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 50, neutron_number = 70, number_of_shells = 20,\n"
                " type_of_coulomb = 0, functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": case_name,
                                "namelist": str(namelist),
                                "description": "reference mismatch propagation",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            reference_root = root / "reference"
            reference_dir = reference_root / case_name
            reference_dir.mkdir(parents=True)
            (reference_dir / "hfbtho.out").write_text(
                "  1N 0.00000000 0.10 -0.000 -1385.166933 120.0 4.000 4.000 | -8.000 1.000 | -7.000 -6.000\n"
                f"{ENDED}"
                " tEnergy: ehfb -1385.166933\n",
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["cpu-gogny"],
                exe=exe,
                cpu_exe=exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=reference_root,
                keep_existing=False,
                repeat=1,
                env=None,
                allow_unverified_build_provenance=True,
            )

            with contextlib.redirect_stdout(io.StringIO()):
                command_status = gogny_truth_set.command_run(args)

            with (output_root / "cpu-gogny" / case_name / "summary.tsv").open(newline="") as handle:
                summary = dict(csv.reader(handle, delimiter="\t"))
            self.assertEqual(command_status, 1)
            self.assertEqual(summary["process_status"], "0")
            self.assertEqual(summary["solver_status"], "ended_without_errors")
            self.assertEqual(summary["status"], "1")
            self.assertAlmostEqual(float(summary["energy_diff"]), 2.1e-5, places=12)
            self.assertEqual(summary["rows_physics_diff_status"], "1")

    def test_command_run_env_override_is_applied_after_mode_defaults(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exe = root / "fake_hfbtho.sh"
            exe.write_text(
                "#!/bin/sh\n"
                "cat > hfbtho.out <<'OUT'\n"
                f"{ENDED}{ENERGY}"
                "OUT\n",
                encoding="utf-8",
            )
            exe.chmod(0o755)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_env",
                                "namelist": str(namelist),
                                "description": "env override smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["gpu-audit"],
                exe=exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                repeat=1,
                env=["HFBTHO_GOGNY_GPU_BROYDEN=0"],
                allow_unverified_build_provenance=True,
            )

            status = gogny_truth_set.command_run(args)

            self.assertEqual(status, 0)
            env_text = (output_root / "gpu-audit" / "fake_env" / "env.txt").read_text(encoding="utf-8")
            self.assertIn("HFBTHO_GOGNY_GPU_BROYDEN=0", env_text)

    def test_command_run_routes_cpu_gogny_to_the_cpu_executable(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            gpu_exe = root / "fake_gpu.sh"
            cpu_exe = root / "fake_cpu.sh"
            for exe, energy in ((gpu_exe, "-101.000000"), (cpu_exe, "-202.000000")):
                exe.write_text(
                    "#!/bin/sh\n"
                    "cat > hfbtho.out <<'OUT'\n"
                    f"{ENDED} tEnergy: ehfb {energy}\n"
                    "OUT\n",
                    encoding="utf-8",
                )
                exe.chmod(0o755)

            namelist = root / "input.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n proton_number=24, neutron_number=26, number_of_shells=8, "
                "type_of_coulomb=0, functional='D1S' /\n",
                encoding="utf-8",
            )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_route",
                                "namelist": str(namelist),
                                "description": "executable routing smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "audit"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                mode=["cpu-gogny", "gpu-audit"],
                exe=gpu_exe,
                cpu_exe=cpu_exe,
                output_root=output_root,
                timeout_sec=30,
                sample_interval=0.01,
                reference_root=None,
                keep_existing=False,
                repeat=1,
                env=None,
                allow_unverified_build_provenance=True,
            )

            status = gogny_truth_set.command_run(args)

            self.assertEqual(status, 0)
            with (output_root / "cpu-gogny" / "fake_route" / "summary.tsv").open(newline="") as handle:
                cpu_summary = dict(csv.reader(handle, delimiter="\t"))
            with (output_root / "gpu-audit" / "fake_route" / "summary.tsv").open(newline="") as handle:
                gpu_summary = dict(csv.reader(handle, delimiter="\t"))
            self.assertEqual(cpu_summary["current_energy"], "-202.000000")
            self.assertEqual(gpu_summary["current_energy"], "-101.000000")
            self.assertIn(f"exe={cpu_exe}", (output_root / "cpu-gogny" / "fake_route" / "env.txt").read_text())
            self.assertIn(f"exe={gpu_exe}", (output_root / "gpu-audit" / "fake_route" / "env.txt").read_text())

    def test_build_manifest_verifies_binary_full_config_and_complete_inputs(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            self.write_valid_build_manifest(binary)

            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                evidence = gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

            self.assertEqual(evidence["build_manifest_status"], "verified")
            self.assertEqual(evidence["build_manifest_override"], "false")
            self.assertEqual(
                evidence["build_flavor"],
                "gpu-sm86-omp0-mpi0-read0-pes0-mass0-drip0-sym1-hyper1-qrpa0-essl0",
            )
            self.assertEqual(
                int(evidence["compiled_input_count"]),
                len(hfbtho_build_manifest.expected_compiled_inputs(self.build_config())),
            )
            self.assertRegex(evidence["compiled_inputs_digest"], r"^[0-9a-f]{64}$")
            self.assertRegex(evidence["build_recipe_inputs_digest"], r"^[0-9a-f]{64}$")
            self.assertIn('"USE_GPU":"1"', evidence["build_config"])

    def test_build_manifest_requires_valid_physics_selectors_in_flavor(self) -> None:
        gpu_config = self.build_config("gpu")
        cpu_config = self.build_config("cpu")
        self.assertEqual(
            hfbtho_build_manifest.expected_build_flavor(gpu_config),
            "gpu-sm86-omp0-mpi0-read0-pes0-mass0-drip0-sym1-hyper1-qrpa0-essl0",
        )
        self.assertEqual(
            hfbtho_build_manifest.expected_build_flavor(cpu_config),
            "cpu-omp0-mpi0-read0-pes0-mass0-drip0-sym1-hyper1-qrpa0-essl0",
        )

        suffix_names = {
            "DO_PES": "pes",
            "DO_MASSTABLE": "mass",
            "DRIP_LINES": "drip",
            "GOGNY_SYMMETRIES": "sym",
            "GOGNY_HYPER": "hyper",
            "USE_QRPA": "qrpa",
            "USE_ESSL": "essl",
        }
        self.assertSetEqual(
            set(hfbtho_build_manifest.BINARY_PHYSICS_SELECTOR_KEYS),
            set(suffix_names),
        )
        for selector, suffix_name in suffix_names.items():
            with self.subTest(selector=selector, check="required"):
                incomplete = {
                    key: value for key, value in gpu_config.items() if key != selector
                }
                assignments = [f"{key}={value}" for key, value in incomplete.items()]
                with self.assertRaisesRegex(
                    hfbtho_build_manifest.BuildManifestError,
                    f"missing_build_config:{selector}",
                ):
                    hfbtho_build_manifest.parse_config_assignments(assignments)

            flipped = dict(gpu_config)
            flipped[selector] = "0" if gpu_config[selector] == "1" else "1"
            flipped["BACKEND_CPPFLAGS"] = (
                hfbtho_build_manifest.expected_backend_cppflags(flipped)
            )
            with self.subTest(selector=selector, check="flavor"):
                self.assertIn(
                    f"-{suffix_name}{flipped[selector]}",
                    hfbtho_build_manifest.expected_build_flavor(flipped),
                )

            for invalid_value in ("", "2", "true"):
                with self.subTest(
                    selector=selector, check="invalid", value=invalid_value
                ):
                    invalid = dict(gpu_config)
                    invalid[selector] = invalid_value
                    with self.assertRaisesRegex(
                        hfbtho_build_manifest.BuildManifestError,
                        f"invalid_{selector}:{invalid_value}",
                    ):
                        hfbtho_build_manifest.expected_build_flavor(invalid)

    def test_build_manifest_v3_rejects_legacy_schema(self) -> None:
        self.assertEqual(
            hfbtho_build_manifest.SCHEMA,
            "hfbtho-build-manifest-v3",
        )
        with self.assertRaisesRegex(
            hfbtho_build_manifest.BuildManifestError,
            "manifest_schema_mismatch:hfbtho-build-manifest-v2",
        ):
            hfbtho_build_manifest.verify_manifest_data(
                {"schema": "hfbtho-build-manifest-v2"},
                root=ROOT,
                binary=ROOT / "code" / "src" / "hfbtho_gpu",
                expected_build_kind="gpu",
            )

    def test_build_manifest_requires_cpu_abi_header_and_generated_include(self) -> None:
        config = self.build_config("cpu")
        inputs = hfbtho_build_manifest.expected_compiled_inputs(config)
        self.assertIn("code/src/hfbtho_gpu_abi.h", inputs)
        self.assertIn("code/src/hfbtho_gpu_abi.inc", inputs)
        self.assertIn(
            "tools/generate_hfbtho_gpu_abi.py",
            hfbtho_build_manifest.expected_build_recipe_inputs(config),
        )

    def test_build_manifest_requires_attestation_helper_for_both_backends(self) -> None:
        for kind in ("cpu", "gpu"):
            with self.subTest(kind=kind):
                self.assertIn(
                    "tools/hfbtho_build_manifest.py",
                    hfbtho_build_manifest.expected_build_recipe_inputs(
                        self.build_config(kind)
                    ),
                )

    def test_build_manifest_rejects_missing_sidecar(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"unmanifested gpu binary")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "manifest_read_failed"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

    def test_build_manifest_rejects_custom_binary_even_with_override_required(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "custom_gpu"
            binary.write_bytes(b"custom gpu binary")
            with self.assertRaisesRegex(RuntimeError, "custom_executable_not_allowed"):
                gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

            evidence = gogny_truth_set.inspect_executable_build_provenance(
                binary, "gpu-audit", allow_unverified=True
            )
            self.assertEqual(evidence["build_manifest_status"], "override")
            self.assertEqual(evidence["build_manifest_override"], "true")
            self.assertIn("custom_executable_not_allowed", evidence["build_manifest_reason"])

    def test_build_manifest_rejects_binary_sha_mismatch(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            self.write_valid_build_manifest(binary)
            binary.write_bytes(b"changed after publication")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "manifest_binary_sha256_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

    def test_build_manifest_rejects_source_and_compiler_provenance_tamper(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            sidecar = self.write_valid_build_manifest(binary)
            manifest = json.loads(sidecar.read_text(encoding="utf-8"))
            manifest["source"]["dirty_patch_fingerprint"] = "0" * 64
            sidecar.write_text(json.dumps(manifest), encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "dirty_patch_fingerprint_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

            self.write_valid_build_manifest(binary)
            manifest = json.loads(sidecar.read_text(encoding="utf-8"))
            manifest["compiler_versions"]["cuda"]["version"] = "99.0"
            sidecar.write_text(json.dumps(manifest), encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "compiler_versions_digest_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

    def test_build_manifest_rejects_incomplete_compiled_input_inventory(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            sidecar = self.write_valid_build_manifest(binary)
            manifest = json.loads(sidecar.read_text(encoding="utf-8"))
            manifest["compiled_inputs"].pop()
            manifest["compiled_input_count"] = len(manifest["compiled_inputs"])
            manifest["compiled_inputs_digest"] = hfbtho_build_manifest.canonical_digest(
                manifest["compiled_inputs"]
            )
            sidecar.write_text(json.dumps(manifest), encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "inventory_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

    def test_build_manifest_rejects_config_and_recipe_inspection_mismatch(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            sidecar = self.write_valid_build_manifest(binary)
            manifest = json.loads(sidecar.read_text(encoding="utf-8"))
            manifest["build_config"]["FFLAGS"] = "-O0"
            sidecar.write_text(json.dumps(manifest), encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "build_config_digest_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

            self.write_valid_build_manifest(binary)
            manifest = json.loads(sidecar.read_text(encoding="utf-8"))
            manifest["build_recipe_inputs"][0]["sha256"] = "0" * 64
            manifest["build_recipe_inputs_digest"] = hfbtho_build_manifest.canonical_digest(
                manifest["build_recipe_inputs"]
            )
            sidecar.write_text(json.dumps(manifest), encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "build_recipe_input_sha256_mismatch"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")

    def test_build_manifest_rejects_parse_failure_unless_recorded_override(self) -> None:
        with tempfile.TemporaryDirectory(prefix=".build-manifest-test-", dir=ROOT) as tmp:
            binary = Path(tmp) / "hfbtho_gpu"
            binary.write_bytes(b"fresh gpu binary")
            sidecar = hfbtho_build_manifest.manifest_path_for_executable(binary)
            sidecar.write_text("not json", encoding="utf-8")
            with mock.patch.object(gogny_truth_set, "DEFAULT_GPU_EXE", binary):
                with self.assertRaisesRegex(RuntimeError, "manifest_parse_failed"):
                    gogny_truth_set.inspect_executable_build_provenance(binary, "gpu-audit")
                evidence = gogny_truth_set.inspect_executable_build_provenance(
                    binary, "gpu-audit", allow_unverified=True
                )
            self.assertEqual(evidence["build_manifest_status"], "override")
            self.assertIn("manifest_parse_failed", evidence["build_manifest_reason"])

    def test_parse_env_overrides_rejects_malformed_value(self) -> None:
        with self.assertRaises(ValueError):
            gogny_truth_set.parse_env_overrides(["HFBTHO_GOGNY_GPU_BROYDEN"])

    def test_command_campaign_repeat_dry_run_writes_index(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            namelist = root / "hfbtho_NAMELIST.dat"
            namelist.write_text(
                "&HFBTHO_GENERAL\n"
                " proton_number = 24,\n"
                " neutron_number = 26,\n"
                " number_of_shells = 8,\n"
                " type_of_coulomb = 0,\n"
                " functional = 'D1S',\n"
                "/\n",
                encoding="utf-8",
            )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "cases": [
                            {
                                "name": "fake_campaign_repeat",
                                "namelist": str(namelist),
                                "description": "campaign repeat smoke",
                                "timeout_sec": 30,
                            }
                        ]
                    }
                ),
                encoding="utf-8",
            )
            output_root = root / "campaign"
            args = argparse.Namespace(
                manifest=manifest,
                case=None,
                profile="stable-core",
                output_root=output_root,
                reference_catalog=None,
                dry_run=True,
                repeat=2,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_campaign(args)

            self.assertEqual(status, 0)
            self.assertTrue((output_root / "campaign_plan.tsv").is_file())
            self.assertTrue((output_root / "repeat_summaries.tsv").is_file())
            self.assertFalse((output_root / "suite_summary.tsv").exists())
            self.assertIn("fake_campaign_repeat", captured.getvalue())
            self.assertIn("Repeat summary index:", captured.getvalue())

    def test_promotion_gate_rejects_missing_gpu_telemetry(self) -> None:
        ok, reason = gogny_truth_set.promotion_gpu_telemetry_ok(
            {
                "gpu_samples": "0",
                "gpu_shape": "no_samples",
                "gpu_active10_pct": "0.0",
                "gpu_max_util_pct": "0",
                "gpu_max_mem_mib": "0",
            }
        )
        self.assertFalse(ok)
        self.assertEqual(reason, "missing_gpu_samples")

    def test_promotion_gate_accepts_sampled_gpu_telemetry(self) -> None:
        ok, reason = gogny_truth_set.promotion_gpu_telemetry_ok(
            {
                "gpu_samples": "42",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "91.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "5439",
            }
        )
        self.assertTrue(ok)
        self.assertIn("shape=sustained", reason)

    def test_promotion_gate_requires_verified_nonoverridden_build_provenance(self) -> None:
        config = self.build_config("gpu")
        executable_sha = "d" * 64
        verified = {
            "mode": "gpu-audit",
            "executable_sha256": executable_sha,
            "manifest_binary_sha256": executable_sha,
            "build_manifest_status": "verified",
            "build_manifest_reason": "",
            "build_manifest_override": "false",
            "build_manifest_schema": hfbtho_build_manifest.SCHEMA,
            "build_flavor": hfbtho_build_manifest.expected_build_flavor(config),
            "build_config": hfbtho_build_manifest.canonical_json(config),
            "build_config_digest": hfbtho_build_manifest.canonical_digest(config),
            "compiled_input_count": str(
                len(hfbtho_build_manifest.expected_compiled_inputs(config))
            ),
            "compiled_inputs_digest": "b" * 64,
            "build_recipe_input_count": str(
                len(hfbtho_build_manifest.expected_build_recipe_inputs(config))
            ),
            "build_recipe_inputs_digest": "c" * 64,
        }

        ok, reason = gogny_truth_set.promotion_build_provenance_ok(verified)
        self.assertTrue(ok)
        self.assertIn("verified_build=gpu-sm86", reason)

        overridden = verified | {
            "build_manifest_status": "override",
            "build_manifest_override": "true",
            "build_manifest_reason": "compiled_input_sha256_mismatch",
        }
        ok, reason = gogny_truth_set.promotion_build_provenance_ok(overridden)
        self.assertFalse(ok)
        self.assertIn("build_manifest_not_verified", reason)

        crossed = verified | {"manifest_binary_sha256": "f" * 64}
        ok, reason = gogny_truth_set.promotion_build_provenance_ok(crossed)
        self.assertFalse(ok)
        self.assertEqual(reason, "summary_executable_manifest_binary_mismatch")

    def test_promotion_gate_requires_same_binary_for_candidate_repeats(self) -> None:
        first = {
            field_name: "a" * 64
            for field_name in gogny_truth_set.PROMOTION_CANDIDATE_BUILD_IDENTITY_FIELDS
        }
        first["build_flavor"] = hfbtho_build_manifest.expected_build_flavor(
            self.build_config("gpu")
        )
        first.update(
            {
                "mode": "gpu-audit",
                "namelist_sha256": "c" * 64,
                "run_env_delta": "{}",
                "run_env_delta_digest": hfbtho_build_manifest.canonical_digest({}),
                "tracked_runtime_env": "{}",
                "tracked_runtime_env_digest": hfbtho_build_manifest.canonical_digest(
                    {}
                ),
            }
        )
        second = dict(first)

        ok, reason = gogny_truth_set.promotion_candidate_builds_consistent(
            [first, second]
        )
        self.assertTrue(ok)
        self.assertIn("same_candidate_binary", reason)

        second["executable_sha256"] = "b" * 64
        ok, reason = gogny_truth_set.promotion_candidate_builds_consistent(
            [first, second]
        )
        self.assertFalse(ok)
        self.assertEqual(
            reason, "candidate_build_identity_mismatch:executable_sha256"
        )

        second = dict(first)
        second["run_env_delta"] = '{"HFBTHO_DIAGNOSTIC":"1"}'
        second["run_env_delta_digest"] = hfbtho_build_manifest.canonical_digest(
            {"HFBTHO_DIAGNOSTIC": "1"}
        )
        ok, reason = gogny_truth_set.promotion_candidate_builds_consistent(
            [first, second]
        )
        self.assertFalse(ok)
        self.assertEqual(
            reason, "candidate_runtime_identity_mismatch:run_env_delta_digest"
        )

    def test_promotion_gate_accepts_positive_observed_device_ownership(self) -> None:
        ok, reason = gogny_truth_set.promotion_observed_ownership_ok(
            {
                "device_ownership_observed": "true",
                "device_ownership_markers": "3",
                "device_ownership_evidence": "resident_component_device:3",
                "fallback_observed": "false",
                "host_only_observed": "false",
                "terminal_device_authority_observed": "true",
                "terminal_device_authority_evidence": "iter=4,brin=device,rkak=device,density=device,fields=device,broyden=gpu,gamdel_iter=4,field_path=device",
                "terminal_brin_owner": "device",
                "terminal_rkak_owner": "device",
                "terminal_density_owner": "device",
                "terminal_fields_owner": "device",
                "terminal_broyden_owner": "gpu",
                "terminal_field_path_owner": "device",
                "terminal_field_source": "device_field_kernel",
                "terminal_pack_fallback": "no",
                "structured_nonzero_pack_fallback_observed": "false",
            }
        )

        self.assertTrue(ok)
        self.assertIn("device_ownership=3", reason)

    def test_specialized_field_sources_are_capability_scoped(self) -> None:
        base = {
            "device_ownership_observed": "true",
            "device_ownership_markers": "3",
            "device_ownership_evidence": "resident_component_device:3",
            "fallback_observed": "false",
            "host_only_observed": "false",
            "terminal_device_authority_observed": "true",
            "terminal_device_authority_evidence": "iter=4,all=device",
            "terminal_brin_owner": "device",
            "terminal_rkak_owner": "device",
            "terminal_density_owner": "device",
            "terminal_fields_owner": "device",
            "terminal_broyden_owner": "gpu",
            "terminal_field_path_owner": "device",
            "terminal_pack_fallback": "no",
            "structured_nonzero_pack_fallback_observed": "false",
        }
        scoped = (
            (
                "coulomb-substitution-icou2-final-expect",
                "device_coulomb_zero_hartree_field",
            ),
            ("coulomb-gaussian-icou-5", "device_icoum5_compact_no_pair_field"),
        )
        for capability, source in scoped:
            with self.subTest(capability=capability, source=source):
                matching = dict(base, capability_class=capability, terminal_field_source=source)
                ok, _ = gogny_truth_set.promotion_observed_ownership_ok(matching)
                self.assertTrue(ok)

                unrelated = dict(
                    base,
                    capability_class="large-even-even-fast-eligible",
                    terminal_field_source=source,
                )
                ok, reason = gogny_truth_set.promotion_observed_ownership_ok(unrelated)
                self.assertFalse(ok)
                self.assertIn("terminal_field_source_not_promotable_device", reason)

                generic_source = dict(
                    base,
                    capability_class=capability,
                    terminal_field_source="device_field_kernel",
                )
                ok, reason = gogny_truth_set.promotion_observed_ownership_ok(generic_source)
                self.assertFalse(ok)
                self.assertIn("terminal_field_source_not_promotable_device", reason)

                other_sources = {
                    candidate
                    for other_capability, candidate in scoped
                    if other_capability != capability
                }
                for other_source in other_sources:
                    crossed = dict(
                        base,
                        capability_class=capability,
                        terminal_field_source=other_source,
                    )
                    ok, reason = gogny_truth_set.promotion_observed_ownership_ok(crossed)
                    self.assertFalse(ok)
                    self.assertIn("terminal_field_source_not_promotable_device", reason)

    def test_promotion_gate_rejects_missing_observed_ownership_fields(self) -> None:
        ok, reason = gogny_truth_set.promotion_observed_ownership_ok({})

        self.assertFalse(ok)
        self.assertEqual(reason, "missing_observed_fallback_status")

    def test_promotion_gate_rejects_observed_fallback_despite_device_activity(self) -> None:
        ok, reason = gogny_truth_set.promotion_observed_ownership_ok(
            {
                "device_ownership_observed": "true",
                "device_ownership_markers": "3",
                "device_ownership_evidence": "resident_component_device:3",
                "fallback_observed": "true",
                "fallback_evidence": "explicit_fallback_marker:1",
                "host_only_observed": "false",
            }
        )

        self.assertFalse(ok)
        self.assertIn("fallback_observed", reason)

    def test_promotion_gate_rejects_host_only_execution(self) -> None:
        ok, reason = gogny_truth_set.promotion_observed_ownership_ok(
            {
                "device_ownership_observed": "false",
                "device_ownership_markers": "0",
                "device_ownership_evidence": "",
                "fallback_observed": "false",
                "host_only_observed": "true",
            }
        )

        self.assertFalse(ok)
        self.assertEqual(reason, "host_only_execution_observed")

    def test_promotion_gate_accepts_promotable_capability(self) -> None:
        ok, reason = gogny_truth_set.promotion_capability_ok(
            {
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
            }
        )
        self.assertTrue(ok)
        self.assertIn("large-even-even-fast-eligible", reason)

    def test_promotion_gate_rejects_fallback_capability(self) -> None:
        ok, reason = gogny_truth_set.promotion_capability_ok(
            {
                "capability_class": "finite-temperature",
                "support_tier": "unpromoted-runtime-fallback",
                "fallback_expected": "true",
                "fallback_reason": "finite-temperature path is not promoted",
            }
        )
        self.assertFalse(ok)
        self.assertIn("fallback_expected", reason)

    def test_promotion_gate_report_rejects_observed_runtime_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common
                | {
                    "elapsed_sec": "5.0",
                    "run_dir": str(cand_run),
                    "fallback_observed": "true",
                    "fallback_markers": "1",
                    "fallback_evidence": "explicit_fallback_marker:1",
                },
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate, baseline_is_reference=True)
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        row = dict(zip(lines[0].split("\t"), lines[1].split("\t")))
        self.assertEqual(row["capability_gate"], "pass")
        self.assertEqual(row["ownership_gate"], "fail")
        self.assertEqual(row["decision"], "reject")
        self.assertIn("fallback_observed", row["reason"])

    def test_promotion_gate_report_marks_missing_gpu_telemetry(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = [
                "case",
                "capability_class",
                "support_tier",
                "fallback_expected",
                "fallback_reason",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "energy_diff",
                "rows_physics_diff_status",
                "reference_root",
                "reference_energy",
                "transfer_h2d_mib",
                "transfer_d2h_mib",
                "gpu_samples",
                "gpu_shape",
                "gpu_active10_pct",
                "gpu_max_util_pct",
                "gpu_max_mem_mib",
                "run_dir",
            ]

            def write_summary(path: Path, row: dict[str, str]) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
                    writer.writeheader()
                    writer.writerow({field: row.get(field, "") for field in fields})

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "elapsed_sec": "10.0",
                "current_energy": "-1.0",
                "energy_diff": "0.0",
                "rows_physics_diff_status": "0",
                "reference_root": str(root / "missing-reference"),
                "reference_energy": "-1.0",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            write_summary(baseline, common)
            write_summary(candidate, common | {"elapsed_sec": "5.0", "gpu_samples": "0", "gpu_shape": "no_samples"})

            args = argparse.Namespace(
                baseline_summary=baseline,
                candidate_summary=candidate,
                case=["fake_case"],
                energy_tolerance=5.0e-6,
                observable_tolerance=5.0e-6,
                component_tolerance=5.0e-6,
                allow_skip_rows=False,
                min_speedup=1.0,
                residency_policy="none",
                max_candidate_transfer_mib=None,
                max_candidate_h2d_mib=None,
                max_candidate_d2h_mib=None,
                output=None,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["capability_gate"], "pass")
        self.assertEqual(row["telemetry_gate"], "fail")
        self.assertIn("missing_gpu_samples", row["reason"])

    def test_promotion_gate_report_marks_fallback_capability(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = [
                "case",
                "capability_class",
                "support_tier",
                "fallback_expected",
                "fallback_reason",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "energy_diff",
                "rows_physics_diff_status",
                "reference_root",
                "reference_energy",
                "transfer_h2d_mib",
                "transfer_d2h_mib",
                "gpu_samples",
                "gpu_shape",
                "gpu_active10_pct",
                "gpu_max_util_pct",
                "gpu_max_mem_mib",
                "run_dir",
            ]

            def write_summary(path: Path, row: dict[str, str]) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
                    writer.writeheader()
                    writer.writerow({field: row.get(field, "") for field in fields})

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "elapsed_sec": "10.0",
                "current_energy": "-1.0",
                "energy_diff": "0.0",
                "rows_physics_diff_status": "0",
                "reference_root": str(root / "missing-reference"),
                "reference_energy": "-1.0",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            write_summary(baseline, common)
            write_summary(
                candidate,
                common
                | {
                    "elapsed_sec": "5.0",
                    "capability_class": "small-d1s-preflight-blocked",
                    "support_tier": "preflight-blocked",
                    "fallback_expected": "true",
                    "fallback_reason": "small-D1S preflight rejected",
                },
            )

            args = argparse.Namespace(
                baseline_summary=baseline,
                candidate_summary=candidate,
                case=["fake_case"],
                energy_tolerance=5.0e-6,
                observable_tolerance=5.0e-6,
                component_tolerance=5.0e-6,
                allow_skip_rows=False,
                min_speedup=1.0,
                residency_policy="none",
                max_candidate_transfer_mib=None,
                max_candidate_h2d_mib=None,
                max_candidate_d2h_mib=None,
                output=None,
            )
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["capability_gate"], "fail")
        self.assertIn("fallback_expected", row["reason"])

    def test_promotion_gate_baseline_is_reference_accepts_clean_cpu_artifact(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common | {"elapsed_sec": "5.0", "run_dir": str(cand_run)},
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate, baseline_is_reference=True)
                )

        self.assertEqual(status, 0)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "promote")
        self.assertEqual(row["physics_gate"], "pass")
        self.assertEqual(row["reference_mode"], "baseline-output")
        self.assertEqual(row["reference_gate"], "pass")
        self.assertEqual(row["direct_rows_status"], "0")

    def test_promotion_gate_uses_candidate_median_timing_for_repeats(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            base_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidates = [root / f"candidate_{index}.tsv" for index in range(3)]

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            for index, (path, elapsed) in enumerate(
                zip(candidates, ("4.0", "5.0", "12.0"))
            ):
                cand_run = root / f"candidate_run_{index}"
                cand_run.mkdir()
                (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
                self.write_promotion_summary(
                    path,
                    common
                    | {
                        "elapsed_sec": elapsed,
                        "run_dir": str(cand_run),
                        "start": f"2026-07-17T00:00:0{index}+00:00",
                    },
                )

            args = self.promotion_args(baseline, candidates[0], baseline_is_reference=True)
            args.candidate_summary = candidates
            args.min_timing_repeats = 3
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

            duplicate_args = self.promotion_args(
                baseline, candidates[0], baseline_is_reference=True
            )
            duplicate_args.candidate_summary = [candidates[0]] * 3
            duplicate_args.min_timing_repeats = 3
            duplicate_captured = io.StringIO()
            with contextlib.redirect_stdout(duplicate_captured):
                duplicate_status = gogny_truth_set.command_promotion_gate(duplicate_args)

        self.assertEqual(status, 0)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "promote")
        self.assertEqual(row["performance_gate"], "pass")
        self.assertEqual(row["candidate_run_count"], "3")
        self.assertEqual(row["candidate_sec_values"], "4.000,5.000,12.000")
        self.assertEqual(row["candidate_sec_median"], "5.000")
        self.assertEqual(row["speedup"], "2.000")
        self.assertEqual(duplicate_status, 1)
        duplicate_lines = duplicate_captured.getvalue().splitlines()
        duplicate_header = duplicate_lines[0].split("\t")
        duplicate_row = dict(zip(duplicate_header, duplicate_lines[1].split("\t")))
        self.assertEqual(duplicate_row["decision"], "reject")
        self.assertEqual(duplicate_row["provenance_gate"], "fail")
        self.assertIn("duplicate_candidate_summary_path", duplicate_row["reason"])

    def test_promotion_repeat_provenance_requires_unique_paths_and_run_identity(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            paths = [root / f"candidate_{index}.tsv" for index in range(3)]
            rows = [
                {
                    "run_dir": str(root / f"run_{index}"),
                    "start": f"2026-07-17T00:00:0{index}+00:00",
                }
                for index in range(3)
            ]

            ok, reason = gogny_truth_set.promotion_repeat_provenance_ok(paths, rows)
            self.assertTrue(ok, reason)

            for bad_paths, bad_rows, expected_reason in (
                ([paths[0], paths[0], paths[2]], rows, "duplicate_candidate_summary_path"),
                (
                    paths,
                    [rows[0], rows[0] | {"start": rows[1]["start"]}, rows[2]],
                    "duplicate_candidate_repeat_run_dir",
                ),
                (
                    paths,
                    [rows[0], rows[1] | {"start": rows[0]["start"]}, rows[2]],
                    "duplicate_candidate_repeat_start",
                ),
                (
                    paths,
                    [rows[0], rows[1] | {"start": ""}, rows[2]],
                    "missing_candidate_repeat_start",
                ),
            ):
                with self.subTest(expected_reason=expected_reason):
                    ok, reason = gogny_truth_set.promotion_repeat_provenance_ok(
                        bad_paths, bad_rows
                    )
                    self.assertFalse(ok)
                    self.assertIn(expected_reason, reason)

    def test_promotion_gate_rejects_slow_candidate_median_even_with_fast_best_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            base_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidates = [root / f"candidate_{index}.tsv" for index in range(3)]

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            for index, (path, elapsed) in enumerate(
                zip(candidates, ("4.0", "11.0", "12.0"))
            ):
                cand_run = root / f"candidate_run_{index}"
                cand_run.mkdir()
                (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
                self.write_promotion_summary(
                    path,
                    common
                    | {
                        "elapsed_sec": elapsed,
                        "run_dir": str(cand_run),
                        "start": f"2026-07-17T00:00:0{index}+00:00",
                    },
                )

            args = self.promotion_args(baseline, candidates[0], baseline_is_reference=True)
            args.candidate_summary = candidates
            args.min_timing_repeats = 3
            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(args)

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["performance_gate"], "fail")
        self.assertEqual(row["candidate_sec_best"], "4.000")
        self.assertEqual(row["candidate_sec_median"], "11.000")
        self.assertIn("speedup=0.909", row["reason"])

    def test_promotion_gate_baseline_is_reference_rejects_row_drift(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(
                MINIMAL_THOOUT.replace("  1N  -542.724908", "  1N  -542.724000"),
                encoding="utf-8",
            )
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common | {"elapsed_sec": "5.0", "run_dir": str(cand_run)},
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate, baseline_is_reference=True)
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        header = lines[0].split("\t")
        row = dict(zip(header, lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["physics_gate"], "fail")
        self.assertEqual(row["direct_rows_status"], "1")
        self.assertIn("direct_rows_mismatch", row["reason"])

    def test_validation_semantic_build_config_allows_only_backend_identity_difference(self) -> None:
        cpu_config = self.build_config("cpu")
        gpu_config = self.build_config("gpu")
        gpu_config["GPU_ARCH"] = "90"

        ok, reason = gogny_truth_set.validation_semantic_build_configs_compatible(
            {"build_config": hfbtho_build_manifest.canonical_json(cpu_config)},
            ({"build_config": hfbtho_build_manifest.canonical_json(gpu_config)},),
        )

        self.assertTrue(ok, reason)
        self.assertIn("semantic_build_config_match", reason)
        self.assertNotIn("USE_GPU", reason)
        self.assertNotIn("GPU_ARCH", reason)

    def test_validation_semantic_build_config_rejects_every_selector_and_legacy_omission(self) -> None:
        baseline_config = self.build_config("cpu")
        baseline = {
            "build_config": hfbtho_build_manifest.canonical_json(baseline_config)
        }

        for selector in gogny_truth_set.VALIDATION_SEMANTIC_BUILD_CONFIG_KEYS:
            with self.subTest(selector=selector):
                candidate_config = self.build_config("gpu")
                old_value = candidate_config[selector]
                candidate_config[selector] = "1" if old_value == "0" else "0"
                ok, reason = (
                    gogny_truth_set.validation_semantic_build_configs_compatible(
                        baseline,
                        (
                            {
                                "build_config": hfbtho_build_manifest.canonical_json(
                                    candidate_config
                                )
                            },
                        ),
                    )
                )
                self.assertFalse(ok)
                self.assertIn(
                    f"{selector}:baseline={baseline_config[selector]}:candidate[1]={candidate_config[selector]}",
                    reason,
                )

        legacy_config = self.build_config("gpu")
        del legacy_config["GOGNY_HYPER"]
        ok, reason = gogny_truth_set.validation_semantic_build_configs_compatible(
            baseline,
            ({"build_config": hfbtho_build_manifest.canonical_json(legacy_config)},),
        )
        self.assertFalse(ok)
        self.assertEqual(
            reason, "candidate[1]_semantic_build_config_missing:GOGNY_HYPER"
        )

    def test_compare_command_fails_closed_on_semantic_build_config_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = (
                "case",
                "mode",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "current_rows",
                "build_config",
            )

            def write_summary(path: Path, mode: str, config: dict[str, str]) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(
                        handle, fieldnames=fields, delimiter="\t", lineterminator="\n"
                    )
                    writer.writeheader()
                    writer.writerow(
                        {
                            "case": "fake_case",
                            "mode": mode,
                            "status": "0",
                            "solver_status": "ended_without_errors",
                            "elapsed_sec": "10.0",
                            "current_energy": "-542.724908",
                            "current_rows": "62",
                            "build_config": hfbtho_build_manifest.canonical_json(
                                config
                            ),
                        }
                    )

            write_summary(baseline, "cpu-gogny", self.build_config("cpu"))
            mismatched_gpu_config = self.build_config("gpu")
            mismatched_gpu_config["GOGNY_HYPER"] = "0"
            write_summary(candidate, "gpu-audit", mismatched_gpu_config)

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_compare(
                    argparse.Namespace(
                        baseline_summary=baseline,
                        candidate_summary=candidate,
                    )
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        row = dict(zip(lines[0].split("\t"), lines[1].split("\t")))
        self.assertEqual(row["semantic_config"], "mismatch")
        self.assertIn(
            "GOGNY_HYPER:baseline=1:candidate[1]=0",
            row["semantic_config_reason"],
        )

    def test_compare_command_rejects_direct_energy_drift_with_matching_semantics(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = (
                "case",
                "mode",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "current_rows",
                "build_config",
                "run_dir",
            )

            def write_summary(
                path: Path,
                *,
                mode: str,
                energy: str,
                config: dict[str, str],
                run_dir: Path,
            ) -> None:
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(
                        handle, fieldnames=fields, delimiter="\t", lineterminator="\n"
                    )
                    writer.writeheader()
                    writer.writerow(
                        {
                            "case": "fake_case",
                            "mode": mode,
                            "status": "0",
                            "solver_status": "ended_without_errors",
                            "elapsed_sec": "10.0",
                            "current_energy": energy,
                            "current_rows": "1",
                            "build_config": hfbtho_build_manifest.canonical_json(
                                config
                            ),
                            "run_dir": str(run_dir),
                        }
                    )

            write_summary(
                baseline,
                mode="cpu-gogny",
                energy="-1385.166933",
                config=self.build_config("cpu"),
                run_dir=base_run,
            )
            write_summary(
                candidate,
                mode="gpu-audit",
                energy="-1385.166912",
                config=self.build_config("gpu"),
                run_dir=cand_run,
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_compare(
                    argparse.Namespace(
                        baseline_summary=baseline,
                        candidate_summary=candidate,
                        energy_tolerance=5.0e-6,
                        observable_tolerance=5.0e-6,
                        allow_near_threshold_tail_rows=False,
                    )
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        row = dict(zip(lines[0].split("\t"), lines[1].split("\t")))
        self.assertEqual(row["semantic_config"], "match")
        self.assertEqual(row["physics"], "mismatch")
        self.assertEqual(row["delta_energy"], "2.10000000607e-05")
        self.assertIn("direct_energy_diff_exceeds_5e-06", row["physics_reason"])

    def test_compare_command_near_threshold_rows_require_explicit_opt_in(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            base_row = "  1N  -542.724908  -0.100000  0.200000  0.300000\n"
            common_payload = (
                "-0.000 -542.724908 50.0 3.520 3.482 | "
                "-10.877 3.600 -13.989 4.166 | -12.176 -14.870"
            )
            baseline_rows = "\n".join(
                (
                    f"  1B 0.00000001 0.20 {common_payload}",
                    f"  1N 0.00000000 0.20 {common_payload}",
                )
            ) + "\n"
            candidate_rows = "\n".join(
                (
                    f"  1B 0.00000001 0.31 {common_payload}",
                    f"  2B 0.00000001 0.33 {common_payload}",
                    f"  2N 0.00000000 0.33 {common_payload}",
                )
            ) + "\n"
            (base_run / "thoout.dat").write_text(
                MINIMAL_THOOUT.replace(base_row, baseline_rows), encoding="utf-8"
            )
            (cand_run / "thoout.dat").write_text(
                MINIMAL_THOOUT.replace(base_row, candidate_rows), encoding="utf-8"
            )
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            fields = (
                "case",
                "mode",
                "status",
                "solver_status",
                "elapsed_sec",
                "current_energy",
                "current_rows",
                "build_config",
                "run_dir",
            )

            for path, mode, config, run_dir, row_count in (
                (
                    baseline,
                    "cpu-gogny",
                    self.build_config("cpu"),
                    base_run,
                    "2",
                ),
                (
                    candidate,
                    "gpu-audit",
                    self.build_config("gpu"),
                    cand_run,
                    "3",
                ),
            ):
                with path.open("w", newline="") as handle:
                    writer = csv.DictWriter(
                        handle, fieldnames=fields, delimiter="\t", lineterminator="\n"
                    )
                    writer.writeheader()
                    writer.writerow(
                        {
                            "case": "fake_case",
                            "mode": mode,
                            "status": "0",
                            "solver_status": "ended_without_errors",
                            "elapsed_sec": "10.0",
                            "current_energy": "-542.724908",
                            "current_rows": row_count,
                            "build_config": hfbtho_build_manifest.canonical_json(
                                config
                            ),
                            "run_dir": str(run_dir),
                        }
                    )

            def compare(allow_near_tail: bool) -> tuple[int, dict[str, str]]:
                captured = io.StringIO()
                with contextlib.redirect_stdout(captured):
                    status = gogny_truth_set.command_compare(
                        argparse.Namespace(
                            baseline_summary=baseline,
                            candidate_summary=candidate,
                            energy_tolerance=5.0e-6,
                            observable_tolerance=5.0e-6,
                            allow_near_threshold_tail_rows=allow_near_tail,
                        )
                    )
                lines = captured.getvalue().splitlines()
                return status, dict(
                    zip(lines[0].split("\t"), lines[1].split("\t"))
                )

            strict_status, strict_row = compare(False)
            opted_in_status, opted_in_row = compare(True)

        self.assertEqual(strict_status, 1)
        self.assertEqual(strict_row["physics"], "mismatch")
        self.assertIn("near_threshold_tail", strict_row["physics_reason"])
        self.assertEqual(opted_in_status, 0)
        self.assertEqual(opted_in_row["physics"], "match")
        self.assertEqual(opted_in_row["semantic_config"], "match")

    def test_promotion_gate_rejects_cpu_gpu_semantic_build_config_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            base_run.mkdir()
            cand_run.mkdir()
            (base_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            (cand_run / "thoout.dat").write_text(MINIMAL_THOOUT, encoding="utf-8")
            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"

            def provenance_fields(config: dict[str, str]) -> dict[str, str]:
                return {
                    "build_flavor": hfbtho_build_manifest.expected_build_flavor(
                        config
                    ),
                    "build_config": hfbtho_build_manifest.canonical_json(config),
                    "build_config_digest": hfbtho_build_manifest.canonical_digest(
                        config
                    ),
                    "compiled_input_count": str(
                        len(hfbtho_build_manifest.expected_compiled_inputs(config))
                    ),
                    "build_recipe_input_count": str(
                        len(
                            hfbtho_build_manifest.expected_build_recipe_inputs(
                                config
                            )
                        )
                    ),
                }

            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "nan",
                "rows_physics_diff_status": "no_reference",
                "reference_root": "",
                "reference_energy": "",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            cpu_config = self.build_config("cpu")
            gpu_config = self.build_config("gpu")
            gpu_config["GOGNY_HYPER"] = "0"
            gpu_config["BACKEND_CPPFLAGS"] = (
                hfbtho_build_manifest.expected_backend_cppflags(gpu_config)
            )
            self.write_promotion_summary(
                baseline,
                common
                | {
                    "mode": "cpu-gogny",
                    "elapsed_sec": "10.0",
                    "run_dir": str(base_run),
                }
                | provenance_fields(cpu_config),
            )
            self.write_promotion_summary(
                candidate,
                common
                | {
                    "mode": "gpu-audit",
                    "elapsed_sec": "5.0",
                    "run_dir": str(cand_run),
                }
                | provenance_fields(gpu_config),
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(
                        baseline, candidate, baseline_is_reference=True
                    )
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        row = dict(zip(lines[0].split("\t"), lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["semantic_config_gate"], "fail")
        self.assertEqual(row["provenance_gate"], "fail")
        self.assertEqual(row["physics_gate"], "pass")
        self.assertIn(
            "GOGNY_HYPER:baseline=1:candidate[1]=0", row["reason"]
        )

    def test_promotion_gate_rejects_unattested_shared_reference_root(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base_run = root / "baseline_run"
            cand_run = root / "candidate_run"
            reference_root = root / "shared_reference"
            base_run.mkdir()
            cand_run.mkdir()
            reference_root.mkdir()
            for output in (
                base_run / "thoout.dat",
                cand_run / "thoout.dat",
                reference_root / "thoout.dat",
            ):
                output.write_text(MINIMAL_THOOUT, encoding="utf-8")

            baseline = root / "baseline.tsv"
            candidate = root / "candidate.tsv"
            common = {
                "case": "fake_case",
                "capability_class": "large-even-even-fast-eligible",
                "support_tier": "stable-large-with-experimental-fast-option",
                "fallback_expected": "false",
                "fallback_reason": "",
                "status": "0",
                "solver_status": "ended_without_errors",
                "current_energy": "-542.724908",
                "energy_diff": "0",
                "rows_physics_diff_status": "0",
                "reference_root": str(reference_root),
                "reference_energy": "-542.724908",
                "transfer_h2d_mib": "2.0",
                "transfer_d2h_mib": "2.0",
                "gpu_samples": "10",
                "gpu_shape": "sustained",
                "gpu_active10_pct": "90.0",
                "gpu_max_util_pct": "100",
                "gpu_max_mem_mib": "4096",
            }
            self.write_promotion_summary(
                baseline,
                common | {"elapsed_sec": "10.0", "run_dir": str(base_run)},
            )
            self.write_promotion_summary(
                candidate,
                common | {"elapsed_sec": "5.0", "run_dir": str(cand_run)},
            )

            captured = io.StringIO()
            with contextlib.redirect_stdout(captured):
                status = gogny_truth_set.command_promotion_gate(
                    self.promotion_args(baseline, candidate)
                )

        self.assertEqual(status, 1)
        lines = captured.getvalue().splitlines()
        row = dict(zip(lines[0].split("\t"), lines[1].split("\t")))
        self.assertEqual(row["decision"], "reject")
        self.assertEqual(row["reference_gate"], "fail")
        self.assertEqual(row["reference_mode"], "unattested-shared-reference")
        self.assertIn("shared_reference_root_unattested", row["reason"])

        for gate in (
            "provenance_gate",
            "semantic_config_gate",
            "capability_gate",
            "ownership_gate",
            "residency_gate",
            "performance_gate",
            "telemetry_gate",
        ):
            self.assertEqual(row[gate], "pass", gate)


if __name__ == "__main__":
    unittest.main()
