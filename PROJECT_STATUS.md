# Elsepin continuation checkpoint

## Build 131 · 2.7.4 · 14 December 2026

Start with [Current work](docs/CURRENT-WORK.md). The phone test for the
LocalDevVPN status change is in [the Build 131 guide](docs/PHONE-131.md).

## Build 130 · 2.7.3 · 13 December 2026

See [Current work](docs/CURRENT-WORK.md) for the latest private package,
[the phone walkthrough](docs/PHONE-130.md) for exact steps and
[the change ledger](docs/CHANGE-LEDGER.md) for test results. Earlier entries
below are historical checkpoints.

## Active build 108 verification

The candidate uses the native acknowledgement clock and a cached flat map projection for joystick presentation. On the iPhone 17 simulator running iOS 26.2, source `34a1333` passed the separate loaded-map joystick check at 3, 85 and 200 mph with the original acceptance counts and pace tolerances. Build 107 is the verified install while exact-source verification and pickup are pending. [Joystick check](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47286704677) · [Requirements](docs/BUILD-108-CHECKLIST.md).

## Build 108 candidate verification · 3 December 2026

The package available for installation is still 2.6.1 build 107. Source `d4afdcb7079926c0afd0f260e143075b4ac79c99` on `codex/build108-phone-feedback` passed the production app and Live Activity build. Its full simulator run is under way. The focused iOS 26.2 marker check passed startup and all three marker journeys, including six native selections with matching previews. The separate full-stick diagnostic reached 198.83 mph at a 200 mph target and missed its minimum confirmation count. The intended signed-phone transport is the existing LocalDevVPN. [Full verification](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47274934273) · [Marker evidence](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47273246446) · [Joystick evidence](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47274300548).

## Build 108 native checkpoint · 3 December 2026

Build 107 is the latest verified IPA. At source `6ecbcf5be24ff4926ee924714a76041d452cd94c`, both production targets compiled and the 32,243,128-byte app executable passed the three-symbol Rust linkage check. On iPhone 17 simulator with iOS 26.2, the functional gate passed startup, large-text Map options, navigation, saved-data, warm-launch/tab and selective-backup checks. The marker and map-zoom groups failed. Packaging awaits a successful exact-source functional run. The separate marker/zoom diagnostic collects the failing assertion, camera readings and native control events. [Native validation](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47255364137) · [Focused diagnostic](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47260463219).

## Historical checkpoint · Build 108 development · 3 December 2026

Candidate source `4e0236d2e970df4b01b99012208afb9e4d72a68c` is on
`codex/build108-phone-feedback` from baseline `e58154e`. Local Windows verification
passed 131 Python checks, app/extension identity (2.6.1 build 108), generated
project icon membership and both embedded helper archives. The Mac-generated
project is tracked. The exact candidate still requires both native jobs to pass
before encrypted packaging. Build 107 remains the verified local package below.

The first integrated native diagnostic at `7989811b35222eb8365e8de20a96237a37b47531`
passed Xcode 27.2 production app/extension compilation and three live Rust
exports. The Xcode 26.3 job passed 757 Swift, 131 Python and seven Rust tests,
host and simulator adapter checks, and 30 of 32 UI methods on iPhone 17, iOS 26.2.
The rotation fixture missed its target width and the fixed-pin test could not
find the star accessibility element. These were named assertions. The candidate
adjusts the two paths and preserves their acceptance checks.
[First native run 47242770806](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47242770806) · [Focused five-case recheck 47251029370 on 1bb00b5](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47251029370).

Signed iPhone checks still cover pairing and retry, held location and explicit
Stop across force-quit, cellular continuation/restart, Live Activity expiry,
85 and 200 mph real writes, map timing/gestures and energy. External LocalDevVPN
remains the available transport. The FlareStore Basic inventory alone cannot
establish signed provider operation. See the [acceptance checklist](docs/BUILD-108-CHECKLIST.md)
and [transport evidence](docs/BUILD108-TRANSPORT-SIGNING.md).

Updated 3 December 2026 (America/Los_Angeles). Read this, AGENTS.md and
docs/CURRENT-WORK.md before changing the app.

## Last verified package · Build 107

**Elsepin 2.6.1 (107) is built, downloaded, decrypted and verified locally.**
Exact app source: b26d359959ce7f2adda74527772d6568a53241ad.
The source is integrated on codex/closeout-107 and codex/rust-app-107; subsequent
commits only update documentation. No official release was published.

| Evidence | Result |
| --- | --- |
| [Native run 47190522031](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47190522031) | Production app/extension passed; 747 Swift, 127 Python, 7 Rust tests; host/simulator adapter checks; all 16 UI methods passed, zero failures/skips |
| [Package run 47231181809](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47231181809) | Passed at delivery controls 895f9f0174e13f3ff2739da09fdc703c0f6dd7ca; exact-source gate, 18 delivery checks, package identity/helper validation and all 3 live Rust exports passed |
| Local receipt | Ciphertext archive digest, authenticated decryption, IPA digest/size, both bundle identities/builds and embedded helper bytes all passed |
| [Cleanup run 47232341199](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47232341199) | Passed; artifact 15786542303 deleted and absence confirmed; artifact list is empty |

Verified file: **Elsepin-2.6.1-build-107.ipa**, 20,331,691 bytes.
SHA-256: `66f56f9c6b3f72e9b69e6549d7ca7cc06eab9b0e7a0d598bffaefa92c01d6560`.
Ciphertext ZIP SHA-256:
`a9bddeafeff81025d27919f478195ca27abc6ee81f5935a7f65bfab1bd9d2da1`.
Receipt commit: 1fad0658c0f71b035b02b72b876a8bc463dc38e0 on
codex/build107-encrypted-delivery.

The Windows workspace reconnected, and local source worktrees were fast-forwarded
without removing the ignored receiver key. The existing key matched the committed
public recipient. A verified IPA copy is in the task's local deliverables folder;
the private local checkpoint records exact paths and retained diagnostics.
Earlier packages were preserved. Private in-chat upload failed without a success
receipt; no matching Library IPA was found. Do not claim an attachment/Library save
or blindly retry an uncertain write. The local IPA remains intact and verified.

**Build 107 is now consumed. Any new packaged code revision must use 108 or higher
in both app and extension.** An exact-source retry may retain 107.

## Rust integration now implemented

- Shared/RouteGeometry.swift is the production adapter. Supported routes default to
  an owned immutable Rust handle. The app requires its real C module at compile time.
  Constructor failure or more than 100,000 cleaned vertices uses the original Swift
  index. A foreign query error uses an allocation-free Swift scan; valid no-match
  remains nil. Both backends reject nonfinite preferred distances/ranges.
- PlannedRouteGeometry still coalesces detached construction and shares results across
  route copies, retaining cancellation and route-identity protections. Production
  marker candidates and along-route search now reach Rust through the existing API.
  MapKit screen refinement, widgets and Live Activities remain unchanged.
- Vendor/RouteIndex core/header are identical to benchmark d5873955, with MIT coverage,
  no external crate dependencies and Rust 1.100.0 pinned. Xcode prebuild compiles the
  requested Apple architectures into BUILT_PRODUCTS_DIR and atomically replaces the
  archive. Cargo is incremental; the phase reruns to prevent stale architecture slices.
- Validation keeps actual Rust geometry while stubbing only the device connection
  engine. Live-link checks require three C exports without forced linker anchors.
- Native verifier checks 7,115 nearest results against Swift AND fallback scan, 2,860
  candidate lists, C statuses, malformed input, oversized fallback, 256 concurrent reads
  and 16 release/recreate cycles. It also measures paired production-adapter construction
  and query latency. ARM host and iOS simulator adapter verification passed. Exact counts and paired timing are in docs/RUST-APP-VERIFICATION-107.md.
- Moving UI case checks that the real active route reuses and queries its shared Rust
  index. All 16 UI methods remain enabled.

Initial Rust source 2467dac2ca44d6534003a6cc6bb2c358299ca87b, run 47187986259:
production job 144545222917 **passed**, including all three live Rust exports in the
actual app executable (31,719,832 bytes). Functional job 144545223603 passed **747 Swift
and 127 Python checks**, then stopped because explicit Cargo toolchain selection had
not installed rustfmt. b26d3599 explicitly installs rustfmt and Clippy; host checks
have now passed. No production app changes were needed for that correction.

Local 127 Python, identity, appearance, whitespace, validation-generator configuration
and Rust provenance checks passed before publication. Windows has no local Swift/Xcode.

## Interaction verification and earlier failures

Completed Swift-only baseline ffe9fbfab950dbae2ea4164fcaac3294c9099984 /
[47182390553](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47182390553):
production job 144524935563 passed; functional job 144524935878 finished **14/16 UI passed**.
Large-text Map options, startup, navigation, search, performance and selective backup passed.

The failures were:
1. testMovingMarkerUsagePickerRoundTrip, source line 1161: returning to moving left the
   held segment selected and held caption visible even in the later failure snapshot.
2. testMovingPauseResumeAndStop, line 1359: the swipe did not reveal Search. It failed
   before reaching the picker, Pause/Resume/Stop assertions.

Do not describe these failures as proven observation delays. At simulator boot the
runner had about 60 MB free, heavy compression and a one-minute load of 376 on 3 CPUs;
pressure during the later gestures was not measured. The Intel comparison tests
whether a less constrained environment changes the outcome, not a controlled RAM-only
experiment.

b26d3599 improves test observation: one coherent AX snapshot, unique controls, target
selected/opposite unselected, exactly one preview containing the intended caption and
not the opposite caption. Main-actor async waiters retain both original taps, initial
checks and the original five-second acceptance limit. A post-timeout diagnostic capture
never changes a failure into success. The new selection_ms includes capture/walk and
preview_ms is local evaluation; these are not directly comparable with old per-read times.
All three marker journeys now pass on the ARM candidate, including the prior picker and swipe failures and the real-app shared Rust cache assertion. One passing run does not establish a universal flake rate or prove the historical root cause.

Intel comparison evidence: before boot, 4.54 GB free and one-minute load 7.12; after
boot, 16.9 MB free and load 496.32 on 4 CPUs, with simulator inventory timing out.
After bounded recovery setup and the Rust simulator harness passed, but XCTest exited
65 before a named test result. More RAM alone did not remove the setup/startup problem.
This does not prove the precise runner/process failure cause or a Rust app regression.

The large-text product fix passes effective Dynamic Type into the Map options sheet.
Earlier Equatable picker/sheet isolation changes remain. Preserve saved-route loading
guards, cache/search/checkpoint reuse, reduced writes, background setup-monitor changes,
directions, Settings search, native navigation, manual confirmation, Stop and Live Activity
work from the earlier development pass.

## Performance interpretation

Earlier Swift checkpoint work at 80k points improved 6.272 to 3.131 ms; saved-name
filtering improved 24.5%. Standalone Rust construction was 9.45 to 4.41 ms (80k rolling)
and 40.81 to 8.13 ms (80k hairpins), with off-route p95 regressing 1.67 to 1.75 microseconds
and larger host binary/RSS. These are individual computations, not whole-app or battery
gains. New paired simulator adapter construction medians: rolling 2k 0.301 to 0.099 ms;
rolling 80k 23.221 to 13.299 ms (42.7% less time); hairpins 80k 40.806 to 10.904 ms
(73.3% less time). Simulator query p95: 1.500 to 0.459, 6.042 to 5.584, and 7.584 to
7.458 microseconds respectively. These are same-process fixture comparisons, not a
physical-phone energy study or a promise of whole-app acceleration.

The user asked whether Rust will be noticeably faster, more efficient and reliable.
Answer candidly: large-route preparation may improve, ordinary use may feel similar,
and even 2x for a millisecond-scale operation can be modest overall. Caching/reduced
background work may matter more for energy. No physical battery/heat improvement is
measured. Production, host/simulator adapter and all 16 UI checks pass. Device acceptance remains unmeasured.

## Delivery controls, acceptance and next actions

The owner approved public source/handoffs and native tests, plus temporary encrypted
GitHub pickup with deletion afterward. Only ciphertext was uploaded; it has now been
deleted after verified receipt. Never upload a raw IPA publicly, expose the private
receiver key, enable paid runners or publish an official release without authorization.
The normal raw-upload build workflow remains inappropriate for this delivery.

The optional Intel comparison 47191427020 at 88523db4 passed production, portable,
Rust host/simulator and simulator compilation checks, then failed at XCTest startup
with exit 65 and runner_or_process_failure, without a named assertion. Later UI
batches were skipped. Its exact cause is unresolved; this is not the package source.
Do not repeat unchanged diagnostics or the already passing ARM suite merely to
obtain another green run.

Full signed-device acceptance was outstanding at the Build 107 delivery checkpoint. Real pairing, long sessions, real-location
restoration, provider behavior and battery/heat remain unmeasured. Built-in VPN
is unimplemented; preserve working external LocalDevVPN and consult
docs/BUILT-IN-TUNNEL.md for entitlement/provisioning/device-prototype prerequisites.
No whole-app or battery gain is claimed from the route-index microbenchmarks.

Preserve the local IPA and receipt. Further code changes require relevant tests and
a new package number; no additional native rerun is needed for these documentation edits.
