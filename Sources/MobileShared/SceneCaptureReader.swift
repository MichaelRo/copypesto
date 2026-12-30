// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

/// Whether iOS is recording, mirroring or AirPlaying this scene: the scene's `sceneCaptureState` trait (iOS 17; the
/// older `UIScreen.isCaptured` is deprecated), read when the view joins a window and on every change of that trait.
public struct SceneCaptureReader: UIViewRepresentable {
    public let onChange: @MainActor (Bool) -> Void

    public init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
    }

    public func makeUIView(context _: Context) -> CaptureStateView {
        CaptureStateView(onChange: onChange)
    }

    public func updateUIView(_ view: CaptureStateView, context _: Context) {
        view.onChange = onChange
    }
}

public final class CaptureStateView: UIView {
    public var onChange: @MainActor (Bool) -> Void
    private var reported: Bool?

    public init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        registerForTraitChanges([UITraitSceneCaptureState.self]) { (view: CaptureStateView, _) in
            view.report()
        }
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        nil
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        report()
    }

    private func report() {
        guard window != nil else { return }
        let captured = traitCollection.sceneCaptureState == .active
        guard captured != reported else { return }
        reported = captured
        onChange(captured)
    }
}
