import SwiftUI

/// Collects each server card's frame in the fixed sidebar list coordinate space.
struct ServerCardFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// Values that change continuously during a drag, observed only by the small views that need them.
final class SidebarDragState: ObservableObject {
    @Published var offsetY: CGFloat = 0
    @Published var targetIndex: Int?
}

struct DraggedCardOffset: ViewModifier {
    @ObservedObject var drag: SidebarDragState
    let isDragging: Bool

    func body(content: Content) -> some View {
        content.offset(y: isDragging ? drag.offsetY : 0)
    }
}

/// Drop bar drawn over the 8pt gap between cards, so it never shifts the list layout mid-drag.
struct DropIndicator: View {
    @ObservedObject var drag: SidebarDragState
    let index: Int
    let movingIndex: Int?

    var body: some View {
        if let movingIndex, drag.targetIndex == index, index != movingIndex {
            let above = index < movingIndex
            SidebarDragSupport.insertionBar(color: ServerColors.color(for: "emerald"))
                .offset(y: above ? -7 : 7)
                .frame(maxHeight: .infinity, alignment: above ? .top : .bottom)
                .allowsHitTesting(false)
        }
    }
}

/// Computes target server index and renders the drop insertion bar for direct `DragGesture` reordering.
enum SidebarDragSupport {
    static func targetIndex(
        movingId: String,
        draggedMidY: CGFloat,
        serverIds: [String],
        frames: [String: CGRect]
    ) -> Int? {
        guard let currentIndex = serverIds.firstIndex(of: movingId) else {
            return nil
        }

        // Count how many other cards have their vertical center above the dragged card's center.
        var destination = 0
        for id in serverIds where id != movingId {
            guard let frame = frames[id] else { continue }
            if draggedMidY > frame.midY {
                destination += 1
            }
        }
        let clamped = max(0, min(serverIds.count - 1, destination))
        return clamped == currentIndex ? currentIndex : clamped
    }

    @ViewBuilder
    static func insertionBar(color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(color)
                .frame(height: 2)
        }
        .padding(.horizontal, 2)
    }
}
