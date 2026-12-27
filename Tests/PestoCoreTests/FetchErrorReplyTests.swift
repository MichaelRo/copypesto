// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCoreNetworking

@Suite("A fetch failure crosses from the media helper unchanged")
struct FetchErrorReplyTests {
    @Test("every failure reads back as itself", arguments: [
        URLMetadataFetcher.FetchError.transient(.timedOut),
        .rateLimited(statusCode: 503, retryAfter: 30),
        .rateLimited(statusCode: 429, retryAfter: nil),
        .blocked, .tooLarge, .noMetadata, .permanentHTTP(404)
    ])
    func whenSentAndRead_thenTheSameFailure(failure: URLMetadataFetcher.FetchError) {
        #expect(URLMetadataFetcher.FetchError(failure.reply) == failure)
    }

    @Test("a reply that says the fetch succeeded is no failure")
    func whenOK_thenNoFailure() {
        #expect(URLMetadataFetcher.FetchError(.ok) == nil)
    }
}
