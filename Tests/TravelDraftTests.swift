import XCTest
@testable import SessionPresentation

final class TravelDraftTests: XCTestCase {
    private struct Path: TravelPath {
        let track: RouteTrack
        var stops: [RouteStop] = []
        var travelSections: [RouteTravelSection] = []
    }
    private let origin = RoutePoint(latitude: 40, longitude: -73)
    private let destination = RoutePoint(latitude: 40.01, longitude: -73)
    private let drive = RouteLegChoice(mode: .drive, speedMPH: 38)
    private let walk = RouteLegChoice(mode: .walk, speedMPH: 3)
    private let bike = RouteLegChoice(mode: .eBike, speedMPH: 19)
    private let endID = RouteLegChoice.destinationID

    private func editor() throws -> TravelStopEditor<Path> {
        let path = Path(track: try XCTUnwrap(RouteTrack([origin, destination])))
        return TravelStopEditor(try TravelDraft(targetID: UUID(), origin: origin, destination: destination,
                                                path: path, fallback: walk))
    }

    private func route(_ request: TravelDirections) throws -> Path {
        let stops = request.waypoints
        let track = try XCTUnwrap(RouteTrack([request.origin] + stops.map(\.point) + [request.destination]))
        var path = Path(track: track)
        for (index, id) in (stops.map(\.id) + [endID]).enumerated() {
            let choice = try XCTUnwrap(request.choices[id])
            let end = track.cumulative[index + 1]
            if index < stops.count {
                path.stops.append(RouteStop(id: id, name: stops[index].name, metres: end,
                                            waitSeconds: stops[index].waitSeconds))
            }
            path.travelSections.append(.init(id: id, startMetres: track.cumulative[index], endMetres: end,
                                             mode: choice.mode, speedMPH: choice.speedMPH))
        }
        return path
    }

    func testWaitWheelCancelSingleApplyAllAndNewDefault() throws {
        var map = try editor()
        let a = try map.add(at: 200)
        try map.beginWait()
        XCTAssertEqual(map.pendingWait, 60)
        XCTAssertFalse(map.canApplyToAll)
        try map.setWaitComponent(.minutes, value: 0)
        try map.setWaitComponent(.seconds, value: 30)
        XCTAssertThrowsError(try map.applyWait(toAll: true))
        try map.applyWait()
        let b = try map.add(at: 400)
        try map.beginWait()
        try map.setWaitComponent(.minutes, value: 15)
        XCTAssertTrue(map.canApplyToAll)
        XCTAssertThrowsError(try map.reviewStops())
        map.cancelWait()
        XCTAssertEqual(map.draft.path.stops.map(\.waitSeconds), [30, 60])
        try map.beginWait()
        try map.setWaitComponent(.minutes, value: 15)
        try map.applyWait(toAll: true)
        XCTAssertEqual(map.selectedID, b)
        XCTAssertThrowsError(try map.applyWait(toAll: true))
        try map.select(a)
        try map.beginWait()
        XCTAssertEqual(map.pendingWait, 900)
        try map.setWaitComponent(.minutes, value: 0)
        try map.applyWait()
        XCTAssertEqual(map.draft.path.stops.map(\.waitSeconds), [0, 900])
        try map.add(at: 600)
        XCTAssertEqual(map.draft.path.stops.map(\.waitSeconds), [0, 900, 60])
        try map.beginWait()
        try map.setWaitComponent(.hours, value: 24)
        try map.setWaitComponent(.seconds, value: 20)
        try map.applyWait()
        XCTAssertEqual(map.draft.path.stops.last?.waitSeconds, StopDuration.range.upperBound)
        XCTAssertTrue(map.reviewed.path.stops.isEmpty)
    }

    func testMoveAcrossStopsKeepsIncomingSettingsWaitAndSelectionThenReorder() throws {
        var map = try editor()
        let points = map.draft.path.track.points
        let b = try map.add(at: 350, name: "B")
        let a = try map.add(at: 100, name: "A")
        try map.beginWait()
        try map.setWaitComponent(.minutes, value: 15)
        try map.applyWait()
        try map.setLeg(drive, to: a, path: .keepCurrent)
        try map.setLeg(bike, to: b, path: .keepCurrent)
        try map.move(a, to: 650)
        XCTAssertEqual(map.draft.path.stops.map(\.id), [b, a])
        XCTAssertEqual(map.draft.path.stops.map(\.waitSeconds), [60, 900])
        XCTAssertEqual(map.draft.path.travelSections.map(\.mode), [.eBike, .drive, .walk])
        XCTAssertEqual(map.draft.path.travelSections.map(\.speedMPH), [19, 38, 3])
        XCTAssertEqual(map.draft.path.track.points, points)
        XCTAssertEqual(map.selectedID, a)
        XCTAssertThrowsError(try map.proposeOrder([a, a]))
        try map.proposeOrder([a, b])
        let proposal = try XCTUnwrap(map.proposal)
        let request = try map.confirm(proposal.id)
        XCTAssertEqual(request.choices, [a: drive, b: bike, endID: walk])
        XCTAssertEqual(map.draft.path.stops.map(\.id), [b, a])
        try map.finish(request.id, with: route(request))
        XCTAssertEqual(map.draft.path.stops.map(\.id), [a, b])
        XCTAssertEqual(map.draft.path.stops.map(\.waitSeconds), [900, 60])
        XCTAssertEqual(map.draft.path.travelSections.map(\.mode), [.drive, .eBike, .walk])
        XCTAssertEqual(map.selectedID, a)
        XCTAssertEqual(map.draft.destination, destination)
        try map.remove(a)
        XCTAssertEqual(map.draft.path.travelSections.map(\.mode), [.eBike, .walk])
        XCTAssertNil(map.draft.choices[a])
    }

    func testEightIntermediateDirectionsAndTwentyExactPauses() throws {
        var map = try editor()
        for i in 1...7 { try map.add(at: Double(i * 40)) }
        try map.proposeDetour(to: map.draft.path.track.point(at: 320), name: "Eighth")
        let request = try map.confirm(XCTUnwrap(map.proposal).id)
        try map.finish(request.id, with: route(request))
        try map.reviewStops()
        let original = map.draft.path.track.points
        XCTAssertThrowsError(try map.proposeDetour(to: destination, name: "Ninth")) {
            XCTAssertEqual($0 as? TravelEditError, .directionsLimit)
        }
        for i in 9...20 { try map.add(at: Double(i * 40)) }
        let all = map.draft.path.stops
        XCTAssertEqual(all.count, 20)
        XCTAssertThrowsError(try map.add(at: 950)) {
            XCTAssertEqual($0 as? TravelEditError, .exactPathLimit)
        }
        XCTAssertThrowsError(try map.setLeg(bike, to: endID, path: .recalculate))
        XCTAssertThrowsError(try map.proposeRefresh(from: origin))
        XCTAssertEqual(map.draft.choices[endID], walk)
        try map.setLeg(drive, to: endID, path: .keepCurrent)
        XCTAssertEqual(map.draft.path.stops, all)
        XCTAssertEqual(map.draft.path.track.points, original)
        try map.reviewStops()
        map.discardMapEdits()
        XCTAssertEqual(map.draft.path.stops.count, 20)
    }

    func testAtCapacityOneDragCanCrossAllOtherStopsWithoutLosingTheirModes() throws {
        var map = try editor()
        var ids: [UUID] = []
        for i in 1...20 {
            let id = try map.add(at: Double(i * 40))
            try map.setLeg(i.isMultiple(of: 2) ? drive : bike, to: id, path: .keepCurrent)
            ids.append(id)
        }
        let choices = map.draft.choices
        try map.move(ids[0], to: 900)
        XCTAssertEqual(map.draft.path.stops.map(\.id), Array(ids.dropFirst()) + [ids[0]])
        XCTAssertEqual(map.draft.choices, choices)
        let movement = map.draft.path.travelSections
        XCTAssertTrue(RouteTravelSection.valid(movement, length: map.draft.path.track.length))
        XCTAssertEqual(movement.count, 21)
        for stop in map.draft.path.stops {
            let leg = RouteTravelSection.incoming(in: movement, endingAt: stop.metres)
            XCTAssertEqual(leg?.speedMPH, choices[stop.id]?.speedMPH)
            XCTAssertEqual(leg?.mode, choices[stop.id]?.mode)
        }
    }

    func testDetourConfirmationFailureInterruptionAndLateRepliesLeaveDraftUntouched() throws {
        var map = try editor()
        let stop = try map.add(at: 100)
        let previous = map.draft.path.stops
        let point = RoutePoint(latitude: 40.005, longitude: -73.002)
        try map.proposeDetour(to: point, name: "New")
        let cancelled = try XCTUnwrap(map.proposal)
        map.cancel(cancelled.id)
        XCTAssertThrowsError(try map.confirm(cancelled.id))
        try map.proposeDetour(to: point, name: "New", replacing: stop)
        let first = try map.confirm(XCTUnwrap(map.proposal).id)
        XCTAssertThrowsError(try map.confirm(first.id))
        XCTAssertThrowsError(try map.move(stop, to: 200))
        map.cancel(first.id)
        try map.proposeDetour(to: point, name: "New", replacing: stop)
        let second = try map.confirm(XCTUnwrap(map.proposal).id)
        XCTAssertThrowsError(try map.finish(first.id, with: route(first)))
        XCTAssertEqual(map.routing?.id, second.id)
        var incomplete = try route(second)
        incomplete.stops = []
        XCTAssertThrowsError(try map.finish(second.id, with: incomplete))
        XCTAssertNil(map.routing)
        XCTAssertEqual(map.draft.path.stops, previous)
        XCTAssertEqual(map.selectedID, stop)
        try map.reviewStops()
        try map.proposeDetour(to: point, name: "New", replacing: stop)
        let third = try map.confirm(XCTUnwrap(map.proposal).id)
        try map.finish(third.id, with: route(third))
        XCTAssertEqual(map.draft.path.stops.first?.id, stop)
        XCTAssertEqual(map.draft.path.stops.first?.name, "New")
        try map.beginWait()
        try map.setWaitComponent(.hours, value: 1)
        map.discardMapEdits()
        XCTAssertNil(map.pendingWait)
        XCTAssertEqual(map.draft.path.stops, previous)
        XCTAssertEqual(map.draft.path.track.points, [origin, destination])
    }

    func testRefreshNeverChangesDestinationAndLosingTheEditorInvalidatesWork() throws {
        var map = try editor()
        let id = map.draft.targetID
        let moved = RoutePoint(latitude: 40.002, longitude: -73)
        try map.proposeRefresh(from: moved)
        let old = try map.confirm(XCTUnwrap(map.proposal).id)
        map.discardMapEdits()
        XCTAssertThrowsError(try map.finish(old.id, with: route(old)))
        try map.proposeRefresh(from: moved)
        let invalid = try map.confirm(XCTUnwrap(map.proposal).id)
        XCTAssertThrowsError(try map.finish(invalid.id, with: Path(track: XCTUnwrap(RouteTrack([moved, origin]))))) {
            XCTAssertEqual($0 as? TravelEditError, .endpointMismatch)
        }
        XCTAssertEqual(map.draft.origin, origin)
        try map.proposeRefresh(from: moved)
        let valid = try map.confirm(XCTUnwrap(map.proposal).id)
        try map.finish(valid.id, with: route(valid))
        XCTAssertEqual(map.reviewed.origin, origin)
        try map.reviewStops()
        XCTAssertEqual(map.reviewed.targetID, id)
        XCTAssertEqual(map.reviewed.origin, moved)
        XCTAssertEqual(map.reviewed.destination, destination)
    }
}
