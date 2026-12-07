import Foundation

public struct BlockDeviation: Sendable, Hashable, Identifiable {
    public var blockID: UUID
    public var title: String
    public var goalID: UUID?
    public var plannedMinutes: Int
    public var actualMinutes: Int

    public var id: UUID { blockID }
    /// 实际 − 计划，负数表示没做满。
    public var deltaMinutes: Int { actualMinutes - plannedMinutes }

    public init(blockID: UUID, title: String, goalID: UUID?, plannedMinutes: Int, actualMinutes: Int) {
        self.blockID = blockID
        self.title = title
        self.goalID = goalID
        self.plannedMinutes = plannedMinutes
        self.actualMinutes = actualMinutes
    }
}

public struct GoalDeviation: Sendable, Hashable {
    /// nil 表示「未关联目标」。
    public var goalID: UUID?
    public var plannedMinutes: Int
    public var actualMinutes: Int

    public init(goalID: UUID?, plannedMinutes: Int, actualMinutes: Int) {
        self.goalID = goalID
        self.plannedMinutes = plannedMinutes
        self.actualMinutes = actualMinutes
    }
}

/// 没有对应计划块、但实际发生了的计时。
public struct UnplannedEntry: Sendable, Hashable, Identifiable {
    public var entryID: UUID
    public var taskID: UUID?
    public var startedAt: Date
    public var minutes: Int
    public var goalID: UUID?

    public var id: UUID { entryID }

    public init(entryID: UUID, taskID: UUID?, startedAt: Date, minutes: Int, goalID: UUID?) {
        self.entryID = entryID
        self.taskID = taskID
        self.startedAt = startedAt
        self.minutes = minutes
        self.goalID = goalID
    }
}

public struct DeviationReport: Sendable, Hashable {
    public var from: LocalDate
    public var to: LocalDate
    /// 按开始时间排序的每个计划块的计划 vs 实际。
    public var blocks: [BlockDeviation]
    public var plannedMinutes: Int
    /// 落在计划块上的实际分钟（不含未计划时间）。
    public var actualMinutesOnPlannedBlocks: Int
    /// 计划完成率 = Σ min(实际, 计划) ÷ Σ 计划；没有计划时为 0。多做的时间不会抵消别的块没做的。
    public var completionRate: Double
    /// 按目标汇总，按「计划 + 实际」从大到小，未关联目标排最后。
    public var byGoal: [GoalDeviation]
    /// 被推迟最多的任务（未完成、deferredCount > 0），最多 5 个。
    public var mostDeferredTasks: [TaskItem]
    public var unplanned: [UnplannedEntry]
    public var unplannedMinutes: Int

    public init(
        from: LocalDate, to: LocalDate, blocks: [BlockDeviation], plannedMinutes: Int,
        actualMinutesOnPlannedBlocks: Int, completionRate: Double, byGoal: [GoalDeviation],
        mostDeferredTasks: [TaskItem], unplanned: [UnplannedEntry], unplannedMinutes: Int
    ) {
        self.from = from
        self.to = to
        self.blocks = blocks
        self.plannedMinutes = plannedMinutes
        self.actualMinutesOnPlannedBlocks = actualMinutesOnPlannedBlocks
        self.completionRate = completionRate
        self.byGoal = byGoal
        self.mostDeferredTasks = mostDeferredTasks
        self.unplanned = unplanned
        self.unplannedMinutes = unplannedMinutes
    }
}

/// 执行偏差分析：计划（时间块）vs 实际（TimeEntry）。
///
/// 口径：
/// - 计划块 = day 落在 [from, to] 内、kind 不是 free 的时间块（自由块是留白，不算计划）。
/// - 计时按开始时刻的当地日期归入时间段；未结束（endedAt 为空）或时长 ≤ 0 的计时忽略。
/// - 一条计时只归一处：
///   1. 挂了 timeBlockID 且该块是计划块 → 算进这个块（即使同时也挂了任务，也只算一次）；
///   2. 挂了 timeBlockID 但该块不是计划块（自由块或不在范围内）→ 未计划；
///   3. 只挂了任务 → 算进当天挂着同一任务的第一个计划块（优先选与计时有重叠的块）；找不到 → 未计划；
///   4. 什么都没挂 → 未计划。
/// - 分钟数一律向下取整；总数由各块取整后的分钟相加，保证和明细对得上。
public struct DeviationAnalyzer: Sendable {
    public var timeZone: TimeZone
    public var topDeferredLimit: Int

    public init(timeZone: TimeZone, topDeferredLimit: Int = 5) {
        self.timeZone = timeZone
        self.topDeferredLimit = topDeferredLimit
    }

    public func analyze(
        from: LocalDate, to: LocalDate,
        blocks: [TimeBlock], entries: [TimeEntry], tasks: [TaskItem]
    ) -> DeviationReport {
        let clock = DayClock(timeZone: timeZone)
        let resolver = EntryResolver(blocks: blocks, tasks: tasks)

        let planned = blocks
            .filter { $0.kind != .free && $0.day >= from && $0.day <= to }
            .sorted { a, b in
                if a.startsAt != b.startsAt { return a.startsAt < b.startsAt }
                return a.id.uuidString < b.id.uuidString
            }
        var plannedByID: [UUID: TimeBlock] = [:]
        for block in planned where plannedByID[block.id] == nil { plannedByID[block.id] = block }

        // (日期, 任务) → 当天挂着该任务的计划块（已按开始时间排序）
        var blocksByDayTask: [String: [TimeBlock]] = [:]
        for block in planned {
            if let taskID = block.taskID {
                blocksByDayTask[DeviationAnalyzer.key(block.day, taskID), default: []].append(block)
            }
        }

        let orderedEntries = entries.sorted { a, b in
            if a.startedAt != b.startedAt { return a.startedAt < b.startedAt }
            return a.id.uuidString < b.id.uuidString
        }

        var actualSeconds: [UUID: Int] = [:]
        var unplannedEntries: [UnplannedEntry] = []

        for entry in orderedEntries {
            guard let secs = entry.closedSeconds else { continue }
            let day = clock.localDate(of: entry.startedAt)
            if day < from || day > to { continue }

            var matched: TimeBlock?
            if let blockID = entry.timeBlockID {
                matched = plannedByID[blockID]
            } else if let taskID = entry.taskID,
                      let candidates = blocksByDayTask[DeviationAnalyzer.key(day, taskID)] {
                let end = entry.endedAt ?? entry.startedAt
                matched = candidates.first { $0.startsAt < end && entry.startedAt < $0.endsAt } ?? candidates.first
            }

            if let block = matched {
                actualSeconds[block.id, default: 0] += secs
            } else {
                unplannedEntries.append(UnplannedEntry(
                    entryID: entry.id, taskID: entry.taskID, startedAt: entry.startedAt,
                    minutes: secs / 60, goalID: resolver.goalID(for: entry)))
            }
        }

        // 每个块
        var blockRows: [BlockDeviation] = []
        var plannedTotal = 0
        var actualTotal = 0
        var capped = 0
        var goalPlanned: [UUID?: Int] = [:]
        var goalActual: [UUID?: Int] = [:]

        for block in planned {
            let p = block.durationMinutes
            let a = (actualSeconds[block.id] ?? 0) / 60
            let goal = block.goalID ?? resolver.task(block.taskID)?.goalID
            blockRows.append(BlockDeviation(
                blockID: block.id, title: block.title, goalID: goal, plannedMinutes: p, actualMinutes: a))
            plannedTotal += p
            actualTotal += a
            capped += min(a, p)
            goalPlanned[goal, default: 0] += p
            goalActual[goal, default: 0] += a
        }
        for entry in unplannedEntries {
            goalActual[entry.goalID, default: 0] += entry.minutes
        }

        var goalKeys = Set<UUID?>()
        for key in goalPlanned.keys { goalKeys.insert(key) }
        for key in goalActual.keys { goalKeys.insert(key) }
        var byGoal: [GoalDeviation] = goalKeys.map { key in
            GoalDeviation(goalID: key, plannedMinutes: goalPlanned[key] ?? 0, actualMinutes: goalActual[key] ?? 0)
        }
        byGoal.sort { a, b in
            switch (a.goalID, b.goalID) {
            case (nil, nil): return false
            case (nil, _?): return false
            case (_?, nil): return true
            case let (x?, y?):
                let sa = a.plannedMinutes + a.actualMinutes
                let sb = b.plannedMinutes + b.actualMinutes
                if sa != sb { return sa > sb }
                return x.uuidString < y.uuidString
            }
        }

        let deferred = tasks
            .filter { $0.deferredCount > 0 && $0.list != .done && $0.completedAt == nil }
            .sorted { a, b in
                if a.deferredCount != b.deferredCount { return a.deferredCount > b.deferredCount }
                if a.title != b.title { return a.title < b.title }
                return a.id.uuidString < b.id.uuidString
            }

        return DeviationReport(
            from: from, to: to, blocks: blockRows, plannedMinutes: plannedTotal,
            actualMinutesOnPlannedBlocks: actualTotal,
            completionRate: plannedTotal > 0 ? Double(capped) / Double(plannedTotal) : 0,
            byGoal: byGoal,
            mostDeferredTasks: Array(deferred.prefix(max(topDeferredLimit, 0))),
            unplanned: unplannedEntries,
            unplannedMinutes: unplannedEntries.reduce(0) { $0 + $1.minutes })
    }

    private static func key(_ day: LocalDate, _ taskID: UUID) -> String {
        day.description + "|" + taskID.uuidString
    }
}
