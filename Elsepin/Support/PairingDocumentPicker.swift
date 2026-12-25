import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Reliable pairing-file picker. SwiftUI `fileImporter` often shows `.plist` files
/// that can’t be selected (especially inside sheets / on iOS 18–26).
struct PairingDocumentPicker: View {
    var onPick: (URL) -> Void
    var onCancel: (() -> Void)?

    var body: some View {
        CopyDocumentPicker(types: PairingStore.supportedTypes, onPick: { url in
            if let url { onPick(url) } else { onCancel?() }
        }, onCancel: onCancel)
    }
}

/// Read-only imports need a local copy. File providers can list an item
/// successfully but fail to resolve an open-in-place bookmark when tapped.
struct CopyDocumentPicker: UIViewControllerRepresentable {
    let types: [UTType]
    var onPick: (URL?) -> Void
    var onCancel: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: types,
            asCopy: true
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        let onCancel: (() -> Void)?

        init(onPick: @escaping (URL?) -> Void, onCancel: (() -> Void)?) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel?()
        }
    }
}
