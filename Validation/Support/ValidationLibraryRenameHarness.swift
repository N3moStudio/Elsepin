#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("The saved-route timing probe requires the simulator validation app")
#endif
import SwiftUI

struct ValidationLibraryRenameHarness: View {
    @State private var result = "Preparing"
    var body: some View {
        ScrollView { Text(result).accessibilityIdentifier("validation.libraryRename") }
            .task {
                guard result == "Preparing" else { return }
                result = "Measuring"
                guard Bundle.main.bundleIdentifier == "com.n3mostudio.elsepin.validation" else {
                    result = "Failed container"
                    return
                }
                do { result = try await ValidationLibraryRenameProbe.run() }
                catch { result = "Failed fixture or disk read" }
            }
    }
}

// Only the real, synchronous main-actor rename is timed. Seeding, comparisons,
// deferred owner load and separate reads of the committed bytes are excluded.
@MainActor
private enum ValidationLibraryRenameProbe {
    static func run() async throws -> String {
        let root = AppDataWorkspace.shared.context
        let file = root.file("Trips.json")
        let manager = FileManager.default
        guard root.id == nil, !manager.fileExists(atPath: file.path) else { return "Failed isolation" }
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        var fixture = TripLibraryDocument()
        for index in 0..<50 {
            let points = (0..<1_000).map { RoutePoint(latitude: 0.001 * Double(index), longitude: Double($0) * 0.00015) }
            var trip = SavedTrip(name: "Synthetic \(index)", mode: .drive, speedMPH: 30, smoothMovement: false,
                originName: "One", destinationName: "Two", points: points, source: .apple(.driving),
                instructions: [], stops: [], calculatedAt: date, savedAt: date, favorite: true)
            fixture.trips.append(trip)
            for version in 0..<3 {
                trip.name = "Prior \(version)"
                fixture.revisions.append(TripRevision(replacedAt: date, reason: .name, trip: trip))
            }
        }
        try manager.createDirectory(at: root.directory, withIntermediateDirectories: true)
        try fixture.encoded().write(to: file, options: .withoutOverwriting)
        defer { try? manager.removeItem(at: file) }
        let library = TripLibrary(deferredLoad: true)
        await library.loadIfNeeded()
        guard library.isReady, library.error == nil, library.trips == fixture.trips,
              library.revisions == fixture.revisions else { return "Failed seed" }
        var fields = ["trips": library.trips.count, "versions": library.revisions.count,
                      "points": fixture.trips[0].points.count]
        var expected = fixture.trips
        var previous = Array(fixture.revisions.prefix(3)).map(\.trip)
        let untouched = Array(fixture.revisions.dropFirst(3))
        var priorInode: UInt64?
        for (key, title) in [("first", "First"), ("second", "Second"), ("repeat", "  Second  ")] {
            let row = library.trips[0]
            let start = DispatchTime.now().uptimeNanoseconds
            library.rename(row, to: title)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            fields[key + "_us"] = Int(elapsed / 1_000)
            if key != "repeat" {
                previous.insert(expected[0], at: 0)
                previous.removeLast()
                expected[0].name = title
            }
            guard library.error == nil, library.isReady, library.trips == expected,
                  library.revisions.prefix(3).map(\.trip) == previous,
                  library.revisions.prefix(3).allSatisfy({ $0.reason == .name }),
                  library.revisions.dropFirst(3).elementsEqual(untouched),
                  let disk = try TripLibraryDocument.read(from: file), disk.trips == expected,
                  disk.revisions == library.revisions else { return "Failed \(key) edit or history" }
            let metadata = try manager.attributesOfItem(atPath: file.path)
            guard let size = metadata[.size] as? NSNumber,
                  let inode = (metadata[.systemFileNumber] as? NSNumber)?.uint64Value else { return "Failed metadata" }
            fields[key + "_bytes"] = size.intValue
            if key == "repeat" { fields["repeat_replaced"] = priorInode == inode ? 0 : 1 }
            priorInode = inode
        }
        return "Passed " + String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
    }
}
