# Build Elsepin

Updated 29 December 2026. Read [PROJECT_STATUS.md](../PROJECT_STATUS.md) and
[current work](CURRENT-WORK.md) before starting. App source and releases share the N3mo Studio repository (ID 1435164582).
Older notes and CI runs refer to the original repository. To skip the website
archive when cloning for development, run the following with the current GitHub
clone URL.

```sh
git clone --filter=blob:none --no-checkout https://github.com/N3moStudio/Elsepin.git Elsepin
cd Elsepin
git sparse-checkout set --no-cone '/*' '!/website/'
git checkout main
```

## Focused simulator checks

For a scoped simulator check use **Validate Elsepin (no IPA)** with `ui_focus=selected-ui` and a nonempty comma-separated list of `Class/testMethod` entries in `ui_test`. This mode runs the named UI methods once. Use `swift_test` for one or more exact Swift methods, separated by commas. Put related Swift methods in the same job so they share one compile. Inspect the first failure and screenshots before a recheck. Leave `validate_device` off for this narrow path. Full validation and other presets retain their existing coverage.

Group compatible checks into one dispatch so they share the compile and simulator startup. Keep each Home Screen installation on a fresh simulator. Run timing probes separately from checks that change device state. Use the same model, runtime and configuration when comparing measurements. Before dispatch, run this check locally with the same selectors.

```sh
python3 scripts/screen_audit.py --selected-ui="$UI_TEST" --swift-test="$SWIFT_TEST"
```

Omit the Swift argument when unused. For focused runs without device validation, the Mac uploads the simulator evidence before it runs the selected Swift methods. The Swift step still runs if a UI check fails. Its 20-minute limit includes package compilation. A timeout or failure in either part keeps the run red. The Swift package runs in Debug, including when the simulator uses a Release app. Each requested Swift method must start and pass once in the Mac log, even with full device validation. A focused Swift run also rejects extra methods or a different final test count. Run the cache timing benchmark separately with `swift test -c release --filter PlaceSearchCacheTests/testReleaseKeyConstructionAndFullCacheLookupLatency`.

The Linux check confirms that the requested test names are valid. Wait for the simulator job to see iOS results. The summary separates the approximate wait for a Mac, setup time and durations reported by XCTest. A single retry list contains only the methods still missing a clean pass. Diagnose those first. If the requested and recorded selections differ, review the log before choosing a recheck.

Run the public setup checklist and public Development tunnel settings checks separately from the built-in tunnel fixtures. Those fixtures compile a different set of controls. The assigned Mac checks the chosen runtime before simulator creation, even when the version was left blank. Focused backup checks only warm Files for tests that can open it. The settings round trip also runs an export observer to verify the exact file.

Add `--runtime=26.5` when requesting that exact runtime. The two on-device pairing checks require iOS 27. A short Linux job repeats the selection check before requesting a simulator or an optional device build. A focused UI pass requires exactly one start and one pass per requested method. Preserve every attempt, screenshot and missing capture. A startup retry is limited to a recognized failure before any test starts. Focused runs use the pinned upstream XcodeGen archive and verify its SHA-256 before extraction. The build log includes the Xcode timing summary.

## Build 131

The default branch is `main`. Run **Source checks** for repository checks.

For the native app, choose **Validate Elsepin (no IPA)**. To check LocalDevVPN,
use **single** with **ElsepinFlowUITests/testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress**
and turn on the device build. Run `swift test --filter LocalVPNRouteTests` for
both tunnel address layouts. See the [phone checks](PHONE-131.md).

## Build 128

The regular app package contains ElsepinActivity and ElsepinShare. Generate
the project with XcodeGen before compiling. The native validation workflow
accepts the phone-polish and phone-regression-127 selections. The first
uses an isolated, ad-hoc signed simulator host for shared storage. See
[the phone guide](PHONE-128.md) for checks after provisioning.

## Historical builds 108 and 107

Source b26d359959ce7f2adda74527772d6568a53241ad passed
[native run 47190522031](history/runs-2026-12.md#run-47190522031):
production app/Live Activity extension, portable checks, Rust host/simulator checks,
and all 16 UI cases. See [verification and measurements](RUST-APP-VERIFICATION-107.md).
The previous packaged app and extension are 2.6.1 (107). Package run 47231181809 passed, local receipt was
verified, and temporary ciphertext was deleted. The current source candidate sets 2.6.1 (108) in both targets.

For build 108, the delivery controls bind an exact source commit to a successful
run of both the production and iOS 26.2 functional jobs on
`codex/build108-phone-feedback`. The encrypted pickup branch is
`codex/build108-encrypted-delivery`. It checks the app and extension identities,
embedded helper bytes, and production Rust exports before sealing the IPA.
Verify the local decrypted IPA and receipt before deleting its one temporary
ciphertext artifact. The previous 107 delivery is recorded on
`codex/delivery-closeout-107`. Preserve the verified local 107 IPA.

Every newly packaged code revision needs a higher CURRENT_PROJECT_VERSION in all
targets. An exact-source retry may retain its candidate number. Verify the actual
IPA metadata before any separately authorized release; see AGENTS.md.

## Local Mac build

Use Xcode 27.2 and XcodeGen for the current production candidate. project.yml is
authoritative; regenerate Elsepin.xcodeproj after configuration/source changes.
The native workflow compares generation with the tracked project. Run `xcodegen generate` and include the regenerated project when changing the spec or source membership.

```sh
brew install xcodegen
swift test
python3 -m unittest discover -s scripts/tests -v
python3 scripts/check_app_identity.py
python3 scripts/check_appearance.py
python3 scripts/package_helpers.py --check
bash scripts/build-ipa.sh
python3 scripts/check-route-index-link.py build/DerivedData/Build/Products/Release-iphoneos/Elsepin.app/Elsepin
```

Before signing, `scripts/build-ipa.sh` checks all five widget types in the
Release extension. It also checks that the app and extension both declare
the entity and query for each saved selection. Test the installed widget
separately to confirm that iOS delivers the selection and both targets can
open their shared container after signing.

Install rustup before the native build. The Xcode prebuild phase uses pinned Rust
1.100.0 and scripts/build-route-index.sh to compile Vendor/RouteIndex for the requested
Apple platform/architectures. Generated archives belong in build output, not Git.
Cargo caches intermediate work. Production requires the real C module and cannot
silently build a Swift-only route-index configuration.

The output is named for the marketing version, such as build/Elsepin 2.7.1.ipa.
The packaging script checks both extensions, required resources, appearance
and ad-hoc signatures. The owner’s signing tool must sign the app and both
extensions for the intended device. No Apple signing credentials are included. Keep diagnostic files outside the delivery folder and preserve prior
packages until the replacement is fully verified.

The route-index crate is distinct from Vendor/idevice, the existing prebuilt device
engine. This work does not claim an exact source rebuild of that vendor binary.
Retain all required third-party notices.

## Native and helper checks

The main validation workflow is `.github/workflows/validate-native.yml`.
It compiles production using Xcode 27.2 and runs the isolated iOS 26.2 validation app
with Xcode 26.3. The validation app exercises the real Rust route geometry while
stubbing device connectivity. Neither portable nor simulator tests establish actual
pairing, physical-device battery life, real sessions or Files-provider acceptance.
See [native validation](NATIVE-VALIDATION.md) and the current verification record.

For helper changes, use an isolated Python environment:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r CloudFindMy/requirements.txt
.venv/bin/python -m unittest discover -s Companion -p 'test_*.py' -v
.venv/bin/python -m unittest discover -s CloudFindMy -p 'test_*.py' -v
```

On Windows use the environment's Scripts/python.exe instead. Regenerate bundled
downloads with scripts/package_helpers.py only after helper source/docs change,
then check their integrity again. Preserve existing real credentials and data.

## Compatibility and release boundaries

App sources remain under Elsepin/, widgets/Live Activities under ElsepinActivity/,
portable models/tests under Shared/ and Tests/, and optional helpers under Companion/
and CloudFindMy/. The app bundle ID is com.n3mostudio.shift, with extensions
com.n3mostudio.shift.activity and com.n3mostudio.shift.share. All three
use group.com.n3mostudio.shift. Existing
defaults, Keychain, backup and internal Shift compatibility identifiers remain valid.
Do not rename them merely to match visible Elsepin branding.

Official release publication is a separate authorized step after device acceptance.
Historical native/package results remain in [build history](BUILD-HISTORY.md);
they do not establish current account quota, signing or runner availability.
Preserve existing remotes, do not enable paid billing, and do not retry unchanged
quota restrictions. Follow the latest handoff rather than an obsolete build number.
