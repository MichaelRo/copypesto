// SPDX-License-Identifier: MIT
import Compression
import Foundation

/// Decompresses what another app stored, and gives up once the output passes `limit`: a few bytes can unpack to
/// gigabytes.
enum BoundedDecompression {
    enum Format {
        case lzfse
        /// Raw DEFLATE, without a zlib or gzip header.
        case deflate
    }

    enum Failure: Error {
        case tooLarge
        case damaged
    }

    static func decode(_ input: Data, _ format: Format, limit: Int) throws -> Data {
        guard !input.isEmpty else { throw Failure.damaged }
        let algorithm = switch format {
        case .lzfse: COMPRESSION_LZFSE
        case .deflate: COMPRESSION_ZLIB
        }
        let chunkSize = 65_536
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { buffer.deallocate() }
        return try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> Data in
            guard let source = raw.bindMemory(to: UInt8.self).baseAddress else { throw Failure.damaged }
            var stream = compression_stream(dst_ptr: buffer, dst_size: 0, src_ptr: source, src_size: 0, state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, algorithm) == COMPRESSION_STATUS_OK else {
                throw Failure.damaged
            }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = source
            stream.src_size = input.count
            var output = Data()
            while true {
                let remaining = stream.src_size
                stream.dst_ptr = buffer
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                guard output.count + produced <= limit else { throw Failure.tooLarge }
                if produced > 0 { output.append(buffer, count: produced) }
                if status == COMPRESSION_STATUS_END { return output }
                guard status == COMPRESSION_STATUS_OK, produced > 0 || stream.src_size < remaining else {
                    throw Failure.damaged
                }
            }
        }
    }
}
