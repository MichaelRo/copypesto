// SPDX-License-Identifier: MIT
import SwiftUI

extension EnvironmentValues {
    /// The iPad page a section is on; nil in the iPhone's one list.
    @Entry var settingsPage: SettingsPage?
}

/// The iPad's Settings, one page per row of its sidebar. The iPhone shows the same sections in one list.
enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance, history, privacy, devices, keyboard, snippets, data, support

    var id: Self {
        self
    }

    var title: LocalizedStringKey {
        switch self {
        case .appearance: "Appearance"
        case .history: "History & Capture"
        case .privacy: "Privacy"
        case .devices: "Sync & Devices"
        case .keyboard: "Keyboard & AutoFill"
        case .snippets: "Snippets"
        case .data: "Data"
        case .support: "Support"
        }
    }

    var symbol: String {
        switch self {
        case .appearance: "paintpalette"
        case .history: "clock.arrow.circlepath"
        case .privacy: "lock.shield"
        case .devices: "laptopcomputer.and.iphone"
        case .keyboard: "keyboard"
        case .snippets: "curlybraces"
        case .data: "externaldrive"
        case .support: "questionmark.circle"
        }
    }

    /// Where a link into Settings lands: its row, and the page on top of it when the row's own page is not meant.
    static func place(of destination: LibraryModel.SettingsDestination)
        -> (page: SettingsPage, path: [LibraryModel.SettingsDestination])
    {
        switch destination {
        case .keyboard: (.keyboard, [])
        case .snippets: (.snippets, [])
        case .sync: (.devices, [.sync])
        case .insights, .backup: (.data, [destination])
        case .learnedRules: (.privacy, [.learnedRules])
        case .setupReview: (.support, [.setupReview])
        }
    }
}
