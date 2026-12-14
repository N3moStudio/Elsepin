import UIKit
import SwiftUI

/// No URL launches, clipboard reads or network activity in the extension.
final class ShareViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let content = MapShareCard(providers: providers, finish: { [weak self] saved in
            guard let context = self?.extensionContext else { return }
            if saved { context.completeRequest(returningItems: nil) }
            else { context.cancelRequest(withError: CocoaError(.userCancelled)) }
        })
        let host = UIHostingController(rootView: content)
        addChild(host)
        view.addSubview(host.view)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.didMove(toParent: self)
        preferredContentSize = CGSize(width: 380, height: 344)
    }
}
