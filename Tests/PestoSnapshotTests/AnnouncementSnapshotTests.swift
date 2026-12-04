// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Pesto

/// The iPhone app's announcement on the shelf and the QR popover its Get Pesto for iPhone opens (ADR 0106), drawn one
/// above the other as the popover sits under the banner. Baselines are OS-specific (see `ClipboardCardTests`).
@MainActor
final class AnnouncementSnapshotTests: XCTestCase {
    private func snapshot(
        scheme: ColorScheme, file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) {
        let announcement = AppAnnouncement.iPhoneLaunch
        let root = VStack(spacing: 10) {
            ShelfBannerCapsule(
                symbol: announcement.symbol,
                message: announcement.message,
                primary: .init(title: LocalizedStringKey(announcement.primaryTitle), identifier: "primary") {},
                secondary: .init(title: LocalizedStringKey(announcement.secondaryTitle), identifier: "dismiss") {}
            )
            .fixedSize()
            AnnouncementQRPopover(url: CompanionApps.iPhoneAppStore, open: {}, done: {})
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(20)
        .frame(width: 440, height: 430)
        .background(scheme == .light ? Color(red: 0.92, green: 0.85, blue: 0.71) : Color(white: 0.13))
        .environment(\.colorScheme, scheme)
        .environment(\.locale, Locale(identifier: "en_US"))
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(size: CGSize(width: 440, height: 430)),
                file: file, testName: testName, line: line
            )
        }
    }

    func test_whenTheIPhoneLaunchIsShown_thenTheBannerAndQRCodeRead_light() {
        snapshot(scheme: .light)
    }

    func test_whenTheIPhoneLaunchIsShown_thenTheBannerAndQRCodeRead_dark() {
        snapshot(scheme: .dark)
    }
}
