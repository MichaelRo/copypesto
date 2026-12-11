// SPDX-License-Identifier: MIT
import Foundation

/// What a row of Devices in This Sync says (ADR 0122): what is known, nothing more. Never "online", "connected" or
/// "last seen": a quiet device and a hidden one look the same from here.
public extension SyncDeviceEntry {
    static let listTitle = "Devices in This Sync"

    static func footer(_ device: SyncDeviceKind) -> String {
        "Devices this \(device.name) has received changes from. A device that hasn’t synced yet may not appear. " +
            "To remove a device, reset sync."
    }

    /// An SF Symbol name; a device whose kind is not known is never drawn as one.
    var symbolName: String {
        switch kind {
        case .mac: "laptopcomputer"
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case nil: "questionmark.circle"
        }
    }

    static let aloneNote = "No other devices yet. Show a pairing code to add your iPhone, iPad or Mac."

    func detail(thisDevice: SyncDeviceKind, now: Date, locale: Locale = .current) -> String {
        var parts: [String] = []
        if isThisDevice {
            parts.append("This \(thisDevice.name)")
        } else {
            if let kind { parts.append(kind.name) }
            if !hasDetails, !isVanished { parts.append("details unavailable") }
            parts.append(changeLine(now: now, locale: locale))
        }
        if let addedBy {
            parts.append(addedBy.approverIsThisDevice ? "Added by this \(thisDevice.name)" :
                "Added by \(SyncDeviceName.isolated(addedBy.approverName))")
        }
        if sharesName {
            parts.append("First seen \(firstSeen.formatted(.dateTime.month(.abbreviated).day().year().locale(locale)))")
        }
        return parts.joined(separator: " · ")
    }

    private func changeLine(now: Date, locale: Locale) -> String {
        if isVanished {
            let since = (lastChange ?? firstSeen).formatted(.dateTime.month(.abbreviated).day().year().locale(locale))
            return "No changes received since \(since)"
        }
        guard let lastChange else { return "No changes received yet" }
        let relative = RelativeDateTimeFormatter()
        relative.locale = locale
        relative.dateTimeStyle = .named
        return "Last change received \(relative.localizedString(for: min(lastChange, now), relativeTo: now))"
    }
}
