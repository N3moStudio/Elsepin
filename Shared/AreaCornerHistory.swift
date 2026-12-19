import Foundation

/// Draft-only snapshots. A corner drag previews on the map and commits once on
/// release, so Undo restores the outline rather than removing a different point.
struct AreaCornerHistory {
    private(set) var points: [RoutePoint]
    private var past: [[RoutePoint]] = []
    private var future: [[RoutePoint]] = []
    private var canUndoSavedCorners = true
    var canUndo: Bool { !past.isEmpty || (canUndoSavedCorners && !points.isEmpty) }
    var canRedo: Bool { !future.isEmpty }

    init(_ points: [RoutePoint]) { self.points = points }

    mutating func replace(_ next: [RoutePoint]) {
        guard next != points, next.count <= 200, next.allSatisfy(\.isValid) else { return }
        rememberCurrent()
        points = next
        future.removeAll()
    }

    mutating func undo() {
        guard canUndo else { return }
        future.append(points)
        // Preserve the existing ability to undo a saved outline one corner at
        // a time, only once we are back at the original draft.
        if let previous = past.popLast() { points = previous }
        else { points.removeLast() }
    }

    mutating func redo() {
        guard let next = future.popLast() else { return }
        rememberCurrent()
        points = next
    }

    private mutating func rememberCurrent() {
        past.append(points)
        if past.count > 200 {
            past.removeFirst()
            canUndoSavedCorners = false
        }
    }
}
