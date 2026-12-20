// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The step between choosing a file of clips from an app Pesto has no reader for and the usual import preview: which
/// column is the text, when it was copied, what is pinned, or what one clip is in a text file. A column that is not
/// chosen is never read (`GenericFileMapping`).
struct OtherFileSheet: View {
    let fileName: String
    let file: GenericFile
    let onCancel: () -> Void
    let onContinue: (ClipboardAppLibrary) -> Void
    @State private var mapping: GenericFileMapping
    @State private var builtLibrary: ClipboardAppLibrary?

    init(
        fileName: String, file: GenericFile,
        onCancel: @escaping () -> Void, onContinue: @escaping (ClipboardAppLibrary) -> Void
    ) {
        self.fileName = fileName
        self.file = file
        self.onCancel = onCancel
        self.onContinue = onContinue
        _mapping = State(initialValue: GenericFileMapping.detected(for: file))
    }

    private var formatName: String {
        switch file.format {
        case .csv: "CSV file"
        case .json: "JSON file"
        case .text: "Text file"
        }
    }

    private var samples: [String] {
        GenericFileReader.sampleTexts(from: file, mapping: mapping, limit: 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import from \(fileName)").font(.title3.weight(.semibold))
                .accessibilityIdentifier(AccessibilityID.otherFileSheet)
            Text("\(formatName). Check what Pesto found before importing.").pestoCaption()
            if file.format == .text {
                Picker("One clip is", selection: $mapping.separator) {
                    Text("A block between blank lines").tag(TextSeparator.blankLine)
                    Text("A single line").tag(TextSeparator.line)
                    Text("A block between lines of dashes").tag(TextSeparator.dashes)
                }
            } else {
                columnPicker("Text of the clip", selection: $mapping.textColumn)
                optionalColumnPicker("When it was copied", selection: $mapping.dateColumn)
                optionalColumnPicker("Keep as pinned", selection: $mapping.pinnedColumn)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                    Text(sample).lineLimit(1).truncationMode(.tail).font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let found = builtLibrary {
                Text(summary(found)).font(.callout)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading clips\u{2026}").font(.callout).pestoQuiet()
                }
            }
            Text("Text only. Secrets are masked as they would be on a copy, and clips you already have are skipped.")
                .pestoCaption()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button("Continue") {
                    if let found = builtLibrary { onContinue(found) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(builtLibrary?.records.isEmpty ?? true)
                .accessibilityIdentifier(AccessibilityID.otherFileContinueButton)
            }
        }
        .padding(20)
        .frame(width: 470)
        .task(id: mapping) {
            builtLibrary = nil
            let currentFile = file
            let currentMapping = mapping
            let result = await Task.detached(priority: .userInitiated) {
                GenericFileReader.library(from: currentFile, mapping: currentMapping)
            }.value
            guard !Task.isCancelled else { return }
            builtLibrary = result
        }
    }

    private func summary(_ found: ClipboardAppLibrary) -> String {
        guard found.skipped > 0 else { return CountText.clips(found.records.count) + "." }
        return CountText
            .clips(found.records.count) + ", " + String(localized: "\(found.skipped) left out (empty or too large).")
    }

    private func columnPicker(_ title: LocalizedStringKey, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(file.columns.enumerated()), id: \.offset) { index, name in
                Text(name.isEmpty ? "Column \(index + 1)" : name).tag(index)
            }
        }
    }

    private func optionalColumnPicker(_ title: LocalizedStringKey, selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text("Not used").tag(Int?.none)
            ForEach(Array(file.columns.enumerated()), id: \.offset) { index, name in
                Text(name.isEmpty ? "Column \(index + 1)" : name).tag(Int?.some(index))
            }
        }
    }
}
