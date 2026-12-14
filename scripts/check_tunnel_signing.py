#!/usr/bin/env python3
"""Inspect local iOS VPN provisioning without printing signing or device identity."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
from tempfile import TemporaryDirectory
import zipfile

NETWORK_EXTENSION = 'com.apple.developer.networking.networkextension'
PERSONAL_VPN = 'com.apple.developer.networking.vpn.api'
APPLICATION_ID = 'application-identifier'
TEAM_ID = 'com.apple.developer.team-identifier'
APP_GROUPS = 'com.apple.security.application-groups'
PROVIDER_POINT = 'com.apple.networkextension.packet-tunnel'
# These must match DevelopmentTunnelCheck/Shared/SigningCheckReceipt.swift.
PROVIDER_SUFFIX = '.tunnelcheck'
RECEIPT_GROUP = 'group.com.n3mostudio.shift'
CODESIGN = '/usr/bin/codesign'
SECURITY = '/usr/bin/security'


def run_tool(command):
    # Both streams can contain identifying values. Keep them in memory and
    # report only decisions, including when the tool or parser fails.
    return subprocess.run(command, capture_output=True, check=True, timeout=15).stdout


def read_tool_plist(command):
    payload = plistlib.loads(run_tool(command))
    if not isinstance(payload, dict):
        raise ValueError('Expected a property list dictionary')
    return payload


def contains(values, value):
    return (isinstance(values, list) and all(isinstance(item, str) for item in values)
            and value in values)


def capabilities(entitlements):
    return {
        'packet_tunnel': contains(entitlements.get(NETWORK_EXTENSION), 'packet-tunnel-provider'),
        'personal_vpn': contains(entitlements.get(PERSONAL_VPN), 'allow-vpn'),
    }


def profile_matches_signature(profile, signed):
    allowed = profile.get(APPLICATION_ID)
    identifier = signed.get(APPLICATION_ID)
    if not isinstance(allowed, str) or not isinstance(identifier, str) or '*' in identifier:
        return False
    if allowed.endswith('.*') and allowed.count('*') == 1:
        prefix = allowed[:-1]
        return identifier.startswith(prefix) and len(identifier) > len(prefix)
    return '*' not in allowed and allowed == identifier


def read_info(bundle):
    with (bundle / 'Info.plist').open('rb') as file:
        return plistlib.load(file)


def is_provider(info):
    return info.get('NSExtension', {}).get('NSExtensionPointIdentifier') == PROVIDER_POINT


def inspect_signature(bundle, decisions):
    run_tool([CODESIGN, '--verify', '--strict', str(bundle)])
    decisions['local_code_signature_valid'] = True
    signed = read_tool_plist([CODESIGN, '--display', '--entitlements', '-', '--xml', str(bundle)])
    decisions['signed_claims'] = capabilities(signed)
    return signed


def inspect_profile(profile_path, signed, decisions):
    payload = read_tool_plist([SECURITY, 'cms', '-D', '-i', str(profile_path)])
    profile = payload.get('Entitlements')
    if not isinstance(profile, dict):
        raise ValueError('Expected a profile with entitlements')
    expiry = payload.get('ExpirationDate')
    if isinstance(expiry, datetime) and expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=timezone.utc)
    decisions['profile_unexpired'] = isinstance(expiry, datetime) and expiry > datetime.now(timezone.utc)
    decisions['profile_allowlist'] = capabilities(profile)
    if signed is not None:
        decisions['profile_matches_signed_app_id'] = profile_matches_signature(profile, signed)
    return payload


def inspect(bundle=None, profile_path=None):
    decisions = {}
    signed = None
    if bundle is not None:
        signed = inspect_signature(bundle, decisions)
        decisions['packet_tunnel_extension_point'] = is_provider(read_info(bundle))
        if profile_path is None:
            embedded = bundle / 'embedded.mobileprovision'
            if embedded.is_file():
                profile_path = embedded

    decisions['profile_inspected'] = profile_path is not None
    if profile_path is not None:
        inspect_profile(profile_path, signed, decisions)
    return decisions


def extract_payload(ipa, root):
    # Work in a private directory, preserving the executable bit for codesign.
    # Reject ambiguous paths, duplicate files, links and oversized archives.
    size = 0
    with zipfile.ZipFile(ipa) as archive:
        for entry in archive.infolist():
            if not entry.filename.startswith('Payload/'):
                continue
            size += entry.file_size
            parts = entry.filename.removesuffix('/').split('/')
            mode = entry.external_attr >> 16
            if (any(part in ('', '.', '..') or '\\' in part or ':' in part for part in parts)
                    or stat.S_ISLNK(mode) or size > 1024 ** 3):
                raise ValueError('Invalid payload')
            destination = root.joinpath(*parts)
            if entry.is_dir():
                destination.mkdir(parents=True, exist_ok=True)
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as source, destination.open('xb') as target:
                shutil.copyfileobj(source, target)
            if mode & stat.S_IXUSR:
                destination.chmod(0o700)


def leaf_certificate(bundle):
    # codesign writes the public certificate chain, leaf first. Never write
    # into the bundle under verification or leave files in the working tree.
    with TemporaryDirectory() as temporary:
        prefix = Path(temporary) / 'certificate'
        run_tool([CODESIGN, '--display', f'--extract-certificates={prefix}', str(bundle)])
        leaf = Path(temporary) / 'certificate0'
        return leaf.read_bytes() if leaf.is_file() else None


def inspect_ipa_bundle(bundle, info, decisions):
    signed = inspect_signature(bundle, decisions)
    decisions['signed_receipt_group'] = contains(signed.get(APP_GROUPS), RECEIPT_GROUP)
    profile_path = bundle / 'embedded.mobileprovision'
    if not decisions['embedded_profile_present']:
        return None
    payload = inspect_profile(profile_path, signed, decisions)
    profile = payload['Entitlements']
    decisions['profile_allows_receipt_group'] = contains(profile.get(APP_GROUPS), RECEIPT_GROUP)

    # Legacy App ID prefixes can differ from the Team ID.
    team = signed.get(TEAM_ID)
    decisions['profile_matches_signed_team'] = (
        isinstance(team, str) and bool(team) and contains(payload.get('TeamIdentifier'), team)
        and profile.get(TEAM_ID, team) == team
    )
    prefix, _, identifier = signed.get(APPLICATION_ID, '').partition('.')
    decisions['signed_app_id_matches_bundle'] = (
        bool(prefix) and contains(payload.get('ApplicationIdentifierPrefix'), prefix)
        and bool(identifier) and identifier == info.get('CFBundleIdentifier')
    )
    leaf = leaf_certificate(bundle)
    allowed = payload.get('DeveloperCertificates')
    decisions['profile_includes_signer'] = bool(leaf) and isinstance(allowed, list) and leaf in allowed
    return team, leaf


def macos_tools_available():
    return all(Path(tool).is_file() for tool in (CODESIGN, SECURITY))


def inspect_ipa(ipa):
    with TemporaryDirectory() as temporary:
        root = Path(temporary)
        extract_payload(ipa, root)
        app, = (root / 'Payload').glob('*.app')
        app_info = read_info(app)
        providers = []
        for extension in (app / 'PlugIns').glob('*.appex'):
            info = read_info(extension)
            if is_provider(info):
                providers.append((extension, info))
        tools_available = macos_tools_available()
        result = {'one_packet_tunnel_provider': len(providers) == 1,
                  'macos_signing_tools_available': tools_available}
        bundles = {'host': (app, app_info)}
        if len(providers) == 1:
            bundles['provider'] = providers[0]
            _, info = providers[0]
            host_id = app_info.get('CFBundleIdentifier')
            result['provider_matches_host'] = (
                isinstance(host_id, str) and bool(host_id)
                and info.get('CFBundleIdentifier') == host_id + PROVIDER_SUFFIX
            )

        identities = {}
        for name, (bundle, info) in bundles.items():
            result[name] = {'embedded_profile_present': (bundle / 'embedded.mobileprovision').is_file()}
            if tools_available:
                try:
                    identities[name] = inspect_ipa_bundle(bundle, info, result[name])
                except Exception:
                    # A rejected signature or unreadable profile should not hide
                    # a missing provider or discard the other bundle's evidence.
                    result[name]['inspection_failed'] = True

        if (len(bundles) != 2 or not result['provider_matches_host']
                or not all(result[name]['embedded_profile_present'] for name in bundles)):
            return result, 1
        if not tools_available or any('inspection_failed' in result[name] for name in bundles):
            return result, 2

        result['same_team_and_signer'] = identities['host'] == identities['provider'] and all(identities['host'])
        result['packet_tunnel_checks_passed'] = result['same_team_and_signer'] and all(
            result[name]['signed_claims']['packet_tunnel']
            and result[name]['profile_allowlist']['packet_tunnel']
            and result[name]['profile_unexpired']
            and result[name]['profile_matches_signed_app_id']
            and result[name]['signed_app_id_matches_bundle']
            and result[name]['profile_matches_signed_team']
            and result[name]['profile_includes_signer'] for name in bundles
        )
        result['receipt_group_checks_passed'] = all(
            result[name]['signed_receipt_group'] and result[name]['profile_allows_receipt_group']
            for name in bundles
        )
        passed = result['packet_tunnel_checks_passed'] and result['receipt_group_checks_passed']
        return result, 0 if passed else 1


class CapabilityParser(argparse.ArgumentParser):
    def error(self, message):
        self.exit(2, 'invalid_arguments\n')


def main():
    parser = CapabilityParser(description=__doc__)
    parser.add_argument('--profile', type=Path, help='Local .mobileprovision file')
    parser.add_argument('--bundle', type=Path, help='Local signed .app or .appex bundle')
    parser.add_argument('--ipa', type=Path, help='Re-signed Elsepin tunnel test IPA (full check on macOS)')
    args = parser.parse_args()
    if args.ipa is not None and (args.bundle is not None or args.profile is not None):
        parser.error('IPA mode requires embedded profiles')
    if args.ipa is None and args.bundle is None and args.profile is None:
        parser.error('Specify an IPA, bundle or profile')
    try:
        if args.ipa is not None:
            decisions, status = inspect_ipa(args.ipa)
        else:
            decisions = inspect(
                args.bundle.resolve() if args.bundle is not None else None,
                args.profile.resolve() if args.profile is not None else None,
            )
            status = 0
    except Exception:
        # No parser, archive or subprocess exception may print a private path.
        print('{"inspection": "unavailable"}')
        return 2
    print(json.dumps(decisions, indent=2, sort_keys=True))
    return status


if __name__ == '__main__':
    raise SystemExit(main())
