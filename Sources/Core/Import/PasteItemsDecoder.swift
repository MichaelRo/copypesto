// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// A clip's content as Paste 7 stores it: a list of items, each with `types` (UTIs in order) and `dataByType` (UTI →
/// bytes), written as a binary property list, as one compressed with LZFSE, or as JSON compressed with raw DEFLATE,
/// where the bytes are base64 text.
enum PasteItemsDecoder {
    static let maxItems = 1000

    static func representations(in content: Data, limit: Int) -> [PasteImportRecord.Representation]? {
        guard let list = items(in: content, limit: limit), list.count <= maxItems else { return nil }
        // Of every item but the first only a file's address is used, so nothing else in it is decoded.
        var bytesLeft = limit
        let items = list.enumerated().compactMap { index, entry in
            item(entry, only: index == 0 ? nil : PastePasteboardItem.fileType, bytesLeft: &bytesLeft)
        }
        return PastePasteboardItem.representations(of: items, limit: limit)
    }

    private static func items(in content: Data, limit: Int) -> NSArray? {
        if content.starts(with: Data("bplist".utf8)) { return propertyList(content) }
        if content.starts(with: Data("bvx".utf8)) {
            return (try? BoundedDecompression.decode(content, .lzfse, limit: limit)).flatMap(propertyList)
        }
        if content.first == UInt8(ascii: "[") { return json(content) }
        return (try? BoundedDecompression.decode(content, .deflate, limit: limit)).flatMap(json)
    }

    private static func propertyList(_ data: Data) -> NSArray? {
        (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? NSArray
    }

    private static func json(_ data: Data) -> NSArray? {
        (try? JSONSerialization.jsonObject(with: data)) as? NSArray
    }

    private static func item(_ entry: Any, only wanted: String?, bytesLeft: inout Int) -> PastePasteboardItem? {
        guard let entry = entry as? NSDictionary, let types = entry["types"] as? [String],
              let stored = entry["dataByType"] as? NSDictionary else { return nil }
        var data: [String: Data] = [:]
        for type in wanted.map({ [$0] }) ?? types where data[type] == nil {
            let value = stored[type]
            let size = (value as? Data)?.count ?? (value as? String).map { $0.utf8.count / 4 * 3 } ?? 0
            guard size <= bytesLeft else { continue }
            bytesLeft -= size
            data[type] = value as? Data ?? (value as? String).flatMap { Data(base64Encoded: $0) }
        }
        return PastePasteboardItem(types: types, data: data)
    }
}

/// One item of a copy, as Paste keeps it.
struct PastePasteboardItem {
    static let fileType = "public.file-url"

    let types: [String]
    let data: [String: Data]

    /// The representations of the first item, or for a copy of several files the list of them all. What one clip holds
    /// stays under `limit`: a small file can name the same bytes many times over. A private marker on any item, with a
    /// value or without, keeps the whole clip out.
    static func representations(
        of items: [PastePasteboardItem], limit: Int
    )
    -> [PasteImportRecord.Representation]? {
        let isConcealed = items.contains { item in
            item.types.contains(where: ExclusionRules.concealedTypeMarkers.contains)
        }
        guard !isConcealed, items.count <= PasteItemsDecoder.maxItems, let first = items.first else { return nil }
        let fileURLs = items.count > 1 ? items.compactMap(\.fileURL) : []
        if fileURLs.count > 1 {
            let list = Data(FileClip.encode(fileURLs).utf8)
            return list.count <= limit ? [.init(uti: fileType, dataBase64: list.base64EncodedString())] : nil
        }
        var seen = Set<String>()
        var bytes = 0
        let representations = first.types.compactMap { uti -> PasteImportRecord.Representation? in
            guard seen.insert(uti).inserted, let data = first.data[uti], bytes + data.count <= limit else { return nil }
            bytes += data.count
            return .init(uti: uti, dataBase64: data.base64EncodedString())
        }
        return representations.isEmpty ? nil : representations
    }

    private var fileURL: URL? {
        guard let raw = data[Self.fileType], raw.count <= ClipboardAppLibraryReader.maxShortTextBytes,
              let text = String(data: raw, encoding: .utf8),
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.isFileURL else
        {
            return nil
        }
        return url
    }
}
#endif
