import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from scripts.stage_validation_backup import latest_export


class SettingsExportTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name) / "App"
        self.group = Path(temp.name) / "Group"
        self.root = self.group / "File Provider Storage/Elsepin-Settings.json"
        self.local = self.app / "Documents/Elsepin-Settings.json"
        self.marker = self.app / "Library/Caches/Malformed-Validation-Backup.json"
        self.stage(self.marker, 2)

    def stage(self, path, seconds):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("{}")
        os.utime(path, (seconds, seconds))

    def test_folder_works_before_provider_root_initializes(self):
        self.stage(self.local, 3)
        self.assertEqual(latest_export(self.app, None, 0)[1:], ("appFolder", self.local))

    def test_fresh_attempt_excludes_previous_files_even_after_observer_start(self):
        self.stage(self.root, 3)
        self.assertEqual(latest_export(self.app, self.group, 0)[1:], ("root", self.root))
        self.stage(self.marker, 4)
        self.assertIsNone(latest_export(self.app, self.group, 0))
        self.stage(self.local, 5)
        self.assertEqual(latest_export(self.app, self.group, 0)[1:], ("appFolder", self.local))
        self.assertIsNone(latest_export(self.app, self.group, 6_000_000_000))

    def test_no_marker_or_only_unrelated_files_and_links(self):
        self.stage(self.local.with_name("Elsepin-Library.json"), 4)
        self.stage(self.root.parent / "Nested" / self.root.name, 4)
        self.root.symlink_to(self.marker)
        self.assertIsNone(latest_export(self.app, self.group, 0))
        self.marker.unlink()
        self.stage(self.local, 5)
        self.assertIsNone(latest_export(self.app, self.group, 0))
