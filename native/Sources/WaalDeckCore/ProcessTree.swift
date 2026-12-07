import Darwin
import Foundation

public struct ProcessStat: Sendable {
    public let pid: pid_t
    public let ppid: pid_t
    public let cpuPercent: Double
    public let rssKb: Int
}

public struct ProcessSnapshot: Sendable {
    public let childrenByParent: [pid_t: [pid_t]]
    public let statsByPid: [pid_t: ProcessStat]
}

public enum ProcessTree {
    public static func captureSnapshot() -> ProcessSnapshot {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-eo", "pid=,ppid=,%cpu=,rss="]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ProcessSnapshot(childrenByParent: [:], statsByPid: [:])
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let text = String(data: data, encoding: .utf8) else {
            return ProcessSnapshot(childrenByParent: [:], statsByPid: [:])
        }

        var childrenByParent: [pid_t: [pid_t]] = [:]
        var statsByPid: [pid_t: ProcessStat] = [:]

        for rawLine in text.split(separator: "\n") {
            let parts = rawLine.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 4,
                  let pid = pid_t(parts[0]),
                  let ppid = pid_t(parts[1]),
                  pid > 0
            else { continue }

            let cpu = Double(parts[2]) ?? 0
            let rssKb = Int(parts[3]) ?? 0

            statsByPid[pid] = ProcessStat(pid: pid, ppid: ppid, cpuPercent: cpu, rssKb: max(0, rssKb))
            childrenByParent[ppid, default: []].append(pid)
        }

        return ProcessSnapshot(childrenByParent: childrenByParent, statsByPid: statsByPid)
    }

    public static func collectSubtreePids(
        rootPid: pid_t,
        childrenByParent: [pid_t: [pid_t]],
        includeRoot: Bool = true
    ) -> [pid_t] {
        guard rootPid > 0 else { return [] }
        var result: [pid_t] = []
        var visited: Set<pid_t> = [rootPid]
        var queue: [pid_t] = [rootPid]
        var head = 0

        while head < queue.count {
            let current = queue[head]
            head += 1

            if includeRoot || current != rootPid {
                result.append(current)
            }

            if let children = childrenByParent[current] {
                for child in children where !visited.contains(child) {
                    visited.insert(child)
                    queue.append(child)
                }
            }
        }

        return result
    }

    public static func listDescendantPids(rootPid: pid_t) -> [pid_t] {
        let snapshot = captureSnapshot()
        // Reverse order (children before parents) for cleaner bottom-up signaling
        return collectSubtreePids(
            rootPid: rootPid,
            childrenByParent: snapshot.childrenByParent,
            includeRoot: false
        ).reversed()
    }

    public static func isPidAlive(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if Darwin.kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    public static func signalPids(_ pids: [pid_t], signal: Int32) {
        for pid in pids where pid > 1 {
            _ = Darwin.kill(pid, signal)
        }
    }
}
