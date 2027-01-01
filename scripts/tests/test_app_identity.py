"""Exercise the production identity checker with disposable project inputs."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
HOST = 'Elsepin/Resources/Elsepin.entitlements'
EXTENSION = 'ElsepinActivity/ElsepinActivity.entitlements'


class ProductionIdentityTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        for name in ('scripts/check_app_identity.py', 'project.yml', 'Brand/product.json',
                     'Shared/SharedMapInbox.swift', 'Elsepin/Resources/Info.plist',
                     'ElsepinActivity/Info.plist', 'ElsepinShare/Info.plist', HOST, EXTENSION):
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, target)

    def change(self, name, key, value):
        path = self.root / name
        data = plistlib.loads(path.read_bytes())
        data[key] = value
        path.write_bytes(plistlib.dumps(data))

    def check_identity(self, error=None):
        result = subprocess.run([sys.executable, 'scripts/check_app_identity.py'], cwd=self.root,
                                text=True, capture_output=True)
        if error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn(error, result.stderr)

    def test_release_omits_debug_flag(self):
        for name in (HOST, EXTENSION):
            self.assertNotIn('get-task-allow', plistlib.loads((self.root / name).read_bytes()))
        self.check_identity()

    def test_rejects_debug_host(self):
        self.change(HOST, 'get-task-allow', True)
        self.check_identity('get-task-allow')

    def test_rejects_debug_extensions(self):
        self.change(EXTENSION, 'get-task-allow', True)
        self.check_identity('get-task-allow')

    def test_rejects_malformed_flag(self):
        self.change(HOST, 'get-task-allow', 'false')
        self.check_identity('get-task-allow')

    def test_rejects_missing_group(self):
        self.change(HOST, 'com.apple.security.application-groups', [])
        self.check_identity(HOST)

    def test_rejects_unchecked_entitlements_path(self):
        project = self.root / 'project.yml'
        project.write_text(project.read_text().replace(HOST, 'DevelopmentTunnelCheck/Host.entitlements'))
        self.check_identity('CODE_SIGN_ENTITLEMENTS')
