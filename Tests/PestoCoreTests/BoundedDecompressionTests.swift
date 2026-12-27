// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Unpacking what another app compressed")
struct BoundedDecompressionTests {
    private func packed(_ data: Data, _ algorithm: NSData.CompressionAlgorithm) throws -> Data {
        try (data as NSData).compressed(using: algorithm) as Data
    }

    private let text = Data(String(repeating: "pesto genovese basil ", count: 20_000).utf8)

    @Test("both formats unpack to exactly what went in, up to a limit of that very size")
    func whenWithinTheLimit_thenTheWholeIsReturned() throws {
        let lzfse = try packed(text, .lzfse)
        let deflate = try packed(text, .zlib)

        #expect(try BoundedDecompression.decode(lzfse, .lzfse, limit: text.count) == text)
        #expect(try BoundedDecompression.decode(deflate, .deflate, limit: text.count) == text)
    }

    @Test("one byte over the limit is too large, however small the packed form is")
    func whenOverTheLimit_thenTooLarge() throws {
        let bomb = try packed(Data(count: 60_000_000), .lzfse)

        #expect(bomb.count < 200_000)
        #expect(throws: BoundedDecompression.Failure.tooLarge) {
            try BoundedDecompression.decode(bomb, .lzfse, limit: 50_000_000)
        }
        #expect(throws: BoundedDecompression.Failure.tooLarge) {
            try BoundedDecompression.decode(packed(text, .zlib), .deflate, limit: text.count - 1)
        }
    }

    @Test("a cut or damaged stream is damaged, and unpacking ends")
    func whenCutOrDamaged_thenDamaged() throws {
        let lzfse = try packed(text, .lzfse)
        let deflate = try packed(text, .zlib)

        let broken: [(Data, BoundedDecompression.Format)] = [
            (Data(), .deflate), (lzfse.prefix(lzfse.count / 2), .lzfse),
            (deflate.prefix(deflate.count / 2), .deflate), (Data("not packed".utf8), .lzfse)
        ]
        for (data, format) in broken {
            #expect(throws: BoundedDecompression.Failure.damaged) {
                try BoundedDecompression.decode(data, format, limit: text.count)
            }
        }
    }
}
