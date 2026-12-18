# Elsepin 2.7.8 · build 135 phone review

The last phone review reached Open map, finished the tour and opened the right pin from search. The shared widget container was unavailable. A failed walk blocked the leg editor. Keep the working pairing. No reinstall, active location change or Elsepin Dev Mode is needed for the planner checks.

## 1 · Verify the signer

1. In Elsepin open **Settings → Connection → Connection Doctor → Extensions & signing**. Note the three status rows and the lines under **Signing profiles**. An installed extension can still lack permission to exchange data.
2. **Shared App Group → Accessible** means the main app can open its shared container. Each extension also needs access. **Unavailable** is independent of the VPN, iPhone pairing and Developer Mode.
3. The app looks for `group.com.n3mostudio.shift` or a supported team suffix. All three targets should use the same dedicated identifier. Never substitute a generic group shared with unrelated apps. A provisioning profile describes allowed permissions. The signer must also include the group in the code signature.

| Profile result | Next check |
| --- | --- |
| No App Groups or No Elsepin group | Ask the provider to provision a dedicated Elsepin group on this profile. |
| Different group | Ask the signer to align the app and extension IDs for shared storage. |
| Check signing | The profiles list multiple possible Elsepin groups. Verify which one each target actually uses. |
| Group listed or Matches app | Compare the signed entitlements if access still fails. Matching profiles alone cannot prove runtime access. |
| Can’t inspect | No readable embedded XML profile was found. This is normal in the simulator. Check the signed copy and the on-device result. |
| Extension missing | Keep both app extensions when signing. |

[FlareStore’s FAQ](https://flarestore.app/faq/) lists App Groups, and its [store](https://flarestore.vip/) redacts the group values. The [iOS guide](https://flarestore.app/guide/ios/) shows Settings → Certificates and Library → IPA → Edit or Sign. Preserve bundle IDs and extensions where supported. There is no system toggle for App Groups. [Apple explains how provisioning permissions work](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles).

[FlareStore support](https://flarestore.app/contact/) directs account-specific issues to private Discord tickets. Only the [Apple team Account Holder or Admin](https://developer.apple.com/help/account/identifiers/register-an-app-group/) can register a group and [assign the capability](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/). The provider needs to regenerate profiles after changing the group. Re-sign and install over the existing copy if the signing identity and identifiers still match.

If needed, ask the signer “Can my Basic plan provision the same dedicated App Group for Elsepin, ElsepinActivity and ElsepinShare and preserve that group in each signed target? Elsepin supports group.com.n3mostudio.shift or an identical team suffix on all three.”

Use **Settings → Home Screen widgets → My widgets → New widget** for separate saved layouts. Built-in previews show the standard Saved, Location and Favorite shortcuts. To test actual access, hold an empty Home Screen spot → Edit → Add Widget → Elsepin → My widget. Add two copies. Hold each → Edit Widget → select a different layout. Each should open the selected preview without moving. Maps sharing can be tested separately using a public place. Paste a link in the planner if sharing is unavailable.

## 2 · Recover a failed route

Repeat the distant search → **Route here**. When a walk fails, tap **Mode & speed** between the two places → **Drive → Done**. The planner should request directions with both places retained. The provider can still decline long routes. Retry directions repeats the request. During a multi-stop plan, changing one leg leaves the other choices intact.

The all-leg option, including in build 134, is **••• beside Add stop → Recalculate with another mode → Drive → Recalculate route**. It can replace a hand-drawn or imported path. Use a disposable plan.

## 3 · Check the preview and settings

- Open a plan with two stops. Tap **Start → Stop 1 → Stop 2 → Finish → Overview** above the map. Each label names the next view. After a pan, Overview should restore the full route. Tap the start or destination itself to change it.
- Open **Settings → Safety & guidance → Teleport undo**. With no prior preference it should show five seconds. Check the two status switches in **Settings → Live Activities → Service status** while Live Activities is enabled. Both default off and preserve explicit choices. Service checks are separate under **Find My & Life360**.

## 4 · Check mapped speeds without a live session

1. Unzip the Newport test kit in Files. Keep original maps there. A successful import replaces the saved map selection. If you already have the mapped California file saved, use it instead.
2. Open a new route in **Library → Routes → + → Import from Maps**. Paste `https://www.google.com/maps/dir/33.616382,-117.915305/33.612834,-117.891658` → **Review stops → Drive → Build route**. You can use any disposable driving draft. Apple directions require a connection.
3. Choose **Options → Import GPX → 01-Newport-40-to-50.gpx → Use this path**. Choose Drive before importing so recalculation does not overwrite the path.
4. Go to **Summary → Road limits → Choose road map** and pick **Newport-Beach.elspeeds**. For an existing selection use **Use saved road map** or **Map settings & credits → Choose another map**. For larger trips select the plain mapped state files from Broad together. Maps are separate from the IPA. Reapply after reopening or rebuilding a plan.
5. **Limits by distance** should show 40 mph then 50 mph near 0.72 mi. To see the simulation, try a 55 mph target with **Follow mapped limits** on, simulated traffic off and **Preview → Speed details**. Braking, turns and acceleration affect the speed. No need to start a route.
6. Import **02-Newport-with-gap.gpx** and reapply the saved map. Check for about 96% coverage and a gap near 0.29–0.33 mi. Tap the distance under **Stretches without limits**, adjust the target and tap Done. Coverage should stay the same. Reset with **Use default → Done**.

These paths check matching against the source map. They cannot verify current posted limits. Road data © OpenStreetMap contributors via MotoSema, 10 August 2026, [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

## What to record

Record the build, screen, action, expected outcome and actual result. Redact locations, account identifiers, notifications and codes. Keep pairing files, certificates, signing profiles and private keys on your own devices. Only the [optional connection check](PHONE-134.md#try-the-saved-wireguard-connection-first) needs the paired phone and VPN.
