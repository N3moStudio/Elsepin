import Foundation

enum RouteLegPathChoice: Hashable { case keepCurrent, recalculate }

enum RouteLegPathPolicy {
    static func needsChoice(from old: TravelMode, to new: TravelMode, exactPath: Bool,
                            currentNetwork: RouteNetwork? = nil) -> Bool {
        // An earlier Keep path may have left a driving geometry at a cycling pace.
        old.routeNetwork != new.routeNetwork || (currentNetwork ?? old.routeNetwork) != new.routeNetwork
    }
    static func keepsGeometry(from old: TravelMode, to new: TravelMode, exactPath: Bool, choice: RouteLegPathChoice,
                              currentNetwork: RouteNetwork? = nil) -> Bool {
        choice == .keepCurrent || !needsChoice(from: old, to: new, exactPath: exactPath, currentNetwork: currentNetwork)
    }
}

/// Leg boundaries belong to the destination stop. Editing one leg must not
/// reset speeds outside that interval, including older mixed-mode backups.
enum RouteLegEditing {
    /// Choices describe the segment *arriving at* a stop, not the stop itself.
    /// Reverse the segment order, then re-key it to the reversed destinations.
    /// Missing choices remain implicit defaults; waits and place IDs stay put.
    static func reversed(waypoints: [TripWaypoint], choices: [UUID: RouteLegChoice], editedLegs: Set<UUID> = [])
        -> (waypoints: [TripWaypoint], choices: [UUID: RouteLegChoice], editedLegs: Set<UUID>) {
        let reversedWaypoints = Array(waypoints.reversed())
        let originalDestinations = waypoints.map(\.id) + [RouteLegChoice.destinationID]
        let reversedDestinations = reversedWaypoints.map(\.id) + [RouteLegChoice.destinationID]
        var reversedChoices: [UUID: RouteLegChoice] = [:]
        var reversedEdits: Set<UUID> = []
        for (destination, original) in zip(reversedDestinations, originalDestinations.reversed()) {
            if let choice = choices[original] { reversedChoices[destination] = choice }
            if editedLegs.contains(original) { reversedEdits.insert(destination) }
        }
        return (reversedWaypoints, reversedChoices, reversedEdits)
    }

    /// A pause can split a movement section without adding a new section ID.
    /// Before changing the path, capture the movement that reaches each place.
    static func incomingChoices(stops: [RouteStop], length: Double, sections: [RouteTravelSection],
                                explicit: [UUID: RouteLegChoice]) -> [UUID: RouteLegChoice] {
        guard !sections.isEmpty else { return explicit }
        var choices: [UUID: RouteLegChoice] = [:]
        func record(_ id: UUID, at metres: Double) {
            if let choice = explicit[id] { choices[id] = choice }
            else if let section = RouteTravelSection.incoming(in: sections, endingAt: metres) {
                choices[id] = RouteLegChoice(mode: section.mode, speedMPH: section.speedMPH)
            }
        }
        for stop in stops { record(stop.id, at: stop.metres) }
        record(RouteLegChoice.destinationID, at: length)
        return choices
    }

    static func range(to id: UUID, stops: [RouteStop], length: Double) -> ClosedRange<Double>? {
        guard length.isFinite, length > 0,
              stops.allSatisfy({ $0.metres.isFinite && (0...length).contains($0.metres) }),
              Set(stops.map(\.id)).count == stops.count else { return nil }
        var start = 0.0
        for stop in stops.sorted(by: { $0.metres < $1.metres }) {
            if stop.id == id { return start...stop.metres }
            start = stop.metres
        }
        return id == RouteLegChoice.destinationID ? start...length : nil
    }

    static func replacing(_ sections: [RouteTravelSection], in range: ClosedRange<Double>,
                          length: Double, id: UUID, choice: RouteLegChoice,
                          fallback: RouteLegChoice) -> [RouteTravelSection]? {
        replacing(sections, edits: [.init(id: id, range: range, choice: choice)], length: length, fallback: fallback)
    }

    struct MovementEdit {
        let id: UUID
        let range: ClosedRange<Double>
        let choice: RouteLegChoice
    }

    /// One restored path can need several movement edits. Enforce the section
    /// limit on the completed result since a later edit may remove fragments.
    static func replacing(_ sections: [RouteTravelSection], edits: [MovementEdit],
                          length: Double, fallback: RouteLegChoice) -> [RouteTravelSection]? {
        guard fallback.isValid, length.isFinite, length > 0 else { return nil }
        var updated = sections.isEmpty
            ? [RouteTravelSection(id: UUID(), startMetres: 0, endMetres: length,
                                  mode: fallback.mode, speedMPH: fallback.speedMPH)] : sections
        guard RouteTravelSection.valid(updated, length: length) else { return nil }
        for edit in edits {
            guard edit.choice.isValid, edit.range.lowerBound.isFinite, edit.range.upperBound.isFinite,
                  edit.range.lowerBound >= 0, edit.range.upperBound <= length else { return nil }
            if edit.range.upperBound > edit.range.lowerBound {
                updated = replacingInterval(in: updated, edit: edit)
            }
        }
        return RouteTravelSection.valid(updated, length: length) ? updated : nil
    }

    private static func replacingInterval(in original: [RouteTravelSection], edit: MovementEdit) -> [RouteTravelSection] {
        let range = edit.range
        var result: [RouteTravelSection] = []
        for section in original {
            if section.endMetres <= range.lowerBound || section.startMetres >= range.upperBound {
                result.append(section)
                continue
            }
            if section.startMetres < range.lowerBound {
                var before = section
                before.endMetres = range.lowerBound
                result.append(before)
            }
            if section.endMetres > range.upperBound {
                var after = section
                after.startMetres = range.upperBound
                after.id = UUID()
                result.append(after)
            }
        }
        // Preserve the edited leg's identity; split fragments get fresh IDs.
        for index in result.indices where result[index].id == edit.id { result[index].id = UUID() }
        result.append(RouteTravelSection(id: edit.id, startMetres: range.lowerBound, endMetres: range.upperBound,
                                        mode: edit.choice.mode, speedMPH: edit.choice.speedMPH))
        result.sort { $0.startMetres < $1.startMetres }
        return result
    }
}

enum MapPinPlacement {
    enum SavedPinAction: Equatable { case ignore, revealName, prepareLocation }

    /// Reading a saved pin's label is independent of permission to move the
    /// destination. A route/preview must survive inspecting another pin.
    static func savedPinAction(hasJourney: Bool, hasPreparedRoute: Bool, drawing: Bool, adjusting: Bool) -> SavedPinAction {
        if drawing || adjusting { return .ignore }
        return hasJourney || hasPreparedRoute ? .revealName : .prepareLocation
    }

    /// A staged route is dismissed only with its explicit X, never a map tap.
    static func allowed(hasJourney: Bool, hasPreparedRoute: Bool, drawing: Bool, adjusting: Bool) -> Bool {
        !hasJourney && !hasPreparedRoute && !drawing && !adjusting
    }
}
