// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

/// Accepts drags from other apps (Split View, Slide Over, Files, Safari, Photos) onto the library canvas while
/// rejecting Pesto's own clip and collection drags so internal drags never light up the external drop banner.
struct LibraryExternalDropDelegate: DropDelegate {
    let isLocked: () -> Bool
    @Binding var isTargeted: Bool
    let onDrop: ([NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        guard !isLocked(), !isOwnDrag(info) else { return false }
        return info.hasItemsConforming(to: ClipDrag.externalDropTypes)
    }

    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info) else { return }
        isTargeted = true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info) else {
            if isTargeted { isTargeted = false }
            return nil
        }
        if !isTargeted { isTargeted = true }
        return DropProposal(operation: .copy)
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard !isLocked(), !isOwnDrag(info) else { return false }
        return onDrop(info.itemProviders(for: ClipDrag.externalDropTypes))
    }

    private func isOwnDrag(_ info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [ClipDrag.clipIDType, ClipDrag.collectionIDType])
    }
}

/// Visual drop-in indicator over the library grid when another app drags content over Pesto.
struct LibraryExternalDropOverlay: View {
    let isTargeted: Bool
    let targetCollectionName: String?
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        ZStack(alignment: .top) {
            if isTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(accent.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(accent, lineWidth: DragVisualTokens.targetBorderWidth)
                    )
                    .padding(8)
                    .transition(.opacity)

                Label(pillLabel, systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(accent.opacity(0.65), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(Motion.animation(.pestoQuick), value: isTargeted)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pillLabel: String {
        if let targetCollectionName {
            return String(localized: "Drop to Save in \(targetCollectionName)")
        }
        return String(localized: "Drop to Save Clip")
    }
}

struct LibraryExternalDropModifier: ViewModifier {
    let isHistoryLocked: Bool
    let isLocked: () -> Bool
    let targetCollectionName: String?
    let onDrop: ([NSItemProvider]) -> Bool
    @State private var isTargeted = false
    @State private var commitCount = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                LibraryExternalDropOverlay(
                    isTargeted: isTargeted && !isHistoryLocked,
                    targetCollectionName: targetCollectionName
                )
            }
            .onChange(of: isHistoryLocked) { _, locked in
                if locked { isTargeted = false }
            }
            .onDrop(
                of: ClipDrag.externalDropTypes,
                delegate: LibraryExternalDropDelegate(
                    isLocked: isLocked,
                    isTargeted: $isTargeted,
                    onDrop: { providers in
                        let accepted = onDrop(providers)
                        if accepted { commitCount &+= 1 }
                        return accepted
                    }
                )
            )
            .sensoryFeedback(.selection, trigger: isTargeted) { _, new in new }
            .sensoryFeedback(.impact(weight: .light), trigger: commitCount)
    }
}
