// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData

/// The Recent Clips widget's snapshot (ADR 0023), backed by Core's `WidgetSnapshotKeeper`: kept only while a Pesto
/// widget is installed, rewritten after history changes one write at a time, re-checked after reading so a widget
/// removed mid-write never recreates the file or key, and emptied at once by Clear History or History Lock.
extension MobileAppState {
    func startWidget(container: ModelContainer) {
        rebuildWidgetKeeper(container: container)
        Task { await refreshWidgetPresence() }
    }

    func rebuildWidgetKeeper(container: ModelContainer? = nil) {
        widgetKeeper?.stop()
        widgetKeeper = nil
        guard let target = widget, let activeContainer = container ?? historyContainer else { return }
        let keeperTarget = WidgetSnapshotKeeper.Target(
            file: target.file,
            keys: target.keys,
            isInstalled: { await target.isInstalled() },
            reload: target.reload
        )
        let inputs = WidgetSnapshotKeeper.Inputs(
            gate: { [weak self] in
                guard let self, let current = self.widget, current.isEnabled() else { return .disabled }
                return self.historyLock.holdsOutsideSurfaces ? .locked : .clips
            },
            theme: { Self.widgetTheme() },
            canRead: { [weak self] in self?.keyRecoveryState == nil },
            sourceProvider: { [weak self] in
                let peers = self?.peerDeviceNames ?? [:]
                let device = CardFootLineView.device
                #if DEBUG
                let readHook = self?.widgetReadHook
                #endif
                return { item in
                    #if DEBUG
                    readHook?()
                    #endif
                    return CardFootLine.source(
                        CardFootLine.origin(of: item, peerDeviceNames: peers), device: device
                    ).name
                }
            },
            sourceAppProvider: { [weak self] in
                let catalogColors = self?.sourceApps.colorsByBundleID ?? [:]
                return { Self.sourceAppLook(of: $0, catalogColors: catalogColors) }
            },
            now: { [weak self] in self?.clock() ?? .now },
            expiresAt: { [weak self] now in self?.historyLock.outsideExpiresAt(at: now) },
            appIcon: { [weak self] bundleID in self?.appIcon(bundleID) }
        )
        let keeper = WidgetSnapshotKeeper(target: keeperTarget, container: activeContainer, inputs: inputs)
        keeper.observeHistory()
        widgetKeeper = keeper
    }

    /// Asks iOS whether a Pesto widget is installed and updates or removes the snapshot and key.
    func refreshWidgetPresence() async {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        await widgetKeeper?.refreshPresence()
    }

    func widgetHistoryChanged() {
        widgetKeeper?.historyChanged()
    }

    /// Writes the snapshot of what the store holds now, after any write still running.
    func writeWidget() async {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        await widgetKeeper?.write()
    }

    /// Clear History: nothing it removed may stay on the Home Screen, so an empty snapshot is written before anything
    /// is chosen again.
    func emptyWidget() async {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        await widgetKeeper?.empty()
    }

    func performWidgetEmpty() {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        widgetKeeper?.emptyNow()
    }

    func removeWidget() {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        widgetKeeper?.remove()
    }

    static func widgetTheme(from defaults: UserDefaults = AppDefaults.store) -> WidgetSnapshot.Theme {
        WidgetSnapshot.Theme.resolve(
            accent: defaults.value(for: Setting.accentColorHex), theme: defaults.value(for: Setting.appTheme),
            darkTheme: defaults.value(for: Setting.appThemeDark)
        )
    }
}
