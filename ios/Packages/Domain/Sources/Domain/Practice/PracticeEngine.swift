import Foundation

public enum PracticeStartDecision: Sendable, Hashable {
    case allowed
    /// 同时进行中的阶段数已达上限；conflictingPracticeIDs 是时间上有重叠的进行中阶段。
    case blocked(limit: Int, conflictingPracticeIDs: [UUID])
}

public enum UnplacedReason: String, Sendable, Hashable {
    /// 没有任何空闲区间放得下这条每日实践。
    case noFreeSlot
    /// 每日实践的时长不合法（<= 0）。
    case invalidDuration
}

public struct UnplacedRoutine: Sendable, Hashable {
    public var routine: PracticeRoutine
    public var reason: UnplacedReason

    public init(routine: PracticeRoutine, reason: UnplacedReason) {
        self.routine = routine
        self.reason = reason
    }
}

/// 每日实践生成时间块草稿的结果。草稿只是建议，不会改动原时间线。
public struct RoutinePlacement: Sendable, Hashable {
    /// 生成的弹性时间块草稿（kind == .flexible）。
    public var placed: [TimeBlock]
    /// 今天需要做但没排上的实践。
    public var unplaced: [UnplacedRoutine]

    public init(placed: [TimeBlock], unplaced: [UnplacedRoutine]) {
        self.placed = placed
        self.unplaced = unplaced
    }
}

public struct PracticeProgress: Sendable, Hashable {
    /// 截至 asOf（默认阶段结束日）按每日实践计划应做的次数。
    public var plannedCount: Int
    /// 整个阶段计划的总次数。
    public var totalPlannedCount: Int
    /// 已完成次数（见 `PracticeEngine.progress` 的口径说明）。
    public var completedCount: Int
    /// completedCount / plannedCount，plannedCount 为 0 时是 0。
    public var completionRate: Double
    /// 投入分钟（来自已结束的 TimeEntry）。
    public var investedMinutes: Int

    public init(
        plannedCount: Int, totalPlannedCount: Int, completedCount: Int,
        completionRate: Double, investedMinutes: Int
    ) {
        self.plannedCount = plannedCount
        self.totalPlannedCount = totalPlannedCount
        self.completedCount = completedCount
        self.completionRate = completionRate
        self.investedMinutes = investedMinutes
    }
}

public struct PracticeEngine: Sendable {
    public static let defaultMaxConcurrent = 1
    public static let maxAllowedConcurrent = 2

    public var timeZone: TimeZone
    /// 同时进行中的阶段数上限；设置值会被限制在 1...2。
    public var maxConcurrentPractices: Int {
        didSet { maxConcurrentPractices = PracticeEngine.clamp(maxConcurrentPractices) }
    }

    public init(timeZone: TimeZone, maxConcurrentPractices: Int = PracticeEngine.defaultMaxConcurrent) {
        self.timeZone = timeZone
        self.maxConcurrentPractices = PracticeEngine.clamp(maxConcurrentPractices)
    }

    private static func clamp(_ value: Int) -> Int {
        min(max(value, 1), maxAllowedConcurrent)
    }

    // MARK: 同时进行的阶段数

    /// 判断能否开始 / 启用 `candidate`。
    /// 只统计状态为 active 且时间范围与候选阶段有重叠的阶段；
    /// 在候选阶段的整个时间范围内，任何一天同时进行的其它阶段数达到上限就拒绝。
    /// 候选阶段自己不是 active（已完成/放弃）时直接允许。
    public func canStart(_ candidate: Practice, among existing: [Practice]) -> PracticeStartDecision {
        guard candidate.status == .active else { return .allowed }

        let overlapping = existing.filter { other in
            other.id != candidate.id
                && other.status == .active
                && other.startsOn <= candidate.endsOn
                && candidate.startsOn <= other.endsOn
        }
        if overlapping.isEmpty { return .allowed }

        // 最大并发出现在候选阶段开始日，或某个已有阶段的开始日。
        var checkpoints = [candidate.startsOn]
        for other in overlapping where other.startsOn > candidate.startsOn {
            checkpoints.append(other.startsOn)
        }
        var maxCover = 0
        for point in checkpoints {
            let cover = overlapping.filter { $0.startsOn <= point && point <= $0.endsOn }.count
            maxCover = max(maxCover, cover)
        }

        if maxCover >= maxConcurrentPractices {
            let ids = overlapping.map { $0.id }.sorted { $0.uuidString < $1.uuidString }
            return .blocked(limit: maxConcurrentPractices, conflictingPracticeIDs: ids)
        }
        return .allowed
    }

    // MARK: 每日实践 → 时间块草稿

    /// 为 `timeline.day` 生成每日实践的弹性时间块草稿。
    /// - 只处理 weekdays 包含当天（ISO 星期）的实践。
    /// - 有 preferredStart 且 [preferredStart, +minutes] 完全落在某个空闲区间内才放在那里；
    ///   否则放进最早能容纳的空闲区间（从区间开头起）；都放不下就进 `unplaced`。
    /// - 按 preferredStart（有的在前）、标题排序依次放置，前面放好的会占用空闲区间，不会互相重叠。
    /// - 不检查当天是否已经生成过同一条实践，调用方负责避免重复生成。
    public func placeRoutines(
        _ routines: [PracticeRoutine],
        in timeline: DayTimeline,
        practices: [Practice] = [],
        makeID: () -> UUID = { UUID() }
    ) -> RoutinePlacement {
        let clock = DayClock(timeZone: timeZone)
        let day = timeline.day
        var goalByPractice: [UUID: UUID] = [:]
        for practice in practices {
            if let g = practice.goalID { goalByPractice[practice.id] = g }
        }

        let todays = routines
            .filter { $0.weekdays.contains(day.isoWeekday) }
            .sorted(by: PracticeEngine.routineOrder)

        var free = timeline.freeIntervals
        var placed: [TimeBlock] = []
        var unplaced: [UnplacedRoutine] = []

        for routine in todays {
            if routine.minutes <= 0 {
                unplaced.append(UnplacedRoutine(routine: routine, reason: .invalidDuration))
                continue
            }
            let length = TimeInterval(routine.minutes) * 60

            var chosenIndex: Int?
            var start = Date(timeIntervalSince1970: 0)

            if let preferred = routine.preferredStart {
                let s = clock.date(on: day, minutes: preferred.minutesSinceMidnight)
                let e = s.addingTimeInterval(length)
                if let i = free.firstIndex(where: { $0.startsAt <= s && e <= $0.endsAt }) {
                    chosenIndex = i
                    start = s
                }
            }
            if chosenIndex == nil,
               let i = free.firstIndex(where: { $0.endsAt.timeIntervalSince($0.startsAt) >= length }) {
                chosenIndex = i
                start = free[i].startsAt
            }
            guard let index = chosenIndex else {
                unplaced.append(UnplacedRoutine(routine: routine, reason: .noFreeSlot))
                continue
            }

            let end = start.addingTimeInterval(length)
            let interval = free.remove(at: index)
            var pieces: [FreeInterval] = []
            if start > interval.startsAt {
                pieces.append(FreeInterval(startsAt: interval.startsAt, endsAt: start))
            }
            if end < interval.endsAt {
                pieces.append(FreeInterval(startsAt: end, endsAt: interval.endsAt))
            }
            free.insert(contentsOf: pieces, at: index)

            placed.append(TimeBlock(
                id: makeID(), day: day, startsAt: start, endsAt: end, kind: .flexible,
                title: routine.title, templateBlockID: nil, isException: false,
                taskID: nil, goalID: goalByPractice[routine.practiceID],
                practiceID: routine.practiceID, colorToken: nil))
        }

        return RoutinePlacement(placed: placed, unplaced: unplaced)
    }

    private static func routineOrder(_ a: PracticeRoutine, _ b: PracticeRoutine) -> Bool {
        switch (a.preferredStart, b.preferredStart) {
        case let (x?, y?):
            if x != y { return x < y }
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            break
        }
        if a.title != b.title { return a.title < b.title }
        return a.id.uuidString < b.id.uuidString
    }

    // MARK: 阶段进度

    /// 计算阶段进度。
    ///
    /// 口径：
    /// - 计划次数：阶段内每一天，每条属于该阶段、weekdays 含当天的每日实践算 1 次。
    ///   `asOf` 不为空时，plannedCount 只统计到该日（含），totalPlannedCount 仍是整个阶段。
    /// - 已完成次数：每一天里，该阶段的「有效计时场次」数与当天计划次数取较小值，再累加（截至 asOf）。
    ///   有效计时 = 已结束且时长 > 0、能追溯到该阶段（时间块或任务的 practiceID）的 TimeEntry；
    ///   同一时间块（或同一任务）的多条计时算同一场。
    /// - 投入分钟：阶段时间范围内所有有效计时的总时长（整分钟，向下取整）。
    public func progress(
        for practice: Practice,
        routines: [PracticeRoutine],
        blocks: [TimeBlock],
        tasks: [TaskItem],
        entries: [TimeEntry],
        asOf: LocalDate? = nil
    ) -> PracticeProgress {
        let clock = DayClock(timeZone: timeZone)
        let own = routines.filter { $0.practiceID == practice.id }
        let cutoff = min(asOf ?? practice.endsOn, practice.endsOn)

        var scheduledByDay: [LocalDate: Int] = [:]
        var total = 0
        var planned = 0
        for day in LocalDate.days(from: practice.startsOn, to: practice.endsOn) {
            let n = own.filter { $0.weekdays.contains(day.isoWeekday) }.count
            if n == 0 { continue }
            scheduledByDay[day] = n
            total += n
            if day <= cutoff { planned += n }
        }

        let resolver = EntryResolver(blocks: blocks, tasks: tasks)
        var sessionsByDay: [LocalDate: Set<String>] = [:]
        var seconds = 0
        for entry in entries {
            guard let secs = entry.closedSeconds,
                  resolver.practiceID(for: entry) == practice.id else { continue }
            let day = clock.localDate(of: entry.startedAt)
            if day < practice.startsOn || day > practice.endsOn { continue }
            seconds += secs

            let key: String
            if let b = entry.timeBlockID {
                key = "b:" + b.uuidString
            } else if let t = entry.taskID {
                key = "t:" + t.uuidString
            } else {
                key = "e:" + entry.id.uuidString
            }
            sessionsByDay[day, default: []].insert(key)
        }

        var completed = 0
        for (day, sessions) in sessionsByDay where day <= cutoff {
            completed += min(scheduledByDay[day] ?? 0, sessions.count)
        }

        let rate = planned > 0 ? Double(completed) / Double(planned) : 0
        return PracticeProgress(
            plannedCount: planned, totalPlannedCount: total, completedCount: completed,
            completionRate: rate, investedMinutes: seconds / 60)
    }
}
