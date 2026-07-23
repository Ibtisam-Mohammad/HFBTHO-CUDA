#!/usr/bin/env python3
"""Executable tests for the centralized GPU runtime policy and JSONL audit."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
UTILITIES = ROOT / "code" / "src" / "hfbtho_utilities.f90"


PROBE_SOURCE = """\
Program gpu_runtime_policy_probe
  Use, Intrinsic :: Iso_C_Binding, Only : C_Int
  Use HFBTHO_utilities, Only : i8, gpu_runtime_policy_snapshot, &
       gpu_runtime_policy_allows_gpu, gpu_runtime_policy_requires_gpu, &
       gpu_runtime_policy_record_backend, gpu_runtime_audit_stage_event, &
       gpu_runtime_policy_report_stage_fallback, &
       gpu_runtime_policy_report_hybrid_control, &
       gpu_transfer_audit_reset_iteration, gpu_transfer_audit_begin, &
       gpu_transfer_audit_end, &
       gpu_runtime_audit_close
  Implicit None

  Character(Len=32) :: action, raw_available, raw_selected
  Character(Len=256) :: reason
  Integer(C_Int) :: requested_mode, effective_mode
  Integer :: available_value, selected_value, audit_t0, event_index
  Logical :: valid, build_gpu, backend_known, backend_available, backend_selected
  Logical :: must_stop

  action = ''
  raw_available = ''
  raw_selected = ''
  reason = ''
  must_stop = .False.
  Call Get_Command_Argument(1, action)

  Select Case(Trim(action))
  Case('snapshot')
     Continue
  Case('backend')
     Call Get_Command_Argument(2, raw_available)
     Call Get_Command_Argument(3, raw_selected)
     Call Get_Command_Argument(4, reason)
     Read(raw_available,*) available_value
     Read(raw_selected,*) selected_value
     Call gpu_runtime_policy_record_backend(available_value /= 0, selected_value /= 0, Trim(reason))
  Case('audit')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_audit_stage_event('probe_stage', 17, 'neutron', 42_i8, &
          'density', 4096_i8, 'ok', .True., 'quote=" slash=\\ tab='//AChar(9))
  Case('trajectory-phase')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_audit_stage_event('density', 10, 'both', 201_i8, &
          'device', 0_i8, 'committed', .False., 'kickoff_owner', &
          trajectory_phase='hfb_ln_kickoff')
     Call gpu_runtime_audit_stage_event('density', 10, 'both', 202_i8, &
          'device', 0_i8, 'committed', .False., 'regular_owner', &
          trajectory_phase='hfb_ln_regular')
     Call gpu_runtime_audit_stage_event('density', 10, 'both', 203_i8, &
          'device', 0_i8, 'committed', .False., 'empty_discriminator', &
          trajectory_phase='')
  Case('fallback-phase')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_policy_report_stage_fallback('density', 10, 'both', &
          211_i8, 'cpu_density', 64_i8, .True., 'recoverable', must_stop, &
          phase_name='owner "phase" \\ tab='//AChar(9), lineage=17_i8, &
          trajectory_phase='hfb_ln_regular "quoted" \\ tab='//AChar(9))
  Case('hybrid-phase')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_policy_report_hybrid_control('constraint_scalar_solve', 10, &
          'both', 221_i8, 'cpu_control', 32_i8, 'declared_small_control', &
          trajectory_phase='hfb_ln_regular')
  Case('fallback-valid')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_policy_report_stage_fallback('density', 23, 'proton', &
          81_i8, 'cpu_density', 512_i8, .True., 'injected_failure', must_stop)
  Case('fallback-invalid-host')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_policy_report_stage_fallback('field', 29, 'both', &
          91_i8, 'no_valid_owner', 1024_i8, .False., 'lost_host_mirror', must_stop)
  Case('hybrid-control')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_runtime_policy_report_hybrid_control('constraint_scalar_solve', 31, &
          'both', 101_i8, 'cpu_control', 128_i8, 'declared_small_control')
  Case('transfer')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
     Call gpu_transfer_audit_reset_iteration(37)
     Call gpu_transfer_audit_begin(audit_t0)
     Call gpu_transfer_audit_end('probe.payload', 'H2D', 1234_i8, audit_t0)
  Case('thread-stress')
     Call gpu_runtime_policy_record_backend(.True., .True., 'backend_selected')
!$OMP PARALLEL DO NUM_THREADS(8) DEFAULT(SHARED) PRIVATE(event_index)
     Do event_index = 1, 80
        Call gpu_runtime_audit_stage_event('thread_event', event_index, '', -1_i8, &
             'device', 0_i8, 'committed', .False., '')
     End Do
!$OMP END PARALLEL DO
  Case Default
     Error Stop 'unknown probe action'
  End Select

  Call gpu_runtime_policy_snapshot(requested_mode, effective_mode, valid, build_gpu, &
       backend_known, backend_available, backend_selected, reason)
  Write(*,'(2(a,i0,1x),8(a,l1,1x),a,a)') &
       'requested=', requested_mode, 'effective=', effective_mode, &
       'valid=', valid, 'build_gpu=', build_gpu, 'allows=', gpu_runtime_policy_allows_gpu(), &
       'requires=', gpu_runtime_policy_requires_gpu(), 'backend_known=', backend_known, &
       'backend_available=', backend_available, 'backend_selected=', backend_selected, &
       'must_stop=', must_stop, 'reason=', Trim(reason)
  Call gpu_runtime_audit_close()
End Program gpu_runtime_policy_probe
"""


C_ABI_SOURCE = r"""\
#include <stdio.h>

int hfbtho_gpu_runtime_requested_mode_c(void);
int hfbtho_gpu_runtime_mode_c(void);
int hfbtho_gpu_runtime_policy_valid_c(void);
int hfbtho_gpu_runtime_build_has_gpu_c(void);
void hfbtho_gpu_runtime_audit_stage_c(
    const char *stage, int stage_length, int iteration,
    const char *species, int species_length, long long generation,
    const char *owner, int owner_length, long long nbytes,
    const char *status_name, int status_length, int fallback,
    const char *reason, int reason_length);

int main(void)
{
    hfbtho_gpu_runtime_audit_stage_c(
        "c_stage", 7, 3, "proton", 6, 11LL, "field", 5, 64LL,
        "ok", 2, 0, "linked", 6);
    (void)printf("requested=%d effective=%d valid=%d build_gpu=%d\n",
                 hfbtho_gpu_runtime_requested_mode_c(),
                 hfbtho_gpu_runtime_mode_c(),
                 hfbtho_gpu_runtime_policy_valid_c(),
                 hfbtho_gpu_runtime_build_has_gpu_c());
    return 0;
}
"""


class GpuRuntimePolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.fortran = shutil.which("gfortran")
        cls.c_compiler = shutil.which("cc")
        if cls.fortran is None:
            raise unittest.SkipTest("gfortran is unavailable")

        cls._tmp = tempfile.TemporaryDirectory()
        cls.tmp = Path(cls._tmp.name)
        cls.probes: dict[str, Path] = {}
        cls.utility_objects: dict[str, Path] = {}

        for build, extra_flags in (
            ("cpu", ("-DUSE_GPU=0",)),
            ("gpu", ("-DUSE_GPU=1",)),
        ):
            build_dir = cls.tmp / build
            build_dir.mkdir()
            probe_source = build_dir / "gpu_runtime_policy_probe.f90"
            utilities_object = build_dir / "hfbtho_utilities.o"
            probe = build_dir / "gpu_runtime_policy_probe"
            probe_source.write_text(PROBE_SOURCE, encoding="utf-8")
            subprocess.run(
                [
                    cls.fortran,
                    "-c",
                    str(UTILITIES),
                    "-O0",
                    "-cpp",
                    "-DHFBTHO_GPU_AUDIT_TEST_FAULTS",
                    *extra_flags,
                    "-ffree-line-length-none",
                    "-fopenmp",
                    f"-J{build_dir}",
                    f"-I{build_dir}",
                    "-o",
                    str(utilities_object),
                ],
                check=True,
                text=True,
                capture_output=True,
            )
            subprocess.run(
                [
                    cls.fortran,
                    str(probe_source),
                    str(utilities_object),
                    f"-I{build_dir}",
                    "-fopenmp",
                    "-o",
                    str(probe),
                ],
                check=True,
                text=True,
                capture_output=True,
            )
            cls.probes[build] = probe
            cls.utility_objects[build] = utilities_object

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def run_probe(
        self,
        build: str,
        mode: str | None,
        *arguments: str,
        audit_path: Path | None = None,
        audit_alias_path: Path | None = None,
        check: bool = True,
        environment_overrides: dict[str, str] | None = None,
    ) -> tuple[dict[str, str], subprocess.CompletedProcess[str]]:
        env = os.environ.copy()
        env.pop("HFBTHO_GPU_MODE", None)
        env.pop("HFBTHO_GPU_AUDIT_FILE", None)
        env.pop("HFBTHO_GPU_AUDIT_JSONL", None)
        env.pop("HFBTHO_GPU_TRANSFER_AUDIT", None)
        if mode is not None:
            env["HFBTHO_GPU_MODE"] = mode
        if audit_path is not None:
            env["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
        if audit_alias_path is not None:
            env["HFBTHO_GPU_AUDIT_JSONL"] = str(audit_alias_path)
        if environment_overrides is not None:
            env.update(environment_overrides)
        completed = subprocess.run(
            [str(self.probes[build]), *arguments],
            env=env,
            check=check,
            text=True,
            capture_output=True,
        )
        if completed.returncode != 0:
            return {}, completed
        summary_line = completed.stdout.strip().splitlines()[-1]
        summary = dict(field.split("=", 1) for field in summary_line.split())
        return summary, completed

    def test_gpu_build_accepts_only_exact_case_insensitive_modes(self) -> None:
        expected = {"off": "0", "auto": "1", "required": "2"}
        for token, mode in (
            ("off", "off"),
            (" OFF ", "off"),
            ("AuTo", "auto"),
            ("required", "required"),
            (" ReQuIrEd ", "required"),
        ):
            with self.subTest(token=token):
                summary, _ = self.run_probe("gpu", token, "snapshot")
                self.assertEqual(summary["requested"], expected[mode])
                self.assertEqual(summary["effective"], expected[mode])
                self.assertEqual(summary["valid"], "T")
                self.assertEqual(summary["build_gpu"], "T")
                # A mode request is not kernel authority.  Work remains clamped
                # until both a backend and a committed workload owner exist.
                self.assertEqual(summary["allows"], "F")
                self.assertEqual(summary["requires"], "T" if mode == "required" else "F")

    def test_unset_preserves_gpu_auto_default_and_cpu_build_clamps_off(self) -> None:
        gpu, _ = self.run_probe("gpu", None, "snapshot")
        self.assertEqual(
            {key: gpu[key] for key in ("requested", "effective", "valid", "allows")},
            {"requested": "1", "effective": "1", "valid": "T", "allows": "F"},
        )

        cpu, _ = self.run_probe("cpu", None, "snapshot")
        self.assertEqual(
            {key: cpu[key] for key in ("requested", "effective", "valid", "allows")},
            {"requested": "1", "effective": "0", "valid": "T", "allows": "F"},
        )
        self.assertEqual(cpu["reason"], "cpu_build_clamp")

    def test_invalid_empty_and_truncated_modes_fail_closed(self) -> None:
        for token, reason in (
            ("", "empty_mode"),
            ("gpu", "invalid_mode"),
            ("true", "invalid_mode"),
            ("automatic", "invalid_mode"),
            ("x" * 80, "truncated_mode"),
        ):
            with self.subTest(token=token):
                summary, _ = self.run_probe("gpu", token, "snapshot")
                self.assertEqual(summary["requested"], "0")
                self.assertEqual(summary["effective"], "0")
                self.assertEqual(summary["valid"], "F")
                self.assertEqual(summary["allows"], "F")
                self.assertEqual(summary["reason"], reason)

    def test_required_is_invalid_in_a_cpu_build_but_remains_requested(self) -> None:
        summary, _ = self.run_probe("cpu", "required", "snapshot")
        self.assertEqual(summary["requested"], "2")
        self.assertEqual(summary["effective"], "0")
        self.assertEqual(summary["valid"], "F")
        self.assertEqual(summary["allows"], "F")
        self.assertEqual(summary["requires"], "T")
        self.assertEqual(summary["reason"], "required_unavailable_cpu_build")

    def test_backend_result_distinguishes_auto_fallback_from_required_failure(self) -> None:
        auto, auto_completed = self.run_probe(
            "gpu", "auto", "backend", "0", "0", "no_device"
        )
        self.assertEqual(auto["effective"], "0")
        self.assertEqual(auto["valid"], "T")
        self.assertEqual(auto["allows"], "F")
        self.assertEqual(auto["backend_known"], "T")
        self.assertEqual(auto["reason"], "no_device")
        self.assertIn("[HFBTHO_GPU_POLICY]", auto_completed.stdout)
        self.assertIn("status=fallback", auto_completed.stdout)
        self.assertIn("fallback=T", auto_completed.stdout)

        required, _ = self.run_probe("gpu", "required", "backend", "0", "0", "no_device")
        self.assertEqual(required["effective"], "0")
        self.assertEqual(required["valid"], "F")
        self.assertEqual(required["requires"], "T")

        selected, _ = self.run_probe("gpu", "required", "backend", "1", "1", "selected")
        self.assertEqual(selected["effective"], "2")
        self.assertEqual(selected["valid"], "T")
        self.assertEqual(selected["backend_available"], "T")
        self.assertEqual(selected["backend_selected"], "T")

    def test_inconsistent_backend_selection_fails_closed(self) -> None:
        inconsistent, _ = self.run_probe(
            "gpu", "auto", "backend", "0", "1", "impossible_probe_result"
        )
        self.assertEqual(inconsistent["effective"], "0")
        self.assertEqual(inconsistent["valid"], "F")
        self.assertEqual(inconsistent["allows"], "F")
        self.assertEqual(
            inconsistent["reason"], "backend_selected_without_availability"
        )

        cpu_selected, _ = self.run_probe(
            "cpu", "auto", "backend", "1", "1", "unexpected_selection"
        )
        self.assertEqual(cpu_selected["effective"], "0")
        self.assertEqual(cpu_selected["valid"], "F")
        self.assertEqual(cpu_selected["allows"], "F")
        self.assertEqual(cpu_selected["reason"], "backend_selected_in_cpu_build")

    def test_stage_fallback_obeys_required_mode_and_host_validity(self) -> None:
        auto, auto_completed = self.run_probe("gpu", "auto", "fallback-valid")
        self.assertEqual(auto["must_stop"], "F")
        self.assertIn("[HFBTHO_GPU_STAGE_FALLBACK]", auto_completed.stdout)
        self.assertIn("status=fallback", auto_completed.stdout)

        required, required_completed = self.run_probe(
            "gpu", "required", "fallback-valid"
        )
        self.assertEqual(required["must_stop"], "T")
        self.assertIn("status=error", required_completed.stdout)

        lost_host, lost_host_completed = self.run_probe(
            "gpu", "auto", "fallback-invalid-host"
        )
        self.assertEqual(lost_host["must_stop"], "T")
        self.assertIn("host_state_valid=F", lost_host_completed.stdout)
        self.assertIn("status=error", lost_host_completed.stdout)

    def test_declared_hybrid_control_is_not_a_required_mode_fallback(self) -> None:
        audit_path = self.tmp / "runtime-policy-hybrid-control.jsonl"
        required, completed = self.run_probe(
            "gpu", "required", "hybrid-control", audit_path=audit_path
        )

        self.assertEqual(required["requires"], "T")
        self.assertEqual(required["must_stop"], "F")
        self.assertIn("[HFBTHO_GPU_HYBRID_CONTROL]", completed.stdout)
        self.assertIn("status=hybrid_control", completed.stdout)
        self.assertNotIn("[HFBTHO_GPU_STAGE_FALLBACK]", completed.stdout)

        records = [
            json.loads(line)
            for line in audit_path.read_text(encoding="utf-8").splitlines()
        ]
        event = records[-1]
        self.assertEqual(event["stage"], "constraint_scalar_solve")
        self.assertEqual(event["iteration"], 31)
        self.assertEqual(event["species"], "both")
        self.assertEqual(event["generation"], 101)
        self.assertEqual(event["owner"], "cpu_control")
        self.assertEqual(event["bytes"], 128)
        self.assertEqual(event["transferred_bytes"], 128)
        self.assertEqual(event["status"], "hybrid_control")
        self.assertFalse(event["fallback"])
        self.assertEqual(event["reason"], "declared_small_control")
        self.assertEqual(event["fallback_reason"], "")
        self.assertEqual(event["requested_mode"], "required")

    def test_jsonl_audit_is_single_run_structured_and_escaped(self) -> None:
        audit_path = self.tmp / "runtime-policy events.jsonl"
        self.run_probe("gpu", "required", "audit", audit_path=audit_path)
        first_lines = audit_path.read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(first_lines), 3)
        first_records = [json.loads(line) for line in first_lines]
        self.assertEqual(
            [record["event"] for record in first_records],
            ["runtime_policy", "backend_selection", "probe_stage"],
        )
        self.assertEqual([record["sequence"] for record in first_records], [1, 2, 3])
        for record in first_records:
            self.assertEqual(record["schema"], "hfbtho.gpu.audit.v1")
            self.assertEqual(record["requested_mode"], "required")
            self.assertTrue(record["build_gpu"])
            self.assertTrue(record["policy_valid"])
        self.assertEqual(first_records[-1]["reason"], 'quote=" slash=\\ tab=\t')
        self.assertEqual(first_records[-1]["stage"], "probe_stage")
        self.assertEqual(first_records[-1]["phase"], "probe_stage")
        for record in first_records:
            self.assertEqual(record["phase"], record["stage"])
        self.assertEqual(first_records[-1]["iteration"], 17)
        self.assertEqual(first_records[-1]["species"], "neutron")
        self.assertEqual(first_records[-1]["generation"], 42)
        self.assertEqual(first_records[-1]["owner"], "density")
        self.assertEqual(first_records[-1]["bytes"], 4096)
        self.assertEqual(first_records[-1]["transferred_bytes"], 4096)
        self.assertEqual(first_records[-1]["status"], "ok")
        self.assertTrue(first_records[-1]["fallback"])
        self.assertEqual(
            first_records[-1]["fallback_reason"], 'quote=" slash=\\ tab=\t'
        )
        self.assertEqual(first_records[-1]["direction"], "")
        for record in first_records:
            self.assertNotIn("trajectory_phase", record)

        fallback_path = self.tmp / "runtime-policy-fallback.jsonl"
        self.run_probe(
            "gpu", "auto", "backend", "0", "0", "no_device", audit_path=fallback_path
        )
        fallback_records = [
            json.loads(line)
            for line in fallback_path.read_text(encoding="utf-8").splitlines()
        ]
        self.assertEqual(fallback_records[-1]["status"], "fallback")
        self.assertTrue(fallback_records[-1]["fallback"])

        original = audit_path.read_bytes()
        second, completed = self.run_probe(
            "gpu", "auto", "snapshot", audit_path=audit_path
        )
        self.assertEqual(second["valid"], "T")
        self.assertIn("stage=audit_open reason=open_failed", completed.stdout)
        self.assertEqual(audit_path.read_bytes(), original)

    def test_trajectory_phase_distinguishes_duplicate_iterations_and_wrappers_forward_it(self) -> None:
        direct_path = self.tmp / "runtime-policy-trajectory-phase.jsonl"
        self.run_probe("gpu", "required", "trajectory-phase", audit_path=direct_path)
        direct = [
            json.loads(line)
            for line in direct_path.read_text(encoding="utf-8").splitlines()
            if json.loads(line)["stage"] == "density"
        ]
        self.assertEqual([record["iteration"] for record in direct], [10, 10, 10])
        self.assertEqual(
            [record.get("trajectory_phase") for record in direct],
            ["hfb_ln_kickoff", "hfb_ln_regular", None],
        )
        self.assertEqual([record["generation"] for record in direct], [201, 202, 203])

        fallback_path = self.tmp / "runtime-policy-fallback-phase.jsonl"
        self.run_probe("gpu", "auto", "fallback-phase", audit_path=fallback_path)
        fallback = [
            json.loads(line)
            for line in fallback_path.read_text(encoding="utf-8").splitlines()
        ][-1]
        self.assertEqual(fallback["iteration"], 10)
        self.assertEqual(fallback["phase"], 'owner "phase" \\ tab=\t')
        self.assertEqual(
            fallback["trajectory_phase"], 'hfb_ln_regular "quoted" \\ tab=\t'
        )
        self.assertEqual(fallback["lineage"], 17)
        self.assertTrue(fallback["fallback"])

        hybrid_path = self.tmp / "runtime-policy-hybrid-phase.jsonl"
        self.run_probe("gpu", "required", "hybrid-phase", audit_path=hybrid_path)
        hybrid = [
            json.loads(line)
            for line in hybrid_path.read_text(encoding="utf-8").splitlines()
        ][-1]
        self.assertEqual(hybrid["iteration"], 10)
        self.assertEqual(hybrid["trajectory_phase"], "hfb_ln_regular")
        self.assertEqual(hybrid["status"], "hybrid_control")
        self.assertFalse(hybrid["fallback"])

    def test_canonical_audit_file_precedes_jsonl_compatibility_alias(self) -> None:
        canonical = self.tmp / "canonical.jsonl"
        alias = self.tmp / "alias.jsonl"
        self.run_probe(
            "gpu", "auto", "snapshot", audit_path=canonical, audit_alias_path=alias
        )
        self.assertTrue(canonical.is_file())
        self.assertFalse(alias.exists())
        self.assertEqual(json.loads(canonical.read_text(encoding="utf-8"))["event"], "runtime_policy")

        alias_only = self.tmp / "alias-only.jsonl"
        self.run_probe("gpu", "auto", "snapshot", audit_alias_path=alias_only)
        self.assertTrue(alias_only.is_file())
        self.assertEqual(json.loads(alias_only.read_text(encoding="utf-8"))["event"], "runtime_policy")

        disabled_alias = self.tmp / "disabled-alias.jsonl"
        env = os.environ.copy()
        env["HFBTHO_GPU_MODE"] = "auto"
        env["HFBTHO_GPU_AUDIT_FILE"] = ""
        env["HFBTHO_GPU_AUDIT_JSONL"] = str(disabled_alias)
        subprocess.run(
            [str(self.probes["gpu"]), "snapshot"],
            env=env,
            check=True,
            text=True,
            capture_output=True,
        )
        self.assertFalse(disabled_alias.exists())

    def test_unwritable_audit_path_is_tolerated_in_auto_and_fatal_in_required(self) -> None:
        missing_parent = self.tmp / "missing" / "events.jsonl"
        summary, completed = self.run_probe(
            "gpu", "auto", "snapshot", audit_path=missing_parent
        )
        self.assertEqual(summary["valid"], "T")
        self.assertEqual(summary["effective"], "1")
        self.assertIn("[HFBTHO_GPU_POLICY_ERROR] stage=audit_open", completed.stdout)
        self.assertFalse(missing_parent.exists())

        _, required = self.run_probe(
            "gpu",
            "required",
            "snapshot",
            audit_path=missing_parent,
            check=False,
        )
        self.assertNotEqual(required.returncode, 0)
        self.assertIn("stage=audit_open reason=open_failed", required.stdout)

    def test_existing_audit_path_is_exclusive_and_required_reuse_fails(self) -> None:
        audit_path = self.tmp / "exclusive.jsonl"
        self.run_probe("gpu", "auto", "backend", "1", "1", "selected", audit_path=audit_path)
        original = audit_path.read_bytes()

        auto, completed = self.run_probe(
            "gpu", "auto", "snapshot", audit_path=audit_path
        )
        self.assertEqual(auto["valid"], "T")
        self.assertIn("stage=audit_open reason=open_failed", completed.stdout)
        self.assertEqual(audit_path.read_bytes(), original)

        _, required = self.run_probe(
            "gpu", "required", "snapshot", audit_path=audit_path, check=False
        )
        self.assertNotEqual(required.returncode, 0)
        self.assertIn("stage=audit_open reason=open_failed", required.stdout)
        self.assertEqual(audit_path.read_bytes(), original)

    def test_dev_full_is_tolerated_in_auto_and_fatal_in_required(self) -> None:
        full = Path("/dev/full")
        if not full.exists():
            self.skipTest("/dev/full is unavailable")

        auto, completed = self.run_probe(
            "gpu", "auto", "snapshot", audit_path=full
        )
        self.assertEqual(auto["valid"], "T")
        self.assertIn("stage=audit_open reason=open_failed", completed.stdout)

        _, required = self.run_probe(
            "gpu", "required", "snapshot", audit_path=full, check=False
        )
        self.assertNotEqual(required.returncode, 0)
        self.assertIn("stage=audit_open reason=open_failed", required.stdout)

    def test_write_failure_is_tolerated_in_auto_and_fatal_in_required(self) -> None:
        auto_path = self.tmp / "write-failure-auto.jsonl"
        auto, completed = self.run_probe(
            "gpu",
            "auto",
            "snapshot",
            audit_path=auto_path,
            environment_overrides={"HFBTHO_GPU_AUDIT_WRITE_FAILURE_INJECT": "1"},
        )
        self.assertEqual(auto["valid"], "T")
        self.assertIn("stage=audit_write reason=write_failed", completed.stdout)

        required_path = self.tmp / "write-failure-required.jsonl"
        _, required = self.run_probe(
            "gpu",
            "required",
            "snapshot",
            audit_path=required_path,
            check=False,
            environment_overrides={"HFBTHO_GPU_AUDIT_WRITE_FAILURE_INJECT": "1"},
        )
        self.assertNotEqual(required.returncode, 0)
        self.assertIn("stage=audit_write reason=write_failed", required.stdout)

    def test_fortran_transfer_is_structured_without_legacy_transfer_audit(self) -> None:
        audit_path = self.tmp / "structured-transfer.jsonl"
        _, completed = self.run_probe(
            "gpu", "required", "transfer", audit_path=audit_path
        )
        self.assertNotIn("[GPU_AUDIT]", completed.stdout)
        records = [
            json.loads(line)
            for line in audit_path.read_text(encoding="utf-8").splitlines()
        ]
        transfer = records[-1]
        self.assertEqual(transfer["event"], "transfer")
        self.assertEqual(transfer["stage"], "transfer")
        self.assertEqual(transfer["phase"], "probe.payload")
        self.assertEqual(transfer["iteration"], 37)
        self.assertEqual(transfer["species"], "")
        self.assertEqual(transfer["generation"], -1)
        self.assertEqual(transfer["owner"], "device")
        self.assertEqual(transfer["direction"], "H2D")
        self.assertEqual(transfer["bytes"], 1234)
        self.assertEqual(transfer["transferred_bytes"], 1234)
        self.assertEqual(transfer["fallback_reason"], "")

    def test_eight_thread_events_have_atomic_sequence_and_valid_json(self) -> None:
        audit_path = self.tmp / "thread-stress.jsonl"
        self.run_probe("gpu", "required", "thread-stress", audit_path=audit_path)
        records = [
            json.loads(line)
            for line in audit_path.read_text(encoding="utf-8").splitlines()
        ]
        self.assertEqual(len(records), 82)
        self.assertEqual([record["sequence"] for record in records], list(range(1, 83)))
        threaded = [record for record in records if record["event"] == "thread_event"]
        self.assertEqual(len(threaded), 80)
        self.assertEqual({record["iteration"] for record in threaded}, set(range(1, 81)))

    def test_c_query_abi_is_available_and_cpu_clamped_without_gpu_stubs(self) -> None:
        if self.c_compiler is None:
            self.skipTest("C compiler is unavailable")

        c_source = self.tmp / "runtime_policy_abi.c"
        c_object = self.tmp / "runtime_policy_abi.o"
        c_source.write_text(C_ABI_SOURCE, encoding="utf-8")
        subprocess.run(
            [self.c_compiler, "-std=c11", "-Werror", "-c", str(c_source), "-o", str(c_object)],
            check=True,
            text=True,
            capture_output=True,
        )

        for build, expected_build, expected_effective in (("cpu", "0", "0"), ("gpu", "1", "2")):
            with self.subTest(build=build):
                executable = self.tmp / f"runtime_policy_abi_{build}"
                subprocess.run(
                    [
                        self.fortran,
                        str(c_object),
                        str(self.utility_objects[build]),
                        "-fopenmp",
                        "-o",
                        str(executable),
                    ],
                    check=True,
                    text=True,
                    capture_output=True,
                )
                env = os.environ.copy()
                env["HFBTHO_GPU_MODE"] = "required"
                result = subprocess.run(
                    [str(executable)], env=env, check=True, text=True, capture_output=True
                )
                fields = dict(field.split("=", 1) for field in result.stdout.split())
                self.assertEqual(fields["requested"], "2")
                self.assertEqual(fields["effective"], expected_effective)
                self.assertEqual(fields["build_gpu"], expected_build)
                self.assertEqual(fields["valid"], expected_build)


if __name__ == "__main__":
    unittest.main()
