import SwiftUI

public struct PillTabItem<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    public let systemImage: String

    public init(id: ID, title: String, systemImage: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }
}

/// 底部双胶囊导航 v2（M1.1，依据 docs/research/tiimo-today-v373.md）：
/// - 左：Liquid Glass 胶囊，只放图标（无文字），选中项浅灰胶囊衬底并滑动过去；
/// - 右：独立的 AI 圆球（紫色渐变），点按从圆球位置放大展开 AI 面板；不放数字角标。
public struct PillTabBar<ID: Hashable>: View {
    private let items: [PillTabItem<ID>]
    @Binding private var selection: ID
    private let aiNamespace: Namespace.ID?
    private let onAI: () -> Void

    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    public static var aiTransitionID: String { "pg.ai.orb" }

    public init(
        items: [PillTabItem<ID>],
        selection: Binding<ID>,
        aiNamespace: Namespace.ID? = nil,
        onAI: @escaping () -> Void
    ) {
        self.items = items
        self._selection = selection
        self.aiNamespace = aiNamespace
        self.onAI = onAI
    }

    public var body: some View {
        HStack(spacing: PGSpacing.m) {
            mainPill
            Spacer(minLength: 0)
            aiOrb
        }
        .padding(.horizontal, PGSpacing.page)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var selectedIndex: Int {
        items.firstIndex { $0.id == selection } ?? 0
    }

    private var mainPill: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                tabButton(item)
            }
        }
        // 选中衬底：整条导航只有一个，按位置平移。
        // 第 3 轮审核：衬底放在玻璃内部时玻璃会整块重绘，看不到滑动、0.5 秒后直接出现在终点。
        // 现在玻璃只做最底层的背景形状，衬底和图标都在玻璃之上，并给衬底单独的动画。
        .background(alignment: .leading) {
            // 12-07 验收：深色下动态色被玻璃带成浅色，选中图标看不见；按当前深浅直接取固定色
            Capsule()
                .fill(colorScheme == .dark ? Color(red: 0.24, green: 0.24, blue: 0.27) : PGColor.surfaceMuted)
                .frame(width: PGLayout.tabItemWidth, height: PGLayout.tabBarHeight - 8)
                .offset(x: CGFloat(selectedIndex) * PGLayout.tabItemWidth)
                .animation(PGMotion.resolve(.smooth(duration: 0.32), reduceMotion: reduceMotion), value: selectedIndex)
        }
        .padding(4)
        .frame(height: PGLayout.tabBarHeight)
        .background {
            // 更实，避免底下文字透出（第 2 轮审核）；不再另加阴影（第 3 轮：Tiimo 胶囊下几乎无阴影）
            Capsule()
                .fill(.clear)
                .glassEffect(.regular.tint(PGColor.surface.opacity(0.78)), in: Capsule())
        }
    }

    private func tabButton(_ item: PillTabItem<ID>) -> some View {
        let isOn = item.id == selection
        return Button {
            guard !isOn else { return }
            // 导航不回弹（ui-craft 规则 14）：选中衬底用无回弹的 smooth 滑动
            // 衬底自带动画（见 mainPill）；这里不包 withAnimation，避免整页内容切换拖慢衬底
            selection = item.id
            Haptics.selection()
        } label: {
            // Tiimo 实测导航图标视觉约 26pt、深色线框
            Image(systemName: item.systemImage)
                .font(.system(size: 22, weight: isOn ? .medium : .regular))
                .symbolVariant(isOn ? .fill : .none)
                .foregroundStyle(colorScheme == .dark
                    ? (isOn ? Color.white : Color.white.opacity(0.62))
                    : (isOn ? PGColor.textPrimary : PGColor.textSecondary.opacity(0.75)))
                .frame(width: PGLayout.tabItemWidth, height: PGLayout.tabBarHeight - 8)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer {
            Label(item.title, systemImage: item.systemImage)
        }
        .accessibilityLabel(item.title)
        .accessibilityIdentifier("tab.\(item.title)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private var aiOrb: some View {
        let orb = Button(action: {
            Haptics.impact(.soft)
            onAI()
        }) {
            AIOrb(size: PGLayout.aiPillSize)
        }
        .buttonStyle(PressScaleStyle(scale: 0.9))
        .accessibilityLabel("AI 助手")
        .accessibilityIdentifier("ai.orb")

        if let aiNamespace {
            orb.matchedTransitionSource(id: Self.aiTransitionID, in: aiNamespace) { $0.clipShape(RoundedRectangle(cornerRadius: PGLayout.aiPillSize / 2)).background(.clear) }  // 第 4 轮：回位后留下方形淡紫底
        } else {
            orb
        }
    }
}

/// AI 圆球：紫色渐变 + 柔光 + 闪光符号（AI 形象暂缓，不做角色）。
public struct AIOrb: View {
    private let size: CGFloat

    public init(size: CGFloat) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [PGColor.brandLight, PGColor.brand],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.white.opacity(0.55), Color.white.opacity(0)],
                        center: UnitPoint(x: 0.32, y: 0.28),
                        startRadius: 0,
                        endRadius: size * 0.45
                    )
                )
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: PGColor.brand.opacity(0.35), radius: 10, y: 4)
        .contentShape(Circle())
    }
}

/// 按下时轻微缩小、松开回弹（所有可点的卡片、按钮共用）。
public struct PressScaleStyle: ButtonStyle {
    private let scale: CGFloat

    public init(scale: CGFloat = 0.96) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(PGMotion.snappy, value: configuration.isPressed)
    }
}
