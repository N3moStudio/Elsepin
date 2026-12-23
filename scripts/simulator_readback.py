"""Exercise two Elsepin teleports with a host bridge to a disposable iOS Simulator."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
import uuid

BUNDLE = "com.n3mostudio.elsepin.validation"
POINTS = ("40.7580,-73.9855", "40.6892,-74.0445")
EXPECTED = set("""
minimizeMap sessionSafety safetyNotice connection appearance activity notifications
privacy speeds shortcuts updates widgets recovery demo remoteFindMy report diagnostics
about backup details doctor tunnel pair windows cloud timeline reliability app-icon
my-widgets recently-deleted
""".split())


ROUTE_SHEETS = set("""
origin search-region recalculate leg-speed wait route-map add-stop practice continuation
import reminders trip-history pin area marker clash flag notices
""".split())


def simctl(*args, scenario=None):
    environment = os.environ.copy()
    if scenario:
        environment["SIMCTL_CHILD_ELSEPIN_TEST_SCENARIO"] = scenario
    return subprocess.check_output(["xcrun", "simctl", *args], env=environment,
                                   text=True, timeout=90).strip()


def wait_for(directory, marker, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        failures = sorted(directory.glob("failed-*"))
        if failures:
            raise RuntimeError(failures[0].name)
        if (directory / marker).is_file():
            return
        time.sleep(0.25)
    raise TimeoutError(f"Simulator did not confirm {marker}")


def launch(simulator, scenario):
    simctl("launch", "--terminate-running-process", simulator, BUNDLE, "--elsepin-ui-test",
           scenario=scenario)


def location(simulator, directory, report):
    try:
        simctl("location", simulator, "clear")
        launch(simulator, "home-core-location-audit")
        for index, point in enumerate(POINTS):
            wait_for(directory, f"set-{index}", 120)
            simctl("location", simulator, "set", point)
            wait_for(directory, f"received-{index}", 90)
            report.append(f"Core Location confirmed a fresh fix within 10 m of test point {index + 1}")
        wait_for(directory, "stopped", 90)
        report.append("Elsepin session stopped and validation adapter accepted clear")
    finally:
        simctl("location", simulator, "clear")
        report.append("simctl cleared the simulated position")


def verify_catalog(directory, expected=None):
    expected = EXPECTED if expected is None else expected
    files = {p.stem: p for p in directory.glob("*.png") if p.stem in expected}
    if set(files) != expected:
        raise RuntimeError(f"Missing settings screens: {sorted(expected - set(files))}")
    images = set()
    for name, path in files.items():
        data = path.read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or len(data) < 4000:
            raise RuntimeError(f"Invalid screen capture: {name}")
        digest = hashlib.sha256(data).digest()
        if digest in images:
            raise RuntimeError(f"Duplicate screen capture: {name}")
        images.add(digest)
    return sorted(files)


def audit(simulator, output, routes=False):
    if not re.fullmatch(r"[a-fA-F0-9-]{36}", simulator) or str(uuid.UUID(simulator)) != simulator.lower():
        raise ValueError("An explicit disposable simulator UUID is required")
    container = Path(simctl("get_app_container", simulator, BUNDLE, "data"))
    if not container.is_absolute() or not container.is_dir():
        raise ValueError("Validation container unavailable")
    directory = container / "Library/Caches/DeviceAudit"
    # A stale file must never satisfy the next run.
    directory.mkdir(parents=True, exist_ok=True)
    if any(directory.iterdir()):
        raise ValueError("Use a fresh validation simulator")
    output.mkdir(parents=True, exist_ok=True)
    failures, events, screens = [], [], []
    expected = ROUTE_SHEETS if routes else EXPECTED
    if not routes:
        try:
            location(simulator, directory, events)
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            failures.append(str(error))
    try:
        launch(simulator, "home-route-audit" if routes else "home-screen-audit")
        wait_for(directory, "catalog-complete", 240)
        screens = verify_catalog(directory, expected)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        failures.append(str(error))
    finally:
        for name in expected:
            path = directory / (name + ".png")
            if path.is_file():
                shutil.copyfile(path, output / path.name)
        result = {"events": events, "mounted": screens, "failures": failures}
        (output / "report.json").write_text(json.dumps(result, indent=2))
        print(json.dumps(result, indent=2), flush=True)
        simctl("terminate", simulator, BUNDLE)
    if failures:
        raise SystemExit("Device audit failed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--routes", action="store_true")
    args = parser.parse_args()
    audit(os.environ["VALIDATION_SIMULATOR"], args.output, args.routes)
