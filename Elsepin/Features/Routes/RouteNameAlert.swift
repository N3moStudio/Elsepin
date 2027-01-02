import SwiftUI

extension View {
    /// The presenter captures the endpoints and saved identity when opening the alert.
    /// Only the field's input changes while the keyboard is up.
    func routeNameAlert(isPresented: Binding<Bool>, draft: Binding<RouteNameDraft>,
                        title: String = "Save trip", canSubmit: Bool = true, note: String? = nil,
                        onCancel: @escaping () -> Void = {}, onSave: @escaping (String) -> Void) -> some View {
        loggedAlert(title, isPresented: isPresented) {
            TextField(draft.wrappedValue.placeholder, text: draft.input)
                .accessibilityLabel("Trip name")
                .accessibilityHint(Text(draft.wrappedValue.placeholder))
                .accessibilityIdentifier("route.name.input")
            Button("Cancel", role: .cancel, action: onCancel)
            Button("Save") {
                let name = draft.wrappedValue
                guard canSubmit, name.canSave else { return }
                onSave(name.value)
            }
            .disabled(!canSubmit || !draft.wrappedValue.canSave)
            .keyboardShortcut(.defaultAction)
        } message: {
            Text(draft.wrappedValue.alertMessage(note: note))
        }
    }
}

private extension RouteNameDraft {
    func alertMessage(note: String?) -> String {
        if !canSave {
            return NameLimit.route.feedback(input) ?? "Enter a name for this route."
        }
        // An unchanged long import is valid. Avoid a misleading over-limit counter.
        if NameLimit.route.acceptsNewName(input), let count = NameLimit.route.countHint(input) {
            return count
        }
        return note ?? "Use this name or type your own."
    }
}
