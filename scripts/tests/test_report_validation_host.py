import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "report_validation_host.py"
SPEC = importlib.util.spec_from_file_location("report_validation_host", SCRIPT)
host = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(host)
PRIVATE = "DO-NOT-PRINT /private/name"
OWNED = "11111111-1111-4111-8111-111111111111"
OTHER = "22222222-2222-4222-8222-222222222222"
WATCH = "33333333-3333-4333-8333-333333333333"
VM = """Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                               10.
Pages active:                             20.
Pages inactive:                           30.
Pages speculative:                         4.
Pages wired down:                          5.
Pages occupied by compressor:              6.
"""


class HostObservationTests(unittest.TestCase):
    def test_numeric_parsers_preserve_units_and_do_not_treat_rss_as_unique_memory(self):
        self.assertEqual(host.parse_hardware("17179869184\n3\n"), {"memory_bytes": 17179869184, "logical_cpus": 3})
        vm = host.parse_vm(VM)
        self.assertEqual(vm["free_bytes"], 163840)
        self.assertEqual(vm["compressor_bytes"], 98304)
        self.assertEqual(host.parse_swap("total = 1.00G used = 256.00M free = 768.00M (encrypted)"),
                         {"total_bytes": 1073741824, "used_bytes": 268435456, "free_bytes": 805306368})
        self.assertEqual(host.parse_processes(" 110.5 4096\n 0.0 1024\n"),
                         {"count": 2, "cpu_percent_sum": 110.5, "rss_bytes_sum": 5242880})

    def test_malformed_partial_or_negative_measurements_are_not_reported_as_zero(self):
        cases = [(host.parse_hardware, "-1\n3"), (host.parse_hardware, "0\n3"),
                 (host.parse_vm, VM.replace("Pages free:", "PRIVATE:")),
                 (host.parse_vm, VM + "Pages free: 10.\n"),
                 (host.parse_swap, "total = nanM used = 0M free = 0M"),
                 (host.parse_processes, "nan 1"), (host.parse_processes, "1 -1"),
                 (host.parse_processes, "1 2 " + PRIVATE), (host.parse_processes, "")]
        for parser, value in cases:
            with self.subTest(parser=parser.__name__, value=value):
                with self.assertRaises(ValueError):
                    parser(value)

    def test_collect_only_invokes_read_only_numeric_commands_and_never_leaks_errors(self):
        calls = []
        def runner(command, **kwargs):
            calls.append((command, kwargs))
            return subprocess.CompletedProcess(command, 1, PRIVATE.encode(), PRIVATE.encode())
        record = host.collect("setup_failure", runner=runner, loadavg=lambda: (1.0, 2.0, 3.0))
        self.assertNotIn(PRIVATE, repr(record))
        self.assertEqual([c[0] for c in calls], [["sysctl", "-n", "hw.memsize", "hw.ncpu"], ["vm_stat"],
                                              ["sysctl", "-n", "vm.swapusage"], ["ps", "-axo", "pcpu=,rss="],
                                              ["xcrun", "simctl", "list", "devices", "-j"]])
        self.assertTrue(all(0 < c[1]["timeout"] <= 5 for c in calls))
        self.assertTrue(all(record[k]["status"] == "command_failed" for k in ("hardware", "vm", "swap", "processes")))

    def test_total_deadline_caps_later_commands_and_prevents_late_data_being_accepted(self):
        now, limits = [0], []
        def clock():
            return now[0]
        def runner(command, **kwargs):
            limits.append(kwargs["timeout"])
            now[0] += 7  # Includes OS scheduling overhead outside child runtime.
            return subprocess.CompletedProcess(command, 0, b"0", b"")
        record = host.collect("pre_boot", runner=runner, clock=clock, loadavg=lambda: (0.0, 0.0, 0.0))
        self.assertEqual(limits, [5, 5, 5])
        self.assertEqual(record["swap"]["status"], "deadline_exceeded")
        self.assertEqual(record["processes"]["status"], "deadline_exceeded")
        self.assertEqual(record["devices"]["status"], "deadline_exceeded")
        self.assertEqual(record["elapsed_seconds"], 21)

    def test_each_timeout_is_reported_without_retries_or_raw_output(self):
        calls = []
        def runner(command, **kwargs):
            calls.append(command)
            raise subprocess.TimeoutExpired(command, kwargs["timeout"], output=PRIVATE, stderr=PRIVATE)
        record = host.collect("post_boot", runner=runner, loadavg=lambda: (0.0, 0.0, 0.0))
        self.assertEqual(len(calls), 5)
        self.assertNotIn(PRIVATE, repr(record))
        self.assertTrue(all(record[k]["status"] == "timed_out" for k in ("hardware", "vm", "swap", "processes")))

    def test_missing_tools_and_invalid_load_are_unavailable_not_fabricated(self):
        def runner(*args, **kwargs):
            raise OSError(PRIVATE)
        record = host.collect("pre_boot", runner=runner, loadavg=lambda: (float("nan"), 0.0, 0.0))
        self.assertEqual(record["load"], {"status": "unavailable"})
        self.assertEqual(record["hardware"], {"status": "unavailable"})
        self.assertNotIn(PRIVATE, repr(record))

    def test_diagnostic_cli_exits_success_even_for_unexpected_observer_failure(self):
        output = io.StringIO()
        with patch.object(host, "collect", side_effect=RuntimeError(PRIVATE)), redirect_stdout(output):
            code = host.main(["--phase", "setup_failure"])
        self.assertEqual(code, 0)
        self.assertNotIn(PRIVATE, output.getvalue())
        self.assertIn('"status": "unavailable"', output.getvalue())

    def test_device_inventory_distinguishes_owned_and_other_boots_without_identifiers(self):
        data = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
                {"udid": OWNED, "state": "Shutdown", "name": PRIVATE},
                {"udid": OTHER, "state": "Booted", "name": PRIVATE}],
            "com.apple.CoreSimulator.SimRuntime.watchOS-27-2": [
                {"udid": WATCH, "state": "Booted", "name": PRIVATE}],
        }}
        result = host.parse_devices(json.dumps(data), OWNED.lower())
        self.assertEqual(result, {"booted_total": 2, "booted_ios": 1, "owned_present": 1,
                                  "owned_booted": 0, "owned_shutdown": 1, "owned_transitioning": 0})
        self.assertNotIn(PRIVATE, repr(result))
        self.assertNotIn(OWNED, repr(result))
        data["devices"]["com.apple.CoreSimulator.SimRuntime.iOS-27-2"][0]["state"] = "Booting"
        self.assertEqual(host.parse_devices(json.dumps(data), OWNED)["owned_transitioning"], 1)

    def test_absent_owned_device_is_distinct_from_malformed_or_duplicate_inventory(self):
        self.assertEqual(host.parse_devices('{"devices": {}}', OWNED)["owned_present"], 0)
        for data in ({}, {"devices": []}, {"devices": {"runtime": [{"udid": PRIVATE, "state": "Booted"}]}},
                     {"devices": {"runtime": [{"udid": OWNED, "state": "Booted"}] * 2}}):
            with self.subTest(data=data):
                with self.assertRaises(ValueError):
                    host.parse_devices(json.dumps(data), OWNED)


if __name__ == "__main__":
    unittest.main()
