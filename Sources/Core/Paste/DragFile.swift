// SPDX-License-Identifier: MIT
import Foundation

/// A clip dragged to the Desktop or a Finder window has to arrive as a file: those drops take files and file promises,
/// not the data representations a text field or an editor accepts. The file is written when the drop asks for it, owner
/// only, in a folder the launch and the history lock sweep (`QuickLookPreviewController.sweepStaleTempFiles`).
public enum DragFile {
    public static let folderPrefix = PestoTempFolders.dragPrefix

    public static func fileName(title: String?, date: Date, fileExtension: String) -> String {
        let prefix = fileExtension == "txt" ? "Pesto clip" : "Pesto picture"
        return "\(ImageExport.baseName(title: title, date: date, untitledPrefix: prefix)).\(fileExtension)"
    }

    public static func fileExtension(for type: ClipboardType, mimeType: String?) -> String {
        switch type {
        case .image:
            mimeType.map { ImageExport.fileExtension(forUTI: $0) } ?? "png"
        case .text, .code, .url, .color, .file:
            "txt"
        }
    }

    /// Writes `data` as `name` in a fresh folder under `directory` and returns the file, or nil when it cannot be
    /// written.
    public static func write(
        _ data: Data, named name: String, in directory: URL = FileManager.default.temporaryDirectory
    )
    -> URL? {
        let folder = directory.appendingPathComponent("\(folderPrefix)\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let file = folder.appendingPathComponent(name)
            try PrivateFile.write(data, to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }

    /// Removes a specific `pesto-drag-*` folder after a short grace period so receiving apps can finish copying the
    /// file while avoiding indefinite plaintext persistence in `$TMPDIR` (ADR 0002).
    public static func scheduleCleanup(of fileURL: URL, after delay: Duration = .seconds(60)) {
        let folder = fileURL.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix(folderPrefix) else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: delay)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// Immediately sweeps all `pesto-drag-*` folders from the temporary directory without touching active Quick Look
    /// previews.
    public static func sweepAll(in directory: URL = FileManager.default.temporaryDirectory) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(folderPrefix) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}
