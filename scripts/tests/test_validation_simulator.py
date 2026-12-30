import json
import os
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from prepare_validation_simulator import choose_destination, files_preparation, main


class ValidationSimulatorTests(unittest.TestCase):
    def runtime(self, version, model, available=True):
        return dict(identifier='com.apple.CoreSimulator.SimRuntime.iOS-' + version,
                    version=version, isAvailable=available,
                    supportedDeviceTypes=[dict(name=model, identifier=model, productFamily='iPhone')])

    def test_resolved_runtime_is_checked_before_creating_a_simulator(self):
        case = 'ElsepinFlowUITests/testPairingStaysOpenFromSettingsAndDoctor'
        inventory = json.dumps({'runtimes': [self.runtime('26.5', 'iPhone 17 Pro Max')]})
        with TemporaryDirectory() as temp, patch.dict(os.environ, {'VALIDATION_SELECTED_UI': case}, clear=True), \
                patch('prepare_validation_simulator.run', side_effect=[inventory, '26.5']) as run:
            old = Path.cwd()
            try:
                os.chdir(temp)
                with self.assertRaisesRegex(ValueError, 'requires iOS 27'):
                    main()
                self.assertEqual(run.call_count, 2)
                self.assertTrue(Path('.build/simulator-evidence/simulator-inventory.json').is_file())
            finally:
                os.chdir(old)

    def test_only_the_settings_round_trip_needs_the_export_observer(self):
        prefix = 'ElsepinBackupUITests/'
        other = 'ElsepinFlowUITests/testMovingPauseResumeAndStop'
        paste = prefix + 'testSelectiveWidgetImportLeavesUncheckedPinEmpty'
        gpx = prefix + 'testGPXExportAndImportThroughNativeFiles'
        settings = prefix + 'testSettingsExportFileSelectiveImportAndRelaunch'
        self.assertEqual(files_preparation([other, paste]), 'none')
        self.assertEqual(files_preparation([paste, gpx]), 'warm')
        self.assertEqual(files_preparation([prefix + 'testFutureBackup']), 'warm')
        self.assertEqual(files_preparation([settings, gpx, other, paste]), 'observe')
        self.assertEqual(files_preparation([settings]), 'observe')

    def test_local_history_and_recovery_reviews_skip_only_unused_files_startup(self):
        prefix = 'ElsepinBackupUITests/'
        reviews = [prefix + name for name in (
            'testHistoryImportExplainsClearingAndShorteningBeforeCancel',
            'testUnreadableAreasProtectSessionAndAllowRouteOnlyRetry',
            'testUnreadablePinsProtectSessionAndAllowRouteOnlyRetry',
        )]
        self.assertEqual(files_preparation(reviews), 'none')
        for method in ('testLocalBackupCancelAndSaveCopyPreserveOriginal',
                       'testReplaceBackupReopensTheNewSettings'):
            self.assertEqual(files_preparation(reviews + [prefix + method]), 'warm')
        observed = prefix + 'testSettingsExportFileSelectiveImportAndRelaunch'
        self.assertEqual(files_preparation(reviews + [observed]), 'observe')

    def test_prefers_sdk_match_over_newer_device_specific_runtime(self):
        stable = self.runtime('27.1', 'iPhone 17')
        special = self.runtime('27.2', 'iPhone 19')
        runtime, model = choose_destination({'runtimes': [special, stable]}, '27.1')
        self.assertEqual(runtime, stable)
        self.assertEqual(model['name'], 'iPhone 17')

    def test_fallback_selects_only_a_supported_model(self):
        special = self.runtime('27.2', 'iPhone 19')
        runtime, model = choose_destination({'runtimes': [special]}, '27.1')
        self.assertIn(model, runtime['supportedDeviceTypes'])
        self.assertEqual(model['name'], 'iPhone 19')

    def test_unavailable_runtime_is_not_selected(self):
        with self.assertRaisesRegex(RuntimeError, 'No available iOS runtime'):
            choose_destination({'runtimes': [self.runtime('27.1', 'iPhone 17', False)]}, '27.1')

    def test_pro_max_request_is_exact_even_when_a_regular_17_is_available(self):
        phone = self.runtime('26.2', 'iPhone 17')
        max_phone = self.runtime('26.2', 'iPhone 17 Pro Max')
        with self.assertRaisesRegex(RuntimeError, 'iPhone 17 Pro Max'):
            choose_destination({'runtimes': [phone]}, '26.2', required_model='iPhone 17 Pro Max')
        phone['supportedDeviceTypes'].extend(max_phone['supportedDeviceTypes'])
        _, model = choose_destination({'runtimes': [phone]}, '26.2', required_model='iPhone 17 Pro Max')
        self.assertEqual(model['name'], 'iPhone 17 Pro Max')
        _, standard = choose_destination({'runtimes': [phone]}, '26.2')
        self.assertEqual(standard['name'], 'iPhone 17')

    def test_island_checks_use_the_requested_phone(self):
        se = self.runtime('27.2', 'iPhone SE (3rd generation)')
        island = self.runtime('27.1', 'iPhone 17')
        runtime, _ = choose_destination({'runtimes': [se, island]}, '27.1', required_model='iPhone 17')
        self.assertEqual(runtime, island)
        with self.assertRaisesRegex(RuntimeError, 'iPhone 17'):
            choose_destination({'runtimes': [se]}, '27.1', required_model='iPhone 17')

    def test_portrait_phone_preferred_over_duo_sdk_match(self):
        phone = self.runtime('27.0', 'iPhone SE (3rd generation)')
        duo = self.runtime('27.1', 'iPhone Duo')
        runtime, _ = choose_destination({'runtimes': [duo, phone]}, '27.1')
        self.assertEqual(runtime, phone)

    def test_newest_portrait_runtime_preferred_even_above_sdk(self):
        phone = self.runtime('27.0', 'iPhone SE (3rd generation)')
        newer = self.runtime('27.2', 'iPhone SE (3rd generation)')
        runtime, _ = choose_destination({'runtimes': [newer, phone]}, '27.1')
        self.assertEqual(runtime, newer)

    def test_explicit_runtime_comparison_uses_requested_version(self):
        requested = self.runtime('27.1', 'iPhone 17')
        newer = self.runtime('27.2', 'iPhone 17')
        runtime, _ = choose_destination({'runtimes': [requested, newer]}, '27.1', '27.1')
        self.assertEqual(runtime, requested)

    def test_missing_patch_reports_only_versions_runnable_on_the_requested_model(self):
        phone = 'iPhone 17 Pro Max'
        patch_level = dict(self.runtime('26.4.1', phone), name='iOS 26.4')
        inventory = {'runtimes': [patch_level, self.runtime('26.2', phone, False),
                                  self.runtime('26.5', 'iPhone 17')]}
        with self.assertRaisesRegex(RuntimeError, r'requested version 26\.4 .*Available versions: 26\.4\.1$'):
            choose_destination(inventory, '26.5', '26.4', phone)
        runtime, _ = choose_destination(inventory, '26.5', '26.4.1', phone)
        self.assertEqual(runtime, patch_level)

    def test_missing_requested_runtime_does_not_silently_test_another_version(self):
        with self.assertRaisesRegex(RuntimeError, 'requested version 27.1'):
            choose_destination({'runtimes': [self.runtime('27.2', 'iPhone 17')]}, '27.1', '27.1')
