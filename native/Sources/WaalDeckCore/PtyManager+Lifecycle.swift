import Darwin
import Foundation

extension PtyManager {
    func spawnInteractiveShell(
        session: PtyManagedSession,
        config: ServerConfig,
        dimensions: PtyDimensions?,
        initialState: ServerState
    ) async -> Bool {
        let rawCwd = config.cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetCwd = rawCwd.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.path : rawCwd

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetCwd, isDirectory: &isDir), isDir.boolValue else {
            let errorMessage = "Directory does not exist: \(targetCwd)"
            let snapshot = mutateRuntime(session) { runtime in
                runtime.state = .error
                runtime.ports = []
                runtime.cpuPercent = nil
                runtime.memoryMb = nil
                runtime.errorMessage = errorMessage
            }
            queueOutput(session, "\r\n\u{1B}[31m[WaalDeck] \(errorMessage)\u{1B}[0m\r\n")
            flushOutput(session)
            onStatus?(snapshot)
            return false
        }

        let rawShell = config.shell?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let shell = rawShell.isEmpty ? ShellEnv.shared.defaultShell : rawShell
        let baseEnv = ShellEnv.shared.resolve(shellPath: shell)
        let useZshIntegration = ZshIntegration.isZshShell(shell)

        var mergedEnv = baseEnv
        if let customEnv = config.env {
            for (k, v) in customEnv {
                mergedEnv[k] = v
            }
        }
        mergedEnv["TERM"] = "xterm-256color"
        mergedEnv["COLORTERM"] = "truecolor"
        mergedEnv["SHELL_SESSIONS_DISABLE"] = "1"

        if useZshIntegration {
            mergedEnv["WAALDECK_ORIG_ZDOTDIR"] = baseEnv["ZDOTDIR"] ?? FileManager.default.homeDirectoryForCurrentUser.path
            mergedEnv["ZDOTDIR"] = ZshIntegration.ensureIntegrationDir()
        }

        let dims = dimensions ?? session.lastDimensions ?? PtyDimensions()
        let cols = max(20, dims.cols)
        let rows = max(8, dims.rows)

        lock.withLock {
            session.resetForSpawn(useZshIntegration: useZshIntegration)
        }

        do {
            let pty = try PtySession.spawn(
                shell: shell,
                arguments: ["-l"],
                cwd: targetCwd,
                env: mergedEnv,
                cols: cols,
                rows: rows,
                onOutput: { [weak self, weak session] slice in
                    guard let self, let session else { return }
                    self.processPtyBytes(session, slice)
                },
                onExit: { [weak self, weak session] code in
                    guard let self, let session else { return }
                    self.handlePtyProcessExit(session, exitCode: code)
                }
            )

            let snapshot = lock.withLock { () -> ServerRuntimeInfo in
                session.ptySession = pty
                session.runtime = ServerRuntimeInfo(
                    serverId: config.id,
                    state: initialState,
                    pid: pty.pid,
                    ports: [],
                    restartCount: session.restartCount
                )
                return session.runtime
            }

            onStatus?(snapshot)
            return true
        } catch {
            let errorMessage = error.localizedDescription
            let snapshot = mutateRuntime(session) { runtime in
                session.ptySession = nil
                runtime.state = .error
                runtime.ports = []
                runtime.errorMessage = errorMessage
            }
            queueOutput(session, "\r\n\u{1B}[31m[WaalDeck] Failed to start PTY: \(errorMessage)\u{1B}[0m\r\n")
            flushOutput(session)
            onStatus?(snapshot)
            return false
        }
    }

    func performCloseShell(session: PtyManagedSession) async -> ServerRuntimeInfo {
        enum ClosePrep {
            case alreadyStopped(ServerRuntimeInfo)
            case scheduled(Task<ServerRuntimeInfo, Never>, ServerRuntimeInfo)
        }

        let prep = lock.withLock { () -> ClosePrep in
            guard let activePty = session.ptySession else {
                return .alreadyStopped(session.runtime)
            }

            let stopTask = Task<ServerRuntimeInfo, Never> {
                let rootPid = activePty.pid
                let descendants = ProcessTree.listDescendantPids(rootPid: rootPid)

                if rootPid > 0 {
                    _ = Darwin.kill(-rootPid, SIGTERM)
                }
                ProcessTree.signalPids(descendants, signal: SIGTERM)
                if rootPid > 0 {
                    _ = Darwin.kill(rootPid, SIGTERM)
                }

                let exitedGracefully = await self.waitForProcessExit(
                    session: session,
                    activePty: activePty,
                    rootPid: rootPid,
                    timeoutSec: PtyManager.stopGracePeriodSec
                )

                if !exitedGracefully {
                    let remaining = ProcessTree.listDescendantPids(rootPid: rootPid)
                    if rootPid > 0 {
                        _ = Darwin.kill(-rootPid, SIGKILL)
                    }
                    ProcessTree.signalPids(remaining, signal: SIGKILL)
                    if rootPid > 0 {
                        _ = Darwin.kill(rootPid, SIGKILL)
                    }
                    _ = await self.waitForProcessExit(
                        session: session,
                        activePty: activePty,
                        rootPid: rootPid,
                        timeoutSec: 0.6
                    )
                }

                activePty.closeSession()
                self.flushOutput(session)

                let (emitted, finalSnapshot) = self.lock.withLock { () -> (ServerRuntimeInfo?, ServerRuntimeInfo) in
                    var emittedInfo: ServerRuntimeInfo?
                    if session.ptySession === activePty {
                        session.ptySession = nil
                        session.managedCommandActive = false
                        session.manualStopCommand = false
                        session.isClosingShell = false
                        session.runtime = ServerRuntimeInfo(
                            serverId: session.serverId,
                            state: .stopped,
                            pid: nil,
                            ports: [],
                            cpuPercent: nil,
                            memoryMb: nil,
                            exitCode: session.runtime.exitCode ?? 0,
                            startedAt: nil,
                            restartCount: session.restartCount
                        )
                        emittedInfo = session.runtime
                    }
                    session.activeStopTask = nil
                    return (emittedInfo, session.runtime)
                }

                if let emitted {
                    self.onStatus?(emitted)
                }
                return finalSnapshot
            }

            session.manualStopCommand = true
            session.isClosingShell = true
            session.runtime.state = .stopping
            session.activeStopTask = stopTask
            return .scheduled(stopTask, session.runtime)
        }

        switch prep {
        case .alreadyStopped(let snapshot):
            return snapshot
        case .scheduled(let stopTask, let stoppingSnapshot):
            onStatus?(stoppingSnapshot)
            return await stopTask.value
        }
    }

    func stopRunningCommandInShell(_ session: PtyManagedSession) async -> ServerRuntimeInfo {
        enum StopPrep {
            case existing(Task<ServerRuntimeInfo, Never>)
            case idle(ServerRuntimeInfo)
            case scheduled(Task<ServerRuntimeInfo, Never>, ServerRuntimeInfo)
        }

        let prep = lock.withLock { () -> StopPrep in
            if let activeTask = session.activeStopTask {
                return .existing(activeTask)
            }
            guard let activePty = session.ptySession else {
                return .idle(session.runtime)
            }

            let stopTask = Task<ServerRuntimeInfo, Never> {
                let descendants = ProcessTree.listDescendantPids(rootPid: activePty.pid)
                if !descendants.isEmpty {
                    ProcessTree.signalPids(descendants, signal: SIGTERM)
                    let cleared = await self.waitForDescendantsExit(
                        rootPid: activePty.pid,
                        timeoutSec: PtyManager.stopGracePeriodSec
                    )
                    if !cleared {
                        let remaining = ProcessTree.listDescendantPids(rootPid: activePty.pid)
                        ProcessTree.signalPids(remaining, signal: SIGKILL)
                        _ = await self.waitForDescendantsExit(rootPid: activePty.pid, timeoutSec: 0.6)
                    }
                }

                let (emitted, finalSnapshot) = self.lock.withLock { () -> (ServerRuntimeInfo?, ServerRuntimeInfo) in
                    var emittedInfo: ServerRuntimeInfo?
                    if session.ptySession === activePty {
                        session.managedCommandActive = false
                        session.manualStopCommand = false
                        session.runtime.state = .shell
                        session.runtime.ports = []
                        session.runtime.cpuPercent = nil
                        session.runtime.memoryMb = nil
                        session.runtime.startedAt = nil
                        emittedInfo = session.runtime
                    }
                    session.activeStopTask = nil
                    return (emittedInfo, session.runtime)
                }

                if let emitted {
                    self.onStatus?(emitted)
                }
                return finalSnapshot
            }

            session.manualStopCommand = true
            session.isClosingShell = true
            session.runtime.state = .stopping
            session.activeStopTask = stopTask
            return .scheduled(stopTask, session.runtime)
        }

        switch prep {
        case .existing(let task):
            return await task.value
        case .idle(let snapshot):
            return snapshot
        case .scheduled(let task, let stoppingSnapshot):
            onStatus?(stoppingSnapshot)
            return await task.value
        }
    }

    func handlePtyProcessExit(_ session: PtyManagedSession, exitCode: Int32) {
        flushOutput(session)
        resolveShellReady(session)

        var crashEvent: ServerCrashEvent?
        var emittedSnapshot: ServerRuntimeInfo?

        lock.lock()
        guard session.ptySession != nil else {
            lock.unlock()
            return
        }

        let wasStopping = session.runtime.state == .stopping || session.isClosingShell || session.manualStopCommand
        let wasManagedRunning = session.managedCommandActive && session.runtime.state == .running
        let crashed = wasManagedRunning && !wasStopping && exitCode != 0

        session.ptySession = nil
        session.managedCommandActive = false
        session.manualStopCommand = false
        session.isClosingShell = false
        session.runtime = ServerRuntimeInfo(
            serverId: session.serverId,
            state: (wasStopping || exitCode == 0) ? .stopped : .error,
            pid: nil,
            ports: [],
            cpuPercent: nil,
            memoryMb: nil,
            exitCode: exitCode,
            startedAt: nil,
            restartCount: session.restartCount
        )
        emittedSnapshot = session.runtime

        if crashed, let config = session.lastConfig {
            crashEvent = prepareCrashLocked(session, config: config, exitCode: exitCode)
        }
        lock.unlock()

        if let emittedSnapshot {
            onStatus?(emittedSnapshot)
        }
        if let crashEvent {
            onCrash?(crashEvent)
        }
    }

    func waitForDescendantsExit(rootPid: pid_t, timeoutSec: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSec)
        while Date() < deadline {
            if ProcessTree.listDescendantPids(rootPid: rootPid).isEmpty {
                return true
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return ProcessTree.listDescendantPids(rootPid: rootPid).isEmpty
    }

    func waitForProcessExit(
        session: PtyManagedSession,
        activePty: PtySession,
        rootPid: pid_t,
        timeoutSec: TimeInterval
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSec)
        while Date() < deadline {
            let ptyCleared = lock.withLock { session.ptySession !== activePty }
            let pidDead = !ProcessTree.isPidAlive(rootPid)
            if ptyCleared && pidDead {
                return true
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return !ProcessTree.isPidAlive(rootPid)
    }
}
