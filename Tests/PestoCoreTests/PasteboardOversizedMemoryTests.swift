// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import Darwin
import Foundation
import Testing
@testable import PestoCore

@Suite("Oversized pasteboard rejection does not retain tens of megabytes of RSS", .serialized)
struct PasteboardOversizedMemoryTests {
    private static func currentFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return info.phys_footprint
    }

    @Test("rejecting a 50 MB pasteboard copy returns physical footprint within 30 MB of baseline")
    func when50MBPasteboardCopyRejected_thenFootprintReturnsNearBaseline() {
        let boardName = NSPasteboard.Name("net.copypesto.test.oversized.\(UUID().uuidString)")
        let board = NSPasteboard(name: boardName)
        defer { board.releaseGlobally() }

        let size = 50 * 1024 * 1024
        autoreleasepool {
            board.clearContents()
            let payload = Data(repeating: 0x41, count: size)
            board.setData(payload, forType: .string)
        }
        let reader = SystemPasteboard(board)
        // Process-wide `phys_footprint` is shared with sibling parallel suites; take the lowest delta across up to 3
        // passes (a neighbor's allocation can only add to a pass, whereas a real 50 MB retention fails every pass).
        let assertsFootprint = ProcessInfo.processInfo.environment["CI"] == nil
        var bestDeltaMB = Double.infinity
        for _ in 0..<3 {
            malloc_zone_pressure_relief(nil, 0)
            let baseline = Self.currentFootprintBytes()
            let outcome = reader.boundedData(forType: .string, maxBytes: ClipSizePolicy.maxTextBytes)
            switch outcome {
            case let .tooLarge(byteCount):
                #expect(byteCount == size)
            default:
                Issue.record("Expected .tooLarge for 50 MB payload, got \(outcome)")
            }
            malloc_zone_pressure_relief(nil, 0)
            let after = Self.currentFootprintBytes()
            let deltaMB = after > baseline ? Double(after - baseline) / (1024 * 1024) : 0
            bestDeltaMB = min(bestDeltaMB, deltaMB)
            if bestDeltaMB < 30.0 { break }
        }
        if assertsFootprint {
            #expect(bestDeltaMB < 30.0, "Post-rejection footprint delta was \(bestDeltaMB) MB (limit < 30 MB)")
        }
    }
}
#endif
