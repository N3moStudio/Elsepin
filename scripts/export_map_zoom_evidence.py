"""Keep explicitly named screenshots and measurements from synthetic tests."""

import argparse
import json
import math
from pathlib import Path
import re

LEGACY_ZOOM_TEST = "ElsepinPerformanceUITests/testFirstAndRepeatProductionMapZoom"
ZOOM_WORKLOADS = {
    LEGACY_ZOOM_TEST: {"empty", "pins", "route"},
    **{LEGACY_ZOOM_TEST + name.title(): {name} for name in ("empty", "pins", "route")},
}
JOYSTICK_TEST = "ElsepinFlowUITests/testJoystickUsesUsualSpeedsBetweenEditsAndRestarts"
JOYSTICK_NAME = re.compile(r"joystick-adapter-measurements(?:_|\.|$)")
JOYSTICK_TARGETS_MPH = (
    (3, 85, 90),
    (3, 85, 200),  # Historical runs before the Drive limit changed.
)
JOYSTICK_FIELDS = {
    "targetMPH", "acceptedMPH", "acceptedWriteCount", "acceptedWritesPerSecond",
    "medianWriteIntervalMilliseconds", "medianAdapterLatencyMilliseconds",
    "headingDegrees", "stickRight", "stickDown",
}
LAYOUT = {
    "ElsepinFlowUITests/testHeldLocationReopensUnverifiedUntilExplicitStop": {
        "connection-details-single-help", "connection-help-retained-location", "held-place-label",
    },
    "ElsepinFlowUITests/testStarSavesFixedPinAndTogglesWithoutRenaming": {
        "star-fixed-pin-keyboard",
    },
    "ElsepinFlowUITests/testRecentPinSavesFixedLocationWithKeyboardVisible": {
        "recent-fixed-pin-keyboard",
    },
    "ElsepinFlowUITests/testDarkAccessibilityFallbackPaused": {
        "route-dark-accessibility-overrides",
    },
    "ElsepinFlowUITests/testCollapsedRouteTrayReclaimsVisibleMapSpace": {
        "route-tray-expanded", "route-tray-collapsed",
    },
    "ElsepinFlowUITests/testPreparedRouteTrayCollapsesWithoutSeparatingShortcuts": {
        "prepared-route-tray-expanded", "prepared-route-tray-collapsed",
    },
    "ElsepinFlowUITests/testJoystickTrayCollapsesWithoutSeparatingShortcuts": {
        "joystick-tray-expanded", "joystick-tray-collapsed",
    },
    "ElsepinFlowUITests/testSolidAndGlassChangeRenderedMapControlPreview": {
        "home-map-legacy-appearance", "saved-pin-visibility-settings",
    },
    "ElsepinFlowUITests/testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle": {
        "route-planner-after-leg-edit", "route-leg-recalculated-drive", "route-leg-keep-drive-path",
    },
    "ElsepinFlowUITests/testScaleAtReportedZoomLevels": {
        "scale-100-ft", "scale-100-ft-detail", "scale-2-mi", "scale-2-mi-detail",
    },
    "ElsepinFlowUITests/testSavedPinsCrossCutoffDuringPinchAndStayVisibleWhenRotated": {
        "moving-route-close", "moving-route-wide",
    },
    "ElsepinFlowUITests/testTurnByTurnPreviewAndStepDistanceAtLargestText": {
        "turn-by-turn-step-largest-text",
    },
}
WORKLOAD = r"map-zoom-(empty|pins|route)-"
IMAGE = re.compile(WORKLOAD + r"(first|repeat)-(initial|useful-proxy|final)(?:_|\.|$)")
MEASUREMENTS = re.compile(WORKLOAD + r"measurements(?:_|\.|$)")
PNG_HEADER = b"\x89PNG\r\n\x1a\n"


def read_joystick_measurements(path):
    if path.stat().st_size > 4096:
        return None
    rows = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(rows, list) or len(rows) != 3:
        return None
    for row in rows:
        if (not isinstance(row, dict) or set(row) != JOYSTICK_FIELDS
                or not all(type(value) in (int, float) and math.isfinite(value) for value in row.values())
                or type(row["acceptedWriteCount"]) is not int or row["acceptedWriteCount"] < 12
                or any(row[field] <= 0 for field in (
                    "acceptedMPH", "acceptedWritesPerSecond", "medianWriteIntervalMilliseconds",
                    "medianAdapterLatencyMilliseconds"))):
            return None
    if tuple(row["targetMPH"] for row in rows) not in JOYSTICK_TARGETS_MPH:
        return None
    return rows


def export(source, destination, layout=False):
    manifest = source / "manifest.json"
    if not manifest.is_file():
        return
    tests = json.loads(manifest.read_text(encoding="utf-8"))
    for index, test in enumerate(tests):
        identifier = test.get("testIdentifier", "").removesuffix("()")
        layout_names = LAYOUT.get(identifier, set()) if layout else set()
        joystick = layout and identifier == JOYSTICK_TEST
        zoom_workloads = ZOOM_WORKLOADS.get(identifier, set())
        if not (zoom_workloads or layout_names or joystick):
            continue
        attachments = test.get("attachments", [])
        for attachment in attachments:
            exported = attachment.get("exportedFileName", "")
            if not exported or Path(exported).name != exported:
                continue
            path = source / exported
            if not path.is_file():
                continue
            title = attachment.get("suggestedHumanReadableName", "")
            if joystick:
                if JOYSTICK_NAME.match(title):
                    rows = read_joystick_measurements(path)
                    if rows is not None:
                        destination.mkdir(parents=True, exist_ok=True)
                        (destination / "joystick-adapter-measurements.json").write_text(
                            json.dumps(rows, indent=2) + "\n", encoding="utf-8"
                        )
                continue
            if layout_names:
                label = next((name for name in layout_names if re.match(re.escape(name) + r"(?:_|\.|$)", title)), None)
                if label and path.stat().st_size <= 4_000_000:
                    content = path.read_bytes()
                    if content.startswith(PNG_HEADER):
                        destination.mkdir(parents=True, exist_ok=True)
                        (destination / f"{label}.png").write_bytes(content)
                continue
            image = IMAGE.match(title)
            measurement = MEASUREMENTS.match(title)
            if image and image[1] in zoom_workloads and path.stat().st_size <= 4_000_000:
                content = path.read_bytes()
                if content.startswith(PNG_HEADER):
                    workload, phase, label = image.groups()
                    destination.mkdir(parents=True, exist_ok=True)
                    (destination / f"{index}-{workload}-{phase}-{label}.png").write_bytes(content)
            if measurement and measurement[1] in zoom_workloads and path.stat().st_size <= 24_000:
                content = json.loads(path.read_text(encoding="utf-8"))
                if isinstance(content, list) and [entry.get("phase") for entry in content] == ["first", "repeat"]:
                    destination.mkdir(parents=True, exist_ok=True)
                    (destination / f"{index}-{measurement[1]}-measurements.json").write_text(
                        json.dumps(content, indent=2) + "\n", encoding="utf-8"
                    )
            # The general validation artifact should omit automatic full-screen
            # captures and duplicate crops from this particular benchmark.
            path.unlink()
        test["attachments"] = []
    manifest.write_text(json.dumps(tests, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--layout", action="store_true")
    args = parser.parse_args()
    export(args.source, args.destination, args.layout)
