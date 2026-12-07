import SwiftUI
import WaalDeckCore

struct SnippetListEditorView: View {
    @Binding var snippets: [QuickSnippet]
    var addLabel: String = "Tambah Snippet"
    var emptyText: String = "Belum ada snippet."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                Button {
                    snippets.append(
                        QuickSnippet(
                            id: "snip-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4).lowercased())",
                            label: "",
                            command: "",
                            sendEnter: true
                        )
                    )
                } label: {
                    Label(addLabel, systemImage: "plus")
                }
                .controlSize(.small)
            }

            if snippets.isEmpty {
                Text(emptyText)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4]))
                    )
            } else {
                ForEach($snippets) { $snippet in
                    HStack(spacing: 8) {
                        TextField("Label (mis. Prisma)", text: $snippet.label)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)

                        TextField("npx prisma studio", text: $snippet.command)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.callout, design: .monospaced))

                        Toggle("Enter", isOn: Binding(
                            get: { snippet.sendEnter ?? true },
                            set: { snippet.sendEnter = $0 }
                        ))
                        .font(.system(size: 11))
                        .help("Langsung tekan Enter setelah kirim command")

                        Button {
                            snippets.removeAll { $0.id == snippet.id }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
