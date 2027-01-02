# Elsepin Change Ledger

## Studio DESIGN-001 · native visual review

Studio branch `codex/studio-design001` starts at [01’s frozen source](https://github.com/N3moStudio/Elsepin/commit/0e4cc8f0fee3503eef21da7c80f5185b136ca187). The [UI diff](https://github.com/N3moStudio/Elsepin/compare/0e4cc8f0fee3503eef21da7c80f5185b136ca187...6d78bf52c72a26fe60a152693b380a9e844da579) covers the 16 design boards. All native evidence below uses disposable data. Visual approval, a real phone run and movement authorization are outstanding. No change to the shared material store, Connection UI, signing settings or build number.

| Revision and run | Result and limits |
|---|---|
| [01 frozen · 0e4cc8f](https://github.com/N3moStudio/Elsepin/actions/runs/53254453858) | Library scroll passed. The title swipe left the Switch sheet open. That frame did not prove return. |
| [5aa167b](https://github.com/N3moStudio/Elsepin/actions/runs/53256262402) and [6a31243](https://github.com/N3moStudio/Elsepin/actions/runs/53256766027) | Corrected join gesture compilation. Canceled an intermediate check after spotting a misplaced brace. |
| [27ab1a5 · planning](https://github.com/N3moStudio/Elsepin/actions/runs/53256795105) | Three of four passed. Verified join, cycling, moved point, skipped wait, map stops, 30 seconds, and travel to start with cancellation. Inspection hit the launch timeout before interaction. The café label was clipped and the footer covered On arrival. |
| [27ab1a5 · controls](https://github.com/N3moStudio/Elsepin/actions/runs/53256838834) | Naming and appearance persistence passed. The paused Settings trip encountered Connection lost before the Resume assertion. |
| [30ba136](https://github.com/N3moStudio/Elsepin/actions/runs/53257264255) and [4fc29f8](https://github.com/N3moStudio/Elsepin/actions/runs/53257761729) | Unsigned app and extension plus 1,241 Swift tests passed. Corrected a duplicate test variable. The 50-route Library passed. One inspection showed recovery and the Custom menu remained open in another. |
| [1838d3a](https://github.com/N3moStudio/Elsepin/actions/runs/53259051447) | All three passed. Checked both Edit entrances, Cancel, header drag, updated draft after reopening, explicit return to Park loop, live 42/58 layout, both finishes, pause, resume, Stop confirmation and cancellation. The loss seen previously was not reproduced here. |
| [06987f1](https://github.com/N3moStudio/Elsepin/actions/runs/53259436484) | Unsigned build and 1,241 Swift tests passed. Travel to start, cancellation and the two-stop flow passed, including 30 seconds, Apply to all stops at 15 minutes and a later 2-minute override. On arrival and the café text fit. Connection lost before the other join case could open Library. First combined two-stop image showed the Travel legend overlapping stop 1. |
| [d3bcb20](https://github.com/N3moStudio/Elsepin/actions/runs/53260160278) | Unsigned compilation and Swift tests passed. The camera check reached Connection lost at Switch before opening the wait sheet. Kept this failure separate from evidence about the map. |
| [6d78bf5 · overview](https://github.com/N3moStudio/Elsepin/actions/runs/53261783998) | The two-stop simulator flow passed. Verified the Travel caption clears the first pin by checking native accessibility frames and the screenshot. Reopened the draft, confirmed the wait survived, backed out to the overview and returned to the live map. A DNS failure blocked the separate unsigned build job and its evidence upload. |
| [6d78bf5 · final](https://github.com/N3moStudio/Elsepin/actions/runs/53262404721) | Unsigned production app and extension compiled. The generated project matched the checked-in project. All 1,241 Swift tests and 226 Python tests passed. The join, cycling, retained wait, skipped wait and explicit return passed on this code. The other UI test reached the wait action, then Connection lost replaced the editor before XCTest could set the wheel. The native run was partially successful. The final marker clearance, camera return and on-map Apply to all transaction remain unverified. |
| [3313746 · controls](https://github.com/N3moStudio/Elsepin/actions/runs/53273469346) | Both live-control tests passed. Verified Solid and Liquid Glass, Pause, Resume, persistence and Stop confirmation. An inspection reached the existing Connection lost UI while reopening the draft. The extra device job did not acquire a runner. |
| [3313746 · travel](https://github.com/N3moStudio/Elsepin/actions/runs/53273472017) and [waits](https://github.com/N3moStudio/Elsepin/actions/runs/53273474419) | Three travel tests passed along with isolated and live wait editing. With two stops, Apply to all stops set both to 15 minutes and kept the selected pin in place. Changing just the second to 2 minutes survived review. |
| [3313746 · search and names](https://github.com/N3moStudio/Elsepin/actions/runs/53273477394) | Connection lost interrupted Coffee search. A rename assertion read the Save state before the last deletion reached the alert. The test now waits for the disabled state and still asserts it. |
| [6b112b8 · mode and speed](https://github.com/N3moStudio/Elsepin/actions/runs/53273854498) | Native Back discarded a cycling edit. Done kept it in the approach. The shared leg editor is unchanged. |
| [ef73eb9 · search and waits](https://github.com/N3moStudio/Elsepin/actions/runs/53275450473) and [map](https://github.com/N3moStudio/Elsepin/actions/runs/53275448031) | The live-trip scenario passed Coffee search, placing two stops, 30 seconds, applying and editing waits, then Show route. Join, keep or skip the café, and two-stop editing passed. All 1,241 Swift and 226 Python tests passed. Unsigned app and extension compiled with an identical project. The screenshots exposed a caption touching the first pin. |
| [ef73eb9 · name and return](https://github.com/N3moStudio/Elsepin/actions/runs/53275452860) and [isolated search](https://github.com/N3moStudio/Elsepin/actions/runs/53275455585) | First save, cancel, clearing and rename passed. The separate Library test opened the ordinary planner with the validation start control visible. The additional isolated search job never acquired a Mac. |
| [535b55d · inspect and return](https://github.com/N3moStudio/Elsepin/actions/runs/53278061977) | Passed the full Library → preview → Switch → Edit → Show route path, Cancel, downward dismissal, editing from the preview, reopening the changed draft, and × back to Park loop. Jump was correctly disabled. |
| [535b55d · stop labels](https://github.com/N3moStudio/Elsepin/actions/runs/53277723861) | The join and skip flow passed. Moving the caption off the approach exposed a shortened café title on the right. A separate two-stop attempt reached Connection lost before Switch. Unsigned compilation passed. |
| [e6c7841 · two stops](https://github.com/N3moStudio/Elsepin/actions/runs/53279615929) and [follow-up](https://github.com/N3moStudio/Elsepin/actions/runs/53279618449) | The two-stop flow passed, with the full café title visible and both approach pins clear. Unsigned validation passed with 1,241 Swift and 226 Python checks. The separate join job did not acquire a hosted Mac. The next pass lets the caption use the trailing space reserved by the map. |
| [fce45a8 · two-stop review](https://github.com/N3moStudio/Elsepin/actions/runs/53281257776) | The final two-stop test passed. The new capture shows both numbers and a complete café title, arrival estimate and wait clear of the approach. Verified Edit, Back and return. The unsigned app and extensions compiled. The project matched the checked-in file. All 1,241 Swift and 226 Python tests passed. |
| [fce45a8 · join and skip](https://github.com/N3moStudio/Elsepin/actions/runs/53281255255) | Join, changing the approach to Cycle, Show route, changing the join point to skip the scheduled wait and returning to the live trip passed. The new captures show the complete café name in both cases. Neither final movement action was enabled. |

**Keep open for 01.** Diagnose interruptions at Library, during planning and after Settings. Check recovery’s place label against the saved trip title. Keep the current 5 m drift and endpoint checks, ambiguity handling, 25 m mapped-zone minimum, paused state and route revision checks intact. Before enabling Switch and travel or Start travel route, establish a fresh review, recheck at dispatch and require matching acceptance. Confirm conflict handling for queued continuations and for more than eight pauses when new directions are needed. No automatic switch or fallback to Jump.

**Coverage limits.** The Coffee result and travel path were simulated. Verify external GPX import, real search, offline reroute, stop reorder, pinch and drag, VoiceOver, larger text, partial waits, background survival and phone writes separately. All screenshots and raw data are outside the app repository.

## Connection review after build 180

The review branch builds on the functional work at `699dc2f`. The first Linux pass ran 1,187 Swift tests without failures in a scratch package omitting GPXImportReviewModel and its two Combine-dependent test files. The connection model passed 50 scenarios. The 226 Python tests, source layout, identity and appearance checks passed. The two cellular simulator tests cover the guide, cancellation, independent checks, explicit pin confirmation, one write past the first refresh deadline and Stop. Apple platform and device results are recorded separately when available.

[First Mac pass](https://github.com/N3moStudio/Elsepin/actions/runs/53238928117) on `00c8597` built the unsigned app and extension, passed 1,208 Swift tests and passed two of seven focused simulator cases. Pairing and the manual Airplane Mode pin and Stop flow passed. Three safety fixtures opened on the previously selected Settings tab. The method sheet disappeared. The Shortcut case timed out waiting for probe notifications despite a verified screen. The recheck selects Map explicitly for those fixtures, presents sheets above the list and inspects the actual ordered adapter attempts. It also checks for restored cellular service after manual setup. The seven cases cover the changed shared presentation, cellular checks, timers and recovery. No simulator result proves cellular or VPN access on a phone.

[Focused recheck](https://github.com/N3moStudio/Elsepin/actions/runs/53241971073) on `561b769` built the unsigned app and extension and passed 1,208 Swift tests. Five of seven flows passed on iPhone 17, iOS 26.5. The Shortcut case verified cancellation, recovery, the ordered failed probe, successful retry and fresh check without movement. The manual sequence verified cancellation, one accepted pin with no second write through the refresh interval and confirmed Stop. The pairing sheet stayed open from both sources. Automatic Stop and the unconfirmed-clear tray with Details and Retry passed.

Two checks stopped at accessibility lookups. The LocalDevVPN sheet opened with the correct helper fallback but shared a Check connection identifier with its parent. The timer showed the correct two-hour deadline, but Check in exposed a repeated label without the visible interval. Later source separates the identifiers and supplies the interval value. The last pin screenshot also shows the ordinary Reconnect action. Its resend review was inappropriate for an accepted one-time pin. Keep Stop and Details available without that action. The follow-up also corrects old address and pairing guidance. These changes postdate the two screen runs. Native UI confirmation remains open for those actions. No signed app, real Shortcut, VPN or phone tests.

## After 180 · Local functional review

Branch `codex/functional-core` on `97d1e44`. The pairing changes cover one revision per file change, decoding on refresh, recovery and cleanup. Settings → Connection → Connect over cellular uses the [staged LocalDevVPN flow](CELLULAR-CONNECT.md). In Library → Routes, saved and imported paths can open separately from the trip. A delayed selection cannot switch trips. No signing, packaging or build-number change.

The Linux Swift 6.1.2 scratch package passed 1,181 tests with the project fixtures linked. Its first run lacked app and documentation fixtures. The corrected rerun used the same test sources. The Linux package omits Combine-dependent GPXImportReviewModel.swift, Build92RegressionTests.swift and ReviewHardeningTests.swift. Python passed 226 tests. Identity, layout, appearance, helper archives, whitespace and Swift frontend parsing passed. Syntax parsing cannot establish iOS type correctness.

Six UI method names passed selection validation. The first Mac run is narrowed to two cellular flows with the unsigned device build and SwiftPM. Use selected-ui and the list in [cellular checks](../qa/cellular-review.txt). Inspect the returned screens. Defer pairing navigation, preview during travel, GPX and separate Stop layout checks until the corresponding UI is settled. Physical iPhone evidence remains necessary for the actual Shortcut, local interface readiness, network recovery, private pairing lifecycle, Stop and movement through a route preview. No claim of a fix for the helper staying on Connecting.

## After 180 · Production entitlements

Based on `e629166`. Removed the host debug flag and added a check that the standard XcodeGen project selects the expected host and shared extension files. Reject an enabled or malformed debug flag and a missing or different App Group. Leave the optional development tunnel trial unchanged.

Five of the six new regression checks failed before the fix. All six passed afterward, along with the full 226-test Python suite, identity and source layout checks. These are source checks. The final re-signed host and each extension still need inspection.

## After 180 · Stop and recovery

On the build 180 review baseline at `558269d`, persist the recovery marker as part of write admission. Keep a queued clear eligible after the visible wait, reject stale completions and retain recovery on cleanup failure. Discard stopped trip state before reconciling an orphaned Stop flag. No background expiry or pairing changes.

Linux Swift 6.1.2 passed 117 selected tests including 63 SessionLifetimeTests. The scratch package excluded the Combine-dependent GPX review model and two related test files. The repository Python suite passed 220 tests. Added a simulator check that releases the original clear after Retry appears. The unsigned device build and 1,189 Swift tests passed. The six simulator cases each passed across two runs. Three iOS 27.2 setup failures and physical location restoration remain open. See [current work](CURRENT-WORK.md).

## Build 180 · Minimize UI switch

**Settings → Minimize UI.** The [179 simulator check](https://github.com/N3moStudio/Elsepin/actions/runs/52849538975) started the drag on the switch thumb and returned to Settings with Minimize UI still off. Reserve horizontal drags for switches on this page. Keep the Back button and leading-edge swipe. Restore the previous navigation behavior on exit.

## Build 179 · Joystick at rest

**Map → Joystick → Change travel mode.** [The Drive action disappeared](https://github.com/N3moStudio/Elsepin/actions/runs/52838883349) with a lost connection after a 15.49-second wait. An offline replay kept the point confirmed during the stall after extending the existing stationary refresh to Map. The [replay and limits](../qa/POST-CELLULAR-AUDIT.md#opening-the-joystick-menu) distinguish that fix from the earlier tab stall.

**Settings → Appearance → Location marker.** [The picker test](https://github.com/N3moStudio/Elsepin/actions/runs/52838959345) continued after the initial selection failed. Stop test actions at that failure and record the actual selection and preview from the last predicate reading. Preserve the five-second limits, exact selections and SUV checks. No picker layout change.

## Build 178 · Route handoffs

**Map → Pause during a timed stop.** [Build 177 on iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/52822332246) stopped confirming the museum location after Pause. Retain the timed stop’s confirmation task through Pause and Skip wait. Resume must join it before moving. Test the identity of the live task as well as the location.

**Map → Start next route.** A delayed route worker admitted the initial command more than 40 seconds after a held update finished. Apply the departure deadline at the first write for manual and automatic continuation. Keep Stop and the previous location warning available. See the [evidence and tests](../qa/POST-CELLULAR-AUDIT.md#pausing-and-starting-the-next-trip).

## Build 177 · Post-cellular audit

**Map → Connection lost.** The [saved-route check](https://github.com/N3moStudio/Elsepin/actions/runs/52800862325) showed “Reconnecting keeps the trip paused” over a bright street. A sample of the last words in the simulator capture had roughly 3.2 to 1 contrast between the darkest letter pixels and nearby background. Inherit the primary label color used by the Clear not confirmed explanation. Keep the text, type size, spacing, glass and actions. Require the visible hint to fit above Reconnect before Cancel and Send location.

**Arrival.** The [straight drive](https://github.com/N3moStudio/Elsepin/actions/runs/52798431214) reached Riverside Park, then displayed Connection lost at 0 ft remaining. Confirm an unqueued destination independently of map updates while the app is active. Wait for the last admitted confirmation before Jump or Undo and keep existing Stop, expiry and departure safeguards. See the [stall replay and timing evidence](../qa/POST-CELLULAR-AUDIT.md#holding-the-destination). The simulator now waits for each transition before reading the visible label and checks for confirmation work at both the timed stop and arrival.

**Timed stops.** At the [museum stop](https://github.com/N3moStudio/Elsepin/actions/runs/52789933674) Pause was visible. The simulator stalled, showed Connection lost before the tap and never reached Save. A foreground stop now delegates only the last confirmed point, just as a manual pause does. Keep the same worker through countdown ticks and slider samples. Check a shorter cadence even before settings callbacks run. Join the writer before continuing or jumping and keep all existing expiry limits. The [replay and tests](../qa/POST-CELLULAR-AUDIT.md#keeping-a-timed-stop-connected) distinguish the confirmed gap from the missing simulator log. The updated native checks also require the first timed stop to own the writer.

**Joystick observation.** The [light appearance handoff](https://github.com/N3moStudio/Elsepin/actions/runs/52788037486) missed the first held marker before the test tapped Joystick. The last tree contained a single 44 pt held marker, Stop and command generation 1. The screenshot agrees, but neither proves when it became accessible. Read the markers and generation immediately from a single snapshot and measure each attempt. Reject late completion, missing or duplicate markers and ambiguous command counts. The original five seconds, taps and generation comparisons still apply. A local replay of the test function with simulated snapshots passed 27 timing and identity cases. The dark handoff, single step, paused Jump and Undo and 90 mph turns passed on the first run. No change to how the app steers.

**Saving during a manual speed change.** The [paused-stop recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52774896276) passed. Skip wait held the location until Resume. A drag from 90 to 1 mph persisted across reopening. Restore leg speeds returned to 90 mph. Saving while manually set to 1 mph kept 90 mph in the library. The Save trip alert said it saved the target speed, which could be read as 1 mph. When a manual driving speed is active, explain that the plan is saved and the adjustment applies only to this trip. Preserve the existing name limits, count and validation feedback. A local harness checked the message and save state in 72 cases with missing, planned and manual speeds and new and existing names.

**Test readback.** The [first return recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52774847071) stopped in the planner. The first label read took longer than the five-second limit. A correct selection in the final screenshot could not prove timely feedback. Sample the button immediately after the tap, check the exact label and reject even a correct answer after five seconds. Ten local clock cases passed. Keep the original departure bounds. In the [next build](https://github.com/N3moStudio/Elsepin/actions/runs/52779528384) the new screenshot comparison required the main actor but one caller ran outside it. The helper reads finished screenshots without interacting with the UI. Removing that restriction kept both comparison thresholds. A local reproduction with stub screenshot types caught the original compiler error and accepted both calls in Swift 5 and 6 modes.

**Turning off diagnostic recording.** In the [first simulator check](https://github.com/N3moStudio/Elsepin/actions/runs/52772540316), the app saved a timeline note and the process disappeared when recording switched off. There was no crash stack. The old subscriber removed itself in `deinit`, which [Apple warns can crash](https://developer.apple.com/documentation/metrickit/mxmetricmanager/remove%28_%3A%29). Explicitly unsubscribe while the collector still owns the object. Cancel both modern reporting tasks at the same point. A local replay with a simulated manager saw 200 of 200 legacy removals happen too late before the change, zero afterward and 400 of 400 modern tasks canceled. The native check now requires the app to stay in the foreground and both observers to switch off even on a device that began with recording on. It still checks the saved note after relaunch.

The [follow-up audit](../qa/POST-CELLULAR-AUDIT.md) maps each change to its checks and remaining limits. Inspected the 241 production Swift files by feature and parsed all 406 tracked Swift files at `ab5e27c`. Reproduced issues with disposable fixtures. Retained protocol callbacks, supported compatibility formats, measured UI choices and validation paths. Removed unused widget branding, a redundant control icon, a geometry helper and an unreferenced device checker. Keep the active permission lookup and sample history. The existing file handoff delegate is isolated to the main actor.

**Test and package checks.** The registration check now requires the same expected widget choice on a fresh sample after the first match. Start the two editable gallery checks without an existing widget of that type. Preserve the 22-second tile limit and 20-second live registration limit. Reject an empty simulator upload, a class subtotal with no final Swift suite result, or malformed totals. Before delivering an IPA, check the Share extension alongside the app and widget. An altered Share identifier previously slipped through the appearance check. Build 176 had the correct identifiers. All three target IDs, executable names and linked SDKs passed the strengthened check. Both extension points and versions matched.

**Route handoff.** The [first follow-up run](https://github.com/N3moStudio/Elsepin/actions/runs/52753732731) exposed a doubled location title between the car and the runner. Keep one attached caption while traveling, waiting, pausing or changing routes. Keep the last-known title native. Honor the original next-route deadline even if the main actor is busy. In a controlled replay the observed departure fell from 21.330 to 15.014 seconds. A separate Pause attempt returned null positions for the entire window with 29 seconds still visible. Wait for a finite, enabled button before checking the live hit point. Keep the existing 10-second limit and real tap. Added the last stationary write timing to the log for cases where a long test loses the attachment.

**Test startup.** Skip launching Files only for the clipboard history review and the two in-app unreadable-list checks. The simulator still prepares Files for Save a Copy, system replacements and unknown backup checks. The settings round trip retains its independent file observer. The 40 simulator, selection and packaging checks passed. Related Swift methods can now share one build. A focused request checks every start, pass and final count separately. A stale helper export found on the first run was rebuilt with both manifest checks enabled. One [focused run](https://github.com/N3moStudio/Elsepin/actions/runs/52750809627) lost contact with its Mac during the separate Swift step. The service reported failure after 45 minutes, before any UI checks. No Swift result was returned. Seven earlier successful Swift steps took 81–359 seconds. Run the focused Swift step after screenshot upload with a 20-minute limit, including compilation. Failure in either part still fails the job.

**Backup evidence.** In the [Files run](https://github.com/N3moStudio/Elsepin/actions/runs/52753259876) Cancel preserved the original and created no copy. The 15-second success notice check after Save a Copy failed before the files were checked. GitHub lost the screenshot upload after exporting 100 images. Keep the independent method results. On a failed upload, retry only the transfer once with the same names and retention. Keep the initial failure visible. Choose the app folder explicitly for the local test. Fail on an unexpected overwrite confirmation during Save a Copy. Record which export failed and, after a notice timeout, compare the files when possible without accepting a late result.

**Name an area.** [The three-corner save and discard check](https://github.com/N3moStudio/Elsepin/actions/runs/52765930426) passed, but Save had identical pixels after removing one corner made the shape invalid. Both 72 × 44 pt regions had a brightness range of 222. Match the pin editor’s 40% disabled opacity. The same screenshot comparison now checks Save and the Recently Deleted actions. Invalid areas still cannot be saved. Keep the original three corners after discarding the edit.

**Recently Deleted.** After Deselect All, Restore and Delete permanently looked fully active in the [library screenshots](https://github.com/N3moStudio/Elsepin/actions/runs/52750737663). Accessibility correctly reported both actions disabled. Apply the usual 40% opacity when neither action is available. Compare both button regions in the saved captures. Keep the 44-point targets and confirmation.

**After cancellation.** The cellular data reminder previously stayed until another shortcut succeeded or the app was reset. Acknowledging it now clears just the reminder. A missing tunnel still has its own instructions. In the simulator screenshots, the small shortcut links were hard to read. Use the primary text color. Remove the repeated instruction below “Setup changed — check again”.

**Stop and recovery.** Prevent setup checks, pairing removal, resets and workspace changes from discarding an unresolved clear. Keep repair, reconnect and Retry clear. Only a timely accepted write renews the moving or held session. Use its native receipt time even if the main thread is busy. Do not fill a failed interval on retry. Correct the timeline for accepted, unnecessary, failed and timed-out Stop responses. All eight simulated callback orders and all 50 setup scenarios passed locally. The real device service was not exercised.

**Route and map.** Keep the prepared next route through editing without manufacturing a saved-trip identifier. Drop any third departure. Saving a running route uses the planned first leg. Separate travel mode and routing network during swaps. Guard the directed stop count before changing the draft. Check the reordered leg on paused edits. A nine-stop saved route triggered zero directions requests after the fix. Normalize joystick coordinates near the date line and poles. Include both halves of a [MapKit viewport](https://developer.apple.com/documentation/mapkit/mkmaprect/remainder) across ±180°.

**Library.** Keep damaged pins, areas and recent routes in place. Check destination revisions before mixed import or replacement of an export. Keep the settings-only option. Export holds the pin revision from the start of the read. Recheck a recovery copy before consuming it and keep oversized data available for explicit recovery or discard. All 199 isolated storage checks passed, including three extra revision and recovery cases. Explain which history an import removes, including undated entries. Keep the time labels consistent with Privacy & history. Reset both widget defaults. Preserve custom favorite order when a pin moves. Read Windows and cloud setup files outside the UI thread, enforcing 4 KiB during reading. The app still asks before connecting. Separate stores commit independently. A read failure cannot reconstruct data that has already been lost.

**Performance.** In a Linux fixture, 1,000 restored pins reopened in order after one defaults write. Over five trials the median for repeated serialization alone was 4.04 s. The batch and write took 21.8 ms. Filtering five 100,000-point routes twenty times took 1.35 s with repeated validation and 0.53 ms after validating on entry. Splitting a 256 KiB report took 0.29 ms compared with 42.5 ms. Incident-log scanning times overlapped. Recheck before destructive actions. Choose the nearest visible selection row in one pass. Preserve report chunk bytes and the incident log size limit across file reads. Stop the window touch observer and MetricKit subscriptions when logging is off. These are local measurements, with no inference about phone battery life.

**Windows helper.** Preserve the timestamp of the last completed reading until the refresh returns. A failure or revoked sharing immediately replaces it. Hide readings on shutdown. Four before/after cases reproduced the old missing-reading interval. Fourteen Windows tests, 25 cloud tests and eight cross-language fixtures passed offline. Live accounts were not used.

## Build 176 · Cellular with LocalDevVPN

Added an optional path for a saved pairing, inspired by the [cellular demonstration](https://www.reddit.com/r/sideloaded/comments/1yv08ue/my_locus_fork_can_change_your_iphones_location_on/). Elsepin opens a user-created shortcut through [Apple’s return URL mechanism](https://support.apple.com/guide/shortcuts/use-x-callback-url-apdcd7f20a6f/ios). The iPhone must start with data on. Confirm each action. To avoid cutting off the connection needed by Stop, request VPN restoration separately after stopping. The shortcut can only bring back a personal VPN if its owner configured that action.

The one-use return stays in memory for up to 90 seconds. Only a reminder to check cellular data survives interruption. Ignore output text, unusual URL forms and unrelated requests. After a matching return, wait for unlocked foreground access, compare the current workspace, saved pairing, session and tunnel, then require a detected interface before calling the independent setup check. Invalidate an old verification even when the VPN address stays the same. The shared LocalDevVPN screen now uses the live readiness check.

Passed 15 focused URL and reset cases and all 41 deterministic setup scenarios on Linux, including loss during a handshake and an explicit retry after reconnecting. These checks use test adapters. They do not switch cellular data, run Shortcuts on a phone or establish real pairing.

## Build 175 · Close Follow

**Map → Follow.** The [Intel recording](https://github.com/N3moStudio/Elsepin/actions/runs/52692628217) showed the previous animation ending 16.7 m behind the accepted corner. The next step produced a 40 m offset against a limit of 39 m. Separate frames later in the recording confirmed clipping. React to the confirmed coordinate and match its route distance before committing an urgent camera move. At a sharp vertex, compare both ends of the last step on the same map. Aim only at the confirmed point. Keep the 300 ms interval, energy limits, jump guards, zoom and user control. Sixteen viewport tests and the exact-vertex geometry test passed locally. A local replay delivered the second corner 116 ms after the preceding camera update. The first implementation waited at the incoming coordinate and again at progress. Passing the same projected step to the guarded recheck scheduled it for the remaining 184 ms. All 17 viewport tests, including the new delayed case, passed. The simulator and the signed phone remain separate checks.

The [first build 175 recording](https://github.com/N3moStudio/Elsepin/actions/runs/52697636150) caught the map staying still as the car moved. At 300 m all twelve projection readings were centered. Video still showed clipping. At 170 m two successive readings placed the marker at 569 and 489 pt on a 440 pt screen. On urgent accepted moves, send the same camera to MapKit and the binding. Keep the map reference weak across annotation reuse. Suppress a late duplicate pan only after checking the actual projection, target and heading. The exact-vertex test and all 18 viewport tests passed locally, including the consecutive 170 m steps.

The [direct-camera experiment](https://github.com/N3moStudio/Elsepin/actions/runs/52703075076) showed why a second camera command is insufficient. All 13 readings in the 300 m case were inside, but both recordings still showed right-edge clipping. Removed the extra MapKit command. Once a close drive needs a correction, draw a single badge on the map overlay. Reproject the new and last displayed confirmations together. Switch to the new point as soon as its badge fits, and keep native markers outside active Follow. Replayed both directions and steps spanning the entire screen. The 20 viewport tests and exact-corner check passed locally. If neither point projects, restore the native annotation and retry only on fresh map or route input. A separate local harness exercised 2,880 synthetic handoffs across four layouts. A replay of the placement methods with a test projection confirmed that invalidating both points clears the overlay. Neither harness measures rendering time.

A local replay of two overlapping receipts at 170 m put the car at x = 569 pt while the map centered on the intervening point. Keep one intermediate confirmed point. The same replay now puts the car at x = 220 pt, advances to the final point and never rewinds on a late callback. A repeated progress event preserves the intervening point. Reproject only as needed. The normal case still needs one conversion. Passed 22 focused tests, a replay of the map methods with synthetic projections, and 60,480 projection cases across four viewport sizes.

The [first projected badge](https://github.com/N3moStudio/Elsepin/actions/runs/52708629110) passed every 90 mph sample but failed visual review. At 170 m, the grid stayed still between frames 562 and 563 as the car clipped on the right. A local replay alternating the older and newer projections reproduced a jump to x = 450.4 after a centered reading. During an immediate move to a confirmed point, use the same center for both car and camera. The replay held x = 220 on all four callbacks and returned to ordinary projection on the next small move. The overlapping-receipt and invalid-projection replays and all 23 focused geometry and viewport cases passed. The native check now requires one whole accessible car in every following view, in addition to the previous wide-view checks. Keep separate video review for transient clipping.

On the simulator, watch for all three permission titles while checking that the real authorization callback has enabled Start. The previous consecutive empty waits took 8.43 s on one 45 mph launch. Measure the width before the delayed jump, keep the same drag path and surface an empty or failed export as a failure. The operation deadline, 12 s sampling window, 30 s capture deadline and all previous assertions remain in place.

In the [overlap check](https://github.com/N3moStudio/Elsepin/actions/runs/52711156066), a manual pan still won after a delayed jump. The 45 mph fixed drive missed the movement minimum. The delay occurred before the simulated service was called. In 913 previously recorded acknowledgement intervals all 14 over two seconds came from Intel runs. Those runs varied by simulator, load and revision, so this does not establish cause. The [next recording](https://github.com/N3moStudio/Elsepin/actions/runs/52711683407) showed the car missing at both zooms despite centered readings. On a warm launch the combined permission query took 0.50 s. That measures one query, not total run time.

The [stricter 300 m check](https://github.com/N3moStudio/Elsepin/actions/runs/52715051337) failed at zero visible accessibility markers. In frames 294 and 295 the caption remained while the car disappeared. Pick one renderer before MapKit and the geometry reader evaluate their contents separately. A failed conversion can retain the immediate center only on an exact match to the measured camera. All 24 focused tests and both overlapping-receipt replays passed. The simulator trace records the glyph frame and attachment changes during the existing window. It adds no taps, pauses or release code.

In the [grouped check](https://github.com/N3moStudio/Elsepin/actions/runs/52715099187), the manual-pan case did not reach the jump. Resume was visible, but reading its name and enabled state separately exceeded ten seconds. Check both on the same snapshot of the actual Pause button with the same timeout. The paused speed edit with jump and undo passed. At 45 mph six writes completed during capture. A 7.89 s gap before the next request left two readings after the turn. Retain the minimum of three. At 90 mph the accessible marker in the close case had a center near x = 384 while all 16 recorded coordinates were centered. The screenshot still lacked the car. This run preceded the renderer change.

The [45 mph follow-up](https://github.com/N3moStudio/Elsepin/actions/runs/52727764580) passed the four camera views. At close zoom, the marker switched back to a native annotation six times as conversion failed. A measured camera center can round through map coordinates. A new local test reproduced the marker disappearing with a difference of one floating-point step. Accept up to 2 cm of rounding only for that measured center and the same exact confirmed snap. All 25 focused tests passed. Keep the existing moving caption with the car in Follow. In the earlier close capture their centers were 140 pt apart.

The same run showed a new pan in the correct place but the connection had expired. Under the deliberately withheld reply, the last confirmation reached 17.106 s with 6.801 s pending. The test had started the hold with a confirmation already 10.305 s old. Observe a recent real simulator acknowledgement before tapping Jump. Keep the same checks for the pending message, hittable release, original position, manual pan, accepted destination and final camera. Neither the 12 s command limit nor the connection lifetime changed.

The [pan retest](https://github.com/N3moStudio/Elsepin/actions/runs/52734244097) now requires a recent paused acknowledgement before tapping Jump. This leaves the original simulated loss and pan deadlines intact. The accepted jump moved 1,529 m. The 170 m manual pan showed no drift. The next test timed out before starting playback.

The [first recording after the caption fix](https://github.com/N3moStudio/Elsepin/actions/runs/52735061669) showed one initial grid frame without the car, then the car and caption centered in all 70 remaining frames of the 300 m view. The [previous capture](https://github.com/N3moStudio/Elsepin/actions/runs/52733910575) had no car in 52 playback frames. Both failed the 30 s capture deadline. The new recording contains gaps of up to 1.98 s. A slow capture cannot establish continuous motion.

[45 mph](https://github.com/N3moStudio/Elsepin/actions/runs/52735120135) passed with the caption fix. Two held-to-joystick checks stopped at the first accessibility read. The final pin was visible in both images and in one accessibility tree. The 90 mph test did not complete startup for the wider view. In a separate [paused edit](https://github.com/N3moStudio/Elsepin/actions/runs/52738432415), the simulator held the Jump reply while the previous confirmation expired after 17.329 s. The app correctly reported a lost connection. Kept the original deadlines and Undo assertions.

The [90 mph iOS 26.4.1 recording](https://github.com/N3moStudio/Elsepin/actions/runs/52740251721) passed at 300 and 170 m. From first appearance, the full badge stayed inside for 811 and 1,322 recorded frames respectively. Excluded six initial grid frames before it appeared. Two pre-drive frames shared a timestamp. Kept both and inspected by frame order. Timing gaps remain. This supports the camera position and caption only.

The [first 175 package](https://github.com/N3moStudio/Elsepin/actions/runs/52740452602) found Xcode busy before compilation. The [second](https://github.com/N3moStudio/Elsepin/actions/runs/52742556643) waited for the host instead of terminating any process. Source `6e2708c` and the generated project matched. Verified the encrypted pickup, extracted package and private download. The app and both extensions are ad hoc signed for packaging and need device signing.

## Build 174 · Import, route and connection checks

**Private delivery.** The [package run](https://github.com/N3moStudio/Elsepin/actions/runs/52668672825) compiled production sources at `5080e2d` with the pickup workflow at `9b53e5a`. The generated project matched the tracked copy exactly. Checked the version, arm64 code, icon resources, Metal library, five widget declarations, both app intent queries in both targets and the App Group in all three ad hoc signatures. The private download matched all 25,296,693 bytes. Only a provisioned phone can demonstrate post-signing access.

**Map → Follow.** In the [first close and wide check](https://github.com/N3moStudio/Elsepin/actions/runs/52470179560) all 102 recorded Follow positions at 45 and 90 mph left room for the 38 pt marker. At wide zoom a favorite could cover the car. The moving marker now draws above it. Both wide [90 mph recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52662267215) screenshots show the full car. With Follow on, all 41 sampled centers fit. One close projection reached x = 431 pt on a 440 pt screen just before an immediate recenter. An additional [video check](https://github.com/N3moStudio/Elsepin/actions/runs/52692628217) then exposed a 40 m offset against a 39 m maximum at 66 m. The recording shows actual clipping on later steps. Keep this failure separate from the 47 methods above the supplemental section in the [test record](../qa/NATIVE-RESULTS.md).

**Map → Plan a route.** The [320 pt draft](https://github.com/N3moStudio/Elsepin/actions/runs/52658000566) showed long names, intact Preview and Show start buttons and a 44 pt Reorder target. The first drag moved the rows and their waits, but an enabled-state predicate timed out. The [isolated check](https://github.com/N3moStudio/Elsepin/actions/runs/52663248619) read Apply directly in 0.292 s within the same six-second budget, checked the changed-order notice, then applied and recalculated. Three 8 pt gaps passed at both widths. The simulator host also changed.

**Home Screen → Location shortcut.** In [Debug on iOS 26.4.1](https://github.com/N3moStudio/Elsepin/actions/runs/52658904675), one small icon displayed Riverside Walk with Name only on. One tap opened River Landing and left movement off. The host still saw an old and a new record sharing the same WidgetInfo ID. That failed the exact count. The final four observations followed the fixture’s last refresh. The observer now samples throughout the active test scene. Two readings of the redacted selections and counts must agree. No edits or refreshes are issued by the observer. A local 31-callback replay covered late changes, unset and edited settings, same and distinct IDs, failed reads and cancellation. The phone app has no validation overlay.

**Location shortcut in Release.** The same source and test ran once on each iOS version. On [26.4.1](https://github.com/N3moStudio/Elsepin/actions/runs/52665634041), the app showed two rows and then one. The exact count and selected name held for two consecutive readings without a relaunch. All 26 entity requests for one item returned one item. The tile opened River Landing without starting travel. On [26.5](https://github.com/N3moStudio/Elsepin/actions/runs/52665605123), the extension logged an unregistered WidgetPinEntity identifier immediately before receiving the switch with no destination. Its library was available. No entity query reached Elsepin. The missing choice remains a failure. The two runs used the same SDK and passed the metadata check. A [similar simulator report](https://developer.apple.com/forums/thread/830733) cannot establish the cause on a phone.

**Focused validation.** Across the first 17 runs with screenshots on the iPhone 17 Pro Max simulator, 61,126 of 96,530 combined seconds elapsed before the first runner step. Parallel queues overlap. The median pre-step wait was 57 min 39 s. On nine Apple silicon jobs the median time outside UI execution, exports and standalone Swift tests was 7 min 44 s. The eight Intel jobs ran different checks. These figures describe the earlier runs, with no guaranteed saving for a single dispatch.

[Six compatible Debug checks](https://github.com/N3moStudio/Elsepin/actions/runs/52476362260) now share one build. The three replaced jobs had zero steps and zero artifacts. Keep a separate fresh installation for each Home Screen check. The exact UI and optional Swift preflight runs on Linux before requesting a Mac. Focused UI results require a matching start and exactly one pass. The summary marks unexpected events and results without starts. Replaying 22 archived logs preserved all 74 selected histories. The recheck list excluded clean passes and flagged all 18 jobs with failures or interruptions. The companion Swift gate matched the requested start and pass in four archived Mac logs. It rejects a Release-only benchmark before the Debug package build. Full suites still retain their previous attempts and policies.

In the six-test job, selection and waiting took 40 min 21 s. The Mac spent 7 min 59 s preparing, 15 min 18 s in the UI step and 36 s exporting and finishing. Five passed. Only the interrupted bookmark test ran again from that group. The newer summaries separate the Linux check, approximate time to Mac pickup, preparation and individual test durations. Across 35 jobs, waiting and selection took 65.3% of combined job time. Local replay of 90 selections preserved failures and unfinished tests. The runtime check rejected iOS 27-only selectors in all 35 iOS 26 inventories before simulator creation. In a local replay of 16 backup selectors, six needed no Files launch, nine needed the provider and one needed both the provider and a file observer. The new preparation logic still needs a hosted run.

**Map → Trip recovery.** The saved bookmark ID survived the first save and two relaunches, including the delayed Library read. The first hit test found Resume. A later readiness poll spent its entire deadline on three accessibility queries. The test now asks for the enabled button during a live hit test. The [isolated check](https://github.com/N3moStudio/Elsepin/actions/runs/52658098058) passed. The enabled lookup took 0.126 s. The same 12-second limit, 44-point height, bounds, real tap and movement on the same route still apply.

**Map → Mode & speed.** [Release simulator evidence](https://github.com/N3moStudio/Elsepin/actions/runs/52658073773) showed 31 mph in the draft while preserving the 30 mph plan in Leg movement. A new 32 mph manual target survived closing and reopening. A single Restore tap returned the original target and applied 25 mph at the current location. A single live snapshot resolved the enabled menu row in 1.263 and 0.412 s. XCUITest waited about a minute twice for animation completion before sending taps. This verifies the speed changes. It cannot establish touch latency on an iPhone.

**Release widget validation.** Before signing, the package check verifies five widget types and both targets’ metadata for the Location shortcut and My widget pickers. All four focused Python checks passed. Testing the check against the earlier 173 package caught its missing Location configuration in the host. The two runtime results above are separate from post-signing group access on a phone.

**Map → Stop after Cancel.** A held refresh crossed both Start and Cancel, followed by another accepted update at the same point. Stop opened exactly one confirmation, dismissed it and cleared the simulated session. Moving the simulator’s hold until the controls were visible kept setup delays out of the 17-second connection window.

**Home Screen → My widget.** A new [iOS 26.4.1 installation](https://github.com/N3moStudio/Elsepin/actions/runs/52658945418) rendered the selected Weekend layout with Cedar Point, Riverside Walk and Oak Terrace. The host retained one matching preset after relaunch. All 17 images were reviewed. The system picker was blank in two early captures. The actual installed card was readable both before and after selection. The prior [iOS 26.5 run](https://github.com/N3moStudio/Elsepin/actions/runs/52491539485) lost SpringBoard while adding the widget, before any layout could be selected.

**Home Screen → Edit Widget.** [The small widget](https://github.com/N3moStudio/Elsepin/actions/runs/52479115199) appeared in the gallery. Its editor showed the chosen route and Name only switched on. The Home Screen still showed the initial prompt after 22 seconds. The host could not decode the extension’s location intent. Both targets now have that type. The test checks the saved configuration separately from the actual label and preview tap. No data goes into an unrelated App Group.

The review page defers offscreen images. With two archived runs and local in-memory responses, Chromium initially requested 3 of 119 images at 390 pt and 12 at 1,350 pt. Both views opened all originals and marked all three missing files. This measures the review page, independent of the app.

**Map → Joystick → Settings or Library.** In the [Intel check](https://github.com/N3moStudio/Elsepin/actions/runs/52443480488), the app detected a stale point at 19.51 s while changing Follow. There was no outstanding request. With the joystick idle on another tab in the foreground, the existing stationary writer now refreshes just the confirmed position on the selected schedule. A return to Map closes its permission and waits for any admitted request before moving. Stop still revokes immediately. An expired or failed refresh cannot restore a session. The in-app layout and the evidence lifetime are unchanged.

**Local joystick verification.** Twenty targeted checks passed. In a Swift harness with the production scheduling methods and a simulated writer, holding the UI until the old receipt was 19.52 s old left a valid 9.45 s receipt. Queued and admitted replies, a failed request and 120 rapid tab changes exercised the handoff. The simulator test now also requires an unchanged point, live session, original generation and valid receipt after Settings. This protects against missing updates while away. The cause of the underlying simulator slowdown remains uncertain.

**Bookmark and SUV validation.** [The Intel comparison](https://github.com/N3moStudio/Elsepin/actions/runs/52443480488) reported a 43.999999999999986 pt bookmark height and an SUV only after the five-second observation ended. Read the same window frame for containment and a bottom edge at least 44 points below its top. The SUV check queries the identifier, label and value together immediately and rejects late replies. Recheck label and value at all three states. Neither change alters the app or extends a deadline.

**Settings → Import & export and Library → Recently Deleted.** An older valid area name can exceed the current editor limit. Prepare merged areas, including geometry and conflicts, before writing any imported routes. Check the source workspace and area list again when committing. An unsuccessful trip save leaves areas untouched. This does not make two independent stores crash-atomic.

**Interrupted trips.** Load a pending checkpoint on the existing serial queue at launch. Keep the launch background in place until recovery is decided. Hold incoming files until the map can accept them. Stop, discard, a new session, workspace changes, a replaced file or withdrawn consent invalidate a pending result. Count neither the time away nor the read as travel. Library and recovery reads accept short chunks and check file versions and size limits.

**Map → Route details.** Undo compares the current stops with the snapshot at the acknowledged position. It keeps later edits, skips inserted waits already behind that point and preserves unspent time. Turning off traffic consumes the pending fraction of an ordinary wait once. A removed simulated delay no longer holds playback.

**Setup and diagnostics.** Count a retry only when the second attempt starts. A stale helper response cannot release the next check. Routine snapshots no longer split the energy intervals. Only the validation app times the joystick menu, tab and first opportunity to draw the connection row. A long stall can trigger a filtered main thread sample.

**Problem report.** The existing short in-memory report distinguishes a pending update or a missed update deadline from a failed refresh. A timely receipt may have been waiting for delivery. The text does not blame the phone. On a disconnect it can record a late check in one of three ranges. These are observations only. No location, name, error text or precise delay is added. Disabling short events clears them.

**Holding a location.** A repeated refresh of the same confirmed point must still be valid on the serial writer. Reject expired permission before sending. If acceptance was timely but the screen is busy, use the original receipt time. A late or missing acknowledgement cannot extend the connection. Keep the paused loop separate. This cannot prevent a long main-thread stall without a pending acknowledgement.

**Where to? → Recent routes.** Delete only the selected visit. Wait for queued saves and verify the file before removing a row. If an earlier local save failed, retry against its known previous bytes. Preserve a later visit or another writer’s replacement. Show one inline warning if retry is needed. Disabling history also clears unreadable route history and summaries. A failed clear keeps recording off for trips and remains visible in Privacy & history and affected backup imports until cleanup succeeds.

**Library → Saved routes.** Check the open file and the published revision at load. Check again before editing, then install the staged file with the same protection. A changed file blocks the edit. Retain the draft while the user reloads, and require another Save. A reload alone never replays changes. The version check uses file identity and timestamps. A writer outside the app can still race the final rename. A confirmed clear can remove a damaged Library file but never a directory. An unchanged rename still checks the version and skips rewriting the file.

**Recovery checks.** Reuse the validated length only for the same saved route. Recheck progress, limits, intent and expiry. Eligibility and display restoration avoid building geometry for each decision. Reading the checkpoint still runs at startup.

**Interrupted trip.** Remember whether the trip in the private checkpoint is linked to Library. Resolve an older checkpoint only against a ready Library. If the older route is absent there, the next explicit save creates a new entry. New linked routes stay linked if their saved row disappears. The backup and Library formats are unchanged.

**Saving before Resume.** Saving an interrupted route from the bookmark can assign it a new Library ID. Retain that link immediately and persist it on the checkpoint writer. Keep the saved time, accepted position, remaining wait and permission to check readiness unchanged. With synthetic files, three cases used to create a second row after the next explicit Save. Each kept one row after the fix. Eleven controls covered order, discard, old links, disabled recovery and mismatched identities. If writing the checkpoint fails, a later launch can still see an older link.

**A bookmark during Library loading.** With an already linked trip, a tap before the initial read finished could offer a second save. Confirming after the read duplicated the trip and moved the saved checkpoint to the new ID in three controlled reproductions. Resolve the linked row again when confirming. Save keeps it and Save & Favorite only adds the star if absent. Six local Swift checks using disposable files retained one row, the intended favorite state, the 37 mph override and 59.5 seconds left on a wait. The iPhone test holds the read until the bookmark offers Save, then checks the original ID in both files after manual Resume.

**Storage.** Exclude the app’s pairing directory and files from backup on Apple platforms. After synchronous picker reads, remove only a matching private temporary copy. Exit from Dev Mode waits for map staging before removing that workspace’s copies. A saved map match can recover abandoned temporary folders while leaving ambiguous data alone. Removed one unused speed range formatter.

**Map → Mode & speed.** Use the current stops when comparing planned speeds within a leg. Keep this logic with route editing so the standalone road matcher still compiles. Two new cases failed before the change and passed afterwards. A separate offline test restored saved limits after removing the local speed map. No slider, manual target or speed limit change.

**Passing a stop.** Smooth playback, the preview and the ETA now keep moving through speed-only changes. Resolve custom, mapped and planned targets on the correct side of each boundary. Steady playback still dispatches at speed changes. Keep an actual stop for waits, changes of mode and the destination. Preview speed reads zero at a smooth restart. A late manual reset keeps the normal braking rate even if the car cannot reach the slower target by the boundary.

**Pause and Resume.** Each tap carries the intended action and the route worker and pause state it was drawn for. Replaying the same action in a controlled Swift probe previously reversed the first tap. It now has no effect. The next valid tap can still act immediately.

**Library.** Decode a current document or a legacy array in one parse. Keep the byte limit and validation. One readiness observer handles both empty and populated loads. Switching Dev Mode no longer opens a throwaway library before the new workspace loads. In 20 paired reads of a synthetic 9.53 MB current document, the median paired saving was 32 ms. The legacy format showed no clear improvement. Large edits can still block during encoding.

**Travel time.** Reuse sharp turn distances only on the same immutable track with smooth movement off and no traffic pace. Recompute timing when targets, stops and limits change. Optimized Swift probes matched 76,471 samples across 140 synthetic profiles, including manual edits, arrival offsets and route replacement. These are Linux measurements. Frame rate and phone latency still need device evidence.

**Settings → Connection.** Signing, Extensions and App Group now find the existing row. App and App Lock keep their previous matches. A single state feeds the Doctor’s success message and three status rows. A deterministic rendering check used one request and observed Verified at 59 seconds, Unverified at 60 seconds and a changed setup after replacing the pairing reference. It also rejected a future timestamp. The same checks previously kept showing Verified.

**Map → Where to?** The restaurant explanation belongs to the accepted fallback results. Do not replace a current message with a late error or timeout from a previous workspace or access level. A controlled search harness checked 20 combinations with synthetic data.

**Library → Favorites.** Read each identifier once for a custom order. A partial order still appends the first instance of each remaining favorite in library order. The empty order keeps its fast path.

**Stretch speed and wiping data.** An optional estimate explicitly says the actual limit could differ. Both destructive wipe reviews mention the downloaded and imported road maps that remain. Map storage, erasure and speed selection are unchanged.

**Route Follow.** Between ordinary camera updates, use the confirmed point’s position on the visible map to recenter sooner during a close drive. Keep camera zoom, manual browsing, the low power and thermal intervals, and the existing jump and overview protections. Replaying the 300 m post-turn traces from Build 169 gave 0 of 11 outside arrivals at 45 mph and 1 of 17 at 90 mph, previously 1 and 8 respectively. A single 38 m step exceeded half the viewport width. This is a projection model. The adjustment can move the camera more often and needs simulator and phone review.

**Import & export → Review import.** In [the first simulator check](https://github.com/N3moStudio/Elsepin/actions/runs/52423037311), the Named areas disclosure packed its header, selection controls and a 31-character area into one cell. The check row had only 114 points of a 440-point screen. Its accessibility value was the group badge instead of the selection state. Keep counts on the group labels for Routes, Pins and Named areas. Keep the original value check and additionally verify row width, independent placement, toggling, categories and source identities after restoration. The first run failed before applying the backup. Doctor, traffic, joystick and both paused-jump checks passed once. Reviewed 48 exported frames, one automatic failure capture missing.

**Route Follow recheck.** The [first simulator run](https://github.com/N3moStudio/Elsepin/actions/runs/52430693021) contradicted the timely settlement assumption above. At 300 m, 9 of 19 Follow samples at 45 mph and 14 of 19 at 90 mph fell outside the viewport. New pans can interrupt the previous animation. Use the projected offset and time since the last camera request to choose between an ordinary pan and immediate catch-up. Distinguish requested actions from observed positions in the validation trace. No changes to accepted writes, playback cadence, manual pan, orientation or zoom.

**Follow on a delayed update.** The [close recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52440395674) recorded two misses in nine positions at 90 mph. At 181 m, the camera was 52 m behind after a 33 m step. The previous reading at 148 m was held, with 258 ms between samples. The camera cannot move twice within 300 ms. Now an at-risk point can get one fresh projection when that interval ends. A pan, stop, changed point, hidden map, different session or power limit cancels it. At normal power, allow room for one similar move even after a long interruption. Six focused Swift tests and a separate 22-case test with a simulated map proxy passed. Native results still needed.

**45 mph recording.** Only three moves arrived during the same 12-second recording. The synthetic receiver responded in 22 ms after a 6.75-second gap between confirmation and the next request. The simulator reported long rendering waits. A later 32-second accessibility lookup overlapped a real expiry after 29 seconds without a fresh confirmation. The validation host now sends the same foreground transitions as the app. Take one snapshot for all measurements after the 12 seconds, preserve the original bounds and additionally require active movement at readback. Keep the production connection deadline.

**Search validation.** A background landmark lookup for the initial test pin could take the simulated offline reply intended for a restaurant search. Limit that reply to the restaurant filter. Retain every assertion on the old rows, failure, retry and accepted results.

**Map → Joystick.** Earlier captures briefly showed two captions when opening the joystick from a held location. Keep a single attached caption for both states. Retain the held badge’s hit area, label and menu. The held text now approximates MapKit’s previous weight and position. Automatic placement around nearby labels still needs visual review.

**Road limits → Stretch speed.** Preflight matched the existing long gaps at 1,670 m each. None qualify for an estimate. The earlier queued selection was withdrawn before running. Retain the long gaps and separately check the complete suggestion and acceptance path using a 140 m gap between two 25 mph segments. The matcher and 250 m threshold are unchanged.

**Dark appearance.** [The first review](https://github.com/N3moStudio/Elsepin/actions/runs/52440759821) reached neither target. The import test dragged at x = 396, outside the narrow Settings column from x = 60 to 380. Center that drag and check the navigation title and enabled Paste action. The other check showed a single held caption, then lost the session before the Joystick tap. A 12.55-second accessibility query overlapped a missed refresh with no request in flight. Check marker identity, absence of duplicates and command generation in one snapshot. Retain real taps, hit tests and the evidence deadline. Reviewed all 61 frames. Two automatic captures were unavailable.

**Widget and Maps extensions.** With an app-only profile that named a dedicated group with a team suffix, both extensions missed the name before the change. An extension without its own profile can now look up a single supported group in the containing app’s profile. Each target still requires a successful system container lookup. A present profile takes precedence. Never select an unrelated numbered group or guess between several suffixes. Five local Swift cases passed, including the original failures and a mock resolver that denies access. Only phone signing can confirm real permission.

**System gallery → My widget.** The [earlier simulator attempt](https://github.com/N3moStudio/Elsepin/actions/runs/52032673744) did not establish installation or persistence after Edit Widget. Check the real system gallery with a disposable library. Record the 22-second tile deadline and preserve that result through the host relaunch. Require both the Cedar Point tile and a matching saved layout from WidgetCenter, along with the original single-install count. No personal signing materials participate in this check.

**Speed menu and route restore validation.** In the [Intel run](https://github.com/N3moStudio/Elsepin/actions/runs/52447578513), the live menu check spent 11.51 seconds on a full screen read. Query the single Mode & speed button directly. Require a fully visible frame, enabled state and hit testing within the same six seconds. For the two restores and relaunch, check controls immediately and charge that time to the original waits. Stop scrolling once Restore is reachable. Keep the 360-second case limit.

**Checks so far.** On Linux, 300 distinct focused Swift tests passed across these revisions, along with 40 simulated connection cases and five sampler checks. Cancelling during the retry delay failed the new assertion before the fix. A controlled observer probe reproduced the extra energy samples before the change and preserved both session snapshots and all four counters afterwards. No device pairing, power or phone responsiveness result is implied. Native results pending.

## Build 173 · Joystick and route jump

[Both tests passed first try](https://github.com/N3moStudio/Elsepin/actions/runs/52402548919) on the iPhone 17 Pro Max simulator with iOS 26.5. Only the two [build 172 failures](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328) ran. Reviewed all 14 screenshots. The latest results across builds 167–173 for these 106 checks are 96 first try, 10 on retry and zero failures. The other 104 results come from earlier builds.

**Joystick.** Opening Settings previously stalled the main thread and the connection monitor ran 212 seconds late. The tab switch now runs after the menu action returns, without a second animation. A stationary pad skips idle state writes, and hidden map geometry no longer triggers viewport measurements. Settings reported Location update sent. XCTest took 3.89 seconds for the tap to return and 5.23 seconds through the status check. Both are simulator timings including automation. Follow stayed enabled and steering worked after a 32-metre pan in each tray size. Stop returned to the idle map. The earlier run was on Intel and this one used Apple silicon. No stack trace isolated the original blocking call. Check responsiveness on a phone.

**Pan during a jump.** The test previously withheld acknowledgement while waiting for repeated accessibility queries. The last position confirmation expired first. The simulated receiver now waits for the real user pan to settle before releasing the held write, with the same app deadlines. The pending status appeared once. While the pan was pending, the camera was 177 metres from the start and the last accepted position was 5 metres from the start. After acknowledgement the accepted position was 1,529 metres from the start. Both live and settled camera readings remained within 25 metres of the pan, with reported displacement rounding to zero. Zoom held at 1,050 metres. The paused route offered Undo, Resume and Stop. The test verified Undo availability without tapping it.

**[Private build 173](https://github.com/N3moStudio/Elsepin/actions/runs/52402526393).** App and test sources at `17930d5` on `review/drive-traffic-and-route-ui` match `6aeeac5` on `pickup/iphone-173`. Only packaging and test selection workflows differ. Verified the generated project, app and extensions, assets and SHA-256 after delivery. Signing is required. The private Stop film and experimental local VPN extension are omitted. No phone verification, release or app merge.

## Build 172 · Focused recheck

**Changes.** Wait at stop uses the margin above the wheels to leave room below Apply to all. The moving joystick caption starts below the badge. The Location marker selector stays above the scrolling icon choices at standard text sizes. During a route jump the expanded card shows the status once with an inline spinner. The native Minimize UI switch, Mode & speed, route deadlines and location safety rules are unchanged.

**iPhone 17 Pro Max.** Rechecked only the 13 previous failures. 10 first try · 1 on retry · 2 failed. Reviewed all 271 available screenshots. The manifests list 5 additional frames without images. The latest results for the 106 scenarios across builds 167–172 are 94 first try · 10 on retry · 2 failed. Earlier results still apply to the other 93 scenarios. See [native results](../qa/NATIVE-RESULTS.md) for the attempt history.

**[Pause, held point and Minimize](https://github.com/N3moStudio/Elsepin/actions/runs/52351465813).** All three passed first try. The narrow Location marker selector cleared the title, and the SUV survived Pause and Resume. Ending the paused route kept the same point. Minimize responded to all three thumb drags and restored the map tools when turned off. The earlier missed taps remain unexplained.

**[Files and Library](https://github.com/N3moStudio/Elsepin/actions/runs/52351483527).** Both passed first try. Unique fixture names avoided the Files replacement prompt. All three routes saved and reopened, including 90,000 points after relaunch. Opening the downloaded file through Library did not start travel. The simulator banner obscured the Library import label in one capture. The earlier missing Save prompt did not recur and its cause remains unknown.

**[Speed, stop duration and countdown](https://github.com/N3moStudio/Elsepin/actions/runs/52351418182).** All three passed first try. Reading the retained result captured all 48 speed edits and eight position advances. The route stayed put while paused, both legs ended at Manual 57 mph, the other route data matched and Stop worked. This uses the speed setter. The earlier touch slider and reset checks were outside these 13. Apply to all cleared the required 34-point margin, and both stops kept 43 seconds. Cancel and editing just the café also worked. Cancel next route cleared the countdown in time. Riverside Park remained held almost 16 seconds beyond the original deadline.

**[Traffic](https://github.com/N3moStudio/Elsepin/actions/runs/52351418182).** Passed on retry. On the first attempt XCTest spent 44 seconds waiting for the menu to idle, then could not verify a tappable Mode & speed row within six seconds. It never tapped the row. Frame 33 is missing. On retry, turning off Heavy restored the 30 mph target and traffic stayed off after closing and reopening. The initial delay remains unexplained.

**[Saved pins and route camera](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328).** Both passed first try. The pin hid at the wide scale and remained distinct after rotation. Pause stayed available. Some map tiles were still blank in the first zoom captures. The route started centered and returned to detail after overview. The test now checks the initial state before releasing the first simulated update within the original deadline.

**[Joystick and Settings](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328).** Both attempts followed diagonal steering in the expanded tray after pans of 42 and 40 metres. The caption cleared the marker. Held location and Simulated location still overlap in one transition frame per attempt. In the first attempt Settings showed Connection lost before Minimize changed. Both switches worked, but the map offered Reconnect and Stop. On retry the app’s main thread stalled opening Settings in the simulator. The monitor ran 212 seconds late, with no pending write. The cause remains open. Neither attempt verified minimized steering or the final Stop.

**[Panning during a jump](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328).** The pending status appeared once in both captures. Both attempts held a simulated response until the previous confirmation expired at about 17 seconds. The writes had been held for 10.50 and 8.54 seconds. The first attempt recorded a 181-metre pan before the release button disappeared. The second counted zero labels after the disconnect. Neither reached acknowledgement, so the final camera position remains unverified. Production connection deadlines are unchanged.

[Private build 172](https://github.com/N3moStudio/Elsepin/actions/runs/52351369573) uses the app and tests at `a29be23` on `review/drive-traffic-and-route-ui`. Only the two workflows differ on `pickup/iphone-172` at `cad22ea`, for packaging and the 13 selected checks. Verified the generated project, app, both extensions, assets and checksum. The IPA requires signing. It omits the private Stop film and experimental local VPN extension. Phone pairing and real location restoration still need hardware. No release or app merge.

## Build 171 · Wait at stop

**Plan a route → Wait at stop.** With several stops, the name and duration share one line when they fit. Apply to all sits below the presets in the same group. The sheet keeps its existing heights, the three time wheels and the presets. Done still changes one stop. Cancel leaves the draft untouched.

**Evidence.** In [the seconds check](https://github.com/N3moStudio/Elsepin/actions/runs/52188876952), the Apply to all row registered a touch while its label was below the sheet edge. The new test requires its entire frame and a minimum 44 pt touch height before scrolling or expanding. It still checks Cancel, a single edit, both saved waits, stop order and geometry. The continuous speed test waits for a simulator notification when the report changes, reads the result within the original 25 seconds and checks the full drive state. No production speed changes in this revision.

**[Private phone test · 2.7.9 (171)](https://github.com/N3moStudio/Elsepin/actions/runs/52216954765).** The package matches the app at `2bbf6bd`. Verified the app, both extensions, generated project, assets and checksum after delivery. All 1,052 macOS Swift tests passed. The IPA needs signing and omits the private Stop film and experimental phone-only VPN. Check real pairing, Stop and location restoration on a phone. No release or app merge.

**[Stop duration and live speed](https://github.com/N3moStudio/Elsepin/actions/runs/52216987722).** Both checks failed twice. Cancel and a single saved wait worked. Apply to all was legible but ended 14.4 points above the screen edge, short of the required 34. The test stopped before tapping. During rapid changes the two runs recorded 21 and 23 advances at a final target of 57 mph. The completion signal timed out. The 25-second bound, final plan comparison and Stop in this sequence remain open.

**Simulator review across builds 167–171.** The latest results for 106 distinct checks on iPhone 17 Pro Max were 84 first try · 9 on retry · 13 failed. Reviewed 2,054 available screenshots. The manifests listed 53 more without images. The first playback run and the consecutive route run also lack all screenshots. See [native results](../qa/NATIVE-RESULTS.md) for each attempt and the remaining gaps.

**Original issues across revisions.** Of the 15 in scope, 11 first try · 0 on retry · 4 failed. The six additional checks for speed, camera and files had 4 first try · 1 on retry · 1 failed. The four original checks still open are joystick steering after minimizing, Minimize UI, the narrow Pause flow and panning during a route jump. Live cycling and the two Home Screen widget checks are outside this pass.

## Build 170 · Map labels and saved pins

**Map.** The default saved pin has a contrasting center so the route line cannot fill its pin shape. When steering, the location caption now moves with the marker. The controls, pin touch targets and movement speed are unchanged.

**Screenshot findings.** The [rotated map](https://github.com/N3moStudio/Elsepin/actions/runs/52179255515) showed a dark route through the center of a dark saved pin. The [joystick sequence](https://github.com/N3moStudio/Elsepin/actions/runs/52179244464) showed the car and its title about 143 pt out of alignment in one frame. That frame cannot establish how long the gap lasted. Only joystick steering now draws its caption inside the moving annotation. The overlap assertion includes the full standard-size caption. Map pin and route camera fixtures also require the active scene, matching the app.

**Map review.** [The saved pin remained clear](https://github.com/N3moStudio/Elsepin/actions/runs/52216939825) on the rotated route. The simulated connection dropped during a pinch and replaced Pause with Reconnect. The separate camera test held its first write past the safety deadline. [Minimize UI remains open](https://github.com/N3moStudio/Elsepin/actions/runs/52209113439) after a stalled return to Map and a missed press. Check the first large zoom for delayed map detail. [Expanded steering](https://github.com/N3moStudio/Elsepin/actions/runs/52216964635) followed a pan. The caption moved with the badge but crossed its bottom edge. Minimized steering remains unverified.

## Build 169 · Stop and live speed edits

**Map → Stop.** If the connection drops with the confirmation open, the choice stays available for that trip. Cancel keeps the interrupted trip. Confirm requests a clear. Starting a new command dismisses the old prompt. A failed clear still requires a retry.

**Mode & speed.** Repeated speed changes during travel used to restart the movement timer. The next update now uses the latest speed and the existing timer. Pause, jump, lost connection and Stop still take precedence. No new controls or settings.

**Reproduction.** In the [build 167 drive check](https://github.com/N3moStudio/Elsepin/actions/runs/52177133103), XCTest took 25 seconds to send Stop and the next capture showed Connection lost. The retry passed. Whether the tap reached the app is unknown. Independently, the old confirmation was attached to a button removed by the disconnect and shared the write cancellation counter. The prompt now belongs to a stable parent and checks the original command and individual request before clearing. Outstanding writes still expire normally.

**Local timing model.** In an isolated Swift simulation with an edit every 100 ms and 20 ms replies, four seconds of editing allowed zero updates before the fix and eight after. Eighteen seconds of editing previously outlasted the default 17-second confirmation window. The revised worker model sent 36 updates. These timings describe the local model only.

**Local verification.** The 1,032 debug and 1,033 optimized portable Swift tests passed, including the linked Rust route index in the optimized run. All 187 script tests passed. A local harness verified 12 Stop transitions.

**Interruption and travel.** [Stop stayed actionable](https://github.com/N3moStudio/Elsepin/actions/runs/52188866667) through a simulated disconnect. Cancel kept the trip, reconnect returned paused, Confirm requested a clear and a new trip dismissed the old prompt. [Adding a stop while paused](https://github.com/N3moStudio/Elsepin/actions/runs/52197768394) and resuming a saved trip paused both passed. The narrow marker selector and held-point confirmations remain open. [Five consecutive trip checks passed](https://github.com/N3moStudio/Elsepin/actions/runs/52188895726), one on retry. The test could not verify cancellation before the 15-second deadline.

## Build 168 · Map, joystick, recent places and search

**Everyday use.** One accessibility direction tap on the joystick could stop before the first movement. A tap now requests one step using the same heading and speed as steering. Stop and a new touch cancel a pending step. The map checks the selected symbol once for all visible saved pins. Recent places read their history once during a refresh. Settings search prepares its fixed labels once. The place picker keeps the first 20 matching pins in order and the Library hint.

**Joystick.** The accessibility button used to cancel the movement worker just as it woke up. On a local Linux scheduling reproduction that missed 27 of 32 isolated commands. This identifies a race but does not establish a failure rate on iPhone. The session now owns the step, checks its connection, pairing, travel mode and speed before sending, and invalidates older completions. Normal steering keeps the same gesture and clock. A local harness using the session logic and a simulated receiver accepted all 40 valid taps and passed ten invalidations, a busy receiver, a replacement direction and a steering takeover. The simulator test uses the real direction buttons in a visible test fixture, so VoiceOver delivery is a separate phone check.

**Local comparison with 6d8211d.** All 120 recent-place cases agreed on visible history, stored entries and recovery copies, including disabled history, expiry, deletion and unreadable input. Reloading 20 places took 0.186 ms versus 0.564 ms with an isolated defaults suite. All 2,927 Settings searches returned the same matches and order. Across 224 prefixes, median total lookup time dropped from 75.9 ms to 8.7 ms. All 800 saved-place query and 3,856 proximity checks agreed. On 180 saved pins the broad query took 0.069 ms versus 0.567 ms. A miss still searches the whole list. The selected-symbol check with 180 visible pins and no match took 0.007 ms versus 0.489 ms when evaluating every annotation. Measurements use optimized Linux Swift and exclude actual MapKit rendering, device storage and network time.

**Simulator.** [Search](https://github.com/N3moStudio/Elsepin/actions/runs/52179276420), [saved-pin holds](https://github.com/N3moStudio/Elsepin/actions/runs/52179287370) and [route planning](https://github.com/N3moStudio/Elsepin/actions/runs/52180521495) passed first try. [Joystick direction](https://github.com/N3moStudio/Elsepin/actions/runs/52179244464) moved one step on retry. [Recents and selective restore](https://github.com/N3moStudio/Elsepin/actions/runs/52203091743) both passed on retry on build 170. [Two GPX checks remain open](https://github.com/N3moStudio/Elsepin/actions/runs/52186682855). Library import stalled in Files on retry and the largest saved trip did not finish its disk and history checks.

## Build 167 · Route performance, GPX and Welcome

**Map and planner.** Speed edits reuse the current route’s turns, while changes to traffic, speed and stops still recalculate the arrival estimate. Rust skips branches outside the distance being searched. Files now formats GPX coordinates on demand. The compact controls and the behavior of manual speed, Reset, pause and Stop are unchanged.

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) keeps setup visible while finishing or choosing Set up later. The comparison now fades into the safety notice using the existing 0.18 s transition. Question navigation keeps its 0.34 s push and interactive Back. Reduce Motion is honored throughout. No app-level Low Power Mode check was found on the question pages. The effect of iOS power saving on frame rate remains unverified.

The saved in-progress flag previously controlled the visible page and could be cleared before the map appeared. Restore that flag once per presentation and persist entry after acceptance. Both exits still use the existing setup gate. A simulator-only check watches the intro itself for reappearance after acceptance, even if the map is visible by the next UI query. The portable test covers full and fractional durations, zero distance and Reduce Motion.

**Implementation.** The route ID belongs to a single immutable track. A new ID cannot reuse the last track’s turns. A timed stop, a speed change and a new traffic seed must still match a fresh profile sample by sample. The Rust index keeps distance bounds in its existing node footprint and uses the same tie rules. The GPX reader still rejects declarations, and the writer uses one POSIX formatter per export. Removed the uncalled session reroute task and its unreachable progress controls. The planner still recalculates legs and the session changes modes.

**Local verification.** Swift 6.2.3 on Linux ran 1,028 portable tests. The setup model passed 39 scenarios, tooling passed 187 tests, and 127 helper tests passed with Windows account protection skipped on Linux. All 16 Rust release tests passed. The linked adapter matched 7,115 exhaustive lookups and 2,860 candidate lists, including full and bounded searches.

**Measurements against 2e13bc9.** For a 100,000-point GPX, five warm in-memory Linux runs gave median export times of 4,787 ms before and 179 ms after, with identical bytes. Parsing went from 342 to 173 ms. Eight speed edits on the 20,000-point hairpin fixture took 59.7 ms before and 30.8 ms after across nine paired runs. All 158,204 time samples across four fixtures matched. For 128 remaining-route queries on 80,000 points the rolling track improved from 0.217 to 0.063 ms. The hairpin track changed from 0.104 to 0.106 ms. These timings exclude Files, map rendering and device I/O.

**Welcome and movement.** [Six first-run checks](https://github.com/N3moStudio/Elsepin/actions/runs/52177114296) passed first try, including partial Back, Finish and Set up later. [The native slider and reset](https://github.com/N3moStudio/Elsepin/actions/runs/52177133103) passed in both directions. Manual changes held across the drive, and both restore actions brought back the plan. The longer drive passed on retry after a delayed Stop. Verify Low Power Mode and Reduce Motion on a phone. Signing and widget access are unchanged.

## Build 166 · Local backup replacement

**Settings → Import & export → Export backup.** When a matching backup already uses the default filename in On My iPhone → Elsepin, choose Replace, Save a Copy or Cancel. Replace checks that the file has not changed, writes atomically and verifies the saved bytes. New files and copies still use Files. For other folders, custom names and cloud providers, use a fresh filename and check it opens before discarding an older backup.

**[iPhone 17 Pro Max · iOS 26.5 simulator](https://github.com/N3moStudio/Elsepin/actions/runs/52151065054)** at `5d93b33`. Two of three checks passed first try. Replace reopened the same filename with all 33 settings matching and no duplicate. Exporting and reopening a new backup from Settings also passed. The third check timed out waiting for the initial save message before reaching Cancel or Save a Copy. The message is visible in the failure captures. On retry both actions preserved the original byte for byte and the numbered copy contained the changed settings.

**Why the path changed.** The [original export](https://github.com/N3moStudio/Elsepin/actions/runs/52072426627) stalled at the system Replace prompt. A [standalone control](https://github.com/N3moStudio/Elsepin/actions/runs/52081405850) also encountered trouble in Files. The separate copy experiment at `612a7e6` was reverted before packaging. Elsepin now handles replacement inside its own folder for a regular file with matching backup categories. It checks the destination and workspace again before writing. Other destinations still use the system picker.

**Test evidence.** The first save and the 15-second success check are unchanged. The local test checks the filename, folder explanation and three tappable buttons before choosing Replace. It changes the presets and appearance between exports, reopens the same file through Files, checks that no settings can be selected, compares the decoded settings on disk and verifies changed bytes without a second file. For a provider-owned destination the test retains the system Replace confirmation.

**Retry.** The first Cancel and copy attempt logged a simulator accessibility error while checking for “Backup exported.” The failure screenshots show the message. The exact timing cause remains open. On retry Cancel left no copy and no success message. Save a Copy proposed `Elsepin-Library 2.json` and wrote the edited settings. Reviewed all 46 available screenshots. One additional image on the first attempt was unavailable. No timeout or pass criterion was relaxed.

**Core review across revisions.** The latest result for each of 248 core simulator checks was a pass, with 232 on the first attempt and 16 on retry. Only the three backup checks above ran on this revision. The earlier failures for live cycling and the Home Screen widget remain outside this scope.

**[Private test build 2.7.9 (166)](https://github.com/N3moStudio/Elsepin/actions/runs/52149196616)** at `e69954a` uses the same app sources as the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). Only the build workflow differs. All 1,044 macOS Swift tests passed. The local suite passed 1,024 Swift tests and 187 Python tests. The IPA requires signing and omits the private Stop film and experimental phone-only VPN extension. Physical device and third-party file provider behavior remain unverified. No public release or app merge.

## Build 165 · Paused routes and consecutive trips

**22 focused checks** on iPhone 17 Pro Max across the 164 and 165 revisions and the reverted Files experiment. Latest results per scenario were 20 first try · 1 on retry · 1 failed. Of the original 18, all 15 in scope have passed across revisions. Two needed a retry. The first attempts timed out finding Hold location and add stop at the 50-route limit and reading the auto-stop value. On retry, the edit kept all 50 trips and the two-hour deadline survived a check-in change. The two widget checks and live cycling are outside this pass.

When a paused route ends, the connection monitor now wakes as soon as the paused location update finishes. It keeps the original deadlines. One tap on **Start next route** now waits for an update already in progress and rechecks the trip, point and connection before moving. Stop, Cancel and leaving the app revoke the pending manual departure. No new settings or setup. Ultra Compact stays in place.

**Connection.** [Three of the four paused route checks](https://github.com/N3moStudio/Elsepin/actions/runs/52072416346) passed on the first attempt. A new stop ahead accepted a one-minute wait and then Pass through. A stop behind the held point stayed disabled. The valid stop ahead kept the route paused until Resume. A deliberate disconnect needed confirmation and returned paused after reconnecting. The old interruptions have more than one possible cause. Simulator fixtures now receive actual scene changes for joystick and search. An overdue confirmation still expires.

**End route.** The first attempt stalled during a 54-second accessibility query and failed to show the Stop alert. On retry the sampling window ended with the last confirmation at +11.41 seconds. The test now checks the entire gap across a 30-second observation, requires multiple replies and keeps the 17-second limit. A single tap targets the measured center of a hittable Stop control. The [focused recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52075634270) passed first try. The held point stayed identical through three more confirmations, the last at +27.45 seconds. The longest gap was 10.47 seconds. Stop opened its confirmation and returned to the idle map after approval.

**After arrival.** [All five next-route checks](https://github.com/N3moStudio/Elsepin/actions/runs/52072960648) passed. A manual tap during a pending update led to movement after confirmation, 3.11 seconds after the tap. The ordinary manual plan waited for Start. The automatic return departed 1.36 seconds after arrival. The 15-second delay took 16.94 seconds. The first Cancel scenario stalled on Use this route before the countdown. On retry the same point was still confirmed 14.45 seconds past the cancelled deadline. The original stall remains unexplained.

**Map.** [Moving marker and quick slider](https://github.com/N3moStudio/Elsepin/actions/runs/52071202037) on 164 both passed first try. One SUV tap was received and matched the selection. Pause, Resume and Stop worked. Walk reached 6 and 1 mph and retained both values on reopening. [All three previously interrupted map checks](https://github.com/N3moStudio/Elsepin/actions/runs/52073211638) passed first try on 165. Both joystick tray sizes followed steering after a pan. The recorded positions confirmed both bearings at 75° for a 45° drag on a map rotated 30°. The expanded tray measured 104 pt high with five targets of at least 44 pt. The long destination stayed passive. Cancelling a route edit preserved travel. Coffee search covered the start, middle and end while paused and reused results.

**Speed.** [All four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52079907142) passed first try on iOS 26.5. A manual 15 mph setting held across both driving legs through Pause. A drag to 90 mph survived reopening. Restore street speeds brought mapped limits back. Without mapped limits, Restore leg speeds brought back 42 and 51 mph. Use usual speed reset Walk from 4 to 3 mph. The separate current-leg reset changed 42 to the 31 mph preset and kept the next leg at 51. No extra setting was added.

**Files.** [Local library export and review](https://github.com/N3moStudio/Elsepin/actions/runs/52071217030) passed on iOS 26.2. A matching file showed No changes selected. [On iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/52072426627) GPX export and import, selective settings import and relaunch, and malformed file rejection passed. On the same run the first export worked twice, but neither attempt to replace it returned from Files to Elsepin. The changed settings could not be reopened.

**Use a fresh filename in Files.** Settings → Import & export → Export backup → Export settings & library worked with a new file. Reopening reached Review import. Choosing Replace on an existing filename left Files open without a success message. Keep the earlier backup and confirm the new one opens before removing anything.

**Replacement investigation.** A [separate source copy](https://github.com/N3moStudio/Elsepin/actions/runs/52077478292) in a unique temporary directory also stalled twice after Replace on iOS 26.5. The local Elsepin folder appeared empty while the picker remained open. Logs showed a name collision before the prompt and failed URL opens afterwards. The screenshots cannot establish deletion. Reverted that experiment in 1d46908 and retained the replacement regression. The experimental 166 revision was never packaged.

**Independent Files control.** In a [separate simulator-only diagnostic](https://github.com/N3moStudio/Elsepin/actions/runs/52081405850), a plain SwiftUI exporter wrote a three-byte sample without using Elsepin’s backup logic. On iOS 26.5 the first success message appeared after the assertion deadline. The next attempt saw that file, selected Replace and stayed in an empty picker. Neither attempt got to the second sample. The observer missed even the visible first file, so its disk evidence is inconclusive. This points to the simulator, Files or automation timing as a contributor. It cannot establish what happens on a phone. Reviewed all 41 available diagnostic frames separately. Frames 20 and 41 were missing.

**Scope.** Inspected all 492 available screenshots in these app checks. 7 listed images were absent. The earlier walkthrough and this pass overlap. An earlier pass cannot certify every path on this build. External file providers, physical pairing and on-device location restoration remain unverified.

**Package.** The [private build](https://github.com/N3moStudio/Elsepin/actions/runs/52073109185) is 2.7.9 (165). All 1,040 macOS Swift tests passed. The application sources on the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) match the package. The IPA needs signing. Its private Stop film and experimental phone-only VPN extension are absent. No release or app merge. The generated project and private transfer checksum matched. Locally, 1,020 portable Swift checks and 187 script checks passed. The Swift counts overlap. Removed two unused views, kept the shared pin colors and reused departure cancellation. Shipping Swift is 131 lines shorter than 1db8560.

## Build 164 · Connection and focused checks

**12 of 13 passed across build 164 revisions.** Nine passed in the first group of runs. The other four needed investigation. The initial marker setup timed out before travel began. The first moving attempt exposed a missing simulator lifecycle event. Only the four blocked flows were rechecked.

[Moving marker](https://github.com/N3moStudio/Elsepin/actions/runs/52067618681) on `46c8b4d` failed. No connection drop was logged. Both marker segments responded. The recorded tap hit the center of SUV, yet Automatic stayed selected. The cause remains uncertain. The run ended before map return, Pause, Resume and Stop. Frame 3 missing. [The final test change](https://github.com/N3moStudio/Elsepin/commit/f7da658) measures the tile before sending one tap and records whether the action ran. It has local checks only.

**First pass**. [Movement and startup](https://github.com/N3moStudio/Elsepin/actions/runs/52061729679), [map](https://github.com/N3moStudio/Elsepin/actions/runs/52061752272) and [Settings](https://github.com/N3moStudio/Elsepin/actions/runs/52063101985) covered 11 previously failed checks and two interrupted ones. Nine passed immediately. The two-way speed sweep held at 6 and 1 mph after reopening. Simple location, launch, jump hint dismissal, the dark speed menu, saving a pin along a route, recent history, diagnostic notes and Arrive by reminders passed. The test clock for startup includes automation overhead.

**Connection**. [Isolate live updates](https://github.com/N3moStudio/Elsepin/commit/75b0b80) so movement no longer refreshes the entire Appearance list. The first marker attempt timed out querying Start before it could launch the session. [After correcting Start](https://github.com/N3moStudio/Elsepin/actions/runs/52065598796), XCTest stalled while reading the initial marker selection. The last acknowledgement was 24.51 seconds old. No write was pending. The monitor ran 23.60 seconds late, before any segment or SUV tap. A host timer included a blocked sampling call, so its 63.12-second interval cannot establish how long the Mac stalled.

The validation app skipped scene changes for the moving and paused scenarios. Its session reported that it was in the background. [Forward real scene changes](https://github.com/N3moStudio/Elsepin/commit/46c8b4d), require foreground at start, check the selected segment and matching preview in one snapshot and time the host separately from process sampling. A local Swift replay using a simulated transport held a paused point through 13.9 and 57.96 seconds of UI blockage. A missing response still expires. The moving route cannot use a stationary refresh.

**Map**. Eight recorded accessibility trees confirmed the north and south markers fit with 422.1 points between the nearest edges. Two preview tests stalled because an auxiliary coordinate label never appeared. [Read the actual MapKit markers](https://github.com/N3moStudio/Elsepin/commit/0c4e350), require the whole of each marker within the original margins and measure the original minimum span between their nearest edges.

**Backup**. In Settings → Import & export, iOS 26.2 displayed the exported 2 KB file. Twice the file provider failed to resolve its bookmark with error −1005. The next export stalled inside the system Replace sheet. The backup picker now asks Files for a copy using the same presenter as GPX. The reader still checks regular files, size, format and current request. A local filesystem check with simulated security scope verified that cleanup kept the original and removed the temporary file.

**Recheck**. [All three checks](https://github.com/N3moStudio/Elsepin/actions/runs/52066793193) passed without retries on iOS 26.5. The measured gaps were 422.1 points north and south, and 283 east. Discard returned to the idle map. A road with no mapped limit accepted 31 mph from 30 mph. Map tiles finished loading after the first driving capture. Files cancellation, export and reopening the actual file in On My iPhone → Elsepin all worked. An identical backup showed No changes selected with import disabled. This covered review only. The 26.2 provider, replacing an existing export and cloud providers remain unverified.

**SUV tap remains open**. XCTest spent 13.54 seconds between requesting and synthesizing the tap. In two earlier successful journeys this took 0.20 and 0.15 seconds. The input record and both accessibility trees put the tap at the center of an 80 × 81 point button. The preview and selection still showed Automatic. The runner restarted with zero additional tests. Slow automation is plausible. The recording does not establish whether SwiftUI received the touch. The final test code checks for one enabled, unselected, fully visible tile, taps its measured center once and preserves the existing selected-state, preview, map and session assertions. The test app logs action delivery and immediate readback. Swift syntax checks, 11 marker probe tests and a geometry check against saved event records passed locally. No further simulator run after the focused inspection.

Reviewed all 233 available screenshots in the focused runs. 9 images listed in the manifests were missing. The launch measurement had no screenshots. Use an iPhone 17 Pro Max simulator with standard text. No widgets, physical pairing or phone location restoration were tested.

## Build 163 · Paused trips and Settings

- **Cause and change**. On the [162 driving run](https://github.com/N3moStudio/Elsepin/actions/runs/52038903030) the monitor ran 8.11 seconds late and the last acknowledgement was 18.03 seconds old. The two paused-stop attempts also timed out with no write in progress. [Keep the acknowledged point refreshed](https://github.com/N3moStudio/Elsepin/commit/d642588) while the main thread is busy. Only the paused foreground route can lend its existing writer to that task. Record the actual acceptance time, preserve the existing deadline and join the task before resuming or jumping. The simulator-only map readout stays below the status bar and resamples when the planner closes.
- **Controls**. [Show Cancel in the native alert](https://github.com/N3moStudio/Elsepin/commit/44b626a). Check a custom speed before restoring all five presets. Tap the measured Minimize UI switch thumb once and check persistence on reopening. Keep the six-second deadline.
- [All four trip checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050893935) passed first try. A drive held 15 mph across both legs through Pause. Restore leg speeds returned to 42 and 51 mph, then Resume and Stop worked. A paused trip accepted a stop ahead and changed its one-minute wait to Pass through. A second trip rejected a stop behind the current point, kept the draft and confirmed the same location six times over 60.81 seconds. Only Resume moved toward the new stop. A deliberate interruption required confirmation before reconnecting and returned paused.
- **Settings**. [Four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050324665) passed first try on the earlier 163 revision at 44b626a. Settings → Route defaults → Restore starting presets shows Restore presets and Cancel in light and dark mode. Cancel kept Walk at 5.2 mph and confirmation restored 3.0 mph. Minimize UI worked with one tap and left Pause and Stop accessible. Only the test for that switch changed.
- **Speed controls**. [Three checks](https://github.com/N3moStudio/Elsepin/actions/runs/52054276909) passed first try. A manual 90 mph target held across both driving legs and after reopening. Restore street speeds brought back the mapped 25 mph limit and the 42 and 51 mph leg targets. Without a mapped limit, Restore leg speeds restored both targets. Use usual speed returned Walk from 4 to 3 mph and Drive from 42 to 31 mph. Both held on reopening.
- **Fast drag remains open**. On the first attempt the paused trip lost contact with the speed editor open at 3.5 mph. Reconnect replaced the route menu. The simulator log starts after this event, so the cause is unknown. On retry the thumb and stored value agreed at 3.5, 4.3 and 6 mph, including release and reopening at 6. Screenshot capture timed out before the reverse drag. Both directions passed in build 162. The current result remains failed.
- **Timed stops and return trips**. [All four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050946519) passed first try. The movement clock restarted 4.07 seconds after a four-second stop without a catch-up jump. Skip wait kept the trip paused. The first recorded movement for the next trip was at 17.75 seconds for a 15-second delay. Cancel held the destination for 15.01 seconds past that deadline.
- **Map actions**. [Three jump checks and Auto-stop](https://github.com/N3moStudio/Elsepin/actions/runs/52050910177) passed. A user pan won over a pending jump. A rejected jump left the camera alone. A paused jump waited for confirmation and retained zoom.
- **Open during active travel**. In the same run, Settings → Location marker stalled during a query for While moving, before the SUV tap. The monitor ran 57.03 seconds late. The last confirmation was 57.96 seconds old with no write pending. The preview then showed SUV, but the map had already lost contact. The test could not verify Pause, Resume and Stop after choosing the marker. A main-thread sample and independent host timing would help distinguish an app stall from simulator scheduling. Keep the safety cutoff. The paused point must never substitute for active motion.
- **Route preview and map controls**. [Simple and Advanced](https://github.com/N3moStudio/Elsepin/actions/runs/52050935943) passed first try during travel and Pause. Four checks failed twice. In three, XCTest could not read the simulator’s projected route points. Both endpoints visibly clear the controls in the northbound and southbound screenshots. Exact margins, eastbound fit, changing speed from the Simple unmapped road preview and dismissing the hint by holding the route remain unverified. In dark mode the first launch timed out. The retry showed Mode & speed at the top of the menu but timed out checking its bounds before tapping.
- **Private build**. The [packaging run](https://github.com/N3moStudio/Elsepin/actions/runs/52050874712) passed 1,038 macOS tests. The generated project matched. App and extension identities, assets and the private transfer checksum were verified. Local checks passed 1,018 Swift and 186 script tests. The IPA requires signing and omits the private Stop video. Widgets, actual device pairing and on-device location restoration were outside this round.
- **Coverage**. Build 163 on the iPhone 17 Pro Max simulator covered 27 cases (21 first try · 0 on retry · 6 failed). All 337 available screenshots were reviewed. The manifests list 11 missing images. Four checks ran at 44b626a before the paused-session change and 23 ran at d642588. Across revisions the original 18 now have 10 first try · 4 on retry · 4 failed. See the native results for the broader walkthrough.

## Pro Max review · 27 December 2026 UTC

- **Final Pro Max checks**. The [five checks on 162](https://github.com/N3moStudio/Elsepin/actions/runs/52038903030) confirmed the fast sweep in both directions and the usual-speed resets on the first attempt. Walk went from 4 to 3 mph and Drive from 42 to 31 mph. Both held on reopening. The movement slider measured 46.3 pt in the inset sheet. All five Route defaults sliders measured 48 pt. The full driving check ended at Connection lost twice. The first drag left the value at 42 mph with no recorded manual override. The second attempt stopped before the edit. The cause remains open. In both light and dark Settings, the preset prompt offered Restore presets with no visible or accessible Cancel on either attempt. Dismissing by tapping outside and later steps remain unverified.
- **Coverage**. The review covered 269 checks across revisions. Of these, 222 passed first try, 22 passed on retry, 21 failed and four have no conclusive result. The original 18 include nine first passes, four retry passes and five failures. All 6,655 available screenshots were reviewed. Manifests list 101 missing images and two other runs lost their image exports.
- **162 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/11acbfa) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/52038918749). The unstarted 161 packaging job was superseded by 162. The generated project and transferred IPA matched. All 1,032 tests on the Mac passed. Signing and phone checks remain open. No public release.
- **Widget results**. The [four preview checks](https://github.com/N3moStudio/Elsepin/actions/runs/52036757515) and [five editor and action checks](https://github.com/N3moStudio/Elsepin/actions/runs/52037039981) passed first try. The Home Screen test stalled in SpringBoard after Add. The app-side previews and the system registration have separate outcomes.
- **162 candidate**. The faster slider sweep passed and Walk reset held on reopening. Drive failed before reset during launch. Route defaults read 43.99999999999994 pt against a 44 pt minimum in light and dark modes. The separate inset movement sheet measured 42.4 pt for the slider and 46.25 pt for both buttons. Use 48 pt native controls in the existing space. Check the slider height in both sweep and reset. Keep the strict geometry assertions and 350 pt sheet cap.
- **161 candidate**. [Widget review](https://github.com/N3moStudio/Elsepin/actions/runs/52024972575) showed indistinguishable enabled and disabled Save labels, faint help and 38 pt medium route links. Adopt the existing disabled opacity, muted app text and minimum target height. Verify the empty and repaired states and both handoffs. No change to storage or movement.
- **Widget validation**. [Four iOS 27.2 checks](https://github.com/N3moStudio/Elsepin/actions/runs/52024972575) queried buttons where widget previews exposed links. Require the exact role for each runtime. Keep the two layout counts, exact pin and route names, tile geometry, destinations and idle session checks. Require the tapped targets to be hittable. No production code changed.
- **160 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/1f5f40c) · [Build](https://github.com/N3moStudio/Elsepin/actions/runs/52028338888). All 1,032 macOS tests passed with Xcode 26.6. The generated project and private IPA matched. App, both extensions, 13 icon choices and Metal verified. Signing and phone acceptance remain open. The private Stop film is not included.
- **159 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/ab84131) · [Build](https://github.com/N3moStudio/Elsepin/actions/runs/52027258996). The verified transfer matched. All 1,030 Mac tests passed.
- **Active map**. [The route resumed testing on iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/52012502741). Compact and dark directions passed first try. Menu passed on retry. Minimize remained off after a single thumb press twice. [Stop](https://github.com/N3moStudio/Elsepin/actions/runs/52010792609) retained the unconfirmed warning. Pending Hide passed on retry. Xcode disconnected before along-route pin saving.

## Pro Max review · 26 December 2026 UTC

- **160 candidate**. [Backup](https://github.com/N3moStudio/Elsepin/actions/runs/51994362413) passed eleven checks first try. Both Files round trips appended (2) to a name supplied by the file. Track explicit and generated titles separately. Keep the new-name limit and original trip identity. The active export confirmation had dark text on charcoal. Reuse the report button foreground. The [sheet review](https://github.com/N3moStudio/Elsepin/actions/runs/51995705334) showed the saved timestamp explanation while recording was off. Restrict it to a successful write and assert both states.
- **159 candidate**. The [new preview regression](https://github.com/N3moStudio/Elsepin/actions/runs/52005046487) hid the focus text inside a 60 by 142.3 point button, although the accessibility label and focus behavior worked on retry. Remove fixed sizing, measure the symbol and caption together and check the standard frame in saved and drawn previews.
- **Route search**. The same run passed the 50-route and unsaved-route save checks on retry. The disconnected-stop check stopped before editing. Its failure captures showed the named confirmation. Query that alert directly, require its two buttons to be hittable, and require a populated snapshot before decoding. Keep the ten-second deadlines and all saved data assertions.
- **158 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/0d70dbe) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/52021630295). The private copy matched the verified package. All 1,030 macOS tests passed with Xcode 26.6. Signing and device acceptance remain open.
- **Planner footer**. [Seconds and search](https://github.com/N3moStudio/Elsepin/actions/runs/51999925190) passed on the first try. Cancel restored 90 seconds, a single edit saved 97 seconds at the café, and Apply to all saved 43 seconds at both stops. In the destination-only draft, Import from Maps showed through disabled Show route. Use the existing canvas for this case too. Assert the disabled state and reachable Cancel, then recheck the original preview.
- **157 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/b432510) · [Build](https://github.com/N3moStudio/Elsepin/actions/runs/52014200588). All 1,030 Mac tests passed on Xcode 26.6. The generated project and SHA-256 matched. Verified the app, both extensions, resources and Metal library. Signing and real alert delivery still need an iPhone. No private Stop film.
- **156 driving and Stop**. The [first-try test](https://github.com/N3moStudio/Elsepin/actions/runs/52008631994) changed 42/51 to 15/15 mph, resumed, paused with zero recent speed, reopened at 15 and restored the original plan before Resume and Stop. [Lower-edge holds](https://github.com/N3moStudio/Elsepin/actions/runs/52008300648) reached the symbol but sometimes panned instead. Retry moved the preview. Neither attempt sent a location. [Paused route editing](https://github.com/N3moStudio/Elsepin/actions/runs/51990378083) still failed on the earlier source. Reconnect passed on retry. The geometry check stopped before the speed editor.
- **Reminder change in 157**. The [iOS 27.2 save](https://github.com/N3moStudio/Elsepin/actions/runs/51963761960) showed the busy state through both deadlines without a permission sheet, edit row or alerts-off recovery. The exact missing callback is unknown. Bound only the pre-registration check. Wait seven seconds and defer timeout while the app is inactive. Preserve errors, timing and the separate system registration result. A late permission result cannot schedule an unwanted alert. The existing alerts-off action stays explicit. Read disabled reminders from local storage before querying iOS. Four portable tests cover success, rejection, inactivity, cancellation and a delayed answer after retry.
- **Drive handoff check**. [Movement and safety](https://github.com/N3moStudio/Elsepin/actions/runs/51993808599) reached Location marker, but a segment query timed out before testing movement controls. Auto-stop and the paused jump passed on retry. A later pan could not be checked after the pending jump expired. Keep these results. Add a separate Pro Max check from an intermediate slider drag through real speed readback, both driving targets, Resume, Pause, one-tap restore, Resume and confirmed Stop. No app code changed.
- **Saved pin adjustment**. [Both original attempts](https://github.com/N3moStudio/Elsepin/actions/runs/51998152285) received the first touch on the saved annotation but did not begin the hold. The map panned. Subsequent presses missed the marker because the test repeated an old screen point. Read the current 85% height before each press. Keep the same number of attempts, duration, displacement, waits and final coordinate checks. Require No location sent on every attempt and retain evidence of each miss. In the simulator only, batch gesture display updates in memory instead of writing preferences in touch callbacks.
- **156 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/7bc4aee) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/52005067439) · [Simulator checks](https://github.com/N3moStudio/Elsepin/actions/runs/52005046487). Xcode 26.6 passed 1,026 tests. Local checks passed 1,006 portable Swift and 186 script tests. SHA-256 `c869852460eefa8ac462d3c3873db498f6de616f543cd3a655ca2548520926d8`. The upload matched the package. Verified generated project, IDs, resources and Metal library. Requires signing. Private Stop video absent.
- **156 changes**. The [park pin](https://github.com/N3moStudio/Elsepin/actions/runs/51988752980) landed between disconnected directions twice. Save stayed unavailable as intended. The stop row opened the wait sheet when no path existed. Open Change stop instead and retain the same waypoint. Test Back, a replacement pin, a second failure and restoration. The library-limit test now transfers all 50 records losslessly without drawing JSON over the active map. Preserve the original equality checks and live path requirement. Improve the dark-on-dark Share this report label and prevent Overview splitting in the preview. Recheck the targets and the original cancel paths.
- **Drive on 155**. [Reset and restore](https://github.com/N3moStudio/Elsepin/actions/runs/51992785364) verified Walk 4 to 3 mph and a planned Drive leg 42 to 31 mph. Both manual targets read 90. Street restoration passed on retry. Leg restoration after the drag remained blocked. Two main-loop stalls opening Route details left the last confirmation 188.58 and 104.22 seconds old. No update was in flight. Keep the safety limit. In focused restore tests, collect only the validation app’s main-thread symbols if the trace stalls during the transition. No sampling code runs in the IPA.
- **155 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/eace924) · [Build](https://github.com/N3moStudio/Elsepin/actions/runs/51981194085). The first job had no dependency checkout. The same revision passed 1,026 Swift tests on macOS with Xcode 26.6 and packaged on the second runner. SHA-256 `a734523d746d9ddf05e53f9c5eb15c6250d1b220ca2c1329d8a91ce1b4a311ff`. Project, bundle IDs, resources, Metal and private upload verified. Signing required. Private Stop film absent. [Light and dark](https://github.com/N3moStudio/Elsepin/actions/runs/51959044947) each measured a 34 pt Walk slider twice. Request 44 pt for the native view. Preserve the height assertion, drag, reset and restore behavior. [Arrival reminder](https://github.com/N3moStudio/Elsepin/actions/runs/51963751661) showed a stop label for a trip without stops and announced the arrival as the alert. Distinguish the times. All 1,006 portable and 183 script tests passed. [Focused checks](https://github.com/N3moStudio/Elsepin/actions/runs/51981172431) pending. [Motion checks](https://github.com/N3moStudio/Elsepin/actions/runs/51972304976) passed tight turns at 25, 45 and 90 mph. The pending jump expired before a successful release on two checks, including the manual pan. Keep the operation deadline unchanged.
- **154 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/faf7d12) · [Package](https://github.com/N3moStudio/Elsepin/actions/runs/51974334593). Passed 1,026 Swift tests on macOS, 1,006 portable Swift tests and 183 script tests. Xcode 26.6, iOS 26.5 SDK. Checked the project, identity, resources and private transfer. SHA-256 `37c8a9106c3e1607e82284e2acb20779fd2e360a46256c1a2890a6d5fa6f7d59`. Signing required. Private Stop film absent.
- **Map and permission checks**. On iOS 27.2 the [dark](https://github.com/N3moStudio/Elsepin/actions/runs/51956125549) and [light](https://github.com/N3moStudio/Elsepin/actions/runs/51956139793) simulator scenarios reported a pending notification callback. No Allow sheet appeared. Keep those tests failed. A separate run reached Stop on a reopened, unverified location. [Performance](https://github.com/N3moStudio/Elsepin/actions/runs/51933349013) reached Map but XCTest returned inconsistent launch metric counts twice. The [arrival reminder](https://github.com/N3moStudio/Elsepin/actions/runs/51963751661) showed the intended schedule, with a 30-second busy main loop warning and an unresolved Save timeout.
- **Map trays**. [Ten first passes and four setup failures](https://github.com/N3moStudio/Elsepin/actions/runs/51933246927). The Pro Max joystick occupied 104 points expanded and 82 collapsed. A retained pin covered the walker. Suppress only an overlapping, unselected origin while steering. Check Satellite + names before and after relaunch and Standard on return. Remove the synthetic banner from the narrow Follow capture. [Active route follow-up](https://github.com/N3moStudio/Elsepin/actions/runs/51973887612) requires a real enabled session button. A late Allow alert appeared in the second Minimal map attempt.
- **Off-route edits**. [Search and cancel](https://github.com/N3moStudio/Elsepin/actions/runs/51923753956) passed search recovery. Both moving edits ran into the scheduled wait at the Museum after 126.18 and 124.52 seconds. XCTest waited about a minute for animations each time. Preserve the short search fixture. Only the moving edit now begins 278 m south of the stop so it can run for its entire 420 s allowance without a scheduled pause at 1 mph. Require ordered confirmations before arrival, movement north and constant longitude. Keep the existing hold, path, saved-trip and Stop checks. No playback changes.
- **Welcome and pairing after 153**. [Pro Max comparison](https://github.com/N3moStudio/Elsepin/actions/runs/51933197415) passed consent, comparison layout, partial swipes, account-free launch and simulated setup. Defer setup passed on retry after one missed Settings → Connection tap. The row measured 400 × 74 points. The simulator took about 43 seconds to locate and check the row. The cause of the missed tap remains uncertain. Retain the five-second navigation check. Record the row before tapping it. Earlier map captions measured 3.2 to 1 against white, so use the stronger theme color already in the safety screen.
- **Editing after 153**. [History](https://github.com/N3moStudio/Elsepin/actions/runs/51923077994) preserved the saved and draft paths, original stops, wait, speed and favorite. Four passed. Recovery failed twice on an older confirmation without a visible Cancel. Improve its preview coordinates and recheck the newer alert. [Map edits](https://github.com/N3moStudio/Elsepin/actions/runs/51923880715) passed four of four. Map stop 3 became badge 4 and a paused warning suggested movement. The changes also distinguish disabled editing commands and reduce the margin around short drawings. Native comparison pending.
- **153 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/d5e16ff) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/51964172266). Xcode 26.6 passed 1,024 tests. Local checks passed 1,004 portable Swift tests and 183 scripts. Checked extension identity, resources, Metal, the generated project and private download. SHA-256 `ae077e66833494de70676cf41de50a5ebd33cc395868d36fe3e12832c3fdd610`. Signing required. Private Stop film absent. [Library](https://github.com/N3moStudio/Elsepin/actions/runs/51959214820) verified the active trip warning after a launch timeout. Delete permanently still looked like Restore. [Tour and clear](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442) exposed two timing failures in the validation host. [Map checks](https://github.com/N3moStudio/Elsepin/actions/runs/51943421572) showed a late session check before confirming the along-route pin. See [the report](../qa/NATIVE-RESULTS.md) for individual outcomes.
- **After 152**. [Saved routes and recovery actions](https://github.com/N3moStudio/Elsepin/commit/84004dd) followed [13 passing tests](https://github.com/N3moStudio/Elsepin/actions/runs/51922175209). The reason for disabling replacement sat below 50 routes. [Recovery and GPX](https://github.com/N3moStudio/Elsepin/commit/4b30578) followed [seven passing tests](https://github.com/N3moStudio/Elsepin/actions/runs/51933327356). Reject empty recent history after filtering, retain raw copies and mark multiple-copy discard. Verify an actual draft survives Cancel and 90,001 imported vertices survive a save and reload. Keep Preview off the Finish marker. [Route labels](https://github.com/N3moStudio/Elsepin/actions/runs/51937374824) verified Drive and the 86 mph first leg after Back. iOS 27.2 refused an active reminder twice. [Reminder controls and simulator timing](https://github.com/N3moStudio/Elsepin/commit/a2984bb) move the 44 pt target inside both labels and measure the actual requested stop interval in foreground scenarios. No alert or session deadline changed.
- **152 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/106a82c) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/51950479005). Passed 1,019 Swift tests on macOS. Build identity, app and extension resources, project and transfer verified. SHA-256 `90731279d2e5a056e23843f8af5a550e234ca82e05833d5a88f0c05b3ede8085`. Needs signing. Private Stop film absent. Fix the saved mode label, distinguish the built-in VPN, keep captions legible on the map and second planner, and restore the automatic 24-hour update limit. Five Pro Max second-trip checks passed on the first try. The simulated camera check passed in both joystick sizes. Check-ins and the Simple map bookmark required retries. The separate pin test stalled in notification setup. Keep these results separate from the follow-ups in [native evidence](../qa/NATIVE-RESULTS.md).
- **151 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/fc0be48) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/51933182798) · [Native evidence and unresolved checks](../qa/NATIVE-RESULTS.md). The updated comparison keeps the final plan above Continue. Next route separates the second arrival from the first and shows timing before Start route. The keyboard, pin and address checks measure touch areas. Cleanup of old reminders leaves the main thread free. Local validation passed 998 portable Swift tests and 183 script tests. The packaging job passed 1,018 Swift tests and the private download matched the package hash. Needs signing. The private Stop film is absent.
- **150 delivered privately**. [Source](https://github.com/N3moStudio/Elsepin/commit/4fb9827) · [Package](https://github.com/N3moStudio/Elsepin/actions/runs/51921921289). Includes the compact stop editor, Settings reset and pairing fixes and distinguishes Skip wait from Resume. Xcode 26.6 passed 1,013 tests. Checked app and extension IDs, SDK, Metal library, icon choices, project match and identical SHA-256 after private transfer. Needs signing. The private Stop film is absent.
- **Evidence scope**. Read each result with its revision. The same iPhone 17 Pro Max model used several iOS simulator versions. Keep launch interruptions, first attempts and later corrections separately visible. Live cycling still needs a true cycling route. A labeled walking alternative is acceptable.

## Private iPhone build 149 · 26 December 2026 UTC

[Source](https://github.com/N3moStudio/Elsepin/commit/415fc9d) · [Package](https://github.com/N3moStudio/Elsepin/actions/runs/51912625871) · [Onboarding](https://github.com/N3moStudio/Elsepin/actions/runs/51908649329) · [Planner](https://github.com/N3moStudio/Elsepin/actions/runs/51910772996) · [Pro Max catalog](https://github.com/N3moStudio/Elsepin/actions/runs/51910958960)

- **Included.** The app and widget extension share the saved configuration definition. Add stop includes nearby saved pins outside Favorites. Return to start retains the chosen arrival preview. Route details shows the temporary driving target. Settings search recognizes App Lock. The destructive warning names deleted pins.
- **Package.** Xcode 26.6 passed 1,013 Swift tests. The portable subset passed 993 and the script suite passed 182. Checked all three bundle IDs, both extensions, 13 icon choices, assets, Metal and the generated project. The private Drive copy matches SHA-256 `652f86ad074daf10d8d93296da18bbf7f753a8caed650b0e123dafa5d8370ed5`. Device signing and real pairing remain open. Private Stop media is absent.
- **Earlier source under review.** The iPhone 17 planner passed 9 of 10 tests. Both failed attempts expected an initially unstarred route to be starred. The simulator now checks both starting states. The iPhone 17 Pro Max opened all 30 directly mounted screens, confirmed two synthetic Core Location positions and cleared them. Three user journeys passed. In two others the list swipe pressed Run and left Restore below the tabs in light and dark. Those findings prompted further changes after build 149.

## Private iPhone build 148 · 26 December 2026 UTC

[Interactive Back](https://github.com/N3moStudio/Elsepin/commit/ac7f28b) · [Build 148](https://github.com/N3moStudio/Elsepin/commit/a398c2f) · [Native results and review](../qa/NATIVE-RESULTS.md). 16 of the 18 original cases passed across revisions. On the latest completed check for each, 15 passed first try and 1 passed on retry. My widget and live cycling failed.

- **During a drive → ⋯ → Mode & speed.** The new street and leg cases and the existing planner-to-drive check passed first try. The edited target covered both driving legs until one tap restored the original route, targets, mapped limits and custom stretch. One fixture included two different limits before the first stop. Another had no mapped limits. A third had one constant mapped limit.

- **Compact Mode & speed.** The iPhone 17 showed the Walk sheet in 310 pt and joystick in 263 pt, measured from the navigation bar to the bottom. The Walk adjustment and reset controls measured 46 pt high. The slider held 3.6 mph at release through 20 late updates. Both sweeps reached and reopened at 6.0 and 1.0 mph. Walk reset to 3 and Drive to 31 mph. The first joystick attempt passed in both layouts.
- **Drive wording.** Before the first edit the live slider was labeled “Speed for this leg” while the note said edits affect all driving legs. The next revision uses “Driving speed” and shows the active target in Route details. The planner retains the original choices.
- **Welcome → Back.** All three tests passed first try. The simulator recorded the page positions while the finger was down. A short drag revealed 69 pt and canceled. A longer drag revealed 248 pt and went back. Previous choices stayed selected. Check status icon contrast on the first page and verify mid-drag reversal on a signed phone.

Reviewed 64 of 64 listed screenshots in order, including failed attempts where present.

The [build 148 workflow](https://github.com/N3moStudio/Elsepin/actions/runs/51908952899) used app source a398c2f at packaging revision 09c3696. The [Mac route job](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) passed all 1,011 Swift tests. The local portable subset passed 991 tests and the script suite passed 179. The build and the private Drive copy had the same SHA-256. The generated project matched the committed one. Verified the app, both extensions, expected bundle identifiers, Metal shader and 13 icon choices. SHA-256 `760d9b6ea3484153ec7d8a80f40e0b92de2368cb21c66963d34295bb97fd2b7f`. The app, Share extension and widget extension require device signing. Real touch feel, VoiceOver, pairing, signed widgets and sustained movement on an iPhone remain unverified. The private Stop film is absent.

## Private iPhone build 147 · 26 December 2026 UTC

[Native checks, screenshots reviewed and open issues](../qa/NATIVE-RESULTS.md). 13 of 18 original tests passed on the first attempt of their latest completed check. Three passed on retry. My widget and live cycling failed. The first speed attempt timed out waiting for Resume before the slider opened. On retry the target held 3.6 mph through five late updates. Both drags moved in order. The upper target held through 19 late updates. Reopening showed 6.0 and 1.0 mph. Follow stayed on after reopening Camera. The first joystick attempt showed a lost simulated connection after closing Mode & speed. On retry, diagonal steering restored follow after a 35.2 m pan in both layouts. My widget registered once per Add. The editor showed Weekend twice, but the Home Screen still showed setup instructions both times.

- [Build 147](https://github.com/N3moStudio/Elsepin/actions/runs/51901985399) at `c62f2e4` packaged app source `a1a0c9c`. [Build 146](https://github.com/N3moStudio/Elsepin/actions/runs/51900494972) at `5b2fdc3` packaged `1b1b44e`. Each pickup branch differs from its review source only in the packaging workflow. The later change at `15f79c6` affects the UI test alone. XcodeGen regenerated the checked-in project from the same specification used in the native build.
- The retrieved packages and private delivery copies matched the build checksums. We checked the versions and executable presence for Elsepin 2.7.9 and both extensions, app identity, assets and 13 icon choices, the Metal shader, WireGuard helper and absence of simulator fixtures. Neither package contains the private Stop film or the experimental VPN extension. No signed iPhone run or release.
- SHA-256 for build 147 is `4cabf05609d00114509b307043fbd97b316b981adfead9de674c462d3d17cb3d`. For build 146 it is `e4fbc02a12472d3ef4f4d7e37dd10a0a988c30cbc85af2bce352e266690161be`.
- Build 147 passed all 1,007 Swift tests on macOS. The [native route job](https://github.com/N3moStudio/Elsepin/actions/runs/51899686384) passed 1,007 package tests and all four route UI checks. Linux passed the 987-test portable subset, 179 script tests and separate replay probes. The replay injected stale values following a release and reset. The native macOS run covers the full Swift package.

### Build 147 · speed release

[Build 146](https://github.com/N3moStudio/Elsepin/actions/runs/51899663847) passed reset on the first try. A forward gesture was cancelled before any movement. The retry reached both endpoints without reversing. Both setup traces showed the same problem after releasing inside the track. The target rose from 3.6 to 3.8 mph while the finger position stayed at 117 pt. Close the completed drag until the next touch, keyboard or assistive adjustment. Log any late native values with the restored thumb and target. Check the interior release as well as both sweeps and calculate the gesture coordinates from one frame. The same velocity and assertions apply. Local replay of the stale values, an intervening reset and a new adjustment passed.

### Build 146 · follow-up to the native QA review

- The owner accepts a walking fallback with a clear label. Keep the separate live cycling diagnostic unchanged.
- The slider now tracks the horizontal distance from the initial grab. The sweep test checks the direction of each finger, thumb and accepted target sample. Reset, precise endpoints and minimum intermediate counts remain required.
- If directions do not join, check only alternatives already returned for the same path type. Keep the 25 m limit. The warning has its own row in Stops. Exercise a disconnected stop and Restore previous route separately from the live save test.
- The failed Follow capture showed the switch on. Read it directly within the existing six seconds and check after reopening Camera. Read each widget count twice from fresh configurations and verify the unconfigured widget actually renders. Both are validation changes.
- Local checks passed 28 speed and routing policy tests and 179 script tests. See the linked native results for each attempt.

## Simulator review after build 145 · 26 December 2026 UTC

[Review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) · [all cases, attempts, frames, scores and run links](../qa/NATIVE-RESULTS.md). This is simulator evidence only. No package, release or website deployment.

- [Map](https://github.com/N3moStudio/Elsepin/actions/runs/51877238958) at `7bc48bc` passed both checks first try. A longer pan moved the camera 35.2 m, above the unchanged 20 m threshold. Steering restored follow. Minimize UI responded to a single press on the switch thumb. [Saved shortcuts](https://github.com/N3moStudio/Elsepin/actions/runs/51877275377) reported exactly one new widget.
- [Routes and search](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) passed all four retested original cases. The 1.4 mph target and identity survived editing, including at 50 routes. Place actions measured 46.1 pt at both sizes. The extra unsaved trip stopped before saving on both attempts. A directions warning overlapped the stop details. [Turn checks](https://github.com/N3moStudio/Elsepin/actions/runs/51877285596) passed, including the previously interrupted backward jump.
- [Mode & speed](https://github.com/N3moStudio/Elsepin/actions/runs/51877221770) restored both usual speeds and preserved the mapped cap and independent leg and gap speeds. The fast sweep reached both exact endpoints and retained them after reopening twice. Only the retry passed the full gesture. The target briefly rose from 3.4 to 4.3 mph during a reverse drag. Live cycling still lacks evidence of a genuine bike path.
- [My widget](https://github.com/N3moStudio/Elsepin/actions/runs/51884416303) reached the correct gallery on iOS 26.5. Communication with SpringBoard broke after Add Widget on both attempts. The check did not reach the Add or Edit registration assertions. The original extra configuration remains unexplained.
- [Expanded joystick](https://github.com/N3moStudio/Elsepin/actions/runs/51883432336) at `cb93be0` passed three checks. Review showed the 104 pt expanded tray was shorter than the 136 pt collapsed bar and pad together. [Final tray check](https://github.com/N3moStudio/Elsepin/actions/runs/51889220211) at `3764bbc` measured 82 pt collapsed and 104 pt expanded, down from the original 202 pt expanded. Collapsing, steering, reopening, cancelling and stopping worked. The camera case timed out on Follow and orientation and passed on retry. Camera frame 57 is missing.

## Native QA after build 145 · route review

Based on `49dc853`. Editing a saved route now retains its favorite state. The fixture uses the saved ID because a generated title can be shorter than the destination. **Where to?** keeps Cancel search in the field row for ordinary lookups. The pin card exposes the favorite state. Speed input is accepted synchronously and reconciled after release. The reset implementation is unchanged. The new Drive check distinguishes a 42 mph target, a 25 mph mapped cap, a custom 31 mph usual speed, a second leg at 51 mph and a 19 mph gap.

The 18 [historical selectors](../qa/failures.csv) and six guardrails are indexed separately. Local probes passed for persistence at 1 and 50 records, a single new trip, 40 simulated slider sweeps and reset scope. The first native pass at `8b9e618` used iOS 26.2 on hosted macOS 15. No package or release.

- [Map and safety](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) passed six on the first attempt and Minimize UI on retry. Both joystick pans stopped at 18.8 m. Keep the 20 m threshold, use a longer pan and press the actual switch thumb once.
- [Speed and reset](https://github.com/N3moStudio/Elsepin/actions/runs/51870036632) passed reset, including a custom usual speed. Identical reverse swipes to 1% ended at 1.3 and 2.9 mph. Use actual thumb travel at release without waiting to apply changes or overwriting a later reset.
- [Routes and search](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) passed identity, capacity, pin refresh, row stability and four extra cases. Review caught an unintended 1.4 to 3 mph change in the fixture and an obscured save confirmation. Start through the saved planner path, verify the speed and bring the notice clear of Show route. Place buttons measured 42.25 pt. Use 48 pt controls with less outer padding. Live cycling returned no cycling steps in either city, twice.
- [My widget](https://github.com/N3moStudio/Elsepin/actions/runs/51870104484) displayed Weekend with Cedar Point. Home gained one widget but WidgetCenter reported two extra configurations after editing. Check the exact count after Add and again after a fresh launch preserving the layout. [Saved shortcuts](https://github.com/N3moStudio/Elsepin/actions/runs/51870093839) passed.
- [Route seek](https://github.com/N3moStudio/Elsepin/actions/runs/51870120942) passed the pending-pan check and seven related checks. The separate backward-jump case could not acquire a background assertion during app launch on either attempt.

## Speed, Files and camera verification after 145 · 25 December 2026 UTC

[Review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) · app source `42bda66` · reinstall workflow correction `00c7b58`. No package, release or deployment.

- [First four checks](https://github.com/N3moStudio/Elsepin/actions/runs/51703936304) at `b9c961e` passed the speed switch, reset and camera. A [larger run](https://github.com/N3moStudio/Elsepin/actions/runs/51703941615) caught a missed tap during movement. At `e75e3b1` the switch ignored unchanged model updates during a touch. [The retest](https://github.com/N3moStudio/Elsepin/actions/runs/51712844465) restored a 30 mph plan and a 25 mph cap from manual 32 mph in one tap. A separate stretch kept 31 mph with other gaps at the 30 mph leg speed. The backup observer now covers the full UI test window.
- **Use usual speed** restored walking speed from 4 to 3 mph with one tap near the right edge. The row disappeared and the value held. The camera check verified the start point, direction labels in order, their display time, heading and zoom after overview. Both checks now read the value they assert without taking repeated snapshots of a changing map. The app's reset and camera logic stayed unchanged.
- **Options → Export GPX** wrote a real file, but Files could return no usable in-place URL. The [first copy-based picker](https://github.com/N3moStudio/Elsepin/actions/runs/51707707171) lost the delegate before review. Retaining it through dismissal and opening the copy once fixed both Library and planner import. [All five GPX checks](https://github.com/N3moStudio/Elsepin/actions/runs/51714367801) passed first try at `694199d`. They cover cancel and reopen, export, a new copy with exact endpoints and turn, preservation of the original, malformed input and retry, extensionless files and up to 90,000 points.
- The [fresh simulator](https://github.com/N3moStudio/Elsepin/actions/runs/51721725715/attempts/2) at `694199d` verified export and import inside **On My iPhone → Elsepin**, the original problem folder. Missing stretches, settings backup, camera and reset passed as well. The live switch still stayed off twice. At `42bda66` the label and switch area share one row action. The switch displays the accepted route state, and accessibility uses a bound native toggle. In the [Intel run](https://github.com/N3moStudio/Elsepin/actions/runs/51747275747), all switch assertions completed, including the 25 mph live status. The test exceeded its 600-second allowance and failed during teardown. The retry was interrupted. The backup check stalled when Files stayed inside Elsepin after Back. GPX, reset, camera, missing stretches and Maps link review passed.
- At `92deb3f` only the UI tests changed. The live speed scenario has 900 seconds for the full journey including teardown. The one-tap assertion and its response deadline are unchanged. If the Files picker remains in the verified child folder, the test can tap the named parent once more after waiting. [All three checks passed](https://github.com/N3moStudio/Elsepin/actions/runs/51756854655/attempts/2). GPX and settings backup passed first try. The first speed test timed out finding the sample drive in Library. On retry the switch restored the planned 30 mph and 25 mph local limit after one tap.

### Wider checks

- The [unsigned device build and 1,004 Swift tests](https://github.com/N3moStudio/Elsepin/actions/runs/51745232951/job/159965238210), [177 source tests](https://github.com/N3moStudio/Elsepin/actions/runs/51745236491), simulator audit, Companion, CloudFindMy and WireGuard loopback checks passed. The [broader run](https://github.com/N3moStudio/Elsepin/actions/runs/51708364724) also passed the Windows helper tests. Its two UI batches reached time limits. Smaller selections covered the remaining cases, including [planner](https://github.com/N3moStudio/Elsepin/actions/runs/51703993392), [setup](https://github.com/N3moStudio/Elsepin/actions/runs/51703990838) and [road speeds](https://github.com/N3moStudio/Elsepin/actions/runs/51708322908). The [first reinstall check](https://github.com/N3moStudio/Elsepin/actions/runs/51717952543) looked for the obsolete marker. After checking the current marker, [all four checks](https://github.com/N3moStudio/Elsepin/actions/runs/51730863453) passed, including welcome after uninstall and reinstall.
- **208 passed, 18 failed and 2 skipped.** Sixteen passes followed an earlier failure. Across review revisions, count each of the 228 standard-size UI methods once, using its latest completed pass or failure. Twelve enlarged-text cases were outside the routine selection. The two pairing checks require iOS 27 and were skipped on iOS 26. Simulated pairing passed. No signed phone, real pairing, VPN service or live device location was verified.
- Remaining failures include search, saved-route edits, pin details, the favorite control, a settings link during library loading, a fast speed drag ending with a change event and diagonal joystick tracking. See [search and pins](https://github.com/N3moStudio/Elsepin/actions/runs/51712915085) and [map controls](https://github.com/N3moStudio/Elsepin/actions/runs/51712923926). The minimal map switch and shortcut reorder failed. The moving-marker check stopped before Pause. [Tight turns](https://github.com/N3moStudio/Elsepin/actions/runs/51717941622) passed at 45 and 90 mph. The pan-during-jump test missed its release control, and the job timed out after the test log was written.
- Two [Session Safety checks](https://github.com/N3moStudio/Elsepin/actions/runs/51712905127) timed out despite visible controls. [Saved shortcuts](https://github.com/N3moStudio/Elsepin/actions/runs/51717963531) lost contact with the Home Screen after Add. [My widget](https://github.com/N3moStudio/Elsepin/actions/runs/51730134289) could not confirm installation. [Connection and cycling](https://github.com/N3moStudio/Elsepin/actions/runs/51729896896) passed four simulated checks. Apple Maps returned walking directions for New York and Irvine on both attempts, so the live cycling check failed.
- Reviewed 2,321 available captures, including retries. The exported sets were missing 51 referenced images. The broad UI batches and the timed-out motion job provided logs without exported screens. Runner allocation failures and [the Intel run](https://github.com/N3moStudio/Elsepin/actions/runs/51730454219) that lost a host and then timed out loading Accessibility before UI execution are excluded from the counts. Keep captures and logs outside Git.

## Route and setup review after 145 · 24 December 2026

[Review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) only. No IPA or release. See the [screen review procedure](SCREEN-REVIEW.md) and [design decisions](ELSEPIN-STYLE.md). The [public handoff](https://github.com/N3moStudio/Elsepin/commit/b9e8ba8) updates docs only.

- In the planner, check one divided Options group, separate path and movement choices, Keep path first, the new departure choices and speed map access under Add stop. In a trip use **⋯ → Mode & speed**. The live speed line is passive. The editor distinguishes how many legs it changes, lower limits, and recent simulated movement.
- The missing-limit editor places turns, stops and stretch lengths first. A short gap can offer **Use estimate** when the two neighboring limits agree. Keep manual choices separate from recorded coverage. The revision also covers setup, VPN handoffs, icon state, pin placement, route controls and the Stop movie audio session. Welcome artwork remains open for review.
- Local checks at `f7a03f5` passed 137 selected Swift tests for route interaction, road limits and speed units. All 177 Python tests passed after the capture index change at `60ff601`. Swift parsing, identity, appearance, helper contents and repository-layout checks passed. The screenshots supplied with the design iterations are illustrative unless labeled simulator captures.
- [Road checks](https://github.com/N3moStudio/Elsepin/actions/runs/51653645718) · `1da40e2` · iPhone 17 simulator, iOS 26.5. 995 Swift tests passed. 8 of 9 UI cases passed first try. The real California file (24.7 MB) matched 49% of one 0.40 mi test route and reopened from storage. Per-leg changes, selected stretch speeds and unavailable walking recovery passed. Manual speed → restore map limits failed twice. The first attempt hit an XCTest query timeout and the second did not observe the switch return to On. 110 screenshots available, two absent from the archive. The later test touches the switch itself once and checks both the planned speed and live status.
- [Planner and setup](https://github.com/N3moStudio/Elsepin/actions/runs/51656961959) · `123c8e0` · 997 Swift tests passed. 19 of 22 simulator cases passed first try. Reviewed 307 available screenshots. Six were absent from the archive. Verified the expanded Options rows and smoothing explanation, the three departure choices, opening a saved leg, recalculating directions, changing modes after unavailable walking directions, traffic controls and the provider screens with test data. This run predates the simplified speed editor.
- Three cases failed on both attempts. Dragging the start handle ended 10 pt short of the expected x coordinate. The tray test scrolled toward the top while its Appearance slider was below the fold. The native GPX picker opened inside the Elsepin folder under On My iPhone and the test stalled looking for the root. At `ecccb80`, preserve the initial finger offset before pan recognition, let the smoothing title wrap, scroll down for Interface size and verify the local folder and parent before saving and importing the GPX. Keep the original drag accuracy and Undo assertions.
- [Initial UI run](https://github.com/N3moStudio/Elsepin/actions/runs/51652996707) · `074a78b` · 994 Swift tests passed. The UI step timed out at 115 minutes and attachment export timed out at eight minutes. The origin pin test passed. Clash file cancellation and compact destination had failed or incomplete attempts and both passed on `123c8e0`. Fourteen selections had no result from this first Mac. No screens from that run were available.
- Runner issues, excluded from UI counts. [Initial queue](https://github.com/N3moStudio/Elsepin/actions/runs/51655691549) superseded before Mac checks began. [macOS 26](https://github.com/N3moStudio/Elsepin/actions/runs/51663931167) could not acquire an ARM runner. For the [map recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51672350465), the Intel host lost contact with GitHub and reported zero steps and no UI results. The Python and WireGuard jobs passed. The selection later ran on the second Intel attempt.
- [Speed and trip screens](https://github.com/N3moStudio/Elsepin/actions/runs/51666079028) · `9e97708` · 1,002 Swift tests and 14 of 16 simulator cases passed first try. Reviewed 228 captures across 15 cases. Four frames were missing. The test showed a 31 mph custom stretch, a 30 mph leg and mapped 25 mph roads. The route tray collapsed correctly. Pause and Stop stayed accessible in both map views. The speed list and per-stretch reset passed, including with no map. One test reopened the menu but XCTest could not hit Mode & speed on the animated map. The other missed Use usual speed at 92% of the row width and kept 4 mph instead of 3 mph. At `a083eec` the action fills the row, the empty group is hidden and the UI test taps the center of the menu item using its measured position. It still checks restoration with a single switch tap.
- The [backup ARM host](https://github.com/N3moStudio/Elsepin/actions/runs/51678948980) had no runner available. Only the lost Intel job was requested again, with identical source.
- [Map and setup recheck, attempt 2](https://github.com/N3moStudio/Elsepin/actions/runs/51672350465/attempts/2) · `ecccb80` · 1,004 Swift tests and 8 of 10 simulator checks passed first try. Reviewed 125 frames. Four were missing. Verified drag accuracy and one-step Undo, the compact tray, onboarding edge swipe, tunnel settings, two pin workflows, speed preferences and the Stop video playback and Skip rules with test data.
- Two checks failed twice. In the GPX test the first attempt stalled in Files. The next saved a file and reached the folder containing it, but the test could not identify the local destination during import. The camera test confirmed the start position. It timed out waiting for **Facing travel** even though the failure log recorded that message for 3.1 and 2.7 seconds. The subsequent zoom and heading assertions did not run. Neither failure proves a defect on an iPhone.
- [Leg wording and fallback speeds](https://github.com/N3moStudio/Elsepin/actions/runs/51667521464) · `f7a03f5` · 1,004 Swift tests passed. The manual speed test lost its XCTest connection while reading the changed speed, then could not launch the app. The missing-stretch test started without finishing. Five selections had no result. The UI and attachment steps timed out after 115 and eight minutes. The log and outcomes survived but there were no screenshots, so the earlier stretch captures do not verify the newer wording.
- [Final speed recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51682214581) · `a083eec` · 1,004 Swift tests passed. Reviewed 146 available screenshots, two absent. Verified **Speed for this leg**, a gap described by start and length, a fully mapped test leg and the live **⋯ → Mode & speed** menu. Changing 31 to 32 mph persisted on reopening. **Use usual speed** timed out once even though the failure report and final screen both showed the restored 3 mph. The retry passed. Switching back to **Follow mapped limits** remains open. The first attempt timed out capturing a screenshot. On the second, the switch stayed off after a single simulated tap during travel. The planner switch had turned off correctly.
- Across the review revisions, the latest completed result for 38 distinct UI cases was 34 first-attempt passes, one pass on retry and three unresolved cases. This is not a full rerun on one revision. Keep live mapped speed restoration, native GPX import and camera feedback open. The simulator does not verify signed iPhone pairing, provider handoffs, icon changes, actual touch latency, live location or Silent Mode audio. No new package was produced.

## Private iPhone build 145 · 24 December 2026

- [Build 51546359229](https://github.com/N3moStudio/Elsepin/actions/runs/51546359229) packaged 2.7.9 (145) on `pickup/iphone-145` at `6c80c0f` from `f0f0d94` with Xcode 26.6 and the iOS 26.5 SDK. The Mac passed 988 Swift tests, 173 script tests and 107 cloud tests. The Windows helper suite ran 21 tests with one platform skip. The [six Stop simulator checks](https://github.com/N3moStudio/Elsepin/actions/runs/51531000177) used a separate movie.
- Verified the encrypted download and the original IPA checksum. Locally added the original H.264 Reel, renewed the host ad hoc signature with apple-codesign 0.29.0 and retained the two extension signatures. Verified the executable page hashes, entitlement and resource hashes, 13 icons, Metal library, helper archives and the byte-identical movie with audio. No experimental tunnel extension. The local IPA has 28,261,661 bytes and SHA-256 `bb1f641ac134613e075863394bc56be53f658fcb689a8fa7d64050dfe2471ce9`.
- Sign the app and both extensions for the iPhone. Device installation and playback remain unverified. Keep the Reel and IPA private. No public app release or website deployment.

## Daisies after Stop · 24 December 2026

- Review branch after 144. Confirming **Stop spoofing** sends the normal clear immediately. Only an acknowledged manual stop starts the local player. The first completed viewing saves a workspace-local Skip preference. Stalled playback returns to the app and does not count as completed.
- Only the original daisy animation, scrolling code and audio were chosen. The earlier 15-second rendered substitute is confined to Validation/Support. Simulator runs exclude real media. The optional local resource is `Elsepin/Resources/StopDaisies.mp4`. Provide it before generating the Xcode project. No resource means no playback. Keep the private recording and music out of Git.
- The local resource is the creator’s original 720 × 1280 H.264/HE-AAC file at 30 fps. Its 450 frames, code and audio were verified outside the simulator. A separate 1080p VP9 source is unsuitable as the default iOS asset. The user’s screen recording is not part of the app.
- [First run](https://github.com/N3moStudio/Elsepin/actions/runs/51521916733) passed seven of ten checks. The clear was accepted but the film did not appear. The presenter now resolves the active, unlocked scene window after the clear succeeds and validation observes the same privacy lifecycle. [First replay check](https://github.com/N3moStudio/Elsepin/actions/runs/51527592124) passed on iOS 26.2 after one retry to establish the simulated hold. It verified a full first play, relaunch, Skip and dismissal. The held-pin test now asks for notification access before starting, using the existing Connection Doctor setup.
- [Final six simulator checks](https://github.com/N3moStudio/Elsepin/actions/runs/51531000177) passed on the first attempt at `f7e9321`. Verified first viewing, Skip after relaunch, a moving route, a held pin, Wi-Fi cancellation and both failed-clear recovery paths with the synthetic movie. Two earlier simulator jobs expired in the hosted Mac queue before acquiring a runner.
- 987 portable Swift tests and 173 script tests passed locally. The phone still needs a private build and device playback check.

## Stop confirmation · 24 December 2026

- The first native alert tinted both labels. `9373cd4` introduced a shared glass panel for the map and Connection Doctor. [Unsigned device compilation](https://github.com/N3moStudio/Elsepin/actions/runs/51491161660/job/159127095822) passed with 985 Swift and 173 script tests. The first simulator selectors looked for a generic container. iOS identified the modal as an alert. `2b27a07` fixed the selectors and [all eight checks passed](https://github.com/N3moStudio/Elsepin/actions/runs/51503749812).
- `d1d6b82` puts the neutral **Stop spoofing** button on the left and the blue **Cancel** button on the right. Verified the [Wi-Fi](design/Stop-WiFi.png) and [cellular](design/Stop-cellular.png) screenshots on iOS 26.5. Both actions measured 140 × 48 pt at standard text size. The panel stacks controls at larger sizes. Those sizes and a physical phone remain unverified.
- [Eight checks passed on the final layout](https://github.com/N3moStudio/Elsepin/actions/runs/51504027077/job/159169259480), including cancel, stop, replacing a route, held pins, Simple mode, interrupted sessions and pending or unconfirmed clears. The first replacement test timed out waiting for the initial route before tapping Stop and passed on retry. No IPA or release.

## Private iPhone build 144 · 24 December 2026

- [Package run 51478457069](https://github.com/N3moStudio/Elsepin/actions/runs/51478457069) built 2.7.9 (144) at `619f417` from review `0009e80`. The app source matches `9224a10`. Xcode 26.6 passed 985 Swift tests and 173 script tests. The companion suite ran 21 with one platform skip and the cloud suite passed 107.
- Verified the encrypted pickup digest and the IPA's app, Live Activity/widget and Share targets, version, ARM64 device binaries, 13 icon choices, shader, embedded helper archives and mixed-route labels. The experimental tunnel provider is excluded. Private Drive readback confirmed 24,706,153 bytes and SHA-256 `a331d164da0acb33144b8bb963be74800aadb39a03c827d10246fcdf135f350d`, identical to the build. Device signing and phone verification remain separate. No public release or website update.

## Playback and cycling · 24 December 2026

- `5055187` avoids a main actor wait for the disabled simulator seek check. The [test report](SCREEN-AUDIT.md) records dispatch gaps, accepted pace and retries with the same speed and stall limits.
- `15e3304` compares cycling requests on public fixtures only. `e5d8787` summarizes actual route paths and shows mismatches in the leg row and its VoiceOver value. `9224a10` checks all leg modes before presenting a whole-route note. `a988070` reads each saved snapshot once and gives the recalculation test the longer allowance already available to the suite.
- `452726a` and `f7a6b86` enable unsigned validation on an alternate Mac pool and select diagnostics by SDK for both app and simulator. `b0c0247` permits one recovery when XCTest dies before it connects and no test has begun. Preserve both launch logs. [Validation at `9224a10`](https://github.com/N3moStudio/Elsepin/actions/runs/51471056305/job/159060052160) passed 985 Swift tests, 173 script tests and the unsigned production build.
- No package, website update or public app release. The implementation stays on the review branch.

## UI test follow-up · 23 December 2026

- The [follow-up results](SCREEN-AUDIT.md) combine the latest recorded attempts across review commits. All 16 previously missing tests now have results. The initial 77 passes below remain a historical count.
- `13f9015` schedules route wakes against a deadline and credits a scheduled stop interval when a foreground wake is moderately late. It preserves the upper bound on stalls and resets the movement clock on departure. The [four-second stop](https://github.com/N3moStudio/Elsepin/actions/runs/51414334975) passed the original arrival deadline on the first attempt. The steady playback test in that same job failed twice.
- `3dc9aa4` uploads individual attempts before screenshot export. `aa4a248` targets the native switch for mapped limits and measures the selected timing tests in Release. `d4d5d20` preserves the simulator Keychain and widget group when the same installation needs both. `031cc65` checks the pairing actions for the installed OS and dismisses the correct Files view. `a0181c1` prepares held sessions before timing and scrolls toward the current size label. `9352b06` removes full accessibility hierarchy dumps from the playback timing window while preserving screenshots and the original assertions.
- `1f4f0c3` covers the car-only response observed in live cycling requests. [Both public routes](https://github.com/N3moStudio/Elsepin/actions/runs/51404453869) still failed the bike directions requirement. The separate walking path retained its fallback label.
- The [production Release compile](https://github.com/N3moStudio/Elsepin/actions/runs/51414334975/job/158866378921) passed 982 native Swift and 172 script tests. The Linux adapter passed 981 Swift tests locally. The Release job used no signing. No new IPA, release or website change.
- **98 of the 100 selected UI checks passed and two failed.** The [90 mph test](https://github.com/N3moStudio/Elsepin/actions/runs/51426158528) failed twice. The simulator measured 58.83 and 80.66 mph against the required 84–96 mph. The largest gaps between confirmations were 6.24 and 1.26 seconds. Every adapter write in the measured windows finished in under 0.17 seconds. Pause held the coordinate on both attempts, Resume advanced within the allowed step and Stop cleared the session UI. The [test report](SCREEN-AUDIT.md) compares the full simulator with a separate replay of the same adapter timings.

## Live Activities and regression checks · 23 December 2026

- Review code through `ef2403b` uses the containing app for a Live Activity tap and provides signing guidance for the installed extensions. The [unsigned production compile](https://github.com/N3moStudio/Elsepin/actions/runs/51295469915/job/158457009947) passed 978 Swift and 170 script tests. No IPA, public release or site change.
- [Screen and connection audit](SCREEN-AUDIT.md) — This audit selected 100 of 232 UI test methods across several revisions. **77 passed, 7 failed and 16 had no recorded result.** Ten of the passes followed an earlier failure. The other 132 methods were outside this audit.
- [Independent readback](https://github.com/N3moStudio/Elsepin/actions/runs/51241091283/job/158277460565) confirmed both simulated points. Real pairing, VPN activation, signed widget access and restoring the live location still require an iPhone.

## External VPNs · 23 December 2026

- **Build 143 passed and went to private Drive.** Xcode 26.6 linked the iOS 26.5 SDK and passed 977 Swift tests. Python ran 162 script, 21 companion and 107 cloud tests with one platform skip. Verified the GitHub artifact digest, native app and both extensions at 2.7.9 (143), icon resources, Metal, connection diagnostics, profile and pin picker markers, and absence of simulator fixtures. The 24,695,042-byte IPA matched the build and Drive SHA-256 `c800e778b7433578e75a44e8e75b21879465aa800677f1d4a95a987e72943030`. It uses legacy MetricKit and leaves out the iOS 27 reduced-resource visual hint. No release or site update.
- The [simulator audit](SCREEN-AUDIT.md) records which setup, pin, cellular Stop and export checks completed and which timed out.
- [Build 142](https://github.com/N3moStudio/Elsepin/actions/runs/51234600207) uses the review source at `e9e480e`. The [Intel pickup 143](https://github.com/N3moStudio/Elsepin/actions/runs/51234921861) uses `2799cd1`, with the same phone changes and the build 141 SDK fallback. The follow-up `8c64661` adds simulator fixtures and tests only. Use build 144 or later for another app package.
- The [source checks](https://github.com/N3moStudio/Elsepin/actions/runs/51234607973) and [WireGuard job](https://github.com/N3moStudio/Elsepin/actions/runs/51234604300/job/158255984064) passed. Four synthetic profiles each completed 12 two-stage exchanges with restarts and rejected a stale profile. The phone report contains no WireGuard attempt in its diagnostic window. These results cannot isolate the cause of a specific on-device failure.
- Local checks passed 976 Swift tests with the Linux adapter and 162 script tests. A local harness ran the connection model with simulated network, session and service responses in 29 cases, including cancellation, late provider changes and replacing a pairing during retry. The Swift-generated Clash Mi file passed both a structural check and Mihomo 1.19.35 configuration validation. No VPN was installed or started by these checks.
- Check the [setup guide](../SETUP.md#clash-mi-on-review-builds-142-and-later) for the on-phone sequence. A physical phone is still needed for provider activation, a real authenticated session, background survival and a confirmed clear. Do not interrupt an active session or replace a working pairing just to test another VPN.

## Pairing and starting points · 23 December 2026

- **141** passed 972 native Swift tests and 162 + 21 + 107 Python checks. Verified the encrypted GitHub artifact and matching SHA-256 of the 24,669,799-byte IPA on private Drive, `7a045b55b65cd8e0d7547ca66ac0798bc3dc2053d1420e6cb8cff02401f8de18`. App and both extensions have version 2.7.9 (141). Verified the native connector, Metal library, asset catalog, pin picker and retry markers. Test harness markers and pairing files were absent.
- The [second 26.5 check](https://github.com/N3moStudio/Elsepin/actions/runs/51227073700) also passed the Doctor retry but hit the same starting-point predicate error. The [corrected test](https://github.com/N3moStudio/Elsepin/actions/runs/51232626002) uses predicate arguments instead of embedding a newline.
- [iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/51227391271) passed both pairing navigation tests. A blocked route kept its preview through pairing, Home and foreground return. Settings and Connection Doctor kept pairing open. These tests used a simulator adapter. [iOS 27.2](https://github.com/N3moStudio/Elsepin/actions/runs/51226795391) passed Settings and Doctor navigation, one Doctor retry without sending a location, and setup deferral followed by saving a searched pin. These runs exercised the navigation changes before the banner refinement. The 27.2 run failed overall because the new starting-point test used an invalid predicate before opening the picker.
- An imported pairing file worked with LocalDevVPN in a phone report. WireGuard did not work in that test. This does not establish an iOS version issue, a general WireGuard fault or a successful on-device pairing. Preserve a working import when testing unrelated changes.
- [138](https://github.com/N3moStudio/Elsepin/actions/runs/51226629415) at `cd4148e` never obtained an Xcode 27 runner. [139](https://github.com/N3moStudio/Elsepin/actions/runs/51227065995) on an Intel runner failed to type-check the app lifecycle observer chain after passing its unit tests. The replacement build splits that view into smaller pieces without changing the order of the handlers.
- [140](https://github.com/N3moStudio/Elsepin/actions/runs/51230027223) at `b2ae386` targets Xcode 27.2. [141](https://github.com/N3moStudio/Elsepin/actions/runs/51230033942) at `6ae0667` has the same pairing and location changes, with Xcode 26.6, the iOS 26.5 SDK, legacy MetricKit diagnostics and no iOS 27 visual resource hint on a dedicated Intel test branch. Keep production on the current SDK. The queued 140 package was cancelled after 141 passed.
- A separate phone failure reached code verification with Wi-Fi available. The earlier code requested a fresh attempt and that retry was cancelled. No input value or cause can be inferred. Builds 140 and 141 remove the competing progress banner, clear the retry notice on connection and identify the pairing prompt by its wording. Diagnostic events distinguish connection, code readiness and code-check failure without logging any code. Never post or commit a device log.
- The phone recording showed **Connection details** and its pairing sheet disappearing together. The new parent-owned navigation survives conditional rows. If the connection fails before the code arrives, a fresh listener can start once after worker cleanup. Cancelling or changing the pairing prevents reinstallation. This does not identify the cause of every iOS Settings error.
- The place picker supports a new pin, even while waiting for device location. The cache and batch callback share age, accuracy, source and post-clear checks. A single five-second deadline covers a visit until an explicit retry.
- Local checks passed 971 portable Swift tests with the Linux Combine adapter, 162 script tests, 107 cloud tests and 20 companion tests. One Windows-only check was skipped. The location manager with a local test double accepted recent fixes and rejected old, future, invalid, unknown-source, accessory and simulated samples. The [GitHub checks](https://github.com/N3moStudio/Elsepin/actions/runs/51226795391) include a separate WireGuard loopback test.

## Review build 137 · 19 December 2026

- [Private package](https://github.com/N3moStudio/Elsepin/actions/runs/50555856666), source [4c65f52](https://github.com/N3moStudio/Elsepin/commit/4c65f5258ac13137b991d8cb56d02fb757f50f36). The build passed 971 Swift tests and 162 + 21 + 107 Python tests. The decrypted 24,674,921-byte IPA matched the build SHA-256 `e7180b6f308f8fc6db3faedf8d3e411ccdd84560f7570665ff0f44182509d49c`. Verified archive integrity, version 2.7.9 (137) for the app and both extensions, state catalog, absence of state payloads and simulator harness markers. No release or site update.
- [iOS 27.2 setup and recovery](https://github.com/N3moStudio/Elsepin/actions/runs/50554604571) passed all three focused checks. A simulated LocalDevVPN tunnel without an app URL handler reached the map. A connection interruption kept destination and remaining distance visible through Cancel. Reconnecting left the trip paused with Stop available. This does not test a physical tunnel, real pairing or battery behavior.
- [Live cycling on 27.2](https://github.com/N3moStudio/Elsepin/actions/runs/50554036653) and [26.5](https://github.com/N3moStudio/Elsepin/actions/runs/50555462052) failed the requirement for actual bike routes on both attempts for an Irvine public route and [Apple’s New York example](https://developer.apple.com/documentation/mapkit/mkdirectionstransporttype/cycling). Standard MapKit requests without alternatives also returned automobile (1). The 26.5 capture shows cycling requested (8) and moving steps all automobile (1). The app rejected those routes and identified the walking alternatives. Keep the live test strict. Do not infer results on a physical phone. New preview actions clear a saved walking preference or review a bike GPX when no ride is found. The GPX reader and track builder accepted separate 139- and 198-point samples from [FOSSGIS OSRM](https://routing.openstreetmap.de/) with [OpenStreetMap data](https://www.openstreetmap.org/copyright). The app makes no automatic request to this service.
- [Reminder registration on iOS 27.2](https://github.com/N3moStudio/Elsepin/actions/runs/50553763382) rejected one-shot and Arrive by scheduling twice each. The text metadata format did not resolve `UNErrorDomain 2003` (“Source is not authorized”). Code still reads prior binary metadata. [iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/50554384854) passed the save, repeat, pause, edit and delete sequence and reopening a saved pass-through. The paused-trip test tapped the playback bar while the Add button was underneath it. The rerun scrolls past that bar first.
- [Build 137 on iOS 27.2](https://github.com/N3moStudio/Elsepin/actions/runs/50555786575) passed the Files → GPX preview → save → reopen sequence with no start, and the blocked permission path for reminders. The test explicitly chose **Save with alerts off** and found the switch still off after reopening. Registration and delivery on iOS 27.2 remain open. Existing passing checks on iOS 26.5 do not close that issue.
- [iOS 26.5 paused route rerun](https://github.com/N3moStudio/Elsepin/actions/runs/50556186734), test-only revision `c119db7`, passed on the first attempt. Paused an active trip, opened Route details, added an upcoming stop without ending the trip, changed its wait to pass-through and confirmed Resume and Stop still available. The production code matches the packaged source. Physical movement, real tunnel loss, notification delivery, widget entitlements and device performance are unverified. See [the phone checklist](PHONE-137.md).

## Test build 136 · 19 December 2026

- [Phone checklist](PHONE-136.md) · [Private 2.7.9 (136) package](https://github.com/N3moStudio/Elsepin/actions/runs/50535390192) from 91da98b. Verified SHA-256 `0c068ea92ac412c40bfd255e24fcb19397b9531117b76091aeb6e166f8fbf6a0`, the app, both extensions, the local index and the absence of state files and simulator fixtures. Passed 965 Swift and 290 Python tests. No release or website deployment.
- [State data](https://github.com/N3moStudio/Elsepin/tree/97c3a370eade9a9db05f90f4bf356b1def053283) covers all 50 states with varying street coverage. Fetched all 411,221,084 bytes across 50 files and verified sizes and SHA-256 values. Only the user-selected downloads are stored on the phone. The separate Newport Beach GPX matched 2,201 of 2,311 m in the portable matcher. The [gap study](ROAD-GAP-CHECK.md) found 315 differences over 5 mph in 3,350 cases where both neighbors agreed. Keep the chosen target in gaps. A short gap can show neighboring limits for context.
- [iOS 27.2 first pass](https://github.com/N3moStudio/Elsepin/actions/runs/50534417132) on 95214e3 passed 12 of 15 selected cases including GPX import, save and reopen, Maps links, Library scrolling, trip history, Settings, Session safety and mixed leg speeds. The power and missing-stretch tests passed on retry. Two queries matched duplicate controls. A reminder save reached notification registration and iOS returned `UNErrorDomain 2003` twice.
- [iOS 26.5 first pass](https://github.com/N3moStudio/Elsepin/actions/runs/50534879449) on 4ad4127 passed the missing-stretch editor. The simulator downloaded the 24.7 MB California file and showed a partial match on a short test drive. The test then looked for a saved drive on the Map tab. Full-screen Undo also matched a hidden control and MapKit marked the visible pin as unhittable. The follow-up tests return to Library, target the visible controls and press the actual annotation frame.
- Verified the exported crosshair against the four native strokes. Rasterizing the matching vector at 1×, 2× and 3× produced black strokes, transparent corners and a clear center 4, 8 and 12 pixels across respectively. The export is a reference and the app draws the shape directly.
- [iOS 27.2 download and gestures](https://github.com/N3moStudio/Elsepin/actions/runs/50536901126) on fe66545 passed the real California download and reuse on reopening the saved drive with the same coverage and no new download prompt. The test did not disable the network. Corner dragging and Undo passed in compact and expanded maps. The pin title matched both a map annotation and its address button.
- [iOS 26.5 route menu and reminders](https://github.com/N3moStudio/Elsepin/actions/runs/50537936066) on 7ad7066 passed both cases. The passive destination and menu test passed on retry after a tap timeout. Save, edit, repeat, pause, resume, All reminders and deletion passed. The iOS 27.2 registration error remains open. Verify saving and delivery on a physical phone.
- [iOS 27.2 pin adjustment](https://github.com/N3moStudio/Elsepin/actions/runs/50539167228) on e0afe83 distinguished the annotation from its address toggle. The saved pin moved on the third synthetic press without sending a location. The recording shows the open crosshair during the drag. The short gesture ended before the enlarged map loaded.
- [iOS 26.5 longer hold](https://github.com/N3moStudio/Elsepin/actions/runs/50541216741) on 8f2be3a passed on the first press with the same recognition threshold. Holding at the end of the drag showed the magnified road under the black strokes after a brief map loading delay. The coordinates, touch trace and yellow label in these recordings are simulator-only.
- The revisions after packaging changed guides, test automation and simulator recording only. [Main handoff checks](https://github.com/N3moStudio/Elsepin/actions/runs/50540009571) passed. Phone signing, pairing, on-device notification delivery, the original local cycling route and Control Center recovery still need a real device.

## Test build 135 · 18 December 2026

- [Phone guide](PHONE-135.md) · [Private 2.7.8 (135) build](https://github.com/N3moStudio/Elsepin/actions/runs/50225242177) on 0690f18. SHA-256 `f5360a6562e2afe7c82d9a026c870db83759245a3c15facedec1789242fc414d`. Verified encrypted pickup, package integrity, extension IDs and version alignment. The app, widget and share extension each request `group.com.n3mostudio.shift` in their pre-install signatures. Only the user's signed copy and iPhone can establish effective access.
- Passed 949 Swift tests, 290 Python tests, 15 Rust WireGuard tests and 48 two-stage local exchanges on synthetic profiles. [Validation](https://github.com/N3moStudio/Elsepin/actions/runs/50225238111) runs focused simulator tests separately. No physical phone was attached.
- Seven of eight focused simulator tests passed in the first run. Coverage included signing diagnostics, separate widget styling, failed walking directions followed by a drive, map focus order, manual speed and mapped limits, missing stretches and five-second undo. The Live Activities assertion ran before SwiftUI displayed the service rows. [Test-only revision 1d40a23](https://github.com/N3moStudio/Elsepin/actions/runs/50227889295) scrolls to those rows and back before exercising the main switch. The rerun passed on an iPhone 17 simulator running iOS 26.5. Confirmed both status switches were off, both extensions were present and all five widget configurations matched. All eight checks passed across the two runs. No packaged source changed.
- Verified SHA-256 for all 50 mapped-only state files and one sample on a mapped segment per state with the portable Swift decoder and matcher. The full California file and a small Newport Beach extract matched the same two GPX tracks. The first returned a 40 to 50 mph change near 1,155 m. The other had a roughly 70 m gap. These checks establish file compatibility and internal consistency only. They are not independent measurements of speed-limit accuracy.

## Test build 134 · 18 December 2026

- [Phone guide](PHONE-134.md) · [2.7.7 (134) IPA validation](https://github.com/N3moStudio/Elsepin/actions/runs/50197191174) on 22f9937. The app, Live Activity widget and share extension carry build 134. Verified encrypted pickup locally. SHA-256 `9c6dba2f995bf14f6f8d6d6c1faf5657f99e2dddfb96467e3f9cff2ed8a474cb`.
- Mac passed 948 Swift tests and 290 Python tests across the app scripts, Windows and cloud helpers. The WireGuard job passed 15 Rust tests and 48 two-stage exchanges on four synthetic client profiles. The app uses an external WireGuard profile. No physical iPhone was attached.
- [iOS 27.2 setup](https://github.com/N3moStudio/Elsepin/actions/runs/50197245900) passed the three simulated provider checks on build 134, including WireGuard profile export and LocalDevVPN verification without a URL handler.
- [iOS 26.5 Settings](https://github.com/N3moStudio/Elsepin/actions/runs/50197188093) passed 7 of 8 initially. The shortcut test queried an icon that inherited its row’s identifier. The [test-only revision f5a6062](https://github.com/N3moStudio/Elsepin/actions/runs/50200487999) targets the full-width text row, exercises all three shortcut slots, checks removal and reordering and scrolls the preset reset above the tab bar. All three rechecks passed, including the light and dark Settings checks. No app code changed between these runs.
- Inspected the 402-point-wide iPhone 17 simulator captures. Both appearances place the observed text-only separators at 32 points and the icon-row separators at 74 points. The Connection and Trip recovery symbols have the same horizontal center at 46 points. The gray return from iOS Control Center still needs a device check.

## Test build 133 · 18 December 2026

- [Phone guide](PHONE-133.md) · [2.7.6 (133) IPA validation](https://github.com/N3moStudio/Elsepin/actions/runs/50190005918) on 3931dc0. SHA-256 `352845152ed9410d3f3f96e6e7e8d61ff2e596f5b812efb047bb139c11ea2e30`. The Mac passed 948 Swift and 290 Python tests.
- [WireGuard](https://github.com/N3moStudio/Elsepin/actions/runs/50190050252) passed 15 Rust tests and 48 two-stage loopback exchanges. All three iOS 27.2 setup scenarios passed. The provider settings test retried after a UI query timeout. The test exercises profile export, simulated LocalDevVPN setup and selection controls. The phone still has to verify the pairing exchange and actual location commands.
- [UI review](https://github.com/N3moStudio/Elsepin/actions/runs/50189787823) on 9daaf1b passed 13 of 14 on iOS 26.5. The app retained the intentional Stop confirmation. The old test asserted it should be absent. The [corrected test](https://github.com/N3moStudio/Elsepin/actions/runs/50195739180) on 44cef3f passed after checking Cancel, explicit Stop and relaunch. The two remaining route-history pin writes were removed in 3931dc0.

## Test build 132 · 16 December 2026

- [Phone guide](PHONE-132.md) for the new setup, driving, reminder and recovery paths. Source revisions 1afa9d2, 85078b1, 3b4141e and cc99e7c. Review only.
- Linux passed 926 portable Swift tests and 162 Python checks. The Swift subset excludes the Combine-dependent review model and two dependent suites. Identity, appearance, helper packaging and source layout checks passed.
- The [WireGuard run](https://github.com/N3moStudio/Elsepin/actions/runs/49900696906) passed 14 Rust tests and 48 local TCP exchanges over four synthetic profiles. It exercised restart and stale-profile handling. That evidence covers the local helper. A physical iPhone is still needed to verify activation, real pairing, notification delivery and energy use.

## Route controls review · 14 December 2026

- [A · a5427d7](https://github.com/N3moStudio/Elsepin/actions/runs/49403713012)
  passed all six selected simulator tests. This option keeps Jump to a stop
  visible, folds the speed graph away and uses a compact menu for traffic.
- [B · d22128e](https://github.com/N3moStudio/Elsepin/actions/runs/49404774251)
  passed nine of eleven selected tests on iOS 27.2. The drag test passed on
  retry. The two reminder tests reached the editor but iOS rejected the save.
  This option gives more space to the map, highlights the next missing place
  and shows four traffic choices together.
- [Combined · 5fe4332](https://github.com/N3moStudio/Elsepin/actions/runs/49406770755)
  passed both traffic tests, including turning off simulated traffic during
  a drive. The compact Reset hit area measured 42.25 points under scaling.
  The next revision raises the frame to 48 while keeping the 44-point test.
- The combined checkout passed 920 Linux-compatible Swift tests and 162 Python
  checks. The native workflow for 5fe4332 passed all 940 Swift tests on macOS.
  Eight tests cover the new traffic behavior. The simulator-only reminder
  diagnostic in 59ccced reports the error stage, domain and code.
- [Reset recheck](https://github.com/N3moStudio/Elsepin/actions/runs/49411255508) — Passed on Xcode 27.
- [Reminder checks on macOS 26](https://github.com/N3moStudio/Elsepin/actions/runs/49412311047) — Passed on macOS 26.
- [Reminder checks with Xcode 27](https://github.com/N3moStudio/Elsepin/actions/runs/49412316327) — The simulator job was cancelled before a runner started. No reminder result.
- Simulator checks do not establish on-device notification delivery, pairing,
  battery impact or the accuracy of a simulated traffic pattern in the real world.

## Repository move · 14 December 2026

- The app, guides and release workflows now share the N3mo Studio releases
  repository. The existing tags, IPAs and website export are unchanged.
- The next app build checks [the permanent GitHub repository ID](https://api.github.com/repositories/1435164582/releases/latest).
  The Swift checker accepted the live 2.6.1 (89) metadata. Regression tests
  also cover the planned name change and rejection of a wrong owner or tag.
- 912 portable Swift tests and 161 project checks passed locally. The
  prior iPhone simulator results below apply to Build 131. No new IPA was
  prepared for this move.

## LocalDevVPN routing and app repository · Build 131 · 14 December 2026

- [LocalDevVPN](PHONE-131.md) checks the route to the configured peer, keeps
  the legacy address fallback when route selection is unavailable and accepts
  valid IPv4 CIDR input. Wi-Fi, pairing and a developer service check still
  determine the verified state. See [the validation run](history/runs-2026-12.md#run-49344451978)
  for this connection patch.
- The app repository includes the Swift and Rust source, tests, required
  assets, helper packages and credits. The website and archive stay in
  their own folder outside the app targets. Earlier commits remain in the [original history](history/README.md).
- Six route tests exercise current and legacy addressing, non-VPN routes,
  custom hosts, malformed input and real socket selection on loopback.
  A physical LocalDevVPN session still needs an iPhone.

## Recovery, route planning and widget backups · Build 130 · 13 December 2026

| Private test IPA | Source | Bytes | SHA-256 |
|---|---|---:|---|
| [2.7.3 (130)](history/runs-2026-12.md#run-49234561720) | [`a2adc3e`](history/commits-2026-12.md#revision-a2adc3ed6f45) | 24,009,323 | `37fea6dd09853f47b01d74eedbebad94413543333acfb17ee869286b2ef1d54a` |

[Phone walkthrough](PHONE-130.md) · [Widget backup rules](BACKUPS.md) · [Energy test](ENERGY-REVIEW.md)

- **Map.** Reconnect keeps Stop visible, asks the user to review the point
  before sending and leaves a recovered route paused. Reopening an interrupted
  trip keeps its separate review. A clear with no confirmation offers Retry
  clear and Details. A successful request alone cannot verify the position
  another app sees.
- **Settings.** Teleport undo lasts 5, 10, 15 or 30 seconds. It uses a prior
  accepted point in memory and asks before returning to it. Low Power Mode
  reflects the phone. Search Settings for **undo** or **battery**.
- **Routes.** Import stops from a supported Maps link, optionally set mode
  and speed per leg, and check the result before moving. Arrive by estimates a
  departure including stop waits and sets a reminder with optional preparation
  time. Starting is manual. Trip history keeps up to 100 local summaries
  without storing a route trace and follows Recent history preferences.
- **Widgets.** Include layouts explicitly on export. Select layouts and
  destinations independently on import. Repair missing tiles in place.
  Installing Home Screen copies and confirming movement remain manual.
- **Motion and performance.** Estimate bends from the spacing of the route
  points. Allow braking distance for the next update across travel modes.
  Keep the 90 mph drive cap. Only prepare the selected route. Reuse validation
  on repeated recovery checkpoints and skip unnecessary map measurements.
  Random pace changes, templates and offline indicators remain deferred.

### Validation

- The [first simulator pass](history/runs-2026-12.md#run-49226446706)
  passed 27 of 30 cases, including the widget layouts, saved-route reconnect,
  arrival planning and trip history. A timed-stop case required a retry.
  The [four-case follow-up](history/runs-2026-12.md#run-49228576700)
  passed three, including an import that required a retry. The Undo picker
  still needed a check against its updated label.
- The [final validation](history/runs-2026-12.md#run-49231993175)
  passed the three outstanding UI cases on their first attempt on the iPhone 17
  simulator with iOS 26.2. They cover the picker, a two-mode Maps import and
  the Retry clear action in Connection details. The runner verified the Share
  extension and all five installed widget configurations. All 30 distinct
  cases passed across the runs. Only those last three ran on the exact IPA
  source.
- The same revision passed 925 Swift tests, 161 resource checks, WireGuard
  local profile and loopback tests and the device compile. XcodeGen produced
  the checked-in project. The decrypted IPA matched the build log digest.
  Its app and both extensions carry 2.7.3 (130). Widget intents, the Metal
  library, road lookup and phone link symbols were checked in the package.
- Physical pairing, VPN behavior, signing, Home Screen refresh, notification
  delivery, other apps’ location readings and battery life still need a phone.
  No public release or website deployment.

## My widgets · Build 129 · 13 December 2026

| Private test IPA | Source | Bytes | SHA-256 |
|---|---|---:|---|
| [2.7.2 (129)](history/runs-2026-12.md#run-49168589727) | `3d11f7f` | 23,788,959 | `706fcda88b7fe8dd8f846aaace69b70e606e778d0f8cffc1b42e1d3705ac86a2` |

- [My widgets](WIDGETS-AND-AREAS.md) adds named medium and large layouts alongside
  the existing Home Screen and Lock Screen widgets. Layouts store ordered
  references to up to four saved destinations. A missing destination keeps
  its slot. Duplicating a layout assigns a separate ID. The app and extension
  share the drawing code and hit areas.
- [The initial nine widget checks](history/runs-2026-12.md#run-49165443875)
  passed. Screenshot review caught a missing **Review route** action in the
  large single-route layout. The fix includes checks for both sizes.
  [A separate system gallery run](history/runs-2026-12.md#run-49165998909)
  added My widget and confirmed its kind with WidgetCenter.
- [The production build](history/runs-2026-12.md#run-49167848338)
  passed 900 Swift tests and 161 resource tests. The widget cases cover 30
  pin/route sequences across 58 layout combinations, 578 position operations
  and 7,722 snapshot round trips by order and color. The packaging workflow
  passed 21 Companion tests and 107 CloudFindMy tests.
- The locally decrypted package matched the producer hash. App, Share and
  Activity versions match. The extension metadata includes all five widget
  configurations. The private test IPA still requires signing. Recheck App
  Group access, updates to multiple copies and iOS tinting on the phone.
- All 13 focused widget UI tests passed without retries on an iPhone 17
  simulator running iOS 26.2. The simulator exercised editing, swapping,
  replacing, deleting and opening pin or route previews without starting a
  session. It captured medium and large previews for 58 combinations and
  compared a fixed three-tile layout under all 13 color choices. The 7,722
  checks cover storage and order. Installation is tested separately.
- [The full iOS setup test](history/runs-2026-12.md#run-49170188511)
  used the same app and extension code as the package. The earlier test
  tapped the inert label. The corrected test in `469af37` tapped **Choose**,
  selected **Weekend**, found **Cedar Point** on the Home Screen and verified
  registration with WidgetCenter. The nine setup captures show this sequence
  on the simulator. A physical phone and its signing profile remain untested.

## Build 128 and withdrawn Build 127 · 13 December 2026

| Private package | Source | Bytes | SHA-256 |
|---|---|---:|---|
| [2.7.1 (128)](history/runs-2026-12.md#run-49155141536) | `2cdb629` | 23,500,237 | `e8695cbc4aa122b0592a6d093de8441adebf84e5c2c9d6d326a1ba4bba0121c5` |
| [2.7.0 (127), withdrawn](history/runs-2026-12.md#run-49151810819) | `6a2b5ca` | 23,494,636 | `ec0b166678df45ec15768462f06431be13ee5e009b4352ef055a529d672e246a` |

- The first [eight UI checks](history/runs-2026-12.md#run-49148814876) included a preloaded Maps inbox.
  [Testing the share card directly](history/runs-2026-12.md#run-49151257534) caught an unsupported
  iOS URL representation. We withheld Build 127 and added typed URL and text
  loading with explicit tests. [Build 128's first device compile](history/runs-2026-12.md#run-49153727705)
  succeeded. A duplicate local in the planner test blocked the simulator build.
  The correction changed only the UI test.
- [All 13 feature tests](history/runs-2026-12.md#run-49154349300) cover both link types, a simultaneous
  reminder and link, one-time scheduling, the doctor, interruption status,
  speed mode changes, stop reordering, motion previews, Lock Screen previews,
  widget handoffs and the installed extension configuration. All 13 passed
  without retries on an iPhone 17 simulator running iOS 26.2. The app build
  passed 896 Swift tests, 161 resource tests, 21 Companion tests and 107
  CloudFindMy tests. The local WireGuard interoperability checks use test peers.
- [The seven existing UI regressions](history/runs-2026-12.md#run-49149710804) passed with one
  retry while obtaining a map accessibility snapshot. The [signed rerun](history/runs-2026-12.md#run-49152065212)
  passed all seven on the first attempt after waiting for the Retry control.
  It covers the same app and widget source shipped in 128. Only the Share
  extension, version metadata and test harness changed afterward.
- Both packages matched the producer hash after local decryption. The temporary
  encrypted pickups were removed. All three targets request the shared App
  Group. Provisioning, real map apps, notification delivery, Lock Screen
  placement, physical pairing, clearing and battery behavior need an iPhone.
  No public deployment.

## Builds 125 and 126 · 13 December 2026

| Private test IPA | Source | Bytes | SHA-256 |
|---|---|---:|---|
| [2.6.7 (126)](history/runs-2026-12.md#run-49090684226) | `a0b0591` | 23,052,098 | `36e307da2d73a522e9a514b12a22075d67b9d940aa401bf61bf4fbe07dd66e06` |
| [2.6.6 (125)](history/runs-2026-12.md#run-49087184421) | `1aad77a` | 22,914,192 | `8ec133b5bbce068545bf7a4fbd2787cb9210da800f45f86ff91f0e35d5f99884` |

Both packages preserve the app and Live Activity/widget extension identities.
Both matched the build hashes after decryption. The temporary encrypted pickups
were removed after verification. No release or production website change.

- 125 adds optional recorded speed packs, a manual drive target for gaps and
  accelerated road matching. See [driving and data sources](DRIVE-ACCURACY.md).
- 126 includes these changes, improves target legibility and adds independent
  [widget colors, shortcut layouts and route actions](WIDGETS-AND-AREAS.md).
- On iOS 26.2, [four widget checks](history/runs-2026-12.md#run-49090557099)
  and [nine drive checks](history/runs-2026-12.md#run-49090559559)
  passed. The separate [Home Screen test](history/runs-2026-12.md#run-49092172381)
  confirmed installation with WidgetCenter after a test-only correction in
  `9b95e8e`. Phone signing, App Group access and real device timing remain to verify.

## Builds 123 and 124 · 12 December 2026

Both private IPAs are from `4c040d9cbd3ec7423af47c0c01fd210c69de9379`, Xcode 27.2.
After decryption both matched the original job's SHA-256. Inspection verified
the embedded bundle set, versions, application group, packet tunnel requests,
native helper symbols, icons, glass shader, bundled audio and helper resources.

| Package | Contents | Bytes | SHA-256 |
|---|---|---:|---|
| [2.6.5 (124)](history/runs-2026-12.md#run-49036183964) | App, Live Activity, Elsepin VPN | 22,826,783 | `67777100668e45a74dea3453dc99c6020f56571945e243f10f7f7f605ce2dd54` |
| [2.6.4 (123)](history/runs-2026-12.md#run-49036173545) | App and Live Activity | 22,693,583 | `70b12fc98833bcbd50f015ed87d57c56e37b240b843e38f281bca062ec536bd3` |

Build 124 requests the packet tunnel in both host and provider. Build 123
does not request it. Both require re-signing for installation. Neither
contains a personal provisioning profile.

The Mac packaging job passed 818 Swift, 155 script, 21 Companion and 107
CloudFindMy tests. [Native validation](history/runs-2026-12.md#run-49036016602)
compiled for iPhone, passed 11 Rust tests and exercised 48 encrypted 32 KiB exchanges with
wireguard-go using loopback, including restarts, UDP port changes and stale
profile rejection. The external WireGuard iPhone app was not run.

Three focused tests passed on the iPhone 17 simulator, iOS 27.2. The app
showed the correct consent prompts, kept the previous connection after three
different failures and used the selected connection for simulated Teleport
and Stop. These tests use a simulated device adapter. An [earlier test run](history/runs-2026-12.md#run-49035567375)
on `edd86c8` terminated in Settings before reaching the confirmation. All
three cases passed on the packaged revision without a test retry.

A [separate activation attempt](history/runs-2026-12.md#run-49037121809)
used the real extension and a dedicated test host on a fresh simulator.
Both binaries requested the packet tunnel in their simulator sections.
Their ad hoc signatures had empty entitlement dictionaries. The app found
the provider, then `NETunnelProviderManager.loadAllFromPreferences()` returned
`NEVPNErrorDomain (5)` before save, approval, launch or any network traffic.
An [iOS 26.2 comparison](history/runs-2026-12.md#run-49037756920)
on Xcode 26.3 returned the same error at the same point as iOS 27.2.
Both diagnostics recorded the block and completed. Neither started a VPN.

The independent Linux job exercised the production Swift packet handler
in memory with 12 TCP handshakes, 32 KiB round trips, orderly shutdowns
and rejection of an unrelated service. It did not invoke iOS.

Physical acceptance remains open. Follow [testing on your iPhone](PHONE-CONNECTIONS.md)
to check signing, pairing, uninterrupted browsing, reconnection and a confirmed
clear. No physical device, signed phone profile or pairing secret was used by CI.

## Build 122 · 12 December 2026

The [private test package](history/runs-2026-12.md#run-49031191553)
was built from `4cfedced1005bd29a5b3818eb125c7934862b174`. Both the app and
Live Activity extension report 2.6.3 (122), SDK 27.2. The downloaded IPA is
22,663,421 bytes. Its SHA-256 matched the packaging job after decryption
(`48bb52aa36750c385c04a6498f2eb591c7161bc3e002dc4195334f6b1486b802`).
The packaging workflow passed 811 Swift, 143 script, 21 Companion and 107
CloudFindMy tests and verified the ad-hoc signatures. The extracted package
passed checks for bundle identities, all 13 icon choices, bundled speech,
helper downloads, notices, native symbols and glass shader.

- The [device regression run](history/runs-2026-12.md#run-49030623293)
  at `34ef027` compiled the iPhone app and extension and passed the local
  WireGuard profile test. The three onboarding questions now move one screen
  width over 340 ms. All three simulator cases passed, including forward
  and reverse navigation, preserved selections, fixed control frames,
  confirmation of the restricted answer and the full welcome gallery.
  The simulator recording also shows the direction change on Back.
- The [Settings retake](history/runs-2026-12.md#run-49030784905)
  at `4cfedce` passed. This test-only change scrolled the rows clear of
  the floating tab bar before capturing Connection and Restore presets.
  The review gallery combines 87 original simulator screens from builds
  121 and 122 with a source revision and run recorded for each.
- The package requires signing and provisioning for the owner's iPhone.
  Simulator evidence does not establish device pairing, a live VPN connection,
  physical audio output or how other apps respond to a location clear.

## Build 121 · 12 December 2026

[Private package](history/runs-2026-12.md#run-49029493260)
`781db99b3d2e553c3ae989dfe498fc0bc752ffe5` produced 2.6.2 (121), an intermediate
candidate for the phone review. The app and Live Activity extension both link
SDK 27.2. The 22,646,340-byte decrypted IPA matched the runner hash
`c1924b32c914e5a238ccf3fbf21f003ae6aaa5752e294f9a85ef183fc023a1a9`.
Verified the updated voice resource, both bundle identities,
signatures, symbols, appearance assets and shader. The
packaging job passed 811 Swift, 143 script, 21 Companion and 107 CloudFindMy tests.

- [First simulator run](history/runs-2026-12.md#run-49026675677)
  at `26f5ff8` passed five onboarding and nine safety and tutorial cases,
  including both map modes. Four of five map cases passed after retries.
  The default confirmation worked. In the simulator-only alternate popover
  comparison, XCTest matched a map control with the same label.
- [Device build and Sand](history/runs-2026-12.md#run-49027633254)
  at `14b03fe` passed the production device build, local WireGuard profile test
  and all four UI cases for Sand and pin selection. All product source for 121
  was unchanged from this revision through packaging.
- [Phone review](history/runs-2026-12.md#run-49028273074)
  passed six cases including Favorites reorder, persistence and reset, themed
  Settings, pin editing, and stopping over cellular. An earlier simulator shut
  down during permission setup. The workflow now retries that preparation.
- The [isolated Stop recheck](history/runs-2026-12.md#run-49029345520)
  targeted the popover button, dismissed outside it, then reopened and confirmed
  the stop. It passed, bringing the total to 27 distinct passing UI cases across
  these revisions. Both map modes in the IPA use the alert with a Cancel button.

## Build 120 · 12 December 2026

The [private package workflow](history/runs-2026-12.md#run-49022234764)
built 2.6.1 (120) from `ddc4a77e4c001c1bd019d9118925d7e1e539ffd5`.
Both the app and Live Activity extension report 120 and SDK 27.2. The
decrypted IPA is 22,560,693 bytes. Its SHA-256 matches the runner result
`aa056d31d8d42c1645f630cf4a8a97dd56b65e442a332ff769bc13c5dbbed982`.
The archive, bundles, signatures, 13 icon options, helper resources, Rust
symbols, notices and glass shader were checked. The package workflow passed
808 Swift, 143 script, 21 Companion and 107 CloudFindMy tests.

The [native suite](history/runs-2026-12.md#run-49015997369)
at `9ea68d3` passed all four map cases, both tours, welcome and pairing flows,
and the pending, contradictory and confirmed location cases. Two UI cases
needed isolated runs. Changes through `d376be5` concern only the disposable
simulator and its workflow. The production app, extension, Shared and Vendor
sources are identical through packaging.

- The [WireGuard job](history/runs-2026-12.md#run-49015997369)
  passed nine Rust tests and 48 synthetic TCP exchanges using four Swift
  profiles and an independent wireguard-go client.
- The [profile export check](history/runs-2026-12.md#run-49020149649)
  passed with a simulator-only Keychain group and local signing. It reached
  Files, canceled the export, and checked that selection still required setup.
- The [isolated check-in and Settings run](history/runs-2026-12.md#run-49021091977)
  passed after the single-test selector was corrected. All 16 requested
  standard-size UI cases passed across the initial suite and those two
  focused rechecks. The gallery records the revision for each screenshot.
- Physical iPhone provisioning, WireGuard import, tunnel operation, pairing,
  a background stop and the location other apps display remain unverified.

## 4 December 2026 · Separate VPN signing experiment

Prepared the Development tunnel settings and opt-in provider proof on `codex/development-tunnel-settings`. Source `72c1d01` passed Apple Release compilation and both focused Settings/recovery UI methods. The signed-device receipt and paired developer command remain open. [Prototype and evidence](DEVELOPMENT-TUNNEL.md).

## Loaded map and fixture verification

On `d4afdcb` all three marker methods and all three split zoom workloads passed. Of 39 UI methods, three failed: tapping Pause late on the finite steady-state route, observing Arrived after a timed stop and verifying an iOS accessibility switch. The longer steady-route fixture, timed observation window and fresh Settings read keep the original numerical, dwell and appearance requirements. [Full result](history/runs-2026-12.md#run-47274934273).

The profiled static map projection and marker-local animation reduced median synchronous marker handling at 3/85/200 mph from 39.38/64.68/35.42 ms to 0.11/0.10/0.17 ms in matched synthetic trials. Source `34a1333` further limits tab-wide redraws while publishing every acknowledgement to the map and diagnostic subscribers. The original twelve-confirmation check then passed at all three speeds. Physical write timing and power use need a signed iPhone. [Previous profile](history/runs-2026-12.md#run-47276426083) · [Projection](history/runs-2026-12.md#run-47283566001) · [Passing joystick check](history/runs-2026-12.md#run-47286704677).

## Build 108 marker, joystick and map verification · 3 December 2026

| Source | Change and observed result |
| --- | --- |
| `4bffca6` | Production passed. The iOS 26.2 job passed 760 Swift, 134 Python, seven Rust and 34/37 UI methods. All twelve session-and-map methods passed. The combined zoom method ran all three workloads but exceeded its limit during teardown. Two marker methods stopped at a parent-container readiness predicate. [Native run](history/runs-2026-12.md#run-47264128853). |
| `20bcafc` | Native and simulator writers return the monotonic time at which the adapter accepted the coordinate. Route and joystick timing use that instant even when the main thread handles the callback later. The full-stick 200 mph trial moved from 168.56 to 199.72 mph with 11 accepted writes. [Before](history/runs-2026-12.md#run-47268902592) · [After](history/runs-2026-12.md#run-47271725124). |
| `4c243fe`, `af9c189` | Marker journeys tap the available native segment and assert unique selection plus its exact preview. The three zoom workloads each retain their own XCTest record and original timing limits. The marker-only branch passed all three journeys and all six native choices with diagnostics off. [Focused run](history/runs-2026-12.md#run-47273246446). |
| `7750f2f`, `d4afdcb` | Removed redundant per-write notifications and diagnostic formatting and bounded scale updates and camera animation in constrained modes. The second loaded-map diagnostic measured 2.996/84.877/198.833 mph. It failed the 12-confirmation requirement at 8/10/11 accepted coordinates. Separate runner instances and one trial per speed are insufficient for a CPU or battery improvement claim. The exact candidate has passed the production build. [Joystick diagnostic](history/runs-2026-12.md#run-47274300548) · [Full verification](history/runs-2026-12.md#run-47274934273). |

## Build 108 native checkpoint · 3 December 2026

Source `6ecbcf5be24ff4926ee924714a76041d452cd94c` incorporated projected camera follow, bounded movement interpolation and separate energy counters, timed-stop verification against the real reset, unique compact joystick accessibility, scoped route-card paging, and native-control action acknowledgements. The production app and extension passed compilation and the regenerated project matched. Native startup, large-text options, navigation, saved data, warm launch/tab metrics and selective backup passed. Marker and map-zoom checks failed. A separate iOS 26.2 diagnostic retains bounded control events and the camera measurements. Source `6376644` adds matched photo-comparison captures from existing synthetic journeys. [Full run](history/runs-2026-12.md#run-47255364137) · [Focused diagnostic](history/runs-2026-12.md#run-47260463219).

## Historical checkpoint · Build 108 phone-feedback stages · 3 December 2026

Candidate source `4e0236d2e970df4b01b99012208afb9e4d72a68c` on
`codex/build108-phone-feedback` includes explicit Stop and relaunch evidence,
Drive 1–200 mph, per-leg path provenance and timed turn jumps, fixed-coordinate
pin favorites, compact trays, measured map-width scale, and Elsepin targets and
appearance symbols. The exact-source Windows run passed 131 Python checks, app
and extension identity, generated-project appearance and both embedded helper
archives. Compatibility IDs, storage keys, widget/Live Activity identity and
notices have source-level coverage. Signed install remains separate.
[Brand and compatibility map](BRAND-MAP.md).

| Source | Evidence | Result and limits |
| --- | --- | --- |
| `7989811b35222eb8365e8de20a96237a37b47531` | [Native diagnostic 47242770806](history/runs-2026-12.md#run-47242770806) | Xcode 27.2 production app and extension passed. Actual 32,140,208-byte executable exposed all three Rust symbols. Xcode 26.3 functional job passed 757 Swift, 131 Python, seven Rust and both Rust adapter checks, and 30/32 UI methods on iPhone 17/iOS 26.2. Two named assertions failed, with zero UI skips. |
| `cf6472d` | [Native stage 47244902446](history/runs-2026-12.md#run-47244902446) | Production passed after removing the collapsed chevron row and projecting the scale against the camera. Functional stage outstanding at this checkpoint. |
| `14cffcb` / `5094d28` | [Project generation 47245773209](history/runs-2026-12.md#run-47245773209) | Generated production project on Mac for the appearance filename rename and imported its output. Production and regeneration drift check passed at the import stage. The functional job was still in progress. [Import-stage native run 47246594128](history/runs-2026-12.md#run-47246594128). |
| `1bb00b56e19a8074c7254d20ed63a6c6cdb8e684` | [Focused map recheck 47251029370](history/runs-2026-12.md#run-47251029370) | Five repaired map and tray cases, in progress at this checkpoint. This is a separate recheck branch. |

The cutoff/rotation test at `7989811` timed out at line 817 while waiting for the
0.85–0.95 mi ground span, before the rotation assertion. The fixture now sets
the intended ground span directly and rotates the settled camera. The fixed-pin
test failed at line 979 because it could not find `map.favorite`; current coverage
preserves the toolbar accessibility element and includes keyboard-visible save.
These changes address what the failing checks observed. Their native pass
remains outstanding on the exact candidate. The first diagnostic also emitted
Swift actor-isolation warnings in the map's joystick marker animator. The
current source still reads the offset inside its Sendable rendering callback.

All twelve original screenshots were reviewed. The diagnostic passed route-tray
collapse, cellular-stop fixtures, reopen-unverified, moving Pause/Resume/Stop,
reviewed turn jump, path restore, and Solid/Glass preview. It predates the paired
first/repeat camera benchmark with process CPU/RSS and the newest joystick-tray
and keyboard captures. The benchmark has no reported matched result for this
candidate. Its screenshot proxy cannot attribute tile readiness or establish
physical energy. [Map validation and capture method](BUILD-108-MAP-VALIDATION.md).

The [transport audit](BUILD108-TRANSPORT-SIGNING.md) establishes the advertised
entitlements and bundled ABI. It keeps external LocalDevVPN and adds one bounded
fresh handshake after the previous worker cleans up. Real pairing, signing,
cellular, force-quit and power acceptance remain device work. The verified
Build 107 IPA remains in place. The Build 108 encrypted pickup controls were
prepared separately with an empty binding. No Build 108 package or release is
recorded here. [Acceptance checklist](BUILD-108-CHECKLIST.md).

## Build 87 and feature-focused README - 15 November 2026

Usual speeds and same-itinerary mode recalculation implemented and packaged at
`29bec26`; 725 checks passed with one platform skip, native app/extension and IPA
inspection passed. Delivered only build 87, replacing build 86. See BUILD-HISTORY
for private-run rejection, explicit temporary-public approval, restored privacy,
GitLab authentication failure and simulator-startup blockers. The new UI case is
compiled but unverified; no screenshot or physical-spoofing success is claimed.

Public README was rewritten at `a5b4d7f` after the owner rejected promotional
branding. It uses six compact feature cells, short fixes and linked setup/history.
No cover, icon gallery or studio footer remains. No app release was published.


## Release preparation and source privacy - 15 November 2026

Owner requested private source, a rewritten public README, an updated unpublished
release draft and complete update/build history while final iPhone testing continues.
The source tree was clean at `74a05bb`; no Life360 removal/replacement code had
been applied. That work is deferred. Future Life360 access should use official
support first, with a private helper only as a fallback.

GitHub confirmed `N3moStudio/Elsepin` private after the authorized visibility
change; `N3moStudio/Elsepin-Releases` remains public. The new README uses approved
artwork/icons and separates current public 2.6.0 from the upcoming 2.6.1 feature
summary. No private phone photos, app source, pairing data or simulator test
controls are included. New docs link the feature summary, full changelog and
curated build register, with all recorded 2.6.1 builds 60–86 represented.

The old 2.6.1 draft was replaced with current notes, kept unpublished and
without assets.

Public documentation was pushed to Elsepin-Releases main as `4c03507`.
Release draft `427472461` now targets `v2.6.1`, with current notes, `draft=true`,
no publication timestamp and no assets. Public latest remains `v2.6.0`.
Validation: 22 resource tests, export drift check, six public document/link checks
(31 local links/images), all 27 build rows 60–86 and GitHub Markdown rendering
passed. Existing dirty public checkout SETUP.md was preserved using the isolated
`.build/release-docs-86` worktree. No app source, IPA or website assets changed. Build 86 is prerelease-channel test metadata; the documented
stable-channel/package check remains required before official publication.
No native code, build metadata or delivery-folder files change in this task.

### Completed native builds since the previous ledger update

| Build | Native run | Passed checks | Result |
| --- | --- | --- | --- |
| 81 | 43493662140 | 692 | Pin editor/search clarity, verified test IPA. |
| 82 | 43525893260 | 697 | Pin visibility preference and native scale, verified test IPA. |
| 83 | 43666281557 | 711 | Adaptive map/search UI, interim test IPA; spacing followed up in 84. |
| 84 | 43667658944 | 711 | Bottom spacing corrected; 13 distinct UI cases passed across focused runs. |
| 85 | 43752876339 | 718 | Pairing cancellation/import recovery and approved wording, verified test IPA. |
| 86 | 43773626417 | 724 | Continuous pin visibility and rotated scale, verified test IPA. |

Full receipts, intermediate failures and physical-device limits are in
[build history](BUILD-HISTORY.md). The new pinch/rotation case brings the distinct
simulator UI total to 14 across validation runs. No simulated result verifies the
physical device engine. No app release has been published.

## Build 80 validated and delivered - 12 November 2026

GitHub run 43376928555 succeeded at 6a1a29c: 686 checks passed (547 Swift,
104 cloud, 18 Companion, 17 resources; one Windows-only case skipped).
Native app/extension compiled with zero compiler warnings/errors. Both bundles
are 2.6.1 (80); arm64, entitlements, icons, helpers and notices verified.
Delivered Elsepin 2.6.1 build 80.ipa to the usual Desktop IPA folder, replacing
build 79. Logs/receipt: .build/artifacts/github-43376928555/.
No release published. Physical-device acceptance remains pending. Earlier
not-built/pending-native notes below are superseded by this result.


Updated through **15 November 2026** (America/Los_Angeles). Elsepin 2.6.0 (59)
is the last recorded public release. Earlier entries retain their original validation context.

See [the public build register](BUILD-HISTORY.md) for dates, outcomes and all recorded 2.5.x/2.6.0 native runs.

## Build 80 preparation - regressions (12 November 2026)

The [review record](BUILD-80-REVIEW.md) maps the planner/pin/search fixes and
bounded adjacent audit. Build number 80 is reserved, not built. User will request
the next build; no release authorized. Existing backups, demo separation,
confirmed location writes, widget confirmation and exact saved paths are retained.
See [changelog](../CHANGELOG.md#build-80---planner-and-pin-regression-fixes-unpublished-test-build).

## Build 79 - post-78 integration (12 November 2026)

Implemented the authorized library/pin/area and route changes listed in the
[changelog](../CHANGELOG.md#build-79---library-pin-and-route-refinements-unpublished-test-build).
New shared rules cover Redo history, row hit testing, emoji validation and bounded
next-route timing. Pin backup additions are optional; all existing storage IDs
and compatibility identifiers are retained. Next-route automatic consent is
explicit, one-shot and not persisted. No release or billing change authorized.
Final source `9d64110`, GitHub run `43356906705`: 665 checks passed, zero compiler
warnings/errors, both bundles/package verified, and build 79 delivered to the
usual IPA folder replacing only build 78. See [current evidence](CURRENT-WORK.md)
and [build history](BUILD-HISTORY.md) for every attempt. Phone acceptance remains
pending. Individual local-only notes below describe earlier stages of this work.

## Build 78 interaction fixes (12 November 2026)

- Show saved-pin names during active/prepared routes without moving the destination.
- Remove redundant collapse from dropped-pin and held-location trays.
- Keep route smoothing out of joystick controls; clarify stick-controlled speed.
- Make arrival an explicit menu and separate Add stop search from exact-path pauses.
- Confirm recalculation before replacing saved/drawn geometry; preserve live-edit Hold.
- GitHub run 43348423568 passed 653 checks and native compilation without compiler
  warnings/errors. Test IPA delivered; no release. Phone acceptance remains separate.

## Build 77 - saved-pin annotation crash fix (8 November 2026)

The supplied developer export contains an iOS crash report for build 76 at the
Demo Garden Walk start. Its Locus UUID matches the delivered binary exactly.
Exception type 6 / SIGTRAP (5) has Swift/SwiftUI frames above
`SavedPinMapIcon.body` and its Button label, called during MapKit annotation layout.
The log records three accepted location writes before exit. This is a recorded
runtime trap, not a Jetsam report; the last sample was 380.8 MiB footprint with
6275.2 MiB advisory headroom. It does not establish all other exits have this cause.

Removed the annotation's required EnvironmentObject lookup. MapHomeView now passes
pin size and label background explicitly. This preserves pin size, themes, labels,
selection, favorites and explicit Teleport confirmation while avoiding a missing
settings object in separately hosted/recycled annotation views. No persistence or
connection behavior changed. Original report/extraction stays in ignored
`.build/incident-76/`; exact binary symbols resolved the two app frames at offsets
2979876 and 2977904. Codemagic `6af170c877f10fa3b05d9e17` passed all 652 checks (513 Swift, 104 cloud,
18 Companion, 17 packaging; one Windows-only helper case skipped on Mac).
Source `035a8468291078e4d59b57e85fe511a19c830f78`; native app/extension built with
zero compiler warnings/errors. Verified both bundles 2.6.1 (77), arm64/SDK 27.1,
compatibility IDs/entitlements, 13 icons and bundled helpers. Delivered only
`Elsepin 2.6.1 build 77.ipa` (18,839,322 bytes) to the usual Desktop IPA folder,
replacing build 76. Code is local and on both private remotes. No release or main
merge. Phone acceptance pending: start Demo Garden Walk and zoom/select a saved pin.

## Build 76 - Dev Mode, sweep selection and map hardening (8 November 2026)

Private build 76 compiled and was delivered; 652 checks passed, with zero compiler
warnings/errors. Phone acceptance remains pending. Owner reports build 75 still exits on satellite
zoom and sometimes saving/zooming around a pin; no new incident export is present
in Downloads. Owner currently reports no noticeable heat. These are device reports,
not a confirmed crash cause or a measured energy result. No release is authorized.

- Advanced & experimental -> Testing tools has Dev Mode. Demo library and ordinary
  preferences use a separate defaults domain/file directory. Original library files
  are never replaced. Stop/finish the session and recovery before switching; pending
  saves finish first. Recreate drafts, reject stale library/import callbacks, refresh
  widget snapshots, and reset demo edits on the next activation. Pairing, connected
  accounts, security/icon settings, clear-state evidence and diagnostics stay global.
- Fixtures include eight pins, six walk/run/cycle/e-bike/drive/mixed routes, second
  and two-hour waits, folders, two areas, route history/recents and ten deleted items.
  Synthetic paths are not verified roads. Real connection, cloud helper/signing
  requirements and explicit Start/Teleport confirmation still apply.
- Recently Deleted: drag the selection-circle gutter to select/deselect a contiguous
  range, including fast/reversed gestures. Scroll normally elsewhere. Preserve
  individual taps, accessibility actions, cancellation cleanup and deletion review.
- Save a pin's full metadata with one publication/write. Delay native tap-coordinate
  projection until a tap succeeds (not the first finger of a pinch). Pause covered
  map callbacks and filter pin-editor annotations by the viewport. These remove
  concrete churn/hazards but do not establish that the reported crash is resolved.
- Opt-in diagnostics add current/peak memory footprint and advisory memory headroom;
  map snapshots are rate limited to five seconds. No new polling loop. Numeric touch
  formatting rejects nonfinite/out-of-range inputs instead of trapping.

Validation: Codemagic `6af16be955fc448af77585cd`, source `1e7b5dc`, passed 513 Swift,
104 cloud, 18 Companion and 17 packaging/resource tests. One Windows-only helper
test was skipped on Mac and excluded. The native app/extension and unsigned IPA
were verified as 2.6.1 (76), arm64, SDK 27.1. New tests cover workspace isolation,
failed seeds, fixture round-trips, drag ranges and diagnostic values. The first
native attempt's compiler complexity error and two concurrency warnings were fixed
before the successful rebuild. No release or deployment; phone crash acceptance pending.

## GitHub source sync and blocked Actions attempt - 7 November

Owner reported account reinstatement and authorized source sync plus a GitHub
build attempt. Private repository access verified; fast-forwarded the existing
test branch from `ea41165` to `bdbc5da`, with no main change. Run `42448203209`
was rejected before execution by GitHub's failed-payment/spending-limit check.
Account access works; Actions availability is still blocked. Preserved GitLab,
Codemagic, push defaults and verified build 75 delivery. No code changes, billing
changes, release, deployment or cancellation of another build. Updated stale
account-suspension guidance so future chats can use GitHub source access without
mistaking it for restored build allowance.

## Build 75 - feedback follow-up and private delivery, 7 November

Five owner screenshots show a lingering native search control after route-label
editing and corrupt import separators. The owner also reports map zoom-out exits,
a lost preview after Start without VPN, and asks for scoped smoothing and swipes.
RouteSearchField owns its field/focus within each search editor. Place labels are
explicitly route-only. SpoofSession keeps a matching prepared-route confirmation
until the first accepted write; a definite pre-write failure restores its preview,
while uncertain/previous writes still require clearing. Route smoothing is separate
from the persisted default and survives saved/recovered/recalculated trips.

Native pin recognizers no longer retain SwiftUI converter closures; recognizer
configuration stays stable during holds. MapViewportSafety rejects invalid camera
values and projected markers reject non-finite points. Settled viewport/style and
route-start events use the existing opt-in capped log. These are defensive changes:
the new crash incident is not yet available; the only local export is November 5.

Library/Favorites swipes preserve trash/confirmation and active-route guards.
Import Overview describes only selected new items and current-to-applied settings,
grouped by category. Legacy glassPanel compares with the effective current surface.
No backup schema/version or identifier changes; the prebuild encoding guard now
rejects corrupted middle-dot/NBSP sequences as well as prior punctuation patterns.

Local Python, identity/assets, diff and 20-file Swift syntax checks passed first.
Owner then requested the IPA. Private run `6aeffac04ed44a8f85aaa7c7` at `39f124f`
passed tests/native compilation but exposed one ImplicitStrongCapture warning.
An explicit weak planner capture plus captured route ID removed that warning.
Final run `6aeffd199b54af17623a586e` at `fc3887a` passed 640 checks (501 Swift,
104 cloud, 18 Companion, 17 packaging) and native app/extension compilation with
zero compiler warnings/errors. One Mac-inapplicable Windows helper skip is excluded.
Complete original logs and successful receipt remain under `.build/artifacts/`.
Both bundles verified as 2.6.1 (75), arm64, SDK 27.1; package identities, groups,
resources and helpers passed. Delivered only the 18,767,708-byte IPA to the Desktop
project folder after verification and removed only Elsepin build 74 there. Updated
private GitLab; no public release/deployment. Device zoom-crash resolution and UI
acceptance remain pending. [Current checks](TESTING.md).

## 2.6.1 (74) - planner organization and navigation - unreleased

Owner requested explicit keep/recalculate choice for network changes, fewer cards,
endpoint-based arrival/naming, full-screen stop selection and native back swipes.
Remove the redundant planning controls and notes; keep move-on-map and all active
movement safeguards. Shared editor navigation no longer hides native Back.
Full-map selection unwinds before itinerary edits; exact-path pauses remain on
the original geometry. Source/backup identifiers and optional energy policy stay.
Tests cover cross-network path choice and unchanged movement-section boundaries.
Private run `6aeebd6324e1ec23755711eb` at `b66aad4` passed 634 checks (495 Swift,
104 cloud, 18 Companion, 17 packaging) and native app/extension compilation,
zero compiler warnings/errors. Both bundles and resources passed IPA inspection.
Delivered only build 74 after verification, replacing 73 in the Desktop folder.
The earlier `8bc1200` run also passed but was not delivered; final review added
surface-respecting expand buttons, removed duplicate Cancel controls and retained
older saved-path stop limits. Both runs' complete logs remain internal. No public
publication; phone gesture/layout acceptance is pending.

## 2.6.1 (73) - editable legs, staged-route protection and compact planning - unreleased

Owner supplied six screenshots and reported per-leg editing was inaccessible,
map taps destroyed ready routes, planned routes were missing from Recents and
the tray/planner were too bulky. Direct leg controls now preserve unaffected
speeds/path sections, use deferred navigation handoff and respect active-route
hold confirmation. Previewed routes enter local opt-in history; taps reopen the
snapshot without starting movement. The explicit X owns staged-route dismissal.

Retire the tray Settings/More affordances; keep Settings tab and existing features
under compact planner groups. Remove the selected timing prose. Hybrid is renamed
Satellite + labels rather than removing a distinct map layer. Compatibility tests
retain old backup, shortcut and travel-section fields. Remove only unreachable
UI/state from this scope; retain vendor resources, notices and historical evidence.

Use the installed Axiom performance/location and Apple Design guidance. Follow
Apple's iOS 27 reduced-resource signal only for optional visual work; cache preview
geometry and avoid new direction requests for speed-only changes. No extra polling
or high-rate diagnostic capture. Private Codemagic run `6aee4fc824e1ec237556f9c4`
passed at `567e6c5`: 631 checks (492 Swift, 104 cloud, 18 Companion, 17 packaging),
native app/extension and IPA inspection, zero compiler warnings/errors. The single
Windows-only helper skip is excluded. Delivered build 73 after verification and
removed only the older Elsepin IPA from the delivery folder. Full logs and receipt
are preserved internally. No public release; phone UI/heat acceptance is pending.

## 2.6.1 (72) - connection, route handoff and diagnostic follow-up - unreleased

Build-71 device evidence and fixes are summarized in CURRENT-WORK.md and
ENERGY-REVIEW.md. No OS crash stack was supplied, so the reported Add Stop exit
remains a device-retest item after focused navigation/timeline corrections.
Fresh explicit handshakes, a shorter endpoint failure bound, accurate durable
write markers, directions deadlines, Live Activity age labels and expanded local
MetricKit/CPU/memory/screen/route diagnostics are implemented. Existing visual,
Recently Deleted, backup and manual-confirmation behavior is preserved.
Private Codemagic run `6aed7105ab17f8deb75355d1`, source `50467da`, passed
620 automated checks (481 Swift, 104 cloud, 18 Companion, 17 packaging), native
app/extension compilation and IPA verification with zero compiler warnings/errors.
The Mac's Windows-only helper skip is not counted as a pass. Delivered only build
72 to the Desktop project IPA folder, replacing build 71 after verification.
Device route/VPN behavior and heat remain unverified; App Group signing remains
necessary for saved-location widgets. Full run evidence: BUILD-HISTORY.md.
No publication or deployment.

## 2.6.1 (71) - owner feedback and bounded diagnostics - unreleased

- Owner installed with FlareStore, confirmed LocalDevVPN is the connection in use.
- Endpoint liveness checks and honest pending/failed session labels; compact Stop
  retains its in-flight lock even when the evidence deadline expires.
- Saved-pin tap selects a preview; instant pin/route stars and adjustable saved-pin
  size preserve library identities, metadata and old backup imports.
- Compact deleted-item selection bar, two-column map actions at ordinary text sizes,
  corrected UTF-8 text with a regression guard, signer capability/error diagnostics.
- Foreground-only 30-second CPU/peak memory/thermal/resource snapshots, heat marker,
  precise-fix early completion and failed audio/session-monitor cleanup.
- Private Codemagic run `6aed1ad9ab17f8deb753426c`, source `14d2050`, passed:
  615 checks, zero compiler warnings/errors, app/extension and IPA verification.
  Delivered only build 71 to the Desktop project IPA folder, replacing build 70.
  Device, FlareStore and heat acceptance remain pending. No public release or
  changes to other apps. Full run/failure evidence is in BUILD-HISTORY.md.

## 2.6.1 (70) - map layers and rendering work - private build

- Reuse the layers button for Map options: Pins, Areas, and all three map styles.
- Draw saved area outlines on the main map; remember each layer independently.
- Keep selected destinations visible, preserve tap-only pin labels and route controls.
- Cache visible pins and polygon geometry instead of rebuilding on route ticks.
- Preserve old backups through optional flags; support selective import and reset.
- Record source-level battery findings in [energy review](ENERGY-REVIEW.md).
- Source commit `19c530b` was initially blocked by GitHub suspension. The owner
  resumed private GitLab hosting in the existing folder and authorized Codemagic
  M2/Xcode 27.1. Run `6aeceff2ab17f8deb7533589` passed at `0e098f2`: 611 distinct
  tests, zero compiler warnings/errors, both app/extension and IPA inspection passed.
- Read-only Elsepin-specific builder key, private GitLab source, no CI/Pages,
  no paid billing, browser/desktop control, public release or deployment.
- Delivered only build 70 to the Desktop project IPA folder, verified before
  replacing build 69. Other apps unchanged; device and battery acceptance pending.

## 2.6.1 (69) — Pins, Favorites, map search and energy — unreleased

- Separate permanent Pins from favorite Pins/Routes, with optional starring, map
  symbols and tap-only name bubbles. Preserve folders and all pins in widgets,
  backups and deletion/restore. Historical defaults and formats remain readable.
- Recent route snapshots share history privacy controls; recent pin/route actions
  can plan or name/save, and only a pin offers Teleport preparation.
- Area search moves the drawing camera without altering corners; Home search
  removes Saved places and calls the selected map point Currently dropped pin.
- General/category search uses bounded native requests and one fallback. Active
  route search browses/saves results without redirecting travel; draft stop
  searches still rebuild a preview and now show partial results sooner.
- Cycling fallback requires explicit walking-path choice. Battery work limits
  idle wait wakeups, cancels obsolete search/directions, limits pins to the map
  viewport and slows optional camera updates during thermal pressure.
- Review preserved actual wait duration, interruption wakeups, movement cadence,
  Stop, privacy, compatibility, themes, icons and recovery timing.
- Add a manual personal Codemagic M2/Xcode 27.1 build alternative after GitHub's
  account quota blocked the native runner. Preserve every test and original log;
  verify stderr/failure-status capture with an intentional exit-23 check.
- Fix the library-only backup fixture without weakening production validation,
  make its unrelated incident-test teardown Sendable-safe, and convert the
  MapKit fallback error code to the Int required by NSError.
- Codemagic run `6aec1824004ce28f20ee09d4` at `8b155ec` passed the native app and
  extension build with zero compiler warnings/errors. All 609 distinct tests
  passed across the Mac and the Windows-specific helper check. Verified build 69
  is in Downloads; full evidence is in BUILD-HISTORY. No release or deployment.

## 2.6.1 (68) — compact route card and automatic trip recovery — private test build

- Collapse/expand the active-route card while retaining progress, remaining distance,
  Pause/Resume, Stop and actionable warnings. New routes open expanded.
- Restore an interrupted route and its saved position on launch. A remembered running
  trip saved within 24 hours gets one reconnect attempt in an unlocked foreground,
  once Wi-Fi and pairing are available. LocalDevVPN must work. Travel resumes only
  after the saved point is accepted; downtime is not added to distance or stop waits.
- Paused trips, legacy checkpoints without recorded intent, older checkpoints and
  failed reconnects require manual Resume/Retry. Stop/End route, discard and disabling
  recovery revoke automatic intent. No background polling/reconnect loop was added.
- On a delivered UIKit termination callback, preserve the checkpoint, cancel process
  workers, close the engine command gate and attempt a clear on the existing serial
  connection. Normal backgrounding remains unchanged. iOS can terminate without
  this callback; clearing/activity removal cannot be guaranteed after force-kill.
- Show saved/reconnecting state without claiming active spoofing. Preserve genuine
  errors and explicit clearing when the device state remains unknown. A successful
  clear alone, or proof no location was sent, clears the legacy unfinished marker.
- Preserve compatibility IDs, backup formats, themes and bundled helper exports.
  Build 67 is retained. No public release, deployment or public asset changes.
- Native run 41526208045, attempt 3, passed all 600 tests (461 Swift, 104 cloud,
  19 Companion, 16 packaging/icon), app/extension compilation and IPA verification,
  with zero compiler warnings/errors. The private build 68 IPA is hash-verified in
  Downloads. Earlier runner-allocation failures remain recorded in CURRENT-WORK.
  Physical-phone acceptance remains pending; the release stays unpublished.

## 2.6.1 (67) — native request progress — unpublished

- Add native 20-point Thinking Orbs beside existing place search, route-stop search
  and explicit cloud Test connection labels. Indicators follow existing requests;
  cancellation, errors, results and manual movement controls are unchanged.
- Keep progress static for Reduce Motion, Low Power Mode, inactive scenes and
  disappeared views. Labels remain readable and announced once by VoiceOver;
  existing typography, themes and accessibility text sizing are retained.
- Pin the reviewed MIT-licensed ThinkingOrbsKit revision to the app target only;
  retain its notice. No web bridge, AI service, new permissions or polling.
- Include the separately reviewed removal of 264 unused production Swift lines.
  Existing tests were retained; four motion-policy regression tests were added.
- Native run 41518500417 passed 586 tests, app/extension compilation and IPA
  validation with zero compiler warnings/errors. Build 67 is verified in Downloads.
  No public release or website deployment.

## Local dead-code cleanup — 2 November 2026

Base `60f084e`; no commit or upload. [Review and rollback](CLEANUP-AND-ORBS-REVIEW.md)
records reference evidence, 264 production Swift lines removed (zero test changes),
443+16 passing checks, native-build limitation and unchanged build 66 checksum.
No runtime feature or deployment change; optional tool/dependency approvals remain pending.

## 2.6.1 (66) — incident diagnostics and experimental audit — 1 November 2026

- Added bounded incident export around explicit problem markers; the full JSONL export,
  opt-in capture and 48-hour retention remain unchanged. Route attempts link preview,
  manual jump, Undo, retry and actual write outcomes without changing movement gates.
- Fixed shared Nearby/spoof-check polling and Nearby-only authentication readiness.
  Corrected helper export runtime pin and standalone setup guides.
- Anonymous public IPA access and both embedded helper packages verified. Public
  docs/assets intentionally untouched; People remains unavailable.
- 443 Swift, 104 cloud, 19 companion and 16 packaging/icon tests passed locally;
  freshly extracted helper ZIPs independently pass. Native run `41396515177`
  passed all 582 tests, app/extension compilation and packaging with zero compiler
  warnings/errors. Source `7bdf1a5f8051ccc94d38420fb45ee3d24236c6d9`.
- Downloads IPA: 18,444,793 bytes; SHA-256
  `aadde4ce1d7277d4ca182a8d2c8bbd2fb6b03dac63528f19ae08ec7c7d1ebc22`.
  Original logs/receipt retained in `.build/artifacts/41396515177/`; earlier IPAs retained.
  Delivered offline 216-step checklist, expected import values, six fixtures and both helpers.
- Ordered owner walkthrough and experimental audit are linked in CURRENT-WORK.
  No public release or deployment. Physical-phone/provider acceptance still required.

## 2.6.1 (65) — native warning cleanup — 31 October 2026

- Replace deprecated certificate access in the Windows companion and self-hosted
  cloud helper delegates with `SecTrustCopyCertificateChain(...).first`. Retain
  leaf SHA-256 pinning, host checks, rejected redirects and managed-HTTPS system
  trust handling. No broader trust exception or credential change.
- Mark the MainActor-created location manager's legacy delegate conformance with
  checked `@preconcurrency`. Core Location delivers on its creation run loop;
  preserve synchronous fresh-fix handling, cancellation and foreground-only checks.
- Increment both target build numbers to 65 so native validation is distinguishable
  from the user's ongoing build 64 route-crash test. UI and route code are unchanged.
- Native run 41213887689 passed 565 tests and app/extension compilation with
  zero compiler warnings/errors. The private IPA artifact passed integrity,
  identity, icon/resource and hash checks. Build 64 in Downloads is unchanged;
  no new Downloads/Drive delivery or release publication. Device checks remain pending.

## 2.6.1 (64) — route interaction and stop discovery — 30 October 2026

- Replace route-marker touch callbacks' SwiftUI map conversions with native
  MapKit projection. Keep a weak map reference for marker drags; discard stale
  marker state on disconnection/retry, backgrounding or route replacement.
  Hold/drag remains preview-only; Teleport is still an explicit confirmation.
- User-confirmed in build 63: keyboard Search works; route holding still exits
  the app. A supplied optional developer log records successful location writes,
  then `route_marker_hold_began`, followed by a new process. No jump was recorded.
  This identifies the interaction boundary, not the exact iOS exception or a
  verified fix. The supplied log does not include a retry attempt.
- Add draft-stop search with Along route/Everywhere scopes, route/result map,
  Coffee/Food/Groceries/Parks shortcuts, saved/recent places, addresses and
  distance from the path. Filter and deduplicate actual coordinates; order
  along-route matches and insert the chosen stop into the existing itinerary.
  Rebuild the preview without starting movement. Live-path pause stops retain
  their existing behavior; use Hold location and edit for a new destination detour.
- Bound explicit MapKit searches to four cancellable requests; reject stale
  results and disclose incomplete/long-route sampling. Distance from the path
  is not a claimed detour time. No Google dependency, key or background polling.
- Indent expanded Advanced/More options and give advanced child rows a subtle
  theme-colored rail. Keep native controls, accessibility and all existing options.
- Five portable corridor tests cover bent routes, invalid coordinates, bounded
  regions, long routes, date-line geometry, stop insertion and deduplication.
  Native validation passed: 565 tests, app/extension compilation and verified
  Downloads delivery in run 41176847512. Three existing warnings remain;
  phone acceptance is pending. Release remains unpublished.

## Route/search follow-up: 2.6.1 (63) — 30 October 2026

[Run 41174566247](history/references.md#run-41174566247) passed at
source `f1ed08d91efbf7bfaf506d88b8fcc5bf358b4dd3`: 431 Swift tests, 14 packaging/icon tests,
19 Companion tests and 96 cloud-helper tests (560 total), native app/extension
compilation, signing and package checks. Both bundles are 2.6.1 (63), SDK 27.1.
Thirteen icons, compatibility identities, resources, ZIP integrity and GitHub's
SHA-256 were checked. Three existing certificate/delegate warnings remain;
no new warnings. The two earlier native attempts failed on Swift expression
complexity and produced no IPA; their complete logs are preserved.

Downloads: `C:/Users/naith/Downloads/Elsepin 2.6.1 build 63.ipa`
(18,306,911 bytes), SHA-256 `a544b5f7060d5c23b3099861dd880cc25af8a9537a9cff59228fe3c43b96dae5`.
Complete logs and receipt: `.build/artifacts/41174566247/`.
The actual phone crashes, Live Activity layout and Life360 MPH still require
device/provider retesting. Release remains an unpublished draft with zero assets.
The earlier Drive copy is unchanged.


Owners: RoutePlaceSearchSheet (general results/selection and request lifecycle),
MapHomeView (native hold coordinates, matching index, interruption),
RouteTiming + RouteBuilder + SpoofSession (cached moving-time estimates),
RoutePlannerSheet (simulated versus Apple time), LocusLiveActivity (bounded rows).
Compatibility: no data format, engine protocol, bundle/group/default key or
pairing-code lifecycle change. General search never sends a movement command.
Timing tests cover units, playback comparison, waits/seeks, sections, long
straight paths and cache invalidation. No crash report is available; phone
termination and layout acceptance remain unverified. See CURRENT-WORK for status.
Follow-up: `Shared/TripFeatures.swift` and `PrecisionControlsTests.swift` add
confirmation-aware update pacing, retain suspension/jump resets and test short
latency, slow-to-fast response transitions and reset behavior. No remote speed
field is injected or Life360 reading guaranteed. Native attempt 41173992580
failed after 557 passing tests on map-view type-check complexity; its raw logs
are retained and the closure was extracted before retry.

## Private UI IPA: 2.6.1 (62) — 30 October 2026

User authorized a private native build and Downloads delivery, excluding release
publication. Run `41126221099` passed at `a213d8b37a87759b0db719a9caa2ba571427330e`:
551 tests, native app/extension compilation, signature checks and packaging.
Artifact `13010842478` was downloaded and independently checked for integrity,
both bundle versions/identities, SDK metadata, resources and thirteen icons.
Downloads: `Elsepin 2.6.1 build 62.ipa`; SHA-256
`4d3ccac5a529b957a3ab2eb945747e2eae65d31b9c3837e6a7b8840d6f491d05`.
Three pre-existing certificate/delegate warnings remain; no new UI warnings.
Release 2.6.1 remains a draft with no assets. Device checks are in TESTING.md;
complete original logs and receipt are in `.build/artifacts/41126221099/`.

## Video-inspired UI polish — local, unbuilt — 30 October 2026

Reviewed all three supplied videos through sampled visuals and local transcripts.
Installed Damir Sokolovsky's `unslop` alongside existing skills, keeping its
original guidance/credit and the project's native constraints. [UI-POLISH](UI-POLISH.md)
records provenance, before/after decisions, exclusions and device acceptance.
Changed only pairing-sheet presentation and draft route-mode layout; engines,
Dynamic Island ownership, stored values, imports and manual confirmation remain.
57 focused tests and both Swift syntax checks passed. Responsive mockup checks
passed at 320/390/736px; native layout/compilation remain unverified for this pass.
No push, IPA, release, deployment or API-key use. Delivered build 61 is unchanged.
Preview feedback: retain Connected steps, remove the Pairing help section entirely.

## 2.6.0 (59) — Elsepin development — 26 October 2026

- Rebrand the regular app, setup/pairing prompts, notifications, Live Activities, helper downloads and backup filenames to Elsepin. Use Prism Jumpgate as the primary icon; retain all thirteen icon options and nine themes.
- Give Ion its dark olive canvas, solid panels and citron actions. Apply theme defaults for color mode, surfaces, font design and relative text size, with independent persistent overrides and a reset-to-theme control. Keep accessibility text sizes and Reduce Transparency respected.
- Replace translucent app-owned navigation/control surfaces when Solid is selected; keep one map and session alive during appearance changes. System-owned menus retain system behavior.
- Refresh Settings with an appearance card and clearer groups. Add Software updates and a manual stable-release check with progress, empty/error feedback, cancellation guards and server-requested cooldowns. Automatic checks remain foreground-only and once daily.
- Back up/review/import the new appearance settings individually, preserving older library files. Preserve existing bundle IDs, defaults, keychain services and widget links to protect upgrades.
- Add a responsive static website with nine interactive theme previews, thirteen icon choices, setup/privacy pages and no tracking or keep-alive requirement. Build assets from an explicit allowlist and reject stale unexpected output.
- Establish private Elsepin development and a public Elsepin-Releases download/help endpoint. Preserve inherited notices and accurately scope restrictions to identified new original files. Catalog dependencies and compatibility traps in the Product Atlas.
- Branding follow-up: remove the old product name from the incomplete-backup message and exported diagnostic-log description. Keep old backup formats, storage keys and notification IDs compatible. The public update endpoint returns no official release until one is published. Follow-up validation: 32 backup-import and diagnostic-log tests passed on WSL; no native rebuild or IPA. The first test invocation had a shell-quoting error; rerunning the existing compiled tests with direct argument passing passed.
- Validation: [private Mac run 40442493014](history/references.md#run-40442493014) passed 533 automated tests (404 shared Swift, 14 packaging/icon, 19 Windows-helper, 96 cloud-helper) and native app/extension compilation at b5f5b24. Website phone-frame checks at 320/375/430/768 pixels showed no horizontal overflow; all preview images loaded. The static website is live at https://elsepin.onrender.com. Device appearance, provider, battery and accessibility acceptance remain pending. No new IPA or GitHub release.


The release log and source map for this fork. Update this ledger and
[CHANGELOG.md](../CHANGELOG.md) for every version/build; record failed or repaired
build attempts under the same entry without presenting an earlier success as a
later build's result. Dates use America/Los_Angeles. Commit descriptions should
name the behavior changed and the affected area.

### Documentation, workflow and build-record follow-up — 26 October 2026

- Refine the public README to a visual route banner, short feature list and prominent website/release links. Remove the development notice and long explanations; preserve the full changelog, build records and guides. No release is created by this presentation change.

- Refresh the public README with the app introduction, Prism Jumpgate artwork, feature groups, all nine themes/thirteen icons, setup, honest release status, optional-provider limits and support links.
- Preserve the entire earlier changelog and publish a synchronized public copy plus a build register. Record the two failed Elsepin attempts and their fixes, rather than reporting only the successful run.
- Run `40441280998` (`a863660`) failed during appearance initialization; `ea91bd2` fixes initialization ordering. Run `40441622492` then failed the icon-resource check because XcodeGen uses grouped paths; `b5f5b24` fixes that validation. Run `40442493014` passed 533 tests and native app/extension compilation. No IPA was packaged by any of these three runs.
- Simplify the manual workflow to **Build Elsepin IPA**: remove the packaging checkbox and validation-only artifact; keep automatic tests, identity/resource checks and one downloadable IPA for future runs. Update the maintainer build guide.
- Retain private application development and public downloads/help. This documentation/workflow update creates no IPA, tag or release and does not change app behavior. Previous successful native validation applies to its recorded source, not to an unrun future workflow.


## 2.5.8 / build 58 — official promotion (26 October 2026)

The maintainer tested the candidate and reported, "New app works beautifully! Make a full release as well!" This approves official publication of the exact existing build-58 IPA. It is general iPhone acceptance, not a claim that every provider, background, accessibility or battery scenario was tested.

- Reuse the inspected IPA from [Mac run 40414605689](history/references.md#run-40414605689); no rebuild or executable/helper source change. Tested implementation commit: `4136e32e28f04858be41560bb1c7117de7f73732`.
- 526 passing tests (397 Swift, 14 packaging/icon, 19 Windows helper, 96 cloud helper), Xcode 27.1, both targets 2.5.8 (58), stable channel. Full artifact checks are recorded in the candidate entry below.
- Release asset: `Shift.2.5.8.ipa`, 18,140,782 bytes, SHA-256 `62e73269cccfcaf0da9bfa855768038f75145ae9b060ff9860ee58a916e62a08`. The existing draft asset digest and the Downloads copy were reverified before promotion.
- Publish [v2.5.8](releases/2.5.8.md) as official Latest, with complete notes. Bring the tested changes into main; the release tag includes documentation-only promotion updates.
- Update README, changelog, release notes and build/update guidance. No hosted service deployment, new plan restriction or Veypax change. Find My People remains unavailable; cloud/Nearby integrations remain experimental.

## 2.5.8 / build 58 — release candidate (26 October 2026)

Requested: build a new IPA for device testing and prepare the release draft while it builds. Upload the complete implementation to `codex/shift-2.5.8-rc`; leave main and the published release unchanged until acceptance. Both targets use build 58. The binary uses stable update-channel metadata as a candidate for the eventual official release; this does not publish it or mark device testing complete.

Included: the appearance expansion below and all full-Shift 2.5.8 development changes. Release notes are drafted in `docs/releases/2.5.8.md`, with an iPhone checklist in `docs/releases/2.5.8-TESTING.md`. Find My People remains unavailable and cloud/Nearby providers remain experimental.

Validation — PASS:

- [Mac run 40414605689](history/references.md#run-40414605689), attempt 1, source `4136e32e28f04858be41560bb1c7117de7f73732`; the uploaded source tree exactly matched the prepared local index before dispatch.
- 26 October 2026, 3:43–3:47 PM America/Los_Angeles; workflow 4m 9s, job 4m 3s. Xcode 27.1 (27A9275), iPhoneOS 27.1 SDK, arm64 app and widget/Live Activity extension, minimum iOS 18.
- All 526 tests passed: 397 Swift, 14 packaging/icon, 19 Windows-helper and 96 cloud-helper tests. Native compilation, strict signature/package verification and upload succeeded. No failed attempt or repair build.
- Artifact `12693729747`, 18,140,782 bytes; saved as `Shift 2.5.8 (58) - Test.ipa` in Downloads, preserving the older build-57 IPA.
- SHA-256 matches GitHub: `62e73269cccfcaf0da9bfa855768038f75145ae9b060ff9860ee58a916e62a08`.
- Independently verified ZIP integrity, both targets 2.5.8 (58), stable channel, existing bundle IDs/URL scheme/app group, Live Activities, all 13 icon declarations, SDK metadata, license notices and byte-for-byte matching helper archives.
- Existing certificate-API deprecation and Swift 6 delegate-isolation warnings remain, along with the checkout action's Node runtime migration warning. These are not new appearance-build failures. Physical iPhone/provider, automatic Home Screen treatments, gesture/accessibility and measured battery acceptance remain pending.
- Release notes are saved as an unpublished GitHub draft. Only documentation changes follow the tested source; publication and any main merge wait for device acceptance.

Publication is conditional on the maintainer's device test. No GitHub release is published and no cloud helper is deployed by this preparation.

## Appearance expansion — 26 October 2026 — local, unreleased

The maintainer approved adding all six proposed themes and four icon studies as options. Baseline: `main` at `c0e785cd3961fe5ae697e094a69b4a514451c06b`. The app stays Shift; no rebrand/name choice, plan restriction or unrelated feature proposal is implemented.

- Themes: Ion, Ember, Abyss, Bloom, Blueprint and Titanium, alongside Glacier, Afterhours and Porcelain. Each has a light and dark palette. The previous style remains selected; appearance keys and defaults are unchanged.
- Icons: A1 Ion Jumpgate, A2 Titanium Jumpgate, A3 Prism Jumpgate and B1 Ember Switchpath. Four additions plus the nine original choices; Glacier remains the primary icon. The new grid sits above the original groups and supports wrapping labels/Dynamic Type. A pending icon change disables competing taps and retains the existing lifecycle guard.
- Shared colors and simplified marks cover app, widgets and Live Activities. No new timer, polling, animated icon finish or background service. Notifications retain the Shift name. Manual Start/Teleport confirmation is unchanged.
- Catalog: `Shared/ShiftAppearance.swift`, `Shared/ShiftBrandViews.swift`, `Shared/Personalization.swift`, `Locus/Features/Settings/AppearanceSettingsView.swift`, icon catalogs/previews, `project.yml` and `Locus.xcodeproj/project.pbxproj`. Original approved art, prompts and digests live under `Brand/AppearanceIcons/`; deterministic exports use `scripts/prepare_approved_icons.py`.
- Production route: complete approved RGB artwork resized to 1024px opaque sRGB catalogs and 256px Settings thumbnails. No Icon Composer reconstruction or material redesign. iOS automatically treats dark/tinted appearances for the additions, following [Apple's asset-catalog workflow](https://developer.apple.com/documentation/xcode/configuring-your-app-icon). Original explicit variants remain intact.
- Validation: Swift 6.4 on local WSL/Linux, **397 logic tests passed**; **14 packaging/appearance tests passed** on Windows. Coverage includes all theme/icon combinations through widget serialization, unchanged old names/defaults, no nonexistent new finish combinations and 4.5:1 contrast for the tested foreground/background pairs in all 18 palettes. All four 1024px PNGs passed static size/profile/opacity preflight; all 13 choices and 31 supplied icon images passed resource checks.
- Limits: syntax/source/package evidence is not native iOS compilation or physical-device validation. Home Screen automatic treatments, icon switching, VoiceOver, large-text layout and device battery behavior need acceptance on iOS. No current build/IPA or release is claimed.

Distribution: local working changes only. Version remains 2.5.8 (57), channel prerelease. No commit, push, tag, GitHub release or deployment. Published v2.5.7 and Veypax are unchanged.

## Main consolidation — 26 October 2026 — no release

The maintainer requested bringing the latest full Shift development into `main` and deleting the two old branches. Baseline: `codex/shift-2.5.8-test` at `57e007863344ec11b3173d0f84d1e3b7a608ad6f`; existing main/tag v2.5.7 at `d4126c78ca81b693ebed1b13a53c18c08853c8ac`. The merge preview had no conflicts and its source tree matched the full test branch.

Included: all application/helper improvements in build 57, plus durable `main` guide links and current source/build documentation. The helper archive is regenerated from its explicit source manifest. Branding changes, commercial-edition restrictions and unfinished People research are excluded. Find My People remains unavailable.

Before cleanup, the 65 unfinished local files were archived with per-file SHA-256 verification and a full Git-history recovery bundle. The original experimental working folder and private state are preserved locally. Branch deletion removes obsolete branch labels; it does not publish the archived research.

Validation: [Mac run 40398031406](history/references.md#run-40398031406) passed on 26 October 2026 for source `6e0244add7e987242ee144e40ce508fa26f7f225`, using Xcode 27.1. All 524 tests passed (395 Swift, 14 packaging/icon, 19 Windows-helper and 96 cloud-helper tests); identity, appearance and source-only archive checks passed, and the iOS app/extension compiled successfully. IPA packaging and upload were disabled. Only this validation record and its changelog entry changed afterward. Existing certificate-API deprecation and Swift 6 delegate-isolation warnings remain; the workflow also reports the checkout action Node runtime migration warning. Physical iPhone/provider, gesture/accessibility and battery acceptance still require device checks.

Distribution: no new release, tag, downloadable IPA or Render deployment. Source remains 2.5.8 (57) with the prerelease channel. Official Latest remains v2.5.7. Future development uses `main`; a release requires a separate explicit decision.

## 2.5.8 / build 57 — requested test IPA (25 October 2026)

The maintainer explicitly authorized uploading the app/helper changes to
`codex/shift-2.5.8-test` and building an IPA. Source baseline: `7e3a720`.
Main and official v2.5.7 stay unchanged. No new release/tag or Render deployment.
People research and unrelated prototypes remain local and are excluded.

Included: the cloud/Nearby work and motion fixes cataloged below; the reset and
Recently Deleted improvements already on the development branch; version/channel
metadata; a matching helper archive; and setup links pointing to this test branch.
The build script now rejects concurrent xcodebuild work instead of interrupting it.

Preflight evidence: 395 Swift logic tests, 96 cloud tests on Windows and Linux,
14 packaging/appearance tests, 19 Windows-helper tests, and the documented
browser layout checks. The uploaded source tree matched the prepared index
exactly before the build.

### Native build and downloaded artifact — PASS

- Source commit: `470aa3163c3e8a4eb91badb9659e725fd2fe64fe`.
- Source tree: `49005e796691a9e47bb6d62e355e0fe1f2a2378c`.
- [Mac run 40259930059](history/references.md#run-40259930059),
  attempt 1: success, 25 October 2026, 7:36–7:42 PM America/Los_Angeles.
  Workflow duration 5m 42s; build job 5m 36s. Xcode 27.1, iPhoneOS 27.1 SDK,
  arm64 app and widget/Live Activity extension, minimum iOS 18.
- 524 passing tests: 395 Swift, 14 packaging/appearance, 19 Windows helper and
  96 cloud helper. Native compilation, signature/package validation and upload
  succeeded. No repair/rebuild was required.
- Artifact `12623778973`: `Shift 2.5.8.ipa`, 9,394,622 bytes. Downloaded to the
  maintainer's Downloads folder; ZIP integrity and the GitHub digest both match.
- SHA-256: `6ff4810cdab58e37e92aa3e848e34c834206ef825ebe2461abc20eb37c2afb5c`.
- Independently verified app/extension 2.5.8 (57), prerelease channel, unchanged
  bundle identities, Live Activities, 9 icon choices, SDK metadata, license
  notices and byte-for-byte matching Windows/cloud helper archives.
- Saved a short setup/test checklist and the matching cloud helper beside the
  IPA. Full reusable instructions are in [CLOUD-GUIDE.md](CLOUD-GUIDE.md).
- Existing non-blocking warnings remain: legacy certificate access in the two
  check clients, Swift 6 isolation diagnostics for LocationVerificationController
  while the project uses Swift 5 mode, and checkout@v4's Node runtime deprecation.
  This build is successful, not warning-free.
- Main and v2.5.7 still point to `d4126c78ca81b693ebed1b13a53c18c08853c8ac`.
  This documentation-only result entry follows the tested commit; no executable
  source or bundled guide is changed by the follow-up. No release or deployment.

Live Apple/Life360 sign-in, actual iPhone Web Push and touch/accessibility behavior
remain device acceptance checks even after a successful native build.

## Local development — cloud setup and Nearby alerts — 25 October 2026

**Status:** implemented locally for testing; version remains 2.5.7 (56). No native
IPA, commit, push, deployment or release. Earlier People research and motion work
remain intact. Provider/notification acceptance is not established by fixtures.

| Owner | Change |
| --- | --- |
| `Locus/Features/Settings/RemoteFindMyView.swift`, `FindMyChecksView.swift` | Remove long/collapsible cloud tutorials and uptime instructions; keep actionable status, switches, connection controls and one GitHub setup guide under Advanced. Nearby opens the helper website. Native list/navigation/button behavior stays intact. |
| `Locus/Support/RemoteFindMyController.swift` | Decode optional `nearby` support on explicit Test connection; reset on pair/unpair. Older helpers hide the new entry rather than opening a nonexistent path. No timer or native push changes. |
| `CloudFindMy/render_server.py`, `web_ui.py`, `static/style.css` | Compact reusable connection screens and separate Nearby dashboard/editor; keep existing auth/phone API. Add scoped same-origin script/worker policy and CSRF checks for notification actions. Responsive layouts, scalable fonts, visible keyboard focus, dark mode and Reduce Motion. |
| `CloudFindMy/nearby.py` | Bounded provider-independent place rules; valid coordinates/radius/duration, spherical distance, accuracy margin, two distinct observations after a baseline, stale/out-of-order/gap handling, once/fixed/escalating reminders, manual acknowledgement/pause/resume/delete. Authenticated encrypted atomic storage; restored rules always pause. |
| `CloudFindMy/nearby_web.py`, `web_life360.py` | Authorized source selection and independent minute-based cloud polling; Circle members do not replace the own-profile checker. Reject unlisted/mismatched/revoked member reports. Serialize provider access and discard late results after account changes or pause. No provider calls from health/page views. |
| `CloudFindMy/web_push.py`, `static/nearby.js`, `static/sw.js`, requirements | Opt-in Home Screen Web Push, test/unsubscribe, maximum five receivers, encrypted per-helper VAPID material, fixed delivery-service allowlist, no redirects, bounded requests/TTL, expired subscription cleanup, no service-worker caching of account pages. Dependency `pywebpush==2.5.0`; no native app dependency or entitlement changes. |
| `docs/CLOUD-GUIDE.md`, `CloudFindMy/RENDER-SETUP.txt` | Generic full setup, privacy, free-hosting limits, real test checklist and scope. New GitHub link remains unpublished until authorized publication. Guide is also in the source helper archive. |
| `scripts/package_helpers.py`, source helper zip | Explicit allowlist extended for the new source, assets, guide and tests. No private state, research connector or account credentials included. |

### Motion application

| Before | After | What this changes |
| --- | --- | --- |
| Long cloud help sections inside settings | Native settings rows plus an Advanced guide link | The app's setup page is shorter without a new navigation pattern. |
| Helper connection page mixes setup paragraphs and controls | Short cards and an external guide; separate place editor | Users see the next action without scrolling through a tutorial. |
| No shared web press treatment | Immediate `:active` feedback; 180 ms ease-out release limited to opacity/scale; Reduce Motion removes scale/transition | Buttons respond immediately and clear automatically when a press ends or is canceled. |

The supplied iOS Fluid Interactive Motion PDF was rechecked via its extracted
text and accessibility-page rendering. Native SwiftUI navigation and controls
retain their built-in interruption behavior. No custom gestures or per-frame
work were added. Battery/frame-rate improvements are not measured.

### Verification

- PASS: 96 cloud tests on Windows Python 3.12 and Linux/WSL ARM64, including 34
  new tests for rules, encrypted restart state, identities/sharing, CSRF/auth,
  push encryption/redirect handling, independent polling and cancellation.
- PASS: browser render/interaction checks at 320, 390, 768 and 1280 px; light/dark,
  Reduce Motion, 200% root text, no horizontal overflow or browser errors, empty
  state, unsupported push environment and separate editor. Headless Edge is not
  iPhone Safari/VoiceOver validation. Fictional preview data only.
- PASS: Swift syntax parse of the three changed Swift files. This is not native
  SDK compilation or type checking.
- PASS: existing 14 packaging/appearance tests, app identities and icon checks.
- PASS: helper archives verified against explicit source manifests (13 Windows,
  26 cloud entries, including the guide). No research/private files included.
- NOT RUN: live Apple/Life360 account acceptance; signed-iPhone Web Push receipt,
  background/Focus behavior; native iOS build; VoiceOver/device motion or battery
  profiling; public deployment, new IPA or release.

Local evidence: `.build/nearby-review/` (test logs, browser script and fictional
screenshots; ignored). Source-only payload can be reviewed without credentials.

### Scope and operational limits

The first implementation handles **fixed circular places** and enter/leave.
Moving real-me anchors, imported polygons, dwell rules and Find My People are not
included. The nearby website is the management/acknowledgement surface, with a
small entry in Shift. Direct native IPA push remains separate from Web Push.
One-hour monitoring is the default; Until I pause is an explicit choice.

Free Render can sleep, restart and erase local storage; no 24/7 or persistence
guarantee is claimed. If encrypted storage survives, rules/acknowledgements are
restored paused. Provider passwords stay memory-only. Acknowledgement prevents
new sends but cannot retract a push already accepted by the delivery service.

## Distribution policy

- Development work stays on `codex/shift-2.5.0` until explicitly promoted.
- Collect small fixes on the development branch; do not automatically build or
  publish a prerelease for each small fix. Use appropriate source checks, then
  make a distributable IPA when the user requests a release/device test or approves
  a batch for testing.
- Test releases are prereleases and must not replace the stable Latest release.
- On 24 October 2026 the maintainer explicitly approved promoting 2.5.4 to
  official. Build 53 embeds the stable channel; publish numeric tag `v2.5.4`
  as Latest and promote its source to `main` after validation.
- A new release includes version/build, exact changes, tested commit, workflow,
  validation, remaining device checks, installation notes and IPA checksum.
- Repository check on 23 October 2026: only the maintainer's **v2.4.4** release
  existed. Builds 48 and 49 were Actions artifacts, not published releases.

## Unreleased — tray and joystick interruption fixes (25 October 2026)

Continue the authorized local motion work on `codex/shift-2.5.0`, based on
`c42cd30` plus the earlier uncommitted button pilot. Keep 2.5.7 (56), existing
manual movement confirmation, session engine, navigation, identities and signing.
No Find My experiment or cloud configuration was changed in this follow-up.

| Files | Exact change |
| --- | --- |
| `Shared/ControlInteraction.swift`, `Tests/ControlInteractionTests.swift` | Small Foundation-only touch lifecycle, tray direction/release rules, finite joystick vector normalization and nudge ownership; 16 behavior tests |
| `Locus/Features/Map/RootView.swift` | GestureState cancellation rollback; lock handle axis; settle toward projected nearest anchor instead of picking direction from the older translation; gate interrupted touch updates; native 44-point expand/collapse button; cancel on visibility, size, scene and Reduce Motion changes; explicitly enable only the visible joystick |
| `Locus/Features/Joystick/JoystickPad.swift` | Stop movement before visual return on end/cancel; reject held input after interruption; direct unanimated finger tracking; damping fraction 1 return; live Reduce Motion, visibility and geometry cleanup; invalidate superseded accessibility nudges; inactive/hidden pad cleanup does not zero another pad's movement |
| `Locus.xcodeproj/project.pbxproj` | Register the shared rules in app/extension, matching `project.yml`'s existing Shared source inclusion; no settings/dependency changes |
| Motion audit, app map, changelog and this ledger | Exact behavior, local evidence, native acceptance gaps and rollback scope |

PASS: baseline 379 and updated **395 XCTest tests**, zero failures, using Swift
6.4 in local Ubuntu 24.04/WSL (ARM64). Logs:
`.build/motion-review/baseline-swift-tests.log` and
`.build/motion-review/control-swift-tests.log`; scratch build outside the checkout
at `/tmp/shift-control-qa`. This local toolchain was discovered during the
follow-up; the earlier Windows-only toolchain statement does not apply to WSL.
PASS: Swift frontend syntax parsing of the two changed views and shared rules;
14 existing packaging/appearance tests; identity and nine-icon/27-image checks;
diff whitespace check and source-registration review.

NOT RUN: native iOS/SwiftUI type checking or app build; device/simulator touch
event ordering and Button/drag arbitration; arbitrary tray re-grab during settle;
VoiceOver, Reduce Motion, rotation and size-class acceptance on hardware; frame,
power or hitch measurement. Linux unit tests exercise the shared rules, not iOS
gesture delivery. Full presentation-position/velocity continuity is not claimed.
The device checklist is in [MOTION-AUDIT.md](MOTION-AUDIT.md).

No new timer, frame loop, background service, version, artifact, remote CI,
commit, push, release or deployment. Existing uncommitted work is preserved.

## Unreleased — map button motion pilot (25 October 2026)

Apply the user-provided 27-page fluid-motion guide to Shift with a small native
control pilot. Source baseline: `c42cd30` on `codex/shift-2.5.0`; prior uncommitted
Find My research and documentation remain intact. No running iPhone baseline was
available, and no new commit or version was created.

| Files | Exact change |
| --- | --- |
| `Locus/Support/ShiftDesign.swift` | Add default-off `immediatePress` option to `ShiftActionStyle`; immediate pressed opacity/scale, scoped spring release (response 0.24, damping 1), Reduce Motion and disabled gates, existing legacy branch retained |
| `Locus/Features/Map/RootView.swift` | Opt in Pause/Resume, interrupted-trip recovery, Teleport/Start at pin, Stop spoofing and prepared Start route; action closures and session guards unchanged |
| `Locus/Features/Map/MapHomeView.swift` | Opt in Review route after drawing; readiness/point-count checks unchanged |
| `docs/MOTION-AUDIT.md`, app map and changelog | Source inventory, next priorities, exact pilot contract, before/after device matrix, evidence limits and targeted rollback |

PASS: 14 existing Python packaging/appearance tests; app/extension/URL/group
identity check; nine icon choices and 27 native appearance images; diff whitespace
check. These source checks do not validate SwiftUI compilation or motion feel.
NOT RUN: SwiftUI/native build, Swift reliability tests, recordings, iPhone/iPad
interaction, live Reduce Motion changes, VoiceOver/large-text/RTL acceptance,
60 Hz/ProMotion or battery measurements. That first pilot used Windows source
checks only; local WSL Swift was found in the follow-up above. Native compilation and the documented device matrix remain acceptance
gates before expanding the pilot. No synthetic timing benchmark is presented as
on-device evidence; no implementation-mirroring tests were added.

No runtime dependency, timer, custom recognizer, background work, data migration,
confirmation rule, app identity or deployment target changed. No IPA, remote CI,
commit, push, release or deployment. Official 2.5.7 (56) remains unchanged. The
Find My People experiment was not changed by this motion work.

## Unreleased — reset controls and bulk deletion (25 October 2026)

Development source only. No version/build increment, IPA, tag or release for this
batch. Official 2.5.7 and main remain the released code. See
[reset behavior and device checks](RESET-AND-RECENTLY-DELETED.md).

| Files | Responsibility / exact change |
| --- | --- |
| `Shared/AppResetRules.swift`, `Locus/Support/AppResetController.swift` | Three reset scopes, explicit owned preference keys, idle/worker gates, ordered failure reporting, pairing/setup last |
| `AppResetSection.swift`, `ConnectionDetailsView.swift`, `Shared/Personalization.swift` | Advanced settings entry, two wipe choices, destructive review, Cancel and reset search aliases |
| `LocusApp.swift`, `RootView.swift`, `AppPrivacyController.swift` | Disable interaction/imports during reset, authenticate protected-app resets, rebuild drafts, preserve mandatory manual widget confirmation |
| `SpoofSession.swift`, `PairOnDeviceService.swift`, `LocationEngine.swift`, `SessionPreferences.swift`, `ShiftAppearanceController.swift` | Clear in-memory library/settings, track actual native pairing worker lifetime, await installed default icon |
| `TripLibrary.swift`, `TripRecoveryStore.swift`, `DeveloperLogStore.swift`, `ReliabilityRecorder.swift`, `RecentlyDeletedStore.swift` | Explicit local storage deletion with errors; drain queued recovery/log writes; allow confirmed wipe of unreadable library files |
| `CompanionClient.swift`, `RemoteFindMyController.swift`, `HomeWidgetPublisher.swift`, `StableReleaseUpdates.swift`, `AppUpdateController.swift` | Remove only app-owned helper Keychain entries; clear shared widget catalog; discard obsolete update responses after wipe |
| `Shared/DeletedLibraryItem.swift`, `RecentlyDeletedView.swift` | Mixed-type multi-selection, immutable confirmation scope, stale/expiry checks, one atomic save and retryable failure |
| `AppResetTests.swift`, `DeletedItemsSelectionTests.swift`, `DeveloperLogTests.swift`, `StableReleaseUpdatesTests.swift` | Scope preservation, idle guards, ordered failures, native-worker gate, selection/atomic failure cases, pending writes and late responses |

Validation: [Mac run 40222489196](history/references.md#run-40222489196),
job 121256869769, tested commit `2c553bc73411f6c905af500b59391f4a036e281a`,
passed all **474 tests** (379 Swift, 14 packaging/icon, 19 Windows helper, 62 cloud
helper). Xcode 27.1 (27A9275) compiled the app and widget extension successfully;
the job took 4m 17s and native compilation 2m 22s. `package_ipa` was off, and
both IPA packaging/upload steps were skipped. No new artifact or release.

Local WSL Swift tests also passed 379/379 with no warnings after the test's actor
annotation was corrected. Identity, all nine icons, helper archive integrity and
whitespace checks passed. Source catalog refreshed: 311 files, 156 Swift files.
The remaining native warnings are the existing certificate API deprecations,
location-delegate actor-isolation warning and checkout action's Node 20 notice.
No user/device data or pairing was wiped during implementation/tests. Physical
iPhone reset/authentication/pairing/icon acceptance remains pending, as listed in
the device checklist. Subsequent commits only record this validation evidence.

## 2.5.7 / build 56 — official release (25 October 2026)

The maintainer explicitly requested a full official release of this batch and
all prior test-only backup improvements. Both targets use 2.5.7 (56); the app
channel is stable. Publish numeric tag v2.5.7 as Latest after native validation,
with the tested implementation promoted to main and exact IPA attached.

The maintainer's widget rule is mandatory: widget taps only prepare a pin/route;
they never send a location or start/stop a session, even if spoofing is already
active. The new per-instance Location shortcut widget resolves a current saved
place or route start by ID, without falling back to another location if deleted.
The app's existing unlock/setup gates still apply. Teleport/Start remains a
separate explicit in-app action. The older widget kinds and links are retained.

| Files | Responsibility / exact change |
| --- | --- |
| `Shared/BackupImportReview.swift`, `Locus/Features/Settings/BackupImportReviewView.swift` | Actual differences in overview; changed settings first; apply-time settings/session guard; library-only imports while active |
| `LibraryBackupView.swift`, `LibraryBackupInput.swift`, `SettingsView.swift`, `ConnectionDetailsView.swift` | Shorter import UI, Everything-first exports, json.site link, removal of host-specific and redundant help |
| `Shared/NamedArea.swift`, `Shared/LibraryBackup.swift`, `Locus/Engine/SpoofSession.swift` | Interior-overlap detection and persistence/import validation; shared borders and same-name pieces; legacy preservation |
| `NamedAreasView.swift`, `PathEditorSheet.swift`, `SketchMapView.swift` | Cached gray reference outlines/labels, edit-map context and actionable overlap errors without resetting the camera |
| `Shared/WidgetLibrary.swift`, `HomeWidgetPublisher.swift` | Bounded shared name/ID catalog, backward-compatible snapshots, independent target resolution and event-driven refresh |
| `LocusActivity/LocusHomeWidgets.swift`, `LocusLiveActivity.swift`, `RootView.swift`, `HomeWidgetsSettingsView.swift` | Native configurable widget, searchable saved targets, preview-only route-start link and manual-start instructions |
| `Tests/AreaOverlapTests.swift`, `WidgetLocationTests.swift`, `BackupImportReviewTests.swift` | Geometry, legacy/current selection, missing targets, no command calls from widget handler, session gates and sorted differences |
| `project.yml`, checked-in Xcode project, release/readme/build/backup/widget guides, source map and ledger | Stable build metadata, comprehensive public changes and release provenance |

Local testing caught and repaired a date-line projection bug: each polygon must
be unwrapped around its own first vertex before comparing, so a distant area
cannot appear to span Greenwich. All later validation must use that corrected
implementation. All 360 local Swift tests passed after the repair. App identity,
appearance and whitespace checks also passed locally.

Release validation:
- Tested commit: `2cacea4f3ca568312f5e266781decdb9bb2e6371` on `codex/shift-2.5.0`.
- Mac run [40215371297](history/references.md#run-40215371297),
  job `121235253700`, completed successfully in **5m 14s** (job **5m 8s**).
- **455 tests passed**: 360 Swift, 14 packaging/icon, 19 Windows helper and 62
  cloud helper tests. Xcode **27.1 (27A9275)** compiled the app and widget extension.
- Downloaded `Shift 2.5.7.ipa`: **9,244,137 bytes**. ZIP integrity, all nine icon
  choices, iOS SDK 27.1 links, independent bundle IDs, both targets' **2.5.7 (56)**
  metadata and the **stable** channel were verified. Binary markers include the
  import overview, required manual Teleport notice and new ShiftLocation widget.
- SHA-256: `17982b0862722b0d02b4e0097f199959a1c285de798114067312b35908f3b468`.
  It matches Actions artifact **12608095025** exactly.
- Existing certificate API deprecations and the LocationVerificationController
  actor-isolation warning remain; checkout also reports its Node 20 deprecation.
  No new widget/area/import compiler warning or error was reported.
- Distribution: official numeric tag **v2.5.7**, stable Latest release, with the
  exact tested IPA. Promote the implementation to main; only release-evidence
  documentation changes follow the tested commit. No extra prerelease is created.

Actual iPhone widget configuration, active-session manual confirmation, map
rendering and Files/Paste acceptance remain device checks.

## 2.5.6 / build 55 — selective import test IPA (25 October 2026)

Requested by the maintainer: one importer analyzes a settings-only, library-only
or combined file, previews each change, and lets the user check individual items.
The Settings destination is now **Import & export** (old search keywords still work).
The review separates Settings, Routes, Saved Places and Named Areas into expandable
groups. Settings start unchecked; new library items start selected. Same settings
and existing library identities are labeled and disabled. No overwrite of local
routes, names or boundaries is introduced. Speeds retain internal MPH meaning
even when only a preset, without its display unit, is selected.

Export offers Settings only, Routes/places/areas, or Everything. The v1/v2 format,
legacy optional-field behavior and file/Paste protections are preserved. Capacity
is checked for the selected subset. A confirmation snapshot detects changes to
the live library/preferences before commit. Route-file saves happen before
preference writes; a route-save failure leaves settings unchanged. This is not
a claim of a single atomic transaction across the separate persistence stores.

| Files | Responsibility |
| --- | --- |
| `Shared/BackupImportReview.swift` | Typed 25-setting diff, item selection, keep-current identity rules, selected-subset capacity and merged preferences |
| `Locus/Features/Settings/BackupImportReviewView.swift` | Expandable review, per-item checks, current/imported values, summary, final confirmation and stale-context guard |
| `Locus/Features/Settings/LibraryBackupView.swift`, `Shared/Personalization.swift` | File/Paste entry, renamed destination/search, separate/combined exports, persistent selection and LiveContainer help |
| `Tests/BackupImportReviewTests.swift` | Exact sample reading, independent selections, unchecked-field preservation, legacy defaults, duplicates, capacity and confirmation context |
| `docs/Shift-Settings-Test.json`, `docs/Shift-Routes-Areas-Test.json`, `docs/IMPORT-TEST-CHECKLIST.md` | Separate safe test samples and exact values/device acceptance steps |
| `project.yml`, `Locus.xcodeproj/project.pbxproj` | Version 2.5.6 (55), prerelease channel, source registration |

Local validation: all 347 Swift tests passed, including 11 new review tests.
The first new-test attempt caught an incorrect expected difference count
(19 versus 20); the expectation was corrected before distribution. App identity
and all 9 icon choices passed source checks. Uploaded Swift line endings were
normalized to the repository policy before the build; the local index matched
the remote tested tree exactly.

Build 55: [run 40211268590](history/references.md#run-40211268590)
tested commit `e3518c5be29bc2bdd5f317b6904462ac98ab0ecb`. **442 tests passed**
(347 Swift, 14 packaging/icon, 19 Windows-helper, 62 cloud-helper), followed by
native app + Live Activity extension compilation and IPA packaging with
Xcode 27.1 (27A9275). Total 3m 31s; job 3m 26s. Existing certificate API and
location-delegate isolation warnings remain in unchanged sources. The workflow
also reports the existing checkout action's Node 20 deprecation. No warning was
reported for the new import review sources.

The inspected IPA is 9,200,702 bytes, SHA256
`f6a65cc9a28cdf5615f4626244f59320abe8252b4617dc783da2bc1277d0e6c2`,
matching GitHub artifact `12606315849`. Both targets are 2.5.6 (55),
the app channel is prerelease, all 9 icon choices pass inspection, and the
compiled review/Paste/LiveContainer strings are present. Delivered to Downloads
as `Shift 2.5.6 Test Build 55.ipa`, alongside the two separate test JSONs and
`Shift-2.5.6-Import-Checklist.md`. This follow-up records evidence and only changes
documentation; executable sources remain identical to the tested commit.

No new release or tag was created. Verified Latest remains official `v2.5.4`
and main remains `b5917348e44e973ae384790c9baeeb55723c8158`.
iPhone/LiveContainer file-provider behavior, checkbox accessibility, navigation
and actual persistence after relaunch require device acceptance; they are not
inferred from model tests, native compilation or packaged UI strings.

## 2.5.5 / build 54 — requested test IPA (25 October 2026)

The maintainer requested a downloadable IPA and sample JSON after the source-only
validation below. Both targets are now 2.5.5 (54), with the app release channel
set to `prerelease`. This build is an Actions artifact, not a new GitHub release;
official `v2.5.4` and `main` stay unchanged. `project.yml` and the checked-in Xcode
project own this metadata; README, build/backup guides and the app map distinguish
the test build from the official release.

`docs/Shift-Import-Test.json` contains two labeled test places and one
drawn route, with 15-second and 90-second stops. After the build completed, the
maintainer requested settings too; the revised sample includes every supported
backup preference and the backup guide lists their exact expected values. A new
regression in `Tests/BackupImportReaderTests.swift` checks this exact sample via
file and Paste readers, route/stop preservation and duplicate-free reimport. The
post-build revision also compares all imported preferences to explicit expected
values and confirms settings can be deselected.
The sample is also copied to Downloads for the requested phone test.

Local sample validation initially caught an incorrectly encoded route-source enum
(string instead of the existing keyed Codable representation). The sample was
corrected before distribution; app decoding rules were unchanged.

Build 54 validation: [run 40208929771](history/references.md#run-40208929771)
tested commit `59f490048d7ea77983a13f679eff37f1c3c4d176` and passed **431 tests**
(336 Swift, 14 packaging/icon, 19 Windows-helper, 62 cloud-helper), native app +
Live Activity extension compilation, signing/package checks and IPA inspection
with Xcode 27.1. Total 2m 36s; job 2m 31s. Existing certificate/delegate warnings
remain in unchanged files, as documented below.

The downloaded IPA is 9,118,148 bytes, SHA256
`4e343981901827746db384a2e90e1b96e31a6a4b40abe3b8ac0d5768e8f53104`, matching
GitHub artifact `12604763595`. Both targets are 2.5.5 (54), the app channel is
`prerelease`, all 9 icon choices pass inspection, and the compiled backup UI is
present. It is saved as `Shift 2.5.5 Test Build 54.ipa` in Downloads. No release
or tag was created; stable Latest/main remain unchanged.

The full-settings sample was updated after this IPA was built. All 11 local
backup-reader tests passed again, including exact preference values. Only the
sample, its test and documentation changed after the tested commit; executable
app/extension sources are identical. No second IPA build was needed. Signed
iPhone/LiveContainer acceptance is still a separate check.

### Initial source-only work — backup import (24 October 2026)

At this initial stage no version/build was assigned and no IPA/release was
published. Official `v2.5.4` and `main` retained build 53. Development work adds file-data selection and
a native Paste backup text action, with shared validation, guarded presentation,
off-main-thread coordinated reads, preserved previews and LiveContainer guidance.

| Files | Responsibility |
| --- | --- |
| `Shared/BackupImportReader.swift` | Bounded file/text reading, content validation, immutable worker result and late-result/cancel protection |
| `Locus/Support/LibraryBackupInput.swift` | Screen-owned picker, scoped access, worker lifecycle, exactly-once callbacks and no synthetic teardown cancellation |
| `Locus/Features/Settings/LibraryBackupView.swift` | File/Paste choices, shared preview and existing merge confirmation, LiveContainer help |
| `Tests/BackupImportReaderTests.swift` | Ten regressions covering old/current backups, exact routes, duplicates, malformed input, file/text caps, original preservation and cancellation |
| `Locus.xcodeproj/project.pbxproj` | Register the two new source files in their proper targets |
| `.github/workflows/build-ipa.yml`, `docs/BUILDING.md` | Default to tests/native compilation; package an IPA only when explicitly selected |
| `docs/BACKUPS.md`, `SETUP.md`, `README.md`, `docs/APP-MAP.md`, `CHANGELOG.md`, this ledger | Current workaround, upcoming feature instructions, ownership and unreleased status |

Validation: local Swift suite passed 335 tests. The first local attempt caught a
new test fixture assigning an immutable coordinate; replacing the whole point
fixed the fixture. [Mac run 40167635354](history/references.md#run-40167635354)
tested commit `96fb68df7bc8d44396a192f5e858c452fdcab049`: 430 tests passed
(335 Swift, 14 packaging/icon, 19 Windows-helper and 62 cloud-helper), followed
by successful native app + Live Activity extension compilation with Xcode 27.1.
Total run: 4m 56s; job: 4m 50s. IPA packaging/upload were explicitly skipped and
the run has zero artifacts. Documentation-only follow-ups record this evidence;
they do not change the tested executable sources. Existing certificate API
deprecations and location-delegate isolation warnings remain in unchanged files;
no warning was reported for the new backup sources. LiveContainer/iPhone UI
acceptance remains pending and is not inferred from automated tests.

## Build register

| Version / build | Date | Changes | Validation / distribution |
| --- | --- | --- | --- |
| 2.5.0 / 48 | 22 Oct 2026 | Seconds-based stops; mph/km/h with exact conversions; separate Shift app/extension IDs and app group; notification routing; pairing validation; logging opt-in; Library empty states and About accessibility | [Run 39913718958](history/references.md#run-39913718958), commit `9525f0916ee7a99d3e85a2eb75c351049404db8b`: 373 tests passed (290 Swift, 14 packaging, 19 Windows, 50 cloud); app + extension + packaged IPA passed. Actions artifact only. |
| 2.5.1 / 49 | 23 Oct 2026 | Compact active-route controls; numbered planner; wait presets / Apply to all; preview scrubbing / stop jumps; deferred icon preferences and restored tab | [Run 39986538008](history/references.md#run-39986538008), commit `275eb1791ed6d18df049e8f3852eff6370d41bd6`: 377 tests passed (294 Swift, 14 packaging, 19 Windows, 50 cloud); app + extension + packaged IPA passed. User confirmed installation; icon smoothness and full device matrix remain unverified. Actions artifact only. |
| 2.5.2 / 50 | 23 Oct 2026 | Hours/minutes/seconds up to 24 hours throughout route waits; long-duration display; validation and persistence coverage; maintained source/change map and verification guidance | [Run 40052908812](history/references.md#run-40052908812), commit `b451c9d2362eed965a4f591ece96609d019b74da`: 384 tests passed (301 Swift, 14 packaging, 19 Windows, 50 cloud); Xcode 27.1 app + extension + packaged IPA passed in 3m 23s. Prerelease `v2.5.2-beta.1`; device acceptance pending. |
| 2.5.3 / 51 | 23 Oct 2026 | Cloud Life360 alongside Find My; one Live Activity with separate service statuses and visibility; clearer cloud recovery; free uptime setup | [Run 40066390461](history/references.md#run-40066390461), commit `fe62fb4e11493fff14fdc663ba0f2bbb1e6da579`: 402 tests passed (307 Swift, 14 packaging/icon, 19 Windows, 62 cloud); Xcode 27.1 app + extension + packaged IPA passed in 2m 33s. Prerelease `v2.5.3-beta.1`; real provider sign-in and device acceptance pending. |
| 2.5.4 / 52 | 24 Oct 2026 | Official-only daily GitHub update check; dismissible Settings card; exact release links; cached conditional requests and beta-to-stable comparison | [Run 40152801782](history/references.md#run-40152801782), commit `b1abc21a5ac6a1c63b3717b3f39a8a04b8876365`: 420 tests passed (325 Swift, 14 packaging/icon, 19 Windows, 62 cloud); Xcode 27.1 app + extension + packaged IPA passed in 2m 51s (job 2m 45s). Prerelease `v2.5.4-beta.1`; device layout/VoiceOver and energy measurement pending. |
| 2.5.4 / 53 | 24 Oct 2026 | Official promotion of build 52 feature set; stable embedded update channel; updated release policy and public documentation | [Run 40153593002](history/references.md#run-40153593002), commit `6af7c117af4cd4bb6ef97a6cf158c7d99819aae6`: 420 tests passed (325 Swift, 14 packaging/icon, 19 Windows, 62 cloud); Xcode 27.1 app + extension + IPA passed in 2m 51s (job 2m 47s). Official `v2.5.4`, Latest; no feature-logic changes from beta 52. |
| 2.5.5 / 54 | 25 Oct 2026 | File/Paste backup import, guarded picker, bounded reads, LiveContainer guidance, detailed sample JSON | [Run 40208929771](history/references.md#run-40208929771), commit `59f490048d7ea77983a13f679eff37f1c3c4d176`: 431 tests, app + extension + IPA passed; Actions artifact only, prerelease channel; no GitHub release. |
| 2.5.6 / 55 | 25 Oct 2026 | Per-setting before/after review; independent routes/places/areas selection; separate exports and test files; keep-current and confirmation guards | [Run 40211268590](history/references.md#run-40211268590), commit `e3518c5be29bc2bdd5f317b6904462ac98ab0ecb`: 442 tests, app + extension + IPA passed; Actions artifact only, no GitHub release. |

Build 48 IPA SHA256: `48db5d6715a90dc5f31551653f0f09020f3de6ae71948a0948e0f0a876827848`.
Build 49 IPA SHA256: `e9e6741540732baa2a6def85a9bb3497d8f8f3c48c32f4306e7722a5174be23e`.
Build 50 IPA SHA256: `28a918c6b78f244966a8761e61800d9ef2d1f767c3f74ab5755946880f8ac916`
(8,958,279 bytes). The release source includes documentation-only follow-ups
recording this result and build 49's earlier attempt; executable sources match
the tested commit above.

### Build 49 attempts

- 09:21 PDT: [run 39986065262](history/references.md#run-39986065262),
  commit `eeec785f480badc5e81d4b3066bc733c9ff2a12c`, succeeded in 2m 44s.
  Initial interface build; IPA SHA256
  `fd400d8842c27ac668fba2b3fa36ed26e14e081ddb6f7b6184b278e020b11470`.
- 09:24 PDT: [run 39986538008](history/references.md#run-39986538008),
  commit `275eb1791ed6d18df049e8f3852eff6370d41bd6`, succeeded in 2m 58s.
  Follow-up in `RouteEditorViews.swift` and `RoutePlannerSheet.swift`: name the
  orange preview dot accurately for accessibility, direct reordering help to the
  route timeline, and explain retained section settings on saved paths. This is
  the build 49 IPA delivered to the user. No additional version number was assigned.

### Build 51 attempts

- 22:22 PDT: [run 40066022555](history/references.md#run-40066022555),
  commit `8611c80f80df895688f0365b003debbef003cf7f`, succeeded in 2m 39s.
  Initial cloud/dual-provider activity build: 402 tests passed (307 Swift,
  14 packaging/icon, 19 Windows-helper, 62 cloud-helper), then Xcode 27.1
  compiled the app and extension and packaged the IPA. Artifact: 9,008,015 bytes;
  SHA256 `2f478350807aeada584b34363d6eef6ba8296ab734ec53328e332c69f261d645`.
- 22:28 PDT: [run 40066390461](history/references.md#run-40066390461),
  commit `fe62fb4e11493fff14fdc663ba0f2bbb1e6da579`, succeeded in 2m 33s.
  The same 402 tests passed; Xcode 27.1 built the app/extension and the final IPA
  passed packaging checks. Downloaded IPA: 9,012,586 bytes; SHA256
  `dcd0bfb046019014acca9140bcc6464068abcd639f5089faed308a915a53507b`.
  Both app and extension identify as version 2.5.3, build 51.
  Follow-up in `LocusActivity/LocusLiveActivity.swift`: one compact status/age
  row per service in the expanded Island, and the command timer appears only
  in its existing top corner. Full descriptions remain on the Lock Screen and
  in accessibility labels. This is the IPA delivered in prerelease
  `v2.5.3-beta.1`. The release source adds documentation-only result updates;
  executable and bundled helper sources remain identical to the tested commit.

### Build 52 attempt

- 24 October 2026, 19:00 PDT: [run 40152801782](history/references.md#run-40152801782),
  commit `b1abc21a5ac6a1c63b3717b3f39a8a04b8876365`, succeeded in 2m 51s
  (build job 2m 45s). All 420 tests passed: 325 Swift, 14 packaging/icon,
  19 Windows-helper and 62 cloud-helper. Xcode 27.1 compiled the app and
  extension; packaging and identity checks passed. The 325-test Swift suite
  also passed locally before upload, including 18 new update regressions.
- Downloaded IPA: 9,079,398 bytes. SHA256
  `e09603f60d3c490f2ddb22edbfd81a0dd80aead0881db59c1250045834fcb1de`,
  matching the Actions artifact digest. ZIP integrity passed; app and extension
  both identify as 2.5.4 (52), and the app's resolved release channel is
  `prerelease`. Bundle IDs remain `com.n3mostudio.shift` and
  `com.n3mostudio.shift.activity`.
- Prerelease `v2.5.4-beta.1` includes documentation-only validation updates
  after the tested commit. Executable sources and bundled helpers match that
  commit. Stable `v2.4.4` remains Latest. No update card is expected for this
  beta while the official feed remains older. Physical-iPhone layout,
  VoiceOver and energy measurements are still acceptance checks; no zero-energy
  or measured battery-saving claim is made.

### Build 53 official promotion

- 24 October 2026, 19:12 PDT: [run 40153593002](history/references.md#run-40153593002),
  tested commit `6af7c117af4cd4bb6ef97a6cf158c7d99819aae6`.
  All 420 tests passed (325 Swift, 14 packaging/icon, 19 Windows-helper,
  62 cloud-helper); Xcode 27.1 built both targets and packaged the IPA.
  Total duration 2m 51s; build job 2m 47s.
- Downloaded and verified IPA: 9,079,399 bytes. SHA256
  `6efa0a1aa3179e61cb29d126e7c77ef2517486c22c2fcb69255b9dcf0e371853`,
  matching the Actions artifact. ZIP integrity passed, both target versions are
  2.5.4 (53), and the compiled app embeds `ShiftReleaseChannel = stable`.
- Only channel/build metadata changed from beta 52; feature logic and bundled
  helpers are identical. Source promotion to `main` and tag `v2.5.4` include
  documentation-only validation follow-ups after the tested commit. The official
  release includes the complete build 48–52 change history, migration instructions
  and this build's validation. Beta tags remain historical prereleases.
- Exact changes for this promotion: `project.yml` and the checked-in Xcode
  project set stable/53; `README.md`, `CHANGELOG.md`, `docs/APP-MAP.md`,
  `BUILDING.md`, `UPDATES.md` and this ledger record official distribution and
  the maintainer's policy to collect small fixes before requesting another IPA.
  Physical-iPhone/provider acceptance and measured energy usage remain pending.

## 2.5.2 change inventory

| Files | Exact responsibility / change |
| --- | --- |
| `Shared/SpeedUnit.swift` | One 0–86,400-second range, validation, component editing and h/m/s formatting. Aggregate totals do not inherit the per-stop cap. |
| `Shared/TripFeatures.swift`, `Shared/RouteLifecycle.swift` | Saved-route and live-insertion validation use the same duration rule. |
| `Locus/Engine/RoutePlanner.swift` | Draft edits, all-stop edits, added path stops and place edits retain waits through 24 hours. |
| `Locus/Features/Routes/StopDurationControl.swift` | Three labeled time wheels, accessibility menus, six presets, 24-hour boundary, pause explanation; existing cancelable sheet and Apply to all retained. |
| `Locus/Features/Routes/RoutePlannerSheet.swift`, `RouteEditorViews.swift`, `TripViews.swift` | Readable route-total, rehearsal and active-stop countdowns. |
| `Tests/SpeedUnitTests.swift`, `RouteLifecycleTests.swift`, `TripFeaturesTests.swift`, `LibraryBackupTests.swift`, `RouteEditingTests.swift` | Seven new regression tests: all selectable seconds; component edits; labels/totals; live insertion; countdown/recovery/save; backup bounds; preview pause/seek. Update two old one-hour assertions. |
| `project.yml`, `Locus.xcodeproj/project.pbxproj` | App and extension version 2.5.2, build 50. Identities unchanged. |
| `README.md`, `CHANGELOG.md`, `docs/TESTING-2.5.md` | Current feature description, dated history and concrete device checklist. |
| `docs/APP-MAP.md`, `docs/VERIFICATION.md`, this ledger | Maintained ownership map, existing verification capabilities and explicitly proposed improvements. |

No rebrand, new helper deployment, Life360 Island integration or monitoring
subscription is included in build 50. Existing preferences, saved seconds,
bundle IDs, helper credentials and migration behavior stay compatible with 2.5.x.
Older versions may reject backups containing stops longer than one hour.

See [App map](APP-MAP.md) for the broader catalog and [device checks](TESTING-2.5.md)
for what an automated build does not prove.

## 2.5.3 change inventory

| Files | Exact responsibility / change |
| --- | --- |
| `CloudFindMy/web_life360.py`, `render_server.py`, `requirements.txt` | Async memory-only Life360 observer adapter; protected browser setup, independent provider stores/polling; optional response/capability fields; legacy Apple clients remain valid |
| `CloudFindMy/test_life360.py`, `test_render.py` | Twelve new tests for consent/auth/CSRF, report time, selected profile, provider isolation, lease expiry, stop races, readiness and pinned-library API; extend existing status expectations |
| `Shared/RemoteFindMy.swift`, `CloudServiceChecks.swift` | Optional provider-validated Life360 response; local/cloud verdict agreement, independent freshness, source language and transport error mapping |
| `Locus/Support/RemoteFindMyController.swift`, `CompanionClient.swift` | Per-service cloud consent, old-helper handling, independent evidence and Life360 warnings; existing Windows reports also reach the activity |
| `LocusActivity/LocusLiveActivity.swift`, `Shared/SessionPresentation.swift`, `Locus/Engine/SessionActivityController.swift`, `SpoofSession.swift` | One activity containing both services, separate compact icons and ages; one compact row per service and one command timer in expanded Island; clear both when ending |
| `Locus/Support/SessionPreferences.swift`, `Locus/App/LocusApp.swift`, `Shared/LibraryBackup.swift` | Persist visibility, refresh immediately, optional backup fields without copying service consent or secrets |
| `Locus/Features/Settings/RemoteFindMyView.swift`, `FindMyChecksView.swift`, `ConnectionDetailsView.swift`, `SessionSettingsSections.swift`, `Shared/Personalization.swift` | Find My & Life360 entry, readiness/errors, checking versus visibility, uptime URL sharing and free setup |
| `Tests/CloudServiceChecksTests.swift` | Six tests for compatibility, isolated failures/freshness, local evidence, provider identity, bounded activity payload and errors |
| `scripts/package_helpers.py`, `Locus/Resources/Elsepin-FindMy-Cloud.zip` | Deterministic source-only cloud download includes Life360 adapter/tests |
| `project.yml`, `Locus.xcodeproj/project.pbxproj` | App/extension 2.5.3 build 51; shared service model in both targets |
| `README.md`, `CHANGELOG.md`, cloud setup/checklist, `docs/APP-MAP.md`, `TESTING-2.5.md`, `VERIFICATION.md`, this ledger | Current capabilities, helper upgrade, limits, ownership and acceptance checks |
| `docs/BATTERY-OPTIONS.md` | Twelve proposals for approval only; no battery optimization implementation |

External Apple/Life360 login and physical-iPhone Island/background behavior are
not claimed as verified by unit tests. No cloud account was provisioned or paid
plan selected. Deploy the updated helper separately and sign in to each provider.


## 2.5.4 change inventory

| Files | Exact responsibility / change |
| --- | --- |
| `Shared/StableReleaseUpdates.swift` | Numeric stable versions, strict release URL validation, persisted 24-hour attempt/cache/dismissal/rate-limit state, one in-flight anonymous conditional request and cancellation |
| `Locus/Support/AppUpdateController.swift`, `Locus/App/LocusApp.swift` | App-owned update state and a cancelable foreground-only check; no new timer or background mode |
| `Locus/Features/Settings/AppUpdateNotice.swift`, `SettingsView.swift` | Native dismissible notice, exact More info link, retained About details, accessible controls and Settings appearance check |
| `Shared/Personalization.swift` | Updates/official release search aliases lead to About Shift |
| `Locus/Resources/Info.plist`, `project.yml`, `Locus.xcodeproj/project.pbxproj` | Explicit app release channel; app/extension 2.5.4 build 52; new source membership |
| `Tests/StableReleaseUpdatesTests.swift` | Update detection, persistence, daily limits, cancellation/races, conditional cache, error/retry, URL safety and search regressions |
| `README.md`, `CHANGELOG.md`, `docs/APP-MAP.md`, `BUILDING.md`, `UPDATES.md`, `TESTING-2.5.md`, this ledger | Behavior, ownership, stable publication checklist, current build record and device acceptance |

No cloud deployment, helper behavior change, automatic installation or other
battery proposal is included. Physical-iPhone layout and energy measurement remain
separate acceptance checks.


## 27 October 2026 — Elsepin 2.6.0 official publication

Publish the user-supplied Downloads IPA unchanged. Successful source/build: `304756f` / `40460137350`. App and extension are 2.6.0 (59); Prism Jumpgate primary. SHA-256 matches GitHub artifact: `c8cb9197d1b856bcd90a9de7d29311f82411eddd7b825a5d32a2080747156d22`. Release notes cover changes since Shift 2.5.8. Device/provider claims remain separate.

## 28 October 2026 — 2.6.1 appearance draft

Applied the now-authorized Elsepin Bloom/compact/rounded/surface-only changes, retaining icons and legacy backup decoding. Corrected old test expectations for retired color mode and a search alias collision. Final 410 Swift and 14 Python tests pass; identity/appearance/helper checks and website generation pass. Native iOS compilation pending: no IPA workflow started. Updated project.yml to 2.6.1 (60), navigation map, handoff, changelog and unpublished release draft. No release publication or site deployment.

## 28 October 2026 — Authorized native validation and private IPA

Run 40826806154 passed on source 506923c. Both app and extension report 2.6.1 (60); local IPA checks passed for all 13 icons and linked SDK 27.1. Artifact digest matched SHA-256 3e72bc2646e112e9664d586e60332bc4341e2ff08aa9370d26b9628f43fba547. Saved to Downloads and uploaded to Google Drive with no sharing changes. Release remains an unpublished draft with no assets. Device acceptance remains pending.

## 29 October 2026 — Settings search spacing and explicit surfaces (61)

Address screenshot feedback with compact Settings title, native automatic search drawer and top scroll margin; search is intentionally not always visible. Remove Theme default choice/reset button, default to Solid, migrate legacy theme values to Solid, preserve Glass. Added migration/round-trip tests: 414 Swift and 14 Python pass. Updated project build to 61 to distinguish from delivered IPA 60. No native build, IPA, publication or deployment; on-device scrolling still needs validation.

## 30 October 2026 — Focused Settings/import polish (build 61)
Applied complementary design guidance without changing palettes, defaults, identity, serialization or movement behavior. Compact Appearance summary replaces the slogan and duplicate row; surface picker moves above themes. Import/export actions share Settings icons; JSON help moves to the footer and opens a native Safari sheet with explicit Done/Paste/review. No automatic web upload, JS bridge or clipboard reading.
60 targeted Swift tests passed; changed UI sources passed syntax parsing. No iOS SDK type-check or device test; detailed acceptance is in TESTING.md. No IPA, release publication or deployment. Full 414/14 results from 29 October remain earlier evidence, not repeated claims.

## 30 October 2026 — Pairing code in the existing Live Activity (build 61)
PairOnDeviceService starts setup presentation synchronously while foregrounded and sends progress/PIN callbacks to the existing extension, retaining notification/in-app fallbacks. Shared SessionActivitySelection prevents idle-session updates from dismissing setup. One serial controller reuses a live container and drops superseded writes after suspension. No push registration or new polling/network service.
Optional SessionSnapshot.pairing preserves older activity decoding. PINs are six ASCII digits, never logged/exported, privacy-sensitive and hidden when stale/expired. One cancellable five-minute sleep per stage bounds presentation, with stale-date fallback; this is not a native-protocol validity claim. Success/failure/cancel clears the activity and PIN notification. Per-attempt callback boxes disconnect old callbacks; the worker gate remains busy until native work actually returns.
All 422 portable Swift tests passed (eight new pairing tests), with native-source syntax checks. No native SDK/device result claimed, and no IPA/publication/deployment. Settings comparison is a local chat mockup; theme/icon choices remain intact.

## 30 October 2026 — Final Settings comparison choice
User chose the compact overall Settings layout but retained the original larger identity card. Restored its 70-point icon, “MAKE IT YOURS” caption, title2 “Your space. Your way.” heading and original card spacing; theme/surface subtitle remains live. Keep the duplicate Appearance row removed, search spacing unchanged, and all theme/icon options. Updated the handoff/map/release draft to prevent future polish from undoing this choice. Swift syntax parsing and diff checks passed; no model changes, new tests, native build, IPA or publication.

## 30 October 2026 — Authorized build 61 IPA delivery, unpublished
Built source e7065f27ac863199b5d9a26ddcebe596a8154cc6 in native run 41103527856. All 551 tests passed (422 Swift, 14 packaging/icon, 19 Companion, 96 cloud), and app/extension Release compilation and package/signature checks succeeded. Recorded the three existing trust/delegate warnings in BUILD-HISTORY.md, retaining complete original logs under .build/artifacts/41103527856/.
Downloaded artifact 13000346208, verified both bundles 2.6.1 (61)/SDK 27.1, all 13 icons, required resources and SHA-256 against GitHub, then copied the exact bytes to Downloads/Elsepin 2.6.1 build 61.ipa. Digest 59031619b950c09b915b9b70ca7a29501dbef3cf2df321356f7098740fe91cbc, 18,258,461 bytes. No public asset, release or deployment; old Drive IPA remains build 60. Device pairing, Island/UI behavior and battery are still acceptance checks.

## Connection-check follow-up (local, after build 78)

The TCP liveness cache previously lasted 10 seconds regardless of a shorter
selected check interval. It now respects 3-10 seconds (preserving the existing
10-second maximum) and invalidates on foreground entry without tearing down a
working route's developer connection. No new timer or idle network loop added.
Explicit movement/Stop still require fresh connections; accepted writes still do
not prove Find My/Life360 ingestion. Foreground invalidation affects the next
write, not a write already in flight, and cannot guarantee instant VPN detection.
Added two Swift regression tests for interval boundaries and invalid timing.
Local diff checks passed. Three changed Swift files parse cleanly; LocationEngine
has the same three parser limitations as HEAD, with no new parser errors. No local
Swift/Xcode is installed: native compile, Swift test execution and phone validation
remain pending. No IPA build, push or release requested/performed for this follow-up.

## Drag-selection alignment follow-up (local, after build 78)

Recently Deleted now measures both finger and row frames in global coordinates,
avoiding named-space resolution across List cell hosting roots. Shared
SelectionRowHitTest prefers the row containing the touch, then the nearest edge
in a separator gap; variable-height rows no longer lose to a closer neighbor's
center. Existing reversible range selection, cancellation, tap/VoiceOver controls,
scrolling outside the circle gutter and deletion confirmation are preserved.
Repository scan found this is the only drag-to-select list; map/joystick/tray drags
are not bulk selection and were left alone. Three geometry regression tests added.
Swift syntax checks passed for the three affected files and diff checks passed.
No native Swift tests/compiler or phone gesture validation run yet; no build,
push or release. Next device check: drag down/up across circles before and after
scrolling, reverse direction, release/restart and confirm Delete count matches.
