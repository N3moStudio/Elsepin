import unittest
from scripts.sample_route_open import main_thread, opening, opening_joystick_settings, session_in_progress, validation_pid


class RouteOpenTests(unittest.TestCase):
    def test_joystick_only_between_settings_request_and_status(self):
        name = "testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates"
        header = f"Test Case '-[Suite {name}]' started.\n"
        self.assertFalse(opening_joystick_settings(header))
        requested = header + "JOYSTICK_SETTINGS_REQUEST\nTap Settings\n"
        self.assertTrue(opening_joystick_settings(requested))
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
