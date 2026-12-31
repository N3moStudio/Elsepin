"""On CI, sample only the disposable validation app if a route check stalls."""
from pathlib import Path
import os
import subprocess
import tempfile
import time


def opening(text):
    case = text.rsplit("Test Case '", 1)[-1]
    if "testLiveDriveRestores" not in case.partition("\n")[0] or "started" not in case.partition("\n")[0]:
        return False
    _, marker, tail = case.rpartition('Find the "Route details" Button')
    return bool(marker and "Synthesize event" in tail and 'Find the "Movement to ' not in tail
                and "Added attachment named" not in tail and "error: -" not in tail)


def joystick_case(text):
    case = text.rsplit("Test Case '", 1)[-1]
    header = case.partition("\n")[0]
    method = "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates"
    if method + "]'" not in header or "started" not in header:
        return ""
    return "" if "Tear Down" in case or "error: -" in case else case


def opening_joystick_settings(text):
    _, marker, tail = joystick_case(text).rpartition("JOYSTICK_SETTINGS_REQUEST")
    return bool(marker and "JOYSTICK_SETTINGS tapToIdle=" not in tail)


def opening_speed_menu(text):
    # The test exercises the real menu twice while playback is active.
    case = text.rsplit("Test Case '", 1)[-1]
    header = case.partition("\n")[0]
    if "DriveModeUITests testManualSpeedAndReturnToLimits]'" not in header or "started" not in header:
        return False
    _, marker, tail = case.rpartition('Tap "route.actions" Button')
    return bool(marker and "DRIVE_MENU " not in tail and "Tear Down" not in tail and "error: -" not in tail)


CAMERA_TEST = "testJoystickCameraResponseAtRest"


def sample_phase(text, quiet):
    if quiet >= 2:
        case = text.rsplit("Test Case '", 1)[-1]
        header = case.partition("\n")[0]
        if CAMERA_TEST + "]'" in header and "started" in header:
            _, _, phase = case.rpartition("MAP_TIMING ")
            action = phase.partition(" ")[0]
            if (action in ("zoom", "pan") and "Synthesize event" in phase
                    and "Tear Down" not in phase and "error: -" not in phase):
                return "camera-" + action
            return None
    if quiet >= 8:
        # The Drive tap can be held at the automation idle barrier before
        # the first element lookup. Capture it independently of the tab menu.
        _, drive, pending = joystick_case(text).rpartition("MAP_TIMING drive ")
        if drive and 'Tap "Drive" Button' in pending and "MAP_TIMING speed " not in pending:
            return "joystick-drive"
        case = text.rsplit("Test Case '", 1)[-1]
        header, _, body = case.partition("\n")
        method = "testEndingPausedRouteKeepsConfirmingTheSamePoint"
        # Only the first Pause lookup after starting playback. The later
        # 12- and 30-second stationary observations are intentional.
        last = body.rstrip().rpartition("\n")[2]
        if (method + "]'" in header and "started" in header
                and 'Tap "Start route" Button' in body
                and 'Find the Button' in last and 'identifier == "session.pause"' in last
                and 'label == "Pause"' in last):
            return "route-pause-lookup"
    if quiet >= 25:
        case = text.rsplit("Test Case '", 1)[-1]
        header = case.partition("\n")[0]
        drive = "testDriveSpeedChangesRollThroughZeroWaitAndRestartAfterTimedStop"
        # Exclude the planned 40-second observation before the timed stop.
        if (drive + "]'" in header and "started" in header
                and "Added attachment named 'speed-changes-02-timed-stop'" in case
                and not any(end in case for end in ("DRIVE_STATUS arrival", "speed-changes-03-arrival",
                                                    "Tear Down", "error: -"))):
            return "drive-arrival"
    if quiet >= 8 and opening_speed_menu(text):
        return "drive-menu"
    if quiet >= 15:
        if opening_joystick_settings(text):
            return "joystick-settings"
        # A blocked compact Map menu can prevent the Settings tap itself.
        # Wait for the actual gesture and stop observing at the handoff.
        _, menu, tail = joystick_case(text).rpartition('Tap "Map, switch tab" Button')
        if menu and "Synthesize event" in tail and "JOYSTICK_SETTINGS_REQUEST" not in tail:
            return "joystick-tab-menu"
        if opening(text):
            return "route-open"
    return None


def session_in_progress(text):
    # Both UI checks can spend seconds in setup. Start only once the session
    # command has been tapped and stop at failure, teardown or a different test.
    case = text.rsplit("Test Case '", 1)[-1]
    header = case.partition("\n")[0]
    return ("started" in header and any(method + "]'" in header for method in (
        "testMovingPauseResumeAndStop",
        "testFastMovementSpeedSweepPublishesIntermediateValuesInBothDirections",
    )) and 'Tap "validation.start" Button' in case and "Tear Down" not in case and "error: -" not in case)


def validation_pid(device, rows):
    # A different simulator, test runner or production install must never match.
    for row in rows.splitlines():
        fields = row.strip().split(maxsplit=1)
        if len(fields) != 2 or not fields[0].isdigit():
            continue
        path = Path(fields[1])
        if (path.name == "ElsepinValidation" and path.parent.suffix == ".app"
                and f"/CoreSimulator/Devices/{device}/data/Containers/Bundle/Application/" in str(path)):
            return fields[0]
    return None


def main_thread(report):
    # Retain only the main call tree. Exclude the process header, all other
    # threads, binary locations, and any full file paths.
    lines = []
    for line in report.splitlines():
        if "Thread_" in line:
            if lines:
                break
            if "com.apple.main-thread" not in line:
                continue
            lines.append("Main thread")
        elif lines:
            if not line.strip() or line.startswith("Total number"):
                break
            if "/" not in line:
                lines.append(line.rstrip()[:512])
    return "\n".join(lines[:200]) if len(lines) > 1 else "Main thread sample unavailable."


def watch():
    evidence = Path(".build/simulator-evidence")
    log = evidence / "ui-tests.log"
    parent = os.getppid()
    camera = CAMERA_TEST in os.environ.get("UI_TEST", "")
    seen = set()
    previous = time.monotonic()
    while os.getppid() == parent and len(seen) < 2:
        time.sleep(0.5 if camera else 3)
        tick = time.monotonic()
        gap = tick - previous
        previous = tick
        if not log.exists():
            continue
        quiet = time.time() - log.stat().st_mtime
        if quiet < (2 if camera else 8) and gap < 8:
            continue
        text = log.read_text(errors="replace")
        if session_in_progress(text):
            with (evidence / "session-timing.txt").open("a") as stream:
                print(f"host_interval_s={gap:.2f} xctest_silence_s={quiet:.2f}", file=stream)
            # Treat this clock as independent only when the loop performs
            # no process sampling. A blocked sample contaminated the next
            # host interval on a busy simulator. Keep stack sampling for
            # the separate route-opening check below.
            continue
        phase = sample_phase(text, quiet)
        if not phase:
            continue
        rows = subprocess.check_output(["ps", "-axww", "-o", "pid=,comm="], text=True)
        pid = validation_pid(os.environ["VALIDATION_SIMULATOR"], rows)
        if pid is None or (phase, pid) in seen:
            continue
        seen.add((phase, pid))
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / "sample.txt"
            try:
                subprocess.run(["/usr/bin/sample", pid, "1", "20", "-file", str(raw)],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               timeout=12, check=True)
                result = main_thread(raw.read_text(errors="replace"))
            except (OSError, subprocess.SubprocessError):
                result = "Sampling unavailable on this runner."
            (evidence / f"{phase}-{len(seen)}.txt").write_text(result + "\n")


if __name__ == "__main__":
    watch()
