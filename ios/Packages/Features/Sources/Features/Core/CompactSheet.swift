import SwiftUI

/// Measure the unbounded content inside a scroll view, so the detent does not
/// feed back into its own measurement. The large detent handles long edits.
struct CompactSheet<Content: View>: View {
    var initialHeight: CGFloat = 260
    var expanded = false
    @ViewBuilder var content: () -> Content

    @State private var measured: CGFloat?
    @State private var selection: PresentationDetent = .height(260)
    @Environment(\.dynamicTypeSize) private var typeSize

    private var compact: PresentationDetent {
        .height(min(390, max(180, measured ?? initialHeight)))
    }

    var body: some View {
        ScrollView {
            content()
                .padding(.horizontal, V4.pad).padding(.top, 25).padding(.bottom, 12)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                    guard height > 0 else { return }
                    let stayCompact = selection != .large
                    measured = height
                    if stayCompact { selection = compact }
                }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([compact, .large], selection: $selection)
        .presentationDragIndicator(.visible)
        .presentationBackground(V4.sheet)
        .presentationContentInteraction(.resizes)
        .onAppear { selection = typeSize.isAccessibilitySize || expanded ? .large : compact }
        .onChange(of: expanded) { _, open in if open { selection = .large } }
    }
}
