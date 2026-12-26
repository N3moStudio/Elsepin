import Foundation

enum SimulatedLocationMarker: Equatable {
    case held, moving, lastKnown

    init(isSpoofing: Bool, hasJourney: Bool, joystickActive: Bool) {
        if !isSpoofing {
            self = .lastKnown
        } else {
            self = hasJourney || joystickActive ? .moving : .held
        }
    }

    // A disconnected hold or newly started joystick can still have the old
    // teleport pin. Keep deliberate previews and show the origin once clear.
    func replacesRetainedPin(_ pin: RoutePoint, simulated: RoutePoint?, isPreview: Bool,
                             joystickActive: Bool = false) -> Bool {
        guard self == .lastKnown || (self == .moving && joystickActive),
              !isPreview, let simulated else { return false }
        return pin.distance(to: simulated) < 1
    }

    func allowsCustomization(mapIsInteractive: Bool) -> Bool {
        self == .held && mapIsInteractive
    }
}

enum MapLocationSymbol: String, CaseIterable, Identifiable {
    case automatic, location, person, walking, star, car, suv, bus, bicycle

    enum Usage: String, Identifiable {
        var id: Self { self }
        case held = "locus.heldLocationSymbol"
        case moving = "locus.movingLocationSymbol"
    }
    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .location: return "Location arrow"
        case .person: return "Person"
        case .walking: return "Walking figure"
        case .star: return "Star"
        case .car: return "Car"
        case .suv: return "SUV"
        case .bus: return "Bus"
        case .bicycle: return "Bicycle"
        }
    }

    func icon(travelMode: TravelMode) -> String {
        switch self {
        case .automatic: return travelMode.icon
        case .location: return "location.fill"
        case .person: return "person.fill"
        case .walking: return "figure.walk"
        case .star: return "star.fill"
        case .car: return "car.fill"
        case .suv: return "suv.side.fill"
        case .bus: return "bus.fill"
        case .bicycle: return "bicycle"
        }
    }

    static func stored(_ usage: Usage, in defaults: UserDefaults) -> Self {
        defaults.string(forKey: usage.rawValue).flatMap(Self.init(rawValue:)) ?? .automatic
    }
}

enum PinAppearance {
    /// Reject invalid edits before the native text field displays them. Choosing
    /// another emoji replaces the current symbol instead of appending a second.
    static func applyingEmojiEdit(to current: String, range: NSRange, replacement: String) -> String? {
        guard let range = Range(range, in: current) else { return nil }
        if replacement.isEmpty { return range.isEmpty ? current : "" }
        let proposed = current.replacingCharacters(in: range, with: replacement)
        if isSingleEmoji(proposed) { return proposed }
        return isSingleEmoji(replacement) ? replacement : nil
    }

    /// A whole extended grapheme preserves flags, ZWJ families and skin tones.
    /// ASCII digits alone have the emoji property, but aren't emoji glyphs.
    static func isSingleEmoji(_ text: String) -> Bool {
        guard text.count == 1, text.unicodeScalars.count <= 32 else { return false }
        return text.unicodeScalars.contains { $0.properties.isEmojiPresentation } ||
            (text.unicodeScalars.contains { $0.properties.isEmoji } &&
             text.unicodeScalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 })
    }
}
