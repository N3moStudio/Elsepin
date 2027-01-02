# Current work

## Studio DESIGN-001 · native review

On `codex/studio-design001`, Library → Routes → Switch covers inspection, editing, travel to the start, eligible joins, independent stop waits and two-leg previews. Appearance → Stop & Pause buttons controls the live pair. The review starts at `0e4cc8f`. See the [native checks and open issues](CHANGE-LEDGER.md#studio-design-001--native-visual-review). Both final movement actions are disabled. Preserve the device checks and keep Connection, 11A and shared material code separate. The second Studio pass covers the Switch material, join markers, travel planner and pushed leg editor, stop search, precise waits and live controls. The simulator verified search and the two wait actions during a simulated trip. Owner visual review and physical-device checks remain open.

## Connection review after build 180

On `codex/b326-connection-review` the Connection screens share provider selection, protected pairing recovery, [one Shortcut and manual Airplane Mode](CELLULAR-CONNECT.md). A successful ordinary check remembers the method. Cellular is temporary and leaves LocalDevVPN available for Stop. Confirm movement separately. Session safety has a single-use limit. Keep the normal app target separate from the optional tunnel signing experiment. Device behavior, including disconnected startup, real Shortcut permissions, support for a built-in VPN and physical location recovery, remains open. No IPA or release.

The [focused recheck](https://github.com/N3moStudio/Elsepin/actions/runs/53241971073) on `561b769` passed five of seven iPhone 17 simulator flows. Both cellular scenarios, opening pairing from two sources, automatic Stop, and the failed-clear tray passed. The two remaining checks need native confirmation after correcting the setup button identifier and the check-in menu value. Verify that a one-time pin offers Stop without an ordinary Reconnect action. Keep new screenshots separate from prior runs. No device service has been demonstrated by these fixtures.

## Earlier functional branch · Cellular, pairing and route previews

Local review on `codex/functional-core`, based on the production signing fix and the Stop review. Settings → Connection now has a direct LocalDevVPN entry and pairing recovery. Use the new [Elsepin Cellular Connect recipe](CELLULAR-CONNECT.md) only with the matching review source. The build 176 two-shortcut instructions below are historical. A confirmed pin and a connection for continuous travel have different restoration steps. Library → Routes can preview a saved path or imported GPX while another trip continues. Starting a replacement route remains a separate design decision.

Linux tests passed. Native compilation, screenshot review, actual VPN transitions, pin retention, Stop after VPN restoration, pairing checks and continued movement on a physical phone remain open. No new build number or release.

## After 180 · Production signing check

On `codex/production-entitlements`, the production host omits the debugging permission. The identity check covers the host and both extensions. Inspect the re-signed IPA separately before accepting a candidate. No new package or screen changes.

## After 180 · Stop and recovery under review

The map keeps Stop reachable after a timed-out opening if a location write was admitted. Retry clear stays available while clearing is uncertain. The [unsigned build and Swift tests](https://github.com/N3moStudio/Elsepin/actions/runs/53106115811) passed. Three simulator checks passed on iOS 27.2. Three failed during setup there and [passed on iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/53107759576). Phone acceptance is pending. No new package.

## Build 180 · Verifying the switch gesture

The joystick reached Settings with an active session in build 179. The first rightward drag on Minimize UI took the tester back to Settings. The next check repeats the same gesture and verifies Follow after reopening Camera. The changes are limited to navigation behavior on this screen and the simulator timing record.

## Build 179 · Verifying the idle joystick

On `review/drive-traffic-and-route-ui`, the map keeps confirming the last point while the joystick rests. It uses the same interval in the travel menu and in Settings. Steering takes over when a pending confirmation finishes. Stop still cancels the session. This includes both changes from 178. Its [packaging request](https://github.com/N3moStudio/Elsepin/actions/runs/52844057847) ended in the queue before any build step ran.

## Build 178 · Verifying route handoffs

On `review/drive-traffic-and-route-ui`, keep a paused stop connected if map updates stall. A queued departure must still be on time when the first command reaches the phone connection. See the [handoff checks](../qa/POST-CELLULAR-AUDIT.md#pausing-and-starting-the-next-trip). The previous package is missing both fixes. The map, speed controls and widget editor keep their existing layout.

## Build 177 · Follow-up audit

On `review/drive-traffic-and-route-ui`, the optional cellular shortcut is still in Connection. After an interruption, check Cellular Data in iPhone Settings and clear the reminder in Elsepin. Confirm Stop before resetting. Pairing repair and Retry clear stay available. On a lost route, the pause explanation now has the same contrast as the clear warning. If the map is busy, a timed stop or a destination with no next trip keeps confirming the same point while the app is active. A queued departure uses the original deadline, and the location caption stays with the marker during the handoff. A manual driving speed stays temporary when saving a planned trip. Editing the next trip keeps its route and its link to the library. If pins or areas fail to load, preserve the original, omit that category from import and use a settings-only export. Recently Deleted now restores pins and routes in batches. Disabled actions dim in Recently Deleted and the named area editor. No change to the Ultra Compact layout.

See the [follow-up audit](../qa/POST-CELLULAR-AUDIT.md), [change ledger](CHANGE-LEDGER.md) and [native checks](../qa/NATIVE-RESULTS.md). Phone-only checks include signing, actual widget data sharing, VPN switching, connection recovery, smooth motion and location restoration.

## Build 176 · Cellular with LocalDevVPN

On the review branch, open Settings → Connection → Review setup checklist → LocalDevVPN → Connect over cellular. Set up the two named shortcuts before trying it. This is an optional experiment for an already paired iPhone. No new background service or automatic location action. If interrupted, turn Cellular Data back on in iOS Settings. The shortcut return, independent pairing check and actual VPN state are separate. Local checks are recorded in the [change ledger](CHANGE-LEDGER.md). The [three simulator cases](https://github.com/N3moStudio/Elsepin/actions/runs/52745322589) passed. All 16 screenshots were inspected. The [test package](https://github.com/N3moStudio/Elsepin/actions/runs/52747534675) built successfully. The actual Shortcuts, VPN, signing and radio changes need a phone.

## Build 175 · Close Follow

The [additional 90 mph recording](https://github.com/N3moStudio/Elsepin/actions/runs/52692628217) exposed clipping in build 174. The camera now responds to urgent confirmed updates before the new marker draws. A sharp turn can require immediate centering even when the previous pan has not finished. Zoom, manual control, energy limits and movement are unchanged. For a second sharp turn inside the 300 ms interval, recheck the latest position once when eligible. A second recording still caught the car ahead of the map. In close Follow, project the car with the map. Use the newest confirmed point that fits during the handoff, including one intermediate receipt if the camera is catching up. Manual panning, pauses and route edits return to the native marker. A late progress update skips a redundant pan only when the map has reached that same point and heading. The first video still showed clipping despite all 22 sampled projections passing. During an immediate recenter the car now shares the confirmed camera center. The stricter test caught a missing car in the 300 m view. Choose between the annotation and the overlay once per view update. When conversion fails during a snap, only a matching measured camera center can stand in for that conversion. Keep the moving label with the car and allow for camera rounding up to 2 cm. All 25 focused checks passed locally. The [manual pan](../qa/NATIVE-RESULTS.md) stayed put after a jump. The [final close recording](https://github.com/N3moStudio/Elsepin/actions/runs/52740251721) kept the car and label together at 300 and 170 m. The [175 package](https://github.com/N3moStudio/Elsepin/actions/runs/52742556643) passed archive checks. Check camera motion on the phone.

## Build 174 · Private phone test

[Package 174](https://github.com/N3moStudio/Elsepin/actions/runs/52668672825) uses the reviewed source at `5080e2d` on `review/drive-traffic-and-route-ui`. The private pickup at `9b53e5a` changes only its workflow. Verified the app, both extensions and the generated project. The IPA needs device signing. Preserve all three targets and a dedicated Elsepin App Group when signing. Confirm group access on the actual phone in Settings → Connection Doctor → Extensions & signing.

In the [focused review](../qa/NATIVE-RESULTS.md), 46 of 47 distinct checks passed across revisions. The remaining failure in that set is the small Home Screen widget on the iOS 26.5 simulator. An extra camera recording also exposed clipping at 90 mph. Pairing, restoration and post-signing access still need a phone.

Use [focused validation](BUILDING.md#focused-simulator-checks) for changes and failures. Compatible cases can share one fresh build. Keep Home Screen installations separate and preserve the first failure. Linux checks the test names before requesting a Mac. The Mac checks its installed iOS version before creating the simulator. See the [timing and evidence notes](CHANGE-LEDGER.md).

On `review/drive-traffic-and-route-ui`, a mixed backup now checks the selected areas before saving routes. Undo after a paused jump keeps new wait edits. Disabling traffic during a regular stop accounts for the active part of the wait once. Connection Doctor keeps showing Checking during the delay before its second attempt.

In a ready draft, three gaps each measured 8 pt on both the full and narrow layouts. Reordering carried the correct waits through Apply and recalculation. Driving rows in the planner and Reorder show a manual speed immediately. The leg editor identifies the underlying planned speed. Live and next-route spacing stays the same.

In Mode & speed, inserting a stop exactly at the only speed change now updates Restore to leg speeds. Manual targets stay in place. In the [live check](https://github.com/N3moStudio/Elsepin/actions/runs/52658073773), 32 mph survived reopening. One Restore tap returned the plan to 30 mph and applied the local 25 mph limit. A stale tap on Pause or Resume cannot reverse the new state.

Smooth playback and its preview now carry speed across a zero-second stop in the same mode. The drive-through and earlier map follow decisions are approved. Playback preserved motion across three speed changes. The separate timed stop and restart passed.

The optional short report separates a late check, pending update, missed deadline or lack of current confirmation from a failed refresh. No extra polling or change to the map.

Held-location refreshes now check the original receipt on the writer. Validation covers a delayed callback, an expired request, starting a second route during a refresh and cancelling that departure.

A failed deletion from Recent routes leaves the visit in place with a retry message. Disabling recent history checks stored summaries and routes even when the old file is unreadable. A failed cleanup is remembered across launches.

A saved route edit now checks the file version before writing. On conflict, reload and save again explicitly. A recovered trip that had never been saved can still get its first Library entry. Saving an unchanged name verifies the file without rewriting it.

Interrupted trips now load on a background queue before the map opens. Recovery reuses validated route bounds and still checks the position, deadline and connection requirements.

A bookmark saved on the interrupted map kept its Library ID across relaunches. The [manual Resume recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52658098058) passed with that same saved trip. The save does not authorize movement or refresh the recovery time. If the Library loads while the Save dialog is open, confirming keeps the original entry.

Speed edits on a steady trip can reuse the route’s sharp turns. The saved library reads both supported formats in a single parse. Switching Dev Mode leaves the load to the new root.

Settings now finds Connection for Signing, Extensions and App Group. Doctor checks that the previous result is still valid when drawing the page. Search replies must still match the current workspace and location permission. Stretch speed and wipe reviews explain what’s estimated and what stays on the phone.

In [both tight turns](https://github.com/N3moStudio/Elsepin/actions/runs/52470179560), the car stayed inside the screen at 45 and 90 mph with Follow on. The code rechecks a point near the edge at the 300 ms limit. Zoom, energy limits and manual control are unchanged. The [wide 90 mph recheck](https://github.com/N3moStudio/Elsepin/actions/runs/52662267215) showed the entire car in front of the overlapping saved pin. One close projection put a rim past the edge before the immediate camera adjustment. The separate [Intel recording](https://github.com/N3moStudio/Elsepin/actions/runs/52692628217) showed later clipping at 90 mph. Correct the camera before the next phone package.

The first native group found a cramped import review row. The count now belongs to the group label. The expanded list, import, duplicate check and restoration through Recently Deleted passed on recheck.

The held marker and joystick now share a caption layer. The iPhone 17 Pro Max simulator showed one caption through the handoff. The symbol change, Stop, signing search, reset copy and speed estimate checks passed.

A stationary joystick can refresh in the foreground while Settings or Library is open. Returning to Map cancels further stationary updates before steering resumes. A local stress check exercised the writer while the main thread was blocked. On returning after 30.9 seconds away from the map, the last confirmation was 6.7 seconds old. Follow, steering and Stop passed. The original slowdown still has no identified cause.

The small Location shortcut has an optional Name only switch in iOS Edit Widget. It defaults to off. Keep the My widgets editor, medium route actions and preview-only tap behavior. On [26.4.1 Release](https://github.com/N3moStudio/Elsepin/actions/runs/52665634041), Home showed Riverside Walk, one tap opened the right pin and the temporary duplicate count cleared. On [26.5 Release](https://github.com/N3moStudio/Elsepin/actions/runs/52665605123), the editor showed the choice, but the system rejected its identifier before Elsepin could look it up. Home still asked for a location. Confirm on a signed phone with a working shared group. Never guess a missing destination.

An extension that has no profile can now find one dedicated Elsepin group listed by the app. The operating system still has to grant that extension access. Other group names stay ineligible. Before packaging, the Release check verifies the two selection queries in both targets. Only a signed installation can verify access to the group on a particular phone.

Reviewed the affected Swift rules with synthetic data. Native checks and device behavior are separate. See [the change ledger](CHANGE-LEDGER.md) for scope and remaining checks. The IPA still requires signing. Device pairing, physical location changes and restoration, energy and a long session on real hardware remain unverified.

## Build 173 · Joystick and route jump

[Both tests passed first try](https://github.com/N3moStudio/Elsepin/actions/runs/52402548919) on the iPhone 17 Pro Max simulator with iOS 26.5. Only the two [build 172 failures](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328) ran. Reviewed all 14 screenshots. The latest results across builds 167–173 for these 106 checks are 96 first try, 10 on retry and zero failures. The other 104 results come from earlier builds.

**Phone check.** Steer with the joystick, open Settings from the compact map menu, enable Minimize UI and Follow, then return to Map. The simulator stayed connected and Stop worked. The old logs establish a main-thread stall but do not isolate the blocking call. The test receiver now responds when the pan settles. Both camera readings stayed at the panned position after the jump.

**[Private build 173](https://github.com/N3moStudio/Elsepin/actions/runs/52402526393).** App and test sources at `17930d5` on `review/drive-traffic-and-route-ui` match `6aeeac5` on `pickup/iphone-173`. Only packaging and test selection workflows differ. Verified the generated project, app and extensions, assets and SHA-256 after delivery. Signing is required. The private Stop film and experimental local VPN extension are omitted. No phone verification, release or app merge.

## Build 172 · Focused recheck

**Changes.** Wait at stop uses the margin above the wheels to leave room below Apply to all. The moving joystick caption starts below the badge. The Location marker selector stays above the scrolling icon choices at standard text sizes. During a route jump the expanded card shows the status once with an inline spinner. The native Minimize UI switch, Mode & speed, route deadlines and location safety rules are unchanged.

**iPhone 17 Pro Max.** Rechecked only the 13 previous failures. 10 first try · 1 on retry · 2 failed. Reviewed all 271 available screenshots. The manifests list 5 additional frames without images. The latest results for the 106 scenarios across builds 167–172 are 94 first try · 10 on retry · 2 failed. Earlier results still apply to the other 93 scenarios. See [native results](../qa/NATIVE-RESULTS.md) for the attempt history.

**Still open.** [Minimized steering and panning during a jump](https://github.com/N3moStudio/Elsepin/actions/runs/52365919328) failed twice. The joystick session disconnected, and the app stalled opening Settings on retry. The simulated jump waited past the last confirmation in both attempts. Neither result establishes a phone cause. Check the brief caption overlap when opening the joystick and first zoom tile loading. [Turning off traffic](https://github.com/N3moStudio/Elsepin/actions/runs/52351418182) worked on retry and stayed off after reopening. The first menu delay is unexplained.

[Private build 172](https://github.com/N3moStudio/Elsepin/actions/runs/52351369573) uses the app and tests at `a29be23` on `review/drive-traffic-and-route-ui`. Only the two workflows differ on `pickup/iphone-172` at `cad22ea`, for packaging and the 13 selected checks. Verified the generated project, app, both extensions, assets and checksum. The IPA requires signing. It omits the private Stop film and experimental local VPN extension. Phone pairing and real location restoration still need hardware. No release or app merge.

## Build 171 · Wait at stop

**Plan a route → Wait at stop.** With several stops, the name and duration share one line when they fit. Apply to all sits below the presets in the same group. The sheet keeps its existing heights, the three time wheels and the presets. Done still changes one stop. Cancel leaves the draft untouched.

**[Private phone test · 2.7.9 (171)](https://github.com/N3moStudio/Elsepin/actions/runs/52216954765).** The package matches the app at `2bbf6bd`. Verified the app, both extensions, generated project, assets and checksum after delivery. All 1,052 macOS Swift tests passed. The IPA needs signing and omits the private Stop film and experimental phone-only VPN. Check real pairing, Stop and location restoration on a phone. No release or app merge.

**[Stop duration and live speed](https://github.com/N3moStudio/Elsepin/actions/runs/52216987722).** Both checks failed twice. Cancel and a single saved wait worked. Apply to all was legible but ended 14.4 points above the screen edge, short of the required 34. The test stopped before tapping. During rapid changes the two runs recorded 21 and 23 advances at a final target of 57 mph. The completion signal timed out. The 25-second bound, final plan comparison and Stop in this sequence remain open.

**Simulator review across builds 167–171.** The latest results for 106 distinct checks on iPhone 17 Pro Max were 84 first try · 9 on retry · 13 failed. Reviewed 2,054 available screenshots. The manifests listed 53 more without images. The first playback run and the consecutive route run also lack all screenshots. See [native results](../qa/NATIVE-RESULTS.md) for each attempt and the remaining gaps.

**Original issues across revisions.** Of the 15 in scope, 11 first try · 0 on retry · 4 failed. The six additional checks for speed, camera and files had 4 first try · 1 on retry · 1 failed. The four original checks still open are joystick steering after minimizing, Minimize UI, the narrow Pause flow and panning during a route jump. Live cycling and the two Home Screen widget checks are outside this pass.

## Build 170 · Map labels and saved pins

**Map.** The default saved pin has a contrasting center so the route line cannot fill its pin shape. When steering, the location caption now moves with the marker. The controls, pin touch targets and movement speed are unchanged.

**Map review.** [The saved pin remained clear](https://github.com/N3moStudio/Elsepin/actions/runs/52216939825) on the rotated route. The simulated connection dropped during a pinch and replaced Pause with Reconnect. The separate camera test held its first write past the safety deadline. [Minimize UI remains open](https://github.com/N3moStudio/Elsepin/actions/runs/52209113439) after a stalled return to Map and a missed press. Check the first large zoom for delayed map detail. [Expanded steering](https://github.com/N3moStudio/Elsepin/actions/runs/52216964635) followed a pan. The caption moved with the badge but crossed its bottom edge. Minimized steering remains unverified.

## Build 169 · Stop and live speed edits

**Map → Stop.** If the connection drops with the confirmation open, the choice stays available for that trip. Cancel keeps the interrupted trip. Confirm requests a clear. Starting a new command dismisses the old prompt. A failed clear still requires a retry.

**Mode & speed.** Repeated speed changes during travel used to restart the movement timer. The next update now uses the latest speed and the existing timer. Pause, jump, lost connection and Stop still take precedence. No new controls or settings.

**Interruption and travel.** [Stop stayed actionable](https://github.com/N3moStudio/Elsepin/actions/runs/52188866667) through a simulated disconnect. Cancel kept the trip, reconnect returned paused, Confirm requested a clear and a new trip dismissed the old prompt. [Adding a stop while paused](https://github.com/N3moStudio/Elsepin/actions/runs/52197768394) and resuming a saved trip paused both passed. The narrow marker selector and held-point confirmations remain open. [Five consecutive trip checks passed](https://github.com/N3moStudio/Elsepin/actions/runs/52188895726), one on retry. The test could not verify cancellation before the 15-second deadline.

## Build 168 · Map, joystick, recent places and search

**Everyday use.** One accessibility direction tap on the joystick could stop before the first movement. A tap now requests one step using the same heading and speed as steering. Stop and a new touch cancel a pending step. The map checks the selected symbol once for all visible saved pins. Recent places read their history once during a refresh. Settings search prepares its fixed labels once. The place picker keeps the first 20 matching pins in order and the Library hint.

**Simulator.** [Search](https://github.com/N3moStudio/Elsepin/actions/runs/52179276420), [saved-pin holds](https://github.com/N3moStudio/Elsepin/actions/runs/52179287370) and [route planning](https://github.com/N3moStudio/Elsepin/actions/runs/52180521495) passed first try. [Joystick direction](https://github.com/N3moStudio/Elsepin/actions/runs/52179244464) moved one step on retry. [Recents and selective restore](https://github.com/N3moStudio/Elsepin/actions/runs/52203091743) both passed on retry on build 170. [Two GPX checks remain open](https://github.com/N3moStudio/Elsepin/actions/runs/52186682855). Library import stalled in Files on retry and the largest saved trip did not finish its disk and history checks.

## Build 167 · Route performance, GPX and Welcome

**Map and planner.** Speed edits reuse the current route’s turns, while changes to traffic, speed and stops still recalculate the arrival estimate. Rust skips branches outside the distance being searched. Files now formats GPX coordinates on demand. The compact controls and the behavior of manual speed, Reset, pause and Stop are unchanged.

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) keeps setup visible while finishing or choosing Set up later. The comparison now fades into the safety notice using the existing 0.18 s transition. Question navigation keeps its 0.34 s push and interactive Back. Reduce Motion is honored throughout. No app-level Low Power Mode check was found on the question pages. The effect of iOS power saving on frame rate remains unverified.

**Welcome and movement.** [Six first-run checks](https://github.com/N3moStudio/Elsepin/actions/runs/52177114296) passed first try, including partial Back, Finish and Set up later. [The native slider and reset](https://github.com/N3moStudio/Elsepin/actions/runs/52177133103) passed in both directions. Manual changes held across the drive, and both restore actions brought back the plan. The longer drive passed on retry after a delayed Stop. Verify Low Power Mode and Reduce Motion on a phone. Signing and widget access are unchanged.

## Build 166 · Local backup replacement

**Settings → Import & export → Export backup.** When a matching backup already uses the default filename in On My iPhone → Elsepin, choose Replace, Save a Copy or Cancel. Replace checks that the file has not changed, writes atomically and verifies the saved bytes. New files and copies still use Files. For other folders, custom names and cloud providers, use a fresh filename and check it opens before discarding an older backup.

**[iPhone 17 Pro Max · iOS 26.5 simulator](https://github.com/N3moStudio/Elsepin/actions/runs/52151065054)** at `5d93b33`. Two of three checks passed first try. Replace reopened the same filename with all 33 settings matching and no duplicate. Exporting and reopening a new backup from Settings also passed. The third check timed out waiting for the initial save message before reaching Cancel or Save a Copy. The message is visible in the failure captures. On retry both actions preserved the original byte for byte and the numbered copy contained the changed settings.

**Core review across revisions.** The latest result for each of 248 core simulator checks was a pass, with 232 on the first attempt and 16 on retry. Only the three backup checks above ran on this revision. The earlier failures for live cycling and the Home Screen widget remain outside this scope.

**[Private test build 2.7.9 (166)](https://github.com/N3moStudio/Elsepin/actions/runs/52149196616)** at `e69954a` uses the same app sources as the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). Only the build workflow differs. All 1,044 macOS Swift tests passed. The local suite passed 1,024 Swift tests and 187 Python tests. The IPA requires signing and omits the private Stop film and experimental phone-only VPN extension. Physical device and third-party file provider behavior remain unverified. No public release or app merge.

See the [design guide](ELSEPIN-STYLE.md), [native results](../qa/NATIVE-RESULTS.md) and [change ledger](CHANGE-LEDGER.md). Earlier entries describe previous builds.

## Build 165 · Paused routes and consecutive trips

**22 focused checks** on iPhone 17 Pro Max across the 164 and 165 revisions and the reverted Files experiment. Latest results per scenario were 20 first try · 1 on retry · 1 failed. Of the original 18, all 15 in scope have passed across revisions. Two needed a retry. The first attempts timed out finding Hold location and add stop at the 50-route limit and reading the auto-stop value. On retry, the edit kept all 50 trips and the two-hour deadline survived a check-in change. The two widget checks and live cycling are outside this pass.

When a paused route ends, the connection monitor now wakes as soon as the paused location update finishes. It keeps the original deadlines. One tap on **Start next route** now waits for an update already in progress and rechecks the trip, point and connection before moving. Stop, Cancel and leaving the app revoke the pending manual departure. No new settings or setup. Ultra Compact stays in place.

**Use a fresh filename in Files.** Settings → Import & export → Export backup → Export settings & library worked with a new file. Reopening reached Review import. Choosing Replace on an existing filename left Files open without a success message. Keep the earlier backup and confirm the new one opens before removing anything.

**Speed.** [All four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52079907142) passed first try on iOS 26.5. A manual 15 mph setting held across both driving legs through Pause. A drag to 90 mph survived reopening. Restore street speeds brought mapped limits back. Without mapped limits, Restore leg speeds brought back 42 and 51 mph. Use usual speed reset Walk from 4 to 3 mph. The separate current-leg reset changed 42 to the 31 mph preset and kept the next leg at 51. No extra setting was added.

The [private build](https://github.com/N3moStudio/Elsepin/actions/runs/52073109185) is 2.7.9 (165). All 1,040 macOS Swift tests passed. The application sources on the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) match the package. The IPA needs signing. Its private Stop film and experimental phone-only VPN extension are absent. No release or app merge. See the [design guide](ELSEPIN-STYLE.md), [native results](../qa/NATIVE-RESULTS.md) and [change ledger](CHANGE-LEDGER.md). The earlier sections below record what was known at the time.

## Build 164 · Connection and focused checks

**12 of 13 passed across build 164 revisions.** Nine passed in the first group of runs. The other four needed investigation. The initial marker setup timed out before travel began. The first moving attempt exposed a missing simulator lifecycle event. Only the four blocked flows were rechecked.

[Moving marker](https://github.com/N3moStudio/Elsepin/actions/runs/52067618681) on `46c8b4d` failed. No connection drop was logged. Both marker segments responded. The recorded tap hit the center of SUV, yet Automatic stayed selected. The cause remains uncertain. The run ended before map return, Pause, Resume and Stop. Frame 3 missing. [The final test change](https://github.com/N3moStudio/Elsepin/commit/f7da658) measures the tile before sending one tap and records whether the action ran. It has local checks only.

[The fast slider check](https://github.com/N3moStudio/Elsepin/actions/runs/52061729679) stayed connected in both directions. Reopening showed 6 mph and then 1 mph. The original connection timeout remains in place. The exact cause of the earlier slider interruption remains uncertain.

[Both route checks and local Files review](https://github.com/N3moStudio/Elsepin/actions/runs/52066793193) passed on iOS 26.5. North, south and east previews fit. Speed on a road without a mapped limit went from 30 to 31 mph. The backup picker requested a copy and reached Review import. Replacing an existing file, the 26.2 provider failure and external providers still need verification.

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) has the changes. The private phone package is still build 163. No release or app merge. Keep Ultra Compact and the existing Settings choices. See [native results](../qa/NATIVE-RESULTS.md) and the [change ledger](CHANGE-LEDGER.md).

## Build 163 · Paused trips and Settings

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) contains [build 163](https://github.com/N3moStudio/Elsepin/commit/d642588). Main and the public release retain their earlier app versions. Keep Ultra Compact, standard system text and iPhone 17 Pro Max. No new setup or settings. See [design decisions](ELSEPIN-STYLE.md), [change ledger](CHANGE-LEDGER.md) and [native results](../qa/NATIVE-RESULTS.md).

**Paused trips**. A busy screen could delay the last location confirmation until the session expired. While paused in the foreground, the existing writer now refreshes the last confirmed point independently of rendering. Resume, jumps, background transitions and Stop dismiss that work. The original time limits still apply.

[All four trip checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050893935) passed first try. A drive held 15 mph across both legs through Pause. Restore leg speeds returned to 42 and 51 mph, then Resume and Stop worked. A paused trip accepted a stop ahead and changed its one-minute wait to Pass through. A second trip rejected a stop behind the current point, kept the draft and confirmed the same location six times over 60.81 seconds. Only Resume moved toward the new stop. A deliberate interruption required confirmation before reconnecting and returned paused.

**Settings**. [Four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050324665) passed first try on the earlier 163 revision at 44b626a. Settings → Route defaults → Restore starting presets shows Restore presets and Cancel in light and dark mode. Cancel kept Walk at 5.2 mph and confirmation restored 3.0 mph. Minimize UI worked with one tap and left Pause and Stop accessible. Only the test for that switch changed.

**Speed controls**. [Three checks](https://github.com/N3moStudio/Elsepin/actions/runs/52054276909) passed first try. A manual 90 mph target held across both driving legs and after reopening. Restore street speeds brought back the mapped 25 mph limit and the 42 and 51 mph leg targets. Without a mapped limit, Restore leg speeds restored both targets. Use usual speed returned Walk from 4 to 3 mph and Drive from 42 to 31 mph. Both held on reopening.

**Fast drag remains open**. On the first attempt the paused trip lost contact with the speed editor open at 3.5 mph. Reconnect replaced the route menu. The simulator log starts after this event, so the cause is unknown. On retry the thumb and stored value agreed at 3.5, 4.3 and 6 mph, including release and reopening at 6. Screenshot capture timed out before the reverse drag. Both directions passed in build 162. The current result remains failed.

**Timed stops and return trips**. [All four checks](https://github.com/N3moStudio/Elsepin/actions/runs/52050946519) passed first try. The movement clock restarted 4.07 seconds after a four-second stop without a catch-up jump. Skip wait kept the trip paused. The first recorded movement for the next trip was at 17.75 seconds for a 15-second delay. Cancel held the destination for 15.01 seconds past that deadline.

**Map actions**. [Three jump checks and Auto-stop](https://github.com/N3moStudio/Elsepin/actions/runs/52050910177) passed. A user pan won over a pending jump. A rejected jump left the camera alone. A paused jump waited for confirmation and retained zoom.

**Open during active travel**. In the same run, Settings → Location marker stalled during a query for While moving, before the SUV tap. The monitor ran 57.03 seconds late. The last confirmation was 57.96 seconds old with no write pending. The preview then showed SUV, but the map had already lost contact. The test could not verify Pause, Resume and Stop after choosing the marker. A main-thread sample and independent host timing would help distinguish an app stall from simulator scheduling. Keep the safety cutoff. The paused point must never substitute for active motion.

**Route preview and map controls**. [Simple and Advanced](https://github.com/N3moStudio/Elsepin/actions/runs/52050935943) passed first try during travel and Pause. Four checks failed twice. In three, XCTest could not read the simulator’s projected route points. Both endpoints visibly clear the controls in the northbound and southbound screenshots. Exact margins, eastbound fit, changing speed from the Simple unmapped road preview and dismissing the hint by holding the route remain unverified. In dark mode the first launch timed out. The retry showed Mode & speed at the top of the menu but timed out checking its bounds before tapping.

**Private build**. The [packaging run](https://github.com/N3moStudio/Elsepin/actions/runs/52050874712) passed 1,038 macOS tests. The generated project matched. App and extension identities, assets and the private transfer checksum were verified. Local checks passed 1,018 Swift and 186 script tests. The IPA requires signing and omits the private Stop video. Widgets, actual device pairing and on-device location restoration were outside this round.

**Coverage**. Build 163 on the iPhone 17 Pro Max simulator covered 27 cases (21 first try · 0 on retry · 6 failed). All 337 available screenshots were reviewed. The manifests list 11 missing images. Four checks ran at 44b626a before the paused-session change and 23 ran at d642588. Across revisions the original 18 now have 10 first try · 4 on retry · 4 failed. See the native results for the broader walkthrough.

## Earlier review through build 162 · 27 December 2026 UTC

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) previously delivered [build 162](https://github.com/N3moStudio/Elsepin/commit/11acbfa). Main and the public release remain on earlier app versions. Use the [design decisions](ELSEPIN-STYLE.md), [change ledger](CHANGE-LEDGER.md) and [native results](../qa/NATIVE-RESULTS.md). Keep Ultra Compact, standard system text and iPhone 17 Pro Max. The ten Welcome illustrations remain private and undecided.

**Phone review**. The [private package](https://github.com/N3moStudio/Elsepin/actions/runs/52038918749) passed 1,032 macOS tests and the generated project matched. Verified the package, extensions and private transfer. The IPA requires signing and lacks the private Stop film. Local checks passed 1,012 Swift and 186 script tests. Check physical pairing, actual location clearing, lock behavior, alert delivery and signed extensions before design-only review.

**Driving**. A manual speed holds for all driving legs until Restore street speeds or Restore leg speeds. Keep the single context-specific action. The [earlier sweep](https://github.com/N3moStudio/Elsepin/actions/runs/52016940394) exposed a 42.4 pt slider in the inset sheet. Build 162 uses the full height of the existing 48 pt controls and reuses four points of padding in Route defaults.

The [five checks on 162](https://github.com/N3moStudio/Elsepin/actions/runs/52038903030) confirmed the fast sweep in both directions and the usual-speed resets on the first attempt. Walk went from 4 to 3 mph and Drive from 42 to 31 mph. Both held on reopening. The movement slider measured 46.3 pt in the inset sheet. All five Route defaults sliders measured 48 pt.

The full driving check ended at Connection lost twice. The first drag left the value at 42 mph with no recorded manual override. The second attempt stopped before the edit. The cause remains open. In both light and dark Settings, the preset prompt offered Restore presets with no visible or accessible Cancel on either attempt. Dismissing by tapping outside and later steps remain unverified.

The review covered 269 checks across revisions. Of these, 222 passed first try, 22 passed on retry, 21 failed and four have no conclusive result. The original 18 include nine first passes, four retry passes and five failures. All 6,655 available screenshots were reviewed. Manifests list 101 missing images and two other runs lost their image exports.

**Widgets**. [All four preview link checks](https://github.com/N3moStudio/Elsepin/actions/runs/52036757515) passed with exact link queries on iOS 27.2, including 58 layouts at two sizes. [Five editor and link checks](https://github.com/N3moStudio/Elsepin/actions/runs/52037039981) passed on the 161 widget changes included in 162. Save now looks disabled until the draft is valid. Both route links measured 44 pt. [Home Screen setup](https://github.com/N3moStudio/Elsepin/actions/runs/52032673744) lost contact after Add. Confirm installation and layout selection separately.

**Other results**. [Planner focus, drawing and disconnected stop recovery](https://github.com/N3moStudio/Elsepin/actions/runs/52027226998) passed first try. The [GPX transfer](https://github.com/N3moStudio/Elsepin/actions/runs/52028213193) preserved the file title, separate trip identities and geometry. The backup picker and timeline recording checks timed out. [Manual and immediate starts](https://github.com/N3moStudio/Elsepin/actions/runs/52010386003) worked. The delayed return timed out and the test could not confirm cancellation before the 15 second deadline. Keep those checks open.

### Earlier build notes

**Build 160**. All 1,032 macOS tests passed. Confirmed the private transfer, project, app and extensions. The IPA requires signing and lacks the private Stop video. [Source](https://github.com/N3moStudio/Elsepin/commit/1f5f40c) · [Files and logging](https://github.com/N3moStudio/Elsepin/actions/runs/52028213193) · [Map focus](https://github.com/N3moStudio/Elsepin/actions/runs/52027226998).

**Current functional checks**. Changing both driving legs, Pause, restoring the original targets, Resume and Stop passed together on 156. The street case restored the underlying plan but a later Route details query stalled. A separate [check while moving](https://github.com/N3moStudio/Elsepin/actions/runs/52012502741) left Minimize UI off after one press on both attempts. The compact paused panel and dark directions passed. [Unconfirmed clear](https://github.com/N3moStudio/Elsepin/actions/runs/52010792609) kept the warning and retry action. Physical pairing, location clearing, background behavior, notifications and extension access are unverified.

**GPX and feedback**. Keep a supplied GPX title on Save route, including on a round trip from a saved route. The import creates a separate draft. Keep numbered suggestions for generated names. On the export confirmation, use the approved contrasting foreground. Mark this moment only describes local storage after a successful write. [Backup tests](https://github.com/N3moStudio/Elsepin/actions/runs/51994362413). The local suite passed 1,012 Swift and 186 script tests. Check the native Files and logging paths separately.

**Build 159** passed 1,030 Mac tests. The route map focus action lost its visible title and grew into a tall pill after the sizing change in 156. Use a compact icon and caption together. Check the frame and read the screenshots for every stop and Overview.

**Build 158** passed 1,030 macOS tests. Private package and project verified. Signing is required and the private Stop video is absent. Where to? → Park Bakery → Plan route with no starting point showed Import from Maps behind disabled Show route. Extend the existing footer background to this state without moving any controls. Verify Cancel still preserves an earlier preview.

**Build 157** passed 1,030 macOS tests. The generated project, app and extensions, and private transfer match. The IPA needs signing. The private Stop video is absent. [Source](https://github.com/N3moStudio/Elsepin/commit/b432510) · [Reminder checks](https://github.com/N3moStudio/Elsepin/actions/runs/52014183803)

**Reminders**. A new reminder stayed on the spinner without a notification prompt in both iOS 27.2 attempts. Limit the wait for the system checks before registration. Keep the chosen time and offer an explicit Save with alerts off if those checks stall. A late reply cannot schedule anything. Reopen locally disabled reminders while iOS is unavailable. This change does not touch playback, Stop, saved speeds or the Settings structure. Keep the active scheduling test separate from the disabled fallback.

**Driving**. The [iPhone 17 Pro Max check on 156](https://github.com/N3moStudio/Elsepin/actions/runs/52008631994) passed first try. The slider set both targets to 15 mph. Pause read zero. Reopening kept 15. Restore leg speeds brought back the full 42 and 51 mph plan. Resume and confirmed Stop cleared the moving marker and controls. This flow did not change in 157. In separate tests a saved pin hold panned the map before passing on retry and adding a stop ahead was disabled or rejected. Keep both open.

**Build 156** passed 1,026 Swift tests on macOS. The private upload matches the package and generated project. Signing is required. The private Stop video is absent. [Review source](https://github.com/N3moStudio/Elsepin/commit/7bc4aee) · [Focused checks](https://github.com/N3moStudio/Elsepin/actions/runs/52005046487).

**Saved pin hold**. The first hold panned the map twice across two attempts. Subsequent presses hit the original screen position after the marker moved. Check the pin’s current lower edge before each press. Log misses separately. There was no location command. This change affects validation only.

**Using 156**. In Plan a route, tap the stop name to change its location even when directions cannot connect. The clock edits the wait. Keep Restore previous route and Retry directions available. The existing Overview button uses the same compact type as Preview. Show the report sharing label in the theme’s contrasting foreground. Only the planner and report preview changed in the app. Local and simulator checks are tracked separately. No public release.

**Drive results on 155**. [Reset passed](https://github.com/N3moStudio/Elsepin/actions/runs/51992785364). The slider set both driving targets to 90 mph. Restoring street speeds returned 42 and 51 mph on retry. The leg-only check timed out opening Route details and then lost its simulated connection on the next attempt. Preserve the safety timeout. [Saved changes](https://github.com/N3moStudio/Elsepin/actions/runs/51988752980) retained the trip and speed. A live stop missed the path and both full-library attempts failed before Save.

**Build 155** passed 1,026 Swift tests on macOS. [Source](https://github.com/N3moStudio/Elsepin/commit/eace924) · [Package](https://github.com/N3moStudio/Elsepin/actions/runs/51981194085). Private upload, project and resources verified. Signing required. Private Stop film absent. Settings → Route defaults showed all five rows, but the native slider measured 34 pt. Request the full 44 pt height from UIKit while preserving the row, track and speed logic. Name the arrival and next alert separately on the reminder switch. Require the corrected labels in the arrival test. [Focused simulator checks](https://github.com/N3moStudio/Elsepin/actions/runs/51981172431) pending.

**Build 154** passed 1,026 Swift tests on macOS. [Source](https://github.com/N3moStudio/Elsepin/commit/faf7d12) · [Package checks](https://github.com/N3moStudio/Elsepin/actions/runs/51974334593). The generated project, extension versions, Metal library and private upload matched. Signing is required. The private Stop film is absent. No public release changed.

**Review status**. Keep first passes, retry passes and unresolved cases separate in the [test results](../qa/NATIVE-RESULTS.md). Several iOS 27.2 simulator runs stopped before a route started while waiting for notification authorization. The validation host waits for that callback before preparing movement. The app requests permission in a separate task. The Pro Max showed all five presets and Restore together. Keep clear confirmation, connection gaps and pin storage ahead of additional layout work.

**Build 153** passed 1,024 Swift checks on macOS. The project and private upload matched the package. Device signing remains required. The private Stop film is absent. [Source](https://github.com/N3moStudio/Elsepin/commit/d5e16ff) · [Packaging](https://github.com/N3moStudio/Elsepin/actions/runs/51964172266).

**After 153**. Select All shortened the Recently Deleted title when all items were selected. Keep the Deselect label short and apply the destructive color directly to Delete permanently. The [new test](https://github.com/N3moStudio/Elsepin/actions/runs/51967576366) checks cancellation across all three kinds of items. [Clear and pin checks](https://github.com/N3moStudio/Elsepin/actions/runs/51967367761) keep existing safety limits. A late simulator response must fail the test and leave the adapter running for diagnostics.

**Map trays**. The collapsed joystick reclaimed 22 points and accepted steering. The camera and saved Minimize preset checks passed. Hide only the duplicate origin under a new joystick and keep next-stop text legible. Check the actual map style before and after restart. Four active route tests stopped at the simulator start button. [Follow-up](https://github.com/N3moStudio/Elsepin/actions/runs/51973887612) uses the newer session setup.

**Find a stop**. The short path recovered from two search failures and Back kept the same saved trip. On both attempts to cancel an off-route edit the car reached the 45-second wait before the alert. Keep the speed, stop and confirmation checks and start farther south for the moving edit only. Check actual movement before the stop, then Pause, Hold location and edit, Keep current path, exit and Stop. Use the theme’s supporting text for search distances.

**Path editing after 153**. A short drawing looked like one finish pin and the disabled Delete action looked available. Match stop numbers across the editor, preview and list. An invalid stop should ask for a point farther ahead, including when paused. Improve contrast for the recovery coordinates. Check the affected actions and cancel paths on the Pro Max.

**Map preview in 153**. The Simple map hid the start of a long northbound route behind the prepared card. Fit both endpoints between the tools and the card. Keep manual pans and active route behavior intact. Recheck a southbound route, an eastbound route, dismissal without starting, and the original drive with the speed control. Reminders now use the full visible height of both recovery choices.

**Library and recovery after 152**. The 13 Library and seven GPX and recovery tests passed before these changes. Review found a hidden finish flag, faint saved routes and a warning below long lists. Recovery no longer replaces recent locations with an empty list after filtering. Discard all says when multiple copies are affected. The new GPX checks compare an existing draft and every saved bend. [Library recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51959214820) · [GPX and recovery](https://github.com/N3moStudio/Elsepin/actions/runs/51959729895).

**Timing and alerts**. iOS 27.2 twice refused an active alert after Allow. Keep the error, the time and the explicit option to save with alerts off. Verify the larger recovery targets separately from active scheduling. The simulator now forwards scene activity to timed stops. Check the actual requested wait interval as well as arrival and movement. [Foreground checks](https://github.com/N3moStudio/Elsepin/actions/runs/51963739244) · [iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/51963751661) · [iOS 27.2](https://github.com/N3moStudio/Elsepin/actions/runs/51963761960).

**Build 152** passed 1,019 Swift tests on macOS and matched the private upload. Device signing is required and the private Stop film is absent. [Source](https://github.com/N3moStudio/Elsepin/commit/106a82c) · [Package check](https://github.com/N3moStudio/Elsepin/actions/runs/51950479005).

**Following 152**. Map visibility switches now say Show on map. Show start makes it clear that the planner control centers the map. The map preserves a distinct last-known marker without placing a duplicate pin on top. New checks cover both visibility switches, the held point and the route preview. Two iOS 27.2 route cases were blocked before Start during notification setup. Keep the original deadlines and recheck on new simulators.

**Build 151** passed 1,018 Swift tests on macOS and matched the private upload. Device signing remains required. The private Stop film is absent. [Source](https://github.com/N3moStudio/Elsepin/commit/fc0be48) · [Package check](https://github.com/N3moStudio/Elsepin/actions/runs/51933182798). The ongoing iPhone walkthrough records first attempts and retries. Keep native checks, screenshot review and real phone acceptance separate.

**Follow-up after 152**. The live New York and Boston search passed for both landmarks. The Pro Max safety suite passed eleven cases on the first try. The Advanced tour passed on retry. Next briefly appeared away from the card during a transition. Use immediate touch feedback on the button, explain the final Save step and tell idle users when Last location update appears. Preserve the safety notice wording and improve supporting text contrast on the notice and check-ins. Capture the pending clear before its outcome replaces it.

**Stop and Undo**. Nine checks passed first try, including canceling Stop while moving, ending a cellular hold and replacing a trip with an open Stop confirmation. Save pin in Simple mode required a retry. The first tap reached the bookmark, but the sheet did not open. The follow-up checks both confirmed points during Undo, increases contrast on the held preview and uses primary text for the restart warning. The film test used simulator media only.

**After build 151**. Eight planner cases passed first try. The saved Drive leg reopened correctly at 90 mph, but Favorites called it a Walk route. Show the active leg modes in saved labels. Keep route notes on a clear background, explain stop editing in the draft, and distinguish built-in VPN state from the selected connection. Recheck the first leg after Road limits. Both original attempts looked below the current position for an earlier row.

**149** changed widget configuration discovery, the arrival choice on a second route, nearby unstarred pins in Add stop, live driving targets in Route details, Settings search and permanent pin deletion copy. The packaging job passed 1,013 Swift tests. Device signing and on-phone tests are still required. The private Stop film is absent.

**After 150** the connection checklist and external provider title follow the same conventions as adjacent rows. The pairing error names Manage pairing. Native comparison of Map and Settings is pending. Problem reports identify Elsepin and routes above eight stops no longer suggest an unavailable way to change the path. The review also covers saved route history, drawing points, editing pins, canceling recovery, named areas and excluding optional report notes.

**Welcome on Pro Max**. The previous and current questions moved together by 73 and 273 points. The [footer recheck](https://github.com/N3moStudio/Elsepin/actions/runs/51933197415) showed the last plan link and price note above Continue. The pin persisted after relaunch. One tap on Connection did not open it after two slow accessibility queries. The retry passed. Improve the contrast of instructions on Welcome and the pairing prompt, then check the first tap with the newer notification cleanup.

**Cold launch**. Two samples from the Pro Max trace show a main-thread wait while removing old cloud notifications. Move those calls and session cleanup off the main thread, serialize operations per service, keep repeating schedules and use the original deadline. Check cancellation, cleanup before restart and elapsed time in the queue. Device notification delivery still needs an iPhone.

**Place search**. Eight of nine follow-ups passed on iOS 27.2, including Retry, refocusing, opening a saved pin and the 44-point actions above the keyboard. A route test blocked during simulator permission setup twice. Both attempts stopped before the route started. Recheck while tracking late prompts. The expanded address now uses the same higher contrast color as unselected shortcuts.

**Pro Max speed**. Both restore actions, one-tap reset and fast drags passed on iOS 26.5. Slider and +/− edits apply to all driving legs. A reset of a planned leg applies to that leg. After a simulator interruption, the separate camera check passed in both joystick sizes. The 104-point expanded tray kept the full pad. The minimized Close joystick button now uses the existing map backing to keep markers from showing through the label.

**Pro Max movement**. All seven journeys passed on iOS 26.5. The 90 mph drive measured 89.90 mph and the four-second wait took 4.015 seconds. Pause held position. The stop editor now fits all six presets. The follow-up addresses the small preview title target, clipped finish caption, and underlying text behind playback controls.

**Saved routes**. All four stop-edit and save checks passed on the Pro Max, including a full Library. An unsaved route was offered a name already in use. The new suggestion adds a number to distinguish it, without changing saved names or restricting edits. The test-only route browser now shows Cancel directly. It also checks for a closed sheet during cache verification after a connection interruption on the first attempt. The retry passed. The cause of the interruption remains open.

**Two trips**. Five Pro Max checks passed on the first attempt. Immediate return and the 15-second delay reached the origin at the planned 6 mph. Manual Start, cancellation and previewing a closed loop also passed. Keep Summary from showing through the instructions below Use this route. Recheck in the second planner.

**Settings**. The controller forced an update check on every foreground entry. Follow the 24-hour gate for automatic checks and keep manual checks available. Verify the new offline test with a simulated update feed. Check-in selection stalled while testing the missing Off choice. The retry kept the new 30-minute interval and original deadline. Verify all choices and menu closure without changing the safety timer.

**Arrival on iPhone 17 Pro Max**. Manual return held until Start, then advanced at 6 mph. Cancel kept the endpoint for at least 35.49 seconds past the delayed deadline. Skip wait preserved Pause. Repeat on a closed loop produced a preview without leaving. The revised arrival hint uses the visible Stop label and stronger contrast. Check recovery text against the map on the newer build.

**Arrival follow-up**. Changing Next at arrival now cancels an outstanding repeat or return request. A closed loop no longer claims to need an extra path back. A new simulator test checks the already-at-start warning and that dismissing Repeat leaves the point held.

**Privacy recheck**. On iOS 26.2, Delete all saved pins showed Delete without a visible Cancel. The follow-up uses a two-action native alert in Privacy & history and Saved place recovery. Verify both buttons and the retained library. Add stop → Saved places passed on the Pro Max for unstarred pins, recalculation and cancel.

**Build 150** passed 1,013 Swift tests on macOS. The app, Share and widget extensions match build 150. The private IPA needs signing and omits the private Stop film. It addresses the held Drive slider and distinguishes Skip wait from Resume. Settings changes are under simulator review. Record failures and retries individually. In particular, check Restore starting presets in light and dark, manual and delayed departures, saved-pin search, Privacy & history and the Home Screen widget. The iOS 27.2 Pro Max simulator verified both entry points to Pair on this iPhone after moving the action above Extensions & signing. A new pass covers the compact Add stop ahead form, duplicate stop titles, higher contrast on the moving map and explicit Recent speed wording. Older tests do not certify later edits.

## Private test build 148 · 26 December 2026 UTC

Elsepin 2.7.9 (148) was delivered privately from the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). The public release is unchanged. The app, Share extension and widget extension require device signing. Real touch feel, VoiceOver, pairing, signed widgets and sustained movement on an iPhone remain unverified. The private Stop film is absent.

**Map → ⋯ → Mode & speed.** A live speed edit sets one target across driving legs. Use **Restore street speeds** if the plan varies within a leg or **Restore leg speeds** otherwise. The app chooses the label. **Use usual speed** still selects the mode default. Keep the compact sheet and the existing planner.

**Welcome.** Drag from the leading edge to return or slide back to cancel. Ten artwork alternatives await review. No replacement has been selected.

**[Native results](../qa/NATIVE-RESULTS.md)** · 16 of the 18 original cases passed across revisions. On the latest completed check for each, 15 passed first try and 1 passed on retry. My widget and live cycling failed. The slider, reset, joystick and all three Drive checks passed first try. Both edge gestures and the multiple-selection check passed first try. Keep the labeled walking fallback and the live cycling diagnostic. See the [design guide](ELSEPIN-STYLE.md) and [change ledger](CHANGE-LEDGER.md).

## Previous review · build 147 · 26 December 2026 UTC

Elsepin 2.7.9 (147) was delivered privately from the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui). The public release is unchanged. Device signing, signed widgets and sustained movement on an iPhone still need verification. This package omits the private Stop film.

**[Native results](../qa/NATIVE-RESULTS.md)** · 13 of 18 original tests passed on the first attempt of their latest completed check. Three passed on retry. My widget and live cycling failed. The first speed attempt timed out waiting for Resume before the slider opened. On retry the target held 3.6 mph through five late updates. Both drags moved in order. The upper target held through 19 late updates. Reopening showed 6.0 and 1.0 mph. Reset passed first try in both builds, including the 31 mph custom default with a 25 mph mapped cap. The labeled walking fallback is approved. Keep the live cycling diagnostic intact.

The route error now has its own row above the stops. Saving a new trip, restoring after a disconnected stop and changing an unavailable leg to Drive passed. Follow stayed on after reopening Camera. The first joystick attempt showed a lost simulated connection after closing Mode & speed. On retry, diagonal steering restored follow after a 35.2 m pan in both layouts. My widget registered once per Add. The editor showed Weekend twice, but the Home Screen still showed setup instructions both times. See the [design guide](ELSEPIN-STYLE.md) and [change ledger](CHANGE-LEDGER.md).

## Earlier QA after build 145 · 26 December 2026 UTC

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) is unshipped. [14 of 18 original cases](../qa/NATIVE-RESULTS.md) passed cleanly on their latest check across revisions. Two passed on retry. **Fast slider movement** reached both exact limits but reversed briefly on one attempt. The camera check timed out verifying the Follow switch. **Use usual speed** passed separately twice, including a custom Drive speed with a mapped cap. Live cycling and My widget failed. An extra unsaved-trip check stopped before Save and exposed an overlapping directions warning.

In **Map → Joystick** at Ultra compact with the default shortcut and standard text, the expanded tray shrank from 202 to 104 pt. The collapsed bar and pad together take 82 pt. Steering, reopening, Stop and Cancel passed. See the [design guide](ELSEPIN-STYLE.md) and [change ledger](CHANGE-LEDGER.md) for the tested scope and remaining checks.

## Route review after build 145 · 25 December 2026 UTC

Use the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) for this work. The changes below are unshipped. Build 145 was the private package for that review. The opening artwork is a candidate and the decision is deferred.

Map dragging, Undo, the compact tray and per-leg speeds passed simulator checks. The [latest route checks](https://github.com/N3moStudio/Elsepin/actions/runs/51756854655/attempts/2) verified one-tap restoration of mapped limits during travel, GPX export and import through Files, and settings backup. The speed test retried to open the sample route. [Use usual speed and camera direction and zoom](https://github.com/N3moStudio/Elsepin/actions/runs/51747275747) passed on the same app code. The last change at `92deb3f` affected only the tests.

Before the targeted QA pass above, 208 of 228 standard-size UI checks had passed across review revisions, 18 had failed and two required iOS 27. The targeted work did not rerun the entire 228-case suite.

- In **Plan a route**, open **Options** for the single indented list. Use the main map pencil to draw a new route. **Next route** has a timer only for **After a delay**.
- In **Leg movement**, read **Route path** independently of pace. Keep path is selected first when relevant. **Road speed limits** sits below Add stop when at least one leg uses Drive movement. Read **Speeds along route** for planned speeds. Name the legs affected by the speed slider. Gaps use the driving speed for that leg unless edited. Label each by landmark and length, with its start distance secondary. They split at verified maneuvers and stops. A short gap with matching limits on either side may offer an estimate. The single Follow mapped limits switch preserves those choices when off.
- During a trip, use **⋯ → Mode & speed** for speed changes. The status line and recent speed are read-only. Recent speed estimates motion from accepted simulation updates. **⋯ → Route details** opens **Your route**. Opening it does not end the trip.
- See the [screen review procedure](SCREEN-REVIEW.md) and [test record](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/CHANGE-LEDGER.md). Leave real VPN handoffs, icon changes, gesture timing, device location and audio in Silent Mode for a signed phone.

## Private iPhone build 145 · 24 December 2026

[Elsepin 2.7.9 (145)](https://github.com/N3moStudio/Elsepin/actions/runs/51546359229) includes the revised Stop confirmation and the 15-second daisy Reel in the local IPA. The movie was added and the app signed ad hoc locally after the encrypted build. A fresh checkout has no private media. Device signing and an iPhone playback check are still required. Use build 146 or higher for another package. The public release is still 131.

## Daisies after Stop · 24 December 2026

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) adds a 15-second offline film after an accepted **Stop spoofing** from the map or Connection Doctor. A complete viewing unlocks Skip. Use the original daisy video. The earlier illustration is a simulator fixture only. A source build without the private film returns directly to the app. The local project has the creator’s clean H.264 Reel, including its original soundtrack. Redistribution rights are unverified. See the [change ledger](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/CHANGE-LEDGER.md) for verification.

## Stop confirmation · 24 December 2026

On the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) after private build 144, tap Stop on the map or in Connection Doctor. **Stop spoofing** is the neutral left action and **Cancel** is the blue right action. Cancel keeps the session running. The cellular warning allows for an existing pairing that may reconnect without Wi-Fi. The design guide links both simulator captures.

[Eight simulator checks](https://github.com/N3moStudio/Elsepin/actions/runs/51504027077) passed on iOS 26.5 at `d1d6b82`. One retry was needed to load a test route before tapping Stop. The panel is packaged in private build 145. Device testing remains outstanding.

## Private iPhone build 144 · 24 December 2026

[Elsepin 2.7.9 (144)](https://github.com/N3moStudio/Elsepin/actions/runs/51478457069) was verified and delivered privately. The package commit is `619f417` on `pickup/iphone-144`. It uses the app source tested at `9224a10`, Xcode 26.6 and the iOS 26.5 SDK. The app, widgets and Live Activities, and Share extension require device signing. Keep the external VPN setup. The experimental VPN extension is excluded.

The public release remains build 131. The walking fallback is acceptable if clearly labeled. Genuine bike directions and sustained speed on an iPhone remain unverified.

## Playback and cycling · 24 December 2026

The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) contains the fixes packaged in build 144. See the [test report](SCREEN-AUDIT.md) for attempts, toolchains and scope.

- **Plan a route → Edit speed → Keep path.** Show the actual path below a mismatched leg’s movement and speed. Use all legs for the summary. Never describe a walking-only itinerary as a cycling route. Reopening a mixed trip and recalculating all three legs both passed.
- **Cycling.** MapKit again returned driving directions for cycling in New York and Irvine, including a request with a departure time. Keep the labeled walking fallback and the access warning. Never accept a driving route as evidence of cycling.
- **Map → active route.** The simulator measured 71.65 mph then 90.29 mph against a 90 mph target. The first run stalled three times. The four-second stop passed. Preserve the stall guard, timing thresholds and dispatch logs. Check sustained pace on a physical phone.
- **Scope.** Across revisions, 99 of the original 100 UI checks and two additional checks passed. The unsigned build at `9224a10` passed 985 Swift and 173 script tests. Real pairing, a live tunnel, signed widgets and Live Activities, actual location updates and restoration after Stop still need a phone.

## Live Activities and simulator checks · 23 December 2026

These changes are on the [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) after private build 143. They are absent from the installed 143 package and the public release.

- **Tap a Live Activity.** The Lock Screen and Dynamic Island use iOS to open the containing app. An active session can open Connection details. A pairing or idle card leaves the current screen alone. Keep saved shortcut links and shared widget data separate. No signing link is required.
- **Settings → Connection → Connection Doctor → Extensions & signing.** Look for the widget extension and shared folder. If access is missing, check the signing advice there. Never collect signing URLs, profiles or pairing files.
- **[Test record](SCREEN-AUDIT.md).** The unsigned Release compile at `ef2403b` passed with 978 Swift tests. See the record for failures, retries, incomplete checks and the difference between simulated handoff and tapping a signed card. Playback timing and a real iPhone connection still need verification. No IPA was packaged.

## Pairing and starting points · 23 December 2026

- **Earlier private package.** [Build 143](https://github.com/N3moStudio/Elsepin/actions/runs/51234921861) is 2.7.9 with the pairing and starting point fixes from 141 plus the VPN changes. It uses Xcode 26.6 with older diagnostics. Check [the change ledger](CHANGE-LEDGER.md) for the source, alternate SDK test and simulator jobs. Reserve 144 or later for the next new package.
- **Real phone acceptance.** Keep the working provider. With no session active, run **Settings → Connection → Connection Doctor**. Look for **Developer service reached**. With the owner’s approval, test one non-sensitive point, confirm Apple Maps shows a fresh position there and tap **Stop**. Verify **Simulation cleared** and a new live Maps position. A clear acknowledgement alone proves only that iOS accepted the command. If a clear is pending, restore the same tunnel and retry it before any switch.
- **Keep a working connection.** An imported pairing worked with LocalDevVPN in one phone report. Keep the file private. A rejected iPhone pairing, an invalidated iOS Settings connection and a WireGuard profile failure are separate problems. Never ask for a pairing file, code or VPN keys.
- **Settings → Connection → Development tunnel.** A separate Clash Mi option exports a local YAML profile. Keep LocalDevVPN if it works. Do not switch during travel or before a clear is confirmed. See the [VPN guide](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/SETUP.md#clash-mi-on-review-builds-142-and-later). Check the selected provider in Connection Doctor. A saved pairing with a detected external tunnel can try the service without Wi-Fi. This does not guarantee the phone will accept it. Creating a new pairing still calls for Wi-Fi.
- **On a test phone without pairing.** Start a prepared route, open **Connection details → Pair on this iPhone** and check the same screen from Connection and Connection Doctor. After the Settings handoff the route should remain in preview. A pairing code takes priority over progress notifications. Older builds can pair through **Review setup checklist** if the other screen closes.
- **No pairing needed.** In **Plan a route → Start**, choose **Drop a pin on map**. Tap twice to move the marker, cancel, then repeat and confirm. Try **Use device location** with no fix and switch to a pin without waiting. A stored path must still ask before recalculation.
- **Evidence.** Simulator checks use synthetic responses. Treat pairing, a service check, an accepted location update and an accepted clear separately. Keep the public release and website unchanged.

## Cycling, upcoming stops and recovery · 19 December 2026

Read [the 137 screen guide](PHONE-137.md), [style decisions](ELSEPIN-STYLE.md) and [the review ledger](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/CHANGE-LEDGER.md). The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) has the [2.7.9 (137) private test build](https://github.com/N3moStudio/Elsepin/actions/runs/50555856666) from `4c65f52`. The app on main stays at 2.7.4 (131). No public release or website change.

- **Cycling.** Prefer a continuous ride over a ride with walking sections. A saved preference for walking can be switched off in the preview. A simple fallback can import a bike GPX. Neither live simulator run obtained cycling directions for the Irvine and New York examples. Apple returned automobile directions and Elsepin chose a labeled walking fallback. Do not claim live cycling is fixed.
- **On a trip.** Use **••• → Route details → Add stop ahead** to insert a wait on the current path. Change an upcoming wait there. A detour still requires ending movement and checking the new start. [Setup and recovery](https://github.com/N3moStudio/Elsepin/actions/runs/50554604571) passed on the iOS 27.2 simulator. Keep the map and distance in view. Reconnection waits for Resume.
- **Phone checks.** Actual cycling, delivery of notifications, widgets after signing, tunnel recovery and Control Center return are still open. The standalone road data, GPX and crosshair checks remain in [the previous guide](PHONE-136.md).
- **Reminders.** iOS 26.5 accepted registration. iOS 27.2 simulator registration still returns “Source is not authorized” even after granting permission. The [test on the packaged source](https://github.com/N3moStudio/Elsepin/actions/runs/50555786575) saved a disabled reminder on request, reopened it with its switch off and deleted it. The same run passed GPX import from the Library.
- **Verified on a paused trip.** The [iOS 26.5 simulator](https://github.com/N3moStudio/Elsepin/actions/runs/50556186734) added a stop ahead, changed the wait to pass-through and returned to the paused trip with Resume and Stop available. Changes since packaging are tests and documentation only.

## Phone fixes and state maps · 19 December 2026

Read [Elsepin style and decisions](ELSEPIN-STYLE.md) and the [screen-by-screen phone checklist](PHONE-136.md) before editing these screens. Keep both up to date. Check the project and build number on the actual branch before describing an installed version.

- **Branch.** The [review branch](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) contains the 2.7.9 (136) changes. The app on main remains 2.7.4 (131). Updating this guide does not publish the test app or change the website.
- **Built for review.** Settings A, Session safety, a scrolling Library selector, direct GPX import, corner drags with Undo, an open black crosshair, passive active-trip text and cycling response handling. The chosen connection recovery direction is still Stay on the map.
- **Maps.** A driving preview can download and reuse recorded limits from the [50-state data branch](https://github.com/N3moStudio/Elsepin/tree/data/us-road-limits-20260810). All 50 public files matched their pinned SHA-256 checksums. The Newport sample matched 2,201 of 2,311 m using the recorded California map. [Gap study](ROAD-GAP-CHECK.md) covers 1,076,803 groups of federal road sections. Neighboring speeds are context only. A gap uses the chosen target and stays out of the mapped percentage.
- **Simulator evidence.** The [iOS 27.2 check](https://github.com/N3moStudio/Elsepin/actions/runs/50536901126) confirmed downloading California, reopening the drive with the same coverage, dragging corners and using Undo in both map sizes. On [iOS 26.5](https://github.com/N3moStudio/Elsepin/actions/runs/50537936066), the trip card stayed passive, Route details opened from its menu and the reminder editor saved and removed recurring alerts. The [iOS 27.2 simulator](https://github.com/N3moStudio/Elsepin/actions/runs/50534417132) rejected notification registration twice with `UNErrorDomain 2003`. Keep this open pending a device check.
- **Evidence and open checks.** Follow the [review ledger](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/CHANGE-LEDGER.md) for exact runs and exceptions. Verify the original cycling route, signing, connection recovery and return from Control Center on a physical phone. Keep unrelated experimental and widget requests on hold.

## Test build 135 · 18 December 2026

[Phone review and signer help](PHONE-135.md) · [Private test package](https://github.com/N3moStudio/Elsepin/actions/runs/50225242177) · [Simulator and connection checks](https://github.com/N3moStudio/Elsepin/actions/runs/50225238111)

The latest iPhone walkthrough reached the map and completed the tour. Shared widget storage was unavailable. A failed walk disabled the leg editor. Build 135 adds per-target signing profile checks, makes the leg editable after a failed directions request, replaces planner zoom with a stop cycle and removes the duplicate destination search. New defaults are five seconds for Teleport undo and both Live Activity service statuses hidden. Explicit choices stay saved. All eight focused simulator checks passed across the initial run and a [test-only scroll correction](https://github.com/N3moStudio/Elsepin/actions/runs/50227889295). The signer still has to grant shared storage on a real installation. No public release or website change.

## Test build 134 · 18 December 2026

[Phone guide](PHONE-134.md) · [Encrypted test build](https://github.com/N3moStudio/Elsepin/actions/runs/50197191174) · [Test evidence](CHANGE-LEDGER.md)

Build 134 includes the connection, route and Settings changes in 133. The Settings pass aligns the icon column and section dividers, removes gray backgrounds from ordinary connection actions and keeps the outline on the speed reset. Live Activities and recent history reveal their dependent options when enabled. A full shortcut panel explains how to make room. The new simulator checks exercise light and dark Settings, Live Activities and the connection screens. No public release or website changes.

## Test build 133 · 18 December 2026

[Phone review steps](PHONE-133.md) cover the existing WireGuard profile, the saved pairing and the route and Settings changes. The encrypted [test IPA](https://github.com/N3moStudio/Elsepin/actions/runs/50190005918) was built from 3931dc0. This is a review build. No public release or website changes.

- The local WireGuard helper now supports the second connection requested by the native pairing library. A setup failure no longer points to the pairing file by default. **Pair again** starts the pairing flow. The default IPA uses the external WireGuard app.
- Connection Doctor replaces Connection help for device sessions. Control Center returns skip history and deleted-item maintenance. The map still waits for an iPhone acknowledgement before reporting success.
- The tutorial counts nine screens. Settings groups Teleport undo with safety, Trip recovery with device connections and the map’s Low Power Mode switch with movement. The switch follows iOS until overridden.
- Per-leg speed editing has a visible label. Route actions use the full row. Route planning and route starts leave the recent pin list alone. Search history shows unsaved trips by endpoints. Search area appears only while searching on a prepared or active route or while a filter is applied.

## Test build 132 · 16 December 2026

[Where to find each change on iPhone](PHONE-132.md) includes the WireGuard steps and a LocalDevVPN check. [Test evidence](CHANGE-LEDGER.md) tracks the review branch. No release or website change.

- The setup checklist can check a running LocalDevVPN session even if the helper has no launch shortcut. A verified connection still requires the paired service to answer. A single retry covers a transient tunnel error within the same deadline.
- Library → Routes → ••• → Manage reminders supports multiple times and repeating weekdays. The Library has All reminders. Opening an alert still requires a manual start.
- In Mode & speed, set the target first. Follow mapped limits caps the target and enables stretch settings. Switch it off for one target across driving sections. Reset restores the usual target. Turning off simulated traffic keeps planned waits.
- Road limits lists distance ranges with missing data on partially matched drives. Per-stretch speeds are local to the plan. They never count as road coverage.
- Import from Maps stays above Summary. Build route opens the plan. Preview uses local playback and sends no location. Reorder remains beside Stops for an eligible plan with two to eight intermediate stops.
- Map recovery offers explicit actions for interrupted trips, pending clears and retries. Find the detailed status in Settings → Connection → Connection Doctor.

### Simulation scope

Optional pace changes use distance bands, lower mapped limits when enabled,
and the chosen target elsewhere. The 50 mph threshold approximates road type.
Slower approaches to mapped maneuvers can receive simulated waits. A planned
stop takes priority. Preview and recovery reuse the same pattern for this drive.
Saved routes keep their personal stops only. No live traffic or signal feed
is requested. Mixed-mode plans retain individual leg speeds and omit traffic.

## Historical records · 14 December 2026

See [project history](history/README.md) for earlier revisions and test outcomes.
The index contains 434 workflow runs, 650 revisions, and 176 artifact records. Use the current [Actions runs](https://github.com/N3moStudio/Elsepin/actions)
for new checks. The previous IPA stays on its original licensing and update behavior.
The website and original download tags remain unchanged.

## Combined source and releases · 14 December 2026

The illustrated README, app, tests and build workflows now live alongside
the existing releases in N3moStudio/Elsepin-Releases (ID 1435164582). New contributions follow the [Elsepin Source License](../LICENSE).
Previously published [MIT grants](../LICENSE-MIT) stand. The website and brand keep separate terms.
The website tree, existing release tags and IPAs are unchanged. [Source history](history/README.md)
records previous branch tips, revisions and workflow results.

The next build uses the stable repository ID for update checks and accepts
both names. See [update compatibility](UPDATES.md) before the owner renames
the repository to Elsepin. After the rename, check Render's linked repository
and the public download. Use a higher build number for the next IPA.
[Build 131](history/runs-2026-12.md#run-49347823225)
predates this move and remains a private test package.

## N3mo Studio source · 14 December 2026

This repository starts from [the Build 130 source and documentation](history/commits-2026-12.md#revision-b5632fc567b8).
Earlier branches and test runs remain in the original repository. See the
[change ledger](CHANGE-LEDGER.md) for earlier work and [credits](../NOTICE.md)
for authors and license terms.

The 2.7.4 (131) candidate updates the LocalDevVPN status hint and accepts
IPv4 prefixes copied from the helper. Validate it with the [phone checklist](PHONE-131.md).
Keep the website export separate from app resources and keep private signing data outside this tree.
A source version is not a public release.

## Build 130 · 2.7.3 · 13 December 2026

The [private test IPA](history/runs-2026-12.md#run-49234561720)
uses `a2adc3e` on `codex/recovery-130`. Follow the
[13 phone checks](PHONE-130.md) to find each new screen. Steps 1–8 work before
starting a session. Steps 12–13 cover a lost connection and an unconfirmed
clear. The [change ledger](CHANGE-LEDGER.md) records the package and test runs.

Keep ElsepinActivity, ElsepinShare and the same App Group when signing.
Verify saved widgets, sharing, notification delivery, reconnect and Stop
on a test iPhone. A simulator cannot confirm real pairing, GPS behavior
in other apps or battery consumption. This build uses the regular package.
There is no experimental packet tunnel extension.

At that point the source used the [MIT app license](../LICENSE-MIT), separate
[website and branding terms](../NEW-ADDITIONS-LICENSE.md) and four
website screenshots in the README. Build 130 remains on the test branch.
Official downloads and the live website did not change.

## Build 129 · 2.7.2 · 13 December 2026

The [private test package](history/runs-2026-12.md#run-49168589727)
comes from `3d11f7f` on `codex/my-widgets-129`. To try it, save a pin or route
and open **Settings → Home Screen widgets → My widgets → New widget**. Each
layout holds up to four places or routes. Tap two tiles to exchange them.
The [widget guide](WIDGETS-AND-AREAS.md) explains how to add separate copies
and change colors. Garden loop and Weekend are examples from simulator data.

Keep ElsepinActivity, ElsepinShare and the same shared App Group on all three
targets when signing. Check that a saved layout appears under **Edit Widget**
on the phone and updates after a change in the app. Widget taps still require
confirmation in Elsepin before movement. See the [change ledger](CHANGE-LEDGER.md)
for coverage. No merge, public release or website update.

## Build 128 · 2.7.1 · 13 December 2026

The [private package](history/runs-2026-12.md#run-49155141536) comes from `2cdb629` on
`codex/phone-polish-127`. Build 127 was
withdrawn after an iOS item provider test caught an Apple Maps handoff issue.
The [phone guide](PHONE-128.md) covers installation, Connection Doctor,
manual speed, reordering stops, motion previews, reminders and shortcuts.
[Trip-time matching](TRIP-TIMING-RESEARCH.md) remains a separate proposal.

The [new feature tests](history/runs-2026-12.md#run-49154349300) and [signed regression checks](history/runs-2026-12.md#run-49152065212)
use a disposable iPhone simulator. See the [change ledger](CHANGE-LEDGER.md) for
scope and remaining device checks. No public release, website update or merge.

## 2.6.7 (126) and 2.6.6 (125) · 13 December 2026

Build 126 includes the road and widget changes. The [private test package](history/runs-2026-12.md#run-49090684226) was produced from `a0b0591` on `codex/widget-kit-126`. Its SHA-256 is `36e307da2d73a522e9a514b12a22075d67b9d940aa401bf61bf4fbe07dd66e06`. The verified host, widget extension, App Intents configuration, Metal library, Rust exports and helpers are in the IPA. The temporary encrypted pickup was removed after verification. This candidate uses the standard installation with no experimental tunnel extension. No release, main branch or website change.

- The [widget run](history/runs-2026-12.md#run-49090557099) passed 871 Swift tests, the production compile, four UI tests on an iPhone 17 simulator with iOS 26.2 and a check of the installed widget types and Edit Widget parameters. See [Home Screen widgets](WIDGETS-AND-AREAS.md). Re-signing must preserve the extension and shared App Group. Physical device validation remains separate.
- The [system Home Screen check](history/runs-2026-12.md#run-49092172381) from `9b95e8e` changed only the UI test since packaging. The iOS gallery presented four sample screens. SpringBoard installed the medium Saved shortcuts widget with all four fixture links and the Lagoon grid while the app stayed Porcelain. WidgetCenter returned `LocusLibrary`. Editing individual copies on a re-signed phone still needs a phone check.
- The [Build 126 drive run](history/runs-2026-12.md#run-49090559559) passed all nine UI checks and 32 Swift/Rust parity cases. Simulator medians in milliseconds for Swift and Rust were 3.894 and 0.736 on dense input, 7.489 and 5.489 on the long route, and 0.571 and 0.602 on sparse input. The 90 mph test averaged 89.50 mph over 28.28 seconds with no movement during 4.87 seconds of settled pause.
- [Build 125](history/runs-2026-12.md#run-49087184421) used `1aad77a` on `codex/drive-speed-125`. SHA-256 is `8ec133b5bbce068545bf7a4fbd2787cb9210da800f45f86ff91f0e35d5f99884`. The [first drive run](history/runs-2026-12.md#run-49086491924) passed seven UI cases. The [focused recheck](history/runs-2026-12.md#run-49088780081) passed both remaining cases after correcting assumptions about visibility of the practice button and travel after a timed stop.
- [Drive and Google Maps import](DRIVE-ACCURACY.md) now use optional recorded-only road packs. The app keeps missing limits blank, offers a manual target and continues to apply lower mapped limits. The 50 compact files retained 32,608,659 numeric records and removed 40,620,435 missing and 1,702,474 ambiguous records. No datasets are bundled. The 49,189 federal comparison paths had 48.2% of their length matched. Of that matched distance, 82.8% agreed within 1 mph. Results from these samples can differ from actual posted signs.

## Phone connection trials · 2.6.5 (124) and 2.6.4 (123) · 12 December 2026

Use the [phone checklist](PHONE-CONNECTIONS.md) for the two private packages
built from `4c040d9` on `codex/connection-lab-123`. Use one at a time. Both have
the same app ID. No change was made to the public release, website or main branch.

- Build 124 includes an experimental packet tunnel. Signing must preserve and
  authorize both the host and extension. Build 123 is the fallback for a signer
  that cannot handle that extension.
- Both offer a direct check on this iPhone's own Wi-Fi address and an external
  WireGuard option with restart handling. An existing LocalDevVPN installation
  remains usable. No additional computer or remote peer runs these checks.
- Test the built-in connection with other VPNs off. A fresh extension response
  and an authenticated service check are separate milestones. A successful
  check does not demonstrate a location change or clear.
- See the [verification record](CHANGE-LEDGER.md#builds-123-and-124--12-december-2026)
  for the scope of automated checks. Phone signing and physical operation
  still require verification.

## Phone review · 2.6.3 (122) · 12 December 2026

The private test build comes from `4cfedce` on `codex/session-safety-spotlight`.
See the [verification record](CHANGE-LEDGER.md#build-122--12-december-2026)
for native results and physical-device checks. The public release, website
and main branch are unchanged.

- New installs start with Porcelain and Liquid Glass. The intro keeps its
  original artwork. Saved themes and surfaces survive the update. Sand is
  available under Settings → Appearance → Theme.
- Both opening questions support multiple answers. Continue confirms each
  selection. Including the restricted answer still locks the app on Continue
  and plays a short bundled voice clip. The countdown is gone. Question pages
  push horizontally in 340 ms, with fixed Back and Continue controls. Back
  restores earlier answers. Reduce Motion skips the animation.
- Settings → Safety & guidance → Replay tutorial opens the tour for the active
  map view, even during a held session. The sample place card and route controls
  illustrate the real layout without sending location commands. The Settings
  steps highlight their destinations. Settings groups share the active theme,
  and the preset reset has a visible button.
- Simple and Advanced share the selected place card. Tap the name for an
  address, the bookmark to save, or X to dismiss the selection. Advanced
  keeps drawing and map layers. The map asks for confirmation before a manual
  stop. Session safety can still send its timed clear request directly.
- Library → Favorites → Edit order supports mixing pins, routes and areas.
  The default stays grouped. The custom order is local to the active workspace.

## Floating cards, map status and connection choice · 12 December 2026

[Private test package 2.6.1 (120)](history/runs-2026-12.md#run-49022234764)
was built from `ddc4a77` on `codex/session-safety-spotlight`. It has ad-hoc
signatures and needs provisioning on the owner's device. No public release
was made. The speed controls and provisional duration pickers stay as they were.
See the [verification record](CHANGE-LEDGER.md#build-120--12-december-2026).

- Both maps show a compact green check for a recent accepted simulation
  update. Tap the check for Connection details. Tap the turn for directions.
  The scale and separate update row are gone. Both tours explain the check.
  Both route menus offer Mode & speed, Route details and End route and hold
  location. Advanced keeps its own map tools outside that menu.
  Liquid Glass is the default for fresh installs. Existing preferences persist.
  Both active maps omit Search along route. Adding or replacing a stop in
  a planned route still uses the route-aware stop picker.
- Check-ins, deadline progress, retry and confirmation use compact floating
  cards. A successful clear command and a fresh, unflagged iPhone reading
  are separate results. A fresh contradictory reading restores the unfinished
  marker and the option to retry. Elsepin cannot inspect another app’s cache.
- Setup supports an installed LocalDevVPN and an experimental WireGuard
  option. Profile export requires an explicit action. The keys live in the
  phone’s Keychain. Keep the exported client profile private and delete the
  file after import. See [setup](../SETUP.md#wireguard-setup),
  [privacy](PRIVACY.md#what-confirmation-means) and the
  [local interoperability check](../Vendor/RouteIndex/README.md#local-wireguard-helper).
- Hardware acceptance remains open. Verify profile import, paired developer
  connection, backgrounding, app termination, a fresh clear after relaunch,
  and stop with location permission granted or denied on an actual iPhone.
  Simulator attachments show validation data and exercise no real device.

## Session safety and guided setup · 12 December 2026

Branch `codex/session-safety-spotlight` starts at `bd6cd3e`. The initial pass retained the existing speed controls and map layouts. The temporary
duration menus are pending design review. Do not treat them as approved.

- `FirstRunView.swift` presents the map choice, comparison and required safety
  acknowledgment before connection setup. The Terms of Service cover emergency
  location uncertainty and limitations of liability. Obtain legal review before
  relying on the terms. The notice is available in Settings at any time.
- `SpotlightTour.swift`, `RootView.swift` and `SettingsView.swift` guide people
  through the map and real Appearance, Connection and Session safety screens.
  Tour examples do not issue location commands.
- `SessionLifetime.swift`, `SpoofSession.swift` and `SessionNotifications.swift`
  implement the wall-clock schedule, location write guard, recurring check-ins
  and clear acknowledgement. See [setup](../SETUP.md#session-safety),
  [privacy](PRIVACY.md#emergency-location) and [backup compatibility](BACKUPS.md#session-safety-preferences).
- [Initial verification](history/runs-2026-12.md#run-48952071403)
  at `a2384af` passed the unsigned build, 806 Swift tests, 143 script tests and
  six simulator tests. Visual review caught the map mode picker behind the
  Appearance tour card. The follow-up scrolls it into view and checks visibility.
- [Follow-up verification](history/runs-2026-12.md#run-48953908142)
  at `284b9ab` passed the unsigned build, 806 Swift tests, 143 script tests,
  the helper jobs and 11 of 13 standard-size UI cases. Both tours, pairing
  demo, six map states and safety timer outcomes were captured on iPhone 17
  simulator with iOS 27.2. Two UI tests assumed an old Cancel button after
  saving or a button-only query for the Settings link. Both passed in the
  [focused recheck](history/runs-2026-12.md#run-48956250771)
  at `57ecf13`. The recheck changed the tests and workflow only. All 13 focused
  cases passed across these runs with identical app code.
- The simulator uses a dummy pairing provider and accelerated session boundaries.
  Test signing, iPhone pairing, notification delivery, actual clear responses
  and suspend/resume behavior on hardware before shipping. No inference about
  dispatchers’ location data follows from simulator tests.

## Build 119 map views, names and backup export · 11 December 2026

The changes follow build 119. The feature originated in
the post-119 working copy at `91bc09e` on top of `fdc6b21`.
Integration and validation use the original Elsepin repository. This work
does not package a new IPA. Use the next available build number when packaging.

### Implemented

| Item | Change | Files |
| --- | --- | --- |
| 1 Simple map | `MapViewMode` stored inside the existing `locus.mapInterface` value. Settings → Appearance → Map view (Simple \| Advanced), separate from Map surfaces. Simple shows search, recenter and a quiet idle hint; place preview card with Teleport here, Route here and a Save pin star; a compact summary keeps distance, progress, Pause/Resume, Stop and directions. Tap the destination for details. Stop stays available while holding a location, including under a selected place or prepared route. Search and map tap share the preview. Route here stages the normal preview with `RoutePlanner.previewPlan` instead of opening the full planner; with no route origin the planner stays open as an explicit recovery, and a failed build reopens it with the error, never a dead end. Missing or unknown values open Advanced. Presets and Minimize UI are never rewritten. | `Shared/MapInterfacePreferences.swift`, `Elsepin/Support/SessionPreferences.swift` (existing load), `AppearanceSettingsView.swift`, `MapHomeView.swift`, `RootView.swift`, `RoutePlaceSearchSheet.swift`, `RoutePlanner.previewPlan`, `SpoofSession.clearPinPreview()` |
| 2 Liquid Glass | Map labels and map controls drop the opaque theme inset and 1.5-point rim. They keep the map visible through a regular native glass center and a 0.5-point adaptive hairline. Solid, Reduce Transparency, Increased Contrast and pre-iOS-26 paths unchanged. | `Elsepin/Support/Theme.swift`, `Shared/MapSurfacePolicy.swift` |
| 3 Save pin | Star, Simple place card, map-level recent pin and along-route Save pin use a compact 230-point naming card over the map instead of a medium or full-screen sheet. Quick editor scrolls for the keyboard, keeps the draft identity and coordinates, and has Cancel/Save identifiers. Search closes before the card opens. | `PinEditor.swift`, `MapFavoriteButton.swift`, `MapHomeView.swift`, `RoutePlaceSearchSheet.swift` |
| 4 Names | One 60-Character cap for new and explicitly renamed pins, routes, stop labels and areas (`String.count`). Over-limit input is shown and blocked, never clipped. An unchanged legacy name over 60 stays valid, including a long stop label from an older trip. Generated route duplicates shorten only the generated copy to fit, and provider/file names keep the stored 120 limit. Stored compatibility checks are unchanged. Compact destination labels use one line with a tail ellipsis and open route details on tap. | `Shared/NameLimits.swift`, `NameLimitCaption.swift`, `PinEditor.swift`, `SavedPlaceEditorSheet.swift`, `NamedAreasView.swift`, `TripViews.swift`, `RoutePlannerSheet.swift`, `RoutePlaceSearchSheet.swift`, `RoutePlacesEditor.swift`, `SpoofSession.swift`, `TripLibrary.swift`, `RoutePlanner.swift` |
| 5 Backup export | “Export this backup?” is anchored to the Export backup row, not the screen. The row is full-width, semibold and accent-tinted with an identifier. The duplicate-export guard and scope/file behavior are unchanged. | `LibraryBackupView.swift` |

Item 6 is a separate proposal in [Maps paste / import](MAPS-PASTE-IMPORT-PROPOSAL.md).
The four-state sketch is in [Simple map states](BUILD-119-MAP-SIMPLE.md).

### Integration checks

Simple previews use the selected pin ID and session command generation.
A dismissed or replaced request cannot present its result or an error over a newer place.
The validation simulator provides delayed directions, a held origin and a missing origin.
Save tests read persisted names and coordinates in a fresh process.

[Map validation](history/runs-2026-12.md#run-48931082984)
at `7b5e1a7` passed all 16 simulator checks, 797 Swift tests, and the unsigned
app and extension build. All 143 Python tests passed. The generated project
matches the one checked in here. [Backup validation](history/runs-2026-12.md#run-48930742922)
at `91bc09e` passed all three file and export tests. No backup code changed after that run.

The native tests use standard iPhone text size. A partial sheet drag followed by
release tests snap-back. Continuous reversal under one finger and device pairing
still require a physical phone.

## Build 117 · Map and Settings baseline

Build 117 uses build 115 (`32cbc14`) as the visual reference for Map and Settings. Afterhours, the coastal welcome and the four search-free Library tabs carry forward. Expanded pin and route folders indent their children. Map search shows the selected icon. The zoom ruler keeps its original width calculation with space below the rule. Settings uses grouped rows and swipe removal for panel shortcuts.

First run has four use choices and three comparison priorities. The comparison leads to the iPhone setup checklist. People can verify the connection or choose Set up later to open the map. An interrupted checklist resumes on relaunch. The fourth use choice immediately shows a full-screen restriction for this app installation. The marker is stored in the app’s private Application Support directory and excluded from backup. Removing the app and its data clears it. The website and public stable release are managed separately. The first question gates Continue for three seconds. Selecting the restricted answer shows a separate countdown, followed by a visual message. A locked relaunch opens the final screen directly.

## Website comparison and appearance · 10 December 2026

The website now compares Vanish Mobile, Ghost Me, and Elsepin using their published prices and documented features. Its Appearance studio shares one local icon preference across the landing page, guide, privacy page, and credits. Four native captures show the map, planner, active trip, and Library. The setup guide includes FlareStore installation from iPhone and a desktop signing option. [Website verification](history/site/VERIFICATION.md)

## Private build 115 and live appearance studio · 10 December 2026

Build 115 replaces the first-run explanatory copy with two short questions and a dedicated nine-feature comparison of Vanish Mobile, Elsepin and GeoPort for iOS. The empty Library shows full-width Find a place and Create a route actions. Category dividers sit between the cells. The private iPhone package uses native source `32cbc14`. Both arm64 executables have encryption ID zero. The original test IPA had a seven-day retention window. [Build reference](history/references.md#run-48661331968)

The iOS 26.5 simulator completed the six guided cases and produced 15 clean screenshots. The save-a-place journey needed one retry while opening the search field. The production device build and all 780 Swift tests passed. [Simulator checks and screenshots](history/runs-2026-12.md#run-48661815160) · [Device compilation](history/runs-2026-12.md#run-48661271356)

The iOS 27.2 suite passed five of the six cases, including the active-route case on retry. The large-text case initially timed out during a diagnostic accessibility query before reaching onboarding. Screenshot validation now checks the actual pixels for the diagnostic banner. The isolated large-text journey passed on the same iOS version. [iOS 27.2 focused rerun](history/runs-2026-12.md#run-48669227777)

The public site includes the ten-row comparison, in-place photo previews and revised studio materials and tab bar. Its export passed 10 Python tests, 51 browser checks and 29 accessibility scans. Final production pages, scripts, images and GitHub artwork matched their verified source files. [Website](https://elsepin.onrender.com/) · [Public website commit](https://github.com/N3moStudio/Elsepin-Releases/commit/55319ac581af899c15195d6d5d75f1159bca6575)

## Guided welcome and website · 10 December 2026

The build 114 UI candidate on `codex/guided-first-run-114` offers a skippable welcome, two needs questions and a three-app comparison. Settings → Welcome guide lets an existing installation replay it. Native source `8277fe332ce217e4e3ceb1f67cebe04d135e2fdc` passed device compilation, 780 Swift tests and five focused iPhone UI journeys, including a pixel check for the Ready artwork. The build was validated without packaging an IPA. [Native checks and 13 clean screenshots](history/runs-2026-12.md#run-48653288146)

The approved public website export is live at [Elsepin](https://elsepin.onrender.com/), from the [website-only production revision](https://github.com/N3moStudio/Elsepin-Releases/commit/c4502616dbc49f56d26c32cc1e47da7edfdb2560). The [public GitHub project](https://github.com/N3moStudio/Elsepin-Releases) links to the site and carries the clean screenshot strip. The optional GitHub Pages workflow is ready for an owner to enable Pages. See [screenshot sources](history/site/SCREENSHOTS.md) for future exports.

## Private build 112 candidate · 5 December 2026

The codex/build112-session-map branch starts at verified build 111 commit 1abb36a4b0254efc6807688fec12a8630aca4c44. Stop now ends local movement immediately and keeps an unacknowledged clear available in Connection details. Fresh Teleport checks bootstrap availability and expires stale requests. The candidate also changes joystick tracking, preset preview and controls, Appearance migration, and direct Wi-Fi diagnostics. See the [interaction audit](UI-POLISH.md#build-112-interaction-audit). The candidate requires exact-source native verification and encrypted pickup before device acceptance. The one-minute VPN startup test provides signing evidence only.

Build 111 on `codex/build111-route-map` integrates the leg editor, acknowledged route jumps, map presets, compact sizes and experimental VPN visibility. New directions is the default across routing families. Restore is a separate choice while the movement mode is stable. In Settings, the circle on Appearance toggles Minimize UI, and Display & alerts contains its presets. Enable the optional shield under Development VPN (Experimental). Speed is available in Panel shortcuts.

The first build 111 simulator pass confirmed the leg, preset and VPN flows. A follow-up fixes the compact-size and reset interaction checks, waits for sheet dismissal before consuming a jump acknowledgement, and uses per-capture XCTest attachments for turn measurements. At high speeds the visible marker can trace short, verified corners between two acknowledged positions. Native write cadence stays independent of this display animation. Verify the close-turn appearance on a signed phone. The build 108 Files-picker restore journey still needs its own verification. [First candidate run](history/runs-2026-12.md#run-47437076048).

Build 110 development adds a **Development VPN** Settings row, compact map shortcut and explicit direct Wi-Fi test. A successful pairing handshake to the iPhone’s own Wi-Fi address enables selecting that path for the real Teleport and Stop commands. Physical verification remains open. The one-minute signing test is a separate option. [Device steps](DEVELOPMENT-TUNNEL.md).

The opt-in VPN now has a one-minute connection test, native iOS status, cancellation, disconnect and removal in Settings. Signed-device acceptance and developer traffic remain open. Use the [prototype handoff](DEVELOPMENT-TUNNEL.md) for scope and device steps.

## Earlier provider signing check

The separate tunnel branch has an opt-in, unsigned Release build and passing Settings and recovery UI checks at `72c1d01`. The probe changes no traffic routes. The next check requires iOS VPN consent and a provider execution receipt from the owner’s signing method. [Handoff](DEVELOPMENT-TUNNEL.md) · [Native run](history/runs-2026-12.md#run-47300075527).

## Development tunnel experiment · 4 December 2026

On `codex/development-tunnel-settings`, Settings → Connection → Development tunnel
shows the external provider and a matching-address observation. The LocalDevVPN action
uses the same launch/install behavior from Settings and Connection help. The advanced
address editor moved to this page. The phone still needs to verify the handoff, the
interface copy, and a real setup check. Windows passed 135 Python tests and the app
identity, appearance, and helper archive checks. The native simulator tests for
Settings and Connection help still need a run. See the [provider handoff](DEVELOPMENT-TUNNEL.md)
for configuration ownership, verification and pending signing work. This branch is
separate from the Build 108 candidate below.

## Build 108 pickup candidate

Continue on `codex/build108-phone-feedback`. The loaded-map joystick check passed with all three target speeds on the implementation at `34a1333`. The candidate retains all native coordinate acknowledgements, updates app-wide joystick status at second resolution, and combines visually subpoint motion until the map marker moves a full screen point. Lock screen, network transitions and physical motion remain signed-phone checks. Require production and the full iOS 26.2 suite on the same source before activating the encrypted delivery binding. [Focused evidence](history/runs-2026-12.md#run-47286704677) · [Checklist](BUILD-108-CHECKLIST.md).

## Build 108 verification handoff · 3 December 2026

Continue from `codex/build108-phone-feedback` at `d4afdcb7079926c0afd0f260e143075b4ac79c99`. The previous full candidate passed 34 of 37 UI methods. Its two marker failures came from a readiness check on the native segmented control. Six direct user taps now pass on the marker confirmation branch. An independent XCTest method for each map workload retains the first and repeat results within the original time limit. All three still run in full verification. [Earlier full result](history/runs-2026-12.md#run-47264128853) · [Focused result](history/runs-2026-12.md#run-47273246446) · [Current full run](history/runs-2026-12.md#run-47274934273).

The joystick now uses the native acknowledgement time for elapsed movement and discards timing debt after a stall. With the real map open and a synthetic adapter, the two post-fix 200 mph observations were 199.72 and 198.83 mph. Both recorded 11 updates against a minimum of 12. Preserve this failure in the performance handoff. Signed-iPhone cadence, apparent motion, heat, force-quit and network transitions still require the phone checks. [Timing fix trial](history/runs-2026-12.md#run-47271725124) · [Render cleanup trial](history/runs-2026-12.md#run-47274300548).

## Build 108 native checkpoint · 3 December 2026

Continue from `codex/build108-phone-feedback`. Source `6ecbcf5be24ff4926ee924714a76041d452cd94c` passed production verification. Its iOS 26.2 functional job reported marker and map-zoom failures after successful startup. Independently, the launch/tab benchmark and selective settings backup passed. Compare the failing assertions with the passive control-event and zoom diagnostics before changing either control. The local screenshot-coverage commit `6376644` adds synthetic evidence for the held label, width setting, restored route and active map at two zoom levels. The working build 107 IPA and empty encrypted-pickup binding remain available. [Full run](history/runs-2026-12.md#run-47255364137) · [Focused diagnostic](history/runs-2026-12.md#run-47260463219).

## Historical checkpoint · Build 108 · 3 December 2026

`codex/build108-phone-feedback` source `4e0236d2e970df4b01b99012208afb9e4d72a68c`
passes 131 local Python checks, identity, generated-project appearance and helper
archive checks. The earlier native diagnostic at `7989811` passed production and
the live Rust-link check, 757 Swift, 131 Python, seven Rust and host/simulator adapter
checks. On iPhone 17/iOS 26.2, 30 UI methods passed and two named assertions failed.
See the [change ledger](CHANGE-LEDGER.md) for the failure locations and repairs.
[Native diagnostic 47242770806](history/runs-2026-12.md#run-47242770806).

The focused map recheck uses `1bb00b5` on a separate branch. Its status was in
progress at this checkpoint. Packaging requires both native jobs on the exact
candidate source. The independent encrypted pickup controls are prepared at
`31a3d65` with an empty source/run binding. The candidate has no verified IPA.
[Focused recheck 47251029370](history/runs-2026-12.md#run-47251029370).

Track the remaining native, simulator and signed-phone work in the
[Build 108 checklist](BUILD-108-CHECKLIST.md). The [map measurement plan](BUILD-108-MAP-VALIDATION.md)
defines the timing and process metrics. The [transport evidence](BUILD108-TRANSPORT-SIGNING.md)
records the external LocalDevVPN fallback and signing boundary.

## Verified local fallback · Build 107

The 20,331,691-byte `Elsepin-2.6.1-build-107.ipa` is locally verified and remains
available. SHA-256 `66f56f9c6b3f72e9b69e6549d7ca7cc06eab9b0e7a0d598bffaefa92c01d6560`.
Its ciphertext pickup was deleted after the verified receipt. Preserve this IPA
until its replacement is verified. [Package, receipt and cleanup record](../PROJECT_STATUS.md#last-verified-package--build-107).
