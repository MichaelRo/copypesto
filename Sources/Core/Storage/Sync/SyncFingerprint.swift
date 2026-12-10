// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

extension ClipboardItem {
    /// What a sync record would say about this clip. Anything not in here (embeddings, signatures, pop-to-top,
    /// paste days, hotkey slots, per-Mac flags) is this Mac's own business and stamps nothing. Whether the clip was
    /// judged and what it was judged to be are in, so finishing the judgment of this device's own copy is itself a
    /// change. `analysisPending` stands in for the clip's own flag, to ask whether anything else changed.
    func syncFingerprintValue(analysisPending pending: Bool? = nil) -> String {
        let metadata = metadata
        var parts: [String] = [
            id.uuidString, contentHash, typeRaw, String(pending ?? analysisPending), sensitivityRaw ?? "",
            String(isNSFW),
            String(isPinned), collectionID?.uuidString ?? "", expiresAt.map { String($0.timeIntervalSince1970) } ?? "",
            metadata.customTitle ?? "", metadata.userNote ?? "", metadata.tags.joined(separator: "\u{1F}"),
            metadata.customSymbolName ?? "", metadata.collectionOrder.map(String.init) ?? ""
        ]
        // Only a marked clip has the part: an unmarked one keeps the fingerprint it had before marks existed, so an
        // update does not send every clip again.
        if let mark = metadata.mark { parts.append("mark:" + mark.rawValue) }
        return Data(SHA256.hash(data: Data(parts.joined(separator: "\u{1E}").utf8))).hexString
    }
}

extension ClipboardItem {
    /// The category a sync record carries (ADR 0092). A credential is a password manager's copy kept under an
    /// allowance: it never syncs, so it never names itself either.
    var syncSensitivity: String? {
        guard let raw = sensitivityRaw, raw != SensitivityCategory.credential.rawValue else { return nil }
        return raw
    }
}

extension Pinboard {
    func syncFingerprintValue() -> String {
        let parts: [String] = [
            id.uuidString, name, symbolName, colorHex, String(sortOrder), String(isSmart),
            smartPredicateData.map { Data(SHA256.hash(data: $0)).hexString } ?? "", String(schemaVersion),
            triggerBundleID ?? ""
        ]
        return Data(SHA256.hash(data: Data(parts.joined(separator: "\u{1E}").utf8))).hexString
    }
}
