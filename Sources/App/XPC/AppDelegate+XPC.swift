// SPDX-License-Identifier: MIT
import Foundation
import PestoCoreNetworking

extension AppDelegate {
    func installMediaXPCBackendsIfBundled() {
        let xpcDir = Bundle.main.bundleURL.appendingPathComponent("Contents/XPCServices")
        if FileManager.default.fileExists(
            atPath: xpcDir.appendingPathComponent("PestoMediaHelper.xpc").path
        ) {
            MediaFetching.install(XPCMediaHelperClient())
        }
    }
}
