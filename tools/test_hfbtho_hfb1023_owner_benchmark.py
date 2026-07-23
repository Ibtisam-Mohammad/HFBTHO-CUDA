#!/usr/bin/env python3
"""Tests for the same-binary HFB1023 owner A/B benchmark."""

from __future__ import annotations

from dataclasses import replace
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in os.sys.path:
    os.sys.path.insert(0, str(TOOLS))

import hfbtho_hfb1023_owner_benchmark as benchmark


ENDED_OUTPUT = (
    " HFBTHO_SOLVER ended without errors\n"
    " tEnergy: ehfb -1648.700670\n"
)


class HFB1023OwnerBenchmarkTests(unittest.TestCase):
    def make_case(
        self, root: Path
    ) -> tuple[benchmark.oracle.OracleManifest, benchmark.oracle.CaseSpec]:
        reference = root / "reference" / "run_000014"
        reference.mkdir(parents=True)
        namelist = reference / "hfbtho_NAMELIST.dat"
        namelist.write_text(
            "&HFBTHO_GENERAL\n"
            " proton_number=82, neutron_number=126, number_of_shells=20,\n"
            " type_of_coulomb=0, functional='D1S' /\n",
            encoding="utf-8",
        )
        (reference / "hfbtho.out").write_text(ENDED_OUTPUT, encoding="utf-8")
        (reference / "thoout.dat").write_text(ENDED_OUTPUT, encoding="utf-8")
        case = benchmark.oracle.CaseSpec(
            name="run_000014",
            family="d1s_core",
            reference_dir=reference,
            namelist=namelist,
            timeout_sec=30,
            gpu_expectation="device_required",
            gpu_pass_expectations={
                "pass1": "device_required",
                "pass2": "fallback_allowed",
            },
            hashes={
                "hfbtho_NAMELIST.dat": benchmark.oracle.file_sha256(namelist),
                "hfbtho.out": benchmark.oracle.file_sha256(reference / "hfbtho.out"),
                "thoout.dat": benchmark.oracle.file_sha256(reference / "thoout.dat"),
            },
            contracts=(),
        )
        manifest_path = root / "manifest.json"
        manifest_path.write_text("{}\n", encoding="utf-8")
        manifest = benchmark.oracle.OracleManifest(
            path=manifest_path,
            sha256=benchmark.oracle.file_sha256(manifest_path),
            schema_version=1,
            archive_provenance={"status": "unit_test"},
            input_artifact="hfbtho_NAMELIST.dat",
            standard_artifacts=("hfbtho.out", "thoout.dat"),
            cases=(case,),
        )
        return manifest, case

    def write_fake_executable(
        self,
        path: Path,
        *,
        owner_marker: str = "candidate_scratch_only",
        sleep_control: str = "0",
        sleep_candidate: str = "0",
    ) -> Path:
        if owner_marker == "candidate_scratch_only":
            marker_condition = (
                '[ "$owner" = "1" ] && [ "$is_restart" = "0" ]'
            )
        elif owner_marker == "candidate_only":
            marker_condition = '[ "$owner" = "1" ]'
        elif owner_marker == "always":
            marker_condition = "true"
        elif owner_marker == "never":
            marker_condition = "false"
        else:
            raise ValueError(owner_marker)
        path.write_text(
            "#!/bin/sh\n"
            f"owner=\"${{{benchmark.OWNER_ENV}:-0}}\"\n"
            "mode=\"${HFBTHO_GPU_MODE:-unset}\"\n"
            "is_restart=0\n"
            f"if [ -f {benchmark.oracle.CHECKPOINT_FILENAME} ]; then "
            "is_restart=1; fi\n"
            "if [ -n \"${HFB1023_FAKE_PID_LOG:-}\" ]; then "
            "printf '%s %s %s %s\\n' \"$$\" \"$owner\" \"$mode\" "
            "\"$is_restart\" >> \"$HFB1023_FAKE_PID_LOG\"; fi\n"
            "if [ \"$is_restart\" = \"1\" ] && [ \"$owner\" = \"1\" ]; then\n"
            "  echo 'scratch-only HFB1023 owner leaked into restart' >&2\n"
            "  exit 91\n"
            "fi\n"
            "if [ \"$is_restart\" = \"0\" ]; then\n"
            f"  if [ \"$owner\" = \"1\" ]; then sleep {sleep_candidate}; "
            f"else sleep {sleep_control}; fi\n"
            "fi\n"
            f"if {marker_condition}; then\n"
            "  echo '[HFB1023_PHASE2_TERMORDER_OWNER] iter=1 mode=owner "
            "status=owned owner_calls=1 path=pipeline launches=210/210 "
            "active_pairs=72031/72031 census_epoch=1 visited_pairs=72031 "
            "zero_pairs=0 mapped_pairs=72031 owner_claims=144062 "
            "duplicate_claims=0 pair_dispatch_errors=0'\n"
            "fi\n"
            "if [ \"$is_restart\" = \"1\" ]; then\n"
            "  echo '[GPU_FALLBACK] restart/WEL path is not promoted'\n"
            "else\n"
            "  echo '[GOGNY_RESIDENCY] iter=1 brin=device rkak=device density=device "
            "fields=device broyden=gpu field_source=device_field_kernel "
            "pack_fallback=no'\n"
            "  echo '[GOGNY_RESIDENCY] gamdel_iter=1 field_path=device "
            "field_source=device_field_kernel pack_fallback=no "
            "brout_d2h_for_cpu_mix=no brin_h2d_after_cpu_mix=no broyden=gpu'\n"
            "fi\n"
            f"payload='{ENDED_OUTPUT.strip()}'\n"
            f"if [ -f {benchmark.oracle.CHECKPOINT_FILENAME} ]; then\n"
            "  printf '%s\\n' \"$payload\" > thoout.dat\n"
            "else\n"
            "  printf '%s\\n' \"$payload\" > hfbtho.out\n"
            f"  printf 'checkpoint\\n' > {benchmark.oracle.CHECKPOINT_FILENAME}\n"
            "fi\n",
            encoding="utf-8",
        )
        path.chmod(0o755)
        return path

    def snapshot(self, executable: Path, root: Path) -> tuple[Path, str, dict[str, str]]:
        digest = benchmark.oracle.file_sha256(executable)
        build = {"status": "unverified_override", "executable_sha256": digest}
        output = root / "snapshot-root"
        output.mkdir(parents=True)
        snapshot, snapshot_digest = benchmark.snapshot_executable(
            executable, output, build
        )
        return snapshot, snapshot_digest, build

    def test_default_case_and_case_normalization(self) -> None:
        args = benchmark.build_parser().parse_args([])
        self.assertEqual(args.case, "run_000014")
        self.assertEqual(benchmark.normalize_case_name("000014"), "run_000014")
        self.assertEqual(benchmark.normalize_case_name("14"), "run_000014")
        with self.assertRaises(benchmark.BenchmarkError):
            benchmark.normalize_case_name("pb208")

    def test_pass_policy_times_strict_scratch_and_accepts_manifest_restart(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            _, case = self.make_case(Path(tmp))
            pass1 = benchmark.resolve_pass_policy(case, "pass1", "required")
            pass2 = benchmark.resolve_pass_policy(case, "pass2", "required")

            self.assertEqual(pass1["expectation"], "device_required")
            self.assertEqual(pass1["effective_gpu_mode"], "required")
            self.assertTrue(pass1["timed"])
            self.assertEqual(pass1["owner_validation"], "required")
            self.assertEqual(pass1["owner_environment_policy"], "arm_ab")
            self.assertTrue(pass1["require_fallback_free"])
            self.assertTrue(pass1["require_device_authority"])

            self.assertEqual(pass2["expectation"], "fallback_allowed")
            self.assertEqual(pass2["effective_gpu_mode"], "auto")
            self.assertFalse(pass2["timed"])
            self.assertEqual(pass2["owner_validation"], "not_required")
            self.assertEqual(pass2["owner_environment_policy"], "forced_off")
            self.assertFalse(pass2["require_fallback_free"])
            self.assertFalse(pass2["require_device_authority"])

            arms = benchmark.build_arm_environments(
                omp_threads=1,
                gpu_mode="required",
                ambient={"PATH": os.environ["PATH"]},
            )
            pass1_environments = {
                arm: benchmark._environment_for_pass(arms[arm], pass1)
                for arm in ("control", "candidate")
            }
            pass2_environments = {
                arm: benchmark._environment_for_pass(arms[arm], pass2)
                for arm in ("control", "candidate")
            }
            pass1_differences = sorted(
                key
                for key in set(pass1_environments["control"]["environment"])
                | set(pass1_environments["candidate"]["environment"])
                if pass1_environments["control"]["environment"].get(key)
                != pass1_environments["candidate"]["environment"].get(key)
            )
            pass2_differences = sorted(
                key
                for key in set(pass2_environments["control"]["environment"])
                | set(pass2_environments["candidate"]["environment"])
                if pass2_environments["control"]["environment"].get(key)
                != pass2_environments["candidate"]["environment"].get(key)
            )
            self.assertEqual(pass1_differences, [benchmark.OWNER_ENV])
            self.assertEqual(pass2_differences, [])
            self.assertEqual(
                pass2_environments["candidate"]["effective_owner_value"], "0"
            )

            invalid = replace(
                case,
                gpu_pass_expectations={
                    "pass1": "fallback_allowed",
                    "pass2": "fallback_allowed",
                },
            )
            with self.assertRaisesRegex(
                benchmark.BenchmarkError, "requires manifest expectation device_required"
            ):
                benchmark.resolve_pass_policy(invalid, "pass1", "required")

            stage_contract = benchmark.oracle.GPUStageContract(
                event="density",
                stage="density",
                phase="pairing_regularization_density",
                species="both",
                owner="device",
                status="committed",
                generation="positive",
                coverage="trajectory",
            )
            stage_scoped = replace(
                case,
                gpu_pass_expectations={
                    "pass1": "device_required",
                    "pass2": "stage_required",
                },
                gpu_stage_contracts={
                    "pass1": (),
                    "pass2": (stage_contract,),
                },
            )
            with self.assertRaisesRegex(
                benchmark.BenchmarkError,
                "cannot certify stage_required structured-audit contracts",
            ):
                benchmark.resolve_pass_policy(stage_scoped, "pass2", "required")

    def test_arm_environments_are_sanitized_and_differ_only_by_owner(self) -> None:
        ambient = {
            "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
            "LD_PRELOAD": "/tmp/not-loaded.so",
            "HFBTHO_GPU_AUDIT_FILE": "/tmp/ambient-audit.jsonl",
            "HFBTHO_GOGNY_GPU_SYNC_DEBUG": "1",
            "HFBTHO_HFB1022_PHASE2_TERMCACHE_TEMPLATE_INTERN": "1",
            "NON_HFBTHO_SENTINEL": "preserved",
        }
        arms = benchmark.build_arm_environments(
            omp_threads=4, gpu_mode="required", ambient=ambient
        )
        control = arms["control"]["environment"]
        candidate = arms["candidate"]["environment"]

        self.assertEqual(arms["contract"]["difference_keys"], [benchmark.OWNER_ENV])
        self.assertEqual(control[benchmark.OWNER_ENV], "0")
        self.assertEqual(candidate[benchmark.OWNER_ENV], "1")
        self.assertEqual(control["NON_HFBTHO_SENTINEL"], "preserved")
        self.assertNotIn("LD_PRELOAD", control)
        for name in benchmark.PRESENCE_ONLY_ENV_REMOVALS:
            self.assertNotIn(name, control)
            self.assertNotIn(name, candidate)
        for name in benchmark.CONFLICT_OFF_ENVS:
            with self.subTest(name=name):
                self.assertEqual(control[name], "0")
                self.assertEqual(candidate[name], "0")

    def test_promotion_gate_requires_confidence_and_five_percent(self) -> None:
        passed = benchmark.evaluate_promotion_gate(
            [10.0, 10.1, 9.9, 10.2, 9.8],
            [8.0, 8.1, 7.9, 8.2, 7.8],
            bootstrap_samples=500,
            seed=7,
        )
        self.assertTrue(passed["passed"])
        self.assertGreaterEqual(
            passed["speedup_control_over_candidate"], benchmark.PROMOTION_MIN_SPEEDUP
        )
        self.assertGreater(passed["bootstrap_95_interval"][0], 1.0)

        too_small = benchmark.evaluate_promotion_gate(
            [10.0] * 5,
            [9.7] * 5,
            bootstrap_samples=100,
            seed=7,
        )
        self.assertFalse(too_small["passed"])
        self.assertIn("whole_run_speedup_below_1.05", too_small["reasons"])

        not_confident = benchmark.evaluate_promotion_gate(
            [8.0, 12.0, 8.0, 12.0, 10.0],
            [10.0, 8.0, 10.0, 8.0, 9.0],
            bootstrap_samples=500,
            seed=11,
        )
        self.assertFalse(not_confident["passed"])
        self.assertIn(
            "bootstrap_95_lower_bound_not_above_1", not_confident["reasons"]
        )

    def test_workflow_validates_candidate_and_forbids_control_marker(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest, case = self.make_case(root)
            executable = self.write_fake_executable(root / "fake_hfbtho.sh")
            snapshot, digest, build = self.snapshot(executable, root)
            environments = benchmark.build_arm_environments(
                omp_threads=1, gpu_mode="required", ambient={"PATH": os.environ["PATH"]}
            )
            with mock.patch.object(
                benchmark.oracle,
                "compare_case_to_root",
                return_value={"passed": True, "channels": {}, "contracts": []},
            ):
                for index, arm in enumerate(("control", "candidate"), 1):
                    result = benchmark.execute_workflow(
                        manifest=manifest,
                        case=case,
                        arm=arm,
                        run_kind="unit",
                        run_index=index,
                        executable_snapshot=snapshot,
                        snapshot_sha256=digest,
                        build=build,
                        run_dir=root / "runs" / arm,
                        environment_info=environments[arm],
                        timeout_sec=10,
                        energy_tol=5.0e-6,
                        observable_tol=5.0e-6,
                        row_numeric_tol=5.0e-7,
                    )
                    self.assertTrue(result["passed"])
                    pass1 = result["passes"]["pass1"]
                    pass2 = result["passes"]["pass2"]
                    self.assertTrue(pass1["owner_validation"]["passed"])
                    self.assertEqual(
                        pass1["owner_validation"]["requirement"],
                        "required" if arm == "candidate" else "forbidden",
                    )
                    self.assertTrue(pass1["fallback_free"])
                    self.assertTrue(pass1["device_authority"])
                    self.assertEqual(pass1["gpu_mode"], "required")
                    self.assertEqual(
                        pass1["effective_owner_value"],
                        "1" if arm == "candidate" else "0",
                    )

                    self.assertTrue(pass2["owner_validation"]["passed"])
                    self.assertEqual(
                        pass2["owner_validation"]["requirement"], "not_required"
                    )
                    self.assertEqual(pass2["gpu_expectation"], "fallback_allowed")
                    self.assertEqual(pass2["gpu_mode"], "auto")
                    self.assertEqual(pass2["owner_environment_policy"], "forced_off")
                    self.assertEqual(pass2["effective_owner_value"], "0")
                    self.assertFalse(pass2["fallback_free"])
                    self.assertFalse(pass2["device_authority"])
                    self.assertTrue(pass2["runtime_validation"]["fallback_accepted"])
                    self.assertEqual(result["timed_pass"], "pass1")
                    self.assertEqual(result["elapsed_sec"], pass1["elapsed_sec"])
                    self.assertGreater(
                        result["validation_elapsed_sec"], result["elapsed_sec"]
                    )
                    for pass_result in (pass1, pass2):
                        self.assertEqual(pass_result["snapshot_sha256_after"], digest)
                        self.assertGreater(pass_result["elapsed_sec"], 0.0)
                        self.assertTrue(Path(pass_result["provenance_path"]).is_file())

            control_log = (root / "runs" / "control" / "run.log").read_text()
            candidate_log = (root / "runs" / "candidate" / "run.log").read_text()
            self.assertNotIn(benchmark.OWNER_MARKER, control_log)
            self.assertIn(benchmark.OWNER_MARKER, candidate_log)

    def test_workflow_fails_missing_candidate_marker_and_leaked_control_marker(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest, case = self.make_case(root)
            environments = benchmark.build_arm_environments(
                omp_threads=1, gpu_mode="required", ambient={"PATH": os.environ["PATH"]}
            )
            comparison = mock.patch.object(
                benchmark.oracle,
                "compare_case_to_root",
                return_value={"passed": True, "channels": {}, "contracts": []},
            )
            with comparison:
                missing = self.write_fake_executable(
                    root / "missing.sh", owner_marker="never"
                )
                snapshot, digest, build = self.snapshot(missing, root / "missing-root")
                with self.assertRaises(benchmark.BenchmarkError):
                    benchmark.execute_workflow(
                        manifest=manifest,
                        case=case,
                        arm="candidate",
                        run_kind="unit",
                        run_index=1,
                        executable_snapshot=snapshot,
                        snapshot_sha256=digest,
                        build=build,
                        run_dir=root / "missing-run",
                        environment_info=environments["candidate"],
                        timeout_sec=10,
                        energy_tol=5.0e-6,
                        observable_tol=5.0e-6,
                        row_numeric_tol=5.0e-7,
                    )

                leaked = self.write_fake_executable(
                    root / "leaked.sh", owner_marker="always"
                )
                snapshot, digest, build = self.snapshot(leaked, root / "leaked-root")
                with self.assertRaises(benchmark.BenchmarkError):
                    benchmark.execute_workflow(
                        manifest=manifest,
                        case=case,
                        arm="control",
                        run_kind="unit",
                        run_index=1,
                        executable_snapshot=snapshot,
                        snapshot_sha256=digest,
                        build=build,
                        run_dir=root / "leaked-run",
                        environment_info=environments["control"],
                        timeout_sec=10,
                        energy_tol=5.0e-6,
                        observable_tol=5.0e-6,
                        row_numeric_tol=5.0e-7,
                    )

    def test_device_required_restart_is_rejected_before_execution(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest, case = self.make_case(root)
            strict_case = replace(
                case,
                gpu_pass_expectations={
                    "pass1": "device_required",
                    "pass2": "device_required",
                },
            )
            strict_manifest = replace(manifest, cases=(strict_case,))
            with self.assertRaisesRegex(
                benchmark.BenchmarkError, "scratch-only owner"
            ):
                benchmark.resolve_pass_policy(strict_case, "pass2", "required")

            with mock.patch.object(
                benchmark.oracle, "load_manifest", return_value=strict_manifest
            ):
                args = benchmark.build_parser().parse_args(
                    ["--output-root", str(root / "strict-run")]
                )
                with self.assertRaisesRegex(
                    benchmark.BenchmarkError, "scratch-only owner"
                ):
                    benchmark.command_run(args)

    def test_pair_scientific_comparison_failure_is_fatal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _, case = self.make_case(root)
            control = {"run_dir": str(root / "control")}
            candidate = {"run_dir": str(root / "candidate")}
            with mock.patch.object(
                benchmark.oracle,
                "compare_run_roots",
                return_value={
                    "passed": False,
                    "channels": {"hfbtho.out": {"passed": False}},
                    "contracts": [],
                },
            ) as compare:
                with self.assertRaisesRegex(
                    benchmark.BenchmarkError,
                    "same-source trajectory comparison failed",
                ):
                    benchmark._compare_arms(
                        case,
                        control,
                        candidate,
                        energy_tol=5.0e-6,
                        observable_tol=5.0e-6,
                        row_numeric_tol=5.0e-7,
                    )
            compare.assert_called_once_with(
                case,
                Path(control["run_dir"]),
                Path(candidate["run_dir"]),
                energy_tol=5.0e-6,
                observable_tol=5.0e-6,
                row_numeric_tol=5.0e-7,
            )

    def test_command_uses_one_snapshot_fresh_processes_and_alternating_pairs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            manifest, _ = self.make_case(root)
            pid_log = root / "pids.log"
            executable = self.write_fake_executable(
                root / "fake_hfbtho.sh",
                sleep_control="0.025",
                sleep_candidate="0.002",
            )
            executable_digest = benchmark.oracle.file_sha256(executable)
            build = {
                "status": "verified",
                "manifest_binary_sha256": executable_digest,
                "executable_sha256": executable_digest,
            }
            output_root = root / "benchmark"
            args = benchmark.build_parser().parse_args(
                [
                    "--gpu-exe",
                    str(executable),
                    "--output-root",
                    str(output_root),
                    "--pairs",
                    "2",
                    "--bootstrap-samples",
                    "100",
                    "--omp-threads",
                    "1",
                ]
            )
            comparison = {"passed": True, "channels": {}, "contracts": []}
            source = {"commit": "unit", "dirty_patch_sha256": "0" * 64}
            with (
                mock.patch.dict(
                    os.environ,
                    {"HFB1023_FAKE_PID_LOG": str(pid_log)},
                    clear=False,
                ),
                mock.patch.object(benchmark.oracle, "load_manifest", return_value=manifest),
                mock.patch.object(
                    benchmark.oracle,
                    "_verified_build_provenance",
                    return_value=build,
                ),
                mock.patch.object(
                    benchmark.oracle,
                    "_current_source_provenance",
                    return_value=source,
                ),
                mock.patch.object(
                    benchmark.oracle,
                    "_runtime_accelerator_provenance",
                    return_value={"status": "unit_test"},
                ),
                mock.patch.object(
                    benchmark.oracle,
                    "compare_case_to_root",
                    return_value=comparison,
                ),
                mock.patch.object(
                    benchmark.oracle,
                    "compare_run_roots",
                    return_value=comparison,
                ),
            ):
                status = benchmark.command_run(args)

            self.assertEqual(status, 0)
            summary = benchmark.json.loads(
                (output_root / "benchmark_summary.json").read_text()
            )
            self.assertTrue(summary["passed"])
            self.assertEqual(
                [item["execution_order"] for item in summary["pairs"]],
                [["control", "candidate"], ["candidate", "control"]],
            )
            self.assertEqual(summary["environment_contract"]["difference_keys"], [benchmark.OWNER_ENV])
            self.assertTrue(summary["executable"]["snapshot_unchanged"])
            self.assertEqual(
                summary["executable"]["snapshot_sha256"], executable_digest
            )
            self.assertTrue(summary["promotion_gate"]["passed"])
            self.assertGreaterEqual(
                summary["promotion_gate"]["speedup_control_over_candidate"], 1.05
            )
            self.assertEqual(
                summary["timing_policy"]["workflow"],
                "scratch_timed_restart_validation",
            )
            self.assertEqual(summary["timing_policy"]["timed_passes"], ["pass1"])
            self.assertEqual(
                summary["timing_policy"]["untimed_validation_passes"], ["pass2"]
            )
            self.assertEqual(
                summary["timing_policy"]["owner_environment_ab_passes"], ["pass1"]
            )
            self.assertEqual(
                summary["timing_policy"]["owner_environment_forced_off_passes"],
                ["pass2"],
            )
            self.assertEqual(
                summary["pass_policies"]["pass2"]["effective_gpu_mode"], "auto"
            )
            for pair in summary["pairs"]:
                for arm_result in pair["arms"].values():
                    self.assertEqual(
                        arm_result["elapsed_sec"],
                        arm_result["passes"]["pass1"]["elapsed_sec"],
                    )
                    self.assertEqual(arm_result["passes"]["pass1"]["gpu_mode"], "required")
                    self.assertEqual(arm_result["passes"]["pass2"]["gpu_mode"], "auto")
                    self.assertEqual(
                        arm_result["passes"]["pass2"]["effective_owner_value"], "0"
                    )
                    self.assertTrue(
                        arm_result["passes"]["pass2"]["runtime_validation"][
                            "fallback_accepted"
                        ]
                    )

            pid_rows = [line.split() for line in pid_log.read_text().splitlines()]
            # Two warm-up arms plus two paired arms, each with scratch and restart.
            self.assertEqual(len(pid_rows), 12)
            self.assertEqual(len({row[0] for row in pid_rows}), 12)
            self.assertTrue(
                all(row[2] == ("required" if row[3] == "0" else "auto") for row in pid_rows)
            )
            self.assertTrue(all(row[1] == "0" for row in pid_rows if row[3] == "1"))
            scratch_rows = [row for row in pid_rows if row[3] == "0"]
            self.assertEqual(sum(row[1] == "0" for row in scratch_rows), 3)
            self.assertEqual(sum(row[1] == "1" for row in scratch_rows), 3)
            snapshots = {
                pass_result["snapshot_sha256_before"]
                for pair in summary["pairs"]
                for arm in pair["arms"].values()
                for pass_result in arm["passes"].values()
            }
            self.assertEqual(snapshots, {executable_digest})


if __name__ == "__main__":
    unittest.main()
