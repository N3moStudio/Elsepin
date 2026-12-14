import Foundation

enum SigningCheckReceipt {
    static let purpose = "provider-signing-check-v1"
    static let bundleSuffix = ".tunnelcheck"

    // The payload must match a fresh attempt, even across a force-quit.
    static var url: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.n3mostudio.shift"
        )?.appendingPathComponent("vpn-signing-check.receipt")
    }
}
