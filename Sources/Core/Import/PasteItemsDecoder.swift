// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// A clip's content as Paste 7 stores it: a list of items, each with `types` (UTIs in order) and `dataByType` (UTI →
/// bytes), written as a binary property list, as one compressed with LZFSE, or as JSON compressed with raw DEFLATE,
/// where the bytes are base64 text.
enum PasteItemsDecoder {
    static func representations(in content: Data, limit: Int) -> [PasteImportRecord.Representation]? {
        guard let list = items(in: content, limit: limit) else { return nil }
        return PastePasteboardItem.representations(of: list.compactMap(item), limit: limit)
    }

    private static func items(in content: Data, limit: Int) -> [[String: Any]]? {
        if content.starts(with: Data("bplist".utf8)) { return propertyList(content) }
        if content.starts(with: Data("bvx".utf8)) {
            return BoundedDecompression.decode(content, .lzfse, limit: limit).flatMap(propertyList)
        }
        if content.first == UInt8(ascii: "[") { return json(content) }
        return BoundedDecompression.decode(content, .deflate, limit: limit).flatMap(json)
    }

    private static func propertyList(_ data: Data) -> [[String: Any]]? {
        (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [[String: Any]]
    }

    private static func json(_ data: Data) -> [[String: Any]]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    }

    private static func item(_ entry: [String: Any]) -> PastePasteboardItem? {
        guard let types = entry["types"] as? [String], let stored = entry["dataByType"] as? [String: Any] else {
            return nil
        }
        return PastePasteboardItem(types: types, data: stored.compactMapValues { value in
            value as? Data ?? (value as? String).flatMap { Data(base64Encoded: $0) }
        })
    }
}

/// One item of a copy, as Paste keeps it.
struct PastePasteboardItem {
    let types: [String]
    let data: [String: Data]

    /// The representations of the first item, or for a copy of several files the list of them all. What one clip holds
    /// stays under `limit`: a small file can name the same bytes many times over.
    static func representations(
        of items: [PastePasteboardItem], limit: Int
    )
    -> [PasteImportRecord.Representation]? {
        guard let first = items.first else { return nil }
        let fileURLs = items.count > 1 ? items.compactMap(\.fileURL) : []
        if fileURLs.count > 1 {
            return [.init(
                uti: "public.file-url", dataBase64: Data(FileClip.encode(fileURLs).utf8).base64EncodedString()
            )]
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
        guard let raw = data["public.file-url"], let text = String(data: raw, encoding: .utf8),
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.isFileURL else
        {
            return nil
        }
        return url
    }
}
#endif
