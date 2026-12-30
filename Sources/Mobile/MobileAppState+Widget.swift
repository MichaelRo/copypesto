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
            theme: { WidgetSnapshot.Theme.current() },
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
            appIcon: { [weak self] bundleID in self?.appIcon(bundleID) },
            writesProactively: true
        )
        let keeper = WidgetSnapshotKeeper(target: keeperTarget, container: activeContainer, inputs: inputs)
        keeper.observeHistory()
        widgetKeeper = keeper
    }

    private func readyWidgetKeeper() -> WidgetSnapshotKeeper? {
        if widgetKeeper == nil { rebuildWidgetKeeper() }
        return widgetKeeper
    }

    /// Asks iOS whether a Pesto widget is installed and updates or removes the snapshot and key.
    func refreshWidgetPresence() async {
        await readyWidgetKeeper()?.refreshPresence()
    }

    func widgetHistoryChanged() {
        widgetKeeper?.historyChanged()
    }

    /// Strips deleted, covered, or newly secret clips from the widget snapshot immediately (0 ms privacy enforcement)
    /// and schedules a debounced full backfill.
    func narrowWidget(removingClipIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        readyWidgetKeeper()?.narrow(removingClipIDs: ids)
    }

    /// Strips a newly locked collection (and all clips belonging to it) from the widget snapshot immediately and
    /// schedules a debounced full backfill.
    func narrowWidget(removingCollectionID id: UUID, clipIDs: Set<UUID> = []) {
        readyWidgetKeeper()?.narrow(removingCollectionID: id, clipIDs: clipIDs)
    }

    /// Writes the snapshot of what the store holds now, after any write still running.
    func writeWidget() async {
        await readyWidgetKeeper()?.write()
    }

    /// Clear History: nothing it removed may stay on the Home Screen, so an empty snapshot is written before anything
    /// is chosen again.
    func emptyWidget() async {
        await readyWidgetKeeper()?.empty()
    }

    func performWidgetEmpty() {
        readyWidgetKeeper()?.emptyNow()
    }

    func removeWidget() {
        readyWidgetKeeper()?.remove()
    }
}
