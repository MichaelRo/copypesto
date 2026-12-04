// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// A workflow file cut into its jobs by text, so a test can say which job holds a secret or a command.
struct WorkflowJobs {
    let jobs: [String: String]

    init(file: String) throws {
        let text = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/\(file)"),
            encoding: .utf8
        )
        let section = try #require(text.components(separatedBy: "\njobs:\n").dropFirst().first)
        var result: [String: String] = [:]
        var name: String?
        for line in section.components(separatedBy: "\n") {
            if line.hasPrefix("  "), !line.hasPrefix("   "), line.hasSuffix(":"), !line.hasPrefix("  #") {
                name = String(line.dropFirst(2).dropLast())
                result[name ?? ""] = ""
            } else if let name {
                result[name, default: ""] += line + "\n"
            }
        }
        jobs = result
    }

    func job(_ name: String) throws -> String {
        try #require(jobs[name], "no job named \(name)")
    }

    func needs(_ name: String) throws -> Set<String> {
        let body = try job(name)
        let line = try #require(
            body.components(separatedBy: "\n").first { $0.hasPrefix("    needs:") },
            "\(name) has no needs"
        )
        let list = line.dropFirst("    needs:".count).trimmingCharacters(in: CharacterSet(charactersIn: " []"))
        return Set(list.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }
}
