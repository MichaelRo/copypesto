// SPDX-License-Identifier: MIT
import os
import PestoCore
import SwiftUI
import UIKit

/// The share extension's principal class (`NSExtensionPrincipalClass`): it hosts the SwiftUI sheet and hands the
/// shared attachments to the model.
final class ShareViewController: UIViewController {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Share")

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
        preferredContentSize = CGSize(width: 420, height: 360)
        if let sheet = sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        let host = UIHostingController(rootView: ShareSheetView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await model.load(providers) }
    }
}
