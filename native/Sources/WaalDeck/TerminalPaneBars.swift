import SwiftUI
import WaalDeckCore

/// Quick-snippets bar rendered below a terminal pane header.
struct TerminalSnippetsBar: View {
    let serverId: String
    let serverSnippets: [QuickSnippet]
    let globalSnippets: [QuickSnippet]
    @ObservedObject var store: WorkspaceStore

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 10))
                .foregroundColor(.orange)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(serverSnippets) { snippet in
                        Button {
                            store.runSnippet(serverId: serverId, snippet: snippet)
                        } label: {
                            Text(snippet.label)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(ServerColors.color(for: "emerald"))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(ServerColors.color(for: "emerald").opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(ServerColors.color(for: "emerald").opacity(0.35), lineWidth: 1)
                                )
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                        .help(snippet.command)
                    }

                    ForEach(globalSnippets) { snippet in
                        Button {
                            store.runSnippet(serverId: serverId, snippet: snippet)
                        } label: {
                            Text(snippet.label)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Color.white.opacity(0.08))
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                        .help(snippet.command)
                    }

                    if serverSnippets.isEmpty && globalSnippets.isEmpty {
                        Text("Belum ada snippet.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
            }

            Button {
                store.editingSnippetsServer = store.server(for: serverId)
            } label: {
                Label("Atur", systemImage: "plus")
                    .font(.system(size: 10))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(red: 0.065, green: 0.065, blue: 0.085))
    }
}

/// Inline search bar for navigating terminal output matches.
struct TerminalSearchBar: View {
    let serverId: String
    @Binding var searchQuery: String
    var searchFieldFocused: FocusState<Bool>.Binding
    @ObservedObject var store: WorkspaceStore
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            TextField("Cari teks di terminal...", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, design: .monospaced))
                .focused(searchFieldFocused)
                .onChange(of: searchQuery) { _, newValue in
                    if newValue.isEmpty {
                        store.viewRegistry.clearSearch(serverId: serverId)
                    } else {
                        store.viewRegistry.findNext(serverId: serverId, term: newValue)
                    }
                }
                .onSubmit {
                    store.viewRegistry.findNext(serverId: serverId, term: searchQuery)
                }

            Button {
                store.viewRegistry.findPrevious(serverId: serverId, term: searchQuery)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                store.viewRegistry.findNext(serverId: serverId, term: searchQuery)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(red: 0.09, green: 0.09, blue: 0.11))
    }
}
