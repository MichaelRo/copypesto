// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import CryptoKit
import Darwin
import Foundation
import os
import PestoCore

extension KeyboardViewController {
    struct OpenStageTimings {
        let keyFetchMs: Double
        let fileOpenMs: Double
        let additionsOpenMs: Double
        let menuBuildMs: Double
        let predecode6Ms: Double
        let totalOpenMs: Double
    }

    nonisolated static func activeQuickInsertFile() -> QuickInsertFile? {
        if let bench = KeyboardBenchSandbox.activeDirectory {
            return QuickInsertFile(root: bench)
        }
        return QuickInsertFile.current
    }

    nonisolated static func activeQuickInsertKey() throws -> SymmetricKey? {
        if KeyboardBenchSandbox.activeDirectory != nil {
            return try KeyboardBenchSandbox.keyStore().key()
        }
        return try QuickInsertKeyStore.shared().key()
    }

    nonisolated static func activeAdditionsFile() -> KeyboardAdditionsFile? {
        if let bench = KeyboardBenchSandbox.activeDirectory {
            return KeyboardAdditionsFile(root: bench)
        }
        return KeyboardAdditionsFile.current
    }

    func recordBenchOpenIfNeeded(opened: Opened?) {
        let interval = benchFirstRenderInterval
        benchFirstRenderInterval = nil
        let startNanos = benchAppearStartNanos
        benchAppearStartNanos = 0
        guard startNanos > 0 else {
            interval?.end()
            return
        }
        let isCold = benchOpenCount == 0
        benchOpenCount += 1
        let didLoadMs = benchViewDidLoadMs
        let timings = opened?.stageTimings
        let entryCount = opened?.set?.entries.count ?? 0
        let predecodedCount = opened?.predecodedThumbnails.count ?? 0
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, 2_100_000
        ) { _, _ in
            interval?.end()
            let nowNanos = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let firstRenderMs = startNanos > 0 ? Double(nowNanos - startNanos) / 1_000_000.0 : 0
            let footprintMB = KeyboardBenchSandbox.currentFootprintMB()
            let availMB = KeyboardBenchSandbox.availableMemoryMB()
            let procAgeMs = KeyboardBenchSandbox.processAgeMs()
            let metric = KeyboardBenchSandbox.Metric(
                isCold: isCold,
                procAgeMs: procAgeMs,
                viewDidLoadMs: didLoadMs,
                keyFetchMs: timings?.keyFetchMs ?? 0,
                fileOpenMs: timings?.fileOpenMs ?? 0,
                additionsOpenMs: timings?.additionsOpenMs ?? 0,
                menuBuildMs: timings?.menuBuildMs ?? 0,
                predecode6Ms: timings?.predecode6Ms ?? 0,
                totalOpenMs: timings?.totalOpenMs ?? 0,
                firstRenderMs: firstRenderMs,
                physFootprintMB: footprintMB,
                availableMemoryMB: availMB,
                entryCount: entryCount,
                predecodedCount: predecodedCount
            )
            let line = String(
                format: "KB_APPEX cold=%d age=%.1fms didLoad=%.1fms key=%.1fms file=%.1fms "
                    + "add=%.1fms menu=%.1fms pre6=%.1fms open=%.1fms firstRender=%.1fms "
                    + "ram=%.1fMB avail=%.1fMB",
                isCold ? 1 : 0, procAgeMs, didLoadMs, metric.keyFetchMs, metric.fileOpenMs,
                metric.additionsOpenMs, metric.menuBuildMs, metric.predecode6Ms,
                metric.totalOpenMs, firstRenderMs, footprintMB, availMB
            )
            Self.logger.notice("\(line, privacy: .public)")
            KeyboardBenchSandbox.appendMetric(metric)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
#endif
