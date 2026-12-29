import Foundation

enum ArrivalChoice: String, Codable, CaseIterable, Identifiable {
    case stay, returnTrip, repeatTrip
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stay: return "Stay here"
        case .returnTrip: return "Plan a return trip"
        case .repeatTrip: return "Repeat this route"
        }
    }
    var actionTitle: String { self == .returnTrip ? "Preview return trip" : "Preview repeat trip" }
}

/// A checkpoint is evidence of a saved command, never a live connection.
struct TripCheckpoint: Codable, Equatable {
    var version = 1
    var trip: SavedTrip
    var metres: Double
    var stops: RouteStopProgress
    var confirmedAt: Date
    var savedAt: Date
    var arrival: ArrivalChoice
    // Preserve caps for the exact interrupted geometry, even offline. The map
    // file itself never belongs in the checkpoint, library or backup.
    var roadLimits: RoadSpeedProfile?
    // Omitted by earlier checkpoints. A manual drive must retain the map so
    // switching back after recovery needs neither a network nor a new import.
    var manualDriveMPH: Double?
    // Keep the original map requirement for manualDriveMPH. A drive without
    // recorded limits can still have planned legs and custom gap speeds.
    var unmappedDriveMPH: Double?
    // Only this interrupted journey retains the exact simulated waits.
    var traffic: DriveTraffic? = nil

    // Every checkpoint has a trip ID, including routes never saved to Library.
    // Old checkpoints had no link flag. Resolve those once after the first
    // successful load, before treating a missing row as an unsaved route.
    var linkedToLibrary: Bool? = nil
    var libraryID: UUID? { linkedToLibrary == false ? nil : trip.id }

    // A resumed legacy route may checkpoint while the first load is pending.
    // Keep the link unresolved until we actually have a Library snapshot.
    mutating func captureLibraryLink(_ id: UUID?, previous: Self?) {
        if let id, let previous, previous.trip.id == id, previous.linkedToLibrary == nil { return }
        linkedToLibrary = id != nil
    }

    mutating func resolveLegacyLink(in trips: [SavedTrip]) {
        guard linkedToLibrary == nil else { return }
        linkedToLibrary = trips.contains { $0.id == trip.id }
    }

    var activeDriveMPH: Double? {
        get { manualDriveMPH ?? unmappedDriveMPH }
        set {
            let mapped = roadLimits?.zones.isEmpty == false
            manualDriveMPH = mapped ? newValue : nil
            unmappedDriveMPH = mapped ? nil : newValue
        }
    }

    var isValid: Bool {
        guard version == 1, let length = trip.validatedTrack?.length else { return false }
        return validProgress(length: length)
    }

    // Every write still checks the current position, timing, waits and speed limits.
    private func validProgress(length: Double) -> Bool {
        guard metres.isFinite, (0...length).contains(metres),
              confirmedAt.timeIntervalSince1970.isFinite, savedAt.timeIntervalSince1970.isFinite,
              confirmedAt <= savedAt else { return false }
        if let manualDriveMPH {
            guard manualDriveMPH.isFinite, TravelMode.drive.speedRangeMPH.contains(manualDriveMPH),
                  roadLimits?.zones.isEmpty == false else { return false }
        }
        if let unmappedDriveMPH {
            guard manualDriveMPH == nil, unmappedDriveMPH.isFinite,
                  TravelMode.drive.speedRangeMPH.contains(unmappedDriveMPH),
                  RouteTravelSection.hasDrivingLeg(trip.travelSections ?? [], fallback: trip.mode),
                  roadLimits == nil || (roadLimits?.zones.isEmpty == true && roadLimits?.hasCustomSpeeds == true)
            else { return false }
        }
        if let traffic {
            guard DriveTraffic.supports(mode: trip.mode, sections: trip.travelSections ?? []),
                  traffic.valid(length: length, planned: trip.stops) else { return false }
        }
        return stops.isValid(for: traffic?.combined(with: trip.stops) ?? trip.stops, at: metres)
            && ((roadLimits?.zones.isEmpty != false && roadLimits?.hasCustomSpeeds != true)
                || roadLimits?.isValid(length: length) == true)
    }

    /// One route per recovery store. Repeated snapshots share immutable array
    /// storage, so equality avoids rebuilding a long track on the main actor.
    struct ValidationCache {
        private var previous: (trip: SavedTrip, length: Double)?

        func cachedLength(for trip: SavedTrip) -> Double? {
            guard var previous else { return nil }
            // PlannedRoute.savedTrip creates these afresh. Neither participates
            // in route validation. Always persist the incoming ID and date.
            previous.trip.id = trip.id
            previous.trip.savedAt = trip.savedAt
            return previous.trip == trip ? previous.length : nil
        }

        mutating func accepts(_ value: TripCheckpoint) -> Bool {
            guard value.version == 1 else { return false }
            if let length = cachedLength(for: value.trip) {
                return value.validProgress(length: length)
            }
            guard let length = value.trip.validatedTrack?.length, value.validProgress(length: length) else { return false }
            previous = (value.trip, length)
            return true
        }
    }
}

enum PanelShortcut: String, Codable, CaseIterable, Identifiable {
    case saved, joystick, settings, speed, pause
    case batterySaver // Retired controls still decode from old backups.
    static let allCases: [Self] = [.joystick, .speed, .pause]
    var id: String { rawValue }
    var title: String {
        switch self {
        case .saved: return "Saved"
        case .joystick: return "Joystick"
        case .settings: return "Settings"
        case .speed: return "Speed"
        case .pause: return "Pause / Continue"
        case .batterySaver: return "Battery Saver"
        }
    }
    var icon: String {
        switch self {
        case .saved: return "star"
        case .joystick: return "gamecontroller"
        case .settings: return "gearshape"
        case .speed: return "speedometer"
        case .pause: return "pause.fill"
        case .batterySaver: return "battery.25percent"
        }
    }
    static let defaults: [Self] = [.joystick]
    static func normalized(_ values: [Self]) -> [Self] {
        var result: [Self] = []
        for value in values where allCases.contains(value) && !result.contains(value) { result.append(value) }
        return result.isEmpty ? defaults : Array(result.prefix(3))
    }
}
