import XCTest
@testable import SessionPresentation

final class ProgressMotionTests: XCTestCase {
    func testWelcomeMotionRespectsAccessibilityAndRemainingDragDistance() {
        for push in [false, true] {
            let duration = push ? 0.34 : 0.18
            XCTAssertEqual(DisplayEnergyPolicy.welcomeDuration(betweenQuestions: push, reduceMotion: false), duration)
            XCTAssertEqual(DisplayEnergyPolicy.welcomeDuration(betweenQuestions: push, reduceMotion: false, remaining: 0.5), duration / 2)
            XCTAssertNil(DisplayEnergyPolicy.welcomeDuration(betweenQuestions: push, reduceMotion: false, remaining: 0))
            XCTAssertNil(DisplayEnergyPolicy.welcomeDuration(betweenQuestions: push, reduceMotion: true))
        }
    }

    func testVisibleForegroundProgressCanAnimate() {
        XCTAssertFalse(ProgressMotion.isPaused(visible: true, active: true, reduceMotion: false, lowPower: false))
    }

    func testReduceMotionKeepsProgressStatic() {
        XCTAssertTrue(ProgressMotion.isPaused(visible: true, active: true, reduceMotion: true, lowPower: false))
    }

    func testLowPowerKeepsProgressStatic() {
        XCTAssertTrue(ProgressMotion.isPaused(visible: true, active: true, reduceMotion: false, lowPower: true))
    }

    func testBackgroundingAndDisappearancePauseUntilBothRecover() {
        XCTAssertTrue(ProgressMotion.isPaused(visible: true, active: false, reduceMotion: false, lowPower: false))
        XCTAssertTrue(ProgressMotion.isPaused(visible: false, active: true, reduceMotion: false, lowPower: false))
        XCTAssertTrue(ProgressMotion.isPaused(visible: false, active: false, reduceMotion: false, lowPower: false))
        XCTAssertFalse(ProgressMotion.isPaused(visible: true, active: true, reduceMotion: false, lowPower: false))
    }
}
