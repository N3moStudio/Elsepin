import Foundation

enum SavedPlaceSymbol: String, CaseIterable, Identifiable {
    case pin = "mappin", home = "house.fill", school = "graduationcap.fill"
    case work = "briefcase.fill", gym = "dumbbell.fill", cafe = "cup.and.saucer.fill"
    case park = "leaf.fill", shop = "bag.fill", people = "person.2.fill", star = "star.fill"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pin: return "Pin"; case .home: return "Home"; case .school: return "School"
        case .work: return "Work"; case .gym: return "Gym"; case .cafe: return "Cafe"
        case .park: return "Park"; case .shop: return "Shop"; case .people: return "People"; case .star: return "Star"
        }
    }
}

enum SavedPlaceTint: String, CaseIterable, Identifiable {
    case mint, blue, purple, pink, orange, red
    var id: String { rawValue }
    var title: String { self == .mint ? "Follow theme" : rawValue.capitalized }
}

/// Search only local setting names and aliases. No user data or network requests.
enum SettingsDestination: String, CaseIterable, Identifiable {
    case minimizeMap, sessionSafety, safetyNotice, tutorial
    case connection, appearance, activity, notifications, privacy, speeds, shortcuts
    case updates, widgets, recovery, demo, remoteFindMy, report, diagnostics, about, backup
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sessionSafety: return "Session safety"
        case .safetyNotice: return "Safety notice"
        case .tutorial: return "Replay tutorial"
        case .minimizeMap: return "Minimize UI"
        case .updates: return "Software updates"
        case .connection: return "Connection"; case .appearance: return "Appearance"
        case .activity: return "Live Activities"; case .notifications: return "Notifications"
        case .privacy: return "Privacy & history"; case .speeds: return "Route defaults"
        case .shortcuts: return "Panel shortcuts"; case .widgets: return "Home Screen widgets"
        case .recovery: return "Trip recovery"; case .demo: return "Dev Mode"
        case .remoteFindMy: return "Find My & Life360"; case .report: return "Report a problem"
        case .diagnostics: return "Diagnostics"; case .about: return "About Elsepin"; case .backup: return "Import & export"
        }
    }
    var symbol: String {
        switch self {
        case .sessionSafety: return "timer"
        case .safetyNotice: return "shield"
        case .tutorial: return "questionmark.circle"
        case .minimizeMap: return "rectangle.compress.vertical"
        case .updates: return "arrow.down.circle"
        case .connection: return "antenna.radiowaves.left.and.right"; case .appearance: return "circle.lefthalf.filled"
        case .activity: return "platter.filled.top.iphone"; case .notifications: return "bell"
        case .privacy: return "hand.raised"; case .speeds: return "speedometer"
        case .shortcuts: return "slider.horizontal.3"; case .widgets: return "square.grid.2x2"
        case .recovery: return "arrow.counterclockwise"; case .demo: return "hammer"
        case .remoteFindMy: return "icloud"; case .report: return "doc.text.magnifyingglass"
        case .diagnostics: return "waveform.path.ecg"; case .about: return "info.circle"; case .backup: return "externaldrive"
        }
    }
    private var aliases: String {
        switch self {
        case .sessionSafety: return "auto stop auto-stop limits check in check-in reminders timeout"
        case .safetyNotice: return "session emergency 911 terms of service agreement risks guidance"
        case .tutorial: return "tour spotlight map guide onboarding help"
        case .minimizeMap: return "minimal hide display map layout controls quiet presets"
        case .updates: return "check force manual software update updates latest release version download"
        case .connection: return "wifi wi-fi vpn wireguard localdevvpn pair pairing tunnel retry reconnect connection lost check clear doctor setup checklist signing extensions"
        case .appearance: return "text size interface layout scale spacing density smaller larger typography material frosted solid opaque transparency liquid glass panel theme light dark system style glacier afterhours porcelain ion ember bloom blueprint titanium prism jumpgate switchpath icon icons logo tinted"
        case .activity: return "lock screen lockscreen dynamic island hide location name progress timer"
        case .notifications: return "alert alerts warning warnings reminders sound"
        case .privacy: return "face id passcode app lock switcher contents recent locations trip history completed retention reset restore defaults wipe erase delete data"
        case .speeds: return "walk walking run running bike bicycle ebike e-bike car driving mph km/h kmh kilometers miles units speed"
        case .shortcuts: return "bottom menu buttons controls"
        case .widgets: return "home screen shortcuts favorite favorites saved places routes my widgets repair tile layouts"
        case .recovery: return "recover restore interrupted route session safety guidance trip"
        case .demo: return "demo data dataset testing"
        case .remoteFindMy: return "remote find my apple icloud cloud helper server login findmy life360 life 360 cron uptime companion computer checks verification"
        case .report: return "bug bugs issue issues feedback diagnostics"
        case .diagnostics: return "developer dev log logs timeline recording diagnostics export"
        case .about: return "version build license credits n3mo nemo software update updates official release releases github"
        case .backup: return "back up backup backups restore files transfer data export import settings routes areas places widgets layouts review select gpx pairing helper"
        }
    }
    // Only fixed titles and aliases use this directory. Search text stays local to each call.
    private static let directory = allCases.map { (item: $0, words: words($0.title + " " + $0.aliases)) }

    static func results(for query: String) -> [Self] {
        let terms = words(query)
        guard !terms.isEmpty else { return [] }
        // Treat App Group as a phrase. “App” alone should keep its existing results.
        let appGroup = terms.contains("app") && terms.contains { "groups".hasPrefix($0) }
        return directory.compactMap { entry in
            let labels = appGroup && entry.item == .connection ? entry.words + ["app", "groups"] : entry.words
            return matches(terms, in: labels) ? entry.item : nil
        }
    }

    static func matches(_ query: String, in labels: String) -> Bool {
        let terms = words(query)
        return !terms.isEmpty && matches(terms, in: words(labels))
    }

    private static func matches(_ terms: [Substring], in words: [Substring]) -> Bool {
        terms.allSatisfy { term in words.contains { $0.hasPrefix(term) } }
    }

    private static func words(_ text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace)
    }
}

/// Direct controls stay usable in the search results, with no detail screen.
enum MovementSettingSearch {
    static func undo(_ query: String) -> Bool {
        SettingsDestination.matches(query, in: "Session safety recovery guidance teleport undo return window timer time duration seconds")
    }
    static func power(_ query: String) -> Bool {
        SettingsDestination.matches(query, in: "Map movement low power mode battery energy saver saving")
    }
}
