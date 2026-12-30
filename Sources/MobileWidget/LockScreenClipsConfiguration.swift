// SPDX-License-Identifier: MIT
import AppIntents
import PestoExtensionCore
import WidgetKit

/// Per-widget source and action. The old disclosure parameter stays in the intent schema for installed widgets.
struct LockScreenClipsConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Lock Screen Clips"
    static let description = IntentDescription(
        "Choose which clips to show and what the widget does when selected."
    )

    @Parameter(
        title: "Show Clips on Lock Screen",
        description: "Shows clip text on a locked device. Secrets are never shown.",
        default: false
    ) var showsClipsOnLockScreen: Bool

    @Parameter(title: "When Chosen", default: .copy) var tapAction: LockScreenTapChoice

    @Parameter(title: "Show", default: .recent) var source: WidgetSourceChoice

    @Parameter(title: "Collection") var collection: WidgetCollectionEntity?

    static var parameterSummary: some ParameterSummary {
        When(\.$source, .equalTo, WidgetSourceChoice.collection) {
            Summary {
                \.$tapAction
                \.$source
                \.$collection
            }
        } otherwise: {
            Summary {
                \.$tapAction
                \.$source
            }
        }
    }

    init() {}

    init(
        showsClipsOnLockScreen: Bool = false,
        tapAction: LockScreenTapChoice = .copy,
        source: WidgetSourceChoice = .recent,
        collection: WidgetCollectionEntity? = nil
    ) {
        self.showsClipsOnLockScreen = showsClipsOnLockScreen
        self.tapAction = tapAction
        self.source = source
        self.collection = collection
    }

    var clipAction: LockScreenWidgetContent.Action {
        tapAction.action
    }

    var clipSource: WidgetClipSource {
        switch source {
        case .recent: .recent
        case .pinned: .pinned
        case .collection: .collection(collection?.id)
        }
    }
}

enum LockScreenTapChoice: String, AppEnum {
    case copy
    case openPesto
    case openClip

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [LockScreenTapChoice: DisplayRepresentation] = [
        .copy: "Copy Clip",
        .openPesto: "Open Pesto",
        .openClip: "Open Clip"
    ]

    var action: LockScreenWidgetContent.Action {
        switch self {
        case .copy: .copy
        case .openPesto: .openPesto
        case .openClip: .openClip
        }
    }
}
