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
    RestorePreviousPathAfterReopeningKeepsNewSpeed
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


def check_results(directory):
    """Xcode silently ignores -only-testing selectors absent from a compiled bundle."""
    selected = set((directory / "selected-tests.txt").read_text().splitlines())
    if not selected or "" in selected:
        raise ValueError("Empty selection")
    log = (directory / "ui-tests.log").read_text(errors="replace")
    outcomes = {}
    for suite, name, result in re.findall(
        r"Test Case '-\[(?:\w+\.)?(\w+UITests) (test\w+)\]' (passed|skipped|failed)\b", log
    ):
        outcomes[f"{suite}/{name}"] = result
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
    args = parser.parse_args()
    if args.check_results:
        check_results(args.check_results)
    elif args.suite:
        print(*selection(args.suite), sep="\n")
    else:
        print(json.dumps(report(args.appearances), indent=2))
