// SPDX-License-Identifier: MIT
import PestoExtensionCore
import SwiftUI
import UIKit

/// The share extension's principal class (`NSExtensionPrincipalClass`): it hosts the SwiftUI sheet and hands the
/// shared attachments to the model.
final class ShareViewController: UIViewController {
    private lazy var model = ShareModel { [weak self] completion in
        guard let self, let context = extensionContext else { return }
        switch completion {
        case let .saved(openURL):
            if let openURL {
                openHostApp(openURL) {
                    context.completeRequest(returningItems: nil)
                }
            } else {
                context.completeRequest(returningItems: nil)
            }
        case .cancelled:
            context.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }

    private func openHostApp(_ url: URL, completion: @escaping @MainActor () -> Void) {
        HostURLOpener.open(url, from: self) { _ in completion() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        preferredContentSize = CGSize(width: 420, height: 340)
        if let sheet = sheetPresentationController {
            let compact = UISheetPresentationController.Detent.custom(identifier: .init("pesto-compact")) { context in
                min(context.maximumDetentValue, max(260, min(380, context.maximumDetentValue * 0.52)))
            }
            sheet.detents = [compact, .medium(), .large()]
            sheet.selectedDetentIdentifier = compact.identifier
            sheet.prefersGrabberVisible = true
        }
        let host = UIHostingController(rootView: ShareSheetView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        Task { await model.load(items: items) }
    }
}
