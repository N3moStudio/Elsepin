#if ELSEPIN_UI_TESTING
import SwiftUI
import WidgetKit

/// Only in the validation host. Both sizes below run the real SavedWidgetCard.
struct ValidationWidgetMatrix: View {
    @State private var index = 0
    private struct Example {
        var widget: SavedWidget
        var choices: [WidgetLibraryItem]
        var kinds: String
    }

    private static let examples: [Example] = {
        let pins = ["Oak Terrace", "East Gate", "Cedar Point", "Museum entrance"]
        let routes = ["Riverside Walk", "Garden loop", "Terrace to the lake", "Lakeside path"]
        let colors: [HomeWidgetTheme] = [.dusk, .lagoon, .apricot, .porcelain]
        var cases: [Example] = []
        for count in 1...4 {
            for layout in WidgetArrangement.options(for: count) {
                for mask in 0..<(1 << count) {
                    var preset = SavedWidget(name: "Weekend", theme: colors[cases.count % colors.count])
                    var items: [WidgetLibraryItem] = []
                    var kinds = ""
                    for position in 0..<count {
                        let route = mask & (1 << position) != 0
                        let item = WidgetLibraryItem(id: UUID(), title: route ? routes[position] : pins[position],
                                                     kind: route ? "trip" : "place")
                        items.append(item)
                        preset.append(item)
                        kinds += route ? "R" : "P"
                    }
                    preset.arrange(layout)
                    cases.append(Example(widget: preset, choices: items, kinds: kinds))
                }
            }
        }
        return cases
    }()

    private static let palette: [Example] = {
        guard let mixed = examples.first(where: { $0.widget.arrangement == .right && $0.kinds == "PRR" }) else {
            preconditionFailure("Expected a three-item theme preview")
        }
        return HomeWidgetTheme.allCases.map { theme in
            var copy = mixed
            copy.widget.theme = theme
            return copy
        }
    }()

    var body: some View {
        let themes = ValidationFixture.scenario == "widget-theme-matrix"
        let count = themes ? HomeWidgetTheme.allCases.count : Self.examples.count
        let example = themes ? Self.palette[index] : Self.examples[index]
        let caption = themes ? example.widget.theme.title : "\(example.widget.arrangement.title) · \(example.kinds)"
        VStack(spacing: 12) {
            Text("\(index + 1) / \(count) · \(caption)")
                .font(.headline).padding(.top, 26).accessibilityIdentifier("matrix.\(index)")
            SavedWidgetPreview(widget: example.widget, choices: example.choices, style: .porcelain)
            SavedWidgetPreview(widget: example.widget, choices: example.choices, style: .porcelain, large: true)
            Button("Next layout") { index = min(index + 1, count - 1) }
                .buttonStyle(ElsepinActionStyle(kind: .primary, compact: true))
                .disabled(index == count - 1)
                .accessibilityIdentifier("matrix.next")
        }.padding(.horizontal, 19)
    }
}
#endif
