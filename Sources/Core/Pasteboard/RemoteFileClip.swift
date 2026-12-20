// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Darwin
import UniformTypeIdentifiers

/// What Pesto keeps of a file copied on another device. Universal Clipboard puts the file in a temporary folder that
/// macOS empties within seconds of the pasteboard changing, so a path to it is dead almost at once. A picture can be
/// kept as its bytes; any other file is not kept.
public enum RemoteFileClip {
    public struct Picture: Equatable, Sendable {
        public let type: NSPasteboard.PasteboardType
        public let data: Data
    }

    /// The one picture the board holds, or nil when it holds anything else (a PDF, text, several files, a picture
    /// format Pesto has no type for, a symlink/non-regular file, or a file over the size limit).
    public static func picture(
        from urls: [URL],
        byteCount: ((URL) -> Int?)? = nil,
        read: ((URL) -> Data?)? = nil
    )
        -> Picture?
    {
        guard urls.count == 1, let url = urls.first,
              let utType = UTType(filenameExtension: url.pathExtension), utType.conforms(to: .image) else { return nil }
        let type = NSPasteboard.PasteboardType(utType.identifier)
        guard PasteboardTypeDetector.clipboardType(for: type) == .image else { return nil }
        let data: Data?
        if let byteCount, let read {
            guard let size = byteCount(url), size > 0,
                  !ClipSizePolicy.isTooLarge(byteCount: size, typeIdentifier: utType.identifier) else { return nil }
            data = read(url)
        } else {
            data = readBoundedRegularFile(at: url, maxBytes: ClipSizePolicy.maxOtherBytes)
        }
        guard let data, !data.isEmpty,
              !ClipSizePolicy.isTooLarge(byteCount: data.count, typeIdentifier: utType.identifier) else { return nil }
        return Picture(type: type, data: data)
    }

    /// Reads a regular, non-symlink file bounded by `maxBytes` via `O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` and `fstat`,
    /// preventing symlink escapes, FIFO stalls, and `lstat` size-cap bypasses.
    private static func readBoundedRegularFile(at url: URL, maxBytes: Int) -> Data? {
        guard url.isFileURL, maxBytes > 0 else { return nil }
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        }
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var info = stat()
        guard Darwin.fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0,
              info.st_size <= Int64(maxBytes) else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let bytes = try? handle.read(upToCount: maxBytes + 1),
              !bytes.isEmpty, bytes.count <= maxBytes else { return nil }
        return bytes
    }

    /// True when `url` points directly (never via symlink) inside a system temporary or user `Library/Caches`
    /// browser share-staging directory (such as Chrome's `.../share-<uuid>/...gif`), which the source app removes
    /// shortly after the copy.
    public static func isTransientTempFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            return false
        }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        let path = resolved.path
        let rawTempRoot = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let tempRoot = rawTempRoot.hasSuffix("/") ? rawTempRoot : rawTempRoot + "/"
        if path.hasPrefix(tempRoot) || path.hasPrefix("/var/folders/") || path.hasPrefix("/private/var/folders/")
            || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/")
        {
            return true
        }
        let hasShareFolder = resolved.pathComponents.contains { $0.hasPrefix("share-") }
        guard hasShareFolder else { return false }
        if let cachesURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let rawCaches = cachesURL.resolvingSymlinksInPath().standardizedFileURL.path
            let cachesRoot = rawCaches.hasSuffix("/") ? rawCaches : rawCaches + "/"
            if path.hasPrefix(cachesRoot) { return true }
        }
        return path.contains("/TemporaryItems/")
    }
}
#endif
