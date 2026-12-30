import Foundation

/// One user-initiated trip to Shortcuts. The caller discards it on return
/// and verifies the connection separately, even after a successful shortcut.
struct CellularHandoff: Equatable {
    static let recoveryKey = "elsepin.cellular.checkData"
    enum Action: Equatable {
        case connect, restore

        var name: String {
            switch self {
            case .connect: return "Elsepin Cellular"
            case .restore: return "Elsepin Restore"
            }
        }
    }

    enum Outcome: Equatable {
        case success, cancelled, failed, expired
    }

    struct Context: Equatable {
        let pairing: UUID
        let workspace: UUID
        let generation: Int
        let address: String
    }

    static let lifetime: TimeInterval = 90
    let action: Action
    let context: Context
    let id = UUID()
    private let startedAt: TimeInterval
    private var callbackRoot: String { "shift://cellular/\(id.uuidString)/" }

    init(action: Action, context: Context, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.action = action
        self.context = context
        startedAt = now
    }

    var url: URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let name = action.name.addingPercentEncoding(withAllowedCharacters: allowed),
              let root = callbackRoot.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "shortcuts://x-callback-url/run-shortcut?name=\(name)"
            + "&x-success=\(root)success&x-cancel=\(root)cancel&x-error=\(root)error")
    }

    func expired(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard startedAt.isFinite, startedAt >= 0, now.isFinite, now >= startedAt else { return true }
        return now - startedAt >= Self.lifetime
    }

    func outcome(for url: URL, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Outcome? {
        guard url.baseURL == nil, url.fragment == nil else { return nil }
        // Match exactly what we issued. Ignore any output Shortcuts appended.
        let result: Outcome
        switch url.absoluteString.prefix(while: { $0 != "?" }) {
        case "\(callbackRoot)success": result = .success
        case "\(callbackRoot)cancel": result = .cancelled
        case "\(callbackRoot)error": result = .failed
        default: return nil
        }
        return expired(at: now) ? .expired : result
    }
}
