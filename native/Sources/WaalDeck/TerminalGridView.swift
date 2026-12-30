import SwiftUI
import WaalDeckCore

struct TerminalGridView: View {
    @ObservedObject var store: WorkspaceStore

    private var servers: [ServerConfig] { store.config.servers }
    private var layout: WorkspaceLayout { store.config.layout }

    var body: some View {
        Group {
            if servers.isEmpty {
                emptyState
            } else if layout == .tabs || store.focusedServerId != nil {
                focusedOrTabsView
            } else {
                gridContentView
            }
        }
        .padding(10)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("Workspace belum memiliki server.")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
            Text("Tambahkan konfigurasi server untuk dijalankan dalam Grid 2×2.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Button {
                store.isAddingServer = true
            } label: {
                Label("Tambah Server", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(ServerColors.color(for: "emerald"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [5]))
        )
    }

    private var activeFocusServer: ServerConfig {
        if let focusedId = store.focusedServerId,
           let match = servers.first(where: { $0.id == focusedId }) {
            return match
        }
        return servers[0]
    }

    private var focusedOrTabsView: some View {
        let active = activeFocusServer
        return VStack(spacing: 8) {
            // Tab Bar
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(servers) { server in
                            let state = store.status(for: server.id).state
                            let alert = store.alerts[server.id]
                            let isActive = server.id == active.id
                            Button {
                                store.toggleFocus(server.id)
                                store.viewRegistry.focus(serverId: server.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(state.badgeColor)
                                        .frame(width: 7, height: 7)
                                    Text(server.name)
                                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                                        .foregroundColor(
                                            isActive
                                                ? .white
                                                : (alert == .error ? ServerColors.color(for: "rose") : .secondary)
                                        )
                                    if !isActive && alert == .error {
                                        Circle()
                                            .fill(ServerColors.color(for: "rose"))
                                            .frame(width: 6, height: 6)
                                    } else if !isActive && alert == .port {
                                        Circle()
                                            .fill(ServerColors.color(for: "sky"))
                                            .frame(width: 6, height: 6)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    isActive
                                        ? Color.white.opacity(0.12)
                                        : (alert == .error ? Color.red.opacity(0.14) : Color.clear)
                                )
                                .cornerRadius(7)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if layout != .tabs {
                    Button {
                        store.focusedServerId = nil
                    } label: {
                        Label("Kembali ke Grid", systemImage: "square.grid.2x2")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(6)
            .background(Color(red: 0.08, green: 0.08, blue: 0.10))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )

            TerminalPaneView(
                server: active,
                isFocused: true,
                showFocusToggle: layout != .tabs,
                store: store
            )
            .id(active.id)
        }
    }

    @ViewBuilder
    private var gridContentView: some View {
        if layout == .gridAuto && servers.count == 1 {
            TerminalPaneView(server: servers[0], isFocused: false, showFocusToggle: true, store: store)
                .id(servers[0].id)
        } else if layout == .gridAuto && servers.count == 2 {
            HStack(spacing: 10) {
                TerminalPaneView(server: servers[0], isFocused: false, showFocusToggle: true, store: store)
                    .id(servers[0].id)
                TerminalPaneView(server: servers[1], isFocused: false, showFocusToggle: true, store: store)
                    .id(servers[1].id)
            }
        } else if servers.count <= 4 {
            // Equal 2x2 balanced grid filling full window height
            let topRow = Array(servers.prefix(2))
            let bottomRow = Array(servers.dropFirst(2))

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(topRow) { srv in
                        TerminalPaneView(server: srv, isFocused: false, showFocusToggle: true, store: store)
                            .id(srv.id)
                    }
                    if topRow.count == 1 {
                        Spacer().frame(maxWidth: .infinity)
                    }
                }
                if !bottomRow.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(bottomRow) { srv in
                            TerminalPaneView(server: srv, isFocused: false, showFocusToggle: true, store: store)
                                .id(srv.id)
                        }
                        if bottomRow.count == 1 {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            }
        } else {
            let columns: [GridItem] = layout == .gridAuto
                ? [GridItem(.adaptive(minimum: 460, maximum: .infinity), spacing: 10)]
                : Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(servers) { srv in
                        TerminalPaneView(server: srv, isFocused: false, showFocusToggle: true, store: store)
                            .id(srv.id)
                            .frame(minHeight: 330)
                    }
                }
            }
        }
    }
}
