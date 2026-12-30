"""Create a fresh CI-only simulator, retaining toolchain inventory as evidence."""
import json
import os
from pathlib import Path
import subprocess

def run(*args):
    return subprocess.check_output(args, text=True).strip()

def choose_destination(data, sdk_version, requested_version=None, required_model=None):
    candidates = []
    available = set()
    for runtime in data['runtimes']:
        if not runtime.get('isAvailable') or '.iOS-' not in runtime['identifier']:
            continue
        supported = [t for t in runtime.get('supportedDeviceTypes', [])
                     if t.get('productFamily') == 'iPhone'
                     and (not required_model or t['name'] == required_model)]
        if not supported:
            continue
        # The display label may hide a patch (e.g. iOS 26.4 vs 26.4.1).
        # Report exact runnable versions for this model without falling back.
        available.add(runtime['version'])
        if requested_version and runtime['version'] != requested_version:
            continue
        # Prefer a small portrait phone over a device-specific Duo runtime.
        # SDK and runtime minor versions need not match for this iOS 18+ app.
        preferred = ['iPhone 17', 'iPhone SE (3rd generation)', 'iPhone 13 mini']
        device_type = next((t for name in preferred for t in supported if t['name'] == name), supported[0])
        version = tuple(int(v) for v in runtime['version'].split('.'))
        portrait = device_type['name'] in preferred
        # Use the newest general-purpose runtime. The older 27.0 image stalled
        # during boot on fresh runners; a newer runtime can run this SDK's app.
        # Still avoid a device-specific runtime when a regular iPhone exists.
        candidates.append(((portrait, version), runtime, device_type))
    if not candidates:
        raise RuntimeError('No available iOS runtime with a supported iPhone device type'
                           + (f' for requested version {requested_version}' if requested_version else '')
                           + (f' for {required_model}' if required_model else '')
                           + ('. Available versions: ' + ', '.join(sorted(available)) if available else ''))
    _, runtime, device_type = max(candidates, key=lambda candidate: candidate[0])
    return runtime, device_type

def files_preparation(methods):
    # Keep the provider warm for new backup tests until their needs are known.
    # These cases paste, cancel before Files opens, or verify a blocked export.
    in_app = {
        'testExportCancelAndRepeatedTapsPresentOneConfirmation',
        'testSolidTabsLeaveSettingsAndPastedBackupReviewReachable',
        'testDarkNarrowReviewGivesRoutesPinsAndAreasSeparateSelectionRows',
        'testMixedBackupPersistsRouteAndLegacyAreaThroughRecentlyDeleted',
        'testHistoryImportExplainsClearingAndShorteningBeforeCancel',
        # These two replace a file already owned by Elsepin, then paste a
        # library selection. Save a Copy and provider-owned files still warm up.
        'testUnreadableAreasProtectSessionAndAllowRouteOnlyRetry',
        'testUnreadablePinsProtectSessionAndAllowRouteOnlyRetry',
        'testSelectiveWidgetImportLeavesUncheckedPinEmpty',
        'testCorruptionAfterLibraryOpenedBlocksTripExport',
    }
    backup = {m.split('/')[1] for m in methods if m.startswith('ElsepinBackupUITests/')}
    if 'testSettingsExportFileSelectiveImportAndRelaunch' in backup:
        return 'observe'
    return 'warm' if backup - in_app else 'none'


def main():
    evidence = Path('.build/simulator-evidence')
    evidence.mkdir(parents=True, exist_ok=True)
    inventory = run('xcrun', 'simctl', 'list', '--json')
    (evidence / 'simulator-inventory.json').write_text(inventory)
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version')
    try:
        runtime, device_type = choose_destination(json.loads(inventory), sdk,
                                                  os.environ.get('VALIDATION_RUNTIME_VERSION'),
                                                  os.environ.get('VALIDATION_DEVICE_MODEL'))
    except RuntimeError as error:
        summary = os.environ.get('GITHUB_STEP_SUMMARY')
        if summary:
            with open(summary, 'a') as stream:
                print(f'Simulator selection stopped before building. {error}', file=stream)
        raise
    selected = os.environ.get('VALIDATION_SELECTED_UI')
    if selected:
        # The Linux check cannot know which OS is installed on an assigned Mac.
        from screen_audit import focused_selection
        methods = focused_selection(selected, runtime=runtime['version'])
    device = run('xcrun', 'simctl', 'create', 'Elsepin disposable validation', device_type['identifier'], runtime['identifier'])
    with open(os.environ['GITHUB_ENV'], 'a') as env:
        if selected:
            env.write('VALIDATION_FILES=' + files_preparation(methods) + '\n')
        env.write('VALIDATION_SIMULATOR=' + device + '\n')
        env.write('VALIDATION_SIMULATOR_DEVICE_TYPE=' + device_type['identifier'] + '\n')
        env.write('VALIDATION_SIMULATOR_RUNTIME=' + runtime['identifier'] + '\n')
    # Compile before boot so the simulator does not compete for compiler memory.
    print(f"Validation simulator: {device_type['name']}, {runtime['name']}, SDK {sdk}; disposable data only")

if __name__ == '__main__':
    main()
