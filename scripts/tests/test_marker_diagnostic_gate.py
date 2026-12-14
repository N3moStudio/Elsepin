import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import allow_marker_diagnostic as gate


class MarkerDiagnosticGateTests(unittest.TestCase):
    def seed(self, directory):
        root = Path(directory)
        fixtures = {
            "selection.json": [gate.STARTUP],
            "exit.json": {"exit_code": 65, "timed_out": False},
            "summary.json": {"passedTests": 0, "failedTests": 1, "skippedTests": 0,
                             "testFailures": [{"failureText": "The test runner unexpectedly exited."}]},
        }
        for name, value in fixtures.items():
            (root / name).write_text(json.dumps(value), encoding="utf-8")
        (root / "xcode.log").write_text("Private runner details must never be forwarded.\n", encoding="utf-8")
        return root, fixtures

    def test_only_unidentified_completed_runner_failure_qualifies(self):
        with tempfile.TemporaryDirectory() as directory:
            root, _ = self.seed(directory)
            self.assertEqual(gate.eligibility(root), (True, "unidentified_runner_failure"))

    def test_watchdog_launch_failure_invalid_process_and_other_selection_are_rejected(self):
        for outcome in ({"exit_code": 124, "timed_out": True},
                        {"exit_code": 65, "timed_out": True},
                        {"exit_code": 65, "timed_out": False, "launch_failed": True},
                        {"exit_code": 65}, {"exit_code": "65", "timed_out": False},
                        {"exit_code": 0, "timed_out": False}):
            with self.subTest(outcome=outcome), tempfile.TemporaryDirectory() as directory:
                root, _ = self.seed(directory)
                (root / "exit.json").write_text(json.dumps(outcome), encoding="utf-8")
                self.assertFalse(gate.eligibility(root)[0])
        with tempfile.TemporaryDirectory() as directory:
            root, _ = self.seed(directory)
            (root / "selection.json").write_text('["unrelated"]', encoding="utf-8")
            self.assertFalse(gate.eligibility(root)[0])

    def test_identified_test_assertions_skips_and_observed_execution_are_rejected(self):
        edits = [{"passedTests": 1}, {"failedTests": 2}, {"skippedTests": 1},
                 {"testFailures": [{"failureText": "The test runner crashed.", "testName": gate.STARTUP}]},
                 {"testFailures": [{"failureText": "XCTAssertTrue failed"}]},
                 {"testFailures": [{"failureText": "Failed to launch the app"}]},
                 {"testFailures": []}]
        for edit in edits:
            with self.subTest(edit=edit), tempfile.TemporaryDirectory() as directory:
                root, fixtures = self.seed(directory)
                (root / "summary.json").write_text(json.dumps(fixtures["summary.json"] | edit), encoding="utf-8")
                self.assertFalse(gate.eligibility(root)[0])
        for record in ("Test Case '-[Example testOne]' started.",
                       "ELSEPIN_UI_PHASE startup_control launch_requested elapsed_seconds=0.1",
                       "ELSEPIN_UI_PHASE malformed", "error: -[Example testOne] assertion"):
            with self.subTest(record=record), tempfile.TemporaryDirectory() as directory:
                root, _ = self.seed(directory)
                (root / "xcode.log").write_text(record, encoding="utf-8")
                self.assertFalse(gate.eligibility(root)[0])

    def test_missing_malformed_and_oversized_evidence_never_qualifies(self):
        for name in ("selection.json", "exit.json", "summary.json", "xcode.log"):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as directory:
                root, _ = self.seed(directory)
                (root / name).unlink()
                self.assertFalse(gate.eligibility(root)[0])
                (root / name).write_text("", encoding="utf-8")
                self.assertFalse(gate.eligibility(root)[0])
        with tempfile.TemporaryDirectory() as directory:
            root, _ = self.seed(directory)
            (root / "summary.json").write_text("not JSON", encoding="utf-8")
            self.assertFalse(gate.eligibility(root)[0])
        with tempfile.TemporaryDirectory() as directory:
            root, _ = self.seed(directory)
            (root / "xcode.log").write_bytes(b"x" * (gate.MAX_JSON_BYTES + 1))
            self.assertFalse(gate.eligibility(root)[0])

    def test_cli_emits_only_fixed_decision_and_never_changes_failed_outcome(self):
        with tempfile.TemporaryDirectory() as directory:
            root, _ = self.seed(directory)
            original = (root / "exit.json").read_bytes()
            output_path = root / "github-output"
            output = io.StringIO()
            with patch.dict(os.environ, {"GITHUB_OUTPUT": str(output_path)}), redirect_stdout(output):
                self.assertEqual(gate.main(["--directory", str(root)]), 0)
            self.assertEqual(output_path.read_text(encoding="utf-8"), "eligible=true\n")
            self.assertNotIn("Private", output.getvalue())
            self.assertIn('"acceptance": false', output.getvalue())
            self.assertEqual((root / "exit.json").read_bytes(), original)


if __name__ == "__main__":
    unittest.main()
