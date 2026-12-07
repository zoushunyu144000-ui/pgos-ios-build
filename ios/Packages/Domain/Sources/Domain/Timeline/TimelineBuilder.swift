import Foundation

/// 时间线上的一项。
public struct TimelineEntry: Sendable, Hashable, Identifiable {
    public enum Origin: String, Sendable, Hashable {
        /// 由周模板展开得到（还没有落库成 TimeBlock；block.id 复用模板块 id）。
        case template
        /// 当天对模板块的例外（isException == true）。
        case exception
        /// 数据库里已有的当天块（弹性块、自由块、当天新建的块等）。
        case stored
    }

    public var block: TimeBlock
    public var origin: Origin

    public var id: UUID { block.id }

    public init(block: TimeBlock, origin: Origin) {
        self.block = block
        self.origin = origin
    }
}

/// 一段空闲区间，用作「自由时间候选」。
public struct FreeInterval: Sendable, Hashable {
    public var startsAt: Date
    public var endsAt: Date

    public init(startsAt: Date, endsAt: Date) {
        self.startsAt = startsAt
        self.endsAt = endsAt
    }

    /// 整分钟数（向下取整）。
    public var minutes: Int {
        Int(endsAt.timeIntervalSince(startsAt).rounded()) / 60
    }
}

/// 一组互相重叠（含传递重叠）的块，界面上并排显示。
public struct ConflictGroup: Sendable, Hashable {
    /// 按开始时间排序的块 id。
    public var entryIDs: [UUID]

    public init(entryIDs: [UUID]) {
        self.entryIDs = entryIDs
    }
}

public struct DayTimeline: Sendable, Hashable {
    public var day: LocalDate
    /// 按开始时间、结束时间、标题排序。
    public var entries: [TimelineEntry]
    /// 只有 2 个及以上的块重叠才会出现。自由块（kind == .free）是留白，不参与冲突。
    public var conflicts: [ConflictGroup]
    /// 清醒时段内未被固定块/弹性块占用的空闲区间，按时间排序。
    public var freeIntervals: [FreeInterval]
    public var windowStart: Date
    public var windowEnd: Date

    public var totalFreeMinutes: Int {
        freeIntervals.reduce(0) { $0 + $1.minutes }
    }

    public init(
        day: LocalDate, entries: [TimelineEntry], conflicts: [ConflictGroup],
        freeIntervals: [FreeInterval], windowStart: Date, windowEnd: Date
    ) {
        self.day = day
        self.entries = entries
        self.conflicts = conflicts
        self.freeIntervals = freeIntervals
        self.windowStart = windowStart
        self.windowEnd = windowEnd
    }
}

/// 把固定周模板展开成某一天的完整时间线。
///
/// 规则：
/// - 模板块按 ISO 星期（1 = 周一）匹配当天；展开为「当天墙上时间 + 时长」。
///   开始时刻按当地墙上时间换算，时长按真实经过的分钟计算，所以夏令时切换日也不会出错。
/// - 当天已有同 `templateBlockID` 的块（例外块）时，用它覆盖模板块。
/// - 当天已有的其它块（弹性块、自由块、当天新建的块）原样放入。
/// - 自由块（kind == .free）是明确留白：不占用时间，也不参与冲突。
/// - 空闲区间 = 清醒时段（默认 07:00–23:00）减去固定块和弹性块；短于 `minimumFreeMinutes` 的间隙丢弃。
/// - 块归属于它开始的那一天；前一天跨午夜延伸进来的部分不在这里展开（调用方需要时自行传入当天的块）。
public struct TimelineBuilder: Sendable {
    public var timeZone: TimeZone
    public var wakeStart: TimeOfDay
    public var wakeEnd: TimeOfDay
    public var minimumFreeMinutes: Int

    public init(
        timeZone: TimeZone,
        wakeStart: TimeOfDay = TimeOfDay(hour: 7),
        wakeEnd: TimeOfDay = TimeOfDay(hour: 23),
        minimumFreeMinutes: Int = 5
    ) {
        self.timeZone = timeZone
        self.wakeStart = wakeStart
        self.wakeEnd = wakeEnd
        self.minimumFreeMinutes = minimumFreeMinutes
    }

    public func build(
        day: LocalDate,
        template: WeekTemplate?,
        templateBlocks: [TemplateBlock],
        existingBlocks: [TimeBlock]
    ) -> DayTimeline {
        let clock = DayClock(timeZone: timeZone)
        let sameDay = existingBlocks.filter { $0.day == day }

        var overridden = Set<UUID>()
        for block in sameDay {
            if let tid = block.templateBlockID { overridden.insert(tid) }
        }

        var entries: [TimelineEntry] = []

        if let template {
            for tb in templateBlocks
            where tb.templateID == template.id && tb.weekday == day.isoWeekday && !overridden.contains(tb.id) {
                let start = clock.date(on: day, minutes: tb.startTime.minutesSinceMidnight)
                let end = start.addingTimeInterval(TimeInterval(tb.minutes) * 60)
                let block = TimeBlock(
                    id: tb.id, day: day, startsAt: start, endsAt: end, kind: tb.kind,
                    title: tb.title, templateBlockID: tb.id, isException: false,
                    taskID: nil, goalID: tb.goalID, practiceID: tb.practiceID, colorToken: tb.colorToken)
                entries.append(TimelineEntry(block: block, origin: .template))
            }
        }

        for block in sameDay {
            let origin: TimelineEntry.Origin =
                (block.templateBlockID != nil && block.isException) ? .exception : .stored
            entries.append(TimelineEntry(block: block, origin: origin))
        }

        entries.sort(by: TimelineBuilder.entryOrder)

        // 冲突：只看占用时间的块（固定 + 弹性）
        let busy = entries.filter { $0.block.kind != .free }
        var groups: [[TimelineEntry]] = []
        var current: [TimelineEntry] = []
        var currentEnd: Date?
        for entry in busy {
            if let end = currentEnd, entry.block.startsAt < end {
                current.append(entry)
                if entry.block.endsAt > end { currentEnd = entry.block.endsAt }
            } else {
                if !current.isEmpty { groups.append(current) }
                current = [entry]
                currentEnd = entry.block.endsAt
            }
        }
        if !current.isEmpty { groups.append(current) }
        let conflicts = groups
            .filter { $0.count > 1 }
            .map { group in ConflictGroup(entryIDs: group.map { $0.id }) }

        // 空闲区间
        let windowStart = clock.date(on: day, minutes: wakeStart.minutesSinceMidnight)
        let windowEnd = clock.date(on: day, minutes: wakeEnd.minutesSinceMidnight)
        var free: [FreeInterval] = []
        if windowEnd > windowStart {
            var cursor = windowStart
            for entry in busy {  // 已按开始时间排序
                let s = max(entry.block.startsAt, windowStart)
                let e = min(entry.block.endsAt, windowEnd)
                if e <= s { continue }
                if s > cursor {
                    free.append(FreeInterval(startsAt: cursor, endsAt: s))
                }
                if e > cursor { cursor = e }
            }
            if cursor < windowEnd {
                free.append(FreeInterval(startsAt: cursor, endsAt: windowEnd))
            }
            free = free.filter { $0.minutes >= minimumFreeMinutes }
        }

        return DayTimeline(
            day: day, entries: entries, conflicts: conflicts, freeIntervals: free,
            windowStart: windowStart, windowEnd: windowEnd)
    }

    private static func entryOrder(_ a: TimelineEntry, _ b: TimelineEntry) -> Bool {
        if a.block.startsAt != b.block.startsAt { return a.block.startsAt < b.block.startsAt }
        if a.block.endsAt != b.block.endsAt { return a.block.endsAt < b.block.endsAt }
        if a.block.title != b.block.title { return a.block.title < b.block.title }
        return a.block.id.uuidString < b.block.id.uuidString
    }
}
