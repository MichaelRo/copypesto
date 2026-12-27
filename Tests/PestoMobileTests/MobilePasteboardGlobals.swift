// SPDX-License-Identifier: MIT
import Testing

/// Every suite that reads or writes process-wide globals (`AppPasteboard.general` or `AppDefaults.store`) nests here,
/// so they run one at a time: Swift Testing runs suites in parallel, and two suites mutating the clipboard or shared
/// `UserDefaults` under each other caused flaky CI failures. The Mac's hosted tests do the same with `HostedGlobals`.
@Suite(.serialized)
enum MobilePasteboardGlobals {}
