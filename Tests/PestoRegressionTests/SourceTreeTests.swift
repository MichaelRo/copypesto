// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Source tree helper")
struct SourceTreeTests {
    @Test("a folder that does not exist is an error, not an empty list")
    func missingFolderThrows() {
        #expect(throws: SourceTree.Missing.self) { try SourceTree.swiftFiles(in: "NoSuchFolder", minimum: 1) }
    }

    @Test("a folder with fewer files than expected is an error")
    func tooFewFilesThrows() {
        #expect(throws: SourceTree.Missing.self) { try SourceTree.swiftFiles(in: "CLI", minimum: 1000) }
    }

    @Test("the real folders are found with at least their floor")
    func realFoldersAreFound() throws {
        for (folder, minimum) in SourceTree.minimumFileCounts {
            #expect(try SourceTree.swiftFiles(in: folder, minimum: minimum).count >= minimum)
        }
    }

    @Test("every directory directly under Sources is mapped in minimumFileCounts or explicitly excluded")
    func everySourcesFolderIsAccountedFor() throws {
        let entries = try FileManager.default.contentsOfDirectory(
            at: SourceTree.sources,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        let directories = Set(entries.compactMap { url -> String? in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            return values?.isDirectory == true ? url.lastPathComponent : nil
        })
        let known = Set(SourceTree.minimumFileCounts.keys).union(SourceTree.excludedFolders.keys)
        let unmapped = directories.subtracting(known).sorted()
        let stale = known.subtracting(directories).sorted()
        #expect(unmapped.isEmpty, "Sources folders omitted from SourceTree: \(unmapped)")
        #expect(stale.isEmpty, "Stale SourceTree entries: \(stale)")
        for folder in SourceTree.excludedFolders.keys {
            let swiftFiles = (try? SourceTree.files(in: folder, minimum: 0)) ?? []
            #expect(swiftFiles.isEmpty, "Excluded folder Sources/\(folder) now holds Swift files")
        }
    }

    @Test("a file of this checkout is scanned, even when the checkout is itself an agent worktree")
    func whenTheFileIsInThisCheckout_thenItIsScanned() {
        let file = SourceTree.sources.appendingPathComponent("Core/Runtime/AppIdentity.swift")

        #expect(!SourceTree.isInNestedWorktree(file))
    }

    @Test("a copy of a file in a worktree nested under this checkout is skipped")
    func whenTheFileIsInANestedWorktree_thenItIsSkipped() {
        let file = SourceTree.repositoryRoot
            .appendingPathComponent(".claude/worktrees/agent-1/Sources/Core/Runtime/AppIdentity.swift")

        #expect(SourceTree.isInNestedWorktree(file))
    }
}
