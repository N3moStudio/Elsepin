"""Allow one diagnostic batch after an unidentified startup runner failure.

This never changes startup acceptance or its failed exit status. It only permits
collecting evidence from independent synthetic marker fixtures on the same device.
"""
import argparse
import json
import os
from pathlib import Path

from responsiveness_ci import (MAX_JSON_BYTES, STARTUP, failure_category,
                               known_test, read_json, summary_counts)


def eligibility(directory):
    try:
        if read_json(directory / "selection.json") != [STARTUP]:
            return False, "invalid_selection"
        outcome = read_json(directory / "exit.json")
        if (not isinstance(outcome, dict)
                or set(outcome) - {"exit_code", "timed_out", "launch_failed"}
                or type(outcome.get("exit_code")) is not int
                or outcome["exit_code"] != 65
                or outcome.get("timed_out") is not False
                or outcome.get("launch_failed", False) is not False):
            return False, "ineligible_process_result"
        summary = read_json(directory / "summary.json")
        if summary_counts(summary) != (0, 1, 0):
            return False, "ineligible_summary"
        failures = summary.get("testFailures")
        if not isinstance(failures, list) or len(failures) != 1:
            return False, "ineligible_failure"
        failure = failures[0]
        if (not isinstance(failure, dict)
                or known_test(failure.get("testIdentifierString"))
                or known_test(failure.get("testName"))
                or not isinstance(failure.get("failureText"), str)
                or len(failure["failureText"]) > 4096
                or failure_category(failure["failureText"]) != "runner_or_process_failure"):
            return False, "ineligible_failure"
        log_path = directory / "xcode.log"
        if not log_path.is_file() or not 0 < log_path.stat().st_size <= MAX_JSON_BYTES:
            return False, "unavailable_log"
        with log_path.open("rb") as file:
            raw = file.read(MAX_JSON_BYTES + 1)
        if not 0 < len(raw) <= MAX_JSON_BYTES:
            return False, "unavailable_log"
        # Reject any observed test entry or app-phase output, including records
        # that the bounded public log projector would intentionally omit.
        if any(token in raw for token in (b"Test Case ", b"ELSEPIN_UI_PHASE", b"error: -[")):
            return False, "test_execution_observed"
        return True, "unidentified_runner_failure"
    except (OSError, ValueError, TypeError):
        return False, "unavailable_evidence"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    args = parser.parse_args(argv)
    eligible, reason = eligibility(args.directory)
    print("MARKER_DIAGNOSTIC " + json.dumps({
        "eligible": eligible, "reason": reason, "acceptance": False,
    }, sort_keys=True), flush=True)
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        try:
            with open(output, "a", encoding="utf-8", newline="\n") as file:
                file.write("eligible=" + str(eligible).lower() + "\n")
        except OSError:
            print('MARKER_DIAGNOSTIC {"eligible":false,"reason":"output_unavailable","acceptance":false}')
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
