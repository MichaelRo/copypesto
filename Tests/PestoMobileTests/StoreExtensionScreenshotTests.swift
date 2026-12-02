// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftUI
import UIKit
import WidgetKit
import XCTest
@testable import PestoMobile

/// Renders the real SwiftUI views of Pesto's keyboard, widgets, and AutoFill picker at exact iPhone 6.9" and iPad 13"
/// resolutions inside a live `UIWindowScene` so App Store screenshots are 100% automated on every release.
@MainActor
final class StoreExtensionScreenshotTests: XCTestCase {
    private let now = Date.now

    func test_onIPhone_extensionPictures() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let size = CGSize(width: 440, height: 956)
        let scale: CGFloat = 3

        let keyboardImage = try await renderKeyboardScreen(
            size: size, scale: scale, regular: false, isPad: false
        )
        attach("ios-store-iphone-02-keyboard", image: keyboardImage)

        let widgetImage = try await renderWidgetScreen(size: size, scale: scale)
        attach("ios-store-iphone-04-widget", image: widgetImage)

        let autofillImage = try await renderAutoFillScreen(size: size, scale: scale)
        attach("ios-store-iphone-06-autofill", image: autofillImage)

        let keyboardDark = try await renderKeyboardScreen(
            size: size, scale: scale, regular: false, isPad: false, style: .dark
        )
        attach("ios-store-iphone-02-keyboard-dark", image: keyboardDark)

        let widgetDark = try await renderWidgetScreen(size: size, scale: scale, style: .dark)
        attach("ios-store-iphone-04-widget-dark", image: widgetDark)

        let autofillDark = try await renderAutoFillScreen(size: size, scale: scale, style: .dark)
        attach("ios-store-iphone-06-autofill-dark", image: autofillDark)
    }

    func test_onIPad_extensionPictures() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let size = CGSize(width: 1376, height: 1032)
        let scale: CGFloat = 2

        let keyboardImage = try await renderKeyboardScreen(
            size: size, scale: scale, regular: true, isPad: true
        )
        attach("ios-store-ipad-02-keyboard", image: keyboardImage)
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
            title: "Gate B7 · Boarding 18:40", text: "Gate B7 — Boarding 18:40, Seat 14A",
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
            title: "#3F7D4E", text: "#3F7D4E", expandsOnInsert: false, date: now - 480
        )
        let guide = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .url,
            title: "https://copypesto.net/guide/", text: "https://copypesto.net/guide/",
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
        let jar = QuickInsertEntry(
            id: UUID(), section: .recent, kind: .image,
            title: "Basilico jar", text: "", expandsOnInsert: false,
            date: now - 1800, thumbnail: MobileSeedArt.pestoJar()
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

    private func showcaseSnapshot() -> WidgetSnapshot {
        let clips = [
            WidgetClip(
                id: UUID(), kind: .text, text: "Gate B7 · Boarding 18:40",
                source: "Pesto", date: now - 60, isPinned: true
            ),
            WidgetClip(
                id: UUID(), kind: .image, text: "Boarding pass",
                source: "Photos", date: now - 120, thumbnail: MobileSeedArt.boardingPass()
            ),
            WidgetClip(
                id: UUID(), kind: .color, text: "#3F7D4E", colorHex: "3F7D4E",
                source: "Pasted", date: now - 480
            ),
            WidgetClip(
                id: UUID(), kind: .url, text: "https://copypesto.net/guide/",
                linkHost: "copypesto.net", linkPath: "/guide/", source: "Safari", date: now - 3600
            ),
            WidgetClip(
                id: UUID(), kind: .image, text: "Basilico jar",
                source: "Photos", date: now - 1800, thumbnail: MobileSeedArt.pestoJar()
            )
        ]
        return WidgetSnapshot(createdAt: now, theme: .brand, clips: clips, pinned: [clips[0]])
    }

    private func renderHosted<Content: View>(
        size: CGSize,
        scale: CGFloat,
        regular: Bool = false,
        style: UIUserInterfaceStyle = .light,
        @ViewBuilder content: () -> Content
    ) async throws
    -> UIImage {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("No active UIWindowScene")
        }
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        host.traitOverrides.horizontalSizeClass = regular ? .regular : .compact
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

    private func renderKeyboardScreen(
        size: CGSize,
        scale: CGFloat,
        regular: Bool,
        isPad: Bool,
        style: UIUserInterfaceStyle = .light
    ) async throws
    -> UIImage {
        let model = KeyboardModel()
        model.menu = KeyboardMenu(hasFullAccess: true) { [showcaseSet] in showcaseSet() }
        let keys = KeyboardKeys(
            insert: { _ in }, deleteBackward: {}, switchKeyboard: {},
            contextBefore: { nil }, contextAfter: { nil }, relayout: {}
        )
        let kbHeight = KeyboardLayout.totalHeight(
            size: .medium, isRegular: regular, isLandscape: isPad, isSearching: false
        )
        return try await renderHosted(size: size, scale: scale, regular: regular, style: style) {
            VStack(spacing: 0) {
                HostStatusBar(isPad: isPad)
                if isPad {
                    IPadSplitMessagesChrome()
                } else {
                    IPhoneMessagesChrome()
                }
                KeyboardRootView(model: model, keys: keys, controller: nil)
                    .frame(height: kbHeight)
                    .background(Color(uiColor: .systemGroupedBackground))
            }
            .frame(width: size.width, height: size.height)
            .background(Color(uiColor: .systemBackground))
        }
    }

    private func renderWidgetScreen(
        size: CGSize,
        scale: CGFloat,
        style: UIUserInterfaceStyle = .light
    ) async throws
    -> UIImage {
        let snapshot = showcaseSnapshot()
        let entry = RecentClipsEntry(date: now, snapshot: snapshot, source: .recent, copiedID: nil, page: 0)
        let smallSnapshot = WidgetSnapshot(
            createdAt: now, theme: .brand, clips: [snapshot.clips[2], snapshot.clips[0]], pinned: [snapshot.clips[0]]
        )
        let smallEntry = RecentClipsEntry(date: now, snapshot: smallSnapshot, source: .recent, copiedID: nil, page: 0)
        let wallpaperColors = style == .dark
            ? [
                Color(red: 0.08, green: 0.13, blue: 0.10),
                Color(red: 0.11, green: 0.18, blue: 0.14),
                Color(red: 0.07, green: 0.10, blue: 0.09)
            ]
            : [
                Color(red: 0.91, green: 0.92, blue: 0.86),
                Color(red: 0.80, green: 0.86, blue: 0.80),
                Color(red: 0.89, green: 0.83, blue: 0.74)
            ]
        return try await renderHosted(size: size, scale: scale, regular: false, style: style) {
            ZStack {
                LinearGradient(
                    colors: wallpaperColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 26) {
                    HostStatusBar(isPad: false)

                    widgetMediumCard(entry: entry, style: style)
                        .padding(.top, 10)

                    widgetSmallAndAppsRow(smallEntry: smallEntry)

                    widgetAppTilesRow
                        .padding(.top, 6)

                    Spacer()

                    widgetDockBar
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func widgetMediumCard(entry: RecentClipsEntry, style: UIUserInterfaceStyle) -> some View {
        let cardSurface = style == .dark
            ? Color(red: 0.125, green: 0.137, blue: 0.129)
            : Color(red: 0.976, green: 0.965, blue: 0.929)
        return VStack(spacing: 6) {
            RecentClipsView(entry: entry, size: .medium)
                .padding(14)
                .frame(width: 364, height: 170)
                .background(cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(style == .dark ? 0.35 : 0.14), radius: 18, y: 8)
            Text("Pesto")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
        }
    }

    private func widgetSmallAndAppsRow(smallEntry: RecentClipsEntry) -> some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 6) {
                RecentClipsView(entry: smallEntry, size: .small)
                    .padding(12)
                    .frame(width: 170, height: 170)
                    .background(Color(red: 0.247, green: 0.490, blue: 0.306))
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
                Text("Pesto")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }

            VStack(spacing: 18) {
                HStack(spacing: 22) {
                    HomeAppTile(
                        title: "Pesto",
                        symbol: "doc.on.clipboard.fill",
                        tint: Color(red: 0.247, green: 0.490, blue: 0.306)
                    )
                    HomeAppTile(title: "Notes", symbol: "note.text", tint: .orange)
                }
                HStack(spacing: 22) {
                    HomeAppTile(title: "Safari", symbol: "safari.fill", tint: .blue)
                    HomeAppTile(title: "Mail", symbol: "envelope.fill", tint: .indigo)
                }
            }
            .frame(width: 170)
        }
    }

    private var widgetAppTilesRow: some View {
        HStack(spacing: 24) {
            HomeAppTile(title: "Photos", symbol: "photo.on.rectangle.angled", tint: .pink)
            HomeAppTile(title: "Calendar", symbol: "calendar", tint: .red)
            HomeAppTile(title: "Files", symbol: "folder.fill", tint: .cyan)
            HomeAppTile(title: "Shortcuts", symbol: "square.2.layers.3d", tint: .indigo)
        }
    }

    private var widgetDockBar: some View {
        HStack(spacing: 28) {
            HomeAppTile(title: "", symbol: "phone.fill", tint: .green)
            HomeAppTile(title: "", symbol: "message.fill", tint: .green)
            HomeAppTile(
                title: "",
                symbol: "doc.on.clipboard.fill",
                tint: Color(red: 0.247, green: 0.490, blue: 0.306)
            )
            HomeAppTile(title: "", symbol: "safari.fill", tint: .blue)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.bottom, 26)
    }

    private func renderAutoFillScreen(
        size: CGSize,
        scale: CGFloat,
        style: UIUserInterfaceStyle = .light
    ) async throws
    -> UIImage {
        let menu = QuickInsertMenu(set: showcaseSet(), now: now)
        return try await renderHosted(size: size, scale: scale, regular: false, style: style) {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    HostStatusBar(isPad: false)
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
                        Text("Flight PS 404 departs from…")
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
    let isPad: Bool

    var body: some View {
        HStack {
            Text(isPad ? "9:41  Tue 1 Dec" : "9:41")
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
        .padding(.top, isPad ? 10 : 18)
        .padding(.bottom, 8)
    }
}

private struct IPhoneMessagesChrome: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.blue)
                Spacer()
                VStack(spacing: 3) {
                    Circle()
                        .fill(Color(red: 0.247, green: 0.490, blue: 0.306))
                        .frame(width: 36, height: 36)
                        .overlay(Text("D").font(.headline).foregroundStyle(.white))
                    Text("Dana")
                        .font(.caption.weight(.semibold))
                }
                Spacer()
                Image(systemName: "video")
                    .font(.title3)
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)

            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Landing in Genoa at 18:40 — still bringing fresh basil?")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                    Spacer(minLength: 64)
                }
                HStack {
                    Spacer(minLength: 80)
                    Text("Always. Pine nuts are already toasted.")
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 18))
                }
                HStack {
                    Text("What gate are we at? Also send the dinner invite when you have a sec.")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                    Spacer(minLength: 64)
                }
                HStack {
                    Spacer(minLength: 80)
                    Text("On my way — checking Pesto now.")
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("iMessage")
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color(uiColor: .separator), lineWidth: 1)
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }
}

private struct IPadSplitMessagesChrome: View {
    var body: some View {
        HStack(spacing: 1) {
            IPhoneMessagesChrome()
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .systemBackground))
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Genoa Notes")
                        .font(.title2.bold())
                    Spacer()
                }
                Text("• Flight PS 404 · TLV → GOA")
                Text("• Gate B7 · Seat 14A")
                Text("• Dinner at Dana’s (Friday 7:00 pm)")
                Spacer()
            }
            .font(.title3)
            .padding(28)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
        }
        .background(Color(uiColor: .separator))
    }
}

private struct HomeAppTile: View {
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(tint.gradient)
                .frame(width: 60, height: 60)
                .overlay(
                    Image(systemName: symbol)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                )
            if !title.isEmpty {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }
        }
    }
}
