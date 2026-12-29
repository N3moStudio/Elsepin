#if os(iOS)
import AppIntents
import Foundation
import WidgetKit

// WidgetCenter resolves the same intent in the app and its extension.
// Both use only the opt-in snapshot, never the host's private library.
struct WidgetPinEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Saved location"
    static var defaultQuery = WidgetPinQuery()
    var id: String
    var title: String
    var subtitle: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }
    init(_ destination: WidgetPinDestination) {
        id = destination.id; title = destination.title; subtitle = destination.subtitle
    }
}

struct WidgetPinQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetPinEntity] {
        let library = WidgetLibrary.read()
        return identifiers.compactMap { library?.pinDestination(id: $0) }.map(WidgetPinEntity.init)
    }
    func suggestedEntities() async throws -> [WidgetPinEntity] {
        (WidgetLibrary.read()?.pinDestinations ?? []).map(WidgetPinEntity.init)
    }
    func entities(matching string: String) async throws -> [WidgetPinEntity] {
        (WidgetLibrary.read()?.pinDestinations ?? []).filter {
            $0.title.localizedCaseInsensitiveContains(string) || $0.subtitle.localizedCaseInsensitiveContains(string)
        }.map(WidgetPinEntity.init)
    }
}

enum WidgetThemeIntentValue: String, AppEnum {
    case settings, matchApp, porcelain, glacier, afterhours, sand, ion, ember, bloom, blueprint, titanium
    case lagoon, dusk, apricot
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Widget theme"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .settings: "Widget default", .matchApp: "Match app", .porcelain: "Porcelain", .glacier: "Glacier",
        .afterhours: "Afterhours", .sand: "Sand", .ion: "Ion", .ember: "Ember", .bloom: "Bloom",
        .blueprint: "Blueprint", .titanium: "Titanium", .lagoon: "Lagoon", .dusk: "Dusk", .apricot: "Apricot"
    ]
}

struct LocationWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Location shortcut"
    static var description = IntentDescription("Preview a place or route start. Medium widgets can also open the full route.")
    @Parameter(title: "Saved place or route start") var destination: WidgetPinEntity?
    @Parameter(title: "Theme", default: .settings) var theme: WidgetThemeIntentValue
    @Parameter(title: "Name only", default: false) var nameOnly: Bool

    static var parameterSummary: some ParameterSummary {
        Switch(.widgetFamily) {
            Case(.systemSmall) {
                Summary {
                    \.$destination
                    \.$theme
                    \.$nameOnly
                }
            }
            DefaultCase {
                Summary {
                    \.$destination
                    \.$theme
                }
            }
        }
    }
}
#endif
