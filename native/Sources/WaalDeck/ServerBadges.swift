import SwiftUI
import WaalDeckCore

/// Shared formatting helpers for server runtime metrics.
enum ServerFormatters {
    static func formatUptime(from startedAt: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(startedAt)))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatMemoryMb(_ memoryMb: Int, compact: Bool = false) -> String {
        if memoryMb >= 1024 {
            let gb = Double(memoryMb) / 1024.0
            return compact ? String(format: "%.1fG", gb) : String(format: "%.1f GB", gb)
        }
        return compact ? "\(memoryMb)M" : "\(memoryMb) MB"
    }
}

/// Clickable `:port` pill button shared between terminal headers and sidebar rows.
struct PortBadgeButton: View {
    let port: Int
    let compact: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 2) {
                Text(":\(String(port))")
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 8))
            }
            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            .foregroundColor(ServerColors.color(for: "sky"))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, compact ? 2 : 1.5)
            .background(ServerColors.color(for: "sky").opacity(compact ? 0.14 : 0.15))
            .cornerRadius(4)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .help(compact ? "Buka http://localhost:\(String(port))" : "Buka http://localhost:\(String(port)) di browser")
    }
}
