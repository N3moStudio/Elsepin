import SwiftUI

enum MapShareDecision {
    case pin(RoutePlace)
    case route([RoutePlace], MapsImportMovement)
    case discard
}

/// Review the next shared link only when the personal workspace is ready.
/// A URL never starts movement or replaces an open editor on its own.
struct SharedMapPresenter: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var privacy: AppPrivacyController
    @EnvironmentObject private var reset: AppResetController
    @EnvironmentObject private var session: SpoofSession
    @ObservedObject var library: TripLibrary
    @ObservedObject var planner: RoutePlanner
    @Binding var reviewing: Bool
    let available: Bool
    let apply: (MapShareDecision) -> Void
    @ObservedObject private var navigation = SessionNotificationNavigation.shared
    @State private var item: SharedMapLink?
    @State private var decision: (SharedMapLink, MapShareDecision)?
    @State private var refresh = 0
    @State private var issue = false

    private var ready: Bool {
        phase == .active && privacy.canOpenContent && !reset.isResetting && available
            && library.isReady && library.isCurrentWorkspace && !AppDataWorkspace.shared.isDemo
            && !DevModeController.shared.switching && !planner.isPresented && !planner.isDrawing
            && !planner.isLoading && session.journey == nil && !session.isBusy && !session.hasSession
    }

    // A reminder opened by the user takes precedence over a queued link.
    private var canOfferLink: Bool { ready && navigation.pendingRouteReminder == nil }

    func body(content: Content) -> some View {
        content
            .task(id: canOfferLink ? refresh : nil) {
                guard canOfferLink, item == nil, !reviewing, let inbox = SharedMapInbox.current else { return }
                let first = await Task.detached(priority: .utility) { inbox.pending().first }.value
                guard !Task.isCancelled, canOfferLink, let first else { return }
                reviewing = true
                item = first
            }
            .sheet(item: $item, onDismiss: finish) { shared in
                NavigationStack {
                    MapsRouteImportView(incoming: shared) { action in
                        guard ready, item?.id == shared.id else { return }
                        decision = (shared, action)
                        item = nil
                    }.id(shared.id).environmentObject(planner).environmentObject(library)
                }
            }
            .onChange(of: privacy.canOpenContent) { _, allowed in
                if !allowed { item = nil; decision = nil }
            }
            .alert("Couldn’t remove link", isPresented: $issue) {
                Button("OK", role: .cancel) {}
            } message: { Text("Open Elsepin again to retry.") }
    }

    private func finish() {
        reviewing = false
        defer { decision = nil }
        guard ready, let (link, action) = decision, let inbox = SharedMapInbox.current else { return }
        do { try inbox.remove(link.id) } catch { issue = true; return }
        apply(action)
        if case .discard = action { refresh += 1 }
    }
}
