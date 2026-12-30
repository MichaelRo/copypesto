// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The app in front, then the three others copied from most this week; any of them can be switched on to show only
/// that app's clips.
struct AppChipsRow: View {
    @Environment(AppState.self) private var appState: AppState
    @AppStorage(Setting.pinnedAppChipBundleIDs) private var pinnedAppChipsRaw: String
    @AppStorage(Setting.additionalExcludedBundleIDs) private var additionalExcludedIDsRaw: String
    let recent: [SourceApp]
    let frontmost: SourceApp?
    var allApps: [SourceApp] = []
    /// When the user has custom collections on the bar, app chips show only their icon at rest so the collections have
    /// room; when there are no collections, app chips show their names at rest too.
    var collapsesLabels = true
    /// Floating hover pill model owned by `CommandBarView`, so hovering an inactive chip reveals its name without
    /// shifting neighboring chips or re-evaluating the bar.
    var hoverModel: AppChipHoverModel?

    static let spacing: CGFloat = 8

    static func scrollID(_ bundleID: String) -> AnyHashable {
        AnyHashable("app-chip-\(bundleID)")
    }

    /// The row, in order. The command bar publishes the same list to `AppState.appChips` for ⌥⌘[ and ⌥⌘].
    static func chips(
        recent: [SourceApp], frontmost: SourceApp?, allApps: [SourceApp] = [], pinnedBundleIDs: [String] = []
    )
    -> [SourceApp] {
        AppChips.chips(
            frontmost: frontmost,
            recent: recent,
            ownBundleID: Bundle.main.bundleIdentifier,
            pinnedBundleIDs: pinnedBundleIDs,
            knownApps: allApps,
            resolveAppName: installedAppName
        )
    }

    private var chips: [SourceApp] {
        Self.chips(
            recent: recent,
            frontmost: frontmost,
            allApps: allApps,
            pinnedBundleIDs: AppChips.pinnedIDs(from: pinnedAppChipsRaw)
        )
    }

    private static func installedAppName(for bundleID: String) -> String? {
        InstalledAppNameCache.shared.name(for: bundleID)
    }

    var body: some View {
        let currentChips = chips
        if !currentChips.isEmpty {
            row(currentChips)
        }
    }

    private func row(_ currentChips: [SourceApp]) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(currentChips, id: \.bundleID) { app in
                chip(app, in: currentChips)
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: appState.isOverlayVisible) { hoverModel?.clear() }
        .onChange(of: appState.isPinnedWindowVisible) { hoverModel?.clear() }
        .onChange(of: appState.isSearchActive) { hoverModel?.clear() }
        .onChange(of: appState.isHistoryLocked) { hoverModel?.clear() }
        .onChange(of: appState.isDragging) { _, dragging in if dragging { hoverModel?.clear() } }
        .onChange(of: collapsesLabels) { _, collapses in if !collapses { hoverModel?.clear() } }
        .onChange(of: appState.appChipFilter) { _, filter in hoverModel?.updateActiveFilter(filter) }
        .onChange(of: currentChips.map(\.bundleID)) {
            hoverModel?.syncChips(currentChips, activeFilter: appState.appChipFilter)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            hoverModel?.clear()
        }
        .onDisappear { hoverModel?.clear() }
    }

    private func chip(_ app: SourceApp, in currentChips: [SourceApp]) -> some View {
        let isActive = appState.appChipFilter.contains(app.bundleID)
        let isPinned = AppChips.pinnedIDs(from: pinnedAppChipsRaw).contains(app.bundleID)
        return PestoChip(
            label: app.name, icon: "app.badge.checkmark",
            iconImage: SourceIconCache.shared.image(forBundleID: app.bundleID), isActive: isActive,
            collapsesLabel: collapsesLabels,
            suppressesHelp: collapsesLabels && !isActive && hoverModel != nil,
            helpText: isActive
                ? String(localized: "Showing clips from \(app.name), click to remove")
                : String(localized: "Show clips from \(app.name)"),
            onFocusChange: { focused in
                hoverModel?.setFocused(bundleID: focused ? app.bundleID : nil)
            },
            action: {
                hoverModel?.clear()
                toggleFilter(for: app.bundleID)
            }
        )
        .id(Self.scrollID(app.bundleID))
        .anchorPreference(key: AppChipAnchorKey.self, value: .bounds) { [app.bundleID: $0] }
        .onHover { hovering in
            hoverModel?.hoverChanged(
                bundleID: app.bundleID,
                isHovering: hovering,
                collapsesLabels: collapsesLabels,
                chips: currentChips,
                activeFilter: appState.appChipFilter
            )
        }
        .contextMenu {
            Button {
                hoverModel?.clear()
                toggleFilter(for: app.bundleID)
            } label: {
                Label(
                    isActive ? "Clear \(app.name) Filter" : "Show Only \(app.name)",
                    systemImage: isActive
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle"
                )
            }
            Button {
                hoverModel?.clear()
                pinnedAppChipsRaw = AppChips.togglePinned(app.bundleID, in: pinnedAppChipsRaw)
            } label: {
                Label(isPinned ? "Unpin App" : "Pin App", systemImage: isPinned ? "pin.slash" : "pin")
            }
            if !ExclusionRules.defaultExcludedBundleIDs.contains(app.bundleID) {
                Divider()
                Button(role: .destructive) {
                    hoverModel?.clear()
                    ignoreCopies(from: app.bundleID)
                } label: {
                    Label("Ignore Copies from \(app.name)", systemImage: "eye.slash")
                }
            }
        }
        .accessibilityIdentifier(AccessibilityID.appChip(app.bundleID))
    }

    private func toggleFilter(for bundleID: String) {
        if appState.appChipFilter.contains(bundleID) {
            appState.appChipFilter.remove(bundleID)
        } else {
            appState.appChipFilter.insert(bundleID)
        }
    }

    private func ignoreCopies(from bundleID: String) {
        var additions = ExclusionRules.userAdditions(from: additionalExcludedIDsRaw).sorted()
        if !additions.contains(bundleID) {
            additions.append(bundleID)
            additionalExcludedIDsRaw = additions.sorted().joined(separator: ", ")
        }
        pinnedAppChipsRaw = AppChips.removePinned(bundleID, in: pinnedAppChipsRaw)
        appState.appChipFilter.remove(bundleID)
    }
}

@MainActor
private final class InstalledAppNameCache {
    static let shared = InstalledAppNameCache()

    private var names: [String: String?] = [:]
    private var observers: [any NSObjectProtocol] = []

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification
        ] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.names.removeAll(keepingCapacity: true) }
            }
            observers.append(token)
        }
    }

    func name(for bundleID: String) -> String? {
        if let cached = names[bundleID] { return cached }
        let resolved: String? = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { url in
            FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        if names.count >= 256 { names.removeAll(keepingCapacity: true) }
        names[bundleID] = resolved
        return resolved
    }
}
