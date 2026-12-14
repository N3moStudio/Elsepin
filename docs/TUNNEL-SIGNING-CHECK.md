# Check an iPhone signer’s packet-tunnel support

Use the opt-in [one-minute test](PHONE-CONNECTIONS.md#check-on-your-phone)
built with `project.tunnel-check.yml`. An ordinary Elsepin IPA may contain only the
Live Activity extension. Signing that IPA cannot test packet-tunnel support.

1. In the iPhone signing app, keep extensions enabled and sign the test IPA with
   the identity you intend to use. Export the **signed result** if the app offers
   this option. The original download only shows what the build requested.
2. Transfer the signed copy privately to a Mac. From the repository root run

   ```sh
   python3 scripts/check_tunnel_signing.py --ipa "/path/to/signed-test.ipa"
   ```

   The script works locally. It unpacks the payload and extracts public signing
   certificates in temporary directories, then removes them. Output contains
   fixed decisions only. Keep the IPA, profiles and certificates private. No
   private key, password or device ID is required.
3. If the signer only installs, skip the export and run the
   [on-phone test](PHONE-CONNECTIONS.md#check-on-your-phone). Record whether
   iOS saves the configuration, the provider answers this attempt and the
   connection starts. The optional app group receipt can precede a settings failure.
   The live challenge response can still work if that group is unavailable.

## Read the result

- `one_packet_tunnel_provider` expects exactly one packet-tunnel extension.
  `provider_matches_host` checks that its bundle ID is the signed app’s bundle
  ID plus `.tunnelcheck`. A missing provider can mean the wrong input build or
  a signer that stripped the extension. Compare the original and signed files.
- `packet_tunnel_checks_passed` requires local signature verification on both
  bundles, matching signer and team, matching bundle and profile IDs, unexpired
  embedded profiles that list each signing certificate, and explicit
  `packet-tunnel-provider` in both sets of signed claims and profile permissions.
  Inspect `host` and `provider` separately. A false `signed_claims.packet_tunnel`
  means the claim is missing. A false `profile_allowlist.packet_tunnel` means the
  profile lacks the explicit grant. Personal VPN covers a different API.
- `receipt_group_checks_passed` checks the exact shared App Group used for the
  launch receipt in both signatures and profiles. A signer can change this group
  independently of packet-tunnel permission.

In `--ipa` mode exit code 0 means both checks passed, 1 means a mismatch was
found and 2 means full inspection was unavailable. Without macOS signing tools
the script reports only package structure and profile presence. An absent
result is unknown. The [single-bundle and profile commands](BUILD108-TRANSPORT-SIGNING.md)
remain available on macOS.

These checks cannot establish Apple’s trust decision, device eligibility,
installation, provider launch or a working developer connection. The
one-minute test sends no developer traffic. Keep the existing connection
method available.

## Repeat the simulator diagnostic

Run the GitHub Actions workflow in `.github/workflows/check-development-tunnel.yml`
with `simulator_probe` enabled. The optional `probe_ios26` input switches to the
older Xcode image. This test builds a simulator-only host with the real bundle
lookup, entitlements and provider. It uses a fresh simulator that is deleted
after the experiment. No certificate, pairing file or location is needed.

Read the job summary and `vpn-simulator-evidence` artifact. A completed
diagnostic can report an OS error. Only `RESULT provider-verified` indicates
that a connected provider answered a fresh challenge for the requested mode.
That result would still leave iPhone signing and service reachability untested.

The separate `local_packets` job verifies the Swift packet handler with an
in-memory TCP stack. The [phone checklist](PHONE-CONNECTIONS.md) covers the
tests that require a real phone.
