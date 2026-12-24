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


def attempts(directory):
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
                history = results.get(f"{suite}/{name}")
                if history is None:
                    continue
                if result == "started":
                    history.append("incomplete")
                elif history and history[-1] == "incomplete":
                    history[-1] = result
                else:
                    history.append(result)
    return results


def record_outcomes(directory):
    results = attempts(directory)
    (directory / "outcomes.json").write_text(json.dumps(results, indent=2) + "\n")
    print("### Selected UI tests\n")
    for test, history in results.items():
        print(f"- `{test}` — {' → '.join(history) or 'no result'}")


def check_results(directory):
    """Xcode silently ignores -only-testing selectors absent from a compiled bundle."""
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
    action.add_argument("--outcomes", type=Path)
    args = parser.parse_args()
    if args.check_results:
        check_results(args.check_results)
    elif args.outcomes:
        record_outcomes(args.outcomes)
    elif args.suite:
        print(*selection(args.suite), sep="\n")
    else:
        print(json.dumps(report(args.appearances), indent=2))
