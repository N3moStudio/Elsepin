import importlib.util
import io
from pathlib import Path
import subprocess
import unittest
from contextlib import redirect_stdout

SCRIPT = Path(__file__).resolve().parents[1] / "prepare_validation_runtime_cache.py"
SPEC = importlib.util.spec_from_file_location("prepare_validation_runtime_cache", SCRIPT)
cache = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cache)
PRIVATE = "DO-NOT-PRINT /private/path"


class RuntimeCachePreparationTests(unittest.TestCase):
    def invoke(self, outcome, elapsed=1):
        calls = []
        times = iter((0, elapsed))
        def runner(command, **kwargs):
            calls.append((command, kwargs))
            if isinstance(outcome, Exception):
                raise outcome
            return subprocess.CompletedProcess(command, outcome, PRIVATE, PRIVATE)
        output = io.StringIO()
        with redirect_stdout(output):
            code = cache.prepare(runner=runner, clock=lambda: next(times))
        self.assertNotIn(PRIVATE, output.getvalue())
        self.assertEqual(len(calls), 1)
        return code, calls[0], output.getvalue()

    def test_supported_command_is_bounded_and_discards_host_output(self):
        code, call, output = self.invoke(0)
        self.assertEqual(code, 0)
        self.assertEqual(call[0], ["xcrun", "simctl", "runtime", "dyld_shared_cache", "update", "--all"])
        self.assertEqual(call[1]["timeout"], 180)
        self.assertEqual(call[1]["stdout"], subprocess.DEVNULL)
        self.assertEqual(call[1]["stderr"], subprocess.DEVNULL)
        self.assertIn('"status": "ready"', output)

    def test_failures_remain_failures_and_are_not_retried(self):
        for outcome in (1, OSError(PRIVATE), subprocess.TimeoutExpired(PRIVATE, 180, output=PRIVATE)):
            with self.subTest(outcome=type(outcome).__name__):
                code, _, output = self.invoke(outcome)
                self.assertEqual(code, 1)
                self.assertNotIn('"status": "ready"', output)

    def test_late_success_cannot_pass_the_deadline(self):
        code, _, output = self.invoke(0, elapsed=181)
        self.assertEqual(code, 1)
        self.assertIn('"status": "timed_out"', output)


if __name__ == "__main__":
    unittest.main()
