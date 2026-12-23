# Elsepin simulator and connection checks

23 December 2026 · 2.7.9 review branch · Changes after private build 143

## Follow-up on the review branch

**98 of the 100 selected UI checks passed and two failed.** Every selected check now has a recorded result. These are the latest recorded results across review revisions. The follow-up covered all seven previous failures, all sixteen missing results and one passing check for missing speed limits. Of those 24, 22 passed. The other 132 UI methods in the repository were outside this selection.

The [unsigned Release build](https://github.com/N3moStudio/Elsepin/actions/runs/51414334975/job/158866378921) compiled the production app and extension at `031cc65` and passed 982 native Swift tests and 172 script tests. Later changes to simulator setup and UI checks are isolated from the app. The latest packaged build remains 143.

### Results by test

Read attempts left to right. Each linked number is a GitHub run. Counts use the last recorded outcome for each method. An earlier failure remains visible even when a retry passed. The initial audit below records earlier attempts separately.

| UI check | Initial result | Follow-up attempts |
| --- | --- | --- |
| `testDoctorShowsLastAcceptedUpdateOnRelaunch` | missing | [51413297365](https://github.com/N3moStudio/Elsepin/actions/runs/51413297365) passed |
| `testInactiveActivityHandoffCannotStartASession` | missing | [51414320615](https://github.com/N3moStudio/Elsepin/actions/runs/51414320615) passed |
| `testInterruptedRouteWaitsForReview` | missing | [51413297365](https://github.com/N3moStudio/Elsepin/actions/runs/51413297365) passed |
| `testLiveActivityHandoffKeepsSessionAndOpensDetails` | missing | [51414320615](https://github.com/N3moStudio/Elsepin/actions/runs/51414320615) failed → passed · [51421763447](https://github.com/N3moStudio/Elsepin/actions/runs/51421763447) passed |
| `testPendingClearAndRetryStayOnMap` | missing | [51413297365](https://github.com/N3moStudio/Elsepin/actions/runs/51413297365) passed |
| `testLiveStateMapDownloadAndReopen` | missing | [51404453869](https://github.com/N3moStudio/Elsepin/actions/runs/51404453869) passed |
| `testManualSpeedAndReturnToLimits` | failed | [51405011979](https://github.com/N3moStudio/Elsepin/actions/runs/51405011979) failed → passed |
| `testMissingStretchSpeeds` | passed | [51405011979](https://github.com/N3moStudio/Elsepin/actions/runs/51405011979) passed |
| `testConfirmedRoutePlaybackTracksSelectedPaceAndResume` | failed | [51414334975](https://github.com/N3moStudio/Elsepin/actions/runs/51414334975) failed → failed · [51426158528](https://github.com/N3moStudio/Elsepin/actions/runs/51426158528) failed → failed |
| `testExtraAndUltraCompactReducePreviewSpacing` | failed | [51412264801](https://github.com/N3moStudio/Elsepin/actions/runs/51412264801) failed → passed · [51421763447](https://github.com/N3moStudio/Elsepin/actions/runs/51421763447) passed |
| `testFirstLaunchCanDeferSetupAndSaveASearchedPin` | missing | [51405258769](https://github.com/N3moStudio/Elsepin/actions/runs/51405258769) failed → failed · [51413504450](https://github.com/N3moStudio/Elsepin/actions/runs/51413504450) passed |
| `testLiveAppleCyclingDirections` | missing | [51404453869](https://github.com/N3moStudio/Elsepin/actions/runs/51404453869) failed → failed |
| `testMinimalMapRetainsActiveRouteStatusPauseAndStopAndRestoresTools` | failed | [51412264801](https://github.com/N3moStudio/Elsepin/actions/runs/51412264801) failed → passed |
| `testMinimizeSwitchComesBeforePresetAndAppearanceCardOpensAtOuterEdge` | failed | [51412264801](https://github.com/N3moStudio/Elsepin/actions/runs/51412264801) passed |
| `testNoAccountWelcomeOpensMapLibraryAndAppearance` | missing | [51405258769](https://github.com/N3moStudio/Elsepin/actions/runs/51405258769) passed |
| `testRouteRestartsMovementClockAfterTimedStop` | failed | [51414334975](https://github.com/N3moStudio/Elsepin/actions/runs/51414334975) passed |
| `testWidgetStartingPinOpensWithoutSendingLocation` | missing | [51417801649](https://github.com/N3moStudio/Elsepin/actions/runs/51417801649) passed |
| `testWidgetThemeAndLayoutAreIndependentOfTheApp` | missing | [51417801649](https://github.com/N3moStudio/Elsepin/actions/runs/51417801649) passed |
| `testWireGuardProfileExport` | failed | [51405258769](https://github.com/N3moStudio/Elsepin/actions/runs/51405258769) passed · [51413504450](https://github.com/N3moStudio/Elsepin/actions/runs/51413504450) passed |
| `testLockShortcutsAndLiveProgress` | missing | [51417801649](https://github.com/N3moStudio/Elsepin/actions/runs/51417801649) passed |
| `testCreateMixSwapAndPersist` | missing | [51405027769](https://github.com/N3moStudio/Elsepin/actions/runs/51405027769) passed |
| `testEmptyStateAndCancellation` | missing | [51405027769](https://github.com/N3moStudio/Elsepin/actions/runs/51405027769) passed |
| `testRepairMissingTileKeepsOtherSlotsAndExplainsSharedEdits` | missing | [51405027769](https://github.com/N3moStudio/Elsepin/actions/runs/51405027769) passed |
| `testSavedWidgetRouteHandoff` | missing | [51417801649](https://github.com/N3moStudio/Elsepin/actions/runs/51417801649) passed |

### What the follow-up showed

- **Onboarding and WireGuard.** A new user can defer setup, save a search result and reopen the connection options available on that OS. The iOS 26.5 checks now expect the supported import action. Cancelling a real Files export keeps the selected provider. Generating and dismissing a profile does not test routing through WireGuard.
- **Connection recovery.** All three checks passed on the first attempt. A pending clear can be retried from the map. An interrupted trip waits for review. Connection Doctor can display the last accepted update after relaunch.
- **Road limits.** The [California download](https://github.com/N3moStudio/Elsepin/actions/runs/51404453869/artifacts/17695647787) completed and the reopened route reused the same 49% matched coverage. The test covers one route. The custom speeds for uncovered stretches passed. Returning from manual speed to mapped limits needed a retry.
- **Cycling.** On both attempts, MapKit returned car routes and car steps for a bike request on both public routes. A minimal request outside the planner reproduced the same result. Elsepin rejected those routes and labeled the separate walking fallback. The regression at `1f4f0c3` checks this behavior. The live test still requires genuine bike directions.
- **Layout.** The Appearance card and ordering passed immediately. Restoring map tools from Minimal needed a retry. The scale test originally scrolled away from the size label while it was behind the tab bar. It now reads the label position before choosing the swipe direction.
- **Live Activity.** The idle event kept the app inactive. The active event opened Connection details and preserved Stop. The first cold attempt failed before the handoff when a notification prompt overlapped session startup. The new fixture settles the permission prompt before preparing the test pin. The production session deadline is unchanged.
- **Widget editor.** Creation, swapping, persistence, cancellation and repairing a missing tile all passed. The simulator setup now preserves both the test Keychain identity used for WireGuard and the group needed for shared widgets.
- **Widget shortcuts and Lock Screen.** All four checks passed on their first attempts. A saved route and a starting pin can open for review. Loading a pin sent no location. Independent widget themes and the Lock Screen controls passed in the simulator.
- **Fresh simulator.** The [active handoff and Ultra Compact checks](https://github.com/N3moStudio/Elsepin/actions/runs/51421763447) both passed on the first attempt after the test fixes. Retain the earlier failures when assessing stability.
- **Timed stop.** The optimized simulator completed the four-second wait, reset the movement clock and arrived within the original 12-second budget on the first attempt. The fix counts a scheduled wait if the foreground wake is up to 1.5 seconds late. It discards longer stalls and prevents a delayed departure from becoming a catch-up jump.

- **Steady playback.** The [90 mph test](https://github.com/N3moStudio/Elsepin/actions/runs/51426158528) failed twice. The simulator measured 58.83 and 80.66 mph against the required 84–96 mph. The largest gaps between confirmations were 6.24 and 1.26 seconds. Every adapter write in the measured windows finished in under 0.17 seconds. Pause held the coordinate on both attempts, Resume advanced within the allowed step and Stop cleared the session UI. Replaying the two sets of adapter start and acceptance times through the portable clock and motion rules gave 59.01 and 89.99 mph. That replay omits map rendering and the work before adapter dispatch. It explains why long gaps lose time but does not identify the precise source of the second slowdown. Keep the stall limit and the original speed assertion. The next diagnostic should measure time from calculating a route point to starting its write.

### Still requires a real iPhone

Check actual pairing and VPN connectivity, a fresh position, the return of live GPS after Stop, App Group sharing and a tap on a signed Lock Screen or Dynamic Island card. A simulated handoff checks only how Elsepin handles the event.

## Initial audit before the follow-up

This audit selected 100 of 232 UI test methods across several revisions. **77 passed, 7 failed and 16 had no recorded result.** Ten of the passes followed an earlier failure. The other 132 methods were outside this audit.

| Test group | Passed | Failed | Skipped | No result |
| --- | ---: | ---: | ---: | ---: |
| Setup and recovery | 3 | — | — | 5 |
| Map | 8 | 1 | — | — |
| Library | 8 | — | — | — |
| Planner | 8 | — | — | — |
| Driving | 7 | 1 | — | — |
| Import and sharing | 8 | — | — | — |
| Saved widgets and lock controls | — | — | — | 7 |
| Helpers, support and playback | 10 | 1 | — | — |
| Editors and sheets | 5 | — | — | — |
| Settings | 5 | — | — | — |
| Additional focused checks | 15 | 4 | — | 4 |
| **Selected groups** | 77 | 7 | — | 16 |

Counts combine multiple review revisions. Each method counts once. For reruns, use the result from the newest run that recorded the method, then the last attempt within it. A missing result in a later job cannot make an earlier failure pass. A successful retry still needs attention if the original problem recurs. An individual test can pass even when another test or the evidence upload fails the job.

The [production build at ef2403b](https://github.com/N3moStudio/Elsepin/actions/runs/51295469915/job/158457009947) compiled the app and widget extension for iPhone with signing disabled. All 978 native Swift and 170 script tests passed. This job creates no IPA. The latest verified private package is still 143.

## Initial audit · What reached the screen

- [30 Settings destinations](https://github.com/N3moStudio/Elsepin/actions/runs/51241091283/job/158277460565) and [18 route and editor sheets](https://github.com/N3moStudio/Elsepin/actions/runs/51271380619) opened and produced distinct captures on synthetic data. The first job recorded the checks in its log before the upload failed. Screen appearance alone says nothing about the controls inside.
- [iOS 27.2 navigation](https://github.com/N3moStudio/Elsepin/actions/runs/51284319507/job/158419419133) covered pairing from a blocked route, Settings and Connection Doctor, returning to the app, and picking a new starting pin without a previous pin. These use simulated connection states.
- [Sharing and trip actions](https://github.com/N3moStudio/Elsepin/actions/runs/51255710412) covered imported links, saved paths, backups, opening Route details from the menu, and adding a stop and a wait while paused. The paused stop test needed a retry.
- [Location readback](https://github.com/N3moStudio/Elsepin/actions/runs/51241091283/job/158277460565) sent two test positions through the simulator adapter. Core Location delivered a fresh fix within 10 m of each one. The adapter accepted Stop and the host cleared the simulator location. No physical iPhone, real pairing or VPN participated.

## Initial audit · Connection evidence

- [Windows and Linux](https://github.com/N3moStudio/Elsepin/actions/runs/51267478907) exercised the local helper, 107 cloud helper cases, 39 setup model cases and 15 Rust cases. Four disposable WireGuard peers ran 48 preflights and 48 two-stage exchanges through the Rust helper. All four stale profiles timed out after a key change. Matching replacements recovered.
- In a comparison using scripted inputs, build 141 skipped the connection check without Wi-Fi even with saved pairing and a detected WireGuard or LocalDevVPN tunnel. The newer model tries the service and retries one transient tunnel failure. An explicit pairing rejection stays visible. This comparison cannot establish why an individual phone failed.
- The WireGuard format and key lookup are unchanged across 141–143 and the review source. Reuse a working profile. If the installation loses access to its keys, replace its profile using the same installed copy of Elsepin. Keep pairing files and tunnel keys private.
- Local checks passed 977 Swift tests with the Linux adapter and 170 Python script tests. The source layout, package contents, appearance resources and app identities passed their checks.

## Initial audit · Outstanding checks

### Live Activity and widget signing

- [The final simulator run](https://github.com/N3moStudio/Elsepin/actions/runs/51295469915/job/158457009241) compiled after the map view was split into smaller SwiftUI expressions. It reached the 165-minute limit without saving individual results. Both Live Activity UI tests still lacked simulator results at that point. A separate local test ran the actual handler and the session branch of the routing code with synchronous stand-ins. Active and repeated taps opened details. Idle, pairing, reset and unrelated events did nothing. Privacy, sharing, reminder review and workspace changes deferred opening. Drawing and route editing stayed in place.
- [Apple’s Live Activity handoff](https://developer.apple.com/documentation/widgetkit/nsuseractivitytypeliveactivity) lets iOS open the containing app without a custom card URL. A simulated event exercises Elsepin’s handler. Only a signed iPhone install can confirm a tap on the Lock Screen or Dynamic Island opens that copy of Elsepin.
- **Settings → Connection → Connection Doctor → Extensions & signing** checks for the installed extension, compatible groups in readable profiles and host access to the shared folder. iOS controls access. A signing link alone cannot grant the widget a shared folder.

### Coverage limits

- [The widget, California download and cycling run](https://github.com/N3moStudio/Elsepin/actions/runs/51266787405) and [the setup and export run](https://github.com/N3moStudio/Elsepin/actions/runs/51274330069) reached 165 minutes each. Neither saved a simulator report. Seven saved-widget checks, five setup checks and the two live map checks have no result from these runs. The [earlier California download and reuse](https://github.com/N3moStudio/Elsepin/actions/runs/50536901126) used an older revision.
- [Clash Mi export cancellation](https://github.com/N3moStudio/Elsepin/actions/runs/51249275277) passed. The WireGuard test tapped the wrong Files control. The rerun with a corrected dismissal timed out. A failure to automate the Files sheet does not establish a VPN failure.
- [Simulated pairing on iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/51284348764) passed both checks. After returning from Home, the Start pairing button needed one retry in the Settings and Doctor test. This does not test a real iOS pairing exchange.
- [Minimize UI and compact spacing](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) failed in three methods. The test tapped the center of the row while the actual switch sat at its trailing edge. It also scrolled away from the size controls after reading the preview. The tests now target the nested switch and scroll back down. [Restoring mapped limits](https://github.com/N3moStudio/Elsepin/actions/runs/51284319507/job/158419419133) also failed before the switch moved to its own native row. The final simulator timeout left all four changes without a new result.
- [Connection controls and playback](https://github.com/N3moStudio/Elsepin/actions/runs/51297122480) passed four checks for built-in confirmation, common service status and both Direct Wi-Fi outcomes with fixtures. Playback failed twice. One attempt showed reconnection instead of Pause. The next measured 72.3 mph at a 90 mph target over 35 steady writes. The longest write took 0.23 s and confirmations were as much as 2.67 s apart. The pause held at zero displacement. Both timed-stop attempts missed the 12-second arrival window. The movement clock deliberately drops accumulated time after a long stall. Keep the threshold and the pace assertion until the timing is understood on a phone.
- No phone was connected. To check a signed install, keep the working tunnel. Verify that a card opens the active session, the widget loads shared data and a fresh fix appears in Maps after an authorized move. After Stop, check for a new live fix. Never switch providers while a clear is pending.

## Initial audit · Failures and retries

| XCTest method | Latest outcome | Runs in order |
| --- | --- | --- |
| `testDoctorShowsLastAcceptedUpdateOnRelaunch` | Missing | No completed method in the available evidence |
| `testInactiveActivityHandoffCannotStartASession` | Missing | No completed method in the available evidence |
| `testInterruptedRouteWaitsForReview` | Missing | No completed method in the available evidence |
| `testLiveActivityHandoffKeepsSessionAndOpensDetails` | Missing | No completed method in the available evidence |
| `testPendingClearAndRetryStayOnMap` | Missing | No completed method in the available evidence |
| `testLiveStateMapDownloadAndReopen` | Missing | No completed method in the available evidence |
| `testManualSpeedAndReturnToLimits` | Failed | [51240806666](https://github.com/N3moStudio/Elsepin/actions/runs/51240806666) → [51284319507](https://github.com/N3moStudio/Elsepin/actions/runs/51284319507) |
| `testMissingStretchSpeeds` | Passed after failure | [51240806666](https://github.com/N3moStudio/Elsepin/actions/runs/51240806666) |
| `testStartingPointCanDropNewPinAndCancelWithoutChangingRoute` | Passed after failure | [51232626002](https://github.com/N3moStudio/Elsepin/actions/runs/51232626002) → [51234886314](https://github.com/N3moStudio/Elsepin/actions/runs/51234886314) → [51240806666](https://github.com/N3moStudio/Elsepin/actions/runs/51240806666) → [51284319507](https://github.com/N3moStudio/Elsepin/actions/runs/51284319507) |
| `testClashProfileCanBeCancelledWithoutChangingProvider` | Passed after failure | [51234604300](https://github.com/N3moStudio/Elsepin/actions/runs/51234604300) → [51249275277](https://github.com/N3moStudio/Elsepin/actions/runs/51249275277) |
| `testCompactRouteDestinationIsPassiveAndMenuOpensDetails` | Passed after failure | [51240806666](https://github.com/N3moStudio/Elsepin/actions/runs/51240806666) → [51255710412](https://github.com/N3moStudio/Elsepin/actions/runs/51255710412) |
| `testConfirmedRoutePlaybackTracksSelectedPaceAndResume` | Failed | [51267225423](https://github.com/N3moStudio/Elsepin/actions/runs/51267225423) → [51297122480](https://github.com/N3moStudio/Elsepin/actions/runs/51297122480) |
| `testDrawnRouteAndCustomLegSurviveRelaunch` | Passed after failure | [51271380619](https://github.com/N3moStudio/Elsepin/actions/runs/51271380619) |
| `testExtraAndUltraCompactReducePreviewSpacing` | Failed | [51281943835](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) |
| `testFirstLaunchCanDeferSetupAndSaveASearchedPin` | Missing | No completed method in the available evidence |
| `testInterfaceScaleUpdatesLayoutAcrossTabsAndPersists` | Passed after failure | [51266635178](https://github.com/N3moStudio/Elsepin/actions/runs/51266635178) → [51281943835](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) |
| `testLiveAppleCyclingDirections` | Missing | No completed method in the available evidence |
| `testMapAndMovementShowsUndoAndPower` | Passed after failure | [51241091283](https://github.com/N3moStudio/Elsepin/actions/runs/51241091283) |
| `testMinimalMapRetainsActiveRouteStatusPauseAndStopAndRestoresTools` | Failed | [51266635178](https://github.com/N3moStudio/Elsepin/actions/runs/51266635178) → [51281943835](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) |
| `testMinimizeSwitchComesBeforePresetAndAppearanceCardOpensAtOuterEdge` | Failed | [51281943835](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) |
| `testNoAccountWelcomeOpensMapLibraryAndAppearance` | Missing | No completed method in the available evidence |
| `testPausedRouteCanAddAStopAheadAndChangeItsWait` | Passed after failure | [51240806666](https://github.com/N3moStudio/Elsepin/actions/runs/51240806666) → [51255710412](https://github.com/N3moStudio/Elsepin/actions/runs/51255710412) |
| `testRouteRestartsMovementClockAfterTimedStop` | Failed | [51297122480](https://github.com/N3moStudio/Elsepin/actions/runs/51297122480) |
| `testSimulatedPairingStaysOpenFromSettingsAndDoctor` | Passed after failure | [51284348764](https://github.com/N3moStudio/Elsepin/actions/runs/51284348764) |
| `testUndoTeleportRequiresConfirmationAndDoesNotChain` | Passed after failure | [51266635178](https://github.com/N3moStudio/Elsepin/actions/runs/51266635178) → [51281943835](https://github.com/N3moStudio/Elsepin/actions/runs/51281943835) |
| `testWidgetStartingPinOpensWithoutSendingLocation` | Missing | No completed method in the available evidence |
| `testWidgetThemeAndLayoutAreIndependentOfTheApp` | Missing | No completed method in the available evidence |
| `testWireGuardProfileExport` | Failed | [51234604300](https://github.com/N3moStudio/Elsepin/actions/runs/51234604300) → [51249275277](https://github.com/N3moStudio/Elsepin/actions/runs/51249275277) |
| `testLockShortcutsAndLiveProgress` | Missing | No completed method in the available evidence |
| `testCreateMixSwapAndPersist` | Missing | No completed method in the available evidence |
| `testEmptyStateAndCancellation` | Missing | No completed method in the available evidence |
| `testRepairMissingTileKeepsOtherSlotsAndExplainsSharedEdits` | Missing | No completed method in the available evidence |
| `testSavedWidgetRouteHandoff` | Missing | No completed method in the available evidence |

See [native validation](NATIVE-VALIDATION.md) for the test selectors. Actions may expire raw screenshots and logs. Test counts, individual simulator mounts and phone acceptance measure different things.
