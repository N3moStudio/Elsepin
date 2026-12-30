# Elsepin 2.7.9 (177) · Follow-up audit after cellular setup

The starting point was [build 176](https://github.com/N3moStudio/Elsepin/tree/ab5e27c) on the development branch. The [screen results](NATIVE-RESULTS.md) distinguish what ran on a simulator from the local checks below. The [change ledger](../docs/CHANGE-LEDGER.md) records the implementation. This is a focused regression pass on an app-wide review.

## Scope

We parsed 406 tracked Swift files and checked references to production code. Feature reviews covered 241 production Swift files across the app, shared models and extensions. The reviewers followed the related Swift tests, Windows and cloud helpers, Rust route indexing and distribution scripts. A reference count alone cannot prove that a declaration is unused. We kept system callbacks, protocol implementations, validation probes, old data formats, aliases and attribution. We removed an unused branding view, a redundant icon definition, unused geometry and an unreferenced location check. The native app remains SwiftUI with the existing Rust work. We kept the Ultra Compact layout.

## Changes and checks

| Area | What could go wrong | What changed and how to check it |
| --- | --- | --- |
| Stop and setup | A timed-out clear could lose the pairing needed for a retry. | `SpoofSession`, `SetupConnectionModel`, reset and workspace controllers block destructive changes and ordinary probes until Stop is resolved. Keep the repair and Retry clear paths. Exercise both a rejected clear and a relaunch. |
| Moving and held sessions | A slow callback could disconnect an on-time write. A late write could revive a dropped session. | `LocationEngine` and `SessionLifetime` use the time the device service accepted the write. Eight simulated orders cover moving and held sessions, on-time and late results, and the monitor or callback arriving first. A replacement session owns a new token. |
| Recovery and logs | A retry could make an old reading appear current. A Stop request or an old saved receipt could be counted as a new confirmation. | `LocationVerification`, `SessionDiagnostics` and `SessionTimeline` keep failed intervals unconfirmed. Distinguish an accepted clear request from a fresh phone fix. Ignore the initial stored receipt in diagnostic counts. Discard the frozen location from before the session after stopping. |
| Cellular setup | A canceled shortcut could leave a reminder indefinitely. The return URL alone cannot verify a connection. | Keep the reminder until the user checks data or the shortcut succeeds with the expected state. Acknowledgment clears only the reminder. The local replay covered 19 starting conditions, 23 changes while outside the app, interruption, stale returns, unlock, VPN detection and restoration. See the [cellular notes](../docs/CURRENT-WORK.md). |
| Next route and speed | Reopening Edit could lose the plan, copy a link to an unsaved route or queue another departure. Saving during movement could persist a temporary target. | `NextRoutePlan` retains one prepared route and its real saved identity. Saving a running trip uses its plan. Editing the speed still controls playback until the user restores street or leg speeds. Inspect saved and unsaved routes after changing a speed. |
| Stops and directions | Adding a pause or swapping endpoints could change the incoming movement or directions network. A recalculation could replace an existing long path. | Resolve implicit choices before editing, move explicit settings with their legs and retire deleted choices. A stored path with nine stops now remains intact and sends zero directions requests when new directions cannot represent it. |
| Map and joystick | A valid nudge could cross ±180° or a pole. A pin across the date line could disappear. | `MapPanProjection` and `SavedPinMapViewport` handle wrapped coordinates. Tests cover both crossing directions, exact rest and invalid inputs. Phone Follow at 45 and 90 mph still needs a real device. |
| Saved data | Treating a read failure as an empty list allowed later writes to displace the original or lose widget identities. | Keep unreadable lists, reject unintended writes and allow deliberate recovery. Take a pin revision before reading the trip file and check it again before replacing an export. Check recovery size before consuming a copy. Preserve custom favorite order after moving a pin. |
| Backup and import | A mixed import could save only part of a selection before discovering that another list was unreadable. A settings import could silently shorten history. | Check selected destinations before saving. Let the user deselect a damaged category or export settings only. Explain clearing and the 24-hour, 7-day and 30-day limits before applying. Independent storage writes still have independent failure modes. |
| Recently Deleted | Restoring large selections repeatedly encoded lists. Expired or conflicting items could be lost. | Group pin and route writes. Check current rows again on action. Keep conflicts and failed rows for review. Check the reopened order. `SelectionRowHitTest` chooses the nearest valid row without sorting every frame. |
| Widget privacy | The Elsepin App Lock setting applies across workspaces. The demo workspace can have a different display preference. | `HomeWidgetPublisher` uses the personal setting for the existing personal snapshot, including when App Lock changes in the demo. A failed pin read preserves stable IDs. Reset both widget defaults. Keep manual confirmation for movement. |
| Files and reports | A large helper setup file could block the UI. Report export did unnecessary repeated text traversals. | Read outside the interface thread and enforce a 4 KiB limit during helper file reads. Keep cancellation effective. Use byte offsets for Base64 chunks, keep whole incident lines within the size limit and stop diagnostic observations when logging is off. |
| Optional helpers | Windows could briefly show an empty reading while the next one was pending. | Keep the last completed value with its original time. Clear or replace it on failure, revoked sharing or shutdown. Windows and cloud fixtures ran offline. The two exported ZIPs are checked against the source file lists, including license files. |

## Measured work

The figures below are from isolated optimized Swift tests on Linux using disposable data. They measure specific code paths. They do not predict iPhone screen latency, network performance or battery life.

| Work | Earlier approach | Revised approach | Cross-check |
| --- | --- | --- | --- |
| Restore 1,000 pins | 4.04 s for repeated list encoding in memory | 21.8 ms including one preferences write | Median of five trials. All 1,000 pins reopened in order each time. |
| Filter five deleted routes with 100,000 points each, 20 passes | 1.35 s validating each payload on each pass | 0.53 ms filtering admitted items | Median of five trials. Both counted 100 visible results. Validate on admission and before an action. |
| Split a 256 KiB diagnostic report | 42.5 ms | 0.29 ms | Median of six batches of ten encodes. Padding and chunk boundaries have byte-level comparisons. |
| Scan a 10.3 MB test log | 795 ms | 743 ms | Timings overlapped. No speed improvement claimed for scanning. |

## Verification on Linux

* **598 distinct Swift tests in 51 suites passed** across the focused checks. We counted each class and method pair once. This includes the final import warning tests and the helper, saved widget, speed, directions and route timing cases exercised together against the integrated rules. The isolated storage pass of 199 and helper checks of 37 overlap with these cases.
* **Setup and engine.** The connection model passed 50 scenarios. The session harness replayed a delayed completion on each side of the receipt deadline, with the expiry monitor both first and last, for held and moving locations. No simulator result here proves a real clear.
* **Widgets.** Two temporary workspaces each passed the same 391 checks. All eight combinations of App Lock and the personal and demo visibility choices were exercised. A separate four-process test kept personal pin and preset IDs through a damaged read, then recognized deliberate deletion. The shared folder and WidgetCenter were test doubles. A separate set of 20 synthetic accessibility snapshots checked that a missing row, a duplicate or a choice on another widget cannot confirm a new selection.
* **Tools and helpers.** Offline runs passed 14 Windows helper tests, 25 cloud helper tests, eight cross-language payloads and 40 tests of simulator preparation, method selection and packaging. The archive check initially caught an outdated export. Both embedded ZIPs were regenerated and compared with their manifests. The Rust route index passed 11 tests and an additional timing probe with 100,000 points.
* **Native evidence.** The [run log](NATIVE-RESULTS.md) keeps Apple-only tests, failures, missing screenshots and unstarted jobs separate. For the small widget, the original test queried the number of entries and the selected intent at different instants. The revised check reads both from one accessibility snapshot. It still requires the two stable host readings, exactly one additional row and a visible tile with the correct name. The tile has 22 seconds, live registration has 20 seconds, and a diagnostic relaunch cannot turn a failure into a pass.

## Sharing a test build

A Mac previously had to compile a separate Swift package for each individually requested Swift regression. With a focused simulator job, enter all related method names in `swift_test`, separated by commas. [Building](../docs/BUILDING.md) explains the selection. The Mac still checks one start and one pass per method and rejects unexpected methods, skipped cases and a different final total. This changes the work requested from future Macs. Already queued jobs keep their original selection.

The local SwiftPM check ran exactly the two requested methods from different classes. Three historical Mac records passed individually. A synthetic combination passed with the correct total and failed with a mismatched total. These checks demonstrate selection and result handling. Elapsed time on a hosted Mac varies.

## Test boundaries

The production package uses Apple frameworks. The portable Linux test workspace omitted the Combine-only GPX review model and its two dependent test files. It used unchanged selected methods. One initial source-inspection case could not open the linked app source. After correcting the scratch path the same assertion passed. The native jobs record any additional Apple-only test methods separately. Local replay harnesses use injected service replies, clocks, isolated storage and synthetic locations. Overlapping test subsets are never added together as unique coverage.

Real carrier data, system Shortcuts, the user's VPN, pairing, in-car motion, restoration after Stop and sharing across device-signed extensions require a phone. A valid IPA structure before signing does not prove that a signing service preserved the permissions. These checks make no changes to the user's Apple account, VPN or installed apps.
