import XCTest
@testable import SessionPresentation

final class RouteNameDraftTests: XCTestCase {
    func testFocusTypingEraseAndDiscardNeverChangeTheCapturedHint() {
        let original = RouteNameDraft(origin: " Columbus Circle, Manhattan ", destination: "Bow Bridge")
        var edit = original
        XCTAssertEqual(edit.input, "")
        XCTAssertEqual(edit.placeholder, "Columbus Circle → Bow Bridge")
        XCTAssertEqual(edit.value, edit.placeholder)
        edit.input = "  Bow Bridge walk  "
        XCTAssertEqual(edit.value, "Bow Bridge walk")
        for blank in ["", " \n\t"] {
            edit.input = blank
            XCTAssertEqual(edit.value, edit.suggestion)
            XCTAssertTrue(edit.canSave)
        }
        edit.input = "Discard"
        XCTAssertEqual(original.value, "Columbus Circle → Bow Bridge")
    }

    func testOnlyGeneratedLabelsAreShortenedAndBothEndsSurvive() {
        let family = "👨‍👩‍👧‍👧", accent = "e\u{301}"
        let generated = RouteNameDraft(origin: String(repeating: family, count: 99), destination: String(repeating: accent, count: 60))
        XCTAssertEqual(generated.value.count, 40)
        XCTAssertTrue(generated.value.hasPrefix(family))
        XCTAssertTrue(generated.value.hasSuffix(accent))
        XCTAssertEqual(RouteNameDraft(origin: "", destination: " ").value, "Start → Destination")
        XCTAssertEqual(RouteNameDraft(origin: "上野", destination: "上野").value, "上野 → 上野")
        XCTAssertEqual(RouteNameDraft.display(destination: "문", explicit: nil), "문")
        XCTAssertEqual(RouteNameDraft.display(destination: "문", explicit: "  ركوب  "), "ركوب")
    }

    func testImportSavedAndCustomRetainFullNamesAndOnlyNewEditsHaveFortyCharacterCap() {
        let long = String(repeating: "🏞️", count: 120)
        var imported = RouteNameDraft(origin: "A", destination: "B", explicit: long)
        XCTAssertEqual(imported.value, long)
        XCTAssertTrue(imported.canSave)
        imported.input = String(long.prefix(41))
        XCTAssertFalse(imported.canSave)
        imported.input = String(long.prefix(40))
        XCTAssertTrue(imported.canSave)
        imported.input = " "
        XCTAssertFalse(imported.canSave)
        let saved = RouteNameDraft(origin: "A", destination: "B", saved: long, explicit: "other")
        XCTAssertEqual(saved.value, long)
        XCTAssertTrue(saved.canSave)
        let beyond = RouteNameDraft(origin: "A", destination: "B", explicit: long + "C")
        XCTAssertFalse(beyond.canSave)
        XCTAssertEqual(beyond.input.count, 121)
    }
}
