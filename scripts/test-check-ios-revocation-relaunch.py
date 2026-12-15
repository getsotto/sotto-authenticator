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


if __name__ == "__main__":
    unittest.main()
