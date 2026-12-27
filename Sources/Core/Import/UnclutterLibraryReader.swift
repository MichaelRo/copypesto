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

    public static func read(databaseAt url: URL) async throws -> ClipboardAppLibrary {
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
        let data = switch BoundedRegularFile.read(
            at: historyURL.resolvingSymlinksInPath(), maxBytes: Reader.maxDatabaseBytes
        ) {
        case let .data(data): data
        case .tooLarge: throw Reader.ReadError.tooLarge
        case .unavailable: throw Reader.ReadError.unreadable
        }
        guard let historyDict = (try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        )) as? [String: Any] else { throw Reader.ReadError.notRecognized }

        let baseDir = historyURL.deletingLastPathComponent()
        let favURL = baseDir.appendingPathComponent("favorites.plist")
        let altFavURL = baseDir.deletingLastPathComponent().appendingPathComponent(
            "Clipboard Favorites/favorites.plist"
        )
        let favLoaded: (dict: [String: Any], baseDir: URL)? = {
            for candidateURL in [favURL, altFavURL] {
                if let candidateData = BoundedRegularFile.data(at: candidateURL, maxBytes: Reader.maxDatabaseBytes),
                   let dict = (try? PropertyListSerialization.propertyList(
                       from: candidateData, options: [], format: nil
                   )) as? [String: Any]
                {
                    return (dict, candidateURL.deletingLastPathComponent())
                }
            }
            return nil
        }()

        var found = ClipboardAppRecords()
        if let favLoaded {
            await add(favLoaded.dict, baseDir: favLoaded.baseDir, isPinned: true, to: &found)
        }
        await add(historyDict, baseDir: baseDir, isPinned: false, to: &found)
        return found.library
    }

    private static func add(
        _ dict: [String: Any], baseDir: URL, isPinned: Bool, to found: inout ClipboardAppRecords
    ) async {
        for key in dict.keys.sorted(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
            guard !found.isFull else {
                found.leaveOut(.overBudget)
                continue
            }
            guard let entry = dict[key] as? [String: Any] else {
                found.leaveOut(.unreadable)
                continue
            }
            await ClipboardAppLibraryReader.add(
                ClipboardAppItem(
                    pinboard: isPinned ? "Favorites in Unclutter" : nil,
                    timestamp: (entry["timestamp"] as? Date) ?? .now,
                    sourceBundleID: entry["sourceAppBundleId"] as? String
                ),
                [content(of: entry, baseDir: baseDir)], to: &found
            )
        }
    }

    private enum Kind {
        static let link = 2
        static let picture = 3
        static let files = 5
    }

    /// Text and pictures are files in Unclutter's own folder. A link is the address itself and copied files are a list
    /// of paths, so neither is ever opened.
    private static func content(of entry: [String: Any], baseDir: URL) async -> ClipboardAppContent {
        typealias Reader = ClipboardAppLibraryReader
        let kind = (entry["type"] as? Int) ?? 0
        if let paths = entry["content"] as? [String] {
            let urls = paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
            return kind == Kind.files ? .text(FileClip.encode(urls), uti: "public.file-url") : .leftOut(.unreadable)
        }
        guard let content = entry["content"] as? String, !content.isEmpty else { return .leftOut(.unreadable) }
        if kind == Kind.link {
            return .text(content)
        }
        guard let fileURL = confinedURL(contentPath: content, baseDir: baseDir) else { return .leftOut(.missingFile) }
        switch BoundedRegularFile.read(at: fileURL, maxBytes: Reader.maxValueBytes) {
        case .unavailable: return .leftOut(.missingFile)
        case .tooLarge: return .leftOut(.tooLarge)
        case let .data(data):
            if kind == Kind.picture || fileURL.pathExtension.lowercased() == "png" {
                guard !data.isEmpty else { return .leftOut(.unreadable) }
                return ClipboardAppContent(uti: Reader.imageUTI(forBytes: data) ?? "public.png", .data(data))
            }
            let text = await extractText(from: data) ?? ""
            return sampleFavorites.contains(text) ? .leftOut(.sample) : .text(text)
        }
    }

    /// The two favorites a new Unclutter starts with.
    private static let sampleFavorites: Set = [
        "Sample favorite clip.\nTo favorite a clip, click on star in history.",
        "To unfavorite a clip, click on its big star."
    ]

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

    private static func extractText(from data: Data) async -> String? {
        guard data.count <= PasteboardWatcher.maxRichTextBytes else { return nil }
        return await MainActor.run {
            (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data))?.string
                ?? String(data: data, encoding: .utf8)
        }
    }
}
#endif
