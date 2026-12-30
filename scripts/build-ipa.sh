#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/package_helpers.py --check
python3 scripts/check_appearance.py
command -v xcodebuild >/dev/null || { echo "Xcode on macOS is required." >&2; exit 1; }
command -v xcodegen >/dev/null || { echo "Install XcodeGen first: brew install xcodegen" >&2; exit 1; }
project=Elsepin
host_entitlements=Elsepin/Resources/Elsepin.entitlements
if [[ "${ELSEPIN_LOCAL_EXTENSION:-false}" == true ]]; then
  project=ElsepinTunnelCheck
  host_entitlements=DevelopmentTunnelCheck/Host.entitlements
  xcodegen generate --spec project.tunnel-check.yml
else
  xcodegen generate
fi
python3 scripts/check_app_identity.py
python3 scripts/check_appearance.py --project "$project.xcodeproj/project.pbxproj"
if pgrep -lx xcodebuild; then
  echo "Another Xcode build is active; retry after it finishes." >&2
  exit 1
else
  inventory_status=$?
  test "$inventory_status" -eq 1 || { echo "Could not inspect active Xcode builds." >&2; exit "$inventory_status"; }
fi
xcodebuild -project "$project.xcodeproj" -scheme Elsepin -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
app="build/DerivedData/Build/Products/Release-iphoneos/Elsepin.app"
test -d "$app/PlugIns/ElsepinActivity.appex" || { echo "Live Activity extension missing; refusing incomplete IPA." >&2; exit 1; }
python3 scripts/check_widget_install.py "$app/PlugIns/ElsepinActivity.appex"
/usr/libexec/PlistBuddy -c 'Print :NSSupportsLiveActivities' "$app/Info.plist" | /usr/bin/grep -qx true
python3 scripts/check-route-index-link.py "$app/Elsepin"
test -s "$app/OpenSourceNotices.txt" || { echo "License notices missing; refusing incomplete IPA." >&2; exit 1; }
test -s "$app/Elsepin-Windows-Helper.zip" || { echo "Windows helper missing; refusing incomplete IPA." >&2; exit 1; }
test -s "$app/Elsepin-FindMy-Cloud.zip" || { echo "Cloud helper missing; refusing incomplete IPA." >&2; exit 1; }
share="$app/PlugIns/ElsepinShare.appex"
test -x "$share/ElsepinShare"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$share/Info.plist")" = com.apple.share-services
codesign --force --sign - --generate-entitlement-der --entitlements ElsepinActivity/ElsepinActivity.entitlements "$share"
provider="$app/PlugIns/ElsepinTunnelCheckProvider.appex"
if [[ "${ELSEPIN_LOCAL_EXTENSION:-false}" == true ]]; then
  test -x "$provider/ElsepinTunnelCheckProvider"
  test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$provider/Info.plist")" = "com.apple.networkextension.packet-tunnel"
  codesign --force --sign - --generate-entitlement-der --entitlements DevelopmentTunnelCheck/Provider.entitlements "$provider"
else
  test ! -d "$provider"
fi
# Preserve requested groups in ad-hoc signatures so SideStore can provision
# and rewrite them. These are placeholders, not distributable Apple signatures.
codesign --force --sign - --generate-entitlement-der \
  --entitlements ElsepinActivity/ElsepinActivity.entitlements "$app/PlugIns/ElsepinActivity.appex"
codesign --force --sign - --generate-entitlement-der \
  --entitlements "$host_entitlements" "$app"
codesign --verify --deep --strict "$app"
if [[ "${ELSEPIN_LOCAL_EXTENSION:-false}" == true ]]; then
  for bundle in "$app" "$provider"; do
    codesign -d --entitlements :- "$bundle" 2>/dev/null | python3 -c 'import plistlib,sys; assert "packet-tunnel-provider" in plistlib.loads(sys.stdin.buffer.read())["com.apple.developer.networking.networkextension"]'
  done
fi
stage="$(mktemp -d "$PWD/build/package.XXXXXX")"
mkdir -p "$stage/Payload"
ditto "$app" "$stage/Payload/Elsepin.app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "Invalid app version for IPA filename: $version" >&2; exit 1; }
output="$PWD/build/Elsepin $version.ipa"
if [ -f "$output" ]; then rm "$output"; fi
(cd "$stage" && /usr/bin/zip -qry "$output" Payload)
python3 scripts/check_ipa_appearance.py "$output"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  printf 'ipa_path=%s\n' "$output" >> "$GITHUB_OUTPUT"
fi
echo "Created $output (ad-hoc placeholders; SideStore must sign it for your device)."
