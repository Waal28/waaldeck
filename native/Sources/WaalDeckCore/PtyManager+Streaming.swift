import Foundation

extension PtyManager {
    func processPtyBytes(_ session: PtyManagedSession, _ slice: ArraySlice<UInt8>) {
        let parsed = lock.withLock {
            session.streamParser.consume(slice)
        }

        if !parsed.output.isEmpty {
            queueOutput(session, parsed.output)
        }
        for marker in parsed.markers {
            handleOscMarker(session, kind: marker.kind, exitCode: marker.exitCode)
        }
    }

    func handleOscMarker(_ session: PtyManagedSession, kind: String, exitCode: Int32?) {
        if kind == "exec" {
            var emitted: ServerRuntimeInfo?
            lock.lock()
            if !session.isClosingShell && session.runtime.state != .running {
                session.runtime.state = .running
                session.runtime.startedAt = Date()
                session.runtime.exitCode = nil
                session.runtime.errorMessage = nil
                emitted = session.runtime
            }
            lock.unlock()
            if let emitted {
                onStatus?(emitted)
            }
            return
        }

        if kind == "idle" {
            var becameShellFromStarting: ServerRuntimeInfo?
            lock.lock()
            if session.isClosingShell {
                lock.unlock()
                return
            }
            let wasFirstReady = !session.shellReady
            let wasRunningOrStopping = session.runtime.state == .running || session.runtime.state == .stopping
            if wasFirstReady && session.runtime.state == .starting {
                session.runtime.state = .shell
                session.runtime.ports = []
                becameShellFromStarting = session.runtime
            }
            lock.unlock()

            if wasFirstReady {
                resolveShellReady(session)
                if let becameShellFromStarting {
                    onStatus?(becameShellFromStarting)
                }
                return
            }

            if wasRunningOrStopping {
                handleCommandFinishedInShell(session, exitCode: exitCode ?? 0)
            }
        }
    }

    func handleCommandFinishedInShell(_ session: PtyManagedSession, exitCode: Int32) {
        var emitted: ServerRuntimeInfo?
        var crashEvent: ServerCrashEvent?

        lock.lock()
        let wasManualStop = session.manualStopCommand
        let wasManaged = session.managedCommandActive
        let recentInterrupt: Bool
        if let lastInt = session.lastInterruptAt {
            recentInterrupt = Date().timeIntervalSince(lastInt) < PtyManager.userInterruptGraceSec
        } else {
            recentInterrupt = false
        }

        session.manualStopCommand = false
        session.managedCommandActive = false

        let isSignalExit = exitCode == 130 || exitCode == 143
        let crashed = wasManaged && !wasManualStop && !recentInterrupt && !isSignalExit && exitCode != 0

        session.runtime.state = .shell
        session.runtime.ports = []
        session.runtime.cpuPercent = nil
        session.runtime.memoryMb = nil
        session.runtime.exitCode = exitCode
        session.runtime.startedAt = nil

        if crashed, let config = session.lastConfig {
            crashEvent = prepareCrashLocked(session, config: config, exitCode: exitCode)
        }
        emitted = session.runtime
        lock.unlock()

        if let emitted {
            onStatus?(emitted)
        }
        if let crashEvent {
            onCrash?(crashEvent)
        }
    }

    func prepareCrashLocked(
        _ session: PtyManagedSession,
        config: ServerConfig,
        exitCode: Int32
    ) -> ServerCrashEvent {
        guard config.autoRestartOnCrash == true else {
            return ServerCrashEvent(
                serverId: config.id,
                serverName: config.name,
                exitCode: exitCode,
                autoRestart: false,
                crashLoopPaused: false
            )
        }

        let now = Date()
        session.recentCrashTimestamps = session.recentCrashTimestamps.filter {
            now.timeIntervalSince($0) < PtyManager.crashLoopWindowSec
        }

        if session.recentCrashTimestamps.count >= PtyManager.crashLoopMaxRestarts {
            queueOutputLocked(
                session,
                "\r\n\u{1B}[31m[WaalDeck] Auto-restart paused (\(PtyManager.crashLoopMaxRestarts) crashes within 60s).\u{1B}[0m\r\n"
            )
            flushOutputLocked(session)
            return ServerCrashEvent(
                serverId: config.id,
                serverName: config.name,
                exitCode: exitCode,
                autoRestart: false,
                crashLoopPaused: true
            )
        }

        session.recentCrashTimestamps.append(now)
        session.restartCount += 1
        session.runtime.restartCount = session.restartCount

        queueOutputLocked(
            session,
            "\r\n\u{1B}[33m[WaalDeck] Process exited with code \(exitCode). Auto-restarting in 1.5s (#\(session.restartCount))...\u{1B}[0m\r\n"
        )
        flushOutputLocked(session)

        let item = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session else { return }
            self.lock.lock()
            session.autoRestartTimer = nil
            let restartConfig = session.lastConfig
            let dims = session.lastDimensions
            self.lock.unlock()

            if let restartConfig {
                Task {
                    await self.startServer(config: restartConfig, dimensions: dims, isAutoRestart: true)
                }
            }
        }
        session.autoRestartTimer = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + PtyManager.autoRestartDelaySec,
            execute: item
        )

        return ServerCrashEvent(
            serverId: config.id,
            serverName: config.name,
            exitCode: exitCode,
            autoRestart: true,
            crashLoopPaused: false
        )
    }

    // MARK: - Shell Ready & Output Batching

    func resolveShellReady(_ session: PtyManagedSession) {
        lock.lock()
        session.shellReady = true
        let waiters = session.shellReadyWaiters
        session.shellReadyWaiters.removeAll()
        let queuedInput = session.pendingInputBeforeReady.joined()
        session.pendingInputBeforeReady.removeAll()
        let pty = session.ptySession
        lock.unlock()

        for waiter in waiters {
            waiter()
        }
        if !queuedInput.isEmpty {
            pty?.write(queuedInput)
        }
    }

    func waitForShellReady(_ session: PtyManagedSession) async {
        let alreadyReady = lock.withLock { session.shellReady }
        if alreadyReady { return }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeLock = NSLock()
            var resumed = false
            let resumeOnce: () -> Void = {
                let shouldResume = resumeLock.withLock { () -> Bool in
                    guard !resumed else { return false }
                    resumed = true
                    return true
                }
                if shouldResume {
                    continuation.resume()
                }
            }

            let isReadyNow = lock.withLock { () -> Bool in
                if session.shellReady { return true }
                session.shellReadyWaiters.append(resumeOnce)
                return false
            }

            if isReadyNow {
                resumeOnce()
                return
            }

            DispatchQueue.global(qos: .userInitiated).asyncAfter(
                deadline: .now() + PtyManager.shellReadyTimeoutSec
            ) { [weak self, weak session] in
                guard let self, let session else {
                    resumeOnce()
                    return
                }
                self.resolveShellReady(session)
            }
        }
    }

    func queueOutput(_ session: PtyManagedSession, _ chunk: String) {
        lock.lock()
        queueOutputLocked(session, chunk)
        lock.unlock()
    }

    func queueOutputLocked(_ session: PtyManagedSession, _ chunk: String) {
        guard !chunk.isEmpty else { return }
        session.pendingChunks.append(chunk)
        session.pendingBytes += chunk.utf8.count

        if session.pendingBytes >= PtyManager.outputFlushMaxBytes {
            flushOutputLocked(session)
            return
        }

        if session.flushTimer == nil {
            let item = DispatchWorkItem { [weak self, weak session] in
                guard let self, let session else { return }
                self.flushOutput(session)
            }
            session.flushTimer = item
            batchQueue.asyncAfter(
                deadline: .now() + .milliseconds(PtyManager.outputFlushIntervalMs),
                execute: item
            )
        }
    }

    func flushOutput(_ session: PtyManagedSession) {
        lock.lock()
        let payload = flushOutputLockedReturnChunk(session)
        lock.unlock()

        if let payload {
            onData?(session.serverId, payload)
        }
    }

    func flushOutputLocked(_ session: PtyManagedSession) {
        let payload = flushOutputLockedReturnChunk(session)
        if let payload {
            DispatchQueue.main.async { [weak self] in
                self?.onData?(session.serverId, payload)
            }
        }
    }

    private func flushOutputLockedReturnChunk(_ session: PtyManagedSession) -> String? {
        session.flushTimer?.cancel()
        session.flushTimer = nil
        guard !session.pendingChunks.isEmpty else { return nil }

        let chunk = session.pendingChunks.joined()
        session.pendingChunks.removeAll(keepingCapacity: true)
        session.pendingBytes = 0
        session.appendToRingBuffer(chunk, maxChars: PtyManager.ringBufferMaxChars)
        return chunk
    }
}
