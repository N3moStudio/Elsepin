/// Build 116 used this light wash behind map text. Native clear glass supplies
/// the edge reflections, with no second outline or opaque center.
enum MapGlassPolicy {
    static func surfaceOpacity(dark: Bool) -> Double { dark ? 0.25 : 0.22 }
}
