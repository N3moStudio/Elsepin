import SwiftUI

/// Native time wheels keep seconds precise without making people convert hours.
struct StopDurationControl: View {
    @Binding var seconds: Double
    var stopName: String? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    private func selection(_ component: StopDuration.Component) -> Binding<Int> {
        Binding(get: { StopDuration.value(component, in: seconds) }, set: {
            seconds = StopDuration.replacing(component, in: seconds, with: $0)
        })
    }
    private func picker(_ component: StopDuration.Component) -> some View {
        Picker(component.title, selection: selection(component)) {
            ForEach(0...component.maximum, id: \.self) { number in
                Text("\(number)").tag(number)
            }
        }
        .disabled(component != .hours && seconds >= StopDuration.range.upperBound)
        .accessibilityLabel(component.title)
        .accessibilityHint(component == .hours ? "Up to 24 hours" : "Choose hours below 24 to adjust")
    }

    private var duration: some View {
        Text(seconds == 0 ? "No wait" : StopDuration.label(seconds))
            .font(.headline).monospacedDigit()
            .accessibilityLabel(seconds == 0 ? "No wait" : "Wait: \(StopDuration.label(seconds))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let stopName {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(stopName).font(.headline).fixedSize()
                        Spacer(minLength: 12)
                        duration.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stopName).font(.headline)
                        duration
                    }
                }
            } else {
                duration
            }
            if typeSize.isAccessibilitySize {
                ForEach(StopDuration.Component.allCases, id: \.self) { component in
                    picker(component).pickerStyle(.menu).frame(minHeight: 44)
                }
            } else {
                HStack(spacing: 0) {
                    ForEach(StopDuration.Component.allCases, id: \.self) { component in
                        VStack(spacing: 0) {
                            Text(component.title).font(.caption).accessibilityHidden(true).foregroundStyle(.secondary)
                            picker(component).pickerStyle(.wheel).labelsHidden()
                                .frame(maxWidth: .infinity).frame(height: 132).clipped()
                                .contentShape(Rectangle())
                        }
                    }
                }
                .frame(height: 160)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 110 : 76), spacing: 8)], spacing: 8) {
                ForEach([0.0, 15, 60, 300, 3600, 86_400], id: \.self) { preset in
                    Button { seconds = preset } label: {
                        Text(preset == 0 ? "No wait" : StopDuration.label(preset))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            // Nested sheets scale down slightly on iPhone.
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(seconds == preset ? ElsepinTheme.onAccent : Color.primary)
                            .background(seconds == preset ? ElsepinTheme.accent : Color.primary.opacity(0.06), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(preset == 0 ? "Pass through without waiting" : "Wait \(StopDuration.label(preset))")
                    .accessibilityAddTraits(seconds == preset ? .isSelected : [])
                }
            }

        }
    }
}

/// A local draft keeps Cancel and swipe-to-dismiss from changing route stops.
struct StopDurationSheet: View {
    let name: String
    let stopCount: Int
    let onSave: (Double, Bool) -> String?
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double

    init(name: String, seconds: Double, stopCount: Int,
         onSave: @escaping (Double, Bool) -> String?) {
        self.name = name
        self.stopCount = stopCount
        self.onSave = onSave
        _seconds = State(initialValue: StopDuration.normalized(seconds))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    StopDurationControl(seconds: $seconds, stopName: stopCount > 1 ? name : nil)
                    if stopCount > 1 {
                        Button { save(all: true) } label: {
                            Text("Apply to all \(stopCount) stops")
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                    }
                } header: {
                    if stopCount <= 1 { Text(name) }
                } footer: {
                    if stopCount > 1 {
                        let duration = StopDuration.formatted(seconds)
                        Text("Sets every stop’s wait in this draft to \(duration).")
                    }
                }.elsepinSettingsRows()
                if let saveError {
                    Text(saveError).font(.footnote).foregroundStyle(ElsepinTheme.statusWarn)
                }
            }
            .elsepinSettingsScreen().navigationTitle("Wait at stop").navigationBarTitleDisplayMode(.inline)
            // Multi-stop drafts show the name inline. Use the spare header space for Apply to all.
            .contentMargins(.top, stopCount > 1 ? 8 : nil, for: .scrollContent)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { save(all: false) } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save(all: Bool) {
        saveError = onSave(StopDuration.normalized(seconds), all)
        if saveError == nil { dismiss() }
    }
}
