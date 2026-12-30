import Darwin
import Foundation
@testable import WaalDeckCore

func assertCheck(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("ASSERTION FAILED: \(message)\n", stderr)
        exit(1)
    }
}

func findFreePort() -> UInt16 {
    let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    assertCheck(sock >= 0, "Failed to create probe socket")
    defer { Darwin.close(sock) }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

    let bindRes = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    assertCheck(bindRes == 0, "Failed to bind probe socket")

    var boundAddr = sockaddr_in()
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let nameRes = withUnsafeMutablePointer(to: &boundAddr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.getsockname(sock, $0, &len)
        }
    }
    assertCheck(nameRes == 0, "getsockname failed")
    return UInt16(bigEndian: boundAddr.sin_port)
}

func canConnect(port: UInt16) -> Bool {
    let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    guard sock >= 0 else { return false }
    defer { Darwin.close(sock) }

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

    let res = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    return res == 0
}

func waitFor(timeoutSec: TimeInterval = 6.0, label: String, onTimeout: (() -> String)? = nil, _ predicate: () -> Bool) {
    let deadline = Date().addingTimeInterval(timeoutSec)
    while Date() < deadline {
        if predicate() { return }
        usleep(60_000)
    }
    let extra = onTimeout?() ?? ""
    assertCheck(false, "Timed out waiting for: \(label) \(extra)")
}

@main
struct VerifyMain {
    static func main() async {
        runUnitTests()
        if CommandLine.arguments.contains("--unit") {
            return
        }
        await runIntegrationTests()
    }

    static func runUnitTests() {
        // U1. AnsiUtils & PathUtils
        assertCheck(
            AnsiUtils.stripAnsi("\u{1B}[32mOK\u{1B}[0m \u{1B}]7;file://host/\u{07}done") == "OK done",
            "stripAnsi failed on CSI/OSC"
        )
        assertCheck(
            PathUtils.abbreviateHomePath("/Users/alice/dev/app", homePath: "/Users/alice") == "~/dev/app",
            "Expected home path abbreviation"
        )
        assertCheck(
            PathUtils.abbreviateHomePath("/Users/alice", homePath: "/Users/alice") == "~",
            "Expected exact home directory abbreviation"
        )
        assertCheck(
            PathUtils.abbreviateHomePath("/tmp/work", homePath: "/Users/alice") == "/tmp/work",
            "Expected non-home path unchanged"
        )
        assertCheck(
            PathUtils.abbreviateHomePath("   ", homePath: "/Users/alice") == "~",
            "Expected blank path fallback to ~"
        )

        // U2. PtyStreamParser UTF-8 multi-byte & split OSC boundary handling
        let parser = PtyStreamParser()
        let rocket = Array("Hello 🚀".utf8)
        let splitAt = rocket.count - 2 // splits 4-byte emoji mid-sequence
        let part1 = parser.consume(rocket[0..<splitAt])
        assertCheck(part1.output == "Hello " && part1.markers.isEmpty, "Expected buffered multi-byte UTF-8 tail")
        let part2 = parser.consume(rocket[splitAt..<rocket.count])
        assertCheck(part2.output == "🚀" && part2.markers.isEmpty, "Expected completed multi-byte UTF-8 sequence")

        let oscBytes = Array("pre-\u{1B}]777;waaldeck;exec\u{07}mid\u{1B}]777;waaldeck;idle;42\u{07}-post".utf8)
        let oscCut = 12 // inside "\u{1B}]777;waaldeck;exec\u{07}"
        let o1 = parser.consume(oscBytes[0..<oscCut])
        let o2 = parser.consume(oscBytes[oscCut..<oscBytes.count])
        assertCheck(o1.output + o2.output == "pre-mid-post", "OSC markers must be stripped without corrupting text")
        assertCheck(
            (o1.markers + o2.markers).count == 2 &&
            (o1.markers + o2.markers)[0].kind == "exec" &&
            (o1.markers + o2.markers)[1].kind == "idle" &&
            (o1.markers + o2.markers)[1].exitCode == 42,
            "Expected parsed exec and idle;42 OSC markers across split chunks"
        )
        print("1. Unit checks (AnsiUtils & PtyStreamParser UTF-8/OSC boundary) OK")

        // U3. ConfigStore Electron JSON compatibility, save/load, merge, export/import
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("waaldeck-unit-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cfgUrl = tempDir.appendingPathComponent("waaldeck-config.json")
        let electronJson = """
        {
          "layout": "tabs",
          "servers": [
            {
              "id": "srv-fe",
              "name": "FE Adv Reporting",
              "cwd": "\(FileManager.default.currentDirectoryPath)",
              "command": "npm run dev",
              "startupDelayMs": 200,
              "color": "emerald",
              "autoRestartOnCrash": true,
              "notifyOnCrash": true
            }
          ],
          "snippets": [
            { "id": "s1", "label": "Status", "command": "git status", "sendEnter": true }
          ]
        }
        """
        try! Data(electronJson.utf8).write(to: cfgUrl)

        let store1 = ConfigStore(customFileURL: cfgUrl)
        let loaded = store1.load()
        assertCheck(loaded.layout == .tabs, "Expected .tabs layout from Electron JSON")
        assertCheck(loaded.servers.count == 1 && loaded.servers[0].name == "FE Adv Reporting", "Expected Electron server")
        assertCheck(loaded.snippets?.count == 1 && loaded.snippets?[0].command == "git status", "Expected Electron snippet")

        let merged = try! store1.mergeConfig(
            WorkspaceConfig(
                layout: .grid2x2,
                servers: [
                    loaded.servers[0], // duplicate skipped
                    ServerConfig(id: "srv-fe", name: "BE API", cwd: "/tmp", command: "uvicorn main:app")
                ],
                snippets: [QuickSnippet(id: "s2", label: "Pull", command: "git pull")]
            )
        )
        assertCheck(merged.addedCount == 1, "Expected 1 merged server")
        assertCheck(merged.config.servers.count == 2, "Expected 2 total servers after merge")
        assertCheck(merged.config.servers[1].id != "srv-fe", "Colliding ID must be reassigned")
        assertCheck(merged.config.layout == .tabs, "Merge must preserve current layout")

        let exportUrl = tempDir.appendingPathComponent("exported.json")
        try! store1.exportTo(url: exportUrl, config: merged.config)
        let reimported = try! ConfigStore(customFileURL: tempDir.appendingPathComponent("fresh.json"))
            .importFrom(url: exportUrl, replace: true)
        assertCheck(reimported.config.servers.count == 2, "Export/import roundtrip failed")

        let selfKill = PortMonitor.killProcessByPid(ProcessInfo.processInfo.processIdentifier)
        assertCheck(!selfKill.ok, "Expected protected self PID kill to be rejected")
        assertCheck(!PortMonitor.killProcessByPid(1).ok, "Expected protected PID 1 kill to be rejected")

        // U4. ServerColorGenerator uniqueness & legacy compatibility
        assertCheck(ServerColorGenerator.canonicalHex(for: "emerald") == "#34D399", "Legacy emerald hex mismatch")
        assertCheck(ServerColorGenerator.isColorUsed("emerald", in: ["#34d399"]), "Hex/name equivalence check failed")
        assertCheck(ServerColorGenerator.rgbComponents(for: "#38BDF8") != nil, "Hex RGB parsing failed")

        var palette: [String] = ["emerald", "sky"]
        for _ in 0..<24 {
            let nextHex = ServerColorGenerator.generateUniqueHexColor(excluding: palette)
            assertCheck(nextHex.hasPrefix("#") && nextHex.count == 7, "Generated color must be #RRGGBB")
            assertCheck(!ServerColorGenerator.isColorUsed(nextHex, in: palette), "Generated color collided: \(nextHex)")
            palette.append(nextHex)
        }
        assertCheck(
            Set(palette.compactMap { ServerColorGenerator.canonicalHex(for: $0) }).count == 26,
            "All 26 generated/preset colors must be distinct"
        )

        let dupColorMerge = try! store1.mergeConfig(
            WorkspaceConfig(
                layout: .grid2x2,
                servers: [
                    ServerConfig(id: "srv-dup", name: "Dup Color", cwd: "/tmp", command: "sleep 1", color: "emerald")
                ],
                snippets: []
            )
        )
        let mergedDupServer = dupColorMerge.config.servers.first { $0.name == "Dup Color" }
        assertCheck(
            mergedDupServer?.color != nil &&
            ServerColorGenerator.canonicalHex(for: mergedDupServer?.color) != ServerColorGenerator.canonicalHex(for: "emerald"),
            "mergeConfig must reassign colliding color"
        )

        // U5. PtyManager.clearAllBuffers
        let bufMgr = PtyManager()
        let sA = PtyManagedSession(serverId: "a")
        let sB = PtyManagedSession(serverId: "b")
        bufMgr.lock.withLock {
            sA.appendToRingBuffer("log-a", maxChars: 1000)
            sB.appendToRingBuffer("log-b", maxChars: 1000)
            bufMgr.sessions["a"] = sA
            bufMgr.sessions["b"] = sB
        }
        assertCheck(
            bufMgr.getBuffer(serverId: "a") == "log-a" && bufMgr.getBuffer(serverId: "b") == "log-b",
            "Expected seeded ring buffers"
        )
        bufMgr.clearAllBuffers()
        assertCheck(
            bufMgr.getBuffer(serverId: "a").isEmpty && bufMgr.getBuffer(serverId: "b").isEmpty,
            "Expected clearAllBuffers to clear all sessions"
        )

        // U6. ConfigStore.reorderServers (drag-and-drop server ordering)
        let orderSeed = ["s1", "s2", "s3", "s4"].map {
            ServerConfig(id: $0, name: $0, cwd: "/tmp", command: "")
        }
        let movedDown = ConfigStore.reorderServers(orderSeed, movingId: "s1", toId: "s3").map(\.id)
        assertCheck(movedDown == ["s2", "s3", "s1", "s4"], "Expected downward reorder to place s1 at s3 index, got \(movedDown)")
        let movedUp = ConfigStore.reorderServers(orderSeed, movingId: "s4", toId: "s2").map(\.id)
        assertCheck(movedUp == ["s1", "s4", "s2", "s3"], "Expected upward reorder to place s4 at s2 index, got \(movedUp)")
        let movedSame = ConfigStore.reorderServers(orderSeed, movingId: "s2", toId: "s2").map(\.id)
        assertCheck(movedSame == ["s1", "s2", "s3", "s4"], "Self-reorder should be a no-op")
        let movedMissing = ConfigStore.reorderServers(orderSeed, movingId: "missing", toId: "s1").map(\.id)
        assertCheck(movedMissing == ["s1", "s2", "s3", "s4"], "Missing ID reorder should be a no-op")

        let movedWithExtra = ConfigStore.reorderServers(orderSeed, movingId: "s1", toId: "s4") + [
            ServerConfig(id: "s5", name: "s5", cwd: "/tmp", command: "")
        ]
        let restored = ConfigStore.restoreServerOrder(movedWithExtra, orderIds: ["s1", "s2", "s3", "s4"]).map(\.id)
        assertCheck(restored == ["s1", "s2", "s3", "s4", "s5"], "restoreServerOrder must restore prior order and keep newly added servers")
        print("2. Unit checks (ConfigStore, PID guard, ServerColorGenerator, clearAllBuffers, & reorder/restore) OK")
        print("UNIT_TESTS_PASSED")
    }

    static func runIntegrationTests() async {
        // I1. ShellEnv resolution
        let env = ShellEnv.shared.resolve()
        let path = env["PATH"] ?? ""
        assertCheck(path.contains("/usr/bin") && path.contains("/bin"), "PATH missing standard entries")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("waaldeck-int-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // I2. Wave N2 single-server Opsi A lifecycle
        let mgr = PtyManager()
        var crashCount = 0
        let crashLock = NSLock()
        mgr.onCrash = { _ in
            crashLock.withLock { crashCount += 1 }
        }

        let singlePort = findFreePort()
        let singleCfg = ServerConfig(
            id: "srv-n2",
            name: "Single Opsi A",
            cwd: FileManager.default.currentDirectoryPath,
            command: "python3 -u -m http.server \(singlePort) --bind 127.0.0.1",
            autoRestartOnCrash: true
        )
        let started = await mgr.startServer(config: singleCfg, dimensions: PtyDimensions(cols: 96, rows: 26))
        assertCheck(started.state == .running, "Expected .running")
        waitFor(label: "single server listening") { canConnect(port: singlePort) }

        mgr.write(serverId: "srv-n2", data: "\u{03}")
        waitFor(label: "Ctrl+C drops to .shell") { mgr.getStatus(serverId: "srv-n2").state == .shell }
        waitFor(label: "single port freed") { !canConnect(port: singlePort) }
        assertCheck(crashLock.withLock { crashCount } == 0, "Ctrl+C must not trigger false crash")

        mgr.write(serverId: "srv-n2", data: "echo MANUAL_N3_OK\r")
        waitFor(label: "manual command output") { mgr.getBuffer(serverId: "srv-n2").contains("MANUAL_N3_OK") }
        _ = await mgr.closeShell(serverId: "srv-n2")
        print("3. Opsi A persistent shell & Ctrl+C recovery OK")

        // 4. Wave N3 4-server batch startAllServers (with startupDelayMs) & stopAllServers
        let ports = (0..<4).map { _ in findFreePort() }
        let batchServers = ports.enumerated().map { idx, p in
            ServerConfig(
                id: "batch-\(idx + 1)",
                name: "Service \(idx + 1)",
                cwd: FileManager.default.currentDirectoryPath,
                command: "python3 -u -m http.server \(p) --bind 127.0.0.1",
                startupDelayMs: idx == 0 ? 250 : 0
            )
        }

        let batchStarted = await mgr.startAllServers(batchServers)
        assertCheck(batchStarted.count == 4, "Expected 4 batch servers started")
        assertCheck(batchStarted.allSatisfy { $0.state == .running }, "All 4 batch servers should be running")

        let gapMs = ((batchStarted[1].startedAt?.timeIntervalSince1970 ?? 0) - (batchStarted[0].startedAt?.timeIntervalSince1970 ?? 0)) * 1000
        assertCheck(gapMs >= 200, "Expected >=200ms startupDelayMs gap, got \(gapMs)ms")

        waitFor(timeoutSec: 8.0, label: "all 4 batch ports listening") {
            ports.allSatisfy { canConnect(port: $0) }
        }
        print("4. startAllServers launched 4 servers on ports \(ports) with \(Int(gapMs))ms delay OK")

        let stoppedAll = await mgr.stopAllServers()
        let stateSummary = stoppedAll.map { "\($0.serverId):\($0.state.rawValue)" }.joined(separator: ", ")
        assertCheck(stoppedAll.count == 4 && stoppedAll.allSatisfy { $0.state == .stopped }, "All 4 servers should be stopped, got: [\(stateSummary)]")
        waitFor(label: "all 4 batch ports freed") {
            ports.allSatisfy { !canConnect(port: $0) }
        }
        print("5. stopAllServers terminated all 4 servers & freed all ports OK")

        // 5. Wave N4: PortMonitor & ResourceMonitor
        let monPort = findFreePort()
        let monSrv = ServerConfig(
            id: "srv-n4-mon",
            name: "Monitor Server",
            cwd: FileManager.default.currentDirectoryPath,
            command: "python3 -u -c \"import http.server, socketserver; buf = bytearray(24*1024*1024); httpd = socketserver.TCPServer(('127.0.0.1', \(monPort)), http.server.SimpleHTTPRequestHandler); print('MON_READY', flush=True); httpd.serve_forever()\""
        )
        _ = await mgr.startServer(config: monSrv)
        waitFor(label: "monitor server ready") {
            mgr.getBuffer(serverId: "srv-n4-mon").contains("MON_READY") && canConnect(port: monPort)
        }

        let detectedPorts = PortMonitor.detectPorts(for: mgr.getRunningPids())
        mgr.updatePorts(detectedPorts)
        let detectedRes = ResourceMonitor.measureResources(for: mgr.getRunningPids())
        mgr.updateResources(detectedRes)

        let monStatus = mgr.getStatus(serverId: "srv-n4-mon")
        assertCheck(monStatus.ports == [Int(monPort)], "Expected port \(monPort), got \(monStatus.ports)")
        assertCheck((monStatus.memoryMb ?? 0) >= 20, "Expected memoryMb >= 20, got \(monStatus.memoryMb ?? -1)")
        assertCheck((monStatus.cpuPercent ?? -1) >= 0, "Expected cpuPercent >= 0")
        print("6. PortMonitor (:\(monPort)) & ResourceMonitor (RAM=\(monStatus.memoryMb ?? 0)MB CPU=\(monStatus.cpuPercent ?? 0)%) OK")

        let monStopped = await mgr.stopServer(serverId: "srv-n4-mon")
        assertCheck(monStopped.ports.isEmpty && monStopped.memoryMb == nil, "Ports and RAM must clear on stopServer")
        _ = await mgr.closeShell(serverId: "srv-n4-mon")

        // 6. Wave N4: Crash auto-restart
        let markerFile = tempDir.appendingPathComponent("crashed-once")
        var crashEvents: [ServerCrashEvent] = []
        mgr.onCrash = { ev in
            crashLock.withLock { crashEvents.append(ev) }
        }
        let crashCfg = ServerConfig(
            id: "srv-n4-crash",
            name: "Crash Server",
            cwd: FileManager.default.currentDirectoryPath,
            command: "python3 -u -c \"import os, time, sys; p='\(markerFile.path)'; (open(p,'w').write('1'), sys.exit(1)) if not os.path.exists(p) else (print('RECOVERED', flush=True), time.sleep(30))\"",
            autoRestartOnCrash: true
        )
        _ = await mgr.startServer(config: crashCfg)
        waitFor(timeoutSec: 6.0, label: "crash event emitted") {
            crashLock.withLock { crashEvents.count >= 1 }
        }
        let firstCrash = crashLock.withLock { crashEvents[0] }
        assertCheck(firstCrash.autoRestart == true && firstCrash.exitCode == 1, "Expected autoRestart crash exitCode=1")

        waitFor(
            timeoutSec: 8.0,
            label: "auto-restart back to .running",
            onTimeout: {
                "status=\(mgr.getStatus(serverId: "srv-n4-crash")) buf=\(mgr.getBuffer(serverId: "srv-n4-crash"))"
            }
        ) {
            let s = mgr.getStatus(serverId: "srv-n4-crash")
            return s.state == .running && s.restartCount == 1 && mgr.getBuffer(serverId: "srv-n4-crash").contains("RECOVERED")
        }
        _ = await mgr.stopAllServers()
        print("7. Crash auto-restart recovered server (restartCount=1) OK")
        print("WAVE_N4_VERIFY_PASSED")

        // 7. Wave N5: PortInspector (PortMonitor.listAllListeningPorts + killProcessByPid)
        let extPort = Int(findFreePort())
        let srvPort = Int(findFreePort())

        let extProc = Process()
        extProc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        extProc.arguments = ["-m", "http.server", String(extPort), "--bind", "127.0.0.1"]
        extProc.standardOutput = Pipe()
        extProc.standardError = Pipe()
        do {
            try extProc.run()
        } catch {
            fatalError("Failed to start external http.server: \(error)")
        }
        defer {
            if extProc.isRunning {
                extProc.terminate()
            }
        }
        let extPid = extProc.processIdentifier

        let n5Config = ServerConfig(
            id: "srv-n5-port",
            name: "N5 Port Server",
            cwd: FileManager.default.currentDirectoryPath,
            command: "/usr/bin/python3 -m http.server \(srvPort) --bind 127.0.0.1"
        )
        _ = await mgr.startServer(config: n5Config)

        var entries: [SystemPortEntry] = []
        waitFor(
            timeoutSec: 6.0,
            label: "PortMonitor detects external and WaalDeck listening ports",
            onTimeout: { "entries=\(entries.map { "\($0.port):\($0.pid):\($0.serverId ?? "ext")" })" }
        ) {
            entries = PortMonitor.listAllListeningPorts(
                runningPidsByServerId: mgr.getRunningPids(),
                serverNamesById: [n5Config.id: n5Config.name]
            )
            let hasExt = entries.contains { $0.port == extPort && $0.pid == extPid && $0.serverId == nil }
            let hasSrv = entries.contains { $0.port == srvPort && $0.serverId == n5Config.id && $0.serverName == n5Config.name }
            return hasExt && hasSrv
        }
        print("8. PortMonitor.listAllListeningPorts separated WaalDeck server (:\(srvPort)) vs external process (:\(extPort)) OK")

        let selfKill = PortMonitor.killProcessByPid(ProcessInfo.processInfo.processIdentifier)
        assertCheck(!selfKill.ok, "Expected protected self PID kill to be rejected")

        let extKill = PortMonitor.killProcessByPid(extPid)
        assertCheck(extKill.ok, "Expected external process kill to succeed: \(extKill.error ?? "unknown")")

        waitFor(
            timeoutSec: 5.0,
            label: "external port freed after killProcessByPid",
            onTimeout: { "remaining=\(PortMonitor.listAllListeningPorts(runningPidsByServerId: [:], serverNamesById: [:]).filter { $0.port == extPort })" }
        ) {
            let after = PortMonitor.listAllListeningPorts(runningPidsByServerId: [:], serverNamesById: [:])
            return !after.contains { $0.port == extPort }
        }
        _ = await mgr.stopAllServers()
        _ = await mgr.closeShell(serverId: n5Config.id)
        print("9. PortMonitor.killProcessByPid protected self PID and killed external listener OK")
        print("WAVE_N5_VERIFY_PASSED")
    }
}
