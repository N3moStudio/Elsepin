import json
import re
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import screen_audit as screens
import simulator_readback as probe
from validation_startup import failed_before_tests


class AuditTests(unittest.TestCase):
    def test_boot_retry_never_masks_tests(self):
        error = "Runner failed to initialize for UI testing. Timed out waiting for AX loaded notification"
        self.assertTrue(failed_before_tests(error))
        self.assertFalse(failed_before_tests("Test Case 'example' started\n" + error))
        self.assertFalse(failed_before_tests("Test Suite 'All tests' started\n" + error))
        self.assertFalse(failed_before_tests("A test timed out"))

    def test_only_an_unconnected_ui_runner_can_retry_after_a_bootstrap_kill(self):
        error = ("ElsepinValidationUITests-Runner (47809) encountered an error "
                 "(Early unexpected exit, operation never finished bootstrapping "
                 "- no restart will be attempted. (Underlying Error: Test crashed "
                 "with signal kill before establishing connection.))")
        self.assertTrue(failed_before_tests(error))
        self.assertFalse(failed_before_tests(error.replace("UITests-Runner", "App")))
        self.assertFalse(failed_before_tests(error.replace("signal kill", "signal abort")))
        self.assertFalse(failed_before_tests("Test Suite 'UI' started.\n" + error))
        self.assertFalse(failed_before_tests("Test Case 'example' failed.\n" + error))

    def test_focused_workflow_accepts_all_native_test_selectors(self):
        root = Path(__file__).resolve().parents[2]
        workflow = (root / ".github/workflows/validate-native.yml").read_text()
        selectors = re.findall(r'"\$test_path" =~ (\^\S+\$)', workflow)
        self.assertEqual(len(selectors), 1)
        pattern = re.compile(selectors[0])
        files = list((root / "Validation/UITests").glob("*UITests.swift"))
        self.assertTrue(files)
        for source in files:
            tests = re.findall(r"\bfunc (test\w+)\(", source.read_text())
            self.assertTrue(tests, source)
            for test in tests:
                selector = f"{source.stem}/{test}"
                self.assertIsNotNone(pattern.fullmatch(selector), selector)
        for invalid in ["../DoctorUITests/testFoo", "UnknownUITests/testFoo", "DoctorUITests/launch"]:
            self.assertIsNone(pattern.fullmatch(invalid), invalid)

    def test_screen_selections_resolve_once(self):
        methods = [case for group in screens.JOURNEYS for case in screens.selection(group)]
        self.assertEqual(len(methods), len(set(methods)))
        self.assertFalse(any("LargestText" in case for case in methods))

    def test_swift_preflight_respects_shared_files_and_mismatched_class_names(self):
        screens.check_swift_selection("AppResetTests/testSuccessfulResetRunsEachStageOnce")
        method = "testEveryThemeMatchesItsPaletteAndAnOverrideIsLocal"
        screens.check_swift_selection("WidgetStyleTests/" + method)
        screens.check_swift_selection("MapLocationSymbolTests/testHeldMarkerRemainsHeldWhileMapOptionsBlockCustomization")
        for selector in ("WidgetLocationTests/" + method, "UnknownTests/testMissing", "WidgetStyleTests/.*"):
            with self.subTest(selector=selector), self.assertRaises(ValueError):
                screens.check_swift_selection(selector)

    def test_swift_preflight_keeps_actor_isolated_classes_separate(self):
        method = "testLateErrorCannotOverwriteNewPreviewAndCancelCannotApply"
        screens.check_swift_selection("GPXImportReviewModelTests/" + method)
        with self.assertRaises(ValueError):
            screens.check_swift_selection("ReviewHardeningTests/" + method)

    def test_debug_preflight_rejects_release_only_benchmark(self):
        with self.assertRaisesRegex(ValueError, "swift test -c release"):
            screens.check_swift_selection("PlaceSearchCacheTests/testReleaseKeyConstructionAndFullCacheLookupLatency")

    def test_selected_swift_method_must_pass_once_even_in_a_green_suite(self):
        case = "AppResetTests/testSuccessfulResetRunsEachStageOnce"
        prefix = f"Test Case '-[SessionPresentationTests.{case.replace('/', ' ')}]' "
        other = "Test Case '-[SessionPresentationTests.OtherTests testUnrelated]' passed.\n"
        with TemporaryDirectory() as temp:
            log = Path(temp) / "swift-tests.log"
            def write(*events):
                log.write_text(other + "".join(prefix + event + ".\n" for event in events))
            write("started", "passed")
            screens.check_swift_log(case, log)
            for events in [(), ("started",), ("passed",), ("started", "skipped"), ("started", "failed"),
                           ("started", "failed", "started", "passed"), ("started", "passed") * 2]:
                write(*events)
                with self.subTest(events=events), self.assertRaises(ValueError):
                    screens.check_swift_log(case, log)

    def test_swift_batch_anchors_every_method_and_rejects_an_invalid_member(self):
        first = "AppResetTests/testSuccessfulResetRunsEachStageOnce"
        second = "WidgetStyleTests/testEveryThemeMatchesItsPaletteAndAnOverrideIsLocal"
        pattern = screens.swift_filter(first + "," + second)
        for case in (first, second):
            self.assertRegex(case, pattern)
            self.assertRegex("SessionPresentationTests." + case, pattern)
            self.assertNotRegex("Other" + case, pattern)
            self.assertNotRegex(case + "Extended", pattern)
        release = "PlaceSearchCacheTests/testReleaseKeyConstructionAndFullCacheLookupLatency"
        for invalid in ("", first, second + ",", "UnknownTests/testMissing", release, "AppResetTests/test.*"):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                screens.swift_filter(first + "," + invalid)

    def test_focused_swift_batch_checks_every_event_and_the_total(self):
        first = "Build92RegressionTests/testRejectedRestoreDoesNotWriteOrDropRecovery"
        second = "Build92RegressionTests/testDamagedHistoryWithoutPrimaryIsVisibleAndExportable"
        pair = first + "," + second
        def events(case, end="passed"):
            prefix = f"Test Case '-[SessionPresentationTests.{case.replace('/', ' ')}]' "
            return prefix + "started.\n" + prefix + end + " (0.002 seconds).\n"
        start = "Test Suite 'Selected tests' started at 10:00:00.\n"
        finish = "Test Suite 'Selected tests' passed at 10:00:01.\n"
        total = "Executed 2 tests, with 0 failures (0 unexpected)"
        with TemporaryDirectory() as temp:
            log = Path(temp) / "swift-tests.log"
            cases = events(second) + events(first)
            both = start + cases + finish
            log.write_text(both + total)
            screens.check_swift_log(pair, log, exact=True)
            single = start + events(first) + finish + "Executed 1 test, with 0 failures (0 unexpected)"
            log.write_text(single)
            screens.check_swift_log(first, log, exact=True)
            extra = events("AnotherTests/testExtra")
            log.write_text(both + extra + "Executed 3 tests, with 0 failures")
            screens.check_swift_log(pair, log)  # All tests in a full device run remain eligible.
            subtotal = start + cases + total + "\n"
            log.write_text(subtotal + finish + "\t " + total + " in 0.004 (0.009) seconds\n")
            screens.check_swift_log(pair, log, exact=True)
            for bad in (start + events(first) + finish + total, both, both + extra + total, both + events(first) + total,
                        cases + total, subtotal, subtotal + finish, subtotal + finish + "Executed 2 tests, with",
                        subtotal + finish + "Executed 3 tests, with 1 test skipped and 0 failures (0 unexpected)",
                        both + total + "\nExecuted 3 tests, with 1 test skipped and 0 failures (0 unexpected)",
                        subtotal + finish.replace("passed", "failed") + total,
                        both + total + "\nExecuted 3 tests, with 0 failures",
                        both + "Executed 2 tests, with 1 failure", both + "Executed 3 tests, with 0 failures",
                        start + events(first) + events(second, "skipped") + finish + total,
                        events(second, "failed") + both + total):
                log.write_text(bad)
                with self.subTest(bad=bad), self.assertRaises(ValueError):
                    screens.check_swift_log(pair, log, exact=True)

    def test_recheck_summary_excludes_clean_passes_and_preserves_missing_cases(self):
        passed, failed, missing = screens.selection("planner")[:3]
        cases = [passed, failed, missing]
        def event(test, status):
            return f"Test Case '-[ElsepinValidationUITests.{test.replace('/', ' ')}]' {status}.\n"
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            (folder / "selected-tests.txt").write_text("\n".join(cases))
            log = event(passed, "started") + event(passed, "passed") + event(failed, "started") + event(failed, "failed")
            (folder / "ui-tests.log").write_text(log)
            with patch("builtins.print") as summary:
                screens.record_outcomes(folder, requested=",".join(cases))
            self.assertIn(f"`{failed},{missing}`", summary.call_args.args[0])
            self.assertNotIn(passed, summary.call_args.args[0])
            with patch("builtins.print") as summary:
                screens.record_outcomes(folder, requested=",".join(reversed(cases)))
            self.assertIn("Selection mismatch", summary.call_args.args[0])

    def test_durations_only_describe_single_complete_attempts(self):
        case = "DoctorUITests/testOne"
        prefix = "Test Case '-[ElsepinValidationUITests.DoctorUITests testOne]' "
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            (folder / "selected-tests.txt").write_text(case + "\n")
            for events, expected in [
                (["started.", "passed (1.250 seconds)."], "passed (1.250 s)"),
                (["started.", "failed (12 seconds)."], "failed (12 s)"),
                (["started.", "passed."], "passed"),
                (["started."], "incomplete"),
                (["passed (2 seconds)."], "passed without start"),
                (["started.", "failed (1 second).", "started.", "passed (2 seconds)."], "failed → passed"),
            ]:
                with self.subTest(events=events), patch("builtins.print") as summary:
                    (folder / "ui-tests.log").write_text("".join(prefix + event + "\n" for event in events))
                    screens.record_outcomes(folder)
                    self.assertEqual(summary.call_args.args[0], f"- `{case}` — {expected}")

    def test_explicit_runtime_rejects_unavailable_pairing_before_build(self):
        real = "ElsepinFlowUITests/testPairingStaysOpenFromSettingsAndDoctor"
        simulated = real.replace("testPairing", "testSimulatedPairing")
        for version in ("26.5", "18.0", "auto"):
            with self.subTest(runtime=version), self.assertRaises(ValueError):
                screens.focused_selection(real, runtime=version)
        self.assertEqual(screens.focused_selection(real, runtime="27.1"), [real])
        self.assertEqual(screens.focused_selection(real), [real])
        self.assertEqual(screens.focused_selection(simulated, runtime="26.5"), [simulated])

    def test_selected_setup_checks_must_exercise_the_requested_public_controls(self):
        for other in ("testDirectWiFiFixtureUsesVerifiedEndpointForTeleportAndClear",
                      "testBuiltInVPNMapAndSettingsOpenTheSameServiceStatus",
                      "testBuiltInTunnelConnectRequiresConfirmation"):
            special = "ElsepinFlowUITests/" + other
            self.assertEqual(screens.focused_selection(special), [special])
            for public in ("testLocalVPNTunnelWithoutURLHandlerCanFinishSetup",
                           "testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress"):
                normal = "ElsepinFlowUITests/" + public
                self.assertEqual(screens.focused_selection(normal), [normal])
                with self.subTest(other=other, public=public), self.assertRaisesRegex(ValueError, "public controls"):
                    screens.focused_selection(normal + "," + special)

    def test_focused_batch_preflight(self):
        ordered = screens.selection("planner")
        self.assertEqual(screens.focused_selection(",".join(ordered)), ordered)
        gallery = "ElsepinFlowUITests/testMyWidgetFromHomeScreenGallery"
        self.assertEqual(screens.focused_selection(ordered[0] + "," + gallery), [ordered[0], gallery])
        for bad in ("", ordered[0] + ",", ",".join([ordered[0]] * 2), "../" + ordered[0],
                    "UnknownUITests/testMissing", "DoctorUITests/testMissing",
                    gallery + ",ElsepinFlowUITests/testSmallLocationNameOnlyFromHomeScreenGallery",
                    "AreaSearchUITests/testLiveMapKitSearchInNewYorkAndBoston",
                    "ElsepinFlowUITests/testRecordLockForSystemUninstall",
                    "ElsepinFlowUITests/testFreshSystemInstallationOpensWelcome"):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                screens.focused_selection(bad)

    def test_focused_run_requires_every_case_to_start_and_pass_once(self):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            first, second, extra = screens.selection("planner")[:3]
            requested = [first, second]
            record = folder / "selected-tests.txt"
            record.write_text("\n".join(requested) + "\n")
            log = folder / "ui-tests.log"
            def line(case, event):
                suite, test = case.split("/")
                return f"Test Case '-[ElsepinValidationUITests.{suite} {test}]' {event}.\n"
            def passed(case):
                return line(case, "started") + line(case, "passed")
            log.write_text(passed(second) + passed(first))
            screens.check_results(folder, expected=requested)
            for bad in ("", line(second, "started"), line(second, "passed"),
                        line(second, "started") + line(second, "skipped"),
                        line(second, "started") + line(second, "failed") + passed(second),
                        line(second, "started") + passed(second), passed(second) * 2,
                        passed(extra) + passed(second)):
                with self.subTest(bad=bad), self.assertRaises(ValueError):
                    log.write_text(passed(first) + bad)
                    screens.check_results(folder, expected=requested)
            record.write_text(first + "\n")
            log.write_text(passed(first))
            with self.assertRaisesRegex(ValueError, "differs"):
                screens.check_results(folder, expected=requested)

    def test_artifact_preserves_partial_history_and_marks_inconsistent_events(self):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            requested = ["DoctorUITests/testOne", "DoctorUITests/testTwo", "DoctorUITests/testThree"]
            (folder / "selected-tests.txt").write_text("\n".join(requested))
            log = folder / "ui-tests.log"
            prefix = "Test Case '-[ElsepinValidationUITests.DoctorUITests test"
            log.write_text("\n".join(prefix + event for event in [
                "One]' passed", "Two]' started", "Two]' failed", "Two]' started",
                "Extra]' started", "Extra]' passed"
            ]))
            with patch("builtins.print") as summary:
                screens.record_outcomes(folder)
            observed = json.loads((folder / "outcomes.json").read_text())
            self.assertEqual(observed["DoctorUITests/testOne"], ["passed without start"])
            self.assertEqual(observed["DoctorUITests/testTwo"], ["failed", "incomplete"])
            self.assertEqual(observed["DoctorUITests/testThree"], [])
            self.assertEqual(observed["DoctorUITests/testExtra"], ["unexpected test", "passed"])
            self.assertIn("passed without start", str(summary.call_args_list))
            self.assertIn("unexpected test", str(summary.call_args_list))
            with self.assertRaises(ValueError):
                screens.check_results(folder, expected=requested)

    def test_compiled_out_selection_and_final_failure_are_reported(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "selected-tests.txt").write_text("DoctorUITests/testPair\n")
            log = root / "ui-tests.log"
            case = "Test Case '-[ElsepinValidationUITests.DoctorUITests testPair]' "
            log.write_text(case + "started (Iteration 1 of 2).\n")
            with self.assertRaisesRegex(ValueError, "No XCTest result"):
                screens.check_results(root)
            log.write_text(case + "failed (3 seconds).\n")
            with self.assertRaisesRegex(ValueError, "Last attempt failed"):
                screens.check_results(root)
            log.write_text(log.read_text() + case + "passed (3 seconds).\n")
            screens.check_results(root)

    def test_timeout_retains_finished_attempts_and_marks_interrupted_retry(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            one, two, three = ("DoctorUITests/test" + suffix for suffix in ["One", "Two", "Three"])
            (root / "selected-tests.txt").write_text("\n".join([one, two, three]))
            self.assertEqual(screens.attempts(root), {one: [], two: [], three: []})
            prefix = "Test Case '-[ElsepinValidationUITests.DoctorUITests test"
            (root / "ui-tests.log").write_text("\n".join(prefix + result for result in [
                "One]' started", "One]' failed", "One]' started", "One]' passed",
                "Two]' started", "Two]' failed", "Two]' started"
            ]))
            self.assertEqual(screens.attempts(root), {one: ["failed", "passed"], two: ["failed", "incomplete"], three: []})
            with self.assertRaisesRegex(ValueError, "No XCTest result"):
                screens.check_results(root)

    def test_only_known_source_sites_are_collected(self):
        key, site = next(iter(screens.sites().items()))
        with TemporaryDirectory() as temp:
            root = Path(temp)
            (root / key).touch()
            (root / "unknown").touch()
            self.assertEqual(screens.report(root)["mounted"], [site])

    def test_implicit_or_invalid_simulator_rejected(self):
        for target in ["booted", "", "all", "0" * 36]:
            with self.assertRaises(ValueError):
                probe.audit(target, Path("."))

    def test_ordered_readback(self):
        calls, events = [], []
        with patch.object(probe, "simctl", side_effect=lambda *a, **kw: calls.append(a)), \
             patch.object(probe, "wait_for", side_effect=lambda _, m, s: calls.append(m)):
            probe.location("sim", Path("."), events)
        self.assertEqual(calls[2:], ["set-0", ("location", "sim", "set", probe.POINTS[0]),
                                    "received-0", "set-1", ("location", "sim", "set", probe.POINTS[1]),
                                    "received-1", "stopped", ("location", "sim", "clear")])
        self.assertEqual(len(events), 4)

    def test_failure_still_clears_without_false_pass(self):
        events = []
        with patch.object(probe, "simctl") as command, \
             patch.object(probe, "wait_for", side_effect=[None, TimeoutError()]):
            with self.assertRaises(TimeoutError):
                probe.location("sim", Path("."), events)
        command.assert_called_with("location", "sim", "clear")
        self.assertEqual(len(events), 1)

    def test_missing_and_duplicate_screens_fail(self):
        with TemporaryDirectory() as temp, patch.object(probe, "EXPECTED", {"a", "b"}):
            root = Path(temp)
            (root / "a.png").write_bytes(b"\x89PNG\r\n\x1a\n" + b"x" * 6000)
            with self.assertRaisesRegex(RuntimeError, "Missing"):
                probe.verify_catalog(root)
            (root / "b.png").write_bytes((root / "a.png").read_bytes())
            with self.assertRaisesRegex(RuntimeError, "Duplicate"):
                probe.verify_catalog(root)
