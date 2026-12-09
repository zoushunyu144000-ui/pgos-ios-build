import SwiftUI

/// 折叠容器：标题位置不动，内容高度从实际值收到 0，局部裁切并淡出（约 220ms，无弹跳）。
/// 只动自己这一块，不带动全局动画；减少动态效果时直接切换。
struct Collapsible<Content: View>: View {
    let open: Bool
    @ViewBuilder var content: () -> Content
    @State private var full: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear.preference(key: CollapsibleHeightKey.self, value: g.size.height)
            })
            .onPreferenceChange(CollapsibleHeightKey.self) { full = $0 }
            .frame(height: full == 0 ? nil : (open ? full : 0), alignment: .top)
            .clipped()
            .opacity(open ? 1 : 0)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: open)
    }
}

private struct CollapsibleHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
