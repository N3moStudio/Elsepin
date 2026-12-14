#!/usr/bin/env python3
"""Reproduce the California cross-check using the app's portable road matcher.

Input consists of the cached HPMS 2024 California pages (*.json.gz), and
an extracted recorded road pack. Optional county inputs are arrays of
{"mph": speed, "path": [[lon, lat], ...]} from separate inventories.
All output is aggregate. Source and map files are read-only.
"""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import date
import gzip
import hashlib
import json
import math
from pathlib import Path
import random
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
# Consume one path at a time. Interval positions are distances along this
# exact path, allowing an intersection of two exports without conflating gaps.
DRIVER = r"""
import Foundation
@main struct Replay {
    static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let map = try RoadLimitMap(data: Data(contentsOf: file, options: .mappedIfSafe))
        while let line = readLine() {
            let raw = try JSONDecoder().decode([[Double]].self, from: Data(line.utf8))
            let points = raw.map { RoutePoint(latitude: $0[1], longitude: $0[0]) }
            guard let track = RouteTrack(points) else {
                print("0")
                continue
            }
            let match = try map.match(track, backend: .swift)
            var fields = [String(track.length)]
            for z in match.zones {
                let mph = Int((z.metresPerSecond / 0.44704).rounded())
                fields.append("\(z.start) \(z.end) \(mph)")
            }
            print(fields.joined(separator: " "))
        }
    }
}
"""


def eligible(row):
    """Use the original 150–5,000 m screen and original length convention."""
    speed = row["attributes"]["speed_limit"]
    if speed not in range(5, 86):
        return
    for path in (row.get("geometry") or {}).get("paths", []):
        length = sum(math.hypot((x-u) * math.cos(math.radians(y)), y-v) * 111195
                     for (x, y), (u, v) in zip(path, path[1:]))
        if 150 <= length <= 5000:
            yield speed, path


def hpms(folder):
    pages = sorted(folder.glob("*.json.gz"))
    if not pages:
        raise ValueError("Expected California HPMS feature pages (*.json.gz)")
    data, ids = {}, set()
    digest = hashlib.sha256()
    for page in pages:
        with gzip.open(page) as src:
            page_data = json.load(src)
            if page_data["spatialReference"]["wkid"] != 4326:
                raise ValueError("Expected HPMS polylines in WGS84")
            rows = page_data["features"]
        for row in rows:
            key = row["attributes"]["objectid"]
            if key in ids:
                raise ValueError(f"Duplicate HPMS object {key}")
            ids.add(key)
            digest.update(json.dumps(row, sort_keys=True, separators=(",", ":")).encode())
        data[page] = rows
    print(f"HPMS {len(pages)} pages, {len(ids)} records, ordered feature digest {digest.hexdigest()}")
    # Recreate the public report sample from agency_sample.py without needing
    # the previous atlas checkout. The larger set includes the original draw.
    rng = random.Random("912:CA")
    draw = []
    for page in rng.sample(pages, min(14, len(pages))):
        for row in rng.sample(data[page], min(len(data[page]), 600)):
            draw.extend(eligible(row))
    original = rng.sample(draw, min(1000, len(draw)))
    all_paths = [part for rows in data.values() for row in rows for part in eligible(row)]
    return {"HPMS original": original, "HPMS eligible": all_paths}


def inventory_groups(folder, attributes, rows):
    """Match supplemental metadata by feature ID and recheck the speed field."""
    sections = {}
    for page in sorted(attributes.glob("*.json.gz")):
        with gzip.open(page) as src:
            for row in json.load(src)["features"]:
                a = row["attributes"]
                if a["objectid"] in sections:
                    raise ValueError("Duplicate classification record")
                sections[a["objectid"]] = a
    by_class = defaultdict(list)
    by_route = defaultdict(list)
    remaining = iter(enumerate(rows))
    highway_one = []
    for page in sorted(folder.glob("*.json.gz")):
        with gzip.open(page) as src:
            for feature in json.load(src)["features"]:
                old = feature["attributes"]
                meta = sections.pop(old["objectid"])
                if meta["speed_limit"] != old["speed_limit"]:
                    raise ValueError("HPMS snapshots differ")
                for _ in eligible(feature):
                    idx, row = next(remaining)
                    if meta["route_id"] == "SHS_001._P" and meta["routenumber"] == 1:
                        highway_one.append(idx)
                    by_class[meta["f_system"]].append(row)
                    by_route[meta["route_id"]].append(row)
    if sections or next(remaining, None) is not None:
        raise ValueError("Classification data do not align with path sample")
    print("  By HPMS functional system and largest route IDs")
    for cls, group in sorted(by_class.items()):
        describe(f"  class {cls}", group)
    for route, group in sorted(by_route.items(), key=lambda e: -sum(r[1] for r in e[1]))[:10]:
        describe(f"  {route} (reference speeds {sorted(set(x[0] for x in group))})", group)
    return highway_one


def district_layer(folder, target, route=None):
    """Local diagnostic only. Source is the 2022 Caltrans District 5 GIS item."""
    sys.path.insert(0, str(ROOT / "scripts"))
    import build_road_limits as roads
    tiles = defaultdict(bytearray)
    ids = set()
    digest = hashlib.sha256()
    for page in sorted(folder.glob("*.json.gz")):
        with gzip.open(page) as src:
            data = json.load(src)
        if data["spatialReference"]["wkid"] != 4326:
            raise ValueError("Expected District 5 polylines in WGS84")
        for row in data["features"]:
            digest.update(json.dumps(row, sort_keys=True, separators=(",", ":")).encode())
            a = row["attributes"]
            if a["fid"] in ids:
                raise ValueError("Duplicate District 5 record")
            ids.add(a["fid"])
            if route is not None and a["route"] != route:
                continue
            if a["speed_limit"] not in range(5, 86):
                continue
            speed = roads.speed(f"{a['speed_limit']} mph")
            for path in (row.get("geometry") or {}).get("paths", []):
                points = [(round(x*1e6), round(y*1e6)) for x, y in path]
                for start, end in zip(points, points[1:]):
                    roads.segment(tiles, *start, *end, (speed, speed))
    if not tiles:
        raise ValueError("No District 5 lines loaded")
    roads.write(tiles, date(2022, 6, 28), target)
    print(f"  District 5, {len(ids)} records, ordered feature digest {digest.hexdigest()}")


def compile_matcher(tmp, strict=False):
    geometry = ROOT / "Shared/RouteGeometry.swift"
    limits = ROOT / "Shared/RoadSpeedLimits.swift"
    executable = tmp / ("strict" if strict else "stock")
    if strict:
        # Sensitivity test only. Fail if the exact 7 m check ever changes.
        source = limits.read_text()
        guard = "distance * distance <= 49 * length2"
        if source.count(guard) != 1:
            raise ValueError("Inspect the changed Swift matcher before testing the radius")
        limits = tmp / "RoadSpeedLimits.swift"
        limits.write_text(source.replace(guard, "distance * distance <= 9 * length2"))
    driver = tmp / "Replay.swift"
    driver.write_text(DRIVER)
    subprocess.run(["swiftc", "-O", "-parse-as-library", geometry, limits, driver,
                    "-o", executable], check=True)
    return executable


def evaluate(executable, pack, samples):
    for speed, path in samples:
        if speed not in range(5, 86) or len(path) < 2 or any(len(pair) != 2 for pair in path):
            raise ValueError("Expected a 5–85 mph speed and at least two (lon, lat) points")
    lines = "".join(json.dumps(path, separators=(",", ":")) + "\n" for _, path in samples)
    output = subprocess.run([executable, pack], input=lines, capture_output=True,
                            text=True, check=True).stdout
    results = []
    for (ref, _), line in zip(samples, output.splitlines(), strict=True):
        length, *raw = line.split()
        zones = [(float(a), float(b), int(speed)) for a, b, speed
                 in zip(raw[0::3], raw[1::3], raw[2::3], strict=True)]
        length = float(length)
        if not math.isfinite(length) or length <= 0:
            raise ValueError("Invalid route distance")
        previous = 0.0
        for start, end, _ in zones:
            if not previous <= start < end <= length + 1e-6:
                raise ValueError("Invalid or overlapping speed zones")
            previous = end
        results.append((ref, length, zones))
    return results


@dataclass
class Score:
    total: float = 0
    pairs: Counter = field(default_factory=Counter)

    @property
    def mapped(self):
        return sum(self.pairs.values())

    @property
    def within(self):
        return sum(d for (x, y), d in self.pairs.items() if abs(x-y) <= 1)

    def summary(self):
        if not self.mapped:
            return "no matches"
        error = sum(d * abs(x-y) for (x, y), d in self.pairs.items())
        return (f"{self.total/1000:.3f} km total, {self.mapped/1000:.3f} km mapped "
                f"({100*self.mapped/self.total:.2f}%), {100*self.within/self.mapped:.2f}% within, "
                f"{error/self.mapped:.3f} mph MAE")


def describe(name, rows, breakdown=False):
    score = Score()
    for ref, length, zones in rows:
        score.total += length
        for start, end, speed in zones:
            score.pairs[ref, speed] += end-start
    print(f"  {name}, {len(rows)} paths, {score.summary()}")
    if not breakdown or not score.mapped:
        return
    errors = score.mapped - score.within
    if not errors:
        return
    for threshold in [5, 10, 20]:
        distance = sum(d for (a, b), d in score.pairs.items() if abs(a-b) >= threshold)
        print(f"    {threshold}+ mph, {distance/1000:.3f} km, {100*distance/errors:.2f}% of mismatch")
    for (a, b), distance in [(k, d) for k, d in score.pairs.most_common() if abs(k[0]-k[1]) > 1][:6]:
        print(f"    inventory {a}, map {b}, {distance/1000:.3f} km, {100*distance/errors:.2f}% of mismatch")
    for lo, hi in [(5, 35), (36, 55), (56, 85)]:
        describe(f"  inventory {lo}–{hi}", [r for r in rows if lo <= r[0] <= hi])


def compare_intervals(base, alternate):
    """Compare each pair of exports only where both label the same distance."""
    common, agree, same_disagreement, fixed, lost, remaining = 0., 0., 0., 0., 0., 0.
    for (ref, length, left), (check, dist, right) in zip(base, alternate, strict=True):
        if ref != check or length != dist:
            raise ValueError("Paths changed during comparison")
        i = j = 0
        while i < len(left) and j < len(right):
            a, b, v = left[i]
            c, d, w = right[j]
            overlap = max(0, min(b, d)-max(a, c))
            common += overlap
            if v == w:
                agree += overlap
                if abs(v-ref) > 1:
                    same_disagreement += overlap
            old_match, new_match = abs(v-ref) <= 1, abs(w-ref) <= 1
            if not old_match:
                remaining += overlap
                if new_match:
                    fixed += overlap
            if old_match and not new_match:
                lost += overlap
            i += b <= d
            j += d <= b
    if common:
        print(f"    {common/1000:.3f} km in common, {100*agree/common:.2f}% identical map mph, "
              f"{same_disagreement/1000:.3f} km identical disagreements out of {remaining/1000:.3f} km "
              f"original disagreements on common distance, {fixed/1000:.3f} km gained, "
              f"{lost/1000:.3f} km lost agreement with inventory")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("hpms_ca", type=Path)
    parser.add_argument("compact", type=Path)
    parser.add_argument("--alternate", type=Path, action="append", default=[])
    parser.add_argument("--classes", type=Path, help="Supplemental HPMS f_system and route_id pages")
    parser.add_argument("--district5", type=Path, help="Caltrans District 5 ArcGIS pages")
    parser.add_argument("--county", type=Path, action="append", default=[])
    parser.add_argument("--strict-radius", action="store_true")
    args = parser.parse_args()
    inputs = hpms(args.hpms_ca)
    for i, path in enumerate(args.county, 1):
        inputs[f"county {i}"] = [(row["mph"], row["path"]) for row in json.loads(path.read_text())]
    print("Within means within 1 mph over mapped distance. Speeds rounded to whole mph.")
    for path in [args.compact, *args.alternate]:
        with path.open("rb") as src:
            print(path.name, hashlib.file_digest(src, "sha256").hexdigest())
    with tempfile.TemporaryDirectory() as directory:
        exe = compile_matcher(Path(directory))
        strict = compile_matcher(Path(directory), True) if args.strict_radius else None
        for label, samples in inputs.items():
            print(label)
            stock = evaluate(exe, args.compact, samples)
            describe("compact", stock, breakdown=True)
            highway_one = []
            if label == "HPMS eligible" and args.classes:
                highway_one = inventory_groups(args.hpms_ca, args.classes, stock)
            if label == "HPMS eligible" and args.district5:
                district = Path(directory) / "d5.elspeeds"
                district_layer(args.district5, district)
                control = evaluate(exe, district, samples)
                describe("District 5 on HPMS geometry", control)
                compare_intervals(stock, control)
                if args.classes and highway_one:
                    # Restrict both the query geometry and the third inventory
                    # to route 1 to check for spurious matches to intersecting roads.
                    print("  Route 1 only, filtered on both IDs")
                    district_layer(args.district5, district, route=1)
                    route = [samples[i] for i in highway_one]
                    control = evaluate(exe, district, route)
                    describe("District 5 on HPMS route 1", control)
                    compare_intervals([stock[i] for i in highway_one], control)
            if strict:
                tightened = evaluate(strict, args.compact, samples)
                describe("3 m sensitivity", tightened)
                compare_intervals(stock, tightened)
            for pack in args.alternate:
                alt = evaluate(exe, pack, samples)
                describe(pack.name, alt)
                compare_intervals(stock, alt)


if __name__ == "__main__":
    main()
