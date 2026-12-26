import XCTest
@testable import SessionPresentation

final class NameLimitTests: XCTestCase {
    func testNewRouteSuggestionsAvoidExistingNamesWithoutRenamingAnEdit() {
        let limit = NameLimit.route
        let names = [" Park ", "PARK (2)", "Park (4)"]
        XCTAssertEqual(limit.suggestion("Park", avoiding: names), "Park (3)")
        XCTAssertEqual(limit.suggestion("Lake", avoiding: names), "Lake")
        XCTAssertEqual(limit.suggestion("", avoiding: names), "")
        XCTAssertTrue(limit.acceptsSave("Park", replacing: "Park"))
        XCTAssertTrue(limit.acceptsNewName("Park"))
    }

    func testRouteSuggestionsReserveRoomForTheSuffixAfterShortening() {
        let limit = NameLimit.route
        let long = String(repeating: "👩‍👩‍👦", count: 45)
        let shortened = limit.suggestion(long)
        let names = [shortened] + (2...9).map { String(shortened.prefix(36)) + " (\($0))" }
        let candidate = limit.suggestion(long, avoiding: names)
        XCTAssertEqual(candidate, String(shortened.prefix(35)) + " (10)")
        XCTAssertEqual(candidate.count, 40)
        XCTAssertFalse(names.contains(candidate))
    }

    func testEachNameLimitAndLateCounter() {
        for kind in [NameLimit.pin, .route, .stop, .area] {
            let size = kind == .route ? 40 : 30
            let name = String(repeating: "🌲", count: size)
            XCTAssertEqual(kind.suggestion(name + "!"), name)
            XCTAssertTrue(kind.acceptsNewName(name))
            XCTAssertFalse(kind.acceptsNewName(name + "!"))
            XCTAssertFalse(kind.nearLimit(String(name.dropLast(5))))
            XCTAssertTrue(kind.nearLimit(String(name.dropLast(4))))
            XCTAssertTrue(kind.acceptsSave(name + "!", replacing: name + "!"))
        }
    }

    func testBoundaryAcceptsBelowAndAtTheCapAndRejectsOneOver() {
        let below = String(repeating: "a", count: NameLimit.pin.maximumCharacters - 1)
        let at = String(repeating: "a", count: NameLimit.pin.maximumCharacters)
        let above = String(repeating: "a", count: NameLimit.pin.maximumCharacters + 1)
        XCTAssertEqual(NameLimit.pin.check(below), .accepted(count: NameLimit.pin.maximumCharacters - 1))
        XCTAssertEqual(NameLimit.pin.check(at), .accepted(count: NameLimit.pin.maximumCharacters))
        XCTAssertEqual(NameLimit.pin.check(above), .tooLong(count: NameLimit.pin.maximumCharacters + 1))
        XCTAssertTrue(NameLimit.pin.acceptsNewName(below))
        XCTAssertTrue(NameLimit.pin.acceptsNewName(at))
        XCTAssertFalse(NameLimit.pin.acceptsNewName(above))
    }

    func testWhitespaceIsTrimmedBeforeCountAndSave() {
        let inner = String(repeating: "b", count: NameLimit.pin.maximumCharacters)
        let padded = "  \n\(inner)\t "
        XCTAssertEqual(NameLimit.count(padded), NameLimit.pin.maximumCharacters)
        XCTAssertTrue(NameLimit.pin.acceptsNewName(padded))
        XCTAssertEqual(NameLimit.normalized(padded), inner)
        XCTAssertEqual(NameLimit.pin.check(" \n "), .empty)
        XCTAssertNil(NameLimit.pin.feedback(" \n "))
        XCTAssertEqual(NameLimit.pin.counter("  Cafe  "), "4 / 30")
    }

    func testPastedOverLimitTextIsReportedNotShortened() {
        let pasted = String(repeating: "Street ", count: 12)
        XCTAssertGreaterThan(NameLimit.normalized(pasted).count, NameLimit.pin.maximumCharacters)
        XCTAssertFalse(NameLimit.pin.acceptsNewName(pasted))
        let message = NameLimit.pin.feedback(pasted)
        XCTAssertEqual(message, "Use up to 30 characters. This name has \(NameLimit.normalized(pasted).count).")
        // The policy never returns a clipped value.
        XCTAssertEqual(NameLimit.normalized(pasted).count, pasted.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    func testEmojiAndComposedUnicodeCountAsSingleCharacters() {
        let samples = ["👨‍👩‍👧‍👦", "🇯🇵", "👋🏽", "e\u{301}", "🏞️"]
        for sample in samples {
            XCTAssertEqual(sample.count, 1, sample)
            let name = String(repeating: sample, count: NameLimit.pin.maximumCharacters)
            XCTAssertEqual(NameLimit.pin.check(name), .accepted(count: NameLimit.pin.maximumCharacters), sample)
            XCTAssertEqual(NameLimit.pin.check(name + sample),
                           .tooLong(count: NameLimit.pin.maximumCharacters + 1), sample)
        }
        // A naive UTF-16 or Unicode-scalar count would reject these earlier.
        XCTAssertGreaterThan("👨‍👩‍👧‍👦".utf16.count, 1)
    }

    func testUnchangedLegacyNameStaysValidButAReplacementMustMeetTheCap() {
        let legacy = String(repeating: "🏡", count: 100)
        XCTAssertFalse(NameLimit.pin.acceptsNewName(legacy))
        XCTAssertTrue(NameLimit.pin.acceptsSave(legacy, replacing: legacy))
        XCTAssertTrue(NameLimit.pin.acceptsSave("  \(legacy)  ", replacing: legacy))
        XCTAssertFalse(NameLimit.pin.acceptsSave(legacy, replacing: "Short name"))
        XCTAssertFalse(NameLimit.pin.acceptsSave(legacy, replacing: nil))
        XCTAssertFalse(NameLimit.pin.acceptsSave("   ", replacing: legacy))
        XCTAssertTrue(NameLimit.pin.acceptsSave("Short name", replacing: legacy))
    }

    func testBlockingFeedbackStaysQuietForAValidLegacyNameAndBlankText() {
        let legacy = String(repeating: "x", count: NameLimit.pin.maximumCharacters + 10)
        XCTAssertNil(NameLimit.pin.blockingFeedback(legacy, replacing: legacy))
        XCTAssertNil(NameLimit.pin.blockingFeedback(" \n ", replacing: legacy))
        XCTAssertEqual(NameLimit.pin.blockingFeedback(legacy, replacing: nil), NameLimit.pin.feedback(legacy))
        XCTAssertEqual(NameLimit.pin.blockingFeedback(legacy, replacing: "Short"), NameLimit.pin.feedback(legacy))
        XCTAssertNil(NameLimit.pin.blockingFeedback("Short", replacing: legacy))
    }
}
