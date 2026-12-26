"""Verify both validation builds without requiring Xcode, MapKit or a network."""
import json
import os
from pathlib import Path
import runpy
import shutil
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SELECTOR = "AreaSearchUITests/testLiveMapKitSearchInNewYorkAndBoston"
LIVE = "ELSEPIN_LIVE_SEARCH"


def generate(value=None):
    # The source checks run on a bare Python installation. Use a JSON subset
    # of the project spec and exercise the actual generator in a scratch root.
    with TemporaryDirectory() as scratch:
        root = Path(scratch)
        script = root / "scripts/make_validation_project.py"
        script.parent.mkdir()
        shutil.copyfile(ROOT / "scripts/make_validation_project.py", script)
        engine = root / "Elsepin/Engine/LocationEngine.swift"
        engine.parent.mkdir(parents=True)
        engine.write_text("/// Thin Swift wrapper")
        targets = {name: {"settings": {"base": {}}}
                   for name in ["Elsepin", "ElsepinActivity", "ElsepinShare"]}
        targets["Elsepin"]["sources"] = [{"path": "Elsepin", "excludes": []}]
        (root / "project.yml").write_text(json.dumps({"targets": targets}))
        env = {} if value is None else {LIVE: value}
        with patch.dict(os.environ, env, clear=True), \
             patch.dict(sys.modules, yaml=SimpleNamespace(safe_load=json.loads)), \
             patch.object(sys, "path", [str(ROOT / "scripts"), *sys.path]):
            runpy.run_path(str(script))
        return json.loads((root / "project.validation.json").read_text())


class LiveAreaSearchTests(unittest.TestCase):
    def test_live_provider_replaces_only_the_search_adapter(self):
        for value in (None, "0", "true", "1"):
            with self.subTest(value=value):
                live = value == "1"
                spec = generate(value)
                app = spec["targets"]["Elsepin"]
                ui = spec["targets"]["ElsepinValidationUITests"]
                for target in (app, ui):
                    flags = target["settings"]["base"].get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "")
                    self.assertEqual(LIVE in flags.split(), live)
                exclusions = {s["path"]: s.get("excludes", []) for s in app["sources"]}
                self.assertIn("Engine/LocationEngine.swift", exclusions["Elsepin"])
                self.assertIn("Engine/PairingStore.swift", exclusions["Elsepin"])
                self.assertNotIn("SimulatorDeviceAdapter.swift", exclusions["Validation/Support"])
                self.assertEqual("SimulatorSearchAdapter.swift" in exclusions["Validation/Support"], live)
                for file in ("PlaceSearchRequest.swift", "PlaceSearchCompleter.swift"):
                    self.assertEqual("Support/" + file in exclusions["Elsepin"], not live)
                self.assertIn("Validation/UITests", ui["sources"])

    def test_only_the_exact_single_selector_enables_live_search(self):
        workflow = (ROOT / ".github/workflows/validate-native.yml").read_text()
        settings = [line.strip() for line in workflow.splitlines() if LIVE in line]
        self.assertEqual(settings, [
            LIVE + ": ${{ inputs.ui_focus == 'single' && inputs.ui_test == '" + SELECTOR + "' && '1' || '0' }}"
        ])
        source = (ROOT / "Validation/UITests/AreaSearchUITests.swift").read_text()
        self.assertIn("#if " + LIVE + "\n    func " + SELECTOR.split("/")[1] + "()", source)
