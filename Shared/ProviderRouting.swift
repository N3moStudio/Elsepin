import Foundation

/// The verified regular choice survives a temporary Cellular session. Keep a
/// separate provider for reopening a pending Stop, never a location or key.
/// Native queues read this state too, so publish each transition under one lock.
final class ProviderRouting: @unchecked Sendable {
    static let recoveryKey = "elsepin.connection.recoveryProvider"
    private let defaults: UserDefaults
    private let lock = NSLock()
    private let fallback: DevelopmentProvider
    private var temporary: DevelopmentProvider?
    private var recovery: DevelopmentProvider?
    private var generation = UUID()

    init(defaults: UserDefaults, supportsBuiltIn: Bool, needsRecovery: Bool) {
        self.defaults = defaults
        fallback = supportsBuiltIn ? .builtIn : .localDevVPN
        if needsRecovery {
            recovery = defaults.string(forKey: Self.recoveryKey).flatMap(DevelopmentProvider.init(rawValue:))
        } else {
            defaults.removeObject(forKey: Self.recoveryKey)
        }
    }

    // Older installations stored a selection, not proof of verification. It
    // remains the starting choice. No persisted choice implies verified status.
    private var stored: DevelopmentProvider {
        defaults.string(forKey: DevelopmentProvider.selectionKey)
            .flatMap(DevelopmentProvider.init(rawValue:)) ?? fallback
    }
    var regular: DevelopmentProvider { lock.withLock { stored } }
    var active: DevelopmentProvider { lock.withLock { recovery ?? temporary ?? stored } }
    var revision: UUID { lock.withLock { generation } }

    @discardableResult func select(_ provider: DevelopmentProvider) -> Bool {
        lock.withLock {
            guard recovery == nil, provider != .directWiFi else { return false }
            generation = UUID()
            temporary = provider
            return true
        }
    }

    @discardableResult func verifyRegular(_ provider: DevelopmentProvider, revision: UUID) -> Bool {
        lock.withLock {
            guard recovery == nil, revision == generation, (temporary ?? stored) == provider else { return false }
            defaults.set(provider.rawValue, forKey: DevelopmentProvider.selectionKey)
            temporary = nil
            generation = UUID()
            return true
        }
    }

    func captureForRecovery(_ original: DevelopmentProvider? = nil) {
        lock.withLock {
            guard recovery == nil else { return }
            let active = original ?? temporary ?? stored
            recovery = active
            defaults.set(active.rawValue, forKey: Self.recoveryKey)
            defaults.synchronize()
            generation = UUID()
        }
    }

    func finishRecovery() {
        lock.withLock {
            temporary = nil
            recovery = nil
            defaults.removeObject(forKey: Self.recoveryKey)
            generation = UUID()
        }
    }

    func cancelSelection(revision: UUID) {
        lock.withLock {
            guard revision == generation, recovery == nil else { return }
            temporary = nil
            generation = UUID()
        }
    }
}
