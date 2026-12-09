import SwiftUI

/// 时间线上的一个块（界面层数据，不是数据库模型）。
public struct TimelineEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    /// 距当天 00:00 的分钟数
    public var startMinute: Int
    public var durationMinutes: Int
    public var kind: TimeBlockKind
    public var color: BlockColor
    public var symbol: String
    public var emoji: String
    public var isDone: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        startMinute: Int,
        durationMinutes: Int,
        kind: TimeBlockKind,
        color: BlockColor,
        symbol: String,
        emoji: String = "🗓️",
        isDone: Bool = false
    ) {
        self.id = id
        self.title = title
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.kind = kind
        self.color = color
        self.symbol = symbol
        self.emoji = emoji
        self.isDone = isDone
    }

    public var endMinute: Int { startMinute + durationMinutes }

    public func status(nowMinute: Int?) -> TimeBlockStatus {
        if isDone { return .done }
        guard let now = nowMinute, kind != .free else { return .upcoming }
        if now >= endMinute { return .missed }
        if now >= startMinute {
            return .active(progress: Double(now - startMinute) / Double(max(durationMinutes, 1)))
        }
        return .upcoming
    }
}

public struct TimelineSlot: Hashable, Sendable {
    public let column: Int
    public let columns: Int

    public init(column: Int, columns: Int) {
        self.column = column
        self.columns = columns
    }
}

/// 重叠的块并排显示：把互相重叠的块分成一组，组内贪心分列。
public enum TimelineLayout {
    public static func slots(for entries: [TimelineEntry]) -> [UUID: TimelineSlot] {
        let sorted = entries.sorted {
            ($0.startMinute, $0.endMinute, $0.id.uuidString) < ($1.startMinute, $1.endMinute, $1.id.uuidString)
        }
        var result: [UUID: TimelineSlot] = [:]
        var cluster: [(id: UUID, column: Int)] = []
        var columnEnds: [Int] = []
        var clusterEnd = Int.min

        func flush() {
            let count = max(columnEnds.count, 1)
            for item in cluster {
                result[item.id] = TimelineSlot(column: item.column, columns: count)
            }
            cluster.removeAll()
            columnEnds.removeAll()
        }

        for entry in sorted {
            if entry.startMinute >= clusterEnd, !cluster.isEmpty {
                flush()
            }
            if let free = columnEnds.firstIndex(where: { $0 <= entry.startMinute }) {
                columnEnds[free] = entry.endMinute
                cluster.append((entry.id, free))
            } else {
                columnEnds.append(entry.endMinute)
                cluster.append((entry.id, columnEnds.count - 1))
            }
            clusterEnd = cluster.count == 1 ? entry.endMinute : max(clusterEnd, entry.endMinute)
        }
        flush()
        return result
    }

    /// 拖动位移换算成以 15 分钟为单位吸附的分钟数
    public static func snappedMinutes(translation: CGFloat, hourHeight: CGFloat, step: Int = 15) -> Int {
        guard hourHeight > 0 else { return 0 }
        let raw = Double(translation) / Double(hourHeight) * 60
        return Int((raw / Double(step)).rounded()) * step
    }

    public static func timeText(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

/// 一天的时间线（docs/04 第 6 节、docs/05 第 3 节）：
/// 时刻栏 + 时间块（高度与时长成比例）+ 当前时间线；弹性块可长按拖动，按 15 分钟吸附。
public struct DayTimeline: View {
    private let entries: [TimelineEntry]
    private let startHour: Int
    private let endHour: Int
    private let nowMinute: Int?
    private let hourHeight: CGFloat
    private let onToggle: (UUID) -> Void
    private let onMove: (UUID, Int) -> Void
    private let onLiftChange: (Bool) -> Void

    public init(
        entries: [TimelineEntry],
        startHour: Int = 7,
        endHour: Int = 23,
        nowMinute: Int?,
        hourHeight: CGFloat = PGLayout.hourHeight,
        onToggle: @escaping (UUID) -> Void,
        onMove: @escaping (UUID, Int) -> Void,
        onLiftChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.entries = entries
        self.startHour = startHour
        self.endHour = endHour
        self.nowMinute = nowMinute
        self.hourHeight = hourHeight
        self.onToggle = onToggle
        self.onMove = onMove
        self.onLiftChange = onLiftChange
    }

    private var totalHeight: CGFloat { CGFloat(endHour - startHour) * hourHeight }

    private func y(for minute: Int) -> CGFloat {
        CGFloat(minute - startHour * 60) / 60 * hourHeight
    }

    public var body: some View {
        let slots = TimelineLayout.slots(for: entries)
        GeometryReader { geo in
            let gutter = PGLayout.timeGutter
            let lane = max(geo.size.width - gutter, 40)
            ZStack(alignment: .topLeading) {
                hourGrid(width: geo.size.width)
                ForEach(entries) { entry in
                    let slot = slots[entry.id] ?? TimelineSlot(column: 0, columns: 1)
                    let gap: CGFloat = 4
                    let width = (lane - CGFloat(slot.columns - 1) * gap) / CGFloat(slot.columns)
                    TimelineBlockItem(
                        entry: entry,
                        status: entry.status(nowMinute: nowMinute),
                        width: width,
                        hourHeight: hourHeight,
                        onToggle: onToggle,
                        onMove: onMove,
                        onLiftChange: onLiftChange
                    )
                    .offset(x: gutter + CGFloat(slot.column) * (width + gap), y: y(for: entry.startMinute) + 1)
                }
                if let nowMinute, nowMinute >= startHour * 60, nowMinute <= endHour * 60 {
                    nowIndicator(width: geo.size.width)
                        .offset(y: y(for: nowMinute) - 5)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: totalHeight)
    }

    private func hourGrid(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(startHour..<endHour, id: \.self) { hour in
                HStack(alignment: .top, spacing: 0) {
                    Text(String(format: "%02d:00", hour))
                        .font(PGFont.caption)
                        .foregroundStyle(PGColor.textTertiary)
                        .frame(width: PGLayout.timeGutter, alignment: .leading)
                        .offset(y: -7)
                    Rectangle()
                        .fill(PGColor.separator)
                        .frame(height: 1)
                }
                .frame(height: hourHeight, alignment: .top)
            }
        }
        .frame(width: width, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func nowIndicator(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer().frame(width: PGLayout.timeGutter - 5)
            Circle()
                .fill(PGColor.brand)
                .frame(width: 10, height: 10)
            Rectangle()
                .fill(PGColor.brand)
                .frame(height: 2)
        }
        .frame(width: width, height: 10)
        .accessibilityHidden(true)
    }
}

/// 单个时间块：点按切换完成；弹性块长按抬起后可拖动。
struct TimelineBlockItem: View {
    let entry: TimelineEntry
    let status: TimeBlockStatus
    let width: CGFloat
    let hourHeight: CGFloat
    let onToggle: (UUID) -> Void
    let onMove: (UUID, Int) -> Void
    /// 抬起/放下时通知外层（外层据此暂停页面滚动，避免拖动被滚动抢走）
    let onLiftChange: (Bool) -> Void

    @State private var dragMinutes = 0
    @State private var isLifted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var height: CGFloat {
        max(CGFloat(entry.durationMinutes) / 60 * hourHeight - 2, 22)
    }

    var body: some View {
        TimeBlockCard(
            title: entry.title,
            timeText: "\(TimelineLayout.timeText(entry.startMinute + dragMinutes)) – \(TimelineLayout.timeText(entry.endMinute + dragMinutes))",
            symbol: entry.symbol,
            kind: entry.kind,
            color: entry.color,
            status: status,
            compact: height < 56
        )
        .frame(width: width, height: height)
        .scaleEffect(isLifted ? 1.03 : 1)
        .shadow(color: .black.opacity(isLifted ? 0.16 : 0), radius: isLifted ? 14 : 0, y: isLifted ? 6 : 0)
        .offset(y: CGFloat(dragMinutes) / 60 * hourHeight)
        .zIndex(isLifted ? 10 : 0)
        .contentShape(RoundedRectangle(cornerRadius: PGRadius.block, style: .continuous))
        .onTapGesture {
            guard entry.kind != .free else { return }
            withAnimation(PGMotion.resolve(PGMotion.gentle, reduceMotion: reduceMotion)) {
                onToggle(entry.id)
            }
            if !entry.isDone { Haptics.success(); Sounds.play(.done) }
        }
        .gesture(dragGesture, including: entry.kind == .flexible ? .all : .subviews)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(entry.kind == .free ? "" : "点按切换完成")
        .accessibilityIdentifier("block.\(entry.title)")
    }

    private var dragGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                switch value {
                case .first(true):
                    lift()
                case .second(true, let drag):
                    lift()
                    guard let drag else { return }
                    let snapped = TimelineLayout.snappedMinutes(translation: drag.translation.height, hourHeight: hourHeight)
                    if snapped != dragMinutes {
                        withAnimation(PGMotion.interactive) { dragMinutes = snapped }
                        Haptics.selection()
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                let delta = dragMinutes
                withAnimation(PGMotion.resolve(PGMotion.gentle, reduceMotion: reduceMotion)) {
                    if delta != 0 { onMove(entry.id, entry.startMinute + delta) }
                    dragMinutes = 0
                    isLifted = false
                }
                onLiftChange(false)
                Haptics.impact(.light)
            }
    }

    private func lift() {
        guard !isLifted else { return }
        withAnimation(PGMotion.resolve(PGMotion.snappy, reduceMotion: reduceMotion)) { isLifted = true }
        onLiftChange(true)
        Haptics.impact(.medium)
    }
}
