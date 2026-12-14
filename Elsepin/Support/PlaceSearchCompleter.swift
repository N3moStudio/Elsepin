import MapKit
import Combine

@MainActor
final class PlaceSearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var results: [PlaceSearchSuggestion] = []
    private let completer = MKLocalSearchCompleter()

    func setRegion(_ region: MKCoordinateRegion?, required: Bool) {
        completer.region = region ?? MKCoordinateRegion(.world)
        completer.regionPriority = required ? .required : .default
    }

    var query: String = "" {
        didSet {
            guard query != oldValue else { return }
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                completer.cancel()
                results = []
                completer.queryFragment = ""
                return
            }
            completer.queryFragment = query
        }
    }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let items = completer.results
        let fragment = completer.queryFragment
        Task { @MainActor in
            guard !fragment.isEmpty, self.query == fragment else { return }
            var occurrences: [PlaceSearchSuggestion.Label: Int] = [:]
            self.results = items.map { item in
                let label = PlaceSearchSuggestion.Label(title: item.title, subtitle: item.subtitle)
                let occurrence = occurrences[label, default: 0]
                occurrences[label] = occurrence + 1
                return PlaceSearchSuggestion(label: label, occurrence: occurrence) {
                    MKLocalSearch.Request(completion: item)
                }
            }
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        let fragment = completer.queryFragment
        Task { @MainActor in
            if self.query == fragment { self.results = [] }
        }
    }
}
