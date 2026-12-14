// Copyright (c) 2026 N3mo Studio
// SPDX-License-Identifier: MIT
import SwiftUI

extension InterfaceScale {
    func textSize(relativeTo system: DynamicTypeSize) -> DynamicTypeSize {
        guard !system.isAccessibilitySize else { return system }
        let sizes: [DynamicTypeSize] = [.xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge]
        guard let index = sizes.firstIndex(of: system) else { return system }
        // Standard keeps the one-step reduction used in earlier versions.
        let adjusted = index - 1 + rawValue - Self.standard.rawValue
        return sizes[min(max(adjusted, 0), sizes.count - 1)]
    }

    var extraTextSpacing: CGFloat {
        let legacySteps = Self.standard.rawValue - max(rawValue, Self.smallest.rawValue)
        return CGFloat(max(0, legacySteps - compactSteps)) * 2
    }

    func compactMetric(regular: CGFloat, compact: CGFloat, step: CGFloat = 1, textSize: DynamicTypeSize) -> CGFloat {
        guard usesCompactLayout, !textSize.isAccessibilitySize else { return regular }
        return max(0, compact - CGFloat(compactSteps) * step)
    }
}

private struct InterfaceScaleKey: EnvironmentKey {
    static let defaultValue = InterfaceScale.ultraCompact
}

private struct SystemDynamicTypeSizeKey: EnvironmentKey {
    static let defaultValue: DynamicTypeSize? = nil
}

extension EnvironmentValues {
    var interfaceScale: InterfaceScale {
        get { self[InterfaceScaleKey.self] }
        set { self[InterfaceScaleKey.self] = newValue }
    }

    var systemDynamicTypeSize: DynamicTypeSize? {
        get { self[SystemDynamicTypeSizeKey.self] }
        set { self[SystemDynamicTypeSizeKey.self] = newValue }
    }
}

/// Apply presentation without changing view identity: active touches, navigation,
/// route drafts and the native map must survive a theme change.
struct AppearancePresentation: ViewModifier {
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var systemSize

    func body(content: Content) -> some View {
        content.fontDesign(.rounded)
            .dynamicTypeSize(preferences.interfaceScale.textSize(relativeTo: systemSize))
            .environment(\.interfaceScale, preferences.interfaceScale)
            .environment(\.systemDynamicTypeSize, systemSize)
            .foregroundStyle(ElsepinPalette.color(.text, style: preferences.visualStyle))
    }
}
