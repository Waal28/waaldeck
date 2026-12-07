import SwiftUI
import WaalDeckCore

struct PortInspectorSheet: View {
    @ObservedObject var store: WorkspaceStore
    let onClose: () -> Void

    @State private var ports: [SystemPortEntry] = []
    @State private var loading = false
    @State private var query = ""
    @State private var confirmPid: pid_t?
    @State private var killingPid: pid_t?
    @State private var errorMessage: String?

    private var filteredPorts: [SystemPortEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return ports }
        return ports.filter {
            String($0.port).contains(q)
                || String($0.pid).contains(q)
                || $0.processName.lowercased().contains(q)
                || ($0.serverName?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "network")
                    .foregroundColor(ServerColors.color(for: "sky"))
                Text("Port Inspector macOS (TCP Listening)")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(filteredPorts.count) port")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(4)

                Spacer()

                Button {
                    refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(loading)

                Button("Tutup") { onClose() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(16)

            Divider()

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Filter port (mis. 5173, 3000), proses, PID, atau server...", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.25))

            if let err = errorMessage {
                HStack {
                    Text(err)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.red)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.14))
            }

            Divider()

            if filteredPorts.isEmpty {
                VStack {
                    Spacer()
                    Text(loading ? "Memindai port aktif macOS..." : "Tidak ada port TCP listening yang cocok.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredPorts) { entry in
                            portRow(entry)
                            Divider().background(Color.white.opacity(0.06))
                        }
                    }
                }
            }
        }
        .frame(width: 700, height: 500)
        .onAppear {
            refresh()
        }
    }

    private func portRow(_ entry: SystemPortEntry) -> some View {
        let isConfirming = confirmPid == entry.pid
        let isKilling = killingPid == entry.pid

        return HStack(spacing: 12) {
            Button {
                store.openPort(entry.port)
            } label: {
                HStack(spacing: 3) {
                    Text(":\(String(entry.port))")
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 9))
                }
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundColor(ServerColors.color(for: "sky"))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(ServerColors.color(for: "sky").opacity(0.14))
                .cornerRadius(5)
            }
            .buttonStyle(.plain)
            .frame(width: 90, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.processName)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(.white)
                Text("\(entry.address) · \(entry.user)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("PID \(String(entry.pid))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 85, alignment: .leading)

            Group {
                if let serverName = entry.serverName {
                    Text("WaalDeck · \(serverName)")
                        .foregroundColor(ServerColors.color(for: "emerald"))
                        .background(ServerColors.color(for: "emerald").opacity(0.14))
                } else {
                    Text("Proses Luar")
                        .foregroundColor(.secondary)
                        .background(Color.white.opacity(0.08))
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .cornerRadius(5)
            .frame(width: 175, alignment: .leading)

            if isConfirming {
                HStack(spacing: 4) {
                    Button(isKilling ? "Killing..." : "Konfirmasi Kill") {
                        killPid(entry.pid)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(isKilling)

                    Button("Batal") {
                        confirmPid = nil
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.mini)
            } else {
                Button {
                    confirmPid = entry.pid
                } label: {
                    Label("Kill", systemImage: "xmark.octagon")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func refresh() {
        loading = true
        errorMessage = nil
        let runningPids = store.ptyManager.getRunningPids()
        let namesById = Dictionary(uniqueKeysWithValues: store.config.servers.map { ($0.id, $0.name) })

        Task.detached(priority: .userInitiated) {
            let list = PortMonitor.listAllListeningPorts(
                runningPidsByServerId: runningPids,
                serverNamesById: namesById
            )
            await MainActor.run {
                self.ports = list
                self.loading = false
            }
        }
    }

    private func killPid(_ pid: pid_t) {
        killingPid = pid
        errorMessage = nil
        Task.detached(priority: .userInitiated) {
            let res = PortMonitor.killProcessByPid(pid)
            await MainActor.run {
                self.killingPid = nil
                self.confirmPid = nil
                if !res.ok {
                    self.errorMessage = res.error ?? "Gagal menghentikan PID \(pid)"
                }
                self.refresh()
            }
        }
    }
}
