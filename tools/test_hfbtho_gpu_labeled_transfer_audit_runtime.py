#!/usr/bin/env python3
"""Executable ABI contracts for labeled C/CUDA transfer audit events."""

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
AUDIT_LOCK = ROOT / "code" / "src" / "hfbtho_audit_lock.c"


C_PROBE = r"""#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int gpu_transfer_audit_is_enabled_c(void);
int gpu_transfer_audit_event_is_enabled_c(void);
void gpu_transfer_audit_record_labeled_c(
    int direction_code, const char *label, int label_length,
    long long nbytes, double elapsed, int iteration,
    const char *species, int species_length, long long generation);
void gpu_transfer_audit_record_error_labeled_c(
    int direction_code, const char *label, int label_length,
    long long requested_bytes, int iteration,
    const char *species, int species_length, long long generation,
    const char *reason, int reason_length);
void seed_transfer_iteration_c(int iteration);
void report_terminal_transfer_audit_c(int iteration);
void emit_fortran_transfer_error_c(void);

struct worker_args {
    int worker_id;
};

static void *emit_concurrent_transfers(void *raw_args)
{
    const struct worker_args *args = (const struct worker_args *)raw_args;
    const char *label = "cuda.concurrent";
    const char *failure_label = "cuda.concurrent.failed";
    const char *failure_reason = "synthetic_failure";
    int i;

    for (i = 0; i < 200; ++i) {
        const int direction = (i % 2 == 0) ? 1 : 2;
        const long long nbytes = (direction == 1) ? 3LL : 5LL;
        gpu_transfer_audit_record_labeled_c(
            direction, label, (int)strlen(label), nbytes, 0.000001,
            -1, "both", 4, (long long)(args->worker_id + 1));
    }
    gpu_transfer_audit_record_error_labeled_c(
        2, failure_label, (int)strlen(failure_label), 97LL, -1,
        "both", 4, (long long)(args->worker_id + 1),
        failure_reason, (int)strlen(failure_reason));
    return NULL;
}

static int run_concurrent_probe(void)
{
    pthread_t threads[8];
    struct worker_args args[8];
    int i;

    seed_transfer_iteration_c(41);
    for (i = 0; i < 8; ++i) {
        args[i].worker_id = i;
        if (pthread_create(&threads[i], NULL, emit_concurrent_transfers, &args[i]) != 0)
            return 2;
    }
    for (i = 0; i < 8; ++i) {
        if (pthread_join(threads[i], NULL) != 0)
            return 3;
    }
    report_terminal_transfer_audit_c(41);
    return 0;
}

int main(void)
{
    const char *h2d_label = "cuda.seed";
    const char *d2h_label = "cuda.result";
    const char *species = "neutron";
    int legacy;
    int events;

    /* Do not preinitialize policy or JSON state: worker callbacks deliberately
       race the one-time native initialization in this mode. */
    if (getenv("HFBTHO_TEST_CONCURRENT_EVENTS") != NULL)
        return run_concurrent_probe();

    legacy = gpu_transfer_audit_is_enabled_c();
    events = gpu_transfer_audit_event_is_enabled_c();

    (void)printf("legacy=%d events=%d\n", legacy, events);
    if (events != 0) {
        gpu_transfer_audit_record_labeled_c(
            1, h2d_label, (int)strlen(h2d_label), 321LL, 0.25,
            7, species, (int)strlen(species), 12LL);
        gpu_transfer_audit_record_labeled_c(
            2, d2h_label, (int)strlen(d2h_label), 64LL, 0.50,
            8, "both", 4, 13LL);
        if (getenv("HFBTHO_TEST_SENTINEL_CONTEXT") != NULL) {
            seed_transfer_iteration_c(23);
            gpu_transfer_audit_record_labeled_c(
                2, "cuda.sentinel", 13, 9LL, 0.125,
                -1, "", 0, -1LL);
        }
        if (getenv("HFBTHO_TEST_C_ERROR_EVENT") != NULL) {
            const char *reason = "event_wait_failed";
            gpu_transfer_audit_record_error_labeled_c(
                2, "cuda.failed", 11, 999LL, 9,
                "proton", 6, 14LL, reason, (int)strlen(reason));
        }
        if (getenv("HFBTHO_TEST_FORTRAN_ERROR_EVENT") != NULL)
            emit_fortran_transfer_error_c();
    }
    if (getenv("HFBTHO_TEST_TERMINAL_REPORT") != NULL)
        report_terminal_transfer_audit_c(99);
    return 0;
}
"""


FORTRAN_SHIM = r"""Subroutine seed_transfer_iteration_c(iteration) Bind(C, Name='seed_transfer_iteration_c')
  Use, Intrinsic :: iso_c_binding, Only : C_Int
  Use HFBTHO_utilities, Only : ipr, gpu_transfer_audit_reset_iteration
  Integer(C_Int), Intent(In), Value :: iteration

  Call gpu_transfer_audit_reset_iteration(Int(iteration, ipr))
End Subroutine seed_transfer_iteration_c

Subroutine report_terminal_transfer_audit_c(iteration) Bind(C, Name='report_terminal_transfer_audit_c')
  Use, Intrinsic :: iso_c_binding, Only : C_Int
  Use HFBTHO_utilities, Only : ipr, gpu_transfer_audit_report_terminal
  Integer(C_Int), Intent(In), Value :: iteration

  Call gpu_transfer_audit_report_terminal(Int(iteration, ipr))
End Subroutine report_terminal_transfer_audit_c

Subroutine emit_fortran_transfer_error_c() Bind(C, Name='emit_fortran_transfer_error_c')
  Use HFBTHO_utilities, Only : i8, ipr, gpu_transfer_audit_begin, gpu_transfer_audit_end
  Integer(ipr) :: t_start

  Call gpu_transfer_audit_begin(t_start)
  Call gpu_transfer_audit_end('fortran.failed', 'H2D', 77_i8, t_start, &
       success=.False., failure_reason='checked_copy_failed')
End Subroutine emit_fortran_transfer_error_c
"""


class LabeledTransferAuditRuntimeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.fortran = shutil.which("gfortran")
        cls.c_compiler = shutil.which("cc")
        if cls.fortran is None or cls.c_compiler is None:
            raise unittest.SkipTest("gfortran and a C compiler are required")

        cls._tmp = tempfile.TemporaryDirectory()
        cls.tmp = Path(cls._tmp.name)
        utilities_object = cls.tmp / "hfbtho_utilities.o"
        audit_lock_object = cls.tmp / "hfbtho_audit_lock.o"
        shim_source = cls.tmp / "transfer_audit_shim.f90"
        shim_object = cls.tmp / "transfer_audit_shim.o"
        c_source = cls.tmp / "transfer_audit_probe.c"
        c_object = cls.tmp / "transfer_audit_probe.o"
        cls.probe = cls.tmp / "transfer_audit_probe"
        shim_source.write_text(FORTRAN_SHIM, encoding="utf-8")
        c_source.write_text(C_PROBE, encoding="utf-8")

        subprocess.run(
            [
                cls.fortran,
                "-c",
                str(UTILITIES),
                "-O0",
                "-cpp",
                "-DUSE_GPU=1",
                "-DHFBTHO_NATIVE_AUDIT_LOCK=1",
                "-ffree-line-length-none",
                f"-J{cls.tmp}",
                f"-I{cls.tmp}",
                "-o",
                str(utilities_object),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                cls.c_compiler,
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-c",
                str(AUDIT_LOCK),
                "-o",
                str(audit_lock_object),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                cls.fortran,
                "-c",
                str(shim_source),
                "-O0",
                "-ffree-line-length-none",
                f"-I{cls.tmp}",
                "-o",
                str(shim_object),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                cls.c_compiler,
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-c",
                str(c_source),
                "-pthread",
                "-o",
                str(c_object),
            ],
            check=True,
            text=True,
            capture_output=True,
        )
        subprocess.run(
            [
                cls.fortran,
                str(c_object),
                str(shim_object),
                str(utilities_object),
                str(audit_lock_object),
                "-pthread",
                "-o",
                str(cls.probe),
            ],
            check=True,
            text=True,
            capture_output=True,
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def run_probe(
        self,
        *,
        audit_path: Path | None = None,
        legacy: bool = False,
        sentinel_context: bool = False,
        terminal_report: bool = False,
        c_error_event: bool = False,
        fortran_error_event: bool = False,
        mode: str = "auto",
        check: bool = True,
    ) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        for name in (
            "HFBTHO_GPU_AUDIT_FILE",
            "HFBTHO_GPU_AUDIT_JSONL",
            "HFBTHO_GPU_TRANSFER_AUDIT",
            "HFBTHO_TEST_SENTINEL_CONTEXT",
            "HFBTHO_TEST_TERMINAL_REPORT",
            "HFBTHO_TEST_C_ERROR_EVENT",
            "HFBTHO_TEST_FORTRAN_ERROR_EVENT",
            "HFBTHO_TEST_CONCURRENT_EVENTS",
        ):
            env.pop(name, None)
        env["HFBTHO_GPU_MODE"] = mode
        if audit_path is not None:
            env["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
        if legacy:
            env["HFBTHO_GPU_TRANSFER_AUDIT"] = "1"
        if sentinel_context:
            env["HFBTHO_TEST_SENTINEL_CONTEXT"] = "1"
        if terminal_report:
            env["HFBTHO_TEST_TERMINAL_REPORT"] = "1"
        if c_error_event:
            env["HFBTHO_TEST_C_ERROR_EVENT"] = "1"
        if fortran_error_event:
            env["HFBTHO_TEST_FORTRAN_ERROR_EVENT"] = "1"
        return subprocess.run(
            [str(self.probe)],
            env=env,
            check=check,
            text=True,
            capture_output=True,
        )

    def run_concurrent_probe(self, audit_path: Path) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        for name in (
            "HFBTHO_GPU_AUDIT_FILE",
            "HFBTHO_GPU_AUDIT_JSONL",
            "HFBTHO_GPU_TRANSFER_AUDIT",
            "HFBTHO_TEST_CONCURRENT_EVENTS",
        ):
            env.pop(name, None)
        env["HFBTHO_GPU_MODE"] = "auto"
        env["HFBTHO_GPU_AUDIT_FILE"] = str(audit_path)
        env["HFBTHO_GPU_TRANSFER_AUDIT"] = "1"
        env["HFBTHO_TEST_CONCURRENT_EVENTS"] = "1"
        return subprocess.run(
            [str(self.probe)],
            env=env,
            check=True,
            text=True,
            capture_output=True,
        )

    @staticmethod
    def transfer_events(path: Path) -> list[dict[str, object]]:
        return [
            event
            for event in (
                json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()
            )
            if event["event"] == "transfer"
        ]

    def test_no_switch_disables_both_predicates(self) -> None:
        completed = self.run_probe()
        self.assertEqual(completed.stdout.strip(), "legacy=0 events=0")

    def test_jsonl_alone_enables_labeled_events_without_legacy_stdout(self) -> None:
        audit_path = self.tmp / "json-only.jsonl"
        completed = self.run_probe(audit_path=audit_path)
        self.assertEqual(completed.stdout.strip(), "legacy=0 events=1")
        events = self.transfer_events(audit_path)
        self.assertEqual(len(events), 2)
        self.assertEqual(events[0]["phase"], "cuda.seed")
        self.assertEqual(events[0]["iteration"], 7)
        self.assertEqual(events[0]["species"], "neutron")
        self.assertEqual(events[0]["generation"], 12)
        self.assertEqual(events[0]["owner"], "device")
        self.assertEqual(events[0]["direction"], "H2D")
        self.assertEqual(events[0]["bytes"], 321)
        self.assertEqual(events[1]["phase"], "cuda.result")
        self.assertEqual(events[1]["owner"], "host")
        self.assertEqual(events[1]["direction"], "D2H")
        self.assertEqual(events[1]["bytes"], 64)

    def test_legacy_alone_still_requests_measurement_without_jsonl(self) -> None:
        completed = self.run_probe(legacy=True)
        self.assertEqual(completed.stdout.strip(), "legacy=1 events=1")

    def test_legacy_plus_jsonl_emits_each_transfer_once(self) -> None:
        audit_path = self.tmp / "both.jsonl"
        completed = self.run_probe(audit_path=audit_path, legacy=True)
        self.assertEqual(completed.stdout.strip(), "legacy=1 events=1")
        self.assertEqual(len(self.transfer_events(audit_path)), 2)

    def test_sentinel_inherits_only_current_fortran_iteration(self) -> None:
        audit_path = self.tmp / "sentinel.jsonl"
        completed = self.run_probe(audit_path=audit_path, sentinel_context=True)
        self.assertEqual(completed.stdout.strip(), "legacy=0 events=1")
        sentinel = self.transfer_events(audit_path)[-1]
        self.assertEqual(sentinel["phase"], "cuda.sentinel")
        self.assertEqual(sentinel["iteration"], 23)
        self.assertEqual(sentinel["species"], "")
        self.assertEqual(sentinel["generation"], -1)

    def test_terminal_report_has_distinct_post_loop_marker(self) -> None:
        completed = self.run_probe(legacy=True, terminal_report=True)
        terminal = completed.stdout.splitlines()[-1]
        self.assertTrue(terminal.startswith("[GPU_AUDIT] Terminal cumulative: "))
        self.assertIn("H2D=321 bytes", terminal)
        self.assertIn("D2H=64 bytes", terminal)
        self.assertTrue(terminal.endswith("iteration=99"))

    def test_failed_transfers_are_zero_byte_errors_and_do_not_change_totals(self) -> None:
        audit_path = self.tmp / "failed-transfers.jsonl"
        completed = self.run_probe(
            audit_path=audit_path,
            legacy=True,
            terminal_report=True,
            c_error_event=True,
            fortran_error_event=True,
        )
        events = self.transfer_events(audit_path)
        self.assertEqual(len(events), 4)
        errors = [event for event in events if event["status"] == "error"]
        self.assertEqual(len(errors), 2)
        self.assertEqual(
            [(event["phase"], event["direction"], event["bytes"]) for event in errors],
            [("cuda.failed", "D2H", 0), ("fortran.failed", "H2D", 0)],
        )
        self.assertEqual(errors[0]["owner"], "host")
        self.assertEqual(errors[0]["iteration"], 9)
        self.assertEqual(errors[0]["species"], "proton")
        self.assertEqual(errors[0]["generation"], 14)
        self.assertIn("requested_bytes=999", errors[0]["reason"])
        self.assertIn("event_wait_failed", errors[0]["reason"])
        self.assertIn("requested_bytes=77", errors[1]["reason"])
        self.assertIn("checked_copy_failed", errors[1]["reason"])
        terminal = next(
            line
            for line in completed.stdout.splitlines()
            if line.startswith("[GPU_AUDIT] Terminal cumulative: ")
        )
        self.assertIn("H2D=321 bytes", terminal)
        self.assertIn("D2H=64 bytes", terminal)

    def test_required_policy_applies_before_first_audit_open(self) -> None:
        completed = self.run_probe(
            audit_path=self.tmp, mode="required", check=False
        )
        self.assertNotEqual(completed.returncode, 0)
        self.assertIn("stage=audit_open reason=open_failed", completed.stdout)

    def test_native_lock_serializes_concurrent_callbacks_without_openmp(self) -> None:
        audit_path = self.tmp / "concurrent.jsonl"
        completed = self.run_concurrent_probe(audit_path)
        events = [
            json.loads(line)
            for line in audit_path.read_text(encoding="utf-8").splitlines()
        ]
        self.assertEqual(
            [event["sequence"] for event in events],
            list(range(1, len(events) + 1)),
        )
        transfers = [event for event in events if event["event"] == "transfer"]
        observed = [event for event in transfers if event["status"] == "observed"]
        errors = [event for event in transfers if event["status"] == "error"]
        self.assertEqual(len(observed), 8 * 200)
        self.assertEqual(len(errors), 8)
        self.assertTrue(all(event["iteration"] == 41 for event in transfers))
        self.assertTrue(all(event["bytes"] == 0 for event in errors))
        self.assertTrue(
            all("requested_bytes=97" in str(event["reason"]) for event in errors)
        )
        terminal = next(
            line
            for line in completed.stdout.splitlines()
            if line.startswith("[GPU_AUDIT] Terminal cumulative: ")
        )
        self.assertIn("H2D=2400 bytes", terminal)
        self.assertIn("D2H=4000 bytes", terminal)


if __name__ == "__main__":
    unittest.main()
