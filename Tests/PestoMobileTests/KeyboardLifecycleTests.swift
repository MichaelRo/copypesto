// SPDX-License-Identifier: MIT
import Darwin
import Foundation
import Testing
import UIKit
@testable import PestoMobile

@Suite("Wave 6 Keyboard 10-open lifecycle & RAM plateau gate")
@MainActor
struct KeyboardLifecycleTests {
    private final class WeakBox {
        weak var controller: KeyboardViewController?
        init(_ controller: KeyboardViewController) {
            self.controller = controller
        }
    }

    private static func physicalFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576.0
    }

    @Test("Wave 6: 10 consecutive KeyboardViewController open/close cycles deallocate every controller cleanly")
    func whenOpeningAndClosingKeyboardTenTimes_thenAllControllersDeallocate() async {
        var tracked: [WeakBox] = []
        var midFootprintMB: Double = 0

        for cycle in 1...10 {
            autoreleasepool {
                let vc = KeyboardViewController()
                tracked.append(WeakBox(vc))
                vc.loadViewIfNeeded()
                vc.viewWillAppear(false)
                vc.viewDidAppear(false)
                vc.viewWillDisappear(false)
                vc.viewDidDisappear(false)
            }
            // Yield a runloop turn so Swift 6 `isolated deinit` drains cleanly onto `@MainActor`.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(30))
            if cycle == 5 {
                midFootprintMB = Self.physicalFootprintMB()
            }
        }

        // Wait briefly for any queued `isolated deinit` to finish.
        let deadline = ContinuousClock.now + .seconds(2)
        while tracked.contains(where: { $0.controller != nil }), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }

        let leaked = tracked.count(where: { $0.controller != nil })
        #expect(
            leaked == 0,
            "Expected zero leaked KeyboardViewControllers after 10 open/close cycles (leaked \(leaked))"
        )

        // Process-wide `phys_footprint` is only free of sibling-suite allocations in an isolated run.
        if ProcessInfo.processInfo.environment["PESTO_ISOLATED_MEM_CHECK"] == "1" {
            let endFootprintMB = Self.physicalFootprintMB()
            if midFootprintMB > 0, endFootprintMB > 0 {
                let growthMB = endFootprintMB - midFootprintMB
                #expect(
                    growthMB < 12.0,
                    "Expected flat RAM across cycles 5->10 (grew \(String(format: "%.1f", growthMB)) MB)"
                )
            }
        }
    }
}
