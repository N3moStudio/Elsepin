"""Signing inspection reveals capability decisions only."""
from datetime import datetime
import io
import json
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_tunnel_signing as checker


class TunnelSigningTests(unittest.TestCase):
    def test_capabilities_require_distinct_valid_entitlement_arrays(self):
        entitlements = {checker.PERSONAL_VPN: ['allow-vpn'],
                        checker.NETWORK_EXTENSION: 'packet-tunnel-provider'}
        self.assertEqual(checker.capabilities(entitlements), {'packet_tunnel': False, 'personal_vpn': True})
        entitlements[checker.NETWORK_EXTENSION] = ['packet-tunnel-provider']
        self.assertTrue(checker.capabilities(entitlements)['packet_tunnel'])

    def test_wildcard_comparison_stays_within_application_prefix(self):
        profile = {checker.APPLICATION_ID: 'TEAM.example.*'}
        for value, expected in [('TEAM.example.app', True), ('OTHER.example.app', False),
                                ('TEAM.exampleother.app', False), ('TEAM.example.*', False)]:
            with self.subTest(value=value):
                self.assertEqual(checker.profile_matches_signature(profile, {checker.APPLICATION_ID: value}), expected)

    def test_signed_provider_comparison_emits_only_fixed_decisions(self):
        with TemporaryDirectory() as temporary:
            bundle = Path(temporary) / 'provider.appex'
            bundle.mkdir()
            (bundle / 'Info.plist').write_bytes(plistlib.dumps({
                'NSExtension': {'NSExtensionPointIdentifier': checker.PROVIDER_POINT},
            }))
            (bundle / 'embedded.mobileprovision').touch()
            claims = {checker.APPLICATION_ID: 'SECRETTEAM.example.test',
                      checker.NETWORK_EXTENSION: ['packet-tunnel-provider']}
            profile = {'Entitlements': {**claims, checker.APPLICATION_ID: 'SECRETTEAM.*'},
                       'ExpirationDate': datetime(2090, 1, 1),
                       'ProvisionedDevices': ['SECRETDEVICE']}
            responses = [b'', plistlib.dumps(claims), plistlib.dumps(profile)]
            with patch.object(checker.subprocess, 'run', side_effect=[
                    subprocess.CompletedProcess([], 0, payload, b'PRIVATE STDERR') for payload in responses]):
                self.assertEqual(checker.inspect(bundle=bundle), {
                    'local_code_signature_valid': True,
                    'packet_tunnel_extension_point': True,
                    'signed_claims': {'packet_tunnel': True, 'personal_vpn': False},
                    'profile_inspected': True,
                    'profile_unexpired': True,
                    'profile_allowlist': {'packet_tunnel': True, 'personal_vpn': False},
                    'profile_matches_signed_app_id': True,
                })

    def test_cli_suppresses_inspection_errors_and_paths(self):
        with patch.object(sys, 'argv', ['checker', '--profile', 'SECRET.mobileprovision']), \
             patch.object(checker, 'inspect', side_effect=OSError('SECRET error')), \
             patch('builtins.print') as output:
            self.assertEqual(checker.main(), 2)
            output.assert_called_once_with('{"inspection": "unavailable"}')


class TunnelIPATests(unittest.TestCase):
    """Synthetic files and tool responses only, even on macOS."""

    def setUp(self):
        private = TemporaryDirectory()
        self.addCleanup(private.cleanup)
        self.ipa = Path(private.name) / 'PRIVATE.ipa'
        self.host = 'Payload/PRIVATE.app'
        self.provider = self.host + '/PlugIns/Renamed.appex'
        self.info = {
            self.host: {'CFBundleIdentifier': 'example.PRIVATE'},
            self.provider: {'CFBundleIdentifier': 'example.PRIVATE.tunnelcheck',
                            'NSExtension': {'NSExtensionPointIdentifier': checker.PROVIDER_POINT}},
            self.host + '/PlugIns/Widget.appex': {
                'NSExtension': {'NSExtensionPointIdentifier': 'com.apple.widgetkit-extension'}},
        }
        self.claims = {}
        self.profiles = {}
        self.signers = {}
        for path in [self.host, self.provider]:
            self.signers[path] = b'PRIVATE_CERT'
            self.claims[path] = {
                checker.APPLICATION_ID: 'PREFIX.' + self.info[path]['CFBundleIdentifier'],
                checker.TEAM_ID: 'PRIVATE_TEAM',
                checker.NETWORK_EXTENSION: ['packet-tunnel-provider'],
                checker.APP_GROUPS: [checker.RECEIPT_GROUP],
            }
            self.profiles[path] = {
                'Entitlements': self.claims[path].copy(),
                'TeamIdentifier': ['PRIVATE_TEAM'],
                'ApplicationIdentifierPrefix': ['PREFIX'],
                'ExpirationDate': datetime(2090, 1, 1),
                'DeveloperCertificates': [self.signers[path]],
                'ProvisionedDevices': ['PRIVATE_DEVICE'],
            }

    def write_ipa(self):
        with zipfile.ZipFile(self.ipa, 'w') as archive:
            for path, info in self.info.items():
                archive.writestr(path + '/Info.plist', plistlib.dumps(info))
                if path in self.profiles:
                    archive.writestr(path + '/embedded.mobileprovision', plistlib.dumps(self.profiles[path]))

    def run_tool(self, command, **kwargs):
        self.assertTrue(kwargs['capture_output'])
        self.assertTrue(kwargs['check'])
        path = Path(command[-1])
        if command[0] == checker.SECURITY:
            payload = path.read_bytes()
        else:
            self.assertEqual(command[0], checker.CODESIGN)
            name = self.provider if path.suffix == '.appex' else self.host
            self.assertTrue(path.as_posix().endswith(name))
            if '--entitlements' in command:
                payload = plistlib.dumps(self.claims[name])
            elif command[2].startswith('--extract-certificates='):
                Path(command[2].split('=', 1)[1] + '0').write_bytes(self.signers[name])
                payload = b''
            else:
                self.assertEqual(command[1:3], ['--verify', '--strict'])
                payload = b''
        return subprocess.CompletedProcess(command, 0, payload, b'PRIVATE_STDERR')

    def check_ipa(self, expected_status, tools=True):
        self.write_ipa()
        with patch.object(checker, 'macos_tools_available', return_value=tools), \
             patch.object(checker.subprocess, 'run', side_effect=self.run_tool) as run, \
             patch.object(sys, 'argv', ['checker', '--ipa', str(self.ipa)]), \
             patch.object(sys, 'stdout', new_callable=io.StringIO) as output, \
             patch.object(sys, 'stderr', new_callable=io.StringIO) as errors:
            self.assertEqual(checker.main(), expected_status)
            if not tools:
                run.assert_not_called()
            self.assertEqual(errors.getvalue(), '')
            self.assertNotIn('PRIVATE', output.getvalue())
            self.assertNotIn(str(self.ipa.parent), output.getvalue())
            return json.loads(output.getvalue())

    def test_signed_pair_and_unrelated_widget(self):
        result = self.check_ipa(0)
        self.assertTrue(result['packet_tunnel_checks_passed'])
        self.assertTrue(result['receipt_group_checks_passed'])
        self.assertTrue(result['same_team_and_signer'])
        for name in ['host', 'provider']:
            self.assertTrue(result[name]['local_code_signature_valid'])
            self.assertTrue(result[name]['profile_includes_signer'])

    def test_structure_only_does_not_attest_signing(self):
        result = self.check_ipa(2, tools=False)
        self.assertFalse(result['macos_signing_tools_available'])
        self.assertTrue(result['one_packet_tunnel_provider'])
        self.assertTrue(result['provider_matches_host'])
        self.assertTrue(result['provider']['embedded_profile_present'])
        self.assertNotIn('packet_tunnel_checks_passed', result)

    def test_missing_or_ambiguous_provider(self):
        info = self.info.pop(self.provider)
        self.assertFalse(self.check_ipa(1)['one_packet_tunnel_provider'])
        self.info[self.provider] = info
        self.info[self.host + '/PlugIns/Second.appex'] = info
        self.assertFalse(self.check_ipa(1)['one_packet_tunnel_provider'])

    def test_wrong_provider_suffix_or_missing_profile(self):
        del self.profiles[self.provider]
        self.assertFalse(self.check_ipa(1)['provider']['embedded_profile_present'])
        self.info[self.provider]['CFBundleIdentifier'] = 'example.PRIVATE.other'
        self.assertFalse(self.check_ipa(1)['provider_matches_host'])

    def test_personal_vpn_or_profile_permission_alone_cannot_pass(self):
        del self.claims[self.provider][checker.NETWORK_EXTENSION]
        self.claims[self.provider][checker.PERSONAL_VPN] = ['allow-vpn']
        result = self.check_ipa(1)
        self.assertFalse(result['provider']['signed_claims']['packet_tunnel'])
        self.assertTrue(result['provider']['profile_allowlist']['packet_tunnel'])
        self.assertFalse(result['packet_tunnel_checks_passed'])

    def test_host_signature_cannot_substitute_for_profile_permission(self):
        del self.profiles[self.host]['Entitlements'][checker.NETWORK_EXTENSION]
        result = self.check_ipa(1)
        self.assertTrue(result['host']['signed_claims']['packet_tunnel'])
        self.assertFalse(result['host']['profile_allowlist']['packet_tunnel'])
        self.assertFalse(result['packet_tunnel_checks_passed'])

    def test_expired_mismatched_provider_profile(self):
        self.profiles[self.provider] = self.profiles[self.host].copy()
        self.profiles[self.provider]['ExpirationDate'] = datetime(2000, 1, 1)
        self.profiles[self.provider]['TeamIdentifier'] = ['OTHER']
        self.profiles[self.provider]['DeveloperCertificates'] = [b'OTHER']
        result = self.check_ipa(1)
        self.assertFalse(result['provider']['profile_matches_signed_app_id'])
        self.assertFalse(result['provider']['profile_matches_signed_team'])
        self.assertFalse(result['provider']['profile_unexpired'])
        self.assertFalse(result['provider']['profile_includes_signer'])

    def test_wildcard_cannot_hide_bundle_mismatch(self):
        self.profiles[self.provider]['Entitlements'][checker.APPLICATION_ID] = 'PREFIX.*'
        self.claims[self.provider][checker.APPLICATION_ID] = 'PREFIX.other'
        result = self.check_ipa(1)
        self.assertTrue(result['provider']['profile_matches_signed_app_id'])
        self.assertFalse(result['provider']['signed_app_id_matches_bundle'])

    def test_different_signers_even_with_both_included_in_profiles(self):
        self.signers[self.provider] = b'OTHER'
        self.profiles[self.provider]['DeveloperCertificates'] = [b'OTHER']
        result = self.check_ipa(1)
        self.assertTrue(result['provider']['profile_includes_signer'])
        self.assertFalse(result['same_team_and_signer'])

    def test_receipt_group_separate_from_network_entitlement(self):
        del self.claims[self.host][checker.APP_GROUPS]
        del self.profiles[self.provider]['Entitlements'][checker.APP_GROUPS]
        result = self.check_ipa(1)
        self.assertTrue(result['packet_tunnel_checks_passed'])
        self.assertFalse(result['receipt_group_checks_passed'])

    def test_tool_rejection_does_not_hide_host_evidence_or_leak_diagnostics(self):
        self.run_tool = self.reject_provider_signature
        result = self.check_ipa(2)
        self.assertTrue(result['provider']['inspection_failed'])
        self.assertTrue(result['host']['local_code_signature_valid'])

    def reject_provider_signature(self, command, **kwargs):
        if command[-1].endswith('.appex'):
            raise subprocess.CalledProcessError(1, command, stderr=b'PRIVATE')
        return TunnelIPATests.run_tool(self, command, **kwargs)

    def test_unsafe_archive_members_rejected(self):
        for member in ['Payload/../PRIVATE', 'Payload/PRIVATE.app/Link']:
            with self.subTest(member=member), TemporaryDirectory() as temporary:
                with zipfile.ZipFile(self.ipa, 'w') as archive:
                    entry = zipfile.ZipInfo(member)
                    if member.endswith('Link'):
                        entry.external_attr = 0o120777 << 16
                    archive.writestr(entry, 'PRIVATE')
                with self.assertRaises(ValueError):
                    checker.extract_payload(self.ipa, Path(temporary))
                self.assertEqual(list(Path(temporary).iterdir()), [])
