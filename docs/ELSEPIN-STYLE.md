# Elsepin · Design and decisions

## Studio DESIGN-001 · route inspection

Library → Routes opens an independent inspection while the current route continues. Keep its live name and Stop at the top. Show route opens a draft. Switch opens travel choices, Cancel or a downward drag dismisses those choices, and × returns to the current trip. Both Edit buttons open the inspected draft. Use a single join marker, gray skipped path, blue approach, dark remaining path and explicit waits. The planner keeps On arrival and Manually distinct. A fixed footer reserves space for Show route. Open Mode & speed within this planner’s navigation stack. Back drops that leg’s pending edit and Done commits to the approach. The Switch header stays outside the scrollable choice list. Give stop captions room beside the pin and keep the join marker anchored to its coordinate. Include a nearby live position without zooming to a remote city.

Use the native endpoint suggestion on the first save. Keep existing custom and imported names. Open the wait menu above the tray. Custom… opens a single hours, minutes and seconds picker with blue Cancel and a dark Done button. Larger accessibility sizes use the existing separate duration menus. Done affects the selected stop. Apply to all stops changes only the stops currently in this approach. Review stops takes those edits back to the planner. Preserve the camera when the selected pin already fits and restore it after a temporary shift. On the live map Stop leads and the wider button pauses or resumes. Appearance → Stop & Pause buttons controls only that pair. Keep Solid as the default.

**N3mo Studio · 30 December 2026 · Review source 2.7.9 (180)**

**After 180 · Connection review.** On `codex/b326-connection-review`, keep the method picker, pairing and Cellular sheets attached to the parent screen. The check-in menu must expose the current interval as its accessible value. Maintain the separate one-session Auto-stop limit. See [Connection](CELLULAR-CONNECT.md) and [native results](CHANGE-LEDGER.md).

**Earlier functional review.** On `codex/functional-core`, keep Connection Doctor and expose cellular immediately below it when LocalDevVPN is selected. Keep cellular out of first-run setup. Show unreadable pairing files as needing repair. Import and paste work offline. Keep on-device pairing on Wi-Fi. Preserve one protected recovery copy through replacements until the matching connection check succeeds, explicit removal or reset. Restore only on request.

**Library → Routes.** During a trip, preview the other path and supplied steps separately, with the current route named and Stop available. Only an explicit save adds an imported path. Closing the preview or returning to the map must leave the current trip alone. On the Studio review branch the approved interaction references cover Travel to start, Jump to start and conditional Join partway. Final movement remains gated. The native screens await visual review and iPhone checks.

**After 180 · Production builds.** Leave `get-task-allow` out of the standard host and extensions. Keep the development tunnel trial separate. Preserve the existing App Group and install identities.

**After 180 · Stop and recovery under review.** Keep the existing Stop confirmation, progress and Retry clear controls. A late acknowledgement should settle the warning without replaying the Stop animation. Only a fresh device fix qualifies for “Simulation cleared.”

**Build 180.** Settings → Minimize UI. A rightward drag should change a switch and keep the page open. Use Back or swipe from the leading edge to leave. The layout and default choices stay the same.

**Build 179.** Map → Joystick. The same held point stays confirmed while you open the travel menu or switch tabs. Touching the pad ends idle confirmation before movement. A one-step command never queues behind an active location write. Keep the existing tray, controls and connection warning.

**Build 178.** Map → Pause during a timed stop freezes the countdown. Skip wait while paused still leaves the route paused. Confirm the same point until Resume or a different action takes ownership. If a queued trip can no longer start on time, keep movement stopped. The same safeguards apply to Start next route and automatic starts. No new controls.

**Build 177.** Keep the map, Mode & speed, the widget editor and compact layout. In Connection, explain a disabled reset or pairing removal only while a clear needs confirmation. Keep pairing repair available. Use Retry clear on the map. In the route reconnect card, use the primary text color for the footnote above Reconnect so the user can see that travel stays paused. The session timeline distinguishes an unnecessary clear from a successful or failed one.

**Trip planning.** A delay starts when the countdown is scheduled. Keep one location caption attached to the route marker across waits and departures. Editing a queued trip keeps its original plan. A manual driving target controls playback until restored. Save the route with its planned first-leg speed. During a foreground stop or at the final destination without a queued trip, keep confirming only the same point while the map is busy. Never spend suspended time or a long stall on the countdown. Keep pauses attached to their stops, and show the same directions limit before Swap or Refresh. Nearby saved pins across the date line use the same map width cutoff.

**Library and backups.** In Review import, spell out the time limit and warn about undated entries before applying a history limit. An unreadable list is different from an empty one. Preserve its stored data, explain the problem where the list is used and allow unaffected selections. Keep failed restores in Recently Deleted. Disclose history deletion before importing a setting that disables it. Never silently overwrite a good export when a selected source is unavailable.

**Build 174.** Keep the compact controls, palette, mode and speed layout and existing wait controls. In Settings → Connection Doctor, the one-second delay is still Checking. Retrying begins when the second check starts. Only then can a cancelled check report that it retried. In Import & export and Recently Deleted, keep valid stored area names unchanged. New and renamed areas still use the editor limit.

**Launch.** While reading an interrupted trip, keep the existing launch background until the map has the right position. Opening another app, locking content or receiving a file during launch must still work. Never flash a default map or start travel because a read completed.

**Route Follow.** At normal power, move the map sooner near an edge during a close drive. Center on the last accepted point. Keep the pan animated when there is room. When another interval of motion could take the car offscreen, catch up immediately. If the camera just moved, recheck the confirmed point once when the 300 ms minimum interval ends. Keep the current zoom and selected orientation. Manual panning still wins, and the longer energy-saving camera intervals stay in force. Keep the car and map together on urgent confirmed moves. While the map catches up, use the newest visible confirmed point. Keep at most one pending point between the displayed and latest locations. Project them on the same camera and never rewind a settled marker. On an immediate recenter the camera and car share the same confirmed center. Keep the moving Follow caption under the same car, including when the camera catches up. An older map callback must not pull the car offscreen. Never pin the car to an arbitrary screen edge. Do not replay an already settled pan to the same position and heading. At a sharp bend, account for the full step even while the previous camera animation finishes. Draw the moving car above an overlapping favorite. Keep both coordinates and the favorite’s action.

**Review import.** Keep each count in the disclosure label. Expanding Routes, Pins or Named areas must leave room for each item below the header. A screen reader should report the individual selection state.

**Search and connection status.** Keep the usual Connection row and subtitle for Settings searches for Signing, Extensions and App Group. Use the existing expired or setup-changed message when the displayed verification is no longer valid. Show the restaurant explanation only with the accepted restaurant results.

**Estimates and local data.** The Stretch speed suggestion is optional. Explain that matching limits on both sides can still differ from the limit in the gap. Name retained copies of speed maps in What you keep for both data wipes. Keep the existing confirmation steps.

> Start here in a new chat. Preserve Elsepin’s existing SwiftUI components, native type and compact spacing. Make the next useful action obvious. Carry out the current request only. Keep suggestions marked Held separate from requested work.

## 1 · Start here

Keep review work proportionate. Group failures by cause. Prioritize movement, Stop, saved data and reachable controls. Keep the existing Settings structure and choices. Show the visible difference before expanding the scope of a UI change. Recheck only affected actions and record any remaining uncertainty.

[Project status](CURRENT-WORK.md) · [Review source](https://github.com/N3moStudio/Elsepin/tree/review/drive-traffic-and-route-ui) · [Phone checklist](PHONE-137.md) · [Recorded checks](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/CHANGE-LEDGER.md)

This guide follows the **review build**. For a question about the installed version, check the build first. A new decision can be held for later even if its sketch is pictured here.

1. Check the working tree, target branch, `AGENTS.md`, `docs/CURRENT-WORK.md` and the matching views. This reference uses [N3moStudio/Elsepin](https://github.com/N3moStudio/Elsepin), review branch `review/drive-traffic-and-route-ui`. Use the review branch for changes since build 137. The app on main still has an earlier layout. A fresh checkout of main can differ. Verify before describing anything as shipped.
2. For appearance, use the current native screen as the starting point. For the chosen Settings order, open [Settings A](design/Settings-order-A.png) and [Session safety A](design/Session-safety-A.png). These are sketches assembled from real screen elements. Their composition is the decision. Their image dimensions, sample values and browser fonts are illustrative.
3. The latest explicit owner decision governs design intent. Source and observed behavior establish what the app does today. Keep the distinction visible. If they differ, name the difference. A test can describe behavior the owner now wants changed. Historical notes in `docs/UI-POLISH.md` span many builds.
4. Before drawing anything new, identify the entry point, state, task, primary action and safe exit. Reuse the closest implementation. For an unresolved visual choice, compare the original with meaningful alternatives in that same context. Avoid reopening a settled choice.
5. Work on a genuine usability, reliability or performance problem. Keep explanations short. When delivering changes, give the exact path to each screen, the expected result, what was tested and any device-only uncertainty. Avoid a list of speculative extras.

### iPhone 17 Pro Max review

- Keep Ultra Compact on the larger screen. Use the extra space to keep more of the map visible. Preserve full tap targets and native page gestures. Avoid an extra control for a choice that follows from the route.
- Use short, familiar labels that describe what the next tap will do. In the live speed sheet, use **Driving speed**. A temporary edit covers all driving legs. In Route details show the active targets. Keep the planned leg values for editing and saving. In Save trip, explain that a manual driving speed applies only to this trip. A name error or length hint takes precedence.
- **Simple map** keeps the unstarted preview visible above a held point. Protect its title from the marker underneath. Keep Stop available until the point is cleared and preserve Start route as an explicit action.
- **Save pin** stays 230 points high at regular text. Keep Save, Cancel and Add to Favorites at least 44 points on screen after sheet scaling. Use muted text for expanded addresses and solid-panel shortcuts. Use the stronger text color for shortcuts over glass. Back Close joystick when it floats directly over map markers.
- **Map options** announces the selected map style. Keep the choices and display order. A newly started joystick shows its marker in place of the coincident teleport pin until they separate. Keep saved markers, new pin previews and adjusted pins available. A route marker draws in front when a saved pin crosses it at wide zoom. Keep both centered on their coordinates. On the glass tray use the stronger text color for the next stop and path information.
- **Saved movement** uses the legs of a trip in Favorites, Recent routes, reminders and history. Show Mixed for different travel modes. A change of speed alone does not make the route mixed. Preserve the original path and base mode.
- **Edit path and Edit drawing** keep disabled actions visibly dimmed at their full size. Use the same S, numbered stops and F on the editor map and the timeline. Only intermediate stops count toward stop numbers. Scale the overview and map focus to keep the endpoints of a short drawing distinguishable.
- **Route preview** uses Show start, Show stop and Show finish for the map-only action. Use the same compact type for Overview and Preview. Measure the icon and text together. Keep both visible and the control one row tall at standard text size. Keep Preview beside the map focus action in the header, clear of the pins. On a narrow draft move the pair below the heading before either caption splits. Stack the actions only if they cannot fit together. After Show route, fit both endpoints between the map tools and the prepared card. Respect manual pans and the user’s return to detail. Start route remains an explicit departure. In Appearance, Show on map groups Saved pins and Named areas. Hide a redundant pin under the last-known marker without hiding a selected preview.
- **Save route** suggests the first free numbered name when the generated title already exists. Preserve explicit names and existing trips, including legacy names. A name supplied in a GPX file is explicit even when a saved route has that name. A generated placeholder such as Track 1 still gets a free suffix. Keep the 40-character limit for new names.
- **Plan a route → Stops**. Tap the stop name to change the location. Keep the wait on its own clock row. In Wait at stop for a draft with several stops, keep the stop name and duration together when space permits. Place Apply to all below the presets in the same group. Done changes this stop alone. Cancel discards the edit. If directions fail, center the pin picker on the stop being corrected. Retain the stop’s identity, wait and incoming leg. Preserve Restore previous route after another unsuccessful attempt.
- **Find a stop** keeps the address, distance from the route, position along the trip and any detour estimate in the same supporting color as the search guidance.
- **Find a stop → Saved places** includes nearby saved pins even if unstarred. Keep the current corridor and library order. A second planned route retains its own arrival preference. Repeat and return remain explicit previews. Changing the arrival choice invalidates the previous preview request and its message. If a loop ends at its start, Repeat stays there until Start route and needs no connector.
- **Settings → Software updates** uses a single title and one message for a failed check. Keep automatic checks at most once per rolling 24 hours. Manual checks respect server limits and preserve a valid cached release if offline.
- **Settings → Report a problem** uses Elsepin’s name in previews and shared text. Use the theme’s contrasting foreground for Share this report. Include personal notes only when requested. Leave compatibility identifiers and backup formats intact.
- **Plan a route → Change path** retains the eight-stop limit on new directions. Above it, suggest removing stops or keeping the route. Moving a stop cannot bypass that limit.
- **Settings → Privacy & history** can be found with App Lock. Explain that permanent deletion includes all saved pins in Recently Deleted. Use a native alert with visible Cancel for permanent deletion, stopping recent history and replacing or discarding recovery copies. Cancel must preserve the library. When retention leaves no recent places to restore, explain why and keep export available. Label an action that discards multiple copies as Discard all.
- Keep walking visibly labeled when bike directions are unavailable. Verify live cycling separately. Check real workflows with disposable data, record each attempt and inspect all available frames including failures.

| Label in this guide | Meaning |
| --- | --- |
| **Built** | Present in the reviewed code. Device behavior may still need confirmation. |
| **Chosen** | The owner selected this direction. Check whether the exact build contains it. |
| **Held** | Feedback for a future request. Preserve it without starting a redesign. |
| **Open** | A suggested implementation or unresolved cause. Never report it as approved or fixed. |

**Fast reference.** Porcelain · Prism Jumpgate · Liquid Glass · Ultra compact · rounded system type · grouped Settings · full-row targets · one main action · accessible Stop · three tabs in the order Map, Library, Settings.

### Decisions that supersede earlier versions

| Earlier direction or recurring mistake | Keep going forward |
| --- | --- |
| Bloom and Solid called defaults in the old polish log | Porcelain, Prism Jumpgate, Liquid Glass and Ultra compact on clean installs. Keep existing overrides. |
| Category-only Settings or a row for every safety tool | **Settings order A** reuses the existing full-height rows and moves detail inside Session safety. |
| A separate card for every control, muted actions that look disabled, text-only tap targets | One surface per group, aligned separators, a distinct action and feedback across its whole hit area. |
| Mandatory motion preview, a graph as the first screen, or an extra sheet before the slider | Map with optional playback, Speed details on demand, target directly inside Mode & speed. |
| Two ambiguous speed tabs labeled Road limits and Manual | A visible target with Follow mapped limits when data exists. Keep a separate action for restoring the usual target. |
| Repeating Setup or Connection help alongside diagnostics | One Connection Doctor. Keep a specific fix next to the failure. Avoid an automatic detour off the map. |
| Guessing which visual “A” or “B” means | Store the design name, screen, state and file. B was the welcome page push. A here is the Settings order and its Session safety detail. |

## 2 · The native look

The map is the main content. A short panel answers “Where am I going?” and “What can I do now?” Settings uses generous, consistent rows. Compact means trimming redundant labels and gaps while keeping controls easy to hit. Use one group for related controls and dividers between them. Let iOS own navigation, menus, switches, alerts and edge-swipe Back.

### Palette, shape and material

Use `ElsepinTheme` and `ElsepinPalette.color(_:style:)`. These values identify Porcelain in light mode and help check a capture. Keep the live theme roles in code.

| Role | Reference | Where it belongs |
| --- | --- | --- |
| Canvas | `#F6F5F2` | Warm near-white background behind content |
| Surface | `#FFFFFF` | Grouped rows and editor surfaces |
| Text / muted | `#202221` / `#60635D` | Primary content and supporting text, alongside native semantic styles |
| Accent / on accent | `#323B3F` / `#FFFFFF` | Graphite action and high-contrast label |
| Secondary | `#526777` | Directory symbols |
| Success / warning / danger | `#237447` / `#8D5100` / `#B52243` | Light status colors, paired with words or symbols |
| Dark status variants | `#83D7A2` / `#F5C36B` / `#FF9AAD` | Corresponding dark roles |

- **Themes.** Porcelain, Bloom, Blueprint and Sand use light mode. Afterhours, Ion, Ember and Titanium use dark. Glacier follows iOS. Theme, icon, map material, map mode and widget palette remain independent. Changing presentation preserves the live map, camera, active touch, session, draft and navigation stack.
- **Continuous corners.** Base radii are 13 pt for Porcelain and Sand, 28 for Afterhours and 20 for the other themes. Native groups, capsules and map panels have their own shapes. A custom button radius is honored only for Bloom. Avoid forcing one radius across the app.
- **Glass.** Use `.elsepinGlass` on floating map controls. On iOS 26+, map labels and controls get the existing 22% light or 25% dark wash behind native glass. Older systems use the material fallback. Solid uses regular material with theme-specific treatment. Reduce Transparency or Increased Contrast uses an opaque surface and a 1 pt outline. Respect each control’s Low Power policy. Keep text-heavy Settings surfaces opaque.
- **Icons.** Prism Jumpgate is the default icon. There are 13 icon and finish combinations, independent of the nine themes. Keep existing artwork and SF Symbols. A blurry warm map behind glass can tint a panel. Compare with Solid and the same map region before changing the palette.

Source files are `Shared/ElsepinAppearance.swift`, `Shared/ElsepinBrandViews.swift`, `Shared/AppearancePolicy.swift`, `Shared/MapSurfacePolicy.swift` and `Elsepin/Support/Theme.swift`.

### Type and alignment

| Element | Use |
| --- | --- |
| App type | `AppearancePresentation` applies `.fontDesign(.rounded)` and scales semantic Dynamic Type. Inherit it through sheets and full-screen covers. |
| Navigation | Native large title at a root. Inline title and native Back for pushed screens. Preserve edge swipe. Use Cancel and Save or Done for independent editors. |
| Group heading | `.headline.weight(.semibold)`, primary color, sentence case, `.textCase(nil)` in the directory. |
| Main row and value | Body primary, secondary value in subheadline. Allow values underneath at accessibility sizes. Use `.monospacedDigit()` for changing numeric speed values. |
| Appearance heading | `.elsepinTitle(.title2)`, normally bold. `.elsepinSupportingText()` defaults to subheadline and muted ink. Preserve Bloom’s own tracking and spacing rules. |
| Action | `.subheadline.weight(.semibold)` for standard action surfaces. Let native toolbar controls keep their native hierarchy. |

**Sizing.** Ultra compact, Extra compact, Compact, Small, Standard, Large, Largest. Ultra compact starts five Dynamic Type steps below the system value, clamped at xSmall. Standard is one step below. Accessibility categories pass through unchanged. `Reset to Standard` selects Standard. A fresh install starts at Ultra compact.

Use `interfaceScale`, `compactMetric` and `extraTextSpacing` from `Elsepin/Support/AppearancePresentation.swift`. Apply type scaling once. Check the inherited `systemDynamicTypeSize` before adjusting an editor. Dynamic Type and Elsepin’s size picker are separate. Adapt by wrapping or stacking, preserve the minimum target and avoid a second blanket font reduction.

### Groups, icons and dividers

| Surface | Existing SwiftUI recipe |
| --- | --- |
| Settings and planner lists | `.elsepinSettingsScreen()` plus `.elsepinSettingsRows()`. Inset grouped, 56 pt default minimum row, 0 row gap, Porcelain section gap 28 pt or 24 otherwise, plus `extraTextSpacing`. Separator tint uses primary at 10%. |
| Other inset lists | `.elsepinScreen()` gives 52 pt minimum, 8 pt row spacing, 20 pt section spacing plus the scale adjustment. A custom ScrollView needs explicit spacing. |
| Library | `PlacesView` uses 0 row gap, sections 16 pt plus scale adjustment. Keep the accessible category menu when the strip cannot fit. |
| Settings directory | `SettingsRowLabel` and `.settingsIconSeparator()`. Center a 20 × 20 symbol in a 28 × 28 column, then 14 pt to the label. Battery is 23 × 20. Use medium weight and theme secondary ink. Start the divider at the label, 42 pt from the content edge. Text-only rows use their normal leading edge. |
| Appearance card | One hit area. Two theme swatches behind a 54 pt icon, 15 pt horizontal gap, 20 pt padding. Title above “Theme · Icon” with 5 pt plus scale spacing. Trailing disclosure. Omit the sample at accessibility sizes. |
| Map & movement | Two shortcuts, Minimize UI then Route defaults, 16 pt interior padding and a vertical divider. Stack from xxxLarge. Below them place Panel shortcuts, then Low Power Mode. |

On the 402 pt reference phone, the observed icon center is x = 46 pt and text dividers start at x = 32 or x = 74 pt. Use alignment guides to derive those positions on other phones. The 56 pt value is a minimum. Let native insets determine the finished height. Keep unboxed directory icons separate from the 38 pt icon tiles used elsewhere.

## 3 · Choose the right control

Ask what a tap does. Use the existing style in `Elsepin/Support/ElsepinDesign.swift` or the specific native view that already solves it.

| Intent | Treatment | Examples |
| --- | --- | --- |
| Advance the main task | `ElsepinActionStyle()`, accent fill with on-accent label | Show route, Start route, Pause, Resume |
| Navigate | Native `NavigationLink`, full label, trailing disclosure, native Back | Settings drill-downs such as Trip recovery |
| Select a value | Native menu or picker with current value visible. Use a switch for a binary change. | Teleport undo, Follow mapped limits |
| Run a secondary command | `.secondary` uses primary ink on 7% primary fill. `.elsepinRowAction()` is the compact full-width command where a visible button helps. | Repair, Retry, an explicit editing action |
| Act from a plain row | `ElsepinActionStyle(kind: .row)`, rectangular hit area, leading alignment, no permanent fill | Appearance card and selectable rows |
| Stop or remove | `.destructive` uses danger text on a 9% danger fill. Use the existing destructive role and confirmation for irreversible deletion. | Stop, Delete route |
| Show status | Plain text or labeled status, no false disclosure. Put one useful recovery action nearby. | Last accepted update, Notifications allowed |
| Restore a preset | Follow `UsualSpeedsSettingsView`, 44 pt minimum outlined capsule, arrow icon, accent stroke at 45%, native confirmation | Restore starting presets |

**Stop spoofing confirmation.** See the iOS 26.5 simulator captures on [Wi-Fi](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/design/Stop-WiFi.png) and [cellular](https://github.com/N3moStudio/Elsepin/blob/review/drive-traffic-and-route-ui/docs/design/Stop-cellular.png). Keep the red Stop control on the map and in Connection Doctor. Tapping it opens one centered frosted panel with a left-aligned **Stop spoofing?** heading and a short explanation. Keep the restart explanation in primary text over the map. Use two equal 48 pt capsules, neutral **Stop spoofing** on the left and white **Cancel** on system blue on the right. Stack the actions for larger text and use a solid surface for Reduce Transparency or increased contrast. Cancel leaves the session running. Keep the prompt open if that same trip loses connection. Dismiss it if a new command replaces the trip, the session ends or the app leaves the foreground. Ask the phone to clear the location only on explicit confirmation.

**After Stop spoofing.** In private build 145, the map and Connection Doctor send Stop immediately. After the phone accepts a clear, play the original daisy film with its own scrolling code and music. Preserve the original rendering and timing. A recreation, including the simulator fixture, is excluded from the app. Only include a clean master cleared for distribution in a public build. Play locally and respect Silent Mode. Keep the first complete viewing free of controls. Show **Skip** on subsequent plays in that workspace. Pause while inactive. Failed clears, retries, automatic stops, arrival and Cancel never start the film. If iOS reports that simulation persists, return to the clear warning immediately. The animation is not proof of a fresh GPS fix.

**Geometry and feedback.** Standard action surfaces have a 48 pt minimum height and 13 pt horizontal padding. Compact and row minimums are 44 pt. Give standalone icons at least 44 × 44 pt. Make the whole intended label, including trailing whitespace, tappable. In a nested place sheet, use 48 pt actions and a 48 pt close target so the displayed targets still clear 44 pt. Keep the compact row height by taking the extra space from the outer padding. Keep adjacent menus, toggles, help, favorite and delete buttons as separate targets. A gray fill on an ordinary link can read as disabled. Reserve disabled styling for a genuine prerequisite.

Rows dim to 62% while pressed. Standard buttons use 78% pressed opacity and 0.975 scale. Disabled opacity is 40%. Apply it to Save on both the pin and named area editors when the draft is invalid. Standard press motion is 0.16 s. Immediate map feedback applies on touch-down and settles with a 0.24 s damped release. Reduce Motion suppresses scaling and animation. Do not delay the action to finish a visual effect. Preserve `SafetyActionStyle` for 46 pt safety capsules and `PlannerMapControlStyle` for 44 pt map tools.

**Two examples using current components** (names of actions and state are illustrative).

```swift
Button { selectedShortcut = .sessionSafety } label: {
    HStack {
        SettingsRowLabel("Session safety", systemImage: SettingsDestination.sessionSafety.symbol)
        Spacer()
        Image(systemName: "chevron.right")
            .font(.footnote.bold()).foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
    .contentShape(Rectangle())
}
.buttonStyle(ElsepinActionStyle(kind: .row))
.settingsIconSeparator()

Button(action: showRoute) {
    Label("Show route", systemImage: "map")
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
}
.buttonStyle(ElsepinActionStyle())
.disabled(!canShowRoute)
```

Keep the actual wrapper’s accessibility identifiers, activity state, guides and navigation bindings. For a menu item use a native menu button. Keep related controls together. Avoid extra rounded boxes around every slider, repeated descriptions and invisible hit areas on informational text.

### Motion and language

- **Welcome artwork pending selection.** Keep the logo, Continue and legal links in place. The owner wants a closer match to the question screens. Ten alternatives are available for private review. The current dark route image remains in the test build until a replacement is chosen. Preserve both questions, comparison and safety content. Stop comparison scrolling above Continue. Keep the last plan and pricing note reachable together.
- **App icon.** At the top of the map show only the selected foreground artwork. Keep the full square preview in Appearance. Reconcile with the icon iOS reports on return to the app. A delayed callback must never leave progress spinning indefinitely.
- **Stop film.** The review branch requests playback audio just for the film, including when the silent switch is on. Check the actual sound and audio recovery on a phone.

- **Leaving Welcome in build 167.** Keep the opening artwork off screen once safety is accepted. Finish and Set up later lead directly from setup to the map. Keep the short transition into safety independent of map power settings and respect Reduce Motion. [Six setup checks passed on iPhone 17 Pro Max](https://github.com/N3moStudio/Elsepin/actions/runs/52177114296), including a cancelled partial swipe and both exits. Check Low Power Mode and Reduce Motion on a phone.
- **Welcome → questions.** Use the same supporting text color for the map descriptions, question hints, legal text and inactive pairing prompt as on the safety screen. Keep page push B. For taps, keep the 0.34 s question transition and the shorter 0.18 s transitions elsewhere. For an edge drag, reveal the previous page as the finger moves. Sliding back toward the edge reduces the reveal. On release, complete a deliberate swipe or settle back from the release position. Cancellation and Back preserve all answers. Keep the navigation and footer steady between questions. Only the current page accepts input and VoiceOver focus. Reduce Motion skips the animation.
- **Built.** The quick tour counts nine screens across six topics. Search, place and travel use one each. Appearance, Connection and Session safety each have a find and a detail screen. Keep Skip tour, real destinations and correct numbering. Bookmark opens the editor and Save confirms. Explain Last location update in the context of a running session. Keep Next inside the card during transitions. A reordered Settings screen must update tour anchors.
- **Copy.** Start with the outcome or immediate action. Prefer “Choose a start”, “Retry directions”, “Turn off traffic” and “Retry clear”. Show the consequence where the user decides. Long diagnostic explanations belong in Connection Doctor. Show specific uncertainty and one useful action. Keep a real safety warning even when shortening it.
- **Loading.** Show progress while work is active. Preserve existing content across a Control Center interruption. Avoid decorative loops, arbitrary delays, blank gray placeholders and a second modal just to change speed. Preserve existing progress exceptions in `docs/NATIVE-PROGRESS.md`.

## 4 · Defaults to preserve

**Built.** These are starting values for the reviewed version. Defaults, saved user choices, restored backups, test fixtures and live measurements are different things. Do not reset an installation to make a screenshot match. Keep migrations and existing compatibility keys.

| Area | Starting state and exceptions |
| --- | --- |
| Appearance | Porcelain, Prism Jumpgate standard finish, Liquid Glass, Ultra compact. Sand is optional. A saved material preference wins. Legacy material `theme` decodes as Solid. |
| First run | Goal, priority and map choice. No map preselection. Save the chosen mode on safety acceptance. Missing or unknown stored mode falls back to Advanced. Simple retains Advanced presets. |
| Map | Standard flat map. Coordinates, Minimize UI and VPN shortcut off. Minimal preset selected. Saved pins and areas on. Pin visibility uses a one-mile map width, independent of distance from the phone. Automatic markers. Pin diameter 34 pt, range 22–64 pt. |
| Panel | Joystick only. Up to three unique actions from Joystick, Speed and Pause / Continue. Empty falls back to Joystick. Turn jump lead is 4 seconds, range 2–8. |
| Power | Low Power Mode follows iPhone. A manual on or off sticks until **Follow iPhone again**. Preserve location accuracy, safety checks and Stop. Reduce optional map work. |
| Route | Fresh draft starts Walk at 3 mph. Arrival is Stay here. A newly added planner waypoint starts at 60 seconds. Zero means pass through, upper bound 24 hours. Saved trips and individual legs can override this. |
| Movement | Smooth route movement off after the one-time migration. Subsequent choices persist. Use walking paths off. Simulated traffic off for a new drive. Light, Normal or Heavy are optional for an all-driving trip. |
| Safety | Auto-stop off, optionally 1–5 hours. Check in every hour, optionally 30 minutes or 1–5 hours. Pauses and holds count toward the deadline. A check-in never extends it. |
| Undo | Teleport undo 5 seconds, alternatives 10, 15 or 30. It needs a prior accepted teleport in the same session. Route jump undo is separate and lasts 10 seconds. |
| Recovery | Remember interrupted trips on. One local checkpoint. An eligible recovery may check readiness once. Resume remains deliberate. Turning recovery off discards its saved checkpoint. |
| Connection | LocalDevVPN remains the default. WireGuard and Clash Mi are explicit choices. Alerts on. Connection check preference 10 seconds, range 3–15. The separate operation deadline is 12 seconds. |
| Live Activities | On in app preferences. Lock Screen and Dynamic Island progress on, Island timer on. Hide-location toggles off. Both Find My and Life360 status switches off. Remote service checks are separate and initially off. OS permissions are independent. |
| Privacy | App lock and hide in app switcher off. Save recents on, Keep until I delete. Options are 24 hours, 7 days and 30 days. Protect existing data during changes. Icon, app lock and switcher privacy are device-scoped. |
| Widgets | Match app and List for built-ins. A new named layout starts blank with Single and inherits the current widget theme, initially Match app. Lock Screen saved names hidden, route action Review. Widget-only palettes are Lagoon, Dusk and Apricot. |
| Reminders | One-time Remind at, suggested about 15 minutes ahead. Arrive by allows 0–120 minutes of preparation, initially 5. Repeating weekdays refer to the arrival day. Reminders open review and require a separate start. |

### Route defaults

On the review branch after build 145, **Settings → Map & movement → Route defaults** separates **Default path type** (Last used, Walking, Cycling, Driving) from **Default movement speed** (Match path or one of the five modes). Leave Last used and Match path as the defaults. Keep the usual speed ranges. Show the resulting path and pace together. A saved trip keeps its own settings. In Leg movement, always show the current Route path, including actual walking fallbacks. When a choice applies, place Keep path first and select it by default. Only an explicit New directions request replaces that path. With no existing path, request directions. Omit an extra restore-previous-path action.

**Arrival reminders.** Use Trip time on a route with no stops. Distinguish the arrival target from the next alert when reading the switch aloud.

#### Usual speeds

**Settings → Route defaults.** Where space permits, put the mode and value beside the 48 pt slider in a 60 pt row. Match the native slider to its neighboring 48 pt controls inside Mode & speed so the inset sheet keeps at least 44 pt after scaling. Give the native slider the full touch height inside the existing row. Size the value for the largest speed so dragging never shifts the track. Keep the stacked arrangement at narrow widths or larger text. For Restore starting presets, use a native alert so Restore presets and Cancel are both visible. Restore resets path and movement presets. Cancel keeps the existing choices and all five speeds.

**During the trip.** In Add stop ahead, keep the distance, slider and current progress together. Keep map attribution readable. Show a generated name such as Stop 1 only once. Preserve 44 pt targets after sheet scaling. A stop that is still counting down offers Continue now. While paused, Skip wait ends only the countdown. Resume starts movement. When the destination is held, Drive edits should remain available for a subsequent preview or jump without departing or changing the stored trip.

While dragging, the thumb follows the finger. Apply each change and the release, then show the final accepted speed when the sheet reopens. A horizontal swipe past the end of the thumb’s travel selects the exact limit. Track the distance from the original grab point so the user can reverse direction without lifting. After release, ignore any delayed animation values until the user starts another adjustment. Keep the native appearance, track taps and accessibility controls. **Use usual speed** restores the chosen mode’s usual target. On a planned driving leg, keep the path, other legs and saved gap choices intact.

**Live Drive edits.** A continuous drag must allow confirmed progress while moving and hold position while paused. Changing the slider or tapping + or − during a drive sets one target for all driving legs of that trip. This temporarily overrides street limits, custom stretches and leg targets. Crossing a stop, reopening the sheet or selecting the same number as a planned target leaves the override in place. Preserve other travel modes. A deliberate switch away from Drive ends the override. Smoothing and simulated traffic can still change the recent reading.

**Passing a stop.** When only the target speed changes and the wait is zero, keep moving in the same mode. With smoothing on, brake before a lower target and accelerate into a higher one. Respect timed waits, simulated stops, mode changes and the destination. A late manual reset can require braking beyond the boundary.

**Restore in place.** Use **Restore street speeds** if the planned speed changes between two stops on any driving leg, including a custom stretch. If the planned speed stays constant within each driving leg, use **Restore leg speeds**. A change exactly at a stop belongs to the next leg. Recheck the label after adding a stop during a trip, even when the saved travel sections stay the same. With mapped data, reuse the **Follow mapped limits** row. Without maps, show the restore button only while the override is active. One tap brings back the original targets, limits and custom stretches. Keep **Use usual speed** separate. While following a plan, **Use usual speed for this leg** changes the current driving leg and leaves mapped caps intact. During a manual override, **Use usual speed** updates the single target for all driving legs. Add no permanent control to Settings.

**[Native checks](../qa/NATIVE-RESULTS.md).** Six focused speed and steering tests passed first try in build 148. Three onboarding checks passed on the iPhone 17 simulator, including partial and committed drags. Check the new Drive labels and Route details separately. Verify sustained movement and physical gestures on a signed phone.

| Travel mode | Starting mph | Allowed mph | Slider step in selected units |
| --- | ---: | ---: | ---: |
| Walk | 3.0 | 1–6 | 0.1 |
| Run | 6.0 | 1–15 | 0.1 |
| Cycle | 12.0 | 1–35 | 1 |
| E-bike | 15.0 | 1–35 | 1 |
| Drive | 25.0 | 1–90 | 1 |

Start in mph, offer km/h. The quick minus and plus buttons change by one display unit. `UsualSpeedRules.initialMPH` supplies these presets. The internal `EBikeSpeed.defaultMPH` fallback is 20. A fresh usual speed is 15. A 3 mph E-bike setting on a trip can be an individual override. Use `SpeedUnit` at the UI boundary, retain saved mph precision and calculate playback in SI. Keep the 90 mph ceiling. The prior 120 mph idea was deferred.

**Where to recheck.** Start at `Elsepin/Support/SessionPreferences.swift` and `Elsepin/Engine/SpoofSession.swift`. In `Shared/` see `AppearancePolicy.swift`, `MapInterfacePreferences.swift`, `SavedPinVisibility.swift`, `TripRecovery.swift`, `RouteLifecycle.swift`, `RoutePlanning.swift`, `SpeedUnit.swift`, `TripFeatures.swift`, `SessionLifetime.swift`, `SessionPresentation.swift`, `PrivacyRules.swift`, `SavedWidget.swift`, `WidgetLibrary.swift` and `RouteReminder.swift`. For OS-facing behavior check the consuming view and the extension too.

## 5 · Settings A and Session safety

**Implemented on the 136 review branch.** The correct A is **Settings order · Short list**, file `Settings-order-A.png`. Other early sketches called A showed different structures. Keep build 135’s native typography, Appearance artwork, full row heights, search, colors, proportions and dividers. Shorten the directory by grouping related destinations. Do not shrink the labels or replace rows with a dashboard.

| Order | What the user sees |
| --- | --- |
| 1 | **Settings** title and **Find a setting**. Keep the original large **Appearance** card first, with the selected theme and icon. |
| 2 | **Safety & connection** contains **Session safety** first and **Connection** immediately below with a live status subtitle. Updates must leave these easy to reach. |
| 3 | **Map & movement** retains the two shortcuts, Panel shortcuts and Low Power Mode. |
| 4 | **Widgets & notifications** contains Home Screen widgets, Live Activities and Notifications. |
| 5 | **Data & privacy** contains Privacy & history and Import & export. Retain access to reset and deletion. |
| 6 | **Help, updates & about** contains Replay tutorial, Report a problem, Diagnostics, Software updates and About Elsepin. |

**Settings → Session safety.** Show a single duration menu for the next or current session. The limit starts with a session, counts pauses and ends with that session. Do not re-arm it from a backup. Keep check-ins separate. Stop stays on Map, Connection and the active check-in. Retain Trip recovery and Teleport undo here until their new destinations are agreed.

**Build 166 · Settings → Import & export.** Offer a local Replace action only for a matching backup in the Elsepin folder. Always name the file, explain the destination and allow Save a Copy and Cancel. Keep the export row and existing Settings layout.

**Build 164 · Settings → Import & export.** Keep the native Files picker and the same review step. Read a copy, preserve the original and leave import disabled when the backup matches. In Appearance → Location marker, only the marker screen needs live movement updates. Preserve both marker choices and the existing Settings layout.

**Saved routes.** On an edit conflict show “Saved routes changed. Your edit hasn’t been saved.” and the existing load retry. If a write may already have succeeded, say only “Saved routes changed.” Preserve the draft, including any unsaved path edits, while retrying. Save again only after the user chooses to.

**Interrupted routes.** If you save the route before Resume, keep that Library entry selected after Resume or relaunch. A bookmark never starts a trip or refreshes a saved position. If the Library finishes loading while the Save dialog is open, keep the existing trip. Save & Favorite can turn a favorite on, never off.

**Short reports.** Keep disconnect details inside the existing event list. Use fixed descriptions. A late check alone cannot identify the cause of a disconnect. State whether the update is pending or its deadline passed. The app may have processed a timely reply late.

**Recent route deletion.** Keep the visit visible until the file is saved. If a deletion fails, show one warning in Recent routes and let the same swipe retry. Never delete the saved route. Keep Clear recent pins & routes available after an incomplete opt-out.

**Wording after build 149.** Save recent pins & routes is on when the app keeps history. Keep recents shows the retention period. Require confirmation before turning off saving and clearing history. Keep saved places and trips. **Import & export → Settings & library** is the combined backup. **Include My widgets** stays optional. Use the on-accent foreground in the export confirmation. Under **Diagnostics → Log tools**, **Mark this moment** adds a local timestamp when recording is enabled. Only describe the saved timestamp after the write succeeds. Do not present a marker as a failure. Keep interactive Help headings distinct from disabled actions.

**Other entry points.** Find My and Life360 are inside Connection. Privacy & history contains Trip history and reset. Open Dev Mode from Diagnostics. Keep the separate experimental menu retired. The active Dev Mode exit stays reachable. Road maps belong to a specific driving preview.

## 6 · Screen behavior worth keeping

### Map and route planner

- **Plan a route → Stops.** In a ready draft, use 8 pt gaps between places and their next movement rows and before Add stop. Keep the outer margins, 56 pt minimum row, 44 pt actions and 48 pt arrival menu. Keep the current spacing on a trip, in Next route and while loading or showing errors.
- **Manual driving speed.** The draft, reorder sheet and VoiceOver show the manual target on driving legs. The leg editor still edits the original plan. When the current path keeps its manual target, label the value Planned speed and explain how to return to it. Walking and other travel modes keep their own targets.

- **After review package 143.** When changing a place on a stored path or replacing saved directions, show **Keep current path** and the recalculation action together in a native alert. A popover can hide the cancel button. Keeping the path discards the new place and preserves both endpoints. No movement starts.

- **Plan a route → Start → Drop a pin on map.** After package 143 the picker centers on the existing route start when available, with no pin selected until a tap. A fresh pin works without a previous drop, a pairing or device location. Keep taps local to the picker. Only **Use this pin** changes the draft. **Cancel** leaves the previous start alone. Offer **Use current pin** only when a preview pin exists.
- **Use device location.** Offer a usable recent fix immediately. After five seconds without one, show **Try again**. Keep **Drop a pin on map** available during the wait. A permission dialog or a return from Settings must not restart the timer. Preserve the distinction between a saved pre-session reading and the simulated position.

- **Map → Where to? → result.** Focus the selected pin and show the available actions. Teleport here, Route here and saving have different effects. Changing a location requires a deliberate action. Keep Simple’s one search field and short place card. Keep Advanced’s map tools. Map camera and navigation state survive theme changes.
- **Route here** or **Library → Routes → +** opens planning. Keep the map preview, Stops, **Import from Maps** above Summary, available route choices, Summary, arrival controls and a single Options disclosure as applicable. A second destination search over the map was removed. Tap an endpoint to change it. A planning action must not create a recent pin. Unsaved recent routes use endpoints, saved names remain intact.
- **Above the preview map.** Start with the overview. The button names the next view, cycling through Start → each stop → Finish → Overview. This is camera focus. Keep the standard canvas behind disabled **Show route** so scrolling labels cannot show through it. **Show route** prepares the route. **Start route** starts it. Keep these meanings distinct.
- **Between two places.** Show leg mode and speed together with a clear edit action. After directions fail, preserve the endpoints and allow changing mode or retrying. An unavailable walk should never trap the user in Walk. Keep a stored or drawn path when the user chooses to retain it. Confirm before replacing geometry.
- **Stops → Reorder.** Place the control beside the Stops heading for eligible plans with two to eight intermediate stops. Keep its full 44 pt height tappable. Drag from the right, review and Apply. Preserve the incoming leg and wait for the associated destination. Keep related lines together. The compact-versus-timeline redesign was dropped.
- **Preview → Speed details.** Show the map and optional playback first. Keep the speed graph secondary. Preview estimates timing, braking and waits locally, and sends no location. Never require a rehearsal to start. Keep real reports distinct from modeled speeds.
- **Import from Maps → Review stops.** Show the destination, a clear start choice when missing and mode. Use recognizable place names when available. Keep single-place imports easy and individual leg choices available for multi-stop plans. Build route opens the planner. Links can transfer stops without transferring the original directions, ETA, traffic, limits or exact geometry. GPX is a separate path source.
- **After arrival → Next route.** Give None a visible selection control. Start next route offers Manually, On arrival and After a delay. Only After a delay shows a timer. Keep the default manual. One tap on Start next route can wait for a location update to finish. Recheck the current route, point and connection before departure. Stop, Cancel or leaving the app revokes the pending tap. Title the second planner **Plan next route**. Show the next destination and departure timing before Start route. Mention the next destination only once during travel. At arrival, name Stop as shown on the map and keep recovery text readable over street labels. Preserve the separate Stop spoofing confirmation. Keep the arrival menu separate from the destination button.
- **Options.** The approved version is one indented list without subgroup headings. Keep the disclosure and expanded controls in one group with full-width separators. Order movement, path editing and file actions. Give Smooth route movement an independent info button with a single OK action. Smoothing affects braking and acceleration. Show Road speed limits under Add stop when any leg uses Drive movement. Keeping a Drive path with only E-bike movement does not enable speed maps. Indent the contents one step while extending each divider across the entire card. Move places on map edits the current plan. Start a new drawing with the pencil on the main map. Keep it out of an existing plan. Hide planning-only actions during a trip.
- **Route map.** Center a pin on the tap and keep one floating Use this pin action. Dragging a place should track the finger and create one undo step. Leave the route unchanged when canceled.
- **Search.** Keep Search area contextual to route searches or an active filter. It must not compete with normal idle search. After a successful text search, show results without repeating the same search button. Tapping the field brings that action back. Keep it available after an error, for empty results and for broadening a suggestion.

### Moving, speed and road limits

- **Map → Saved pins.** Keep the default pin legible over a matching route line. Use the existing tint for the circle and a contrasting center. Preserve the size and touch target. Leave custom symbols and emoji alone.

- **Leaving Map during joystick use.** Release steering before switching to Settings or Library. While the app is in the foreground, refresh only the last confirmed position. Return control to the pad after any accepted refresh finishes. Never replay old input. Stop and lost permission still take precedence.
- **Map → Joystick.** The steering badge and its caption travel together. Keep the caption six points below the badge. Use one attached caption across held and joystick states so “Held location” and “Simulated location” cannot overlap. Keep native titles for routes and last-known locations. Keep the expanded tray compact too. At normal phone widths with the default shortcut, put mode and speed above Stop, Joystick and collapse. The full 92 pt steering pad sits beside both rows. When collapsed, the 82 pt pad sits beside the single row so the whole control area shrinks. Keep controls at least 44 pt high. Fall back to the stacked controls when text or extra actions need room. Keep Minimize UI separate. A direction button requests one 250 ms step. Stop, a new touch or a new direction cancels an unsent step. Never replay it after reconnecting.
- **Map → route preview.** In the minimized tray put Close on the left and a shorter Start route on the right. Return from an overview to the current simulated position.
- **Route preview.** In both layouts the name and distance share one target at least 44 pt high. Hide the map caption for a long name but keep the finish flag and the full accessible title. The paused map keeps Stop legible against place names.
- **Your route.** Keep scrolling names clear of the playback buttons. During travel put End route on the left and a wider Pause route on the right. Ask before ending the trip to edit a leg. Cancel keeps travel going. Keep the active itinerary free of speed controls.
- **Map → active route.** Preserve the transparent bottom tray above the tabs, short destination, honest state, distance and time, overflow menu, Pause/Resume and Stop. The active journey uses 16 pt horizontal and 14 pt vertical insets, 10 pt content spacing, theme radius + 6 (Porcelain 19, Bloom override 27) and a subtle shadow. Let optional detail scroll when necessary. Keep essential controls and recovery reachable.
- **••• → Mode & speed.** This is the only entry for live route speed changes. Keep the build 171 sheet layout and the Ultra Compact route card. Keep the destination, status and recent speed passive, with no chevrons. Keep Start route in the preview before departure. Use one compact group with a stable height for the route context. Leave room for the reset action without shifting a held slider. Allow expansion and scrolling. Within the sheet, show the mode menu at top left, Done on the right and the speed slider directly below. Indent the explanation under Follow mapped limits. Keep the switch stable while the map updates. A single tap on the label or switch should change the setting. Make Use usual speed a full-width button. Show it only when the saved value differs from the displayed speed. Hide the group when no other detail remains. Keep smoothing, simulated traffic and the recent reading available as applicable without a More options disclosure. Recent speed measures simulated movement over recent accepted updates. It can fall below a road limit when slowing down. Keep this readout passive and the slider thumb stable during a drag. Explain when changing the mode would replace subsequent leg choices.
- **Follow mapped limits.** In the planner and during travel read the switch state from the current route. One tap restores the planned target and live road-limit label. Keep custom stretches intact.
- **Planner with mapped limits on.** Label the slider **Speed for this leg** or **Speed for all driving legs** according to its actual scope. When planned speeds differ, hide the shared planner slider and direct the user to individual legs. A 50 mph example is never a universal default. A lower mapped limit caps it. An unmapped stretch uses its custom speed if chosen, otherwise that leg’s driving speed. Turning the switch off temporarily uses one speed for all driving legs. Turning it back on restores the plan. This is the only per-route switch. Leave downloaded maps and custom choices intact. Keep file removal separate under Manage speed maps.
- **Plan a route → Stops → Road speed limits → Stretches without limits.** Show a recognizable turn or stop and how long that stretch is. For example, use **Before the U-turn** and **0.30 mi long**. Use a secondary line in the editor for where it starts. When there is no verified landmark, lead with the starting distance. Omit the black-and-gray map. Split gaps at verified maneuver positions, driving-leg boundaries and stops, including when a map has no matches. Avoid inventing roads from bends. Choose Speed here, then Done. Use leg speed clears that portion. Downloaded data takes priority where it matches and preserves the remaining choices. Custom speeds never count toward coverage.
- **Simulated traffic.** Label it simulated. The optional pace variation and waits are local to a drive. Preview and recovery reuse its pattern. Keep Turn off traffic obvious, preserving planned waits. A mixed-mode plan keeps its leg choices. There is no live signal phase or live road-speed feed.

### Connection recovery · Stay on the map

- **Build 165.** End route and hold location keeps the confirmed point active when a paused trip ends. Resume must never happen implicitly. Keep the usual connection deadline and give Stop priority during the transition.

- **After build 145.** Show LocalDevVPN, WireGuard, then Clash Mi. Each provider has its own instructions. Elsepin VPN status describes the built-in provider only. Direct Wi-Fi states when the phone gets no reply. Show WireGuard as optional when another provider is selected. Distinguish tunnel detection, connection verification and pairing. A handoff is never evidence of a connected tunnel. LocalDevVPN’s upstream GitHub build needs compatible signing. WireGuard uses the iOS document handoff. Clash Mi opens separately after profile export. Use the filename in the Save action even after export. Save once, then offer Open in WireGuard or Open Clash Mi.
- **Review 142 and later.** Offer Clash Mi as an optional local file export. No external subscription or automatic switch. LocalDevVPN and Clash Mi share the default destination. iOS can show a route without telling us which app owns it. Keep provider and pairing separate. Preserve the LocalDevVPN advanced address. Dismissing an export never changes providers.
- **WireGuard.** A selected VPN, an interface, a local peer, the saved pairing and a reachable service are distinct. On failure, give a specific next step for the profile, route, helper or missing reply. Only an explicit pairing rejection calls for re-pairing. Allow at most one retry for a transient route failure, within the original check deadline. Never retry a location command as part of a setup check.
- **Connection review after build 180.** Settings and Map expose Connection, pairing and method setup. Use the Device IP shown by LocalDevVPN. Only a verified ordinary selection changes the regular method. Show [Shortcut and Airplane Mode](CELLULAR-CONNECT.md) as experimental under LocalDevVPN. Restore service before a separate location confirmation. Keep Stop available and independent from temporary reminders. Keep Stop on a one-time pin. Do not offer the ordinary Reconnect action that resends a held point. A confirmed pin does not refresh. Validate radio transitions and the first send on a phone.
- **Wi-Fi.** With an existing pairing, a matching external VPN may attempt the authenticated connection on cellular. Initial pairing and Direct Wi-Fi still need Wi-Fi. No automatic travel, no provider fallback and no new check during a session or pending clear.
- **Pairing code.** Use the Island for progress. The pairing code gets the notification banner. Never send a competing “Generating” alert. Refer to the prompt that asks for a pairing code, since order can vary. When a fresh attempt starts, tell the user to dismiss the system alert, choose **Pair with Elsepin** again and use the new code.
- **Pair on this iPhone.** When pairing is missing or rejected in Connection Doctor, show its action directly after connection status, before Extensions & signing. Keep the whole button above the tabs when tapped. Use a navigation push from Connection, Connection details or Connection Doctor. The screen owns presentation, independent of conditional rows. Keep **Stop pairing** available through the handoff to iPhone Settings. Do not dismiss pairing on a transient disappearance or change of probe status. After a disconnect before a code, at most one fresh attempt may start after cleanup. Never accept an old callback, overwrite a newer import or start travel from a pairing success.

**Review 137.** Show the interrupted trip’s destination and remaining distance on the map while reconnecting. Keep the last confirmed state in view. Show a short interruption message and the relevant actions in the map panel. Keep Reconnect and Stop easy to reach. After an unconfirmed clear, prioritize Retry clear. Put the technical explanation in Connection Doctor. A restored route waits for an explicit Resume. Avoid a second full-page explanation of the same problem.

### Library, widgets and reminders

- **Blocked reminders.** Check the actual scheduling result even when iOS reports permission. For a rejected new reminder, offer notification settings and **Save with alerts off**. Both actions need at least 44 pt of tappable height inside their labels. If iOS stops responding before registration, retain the draft and offer the same explicit choices. Saving with alerts off keeps only a disabled time. It remains available locally while notification status is pending. Never imply that a notification was scheduled or force an existing alert off after an unsuccessful edit.

- **Library** orders Favorites, Pins, Routes, Areas. Keep separate controls for selection, favoriting and the overflow menu. Distinguish unloaded, empty, filtered and failed states. Keep Recently Deleted and confirmations for data loss. Show permanent deletion in the destructive tint. In Recently Deleted, the selected state uses Deselect and the full accessibility label Deselect All. With nothing selected, dim both unavailable actions without moving them. While a route is active, explain the restriction before the list, leave names readable and keep Options available. Opening, creating or importing a replacement stays disabled.
- **Saved route → ••• → Manage reminders → +.** Allow more than one time, a familiar weekday checklist, Remind at and Arrive by. Keep reminder notifications separate from active travel. Editing one reminder leaves the others intact.
- **Settings → Home Screen widgets.** Keep the current editor, including the visible tile list, layout choices and theme preview. Built-in previews describe standard shortcuts. **My widgets → New widget** creates a separately named layout. Keep visual color tiles and a real preview. A widget theme can differ from the app. Multiple Home Screen copies can select different layouts through Edit Widget. Two copies using the same layout share edits. Use ••• → Duplicate in My widgets for independent edits.
- **Home Screen → small Location shortcut → Edit Widget.** Name only starts off. When enabled, center the saved name on its existing theme, with no illustration, symbol, chevron or caption. Keep VoiceOver guidance, privacy redaction and the same preview tap. Keep the setup prompt if the location is missing. Medium keeps both route actions. Keep this option out of the Elsepin editor. Both the app and extension read the same location intent. A chosen destination takes priority over gallery samples, even while editing.
- **Named widgets.** Mix one to four distinct saved pins and routes. Use full width for one, columns or rows for two, a prominent top/bottom/left/right position for three, and a grid for four. The editor and extension share `WidgetArrangement.frames` with a 7 pt default gap. Preserve slot identity, safe repair for missing items and a 30-character name limit. A built-in medium List shows two, Grid up to four, large up to four. Widget actions open review in Elsepin before movement. Allow 44 pt for Start pin and Review route on medium widgets and 48 pt on large. Use the app’s muted text color for instructions. Dim the editor’s Save action until the draft has a valid name and all tiles are available.
- **Settings → Connection → Connection Doctor.** Keep one explanation and one relevant recovery action. A detected tunnel, saved pairing, responding service, phone-accepted location and confirmed clear are distinct. An accepted update cannot verify another app’s display. Preserve the last confirmed state on failure. Keep Stop and Retry clear reachable on the map. Discarding progress does not clear the location.
- **Connection Doctor → Extensions & signing.** Installed, allowed by a profile and actually accessible are different checks. Widgets and Maps sharing use a dedicated shared App Group. An extension without a profile may try one matching name from the containing app. Keep “Can’t inspect” for its own missing profile. Only the system can grant access. An unrelated checker cannot verify Elsepin. A URL, manual identifier, pairing or VPN cannot grant that permission. Avoid blocking ordinary planning if widget storage is unavailable.

- **After package 143.** Tapping a Lock Screen or Dynamic Island Live Activity opens its containing app through iOS. An active session opens Connection details. A pairing or expired card keeps the current screen. No signer URL, private install link or movement command is needed. Keep existing saved-widget deep links separate.
- **Widget signing.** Use the installed extension, profile permissions and real shared-folder access to suggest one next step. The same signing site can issue different profiles. Do not ask users for signing links or automatically trust unrelated App Groups.

## 7 · Phone feedback and remaining checks

These changes are in review builds 136 and 137. Check the ledger for individual test results. Keep unresolved device behavior out of release claims.

### Library and area drawing

- **Library → Favorites, Pins, Routes or Areas.** The category strip is the first list row. It scrolls with the title and rows during a pull-down. Preserve the full 48 pt Add hit area, contrast and the Favorites menu. Check short, long and empty lists.
- **Library → Routes → Import GPX → Use this path.** Open the selected path for review. Keep the saved geometry. Wait for Files to close before showing the review. Cancel must leave the existing route intact. Save route and Show route are separate actions. Opening a GPX or a saved route never starts movement. Keep No routes only for a genuinely empty list.
- **Settings → Privacy & history → Trip history.** The history shortcut moved here. **Saved route → ••• → Manage reminders → All reminders** keeps the aggregate list available. Preserve the saved data and scheduled notifications.
- **Library → Areas → + → Name an area.** Tap to add and hold an existing vertex to drag. Preserve two-finger pan and zoom, search, validation and the same edit on the expanded map. One completed drag is one undo. The corner menu preserves precise editing. Keep redundant counters, the separate Edit corners sheet and location disclaimer out of the drawing path.
- **Pin and corner magnifier.** Use the shared `PinMagnifier` on both maps. Keep the 132 pt lens with a shadow, a centered 18 pt vector crosshair and four black 2 pt round-ended strokes. The central 4 pt opening shows the drop point. No white backing, center ring or outer white rim. The overlay never intercepts a touch.

### Active route and cycling

- **Map → active trip.** The destination, distance and ETA are passive. Use **••• → Route details** to reach the itinerary. Keep the speed adjustment, Pause/Resume and Stop available. Opening details allows movement to continue. **Add stop ahead** puts a pause on the existing path. Tap the wait for an upcoming stop to change it or choose **No wait**. Keep the current pause state and protect completed stops, an ongoing wait and any position already being sent. An off-path itinerary edit still requires **Hold location and edit**. Confirming ends movement and holds the last location sent. Check the selected origin before restarting.
- **Path and speed on a leg.** Keep the mode and configured pace together. If they imply a different path, add a quiet caption under that leg, aligned with the text. For example, an E-bike leg on a walking path keeps its E-bike pace and says **Walking path**. Skip the caption for matching modes. Include the path in the movement button’s VoiceOver value. Base the footer on every leg. Preserve bike access warnings even if the first leg is a drive. Count the actual directions when naming the whole route. Two walking legs, even at different speeds, do not make a cycling path.
- **Cycle or E-bike.** Ask for cycling unless walking paths were selected explicitly. Show **Use cycling directions** when the walking preference would skip bike requests. Keep the preference under **Options → Always use walking paths for bikes**. Prefer a continuous ride, then a mixed bike/walk route. Require evidence of cycling. A network error must not select a walking path. Use each leg’s actual path to estimate nearby detours. When no usable cycling route is available, show the path type and selected pace separately. Keep the access warning in the preview and Route details. A walking route may include steps or restrictions. For simple bike plans with no bike directions, offer **Import bike GPX**. Review before replacing the draft, preserve the chosen pace and never send the route to another provider automatically. Availability on any specific Apple Maps route remains a device check.

**Open.** For off-path edits, a possible design is to draft the remaining stops, validate on Apply from the latest confirmed point, preserve completed stops, waits, leg choices and paused state, and handle pending writes. On failure or cancellation keep the original trip. Never rewind to the old origin silently. Do not advertise this as a current feature.

### Road data, connection and installation

- **Plan a route → Stops → Road speed limits.** Suggest states from a bundled coarse index of recorded road cells. Show the names and total download size first. Ask for the missing files only after a tap. Reuse downloaded maps on fresh driving drafts. Preserve explicit Off for the current draft. **Manage speed maps** contains manual import, sources and confirmed removal of saved maps. Keep OpenStreetMap attribution visible. Keep the original Files selection separate.
- **Speeds along route** lists driving sections in order. Give both the road limit and the planned speed when they differ. Exclude other movement types. Use plain distance for coverage on the Road limits screen. A gap of at most 250 m with identical mapped values on both sides may show an optional estimate. Do not suggest across a stop or verified direction change. Use estimate sets the selected stretch only after a tap and save. Read [the 50-state gap check](ROAD-GAP-CHECK.md).
- **Limits.** Checks run locally for routes up to 10,000 km with work and zone limits. Use the [data branch](https://github.com/N3moStudio/Elsepin/tree/data/us-road-limits-20260810) for the separate 50-state ODbL files. A state download reveals the requested region to GitHub. Route coordinates stay on the phone for matching. MapKit directions and place searches still use Apple’s services.
- **After build 150.** In signing checks, show a disclosure arrow for Built-in VPN in the checklist and use External VPNs once as the destination title. A Direct Wi-Fi pairing rejection points to Settings → Connection → Manage pairing. Preserve the provider while showing recovery advice.
- **Provider compatibility.** Preserve Direct Wi-Fi for existing users with that provider selected and keep a way to change providers. Leave integrated VPN checks in separate signing builds. Preserve recovery and clearing. Do not reintroduce live traffic or signal research, a paid service or a computer dependency.
- **Held.** Improve automatic widget group selection only when signing already grants a dedicated compatible group. Preserve user data and working extensions. If access fails, explain the specific problem, offer a signing check and let users continue without widgets. Do not use a generic shared group. Real access after signing, the Control Center return delay and provider-specific recovery remain device checks.

### Quick checks without pairing

Use a disposable public place and a draft. These actions are available in the reviewed flow. Never start a session as part of a layout review.

1. **Search → result → Route here.** Confirm the selected pin. Inspect both endpoints, the leg’s target, preview camera and Retry directions if a request fails. Directions may need internet access.
2. **Settings → Appearance.** Compare Ultra compact and Standard on a disposable profile. Check the same sheet, then restore the original choice. Keep theme and icon independent. **Settings → Map & movement → Route defaults → Restore starting presets → Cancel** should leave the original settings intact.
3. **Library → Areas → +.** Check text and the map size. Try three corners on a sample area, Undo, Redo and discard the unsaved draft. Hold and drag a corner on both map sizes. Pull down in each Library category to check the title.
4. **Settings → Home Screen widgets → My widgets** and **a saved route → ••• → Manage reminders**. Inspect available layouts and weekday selection. A real widget reading a saved layout needs working shared storage. Receiving a reminder needs notification permission.

## 8 · Website and README

The iOS app, web pages and repository artwork have separate jobs. Keep the public identity **Elsepin** by **N3mo Studio**. The site reference is [elsepin.onrender.com](https://elsepin.onrender.com/). Verify the actual deployment source before any future web task. A sparse app checkout may omit the website.

The archived site’s landing and document CSS overrides use near-black `#070707`, off-white `#FAF9F8`, muted `#B9B6B8`, a white line at 16% and pink `#ECA8CC`. The old CSS variable for that pink is named `--mint`. Inspect the final cascade. Sora display headings use 500 weight, tight tracking and short lines. Manrope carries the body. The desktop hero pairs brief copy and a clear primary link with real phone captures. Below 760 px, let the product and actions read in sequence. Keep screenshots unobstructed, the archive easy to navigate and keyboard focus visible. Preserve a usable fallback without effects.

For the README, use the matching assets under `screenshots/readme/`, phone and wide compositions, a concise description, working links and required credits. Check the rendered narrow and wide views. Avoid oversized text over the product or clipping. Do not import web fonts or web colors into SwiftUI. Keep new-code license terms, earlier MIT rights, artwork, website terms and third-party notices distinct. A test build or its images never authorize a release or site update.

## 9 · Before handing it back

Use the [bounded screen review](SCREEN-REVIEW.md) for changed screens.

| Check | What to confirm |
| --- | --- |
| Scope | Identify the exact screen, trigger and previous behavior. Read source and the closest capture. Keep accepted choices. Record any genuinely new decision, uncertainty and rationale. |
| Visual | Compare the same device, iOS, app size, theme, map region, language, content and state. Use standard iPhone text for routine reviews. Verify Porcelain and a dark theme, Liquid Glass and Solid, narrow width, long names, keyboard, scrolling, top/bottom safe areas, transitions and interruptions. |
| Touch and accessibility | Tap the label, icon and empty trailing space. Verify separate adjacent actions, enabled/pressed/disabled states, native Back, clear VoiceOver names and values, accessibility menu fallbacks, contrast, Reduce Transparency and Reduce Motion. Follow project guidance for dedicated enlarged-text runs. |
| Behavior | Check clean preferences, an existing installation and restored choices. Try zero, one and many items, loading, success, cancellation, denial, retry, offline and delayed replies. Preserve stop, session evidence and data. |
| Performance | Preserve map identity. Avoid duplicate live maps, unnecessary redraws, repeated network checks and writing entire routes on every slider change. Measure before claiming battery or speed improvements. |
| Evidence | For changed code use the relevant portable tests, native simulator flow and side-by-side captures. Distinguish simulator, physical phone, sketch and source-only conclusions. Real pairing, signed App Group sharing, live routing, touch feel and power need suitable device evidence. |
| Deliver | Provide the build, exact path, starting condition, expected result, what changed and what remains unverified. Use synthetic public examples. Exclude private addresses, codes, logs, signing material, passwords and certificates from review bundles. |

**Project map.** Start at `Elsepin/Features/`. Look in `Map/RootView.swift` for the shell and tray, `Map/MapHomeView.swift` for the map, `Map/SketchMapView.swift` and `Map/MapPinAdjustment.swift` for gestures. Settings and Library share `Settings/SettingsView.swift`. Other owners include `Settings/SessionSafetyView.swift`, `Settings/NamedAreasView.swift`, `Settings/MyWidgetsView.swift`, `Settings/HomeWidgetsSettingsView.swift` and `Settings/ConnectionDoctorView.swift`. For planning see `Routes/RoutePlannerSheet.swift`, `Routes/TravelControls.swift`, `Routes/MapsRouteImportView.swift`, `Routes/TripViews.swift`, `Routes/RouteReminderView.swift` and `Routes/PathEditorSheet.swift`. For motion and path selection inspect `Elsepin/Engine/` and `Shared/RouteDirectionsPolicy.swift`. Reuse `Elsepin/Support/ElsepinDesign.swift` before inventing a new control.

**Evidence and scope.** See `docs/PHONE-137.md`, `docs/CHANGE-LEDGER.md`, `docs/BUILDING.md`, `docs/DEV-MODE.md`, `docs/BACKUPS.md` and `docs/ENERGY-REVIEW.md`. Build 135’s eight focused simulator checks passed across two recorded runs. Those checks predate the held changes. Preserve bundle IDs, signing and privacy boundaries, backup compatibility and original authorship. Keep test builds private and public releases separate. This guide grants no permission to publish, push, change signing or delete anything.

**Keep it current.** When a decision changes, replace the superseded advice, date the update and record the source build. Keep each pending issue here until its status changes. Name the affected screen, existing behavior, intended behavior and verification step. Move a held item to Built only after checking the implementation. Keep a short trace of what changed in `docs/CURRENT-WORK.md` and detailed test evidence in `docs/CHANGE-LEDGER.md`. Keep the repository self-contained for new chats. A portable copy is optional.

| Date | Decision | Status |
| --- | --- | --- |
| 18 Dec 2026 | Build 135 baseline. Retain native type, five-second teleport undo and independent widget colors. | Built |
| 19 Dec 2026 | Settings A short list with the Session safety grouping. Preserve build 135 row styling. | Review 136 |
| 19 Dec 2026 | Stay on the map during recovery. Preserve the destination, distance, short actions and technical detail in Connection Doctor. | Review 137 |
| 19 Dec 2026 | Library scrolling, clearer Add, fewer Routes links, area corner gestures, cycling feedback and deliberate editing. | Review 136. Check actual cycling availability on device. |
| 19 Dec 2026 | State downloads, local reuse, adjacent limits as context, direct GPX import and an open black crosshair. | Review 136 |
| 19 Dec 2026 | Edit upcoming stops on the current path, prioritize rides and simplify connection setup. | Review 137 |
