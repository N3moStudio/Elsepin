"""Regression fixtures for Xcode catalog icons and portable IPA resources."""
from copy import deepcopy
import json
from pathlib import Path
import plistlib
import struct
import sys
import tempfile
import unittest
import zipfile
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_appearance
import check_ipa_appearance

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = json.loads((ROOT / 'Brand/AppearanceIcons/manifest.json').read_text())
APP = 'Payload/Elsepin.app/'
EXTENSION = APP + 'PlugIns/ElsepinActivity.appex/'
SHARE = APP + 'PlugIns/ElsepinShare.appex/'


def executable(sdk=27):
    # Only the Mach-O header/build-version command is used by this validator.
    return (struct.pack('<8I', 0xFEEDFACF, 0x100000C, 0, 2, 1, 24, 0, 0)
            + struct.pack('<6I', 0x32, 24, 2, 18 << 16, sdk << 16, 0))


def png(size):
    def chunk(kind, data):
        return (struct.pack('>I', len(data)) + kind + data
                + struct.pack('>I', zlib.crc32(kind + data)))
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>2I5B', size, size, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress((b'\0' + bytes(size * 3)) * size))
            + chunk(b'IEND', b''))


def fixture(catalog=True):
    entries = {}
    version = {'CFBundleVersion': '178', 'CFBundleShortVersionString': '2.7.9'}
    files = {APP + 'Elsepin': executable()}
    for folder, binary, suffix, point in [
        (EXTENSION, 'ElsepinActivity', 'activity', 'com.apple.widgetkit-extension'),
        (SHARE, 'ElsepinShare', 'share', 'com.apple.share-services'),
    ]:
        files[folder + binary] = executable()
        files[folder + 'Info.plist'] = plistlib.dumps({
            **version, 'CFBundleExecutable': binary, 'CFBundleIdentifier': 'com.n3mostudio.shift.' + suffix,
            'NSExtension': {'NSExtensionPointIdentifier': point},
        })
    for entry in MANIFEST:
        asset = entry['asset']
        if catalog:
            # Xcode can emit only CFBundleIconName for compiled alternate icons.
            entries[asset] = {'CFBundleIconName': asset}
        else:
            stems = []
            for points, scales in [(20, [1, 2, 3]), (29, [1, 2, 3]), (40, [1, 2, 3]), (60, [2, 3])]:
                stem = asset + '-' + str(points)
                stems.append(stem)
                for scale in scales:
                    suffix = '' if scale == 1 else '@' + str(scale) + 'x'
                    files[APP + stem + suffix + '.png'] = png(points * scale)
            entries[asset] = {'CFBundleIconFiles': stems}
    icons = {'CFBundlePrimaryIcon': entries.pop(MANIFEST[0]['asset']), 'CFBundleAlternateIcons': entries}
    info = {**version, 'CFBundleExecutable': 'Elsepin', 'CFBundleIcons': icons, 'CFBundleIcons~ipad': deepcopy(icons),
            'CFBundleIdentifier': 'com.n3mostudio.shift', 'CFBundleURLTypes': [{'CFBundleURLSchemes': ['shift']}]}
    if catalog:
        # This is a metadata fixture, not a real compiled CoreUI catalog.
        files[APP + 'Assets.car'] = b'catalog-fixture'
    return info, files


class IPAIconTests(unittest.TestCase):
    def test_source_encoding_rejects_corrupted_punctuation_but_keeps_unicode(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            folder = root / 'Elsepin'
            folder.mkdir()
            source = folder / 'Example.swift'
            source.write_text('let title = "Stopping\u2026 Caf\u00e9"', encoding='utf-8')
            check_appearance.check_source_encoding(root)
            for corrupt in ('Stopping\u00e2\u20ac\u00a6', '1 pin\u00c2\u00b7 1 route', '1\u00c2\u00a0pin'):
                with self.subTest(corrupt=corrupt):
                    source.write_text('let title = "' + corrupt + '"', encoding='utf-8')
                    with self.assertRaisesRegex(ValueError, 'Corrupted UI text encoding'):
                        check_appearance.check_source_encoding(root)
    def test_rejects_upstream_identity_and_extension_mismatch(self):
        for wrong_id in ['com.chrismack.locus', 'com.n3mostudio.shift.other']:
            info, files = fixture()
            info['CFBundleIdentifier'] = wrong_id
            with self.assertRaisesRegex(ValueError, 'bundle identity'):
                self.validate(info, files)
        info, files = fixture()
        files[EXTENSION + 'Info.plist'] = plistlib.dumps({'CFBundleExecutable': 'ElsepinActivity', 'CFBundleIdentifier': 'com.chrismack.locus.activity'})
        with self.assertRaisesRegex(ValueError, 'bundle identity'):
            self.validate(info, files)

    def test_rejects_claiming_locus_url_scheme(self):
        info, files = fixture()
        info['CFBundleURLTypes'][0]['CFBundleURLSchemes'].append('locus')
        with self.assertRaisesRegex(ValueError, 'URL scheme'):
            self.validate(info, files)

    def test_both_extensions_must_identify_the_correct_target_and_match_the_host_version(self):
        for folder in (SHARE, EXTENSION):
            for field, wrong, reason in (
                ('CFBundleIdentifier', 'com.n3mostudio.shift.other', 'bundle identity'),
                ('CFBundleVersion', '100', 'CFBundleVersion'),
                ('CFBundleShortVersionString', '1.0', 'CFBundleShortVersionString'),
                ('CFBundleExecutable', 'Elsepin', 'Unexpected executable'),
                ('NSExtension', {'NSExtensionPointIdentifier': 'other'}, 'extension point'),
            ):
                with self.subTest(folder=folder, field=field):
                    info, files = fixture()
                    target = plistlib.loads(files[folder + 'Info.plist'])
                    target[field] = wrong
                    files[folder + 'Info.plist'] = plistlib.dumps(target)
                    with self.assertRaisesRegex(ValueError, reason):
                        self.validate(info, files)

    def test_missing_share_or_old_share_sdk_fails_before_delivery(self):
        info, files = fixture()
        del files[SHARE + 'Info.plist']
        with self.assertRaisesRegex(ValueError, 'Missing bundle'):
            self.validate(info, files)
        info, files = fixture()
        files[SHARE + 'ElsepinShare'] = executable(sdk=25)
        with self.assertRaisesRegex(ValueError, 'predates Liquid Glass'):
            self.validate(info, files)

    def validate(self, info, files):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'Shift.ipa'
            with zipfile.ZipFile(path, 'w') as archive:
                archive.writestr(APP + 'Info.plist', plistlib.dumps(info))
                for name, data in files.items():
                    archive.writestr(name, data)
            return check_ipa_appearance.check(path)

    def test_catalog_icons_without_loose_filename_declarations(self):
        result = self.validate(*fixture())
        self.assertEqual(set(result['linked_sdks']), {'Elsepin', 'ElsepinActivity', 'ElsepinShare'})
        self.assertEqual(result['icon_choices'], 13)
        self.assertEqual(result['resources'], 'asset catalog')

    def test_catalog_with_primary_png_fallback_and_name_only_alternates(self):
        info, files = fixture()
        for key in ('CFBundleIcons', 'CFBundleIcons~ipad'):
            info[key]['CFBundlePrimaryIcon']['CFBundleIconFiles'] = ['AppIcon60x60']
        files[APP + 'AppIcon60x60@2x.png'] = png(120)
        self.assertEqual(self.validate(info, files)['icon_choices'], 13)

    def test_catalog_does_not_allow_undeclared_icon(self):
        info, files = fixture()
        info['CFBundleIcons']['CFBundleAlternateIcons']['AppIconGlacierDark'] = {}
        with self.assertRaises(ValueError):
            self.validate(info, files)

    def test_catalog_rejects_wrong_asset_name(self):
        info, files = fixture()
        info['CFBundleIcons~ipad']['CFBundleAlternateIcons']['AppIconGlacierDark']['CFBundleIconName'] = 'WrongIcon'
        with self.assertRaises(ValueError):
            self.validate(info, files)

    def test_catalog_rejects_missing_ipad_alternate(self):
        info, files = fixture()
        del info['CFBundleIcons~ipad']['CFBundleAlternateIcons']['AppIconGlacierDark']
        with self.assertRaises(ValueError):
            self.validate(info, files)

    def test_name_only_icons_require_nonempty_catalog(self):
        for data in (None, b''):
            with self.subTest(catalog=data):
                info, files = fixture()
                if data is None:
                    del files[APP + 'Assets.car']
                else:
                    files[APP + 'Assets.car'] = data
                with self.assertRaises(ValueError):
                    self.validate(info, files)

    def test_portable_system_size_icons_still_pass(self):
        result = self.validate(*fixture(catalog=False))
        self.assertEqual(result['resources'], 'explicit system-size PNGs')

    def test_portable_icons_cannot_omit_notification_size(self):
        info, files = fixture(catalog=False)
        del files[APP + 'AppIcon-20@3x.png']
        with self.assertRaises((ValueError, KeyError)):
            self.validate(info, files)

    def test_portable_icons_cannot_have_wrong_dimensions(self):
        info, files = fixture(catalog=False)
        files[APP + 'AppIcon-20@3x.png'] = png(20)
        with self.assertRaises(ValueError):
            self.validate(info, files)

    def test_old_sdk_is_still_rejected(self):
        info, files = fixture()
        files[APP + 'Elsepin'] = executable(sdk=25)
        with self.assertRaisesRegex(ValueError, 'predates Liquid Glass'):
            self.validate(info, files)


class SourceIconTests(unittest.TestCase):
    def test_all_published_icon_sources_match(self):
        check_appearance.check()

    def test_filename_case_is_checked_even_on_windows(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'AppIcon-dark.png').write_bytes(b'image')
            with self.assertRaisesRegex(ValueError, 'case mismatch'):
                check_appearance.read_resource(root, 'AppIcon-Dark.png')
            self.assertEqual(check_appearance.read_resource(root, 'AppIcon-dark.png'), b'image')


if __name__ == '__main__':
    unittest.main()
