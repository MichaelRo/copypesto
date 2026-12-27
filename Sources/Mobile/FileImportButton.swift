// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers

/// A button with its own file picker. One picker shared by several buttons has to remember which one asked, and SwiftUI
/// puts the picker away before it hands over the file.
struct FileImportButton: View {
    let title: LocalizedStringKey
    let types: [UTType]
    let open: (URL) -> Void
    @State private var isPicking = false

    var body: some View {
        Button(title) { isPicking = true }
            .presentsInSettings(isPicking)
            .fileImporter(isPresented: $isPicking, allowedContentTypes: types) { result in
                if case let .success(url) = result { open(url) }
            }
    }
}
