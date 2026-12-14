import json
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from project_probe_trace import MAX_BYTES, NO_INPUT, main, project
from validation_marker_probe import ANCHOR, BACKGROUND, GUARD, marker_probe_enabled, marker_probe_sources


def sample(**updates):
    record = dict(sequence=1, probe=1, generation=1, event="native_changed", native=1,
                  usage="held", live="moving", updates=2,
                  input=dict(status="single", count=1, related=1, phase=3, x=750, y=500,
                             inside=1, direction=0, proportional=0, width0=0, width1=0),
                  matches=-1, milliseconds=123)
    record.update(updates)
    return record


class MarkerProbeTests(unittest.TestCase):
    def test_probe_requires_explicit_build_opt_in(self):
        self.assertFalse(marker_probe_enabled({}))
        self.assertFalse(marker_probe_enabled({"ELSEPIN_MARKER_PICKER_PROBE": "0"}))
        self.assertTrue(marker_probe_enabled({"ELSEPIN_MARKER_PICKER_PROBE": "1"}))
        for value in ["", "true", "false", "yes", "2"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                marker_probe_enabled({"ELSEPIN_MARKER_PICKER_PROBE": value})

    def test_default_keeps_production_source_and_ignores_stale_generated_copy(self):
        repo = Path(__file__).resolve().parents[2]
        production = (repo / "Elsepin/Features/Settings/MarkerAppearanceSettings.swift").read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "Elsepin/Features/Settings/MarkerAppearanceSettings.swift"
            target.parent.mkdir(parents=True)
            target.write_bytes(production)
            self.assertEqual(marker_probe_sources(root), ([], []))
            self.assertEqual(target.read_bytes(), production)
            self.assertFalse((root / ".build").exists())
            _, sources = marker_probe_sources(root, enabled=True)
            generated = root / sources[0]["path"]
            previous_bytes = generated.read_bytes()
            self.assertEqual(marker_probe_sources(root), ([], []))
            self.assertEqual(generated.read_bytes(), previous_bytes)
            self.assertEqual(target.read_bytes(), production)

    def test_retains_native_swiftui_divergence_and_next_turn_order(self):
        rows = [sample(), sample(sequence=2, event="next_turn", usage="moving", milliseconds=124, input=NO_INPUT)]
        self.assertEqual(project(json.dumps(rows).encode()), rows)

    def test_retains_live_reversion_without_inventing_a_native_event(self):
        rows = [sample(), sample(sequence=2, event="next_turn", live="held", native=0,
                                 milliseconds=124, input=NO_INPUT)]
        self.assertEqual(project(json.dumps(rows).encode()), rows)

    def test_retains_rtl_and_unequal_content_widths_without_guessing_selection(self):
        value = sample()["input"]
        value.update(direction=1, proportional=1, width0=300, width1=700, x=250)
        row = sample(native=1, usage="held", live="held", input=value)
        self.assertEqual(project(json.dumps([row]).encode()), [row])

    def test_accepts_missing_multiple_unrelated_and_invalid_geometry_as_unknown(self):
        for status, count, related, phase in [
            ("missing_event", 0, 0, -1), ("non_touch_event", 0, 0, -1),
            ("no_touches", 0, 0, -1), ("multiple_touches", 2, 1, -1),
            ("unrelated_touch", 1, 0, -1), ("invalid_geometry", 1, 1, 3),
        ]:
            value = dict(NO_INPUT, status=status, count=count, related=related, phase=phase,
                         direction=0, proportional=0)
            row = sample(input=value)
            with self.subTest(status=status):
                self.assertEqual(project(json.dumps([row]).encode()), [row])

    def test_rejects_forged_geometry_and_counter_regression(self):
        for updates in [dict(status="raw user text"), dict(x=999999), dict(x=float("nan")),
                        dict(count=True), dict(phase=6), dict(related=2), dict(direction=2),
                        dict(width0=10001), dict(proportional=2), dict(extra="unsafe"),
                        dict(status="missing_event"), dict(inside=1, x=-10)]:
            value = dict(sample()["input"], **updates)
            with self.subTest(updates=updates), self.assertRaises(ValueError):
                project(json.dumps([sample(input=value)]).encode())
        for updates in [dict(updates=0), dict(updates=True), dict(updates=65536), dict(live="anything")]:
            with self.subTest(updates=updates), self.assertRaises(ValueError):
                project(json.dumps([sample(**updates)]).encode())
        with self.assertRaises(ValueError):
            project(json.dumps([sample(updates=5), sample(sequence=2, updates=4)]).encode())

    def test_whole_trace_is_validated_before_any_rows_or_raw_values_are_printed(self):
        secret = "MUST_NOT_BE_PROJECTED"
        with tempfile.TemporaryDirectory() as directory:
            container = Path(directory)
            cache = container / "Library/Caches"
            cache.mkdir(parents=True)
            (cache / "marker-probe-marker_active.json").write_text(
                json.dumps([sample(), sample(sequence=2, live=secret)]), encoding="utf-8")
            output = io.StringIO()
            with patch("project_probe_trace.subprocess.run", return_value=SimpleNamespace(
                    stdout=str(container.resolve()).encode())), contextlib.redirect_stdout(output):
                self.assertEqual(main("00000000-0000-0000-0000-000000000001"), 0)
            self.assertNotIn(secret, output.getvalue())
            self.assertNotIn('"sequence"', output.getvalue())
            self.assertIn("unavailable_or_invalid", output.getvalue())

    def test_maximum_bounded_trace_fits_new_limit_and_duplicate_keys_are_rejected(self):
        rows = [sample(sequence=index, milliseconds=index, updates=65535) for index in range(1, 81)]
        raw = json.dumps(rows).encode()
        self.assertLessEqual(len(raw), MAX_BYTES)
        self.assertEqual(project(raw), rows)
        raw = json.dumps([sample()]).replace('"live": "moving"', '"live": "held", "live": "moving"').encode()
        with self.assertRaises(ValueError):
            project(raw)

    def test_rejects_unknown_or_unsafe_values_before_public_projection(self):
        for updates in [dict(event="arbitrary text"), dict(usage="unknown"), dict(native=3),
                        dict(probe=True), dict(milliseconds=-1), dict(matches=999), dict(extra="value")]:
            with self.subTest(updates=updates), self.assertRaises((ValueError, TypeError)):
                project(json.dumps([sample(**updates)]).encode())
        for raw in [b"[]", b"{}", b"not-json", b" " * (MAX_BYTES + 1),
                    json.dumps([sample(sequence=2)]).encode(),
                    json.dumps([sample(milliseconds=200), sample(sequence=2, milliseconds=100)]).encode()]:
            with self.subTest(raw=raw[:80]), self.assertRaises((ValueError, TypeError)):
                project(raw)

    def test_generated_copy_preserves_current_production_source_and_rejects_drift(self):
        repo = Path(__file__).resolve().parents[2]
        production = (repo / "Elsepin/Features/Settings/MarkerAppearanceSettings.swift").read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "Elsepin/Features/Settings/MarkerAppearanceSettings.swift"
            target.parent.mkdir(parents=True)
            target.write_bytes(production)
            excluded, sources = marker_probe_sources(root, enabled=True)
            generated = (root / sources[0]["path"]).read_text(encoding="utf-8")
            self.assertEqual(excluded, ["Features/Settings/MarkerAppearanceSettings.swift"])
            self.assertEqual(target.read_bytes(), production)
            original_text = production.decode("utf-8").replace("\r\n", "\n")
            self.assertEqual(generated, GUARD + original_text.replace(ANCHOR, ANCHOR + BACKGROUND, 1))
            self.assertEqual(generated.count(ANCHOR), 1)
            self.assertIn("selection: $usage)", BACKGROUND)
            for source in ["missing anchor", ANCHOR + "\n" + ANCHOR]:
                target.write_text(source, encoding="utf-8")
                with self.assertRaises(ValueError):
                    marker_probe_sources(root, enabled=True)


if __name__ == "__main__":
    unittest.main()
