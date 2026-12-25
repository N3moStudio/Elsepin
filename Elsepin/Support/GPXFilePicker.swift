import SwiftUI

/// Close Files before presenting a preview, even for a tiny local route.
/// Cancel never changes the draft. Validation still belongs to GPXImporter.
struct GPXFilePicker: ViewModifier {
    @Binding var presented: Bool
    let onPick: (URL) -> Void
    private enum Outcome { case file(URL), unavailable }
    @State private var selection: Outcome?
    @State private var unavailable = false

    init(presented: Binding<Bool>, onPick: @escaping (URL) -> Void) {
        _presented = presented
        self.onPick = onPick
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: $presented, onDismiss: {
            let outcome = selection
            selection = nil
            switch outcome {
            case .file(let url): onPick(url)
            case .unavailable: unavailable = true
            case nil: break
            }
        }) {
            CopyDocumentPicker(types: ImportFileTypes.gpxImport, onPick: { url in
                selection = url.map(Outcome.file) ?? .unavailable
                presented = false
            }, onCancel: {
                selection = nil
                presented = false
            })
            .ignoresSafeArea()
        }
        .loggedAlert("Couldn’t open GPX file", isPresented: $unavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Files couldn’t provide this route. Download it to On My iPhone and choose it again.")
        }
    }
}
