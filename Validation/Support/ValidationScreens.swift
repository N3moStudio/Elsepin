#if !ELSEPIN_UI_TESTING || !targetEnvironment(simulator)
#error("Screen traces are for the disposable simulator app only")
#endif
import Foundation

enum ValidationScreens {
    /// Never store the title. It may contain a user-supplied route or place.
    static func record(source: String, line: Int) {
        guard ValidationFixture.enabled else { return }
        let directory = URL.cachesDirectory.appending(path: "ValidationScreens", directoryHint: .isDirectory)
        let file = (source as NSString).lastPathComponent
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: directory.appending(path: "\(file)-\(line)"), options: .atomic)
        } catch {
            assertionFailure("Failed to record screen appearance")
        }
    }
}
