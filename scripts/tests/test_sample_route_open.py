import unittest
from scripts.sample_route_open import main_thread, opening, opening_joystick_settings, sample_phase, session_in_progress, validation_pid


class RouteOpenTests(unittest.TestCase):
    def test_close_zoom_and_pan_sample_only_after_the_gesture(self):
        header = "Test Case '-[Suite testJoystickCameraResponseAtRest]' started.\n"
        for phase in ("zoom", "pan"):
            started = header + f"MAP_TIMING {phase} ms=2100\n"
            sent = started + "Synthesize event\nWait for app to idle\n"
            self.assertIsNone(sample_phase(started, 10))
            self.assertIsNone(sample_phase(sent, 1.99))
            self.assertEqual(sample_phase(sent, 2), "camera-" + phase)
            for end in (f"MAP_TIMING {phase}-returned ms=8000", "Tear Down", "error: -", "Test Case 'next'"):
                self.assertIsNone(sample_phase(sent + end, 15))

    def test_mode_sample_ends_before_speed_sheet(self):
        method = "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates"
        case = f"Test Case '-[Suite {method}]' started.\nMAP_TIMING drive ms=10000\n"
        tap = case + 'Tap "Drive" Button\nWait for app to idle\n'
        self.assertIsNone(sample_phase(case, 15))
        self.assertIsNone(sample_phase(tap, 7.99))
        self.assertEqual(sample_phase(tap, 8), "joystick-drive")
        for end in ("MAP_TIMING speed ms=10800", "Tear Down", "error: -[Suite failure]", "Test Case 'next'"):
            self.assertIsNone(sample_phase(tap + end, 15))

    def test_pause_lookup_excludes_planned_observation_and_teardown(self):
        start = ("Test Case '-[Suite testEndingPausedRouteKeepsConfirmingTheSamePoint]' started.\n"
                 'Tap "Start route" Button\n')
        lookup = ('Find the Button (Elements matching predicate '
                  '\'label == "Pause" AND identifier == "session.pause"\')\n')
        stalled = start + lookup
        self.assertEqual(sample_phase(stalled, 8), "route-pause-lookup")
        self.assertIsNone(sample_phase(stalled, 7.99))
        self.assertIsNone(sample_phase(start, 10))
        self.assertIsNone(sample_phase(start + lookup.replace("Pause", "Resume"), 12))
        for tail in ("Tear Down", "Held", "error: -[Suite failure]", "Test Case 'other' started."):
            self.assertIsNone(sample_phase(stalled + tail, 30))

    def test_arrival_only_during_the_final_status_wait(self):
        method = "testDriveSpeedChangesRollThroughZeroWaitAndRestartAfterTimedStop"
        header = f"Test Case '-[Suite {method}]' started.\n"
        before = header + "Added attachment named 'speed-changes-01-driving'\n"
        waiting = before + "Added attachment named 'speed-changes-02-timed-stop'\n"
        self.assertIsNone(sample_phase(before, 40))
        self.assertIsNone(sample_phase(waiting, 24.99))
        self.assertEqual(sample_phase(waiting, 25), "drive-arrival")
        self.assertIsNone(sample_phase(waiting.replace(method, method + "Other"), 35))
        for end in ["DRIVE_STATUS arrival wake=", "Added attachment named 'speed-changes-03-arrival'",
                    "Tear Down", "error: -[Suite failed]", "Test Case '-[Suite testElse]' started.", header]:
            self.assertIsNone(sample_phase(waiting + end, 35))

    def test_stalled_tab_menu_before_a_joystick_settings_tap(self):
        method = "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates"
        header = f"Test Case '-[Suite {method}]' started.\n"
        menu = header + 'Tap "Map, switch tab" Button\n'
        self.assertIsNone(sample_phase(menu, 60))
        pending = menu + "Synthesize event\nWait for app to idle\n"
        self.assertIsNone(sample_phase(pending, 14.99))
        self.assertEqual(sample_phase(pending, 15), "joystick-tab-menu")
        self.assertIsNone(sample_phase(pending.replace(method, method + "Other"), 60))
        settings = pending + "JOYSTICK_SETTINGS_REQUEST\n"
        self.assertEqual(sample_phase(settings, 15), "joystick-settings")
        self.assertIsNone(sample_phase(settings + "JOYSTICK_SETTINGS tapToIdle=1.2", 30))
        for end in ["Tear Down", "error: -[Suite failed]", "Test Case '-[Suite testElse]' started.", header]:
            self.assertIsNone(sample_phase(pending + end, 60))

    def test_speed_menu_observer_follows_the_latest_tap_only(self):
        name = "testManualSpeedAndReturnToLimits"
        header = f"Test Case '-[ElsepinValidationUITests.DriveModeUITests {name}]' started.\n"
        request = 'Tap "route.actions" Button\n'
        result = "DRIVE_MENU tap=1.1 lookup=0.4 state=ready\n"
        self.assertIsNone(sample_phase(header, 19))
        self.assertIsNone(sample_phase(header + request, 7.99))
        self.assertEqual(sample_phase(header + request, 8), "drive-menu")
        again = header + request + result + request
        self.assertEqual(sample_phase(again, 20), "drive-menu")
        self.assertIsNone(sample_phase(again.replace(name, name + "Other"), 20))
        self.assertIsNone(sample_phase(again.replace("DriveModeUITests ", "Other "), 20))
        for end in [result, "Tear Down", "error: -[Suite failed]", "Test Case '-[Suite testElse]' started.", header]:
            self.assertIsNone(sample_phase(again + end, 19))

    def test_joystick_only_between_settings_request_and_status(self):
        name = "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates"
        header = f"Test Case '-[Suite {name}]' started.\n"
        self.assertFalse(opening_joystick_settings(header))
        requested = header + "JOYSTICK_SETTINGS_REQUEST\nTap Settings\n"
        self.assertTrue(opening_joystick_settings(requested))
        self.assertIsNone(sample_phase(requested, 14.99))
        self.assertEqual(sample_phase(requested, 15), "joystick-settings")
        self.assertFalse(opening_joystick_settings(requested.replace(name, name + "Elsewhere")))
        for ending in ["JOYSTICK_SETTINGS tapToIdle=3.1 tapToStatus=5.1", "Tear Down",
                       "error: -[Suite failed]", "Test Case '-[Suite testElse]' started.", header]:
            self.assertFalse(opening_joystick_settings(requested + ending))

    def test_only_active_drive_after_tapping_details(self):
        log = """Test Case '-[Suite testLiveDriveRestoresLegSpeedsAfterManualChanges]' started (Iteration 1 of 2).
        Find the "Route details" Button
        Synthesize event
        Wait for the app to idle
        """
        self.assertTrue(opening(log))
        self.assertIsNone(sample_phase(log, 14.99))
        self.assertEqual(sample_phase(log, 15), "route-open")
        self.assertFalse(opening(log.split("Synthesize")[0]))
        self.assertFalse(opening(log + 'Added attachment named details'))
        self.assertFalse(opening(log + "Test Case '-[Suite testOther]' started."))

    def test_session_sample_requires_live_test_and_start(self):
        for name in ["testMovingPauseResumeAndStop", "testFastMovementSpeedSweepPublishesIntermediateValuesInBothDirections"]:
            header = f"Test Case '-[Suite {name}]' started (Iteration 1 of 2).\n"
            self.assertFalse(session_in_progress(header))
            log = header + 'Tap "validation.start" Button\n'
            self.assertTrue(session_in_progress(log))
            self.assertFalse(session_in_progress(log + "Tear Down"))
            self.assertFalse(session_in_progress(log + "error: -[Suite failed]"))
            self.assertFalse(session_in_progress(log + "Test Case '-[Suite testOther]' started."))
            self.assertFalse(session_in_progress(log.replace(name, name + "Other")))

    def test_selected_simulator_only(self):
        prefix = "/User/Library/Developer/CoreSimulator/Devices/ABC/data/Containers/Bundle/Application/UUID"
        row = f"  621 {prefix}/Elsepin.app/ElsepinValidation"
        self.assertEqual(validation_pid("ABC", row), "621")
        self.assertIsNone(validation_pid("ABC", row + "UITests"))
        self.assertIsNone(validation_pid("XYZ", row))
        self.assertIsNone(validation_pid("ABC", "12 /Applications/Test.app/ElsepinValidation"))

    def test_keep_only_main_thread_symbols(self):
        sample = """Path: /private/test
        32 Thread_100 DispatchQueue_1: com.apple.main-thread (serial)
          32 start
            31 RoutePlannerSheet.body
            1 /private/source.swift
        32 Thread_101 helper
          32 PrivateCaller
        """
        self.assertEqual(main_thread(sample).split(), ["Main", "thread", "32", "start", "31", "RoutePlannerSheet.body"])
        self.assertEqual(main_thread("Path: /private/test"), "Main thread sample unavailable.")
