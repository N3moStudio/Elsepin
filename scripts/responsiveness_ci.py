"""Run focused UI checks and print bounded synthetic diagnostics, never raw artifacts."""
import argparse
import base64
from collections import deque
import json
import math
import os
from pathlib import Path
import re
import signal
import statistics
import subprocess
import sys
import tempfile
import threading

FLOW = "ElsepinFlowUITests/"
PERF = "ElsepinPerformanceUITests/"
SEEK = "ElsepinRouteSeekUITests/"
STARTUP = FLOW + "testNativeTabsStartupControl"
LOADING = FLOW + "testDeferredLibraryLoadPreservesRoutesAndKeepsTabsUsable"
NATIVE = FLOW + "testNativeTabsPreserveDrillDownInLightAppearance"
LAUNCH = PERF + "testWarmValidationLaunchToResponsiveBaseline"
TABS = PERF + "testRepeatedTabJourneyBaseline"
LEGACY_MAP_ZOOM = PERF + "testFirstAndRepeatProductionMapZoom"
MAP_ZOOM = [LEGACY_MAP_ZOOM + name for name in ("Empty", "Pins", "Route")]
MAP_OPTIONS = FLOW + "testMapOptionsPreservesStyleAndPresentation"
SELECTIVE_BACKUP = "ElsepinBackupUITests/testSettingsExportFileSelectiveImportAndRelaunch"
SEEK_CAMERA = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_UI_SEEK_CAMERA "
    r"checkpoint=(baseline|pending|forward|backward|failed|overviewFitted|overviewAccepted|overviewReturned|panned|panPreserved) "
    r"outcome=(pass|fail) settled=(unavailable|[0-9]{1,8}(?:,[0-9]{1,8}){4}) "
    r"latest=(unavailable|[0-9]{1,8}(?:,[0-9]{1,8}){4})$"
)
SEEK_CAMERA_FIELDS = ("settlement_revision", "origin_offset_metres", "accepted_offset_metres",
                      "zoom_metres", "accepted_origin_offset_metres")
FOCUSES = {
    "startup": [STARTUP],
    "development-tunnel-settings": [
        FLOW + "testBuiltInTunnelConnectRequiresConfirmation",
        FLOW + "testBuiltInVPNMapAndSettingsOpenTheSameServiceStatus",
        FLOW + "testDirectWiFiFixtureUsesVerifiedEndpointForTeleportAndClear",
        FLOW + "testDirectWiFiFixtureKeepsExternalPathWhenServiceIsUnavailable",
        FLOW + "testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress",
        FLOW + "testHeldLocationReopensUnverifiedUntilExplicitStop",
    ],
    "navigation": [NATIVE, LOADING],
    "performance": [TABS, LAUNCH],
    "map-zoom": MAP_ZOOM,
    "map-options-preservation": [MAP_OPTIONS],
    "final-recheck": [FLOW + "testMovingPauseResumeAndStop", LAUNCH],
    "marker-recheck": [FLOW + "testMovingPauseResumeAndStop",
                       FLOW + "testMovingMarkerUsagePickerRoundTrip",
                       FLOW + "testIdleMarkerUsagePickerRoundTrip"],
    "data-regressions": [
        FLOW + "testFirstLaunchCanDeferSetupAndSaveASearchedPin",
        FLOW + "testRepeatedPlaceSearchReusesProviderResponse",
        FLOW + "testSearchCancellationRejectsLateResults",
        FLOW + "testRouteJumpHintDismissesAfterPlacingMarker",
        FLOW + "testSelectedCustomPinRefreshesItsSavedAndRecentAddresses",
        "ElsepinBackupUITests/testUnreadableTripsBlockBothTripExportsButAllowSettings",
    ],
    "selective-backup": [SELECTIVE_BACKUP],
    "session-and-map": [
        FLOW + "testHeldLocationReopensUnverifiedUntilExplicitStop",
        FLOW + "testUnconfirmedClearStopsLocallyAndOffersRetryWithoutRepeatAlert",
        FLOW + "testCellularStopFromHeldPinKeepsThenClearsSession",
        FLOW + "testStarSavesFixedPinAndTogglesWithoutRenaming",
        FLOW + "testRecentPinSavesFixedLocationWithKeyboardVisible",
        FLOW + "testDarkAccessibilityFallbackPaused",
        FLOW + "testCollapsedRouteTrayReclaimsVisibleMapSpace",
        FLOW + "testPreparedRouteTrayCollapsesWithoutSeparatingShortcuts",
        FLOW + "testJoystickTrayCollapsesWithoutSeparatingShortcuts",
        FLOW + "testSpeedEditorContentDragKeepsScreenAndLeadingEdgeGoesBack",
        FLOW + "testSavedPinsCrossCutoffDuringPinchAndStayVisibleWhenRotated",
        FLOW + "testSolidAndGlassChangeRenderedMapControlPreview",
    ],
    "drive-speed": [
        FLOW + "testConfirmedRoutePlaybackTracksSelectedPaceAndResume",
        FLOW + "testRouteRestartsMovementClockAfterTimedStop",
        FLOW + "testJoystickUsesUsualSpeedsBetweenEditsAndRestarts",
        FLOW + "testSavedLegModeAndCustomSpeedsSurviveReopening",
        FLOW + "testDrawnRouteAndCustomLegSurviveRelaunch",
    ],
    "route-editing-directions": [
        FLOW + "testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle",
        FLOW + "testReviewAndJumpBeforeUpcomingTurn",
    ],
    "build111-compact": [
        FLOW + "testExtraAndUltraCompactReducePreviewSpacing",
        FLOW + "testWhereToSearchTextFollowsInterfaceSize",
        FLOW + "testMovementSpeedResetRestoresModeDefault",
        FLOW + "testMovingPauseResumeAndStop",
    ],
    "build111-legs": [
        FLOW + "testInlineNewLegDirectionsRecalculatesOnceAndPreservesSavedStops",
        FLOW + "testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle",
    ],
    "build111-jumps": [
        SEEK + "testPausedJumpWaitsForAcknowledgementAndKeepsDetailZoom",
        SEEK + "testBackwardJumpRefreshesChangedLeadAndRevealsEarlierPoint",
        SEEK + "testFailedJumpLeavesTheCameraWhereItWas",
        SEEK + "testJumpInOverviewKeepsFitAndReturnsToAcknowledgedPoint",
        SEEK + "testNewMapPanWinsOverAcknowledgedJump",
        FLOW + "testReviewAndJumpBeforeUpcomingTurn",
    ],
    "build111-presets": [
        FLOW + "testMinimizeSwitchComesBeforePresetAndAppearanceCardOpensAtOuterEdge",
        FLOW + "testMinimalMapRetainsActiveRouteStatusPauseAndStopAndRestoresTools",
        FLOW + "testCustomMinimizedMapPresetRetainsSelectedMapOptionsAfterRelaunch",
    ],
    "build111-vpn": [
        FLOW + "testBuiltInTunnelConnectRequiresConfirmation",
        FLOW + "testBuiltInVPNMapAndSettingsOpenTheSameServiceStatus",
        FLOW + "testDirectWiFiFixtureUsesVerifiedEndpointForTeleportAndClear",
        FLOW + "testDirectWiFiFixtureKeepsExternalPathWhenServiceIsUnavailable",
        FLOW + "testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress",
        FLOW + "testHeldLocationReopensUnverifiedUntilExplicitStop",
    ],
    "build111-tight-turns": [
        SEEK + "testTightTurnFixtureRecordsLowerSpeedReference",
        SEEK + "testTightTurnsAt45MPHWithFixedAndFollowingCamera",
        SEEK + "testTightTurnsAt90MPHWithFixedAndFollowingCamera",
    ],
    "build112-session-map": [
        FLOW + "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates",
        FLOW + "testMinimizedScaleLeadsFollowInNarrowMap",
        FLOW + "testFreshCellularTeleportExplainsWiFiBeforeStarting",
        FLOW + "testCellularStopFromHeldPinKeepsThenClearsSession",
        FLOW + "testUnconfirmedClearStopsLocallyAndOffersRetryWithoutRepeatAlert",
        FLOW + "testSavedRouteStartsFromPreviewAndReconnectsPaused",
        FLOW + "testFastMovementSpeedSweepPublishesIntermediateValuesInBothDirections",
        FLOW + "testMinimizeHelpIsSeparateAndOverviewOnlyWorksOnPreparedRoute",
        FLOW + "testSolidAndGlassChangeRenderedMapControlPreview",
    ],
    "regressions": [
        FLOW + "testFirstLaunchCanDeferSetupAndSaveASearchedPin",
        FLOW + "testMovingPauseResumeAndStop",
        FLOW + "testMovingMarkerUsagePickerRoundTrip",
        FLOW + "testIdleMarkerUsagePickerRoundTrip",
        FLOW + "testRepeatedPlaceSearchReusesProviderResponse",
        FLOW + "testSearchCancellationRejectsLateResults",
        FLOW + "testRouteJumpHintDismissesAfterPlacingMarker",
        FLOW + "testSelectedCustomPinRefreshesItsSavedAndRecentAddresses",
        "ElsepinBackupUITests/testUnreadableTripsBlockBothTripExportsButAllowSettings",
        TABS, LAUNCH,
    ],
}
KNOWN_TESTS = set().union(*map(set, FOCUSES.values()), {LEGACY_MAP_ZOOM})
BUILD111_DEADLINES = {
    "build111-compact": 720, "build111-legs": 540, "build111-jumps": 780,
    "build111-presets": 540, "build111-vpn": 660, "build111-tight-turns": 660,
}
TIGHT_TURN_CASES = {(25, "close", "fixed"), (85, "close", "fixed")} | {
    (mph, zoom, camera) for mph in (45, 90)
    for zoom in ("close", "wide") for camera in ("fixed", "follow")
}
TIGHT_TURN_TEST_SPEEDS = {
    SEEK + "testTightTurnFixtureRecordsLowerSpeedReference": {25, 85},
    SEEK + "testTightTurnsAt45MPHWithFixedAndFollowingCamera": {45},
    SEEK + "testTightTurnsAt90MPHWithFixedAndFollowingCamera": {90},
}
TIGHT_TURN_CONDITION = r"(25|85|45|90)-(close|wide)-(fixed|follow)"
TIGHT_TURN_ATTACHMENT = re.compile(r"tight-turn-measurement-" + TIGHT_TURN_CONDITION + r"(?=$|[_. -])")
TIGHT_TURN_CHUNK = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_TIGHT_TURN_CHUNK " + TIGHT_TURN_CONDITION
    + r" ([1-9][0-9]?)/([1-9][0-9]?) ([A-Za-z0-9+/=]{1,720})\s*$"
)
MAX_TIGHT_TURN_BYTES = 16_384
MAX_TIGHT_TURN_CHUNKS = (4 * ((MAX_TIGHT_TURN_BYTES + 2) // 3) + 719) // 720
PHASES = set("""
launch_requested launch_returned permissions_begin permissions_complete
banner_wait_begin banner_ready map_ready settings_requested settings_ready
appearance_requested appearance_ready library_requested library_ready
routes_requested routes_ready deleted_requested deleted_ready map_requested
map_returned restore_settings_requested restored_appearance restore_library_requested
restored_deleted back_requested routes_restored capture_begin capture_complete
teardown_begin teardown_capture_begin teardown_capture_complete terminate_begin teardown_complete
loading_visible map_usable settings_usable write_protected release_requested route_loaded
map_options_requested map_options_returned marker_held_tap_requested marker_held_tap_returned
marker_held_ready marker_moving_tap_requested marker_moving_tap_returned marker_moving_ready
map_options_done_requested map_options_done_returned
route_page_drag_returned
""".split())
FILES_PHASES = set("""
activate_requested activate_returned surface_ready browse_requested browse_returned
local_back_requested local_back_returned browse_back_requested browse_back_returned
destination_ready location_requested location_returned local_root_ready destination_unavailable
app_return_requested app_ready
""".split())
FILES_NAV = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_FILES_NAV surface=(files|picker) phase=([a-z_]+) "
    r"elapsed_seconds=(\d+(?:\.\d+)?)$"
)
ROUTE_PAGE = re.compile(r"(?<![A-Za-z0-9_])ELSEPIN_ROUTE_PAGE (\{.*\})$")
ROUTE_BOOLEANS = {"directions_exists", "directions_hittable", "search_exists",
                  "search_hittable", "search_page_selected", "directions_sheet"}
ROUTE_ARRAYS = {"viewport": 4, "window": 4, "directions": 4, "start": 2, "end": 2}
PHASE = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_UI_PHASE (native_tabs|startup_control|deferred_library|marker_paged|marker_active|marker_idle) ([a-z_]+) elapsed_seconds=(\d+(?:\.\d+)?)$"
)
MARKER_PICKER = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_MARKER_PICKER (stopped|moving) (before|after) "
    r"hittable=([01]) stopped=([01]) moving=([01]) held_preview=([01]) moving_preview=([01]) "
    r"center_x=(-?\d{1,4}\.\d{3}) center_y=(-?\d{1,4}\.\d{3}) "
    r"tap_x=(-?\d{1,4}\.\d{3}) tap_y=(-?\d{1,4}\.\d{3})$"
)
MARKER_AX = re.compile(r"(?<![A-Za-z0-9_])ELSEPIN_MARKER_AX (\{.*\})$")
MARKER_AX_BOOLEANS = {"target_exists", "target_selected", "other_exists", "other_selected",
                      "preview_exists", "preview_has_held_caption", "preview_has_moving_caption"}
MARKER_AX_COUNTS = {"picker_count", "preview_count"}
MARKER_AX_KEYS = {"journey", "target"} | MARKER_AX_BOOLEANS | MARKER_AX_COUNTS
MARKER_PREDICATE = re.compile(r"(?<![A-Za-z0-9_])ELSEPIN_MARKER_PREDICATE (\{.*\})$")
LAUNCH_ISSUE = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_LAUNCH_ISSUE "
    r"phase=(fixture|framework|terminate|measureStart|launch|measureStop|verify) "
    r"iteration=([0-9]) type=([0-9]{1,2}) "
    r"category=(app_process|native_launch_event|metric_collection|timeout|other)$"
)
MAP_ZOOM_CHECK = re.compile(
    r"(?<![A-Za-z0-9_])ELSEPIN_MAP_ZOOM workload=(empty|pins|route) phase=(setup|first|repeat) "
    r"check=(workload|near_target|near_request|near_camera|wide_target|wide_request|wide_camera|"
    r"visible_pins|finish_target|finish_request|process_sample) "
    r"min=(\d{1,8}) max=(\d{1,8}) observed=(\d{1,8}|invalid|unavailable) result=(pass|fail)$"
)
PREDICATE_KEYS = {"journey", "target", "result", "wait_start_ms", "wait_end_ms", "wait_ms",
                  "started_count", "completed_count", "in_flight", "count_capped", "samples_capped", "samples"}
PREDICATE_SAMPLE_KEYS = {"sequence", "start_ms", "selection_ms", "preview_ms", "end_ms",
                         "selected", "preview_evaluated", "preview_matches"}
TEST_RESULT = re.compile(
    r"^Test Case '-\[(?:Elsepin|Locus)ValidationUITests\.([A-Za-z0-9_]+) (test[A-Za-z0-9_]+)\]' "
    r"(passed|failed) \((\d+(?:\.\d+)?) seconds\)\.$"
)
METRIC_ALIASES = {
    "com.apple.dt.XCTMetric_Clock.time.monotonic": "clock_monotonic",
    "com.apple.dt.XCTMetric_CPU-com.n3mostudio.elsepin.validation.time": "app_cpu_time",
    "com.apple.dt.XCTMetric_Memory-com.n3mostudio.elsepin.validation.physical": "physical_memory_delta",
    "com.apple.dt.XCTMetric_Memory-com.n3mostudio.elsepin.validation.physical_absolute": "physical_memory_absolute",
    "com.apple.dt.XCTMetric_Memory-com.n3mostudio.elsepin.validation.physical_peak": "physical_memory_peak",
    "com.apple.dt.XCTMetric_ApplicationLaunch.duration": "application_launch",
    "com.apple.dt.XCTMetric_ApplicationLaunch-AppLaunch.duration": "application_launch",
}
# Older/newer Xcode identifiers may differ. A fixed framework display name is
# an alternative selector, never a string to forward. Unknown metrics are omitted.
METRIC_DISPLAY_ALIASES = {"Application Launch": "application_launch"}
APPLICATION_LAUNCH_IDENTIFIER = re.compile(
    r"com\.apple\.dt\.XCTMetric_ApplicationLaunch(?:-[A-Za-z0-9_-]{1,80})?\.duration"
)
APPLE_METRIC_IDENTIFIER = re.compile(r"com\.apple\.dt\.XCTMetric_[A-Za-z0-9][A-Za-z0-9_.-]*")

UNITS = {"s", "seconds", "ms", "kB", "MB", "bytes", "kI", "kC", "count", "hitches"}
NUMBER_FIELDS = {
    "points", "samples", "legacy_p50_us", "current_p50_us", "legacy_p95_us",
    "current_p95_us", "p50_us", "p95_us", "counted_provider_starts",
    "submitted_selections", "suggestion_selections", "iterations",
    "pins", "results", "batches_per_trial", "trials",
}
MAX_JSON_BYTES = 8 * 1024 * 1024


def emit(kind, payload):
    print(kind + " " + json.dumps(payload, sort_keys=True, allow_nan=False), flush=True)


def known_test(value):
    if not isinstance(value, str):
        return None
    value = value.removesuffix("()").removeprefix("ElsepinValidationUITests/").removeprefix("LocusValidationUITests/")
    if value in KNOWN_TESTS:
        return value
    matches = [test for test in KNOWN_TESTS if test.split("/")[-1] == value]
    return matches[0] if len(matches) == 1 else None


def number(value):
    return type(value) in (int, float) and abs(value) <= 1e15 and math.isfinite(value)


def failure_category(message):
    text = str(message).lower()
    if "time allowance" in text:
        return "test_time_allowance"
    if "snapshot" in text and ("timed out" in text or "timeout" in text):
        return "accessibility_snapshot_timeout"
    if "failed to launch" in text or "failed to install" in text:
        return "app_launch_or_install_failure"
    if "assert" in text or "xct" in text and "failed" in text:
        return "assertion_failure"
    if any(term in text for term in ("test runner", "unexpected exit", "crash", "testmanagerd")):
        return "runner_or_process_failure"
    return "other_failure"


def compiler_category(message):
    for phrase, category in (
        ("cannot find", "missing_symbol"),
        ("has no member", "missing_member"),
        ("cannot convert", "type_conversion"),
        ("missing argument", "missing_argument"),
        ("extra argument", "extra_argument"),
        ("actor-isolated", "actor_isolation"),
        ("sendable", "sendability"),
        ("does not conform", "protocol_conformance"),
        ("return", "return_type"),
        ("expected", "syntax"),
    ):
        if phrase in message.lower():
            return category
    return "compiler_error"


def unique_json_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate_key")
        result[key] = value
    return result


def marker_ax_payload(raw):
    if not isinstance(raw, str) or len(raw) > 2048:
        return None
    try:
        payload = json.loads(raw, object_pairs_hook=unique_json_object)
    except (ValueError, TypeError, RecursionError):
        return None
    if (not isinstance(payload, dict) or set(payload) != MARKER_AX_KEYS
            or type(payload["journey"]) is not str or payload["journey"] not in ("marker_active", "marker_idle", "marker_paged")
            or type(payload["target"]) is not str or payload["target"] not in ("held", "moving")
            or any(type(payload[key]) is not bool for key in MARKER_AX_BOOLEANS)
            or any(type(payload[key]) is not int or not 0 <= payload[key] <= 2 for key in MARKER_AX_COUNTS)
            or payload["target_selected"] and not payload["target_exists"]
            or payload["other_selected"] and not payload["other_exists"]
            or (payload["preview_has_held_caption"] or payload["preview_has_moving_caption"]) and not payload["preview_exists"]):
        return None
    return payload


def marker_predicate_payload(raw):
    if not isinstance(raw, str) or len(raw) > 8192:
        return None
    try:
        payload = json.loads(raw, object_pairs_hook=unique_json_object)
    except (ValueError, TypeError, RecursionError):
        return None
    if (not isinstance(payload, dict) or set(payload) != PREDICATE_KEYS
            or type(payload["journey"]) is not str or payload["journey"] not in ("marker_active", "marker_idle", "marker_paged")
            or type(payload["target"]) is not str or payload["target"] not in ("held", "moving")
            or type(payload["result"]) is not str or payload["result"] not in (
                "completed", "timed_out", "incorrect_order", "inverted_fulfillment", "interrupted", "other")
            or any(type(payload[key]) is not bool for key in ("count_capped", "samples_capped"))
            or any(type(payload[key]) is not int or not 0 <= payload[key] <= 1_200_000
                   for key in ("wait_start_ms", "wait_end_ms", "wait_ms"))
            or payload["wait_end_ms"] - payload["wait_start_ms"] != payload["wait_ms"]
            or any(type(payload[key]) is not int or not 0 <= payload[key] <= 65_535
                   for key in ("started_count", "completed_count", "in_flight"))
            or payload["started_count"] - payload["completed_count"] != payload["in_flight"]
            or payload["count_capped"] and payload["started_count"] != 65_535
            or payload["samples_capped"] != (payload["completed_count"] > 16)
            or not isinstance(payload["samples"], list)
            or len(payload["samples"]) != min(payload["completed_count"], 16)):
        return None
    previous_sequence = 0
    for sample in payload["samples"]:
        if (not isinstance(sample, dict) or set(sample) != PREDICATE_SAMPLE_KEYS
                or type(sample["sequence"]) is not int
                or not previous_sequence < sample["sequence"] <= payload["started_count"]
                or any(type(sample[key]) is not int or not 0 <= sample[key] <= 1_200_000
                       for key in ("start_ms", "selection_ms", "preview_ms", "end_ms"))
                or sample["end_ms"] - sample["start_ms"] != sample["selection_ms"] + sample["preview_ms"]
                or any(type(sample[key]) is not bool for key in ("selected", "preview_evaluated", "preview_matches"))
                or sample["preview_evaluated"] != sample["selected"]
                or not sample["selected"] and (sample["preview_matches"] or sample["preview_ms"] != 0)):
            return None
        previous_sequence = sample["sequence"]
    return payload


def tight_turn_payload(raw):
    """Allow only bounded numerical series and fixed simulator fixture labels."""
    if len(raw) > MAX_TIGHT_TURN_BYTES:
        return None
    try:
        payload = json.loads(raw, object_pairs_hook=unique_json_object)
    except (ValueError, TypeError, RecursionError):
        return None
    if not isinstance(payload, dict) or set(payload) != {"mph", "zoom", "camera", "write", "map"}:
        return None
    if (type(payload["mph"]) is not int or type(payload["zoom"]) is not str
            or type(payload["camera"]) is not str
            or (payload["mph"], payload["zoom"], payload["camera"]) not in TIGHT_TURN_CASES):
        return None
    write_ranges = [(0, 35_000), (0, 5_000), (0, 5_000), (0, 5_000), (0, 5_000),
                    (0, 64), (0, 64), (0, 1), (0, 5_000), (25, 90), (0, 1)]
    map_ranges = [(0, 35_000), (0, 5_000), (-20_000, 20_000), (-20_000, 20_000),
                  (0, 10_000), (0, 10_000), (-360, 360), (0, 1)]
    for name, ranges in (("write", write_ranges), ("map", map_ranges)):
        rows = payload[name]
        minimum = 5 if name == "write" else 2
        if not isinstance(rows, list) or not minimum <= len(rows) <= 120:
            return None
        for row in rows:
            if (not isinstance(row, list) or len(row) != len(ranges)
                    or any(type(value) is not int or not low <= value <= high
                           for value, (low, high) in zip(row, ranges))):
                return None
        if any(first[0] > second[0] for first, second in zip(rows, rows[1:])):
            return None
    if any(row[2] < row[1] or row[5] > row[6] or row[9] != payload["mph"] or row[10]
           for row in payload["write"]):
        return None
    if any(row[7] != (payload["camera"] == "follow") for row in payload["map"]):
        return None
    zoom = statistics.median(row[5] for row in payload["map"])
    if (payload["zoom"] == "close" and not 100 <= zoom <= 1_000
            or payload["zoom"] == "wide" and not 2_000 <= zoom <= 10_000):
        return None
    return payload


def tight_turn_summary(payload):
    writes, viewports = payload["write"], payload["map"]
    elapsed = (writes[-1][0] - writes[0][0]) / 1000
    travelled = writes[-1][2] - writes[0][2]
    return {
        "acknowledged_samples": len(writes),
        "viewport_samples": len(viewports),
        "achieved_mph": round(travelled / elapsed / 0.44704, 2) if elapsed > 0 else None,
        "median_ack_interval_ms": statistics.median(row[3] for row in writes),
        "max_ack_interval_ms": max(row[3] for row in writes),
        "max_write_latency_ms": max(row[4] for row in writes),
        "max_chord_error_metres": max(row[8] for row in writes),
        "samples_spanning_multiple_turns": sum(row[5] >= 2 for row in writes),
        "max_marker_center_offset_metres": max(row[4] for row in viewports),
        "median_zoom_metres": statistics.median(row[5] for row in viewports),
    }


def safe_log_records(lines):
    """Never forward raw diagnostics; source paths must belong to this checkout."""
    result = deque(maxlen=200)
    for line in lines:
        line = line.strip()
        seek_camera = SEEK_CAMERA.search(line)
        if seek_camera:
            checkpoint, outcome, settled, latest = seek_camera.groups()
            reads = [None if reading == "unavailable" else [int(value) for value in reading.split(",")]
                     for reading in (settled, latest)]
            if all(values is None or (values[0] <= 100_000 and max(values[1:]) <= 50_000_000) for values in reads):
                result.append(("UI_SEEK_CAMERA", {"checkpoint": checkpoint, "result": outcome,
                    "settled": dict(zip(SEEK_CAMERA_FIELDS, reads[0])) if reads[0] is not None else None,
                    "latest": dict(zip(SEEK_CAMERA_FIELDS, reads[1])) if reads[1] is not None else None}))
        launch_issue = LAUNCH_ISSUE.search(line)
        if launch_issue:
            phase, iteration, issue_type, category = launch_issue.groups()
            result.append(("UI_LAUNCH_ISSUE", {
                "phase": phase, "iteration": int(iteration), "issue_type": int(issue_type), "category": category,
            }))
            continue
        zoom_check = MAP_ZOOM_CHECK.search(line)
        if zoom_check:
            workload, phase, check, minimum, maximum, observed, outcome = zoom_check.groups()
            bounds = [int(minimum), int(maximum)]
            if observed.isdecimal():
                observed = int(observed)
            if 0 <= bounds[0] <= bounds[1] <= 50_000_000 and (
                not isinstance(observed, int) or 0 <= observed <= 50_000_000
            ):
                result.append(("UI_MAP_ZOOM", {
                    "workload": workload, "phase": phase, "check": check, "expected": bounds,
                    "observed": observed, "result": outcome,
                }))
            continue
        marker_predicate = MARKER_PREDICATE.search(line)
        if marker_predicate:
            payload = marker_predicate_payload(marker_predicate[1])
            if payload is not None:
                result.append(("UI_MARKER_PREDICATE", payload))
            continue
        marker_ax = MARKER_AX.search(line)
        if marker_ax:
            payload = marker_ax_payload(marker_ax[1])
            if payload is not None:
                result.append(("UI_MARKER_AX", payload))
            continue
        files = FILES_NAV.search(line)
        if files:
            elapsed = float(files[3])
            if files[2] in FILES_PHASES and number(elapsed) and 0 <= elapsed <= 1200:
                result.append(("UI_FILES_NAV", {"surface": files[1], "phase": files[2],
                                                "elapsed_seconds": elapsed}))
            continue
        route = ROUTE_PAGE.search(line)
        if route:
            try:
                payload = json.loads(route[1]) if len(route[1]) <= 4096 else None
                keys = {"phase", "elapsed_seconds"} | ROUTE_BOOLEANS | ROUTE_ARRAYS.keys()
                if (not isinstance(payload, dict) or set(payload) != keys
                        or payload["phase"] not in ("before_drag", "after_wait")
                        or not number(payload["elapsed_seconds"])
                        or not 0 <= payload["elapsed_seconds"] <= 1200
                        or any(type(payload[key]) is not bool for key in ROUTE_BOOLEANS)
                        or any(not isinstance(payload[key], list) or len(payload[key]) != size
                               or any(not number(value) or abs(value) > 4096 for value in payload[key])
                               for key, size in ROUTE_ARRAYS.items())):
                    continue
                result.append(("UI_ROUTE_PAGE", payload))
            except (ValueError, TypeError):
                pass
            continue
        marker = MARKER_PICKER.search(line)
        if marker:
            coordinates = [float(marker[i]) for i in range(8, 12)]
            if all(number(value) and abs(value) <= 1000 for value in coordinates):
                payload = {"direction": marker[1], "phase": marker[2]}
                payload.update(zip(("hittable", "stopped", "moving", "held_preview", "moving_preview"),
                                   (marker[i] == "1" for i in range(3, 8))))
                payload.update(zip(("center_x", "center_y", "tap_x", "tap_y"), coordinates))
                result.append(("UI_MARKER_PICKER", payload))
            continue
        match = PHASE.search(line)
        if match and match[2] in PHASES:
            elapsed = float(match[3])
            if number(elapsed):
                result.append(("UI_PHASE", {"journey": match[1], "phase": match[2],
                                            "elapsed_seconds": elapsed}))
            continue
        assertion = re.search(
            r"(Elsepin(?:Flow|Backup|Performance|RouteSeek)UITests\.swift):(\d{1,6}): error: "
            r"-\[(?:Elsepin|Locus)ValidationUITests\.([A-Za-z0-9_]+) (test[A-Za-z0-9_]+)\] : (.*)$", line
        )
        if assertion:
            test = known_test(assertion[3] + "/" + assertion[4])
            source_line = int(assertion[2])
            if test and source_line > 0 and assertion[1] == assertion[3] + ".swift":
                result.append(("UI_ASSERTION", {
                    "test": test, "source": "Validation/UITests/" + assertion[1],
                    "line": source_line, "category": failure_category(assertion[5]),
                }))
            continue
        diagnostic = re.match(r"^(.*?\.swift):(\d{1,6}):(\d{1,6}): error: (.+)$", line)
        if diagnostic:
            # Forward a source path only when it resolves to a file in this public
            # checkout. Never retain arbitrary compiler text or source excerpts.
            payload = {"category": compiler_category(diagnostic[4]),
                       "line": int(diagnostic[2]), "column": int(diagnostic[3])}
            try:
                root = Path(__file__).resolve().parents[1]
                source = Path(diagnostic[1]).resolve()
                relative = source.relative_to(root).as_posix()
                if source.is_file() and relative.split("/")[0] in {"Elsepin", "Shared", "Tests", "Validation"}:
                    payload["source"] = relative
            except (OSError, ValueError):
                pass
            result.append(("SWIFT_COMPILE_ERROR", payload))
            continue
        counts = re.match(r"^Executed (\d{1,9}) tests, with (\d{1,9}) failures\b", line)
        if counts:
            result.append(("SWIFT_COUNTS", {"executed": int(counts[1]), "failed": int(counts[2])}))
            continue
        match = TEST_RESULT.fullmatch(line)
        if match:
            test = known_test(match[1] + "/" + match[2])
            seconds = float(match[4])
            if test and number(seconds):
                result.append(("UI_TEST", {"test": test, "result": match[3],
                                           "total_test_seconds": seconds}))
            continue
        if line.startswith(("RESPONSIVENESS_BENCHMARK checkpoint ", "PLACE_SEARCH_CACHE ", "SAVED_SEARCH_BENCH ")):
            fields = {}
            for key, raw in re.findall(r"([a-z0-9_]+)=([+-]?\d+(?:\.\d+)?)\b", line):
                value = float(raw)
                if key in NUMBER_FIELDS and number(value):
                    fields[key] = value
            if line.startswith("SAVED_SEARCH_BENCH "):
                label_match = re.match(r"^SAVED_SEARCH_BENCH (query|naming|naming_same_latitude)\b", line)
                if not label_match:
                    continue
                fields["scenario"] = label_match[1]
                for key, raw in re.findall(r"([a-z0-9_]+)=(\[[^\]]*\])", line):
                    if key not in {"original_ms", "prepared_ms", "latitude_filter_ms"}:
                        continue
                    try:
                        values = json.loads(raw)
                    except ValueError:
                        continue
                    if isinstance(values, list) and 1 <= len(values) <= 50 and all(map(number, values)):
                        fields[key] = values
            if fields:
                label = ("CHECKPOINT_BENCHMARK" if line.startswith("RESPONSIVENESS_") else
                         "SAVED_SEARCH_BENCHMARK" if line.startswith("SAVED_SEARCH_") else "SEARCH_CACHE")
                result.append((label, fields))
    return list(result)


def selected_metric_tests(payload, selected):
    if not isinstance(payload, list):
        return
    for test in payload[:30]:
        if isinstance(test, dict) and (name := known_test(test.get("testIdentifier"))) in selected:
            yield name, test


def metric_records(payload, selected):
    """Project only test IDs, Apple metric IDs, known units and numeric samples."""
    records = []
    for name, test in selected_metric_tests(payload, selected):
        runs = test.get("testRuns")
        if not isinstance(runs, list):
            continue
        for index, run in enumerate(runs[:4]):
            if not isinstance(run, dict) or not isinstance(run.get("metrics"), list):
                continue
            for metric in run["metrics"][:32]:
                if not isinstance(metric, dict):
                    continue
                identifier = metric.get("identifier")
                alias = METRIC_ALIASES.get(identifier) if isinstance(identifier, str) else None
                launch_identifier = (
                    name == LAUNCH and isinstance(identifier, str)
                    and APPLICATION_LAUNCH_IDENTIFIER.fullmatch(identifier) is not None
                )
                if alias is None and launch_identifier:
                    alias = "application_launch_family_duration"
                if alias == "clock_monotonic" and name == LAUNCH:
                    alias = "launch_request_to_ready_clock"
                display_name = metric.get("displayName")
                if alias is None and name == LAUNCH and isinstance(display_name, str):
                    alias = METRIC_DISPLAY_ALIASES.get(display_name)
                if alias == "application_launch" and name != LAUNCH:
                    continue
                unit = metric.get("unitOfMeasurement")
                values = metric.get("measurements")
                if (alias is None
                        or not isinstance(unit, str) or unit not in UNITS or not isinstance(values, list)
                        or not 1 <= len(values) <= 10000 or not all(map(number, values))):
                    continue
                record = {
                    "test": name, "run_index": index, "metric": alias, "unit": unit,
                    "sample_count": len(values), "samples": values[:50],
                    "samples_truncated": len(values) > 50,
                    "mean": statistics.fmean(values), "median": statistics.median(values),
                    "minimum": min(values), "maximum": max(values),
                }
                if launch_identifier:
                    record["framework_identifier"] = identifier
                records.append(record)
    return records


def launch_metric_shape(payload):
    """Explain the launch projection without exposing unknown strings or sample values."""
    shape = {
        "test_record_count": len(payload) if isinstance(payload, list) else None,
        "launch_run_counts": [], "launch_metric_counts": [], "metrics": [],
    }
    for _, test in selected_metric_tests(payload, {LAUNCH}):
        runs = test.get("testRuns")
        shape["launch_run_counts"].append(len(runs) if isinstance(runs, list) else None)
        if not isinstance(runs, list):
            continue
        for run in runs[:4]:
            metrics = run.get("metrics") if isinstance(run, dict) else None
            shape["launch_metric_counts"].append(len(metrics) if isinstance(metrics, list) else None)
            if not isinstance(metrics, list):
                continue
            for metric in metrics[:16 - len(shape["metrics"])]:
                if not isinstance(metric, dict):
                    shape["metrics"].append({"metric_object": False})
                    continue
                identifier = metric.get("identifier")
                unit = metric.get("unitOfMeasurement")
                values = metric.get("measurements")
                shape["metrics"].append({
                    "framework_identifier": identifier if isinstance(identifier, str) and len(identifier) <= 180
                    and APPLE_METRIC_IDENTIFIER.fullmatch(identifier) else None,
                    "display_name_matches": metric.get("displayName") == "Application Launch",
                    "unit": unit if isinstance(unit, str) and unit in UNITS else None,
                    "unit_present": "unitOfMeasurement" in metric,
                    "sample_count": len(values) if isinstance(values, list) else None,
                    "positive_sample_count": sum(number(value) and value > 0 for value in values)
                    if isinstance(values, list) and len(values) <= 10000 else None,
                })
    return shape


def timing_requirements_complete(selected, records, required):
    return all(
        any(r["test"] == test and r["metric"] in aliases
            and r["unit"] in {"s", "seconds", "ms"} and r["sample_count"] >= 3
            and number(r["minimum"]) and r["minimum"] > 0 for r in records)
        for test, aliases in required.items() if test in selected
    )


def numeric_metrics_complete(selected, records):
    """Native event availability stays strict and separate from the launch-call clock."""
    return timing_requirements_complete(selected, records, {
        LAUNCH: {"application_launch", "application_launch_family_duration"},
        TABS: {"clock_monotonic"},
    })


def required_metrics_complete(selected, records):
    """Require actual launch-call samples; never substitute whole-test duration."""
    return timing_requirements_complete(selected, records, {
        LAUNCH: {"launch_request_to_ready_clock"}, TABS: {"clock_monotonic"},
    })


def summary_counts(payload):
    if not isinstance(payload, dict):
        return None
    values = tuple(payload.get(k) for k in ("passedTests", "failedTests", "skippedTests"))
    return values if all(type(v) is int and v >= 0 for v in values) else None


def read_json(path):
    if not path.is_file() or path.stat().st_size > MAX_JSON_BYTES:
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, ValueError):
        return None


def xcresult_json(bundle, command, output, *, test_id=None, timeout=None):
    args = ["xcrun", "xcresulttool", "get", "test-results", command,
            "--path", str(bundle), "--compact"]
    if test_id is not None:
        args.extend(["--test-id", test_id])
    try:
        result = subprocess.run(
            args, capture_output=True, timeout=timeout or (45 if test_id is not None else 90), check=False,
        )
        if result.returncode != 0 or len(result.stdout) > MAX_JSON_BYTES:
            return None
        payload = json.loads(result.stdout)
        output.write_bytes(result.stdout)  # runner-local only; not uploaded
        return payload
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def read_tight_turn_attachments(directory):
    """Read only the synthetic measurement attachments named for the selected tests."""
    measurements, conflicts, rejected = {}, set(), set()
    manifest = read_json(directory / "manifest.json")
    if not isinstance(manifest, list):
        return measurements, conflicts, rejected, "invalid_manifest"
    selected_records = named_attachments = 0
    for record in manifest:
        if not isinstance(record, dict):
            continue
        identifier = record.get("testIdentifier")
        test = known_test(identifier)
        if test not in TIGHT_TURN_TEST_SPEEDS:
            url = record.get("testIdentifierURL")
            if isinstance(url, str) and url.startswith("test://com.apple.xcode/"):
                suffix = url.removeprefix("test://com.apple.xcode/")
                if "/ElsepinValidationUITests/" in suffix:
                    test = known_test(suffix.split("/ElsepinValidationUITests/", 1)[1])
        speeds = TIGHT_TURN_TEST_SPEEDS.get(test)
        attachments = record.get("attachments")
        if not speeds or not isinstance(attachments, list):
            continue
        selected_records += 1
        for attachment in attachments:
            if not isinstance(attachment, dict):
                continue
            match = next((match for field in ("suggestedHumanReadableName", "exportedFileName")
                          if isinstance(value := attachment.get(field), str)
                          and (match := TIGHT_TURN_ATTACHMENT.match(value))), None)
            if not match:
                continue
            named_attachments += 1
            mph, zoom, camera = int(match[1]), match[2], match[3]
            key = mph, zoom, camera
            if key not in TIGHT_TURN_CASES:
                continue
            if mph not in speeds:
                rejected.add(key)
                continue
            filename = attachment.get("exportedFileName")
            if (not isinstance(filename, str) or not filename or filename in {".", ".."}
                    or any(character in filename for character in "/\\:\0")):
                rejected.add(key)
                continue
            path = directory / filename
            try:
                payload = (tight_turn_payload(path.read_bytes())
                           if path.is_file() and not path.is_symlink() and path.stat().st_size <= MAX_TIGHT_TURN_BYTES
                           else None)
            except OSError:
                payload = None
            if payload is None or (payload["mph"], payload["zoom"], payload["camera"]) != key:
                rejected.add(key)
            elif key in measurements and measurements[key] != payload:
                conflicts.add(key)
            else:
                measurements[key] = payload
    status = "exported" if named_attachments else "no_named_attachments" if selected_records else "no_selected_tests"
    return measurements, conflicts, rejected, status


def tight_turn_attachments(bundle):
    if not bundle.is_dir():
        return {}, set(), set(), "missing_bundle"
    try:
        with tempfile.TemporaryDirectory(dir=bundle.parent, prefix=".tight-turn-attachments-") as temp:
            attachments = Path(temp) / "attachments"
            result = subprocess.run(
                ["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle),
                 "--output-path", str(attachments)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=90, check=False,
            )
            if result.returncode == 0:
                return read_tight_turn_attachments(attachments)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return {}, set(), set(), "export_failed"


def tight_turn_log_records(path):
    """Reassemble only the explicitly framed synthetic evidence from the local XCTest log."""
    records, conflicts = {}, set()
    if not path.is_file():
        return {}, conflicts
    with path.open(encoding="utf-8", errors="replace") as log:
        for line in log:
            match = TIGHT_TURN_CHUNK.search(line)
            if not match:
                continue
            key = int(match[1]), match[2], match[3]
            index, total, chunk = int(match[4]), int(match[5]), match[6]
            if key not in TIGHT_TURN_CASES or not 1 <= index <= total <= MAX_TIGHT_TURN_CHUNKS:
                continue
            if index < total and (len(chunk) != 720 or "=" in chunk):
                continue
            announced_total, chunks = records.setdefault(key, (total, {}))
            if announced_total != total or chunks.setdefault(index, chunk) != chunk:
                conflicts.add(key)
    measurements = {}
    for key, (total, chunks) in records.items():
        if key in conflicts or len(chunks) != total:
            continue
        try:
            raw = base64.b64decode("".join(chunks[index] for index in range(1, total + 1)), validate=True)
        except ValueError:
            continue
        payload = tight_turn_payload(raw)
        if payload is not None and (payload["mph"], payload["zoom"], payload["camera"]) == key:
            measurements[key] = payload
    return measurements, conflicts


def run_ui(directory, focus):
    selected = FOCUSES[focus]
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "selection.json").write_text(json.dumps(selected), encoding="utf-8")
    command = [
        "xcodebuild", "-project", "ElsepinValidation.xcodeproj", "-scheme", "Elsepin",
        "-configuration", "Release", "-destination",
        "platform=iOS Simulator,id=" + os.environ["VALIDATION_SIMULATOR"],
        "-derivedDataPath", ".build/simulator-validation", "-resultBundlePath",
        str(directory / "tests.xcresult"), "-parallel-testing-enabled", "NO",
        "-test-timeouts-enabled", "YES",
        "-default-test-execution-time-allowance", "240" if focus in ("startup", "build111-tight-turns") else "180",
        "-maximum-test-execution-time-allowance", "900" if focus == "selective-backup" else "240",
    ]
    command += ["-only-testing:ElsepinValidationUITests/" + test for test in selected]
    command += ["CODE_SIGNING_ALLOWED=NO", "test-without-building"]
    outcome = {"exit_code": 1, "timed_out": False}
    with (directory / "xcode.log").open("wb") as log:
        try:
            process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                       start_new_session=True)

            def retain_and_report():
                emitted = 0
                try:
                    for raw in iter(process.stdout.readline, b""):
                        log.write(raw)
                        log.flush()
                        if emitted < 200:
                            for kind, payload in safe_log_records([raw.decode("utf-8", errors="replace")]):
                                emit(kind, payload)
                                emitted += 1
                except (OSError, ValueError):
                    pass  # A timed-out process may leave a closing pipe.

            reader = threading.Thread(target=retain_and_report, daemon=True)
            reader.start()
            try:
                outcome["exit_code"] = process.wait(timeout=BUILD111_DEADLINES.get(focus, 480 if focus == "startup" else 1200))
            except subprocess.TimeoutExpired:
                outcome["timed_out"] = True
                outcome["exit_code"] = 124
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    process.wait(timeout=20)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    process.wait(timeout=20)
            finally:
                reader.join(timeout=5)
        except OSError:
            outcome["launch_failed"] = True
        finally:
            (directory / "exit.json").write_text(json.dumps(outcome), encoding="utf-8")
    emit("UI_PROCESS", outcome)
    return 0 if outcome["exit_code"] == 0 else 1


def tight_turn_key(payload):
    return {key: payload[key] for key in ("mph", "zoom", "camera")}


def report(directory, focus):
    selected = FOCUSES[focus]
    log_path = directory / "xcode.log"
    zoom_results = {test: set() for test in MAP_ZOOM} if focus == "map-zoom" else {}
    build111_results = {test: set() for test in selected} if focus in BUILD111_DEADLINES else {}
    bundle = directory / "tests.xcresult"
    if log_path.is_file():
        with log_path.open(encoding="utf-8", errors="replace") as log:
            for kind, payload in safe_log_records(log):
                emit(kind, payload)
                if kind == "UI_TEST" and payload["test"] in zoom_results:
                    zoom_results[payload["test"]].add(payload["result"])
                if kind == "UI_TEST" and payload["test"] in build111_results:
                    build111_results[payload["test"]].add(payload["result"])
    all_zoom_cases_passed = all(statuses == {"passed"} for statuses in zoom_results.values())
    if zoom_results:
        emit("UI_MAP_ZOOM_CASES", {test: sorted(results) for test, results in zoom_results.items()})
    if build111_results:
        emit("UI_BUILD111_CASES", {test: sorted(results) for test, results in build111_results.items()})
    turns_ok = True
    if focus == "build111-tight-turns":
        measurements, conflicts, rejected, export_status = tight_turn_attachments(bundle)
        attachment_count = len(measurements)
        logged, log_conflicts = tight_turn_log_records(log_path)
        conflicts |= log_conflicts
        for key, payload in logged.items():
            if measurements.setdefault(key, payload) != payload:
                conflicts.add(key)
        valid_cases = measurements.keys() - conflicts - rejected
        cases = []
        for key in sorted(valid_cases):
            payload = measurements[key]
            summary = tight_turn_summary(payload)
            emit("UI_TIGHT_TURN_SUMMARY", {**tight_turn_key(payload), **summary})
            cases.append({**payload, "summary": summary})
        missing = sorted(TIGHT_TURN_CASES - valid_cases)
        turns_ok = not missing
        if directory.is_dir():
            evidence = {
                "fixture": "synthetic_simulator",
                "frame_presentation_measured": False,
                "write_columns": ["elapsed_ms", "from_metres", "to_metres", "interval_ms", "latency_ms",
                                  "intermediate_turns", "examined_vertices", "truncated", "chord_error_metres",
                                  "cruise_mph", "smooth"],
                "map_columns": ["elapsed_ms", "confirmed_metres", "marker_x_points", "marker_y_points",
                                "center_offset_metres", "zoom_metres", "heading_degrees", "following"],
                "missing_cases": missing, "conflicting_cases": sorted(conflicts), "rejected_cases": sorted(rejected),
                "attachment_export": export_status, "attachment_cases": attachment_count,
                "logged_cases": len(logged), "cases": cases,
            }
            source = os.environ.get("GITHUB_SHA", "")
            if re.fullmatch(r"[0-9a-f]{40}", source):
                evidence["source"] = source
            (directory / "tight-turn-measurements.json").write_text(
                json.dumps(evidence, indent=2, sort_keys=True, allow_nan=False) + "\n", encoding="utf-8")
        emit("UI_TIGHT_TURN_CASES", {"observed": len(cases), "expected": len(TIGHT_TURN_CASES), "missing": missing,
                                    "attachment_export": export_status, "attachment_cases": attachment_count,
                                    "logged_cases": len(logged)})
    outcome = read_json(directory / "exit.json")
    if isinstance(outcome, dict):
        emit("UI_PROCESS", {k: outcome[k] for k in ("exit_code", "timed_out", "launch_failed")
                            if k in outcome and type(outcome[k]) in (int, bool)})
    else:
        emit("UI_PROCESS", {"completion_record_missing": True})
    summary_options = {"timeout": 45} if build111_results else {}
    summary = (xcresult_json(bundle, "summary", directory / "summary.json", **summary_options)
               if bundle.is_dir() else None)
    counts = summary_counts(summary)
    emit("UI_COUNTS", {"passed_failed_skipped": counts, "expected": len(selected)})
    if isinstance(summary, dict) and isinstance(summary.get("testFailures"), list):
        for failure in summary["testFailures"][:20]:
            if isinstance(failure, dict):
                emit("UI_FAILURE", {
                    "test": (known_test(failure.get("testIdentifierString"))
                             or known_test(failure.get("testName")) or "unknown_selected_test"),
                    "category": failure_category(failure.get("failureText", "")),
                })
    raw_metrics = (xcresult_json(bundle, "metrics", directory / "metrics.json")
                   if bundle.is_dir() and not build111_results else None)
    metrics = metric_records(raw_metrics, selected)
    if LAUNCH in selected and (
        not numeric_metrics_complete([LAUNCH], metrics) or not required_metrics_complete([LAUNCH], metrics)
    ):
        emit("UI_LAUNCH_METRIC_SHAPE", {"source": "all_tests", **launch_metric_shape(raw_metrics)})
        if bundle.is_dir():
            targeted = xcresult_json(bundle, "metrics", directory / "launch-metrics.json", test_id=LAUNCH + "()")
            emit("UI_LAUNCH_METRIC_SHAPE", {"source": "launch_test_id", **launch_metric_shape(targeted)})
            metrics.extend(dict(metric, source="launch_test_id") for metric in metric_records(targeted, [LAUNCH]))
    for metric in metrics:
        emit("UI_METRIC", metric)
    metrics_ok = required_metrics_complete(selected, metrics)
    if LAUNCH in selected:
        emit("UI_NATIVE_LAUNCH_METRICS", {
            "native_event_samples_complete": numeric_metrics_complete([LAUNCH], metrics),
            "required_measurement": "launch_request_to_ready_clock_including_automation",
            "production_cold_launch": False,
        })
    emit("UI_METRICS_COMPLETE", {"required_numeric_metrics_present": metrics_ok})
    passed = counts == (len(selected), 0, 0) and isinstance(outcome, dict) and outcome.get("exit_code") == 0
    return 0 if passed and metrics_ok and all_zoom_cases_passed and turns_ok else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("run", "report", "swift-log"))
    parser.add_argument("--directory", type=Path)
    parser.add_argument("--focus", choices=tuple(FOCUSES), default="navigation")
    parser.add_argument("--log", type=Path)
    args = parser.parse_args()
    if args.mode == "swift-log":
        if not args.log or not args.log.is_file():
            return 1
        with args.log.open(encoding="utf-8", errors="replace") as file:
            for kind, payload in safe_log_records(file):
                emit(kind, payload)
        return 0
    if args.directory is None:
        parser.error("--directory is required for run and report")
    return run_ui(args.directory, args.focus) if args.mode == "run" else report(args.directory, args.focus)


if __name__ == "__main__":
    sys.exit(main())
