"""Build individually importable state files from verified US base extracts.

Usage: python3 recorded_packs.py <base-packs> <output> [CA TX ...]
Requires C++17. Each input is a symmetric ELSPRD01 extract with its JSON
metadata, generated using moto_convert without any estimation flags.
"""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
README = """Elsepin • Recorded road limits for simulation
Source date 2026-08-10

Unzip in Files. In Elsepin, preview a Drive, open Summary → Road limits
and choose the .elspeeds file for each state on your route. Select the
states together. Importing replaces the saved maps after a match.
Only the files you choose are cached. Keep a copy in Files.

A blank stretch uses your target speed. Tap the speed on the route card
or open ••• → Mode & speed to change it. Lower mapped limits still apply.
Mapped distance describes this route. It does not measure accuracy.
These files only include explicit numeric tags available in the source.
Nearby ambiguous records were omitted to avoid assigning another road’s limit.
Directional, conditional, new or temporary signs may differ. For simulation
only. Follow posted signs and local law on the road.

Derived road database © OpenStreetMap contributors via MotoSema.
https://www.openstreetmap.org/copyright
https://motosema.com/documents-and-data
Distributed under the Open Database License 1.0.
https://opendatacommons.org/licenses/odbl/1-0/
"""


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify(path, count):
    data = path.read_bytes()
    magic, date, cells = struct.unpack_from("<8sII", data)
    if magic != b"ELSPRD01" or date != 20260810 or cells == 0 or len(data) != 16 + 8*cells + count*12:
        raise ValueError(f"Invalid header for {path}")
    end = 16 + 8*cells
    last_key = last_offset = -1
    for key, offset in struct.iter_unpack("<II", memoryview(data)[16:end]):
        if key <= last_key or not last_offset < offset < count or (last_offset < 0 and offset != 0):
            raise ValueError(f"Invalid cell directory for {path}")
        last_key, last_offset = key, offset
    for forward, reverse in struct.iter_unpack("<8xHH", memoryview(data)[end:]):
        if not 300 <= forward == reverse <= 25000:
            raise ValueError(f"Missing or invalid speed in {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("states", nargs="*")
    args = parser.parse_args()
    names = json.loads((HERE / "us_states.json").read_text())
    requested = sorted(set(args.states) or set(names) - {"VI", "DC", "PR"})
    if any(s not in names for s in requested):
        parser.error("Supply two-letter state abbreviations in uppercase")
    args.out.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / "compact"
        subprocess.run(["c++", "-O3", "-std=c++17", HERE / "compact_recorded.cpp", "-o", exe], check=True)
        rows = []
        for state in requested:
            name = names[state] + ".elspeeds"
            source, dest = args.source / name, args.out / name
            if source.resolve() == dest.resolve():
                raise ValueError("Keep the original map in a different folder")
            info = json.loads(source.with_suffix(".json").read_text())
            if info["id"] != names[state] or info["sha256"] != digest(source):
                raise ValueError(f"Check input file for {state}")
            stats = subprocess.check_output([exe, source, dest], text=True).strip()
            total, blank, veto, kept = (int(n) for n in stats.split(","))
            verify(dest, kept)
            rows.append([state, name, source.stat().st_size, dest.stat().st_size, total, blank, veto, kept, digest(dest)])
    with (args.out / "Maps.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow("state,file,old_bytes,new_bytes,source_records,empty_removed,ambiguous_removed,retained,sha256".split(","))
        writer.writerows(rows)
    (args.out / "Read me.txt").write_text(README, encoding="utf-8")
    name = "US" if len(requested) == 50 and not set(requested) & {"VI", "DC", "PR"} else "Regions"
    target = args.out / f"Elsepin-{name}-recorded-limits.zip"
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=3) as package:
        for filename in ["Read me.txt", "Maps.csv", *(row[1] for row in rows)]:
            package.write(args.out / filename, filename)
    with zipfile.ZipFile(target) as package:
        if package.testzip() is not None:
            raise OSError("Package verification failed")
    print(f"Verified {len(rows)} regions in {target} ({target.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
