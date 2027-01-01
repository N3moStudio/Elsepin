# Elsepin app map

Current status: [handoff](CURRENT-WORK.md) and [build history](BUILD-HISTORY.md).
See CURRENT-WORK for the latest exact source/build evidence and pending phone
acceptance; do not infer delivery from a version change alone.

Local post-82 flow refinement: `Shared/RouteFlowPresentation.swift` owns preview
readiness and evidence-aware route subtitles (presentation only). `RootView`
keeps active commands outside bounded scrolling details; `MapHomeView` reports
toolbar height and uses a two-group `MapToolbarLayout` without replacing menu
state. Search submission guards/keyboard handling remain in the two search
sheets. Feature/state inventory and pending native acceptance: [UI-POLISH](UI-POLISH.md).
Historical cleanup: [review](CLEANUP-AND-ORBS-REVIEW.md) and [native progress](NATIVE-PROGRESS.md).

Annotation safety: `SavedPinMapIcon` takes explicit presentation values; do not
add required environment-object lookups inside MapKit-hosted pin content. See the
build-77 crash evidence in CURRENT-WORK.

Build 76 work: `Shared/AppDataWorkspace.swift` owns demo namespace selection;
`Elsepin/Support/DevModeController.swift` owns seeding and the stopped-session/drained-
writes transition. Read [Dev Mode](DEV-MODE.md) before editing any library or
preference persistence: never route pairing, security or uncertain-clear evidence
through this namespace. `Shared/DevModeDataset.swift` owns synthetic examples.
`RecentlyDeletedView.swift` and `DeletedItemsSelectionSweep` own gutter selection.
`EnergyDiagnostics.swift` and `DeveloperLogObserver.recordMapEnergy` own bounded
memory samples; they do not identify the crash cause by themselves.

Build 75 feedback changes: search ownership is in
`Elsepin/Features/Routes/RouteSearchField.swift` and the two search sheets. Prepared
write confirmation and per-route smoothing live in `Elsepin/Engine/SpoofSession.swift`;
`RootView.PreparedRouteControls` only removes the matching preview on confirmation.
`MapPinAdjustment.swift`/`MapHomeView.swift` require native gesture coordinates;
`Shared/MapViewportSafety.swift` guards camera samples. Import groups/comparisons
live in `Shared/BackupImportReview.swift`; swipe actions use the existing pin,
trip and recently-deleted stores. Preserve backup IDs and confirmed-clear rules.

Earlier presentation pass: [UI polish notes](UI-POLISH.md) maps the three-step
pairing guide (`PairOnDeviceView.swift`) and visible draft mode grid
(`RoutePlannerSheet.swift`). Build 62 passed native validation; device UI checks remain pending.

Build-72 diagnostics: `Elsepin/Support/SystemDiagnosticCollector.swift` owns iOS
MetricKit reports; `Shared/DiagnosticReportChunks.swift` preserves complete bounded
payloads in the existing JSONL export. Read `docs/ENERGY-REVIEW.md` before changing
sampling. `LocationEngine` owns the durable write marker and fresh explicit-command
handshake; moving that marker before setup can create false recovery warnings.

Maintained alongside the [Change Ledger](CHANGE-LEDGER.md). Source paths
are relative to the repository. See [current work](CURRENT-WORK.md) for local changes, build evidence and publication boundaries. Historical entries below retain their original validation context.
Build 66 incident export and helper audit are mapped below; current evidence is in CURRENT-WORK.md.
This continues the original source/branding catalog without treating historical
legacy compatibility identifiers as safe search-and-replace targets.

| Area | Main owners | Responsibilities |
| --- | --- | --- |
| Planner recovery/preview (80, pending build) | `RoutePlanner.swift`, `RoutePlannerSheet.swift`, `Shared/RouteMapGeometry.swift`, `RouteLegEditing.swift` | Always show map; do not recalculate unchanged stored geometry. Capture recovery before mutations; restore only explicitly. Reverse incoming-leg choices with segment order on Swap. |
| Explicit search area (80) | `PlaceSearchAreaPicker.swift`, `RoutePlaceSearchSheet.swift`, `RouteStopSearchSheet.swift`, `SearchAreaRegion.swift`, `Shared/SearchAreaBounds.swift` | Only explicit area selection constrains results; ordinary destination search must support other cities. Capture area per request and cancel stale work. |
| Bike directions fallback (80) | `RouteBuilder.swift`, `Shared/RouteDirectionsPolicy.swift`, `Tests/RouteDirectionsPolicyTests.swift` | Cycling first, labeled walking fallback only on no path/unsupported API. Preserve speed; propagate network failure/cancellation; no straight-line substitution. |
| Pin repositioning (80) | `PinEditor.swift`, `SpoofSession.savePin`, `HomeWidgetPublisher.relocatePlaceID`, `Shared/SavedPinReplacement.swift` | Coordinate-based identity migration is atomic and collision-checked. Preserve widget UUID/favorite/style; reject stale demo workspace. Manual editor taps don't name pins. |
| Area edit history / larger maps (79) | `Shared/AreaCornerHistory.swift`, `NamedAreasView.swift`, `PinEditor.swift` | Redo is draft-only; new corner edits clear it. Expanded editors share draft/camera state and unmount their embedded maps. Preserve overlap checks and Cancel/Save boundaries. |
| Pin enrichment / appearance | `PinLocationLookup.swift`, `PinEditor.swift`, `PinAppearance.swift`, `SavedPlace.swift`, `LibraryBackup.swift`, `SavedPinMapIcon.swift` | Look up addresses on main-map selection, never in the Library pin editor. Reject stale selection/workspace results. Custom emoji uses a native pre-display input filter. Preserve optional backup fields and explicit annotation presentation values. |
| Saved pin zoom visibility / scale | `Shared/SavedPinVisibility.swift`, `SessionPreferences.swift`, `AppearanceSettingsView.swift`, `MapHomeView.swift`, `PinEditor.swift` | Compare ground-map bounds width with the user's 0.5-20 mi limit (default 5); never use phone distance/camera altitude. Native scale shares the main map namespace. Selected/draft and route/location markers are separate. Main-map scans run at camera end/preferences change, not route ticks. |
| Route save/favorite identity (79) | `MapFavoriteButton.swift`, `RoutePlanner.rememberSavedTrip`, `SpoofSession.activeSavedTripID`, `RootView.PreparedRouteControls`, `TripLibrary.swift` | Star uses the existing library ID; first save offers favorite or plain save. Library-origin plans save on preview. Recovery retains the linked ID; unfavorite never deletes. |
| One next route (79) | `NextRouteEditor.swift`, `NextRoutePlan.swift`, `NextRouteTiming.swift`, `RoutePlannerSheet.swift`, `SpoofSession.swift`, `TripViews.swift` | Independent planner; validate actual path endpoint. Automatic permission is explicit, one-shot and memory-only. Stop/interruption cancels it. Never serialize automatic-start authority or add recursive plans. |
| Bulk-selection geometry (79) | `RecentlyDeletedView.swift`, `SelectionRowHitTest.swift`, `DeletedItemsSelectionSweep.swift` | Finger and row frames use global coordinates; containment before nearest-edge gap selection. Retain reversible sweep, native scrolling and confirmation. |
| Connection freshness (79) | `ConnectionProbePolicy.swift`, `LocationEngine.swift`, `SpoofSession.becameActive` | Continuous writes reuse liveness for at most the selected 3-10 second interval. Explicit commands always check freshly. Foreground invalidation does not tear down a working transport. |
| Planner interaction (74) | `RouteLegPathPolicy`, `RoutePlannerSheet`, `RouteStopSearchSheet`, `ElsepinEditorContainer` | Explicit keep/recalculate; arrival/naming beside endpoints; full-map confirmation before rebuilding; preserve native edge-pop. |
| Leg movement / staged route / recents (73) | `Shared/RouteLegEditing.swift`, `RoutePlanner.swift`, `RoutePlannerSheet.swift`, `MapHomeView.swift`, `SpoofSession.swift`, `RoutePlaceSearchSheet.swift` | Incoming-stop intervals preserve other speeds; exact paths remain exact. MapPinPlacement rejects taps while staged/active. Stable history IDs retain the newest valid draft under existing privacy retention. Selecting a recent route only opens the editor. |
| Resource pressure / preview cache (73) | `ResourceUsageEnvironment.swift`, `DisplayEnergyPolicy.swift`, `ElsepinProgressLabel.swift`, `RoutePlannerSheet.swift` | iOS 27 hint only affects discretionary visuals. Never use it to change location-write or Stop timing. Preview line cache assumes route ID changes with geometry. See ENERGY-REVIEW. |
| Route-card collapse | `RootView.swift`: `BottomControlsView`, `routeDetailsCollapsed`, `compactJourneyPanel` | Presentation-only toggle. Reset on route ID changes, not progress ticks. Keep command controls/warnings outside hidden detail; preserve overlay viewport and skip code. Build 73 compiles the smaller shared header/handle; see UI-POLISH device checks. |
| Incident diagnostics (66) | `Shared/DeveloperIncident.swift`, `DeveloperLogStore.swift`, `SessionTimeline.swift`; `SessionTimelineView.swift`; `Tests/DeveloperIncidentTests.swift` | Bounded off-main JSONL slice around retained marker; preserve full log and notes, report truncation/gaps, expire with original batch. RouteDiagnosticAttempt IDs only observe map/engine transitions; never gate movement. Do not log per-frame drag coordinates or credentials. |
| Combined Nearby/check polling (66) | `CloudFindMy/render_server.py` (`Owner.read_report`), `nearby_web.py`, `test_polling.py` | One short-lived per-target cooldown cache; preserve original timestamps and observer identity. Distinguish permanent auth failures from transient unavailable; one provider failure must not sign out the other. |
| Search / route crash follow-up (63) | `RoutePlaceSearchSheet.swift`, `MapHomeView.swift` | General search results stay in the picker; cancellation generations reject stale results. Native route-hold coordinates, matching route/index guards, interrupted-touch cleanup. Device crash cause/retest pending. |
| Simulated route estimates (63) | `Shared/RouteTiming.swift`, `RouteBuilder.swift`, `SpoofSession.swift`, `RoutePlannerSheet.swift` | Shared motion rules, cached profiles, section speeds, independent remaining stop waits; keep simulated and Apple travel estimates distinct. Tests: `Tests/RouteTimingTests.swift`. |
| Route update cadence (63) | `Shared/TripFeatures.swift` → `RoutePlaybackClock`, `SpoofSession.startRoutePlayback`; `Tests/PrecisionControlsTests.swift` | Successful-confirmation spacing and conservative native-write latency estimate; no burst catch-up after a slow response, reset after seek/resume. Preserve monotonic clock and maximum suspension gap; no direct control of third-party MPH. |
| Pairing Live Activity (build 61, native build passed; device acceptance pending) | `Elsepin/Engine/PairOnDeviceService.swift`, `SessionActivityController.swift`; `Shared/PairingActivity.swift`, `SessionPresentation.swift`; `ElsepinActivity/ElsepinLiveActivity.swift` | Foreground activity creation, native PIN callback, one setup/session writer, stale/code privacy, lifecycle cleanup. Preserve per-attempt callback ownership and serial update ordering; do not log/export codes or create a second Island. Tests: `Tests/PairingActivityTests.swift`. |
| Reset / local wipe (unreleased) | `Shared/AppResetRules.swift`, `Elsepin/Support/AppResetController.swift`, `Elsepin/Features/Settings/AppResetSection.swift` | Settings-only defaults; full local wipe or preserve pairing/setup; destructive review, app-lock authentication, idle/native-worker guards, failure reporting; [scope and tests](RESET-AND-RECENTLY-DELETED.md) |
| Recently Deleted selection (unreleased) | `Shared/DeletedLibraryItem.swift`, `Elsepin/Support/RecentlyDeletedStore.swift`, `Elsepin/Features/Settings/RecentlyDeletedView.swift` | Select/all/none, mixed type confirmation, stale selection guard and atomic permanent deletion |
| App entry / privacy | `Elsepin/App/ElsepinApp.swift`, `Elsepin/Support/AppPrivacyController.swift`, `Shared/PrivacyRules.swift` | Setup, unlock, file/deep-link entry, protected content |
| Motion pilot (unreleased) | `Elsepin/Support/ElsepinDesign.swift`, `Elsepin/Features/Map/RootView.swift`, `MapHomeView.swift` | Opt-in immediate press feedback and scoped spring release on six map actions; native button semantics, Reduce Motion and disabled-state gates. [Audit, priorities and device acceptance](MOTION-AUDIT.md); not yet natively compiled or device-tested. |
| Tray and joystick touch safety (unreleased) | `Elsepin/Features/Map/RootView.swift`, `Elsepin/Features/Joystick/JoystickPad.swift`, `Shared/ControlInteraction.swift`, `Tests/ControlInteractionTests.swift` | Cancel restores the tray's committed anchor and immediately zeros held movement. Block stale touch/nudge callbacks; only the visible pad accepts input. Native handle button, projected release, finite vectors and Reduce Motion. 16 new logic tests pass in WSL; iOS event delivery/feel still needs native validation. |
| Tabs / session tray | `Elsepin/Features/Map/RootView.swift` | Map/Library/Settings navigation, compact route controls, selected-tab restoration |
| Map / route planning | `Elsepin/Features/Map/MapHomeView.swift`, `Elsepin/Features/Routes/RoutePlannerSheet.swift`, `Elsepin/Engine/RoutePlanner.swift`, `RouteBuilder.swift` | Place selection, route alternatives, numbered timeline, editable plans |
| Stop durations | `Elsepin/Features/Routes/StopDurationControl.swift`, `RoutePlacesEditor.swift`, `TripViews.swift`; `Shared/SpeedUnit.swift`, `TripFeatures.swift`, `RouteLifecycle.swift` | One h/m/s editor across screens; shared bounds, countdown and live insertion |
| Rehearsal / editing | `Elsepin/Features/Routes/RouteEditorViews.swift`, `PathEditorSheet.swift`; `Shared/RouteEditing.swift` | Preview-only playback, seeking, stop restoration, path/section edits |
| Actual simulation | `Elsepin/Engine/SpoofSession.swift`, `Elsepin/Features/Routes/TravelControls.swift`, `Elsepin/Features/Joystick/JoystickPad.swift` | Commands, movement, pause/resume, confirmation evidence and stop progress |
| Backup input (2.5.5 test) | `Shared/BackupImportReader.swift`, `Elsepin/Support/LibraryBackupInput.swift`, `Elsepin/Features/Settings/LibraryBackupView.swift` | File-data picker and native Paste; shared validation; bounded coordinated reads; persistent presentation; review navigation |
| Units / library | `Shared/SpeedUnit.swift`, `Elsepin/Features/Settings/UsualSpeedsSettingsView.swift`, `SettingsView.swift`, `Shared/LibraryBackup.swift` | MPH/KPH at display boundary; saved speeds remain MPH; places/trips/backups |
| Interface / icons | `Shared/ElsepinAppearance.swift`, `Shared/ElsepinBrandViews.swift`, `Elsepin/Support/ElsepinAppearanceController.swift`, `Elsepin/Features/Settings/AppearanceSettingsView.swift` | Eight light/dark themes, thirteen independent icon choices, saved preferences, shared widget marks, native appearance transition |
| Approved icon sources / exports | `Brand/AppearanceIcons/design-approval.yaml`, `Brand/AppearanceIcons/approved-sources.json`, `scripts/prepare_approved_icons.py`, `scripts/check_appearance.py` | Approved complete artwork, source digests, reproducible sizing, automatic system appearances for four additions; preserves historical icons |
| Location history | `Elsepin/Support/LocationVerificationController.swift`, `Shared/LocationVerification.swift` | Current search access and intervals for comparing reports to accepted points. Preserve gaps on retry. |
| External reports | `Elsepin/Support/CompanionClient.swift`, `RemoteFindMyController.swift`, `Companion/`, `CloudFindMy/` | Windows Apple/Life360 adapters and Render Apple/Life360 adapters; independent auth/error/freshness states |
| Cloud settings / help | `Elsepin/Features/Settings/RemoteFindMyView.swift`, `FindMyChecksView.swift`, `Elsepin/Support/RemoteFindMyController.swift`, `docs/CLOUD-GUIDE.md` | Compact existing settings, Advanced tutorial link, optional Nearby capability discovery; no new native polling or automatic movement |
| Nearby place alerts (experimental) | `CloudFindMy/nearby.py`, `nearby_web.py`, `web_push.py`, `web_ui.py`, `static/`, `test_nearby.py` | Independent opt-in fixed-circle monitoring; existing Apple device or authorized Life360 Circle members; freshness/uncertainty/confirmation, explicit acknowledgement, repeat policy, encrypted private state and Web Push. No Find My People, moving real-me anchor, or native IPA push |
| Live Activities / Island | `Elsepin/Engine/SessionActivityController.swift`, `Shared/SessionPresentation.swift`, `Shared/RemoteFindMy.swift`, `Shared/CloudServiceChecks.swift`, `ElsepinActivity/ElsepinLiveActivity.swift` | One activity with separate Find My and Life360 evidence, visibility preferences, stale handling and app links |
| Official update notices | `Shared/StableReleaseUpdates.swift`, `Elsepin/Support/AppUpdateController.swift`, `Elsepin/Features/Settings/AppUpdateNotice.swift`, `SettingsView.swift` | Daily foreground-only GitHub check, ETag/cache/dismissal persistence, stable version and URL validation, native Settings notice; build channel in app Info.plist/project settings |
| Packaging / validation | `project.yml`, `Elsepin.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`, `scripts/`, `Tests/` | Versions, identities, sources, model/helper tests, app/extension build, IPA validation |

## Branding boundaries

- Visible names and descriptions: SwiftUI copy, notifications, Info.plist display
  strings, help/setup, README/release text and helper pages. Review all together
  for any future selected name.
- Visual assets: `Brand/`, icon packages/catalogs, previews, screenshots, and the
  shared activity/widget mark. Update resource references and packaging checks.
- Compatibility contracts: bundle IDs/app groups, URL schemes, Keychain services,
  defaults keys, widget kinds, backup formats and helper protocols. These require
  a migration decision, not a blind replacement of Shift/Locus text. The official
  update endpoint and allowed release URLs are also tied to the repository identity.
- Attribution: retain upstream names in licensing, notices and historical facts.

No new brand has been selected. The 2.5.0 identity separation is already a storage
migration from 2.4.x; see [migration instructions](TESTING-2.5.md).

Selective import (official from 2.5.7): `Shared/BackupImportReview.swift` owns per-setting differences and selection plans; `Elsepin/Features/Settings/BackupImportReviewView.swift` owns the checkboxes and confirmation. `LibraryBackupView.swift` owns file/Paste input and export scope. See `IMPORT-TEST-CHECKLIST.md` for separate samples.

Named areas: `Shared/NamedArea.swift` owns interior-overlap geometry; `NamedAreasView.swift` and `PathEditorSheet.swift` show validation; `SketchMapView.swift` caches saved outlines and labels. Persistence/import guards are in `SpoofSession.swift` and `LibraryBackup.swift`.

Location widgets: `Shared/WidgetLibrary.swift` owns the bounded name/ID catalog and preview links; `HomeWidgetPublisher.swift` publishes on changes; `ElsepinHomeWidgets.swift` owns App Intents configuration; `RootView.swift` resolves saved IDs into preview pins only. Only manual controls call Teleport/Start.

## Elsepin 2.6 maintenance

Start with the [Product Atlas](BRAND-MAP.md) for appearance, identity, distribution and compatibility dependencies. The older entries above describe historical source owners.

## 2.6.1 appearance and compatibility navigation
- `Shared/ElsepinAppearance.swift`: theme catalog, Bloom default, retired Abyss decoder. Keep unknown JSON values as errors; do not silently map every invalid theme.
- `Shared/AppearancePolicy.swift`: Solid/Glass choices, fixed typography and legacy `theme`-to-Solid decoding. Preserve serialized backup compatibility.
- `Elsepin/Support/AppearancePresentation.swift`: rounded/compact presentation; never shrink accessibility categories.
- `Elsepin/Support/SessionPreferences.swift`: persisted surface/theme and theme-owned color mode. Preserve storage keys.
- `Elsepin/Features/Settings/AppearanceSettingsView.swift`: theme/surface/icon UI. All Elsepin icons remain available.
- `Elsepin/Engine/SpoofSession.swift`: backup export/import integration; fixed exported typography and ignored retired controls.
- `Shared/BackupImportReview.swift`: selectable import fields; retired presentation controls must not reappear.
- `Tests/AppearancePolicyTests.swift`, `Tests/LibraryBackupTests.swift`, `Tests/BackupImportReviewTests.swift`: migration, library preservation and selective-import regression coverage.

Settings search layout: `Elsepin/Features/Settings/SettingsView.swift` owns the inline title, automatic navigation search drawer and scroll-content top margin. Preserve swipe-to-reveal; do not force `.always` or overlay search over the list. Confirm scroll behavior on-device.

## Settings polish and JSON helper (build 61)
`SettingsView.settingsIdentity` is the single Appearance entry: retain its larger identity card and slogan while other settings stay compact, per the user's comparison choice. `destination(for:)` retains search navigation. `AppearanceSettingsView` places surfaces before themes. `LibraryBackupView` owns the JSON link's sheet state and blocks it while a picker, export or analysis is active. `BackupJSONBrowser` wraps Safari and dismisses through its coordinator; never add script/clipboard bridges or auto-upload backup data. Preserve the file picker's existing access-lease lifecycle in `LibraryBackupInput`.

## Route interaction and stop discovery (build 64)
- `MapHomeView.swift` owns the distance marker and explicit Teleport button.
  `NativeRouteTouch.swift` keeps UIKit touch projection inside the native map;
  do not capture MapProxy or CoordinateSpaceConverter in those UIKit callbacks.
  SwiftUI projects the selected distance only from its view/camera observers.
- `Shared/RouteGeometry.swift` owns bounded indexed and screen-space snapping;
  `Tests/RouteMarkerTests.swift` covers corners, overlap, date line and long paths.
- `RouteStopSearchSheet.swift` owns draft-stop discovery and cancellation. Its
  private MainActor model discards stale responses and limits each submission
  to four requests. Do not turn this into per-keystroke or background polling.
- `Shared/RouteSearchCorridor.swift` owns geometry/ranking/insertion policy;
  `Tests/RouteSearchCorridorTests.swift` covers it without provider accounts.
- `RoutePlanner.addWaypoint(insertAlongRoute:)` preserves existing stop order
  and section choices. All additions rebuild a preview, never an active journey.
- `RoutePlannerSheet.RouteNestedOptions` indents child settings using the existing
  theme palette. Preserve large accessibility text and 44-point actions.

## Native trust/delegate maintenance (build 65)
- `CompanionClient.PinnedCompanionDelegate` and `RemoteFindMyController.RemoteFindMyTrust`
  pin the first certificate from `SecTrustCopyCertificateChain`, not an intermediate.
  Preserve host checks and redirect rejection. Managed HTTPS remains system-validated.
- Create the lazy location manager on the main actor for the search permission snapshot. Accepted points and report matching do not request an independent device reading.
- Sources: [Apple Security trust header](https://github.com/apple-oss-distributions/Security/blob/main/trust/headers/SecTrust.h),
  [Core Location callback delivery](https://developer.apple.com/documentation/corelocation/cllocationmanager).

## Native request progress (build 67)

`Elsepin/Support/ElsepinProgressLabel.swift` owns the small native progress label.
`Shared/ProgressMotion.swift` / `Tests/ProgressMotionTests.swift` cover motion gates.
Callers: `RoutePlaceSearchSheet`, `RouteStopSearchSheet`, `RemoteFindMyView`.
Read [NATIVE-PROGRESS.md](NATIVE-PROGRESS.md) before changing the dependency or
motion lifecycle. Request ownership, cancellation and result/error paths stay in
the existing callers; the visual must never trigger work or delay completion.

## Session closure and relaunch

`ElsepinApp.swift` / `SessionLifecycleDelegate` receives UIKit's optional termination
callback. `SpoofSession.prepareForTermination` preserves recovery, stops process
workers and closes the location command gate through
`LocationEngine.prepareForTermination`; teardown does not send a location clear.
`SessionLifetime` owns its process command gate and legacy unfinished-location
evidence. Never run this cleanup for ordinary background/inactive scenes or block
waiting for the C queue.

`TripResumePolicy` and `TripRecoveryStore` persist/consume automatic recovery intent
separately from asynchronous checkpoint writes, so Pause/Stop cannot be overwritten
by a late file write. `SpoofSession.updateAutomaticRecovery` observes Wi-Fi only
while an eligible launch recovery waits in the unlocked foreground; one attempt,
then manual retry on failure. `restoreTripDisplay` restores the saved map/card
without claiming a device confirmation. Do not bypass epoch/worker guards or count
downtime as movement. See [lifecycle details](SESSION-CLOSURE.md).

## Pins and search (build 69)

- `PinEditor.swift`: naming, map placement and optional favorite. Does not send movement.
- `SavedPinMapIcon.swift`: centered, size-adjustable marker and accessible hit target. Build 71 selects a preview on tap; its name bubble never shifts the coordinate. `MapFavoriteButton.swift` toggles stars without naming or movement.
- `SavedPlace.swift`, `LibraryBackup.swift`: optional favorite flag; nil means an old favorite. `SpoofSession.savedPins` owns all pins; `favorites` is filtered display only. Import/export/widgets must use all pins.
- `SettingsView.swift` / `PlacesView`: Library categories and Favorites headings. `TripViews.swift`: saved route favorite action.
- `Shared/RecentRoute.swift` and `Shared/RecentRouteStore.swift` own bounded, local-only route history. Each workspace stores it in `RecentRouteHistory/RecentRoutes.json`, excluded from device backups. Older installs migrate their preferences payload on read. Keep clear, reset and retention in `SpoofSession` in sync.
- `PlaceSearchRequest.swift`, `PlaceSearchIntent.swift`: native cancellation, deadlines, category interpretation. Never choose or move to a result automatically.
- `RouteDirectionsRequest.swift`: cancels the native directions operation when its owning draft is canceled; no changes to the returned route geometry.
- `RoutePlaceSearchSheet.swift`: Home search and recent pin/route actions. `RouteStopSearchSheet.swift`: draft stop insertion or active-route browsing.
- `MapLocationSearch.swift`, `NamedAreasView.swift`, `SketchMapView.swift`: camera-only area search; never clear existing corners.
- `DisplayEnergyPolicy.swift`, `RouteLifecycle.swift`: display/wait scheduling. Movement clocks, connection verification and recovery cadence are separate safety requirements.

## Map visibility (build 70)

- `Elsepin/Features/Map/MapOptionsMenu.swift`: existing layers-button menu, map styles,
  cached `MKPolygon` geometry. No new timer or location subscription.
- `MapHomeView.swift`: area overlays and cached visible pins; selected destinations
  must remain visible with saved pins hidden. Never change route movement here.
- `SessionPreferences.swift`: visibility defaults and persistence. Backup display
  flags are optional; absent legacy fields preserve current values. Review/import
  and reset owners remain `BackupImportReview.swift`, `SpoofSession.swift`,
  `AppResetRules.swift`; compatibility tests are in `BackupImportReviewTests.swift`.
- [Energy review](ENERGY-REVIEW.md): lifecycle owners, audit evidence, and physical
  device profiling still required before claiming battery savings.
