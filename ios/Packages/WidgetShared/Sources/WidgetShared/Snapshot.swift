import Foundation

/// 小组件看到的「今天」：App 每次存盘后写一份，小组件只读这个，不碰 App 的数据文件。
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public var generatedAt: Date
    /// 哪一天（yyyy-MM-dd）
    public var day: String
    public var weekday: String
    public var dayNumber: Int
    public var month: Int
    /// 今天排了时间的事（不含生活必需），按开始时间
    public var items: [WItem]
    /// 今天要做（没定几点），按排好的顺序
    public var todo: [WItem]
    public var running: WRunning?
    /// 「现在在做」写的那句话
    public var doing: String?
    public var awakeStart: Int
    public var awakeEnd: Int
    /// 本周一到周日
    public var week: [WDay]

    public init(generatedAt: Date, day: String, weekday: String, dayNumber: Int, month: Int,
                items: [WItem], todo: [WItem], running: WRunning?, doing: String?,
                awakeStart: Int, awakeEnd: Int, week: [WDay]) {
        self.generatedAt = generatedAt
        self.day = day
        self.weekday = weekday
        self.dayNumber = dayNumber
        self.month = month
        self.items = items
        self.todo = todo
        self.running = running
        self.doing = doing
        self.awakeStart = awakeStart
        self.awakeEnd = awakeEnd
        self.week = week
    }

    /// 能打勾的事里做完了几件、一共几件
    public var progress: (done: Int, total: Int) {
        let all = (items + todo).filter(\.checkable)
        return (all.filter(\.done).count, all.count)
    }

    /// 在 minute 这个时间点：正在进行的那件（没做完）
    public func current(at minute: Int) -> WItem? {
        items.first { ($0.start ?? 0) <= minute && minute < ($0.end ?? 0) && !$0.done && $0.kind != "fixed" }
    }

    /// 在 minute 之后开始的、还没做完的
    public func upcoming(after minute: Int, limit: Int = 4) -> [WItem] {
        Array(items.filter { ($0.start ?? 0) > minute && !$0.done }.prefix(limit))
    }

    public static func placeholder(now: Date = Date()) -> WidgetSnapshot {
        let cal = Calendar.current
        let wd = ["日", "一", "二", "三", "四", "五", "六"][cal.component(.weekday, from: now) - 1]
        func item(_ t: String, _ e: String, _ s: Int, _ en: Int, _ dot: UInt32, done: Bool = false) -> WItem {
            WItem(id: t, key: t, day: "", title: t, emoji: e, start: s, end: en, kind: "task", dot: dot, done: done, steps: nil, checkable: true)
        }
        return WidgetSnapshot(
            generatedAt: now, day: "", weekday: wd, dayNumber: cal.component(.day, from: now), month: cal.component(.month, from: now),
            items: [item("晨间练习", "🎤", 7 * 60, 7 * 60 + 40, 0x8C7BF3, done: true),
                    item("读书", "📖", 20 * 60, 21 * 60, 0x2F9C93),
                    item("复盘", "📝", 21 * 60 + 30, 22 * 60, 0xE5734A)],
            todo: [], running: nil, doing: nil, awakeStart: 7 * 60, awakeEnd: 23 * 60, week: [])
    }
}

public struct WItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    /// App 里这件事的 key（t:/a:/b: 开头）
    public var key: String
    public var day: String
    public var title: String
    public var emoji: String
    public var start: Int?
    public var end: Int?
    /// task / appt / fixed / life / grow
    public var kind: String
    /// 这件事的颜色（深一点的那种，画竖条和小圆点）
    public var dot: UInt32
    public var done: Bool
    /// 步骤进度，比如「1/3」
    public var steps: String?
    /// 能不能在小组件上直接打勾
    public var checkable: Bool

    public init(id: String, key: String, day: String, title: String, emoji: String, start: Int?, end: Int?,
                kind: String, dot: UInt32, done: Bool, steps: String?, checkable: Bool) {
        self.id = id
        self.key = key
        self.day = day
        self.title = title
        self.emoji = emoji
        self.start = start
        self.end = end
        self.kind = kind
        self.dot = dot
        self.done = done
        self.steps = steps
        self.checkable = checkable
    }
}

public struct WRunning: Codable, Sendable, Equatable, Hashable {
    public var key: String
    public var title: String
    public var emoji: String
    /// 已经扣掉暂停时间后的「开始时间」：now - 已计时长
    public var effectiveStart: Date
    public var plannedEnd: Date
    /// 暂停中：已计了多少秒（不再走）
    public var pausedSeconds: Int?

    public init(key: String, title: String, emoji: String, effectiveStart: Date, plannedEnd: Date, pausedSeconds: Int?) {
        self.key = key
        self.title = title
        self.emoji = emoji
        self.effectiveStart = effectiveStart
        self.plannedEnd = plannedEnd
        self.pausedSeconds = pausedSeconds
    }
}

public struct WDay: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { key }
    public var key: String
    public var weekday: String
    public var number: Int
    public var isToday: Bool
    public var blocks: [WBlock]

    public init(key: String, weekday: String, number: Int, isToday: Bool, blocks: [WBlock]) {
        self.key = key
        self.weekday = weekday
        self.number = number
        self.isToday = isToday
        self.blocks = blocks
    }
}

public struct WBlock: Codable, Sendable, Equatable, Hashable {
    public var start: Int
    public var end: Int
    public var dot: UInt32
    public var title: String
    public var soft: Bool

    public init(start: Int, end: Int, dot: UInt32, title: String, soft: Bool) {
        self.start = start
        self.end = end
        self.dot = dot
        self.title = title
        self.soft = soft
    }
}

/// 在小组件或锁屏卡片上点的操作，先记下来，回到 App 时照做
public struct PendingAction: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case done
        case finishFocus
    }
    public var kind: Kind
    public var key: String
    public var day: String
    public var at: Date

    public init(kind: Kind, key: String, day: String, at: Date = Date()) {
        self.kind = kind
        self.key = key
        self.day = day
        self.at = at
    }
}

public extension WItem {
    /// 「7:00–7:40」
    var timeText: String {
        guard let s = start else { return "" }
        guard let e = end, e > s else { return WTime.hm(s) }
        return WTime.hm(s) + "–" + WTime.hm(e)
    }
}

public enum WTime {
    public static func hm(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }
    public static func minute(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    public static func date(minute m: Int, on day: Date) -> Date {
        Calendar.current.date(byAdding: .minute, value: m, to: Calendar.current.startOfDay(for: day)) ?? day
    }
}
