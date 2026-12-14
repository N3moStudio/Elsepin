"""Generate a disposable simulator-only project; never alter the device spec/engine."""
import json
import os
from pathlib import Path
import subprocess
import yaml
from validation_sdk_compatibility import compatibility_sources
from validation_marker_probe import marker_probe_enabled, marker_probe_sources

ROOT = Path(__file__).resolve().parents[1]
spec = yaml.safe_load((ROOT / "project.yml").read_text(encoding="utf-8"))
spec["name"] = "ElsepinValidation"
app = spec["targets"]["Elsepin"]
sdk_major = int(subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version'], text=True).split('.')[0])
compatibility_excludes, compatibility_files = compatibility_sources(ROOT, sdk_major)
probe_enabled = marker_probe_enabled(os.environ)
probe_excludes, probe_files = marker_probe_sources(ROOT, enabled=probe_enabled)
excluded = ["App/ElsepinApp.swift", "Engine/LocationEngine.swift", "Engine/PairingStore.swift",
            "Engine/PairOnDeviceService.swift", "Support/PlaceSearchRequest.swift",
            "Support/PlaceSearchCompleter.swift"]
app["sources"][0]["excludes"] += excluded + compatibility_excludes + probe_excludes
app["sources"] = [s for s in app["sources"] if not s["path"].startswith("Vendor/")]
support = {"path": "Validation/Support"}
if not probe_enabled:
    support["excludes"] = ["ValidationMarkerPickerProbe.swift"]
app["sources"] += [support, {"path": ".build/validation/EngineTypes.swift"}]
app["sources"] += compatibility_files + probe_files
# Exercise the actual extension card with an NSItemProvider on the simulator.
app["sources"].append({"path": "ElsepinShare/MapShareCard.swift"})
base = app["settings"]["base"]
for key in list(base):
    if key.startswith(("OTHER_LDFLAGS", "LIBRARY_SEARCH_PATHS", "SWIFT_INCLUDE_PATHS", "HEADER_SEARCH_PATHS")):
        del base[key]
base.update(PRODUCT_BUNDLE_IDENTIFIER="com.n3mostudio.elsepin.validation", PRODUCT_NAME="ElsepinValidation",
            CODE_SIGN_ENTITLEMENTS="", SWIFT_ACTIVE_COMPILATION_CONDITIONS="$(inherited) ELSEPIN_UI_TESTING ELSEPIN_REQUIRE_RUST",
            SUPPORTED_PLATFORMS="iphonesimulator", SUPPORTS_MACCATALYST=False)
if os.environ.get("VALIDATE_WIREGUARD_PROFILE") == "true":
    # Scope the synthetic Keychain group to the disposable simulator app.
    base["CODE_SIGN_ENTITLEMENTS"] = "Validation/SimulatorProfile.entitlements"
tunnel_controls = os.environ.get("ELSEPIN_VALIDATE_TUNNEL_CONTROLS") == "1"
if tunnel_controls:
    app["sources"] += [{"path": "DevelopmentTunnelCheck/Host"}, {"path": "DevelopmentTunnelCheck/Shared"}]
    base["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] += " ELSEPIN_TUNNEL_SIGNING_CHECK"

# Keep the device-only connection engine stubbed, but run actual production
# geometry through its independently built simulator Rust archive.
base.update(SWIFT_INCLUDE_PATHS="$(PROJECT_DIR)/Vendor/RouteIndex/include",
            HEADER_SEARCH_PATHS="$(PROJECT_DIR)/Vendor/RouteIndex/include",
            LIBRARY_SEARCH_PATHS="$(BUILT_PRODUCTS_DIR)",
            OTHER_LDFLAGS=["$(inherited)", "-lelsepin_route_index"])
extension = spec["targets"]["ElsepinActivity"]["settings"]["base"]
extension.update(PRODUCT_BUNDLE_IDENTIFIER="com.n3mostudio.elsepin.validation.activity", CODE_SIGN_ENTITLEMENTS="")
share = spec["targets"]["ElsepinShare"]["settings"]["base"]
share.update(PRODUCT_BUNDLE_IDENTIFIER="com.n3mostudio.elsepin.validation.share", CODE_SIGN_ENTITLEMENTS="")
if os.environ.get("VALIDATE_HOME_WIDGET") == "true":
    # All three processes on a disposable simulator need the same App Group.
    for settings in [base, extension, share]:
        settings["CODE_SIGN_ENTITLEMENTS"] = "ElsepinActivity/ElsepinActivity.entitlements"
spec["targets"]["ElsepinValidationUITests"] = {
    "type": "bundle.ui-testing", "platform": "iOS", "sources": ["Validation/UITests"],
    "dependencies": [{"target": "Elsepin"}],
    "settings": {"base": {"PRODUCT_BUNDLE_IDENTIFIER": "com.n3mostudio.elsepin.validation.tests",
                            "GENERATE_INFOPLIST_FILE": True, "TEST_TARGET_NAME": "Elsepin"}}
}
if tunnel_controls:
    spec["targets"]["ElsepinValidationUITests"]["settings"]["base"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = (
        "$(inherited) ELSEPIN_TUNNEL_SIGNING_CHECK"
    )
# Use Release without a debugger for performance measurements. This changes only
# the disposable validation project, not project.yml or the production scheme.
# Request automatic screenshots instead of continuous video. Explicit captures,
# automatic failure screenshots and failure diagnostics retain their defaults.
# Compare performance only with runs using the same capture configuration.
app.pop("scheme", None)
spec.setdefault("schemes", {})["Elsepin"] = {
    "build": {"targets": {"Elsepin": "all", "ElsepinValidationUITests": "test"}},
    "run": {"config": "Release", "debugEnabled": False},
    "test": {"config": "Release", "debugEnabled": False, "gatherCoverageData": False,
             "preferredScreenCaptureFormat": "screenshots",
             "targets": ["ElsepinValidationUITests"]},
}
# Reuse the unmodified engine's public error/cancellation declarations. None of
# its FFI implementation or imports are linked into the simulator executable.
engine = (ROOT / "Elsepin/Engine/LocationEngine.swift").read_text(encoding="utf-8")
types = engine[:engine.index("/// Thin Swift wrapper")].replace("import idevice\n", "")
generated = ROOT / ".build/validation"
generated.mkdir(parents=True, exist_ok=True)
(generated / "EngineTypes.swift").write_text(types, encoding="utf-8")
(ROOT / "project.validation.json").write_text(json.dumps(spec, indent=2), encoding="utf-8")
print("Generated simulator-only project. Production project and location engine unchanged.")
