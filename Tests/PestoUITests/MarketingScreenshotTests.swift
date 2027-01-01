// SPDX-License-Identifier: MIT
import XCTest

/// The website's screenshots. Not part of the gate: run them with `make marketing-images`.
/// Each shot is taken in light and dark, over the branded backdrop, from the `marketing` seed.
final class MarketingScreenshotTests: PestoUITestCase {
    private var backdropWindow: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "marketing-backdrop").firstMatch
    }

    private func settle(_ seconds: TimeInterval = 0.8) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Launches over the backdrop in each appearance, runs the shot, and relaunches clean for the next one.
    private func inBothAppearances(
        defaults: [String: String] = [:], environment: [String: String] = [:], _ shot: (String) throws -> Void
    ) throws {
        for mode in ["light", "dark"] {
            if mode == "dark" { app.terminate() }
            var launchDefaults = [
                "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand",
                "linkPreviewsEnabled": "true", "appearanceMode": mode
            ]
            launchDefaults.merge(defaults) { _, new in new }
            launch(seed: "marketing", defaults: launchDefaults, backdrop: "plain", extraEnvironment: environment)
            XCTAssertTrue(backdropWindow.waitUntilExists(timeout: 10), "the backdrop window never appeared")
            try shot(mode)
        }
    }

    /// Crops `region` (screen points) out of the backdrop's pixels, which include the shelf, popovers and menus above
    /// it, and attaches it as `<name>-<mode>@2x`.
    private func capture(_ name: String, mode: String, region: CGRect) {
        let backdrop = backdropWindow.frame
        let bounded = region.intersection(backdrop)
        let image = backdropWindow.screenshot().image
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return XCTFail("no pixels for \(name)")
        }
        let scale = CGFloat(cgImage.width) / backdrop.width
        let pixels = CGRect(
            x: ((bounded.minX - backdrop.minX) * scale).rounded(),
            y: ((bounded.minY - backdrop.minY) * scale).rounded(),
            width: (bounded.width * scale).rounded(), height: (bounded.height * scale).rounded()
        ).intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        guard let cropped = cgImage.cropping(to: pixels) else { return XCTFail("could not crop \(name)") }
        let attachment = XCTAttachment(image: NSImage(cgImage: cropped, size: .zero))
        attachment.name = "\(name)-\(mode)@2x"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A strip anchored to the backdrop's bottom-left corner, which is where the shelf sits.
    private func bottomStrip(_ size: CGSize, originX: CGFloat = 0) -> CGRect {
        let backdrop = backdropWindow.frame
        let width = min(size.width, backdrop.width - originX)
        let height = min(size.height, backdrop.height)
        return CGRect(x: backdrop.minX + originX.rounded(), y: backdrop.maxY - height, width: width, height: height)
    }

    func test_secrets() throws {
        try inBothAppearances { mode in
            showOverlay()
            parkPointer()
            for _ in 0..<5 {
                overlay.typeKey(.rightArrow, modifierFlags: [])
            }
            let secret = card(containing: "card number")
            XCTAssertTrue(secret.waitUntilExists(timeout: 5))
            XCTAssertTrue(secret.label.contains("hidden"))
            parkPointer()
            settle(1.4)
            let backdrop = backdropWindow.frame
            let size = CGSize(width: min(770, backdrop.width), height: 400)
            let origin = min(max(0, secret.frame.midX - backdrop.minX - size.width / 2), backdrop.width - size.width)
            let crop = bottomStrip(size, originX: origin)
            XCTAssertTrue(crop.contains(secret.frame))
            capture("05-secrets", mode: mode, region: crop)
        }
    }

    func test_hiddenContents() throws {
        try inBothAppearances { mode in
            showOverlay()
            parkPointer()
            let sample = card(containing: "recipes")
            XCTAssertTrue(sample.waitUntilExists(timeout: 10))
            send(.toggleHideContents)
            waitForNonExistence(sample, timeout: 5, "hiding contents must cover the clips before the picture")
            settle(1.4)
            let size = CGSize(width: min(620, backdropWindow.frame.width), height: max(overlay.frame.height, 292))
            capture("06-hidden", mode: mode, region: bottomStrip(size))
        }
    }

    func test_search() throws {
        try inBothAppearances(environment: ["PESTO_UITEST_READ_PICTURES": "1"]) { mode in
            showOverlay()
            app.typeKey("f", modifierFlags: .command)
            app.typeText("gate")
            XCTAssertTrue(card(containing: "Gate B7").waitUntilExists(timeout: 10))
            XCTAssertTrue(
                card(containing: "GATE B7").waitUntilExists(timeout: 20),
                "the words in the picture are not read"
            )
            parkPointer()
            settle(1.4)
            let size = CGSize(width: min(620, backdropWindow.frame.width), height: max(overlay.frame.height, 292))
            capture("07-search", mode: mode, region: bottomStrip(size))
        }
    }

    func test_themes() throws {
        let themes = [
            ("basil", "theme-basil"),
            ("parmesan", "theme-parmesan"),
            ("pineNut", "theme-pine-nut"),
            ("mortar", "theme-mortar")
        ]
        for (index, (theme, shotName)) in themes.enumerated() {
            if index > 0 { app.terminate() }
            try inBothAppearances(defaults: ["appTheme": theme]) { mode in
                showOverlay()
                parkPointer()
                settle(1.0)
                let size = CGSize(width: backdropWindow.frame.width, height: max(overlay.frame.height, 292))
                capture(shotName, mode: mode, region: bottomStrip(size))
            }
        }
    }
}
