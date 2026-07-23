#!/usr/bin/env python3
"""Unit tests for the clean reference-16 timing statistics and policy."""

import json
import os
import contextlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock


TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import hfbtho_reference16_benchmark as benchmark
import hfbtho_reference16_oracle as oracle


class BenchmarkStatisticsTests(unittest.TestCase):
    def test_release_parser_defaults_to_serial_correctness_thread_count(self) -> None:
        args = benchmark.build_parser().parse_args([])
        self.assertEqual(args.campaign_kind, "release")
        self.assertEqual(args.omp_threads, 1)

    def test_percentile_interpolates_and_validates(self) -> None:
        self.assertEqual(benchmark.percentile([1.0, 3.0], 0.5), 2.0)
        with self.assertRaises(ValueError):
            benchmark.percentile([], 0.5)

    def test_paired_bootstrap_is_deterministic(self) -> None:
        cpu = [20.0, 21.0, 19.0, 20.5, 19.5]
        gpu = [10.0, 10.5, 9.5, 10.25, 9.75]
        first = benchmark.bootstrap_speedup_interval(cpu, gpu, samples=500, seed=7)
        second = benchmark.bootstrap_speedup_interval(cpu, gpu, samples=500, seed=7)
        self.assertEqual(first, second)
        self.assertGreater(first[0], 1.0)

    def test_long_case_gate_requires_speedup_and_confidence(self) -> None:
        gate = benchmark.evaluate_case_gate(
            [30.0, 31.0, 29.0, 30.5, 29.5],
            [15.0, 15.5, 14.5, 15.25, 14.75],
            bootstrap_samples=500,
            seed=11,
        )
        self.assertTrue(gate["passed"])
        self.assertEqual(gate["case_class"], "long")
        self.assertEqual(gate["contract_speedup_threshold"], 1.5)

    def test_short_case_regression_is_rejected(self) -> None:
        gate = benchmark.evaluate_case_gate(
            [10.0] * 9,
            [10.6] * 9,
            bootstrap_samples=100,
            seed=13,
        )
        self.assertFalse(gate["passed"])
        self.assertIn("short_case_regressed_over_5pct", gate["reasons"])

    def test_aggregate_uses_corpus_wall_time(self) -> None:
        cases = [
            {"cpu": [100.0, 102.0, 98.0], "gpu": [40.0, 41.0, 39.0]},
            {"cpu": [10.0, 10.0, 10.0], "gpu": [10.0, 10.0, 10.0]},
        ]
        self.assertAlmostEqual(benchmark.aggregate_speedup(cases), 110.0 / 50.0)
        lower, upper = benchmark.bootstrap_aggregate_interval(cases, samples=200, seed=3)
        self.assertGreater(lower, 1.0)
        self.assertGreaterEqual(upper, lower)

    def test_partial_diagnostic_does_not_apply_corpus_two_x_threshold(self) -> None:
        samples = [{"cpu": [12.0] * 9, "gpu": [10.0] * 9}]
        diagnostic = benchmark.evaluate_aggregate_gate(
            samples,
            complete_corpus=False,
            bootstrap_samples=100,
            seed=3,
        )
        self.assertTrue(diagnostic["passed"], diagnostic)
        self.assertFalse(diagnostic["corpus_speedup_contract_applies"])
        self.assertNotIn("aggregate_speedup_below_2", diagnostic["reasons"])

        corpus = benchmark.evaluate_aggregate_gate(
            samples,
            complete_corpus=True,
            bootstrap_samples=100,
            seed=3,
        )
        self.assertFalse(corpus["passed"])
        self.assertIn("aggregate_speedup_below_2", corpus["reasons"])

    def test_noisy_preliminary_samples_escalate_independently_of_duration(self) -> None:
        noisy, metrics = benchmark.timing_samples_are_noisy(
            [40.0, 40.1, 39.9, 40.0, 40.0],
            [20.0, 24.0, 17.0, 22.0, 18.0],
        )
        self.assertTrue(noisy)
        self.assertGreater(
            metrics["gpu_relative_mad"], benchmark.NOISY_RELATIVE_MAD_THRESHOLD
        )
        stable, _ = benchmark.timing_samples_are_noisy(
            [40.0, 40.1, 39.9, 40.0, 40.0],
            [20.0, 20.05, 19.95, 20.0, 20.0],
        )
        self.assertFalse(stable)

    def test_clean_environment_disables_timing_instrumentation(self) -> None:
        old = os.environ.get("HFBTHO_GPU_AUDIT_FILE")
        os.environ["HFBTHO_GPU_AUDIT_FILE"] = "/tmp/ambient-audit.jsonl"
        try:
            environment = benchmark.clean_environment("gpu", 4, "required")
        finally:
            if old is None:
                os.environ.pop("HFBTHO_GPU_AUDIT_FILE", None)
            else:
                os.environ["HFBTHO_GPU_AUDIT_FILE"] = old
        self.assertNotIn("HFBTHO_GPU_AUDIT_FILE", environment)
        self.assertEqual(environment["HFBTHO_GOGNY_RESIDENCY_TRACE"], "0")
        self.assertEqual(environment["HFBTHO_GPU_MODE"], "required")
        self.assertEqual(environment["OMP_NUM_THREADS"], "4")

    def test_clean_environment_accepts_validated_gpu_only_owner_switch(self) -> None:
        key = "HFBTHO_HFB1027_PAIRING_REGULARIZATION_DENSIT_GPU"
        overrides = oracle.parse_gpu_env_overrides([f"{key}=1"])
        self.assertEqual(
            benchmark._validate_timing_gpu_env_overrides(
                {"HFBTHO_HFB1028_FINITE_TEMPERATURE_DENSIT_GPU": "1"}
            ),
            {"HFBTHO_HFB1028_FINITE_TEMPERATURE_DENSIT_GPU": "1"},
        )
        gpu_environment = benchmark.clean_environment(
            "gpu", 1, "required", overrides
        )
        cpu_environment = benchmark.clean_environment(
            "cpu", 1, "off", overrides
        )
        self.assertEqual(gpu_environment[key], "1")
        self.assertNotIn(key, cpu_environment)
        gpu_provenance: dict[str, object] = {}
        cpu_provenance: dict[str, object] = {}
        benchmark._attach_gpu_env_provenance(
            gpu_provenance, "gpu", overrides
        )
        benchmark._attach_gpu_env_provenance(
            cpu_provenance, "cpu", overrides
        )
        self.assertEqual(gpu_provenance["gpu_env_overrides"], overrides)
        self.assertEqual(
            gpu_provenance["gpu_env_overrides_digest"],
            oracle.hfbtho_build_manifest.canonical_digest(overrides),
        )
        self.assertEqual(cpu_provenance, {})
        default_gpu_provenance: dict[str, object] = {}
        benchmark._attach_gpu_env_provenance(
            default_gpu_provenance, "gpu", {}
        )
        self.assertEqual(default_gpu_provenance, {})
        for forbidden in (
            "HFBTHO_GPU_MODE",
            "HFBTHO_GPU_AUDIT_FILE",
            "OMP_NUM_THREADS",
        ):
            with self.subTest(forbidden=forbidden), self.assertRaises(
                oracle.OracleError
            ):
                benchmark._validate_timing_gpu_env_overrides({forbidden: "1"})
        for instrumentation_key in (
            "HFBTHO_GOGNY_RESIDENCY_TRACE",
            "HFBTHO_HFB314_TIMING_PROFILE",
        ):
            with self.subTest(
                instrumentation_key=instrumentation_key
            ), self.assertRaisesRegex(
                benchmark.BenchmarkError, "may not enable instrumentation"
            ):
                benchmark._validate_timing_gpu_env_overrides(
                    {instrumentation_key: "1"}
                )

    def test_manifest_gpu_policy_is_resolved_per_pass(self) -> None:
        case = oracle.CaseSpec(
            name="run_000005",
            family="test",
            reference_dir=Path("/tmp/reference"),
            namelist=Path("/tmp/reference/hfbtho_NAMELIST.dat"),
            timeout_sec=1,
            gpu_expectation="device_required",
            hashes={},
            contracts=(),
            gpu_pass_expectations={
                "pass1": "device_required",
                "pass2": "fallback_allowed",
            },
        )
        self.assertEqual(benchmark._timing_gpu_mode(case, "pass1", "manifest"), "required")
        self.assertEqual(benchmark._timing_gpu_mode(case, "pass2", "manifest"), "auto")
        self.assertEqual(benchmark._timing_gpu_mode(case, "pass2", "required"), "required")

        planned = next(
            item
            for item in oracle.load_manifest(verify_hashes=False).cases
            if item.name == "run_000005"
        )
        self.assertEqual(
            benchmark._timing_gpu_mode(planned, "pass1", "manifest"), "required"
        )

        contract = oracle.GPUStageContract(
            event="density",
            stage="density",
            phase="pairing_regularization_density",
            species="both",
            owner="device",
            status="committed",
            generation="positive",
            coverage="trajectory",
        )
        stage_required = oracle.CaseSpec(
            name="run_000015",
            family="test",
            reference_dir=Path("/tmp/reference"),
            namelist=Path("/tmp/reference/hfbtho_NAMELIST.dat"),
            timeout_sec=1,
            gpu_expectation="stage_required",
            hashes={},
            contracts=(),
            gpu_pass_expectations={
                "pass1": "stage_required",
                "pass2": "stage_required",
            },
            gpu_stage_contracts={
                "pass1": (contract,),
                "pass2": (contract,),
            },
        )
        self.assertEqual(
            benchmark._timing_gpu_mode(stage_required, "pass1", "manifest"),
            "required",
        )
        self.assertEqual(
            benchmark.missing_release_stage_inventories(
                oracle.OracleManifest(
                    path=Path("/tmp/manifest"),
                    sha256="0" * 64,
                    schema_version=3,
                    archive_provenance={},
                    input_artifact="hfbtho_NAMELIST.dat",
                    standard_artifacts=oracle.STANDARD_ARTIFACTS,
                    cases=(stage_required,),
                )
            ),
            [],
        )

    def test_release_stage_inventory_fails_closed_until_every_pass_is_owned(self) -> None:
        manifest = oracle.load_manifest(verify_hashes=False)
        missing = benchmark.missing_release_stage_inventories(manifest)
        self.assertIn("run_000001:pass1", missing)
        self.assertNotIn("run_000005:pass2", missing)
        self.assertNotIn("run_000005:pass1", missing)

    def test_planned_cpu_release_audit_is_narrow_and_device_free(self) -> None:
        audit = {
            "passed": True,
            "expected_mode": "required",
            "gpu_expectation": "planned_cpu",
            "planned_cpu_selection_observed": True,
            "backend_selected_observed": False,
            "fallback_observed": False,
            "heavy_fallback_observed": False,
            "policy_invalid_observed": False,
            "error_observed": False,
            "device_transfer_observed": False,
            "heavy_commit_observed": False,
        }
        self.assertTrue(
            benchmark._release_pass_audit_summary_valid(audit, "planned_cpu")
        )
        for field in (
            "backend_selected_observed",
            "fallback_observed",
            "device_transfer_observed",
            "heavy_commit_observed",
        ):
            poisoned = dict(audit)
            poisoned[field] = True
            self.assertFalse(
                benchmark._release_pass_audit_summary_valid(
                    poisoned, "planned_cpu"
                ),
                field,
            )

    def test_stage_required_release_audit_checks_exact_scoped_coverage(self) -> None:
        contract = {
            "event": "density",
            "stage": "density",
            "phase": "pairing_regularization_density",
            "species": "both",
            "owner": "device",
            "status": "committed",
            "generation": "positive",
            "coverage": "trajectory",
        }
        audit = {
            "status": "valid",
            "passed": True,
            "expected_mode": "required",
            "backend_selected_observed": True,
            "fallback_observed": False,
            "heavy_fallback_observed": False,
            "policy_invalid_observed": False,
            "error_observed": False,
            "heavy_commit_observed": True,
            "required_stage_contracts": [contract],
            "stage_contract_results": [
                {
                    "contract_index": 0,
                    "contract": contract,
                    "passed": True,
                    "match_count": 2,
                    "generation_strictly_increasing": True,
                    "duplicate_commit_keys": [],
                    "unexpected_match_sequences": [],
                    "unexpected_trajectory_iterations": [],
                    "missing_trajectory_iterations": [],
                    "covered_trajectory_iterations": [1, 2],
                }
            ],
            "trajectory_iterations": [1, 2],
            "missing_required_stage_contracts": [],
            "invalid_required_stage_contracts": [],
            "open_publication_transaction_sequences": [],
        }
        self.assertTrue(
            benchmark._release_pass_audit_summary_valid(
                audit, "stage_required"
            )
        )
        incomplete = json.loads(json.dumps(audit))
        incomplete["stage_contract_results"][0][
            "covered_trajectory_iterations"
        ] = [1]
        self.assertFalse(
            benchmark._release_pass_audit_summary_valid(
                incomplete, "stage_required"
            )
        )
        no_backend = json.loads(json.dumps(audit))
        no_backend["backend_selected_observed"] = False
        self.assertFalse(
            benchmark._release_pass_audit_summary_valid(
                no_backend, "stage_required"
            )
        )

    def test_planned_cpu_timing_record_does_not_require_cuda_banner(self) -> None:
        case = next(
            item
            for item in oracle.load_manifest(verify_hashes=False).cases
            if item.name == "run_000005"
        )
        record = benchmark._timing_gpu_pass_record(
            case, "pass1", Path("/path/that/must/not/be/read")
        )
        self.assertEqual(
            record,
            {"status": "planned_cpu", "gpu_expectation": "planned_cpu"},
        )

    def test_fallback_allowed_pass_still_requires_cuda_selection_record(self) -> None:
        case = oracle.CaseSpec(
            name="run_000012",
            family="test",
            reference_dir=Path("/tmp/reference"),
            namelist=Path("/tmp/reference/hfbtho_NAMELIST.dat"),
            timeout_sec=1,
            gpu_expectation="device_required",
            hashes={},
            contracts=(),
            gpu_pass_expectations={
                "pass1": "device_required",
                "pass2": "fallback_allowed",
            },
        )
        self.assertEqual(
            benchmark.expected_selected_cuda_record_count(case, 6), 12
        )

    def test_planned_cpu_pass_is_excluded_from_cuda_selection_count(self) -> None:
        case = next(
            item
            for item in oracle.load_manifest(verify_hashes=False).cases
            if item.name == "run_000005"
        )
        self.assertEqual(
            benchmark.expected_selected_cuda_record_count(case, 6), 0
        )
        with self.assertRaises(ValueError):
            benchmark.expected_selected_cuda_record_count(case, -1)

    def test_correctness_pass_evidence_cannot_alias_another_pass(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary) / "run_000005" / "gpu"
            for pass_name in ("pass1", "pass2"):
                pass_dir = run_dir / "passes" / pass_name
                pass_dir.mkdir(parents=True)
                (pass_dir / "run.log").write_text(pass_name, encoding="utf-8")
            accepted = benchmark.exact_pass_evidence_path(
                str(run_dir / "passes" / "pass1" / "run.log"),
                run_dir,
                "pass1",
                "run.log",
            )
            self.assertEqual(
                accepted, (run_dir / "passes" / "pass1" / "run.log").resolve()
            )
            with self.assertRaises(benchmark.BenchmarkError):
                benchmark.exact_pass_evidence_path(
                    str(run_dir / "passes" / "pass2" / "run.log"),
                    run_dir,
                    "pass1",
                    "run.log",
                )

    def test_release_parser_defaults_cannot_describe_a_partial_staged_claim(self) -> None:
        args = benchmark.build_parser().parse_args([])
        self.assertEqual(args.campaign_kind, "release")
        self.assertEqual(args.gpu_mode, "required")
        self.assertEqual(args.pairs, 5)
        self.assertEqual(args.short_pairs, 9)

    def test_snapshot_hash_and_read_only_contract_detects_replacement(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            snapshot = Path(temporary) / "solver.snapshot"
            snapshot.write_bytes(b"first executable")
            snapshot.chmod(0o555)
            expected = oracle.file_sha256(snapshot)
            benchmark._assert_executable_snapshot(snapshot, expected, "test")
            snapshot.chmod(0o755)
            snapshot.write_bytes(b"replacement executable")
            snapshot.chmod(0o555)
            with self.assertRaises(benchmark.BenchmarkError):
                benchmark._assert_executable_snapshot(snapshot, expected, "test")

    def test_run_pass_excludes_snapshot_verification_from_elapsed_time(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            executable = run_dir / "solver.snapshot"
            executable.write_bytes(b"solver")
            executable.chmod(0o555)
            clock = iter((10.0, 12.5))
            verifier_calls: list[str] = []

            def verify(*_args: object) -> None:
                verifier_calls.append("verified")

            @contextlib.contextmanager
            def fake_gpu_lock(mode: str):
                self.assertEqual(mode, "gpu-default")
                yield 7.25

            completed = mock.Mock(returncode=0)
            with mock.patch.object(
                benchmark, "_assert_executable_snapshot", verify
            ), mock.patch.object(
                benchmark.time, "monotonic", side_effect=lambda: next(clock)
            ), mock.patch.object(
                benchmark.subprocess, "run", return_value=completed
            ), mock.patch.object(
                benchmark.gogny_truth_set,
                "gpu_execution_lock",
                side_effect=fake_gpu_lock,
            ):
                elapsed, returncode, lock_wait = benchmark._run_pass(
                    executable,
                    "unused-under-mock",
                    run_dir,
                    {"HFBTHO_GPU_MODE": "required"},
                    "pass1",
                    10,
                )

            self.assertEqual(elapsed, 2.5)
            self.assertEqual(returncode, 0)
            self.assertEqual(lock_wait, 7.25)
            self.assertEqual(verifier_calls, ["verified", "verified"])

    def test_selected_gpu_is_parsed_from_executed_solver_banner(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "stdout.log"
            output.write_text(
                "[HFBTHO_GPU_BACKEND] build=gpu backend=cuda device=0 "
                "name=NVIDIA GeForce RTX 3060 cc=8.6 arch=sm_86 fallback=0\n",
                encoding="utf-8",
            )
            selected = benchmark.parse_selected_gpu(output)
            self.assertEqual(selected["logical_device"], 0)
            self.assertEqual(selected["model"], benchmark.DEFAULT_REQUIRED_GPU_MODEL)
            self.assertEqual(selected["compute_capability"], "8.6")
            self.assertEqual(selected["compiled_arch"], 86)

    def test_correctness_manifest_view_preserves_identity_and_narrows_inventory(self) -> None:
        manifest = oracle.load_manifest(verify_hashes=False)
        selected = (manifest.cases[7],)
        view = benchmark._correctness_manifest_view(manifest, selected)

        self.assertEqual(view.cases, selected)
        self.assertEqual(view.path, manifest.path)
        self.assertEqual(view.sha256, manifest.sha256)
        self.assertEqual(view.schema_version, manifest.schema_version)
        self.assertEqual(view.archive_provenance, manifest.archive_provenance)
        self.assertEqual(view.input_artifact, manifest.input_artifact)
        self.assertEqual(view.standard_artifacts, manifest.standard_artifacts)

        full_view = benchmark._correctness_manifest_view(manifest, manifest.cases)
        self.assertEqual(full_view, manifest)

    def test_correctness_certificate_rejects_boolean_only_synthetic_evidence(self) -> None:
        manifest = oracle.load_manifest(verify_hashes=False)
        accelerator = {
            "status": "available",
            "runtime_visible_cuda_version": "12.0",
            "gpus": [
                {
                    "index": 0,
                    "model": benchmark.DEFAULT_REQUIRED_GPU_MODEL,
                    "driver_version": "591.86",
                }
            ],
        }
        builds = {
            "cpu": {"manifest_binary_sha256": "1" * 64},
            "gpu": {"manifest_binary_sha256": "2" * 64},
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            runs = []
            comparisons = []
            for case in manifest.cases:
                comparisons.append({"case": case.name, "passed": True})
                for backend in ("cpu", "gpu"):
                    run_dir = root / case.name / backend
                    run_dir.mkdir(parents=True)
                    provenance = {
                        "manifest_sha256": manifest.sha256,
                        "input": {
                            "executed_copy_sha256": case.hashes[
                                "hfbtho_NAMELIST.dat"
                            ]
                        },
                        "binary": {
                            "executed_snapshot_sha256": builds[backend][
                                "manifest_binary_sha256"
                            ]
                        },
                        "build": {
                            "manifest_binary_sha256": builds[backend][
                                "manifest_binary_sha256"
                            ]
                        },
                        "accelerator_runtime": accelerator,
                    }
                    (run_dir / "provenance.json").write_text(
                        json.dumps(provenance), encoding="utf-8"
                    )
                    item = {
                        "case": case.name,
                        "backend": backend,
                        "run_dir": str(run_dir),
                        "passed": True,
                    }
                    if backend == "gpu":
                        audit = {
                            "passed": True,
                            "expected_mode": "required",
                            "heavy_fallback_observed": False,
                            "policy_invalid_observed": False,
                            "heavy_commit_observed": True,
                        }
                        item.update(
                            gpu_pass_expectations={
                                "pass1": "device_required",
                                "pass2": "device_required",
                            },
                            gpu_pass_ownership={
                                "pass1": {"passed": True},
                                "pass2": {"passed": True},
                            },
                            ownership_passed=True,
                            passes={
                                "pass1": {"gpu_audit": audit},
                                "pass2": {"gpu_audit": audit},
                            },
                        )
                    runs.append(item)
            tolerances = {
                "energy": oracle.DEFAULT_ENERGY_TOL,
                "standard_observables": oracle.DEFAULT_OBSERVABLE_TOL,
                "iteration_row_numeric": oracle.DEFAULT_ROW_NUMERIC_TOL,
                "projection": oracle.DEFAULT_PROJECTION_TOL,
                "density": oracle.DEFAULT_DENSITY_TOL,
                "collective_fission": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
                "pairing_regularization": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
                "lipkin_nogami": oracle.DEFAULT_EMBEDDED_ARTIFACT_TOL,
            }
            summary = {
                "schema_version": 1,
                "manifest_sha256": manifest.sha256,
                "mode": "both",
                "authoritative_cpu_gpu_oracle": True,
                "passed": True,
                "tolerances": tolerances,
                "runs": runs,
                "cpu_gpu_comparisons": comparisons,
            }
            certificate = root / "oracle_summary.json"
            certificate.write_text(json.dumps(summary), encoding="utf-8")
            result = benchmark.validate_correctness_certificate(
                certificate,
                manifest,
                builds,
                accelerator,
                benchmark.DEFAULT_REQUIRED_GPU_MODEL,
            )
            self.assertFalse(result["passed"])
            self.assertIn("correctness_concurrency_policy_invalid", result["reasons"])
            self.assertIn(
                "correctness_timed_build_not_serial:cpu", result["reasons"]
            )
            self.assertIn(
                "correctness_timed_build_not_serial:gpu", result["reasons"]
            )
            self.assertTrue(
                any(
                    reason.startswith("correctness_process_failed:")
                    or reason.startswith("correctness_audit_path_missing:")
                    or reason.startswith("correctness_archive_revalidation_failed:")
                    for reason in result["reasons"]
                ),
                result["reasons"],
            )

            summary["runs"] = runs[:-1]
            certificate.write_text(json.dumps(summary), encoding="utf-8")
            result = benchmark.validate_correctness_certificate(
                certificate,
                manifest,
                builds,
                accelerator,
                benchmark.DEFAULT_REQUIRED_GPU_MODEL,
            )
            self.assertFalse(result["passed"])
            self.assertIn("correctness_run_inventory_incomplete", result["reasons"])


if __name__ == "__main__":
    unittest.main()
