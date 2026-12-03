// SPDX-License-Identifier: MIT
import PestoCore

extension CardFootLine {
    static func origin(
        of item: ClipboardItem, peerDeviceNames: [String: String] = [:], sourceApp: SyncAppCatalog.Entry? = nil
    )
    -> Origin {
        Origin(
            isRemote: item.isRemote,
            appName: item.isRemote ? nil : item.knownSourceAppName ?? sourceApp?.name,
            arrivedBySync: item.syncOrigin != nil,
            deviceName: item.syncOrigin.flatMap { peerDeviceNames[$0] },
            captureMethod: item.captureMethod
        )
    }
}
