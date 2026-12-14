"""Complete Apple's supported simulator cache preparation before booting a device."""
import json
import subprocess
import time

TIMEOUT_SECONDS = 180


def prepare(*, runner=subprocess.run, clock=time.monotonic):
    started = clock()
    try:
        result = runner(["xcrun", "simctl", "runtime", "dyld_shared_cache", "update", "--all"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                        check=False, timeout=TIMEOUT_SECONDS)
        status = "ready" if result.returncode == 0 else "command_failed"
    except subprocess.TimeoutExpired:
        status = "timed_out"
    except OSError:
        status = "unavailable"
    elapsed = max(0, clock() - started)
    if elapsed >= TIMEOUT_SECONDS:
        status = "timed_out"
    print("SIMULATOR_CACHE " + json.dumps({"status": status, "elapsed_seconds": round(elapsed, 3)},
                                         sort_keys=True), flush=True)
    return 0 if status == "ready" else 1


if __name__ == "__main__":
    raise SystemExit(prepare())
