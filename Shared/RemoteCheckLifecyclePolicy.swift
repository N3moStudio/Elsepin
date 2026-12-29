import Foundation

enum RemoteCheckLifecyclePolicy {
    /// Idle refreshLifecycle calls are common after every confirmed location
    /// write. They must not repeatedly cancel notifications or clear state.
    static func needsTeardown(monitoring: Bool, hasTask: Bool, hasResponse: Bool,
                              hasNetwork: Bool, checking: Bool) -> Bool {
        monitoring || hasTask || hasResponse || hasNetwork || checking
    }
}

/// A manual check owns a fresh client, even when the saved helper link is
/// unchanged. Cancel can release the slot before the old callback returns.
struct HelperConnectionTest<Client: AnyObject> {
    private var client: Client?
    var running: Bool { client != nil }

    mutating func begin(_ makeClient: @autoclosure () -> Client) -> Client? {
        guard client == nil else { return nil }
        client = makeClient()
        return client
    }

    func owns(_ candidate: Client) -> Bool { client === candidate }

    mutating func finish(_ candidate: Client) {
        if owns(candidate) { client = nil }
    }

    mutating func cancel() -> Client? {
        defer { client = nil }
        return client
    }
}
