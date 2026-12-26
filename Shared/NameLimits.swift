import Foundation

/// User-facing limits for names that people create or explicitly rename.
///
/// It counts Swift `Character` values, so a family emoji, a flag, a skin-tone
/// sequence and a combined accent each count once. Input is trimmed on save.
/// Nothing here shortens a grapheme: over-limit input is reported, never saved
/// in a clipped form.
///
/// Stored-data compatibility is separate and wider (120 characters in the
/// backup, area and trip readers). A legacy name over the new cap stays valid
/// until its owner explicitly replaces it.
enum NameLimit {
    case pin, route, stop, area

    var maximumCharacters: Int { self == .route ? 40 : 30 }

    /// Only for names suggested by the app. Never trim the user's edits or stored data.
    func suggestion(_ text: String) -> String {
        let original = Self.normalized(text)
        guard original.count > maximumCharacters else { return original }
        let prefix = original.prefix(maximumCharacters)
        if let space = prefix.lastIndex(of: " "), prefix[..<space].count >= maximumCharacters / 2 {
            return String(prefix[..<space])
        }
        return String(prefix)
    }

    /// Resolve a collision only while prefilling a new name. People can still
    /// pick any valid name themselves, including one used by another trip.
    func suggestion(_ text: String, avoiding names: [String], preservingExplicitName: Bool = false) -> String {
        // Preserve the editable text. The new-name limit still applies at Save.
        if preservingExplicitName { return Self.normalized(text) }
        let base = suggestion(text)
        let used = Set(names.map { Self.normalized($0).lowercased() })
        guard !base.isEmpty, used.contains(base.lowercased()) else { return base }
        var number = 2
        while true {
            let suffix = " (\(number))"
            let stem = base.prefix(maximumCharacters - suffix.count)
            let candidate = Self.normalized(String(stem)) + suffix
            if !used.contains(candidate.lowercased()) { return candidate }
            number += 1
        }
    }

    func nearLimit(_ text: String) -> Bool {
        Self.count(text) > maximumCharacters - 5
    }

    func countHint(_ text: String) -> String? {
        nearLimit(text) ? "\(counter(text)) characters" : nil
    }

    enum Verdict: Equatable {
        case empty
        case accepted(count: Int)
        case tooLong(count: Int)

        var isAccepted: Bool {
            if case .accepted = self { return true }
            return false
        }
        var isTooLong: Bool {
            if case .tooLong = self { return true }
            return false
        }
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func count(_ text: String) -> Int {
        normalized(text).count
    }

    func check(_ text: String) -> Verdict {
        let value = Self.normalized(text)
        guard !value.isEmpty else { return .empty }
        return value.count <= maximumCharacters
            ? .accepted(count: value.count)
            : .tooLong(count: value.count)
    }

    /// New names must be non-empty and within the cap.
    func acceptsNewName(_ text: String) -> Bool {
        check(text).isAccepted
    }

    /// An unchanged legacy name is allowed in full. An explicit replacement
    /// must satisfy the current cap.
    func acceptsSave(_ text: String, replacing existing: String?) -> Bool {
        let value = Self.normalized(text)
        guard !value.isEmpty else { return false }
        if let existing, value == Self.normalized(existing) { return true }
        return value.count <= maximumCharacters
    }

    /// Nil when the current text has no length problem.
    func feedback(_ text: String) -> String? {
        let value = Self.normalized(text)
        guard value.count > maximumCharacters else { return nil }
        return "Use up to \(maximumCharacters) characters. This name has \(value.count)."
    }

    /// Help copy for a field or alert. Nil when the text is accepted, including
    /// an unchanged older name over the cap, or when it is blank.
    func blockingFeedback(_ text: String, replacing existing: String?) -> String? {
        acceptsSave(text, replacing: existing) ? nil : feedback(text)
    }

    func counter(_ text: String) -> String {
        "\(Self.count(text)) / \(maximumCharacters)"
    }

    var tooLongMessage: String { "Use up to \(maximumCharacters) characters for this name." }
}
