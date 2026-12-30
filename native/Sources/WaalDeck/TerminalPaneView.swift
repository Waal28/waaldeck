import SwiftUI
import WaalDeckCore

/// Composite terminal card combining a runtime header, optional toolbars, error banner, and persistent `SwiftTerm` view.
struct TerminalPaneView: View {
    let server: ServerConfig
    let isFocused: Bool
    let showFocusToggle: Bool
    @ObservedObject var store: WorkspaceStore

    @State private var searchOpen = false
    @State private var searchQuery = ""
    /// `nil` until the user toggles the bar; by default it shows only when the server has its own snippets.
    @State private var snippetsBarOverride: Bool?
    @FocusState private var searchFieldFocused: Bool

    private var runtime: ServerRuntimeInfo {
        store.status(for: server.id)
    }

    private var serverSnippets: [QuickSnippet] { server.snippets ?? [] }
    private var globalSnippets: [QuickSnippet] { store.config.snippets ?? [] }
    private var snippetsBarVisible: Bool { snippetsBarOverride ?? !serverSnippets.isEmpty }

    var body: some View {
        let accent = ServerColors.color(for: server.color)
        let slot = store.viewRegistry.slot(for: server.id)

        VStack(spacing: 0) {
            Rectangle()
                .fill(accent.opacity(0.85))
                .frame(height: 2)

            TerminalPaneHeaderView(
                server: server,
                runtime: runtime,
                slot: slot,
                isFocused: isFocused,
                showFocusToggle: showFocusToggle,
                snippetsBarVisible: snippetsBarVisible,
                searchOpen: searchOpen,
                store: store,
                onToggleSnippets: { snippetsBarOverride = !snippetsBarVisible },
                onToggleSearch: { toggleSearch(slot: slot) }
            )

            if snippetsBarVisible {
                TerminalSnippetsBar(
                    serverId: server.id,
                    serverSnippets: serverSnippets,
                    globalSnippets: globalSnippets,
                    store: store
                )
            }

            if searchOpen {
                TerminalSearchBar(
                    serverId: server.id,
                    searchQuery: $searchQuery,
                    searchFieldFocused: $searchFieldFocused,
                    store: store,
                    onClose: {
                        searchOpen = false
                        store.viewRegistry.clearSearch(serverId: server.id)
                        store.viewRegistry.focus(serverId: server.id)
                    }
                )
            }

            if let err = runtime.errorMessage {
                HStack {
                    Text(err)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.red)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.red.opacity(0.14))
            }

            Divider().background(Color.white.opacity(0.07))

            TerminalCanvasView(terminalView: slot.terminalView)
                .padding(5)
                .background(Color(red: 0.035, green: 0.035, blue: 0.043))
                .onTapGesture {
                    slot.focus()
                }
                .onAppear {
                    if runtime.state == .stopped {
                        slot.showStandbyPromptIfNeeded(cwd: server.cwd)
                    }
                }
                .onChange(of: server.cwd) { _, newCwd in
                    if runtime.state == .stopped {
                        slot.showStandbyPromptIfNeeded(cwd: newCwd)
                    }
                }
        }
        .background(Color(red: 0.035, green: 0.035, blue: 0.043))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func toggleSearch(slot: TerminalSlot) {
        searchOpen.toggle()
        if searchOpen {
            DispatchQueue.main.async {
                searchFieldFocused = true
            }
        } else {
            store.viewRegistry.clearSearch(serverId: server.id)
            slot.focus()
        }
    }
}
