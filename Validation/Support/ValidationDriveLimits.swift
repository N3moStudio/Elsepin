#if ELSEPIN_UI_TESTING
import Foundation

enum ValidationDriveLimits {
    /// The disposable steady drive runs due north along -73.981. Fill its
    /// eighteen cells with one 25 mph record each using the legacy cache path.
    /// The regular app reads and matches the bytes just as for imported maps.
    static func seed() {
        let workspace = AppDataWorkspace.shared.context
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = cache.appendingPathComponent("Elsepin-Roads-\(workspace.id?.uuidString ?? "personal").elspeeds")
        var data = Data("ELSPRD01".utf8)
        func word(_ value: Int) {
            withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) }
        }
        word(20261212)
        // Leave the start, middle and end unrecorded for the stretch editor.
        let partial = ProcessInfo.processInfo.arguments.contains("--partial-drive-limits")
        let rows = (0..<18).filter { !partial || (3...7).contains($0) || (11...14).contains($0) }
        word(rows.count)
        for (index, row) in rows.enumerated() {
            word((26_154 + row) * 72_000 + 21_203)
            word(index)
        }
        // A separate fixture ends one record early, leaving about 130 m
        // between two mapped 25 mph stretches. The long gaps stay unchanged.
        let shortGap = ProcessInfo.processInfo.arguments.contains("--short-drive-gap")
        for row in rows {
            let end: UInt16 = shortGap && row == 5 ? 3_800 : 5_000
            for value: UInt16 in [4_000, 0, 4_000, end, 4_023, 0] {
                withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        do {
            try RoadLimitFiles(workspace: workspace).clear()
            try data.write(to: url, options: .atomic)
        } catch { preconditionFailure("Could not seed the disposable speed fixture: \(error)") }
    }
}
#endif
