"""Retry one known cold-simulator startup failure only before the first test."""
from pathlib import Path
import os
import subprocess


def failed_before_tests(log):
    return ("Timed out waiting for AX loaded notification" in log
            and "failed to initialize for UI testing" in log
            and "Test Case '" not in log and "Test Suite '" not in log)


def restart():
    log = Path(".build/simulator-evidence/ui-tests.log")
    if not failed_before_tests(log.read_text(errors="replace")):
        raise SystemExit("UI failure is not a pre-test accessibility startup timeout")
    log.rename(log.with_name("ui-startup-failure.log"))
    bundle = log.parent / "UI.xcresult"
    if bundle.exists():
        bundle.rename(".build/UI-startup-failure.xcresult")
    simulator = os.environ["VALIDATION_SIMULATOR"]
    print("::warning::XCTest timed out opening accessibility before any test ran. Restarting the disposable simulator once.")
    try:
        subprocess.run(["xcrun", "simctl", "shutdown", simulator], timeout=90, check=True)
    except subprocess.SubprocessError as error:
        print(f"Shutdown did not complete cleanly: {error}")
    subprocess.run(["xcrun", "simctl", "bootstatus", simulator, "-b"], timeout=660, check=True)


if __name__ == "__main__":
    restart()
