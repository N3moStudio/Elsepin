import Foundation

/// An immutable suffix prepared for review. Never mutate the whole saved
/// route, its wait progress or its speed profile to build a travel target.
struct RouteJoinSlice {
    let track: RouteTrack
    let source: RoutePathSource
    let stops: [RouteStop]
    let instructions: [RouteInstruction]
    let sections: [RouteTravelSection]
    let spans: [RoutePathSpan]
    let limits: RoadSpeedProfile?
    let traffic: DriveTraffic?

    init?(at point: RouteJoinPoint, routeID: UUID, track original: RouteTrack,
          source originalSource: RoutePathSource, stops planned: [RouteStop],
          instructions steps: [RouteInstruction], sections legs: [RouteTravelSection],
          spans paths: [RoutePathSpan], limits profile: RoadSpeedProfile? = nil,
          traffic simulation: DriveTraffic? = nil, progress: RouteStopProgress? = nil) {
        let start = point.metres, length = original.length
        guard point.matches(routeID: routeID, track: original),
              planned.count <= 20,
              legs.isEmpty || RouteTravelSection.valid(legs, length: length),
              paths.isEmpty || RoutePathSpan.valid(paths, length: length),
              simulation?.valid(length: length, planned: planned) != false,
              profile?.isValid(length: length) != false,
              let waits = RouteJoinStops(stops: simulation?.combined(with: planned) ?? planned,
                                         length: length, from: start, progress: progress) else { return nil }
        let first = original.firstVertex(after: start)
        let vertices = [point.point] + original.points[first...]
        guard let suffix = RouteTrack(vertices), suffix.points.count == vertices.count else { return nil }
        track = suffix

        // The cursor interpolates in Mercator while each track segment is
        // measured geodesically. Rebase the shortened first segment by its
        // fraction, then keep all subsequent segment lengths unchanged.
        let edge = original.cumulative[first]
        let firstLength = suffix.cumulative[1]
        func offset(_ distance: Double) -> Double {
            if distance <= start { return 0 }
            if distance >= length { return suffix.length }
            if distance < edge { return (distance - start) / (edge - start) * firstLength }
            return min(suffix.length, firstLength + (distance - edge))
        }

        sections = legs.compactMap { leg in
            guard leg.endMetres > start else { return nil }
            return RouteTravelSection(id: leg.id, startMetres: offset(leg.startMetres), endMetres: offset(leg.endMetres),
                                      mode: leg.mode, speedMPH: leg.speedMPH)
        }
        spans = paths.compactMap { span in
            guard span.endMetres > start else { return nil }
            return RoutePathSpan(startMetres: offset(span.startMetres), endMetres: offset(span.endMetres), source: span.source)
        }
        guard legs.isEmpty || RouteTravelSection.valid(sections, length: suffix.length),
              paths.isEmpty || RoutePathSpan.valid(spans, length: suffix.length) else { return nil }
        source = spans.isEmpty ? originalSource : RouteDirectionsPolicy.itinerarySource(spans.map(\.source))

        var retained: [RouteInstruction] = []
        var previousEnd = 0.0
        for step in steps {
            guard step.endDistance.isFinite, step.endDistance >= previousEnd, step.endDistance <= length + 1 else { return nil }
            defer { previousEnd = step.endDistance }
            guard step.endDistance > start else { continue }
            // Keep the in-progress instruction but never make a passed or
            // unverified maneuver jumpable by cropping away earlier geometry.
            var anchor: RouteManeuverAnchor?
            if let turn = step.jumpAnchor(on: original, source: originalSource, previousEnd: previousEnd),
               turn.metres >= start {
                anchor = RouteManeuverAnchor(metres: offset(turn.metres), point: turn.point)
            }
            retained.append(RouteInstruction(id: retained.count, text: step.text,
                endDistance: offset(step.endDistance), isTurnByTurn: step.usesStepDistance(routeSource: originalSource),
                maneuver: anchor))
        }
        instructions = retained
        let ids = Set(planned.map(\.id))
        let remaining = waits.retained.map { stop in
            RouteStop(id: stop.id, name: stop.name, metres: offset(stop.metres), waitSeconds: stop.waitSeconds)
        }
        stops = remaining.filter { ids.contains($0.id) }
        traffic = simulation?.suffix(after: start, firstEnd: edge, firstLength: firstLength,
                                     delays: remaining.filter { !ids.contains($0.id) })
        guard traffic?.valid(length: suffix.length, planned: stops) != false else { return nil }

        if let shifted = profile?.suffix(after: start, length: suffix.length, rebase: offset),
           !shifted.zones.isEmpty || shifted.hasCustomSpeeds {
            // In particular, a shortened mapped zone under the minimum
            // checkpoint width must not disappear or be stretched silently.
            guard shifted.isValid(length: suffix.length) else { return nil }
            limits = shifted
        } else {
            limits = nil
        }
    }
}
