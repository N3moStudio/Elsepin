import SwiftUI
import UIKit

/// Wheel changes remain in the pending duration until a button applies them.
struct TravelStopWait: View {
    @ObservedObject var workspace: TravelStopWorkspace
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var duration: Double { workspace.editor.pendingWait ?? 0 }
    private var opaque: Bool { reduceTransparency || contrast == .increased }

    /// The stop map uses this same detent to clear the selected number.
    static func preferredHeight(_ size: DynamicTypeSize, multiple: Bool) -> CGFloat {
        (size > .large ? 358 : 304) + (multiple ? 56 : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.top, 20).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 12) {
                    if let stop = workspace.selected,
                       let index = workspace.editor.draft.path.stops.firstIndex(where: { $0.id == stop.id }) {
                        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                            AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                        layout {
                            Text("Stop \(index + 1) · \(stop.name)")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(StopDuration.label(duration)).font(.subheadline.weight(.semibold))
                                .monospacedDigit().multilineTextAlignment(.trailing)
                                .layoutPriority(1)
                                .accessibilityIdentifier("travel.wait.value")
                        }.padding(.horizontal, 8)
                    }
                    if textSize.isAccessibilitySize {
                        ForEach(StopDuration.Component.allCases, id: \.self) { component in
                            menu(component).pickerStyle(.menu).frame(minHeight: 44)
                        }
                    } else {
                        VStack(spacing: 0) {
                            HStack(spacing: 0) {
                                ForEach(StopDuration.Component.allCases, id: \.self) { component in
                                    Text(component.title).font(.footnote.weight(.medium))
                                        .foregroundStyle(Color.primary.opacity(0.75))
                                        .frame(maxWidth: .infinity).accessibilityHidden(true)
                                }
                            }
                            TravelWaitWheels(seconds: duration, change: change)
                                .frame(maxWidth: .infinity).frame(height: 168).clipped()
                        }
                    }
                    if workspace.editor.canApplyToAll {
                        Button { apply(all: true) } label: {
                            Text("Apply to all stops").font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(pill)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("travel.wait.applyAll")
                    }
                }.padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(Self.preferredHeight(
            textSize, multiple: workspace.editor.canApplyToAll)), .large])
        .presentationCornerRadius(36)
        .presentationDragIndicator(.visible)
        .presentationBackground {
            if opaque {
                Color(uiColor: .secondarySystemBackground)
            } else {
                Rectangle().fill(.regularMaterial)
                    .overlay(Color(uiColor: .systemBackground).opacity(0.27))
            }
        }
    }

    private var pill: some View {
        Capsule().fill(Color(uiColor: .systemBackground).opacity(opaque ? 1 : 0.79))
            .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }

    private var header: some View {
        let title = Text("Wait at stop").font(.headline.bold()).accessibilityAddTraits(.isHeader)
        let cancel = Button {
            workspace.editor.cancelWait()
            workspace.showsWait = false
        } label: {
            Text("Cancel").font(.callout.weight(.medium)).foregroundStyle(Color(uiColor: .link))
                .padding(.horizontal, 14).frame(minHeight: 44).background(pill)
        }.buttonStyle(.plain).accessibilityIdentifier("travel.wait.cancel")
        let done = Button { apply(all: false) } label: {
            Text("Done").font(.callout.bold()).foregroundStyle(.white)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(inspectionInk, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("travel.wait.done")

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                cancel.frame(maxWidth: .infinity, alignment: .leading)
                title
                done.frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: 9) {
                title
                HStack { cancel; Spacer(minLength: 2); done }
            }
        }
    }

    private func change(_ part: StopDuration.Component, _ value: Int) {
        guard workspace.showsWait, workspace.editor.pendingWait != nil else { return }
        workspace.edit { try $0.setWaitComponent(part, value: value) }
    }

    private func menu(_ part: StopDuration.Component) -> some View {
        let value = Binding<Int>(get: { StopDuration.value(part, in: duration) },
                                 set: { change(part, $0) })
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

/// A single native picker gives all three wheels the same selection band.
private struct TravelWaitWheels: UIViewRepresentable {
    let seconds: Double
    let change: (StopDuration.Component, Int) -> Void
    private var atLimit: Bool { seconds >= StopDuration.range.upperBound }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        let crossedLimit = context.coordinator.input.atLimit != atLimit
        context.coordinator.input = self
        for (index, part) in StopDuration.Component.allCases.enumerated() {
            if crossedLimit && part != .hours { picker.reloadComponent(index) }
            let row = StopDuration.value(part, in: seconds)
            if picker.selectedRow(inComponent: index) != row {
                picker.selectRow(row, inComponent: index, animated: false)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewAccessibilityDelegate {
        var input: TravelWaitWheels
        private let parts = StopDuration.Component.allCases
        init(_ input: TravelWaitWheels) { self.input = input }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { parts.count }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            input.atLimit && parts[component] != .hours ? 1 : parts[component].maximum + 1
        }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 38 }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            String(row)
        }

        func pickerView(_ pickerView: UIPickerView, accessibilityLabelForComponent component: Int) -> String? {
            parts[component].title
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            input.change(parts[component], row)
        }
    }
}
