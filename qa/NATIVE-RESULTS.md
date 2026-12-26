# Elsepin simulator results · 26 December 2026 UTC

See the [current work](../docs/CURRENT-WORK.md) and [change ledger](../docs/CHANGE-LEDGER.md). Run links record the source used for each check. Test packages require signing and separate phone acceptance.

| Scope | Cases | Latest result for each |
| --- | ---: | --- |
| Original issues across revisions | 18 | 12 first try · 3 on retry · 3 failed |
| Broader review across revisions | 161 | 141 first try · 11 on retry · 9 failed |
| iPhone 17 Pro Max subset | 159 | 139 first try · 11 on retry · 9 failed |

The groups overlap. Counts use the most recent run requested for each test and keep automatic retries separate. A later change can affect a test that passed on earlier code. Native results here are from simulators with disposable data.

Reviewed **2,562 of 2,562 available screenshots**. The run manifests list 31 more without image files. Directly mounted examples account for 30 frames and prove appearance only. Navigation logging observed 57 of 65 tracked locations in source. This measure excludes some sheets, menus and system screens.

## What changed during review

- **Driving speed**. Drag once to keep your target on all driving legs. One tap restores the plan. The action says Restore street speeds when mapped speeds vary within a leg, or Restore leg speeds otherwise. Saved route values stay intact. Use usual speed is a separate reset.
- **Welcome**. A partial drag reveals the previous question. Sliding back cancels it. The simulator measured the position while the finger was down. The ten artwork options are separate and the opening illustration is undecided.
- **Connection Doctor**. The pairing button could sit under the tabs. It now sits beside the diagnosis. The iPhone 17 Pro Max rerun reached pairing from Settings and Doctor and returned from the Home Screen.
- **Playback**. The earlier iPhone 17 trace recorded 89.91 mph for a 90 mph drive, 5.32 seconds without advancing during Pause and 4.18 seconds at a four-second stop. The next move had no jump to catch up. Waiting for a stop and pausing the route are independent actions.
- **Search**. Simulated results verified switching between New York and Boston and canceling or clearing Chicago without losing the route. The live Apple search check is tracked separately.
- **Find a stop → Saved places**. An unstarred nearby pin now appears between its two neighbors. The simulator kept both existing waits, inserted Willow arch for one minute after a single recalculation and restored the original saved trip when the edit was canceled.
- **Privacy & history → Delete all saved pins**. The original iOS 26.2 prompt showed Delete alone. The test could find the warning but could not tap Cancel. The revised prompt requires a visible Cancel next to the confirmation. A separate check covers the history switch and saved-place recovery.
- **Stop timing on iPhone 17 Pro Max**. The simulated drive measured 89.90 mph over 23.66 seconds at a target of 90. Pause held the location. The four-second stop took 4.015 seconds. The next update traveled 21.13 metres in 0.525 seconds without catching up for time spent waiting. The Add stop ahead form fits the six presets and full-size buttons together.
- **Mode & speed on iPhone 17 Pro Max**. Both plans switched to 90 mph for both legs and stayed there after reopening. One tap restored 42 and 51 mph, including the mapped caps where applicable. The separate reset changed 42 to 31 mph on the current planned leg only and preserved the next leg, 25 mph cap and 19 mph gap. A fast Walk drag showed intermediate values and reopened at both 6 and 1 mph. Walk reset returned to 3 mph. These are target checks, distinct from the movement trace.
- **Joystick**. The expanded view followed steering after a pan. A connection loss in Settings on iOS 26.5 blocked the minimized check. Accessibility did not finish launching on retry. Keep that failure even if the separate camera check passes.
- **Preview and route controls**. The title had a tiny tap area. Long destination labels clipped on the map and text was visible behind End route. The changes keep the title reachable with the full destination, remove the duplicate caption for long names and separate the footer from scrolling text.
- **Where to?** The search handled a failed request, cache reuse, switching suggestions and canceling an old search. Screen review found a redundant search button after success. The follow-up keeps the button for Retry and when the field has focus.
- **Save pin**. The first route pin check stalled before launch. Two samples showed notification cleanup blocking the main thread. The keyboard test timed out reading the favorite button before tapping. Both passed on retry. Save, Cancel and Add to Favorites were visible above the keyboard but measured about 42.4 pt high.
- **Return to start**. Both immediate attempts came back to the exact starting point at 5.998 and 5.995 mph. The old check expected a different estimate of 3.3 m/s even though the return planner showed Run at 6 mph. It stopped before the final menu and Stop. The follow-up checks the planner, measures against 2.68224 m/s with a tighter 0.2 m/s tolerance and checks every write in order. The outbound four-second wait lasted 14.42 and 5.10 seconds in these traces. The reason for the extra time is unknown. A simulator diagnostic now records late ticks. The rule against counting a suspension as waiting stays in place.
- **After a delay**. The initial checks found two “Stay here” menus and never selected the 15-second delay. The second planner now has its own title and arrival menu, clear of the destination row. The preview shows the next destination and departure timing before Start route. During travel, the name appears only once.
- **Welcome gestures**. On a 440-point display, the previous and current pages moved together by 73 points and then 273 points on two separate drags. The short drag canceled and the longer one went back, keeping the selected answers. One press of Continue on the comparison page failed to advance. The retry passed, including the saved pin after relaunch. The footer now sits outside the scrolling text. Check the last provider link and full pricing note. The cause of the missed tap remains open.
- **Launch and reminders**. Cloud and session notification cleanup now runs off the main thread in order. Three new local tests exercise a slow cleanup, Stop during a pending addition and retaining the original delivery date. Real iOS delivery still needs a phone.
- **Saved trips**. The eight planner checks passed first try. Drive at 90 mph survived a relaunch on the drawn route, but its Favorites row said Walk. Show the saved legs’ actual mode or Mixed when they differ. A local regression verifies that different speeds in the same mode still show a single mode. Keep path and backing out preserved saved stops and starred or unstarred state.
- **Road limits**. The target and unmapped stretch both changed from 85 to 86 mph. The first two attempts then scrolled down to look for the first leg above the visible area. The revised check scrolls toward that leg, requires Drive at 86 mph and captures the row. The separate live state map check matched 0.20 of 0.40 mi on retry. Its first attempt stalled in notification cleanup before opening Library.
- **Simulated traffic**. The target stayed at 30 mph. Recent speed read 15.1 mph in Heavy traffic and reached 30 mph after turning it off. The mapped switch restored the 30 mph target and 25 mph local limit.
- **Connection**. All four checks passed on iOS 27.2. Built-in VPN and Manage pairing are easier to find. A later change names the status Elsepin VPN so it can be distinguished from another local tunnel. This is a simulated connection, without live pairing.
- **Manual return trip**. The trip held at Riverside Park for 7.14 seconds until Start next route. It began to move 1.87 seconds after the tap. Nineteen confirmed updates showed 6.0 mph.
- **Cancel next route**. Five new confirmations stayed at Riverside Park. The last update came 35.50 seconds after the latest possible end of the 15-second countdown.
- **Skip wait**. Pausing with 43 seconds left and tapping Skip wait kept the location still through two new updates. Movement resumed only on Resume. After arrival, editing 90 to 1 mph survived reopening. One tap on Restore leg speeds brought back 90 mph and the held point stayed still for 30 seconds. The stored trip kept its original 45-second wait.
- **Returning from a loop**. The simulator explained that the destination was also the starting point. Choosing Repeat cleared that warning and showed the new preview. Closing the preview kept the point held. Stop removed it. The next revision increases text contrast and names Stop as it appears on the map.
- **Joystick camera recheck**. Both panel sizes passed on the first attempt. Steering advanced 32.16 metres in each view after a pan, at the tested 335 m zoom and 30° heading. The expanded panel measured 104 points tall. A blue marker showed through Close joystick when minimized. Use the existing map button background there.
- **Pins and search recheck**. Eight of nine passed first try. Save, Cancel and Add to Favorites reached at least 44 pt above the keyboard. The 320 pt wide map kept four lines of expanded address above both actions. The address was faint. It now uses Elsepin’s existing muted color. Retry, cached responses, stable result positions and refocusing a completed search worked.
- **Save pin on a route**. On iOS 27.2 the app displayed a responsive map but did not enable the test session on either attempt. No permission prompt was visible. Neither attempt reached Save pin. Wait until the simulator app is active to request authorization, record its phase and check for late prompts during the same readiness interval. Keep the permission callback and all checks required.
- **Check-in interval**. The menu still showed 1 hour after a tap on 30 minutes. The first test spent about 67 seconds trying to get a hit point for a missing Off item. A late session check reported a 46-second gap in confirmations. The retry applied 30 minutes and kept the original two-hour deadline after reopening. The new test requires Off to be absent, verifies all six options, checks menu closure and retains the single tap and five-second value check. No safety deadline changed.
- **Second route recheck**. All five passed first try. The initial four-second waits lasted 4.64 and 4.56 seconds. The first moving confirmation came 1.04 seconds after arrival or 16.10 seconds after arrival with the 15-second delay. Each return had 64 confirmations at 5.999 or 6.001 mph and ended exactly at the origin. Manual departure, cancel and previewing a loop also passed. The word Summary showed through the second planner footer behind Use this route. Extend the existing backing beneath instructions.
- **Software updates**. Automatic checks bypassed the daily limit. The new controller observes the rolling 24 hours and keeps the manual check available. A local simulated feed checked 100 additional foreground calls and manual refresh. The screen no longer repeats its title or the same failure twice. Verify the normal, update and offline states in the simulator.
- **Stop, Undo and Simple map**. Nine checks passed first try. Cancel on Wi-Fi or cellular kept the session active. A stale confirmation could not stop a replacement route. The simulator played a test fixture, not the private film. In dark mode a held marker showed through the Simple preview title. The cellular restart warning also looked faint. Increase contrast without changing the layout. Undo needs an exact point check because both synthetic pins were named Oak entrance.
- **Simple map bookmark**. After a café search, a centered tap showed the pressed bookmark but no Save pin sheet. Checking the preview had already taken about 18 seconds. The retry passed. Capture the editor before Cancel, require the search to close and the button to be hittable before a single tap. The reason the sheet failed to open is unconfirmed.
- **Live Apple search**. Switching the area from New York to Boston passed on the first follow-up. The Empire State Building result was 6.13 m from the reference point and Fenway Park 23.31 m. Cancel preserved the prepared route. Two Apple suggestions showed the same Empire State Building address. They remain separate because their underlying destinations may differ. The button beneath completed results was removed in a later revision and checked with simulated responses.
- **Safety and Live Activities**. Eleven checks passed first try. Simple tour completed nine steps. Advanced tour failed to read an explanation in time even though the text was visible. The retry completed the tour, replay and Skip. This earlier revision also stalled on notification cleanup at launch. A transition showed Next detached from its card. The revised tour keeps press feedback on the button, explains how to finish saving a bookmark and distinguishes pairing from updates during a session. Check-in and clear prompts now use the same contrast as Settings explanations. The simulator verified the route title and synthetic pairing through on-screen text recognition without retaining pairing pixels.
- **Clearing a session**. An accepted request without a fresh reading, a failed request, a contradictory reading and a retry with the sheet hidden were distinguished. Two screenshots of the retry showed the same final failure. The trace verified the intermediate state. Capture it earlier during the real test interval.
- **Map and appearance**. Of 16 checks, 13 passed first try. The two route checks on a new iOS 27.2 simulator stalled at session permission setup on both attempts. The permission prompt finally appeared during Simple location. It lost the connection after a 24-second gap in updates while XCTest looked for the marker and passed on retry. Simple route completed. Follow up on separate simulators with the same deadlines. Settle the camera before querying the marker and require the original held point after closing an unrelated pin.
- **Map readability**. A retained pin obscured the last-known marker. Hide only a matching unselected pin and preserve deliberate previews. The glass shortcut needed stronger contrast. In the planner a button that centers the map read Start and the finish flag clipped. Say Show start and leave more space above the route on the same map. In Appearance, change Smart to Show on map for the two visibility switches. Keep their original defaults.
- **Stop audio**. The simulator logged an audio activation warning at confirmation in both view modes. No failed Stop accompanied it. Private builds omit the film. Its playback and audio recovery remain phone checks.
- **Library**. All 13 tests passed first try. A slow launch in the older build stalled on reminder cleanup. During travel, the explanation of the lock came after all the saved routes. Import looked available and names were faint. Show the reason above the routes, keep names readable and preserve the Options menu. Distinguish Delete permanently from Restore by using the destructive tint. Confirming permanent removal and restoring selected items worked.
- **GPX and recovery**. All seven tests passed first try. Preview covered the Finish flag. Move the control beside Show start without shrinking the map. The earlier large GPX test checked the count after reopening. Its cancellation check started without an existing route. Both need stronger evidence. The recovery screen also described discarding one copy when it would remove two.
- **Saved shortcuts on the Home Screen**. SpringBoard stayed on Edit Home Screen before the widget picker opened. On retry the gallery showed My widget, Location shortcut, Favorite shortcut and Saved shortcuts. The installed medium widget showed four entries. WidgetCenter registered one more Saved shortcuts widget without starting a session. This does not verify My widget configuration.
- **Arrival recheck**. The loop returned within 0.1 m. The arrival explanation names Stop and stays above it. Repeat still waits for Start route. Closing preview keeps the location held. Confirmed Stop clears it. The separate stop timing test showed Pause at the museum but the first attempt timed out checking its availability. Keep the automatic retry separate.
- **Foreground timing**. On the slow simulator a five-second wait update ran in background mode even with the app visible. The simulator host only forwarded activity to privacy. The revised host forwards scene events to the timed-stop and consecutive-route sessions. Require the first scheduled tick to use one second or two under power constraints. This change does not alter production timing. A slow accessibility query consumed the entire Pause check before it could tap. The retry confirmed no movement during Skip wait, 90→1 mph after arrival and one-tap restoration to 90.
- **Route labels and limits**. Seven of eight passed first try. The saved driving route now says Drive. The Bike-to-Drive editor showed 86 mph after Back and the next Walk leg retained 1.4 mph. Restoring an earlier version preserved the replaced version. The Simple preview hid Route start under the card on a long northbound trip.
- **Provider status**. The settings tests distinguished an inactive built-in VPN from a simulated verified LocalDevVPN. Failed Wi-Fi checks retained the latter, including after an unavailable developer service. The two checklists point to Manage pairing and opening LocalDevVPN from Home.
- **Notifications on iOS 27.2**. The system refused to schedule an active alert twice. The app kept the requested time and offered settings and Save with alerts off. Both recovery buttons measured only 20–21 points in the accessibility tree. Put the existing 44-point frames inside their labels. Keep active scheduling separate from saving a disabled entry.
- **Compact address and joystick**. The four-line address in a 320 pt layout now reads clearly. Close joystick is legible above a marker. On the first try the simulator stalled and the last confirmation was 20.31 seconds old when the app correctly closed the joystick. The retry verified both sizes. No safety threshold changed.
- **Along-route pin follow-up**. Both tries reached Middle cafe and opened Save pin. Both had already lost the session before confirming Save. The overdue checks found gaps of 18.07 and 17.04 seconds and replaced Resume with Reconnect. Neither reached the storage check. This particular search browser is only accessible through a simulator fixture. Check the editor directly, preserve the time limits and require Resume and Stop after saving.
- **Library recheck**. Import visibly dims, the reason appears before the routes and names remain readable. Options stays usable. The first attempt timed out on a permission query. Categories, restoration across categories and deferred load passed first try. Delete permanently still looked black before opening the red confirmation. The page title clipped when Deselect All appeared.
- **Tour and safety**. The repaired guidance stayed with the card. Simple tour completed. Advanced tour needed a retry to reach Settings. The safety paragraphs improved from 3.13 to 5.60 contrast ratio and the check-in deadline from 3.20 to 6.10 in the sampled images. The check-in Stop action removed the session controls.
- **Pending clear**. The simulator adapter forced a crash after its test missed the 12-second callback limit. A separate check took longer to measure Hide than the nine-second reply delay. The new check reads the status and actions together, hit-tests Hide and requires a timely acknowledgment. The real session deadline and the nine-second delayed reply stay unchanged.

## Checks to follow up

Keep first attempts and retries separate. See the corresponding run for the exact failure. Earlier red runs are retained below.
- **[Map contrast & startup · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51943421572)** `testCloseJoystickCameraFollowsDiagonalSteeringAfterPanInBothTrayStates`
- **[Settings · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51910958960)** `testSettingsEnabledRowsAndDividers`
- **[Settings · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51910958960)** `testSettingsEnabledRowsInDarkMode`
- **[Saved places & privacy · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51914275136)** `testAppLockSearchAndCancelDeleteAllSavedPins`
- **[Arrival hint · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51939808763)** `testPausedStopSkipsWaitOnlyAndArrivedDriveKeepsItsPlan`
- **[Adding stops · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51916511229)** `testRouteSearchCoversStartMiddleAndDestination`
- **[Quick tour & warnings · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442)** `testAdvancedTour`
- **[Check-ins & alerts · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51932704994)** `testCheckInAndSafetySettings`
- **[Quick tour & warnings · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442)** `testUnconfirmedClear`
- **[Quick tour & warnings · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442)** `testRetryThenHidePendingClearKeepsMapWarning`
- **[Map contrast & startup · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51943421572)** `testAlongRouteSavePinPreservesRouteAndLocation`
- **[Driving · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51920249412)** `testLiveStateMapDownloadAndReopen`
- **[Welcome & scale · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51920259461)** `testFirstLaunchCanDeferSetupAndSaveASearchedPin`
- **[Active trip & deletion · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51959214820)** `testLibraryCategoriesScrollWithSavedRoutes`
- **[Stop & undo · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51933295168)** `testSimpleMapPreviewDismissAndAdvancedToolsStayOutOfTheWay`
- **[Appearance · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51933310933)** `testDemoActiveTurnInDarkAppearance`
- **[Appearance · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51933310933)** `testSimpleLocation`
- **[Appearance · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51933310933)** `testAdvancedRoute`
- **[Home Screen · failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51933383587)** `testWidgetFromHomeScreenGallery`
- **[Saved modes & connections · failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51937374824)** `testScheduleEditAndCancelReminder`

## Original 18

The speed sweep is case 4. Reset and the two ways to restore a drive are separate checks. Earlier results are included for cases without a newer run.

| # | Action | Attempts | Simulator |
|---:|---|---|---|
| 1 | Joystick follow | [failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51943421572) | iPhone 17 Pro Max 26.5 |
| 2 | Save a pin with keyboard open | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51932694856) | iPhone 17 Pro Max 27.2 |
| 3 | Library still loading | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51959214820) | iPhone 17 Pro Max 26.5 |
| 4 | Fast speed sweeps | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51916524771) | iPhone 17 Pro Max 26.5 |
| 5 | Live cycling directions | [failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | Previous review  |
| 6 | Minimize UI during travel | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51899698877) | Previous review  |
| 7 | SUV, Pause and Stop | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51920176293) | iPhone 17 Pro Max 26.5 |
| 8 | My widget | [failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51905551264) | Previous review  |
| 9 | Reorder shortcuts | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51910958960) | iPhone 17 Pro Max 26.2 |
| 10 | Edit a saved route | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51916511229) | iPhone 17 Pro Max 26.5 |
| 11 | Edit at the 50-route limit | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51916511229) | iPhone 17 Pro Max 26.5 |
| 12 | Refresh a custom address | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51922175209) | iPhone 17 Pro Max 27.2 |
| 13 | Keep search results still | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51932694856) | iPhone 17 Pro Max 27.2 |
| 14 | Search text size | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51932694856) | iPhone 17 Pro Max 27.2 |
| 15 | Saved shortcuts widget | [failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51933383587) | iPhone 17 Pro Max 26.5 |
| 16 | Pan during a route jump | [passed](https://github.com/N3moStudio/Elsepin/actions/runs/51870120942) | Previous review  |
| 17 | Check-in and auto-stop | [failed → passed](https://github.com/N3moStudio/Elsepin/actions/runs/51932704994) | iPhone 17 Pro Max 26.5 |
| 18 | Unconfirmed clear | [failed → failed](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442) | iPhone 17 Pro Max 26.5 |

## Native runs by screen

A repeat after a change has its own row. The image total includes available pictures from failed attempts and all retries.

| Screen | Source | iPhone · iOS | First try | Retry pass | Failed | Other | Reviewed / available | Missing |
|---|---|---|---:|---:|---:|---:|---:|---:|
| [Onboarding](https://github.com/N3moStudio/Elsepin/actions/runs/51908649329) | ac7f28b | 17 · 26.5 | 3 | 0 | 0 | 0 | 10 / 10 | 0 |
| [Drive override](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) | a398c2f | 17 · 26.2 | 3 | 0 | 0 | 0 | 26 / 26 | 0 |
| [Compact speed](https://github.com/N3moStudio/Elsepin/actions/runs/51908911108) | a398c2f | 17 · 26.5 | 3 | 0 | 0 | 0 | 28 / 28 | 0 |
| [Playback](https://github.com/N3moStudio/Elsepin/actions/runs/51910762861) | a398c2f | 17 · 26.2 | 7 | 0 | 0 | 0 | 34 / 34 | 0 |
| [Planning](https://github.com/N3moStudio/Elsepin/actions/runs/51910772996) | a398c2f | 17 · 26.5 | 9 | 0 | 1 | 0 | 167 / 167 | 2 |
| [Settings](https://github.com/N3moStudio/Elsepin/actions/runs/51910958960) | bcbd496 | 17 Pro Max · 26.2 | 3 | 0 | 2 | 0 | 168 / 168 | 4 |
| [Area search](https://github.com/N3moStudio/Elsepin/actions/runs/51911524278) | 9b5e25f | 17 Pro Max · 26.5 | 2 | 0 | 0 | 0 | 14 / 14 | 0 |
| [Live search](https://github.com/N3moStudio/Elsepin/actions/runs/51911532660) | 9b5e25f | 17 Pro Max · 26.5 | 0 | 0 | 1 | 0 | 102 / 102 | 2 |
| [Next route](https://github.com/N3moStudio/Elsepin/actions/runs/51911673991) | 8018e38 | 17 Pro Max · 26.5 | 0 | 0 | 2 | 0 | 151 / 151 | 4 |
| [Pairing](https://github.com/N3moStudio/Elsepin/actions/runs/51911772889) | 8018e38 | 17 Pro Max · 27.2 | 1 | 0 | 1 | 0 | 134 / 134 | 0 |
| [Saved places & privacy](https://github.com/N3moStudio/Elsepin/actions/runs/51914275136) | f12c2a6 | 17 Pro Max · 26.2 | 1 | 0 | 1 | 0 | 69 / 69 | 2 |
| [Legs & paths](https://github.com/N3moStudio/Elsepin/actions/runs/51914284123) | f12c2a6 | 17 Pro Max · 26.5 | 8 | 0 | 0 | 0 | 30 / 30 | 0 |
| [Departure controls](https://github.com/N3moStudio/Elsepin/actions/runs/51915390896) | d159896 | 17 Pro Max · 26.5 | 3 | 0 | 0 | 0 | 27 / 27 | 0 |
| [Pairing recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51916303989) | 84b3043 | 17 Pro Max · 27.2 | 1 | 0 | 0 | 0 | 6 / 6 | 0 |
| [Adding stops](https://github.com/N3moStudio/Elsepin/actions/runs/51916511229) | 8f2e78d | 17 Pro Max · 26.5 | 8 | 1 | 0 | 0 | 74 / 74 | 1 |
| [Speed & reset](https://github.com/N3moStudio/Elsepin/actions/runs/51916524771) | 8f2e78d | 17 Pro Max · 26.5 | 6 | 0 | 1 | 0 | 118 / 118 | 2 |
| [Helpers](https://github.com/N3moStudio/Elsepin/actions/runs/51917991386) | 8f2e78d | 17 Pro Max · 27.2 | 10 | 0 | 0 | 0 | 25 / 25 | 0 |
| [Session safety](https://github.com/N3moStudio/Elsepin/actions/runs/51918005336) | 8f2e78d | 17 Pro Max · 27.2 | 11 | 1 | 0 | 0 | 60 / 60 | 0 |
| [Place search](https://github.com/N3moStudio/Elsepin/actions/runs/51920167720) | 8f2e78d | 17 Pro Max · 27.2 | 10 | 2 | 0 | 0 | 61 / 61 | 0 |
| [Movement](https://github.com/N3moStudio/Elsepin/actions/runs/51920176293) | 8f2e78d | 17 Pro Max · 26.5 | 7 | 0 | 0 | 0 | 35 / 35 | 0 |
| [Driving](https://github.com/N3moStudio/Elsepin/actions/runs/51920249412) | 8f2e78d | 17 Pro Max · 27.2 | 13 | 1 | 1 | 0 | 212 / 212 | 0 |
| [Welcome & scale](https://github.com/N3moStudio/Elsepin/actions/runs/51920259461) | 8f2e78d | 17 Pro Max · 26.5 | 9 | 1 | 0 | 0 | 104 / 104 | 1 |
| [Live search recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51920334596) | d8516f9 | 17 Pro Max · 27.2 | 1 | 0 | 0 | 0 | 11 / 11 | 0 |
| [Library](https://github.com/N3moStudio/Elsepin/actions/runs/51922175209) | 4fb9827 | 17 Pro Max · 27.2 | 13 | 0 | 0 | 0 | 31 / 31 | 0 |
| [Connection recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51922374449) | 608f5b6 | 17 Pro Max · 27.2 | 4 | 0 | 0 | 0 | 14 / 14 | 0 |
| [Closed loop](https://github.com/N3moStudio/Elsepin/actions/runs/51923636712) | e307bd2 | 17 Pro Max · 26.5 | 1 | 0 | 0 | 0 | 7 / 7 | 0 |
| [Joystick camera](https://github.com/N3moStudio/Elsepin/actions/runs/51930898989) | 94104ba | 17 Pro Max · 26.5 | 1 | 0 | 0 | 0 | 10 / 10 | 0 |
| [Pins & search](https://github.com/N3moStudio/Elsepin/actions/runs/51932694856) | f15f310 | 17 Pro Max · 27.2 | 8 | 0 | 1 | 0 | 63 / 63 | 0 |
| [Check-ins & alerts](https://github.com/N3moStudio/Elsepin/actions/runs/51932704994) | f15f310 | 17 Pro Max · 26.5 | 4 | 1 | 0 | 0 | 70 / 70 | 1 |
| [Second trip](https://github.com/N3moStudio/Elsepin/actions/runs/51933009305) | 7685b38 | 17 Pro Max · 26.5 | 5 | 0 | 0 | 0 | 48 / 48 | 0 |
| [Stop & undo](https://github.com/N3moStudio/Elsepin/actions/runs/51933295168) | fc0be48 | 17 Pro Max · 26.2 | 9 | 1 | 0 | 0 | 72 / 72 | 1 |
| [Appearance](https://github.com/N3moStudio/Elsepin/actions/runs/51933310933) | fc0be48 | 17 Pro Max · 27.2 | 13 | 1 | 2 | 0 | 149 / 149 | 0 |
| [GPX](https://github.com/N3moStudio/Elsepin/actions/runs/51933327356) | fc0be48 | 17 Pro Max · 26.2 | 7 | 0 | 0 | 0 | 14 / 14 | 0 |
| [Home Screen](https://github.com/N3moStudio/Elsepin/actions/runs/51933383587) | fc0be48 | 17 Pro Max · 26.5 | 0 | 1 | 0 | 0 | 34 / 34 | 1 |
| [Saved modes & connections](https://github.com/N3moStudio/Elsepin/actions/runs/51937374824) | 96200de | 17 Pro Max · 27.2 | 7 | 0 | 1 | 0 | 113 / 113 | 0 |
| [Arrival hint](https://github.com/N3moStudio/Elsepin/actions/runs/51939808763) | 72a413c | 17 Pro Max · 26.5 | 1 | 1 | 0 | 0 | 42 / 42 | 1 |
| [Map contrast & startup](https://github.com/N3moStudio/Elsepin/actions/runs/51943421572) | f3a2467 | 17 Pro Max · 26.5 | 1 | 1 | 1 | 0 | 91 / 91 | 3 |
| [Quick tour & warnings](https://github.com/N3moStudio/Elsepin/actions/runs/51955368442) | ec3258a | 17 Pro Max · 26.5 | 3 | 1 | 2 | 0 | 120 / 120 | 5 |
| [Active trip & deletion](https://github.com/N3moStudio/Elsepin/actions/runs/51959214820) | 84004dd | 17 Pro Max · 26.5 | 3 | 1 | 0 | 0 | 18 / 18 | 1 |

## Runner availability

The following simulator jobs never acquired a Mac. No simulator step ran and no test attempt was counted. Each request was resubmitted separately.

- [sheets · macos-26](https://github.com/N3moStudio/Elsepin/actions/runs/51910972999) at bcbd496 requested 5 tests.
- [personal](https://github.com/N3moStudio/Elsepin/actions/runs/51911175638) had a cancelled simulator job without steps or logs. The original job was requested again.
- [seconds · macos-15](https://github.com/N3moStudio/Elsepin/actions/runs/51915382110) at d159896 requested 2 tests.
- [settings · macos-26](https://github.com/N3moStudio/Elsepin/actions/runs/51915991412) at 325b7d5 requested 4 tests.

## What the evidence cannot establish

These tests use standard system text. Keep the accepted, clearly labeled walking route when cycling is unavailable. The separate live cycling diagnostic still requires real cycling directions.

On a signed iPhone check pairing and real location updates, Stop and clear, extension permissions and storage, lock and background behavior, physical touch, battery use and long runs. No simulator screenshot can confirm these.

Tracked screen locations with no navigation record in this pass are listed below. A missing navigation record can also mean the validation build used a different path.

- title · `Elsepin/Features/Routes/PathEditorSheet.swift:79`
- title · `Elsepin/Features/Routes/RouteStopSearchSheet.swift:61`
- "Review import" · `Elsepin/Features/Settings/BackupImportReviewView.swift:35`
- "Connect Windows helper" · `Elsepin/Features/Settings/ConnectionDetailsView.swift:139`
- "Review your report" · `Elsepin/Features/Settings/ProblemReportView.swift:83`
- "Edit place" · `Elsepin/Features/Settings/SavedPlaceEditorSheet.swift:90`
- "Mark this moment" · `Elsepin/Features/Settings/SessionTimelineView.swift:63`
- "Test result" · `Elsepin/Features/Settings/TripToolsViews.swift:174`

---

# Elsepin simulator results · build 148

**16 of the 18 original cases passed across revisions. On the latest completed check for each, 15 passed first try and 1 passed on retry. My widget and live cycling failed.** The speed sweep belongs to the original 18. Reset and the additional Drive and onboarding scenarios are separate. This focused review tested changed actions with standard text and disposable simulator data. See the earlier reviews for the remainder of the original 18.

[Interactive Back](https://github.com/N3moStudio/Elsepin/commit/ac7f28b) · [Build 148](https://github.com/N3moStudio/Elsepin/commit/a398c2f)

- **During a drive → ⋯ → Mode & speed.** The new street and leg cases and the existing planner-to-drive check passed first try. The edited target covered both driving legs until one tap restored the original route, targets, mapped limits and custom stretch. One fixture included two different limits before the first stop. Another had no mapped limits. A third had one constant mapped limit.

- **Compact Mode & speed.** The iPhone 17 showed the Walk sheet in 310 pt and joystick in 263 pt, measured from the navigation bar to the bottom. The Walk adjustment and reset controls measured 46 pt high. The slider held 3.6 mph at release through 20 late updates. Both sweeps reached and reopened at 6.0 and 1.0 mph. Walk reset to 3 and Drive to 31 mph. The first joystick attempt passed in both layouts.
- **Drive wording.** Before the first edit the live slider was labeled “Speed for this leg” while the note said edits affect all driving legs. The next revision uses “Driving speed” and shows the active target in Route details. The planner retains the original choices.
- **Welcome → Back.** All three tests passed first try. The simulator recorded the page positions while the finger was down. A short drag revealed 69 pt and canceled. A longer drag revealed 248 pt and went back. Previous choices stayed selected. Check status icon contrast on the first page and verify mid-drag reversal on a signed phone.

## Focused results

The links show every recorded attempt, in order. Scores follow the [screen review rubric](REVIEW.md) for next action, meaning, consistency, reachability and recovery. A missing frame is unverified. The private comparison viewer uses the same case numbers.

| Case | Task | Native attempts | Frames | Review | Evidence |
| --- | --- | --- | --- | --- | --- |
| 29 | Restore street speeds | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) | 9/9 | 2/2/2/2/2 · pass | The first leg has 25 and 29 mph limits. Plus and minus returned the target to 42 without cancelling the override. After the drag, both driving legs used 90 and the sheet reopened at 90. Tapping Restore street speeds once restored 42, 51, both limits, the 19 mph gap and the same stop. |
| 30 | Restore leg speeds | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) | 9/9 | 2/2/2/2/2 · pass | Without mapped limits, Restore leg speeds appeared on edit. The 90 mph target covered both driving legs and survived reopening. One tap restored 42 and 51, the stop and the original route. Stop remained reachable after closing. |
| 31 | Follow mapped limits | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) | 8/8 | 2/2/2/2/2 · pass | On the constant-limit route, the planner set a manual target of 31 and the running trip accepted 32. One tap on Restore leg speeds restored the planned 30 mph and the 25 mph limit on the map. |
| 4 | Fast speed sweeps | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908911108) | 7/7 | 2/2/2/2/2 · pass | The target held at 3.6 mph after lift despite 20 delayed updates. Both sweeps moved in order. The high end held through 16 more late updates. Reopening showed exactly 6.0 and 1.0 mph. |
| 19 | Use usual speed | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908911108) | 11/11 | 2/1/2/2/2 · pass | Walk reset from 4 to 3 and Drive from 42 to the usual 31. Both persisted after reopening. The 25 mph cap, next target of 51 and 19 mph stretch survived. On Drive the label incorrectly implied a single-leg edit. This was corrected in the next revision. |
| 1 | Joystick follow | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908911108) | 10/10 | 2/2/2/2/2 · pass | The speed sheet measured 263 pt from the navigation bar to the bottom. The tray returned at 104 pt. After panning about 35.2 m, diagonal steering restored follow in both layouts. |
| 27 | Drag Back partway | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908649329) | 7/7 | 2/2/2/2/2 · pass | A short drag revealed 69 pt of the previous question and settled back on Map. A longer drag revealed 248 pt and went back to Ease of use. Both pages moved together during the hold. The controls stayed fixed. Advanced survived both returns, including Back from comparison. |
| 26 | Welcome edge swipe | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908649329) | 2/2 | 2/2/1/2/2 · pass | Back returned through the questions to Welcome. Testing it out was still selected after reopening. In frame 1 the status icons are dark against the dark photo. Check their contrast again on the Pro Max. |
| 28 | Multiple answers | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51908649329) | 1/1 | ?/2/?/2/2 · open | The native test selected multiple answers, backed out and checked the retained choices. The only exported frame shows the next Map question with Simple selected. The earlier choices need a picture. |

Reviewed 64 of 64 listed screenshots in order, including failed attempts where present.

## Package and phone checks

The [build 148 workflow](https://github.com/N3moStudio/Elsepin/actions/runs/51908952899) used app source a398c2f at packaging revision 09c3696. The [Mac route job](https://github.com/N3moStudio/Elsepin/actions/runs/51908901778) passed all 1,011 Swift tests. The local portable subset passed 991 tests and the script suite passed 179. The build and the private Drive copy had the same SHA-256. The generated project matched the committed one. Verified the app, both extensions, expected bundle identifiers, Metal shader and 13 icon choices. The app, Share extension and widget extension require device signing. Real touch feel, VoiceOver, pairing, signed widgets and sustained movement on an iPhone remain unverified. The private Stop film is absent.

---

# Elsepin simulator results · builds 146 and 147

**13 of 18 original tests passed on the first attempt of their latest completed check. Three passed on retry. My widget and live cycling failed.** Reset is a separate check. The first 18 cases include the speed sweep. This report combines the latest completed run for each case on the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). The earlier review below covers all 18. This follow-up exercised the affected cases and supporting flows. It did not repeat the entire suite on build 147.

## What changed

- **Map → ⋯ → Mode & speed.** Build 146 followed the distance from the initial grab. Its first forward drag was cancelled before movement. The retry moved from 3.8 to 4.8 to 6.0 mph and back through 4.8 to 1.0. Both attempts exposed a different fault. After an interior lift at 3.6 mph the finger stayed at 117 pt while the target rose to 3.8. Build 147 holds the last accepted speed until a new adjustment. The check also compares the release with the final value, records late changes, and uses the same frame for both gesture coordinates. The first speed attempt timed out waiting for Resume before the slider opened. On retry the target held 3.6 mph through five late updates. Both drags moved in order. The upper target held through 19 late updates. Reopening showed 6.0 and 1.0 mph.
- **Use usual speed.** Reset passed first try in both builds. Walk returned from 4 to 3 mph and Drive from 42 to the custom 31 mph. The 25 mph cap, next leg at 51 mph and 19 mph gap stayed intact.
- **Plan a route → Add stop.** The planner checks existing alternatives of the same type against the unchanged 25 m join limit. The live unsaved trip saved exactly once. A separate forced disconnection placed the warning above the stop and wait time. Restore returned to the prior route. Changing an unavailable Walk leg to Drive restored its preview without starting travel. The live run did not exercise every alternative.
- **Map → Joystick.** Follow stayed on after reopening Camera. The first joystick attempt showed a lost simulated connection after closing Mode & speed. On retry, diagonal steering restored follow after a 35.2 m pan in both layouts. During the first attempt a five-second lookup for the joystick took over a minute. The failure capture showed Connection lost with Reconnect and Stop in place of the pad. We cannot establish when the simulated link dropped or why. The connection safety deadline and test assertion are unchanged. The expanded tray remains 104 pt and the collapsed controls take 82 pt with Ultra compact, the default shortcut and standard text.
- **Home Screen → Elsepin → My widget.** The first Add registered one widget and rendered its setup instructions. After the test terminated the host, SpringBoard left the Edit Widget menu open. The retry added another icon but the reported count stayed at one. The recheck returns Home normally, requires the menu to dismiss, and relaunches the host after editing. It still requires exactly one new installation after both Add and Edit. In both attempts the menu dismissed and the editor showed Weekend. The Home Screen reverted to setup instructions. Cedar Point never appeared, so the post-edit count and confirmation path remain unverified.
- **Cycling.** A clearly labeled walking fallback is approved. The unchanged [live test](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) still requires real bicycle steps. Its two failed attempts count as one failed case. We did not repeat it.

## Follow-up evidence

[Build 146 source](https://github.com/N3moStudio/Elsepin/commit/1b1b44e) · [Build 147 source and speed tests](https://github.com/N3moStudio/Elsepin/commit/a1a0c9c) · [widget test only](https://github.com/N3moStudio/Elsepin/commit/15f79c6). Results show every attempt for each selector. The frame counts are available over listed for the first run and the focused recheck. Scores follow the [review rubric](REVIEW.md) in order of next action, meaning, consistency, reachability and recovery. The camera, route and recovery checks after case 19 are additional scenarios. Cases 21 and 22 in the local viewer show the earlier tray review.

| Case | Action | Build 146 | Focused recheck | Frames | Review | What we saw |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Joystick follow | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899698877) | — | 36/37 | 2/2/1/?/2 · open | The first attempt lost the simulated connection after leaving Mode & speed. Reconnect and Stop replaced the pad. On retry the 104 pt tray had five 44 pt controls and a 92 pt pad. After each 35.2 m pan, steering restored follow in both layouts. The connection failure is unresolved. |
| 4 | Fast speed sweeps | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899663847) | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51901948409) | 60/61 · 19/20 | 2/2/2/2/2 · pass | The first attempt timed out before the paused route was ready. On retry, releasing at 3.6 mph held through five late updates. Both drags moved in order and the sheet reopened at 6.0 and 1.0 mph. Physical touch feel is unverified. |
| 6 | Minimize UI during travel | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899698877) | — | 4/4 | 2/2/1/2/2 · pass | Minimize UI switched on and off with one press each. The active route, Pause and Stop stayed available. Restoring the tools and stopping the session returned to the map. Map detail shows through the controls. |
| 8 | My widget | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51899673058) | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51905551264) | 133/135 · 147/149 | 2/1/2/2/0 · blocked | My widget registered once per Add. The editor showed Weekend twice, but the Home Screen still showed setup instructions both times. No Cedar Point action appeared. The post-edit count and confirmation path were never reached. |
| 10 | Edit a saved route | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899686384) | — | 7/7 | 2/2/2/2/2 · pass | The existing route retained its ID, folder, star and 1.4 mph setting with the added stop. The confirmation stayed visible above Show route. Cancel left the editor usable. |
| 15 | Saved shortcuts widget | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899711139) | — | 34/35 | 2/2/2/2/2 · pass | Home Screen editing did not open on the first attempt. On retry, one Saved shortcuts widget appeared with Oak Terrace, Riverside Walk, East Gate and Cedar Point. WidgetCenter reported one new widget. Travel stayed off. |
| 19 | Use usual speed | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899663847) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51901948409) | 11/11 · 11/11 | 2/2/2/2/2 · pass | Reset passed first try in both builds. Walk returned from 4 to 3 mph and Drive from 42 to the custom 31 mph. The 25 mph cap, next leg at 51 mph and 19 mph gap stayed intact. |
| 20 | Save a new trip | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899686384) | — | 7/7 | 2/2/2/2/2 · pass | The live directions request succeeded. Save route created exactly one new trip, the original record stayed unchanged and the confirmation appeared above Show route. Case 23 checks the earlier warning separately. |
| 23 | Restore a disconnected route | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899686384) | — | 6/6 | 2/2/2/2/2 · pass | A forced directions error in the simulator left the warning, Dropped pin, the wait time and both recovery controls readable. Restore removed the new stop and restored Show route. Cancel returned to the map without changing the saved library. |
| 24 | Recover from unavailable walking directions | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899686384) | — | 4/4 | 2/2/2/2/2 · pass | When walking directions were unavailable, Mode & speed stayed accessible. Selecting Drive brought the preview back, removed Retry directions and left movement off. |
| 25 | Reopen Camera settings | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51899698877) | — | 2/2 | 2/2/1/2/2 · pass | Follow and orientation was off initially. It stayed on when Camera closed and reopened, including during joystick travel. The main map remained reachable. The validation banner partly covers the title. |

We inspected 481 of 489 listed screenshots, including automatic retries. Missing frames remain unverified in case 1 in 51899698877 (26) · case 4 in 51899663847 (52) · case 4 in 51901948409 (11) · case 8 in 51899673058 (64, 133) · case 8 in 51905551264 (74, 149) · case 15 in 51899711139 (20).

GitHub [canceled the original widget job](https://github.com/N3moStudio/Elsepin/actions/runs/51902390767) after 28 minutes without a Mac. No simulator step ran. The [replacement job](https://github.com/N3moStudio/Elsepin/actions/runs/51905551264) uses the same source and selector on macOS 26.

## Test packages and limits

The [build 146 run](https://github.com/N3moStudio/Elsepin/actions/runs/51900494972) replaced a [stalled checkout](https://github.com/N3moStudio/Elsepin/actions/runs/51899690727) before it ran any tests. The [build 147 run](https://github.com/N3moStudio/Elsepin/actions/runs/51901985399) passed all 1,007 Swift tests and packaged the reviewed app with Xcode 26.6 and the iOS 26.5 SDK. Both packages were verified and delivered privately. The public release remains unchanged. The app and both extensions (widgets and Live Activities, and Share) still require device signing. No private Stop movie was available. These runs cannot verify phone installation, sustained movement, pairing, signed widget access or physical touch feel. The simulator used disposable data and standard system text. Device checks for keyboard input and VoiceOver remain open.

## Previous review after build 145

**14 of 18 passed on the first attempt of their latest check.** Two passed only on retry (the fast slider sweep and the joystick camera check). Two failed (live cycling and My widget). Reset passed separately on both revisions. An additional unsaved-trip check failed before Save. These results span revisions on [the route review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). All 18 original cases ran.

The first pass had 12 clean passes, one pass on retry and five failures. We reviewed the captures, made one batch of changes and retested nine original cases plus reset. That brought the count to 15 clean passes, one pass on retry and two failures. The other nine retain their first-pass results. The separate joystick layout review added a retry to case 1. Its row includes both subsequent runs in order.

The [18 original cases](failures.csv) span earlier revisions. The fast sweep is case 4. Reset is a separate check in row 19. The first pass used [8b9e618](https://github.com/N3moStudio/Elsepin/commit/8b9e6188d876d2b9ce956c6cd6234c0ed1d54eb5). The focused recheck used [7bc48bc](https://github.com/N3moStudio/Elsepin/commit/7bc48bcda951f4f07e87d96d968931e095a3d41f). The replacement job for the custom widget ran at [cb93be0](https://github.com/N3moStudio/Elsepin/commit/cb93be03fe70dd698f0013a191aaaceb681f94dd) with the same widget code and test. See below for the separate joystick layout request on that revision. Each result links to the run for that selector. A workflow can fail because a different selector failed. The two columns show every XCTest attempt, including automatic retries. A dash means the case was outside the focused recheck.

### Test results and visual review

Frames are available images over the number in the XCTest manifest for each pass. Missing files remain unverified. The [manual review](REVIEW.md) scores next action, meaning, visual consistency, reachability and recovery from 0 to 2 each. A question mark means that dimension remains open. The scores cover the latest reviewed frames and the exercised actions only. Pass requires 9/10 or more with no unknowns or blockers. A test result alone cannot certify a screen.

| # | Scenario | First pass | Recheck | Frames, first · recheck | Scores | Observation |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Joystick follow | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51877238958) · [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51883432336) · [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51889220211) | 62/64 · 7/7 + 8/8 + 66/67 | 2/2/1/?/2 · open | The expanded tray shrank from 202 to 104 pt with a 92 pt pad and five separate 44 pt controls. After a 35.2 m pan, steering restored follow. The final run timed out checking the Follow switch even though it appeared on. The retry passed both layouts. |
| 2 | Save a pin with keyboard open | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 5/5 · — | 2/2/2/2/2 · pass | The keyboard leaves Save, Cancel and Favorite in reach. Cancel and swipe discarded the draft. After saving, the pin reported Edit pin and Favorited. |
| 3 | Library still loading | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 3/3 · — | 2/2/1/2/2 · pass | The widget settings row opened. While routes loaded, writes were blocked. Riverside walk and My widgets returned intact. The validation overlay covers part of the heading. |
| 4 | Fast speed sweeps | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51870036632) | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51877221770) | 140/142 · 78/79 | 2/2/2/0/2 · blocked | Both recheck attempts reached and reopened at 6.0 and 1.0 mph. During the first reverse drag the speed rose from 3.4 to 4.3 mph before lift. Only the retry passed the full test. The intermittent reversal is unresolved. |
| 5 | Live cycling directions | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | — | 14/16 · — | ?/2/?/?/? · open | Both attempts showed walking for New York and Irvine. Separate live cycling requests, including a departure time, returned no bike steps. These diagnostic screens cannot establish ride routing. |
| 6 | Minimize UI during travel | [fail → pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51877238958) | 27/28 · 4/4 | 2/2/1/2/2 · pass | One press on the switch thumb turned Minimize UI on. Pause and Stop remained available, tools returned and Stop ended travel. The map shows through the Stop tint. |
| 7 | SUV, Pause and Stop | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 8/8 · — | 2/2/1/2/2 · pass | The selected SUV remained on the map while moving, paused at 0.0 mph and resumed at 3.0 mph. Stop cleared the session. Map text shows through the controls. |
| 8 | My widget | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51870104484) | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51884416303) | 176/178 · 82/84 | 2/2/2/0/? · blocked | The first run showed Weekend and Cedar Point on Home, but WidgetCenter reported two additions after Edit. On recheck the simulated Home Screen restarted after Add Widget. The retry showed a blank widget. Registration and editing remain unverified. |
| 9 | Reorder shortcuts | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 7/7 · — | 2/2/2/2/2 · pass | The real reorder handle moved Joystick below Speed. The order survived Done and relaunch. Swipe removal left the final shortcut in place. |
| 10 | Edit a saved route | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) | 7/7 · 7/7 | 2/2/2/2/2 · pass | The edited trip kept its ID, star, folder, 1.4 mph speed and added stop after relaunch. The success message stayed above Show route. The first test setup had changed the speed to 3 mph. |
| 11 | Edit at the 50-route limit | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) | 7/7 · 7/7 | 2/2/2/2/2 · pass | At 50 routes, the edit kept the original ID and 1.4 mph speed. All 49 other records survived unchanged. The confirmation remained visible after Save. |
| 12 | Refresh a custom address | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | — | 5/5 · — | 2/2/2/2/2 · pass | Opening the disclosure showed 12 Main Street. After editing the stale record, both saved and recent data were refreshed. The neighboring pin remained unchanged. |
| 13 | Keep search results still | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) | 6/6 · 6/6 | 2/2/2/2/2 · pass | The café stayed within two points during lookup on both runs. The second selection replaced the first. Show pin opened a preview without starting movement. |
| 14 | Search text size | [fail → fail](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) | 68/70 · 9/9 | 2/2/2/2/2 · pass | Show pin, Plan route and Save pin measured 46.1 pt high at both Standard and Small, up from 42.25 pt. Smaller text reduced the result label height. Dismissal returned to search and then to the map. |
| 15 | Saved shortcuts widget | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870093839) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51877275377) | 15/15 · 15/15 | 2/2/2/2/2 · pass | Both runs added one Saved shortcuts widget. Oak Terrace, Riverside Walk, East Gate and Cedar Point appeared on Home. WidgetCenter confirmed the count rose from zero to one. Travel stayed off. |
| 16 | Pan during a route jump | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870120942) | — | 3/3 · — | 2/2/1/2/2 · pass | A real map pan moved the camera while the jump was pending. The camera stayed at 161 m and zoom 1,050 after acknowledgement, while accepted progress advanced from 4 to 1,529 m. |
| 17 | Check-in and auto-stop | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 8/8 · — | 2/2/2/2/2 · pass | After choosing 2 hours and 30 minutes, reopening preserved both choices and the same 1:43 AM deadline. |
| 18 | Unconfirmed clear | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870078183) | — | 3/3 · — | 2/2/2/2/2 · pass | Hide was accessible while the simulated clear was pending. The failure sheet offered Retry clear and the map retained that action after Done. Neither Hide nor Retry was tapped. |
| 19 | Use usual speed | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51870036632) | [pass](https://github.com/N3moStudio/Elsepin/actions/runs/51877221770) | 11/11 · 11/11 | 2/2/2/2/2 · pass | Both runs restored Walk from 4 to 3 mph and Drive from 42 to the custom 31 mph. The 25 mph cap, second leg at 51 mph and 19 mph gap remained intact. |

### Supporting checks

- The [first speed run](https://github.com/N3moStudio/Elsepin/actions/runs/51870036632) recorded 1.3 and 2.9 mph after lifting at the minimum. The [recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51877221770) recorded 6.0, 3.4, 4.1, 4.3 and 1.0 mph on the first reverse sweep. Its retry recorded 6.0, 5.7, 3.5, 2.8, 1.9, 1.8 and 1.0 mph. The final target survived reopening both times. Reset passed separately on the first attempt in each run.
- The [first routes run](https://github.com/N3moStudio/Elsepin/actions/runs/51870063125) also passed the unstarred and unsaved trip cases, cancellation and interrupted search. Reviewing the screens exposed a saved-speed mismatch in the test setup and a success message behind the footer. The focused checks open the saved planner, assert the speed and check the confirmation above Show route.
- The [route seek suite](https://github.com/N3moStudio/Elsepin/actions/runs/51870120942) passed the original pending-pan case and seven related checks. A separate backward jump twice failed to launch the app before exercising the action. The [turn recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51877285596) passed all four on the first attempt, including that jump, failed jump, distance in both views and review before a turn. The backward jump has log evidence only.
- GitHub cancelled the [unassigned route job](https://github.com/N3moStudio/Elsepin/actions/runs/51877254621) before any simulator steps ran. The [Intel runner](https://github.com/N3moStudio/Elsepin/actions/runs/51881740417) used the same commit and eight selectors.
- After more than an hour without a runner, we cancelled the [queued My widget job](https://github.com/N3moStudio/Elsepin/actions/runs/51877264849) before its first simulator step. The [new job](https://github.com/N3moStudio/Elsepin/actions/runs/51884416303) kept the widget implementation and test unchanged.
- The [full macOS Swift package](https://github.com/N3moStudio/Elsepin/actions/runs/51877285596/job/160388113214) passed 1,005 tests at `7bc48bc`. The local script suite passed 179 tests. The historical selection stays locked. The same direction, speed, size and state assertions still apply.
- Seven of eight route checks passed first try on iOS 26.5. The unstarred trip kept its 1.4 mph speed and remained unstarred. First launch and separating Add stop from Save pin passed too. On the unsaved trip, the first attempt timed out while the Hold location and add stop button was visible in the final capture. The second reached a directions error at Dropped pin. The warning overlapped the stop and wait rows and Save route was unavailable. Neither attempt reached Save, so the new trip, its confirmation and reopening remain unverified on the recheck. Frames 29 and 90 are missing.
- Both custom widget attempts on iOS 26.5 logged interrupted connections to SpringBoard after Add Widget. The first lost its snapshot connection. The second timed out waiting for a hittable installed widget. The Home Screen process restarted and logged a reset of its icon state. The cause is unknown. The gallery preview alone cannot verify an installation. Neither attempt reached the new registration checks. This does not establish whether the original discrepancy is in the app, WidgetKit or the test environment.
- For the original set plus reset, the first pass provided 575 of 586 listed images. The focused recheck provided 226 of 229. Missing attachments stay unverified. The counts exclude the subsequent tray work and the supporting tests.

### Joystick size feedback

After comparing the original expanded tray with the minimized view, the owner asked to save map space even when expanded. These are separate checks of that new request.

- On the [earlier map recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51877238958), the expanded panel measured 370 × 202 pt in Ultra compact. The [two-row version](https://github.com/N3moStudio/Elsepin/actions/runs/51883432336) at `cb93be0` measured 370 × 104 pt. Mode and speed share the first row. Stop, Joystick and the collapse button share the second. Each hit area was at least 44 pt high and separate from the 92 pt pad. The earlier run used iOS 26.2 and the new run used 26.5, both on simulated iPhone 17.
- All three tests passed on the first attempt. The 15 captures showed a problem the height check missed. The bar collapsed, but the separate 82 pt pad above it took more vertical space than the expanded panel. The follow camera reserves that whole area. We added a check for the combined height and kept the press on the upper ring.
- The [final tray check](https://github.com/N3moStudio/Elsepin/actions/runs/51889220211) at [3764bbc](https://github.com/N3moStudio/Elsepin/commit/3764bbc2fbf02f1c8573cf90a5e34928d4cf30e2) measured 370 × 104 pt expanded and 357 × 82 pt collapsed. An 82 pt pad now sits beside the 262 × 52 pt bar, reducing the combined height from 136 to 82 pt. The collapse and prepared route cases passed first try. Reopening, moving the simulated position with the pad, cancelling Stop, confirming Stop and discarding the route preview worked.
- The first camera attempt passed expanded steering, then timed out checking **Settings → Minimize UI → Camera → Follow and orientation**. The switch appears on in the next available capture. Camera frame 57 is missing, leaving 73 of 74 images across the three cases. The retry passed, including both 35.2 m pans. This leaves the switch timing open. The separate Minimize UI state and the collapsed joystick bar are different layouts.
- These measurements cover Ultra compact with the default Joystick shortcut and standard text on a simulated iPhone 17. The tests tapped the chevron. Dragging the tray, additional shortcut configurations, enlarged text and physical devices remain unverified.

### Open questions in that review

- **Speed and Follow.** Compare each reverse-drag sample with the thumb position and the speed accepted by the model. Check the Follow switch value at the timeout and after reopening settings. Preserve the monotonic movement and switch assertions.
- **Live cycling.** Verify a real bicycle route with cycling steps. A fallback to walking does not qualify.
- **My widget.** Compare the configuration identifiers immediately before Add, after Add and after Edit on a stable Home Screen. A successful gallery preview or a working Saved shortcuts widget cannot settle the duplicate count.
- **Unsaved trip.** Check the failed directions state with the same stop, keep its warning clear of the rows and verify exactly one saved record after recovery.

### Scope of the earlier review

Apple simulator tests used disposable data and standard system text. The search test also checked the app’s own size settings. Home Screen checks used distinct simulators. These runs did not validate a signed phone, real pairing, device power use or production widget entitlements. That earlier review did not produce an IPA.

See [the review procedure](../docs/SCREEN-REVIEW.md) to inspect the original captures. The linked Actions runs retain the evidence archives for seven days. Record the case, run, frame, expected action and observed result with any feedback.
