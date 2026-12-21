// SPDX-License-Identifier: MIT
import Darwin
import Foundation

/// Reads a file another app or device may have put in place: only a regular file, never through a symlink, never
/// waiting on a FIFO, and never more than `maxBytes`, judged on the open descriptor so the file cannot change in
/// between.
public enum BoundedRegularFile {
    public enum Read: Sendable {
        case data(Data)
        case unavailable
        case tooLarge
    }

    public static func data(at url: URL, maxBytes: Int) -> Data? {
        if case let .data(data) = read(at: url, maxBytes: maxBytes) { return data }
        return nil
    }

    public static func read(at url: URL, maxBytes: Int) -> Read {
        guard url.isFileURL, maxBytes >= 0 else { return .unavailable }
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return .unavailable }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0 else { return .unavailable }
        guard info.st_size <= Int64(maxBytes) else { return .tooLarge }
        let size = Int(info.st_size)
        guard size > 0 else { return .data(Data()) }
        var buffer = Data(count: size)
        let isComplete = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            var offset = 0
            while offset < size {
                let count = Darwin.read(descriptor, base.advanced(by: offset), size - offset)
                if count > 0 {
                    offset += count
                } else if count < 0, errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
        return isComplete ? .data(buffer) : .unavailable
    }
}
