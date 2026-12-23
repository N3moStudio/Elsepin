"""Select entitlements for the disposable simulator targets only."""
from pathlib import Path
import plistlib


def simulator_entitlements(root: Path, *, keychain: bool, widgets: bool):
    host = "Validation/SimulatorProfile.entitlements" if keychain else ""
    extension = "ElsepinActivity/ElsepinActivity.entitlements" if widgets else ""
    if not host or not extension:
        return host or extension, extension

    # Xcode takes one CODE_SIGN_ENTITLEMENTS file per target. Keep the
    # disposable app identity and give only the shared container to extensions.
    profile = plistlib.loads((root / host).read_bytes())
    groups = plistlib.loads((root / extension).read_bytes())["com.apple.security.application-groups"]
    profile["com.apple.security.application-groups"] = groups
    output = root / ".build/validation/SimulatorProfileWithWidgets.entitlements"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(plistlib.dumps(profile))
    return str(output.relative_to(root)), extension
