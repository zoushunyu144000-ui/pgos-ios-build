import SwiftUI
import func DesignSystem.pgHapticsEnabled

/// The underlying order stays stable during a drag. Only the dragged row and its
/// intervening neighbours move until the owner saves the final placement.
struct ReorderableStack<Item: Identifiable, Row: View>: View where Item.ID == UUID {
    let items: [Item]
    var spacing = V4.cardSpacing
    var canMove: (Item) -> Bool = { _ in true }
    var handleHeight: CGFloat? = nil
    let move: (UUID, UUID, Bool) -> Void
    @ViewBuilder var row: (Item, @escaping () -> Bool) -> Row

    @Namespace private var space
    @State private var bounds: [UUID: CGRect] = [:]
    @State private var source: UUID?
    @State private var destination: UUID?
    @State private var translation: CGFloat = 0
    @State private var lastDrop: ContinuousClock.Instant?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(items) { item in
                ZStack {
                    row(item, allowsActivation)
                        .shadow(color: source == item.id ? .black.opacity(0.11) : .clear,
                                radius: 8, y: 4)
                        .offset(y: offset(item.id))
                }
                    .animation(source == item.id || reduceMotion ? nil : Anim.smooth, value: destination)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { bounds[item.id] = $0 }
                    .zIndex(source == item.id ? 1 : 0)
                    // Build 28：系统长按手势，没按够时间就滑动时让给页面滚动
                    .gesture(drag(item.id, enabled: canMove(item)))
                    .accessibilityActions {
                        if canMove(item) {
                            Button("上移") { step(item.id, by: -1) }
                            Button("下移") { step(item.id, by: 1) }
                        }
                    }
            }
        }
        .coordinateSpace(name: space)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: source) { _, next in
            next != nil && pgHapticsEnabled()
        }
    }

    private var order: [UUID] { items.filter(canMove).map(\.id) }

    private func allowsActivation() -> Bool {
        guard source == nil else { return false }
        return lastDrop.map { $0.duration(to: .now) > .milliseconds(230) } ?? true
    }

    private func drag(_ id: UUID, enabled: Bool) -> LongPressDrag {
        LongPressDrag(enabled: enabled, onBegan: { local in
            if let handleHeight, let y = local?.y, y > handleHeight { return false }
            guard source == nil else { return false }
            source = id; destination = id; translation = 0
            return true
        }, onChanged: { delta in
            guard source == id, let frame = bounds[id] else { return }
            translation = delta.height
            guard let from = order.firstIndex(of: id) else { return }
            let center = frame.midY + translation
            if translation > 0 {
                destination = order.dropFirst(from + 1).last { (bounds[$0]?.midY ?? .infinity) < center } ?? id
            } else {
                destination = order.prefix(from).first { (bounds[$0]?.midY ?? -.infinity) > center } ?? id
            }
        }, onEnded: {
            if source == id, let destination, id != destination {
                move(id, destination, translation > 0)
            }
            clear()
        })
    }

    private func offset(_ id: UUID) -> CGFloat {
        guard let source else { return 0 }
        if id == source { return translation }
        guard let destination, let from = order.firstIndex(of: source),
              let to = order.firstIndex(of: destination), let frame = bounds[source], let row = bounds[id] else { return 0 }
        if from < to, row.midY > frame.midY, row.midY <= (bounds[destination]?.midY ?? 0) {
            return -frame.height - spacing
        }
        if from > to, row.midY < frame.midY, row.midY >= (bounds[destination]?.midY ?? 0) {
            return frame.height + spacing
        }
        return 0
    }

    private func step(_ id: UUID, by delta: Int) {
        guard let index = order.firstIndex(of: id), order.indices.contains(index + delta) else { return }
        move(id, order[index + delta], delta > 0)
    }

    private func clear() {
        if source != nil { lastDrop = .now }
        source = nil
        destination = nil
        translation = 0
    }
}
