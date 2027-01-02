import SwiftUI
import MapKit

/// One fit for both paths. Only the approach and the part still to follow
/// are solid. A dashed trace is context for a join, never a third live route.
struct TravelOverviewMap: View {
    let entry: TravelEntry
    let approach: PreparedRoute?
    var candidate: RouteJoinPoint?
    let compact: Bool
    var currentPosition: CLLocationCoordinate2D? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var visibleRegion: MKCoordinateRegion?
    private var target: PlannedRoute { entry.target.route }
    private var timing: Double? {
        guard let approach, approach.nextRoute?.automatically == true else { return nil }
        return approach.remainingTravelSeconds()
    }
    private var join: CLLocationCoordinate2D {
        candidate?.point.coordinate ?? target.track.point(at: 0).coordinate
    }
    private var outline: Color { scheme == .dark ? Color.white.opacity(0.9) : Color.white }
    private var width: CGFloat { compact ? 4 : 5.5 }

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: compact ? [] : [.pan, .zoom]) {
            if !entry.skipped.isEmpty {
                MapPolyline(coordinates: entry.skipped)
                    .stroke(outline, style: StrokeStyle(lineWidth: width + 3, lineCap: .round))
                MapPolyline(coordinates: entry.skipped)
                    .stroke(.gray, style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [7, 8]))
                Annotation("Route start", coordinate: entry.whole.route.origin.coordinate) {
                    Image(systemName: "circle.inset.filled").font(.title3).foregroundStyle(.gray)
                        .background(.white, in: Circle())
                        .overlay(alignment: .bottom) {
                            if !compact {
                                Text("Route start").font(.caption2.bold()).fixedSize()
                                    .padding(.horizontal, 4).background(.regularMaterial, in: Capsule())
                                    .offset(y: 17)
                            }
                        }
                }.annotationTitles(.hidden)
            }
            MapPolyline(coordinates: target.coordinates)
                .stroke(outline, style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: target.coordinates)
                .stroke(inspectionInk, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            if let approach {
                travelLine(approach.route)
            }
            if !compact {
                // Keep the map fitted to the route. A distant live location
                // must never zoom the join picker out to another city.
                if let currentPosition, isVisible(currentPosition) {
                    Annotation("Current position", coordinate: currentPosition) {
                        badge("location.fill", color: .blue, size: 24)
                    }.annotationTitles(.hidden)
                }
                directionMarks
                let marker = target.track.point(at: target.track.length * 0.68).coordinate
                Annotation("Follow", coordinate: marker, anchor: .trailing) {
                    if approach == nil {
                        Text(target.name).font(.caption.bold()).lineLimit(2).frame(maxWidth: 160)
                            .padding(8).modifier(InspectionSurface(radius: 14)).padding(.trailing, 9)
                    } else {
                        segment("2", "Follow", target, color: inspectionInk)
                    }
                }.annotationTitles(.hidden)
                ForEach(entry.whole.route.stops) { stop in
                    let position = entry.whole.route.track.point(at: stop.metres).coordinate
                    Annotation(stop.name, coordinate: position) { stopLabel(stop) }.annotationTitles(.hidden)
                }
            }
            Annotation("Finish", coordinate: target.destination.coordinate) {
                badge("flag.checkered", color: inspectionInk, size: compact ? 19 : 28)
            }.annotationTitles(.hidden)
            Annotation(entry.point == nil ? "Route start" : "Join here", coordinate: join) {
                Circle().fill(inspectionInk).frame(width: 18, height: 18)
                    .overlay { Circle().fill(.white).frame(width: 8, height: 8) }
                    .overlay { Circle().stroke(.white, lineWidth: 2.5) }
                    .overlay(alignment: leftOfMarker(join, threshold: 0.19) ? .trailing : .leading) {
                        if !compact {
                            Text(entry.point == nil ? "Route start" : "Join here")
                                .font(.caption.bold()).foregroundStyle(.white).fixedSize()
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(inspectionInk, in: Capsule())
                                .offset(x: leftOfMarker(join, threshold: 0.19) ? -24 : 24)
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
                    .accessibilityIdentifier("travel.transition")
            }.annotationTitles(.hidden)
        }
        .mapStyle(.standard(elevation: .flat))
        .mapControls { }
        .onMapCameraChange(frequency: .onEnd) { context in
            if !compact { visibleRegion = context.region }
        }
        .id(approach?.id)
    }

    private func isVisible(_ point: CLLocationCoordinate2D) -> Bool {
        guard let visibleRegion else { return false }
        let longitude = (point.longitude - visibleRegion.center.longitude).remainder(dividingBy: 360)
        return abs(longitude) < visibleRegion.span.longitudeDelta * 0.48 &&
            abs(point.latitude - visibleRegion.center.latitude) < visibleRegion.span.latitudeDelta * 0.48
    }

    @MapContentBuilder
    private var directionMarks: some MapContent {
        // Sample only the retained portion. Omit arrows near stops and
        // endpoints, where a direction marker can obscure the actual pin.
        let length = target.track.length
        let clearance = max(12, length * 0.08)
        ForEach([0.25, 0.55, 0.80], id: \.self) { fraction in
            let distance = fraction * length
            if distance > clearance && distance < length - clearance &&
                !target.stops.contains(where: { abs($0.metres - distance) < clearance }) {
                let before = MKMapPoint(target.track.point(at: distance - 3).coordinate)
                let after = MKMapPoint(target.track.point(at: distance + 3).coordinate)
                let bearing = atan2(after.x - before.x, before.y - after.y)
                Annotation("Direction", coordinate: target.track.point(at: distance).coordinate) {
                    ZStack {
                        Image(systemName: "chevron.up").font(.system(size: 14, weight: .black)).foregroundStyle(inspectionInk)
                        Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    }
                    .rotationEffect(.radians(bearing)).allowsHitTesting(false).accessibilityHidden(true)
                }.annotationTitles(.hidden)
            }
        }
    }

    @MapContentBuilder
    private func travelLine(_ route: PlannedRoute) -> some MapContent {
        MapPolyline(coordinates: route.coordinates)
            .stroke(outline, style: StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round))
        MapPolyline(coordinates: route.coordinates)
            .stroke(.blue, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        Annotation("Departure", coordinate: route.origin.coordinate) {
            badge("location.fill", color: .blue, size: compact ? 18 : 24)
        }.annotationTitles(.hidden)
        if !compact {
            // Keep the leg caption above the departure and numbered pauses.
            // Padding is part of the annotation bounds used for the initial fit.
            Annotation("Travel", coordinate: route.track.point(at: route.track.length * 0.36).coordinate,
                       anchor: .bottomTrailing) {
                segment("1", "Travel", route, color: .blue)
                    .padding(.bottom, 38)
                    .accessibilityIdentifier("travel.overview.approach")
            }.annotationTitles(.hidden)
            ForEach(Array(route.stops.enumerated()), id: \.element.id) { index, stop in
                Annotation(stop.name, coordinate: route.track.point(at: stop.metres).coordinate) {
                    Text("\(index + 1)").font(.caption.bold()).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(inspectionInk, in: Circle())
                        .overlay { Circle().stroke(.white, lineWidth: 2) }
                        .accessibilityLabel("Travel stop \(index + 1), " + stop.name)
                        .accessibilityIdentifier("travel.overview.stop.\(index + 1)")
                }.annotationTitles(.hidden)
            }
        }
    }

    private func badge(_ icon: String, color: Color, size: CGFloat) -> some View {
        Image(systemName: icon).font(.system(size: size * 0.51, weight: .bold))
            .foregroundStyle(.white).frame(width: size, height: size)
            .background(color, in: Circle()).overlay { Circle().stroke(.white, lineWidth: 2) }
    }

    private func segment(_ numeral: String, _ text: String, _ route: PlannedRoute, color: Color) -> some View {
        HStack(spacing: 5) {
            Text(numeral).foregroundStyle(color).frame(width: 18, height: 18).background(.white, in: Circle())
            Text(text + " · " + JourneyText.distance(route.track.length)).foregroundStyle(.white)
        }.font(.caption.bold()).fixedSize().padding(.vertical, 5).padding(.leading, 5).padding(.trailing, 10)
            .background(color, in: Capsule()).shadow(color: .black.opacity(0.15), radius: 3, y: 2)
            .padding(.trailing, 8)
    }

    // Anchor markers to their actual coordinates. Only their captions change
    // sides when the user pans or zooms, including near the date line.
    private func leftOfMarker(_ coordinate: CLLocationCoordinate2D, threshold: Double = 0) -> Bool {
        guard let visibleRegion else { return false }
        let delta = (coordinate.longitude - visibleRegion.center.longitude).remainder(dividingBy: 360)
        return delta > visibleRegion.span.longitudeDelta * threshold
    }

    private func stopLabel(_ stop: RouteStop) -> some View {
        let passed = !target.stops.contains { $0.id == stop.id }
        let left = leftOfMarker(entry.whole.route.track.point(at: stop.metres).coordinate)
        let title = stop.name.isEmpty ? "Stop" : "Stop · " + stop.name
        return Image(systemName: passed ? "minus" : stop.waitSeconds > 0 ? "pause.fill" : "circle.fill")
            .font(.caption.bold()).foregroundStyle(.white).frame(width: 21, height: 21)
            .background(passed ? Color.brown : Color(red: 0.02, green: 0.36, blue: 0.29),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(.white, lineWidth: 2) }
            .overlay(alignment: .leading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption.bold()).lineLimit(1)
                    Text(entry.stopText(stop, approach: timing)).font(.caption2)
                }.padding(.horizontal, 9).padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11))
                    .frame(width: 157, alignment: left ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(x: left ? -162 : 26, y: left ? 28 : -15)
            }
            .accessibilityLabel(title + ", " + entry.stopText(stop, approach: timing))
    }
}
