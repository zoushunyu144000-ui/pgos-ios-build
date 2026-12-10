import SwiftUI

extension EnvironmentValues {
    @Entry var swipeAllowsControlActivation: @MainActor @Sendable () -> Bool = { true }
}

struct TaskShortcut: Identifiable {
    var title: String
    var symbol: String
    var color: Color = V4.ink
    var action: () -> Void
    var id: String { title }
}

/// Reveals the same shortcuts in scroll views, list details and inline previews.
struct SwipeTaskRow<Content: View>: View {
    let id: UUID
    @Binding var revealed: UUID?
    let leading: [TaskShortcut]
    let trailing: [TaskShortcut]
    @ViewBuilder var content: () -> Content

    @State private var position: CGFloat = 0
    @GestureState private var translation: CGFloat = 0
    @State private var lastSwipe: ContinuousClock.Instant?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let buttonWidth: CGFloat = 56

    private var widthLeading: CGFloat { buttonWidth * CGFloat(leading.count) }
    private var widthTrailing: CGFloat { buttonWidth * CGFloat(trailing.count) }
    private var x: CGFloat { min(widthLeading, max(-widthTrailing, position + translation)) }

    var body: some View {
        content()
            .environment(\.swipeAllowsControlActivation, allowsControlActivation)
            .offset(x: x)
            .background {
                HStack {
                    if x > 0 { buttons(leading).accessibilityHidden(position == 0) }
                    Spacer(minLength: 0)
                    if x < 0 { buttons(trailing).accessibilityHidden(position == 0) }
                }
                .allowsHitTesting(position != 0 && translation == 0)
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay {
                if position != 0 {
                    Color.clear.contentShape(Rectangle()).padding(position > 0 ? .leading : .trailing, abs(position))
                        .onTapGesture { close() }.accessibilityHidden(true)
                }
            }
            .simultaneousGesture(swipe)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: position)
            .onChange(of: revealed) { _, value in if value != id { position = 0 } }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 15)
            .updating($translation) { value, delta, transaction in
                guard horizontal(value.translation) else { return }
                transaction.animation = nil
                delta = value.translation.width
            }
            .onChanged { value in
                if horizontal(value.translation) { lastSwipe = .now }
            }
            .onEnded { value in
                guard horizontal(value.translation) else { return }
                lastSwipe = .now
                let projected = position + value.translation.width
                position = projected > 36 ? widthLeading : projected < -36 ? -widthTrailing : 0
                if position != 0 { revealed = id }
                else if revealed == id { revealed = nil }
            }
    }

    private func horizontal(_ distance: CGSize) -> Bool { abs(distance.width) > abs(distance.height) * 1.35 }

    private func allowsControlActivation() -> Bool {
        guard position == 0, translation == 0 else { return false }
        return lastSwipe.map { $0.duration(to: .now) > .milliseconds(230) } ?? true
    }

    private func close() {
        position = 0
        if revealed == id { revealed = nil }
    }

    private func buttons(_ actions: [TaskShortcut]) -> some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                Button {
                    close()
                    action.action()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: action.symbol).font(.subheadline)
                        Text(action.title).font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(action.color)
                    .frame(width: buttonWidth).frame(maxHeight: .infinity)
                    .background(action.color.opacity(0.09))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("swipe." + action.symbol)
            }
        }
    }
}
