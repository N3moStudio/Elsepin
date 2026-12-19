# Elsepin UI polish notes

> **Read [Elsepin style and decisions](ELSEPIN-STYLE.md) first.** This page is historical evidence by build. Earlier descriptions of Bloom, Solid, five-mile pin visibility and Saved as a default shortcut have been superseded. Preserve the dated notes for context.

Read this before applying new design skills or continuing the video-inspired
polish. Current implementation and device evidence are in [CURRENT-WORK](CURRENT-WORK.md).

## Build 112 interaction audit

This inventory records source inspection from the build 111 baseline
(`1abb36a4b0254efc6807688fec12a8630aca4c44`). The interaction checks below require
an iOS run. The findings identify which controls need attention before that run.

| Entry point | Reachable surfaces reviewed in source | Distinct findings |
| --- | --- | --- |
| Setup | Wi-Fi and LocalDevVPN status, pairing options and file picker, on-device pairing, progress/retry, setup dismissal | The LocalDevVPN row uses plain press styling next to quiet status rows. Import, Paste and Pair again set a minimum height on the button without a full-width label target. |
| Map and search | Idle search, result/suggestion/Recents rows, search area, action sheet, route search and directions, map options, drawing, favorites, planner and stop editors | The idle search launcher and the active Search/Directions card use plain styling. Search results already define full-width hit rectangles. Give submit, selection and clear-search controls a definite press response while preserving the launcher's title and the active card's page-switch target. |
| Map movement and recovery | Prepared, active, paused, held and interrupted cards, connection details, joystick/speed, directions-step review, jump chooser, jump/Undo, next route | Available direction steps have a full row and chevron but plain press styling. Keep unavailable steps informational. The speed Reset already has an explicit wide label, press feedback and a VoiceOver value. Keep the jump confirmation and Undo distinct. |
| Library | Favorites, Pins, Routes, Areas, folders, filtered/empty states, pin/area editors, saved-route actions/history, recovery and Recently Deleted | Add pin, Create a route and Draw a named area need a distinctive full-width action treatment. Draw an exact path has the same issue in planner Options. The pin row already separates selection, favorite and overflow. Keep the Recently Deleted selection gutter separate and preserve confirmation on destructive commands. |
| Settings | Appearance, presets/preview, movement defaults, shortcuts/recovery, notifications/Live Activity, widgets, privacy/backup, Find My, connection/pairing, reports/diagnostics, experimental, about/updates | Give New, Rename and Delete preset clear action surfaces and preserve the native destructive confirmation. The updates check already shows progress within a styled button. The update banner's More info link has a narrow label target beside a separately accessible dismiss action. |
| Development VPN | Teleport connection check, LocalDevVPN fallback and advanced address, one-minute VPN startup test | Make check/cancel/fallback, external open/install and address save, and startup-test controls visually actionable. Keep current path, iOS VPN status and provider rows quiet. Keep the startup confirmation native. |

Use full-width label frames and explicit content shapes for row actions. Keep
separate rectangular targets for adjacent icons, info buttons, menus and toggles.
`ElsepinActionStyle` already supplies a 44-point compact action, immediate press
feedback and Reduce Motion handling. The search launcher and navigation rows need
press feedback that preserves their existing typography and surface. Keep native
navigation, toggles, alerts and VoiceOver roles.

### Candidate corrections and interaction evidence

Build 112 gives the search launcher, selectable search results and direction steps full-row pressed feedback. It adds visible actions to pairing options, Library creation, planner drawing, preset management, the update link and development VPN controls. The Appearance card opens as a single target. Each preset option has a separate help button. Connection details places Retry beside the acknowledgement and keeps its progress in that row.

The simulator focus exercises outer-edge hits for search, results, Reset and Retry clear, and checks that opening help preserves its adjacent switch. Physical Back, VoiceOver traversal, slider feel, and Maps after a connection loss still need the signed phone.

## Post-build-82 flow review - 14 November 2026 (local, not natively built)

Scope: refine the continuous Map -> search/select -> planner -> active route ->
Library flow. The existing themes, compact tray, larger Settings identity card,
native pushed editors, explicit movement confirmation and full product remain.
This is not a new design system or a settings redesign.

### Feature and state inventory

This inventory identifies owners and boundaries, not a claim of device acceptance
or an exhaustive audit of every implementation in the product.

| Feature | Current owners | States and constraints carried forward |
| --- | --- | --- |
| Map / Library / Settings shell | `RootView`, `MapHomeView`, `PlacesView`, `SettingsView` | Idle, selected pin, held location, prepared/moving/interrupted route; one persistent map and tab shell, overlays do not resize the map. |
| Setup / pairing | `SetupFlowView`, `PairOnDeviceView`, `SetupConnectionModel` | Discovery, connected, awaiting code, success, retry; notification/Live Activity pairing code; no pairing or credential changes. |
| Connection and clearing | `SpoofSession`, `LocationEngine`, `ConnectionDetailsView`, `SessionPresentation` | Connecting, confirmed, reconnecting, unverified, stopping, failed; fresh commands and uncertain-clear evidence remain authoritative. |
| Dropped / saved pins | `PinEditor`, `PinDraft`, `SavedPinMapIcon`, `PinLocationLookup`, `MapFavoriteButton` | Explicit Save/Cancel; manual taps do not name or look up addresses; search fills only a blank name; optional custom emoji/color. |
| Pin range / map scale | `SavedPinVisibility`, `SessionPreferences`, `MapHomeView`, `AppearanceSettingsView` | Ground width, 0.5-20 mi, default 5; draft/selected pin separate; native scale and camera-end refresh preserved. Phone acceptance is still pending. |
| Search / Recents | `RoutePlaceSearchSheet`, `RouteStopSearchSheet`, `PlaceSearchRequest` | Suggestions, submitted results, chosen search area, cancel/failure/empty states; pin actions differ from stored routes; no implicit movement. |
| Route planning / editing | `RoutePlanner`, `RoutePlannerSheet`, `RouteLegEditing`, `RouteStopSearchSheet` | Start/stops/destination, per-leg mode/speed, keep/recalculate, saved-path restore, practice preview, explicit Show then Start. |
| Drawing / GPX / map expansion | `MapHomeView`, `SketchMapView`, `PathEditorSheet`, `GPXCodec` | Draft drawing, undo/redo, import/export, full-map Save/Cancel and camera continuity; no new gesture recognizers. |
| Playback / joystick / next route | `SpoofSession`, `TravelControls`, `TripViews`, `NextRouteEditor` | Start, pause/resume, stops, hold, clear, jump/undo and next-route confirmation/cancellation; canceling next never stops the current trip. |
| Library / favorites / folders | `TripLibrary`, `PlacesView`, `SavedTripsSection`, `MapFavoriteButton` | Save vs favorite on the same record, named pins/routes, filtered and empty lists, history and guarded deletion. |
| Areas / Recently Deleted | `NamedAreasView`, `AreaCornerHistory`, `RecentlyDeletedView`, `DeletedItemsSelectionSweep` | Draft corner undo/redo, search/expansion, overlap validation, restoration and confirmed deletion; selection coordinates unchanged. |
| Backups / themes / privacy / demo | `LibraryBackupView`, `BackupImportReviewView`, `ShiftAppearance`, `AppPrivacyController`, `DevModeController` | Selective import, compatibility and current-value comparison, approved themes, lock/unlock, workspace isolation and stale-write guards; persistence untouched. |
| Widgets / Live Activity / helpers | `HomeWidgetPublisher`, `ElsepinHomeWidgets`, `SessionActivityController`, `ElsepinLiveActivity`, `CompanionClient`, `RemoteFindMyController`, `CloudFindMy` | Widget actions prepare only, signed App Group limits, stale activity evidence, optional provider/helper authentication; no new permissions, polling or movement authority. |

### Findings addressed in this slice

- **Narrow toolbar overflow:** five 44-point controls plus along-route Search,
  jump Undo and Follow require about 420 points including margins. A single
  HStack could not fit them on narrower phones. `MapToolbarLayout` measures its
  two existing groups and wraps the auxiliary group only when needed. It keeps
  control/dialog identity, 44-point targets, the scale and all actions.
- **Long active-route tray:** details and commands shared one unbounded stack.
  Details now scroll only when they cannot fit below the measured map toolbar;
  Pause/Resume, Stop and connection retry remain outside that scroll area.
  The map's native viewport remains an overlay host, never resized by the tray.
- **Misleading initial route state:** the worker creates `.moving` before its
  first write succeeds. `RouteJourneyPresentation` gives connection evidence
  precedence, showing Starting/Checking/Unverified rather than Following route.
  Recovery, pause and confirmed arrival retain their meanings.
- **Directions failure dead end:** a failed preview with both endpoints chosen
  still said to choose endpoints. `RoutePlanningReadiness` now offers Find/Retry
  directions and acknowledges the retained places. Existing restore-previous-path
  behavior and Show -> Start confirmation remain intact.
- **Search interruption:** repeated keyboard submission no longer cancels and
  restarts the same in-flight request. Query/area changes still cancel and replace
  it. Both search lists use native interactive keyboard dismissal. A fresh search
  clears an old category-fallback note.
- **Library clarity:** filtered-empty pins/routes explicitly say no matches or
  an empty folder, instead of implying that saved data is missing. Pin favorite
  buttons include the item name in their VoiceOver label.
- **Readability/adaptivity:** the text-bearing map tray uses regular rather than
  clear glass. Solid, Reduce Transparency and increased-contrast fallbacks remain.
  Long route/next-route names wrap; accessibility-size shortcuts stack; custom
  tray entry respects Reduce Motion. No decorative motion or new haptics added.

### Evidence and remaining acceptance

Source review began on clean `19de0e0`, using the current worktree. Codebase Memory
project `C-Users-naith-Documents-GitHub-Elsepin` initially reported generation
`2026-11-14T21:51:55Z`; architecture/caller traces and exact-path coverage were
checked. Generic Swift `map`/`point` call edges were not treated as authoritative;
the actual source was read. Excluded docs were read directly. When the MCP
transport closed later, the installed CLI successfully refreshed the index.
Unchanged partial parses in LocationEngine/WidgetLibrary and an existing probe
test are limitations, not evidence of dead code or complete coverage.

Lead workflow: Impeccable native polish/audit guidance, supplemented by the
installed Build iOS Apps UI-pattern and Liquid Glass guides. Axiom/Apple Look
were absent from the current catalog. Historical owner screenshots informed
the retained compact spacing; no screenshot is presented as this revision.

Apple's [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials)
supports regular glass for text legibility over varied backgrounds. Its
[motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion)
supports brief, purposeful, interruptible feedback and optional movement. Native
[Layout](https://developer.apple.com/documentation/swiftui/layout) and
[ViewThatFits](https://developer.apple.com/documentation/swiftui/viewthatfits)
provide the bounded adaptations without new libraries. Research checked 14 November.

Pending: native compile and nine new Swift regression tests, iPhone/iPad small
window layout at default/max text, light/dark/Solid/Glass, Reduce Motion/Transparency,
VoiceOver traversal, interrupting a search, and retry after unavailable directions.
Keep build 82's separate physical scale/zoom/slider checks pending. No measured
smoothness, battery or crash-free claim follows from these source changes.

Optional future visual alternatives are deferred until those interactions are
seen on a device. No Awwwards/web composition or new animation was needed to
resolve these source-confirmed problems.

## Build 82 visibility feedback (compiled; phone acceptance pending)

- Keep pins visible across wider neighborhood views. Base the cutoff on visible
  ground-map span, not camera height. Expose a 0.5-20 mi slider under the existing
  Map pins group; default 5 mi. One explanatory line distinguishes span from radius.
- Use MapKit's own compact scale below the main toolbar, leading aligned and
  noninteractive. Do not add a competing map, timer or large new status panel.
- The same range applies to neighboring Library pins while editing; the draft pin
  and route/current-location markers stay visible independently of this filter.

## Build 81 pin feedback (compiled; phone acceptance pending)

- No address row or address request in the Library pin editor. Address lookup
  belongs to main-map selection; retain addresses in Recents where useful.
- Show emoji input only after choosing Custom emoji in Symbol. Reject invalid
  input before display; selecting a standard symbol clears the custom emoji.
- Hide saved pins beyond the configured zoom span. Keep the edited/selected pin and
  route/current-location markers visible; retain the Pins visibility toggle.
- Put queued next-route cancellation in the route menu as well as its arrival
  controls. Canceling the queued trip must not stop the current one.

## Build 80 corrections (compiled; device checks recorded in CURRENT-WORK)

- Keep the route map visible before directions exist and after failures. Fit is
  explicit; a saved path must not silently turn into fresh directions.
- Pin expansion is a separate Search-row button, never an automatic Form-row
  action. Keep the map camera across expansion; edited pins start zoomed in.
- Manual pin-editor taps leave naming to the user. Search results may fill a
  blank name. Main-map bubbles remain name-only; see the newer address rule above.
- Show the existing pin symbol/emoji without an added white backing circle.
- Scope search to a chosen map area only after an explicit user action. Opening
  a normal Start/Destination editor must still allow a different city.

## Build 79 refinements

- Keep the compact tray, but share header/action/footer spacing between one- and
  two-button states. Do not restore collapse on a plain pin/held-location card.
- Pin/area editors use taller maps and a full-screen expansion with search. Keep
  the same draft and camera, unmount the hidden map, and leave Save/Cancel explicit.
- Pin names are persistent only when saved; a dropped-pin lookup is a label hint.
  Preserve user names and exact coordinates. Recents may show secondary addresses;
  the Library editor follows the newer address rule above. Map bubbles show names.
- Route stars first offer plain Save or Save & Favorite. Once saved, star toggles
  favorite status on the same record; it must not duplicate or delete the route.
- Next-route planning is optional and separate from the first route's draft.
  Its inner confirmation returns to setup; it must not imply movement has begun.
- Recently Deleted selection uses the same screen coordinates for finger and rows.
  Check dragging in both directions after scrolling on a phone. Geometry tests do
  not establish native gesture acceptance.

## Build 75 feedback follow-up (privately compiled; device checks pending)

- A route label does not add a saved map pin. Say so in its editor; saved/recent
  route snapshots may retain the label. Saving a route and naming a Library pin
  are still separate operations.
- Search fields belong to their pushed editor, never a retained native search
  controller on the planner's ancestor. Preserve native Back/edge-pop; clear
  focus and cancel searches when leaving. Keep the full-screen stop selector.
- Preserve the route preview until the first command succeeds. Failure alone
  must not discard the user's draft or silently clear an uncertain location.
- In-flight smoothing is labeled "This route only." Saved/recovered routes
  carry it, but future defaults must not change.
- Swipe actions supplement existing pin/route menus. Destructive actions require
  confirmation and do not permit full-swipe deletion; keep active-route guards.
- Import Overview uses headings/indentation for Added and Changed settings,
  showing selected counts and current-to-applied values. Do not claim comparison
  with app defaults unless that comparison actually uses defaults.

Phone layout, keyboard cleanup and swipe acceptance remain unverified for these
new changes. Keep map gesture configuration stable; missing native coordinates
fail the gesture instead of falling back to a stale SwiftUI converter.

## Build 74 planner and navigation rules

Current planner: remove Whole route/Individual leg settings,
Route notes and Edit names & places from planning. Movement lives on the incoming
leg; arrival behavior lives beneath Destination. Three-dot menus name endpoints
and stops; Start also offers Name route. Move places on map stays available.
Network changes offer Keep current path or Recalculate; neither starts movement.

Use visual grouping by task, not by individual control. A heading, whitespace and
divider are usually enough inside editors; avoid a rounded background per label,
picker or speed control. The leg editor uses plain rows/checkmarks and one speed
group. Options expands one related group. This does not authorize removing the
approved large Settings identity card, theme surfaces or meaningful error feedback.

Pushed editors retain native Back and edge-pop; standalone modals keep dismissal
controls. Do not replace edge-pop with a broad drag gesture that fights map panning.
Settings pages already use native navigation and must retain it. Add Stop's map
expands from its lower-right control and supports search, result selection and a
custom pin. Confirm before adding; defer the nested pop before editing the route.
Exact-path pauses snap the selection to the path and still need Add confirmation.
Idle guidance alone has no collapse arrow. Device gesture/layout acceptance remains
separate from compilation.

## Build 73 owner-directed planner/tray changes (historical)

The supplied screenshots approve a smaller map tray and removal of its Settings
and More buttons. Main Settings remains a tab; Saved/Joystick default shortcuts
stay, with Speed/Pause still available in shortcut customization. The collapse
handle shares the compact header row and retains drag/interruption handling.
Decorative sizing/text is smaller; actionable targets remain at least 44pt.

Planner order is preview, Stops (each incoming leg edits mode/speed), Whole route,
Summary, then one Options disclosure with indented Behavior, Edit route and Files
& drawing groups. Remove the circled timing explanations, retaining meaningful
errors, walking-path provenance and Start confirmation. Saved/custom paths keep
their geometry for speed edits; active edits require explicit hold confirmation.

Prepared-route map taps must do nothing until X. Recent-route taps open planning,
never start movement. Hybrid's distinct label/road overlay is named Satellite +
labels; keep its stored value. Physical compact/accessibility layout, navigation
interruption and gestures remain phone acceptance checks after native validation.

## Product constraints

Keep the established Elsepin identity, eight themes, thirteen icons, Bloom/Solid
defaults and compact rounded presentation, including accessibility text sizes.
Keep the larger Settings identity card, swipe-revealed search, native navigation,
explicit movement confirmation, cancellation, backup compatibility and honest
provider status. Design advice is not permission to change these decisions.

Use Axiom for native implementation. The installed `unslop` skill supplements
visual review; its web-specific font, grayscale, 32–36px navigation, animation
and logo rules do not replace our native controls, touch targets, chosen colors,
icon artwork or Reduce Motion behavior. Preserve its upstream manual unchanged.
Do not remove options just to satisfy a choice-count rule.

## Sources reviewed — 30 October 2026

Three user-provided MP4s were inspected through sampled frames and local audio
transcription (automatic transcripts can contain recognition errors):

- Cecilia Kim's Nessie motion example, 54.9 seconds: changing numbers, major
  success feedback, loading placeholders, optional shader backgrounds and
  Reduce Motion/Low Power considerations.
- Design transformation roundup, 35.9 seconds: Damir Sokolovsky's dashboard
  example and his forthcoming-at-recording `unslop` skill.
- Motion UI Interface UX examples, 100.9 seconds: discoverable scrolling,
  modal focus, contextual notices, less typing, connected steps and fewer
  simultaneous choices. Its exact percentages and study claims were not
  independently verified and are not universal product requirements.

Installed [unslop by Damir Sokolovsky](https://github.com/heydamir/unslop),
CC BY 4.0, from commit `4652254daff586ff4739849395a127b56f7f8cc7` using the skill
installer. The installed directory is `C:/Users/naith/.codex/skills/unslop`.
Existing skills remain intact. Optional upstream snapshot/story scripts were
inspected, not executed. No image service, paid provider or plugin hook added.

## Direction

Product: an iPhone location tool with deliberate manual movement controls.
Character: calm, tactile, precise. World: maps and wayfinding. Visual emphasis:
the selected destination and the next useful action. Signature: connected steps
where a task actually has a sequence. Use the existing theme and component system.

## First local pass

| Before | After | Why |
| --- | --- | --- |
| Pairing instructions mention the Island before opening Settings; four dense paragraphs | Three numbered, connected steps in task order, with short headings | Makes the next action easier to locate without changing the native protocol |
| Pairing sheet paints a system background over the theme canvas | Existing themed screen background shows through | Matches the selected theme |
| Always-visible troubleshooting card | Removed; no Pairing help disclosure | User requested removal after reviewing the connected-steps preview |
| Separate plain capsule pairing actions | Existing `ShiftActionStyle` | Reuses theme shape, press feedback and Reduce Motion behavior |
| Route mode chips scroll horizontally without an indicator | Adaptive grid; a flexible single column at accessibility sizes | Keeps all five choices visible inside the existing Mode & speed disclosure |

Owners: `Elsepin/Features/Settings/PairOnDeviceView.swift` and
`Elsepin/Features/Routes/RoutePlannerSheet.swift`. No pairing/session engine,
Live Activity code, stored values, permission requests or imports changed.
The step numbers are instructions, not a fabricated progress/completion meter.

## Ideas deliberately held back

- No always-running shader, looping decoration or artificial loading delay.
- Keep native progress indicators where the result shape is unknown; skeletons
  are not automatically better for pairing or routing.
- Do not animate PINs, coordinates or continuously changing countdowns. Reserve
  number transitions for occasional user-triggered changes if a preview proves useful.
- Existing native dialogs already supply focus/dimming. Existing search,
  saved places and advanced disclosures already reduce typing and choices.

## Validation and next device check

### Build 63 activity follow-up

| Before | After | What this changes |
| --- | --- | --- |
| Large status headline, explanatory line, journey state, progress, distance, route name and repeated age | Route/name and distance/ETA lead; short update-status row; bounded timer and one-line labels | Reduces the stacked height visible in the user's clipped Island screenshot |
| Optional provider status can add multiple multiline blocks | Compact provider rows retain separate status and report age | Keeps Find My/Life360 evidence without implying an update command verified another app |
| Normal text hierarchy can crowd at accessibility sizes | Omit the optional route-name line at accessibility sizes; keep status and route progress | Gives the essential information space without globally reducing accessibility text |

Native compilation passed in run 41174566247. Physical-device screenshots
are still needed for all variants; compilation does not prove layout fits. Pairing code, system Island background, privacy and
stale-state behavior are preserved. No decorative activity animation was added.

57 focused Swift tests passed: pairing activity, route planning, appearance and
backup compatibility. Both changed SwiftUI files passed Swift syntax parsing
on WSL. This does not type-check Apple SDK calls or validate native layout.
The conversational comparison passed browser checks at 320/390/736px and its
action/reset interactions; it is an illustrative mockup, not iPhone evidence.
Local evidence: `.build/video-review/` (ignored, not part of the app).

The subsequently authorized build 62 passed native compilation and all 551 CI
tests on run 41126221099; the exact Downloads IPA passed integrity/package checks.
Three pre-existing warnings remain, with no new UI diagnostics. Still check on
iPhone: all themes, small widths, accessibility sizes,
VoiceOver step order, pairing cancel/retry/background PIN delivery, and each
route mode's existing behavior. The delivered build 61 predates this pass.
No IPA, push, deployment or release was made during the initial polish pass.
The user subsequently requested build 62 in Downloads; its native evidence
is recorded in CURRENT-WORK and BUILD-HISTORY. Publication remains excluded.

## Approved build 67 progress exception

The user approved native ThinkingOrbsKit at three existing request-progress labels.
See [scope, motion gates and device acceptance](NATIVE-PROGRESS.md). This supersedes
the earlier blanket preference for native spinners at those labels only; all other
UI constraints and useful existing feedback remain.

## Route-card collapse — local follow-up

The actual owner screenshot shows the large translucent bottom route card above
the tab bar; the top sent-location banner and floating map controls are separate.
The new chevron button minimizes/expands only the bottom card's optional details.
Pause/Resume and Stop keep their existing actions, guards and accessibility-size
stacking. Current-stop/Continue now, arrival/connection feedback, reroute Cancel
and Retry remain visible. The existing ellipsis menu still exposes Mode & speed.
Route progress and remaining distance remain visible. No app identity, preference,
backup, engine, route-marker or map-coordinate change. One view-local Boolean resets
for new route identity; it does not reset on progress updates, pause or app backgrounding.

Local evidence: 447 model tests and RootView Swift 5 syntax parse passed. Existing
command/menu blocks compare identically to build 67. This does not prove native
SwiftUI type checking, height changes, VoiceOver focus or interruption behavior.
The user's report that route skipping works is specific positive device feedback.

After a separately approved native build, test on the phone:

1. Start a disposable saved test route. Confirm the full card initially appears.
2. Tap its down-chevron. Expect more map space, route progress/distance, Pause,
   Stop and the ellipsis menu; speed/ETA/next-stop details should hide.
3. Let it run briefly. Distance/progress should keep updating without expansion
   or any jump caused by the toggle. Pause and Resume while minimized.
4. Expand and minimize several times. Hold/drag a jump marker and explicitly
   confirm a skip; the same route controls and manual confirmation must work.
5. At a route stop, verify the countdown and Continue now remain available when
   minimized. While rerouting, verify Cancel remains available.
6. Disconnect/reconnect only after reaching a safe test state. The connection
   warning and Retry must remain visible. Resolve any failed clear before continuing.
7. Switch apps/lock and return. The panel should keep its presentation state for
   the same route; a newly started route should open expanded. Progress must survive.
8. Enable Reduce Motion, then Low Power separately: toggling should be instant.
   Check large accessibility text and VoiceOver: named expand/collapse button,
   readable route state, reachable Pause/Resume and Stop. Restore preferences.
9. Tap Stop while minimized and verify the normal clear result. This remains the
   same Stop action, not a separate abbreviated implementation.

No new IPA, push or release was authorized for this follow-up. Build 67 remains
the latest verified binary and does not include the collapse control.

Build 68 includes the route-card collapse above plus an explicitly requested change
in recovery controls: saved/reconnecting presentation, Resume/Cancel recovery, and
Cancel reconnect before a location is confirmed. Existing active-route pause/skip/
Stop handling remains; no map viewport resize. See SESSION-CLOSURE.md and the
ordered walkthrough for current behavior. The earlier local 447-test/no-native
record describes the pre-build collapse patch, not final build 68 validation.
