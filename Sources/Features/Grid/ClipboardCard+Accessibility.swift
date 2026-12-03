// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipboardCard {
    /// What VoiceOver says about this card when it is not covered: built from what the card shows.
    var accessibility: CardAccessibility {
        let preview: String = if item.type == .file {
            FileClip.spokenDescription(of: item.displayPreviewText, missingCount: missingFileCount)
        } else {
            item.gridPreview
        }
        let expiry = item.expiresAt
        return CardAccessibility(
            type: item.type,
            sourceName: item.isRemote ? nil : item.sourceAppName,
            preview: preview,
            isHiddenSensitive: isBlurredAsSensitive || isCoveredForPrivacy,
            isPinned: item.isPinned,
            hotkeySlot: item.pinnedHotkeyIndex,
            burnsAfterPaste: expiry == .distantPast,
            expiresAt: expiry == .distantPast ? nil : expiry,
            tags: item.tags,
            collectionName: item.collectionID.flatMap { id in availableCollections.first { $0.id == id }?.name },
            isRemote: item.isRemote,
            age: CardAge.interval(for: item, inCollection: showsFirstCopyTime),
            isSelected: isSelected,
            title: personTitle,
            pageTitle: faceLinkTitle,
            secretCategory: item.sensitivity,
            mark: markDisplay?.spoken
        )
    }
}
