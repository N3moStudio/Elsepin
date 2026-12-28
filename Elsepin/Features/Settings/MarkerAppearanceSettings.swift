import SwiftUI
import UIKit
#if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
import OSLog
#endif

struct MarkerAppearanceSettings: View {
    @State var usage: MapLocationSymbol.Usage
    let mode: TravelMode
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var tileWidth: CGFloat = 82
    @ScaledMetric(relativeTo: .subheadline) private var tileLabelHeight: CGFloat = 40
    @ScaledMetric(relativeTo: .title3) private var glyphHeight: CGFloat = 26

    private var accent: Color { ElsepinPalette.color(.accent, style: preferences.visualStyle) }

    private var selection: MapLocationSymbol {
        usage == .moving ? preferences.movingLocationSymbol : preferences.heldLocationSymbol
    }

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                choices
            } else {
                // Keep both segments below the navigation bar even if the
                // scrolling form opens with the wrong content offset.
                VStack(spacing: 0) {
                    MarkerUsageSegments(selection: $usage)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    choices
                }
            }
        }
        .elsepinSettingsScreen()
        .navigationTitle("Location marker")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var choices: some View {
        Form {
            Section {
                if textSize.isAccessibilitySize {
                    usagePicker.pickerStyle(.menu)
                }
                HStack(spacing: 14) {
                    LocationMarkerBadge(icon: selection.icon(travelMode: mode), style: preferences.visualStyle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(usage == .moving ? "Route or joystick marker" : "Held location marker")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(selection.title)
                            .font(.headline)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("map.iconPreview")
                icons
            } footer: {
                Text("Automatic uses the icon for your travel mode.")
            }.elsepinSettingsRows()
        }
    }

    private var usagePicker: some View {
        Picker("Location icon", selection: $usage) {
            Text("When stopped").tag(MapLocationSymbol.Usage.held)
            Text("While moving").tag(MapLocationSymbol.Usage.moving)
        }
    }

    private var icons: some View {
        let columns = textSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: tileWidth), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(MapLocationSymbol.allCases) { symbol in
                let selected = selection == symbol
                Button {
                    if usage == .moving { preferences.movingLocationSymbol = symbol }
                    else { preferences.heldLocationSymbol = symbol }
                    #if ELSEPIN_UI_TESTING && targetEnvironment(simulator)
                    // XCTest can synthesize a touch without the action running.
                    // Record delivery and immediate readback, without any route data.
                    let moving = usage == .moving
                    let matched = selection == symbol
                    Logger(subsystem: "ElsepinValidation", category: "Marker").error(
                        "MARKER_ACTION moving=\(moving, privacy: .public) matched=\(matched, privacy: .public)")
                    #endif
                } label: {
                    let layout = textSize.isAccessibilitySize
                        ? AnyLayout(HStackLayout(spacing: 12))
                        : AnyLayout(VStackLayout(spacing: 6))
                    layout {
                        Image(systemName: symbol.icon(travelMode: mode))
                            .font(.title3.weight(.medium))
                            .frame(height: glyphHeight)
                            .accessibilityHidden(true)
                        Text(symbol.title).font(.subheadline)
                            .multilineTextAlignment(textSize.isAccessibilitySize ? .leading : .center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: textSize.isAccessibilitySize ? nil : tileLabelHeight, alignment: .top)
                    }
                    .padding(.horizontal, textSize.isAccessibilitySize ? 14 : 4)
                    .padding(.vertical, 10)
                    .padding(.trailing, textSize.isAccessibilitySize ? 28 : 0)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: textSize.isAccessibilitySize ? .leading : .center)
                    .background(selected ? accent.opacity(0.14) : Color.secondary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: textSize.isAccessibilitySize ? .trailing : .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.caption.weight(.bold))
                                .foregroundStyle(accent)
                                .padding(4).accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol.title)
                .accessibilityAddTraits(selection == symbol ? .isSelected : [])
                .accessibilityIdentifier("map.icon.\(symbol.rawValue)")
            }
        }
    }
}

/// Keep the native tracking control alive while the underlying route updates.
private struct MarkerUsageSegments: UIViewRepresentable {
    @Binding var selection: MapLocationSymbol.Usage

    @MainActor
    final class Coordinator: NSObject {
        var selection: Binding<MapLocationSymbol.Usage>

        init(selection: Binding<MapLocationSymbol.Usage>) {
            self.selection = selection
        }

        @objc func selectUsage(_ control: UISegmentedControl) {
            switch control.selectedSegmentIndex {
            case 0: selection.wrappedValue = .held
            case 1: selection.wrappedValue = .moving
            default: break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: [String(localized: "When stopped"), String(localized: "While moving")])
        control.accessibilityLabel = String(localized: "Location icon")
        control.addTarget(context.coordinator, action: #selector(Coordinator.selectUsage(_:)), for: .valueChanged)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.selection = $selection
        let index = selection == .held ? 0 : 1
        if control.selectedSegmentIndex != index {
            control.selectedSegmentIndex = index
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        let size = uiView.intrinsicContentSize
        return CGSize(width: proposal.width ?? size.width, height: max(44, size.height))
    }
}
