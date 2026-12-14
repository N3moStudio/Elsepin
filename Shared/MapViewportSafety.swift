import Foundation

/// Validate transient camera samples before building another native map camera.
/// This affects drawing/magnifier presentation, never location commands or speed.
enum MapViewportSafety {
    static func validCamera(latitude: Double, longitude: Double, distance: Double,
                            pitch: Double, heading: Double) -> Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude)
            && (-180...180).contains(longitude) && distance.isFinite && distance > 0
            && pitch.isFinite && (0...90).contains(pitch) && heading.isFinite
    }

    /// Map-local points account for the current heading and zoom. Look one
    /// delivered movement ahead so the camera recenters before a fast marker
    /// reaches the reserved space, including at close zoom.
    static func joystickFollowCenter(marker: CGPoint, previous: CGPoint?, size: CGSize,
                                     visibleRect: CGRect, labelWidth: CGFloat) -> CGPoint? {
        guard marker.x.isFinite, marker.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0, labelWidth.isFinite, !visibleRect.isNull else { return nil }
        let visible = CGRect(origin: .zero, size: size).intersection(visibleRect)
        guard visible.width > 48, visible.height > 64 else { return nil }
        let side = min(max(24, labelWidth / 2 + 12), visible.width * 0.46)
        // The native annotation title sits below the glyph.
        let safe = CGRect(x: visible.minX + side, y: visible.minY + 24,
                          width: visible.width - 2 * side, height: max(1, visible.height - 64))
        var next = marker
        if let previous, previous.x.isFinite, previous.y.isFinite {
            next.x += marker.x - previous.x
            next.y += marker.y - previous.y
        }
        guard !safe.contains(marker) || !safe.contains(next) else { return nil }
        // Recenter the camera so the *confirmed* marker lands between the
        // overlays. The projected next point is used only to trigger the move.
        return CGPoint(x: marker.x + size.width / 2 - safe.midX, y: marker.y + size.height / 2 - safe.midY)
    }

}

/// A local, unpitched map uses a rotated Mercator plane. The two points
/// measured for the scale bar define screen right and its perpendicular.
struct FlatMapViewportProjection {
    let size: CGSize
    private let center: CGPoint
    private let right: CGPoint
    private let magnitudeSquared: CGFloat
    private let worldWidth: CGFloat

    init?(left: CGPoint, right: CGPoint, sampleWidth: CGFloat, size: CGSize, worldWidth: CGFloat) {
        guard sampleWidth > 0, worldWidth > 0, worldWidth.isFinite,
              size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return nil }
        let dx = Self.wrapped(right.x - left.x, width: worldWidth)
        let dy = right.y - left.y
        let axis = CGPoint(x: dx / sampleWidth, y: dy / sampleWidth)
        let magnitudeSquared = axis.x * axis.x + axis.y * axis.y
        guard left.x.isFinite, left.y.isFinite, magnitudeSquared.isFinite, magnitudeSquared > 0 else { return nil }
        self.center = CGPoint(x: left.x + dx / 2, y: left.y + dy / 2)
        self.right = axis
        self.magnitudeSquared = magnitudeSquared
        self.size = size
        self.worldWidth = worldWidth
    }

    func screenPoint(for point: CGPoint) -> CGPoint? {
        let dx = Self.wrapped(point.x - center.x, width: worldWidth)
        let dy = point.y - center.y
        let x = (dx * right.x + dy * right.y) / magnitudeSquared
        let y = (-dx * right.y + dy * right.x) / magnitudeSquared
        // Outside this local neighborhood MapKit supplies the projection.
        guard abs(x) <= size.width, abs(y) <= size.height else { return nil }
        return CGPoint(x: size.width / 2 + x, y: size.height / 2 + y)
    }

    private static func wrapped(_ delta: CGFloat, width: CGFloat) -> CGFloat {
        delta - (delta / width).rounded() * width
    }
}
