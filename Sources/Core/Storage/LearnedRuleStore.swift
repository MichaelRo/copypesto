// SPDX-License-Identifier: MIT
import Foundation
import os
import Synchronization

/// Where what Pesto learned from a person's sensitivity choices lives (ADR 0090): one sealed file in the support
/// folder,
/// never synced, backed up, exported or shared with an extension. Read once, lazily; a copy reads the rules from memory
/// and never writes, and a choice writes the whole file off the calling thread.
public final class LearnedRuleStore: Sendable {
    public static let shared = LearnedRuleStore()
    public static let didChange = AppIdentity.notificationName("learnedSensitivityRulesDidChange")

    /// How long a failed key read waits before the next copy tries again, so a locked Keychain is not asked per copy.
    static let retryInterval: TimeInterval = 30

    private struct State {
        var rules = LearnedSensitivityRules.empty
        var loaded = false
        var lastFailedLoad: Date?
    }

    private let state = Mutex(State())
    private let file: SealedFile
    private let keyProbe: @Sendable () throws -> Void
    private let isEnabled: @Sendable () -> Bool
    private let clock: @Sendable () -> Date
    private let writer = DispatchQueue(label: "net.copypesto.pesto.learned-rules", qos: .utility)
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "LearnedRules")

    /// - Parameters:
    ///   - keyProbe: reads the install key; when it throws the file is kept and nothing is written over it (a Keychain
    ///     error is not a missing key).
    public init(
        fileURL: URL = AppPaths.supportDirectory.appendingPathComponent("learned-sensitivity.sealed"),
        encryption: BlobEncryption = BlobEncryption(),
        isEnabled: @escaping @Sendable () -> Bool = { AppDefaults.store.value(for: Setting.learnsFromChoices) },
        keyProbe: (@Sendable () throws -> Void)? = nil,
        clock: @escaping @Sendable () -> Date = { .now }
    ) {
        file = SealedFile(url: fileURL, encryption: encryption)
        self.keyProbe = keyProbe ?? { _ = try encryption.loadOrCreateKey() }
        self.isEnabled = isEnabled
        self.clock = clock
    }

    /// Whether a choice teaches and a copy is judged with the rules ("Learn from my choices").
    public var learns: Bool {
        isEnabled()
    }

    /// Every rule, for Settings.
    public func all() -> LearnedSensitivityRules {
        state.withLock { loadIfNeeded(&$0) }
    }

    /// The rules a copy is judged with: none while learning is off.
    public func applied() -> LearnedSensitivityRules {
        isEnabled() ? all() : .empty
    }

    /// Applies what a choice taught, or what undoing it takes back. False when the file could not be read, so nothing
    /// is written over rules this process has not seen.
    @discardableResult
    public func apply(_ change: LearnedRuleChange) -> Bool {
        guard !change.isEmpty else { return true }
        return update { $0.applying(change) }
    }

    /// Cover this site, added by hand in Settings (ADR 0093). False when learning is off or the text is no site.
    @discardableResult
    public func coverSite(_ typed: String) -> Bool {
        guard learns, LearnedSensitivityJudge.siteKey(from: typed) != nil else { return false }
        return apply(LearnedSensitivityJudge.change(coveringSite: typed, rules: all(), at: clock()))
    }

    /// Always cover clips from this app, from the menu command or added by hand in Settings (ADR 0093). Returns the
    /// change so the menu command can keep it with its Undo step; nil when learning is off or nothing was written.
    @discardableResult
    public func coverApp(bundleID: String, name: String?) -> LearnedRuleChange? {
        guard learns else { return nil }
        let change = LearnedSensitivityJudge.change(
            coveringAppWithBundleID: bundleID, appName: name, rules: all(), at: clock()
        )
        return apply(change) ? change : nil
    }

    /// What Always Cover Clips from … names for a copy from this app, or nil when the command is not offered: no known
    /// app, a copy from another device, a rule for the app already, or learning off (ADR 0093).
    public func coverAppOffer(bundleID: String?, appName: String?, isRemote: Bool) -> String? {
        guard learns, !isRemote, let bundleID, !bundleID.isEmpty, !all().contains(.coverApp, bundleID) else {
            return nil
        }
        return appName.flatMap { $0.isEmpty ? nil : $0 } ?? bundleID
    }

    @discardableResult
    public func forget(ids: Set<String>) -> Bool {
        guard !ids.isEmpty else { return true }
        return update { $0.forgetting(ids: ids) }
    }

    /// Forget All, and Clear Everything: the rules and the file go.
    public func reset() {
        let file = file
        state.withLock {
            $0 = State(rules: .empty, loaded: true, lastFailedLoad: nil)
            writer.async { file.remove() }
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Reads the file on the writer's queue at launch, so the first copy or menu that asks for the rules does not open
    /// it on the storage actor or the main thread.
    public func warmUp() {
        writer.async { [self] in _ = all() }
    }

    /// Returns once every write already asked for is on disk.
    public func waitForWrites() {
        writer.sync {}
    }

    /// The write is queued while the lock is held, so two choices made at once reach the disk in the order they were
    /// made.
    private func update(_ transform: (LearnedSensitivityRules) -> LearnedSensitivityRules) -> Bool {
        let file = file
        let saved: Bool = state.withLock { current in
            _ = loadIfNeeded(&current)
            guard current.loaded else { return false }
            current.rules = transform(current.rules)
            let data: Data
            do {
                data = try JSONEncoder().encode(current.rules)
            } catch {
                Self.logger.error("Rules not encoded: \(error.localizedDescription, privacy: .public)")
                return false
            }
            writer.async {
                do {
                    try file.write(data)
                } catch {
                    Self.logger.error("Rules not saved: \(error.localizedDescription, privacy: .public)")
                }
            }
            return true
        }
        guard saved else {
            Self.logger.error("A choice was not learned: the rules could not be read")
            return false
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        return true
    }

    private func loadIfNeeded(_ current: inout State) -> LearnedSensitivityRules {
        if current.loaded { return current.rules }
        let now = clock()
        if let failed = current.lastFailedLoad, now.timeIntervalSince(failed) < Self.retryInterval { return .empty }
        guard FileManager.default.fileExists(atPath: file.url.path) else {
            current.loaded = true
            return current.rules
        }
        do {
            try keyProbe()
        } catch {
            current.lastFailedLoad = now
            Self.logger.error("Rules kept unread, key unavailable: \(error.localizedDescription, privacy: .public)")
            return .empty
        }
        // With the key at hand, a file that does not open was sealed under a key that is gone: `SealedFile` removes it.
        let decoded = file.read().flatMap { try? JSONDecoder().decode(LearnedSensitivityRules.self, from: $0) }
        current.rules = decoded ?? .empty
        current.loaded = true
        return current.rules
    }
}
