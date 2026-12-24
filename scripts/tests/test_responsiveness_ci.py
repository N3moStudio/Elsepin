import base64
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "responsiveness_ci.py"
SPEC = importlib.util.spec_from_file_location("responsiveness_ci", SCRIPT)
ci = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ci)


class ResponsivenessRunTests(unittest.TestCase):
    def test_xcodebuild_uses_focused_selections_and_time_allowances(self):
        selected_by_focus = {}
        for focus, default, maximum, process_timeout in (
            ("startup", "240", "240", 480),
            ("navigation", "180", "240", 1200),
            ("performance", "180", "240", 1200),
            ("map-zoom", "180", "240", 1200),
            ("final-recheck", "180", "240", 1200),
            ("marker-recheck", "180", "240", 1200),
            ("map-options-preservation", "180", "240", 1200),
            ("data-regressions", "180", "240", 1200),
            ("regressions", "180", "240", 1200),
            ("selective-backup", "180", "900", 1200),
            ("drive-speed", "180", "240", 1200),
            ("route-editing-directions", "180", "240", 1200),
            ("build111-compact", "180", "240", 720),
            ("build111-legs", "180", "240", 540),
            ("build111-jumps", "180", "240", 780),
            ("build111-presets", "180", "240", 540),
            ("build111-vpn", "180", "240", 660),
            ("build111-tight-turns", "240", "240", 660),
        ):
            with self.subTest(focus=focus), tempfile.TemporaryDirectory() as temp:
                with (patch.dict(os.environ, {"VALIDATION_SIMULATOR": "disposable-device"}),
                      patch.object(ci.subprocess, "Popen") as popen,
                      redirect_stdout(io.StringIO())):
                    process = popen.return_value
                    process.stdout = io.BytesIO()
                    process.wait.return_value = 0
                    self.assertEqual(ci.run_ui(Path(temp), focus), 0)
                    process.wait.assert_called_once_with(timeout=process_timeout)

                command = popen.call_args.args[0]
                for flag, value in (
                    ("-test-timeouts-enabled", "YES"),
                    ("-default-test-execution-time-allowance", default),
                    ("-maximum-test-execution-time-allowance", maximum),
                ):
                    self.assertEqual(command[command.index(flag) + 1], value)
                prefix = "-only-testing:ElsepinValidationUITests/"
                selected_by_focus[focus] = [
                    argument.removeprefix(prefix) for argument in command if argument.startswith(prefix)
                ]

        self.assertEqual(selected_by_focus["selective-backup"], [
            "ElsepinBackupUITests/testSettingsExportFileSelectiveImportAndRelaunch",
        ])
        self.assertEqual(selected_by_focus["drive-speed"], [
            ci.FLOW + "testConfirmedRoutePlaybackTracksSelectedPaceAndResume",
            ci.FLOW + "testRouteRestartsMovementClockAfterTimedStop",
            ci.FLOW + "testJoystickUsesUsualSpeedsBetweenEditsAndRestarts",
            ci.FLOW + "testSavedLegModeAndCustomSpeedsSurviveReopening",
            ci.FLOW + "testDrawnRouteAndCustomLegSurviveRelaunch",
        ])
        self.assertEqual(selected_by_focus["route-editing-directions"], [
            ci.FLOW + "testReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle",
            ci.FLOW + "testReviewAndJumpBeforeUpcomingTurn",
        ])
        self.assertEqual(selected_by_focus["startup"], [ci.STARTUP])
        self.assertEqual(selected_by_focus["build111-vpn"], ci.FOCUSES["development-tunnel-settings"])
        self.assertEqual(len(selected_by_focus["build111-jumps"]), 6)
        self.assertEqual(len(selected_by_focus["build111-tight-turns"]), 3)
        self.assertEqual(selected_by_focus["navigation"], [ci.NATIVE, ci.LOADING])
        self.assertEqual(selected_by_focus["performance"], [ci.TABS, ci.LAUNCH])
        self.assertEqual(selected_by_focus["map-zoom"], [
            ci.PERF + "testFirstAndRepeatProductionMapZoomEmpty",
            ci.PERF + "testFirstAndRepeatProductionMapZoomPins",
            ci.PERF + "testFirstAndRepeatProductionMapZoomRoute",
        ])
        self.assertEqual(selected_by_focus["map-options-preservation"], [ci.MAP_OPTIONS])
        self.assertEqual(selected_by_focus["final-recheck"], [ci.FLOW + "testMovingPauseResumeAndStop", ci.LAUNCH])
        self.assertEqual(selected_by_focus["marker-recheck"], [
            ci.FLOW + "testMovingPauseResumeAndStop",
            ci.FLOW + "testMovingMarkerUsagePickerRoundTrip",
            ci.FLOW + "testIdleMarkerUsagePickerRoundTrip",
        ])
        split_regressions = (
            selected_by_focus["marker-recheck"] + selected_by_focus["data-regressions"]
            + selected_by_focus["performance"]
        )
        self.assertEqual(len(selected_by_focus["data-regressions"]), 6)
        self.assertEqual(len(split_regressions), 11)
        self.assertEqual(len(set(split_regressions)), 11)
        self.assertCountEqual(split_regressions, selected_by_focus["regressions"])
        self.assertCountEqual(
            selected_by_focus["startup"] + selected_by_focus["navigation"]
            + selected_by_focus["regressions"] + selected_by_focus["selective-backup"],
            [
                ci.STARTUP, ci.NATIVE, ci.LOADING,
                ci.FLOW + "testFirstLaunchCanDeferSetupAndSaveASearchedPin",
                ci.FLOW + "testMovingPauseResumeAndStop",
                ci.FLOW + "testMovingMarkerUsagePickerRoundTrip",
                ci.FLOW + "testIdleMarkerUsagePickerRoundTrip",
                ci.FLOW + "testRepeatedPlaceSearchReusesProviderResponse",
                ci.FLOW + "testSearchCancellationRejectsLateResults",
                ci.FLOW + "testRouteJumpHintDismissesAfterPlacingMarker",
                ci.FLOW + "testSelectedCustomPinRefreshesItsSavedAndRecentAddresses",
                "ElsepinBackupUITests/testSettingsExportFileSelectiveImportAndRelaunch",
                "ElsepinBackupUITests/testUnreadableTripsBlockBothTripExportsButAllowSettings",
                ci.TABS, ci.LAUNCH,
            ],
        )

    def test_split_focus_cli_dispatch_preserves_handler_failure(self):
        for focus in ("marker-recheck", "data-regressions", "performance", "map-zoom", "map-options-preservation"):
            for mode, handler in (("run", "run_ui"), ("report", "report")):
                with self.subTest(focus=focus, mode=mode):
                    arguments = [str(SCRIPT), mode, "--focus", focus, "--directory", "result"]
                    with patch.object(ci.sys, "argv", arguments), patch.object(ci, handler, return_value=7) as call:
                        self.assertEqual(ci.main(), 7)
                        call.assert_called_once_with(Path("result"), focus)


class ResponsivenessReportTests(unittest.TestCase):
    def marker_predicate(self, **changes):
        sample = {"sequence": 1, "start_ms": 5, "selection_ms": 20, "preview_ms": 6000, "end_ms": 6025,
                  "selected": True, "preview_evaluated": True, "preview_matches": True}
        payload = {"journey": "marker_idle", "target": "held", "result": "timed_out",
                   "wait_start_ms": 0, "wait_end_ms": 6030, "wait_ms": 6030,
                   "started_count": 1, "completed_count": 1, "in_flight": 0,
                   "count_capped": False, "samples_capped": False, "samples": [sample]}
        return payload | changes

    def test_predicate_observation_retains_late_true_result_and_getter_costs_without_passing_test(self):
        payload = self.marker_predicate()
        records = ci.safe_log_records(["PRIVATE PREFIX ELSEPIN_MARKER_PREDICATE " + json.dumps(payload)])
        self.assertEqual(records, [("UI_MARKER_PREDICATE", payload)])
        self.assertEqual(records[0][1]["result"], "timed_out")
        self.assertNotIn("UI_TEST", str(records))
        # A callback may complete after wait return but before the locked recorder snapshot.
        payload = self.marker_predicate(wait_end_ms=5000, wait_ms=5000)
        self.assertEqual(ci.marker_predicate_payload(json.dumps(payload)), payload)
        # A predicate may also run while the expectation is being constructed, before wait starts.
        payload = self.marker_predicate(wait_start_ms=100, wait_ms=5930)
        self.assertEqual(ci.marker_predicate_payload(json.dumps(payload)), payload)

    def test_predicate_observation_distinguishes_no_sampling_inflight_and_short_circuit(self):
        for started in (0, 1):
            payload = self.marker_predicate(started_count=started, completed_count=0,
                                            in_flight=started, samples=[])
            self.assertEqual(ci.marker_predicate_payload(json.dumps(payload)), payload)
        payload = self.marker_predicate()
        payload["samples"][0].update(selected=False, preview_evaluated=False, preview_matches=False,
                                      preview_ms=0, end_ms=25)
        self.assertEqual(ci.marker_predicate_payload(json.dumps(payload)), payload)
        payload["samples"][0]["preview_evaluated"] = True
        self.assertIsNone(ci.marker_predicate_payload(json.dumps(payload)))

    def test_predicate_observation_accepts_bounded_completion_windows_and_rejects_invalid_schema(self):
        payload = self.marker_predicate(started_count=20, completed_count=20, samples_capped=True)
        payload["samples"] = [dict(payload["samples"][0], sequence=index) for index in [*range(1, 9), *range(13, 21)]]
        self.assertLess(len(json.dumps(payload)), 8192)
        self.assertEqual(ci.marker_predicate_payload(json.dumps(payload)), payload)
        for change in ({"journey": "PRIVATE"}, {"result": "PRIVATE"}, {"target": []}, {"label": "PRIVATE"},
                       {"wait_ms": True}, {"wait_ms": -1}, {"wait_end_ms": float("nan")},
                       {"started_count": 65536}, {"completed_count": 2}, {"in_flight": -1},
                       {"count_capped": True}, {"samples_capped": True}, {"samples": []}):
            with self.subTest(change=change):
                self.assertIsNone(ci.marker_predicate_payload(json.dumps(self.marker_predicate(**change))))
        for change in ({"sequence": True}, {"sequence": 0}, {"start_ms": 30}, {"selection_ms": -1},
                       {"end_ms": 1_200_001}, {"selected": 1}, {"preview_evaluated": False}, {"label": "PRIVATE"}):
            payload = self.marker_predicate()
            payload["samples"][0].update(change)
            with self.subTest(sample_change=change):
                self.assertIsNone(ci.marker_predicate_payload(json.dumps(payload)))

    def test_predicate_observation_rejects_duplicate_keys_and_arbitrary_logs(self):
        raw = json.dumps(self.marker_predicate())
        for invalid in (raw.replace('"result": "timed_out"', '"result": "completed", "result": "timed_out"'),
                        raw.replace('"selected": true', '"selected": false, "selected": true'),
                        "{}", "[]", "{invalid}", " " * 8193, raw + " PRIVATE"):
            with self.subTest(invalid=invalid[:80]):
                self.assertIsNone(ci.marker_predicate_payload(invalid))
                self.assertEqual(ci.safe_log_records(["ELSEPIN_MARKER_PREDICATE " + invalid]), [])
        self.assertEqual(ci.safe_log_records(["ELSEPIN_UNKNOWN_PREDICATE " + raw]), [])

    def marker_ax(self, **changes):
        payload = {"journey": "marker_active", "target": "held", "picker_count": 1,
                   "target_exists": True, "target_selected": True,
                   "other_exists": True, "other_selected": False,
                   "preview_count": 1, "preview_exists": True,
                   "preview_has_held_caption": False, "preview_has_moving_caption": True}
        return payload | changes

    def test_marker_ax_preserves_selection_preview_disagreement_without_raw_text(self):
        for changes in ({}, {"target_selected": False, "preview_has_held_caption": True,
                            "preview_has_moving_caption": False},
                        {"target_exists": False, "target_selected": False, "picker_count": 0},
                        {"picker_count": 2, "preview_count": 2},
                        {"preview_exists": False, "preview_count": 0, "preview_has_moving_caption": False}):
            payload = self.marker_ax(**changes)
            with self.subTest(changes=changes):
                self.assertEqual(ci.safe_log_records(["PRIVATE PREFIX ELSEPIN_MARKER_AX " + json.dumps(payload)]),
                                 [("UI_MARKER_AX", payload)])
        for journey in ("marker_active", "marker_idle", "marker_paged"):
            for target in ("held", "moving"):
                payload = self.marker_ax(journey=journey, target=target)
                self.assertEqual(ci.marker_ax_payload(json.dumps(payload)), payload)

    def test_marker_ax_keeps_non_atomic_count_changes_and_late_agreement_as_evidence(self):
        # These snapshots occur after a failed wait. They must not become pass records.
        payload = self.marker_ax(picker_count=0, preview_count=0,
                                 preview_has_held_caption=True, preview_has_moving_caption=False)
        records = ci.safe_log_records(["ELSEPIN_MARKER_AX " + json.dumps(payload)])
        self.assertEqual(records, [("UI_MARKER_AX", payload)])
        self.assertNotIn("UI_TEST", str(records))

    def test_marker_ax_rejects_unknown_fields_types_enums_and_unbounded_values(self):
        for changes in ({"journey": "PRIVATE"}, {"target": "PRIVATE"}, {"journey": []},
                        {"target": False}, {"label": "PRIVATE"}, {"frame": [0, 0, 1, 1]},
                        {"target_selected": 1}, {"picker_count": True}, {"preview_count": 1.0},
                        {"picker_count": 3}, {"preview_count": -1}, {"picker_count": float("nan")},
                        {"target_exists": False}, {"other_exists": False, "other_selected": True},
                        {"preview_exists": False}):
            with self.subTest(changes=changes):
                self.assertEqual(ci.safe_log_records(["ELSEPIN_MARKER_AX " + json.dumps(self.marker_ax(**changes))]), [])
        missing = self.marker_ax()
        del missing["preview_exists"]
        self.assertIsNone(ci.marker_ax_payload(json.dumps(missing)))

    def test_marker_ax_rejects_duplicate_keys_malformed_payloads_and_unknown_lines(self):
        raw = json.dumps(self.marker_ax())
        duplicate = raw.replace('"target": "held"', '"target": "moving", "target": "held"')
        for payload in (duplicate, "{}", "[]", "{broken}", " " * 2049, raw + " trailing",
                        "[" * 1500 + "]" * 1500):
            with self.subTest(payload=payload[:80]):
                self.assertIsNone(ci.marker_ax_payload(payload))
                self.assertEqual(ci.safe_log_records(["ELSEPIN_MARKER_AX " + payload]), [])
        self.assertEqual(ci.safe_log_records(["ELSEPIN_UNKNOWN_AX " + raw]), [])
        self.assertEqual(ci.safe_log_records(["ELSEPIN_MARKER_AX " + raw + " PRIVATE"]), [])

    def test_files_navigation_projects_only_fixed_phases_and_bounded_times(self):
        line = "ELSEPIN_FILES_NAV surface=files phase=destination_ready elapsed_seconds=12.345"
        self.assertEqual(ci.safe_log_records(["PRIVATE " + line]), [("UI_FILES_NAV", {
            "surface": "files", "phase": "destination_ready", "elapsed_seconds": 12.345,
        })])
        for invalid in (line + " PRIVATE", line.replace("files", "private"),
                        line.replace("destination_ready", "private_name"),
                        line.replace("12.345", "1201"), line.replace("12.345", "nan")):
            self.assertEqual(ci.safe_log_records([invalid]), [])
        for surface in ("files", "picker"):
            for phase in ci.FILES_PHASES:
                self.assertEqual(len(ci.safe_log_records([
                    f"ELSEPIN_FILES_NAV surface={surface} phase={phase} elapsed_seconds=0.001"
                ])), 1)

    def test_route_geometry_retains_failure_state_without_raw_ui_content(self):
        payload = {"phase": "after_wait", "elapsed_seconds": 42.5,
                   "viewport": [10, 600, 320, 56], "window": [0, 0, 393, 852],
                   "directions": [10, 600, 320, 56], "start": [170, 611.2], "end": [170, 707.2],
                   "directions_exists": True, "directions_hittable": True,
                   "search_exists": False, "search_hittable": False,
                   "search_page_selected": False, "directions_sheet": False}
        line = "ELSEPIN_ROUTE_PAGE " + json.dumps(payload)
        self.assertEqual(ci.safe_log_records(["PRIVATE " + line]), [("UI_ROUTE_PAGE", payload)])
        for update in ({"label": "PRIVATE"}, {"phase": "PRIVATE"}, {"search_exists": 1},
                       {"viewport": [1, 2, 3]}, {"start": [1, float("nan")]},
                       {"end": [4097, 1]}, {"elapsed_seconds": -1}):
            self.assertEqual(ci.safe_log_records(["ELSEPIN_ROUTE_PAGE " + json.dumps(payload | update)]), [])
        self.assertEqual(ci.safe_log_records([line + " PRIVATE", "ELSEPIN_ROUTE_PAGE {invalid}"]), [])

    def metric(self, test=ci.LAUNCH, values=None):
        return [{
            "testIdentifier": test + "()",
            "device": {"deviceName": "PRIVATE DEVICE NAME"},
            "testRuns": [{
                "device": {"deviceId": "PRIVATE DEVICE ID"},
                "metrics": [{
                    "identifier": "com.apple.dt.XCTMetric_ApplicationLaunch.duration",
                    "displayName": "PRIVATE DISPLAY NAME",
                    "baselineName": "PRIVATE BASELINE NAME",
                    "unitOfMeasurement": "s",
                    "measurements": [0.8, 0.9, 1.0] if values is None else values,
                }],
            }],
        }]

    def launch_clock(self, values=None):
        data = self.metric(values=values)
        data[0]["testRuns"][0]["metrics"][0]["identifier"] = "com.apple.dt.XCTMetric_Clock.time.monotonic"
        return data

    def test_launch_clock_is_required_and_never_reported_as_native_launch_time(self):
        native = ci.metric_records(self.metric(), [ci.LAUNCH])
        clock = ci.metric_records(self.launch_clock(), [ci.LAUNCH])
        self.assertEqual(clock[0]["metric"], "launch_request_to_ready_clock")
        self.assertTrue(ci.numeric_metrics_complete([ci.LAUNCH], native))
        self.assertFalse(ci.required_metrics_complete([ci.LAUNCH], native))
        self.assertTrue(ci.required_metrics_complete([ci.LAUNCH], clock))
        self.assertFalse(ci.numeric_metrics_complete([ci.LAUNCH], clock))
        for values in ([0, 1, 2], [-1, 1, 2], [1, 2], [1, float("nan"), 2]):
            records = ci.metric_records(self.launch_clock(values), [ci.LAUNCH])
            self.assertFalse(ci.required_metrics_complete([ci.LAUNCH], records))

    def test_numeric_metrics_exclude_device_names_and_arbitrary_payloads(self):
        metrics = ci.metric_records(self.metric(), [ci.LAUNCH])
        self.assertEqual(len(metrics), 1)
        self.assertEqual(metrics[0]["samples"], [0.8, 0.9, 1.0])
        self.assertAlmostEqual(metrics[0]["mean"], 0.9)
        self.assertNotIn("PRIVATE", json.dumps(metrics))
        self.assertTrue(ci.numeric_metrics_complete([ci.LAUNCH], metrics))

    def test_rejects_unknown_tests_metrics_units_and_nonfinite_samples(self):
        self.assertEqual(ci.metric_records(self.metric("Private/test"), [ci.LAUNCH]), [])
        for field, value in (
            ("identifier", "private.metric"),
            ("identifier", "com.apple.dt.XCTMetric_Launch\nPRIVATE"),
            ("unitOfMeasurement", "private units"),
            ("unitOfMeasurement", {"private": "data"}),
            ("measurements", [True, 1, 2]),
            ("measurements", [1, float("nan"), 2]),
            ("measurements", [1, float("inf"), 2]),
            ("measurements", [1e308, 1e308, 1e308]),
            ("measurements", [10 ** 400, 1, 2]),
            ("measurements", []),
        ):
            data = self.metric()
            data[0]["testRuns"][0]["metrics"][0][field] = value
            self.assertEqual(ci.metric_records(data, [ci.LAUNCH]), [], (field, value))

    def test_known_launch_alias_and_display_fallback_never_forward_input_strings(self):
        data = self.metric()
        metric = data[0]["testRuns"][0]["metrics"][0]
        metric["identifier"] = "com.apple.dt.XCTMetric_ApplicationLaunch-AppLaunch.duration"
        records = ci.metric_records(data, [ci.LAUNCH])
        self.assertTrue(ci.numeric_metrics_complete([ci.LAUNCH], records))
        self.assertEqual(records[0]["metric"], "application_launch")
        metric["identifier"] = "PRIVATE FUTURE IDENTIFIER"
        metric["displayName"] = "Application Launch"
        records = ci.metric_records(data, [ci.LAUNCH])
        self.assertTrue(ci.numeric_metrics_complete([ci.LAUNCH], records))
        self.assertNotIn("PRIVATE", json.dumps(records))

    def test_launch_family_projects_validated_identifier_and_milliseconds(self):
        data = self.metric(values=[800, 900, 1000])
        metric = data[0]["testRuns"][0]["metrics"][0]
        identifier = "com.apple.dt.XCTMetric_ApplicationLaunch-FirstFrame_2-Kit.duration"
        metric.update(identifier=identifier, unitOfMeasurement="ms")
        records = ci.metric_records(data, [ci.LAUNCH])
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["metric"], "application_launch_family_duration")
        self.assertEqual(records[0]["framework_identifier"], identifier)
        self.assertEqual(records[0]["unit"], "ms")
        self.assertEqual(records[0]["samples"], [800, 900, 1000])
        self.assertNotIn("PRIVATE", json.dumps(records))
        self.assertTrue(ci.numeric_metrics_complete([ci.LAUNCH], records))
        self.assertEqual(ci.metric_records(data, [ci.TABS]), [])
        data[0]["testIdentifier"] = ci.TABS
        self.assertEqual(ci.metric_records(data, [ci.TABS]), [])

    def test_launch_family_rejects_invalid_identifiers(self):
        data = self.metric()
        metric = data[0]["testRuns"][0]["metrics"][0]
        prefix = "com.apple.dt.XCTMetric_ApplicationLaunch"
        for identifier in (
            "org.private.XCTMetric_ApplicationLaunch-Test.duration",
            prefix + "Like-Test.duration",
            prefix + "-.duration",
            prefix + "-a/b.duration",
            prefix + "-" + chr(0x010D) + ".duration",
            prefix + "-Test.duration\n",
            prefix + "-Test.duration.extra",
            prefix + "-" + "a" * 81 + ".duration",
        ):
            with self.subTest(identifier=identifier):
                metric["identifier"] = identifier
                self.assertEqual(ci.metric_records(data, [ci.LAUNCH]), [])

    def test_numeric_completion_requires_exact_aliases_and_positive_time_samples(self):
        data = self.metric(ci.TABS, values=[50, 100, 150])
        metric = data[0]["testRuns"][0]["metrics"][0]
        metric.update(identifier="com.apple.dt.XCTMetric_Clock.time.monotonic", unitOfMeasurement="ms")
        records = ci.metric_records(data, [ci.TABS])
        self.assertTrue(ci.numeric_metrics_complete([ci.TABS], records))
        self.assertFalse(ci.numeric_metrics_complete([ci.TABS], [
            dict(records[0], metric="unrelated_clock"),
        ]))
        self.assertFalse(ci.numeric_metrics_complete([ci.LAUNCH], [
            dict(records[0], test=ci.LAUNCH, metric="unrelated_launch"),
        ]))
        for values in ([0, 100, 150], [-1, 100, 150], [50, 100], [50, 100, float("inf")]):
            with self.subTest(values=values):
                metric["measurements"] = values
                self.assertFalse(ci.numeric_metrics_complete([ci.TABS], ci.metric_records(data, [ci.TABS])))

    def test_launch_requires_actual_launch_samples_not_clock_or_test_duration(self):
        self.assertFalse(ci.numeric_metrics_complete([ci.LAUNCH], []))
        data = self.metric(values=[0.1, 0.2])
        self.assertFalse(ci.numeric_metrics_complete([ci.LAUNCH], ci.metric_records(data, [ci.LAUNCH])))
        data = self.metric()
        data[0]["testRuns"][0]["metrics"][0]["identifier"] = "com.apple.dt.XCTMetric_Clock.time"
        self.assertFalse(ci.numeric_metrics_complete([ci.LAUNCH], ci.metric_records(data, [ci.LAUNCH])))

    def test_launch_shape_reports_counts_without_disclosing_untrusted_fields(self):
        data = self.metric(values=[0.2, -1, False, "PRIVATE MEASUREMENT", float("nan")])
        metrics = data[0]["testRuns"][0]["metrics"]
        metric = metrics[0]
        unfamiliar = "com.apple.dt.XCTMetric_AppLaunch.timeToFirstFrame"
        metrics[0] = dict(metric, identifier=unfamiliar)
        for identifier in (
            "PRIVATE IDENTIFIER", "com.apple.dt.XCTMetric_PRIVATE\nIDENTIFIER",
            "com.apple.dt.XCTMetric_/PRIVATE/PATH", "com.apple.dt.XCTMetric_" + chr(0x010D),
            "com.apple.dt.XCTMetric_" + "a" * 181,
        ):
            metrics.append(dict(metric, identifier=identifier, unitOfMeasurement="PRIVATE UNIT"))
        metrics.extend([metric] * 20)
        shape = ci.launch_metric_shape(data + self.metric(ci.TABS) + self.metric("Private/test"))
        self.assertEqual(shape["test_record_count"], 3)
        self.assertEqual(shape["launch_run_counts"], [1])
        self.assertEqual(shape["launch_metric_counts"], [len(metrics)])
        self.assertEqual(len(shape["metrics"]), 16)
        self.assertEqual(shape["metrics"][0], {
            "framework_identifier": unfamiliar, "display_name_matches": False,
            "unit": "s", "unit_present": True, "sample_count": 5, "positive_sample_count": 1,
        })
        for entry in shape["metrics"][1:6]:
            self.assertIsNone(entry["framework_identifier"])
            self.assertIsNone(entry["unit"])
            self.assertTrue(entry["unit_present"])
        self.assertNotIn("PRIVATE", json.dumps(shape))
        self.assertEqual(ci.metric_records(data, [ci.LAUNCH]), [])

    def test_launch_shape_distinguishes_missing_result_test_and_measurements(self):
        self.assertIsNone(ci.launch_metric_shape(None)["test_record_count"])
        self.assertEqual(ci.launch_metric_shape(self.metric(ci.TABS))["launch_run_counts"], [])
        self.assertEqual(ci.launch_metric_shape([{"testIdentifier": ci.LAUNCH}])["launch_run_counts"], [None])
        data = self.metric()
        metric = data[0]["testRuns"][0]["metrics"][0]
        del metric["measurements"]
        del metric["unitOfMeasurement"]
        shape = ci.launch_metric_shape(data)
        self.assertEqual(shape["launch_metric_counts"], [1])
        self.assertIsNone(shape["metrics"][0]["sample_count"])
        self.assertFalse(shape["metrics"][0]["unit_present"])

    def test_marker_phase_projection_rejects_unrecognized_journeys_and_payloads(self):
        for journey in ("marker_paged", "marker_active", "marker_idle"):
            for phase in ("map_options_requested", "map_options_returned",
                          "marker_held_tap_requested", "marker_held_tap_returned", "marker_held_ready",
                          "marker_moving_tap_requested", "marker_moving_tap_returned", "marker_moving_ready",
                          "map_options_done_requested", "map_options_done_returned"):
                records = ci.safe_log_records([f"ELSEPIN_UI_PHASE {journey} {phase} elapsed_seconds=1.250"])
                self.assertEqual(records, [("UI_PHASE", {"journey": journey, "phase": phase,
                                                       "elapsed_seconds": 1.25})])
        for line in ("ELSEPIN_UI_PHASE marker_PRIVATE marker_held_ready elapsed_seconds=1.0",
                     "ELSEPIN_UI_PHASE marker_idle PRIVATE elapsed_seconds=1.0",
                     "ELSEPIN_UI_PHASE marker_idle marker_held_ready elapsed_seconds=1.0 PRIVATE"):
            self.assertEqual(ci.safe_log_records([line]), [])

    def test_log_projection_never_forwards_raw_diagnostics(self):
        lines = [
            "raw diagnostic PRIVATE USER DATA",
            "ELSEPIN_UI_PHASE native_tabs banner_ready elapsed_seconds=1.250",
            "ELSEPIN_UI_PHASE native_tabs private_location elapsed_seconds=2.0",
            "ELSEPIN_UI_PHASE native_tabs map_ready elapsed_seconds=3.0 PRIVATE TOKEN",
            "Test Case '-[ElsepinValidationUITests.ElsepinFlowUITests testNativeTabsStartupControl]' passed (2.5 seconds).",
            "RESPONSIVENESS_BENCHMARK checkpoint points=80000 samples=31 legacy_p50_us=8.0 current_p50_us=4.0 secret=123",
            "SAVED_SEARCH_BENCH query pins=1000 batches_per_trial=3 trials=3 original_ms=[1.2, 1.3, 1.1] prepared_ms=[0.1, 0.2, 0.1] private=12",
        ]
        records = ci.safe_log_records(lines)
        rendered = json.dumps(records)
        self.assertEqual(len(records), 4)
        self.assertNotIn("PRIVATE", rendered)
        self.assertNotIn("secret", rendered)
        self.assertNotIn("private", rendered)
        self.assertIn("CHECKPOINT_BENCHMARK", rendered)
        self.assertIn("SAVED_SEARCH_BENCHMARK", rendered)
        self.assertEqual(len(ci.safe_log_records(["ELSEPIN_UI_PHASE native_tabs map_ready elapsed_seconds=1"] * 1000)), 200)

    def test_search_arrays_preserve_each_scenario_and_reject_invalid_payloads(self):
        for scenario in ("query", "naming", "naming_same_latitude"):
            records = ci.safe_log_records([
                "SAVED_SEARCH_BENCH " + scenario +
                " pins=1000 results=40 batches_per_trial=3 trials=3 original_ms=[1.2, 1.3, 1.1]" +
                " prepared_ms=[0.1, 0.2, 0.1] latitude_filter_ms=[0.2, 0.3, 0.2]"
            ])
            self.assertEqual(len(records), 1)
            self.assertEqual(records[0][0], "SAVED_SEARCH_BENCHMARK")
            self.assertEqual(records[0][1]["scenario"], scenario)
            self.assertEqual(records[0][1]["original_ms"], [1.2, 1.3, 1.1])
            self.assertEqual(records[0][1]["latitude_filter_ms"], [0.2, 0.3, 0.2])
            self.assertEqual(records[0][1]["batches_per_trial"], 3)
        invalid = ["[]", "[true, 1]", '["PRIVATE", 1]', "[NaN, 1]", "[Infinity, 1]",
                   "[1e309, 1]", "[" + str(10 ** 400) + ", 1]",
                   json.dumps([1] * 51), "[[1], 2]", "[broken]"]
        for raw in invalid:
            records = ci.safe_log_records([
                "SAVED_SEARCH_BENCH naming_same_latitude pins=1000 original_ms=" + raw
            ])
            self.assertEqual(len(records), 1)
            self.assertNotIn("original_ms", records[0][1], raw)
            self.assertNotIn("PRIVATE", json.dumps(records))
        self.assertEqual(ci.safe_log_records([
            "SAVED_SEARCH_BENCH PRIVATE pins=1000 original_ms=[1, 2, 3]"
        ]), [])

    def test_framework_prefix_and_compiler_errors_are_safely_projected(self):
        records = ci.safe_log_records([
            "2026-12-02 XCTest[PRIVATE] ELSEPIN_UI_PHASE native_tabs map_ready elapsed_seconds=1.2",
            "/private/PRIVATE.swift:123:5: error: cannot find 'PRIVATE TOKEN' in scope",
            "Executed 725 tests, with 0 failures (0 unexpected) in 2.5 seconds"
        ])
        self.assertEqual([kind for kind, _ in records], ["UI_PHASE", "SWIFT_COMPILE_ERROR", "SWIFT_COUNTS"])
        self.assertEqual(records[1][1], {"category": "missing_symbol", "line": 123, "column": 5})
        self.assertEqual(records[2][1], {"executed": 725, "failed": 0})
        self.assertNotIn("PRIVATE", json.dumps(records))

    def test_assertion_locations_keep_known_source_and_drop_private_payloads(self):
        prefix = "/PRIVATE/ElsepinFlowUITests.swift:42: error: -[ElsepinValidationUITests."
        suffix = " testNativeTabsStartupControl] : XCTAssertTrue failed - PRIVATE PAYLOAD"
        records = ci.safe_log_records([prefix + "ElsepinFlowUITests" + suffix])
        self.assertEqual(records, [("UI_ASSERTION", {
            "test": ci.STARTUP, "source": "Validation/UITests/ElsepinFlowUITests.swift",
            "line": 42, "category": "assertion_failure",
        })])
        self.assertNotIn("PRIVATE", json.dumps(records))
        self.assertEqual(ci.safe_log_records([prefix + "ElsepinBackupUITests" + suffix]), [])
        self.assertEqual(ci.safe_log_records([
            (prefix + "ElsepinFlowUITests" + suffix).replace("testNativeTabsStartupControl", "testPrivateName")
        ]), [])
        self.assertEqual(ci.safe_log_records([
            (prefix + "ElsepinFlowUITests" + suffix).replace(".swift:42:", ".swift:0:")
        ]), [])

    def test_counts_are_strict_and_failures_are_classified_without_echo(self):
        self.assertIsNone(ci.summary_counts({}))
        self.assertIsNone(ci.summary_counts({"passedTests": True, "failedTests": 0, "skippedTests": 0}))
        self.assertEqual(ci.summary_counts({"passedTests": 3, "failedTests": 0, "skippedTests": 0}), (3, 0, 0))
        self.assertEqual(ci.failure_category("PRIVATE: Test exceeded execution time allowance of 3 minutes"),
                         "test_time_allowance")
        self.assertEqual(ci.failure_category("PRIVATE: Failed matching snapshots, Timed out"),
                         "accessibility_snapshot_timeout")

    def test_launch_issue_preserves_only_bounded_measurement_classification(self):
        line = "PRIVATE PREFIX ELSEPIN_LAUNCH_ISSUE phase=measureStop iteration=2 type=3 category=metric_collection"
        self.assertEqual(ci.safe_log_records([line]), [("UI_LAUNCH_ISSUE", {
            "phase": "measureStop", "iteration": 2, "issue_type": 3, "category": "metric_collection",
        })])
        self.assertEqual(ci.safe_log_records([
            line + " PRIVATE MESSAGE",
            line.replace("iteration=2", "iteration=120"),
            line.replace("type=3", "type=1000"),
            line.replace("phase=measureStop", "phase=private"),
        ]), [])

    def test_zoom_diagnostics_publish_bounded_numeric_values_without_raw_labels(self):
        line = ("PRIVATE PREFIX ELSEPIN_MAP_ZOOM workload=empty phase=first "
                "check=near_camera min=401 max=1599 observed=4200 result=fail")
        self.assertEqual(ci.safe_log_records([line]), [("UI_MAP_ZOOM", {
            "workload": "empty", "phase": "first", "check": "near_camera",
            "expected": [401, 1599], "observed": 4200, "result": "fail",
        })])
        self.assertEqual(ci.safe_log_records([line.replace("observed=4200", "observed=unavailable")])[0][1]["observed"],
                         "unavailable")
        self.assertEqual(ci.safe_log_records([
            line + " PRIVATE LABEL",
            line.replace("observed=4200", "observed=60000000"),
            line.replace("phase=first", "phase=other"),
            line.replace("min=401", "min=1600"),
        ]), [])

    def report_fixture(self, passed=2, failed=0, skipped=0, exit_code=0, metrics=None, focus="navigation", methods=None):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            (directory / "tests.xcresult").mkdir()
            (directory / "exit.json").write_text(json.dumps({"exit_code": exit_code, "timed_out": False}))
            if focus == "map-zoom":
                methods = ci.MAP_ZOOM if methods is None else methods
                events = []
                for method in methods:
                    component, name = method.split("/")
                    events.append(f"Test Case '-[ElsepinValidationUITests.{component} {name}]' passed (80.0 seconds).")
                (directory / "xcode.log").write_text("\n".join(events), encoding="utf-8")
            summary = {"passedTests": passed, "failedTests": failed, "skippedTests": skipped}
            with patch.object(ci, "xcresult_json", side_effect=[summary, metrics, []]), redirect_stdout(io.StringIO()):
                return ci.report(directory, focus)

    def test_split_reports_keep_case_counts_failure_and_metric_requirements(self):
        # Functional batches need all selected cases, but no performance samples.
        for focus, count in (("marker-recheck", 3), ("data-regressions", 6), ("map-zoom", 3)):
            with self.subTest(focus=focus):
                self.assertEqual(self.report_fixture(passed=count, focus=focus), 0)
                self.assertEqual(self.report_fixture(passed=count - 1, focus=focus), 1)
                self.assertEqual(self.report_fixture(passed=count - 1, skipped=1, focus=focus), 1)
                self.assertEqual(self.report_fixture(passed=count - 1, failed=1, focus=focus), 1)
                self.assertEqual(self.report_fixture(passed=count, exit_code=124, focus=focus), 1)

        # A matching count must resolve to each named workload. Legacy or
        # repeated tests cannot satisfy a missing route workload.
        for methods in (ci.MAP_ZOOM[:2] + [ci.LEGACY_MAP_ZOOM],
                        ci.MAP_ZOOM[:2] + [ci.MAP_ZOOM[0]], []):
            with self.subTest(methods=methods):
                self.assertEqual(self.report_fixture(passed=3, focus="map-zoom", methods=methods), 1)

        # A passing performance case count cannot replace either measured clock.
        tabs = self.metric(ci.TABS)
        tabs[0]["testRuns"][0]["metrics"][0]["identifier"] = "com.apple.dt.XCTMetric_Clock.time.monotonic"
        launch = self.launch_clock()
        for metrics in (None, tabs, launch, tabs + self.metric()):
            with self.subTest(metrics=metrics):
                self.assertEqual(self.report_fixture(passed=2, metrics=metrics, focus="performance"), 1)
        self.assertEqual(self.report_fixture(passed=2, metrics=tabs + launch, focus="performance"), 0)
        self.assertEqual(self.report_fixture(passed=2, metrics=tabs + launch, exit_code=65, focus="performance"), 1)
        self.assertEqual(self.report_fixture(passed=1, skipped=1, metrics=tabs + launch, focus="performance"), 1)

    def final_recheck_report(self, *metric_payloads):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            (directory / "tests.xcresult").mkdir()
            (directory / "exit.json").write_text(json.dumps({"exit_code": 0}))
            (directory / "xcode.log").write_text(
                "Test Case '-[ElsepinValidationUITests.ElsepinPerformanceUITests "
                "testWarmValidationLaunchToResponsiveBaseline]' passed (43.828 seconds).\n"
            )
            summary = {"passedTests": 2, "failedTests": 0, "skippedTests": 0}
            responses = [ci.subprocess.CompletedProcess([], 0, json.dumps(payload).encode())
                         for payload in (summary, *metric_payloads)]
            output = io.StringIO()
            with patch.object(ci.subprocess, "run", side_effect=responses) as run, redirect_stdout(output):
                status = ci.report(directory, "final-recheck")
            return status, output.getvalue(), [call.args[0] for call in run.call_args_list]

    def test_launch_report_queries_selected_case_when_bundle_metrics_are_missing(self):
        status, output, commands = self.final_recheck_report([], self.metric() + self.launch_clock())
        self.assertEqual(status, 0)
        self.assertEqual(len(commands), 3)
        self.assertNotIn("--test-id", commands[1])
        self.assertEqual(commands[2][:5], ["xcrun", "xcresulttool", "get", "test-results", "metrics"])
        self.assertEqual(commands[2][-2:], ["--test-id", ci.LAUNCH + "()"])
        shapes = [json.loads(line.split(" ", 1)[1]) for line in output.splitlines()
                  if line.startswith("UI_LAUNCH_METRIC_SHAPE ")]
        self.assertEqual([(shape["source"], shape["test_record_count"]) for shape in shapes],
                         [("all_tests", 0), ("launch_test_id", 2)])
        self.assertIn('"samples": [0.8, 0.9, 1.0]', output)
        self.assertNotIn("PRIVATE", output)

    def test_launch_report_recovers_required_clock_when_bundle_contains_only_native_samples(self):
        status, output, commands = self.final_recheck_report(self.metric(), self.launch_clock())
        self.assertEqual(status, 0)
        self.assertEqual(len(commands), 3)
        self.assertEqual(commands[2][-2:], ["--test-id", ci.LAUNCH + "()"])
        self.assertIn('"native_event_samples_complete": true', output)
        self.assertIn('"required_numeric_metrics_present": true', output)
        self.assertIn('"source": "launch_test_id"', output)

    def test_launch_report_rejects_missing_clock_after_targeted_query(self):
        status, output, commands = self.final_recheck_report(self.metric(), [])
        self.assertEqual(status, 1)
        self.assertEqual(len(commands), 3)
        self.assertEqual(commands[2][-2:], ["--test-id", ci.LAUNCH + "()"])
        self.assertIn('"native_event_samples_complete": true', output)
        self.assertIn('"required_numeric_metrics_present": false', output)

    def test_launch_report_uses_complete_bundle_metrics_without_retry(self):
        status, output, commands = self.final_recheck_report(self.metric() + self.launch_clock())
        self.assertEqual(status, 0)
        self.assertEqual(len(commands), 2)
        self.assertNotIn("UI_LAUNCH_METRIC_SHAPE", output)

    def test_launch_report_explicitly_identifies_missing_native_events(self):
        status, output, commands = self.final_recheck_report(self.launch_clock(), [])
        self.assertEqual(status, 0)
        self.assertEqual(len(commands), 3)
        self.assertIn('"native_event_samples_complete": false', output)
        self.assertIn('"required_measurement": "launch_request_to_ready_clock_including_automation"', output)
        self.assertIn('"metric": "launch_request_to_ready_clock"', output)
        self.assertNotIn('"metric": "application_launch"', output)
        status, output, _ = self.final_recheck_report([], [])
        self.assertEqual(status, 1)
        self.assertIn('"required_numeric_metrics_present": false', output)

    def test_marker_diagnostics_only_project_fixed_states_and_bounded_coordinates(self):
        line = ("ELSEPIN_MARKER_PICKER moving after hittable=1 stopped=0 moving=1 "
                "held_preview=0 moving_preview=1 center_x=0.750 center_y=0.500 tap_x=0.750 tap_y=0.500")
        records = ci.safe_log_records(["PRIVATE PREFIX " + line])
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0][0], "UI_MARKER_PICKER")
        self.assertEqual(records[0][1]["center_x"], 0.75)
        self.assertTrue(records[0][1]["moving"])
        self.assertFalse(records[0][1]["stopped"])
        self.assertNotIn("PRIVATE", json.dumps(records))
        for invalid in (line + " PRIVATE", line.replace("hittable=1", "hittable=2"),
                        line.replace("0.750", "NaN"), line.replace("0.750", "1001.000"),
                        line.replace("moving after", "PRIVATE after")):
            self.assertEqual(ci.safe_log_records([invalid]), [])

    def test_launch_report_never_pools_partial_results_or_uses_total_test_time(self):
        status, output, _ = self.final_recheck_report(self.metric(values=[0.4]), self.metric(values=[0.8, 0.9]))
        self.assertEqual(status, 1)
        self.assertIn('"total_test_seconds": 43.828', output)
        self.assertIn('"required_numeric_metrics_present": false', output)

    def test_missing_skipped_failed_or_failed_process_never_become_success(self):
        self.assertEqual(self.report_fixture(), 0)
        self.assertEqual(self.report_fixture(passed=1, skipped=1), 1)
        self.assertEqual(self.report_fixture(passed=1, failed=1), 1)
        self.assertEqual(self.report_fixture(exit_code=65), 1)
        self.assertEqual(self.report_fixture(passed=0), 1)
        with tempfile.TemporaryDirectory() as temp, redirect_stdout(io.StringIO()):
            self.assertEqual(ci.report(Path(temp), "navigation"), 1)

    def test_rejects_oversized_json_and_preserves_sample_count_when_bounded(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "metrics.json"
            path.write_text('{"safe": 1}')
            with patch.object(ci, "MAX_JSON_BYTES", 2):
                self.assertIsNone(ci.read_json(path))
        records = ci.metric_records(self.metric(values=[0.5] * 60), [ci.LAUNCH])
        self.assertEqual(records[0]["sample_count"], 60)
        self.assertEqual(len(records[0]["samples"]), 50)
        self.assertTrue(records[0]["samples_truncated"])


class TightTurnEvidenceTests(unittest.TestCase):
    def fixture(self, mph=90, zoom="close", camera="fixed"):
        return {"mph": mph, "zoom": zoom, "camera": camera,
                "write": [[500 * i, 40 * i, 40 * (i + 1), 500, 60, 2 if i == 0 else 0,
                           2, 0, 8 if i == 0 else 0, mph, 0] for i in range(6)],
                "map": [[250 * i, 20 * i, 150, 120, 22, 300 if zoom == "close" else 5000,
                         0, int(camera == "follow")] for i in range(1, 7)]}

    def write_attachments(self, directory, cases):
        directory.mkdir(parents=True, exist_ok=True)
        records = {test: [] for test in ci.TIGHT_TURN_TEST_SPEEDS}
        for index, case in enumerate(cases):
            name = "tight-turn-measurement-{mph}-{zoom}-{camera}".format(**case)
            filename = f"runner-{index}.json"
            (directory / filename).write_text(json.dumps(case), encoding="utf-8")
            test = next(test for test, speeds in ci.TIGHT_TURN_TEST_SPEEDS.items() if case["mph"] in speeds)
            records[test].append({
                "suggestedHumanReadableName": name + ("_1_0.json" if index else ""),
                "exportedFileName": filename,
            })
        manifest = [
            {"testIdentifier": "ElsepinValidationUITests/" + test + "()", "attachments": attachments}
            for test, attachments in records.items()
        ]
        (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        return manifest

    def log_chunks(self, case):
        encoded = base64.b64encode(json.dumps(case).encode()).decode()
        chunks = [encoded[start:start + 720] for start in range(0, len(encoded), 720)]
        condition = "{mph}-{zoom}-{camera}".format(**case)
        return [
            f"PRIVATE XCTest prefix ELSEPIN_TIGHT_TURN_CHUNK {condition} {index}/{len(chunks)} {chunk}"
            for index, chunk in enumerate(chunks, 1)
        ]

    def test_rejects_unlisted_fields_wrong_fixture_and_out_of_bounds_numbers(self):
        case = self.fixture()
        self.assertEqual(ci.tight_turn_payload(json.dumps(case)), case)
        self.assertEqual(ci.tight_turn_summary(case)["achieved_mph"], 178.95)
        self.assertEqual(ci.tight_turn_summary(case)["samples_spanning_multiple_turns"], 1)
        self.assertEqual(ci.tight_turn_summary(case)["max_chord_error_metres"], 8)
        for rejected in (
            {**case, "latitude": 37.7},
            {**case, "camera": "private camera"},
            {**case, "zoom": "wide"},
            {**case, "write": [[*case["write"][0][:5], True, *case["write"][0][6:]]] * 5},
            {**case, "map": [[0, 1, -99999, 120, 22, 300, 0, 0]] * 2},
            {**case, "write": self.fixture(mph=25)["write"] + case["write"]},
            {**case, "map": self.fixture(camera="follow")["map"]},
        ):
            self.assertIsNone(ci.tight_turn_payload(json.dumps(rejected)))
        self.assertIsNone(ci.tight_turn_payload(" " * ci.MAX_TIGHT_TURN_BYTES + json.dumps(case)))

    def test_attachment_reader_binds_test_name_file_and_case(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            manifest = self.write_attachments(directory, [
                self.fixture(25), self.fixture(85), self.fixture(45), self.fixture(90)
            ])
            low, high, fastest = manifest
            lowest, other_low = low["attachments"]
            high_attachment = high["attachments"][0]
            lowest["exportedFileName"] = "../private.json"
            other_low["exportedFileName"] = high_attachment["exportedFileName"]
            fastest["attachments"].append({**high_attachment, "exportedFileName": "PRIVATE"})
            fastest["attachments"].append({
                "suggestedHumanReadableName": "tight-turns-90-close-fixed-viewport_0.txt",
                "exportedFileName": "PRIVATE",
            })
            manifest.append({
                "testIdentifier": "OtherTests/testUnrelated()",
                "attachments": [dict(fastest["attachments"][0], exportedFileName="PRIVATE")],
            })
            (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
            records, conflicts, rejected, status = ci.read_tight_turn_attachments(directory)
            self.assertEqual(status, "exported")
            self.assertEqual(set(records), {(45, "close", "fixed"), (90, "close", "fixed")})
            self.assertEqual(conflicts, set())
            self.assertEqual(rejected, {(25, "close", "fixed"), (85, "close", "fixed"), (45, "close", "fixed")})

    def test_attachment_reader_accepts_export_renames_and_test_identifier_urls(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            manifest = self.write_attachments(directory, [self.fixture(25), self.fixture(85)])
            first = manifest[0]
            first["testIdentifierURL"] = "test://com.apple.xcode/Elsepin/" + first.pop("testIdentifier")
            exact, renamed = first["attachments"]
            exact["suggestedHumanReadableName"] += "_0_A9D5-7A35.json"
            new_filename = "tight-turn-measurement-85-close-fixed_0_B7F1.json"
            (directory / renamed["exportedFileName"]).rename(directory / new_filename)
            renamed["exportedFileName"] = new_filename
            renamed.pop("suggestedHumanReadableName")
            (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
            evidence, conflicts, rejected, status = ci.read_tight_turn_attachments(directory)
            self.assertEqual(status, "exported")
            self.assertEqual(evidence, {(mph, "close", "fixed"): self.fixture(mph) for mph in (25, 85)})
            self.assertFalse(conflicts or rejected)

    def test_chunk_recovery_requires_complete_bounded_fixture_and_rejects_conflicts(self):
        with tempfile.TemporaryDirectory() as temp:
            logfile = Path(temp) / "xcode.log"
            case = self.fixture()
            chunks = self.log_chunks(case)
            self.assertGreater(len(chunks), 1)
            missing_piece = self.log_chunks(self.fixture(45))[:-1]
            mismatched_payload = [line.replace("25-close-fixed", "85-close-fixed") for line in self.log_chunks(self.fixture(25))]
            bogus = "ELSEPIN_TIGHT_TURN_CHUNK 85-close-fixed 1/99 " + "A" * 720
            invalid_encoding = "ELSEPIN_TIGHT_TURN_CHUNK 25-close-fixed 1/1 A"
            logfile.write_text("\n".join([*reversed(chunks), chunks[0], *missing_piece, *mismatched_payload, bogus,
                                          invalid_encoding]), encoding="utf-8")
            measurements, conflicts = ci.tight_turn_log_records(logfile)
            self.assertEqual(measurements, {(90, "close", "fixed"): case})
            self.assertFalse(conflicts)
            changed = {**case, "map": [[*row[:4], 27, *row[5:]] for row in case["map"]]}
            with logfile.open("a", encoding="utf-8") as output:
                output.write("\n" + "\n".join(self.log_chunks(changed)))
            measurements, conflicts = ci.tight_turn_log_records(logfile)
            self.assertFalse(measurements)
            self.assertEqual(conflicts, {(90, "close", "fixed")})

    def test_report_retains_partial_evidence_and_requires_every_matched_case(self):
        cases = [self.fixture(*condition) for condition in sorted(ci.TIGHT_TURN_CASES)]
        focus = "build111-tight-turns"
        self.assertEqual(set(ci.TIGHT_TURN_TEST_SPEEDS), set(ci.FOCUSES[focus]))
        for records, status in ((cases, 0), (cases[:-1], 1), (cases + [{**cases[0], "map": cases[0]["map"][:-1]}], 1)):
            with self.subTest(case_count=len(records)), tempfile.TemporaryDirectory() as temp:
                directory = Path(temp)
                (directory / "tests.xcresult").mkdir()
                (directory / "exit.json").write_text('{"exit_code":0}')
                (directory / "xcode.log").write_text(
                    "\n".join("PRIVATE PREFIX ELSEPIN_TIGHT_TURN " + json.dumps(case) for case in cases))
                summary = {"passedTests": 3, "failedTests": 0, "skippedTests": 0}
                def export(command, **kwargs):
                    self.assertEqual(command[:4], ["xcrun", "xcresulttool", "export", "attachments"])
                    self.assertEqual(kwargs["stdout"], ci.subprocess.DEVNULL)
                    self.assertEqual(kwargs["stderr"], ci.subprocess.DEVNULL)
                    attachment_directory = Path(command[command.index("--output-path") + 1])
                    self.write_attachments(attachment_directory, records)
                    (attachment_directory / "unlisted-private-attachment").write_text("PRIVATE")
                    return ci.subprocess.CompletedProcess(command, 0)

                with (patch.object(ci, "xcresult_json", return_value=summary),
                      patch.object(ci.subprocess, "run", side_effect=export),
                      redirect_stdout(io.StringIO()) as output):
                    self.assertEqual(ci.report(directory, focus), status)
                path = directory / "tight-turn-measurements.json"
                report = json.loads(path.read_text(encoding="utf-8"))
                self.assertEqual(report["fixture"], "synthetic_simulator")
                self.assertFalse(report["frame_presentation_measured"])
                self.assertEqual(report["attachment_export"], "exported")
                self.assertEqual(len(report["cases"]), 10 if status == 0 else 9)
                self.assertEqual(list(directory.glob(".tight-turn-attachments-*")), [])
                self.assertNotIn("PRIVATE", output.getvalue())
                self.assertNotIn("PRIVATE", path.read_text(encoding="utf-8"))

    def test_failed_attachment_export_cannot_pass_with_all_workloads_on_stdout(self):
        cases = [self.fixture(*condition) for condition in sorted(ci.TIGHT_TURN_CASES)]
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            (directory / "tests.xcresult").mkdir()
            (directory / "exit.json").write_text('{"exit_code":0}')
            (directory / "xcode.log").write_text(
                "\n".join("ELSEPIN_TIGHT_TURN " + json.dumps(case) for case in cases))
            summary = {"passedTests": 3, "failedTests": 0, "skippedTests": 0}
            with (patch.object(ci, "xcresult_json", return_value=summary),
                  patch.object(ci.subprocess, "run", return_value=ci.subprocess.CompletedProcess([], 1)),
                  redirect_stdout(io.StringIO())):
                self.assertEqual(ci.report(directory, "build111-tight-turns"), 1)
            evidence = json.loads((directory / "tight-turn-measurements.json").read_text(encoding="utf-8"))
            self.assertEqual(evidence["attachment_export"], "export_failed")
            self.assertFalse(evidence["cases"])
            self.assertEqual(len(evidence["missing_cases"]), 10)

    def test_report_recovers_all_fixtures_from_chunks_and_rejects_disagreement_with_attachment(self):
        cases = [self.fixture(*condition) for condition in sorted(ci.TIGHT_TURN_CASES)]
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            (directory / "tests.xcresult").mkdir()
            (directory / "exit.json").write_text('{"exit_code":0}')
            (directory / "xcode.log").write_text(
                "\n".join(line for case in cases for line in self.log_chunks(case)), encoding="utf-8")
            summary = {"passedTests": 3, "failedTests": 0, "skippedTests": 0}
            for mismatch in (False, True):
                with self.subTest(mismatch=mismatch):
                    case = cases[0]
                    key = (case["mph"], case["zoom"], case["camera"])
                    attachment_records = {key: {**case, "map": case["map"][:-1]}} if mismatch else {}
                    with (patch.object(ci, "xcresult_json", return_value=summary),
                          patch.object(ci, "tight_turn_attachments",
                                       return_value=(attachment_records, set(), set(), "no_named_attachments")),
                          redirect_stdout(io.StringIO()) as output):
                        self.assertEqual(ci.report(directory, "build111-tight-turns"), int(mismatch))
                    path = directory / "tight-turn-measurements.json"
                    evidence = json.loads(path.read_text(encoding="utf-8"))
                    self.assertEqual(evidence["logged_cases"], 10)
                    self.assertEqual(evidence["attachment_cases"], int(mismatch))
                    self.assertEqual(len(evidence["cases"]), 9 if mismatch else 10)
                    self.assertNotIn("PRIVATE", output.getvalue())
                    self.assertNotIn("PRIVATE", path.read_text(encoding="utf-8"))


class SeekCameraEvidenceTests(unittest.TestCase):
    def test_separates_settled_and_continuous_readings_without_forwarding_assertion_text(self):
        line = ("PRIVATE ASSERTION TEXT ELSEPIN_UI_SEEK_CAMERA checkpoint=forward outcome=fail "
                "settled=2,0,1500,1050,1500 latest=2,1495,5,1050,1500")
        records = ci.safe_log_records([line])
        self.assertEqual(len(records), 1)
        kind, reading = records[0]
        self.assertEqual(kind, "UI_SEEK_CAMERA")
        self.assertEqual(reading["checkpoint"], "forward")
        self.assertEqual(reading["settled"]["accepted_offset_metres"], 1500)
        self.assertEqual(reading["latest"]["accepted_offset_metres"], 5)
        self.assertNotIn("PRIVATE", str(records))
        self.assertEqual(ci.safe_log_records([
            line.replace("checkpoint=forward", "checkpoint=private"),
            line.replace("1495,5,1050,1500", "1495,5,50000001,1500"),
            line + " PRIVATE SUFFIX",
        ]), [])


if __name__ == "__main__":
    unittest.main()
