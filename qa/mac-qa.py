#!/usr/bin/env python3
"""Local disposable iOS validation for Elsepin. Without --run this only lists cases."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
os.umask(0o077)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path, nargs="?", default=Path(__file__).resolve().parents[1])
parser.add_argument("--run", choices=["all", "qa-core", "qa-pan", "qa-saved-widget",
                                     "qa-custom-widget", "qa-guardrails", "extra"])
args = parser.parse_args()
source = args.source.resolve()
if not (source / "qa/cases.py").is_file():
    parser.error("Supply the path of the expanded Elsepin-QA folder.")
sys.path[:0] = [str(source / "qa"), str(source / "scripts")]
import cases
import review_screens
import screen_audit
import prepare_validation_simulator

groups = cases.groups()
full = groups.pop("qa-18")
assert len(full) == 18 and sorted(full) == sorted(
    t for s, tests in groups.items() if s != "qa-guardrails" for t in tests)
groups["extra"] = [
    "ElsepinFlowUITests/testRouteSearchKeepsUnstarredRouteOutOfFavorites",
    "ElsepinFlowUITests/testRouteSearchSavesUnsavedRouteAsOneNewTrip",
    "ElsepinFlowUITests/testSearchCancellationRejectsLateResults",
    "ElsepinFlowUITests/testSearchInterruptedWhilePendingThenReplaced",
]
for name in groups["extra"]:
    suite, method = name.split("/")
    code = (source/"Validation/UITests"/(suite+".swift")).read_text()
    if len(re.findall(r"\bfunc\s+" + method + r"\s*\(", code)) != 1:
        raise SystemExit("Missing or ambiguous supplementary case " + name)
if not args.run:
    for suite, names in groups.items():
        print(suite, len(names))
        print(*names, sep="\n")
    print("Plan only. Live cycling stays disabled. A skipped case leaves the run incomplete.")
    sys.exit(0)
if sys.platform != "darwin":
    parser.error("Running iOS tests requires macOS with Xcode and a simulator runtime.")
for tool in ("xcodegen", "xcodebuild", "xcrun", "rustup", "cargo"):
    if not shutil.which(tool):
        parser.error("Missing local prerequisite " + tool)
import yaml  # prerequisite of the validation project generator

# The source build phase calls rustup target add. Check local availability first.
rust = "1.100.0"
toolchains = subprocess.check_output(["rustup", "toolchain", "list"], text=True)
if not any(line.startswith(rust + "-") for line in toolchains.splitlines()):
    parser.error("The pinned Rust toolchain 1.100.0 needs to be installed locally.")
ready = subprocess.check_output(["rustup","target","list","--installed","--toolchain",rust],text=True)
target = "aarch64-apple-ios-sim" if os.uname().machine == "arm64" else "x86_64-apple-ios"
if target not in ready.splitlines():
    parser.error("Missing installed Rust target " + target)

env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", VALIDATE_HOME_WIDGET="true",
           VALIDATE_WIREGUARD_PROFILE="false", CARGO_NET_OFFLINE="true", RUSTUP_AUTO_INSTALL="0",
           TEST_RUNNER_ELSEPIN_LIVE_CYCLING="0", ELSEPIN_LIVE_CYCLING="0",
           TEST_RUNNER_ELSEPIN_LIVE_MAP="0", ELSEPIN_LIVE_MAP="0")
for key in list(env):
    if key.startswith("ELSEPIN_") or key.startswith("TEST_RUNNER_ELSEPIN_"):
        if key not in ("ELSEPIN_LIVE_CYCLING","TEST_RUNNER_ELSEPIN_LIVE_CYCLING",
                       "ELSEPIN_LIVE_MAP","TEST_RUNNER_ELSEPIN_LIVE_MAP"):
            del env[key]
work = Path(tempfile.mkdtemp(prefix="Elsepin-local-", dir=source.parent))
print("Private working copy and evidence", work, flush=True)
app = work / "Elsepin-QA"
shutil.copytree(source, app, ignore=shutil.ignore_patterns(".git", ".build", "__pycache__", "*.xcresult"))
os.chdir(app)
def command(argv, log=None, **kwargs):
    if log is None:
        return subprocess.run(argv, env=env, check=True, **kwargs)
    with log.open("w") as output:
        return subprocess.run(argv, env=env, stdout=output, stderr=subprocess.STDOUT, check=True, **kwargs)

def report(folder):
    attempts = screen_audit.attempts(folder)
    (folder/"outcomes.json").write_text(json.dumps(attempts, indent=2)+"\n")
    (folder/"review.html").write_text("\n".join(review_screens.render(folder,show_missing=True)))
    for test, states in attempts.items():
        print(test, " → ".join(states) or "unexecuted")
    return all(states == ["passed"] for states in attempts.values())

command([sys.executable, "scripts/make_validation_project.py"])
command(["xcodegen", "generate", "--spec", "project.validation.json"])
inventory = json.loads(subprocess.check_output(["xcrun","simctl","list","--json"],env=env))
sdk = subprocess.check_output(["xcrun","--sdk","iphonesimulator","--show-sdk-version"],env=env,text=True).strip()
runtime, phone = prepare_validation_simulator.choose_destination(inventory, sdk,
    env.get("VALIDATION_RUNTIME_VERSION"), env.get("VALIDATION_DEVICE_MODEL"))
(work/"runtime.txt").write_text(f"{runtime['name']}, {phone['name']}, SDK {sdk}\n")
targets = list(groups) if args.run == "all" else [args.run]
problems = []
built = False
for suite in targets:
    folder = work / suite
    folder.mkdir()
    (folder/"selected-tests.txt").write_text("\n".join(groups[suite])+"\n")
    env["TEST_RUNNER_ELSEPIN_HOME_WIDGET"] = "1" if suite.endswith("-widget") else "0"
    device = None
    result = folder / "UI.xcresult"
    try:
        device = subprocess.check_output(["xcrun","simctl","create","Elsepin disposable "+suite,
              phone["identifier"],runtime["identifier"]],env=env,text=True).strip()
        if not re.fullmatch(r"[0-9a-fA-F-]{36}", device):
            device = None
            raise ValueError("Missing newly created simulator identifier")
        build = ["xcodebuild","-project","ElsepinValidation.xcodeproj","-scheme","Elsepin",
                 "-configuration","Debug","-destination","platform=iOS Simulator,id="+device,
                 "-derivedDataPath",str(work/"DerivedData"),"-parallel-testing-enabled","NO",
                 "CODE_SIGNING_ALLOWED=YES","CODE_SIGN_IDENTITY=-","CARGO_NET_OFFLINE=true"]
        if not built:
            command(build+["build-for-testing"],work/"build.log")
            built = True
        command(["xcrun","simctl","boot",device],timeout=180)
        command(["xcrun","simctl","bootstatus",device,"-b"],timeout=660)
        selectors = ["-only-testing:ElsepinValidationUITests/"+case for case in groups[suite]]
        command(build+["-resultBundlePath",str(result),"-test-timeouts-enabled","YES",
                 "-default-test-execution-time-allowance","600","-maximum-test-execution-time-allowance","900",
                 *selectors, "test-without-building"], folder/"ui-tests.log")
    except (subprocess.SubprocessError, ValueError) as exc:
        print("Incomplete group",suite,exc)
        problems.append(suite)
    finally:
        if device:
            for action in ("shutdown","delete"):
                completed = subprocess.run(["xcrun","simctl",action,device],env=env)
                if action == "delete" and completed.returncode:
                    problems.append(suite+" simulator cleanup")
        if (result/"Info.plist").exists():
            try:
                command(["xcrun","xcresulttool","export","attachments","--path",str(result),
                         "--output-path",str(folder/"attachments")], folder/"export.log")
            except subprocess.SubprocessError:
                problems.append(suite+" export")
        else:
            problems.append(suite+" no result bundle")
        if not report(folder):
            problems.append(suite+" missing, skipped, repeated or failed tests")
    if not built:
        break
print("Review every available frame manually using qa/REVIEW.md. Private evidence", work)
if problems:
    sys.exit("Incomplete validation · " + ", ".join(problems))
