# Elsepin 2.7.6 · build 133

## Try the saved WireGuard connection first

1. Finish any pending Stop or Retry clear before switching providers. Install over the previous build with the same signing identity and bundle ID if your signer allows it. Keep the existing pairing and Elsepin tunnel for this test.
2. Connect to Wi-Fi. Leave Developer Mode on. In WireGuard, turn on **Elsepin**. Leave other VPNs off. In Elsepin, check **Settings → Connection → Development tunnel**. If needed, open **Set up WireGuard → Use WireGuard**.
3. Open **Settings → Connection → Review setup checklist → Check connection**. **Tunnel detected** means iOS has the expected network interface. Look for **Verified** and **Finish setup**. This check leaves your location alone.
4. If it fails, open **Settings → Connection → Connection Doctor**. Note the exact error, the **iPhone pairing** and **Developer service** rows, and roughly how long the check took. If you reinstalled and the profile no longer matches, [export a fresh profile from this installation](PHONE-132.md#set-up-wireguard-instead). Only replace a missing or explicitly rejected pairing. Never send pairing files, codes, VPN profiles or private keys.
5. After verification, choose one test pin, tap **Teleport here**, check for the green acknowledgement and tap **Stop**. If a clear is still pending, keep the connection active and retry. Another app can display an older location after the phone accepts a clear.

**Shared App Group** is storage for Elsepin, widgets and the Maps share extension. Signing must grant all three the same group. If the group is unavailable, paste links in the planner. Pairing works independently. **Direct Wi-Fi** requires a Wi-Fi network and the VPN switched off.

## Find the changes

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
