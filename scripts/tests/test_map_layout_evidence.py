"""Verify that screenshots and measurements export only from their own journeys."""
from base64 import b64decode
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from export_map_zoom_evidence import export

PNG = b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aW6sAAAAASUVORK5CYII="
)
CAPTURES = {
    "testHeldLocationReopensUnverifiedUntilExplicitStop": {"held-place-label"},
    "testSolidAndGlassChangeRenderedMapControlPreview": {"saved-pin-visibility-settings"},
    "testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle": {
        "route-planner-after-leg-edit", "route-leg-recalculated-drive", "route-leg-keep-drive-path",
    },
    "testSavedPinsCrossCutoffDuringPinchAndStayVisibleWhenRotated": {"moving-route-close", "moving-route-wide"},
}


class LayoutEvidenceExportTests(unittest.TestCase):
    def test_joystick_exports_only_current_and_legacy_speed_sequences(self):
        for targets, expected in (
            ((3, 85, 90), True),
            ((3, 85, 200), True),
            ((3, 85, 91), False),
            ((3, 90, 85), False),
        ):
            with self.subTest(targets=targets), tempfile.TemporaryDirectory() as directory:
                source = Path(directory)
                rows = [{
                    "targetMPH": speed, "acceptedMPH": speed - 0.1,
                    "acceptedWriteCount": 12, "acceptedWritesPerSecond": 5,
                    "medianWriteIntervalMilliseconds": 200, "medianAdapterLatencyMilliseconds": 15,
                    "headingDegrees": heading, "stickRight": right, "stickDown": down,
                } for speed, (heading, right, down) in zip(targets, [(90, 0, -1), (90, 1, 0), (0, 0, -1)])]
                (source / "attachment.json").write_text(json.dumps(rows), encoding="utf-8")
                (source / "manifest.json").write_text(json.dumps([{
                    "testIdentifier": "ElsepinFlowUITests/testJoystickUsesUsualSpeedsBetweenEditsAndRestarts()",
                    "attachments": [{
                        "exportedFileName": "attachment.json",
                        "suggestedHumanReadableName": "joystick-adapter-measurements_0.json",
                    }],
                }]), encoding="utf-8")
                destination = source / "export"
                export(source, destination)
                self.assertFalse(destination.exists())
                export(source, destination, layout=True)
                evidence = destination / "joystick-adapter-measurements.json"
                if expected:
                    self.assertEqual(json.loads(evidence.read_bytes()), rows)
                else:
                    self.assertFalse(evidence.exists())

    def test_disposable_map_captures_require_the_owning_journey(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "attachments"
            source.mkdir()
            manifest = source / "manifest.json"
            tests = []

            def attachment(title, data=PNG):
                name = f"image-{len(list(source.iterdir()))}.png"
                (source / name).write_bytes(data)
                return {"exportedFileName": name, "suggestedHumanReadableName": title}

            for method, names in CAPTURES.items():
                tests.append({
                    "testIdentifier": f"ElsepinFlowUITests/{method}()",
                    "attachments": [
                        *[attachment(f"{name}_0.png") for name in sorted(names)],
                        attachment("saved-private-screen_0.png"),
                        attachment(f"{sorted(names)[0]}-extra_0.png"),
                    ],
                })
            tests.append({
                "testIdentifier": "ElsepinFlowUITests/testUnrelatedJourney()",
                "attachments": [attachment("moving-route-wide_0.png", PNG + b"unrelated")],
            })
            manifest.write_text(json.dumps(tests), encoding="utf-8")
            ignored = source.parent / "benchmark-only"
            export(source, ignored)
            self.assertFalse(ignored.exists())

            output = source.parent / "layout"
            export(source, output, layout=True)
            expected = {f"{name}.png" for names in CAPTURES.values() for name in names}
            self.assertEqual({file.name for file in output.iterdir()}, expected)
            for path in output.iterdir():
                self.assertEqual(path.read_bytes(), PNG)

    def test_zoom_evidence_is_scoped_per_workload_and_recovers_legacy_runs(self):
        prefix = "ElsepinPerformanceUITests/testFirstAndRepeatProductionMapZoom"
        phases = [{"phase": "first"}, {"phase": "repeat"}]
        for split in (False, True):
            with self.subTest(split=split), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                manifest = {}
                for workload in ("empty", "pins", "route"):
                    test = prefix + (workload.title() if split else "") + "()"
                    attachments = manifest.setdefault(test, [])
                    if split:
                        wrong = {"empty": "pins", "pins": "route", "route": "empty"}[workload]
                        unexpected = root / f"wrong-{workload}.png"
                        unexpected.write_bytes(PNG)
                        attachments.append({
                            "exportedFileName": unexpected.name,
                            "suggestedHumanReadableName": f"map-zoom-{wrong}-repeat-final_0.png",
                        })
                    for suffix, data in (("first-initial.png", PNG),
                                         ("measurements.json", json.dumps(phases).encode())):
                        name = f"map-zoom-{workload}-{suffix}"
                        (root / name).write_bytes(data)
                        attachments.append({"exportedFileName": name, "suggestedHumanReadableName": name})
                (root / "manifest.json").write_text(json.dumps([
                    {"testIdentifier": test, "attachments": attachments}
                    for test, attachments in manifest.items()
                ]), encoding="utf-8")
                destination = root / "export"
                export(root, destination)
                exported = {p.name for p in destination.iterdir()}
                self.assertEqual(len(exported), 6)
                for index, workload in enumerate(("empty", "pins", "route")):
                    stem = f"{index if split else 0}-{workload}"
                    self.assertIn(f"{stem}-first-initial.png", exported)
                    self.assertEqual(json.loads((destination / f"{stem}-measurements.json").read_bytes()), phases)
