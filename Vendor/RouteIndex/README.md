# Elsepin route index

This is the app's immutable route geometry index, derived without algorithm
changes from the Elsepin benchmark at commit d5873955. It uses the repository's
MIT license. The static library also contains a local connection helper built with BoringTun. Rust 1.100.0 is pinned
in rust-toolchain.toml, and Cargo.lock is committed.

The Xcode prebuild phase calls scripts/build-route-index.sh to compile the requested
Apple architectures and link the archive into the app. It runs every build so an
architecture change cannot reuse stale slices; Cargo performs incremental work.
The Live Activity extension does not link this library. Rust/rustup must be installed.

Shared/RouteGeometry.swift owns each handle until its final retained reader exits.
Supported routes default to Rust. Construction failure or more than 100,000 cleaned
vertices uses the original Swift index. Query errors use an allocation-free Swift
scan; a valid no-match remains nil. Both paths reject nonfinite cursors/ranges.
PlannedRouteGeometry keeps coalesced construction off the main actor and shares the
result across route copies. MapKit screen refinement is unchanged.

scripts/route-index-app-check/main.swift exercises the production adapter, explicit
Swift backend, fallback scan, C statuses, boundaries, ownership and concurrent reads.
Native UI validation additionally checks the active route's shared Rust cache. These
checks do not measure physical-phone battery life or pairing success.

## Offline speed-limit matching

`Shared/RoadSpeedLimits.swift` validates the local map and samples the selected
route. The host app calls `ep_road_match` with the records from one map cell
and up to 64 consecutive queries. Rust uses two bit-mask tables to reject
distant roads before testing heading, direction, position and ambiguity.
The tables and output are bounded stack storage. No bytes are retained after
the call. The same unmodified 12-byte records work with the Swift fallback.

An FFI error retries the match in Swift. A valid unknown limit stays unknown.
Explicit backend selection in `Tests/RoadSpeedBenchmarkTests.swift` disables
that retry so parity and timing runs always measure the requested engine.
Use `cargo test --locked --release --manifest-path Vendor/RouteIndex/Cargo.toml`
for the native ABI, high-latitude, conflict and randomized mask checks.

## Local WireGuard helper

The route index and the phone helper share one static archive. The helper
in `src/phone_link.rs` is activated only for the selected WireGuard profile.
It accepts an authenticated client on loopback for one local TCP service.
If Elsepin restarts while the VPN still holds an old session, the helper
discards the stale ciphertext. A matching receiver index can trigger a
rate-limited WireGuard handshake on loopback. Only a successful key exchange
allows new traffic, and TCP must retransmit the original request. Changing
either profile key retires the running peer. The app bundles third-party
notices in `Elsepin/Resources/OpenSourceNotices.txt`.

To check interoperability on Linux, run the following from the repository
root with rustup, Swift 6, Go 1.23.1 or later and a C compiler. The test creates four
ephemeral peer pairs and checks twelve 32 KiB round trips per pair. Each
client changes UDP sockets, stays up through a helper restart, and cycles
its VPN connection. The test also checks that replacing the server key
blocks the old profile. Only the test client needs Go. No system VPN,
pairing file or iPhone is involved.

```sh
export CARGO_TARGET_DIR="$PWD/.build/phone-link-check"
cargo test --manifest-path Vendor/RouteIndex/Cargo.toml --locked
cargo build --manifest-path Vendor/RouteIndex/Cargo.toml --release --locked
swiftc Shared/SetupReadiness.swift scripts/phone-link-check/profile/main.swift -o "$CARGO_TARGET_DIR/check-profile"
# Force a relink when the external Rust archive changes.
(cd scripts/phone-link-check && go run -mod=readonly -ldflags="-buildid=$(date +%s)" .)
```

This exercises synthetic traffic. Check the WireGuard import, tunnel,
pairing and clear acknowledgement on a physical iPhone before release.
