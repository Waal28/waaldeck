import Foundation

/// Per-server mutable runtime, stream parser, output batching, and crash-loop tracking state.
final class PtyManagedSession: @unchecked Sendable {
    let serverId: String
    var ptySession: PtySession?
    var lastConfig: ServerConfig?
    var lastDimensions: PtyDimensions?
    var runtime: ServerRuntimeInfo
    var ringBuffer = ""
    let streamParser = PtyStreamParser()

    var pendingChunks: [String] = []
    var pendingBytes = 0
    var flushTimer: DispatchWorkItem?
    var autoRestartTimer: DispatchWorkItem?
    var recentCrashTimestamps: [Date] = []
    var restartCount = 0

    var shellReady = false
    var shellReadyWaiters: [() -> Void] = []
    var pendingInputBeforeReady: [String] = []
    var manualStopCommand = false
    var isClosingShell = false
    var lastInterruptAt: Date?
    var managedCommandActive = false
    var activeStopTask: Task<ServerRuntimeInfo, Never>?

    init(serverId: String) {
        self.serverId = serverId
        self.runtime = ServerRuntimeInfo(serverId: serverId, state: .stopped)
    }

    func resetForSpawn(useZshIntegration: Bool) {
        shellReady = !useZshIntegration
        shellReadyWaiters.removeAll()
        streamParser.reset()
        manualStopCommand = false
        isClosingShell = false
        managedCommandActive = false
    }

    func appendToRingBuffer(_ chunk: String, maxChars: Int) {
        let combined = ringBuffer + chunk
        if combined.count > maxChars {
            let startIdx = combined.index(combined.endIndex, offsetBy: -maxChars)
            ringBuffer = String(combined[startIdx...])
        } else {
            ringBuffer = combined
        }
    }
}
