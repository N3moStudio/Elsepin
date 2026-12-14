# Maps paste / import · separate proposal

**Update, 12 December 2026.** The planner now [imports shared Google Maps directions](DRIVE-ACCURACY.md#google-maps-and-apple-maps). This older proposal concerns separate single-place and Apple Maps search flows. Those remain proposals. The directions importer never treats a map camera as a destination.

## Current behavior to keep

Plain street addresses already paste and search in Map search and Search along
route. `RoutePlaceSearchSheet`, `RouteSearchField`, `RouteStopSearchSheet`,
`PlaceSearchRequest`, `PlaceSearchCompleter` and `PlaceSearchIntent` own that
path. This proposal adds no change to typed-address search.

`MapLocationSearch.swift` serves the pin and area editors. It is a different
editor and stays separate.

## Gap

People copy an Apple Maps or Google Maps share link. Today they must open the
link elsewhere and copy the address by hand. Wanted: one explicit
**Paste / Import** action in the existing search screen.

Out of scope: automatic link detection, background clipboard reads, launch-time
clipboard access, a new map, a new provider, saving or moving automatically.

## Entry and privacy

- One visible action, e.g. `Paste a Maps link`, next to the search field.
  It reads the clipboard only after that tap. `UIPasteControl` is the preferred
  native control; `LibraryBackupInput.swift` → `BackupPasteControl` is the
  existing example.
- No scanning on focus, no paste banner loop, no Clipboard read on launch.
- If paste is denied or empty, show a quiet message. Offer the ordinary
  keyboard paste into the field.
- Never log the raw link, its coordinates, the clipboard or the query. The
  existing diagnostic logger records counts and a coarse outcome only.
- No new dependency; use `URLComponents`, `CLLocation` and the existing search.

## Local parsing

Recognized hosts:

| Host | Forms to parse locally |
| --- | --- |
| `maps.apple.com` | `?ll=lat,lng`, `?q=`, `?address=`, `?daddr=lat,lng` |
| `maps.google.com`, `google.com/maps`, `www.google.com/maps` | `@lat,lng,zoom`, `?q=`, `?ll=`, `?destination=`, `/maps/search/?api=1&query=` |
| `maps.app.goo.gl`, `goo.gl/maps` | short link: resolve over the network first |

Steps:

1. Percent-decode and trim. Accept only `https`/`http` links with a recognized
   host. Everything else is "Not a supported Maps link".
2. Parse pairs with a strict latitude/longitude check (`CLLocationCoordinate2DIsValid`,
   longitude in −180…180). Reject `0,0`-looking placeholders only if the link
   itself marks them as missing; do not guess.
3. Classify the result:
   - **Pin**: an explicit place, address, query, or destination coordinate.
   - **Viewport**: only a center plus zoom/span (`@lat,lng,14z`, `?ll=` without a
     label). A viewport is not a pin.
4. Use the query/place text as the search term when it is present. Use the
   coordinate only when the link identifies one place.
5. A link with several candidates, a search query with no coordinate, or a
   viewport returns a short candidate list for preview.
6. Short links need one network request to resolve the redirect. Show
   "Checking link…", allow Cancel, keep the previous results if the request
   fails or the app goes offline.

### Fallbacks

- **Viewport only**: show the center on the map with the label "Map area", and
  offer `Copy Address` / `Search this area`. Do not call it a saved place.
- **Pin cannot be resolved safely**: show the link's text as a search query and
  a `Copy Address` fallback. Never teleport to a guessed coordinate.
- **Malformed, unsupported, shortened-and-offline**: no pin, no action.
  Explain what failed and keep the typed text.
- **Multiple candidates**: list name, address and distance. The person chooses.

## Preview and distinct actions

The import result enters the existing place preview, not the movement layer:

- Show pin: select and center the coordinate. No command.
- Save pin: the compact Save pin naming card; writes once on Save.
- Add stop: only in along-route context; sends the stop through the existing
  planner/route edit path with the same guards.
- Teleport: a separate explicit action, never bundled with import.

Along-route search keeps route context. Results carry the route ID and command
generation; a late short-link resolution that arrives after the sheet closes or
after the route changes is discarded (`testSearchCancellationRejectsLateResults`
is the pattern). Search paging, map area scope and recents stay unchanged.

## Test cases (synthetic input, no real network where possible)

| Input | Expected |
| --- | --- |
| `https://maps.apple.com/?ll=37.7694,-122.4862&q=Riverside%20Park` | Pin candidate "Riverside Park" + preview |
| `https://www.google.com/maps/@37.7694,-122.4862,15z` | Viewport: center, no place name, Copy Address / Search this area |
| `https://www.google.com/maps/place/Cafe/@37.77,-122.48,17z/data=...` | Pin candidate from the place segment |
| `https://maps.apple.com/?address=1%20Market%20St` | Address query; normal search, no coordinate claim |
| `https://maps.google.com/?q=coffee` | Query candidate list, no automatic pin |
| `https://maps.apple.com/?ll=91,0` | Malformed: no pin, clear message |
| `https://example.com/place/1,2` | Unsupported host |
| `maps.apple.com` (no scheme) | Rejected, or treated as plain text |
| `goo.gl/maps/abc` offline | Resolve failure, retry offered, prior preview kept |
| Denied paste | Quiet explanation, field still usable |
| Empty/whitespace paste | No request, no feedback loop |
| Long place name from link | Search text, preview; name cap applies only on save/rename |
| Same link twice | No duplicate pin or recent entry |

Automation: add synthetic link fixtures to the validation harness, not to
production. Keep `Start cafe`, `Middle cafe` and `Destination cafe` isolated in
`SimulatorSearchAdapter` and keep
`testRouteSearchSeparatesAddStopFromSavePin` green. Production search must not
use fixture names.

## Effort estimate (separate)

| Part | Estimate |
| --- | --- |
| Local parser + host allowlist + unit tests | 1.5–2 days |
| Paste control, denied/empty/offline states | 1 day |
| Short-link resolution, cancel, stale-result guards | 1–1.5 days |
| Candidate/Preview UI + Copy Address fallback | 1–1.5 days |
| Along-route Add stop integration | 0.5–1 day |
| Simulator fixtures, focused UI tests, screenshots | 1–1.5 days |
| Device checks (paste prompt, network loss, VoiceOver) | 0.5 day |
| **Total** | **6.5–9 days** |

Not estimated: provider API changes, Android/desktop, or a new browser extension.

## Trace list

`Elsepin/Features/Routes/RoutePlaceSearchSheet.swift`,
`RouteSearchField.swift`, `RouteStopSearchSheet.swift` (`RouteStopSearchContent`,
`RouteStopSearchModel`), `Elsepin/Support/PlaceSearchRequest.swift`,
`PlaceSearchCompleter.swift`, `Shared/PlaceSearchIntent.swift`,
`Shared/RouteSearchCorridor.swift`, `Elsepin/Features/Map/MapLocationSearch.swift`,
`Elsepin/Support/LibraryBackupInput.swift` (`BackupPasteControl`).
