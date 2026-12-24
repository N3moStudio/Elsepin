import XCTest
@testable import SessionPresentation

final class ElsepinAppearanceTests: XCTestCase {
    func testIconCompletionReconcilesLateSystemReadAndTransientError() {
        let alternate = ElsepinIconSelection(design: .glacier)
        let primary = ElsepinIconSelection()
        XCTAssertTrue(alternate.changeSucceeded(reportedError: false, installedName: nil))
        XCTAssertTrue(alternate.changeSucceeded(reportedError: true, installedName: alternate.assetName))
        XCTAssertFalse(alternate.changeSucceeded(reportedError: true, installedName: nil))
        XCTAssertTrue(primary.changeSucceeded(reportedError: true, installedName: nil))
        XCTAssertFalse(primary.changeSucceeded(reportedError: true, installedName: alternate.assetName))
    }

    func testSystemAlertCanMakeAppInactiveWithoutEnteringBackground() {
        let choice = ElsepinIconSelection(design: .glacier)
        var change = ElsepinIconChange(choice: choice, started: 1)
        change.reportedError = false
        XCTAssertEqual(change.outcome(installedName: nil, active: false, now: 1.1), .waiting)
        XCTAssertEqual(change.outcome(installedName: choice.assetName, active: true, now: 1.2), .applied)
        XCTAssertEqual(change.outcome(installedName: nil, active: true, now: 3), .applied)
    }

    func testIconReconciliationHandlesAbsentCallbackAndTimeout() {
        for choice in ElsepinIconSelection.all {
            let previous = choice == .init() ? "AppIcon" : nil
            let change = ElsepinIconChange(choice: choice, started: 0)
            XCTAssertEqual(change.outcome(installedName: previous, active: true, now: 4), .waiting)
            XCTAssertEqual(change.outcome(installedName: choice.alternateName, active: true, now: 4.1), .applied)
            XCTAssertEqual(change.outcome(installedName: choice.alternateName, active: false, now: 6), .applied)
            XCTAssertEqual(change.outcome(installedName: previous, active: true, now: 6), .failed)
            XCTAssertEqual(change.outcome(installedName: previous, active: false, now: 6), .failed)
        }
    }

    func testTransientIconFailureWaitsForSpringBoard() {
        var change = ElsepinIconChange(choice: .init(), started: 0)
        change.reportedError = true
        XCTAssertEqual(change.outcome(installedName: "AppIcon", active: true, now: 0.1), .waiting)
        XCTAssertEqual(change.outcome(installedName: nil, active: true, now: 0.5), .applied)
        XCTAssertEqual(change.outcome(installedName: "AppIcon", active: true, now: 2), .failed)
    }

    func testEveryIconResolvesFromItsInstalledName() {
        XCTAssertEqual(ElsepinIconSelection.all.count, 13)
        XCTAssertEqual(Set(ElsepinIconSelection.all.map(\.assetName)).count, 13)
        XCTAssertEqual(ElsepinIconSelection.all.filter { $0.alternateName == nil }, [ElsepinIconSelection()])
        for choice in ElsepinIconSelection.all {
            XCTAssertEqual(ElsepinIconSelection.installed(named: choice.alternateName), choice)
        }
        XCTAssertNil(ElsepinIconSelection.installed(named: "unknown"))
    }
    func testChangingStyleAndIconRemainIndependentAcrossReloads() {
        let suite = "appearance-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("porcelain.dark", forKey: ElsepinAppearanceSelection.iconKey)
        for style in ElsepinVisualStyle.allCases {
            defaults.set(style.rawValue, forKey: ElsepinAppearanceSelection.styleKey)
            let value = ElsepinAppearanceSelection(defaults: defaults)
            XCTAssertEqual(value.style, style)
            XCTAssertEqual(value.icon, .init(design: .porcelain, finish: .dark))
        }
        for choice in ElsepinIconSelection.all {
            defaults.set(choice.id, forKey: ElsepinAppearanceSelection.iconKey)
            let value = ElsepinAppearanceSelection(defaults: defaults)
            XCTAssertEqual(value.icon, choice)
            XCTAssertEqual(value.style, ElsepinVisualStyle.allCases.last)
        }
    }
    func testMissingOrInvalidChoicesRecoverWithoutChangingOtherPreferences() {
        let suite = "appearance-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(3, forKey: "shift.connectionCheckSeconds")
        defaults.set("missing-style", forKey: ElsepinAppearanceSelection.styleKey)
        defaults.set("missing-icon", forKey: ElsepinAppearanceSelection.iconKey)
        XCTAssertEqual(ElsepinAppearanceSelection(defaults: defaults), ElsepinAppearanceSelection())
        XCTAssertEqual(defaults.integer(forKey: "shift.connectionCheckSeconds"), 3)
    }
    func testWidgetSnapshotPreservesMixedChoice() throws {
        for style in ElsepinVisualStyle.allCases {
            for icon in ElsepinIconSelection.all {
                let value = ElsepinAppearanceSelection(style: style, icon: icon)
                XCTAssertEqual(try JSONDecoder().decode(ElsepinAppearanceSelection.self, from: JSONEncoder().encode(value)), value)
            }
        }
    }
    func testExistingSelectionsRetainTheirStorageAndInstalledNames() {
        XCTAssertEqual(ElsepinAppearanceSelection.styleKey, "shift.visualStyle")
        XCTAssertEqual(ElsepinAppearanceSelection.iconKey, "shift.appIcon")
        XCTAssertEqual(ElsepinAppearanceSelection().style, .porcelain)
        XCTAssertEqual(ElsepinIconSelection().design, .prismJumpgate)
        let names = ["AppIcon", "AppIconGlacierDark", "AppIconGlacierTinted",
                     "AppIconAfterhours", "AppIconAfterhoursDark", "AppIconAfterhoursTinted",
                     "AppIconPorcelain", "AppIconPorcelainDark", "AppIconPorcelainTinted"]
        XCTAssertEqual(Array(ElsepinIconSelection.all.prefix(9)).map(\.assetName), names)
        XCTAssertEqual(Array(ElsepinVisualStyle.allCases.prefix(3)), [.glacier, .afterhours, .porcelain])
    }
    func testNewChoicesDoNotExposeUnbundledFinishCombinations() {
        XCTAssertEqual(ElsepinVisualStyle.allCases.count, 9)
        for design in ElsepinIconDesign.additions {
            XCTAssertEqual(design.finishes, [.standard])
            XCTAssertNil(ElsepinIconSelection.installed(named: "AppIcon" + design.assetStem + "Dark"))
            XCTAssertNil(ElsepinIconSelection.installed(named: "AppIcon" + design.assetStem + "Tinted"))
        }
    }
    func testOlderActivityStillDecodesAndUsesDefaultPalette() throws {
        let old = SessionSnapshot(phase: .active, startedAt: Date(timeIntervalSince1970: 100), lastConfirmedAt: nil,
                                  expiresAt: nil, place: nil, lowPower: false)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        object.removeValue(forKey: "visualStyle")
        object.removeValue(forKey: "iconDesign")
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.visualStyle)
        XCTAssertNil(decoded.iconDesign)
        XCTAssertEqual(ElsepinVisualStyle(storedValue: decoded.visualStyle), .porcelain)
        XCTAssertEqual(decoded.phase, .active)
    }
    func testSandIsAnOptionalLightThemeWithIndependentSurfaceAndIcon() throws {
        XCTAssertEqual(ElsepinVisualStyle.defaultStyle, .porcelain)
        let sand = try JSONDecoder().decode(ElsepinVisualStyle.self, from: Data(#""sand""#.utf8))
        XCTAssertEqual(sand, .sand)
        XCTAssertEqual(sand.defaultAppearance, "light")
        XCTAssertEqual(sand.hex(.accent, dark: false), 0x804A29)
        XCTAssertEqual(sand.hex(.canvas, dark: false), 0xF3EDE1)
        XCTAssertEqual(sand.hex(.surface, dark: false), 0xFFFCF6)
        XCTAssertEqual(ElsepinAppearanceSelection(style: sand).icon, ElsepinIconSelection())
    }

    func testTextAndActionsMeetContrastInEveryPalette() {
        for style in ElsepinVisualStyle.allCases {
            for dark in [false, true] {
                for background in [ElsepinVisualStyle.Ink.canvas, .surface] {
                    for foreground in [ElsepinVisualStyle.Ink.text, .muted, .accent, .secondary] {
                        XCTAssertGreaterThanOrEqual(contrast(style.hex(foreground, dark: dark), style.hex(background, dark: dark)), 4.5, "\(style) \(dark) \(foreground) on \(background)")
                    }
                }
                XCTAssertGreaterThanOrEqual(contrast(style.hex(.onAccent, dark: dark), style.hex(.accent, dark: dark)), 4.5)
            }
        }
    }
    private func contrast(_ a: Int, _ b: Int) -> Double {
        func luminance(_ hex: Int) -> Double {
            let channels: [Double] = [16, 8, 0].map { shift in
                let component: Int = (hex >> shift) & 255
                return Double(component) / 255.0
            }
            let rgb: [Double] = channels.map { component in
                if component <= 0.04045 { return component / 12.92 }
                return pow((component + 0.055) / 1.055, 2.4)
            }
            return rgb[0] * 0.2126 + rgb[1] * 0.7152 + rgb[2] * 0.0722
        }
        let x = luminance(a), y = luminance(b)
        return (max(x,y) + 0.05) / (min(x,y) + 0.05)
    }
}
