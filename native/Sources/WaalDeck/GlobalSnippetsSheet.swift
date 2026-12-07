import SwiftUI
import WaalDeckCore

struct GlobalSnippetsSheet: View {
    let initialSnippets: [QuickSnippet]
    let onCancel: () -> Void
    let onSave: ([QuickSnippet]) -> Void

    @State private var snippets: [QuickSnippet] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .foregroundColor(.orange)
                    Text("Quick Snippets Global Workspace")
                        .font(.system(size: 14, weight: .semibold))
                }
                Spacer()
                Button("Batal") { onCancel() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Snippet global tersedia di seluruh panel terminal untuk perintah cepat (seperti git status, npm install, atau rs).")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    SnippetListEditorView(
                        snippets: $snippets,
                        emptyText: "Belum ada snippet global. Klik Tambah Snippet untuk membuat."
                    )
                }
                .padding(16)
            }

            Divider()

            HStack {
                Spacer()
                Button("Batal") { onCancel() }
                Button("Simpan Snippets") {
                    let cleaned = snippets.compactMap { item -> QuickSnippet? in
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
                    onSave(cleaned)
                }
                .buttonStyle(.borderedProminent)
                .tint(ServerColors.color(for: "emerald"))
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 600, height: 420)
        .onAppear {
            snippets = initialSnippets
        }
    }
}
