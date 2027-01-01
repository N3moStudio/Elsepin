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
