// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import Synchronization

protocol XPCConnectionHandle: AnyObject, Sendable {
    func configureHandlers(
        onInterrupt: @escaping @Sendable () -> Void,
        onInvalidate: @escaping @Sendable () -> Void
    )
    func resume()
    func invalidate()
    func proxy(errorHandler: @escaping @Sendable (any Error) -> Void) -> Any?
}

/// Wraps an `NSXPCConnection`, which Apple documents as thread-safe once configured; lifecycle mutations are serialized
/// by `XPCHelperChannel`.
final class LiveXPCConnection: XPCConnectionHandle, @unchecked Sendable {
    private let connection: NSXPCConnection

    init(serviceName: String, protocol proto: Protocol) {
        let conn = NSXPCConnection(serviceName: serviceName)
        conn.remoteObjectInterface = NSXPCInterface(with: proto)
        connection = conn
    }

    func configureHandlers(
        onInterrupt: @escaping @Sendable () -> Void,
        onInvalidate: @escaping @Sendable () -> Void
    ) {
        connection.interruptionHandler = onInterrupt
        connection.invalidationHandler = onInvalidate
    }

    func resume() {
        connection.resume()
    }

    func invalidate() {
        connection.invalidate()
    }

    func proxy(errorHandler: @escaping @Sendable (any Error) -> Void) -> Any? {
        connection.remoteObjectProxyWithErrorHandler(errorHandler)
    }
}

/// Shared lifecycle, concurrency-limiting, timeout, and sibling-retry channel for sandboxed XPC helpers
/// (`PestoImageDecoder.xpc` and `PestoMediaHelper.xpc`).
actor XPCHelperChannel<Proxy> {
    private enum AttemptResult<T: Sendable> {
        case value(T)
        case retryOnFreshConnection
        case failed
    }

    private struct CallState<T: Sendable> {
        var continuation: CheckedContinuation<AttemptResult<T>, Never>?
        var timeout: Task<Void, Never>?
        var finished = false
    }

    private let label: String
    private let logger: Logger
    private let maxConcurrent: Int
    private let requestTimeout: Duration
    private let idleDisconnectDelay: Duration?
    private let connectionFactory: @Sendable () -> any XPCConnectionHandle
    private var connection: (any XPCConnectionHandle)?
    private var connectionToken = UUID()
    private var invalidatedByTimeout: Set<UUID> = []
    private var inFlight = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []
    private var idleTask: Task<Void, Never>?

    init(
        label: String,
        category: String,
        maxConcurrent: Int = 3,
        requestTimeout: Duration,
        idleDisconnectDelay: Duration? = .seconds(30),
        connectionFactory: @escaping @Sendable () -> any XPCConnectionHandle
    ) {
        self.label = label
        logger = Logger(subsystem: AppIdentity.logSubsystem, category: category)
        self.maxConcurrent = max(1, maxConcurrent)
        self.requestTimeout = requestTimeout
        self.idleDisconnectDelay = idleDisconnectDelay
        self.connectionFactory = connectionFactory
    }

    func call<T: Sendable>(
        fallback: T,
        invoke: @escaping @Sendable (Proxy, @escaping @Sendable (T) -> Void) -> Void
    ) async
    -> T {
        for attempt in 0..<2 {
            switch await performOnce(invoke: invoke) {
            case let .value(result):
                return result
            case .retryOnFreshConnection where attempt == 0 && !Task.isCancelled:
                continue
            case .retryOnFreshConnection, .failed:
                return fallback
            }
        }
        return fallback
    }

    func invalidateForTesting() {
        invalidateConnection(matching: connectionToken, dueToTimeout: false)
    }

    private func activeConnection() -> (connection: any XPCConnectionHandle, token: UUID) {
        idleTask?.cancel()
        idleTask = nil
        if let connection {
            return (connection, connectionToken)
        }
        let token = UUID()
        let conn = connectionFactory()
        let name = label
        let log = logger
        conn.configureHandlers(
            onInterrupt: { [weak self] in
                log.warning("\(name, privacy: .public) interrupted; invalidating connection")
                Task { await self?.invalidateConnection(matching: token, dueToTimeout: false) }
            },
            onInvalidate: { [weak self] in
                log.warning("\(name, privacy: .public) invalidated")
                Task { await self?.invalidateConnection(matching: token, dueToTimeout: false) }
            }
        )
        conn.resume()
        connection = conn
        connectionToken = token
        return (conn, token)
    }

    private func invalidateConnection(matching token: UUID, dueToTimeout: Bool) {
        guard connectionToken == token else { return }
        idleTask?.cancel()
        idleTask = nil
        if dueToTimeout {
            if invalidatedByTimeout.count >= 16 { invalidatedByTimeout.removeAll() }
            invalidatedByTimeout.insert(token)
        }
        let stale = connection
        connection = nil
        connectionToken = UUID()
        stale?.invalidate()
    }

    private func wasInvalidatedByTimeout(_ token: UUID) -> Bool {
        invalidatedByTimeout.contains(token)
    }

    private func acquireSlot() async -> Bool {
        guard !Task.isCancelled else { return false }
        idleTask?.cancel()
        idleTask = nil
        if inFlight < maxConcurrent {
            inFlight += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                if inFlight < maxConcurrent {
                    inFlight += 1
                    continuation.resume(returning: true)
                    return
                }
                waiters.append((waiterID, continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiterID) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }

    private func releaseSlot() {
        if !waiters.isEmpty {
            waiters.removeFirst().continuation.resume(returning: true)
            return
        }
        inFlight = max(0, inFlight - 1)
        if inFlight == 0 {
            scheduleIdleDisconnectIfNeeded()
        }
    }

    private func scheduleIdleDisconnectIfNeeded() {
        idleTask?.cancel()
        idleTask = nil
        guard let delay = idleDisconnectDelay, connection != nil, inFlight == 0, waiters.isEmpty else { return }
        let token = connectionToken
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.disconnectIfIdle(matching: token)
        }
    }

    private func disconnectIfIdle(matching token: UUID) {
        guard inFlight == 0, waiters.isEmpty, connectionToken == token else { return }
        invalidateConnection(matching: token, dueToTimeout: false)
    }

    private func performOnce<T: Sendable>(
        invoke: @escaping @Sendable (Proxy, @escaping @Sendable (T) -> Void) -> Void
    ) async
    -> AttemptResult<T> {
        guard await acquireSlot() else { return .failed }
        defer { releaseSlot() }
        guard !Task.isCancelled else { return .failed }

        let (conn, token) = activeConnection()
        let gate = Mutex(CallState<T>())
        let finish: @Sendable (AttemptResult<T>) -> Void = { outcome in
            let (pending, timer) = gate.withLock { state -> (
                CheckedContinuation<AttemptResult<T>, Never>?, Task<Void, Never>?
            ) in
                guard !state.finished else { return (nil, nil) }
                state.finished = true
                let next = state.continuation
                let timeout = state.timeout
                state.continuation = nil
                state.timeout = nil
                return (next, timeout)
            }
            timer?.cancel()
            pending?.resume(returning: outcome)
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let alreadyFinished: Bool = gate.withLock { state in
                    if state.finished { return true }
                    state.continuation = continuation
                    return false
                }
                if alreadyFinished {
                    continuation.resume(returning: .failed)
                    return
                }
                if Task.isCancelled {
                    finish(.failed)
                    return
                }
                let timeout = startTimeout(token: token, isPending: { gate.withLock { !$0.finished } }, finish: finish)
                let cancelTimerNow: Bool = gate.withLock { state in
                    if state.finished { return true }
                    state.timeout = timeout
                    return false
                }
                if cancelTimerNow {
                    timeout.cancel()
                    return
                }
                let errHandler = makeErrorHandler(token: token, finish: finish)
                guard let proxy = conn.proxy(errorHandler: errHandler) as? Proxy else {
                    finish(.failed)
                    return
                }
                invoke(proxy) { finish(.value($0)) }
            }
        } onCancel: {
            finish(.failed)
        }
    }

    private func makeErrorHandler<T: Sendable>(
        token: UUID,
        finish: @escaping @Sendable (AttemptResult<T>) -> Void
    )
    -> @Sendable (any Error) -> Void {
        let name = label
        let log = logger
        return { [weak self] error in
            log.error("\(name, privacy: .public) XPC error: \(error.localizedDescription, privacy: .public)")
            Task {
                let retry = await self?.wasInvalidatedByTimeout(token) ?? false
                finish(retry ? .retryOnFreshConnection : .failed)
            }
        }
    }

    private func startTimeout<T: Sendable>(
        token: UUID,
        isPending: @escaping @Sendable () -> Bool,
        finish: @escaping @Sendable (AttemptResult<T>) -> Void
    )
    -> Task<Void, Never> {
        let timeoutDuration = requestTimeout
        let name = label
        let log = logger
        return Task { [weak self] in
            try? await Task.sleep(for: timeoutDuration)
            guard !Task.isCancelled, isPending() else { return }
            log.error("\(name, privacy: .public) request timed out; invalidating helper")
            await self?.invalidateConnection(matching: token, dueToTimeout: true)
            finish(.failed)
        }
    }
}
