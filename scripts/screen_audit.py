"""Select bounded native UI journeys and report actual screen appearances by source site."""
import argparse
from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[1]
JOURNEYS = {
    "setup": """
    NoAccountWelcomeOpensMapLibraryAndAppearance
    FirstLaunchCanDeferSetupAndSaveASearchedPin
    PairFromBlockedRouteSurvivesHomeAndKeepsPreview
    PairingStaysOpenFromSettingsAndDoctor
    DoctorRetriesOnceWithoutSendingLocation
    PendingClearAndRetryStayOnMap
    InterruptedRouteWaitsForReview
    DoctorShowsLastAcceptedUpdateOnRelaunch
    """,
    "map": """
    InterfaceScaleUpdatesLayoutAcrossTabsAndPersists
    MapOptionsPreservesStyleAndPresentation
    MinimalMapRetainsActiveRouteStatusPauseAndStopAndRestoresTools
    SearchSubmitFailureAndRetry
    SearchInterruptedWhilePendingThenReplaced
    SimplePreviewRejectsLateDirectionsAndKeepsStop
    BookmarkSavesFixedPinAndReopensWithoutRenaming
    UndoTeleportRequiresConfirmationAndDoesNotChain
    SimpleMapKeepsPausedRoutePauseAndStopThroughViewSwitches
    """,
    "library": """
    LibraryEmptyState
    LibraryFoldersAndCategorySelection
    LibraryCategoriesScrollWithSavedRoutes
    RecentlyDeletedSelectionSpansLibraryCategories
    AreaCornerHoldAndUndoInBothMaps
    ScheduleEditAndCancelReminder
    ArriveByRestoresTimingAndKeepsManualStart
    ReminderOffersReviewWithoutStarting
    """,
    "planner": """
    StartingPointCanDropNewPinAndCancelWithoutChangingRoute
    PreviewVisitsStartStopsFinishAndOverview
    UnavailableWalkCanSwitchToDrive
    CompactRouteDestinationIsPassiveAndMenuOpensDetails
    PausedRouteCanAddAStopAheadAndChangeItsWait
    DragStopsAndPreviewMotion
    InlineNewLegDirectionsRecalculatesOnceAndPreservesSavedStops
    ReopenedLegKeepsRecalculatedPathAndSpeedWithoutRestoreToggle
    """,
    "drive": """
    SimulatedTrafficBeforeStarting
    TurnOffTrafficDuringDrive
    RouteOffersLocalStateMap
    MissingStretchSpeeds
    ManualSpeedAndReturnToLimits
    SimpleUnmappedDriveLetsYouSetSpeedFromTheMap
    MixedLegUsesIncomingSettingsAndUnchangedDonePreservesSections
    SavedLegModeAndCustomSpeedsSurviveReopening
    """,
    "sharing": """
    SharedApplePinOpensForReviewWithoutMovement
    SharedGoogleTextOpensForReviewWithoutMovement
    DownloadedGPXOpensFromLibraryWithoutStarting
    RootImportOpensActualPlannerAfterReview
    FailureRetryAndCancellationNeverReplaceEditor
    SavedPlaceRecoveryPreviewsAndRestoresValidatedCopy
    SolidTabsLeaveSettingsAndPastedBackupReviewReachable
    ExportCancelAndRepeatedTapsPresentOneConfirmation
    """,
    "widgets": """
    LockShortcutsAndLiveProgress
    EmptyStateAndCancellation
    CreateMixSwapAndPersist
    SavedWidgetRouteHandoff
    WidgetStartingPinOpensWithoutSendingLocation
    WidgetThemeAndLayoutAreIndependentOfTheApp
    RepairMissingTileKeepsOtherSlotsAndExplainsSharedEdits
    """,
    "support": """
    ProblemReportBackDoesNotShareOrStartMovement
    CloudHelperNeedsBothFieldsAndCanBackOut
    WindowsHelperCanExitWithoutImportingOrPairing
    BuiltInVPNMapAndSettingsOpenTheSameServiceStatus
    FreshCellularTeleportExplainsWiFiBeforeStarting
    HeldLocationReopensUnverifiedUntilExplicitStop
    UnconfirmedClearStopsLocallyAndOffersRetryWithoutRepeatAlert
    SavedRouteStartsFromPreviewAndReconnectsPaused
    ConfirmedRoutePlaybackTracksSelectedPaceAndResume
    RouteSearchCoversStartMiddleAndDestination
    SandWithGlassAndTour
    """,
    "sheets": """
    MapsReviewSavesMixedLegsInOneBuild
    FirstQuizAllowsMultipleSelectionsBeforeContinuing
    ReviewAndJumpBeforeUpcomingTurn
    MovingMarkerUsagePickerRoundTrip
    DrawnRouteAndCustomLegSurviveRelaunch
    """,
    "catalog": """
    SettingsEnabledRowsAndDividers
    SettingsEnabledRowsInDarkMode
    PanelShortcutsReorderAndRemoveWithoutPersistentDeleteButtons
    MapAndMovementShowsUndoAndPower
    ResetReviewShowsLossAndRetentionBeforeConfirming
    """,
}


def selection(suite):
    methods = {}
    for path in sorted((ROOT / "Validation/UITests").glob("*UITests.swift")):
        for method in re.findall(r"\bfunc test(\w+)\(", path.read_text()):
            methods.setdefault(method, []).append(path.stem)
    result = []
    for method in JOURNEYS[suite].split():
        if len(methods.get(method, [])) != 1:
            raise ValueError(f"Missing or ambiguous journey {method}")
        result.append(f"{methods[method][0]}/test{method}")
    if not result or len(set(result)) != len(result):
        raise ValueError(f"Invalid audit selection for {suite}")
    return result


def test_methods(code):
    return re.findall(r"^\s*(?:@MainActor\s+)?func\s+(test\w+)\s*\(", code, re.MULTILINE)


def check_swift_selection(value):
    """Swift test classes can share a file or declare methods in extensions."""
    if not re.fullmatch(r"[A-Za-z0-9_]+Tests/test[A-Za-z0-9_]+", value):
        raise ValueError("Expected one Swift Class/testMethod")
    if value == "PlaceSearchCacheTests/testReleaseKeyConstructionAndFullCacheLookupLatency":
        raise ValueError(f"Release-only benchmark. Run swift test -c release --filter {value}")
    suite, method = value.split("/")
    for path in (ROOT / "Tests").glob("*.swift"):
        code = path.read_text(encoding="utf-8")
        if method not in code:
            continue
        parts = re.split(r"^(?:@MainActor\s+)?(?:final\s+)?(?:class|extension)\s+(\w+Tests)\b", code, flags=re.MULTILINE)
        for name, body in zip(parts[1::2], parts[2::2]):
            if name == suite and method in test_methods(body):
                return
    raise ValueError(f"Unknown Swift test {value}")


def swift_selection(value):
    methods = value.split(",")
    if len(set(methods)) != len(methods):
        raise ValueError("Duplicate Swift test in the selection")
    for method in methods:
        check_swift_selection(method)
    return methods


def swift_filter(value):
    return r"(^|[.])(" + "|".join(map(re.escape, swift_selection(value))) + r")$"


def check_swift_log(value, path, *, exact=False):
    """A green Debug suite can omit a conditionally compiled Swift test."""
    requested = swift_selection(value)
    text = path.read_text(errors="replace")
    pattern = r"Test Case '-\[(?:\w+\.)?(\w+) (\w+)\]' (started|passed|failed|skipped)\b"
    events = {}
    for suite, method, state in re.findall(pattern, text):
        events.setdefault(f"{suite}/{method}", []).append(state)
    for case in requested:
        states = events.get(case, [])
        if states != ["started", "passed"]:
            raise ValueError(f"{case} requires one start and one pass, got {states}")
    if exact:
        extra = events.keys() - set(requested)
        if extra:
            raise ValueError(f"Unexpected Swift tests: {sorted(extra)}")
        # A class subtotal can match the request even when the final suite
        # was interrupted. Require the aggregate after the selected suite.
        suites = re.findall(r"Test Suite 'Selected tests' (\w+)", text)
        if suites != ["started", "passed"]:
            raise ValueError(f"Missing or repeated selected XCTest suite: {suites}")
        summary = text.split("Test Suite 'Selected tests' passed", 1)[1]
        totals = re.findall(r"\bExecuted [^\r\n]*", summary)
        if len(totals) != 1 or not re.fullmatch(
            rf"Executed {len(requested)} tests?, with 0 failures? \(0 unexpected\)(?: in [\d.]+ \([\d.]+\) seconds)?\s*",
            totals[0],
        ):
            raise ValueError("Missing successful XCTest total for the Swift selection")


def focused_selection(value, *, runtime=""):
    """Reject a bad batch before it occupies a Mac. Never expand a selector."""
    if runtime and not re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", runtime):
        raise ValueError("Expected an installed simulator version, for example 26.5")
    requested = value.split(",")
    if len(set(requested)) != len(requested):
        raise ValueError("Duplicate UI test in the selection")
    if sum(case.endswith("FromHomeScreenGallery") for case in requested) > 1:
        raise ValueError("Each Home Screen installation needs a fresh simulator")
    methods = {}
    for case in requested:
        if not re.fullmatch(r"[A-Za-z0-9_]+UITests/test[A-Za-z0-9_]+", case):
            raise ValueError("Expected a comma-separated list of Class/testMethod entries")
        suite, name = case.split("/")
        if suite not in methods:
            path = ROOT / "Validation/UITests" / f"{suite}.swift"
            if not path.is_file():
                raise ValueError(f"Unknown UI test class {suite}")
            code = path.read_text(encoding="utf-8")
            if not re.search(rf"\bclass\s+{suite}\b", code):
                raise ValueError(f"Missing UI test class {suite}")
            methods[suite] = test_methods(code)
        if methods[suite].count(name) != 1:
            raise ValueError(f"Unknown or ambiguous UI test {case}")
        if case == "AreaSearchUITests/testLiveMapKitSearchInNewYorkAndBoston":
            raise ValueError("The live search adapter requires the single focus")
        if (runtime and int(runtime.split(".")[0]) < 27 and case in (
                "ElsepinFlowUITests/testPairFromBlockedRouteSurvivesHomeAndKeepsPreview",
                "ElsepinFlowUITests/testPairingStaysOpenFromSettingsAndDoctor")):
            raise ValueError(f"{case} requires iOS 27 or later")
        if name in ("testRecordLockForSystemUninstall", "testFreshSystemInstallationOpensWelcome"):
            raise ValueError("The uninstall and reinstall checks require the phone-legal focus")
    # Built-in tunnel controls change the compiled app and two of the
    # public setup tests would silently execute different assertions.
    if any(case.startswith(("ElsepinFlowUITests/testDirectWiFiFixture",
                            "ElsepinFlowUITests/testBuiltInVPN",
                            "ElsepinFlowUITests/testBuiltInTunnel")) for case in requested):
        for public in ("testLocalVPNTunnelWithoutURLHandlerCanFinishSetup",
                       "testDevelopmentTunnelSettingsHasOneProviderActionAndAdvancedAddress"):
            if f"ElsepinFlowUITests/{public}" in requested:
                raise ValueError(f"Run {public} separately from built-in tunnel checks to verify the public controls")
    return requested


def sites():
    result = {}
    for path in sorted((ROOT / "Elsepin").rglob("*.swift")):
        for line, source in enumerate(path.read_text().splitlines(), 1):
            if ".loggedNavigationTitle(" in source:
                key = f"{path.name}-{line}"
                if key in result:
                    raise ValueError(f"Ambiguous screen ID {key}")
                result[key] = f"{path.relative_to(ROOT)}:{line}"
    return result


def report(directory):
    known = sites()
    seen = {item.name for item in directory.glob("*")} & known.keys()
    return {"mounted": sorted(known[key] for key in seen),
            "unobserved": sorted(known[key] for key in known.keys() - seen)}


def attempts(directory, *, strict=False, durations=None):
    """Keep partial results, including unfinished retries, even if Xcode hung."""
    selected = (directory / "selected-tests.txt").read_text().splitlines()
    if not selected or any(not re.fullmatch(r"\w+UITests/test\w+", test) for test in selected):
        raise ValueError("Empty or invalid selection")
    results = {test: [] for test in selected}
    log = directory / "ui-tests.log"
    if log.is_file():
        with log.open(errors="replace") as lines:
            for line in lines:
                match = re.search(r"Test Case '-\[(?:\w+\.)?(\w+UITests) (test\w+)\]' (started|passed|skipped|failed)\b", line)
                if not match:
                    continue
                suite, name, result = match.groups()
                key = f"{suite}/{name}"
                if durations is not None and result != "started":
                    seconds = re.match(r" [(]([0-9]+(?:[.][0-9]+)?) seconds?[)]", line[match.end():])
                    if seconds:
                        durations.setdefault(key, []).append(seconds[1])
                history = results.get(key)
                if history is None:
                    if not strict:
                        continue
                    history = results[key] = ["unexpected test"]
                if result == "started":
                    history.append("incomplete")
                elif history and history[-1] == "incomplete":
                    history[-1] = result
                elif strict:
                    history.append(f"{result} without start")
                else:
                    history.append(result)
    return results


def record_outcomes(directory, *, requested=""):
    # Keep every partial history visible in both the small artifact and summary.
    elapsed = {}
    results = attempts(directory, strict=True, durations=elapsed)
    (directory / "outcomes.json").write_text(json.dumps(results, indent=2) + "\n")
    print("### Selected UI tests\n")
    for test, history in results.items():
        # Missing or repeated attempts have no single trustworthy duration.
        timing = ""
        if len(history) == 1 and history[0] in ("passed", "failed") and len(elapsed.get(test, [])) == 1:
            timing = f" ({elapsed[test][0]} s)"
        print(f"- `{test}` — {' → '.join(history) or 'no result'}{timing}")
    if requested:
        selected = focused_selection(requested)
        if list(results) != selected:
            print("\nSelection mismatch. Review the log before rechecking.")
            return
        pending = [test for test in selected if results[test] != ["passed"]]
        if pending:
            print(f"\nReview these cases before rechecking. No automatic rerun.\n\n`{','.join(pending)}`")


def check_results(directory, *, expected=None):
    """Xcode silently ignores -only-testing selectors absent from a compiled bundle."""
    if expected is not None:
        if (directory / "selected-tests.txt").read_text().splitlines() != expected:
            raise ValueError("The recorded selection differs from the request")
        for test, states in attempts(directory, strict=True).items():
            if states != ["passed"]:
                raise ValueError(f"{test} requires a single clean pass, got {states}")
        return
    histories = attempts(directory)
    selected = set(histories)
    outcomes = {name: states[-1] for name, states in histories.items() if states and states[-1] != "incomplete"}
    missing = sorted(selected - outcomes.keys())
    if missing:
        raise ValueError(f"No XCTest result for {missing}")
    for name in sorted(selected):
        if outcomes[name] == "skipped":
            print(f"::warning::XCTest skipped {name}")
        elif outcomes[name] != "passed":
            raise ValueError(f"Last attempt failed for {name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--suite", choices=JOURNEYS)
    action.add_argument("--appearances", type=Path)
    action.add_argument("--check-results", type=Path)
    action.add_argument("--selected-ui", help="Check exact comma-separated UI methods before dispatch")
    action.add_argument("--selected-swift", help="Print a SwiftPM filter for exact comma-separated Swift methods")
    action.add_argument("--outcomes", type=Path)
    action.add_argument("--swift-log", type=Path, help="Verify --swift-test ran once in a macOS XCTest log")
    parser.add_argument("--requested", default="", help="Original focused list for the --outcomes recheck summary")
    parser.add_argument("--results", type=Path, help="Verify a focused UI result directory or Swift log")
    parser.add_argument("--swift-test", help="Check optional comma-separated companion Swift methods")
    parser.add_argument("--runtime", default="", help="Optional exact iOS simulator version")
    args = parser.parse_args()
    if args.requested and not args.outcomes:
        parser.error("--requested requires --outcomes")
    if args.swift_log and not args.swift_test:
        parser.error("--swift-log requires --swift-test")
    if args.results and args.selected_ui is None and args.selected_swift is None:
        parser.error("--results requires --selected-ui or --selected-swift")
    if (args.runtime or (args.swift_test and not args.swift_log)) and args.selected_ui is None:
        parser.error("--runtime requires --selected-ui. Use --swift-test with --selected-ui or --swift-log")
    if args.swift_log:
        check_swift_log(args.swift_test, args.swift_log)
    elif args.selected_swift is not None:
        if args.results:
            check_swift_log(args.selected_swift, args.results, exact=True)
        else:
            print(swift_filter(args.selected_swift))
    elif args.selected_ui is not None:
        if args.swift_test:
            swift_selection(args.swift_test)
        methods = focused_selection(args.selected_ui, runtime=args.runtime)
        if args.results:
            check_results(args.results, expected=methods)
        print(*methods, sep="\n")
    elif args.check_results:
        check_results(args.check_results)
    elif args.outcomes:
        record_outcomes(args.outcomes, requested=args.requested)
    elif args.suite:
        print(*selection(args.suite), sep="\n")
    else:
        print(json.dumps(report(args.appearances), indent=2))
