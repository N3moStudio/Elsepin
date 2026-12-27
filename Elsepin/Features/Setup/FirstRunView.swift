import AVFoundation
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
import OSLog
#endif
import SwiftUI
import UIKit

private enum WelcomeGoal: String, CaseIterable {
    case testing, fun, strictParents, cheating

    var title: String {
        switch self {
        case .testing: "Testing it out"
        case .fun: "Just for funsies"
        case .strictParents: "Strict Parents"
        case .cheating: "Cheating in relationships"
        }
    }

    var symbol: String {
        switch self {
        case .testing: "testtube.2"
        case .fun: "sparkles"
        case .strictParents: "person.2"
        case .cheating: "heart.slash"
        }
    }
}

@MainActor
final class WelcomeUseRestriction: ObservableObject {
    static let reason = "Elsepin does not support cheating."

    // This is the main app's own sandbox, outside its app group and preferences.
    private static let markerDirectory = URL.applicationSupportDirectory
        .appendingPathComponent("WelcomeUseRestriction", isDirectory: true)
    private static let marker = markerDirectory.appendingPathComponent("confirmed")
    private static let legacyMarker = markerDirectory.appendingPathComponent("locked")
    static var hasPersistedLock: Bool { FileManager.default.fileExists(atPath: marker.path) }
    @Published private(set) var isLocked = WelcomeUseRestriction.hasPersistedLock
    private var player: AVAudioPlayer?

    init() {
        // Build 118 set its marker on selection, before anyone could confirm.
        if !isLocked, FileManager.default.fileExists(atPath: Self.legacyMarker.path) {
            for key in [SetupGate.defaultsKey, SetupGate.inProgressKey, SetupGate.deferredKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            try? FileManager.default.removeItem(at: Self.legacyMarker)
        }
    }

    func lock() {
        guard !isLocked else { return }
        do {
            var directory = Self.markerDirectory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try Data().write(to: Self.marker, options: [.atomic, .noFileProtection])
        } catch {
            DeveloperLogStore.shared.record("welcome_lock_write_failed", [:])
        }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isLocked = true
        }
    }

    func playMessage() async {
        guard isLocked, let url = Bundle.main.url(forResource: "Elsepin audio file rejection", withExtension: "mp3") else { return }
        do {
            let clip = try AVAudioPlayer(contentsOf: url)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            player = clip
            defer { if player === clip { stopMessage() } }
            guard !Task.isCancelled, clip.play() else { return }
            try await Task.sleep(for: .seconds(clip.duration + 0.15))
        } catch is CancellationError {
            return
        } catch {
            DeveloperLogStore.shared.record("welcome_audio_failed", [:])
        }
    }

    func stopMessage() {
        guard let player else { return }
        player.stop()
        self.player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    #if ELSEPIN_UI_TESTING
    static func seedLegacyLockForValidation() throws {
        try FileManager.default.createDirectory(at: markerDirectory, withIntermediateDirectories: true)
        try Data().write(to: legacyMarker)
        SetupGate.markDeferred()
    }

    static func resetForValidation() throws {
        if FileManager.default.fileExists(atPath: markerDirectory.path) {
            try FileManager.default.removeItem(at: markerDirectory)
        }
    }
    #endif
}

struct WelcomeUseLockedView: View {
    @ObservedObject var restriction: WelcomeUseRestriction
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 76

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    Text("NO")
                        .font(.system(size: headlineSize, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("welcome.lock.title")
                    Text(WelcomeUseRestriction.reason)
                        .font(.title3)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("welcome.lock.reason")
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(.white)
        .background { Color.black.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task(id: phase) {
            if phase == .active { await restriction.playMessage() }
            else { restriction.stopMessage() }
        }
    }
}

private enum WelcomeSlide: Int {
    case intro, goal, priority, map, comparison

    static let questions: [Self] = [.goal, .priority, .map]
    var isQuestion: Bool { Self.questions.contains(self) }
}

struct FirstRunView: View {
    let onOpenMap: () -> Void
    @AppStorage(SafetyNoticeView.acceptedKey) private var acceptedSafety = false
    // Restore once. Finishing or deferring clears the saved flag while this view
    // can still be on screen. Keep showing setup until the map takes over.
    @State private var setupInProgress = UserDefaults.standard.bool(forKey: SetupGate.inProgressKey)
    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var preferences: SessionPreferences

    var body: some View {
        if setupInProgress && !acceptedSafety {
            // Users upgrading halfway through connection setup have not yet seen the notice.
            SafetyNoticeView(onAccept: {}).preferredColorScheme(preferences.colorScheme)
        } else if setupInProgress {
            SetupFlowView(initialStep: SetupGate.initialStep(hasPairingFile: pairing.hasPairingFile), onFinished: {
                onOpenMap()
                SetupGate.markComplete()
            }, onSkip: {
                onOpenMap()
                SetupGate.markDeferred()
            })
            .preferredColorScheme(preferences.colorScheme)
        } else {
            WelcomeQuizView {
                setupInProgress = true
                SetupGate.markInProgress()
            }
        }
    }
}

// These pages share fixed controls instead of a NavigationStack. Only a
// deliberate edge gesture may go Back. Ordinary scrolling never changes pages.
private struct WelcomeBackGesture: UIGestureRecognizerRepresentable {
    let rightToLeft: Bool
    let enabled: Bool
    let width: CGFloat
    let track: (CGFloat) -> Void
    let finish: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let gesture = UIScreenEdgePanGestureRecognizer()
        gesture.edges = rightToLeft ? .right : .left
        gesture.isEnabled = enabled
        return gesture
    }

    func updateUIGestureRecognizer(_ gesture: UIScreenEdgePanGestureRecognizer, context: Context) {
        let edge: UIRectEdge = rightToLeft ? .right : .left
        if gesture.edges != edge { gesture.edges = edge }
        if gesture.isEnabled != enabled { gesture.isEnabled = enabled }
    }

    func handleUIGestureRecognizerAction(_ gesture: UIScreenEdgePanGestureRecognizer, context: Context) {
        let offset = gesture.translation(in: gesture.view)
        let direction: CGFloat = rightToLeft ? -1 : 1
        let distance = direction * offset.x
        switch gesture.state {
        case .began, .changed:
            guard enabled, width > 0 else { return }
            // Use the current position, not the furthest point of the swipe.
            track(min(width, max(0, distance)))
        case .ended:
            let speed = direction * gesture.velocity(in: gesture.view).x
            let deliberate = distance >= width / 3 || (distance > 24 && speed > 500)
            finish(enabled && width > 0 && distance > abs(offset.y) && speed > -100 && deliberate)
        case .cancelled, .failed: finish(false)
        default: break
        }
    }
}

private struct WelcomeQuizView: View {
    let onFinish: () -> Void
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var slide = WelcomeSlide.intro
    @State private var transitioning = false
    @State private var pageWidth: CGFloat = 0
    @State private var backDistance: CGFloat?
    private var canAct: Bool { !transitioning && backDistance == nil }
    private var previous: WelcomeSlide? { WelcomeSlide(rawValue: slide.rawValue - 1) }
    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
    @State private var outgoingShift: CGFloat = 0
    @State private var incomingReveal: CGFloat = 0
    #endif
    @State private var mapChoice: MapViewMode?
    @State private var showingSafety = false
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.scenePhase) private var scenePhase
    @State private var goals: Set<WelcomeGoal> = []
    @State private var priorities: Set<WelcomeComparisonPriority> = []
    @State private var legalDocument: WelcomeLegalDocument?
    @EnvironmentObject private var useRestriction: WelcomeUseRestriction
    @Environment(\.elsepinVisualStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var titleFocus: WelcomeSlide?
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = 38
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = 48

    private var isIntro: Bool { slide == .intro }
    private var accent: Color { ElsepinPalette.color(.accent, style: style) }
    private var ink: Color { ElsepinPalette.color(.text, style: style) }
    private var canvas: Color { ElsepinPalette.color(.canvas, style: style) }

    var body: some View {
        if showingSafety, let mapChoice {
            SafetyNoticeView {
                // Preserve saved layouts, Minimize UI and display preferences.
                preferences.mapInterface.mode = mapChoice
                onFinish()
            }
            .preferredColorScheme(preferences.colorScheme)
        } else {
            quiz
        }
    }

    private var quiz: some View {
        let shift = reduceMotion ? 0 : backDistance ?? 0
        let betweenQuestions = slide.isQuestion && previous?.isQuestion == true
        return ZStack {
            // Intro and comparison have different chrome. Move their complete
            // surfaces, while the three questions share fixed navigation.
            if !betweenQuestions, backDistance != nil, !reduceMotion, let previous {
                surface(previous, questionShift: 0)
                    .offset(x: shift - pageWidth)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            surface(slide, questionShift: betweenQuestions ? shift : 0)
                .offset(x: betweenQuestions ? 0 : shift)
                .allowsHitTesting(canAct)
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            pageWidth = width
            if !transitioning { backDistance = nil }
        }
        .gesture(WelcomeBackGesture(rightToLeft: layoutDirection == .rightToLeft,
                                    enabled: !isIntro && !transitioning && legalDocument == nil && scenePhase == .active,
                                    width: pageWidth, track: trackBack, finish: finishBack))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !transitioning { backDistance = nil }
        }
        .preferredColorScheme(isIntro ? .dark : preferences.colorScheme)
        .sensoryFeedback(.selection, trigger: goals)
        .sensoryFeedback(.selection, trigger: priorities)
        .sheet(item: $legalDocument) { WelcomeLegalView(document: $0).preferredColorScheme(preferences.colorScheme) }
    }

    private func surface(_ current: WelcomeSlide, questionShift: CGFloat) -> some View {
        VStack(spacing: 0) {
            if current != .intro { navigation(current) }
            GeometryReader { proxy in
                if current.isQuestion {
                    ZStack {
                        ForEach(WelcomeSlide.questions, id: \.self) { item in
                            scrollPage(item, size: proxy.size)
                                #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                                .onGeometryChange(for: CGFloat.self) {
                                    $0.frame(in: .named("welcome.questions")).minX
                                } action: { x in
                                    guard backDistance != nil, !transitioning, current == slide else { return }
                                    if item == slide { outgoingShift = abs(x) }
                                    if item == previous { incomingReveal = pageWidth - abs(x) }
                                }
                                #endif
                                .offset(x: CGFloat(item.rawValue - current.rawValue) * proxy.size.width + questionShift)
                                .accessibilityHidden(item != current)
                                .allowsHitTesting(item == current)
                        }
                    }
                    .coordinateSpace(name: "welcome.questions")
                    .clipped()
                } else if current == .comparison {
                    // This long list must end above Continue. A safe-area inset
                    // alone lets card content reappear below the fixed button.
                    scrollPage(current, size: proxy.size).clipped()
                } else {
                    scrollPage(current, size: proxy.size)
                }
            }
            if current == .comparison { footer(current) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if current != .comparison { footer(current) }
        }
        .background {
            if current == .intro { welcomeBackground }
            else { canvas.ignoresSafeArea() }
        }
        .tint(accent)
        .foregroundStyle(current == .intro ? .white : ink)
    }

    private func scrollPage(_ item: WelcomeSlide, size: CGSize) -> some View {
        ScrollView {
            page(item)
                .padding(.horizontal, item == .comparison ? 18 : 26)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, minHeight: size.height,
                       alignment: item == .comparison ? .top : .center)
        }
        .frame(width: size.width, height: size.height)
        .scrollIndicators(.hidden)
    }

    private var welcomeBackground: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.12, blue: 0.23),
                                    Color(red: 0.035, green: 0.045, blue: 0.09), .black],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.mint.opacity(0.27), .clear], center: .topLeading,
                           startRadius: 0, endRadius: 380)
            RadialGradient(colors: [.indigo.opacity(0.55), .clear], center: UnitPoint(x: 1, y: 0.48),
                           startRadius: 0, endRadius: 360)
            WelcomeRouteArtwork()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func navigation(_ current: WelcomeSlide) -> some View {
        ZStack {
            if current.isQuestion {
                let number = current.rawValue
                HStack(spacing: 5) {
                    ForEach(1...3, id: \.self) { step in
                        Capsule()
                            .fill(step <= number ? accent : ink.opacity(0.16))
                            .frame(width: 24, height: 4)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Question \(number) of 3")
            }
            HStack {
                if current != .intro {
                    Button(action: back) {
                        Image(systemName: "chevron.backward")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ElsepinSettingsPressStyle())
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("welcome.back")
                    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                    .accessibilityValue(Text(verbatim: "\(outgoingShift)|\(incomingReveal)"))
                    #endif
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    @ViewBuilder private func page(_ item: WelcomeSlide) -> some View {
        switch item {
        case .intro:
            HStack(spacing: 12) {
                ElsepinAppIconPreview(selection: ElsepinIconSelection(), size: typeSize.isAccessibilitySize ? 54 : 46)
                Text("Elsepin")
                    .font(.system(size: wordmarkSize, weight: .bold))
                    .tracking(-1.9)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("welcome.intro.title")
                    .accessibilityFocused($titleFocus, equals: item)
                    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                    // XCTest may miss a brief return to the intro while waiting for idle.
                    .onAppear {
                        if ValidationFixture.firstLaunch {
                            precondition(!UserDefaults.standard.bool(forKey: SafetyNoticeView.acceptedKey),
                                         "The opening screen returned after safety acceptance")
                        }
                    }
                    #endif
            }
            .shadow(color: .black.opacity(0.6), radius: 16, y: 5)
            .padding(.top, 52)
            .padding(.bottom, 10)
        case .goal:
            question(item, "What do you want to use this app for?", id: "welcome.goal.title") {
                ForEach(WelcomeGoal.allCases, id: \.self) { option in
                    if option != WelcomeGoal.allCases.first { Divider().padding(.horizontal, 16) }
                    answer(option.title, symbol: option.symbol, selected: goals.contains(option),
                           id: "welcome.goal." + option.rawValue) {
                        goals.formSymmetricDifference([option])
                    }
                }
            }
        case .priority:
            question(item, "What matters most?", id: "welcome.priority.title") {
                answer("Cost and subscriptions", symbol: "creditcard", selected: priorities.contains(.pricing),
                       id: "welcome.priority.price") { priorities.formSymmetricDifference([.pricing]) }
                Divider().padding(.horizontal, 16)
                answer("Ease of use", symbol: "hand.tap", selected: priorities.contains(.easeOfUse),
                       id: "welcome.priority.ease") { priorities.formSymmetricDifference([.easeOfUse]) }
                Divider().padding(.horizontal, 16)
                answer("Advanced features", symbol: "slider.horizontal.3", selected: priorities.contains(.advancedFeatures),
                       id: "welcome.priority.advanced") { priorities.formSymmetricDifference([.advancedFeatures]) }
            }
        case .map:
            VStack(alignment: .leading, spacing: 14) {
                Text("Which map view would you like?")
                    .font(.system(size: headingSize, weight: .bold))
                    .tracking(-0.9)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("welcome.map.title")
                    .accessibilityFocused($titleFocus, equals: item)
                    .padding(.bottom, 6)
                ForEach(MapViewMode.allCases) { mode in
                    mapOption(mode)
                }
                Text("Switch anytime in Settings → Appearance → Map view.")
                    .font(.footnote)
                    .foregroundStyle(ElsepinPalette.color(.muted, style: style))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("welcome.map.hint")
            }
            .padding(.vertical, 18)
        case .comparison:
            WelcomeComparisonView(priorities: priorities)
                .padding(.top, 10).padding(.bottom, 22)
        }
    }

    private func question<Answers: View>(_ item: WelcomeSlide, _ title: String, id: String,
                                        @ViewBuilder answers: () -> Answers) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(.system(size: headingSize, weight: .bold))
                .tracking(-0.9)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
                .accessibilityFocused($titleFocus, equals: item)
            Text("Choose all that apply.").font(.subheadline).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                .padding(.top, -12)
            VStack(spacing: 0, content: answers)
                .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20).strokeBorder(ink.opacity(0.1))
                        .allowsHitTesting(false)
                }
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func answer(_ title: String, symbol: String, selected: Bool,
                        id: String, select: @escaping () -> Void) -> some View {
        Button { if canAct { select() } } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(accent)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(selected ? accent : ink.opacity(0.42))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func mapOption(_ mode: MapViewMode) -> some View {
        let selected = mapChoice == mode
        let detail = mode == .simple ? "Search, drop pins, teleport and follow routes."
            : "Add route drawing, a joystick and custom map controls."
        return Button { if canAct { mapChoice = mode } } label: {
            HStack(spacing: 12) {
                WelcomeMapPreview(mode: mode)
                    .frame(width: 78, height: 104)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(mode.title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? accent : ink.opacity(0.42))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 20).strokeBorder(accent, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityLabel(mode.title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("welcome.map." + mode.rawValue)
    }

    private func footer(_ current: WelcomeSlide) -> some View {
        VStack(spacing: 4) {
            primaryAction(current)
                .disabled((current == .goal && goals.isEmpty) || (current == .priority && priorities.isEmpty)
                          || (current == .map && mapChoice == nil))
                .accessibilityIdentifier(actionID(current))
            if current == .intro { legalLinks }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, current == .intro ? 1 : 10)
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .background { if current != .intro { canvas.ignoresSafeArea(edges: .bottom) } }
    }

    @ViewBuilder private func primaryAction(_ current: WelcomeSlide) -> some View {
        let button = Button(action: advance) {
            Text("Continue").font(.headline)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(Capsule())
                .background { if current == .intro { Capsule().fill(.white) } }
        }
        if current == .intro {
            button.buttonStyle(ElsepinSettingsPressStyle())
                .foregroundStyle(Color(red: 0.09, green: 0.10, blue: 0.14))
        } else {
            button.buttonStyle(ElsepinActionStyle(immediatePress: true, cornerRadius: 28))
        }
    }

    private var legalLinks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 19) {
                legalLink(.privacy).fixedSize(horizontal: true, vertical: false)
                legalLink(.terms).fixedSize(horizontal: true, vertical: false)
            }
            VStack(spacing: 0) {
                legalLink(.privacy)
                legalLink(.terms)
            }
        }
    }

    private func legalLink(_ document: WelcomeLegalDocument) -> some View {
        Button { if canAct { legalDocument = document } } label: {
            Text(document.title)
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.88))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ElsepinSettingsPressStyle())
        .accessibilityIdentifier("welcome." + document.rawValue)
    }

    private func actionID(_ current: WelcomeSlide) -> String {
        switch current {
        case .intro: "welcome.begin"
        case .goal, .priority, .map: "welcome.continue"
        case .comparison: "welcome.open"
        }
    }

    private func advance() {
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if slide == .comparison {
            let enabled = canAct
            let complete = !goals.isEmpty && !priorities.isEmpty && mapChoice != nil
            Logger(subsystem: "ElsepinValidation", category: "Welcome").notice(
                "WELCOME_CONTINUE ready=\(enabled, privacy: .public) complete=\(complete, privacy: .public)")
        }
        #endif
        guard canAct else { return }
        switch slide {
        case .intro: go(to: .goal)
        case .goal:
            guard !goals.isEmpty, scenePhase == .active else { return }
            if goals.contains(.cheating) { useRestriction.lock() }
            else { go(to: .priority) }
        case .priority: if !priorities.isEmpty { go(to: .map) }
        case .map: if mapChoice != nil { go(to: .comparison) }
        case .comparison:
            if !goals.isEmpty, !priorities.isEmpty, mapChoice != nil {
                withAnimation(motion()) { showingSafety = true }
            }
        }
    }

    private func back() {
        guard canAct, let previous else { return }
        go(to: previous)
    }

    private func trackBack(_ distance: CGFloat) {
        guard !transitioning, previous != nil, scenePhase == .active else { return }
        #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
        if backDistance == nil { outgoingShift = 0; incomingReveal = 0 }
        #endif
        backDistance = distance
    }

    private func finishBack(_ commit: Bool) {
        guard !transitioning, let distance = backDistance, let previous else { return }
        let destination = commit ? previous : slide
        let target = commit ? pageWidth : 0
        let remaining = abs(target - distance) / max(1, pageWidth)
        transitioning = true
        if commit { titleFocus = nil }
        withAnimation(motion(to: previous, fraction: remaining), completionCriteria: .removed) {
            backDistance = target
        } completion: {
            // Both pages have already reached their final positions. Swap the
            // logical page and clear the offset in the same unanimated update.
            backDistance = nil
            slide = destination
            transitioning = false
            if commit { titleFocus = destination }
        }
    }

    private func motion(to destination: WelcomeSlide? = nil, fraction: CGFloat = 1) -> Animation? {
        let push = slide.isQuestion && destination?.isQuestion == true
        guard let duration = DisplayEnergyPolicy.welcomeDuration(
            betweenQuestions: push, reduceMotion: reduceMotion, remaining: Double(fraction)
        ) else { return nil }
        return push ? .timingCurve(1.0 / 3, 0, 2.0 / 3, 1, duration: duration) : .easeOut(duration: duration)
    }

    private func go(to destination: WelcomeSlide) {
        titleFocus = nil
        transitioning = true
        withAnimation(motion(to: destination), completionCriteria: .removed) {
            slide = destination
        } completion: {
            guard slide == destination else { return }
            transitioning = false
            if destination == .comparison {
                UIAccessibility.post(notification: .screenChanged, argument: nil)
            } else {
                titleFocus = destination
            }
        }
    }
}

// Draw the route above the wordmark, leaving its center and footer clear
// on compact phones, in landscape and when the legal links wrap.
private struct WelcomeRouteArtwork: View {
    var body: some View {
        Canvas { context, size in
            let width = min(600, size.width)
            let height = size.height
            let left = (size.width - width) / 2
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: left + width * x, y: height * y)
            }
            let mint = Color(red: 0.62, green: 1, blue: 0.89)
            let lilac = Color(red: 0.78, green: 0.72, blue: 1)
            for index in 0..<22 {
                let step = CGFloat(index) * 0.014
                var contour = Path()
                contour.move(to: point(-1, 0.02 + step))
                contour.addCurve(to: point(0.51, 0.07 + step),
                                 control1: point(0.02, -0.13 + step),
                                 control2: point(0.17, 0.33 + step))
                contour.addCurve(to: point(2, 0.2 + step),
                                 control1: point(0.94, -0.28 + step * 1.5),
                                 control2: point(0.96, 0.46 + step))
                context.stroke(contour, with: .color(.white.opacity(index.isMultiple(of: 4) ? 0.14 : 0.065)),
                               lineWidth: 0.8)
            }
            guard height > 480 else { return }
            let start = point(0.18, 0.28)
            let end = point(0.81, 0.17)
            var route = Path()
            route.move(to: start)
            route.addCurve(to: point(0.54, 0.23), control1: point(0.4, 0.32), control2: point(0.36, 0.18))
            route.addCurve(to: end, control1: point(0.74, 0.29), control2: point(0.7, 0.16))
            context.stroke(route, with: .color(.black.opacity(0.28)), lineWidth: 8)
            context.stroke(route, with: .linearGradient(Gradient(colors: [mint, lilac]), startPoint: start, endPoint: end),
                           lineWidth: 4)
            for (center, color) in [(start, mint), (end, lilac)] {
                for radius: CGFloat in [25, 17, 10, 5] {
                    let ring = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
                    let fill = radius == 10 ? Color.black : color.opacity(radius == 5 ? 1 : 0.13)
                    context.fill(Path(ellipseIn: ring), with: .color(fill))
                    if radius == 10 { context.stroke(Path(ellipseIn: ring), with: .color(color), lineWidth: 2) }
                }
            }
        }
    }
}

private enum WelcomeLegalDocument: String, Identifiable {
    case privacy, terms

    var id: Self { self }
    var title: String { self == .privacy ? "Privacy Policy" : "Terms of Service" }
}

private struct WelcomeLegalView: View {
    let document: WelcomeLegalDocument
    @Environment(\.dismiss) private var dismiss
    @Environment(\.elsepinVisualStyle) private var style

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(document.title)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("welcome.legal." + document.rawValue)
                    if document == .privacy { privacy }
                    else { terms }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
                .foregroundStyle(ElsepinPalette.color(.text, style: style))
            }
            .background { ElsepinCanvas() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("welcome.legal.done")
                }
            }
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 18) {
            policyTopic("On your iPhone", text: "Your saved places, routes, areas, history and settings stay on your device. Elsepin uses device authentication if you turn on app lock.")
            policyTopic("Maps and connections", text: "Apple Maps provides maps, search and directions. Pairing lets Elsepin send simulated-location commands to your iPhone. Optional helpers exchange authorized location reports when configured.")
            policyTopic("Exports", text: "Library exports contain readable location data and exclude pairing secrets and helper credentials. Diagnostic logs are shared only when you export and share them.")
            legalRows {
                externalLink("Elsepin website privacy", url: "https://elsepin.onrender.com/privacy.html#app",
                             id: "welcome.legal.privacy.website")
                Divider().padding(.horizontal, 16)
                externalLink("Full app data and privacy documentation",
                             url: "https://github.com/N3moStudio/Elsepin-Releases/blob/main/docs/PRIVACY.md",
                             id: "welcome.legal.privacy.documentation")
            }
        }
    }

    private var terms: some View {
        VStack(alignment: .leading, spacing: 18) {
            policyTopic("Lawful use", text: "Use Elsepin only on devices you own or have permission to manage. Follow applicable laws and respect other people’s privacy. Do not use simulated locations to mislead emergency responders.")
            policyTopic("Emergency location", text: "Other apps may show your simulated location. Elsepin can’t verify which location emergency services receive. In an emergency, call your local emergency number immediately. In the U.S., call 911. Give your actual address or a nearby landmark if you can. Don’t wait to turn Elsepin off.")
            policyTopic("Limits of liability", text: "You use location simulation at your own risk. Elsepin can’t guarantee your safety or the accuracy, delivery or timing of emergency location information. To the extent permitted by law, Elsepin’s developers are not liable for indirect or consequential losses caused by reliance on simulated or inaccurate emergency location data. These terms do not limit any rights or liability that the law does not allow us to exclude.")
            policyTopic("Software licenses and notices", text: "The published notices describe the license terms for Elsepin, Shift, Locus and the components bundled with the app.")
            legalRows {
                NavigationLink { ElsepinAcknowledgmentsView() } label: {
                    legalRow("Read the published license terms", arrow: "chevron.forward")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("welcome.legal.terms.license")
                Divider().padding(.horizontal, 16)
                externalLink("Elsepin licenses and credits online", url: "https://elsepin.onrender.com/licenses.html#app-notices",
                             id: "welcome.legal.terms.website")
            }
        }
    }

    private func legalRows<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        VStack(spacing: 0, content: rows)
            .background(ElsepinPalette.color(.surface, style: style), in: RoundedRectangle(cornerRadius: 16))
    }

    private func externalLink(_ title: String, url: String, id: String) -> some View {
        Link(destination: URL(string: url)!) {
            legalRow(title, arrow: "arrow.up.right")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func legalRow(_ title: String, arrow: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.body.weight(.semibold))
                .underline()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: arrow)
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(ElsepinPalette.color(.accent, style: style))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func policyTopic(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(ElsepinPalette.color(.muted, style: style))
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Symbolic previews use no map requests, location data or live session.
private struct WelcomeMapPreview: View {
    let mode: MapViewMode
    private let chrome = Color(red: 0.12, green: 0.11, blue: 0.18)

    var body: some View {
        ZStack {
            Color(red: 0.15, green: 0.20, blue: 0.29)
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(red: 0.06, green: 0.35, blue: 0.30))
                .frame(width: 58, height: 88)
                .rotationEffect(.degrees(26)).offset(x: 25, y: 16)
            Canvas { context, size in
                var streets = Path()
                for i in -3...6 {
                    let n = CGFloat(i) * 17
                    streets.move(to: CGPoint(x: n, y: 0))
                    streets.addLine(to: CGPoint(x: n - 45, y: size.height))
                    streets.move(to: CGPoint(x: 0, y: n))
                    streets.addLine(to: CGPoint(x: size.width, y: n + 34))
                }
                context.stroke(streets, with: .color(.white.opacity(0.17)), lineWidth: 1.5)
            }
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(chrome, Color(red: 0.82, green: 0.72, blue: 1))
            VStack(spacing: 3) {
                HStack {
                    Image(systemName: "magnifyingglass")
                    Spacer()
                }
                .padding(4).background(chrome, in: Capsule())
                HStack {
                    if mode == .advanced {
                        HStack(spacing: 3) {
                            Image(systemName: "square.3.layers.3d")
                            Image(systemName: "pencil.tip")
                        }
                        .padding(3).background(chrome, in: Capsule())
                    }
                    Spacer()
                    Image(systemName: "location.fill").padding(3).background(chrome, in: Circle())
                }
                Spacer()
                if mode == .advanced {
                    HStack {
                        Image(systemName: "gamecontroller")
                        Spacer()
                        Image(systemName: "speedometer")
                    }
                    .padding(4).background(chrome, in: Capsule())
                }
                HStack(spacing: 6) {
                    Image(systemName: "map.fill")
                    Image(systemName: "books.vertical.fill")
                    Image(systemName: "gearshape.fill")
                }
                .padding(3).background(chrome, in: Capsule())
            }
            .font(.system(size: 7, weight: .semibold))
            .foregroundStyle(.white)
            .padding(5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// With a completion handler this is a mandatory gate. Settings presents the
/// same notice without a handler so rereading never changes consent.
struct SafetyNoticeView: View {
    static let acceptedKey = "locus.safetyNotice.v1"
    private let onAccept: (() -> Void)?
    @Environment(\.elsepinVisualStyle) private var style
    @State private var acknowledged = false
    @State private var showingTerms = false
    @AccessibilityFocusState private var titleFocus: Bool

    init(onAccept: (() -> Void)? = nil) {
        self.onAccept = onAccept
    }

    private var accent: Color { ElsepinPalette.color(.accent, style: style) }
    private var ink: Color { ElsepinPalette.color(.text, style: style) }
    private var surface: Color { ElsepinPalette.color(.surface, style: style) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if onAccept != nil {
                    HStack(spacing: 8) {
                        Spacer()
                        ElsepinAppIconPreview(selection: ElsepinIconSelection(), size: 24)
                        Text("Elsepin").font(.headline)
                    }.accessibilityHidden(true)
                }
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 50, height: 50)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                Text("Put safety first")
                    .font(.largeTitle.bold())
                    .tracking(-0.8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("safety.title")
                    .accessibilityFocused($titleFocus)
                Text("Other apps may show your simulated location. Elsepin can’t verify which location 911 would receive.")
                    .foregroundStyle(ElsepinPalette.color(.muted, style: style))
                VStack(alignment: .leading, spacing: 10) {
                    Label("In an emergency", systemImage: "staroflife.fill")
                        .font(.headline)
                        .tint(accent)
                    Text("Call 911 immediately in the U.S., or your local emergency number elsewhere. Give your actual address or a nearby landmark if you can. Don’t wait to turn Elsepin off.")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityIdentifier("safety.emergency")
                Text("Use Elsepin at your own risk. We can’t guarantee your safety or the accuracy of emergency location data.")
                    .font(.footnote).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                if onAccept == nil { termsButton }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { ElsepinCanvas() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let onAccept {
                VStack(alignment: .leading, spacing: 6) {
                    termsButton
                    Button { acknowledged.toggle() } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: acknowledged ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(acknowledged ? accent : ink.opacity(0.6))
                                .accessibilityHidden(true)
                            Text("I understand the risks and agree to the terms.")
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(acknowledged ? "Checked" : "Unchecked")
                    .accessibilityAddTraits(acknowledged ? .isSelected : [])
                    .accessibilityIdentifier("safety.acknowledge")
                    Button {
                        guard acknowledged else { return }
                        UserDefaults.standard.set(true, forKey: Self.acceptedKey)
                        onAccept()
                    } label: {
                        Text("Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(ElsepinActionStyle(immediatePress: true, cornerRadius: 28))
                    .disabled(!acknowledged)
                    .accessibilityIdentifier("safety.continue")
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(ElsepinPalette.color(.canvas, style: style))
            }
        }
        .foregroundStyle(ink)
        .tint(accent)
        .interactiveDismissDisabled(onAccept != nil)
        .navigationBarBackButtonHidden(onAccept != nil)
        .sheet(isPresented: $showingTerms) { WelcomeLegalView(document: .terms) }
        .onAppear { titleFocus = true }
    }

    private var termsButton: some View {
        Button { showingTerms = true } label: {
            HStack(spacing: 6) {
                Text("Terms of Service").font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
            }
            .frame(minHeight: 44)
            .foregroundStyle(accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("safety.terms")
    }
}
