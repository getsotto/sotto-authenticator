#!/usr/bin/env python3
"""Check the relaunch runner's result bundles and failure messages without Xcode or a simulator."""

import contextlib
import importlib.util
import io
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest import mock

# Keep the runner import from writing a __pycache__ into the repository.
sys.dont_write_bytecode = True

SCRIPT = Path(__file__).resolve().parent / "check-ios-revocation-relaunch.py"
WRITER = "writesCheckpointBeforeAppRelaunch"
READER = "readsCheckpointAfterAppRelaunch"
TEST = WRITER
DEVICE = "DEVICE-ID"


def load_runner():
    spec = importlib.util.spec_from_file_location("check_ios_revocation_relaunch", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


runner = load_runner()


def marker(test, pid):
    return f"Sotto revocation relaunch {test}() pid={pid}\n"


def completed(args, returncode=0, stdout=""):
    return subprocess.CompletedProcess(args, returncode, stdout)


class FakeXcode:
    """Stands in for xcodebuild and simctl; the reader phase fails."""

    def __init__(self):
        self.bundles = []
        self.simctl = []

    def run(self, args, **kwargs):
        if args[:2] == ["xcodebuild", "build-for-testing"]:
            products = Path(args[args.index("-derivedDataPath") + 1]) / "Build/Products"
            products.mkdir(parents=True)
            (products / "AuthenticatorSpike.xctestrun").write_bytes(
                plistlib.dumps({"VaultKeyTests": {}})
            )
            return completed(args)
        if args[:2] == ["xcodebuild", "test-without-building"]:
            bundle = Path(args[args.index("-resultBundlePath") + 1])
            bundle.mkdir(parents=True)
            self.bundles.append(bundle)
            if WRITER in args[-1]:
                return completed(args, 0, f"Sotto revocation relaunch {WRITER}() pid=1\n")
            return completed(args, 1, "Test failed\n")
        if args[:2] == ["xcrun", "simctl"]:
            self.simctl.append(args[2:])
        return completed(args)


def run_main(runner, root, fake, argv):
    with mock.patch.object(runner, "REPO", root), \
         mock.patch.object(runner.subprocess, "check_output", return_value=DEVICE + "\n"), \
         mock.patch.object(runner.subprocess, "run", side_effect=fake.run), \
         mock.patch("sys.argv", argv), \
         mock.patch("builtins.print"):
        return _expect_exit(runner)


def _expect_exit(runner):
    try:
        runner.main()
    except SystemExit as exit_:
        return exit_
    raise AssertionError("runner.main() did not exit")


class RevocationRelaunchResultTests(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / "build/ios/AuthenticatorCore.xcframework").mkdir(parents=True)
        self.runner = load_runner()

    def test_failed_reader_keeps_both_result_bundles(self):
        out = self.root / "results"
        fake = FakeXcode()
        argv = ["check-ios-revocation-relaunch.py", "runtime-id", "--result-dir", str(out)]

        exit_ = run_main(self.runner, self.root, fake, argv)

        for test in (WRITER, READER):
            bundle = out / f"{test}.xcresult"
            self.assertTrue(bundle.is_dir(), f"result bundle was not kept at {bundle}")
        self.assertIsInstance(exit_.code, str)
        self.assertIn(f"{READER} failed: xcodebuild exited with status 1.", exit_.code)
        self.assertIn(["delete", DEVICE], fake.simctl)

    def test_default_run_removes_bundles_and_simulator(self):
        fake = FakeXcode()
        argv = ["check-ios-revocation-relaunch.py", "runtime-id"]

        exit_ = run_main(self.runner, self.root, fake, argv)

        self.assertIsInstance(exit_.code, str)
        self.assertIn(f"{READER} failed: xcodebuild exited with status 1.", exit_.code)
        self.assertEqual(len(fake.bundles), 2)
        for bundle in fake.bundles:
            self.assertFalse(bundle.exists(), f"temporary result bundle was kept at {bundle}")
        self.assertIn(["shutdown", DEVICE], fake.simctl)
        self.assertIn(["delete", DEVICE], fake.simctl)


class RunPhaseTests(unittest.TestCase):
    def run_phase(self, returncode, stdout):
        completed_run = subprocess.CompletedProcess([], returncode, stdout=stdout)
        printed = io.StringIO()
        with mock.patch.object(runner.subprocess, "run", return_value=completed_run), \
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
        message, _ = self.run_phase(0, marker(READER, 101))

        self.assertEqual(f"Expected {TEST} but ran {READER}.", message)


if __name__ == "__main__":
    unittest.main()
