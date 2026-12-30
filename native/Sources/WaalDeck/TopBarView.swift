import SwiftUI
import WaalDeckCore

struct TopBarView: View {
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        HStack(spacing: 12) {
            // Left: Sidebar toggle & Brand
            HStack(spacing: 8) {
                Button {
                    store.sidebarOpen.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundColor(store.sidebarOpen ? .white : .secondary)
                }
                .buttonStyle(.bordered)
                .help(store.sidebarOpen ? "Sembunyikan Sidebar" : "Tampilkan Sidebar")

                HStack(spacing: 6) {
                    Image(systemName: "terminal.fill")
                        .font(.system(size: 12))
                        .foregroundColor(ServerColors.color(for: "emerald"))
                        .padding(5)
                        .background(ServerColors.color(for: "emerald").opacity(0.15))
                        .cornerRadius(6)

                    Text("WaalDeck")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }

                HStack(spacing: 4) {
                    Text("\(store.runningCount)")
                        .foregroundColor(store.runningCount > 0 ? ServerColors.color(for: "emerald") : .secondary)
                    Text("/ \(store.config.servers.count) running")
                        .foregroundColor(.secondary)
                    if store.shellCount > 0 {
                        Text("· \(store.shellCount) shell")
                            .foregroundColor(ServerState.shell.badgeColor)
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.35))
                .overlay(
                    RoundedRectangle(cornerRadius: 999)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .cornerRadius(999)
            }

            Spacer(minLength: 8)

            // Right: Layout switcher & Batch controls
            HStack(spacing: 8) {
                Button {
                    store.isInspectingPorts = true
                } label: {
                    Label("Ports", systemImage: "network")
                }
                .buttonStyle(.bordered)
                .help("Port Inspector macOS & Kill Port Bentrok")

                Button {
                    store.isEditingGlobalSnippets = true
                } label: {
                    Label("Snippets", systemImage: "bolt.fill")
                }
                .buttonStyle(.bordered)
                .help("Kelola Quick Snippets Global")

                Picker("Layout", selection: Binding(
                    // Focusing one terminal looks like Tabs, while the saved layout stays unchanged.
                    get: { store.focusedServerId != nil ? .tabs : store.config.layout },
                    set: { store.setLayout($0) }
                )) {
                    Label("2×2", systemImage: "square.grid.2x2").tag(WorkspaceLayout.grid2x2)
                    Label("Auto", systemImage: "rectangle.grid.3x2").tag(WorkspaceLayout.gridAuto)
                    Label("Tabs", systemImage: "menubar.rectangle").tag(WorkspaceLayout.tabs)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 190)

                Divider()
                    .frame(height: 16)

                Button {
                    store.startAll()
                } label: {
                    Label("Start All", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(ServerColors.color(for: "emerald"))
                .disabled(store.batchBusy || store.config.servers.isEmpty)

                Button {
                    store.stopAll()
                } label: {
                    Label("Stop All", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(store.batchBusy || !store.hasAnyActivePty)

                Button {
                    store.restartAll()
                } label: {
                    Label("Restart All", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.batchBusy || store.config.servers.isEmpty)

                Button {
                    store.clearAllTerminals()
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Label("Clear All", systemImage: "trash")
                        Image(systemName: "trash")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(store.config.servers.isEmpty)
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .help("Bersihkan output semua terminal (⇧⌘K)")
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(red: 0.08, green: 0.08, blue: 0.10))
    }
}
