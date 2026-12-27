// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Devices in This Sync on the iPhone and iPad (ADR 0017): read-only, this device first, only devices it verified.
struct SyncDevicesSection: View {
    let devices: [SyncDeviceEntry]
    let thisDevice: SyncDeviceKind
    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            ForEach(devices) { device in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: SyncDeviceName.shown(device.name)).lineLimit(1).truncationMode(.middle)
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(verbatim: device.detail(thisDevice: thisDevice, now: context.date, locale: locale))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: device.symbolName).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text(verbatim: SyncDeviceEntry.listTitle)
        } footer: {
            Text(verbatim: devices.allSatisfy(\.isThisDevice) ? SyncDeviceEntry.aloneNote :
                SyncDeviceEntry.footer(thisDevice, hasDuplicateName: devices.contains(where: \.sharesName)))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(MobileAccessibilityID.syncDeviceList)
    }
}
