import Foundation

/// A failed XCTest predicate snapshots the entire moving map. That can exhaust
/// the wait before the next reading. Poll the requested property only and use
/// the same snapshot for the assertion and its failure message. Never tap twice.
func routeControlReadback(timeout: TimeInterval, read: () -> String,
                          until matches: (String) -> Bool) -> String {
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    var sample = read()
    while !matches(sample) && ProcessInfo.processInfo.systemUptime < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        sample = read()
    }
    return sample
}
