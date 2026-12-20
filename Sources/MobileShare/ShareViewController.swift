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

    /// Opens Pesto's own `pesto://` deep link via the responder chain's `UIApplication.open(_:options:)` (same pattern
    /// as `HostURLOpener` in the keyboard extension; uses only public Swift API, never string-built selectors).
    /// Waits for `open` to finish before completing the extension request so iOS does not tear down the extension
    /// before SpringBoard receives the launch handoff.
    private func openHostApp(_ url: URL, completion: @escaping @MainActor () -> Void) {
        guard url.scheme?.lowercased() == AppIdentity.urlScheme else {
            Self.logger.error("Refused non-Pesto handoff URL scheme from share extension")
            completion()
            return
        }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:]) { _ in
                    Task { @MainActor in completion() }
                }
                return
            }
            responder = current.next
        }
        Self.logger.warning("Share extension could not locate UIApplication in responder chain to open host app")
        completion()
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
