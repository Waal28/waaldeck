import Foundation

public final class ResourceMonitor: @unchecked Sendable {
    private let getRunningPids: () -> [String: pid_t]
    private let onResourcesUpdated: ([String: (cpuPercent: Double, memoryMb: Int)]) -> Void
    private let intervalSec: TimeInterval

    private let queue = DispatchQueue(label: "com.waaldeck.resourcemonitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var scanning = false
    private let lock = NSLock()

    public init(
        intervalSec: TimeInterval = 3.0,
        getRunningPids: @escaping () -> [String: pid_t],
        onResourcesUpdated: @escaping ([String: (cpuPercent: Double, memoryMb: Int)]) -> Void
    ) {
        self.intervalSec = intervalSec
        self.getRunningPids = getRunningPids
        self.onResourcesUpdated = onResourcesUpdated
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
    public func scanOnceSync() -> [String: (cpuPercent: Double, memoryMb: Int)] {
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

        let measured = Self.measureResources(for: pids)
        onResourcesUpdated(measured)
        return measured
    }

    public static func measureResources(
        for rootPidsByServerId: [String: pid_t]
    ) -> [String: (cpuPercent: Double, memoryMb: Int)] {
        guard !rootPidsByServerId.isEmpty else { return [:] }

        let snapshot = ProcessTree.captureSnapshot()
        var result: [String: (cpuPercent: Double, memoryMb: Int)] = [:]

        for (serverId, rootPid) in rootPidsByServerId {
            let subtree = ProcessTree.collectSubtreePids(
                rootPid: rootPid,
                childrenByParent: snapshot.childrenByParent
            )
            var totalCpu = 0.0
            var totalRssKb = 0

            for pid in subtree {
                guard let stat = snapshot.statsByPid[pid] else { continue }
                totalCpu += stat.cpuPercent
                totalRssKb += stat.rssKb
            }

            result[serverId] = (
                cpuPercent: (totalCpu * 10.0).rounded() / 10.0,
                memoryMb: Int((Double(totalRssKb) / 1024.0).rounded())
            )
        }

        return result
    }
}
