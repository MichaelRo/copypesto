// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Darwin
import Foundation

/// Unclutter stores clippings as files referenced by `history.plist` and `favorites.plist`.
public enum UnclutterLibraryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Containers/com.softwareambience.Unclutter/Data/Library/Application Support"
            )
            .appendingPathComponent("Unclutter/Clipboard/history.plist")
    }

    public static func read(databaseAt url: URL) throws -> ClipboardAppLibrary {
        typealias Reader = ClipboardAppLibraryReader
        let fileManager = FileManager.default
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw Reader.ReadError.notFound
        }
        let historyURL = isDir.boolValue ? url.appendingPathComponent("history.plist") : url
        guard fileManager.fileExists(atPath: historyURL.path) else {
            throw Reader.ReadError.notRecognized
        }
        guard let size = (try? fileManager.attributesOfItem(atPath: historyURL.path))?[.size] as? Int,
              size <= Reader.maxDatabaseBytes else
        {
            throw Reader.ReadError.tooLarge
        }
        guard let data = try? Data(contentsOf: historyURL),
              let historyDict = (try? PropertyListSerialization.propertyList(
                  from: data, options: [], format: nil
              )) as? [String: Any] else
        {
            throw Reader.ReadError.notRecognized
        }

        let baseDir = historyURL.deletingLastPathComponent()
        let favURL = baseDir.appendingPathComponent("favorites.plist")
        let altFavURL = baseDir.deletingLastPathComponent().appendingPathComponent(
            "Clipboard Favorites/favorites.plist"
        )
        let favLoaded: (dict: [String: Any], baseDir: URL)? = {
            for candidateURL in [favURL, altFavURL] {
                if let candidateData = readBoundedRegularFile(at: candidateURL, maxBytes: Reader.maxDatabaseBytes),
                   let dict = (try? PropertyListSerialization.propertyList(
                       from: candidateData, options: [], format: nil
                   )) as? [String: Any]
                {
                    return (dict, candidateURL.deletingLastPathComponent())
                }
            }
            return nil
        }()

        var records: [PasteImportRecord] = []
        var skipped = 0
        if let favLoaded {
            processEntries(
                favLoaded.dict, baseDir: favLoaded.baseDir, isPinned: true, records: &records, skipped: &skipped
            )
        }
        processEntries(historyDict, baseDir: baseDir, isPinned: false, records: &records, skipped: &skipped)
        return ClipboardAppLibrary(records: records, skipped: skipped)
    }

    private static func processEntries(
        _ dict: [String: Any],
        baseDir: URL,
        isPinned: Bool,
        records: inout [PasteImportRecord],
        skipped: inout Int
    ) {
        typealias Reader = ClipboardAppLibraryReader
        let sortedKeys = dict.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        for key in sortedKeys {
            guard records.count < Reader.maxRecords else { return }
            guard let entry = dict[key] as? [String: Any],
                  let contentPath = entry["content"] as? String else
            {
                skipped += 1
                continue
            }
            guard let resolvedURL = confinedURL(contentPath: contentPath, baseDir: baseDir),
                  let fileData = readBoundedRegularFile(at: resolvedURL, maxBytes: Reader.maxValueBytes),
                  !fileData.isEmpty else
            {
                skipped += 1
                continue
            }
            let type = (entry["type"] as? Int) ?? 0
            let reps: [PasteImportRecord.Representation]
            if type == 3 || resolvedURL.pathExtension.lowercased() == "png" {
                reps = [.init(uti: "public.png", dataBase64: fileData.base64EncodedString())]
            } else if let text = extractText(from: fileData), !text.isEmpty {
                reps = [.init(uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString())]
            } else {
                skipped += 1
                continue
            }
            let date = (entry["timestamp"] as? Date) ?? .now
            let bundleID = entry["sourceAppBundleId"] as? String
            records.append(PasteImportRecord(
                pinboard: isPinned ? "Favorites in Unclutter" : nil,
                title: nil,
                timestamp: date,
                sourceBundleID: bundleID,
                representations: reps
            ))
        }
    }

    private static func confinedURL(contentPath: String, baseDir: URL) -> URL? {
        guard !contentPath.isEmpty else { return nil }
        let resolvedBase = baseDir.resolvingSymlinksInPath().standardizedFileURL
        if contentPath.hasPrefix("/") {
            let direct = URL(fileURLWithPath: contentPath).standardizedFileURL
            if direct.path.hasPrefix(resolvedBase.path + "/") {
                return direct
            }
            // Staged Unclutter backups keep the original container path; only allow the leaf filename inside `baseDir`.
            if contentPath.contains("/Unclutter/Clipboard/")
                || contentPath.contains("/Unclutter/Clipboard Favorites/")
            {
                let leaf = direct.lastPathComponent
                guard !leaf.isEmpty, leaf != ".", leaf != ".." else { return nil }
                let staged = resolvedBase.appendingPathComponent(leaf).standardizedFileURL
                return staged.path.hasPrefix(resolvedBase.path + "/") ? staged : nil
            }
            return nil
        }
        let components = contentPath.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains(".."), !components.contains(".") else { return nil }
        let candidate = resolvedBase.appendingPathComponent(contentPath).standardizedFileURL
        guard candidate.path.hasPrefix(resolvedBase.path + "/") else { return nil }
        return candidate
    }

    private static func readBoundedRegularFile(at url: URL, maxBytes: Int) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0,
              info.st_size <= Int64(maxBytes) else { return nil }
        let size = Int(info.st_size)
        guard size > 0 else { return Data() }
        var buffer = Data(count: size)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            var offset = 0
            while offset < size {
                let n = Darwin.read(fd, base.advanced(by: offset), size - offset)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
        return ok ? buffer : nil
    }

    private static func extractText(from data: Data) -> String? {
        if Thread.isMainThread {
            (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data))?.string
                ?? String(data: data, encoding: .utf8)
        } else {
            DispatchQueue.main.sync {
                (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data))?.string
                    ?? String(data: data, encoding: .utf8)
            }
        }
    }
}
#endif
