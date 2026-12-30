import Darwin
import Foundation

/// Coordinates Opsi A persistent interactive `zsh` PTY sessions, batch controls, and crash recovery.
public final class PtyManager: @unchecked Sendable {
    static let outputFlushIntervalMs = 16
    static let outputFlushMaxBytes = 32 * 1024
    static let ringBufferMaxChars = 400_000
    static let stopGracePeriodSec = 2.5
    static let autoRestartDelaySec = 1.5
    static let crashLoopWindowSec: TimeInterval = 60.0
    static let crashLoopMaxRestarts = 5
    static let shellReadyTimeoutSec = 2.5
    static let userInterruptGraceSec: TimeInterval = 3.5

    let lock = NSLock()
    let batchQueue = DispatchQueue(label: "com.waaldeck.ptymanager.batch", qos: .userInteractive)
    var sessions: [String: PtyManagedSession] = [:]
    var batchToken: UInt64 = 0

    public var onData: ((_ serverId: String, _ chunk: String) -> Void)?
    public var onStatus: ((_ info: ServerRuntimeInfo) -> Void)?
    public var onCrash: ((_ event: ServerCrashEvent) -> Void)?
    public var onStarted: ((_ serverId: String) -> Void)?

    public init() {}

    // MARK: - Public Queries & I/O

    public func getStatus(serverId: String) -> ServerRuntimeInfo {
        lock.lock()
        defer { lock.unlock() }
        return sessions[serverId]?.runtime ?? ServerRuntimeInfo(serverId: serverId, state: .stopped)
    }

    public func getAllStatuses() -> [String: ServerRuntimeInfo] {
        lock.lock()
        defer { lock.unlock() }
        var result: [String: ServerRuntimeInfo] = [:]
        for (id, session) in sessions {
            result[id] = session.runtime
        }
        return result
    }

    public func getRunningPids() -> [String: pid_t] {
        lock.lock()
        defer { lock.unlock() }
        var pids: [String: pid_t] = [:]
        for (id, session) in sessions where session.runtime.state == .running {
            if let pid = session.runtime.pid {
                pids[id] = pid
            }
        }
        return pids
    }

    public func getBuffer(serverId: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        return sessions[serverId]?.ringBuffer ?? ""
    }

    public func clearBuffer(serverId: String) {
        lock.lock()
        sessions[serverId]?.ringBuffer = ""
        lock.unlock()
    }

    public func clearAllBuffers() {
        lock.lock()
        for session in sessions.values {
            session.ringBuffer = ""
        }
        lock.unlock()
    }

    public func write(serverId: String, data: String) {
        lock.lock()
        guard let session = sessions[serverId] else {
            lock.unlock()
            return
        }
        if data.contains("\u{03}") {
            session.lastInterruptAt = Date()
        }
        guard let pty = session.ptySession else {
            lock.unlock()
            return
        }
        if !session.shellReady {
            session.pendingInputBeforeReady.append(data)
            lock.unlock()
            return
        }
        lock.unlock()
        pty.write(data)
    }

    public func resize(serverId: String, cols: Int, rows: Int) {
        lock.lock()
        let pty = sessions[serverId]?.ptySession
        lock.unlock()
        pty?.resize(cols: cols, rows: rows)
    }

    public func updatePorts(_ portsByServer: [String: [Int]]) {
        var changed: [ServerRuntimeInfo] = []
        lock.lock()
        for (serverId, nextPorts) in portsByServer {
            guard let session = sessions[serverId], session.runtime.state == .running else { continue }
            if session.runtime.ports != nextPorts {
                session.runtime.ports = nextPorts
                changed.append(session.runtime)
            }
        }
        lock.unlock()

        for snapshot in changed {
            onStatus?(snapshot)
        }
    }

    public func updateResources(_ usageByServer: [String: (cpuPercent: Double, memoryMb: Int)]) {
        var changed: [ServerRuntimeInfo] = []
        lock.lock()
        for (serverId, usage) in usageByServer {
            guard let session = sessions[serverId], session.runtime.state == .running else { continue }
            let prevCpu = session.runtime.cpuPercent
            let prevMem = session.runtime.memoryMb
            let cpuChanged = prevCpu == nil || abs(usage.cpuPercent - (prevCpu ?? 0)) >= 0.2
            let memChanged = prevMem == nil || abs(usage.memoryMb - (prevMem ?? 0)) >= 1
            if cpuChanged || memChanged {
                session.runtime.cpuPercent = usage.cpuPercent
                session.runtime.memoryMb = usage.memoryMb
                changed.append(session.runtime)
            }
        }
        lock.unlock()

        for snapshot in changed {
            onStatus?(snapshot)
        }
    }

    // MARK: - Lifecycle (Opsi A Persistent Interactive Shell)

    @discardableResult
    public func openShell(
        config: ServerConfig,
        dimensions: PtyDimensions? = nil,
        initialInput: String? = nil
    ) async -> ServerRuntimeInfo {
        let session = getOrCreateSession(config.id)
        let pendingStop = lock.withLock { () -> Task<ServerRuntimeInfo, Never>? in
            clearAutoRestartTimerLocked(session)
            session.lastConfig = config
            if let dimensions {
                session.lastDimensions = dimensions
            }
            return session.activeStopTask
        }

        if let pendingStop {
            _ = await pendingStop.value
        }

        let alreadyOpen = lock.withLock { () -> Bool in
            let isOpen = session.ptySession != nil
            if !isOpen, let initialInput, !initialInput.isEmpty {
                session.pendingInputBeforeReady.append(initialInput)
            }
            return isOpen
        }

        if alreadyOpen {
            if let initialInput, !initialInput.isEmpty {
                write(serverId: config.id, data: initialInput)
            }
            return getStatus(serverId: config.id)
        }

        _ = await spawnInteractiveShell(
            session: session,
            config: config,
            dimensions: dimensions,
            initialState: .shell
        )
        return getStatus(serverId: config.id)
    }

    @discardableResult
    public func startServer(
        config: ServerConfig,
        dimensions: PtyDimensions? = nil,
        isAutoRestart: Bool = false
    ) async -> ServerRuntimeInfo {
        let session = getOrCreateSession(config.id)
        let pendingStop = lock.withLock { () -> Task<ServerRuntimeInfo, Never>? in
            clearAutoRestartTimerLocked(session)
            if !isAutoRestart {
                session.recentCrashTimestamps.removeAll()
                session.restartCount = 0
            }
            session.lastConfig = config
            if let dimensions {
                session.lastDimensions = dimensions
            }
            return session.activeStopTask
        }

        if let pendingStop {
            _ = await pendingStop.value
        }

        let trimmedCommand = config.command.trimmingCharacters(in: .whitespacesAndNewlines)

        let (hasExistingPty, currentState) = lock.withLock {
            (session.ptySession != nil, session.runtime.state)
        }

        if hasExistingPty {
            if currentState == .running {
                _ = await stopRunningCommandInShell(session)
            }
        } else {
            let spawned = await spawnInteractiveShell(
                session: session,
                config: config,
                dimensions: dimensions,
                initialState: trimmedCommand.isEmpty ? .shell : .starting
            )
            if !spawned {
                return getStatus(serverId: config.id)
            }
        }

        if trimmedCommand.isEmpty {
            let snapshot = mutateRuntime(session) { runtime in
                runtime.state = .shell
                runtime.ports = []
                runtime.cpuPercent = nil
                runtime.memoryMb = nil
                runtime.restartCount = session.restartCount
            }
            onStatus?(snapshot)
            return snapshot
        }

        await waitForShellReady(session)

        let (pty, snapshot) = lock.withLock { () -> (PtySession?, ServerRuntimeInfo) in
            guard let pty = session.ptySession else {
                return (nil, session.runtime)
            }
            session.manualStopCommand = false
            session.managedCommandActive = true
            session.runtime.state = .running
            session.runtime.startedAt = Date()
            session.runtime.exitCode = nil
            session.runtime.errorMessage = nil
            session.runtime.restartCount = session.restartCount
            return (pty, session.runtime)
        }

        guard let pty else {
            return snapshot
        }

        onStatus?(snapshot)
        pty.write("\u{15}\(trimmedCommand)\r")
        onStarted?(config.id)
        return snapshot
    }

    @discardableResult
    public func stopServer(serverId: String) async -> ServerRuntimeInfo {
        let (session, hasPty, currentState) = lock.withLock { () -> (PtyManagedSession?, Bool, ServerState) in
            guard let session = sessions[serverId] else {
                return (nil, false, .stopped)
            }
            clearAutoRestartTimerLocked(session)
            session.recentCrashTimestamps.removeAll()
            return (session, session.ptySession != nil, session.runtime.state)
        }

        guard let session else {
            return ServerRuntimeInfo(serverId: serverId, state: .stopped)
        }
        if !hasPty {
            return getStatus(serverId: serverId)
        }
        if currentState == .shell {
            return await closeShell(serverId: serverId)
        }
        return await stopRunningCommandInShell(session)
    }

    @discardableResult
    public func closeShell(serverId: String) async -> ServerRuntimeInfo {
        let (session, pendingStop) = lock.withLock { () -> (PtyManagedSession?, Task<ServerRuntimeInfo, Never>?) in
            guard let session = sessions[serverId] else {
                return (nil, nil)
            }
            clearAutoRestartTimerLocked(session)
            session.recentCrashTimestamps.removeAll()
            session.pendingInputBeforeReady.removeAll()
            return (session, session.activeStopTask)
        }

        guard let session else {
            return ServerRuntimeInfo(serverId: serverId, state: .stopped)
        }

        if let pendingStop {
            _ = await pendingStop.value
        }

        return await performCloseShell(session: session)
    }

    @discardableResult
    public func restartServer(
        config: ServerConfig,
        dimensions: PtyDimensions? = nil
    ) async -> ServerRuntimeInfo {
        let (session, isRunning) = lock.withLock { () -> (PtyManagedSession?, Bool) in
            let session = sessions[config.id]
            let running = session?.ptySession != nil && session?.runtime.state == .running
            return (session, running)
        }

        if let session, isRunning {
            _ = await stopRunningCommandInShell(session)
        }
        return await startServer(config: config, dimensions: dimensions)
    }

    @discardableResult
    public func startAllServers(
        _ servers: [ServerConfig],
        dimensions: PtyDimensions? = nil
    ) async -> [ServerRuntimeInfo] {
        let token = lock.withLock { () -> UInt64 in
            batchToken &+= 1
            return batchToken
        }

        var results: [ServerRuntimeInfo] = []
        for (index, server) in servers.enumerated() {
            if !isBatchTokenCurrent(token) { break }

            let current = getStatus(serverId: server.id)
            if current.state == .running || current.state == .starting {
                results.append(current)
            } else {
                let started = await startServer(config: server, dimensions: dimensions)
                results.append(started)
            }

            if !isBatchTokenCurrent(token) { break }

            let delayMs = max(0, server.startupDelayMs ?? 0)
            if delayMs > 0 && index < servers.count - 1 {
                let continued = await delayWithCancellation(ms: delayMs, token: token)
                if !continued { break }
            }
        }
        return results
    }

    @discardableResult
    public func stopAllServers() async -> [ServerRuntimeInfo] {
        let activeIds = lock.withLock { () -> [String] in
            batchToken &+= 1
            return sessions.values
                .filter { $0.ptySession != nil || $0.autoRestartTimer != nil }
                .map { $0.serverId }
        }

        return await withTaskGroup(of: ServerRuntimeInfo.self) { group in
            for id in activeIds {
                group.addTask {
                    await self.closeShell(serverId: id)
                }
            }
            var collected: [ServerRuntimeInfo] = []
            for await status in group {
                collected.append(status)
            }
            return collected
        }
    }

    @discardableResult
    public func restartAllServers(
        _ servers: [ServerConfig],
        dimensions: PtyDimensions? = nil
    ) async -> [ServerRuntimeInfo] {
        _ = await stopAllServers()
        return await startAllServers(servers, dimensions: dimensions)
    }

    public func stopAllSync(timeoutSec: TimeInterval = 4.0) {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            _ = await self.stopAllServers()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeoutSec)
    }

    // MARK: - Shared Internal Helpers

    func mutateRuntime(
        _ session: PtyManagedSession,
        _ block: (inout ServerRuntimeInfo) -> Void
    ) -> ServerRuntimeInfo {
        lock.lock()
        block(&session.runtime)
        let snapshot = session.runtime
        lock.unlock()
        return snapshot
    }

    private func getOrCreateSession(_ serverId: String) -> PtyManagedSession {
        lock.lock()
        defer { lock.unlock() }
        if let existing = sessions[serverId] {
            return existing
        }
        let created = PtyManagedSession(serverId: serverId)
        sessions[serverId] = created
        return created
    }

    private func clearAutoRestartTimerLocked(_ session: PtyManagedSession) {
        session.autoRestartTimer?.cancel()
        session.autoRestartTimer = nil
    }

    private func isBatchTokenCurrent(_ token: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return batchToken == token
    }

    private func delayWithCancellation(ms: Int, token: UInt64) async -> Bool {
        let deadline = Date().addingTimeInterval(Double(ms) / 1000.0)
        while Date() < deadline {
            if !isBatchTokenCurrent(token) { return false }
            let remainingNs = UInt64(max(0.01, min(0.08, deadline.timeIntervalSinceNow)) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: remainingNs)
        }
        return isBatchTokenCurrent(token)
    }
}
