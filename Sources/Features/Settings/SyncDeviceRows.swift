// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Devices in This Sync on the Mac (ADR 0122): read-only, this Mac first, only devices this Mac verified.
struct SyncDeviceRows: View {
    let devices: [SyncDeviceEntry]
    var thisDevice: SyncDeviceKind = .mac
    /// Fixed only in a snapshot test; otherwise the relative dates move once a minute.
    var now: Date?
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SyncDeviceEntry.listTitle).font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
            ForEach(devices) { device in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: device.symbolName)
                        .pestoQuiet()
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: SyncDeviceName.shown(device.name)).lineLimit(1).truncationMode(.middle)
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(verbatim: device.detail(
                                thisDevice: thisDevice, now: now ?? context.date, locale: locale
                            ))
                            .pestoCaption()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if devices.allSatisfy(\.isThisDevice) {
                Text(verbatim: SyncDeviceEntry.aloneNote).pestoCaption()
            }
        }
        .settingsRow("Devices in This Sync")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.syncDeviceList)
    }
}
