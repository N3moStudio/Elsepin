"""Project only validated synthetic marker-probe records; never print raw input."""
import argparse
import json
from pathlib import Path
import subprocess
import uuid

JOURNEYS = ("marker_paged", "marker_active", "marker_idle")
EVENTS = {"swiftui_initial", "swiftui_changed", "discovery", "attached", "native_changed", "next_turn", "detached"}
KEYS = {"sequence", "probe", "generation", "event", "native", "usage", "live", "updates", "input", "matches", "milliseconds"}
INPUT_KEYS = {"status", "count", "related", "phase", "x", "y", "inside", "direction", "proportional", "width0", "width1"}
INPUT_STATUSES = {"not_applicable", "missing_event", "non_touch_event", "no_touches", "multiple_touches",
                  "unrelated_touch", "invalid_geometry", "single"}
MAX_BYTES = 65_536
NO_INPUT = dict(status="not_applicable", count=0, related=0, phase=-1, x=-9999, y=-9999,
                inside=-1, direction=-1, proportional=-1, width0=-1, width1=-1)


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("invalid_trace")
        result[key] = value
    return result


def valid_input(value, event):
    if not isinstance(value, dict) or set(value) != INPUT_KEYS:
        return False
    status = value["status"]
    if not isinstance(status, str) or status not in INPUT_STATUSES:
        return False
    if any(type(value[key]) is not int for key in INPUT_KEYS - {"status"}):
        return False
    if event != "native_changed":
        return value == NO_INPUT
    if status == "not_applicable" or value["direction"] not in {0, 1} or value["proportional"] not in {0, 1}:
        return False
    if any(not -1 <= value[key] <= 10_000 for key in ("width0", "width1")):
        return False
    if not 0 <= value["related"] <= value["count"] <= 2:
        return False
    if status in {"single", "invalid_geometry"}:
        if (value["count"], value["related"]) != (1, 1) or not 0 <= value["phase"] <= 5:
            return False
        if status == "single":
            return (value["inside"] in {0, 1}
                    and all(-1000 <= value[key] <= 2000 for key in ("x", "y"))
                    and (not value["inside"] or all(0 <= value[key] <= 1000 for key in ("x", "y"))))
    elif value["phase"] != -1:
        return False
    if (value["x"], value["y"], value["inside"]) != (-9999, -9999, -1):
        return False
    if status == "multiple_touches":
        return value["count"] == 2
    if status == "unrelated_touch":
        return (value["count"], value["related"]) == (1, 0)
    if status == "invalid_geometry":
        return True
    return (value["count"], value["related"]) == (0, 0)


def project(raw):
    if not isinstance(raw, bytes) or len(raw) > MAX_BYTES:
        raise ValueError("invalid_trace")
    rows = json.loads(raw, object_pairs_hook=unique_object)
    if not isinstance(rows, list) or not 1 <= len(rows) <= 80:
        raise ValueError("invalid_trace")
    previous_time = -1
    previous_updates = {}
    for sequence, row in enumerate(rows, 1):
        if not isinstance(row, dict) or set(row) != KEYS:
            raise ValueError("invalid_trace")
        if (not isinstance(row["event"], str) or row["event"] not in EVENTS
                or not isinstance(row["usage"], str) or row["usage"] not in {"held", "moving"}
                or not isinstance(row["live"], str) or row["live"] not in {"held", "moving", "unavailable"}
                or any(type(row[key]) is not int for key in ("sequence", "probe", "generation", "native", "updates", "matches", "milliseconds"))
                or row["sequence"] != sequence or not 1 <= row["probe"] <= 100
                or not 0 <= row["generation"] <= 100 or row["native"] not in {-2, -1, 0, 1, 2}
                or row["matches"] not in {-1, 0, 1, 2}
                or not 1 <= row["updates"] <= 65_535
                or row["updates"] < previous_updates.get(row["probe"], 0)
                or not 0 <= row["milliseconds"] <= 600_000
                or row["milliseconds"] < previous_time
                or not valid_input(row["input"], row["event"])):
            raise ValueError("invalid_trace")
        previous_time = row["milliseconds"]
        previous_updates[row["probe"]] = row["updates"]
    return rows


def main(device):
    try:
        if str(uuid.UUID(device)).upper() != device.upper():
            raise ValueError("invalid_device")
        command = ["xcrun", "simctl", "get_app_container", device, "com.n3mostudio.elsepin.validation", "data"]
        result = subprocess.run(command, capture_output=True, check=True, timeout=20)
        container = Path(result.stdout.decode("utf-8").strip())
        if len(result.stdout) > 8192 or not container.is_absolute():
            raise ValueError("invalid_container")
    except (OSError, ValueError, UnicodeError, subprocess.SubprocessError):
        print('MARKER_PROBE {"status":"container_unavailable"}', flush=True)
        return 1
    for journey in JOURNEYS:
        file = container / "Library/Caches" / ("marker-probe-" + journey + ".json")
        try:
            if file.stat().st_size > MAX_BYTES:
                raise ValueError("invalid_trace")
            rows = project(file.read_bytes())
        except (OSError, ValueError, TypeError):
            print("MARKER_PROBE " + json.dumps({"journey": journey, "status": "unavailable_or_invalid"}), flush=True)
            continue
        for row in rows:
            print("MARKER_PROBE " + json.dumps({"journey": journey, **row}, sort_keys=True), flush=True)
        if len(rows) == 80:
            print("MARKER_PROBE " + json.dumps({"journey": journey, "status": "possibly_capped"}), flush=True)
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    raise SystemExit(main(parser.parse_args().device))
