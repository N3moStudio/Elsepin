# Home Screen and Lock Screen widgets and named areas

## Before adding a widget

1. Sign Elsepin with the widget and Maps sharing extensions enabled.
2. In Elsepin open **Settings → Connection → Connection Doctor → Extensions & signing**. Look for **Widget extension → Installed** and **Shared App Group → Accessible**.
3. If the extension is missing, keep extensions when signing. If access is unavailable, ask your signer to provision the same dedicated App Group for Elsepin, ElsepinActivity and ElsepinShare. Then sign again. VPN and pairing settings do not control widget access.

The supported group is `group.com.n3mostudio.shift` or the same team-suffixed version on all three targets. The app checks its own storage access. Open a saved widget to verify that the extension can read it too. Never use a group shared with unrelated apps.

## My widgets

1. Save the pins and routes you want in Library. Open **Settings → Home Screen widgets → My widgets → New widget**.
2. Tap **Add pins or routes**. Pick one to four items in the order you want them. Use search, **Pins** or **Routes** to narrow the results. Tap **Add**.
3. Give the widget a distinct name of up to 30 characters. Try the **Medium** and **Large** previews. These buttons change the preview size. You choose the actual size on the Home Screen.
4. Tap a tile and then a second tile to swap their destinations. Tap the first tile again to cancel. Tap a shortcut row to replace it, or use its minus button to remove it from this widget. The original stays in Library.
5. Choose **Widget theme** to preview colors on your layout, then go back and tap **Save**.
6. Hold an empty area of your iPhone Home Screen. Choose **Edit → Add Widget → Elsepin → My widget** and add a medium or large copy. Hold the new widget, choose **Edit Widget**, then tap **Choose** beside **Saved widget** and pick your layout by name.

| Items | How they fit |
| --- | --- |
| One | A pin opens its preview. A route offers **Start pin** and **Review route**. |
| Two | Side by side or stacked. |
| Three | One larger tile at the top, bottom, left or right. Tap two tiles to switch which item gets more room. |
| Four | A grid with a shortcut in each corner. |

Add another copy to show a different layout at the same time. Copies linked to the same saved layout share edits. Use the **…** menu to duplicate a layout before customizing a copy. If you delete a layout, choose a replacement in **Edit Widget**. If a Library item disappears, its tile stays in place and shows **Unavailable**. Edit the widget in Elsepin to replace it.

A shortcut opens a preview. It never starts movement. Changes to widgets can take a moment to appear on the Home Screen because iOS schedules refreshes. For a small single shortcut, use **Location shortcut** below.

## Other widget options

1. Open Elsepin after installing it and save a place or route.
2. In **Settings → Home Screen widgets**, choose up to four shortcuts and a favorite.
   Try **Saved**, **Location** and **Favorite** in the preview.
3. Hold an empty spot on the Home Screen, then choose **Edit → Add Widget → Elsepin**.
4. Hold a widget and choose **Edit Widget** to customize that copy.

| Widget | Size | What opens |
| --- | --- | --- |
| Favorite shortcut | Small | A preview of your chosen place or a review of your chosen route |
| Saved shortcuts | Medium or large | The selected place or route. Medium fits two rows or four grid tiles. Large fits up to four in either layout. |
| Location shortcut | Small or medium | A saved pin or the first pin of a route. Medium routes also have a separate **Review route** button. |

In **Edit Widget → Saved place or route start**, a Location widget can use any saved
place or route, independently of the four shared shortcuts. If the item was
deleted, choose a replacement. A widget tap never starts, pauses, stops or
changes an active location. Open Elsepin and explicitly confirm any movement.
App lock, connection requirements and protection of an open route draft still apply.

## Choose colors

**Match app** follows the current Elsepin theme. Choose a fixed app color or a
widget-only color (Lagoon, Dusk or Apricot) to keep the widgets independent.
The defaults in Settings apply to copies using **Widget default**. A theme or
layout selected in **Edit Widget** overrides only that copy. These choices leave
the app, its icon and Live Activities unchanged. iOS may tint the Home Screen
and controls when a widget refreshes.

## Lock Screen

Add Elsepin from the Lock Screen widget picker. A shortcut opens session
details, a saved place, the first pin of a route, or a route for review.
A missing item asks you to choose a replacement. A name appears only if
you opt in and the privacy settings allow it. The system controls tint
and may hide content while locked or dimmed.

Live Activities are separate. A current activity can show route progress,
including when paused. An unverified update hides progress. Open the
Lock Screen section inside Home Screen widgets to preview these states.
Updates to Home Screen colors alone do not request a Lock Screen refresh.

## Signing and privacy

Keep both extensions when signing. The app, widget and Maps share extension
need access to the same App Group. Settings reports missing access. The widget reads
a local snapshot of saved names, opaque IDs, item types, layouts and appearance choices.
It receives no coordinates, credentials or location history. A saved name may
itself reveal a private place. The app requests refreshes on changes. These
widgets have no network polling or continuous location checks.

## Drawing separate pieces of an area

Open **Library → Areas → Draw a named area** (or edit an existing area). Saved
outlines and their names appear in gray on both the drawing and corner-edit maps.
Your draft retains its accent color. Pan or zoom to see nearby outlines.

Save rejects overlapping interiors and identifies the conflicting area. Move
the draft corners outside that area, then save again. Shared borders and corners
are allowed. Multiple separate outlines may have exactly the same name, so a
place can be represented by several easier pieces.

New/restored/imported areas use the same rule. An import that introduces overlap
fails before selected routes/settings are written; uncheck the conflicting area
and retry. Existing legacy overlaps remain readable, and unchanged boundaries
can still be renamed/deleted. Elsepin's smallest-area label rule remains a fallback
for that legacy data.

## Phone acceptance checklist

- Create two named widgets with different layouts. Edit one, switch its upper corners, then check that the other keeps its order. Remove a saved item and verify that its old slot opens no other destination.
- Configure two widgets for different places and a third for a route start.
- With spoofing stopped, each tap selects the correct pin and sends no location.
- Repeat during a held location, moving route and joystick session. The existing
  session must continue; only a separate manual Teleport tap can replace it.
- Test a cold start, app lock, missing pairing, a deleted saved target and an open
  route editor. No path may start spoofing automatically.
- Check widget names/tints, larger text, VoiceOver, app-group access and refreshes
  after renaming/deleting a location.
- Draw overlapping, contained, adjacent and disjoint areas; try equal names.
  Confirm gray reference boundaries stay visible while panning and editing.
- Import overlapping areas and confirm other selected items remain unchanged.

Model/source regressions and a native build verify the rules and compilation.
Actual Home Screen configuration, map rendering, gestures and active-session
behavior need physical iPhone testing.
