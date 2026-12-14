# Build 119 map views: four Simple states

Source: `origin/main` at `fdc6b2168ceae20ab2d3d60e4cc196d451178ffe`
(contains build 119 `ec4e6ebe2c95f8ea9daf85db68f077cc9495d24f`).
Initial feature revision `91bc09e`, followed by the integration fixes.

These sketches use the shipped themes, native map, native tabs and the
standard iPhone text size. Simple is a separate setting from Liquid Glass |
Solid. Selection only previews a place; nothing else starts movement.

![Four labeled iPhone states: find a place, choose an action, follow a route, switch views](map-simple-states.svg)

## A · Find a place

```
┌──────────────────────────────┐
│ 9:41                   5G   ▮│
│ ┌──────────────────────────┐ │
│ │ ⌕  Where do you want to…  │ │  one launcher, mapLabel glass
│ └──────────────────────────┘ │
│        ( Tap the map to    ) │  quiet idle hint, not a button
│        ( choose a place.   ) │
│                              │
│          MAP                 │  map keeps most of the screen
│          (roads, water)      │
│                   ╭──╮       │
│                   │ ◎│       │  recenter (map.follow)
│                   ╰──╯       │
│                              │
│  Map       Library  Settings │  native tab bar, unchanged
└──────────────────────────────┘
```

- Search: `map.whereTo` → `RoutePlaceSearchSheet` with `directPreview`.
- Recenter: `map.follow`. No tool rail, no presets, no scale.
- Library and Settings stay in the native tab bar.

## B · Choose an action

```
┌──────────────────────────────┐
│ ┌──────────────────────────┐ │
│ │ ⌕  Where do you want to…  │ │
│ └──────────────────────────┘ │
│                              │
│            ● Riverside Park  │  one marker, camera moves
│                              │
│ ╭──────────────────────────╮ │
│ │ Riverside Park        ✕  │ │  simple.placeCard
│ │ 37.76942, -122.48621     │ │  fixed coordinates
│ │ ┌────────────┐ ┌───────┐ │ │
│ │ │ Teleport   │ │ Route │ │ │  simple.teleport / simple.route
│ │ │ here       │ │ here  │ │ │
│ │ └────────────┘ └───────┘ │ │
│ ╰──────────────────────────╯ │
│  Map       Library  Settings │
└──────────────────────────────┘
```

- Map tap and search both end here. Neither choice runs until tapped.
- `Route here` plans a preview; `Start route` stays a second, explicit tap.
- A missing origin or a failed build opens the full planner with the reason.
- `✕` (`simple.dismiss`) clears only the preview and writes nothing.

## C · Follow a route

```
┌──────────────────────────────┐
│ ┌──────────────────────────┐ │
│ │ ← Turn right on 2nd St   │ │  next turn, existing card
│ │   0.4 mi left in step  › │ │
│ └──────────────────────────┘ │
│                              │
│        ╭──────────╮          │  route line
│        │    MAP   │          │
│        ╰──────────╯          │
│ ╭──────────────────────────╮ │
│ │ Riverside Park           │ │  1 line, tail ellipsis
│ │ Following route          │ │  1.2 mi remaining
│ │ ███████░░░░░  62%        │ │  progress
│ │ ┌──────────┐ ┌─────────┐ │ │
│ │ │ Pause    │ │ Stop    │ │ │  session.pause / session.stop
│ │ └──────────┘ └─────────┘ │ │
│ ╰──────────────────────────╯ │
│  Map       Library  Settings │
└──────────────────────────────┘
```

- Reuses `compactJourneyPanel`: same commands, progress and connection text.
- Pause, Resume and Stop are available without opening another tray.
- Tap the destination to open route details. Search along route stays in the directions card.
- Holding a location (no journey) shows `simple.holdingCard` with Stop.

## D · Switch views

```
Settings → Appearance
┌──────────────────────────────┐
│ Map surfaces                 │
│ ┌─────────────┬────────────┐ │
│ │Liquid Glass │   Solid    │ │  existing appearance.material
│ └─────────────┴────────────┘ │
│ Map view                     │
│ ┌─────────────┬────────────┐ │
│ │   Simple    │ Advanced   │ │  new appearance.mapView
│ └─────────────┴────────────┘ │
│ Simple keeps one search field│
│ and a short place card.      │
└──────────────────────────────┘
```

| State | Simple | Advanced |
| --- | --- | --- |
| Idle | Search, recenter, hint | Existing layout and presets |
| Place selected | `simple.placeCard` | Existing preview tray |
| Route preview | Destination, Start, Discard and Stop while holding | `preparedHeader` + controls |
| Route active | Progress, remaining distance and actions | Expandable details and route menu |
| Tool rail | Hidden | `mapInterface` decides |

- `mode` is stored inside the existing `locus.mapInterface` value. No new key.
- Missing, corrupt or unknown values open Advanced.
- Switching mode does not read or write `isMinimized` or any preset. The map,
  session, route, camera and selected pin stay mounted. Leaving Simple cancels pending Simple directions.
- Demo keeps its own `locus.mapInterface` value. The real workspace is untouched.

## Stable identifiers

`appearance.mapView`, `map.simpleHint`, `simple.placeCard`, `simple.teleport`,
`simple.route`, `simple.dismiss`, `simple.routePreview`, `simple.holdingCard`,
`route.destinationName`, `route.preparedName`, `name.limit`, `backup.export`,
`backup.export.confirm`, `pin.quickEditor`, `pin.save`, `pin.cancel`.
