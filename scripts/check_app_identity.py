#!/usr/bin/env python3
"""Verify app, extension and widgets retain Elsepin's existing install identities."""
from pathlib import Path
import json
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]
APP_ID = 'com.n3mostudio.shift'
GROUP = 'group.' + APP_ID


def project_values(project, key):
    return re.findall(rf'^ +{key}: *"?([^\s"]+)"?$', project, re.MULTILINE)


def check():
    project = (ROOT / 'project.yml').read_text(encoding='utf-8')
    inventory = json.loads((ROOT / 'Brand/product.json').read_text(encoding='utf-8'))
    ids = project_values(project, 'PRODUCT_BUNDLE_IDENTIFIER')
    assert ids == [APP_ID, APP_ID + '.activity', APP_ID + '.share'], 'App and extension bundle IDs must match Shift'
    assert re.search(r'^name: Elsepin$', project, re.MULTILINE), 'Production project must be named Elsepin'
    assert project_values(project, 'PRODUCT_NAME') == ['Elsepin', 'ElsepinActivity', 'ElsepinShare'], 'Production target products must match Elsepin'
    assert project_values(project, 'MARKETING_VERSION') == [inventory['version']] * 3, 'App and extension versions must match Brand/product.json'
    assert project_values(project, 'CURRENT_PROJECT_VERSION') == [str(inventory['build'])] * 3, 'App and extension builds must match Brand/product.json'
    assert project_values(project, 'SHIFT_RELEASE_CHANNEL') == [inventory['releaseChannel']], 'Release channel must match Brand/product.json'
    assert inventory['name'] == 'Elsepin'
    compatibility = inventory['compatibility']
    assert (compatibility['bundleIdentifier'], compatibility['extensionIdentifier'], compatibility['shareExtensionIdentifier'], compatibility['appGroup']) == (*ids, GROUP)
    # Both production extensions use the same App Group entitlement file.
    host = 'Elsepin/Resources/Elsepin.entitlements'
    extension = 'ElsepinActivity/ElsepinActivity.entitlements'
    if project_values(project, 'CODE_SIGN_ENTITLEMENTS') != [host, extension, extension]:
        raise ValueError('Unexpected production CODE_SIGN_ENTITLEMENTS in project.yml')
    for path in (host, extension):
        entitlements = plistlib.loads((ROOT / path).read_bytes())
        if entitlements.get('get-task-allow', False) is not False:
            raise ValueError(f'{path} must not enable get-task-allow in production')
        if entitlements.get('com.apple.security.application-groups') != [GROUP]:
            raise ValueError(f'{path} must contain the shared App Group {GROUP}')
    widget_source = (ROOT / 'Shared/SharedMapInbox.swift').read_text(encoding='utf-8')
    assert f'static let group = "{GROUP}"' in widget_source, 'Widget group does not match signing entitlements'
    info = plistlib.loads((ROOT / 'Elsepin/Resources/Info.plist').read_bytes())
    schemes = [scheme for item in info['CFBundleURLTypes'] for scheme in item['CFBundleURLSchemes']]
    assert schemes == ['shift'], 'Shift must not claim the upstream locus URL scheme'
    assert schemes == [compatibility['urlScheme']]
    for plist_path, display_name in [('Elsepin/Resources/Info.plist', 'Elsepin'),
                                     ('ElsepinActivity/Info.plist', 'Elsepin Session'),
                                     ('ElsepinShare/Info.plist', 'Elsepin')]:
        info = plistlib.loads((ROOT / plist_path).read_bytes())
        assert info['CFBundleDisplayName'] == display_name, plist_path
        assert info['CFBundleShortVersionString'] == '$(MARKETING_VERSION)', plist_path
        assert info['CFBundleVersion'] == '$(CURRENT_PROJECT_VERSION)', plist_path
    print(f"Verified Elsepin {inventory['version']} ({inventory['build']}) and compatible app/extension identities.")


if __name__ == '__main__':
    check()
