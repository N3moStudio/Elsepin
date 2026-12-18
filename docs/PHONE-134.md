# Elsepin 2.7.7 · build 134

**Simulator results** · Both appearance checks passed. The shortcut test added, reordered and removed items. Cancel preserved the interrupted location and confirming Stop cleared the simulated session across relaunch. WireGuard export and LocalDevVPN setup passed. Physical pairing, location commands and the Control Center return still need your iPhone.

## Try the saved WireGuard connection first

1. Finish any pending Stop or Retry clear before switching providers. Install over the previous build with the same signing identity and bundle ID if your signer allows it. Keep the existing pairing and Elsepin tunnel for this test.
2. Connect to Wi-Fi. Leave Developer Mode on. In WireGuard, turn on **Elsepin**. Leave other VPNs off. In Elsepin, check **Settings → Connection → Development tunnel**. If needed, open **Set up WireGuard → Use WireGuard**.
3. Open **Settings → Connection → Review setup checklist → Check connection**. **Tunnel detected** means iOS has the expected network interface. Look for **Verified** and **Finish setup**. This check leaves your location alone.
4. If it fails, open **Settings → Connection → Connection Doctor**. Note the exact error, the **iPhone pairing** and **Developer service** rows, and roughly how long the check took. If you reinstalled and the profile no longer matches, [export a fresh profile from this installation](PHONE-132.md#set-up-wireguard-instead). Only replace a missing or explicitly rejected pairing. Never send pairing files, codes, VPN profiles or private keys.
5. After verification, choose one test pin, tap **Teleport here**, check for the green acknowledgement and tap **Stop**. If a clear is still pending, keep the connection active and retry. Another app can display an older location after the phone accepts a clear.

**Shared App Group** is storage for Elsepin, widgets and the Maps share extension. Signing must grant all three the same group. If the group is unavailable, paste links in the planner. Pairing works independently. **Direct Wi-Fi** requires a Wi-Fi network and the VPN switched off.

## Check the Settings rows

- **Settings → Safety & guidance**. Look at the icon column. The dividers line up with the labels. Teleport undo has a value picker and the other rows open screens.
- **Settings → Connection**. Review setup checklist and Development tunnel have aligned icons. The setup checklist is unavailable during a session. Stop the session before changing providers.
- **Settings → Connection → Development tunnel**. The WireGuard and LocalDevVPN actions use simple rows. A Direct Wi-Fi prerequisite appears beside the service status. A VPN must be off for that test.
- **Settings → Live Activities**. Switch it off, then on. The Lock Screen and Dynamic Island choices should disappear and return with their previous values.
- **Settings → Panel shortcuts**. When all three slots are occupied, swipe left on one to remove it. The available choices return. Edit still changes the order.
- **Settings → Usual speeds**. Restore starting presets has an outline. Tapping it opens a confirmation. Cancel preserves your speeds.
- **Settings → Privacy & history**. The retention picker appears when saving history is on. Turning off history deletes existing recents after confirmation, so skip that change if you want to keep them.

## Find the other changes

| Where | Check |
| --- | --- |
| Settings → Safety & guidance | Set **Teleport undo**. Open **Replay tutorial** and check that the last screen reads 9 of 9. |
| Settings → Map & movement → under Panel shortcuts | **Low Power Mode** follows iOS initially. Switch it off, leave Settings and come back. It should stay off. **Follow iPhone again** restores automatic behavior. This setting only changes map rendering. |
| Settings → Device connections | **Trip recovery** sits below Connection. From **Connection → Connection Doctor**, pull down Control Center and return. Check whether the gray placeholders linger. |
| Map → Where to? → a new destination → Plan route → Show route | Reopen **Where to?**. Look for **Device location → destination** or your chosen endpoints. A route action should not create a recent pin. Existing pins and saved route names stay intact. |
| Plan a route → Options | Tap the right side of **Move places on map** after a route loads. The editor should open. **Draw an exact path** should match the adjacent actions. |
| Plan a route → Add stop | Tap **Edit speed** between places to see that leg’s mode and target. Tap **Preview → Speed details** for the modeled speed through turns and stops. Preview sends no location. A target is not a measured road speed. |
| Map → Where to? with a prepared or active route | **Search area** appears when you type. It restricts results to a map region you select. **Reset** removes the restriction. |

For the first phone check, the most useful results are the WireGuard verification, one teleport and Stop, and how quickly Connection Doctor returns after Control Center.
