import ActivityKit
import Foundation

// Retain the original concrete type for ActivityKit compatibility.
typealias ElsepinActivityAttributes = LocusActivityAttributes

struct LocusActivityAttributes: ActivityAttributes {
    typealias ContentState = SessionSnapshot
    var sessionID: UUID
}
