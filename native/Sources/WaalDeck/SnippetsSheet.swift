import SwiftUI
import WaalDeckCore

/// Edits global snippets, plus one terminal's own snippets when opened from that terminal's pane.
struct SnippetsSheet: View {
    let server: ServerConfig?
    let onCancel: () -> Void
    let onSave: (_ global: [QuickSnippet], _ server: [QuickSnippet]) -> Void

    @State private var editingServerScope: Bool
    @State private var globalSnippets: [QuickSnippet]
    @State private var serverSnippets: [QuickSnippet]

    init(
        server: ServerConfig?,
        globalSnippets: [QuickSnippet],
        onCancel: @escaping () -> Void,
        onSave: @escaping (_ global: [QuickSnippet], _ server: [QuickSnippet]) -> Void
    ) {
        self.server = server
        self.onCancel = onCancel
        self.onSave = onSave
        _editingServerScope = State(initialValue: server != nil)
        _globalSnippets = State(initialValue: globalSnippets)
        _serverSnippets = State(initialValue: server?.snippets ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .foregroundColor(.orange)
                Text(server == nil ? "Quick Snippets Global" : "Quick Snippets")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let server {
                        Picker("Berlaku untuk", selection: $editingServerScope) {
                            Text("Terminal ini: \(server.name)").tag(true)
                            Text("Global").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Text(editingServerScope
                        ? "Hanya muncul di terminal ini (warna hijau)."
                        : "Muncul di semua terminal, misalnya git status atau npm install.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    SnippetListEditorView(
                        snippets: editingServerScope ? $serverSnippets : $globalSnippets,
                        emptyText: editingServerScope
                            ? "Belum ada snippet khusus untuk terminal ini."
                            : "Belum ada snippet global. Klik Tambah Snippet untuk membuat."
                    )
                }
                .padding(16)
            }

            Divider()

            HStack {
                Spacer()
                Button("Batal") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Simpan Snippets") { onSave(globalSnippets, serverSnippets) }
                    .buttonStyle(.borderedProminent)
                    .tint(ServerColors.color(for: "emerald"))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 600, height: 420)
    }
}
