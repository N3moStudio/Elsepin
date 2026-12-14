# Built-in development tunnel feasibility

[Phone-only test builds and signing guidance](PHONE-CONNECTIONS.md) cover the
standard and experimental editions. Physical acceptance remains open. The
[previous prototype](DEVELOPMENT-TUNNEL.md) tested the extension lifecycle only.

## Original feasibility review

Recovered from the preserved context-recovery checkout on 3 December 2026. Current application source a90 still uses the external-app URL below. This document is a feasibility decision, not a feature shipped in build 107.

The user wants to connect the local development tunnel from Elsepin without switching to another application. The current build 107 implementation opens `localdevvpn://enable?scheme=shift`. Its interface-address check is explicitly a best-effort hint, not evidence that a working tunnel exists.

## Proposed implementation

Add an Elsepin-owned Network Extension packet tunnel target and manage its configuration with `NETunnelProviderManager`. The system runs the provider separately from the foreground app. Elsepin would show connection status and Connect/Disconnect controls, with the system's VPN-consent prompt on first setup. An app cannot manage another app's private VPN configuration, so this requires an Elsepin-owned provider rather than controlling LocalDevVPN's settings.

Before implementation, verify that the intended signing method can provision the Network Extension entitlement for the app and embedded extension. The existing project has no packet tunnel target or entitlement. Adding an entitlement string or passing an unsigned simulator build does not establish that the user's signed IPA can run the extension.

Keep the existing external-app path available until a signed physical-device test succeeds. Configure only the local development route; do not redirect ordinary internet traffic or DNS. Explain an existing VPN conflict before replacing its connection. Do not treat a matching `utun` address as a successful pairing or developer command.

## Limits and acceptance

An embedded provider can remove the app-switching step. It does not guarantee that the system will never stop the tunnel, and it does not keep Elsepin's route engine running after Elsepin is force-quit. Backgrounding, screen lock, force-quitting each component, reconnecting, and Wi-Fi/cellular transitions must be measured on the actual signed app.

Required acceptance checks:

- First connection, system consent, cancellation, and configuration-save failure.
- Pairing and a confirmed developer command over the local route.
- Screen lock, leaving Elsepin, force-quit, reboot, reconnect, and network transitions.
- Existing VPN conflicts; normal internet and DNS remain usable.
- Start/stop status reflects the provider, including unexpected disconnects.
- App and extension signing and provisioning match the distribution method.
- Memory, battery, malformed-packet handling, and repeated start/stop behavior.

Apple's documented packet tunnel use cases do not establish a guarantee for a local packet-reflection technique. Treat OS compatibility as an empirical requirement, not a promised API contract.

## Source and license review

The earlier review found that the upstream LocalDevVPN provider reflects local IPv4 packets. Its current StosVPN license requires the copyright/permission notice, prominent attribution and a statement of code origin. It also restricts redistribution of the entire project or a substantially similar copy under the same or similar name/branding without written permission. No upstream implementation has been copied into Elsepin. Review the exact license and pin the upstream revision before any reuse.

Apple documentation rechecked on 3 December 2026: a packet tunnel is an embedded app extension, and `NEPacketTunnelProvider` requires the Network Extension entitlement. Destination-IP routing can scope tunnel traffic; iOS per-app VPN is a separate managed-device mode. TN3120 describes the remote-network tunnel use case and warns against reinjecting claimed packets as a content-filter technique. It does not document local packet reflection as a supported development-tunnel contract. The intended signing profile and physical-device behavior still need evidence; no paid membership or account capability change has been made.

- https://developer.apple.com/documentation/networkextension/netunnelprovidermanager
- https://developer.apple.com/documentation/networkextension/nepackettunnelprovider
- https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers
- https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment
- https://github.com/jkcoxson/LocalDevVPN
- https://github.com/jkcoxson/LocalDevVPN/blob/main/LICENSE

Decision: feasible to prototype if the intended signing profile supports it; not ready to replace the external tunnel. A signed-device proof of concept is the next implementation gate.
