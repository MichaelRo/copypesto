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

        #expect(BoundedDecompression.decode(lzfse, .lzfse, limit: text.count) == text)
        #expect(BoundedDecompression.decode(deflate, .deflate, limit: text.count) == text)
    }

    @Test("one byte over the limit gives nothing, however small the packed form is")
    func whenOverTheLimit_thenNothingIsReturned() throws {
        let bomb = try packed(Data(count: 60_000_000), .lzfse)

        #expect(bomb.count < 200_000)
        #expect(BoundedDecompression.decode(bomb, .lzfse, limit: 50_000_000) == nil)
        #expect(try BoundedDecompression.decode(packed(text, .zlib), .deflate, limit: text.count - 1) == nil)
    }

    @Test("a cut or damaged stream gives nothing and ends")
    func whenCutOrDamaged_thenNothingIsReturned() throws {
        let lzfse = try packed(text, .lzfse)
        let deflate = try packed(text, .zlib)

        #expect(BoundedDecompression.decode(Data(), .deflate, limit: 100) == nil)
        #expect(BoundedDecompression.decode(lzfse.prefix(lzfse.count / 2), .lzfse, limit: text.count) == nil)
        #expect(BoundedDecompression.decode(deflate.prefix(deflate.count / 2), .deflate, limit: text.count) == nil)
        #expect(BoundedDecompression.decode(Data("not packed".utf8), .lzfse, limit: 100) == nil)
    }
}
