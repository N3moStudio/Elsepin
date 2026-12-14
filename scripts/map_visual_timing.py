"""Summarize frame marks from a constant-frame-rate map recording."""

import argparse
import csv
import json
import math
from pathlib import Path
from statistics import median


def measure(recording_marks, fps):
    if not math.isfinite(fps) or fps <= 0:
        raise ValueError("fps must be positive and finite")
    groups = {}
    for row in recording_marks:
        phase = row["phase"]
        if phase not in {"first", "repeat"}:
            raise ValueError("phase must be first or repeat")
        start = int(row["gesture_frame"])
        useful = int(row["useful_frame"])
        frames = int(row["blank_frames"])
        if not 0 <= start <= useful or not 0 <= frames <= useful - start:
            raise ValueError("invalid gesture/useful order or blank frame count")
        groups.setdefault((row["case"], phase), []).append(
            ((useful - start) * 1000 / fps, frames * 1000 / fps)
        )
    result = {}
    for (case, phase), samples in sorted(groups.items()):
        useful_times, blank_times = zip(*samples)
        result.setdefault(case, {})[phase] = {
            "samples": len(samples),
            "median_useful_ms": round(median(useful_times), 1),
            "median_blank_ms": round(median(blank_times), 1),
        }
    if not result or any(set(phases) != {"first", "repeat"} for phases in result.values()):
        raise ValueError("each case requires first and repeat observations")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("marks", type=Path)
    parser.add_argument("--fps", type=float, required=True)
    args = parser.parse_args()
    try:
        with args.marks.open(encoding="utf-8-sig", newline="") as stream:
            result = measure(csv.DictReader(stream), args.fps)
    except (ValueError, KeyError, OSError) as error:
        parser.error(str(error))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
