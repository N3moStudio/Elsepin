"""Index the fixed set of 18 historical failures against real XCTest methods."""
import csv
import hashlib
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
LOCK = '0ddfcae462af34950d1c2613d6594a51c990117bc83fd1611df614a396bb9c89'
GUARDS = [
    'DriveModeUITests/testManualSpeedAndReturnToLimits',
    'DriveModeUITests/testMissingStretchSpeeds',
    'ElsepinFlowUITests/testMovementSpeedResetRestoresModeDefault',
    'ElsepinFlowUITests/testRouteCameraStartsAtTheRouteAndRestoresDetailAfterFit',
    'ElsepinBackupUITests/testGPXExportAndImportThroughNativeFiles',
    'ElsepinBackupUITests/testSettingsExportFileSelectiveImportAndRelaunch',
]


def groups():
    with (ROOT/'qa/failures.csv').open(encoding='utf-8', newline='') as file:
        rows = list(csv.DictReader(file))
    fingerprint = '\n'.join(sorted(r['group']+' '+r['test'] for r in rows))
    if hashlib.sha256(fingerprint.encode()).hexdigest() != LOCK:
        raise ValueError('Historical set changed. Recover the reviewed 18 selectors.')
    cases = {}
    for row in rows:
        cases.setdefault('qa-'+row['group'], []).append(row['test'])
    cases['qa-guardrails'] = GUARDS
    seen = set()
    for name, selectors in cases.items():
        for selector in selectors:
            if selector in seen or not re.fullmatch(r'[A-Za-z0-9]+UITests/test\w+', selector):
                raise ValueError(selector)
            seen.add(selector)
            suite, method = selector.split('/')
            body = (ROOT/f'Validation/UITests/{suite}.swift').read_text(encoding='utf-8')
            if not re.search(rf'\bclass\s+{suite}\b', body) or len(re.findall(rf'\bfunc\s+{method}\s*\(', body)) != 1:
                raise ValueError(f'Missing or ambiguous XCTest method {selector}')
    cases['qa-18'] = [row['test'] for row in rows]
    return cases


def check_results(directory, suite):
    sys.path.insert(0, str(ROOT/'scripts'))
    from screen_audit import attempts
    history = attempts(directory)
    if set(history) != set(groups()[suite]):
        raise ValueError('Wrong XCTest selection')
    for test, states in history.items():
        if states != ['passed']:
            raise ValueError(f'{test} requires a single clean pass: {states}')


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('suite', choices=groups(), nargs='?')
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--results', type=Path)
    args = parser.parse_args()
    if args.check:
        for key, tests in groups().items():
            print(key, len(tests))
    elif not args.suite:
        parser.error('Select a suite or --check')
    elif args.results:
        check_results(args.results, args.suite)
    else:
        print('\n'.join(groups()[args.suite]))
