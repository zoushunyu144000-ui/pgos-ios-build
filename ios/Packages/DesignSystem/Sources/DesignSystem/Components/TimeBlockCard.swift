import SwiftUI

public enum TimeBlockKind: String, Sendable, Hashable, CaseIterable {
    /// 固定块：来自周模板，实心色底
    case fixed
    /// 弹性块：当天安排，浅底 + 左侧色条
    case flexible
    /// 自由时间：虚线留白
    case free
}

public enum TimeBlockStatus: Sendable, Hashable {
    case upcoming
    case active(progress: Double)
    case done
    /// 时间已过但没完成：降饱和变灰，不用红色
    case missed
}

/// 时间块卡片（docs/04 第 6 节）。高度由外部决定；compact 用于 30 分钟以内的短块。
public struct TimeBlockCard: View {
    private let title: String
    private let timeText: String
    private let symbol: String
    private let kind: TimeBlockKind
    private let color: BlockColor
    private let status: TimeBlockStatus
    private let compact: Bool

    public init(
        title: String,
        timeText: String,
        symbol: String,
        kind: TimeBlockKind,
        color: BlockColor,
        status: TimeBlockStatus,
        compact: Bool = false
    ) {
        self.title = title
        self.timeText = timeText
        self.symbol = symbol
        self.kind = kind
        self.color = color
        self.status = status
        self.compact = compact
    }

    private var isDone: Bool { status == .done }
    private var isMissed: Bool { status == .missed }

    private var progress: Double? {
        if case .active(let p) = status { return min(max(p, 0), 1) }
        return nil
    }

    private var inkColor: Color {
        kind == .free ? PGColor.textTertiary : color.ink
    }

    public var body: some View {
        HStack(alignment: compact ? .center : .top, spacing: 10) {
            Image(systemName: kind == .free ? "leaf" : symbol)
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .foregroundStyle(inkColor)
                .frame(width: compact ? 22 : 30, height: compact ? 22 : 30)
                .background(Circle().fill(kind == .flexible ? color.fill : PGColor.surface.opacity(kind == .free ? 0 : 0.55)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(compact ? PGFont.meta : PGFont.headline)
                    .foregroundStyle(kind == .free ? PGColor.textSecondary : PGColor.textPrimary)
                    .strikethrough(isDone, color: PGColor.textTertiary)
                    .lineLimit(compact ? 1 : 2)
                if !compact {
                    Text(timeText)
                        .font(PGFont.caption)
                        .foregroundStyle(PGColor.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: compact ? 15 : 18))
                    .foregroundStyle(inkColor)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 4 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .topLeading)
        .background(background)
        .overlay(alignment: .bottom) {
            if let progress {
                GeometryReader { geo in
                    Capsule()
                        .fill(color.ink.opacity(0.85))
                        .frame(width: geo.size.width * progress, height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: PGRadius.block, style: .continuous))
        .overlay {
            if kind == .free {
                RoundedRectangle(cornerRadius: PGRadius.block, style: .continuous)
                    .strokeBorder(PGColor.textTertiary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
        .saturation(isDone || isMissed ? 0.15 : 1)
        .opacity(isDone ? 0.6 : (isMissed ? 0.78 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var background: some View {
        switch kind {
        case .fixed:
            color.fill
        case .flexible:
            ZStack(alignment: .leading) {
                PGColor.surface
                color.fill.opacity(0.45)
                Rectangle().fill(color.ink.opacity(0.7)).frame(width: 4)
            }
        case .free:
            Color.clear
        }
    }

    private var accessibilityText: String {
        let kindText: String
        switch kind {
        case .fixed: kindText = "固定"
        case .flexible: kindText = "弹性"
        case .free: kindText = "自由时间"
        }
        let statusText: String
        switch status {
        case .upcoming: statusText = "未开始"
        case .active: statusText = "进行中"
        case .done: statusText = "已完成"
        case .missed: statusText = "已过去"
        }
        return "\(timeText)，\(title)，\(kindText)，\(statusText)"
    }
}
