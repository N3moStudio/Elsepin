from collections import defaultdict
import datetime
from pathlib import Path
import struct
import tempfile
import unittest

from scripts import build_road_limits as roads


class LimitPackTests(unittest.TestCase):
    def test_only_numeric_explicit_limits(self):
        for raw in ["signals", "none", "US:urban", "20;35", "999", "0", "30 knots", "walk"]:
            self.assertEqual(roads.speed(raw), 0)
        for raw in ["40", "40 km/h", "40 kph"]:
            self.assertEqual(roads.speed(raw), 4000)
        self.assertEqual(roads.speed("25 mph"), 4023)
        self.assertEqual(roads.speed("65 MPH"), 10461)

    def test_direction_and_conditional_tags(self):
        way = {"maxspeed": "50", "maxspeed:forward": "30"}
        self.assertEqual(roads.limits(way), (3000, 5000))
        for oneway, expected in [("yes", (3000, 0)), ("-1", (0, 5000)), ("alternating", (0, 0))]:
            self.assertEqual(roads.limits({**way, "oneway": oneway}), expected)
        for key in ["maxspeed:conditional", "maxspeed:lanes", "maxspeed:forward:conditional", "maxspeed:variable"]:
            self.assertEqual(roads.limits({**way, key: "30"}), (0, 0))
        self.assertEqual(roads.limits({**way, "highway": "motorway"}), (3000, 0))

    def test_grid_boundaries_sorted_offsets_and_relative_coordinates(self):
        cells = defaultdict(bytearray)
        roads.segment(cells, -200, 1000, 200, 1000, (4023, 5000))
        self.assertEqual(len(cells), 2)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "sample.elspeeds"
            self.assertEqual(roads.write(cells, datetime.date(2026, 12, 12), path), 2)
            data = path.read_bytes()
        self.assertEqual(struct.unpack_from("<8sII", data), (b"ELSPRD01", 20261212, 2))
        self.assertEqual(struct.unpack_from("<IIII", data, 16), (1296035999, 0, 1296036000, 1))
        self.assertEqual(roads.RECORD.unpack_from(data, 32), (4800, 1000, 5200, 1000, 4023, 5000))
        self.assertEqual(roads.RECORD.unpack_from(data, 44), (-200, 1000, 200, 1000, 4023, 5000))
