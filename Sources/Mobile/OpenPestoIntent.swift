// SPDX-License-Identifier: MIT
import AppIntents

struct OpenPestoIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Pesto"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        .result()
    }
}
