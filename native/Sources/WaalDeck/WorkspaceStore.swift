import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import WaalDeckCore

enum ServerAlertType {
    case error
    case port
}

@MainActor
final class WorkspaceStore: ObservableObject {
    @Published var config: WorkspaceConfig
    @Published var statuses: [String: ServerRuntimeInfo] = [:]
    @Published var alerts: [String: ServerAlertType] = [:]
    @Published var sidebarOpen: Bool = true
    @Published var focusedServerId: String?
    @Published var batchBusy: Bool = false
    @Published var isAddingServer: Bool = false
    @Published var isEditingGlobalSnippets: Bool = false
    @Published var editingSnippetsServer: ServerConfig?
    @Published var isInspectingPorts: Bool = false
    @Published var editingServer: ServerConfig?
    @Published var configNotice: String?

    let configStore = ConfigStore()
    let ptyManager = PtyManager()
    let viewRegistry = TerminalViewRegistry()
    private var portMonitor: PortMonitor?
    private var resourceMonitor: ResourceMonitor?
    private var trayController: TrayController?

    private static let errorLogRegex = try? NSRegularExpression(
        pattern: #"\b(EADDRINUSE|FATAL|Unhandled(?:PromiseRejection)?|SyntaxError|ERR!)\b"#,
        options: [.caseInsensitive]
    )

    init() {
        self.config = configStore.load()
        self.statuses = ptyManager.getAllStatuses()
        viewRegistry.attach(store: self)

        let ptyMgr = self.ptyManager
        let pm = PortMonitor(
            intervalSec: 2.5,
            getRunningPids: { ptyMgr.getRunningPids() },
            onPortsUpdated: { portsByServer in
                ptyMgr.updatePorts(portsByServer)
            }
        )
        let rm = ResourceMonitor(
            intervalSec: 3.0,
            getRunningPids: { ptyMgr.getRunningPids() },
            onResourcesUpdated: { usageByServer in
                ptyMgr.updateResources(usageByServer)
            }
        )
        self.portMonitor = pm
        self.resourceMonitor = rm

        ptyManager.onData = { [weak self] serverId, chunk in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.viewRegistry.feed(serverId: serverId, chunk: chunk)
                self.checkLogAlert(serverId: serverId, chunk: chunk)
            }
        }

        ptyManager.onStatus = { [weak self] info in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let prev = self.statuses[info.serverId]
                self.statuses[info.serverId] = info
                if info.state == .starting || info.state == .shell || info.state == .running {
                    self.viewRegistry.prepareForLiveSession(serverId: info.serverId)
                }
                self.checkStatusAlert(prev: prev, next: info)
                self.trayController?.refreshTitle()
            }
        }

        ptyManager.onStarted = { [weak pm, weak rm] _ in
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.9) {
                pm?.scanOnce()
                rm?.scanOnce()
            }
        }

        ptyManager.onCrash = { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let srv = self.server(for: event.serverId)
                if srv?.notifyOnCrash != false {
                    NotificationManager.notifyCrash(event: event)
                }
            }
        }

        NotificationManager.requestAuthorizationIfBundled()
        pm.start()
        rm.start()
    }

    func setupTrayIfNeeded(onShowWindow: @escaping () -> Void) {
        guard trayController == nil else { return }
        let tray = TrayController(store: self, onShowWindow: onShowWindow)
        tray.setup()
        trayController = tray
    }

    func stopBackgroundServices() {
        portMonitor?.stop()
        resourceMonitor?.stop()
        trayController?.destroy()
        ptyManager.stopAllSync()
    }

    var visibleServerIds: Set<String> {
        guard !config.servers.isEmpty else { return [] }
        if config.layout == .tabs || focusedServerId != nil {
            if let focusedId = focusedServerId,
               config.servers.contains(where: { $0.id == focusedId }) {
                return [focusedId]
            }
            return [config.servers[0].id]
        }
        return Set(config.servers.map(\.id))
    }

    func clearAlertsForVisibleServers() {
        for id in visibleServerIds {
            alerts.removeValue(forKey: id)
        }
    }

    private func checkLogAlert(serverId: String, chunk: String) {
        guard !visibleServerIds.contains(serverId), alerts[serverId] != .error else { return }
        let clean = AnsiUtils.stripAnsi(chunk)
        guard let regex = Self.errorLogRegex else { return }
        let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
        if regex.firstMatch(in: clean, options: [], range: range) != nil {
            alerts[serverId] = .error
        }
    }

    private func checkStatusAlert(prev: ServerRuntimeInfo?, next: ServerRuntimeInfo) {
        guard !visibleServerIds.contains(next.serverId) else { return }
        let isCrash = next.state == .error
            || (next.exitCode != nil && next.exitCode != 0 && next.exitCode != 130 && next.exitCode != 143)
        if isCrash {
            alerts[next.serverId] = .error
            return
        }
        let prevPortCount = prev?.ports.count ?? 0
        if next.ports.count > prevPortCount && alerts[next.serverId] == nil {
            alerts[next.serverId] = .port
        }
    }

    var runningCount: Int {
        config.servers.filter {
            let state = status(for: $0.id).state
            return state == .running || state == .starting
        }.count
    }

    var shellCount: Int {
        config.servers.filter { status(for: $0.id).state == .shell }.count
    }

    var hasAnyActivePty: Bool {
        runningCount > 0 || shellCount > 0
    }

    func status(for serverId: String) -> ServerRuntimeInfo {
        statuses[serverId] ?? ServerRuntimeInfo(serverId: serverId, state: .stopped)
    }

    func server(for serverId: String) -> ServerConfig? {
        config.servers.first(where: { $0.id == serverId })
    }

    // MARK: - Config Persistence & CRUD

    private func persist(_ nextConfig: WorkspaceConfig) {
        config = nextConfig
        if let saved = try? configStore.save(nextConfig) {
            config = saved
        }
        trayController?.refreshTitle()
        clearAlertsForVisibleServers()
    }

    func setLayout(_ layout: WorkspaceLayout) {
        if layout != .tabs {
            focusedServerId = nil
        }
        var next = config
        next.layout = layout
        persist(next)
    }

    func toggleFocus(_ serverId: String?) {
        if let serverId, focusedServerId == serverId, config.layout != .tabs {
            focusedServerId = nil
        } else {
            focusedServerId = serverId
        }
        clearAlertsForVisibleServers()
    }

    func saveServer(_ saved: ServerConfig) {
        var next = config
        var normalized = saved
        let otherColors = next.servers
            .filter { $0.id != normalized.id }
            .compactMap(\.color)

        if normalized.color?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
            || ServerColorGenerator.isColorUsed(normalized.color, in: otherColors) {
            normalized.color = ServerColorGenerator.generateUniqueHexColor(excluding: otherColors)
        }

        if let idx = next.servers.firstIndex(where: { $0.id == normalized.id }) {
            next.servers[idx] = normalized
        } else {
            next.servers.append(normalized)
        }
        persist(next)
        isAddingServer = false
        editingServer = nil
    }

    func saveGlobalSnippets(_ snippets: [QuickSnippet]) {
        var next = config
        next.snippets = snippets
        persist(next)
        isEditingGlobalSnippets = false
    }

    func saveSnippets(global: [QuickSnippet], server: [QuickSnippet], serverId: String) {
        var next = config
        next.snippets = global
        if let idx = next.servers.firstIndex(where: { $0.id == serverId }) {
            next.servers[idx].snippets = server
        }
        persist(next)
        editingSnippetsServer = nil
    }

    func deleteServer(_ serverId: String) {
        let state = status(for: serverId).state
        if state == .running || state == .starting || state == .shell {
            Task {
                let closed = await ptyManager.closeShell(serverId: serverId)
                statuses[serverId] = closed
            }
        }
        if focusedServerId == serverId {
            focusedServerId = nil
        }
        viewRegistry.remove(serverId: serverId)

        var next = config
        next.servers.removeAll { $0.id == serverId }
        persist(next)
    }

    func moveServer(_ serverId: String, directionUp: Bool) {
        guard let idx = config.servers.firstIndex(where: { $0.id == serverId }) else { return }
        let target = directionUp ? idx - 1 : idx + 1
        guard target >= 0 && target < config.servers.count else { return }

        moveServer(movingId: serverId, toTargetId: config.servers[target].id)
    }

    func moveServer(movingId: String, toTargetId: String) {
        let reordered = ConfigStore.reorderServers(
            config.servers,
            movingId: movingId,
            toId: toTargetId
        )
        guard reordered.map(\.id) != config.servers.map(\.id) else { return }
        // Tabs falls back to the first server when nothing is focused; pin it so reordering doesn't switch tabs.
        if config.layout == .tabs && focusedServerId == nil {
            focusedServerId = config.servers.first?.id
        }
        var next = config
        next.servers = reordered
        persist(next)
    }

    // MARK: - Server PTY Lifecycle & Snippets

    func startServer(_ serverId: String) {
        guard let srv = server(for: serverId) else { return }
        let dims = viewRegistry.dimensions(for: serverId)
        Task {
            let next = await ptyManager.startServer(config: srv, dimensions: dims)
            statuses[serverId] = next
        }
        viewRegistry.focus(serverId: serverId)
    }

    func openShell(serverId: String, initialInput: String? = nil) {
        guard let srv = server(for: serverId) else { return }
        let dims = viewRegistry.dimensions(for: serverId)
        Task {
            let next = await ptyManager.openShell(config: srv, dimensions: dims, initialInput: initialInput)
            statuses[serverId] = next
        }
        viewRegistry.focus(serverId: serverId)
    }

    func stopServer(_ serverId: String) {
        Task {
            let next = await ptyManager.stopServer(serverId: serverId)
            statuses[serverId] = next
        }
    }

    func closeShell(_ serverId: String) {
        Task {
            let next = await ptyManager.closeShell(serverId: serverId)
            statuses[serverId] = next
        }
    }

    func restartServer(_ serverId: String) {
        guard let srv = server(for: serverId) else { return }
        let dims = viewRegistry.dimensions(for: serverId)
        Task {
            let next = await ptyManager.restartServer(config: srv, dimensions: dims)
            statuses[serverId] = next
        }
        viewRegistry.focus(serverId: serverId)
    }

    func sendInterrupt(_ serverId: String) {
        ptyManager.write(serverId: serverId, data: "\u{03}")
        viewRegistry.focus(serverId: serverId)
    }

    func clearTerminal(_ serverId: String) {
        ptyManager.clearBuffer(serverId: serverId)
        clearTerminalView(serverId: serverId)
        if alerts[serverId] == .error {
            alerts.removeValue(forKey: serverId)
        }
        viewRegistry.focus(serverId: serverId)
    }

    func clearAllTerminals() {
        ptyManager.clearAllBuffers()
        for srv in config.servers {
            clearTerminalView(serverId: srv.id)
            if alerts[srv.id] == .error {
                alerts.removeValue(forKey: srv.id)
            }
        }
    }

    private func clearTerminalView(serverId: String) {
        let isStopped = status(for: serverId).state == .stopped
        let cwd = isStopped ? server(for: serverId)?.cwd : nil
        viewRegistry.clear(serverId: serverId, standbyCwdIfStopped: cwd)
    }

    func runSnippet(serverId: String, snippet: QuickSnippet) {
        let sendEnter = snippet.sendEnter ?? true
        let payload = sendEnter ? "\(snippet.command)\r" : snippet.command
        let state = status(for: serverId).state

        if state == .stopped || state == .error {
            openShell(serverId: serverId, initialInput: payload)
            return
        }

        let toWrite = (state == .shell && sendEnter) ? "\u{15}\(payload)" : payload
        ptyManager.write(serverId: serverId, data: toWrite)
        viewRegistry.focus(serverId: serverId)
    }

    func startAll() {
        let servers = config.servers
        guard !servers.isEmpty else { return }
        batchBusy = true
        Task {
            defer { batchBusy = false }
            let results = await ptyManager.startAllServers(servers)
            for info in results {
                statuses[info.serverId] = info
            }
        }
    }

    func stopAll() {
        batchBusy = true
        Task {
            defer { batchBusy = false }
            let results = await ptyManager.stopAllServers()
            for info in results {
                statuses[info.serverId] = info
            }
        }
    }

    func restartAll() {
        let servers = config.servers
        guard !servers.isEmpty else { return }
        batchBusy = true
        Task {
            defer { batchBusy = false }
            let results = await ptyManager.restartAllServers(servers)
            for info in results {
                statuses[info.serverId] = info
            }
        }
    }

    // MARK: - Browser, Clipboard, Save Log & Native Dialogs

    func openPort(_ port: Int) {
        guard let url = URL(string: "http://localhost:\(port)") else { return }
        NSWorkspace.shared.open(url)
    }

    func copyOutput(serverId: String) -> Bool {
        let text: String
        if let selection = viewRegistry.getSelection(for: serverId), !selection.isEmpty {
            text = selection
        } else {
            text = AnsiUtils.stripAnsi(ptyManager.getBuffer(serverId: serverId))
        }
        guard !text.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return true
    }

    func saveLog(serverId: String, serverName: String) -> Bool {
        let slug = serverName
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let defaultName = "\(slug.isEmpty ? "server" : slug)-\(formatter.string(from: Date())).log"

        let panel = NSSavePanel()
        panel.title = "Simpan Log \(serverName)"
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [.log, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        let clean = AnsiUtils.stripAnsi(ptyManager.getBuffer(serverId: serverId))
        do {
            try clean.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    func pickDirectory(initialPath: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Pilih Folder"
        if !initialPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: initialPath)
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    func exportConfig() {
        let panel = NSSavePanel()
        panel.title = "Export Konfigurasi WaalDeck"
        panel.nameFieldStringValue = "waaldeck-config.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try configStore.exportTo(url: url, config: config)
            showNotice("Config diekspor.")
        } catch {
            showNotice("Gagal ekspor config.")
        }
    }

    func importConfig(replace: Bool) {
        let panel = NSOpenPanel()
        panel.title = "Import Konfigurasi WaalDeck"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            if replace {
                let results = await ptyManager.stopAllServers()
                for info in results {
                    statuses[info.serverId] = info
                }
            }
            do {
                let imported = try configStore.importFrom(url: url, replace: replace)
                config = imported.config
                focusedServerId = nil
                showNotice(replace ? "Config diganti." : "+\(imported.addedCount) server digabung.")
            } catch {
                showNotice("File JSON tidak valid.")
            }
        }
    }

    private func showNotice(_ message: String) {
        configNotice = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            if self?.configNotice == message {
                self?.configNotice = nil
            }
        }
    }
}
