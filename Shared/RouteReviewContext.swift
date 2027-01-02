import Foundation

/// A delayed selection belongs to the trip and workspace where it began.
/// There is deliberately no action here that can start or replace a route.
struct RouteReviewContext: Equatable {
    let workspace: UUID
    let generation: Int
    let journeyID: UUID?

    enum Destination { case planner, preview }

    func destination(now: Self, blocked: Bool) -> Destination? {
        guard !blocked, self == now else { return nil }
        return journeyID == nil ? .planner : .preview
    }
}

/// Edits are provisional. No transition has access to the active journey,
/// the library store, the map's planner or a movement callback.
struct RouteInspection<Draft> {
    let context: RouteReviewContext
    let savedID: UUID?
    private(set) var draft: Draft
    private(set) var revision = UUID()

    enum Choice { case travel, jump }
    enum Pane: Equatable { case preview, choices(Choice), editing(UUID) }
    private(set) var pane: Pane = .preview

    init(context: RouteReviewContext, savedID: UUID?, draft: Draft) {
        self.context = context
        self.savedID = savedID
        self.draft = draft
    }

    /// Read from the current presenter at confirmation and again at dispatch.
    /// While editing, the previous confirmation no longer describes a stable preview.
    var switchRevision: UUID? {
        if case .editing = pane { return nil }
        return revision
    }

    mutating func choose(_ choice: Choice) {
        guard case .choices = pane else { return }
        pane = .choices(choice)
    }

    mutating func openChoices() {
        guard pane == .preview else { return }
        pane = .choices(.travel)
    }

    mutating func dismissChoices() {
        guard case .choices = pane else { return }
        pane = .preview
    }

    @discardableResult
    mutating func beginEdit() -> UUID? {
        if case .editing = pane { return nil }
        let ticket = UUID()
        pane = .editing(ticket)
        return ticket
    }

    mutating func cancelEdit() {
        guard case .editing = pane else { return }
        pane = .preview
    }

    @discardableResult
    mutating func show(_ updated: Draft, ticket: UUID, now: RouteReviewContext, blocked: Bool) -> Bool {
        guard pane == .editing(ticket), context.destination(now: now, blocked: blocked) == .preview else { return false }
        draft = updated
        revision = UUID()
        pane = .preview
        return true
    }
}
