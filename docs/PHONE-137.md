# Elsepin 2.7.9 (137) · iPhone checklist

This is a review build. The [previous checklist](PHONE-136.md) covers state map downloads, GPX import, Settings, area corners and the open crosshair.

## Without pairing

1. **Map → choose a destination → Route here → Edit speed.** Try **Cycle**, then **E-bike**. Look for a cycling path or a route with walking sections. If Apple only returns a walking path, check the warning before starting. A cycling pace alone cannot establish whether a path allows bikes.
2. **Plan a route → Options.** For a fresh bike route, turn on **Always use walking paths for bikes**. When the preview appears, tap **Use cycling directions**. That switches the preference back for this trip and future trips. Saved fixed paths keep their shape.
3. If a simple bike trip falls back to walking or finds no path, use **Import bike GPX**. Review the file, then tap **Use this path**. The file replaces the preview and keeps your selected riding pace. You can also start at **Library → Routes → Import GPX**, then tap **Edit speed** to pick Cycle or E-bike.
4. **Library → Routes → ••• on a saved route → Manage reminders → +.** Set a reminder for 15 minutes from now. Allow notifications, save, reopen it, then delete it. Also check a repeating weekday and **Arrive by**. A reminder never starts a trip. If iOS rejects the alert, tap **Open notification settings** or **Save with alerts off** on a new reminder. Check that the time stays in the list with its switch off. Turn on the switch to request an actual alert later.
5. **Settings → Connection.** A standard fresh install offers WireGuard and LocalDevVPN. A previously selected Direct Wi-Fi provider stays available. Find the sample workspace under **Settings → Diagnostics → Dev Mode**. The active exit stays visible in Settings.

## During an intentional trip

1. **Map → Pause → ••• → Route details → Add stop ahead.** Select a point farther along the same path with the slider or expanded map, choose a wait and tap **Add**. The trip should stay paused. Opening the itinerary alone should leave a moving trip moving.
2. Tap the wait for that stop. Choose **No wait → Done**. The stop stays in the itinerary as a pass-through. A completed stop or a wait that has already begun cannot be changed here.
3. To change the path itself, open **••• beside Add stop ahead → Add stop off route…**. Cancel to keep the trip. **Hold location and edit** ends movement at the last sent point. Check the start before beginning another trip.
4. If the connection drops, look for the destination and distance left while reconnecting. After recovery, check that the trip waits for **Resume**. Verify Stop and any outstanding clear before leaving the app.

## Why a cycling request can show a walking path

In the iOS 26.5 and 27.2 simulator checks, Apple returned driving directions for two cycling requests in Irvine and New York. Elsepin rejected the driving paths and showed labeled walking alternatives. The Apple Maps app can display different results from its developer interface. A GPX import follows the supplied points. It cannot verify bike access or identify every dismount.

## Checks that still need a phone

Compare the original cycling journey with Apple Maps on the same device. Check actual reminder delivery, signer's widget access, Control Center return, tunnel recovery and clearing. A simulator cannot certify these.
