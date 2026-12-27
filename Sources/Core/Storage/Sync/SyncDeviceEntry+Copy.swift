// SPDX-License-Identifier: MIT
import Foundation

/// What a row of Devices in This Sync says (ADR 0017): what is known, nothing more. Never "online", "connected" or
/// "last seen": a quiet device and a hidden one look the same from here.
public extension SyncDeviceEntry {
    static var listTitle: String {
        String(localized: "Devices in This Sync")
    }

    static func footer(_ device: SyncDeviceKind, hasDuplicateName: Bool = false) -> String {
        let base = String(localized: "Devices this \(device.name) has received changes from.") + " "
            + String(localized: "A device that hasn’t synced yet may not appear. To remove a device, reset sync.")
        guard hasDuplicateName else { return base }
        return base + " "
            + String(localized: "Seeing the same device twice after a reinstall? Reset Sync to clear the old device.")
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

    static var aloneNote: String {
        String(localized: "No other devices yet. Add one with a pairing code.")
    }

    func detail(thisDevice: SyncDeviceKind, now: Date, locale: Locale = .current) -> String {
        var parts: [String] = []
        if isThisDevice {
            parts.append(String(localized: "This \(thisDevice.name)"))
        } else {
            if let kind { parts.append(kind.name) }
            if !hasDetails, !isVanished { parts.append(String(localized: "details unavailable")) }
            if let change = changeLine(now: now, locale: locale) { parts.append(change) }
        }
        if let addedBy {
            parts.append(addedBy.approverIsThisDevice ? String(localized: "Added by this \(thisDevice.name)") :
                String(localized: "Added by \(SyncDeviceName.isolated(addedBy.approverName))"))
        }
        if sharesName {
            let seen = firstSeen.formatted(.dateTime.month(.abbreviated).day().year().locale(locale))
            parts.append(String(localized: "First seen \(seen)"))
        }
        return parts.joined(separator: " · ")
    }

    private func changeLine(now: Date, locale: Locale) -> String? {
        guard let lastChange else {
            if isVanished { return String(localized: "No longer in the sync folder") }
            return hasReceived ? nil : String(localized: "No changes received yet")
        }
        if isVanished {
            let since = lastChange.formatted(.dateTime.month(.abbreviated).day().year().locale(locale))
            return String(localized: "No changes received since \(since)")
        }
        let relative = RelativeDateTimeFormatter()
        relative.locale = locale
        relative.dateTimeStyle = .named
        let when = relative.localizedString(for: min(lastChange, now), relativeTo: now)
        return String(localized: "Last change received \(when)")
    }
}
