# Import and export — official 2.5.7

**Review build 166.** For the standard filename in On My iPhone → Elsepin, Replace requires the same backup category, an unchanged regular file, an explicit confirmation and a current personal workspace. Elsepin checks the saved bytes after the coordinated atomic write. Save a Copy proposes the next available numbered filename in Files. Damaged or different backup types and demo exports use a new name when the standard name is occupied. For other destinations, use a fresh name and verify the file before discarding the earlier version. Backup formats and import choices are unchanged.

**Review build 164.** In Settings → Import & export → Choose backup file, Files now supplies a copy for review. This avoids failures when iOS shows the export but cannot reopen it in place. Elsepin still checks for a regular file, limits the read to 32 MiB and validates the JSON and backup format locally. Cancel keeps the previous preview. A matching backup should show **No changes selected** with import disabled. The backup format and settings remain unchanged. See [current results](CURRENT-WORK.md) for simulator coverage. Cloud providers still need a phone check.

**On-device recovery after build 152.** Recent locations stay on this iPhone and outside exported app backups. Recovery applies your history limits. If the copy has no eligible locations, your current recents stay in place. You can still export the original recovery data. When multiple copies are present, Discard all removes the copies for that category after confirmation. Cancel keeps them. A successful restore of eligible recents also keeps the original recovery data available for export.

**Current review branch, after build 149.** Choose **Settings & library** for the combined backup. **Include My widgets** is still optional. In **Privacy & history**, **Save recent pins & routes** is on when history is saved. The backup fields, defaults and files are unchanged. Earlier instructions below use the labels from their own builds.

## Build 130 · Private test of My widgets

**Include My widgets** is optional for Everything and Saved pins, routes &
areas. Settings-only backups omit layouts. Older files without layouts still
open. The review starts with no widgets checked. The file can contain the
names, colors, tile ordering and link identifiers of the layouts you export.
Treat it as private. Layouts do not include pairing credentials, trip
summaries, the transient Undo point or Home Screen placement.

An existing layout with the same ID keeps local edits. A new layout that
shares a name gets a suffix. A tile links to a matching saved or selected
item from the file. Otherwise it stays vacant in the original position until
the user chooses a replacement. The app validates storage capacity before
writing the selected layouts. See [the phone walkthrough](PHONE-130.md)
for exact export, import and repair steps.

## Build 96 import and review follow-up

Choose backup file opens Files. Select a JSON backup from Downloads, On My iPhone,
or an available file provider. Elsepin checks the file size and backup format
on the device and opens Review import. Paste backup text uses the native iOS
paste control. Either input opens the same review in
Settings. The confirmation points to Import selected changes, and the solid tab
bar reserves room for the last rows of the review and other Settings screens.
Check these interactions on an iPhone with local and cloud file providers.

## Build 88 native file-picker repair (phone acceptance pending)

File import uses the system SwiftUI file importer with file-item selection, so a
provider's type classification does not unnecessarily disable a JSON/text backup.
The file must still pass the existing regular-file, size, JSON and backup-schema
checks before review. Scoped access stays alive through coordinated background
reading. Canceling does not apply settings or erase an existing valid preview.
**Paste backup text** and the manual JSON help link remain available. See
`NATIVE-VALIDATION.md` for the separate compilation, simulator and phone evidence.
The production app/extension compile and backup rules pass. Native export and
file selection/review/cancel have partial simulator evidence; the complete
apply/reopen/paste UI check remains blocked by simulator Files failures. This
repair is included in the delivered build 88 IPA, and phone acceptance is pending.

## Build 75 review (privately built; phone import check pending)

Overview now groups only selected additions and current-to-applied setting values;
it does not compare with app defaults. Speed descriptions use the units that will
actually remain after selective import. Legacy `glassPanel` is compared against
the current effective `material`; unchanged legacy values are not false changes.
The backup wire format, old files, IDs, unchecked-settings default and duplicate
handling are unchanged. A current route's smoothing is saved with that route;
settings exports continue to contain the future-route smoothing default.
The expanded BackupImportReviewTests passed within 501 Swift tests, alongside
native app/extension compilation. Phone import/layout acceptance is still separate.

## Build 73 retired tray shortcut compatibility

Keep the serialized `settings` and `batterySaver` shortcut enum cases so old
settings files still decode. Validation accepts their former unique, at-most-three
shape, then normalizes away the retired buttons; duplicate/malformed lists still
fail. Re-exports use the current choices. Main Settings remains available.
Route leg edits use existing travelSections/stop/speed fields, with interval and
Codable tests; no format version bump or identifier migration. Planned Recents
stay local and obey history opt-out/retention; they are not exported as library data.

## Build 69 pin/favorite compatibility (unreleased)

All named pins are exported and reviewed, including unstarred pins. Favorites
are a flag on the saved item, not a second copy. Missing `favorite` on a legacy
saved-place record means favorited; missing it on a saved route means unstarred.
The optional flag round-trips in the existing v1/v2-compatible library shape.
Older app versions can still read these backups but may show every pin as a
favorite because they do not understand the new flag. Existing local identities
still win during import. Recent pins/routes remain local history and are not
backup contents. Widgets continue to offer all saved pins.

The historical instructions and examples below retain their original names.

## Map visibility choices (build 70)

After build 81, optional `display.mapPinVisibilityMiles` stores the saved-pin
visibility limit as the ground span across the map, in miles (0.5-20; default 5).
It is reviewed/imported independently from pin size and visibility toggles. Missing
legacy fields and unchecked selections preserve the current value. Reject invalid
or nonfinite values before import. It belongs to the active personal/demo workspace;
settings reset removes its key and reloads the default. The backup version is unchanged.

Build 71 adds optional `display.mapPinSize` (22–64 points). Old backups leave the
current size alone; new backups can review/import the size independently. The
default is 34 points and reset restores it. No file format or identity changes.

Settings exports include optional `display.showSavedPinsOnMap` and
`display.showNamedAreasOnMap` flags. Review lists Pins on map and Areas on map
independently. Missing flags in old backups preserve the phone's current choices;
older versions ignore the added fields. These are display-only choices and never
remove library data or stop area naming. Both default to on and settings reset
restores them. File format/version and legacy fields are unchanged.

Open **Settings → Import & export**. Choose a backup file, or copy its complete
JSON text and use **Paste backup text**. The small [json.site](https://json.site)
link opens an editor where you can open the file and copy its JSON. Shift never
sends the backup to that site automatically. Copy the contents, not a file link.

## Review before importing

One importer accepts settings-only, routes/areas-only and combined backups.
**Settings & Library Import Overview** reports differences from the phone's
current data: new routes, new saved places, new areas and changed settings. These
are all available changes before checkbox selections, not total file contents.
Already saved identities keep their current versions and do not count as additions.

Expand each group to check individual items. Changed settings appear before
**Already the same** values, with Current and Import values beside each change.
Settings start unchecked; new library items start selected. The bottom summary
shows only checked changes. Tap **Import selected changes**, then confirm.
Canceling makes no writes. Reimporting does not duplicate existing items.

File/Paste analysis and review can run while spoofing. Library-only imports can
also be applied while active. **Changed settings require stopping spoofing**:
movement, interval and activity settings must not change under a live session.
Uncheck Settings if you only want to add library items now.

New area interiors cannot overlap existing or other selected areas. Shared borders
are allowed. Overlap errors identify an area; uncheck the conflicting outline or
edit it separately. Legacy backups remain readable and existing local versions
are kept. Original route geometry, stops, speeds and waits retain their meaning.

## Export choices

The default is **Everything**, followed by **Settings**, then **Saved routes &
areas** (which includes saved places). The formats remain compatible with older
Shift/Locus v1/v2 backups. Settings are the existing portable allowlist of 25
preferences; pairing, helper credentials, app lock, icon choice, recent-location
entries and recovery points remain on the phone.

Both file and text readers validate contents with a 32 MiB limit. The native file-item
picker avoids dependence on JSON extension recognition. Provider files may need
to be downloaded in Files first. Failed/canceled reads preserve a valid preview;
late results cannot replace newer input. Unrelated JSON, GPX, pairing files,
partial JSON and web links are not library backups.

## Test files

- [Everything](Shift-Everything-Test.json): all 25 supported preferences, 2 routes,
  2 saved places and 2 named areas.
- [Settings only](Shift-Settings-Test.json): all 25 preferences, no location data.
- [Routes and areas](Shift-Routes-Areas-Test.json): 2 routes, 2 saved places,
  2 named areas, no settings. Stops include 15/90/30 seconds and 2 hours.
- [Exact values and selection checklist](IMPORT-TEST-CHECKLIST.md).

Export your own settings before testing. If test items/settings already match
this phone, the overview correctly shows fewer changes, possibly zero. The
samples describe made-up Central Park paths, not verified walking itineraries.

## Session safety preferences

Display preferences can include the check-in interval and an optional
Auto-stop limit. Older files that omit the limit leave the device’s current
choice alone. A legacy reminder of 15 minutes imports as 30 minutes. A legacy
Off reminder imports as hourly. Current check-in values range from 30 minutes
to five hours. Auto-stop supports Off or one through five whole hours.
The active session, its deadline and safety acknowledgment stay on the device.

## Device checks

Check local/provider file selection, pasted JSON, cancel/retry, relaunch persistence,
large text and VoiceOver. Test individual selections, reimport after local edits,
active-session library import and the changed-settings stop guard. Test an
invalid input after a valid preview. The build/test evidence does not establish
physical-device behavior for every file provider or signing configuration.

## Earlier combined import test

Use [Shift-Import-Test.json](Shift-Import-Test.json). The preview should
show **2 saved places and 1 saved trip**, with settings available. **Expand Settings and select the values you want before confirming**; they start unchecked. After importing, open
**Library → Shift import test** and find **TEST - Park loop** with waits of
**15 seconds** and **1 minute 30 seconds**. The coordinates describe a made-up
test path in Central Park, not a verified walking itinerary. Importing the same
file again should not create duplicates. Delete the clearly labeled test items
when finished. You can select the file or copy all of its text and use Paste.

### Settings included in the sample

The revised sample includes every preference currently supported by the backup
format. Only the checked settings replace those choices. Export your own settings
first if you want to restore them afterward.

| Setting | Expected value |
| --- | --- |
| Appearance | Dark |
| Liquid Glass Map Controls | Off |
| Map style | Hybrid (satellite imagery with labels) |
| Speed units | km/h |
| Walk / Run / Cycle / E-bike / Drive presets | 5 / 10 / 20 / 25 / 50 km/h |
| Smooth movement | On |
| Prefer walking paths | On |
| Panel shortcuts, in order | Saved, Speed, Pause / Continue |
| Live Activities | On |
| Lock Screen: hide location name | On |
| Lock Screen: route progress | Off |
| Dynamic Island: hide location name | Off |
| Dynamic Island: route progress | On |
| Dynamic Island: command timer | On |
| Find My iPhone status | On |
| Life360 status | On |
| Connection alerts | On |
| Session reminder | 30 minutes |
| Connection check interval | 10 seconds |
| Save recent locations | On (Privacy: Don't save recent locations is Off) |
| History retention | Keep until I delete |

The route itself stays at its saved 3 mph (about 4.8 km/h); the walk preset of
5 km/h is a separate preference. Importing settings does not start a session or
authenticate Find My/Life360. Their visibility switches affect an existing Live
Activity; provider connections still require your own setup.

App icon/palette choices, app lock, pairing/helper credentials, tunnel address,
actual recent-history entries and recovery points are outside this backup format.
A settings import does not transfer them. Reopen Shift and recheck the values to
verify persistence, then reimport the same file to check that routes/places do not
duplicate.

## Pin name and appearance additions after build 78

`address` and `emoji` are optional saved-pin/BackupPlace fields. Old backups decode
with both absent; old readers ignore them. Emoji is one bounded extended grapheme,
retaining native skin-tone/flag/family sequences. New import validation rejects
multiple emoji or arbitrary strings. User-entered pin names still win over lookup.
The existing serialized `mint` color continues to mean theme accent; its visible
label is now Follow theme. All fixed color values and pin identities are unchanged.
Automatic lookup changes labels only, never a coordinate, favorite status or saved
identity. Fresh Library pin editors center the map without selecting that center.
