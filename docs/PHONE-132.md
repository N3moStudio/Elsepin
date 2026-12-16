# Elsepin 2.7.5 · build 132

## Check LocalDevVPN without reinstalling

1. Leave LocalDevVPN installed. Stop any active session and finish any pending clear before changing providers. Join Wi-Fi, turn on LocalDevVPN and return to Elsepin.
2. Go to **Settings → Connection → Review setup checklist**. Choose **LocalDevVPN** if another provider is selected. A helper that doesn't open from a link can still have a working tunnel.
3. With Developer Mode enabled and this iPhone paired, tap **Check connection**. The check sends no location. You can also tap the detected tunnel row to check.
4. **Tunnel detected** means Elsepin sees a possible path. **Verified** means the paired service responded. Only then choose **Finish setup** or **Open map** on first launch. If verification fails, check **Settings → Connection → Connection Doctor**.

## Set up WireGuard instead

Use one VPN at a time. This option uses the free [WireGuard app](https://apps.apple.com/us/app/wireguard/id1441195209) on this iPhone. No rented VPN server or desktop helper is needed for the tunnel. iPhone pairing is a separate step.

1. Finish any pending clear, then switch off LocalDevVPN. Stay on Wi-Fi.
2. Open **Settings → Connection → Development tunnel → Set up WireGuard**. During initial setup, tap **WireGuard**. In an edition with a built-in VPN, open **WireGuard and LocalDevVPN** first.
3. Tap **Save Elsepin.conf**. Choose **On My iPhone**. Keep the profile private because it contains a private key.
4. In WireGuard, tap **+** and choose **Create from file or archive**. Select `Elsepin.conf`, allow the iOS VPN configuration and turn on **Elsepin**. Delete the exported copy from Files after import.
5. Return to Elsepin and tap **Use WireGuard**. Open **Settings → Connection → Review setup checklist** if you started in Settings. Finish pairing if needed, then tap **Check connection**. Look for **Verified** before starting a session.

If the check fails after relaunch, switch the Elsepin tunnel off and on in WireGuard, return to Elsepin and tap **Try again**. An old export can be out of date after reinstalling. Import a fresh profile from the current install if needed. Never send a pairing file or VPN profile with a bug report.

## Find the updated screens

| Start here | What to look for |
| --- | --- |
| **Library → Routes → •••** beside a saved route **→ Manage reminders → +** | Pick **Remind at** or **Arrive by**. Tap **Repeat** and select weekdays. Add another time with **+**. Switch a reminder off to keep it for later. |
| **Library → Routes → All reminders** | Check the next reminder across routes. Notifications prompt you to review the route. Starting still takes a tap. |
| **Library → Routes → a driving route → Summary → Road limits** | Apply a saved road map or choose a file. If coverage is partial, turn on **Follow mapped limits** and choose a distance range under **Stretches without limits**. The map highlights the selected stretch. **Next** applies it and moves on. **Done** saves the current stretch. |
| **Map → active driving route → ••• → Mode & speed** | Change the target immediately. Tap the speed on the map card for the same controls when shown. With a 40 mph target on a mapped 25 mph road, **Follow mapped limits** caps the target at 25. Switch it off to use 40 across driving sections until you turn it back on. **Reset** restores your usual speed. |
| **Plan a route → Summary → Simulated traffic** | This is optional for an all-driving trip. If enabled, open **Mode & speed → Turn off traffic** during the drive to remove simulated delays. Planned stops remain. |
| **Library → Routes → + → Import from Maps → Review stops** | Paste a Google Maps or Apple Maps link. For a place, choose **Show on map** or add a start. For directions with intermediate stops, enable **Mode & speed per leg**, then tap the section to edit. **Build route** returns to planning. |
| **Map after an interruption** or **Settings → Connection → Connection Doctor** | Inspect the last accepted update, review saved progress and retry a failed clear. Wait for the phone to acknowledge the request. Acknowledgment cannot establish what another app has cached. |

Stretch speeds apply to this plan and its recovery checkpoint. They don't change the saved road data. Without a matched road map, use the route target. Distance ranges are used because the files do not provide reliable road names.
