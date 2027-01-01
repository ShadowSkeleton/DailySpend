#!/usr/bin/env python3
"""Run DailySpend tests on a newly created simulator, never an existing one."""

import argparse
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import time
import uuid
import os


DEBUG_ONLY_UI_TESTS = (
    "testDebugDemoDataMakesDashboardAndInsightsTestable",
    "testReplacingNeedsASafetyBackup",
    "testHomeScanFillsANewExpenseForReview",
    "testScannedReceiptFillsBothSplitModes",
    "testScanLinkOpensTheScannerForReview",
    "testQuickSplitScansRealReceipts",
    "testCashReceiptsFillTheAmountDue",
    "testByItemScansAddOnsAndQuantities",
    "testFillingInReplacesAnAmountStillBeingTyped",
    "testAScanAskedForDuringAFormStartsAfterIt",
    "testQuickSplitTakesAScanWithAnotherNumberFormat",
    "testWhatsNewOffersABackupAfterAnUpdate",
    "testWhatsNewInChinese",
)


# Two Macs can share the tests. The first one takes these: the unit tests and
# the slowest screen tests, about half of the time. The second one takes
# everything else, so a new or renamed test always runs, whatever is listed here.
FIRST_PART = (
    "DailySpendTests",
    "DailySpendUITests/DailySpendUITests/testByItemScansAddOnsAndQuantities",
    "DailySpendUITests/DailySpendUITests/testAboutRemainsReadableAtAccessibilityTextSize",
    "DailySpendUITests/DailySpendUITests/testEveryNumberFieldKeepsWhatIsTyped",
    "DailySpendUITests/DailySpendUITests/testTransactionCardOpensOnFirstTapAcrossItsEntireArea",
    "DailySpendUITests/DailySpendUITests/testTheKeyboardComesWithNewExpense",
    "DailySpendUITests/DailySpendUITests/testWhatsNewWelcomesANewInstall",
    "DailySpendUITests/DailySpendUITests/testFillingInReplacesAnAmountStillBeingTyped",
    "DailySpendUITests/DailySpendUITests/testTheAmountOnScreenIsTheAmountSaved",
)


def output(*command: str) -> str:
    return subprocess.check_output(command, text=True).strip()


def simulator_profile(runtimes: list[dict], major: int, name: str | None = None) -> tuple[dict, dict]:
    available = [
        runtime for runtime in runtimes
        if runtime.get("isAvailable")
        and runtime["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
        and int(runtime["version"].split(".")[0]) == major
    ]
    if not available:
        raise RuntimeError(f"No installed, available iOS {major} runtime; no runtime is downloaded automatically.")
    available.sort(key=lambda value: tuple(int(part) for part in value["version"].split(".")), reverse=True)
    phones = [
        (runtime, device) for runtime in available
        for device in runtime.get("supportedDeviceTypes", []) if device.get("productFamily") == "iPhone"
    ]
    if not phones:
        raise RuntimeError("Runtime has no supported iPhone device type.")
    if name:
        named = next((pair for pair in phones if pair[1]["name"] == name), None)
        if not named:
            raise RuntimeError(f"No installed iOS {major} runtime supports {name}.")
        return named
    # The newest runtime can be for one device only, as iOS 27.1 is for iPhone
    # Duo. The suite expects a regular iPhone, so the newest runtime with one wins.
    return next((pair for pair in phones if pair[1]["name"] == "iPhone 17e"), phones[0])


def left_out(configuration: str, device: str) -> list[str]:
    """Tests that can't check anything in this configuration or on this device."""
    tests = []
    if configuration == "Release":
        # These tests exclusively exercise #if DEBUG launch arguments: the
        # demo data and the synthetic receipt used in place of the camera.
        tests += [f"DailySpendUITests/DailySpendUITests/{test}" for test in DEBUG_ONLY_UI_TESTS]
    if device != "iPhone Duo":
        # Each of them starts the app, finds no iPhone Duo, and skips itself.
        # On a hosted Mac that took minutes of the job's limit.
        tests.append("DailySpendUITests/DuoUITests")
    return tests


def chosen_tests(configuration: str, device: str, part: str) -> list[str]:
    """What xcodebuild is told to run. The two parts together are always all."""
    without = left_out(configuration, device)
    if part == "1":
        return [f"-only-testing:{test}" for test in FIRST_PART if test not in without]
    if part == "2":
        without += [test for test in FIRST_PART if test not in without]
    return [f"-skip-testing:{test}" for test in without]


def slowest_tests(result_bundle: Path, count: int = 8) -> list[str]:
    """Names and seconds, to keep the two parts even. Never fails a run."""
    try:
        nodes = json.loads(output("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(result_bundle)))["testNodes"]
        found = []
        while nodes:
            node = nodes.pop()
            nodes += node.get("children") or []
            if node.get("nodeType") == "Test Case":
                found.append((float(node.get("durationInSeconds") or 0), node.get("name")))
        return [f"{seconds:.0f} s {name}" for seconds, name in sorted(found, reverse=True)[:count]]
    except (KeyError, TypeError, ValueError, OSError, subprocess.CalledProcessError):
        return []


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--configuration", choices=["Debug", "Release"], required=True)
    parser.add_argument("--xcode-version", required=True, help="Expected exact Xcode version, e.g. 26.6")
    parser.add_argument("--ios-major", required=True, type=int)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--part", choices=["all", "1", "2"], default="all", help="Half of the tests, for two Macs side by side; all by default")
    parser.add_argument("--device", help='An iPhone by its exact name, e.g. "iPhone Duo"; a regular one by default')
    arguments = parser.parse_args()
    root = Path(__file__).resolve().parents[2]

    # Defense in depth against consuming private-repository hosted minutes.
    if os.environ.get("GITHUB_ACTIONS") == "true":
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        if event.get("repository", {}).get("private") is not False:
            raise RuntimeError("Hosted CI is allowed only for a verified public repository.")

    version = output("xcodebuild", "-version")
    if version.splitlines()[0] != f"Xcode {arguments.xcode_version}":
        raise RuntimeError(f"Expected Xcode {arguments.xcode_version}; got {version.splitlines()[0]}.")
    runtime, device = simulator_profile(json.loads(output("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"], arguments.ios_major, arguments.device)
    destination = arguments.output_dir.resolve() / f"{arguments.configuration}-{uuid.uuid4().hex}"
    destination.mkdir(parents=True, exist_ok=False)
    result_bundle = destination / "Tests.xcresult"
    print(f"{version}\nRuntime: {runtime['name']} ({runtime['version']}, {runtime['buildversion']})\nDevice: {device['name']}", flush=True)
    print(f"Local result bundle: {result_bundle}", flush=True)

    # The only device ever deleted is the UUID returned by this create call.
    simulator = output("xcrun", "simctl", "create", f"DailySpend-CI-{uuid.uuid4().hex}", device["identifier"], runtime["identifier"])
    if not re.fullmatch(r"[0-9A-Fa-f-]{36}", simulator):
        raise RuntimeError("Unexpected simulator identifier; refusing simulator operations.")
    cleanup_ok = True
    status = 1
    try:
        # The simulator starts while the app is built, instead of before it.
        started = time.monotonic()
        subprocess.run(["xcrun", "simctl", "boot", simulator], check=True)
        derived_data = destination / "DerivedData"
        build = [
            "xcodebuild", "build-for-testing", "-quiet",
            "-project", str(root / "DailySpend.xcodeproj"), "-scheme", "DailySpend",
            "-configuration", arguments.configuration,
            "-destination", "generic/platform=iOS Simulator",
            "-derivedDataPath", str(derived_data),
            "-disableAutomaticPackageResolution", "-skipPackageUpdates",
            "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "DEVELOPMENT_TEAM=",
            "ENABLE_TESTABILITY=YES",
            # Only for the processor the simulator runs on, and no index, which
            # only Xcode's editor uses. Neither changes the code under test.
            f"ARCHS={platform.machine()}", "COMPILER_INDEX_STORE_ENABLE=NO",
        ]
        status = subprocess.run(build, cwd=root).returncode
        print(f"Built in {time.monotonic() - started:.0f} s (exit {status})", flush=True)
        if status == 0:
            subprocess.run(["xcrun", "simctl", "bootstatus", simulator, "-b"], check=True, stdout=subprocess.DEVNULL)
            plans = list((derived_data / "Build/Products").glob("*.xctestrun"))
            if len(plans) != 1:
                raise RuntimeError(f"Expected one test plan, found {len(plans)}.")
            started = time.monotonic()
            command = [
                "xcodebuild", "test-without-building", "-quiet",
                "-xctestrun", str(plans[0]),
                "-destination", f"platform=iOS Simulator,id={simulator}",
                "-resultBundlePath", str(result_bundle),
                "-parallel-testing-enabled", "NO",
            ]
            command += chosen_tests(arguments.configuration, device["name"], arguments.part)
            status = subprocess.run(command, cwd=root).returncode
            print(f"Tested in {time.monotonic() - started:.0f} s (exit {status})", flush=True)
        if result_bundle.exists():
            summary = json.loads(output("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(result_bundle)))
            safe_summary = {
                key: summary.get(key) for key in
                ("totalTestCount", "passedTests", "failedTests", "skippedTests")
            }
            (destination / "summary.json").write_text(json.dumps(safe_summary, indent=2) + "\n")
            print(f"Test counts: {json.dumps(safe_summary)}", flush=True)
            slowest = slowest_tests(result_bundle)
            print(f"Slowest: {'; '.join(slowest)}", flush=True)
            # Tests use synthetic data only, so a failure's message can be public.
            for failure in (summary.get("testFailures") or [])[:20]:
                message = " ".join(str(failure.get("failureText")).split())[:300]
                print(f"Failed: {failure.get('testName')}: {message}", flush=True)
            # Successful command with zero/missing tests must never give green CI.
            if status == 0 and (not safe_summary["totalTestCount"] or safe_summary["failedTests"] != 0):
                status = 1
            summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
            if summary_path:
                with open(summary_path, "a") as stream:
                    part = "" if arguments.part == "all" else f", part {arguments.part} of 2"
                    stream.write(f"### {arguments.configuration} simulator tests{part}\n\n")
                    stream.write(f"{version.replace(chr(10), '; ')}; iOS {runtime['version']}; {device['name']}\n\n")
                    stream.write(f"Counts: `{json.dumps(safe_summary)}`\n\n")
                    if arguments.configuration == "Release":
                        stream.write("Debug-only demo-data and synthetic-receipt tests excluded; they run in the Debug job.\n\n")
                    if device["name"] != "iPhone Duo":
                        stream.write("Tests for an open, closed, or standing iPhone Duo excluded; they need that simulator and run locally.\n\n")
                    stream.write("Synthetic data only. Signed device, historical migration, and release gates remain separate.\n")
        elif status == 0:
            status = 1
    finally:
        subprocess.run(["xcrun", "simctl", "shutdown", simulator], capture_output=True)
        cleanup_ok = subprocess.run(["xcrun", "simctl", "delete", simulator], capture_output=True).returncode == 0
        if not cleanup_ok:
            print(f"Could not delete disposable simulator {simulator}; delete this UUID manually.", file=sys.stderr)
    return status if status else (0 if cleanup_ok else 1)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, subprocess.CalledProcessError, OSError, ValueError) as error:
        print(f"CI test runner failed: {error}", file=sys.stderr)
        sys.exit(1)
