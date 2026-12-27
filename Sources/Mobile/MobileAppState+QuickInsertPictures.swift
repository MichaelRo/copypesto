// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import os
import PestoCore
import SwiftData

enum QuickInsertPicturesUse {
    case keyboard
    case none
}

struct QuickInsertPicturesPass {
    let set: QuickInsertSet
    let container: ModelContainer
    let target: QuickInsertTarget
    let key: SymmetricKey
    let makesNew: Bool
    let expectedGeneration: UInt64
}

/// The whole pictures the keyboard copies (ADR 0022). They are the slowest part of the set and the last one written: a
/// picture with no file yet is copied small.
extension MobileAppState {
    private nonisolated static let pictureLogger = Logger(
        subsystem: AppIdentity.logSubsystem, category: "QuickInsertPictures"
    )

    /// In the background with a few seconds left, `makesNew` is false: what left the set is removed, and the missing
    /// pictures wait for the app to come back.
    func syncQuickInsertPictures(_ pass: QuickInsertPicturesPass) {
        let target = pass.target
        let previous = quickInsertPictures
        previous?.cancel()
        let use = quickInsertPicturesUse(of: target)
        let store = target.pictures
        let sync = quickInsertPictureSync ?? Self.syncPicturesLoggingFailure
        quickInsertPicturesUse = nil
        quickInsertPictures = Task { [weak self] in
            await previous?.value
            guard let self, canCommitQuickInsert(expectedGeneration: pass.expectedGeneration) != nil else { return }
            switch use {
            case .none: store.removeAll()
            case .keyboard where pass.makesNew: await sync(pass.set, pass.container, store, pass.key)
            case .keyboard: return store.keepOnly(pass.set)
            }
            guard canCommitQuickInsert(expectedGeneration: pass.expectedGeneration) != nil else {
                return cleanupSidecarsIfInactive(target)
            }
            if !Task.isCancelled { quickInsertPicturesUse = use }
        }
    }

    func quickInsertPicturesUse(of target: QuickInsertTarget) -> QuickInsertPicturesUse {
        target.options().keyboardEnabled && target.isKeyboardAdded() ? .keyboard : .none
    }

    /// The person can add or remove the keyboard only in iOS Settings, and a background write leaves pictures to make.
    func reconcileQuickInsertPictures() {
        guard let target = quickInsert, target.isEnabled(), lastQuickInsertSet != nil,
              quickInsertPicturesUse != quickInsertPicturesUse(of: target) else { return }
        writeQuickInsert()
    }

    func quickInsertPicturesSettled() async {
        await quickInsertSettled()
        while let pictures = quickInsertPictures {
            await pictures.value
            if pictures == quickInsertPictures { return }
        }
    }

    @concurrent
    private static func syncPicturesLoggingFailure(
        for set: QuickInsertSet, in container: ModelContainer, store: QuickInsertPictureStore, key: SymmetricKey
    ) async {
        do {
            try store.sync(wanted: QuickInsertPictureStore.wanted(for: set, in: ModelContext(container)), with: key)
        } catch {
            pictureLogger
                .error("Quick-insert pictures not synced: \(error.localizedDescription, privacy: .public)")
            store.removeAll()
        }
    }
}
