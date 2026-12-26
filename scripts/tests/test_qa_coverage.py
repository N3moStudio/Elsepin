"""Keep the 18 original cases separate from additional checks and retries."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "qa"))
import cases


class NativeCoverageTests(unittest.TestCase):
    def test_exact_coverage_and_separate_reset(self):
        groups = cases.groups()
        methods = [test for group in ("qa-core", "qa-pan", "qa-saved-widget", "qa-custom-widget")
                   for test in groups[group]]
        self.assertEqual(len(set(methods)), 18)
        self.assertCountEqual(methods, groups["qa-18"])
        self.assertEqual(len(groups["qa-guardrails"]), 6)
        self.assertTrue(set(methods).isdisjoint(groups["qa-guardrails"]))
        self.assertIn("ElsepinFlowUITests/testFastMovementSpeedSweepPublishesIntermediateValuesInBothDirections",
                      methods)
        self.assertIn("ElsepinFlowUITests/testMovementSpeedResetRestoresModeDefault", groups["qa-guardrails"])

    def test_a_retry_or_incomplete_result_is_never_a_clean_pass(self):
        method = cases.groups()["qa-pan"][0]
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            selection = folder / "selected-tests.txt"
            selection.write_text(method + "\n")
            log = folder / "ui-tests.log"
            def run(*states):
                log.write_text("".join(f"Test Case '-[{method.replace('/', ' ')}]' {s}\n" for s in states))
                cases.check_results(folder, "qa-pan")
            with self.assertRaises(ValueError):
                cases.check_results(folder, "qa-pan")
            for history in [(), ("started",), ("skipped",), ("failed",), ("failed", "passed"),
                            ("passed", "started"), ("passed", "passed")]:
                with self.subTest(history=history), self.assertRaises(ValueError):
                    run(*history)
            run("started", "passed")
            selection.write_text(method + "\n" + cases.GUARDS[2] + "\n")
            with self.assertRaisesRegex(ValueError, "Wrong XCTest selection"):
                run("passed")
