// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// Alfred and Flycut note the app a clip came from by where it was. An app that has been removed since cannot say what
/// it is, so one on the exclusion list is known by its name there: its clips stay out all the same.
enum SourceAppAtPath {
    static func bundleID(_ path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        if let bundleID = Bundle(url: url)?.bundleIdentifier { return bundleID }
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        return ExclusionRules.defaultExcludedAppNames.sorted { $0.value.count > $1.value.count }.first {
            name == $0.value.lowercased() || name.hasPrefix($0.value.lowercased() + " ")
        }?.key
    }
}
#endif
