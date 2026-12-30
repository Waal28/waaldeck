import SwiftUI
import WaalDeckCore

struct ServerColorOption: Identifiable {
    let id: String
    let label: String
    let color: Color
}

enum ServerColors {
    static let all: [ServerColorOption] = [
        ServerColorOption(id: "emerald", label: "Emerald", color: Color(red: 0.204, green: 0.827, blue: 0.600)),
        ServerColorOption(id: "sky", label: "Sky", color: Color(red: 0.220, green: 0.741, blue: 0.973)),
        ServerColorOption(id: "violet", label: "Violet", color: Color(red: 0.655, green: 0.545, blue: 0.980)),
        ServerColorOption(id: "amber", label: "Amber", color: Color(red: 0.984, green: 0.749, blue: 0.141)),
        ServerColorOption(id: "rose", label: "Rose", color: Color(red: 0.984, green: 0.443, blue: 0.522)),
        ServerColorOption(id: "cyan", label: "Cyan", color: Color(red: 0.133, green: 0.827, blue: 0.933)),
        ServerColorOption(id: "indigo", label: "Indigo", color: Color(red: 0.506, green: 0.549, blue: 0.973)),
        ServerColorOption(id: "zinc", label: "Zinc", color: Color(red: 0.631, green: 0.631, blue: 0.667))
    ]

    static func color(for id: String?) -> Color {
        if let preset = all.first(where: { $0.id == id }) {
            return preset.color
        }
        if let rgb = ServerColorGenerator.rgbComponents(for: id) {
            return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
        }
        return all[0].color
    }
}

/// Accent-color editor section: new servers auto-assign an unused random hex color on save; editing allows re-rolling or picking unused presets.
struct ServerColorEditorSection: View {
    let isNewServer: Bool
    @Binding var color: String
    let usedColorsByOtherServers: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Aksen Warna Card")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)

            if isNewServer {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundColor(ServerColors.color(for: "emerald"))
                    Text("Warna acak & unik (tidak dipakai terminal lain) otomatis dibuat saat klik Tambah Server.")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05))
                .cornerRadius(6)
            } else {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(ServerColors.color(for: color))
                            .frame(width: 10, height: 10)
                        Text(ServerColorGenerator.canonicalHex(for: color) ?? color)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(ServerColors.color(for: color).opacity(0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(ServerColors.color(for: color).opacity(0.7), lineWidth: 1)
                    )
                    .cornerRadius(6)

                    Button {
                        color = ServerColorGenerator.generateUniqueHexColor(
                            excluding: usedColorsByOtherServers + [color]
                        )
                    } label: {
                        Label("Acak Warna Unik", systemImage: "dice.fill")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    ForEach(ServerColors.all) { option in
                        let takenByOther = ServerColorGenerator.isColorUsed(
                            option.id,
                            in: usedColorsByOtherServers
                        )
                        let isSelected = ServerColorGenerator.canonicalHex(for: color) ==
                            ServerColorGenerator.canonicalHex(for: option.id)
                        Button {
                            color = option.id
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(option.color)
                                    .frame(width: 8, height: 8)
                                Text(option.label)
                                    .font(.system(size: 11))
                                if takenByOther {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 8))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                isSelected ? option.color.opacity(0.2) : Color.white.opacity(0.05)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isSelected ? option.color : Color.clear, lineWidth: 1)
                            )
                            .cornerRadius(6)
                            .opacity(takenByOther ? 0.38 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .disabled(takenByOther)
                        .help(takenByOther ? "Sudah dipakai terminal lain" : option.label)
                    }
                }
            }
        }
    }
}

extension ServerState {
    var badgeColor: Color {
        switch self {
        case .running: return Color(red: 0.204, green: 0.827, blue: 0.600)
        case .shell: return Color(red: 0.133, green: 0.827, blue: 0.933)
        case .starting, .stopping: return .orange
        case .error: return Color(red: 0.984, green: 0.443, blue: 0.522)
        case .stopped: return .gray
        }
    }
}
