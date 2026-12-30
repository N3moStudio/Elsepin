import CoreLocation
import Foundation

/// The search cache uses current permission state. Service reports are compared
/// with the locations accepted during this session, including gaps between sends.
@MainActor
final class LocationVerificationController {
    private lazy var manager = CLLocationManager()
    private(set) var history: [SentLocationSample] = []

    var locationAccess: PlaceSearchCacheKey.LocationAccess {
        .init(authorization: Int(manager.authorizationStatus.rawValue), accuracy: Int(manager.accuracyAuthorization.rawValue))
    }

    func reset() { history = [] }

    func closeLastInterval(at date: Date = Date()) {
        guard !history.isEmpty else { return }
        history[history.count - 1].close(at: date)
    }

    func confirmed(_ coordinate: CLLocationCoordinate2D, at date: Date) {
        history.append(SentLocationSample(point: RoutePoint(coordinate), confirmedAt: date))
        history.removeAll { date.timeIntervalSince($0.confirmedAt) > 300 }
        if history.count > 2000 { history.removeFirst(history.count - 2000) }
    }
}
