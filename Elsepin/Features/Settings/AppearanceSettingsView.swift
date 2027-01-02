import SwiftUI

// Only the destination needs live route context. Subscribing the parent
// list rebuilt every appearance section on each position and speed update.
private struct MarkerSettingsDestination: View {
    @EnvironmentObject private var session: SpoofSession

    var body: some View {
        MarkerAppearanceSettings(usage: session.routeActive || session.joystickActive ? .moving : .held,
                                 mode: session.travelMode)
    }
}

struct AppearanceSettingsView: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsThemes = false
    private var style: ElsepinVisualStyle { preferences.visualStyle }

    var body: some View {
        List {
            Section {
                layoutPreview
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                NavigationLink { AppIconSettingsView() } label: {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3 + preferences.interfaceScale.extraTextSpacing) {
                            Text("App icon").font(.headline).foregroundStyle(.primary)
                            Text(preferences.iconSelection.title).elsepinSupportingText()
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if !typeSize.isAccessibilitySize {
                            ElsepinAppIconPreview(selection: preferences.iconSelection, size: 35)
                        }
                    }.padding(.vertical, 4).frame(minHeight: 48)
                }
                .accessibilityLabel("App icon")
                .accessibilityValue(preferences.iconSelection.title)
                .accessibilityIdentifier("appearance.appIcon")

                Picker("Stop & Pause buttons", selection: $preferences.stopPauseFinish) {
                    ForEach(StopPauseFinish.allCases, id: \.self) { finish in
                        Text(finish.title).tag(finish)
                    }
                }
                .pickerStyle(.menu)
                .menuOrder(.fixed)
                .accessibilityValue(Text(preferences.stopPauseFinish.title))
                .accessibilityIdentifier("appearance.stopPauseFinish")
            }.elsepinSettingsRows()
            Section {
                Picker("Map view", selection: $preferences.mapInterface.mode) {
                    ForEach(MapViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("appearance.mapView")
                .id("appearance.mapView")
            } header: { Text("Map view") } footer: {
                Text("\(MapViewMode.simple.detail) \(MapViewMode.advanced.detail)")
            }
            .elsepinSettingsRows()
            layoutSection
            Section {
                NavigationLink {
                    MarkerSettingsDestination()
                } label: { SettingsRowLabel("Location marker", systemImage: "location.circle") }
                .accessibilityIdentifier("appearance.marker")
            }.elsepinSettingsRows()
            mapPinsSection
            Section("Show on map") {
                Toggle("Saved pins", isOn: $preferences.showSavedPinsOnMap)
                Toggle("Named areas", isOn: $preferences.showNamedAreasOnMap)
            }.elsepinSettingsRows()
        }
        .elsepinSettingsScreen().loggedNavigationTitle("Appearance").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsThemes) { ThemePickerView() }
    }

    private var mapPinsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pin size").font(.body.weight(.semibold))
                        Text("\(Int(preferences.mapPinSize)) points").elsepinSupportingText()
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: preferences.mapPinSize))
                        .foregroundStyle(ElsepinTheme.accent)
                        .frame(width: 64, height: 64)
                        .background(ElsepinTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                }
                Slider(value: $preferences.mapPinSize, in: MapPinSize.range, step: 1,
                    label: { Text("Map pin size") },
                    minimumValueLabel: { Text("Small").font(.caption) },
                    maximumValueLabel: { Text("Large").font(.caption) })
                    .frame(minHeight: 44)
                    .accessibilityValue("\(Int(preferences.mapPinSize)) points")
            }
            .padding(.vertical, 4)
            Toggle("Show coordinates", isOn: $preferences.mapInterface.showCoordinates)
                .accessibilityIdentifier("appearance.showCoordinates")
        } header: { Text("Map pins") }.elsepinSettingsRows()
    }

    private func sizeStep(_ offset: Int, symbol: String, label: String) -> some View {
        let next = InterfaceScale(rawValue: preferences.interfaceScale.rawValue + offset)
        return Button {
            if let next { preferences.interfaceScale = next }
        } label: {
            Image(systemName: symbol)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(label))
        .disabled(next == nil)
    }

    private var layoutSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                let size = preferences.interfaceScale
                let header = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 8))
                header {
                    Text("Interface size")
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Text(size.title).foregroundStyle(ElsepinPalette.color(.muted, style: style))
                        .accessibilityIdentifier("appearance.scaleTitle")
                }
                HStack(spacing: 4) {
                    sizeStep(-1, symbol: "textformat.size.smaller", label: "Decrease interface size")
                    Slider(value: Binding(
                        get: { Double(preferences.interfaceScale.rawValue) },
                        set: { value in
                            if let scale = InterfaceScale(rawValue: Int(value.rounded())) {
                                preferences.interfaceScale = scale
                            }
                        }
                    ), in: Double(InterfaceScale.ultraCompact.rawValue)...Double(InterfaceScale.largest.rawValue),
                           step: 1, label: { Text("Interface size") })
                        .labelsHidden()
                        .frame(minHeight: 44)
                        .accessibilityValue(size.title)
                        .accessibilityIdentifier("appearance.interfaceScale")
                    sizeStep(1, symbol: "textformat.size.larger", label: "Increase interface size")
                }
            }.padding(.vertical, 4)
            if preferences.interfaceScale != .standard {
                Button { preferences.interfaceScale = .standard } label: {
                    SettingsRowLabel("Reset to Standard", systemImage: "arrow.counterclockwise")
                }
                    .buttonStyle(ElsepinActionStyle(kind: .row))
                    .accessibilityIdentifier("appearance.resetScale")
            }
        } header: { Text("Text & spacing") }.elsepinSettingsRows()
    }

    private var layoutPreview: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Button { showsThemes = true } label: {
                ElsepinLensStage {
                    RoutePrint(style: style)
                } control: {
                    Label("Theme · \(style.title)", systemImage: "swatchpalette")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(Color.black.opacity(0.60), in: Capsule())
                }
                .frame(minHeight: typeSize.isAccessibilitySize ? 82 : 112)
                .contentShape(Rectangle())
            }
            .buttonStyle(ElsepinActionStyle(kind: .row))
            .accessibilityLabel("Theme")
            .accessibilityValue(style.title)
            .accessibilityIdentifier("appearance.themes")
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4 + preferences.interfaceScale.extraTextSpacing) {
                    Text("Riverside Walk").font(.headline)
                        .accessibilityIdentifier("appearance.previewTitle")
                    Text("Walking route · 1.2 mi").elsepinSupportingText()
                        .accessibilityIdentifier("appearance.previewDetail")
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "figure.walk")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(ElsepinPalette.color(.accent, style: style))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, preferences.interfaceScale.compactMetric(regular: 12, compact: 8, textSize: typeSize))
        }
        .background(ElsepinPalette.color(.surface, style: style))
        .clipShape(shape)
        .overlay { shape.strokeBorder(ElsepinPalette.color(.text, style: style).opacity(0.10)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layout preview")
    }
}

/// A sample of the selected theme with a river, city blocks and a walking route.
private struct RoutePrint: View {
    let style: ElsepinVisualStyle

    var body: some View {
        let paper = ElsepinPalette.color(.canvas, style: style)
        let accent = ElsepinPalette.color(.accent, style: style)
        let ink = ElsepinPalette.color(.secondary, style: style)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
            let transform = CGAffineTransform(scaleX: size.width / 340, y: size.height / 112)
            var blocks = Path()
            for x in stride(from: -60, through: 360, by: 24) {
                for y in stride(from: -20, through: 140, by: 18) {
                    let rect = CGRect(x: x, y: y, width: 19, height: 13)
                    blocks.addRoundedRect(in: rect, cornerSize: CGSize(width: 2, height: 2))
                }
            }
            let angledGrid = CGAffineTransform(a: 1, b: -0.09, c: 0.30, d: 1, tx: 0, ty: 18)
            context.fill(blocks.applying(angledGrid).applying(transform), with: .color(ink.opacity(0.14)))

            var river = Path()
            river.move(to: CGPoint(x: 72, y: -16))
            river.addCurve(to: CGPoint(x: 166, y: 50), control1: CGPoint(x: 92, y: 33), control2: CGPoint(x: 114, y: 42))
            river.addQuadCurve(to: CGPoint(x: 263, y: 131), control: CGPoint(x: 252, y: 59))
            let water = river.applying(transform)
            context.stroke(water, with: .color(paper), lineWidth: size.height * 0.38)
            context.stroke(water, with: .color(ink.opacity(0.40)), lineWidth: size.height * 0.26)

            let start = CGPoint(x: 44, y: 70)
            let finish = CGPoint(x: 301, y: 30)
            var route = Path()
            route.move(to: start)
            route.addLine(to: CGPoint(x: 73, y: 66))
            route.addQuadCurve(to: CGPoint(x: 82, y: 70), control: CGPoint(x: 79, y: 65))
            route.addLine(to: CGPoint(x: 95, y: 88))
            route.addQuadCurve(to: CGPoint(x: 109, y: 92), control: CGPoint(x: 101, y: 95))
            route.addLine(to: CGPoint(x: 220, y: 38))
            route.addQuadCurve(to: CGPoint(x: 232, y: 36), control: CGPoint(x: 226, y: 36))
            route.addLine(to: finish)
            let printedRoute = route.applying(transform)
            context.stroke(printedRoute, with: .color(paper), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            context.stroke(printedRoute, with: .color(accent), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            for endpoint in [start, finish] {
                let p = endpoint.applying(transform)
                let marker = Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                context.fill(marker, with: .color(paper))
                context.stroke(marker, with: .color(accent), lineWidth: 2.5)
            }
        }
    }
}

private struct ThemePickerView: View {
    @EnvironmentObject private var preferences: SessionPreferences
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            let columns = typeSize >= .xxxLarge ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 138), spacing: 12)]
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(ElsepinVisualStyle.allCases) { choice in
                    themeButton(choice)
                }
            }.padding(16)
        }
        .background { ElsepinSettingsCanvas() }
        .loggedNavigationTitle("Themes").navigationBarTitleDisplayMode(.inline)
    }

    private func themeButton(_ choice: ElsepinVisualStyle) -> some View {
        let selected = choice == preferences.visualStyle
        let accent = ElsepinPalette.color(.accent, style: choice)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { preferences.visualStyle = choice } label: {
            VStack(alignment: .leading, spacing: 0) {
                RoutePrint(style: choice)
                    .frame(height: 60)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(choice.title).font(.headline)
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(ElsepinPalette.color(.text, style: choice))
                    Text(choice.detail)
                        .font(.footnote)
                        .foregroundStyle(ElsepinPalette.color(.muted, style: choice))
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(ElsepinPalette.color(.surface, style: choice))
            .clipShape(shape)
            .overlay { shape.strokeBorder(accent.opacity(selected ? 1 : 0.16), lineWidth: selected ? 2 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(ElsepinActionStyle(kind: .row))
        .accessibilityLabel(choice.title + ", " + choice.detail)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("appearance.theme." + choice.rawValue)
    }
}

struct AppIconSettingsView: View {
    @StateObject private var icons = ElsepinIconController.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        List {
            Section {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    ElsepinAppIconPreview(selection: icons.pending ?? icons.selected, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(icons.changing ? "Changing icon…" : "Current icon").font(.headline)
                        Text((icons.pending ?? icons.selected).title).elsepinSupportingText()
                    }.fixedSize(horizontal: false, vertical: true)
                    if icons.changing { ProgressView().accessibilityHidden(true) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            } footer: { Text("Your Home Screen appearance can tint the icon you choose here.") }.elsepinSettingsRows()
            Section("Alternate designs") {
                LazyVGrid(columns: iconColumns, spacing: 16) {
                    ForEach(ElsepinIconDesign.additions) { design in
                        iconButton(ElsepinIconSelection(design: design), label: design.title)
                    }
                }.padding(.vertical, 4)
            }.elsepinSettingsRows()
            ForEach(ElsepinIconDesign.originals) { design in
                Section(design.title) {
                    LazyVGrid(columns: iconColumns, spacing: 16) {
                        ForEach(design.finishes) { finish in
                            iconButton(ElsepinIconSelection(design: design, finish: finish), label: finish.title)
                        }
                    }.padding(.vertical, 4)
                }.elsepinSettingsRows()
            }
            if !icons.supported {
                Section { Text("This installation doesn’t support changing the Home Screen icon.").font(.subheadline).foregroundStyle(.secondary) }.elsepinSettingsRows()
            }
        }
        .elsepinSettingsScreen().loggedNavigationTitle("App Icon").navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { icons.refresh() }
        }
        .alert("Couldn’t change the app icon", isPresented: Binding(get: { icons.error != nil }, set: { if !$0 { icons.error = nil } })) {
            Button("OK", role: .cancel) { icons.error = nil }
        } message: { Text(icons.error ?? "Try again while Elsepin is open.") }
    }
    private var iconColumns: [GridItem] {
        [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 100), spacing: 12, alignment: .top)]
    }
    private func iconButton(_ choice: ElsepinIconSelection, label: String) -> some View {
        Button { icons.choose(choice) } label: {
            VStack(spacing: 8) {
                ElsepinAppIconPreview(selection: choice)
                    .padding(4)
                    .overlay { RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(choice == icons.selected ? ElsepinTheme.accent : .clear, lineWidth: 2) }
                Text(label).font(.subheadline).foregroundStyle(.primary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                ZStack {
                    if icons.pending == choice {
                        ProgressView().controlSize(.small)
                    } else if choice == icons.selected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(ElsepinTheme.accent)
                    }
                }.frame(height: 20)
                    .accessibilityHidden(true)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: icons.selected)
            }.frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!icons.supported || icons.changing)
        .accessibilityLabel(choice.title)
        .accessibilityValue(icons.pending == choice ? "Changing icon" : choice == icons.selected ? "Selected" : "")
        .accessibilityAddTraits(choice == icons.selected ? [.isSelected] : [])
    }
}
