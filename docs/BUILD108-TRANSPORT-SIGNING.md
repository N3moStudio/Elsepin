# Build 108 transport and signing evidence

## FlareStore Basic

FlareStore lists Basic as PPQ Distribution. The public Distribution table includes
`packet-tunnel-provider` under Network Extension and `allow-vpn` under Personal VPN.
The FAQ also lists both capabilities for distribution certificates.
[FlareStore store](https://flarestore.vip/) · [FlareStore FAQ](https://flarestore.app/faq/)

The advertised capability is separate from the installed app's entitlement
claim. On iOS, the provisioned app and each extension need profiles that authorize
their own signed claims. No actual owner profile, signed provider or device
acceptance was examined for this change.
[Apple TN3125](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)

On a Mac, the capability check reads a local profile or signed bundle. It prints
only fixed decisions, without writing or printing decoded payloads or tool
diagnostics. Passing a bundle inspects that bundle's embedded profile if one
exists. Run it separately for the containing app and for the provider extension.
An explicit `--profile` overrides the embedded profile for comparison.

```sh
python3 scripts/check_tunnel_signing.py --profile /path/to/profile.mobileprovision
python3 scripts/check_tunnel_signing.py --bundle /path/to/Elsepin.app
python3 scripts/check_tunnel_signing.py --bundle /path/to/Provider.appex
```

For a packet tunnel, check `signed_claims.packet_tunnel`,
`profile_allowlist.packet_tunnel`, `profile_matches_signed_app_id` and
`profile_unexpired` on each relevant bundle. The provider also needs
`packet_tunnel_extension_point`. The result describes local signature integrity,
claims and profile contents. Device installation, Apple's trust decision for
the signing identity, and provider startup need separate device evidence.

## Transport

Apple describes packet tunnels as forwarding packets through a tunnel to another
network or server. Local reflection of intercepted packets to reach a same-device
service falls outside that supported use. A Personal VPN entitlement covers a
different API and supplies no evidence of a supported in-process replacement.
Elsepin continues to use its existing external LocalDevVPN transport. No packet
tunnel target or networking entitlement was added.
[Apple TN3120](https://developer.apple.com/documentation/technotes/tn3120-expected-use-cases-for-network-extension-packet-tunnel-providers) · [Apple packet tunnel provider](https://developer.apple.com/documentation/networkextension/nepackettunnelprovider)

## Pairing cleanup and fresh retry

The bundled archive `Vendor/idevice/libidevice_ffi.a` has SHA-256
`05e6f58f082ee9f866a60763debe9b016e003005d424ac227b8d459686a2b575`.
Together the checked-in header and archive expose the existing blocking
`pairable_host_accept` interface. The archive contains its accept symbol and
the rejected SRP client proof diagnostic. The archive has no upstream
`pairable_host_cancel_new` or `pairable_host_cancel_signal` symbol name. The
later upstream cancellation change uses a different accept signature. Its
implementation does not establish the provenance or behavior of this bundled
binary. [Upstream cancellation change](https://github.com/jkcoxson/idevice/commit/393b438)

Upstream emits the proof diagnostic only as a log. Its FFI returns
`RemotePairing(SrpAuthFailed)` with code 103 and subcode 6. Elsepin uses that
error classification only while awaiting a PIN and clears the code and its
notification and activity, closes the relay and advertisement, waits for the
native call to return and removes any staged file. It then advertises for one
fresh handshake. The user starts pairing in Settings again and supplies its fresh
code. A failed second proof immediately requires manual retry. Cancelling or
changing the saved pairing blocks the queued retry. Other native failures use
the existing failure path. Credentials are installed only by the current
successful attempt.

Phone checks still needed for a wrong code followed by a correct code, a second
wrong code, backing out of Settings, cancelling during cleanup, and retrying with
an existing pairing file. Verify that the old code disappears, there is at most
one automatic re-advertisement, the next code comes from a new Settings handshake,
and the existing file remains usable unless a new pairing succeeds.
[Upstream responder](https://github.com/jkcoxson/idevice/blob/393b438/idevice/src/remote_pairing/responder.rs) · [FFI error representation](https://github.com/jkcoxson/idevice/blob/393b438/ffi/src/errors.rs)
