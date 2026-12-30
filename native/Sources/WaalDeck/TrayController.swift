import AppKit
import WaalDeckCore

@MainActor
final class TrayController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private weak var store: WorkspaceStore?
    private let onShowWindow: () -> Void
    private let menu = NSMenu()

    init(store: WorkspaceStore, onShowWindow: @escaping () -> Void) {
        self.store = store
        self.onShowWindow = onShowWindow
        super.init()
    }

    func setup() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "terminal.fill", accessibilityDescription: "WaalDeck")
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
            button.toolTip = "WaalDeck — Terminal Manager"
        }
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        refreshTitle()
    }

    func refreshTitle() {
        guard let store, let button = statusItem?.button else { return }
        let running = store.runningCount
        let total = store.config.servers.count
        button.title = running > 0 ? " \(running)/\(total)" : ""
    }

    func destroy() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let store else { return }

        let servers = store.config.servers
        let runningCount = store.runningCount
        let hasActivePty = store.hasAnyActivePty

        let header = NSMenuItem(
            title: "WaalDeck · \(runningCount)/\(servers.count) running",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let showItem = NSMenuItem(
            title: "Buka Jendela WaalDeck",
            action: #selector(handleShowWindow),
            keyEquivalent: ""
        )
        showItem.target = self
        menu.addItem(showItem)

        if !servers.isEmpty {
            menu.addItem(.separator())
            for srv in servers.prefix(12) {
                let runtime = store.status(for: srv.id)
                let state = runtime.state
                let isRunning = state == .running || state == .starting
                let isShell = state == .shell

                let marker = isRunning ? "●" : (isShell ? "◐" : "○")
                let statusText = isRunning ? "RUNNING" : (isShell ? "SHELL" : state.rawValue.uppercased())
                let portsText = runtime.ports.isEmpty
                    ? ""
                    : " · " + runtime.ports.map { ":\(String($0))" }.joined(separator: ", ")

                let item = NSMenuItem(
                    title: "\(marker)  \(srv.name) (\(statusText)\(portsText))",
                    action: #selector(handleToggleServer(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = srv.id
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let startAllItem = NSMenuItem(title: "Start All", action: #selector(handleStartAll), keyEquivalent: "")
        startAllItem.target = self
        startAllItem.isEnabled = !servers.isEmpty && !store.batchBusy
        menu.addItem(startAllItem)

        let stopAllItem = NSMenuItem(title: "Stop All", action: #selector(handleStopAll), keyEquivalent: "")
        stopAllItem.target = self
        stopAllItem.isEnabled = hasActivePty && !store.batchBusy
        menu.addItem(stopAllItem)

        let restartAllItem = NSMenuItem(title: "Restart All", action: #selector(handleRestartAll), keyEquivalent: "")
        restartAllItem.target = self
        restartAllItem.isEnabled = !servers.isEmpty && !store.batchBusy
        menu.addItem(restartAllItem)

        let clearAllItem = NSMenuItem(title: "Clear All Output", action: #selector(handleClearAll), keyEquivalent: "")
        clearAllItem.target = self
        clearAllItem.isEnabled = !servers.isEmpty
        menu.addItem(clearAllItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Keluar WaalDeck", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func handleShowWindow() {
        onShowWindow()
    }

    @objc private func handleToggleServer(_ sender: NSMenuItem) {
        guard let store, let serverId = sender.representedObject as? String else { return }
        let state = store.status(for: serverId).state
        if state == .running || state == .starting {
            store.stopServer(serverId)
        } else {
            store.startServer(serverId)
        }
    }

    @objc private func handleStartAll() {
        store?.startAll()
    }

    @objc private func handleStopAll() {
        store?.stopAll()
    }

    @objc private func handleRestartAll() {
        store?.restartAll()
    }

    @objc private func handleClearAll() {
        store?.clearAllTerminals()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }
}
