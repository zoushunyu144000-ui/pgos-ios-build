import SwiftUI

// MARK: - 卡片表面

public struct PGCardModifier: ViewModifier {
    let padding: CGFloat
    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pgSurface(radius: PGRadius.card, elevation: .card)
    }
}

public extension View {
    /// 卡片：表面色 + 极淡描边 + 浅阴影（v2 与任务卡同一套层次）
    func pgCard(padding: CGFloat = PGSpacing.l) -> some View {
        modifier(PGCardModifier(padding: padding))
    }
}

// MARK: - 页面标题

public struct ScreenHeader<Trailing: View>: View {
    private let eyebrow: String?
    private let title: String
    private let trailing: Trailing

    public init(eyebrow: String? = nil, title: String, @ViewBuilder trailing: () -> Trailing) {
        self.eyebrow = eyebrow
        self.title = title
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .bottom, spacing: PGSpacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(PGFont.meta)
                        .foregroundStyle(PGColor.textSecondary)
                }
                Text(title)
                    .font(PGFont.display)
                    .foregroundStyle(PGColor.textPrimary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
    }
}

// MARK: - 圆形图标按钮（右上角 + 等）

public struct CircleIconButton: View {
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
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(PGColor.brand)
                .frame(width: PGLayout.minTap, height: PGLayout.minTap)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(label)
    }
}

// MARK: - 区块标题

public struct SectionHeader: View {
    private let title: String
    private let detail: String?

    public init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(PGFont.headline)
                .foregroundStyle(PGColor.textPrimary)
            Spacer(minLength: 0)
            if let detail {
                Text(detail)
                    .font(PGFont.caption)
                    .foregroundStyle(PGColor.textSecondary)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 胶囊标签

public struct PGChip: View {
    private let title: String
    private let systemImage: String?
    private let count: Int?
    private let isSelected: Bool
    private let tint: Color

    public init(_ title: String, systemImage: String? = nil, count: Int? = nil, isSelected: Bool = false, tint: Color = PGColor.brand) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.tint = tint
    }

    public var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
            }
            Text(title)
                .font(PGFont.meta)
            if let count {
                Text("\(count)")
                    .font(PGFont.caption)
                    .foregroundStyle(isSelected ? tint.opacity(0.8) : PGColor.textTertiary)
            }
        }
        .foregroundStyle(isSelected ? tint : PGColor.textSecondary)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(
            Capsule().fill(isSelected ? PGColor.brandSoft : PGColor.surface)
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 勾选圈

public struct CheckCircle: View {
    private let isOn: Bool
    private let tint: Color

    public init(isOn: Bool, tint: Color = PGColor.brand) {
        self.isOn = isOn
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isOn ? tint : PGColor.textTertiary, lineWidth: 2)
            Circle()
                .fill(tint)
                .scaleEffect(isOn ? 1 : 0.01)
                .opacity(isOn ? 1 : 0)
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(.white)
                .scaleEffect(isOn ? 1 : 0.4)
                .opacity(isOn ? 1 : 0)
        }
        .frame(width: 22, height: 22)
        .animation(PGMotion.snappy, value: isOn)
    }
}

// MARK: - 任务行

public struct TaskRow: View {
    private let title: String
    private let meta: [String]
    private let dotColor: Color?
    private let isDone: Bool
    private let onToggle: () -> Void

    public init(title: String, meta: [String] = [], dotColor: Color? = nil, isDone: Bool, onToggle: @escaping () -> Void) {
        self.title = title
        self.meta = meta
        self.dotColor = dotColor
        self.isDone = isDone
        self.onToggle = onToggle
    }

    public var body: some View {
        HStack(spacing: PGSpacing.s) {
            Button {
                if !isDone { Haptics.success(); Sounds.play(.done) }
                onToggle()
            } label: {
                CheckCircle(isOn: isDone)
                    .frame(width: PGLayout.minTap, height: PGLayout.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDone ? "标记为未完成" : "完成")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if meta.isEmpty, let dotColor {
                        Circle().fill(dotColor).frame(width: 8, height: 8)
                    }
                    Text(title)
                        .font(PGFont.body)
                        .foregroundStyle(isDone ? PGColor.textTertiary : PGColor.textPrimary)
                        .strikethrough(isDone, color: PGColor.textTertiary)
                        .lineLimit(2)
                }
                if !meta.isEmpty {
                    HStack(spacing: 6) {
                        if let dotColor {
                            Circle().fill(dotColor).frame(width: 7, height: 7)
                        }
                        Text(meta.joined(separator: " · "))
                            .font(PGFont.caption)
                            .foregroundStyle(PGColor.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: PGLayout.rowHeight)
        .contentShape(Rectangle())
    }
}

// MARK: - 进度环

public struct ProgressRing: View {
    private let progress: Double
    private let lineWidth: CGFloat
    private let tint: Color

    public init(progress: Double, lineWidth: CGFloat = 6, tint: Color = PGColor.brand) {
        self.progress = progress
        self.lineWidth = lineWidth
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(PGMotion.smooth, value: progress)
        .accessibilityElement()
        .accessibilityLabel("进度 \(Int((min(max(progress, 0), 1) * 100).rounded()))%")
    }
}

// MARK: - 进度条

public struct ProgressBar: View {
    private let progress: Double
    private let tint: Color

    public init(progress: Double, tint: Color = PGColor.brand) {
        self.progress = progress
        self.tint = tint
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.15))
                Capsule().fill(tint).frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 6)
        .animation(PGMotion.smooth, value: progress)
    }
}

// MARK: - 空状态

public struct EmptyState: View {
    private let title: String
    private let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: PGSpacing.s) {
            Text(title)
                .font(PGFont.headline)
                .foregroundStyle(PGColor.textPrimary)
            Text(message)
                .font(PGFont.meta)
                .foregroundStyle(PGColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, PGSpacing.xxxl)
    }
}

// MARK: - AI 提议卡（docs/06 第 3 节）

public struct ProposalCard: View {
    private let title: String
    private let reason: String
    private let affects: String
    private let needsConfirm: Bool
    private let onApprove: () -> Void
    private let onReject: () -> Void

    public init(title: String, reason: String, affects: String, needsConfirm: Bool, onApprove: @escaping () -> Void, onReject: @escaping () -> Void) {
        self.title = title
        self.reason = reason
        self.affects = affects
        self.needsConfirm = needsConfirm
        self.onApprove = onApprove
        self.onReject = onReject
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PGSpacing.s) {
            HStack(spacing: 6) {
                Image(systemName: needsConfirm ? "hand.raised.fill" : "sparkles")
                    .font(.system(size: 12, weight: .bold))
                Text(needsConfirm ? "需要你确认" : "建议")
                    .font(PGFont.caption)
                Spacer(minLength: 0)
                Text(affects)
                    .font(PGFont.caption)
                    .foregroundStyle(PGColor.textTertiary)
            }
            .foregroundStyle(needsConfirm ? PGColor.attention : PGColor.brand)

            Text(title)
                .font(PGFont.bodyEmphasis)
                .foregroundStyle(PGColor.textPrimary)
            Text(reason)
                .font(PGFont.meta)
                .foregroundStyle(PGColor.textSecondary)

            HStack(spacing: PGSpacing.s) {
                Button(action: onReject) {
                    Text("不用了")
                        .font(PGFont.meta)
                        .foregroundStyle(PGColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(PGColor.surfaceMuted))
                }
                .buttonStyle(.plain)
                Button(action: onApprove) {
                    Text("批准")
                        .font(PGFont.meta.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(PGColor.brand))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .pgCard()
    }
}
