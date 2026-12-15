// SPDX-License-Identifier: MIT
import AppKit
import XCTest

final class BackdropContrastUITests: PestoUITestCase {
    private func luminance(of rep: NSBitmapImageRep, pixelX: Int, pixelY: Int) -> Double? {
        let clampedX = min(max(pixelX, 0), rep.pixelsWide - 1)
        let clampedY = min(max(pixelY, 0), rep.pixelsHigh - 1)
        guard let color = rep.colorAt(x: clampedX, y: clampedY)?.usingColorSpace(.sRGB) else {
            return nil
        }
        return 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
    }

    private func assertShelfEdgeSeparation(in screenshot: XCUIScreenshot, step: String) {
        let image = screenshot.image
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              rep.pixelsWide > 20,
              rep.pixelsHigh > 20 else
        {
            XCTFail("could not decode bitmap for \(step)")
            return
        }

        let midX = rep.pixelsWide / 2
        let centerY = rep.pixelsHigh / 2
        guard let centerLum = luminance(of: rep, pixelX: midX, pixelY: centerY),
              let edgeLum = (0...2).compactMap({ luminance(of: rep, pixelX: midX, pixelY: $0) })
                  .max(by: { abs($0 - centerLum) < abs($1 - centerLum) }) else
        {
            XCTFail("could not sample luminance for \(step)")
            return
        }
        // Shelf must maintain visible bounds and non-trivial edge/interior separation in both solid and glass.
        XCTAssertGreaterThan(
            abs(centerLum - edgeLum), 0.002,
            "shelf edge should separate from interior for \(step) (center=\(centerLum), edge=\(edgeLum))"
        )
    }

    func test_whenRenderingSolidAndGlassAcrossBackdropsThemesAndAppearances_thenContrastAndEdgeHold() {
        let themes = ["basil", "parmesan", "pineNut", "mortar"]
        let backdrops = ["white", "busy"]
        let surfaces = ["solid", "glass"]

        for backdrop in backdrops {
            for surface in surfaces {
                for theme in themes {
                    for appearance in ["light", "dark"] {
                        launch(
                            defaults: [
                                "hasOnboarded": "true",
                                "shelfSurface": surface,
                                "appTheme": theme,
                                "appearanceMode": appearance
                            ],
                            backdrop: backdrop
                        )
                        showOverlay()
                        let step = "\(backdrop)-\(surface)-\(theme)-\(appearance)"
                        capture(step)
                        captureScreen("\(step)-screen")
                        assertShelfEdgeSeparation(in: overlay.screenshot(), step: step)
                        app.terminate()
                    }
                }
            }
        }
    }

    func test_whenReduceTransparencyIsEnabled_thenGlassFallsBackToSolid() throws {
        try XCTSkipIf(
            !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
            "System Reduce Transparency is off"
        )
        launch(defaults: ["hasOnboarded": "true", "shelfSurface": "glass"], backdrop: "busy")
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Appearance")).click()

        let glassTile = element(AccessibilityID.settingsChoice("shelfSurface", "glass"))
        XCTAssertTrue(glassTile.waitUntilExists(timeout: 5))
        XCTAssertFalse(glassTile.isEnabled, "Glass tile should be disabled under Reduce Transparency")
    }
}
