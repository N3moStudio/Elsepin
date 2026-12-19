"""Offline experiment. Hold out whole FHWA section records before choosing speeds.

Input: one folder per state with gzipped ArcGIS HPMS 2024 feature pages,
2D WGS84 paths and attributes objectid, speed_limit, sorted by objectid.
See docs/ROAD-GAP-CHECK.md. Uses no app, customer data or network.
"""
import argparse
from concurrent.futures import ProcessPoolExecutor
import csv
import gzip
import hashlib
import itertools
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile


def sections(folder):
    seen = set()
    for page in sorted(folder.glob("*.json.gz")):
        with gzip.open(page, "rb") as stream:
            features = json.load(stream)["features"]
        for feature in features:
            attrs = feature["attributes"]
            key = attrs["objectid"]
            if key in seen:
                raise ValueError(f"Duplicate objectid {key} in {folder}")
            seen.add(key)
            yield key, attrs["speed_limit"], feature["geometry"]["paths"]
    if not seen:
        raise ValueError(f"Missing data for {folder}")


def continuous(first, second):
    # Mean chords avoid noisy headings from sub-metre terminal fragments.
    dx, dy = first[2:4]
    u, v = second[2:4]
    return dx * u + dy * v >= math.cos(math.radians(15))


def compare_maps(probe, archive, state, queries):
    # Only coordinate lists go to the app's matcher. The reference speeds
    # stay hidden until we have all of its predictions.
    catalog = Path(__file__).resolve().parents[2] / "Elsepin/Resources/RoadMaps.json"
    row = next(r for r in json.loads(catalog.read_text()) if r["code"] == state)
    if archive.is_dir():
        data = (archive / row["file"]).read_bytes()
    else:
        with zipfile.ZipFile(archive) as package:
            data = package.read(row["file"])
    if hashlib.sha256(data).hexdigest() != row["sha256"]:
        raise ValueError(f"Unexpected map for {state}")
    with tempfile.NamedTemporaryFile(dir=probe.parent) as payload:
        payload.write(data)
        payload.flush()
        result = subprocess.run([probe, payload.name], input="".join(queries),
                                stdout=subprocess.PIPE, text=True, check=True)
    return result.stdout.splitlines()


def query(paths):
    a, b, c = ([point for point, _ in itertools.groupby(path)] for path in paths)
    points = a + b[1:] + c[1:]
    return f"{len(a)-1} {len(a)+len(b)-2} " + " ".join(f"{x} {y}" for x, y in points) + "\n"


def summarize(job):
    folder, probe, archive = job
    queries = []
    references = []
    links, records = {}, {}
    total = 0
    for key, speed, paths in sections(folder):
        total += 1
        for path in paths:
            if not path:
                continue
            start, end = tuple(path[0]), tuple(path[-1])
            for point in (start, end):
                links.setdefault(point, []).append(key)
        if len(paths) != 1 or len(paths[0]) < 2 or start == end or speed not in range(5, 86):
            continue
        lon_scale = math.cos(math.radians(start[1]))
        dx = (end[0] - start[0]) * lon_scale
        dy = end[1] - start[1]
        chord = math.hypot(dx, dy)
        dist = 111195 * sum(math.hypot((x - u) * lon_scale, y - v)
                            for (x, y), (u, v) in zip(path, path[1:]))
        if 0 < dist <= 5000 and 111195 * chord >= dist * 0.98:
            records[key] = start, end, dx / chord, dy / chord, dist, speed, path if probe else None

    # Sort before greedy selection to make the disjoint triples reproducible.
    # No accepted target or evidence record is ever reused in another triple.
    used = set()
    ordered = sorted(records)
    errors = {rule: [] for rule in ("prior", "agree", "short")}
    for key in ordered:
        gap = records[key]
        if key in used or not 25 <= gap[4] <= 250:
            continue
        prev, nxt = links[gap[0]], links[gap[1]]
        if len(prev) != 2 or len(nxt) != 2:
            continue
        a = prev[0] if prev[1] == key else prev[1]
        b = nxt[0] if nxt[1] == key else nxt[1]
        if a == b or a in used or b in used or a not in records or b not in records:
            continue
        left, right = records[a], records[b]
        if left[1] != gap[0] or right[0] != gap[1] or left[0] == right[1]:
            continue
        if min(left[4], right[4]) < 25 or not continuous(left, gap) or not continuous(gap, right):
            continue
        used.update((a, key, b))
        if probe:
            queries.append(query((left[6], gap[6], right[6])))
            references.append((gap[5], gap[4]))
        prediction = left[5]
        rules = ["prior"]
        if right[5] == prediction:
            rules.append("agree")
            if gap[4] <= 100 and min(left[4], right[4]) >= 50:
                rules.append("short")
        for rule in rules:
            errors[rule].append((abs(prediction - gap[5]), gap[4]))

    if probe:
        # Map agreement, blind cross-source estimate, truly missing midpoint
        # with agreeing outside flanks, and an actual interior gap heuristic.
        errors.update({rule: [] for rule in ("mapped", "outside", "missing", "interior")})
        lines = compare_maps(probe, archive, folder.name, queries)
        for (ref, metres), line in zip(references, lines, strict=True):
            centre, flank, interior = map(int, line.split())
            if centre:
                errors["mapped"].append((abs(centre - ref), metres))
            if flank:
                errors["outside"].append((abs(flank - ref), metres))
                if not centre:
                    errors["missing"].append((abs(flank - ref), metres))
            if interior:
                errors["interior"].append((abs(interior - ref), metres))

    def row(vals):
        return (len(vals), sum(e for e, d in vals), sum(e <= 1 for e, d in vals),
                sum(e > 5 for e, d in vals), sum(e >= 15 for e, d in vals),
                sum(d for e, d in vals), sum(e * d for e, d in vals))
    return folder.name, total, {rule: row(vals) for rule, vals in errors.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--states", nargs="+")
    parser.add_argument("--probe", type=Path)
    parser.add_argument("--maps", type=Path)
    args = parser.parse_args()
    if bool(args.probe) != bool(args.maps):
        parser.error("Use --maps and --probe together.")
    names = json.loads(Path(__file__).with_name("us_states.json").read_text())
    available = names.keys() - {"VI", "DC", "PR"}
    states = sorted(set(args.states or available))
    if not set(states).issubset(available):
        parser.error("Use uppercase two-letter US state codes")
    batches = sorted((args.root / state for state in states),
                     key=lambda p: -len(list(p.glob("*.json.gz"))))
    out = csv.writer(sys.stdout, lineterminator="\n")
    out.writerow(["state", "features", "rule", "gaps", "tested", "accepted_pct", "mae_mph",
                  "within_1_pct", "over_5", "at_least_15", "distance_pct", "distance_mae_mph"])

    def report(label, n, counts):
        gaps, *_, metres, _ = counts["prior"]
        for rule, (k, absolute, close, poor, large, d, weighted) in counts.items():
            def ratio(x, y):
                return round(x / y, 4) if y else ""
            out.writerow([label, n, rule, gaps, k, ratio(k * 100, gaps), ratio(absolute, k),
                          ratio(close * 100, k), poor, large, ratio(d * 100, metres), ratio(weighted, d)])

    with ProcessPoolExecutor(args.workers) as pool:
        rows = sorted(pool.map(summarize, [(p, args.probe, args.maps) for p in batches]))
    for state_row in rows:
        report(*state_row)
    totals = {rule: tuple(map(sum, zip(*(r[2][rule] for r in rows)))) for rule in rows[0][2]}
    report("US" if len(states) == 50 else "SUBSET", sum(r[1] for r in rows), totals)


if __name__ == "__main__":
    main()
