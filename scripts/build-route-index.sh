#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"
command -v cargo >/dev/null || { echo 'Rust/rustup is required to build the route index.' >&2; exit 1; }
platform="${PLATFORM_NAME:-${1:-}}"
case "$platform" in
  iphoneos|iphonesimulator|macosx) ;;
  *) echo 'Expected iphoneos, iphonesimulator or macosx.' >&2; exit 1 ;;
esac
export CARGO_TARGET_DIR="$root/.build/route-index-cargo"
export IPHONEOS_DEPLOYMENT_TARGET=18.0
export SDKROOT="$(xcrun --sdk "$platform" --show-sdk-path)"
cd "$root/Vendor/RouteIndex"
# Let rustup install the pinned toolchain before requesting extra targets.
cargo +1.100.0 --version
libraries=()
for arch in ${ARCHS:-$(uname -m)}; do
  case "$platform:$arch" in
    iphoneos:arm64) target=aarch64-apple-ios ;;
    iphonesimulator:arm64) target=aarch64-apple-ios-sim ;;
    iphonesimulator:x86_64) target=x86_64-apple-ios ;;
    macosx:arm64) target=aarch64-apple-darwin ;;
    macosx:x86_64) target=x86_64-apple-darwin ;;
    *) echo "Unsupported Rust route-index architecture: $platform/$arch" >&2; exit 1 ;;
  esac
  rustup target add --toolchain 1.100.0 "$target"
  cargo +1.100.0 build --locked --release --target "$target"
  libraries+=("$CARGO_TARGET_DIR/$target/release/libelsepin_route_index.a")
done
output="${BUILT_PRODUCTS_DIR:-$root/Vendor/RouteIndex/lib/$platform}"
mkdir -p "$output"
temporary="$(mktemp "$output/libelsepin_route_index.XXXXXX")"
trap 'rm -f "$temporary"' EXIT
xcrun lipo -create "${libraries[@]}" -output "$temporary"
mv -f "$temporary" "$output/libelsepin_route_index.a"
echo "Built Rust route index for $platform."
