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
        all.first(where: { $0.id == id })?.color ?? all[0].color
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
