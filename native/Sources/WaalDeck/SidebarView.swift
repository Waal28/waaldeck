import SwiftUI
import WaalDeckCore

struct SidebarView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var importPopoverOpen = false

    private func folderName(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let last = url.lastPathComponent
        return last.isEmpty ? "~" : last
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("WORKSPACE SERVERS")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                    Text("Urutan eksekusi Start All")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    store.isAddingServer = true
                } label: {
                    Label("Tambah", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().background(Color.white.opacity(0.08))

            // Server List
            ScrollView {
                LazyVStack(spacing: 8) {
                    if store.config.servers.isEmpty {
                        Text("Belum ada server.\nKlik Tambah untuk membuat server baru.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(18)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4]))
                            )
                    } else {
                        ForEach(Array(store.config.servers.enumerated()), id: \.element.id) { index, server in
                            serverRow(server: server, index: index)
                        }
                    }
                }
                .padding(10)
            }

            Divider().background(Color.white.opacity(0.08))

            // Footer: Export / Import JSON
            VStack(spacing: 6) {
                if importPopoverOpen {
                    HStack(spacing: 6) {
                        Text("Import:")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Merge") {
                            importPopoverOpen = false
                            store.importConfig(replace: false)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ServerColors.color(for: "emerald"))
                        .controlSize(.mini)

                        Button("Replace") {
                            importPopoverOpen = false
                            store.importConfig(replace: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.mini)

                        Button("×") {
                            importPopoverOpen = false
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                    }
                    .padding(6)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(6)
                }

                HStack(spacing: 6) {
                    Text(store.configNotice ?? "Config tersimpan lokal.")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer()

                    Button {
                        store.exportConfig()
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button {
                        importPopoverOpen.toggle()
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(red: 0.06, green: 0.06, blue: 0.08))
        }
        .frame(width: 270)
        .background(Color(red: 0.065, green: 0.065, blue: 0.08))
    }

    private func serverRow(server: ServerConfig, index: Int) -> some View {
        let runtime = store.status(for: server.id)
        let state = runtime.state
        let isRunning = state == .running
        let isBusy = state == .starting || state == .stopping
        let isFocused = store.focusedServerId == server.id
        let accent = ServerColors.color(for: server.color)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    store.toggleFocus(server.id)
                } label: {
                    HStack(alignment: .top, spacing: 6) {
                        HStack(spacing: 4) {
                            Text("\(index + 1)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                            Circle()
                                .fill(state.badgeColor)
                                .frame(width: 7, height: 7)
                        }
                        .padding(.top, 3)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 6, height: 6)
                                Text(server.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)

                                if store.alerts[server.id] == .error {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(ServerColors.color(for: "rose"))
                                        .help("Error atau crash terdeteksi")
                                } else if store.alerts[server.id] == .port {
                                    Circle()
                                        .fill(ServerColors.color(for: "sky"))
                                        .frame(width: 6, height: 6)
                                        .help("Port baru aktif")
                                }
                            }

                            let cmdLabel = server.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "zsh interaktif"
                                : server.command
                            Text("\(folderName(server.cwd)) · \(cmdLabel)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            HStack(spacing: 4) {
                                if (server.startupDelayMs ?? 0) > 0 {
                                    Text("delay \(server.startupDelayMs ?? 0)ms")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(0.06))
                                        .cornerRadius(4)
                                }
                                if server.autoRestartOnCrash == true {
                                    Text("auto-restart")
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundColor(.orange)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.12))
                                        .cornerRadius(4)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    if isRunning {
                        store.stopServer(server.id)
                    } else {
                        store.startServer(server.id)
                    }
                } label: {
                    Image(systemName: isRunning ? "stop.fill" : "play.fill")
                        .font(.system(size: 10))
                        .foregroundColor(isRunning ? .red : ServerColors.color(for: "emerald"))
                        .frame(width: 24, height: 24)
                        .background((isRunning ? Color.red : ServerColors.color(for: "emerald")).opacity(0.14))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .help(isRunning ? "Stop Server" : "Start Server")
            }

            if !runtime.ports.isEmpty || (isRunning && runtime.memoryMb != nil) {
                HStack(spacing: 4) {
                    ForEach(runtime.ports, id: \.self) { port in
                        PortBadgeButton(port: port, compact: true) {
                            store.openPort(port)
                        }
                    }

                    if isRunning, let mem = runtime.memoryMb {
                        let memStr = ServerFormatters.formatMemoryMb(mem, compact: true)
                        let cpuStr = runtime.cpuPercent != nil ? String(format: " · %.0f%%", runtime.cpuPercent!) : ""
                        HStack(spacing: 2) {
                            Image(systemName: "cpu")
                                .font(.system(size: 8))
                            Text("\(memStr)\(cpuStr)")
                        }
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.35))
                        .cornerRadius(4)
                    }
                }
            }

            Divider().background(Color.white.opacity(0.06))

            HStack(spacing: 6) {
                Button {
                    store.moveServer(server.id, directionUp: true)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .disabled(index == 0)

                Button {
                    store.moveServer(server.id, directionUp: false)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(index == store.config.servers.count - 1)

                Spacer()

                Button {
                    store.toggleFocus(server.id)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .help("Fokus / Maximize")

                Button {
                    store.editingServer = server
                } label: {
                    Image(systemName: "pencil")
                }
                .help("Edit Server")

                Button {
                    store.deleteServer(server.id)
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red.opacity(0.85))
                }
                .help("Hapus Server")
            }
            .buttonStyle(.plain)
            .font(.system(size: 10))
            .foregroundColor(.secondary)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isFocused ? Color.white.opacity(0.08) : Color.white.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isFocused ? ServerColors.color(for: "emerald").opacity(0.45) : Color.white.opacity(0.07), lineWidth: 1)
        )
    }
}
