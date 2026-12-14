# Build 108 requirements and evidence

Use this checklist with [current work](CURRENT-WORK.md), [the change ledger](CHANGE-LEDGER.md), and [the build guide](BUILDING.md). Checked items describe the source or test scope stated on that line. Open items require additional evidence. Packaging requires a full native pass on the intended source SHA.

The packaged baseline is Elsepin 2.6.1 build 107 from `b26d359959ce7f2adda74527772d6568a53241ad`. Native run 47190522031 passed production app and extension compilation, 747 Swift, 127 Python, seven Rust checks, real Rust adapter checks, and 16 UI methods. [Build 107 evidence](RUST-APP-VERIFICATION-107.md).

## Build 108 candidate verification

Source `34a1333` separates full-cadence location evidence from app-wide status updates. The simulator's real compact joystick and map passed all three full-stick holds at 3, 85 and 200 mph, each with at least twelve adapter confirmations and its original pace tolerance. The test retains the exact accepted coordinates and monotonic timestamps. The isolated test transport cannot verify an iPhone GPS command or energy use. The full candidate must pass production and simulator verification before encrypted pickup. [Joystick and route verification](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47286704677).

The previous full source `d4afdcb` passed 36/39 UI methods, including the marker journeys and all three first/repeat zoom workloads. A texture sample qualified on the 80,000-point route after 6.65 s on the first attempt and 3.50 s on repeat. The updated fixture extends the steady Drive route, preserves the 12 s arrival deadline, and verifies actual iOS accessibility switches across page transitions. [Full candidate history](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47274934273).

## Earlier build 108 native checkpoint

`4bffca6ef2ca16336a3b8fffd73c9a90f7b3c39e` passed the Xcode 27.2 production
app and Live Activity extension build and live Rust linkage. The Xcode 26.3
iPhone 17 / iOS 26.2 job passed 760 Swift, 134 Python, seven Rust tests, and both
real Rust adapter checks. It passed 34 of 37 UI methods, including all 12
session-and-map methods. The two moving-marker journeys failed waiting for
picker readiness. The combined map-zoom method reached all three workloads'
app checks, then exceeded the per-test allowance during final teardown.
[Native run 47264128853](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47264128853).

`20bcafc` timestamps writes at acknowledgement before UI work resumes.
In the focused timing diagnostic, the 200 mph joystick fixture measured
199.72 mph with 11 confirmations against a minimum of 12. That run missed the cadence requirement. `4c243fe` uses each native accessibility button in the marker
tests, `af9c189` splits the benchmark workloads, and `7750f2f` reduces duplicate
map updates and idle diagnostics. These changes still need the final exact-source
gate. Signed-device acceptance and encrypted pickup remain separate.

## Evidence at intake

| Evidence | Observations |
| --- | --- |
| Original iPhone screenshots 1–3 | 1–2 show duplicate Connection help and a nested sheet with a large blank header and repeated explanation. 3 shows the holding label reduced to Irvine, CA. |
| Original iPhone screenshots 4–6 | 4 shows reserved collapsed space. 5 describes a saved-pin visibility threshold of 10 mi across. 6 shows glass working and a short scale bar labeled 2.5 mi. |
| Original iPhone screenshots 7–10 | 7 shows a duplicate outer recalculated-path action. 8 shows collapsed space and a scale to compare with a wide route view. 9–10 show large guidance, controls and cards at close and wide zoom. |
| Original iPhone screenshots 11–12 | 11 shows verbose naming with “Remove name.” 12 shows an already-chosen recent location presented with search and repositioning. |
| User-reported behavior | Possible location restoration on reopen, lingering Live Activity, first-visit blank map, choppy movement at around 85 mph, intermittent material inconsistency, slider-related dismissal, and one SRP failure followed by success. |
| Source-confirmed baseline mechanism | Prior source review identified a best-effort clear in `LocationEngine.prepareForTermination()` and lifecycle wiring. Recheck every authorization and reset path on the candidate. |
| Open hypotheses | Native teardown, iOS restoration, cached external-map readings, camera or map recreation, tile provider latency, stale async results, and the responsible dismissal recognizer each need their own evidence. |

All twelve original iPhone screenshots were reviewed. The collapsed joystick and prepared-route trays each reserve a row solely for a chevron. On both original 1320 × 2868 captures, the top edge sits about 169 raster pixels above the primary action (image 4, y 2054–2223; image 8, y 1892–2061). The two simulator regression cases measure the gap in layout points, with a maximum of 17 points and separate 44-point controls. The route overview in image 8 displays a 0.25 mi legend across a multi-city route. Images 5 and 6 show that the saved-pin threshold measures the full width and the legend only a short segment. The originals remain local. Simulator comparisons use synthetic places.

## 1. Baseline and build identity

- [x] Verify the canonical origin, continuation branch, commit ancestry, active worktrees, dirty files, and newer handoffs. The original continuation and older worktrees remain separate. See [current work](CURRENT-WORK.md).
- [x] Set the next unused build number, 108, in both targets and verify the source metadata. The working 107 IPA was rehashed and remains available.
- [ ] Preserve the working 107 IPA through verified replacement.

## 2. Skills and platform references

- [x] Review upstream revisions and licenses, preserve local guidance, and use the project-local refactor, performance, persistence and mobile-test guidance in the bounded work. [Skill provenance](SKILL-PROVENANCE.md).
- [x] Consult the platform references relevant to camera, lifecycle, ActivityKit and tunnel decisions. [MapKit](https://developer.apple.com/documentation/mapkit), [Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities), [app lifecycle](https://developer.apple.com/documentation/uikit/managing-your-app-s-life-cycle), [Network Extension](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider).

## 3. Session retention and explicit Stop

- [x] Remove the termination-time automatic clear, retain last-confirmed position and route recovery evidence, and require explicit action after an uncertain exit. Source and portable coverage also gate late writes and stale recovery. [Session closure](SESSION-CLOSURE.md).
- [x] The 4bff simulator covered reopened held location marked unverified, Keep spoofing, confirmed Stop, failed clear retaining the last known marker, and the cellular held-pin Stop path.
- [ ] On the signed phone, count actual commands across launch, background, connection replacement and force-quit. Verify failed-clear recovery, stale retry suppression and external-map readings. Record moving-route execution after exit separately from retained location.

## 4. Connection help, cellular and Live Activities

- [x] Show one actionable, titled Connection help destination. The 4bff fixture checked the retained-location explanation and LocalDevVPN recovery action, and captured both screens.
- [x] Source distinguishes starting again on cellular from continuing an existing session and applies bounded retry/backoff. Live Activity source limits stale updates and ends the app-owned activity on confirmed Stop. [Session closure](SESSION-CLOSURE.md).
- [ ] Verify real Wi-Fi/cellular transitions, cancellation and recovery with LocalDevVPN. Check ActivityKit freshness through lock, background, relaunch, confirmed Stop and failed clear, including system-owned expiry after force-quit.

## 5. Useful location descriptions

- [x] Use saved names and exact-coordinate lookup with a bounded cache and stale-result protection. The 4bff run passed saved/recent address replacement and captured the held tray with a synthetic saved label.
- [ ] Compare specificity at the owner's exact pin and verify address fallback and privacy across the tray, details, Recents, Library and Live Activity on the signed phone.

## 6. Drive speed

- [x] Implement the 1–200 mph Drive range through controls, validation, playback, estimates and saved values. Portable checks cover limits, nonfinite input, speed units and a mixed-leg 200 mph estimate.
- [x] The 4bff run passed route pacing, stop/dwell restart, joystick speed persistence and saved-leg playback checks using the simulator adapter. Its joystick artifact measured 199.77 mph at a 200 mph target with 12 confirmations.
- [ ] Resolve the later focused diagnostic's 11-of-12 confirmation result and rerun the exact candidate. Check the full metric/relaunch/recovery/backup matrix and real 85/199/200 mph command acknowledgements, including turns, waits and overshoot, on the signed phone.

## 7. First-visit map loading

- [x] Use matched near/wide cameras in disposable empty, many-pin and large-route fixtures. The 4bff run retained the first/repeat texture and CPU/RSS pairs for empty and many-pin maps. Both wide pin trials had 180 pins visible. The large route reached its app checks, but final teardown timed out and its paired measurements are unavailable. [Map validation](BUILD-108-MAP-VALIDATION.md).
- [x] Preserve real Rust linkage and portable fallback, and measure the geometry adapter independently from MapKit. The 4bff production executable and host/simulator adapter checks passed.
- [x] Run all three split zoom methods with paired results. Source `d4afdcb` passed all three and retained six timed results.
- [ ] Repeat on the exact pickup source and measure provider and viewport behavior on a signed phone using comparable camera, network and device conditions. The screenshot proxy does not establish tile completion, short blank gaps, or whole-app CPU gains.

## 8. Movement and following

- [x] Source separates accepted coordinates and write acknowledgements from map presentation. It preserves zoom and heading for automatic follow and anticipates proximity to trays and edges. Later source reduces unnecessary map refresh and diagnostics work.
- [x] Record adapter-only cadence, latency and pace at 3, 85 and 200 mph separately from rendered frames. The earlier 20bcafc observation and the later all-speeds passing loaded-map trial are recorded above.
- [ ] Measure signed-device writes, camera updates, visual continuity and energy separately. Verify close/wide, rotation, sudden input, hidden/paused states, clipping, manual pan and explicit return to Follow. Compare main-thread and overlay costs with a matched capture.

## 9. Compact map controls

- [x] Remove the dedicated collapsed chevron row. The 4bff route, prepared-route and joystick cases passed. Expanded/collapsed captures show reclaimed space, compact primary actions, separate shortcut targets, and Start route with dismiss.
- [x] Capture the Smallest prepared layout, Standard joystick and largest-text active controls in synthetic fixtures.
- [ ] Repeat the complete signed-phone text size, contrast, operation and gesture matrix at matched zoom and compare occupied space in the actual software keyboard and safe areas.

## 10. Surfaces and map scale

- [x] The 4bff run passed Solid/Glass preview and dark accessibility override cases and captured both actual idle map materials. Effective appearance rules keep the documented accessibility and low-power fallback.
- [x] Clarify that Maximum map width governs pin visibility and that the legend measures its short segment. The 4bff cutoff case passed live pinch crossing and rotation at stable width. The Settings and close/wide active-route captures are available separately from the many-pins benchmark.
- [ ] Verify material persistence and live updates across all phone trays, place actions and navigation surfaces. Verify the scale and cutoff through Fit route, sheet transitions, orientation, latitude, accessibility and low-power variations.

## 11. Slider and navigation gestures

- [x] Keep push navigation edge-based for speed editors. The 4bff case verified a content-area drag keeps the editor open and a leading-edge gesture returns.
- [ ] Identify the exact recognizer behind the original phone report. Complete centered, trailing and near-miss drags, Back, sheet-handle dismissal, route-card paging, map gestures and vertical scrolling across phone text sizes.

## 12. Path provenance and route favorites

- [x] Track path family independently of movement speed. The 4bff restoration case checked contextual Drive and Walk/Run choices, restored original geometry without another directions request, and retained the new speed and favorite. Captures show the outer planner and both contextual editor choices.
- [x] Portable backup coverage round-trips favorite path families independently of movement and preserves route geometry and stop data. [Backup format](BACKUPS.md).
- [ ] Verify the full planner favorite creation, reopen and backup matrix, including a complete route from its start, mixed-mode repeated switching, waits, names and instructions.

## 13. Direction-step jumps

- [x] The 4bff run passed the reviewed timed jump before an upcoming instruction and largest-text Directions. Source requires confirmation and keeps a separate along-route jump for geometry without native instructions.
- [ ] Complete the forward/backward jump matrix, stale references and visited/pending stops or waits in the native paths. Verify the acknowledged command on the phone.

## 14. Pin naming and favorites

- [x] The 4bff star and Recents cases passed. They captured the fixed-coordinate form with the keyboard visible, verify the Favorites state and a single saved identity, and keep saving separate from starting movement.
- [x] The naming form uses Save/Cancel without Remove name. Fixed saves omit location search and repositioning, and Library retains rename access. Saved-pin matching uses identity and coordinate safeguards.
- [ ] Check the full Start/Teleport/Show pin/Plan route/Save pin and cancellation matrix, including nearby or same-named pins, light/dark star state and accessibility on the signed phone.

## 15. Branding and maintainability

- [x] Rename active Elsepin projects, targets, package, tests, theme and build tooling. Align branding metadata and retain the tracked generated project. [Brand map](BRAND-MAP.md).
- [x] Record source-level compatibility for bundle IDs, App Group, keys, links, backups, widget identities and Live Activity schema, plus vendor/legal and historical exceptions. The 4bff production gate checked regeneration and live Rust linkage.
- [x] Review and address specific duplicate work in the map, route preparation, diagnostics and cleanup paths. Capture measured simulator work separately from unmeasured phone energy.
- [ ] Verify exact-source regeneration, linkage and signed install relationships before closing the build gate. Measure remaining performance and allocation work on the phone.

## 16. Built-in development tunnel

- [x] Review FlareStore's published entitlement inventory, the bundled pairing ABI and the bounded cleanup before one fresh SRP handshake. The evidence does not establish supported same-device reflection or an owner provisioning profile. Elsepin still uses external LocalDevVPN. [Transport report](BUILD108-TRANSPORT-SIGNING.md).
- [ ] Reproduce rejected-code cleanup with a signed installation, then pair and issue one acknowledged command through LocalDevVPN. Verify the approved external transport through Wi-Fi/cellular transitions, lock, background, force-quit, reboot and reconnect.
- [ ] A built-in provider remains blocked on a supported transport design and signed provisioning for both app and provider. If established, verify traffic/DNS scope, configuration ownership and consent, failures, repeated starts/stops, coexistence with external VPN and device energy.

## 17. Final validation, handoff and IPA

- [x] Record intermediate native production, portability, adapter, simulator and UI results with their exact source. The 4bff visual comparisons cover all twelve original screenshots with synthetic states, including Surface variations, accessibility and the keyboard-visible pin forms.
- [x] Record source, compatibility exceptions, diagnostic results and the current gate in [project status](../PROJECT_STATUS.md), [current work](CURRENT-WORK.md) and the [change ledger](CHANGE-LEDGER.md).
- [ ] Require both native jobs on the exact packaging SHA, including named marker checks and all three split zoom methods. Record actual launch/tile/CPU and attachment limits on that version.
- [ ] Verify the IPA through the authorized encrypted pickup, including exact source, app and extension, Rust and helpers, digest/size and authenticated local receipt. Delete the exact temporary encrypted artifact and confirm absence. Preserve Build 107 until replacement is verified.
- [ ] Keep signed-device pairing, movement, session retention, Live Activity, cellular, map and energy acceptance separate from simulator and packaging.

### Signed iPhone acceptance

1. Sign and install the verified candidate with its Live Activity extension.
   Record the iPhone model, iOS version and signing method. With LocalDevVPN,
   pair and issue one acknowledged location command. On a disposable pairing
   attempt, try a rejected code, then complete the next fresh handshake.
2. Hold a location, background and lock the phone, then force-quit and reopen.
   Record when Elsepin and Google Maps report a change. Exercise Keep spoofing
   and Stop spoofing, including one failed clear and manual retry. Check whether
   the Live Activity ends on confirmed Stop and when iOS expires it after exit.
3. Switch Wi-Fi to cellular while holding or moving. Record continuing versus
   starting again, then restore transport and verify explicit recovery. Run the
   85 and 200 mph, first/repeat map, gesture and power scenarios with the
   [map validation plan](BUILD-108-MAP-VALIDATION.md).

## Verification records

| Test evidence | Record on the exact tested source |
| --- | --- |
| Portable and focused regression | Command, configuration, totals, changed expectations, assertions and failures. Include Swift, Python and Rust where relevant. |
| Native production | Mac workflow run and toolchain, App/Live Activity/optional tunnel target compilation and actual integration checks. |
| Native simulator and visual | Run and case IDs, simulator device/OS, assertions, fixture scope, screen captures or recordings, hierarchy evidence, any startup/infra failure. |
| Signed physical iPhone | Model and iOS, install method and entitlements, tunnel/network conditions, exact sequence, command acknowledgements, timing and external app observations. |
| Performance and energy | Equivalent initial/repeat runs, sample count, visual timing, CPU and memory, app work vs provider time, physical-device power traces where possible. |
| Package and pickup | Workflow/head, build numbers, app/extension identity, IPA digest and byte size, expected embedded components, verification of pickup and cleanup. |

Use [VERIFICATION.md](VERIFICATION.md), [UI-POLISH.md](UI-POLISH.md), [ENERGY-REVIEW.md](ENERGY-REVIEW.md) and [BUILT-IN-TUNNEL.md](BUILT-IN-TUNNEL.md) for repo-specific procedures and prior evidence.
