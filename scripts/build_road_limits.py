"""Compile an offline road-limit file from an OpenStreetMap .osm.pbf extract.

Usage and data licensing are in docs/DRIVE-ACCURACY.md. The app never runs this
script or downloads a map. Each road segment is indexed in every nearby cell.
"""
import argparse
from collections import defaultdict
import datetime
import math
from pathlib import Path
import re
import struct

ROADS = {"motorway", "trunk", "primary", "secondary", "tertiary", "residential",
         "unclassified", "living_street", "motorway_link", "trunk_link",
         "primary_link", "secondary_link", "tertiary_link"}
GRID = 5000  # millionths of a degree
RECORD = struct.Struct("<hhhhHH")


def speed(value):
    """Explicit maximum in hundredths of km/h. Zero means unknown."""
    match = re.fullmatch(r"(\d{1,3}(?:\.\d+)?)\s*(mph|km/h|kmh|kph)?", value.strip().lower())
    if not match:
        return 0
    kmh = float(match[1]) * (1.609344 if match[2] == "mph" else 1)
    return round(100 * kmh) if 3 <= kmh <= 250 else 0


def limits(tags):
    # Ambiguous/conditional limits must not be treated as a single permanent cap.
    if any(k.startswith("maxspeed:") and ("conditional" in k or "lanes" in k or "variable" in k)
           for k in tags) or tags.get("maxspeed:type") == "variable":
        return 0, 0
    shared = tags.get("maxspeed", "")
    forward = speed(tags.get("maxspeed:forward", shared))
    reverse = speed(tags.get("maxspeed:backward", shared))
    oneway = tags.get("oneway", "")
    if oneway == "-1":
        forward = 0
    elif oneway in ("yes", "true", "1") or (
        not oneway and (tags.get("junction") == "roundabout" or tags.get("highway") == "motorway")
    ):
        reverse = 0
    elif oneway not in ("", "no", "0", "false"):
        return 0, 0
    return forward, reverse


def segment(tiles, x, y, u, v, speeds):
    if (x == u and y == v) or abs(x - u) > 180_000_000:
        return
    if max(abs(x - u), abs(y - v)) > GRID:
        a, b = (x + u) // 2, (y + v) // 2
        segment(tiles, x, y, a, b, speeds)
        segment(tiles, a, b, u, v, speeds)
        return
    # Include a 10 m margin, so the reader only needs the current cell.
    pad = math.ceil(95 / max(0.08, math.cos(math.radians(max(abs(y), abs(v)) / 1e6))))
    for j in range((min(y, v) - 95) // GRID, (max(y, v) + 95) // GRID + 1):
        for i in range((min(x, u) - pad) // GRID, (max(x, u) + pad) // GRID + 1):
            if not (-36000 <= i < 36000 and -18000 <= j < 18000):
                continue
            key = (j + 18000) * 72000 + i + 36000
            tiles[key] += RECORD.pack(x - i * GRID, y - j * GRID, u - i * GRID, v - j * GRID, *speeds)


def write(tiles, date, path):
    cells = sorted(tiles)
    count = 0
    with path.open("wb") as output:
        output.write(struct.pack("<8sII", b"ELSPRD01", int(date.strftime("%Y%m%d")), len(cells)))
        for key in cells:
            output.write(struct.pack("<II", key, count))
            count += len(tiles[key]) // RECORD.size
        for key in cells:
            output.write(tiles[key])
    return count


def main():
    import osmium
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("extract", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.extract.resolve() == args.output.resolve():
        parser.error("Choose a separate output file.")
    source = osmium.FileProcessor(str(args.extract)).with_locations()
    timestamp = source.header.get("osmosis_replication_timestamp")
    if not timestamp:
        parser.error("The extract must include an OSM replication timestamp.")
    date = datetime.date.fromisoformat(timestamp[:10])
    tiles = defaultdict(bytearray)
    roads = tagged = 0
    for way in source.with_filter(osmium.filter.EntityFilter(osmium.osm.WAY)).with_filter(
        osmium.filter.TagFilter(*[("highway", r) for r in sorted(ROADS)])
    ):
        tags = dict(way.tags)
        if tags.get("area") == "yes":
            continue
        speeds = limits(tags)
        roads += 1
        tagged += int(any(speeds))
        last = None
        for node in way.nodes:
            point = node.location
            if not point.valid():
                last = None
                continue
            current = (round(point.lon * 1e6), round(point.lat * 1e6))
            if last is not None:
                segment(tiles, *last, *current, speeds)
            last = current
        if roads % 250000 == 0:
            print(f"Scanned {roads:,} ways", flush=True)

    # Untagged parallel roads prevent ambiguous matches, but need no cells of
    # their own in areas where no limit is known.
    cells = {k: b for k, b in tiles.items() if any(a or c for _, _, _, _, a, c in RECORD.iter_unpack(b))}
    if not cells:
        parser.error("No explicit road limits found in this extract.")
    if 16 + len(cells) * 8 + sum(map(len, cells.values())) > 256 * 1024**2:
        parser.error("Use a smaller regional extract to stay below 256 MiB.")
    segments = write(cells, date, args.output)
    print(f"{date}: {tagged:,} of {roads:,} road ways with numeric limits, "
          f"{len(cells):,} cells, {segments:,} indexed segments, {args.output.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
