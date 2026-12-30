"""Verify checkpoint readback in a second app process on a disposable simulator."""

import argparse
from contextlib import contextmanager
from time import monotonic
from pathlib import Path
import plistlib
import re
import subprocess
from tempfile import TemporaryDirectory
from uuid import uuid4

REPO = Path(__file__).resolve().parents[1]
PROCESS_MARKER = re.compile(r"Sotto revocation relaunch (\w+)\(\) pid=(\d+)")


def configure_test_run(products):
    test_runs = list(products.glob("*.xctestrun"))
    if len(test_runs) != 1:
        raise SystemExit("Expected one simulator test run from build-for-testing.")
    test_run = test_runs[0]
    configuration = plistlib.loads(test_run.read_bytes())
    target = configuration.get("VaultKeyTests")
    if target is None:
        raise SystemExit("Expected the VaultKeyTests target from the AuthenticatorSpike scheme.")

    # Both launches need the same Keychain item without enabling the tests in a normal suite run.
    target.setdefault("EnvironmentVariables", {})["SOTTO_REVOCATION_RELAUNCH_RUN"] = str(uuid4())
    relaunch_run = test_run.with_name("RevocationRelaunch.xctestrun")
    relaunch_run.write_bytes(plistlib.dumps(configuration))
    return relaunch_run


def run_phase(test_run, destination, test):
    result = subprocess.run(
        [
            "xcodebuild", "test-without-building", "-xctestrun", str(test_run),
            "-destination", destination, "-parallel-testing-enabled", "NO",
            "-resultBundlePath", str(test_run.parent / f"{test}.xcresult"),
            f"-only-testing:VaultKeyTests/RecoverySenderSecurityTests/{test}()",
        ],
        cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    observations = set(PROCESS_MARKER.findall(result.stdout))
    if result.returncode:
        print(result.stdout)
        raise SystemExit(f"{test} failed: xcodebuild exited with status {result.returncode}.")
    if not observations:
        print(result.stdout)
        raise SystemExit(f"{test} passed in xcodebuild but no app process marker was found.")
    if len(observations) > 1:
        print(result.stdout)
        raise SystemExit(
            f"{test} passed in xcodebuild but reported {len(observations)} distinct app process observations."
        )
    observed_test, pid = observations.pop()
    if observed_test != test:
        raise SystemExit(f"Expected {test} but ran {observed_test}.")
    print(f"{test} passed in app process {pid}.", flush=True)
    return pid


@contextmanager
def phase_timing(enabled, name):
    if not enabled:
        yield
        return
    start = monotonic()
    outcome = "failed"
    try:
        yield
        outcome = "passed"
    finally:
        elapsed = monotonic() - start
        print(f"{name}: {outcome} {elapsed:.3f} seconds", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", help="iOS runtime identifier from xcrun simctl list runtimes")
    parser.add_argument(
        "--restart-simulator", action="store_true",
        help="shut down the simulator and wait for it to boot before reading Keychain",
    )
    parser.add_argument(
        "--device-type", default="iPhone 17",
        help="simulator model to create, from supportedDeviceTypes in xcrun simctl list runtimes -j"
             " (default: %(default)s)",
    )
    parser.add_argument(
        "--timings", action="store_true",
        help="report elapsed seconds for each build, boot, restart and checkpoint launch phase",
    )
    args = parser.parse_args()
    if not (REPO / "build/ios/AuthenticatorCore.xcframework").is_dir():
        parser.error("Build AuthenticatorCore first with scripts/build-rust-ios.sh.")

    device = subprocess.check_output(
        ["xcrun", "simctl", "create", "Sotto Revocation Relaunch Test", args.device_type, args.runtime],
        text=True,
    ).strip()
    destination = f"platform=iOS Simulator,id={device}"
    boot = ["xcrun", "simctl", "bootstatus", device, "-b"]
    try:
        with TemporaryDirectory(prefix="sotto-revocation-relaunch-") as work:
            with phase_timing(args.timings, "build"):
                subprocess.run(
                    [
                        "xcodebuild", "build-for-testing", "-quiet",
                        "-project", "apps/ios/AuthenticatorSpike.xcodeproj", "-scheme", "AuthenticatorSpike",
                        "-destination", destination, "-derivedDataPath", work,
                        "-parallel-testing-enabled", "NO", "CODE_SIGN_IDENTITY=-",
                    ],
                    cwd=REPO, check=True,
                )
            test_run = configure_test_run(Path(work) / "Build/Products")
            if args.restart_simulator:
                # A simulator started by Xcode may shut down as soon as the writer test finishes.
                with phase_timing(args.timings, "initial boot wait"):
                    subprocess.run(boot, check=True)
            with phase_timing(args.timings, "checkpoint writer"):
                writer = run_phase(test_run, destination, "writesCheckpointBeforeAppRelaunch")
            if args.restart_simulator:
                with phase_timing(args.timings, "simulator restart"):
                    subprocess.run(["xcrun", "simctl", "shutdown", device], check=True)
                    subprocess.run(boot, check=True)
                print("The simulator restarted before checkpoint readback.", flush=True)
            with phase_timing(args.timings, "checkpoint reader"):
                reader = run_phase(test_run, destination, "readsCheckpointAfterAppRelaunch")
            if writer == reader:
                raise SystemExit("The checkpoint writer and reader ran in the same app process.")
    finally:
        subprocess.run(["xcrun", "simctl", "shutdown", device], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["xcrun", "simctl", "delete", device], check=True)


if __name__ == "__main__":
    main()
