// SPDX-License-Identifier: MIT
import Foundation

/// Which directory of `PestoCore` names a type that another directory declares. A reference is a capitalized word of
/// six or more letters, outside comments and string literals (an interpolation inside one still counts), that is the
/// name of a top-level type declared in one other directory. A nested type is never a home, and a name declared in
/// two directories is skipped.
enum CoreDependencyScan {
    struct Source {
        let folder: String
        let text: String
    }

    private static let declaration = try? NSRegularExpression(
        pattern: #"^(?:public |internal |private |fileprivate |final |indirect |@\w+(?:\([^)]*\))? )*"#
            + #"(?:struct|class|enum|actor|protocol|typealias)\s+([A-Z][A-Za-z0-9_]*)"#,
        options: .anchorsMatchLines
    )
    private static let extensionHeader = try? NSRegularExpression(
        pattern: #"^(?:public |internal )?extension\s+([A-Z][A-Za-z0-9_.]*)\s*\{"#
    )
    private static let memberDeclaration = try? NSRegularExpression(
        pattern: #"^\s*(?:public |internal )?(?:static |class )?(?:var|let|func)\s+([a-z][A-Za-z0-9_]{4,})\b"#
    )
    private static let memberAccess = try? NSRegularExpression(pattern: #"[A-Za-z0-9_)\]]\.([a-z][A-Za-z0-9_]{4,})\b"#)
    private static let identifier = try? NSRegularExpression(pattern: #"\b[A-Z][A-Za-z0-9_]{5,}\b"#)
    private static let multilineString = try? NSRegularExpression(pattern: #""""[\s\S]*?""""#)
    private static let string = try? NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*""#)
    private static let interpolation = try? NSRegularExpression(pattern: #"\\\(([^)]*)\)"#)
    private static let comment = try? NSRegularExpression(pattern: #"//.*"#)
    /// Common Swift/Foundation member names that appear on many types; never treat `.name` as a cross-folder edge.
    private static let commonSystemMembers: Set<String> = [
        "append", "value", "remove", "removeValue", "reset", "values", "count", "isEmpty", "first", "sorted", "index",
        "object", "string", "double", "integer", "objectForKey", "setValue", "stringValue", "rawValue", "description",
        "debugDescription", "formatted", "environment", "unavailable"
    ]

    /// Top-level type names declared in more than one Core folder (should always be empty so no edge is silently
    /// dropped).
    static func ambiguousTypes(_ sources: [Source]) -> Set<String> {
        var declaredIn: [String: String] = [:]
        var ambiguous: Set<String> = []
        for source in sources {
            let range = NSRange(source.text.startIndex..., in: source.text)
            for match in declaration?.matches(in: source.text, range: range) ?? [] {
                guard let name = Range(match.range(at: 1), in: source.text).map({ String(source.text[$0]) }) else {
                    continue
                }
                if let existing = declaredIn[name], existing != source.folder { ambiguous.insert(name) }
                declaredIn[name] = source.folder
            }
        }
        return ambiguous
    }

    static func edges(_ sources: [Source], shared: Set<String> = ["Model"]) -> Set<String> {
        let types = collectTypes(in: sources)
        let extMembers = collectExtensionMembers(in: sources, coreTypes: Set(types.home.keys))
        var found: Set<String> = []
        for source in sources {
            let code = code(of: source.text)
            collectMatches(
                in: code, using: identifier, group: 0, folder: source.folder,
                homes: types.home, ambiguous: types.ambiguous, shared: shared, into: &found
            )
            collectMatches(
                in: code, using: memberAccess, group: 1, folder: source.folder,
                homes: extMembers.home, ambiguous: extMembers.ambiguous, shared: shared, into: &found
            )
        }
        return found
    }

    private static func collectTypes(in sources: [Source]) -> (home: [String: String], ambiguous: Set<String>) {
        var home: [String: String] = [:]
        var ambiguous: Set<String> = []
        for source in sources {
            let range = NSRange(source.text.startIndex..., in: source.text)
            for match in declaration?.matches(in: source.text, range: range) ?? [] {
                guard let name = Range(match.range(at: 1), in: source.text).map({ String(source.text[$0]) }) else {
                    continue
                }
                if let existing = home[name], existing != source.folder { ambiguous.insert(name) }
                home[name] = source.folder
            }
        }
        return (home, ambiguous)
    }

    private static func collectExtensionMembers(
        in sources: [Source], coreTypes: Set<String>
    )
    -> (home: [String: String], ambiguous: Set<String>) {
        var home: [String: String] = [:]
        var ambiguous: Set<String> = []
        for source in sources {
            for member in externalExtensionMembers(in: source.text, coreTypes: coreTypes) {
                if let existing = home[member], existing != source.folder { ambiguous.insert(member) }
                home[member] = source.folder
            }
        }
        return (home, ambiguous)
    }

    // swiftlint:disable:next function_parameter_count
    private static func collectMatches(
        in code: String, using regex: NSRegularExpression?, group: Int, folder: String,
        homes: [String: String], ambiguous: Set<String>, shared: Set<String>, into found: inout Set<String>
    ) {
        for match in regex?.matches(in: code, range: NSRange(code.startIndex..., in: code)) ?? [] {
            guard let range = Range(match.range(at: group), in: code) else { continue }
            let name = String(code[range])
            if let home = homes[name], home != folder, !shared.contains(home), !ambiguous.contains(name) {
                found.insert("\(folder)->\(home)")
            }
        }
    }

    private static func externalExtensionMembers(in text: String, coreTypes: Set<String>) -> [String] {
        var members: [String] = []
        var depth = 0
        var insideExternalExtension = false
        for rawLine in text.components(separatedBy: "\n") {
            let line = comment?.stringByReplacingMatches(
                in: rawLine, range: NSRange(rawLine.startIndex..., in: rawLine), withTemplate: ""
            ) ?? rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if depth == 0,
               let match = extensionHeader?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let typeRange = Range(match.range(at: 1), in: trimmed)
            {
                let extendedType = String(trimmed[typeRange]).split(separator: ".").first.map(String.init) ?? ""
                insideExternalExtension = !coreTypes.contains(extendedType)
            } else if insideExternalExtension, depth == 1,
                      !trimmed.hasPrefix("private "), !trimmed.hasPrefix("fileprivate "),
                      let match = memberDeclaration?.firstMatch(
                          in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)
                      ),
                      let nameRange = Range(match.range(at: 1), in: trimmed)
            {
                let name = String(trimmed[nameRange])
                if !commonSystemMembers.contains(name) {
                    members.append(name)
                }
            }
            for ch in line {
                if ch == "{" { depth += 1 } else if ch == "}" { depth = max(0, depth - 1) }
            }
            if depth == 0 { insideExternalExtension = false }
        }
        return members
    }

    /// The first loop among "A->B" edges as a path that starts and ends on the same directory, or nil.
    static func cycle(in edges: Set<String>) -> [String]? {
        var next: [String: [String]] = [:]
        for edge in edges.sorted() {
            let parts = edge.components(separatedBy: "->")
            guard parts.count == 2 else { continue }
            next[parts[0], default: []].append(parts[1])
        }
        var finished: Set<String> = []
        func visit(_ node: String, path: [String]) -> [String]? {
            if let start = path.firstIndex(of: node) { return Array(path[start...]) + [node] }
            if finished.contains(node) { return nil }
            for neighbour in next[node] ?? [] {
                if let loop = visit(neighbour, path: path + [node]) { return loop }
            }
            finished.insert(node)
            return nil
        }
        for node in next.keys.sorted() {
            if let loop = visit(node, path: []) { return loop }
        }
        return nil
    }

    private static func code(of text: String) -> String {
        var result = text
        for expression in [multilineString, string] {
            guard let expression else { continue }
            let matches = expression.matches(in: result, range: NSRange(result.startIndex..., in: result))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: result) else { continue }
                result.replaceSubrange(range, with: " " + interpolations(in: String(result[range])) + " ")
            }
        }
        return comment?.stringByReplacingMatches(
            in: result, range: NSRange(result.startIndex..., in: result), withTemplate: ""
        ) ?? result
    }

    private static func interpolations(in literal: String) -> String {
        let matches = interpolation?.matches(in: literal, range: NSRange(literal.startIndex..., in: literal)) ?? []
        return matches.compactMap { Range($0.range(at: 1), in: literal).map { String(literal[$0]) } }
            .joined(separator: " ")
    }
}
