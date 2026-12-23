import SwiftUI

private struct ElsepinReducedResourcesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var elsepinReducedResources: Bool {
        get { self[ElsepinReducedResourcesKey.self] }
        set { self[ElsepinReducedResourcesKey.self] = newValue }
    }
}

/// OS pressure reduces discretionary visuals only. Never feed this value into
/// location command timing, connection recovery, route speed or Stop behavior.
struct ElsepinResourceUsage: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        content
    }
}
