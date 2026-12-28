// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import ServiceManagement
import SwiftUI

/// The welcome passes the `change` its one-time default made (`LoginItemSetupDefault`, ADR 0012), so the switch is
/// drawn
/// in its final state the first time.
struct LoginItemToggle: View {
    let title: String
    private let caption: String?
    private let service: LoginItemService
    private let bundlePath: String
    private let deferredDefault: Binding<Bool>?
    @State private var status: LoginItemStatus
    @State private var failure: String?

    init(
        title: String,
        caption: String? = nil,
        change: LoginItemChange? = nil,
        deferredDefault: Binding<Bool>? = nil,
        service: LoginItemService = LoginItemService(),
        bundlePath: String = Bundle.main.bundlePath
    ) {
        self.title = title
        self.caption = caption
        self.deferredDefault = deferredDefault
        self.service = service
        self.bundlePath = bundlePath
        _status = State(initialValue: change?.status ?? service.status)
        _failure = State(initialValue: change?.failure)
    }

    var body: some View {
        Toggle(isOn: Binding(
            get: { status.isOn || deferredDefault?.wrappedValue == true },
            set: { newValue in
                if let deferredDefault, deferredDefault.wrappedValue, !newValue {
                    deferredDefault.wrappedValue = false
                    failure = nil
                    return
                }
                deferredDefault?.wrappedValue = false
                apply(service.setEnabled(newValue))
            }
        )) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let caption { Text(caption).pestoCaption() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier(AccessibilityID.launchAtLoginToggle)
        .settingsRow("Launch Pesto at login")
        .onAppear {
            status = service.status
            service.logStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            status = service.status
        }

        if let failure {
            Text(Self.explanation(for: failure, bundlePath: bundlePath))
                .pestoCaption()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(AccessibilityID.launchAtLoginUnavailable)
        }

        if status == .requiresApproval {
            HStack {
                Text("Allow Pesto in System Settings → Login Items to finish enabling this.")
                    .pestoCaption()
                Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    .controlSize(.small)
            }
        }
    }

    private func apply(_ change: LoginItemChange) {
        status = change.status
        failure = change.failure
    }

    static func explanation(for failure: String, bundlePath: String = Bundle.main.bundlePath) -> String {
        let location = InstallLocation.evaluate(bundlePath: bundlePath).launchAtLoginUnavailableExplanation
        return "\(location) macOS said: \(failure)"
    }
}
