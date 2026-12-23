"""Check the relaunch runner's result bundle handling without a simulator."""

import importlib.util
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
DEVICE = "DEVICE-ID"


def load_runner():
    spec = importlib.util.spec_from_file_location("check_ios_revocation_relaunch", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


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
         mock.patch("builtins.print") as printer:
        exit_ = _expect_exit(runner)
    return exit_, printer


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

        exit_, printer = run_main(self.runner, self.root, fake, argv)

        for test in (WRITER, READER):
            bundle = out / f"{test}.xcresult"
            self.assertTrue(bundle.is_dir(), f"result bundle was not kept at {bundle}")
        self.assertIsInstance(exit_.code, str)
        self.assertIn("failed: xcodebuild exited with status 1.", exit_.code)
        self.assertIn(["delete", DEVICE], fake.simctl)
        self.assertTrue(exit_.code.startswith(f"{READER} failed:"), exit_.code)
        printed = [call.args[0] for call in printer.call_args_list if call.args]
        writer_bundle = out.resolve() / f"{WRITER}.xcresult"
        reader_bundle = out.resolve() / f"{READER}.xcresult"
        self.assertIn(f"Result bundle for {WRITER}: {writer_bundle}", printed)
        self.assertIn(f"Result bundle for {READER}: {reader_bundle}", printed)

    def test_default_run_removes_bundles_and_simulator(self):
        fake = FakeXcode()
        argv = ["check-ios-revocation-relaunch.py", "runtime-id"]

        exit_, _ = run_main(self.runner, self.root, fake, argv)

        self.assertIsInstance(exit_.code, str)
        self.assertIn("failed: xcodebuild exited with status 1.", exit_.code)
        self.assertEqual(len(fake.bundles), 2)
        for bundle in fake.bundles:
            self.assertFalse(bundle.exists(), f"temporary result bundle was kept at {bundle}")
        self.assertIn(["shutdown", DEVICE], fake.simctl)
        self.assertIn(["delete", DEVICE], fake.simctl)


if __name__ == "__main__":
    unittest.main()
