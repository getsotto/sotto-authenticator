#!/usr/bin/env python3
"""Check the relaunch runner's failure messages without Xcode or a simulator."""

import contextlib
import importlib.util
import io
from pathlib import Path
import subprocess
import unittest
from unittest import mock

RUNNER = Path(__file__).with_name("check-ios-revocation-relaunch.py")
TEST = "writesCheckpointBeforeAppRelaunch"

spec = importlib.util.spec_from_file_location("check_ios_revocation_relaunch", RUNNER)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


def marker(test, pid):
    return f"Sotto revocation relaunch {test}() pid={pid}\n"


class RunPhaseTests(unittest.TestCase):
    def run_phase(self, returncode, stdout):
        completed = subprocess.CompletedProcess([], returncode, stdout=stdout)
        printed = io.StringIO()
        with mock.patch.object(runner.subprocess, "run", return_value=completed), \
                contextlib.redirect_stdout(printed):
            try:
                pid = runner.run_phase(Path("/tmp/Relaunch.xctestrun"), "platform=iOS Simulator,id=fixture", TEST)
            except SystemExit as error:
                return error.code, printed.getvalue()
        return pid, printed.getvalue()

    def test_reports_the_xcodebuild_exit_status_and_keeps_its_output(self):
        output = "xcodebuild: error\n" + marker(TEST, 101)

        message, printed = self.run_phase(65, output)

        self.assertEqual(f"{TEST} failed: xcodebuild exited with status 65.", message)
        self.assertIn(output, printed)

    def test_reports_a_missing_process_marker_after_a_successful_run(self):
        output = "Test Suite passed\n"

        message, printed = self.run_phase(0, output)

        self.assertEqual(f"{TEST} passed in xcodebuild but no app process marker was found.", message)
        self.assertIn(output, printed)

    def test_reports_multiple_distinct_process_observations(self):
        output = marker(TEST, 101) + marker(TEST, 202)

        message, printed = self.run_phase(0, output)

        self.assertEqual(
            f"{TEST} passed in xcodebuild but reported 2 distinct app process observations.", message
        )
        self.assertIn(output, printed)

    def test_counts_repeated_copies_of_one_marker_once(self):
        pid, _ = self.run_phase(0, marker(TEST, 101) * 3)

        self.assertEqual("101", pid)

    def test_returns_the_process_id_of_one_matching_marker(self):
        pid, printed = self.run_phase(0, marker(TEST, 101))

        self.assertEqual("101", pid)
        self.assertIn(f"{TEST} passed in app process 101.", printed)

    def test_keeps_the_wrong_test_diagnostic(self):
        message, _ = self.run_phase(0, marker("readsCheckpointAfterAppRelaunch", 101))

        self.assertEqual(f"Expected {TEST} but ran readsCheckpointAfterAppRelaunch.", message)


class MainTimingTests(unittest.TestCase):
    def invoke(self, restart=False, timings=True, fail_writer=False):
        argv = [str(RUNNER), "fixture-runtime"]
        if restart:
            argv.append("--restart-simulator")
        if timings:
            argv.append("--timings")
        printed = io.StringIO()
        calls = []

        def run(command, **kwargs):
            calls.append(command)
            if "test-without-building" in command:
                test = command[-1].split("/")[-1][:-2]
                writer = test == TEST
                return subprocess.CompletedProcess(
                    command, 65 if writer and fail_writer else 0,
                    stdout=marker(test, 101 if writer else 202),
                )
            return subprocess.CompletedProcess(command, 0)

        error = None
        with mock.patch("sys.argv", argv), \
                mock.patch.object(Path, "is_dir", return_value=True), \
                mock.patch.object(runner, "TemporaryDirectory") as temporary, \
                mock.patch.object(runner, "configure_test_run", return_value=Path("/fixture/run.xctestrun")), \
                mock.patch.object(runner.subprocess, "check_output", return_value="fixture-device\n"), \
                mock.patch.object(runner.subprocess, "run", side_effect=run), \
                mock.patch.object(runner, "monotonic", side_effect=range(20)) as clock, \
                contextlib.redirect_stdout(printed):
            temporary.return_value.__enter__.return_value = "/fixture/work"
            try:
                runner.main()
            except SystemExit as caught:
                error = caught.code
            clock_calls = clock.call_count
        self.assertEqual(
            [
                ["xcrun", "simctl", "shutdown", "fixture-device"],
                ["xcrun", "simctl", "delete", "fixture-device"],
            ], calls[-2:],
        )
        return printed.getvalue(), error, calls, clock_calls

    def timing_lines(self, output):
        return [line for line in output.splitlines() if line.endswith(" seconds")]

    def test_timings_in_execution_order_in_both_restart_modes(self):
        for restart in (False, True):
            with self.subTest(restart=restart):
                output, error, calls, clock_calls = self.invoke(restart=restart)
                phases = ["build"]
                if restart:
                    phases.append("initial boot wait")
                phases.append("checkpoint writer")
                if restart:
                    phases.append("simulator restart")
                phases.append("checkpoint reader")
                self.assertIsNone(error)
                self.assertEqual(
                    [f"{phase}: passed 1.000 seconds" for phase in phases],
                    self.timing_lines(output),
                )
                self.assertEqual(2 * len(phases), clock_calls)
                self.assertEqual(
                    2 if restart else 0,
                    sum("bootstatus" in command for command in calls),
                )
                plain, plain_error, plain_calls, plain_clock_calls = self.invoke(
                    restart=restart, timings=False,
                )
                self.assertIsNone(plain_error)
                self.assertEqual(calls, plain_calls)
                self.assertEqual(0, plain_clock_calls)
                self.assertEqual(
                    plain,
                    "".join(line + "\n" for line in output.splitlines()
                            if not line.endswith(" seconds")),
                )

    def test_failed_writer_reports_elapsed_time_without_reader_and_cleans_up(self):
        for restart in (False, True):
            with self.subTest(restart=restart):
                output, error, calls, clock_calls = self.invoke(
                    restart=restart, fail_writer=True,
                )
                expected = ["build: passed 1.000 seconds"]
                if restart:
                    expected.append("initial boot wait: passed 1.000 seconds")
                expected.append("checkpoint writer: failed 1.000 seconds")
                self.assertEqual(expected, self.timing_lines(output))
                self.assertEqual(2 * len(expected), clock_calls)
                self.assertEqual(f"{TEST} failed: xcodebuild exited with status 65.", error)
                self.assertIn(marker(TEST, 101), output)
                launches = [command for command in calls if "test-without-building" in command]
                self.assertEqual(1, len(launches))
                plain, plain_error, plain_calls, plain_clock_calls = self.invoke(
                    restart=restart, timings=False, fail_writer=True,
                )
                self.assertEqual(error, plain_error)
                self.assertEqual(calls, plain_calls)
                self.assertEqual(0, plain_clock_calls)
                self.assertEqual(
                    plain,
                    "".join(line + "\n" for line in output.splitlines()
                            if not line.endswith(" seconds")),
                )


if __name__ == "__main__":
    unittest.main()
