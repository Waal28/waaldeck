import Darwin
import Foundation

public struct SystemPortEntry: Identifiable, Equatable, Sendable {
    public var id: String { "\(pid):\(port)" }
    public let port: Int
    public let pid: pid_t
    public let processName: String
    public let user: String
    public let address: String
    public let serverId: String?
    public let serverName: String?

    public init(
        port: Int,
        pid: pid_t,
        processName: String,
        user: String,
        address: String,
        serverId: String? = nil,
        serverName: String? = nil
    ) {
        self.port = port
        self.pid = pid
        self.processName = processName
        self.user = user
        self.address = address
        self.serverId = serverId
        self.serverName = serverName
    }
}

public final class PortMonitor: @unchecked Sendable {
    private let getRunningPids: () -> [String: pid_t]
    private let onPortsUpdated: ([String: [Int]]) -> Void
    private let intervalSec: TimeInterval

    private let queue = DispatchQueue(label: "com.waaldeck.portmonitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var scanning = false
    private let lock = NSLock()

    public init(
        intervalSec: TimeInterval = 2.5,
        getRunningPids: @escaping () -> [String: pid_t],
        onPortsUpdated: @escaping ([String: [Int]]) -> Void
    ) {
        self.intervalSec = intervalSec
        self.getRunningPids = getRunningPids
        self.onPortsUpdated = onPortsUpdated
    }

    public func start() {
        lock.withLock {
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + intervalSec, repeating: intervalSec)
            t.setEventHandler { [weak self] in
                self?.scanOnceSync()
            }
            timer = t
            t.resume()
        }
    }

    public func stop() {
        lock.withLock {
            timer?.cancel()
            timer = nil
        }
    }

    public func scanOnce() {
        queue.async { [weak self] in
            self?.scanOnceSync()
        }
    }

    @discardableResult
    public func scanOnceSync() -> [String: [Int]] {
        let shouldScan = lock.withLock { () -> Bool in
            guard !scanning else { return false }
            scanning = true
            return true
        }
        guard shouldScan else { return [:] }
        defer {
            lock.withLock { scanning = false }
        }

        let pids = getRunningPids()
        guard !pids.isEmpty else { return [:] }

        let detected = Self.detectPorts(for: pids)
        onPortsUpdated(detected)
        return detected
    }

    public static func detectPorts(for rootPidsByServerId: [String: pid_t]) -> [String: [Int]] {
        guard !rootPidsByServerId.isEmpty else { return [:] }

        var result: [String: [Int]] = [:]
        let snapshot = ProcessTree.captureSnapshot()
        var serverIdByPid: [pid_t: String] = [:]
        var allPids: [pid_t] = []

        for (serverId, rootPid) in rootPidsByServerId {
            result[serverId] = []
            for pid in ProcessTree.collectSubtreePids(rootPid: rootPid, childrenByParent: snapshot.childrenByParent) {
                serverIdByPid[pid] = serverId
                allPids.append(pid)
            }
        }

        guard !allPids.isEmpty else { return result }

        let pidArg = allPids.map(String.init).joined(separator: ",")
        let output = runLsof(arguments: ["-Pan", "-p", pidArg, "-iTCP", "-sTCP:LISTEN", "-Fpn"])
        guard !output.isEmpty else { return result }

        let portsByPid = parseLsofPorts(output)
        var aggregated: [String: Set<Int>] = [:]

        for (pid, ports) in portsByPid {
            guard let serverId = serverIdByPid[pid] else { continue }
            aggregated[serverId, default: []].formUnion(ports)
        }

        for (serverId, ports) in aggregated {
            result[serverId] = ports.sorted()
        }
        return result
    }

    public static func listAllListeningPorts(
        runningPidsByServerId: [String: pid_t],
        serverNamesById: [String: String]
    ) -> [SystemPortEntry] {
        let snapshot = ProcessTree.captureSnapshot()
        var ownerByPid: [pid_t: (serverId: String, serverName: String)] = [:]

        for (serverId, rootPid) in runningPidsByServerId {
            let name = serverNamesById[serverId] ?? serverId
            for pid in ProcessTree.collectSubtreePids(rootPid: rootPid, childrenByParent: snapshot.childrenByParent) {
                ownerByPid[pid] = (serverId, name)
            }
        }

        let output = runLsof(arguments: ["-Pan", "-iTCP", "-sTCP:LISTEN", "-FpcLn"])
        guard !output.isEmpty else { return [] }

        var entries: [SystemPortEntry] = []
        var seen = Set<String>()
        var currentPid: pid_t?
        var currentCmd = ""
        var currentUser = ""

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())

            switch tag {
            case "p":
                currentPid = pid_t(value).flatMap { $0 > 0 ? $0 : nil }
                currentCmd = ""
                currentUser = ""
            case "c":
                currentCmd = value.trimmingCharacters(in: .whitespaces)
            case "L":
                currentUser = value.trimmingCharacters(in: .whitespaces)
            case "n":
                guard let pid = currentPid else { continue }
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                guard let colonIdx = trimmed.lastIndex(of: ":"),
                      let port = Int(trimmed[trimmed.index(after: colonIdx)...]),
                      port > 0, port <= 65535
                else { continue }

                let address = String(trimmed[..<colonIdx])
                let dedupeKey = "\(pid):\(port)"
                guard seen.insert(dedupeKey).inserted else { continue }

                let owner = ownerByPid[pid]
                entries.append(
                    SystemPortEntry(
                        port: port,
                        pid: pid,
                        processName: currentCmd.isEmpty ? "unknown" : currentCmd,
                        user: currentUser.isEmpty ? "-" : currentUser,
                        address: address.isEmpty ? "*" : address,
                        serverId: owner?.serverId,
                        serverName: owner?.serverName
                    )
                )
            default:
                break
            }
        }

        return entries.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    public static func killProcessByPid(_ pid: pid_t) -> (ok: Bool, error: String?) {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        guard pid > 1, pid != selfPid else {
            return (false, "Invalid or protected PID: \(pid)")
        }

        if !ProcessTree.isPidAlive(pid) {
            return (true, nil)
        }

        if Darwin.kill(pid, SIGTERM) != 0 {
            return (false, String(cString: strerror(errno)))
        }

        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            if !ProcessTree.isPidAlive(pid) {
                return (true, nil)
            }
            usleep(60_000)
        }

        _ = Darwin.kill(pid, SIGKILL)
        usleep(120_000)
        if ProcessTree.isPidAlive(pid) {
            return (false, "Process \(pid) did not terminate")
        }
        return (true, nil)
    }

    private static func runLsof(arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ""
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func parseLsofPorts(_ output: String) -> [pid_t: Set<Int>] {
        var portsByPid: [pid_t: Set<Int>] = [:]
        var currentPid: pid_t?

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())

            if tag == "p" {
                currentPid = pid_t(value).flatMap { $0 > 0 ? $0 : nil }
            } else if tag == "n", let pid = currentPid {
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                guard let colonIdx = trimmed.lastIndex(of: ":"),
                      let port = Int(trimmed[trimmed.index(after: colonIdx)...]),
                      port > 0, port <= 65535
                else { continue }
                portsByPid[pid, default: []].insert(port)
            }
        }
        return portsByPid
    }
}
