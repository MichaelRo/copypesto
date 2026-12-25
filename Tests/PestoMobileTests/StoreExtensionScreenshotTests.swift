// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftUI
import UIKit
import XCTest
@testable import PestoMobile

/// Renders the real AutoFill picker over a stand-in for Notes, for the website. The Simulator does not offer Pesto in
/// AutoFill, so this is the one picture it cannot take. `StoreSetTests` captures the keyboard and the widget in place.
@MainActor
final class StoreExtensionScreenshotTests: XCTestCase {
    private let now = Date.now

    func test_onIPhone_autoFillPictures() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let size = CGSize(width: 440, height: 956)
        try await attach("ios-store-iphone-06-autofill", image: renderAutoFillScreen(size: size, scale: 3))
        try await attach(
            "ios-store-iphone-06-autofill-dark", image: renderAutoFillScreen(size: size, scale: 3, style: .dark)
        )
    }

    private func attach(_ name: String, image: UIImage) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func showcaseSet() -> QuickInsertSet {
        let gate = QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .text,
            title: "Gate B7 · 6:05 AM", text: "Gate B7, seat 14A, 6:05 AM",
            expandsOnInsert: false, date: now - 60, source: "Pesto"
        )
        let invite = QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text,
            title: "Dinner invite",
            text: "Pesto night at {{input:Host}}’s on {{choice:Day options=\"Friday|Saturday\"}}. Bring fresh basil.",
            expandsOnInsert: true, date: now - 86_400, source: "Notes"
        )
        let basil = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .color,
            title: "#2F7A49", text: "#2F7A49", expandsOnInsert: false, date: now - 480
        )
        let guide = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .url,
            title: "https://copypesto.net/docs/", text: "https://copypesto.net/docs/",
            expandsOnInsert: false, date: now - 3600, source: "Safari"
        )
        let packing = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text,
            title: "Packing list for Genoa: passport, charger, mortar (carry-on only).",
            text: "Packing list for Genoa: passport, charger, mortar (carry-on only).",
            expandsOnInsert: false, date: now - 900, source: "Notes"
        )
        let terracotta = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .color,
            title: "#C85A32", text: "#C85A32", expandsOnInsert: false, date: now - 10_800
        )
        let photo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("design/sample-clips/mortar.jpg")
        let jar = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .image,
            title: "Fresh pesto", text: "", expandsOnInsert: false,
            date: now - 1800, thumbnail: try? Data(contentsOf: photo)
        )
        return QuickInsertSet(
            createdAt: now,
            entries: [gate, invite, basil, guide, packing, terracotta, jar],
            collections: [
                QuickInsertCollection(id: UUID(), name: "Trip", symbolName: "airplane", entryIDs: [gate.id, guide.id]),
                QuickInsertCollection(id: UUID(), name: "Dinner", symbolName: "fork.knife", entryIDs: [invite.id])
            ],
            accent: .brand
        )
    }

    private func renderHosted<Content: View>(
        size: CGSize,
        scale: CGFloat,
        style: UIUserInterfaceStyle = .light,
        @ViewBuilder content: () -> Content
    ) async throws
    -> UIImage {
        let scene = try await HostedScene.scene()
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.traitOverrides.horizontalSizeClass = .compact
        host.overrideUserInterfaceStyle = style

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<6 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func renderAutoFillScreen(
        size: CGSize,
        scale: CGFloat,
        style: UIUserInterfaceStyle = .light
    ) async throws
    -> UIImage {
        let menu = QuickInsertMenu(set: showcaseSet(), now: now)
        return try await renderHosted(size: size, scale: scale, style: style) {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    HostStatusBar()
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Notes")
                                .font(.title2.bold())
                            Spacer()
                            Text("Done")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                        Text("Genoa Trip")
                            .font(.title3.bold())
                        Text("Flight PS 142 leaves from…")
                            .font(.body)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(22)
                }
                .frame(width: size.width, height: size.height)
                .background(Color(uiColor: .systemBackground))
                .overlay(Color.black.opacity(0.28))

                InsertPickerView(menu: menu, insert: { _ in }, cancel: {})
                    .frame(width: size.width, height: size.height * 0.84)
                    .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 24, y: -4)
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

private struct HostStatusBar: View {
    var body: some View {
        HStack {
            Text("9:41")
                .font(.system(size: 16, weight: .semibold))
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent")
            }
            .font(.system(size: 15, weight: .semibold))
        }
        .padding(.horizontal, 28)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }
}
