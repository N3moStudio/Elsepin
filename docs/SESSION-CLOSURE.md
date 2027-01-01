# Session closure and trip recovery

## Build 127

Interrupted routes wait for an explicit Resume. If the last accepted location
matches a settled checkpoint, returning to Wi-Fi may refresh the setup hint.
The hint checks for a local interface only. It cannot send a point, verify
the pairing or start movement. A route that reconnects after a connection
failure also stays paused.

Use Connection Doctor to review the last accepted update and any unresolved
clear request. A clear acknowledgement confirms the device service received
the request. Elsepin cannot verify what another app or emergency service sees.
A clear acknowledgement completes only after the durable recovery marker is
removed; a marker cleanup failure keeps the pending clear and Retry clear.
A foreground clear timeout ends the visible wait without cancelling a clear
that is still queued behind an earlier native command; a late success can
finish it, while Retry, a newer session or termination invalidates its token.
These rules supersede the earlier automatic resume behavior described below.

## Build 108 session policy

Only confirmed Stop authorizes a clear. Relaunch restores the last accepted coordinate as unverified. Transport loss offers retry. A queued location write must have the current session’s write token both on the serial engine queue and after its handshake. An accepted clear revokes the retry. A failed clear retains the stop intent and the last known point.

An interrupted run retains its saved route, movement settings, progress and outstanding stops. Automatic resume also requires the previous process to record a settled exit with no in-flight write, plus an exact match between that point, the checkpoint and the last accepted position. After an abrupt exit, use Resume from the saved checkpoint. A paused route always waits for Resume. A failed Stop revokes automatic recovery even if an old checkpoint remains.

Ordinary backgrounding and screen lock retain existing session work while iOS allows execution. ActivityKit uses the command evidence expiry as its stale date. A delivered termination callback closes the command gate and requests removal of the activity. A force-quit can skip that callback. No fresh evidence or movement is inferred while the process cannot execute. The earlier build 68 behavior below is historical.

## Behavior

Ordinary inactive/background transitions retain the existing route/checkpoint
behavior. They do not invoke shutdown or clear the simulated location.

If UIKit delivers `applicationWillTerminate`, Elsepin requests a final checkpoint,
invalidates operation tickets, cancels process route/joystick/monitor work, requests
reminder/activity removal and closes the process command gate. Teardown does not
authorize a location command: no clear is attempted, and the last location intent
and unfinished-location evidence stay durable for the next launch. No fresh
connection, main-thread wait or retry loop is created. Queued writes are rejected;
an already-running vendor call cannot be interrupted safely. Checkpoint saving
remains best effort.

On reopening, a valid checkpoint restores the route line, saved point, progress,
speed/mode and remaining stops. The saved marker is not a current-device position.
A running trip with recorded automatic intent saved within 24 hours gets one
reconnect attempt after the app is unlocked/foregrounded, pairing exists and Wi-Fi
is available. LocalDevVPN must actually work. The first accepted location command
confirms connection before forward playback; downtime is not travel or stop wait.
A failed attempt leaves the route visible for manual Retry; retry does not silently
resume forward travel. Paused trips, old checkpoints without intent and checkpoints
older than 24 hours wait for manual Resume. Stop/End route/discard/turning recovery
off revoke intent. Selecting another pin cancels pending automatic recovery.

Intent is consumed before connecting and re-armed only by confirmed route checkpoints
or an explicit Continue on a confirmed connection. It is separate from asynchronous
checkpoint writes so a late save cannot undo Pause/Stop. Ordinary saved library
routes are never automatically started. Old backup/checkpoint formats are unchanged.

Before confirmation the UI says saved/waiting/reconnecting, with Cancel reconnect
available during the attempt. An unknown previous location remains explicitly
clearable; real clear errors stay visible. The unfinished-location marker is cleared
only after an accepted clear or proof no coordinate was sent. Without a route, an
abrupt relaunch shows a neutral Previous session ended notice and no active activity.
Website Nearby rules are independent and are not paused by closing Elsepin.

## Limits and source

Apple does not guarantee a termination callback. A process can end before cleanup,
notifications, activities or file/defaults persistence completes. There is no verified
platform guarantee that this bundled DVT engine always clears simulation on process
exit. A saved point can lag behind the last command. Device/provider acceptance is
still required; compilation does not establish it.

- `Locus/App/LocusApp.swift`: main-actor delegate and unlocked/foreground recovery gate.
- `Locus/Engine/SpoofSession.swift`: display restore, single Wi-Fi-triggered attempt,
  producer cancellation, epoch guards, real-error presentation.
- `Locus/Engine/LocationEngine.swift`: serial clear and command gating; never access
  vendor handles from another queue or wait synchronously on MainActor.
- `Shared/SessionLifetime.swift`: locked process gate and legacy `locus.unfinishedSession`.
- `Shared/TripResumePolicy.swift`: durable intent, eligibility and one-attempt claim.
- `Locus/Support/TripRecoveryStore.swift`: checkpoint queue/revisions; immediate intent
  revocation on discard/reset; backup/checkpoint serialization remains unchanged.
- `Tests/SessionLifetimeTests.swift`, `Tests/TripResumePolicyTests.swift`: isolated
  preference suites and deterministic queue/eligibility/relaunch tests; no devices.

Local and native counts are in [current work](CURRENT-WORK.md). Controlled condition
mutations must fail before original code is restored and the full suite rerun.
Follow steps 214–231 of the [ordered walkthrough](TEST-WALKTHROUGH-2.6.1.md) for
route-card layout, Wi-Fi loss, running/paused force-close, reconnect errors, manual
Stop and saved-library preservation. No real accounts or physical phone were used
by automated checks.

## Primary platform references

- [Apple: applicationWillTerminate](https://developer.apple.com/documentation/uikit/uiapplicationdelegate/applicationwillterminate%28_%3A%29) — optional callback and finite cleanup time.
- [Apple: background execution time](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time) — suspension and limited background tasks.

Read 2 November 2026. Neither guarantees clearing this private simulation service.

Build 68 native validation passed on attempt 3: 600 tests (461 Swift, 104 cloud,
19 Companion, 16 packaging/icon), app/extension compilation and IPA verification,
with zero compiler warnings/errors. The private IPA is hash-verified in Downloads.
Earlier runner-allocation failures and full logs remain recorded in
[CURRENT-WORK](CURRENT-WORK.md). Physical-phone acceptance is still pending.
