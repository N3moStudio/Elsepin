from pathlib import Path
import plistlib
import shutil
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from validation_entitlements import simulator_entitlements


class SimulatorEntitlementsTests(unittest.TestCase):
    def test_keychain_and_widget_permissions_do_not_replace_each_other(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            profile = Path("Validation/SimulatorProfile.entitlements")
            widget = Path("ElsepinActivity/ElsepinActivity.entitlements")
            for source in [profile, widget]:
                (root / source).parent.mkdir()
                shutil.copyfile(ROOT / source, root / source)
            keys = plistlib.loads((root / profile).read_bytes())
            groups = plistlib.loads((root / widget).read_bytes())
            self.assertIn("keychain-access-groups", keys)
            self.assertNotIn("keychain-access-groups", groups)
            self.assertIn("com.apple.security.application-groups", groups)
            for keychain in (False, True):
                for widgets in (False, True):
                    with self.subTest(keychain=keychain, widgets=widgets):
                        host, extension = simulator_entitlements(root, keychain=keychain, widgets=widgets)
                        host_values = plistlib.loads((root / host).read_bytes()) if host else {}
                        extension_values = plistlib.loads((root / extension).read_bytes()) if extension else {}
                        expected = dict(keys) if keychain else {}
                        if widgets:
                            expected.update(groups)
                        self.assertEqual(host_values, expected)
                        self.assertEqual(extension_values, groups if widgets else {})
            for source in [profile, widget]:
                self.assertEqual((root / source).read_bytes(), (ROOT / source).read_bytes())
