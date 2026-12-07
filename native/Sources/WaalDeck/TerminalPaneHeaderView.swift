import SwiftUI
import WaalDeckCore

/// Header bar for a terminal pane displaying runtime metrics, active ports, and server controls.
struct TerminalPaneHeaderView: View {
    let server: ServerConfig
    let runtime: ServerRuntimeInfo
    let slot: TerminalSlot
    let isFocused: Bool
    let showFocusToggle: Bool
    let snippetsBarVisible: Bool
    let searchOpen: Bool
    @ObservedObject var store: WorkspaceStore
    let onToggleSnippets: () -> Void
    let onToggleSearch: () -> Void

    @State private var copiedFeedback = false
    @State private var savedLogFeedback = false

    private var state: ServerState { runtime.state }
    private var isRunning: Bool { state == .running }
    private var isShell: Bool { state == .shell }
    private var isPtyOpen: Bool { isRunning || isShell }
    private var isBusy: Bool { state == .starting || state == .stopping }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(state.badgeColor)
                .frame(width: 8, height: 8)

            runtimeMetadata
            Spacer(minLength: 4)
            actionButtons
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(red: 0.08, green: 0.08, blue: 0.10))
    }

    private var runtimeMetadata: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(server.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                let pidPart = isPtyOpen && runtime.pid != nil ? " · \(String(runtime.pid!))" : ""
                Text("\(state.rawValue.uppercased())\(pidPart)")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundColor(state.badgeColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(state.badgeColor.opacity(0.14))
                    .cornerRadius(4)

                if isRunning, let startedAt = runtime.startedAt {
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        Text(ServerFormatters.formatUptime(from: startedAt, to: context.date))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }

                if isRunning, let mem = runtime.memoryMb {
                    let cpu = runtime.cpuPercent ?? 0
                    let highLoad = mem >= 1024 || cpu >= 80
                    HStack(spacing: 3) {
                        Image(systemName: "cpu")
                            .font(.system(size: 8.5))
                        Text("\(String(format: "%.1f%%", cpu)) · \(ServerFormatters.formatMemoryMb(mem))")
                    }
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(highLoad ? .orange : .secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background((highLoad ? Color.orange : Color.white).opacity(0.08))
                    .cornerRadius(4)
                }

                if runtime.restartCount > 0 {
                    Text("↻\(runtime.restartCount)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.14))
                        .cornerRadius(4)
                        .help("Jumlah auto-restart")
                }

                ForEach(runtime.ports, id: \.self) { port in
                    PortBadgeButton(port: port, compact: false) {
                        store.openPort(port)
                    }
                }

                if !isRunning, let code = runtime.exitCode {
                    Text("exit \(String(code))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }

            let cmdLabel = server.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "zsh interaktif"
                : server.command
            Text("\(server.cwd) · \(cmdLabel)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 4) {
            if !isRunning {
                Button {
                    store.startServer(server.id)
                } label: {
                    Label("Start", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(ServerColors.color(for: "emerald"))
                .disabled(isBusy)
            } else {
                Button {
                    store.stopServer(server.id)
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(isBusy)
            }

            if !isPtyOpen && !server.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    store.openShell(serverId: server.id)
                } label: {
                    Image(systemName: "terminal")
                }
                .buttonStyle(.bordered)
                .disabled(isBusy)
                .help("Buka zsh interaktif")
            }

            if isShell {
                Button {
                    store.closeShell(server.id)
                } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.bordered)
                .disabled(isBusy)
                .help("Tutup sesi shell PTY")
            }

            Button {
                store.restartServer(server.id)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            .help("Restart Server")

            Button("^C") {
                store.sendInterrupt(server.id)
            }
            .buttonStyle(.bordered)
            .disabled(!isPtyOpen)
            .help("Kirim Ctrl+C (SIGINT)")

            Button(action: onToggleSnippets) {
                Image(systemName: "bolt.fill")
                    .foregroundColor(snippetsBarVisible ? .orange : .secondary)
            }
            .buttonStyle(.bordered)
            .help("Toggle Quick Snippets")

            Button(action: onToggleSearch) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(searchOpen ? ServerColors.color(for: "emerald") : .secondary)
            }
            .buttonStyle(.bordered)
            .help("Cari di log (Cmd+F)")

            Button {
                if store.copyOutput(serverId: server.id) {
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedFeedback = false
                    }
                }
            } label: {
                Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                    .foregroundColor(copiedFeedback ? ServerColors.color(for: "emerald") : .secondary)
            }
            .buttonStyle(.bordered)
            .help("Copy seleksi / log output")

            Button {
                if store.saveLog(serverId: server.id, serverName: server.name) {
                    savedLogFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        savedLogFeedback = false
                    }
                }
            } label: {
                Image(systemName: savedLogFeedback ? "checkmark" : "arrow.down.doc")
                    .foregroundColor(savedLogFeedback ? ServerColors.color(for: "emerald") : .secondary)
            }
            .buttonStyle(.bordered)
            .help("Simpan log ke file (.log)")

            Button {
                store.clearTerminal(server.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .help("Clear output")

            Button {
                store.editingServer = server
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.bordered)
            .help("Edit Server")

            if showFocusToggle {
                Button {
                    store.toggleFocus(isFocused ? nil : server.id)
                } label: {
                    Image(systemName: isFocused
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.bordered)
                .help(isFocused ? "Kembali ke Grid" : "Perbesar panel ini")
            }
        }
        .controlSize(.mini)
    }
}
