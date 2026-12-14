import SwiftUI

/// One visible rule for pin, route and area names. The field is never shortened
/// while typing or pasting. The caption reports the count and turns to the
/// warning color only for a name the current rule will not save. An unchanged
/// older name over the cap stays valid and gets a neutral note.
struct NameLimitCaption: View {
    let text: String
    /// The stored name when this caption edits an existing item.
    var existing: String? = nil
    var limit: NameLimit = .pin
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = NameLimit.count(text)
        let overLimit = count > limit.maximumCharacters
        let keepsLegacyName = overLimit && limit.acceptsSave(text, replacing: existing)
        Group {
            if overLimit {
                if keepsLegacyName {
                    Text("This older name has \(count) characters and stays the same.")
                        .foregroundStyle(.secondary)
                } else if let message = limit.feedback(text) {
                    Text(message)
                        .foregroundStyle(ElsepinTheme.statusWarn)
                }
            } else if limit.nearLimit(text) {
                Text("\(count) / \(limit.maximumCharacters) characters")
                    .foregroundStyle(.secondary)
            }
        }
        .font(typeSize.isAccessibilitySize ? .footnote : .caption)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("name.limit")
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let count = NameLimit.count(text)
        if count > limit.maximumCharacters {
            if limit.acceptsSave(text, replacing: existing) {
                return "This older name has \(count) characters and stays the same."
            }
            return "Name is too long. \(count) of \(limit.maximumCharacters) characters."
        }
        return "\(count) of \(limit.maximumCharacters) characters."
    }
}
