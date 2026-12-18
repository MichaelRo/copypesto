// SPDX-License-Identifier: MIT
import Foundation

@objc(MediaHelperXPCProtocol)
protocol MediaHelperXPCProtocol {
    /// Replies with `(title, siteName, imageData, failureKind, statusCode, retryAfterSeconds)`:
    /// `failureKind`: `0 = ok`, `1 = transient`, `2 = permanent`, `3 = rateLimited`, `4 = blocked`.
    func fetchLinkPreview(urlString: String, reply: @escaping (String?, String?, Data?, Int, Int, Double) -> Void)
    func downloadPicture(urlString: String, accept: String, reply: @escaping (Data?) -> Void)
    #if DEBUG
    func sandboxSelfTest(probePath: String, reply: @escaping (Bool, Bool) -> Void)
    #endif
}
