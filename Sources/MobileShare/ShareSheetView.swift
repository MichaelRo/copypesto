// SPDX-License-Identifier: MIT
import PestoExtensionCore
import SwiftUI

struct ShareSheetView: View {
    let model: ShareModel

    private static let accent = BrandAccent.color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                if case let .ready(preview) = model.phase {
                    Button {
                        Task { await model.save() }
                    } label: {
                        Text(preview.opensAppOnSave ? "Import in Pesto" : "Save to Pesto")
                            .font(.headline)
                            .foregroundStyle(colorScheme == .dark ? Color.black.opacity(0.88) : Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Self.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(ShareActionButtonStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Save to Pesto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.cancel() }
                        .disabled(model.phase == .saved)
                }
            }
        }
        .tint(Self.accent)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .reading:
            HStack(spacing: 10) {
                ProgressView()
                Text("Preparing preview\u{2026}")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .background(cardBackground)
        case let .ready(preview):
            VStack(spacing: 12) {
                previewCard(preview)
                if !preview.opensAppOnSave, !model.collections.isEmpty {
                    collectionPicker
                }
            }
        case .saved:
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Self.accent)
                    .accessibilityHidden(true)
                Text(model.opensAppAfterSave ? "Opening Pesto\u{2026}" : "Saved to Pesto")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .background(cardBackground)
        case let .refused(message):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle")
                    .font(.title)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(cardBackground)
        }
    }

    private func previewCard(_ preview: ShareModel.Preview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let image = preview.previewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel(preview.title)
            }
            switch preview.kind {
            case .picture:
                EmptyView()
            case .pdf:
                metadataRow(symbol: "doc.text.fill", title: preview.title, detail: preview.detail)
            case let .file(symbolName):
                metadataRow(symbol: symbolName, title: preview.title, detail: preview.detail)
            case let .link(host):
                metadataRow(symbol: "link", title: host ?? preview.title, detail: preview.title)
            case .text:
                Text(preview.title)
                    .font(.body)
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            footerLine(preview)
        }
        .padding(14)
        .background(cardBackground)
    }

    private func metadataRow(symbol: String, title: String, detail: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Self.accent)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func footerLine(_ preview: ShareModel.Preview) -> some View {
        let label = switch preview.kind {
        case .text: String(localized: "Text")
        case .link: String(localized: "Link")
        case .picture: String(localized: "Image")
        case .pdf: String(localized: "PDF")
        case .file: String(localized: "File")
        }
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            if case .picture = preview.kind, let detail = preview.detail {
                Text("\u{00B7} \(detail)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var collectionPicker: some View {
        let selected = model.collections.first { $0.id == model.selectedCollectionID }
        return Menu {
            Button {
                model.selectedCollectionID = nil
            } label: {
                Label("All History", systemImage: "tray.full")
            }
            ForEach(model.collections) { entry in
                Button {
                    model.selectedCollectionID = entry.id
                } label: {
                    if CollectionSymbol.isEmoji(entry.symbolName) {
                        Text("\(entry.symbolName) \(entry.name)")
                    } else {
                        Label(entry.name, systemImage: entry.symbolName)
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                let symbol = selected?.symbolName ?? "tray.full"
                Group {
                    if CollectionSymbol.isEmoji(symbol) {
                        Text(symbol)
                    } else {
                        Image(systemName: symbol).foregroundStyle(Self.accent)
                    }
                }
                .frame(width: 22)
                .accessibilityHidden(true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Collection")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(selected?.name ?? String(localized: "All History"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                } else {
                    Text("Collection")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(selected?.name ?? String(localized: "All History"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(cardBackground)
        }
        .accessibilityLabel(Text("Collection: \(selected?.name ?? String(localized: "All History"))"))
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.75)
            }
    }
}

private struct ShareActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}
