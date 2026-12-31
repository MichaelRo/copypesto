// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - Drag preview & native drag session

extension ClipboardCard {
    /// Whether the drag preview must conceal clip content (secrets, NSFW, Always Cover, privacy blur, pending scan,
    /// or locked history).
    var isDragPreviewConcealed: Bool {
        hidesItsContent || waitsForVerdict || item.analysisPending || !previewsAllowed
    }

    /// Safe single-line title for the compact drag platter. Under screen-share/privacy cover, pending scan, or locked
    /// history, never distinguishes `"Secret"` from `"Hidden clip"` (`CoverFacts`, ADR 0003).
    var dragPreviewTitle: String {
        guard isDragPreviewConcealed else { return dragPreviewSummary }
        if isCoveredForPrivacy || waitsForVerdict || item.analysisPending || !previewsAllowed {
            return String(localized: "Hidden clip")
        }
        return item.sensitivityRaw != nil ? String(localized: "Secret") : String(localized: "Hidden clip")
    }

    /// Compact opaque drag platter (~188×40 pt) so dragging a full-size card over 24 pt collection chips never
    /// obscures the drop targets, and never renders unmasked secret, NSFW, pending, or privacy-covered content.
    var compactDragPreview: some View {
        let concealed = isDragPreviewConcealed
        return HStack(spacing: 8) {
            dragPreviewLeading(concealed: concealed)
            Text(dragPreviewTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 200, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.opaqueSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
        )
        .padding(2)
    }

    @ViewBuilder
    private func dragPreviewLeading(concealed: Bool) -> some View {
        if concealed {
            Image(systemName: "lock.fill")
                .font(.caption.weight(.semibold))
                .pestoQuiet()
                .frame(width: 22, height: 22)
        } else if item.type == .color, let swatch = Color(hex: item.displayPreviewText) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(swatch)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5)
                )
                .frame(width: 22, height: 22)
        } else if item.type == .image, let thumb = shownThumbnail {
            Image(nsImage: thumb.image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else {
            Image(systemName: item.type.presentation.symbolName)
                .font(.caption.weight(.semibold))
                .pestoQuiet()
                .frame(width: 22, height: 22)
        }
    }

    private var dragPreviewSummary: String {
        if let title = item.customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        let flattened = item.displayPreviewText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return flattened.isEmpty ? item.type.presentation.label : flattened
    }

    func buildNativeDragSession(origin: NSPoint, scale: CGFloat) -> CardDragSession? {
        let preview = compactDragPreview
        let style = CardDragPayloadBuilder.PlatterStyle(
            colorScheme: colorScheme,
            layoutDirection: layoutDirection,
            surface: surface,
            accent: accent,
            accentLabel: accentLabel,
            scale: scale
        )
        return actions.buildDragSession?(item, origin) { count in
            CardDragPayloadBuilder.renderPlatter(preview: preview, count: count, style: style)
        }
    }

    static func offersFileRepresentation(for item: ClipboardItem) -> Bool {
        item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered
    }

    /// Registers this card's drag factory with the single shelf-level `CardDragCoordinator` (P1-1).
    func registerDragProvider() {
        let allowed = concealment.allowsDrag && !isRenamingTitle
        dragCoordinator?.registerProvider(
            id: item.id,
            token: menuToken,
            isAllowed: { allowed },
            makeSession: { origin, scale in
                closeDetailForGood()
                return buildNativeDragSession(origin: origin, scale: scale)
            }
        )
    }

    /// Registers/unregisters this card's O(1) hover listener on `ShelfScrollState` strictly while the pointer is
    /// inside this card or a detail popover is active (P0-5). Refreshed from `body` so closures always capture current
    /// concealment and suppression state.
    func syncHoverScrollListener() {
        guard let scrollState else { return }
        if rawHover.isInside || isHovered || showDetailPopover || revealsDetail {
            scrollState.registerHoverListener(id: item.id, .init(
                token: menuToken,
                onHoverArmedChanged: { armed in
                    let effective = rawHover.update(pointerMoved: armed)
                    if isHovered != effective { isHovered = effective }
                    restartDetailPopoverTimer()
                },
                onMenuOpened: {
                    guard isHovered || rawHover.isInside || showDetailPopover else { return }
                    closeDetailForGood()
                },
                onScrollingChanged: {
                    restartDetailPopoverTimer()
                }
            ))
        } else {
            scrollState.unregisterHoverListener(id: item.id, token: menuToken)
        }
    }

    @ViewBuilder
    func popoverContent(for kind: PopoverKind) -> some View {
        switch kind {
        case let .jwt(result):
            JWTDecodePopover(result: result) { copyDecodedPayload($0) }
                .onAppear {
                    actions.decodePopoverKeys?(DecodePopoverKeys(
                        close: { self.activePopover = nil },
                        copy: { copyDecodedPayload() }
                    ))
                }
                .onDisappear { actions.decodePopoverKeys?(nil) }
                .onExitCommand { self.activePopover = nil }
        case .note:
            NotePopover(
                noteText: $noteText,
                onRemove: item.userNote == nil ? nil : {
                    edit { $0.userNote = nil }
                    activePopover = nil
                }
            ) {
                let trimmed = noteText.trimmingCharacters(in: .whitespaces)
                edit { $0.userNote = trimmed.isEmpty ? nil : trimmed }
                activePopover = nil
            }
        case .tag:
            TagPopover(tagText: $tagText) {
                let trimmed = tagText.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty, !item.tags.contains(trimmed) {
                    edit { clip in
                        var updated = clip.tags
                        updated.append(trimmed)
                        clip.tags = updated
                    }
                }
                activePopover = nil
            }
        }
    }
}

extension View {
    func gatedDrag(
        allowed: Bool,
        itemID: UUID,
        coordinator: CardDragCoordinator?,
        makeSession: @escaping (NSPoint, CGFloat) -> CardDragSession?
    )
    -> some View {
        background {
            CardDragAnchor(
                itemID: itemID,
                coordinator: coordinator,
                isAllowed: { allowed },
                makeSession: makeSession
            )
        }
    }
}
