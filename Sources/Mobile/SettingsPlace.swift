// SPDX-License-Identifier: MIT

/// Where Settings is: a row of the iPad's sidebar and the pages opened on top of it. The iPhone reads the same place as
/// one path from its list, so a window that changes width keeps the page.
struct SettingsPlace: Equatable {
    private(set) var page: SettingsPage = .appearance
    var path: [LibraryModel.SettingsDestination] = []

    init() {}

    /// Where a link into Settings lands: its row, and the page on top of it when the row's own page is not meant.
    init(_ destination: LibraryModel.SettingsDestination) {
        switch destination {
        case .keyboard: page = .keyboard
        case .snippets: page = .snippets
        case .keyboardCollections: (page, path) = (.keyboard, [destination])
        case .sync: (page, path) = (.devices, [destination])
        case .insights, .backup: (page, path) = (.data, [destination])
        case .learnedRules: (page, path) = (.privacy, [destination])
        case .setupReview: (page, path) = (.support, [destination])
        }
    }

    /// A row of the sidebar starts at its own first page, not where the last one was left.
    mutating func choose(_ row: SettingsPage) {
        page = row
        path = []
    }

    /// The iPhone's path.
    var listPath: [LibraryModel.SettingsDestination] {
        get { (page.destination.map { [$0] } ?? []) + path }
        set {
            guard let first = newValue.first else {
                if page.destination != nil { page = .appearance }
                path = []
                return
            }
            let place = SettingsPlace(first)
            page = place.page
            path = place.path + newValue.dropFirst()
        }
    }
}
