import Foundation
import XCTest
@testable import SessionPresentation

final class StopFilmPlaybackTests: XCTestCase {
    private func workspace() -> UserDefaults {
        let name = "film-\(UUID())"
        let store = UserDefaults(suiteName: name)!
        addTeardownBlock { store.removePersistentDomain(forName: name) }
        return store
    }

    func testCompletionUnlocksOnlyLaterViewingsInTheSameWorkspace() {
        let store = workspace()
        let first = StopFilmPlayback(defaults: store)
        XCTAssertFalse(first.canSkip)
        first.reachedEnd(at: 15, duration: 15, visible: true)
        XCTAssertFalse(first.canSkip)
        XCTAssertTrue(StopFilmPlayback(defaults: store).canSkip)
        XCTAssertFalse(StopFilmPlayback(defaults: workspace()).canSkip)
    }

    func testInterruptedInvalidAndHiddenPlaybackDoNotCount() {
        let store = workspace()
        let first = StopFilmPlayback(defaults: store)
        first.reachedEnd(at: 15, duration: 15, visible: false)
        first.reachedEnd(at: 14, duration: 15, visible: true)
        first.reachedEnd(at: .nan, duration: 15, visible: true)
        first.reachedEnd(at: 0, duration: 0, visible: true)
        XCTAssertFalse(StopFilmPlayback(defaults: store).canSkip)
    }

    func testStallTimeoutUsesForegroundProgressAndDoesNotUnlockSkip() {
        let store = workspace()
        var film = StopFilmPlayback(defaults: store)
        XCTAssertFalse(film.stalled(at: 0, uptime: 0, playing: true))
        XCTAssertFalse(film.stalled(at: 2, uptime: 3, playing: true))
        XCTAssertFalse(film.stalled(at: 2, uptime: 6, playing: true))
        XCTAssertFalse(film.stalled(at: 2, uptime: 7, playing: false))
        XCTAssertFalse(film.stalled(at: 2, uptime: 54, playing: true))
        XCTAssertTrue(film.stalled(at: 2, uptime: 58, playing: true))
        XCTAssertFalse(StopFilmPlayback(defaults: store).canSkip)
    }
}
