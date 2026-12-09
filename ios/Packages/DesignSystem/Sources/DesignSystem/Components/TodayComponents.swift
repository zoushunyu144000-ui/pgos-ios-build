import SwiftUI

// 今天页组件 v2（M1.1）。尺寸依据 docs/research/tiimo-today-v373.md 第 3 节。

// MARK: - 勾选圈（描线动画）

/// 勾形路径，供 trim 动画描出
struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.27, y: rect.minY + rect.height * 0.53))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.69))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.minY + rect.height * 0.35))
        return p
    }
}

/// 完成勾：空心细圈 → 近黑实心弹出 + 反色勾描出（Tiimo 实测为近黑实心；紫色留给强调，ui-craft 规则 7）
public struct CheckMark: View {
    private let isOn: Bool
    private let baseSize: CGFloat
    /// 随动态字体等比放大（第 2 轮审核：大字号下勾选圈不跟字号）
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var size: CGFloat { baseSize * min(scale, 1.6) }

    public init(isOn: Bool, size: CGFloat = PGLayout.check) {
        self.isOn = isOn
        self.baseSize = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .strokeBorder(PGColor.textPrimary.opacity(isOn ? 0 : 0.85), lineWidth: 1.6)
            Circle()
                .fill(PGColor.textPrimary)
                .scaleEffect(isOn ? 1 : 0.2)
                .opacity(isOn ? 1 : 0)
                .animation(PGMotion.resolve(PGMotion.snappy, reduceMotion: reduceMotion), value: isOn)
            CheckShape()
                .trim(from: 0, to: isOn ? 1 : 0)
                .stroke(PGColor.canvas, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .animation(isOn ? PGMotion.stroke.delay(0.08) : PGMotion.fade, value: isOn)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 图标圆（emoji + 柔和底色）

public struct EmojiBadge: View {
    private let emoji: String
    private let color: BlockColor
    private let baseSize: CGFloat
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    private var size: CGFloat { baseSize * min(scale, 1.6) }

    public init(_ emoji: String, color: BlockColor, size: CGFloat = PGLayout.badge) {
        self.emoji = emoji
        self.color = color
        self.baseSize = size
    }

    public var body: some View {
        Text(emoji)
            .font(.system(size: size * 0.5))
            .frame(width: size, height: size)
            .background(Circle().fill(color.fill))
            .accessibilityHidden(true)
    }
}

// MARK: - 任务卡

public struct TaskCardModel: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var emoji: String
    public var color: BlockColor
    public var title: String
    /// 例如「8:30 → 10:30」或「30 分钟」
    public var meta: String
    /// 关联的长期方向/目标简称（例如「事业」），nil 表示未关联
    public var goalTag: String?
    public var goalColor: BlockColor?
    public var isDone: Bool
    /// 时间已过且未完成
    public var isMissed: Bool
    /// 正在进行：0–1 进度；nil 表示不在进行中
    public var activeProgress: Double?
    public var activeRemaining: String?

    public init(id: UUID, emoji: String, color: BlockColor, title: String, meta: String, goalTag: String? = nil, goalColor: BlockColor? = nil, isDone: Bool = false, isMissed: Bool = false, activeProgress: Double? = nil, activeRemaining: String? = nil) {
        self.id = id
        self.emoji = emoji
        self.color = color
        self.title = title
        self.meta = meta
        self.goalTag = goalTag
        self.goalColor = goalColor
        self.isDone = isDone
        self.isMissed = isMissed
        self.activeProgress = activeProgress
        self.activeRemaining = activeRemaining
    }
}

/// 任务行 v3（M1.3）：普通任务无卡片、无描边、无阴影；只有「正在进行」是浅紫色块 + 底部进度条。
public struct TaskCard: View {
    private let model: TaskCardModel
    private let onToggle: () -> Void
    private let onOpen: () -> Void
    /// 正在进行时右侧显示「专注」（定稿）；为空时显示勾
    private let onFocus: (() -> Void)?
    /// 每完成一次 +1：驱动图标回弹关键帧与成功触觉（不用定时器拼动画）
    @State private var completeCount = 0
    @State private var undoCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// 大字号下允许换行，不截断（第 3 轮：AX3 时间被截成「7:00 → 7:…」）
    private var rowLines: Int { typeSize.isAccessibilitySize ? 3 : 1 }

    public init(_ model: TaskCardModel, onToggle: @escaping () -> Void, onOpen: @escaping () -> Void, onFocus: (() -> Void)? = nil) {
        self.model = model
        self.onToggle = onToggle
        self.onOpen = onOpen
        self.onFocus = onFocus
    }

    private var isActive: Bool { model.activeProgress != nil && !model.isDone }

    public var body: some View {
        HStack(spacing: 10) {
            // 用点按手势而不是 Button：横向滑动切换日期时手指移动即取消，不会误开详情
            HStack(spacing: PGLayout.badgeGap) {
                EmojiBadge(model.emoji, color: model.color)
                    .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : completeCount) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            SpringKeyframe(1.34, duration: 0.2)
                            SpringKeyframe(1.0, duration: 0.45, spring: .bouncy)
                        }
                    }
                VStack(alignment: .leading, spacing: -1) {  // Tiimo 两行总高实测 27
                    Text(model.title)
                        .font(isActive ? PGFont.rowTitle.weight(.semibold) : PGFont.rowTitle)
                        .foregroundStyle(model.isDone ? PGColor.textTertiary : PGColor.textPrimary)
                        .strikethrough(model.isDone, color: PGColor.textTertiary)
                        .lineLimit(rowLines)
                        .fixedSize(horizontal: false, vertical: true)
                    metaLine
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, onOpen)
            .accessibilityLabel(accessibilityText)
            .accessibilityHint("打开详情")
            .accessibilityIdentifier("open.\(model.title)")

            if isActive, let onFocus {
                Button(action: onFocus) {
                    Text("专注")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(PGColor.brand)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(PGColor.canvas))
                        .frame(minHeight: PGLayout.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle(scale: 0.94))
                .padding(.trailing, 10)
                .accessibilityLabel("开始专注 \(model.title)")
                .accessibilityIdentifier("focus.\(model.title)")
            } else {
                Button(action: toggle) {
                    CheckMark(isOn: model.isDone)
                        .frame(width: PGLayout.minTap, height: PGLayout.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isDone ? "标记为未完成" : "完成 \(model.title)")
                .accessibilityIdentifier("check.\(model.title)")
            }
        }
        // 普通行：图标贴页边距，勾对齐右边距（勾的 44pt 点按区向外伸 12）；正在进行：色块内留 10
        .padding(.leading, isActive ? 10 : 0)
        .padding(.trailing, isActive ? 0 : -12)
        .frame(minHeight: PGLayout.rowHeight)
        // 先给进度条留出位置再叠进度条（M1.3 首次构建：进度条压在副标题上）
        .padding(.bottom, isActive ? 16 : 0)
        .sensoryFeedback(trigger: completeCount) { _, _ in pgHapticsEnabled() ? .success : nil }
        .sensoryFeedback(trigger: undoCount) { _, _ in pgHapticsEnabled() ? .impact(weight: .light, intensity: 0.6) : nil }
        .overlay(alignment: .bottom) {
            if let p = model.activeProgress, isActive {
                GeometryReader { geo in
                    Capsule()
                        .fill(PGColor.brand.opacity(0.16))  // 浅色轨道（首次构建审核：没轨道像下划线）
                    Capsule()
                        .fill(PGColor.brand)
                        .frame(width: max(geo.size.width * min(max(p, 0), 1), 6), height: 3)
                        .animation(PGMotion.resolve(.smooth(duration: 0.6), reduceMotion: reduceMotion), value: p)
                }
                .frame(height: 3)
                .padding(.leading, 10 + PGLayout.badge + PGLayout.badgeGap)
                .padding(.trailing, 14)
                .padding(.bottom, 9)
            }
        }
        .padding(.top, isActive ? 2 : 0)
        .background {
            if isActive {
                RoundedRectangle(cornerRadius: PGRadius.active, style: .continuous).fill(PGColor.brandSoft)
            }
        }
        .opacity(model.isMissed && !model.isDone ? 0.62 : 1)
        .saturation(model.isMissed && !model.isDone ? 0.2 : 1)
    }

    @ViewBuilder
    private var metaLine: some View {
        HStack(spacing: 6) {
            if isActive, let remaining = model.activeRemaining {
                // 正在进行只说还剩多久、到几点（v3），不再重复起止时间
                Text(remaining)
                    .foregroundStyle(PGColor.textSecondary)
            } else {
                Text(model.isMissed && !model.isDone ? "已过 · \(model.meta)" : model.meta)
                    .foregroundStyle(model.isDone ? PGColor.textTertiary : PGColor.textSecondary)
            }
            if let tag = model.goalTag {
                HStack(spacing: 4) {
                    Circle()
                        .fill((model.goalColor ?? .lilac).ink)
                        .frame(width: 5, height: 5)
                    Text(tag)
                }
                .foregroundStyle(PGColor.textTertiary)
            }
        }
        .font(PGFont.rowMeta)
        .lineLimit(rowLines)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func toggle() {
        if model.isDone {
            undoCount += 1
        } else {
            completeCount += 1
            Sounds.play(.done)
        }
        withAnimation(PGMotion.resolve(PGMotion.smooth, reduceMotion: reduceMotion)) { onToggle() }
    }

    private var accessibilityText: String {
        var parts = [model.title, model.meta]
        if let tag = model.goalTag { parts.append("关联\(tag)") }
        if model.isDone { parts.append("已完成") } else if isActive { parts.append("进行中，\(model.activeRemaining ?? "")") }
        return parts.joined(separator: "，")
    }
}

// MARK: - 分段标签

public struct SectionPill: View {
    private let title: String
    private let systemImage: String
    private let count: Int
    private let tint: Color
    private let isExpanded: Bool
    /// 图标随字号缩放（第 4 轮：AX3 下字 38pt、图标仍 11pt）
    @ScaledMetric(relativeTo: .footnote) private var iconSize: CGFloat = 11

    public init(title: String, systemImage: String, count: Int, tint: Color, isExpanded: Bool) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.tint = tint
        self.isExpanded = isExpanded
    }

    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
            Text("\(title)  \(count)")
                .font(PGFont.sectionLabel)
                .tracking(PGTracking.label)
            Image(systemName: "chevron.down")
                .font(.system(size: iconSize * 0.82, weight: .semibold))
                .rotationEffect(.degrees(isExpanded ? 0 : -90))
        }
        .foregroundStyle(PGColor.textPrimary.opacity(0.82))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minHeight: 27)
        .background(Capsule().fill(tint))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)，\(count) 项，\(isExpanded ? "已展开" : "已收起")")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - 空档行（空闲行动入口）

public struct FreeGapRow: View {
    private let text: String
    private let action: () -> Void

    public init(_ text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    public var body: some View {
        // v3：嵌在时间线里的一行；左侧虚线竖线，右侧品牌色入口（today-v3-spec 第 3 节）
        Button(action: action) {
            HStack(spacing: PGLayout.badgeGap + 2) {
                Rectangle()
                    .fill(.clear)
                    .frame(width: 1.5, height: 22)
                    .overlay(Line().stroke(PGColor.textTertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                    .frame(width: PGLayout.badge)
                Text(text)
                    .font(PGFont.rowMeta)
                    .foregroundStyle(PGColor.textSecondary)
                Spacer(minLength: 0)
                Text("做点什么 ›")
                    .font(PGFont.rowMeta.weight(.semibold))
                    .foregroundStyle(PGColor.brand)
            }
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.98))
        .accessibilityLabel("\(text)，看看能做什么")
    }
}

/// 竖直线（供虚线描边）
struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

// MARK: - 收起行（已完成、琐事）

public struct FoldRow: View {
    private let emoji: String
    private let text: String
    private let isOpen: Bool
    private let action: () -> Void

    public init(emoji: String, text: String, isOpen: Bool, action: @escaping () -> Void) {
        self.emoji = emoji
        self.text = text
        self.isOpen = isOpen
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: PGLayout.badgeGap + 2) {
                Text(emoji).font(.system(size: 15)).frame(width: PGLayout.badge)
                Text(text).font(PGFont.rowMeta).foregroundStyle(PGColor.textSecondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PGColor.textTertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityValue(isOpen ? "已展开" : "已收起")
    }
}

// MARK: - 顶部小控件

/// 顶部左侧小胶囊（当前精进）
public struct TopPill: View {
    private let emoji: String
    private let text: String
    @ScaledMetric(relativeTo: .footnote) private var emojiSize: CGFloat = 15

    public init(emoji: String, text: String) {
        self.emoji = emoji
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(emoji).font(.system(size: emojiSize))
            Text(text)
                .font(PGFont.rowMeta.weight(.medium))
                .foregroundStyle(PGColor.textPrimary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minHeight: PGLayout.topControl)
        .pgSurface(radius: PGLayout.topControl / 2, elevation: .raised)
    }
}

/// 顶部圆按钮（白底浅阴影）
public struct TopCircleButton: View {
    private let systemImage: String
    private let label: String
    private let action: () -> Void

    public init(systemImage: String, label: String, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(PGColor.textPrimary)
                .frame(width: PGLayout.topControl, height: PGLayout.topControl)
                .pgSurface(radius: PGLayout.topControl / 2, elevation: .raised)
                .frame(width: PGLayout.minTap, height: PGLayout.minTap)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

// MARK: - 周日期条

public struct WeekDay: Identifiable, Hashable, Sendable {
    public let id: Int
    /// 星期简写（一、二…日）
    public let weekday: String
    public let day: Int
    public let isToday: Bool

    public init(id: Int, weekday: String, day: Int, isToday: Bool) {
        self.id = id
        self.weekday = weekday
        self.day = day
        self.isToday = isToday
    }
}

/// 7 列日期条：选中日浅灰圆角衬底并滑动过去；今天在数字下方一个小紫点。
public struct WeekStrip: View {
    private let days: [WeekDay]
    @Binding private var selection: Int
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(days: [WeekDay], selection: Binding<Int>) {
        self.days = days
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                let isOn = day.id == selection
                Button {
                    guard !isOn else { return }
                    withAnimation(PGMotion.resolve(PGMotion.snappy, reduceMotion: reduceMotion)) {
                        selection = day.id
                    }
                    Haptics.selection()
                } label: {
                    // v3：压缩到 40 高（today-v3-spec 第 3 节）；今天用紫色星期字标出，不再另加圆点
                    VStack(spacing: 2) {
                        Text(day.weekday)
                            .font(.system(.caption2, weight: day.isToday ? .semibold : .regular))
                            .foregroundStyle(day.isToday ? PGColor.brand : PGColor.textTertiary)
                        Text("\(day.day)")
                            .font(isOn ? PGFont.dateNumber.weight(.bold) : PGFont.dateNumber)
                            .foregroundStyle(isOn ? PGColor.textPrimary : PGColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: PGRadius.cell, style: .continuous)
                                .fill(PGColor.surfaceMuted)
                                .padding(.horizontal, 3)
                                .matchedGeometryEffect(id: "day.selection", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("周\(day.weekday) \(day.day) 日\(day.isToday ? "，今天" : "")")
                .accessibilityIdentifier("day.\(day.id)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
