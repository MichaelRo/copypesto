// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Keeps a calm cover over Pesto in the App Switcher (ADR 0020), one per scene. It sits behind the library and only
/// finds the scene; `PrivacyCoverWindow` does the covering.
struct PrivacyCoverHost: UIViewRepresentable {
    @Environment(MobileAppState.self) private var appState

    func makeUIView(context _: Context) -> PrivacyCoverAnchor {
        PrivacyCoverAnchor(lock: .init(
            isOn: { [appState] in appState.historyLock.isEnabled },
            isLockedNow: { [appState] in appState.isHistoryLockedNow() }
        ))
    }

    func updateUIView(_: PrivacyCoverAnchor, context _: Context) {}
}

final class PrivacyCoverAnchor: UIView {
    private let lock: PrivacyCoverWindow.Lock
    private var cover: PrivacyCoverWindow?

    init(lock: PrivacyCoverWindow.Lock) {
        self.lock = lock
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let scene = window?.windowScene, cover?.windowScene !== scene else { return }
        cover = PrivacyCoverWindow(scene: scene, lock: lock)
    }
}
