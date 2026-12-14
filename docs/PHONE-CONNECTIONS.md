# Testing Elsepin connections on your iPhone

These are private test builds. Back up your library before changing your installation. Use one build at a time. You can test every connection below without a computer if you already have a valid pairing or your iPhone supports on-device pairing.

## Choose one IPA

- **2.6.5 (124)** includes Elsepin VPN, Direct Wi-Fi and both external options. Sign the app with extensions enabled. Install it directly on your phone.
- **2.6.4 (123)** omits the VPN extension and its permission. Use this edition if the signer refuses the extension or iOS rejects the installation. It still includes Direct Wi-Fi, WireGuard and LocalDevVPN. If you previously used Elsepin VPN, disconnect it in iOS Settings and choose another connection after switching editions.

Both packages use the same app identity, appearance and route features. The built-in extension only starts after you ask it to. Before switching builds or providers, stop any active session and check for a pending clear. Keep a working LocalDevVPN installation during testing. Do not share a certificate, pairing file, exported WireGuard configuration or signed IPA.

## Check on your phone

1. Join Wi-Fi, enable Developer Mode and finish iPhone pairing. End any current simulation. Disconnect any other VPN if it is safe to do so.
2. Open **Settings → Connection → Development tunnel → Built-in VPN**. This last page is in build 124. Choose **Connect Elsepin VPN**, then **Connect and check**. Approve the iOS VPN prompt if you want to proceed.
3. Look for **Paired service verified**. If needed, tap **Check and use Elsepin VPN**. The app selects the new connection only when the paired service responds. Checking sends no location.
4. For a separate signing check, disconnect and choose **Connect for one minute**. This only tests whether iOS can launch the signed extension and pass messages. It carries no traffic and ends automatically. If iOS rejects the configuration, check that signing kept the extension and its entitlements.
5. To try **Direct Wi-Fi** instead, disconnect the VPN first. Open **Development tunnel** and tap **Check and use direct Wi-Fi**. This tries this iPhone's own Wi-Fi address. It never scans other devices. A failure leaves your previous selection in place.
6. To try the external WireGuard app, follow [WireGuard setup](../SETUP.md#wireguard-setup). If an older profile was left running across an upgrade, toggle that tunnel off and on once. An interface alone cannot prove the profile is current.

If a check fails, report the name of the connection and the short status message. Redact any pairing codes or addresses from screenshots. Never wait for a location change or clear in an emergency.

## What each result proves

| What you see | What it means |
|---|---|
| VPN extension installed | Elsepin found its bundled extension. iOS authorization is still unknown. |
| One-minute test | The extension launched and answered in test mode. |
| Local tunnel ready | The phone-only extension answered in local mode. Pairing still has to work. |
| Paired service verified | The paired service opened and closed without a location command. |
| Location update accepted | The phone accepted a specific location update. Another app may show a cached reading. |
| Clear request accepted | The phone acknowledged the clear command. A fresh reading is a separate check. |

If you choose to test a location change, use your own device in a safe setting. Try a short session, then Stop. Watch for a clear confirmation. If it remains pending, restore the same connection and use **Retry clear**. Check locking, reopening, reconnecting and ordinary browsing independently.

## Signing and compatibility

[FlareStore Basic](https://flarestore.vip/) is advertised as PPQ Distribution. Its [FAQ](https://flarestore.app/faq/) includes Network Extension and VPN in the certificate features. The embedded provider and the containing app each require a matching signing profile authorizing the packet tunnel. Check the result after signing. A paid certificate or successful app installation alone cannot confirm this.

[Apple's capabilities table](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) excludes free Personal Teams from Network Extensions. SideStore with an ordinary free Apple ID cannot supply that entitlement. An eligible paid account still needs a compatible signer and valid profiles. [LiveContainer](https://github.com/LiveContainer/LiveContainer#limitations) does not register a guest app's extensions. The regular edition avoids this VPN requirement. Guest compatibility with other features remains unverified.

## What GitHub can check

The [app screen tests](https://github.com/HonorableLordFishy/Elsepin/actions/runs/49036016602)
use simulated phone responses. The [separate simulator check](https://github.com/HonorableLordFishy/Elsepin/actions/runs/49037121809)
uses the real provider in a minimal app. Both iOS 27.2 and
[iOS 26.2](https://github.com/HonorableLordFishy/Elsepin/actions/runs/49037756920)
stopped at the first VPN settings read with `NEVPNErrorDomain (5)`.
The extension was present. Neither simulator saved a configuration or started the provider.

[Apple explains the simulator networking limitation](https://developer.apple.com/forums/thread/101663).
Only your installed, re-signed app can test what iOS grants on your iPhone.
The diagnostics use no pairing file and do not issue a location change.

## Implementation boundary

The opt-in extension uses Apple's public Network Extension interfaces and a single private IPv4 host route for one paired TCP service. No external peer, broad route, DNS changes or packet logging are involved. The one-minute probe and the on-device route are separate modes. The host checks a fresh extension response before it offers the local service, then performs an authenticated developer handshake. An active session can reconnect to the selected provider without changing providers.

[Apple TN3120](https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers) describes forwarding to a remote network and cautions against reinjecting packets locally. The same-device behavior is experimental. Compatibility may change with iOS, even if signing works. The implementation uses Elsepin’s existing single-service phone-link logic. The approach is based on [LocalDevVPN](https://github.com/jkcoxson/LocalDevVPN/tree/7b4ebe74c42ec05a02f91b44c62c42b1cfd9240d) by jkcoxson and the SideStore Team. See [credits and license](../Elsepin/Resources/OpenSourceNotices.txt).

[Optional developer signing inspection](TUNNEL-SIGNING-CHECK.md)
