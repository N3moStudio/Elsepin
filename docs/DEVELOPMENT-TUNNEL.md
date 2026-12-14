# Development tunnel prototype

For current private builds, see [testing on your iPhone](PHONE-CONNECTIONS.md).
Build 124 separates the one-minute signing test from the phone-only service.
The notes below describe the earlier prototype.

## Build 110

The build 110 source adds **Development VPN** directly under Settings → Connectivity and a small shield button in the existing map toolbar. Both open the same page. The shield follows Elsepin’s own iOS VPN configuration. An unreadable configuration gets an unknown state. The external LocalDevVPN link remains available.

**Check direct Wi-Fi connection** addresses only the IPv4 address the system assigns to this iPhone’s current Wi-Fi interface. It uses Elsepin’s existing authenticated, cancellable service check and sends no location. With both VPNs off, a successful check enables **Use direct Wi-Fi for Teleport** for the verified pairing and address. Explicitly selecting it changes the endpoint used by the normal map Teleport and Stop commands. Only the interface choice is saved. The current address is resolved again for commands. A failed check keeps the existing selection. The experiment depends on iOS exposing the paired service on this interface. Real iPhone acceptance remains open.

For a device trial, disconnect LocalDevVPN and the one-minute test. Join Wi-Fi, open **Settings → Development VPN → Check direct Wi-Fi connection** and select **Use direct Wi-Fi for Teleport** if offered. Return to the map, select a known point, tap Teleport and check for an acknowledged update. Explicitly Stop to test clearing. Use **Use LocalDevVPN for Teleport** to restore the existing transport. On the simulator, fixture success and failure exercise the selection and command dispatch only.

## One-minute connection test

The opt-in build puts the built-in VPN test in **Settings → Connection → Development tunnel**. Tap **Connect for one minute** to review the existing-VPN warning. Confirming asks iOS to enable Elsepin’s own configuration and start the embedded packet tunnel provider. The screen reads its status from Network Extension. **Disconnect** requests a stop. Returning to Settings reloads the same configuration, including after Elsepin closes. After disconnecting, **Remove test configuration** deletes that specific entry.

The provider requests network settings with no IP routes, DNS or proxy and handles no packets. It schedules its own one-minute stop after iOS accepts those settings. iOS may reject a route-free test configuration on the device. The provider writes a short, per-attempt receipt before requesting those settings, so a receipt can show that iOS launched the extension even when startup subsequently fails. The app reports system connection status and a matching receipt separately. A receipt from an earlier launch cannot verify a new one.

LocalDevVPN continues to carry the paired developer connection. A matching network interface is a hint. A successful authenticated service check and acknowledged developer command with the external VPN disconnected are still needed before accepting any replacement transport. Apple describes destination-specific routing over a connection to a VPN peer. It does not document a same-device developer tunnel in that guidance. [Apple TN3120](https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers).

## Signed phone test

1. Use the opt-in project generated from `project.tunnel-check.yml`. A signed build must authorize Network Extension in both the containing app and the provider. The shared app group is used for the separate launch receipt. [Signing checks](BUILD108-TRANSPORT-SIGNING.md).
2. End any active session, turn other VPNs off and open the development tunnel page. Cancel the in-app confirmation once. Start again, decline the iOS prompt, then retry and allow it.
3. Record the iOS status and whether the extension answered. Disconnect in Elsepin. Reconnect, leave the app or lock the phone for over one minute, then check the status again. Test a force-quit and reopen separately. Confirm ordinary browsing and DNS throughout. Repeat on Wi-Fi and cellular.
4. Remove the test configuration. Check that the specific Elsepin entry disappears in iOS Settings and that LocalDevVPN is still available. Keep profiles and keys private.

The earlier one-shot provider probe compiled on Xcode 27.2. The iPhone 17 simulator passed two Settings and recovery tests on iOS 26.2. That version ended startup after writing a launch receipt. [Previous native results](https://github.com/HonorableLordFishy/Elsepin/actions/runs/47300075527).
