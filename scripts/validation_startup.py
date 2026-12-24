"""Retry a known cold-simulator startup failure once before the first test."""
from pathlib import Path
import os
import subprocess


def failed_before_tests(log):
    if "Test Case '" in log or "Test Suite '" in log:
        return False
    ax_timeout = ("Timed out waiting for AX loaded notification" in log
                  and "failed to initialize for UI testing" in log)
    # A cold simulator can kill the runner before its XCTest connection.
    # An app crash, failed test or a signal alone is not a startup failure.
    runner_lost = ("ElsepinValidationUITests-Runner (" in log
                   and "Early unexpected exit, operation never finished bootstrapping" in log
                   and "Test crashed with signal kill before establishing connection" in log)
    return ax_timeout or runner_lost


def restart():
    log = Path(".build/simulator-evidence/ui-tests.log")
    if not failed_before_tests(log.read_text(errors="replace")):
        raise SystemExit("XCTest did not report a recognized pre-test startup failure")
    log.rename(log.with_name("ui-startup-failure.log"))
    bundle = log.parent / "UI.xcresult"
    if bundle.exists():
        bundle.rename(".build/UI-startup-failure.xcresult")
    simulator = os.environ["VALIDATION_SIMULATOR"]
    print("::warning::XCTest startup failed before any test ran. Restarting the disposable simulator once.")
    try:
        subprocess.run(["xcrun", "simctl", "shutdown", simulator], timeout=90, check=True)
    except subprocess.SubprocessError as error:
        print(f"Shutdown did not complete cleanly: {error}")
    subprocess.run(["xcrun", "simctl", "bootstatus", simulator, "-b"], timeout=660, check=True)


if __name__ == "__main__":
    restart()
