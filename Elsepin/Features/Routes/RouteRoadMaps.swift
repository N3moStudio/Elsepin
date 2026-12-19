import Foundation

/// The catalog is local. Only an explicit download contacts GitHub. The
/// destination is captured before suspension, including the Dev Mode scope.
actor RouteRoadMaps {
    typealias Region = RoadMapCatalog.Region

    struct Selection: Sendable {
        let installed: [Region]
        let missing: [Region]
        var bytes: Int { missing.reduce(0) { $0 + $1.bytes } }
    }

    static let shared = RouteRoadMaps()
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 240
        return URLSession(configuration: config)
    }()

    private func folder(_ workspace: AppDataWorkspace.Context) -> URL {
        workspace.directory.appendingPathComponent("RoadMaps", isDirectory: true)
    }

    func selection(for track: RouteTrack, in workspace: AppDataWorkspace.Context) throws -> Selection {
        guard let catalog = RoadMapCatalog.bundled else { throw RoadMapCatalog.Problem.missingIndex }
        let regions = try catalog.regions(for: track)
        let root = folder(workspace)
        var installed = [Region](), missing = [Region]()
        for region in regions {
            try Task.checkCancellation()
            let url = root.appendingPathComponent(region.file)
            do {
                try region.verify(url)
                installed.append(region)
            } catch {
                missing.append(region)
            }
        }
        return Selection(installed: installed, missing: missing)
    }

    func download(_ region: Region, in workspace: AppDataWorkspace.Context) async throws {
        try Task.checkCancellation()
        var root = folder(workspace)
        let target = root.appendingPathComponent(region.file)
        if (try? region.verify(target)) != nil { return }
        let (temporary, response) = try await session.download(from: region.url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.scheme == "https" else { throw URLError(.badServerResponse) }
        try region.verify(temporary)
        try Task.checkCancellation()
        guard AppDataWorkspace.shared.context.generation == workspace.generation else { throw CancellationError() }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        // No partial file is visible. Downloaded states survive cancellation
        // of a later state and stay separate from manual Files selections.
        if FileManager.default.fileExists(atPath: target.path) {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: target)
        }
    }

    func match(_ track: RouteTrack, maps: [Region], in workspace: AppDataWorkspace.Context) throws -> RoadSpeedProfile? {
        let root = folder(workspace)
        return try RoadLimitFiles.matchDownloads(track, urls: maps.map { root.appendingPathComponent($0.file) })
    }

    func clear(in workspace: AppDataWorkspace.Context) throws {
        let root = folder(workspace)
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    nonisolated static func hasDownloads(in workspace: AppDataWorkspace.Context) -> Bool {
        FileManager.default.fileExists(atPath: workspace.directory.appendingPathComponent("RoadMaps").path)
    }
}
