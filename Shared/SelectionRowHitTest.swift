import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Gesture positions and row frames must use the same coordinate space.
/// Prefer containment over center distance so tall rows remain selectable
/// across their whole height. Separator gaps use the nearest row edge.
enum SelectionRowHitTest {
    static func target<ID: Hashable>(y: CGFloat, frames: [ID: CGRect]) -> ID? {
        guard y.isFinite else { return nil }
        // One pass per drag event. Preserve the top row on an equal gap,
        // including overlapping frames during a list animation.
        var nearest: (id: ID, gap: CGFloat, top: CGFloat)?
        for (id, frame) in frames {
            let top = frame.minY, bottom = frame.maxY
            guard top.isFinite, bottom.isFinite, frame.height > 0 else { continue }
            let gap = max(top - y, y - bottom, 0)
            if let nearest, (nearest.gap, nearest.top) <= (gap, top) { continue }
            nearest = (id, gap, top)
        }
        return nearest?.id
    }
}
