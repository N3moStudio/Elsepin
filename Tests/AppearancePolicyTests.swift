import XCTest
@testable import SessionPresentation

final class AppearancePolicyTests: XCTestCase {
    func testIonStartsDarkWithClearGlassAndTheReferencePalette() {
        XCTAssertEqual(ElsepinVisualStyle.ion.defaultAppearance, "dark")
        XCTAssertEqual(AppearanceOverrides().material(for: .ion), .glass)
        XCTAssertEqual(ElsepinVisualStyle.ion.hex(.canvas, dark: true), 0x10170D)
        XCTAssertEqual(ElsepinVisualStyle.ion.hex(.surface, dark: true), 0x20291C)
        XCTAssertEqual(ElsepinVisualStyle.ion.hex(.accent, dark: true), 0xD7FF4F)
    }
    func testSurfaceOverrideSurvivesThemeChangesAndSerialization() throws {
        let chosen = AppearanceOverrides(material: .glass)
        let restored = try JSONDecoder().decode(AppearanceOverrides.self, from: JSONEncoder().encode(chosen))
        for style in ElsepinVisualStyle.allCases {
            XCTAssertEqual(restored.material(for: style), .glass)
        }
    }
    func testFontAndTextSizeAreFixedForEveryTheme() {
        XCTAssertEqual(AppearanceFixed.font, .rounded)
        XCTAssertEqual(AppearanceFixed.textSize, .compact)
    }
    func testOlderOverridesWithFontAndTextSizeStillDecode() throws {
        let legacy = Data(#"{"material":"glass","font":"serif","textSize":"large"}"#.utf8)
        let decoded = try JSONDecoder().decode(AppearanceOverrides.self, from: legacy)
        XCTAssertEqual(decoded, AppearanceOverrides(material: .glass))
    }
    func testFreshAppearanceUsesPorcelainWithLiquidGlass() {
        XCTAssertEqual(ElsepinAppearanceSelection().style, .porcelain)
        XCTAssertEqual(AppearanceOverrides().material, .glass)
        XCTAssertEqual(ElsepinAppearanceSelection().style.defaultAppearance, "light")
    }
    func testOnlyConcreteSurfacesAreOfferedInOrder() {
        XCTAssertEqual(AppearanceMaterial.allCases, [.solid, .glass])
    }
    func testLegacyThemeSurfaceMigratesAndExportsAsSolid() throws {
        let legacy = Data(#"{"material":"theme","font":"serif","textSize":"large"}"#.utf8)
        let restored = try JSONDecoder().decode(AppearanceOverrides.self, from: legacy)
        XCTAssertEqual(restored.material, .solid)
        for style in ElsepinVisualStyle.allCases {
            XCTAssertEqual(restored.material(for: style), .solid)
        }
        let encoded = try JSONEncoder().encode(restored)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(object["material"] as? String, "solid")
    }
    func testUnknownSurfaceIsRejectedAndExplicitChoicesRoundTrip() throws {
        XCTAssertThrowsError(try JSONDecoder().decode(AppearanceMaterial.self, from: Data(#""unknown""#.utf8)))
        for material in AppearanceMaterial.allCases {
            XCTAssertEqual(try JSONDecoder().decode(AppearanceMaterial.self, from: JSONEncoder().encode(material)), material)
        }
    }
    func testRetiredAbyssThemeLoadsAsBloom() throws {
        XCTAssertEqual(ElsepinVisualStyle(storedValue: "abyss"), .bloom)
        XCTAssertEqual(try JSONDecoder().decode(ElsepinVisualStyle.self, from: Data("\"abyss\"".utf8)), .bloom)
        XCTAssertThrowsError(try JSONDecoder().decode(ElsepinVisualStyle.self, from: Data("\"unknown\"".utf8)))
        XCTAssertNil(ElsepinVisualStyle.allCases.first { $0.rawValue == "abyss" })
    }
    func testResetIncludesOverridesWithoutClearingNetworkBackoff() {
        XCTAssertTrue(AppResetRules.settingKeys.contains(AppearanceOverrides.defaultsKey))
        XCTAssertFalse(AppResetRules.settingKeys.contains("shift.updates.stable.v1"))
    }
    func testMapGlassUsesLightReadabilityTint() {
        XCTAssertEqual(MapGlassPolicy.surfaceOpacity(dark: true), 0.25)
        XCTAssertEqual(MapGlassPolicy.surfaceOpacity(dark: false), 0.22)
    }

    func testGlassMapBranchNoLongerPaintsAnOpaqueCenter() throws {
        // Guard the source rule the pixels depend on: the map-label/control
        // branch must not fill its center with the theme surface again.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let theme = try String(contentsOf: root.appendingPathComponent("Elsepin/Support/Theme.swift"), encoding: .utf8)
        let start = try XCTUnwrap(theme.range(of: "style == .mapLabel || style == .mapControl"))
        let end = try XCTUnwrap(theme.range(of: "} else {", range: start.upperBound..<theme.endIndex))
        let branch = theme[start.lowerBound..<end.lowerBound]
        XCTAssertFalse(branch.contains("fill(themeSurface)"))
        XCTAssertTrue(branch.contains("MapGlassPolicy.surfaceOpacity"))
        XCTAssertFalse(branch.contains(".stroke("))
        XCTAssertTrue(branch.contains("glassEffect(glass"))
        XCTAssertTrue(theme.contains("var g: Glass = .clear"))
    }

    func testNewAppearanceFieldsAreOptionalInOldBackups() throws {
        var old = BackupPreferences(usualSpeeds: [:], glassPanel: true, appearance: "system",
                                   smoothMovement: true, preferWalkingPaths: false, shortcuts: PanelShortcut.normalized([]))
        XCTAssertTrue(old.isValid)
        let data = try JSONEncoder().encode(old)
        let decoded = try JSONDecoder().decode(BackupPreferences.self, from: data)
        XCTAssertNil(decoded.visualStyle)
        XCTAssertNil(decoded.material)
        var incoming = old
        incoming.visualStyle = .ion; incoming.material = .solid
        try BackupSettingKey.material.applying(from: incoming, to: &old)
        XCTAssertEqual(old.material, .solid)
        try BackupSettingKey.visualStyle.applying(from: incoming, to: &old)
        XCTAssertEqual(old.visualStyle, .ion)
        XCTAssertNil(old.textSize)
    }
    func testFontAndTextSizeAreNoLongerUserSettings() {
        XCTAssertFalse(BackupSettingKey.allCases.map(\.rawValue).contains("appearance"))
        XCTAssertFalse(BackupSettingKey.allCases.map(\.rawValue).contains("font"))
        XCTAssertFalse(BackupSettingKey.allCases.map(\.rawValue).contains("textSize"))
    }
}
