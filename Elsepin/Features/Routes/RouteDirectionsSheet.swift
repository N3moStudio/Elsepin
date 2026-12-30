import SwiftUI
import MapKit

struct RouteDirectionsSheet: View {
    let route: PlannedRoute
    let generation: Int
    let didJump: () -> Void
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.interfaceScale) private var scale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState private var focusedStep: Int?
    @State private var reviewingStep: DirectionStepReview?
    @State private var openedAtCurrent = false
    @State private var visibleSteps: [Int] = []

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if let journey = session.journey {
                        if let current = journey.instructionIndex(in: route.instructions) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(route.instructions.indices, id: \.self) { index in
                                    VStack(alignment: .leading, spacing: 0) {
                                        stepRow(index, current: current, journey: journey)
                                        if index != route.instructions.indices.last { Divider() }
                                    }.id(index)
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal)
                            .task {
                                guard !openedAtCurrent else { return }
                                openedAtCurrent = true
                                recordEarlyStepAvailability()
                                proxy.scrollTo(max(0, current - 1), anchor: .top)
                                if voiceOver { focusedStep = current }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(route.destination.name).font(.title3.weight(.semibold))
                                    .accessibilityIdentifier("map.fullRouteInstruction")
                                Text("\(JourneyText.distance(journey.remainingMetres)) remaining")
                                    .monospacedDigit().foregroundStyle(.secondary)
                                    .accessibilityIdentifier("map.fullRouteInstructionDistance")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                        }
                    }
                }
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.15) { visibleSteps = $0 }
                .safeAreaInset(edge: .bottom) {
                    if let current = session.journey?.instructionIndex(in: route.instructions),
                       !visibleSteps.isEmpty, !visibleSteps.contains(current) {
                        Button("Back to current", systemImage: "scope") {
                            proxy.scrollTo(current, anchor: .top)
                            if voiceOver { focusedStep = current }
                        }
                        .buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { ElsepinSettingsCanvas() }
                        .accessibilityIdentifier("directions.backToCurrent")
                    }
                }
            }
            .background { ElsepinSettingsCanvas() }
            .tint(ElsepinTheme.accent)
            .navigationTitle(route.instructions.isEmpty ? "Route details" : "Directions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("map.closeRouteInstruction")
                }
            }
            .navigationDestination(item: $reviewingStep) { review in
                ManeuverJumpReview(route: route, generation: generation, review: review, didJump: didJump)
            }
        }
        .presentationDetents([.height(480), .large])
        .presentationDragIndicator(.visible)
    }

    private func stepRow(_ index: Int, current: Int, journey: JourneyProgress) -> some View {
        let step = route.instructions[index]
        let isCurrent = index == current
        let relative = index - current
        let state = isCurrent ? "Current" : relative == -1 ? "Previous" : relative == 1 ? "Next" : relative < 0 ? "Past" : "Upcoming"
        let delta = (step.maneuver?.metres ?? journey.travelledMetres) - journey.travelledMetres
        let status = isCurrent || abs(delta) < 1 ? state :
            "\(state) · \(JourneyText.distance(abs(delta))) \(delta < 0 ? "behind" : "ahead")"
        let identifier = isCurrent ? "map.fullRouteInstruction" : "directions.step.\(index)"
        let previousEnd = index == 0 ? 0 : route.instructions[index - 1].endDistance
        let availability = step.jumpAvailability(on: route.track, source: route.source, previousEnd: previousEnd)
        return VStack(alignment: .leading, spacing: 6 + scale.extraTextSpacing) {
            switch availability {
            case .available:
                Button {
                    reviewingStep = DirectionStepReview(index: index)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: CompactTurn(step.text).symbol ?? (index == route.instructions.count - 1 ? "flag.checkered" : "arrow.up"))
                            .font(.title3.weight(.medium)).frame(width: 26)
                            .foregroundStyle(isCurrent ? ElsepinTheme.accent : Color.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6 + scale.extraTextSpacing) {
                            statusLabel(status)
                            stepTitle(CompactTurn(step.text).label, current: isCurrent).foregroundStyle(isCurrent ? ElsepinTheme.accent : Color.primary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                            .foregroundStyle(ElsepinTheme.accent)
                            .accessibilityHidden(true)
                    }.frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(ElsepinActionStyle(kind: .row))
                .accessibilityLabel(Text(step.text))
                .accessibilityValue(Text(status))
                .accessibilityHint("Review a jump before this step")
                .accessibilityFocused($focusedStep, equals: index)
                .accessibilityIdentifier(identifier)
            case .unavailable(let reason):
                statusLabel(status)
                stepTitle(step.text, current: isCurrent)
                    .accessibilityValue(Text("\(status). \(reason.title)"))
                    .accessibilityFocused($focusedStep, equals: index)
                    .accessibilityIdentifier(identifier)
                Text(reason.title).font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            if isCurrent {
                let hasDistance = step.usesStepDistance(routeSource: route.source)
                let metres = hasDistance ? max(0, step.endDistance - journey.travelledMetres) : journey.remainingMetres
                Text(hasDistance ? "\(JourneyText.distance(metres)) left in this step" : "\(JourneyText.distance(metres)) remaining")
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("map.fullRouteInstructionDistance")
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusLabel(_ status: String) -> some View {
        Text(status).font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private func recordEarlyStepAvailability() {
        guard DeveloperLogStore.shared.enabled else { return }
        for index in route.instructions.indices.prefix(4) {
            let previousEnd = index == 0 ? 0 : route.instructions[index - 1].endDistance
            let availability = route.instructions[index].jumpAvailability(on: route.track, source: route.source,
                                                                          previousEnd: previousEnd)
            DeveloperLogStore.shared.record("directions_anchor_review", ["route": route.id.uuidString,
                "instruction": String(index), "availability": availability.diagnosticCode])
        }
    }

    private func stepTitle(_ title: String, current: Bool) -> some View {
        Text(title).font(current ? .title3.bold() : .body)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }
}

private struct DirectionStepReview: Hashable {
    let index: Int
}

private struct ManeuverJumpReview: View {
    let route: PlannedRoute
    let generation: Int
    let review: DirectionStepReview
    let didJump: () -> Void
    @EnvironmentObject private var session: SpoofSession
    @State private var approach = TurnApproach.auto
    @EnvironmentObject private var pairing: PairingStore
    @State private var selected: (choice: TurnApproach, metres: Double, direction: RouteSeekDirection)?
    @State private var trace: RouteDiagnosticAttempt?
    @State private var rejected = false
    @State private var previewStart: Double?

    var body: some View {
        let choice = approach
        let target = session.maneuverJumpTarget(routeID: route.id, generation: generation,
                                                stepIndex: review.index, approach: choice)
        let reason = unavailableReason(choice: choice, target: target)
        let step = route.instructions[review.index]
        let isArrival = step.text.lowercased().hasPrefix("arrive")
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let target, let turn = step.maneuver?.metres {
                    TurnStartPreview(track: route.track, start: target, turn: turn, farthest: previewStart ?? target)
                        .frame(height: 166)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(step.text).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if let selected, selected.choice == choice {
                        Text(selected.direction == .backward ? "Earlier on the route" : "Farther along the route")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let target, let turn = step.maneuver?.metres {
                    HStack {
                        Text("Start point").font(.subheadline.bold())
                        Spacer()
                        Text("\(JourneyText.distance(turn - target)) before \(isArrival ? "arrival" : "the turn")")
                            .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                            .accessibilityIdentifier("directions.jumpPosition")
                    }
                }
                Picker("Start point", selection: $approach) {
                    ForEach(TurnApproach.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("directions.approach")
                if let reason {
                    Text(reason)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityIdentifier("directions.jumpUnavailable")
                }
                if target != nil, reason != nil {
                    Button("Refresh jump point", systemImage: "arrow.clockwise") {
                        refresh(choice: choice)
                    }
                    .buttonStyle(ElsepinActionStyle(kind: .secondary, compact: true))
                    .accessibilityIdentifier("directions.refreshJump")
                }
                Button {
                    guard reason == nil, let selected, let trace else { return }
                    guard session.jumpBeforeManeuver(routeID: route.id, generation: generation, stepIndex: review.index,
                        approach: choice, reviewedMetres: selected.metres, direction: selected.direction,
                        pairing: pairing, trace: trace) else { rejected = true; return }
                    didJump()
                } label: {
                    Text(isArrival ? "Jump before arrival" : "Jump before turn")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ElsepinActionStyle())
                .disabled(reason != nil)
                .accessibilityIdentifier("directions.confirmJump")
                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                // Let the pan fixture synchronize with an actual paused refresh.
                // Reading the receipt never renews it or changes either deadline.
                .accessibilityValue(Text(verbatim: ValidationFixture.routeSeekResult == "accept-after-pan"
                    ? String(session.lastConfirmedAt?.timeIntervalSinceReferenceDate ?? 0) : ""))
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background { ElsepinSettingsCanvas() }
        .navigationTitle("Review turn")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: choice, initial: true) { _, latest in refresh(choice: latest) }
        .onChange(of: session.journey?.travelledMetres) { _, cursor in
            guard !rejected, let cursor, let selected,
                  !selected.direction.allows(target: selected.metres, from: cursor) else { return }
            rejected = true
            trace?.record("review_stale", ["reason": "cursor_reached_or_crossed_target"])
        }
    }

    private func unavailableReason(choice: TurnApproach, target: Double?) -> String? {
        guard let target else { return "This point is no longer available." }
        guard pairing.hasPairingFile else { return "Pair this iPhone before jumping." }
        guard session.isSpoofing else { return "Reconnect before jumping." }
        guard session.canEditRouteMovement else { return "Wait for the current route command to finish." }
        guard let selected else { return "You are already at this point. Choose another start point or refresh after moving." }
        guard !rejected, selected.choice == choice, abs(selected.metres - target) < 0.01,
              session.canReviewManeuverJump(to: selected.metres, direction: selected.direction) else {
            return "Your route position or timing changed. Refresh the jump point to review it again."
        }
        return nil
    }

    private func refresh(choice: TurnApproach) {
        if previewStart == nil || rejected {
            previewStart = session.maneuverJumpTarget(routeID: route.id, generation: generation,
                                                     stepIndex: review.index, approach: .farther)
        }
        rejected = false
        selected = nil
        let attempt = RouteDiagnosticAttempt(kind: .maneuver, routeID: route.id)
        trace = attempt
        guard let cursor = session.journey?.travelledMetres,
              let target = session.maneuverJumpTarget(routeID: route.id, generation: generation,
                    stepIndex: review.index, approach: choice) else {
            attempt.record("review_unavailable", ["step": String(review.index), "reason": "unverified_target"])
            return
        }
        guard let direction = RouteSeekDirection(target: target, reviewedFrom: cursor) else {
            attempt.record("review_unavailable", ["step": String(review.index), "reason": "already_at_target"])
            return
        }
        selected = (choice, target, direction)
        attempt.record("reviewed", ["step": String(review.index), "approach": choice.rawValue,
                                    "direction": direction == .backward ? "backward" : "forward"])
    }
}

/// The preview has no map gestures so the system back gesture stays available.
private struct TurnStartPreview: View {
    let track: RouteTrack
    let start: Double
    let turn: Double
    let farthest: Double

    var body: some View {
        let span = turn - farthest
        let lo = max(0, farthest - span * 0.55)
        let hi = min(track.length, turn + span * 0.55)
        let vertices = track.firstVertex(after: lo)..<track.firstVertex(after: hi)
        let line = [track.point(at: lo).coordinate] + track.points[vertices].map(\.coordinate)
            + [track.point(at: hi).coordinate]
        let center = track.point(at: (turn + farthest) / 2).coordinate
        let region = MKCoordinateRegion(center: center, latitudinalMeters: max(12, span * 2.5),
                                        longitudinalMeters: max(24, span * 4))
        Map(initialPosition: .region(region), interactionModes: []) {
            MapPolyline(coordinates: line).stroke(ElsepinTheme.accent, lineWidth: 5)
            Annotation("Turn", coordinate: track.point(at: turn).coordinate) {
                Circle().fill(.white).frame(width: 14, height: 14)
                    .overlay(Circle().stroke(ElsepinTheme.accent, lineWidth: 3))
            }.annotationTitles(.hidden)
            Annotation("Start here", coordinate: track.point(at: start).coordinate) {
                Image(systemName: "location.north.fill").font(.caption)
                    .rotationEffect(.degrees(track.course(at: start)))
                    .foregroundStyle(.white).padding(6).background(ElsepinTheme.accent, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }.annotationTitles(.visible)
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .id(farthest)
        .allowsHitTesting(false)
    }
}
