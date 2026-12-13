// SPDX-License-Identifier: MIT
import Foundation

@objc(MediaHelperXPCProtocol)
protocol MediaHelperXPCProtocol {
    func fetchLinkPreview(urlString: String, reply: @escaping (String?, String?, Data?, Bool) -> Void)
    func downloadPicture(urlString: String, accept: String, reply: @escaping (Data?) -> Void)
    #if DEBUG
    func sandboxSelfTest(probePath: String, reply: @escaping (Bool, Bool) -> Void)
    #endif
}
