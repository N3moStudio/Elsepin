"""Regression fixtures for recorded-only state pack export."""
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest


@unittest.skipUnless(shutil.which("c++"), "needs a C++17 compiler")
class RecordedPackTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.directory.cleanup)
        cls.root = Path(cls.directory.name)
        cls.binary = cls.root / "compact"
        source = Path(__file__).resolve().parents[1] / "road_regions" / "compact_recorded.cpp"
        subprocess.run(["c++", "-std=c++17", "-O2", source, "-o", cls.binary], check=True)

    def compact(self, cells, magic=b"ELSPRD01", success=True):
        path, out = self.root / "input", self.root / "output"
        out.unlink(missing_ok=True)
        records = b""
        directory = b""
        for i, group in enumerate(cells):
            directory += struct.pack("<II", 1296000000 + i, len(records)//12)
            records += b"".join(struct.pack("<hhhhHH", *r) for r in group)
        path.write_bytes(struct.pack("<8sII", magic, 20260810, len(cells)) + directory + records)
        result = subprocess.run([self.binary, path, out], capture_output=True)
        if not success:
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(out.exists())
            return None
        self.assertEqual(result.returncode, 0, result.stderr)
        data = out.read_bytes()
        header, date, count = struct.unpack_from("<8sII", data)
        self.assertEqual((header, date), (magic, 20260810))
        return (list(struct.iter_unpack("<II", data[16:16+count*8])),
                list(struct.iter_unpack("<hhhhHH", data[16+count*8:])))

    def test_removes_unknown_cells_and_preserves_vetoes_and_crossing(self):
        blank = (0, 400, 4000, 400, 0, 0)
        near = (4000, 450, 0, 450, 5600, 5600)
        conflict = (0, 560, 4000, 560, 7200, 7200)
        far = (0, 1100, 4000, 1100, 6400, 6400)
        crossing = (2000, 0, 2000, 4000, 4800, 4800)
        directory, data = self.compact([[blank], [blank, near, conflict, far, crossing], [near]])
        self.assertEqual(directory, [(1296000001, 0), (1296000002, 2)])
        self.assertEqual(data, [far, crossing, near])

    def test_no_guesses_or_directional_coercion(self):
        row = (1, 1, 4010, 1, 5000, 5000)
        self.compact([[row]], b"ELSEST01", success=False)
        self.compact([[(*row[:4], 0, 0)]], success=False)
        self.compact([[(*row[:4], 5000, 0)]], success=False)
        self.compact([[(*row[:4], 100, 100)]], success=False)
