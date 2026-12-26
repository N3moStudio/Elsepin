"""On CI, sample only the disposable validation app if opening Route details stalls."""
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
    seen = set()
    while os.getppid() == parent and len(seen) < 2:
        time.sleep(3)
        if not log.exists() or time.time() - log.stat().st_mtime < 15:
            continue
        if not opening(log.read_text(errors="replace")):
            continue
        rows = subprocess.check_output(["ps", "-axww", "-o", "pid=,comm="], text=True)
        pid = validation_pid(os.environ["VALIDATION_SIMULATOR"], rows)
        if pid is None or pid in seen:
            continue
        seen.add(pid)
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / "sample.txt"
            try:
                subprocess.run(["/usr/bin/sample", pid, "1", "20", "-file", str(raw)],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               timeout=12, check=True)
                result = main_thread(raw.read_text(errors="replace"))
            except (OSError, subprocess.SubprocessError):
                result = "Sampling unavailable on this runner."
            (evidence / f"route-open-{len(seen)}.txt").write_text(result + "\n")


if __name__ == "__main__":
    watch()
