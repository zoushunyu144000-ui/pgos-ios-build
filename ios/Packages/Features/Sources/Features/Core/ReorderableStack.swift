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
    @GestureState private var holding = false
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
                    .animation(source == item.id || reduceMotion ? nil : .easeOut(duration: 0.18), value: destination)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { bounds[item.id] = $0 }
                    .zIndex(source == item.id ? 1 : 0)
                    .simultaneousGesture(drag(item.id), isEnabled: canMove(item))
                    .accessibilityActions {
                        if canMove(item) {
                            Button("上移") { step(item.id, by: -1) }
                            Button("下移") { step(item.id, by: 1) }
                        }
                    }
            }
        }
        .coordinateSpace(name: space)
        .onChange(of: holding) { _, active in
            if !active { clear() }
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: source) { _, next in
            next != nil && pgHapticsEnabled()
        }
    }

    private var order: [UUID] { items.filter(canMove).map(\.id) }

    private func allowsActivation() -> Bool {
        guard source == nil else { return false }
        return lastDrop.map { $0.duration(to: .now) > .milliseconds(230) } ?? true
    }

    private func drag(_ id: UUID) -> some Gesture {
        LongPressGesture(minimumDuration: 0.34, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(space)))
            .updating($holding) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
            .onChanged { value in
                guard case .second(true, let drag?) = value, let frame = bounds[id] else { return }
                if let handleHeight, drag.startLocation.y > frame.minY + handleHeight { return }
                if source == nil && abs(drag.translation.width) > abs(drag.translation.height) { return }
                if source == nil { source = id; destination = id }
                guard source == id else { return }
                translation = drag.translation.height
                guard let from = order.firstIndex(of: id) else { return }
                let center = frame.midY + translation
                if translation > 0 {
                    destination = order.dropFirst(from + 1).last { (bounds[$0]?.midY ?? .infinity) < center } ?? id
                } else {
                    destination = order.prefix(from).first { (bounds[$0]?.midY ?? -.infinity) > center } ?? id
                }
            }
            .onEnded { _ in
                if source == id, let destination, id != destination {
                    move(id, destination, translation > 0)
                }
                clear()
            }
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
