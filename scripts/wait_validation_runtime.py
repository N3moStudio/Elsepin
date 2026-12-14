"""Wait for stable iOS runtime image registrations without modifying the host."""
import argparse
import json
import os
from pathlib import PurePosixPath
import re
import subprocess
import sys
import time

PLATFORM = "com.apple.platform.iphonesimulator"
DEADLINE_SECONDS = 120
COMMAND_SECONDS = 20
POLL_SECONDS = 2
MAX_INVENTORY_BYTES = 1024 * 1024
VERSION = re.compile(r"[0-9]{1,3}(?:\.[0-9]{1,3}){1,3}")
RUNTIME = re.compile(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-([0-9]{1,3}(?:-[0-9]{1,3}){1,3})")


def emit(status, counts=None):
    record = {"status": status}
    if counts is not None:
        record.update(counts)
    print("SIMULATOR_RUNTIME " + json.dumps(record, sort_keys=True), flush=True)


def requested_version(runtime):
    if runtime is None:
        return None
    match = RUNTIME.fullmatch(runtime)
    if match is None:
        raise ValueError("invalid_runtime")
    return match[1].replace("-", ".")


def inspect_inventory(raw, requested=None, accessible=os.path.isdir):
    """Return only fixed counts; never expose image paths, IDs, or tool output.

    Ready plus an accessible absolute mountPath is the observable contract here.
    Do not require ismount: CoreSimulator can return a path below a cryptex mount.
    This does not prove the image cannot be unmounted later by the host service.
    """
    if not isinstance(raw, bytes) or len(raw) > MAX_INVENTORY_BYTES:
        raise ValueError("invalid_inventory")
    data = json.loads(raw)
    if not isinstance(data, dict) or not data:
        raise ValueError("invalid_inventory")
    counts = {"ios_images": 0, "transitioning": 0, "unusable": 0,
              "ready": 0, "accessible_ready": 0, "matching_ready": 0}
    for item in data.values():
        if not isinstance(item, dict) or not isinstance(item.get("platformIdentifier"), str):
            raise ValueError("invalid_inventory")
        if item["platformIdentifier"] != PLATFORM:
            continue
        state, version = item.get("state"), item.get("version")
        if (not isinstance(state, str) or not state or len(state) > 80
                or not isinstance(version, str) or VERSION.fullmatch(version) is None):
            raise ValueError("invalid_inventory")
        counts["ios_images"] += 1
        if state == "Unusable":
            counts["unusable"] += 1
        elif state != "Ready":
            counts["transitioning"] += 1
        else:
            counts["ready"] += 1
            path = item.get("mountPath")
            if (isinstance(path, str) and "\x00" not in path
                    and PurePosixPath(path).is_absolute() and accessible(path)):
                counts["accessible_ready"] += 1
                if requested is None or version == requested:
                    counts["matching_ready"] += 1
    return counts


def wait_for_runtime(runtime=None, *, runner=subprocess.run, clock=time.monotonic,
                     sleep=time.sleep, accessible=os.path.isdir):
    try:
        requested = requested_version(runtime)
    except ValueError:
        emit("invalid_runtime")
        return 1
    deadline = clock() + DEADLINE_SECONDS
    previous = None
    while True:
        remaining = deadline - clock()
        if remaining <= 0:
            emit("deadline_exceeded", previous)
            return 1
        try:
            result = runner(["xcrun", "simctl", "runtime", "list", "-j"],
                            capture_output=True, check=False,
                            timeout=min(COMMAND_SECONDS, remaining))
        except subprocess.TimeoutExpired:
            emit("command_timed_out")
            # subprocess.run kills and waits for its timed-out child. A slow
            # read-only inventory may retry, within the same overall deadline.
            remaining = deadline - clock()
            if remaining > 0:
                sleep(min(POLL_SECONDS, remaining))
            continue
        except OSError:
            emit("command_unavailable")
            return 1
        if result.returncode != 0:
            emit("command_failed")
            return 1
        try:
            counts = inspect_inventory(result.stdout, requested, accessible)
        except (ValueError, TypeError, UnicodeError, OSError):
            emit("invalid_inventory")
            return 1
        if clock() >= deadline:
            emit("deadline_exceeded", counts)
            return 1
        if counts["matching_ready"] > 0 and counts["transitioning"] == 0:
            emit("ready", counts)
            return 0
        if counts != previous:
            emit("waiting", counts)
            previous = counts
        sleep(min(POLL_SECONDS, max(0, deadline - clock())))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", help="Selected CoreSimulator iOS runtime identifier")
    args = parser.parse_args(argv)
    return wait_for_runtime(args.runtime)


if __name__ == "__main__":
    sys.exit(main())
