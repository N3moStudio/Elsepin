"""Bounded, read-only host observations; never a pass/fail gate for validation.

Process RSS sums include shared pages more than once; they are not physical RAM
usage. Load, swap, and page counters describe the host, not app battery usage.
"""
import argparse
import json
import math
import os
import re
import subprocess
import time
import uuid

PHASES = ("pre_boot", "post_boot", "setup_failure")
COMMAND_SECONDS = 5
TOTAL_SECONDS = 20
MAX_BYTES = 1024 * 1024
MAX_INTEGER = 2 ** 63 - 1


def integer(value):
    if not re.fullmatch(r"[0-9]{1,19}", value):
        raise ValueError()
    result = int(value)
    if result > MAX_INTEGER:
        raise ValueError()
    return result


def parse_hardware(text):
    lines = text.splitlines()
    if len(lines) != 2:
        raise ValueError()
    memory, cpus = (integer(line.strip()) for line in lines)
    if memory == 0 or cpus == 0:
        raise ValueError()
    return {"memory_bytes": memory, "logical_cpus": cpus}


def parse_vm(text):
    lines = text.splitlines()
    header = re.fullmatch(r"Mach Virtual Memory Statistics: \(page size of ([0-9]+) bytes\)", lines[0] if lines else "")
    if header is None:
        raise ValueError()
    page_size = integer(header[1])
    if page_size == 0:
        raise ValueError()
    fields = {"Pages free": "free_bytes", "Pages active": "active_bytes",
              "Pages inactive": "inactive_bytes", "Pages speculative": "speculative_bytes",
              "Pages wired down": "wired_bytes", "Pages occupied by compressor": "compressor_bytes"}
    result = {"page_size_bytes": page_size}
    for line in lines[1:]:
        match = re.fullmatch(r'"?([^":]+)"?:\s+([0-9]+)\.\s*', line)
        if match is not None and match[1] in fields:
            key = fields[match[1]]
            value = integer(match[2]) * page_size
            if key in result or value > MAX_INTEGER:
                raise ValueError()
            result[key] = value
    if len(result) != len(fields) + 1:
        raise ValueError()
    return result


def parse_swap(text):
    number = r"([0-9]+(?:\.[0-9]+)?)([BKMGTP])"
    match = re.fullmatch(r"total\s*=\s*" + number + r"\s+used\s*=\s*" + number
                         + r"\s+free\s*=\s*" + number + r"(?:\s+\(encrypted\))?", text.strip())
    if match is None:
        raise ValueError()
    result = {}
    for index, field in enumerate(("total_bytes", "used_bytes", "free_bytes")):
        value = float(match[2 * index + 1]) * 1024 ** "BKMGTP".index(match[2 * index + 2])
        if not math.isfinite(value) or value > MAX_INTEGER:
            raise ValueError()
        result[field] = round(value)
    return result


def parse_processes(text):
    count, cpu, rss = 0, 0.0, 0
    for line in text.splitlines():
        match = re.fullmatch(r"\s*([0-9]+(?:\.[0-9]+)?)\s+([0-9]+)\s*", line)
        if match is None:
            raise ValueError()
        count += 1
        cpu += float(match[1])
        rss += integer(match[2]) * 1024
    if count == 0 or not math.isfinite(cpu) or rss > MAX_INTEGER:
        raise ValueError()
    return {"count": count, "cpu_percent_sum": round(cpu, 3), "rss_bytes_sum": rss}


def parse_devices(text, owned):
    if not isinstance(owned, str):
        raise ValueError()
    owned = str(uuid.UUID(owned)).upper()
    data = json.loads(text)
    if not isinstance(data, dict) or not isinstance(data.get("devices"), dict):
        raise ValueError()
    result = {"booted_total": 0, "booted_ios": 0, "owned_present": 0,
              "owned_booted": 0, "owned_shutdown": 0, "owned_transitioning": 0}
    seen = set()
    for runtime, devices in data["devices"].items():
        if not isinstance(runtime, str) or not isinstance(devices, list):
            raise ValueError()
        for device in devices:
            if not isinstance(device, dict) or not isinstance(device.get("udid"), str):
                raise ValueError()
            identifier = str(uuid.UUID(device["udid"])).upper()
            state = device.get("state")
            if identifier in seen or not isinstance(state, str) or not state:
                raise ValueError()
            seen.add(identifier)
            if state == "Booted":
                result["booted_total"] += 1
                result["booted_ios"] += int(runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-"))
            if identifier == owned:
                result["owned_present"] = 1
                result["owned_booted"] = int(state == "Booted")
                result["owned_shutdown"] = int(state == "Shutdown")
                result["owned_transitioning"] = int(state not in {"Booted", "Shutdown"})
    return result


def collect(phase, *, runner=subprocess.run, clock=time.monotonic, loadavg=os.getloadavg if hasattr(os, "getloadavg") else None, owned=None):
    start = clock()
    record = {"phase": phase}
    try:
        values = loadavg() if loadavg is not None else None
        if (not isinstance(values, tuple) or len(values) != 3
                or any(type(v) not in (int, float) or not math.isfinite(v) or v < 0 for v in values)):
            raise ValueError()
        record["load"] = {"status": "ok", **dict(zip(("one_minute", "five_minutes", "fifteen_minutes"), values))}
    except (OSError, ValueError):
        record["load"] = {"status": "unavailable"}
    commands = (
        ("hardware", ["sysctl", "-n", "hw.memsize", "hw.ncpu"], parse_hardware),
        ("vm", ["vm_stat"], parse_vm),
        ("swap", ["sysctl", "-n", "vm.swapusage"], parse_swap),
        ("processes", ["ps", "-axo", "pcpu=,rss="], parse_processes),
        ("devices", ["xcrun", "simctl", "list", "devices", "-j"],
         lambda text: parse_devices(text, owned if owned is not None else os.environ.get("VALIDATION_SIMULATOR"))),
    )
    for name, command, parser in commands:
        remaining = TOTAL_SECONDS - (clock() - start)
        if remaining <= 0:
            record[name] = {"status": "deadline_exceeded"}
            continue
        try:
            completed = runner(command, capture_output=True, check=False, timeout=min(COMMAND_SECONDS, remaining))
            if completed.returncode:
                record[name] = {"status": "command_failed"}
            elif clock() - start >= TOTAL_SECONDS:
                record[name] = {"status": "deadline_exceeded"}
            elif not isinstance(completed.stdout, bytes) or len(completed.stdout) > MAX_BYTES:
                record[name] = {"status": "malformed"}
            else:
                record[name] = {"status": "ok", **parser(completed.stdout.decode("utf-8"))}
        except subprocess.TimeoutExpired:
            record[name] = {"status": "timed_out"}
        except OSError:
            record[name] = {"status": "unavailable"}
        except (ValueError, UnicodeError, OverflowError):
            record[name] = {"status": "malformed"}
    record["elapsed_seconds"] = round(max(0, clock() - start), 3)
    return record


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", required=True, choices=PHASES)
    args = parser.parse_args(argv)
    try:
        record = collect(args.phase)
    except Exception:
        # Diagnostics must not replace the original setup/test result, even if
        # an unexpected host response exposes a bug in this observer.
        record = {"phase": args.phase, "status": "unavailable"}
    print("VALIDATION_HOST " + json.dumps(record, sort_keys=True, allow_nan=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
