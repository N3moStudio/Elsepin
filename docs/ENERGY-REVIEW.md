# Elsepin energy review

## Build 130 · 13 December 2026

The recovery store keeps the validated length for one unchanged trip. A
different path, stop, speed or other validated trip content forces validation
again. Every checkpoint still checks progress, dates, stop state and limits.
The reference to the preceding trip is discarded when the store is reset.
The auto-recovery preference is written only on a value change. No location
command, evidence deadline, safety timer or forced checkpoint is skipped.

An optimized Swift 6.1.2 Linux test fed 200 changing checkpoints over one
10,000-point path into full validation and the one-trip cache. Each checkpoint
had a fresh trip ID, save time and travel distance. The first lookup in each
cached batch was cold. After one warmup per path, five alternating batches
had medians of 195.71 ms for rebuilding and 0.98 ms for reuse. All 200
checkpoints passed both ways in each run. This isolates validation and
excludes disk writes, the iPhone connection, rendering and network work.

The map skips intermediate camera measurements when both the saved pin
overlay and joystick are unused. End-of-gesture updates remain. Low Power
Mode status in Settings reads the iPhone state. Compare identical routes
with Instruments on a physical iPhone before estimating battery savings.

## Build 127 · 13 December 2026

The map and pin editor cache projected positions for one saved-pin library per
viewport. A change in pins invalidates the cache. A latitude check skips full
distance calculations only when even the minimum distance exceeds the cutoff.
The regression checks every result against fresh filtering, including changes
to coordinates and close pins across the date line. With 1,000 unchanged pins
and 120 pans, projection calls fell from 120,000 to 1,000.

In a separate optimized Linux Swift comparison, the median for that batch
was 3.181 ms with direct filtering and 0.249 ms with cached projections. The
comparison used RoutePoint.mercatorY, alternating run order for 31 samples
after warmup. This measures one synthetic filter. It cannot predict MapKit
frame times, iPhone energy use or battery life.

Connection Doctor checks once per visit, with at most one transient retry.
Reminders use local notification requests. Home Screen color changes skip
the Lock Screen refresh. Check device energy and wakeups on a long trip and
while idle with Instruments before drawing battery conclusions.

## Build 108 joystick measurements

During a visible joystick session, the local Developer log records four counts
in its existing foreground energy snapshots. The counts cover accepted marker
positions observed by the map, visual interpolations requested between those
positions, automatic Follow recenter requests, and MapKit camera callbacks.
Each snapshot resets its window. Backgrounding or disabling logging ends it.
The counts contain no coordinates and start no additional timers.

Compare two consecutive snapshot times with the individual
`location_write_requested` and `location_write_result` timings. Camera callbacks
include user gestures. Interpolation requests describe work scheduled by the
app. Physical display frames, tile completion and device energy require a
recording or a device trace. The simulator adapter separately measures accepted
movement at 3, 85 and 200 mph.


## Build 107 candidate - 3 December 2026

Application inputs remain `a90f248c6043846979ba6a338c5236d847643468`.
See [project status](../PROJECT_STATUS.md) for exact validation runs and unresolved
interaction checks. Build 107 has not been packaged or accepted on a phone.

- Setup connection monitoring runs only while its screen is active. Leaving the
  screen or backgrounding stops its one-second interface checks and path monitor;
  foregrounding restarts them. Pairing service lifetime remains separate.
- Queued automatic Companion checks recheck generation, enabled state and request
  state after suspension, before starting obsolete network work. Explicit manual
  checks remain available.
- Saved-route loading moves decoding away from the main actor; guarded writes
  preserve loading/error/workspace boundaries. Prepared name tokens, checkpoint
  track reuse and batched widget ID persistence avoid repeated computation and I/O.
  These are workload reductions, not measurements of device power consumption.
- Matched checkpoint benchmarks reduced median time from 241.792 to 166.667
  microseconds for 2,000 points and from 6,272.375 to 3,131.292 microseconds for
  80,000 points (31 trials). Earlier prepared filtering reduced the median paired
  cost by 24.5% for 1,000 rows. Preserve route correctness and update cadence.

Portable/native compilation and several simulator journeys have passed, but
the marker selector and final UI acceptance remain unresolved. Simulator launch,
tab, CPU and memory observations include automation and host contention; they do
not establish battery life, physical first-frame time or a leak. The increasing
three-sample memory series needs longer matched profiling before attributing it
to an app-owned resource.

Physical acceptance still needs the same route and settings on the same phone:
foreground, locked active session, paused/held session and stopped idle, with
comparable network and thermal conditions. Record successful Stop/clear and
return-to-real-location behavior alongside power/thermal observations. No battery
percentage improvement is claimed, and no polling timer, movement slowdown or
background-service change was introduced just to improve a benchmark.

The reviews below are historical and remain useful for preserving existing
resource ownership and safety decisions.

## Review - 6 November 2026

## Build 73: targeted optional-work reduction

Owner reports much less warmth with build 72, but supplied no controlled power
trace for this pass. The installed Axiom performance/energy/location guidance was
reviewed alongside Apple's current documentation. This is source-level evidence,
not a measured battery improvement or a reason to reduce route-update accuracy.

- `RoutePlanner.setSectionChoice` keeps geometry for speed-only/same-network
  edits and all explicit drawn/GPX paths. A real network change still requests
  matching directions. Section tests preserve unaffected speeds and ETA inputs.
- `RoutePlannerSheet` caches its `MKPolyline` by route identity, so changing speed,
  waits or options does not reallocate it. New route geometry gets a new identity.
- `ElsepinResourceUsage` maps iOS 27's
  [systemPrefersReducedResourceUsage](https://developer.apple.com/documentation/swiftui/environmentvalues/systemprefersreducedresourceusage)
  to optional camera following (at most every two seconds under pressure) and
  pauses decorative loading motion. Older systems keep the existing behavior.
  Thermal limits still take priority. No new polling timer or background work.
- The root already hides map/GPS browsing work while the planner is presented;
  this was verified and preserved, not claimed as a new fix. Location commands,
  connection recovery, route cadence and Stop do not consume the new UI hint.

References: Apple's [SwiftUI performance guidance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance),
[battery guidance](https://developer.apple.com/documentation/xcode/reducing-your-app-s-battery-use)
and [Power Profiler](https://developer.apple.com/documentation/xcode/measuring-your-app-s-power-use-with-power-profiler).
The iOS 27 integration compiled successfully on Xcode 27.1 in private build 73;
optional-camera policy tests passed. Actual CPU/GPU/display power and heat still need a repeatable phone comparison;
do not infer wattage or battery percentages from nominal thermal state or CPU logs.

## Build 72: observed feedback and expanded evidence

The supplied build-71 export contains 43 energy snapshots. Thermal state remained
0 (nominal); usable process CPU samples ranged from 0.7% to 34.4% of one core,
including interaction/route planning. Heat markers were not controlled idle trials.
Those readings do not establish GPU/display power, a leak or a single heat cause.

Build 72 adds current RSS, context-switch counters and the last opened screen to
the existing 30-second foreground samples. MetricKit's OS reports are collected
locally when delivered; no high-rate profiler, server or extra sampling timer is
added. Complete reports up to 256 KiB are encoded across JSONL records with count
and digest identifiers. Oversized/incomplete capture is detectable. Routine touch,
successful probe and periodic energy events use the existing five-second batch;
errors, route stages and explicit heat markers still flush promptly. Sampling
and exports remain opt-in. No measured energy-saving claim is made.

## Build 71 device-feedback follow-up

The owner reports heat shortly after launching build 70. No physical-device
power trace is available, so no single subsystem or battery-saving percentage is
claimed. An optional bounded Groq source review was used for supporting observations;
its suggested heat causes were not treated as measured findings.

- `DeveloperLogObserver` samples process CPU, peak resident memory, thermal state,
  work owners and cumulative location writes every 30 seconds only while the app
  is active and recording. Thermal changes and a **Phone feels warm** marker add
  snapshots. Sampling stops when inactive or logging is off. CPU is percent of
  one core (can exceed 100); peak RSS is not current memory or GPU power.
- Developer endpoint checks and icon failures record stages/durations or native
  error domain/code. They do not log credentials or provisioning-profile contents.
- `BackgroundKeepAlive` avoids repeated demand reconfiguration, allows browsing
  updates to pause, and ends a precise fix when a <=50m fix arrives. Active-session
  background location remains owned by the session.
- Failed pairing-audio startup now deactivates its audio session. Stop completion
  cancels its monitor on both success and failure. Failed clear remains unverified.
- Status clocks stop when there is no timestamp/provider status to age. Route
  cadence and urgent Stop/Live Activity updates remain unchanged.
- Explicit location commands/Stop make a bounded TCP endpoint check. Continuous
  movement reuses it for ten seconds. This extra liveness traffic is a correctness
  tradeoff, not an energy saving, and must be included in device comparison.

Quick evidence: reproduce the warmth, tap **Settings → Diagnostics → Developer
log → Log tools → Phone feels warm**, then export the same developer log. No continuous high-rate
profiling, new server, uploaded telemetry, or training service was added.

## Build 70 source review

Source review, not a power measurement. Windows has no local native Apple toolchain;
Codemagic can compile/test, but cannot measure this owner's physical iPhone battery.
Do not translate pattern counts into battery percentages or a measured health score.

## Energy profile

- Map: `MapHomeView` gates GPS/camera work on visibility and active scene; thermal/Low Power camera intervals already exist.
- Library layers: pin filtering now updates on camera completion/library/visibility events; area polygons are constructed on area edits. Hidden layers leave the map content.
- Movement: the 0.25-second joystick timer exists only during a held gesture and is invalidated on release/stop. Timing is purposeful; do not blindly slow it or add tolerance.
- Location: `BackgroundKeepAlive` reconciles demand and normally uses coarse accuracy. A requested precise fix is bounded. Background location supports an active session.
- Verification: `LocationVerificationController` is an explicit foreground check with cancellation and a 15-second timeout.
- Pairing: `PairOnDeviceService` has a finite worker and cleanup for background task, location and near-silent audio. `SilentAudioKeepAlive.stop` deactivates audio.
- Cloud: helper checks are opt-in, gated by monitoring/session state and a next-check deadline. Push replacement would require signing/server work and change product capabilities.
- Live Activity: `SessionActivityController` coalesces requested state and skips unchanged content. Do not slow urgent Stop/disconnect/pairing updates.
- Storage: recovery checkpoints have a 10-second gate and explicit forced transitions; library writes occur on edits. Diagnostic recording is bounded and optional.
- Background declarations: audio/location have pairing/session owners; `processing` has no BGTaskScheduler registration found. Removing that declaration alone is not demonstrated energy savings.

The search scan is retained in `.build/energy-scan-2026-11-05.log`. Matches were
checked against their owners; expected active-route work is not an idle-work defect.

## What changed

`MapOptionsMenu.swift` owns the small map menu and cached polygon type.
`MapHomeView.swift` owns layer rendering and cached visible pins. Preferences,
backup review and reset reuse the existing infrastructure. No new timers, network
polling, geofencing, location requests, motion effects or runtime dependencies.

## Further candidates — measure before changing

1. Profile a real route with the screen on, then locked, then stopped; isolate the
   map/GPU, session keep-alive and optional cloud contribution before changing cadence.
2. Investigate only if idle drain persists after Stop: confirm location/audio teardown
   and stalled-helper cancellation. Keep recovery, fresh provider status and pairing intact.
3. Profile large libraries and long routes. If layers dominate, consider spatial indexing
   or bounded display simplification; preserve the actual stored outline/route geometry.

Best-fit skills already installed: `axiom-performance` (energy/energy-diag/energy-ref),
`axiom-audit-energy`, `axiom-location`, and `axiom-swiftui` performance guidance.
Load only the relevant guide. No duplicate skill installation is needed and no
upstream skill manuals were edited. Native Instruments/Power Profiler requires a
suitable Mac and a physical device; a CI success is not energy evidence.

Primary reference: [Apple Power Profiler](https://developer.apple.com/documentation/xcode/measuring-your-app-s-power-use-with-power-profiler).
