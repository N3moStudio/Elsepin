import SwiftUI

/// Only the editor's pending duration changes while a wheel turns. Map
/// selection, the camera and the planner's checkpoint stay untouched.
struct TravelStopWait: View {
    @ObservedObject var workspace: TravelStopWorkspace
    @Environment(\.dynamicTypeSize) private var textSize

    private var duration: Double { workspace.editor.pendingWait ?? 0 }

    static func preferredHeight(_ size: DynamicTypeSize, multiple: Bool) -> CGFloat {
        size > .large ? 389 : multiple ? 345 : 294
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let stop = workspace.selected,
                       let index = workspace.editor.draft.path.stops.firstIndex(where: { $0.id == stop.id }) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Stop \(index + 1) · \(stop.name)").font(.subheadline.bold())
                            Spacer(minLength: 6)
                            Text(StopDuration.label(duration)).font(.subheadline.weight(.semibold))
                                .monospacedDigit().multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("travel.wait.value")
                        }
                    }
                    if textSize.isAccessibilitySize {
                        ForEach(StopDuration.Component.allCases, id: \.self) { component in
                            wheel(component).pickerStyle(.menu).frame(minHeight: 44)
                        }
                    } else {
                        HStack(spacing: 0) {
                            ForEach(StopDuration.Component.allCases, id: \.self) { component in
                                VStack(spacing: 0) {
                                    Text(component.title).font(.caption).foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                    wheel(component).pickerStyle(.wheel).labelsHidden()
                                        .frame(maxWidth: .infinity).frame(height: 156)
                                        .clipped().contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    if workspace.editor.canApplyToAll {
                        Button { apply(all: true) } label: {
                            Text("Apply to all stops").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ElsepinActionStyle(kind: .secondary))
                        .accessibilityIdentifier("travel.wait.applyAll")
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Wait at stop").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        workspace.editor.cancelWait()
                        workspace.showsWait = false
                    }
                    .accessibilityIdentifier("travel.wait.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { apply(all: false) }
                        .accessibilityIdentifier("travel.wait.done")
                }
            }
        }
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(Self.preferredHeight(
            textSize, multiple: workspace.editor.canApplyToAll)), .large])
        .presentationDragIndicator(.visible)
    }

    private func wheel(_ part: StopDuration.Component) -> some View {
        let value = Binding<Int>(
            get: { StopDuration.value(part, in: duration) },
            set: { number in
                guard workspace.showsWait, workspace.editor.pendingWait != nil else { return }
                workspace.edit { try $0.setWaitComponent(part, value: number) }
            })
        return Picker(part.title, selection: value) {
            ForEach(0...part.maximum, id: \.self) { number in Text("\(number)").tag(number) }
        }
        .disabled(part != .hours && duration >= StopDuration.range.upperBound)
        .accessibilityLabel(part.title)
        .accessibilityIdentifier("travel.wait.\(part.title.lowercased())")
    }

    private func apply(all: Bool) {
        guard workspace.editor.pendingWait != nil else { return }
        do {
            try workspace.editor.applyWait(toAll: all)
            workspace.showsWait = false
        } catch {
            workspace.editor.cancelWait()
            workspace.showsWait = false
            workspace.report(error)
        }
    }
}
