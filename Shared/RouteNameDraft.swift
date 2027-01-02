import Foundation

/// Capture the endpoints once when opening Save, never from a moving location.
/// Editing the field does not mutate the route or write to the library.
struct RouteNameDraft {
    let suggestion: String
    let existing: String?
    var input: String

    init(origin: String, destination: String, saved: String? = nil, explicit: String? = nil) {
        let retained = [saved, explicit].compactMap { $0.map(NameLimit.normalized) }.first { !$0.isEmpty }
        existing = retained
        input = retained ?? ""
        suggestion = Self.endpoints(origin, destination)
    }

    var placeholder: String { existing ?? suggestion }
    var value: String {
        let typed = NameLimit.normalized(input)
        return typed.isEmpty && existing == nil ? suggestion : typed
    }

    var canSave: Bool {
        value.count <= 120 && NameLimit.route.acceptsSave(value, replacing: existing)
    }

    static func display(destination: String, explicit: String?) -> String {
        let title = NameLimit.normalized(explicit ?? "")
        let finish = NameLimit.normalized(destination)
        return !title.isEmpty ? title : (finish.isEmpty ? "Destination" : finish)
    }

    private static func endpoints(_ origin: String, _ destination: String) -> String {
        func short(_ raw: String, fallback: String) -> String {
            let parts = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            let name = parts.split(separator: ",", maxSplits: 1).first.map { NameLimit.normalized(String($0)) } ?? ""
            return name.isEmpty ? fallback : name
        }
        let from = short(origin, fallback: "Start")
        let to = short(destination, fallback: "Destination")
        let arrow = " → "
        let room = NameLimit.route.maximumCharacters - arrow.count
        let first = min(from.count, max(room / 2, room - to.count))
        let last = room - first
        return NameLimit.normalized(String(from.prefix(first))) + arrow + NameLimit.normalized(String(to.prefix(last)))
    }
}
