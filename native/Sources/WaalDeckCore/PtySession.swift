import Darwin
import Foundation
import SwiftTerm

public final class PtySession {
    public let pid: pid_t
    private let masterFd: Int32
    private let ioQueue = DispatchQueue(label: "com.waaldeck.pty.io", qos: .userInteractive)
    private var readSource: DispatchSourceRead?
    private var closed = false
    private let stateLock = NSLock()

    public var onOutput: ((ArraySlice<UInt8>) -> Void)?
    public var onExit: ((Int32) -> Void)?

    private init(pid: pid_t, masterFd: Int32) {
        self.pid = pid
        self.masterFd = masterFd
    }

    deinit {
        closeMasterAndCancelSource()
    }

    public static func spawn(
        shell: String,
        arguments: [String],
        cwd: String,
        env: [String: String],
        cols: Int,
        rows: Int,
        onOutput: @escaping (ArraySlice<UInt8>) -> Void,
        onExit: @escaping (Int32) -> Void
    ) throws -> PtySession {
        var winSize = winsize(
            ws_row: UInt16(max(2, rows)),
            ws_col: UInt16(max(2, cols)),
            ws_xpixel: 0,
            ws_ypixel: 0
        )

        var execArgs = arguments
        execArgs.insert(shell, at: 0)
        let envList = env.map { "\($0.key)=\($0.value)" }

        guard let (childPid, masterFd) = PseudoTerminalHelpers.fork(
            andExec: shell,
            args: execArgs,
            env: envList,
            currentDirectory: cwd,
            desiredWindowSize: &winSize
        ) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EAGAIN)
        }

        let flags = Darwin.fcntl(masterFd, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(masterFd, F_SETFL, flags | O_NONBLOCK)
        }

        let session = PtySession(pid: childPid, masterFd: masterFd)
        session.onOutput = onOutput
        session.onExit = onExit
        session.startReading()
        return session
    }

    private func startReading() {
        let source = DispatchSource.makeReadSource(fileDescriptor: masterFd, queue: ioQueue)
        source.setEventHandler { [weak self] in
            self?.drainMasterFd()
        }
        source.setCancelHandler { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let shouldClose = !self.closed
            self.closed = true
            self.stateLock.unlock()
            if shouldClose {
                Darwin.close(self.masterFd)
            }
        }
        readSource = source
        source.resume()
    }

    private func drainMasterFd() {
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let bytesRead = Darwin.read(masterFd, &buffer, buffer.count)
            if bytesRead > 0 {
                onOutput?(buffer[0..<bytesRead])
                continue
            }
            if bytesRead == 0 {
                finishSession()
                return
            }
            if errno == EAGAIN || errno == EWOULDBLOCK {
                return
            }
            finishSession()
            return
        }
    }

    private func finishSession() {
        readSource?.cancel()
        readSource = nil

        var status: Int32 = 0
        var exitCode: Int32 = 0
        if Darwin.waitpid(pid, &status, 0) > 0 {
            let low7 = status & 0x7f
            if low7 == 0 {
                exitCode = (status >> 8) & 0xff
            } else {
                exitCode = 128 + low7
            }
        }

        let exitHandler = onExit
        onExit = nil
        exitHandler?(exitCode)
    }

    public func write(_ bytes: ArraySlice<UInt8>) {
        let payload = Array(bytes)
        guard !payload.isEmpty else { return }

        ioQueue.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let isClosed = self.closed
            self.stateLock.unlock()
            guard !isClosed else { return }

            payload.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var offset = 0
                let total = rawBuf.count
                while offset < total {
                    let written = Darwin.write(self.masterFd, base.advanced(by: offset), total - offset)
                    if written > 0 {
                        offset += written
                    } else if errno == EAGAIN || errno == EINTR {
                        usleep(1000)
                    } else {
                        break
                    }
                }
            }
        }
    }

    public func write(_ string: String) {
        let bytes = Array(string.utf8)
        write(bytes[0..<bytes.count])
    }

    public func resize(cols: Int, rows: Int) {
        var winSize = winsize(
            ws_row: UInt16(max(2, rows)),
            ws_col: UInt16(max(2, cols)),
            ws_xpixel: 0,
            ws_ypixel: 0
        )
        _ = PseudoTerminalHelpers.setWinSize(masterPtyDescriptor: masterFd, windowSize: &winSize)
    }

    public func terminate() {
        if pid > 0 {
            _ = Darwin.kill(-pid, SIGTERM)
            _ = Darwin.kill(pid, SIGTERM)
        }
        ioQueue.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            if self.pid > 0 && Darwin.kill(self.pid, 0) == 0 {
                _ = Darwin.kill(-self.pid, SIGKILL)
                _ = Darwin.kill(self.pid, SIGKILL)
            }
            self.closeMasterAndCancelSource()
        }
    }

    public func closeSession() {
        closeMasterAndCancelSource()
    }

    private func closeMasterAndCancelSource() {
        if let source = readSource {
            source.cancel()
            readSource = nil
        } else {
            stateLock.lock()
            let shouldClose = !closed
            closed = true
            stateLock.unlock()
            if shouldClose {
                Darwin.close(masterFd)
            }
        }
    }
}
