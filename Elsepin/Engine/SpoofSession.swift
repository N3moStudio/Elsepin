import CoreLocation
import Combine
import Foundation
import Network
import MapKit
import UIKit
import UserNotifications
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
import OSLog
#endif

enum SpoofStatus: Equatable {
    case idle, connecting, active, reconnecting, stopping, unverified
    case dropped(String)

    var phase: SessionPhase {
        switch self {
        case .idle: return .idle
        case .connecting: return .connecting
        case .active: return .active
        case .reconnecting: return .reconnecting
        case .stopping: return .stopping
        case .unverified: return .unverified
        case .dropped: return .disconnected
        }
    }
    var label: String { phase.title }
    var isDropped: Bool { if case .dropped = self { return true }; return false }
}

/// Acknowledgements are always recorded at transport cadence. The map and
/// diagnostics can subscribe without refreshing every tab for each joystick write.
@MainActor final class SessionLocationEvidence {
    @Published fileprivate(set) var coordinate: CLLocationCoordinate2D?
    @Published fileprivate(set) var confirmedAt: Date?
}

struct RouteMarkerPresentation {
    let routeID: UUID
    let generation: Int
    let travel: RouteMarkerTravel
    let endpoint: RoutePoint
    let acknowledgedAt: TimeInterval
}

@MainActor
final class SpoofSession: ObservableObject {
    @Published private(set) var status: SpoofStatus = .idle {
        didSet {
            if status != oldValue {
                if status.isDropped {
                    forgetTeleports()
                    // Both an explicit failure and an evidence timeout end cloud monitoring.
                    RemoteFindMyController.shared.stop()
                }
                stopInterval = nil
                routeSpeedSamples.reset()
                routeConnection.signal()
                routeControls.signal()
            }
        }
    }
    @Published var pin: CLLocationCoordinate2D?
    @Published private(set) var pinIsPreview = false
    @Published private var storedAreas = try? StoredAreas.read(in: AppDataWorkspace.shared.context)
    var namedAreas: [NamedArea] { storedAreas?.values ?? [] }
    var areaReadFailed: Bool { storedAreas == nil }
    @Published private var chosenNames: [SessionSpotName] = []
    @Published private(set) var activeSavedTripID: UUID?
    @Published private(set) var previewSpotName: SessionSpotName?
    @Published private(set) var sessionSpotName: SessionSpotName?
    private(set) var pinSelectionID = UUID()
    @Published private(set) var deviceLocationFix: CLLocation?
    let locationEvidence = SessionLocationEvidence()
    // Only the moving map annotation subscribes. Frame updates stay in that view.
    let routeMarkerPresentation = CurrentValueSubject<RouteMarkerPresentation?, Never>(nil)
    private var routeMarkerPresentationNeeded = false
    private var lastJoystickStatusRefresh = Date.distantPast

    private(set) var simulated: CLLocationCoordinate2D? {
        get { locationEvidence.coordinate }
        set {
            if !joystickActive || newValue == nil { objectWillChange.send() }
            locationEvidence.coordinate = newValue
        }
    }
    @Published var travelMode: TravelMode = .walk
    @Published var eBikeSpeedMPH = EBikeSpeed.defaultMPH {
        didSet { AppDataWorkspace.defaults.set(EBikeSpeed.clamped(eBikeSpeedMPH), forKey: EBikeSpeed.preferenceKey) }
    }
    @Published private var modeSpeeds = AppDataWorkspace.defaults.dictionary(forKey: "locus.modeSpeeds") as? [String: Double] ?? [:] {
        didSet { AppDataWorkspace.defaults.set(modeSpeeds, forKey: "locus.modeSpeeds") }
    }
    @Published private(set) var routeJumping = false {
        didSet { if routeJumping { clearRouteMarkerPresentation() } }
    }
    @Published var smoothMovement = MovementDefaults.loadSmoothMovement(from: AppDataWorkspace.defaults) {
        didSet { AppDataWorkspace.defaults.set(smoothMovement, forKey: "locus.smoothMovement") }
    }
    // The persisted value is a default for future plans/backups. A route's
    // prepared/recovered choice and in-flight edits must never overwrite it.
    @Published private var routeSmoothMovement: Bool?
    var currentSmoothMovement: Bool { routeSmoothMovement ?? smoothMovement }
    private var motionSpeed = 0.0
    private var routeSpeedSamples = RouteSpeedSamples()
    private var speedRevision = 0 {
        didSet { routeSpeedSamples.reset() }
    }
    @Published private var usualSpeeds = AppDataWorkspace.defaults.dictionary(forKey: UsualSpeedRules.preferenceKey) as? [String: Double] ?? [:] {
        didSet { AppDataWorkspace.defaults.set(usualSpeeds, forKey: UsualSpeedRules.preferenceKey) }
    }
    // The map matches this distance to a confirmed coordinate receipt.
    // A pending write on its own is never evidence of movement.
    private(set) var pendingRouteTarget: Double?
    var speedReadingExpiry: TimeInterval? { routeSpeedSamples.expiresAt }
    var currentRouteSpeed: Double? {
        guard let journey, !routeJumping, !routeStopping, !recoveringRoute, !restoredRouteAwaitingConnection,
              !stopInFlight, pendingSeek == nil else { return nil }
        return routeSpeedSamples.reading(at: ProcessInfo.processInfo.systemUptime, state: journey.state,
                                         connected: effectivePhase == .active)
    }
    @Published private(set) var stopProgress = RouteStopProgress()
    @Published private(set) var jumpUndo: RouteJumpUndo?
    @Published private(set) var routeSeekCompletion: RouteSeekCompletion?
    var pendingRouteSeekID: UUID? { pendingSeek?.trace.id }
    private var displacedWrite: (coordinate: CLLocationCoordinate2D, metres: Double)?
    private var pendingSeek: (selection: AcceptedRouteSeek, wasPaused: Bool, restore: RouteJumpUndo?, trace: RouteDiagnosticAttempt)? {
        didSet {
            routeSpeedSamples.reset()
            stopInterval = nil
            if pendingSeek != nil {
                // Finish asynchronously. Checking a failed receipt here could
                // revoke the session halfway through queuing Jump or Undo.
                closePausedRefresh()
                idleRefreshWorker?.cancel()
            }
            if pendingSeek == nil, let write = displacedWrite {
                // Cancelled or failed seek: display the last point the phone actually accepted.
                displacedWrite = nil
                simulated = write.coordinate
                journey?.confirmPosition(write.metres)
            }
            routeControls.signal()
        }
    }
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @Published private(set) var validationHeartbeatReport = ""
    var validationSessionIsForeground: Bool { appActive }
    private(set) var validationFirstWait: (foreground: Bool, seconds: TimeInterval, timedRefreshID: UUID?)?
    var validationRefreshPhases: String {
        guard let first = validationFirstWait?.timedRefreshID else { return "none" }
        guard let writer = pausedRefresh, !writer.closing, !writer.failed,
              writer.fresh(at: Date()) else { return "timed" }
        if routePaused, stopProgress.currentID == nil, writer.owner == .timedStop, writer.id == first {
            return "timed,paused"
        }
        return writer.owner == .arrivedRoute && writer.id != first ? "timed,arrived" : "timed"
    }

    /// Expire only the simulator's last acknowledgment. The normal monitor must
    /// revoke the old writer and retain the same trip for the Stop review.
    func validationExpireRouteEvidence() -> Bool {
        guard ValidationFixture.enabled, ValidationFixture.scenario == "route-stop-loss",
              appActive, routeActive, !routePaused, isSpoofing, !isStopping,
              let routeID = activeRoute?.id, lastConfirmedAt != nil else { return false }
        let previous = (session: sessionID, epoch: epoch, writer: writeToken)
        lastConfirmedAt = Date().addingTimeInterval(-connectionEvidenceLifetime - 1)
        checkEvidence()
        return status.isDropped && canRetryConnection && sessionID == previous.session
            && activeRoute?.id == routeID && epoch != previous.epoch
            && !SessionLifetime.shared.acceptsWrite(previous.writer)
    }
    #endif
    private var waitRevision = 0 {
        didSet {
            monitorSchedule.stopWaitChanged(paused: routePaused, in: .shared)
            stopInterval = nil
            routeControls.signal()
        }
    }
    private var stopInterval: RouteStopProgress.WaitInterval?

    // A pause can arrive partway through a one-second foreground wait. Consume
    // the active fraction once before checkpointing. Never count suspended time.
    private func settleStopInterval(removing delays: [RouteStop] = []) {
        guard stopInterval != nil || !delays.isEmpty else { return }
        let canCount = !routePaused && pendingSeek == nil && effectivePhase == .active
        let now = ProcessInfo.processInfo.systemUptime
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if let pending = stopInterval, canCount, stopProgress.currentID == pending.id,
           !delays.contains(where: { $0.id == pending.id }), now - pending.start > pending.scheduled + 0.25 {
            let elapsed = now - pending.start
            let foreground = pending.foreground && appActive
            Logger(subsystem: "ElsepinValidation", category: "Session").error(
                "LATE_STOP_TICK elapsed_s=\(elapsed, privacy: .public) requested_s=\(pending.scheduled, privacy: .public) foreground=\(foreground, privacy: .public)")
        }
        #endif
        stopProgress.settleInterval(&stopInterval, now: now, canCount: canCount,
                                    foreground: appActive, removing: delays)
    }

    @Published private(set) var routeActive = false
    private var pauseRevision: UInt64 = 0
    @Published private(set) var routePaused = false {
        didSet {
            if routePaused != oldValue {
                pauseRevision &+= 1
                if !routePaused { closePausedRefresh() }
                routeSpeedSamples.reset()
                routeControls.signal()
            }
            if routePaused { clearRouteMarkerPresentation() }
        }
    }
    @Published private(set) var routeStopping = false
    @Published private(set) var routeSectionSettingsEnabled = false
    private var sectionSpeedOverrides: [UUID: Double] = [:]
    private var appliedSectionID: UUID?
    @Published private(set) var activeRoute: PlannedRoute?
    @Published private(set) var journey: JourneyProgress?
    @Published var mapStyleIndex: Int = 0 {
        didSet {
            let clamped = min(2, max(0, mapStyleIndex))
            if clamped != mapStyleIndex { mapStyleIndex = clamped; return }
            AppDataWorkspace.defaults.set(clamped, forKey: "locus.mapStyle")
        }
    }
    @Published var lastError: String?
    @Published private(set) var isBusy = false
    @Published private(set) var joystickActive = false
    private(set) var lastConfirmedAt: Date? {
        get { pausedRefresh?.confirmed ?? locationEvidence.confirmedAt }
        set {
            // The app-wide status reads in seconds. Movement, persistence and
            // diagnostics still consume each individual acknowledgement.
            let date = newValue ?? .distantPast
            if !joystickActive || newValue == nil || abs(date.timeIntervalSince(lastJoystickStatusRefresh)) >= 1 {
                objectWillChange.send()
                lastJoystickStatusRefresh = date
            }
            locationEvidence.confirmedAt = newValue
        }
    }
    @Published private(set) var startedAt: Date?
    @Published private(set) var autoStopDeadline: Date?
    @Published private(set) var nextCheckIn: Date?
    @Published private(set) var checkInDue = false
    private var safety: SessionSafety?
    private var safetyWake: Task<Void, Never>?
    private var safetyGeneration = UUID()
    @Published var autoStopTriggered = false
    private var automaticStop = false
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    private var injectedSafetyBoundary = false
    private var nextEvidenceCheck: TimeInterval?
#endif
    var mapLowPower: Bool { preferences.mapPower.enabled(systemLowPower: lowPower) }
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var notificationPermission = false
    // Legacy storage key is retained; nil favorite flags mean an older favorite.
    @Published private var storedPins: StoredPins?
    var savedPins: [SavedPlace] { storedPins?.values ?? [] }
    var pinReadFailed: Bool { storedPins == nil }
    @Published private(set) var savedPinRecoveryCount = 0
    @Published private(set) var recentRoutes: [RecentRoute] = [] {
        didSet {
            if let failedRecentRoute, !recentRoutes.contains(failedRecentRoute) { self.failedRecentRoute = nil }
        }
    }
    @Published private(set) var failedRecentRoute: RecentRoute?
    private var recentRouteDeletion: Task<Void, Never>?
    @Published var completedTrips: [CompletedTrip] = []
    var tripRun = TripRun()
    private let recentRouteStore = RecentRouteStore()
    @Published private(set) var recentHistoryClearFailure: String?
    @Published private(set) var recentRouteReadFailed = false
    @Published var completedHistoryReadFailed = false
    var favorites: [SavedPlace] { savedPins.filter(\.isFavorite) }
    @Published var recents: [SavedPlace] = []
    @Published private(set) var recentPinRecoveryCount = 0

    let verification = LocationVerificationController()
    var remoteCheckSessionRequested: Bool { sessionRequested && !stopInFlight && !status.isDropped }
    let recovery = TripRecoveryStore(deferLaunchRead: true)
    @Published private(set) var preparingRecovery = false
    let reliability = ReliabilityRecorder()
    @Published private(set) var recoveryAvailable = false
    @Published private(set) var automaticRecoveryPending = false
    @Published private(set) var recoveryConnectionMessage: String?
    @Published private(set) var recoveringRoute = false
    private var recoveryMonitor: NWPathMonitor?
    private var recoveryMonitorID = UUID()
    @Published var arrivalChoice: ArrivalChoice = .stay {
        didSet { saveTripCheckpoint(force: true) }
    }
    @Published private(set) var nextRoutePlan: NextRoutePlan?
    @Published private(set) var nextRouteDueAt: Date?
    private var nextRouteTask: Task<Void, Never>?
    let preferences = SessionPreferences.shared
    let activity = SessionActivityController.shared
    private var sessionID = UUID()
    private var epoch = 0 {
        didSet {
            closePausedRefresh()
            idleRefreshWorker?.cancel()
            idleRefreshWorker = nil
            monitorSchedule.pausedRefreshID = nil
            forgetTeleports()
        }
    }
    private var lastOrdinaryTeleport: RoutePoint?
    private var undoExpiry: Task<Void, Never>?
    @Published private(set) var teleportUndo: TeleportUndo?
    private func forgetTeleports() {
        lastOrdinaryTeleport = nil
        undoExpiry?.cancel()
        undoExpiry = nil
        if teleportUndo != nil { teleportUndo = nil }
    }
    // A new command session can replay the same PlannedRoute value.
    var commandGeneration: Int { epoch }
    private var sessionRequested = false
    private var requiresClear = false
    private var locationMayRemainBeforeAttempt = false
    @Published private(set) var reopenedWithoutConnection = false
    private var sendInFlight = false {
        didSet { if sendInFlight != oldValue { routeConnection.signal() } }
    }
    private var activeWriteID: UUID?
    @Published private(set) var stopResult: String?
    @Published private(set) var clearUnconfirmed = false
    static let stoppedNote = "Your location may still be simulated."
    private var clearAcceptedAt: Date?
    private var clearProvider: DevelopmentProvider?
    private var deadlineClear = false
    @Published private var verificationToken: UUID?
    var clearVerificationPending: Bool { verificationToken != nil }
    private var verificationTimeout: Task<Void, Never>?
    @Published private(set) var postClearFix = PostClearFix.unknown
    var clearWasAccepted: Bool { clearAcceptedAt != nil || postClearFix == .device }
    var clearTitle: String { postClearFix == .device ? "Simulation cleared" : "Clear request accepted" }
    var clearDetail: String {
        switch postClearFix {
        case .device: return "A fresh iPhone reading no longer flags simulation. Other apps may take time to refresh."
        case .simulated: return "The latest iPhone location still reports simulation. Try clearing again."
        case .unknown: return "No fresh iPhone location verified yet. Other apps may still show the old location."
        }
    }

    private func observeClear(_ sample: CLLocation) {
        guard let accepted = clearAcceptedAt, !hasSession, !isStopping, !clearUnconfirmed else { return }
        let result = PostClearFix.classify(after: accepted, timestamp: sample.timestamp, now: Date(),
            accuracy: sample.horizontalAccuracy, simulated: sample.sourceInformation?.isSimulatedBySoftware,
            accessory: sample.sourceInformation?.isProducedByAccessory)
        recordPostClearFix(result)
    }
    private func requireClearRetry() {
        verificationTimeout?.cancel()
        verificationTimeout = nil
        verificationToken = nil
        isBusy = false
        clearAcceptedAt = nil
        clearUnconfirmed = true
        stopResult = "Clear unconfirmed"
        locationKeeper.acceptDeviceFixes = false
    }

    private func finishClear(_ token: UUID) -> Bool {
        guard SessionLifetime.shared.locationCleared(for: token) else {
            DeveloperLogStore.shared.record("clear_evidence_cleanup_failed")
            requireClearRetry()
            return false
        }
        ConnectionMethods.shared.finishRecovery()
        AppDataWorkspace.defaults.removeObject(forKey: LastAcceptedLocation.key)
        deadlineClear = false
        return true
    }

    private func recordPostClearFix(_ result: PostClearFix) {
        guard result != .unknown, clearAcceptedAt != nil, !terminating else { return }
        if result == .device {
            if let token = verificationToken {
                guard SessionLifetime.shared.acceptsClear(token), finishClear(token) else { return }
                verificationTimeout?.cancel()
                verificationTimeout = nil
                verificationToken = nil
                isBusy = false
            }
            clearAcceptedAt = nil
            clearProvider = nil
            postClearFix = .device
            stopResult = clearTitle
        } else {
            // Manual Stop may have already released the temporary provider.
            // Restore that exact route to the phone for Retry, never the pin.
            ConnectionMethods.shared.captureForRecovery(clearProvider)
            _ = SessionLifetime.shared.locationMayRemain()
            _ = SessionLifetime.shared.requestStop()
            postClearFix = .simulated
            requireClearRetry()
        }
    }

    private func waitForDeadlineFix(_ token: UUID) {
        // Keep the command marker and Stop intent until the sample arrives.
        // A relaunch at this boundary discovers a pending clear, not success.
        verificationToken = token
        isBusy = true
        verificationTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, self.verificationToken == token, SessionLifetime.shared.acceptsClear(token) else { return }
            self.requireClearRetry()
        }
    }
    @Published private var stopInFlight = false
    private let bootstrapPath = NWPathMonitor(requiredInterfaceType: .wifi)
    @Published private(set) var wifiAvailable: Bool?
    @Published private var waitingForPhone = false
    private var openingDeadline: Task<Void, Never>?
    private var clearDeadline: Task<Void, Never>?
    private var operationStartedAt: Date?
    private var lastAttemptAt = Date.distantPast
    private var lastActivityPublish = Date.distantPast
    private var warnedUnverified = false
    private var warnedFailure = false
    private var monitorTask: Task<Void, Never>?
    private let monitorSchedule = SessionMonitorSchedule()
    private var joystickTask: Task<Void, Never>?
    private var joystickOffMap = false
    private var idleRefreshWorker: Task<Void, Never>?
    private var joystickNudging = false
    private var joystickContext: (pairing: PairingStore, ticket: Int)?
    private var routeTask: Task<Void, Never>?
    private let routeControls = RouteWakeSignal()
    private let routeConnection = RouteWakeSignal()
    private var routeWorkerID = UUID()
    private var preparedRouteConfirmation: (id: UUID, didStart: () -> Void)?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    @Published private var joystickSpeedOverride: Double?
    @Published private(set) var joystickGestureID = 0
    private var joystickVector: CGVector = .zero
    // Camera changes don't publish session/UI updates or start movement.
    private var joystickMapHeading: Double = 0
    private let locationKeeper = BackgroundKeepAlive()
    private var appActive = UIApplication.shared.applicationState == .active
    private var mapLocationNeeded = false
    private var sessionLocationKeepAlive = false
    private let favoritesKey = StoredPins.storageKey
    private let recentsKey = "locus.recents"
    private var terminating = false
    private var diagnosticWriteCount = 0

    /// Read only when sampling/exporting diagnostics; never drives SwiftUI updates.
    var energySnapshot: [String: String] {
        ["location_writes_total": String(diagnosticWriteCount), "route_worker": String(routeTask != nil),
         "joystick_timer": String(joystickTask != nil), "connection_monitor": String(monitorTask != nil),
         "recovery_monitor": String(automaticRecoveryPending), "map_visible": String(mapLocationNeeded),
         "background_location": String(sessionLocationKeepAlive), "location_manager": locationKeeper.diagnosticState,
         "phase": effectivePhase.rawValue, "stop_pending": String(stopInFlight),
         "check_interval_seconds": String(preferences.connectionCheckSeconds)]
    }

    init() {
        // Start the one-shot read before loading the other local collections.
        // Keep the previous process's settled point single-use even on a slow launch.
        let settledExit = recovery.resumePolicy.consumeSettledExit()
        let launchEpoch = epoch
        preparingRecovery = recovery.beginLaunchRead(ifCurrent: { [weak self] in
            guard let self else { return false }
            return self.epoch == launchEpoch && !self.terminating && !self.stopInFlight
                && !self.sessionRequested && !self.routeActive && self.journey == nil && !self.pinIsPreview
        }, completion: { [weak self] loaded in
            guard let self, !self.terminating else { return }
            if loaded { self.restoreLaunchTrip(settledExit: settledExit) }
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            ValidationRecoveryTrace.complete(self)
            #endif
            self.preparingRecovery = false
        })
        if let saved = AppDataWorkspace.defaults.object(forKey: EBikeSpeed.preferenceKey) as? Double {
            eBikeSpeedMPH = EBikeSpeed.clamped(saved)
        } else { eBikeSpeedMPH = UsualSpeedRules.value(for: .eBike, stored: usualSpeeds) }
        for mode in TravelMode.allCases where mode != .eBike && modeSpeeds[mode.rawValue] == nil {
            modeSpeeds[mode.rawValue] = UsualSpeedRules.value(for: mode, stored: usualSpeeds)
        }
        mapStyleIndex = min(2, max(0, AppDataWorkspace.defaults.integer(forKey: "locus.mapStyle")))
        storedPins = StoredPins.loadForSession(in: AppDataWorkspace.shared.context)
        recents = SavedPlace.loadRecents(retention: preferences.recentHistoryRetention, saveEnabled: preferences.saveRecentLocations)
        reloadRecentRouteHistory()
        // Never adopt the old app process's green status after a crash/relaunch.
        if SessionLifetime.shared.previousLocationMayRemain {
            // An admitted write can outlive its completion callback. Recovery
            // must use only the persisted running schedule, never another arm.
            preferences.nextAutoStopMinutes = 0
        }
        if SessionLifetime.shared.stopPending {
            // Honor the explicit Stop before dropping an orphaned flag. A
            // pre-Stop checkpoint must not reappear on a subsequent launch.
            recovery.discard()
            SessionLifetime.shared.reconcileStopEvidence()
            stopResult = "Stopped"
            clearUnconfirmed = SessionLifetime.shared.previousLocationMayRemain
            lastConfirmedAt = LastAcceptedLocation.load(from: AppDataWorkspace.defaults)?.acceptedAt
        } else if SessionLifetime.shared.previousLocationMayRemain {
            requiresClear = true
            reopenedWithoutConnection = true
            if let accepted = LastAcceptedLocation.load(from: AppDataWorkspace.defaults) {
                simulated = accepted.point.coordinate
                pin = simulated
                lastConfirmedAt = accepted.acceptedAt
            }
            DeveloperLogStore.shared.record("unfinished_session_on_launch", ["meaning": "Previous location may remain; old process connection is unavailable."])
            status = .unverified
        }
        bootstrapPath.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied && path.usesInterfaceType(.wifi)
            Task { @MainActor in if self?.wifiAvailable != available { self?.wifiAvailable = available } }
        }
        bootstrapPath.start(queue: DispatchQueue(label: "com.n3mostudio.shift.bootstrap-wifi"))
        locationKeeper.acceptDeviceFixes = !requiresClear && !clearUnconfirmed
#if !(ELSEPIN_UI_TESTING && targetEnvironment(simulator))
        locationKeeper.onPostClearSample = { [weak self] fix in self?.observeClear(fix) }
#endif
        locationKeeper.onDeviceLocation = { [weak self] fix in self?.deviceLocationFix = fix }
        SessionNotifications.shared.install()
        RemoteFindMyController.shared.attach(self)
        CompanionClient.shared.attach(self)
        if requiresClear {
            safety = SessionSafety.restore(from: AppDataWorkspace.defaults)
            startedAt = safety?.start
        } else {
            cancelSafety()
        }
        activity.sync(id: sessionID, snapshot: nil)
        refreshSavedPlaceRecoveryCounts()
    }

    private func restoreLaunchTrip(settledExit: RoutePoint?) {
        // Restore display state before any network attempt. The saved point is
        // not a new device confirmation, and the elapsed downtime is not travel.
        if !SessionLifetime.shared.stopPending, let saved = recovery.validatedCheckpoint, let plan = saved.recoveredRoute {
            recoveryAvailable = true
            restoreTripDisplay(saved, plan: plan)
            // A throttled checkpoint may predate the last native write. Only
            // offer an automatic setup check if both records describe the same accepted point.
            automaticRecoveryPending = !SessionLifetime.shared.stopPending && requiresClear &&
                settledExit == plan.track.point(at: saved.metres) &&
                simulated.map { RoutePoint($0) == settledExit } == true &&
                recovery.resumePolicy.isEligible(saved)
        }
    }

    func discardRecovery() {
        let wasRestored = restoredRouteAwaitingConnection
        automaticRecoveryPending = false
        stopRecoveryMonitor()
        recoveryAvailable = false
        recovery.discard()
        if wasRestored { clearRouteDisplay() }
    }

    var restoredRouteAwaitingConnection: Bool { recoveryAvailable && journey != nil && !routeActive }

    func resolveLegacyTripLink(in trips: [SavedTrip]) {
        guard let saved = recovery.checkpoint, saved.linkedToLibrary == nil else { return }
        recovery.resolveLegacyLink(in: trips)
        if activeSavedTripID == saved.trip.id, recovery.checkpoint?.libraryID == nil { activeSavedTripID = nil }
    }

    private func restoreTripDisplay(_ saved: TripCheckpoint, plan: PlannedRoute) {
        activeSavedTripID = saved.libraryID
        travelMode = saved.trip.mode
        setSpeedMPH(saved.trip.speedMPH, for: saved.trip.mode)
        routeSmoothMovement = saved.trip.smoothMovement
        arrivalChoice = saved.arrival
        activeRoute = plan
        routeSectionSettingsEnabled = !plan.travelSections.isEmpty
        sectionSpeedOverrides = [:]
        appliedSectionID = nil
        journey = JourneyProgress(totalMetres: plan.track.length)
        journey?.confirmPosition(saved.metres)
        journey?.state = .paused
        stopProgress = saved.stops
        applyPlannedSection(at: saved.metres)
        pin = plan.track.point(at: saved.metres).coordinate
        pinIsPreview = false
        previewSpotName = nil
    }

    /// Observe Wi-Fi only while a launch recovery waits in an unlocked foreground.
    /// One attempt is consumed durably; errors remain manual retry, not a loop.
    func updateAutomaticRecovery(pairing: PairingStore, allowed: Bool) {
        guard automaticRecoveryPending else {
            if !allowed || !appActive { stopRecoveryMonitor() }
            return
        }
        if !recovery.resumePolicy.isEligible(recovery.checkpoint) {
            automaticRecoveryPending = false
        }
        guard allowed, appActive, automaticRecoveryPending, recoveryAvailable,
              !terminating, pairing.hasPairingFile else { stopRecoveryMonitor(); return }
        guard recoveryMonitor == nil else { return }
        let id = UUID(); recoveryMonitorID = id
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        recoveryMonitor = monitor
        monitor.pathUpdateHandler = { [weak self, weak pairing] path in
            let available = path.status == .satisfied && path.usesInterfaceType(.wifi)
            Task { @MainActor in
                guard let self, let pairing, self.recoveryMonitorID == id,
                      self.automaticRecoveryPending,
                      self.recovery.resumePolicy.takeAttempt(self.recovery.checkpoint,
                        foreground: self.appActive, wifi: available, paired: pairing.hasPairingFile,
                        busy: self.isBusy || self.stopInFlight || self.routeActive) else { return }
                self.automaticRecoveryPending = false
                self.stopRecoveryMonitor()
                // A restored session can still have a simulated location.
                // Never run a developer probe against a session or send its
                // last coordinate merely because a network became available.
                let provider = TunnelConfig.provider
                let ready = provider == .directWiFi
                    ? TunnelConfig.canOpen(TunnelConfig.targetIP, using: provider,
                                           wifiInterface: DirectWiFiEndpoint.selectedInterface)
                    : LocalDevVPN.hasMatchingInterface
                self.recoveryConnectionMessage = ConnectionDoctor.recoveryHint(provider: provider, available: ready)
                DeveloperLogStore.shared.record("route_recovery_readiness_checked", ["interface": String(ready)])
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.n3mostudio.shift.recovery-wifi"))
    }

    private func stopRecoveryMonitor() {
        if recoveryConnectionMessage != nil { recoveryConnectionMessage = nil }
        recoveryMonitorID = UUID()
        recoveryMonitor?.cancel(); recoveryMonitor = nil
    }

    func resumeSavedTrip(pairing: PairingStore, wifiAvailable: Bool) -> Bool {
        guard recoveryAvailable, !isBusy, !routeActive, !stopInFlight,
              let saved = recovery.validatedCheckpoint, let plan = saved.recoveredRoute else { return false }
        guard pairing.hasPairingFile, wifiAvailable || (TunnelConfig.provider.external && LocalDevVPN.hasMatchingInterface) else {
            lastError = "Turn on your local tunnel and check your saved pairing before resuming."
            return false
        }
        cancelRoute(clearJourney: false)
        stopJoystick()
        automaticRecoveryPending = false
        stopRecoveryMonitor()
        recovery.resumePolicy.setAllowed(false)
        restoreTripDisplay(saved, plan: plan)
        guard beginSession(pairing: pairing) else { return false }
        recoveringRoute = true
        reopenedWithoutConnection = false
        recoveryAvailable = false
        routeActive = true
        routePaused = false
        startRoutePlayback(plan, pairing: pairing, ticket: epoch, initialWrite: true, initialMetres: saved.metres)
        return true
    }

    private func saveTripCheckpoint(force: Bool = false) {
        guard recovery.shouldSave(force: force), sessionRequested, !stopInFlight, !routeStopping,
              let route = activeRoute, let progress = journey, progress.state != .arrived,
              let confirmedAt = lastConfirmedAt, let simulated,
              RoutePoint(simulated).distance(to: route.track.point(at: progress.travelledMetres)) < 0.1 else { return }
        var trip = route.savedTrip(name: route.name, mode: travelMode, speed: plannedSpeedMPH(for: travelMode),
                                  smooth: currentSmoothMovement, arrival: arrivalChoice)
        if let activeSavedTripID { trip.id = activeSavedTripID }
        let paused = routeActive && routePaused && progress.state == .paused
        let pauseID = paused ? TripRecoveryStore.PauseIdentity(worker: routeWorkerID, route: route.id,
            linkedTrip: activeSavedTripID) : nil
        var checkpoint = TripCheckpoint(trip: trip, metres: progress.travelledMetres, stops: stopProgress,
                                        confirmedAt: confirmedAt, savedAt: Date(), arrival: arrivalChoice,
                                        roadLimits: route.roadLimits, traffic: route.traffic)
        checkpoint.captureLibraryLink(activeSavedTripID, previous: recovery.checkpoint)
        checkpoint.activeDriveMPH = route.manualDriveMPH
        recovery.save(checkpoint, resumeAutomatically: routeActive && !routePaused, pauseID: pauseID, force: force)
    }

    var backupPreferences: BackupPreferences {
        var backup = BackupPreferences(usualSpeeds: UsualSpeedRules.migratingDriveSpeed(in: usualSpeeds), glassPanel: preferences.glassPanel,
            appearance: preferences.appearance, smoothMovement: smoothMovement,
            preferWalkingPaths: AppDataWorkspace.defaults.bool(forKey: "locus.preferWalkingPaths"), shortcuts: preferences.panelShortcuts,
            display: BackupDisplayPreferences(liveActivities: preferences.liveActivities, hideLocation: preferences.hideLocation,
                hideIslandLocation: preferences.hideIslandLocation, lockScreenProgress: preferences.lockScreenProgress,
                islandProgress: preferences.islandProgress, islandTimer: preferences.islandTimer,
                connectionAlerts: preferences.connectionAlerts, reminderMinutes: preferences.reminderMinutes,
                saveRecentLocations: preferences.saveRecentLocations, recentHistoryRetention: preferences.recentHistoryRetention,
                mapStyle: mapStyleIndex, connectionCheckSeconds: preferences.connectionCheckSeconds,
                showFindMyStatus: preferences.showFindMyStatus, showLife360Status: preferences.showLife360Status,
                showSavedPinsOnMap: preferences.showSavedPinsOnMap, showNamedAreasOnMap: preferences.showNamedAreasOnMap,
                mapPinSize: preferences.mapPinSize,
                mapInterface: preferences.mapInterface, showVPNShortcut: preferences.showVPNShortcut), speedUnit: preferences.speedUnit,
            visualStyle: preferences.visualStyle, material: preferences.material,
            font: AppearanceFixed.font, textSize: AppearanceFixed.textSize,
            turnJumpLeadSeconds: preferences.turnJumpLeadSeconds)
        backup.stopPauseFinish = preferences.stopPauseFinish
        backup.setInterfaceScale(preferences.interfaceScale)
        return backup
    }
    @discardableResult
    func checkLibrarySources(pins: Bool, areas: Bool) throws -> StoredPins? {
        let workspace = AppDataWorkspace.shared.context
        if areas, storedAreas?.matches(workspace) != true { throw BackupError.unreadableAreas }
        guard pins else { return nil }
        guard let storedPins, storedPins.matches(workspace) else { throw BackupError.unreadablePins }
        return storedPins
    }

    /// Prepare the whole change before a mixed import writes any route.
    func preparePinImport(_ incoming: [BackupPlace]) throws -> StoredPins? {
        guard !incoming.isEmpty else { return nil }
        guard let storedPins, storedPins.matches(AppDataWorkspace.shared.context) else { throw BackupError.unreadablePins }
        // Preserve the existing rows, including their local visit dates.
        let result = savedPins + incoming.map { $0.savedPlace }
        guard StoredPins.isValid(result) else { throw BackupError.capacity }
        return try storedPins.replacing(with: result)
    }

    func importLibraryPlaces(_ pins: StoredPins?, settings: BackupPreferences?) throws {
        if let pins {
            guard let original = storedPins, pins.save(replacing: original, in: AppDataWorkspace.shared.context) else {
                throw BackupError.unreadablePins
            }
            storedPins = pins
        }
        if let settings {
            if joystickActive, usualSpeedMPH(for: travelMode) != UsualSpeedRules.value(for: travelMode, stored: settings.usualSpeeds) {
                joystickSpeedOverride = nil
            }
            usualSpeeds = settings.usualSpeeds
            if let style = settings.visualStyle { preferences.visualStyle = style }
            if let material = settings.material { preferences.material = material }
            if let finish = settings.stopPauseFinish { preferences.stopPauseFinish = finish }
            if let scale = settings.resolvedInterfaceScale { preferences.interfaceScale = scale }
            if let lead = settings.turnJumpLeadSeconds { preferences.turnJumpLeadSeconds = lead }
            preferences.appearance = "theme"
            if let unit = settings.speedUnit { preferences.speedUnit = unit }
            preferences.panelShortcuts = settings.shortcuts
            smoothMovement = settings.smoothMovement
            if let display = settings.display {
                preferences.liveActivities = display.liveActivities
                preferences.hideLocation = display.hideLocation
                preferences.hideIslandLocation = display.hideIslandLocation
                preferences.lockScreenProgress = display.lockScreenProgress
                preferences.islandProgress = display.islandProgress
                preferences.islandTimer = display.islandTimer
                if let show = display.showFindMyStatus { preferences.showFindMyStatus = show }
                if let show = display.showLife360Status { preferences.showLife360Status = show }
                if let show = display.showSavedPinsOnMap { preferences.showSavedPinsOnMap = show }
                if let show = display.showNamedAreasOnMap { preferences.showNamedAreasOnMap = show }
                if let size = display.mapPinSize { preferences.mapPinSize = size }
                if let layout = display.mapInterface { preferences.mapInterface = layout }
                if let show = display.showVPNShortcut { preferences.showVPNShortcut = show }
                preferences.connectionAlerts = display.connectionAlerts
                preferences.reminderMinutes = SessionSafety.checkInMinutes(display.reminderMinutes)
                if let seconds = display.connectionCheckSeconds { preferences.connectionCheckSeconds = seconds }
                preferences.saveRecentLocations = display.saveRecentLocations
                preferences.recentHistoryRetention = display.recentHistoryRetention
                mapStyleIndex = display.mapStyle
                refreshRecentHistory()
            }
            AppDataWorkspace.defaults.set(settings.preferWalkingPaths, forKey: "locus.preferWalkingPaths")
        }
    }

    private var writeToken = UUID()

    // A connection timeout invalidates writes but leaves the same location to
    // clear. Only a new command (including a replacement route) gets a new ID.
    var stopConfirmationID: UUID? {
        hasSession && !stopInFlight && !terminating ? writeToken : nil
    }

    var hasSession: Bool { sessionRequested || requiresClear }
    var isStopping: Bool { stopInFlight }
    var canChangeTunnelAddress: Bool {
        status.phase.allowsTunnelAddressChange(sessionRequested: sessionRequested,
                                              commandPending: isBusy || sendInFlight || stopInFlight)
    }
    var statusTitle: String {
        if stopInFlight { return "Clearing location…" }
        if clearUnconfirmed { return "Location may still be simulated" }
        if let stopResult { return stopResult }
        if status.isDropped && hasSession { return "Connection lost" }
        if cellularPinAccepted { return "Pin accepted" }
        if openingDeadline != nil && isBusy { return waitingForPhone ? "Waiting for iPhone…" : "Checking connection…" }
        if recoveringRoute && isBusy { return "Reconnecting route…" }
        if restoredRouteAwaitingConnection {
            if automaticRecoveryPending { return "Route paused · Waiting for Wi-Fi" }
            return recovery.resumePolicy.isEligible(recovery.checkpoint) ? "Running route interrupted" : "Saved route · Paused"
        }
        if status.isDropped && !hasSession { return "Couldn't start spoofing" }
        if isBusy { return effectivePhase.title }
        if showsClosedSessionNotice { return "Last location unverified" }
        return effectivePhase.title
    }
    var showsClosedSessionNotice: Bool {
        reopenedWithoutConnection && !sessionRequested && !isBusy && !stopInFlight && lastError == nil
    }
    var stopButtonTitle: String {
        if stopInFlight { return "Stopping…" }
        return SessionLifetime.shared.stopPending ? "Try clearing location" : "Stop spoofing"
    }
    var isSpoofing: Bool { sessionRequested && effectivePhase == .active }
    var effectivePhase: SessionPhase {
        if status == .active && !SessionTiming.isFresh(lastConfirmedAt, lifetime: connectionEvidenceLifetime) { return .unverified }
        return status.phase
    }
    /// Core Location can itself be simulated. This is a device-reported fix,
    /// never independent proof of the real GPS location.
    var realCoordinate: CLLocationCoordinate2D? { locationKeeper.lastKnownCoordinate }
    func rememberSavedTrip(_ id: UUID, routeID: UUID) {
        guard activeRoute?.id == routeID else { return }
        if restoredRouteAwaitingConnection {
            recovery.linkInterruptedTrip(to: id, replacing: activeSavedTripID)
        }
        activeSavedTripID = id
    }
    func setMapLocationNeeded(_ needed: Bool) {
        mapLocationNeeded = needed
        updateLocationTracking()
    }
    func setRouteMarkerPresentationNeeded(_ needed: Bool) {
        routeMarkerPresentationNeeded = needed
        if !needed { clearRouteMarkerPresentation() }
    }
    private func clearRouteMarkerPresentation() {
        if routeMarkerPresentation.value != nil { routeMarkerPresentation.send(nil) }
    }
    private func updateLocationTracking() {
        let demand = LocationTrackingDemand.resolve(appActive: appActive,
            mapVisible: mapLocationNeeded, sessionKeepsAlive: sessionLocationKeepAlive)
        locationKeeper.updateDemand(demand, appActive: appActive)
    }
    func refreshDeviceLocation() {
        guard !hasSession, UIApplication.shared.applicationState == .active else { return }
        locationKeeper.requestPreciseFix()
    }
    func cancelDeviceLocationRefresh() { locationKeeper.cancelPreciseFix() }
    @Published private var resolvedPinAddress: (point: RoutePoint, address: String)?
    private var pinLookupTask: Task<Void, Never>?

    var selectedPinAddress: String? {
        guard let pin else { return nil }
        return address(at: pin)
    }

    func address(at coordinate: CLLocationCoordinate2D) -> String? {
        resolvedAddress(at: coordinate) ?? savedPin(at: coordinate)?.address ??
            recents.first(where: { RoutePoint($0.coordinate) == RoutePoint(coordinate) })?.address
    }

    private func resolvedAddress(at coordinate: CLLocationCoordinate2D) -> String? {
        guard let resolvedPinAddress, resolvedPinAddress.point == RoutePoint(coordinate) else { return nil }
        return resolvedPinAddress.address
    }

    func selectPin(_ coordinate: CLLocationCoordinate2D, name: String? = nil) {
        if automaticRecoveryPending {
            automaticRecoveryPending = false
            stopRecoveryMonitor()
            recovery.resumePolicy.setAllowed(false)
        }
        DeveloperLogStore.shared.record("pin_selected", ["latitude": String(coordinate.latitude), "longitude": String(coordinate.longitude), "name": name ?? ""])
        pin = coordinate
        pinIsPreview = true
        if let name, !Self.isGenericFavoriteName(name) {
            rememberPlaceName(name, at: coordinate)
            previewSpotName = SessionSpotName(name, at: RoutePoint(coordinate))
        } else { previewSpotName = nil }
        pinSelectionID = UUID()
        resolvedPinAddress = nil
        pinLookupTask?.cancel()
        let selection = pinSelectionID
        let workspace = AppDataWorkspace.shared.context.generation
        pinLookupTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let details = await PinLocationLookup.resolve(coordinate), !Task.isCancelled,
                  let self, self.pinSelectionID == selection,
                  self.pin.map({ RoutePoint($0) == RoutePoint(coordinate) }) == true,
                  AppDataWorkspace.shared.context.generation == workspace else { return }
            let point = RoutePoint(coordinate)
            if let address = details.address { self.resolvedPinAddress = (point, address) }
            if self.previewSpotName?.point != point,
               !Self.isGenericFavoriteName(details.name),
               !self.chosenNames.contains(where: { $0.point == point }) {
                self.rememberPlaceName(details.name, at: coordinate)
            }
            if let index = self.savedPins.firstIndex(where: { RoutePoint($0.coordinate) == point }) {
                var saved = self.savedPins[index]
                if Self.isGenericFavoriteName(saved.name), !Self.isGenericFavoriteName(details.name) {
                    saved.name = details.name
                }
                if let address = details.address { saved.address = address }
                if saved != self.savedPins[index] {
                    var updated = self.savedPins
                    updated[index] = saved
                    self.replaceSavedPins(updated)
                }
            }
            if let index = self.recents.firstIndex(where: { $0.id == "\(coordinate.latitude),\(coordinate.longitude)" }) {
                if Self.isGenericFavoriteName(self.recents[index].name) { self.recents[index].name = self.suggestedFavoriteName(for: coordinate) }
                if let address = details.address { self.recents[index].address = address }
                self.recents = SavedPlace.saveRecents(self.recents, retention: self.preferences.recentHistoryRetention,
                    saveEnabled: self.preferences.saveRecentLocations)
            }
        }
    }

    var activityPlaceLabel: String? {
        guard let simulated else { return nil }
        if let name = placeName(at: simulated) { return name }
        if let route = activeRoute {
            let destination = Self.isGenericFavoriteName(route.destination.name) ? "selected destination" : route.destination.name
            return journey?.state == .arrived ? destination : "Route to \(destination)"
        }
        return "Dropped pin"
    }

    var defaultRouteOrigin: RoutePlace? {
        if hasSession { return simulated.map { RoutePlace(name: placeName(at: $0) ?? "Current simulated location", coordinate: $0) } }
        if let fix = deviceLocationFix, Date().timeIntervalSince(fix.timestamp) < 30 {
            return RoutePlace(name: "Device location", coordinate: fix.coordinate)
        }
        return nil
    }

    var journeyRemainingSeconds: TimeInterval? {
        guard let journey, let route = activeRoute, effectivePhase == .active,
              journey.state == .moving || journey.state == .waiting else { return nil }
        let moving = route.movingEstimate(mode: travelMode, speed: cruiseSpeed(for: travelMode),
                                         smooth: currentSmoothMovement, from: journey.travelledMetres)
        return moving + stopProgress.remainingWait(in: route.playbackStops)
    }

    var currentStop: RouteStop? { activeRoute?.playbackStops.first { $0.id == stopProgress.currentID } }
    func continueFromStop() {
        DeveloperLogStore.shared.record("continue_from_stop_tapped")
        guard currentStop != nil, canEditRouteMovement, isSpoofing else { return }
        waitRevision += 1
        stopProgress.finish()
        journey?.state = routePaused ? .paused : .moving
        publishActivity(force: true)
    }
    var canUndoJump: Bool { jumpUndo?.isValid(routeID: activeRoute?.id, now: Date()) == true && canEditRouteMovement && isSpoofing }
    func undoRouteJump(pairing: PairingStore) {
        let trace = RouteDiagnosticAttempt(kind: .undo, routeID: activeRoute?.id)
        trace.record("requested")
        guard canUndoJump, let undo = jumpUndo, let plan = activeRoute, pairing.hasPairingFile,
              let accepted = AcceptedRouteSeek(RouteSeek(routeID: undo.routeID, metres: undo.metres, expiresAt: undo.expiresAt),
                                               routeID: plan.id, now: Date()) else {
            trace.record("rejected", ["reason": "undo_unavailable_expired_or_connection_not_ready"]); return
        }
        switchAuthorization.interrupt()
        cancelNextDeparture()
        routeSeekCompletion = nil
        pendingSeek = (accepted, undo.wasPaused, undo, trace)
        trace.record("queued", ["epoch": String(epoch)])
        routeJumping = true
        journey?.state = .seeking
        routeActive = true
        if routeTask == nil { startRoutePlayback(plan, pairing: pairing, ticket: epoch, initialWrite: false) }
        publishActivity(force: true)
    }

    var currentRouteInstruction: RouteInstruction? {
        guard let activeRoute, let journey, let index = journey.instructionIndex(in: activeRoute.instructions) else { return nil }
        return activeRoute.instructions[index]
    }

    @discardableResult
    func teleport(to coordinate: CLLocationCoordinate2D, pairing: PairingStore) -> Bool {
        sendTeleport(to: coordinate, pairing: pairing, ordinary: true)
    }

    // A one-shot pin is distinct from a held location. Keep the Stop marker
    // and the safety timer, but do not keep writing after restoring the VPN.
    private var cellularAcknowledgment: Int?
    var cellularPinAccepted: Bool { cellularAcknowledgment == epoch && hasSession && !stopInFlight }

    func sendCellularPin(_ selection: UUID, pairing: PairingStore) -> Bool {
        guard !hasSession, !clearUnconfirmed, pinIsPreview, pinSelectionID == selection,
              let pin, TunnelConfig.provider == .localDevVPN, LocalDevVPN.hasMatchingInterface else { return false }
        return sendTeleport(to: pin, pairing: pairing, ordinary: false, oneShot: true)
    }

    private func sendTeleport(to coordinate: CLLocationCoordinate2D, pairing: PairingStore, ordinary: Bool,
                              name: SessionSpotName? = nil, oneShot: Bool = false) -> Bool {
        DeveloperLogStore.shared.record("teleport_tapped", ["latitude": String(coordinate.latitude), "longitude": String(coordinate.longitude)])
        guard !isBusy, !stopInFlight, !routeSwitchPending else {
            lastError = "A location command is already pending. Wait for it to finish or tap Stop spoofing."
            return false
        }
        guard pairing.hasPairingFile else {
            lastError = "Pair this iPhone in Settings before starting a session."
            return false
        }
        let fresh = !isSpoofing
        let previous = ordinary && !fresh && journey == nil && !joystickActive &&
            lastOrdinaryTeleport == simulated.map({ RoutePoint($0) }) ? lastOrdinaryTeleport : nil
        let previousSession = sessionID
        #if ELSEPIN_UI_TESTING
        let wifi: Bool? = !ProcessInfo.processInfo.arguments.contains("--fresh-cellular")
        #else
        let wifi = wifiAvailable
        #endif
        if fresh && wifi == false && !(TunnelConfig.provider.external && LocalDevVPN.hasMatchingInterface) {
            lastError = "Connect to Wi-Fi or a hotspot to start a new Teleport."
            return false
        }
        let point = RoutePoint(coordinate)
        let selectedName = pinIsPreview && pin.map({ RoutePoint($0) == point }) == true
            && previewSpotName?.point == point ? previewSpotName : name
        cancelRoute()
        stopJoystick()
        pin = coordinate
        pinIsPreview = false
        previewSpotName = nil
        guard beginSession(pairing: pairing, boundOpening: fresh) else { return false }
        let ticket = epoch
        Task {
            // One explicit command may wait behind a keep-alive. Advancing the
            // epoch above prevents that old write from changing the new UI.
            while sendInFlight, ticket == epoch, sessionRequested {
                do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return }
            }
            guard ticket == epoch, sessionRequested else { return }
            let result = await apply(coordinate, pairing: pairing, markRecent: true, ticket: ticket, confirmedName: selectedName)
            if oneShot, case .sent = result, ticket == epoch, !stopInFlight {
                cellularAcknowledgment = ticket
                verification.closeLastInterval(at: Date())
                status = .unverified
                sessionLocationKeepAlive = false
                updateLocationTracking()
                endBackground()
                publishActivity(force: true)
                return
            }
            guard case .sent = result, ticket == epoch, ordinary, isSpoofing,
                  !joystickActive, journey == nil else { return }
            lastOrdinaryTeleport = point
            guard let previous, previousSession == sessionID,
                  let undo = TeleportUndo(session: sessionID, from: previous, to: point,
                    seconds: AppDataWorkspace.defaults.integer(forKey: TeleportUndo.key)) else { return }
            offerTeleportUndo(undo)
        }
        return true
    }

    private func offerTeleportUndo(_ undo: TeleportUndo) {
        teleportUndo = undo
        // A single monotonic deadline. Background time counts, no polling.
        undoExpiry = Task { [weak self, expires = undo.expires, id = undo.id] in
            do { try await Task.sleep(until: expires, clock: .continuous) } catch { return }
            guard let self, self.teleportUndo?.id == id else { return }
            self.teleportUndo = nil
            self.undoExpiry = nil
        }
    }

    var availableTeleportUndo: TeleportUndo? {
        guard let undo = teleportUndo, isSpoofing, !stopInFlight, !joystickActive,
              !clearUnconfirmed, !isBusy, !pinIsPreview, journey == nil,
              undo.available(session: sessionID, point: simulated.map { RoutePoint($0) }) else { return nil }
        return undo
    }

    func returnFromTeleport(_ id: UUID, pairing: PairingStore) {
        guard let undo = availableTeleportUndo, undo.id == id else { return }
        let previous = undo.from.coordinate
        let name = placeName(at: previous).flatMap { SessionSpotName($0, at: undo.from) }
        _ = sendTeleport(to: previous, pairing: pairing, ordinary: false, name: name)
    }

    struct ReconnectReview: Identifiable, Equatable {
        let id: Int
        let point: RoutePoint
        let routeID: UUID?
        let lastAccepted: Date?
        let pairingRevision: UUID
    }
    var canRetryConnection: Bool {
        effectivePhase.allowsReconnect(hasSession: hasSession,
            pendingClear: clearUnconfirmed || stopInFlight || SessionLifetime.shared.stopPending,
            restoredTrip: restoredRouteAwaitingConnection,
            hasTarget: simulated != nil || (activeRoute != nil && journey != nil),
            oneShotAccepted: cellularPinAccepted)
    }

    func reconnectReview(pairing: PairingStore) -> ReconnectReview? {
        guard canRetryConnection, !isBusy, !sendInFlight, !routeSwitchPending else { return nil }
        let target: RoutePoint
        if let plan = activeRoute, let progress = journey {
            target = plan.track.point(at: progress.travelledMetres)
        } else if let simulated {
            target = RoutePoint(simulated)
        } else { return nil }
        return ReconnectReview(id: epoch, point: target, routeID: activeRoute?.id,
                               lastAccepted: lastConfirmedAt, pairingRevision: pairing.revision)
    }

    func retry(_ review: ReconnectReview, pairing: PairingStore) {
        guard reconnectReview(pairing: pairing) == review else { return }
        let trace = RouteDiagnosticAttempt(kind: .retry, routeID: activeRoute?.id)
        trace.record("requested", ["reopened": String(reopenedWithoutConnection)])
        DeveloperLogStore.shared.record("retry_tapped", ["reopened": String(reopenedWithoutConnection)])
        if let plan = activeRoute, let progress = journey {
            guard pairing.hasPairingFile, !isBusy, !stopInFlight else {
                trace.record("rejected", ["reason": "pairing_missing_or_command_pending"])
                lastError = "Check pairing and wait for the pending command before retrying."
                return
            }
            // Retain the selected path and completed/waiting stops after a
            // connection failure. A retry never resumes travel by itself.
            cancelRoute(clearJourney: false)
            stopJoystick()
            guard beginSession(pairing: pairing) else { return }
            routeActive = true
            routePaused = true
            journey?.state = .paused
            startRoutePlayback(plan, pairing: pairing, ticket: epoch, initialWrite: true,
                               initialMetres: progress.travelledMetres, initialTrace: trace)
            trace.record("queued", ["epoch": String(epoch), "travel": "paused"])
            return
        }
        guard let coordinate = simulated else {
            trace.record("rejected", ["reason": "no_retained_location"])
            lastError = "There is no confirmed location to reconnect. Choose a pin and tap Teleport to start."
            return
        }
        let accepted = sendTeleport(to: coordinate, pairing: pairing, ordinary: false)
        trace.record(accepted ? "handed_to_teleport" : "rejected", ["reason": "no_active_route"])
    }

    func stop(pairing: PairingStore, onCleared: (() -> Void)? = nil) {
        DeveloperLogStore.shared.record("stop_tapped", ["phase": effectivePhase.rawValue, "reopened": String(reopenedWithoutConnection)])
        guard hasSession, !stopInFlight else { return }
        deadlineClear = automaticStop
        if automaticStop { beginBackground() }
        let token = SessionLifetime.shared.requestStop()
        if SessionLifetime.shared.previousLocationMayRemain || automaticStop {
            preferences.nextAutoStopMinutes = 0
        }
        epoch += 1
        openingDeadline?.cancel()
        openingDeadline = nil
        sessionRequested = false
        requiresClear = false
        stopResult = automaticStop ? "Session limit reached. Checking location…" : "Stopped"
        clearUnconfirmed = true
        lastError = nil
        reopenedWithoutConnection = false
        activeWriteID = nil
        sendInFlight = false
        monitorTask?.cancel()
        monitorTask = nil
        verification.reset()
        cancelRoute()
        stopJoystick()
        RemoteFindMyController.shared.stop()
        CompanionClient.shared.cancel()
        cancelSafety()
        reliability.finish()
        operationStartedAt = nil
        sessionLocationKeepAlive = false
        updateLocationTracking()
        status = .idle
        sessionSpotName = nil
        simulated = nil
        // A saved pre-session fix must never become the current device location.
        deviceLocationFix = nil
        startedAt = nil
        if !pinIsPreview { pin = nil }
        publishActivity(force: true)
        clearAfterStop(pairing: pairing, token: token, onCleared: automaticStop ? nil : onCleared)
    }

    func retryClear(pairing: PairingStore) {
        guard clearUnconfirmed, !hasSession, !stopInFlight else { return }
        clearAfterStop(pairing: pairing, token: SessionLifetime.shared.requestStop())
    }

    private func clearAfterStop(pairing: PairingStore, token: UUID, onCleared: (() -> Void)? = nil) {
        let ticket = epoch
        let path = pairing.pairingPath
        let endpoint = TunnelConfig.targetIP
        // The user can switch to Maps immediately after tapping Stop.
        beginBackground()
        clearAcceptedAt = nil
        postClearFix = .unknown
        stopInFlight = true
        isBusy = true
        clearDeadline?.cancel()
        clearDeadline = Task {
            do { try await Task.sleep(for: .seconds(SessionTiming.operationDeadline)) } catch { return }
            // End the visible wait but keep the token authorized. The clear may
            // be queued behind an earlier native set or handshake; a late
            // success can finish it. Retry, a newer session or termination
            // still invalidates the token.
            guard ticket == epoch, stopInFlight, SessionLifetime.shared.acceptsClear(token) else { return }
            DeveloperLogStore.shared.record("clear_result", ClearCommandResult.timedOut.details)
            stopInFlight = false
            isBusy = false
            clearDeadline = nil
            if automaticStop { reportUnconfirmedAutoStop() }
            else { endBackground() }
        }
        Task {
            let result = await LocationEngine.clear(pairingPath: path, deviceIP: endpoint, token: token)
            guard ticket == epoch, SessionLifetime.shared.acceptsClear(token) else { return }
            // The deadline already ended the Stop wait; a late completion must
            // not replay the Stop film over another screen.
            let waitTimedOut = !stopInFlight
            clearDeadline?.cancel()
            clearDeadline = nil
            stopInFlight = false
            isBusy = false
            defer { endBackground() }
            if case .success(let acknowledged) = result {
                let outcome: ClearCommandResult = acknowledged ? .accepted : .notNeeded
                DeveloperLogStore.shared.record("clear_result", outcome.details)
                clearProvider = TunnelConfig.provider
                if deadlineClear && acknowledged {
                    waitForDeadlineFix(token)
                } else if !finishClear(token) {
                    if automaticStop { reportUnconfirmedAutoStop() }
                    return
                }
                clearUnconfirmed = false
                stopResult = acknowledged ? clearTitle : "Stopped"
                if automaticStop {
                    let outcome = acknowledged ? "Your iPhone confirmed the clear request." : "No location was sent."
                    SessionNotifications.shared.warn(title: "Session limit reached", message: outcome)
                    automaticStop = false
                    endBackground()
                }
                let now = Date()
                clearAcceptedAt = acknowledged ? now : nil
                locationKeeper.minimumDeviceFixDate = now
                locationKeeper.acceptDeviceFixes = true
                if acknowledged {
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                    // Simulator GPS does not reflect the validation adapter’s clear.
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--post-clear-device") { recordPostClearFix(.device) }
                    else if args.contains("--post-clear-simulated") { recordPostClearFix(.simulated) }
#else
                    if appActive { locationKeeper.checkAfterClear() }
#endif
                }
                // The presenting scene owns foreground eligibility. appActive tracks
                // engine lifecycle callbacks and can predate the first active scene.
                if acknowledged, !clearUnconfirmed, !waitTimedOut { onCleared?() }
            } else {
                DeveloperLogStore.shared.record("clear_result", ClearCommandResult.failed.details)
                if automaticStop { reportUnconfirmedAutoStop() }
            }
        }
    }

    @discardableResult
    func startJoystick(pairing: PairingStore) -> String? {
        DeveloperLogStore.shared.record("joystick_tapped")
        let access = JoystickAccess.check(sessionRequested: sessionRequested, hasLocation: simulated != nil,
                                          phase: effectivePhase, hasRoute: journey != nil, isBusy: isBusy)
        guard access == .ready else { return access.message }
        guard pairing.hasPairingFile else { return "Pair this iPhone in Settings before using the joystick." }
        // Reuse the confirmed session. No teleport, initial write, or route
        // cancellation is allowed just because the joystick was opened.
        forgetTeleports()
        cancelJoystickInput()
        joystickSpeedOverride = nil
        joystickActive = true
        joystickContext = (pairing, epoch)
        startIdleRefresh()
        return nil
    }

    func updateJoystickMapHeading(_ heading: Double) {
        guard heading.isFinite else { return }
        joystickMapHeading = heading.truncatingRemainder(dividingBy: 360)
    }

    private func cancelJoystickInput() {
        joystickTask?.cancel()
        joystickTask = nil
        joystickNudging = false
        joystickVector = .zero
    }

    func updateJoystick(vector: CGVector, nudgeEnded: (() -> Void)? = nil) {
        // A new direction or touch supersedes an uncommitted accessibility step.
        if joystickNudging { cancelJoystickInput() }
        guard joystickActive, let context = joystickContext,
              vector.dx.isFinite, vector.dy.isFinite, hypot(vector.dx, vector.dy) > 0.08 else {
            cancelJoystickInput()
            if joystickActive { startIdleRefresh() }
            nudgeEnded?()
            return
        }
        guard !joystickOffMap else { nudgeEnded?(); return }
        if let nudgeEnded {
            // Never queue a step behind another command or resume it after a reconnect.
            guard joystickTask == nil, pausedRefresh?.started == nil, context.ticket == epoch, isSpoofing, !isBusy,
                  !sendInFlight, context.pairing.hasPairingFile else {
                nudgeEnded()
                return
            }
            // Claim the gesture before closing. A sleeping refresh can release
            // its slot synchronously, and must not rearm until the step ends.
            joystickNudging = true
            closeIdleRefresh()
            guard joystickActive, context.ticket == epoch, isSpoofing, idleRefreshWorker == nil else {
                joystickNudging = false
                nudgeEnded()
                return
            }
            let revision = routeConnection.revision, pairingID = context.pairing.revision
            let mode = travelMode, cruise = cruiseSpeed(for: mode)
            joystickGestureID += 1
            joystickTask = Task(priority: .userInitiated) { [weak self] in
                defer {
                    if !Task.isCancelled {
                        self?.joystickNudging = false
                        self?.joystickTask = nil
                        self?.startIdleRefresh()
                    }
                    nudgeEnded()
                }
                let interval = MovementPlaybackClock.joystickInterval
                do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                guard let self, !Task.isCancelled, joystickActive, context.ticket == epoch,
                      isSpoofing, !isBusy, !sendInFlight, idleRefreshWorker == nil, routeConnection.revision == revision,
                      context.pairing.hasPairingFile, context.pairing.revision == pairingID,
                      travelMode == mode, cruiseSpeed(for: mode) == cruise else { return }
                _ = await sendJoystickStep(vector, cruise: cruise, elapsed: interval,
                                           pairing: context.pairing, ticket: context.ticket)
            }
            return
        }
        if joystickVector == .zero { joystickGestureID += 1 }
        joystickVector = vector
        guard joystickTask == nil else { return }
        closeIdleRefresh()
        guard joystickActive, context.ticket == epoch else { return }
        let startedAt = ProcessInfo.processInfo.systemUptime
        joystickTask = Task(priority: .userInitiated) { [weak self] in
            await self?.runJoystick(pairing: context.pairing, ticket: context.ticket, startedAt: startedAt)
        }
    }

    func stopJoystick() {
        joystickActive = false
        joystickSpeedOverride = nil
        cancelJoystickInput()
        joystickContext = nil
        joystickOffMap = false
        if pausedRefresh?.owner == .idleJoystick { closeIdleRefresh() }
    }

    // MARK: Switching a live trip

    private struct PendingRouteSwitch {
        let review: RouteSwitchReview
        let first: PreparedRoute
        let currentRevision: @MainActor () -> UUID?
        let library: TripLibrary
        let onStarted: () -> Void
    }
    @Published private var switchAuthorization = RouteSwitchAuthorization()
    @Published private(set) var routeSwitchIssue: String?
    var routeSwitchPending: Bool { switchAuthorization.pending }
    private var pendingSwitch: PendingRouteSwitch?
    private var travelSource: RouteSwitchReview.Source?
    private var openingTravelDeparture: Int?

    private var switchSource: RouteSwitchReview.Source? {
        guard appActive, !terminating, isSpoofing, sessionRequested, routeActive, routeTask != nil,
              !isBusy, !routeStopping, !routeJumping, pendingSeek == nil, !recoveringRoute,
              !clearUnconfirmed, !stopInFlight, !SessionLifetime.shared.stopPending,
              let route = activeRoute, let progress = journey, progress.remainingMetres > 0.001,
              [.moving, .waiting, .paused].contains(progress.state),
              let pairing = activePairingStore, pairing.hasPairingFile else { return nil }
        return .init(workspace: AppDataWorkspace.shared.context.generation, epoch: epoch,
                     worker: routeWorkerID, route: route.id, savedID: activeSavedTripID,
                     pairing: pairing.revision, pauseRevision: pauseRevision, paused: routePaused,
                     waitRevision: waitRevision, stop: stopProgress.currentID)
    }

    private func switchDraft(_ prepared: PreparedRoute) -> RouteSwitchReview.Draft? {
        let plan = prepared.route
        guard plan.supports(prepared.mode), prepared.mode.speedRangeMPH.contains(prepared.speedMPH),
              plan.name.count <= 120, plan.roadLimits?.isValid(length: plan.track.length) != false,
              plan.traffic?.valid(length: plan.track.length, planned: plan.stops) != false else { return nil }
        var trip = plan.savedTrip(name: plan.name, mode: prepared.mode, speed: prepared.speedMPH,
                                  smooth: prepared.smoothMovement, arrival: prepared.arrival)
        // Normalize the two generated save fields for comparison without writing a file.
        trip.id = plan.id
        trip.savedAt = plan.calculatedAt
        guard trip.validatedTrack(reusing: plan.track) != nil else { return nil }
        return .init(trip: trip, savedID: prepared.editingTripID, historyID: prepared.historyID,
                     origin: RoutePoint(plan.origin.coordinate), destination: RoutePoint(plan.destination.coordinate),
                     waypoints: prepared.waypoints, choices: prepared.sectionChoices,
                     manualDriveMPH: plan.manualDriveMPH, limits: plan.roadLimits, traffic: plan.traffic)
    }

    private func switchAction(target: RouteSwitchReview.Draft, via approach: PreparedRoute?) -> RouteSwitchReview.Action? {
        guard let approach else { return .jump }
        guard let draft = switchDraft(approach), let next = approach.nextRoute, next.waitSeconds == 0,
              next.begins(at: approach.route), switchDraft(next.prepared) == target else { return nil }
        return .travel(draft, automatically: next.automatically)
    }

    private func switchIssue(_ review: RouteSwitchReview) -> RouteSwitchReview.Issue? {
        review.issue(current: switchSource, point: simulated.map { RoutePoint($0) },
                     queued: nextRoutePlan != nil, deadline: autoStopDeadline)
    }

    /// Presentation alone never grants a move. A later review supersedes this one.
    func reviewRouteSwitch(to target: PreparedRoute, via approach: PreparedRoute? = nil,
                           automatically: Bool = false, selection: RouteSelectionSnapshot) -> RouteSwitchReview? {
        guard !routeSwitchPending else { return nil }
        switchAuthorization = .init()
        guard nextRoutePlan == nil, target.nextRoute == nil else {
            routeSwitchIssue = RouteSwitchReview.Issue.conflict.rawValue
            return nil
        }
        guard let source = switchSource else {
            routeSwitchIssue = RouteSwitchReview.Issue.unavailable.rawValue
            return nil
        }
        guard let draft = switchDraft(target), let action = switchAction(target: draft, via: approach),
              (approach?.nextRoute?.automatically ?? false) == automatically else {
            routeSwitchIssue = RouteSwitchReview.Issue.invalid.rawValue
            return nil
        }
        let review = RouteSwitchReview(source: source, selection: selection, target: draft, action: action)
        if let issue = switchIssue(review) { routeSwitchIssue = issue.rawValue; return nil }
        routeSwitchIssue = nil
        switchAuthorization.review(review.id)
        return review
    }

    func dismissRouteSwitch(_ review: RouteSwitchReview) {
        switchAuthorization.dismiss(review.id)
    }

    private func currentSelection(_ selection: RouteSelectionSnapshot, revision: UUID?,
                                  library: TripLibrary) -> Bool {
        guard library.isCurrentWorkspace, selection.original == nil || library.isReady else { return false }
        let context = RouteReviewContext(workspace: AppDataWorkspace.shared.context.generation,
                                         generation: epoch, journeyID: activeRoute?.id)
        let current = selection.original.flatMap { saved in library.trips.first { $0.id == saved.id } }
        return selection.matches(now: context, revision: revision, current: current)
    }

    /// Only Switch and travel or Start travel route may enqueue this. The
    /// original route worker owns the handoff, including any pending refresh.
    /// Read the visible preview on demand. Return nil if its presenter has gone away.
    @discardableResult
    func commitRouteSwitch(_ review: RouteSwitchReview, to target: PreparedRoute, via approach: PreparedRoute? = nil,
                           currentRevision: @escaping @MainActor () -> UUID?, library: TripLibrary,
                           pairing: PairingStore, onStarted: @escaping () -> Void = {}) -> Bool {
        guard !routeSwitchPending else { return false }
        let issue = switchIssue(review)
        guard issue == nil, pairing === activePairingStore, target.nextRoute == nil,
              currentSelection(review.selection, revision: currentRevision(), library: library),
              target.editingTripID == nil || target.editingTripID == review.selection.original?.id,
              switchDraft(target) == review.target, switchAction(target: review.target, via: approach) == review.action,
              switchAuthorization.confirm(review.id, now: ProcessInfo.processInfo.systemUptime) else {
            switchAuthorization.dismiss(review.id)
            routeSwitchIssue = (issue ?? .changed).rawValue
            return false
        }
        routeSwitchIssue = nil
        pendingSwitch = PendingRouteSwitch(review: review, first: approach ?? target,
                                           currentRevision: currentRevision, library: library, onStarted: onStarted)
        closePausedRefresh()
        routeControls.signal()
        return true
    }

    private func resetRouteSwitch() {
        if routeSwitchPending { routeSwitchIssue = RouteSwitchReview.Issue.interrupted.rawValue }
        pendingSwitch = nil
        switchAuthorization = .init()
    }

    /// Return true if the source worker must end. Before dispatch, any stale
    /// input simply resumes that worker. After dispatch, only the normal
    /// command acknowledgement can install a replacement.
    private func sendRouteSwitch(_ request: PendingRouteSwitch, pairing: PairingStore) async -> Bool {
        let review = request.review
        let issue = switchIssue(review)
        guard issue == nil, pairing === activePairingStore, SessionLifetime.shared.acceptsWrite(writeToken),
              currentSelection(review.selection, revision: request.currentRevision(), library: request.library),
              switchAuthorization.dispatch(review.id, now: ProcessInfo.processInfo.systemUptime) else {
            resetRouteSwitch()
            routeSwitchIssue = (issue ?? .changed).rawValue
            return false
        }
        let prepared = request.first
        let point = prepared.route.track.point(at: 0)
        let outcome = await apply(point.coordinate, pairing: pairing, markRecent: false, ticket: review.source.epoch,
                                  switchingRoute: true)
        guard review.source.epoch == epoch, review.source.worker == routeWorkerID,
              !Task.isCancelled, !routeStopping, !terminating else { return true }
        guard case .sent = outcome else {
            resetRouteSwitch()
            return status.isDropped || !sessionRequested
        }
        let receipt = switchAuthorization.acknowledge(review.id)
        guard receipt != .ignore else { return true }
        let current = switchSource
        // Nothing from the old route, including its recovery, is removed until
        // the phone has accepted the first point of the new one.
        cancelRoute()
        epoch += 1
        sessionSpotName = nil
        guard receipt == .replace, current == review.source else {
            routeSwitchIssue = RouteSwitchReview.Issue.interrupted.rawValue
            publishActivity(force: true)
            return true // Hold the accepted point. No route or departure can resume itself.
        }
        changeTravelMode(prepared.mode, keepCurrentPath: true)
        setSpeedMPH(prepared.speedMPH, for: prepared.mode)
        arrivalChoice = prepared.arrival
        routeSmoothMovement = prepared.smoothMovement
        installRoute(prepared.route)
        routePaused = review.source.paused
        if routePaused { journey?.state = .paused }
        nextRoutePlan = prepared.nextRoute
        travelSource = prepared.nextRoute == nil ? nil : review.source
        recordPreparedRoute(prepared)
        tripRun.begin(recording: canRecordTrips)
        startRoutePlayback(prepared.route, pairing: pairing, ticket: epoch, initialWrite: false)
        publishActivity(force: true)
        request.onStarted()
        return true
    }

    @discardableResult
    func startPreparedRoute(_ prepared: PreparedRoute, pairing: PairingStore,
                            departureDeadline: TimeInterval? = nil,
                            onStarted: @escaping () -> Void = {}) -> Bool {
        DeveloperLogStore.shared.record("start_route_tapped")
        guard pairing.hasPairingFile else {
            lastError = "Pair this iPhone in Settings before starting a route."
            return false
        }
        guard !isBusy, !stopInFlight, !routeStopping, !routeActive,
              prepared.route.supports(prepared.mode) else {
            lastError = "Wait for the current operation to finish before starting this route."
            return false
        }
        if let next = prepared.nextRoute, !next.begins(at: prepared.route) {
            lastError = "The next route no longer starts at this destination. Edit or remove it before starting."
            return false
        }
        // This explicit second Start is the first point at which a draft can
        // change the current session's mode, speed, joystick, or location.
        stopJoystick()
        changeTravelMode(prepared.mode, keepCurrentPath: true)
        setSpeedMPH(prepared.speedMPH, for: prepared.mode)
        arrivalChoice = prepared.arrival
        let started = followRoute(prepared.route, pairing: pairing, smoothing: prepared.smoothMovement,
                                  departureDeadline: departureDeadline)
        if started {
            nextRoutePlan = prepared.nextRoute
            // Queuing a worker is not confirmation that it reached the phone.
            // Keep the planner preview until apply receives the first success.
            preparedRouteConfirmation = (prepared.id, onStarted)
            recordPreparedRoute(prepared)
        }
        return started
    }

    private func recordPreparedRoute(_ prepared: PreparedRoute) {
        activeSavedTripID = prepared.editingTripID
        var trip = prepared.route.savedTrip(name: prepared.route.name, mode: prepared.mode,
            speed: prepared.speedMPH, smooth: prepared.smoothMovement, arrival: prepared.arrival)
        trip.id = prepared.editingTripID ?? prepared.historyID ?? prepared.route.id
        rememberRecentRoute(trip, track: prepared.route.track)
    }

    @discardableResult
    func followRoute(_ plan: PlannedRoute, pairing: PairingStore, smoothing: Bool? = nil,
                     departureDeadline: TimeInterval? = nil) -> Bool {
        guard pairing.hasPairingFile, plan.supports(travelMode), !isBusy,
              !stopInFlight, !routeStopping, !routeActive else { return false }
        cancelRoute()
        routeSmoothMovement = smoothing ?? smoothMovement
        stopJoystick()
        guard beginSession(pairing: pairing, departureDeadline: departureDeadline) else { return false }
        installRoute(plan)
        startRoutePlayback(plan, pairing: pairing, ticket: epoch, initialWrite: true)
        return true
    }

    private func installRoute(_ plan: PlannedRoute) {
        activeRoute = plan
        routeSectionSettingsEnabled = !plan.travelSections.isEmpty
        sectionSpeedOverrides = [:]
        appliedSectionID = nil
        pinIsPreview = false
        previewSpotName = nil
        tripRun = TripRun()
        journey = JourneyProgress(totalMetres: plan.track.length)
        applyPlannedSection(at: 0)
        stopProgress = RouteStopProgress()
        motionSpeed = 0
        routeActive = true
    }

    private func startRoutePlayback(_ plan: PlannedRoute, pairing: PairingStore, ticket: Int,
                                    initialWrite: Bool, initialMetres: Double = 0,
                                    initialTrace: RouteDiagnosticAttempt? = nil) {
        var motion: RouteMotion?
        let workerID = UUID()
        routeWorkerID = workerID
        stopInterval = nil
        routeSpeedSamples.reset()
        routeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var needsInitialWrite = initialWrite
            defer {
                if needsInitialWrite { initialTrace?.record("worker_ended_before_confirmation") }
            }
            var clock = MovementPlaybackClock(now: ProcessInfo.processInfo.systemUptime)
            var lastMovementConfirmation = ProcessInfo.processInfo.systemUptime
            var sampledRevision = speedRevision
#if ELSEPIN_UI_TESTING
            var postDwellClockResetAt: TimeInterval?
#endif
            @MainActor func resetMovementClock(postDwell: Bool = false) {
                let now = ProcessInfo.processInfo.systemUptime
                clock.reset(now: now)
#if ELSEPIN_UI_TESTING
                if ValidationFixture.routePaceDwell, postDwell || postDwellClockResetAt != nil {
                    postDwellClockResetAt = now
                }
#endif
                lastMovementConfirmation = now
                self.routeSpeedSamples.reset()
                sampledRevision = self.speedRevision
            }
            defer {
                // Cancelling an old worker cannot tear down a replacement in
                // the same session (for example an accepted jump after arrival).
                if ticket == self.epoch, workerID == self.routeWorkerID {
                    let wasStopping = self.routeStopping
                    self.resetRouteSwitch()
                    self.routeActive = false
                    self.routePaused = false
                    self.routeStopping = false
                    self.routeJumping = false
                    self.pendingSeek?.trace.record("worker_ended_before_completion")
                    self.pendingSeek = nil
                    self.motionSpeed = 0
                    self.routeTask = nil
                    if wasStopping {
                        self.clearRouteDisplay()
                    } else if let state = self.journey?.state, [.moving, .waiting, .paused, .pausing, .seeking].contains(state) {
                        self.journey?.state = .interrupted
                    }
                    if self.journey?.state != .arrived { self.cancelNextRoute() }
                    else { self.startIdleRefresh() }
                    self.publishActivity(force: true)
                    if self.journey?.state == .arrived {
                        self.scheduleNextRoute(after: plan.id, pairing: pairing)
                    }
                }
            }
            while !Task.isCancelled, ticket == epoch, workerID == routeWorkerID, !status.isDropped {
                let connectionRevision = routeConnection.revision
                let controlRevision = routeControls.revision
                // Jump or Undo can reuse this session at the destination. Let
                // its last admitted refresh settle before writing a new point.
                if sendInFlight || idleRefreshWorker != nil {
                    await routeConnection.wait(after: connectionRevision)
                    guard !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                    resetMovementClock()
                    continue
                }
                if needsInitialWrite {
                    let result = await sendRoutePoint(at: initialMetres, plan: plan, pairing: pairing, ticket: ticket, trace: initialTrace)
                    if result == .busy { continue }
                    guard case .sent = result, !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                    needsInitialWrite = false
                    tripRun.begin(recording: canRecordTrips)
                    initialTrace?.record("completed", ["result": "location_command_accepted", "travel": routePaused ? "paused" : "moving"])
                    resetMovementClock()
                    continue
                }
                if let request = pendingSwitch {
                    if await sendRouteSwitch(request, pairing: pairing) { return }
                    resetMovementClock()
                    continue
                }
                if effectivePhase != .active {
                    resetMovementClock()
                    if motionSpeed != 0 { motionSpeed = 0 }
                    await routeConnection.wait(after: connectionRevision)
                    guard !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                    resetMovementClock()
                    continue
                }
                if let seek = pendingSeek {
                    guard seek.selection.belongs(to: activeRoute?.id) else {
                        seek.trace.record("rejected", ["reason": "route_changed"]); return
                    }
                    let target = min(plan.track.length, max(0, seek.selection.metres))
                    let previousPosition = journey?.travelledMetres ?? 0
                    guard seek.selection.canDispatch(from: previousPosition) else {
                        resetMovementClock()
                        pendingSeek = nil
                        routeJumping = false
                        journey?.state = RouteRefreshPolicy.stateAfterPause(paused: routePaused, writeInFlight: false,
                                                                           waitingAtStop: stopProgress.currentID != nil)
                        seek.trace.record("rejected", ["reason": "reviewed_direction_changed"])
                        lastError = "Your route position changed. Review the jump again."
                        publishActivity(force: true)
                        continue
                    }
                    let previousStops = stopProgress
                    let result = await sendRoutePoint(at: target, plan: plan, pairing: pairing, ticket: ticket, trace: seek.trace)
                    if result == .busy { continue }
                    guard case .sent = result, !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                    journey?.confirmPosition(target)
                    applyPlannedSection(at: target)
                    resetMovementClock()
                    motionSpeed = 0
                    waitRevision += 1
                    let playbackStops = activeRoute?.playbackStops ?? plan.playbackStops
                    if let restore = seek.restore {
                        stopProgress.restore(restore, in: playbackStops)
                        jumpUndo = nil
                    } else {
                        stopProgress.seek(to: target, stops: playbackStops)
                        jumpUndo = RouteJumpUndo(routeID: plan.id, metres: previousPosition, wasPaused: seek.wasPaused,
                            stops: previousStops, playbackStops: playbackStops,
                            expiresAt: Date().addingTimeInterval(RouteJumpUndo.duration))
                    }
                    pendingSeek = nil
                    routeJumping = false
                    routePaused = seek.wasPaused
                    journey?.state = RouteRefreshPolicy.stateAfterPause(paused: routePaused, writeInFlight: false,
                                                                       waitingAtStop: stopProgress.currentID != nil)
                    routeSeekCompletion = RouteSeekCompletion(attemptID: seek.trace.id, routeID: plan.id,
                                                               generation: ticket, metres: target)
                    seek.trace.record("completed", ["result": "location_command_accepted", "metres": String(target),
                                                    "travel": routePaused ? "paused" : "moving"])
                    publishActivity(force: true)
                    continue
                }
                guard let progress = journey else { return }
                if routePaused {
                    resetMovementClock()
                    if motionSpeed != 0 { motionSpeed = 0 }
                    if journey?.state != .paused { journey?.state = .paused; publishActivity(force: true) }
                    await waitAtRoutePoint(after: controlRevision, pairing: pairing)
                    guard !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                    resetMovementClock()
                    continue
                }
                if let next = stopProgress.next(in: activeRoute?.playbackStops ?? plan.playbackStops), next.metres <= progress.travelledMetres + 0.01 {
                    if stopProgress.currentID != next.id {
                        stopProgress.arrive(next)
                    }
                    if stopProgress.currentID != nil {
                        resetMovementClock()
                        if motionSpeed != 0 { motionSpeed = 0 }
                        if journey?.state != .waiting { journey?.state = .waiting }
                        await waitAtRoutePoint(after: controlRevision, pairing: pairing, stopID: next.id)
                        guard !Task.isCancelled, ticket == epoch, workerID == routeWorkerID else { return }
                        // A timeout and Continue now both start a fresh movement interval.
                        if stopProgress.currentID == nil { resetMovementClock(postDwell: true) }
                    }
                    continue
                }
                if progress.remainingMetres <= 0.001 {
                    motionSpeed = 0
                    journey?.state = .arrived
                    recordCompletedTrip(plan)
                    discardRecovery()
                    return // Publish once after the worker hands off the destination.
                }
                if journey?.state != .moving { journey?.state = .moving }
                applyPlannedSection(at: progress.travelledMetres)
                if sampledRevision != speedRevision { resetMovementClock() }
                let movementWaitRevision = waitRevision
                // The worker's original plan is immutable. Check the current
                // route on each step so a manual override takes effect live.
                let limits = travelMode == .drive ? activeRoute?.appliedRoadLimits : nil
                let pace = travelMode == .drive ? activeRoute?.traffic?.pace : nil
                let smoothStep = currentSmoothMovement || pace != nil
                let baseSpeed = cruiseSpeed(for: travelMode)
                let cruiseBeforeWait = limits?.cruise(at: progress.travelledMetres, fallback: baseSpeed) ?? baseSpeed
                let sections = routeSectionSettingsEnabled ? (activeRoute?.movementSections ?? plan.movementSections) : []
                let change = smoothStep ? Double.infinity : RouteTravelSection.movementEnd(
                    in: sections, at: progress.travelledMetres, length: plan.track.length)
                let step = clock.routeStep(now: ProcessInfo.processInfo.systemUptime, track: plan.track,
                    from: progress.travelledMetres,
                    cruise: min(cruiseBeforeWait, limits?.limit(at: progress.travelledMetres) ?? cruiseBeforeWait),
                    smooth: smoothStep,
                    speedChange: min(change, limits?.nextChange(after: progress.travelledMetres) ?? .infinity))
                if step.delay > 0 {
                    do { try await Task.sleep(nanoseconds: UInt64((step.delay * 1_000_000_000).rounded(.up))) } catch { return }
                }
                guard !Task.isCancelled, ticket == epoch, workerID == routeWorkerID, !status.isDropped else { return }
                // A pause, seek, speed/mode change, or heartbeat may have arrived
                // during the delay. Re-read state before choosing the next point.
                if movementWaitRevision != waitRevision || connectionRevision != routeConnection.revision {
                    resetMovementClock()
                    continue
                }
                if routePaused || pendingSeek != nil || routeSwitchPending || sendInFlight || effectivePhase != .active { continue }
                if sampledRevision != speedRevision {
                    // Replan from the last dispatch. Restarting the clock on every
                    // slider sample can defer all writes until the drag ends.
                    sampledRevision = speedRevision
                    continue
                }
                guard let current = journey else { return }
                let routeStops = activeRoute?.playbackStops ?? plan.playbackStops
                let sectionEnd = RouteTravelSection.modeEnd(in: sections, at: current.travelledMetres, length: plan.track.length)
                let planned = cruiseSpeed(for: travelMode)
                let cruise = limits?.cruise(at: current.travelledMetres, fallback: planned) ?? planned
                let nextBoundary = stopProgress.nextMovementBoundary(in: routeStops)
                let stopAt = min(nextBoundary?.metres ?? plan.track.length, sectionEnd)
                let dispatchAt = ProcessInfo.processInfo.systemUptime
                let elapsed = clock.advance(now: dispatchAt)
                if smoothStep, motion == nil {
                    motion = plan.timingCache.preparedMotion(for: plan.id) ?? RouteMotion(track: plan.track)
                }
                let desired = smoothStep
                    ? motion?.target(cruise: planned, position: current.travelledMetres, stopAt: stopAt, mode: travelMode,
                                     speed: motionSpeed, seconds: elapsed, limits: limits, pace: pace, sections: sections) ?? cruise
                    : min(cruise, limits?.limit(at: current.travelledMetres) ?? cruise)
                let movement = RouteMotion.step(speed: motionSpeed, target: desired,
                    remaining: max(0, stopAt - current.travelledMetres), mode: travelMode, smooth: smoothStep, seconds: elapsed)
                let intended = current.travelledMetres + movement.metres
                let endpoint = min(stopAt, step.limit)
                let target = plan.track.nextWrite(from: current.travelledMetres,
                    toward: intended >= endpoint - 0.000001 ? endpoint : intended)
                let result = await sendRoutePoint(at: target, plan: plan, pairing: pairing, ticket: ticket)
                if result == .busy { resetMovementClock(); continue }
                guard case .sent(let confirmedAt) = result, !Task.isCancelled,
                      ticket == epoch, workerID == routeWorkerID else { return }
#if ELSEPIN_UI_TESTING
                if ValidationFixture.routePaceSteady || ValidationFixture.tightTurns {
                    LocationEngine.recordPlaybackDispatch(at: dispatchAt, confirmedAt: confirmedAt)
                }
                if let clockResetAt = postDwellClockResetAt {
                    LocationEngine.recordDwellDeparture(clockResetAt: clockResetAt, dispatchAt: dispatchAt,
                                                        fromMetres: current.travelledMetres, targetMetres: target)
                    postDwellClockResetAt = nil
                }
#endif
                if pendingSeek != nil { continue }
                clock.confirm(now: confirmedAt)
                let acknowledgementInterval = confirmedAt - lastMovementConfirmation
                if DeveloperLogObserver.shared.routeTurnCaptureActive {
                    DeveloperLogObserver.shared.recordRouteTurnWrite(route: plan, from: current.travelledMetres,
                        to: target, dispatch: dispatchAt, accepted: confirmedAt,
                        interval: acknowledgementInterval, cruise: cruise, smooth: smoothStep)
                }
                lastMovementConfirmation = confirmedAt
                if !routePaused, sampledRevision == speedRevision, movementWaitRevision == waitRevision,
                   effectivePhase == .active {
                    routeSpeedSamples.accept(metres: target, at: confirmedAt)
                } else {
                    routeSpeedSamples.reset()
                }
                tripRun.advance(metres: target - current.travelledMetres)
                journey?.confirmPosition(target)
                var confirmedStops = stopProgress
                confirmedStops.passThroughStops(in: routeStops, through: target)
                if confirmedStops != stopProgress { stopProgress = confirmedStops }
                let confirmedSpeed = routePaused ? 0 : movement.speed
                if motionSpeed != confirmedSpeed { motionSpeed = confirmedSpeed }
                applyPlannedSection(at: target)
                if routeMarkerPresentationNeeded, !routePaused, pendingSeek == nil, !routeStopping,
                   target < stopAt, sampledRevision == speedRevision,
                   let travel = RouteMarkerTravel.rapidTurn(on: plan.track, from: current.travelledMetres,
                       to: target, speed: movement.speed, acknowledgementInterval: acknowledgementInterval) {
                    routeMarkerPresentation.send(RouteMarkerPresentation(routeID: plan.id, generation: ticket,
                        travel: travel, endpoint: plan.track.point(at: target), acknowledgedAt: confirmedAt))
                } else {
                    clearRouteMarkerPresentation()
                }
                publishActivity(force: false)
            }
        }
    }

    private func sendRoutePoint(at metres: Double, plan: PlannedRoute, pairing: PairingStore, ticket: Int,
                                trace: RouteDiagnosticAttempt? = nil) async -> CommandResult {
        pendingRouteTarget = metres
        defer { pendingRouteTarget = nil }
        return await apply(plan.track.point(at: metres).coordinate, pairing: pairing, markRecent: false, ticket: ticket, trace: trace)
    }

    var canAddRouteStop: Bool {
        routeActive && canEditRouteMovement && isSpoofing && activeRoute != nil && journey != nil
    }
    /// Returns an error without closing the editor when its chosen spot passed.
    func addRouteStop(routeID: UUID, name: String, fraction: Double, wait: Double) -> String? {
        guard let route = activeRoute, route.id == routeID, let progress = journey, canAddRouteStop else {
            return "This route is no longer ready for a new stop. Check the route and connection, then try again."
        }
        guard fraction.isFinite, (0...1).contains(fraction) else { return LiveRouteStopInsertion.Failure.invalid.message }
        let result = LiveRouteStopInsertion.make(name: name, metres: fraction * route.track.length, waitSeconds: wait,
            length: route.track.length, travelled: progress.travelledMetres, pendingMetres: pendingRouteTarget,
            existingCount: route.stops.count)
        switch result {
        case .failure(let error): return error.message
        case .success(let stop):
            var updated = route
            if var traffic = updated.traffic {
                let original = traffic.delays
                traffic.reserve([stop])
                let removed = original.filter { !traffic.delays.contains($0) }
                // Never cancel a wait under the user or invalidate a write already sent.
                guard removed.allSatisfy({ $0.id != stopProgress.currentID &&
                    LiveRouteStopInsertion.isAhead($0.metres, travelled: progress.travelledMetres, pendingMetres: pendingRouteTarget)
                }) else { return "Choose a spot farther ahead of the current traffic stop." }
                updated.traffic = traffic
            }
            updated.stops.append(stop)
            updated.stops.sort { $0.metres < $1.metres }
            activeRoute = updated
            publishActivity(force: true)
            return nil
        }
    }

    func canEditUpcomingWait(_ id: UUID) -> Bool {
        guard canAddRouteStop, let progress = journey,
              let stop = activeRoute?.stops.first(where: { $0.id == id }),
              stopProgress.currentID != id, !stopProgress.completed.contains(id) else { return false }
        return LiveRouteStopInsertion.isAhead(stop.metres, travelled: progress.travelledMetres, pendingMetres: pendingRouteTarget)
    }

    func changeUpcomingWait(routeID: UUID, stopID: UUID, seconds: Double) -> String? {
        guard canAddRouteStop, let route = activeRoute, route.id == routeID, let progress = journey else {
            return "The trip changed. Reopen Route details to check the stop."
        }
        switch LiveRouteStopInsertion.changingWait(in: route.stops, id: stopID, seconds: seconds,
            progress: stopProgress, travelled: progress.travelledMetres, pendingMetres: pendingRouteTarget) {
        case .failure(let error): return error.message
        case .success(let stops):
            activeRoute?.stops = stops
            publishActivity(force: true)
            return nil
        }
    }

    var canEditRouteMovement: Bool { !isBusy && !routeStopping && !routeJumping && !routeSwitchPending }

    var currentPlannedSection: RouteTravelSection? {
        guard routeSectionSettingsEnabled, let route = activeRoute else { return nil }
        return RouteTravelSection.current(in: route.travelSections, at: journey?.travelledMetres ?? 0)
    }
    private func applyPlannedSection(at metres: Double) {
        guard routeSectionSettingsEnabled, let route = activeRoute,
              let section = RouteTravelSection.current(in: route.movementSections, at: metres), section.id != appliedSectionID else { return }
        let previous = route.movementSections.first { $0.id == appliedSectionID }
        appliedSectionID = section.id
        // The next dispatch reads the new planned speed. Keep momentum and the
        // acknowledgement clock unless this was a change of travel mode.
        if let previous, section.mode == previous.mode { return }
        travelMode = section.mode
        motionSpeed = 0
        speedRevision += 1
    }

    func usualSpeedMPH(for mode: TravelMode) -> Double { UsualSpeedRules.value(for: mode, stored: usualSpeeds) }
    func setUsualSpeedMPH(_ value: Double, for mode: TravelMode) {
        guard value.isFinite else { return }
        usualSpeeds[mode.rawValue] = mode.clampedSpeedMPH(value)
        if joystickActive, mode == travelMode { joystickSpeedOverride = nil }
    }
    func restoreStartingUsualSpeeds() {
        usualSpeeds = [:]
        joystickSpeedOverride = nil
    }

    func setCurrentRouteSmoothing(_ enabled: Bool) {
        guard canEditRouteMovement else { return }
        if activeRoute != nil {
            guard currentSmoothMovement != enabled else { return }
            routeSmoothMovement = enabled
        } else {
            guard smoothMovement != enabled else { return }
            smoothMovement = enabled
        }
        speedRevision += 1
        routeControls.signal()
        DeveloperLogStore.shared.record("route_smoothing_changed", ["enabled": String(enabled),
            "scope": activeRoute == nil ? "future_default" : "current_route"])
        publishActivity(force: true)
    }

    func speedMPH(for mode: TravelMode) -> Double {
        if !joystickActive, mode == .drive, let target = activeRoute?.manualDriveMPH { return target }
        return plannedSpeedMPH(for: mode)
    }

    func plannedSpeedMPH(for mode: TravelMode) -> Double {
        if joystickActive, mode == travelMode { return joystickSpeedOverride ?? usualSpeedMPH(for: mode) }
        if let section = currentPlannedSection, section.mode == mode {
            return mode.clampedSpeedMPH(sectionSpeedOverrides[section.id] ?? section.speedMPH)
        }
        return mode == .eBike ? EBikeSpeed.clamped(eBikeSpeedMPH) : mode.clampedSpeedMPH(modeSpeeds[mode.rawValue] ?? usualSpeedMPH(for: mode))
    }

    // An arrived route still holds the destination. A later preview or a jump
    // back onto the route uses this speed, without restarting playback here.
    var canEditDriveSpeed: Bool {
        guard canEditRouteMovement, isSpoofing, activeRoute != nil, travelMode == .drive,
              let journey, !restoredRouteAwaitingConnection, journey.state != .interrupted,
              (currentPlannedSection?.mode ?? travelMode) == .drive else { return false }
        return routeActive || journey.state == .arrived
    }

    func setManualDriveMPH(_ mph: Double?, routeID: UUID) {
        guard canEditDriveSpeed, let route = activeRoute, route.id == routeID,
              mph?.isFinite != false else { return }
        let target = mph.map { TravelMode.drive.clampedSpeedMPH($0) }
        guard target != route.manualDriveMPH else { return }
        activeRoute?.setActiveDriveMPH(target, mode: travelMode)
        speedRevision += 1
        routeControls.signal()
        // A mode switch warrants a checkpoint. Let the regular write throttle
        // coalesce slider changes rather than encoding a map on every drag.
        publishActivity(force: target == nil || route.manualDriveMPH == nil)
    }

    func finishRouteSpeedEdit(routeID: UUID) {
        guard activeRoute?.id == routeID else { return }
        saveTripCheckpoint(force: true)
    }

    func setSpeedMPH(_ value: Double, for mode: TravelMode, coalesceSectionEdits: Bool = false) {
        guard !routeSwitchPending else { return }
        if joystickActive, mode == travelMode {
            let speed = mode.clampedSpeedMPH(value)
            if joystickSpeedOverride != speed { joystickSpeedOverride = speed }
            return
        }
        let target = mode.clampedSpeedMPH(value)
        guard target != plannedSpeedMPH(for: mode) else { return }
        DeveloperLogStore.shared.record("speed_selected", ["mph": String(target), "mode": mode.rawValue])
        speedRevision += 1
        if let section = currentPlannedSection, section.mode == mode {
            objectWillChange.send()
            sectionSpeedOverrides[section.id] = target
            if let index = activeRoute?.travelSections.firstIndex(where: { $0.id == section.id }) {
                activeRoute?.travelSections[index].speedMPH = target
            }
            // The sheet flushes the final value on close. Backgrounding and
            // pausing still force a checkpoint even during a drag.
            publishActivity(force: !coalesceSectionEdits)
            return
        }
        if mode == .eBike { eBikeSpeedMPH = mode.clampedSpeedMPH(value) }
        else { modeSpeeds[mode.rawValue] = mode.clampedSpeedMPH(value) }
        publishActivity(force: false)
    }
    func cruiseSpeed(for mode: TravelMode) -> Double { SpeedConversion.metresPerSecond(mph: speedMPH(for: mode)) }

    func disableTraffic() {
        guard canEditRouteMovement, let traffic = activeRoute?.traffic else { return }
        let wasWaiting = stopProgress.currentID != nil
        settleStopInterval(removing: traffic.delays)
        if wasWaiting && stopProgress.currentID == nil {
            journey?.state = routePaused ? .paused : .moving
        }
        activeRoute?.traffic = nil
        jumpUndo = nil
        waitRevision += 1
        speedRevision += 1
        routeControls.signal()
        publishActivity(force: true)
    }

    func changeTravelMode(_ mode: TravelMode, keepCurrentPath: Bool = false) {
        guard canEditRouteMovement else { return }
        guard journey == nil || !travelMode.needsRouteChoice(changingTo: mode) || keepCurrentPath else { return }
        let preserveSpeed = routeSectionSettingsEnabled && mode == travelMode ? plannedSpeedMPH(for: mode) : nil
        let changedMode = mode != travelMode
        if mode != .drive {
            disableTraffic()
            // An explicit mode replacement discards the remaining driving legs.
            // Passing through a planned walking leg keeps the drive override.
            activeRoute?.manualDriveMPH = nil
        }
        routeSectionSettingsEnabled = false
        activeRoute?.travelSections = []
        sectionSpeedOverrides = [:]
        appliedSectionID = nil
        travelMode = mode
        if let preserveSpeed { setSpeedMPH(preserveSpeed, for: mode) }
        else if changedMode {
            if joystickActive { joystickSpeedOverride = nil }
            else { setSpeedMPH(usualSpeedMPH(for: mode), for: mode) }
        }
        speedRevision += 1
        publishActivity(force: true)
    }

    func maneuverJumpTarget(routeID: UUID, generation: Int, stepIndex: Int, approach: TurnApproach) -> Double? {
        guard generation == commandGeneration, let route = activeRoute, route.id == routeID,
              journey != nil, route.instructions.indices.contains(stepIndex),
              let anchor = route.instructions[stepIndex].jumpAnchor(on: route.track, source: route.source,
                  previousEnd: stepIndex == 0 ? 0 : route.instructions[stepIndex - 1].endDistance) else { return nil }
        let profile = route.timingCache.profile(routeID: route.id, track: route.track, mode: travelMode,
            speed: cruiseSpeed(for: travelMode), smooth: currentSmoothMovement, stops: route.playbackStops, sections: route.movementSections,
            limits: route.appliedRoadLimits, pace: route.traffic?.pace)
        guard let candidate = profile.metres(before: anchor.metres, leadSeconds: approach.seconds) else { return nil }
        let previousTurn = route.instructions.prefix(stepIndex).reversed().lazy
            .compactMap { $0.maneuver?.metres }.first { $0 < anchor.metres } ?? 0
        let previousStop = route.playbackStops.lazy.map { $0.metres }.filter { $0 < anchor.metres }.max() ?? 0
        return approach.target(candidate: candidate, after: max(previousTurn, previousStop), turn: anchor.metres)
    }

    func canReviewManeuverJump(to target: Double, direction: RouteSeekDirection) -> Bool {
        guard let travelled = journey?.travelledMetres,
              direction.allows(target: target, from: travelled) else { return false }
        return pendingRouteTarget.map { direction.allows(target: target, from: $0) } ?? true
    }

    func jumpBeforeManeuver(routeID: UUID, generation: Int, stepIndex: Int, approach: TurnApproach,
                            reviewedMetres: Double, direction: RouteSeekDirection, pairing: PairingStore,
                            trace: RouteDiagnosticAttempt) -> Bool {
        guard let target = maneuverJumpTarget(routeID: routeID, generation: generation,
            stepIndex: stepIndex, approach: approach), abs(reviewedMetres - target) < 0.01,
              canReviewManeuverJump(to: target, direction: direction) else {
            trace.record("rejected", ["reason": "review_changed"])
            return false
        }
        return seekRoute(RouteSeek(routeID: routeID, metres: target, expiresAt: Date().addingTimeInterval(30)),
                         pairing: pairing, trace: trace, direction: direction)
    }

    func consumeRouteSeekCompletion(_ attemptID: UUID) {
        guard routeSeekCompletion?.attemptID == attemptID else { return }
        routeSeekCompletion = nil
    }

    @discardableResult
    func seekRoute(_ selection: RouteSeek, pairing: PairingStore, trace suppliedTrace: RouteDiagnosticAttempt? = nil,
                   direction: RouteSeekDirection? = nil) -> Bool {
        let trace = suppliedTrace ?? RouteDiagnosticAttempt(kind: .marker, routeID: selection.routeID)
        trace.record("requested", ["metres": String(selection.metres), "epoch": String(epoch)])
        DeveloperLogStore.shared.record("route_jump_tapped", ["route": selection.routeID.uuidString, "metres": String(selection.metres)])
        guard let plan = activeRoute,
              let accepted = AcceptedRouteSeek(selection, routeID: plan.id, now: Date(), direction: direction) else {
            trace.record("rejected", ["reason": "marker_expired_invalid_or_route_changed"])
            lastError = direction == nil ? "This route marker expired. Hold the route again to choose a point."
                : "This jump is no longer available. Review the step again."
            return false
        }
        guard canEditRouteMovement, isSpoofing, pairing.hasPairingFile else {
            trace.record("rejected", ["reason": !pairing.hasPairingFile ? "pairing_missing" : (!isSpoofing ? "connection_not_active" : "command_pending")])
            lastError = isSpoofing ? "Wait for the pending route command to finish." : "Reconnect before teleporting along this route."
            return false
        }
        switchAuthorization.interrupt()
        cancelNextDeparture()
        routeSeekCompletion = nil
        pendingSeek = (accepted, routePaused, nil, trace)
        trace.record("queued", ["epoch": String(epoch)])
        routeJumping = true
        journey?.state = .seeking
        routeActive = true
        if routeTask == nil { startRoutePlayback(plan, pairing: pairing, ticket: epoch, initialWrite: false) }
        publishActivity(force: true)
        return true
    }

    var routePauseRequest: RoutePauseRequest {
        RoutePauseRequest(worker: routeWorkerID, revision: pauseRevision, pause: !routePaused)
    }

    func applyRoutePause(_ request: RoutePauseRequest) {
        guard routeActive, canEditRouteMovement, journey?.state != .pausing,
              request.applies(to: routeWorkerID, revision: pauseRevision, paused: routePaused) else { return }
        DeveloperLogStore.shared.record("route_pause_continue_tapped")
        if routePaused, effectivePhase != .active { return }
        if !routePaused { settleStopInterval() }
        routePaused = request.pause
        recovery.resumePolicy.setAllowed(!routePaused)
        motionSpeed = 0
        waitRevision += 1
        journey?.state = RouteRefreshPolicy.stateAfterPause(paused: routePaused, writeInFlight: sendInFlight,
                                                           waitingAtStop: stopProgress.currentID != nil)
        publishActivity(force: true)
    }

    /// End playback but keep spoofing at the last location actually sent.
    /// An in-flight write cannot be cancelled; leave "Stopping route" visible
    /// until it settles, then remove the route without issuing another point.
    func stopRoute() {
        DeveloperLogStore.shared.record("stop_route_tapped")
        cancelNextRoute()
        guard journey != nil, !routeStopping, !isBusy else { return }
        discardRecovery()
        if let routeTask {
            closePausedRefresh()
            routeStopping = true
            routePaused = true
            journey?.state = .stopping
            routeTask.cancel()
        } else {
            cancelRoute()
        }
        publishActivity(force: true)
    }

    private func cancelRoute(clearJourney: Bool = true) {
        resetRouteSwitch()
        openingTravelDeparture = nil
        cancelNextRoute()
        recoveringRoute = false
        routeWorkerID = UUID()
        routeSpeedSamples.reset()
        clearRouteMarkerPresentation()
        pendingSeek?.trace.record("cancelled_or_replaced")
        pendingSeek = nil
        routeSeekCompletion = nil
        routeJumping = false
        jumpUndo = nil
        motionSpeed = 0
        waitRevision += 1
        routeTask?.cancel()
        routeTask = nil
        routeActive = false
        routePaused = false
        routeStopping = false
        if clearJourney {
            discardRecovery()
            clearRouteDisplay()
        }
        else { journey?.state = .interrupted }
        if pausedRefresh?.owner == .arrivedRoute { closeIdleRefresh() }
    }

    private func clearRouteDisplay() {
        tripRun = TripRun()
        preparedRouteConfirmation = nil
        routeSmoothMovement = nil
        activeSavedTripID = nil
        jumpUndo = nil
        activeRoute = nil
        journey = nil
        stopProgress = RouteStopProgress()
        routeSectionSettingsEnabled = false
        sectionSpeedOverrides = [:]
        appliedSectionID = nil
    }

    private func cancelNextDeparture() {
        nextRouteTask?.cancel()
        nextRouteTask = nil
        nextRouteDueAt = nil
    }

    /// Clearing the queue never clears the currently held location or route.
    /// This permission is deliberately absent from persistence and recovery.
    func cancelNextRoute() {
        cancelNextDeparture()
        travelSource = nil
        nextRoutePlan = nil
    }

    // The target remains visible after interruption but requires an explicit
    // arrival action. Leave unrelated, ordinary planner queues untouched.
    private func interruptTravelDeparture() {
        if openingTravelDeparture == epoch {
            // The linked departure has consumed its slot but has not received
            // its first acknowledgement. Revoke the writer before another leg
            // can move. A late native reply cannot authorize resumption.
            SessionLifetime.shared.revokeWrites(writeToken)
            checkEvidence(rejectedHeartbeat: true)
            return
        }
        guard travelSource != nil, let next = nextRoutePlan, next.automatically else { return }
        cancelNextDeparture()
        nextRoutePlan = NextRoutePlan(prepared: next.prepared, waitSeconds: 0, automatically: false)
    }

    func startNextRoute(pairing: PairingStore) {
        guard let source = activeRoute, nextRoutePlan?.automatically == false,
              journey?.state == .arrived, !routeActive, !isBusy,
              !stopInFlight, effectivePhase == .active else { return }
        scheduleNextRoute(after: source.id, pairing: pairing, manual: true)
    }

    private func departIfReady(pairing: PairingStore, deadline: TimeInterval) -> Bool {
        guard let next = nextRoutePlan, let source = activeRoute,
              journey?.state == .arrived, !routeActive, !isBusy, !sendInFlight,
              !stopInFlight, effectivePhase == .active, next.begins(at: source),
              let simulated, RoutePoint(simulated).distance(to: RoutePoint(next.route.origin.coordinate)) <= 5,
              ProcessInfo.processInfo.systemUptime < deadline else {
            return false
        }
        let linked = travelSource != nil
        if let travelSource {
            guard appActive, pairing === activePairingStore, pairing.hasPairingFile,
                  pairing.revision == travelSource.pairing,
                  AppDataWorkspace.shared.context.generation == travelSource.workspace,
                  !clearUnconfirmed, !SessionLifetime.shared.stopPending,
                  autoStopDeadline.map({ Date() < $0 }) ?? true,
                  RoutePoint(simulated).distance(to: next.route.track.point(at: 0)) <= 5 else { return false }
        }
        // Consume before Start; failure or retry cannot launch the queue twice.
        cancelNextRoute()
        let started = startPreparedRoute(next.prepared, pairing: pairing, departureDeadline: deadline) { [weak self] in
            self?.openingTravelDeparture = nil
        }
        if linked && started { openingTravelDeparture = epoch }
        return started
    }

    private func scheduleNextRoute(after routeID: UUID, pairing: PairingStore, manual: Bool = false) {
        guard let next = nextRoutePlan, next.automatically != manual, nextRouteTask == nil else { return }
        if travelSource != nil && !appActive { interruptTravelDeparture(); return }
        let ticket = epoch
        let delay = manual ? 0 : next.waitSeconds
        let due = ProcessInfo.processInfo.systemUptime + delay
        if !manual { nextRouteDueAt = Date().addingTimeInterval(delay) }
        nextRouteTask = Task { @MainActor [weak self] in
            // The countdown began before this task could run. Time spent
            // queued on the main actor is part of the selected wait.
            let remaining = due - ProcessInfo.processInfo.systemUptime
            if remaining > 0 {
                do { try await Task.sleep(for: .seconds(remaining)) }
                catch { return }
            }
            guard let self, !Task.isCancelled, self.epoch == ticket, self.nextRoutePlan === next else { return }
            // A held-location heartbeat can already own the native write slot
            // at the deadline. Await its signal instead of treating that normal
            // overlap as connection loss, while retaining the bounded deadline.
            while self.sendInFlight {
                let remaining = due + NextRouteTiming.maximumLateness - ProcessInfo.processInfo.systemUptime
                guard remaining > 0 else { break }
                let revision = self.routeConnection.revision
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                if manual, ValidationFixture.routeChainOverlap {
                    LocationEngine.routeSeekWrite.departureWaiting(on: self.activeWriteID)
                }
                #endif
                await self.routeConnection.wait(after: revision, timeout: remaining)
                guard !Task.isCancelled, self.epoch == ticket, self.nextRoutePlan === next else { return }
            }
            let atOrigin = self.simulated.map {
                RoutePoint($0).distance(to: RoutePoint(next.route.origin.coordinate)) <= 5
            } ?? false
            let now = ProcessInfo.processInfo.systemUptime
            let decision = NextRouteTiming.decision(now: now, due: due,
                connected: self.effectivePhase == .active,
                sameRoute: self.activeRoute?.id == routeID && self.journey?.state == .arrived, atOrigin: atOrigin)
            self.nextRouteTask = nil
            let deadline = NextRouteTiming.firstWriteDeadline(due: due, startingAt: now)
            guard decision == .start, self.departIfReady(pairing: pairing, deadline: deadline) else {
                self.cancelNextRoute()
                self.lastError = "The next route was cancelled because its connection or timing changed. Your current location was not moved by this plan."
                return
            }
            DeveloperLogStore.shared.record("next_route_started", ["mode": next.mode.rawValue])
        }
    }

    private func beginSession(pairing: PairingStore, boundOpening: Bool = false,
                              departureDeadline: TimeInterval? = nil) -> Bool {
        guard !terminating, !stopInFlight else { return false }
        guard !clearVerificationPending else {
            lastError = "Wait for your iPhone location before starting another session."
            return false
        }
        guard !clearUnconfirmed else {
            lastError = "Retry the pending clear before starting another session."
            return false
        }
        if hasSession {
            refreshSessionSafety(pairing: pairing)
            guard hasSession, !stopInFlight else { return false }
        }
        automaticStop = false
        autoStopTriggered = false
        // Automatic recovery can start while a pairing sheet is still open.
        // Cancel before a queued native callback can replace this session’s credentials.
        PairOnDeviceService.cancelCurrentAttempt()
        openingDeadline?.cancel()
        openingDeadline = nil
        let openingLimit = SessionTiming.operationDeadline
        ConnectionMethods.shared.captureForRecovery()
        writeToken = SessionLifetime.shared.beginWrites(
            deadline: boundOpening ? ProcessInfo.processInfo.systemUptime + openingLimit : departureDeadline,
            autoStop: autoStopDeadline)
        locationMayRemainBeforeAttempt = requiresClear || sendInFlight || clearUnconfirmed
        clearUnconfirmed = false
        clearAcceptedAt = nil
        clearProvider = nil
        postClearFix = .unknown
        stopResult = nil
        lastError = nil
        DeveloperLogStore.shared.record("session_start_requested", ["previous_location_may_remain": String(locationMayRemainBeforeAttempt)])
        // Freeze the pre-spoof fix. Core Location may now echo our simulation.
        locationKeeper.acceptDeviceFixes = false
        epoch += 1
        if !sessionRequested { verification.reset(); sessionID = UUID(); startedAt = safety?.start ?? Date(); lastConfirmedAt = nil; sessionSpotName = nil }
        sessionRequested = true
        requiresClear = true
        refreshSessionSafety(pairing: pairing)
        guard sessionRequested else { return false }
        // LocationEngine records the durable marker immediately before writing.
        // UI may show a pending action here, but setup alone is not simulation.
        warnedFailure = false
        warnedUnverified = false
        status = .connecting
        if boundOpening {
            let ticket = epoch
            waitingForPhone = false
            openingDeadline = Task {
                let progressDelay = min(3.0, openingLimit)
                do { try await Task.sleep(for: .seconds(progressDelay)) } catch { return }
                guard ticket == epoch, isBusy, sessionRequested, !Task.isCancelled else { return }
                waitingForPhone = true
                do { try await Task.sleep(for: .seconds(openingLimit - progressDelay)) } catch { return }
                guard ticket == epoch, isBusy, sessionRequested else { return }
                SessionLifetime.shared.revokeWrites(writeToken)
                epoch += 1
                openingDeadline = nil
                operationStartedAt = nil
                // Admission and its durable marker share one gate lock, so an
                // already admitted native set remains visible here even while
                // its completion is still in flight.
                requiresClear = SessionLifetime.shared.previousLocationMayRemain || locationMayRemainBeforeAttempt
                sessionRequested = requiresClear
                if !requiresClear {
                    startedAt = nil
                    cancelSafety()
                    ConnectionMethods.shared.finishRecovery()
                }
                isBusy = false
                activeWriteID = nil
                sendInFlight = false
                monitorTask?.cancel()
                monitorTask = nil
                status = .dropped("Connection check timed out.")
                lastError = requiresClear ? nil : "Connection check timed out. Check Wi-Fi or your hotspot and retry."
                pinIsPreview = pin != nil && !requiresClear
                locationKeeper.acceptDeviceFixes = !requiresClear
                endBackground()
                publishActivity(force: true)
            }
        }
        operationStartedAt = Date()
        isBusy = true
        beginBackground()
        publishActivity(force: true)
        if !notificationPermission { enableNotifications() }
        return true
    }

    private enum CommandResult: Equatable { case sent(acceptedAt: TimeInterval), busy, invalidated, failed }

    private func apply(_ coordinate: CLLocationCoordinate2D, pairing: PairingStore, markRecent: Bool, ticket: Int,
                       confirmedName: SessionSpotName? = nil, trace: RouteDiagnosticAttempt? = nil,
                       refreshHeldPoint: Bool = false, switchingRoute: Bool = false) async -> CommandResult {
        guard ticket == epoch, sessionRequested, !stopInFlight, !Task.isCancelled else {
            trace?.record("invalidated_before_write"); return .invalidated
        }
        if let deadline = autoStopDeadline, Date() >= deadline {
            refreshSessionSafety(pairing: pairing)
            return .invalidated
        }
        guard !sendInFlight else { return .busy }
        let gate = SessionLifetime.shared
        let update = SessionLifetime.ActiveUpdate(phase: status.phase, refreshHeldPoint: refreshHeldPoint)
        let heartbeat: UUID?
        if update != nil {
            guard let id = gate.beginHeartbeat(writeToken, previous: lastConfirmedAt,
                                               seconds: preferences.connectionCheckSeconds) else {
                checkEvidence()
                return .invalidated
            }
            heartbeat = id
        } else {
            heartbeat = nil
        }
        let writeID = heartbeat ?? UUID()
        activeWriteID = writeID
        sendInFlight = true
        defer {
            if let heartbeat { gate.releaseRefresh(heartbeat) }
            // An old command still owns the physical write slot until it
            // finishes, even when a queued user command has changed epochs.
            if activeWriteID == writeID {
                activeWriteID = nil
                sendInFlight = false
                if ticket == epoch {
                    operationStartedAt = nil
                    // A tab or foreground transition can overlap the last write.
                    if joystickActive || journey?.state == .arrived { startIdleRefresh() }
                }
            }
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if update == .held, let heartbeat, ValidationFixture.heartbeatCase != nil,
               let report = ValidationHeldHeartbeat.report(heartbeat, session: self, attempts: diagnosticWriteCount,
                   sameEpoch: ticket == epoch, parentOpen: gate.acceptsWrite(writeToken)) {
                validationHeartbeatReport = report
            }
            #endif
        }
        operationStartedAt = Date()
        lastAttemptAt = Date()
        startMonitor(pairing: pairing)
        verification.closeLastInterval()
        let commandStart = Date()
        diagnosticWriteCount += 1
        trace?.record("write_requested", ["write": writeID.uuidString, "epoch": String(ticket)])
        if DeveloperLogStore.shared.enabled {
            DeveloperLogStore.shared.record("location_write_requested", ["id": writeID.uuidString,
                "latitude": String(coordinate.latitude), "longitude": String(coordinate.longitude), "epoch": String(ticket)])
        }
        let explicit = markRecent || status == .connecting || status == .reconnecting
        let token = writeToken
        let endpoint = TunnelConfig.targetIP
        let pairingPath = pairing.pairingPath
        @MainActor func ownsCommand() -> Bool {
            ticket == epoch && token == writeToken && activeWriteID == writeID &&
                sessionRequested && !stopInFlight && !status.isDropped
        }
        func send() async -> Result<TimeInterval, LocationEngineError> {
            await LocationEngine.set(latitude: coordinate.latitude, longitude: coordinate.longitude,
                                     pairingPath: pairingPath, deviceIP: endpoint, writeToken: heartbeat ?? token,
                                     explicit: explicit, update: update)
        }
        var result = await send()
        if let heartbeat {
            guard activeWriteID == heartbeat, ticket == epoch else { return .invalidated }
            if case .failure = result { gate.revokeWrites(token) }
        }
        // Retry only a requested bootstrap that failed before sending anything.
        // A failed native location write is ambiguous and must never be replayed.
        if explicit, case .failure(let error) = result, error.canRetryOpening,
           ownsCommand(), !Task.isCancelled {
            status = .reconnecting
            publishActivity(force: true, checkpoint: false)
            do { try await Task.sleep(for: .seconds(1)) } catch { return .invalidated }
            guard ownsCommand() else { return .invalidated }
            // A queued departure can expire during the retry delay. Finish
            // the original failure so the current session leaves reconnecting.
            if gate.acceptsWrite(token) { result = await send() }
        }
        if trace != nil || DeveloperLogStore.shared.enabled {
            var details = ["id": writeID.uuidString, "duration_ms": String(Int(Date().timeIntervalSince(commandStart) * 1000)),
                           "current_operation": String(ticket == epoch && sessionRequested)]
            switch result {
            case .success: details["result"] = "accepted"
            case .failure(let error): details["result"] = "failed"; details["stage"] = String(describing: error)
            }
            DeveloperLogStore.shared.record("location_write_result", details)
            trace?.record("write_result", ["write": writeID.uuidString, "result": details["result"] ?? "unknown",
                                          "current_operation": details["current_operation"] ?? "unknown"])
        }
        guard ownsCommand() else { return .invalidated }
        if let deadline = autoStopDeadline, Date() >= deadline {
            refreshSessionSafety(pairing: pairing)
            return .invalidated
        }
        openingDeadline?.cancel()
        openingDeadline = nil
        if recoveringRoute { recoveringRoute = false }
        if isBusy { isBusy = false }
        switch result {
        case .success(let acceptedAt):
            let confirmedAt: Date
            if let heartbeat {
                guard let stamp = gate.heartbeatOrRevoke(token, id: heartbeat, previous: lastConfirmedAt,
                                                         lifetime: connectionEvidenceLifetime) else {
                    checkEvidence(rejectedHeartbeat: true)
                    return .invalidated
                }
                confirmedAt = stamp
            } else {
                confirmedAt = SessionLifetime.confirmationDate(at: acceptedAt)
            }
            // A failed opening with no write leaves the next-session choice
            // intact. Subsequent updates must never re-arm it.
            if preferences.nextAutoStopMinutes != 0 { preferences.nextAutoStopMinutes = 0 }
            locationMayRemainBeforeAttempt = true
            if reopenedWithoutConnection { reopenedWithoutConnection = false }
            let changed = status != .active
            if let confirmedName { sessionSpotName = confirmedName }
            let displacedMetres = pendingSeek != nil && trace == nil ? pendingRouteTarget : nil
            if simulated?.latitude != coordinate.latitude || simulated?.longitude != coordinate.longitude {
                LastAcceptedLocation(point: RoutePoint(coordinate), acceptedAt: confirmedAt).save(in: AppDataWorkspace.defaults)
                if let displacedMetres {
                    displacedWrite = (coordinate, displacedMetres)
                } else {
                    displacedWrite = nil
                    simulated = coordinate
                }
            } else if trace != nil {
                displacedWrite = nil
                LastAcceptedLocation(point: RoutePoint(coordinate), acceptedAt: confirmedAt).save(in: AppDataWorkspace.defaults)
            }
            // A keep-alive must not move the pin the user is currently choosing.
            if markRecent {
                if !pinIsPreview { pin = coordinate }
                pushRecent(coordinate)
            }
            if reliability.running { reliability.confirmed(configuration: reliabilityConfiguration) }
            lastConfirmedAt = confirmedAt
            verification.confirmed(coordinate, at: confirmedAt)
            if changed { status = .active }
            RemoteFindMyController.shared.refreshLifecycle()
            CompanionClient.shared.tick()
            if lastError != nil { lastError = nil }
            warnedUnverified = false
            warnedFailure = false
            sessionLocationKeepAlive = true
            updateLocationTracking()
            if let confirmation = preparedRouteConfirmation, confirmation.id == activeRoute?.id {
                preparedRouteConfirmation = nil
                DeveloperLogStore.shared.record("prepared_route_confirmed")
                confirmation.didStart()
            }
            // The switch worker publishes the replacement and its checkpoint together.
            if !switchingRoute { publishActivity(force: changed) }
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            if !injectedSafetyBoundary {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--auto-stop-due") || args.contains("--check-in-due") {
                    injectedSafetyBoundary = true
                    let stop = args.contains("--auto-stop-due")
                    let elapsed = TimeInterval((stop ? 60 : preferences.reminderMinutes) * 60)
                    safety = SessionSafety(start: Date().addingTimeInterval(-elapsed),
                        reminderMinutes: preferences.reminderMinutes, autoStopMinutes: stop ? 60 : selectedTimeLimit)
                    startedAt = safety?.start
                    refreshSessionSafety(pairing: pairing)
                    if !sessionRequested { return .invalidated }
                }
            }
#endif
            return .sent(acceptedAt: acceptedAt)
        case .failure(let error):
            if update == .held {
                SessionDiagnostics.shared.recordInterruption(in: self, refreshFailed: true, timedOut: false,
                                                            pending: false, scheduledCheck: nil)
            }
            reliability.failed(configuration: reliabilityConfiguration)
            requiresClear = SessionFailureRules.needsClear(previousLocationMayRemain: locationMayRemainBeforeAttempt,
                                                          failedBeforeWrite: error.failedBeforeWrite)
            if !requiresClear {
                if SessionLifetime.shared.locationCleared() {
                    ConnectionMethods.shared.finishRecovery()
                    sessionRequested = false
                    locationKeeper.acceptDeviceFixes = true
                    pinIsPreview = pin != nil
                    if let pin {
                        let point = RoutePoint(pin)
                        if previewSpotName?.point != point {
                            previewSpotName = confirmedName?.point == point ? confirmedName : nil
                        }
                    }
                    startedAt = nil
                    cancelSafety()
                } else {
                    // Evidence still exists or could not be removed. Keep the
                    // session and its Stop action so the user can clear it.
                    DeveloperLogStore.shared.record("clear_evidence_cleanup_failed")
                    requiresClear = true
                }
            }
            monitorTask?.cancel(); monitorTask = nil
            status = .dropped(error.localizedDescription)
            lastError = requiresClear ? nil
                                      : "Spoofing did not start. No location was sent. " + error.localizedDescription
            // A failed final write still ends playback when Stop route was
            // explicitly requested; the session separately reports failure.
            let returnToPreview = preparedRouteConfirmation?.id == activeRoute?.id
                && preparedRouteConfirmation != nil && !requiresClear
            if preparedRouteConfirmation != nil {
                DeveloperLogStore.shared.record("prepared_route_start_failed", ["preview_restored": String(returnToPreview),
                    "location_may_remain": String(requiresClear)])
            }
            cancelRoute(clearJourney: routeStopping || returnToPreview)
            stopJoystick()
            sessionLocationKeepAlive = false
            updateLocationTracking()
            endBackground()
            if !warnedFailure && !warnedUnverified {
                warnedFailure = true
                warn(title: requiresClear ? "Elsepin connection lost" : "Elsepin couldn't start", message: requiresClear ? "A location update failed. The previous location may still be set." : "The connection failed before a location could be sent.")
            }
            publishActivity(force: true)
            return .failed
        }
    }

    private func runJoystick(pairing: PairingStore, ticket: Int, startedAt: Double) async {
        var clock = MovementPlaybackClock(now: startedAt, interval: MovementPlaybackClock.joystickInterval)
        var mode = travelMode
        var cruise = cruiseSpeed(for: mode)
        defer { if !Task.isCancelled { joystickTask = nil } }
        while !Task.isCancelled, joystickActive, ticket == epoch {
            if !isSpoofing || sendInFlight || idleRefreshWorker != nil {
                await routeConnection.wait(after: routeConnection.revision)
                clock.reset(now: ProcessInfo.processInfo.systemUptime)
                continue
            }
            let connectionRevision = routeConnection.revision
            let delay = clock.delay(now: ProcessInfo.processInfo.systemUptime)
            if delay > 0 {
                do { try await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(8)) } catch { return }
            }
            guard !Task.isCancelled, joystickActive, ticket == epoch else { return }
            guard isSpoofing, !sendInFlight, idleRefreshWorker == nil, connectionRevision == routeConnection.revision else {
                clock.reset(now: ProcessInfo.processInfo.systemUptime)
                continue
            }
            let updatedCruise = cruiseSpeed(for: travelMode)
            if mode != travelMode || cruise != updatedCruise {
                mode = travelMode
                cruise = updatedCruise
                clock.reset(now: ProcessInfo.processInfo.systemUptime)
                continue
            }
            let result = await sendJoystickStep(joystickVector, cruise: cruise,
                elapsed: clock.advance(now: ProcessInfo.processInfo.systemUptime), pairing: pairing, ticket: ticket)
            if result == .busy {
                clock.reset(now: ProcessInfo.processInfo.systemUptime)
                continue
            }
            guard case .sent(let acceptedAt) = result else { return }
            // A busy map can resume this task long after the device acknowledged.
            // Count real elapsed travel while keeping the clock's stall guard.
            clock.confirm(now: acceptedAt)
        }
    }

    private func sendJoystickStep(_ vector: CGVector, cruise: Double, elapsed: Double,
                                  pairing: PairingStore, ticket: Int) async -> CommandResult {
        let magnitude = hypot(vector.dx, vector.dy)
        guard magnitude > 0.08, let current = simulated else { return .invalidated }
        let metres = cruise * min(1.0, magnitude) * elapsed
        // Re-read the heading so movement follows the camera as it turns.
        let direction = MapJoystickProjection.vector(right: Double(vector.dx),
            down: Double(vector.dy), heading: joystickMapHeading)
        guard let point = MapJoystickProjection.offset(from: RoutePoint(current),
            eastMeters: direction.east / magnitude * metres,
            northMeters: direction.north / magnitude * metres) else { return .invalidated }
        return await apply(point.coordinate, pairing: pairing, markRecent: false, ticket: ticket)
    }

    private weak var activePairingStore: PairingStore?

    private var reportedRefreshAttempts = 0
    private var pausedRefresh: SessionLifetime.PausedRefresh? {
        monitorSchedule.pausedRefreshID.flatMap { SessionLifetime.shared.pausedRefresh($0) }
    }

    private func closePausedRefresh() {
        if let id = monitorSchedule.pausedRefreshID { SessionLifetime.shared.closeRefresh(id) }
    }

    // Keep the same confirmation task through menus and tab transitions.
    // Only an actual gesture on Map should take the point away from it.
    func joystickMapTabChanged(isSelected: Bool) {
        let leaving = !isSelected
        guard joystickActive, joystickOffMap != leaving else { return }
        joystickOffMap = leaving
        if leaving { cancelJoystickInput() }
        startIdleRefresh()
    }

    // Keep the last accepted point current if the UI stalls. A queued trip
    // retains its normal monitor so departure can await the active write.
    private func startIdleRefresh() {
        guard appActive, !terminating, idleRefreshWorker == nil, monitorSchedule.pausedRefreshID == nil,
              joystickTask == nil, joystickVector == .zero, !joystickNudging,
              !routeActive, routeTask == nil, isSpoofing else { return }
        let owner: SessionLifetime.PausedRefresh.Owner
        let pairing: PairingStore
        if joystickActive {
            guard journey == nil,
                  let context = joystickContext, context.ticket == epoch else { return }
            owner = .idleJoystick
            pairing = context.pairing
        } else {
            guard journey?.state == .arrived, activeRoute != nil, nextRoutePlan == nil,
                  let store = activePairingStore else { return }
            owner = .arrivedRoute
            pairing = store
        }
        guard pairing.hasPairingFile, let (id, worker) = startStationaryRefresh(pairing: pairing, owner: owner) else { return }
        idleRefreshWorker = worker
        Task { [weak self] in
            await worker.value
            self?.finishIdleRefresh(id)
        }
    }

    private func closeIdleRefresh() {
        guard let worker = idleRefreshWorker, let id = monitorSchedule.pausedRefreshID else { return }
        let gate = SessionLifetime.shared
        gate.closeRefresh(id)
        worker.cancel()
        // A sleeping worker can release immediately. An admitted request
        // retains the slot until the native writer replies or we revoke it.
        if gate.pausedRefresh(id)?.started == nil { finishIdleRefresh(id) }
    }

    private func finishIdleRefresh(_ id: UUID) {
        guard idleRefreshWorker != nil, monitorSchedule.pausedRefreshID == id else { return }
        let gate = SessionLifetime.shared
        gate.closeRefresh(id)
        checkEvidence() // Merge the writer's actual receipt before releasing the slot.
        guard monitorSchedule.pausedRefreshID == id else { return }
        monitorSchedule.releasePausedRefresh(id, in: gate)
        idleRefreshWorker = nil
        routeConnection.signal()
        // Recheck eligibility after tab, cadence or foreground changes.
        startIdleRefresh()
    }

    private func stationaryRefresh(_ id: UUID, point: CLLocationCoordinate2D, pairing: PairingStore) -> Task<Void, Never> {
        let gate = SessionLifetime.shared
        monitorSchedule.pausedRefreshID = id
        reportedRefreshAttempts = 0
        let endpoint = TunnelConfig.targetIP
        let path = pairing.pairingPath
        let latitude = point.latitude, longitude = point.longitude
        let notify: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.monitorSchedule.pausedRefreshID == id else { return }
                self.checkEvidence()
            }
        }
        return Task.detached(priority: .userInitiated) {
            while !Task.isCancelled, let state = gate.pausedRefresh(id), !state.closing {
                let delay = state.next.timeIntervalSinceNow
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    continue // Recheck the due date after an early wake or clock change.
                }
                guard !Task.isCancelled else { return }
                guard gate.startRefresh(id) else {
                    if state.next > Date() { continue }
                    notify()
                    return
                }
                let result = await LocationEngine.set(latitude: latitude, longitude: longitude, pairingPath: path,
                    deviceIP: endpoint, writeToken: id)
                let accepted: Bool
                switch result {
                case .success(let uptime):
                    accepted = gate.finishRefresh(id, acceptedAt: SessionLifetime.confirmationDate(at: uptime))
                case .failure(.notActive):
                    accepted = gate.finishRefresh(id, acceptedAt: nil, invalidated: true)
                case .failure:
                    accepted = gate.finishRefresh(id, acceptedAt: nil)
                }
                notify()
                if !accepted { return }
            }
        }
    }

    // Only refresh the confirmed, stationary point. A slow map render must
    // not starve a phone check or advance a route without confirmation.
    private func startStationaryRefresh(pairing: PairingStore, owner: SessionLifetime.PausedRefresh.Owner)
        -> (id: UUID, task: Task<Void, Never>)? {
        let gate = SessionLifetime.shared
        let interval = connectionCheckInterval
        guard appActive, !routeStopping, !stopInFlight, !sendInFlight, !isBusy,
              sessionRequested, pendingSeek == nil, !routeSwitchPending, let point = simulated,
              let confirmed = lastConfirmedAt,
              let id = gate.pauseWrites(writeToken, confirmed: confirmed,
                  next: lastAttemptAt.addingTimeInterval(interval),
                  seconds: preferences.connectionCheckSeconds, owner: owner) else { return nil }
        return (id, stationaryRefresh(id, point: point, pairing: pairing))
    }

    // Pausing freezes the countdown. Even after Skip wait the same point
    // needs confirmations until Resume. Join the writer before moving.
    private func waitAtRoutePoint(after revision: UInt64, pairing: PairingStore, stopID: UUID? = nil) async {
        guard !Task.isCancelled else { return }
        let ticket = epoch, worker = routeWorkerID
        let gate = SessionLifetime.shared
        let refresh = startStationaryRefresh(pairing: pairing, owner: stopID == nil ? .pausedRoute : .timedStop)
        var observed = revision
        repeat {
            if let stopID, !routePaused {
                publishActivity(force: false)
                let interval = DisplayEnergyPolicy.stopWaitInterval(remaining: stopProgress.remainingSeconds,
                    foreground: appActive, constrained: lowPower)
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                if validationFirstWait == nil {
                    validationFirstWait = (appActive, interval, pausedRefresh?.owner == .timedStop ? refresh?.id : nil)
                }
                #endif
                stopInterval = (stopID, ProcessInfo.processInfo.systemUptime, interval, appActive)
                await routeControls.wait(after: observed, timeout: interval)
                guard !Task.isCancelled, ticket == epoch, worker == routeWorkerID else { break }
                settleStopInterval()
                guard (routePaused || stopProgress.currentID == stopID), pendingSeek == nil, !routeSwitchPending,
                      appActive, effectivePhase == .active else { break }
            } else {
                await routeControls.wait(after: observed)
            }
            guard let refresh, gate.pausedRefresh(refresh.id)?.closing == false else { break }
            observed = routeControls.revision
        } while !Task.isCancelled
        guard let refresh else { return }
        let id = refresh.id
        gate.closeRefresh(id)
        refresh.task.cancel()
        await refresh.task.value
        guard monitorSchedule.pausedRefreshID == id else { return }
        checkEvidence()
        // End Route cancels this worker but keeps the location held. Stop or
        // an evidence failure invalidates the ID instead, leaving no handoff.
        monitorSchedule.releasePausedRefresh(id, in: gate)
    }

    private func startMonitor(pairing: PairingStore) {
        guard !terminating else { return }
        activePairingStore = pairing
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self?.monitorDelay else { return }
                let scheduled = ProcessInfo.processInfo.systemUptime + delay
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                self?.nextEvidenceCheck = scheduled
                #endif
                do { try await self?.monitorSchedule.wait(for: delay) } catch { return }
                guard let self else { return }
                checkEvidence(scheduledCheck: scheduled)
                RemoteFindMyController.shared.tick()
                CompanionClient.shared.tick()
                guard sessionRequested, !isBusy, !sendInFlight, !stopInFlight, !status.isDropped,
                      Date().timeIntervalSince(lastAttemptAt) >= connectionCheckInterval,
                      simulated != nil, shouldRefreshHeldLocation else { continue }
                let ticket = epoch
                // Keep this loop available to expire evidence while the FFI waits.
                Task {
                    // Read at dispatch time: a seek may have succeeded since
                    // the monitor woke. Never refresh an obsolete coordinate.
                    guard ticket == self.epoch, self.sessionRequested, !self.isBusy, !self.sendInFlight, !self.stopInFlight,
                          !self.status.isDropped, self.shouldRefreshHeldLocation,
                          Date().timeIntervalSince(self.lastAttemptAt) >= self.connectionCheckInterval,
                          let current = self.simulated else { return }
                    _ = await self.apply(current, pairing: pairing, markRecent: false, ticket: ticket, refreshHeldPoint: true)
                }
            }
        }
    }

    private var shouldRefreshHeldLocation: Bool {
        !cellularPinAccepted && !routeSwitchPending && monitorSchedule.pausedRefreshID == nil &&
            RouteRefreshPolicy.shouldSend(workerActive: routeTask != nil, paused: routePaused,
                                      waitingAtStop: stopProgress.currentID != nil, hasPendingSeek: pendingSeek != nil,
                                      phase: effectivePhase)
    }

    private var monitorDelay: TimeInterval {
        let refreshing = sessionRequested && !isBusy && !sendInFlight && !stopInFlight &&
            !status.isDropped && simulated != nil && shouldRefreshHeldLocation
        return SessionTiming.monitorDelay(now: Date(),
            fast: sendInFlight || stopInFlight || (routeActive && !routePaused),
            refreshAt: refreshing ? lastAttemptAt.addingTimeInterval(connectionCheckInterval) : nil,
            evidenceAt: status == .active ? lastConfirmedAt?.addingTimeInterval(connectionEvidenceLifetime) : nil,
            operationAt: (operationStartedAt ?? pausedRefresh?.started)?.addingTimeInterval(SessionTiming.operationDeadline),
            helperAt: [RemoteFindMyController.shared.nextWakeDate, CompanionClient.shared.nextWakeDate].compactMap { $0 }.min(), interval: connectionCheckInterval)
    }

    private func checkEvidence(rejectedHeartbeat: Bool = false, scheduledCheck: TimeInterval? = nil) {
        guard !terminating, hasSession else { return }
        reliability.observe(configuration: reliabilityConfiguration)
        updatePowerState()
        let refresh = pausedRefresh
        let timedOut = (operationStartedAt ?? refresh?.started).map { Date().timeIntervalSince($0) >= SessionTiming.operationDeadline } == true
        let stale = status == .active && !SessionTiming.isFresh(lastConfirmedAt, lifetime: connectionEvidenceLifetime)
        // Several refreshes may run before the UI handles their notifications.
        if let refresh, refresh.attempts > reportedRefreshAttempts {
            diagnosticWriteCount += refresh.attempts - reportedRefreshAttempts
            reportedRefreshAttempts = refresh.attempts
        }
        if let refresh, refresh.confirmed > (locationEvidence.confirmedAt ?? .distantPast),
           !stale, !timedOut, !refresh.failed, let point = simulated {
            lastAttemptAt = refresh.next.addingTimeInterval(-refresh.interval)
            lastConfirmedAt = refresh.confirmed
            verification.closeLastInterval(at: lastAttemptAt)
            verification.confirmed(point, at: refresh.confirmed)
            if reliability.running { reliability.confirmed(configuration: reliabilityConfiguration) }
            publishActivity(force: false)
        }
        if openingDeadline == nil, (timedOut || stale || refresh?.failed == true || rejectedHeartbeat), sessionRequested, !status.isDropped {
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            let checkedWrite = activeWriteID
            defer {
                if ValidationFixture.heartbeatCase != nil {
                    ValidationHeldHeartbeat.monitorFinished(id: checkedWrite, stale: stale, dropped: status.isDropped)
                }
            }
            #endif
            if SessionLifetime.shared.heartbeatOrRevoke(writeToken, id: activeWriteID, previous: lastConfirmedAt,
                                                        lifetime: connectionEvidenceLifetime) != nil { return }
            // A drop can also occur without an outstanding send. Close the old
            // interval at expiry, even if the monitor woke up much later.
            let now = Date()
            let expiry = lastConfirmedAt?.addingTimeInterval(connectionEvidenceLifetime) ?? now
            verification.closeLastInterval(at: min(now, expiry))
            SessionDiagnostics.shared.recordInterruption(in: self, refreshFailed: refresh?.failed == true,
                timedOut: timedOut, pending: !rejectedHeartbeat && (operationStartedAt != nil || refresh?.started != nil),
                scheduledCheck: scheduledCheck)
            #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
            // Elapsed seconds only. Distinguish an overdue monitor from a pending write
            // without recording a place, route, query or device identifier.
            let attempts = refresh?.attempts ?? -1
            let held = routePaused
            let active = appActive
            let failed = refresh?.failed ?? false
            let age = (refresh?.confirmed ?? lastConfirmedAt).map { now.timeIntervalSince($0) } ?? -1
            let pending = (operationStartedAt ?? refresh?.started).map { now.timeIntervalSince($0) } ?? -1
            let late = nextEvidenceCheck.map { max(0, ProcessInfo.processInfo.systemUptime - $0) } ?? -1
            Logger(subsystem: "ElsepinValidation", category: "Session").error(
                "EVIDENCE_DROP confirmation_s=\(age, privacy: .public) pending_s=\(pending, privacy: .public) late_s=\(late, privacy: .public) paused=\(held, privacy: .public) foreground=\(active, privacy: .public) refreshes=\(attempts, privacy: .public) failed=\(failed, privacy: .public)")
            #endif
            epoch += 1
            activeWriteID = nil
            sendInFlight = false
            isBusy = false
            operationStartedAt = nil
            cancelRoute(clearJourney: routeStopping)
            stopJoystick()
            monitorTask?.cancel()
            monitorTask = nil
            sessionLocationKeepAlive = false
            updateLocationTracking()
            endBackground()
            status = .dropped("No recent iPhone acknowledgement.")
            if !warnedUnverified {
                warnedUnverified = true
                warn(title: "Elsepin connection lost", message: "Open Elsepin to retry the connection or stop.")
            }
            publishActivity(force: true)
        }
    }

    func becameActive(pairing: PairingStore) {
        refreshSessionSafety(pairing: pairing)
        appActive = true
        if clearAcceptedAt != nil { locationKeeper.checkAfterClear() }
        routeControls.signal()
        reliability.setAppActive(true, configuration: reliabilityConfiguration)
        checkEvidence()
        RemoteFindMyController.shared.refreshLifecycle()
        CompanionClient.shared.attach(self)
        CompanionClient.shared.tick()
        if sessionRequested {
            lastAttemptAt = .distantPast
            if !status.isDropped {
                monitorTask?.cancel(); monitorTask = nil
                startMonitor(pairing: pairing)
                startIdleRefresh()
            }
        }
        updateLocationTracking()
        publishActivity(force: true)
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let permitted = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if permitted && !notificationPermission, let safety { SessionNotifications.shared.scheduleSafety(safety) }
            notificationPermission = permitted
        }
    }

    func becameInactive() {
        stopRecoveryMonitor()
        stopInterval?.foreground = false
        appActive = false
        switchAuthorization.interrupt()
        if !routeSwitchPending, pendingSwitch != nil {
            pendingSwitch = nil
            routeSwitchIssue = RouteSwitchReview.Issue.interrupted.rawValue
        }
        interruptTravelDeparture()
        // A manual tap waiting for a refresh cannot start travel after leaving the app.
        if nextRoutePlan?.automatically == false { cancelNextDeparture() }
        closeIdleRefresh()
        closePausedRefresh()
        routeControls.signal()
        reliability.setAppActive(false, configuration: reliabilityConfiguration)
        updateLocationTracking()
    }

    func enteredBackground() {
        becameInactive()
        saveTripCheckpoint(force: true)
        reliability.observe(forceSave: true, configuration: reliabilityConfiguration)
    }

    func prepareForTermination() {
        guard !terminating else { return }
        LocationEngine.prepareForTermination()
        if routeActive, !routePaused, !stopInFlight, !sendInFlight, !isBusy, !routeStopping,
           sessionRequested, let simulated {
            recovery.resumePolicy.recordSettledExit(RoutePoint(simulated))
        }
        saveTripCheckpoint(force: true)
        terminating = true
        epoch += 1 // Ignore late set/clear results from this process.
        sessionRequested = false
        stopRecoveryMonitor()
        cancelRoute(clearJourney: false)
        stopJoystick()
        monitorTask?.cancel(); monitorTask = nil
        verification.reset()
        RemoteFindMyController.shared.stop()
        CompanionClient.shared.cancel()
        // Keep the durable schedule and pending notifications for relaunch.
        safetyWake?.cancel()
        sessionLocationKeepAlive = false
        appActive = false
        updateLocationTracking()
        activity.sync(id: sessionID, snapshot: nil)
        endBackground()
        DeveloperLogStore.shared.record("session_termination_requested", ["intent": "preserve_location"])
        DeveloperLogStore.shared.maintenance(flush: true)
    }

    func updatePowerState() {
        let value = ProcessInfo.processInfo.isLowPowerModeEnabled
        let changed = lowPower != value
        if changed { lowPower = value }
        if changed { reliability.observe(configuration: reliabilityConfiguration) }
        if changed { publishActivity(force: true) }
    }

    private var connectionCheckInterval: TimeInterval { TimeInterval(preferences.connectionCheckSeconds) }
    private var connectionEvidenceLifetime: TimeInterval { SessionTiming.evidenceLifetime(checkSeconds: preferences.connectionCheckSeconds) }

    func connectionCheckIntervalChanged() {
        closePausedRefresh()
        closeIdleRefresh()
        routeControls.signal()
        // Wake promptly when a shorter interval is selected, without overlapping writes.
        monitorTask?.cancel(); monitorTask = nil
        if let pairing = activePairingStore, sessionRequested, !status.isDropped { startMonitor(pairing: pairing) }
        checkEvidence()
        publishActivity(force: true)
    }

    func appearanceChanged() { publishActivity(force: true, checkpoint: false) }

    func preferencesChanged() {
        publishActivity(force: true)
        if let pairing = activePairingStore, hasSession { refreshSessionSafety(pairing: pairing) }
    }

    func enableNotifications() {
        Task {
            let granted = await SessionNotifications.shared.requestPermission()
            if granted && !notificationPermission, let safety { SessionNotifications.shared.scheduleSafety(safety) }
            notificationPermission = granted
        }
    }

    /// Changing the running timer never arms the following session.
    var selectedTimeLimit: Int { safety?.limit ?? preferences.nextAutoStopMinutes }

    func chooseTimeLimit(_ minutes: Int, pairing: PairingStore) {
        guard !isBusy, !stopInFlight, !clearUnconfirmed, !clearVerificationPending else { return }
        if hasSession {
            refreshSessionSafety(pairing: pairing, limit: minutes)
        } else {
            preferences.nextAutoStopMinutes = SessionSafety.limitMinutes(minutes)
        }
    }

    /// One task waits for the next boundary, including while paused or held.
    /// iOS may suspend or terminate us. Check the persisted wall clock before
    /// recovery and stop via the normal serial clear path when execution resumes.
    func refreshSessionSafety(pairing: PairingStore, limit: Int? = nil) {
        guard !terminating, hasSession, !stopInFlight else { return }
        let now = Date()
        let previous = safety
        let duration = limit ?? selectedTimeLimit
        var updated = previous ?? SessionSafety(start: startedAt ?? lastConfirmedAt ?? now,
            reminderMinutes: preferences.reminderMinutes, autoStopMinutes: duration)
        if updated.shouldStop(at: now, reminderMinutes: preferences.reminderMinutes,
                              autoStopMinutes: duration) {
            automaticStop = true
            autoStopTriggered = true
            automaticRecoveryPending = false
            stopRecoveryMonitor()
            stop(pairing: pairing)
            return
        }
        if startedAt == nil { startedAt = updated.start }
        if previous != updated {
            safety = updated
            updated.persist(in: AppDataWorkspace.defaults)
        }
        if autoStopDeadline != updated.deadline { autoStopDeadline = updated.deadline }
        if checkInDue != updated.due { checkInDue = updated.due }
        let upcoming = updated.next < (updated.deadline ?? .distantFuture) ? updated.next : nil
        if nextCheckIn != upcoming { nextCheckIn = upcoming }
        SessionLifetime.shared.updateAutoStop(updated.deadline, for: writeToken)
        if notificationPermission && (previous?.interval != updated.interval || previous?.limit != updated.limit) {
            SessionNotifications.shared.scheduleSafety(updated)
        }
        safetyWake?.cancel()
        let generation = UUID()
        safetyGeneration = generation
        let delay = max(0, min(updated.wake.timeIntervalSince(now), updated.spacing))
        safetyWake = Task { [weak self, weak pairing] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, let pairing, !Task.isCancelled, self.safetyGeneration == generation else { return }
            self.refreshSessionSafety(pairing: pairing)
        }
    }

    func acknowledgeCheckIn() {
        guard var current = safety, current.due else { return }
        current.acknowledge()
        current.persist(in: AppDataWorkspace.defaults)
        safety = current
        checkInDue = false
    }

    private func cancelSafety() {
        safetyWake?.cancel()
        safetyWake = nil
        safetyGeneration = UUID()
        safety = nil
        autoStopDeadline = nil
        nextCheckIn = nil
        checkInDue = false
        AppDataWorkspace.defaults.removeObject(forKey: SessionSafety.storageKey)
        SessionNotifications.shared.cancelReminder()
    }

    private func reportUnconfirmedAutoStop() {
        automaticStop = false
        endBackground()
        let message = "Updates stopped. Location clear is unconfirmed. Reconnect and try clearing again."
        stopResult = message
        SessionNotifications.shared.warn(title: "Session limit reached", message: message)
    }

    func remoteCheckDidChange() { publishActivity(force: true, checkpoint: false) }

    var reliabilityConfiguration: ReliabilityConfiguration {
        // Clearing a route as part of Stop is not a new test condition.
        if stopInFlight, let configuration = reliability.run?.configuration { return configuration }
        return ReliabilityConfiguration(appVersion: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))",
            activity: joystickActive ? .joystick : journey != nil ? .route : .heldLocation,
            findMyEnabled: RemoteFindMyController.shared.enabled || CompanionClient.shared.enabled,
            liveActivityEnabled: preferences.liveActivities, connectionCheckSeconds: preferences.connectionCheckSeconds)
    }

    private func publishActivity(force: Bool = false, checkpoint: Bool = true) {
        guard !terminating else { return }
        if checkpoint { saveTripCheckpoint(force: force) }
        guard force || Date().timeIntervalSince(lastActivityPublish) >= min(4, connectionCheckInterval) else { return }
        lastActivityPublish = Date()
        guard preferences.liveActivities, hasSession, !showsClosedSessionNotice else {
            activity.sync(id: sessionID, snapshot: nil)
            return
        }
        let phase = effectivePhase
        let expiry: Date?
        switch phase {
        case .active: expiry = lastConfirmedAt?.addingTimeInterval(connectionEvidenceLifetime)
        case .connecting, .reconnecting, .stopping:
            expiry = (operationStartedAt ?? Date()).addingTimeInterval(SessionTiming.operationDeadline)
        default: expiry = nil
        }
        let place = preferences.hideLocation && preferences.hideIslandLocation
            ? nil : SessionSnapshot.activityName(activityPlaceLabel)
        let trip = journey.map { value in
            JourneyActivity(state: value.state, progress: value.fraction, remainingMetres: value.remainingMetres,
                            estimatedArrival: journeyRemainingSeconds.map { Date().addingTimeInterval($0) })
        }
        activity.sync(id: sessionID, snapshot: SessionSnapshot(phase: phase, startedAt: startedAt ?? Date(),
                      lastConfirmedAt: lastConfirmedAt, expiresAt: expiry, place: preferences.hideLocation ? nil : place,
                      lowPower: lowPower, journey: trip, islandPlace: preferences.hideIslandLocation ? nil : place,
                      lockScreenShowsProgress: preferences.lockScreenProgress, islandShowsProgress: preferences.islandProgress,
                      islandShowsTimer: preferences.islandTimer,
                      remoteFindMy: preferences.showFindMyStatus ? (RemoteFindMyController.shared.activityStatus ?? CompanionClient.shared.activityStatus) : nil, connectionCheckSeconds: preferences.connectionCheckSeconds,
                      visualStyle: preferences.visualStyle.rawValue, iconDesign: preferences.iconSelection.design.rawValue,
                      remoteLife360: preferences.showLife360Status ? (RemoteFindMyController.shared.life360ActivityStatus ?? CompanionClient.shared.life360ActivityStatus) : nil))
    }

    private func warn(title: String, message: String) {
        DeveloperLogStore.shared.record("warning_raised", ["title": title, "message": message,
            "notification_enabled": String(preferences.connectionAlerts)])
        guard preferences.connectionAlerts else { return }
        SessionNotifications.shared.warn(title: title, message: message)
    }

    private func beginBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.endBackground()
                DeveloperLogStore.shared.record("background_time_expired")
                // Expiry of a background task isn't evidence of disconnection.
                self.checkEvidence()
            }
        }
    }

    private func endBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    @discardableResult
    func savePin(name: String, coordinate: CLLocationCoordinate2D, favorite: Bool? = nil,
                 icon: SavedPlaceSymbol? = nil, tint: SavedPlaceTint? = nil, replaceName: Bool = false,
                 address: String? = nil, emoji: String? = nil, replacingID: String? = nil) -> Bool {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return false }
        // An unchanged legacy name stays valid in full. A new or replaced name
        // must satisfy the one user-facing cap; never save a clipped grapheme.
        let currentName = savedPins.first {
            $0.id == replacingID || ($0.latitude == coordinate.latitude && $0.longitude == coordinate.longitude)
        }?.name
        let trimmed = NameLimit.normalized(name)
        guard trimmed.isEmpty || NameLimit.pin.acceptsSave(name, replacing: currentName) else {
            lastError = NameLimit.pin.tooLongMessage
            return false
        }
        var place = SavedPlace(
            name: trimmed.isEmpty ? "Unnamed pin" : trimmed,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        // Don't let a generic star overwrite a named favorite for the same spot.
        if let issue = SavedPinReplacement.validate(sourceID: replacingID, destinationID: place.id,
                                                   savedIDs: Set(savedPins.map(\.id))) {
            lastError = issue == .missingSource ? "This pin was removed. Reopen its editor."
                : "A saved pin already exists here. Choose a different spot; neither pin was changed."
            return false
        }
        let existing = savedPins.first(where: { $0.id == (replacingID ?? place.id) })
        let moved = existing.map { $0.id != place.id } ?? false
        if !replaceName, let existing,
           Self.isGenericFavoriteName(place.name),
           !Self.isGenericFavoriteName(existing.name) {
            place.name = existing.name
        }
        place.favorite = favorite ?? existing?.isFavorite ?? false
        place.folder = existing?.folder
        place.icon = icon?.rawValue ?? existing?.icon
        place.color = tint?.rawValue ?? existing?.color
        // An editor can save before lookup finishes. A moved pin must never
        // inherit address metadata from the old coordinate or another preview.
        if moved { place.address = address }
        else {
            place.address = address ?? existing?.address ?? resolvedAddress(at: coordinate)
        }
        if let emoji {
            guard emoji.isEmpty || PinAppearance.isSingleEmoji(emoji) else { return false }
            place.emoji = emoji.isEmpty ? nil : emoji
        } else { place.emoji = existing?.emoji }
        if savedPins.count >= 1000, existing == nil {
            lastError = "You have 1,000 saved places. Remove one before saving another."
            return false
        }
        // Publish the complete edit once. Maps must not observe a temporary
        // removal/reinsertion or the name and appearance arriving separately.
        var updated = savedPins.filter { $0.id != place.id && $0.id != replacingID }
        updated.insert(place, at: 0)
        guard replaceSavedPins(updated) else { return false }
        if moved, let existing {
            HomeWidgetPublisher.relocatePlaceID(from: existing.id, to: place.id)
            FavoriteOrder.relocate(from: existing.favoriteOrderID, to: place.favoriteOrderID, in: AppDataWorkspace.defaults)
        }
        if replaceName {
            let point = RoutePoint(coordinate)
            if previewSpotName?.point == point { previewSpotName = SessionSpotName(place.name, at: point) }
            if sessionSpotName?.point == point { sessionSpotName = SessionSpotName(place.name, at: point) }
            rememberPlaceName(place.name, at: coordinate)
        }
        if replaceName || icon != nil || tint != nil { publishActivity(force: true) }
        return true
    }

    func togglePinFavorite(_ place: SavedPlace) {
        guard let index = savedPins.firstIndex(where: { $0.id == place.id }) else { return }
        var updated = savedPins
        updated[index].favorite = !updated[index].isFavorite
        replaceSavedPins(updated)
    }

    func savedPin(at coordinate: CLLocationCoordinate2D) -> SavedPlace? {
        savedPins.first { $0.latitude == coordinate.latitude && $0.longitude == coordinate.longitude }
    }

    func removeFavorite(_ place: SavedPlace) {
        guard let current = savedPins.first(where: { $0.id == place.id }) else { return }
        guard let id = RecentlyDeletedStore.shared.keep(.place(current.backupPlace)) else {
            lastError = RecentlyDeletedStore.shared.error; return
        }
        guard replaceSavedPins(savedPins.filter { $0.id != place.id }) else {
            RecentlyDeletedStore.shared.remove(id)
            return
        }
        if pinIsPreview, let currentPin = pin, "\(currentPin.latitude),\(currentPin.longitude)" == place.id {
            pin = nil; pinIsPreview = false; previewSpotName = nil
        }
    }

    @discardableResult
    private func replaceSavedPins(_ values: [SavedPlace]) -> Bool {
        guard let original = storedPins, original.matches(AppDataWorkspace.shared.context) else {
            lastError = BackupError.unreadablePins.localizedDescription
            return false
        }
        if values == original.values { return true }
        guard StoredPins.isValid(values), let update = try? original.replacing(with: values),
              update.save(replacing: original, in: AppDataWorkspace.shared.context) else {
            lastError = "Couldn’t save the pins. Your original data was kept."
            return false
        }
        storedPins = update
        return true
    }

    func restoreFavorites(_ places: [BackupPlace]) -> Bool {
        replaceSavedPins(places.reversed().map { $0.savedPlace } + savedPins)
    }
    func deleteNamedArea(_ area: NamedArea) {
        guard let current = namedAreas.first(where: { $0.id == area.id }) else { return }
        guard let id = RecentlyDeletedStore.shared.keep(.area(current)) else { lastError = RecentlyDeletedStore.shared.error; return }
        if !replaceNamedAreas(namedAreas.filter { $0.id != area.id }) { _ = RecentlyDeletedStore.shared.remove(id) }
    }
    func rememberPlannedRoute(_ trip: SavedTrip, track: RouteTrack? = nil) { rememberRecentRoute(trip, track: track) }
    private func rememberRecentRoute(_ trip: SavedTrip, track: RouteTrack? = nil) {
        guard canRecordTrips, !recentRouteReadFailed, trip.validatedTrack(reusing: track) != nil else { return }
        if let first = recentRoutes.first, first.trip == trip, Date().timeIntervalSince(first.visitedAt) < 10 { return }
        let previous = recentRoutes
        recentRoutes = RecentRoute.insertingValidated(RecentRoute(trip: trip, visitedAt: Date()), into: previous,
            retention: preferences.recentHistoryRetention, enabled: preferences.saveRecentLocations)
        saveRecentRoutes(replacing: previous)
    }
    private func saveRecentRoutes(replacing previous: [RecentRoute]) {
        let generation = AppDataWorkspace.shared.context.generation
        let rows = recentRoutes
        recentRouteStore.save(rows, replacing: previous) { [weak self] in
            guard let self, AppDataWorkspace.shared.context.generation == generation, self.recentRoutes == rows else { return }
            self.recentRouteReadFailed = true
        }
    }
    var canRecordTrips: Bool { preferences.saveRecentLocations && !recentRouteStore.hasPendingClear }

    // Use the active preference after registration. Raw missing defaults would look disabled.
    // Clear once before any reads if a previous opt-out failed, even after settings reset.
    private func prepareTripHistory() throws -> Bool {
        if canRecordTrips {
            if recentHistoryClearFailure != nil { recentHistoryClearFailure = nil }
            return true
        }
        tripRun.stopRecording()
        if !recentRoutes.isEmpty { recentRoutes = [] }
        if !completedTrips.isEmpty { completedTrips = [] }
        do {
            try recentRouteStore.clearForOptOut(in: AppDataWorkspace.shared.context)
            if recentRouteReadFailed { recentRouteReadFailed = false }
            if completedHistoryReadFailed { completedHistoryReadFailed = false }
            if recentHistoryClearFailure != nil { recentHistoryClearFailure = nil }
        } catch {
            if recentHistoryClearFailure == nil {
                recentHistoryClearFailure = "Couldn’t clear all recent history. Try clearing it again."
            }
            throw error
        }
        return false
    }
    func refreshRecentHistory() {
        if (try? prepareTripHistory()) == true {
            refreshCompletedTrips()
            let kept = RecentRoute.pruningValidated(recentRoutes, retention: preferences.recentHistoryRetention, enabled: true)
            if kept.count != recentRoutes.count {
                let previous = recentRoutes
                recentRoutes = kept
                saveRecentRoutes(replacing: previous)
            }
        }
        let loaded = SavedPlace.loadRecents(retention: preferences.recentHistoryRetention, saveEnabled: preferences.saveRecentLocations)
        if loaded != recents { recents = loaded }
        refreshSavedPlaceRecoveryCounts()
    }
    private func reloadRecentRouteHistory() {
        failedRecentRoute = nil
        recentRouteReadFailed = false
        completedHistoryReadFailed = false
        guard (try? prepareTripHistory()) == true else { return }
        reloadCompletedTrips()
        let loaded = recentRouteStore.load { self.recentRouteReadFailed = true }
        recentRoutes = RecentRoute.kept(loaded, retention: preferences.recentHistoryRetention, enabled: preferences.saveRecentLocations)
        if recentRoutes != loaded { saveRecentRoutes(replacing: loaded) }
    }
    func clearRecentHistory() throws {
        let recording = canRecordTrips
        if recording {
            try clearCompletedTrips()
            try recentRouteStore.clear()
            recentRoutes = []
            recentRouteReadFailed = false
        }
        recents = []
        AppDataWorkspace.defaults.removeObject(forKey: recentsKey)
        SavedPlace.discardRecovery(key: recentsKey)
        recentPinRecoveryCount = 0
        if !recording { _ = try prepareTripHistory() }
    }
    /// Called only by the confirmed reset coordinator after it verifies no session remains.
    func resetPlacesAndAreas() throws {
        precondition(!hasSession && !isBusy)
        try clearRecentHistory()
        recents = []; chosenNames = []
        for key in [favoritesKey, recentsKey, "locus.favorites.recovery", "locus.recents.recovery", "locus.favorites.recovery.history", "locus.recents.recovery.history", StoredAreas.storageKey] {
            AppDataWorkspace.defaults.removeObject(forKey: key)
        }
        storedPins = try StoredPins.read(in: AppDataWorkspace.shared.context)
        storedAreas = try StoredAreas.read(in: AppDataWorkspace.shared.context)
        savedPinRecoveryCount = 0; recentPinRecoveryCount = 0
        pinSelectionID = UUID(); pin = nil; pinIsPreview = false; resolvedPinAddress = nil
        previewSpotName = nil; sessionSpotName = nil; activeSavedTripID = nil
        epoch += 1
        cancelRoute(clearJourney: false)
        preparedRouteConfirmation = nil; routeSmoothMovement = nil
        activeRoute = nil; journey = nil; stopProgress = RouteStopProgress()
        routeSectionSettingsEnabled = false; sectionSpeedOverrides = [:]; appliedSectionID = nil
        stopJoystick()
        simulated = nil; lastConfirmedAt = nil; startedAt = nil; status = .idle
        verification.reset(); deviceLocationFix = nil; lastError = nil
    }
    /// Only the Dev Mode coordinator calls this, after movement is stopped and
    /// queued persistence has finished. Do not erase the original library here.
    func finishWorkspaceWrites() async {
        await recentRouteDeletion?.value
        await recentRouteStore.finishPendingWrites()
        await recovery.finishPendingWrites()
    }
    func reloadDataWorkspace() {
        forgetTeleports()
        tripRun = TripRun()
        precondition(!hasSession && !isBusy && journey == nil)
        autoStopTriggered = false
        cancelSafety()
        automaticRecoveryPending = false
        stopRecoveryMonitor()
        cancelRoute(clearJourney: false)
        preparedRouteConfirmation = nil; routeSmoothMovement = nil
        activeRoute = nil; activeSavedTripID = nil; journey = nil
        chosenNames = []; previewSpotName = nil; sessionSpotName = nil
        pin = nil; pinIsPreview = false; pinSelectionID = UUID(); resolvedPinAddress = nil
        simulated = nil; lastConfirmedAt = nil; startedAt = nil
        stopProgress = RouteStopProgress(); lastError = nil
        routeSectionSettingsEnabled = false; sectionSpeedOverrides = [:]; appliedSectionID = nil
        arrivalChoice = .stay
        storedPins = StoredPins.loadForSession(in: AppDataWorkspace.shared.context)
        recents = SavedPlace.loadRecents(retention: preferences.recentHistoryRetention, saveEnabled: preferences.saveRecentLocations)
        refreshSavedPlaceRecoveryCounts()
        reloadRecentRouteHistory()
        let defaults = AppDataWorkspace.defaults
        storedAreas = try? StoredAreas.read(in: AppDataWorkspace.shared.context)
        usualSpeeds = defaults.dictionary(forKey: UsualSpeedRules.preferenceKey) as? [String: Double] ?? [:]
        modeSpeeds = defaults.dictionary(forKey: "locus.modeSpeeds") as? [String: Double] ?? [:]
        eBikeSpeedMPH = EBikeSpeed.clamped((defaults.object(forKey: EBikeSpeed.preferenceKey) as? Double)
            ?? UsualSpeedRules.value(for: .eBike, stored: usualSpeeds))
        smoothMovement = MovementDefaults.loadSmoothMovement(from: defaults)
        travelMode = .walk; mapStyleIndex = min(2, max(0, defaults.integer(forKey: "locus.mapStyle")))
        recovery.reloadWorkspace()
        recoveryAvailable = recovery.checkpoint != nil
        // Switching datasets never grants permission to resume a checkpoint.
        verification.reset()
    }
    func resetMovementPreferences() {
        precondition(!hasSession && !isBusy)
        usualSpeeds = [:]; modeSpeeds = [:]; eBikeSpeedMPH = EBikeSpeed.defaultMPH
        smoothMovement = false; travelMode = .walk; mapStyleIndex = 0; arrivalChoice = .stay
        recovery.enabled = true
        recoveryAvailable = recovery.checkpoint != nil
    }
    func clearFavorites() {
        guard storedPins?.matches(AppDataWorkspace.shared.context) == true else {
            lastError = BackupError.unreadablePins.localizedDescription
            return
        }
        guard RecentlyDeletedStore.shared.clear(kind: "Saved place") else { lastError = RecentlyDeletedStore.shared.error; return }
        replaceSavedPins([])
    }

    var savedPinRecovery: SavedPlace.Recovery? { SavedPlace.recovery(key: favoritesKey) }
    var recentPinRecovery: SavedPlace.Recovery? { SavedPlace.recentRecovery(retention: preferences.recentHistoryRetention) }
    var savedPinRecoveryExport: Data? { SavedPlace.exportRecovery(key: favoritesKey) }
    var recentPinRecoveryExport: Data? { SavedPlace.exportRecovery(key: recentsKey) }

    @discardableResult
    func restoreSavedPinRecovery(_ copy: SavedPlace.Recovery) -> Bool {
        defer { refreshSavedPlaceRecoveryCounts() }
        guard SavedPlace.restoreRecovery(copy, key: favoritesKey) != nil,
              let restored = try? StoredPins.read(in: AppDataWorkspace.shared.context) else { return false }
        storedPins = restored
        return true
    }

    @discardableResult
    func restoreRecentPinRecovery(_ copy: SavedPlace.Recovery) -> Bool {
        defer { refreshSavedPlaceRecoveryCounts() }
        guard preferences.saveRecentLocations else { return false }
        guard let places = SavedPlace.restoreRecentRecovery(copy, retention: preferences.recentHistoryRetention) else { return false }
        recents = places
        return true
    }

    func discardSavedPinRecovery() {
        SavedPlace.discardRecovery(key: favoritesKey)
        storedPins = StoredPins.loadForSession(in: AppDataWorkspace.shared.context)
        refreshSavedPlaceRecoveryCounts()
    }

    func discardRecentPinRecovery() {
        SavedPlace.discardRecovery(key: recentsKey)
        refreshSavedPlaceRecoveryCounts()
    }

    private func refreshSavedPlaceRecoveryCounts() {
        savedPinRecoveryCount = SavedPlace.recoveryCopyCount(key: favoritesKey)
        recentPinRecoveryCount = SavedPlace.recoveryCopyCount(key: recentsKey)
    }

    func removeRecentRoute(_ route: RecentRoute, workspace: UUID) {
        let context = AppDataWorkspace.shared.context
        guard context.generation == workspace, !DevModeController.shared.switching else { return }
        let previous = recentRouteDeletion
        recentRouteDeletion = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            do {
                try await recentRouteStore.remove(route, in: context,
                    current: { self.canRecordTrips ? self.recentRoutes : nil },
                    publish: { self.recentRoutes = $0 })
            } catch {
                guard context.generation == AppDataWorkspace.shared.context.generation,
                      canRecordTrips, recentRoutes.contains(route) else { return }
                failedRecentRoute = route
            }
        }
    }
    func removeRecent(_ place: SavedPlace) {
        recents.removeAll { $0.id == place.id }
        recents = SavedPlace.saveRecents(recents, retention: preferences.recentHistoryRetention, saveEnabled: preferences.saveRecentLocations)
    }

    private func rememberPlaceName(_ text: String, at coordinate: CLLocationCoordinate2D) {
        guard !Self.isGenericFavoriteName(text), let name = SessionSpotName(text, at: RoutePoint(coordinate)) else { return }
        let otherNames = chosenNames.lazy.filter { $0.point != name.point }.prefix(99)
        chosenNames = [name] + Array(otherNames)
    }

    func placeName(at coordinate: CLLocationCoordinate2D) -> String? {
        let point = RoutePoint(coordinate)
        if let saved = savedPin(at: coordinate), !Self.isGenericFavoriteName(saved.name) { return saved.name }
        let routeLabels: [(point: RoutePoint, name: String)] = activeRoute.map { route in
            let places = [route.origin, route.destination] + route.stops.map {
                RoutePlace(name: $0.name, coordinate: route.track.point(at: $0.metres).coordinate)
            }
            return places.compactMap { place in
                Self.isGenericFavoriteName(place.name) ? nil : (RoutePoint(place.coordinate), place.name)
            }
        } ?? []
        let exactRemembered = chosenNames.first(where: { $0.point == point })?.name ?? address(at: coordinate)
            ?? recents.first(where: { RoutePoint($0.coordinate) == point && !Self.isGenericFavoriteName($0.name) })?.name
        let isSelectedPreview = pinIsPreview && pin.map { RoutePoint($0) == point } == true
        let allowsNearby = !isSelectedPreview && (activeRoute != nil || joystickActive)
        // Moving sessions tolerate minor coordinate changes. A selected or held pin has its own identity.
        if let label = SessionSpotName.preferredPlaceLabel(at: point,
            explicit: [previewSpotName, sessionSpotName].compactMap { $0 }, route: routeLabels,
            exactSaved: nil, exactRemembered: exactRemembered, allowsNearby: allowsNearby) { return label }
        if allowsNearby {
            func nearby(_ candidate: RoutePoint) -> Bool {
                candidate.couldBeWithin(5, of: point) && candidate.distance(to: point) <= 5
            }
            if let place = savedPins.first(where: { nearby(RoutePoint($0.coordinate)) && !Self.isGenericFavoriteName($0.name) }) { return place.name }
            if let spot = chosenNames.first(where: { nearby($0.point) }) { return spot.name }
            if let place = recents.first(where: { nearby(RoutePoint($0.coordinate)) && !Self.isGenericFavoriteName($0.name) }) { return place.name }
        }
        return NamedArea.name(at: point, in: namedAreas)
    }

    /// Ends a place preview without sending a command or clearing a held
    /// location. The Simple map card uses this as its explicit dismiss action.
    func clearPinPreview() {
        guard pinIsPreview, journey == nil else { return }
        pin = nil
        pinIsPreview = false
        previewSpotName = nil
        pinSelectionID = UUID()
        resolvedPinAddress = nil
        pinLookupTask?.cancel()
    }

    func suggestedFavoriteName(for coordinate: CLLocationCoordinate2D, fallback: String? = nil) -> String {
        placeName(at: coordinate) ?? fallback ?? "Dropped pin"
    }

    private static let invalidAreaMessage = "Use a name and at least three different corners. You can save up to 100 areas."

    func restoreNamedAreas(_ restore: PreparedAreaRestore) -> Bool {
        guard storedAreas?.matches(AppDataWorkspace.shared.context) == true,
              restore.commit(replacing: namedAreas) else {
            lastError = BackupError.unreadableAreas.localizedDescription
            return false
        }
        storedAreas = restore.result
        publishActivity(force: true)
        return true
    }

    func restoreDeletedArea(_ area: NamedArea) -> Bool {
        do {
            let restore = try PreparedAreaRestore(local: namedAreas, incoming: [area], workspace: AppDataWorkspace.shared.context)
            return restoreNamedAreas(restore)
        } catch BackupError.overlappingArea(let name) {
            lastError = NamedArea.overlapMessage(name)
        } catch BackupError.unreadableAreas {
            lastError = BackupError.unreadableAreas.localizedDescription
        } catch {
            lastError = Self.invalidAreaMessage
        }
        return false
    }

    @discardableResult
    func replaceNamedAreas(_ areas: [NamedArea]) -> Bool {
        guard let original = storedAreas, original.matches(AppDataWorkspace.shared.context) else {
            lastError = BackupError.unreadableAreas.localizedDescription
            return false
        }
        guard areas.count <= 100, areas.allSatisfy(\.isValid), Set(areas.map(\.id)).count == areas.count else {
            lastError = Self.invalidAreaMessage
            return false
        }
        // The stored-format limit stays at 120. New and explicitly renamed areas
        // use the current cap; an unchanged legacy name passes in full.
        for area in areas {
            let previous = namedAreas.first { $0.id == area.id }?.name
            guard NameLimit.area.acceptsSave(area.name, replacing: previous) else {
                lastError = NameLimit.area.tooLongMessage
                return false
            }
        }
        if let conflict = NamedArea.newConflict(in: areas, replacing: namedAreas) {
            lastError = NamedArea.overlapMessage(conflict.name)
            return false
        }
        guard let updated = try? original.replacing(with: areas),
              updated.save(replacing: original, in: AppDataWorkspace.shared.context) else {
            lastError = "Couldn’t save the areas. Your original data was kept."
            return false
        }
        storedAreas = updated
        publishActivity(force: true)
        return true
    }

    static func isGenericFavoriteName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ["Favorite", "Saved place", "Dropped pin", "Selected place", "Unnamed pin"].contains(trimmed) { return true }
        // Coordinate-looking labels from older teleports.
        let parts = trimmed.split(separator: ",")
        if parts.count == 2,
           Double(parts[0].trimmingCharacters(in: .whitespaces)) != nil,
           Double(parts[1].trimmingCharacters(in: .whitespaces)) != nil {
            return true
        }
        return false
    }

    private func pushRecent(_ coordinate: CLLocationCoordinate2D) {
        pushNamedRecent(
            name: suggestedFavoriteName(for: coordinate),
            coordinate: coordinate
        )
    }

    func pushNamedRecent(name: String, coordinate: CLLocationCoordinate2D) {
        rememberPlaceName(name, at: coordinate)
        guard preferences.saveRecentLocations else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var place = SavedPlace(
            name: trimmed.isEmpty ? "Saved place" : trimmed,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            visitedAt: Date()
        )
        place.address = address(at: coordinate)
        recents.removeAll {
            $0.id == place.id
        }
        recents.insert(place, at: 0)
        if recents.count > 20 { recents = Array(recents.prefix(20)) }
        recents = SavedPlace.saveRecents(recents, retention: preferences.recentHistoryRetention, saveEnabled: preferences.saveRecentLocations)
    }

}
