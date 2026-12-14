import XCTest
@testable import SessionPresentation

final class SavedSearchEfficiencyTests: XCTestCase {
    func testPreparedQueryKeepsWhitespaceAccentSubstringAndCrossFieldSemantics() {
        let fields = ["Café at Home", "Weekdays", "Library", "Interface Solid"]
        for query in ["", " \t\n ", "CAFE", "home library", "cafe airport", "week café", "face id", "é", "ry days"] {
            let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
            let expected = tokens.allSatisfy { token in
                fields.contains { $0.range(of: token, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) != nil }
            }
            XCTAssertEqual(SavedNameSearch.Query(query).matches(fields: fields), expected, query)
        }
        XCTAssertTrue(SavedNameSearch.Query("home library").matches(fields: fields))
        XCTAssertTrue(SavedNameSearch.Query("face id").matches(fields: fields),
                      "Saved-name substring matching is distinct from Settings word-prefix matching")
        XCTAssertFalse(SavedNameSearch.Query("cafe airport").matches(fields: fields))
        XCTAssertTrue(SavedNameSearch.Query(" \n").matches(fields: []))
        XCTAssertFalse(SavedNameSearch.Query("x").matches(fields: []))
    }

    func testPreparedTripQueryUsesCurrentStopsNamesEndpointsAndFolder() {
        var trip = fixtureTrip()
        trip.name = "Café ride"
        trip.originName = "Home"
        trip.destinationName = "College"
        trip.folder = "Weekdays"
        trip.stops = [RouteStop(name: "Library", metres: 10, waitSeconds: 0)]
        let query = SavedNameSearch.Query("home LIBRARY cafe weekdays")
        XCTAssertTrue(query.matches(trip: trip))
        trip.stops[0].name = "Park"
        XCTAssertFalse(query.matches(trip: trip))
        trip.stops[0].name = "Library"
        trip.folder = nil
        XCTAssertFalse(query.matches(trip: trip))
        XCTAssertTrue(SavedNameSearch.Query("").matches(trip: trip))
    }

    func testPairedQueryBenchmarkReportsWorkWithoutMachineSpecificThresholds() {
        let fields = (0..<1_000).map { ["Saved café \($0)", $0.isMultiple(of: 2) ? "Weekdays" : "Weekend"] }
        let query = "saved CAFE weekdays"
        let expectedCount = fields.filter { SavedNameSearch.matches(query, fields: $0) }.count
        XCTAssertEqual(expectedCount, 500)
        let preparedQuery = SavedNameSearch.Query(query)
        XCTAssertEqual(fields.filter { preparedQuery.matches(fields: $0) }.count, expectedCount)
        var repeatedQueryTimes: [Double] = [], preparedQueryTimes: [Double] = []
        var checksum = 0
        func elapsed(_ operation: () -> Void) -> Double {
            let start = ProcessInfo.processInfo.systemUptime
            operation()
            return (ProcessInfo.processInfo.systemUptime - start) * 1_000
        }
        func oldQueries() {
            for _ in 0..<3 {
                checksum += fields.filter { SavedNameSearch.matches(query, fields: $0) }.count
            }
        }
        func newQueries() {
            for _ in 0..<3 {
                let prepared = SavedNameSearch.Query(query)
                checksum += fields.filter { prepared.matches(fields: $0) }.count
            }
        }
        oldQueries(); newQueries() // Untimed warm-up.
        // More paired samples distinguish consistent savings from runner noise.
        for trial in 0..<31 {
            if trial.isMultiple(of: 2) {
                repeatedQueryTimes.append(elapsed(oldQueries)); preparedQueryTimes.append(elapsed(newQueries))
            } else {
                preparedQueryTimes.append(elapsed(newQueries)); repeatedQueryTimes.append(elapsed(oldQueries))
            }
        }
        XCTAssertEqual(checksum, 192 * expectedCount)
        print("SAVED_SEARCH_BENCH query pins=1000 batches_per_trial=3 trials=31 original_ms=\(repeatedQueryTimes) prepared_ms=\(preparedQueryTimes)")
    }
}
