// SPDX-License-Identifier: MIT
import Foundation

/// How a failed fetch crosses to the app from the media helper, which can only reply with numbers.
public extension URLMetadataFetcher.FetchError {
    struct Reply: Equatable, Sendable {
        /// `0 = ok`, `1 = transient`, `2 = permanent`, `3 = rateLimited`, `4 = blocked`, `5 = tooLarge`.
        public let kind: Int
        public let statusCode: Int
        public let retryAfterSeconds: Double

        public static let ok = Reply(kind: 0, statusCode: 200, retryAfterSeconds: 0)

        public init(kind: Int, statusCode: Int, retryAfterSeconds: Double) {
            self.kind = kind
            self.statusCode = statusCode
            self.retryAfterSeconds = retryAfterSeconds
        }
    }

    var reply: Reply {
        switch self {
        case let .transient(code): Reply(kind: 1, statusCode: code.rawValue, retryAfterSeconds: 0)
        case let .rateLimited(statusCode, retryAfter):
            Reply(kind: 3, statusCode: statusCode, retryAfterSeconds: retryAfter ?? -1)
        case .blocked: Reply(kind: 4, statusCode: 403, retryAfterSeconds: 0)
        case .tooLarge: Reply(kind: 5, statusCode: 413, retryAfterSeconds: 0)
        case .noMetadata: Reply(kind: 2, statusCode: 0, retryAfterSeconds: 0)
        case let .permanentHTTP(code): Reply(kind: 2, statusCode: code, retryAfterSeconds: 0)
        }
    }

    /// Nil when the reply says the fetch succeeded.
    init?(_ reply: Reply) {
        switch reply.kind {
        case 0: return nil
        case 1: self = .transient(URLError.Code(rawValue: reply.statusCode))
        case 3:
            self = .rateLimited(
                statusCode: reply.statusCode > 0 ? reply.statusCode : 429,
                retryAfter: reply.retryAfterSeconds >= 0 ? reply.retryAfterSeconds : nil
            )
        case 4: self = .blocked
        case 5: self = .tooLarge
        default: self = reply.statusCode > 0 ? .permanentHTTP(reply.statusCode) : .noMetadata
        }
    }
}
