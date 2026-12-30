// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Guided setup checklist for iOS AutoFill and Pesto Keyboard.
struct QuickInsertSetupSheet: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var declinedAutoFill = false
    @AppStorage(Setting.keyboardCapture) private var keyboardCapture: String

    private var status: QuickInsertStatus {
        appState.quickInsertStatus
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    statusRow(
                        title: String(localized: "AutoFill (Text Insertion)"),
                        subtitle: String(
                            localized: """
                            Insert recent, pinned, snippet, and collection clips in any text field. \
                            Apple groups all text-insertion providers under AutoFill & Passwords in \
                            \(MobileOSName.current) Settings; Pesto never stores or reads your passwords.
                            """
                        ),
                        isReady: status.isAutoFillOn
                    )
                    if status.isAutoFillOn {
                        openAutoFillButton
                    } else {
                        Button("Turn On AutoFill\u{2026}") {
                            Task { declinedAutoFill = await !appState.turnOnAutoFill() }
                        }
                        if declinedAutoFill {
                            Text("AutoFill is still off. You can turn it on in \(AutoFillSettings.path).")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            openAutoFillButton
                        }
                    }
                }

                Section {
                    statusRow(
                        title: status.isKeyboardAdded
                            ? String(localized: "Pesto Keyboard (Added)")
                            : String(localized: "Pesto Keyboard"),
                        subtitle: status.isKeyboardAdded
                            ? String(
                                localized: """
                                Added in Keyboards. Make sure Allow Full Access is turned on in \
                                \(MobileOSName.current) Settings so Pesto can show your clips.
                                """
                            )
                            : String(
                                localized: """
                                Go to Settings \u{2192} General \u{2192} Keyboard \u{2192} Keyboards \u{2192} Add \
                                New Keyboard and choose Pesto. Then turn on Allow Full Access.
                                """
                            ),
                        isReady: status.isKeyboardAdded
                    )
                    Button("Open Pesto in \(MobileOSName.current) Settings") {
                        openAppSettings()
                    }
                }

                // Part of setting up the keyboard, so the choice is met here and not only in Settings (ADR 0022).
                Section {
                    Toggle("Save automatically", isOn: Binding(
                        get: { KeyboardCaptureMode(stored: keyboardCapture) == .automatic },
                        set: { keyboardCapture = ($0 ? KeyboardCaptureMode.automatic : .off).rawValue }
                    ))
                    .onChange(of: keyboardCapture) { appState.writeQuickInsert() }
                } header: {
                    Text("Copies made while the keyboard is open")
                } footer: {
                    Text(
                        "Turn this on to save what you copy while the keyboard is open. Also set Paste from Other " +
                            "Apps to Allow in Pesto's \(MobileOSName.current) Settings, or \(MobileOSName.current) " +
                            "asks each time."
                    )
                }
            }
            .navigationTitle("Set Up Keyboard & AutoFill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .settingsGround()
            .follows(status)
        }
    }

    private func statusRow(title: String, subtitle: String, isReady: Bool?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let isReady {
                Image(systemName: isReady ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isReady ? Color.statusGood : Color.secondary)
                    .font(.title3)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(.secondary)
                    .font(.title3)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var openAutoFillButton: some View {
        Button("Open AutoFill Settings") { Task { await AutoFillSettings.open() } }
    }

    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }
}
