// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

enum SearchPromptStyle {
    static func hex(dark: Bool, highContrast: Bool) -> String {
        switch (dark, highContrast) {
        case (false, false): "59554C"
        case (false, true): "3D3B35"
        case (true, false): "ACA89E"
        case (true, true): "D2CEC4"
        }
    }

    static let color = UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let highContrast = traits.accessibilityContrast == .high
        let value = UInt32(hex(dark: isDark, highContrast: highContrast), radix: 16) ?? 0x59554C
        return UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    @MainActor
    static func apply(in root: UIView?) {
        guard let root else { return }
        for field in searchTextFields(in: root) {
            let text = field.attributedPlaceholder?.string ?? field.placeholder
            guard let text, !text.isEmpty else { continue }
            let resolved = color.resolvedColor(with: field.traitCollection)
            if let existing = field.attributedPlaceholder,
               existing.length > 0,
               let current = existing.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor,
               current.resolvedColor(with: field.traitCollection).isEqual(resolved)
            {
                continue
            }
            field.attributedPlaceholder = NSAttributedString(
                string: text,
                attributes: [.foregroundColor: color]
            )
        }
    }

    @MainActor
    private static func searchTextFields(in view: UIView) -> [UISearchTextField] {
        var result: [UISearchTextField] = []
        if let field = view as? UISearchTextField {
            result.append(field)
        }
        for subview in view.subviews {
            result.append(contentsOf: searchTextFields(in: subview))
        }
        return result
    }
}

struct SearchPromptHost: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> SearchPromptController {
        SearchPromptController()
    }

    func updateUIViewController(_ controller: SearchPromptController, context _: Context) {
        controller.applyIfNeeded()
    }
}

final class SearchPromptController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self,
            UITraitAccessibilityContrast.self
        ]) { (self: Self, _) in
            self.applyIfNeeded()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyIfNeeded()
    }

    func applyIfNeeded() {
        SearchPromptStyle.apply(in: view.window)
    }
}
