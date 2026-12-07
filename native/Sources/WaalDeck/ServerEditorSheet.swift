import SwiftUI
import WaalDeckCore

private struct EnvRow: Identifiable {
    let id = UUID()
    var key: String
    var value: String
}

struct ServerEditorSheet: View {
    let initialServer: ServerConfig?
    let onCancel: () -> Void
    let onSave: (ServerConfig) -> Void
    let onPickDirectory: (String) -> String?

    @State private var name = ""
    @State private var cwd = ""
    @State private var command = ""
    @State private var shell = ""
    @State private var startupDelayMs = "0"
    @State private var color = "emerald"
    @State private var autoRestartOnCrash = false
    @State private var notifyOnCrash = true
    @State private var envRows: [EnvRow] = []
    @State private var snippets: [QuickSnippet] = []

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(initialServer != nil ? "Edit Server: \(initialServer!.name)" : "Tambah Server Baru")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Batal") { onCancel() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nama Server")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                            TextField("Frontend / Backend API", text: $name)
                                .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Startup Delay (ms)")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                            TextField("0", text: $startupDelayMs)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .frame(width: 130)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Working Directory (cwd)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 8) {
                            TextField("/Users/...", text: $cwd)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.callout, design: .monospaced))
                            Button("Browse...") {
                                if let picked = onPickDirectory(cwd) {
                                    cwd = picked
                                }
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Command (kosongkan untuk zsh interaktif)")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                            TextField("npm run dev", text: $command)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.callout, design: .monospaced))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Shell (opsional)")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                            TextField("/bin/zsh", text: $shell)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.callout, design: .monospaced))
                                .frame(width: 140)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aksen Warna Card")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 6) {
                            ForEach(ServerColors.all) { option in
                                Button {
                                    color = option.id
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(option.color)
                                            .frame(width: 8, height: 8)
                                        Text(option.label)
                                            .font(.system(size: 11))
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(color == option.id ? option.color.opacity(0.2) : Color.white.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(color == option.id ? option.color : Color.clear, lineWidth: 1)
                                    )
                                    .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 18) {
                        Toggle("Auto-restart saat crash", isOn: $autoRestartOnCrash)
                        Toggle("Notifikasi macOS saat crash", isOn: $notifyOnCrash)
                    }
                    .font(.system(size: 12))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Environment Variables (opsional)")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button {
                                envRows.append(EnvRow(key: "", value: ""))
                            } label: {
                                Label("Tambah Env", systemImage: "plus")
                            }
                            .controlSize(.small)
                        }

                        ForEach($envRows) { $row in
                            HStack(spacing: 8) {
                                TextField("PORT", text: $row.key)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.callout, design: .monospaced))
                                    .frame(width: 160)
                                TextField("3000", text: $row.value)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.callout, design: .monospaced))
                                Button {
                                    envRows.removeAll { $0.id == row.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quick Snippets Khusus Server Ini (opsional)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                        SnippetListEditorView(
                            snippets: $snippets,
                            emptyText: "Belum ada snippet khusus untuk server ini."
                        )
                    }
                }
                .padding(16)
            }

            Divider()

            HStack {
                Spacer()
                Button("Batal") { onCancel() }
                Button(initialServer != nil ? "Simpan Perubahan" : "Tambah Server") {
                    commitSave()
                }
                .buttonStyle(.borderedProminent)
                .tint(ServerColors.color(for: "emerald"))
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 620, height: 520)
        .onAppear {
            if let s = initialServer {
                name = s.name
                cwd = s.cwd
                command = s.command
                shell = s.shell ?? ""
                startupDelayMs = String(s.startupDelayMs ?? 0)
                color = s.color ?? "emerald"
                autoRestartOnCrash = s.autoRestartOnCrash ?? false
                notifyOnCrash = s.notifyOnCrash ?? true
                envRows = (s.env ?? [:]).sorted(by: { $0.key < $1.key }).map {
                    EnvRow(key: $0.key, value: $0.value)
                }
                snippets = s.snippets ?? []
            } else {
                name = ""
                cwd = FileManager.default.homeDirectoryForCurrentUser.path
                command = ""
                shell = ""
                startupDelayMs = "0"
                color = "emerald"
                autoRestartOnCrash = false
                notifyOnCrash = true
                envRows = []
                snippets = []
            }
        }
    }

    private func commitSave() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCwd = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        let delay = max(0, Int(startupDelayMs.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)

        var envDict: [String: String] = [:]
        for row in envRows {
            let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty {
                envDict[k] = row.value
            }
        }

        let cleanShell = shell.trimmingCharacters(in: .whitespacesAndNewlines)
        let generatedId = "server-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4).lowercased())"

        let cleanSnippets = snippets.compactMap { item -> QuickSnippet? in
            let cmd = item.command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cmd.isEmpty else { return nil }
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return QuickSnippet(
                id: item.id,
                label: label.isEmpty ? String(cmd.prefix(24)) : label,
                command: cmd,
                sendEnter: item.sendEnter ?? true
            )
        }

        let saved = ServerConfig(
            id: initialServer?.id ?? generatedId,
            name: cleanName.isEmpty ? "Untitled Server" : cleanName,
            cwd: cleanCwd.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.path : cleanCwd,
            command: command.trimmingCharacters(in: .whitespacesAndNewlines),
            shell: cleanShell.isEmpty ? nil : cleanShell,
            env: envDict.isEmpty ? nil : envDict,
            autoStart: initialServer?.autoStart,
            autoRestartOnCrash: autoRestartOnCrash,
            notifyOnCrash: notifyOnCrash,
            startupDelayMs: delay,
            color: color,
            snippets: cleanSnippets.isEmpty ? nil : cleanSnippets
        )
        onSave(saved)
    }
}
