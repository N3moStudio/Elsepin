"""Export the named, clean PNG attachments from the guided-welcome XCTest journey."""
import argparse
import json
from pathlib import Path
import re
import shutil


def export(attachments: Path, destination: Path, count: int = 15, omit: tuple[int, ...] = ()) -> None:
    records = json.loads((attachments / "manifest.json").read_text())
    captures = {}
    for record in records:
        for attachment in record["attachments"]:
            name = attachment["suggestedHumanReadableName"]
            match = re.match(r"(guided-(\d{2})-[a-z-]+)(?:_|\.png$)", name)
            if match and attachment["exportedFileName"].endswith(".png"):
                key = match[1]
                if key not in captures or attachment["timestamp"] > captures[key]["timestamp"]:
                    captures[key] = attachment
    expected = [number for number in range(1, count + 1) if number not in omit]
    if sorted(int(name.split("-")[1]) for name in captures) != expected:
        raise ValueError(f"Incomplete screenshot set: {', '.join(sorted(captures))}")
    destination.mkdir(parents=True, exist_ok=True)
    for name, attachment in captures.items():
        shutil.copyfile(attachments / attachment["exportedFileName"], destination / f"{name}.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("attachments", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--count", type=int, default=15)
    parser.add_argument("--omit", type=int, action="append", default=[], help="Capture number excluded from this run")
    args = parser.parse_args()
    export(args.attachments, args.destination, count=args.count, omit=tuple(args.omit))
