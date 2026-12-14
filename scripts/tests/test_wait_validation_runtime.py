import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from contextlib import redirect_stdout

SCRIPT = Path(__file__).resolve().parents[1] / "wait_validation_runtime.py"
SPEC = importlib.util.spec_from_file_location("wait_validation_runtime", SCRIPT)
runtime = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runtime)
SELECTED = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
PRIVATE = "/private/DO-NOT-PRINT"


def image(state="Ready", version="27.2", platform=runtime.PLATFORM, path=PRIVATE):
    return {"state": state, "version": version, "platformIdentifier": platform, "mountPath": path}


class Clock:
    def __init__(self):
        self.now = 0
        self.sleeps = []

    def __call__(self):
        return self.now

    def sleep(self, duration):
        self.sleeps.append(duration)
        self.now += duration


class RuntimeReadinessTests(unittest.TestCase):
    def run_gate(self, inventories, requested=None, accessible=lambda path: True, cost=0):
        clock, calls = Clock(), []
        values = iter(inventories)
        last = None

        def runner(command, **kwargs):
            nonlocal last
            calls.append((command, kwargs))
            try:
                last = next(values)
            except StopIteration:
                pass
            if isinstance(last, subprocess.TimeoutExpired):
                clock.now += kwargs["timeout"]
                raise last
            clock.now += cost
            if isinstance(last, Exception):
                raise last
            if isinstance(last, subprocess.CompletedProcess):
                return last
            raw = last if isinstance(last, bytes) else json.dumps(last).encode()
            return subprocess.CompletedProcess(command, 0, raw, PRIVATE.encode())

        output = io.StringIO()
        with redirect_stdout(output):
            code = runtime.wait_for_runtime(requested, runner=runner, clock=clock,
                                             sleep=clock.sleep, accessible=accessible)
        self.assertNotIn(PRIVATE, output.getvalue())
        return code, calls, clock, output.getvalue()

    def test_waits_for_copying_duplicate_then_accepts_ready_and_unusable(self):
        # A Ready copy alone must not hide a concurrently changing duplicate.
        code, calls, clock, output = self.run_gate([
            {"active": image(), "duplicate": image("Copying")},
            {"active": image(), "duplicate": image("Unusable")},
        ], SELECTED)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 2)
        self.assertEqual(clock.sleeps, [2])
        self.assertIn('"status": "waiting"', output)
        self.assertIn('"status": "ready"', output)
        self.assertTrue(all(c[0] == ["xcrun", "simctl", "runtime", "list", "-j"] for c in calls))
        self.assertTrue(all(c[1]["timeout"] == 20 for c in calls))

    def test_selected_version_cannot_pass_with_only_another_usable_runtime(self):
        code, calls, _, _ = self.run_gate([
            {"old": image(version="27.0"), "wanted": image("Unusable")},
            {"old": image(version="27.0"), "wanted": image()},
        ], SELECTED)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 2)

    def test_missing_mount_and_unknown_state_wait_until_observable_readiness(self):
        code, calls, _, _ = self.run_gate([
            {"active": image(path=None)},
            {"active": image(path="relative/private")},
            {"active": image("FutureState")},
            {"active": image(path="/unavailable")},
            {"active": image()},
        ], accessible=lambda p: p == PRIVATE)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 5)

    def test_other_platform_transition_does_not_block_ios_scope(self):
        code, calls, _, _ = self.run_gate([{
            "ios": image(), "tv": image("Deleting", platform="com.apple.platform.appletvsimulator"),
        }])
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 1)

    def test_no_ios_or_persistent_transition_cannot_run_past_deadline(self):
        for inventory in ({"tv": image(platform="com.apple.platform.appletvsimulator")},
                          {"active": image(), "duplicate": image("Deleting")}):
            with self.subTest(inventory=inventory):
                code, calls, clock, output = self.run_gate([inventory], cost=3)
                self.assertEqual(code, 1)
                self.assertEqual(clock.now, 120)
                self.assertLessEqual(len(calls), 24)
                self.assertIn('"status": "deadline_exceeded"', output)
                self.assertTrue(all(0 < c[1]["timeout"] <= 20 for c in calls))

    def test_malformed_empty_and_nonzero_output_fail_closed_without_leaking(self):
        samples = [b"PRIVATE /private/DO-NOT-PRINT", {}, [], {"bad": []},
                   {"bad": {"platformIdentifier": runtime.PLATFORM}},
                   subprocess.CompletedProcess([], 1, PRIVATE.encode(), PRIVATE.encode())]
        for sample in samples:
            with self.subTest(sample=type(sample).__name__):
                code, calls, clock, _ = self.run_gate([sample])
                self.assertEqual(code, 1)
                self.assertEqual(len(calls), 1)
                self.assertEqual(clock.sleeps, [])

    def test_timed_out_inventory_can_recover_within_the_same_deadline(self):
        code, calls, clock, output = self.run_gate([
            subprocess.TimeoutExpired(PRIVATE, 20, output=PRIVATE),
            {"active": image()},
        ], SELECTED)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 2)
        self.assertEqual(clock.now, 22)
        self.assertEqual(clock.sleeps, [2])
        self.assertEqual([call[1]["timeout"] for call in calls], [20, 20])
        self.assertIn('"status": "command_timed_out"', output)
        self.assertIn('"status": "ready"', output)

    def test_repeated_timeouts_use_remaining_budget_without_an_extra_command(self):
        code, calls, clock, output = self.run_gate([
            subprocess.TimeoutExpired(PRIVATE, 20, output=PRIVATE),
        ])
        self.assertEqual(code, 1)
        self.assertEqual(clock.now, 120)
        self.assertEqual([call[1]["timeout"] for call in calls], [20, 20, 20, 20, 20, 10])
        self.assertEqual(clock.sleeps, [2, 2, 2, 2, 2])
        self.assertIn('"status": "deadline_exceeded"', output)

    def test_ready_inventory_returned_after_deadline_still_fails(self):
        # A delayed process reap or host scheduling pause must not extend the gate.
        code, calls, clock, output = self.run_gate([{"active": image()}], cost=121)
        self.assertEqual(code, 1)
        self.assertEqual(len(calls), 1)
        self.assertEqual(clock.sleeps, [])
        self.assertIn('"status": "deadline_exceeded"', output)
        self.assertNotIn('"status": "ready"', output)

    def test_unavailable_command_fails_immediately_without_retry(self):
        code, calls, clock, output = self.run_gate([OSError(PRIVATE), {"active": image()}])
        self.assertEqual(code, 1)
        self.assertEqual(len(calls), 1)
        self.assertEqual(clock.sleeps, [])
        self.assertIn('"status": "command_unavailable"', output)

    def test_invalid_requested_runtime_never_starts_command(self):
        for value in ("", "27.2", PRIVATE, "com.apple.CoreSimulator.SimRuntime.tvOS-27-2"):
            code, calls, _, output = self.run_gate([], value)
            self.assertEqual(code, 1)
            self.assertEqual(calls, [])
            self.assertIn('"status": "invalid_runtime"', output)


if __name__ == "__main__":
    unittest.main()
