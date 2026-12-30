// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import CryptoKit
import Darwin
import Foundation

/// Isolated, auto-expiring sibling sandbox inside the real App Group container (`bench-quick-insert/`) plus its own
/// dedicated Keychain account (`quickInsertBenchKey`). Lets `PestoKeyboard.appex` benchmark real `.appex` spawn,
/// real Keychain XPC, AES-GCM decrypt, sidecars, `UIHostingController`, and Jetsam headroom without reading or
/// touching a single byte of the user's real `quick-insert.pestoquick` or real key. Compiled out of `Release`.
public enum KeyboardBenchSandbox {
    public struct Marker: Codable, Sendable {
        public let expiresAt: Date
        public init(expiresAt: Date) {
            self.expiresAt = expiresAt
        }
    }

    public struct Metric: Codable, Sendable {
        public let timestamp: Date
        public let isCold: Bool
        public let procAgeMs: Double
        public let viewDidLoadMs: Double
        public let keyFetchMs: Double
        public let fileOpenMs: Double
        public let additionsOpenMs: Double
        public let menuBuildMs: Double
        public let predecode6Ms: Double
        public let totalOpenMs: Double
        public let firstRenderMs: Double
        public let physFootprintMB: Double
        public let availableMemoryMB: Double
        public let entryCount: Int
        public let predecodedCount: Int
        public let liveVCCount: Int

        public init(
            timestamp: Date = .now,
            isCold: Bool,
            procAgeMs: Double,
            viewDidLoadMs: Double,
            keyFetchMs: Double,
            fileOpenMs: Double,
            additionsOpenMs: Double,
            menuBuildMs: Double,
            predecode6Ms: Double,
            totalOpenMs: Double,
            firstRenderMs: Double,
            physFootprintMB: Double,
            availableMemoryMB: Double,
            entryCount: Int,
            predecodedCount: Int,
            liveVCCount: Int = 0
        ) {
            self.timestamp = timestamp
            self.isCold = isCold
            self.procAgeMs = procAgeMs
            self.viewDidLoadMs = viewDidLoadMs
            self.keyFetchMs = keyFetchMs
            self.fileOpenMs = fileOpenMs
            self.additionsOpenMs = additionsOpenMs
            self.menuBuildMs = menuBuildMs
            self.predecode6Ms = predecode6Ms
            self.totalOpenMs = totalOpenMs
            self.firstRenderMs = firstRenderMs
            self.physFootprintMB = physFootprintMB
            self.availableMemoryMB = availableMemoryMB
            self.entryCount = entryCount
            self.predecodedCount = predecodedCount
            self.liveVCCount = liveVCCount
        }
    }

    private static let folderName = "bench-quick-insert"
    private static let markerName = "bench-active.json"
    private static let metricsName = "kb-metrics.jsonl"
    public static let benchKeyAccount = "\(AppIdentity.bundleID).quickInsertBenchKey"

    public static var rootDirectory: URL? {
        guard LaunchMode.current != .hostedTests else { return nil }
        #if os(iOS)
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.appGroupID)?
            .appendingPathComponent(folderName, isDirectory: true)
        #else
        return nil
        #endif
    }

    public static var activeDirectory: URL? {
        guard let root = rootDirectory else { return nil }
        let markerURL = root.appendingPathComponent(markerName)
        guard let data = FileManager.default.contents(atPath: markerURL.path),
              let marker = try? JSONDecoder().decode(Marker.self, from: data),
              marker.expiresAt > .now else
        {
            if FileManager.default.fileExists(atPath: root.path) {
                cleanup()
            }
            return nil
        }
        return root
    }

    public static func keyStore(bundle: Bundle = .main) -> SharedFileKeyStore {
        SharedFileKeyStore(
            secrets: SharedKeychainSecretStore(accessGroup: AppIdentity.quickInsertKeychainGroup(in: bundle)),
            account: benchKeyAccount
        )
    }

    public static func prepare(bundle: Bundle = .main) throws -> (root: URL, key: SymmetricKey) {
        guard let root = rootDirectory else {
            throw CocoaError(.fileNoSuchFile)
        }
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = keyStore(bundle: bundle)
        store.remove()
        let key = try store.loadOrCreate()
        return (root, key)
    }

    public static func markActive(in root: URL, ttlSeconds: TimeInterval = 240) throws {
        let marker = Marker(expiresAt: .now.addingTimeInterval(ttlSeconds))
        let encoded = try JSONEncoder().encode(marker)
        try encoded.write(to: root.appendingPathComponent(markerName), options: .atomic)
    }

    public static func appendMetric(_ metric: Metric) {
        guard let root = activeDirectory else { return }
        let url = root.appendingPathComponent(metricsName)
        guard var data = try? JSONEncoder().encode(metric) else { return }
        data.append(0x0A)
        if FileManager.default.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url)
        {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func readMetrics() -> [Metric] {
        guard let root = rootDirectory else { return [] }
        let url = root.appendingPathComponent(metricsName)
        guard let data = FileManager.default.contents(atPath: url.path),
              let text = String(data: data, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        return text.split(separator: "\n").compactMap { line in
            try? decoder.decode(Metric.self, from: Data(line.utf8))
        }
    }

    public static func cleanup(bundle: Bundle = .main) {
        keyStore(bundle: bundle).remove()
        if let root = rootDirectory {
            try? FileManager.default.removeItem(at: root)
        }
    }

    public static func currentFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576.0 : 0
    }

    public static func availableMemoryMB() -> Double {
        #if os(iOS)
        return Double(os_proc_available_memory()) / 1_048_576.0
        #else
        return 0
        #endif
    }

    public static func processAgeMs() -> Double {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return 0 }
        let startSec = Double(info.kp_proc.p_starttime.tv_sec) + Double(info.kp_proc.p_starttime.tv_usec) / 1_000_000.0
        let nowSec = Date().timeIntervalSince1970
        return max(0, (nowSec - startSec) * 1000.0)
    }
}
#endif
