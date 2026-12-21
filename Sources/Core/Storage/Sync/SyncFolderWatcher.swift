// SPDX-License-Identifier: MIT
#if os(macOS)
import CoreServices
import Foundation

/// Tells the sync service when something in the folder changed, so a segment from another Mac is read within a second
/// or two of arriving. A poll still runs, because a provider that fills a folder in the background may not raise
/// events.
private final class WatcherCallbackBox: Sendable {
    let onChange: @Sendable () -> Void

    init(_ onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }
}

private func makeFSEventStream(
    path: String,
    latency: TimeInterval,
    box: WatcherCallbackBox
)
-> FSEventStreamRef? {
    withExtendedLifetime(box) {
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<WatcherCallbackBox>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                guard let pointer else { return }
                Unmanaged<WatcherCallbackBox>.fromOpaque(pointer).release()
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<WatcherCallbackBox>.fromOpaque(info).takeUnretainedValue().onChange()
        }
        return FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, [path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        )
    }
}

@MainActor
final class SyncFolderWatcher {
    private let url: URL
    private let latency: TimeInterval
    private let onChange: @Sendable () -> Void
    /// Mutated only on `@MainActor`; marked `nonisolated(unsafe)` solely so nonisolated `deinit` (macOS 15 deployment
    /// target) can release the FSEvents stream once the last reference drops.
    private nonisolated(unsafe) var stream: FSEventStreamRef?
    private weak var activeCallbackBox: WatcherCallbackBox?
    var isWatching: Bool {
        stream != nil
    }

    var hasActiveCallbackBox: Bool {
        activeCallbackBox != nil
    }

    private let queue = DispatchQueue(label: "net.copypesto.pesto.sync.watcher")

    init(url: URL, latency: TimeInterval = 0.3, onChange: @escaping @Sendable () -> Void) {
        self.url = url
        self.latency = latency
        self.onChange = onChange
    }

    func start() {
        guard stream == nil else { return }
        let box = WatcherCallbackBox(onChange)
        guard let created = makeFSEventStream(path: url.path, latency: latency, box: box) else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return
        }
        activeCallbackBox = box
        stream = created
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
#else
import Foundation
import Synchronization

/// iOS has no FSEvents. A file presenter on the folder hears of a change anywhere below it, including a file the
/// folder's provider brings down. The service's poll still runs.
final class SyncFolderWatcher: NSObject, NSFilePresenter, Sendable {
    private struct LifecycleState {
        var isStarted = false
        var isStopped = false
        var isRegistered = false
    }

    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let onChange: @Sendable () -> Void
    private let state = Mutex(LifecycleState())

    init(url: URL, latency _: TimeInterval = 0.3, onChange: @escaping @Sendable () -> Void) {
        presentedItemURL = url
        self.onChange = onChange
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        presentedItemOperationQueue = queue
    }

    func start() {
        let shouldEnqueue = state.withLock { current -> Bool in
            guard !current.isStarted else { return false }
            current.isStarted = true
            current.isStopped = false
            return true
        }
        guard shouldEnqueue else { return }
        presentedItemOperationQueue.addOperation {
            let shouldAdd = self.state.withLock { !$0.isStopped }
            guard shouldAdd else { return }
            NSFileCoordinator.addFilePresenter(self)
            let stoppedDuringAdd = self.state.withLock { current -> Bool in
                if current.isStopped {
                    return true
                }
                current.isRegistered = true
                return false
            }
            if stoppedDuringAdd {
                NSFileCoordinator.removeFilePresenter(self)
            }
        }
    }

    func stop() {
        let removeNow = state.withLock { current -> Bool in
            current.isStopped = true
            if current.isRegistered {
                current.isRegistered = false
                return true
            }
            return false
        }
        if removeNow {
            NSFileCoordinator.removeFilePresenter(self)
        }
    }

    func presentedItemDidChange() {
        onChange()
    }

    func presentedSubitemDidChange(at _: URL) {
        onChange()
    }

    func presentedSubitemDidAppear(at _: URL) {
        onChange()
    }
}
#endif
