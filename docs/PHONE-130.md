# Elsepin 2.7.3 · Build 130

Use this checklist when you install the test IPA. Start with the screens you can see without changing your location. All examples below use disposable places. Keep your own saved items, pairing file and backup private.

## Before a session

### 1. Set the Undo window
**Settings → Map & movement → Teleport undo**

Choose 5, 10, 15 or 30 seconds. The default is 10. Try 30 for a relaxed first test. Searching Settings for **undo** opens the same control. It applies to the next teleport. A route jump has its own Undo timer.

### 2. Check battery behavior
**Settings → Map & movement → Low Power Mode**

Look for On or Off in the Map & movement section, or search Settings for **battery**. It follows your iPhone. Toggle Low Power Mode in Control Center and return to Elsepin to see it change. When enabled, the map follows less frequently. Your chosen travel speed and safety checks stay the same.

### 3. Mix travel modes
**Library → Routes → + → Import from Maps → paste the link → Review stops**

Paste a Google Maps directions link with a start, at least one intermediate stop and a destination. You can also share a supported link to Elsepin from Maps. Confirm any unresolved places. Leave **Mode & speed per leg** off to use one mode. Turn it on and expand the row under a stop to change the mode and target speed for the leg arriving there. Try driving to a stop and walking to the destination. Tap **Build route** and check the planner before saving. **Replace current plan** appears when there is already a draft.

A two-point link has only one leg. A single place opens a pin preview. Apple Maps can choose different roads. The link supplies places. It does not include traffic, posted limits or Google’s ETA. Reviewing or building does not start movement.

### 4. Plan by arrival time
**Library → Routes → … next to a saved route → Schedule reminder → Arrive by**

Choose a future arrival time. Change **Preparation** and compare **Trip with stops**, **Leave by** and **Reminder**. A 20-minute trip arriving at 9 AM with 5 minutes of preparation gives you an 8:40 departure and an 8:35 reminder. Waits count once. Preparation starts at 5 minutes and allows 0–120.

Tap **Set reminder**. Reopen **… → Edit reminder** to change it or remove it. Update the reminder after changing the saved route. Allow notifications and use your regular library, since scheduling is hidden in Dev Mode. The notification opens a review. You still check your connection and tap **Start route**.

### 5. Open a long route
**Library → Routes → tap a saved route → Plan a route → Show route**

Only the selected route prepares. Its icon turns into a small spinner after 0.2 seconds if more time is needed. A quick load skips the spinner. Select another route or leave Library while waiting and the older selection should never open over the new screen.

### 6. Back up a widget
**Settings → Home Screen widgets → My widgets → New widget**

Create a throwaway layout with one pin and one route. Save it. Then open **Settings → Import & export**, choose **Everything** or **Saved pins, routes & areas**, turn on **Include My widgets**, then tap **Export backup**. Confirm the selected scope, for example **Export everything**. The switch starts off. A settings-only file omits them.

### 7. Restore only what you want
**Settings → Import & export → Choose backup file → Review import → My widgets**

Expand the group and choose the layout. Check the pins and routes it needs, then review **Import selected changes**. You can cancel here without applying anything. Existing layouts with the same identity retain local edits. New layouts with a conflicting name get a new name. Missing or unchecked items that are absent locally leave empty positions. The backup restores layouts. You add the Home Screen copies yourself.

### 8. Repair one missing tile
**Settings → Home Screen widgets → My widgets → Repair → Choose a replacement → Save**

Repair appears in place of Edit when a layout has a missing item. To reproduce this safely, use a throwaway layout and remove only its disposable pin from Library. Choose a replacement and check that the other positions and colors stay put. Every Home Screen copy referencing that layout updates together. Choose **… → Duplicate** first for independent edits. An example name like Weekend is just the name someone gave a layout.

## With a connected test phone

Use a safe test location. Simulation can affect other apps. Keep Stop accessible and avoid testing during any situation where someone depends on your actual location.

### 9. Undo a teleport
**Map → choose a pin → Teleport here → choose a different pin → Teleport here → Undo teleport**

Wait for the phone to accept each location. The first teleport has no earlier point to restore. Tap **Undo teleport**, then **Cancel** to stay at the second pin. Tap it again before expiry and confirm **Teleport back**. Stop, starting a route, opening the joystick or losing the session invalidates Undo. The return point for Undo stays in memory.

### 10. Check movement and speed
**Map → start a route → … → Mode & speed → Smooth route movement**

Use a route with a bend and a timed stop. Watch the approach, slowdown and restart. While driving, a recorded lower limit can show **Road limit**. Otherwise the speed line shows **Target**, **Manual** or **No limit data**. If the route has mapped limits, choose **Manual** for all driving legs or **Road limits** to switch back. Without any mapped limits, use **Target speed** directly. The limit is a ceiling. A curve or stop may slow movement further. The driving maximum remains 90 mph.

### 11. Review a completed trip
**Library → Routes → Trip history**

Finish a short route normally, then check its finish time, distance, elapsed time and overall average. Pauses and waits count toward elapsed time. Jump distance does not count. Merely opening the planner or stopping early adds no completed trip. Swipe left on one summary to delete it. **Clear trip history** removes summaries while keeping saved routes.

The phone keeps up to 100 summaries without a route trace. **Settings → Privacy & history → Recent history** controls retention. Disabling recent history also disables summaries. Removing recent history is a separate action from removing a saved route.

## If the connection drops

These screens appear only when needed. You can review the simulator captures without interrupting a working connection.

### 12. Reconnect without resuming
**Map → Connection lost → Reconnect → review the point → Send location**

Both map views keep Stop available. Tap **Cancel** in the review and check that nothing moves. Confirm only if the point is correct. A successful route retry returns to **Paused** until you tap **Resume**. Reopening the app after an interrupted route keeps the separate saved-route review. For details, tap the status icon or open **Settings → Connection**.

### 13. Check the result of Stop
**Map → Stop → Stop spoofing**

If the clear cannot be confirmed, look for **Clear not confirmed → Details**. Check your connection, then tap **Retry clear**. An accepted request is distinct from a fresh iPhone reading that no longer flags simulation. Elsepin cannot verify what another app or an emergency service sees. Check your real location independently.

## Feedback to keep

For each item, note the step number, Simple or Advanced, what you tapped and what you saw. Crop out private places, pairing codes and addresses before sharing screenshots. To switch views, open **Settings → Appearance → Map view**.

The changes to braking, corner calculations, route preparation, map sampling and saving recovery data run behind the scenes. There is no separate setup screen for them. Templates and offline-readiness indicators remain deferred.
