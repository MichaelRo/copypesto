// SPDX-License-Identifier: MIT
import AuthenticationServices
import Observation
import os
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import UIKit

/// The AutoFill extension's principal class (ADR 0022). It offers text insertion and nothing else: every password,
/// passkey and one-time-code entry point is cancelled. It opens the sealed quick-insert set asynchronously off the
/// main thread with the shared key (E2) and never touches the store, the history key, or the inbox.
final class AutoFillViewController: ASCredentialProviderViewController {
    private nonisolated static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "AutoFill")
    private let loader = AutoFillLoader()
    private var loadTask: Task<Void, Never>?

    override func prepareInterfaceForUserChoosingTextToInsert() {
        let cancelAction: () -> Void = { [weak self] in self?.cancel(.userCanceled) }
        let unlockAction: () -> Void = { [weak self] in
            guard let self else { return }
            let url = AppLink.url(for: .unlock)
            extensionContext.open(url) { [weak self] opened in
                guard !opened else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    Self.logger
                        .warning("AutoFill extensionContext.open declined unlock link; trying responder chain")
                    HostURLOpener.open(url, from: self)
                }
            }
        }
        let rootView = AutoFillHostView(
            loader: loader,
            insert: { [weak self] menu, entry in
                guard !menu.isLockedAt(.now) else { return }
                self?.extensionContext.completeRequest(withTextToInsert: entry.insertionText(), completionHandler: nil)
            },
            insertText: { [weak self] menu, text in
                guard !menu.isLockedAt(.now) else { return }
                self?.extensionContext.completeRequest(withTextToInsert: text, completionHandler: nil)
            },
            cancel: cancelAction,
            unlock: unlockAction
        )
        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        // Present the shell immediately and run Keychain XPC + AES-GCM decrypt off `@MainActor` (E2).
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let loadedMenu = await Task.detached(priority: .userInitiated) {
                QuickInsertMenu(set: Self.loadSet())
            }.value
            guard !Task.isCancelled, let self else { return }
            self.loader.menu = loadedMenu
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        loadTask?.cancel()
        loadTask = nil
        loader.menu = nil
        AppIconImages.removeAll()
        CardSpecimen.clearCache()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        AppIconImages.removeAll()
        CardSpecimen.clearCache()
    }

    override func prepareCredentialList(for _: [ASCredentialServiceIdentifier]) {
        cancel(.failed)
    }

    override func prepareCredentialList(
        for _: [ASCredentialServiceIdentifier],
        requestParameters _: ASPasskeyCredentialRequestParameters
    ) {
        cancel(.failed)
    }

    override func prepareOneTimeCodeCredentialList(for _: [ASCredentialServiceIdentifier]) {
        cancel(.failed)
    }

    override func provideCredentialWithoutUserInteraction(for _: any ASCredentialRequest) {
        cancel(.credentialIdentityNotFound)
    }

    override func prepareInterfaceToProvideCredential(for _: any ASCredentialRequest) {
        cancel(.credentialIdentityNotFound)
    }

    override func prepareInterface(forPasskeyRegistration _: any ASCredentialRequest) {
        cancel(.failed)
    }

    override func prepareInterfaceForExtensionConfiguration() {
        extensionContext.completeExtensionConfigurationRequest()
    }

    private func cancel(_ code: ASExtensionError.Code) {
        extensionContext.cancelRequest(withError: ASExtensionError(code))
    }

    private nonisolated static func loadSet() -> QuickInsertSet? {
        guard let file = QuickInsertFile.current else { return nil }
        do {
            return try file.openSet(keys: .shared())
        } catch {
            logger.error("The AutoFill set did not open: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

@MainActor
@Observable
private final class AutoFillLoader {
    var menu: QuickInsertMenu?
}

private struct AutoFillHostView: View {
    let loader: AutoFillLoader
    let insert: (QuickInsertMenu, QuickInsertEntry) -> Void
    let insertText: (QuickInsertMenu, String) -> Void
    let cancel: () -> Void
    let unlock: () -> Void

    var body: some View {
        if let menu = loader.menu {
            InsertPickerView(
                menu: menu,
                insert: { entry in insert(menu, entry) },
                insertText: { text in insertText(menu, text) },
                cancel: cancel,
                unlock: unlock
            )
        } else {
            NavigationStack {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
                    .navigationTitle("Insert from Pesto")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: cancel)
                        }
                    }
            }
        }
    }
}
