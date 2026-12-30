import Foundation

/// A single import uses one coordinator on its worker. Foundation allows
/// cancel() to interrupt that coordinator from any thread.
final class ImportFileReadCoordinator: @unchecked Sendable {
    #if canImport(Darwin)
    private let coordinator = NSFileCoordinator()
    #endif

    func read<Value>(_ url: URL, using reader: (URL) throws -> Value) throws -> Value {
        try Task.checkCancellation()
        #if canImport(Darwin)
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            result = Result { try reader(readableURL) }
        }
        try Task.checkCancellation()
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
        #else
        return try reader(url)
        #endif
    }

    /// Call inside the existing coordination scope. A provider can omit
    /// size metadata, so enforce the same limit as bytes arrive.
    static func localData(_ url: URL, limit: Int, notFile: Error, tooLarge: Error) throws -> Data {
        guard url.isFileURL else { throw notFile }
        guard limit >= 0, limit < Int.max else { throw tooLarge }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw notFile }
        if let size = info.fileSize, size > limit { throw tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while true {
            try Task.checkCancellation()
            let remaining = limit + 1 - data.count
            let chunk = try handle.read(upToCount: min(64 * 1024, remaining)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
            guard data.count <= limit else { throw tooLarge }
        }
        return data
    }

    func cancel() {
        #if canImport(Darwin)
        coordinator.cancel()
        #endif
    }

    /// Setup links can come from slow Files providers. Keep the access lease
    /// alive in the caller until the worker exits, including after cancellation.
    static func helperData(_ url: URL, invalid: Error) async throws -> Data {
        guard url.isFileURL else { throw invalid }
        try Task.checkCancellation()
        let coordinator = ImportFileReadCoordinator()
        let worker = Task.detached(priority: .userInitiated) {
            try coordinator.read(url) {
                try localData($0, limit: 4096, notFile: invalid, tooLarge: invalid)
            }
        }
        return try await withTaskCancellationHandler {
            let bytes = try await worker.value
            try Task.checkCancellation()
            return bytes
        } onCancel: {
            worker.cancel()
            coordinator.cancel()
        }
    }
}
