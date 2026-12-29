# Elsepin native review

See the [simulator results and screenshot findings](NATIVE-RESULTS.md) for the work after build 145. Each case links to the run and lists every attempt.

Use `python3 qa/cases.py --check` to verify the 18 historical selectors and six separate guardrails. The fixed historical set includes the fast slider sweep. The usual speed reset belongs to the guardrails. The original observations are cross-revision history. Record the current revision and every attempt before drawing conclusions.

For an exact group, run `python3 qa/cases.py qa-pan --results PATH` with the corresponding group name and evidence folder. It reads the selection and raw test log and requires one clean pass per method. A retry-pass still needs review. A larger run that includes the group needs a separate check of each method.

For [focused rechecks](../docs/BUILDING.md#focused-simulator-checks), check the downloaded log with `python3 scripts/screen_audit.py --selected-ui="$UI_TEST" --results PATH`. Use the exact request order. A skipped, missing, repeated or unexpected UI method fails this check. Open the review page and read all available captures. It loads full-size files as they approach the viewport.

Use [the screen procedure](../docs/SCREEN-REVIEW.md) and [review rubric](REVIEW.md) for real captures. In the existing Validate Elsepin workflow, use the comma-separated recovery-130 selection for core and reset checks, single for each system widget on a fresh simulator, and build-119-motion for the route seek suite. The live cycling case requires actual Apple responses. A labeled walking fallback remains a failure of that canary. Keep retries visible and treat missing or skipped cases as unverified.

For a disposable Mac run, use Python 3.11+, PyYAML, Xcode with a simulator and Metal, XcodeGen, rustup, the pinned Rust toolchain with simulator target and cached Cargo dependencies. Run `python3 qa/mac-qa.py` for the plan and `python3 qa/mac-qa.py --run all` to exercise the groups in separate simulators. This local runner keeps live cycling disabled, so that case remains skipped. It stores evidence and review pages in a new sibling directory. Keep real device data, developer credentials and personal screenshots outside version control.
