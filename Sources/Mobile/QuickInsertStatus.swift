// SPDX-License-Identifier: MIT
import AuthenticationServices
import PestoCore
import SwiftUI

/// Whether AutoFill and Pesto's keyboard are on, read in one place for every screen that shows it. iOS can answer with
/// the state from before the trip to Settings for a second or two, so coming back asks more than once.
@MainActor
@Observable
final class QuickInsertStatus {
    struct Reader {
        var isAutoFillOn: @MainActor () async -> Bool
        var isKeyboardAdded: @MainActor () -> Bool

        static let live = Reader(
            isAutoFillOn: { await ASCredentialIdentityStore.shared.state().isEnabled },
            isKeyboardAdded: { PestoKeyboardPresence.isAdded }
        )
    }

    private(set) var isAutoFillOn = false
    private(set) var isKeyboardAdded = false
    @ObservationIgnored private let reader: Reader
    @ObservationIgnored private let pauses: [Duration]
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let watchPause: Duration
    /// The person just said yes to iOS's own question, and iOS may still answer no for a moment.
    @ObservationIgnored private var trustsGrant = false

    init(
        reader: Reader = .live, pauses: [Duration] = [.milliseconds(300), .milliseconds(700), .seconds(2)],
        patience: Duration = .seconds(1), watchPause: Duration = .seconds(5)
    ) {
        self.reader = reader
        self.pauses = pauses
        self.patience = patience
        self.watchPause = watchPause
    }

    var isAnyOn: Bool {
        isAutoFillOn || isKeyboardAdded
    }

    func refresh() async {
        let autoFill = await answeredInTime()
        set(autoFill: trustsGrant || (autoFill ?? isAutoFillOn), keyboard: reader.isKeyboardAdded())
    }

    /// iOS never answers when its AutoFill helper fails, and that wait cannot be cancelled, so it is left behind.
    private func answeredInTime() async -> Bool? {
        let (answers, answer) = AsyncStream.makeStream(of: Bool?.self, bufferingPolicy: .bufferingOldest(1))
        let reader = reader
        Task { await answer.yield(reader.isAutoFillOn()) }
        let limit = Task { [patience] in
            try? await Task.sleep(for: patience)
            answer.yield(nil)
        }
        defer { limit.cancel() }
        for await first in answers {
            return first
        }
        return nil
    }

    /// Reads now and again until iOS has settled.
    func follow() async {
        await refresh()
        for pause in pauses {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    /// Reads until iOS has settled, then now and then: beside iOS Settings in Split View nothing says it changed.
    func watch() async {
        await follow()
        while !Task.isCancelled {
            try? await Task.sleep(for: watchPause)
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    /// The person just said yes to iOS's own question: that is true at once, and only the last reading may differ.
    func turnedOnAutoFill() async {
        trustsGrant = true
        set(autoFill: true, keyboard: reader.isKeyboardAdded())
        for pause in pauses {
            try? await Task.sleep(for: pause)
        }
        trustsGrant = false
        await refresh()
    }

    private func set(autoFill: Bool, keyboard: Bool) {
        if isAutoFillOn != autoFill { isAutoFillOn = autoFill }
        if isKeyboardAdded != keyboard { isKeyboardAdded = keyboard }
    }
}

extension View {
    /// Keeps `status` current while this screen is in front, also after a trip to iOS Settings.
    func follows(_ status: QuickInsertStatus) -> some View {
        modifier(FollowsQuickInsertStatus(status: status))
    }
}

private struct FollowsQuickInsertStatus: ViewModifier {
    let status: QuickInsertStatus
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: scenePhase == .active) {
            if scenePhase == .active { await status.watch() }
        }
    }
}
