#!/bin/bash
set -euo pipefail
app=.build/vpn-probe/Build/Products/Debug-iphonesimulator/ElsepinVPNProbe.app
id=com.n3mostudio.elsepin.validation.vpn
udid="$VALIDATION_SIMULATOR"
out=.build/vpn-evidence
mkdir -p "$out"
xcodebuild -version | tee "$out/toolchain.txt"
echo "$VALIDATION_SIMULATOR_RUNTIME" | tee -a "$out/toolchain.txt"
for bundle in "$app" "$app/PlugIns/ElsepinTunnelCheckProvider.appex"; do
  test -d "$bundle"
  name=$(basename "$bundle")
  codesign --verify "$bundle"
  codesign -d --entitlements :- "$bundle" > "$out/$name.plist"
  echo "$name" | tee -a "$out/entitlements.txt"
  python3 - "$out/$name.plist" "$bundle/${name%.*}" <<'PY' | tee -a "$out/entitlements.txt"
from pathlib import Path
import plistlib, subprocess, sys
key = "com.apple.developer.networking.networkextension"
blob = Path(sys.argv[1]).read_bytes()
try:
    auth = plistlib.loads(blob).get(key, []) if blob else []
    print("Ad hoc signature requests packet tunnel:", "packet-tunnel-provider" in auth)
except (ValueError, plistlib.InvalidFileException):
    print("No readable entitlement plist in the ad hoc signature")
files = [Path(sys.argv[2]), *Path(sys.argv[2]).parent.glob("*.debug.dylib")]
for binary in files:
    section = subprocess.check_output(["otool", "-s", "__TEXT", "__entitlements", binary], text=True)
    # otool renders raw bytes on x86 and little-endian words on arm64.
    words = [bytes.fromhex(token) for line in section.splitlines() if line.startswith("0000")
             for token in line.split()[1:]]
    if words:
        data = b"".join(word[::-1] for word in words)
        if b"<plist" not in data:
            data = b"".join(words)
        print("Simulator Mach-O requests packet tunnel:", b"packet-tunnel-provider" in data)
PY
done
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" "$id" --probe-disposable-simulator
path=$(xcrun simctl get_app_container "$udid" "$id" data)/Documents/probe.txt
for i in {1..75}; do
  if [[ -f "$path" ]] && grep -q '^RESULT ' "$path"; then break; fi
  sleep 1
done
sleep 2
xcrun simctl io "$udid" screenshot "$out/activation.png" || true
test -s "$path"
cp "$path" "$out/result.txt"
{
  echo "### Network Extension test on a disposable iOS simulator"
  echo '~~~'
  cat "$out"/{toolchain,entitlements,result}.txt
  echo '~~~'
  echo "Only provider-verified proves activation. This cannot validate an iPhone signing profile, pairing or location updates."
} | tee -a "$GITHUB_STEP_SUMMARY"
grep -q '^RESULT ' "$path" || { echo "::error::No response. Check the screenshot for system consent."; exit 1; }
if grep -q '^RESULT blocked at ' "$path"; then
  echo "::warning::iOS did not authorize or complete VPN setup. See exact stage and error above."
else
  grep -q '^RESULT provider-verified$' "$path"
fi
