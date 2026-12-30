import SwiftUI
import WaalDeckCore

/// Responsive header bar for a terminal pane that adapts cleanly between wide focus views and narrow grid cards.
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
    private var hasCommand: Bool { !server.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                wideSingleRowControls
                twoRowFullControls
                twoRowCompactControls
            }
            subtitleLine
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(red: 0.08, green: 0.08, blue: 0.10))
    }

    // MARK: - Responsive Layouts

    private var wideSingleRowControls: some View {
        HStack(spacing: 6) {
            statusDot
            serverTitle
            badgePills
            Spacer(minLength: 8)
            fullActionButtons
        }
    }

    private var twoRowFullControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                statusDot
                serverTitle
                Spacer(minLength: 4)
                fullActionButtons
            }
            badgesRow
        }
    }

    private var twoRowCompactControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                statusDot
                serverTitle
                Spacer(minLength: 4)
                compactActionButtons
            }
            badgesRow
        }
    }

    private var badgesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                badgePills
            }
        }
    }

    // MARK: - Shared Header Elements

    private var statusDot: some View {
        Circle()
            .fill(state.badgeColor)
            .frame(width: 8, height: 8)
    }

    private var serverTitle: some View {
        Text(server.name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var badgePills: some View {
        let pidPart = isPtyOpen && runtime.pid != nil ? " · \(String(runtime.pid!))" : ""
        Text("\(state.rawValue.uppercased())\(pidPart)")
            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            .foregroundColor(state.badgeColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(state.badgeColor.opacity(0.14))
            .cornerRadius(4)

        if isRunning, let startedAt = runtime.startedAt {
            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                Text(ServerFormatters.formatUptime(from: startedAt, to: context.date))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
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
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background((highLoad ? Color.orange : Color.white).opacity(0.08))
            .cornerRadius(4)
        }

        if runtime.restartCount > 0 {
            Text("↻\(runtime.restartCount)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(.orange)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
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
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var subtitleLine: some View {
        let cmdLabel = hasCommand ? server.command : "zsh interaktif"
        return Text("\(server.cwd) · \(cmdLabel)")
            .font(.system(size: 10, design: .monospaced))
            .foregroundColor(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    // MARK: - Action Bars

    private var fullActionButtons: some View {
        HStack(spacing: 4) {
            primaryPowerButton
            if !isPtyOpen && hasCommand { openShellButton }
            if isShell { closeShellButton }
            restartButton
            interruptButton
            snippetsButton
            searchButton
            copyButton
            saveLogButton
            clearButton
            editButton
            if showFocusToggle { focusToggleButton }
        }
        .controlSize(.mini)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var compactActionButtons: some View {
        HStack(spacing: 4) {
            primaryPowerButton
            restartButton
            interruptButton
            searchButton
            overflowMenu
            if showFocusToggle { focusToggleButton }
        }
        .controlSize(.mini)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var overflowMenu: some View {
        Menu {
            if !isPtyOpen && hasCommand {
                Button {
                    store.openShell(serverId: server.id)
                } label: {
                    Label("Buka Shell zsh", systemImage: "terminal")
                }
                .disabled(isBusy)
            }

            if isShell {
                Button {
                    store.closeShell(server.id)
                } label: {
                    Label("Tutup Sesi PTY", systemImage: "power")
                }
                .disabled(isBusy)
            }

            Button(action: onToggleSnippets) {
                Label(
                    snippetsBarVisible ? "Sembunyikan Quick Snippets" : "Tampilkan Quick Snippets",
                    systemImage: "bolt.fill"
                )
            }

            Divider()

            Button {
                triggerCopy()
            } label: {
                Label("Copy Seleksi / Output", systemImage: "doc.on.doc")
            }

            Button {
                triggerSaveLog()
            } label: {
                Label("Simpan Log (.log)", systemImage: "arrow.down.doc")
            }

            Button {
                store.clearTerminal(server.id)
            } label: {
                Label("Clear Output", systemImage: "trash")
            }

            Divider()

            Button {
                store.editingServer = server
            } label: {
                Label("Edit Server", systemImage: "pencil")
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 12, height: 12)
        }
        .menuStyle(.borderedButton)
        .menuIndicator(.hidden)
        .hoverHint("Aksi lainnya")
    }

    // MARK: - Individual Buttons

    @ViewBuilder
    private var primaryPowerButton: some View {
        if !isRunning {
            Button {
                store.startServer(server.id)
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(ServerColors.color(for: "emerald"))
            .hoverHint("Jalankan server")
            .disabled(isBusy)
        } else {
            Button {
                store.stopServer(server.id)
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .hoverHint("Hentikan server")
            .disabled(isBusy)
        }
    }

    private var openShellButton: some View {
        Button {
            store.openShell(serverId: server.id)
        } label: {
            Image(systemName: "terminal")
        }
        .buttonStyle(.bordered)
        .hoverHint("Buka terminal tanpa menjalankan server")
        .disabled(isBusy)
    }

    private var closeShellButton: some View {
        Button {
            store.closeShell(server.id)
        } label: {
            Image(systemName: "power")
        }
        .buttonStyle(.bordered)
        .hoverHint("Tutup sesi terminal")
        .disabled(isBusy)
    }

    private var restartButton: some View {
        Button {
            store.restartServer(server.id)
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .hoverHint("Mulai ulang server")
        .disabled(isBusy)
    }

    private var interruptButton: some View {
        Button("^C") {
            store.sendInterrupt(server.id)
        }
        .buttonStyle(.bordered)
        .hoverHint("Hentikan perintah yang sedang berjalan (Ctrl+C)")
        .disabled(!isPtyOpen)
    }

    private var snippetsButton: some View {
        Button(action: onToggleSnippets) {
            Image(systemName: "bolt.fill")
                .foregroundColor(snippetsBarVisible ? .orange : .secondary)
        }
        .buttonStyle(.bordered)
        .hoverHint(snippetsBarVisible ? "Sembunyikan perintah cepat" : "Tampilkan perintah cepat")
    }

    private var searchButton: some View {
        Button(action: onToggleSearch) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(searchOpen ? ServerColors.color(for: "emerald") : .secondary)
        }
        .buttonStyle(.bordered)
        .hoverHint("Cari teks di terminal")
    }

    private var copyButton: some View {
        Button(action: triggerCopy) {
            Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                .foregroundColor(copiedFeedback ? ServerColors.color(for: "emerald") : .secondary)
        }
        .buttonStyle(.bordered)
        .hoverHint("Salin teks terminal")
    }

    private var saveLogButton: some View {
        Button(action: triggerSaveLog) {
            Image(systemName: savedLogFeedback ? "checkmark" : "arrow.down.doc")
                .foregroundColor(savedLogFeedback ? ServerColors.color(for: "emerald") : .secondary)
        }
        .buttonStyle(.bordered)
        .hoverHint("Simpan isi terminal ke file")
    }

    private var clearButton: some View {
        Button {
            store.clearTerminal(server.id)
        } label: {
            Image(systemName: "trash")
        }
        .buttonStyle(.bordered)
        .hoverHint("Bersihkan layar terminal")
    }

    private var editButton: some View {
        Button {
            store.editingServer = server
        } label: {
            Image(systemName: "pencil")
        }
        .buttonStyle(.bordered)
        .hoverHint("Ubah pengaturan server")
    }

    private var focusToggleButton: some View {
        Button {
            store.toggleFocus(isFocused ? nil : server.id)
        } label: {
            Image(systemName: isFocused
                ? "arrow.down.right.and.arrow.up.left"
                : "arrow.up.left.and.arrow.down.right")
        }
        .buttonStyle(.bordered)
        .hoverHint(isFocused ? "Kembali ke grid" : "Perbesar terminal ini")
    }

    private func triggerCopy() {
        if store.copyOutput(serverId: server.id) {
            copiedFeedback = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                copiedFeedback = false
            }
        }
    }

    private func triggerSaveLog() {
        if store.saveLog(serverId: server.id, serverName: server.name) {
            savedLogFeedback = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                savedLogFeedback = false
            }
        }
    }
}

/// Tooltip plus a hover highlight, which bordered macOS buttons lack by default.
private struct HoverHint: ViewModifier {
    let text: String
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(hovering && isEnabled ? 0.22 : 0))
                    .allowsHitTesting(false)
            )
            .onHover { hovering = $0 }
            .help(text)
    }
}

private extension View {
    func hoverHint(_ text: String) -> some View {
        modifier(HoverHint(text: text))
    }
}
