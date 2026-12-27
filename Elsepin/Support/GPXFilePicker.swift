import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Files can close before its delegate receives the Inbox copy. Keep the
/// delegate in the editor, independent of the lifetime of the Files sheet.
struct GPXFilePicker: ViewModifier {
    @Binding var presented: Bool
    let onPick: (URL) -> Void
    @State private var unavailable = false

    init(presented: Binding<Bool>, onPick: @escaping (URL) -> Void) {
        _presented = presented
        self.onPick = onPick
    }

    func body(content: Content) -> some View {
        content.background {
            CopyDocumentPresenter(request: presented ? .open(ImportFileTypes.gpxImport) : nil) { result in
                presented = false
                switch result {
                case .file(let url): onPick(url)
                case .unavailable: unavailable = true
                case .cancelled: break
                }
            }
            .frame(width: 0, height: 0)
        }
        .loggedAlert("Couldn’t open GPX file", isPresented: $unavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Files couldn’t provide this route. Download it to On My iPhone and choose it again.")
        }
    }
}

struct CopyDocumentPresenter: UIViewControllerRepresentable {
    enum Result { case file(URL), unavailable, cancelled }
    enum Request { case open([UTType]), export(StagedBackup) }
    let request: Request?
    let completion: (Result) -> Void

    func makeUIViewController(context: Context) -> Host { Host() }

    func updateUIViewController(_ host: Host, context: Context) {
        host.request = request
        host.completion = request == nil ? nil : completion
        host.showIfRequested()
    }

    static func dismantleUIViewController(_ host: Host, coordinator: ()) {
        host.detach()
    }

    final class Host: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        var request: Request?
        var completion: ((Result) -> Void)?
        private var picker: UIDocumentPickerViewController?
        private var finishing = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            showIfRequested()
        }

        func showIfRequested() {
            guard let request, picker == nil, viewIfLoaded?.window != nil else { return }
            let files: UIDocumentPickerViewController
            switch request {
            case .open(let types):
                files = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
                files.shouldShowFileExtensions = true
            case .export(let backup):
                files = UIDocumentPickerViewController(forExporting: [backup.url], asCopy: true)
            }
            files.delegate = self
            files.presentationController?.delegate = self
            picker = files
            present(files, animated: true)
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(controller, with: urls.first.map(Result.file) ?? .unavailable)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(controller, with: .cancelled)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            if let files = presentationController.presentedViewController as? UIDocumentPickerViewController {
                finish(files, with: .cancelled)
            }
        }

        private func finish(_ files: UIDocumentPickerViewController, with result: Result) {
            guard files === picker, !finishing else { return }
            finishing = true
            let deliver = { [weak self] in
                guard let self, self.picker === files else { return }
                let handler = self.completion
                self.detach()
                handler?(result)
            }
            // UIKit delivers the delegate call either during or after dismissal.
            // Wait for the real transition before asking SwiftUI to show review.
            if files.isBeingDismissed, let transition = files.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { _ in deliver() }) { return }
            if files.presentingViewController != nil && !files.isBeingDismissed {
                files.dismiss(animated: true, completion: deliver)
            } else {
                deliver()
            }
        }

        func detach() {
            picker?.delegate = nil
            picker?.presentationController?.delegate = nil
            picker = nil
            request = nil
            completion = nil
            finishing = false
        }
    }
}
