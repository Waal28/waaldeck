import SwiftUI
import WaalDeckCore

struct SidebarView: View {
    @ObservedObject var store: WorkspaceStore
    @State private var importPopoverOpen = false

    @State private var cardFrames: [String: CGRect] = [:]
    @State private var draggedServerId: String?
    // Held but not observed here: re-rendering the sidebar on every mouse move re-lays out the whole window.
    @State private var drag = SidebarDragState()
    @State private var hasMovedDuringDrag = false

    private func folderName(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let last = url.lastPathComponent
        return last.isEmpty ? "~" : last
    }

    private var movingIndex: Int? {
        guard let draggedServerId else { return nil }
        return store.config.servers.firstIndex(where: { $0.id == draggedServerId })
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("WORKSPACE SERVERS")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                    Text("Urutan eksekusi Start All · drag card")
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
            ScrollViewReader { scrollProxy in
                ScrollView {
                    // Not lazy: drag reordering needs the measured frame of every card, including off-screen ones.
                    VStack(spacing: 8) {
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
                                serverRowContainer(server: server, index: index, scrollProxy: scrollProxy)
                            }
                        }
                    }
                    .padding(10)
                    .coordinateSpace(name: "sidebarList")
                    .onPreferenceChange(ServerCardFramesKey.self) { frames in
                        // Avoid mutating measured frames while a card is visually offset during drag.
                        if draggedServerId == nil {
                            cardFrames = frames
                        }
                    }
                }
            }

            Divider().background(Color.white.opacity(0.08))

            // Footer: Export / Import JSON
            footerBar
        }
        .frame(width: 270)
        .background(Color(red: 0.065, green: 0.065, blue: 0.08))
    }

    private var footerBar: some View {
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

    private func serverRowContainer(
        server: ServerConfig,
        index: Int,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let isDraggingThis = draggedServerId == server.id

        return serverRow(server: server, index: index, scrollProxy: scrollProxy)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ServerCardFramesKey.self,
                        value: [server.id: geo.frame(in: .named("sidebarList"))]
                    )
                }
            )
            .modifier(DraggedCardOffset(drag: drag, isDragging: isDraggingThis))
            .scaleEffect(isDraggingThis ? 1.02 : 1.0)
            .shadow(
                color: isDraggingThis ? Color.black.opacity(0.45) : .clear,
                radius: isDraggingThis ? 10 : 0,
                y: isDraggingThis ? 4 : 0
            )
            .overlay {
                DropIndicator(drag: drag, index: index, movingIndex: movingIndex)
            }
            .id(server.id)
            .zIndex(isDraggingThis ? 100 : 0)
    }

    private func serverRow(
        server: ServerConfig,
        index: Int,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let runtime = store.status(for: server.id)
        let state = runtime.state
        let isRunning = state == .running
        let isBusy = state == .starting || state == .stopping
        let isFocused = store.focusedServerId == server.id
        let isDraggingThis = draggedServerId == server.id
        let accent = ServerColors.color(for: server.color)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                draggableHeader(
                    server: server,
                    index: index,
                    state: state,
                    accent: accent,
                    scrollProxy: scrollProxy
                )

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
                runtimeBadges(runtime: runtime, isRunning: isRunning)
            }

            Divider().background(Color.white.opacity(0.06))

            cardFooterActions(server: server, index: index)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    isDraggingThis
                        ? Color(red: 0.13, green: 0.13, blue: 0.16)
                        : (isFocused ? Color.white.opacity(0.08) : Color.white.opacity(0.035))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isDraggingThis
                        ? accent.opacity(0.85)
                        : (isFocused ? ServerColors.color(for: "emerald").opacity(0.45) : Color.white.opacity(0.07)),
                    lineWidth: isDraggingThis ? 1.5 : 1
                )
        )
    }

    private func draggableHeader(
        server: ServerConfig,
        index: Int,
        state: ServerState,
        accent: Color,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        HStack(alignment: .top, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(draggedServerId == server.id ? accent : .secondary.opacity(0.7))
                    .help("Klik tahan & geser untuk mengubah urutan")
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
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("sidebarList"))
                .onChanged { value in
                    if draggedServerId != server.id {
                        draggedServerId = server.id
                        hasMovedDuringDrag = false
                    }
                    let dist = hypot(value.translation.width, value.translation.height)
                    if dist >= 4 {
                        hasMovedDuringDrag = true
                    }
                    drag.offsetY = value.translation.height

                    guard let originFrame = cardFrames[server.id] else { return }
                    let draggedMidY = originFrame.midY + value.translation.height
                    let serverIds = store.config.servers.map(\.id)
                    let nextTarget = SidebarDragSupport.targetIndex(
                        movingId: server.id,
                        draggedMidY: draggedMidY,
                        serverIds: serverIds,
                        frames: cardFrames
                    )
                    if nextTarget != drag.targetIndex {
                        let previousTarget = drag.targetIndex ?? index
                        drag.targetIndex = nextTarget
                        if let nextTarget, hasMovedDuringDrag {
                            // Reveal the card just past the target so the drag can continue beyond the viewport.
                            let revealIndex = nextTarget > previousTarget
                                ? min(nextTarget + 1, serverIds.count - 1)
                                : max(nextTarget - 1, 0)
                            withAnimation(.easeInOut(duration: 0.14)) {
                                scrollProxy.scrollTo(serverIds[revealIndex])
                            }
                        }
                    }
                }
                .onEnded { _ in
                    let wasTap = !hasMovedDuringDrag
                    let targetIdx = drag.targetIndex
                    let servers = store.config.servers

                    draggedServerId = nil
                    drag.offsetY = 0
                    drag.targetIndex = nil
                    hasMovedDuringDrag = false

                    if wasTap {
                        store.toggleFocus(server.id)
                        return
                    }

                    guard let targetIdx,
                          let currentIdx = servers.firstIndex(where: { $0.id == server.id }),
                          targetIdx != currentIdx
                    else { return }

                    let targetId = servers[targetIdx].id
                    withAnimation(.easeInOut(duration: 0.16)) {
                        store.moveServer(movingId: server.id, toTargetId: targetId)
                    }
                }
        )
    }

    private func runtimeBadges(runtime: ServerRuntimeInfo, isRunning: Bool) -> some View {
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

    private func cardFooterActions(server: ServerConfig, index: Int) -> some View {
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
}
