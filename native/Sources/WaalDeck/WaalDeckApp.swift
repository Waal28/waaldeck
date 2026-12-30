import AppKit
import SwiftUI

final class WaalDeckAppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Show tooltips sooner than the macOS default (milliseconds).
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 300])
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }
}

struct MainWorkspaceView: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        VStack(spacing: 0) {
            TopBarView(store: store)
            Divider().background(Color.white.opacity(0.08))

            HStack(spacing: 0) {
                if store.sidebarOpen {
                    SidebarView(store: store)
                    Divider().background(Color.white.opacity(0.08))
                }

                TerminalGridView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0.035, green: 0.035, blue: 0.043))
            }
        }
        .background(Color(red: 0.035, green: 0.035, blue: 0.043))
        .preferredColorScheme(.dark)
        .sheet(isPresented: $store.isAddingServer) {
            ServerEditorSheet(
                initialServer: nil,
                usedColorsByOtherServers: store.config.servers.compactMap(\.color),
                onCancel: { store.isAddingServer = false },
                onSave: { store.saveServer($0) },
                onPickDirectory: { store.pickDirectory(initialPath: $0) }
            )
        }
        .sheet(item: $store.editingServer) { server in
            ServerEditorSheet(
                initialServer: server,
                usedColorsByOtherServers: store.config.servers
                    .filter { $0.id != server.id }
                    .compactMap(\.color),
                onCancel: { store.editingServer = nil },
                onSave: { store.saveServer($0) },
                onPickDirectory: { store.pickDirectory(initialPath: $0) }
            )
        }
        .sheet(isPresented: $store.isEditingGlobalSnippets) {
            SnippetsSheet(
                server: nil,
                globalSnippets: store.config.snippets ?? [],
                onCancel: { store.isEditingGlobalSnippets = false },
                onSave: { global, _ in store.saveGlobalSnippets(global) }
            )
        }
        .sheet(item: $store.editingSnippetsServer) { server in
            SnippetsSheet(
                server: server,
                globalSnippets: store.config.snippets ?? [],
                onCancel: { store.editingSnippetsServer = nil },
                onSave: { store.saveSnippets(global: $0, server: $1, serverId: server.id) }
            )
        }
        .sheet(isPresented: $store.isInspectingPorts) {
            PortInspectorSheet(store: store) {
                store.isInspectingPorts = false
            }
        }
    }
}

@main
struct WaalDeckApp: App {
    @NSApplicationDelegateAdaptor(WaalDeckAppDelegate.self) var appDelegate
    @StateObject private var store = WorkspaceStore()

    var body: some Scene {
        WindowGroup("WaalDeck") {
            MainWorkspaceView(store: store)
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    store.setupTrayIfNeeded {
                        NSApp.activate(ignoringOtherApps: true)
                        NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                    }
                    appDelegate.onTerminate = { [weak store] in
                        store?.stopBackgroundServices()
                    }
                }
        }
        .defaultSize(width: 1320, height: 840)
    }
}
