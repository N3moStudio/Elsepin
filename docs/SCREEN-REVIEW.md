# Elsepin screen review

Run this with the user’s requested UI work. The review stops after one inspection and, only where warranted, one focused recheck. It has no background schedule.

## First pass

1. **Choose real tasks.** Write down every changed user-facing feature and affected entry point. Include the previous screen, what a first-time user would tap, the expected result and how to get back. Include realistic starting states such as no saved pins, a mixed route or a trip already in motion. Reuse standard iPhone text and the current appearance. Use disposable data.
2. **Exercise the controls.** Use the native simulator and XCTest. For each changed menu, open it from its parent, choose the changed actions, check their effects, back out and reopen. Test Cancel as well as success. Try an unavailable state when relevant. Check the end state with assertions. Capture the menu before tapping, the destination and the return or saved state. Capture a failing state before dismissal. Avoid collecting credentials or real locations. A mounted screen alone proves very little.
3. **Read the evidence.** Inspect every captured frame, including failures and retries, in context. Predict the next action from the visible labels before looking at the next frame. Compare against the design guide and a nearby working screen. Check full-row taps, spacing, divider alignment, contrast, keyboard overlap, Back, Stop and whether a tap silently starts travel or loses work. Check timing with measurements if lag is reported. A screenshot cannot establish latency.
4. **Triage by impact.** Fix a blocked task, lost state, wrong result, misleading label, obscured action or a demonstrated inconsistency with the agreed design. Keep a short record of the exact tap, actual result, expected result and evidence. Leave subjective alternatives alone unless the user requests a comparison. Discard changes whose only justification is that a screen could look different.

## One recheck, then stop

If the first pass is clean, finish there. Otherwise make one batch of corrections, add a regression assertion and repeat the affected flows plus directly dependent actions with the same fixtures. Compare corresponding frames. Stop at the second inspection. Report unresolved defects, skipped tests, infrastructure failures and missing screenshots separately. Avoid repeating a failed test just to obtain a green result. A runner failure before any test starts is a setup issue. Diagnose it before changing hosts.

Record the branch, source revision, run links, first and repeat outcomes and any open issues in [the ledger](CHANGE-LEDGER.md). Tell the user which actions were checked and which still require a phone. Leave only genuinely device-dependent checks such as a signed external VPN handoff or silent-switch audio. Keep screenshots and raw logs local. No automatic releases.

## Repeatable commands

Use the review branch listed in [current work](CURRENT-WORK.md). The GitHub commands below use the existing validation workflow, without packaging. Run a workflow only for authorized testing. Pick targeted IDs from the relevant suites in `scripts/screen_audit.py` or directly from `Validation/UITests`. The following is a small planner example.

```sh
python3 scripts/screen_audit.py --suite planner
branch=$(git branch --show-current)
tests=ElsepinFlowUITests/testNextRouteAndSmoothingExplainTheirActions,ElsepinFlowUITests/testSecondaryRouteMapsReuseGeometryAndKeepControls
gh workflow run validate-native.yml --ref "$branch" -f ui_focus=recovery-130 \
  -f simulator_runner=macos-26-intel -f validate_device=false -f ui_test="$tests"
gh run list --branch "$branch" --workflow validate-native.yml --limit 5
```

Match the run to the pushed commit. Wait for it to finish, including failed steps. With the actual run number in `RUN`, extract the native evidence in an empty directory. For a recheck use a different directory in the download command.

```sh
mkdir -p .build/review
gh run download "$RUN" -n simulator-validation-evidence -D .build/review/first
python3 scripts/review_screens.py .build/review/first > .build/review/first.html
# Only after the targeted recheck and its download
python3 scripts/review_screens.py .build/review/second --previous .build/review/first > .build/review/compare.html
```

If XCTest lists screenshots it did not include in the archive, add `--show-missing` to the review command. The missing images stay marked in sequence. Check the available count before recording visual results.

Open the local HTML alongside the original files. The index reads XCTest outcomes and chronologically ordered image attachments. Check any missing states against the selected test, log and capture list. A missing frame leaves that visual question open. The index cannot judge usability. Record that judgment after inspecting the images.

For example, the path **Plan a route → Options → ⓘ → OK** should keep the switch unchanged. Look at the closed and expanded rows, explanation and return. For **Your route → Edit leg → Cancel**, check that travel continues and both Pause and End remain reachable. Those actions catch problems that a check for the menu title would miss.
