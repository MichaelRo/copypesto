// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// What the cover shows: Pesto's jar in the person's accent, on their theme's ground (ADR 0020). It says nothing about
/// a lock, because it also covers with the History Lock off.
final class PrivacyCoverController: UIViewController {
    private static let jarHeight: CGFloat = 92

    private let defaults: UserDefaults
    private let glow = CAGradientLayer()
    private let jar = UIImageView(image: UIImage(named: "PestoJar"))

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = MobileAccessibilityID.privacyCover
        view.accessibilityLabel = String(localized: "Pesto")

        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.12, y: 1)
        glow.endPoint = CGPoint(x: 1.1, y: 0.3)
        view.layer.addSublayer(glow)

        jar.contentMode = .scaleAspectFit
        jar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(jar)
        NSLayoutConstraint.activate([
            jar.heightAnchor.constraint(equalToConstant: Self.jarHeight),
            jar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            jar.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        applyTheme()
        // iOS takes the App Switcher's picture in light and in dark, one after the other.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: PrivacyCoverController, _) in
            controller.applyTheme()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        withoutAnimation { glow.frame = view.bounds }
    }

    func applyTheme() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let theme = MobileTheme.resolve(
            accent: defaults.value(for: Setting.accentColorHex), theme: defaults.value(for: Setting.appTheme),
            darkTheme: defaults.value(for: Setting.appThemeDark), isDark: isDark
        )
        let accent = Color(hex: theme.accentHex).map(UIColor.init) ?? .label
        view.backgroundColor = Color(hex: theme.groundHex).map(UIColor.init) ?? .systemGroupedBackground
        jar.tintColor = accent
        withoutAnimation {
            glow.colors = [
                accent.withAlphaComponent(isDark ? 0.13 : 0.10).cgColor,
                accent.withAlphaComponent(0).cgColor
            ]
        }
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
