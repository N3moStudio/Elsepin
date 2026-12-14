"""Bound setup and allow one owned-device restart after a timeout or shutdown."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import time
import uuid

APP = Path(".build/simulator-validation/Build/Products/Release-iphonesimulator/ElsepinValidation.app")
BUNDLE = "com.n3mostudio.elsepin.validation"
INITIAL_TIMEOUTS = {"install": 120, "privacy": 20}
RECOVERY_TIMEOUTS = {"install": 180, "privacy": 30}
INVENTORY_SECONDS = 60
INVENTORY_COMMAND_SECONDS = 20
INVENTORY_POLL_SECONDS = 2
DISPOSABLE_NAME = "Elsepin disposable validation"


class SetupFailure(Exception):
    def __init__(self, phase, status, exit_code=None):
        self.phase, self.status, self.exit_code = phase, status, exit_code


def emit(phase, status, attempt, elapsed=None, exit_code=None):
    record = {"phase": phase, "status": status, "attempt": attempt}
    if elapsed is not None:
        record["elapsed_seconds"] = round(elapsed, 3)
    if type(exit_code) is int:
        record["exit_code"] = exit_code
    print("SIMULATOR_SETUP " + json.dumps(record, sort_keys=True), flush=True)


def execute(phase, arguments, timeout, attempt):
    started = time.monotonic()
    emit(phase, "started", attempt)
    try:
        result = subprocess.run(["xcrun", "simctl", *arguments], capture_output=True,
                                timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        emit(phase, "timed_out", attempt, time.monotonic() - started)
        raise SetupFailure(phase, "timed_out") from None
    except OSError:
        emit(phase, "launch_failed", attempt, time.monotonic() - started)
        raise SetupFailure(phase, "launch_failed") from None
    if result.returncode:
        status = classify_failure(result.stderr)
        emit(phase, status, attempt, time.monotonic() - started, result.returncode)
        raise SetupFailure(phase, status, result.returncode)
    emit(phase, "completed", attempt, time.monotonic() - started)
    return result.stdout


def classify_failure(stderr):
    # Never publish arbitrary simctl output (it can contain paths or app data).
    # Exit 149 alone is ambiguous. Require the exact CoreSimulator state error.
    if isinstance(stderr, bytes) and len(stderr) <= 65536:
        lines = stderr.decode("utf-8", errors="replace").splitlines()
        domain = "An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):"
        if (domain in lines
                and "Unable to lookup in current state: Shutdown" in lines):
            return "device_shutdown"
        domains = {"com.apple.CoreSimulator.SimError": "core_simulator",
                   "MIInstallerErrorDomain": "installer",
                   "IXUserPresentableErrorDomain": "install_presentation",
                   "NSPOSIXErrorDomain": "posix"}
        for line in lines:
            match = re.fullmatch(r"An error was encountered processing the command \(domain=([A-Za-z.]+), code=([0-9]{1,5})\):", line)
            if match and match[1] in domains:
                return domains[match[1]] + "_error_" + str(int(match[2]))
    return "command_failed"


def retryable(phase, status):
    return phase in {"install", "privacy"} and status in {"timed_out", "device_shutdown"}


def checked_uuid(value):
    if not isinstance(value, str):
        raise SetupFailure("preflight", "invalid_destination")
    try:
        canonical = str(uuid.UUID(value))
    except ValueError:
        raise SetupFailure("preflight", "invalid_destination") from None
    if value.lower() != canonical:
        raise SetupFailure("preflight", "invalid_destination")
    return canonical.upper()


def destination():
    device = checked_uuid(os.environ.get("VALIDATION_SIMULATOR"))
    device_type = os.environ.get("VALIDATION_SIMULATOR_DEVICE_TYPE", "")
    runtime = os.environ.get("VALIDATION_SIMULATOR_RUNTIME", "")
    if (not re.fullmatch(r"com\.apple\.CoreSimulator\.SimDeviceType\.[A-Za-z0-9.-]+", device_type)
            or not re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+", runtime)):
        raise SetupFailure("preflight", "invalid_destination")
    return device, device_type, runtime


def validate_app():
    try:
        with (APP / "Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        if not isinstance(info, dict) or info.get("CFBundleIdentifier") != BUNDLE:
            raise ValueError()
    except (OSError, ValueError, plistlib.InvalidFileException):
        raise SetupFailure("preflight", "invalid_app_bundle") from None


def write_result(path, attempt, phase, status, exit_code=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    record = {"version": 1, "attempt": attempt, "phase": phase, "status": status}
    if type(exit_code) is int:
        record["exit_code"] = exit_code
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(record), encoding="utf-8")
    temporary.replace(path)


def read_result(path):
    try:
        if path.stat().st_size > 4096:
            return None
        result = json.loads(path.read_text(encoding="utf-8"))
        return result if isinstance(result, dict) else None
    except (OSError, ValueError):
        return None


def set_retryable(value):
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as stream:
            stream.write("retryable=" + ("true" if value else "false") + "\n")


def install_and_grant(device, attempt):
    limits = INITIAL_TIMEOUTS if attempt == 1 else RECOVERY_TIMEOUTS
    execute("install", ["install", device, str(APP)], limits["install"], attempt)
    execute("privacy", ["privacy", device, "grant", "location-always", BUNDLE],
            limits["privacy"], attempt)


def verify_owned_destination(device, runtime, attempt):
    deadline = time.monotonic() + INVENTORY_SECONDS
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise SetupFailure("inventory", "deadline_exceeded")
        try:
            raw = execute("inventory", ["list", "devices", "--json"],
                          min(INVENTORY_COMMAND_SECONDS, remaining), attempt)
        except SetupFailure as failure:
            if failure.phase != "inventory" or failure.status != "timed_out":
                raise
            # Only the read-only query retries. execute uses subprocess.run,
            # which kills and waits for its timed-out child before returning.
            remaining = deadline - time.monotonic()
            if remaining > 0:
                time.sleep(min(INVENTORY_POLL_SECONDS, remaining))
            continue
        if time.monotonic() >= deadline:
            raise SetupFailure("inventory", "deadline_exceeded")
        break
    try:
        if len(raw) > 1024 * 1024:
            raise ValueError()
        devices = json.loads(raw)["devices"][runtime]
        matching = [item for item in devices
                    if isinstance(item, dict) and str(item.get("udid", "")).upper() == device]
        if len(matching) != 1 or matching[0].get("name") != DISPOSABLE_NAME:
            raise ValueError()
        state = matching[0].get("state")
        if state not in {"Booted", "Shutdown"}:
            raise ValueError()
        if time.monotonic() >= deadline:
            raise SetupFailure("inventory", "deadline_exceeded")
        return state
    except (ValueError, KeyError, TypeError):
        raise SetupFailure("inventory", "unverified_disposable_device") from None


def cleanup_restarted_device(device):
    # Eligible only after ownership verification and an attempted recovery boot.
    try:
        execute("cleanup_shutdown", ["shutdown", device], 20, 2)
    except SetupFailure:
        pass  # Primary failure has already been recorded and remains failure.


def run_setup(mode, result_path):
    attempt = 1 if mode == "install" else 2
    recovery_device = None
    if mode == "recover":
        previous = read_result(result_path)
        if (not previous or previous.get("version") != 1
                or type(previous.get("attempt")) is not int or previous["attempt"] != 1
                or not retryable(previous.get("phase"), previous.get("status"))):
            emit("recovery", "retry_not_permitted", 2)
            return 1
    try:
        write_result(result_path, attempt, "preflight", "started")
        set_retryable(False)
        device, _, runtime = destination()
        validate_app()
        if mode == "recover":
            state = verify_owned_destination(device, runtime, attempt)
            if state == "Booted":
                execute("shutdown_original", ["shutdown", device], 30, attempt)
            else:
                emit("shutdown_original", "already_shutdown", attempt)
            # Reuse the verified, already-initialized disposable device. Do not
            # start a second device's first boot while the host is under pressure.
            recovery_device = device
            execute("boot", ["boot", device], 60, attempt)
            execute("bootstatus", ["bootstatus", device, "-b"], 270, attempt)
        install_and_grant(device, attempt)
        write_result(result_path, attempt, "ready", "ready")
        emit("ready", "ready", attempt)
        return 0
    except SetupFailure as failure:
        emit(failure.phase, failure.status, attempt, exit_code=failure.exit_code)
        write_result(result_path, attempt, failure.phase, failure.status, failure.exit_code)
        set_retryable(attempt == 1 and retryable(failure.phase, failure.status))
        if recovery_device:
            cleanup_restarted_device(recovery_device)
        return 1
    except (OSError, KeyError):
        write_result(result_path, attempt, "setup", "setup_io_error")
        emit("setup", "setup_io_error", attempt)
        if recovery_device:
            cleanup_restarted_device(recovery_device)
        return 1


def verify(result_path):
    result = read_result(result_path)
    ready = (result is not None and result.get("version") == 1
             and type(result.get("attempt")) is int and result["attempt"] in {1, 2}
             and result.get("status") == "ready" and result.get("phase") == "ready")
    emit("verification", "ready" if ready else "not_ready", 0)
    return 0 if ready else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("install", "recover", "verify"))
    parser.add_argument("--result", type=Path, required=True)
    args = parser.parse_args()
    return verify(args.result) if args.mode == "verify" else run_setup(args.mode, args.result)


if __name__ == "__main__":
    sys.exit(main())
