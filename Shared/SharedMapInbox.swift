import Foundation

enum ElsepinSharedGroup {
    static let group = "group.com.n3mostudio.shift"
    /// Some signers append a team identifier to the Elsepin group.
    static func groups(in profile: Data) -> [String] {
        profileGroups(in: profile)?.filter(isSupported).sorted() ?? []
    }

    static func isSupported(_ name: String) -> Bool {
        name == group || (name.hasPrefix(group + ".") && name.count > group.count + 1 && !name.contains("*"))
    }

    // nil means unreadable. A readable profile with no group has an empty list.
    // Profile permissions are an upper bound. Only iOS can grant container access.
    static func profileGroups(in profile: Data) -> [String]? {
        guard profile.count <= 2_000_000,
              let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return nil }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func profileStatus(_ groups: [String]?, matching host: [String]?) -> String {
        guard let groups else { return "Can’t inspect" }
        guard !groups.isEmpty else { return "No App Groups" }
        let candidates = Set(groups.filter(isSupported))
        guard !candidates.isEmpty else { return "No Elsepin group" }
        if let host {
            let expected = Set(host.filter(isSupported))
            if !expected.isEmpty {
                if expected.isDisjoint(with: candidates) { return "Different group" }
                if expected.count == 1 && candidates.count == 1 { return "Matches app" }
                return "Check signing"
            }
        }
        return "Group listed"
    }

    // Only compare group names already accepted by the shared container lookup.
    // A provisioning profile can list more groups than the installed signature
    // grants. An unreadable profile alone is never a reason to reinstall.
    enum WidgetIssue: Equatable {
        case missingExtension, differentGroups, missingPermission, inaccessible, ambiguous

        var action: String {
            switch self {
            case .missingExtension:
                return "The widget extension is missing. When signing Elsepin, keep app extensions enabled."
            case .differentGroups:
                return "Elsepin and Widgets list different App Groups. Ask your signer to use the same Elsepin group for both."
            case .missingPermission:
                return "An Elsepin App Group is missing from a signing profile. Ask your signer to enable it for both Elsepin and Widgets."
            case .inaccessible:
                return "iOS won’t open the shared folder. Ask your signer to check App Group access for both Elsepin and Widgets."
            case .ambiguous:
                return "Several Elsepin groups are listed. If shortcuts are missing, ask your signer to use one matching group for both."
            }
        }
    }

    static func widgetIssue(installed: Bool, accessible: Bool, app: [String]?, widget: [String]?) -> WidgetIssue? {
        guard installed else { return .missingExtension }
        let host = app.map { Set($0.filter(isSupported)) }
        let extensionGroups = widget.map { Set($0.filter(isSupported)) }
        if extensionGroups?.isEmpty == true || (host?.isEmpty == true && !accessible) { return .missingPermission }
        if let host, !host.isEmpty, let extensionGroups, host.isDisjoint(with: extensionGroups) {
            return .differentGroups
        }
        guard accessible else { return .inaccessible }
        if (host?.count ?? 0) > 1 || (extensionGroups?.count ?? 0) > 1 { return .ambiguous }
        return nil
    }

    static func container(for bundle: URL, profile: (URL) -> Data?, resolve: (String) -> URL?) -> URL? {
        var candidates: [String] = []
        if let own = profile(bundle) {
            candidates = groups(in: own)
        } else if bundle.pathExtension == "appex" {
            // Some exports embed a profile only in the containing app. A
            // single Elsepin name there is a hint, never a grant. The OS
            // must still open the container for this extension itself.
            let plugins = bundle.deletingLastPathComponent()
            let app = plugins.deletingLastPathComponent()
            if plugins.lastPathComponent == "PlugIns", app.pathExtension == "app", let host = profile(app) {
                let supported = Set(groups(in: host))
                if supported.count == 1, let name = supported.first { candidates = [name] }
            }
        }
        if !candidates.contains(group) { candidates.append(group) }
        for name in candidates {
            if let url = resolve(name) { return url }
        }
        return nil
    }

    #if os(iOS)
    static let containerURL: URL? = {
        container(for: Bundle.main.bundleURL, profile: { bundle in
            try? Data(contentsOf: bundle.appendingPathComponent("embedded.mobileprovision"), options: .mappedIfSafe)
        }, resolve: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) })
    }()
    #endif
}

/// The share extension handles this type only. It never resolves a URL, sends a
/// location, receives pairing information, or opens the containing app.
struct SharedMapLink: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let createdAt: Date
    static let maxBytes = 8192
    private static let google = ["maps.app.goo.gl", "goo.gl", "google.com", "maps.google.com", "www.google.com",
                                 "www.google.ca", "www.google.co.uk", "www.google.com.au", "www.google.de", "www.google.fr"]
    var isApple: Bool { Self.apple(url) }
    var provider: String { isApple ? "Apple Maps" : "Google Maps" }

    static func apple(_ url: URL) -> Bool {
        ["maps.apple", "maps.apple.com"].contains(url.host?.lowercased() ?? "")
    }

    init?(_ text: String, date: Date = Date()) {
        guard text.utf8.count <= Self.maxBytes else { return nil }
        let tokens = text.split(whereSeparator: \.isWhitespace).filter { $0.contains("://") }
        guard tokens.count == 1, let token = tokens.first, !token.contains("\\"),
              let url = URL(string: String(token)), Self.validated(url) != nil else { return nil }
        self.url = url
        createdAt = date
        id = UUID()
    }

    static func validated(_ url: URL) -> URLComponents? {
        guard url.absoluteString.utf8.count <= maxBytes,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let host = parts.host?.lowercased(),
              host == parts.percentEncodedHost?.lowercased(), host == url.host?.lowercased(),
              google.contains(host) || apple(url) else { return nil }
        let path = parts.percentEncodedPath
        switch host {
        case "maps.apple": guard path.hasPrefix("/p/") else { return nil }
        case "maps.apple.com": guard ["", "/", "/place", "/place/", "/directions", "/directions/", "/search", "/search/"].contains(path) else { return nil }
        case "maps.app.goo.gl", "goo.gl": break
        case "maps.google.com" where path == "/" || path.isEmpty: break
        default: guard path == "/maps" || path.hasPrefix("/maps/") else { return nil }
        }
        return parts
    }
}

/// Each share has a unique file. Completing an older review can never delete
/// a concurrent handoff. Names and URLs never appear in logs or notifications.
struct SharedMapInbox {
    let directory: URL
    init(container: URL) { directory = container.appendingPathComponent("MapInbox", isDirectory: true) }
    #if os(iOS)
    static var current: Self? { ElsepinSharedGroup.containerURL.map { Self(container: $0) } }
    #endif
    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])) ?? []
    }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString).appendingPathExtension("json") }

    enum Problem: Error { case full, invalid }
    func save(_ item: SharedMapLink) throws {
        guard SharedMapLink.validated(item.url) != nil else { throw Problem.invalid }
        guard pending().count < 8 else { throw Problem.full }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var folder = directory
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try JSONEncoder().encode(item).write(to: file(item.id), options: options)
    }

    func pending(now: Date = Date()) -> [SharedMapLink] {
        files.compactMap { path -> SharedMapLink? in
            guard path.pathExtension == "json",
                  let id = UUID(uuidString: path.deletingPathExtension().lastPathComponent),
                  let info = try? path.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
                  info.isSymbolicLink == false, info.isRegularFile == true, let size = info.fileSize else { return nil }
            guard size <= 16_384 else { try? remove(id); return nil }
            guard let data = try? Data(contentsOf: path) else { return nil }
            guard let link = try? JSONDecoder().decode(SharedMapLink.self, from: data),
                  link.id == id, SharedMapLink.validated(link.url) != nil,
                  (-60...86_400).contains(now.timeIntervalSince(link.createdAt)) else {
                try? remove(id)
                return nil
            }
            return link
        }.sorted { $0.createdAt < $1.createdAt }
    }

    func remove(_ id: UUID) throws { try FileManager.default.removeItem(at: file(id)) }
    func clear() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }
}
