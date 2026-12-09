import Foundation

/// 一条自动排期建议：把任务放进某一天的某段空闲时间。
public struct ScheduleProposal: Sendable, Hashable, Identifiable {
    public var id: UUID { taskID }
    public var taskID: UUID
    public var day: LocalDate
    public var startsAt: Date
    public var endsAt: Date

    public init(taskID: UUID, day: LocalDate, startsAt: Date, endsAt: Date) {
        self.taskID = taskID
        self.day = day
        self.startsAt = startsAt
        self.endsAt = endsAt
    }
}

public enum UnscheduledReason: String, Sendable, Hashable {
    /// 截止日之前没有足够长的空闲时间。
    case noRoomBeforeDue
}

public struct UnscheduledTask: Sendable, Hashable {
    public var taskID: UUID
    public var reason: UnscheduledReason

    public init(taskID: UUID, reason: UnscheduledReason) {
        self.taskID = taskID
        self.reason = reason
    }
}

public struct ScheduleResult: Sendable, Hashable {
    public var proposals: [ScheduleProposal]
    public var unscheduled: [UnscheduledTask]

    public init(proposals: [ScheduleProposal], unscheduled: [UnscheduledTask]) {
        self.proposals = proposals
        self.unscheduled = unscheduled
    }
}

/// 按截止日自动排期（纯逻辑，不写数据，只给出建议；应用与撤销由界面层按 AI 授权策略处理）。
///
/// 规则：
/// - 只排「有截止日、未完成、不是委派给别人」的任务；没写时长的按 `defaultMinutes`。
/// - 截止日越近越先排；同一天截止的，时长长的先排。
/// - 每个任务放进从 `from` 起、不晚于截止日（含当天）的第一段够长的空闲时间，整块放，不拆开。
/// - 放过的时间会从空闲里扣掉，不会重叠。
/// - 已经过了截止日的任务从 `from` 当天起排，仍然尽量排进去。
public enum DeadlineScheduler {
    public static func schedule(
        tasks: [TaskItem],
        freeByDay: [LocalDate: [FreeInterval]],
        from: LocalDate,
        defaultMinutes: Int = 30
    ) -> ScheduleResult {
        let candidates = tasks
            .filter { $0.completedAt == nil && $0.delegatedToID == nil && $0.dueOn != nil && $0.list != .done }
            .sorted { a, b in
                let da = a.dueOn!, db = b.dueOn!
                if da != db { return da < db }
                let ma = a.estimateMinutes ?? defaultMinutes
                let mb = b.estimateMinutes ?? defaultMinutes
                if ma != mb { return ma > mb }
                return a.id.uuidString < b.id.uuidString
            }

        var remaining: [LocalDate: [FreeInterval]] = freeByDay.mapValues {
            $0.sorted { $0.startsAt < $1.startsAt }
        }
        let days = remaining.keys.sorted()

        var proposals: [ScheduleProposal] = []
        var unscheduled: [UnscheduledTask] = []

        for task in candidates {
            let due = task.dueOn!
            let minutes = max(1, task.estimateMinutes ?? defaultMinutes)
            let length = TimeInterval(minutes * 60)
            var placed = false

            for day in days where day >= from && (day <= due || due < from && day == from) {
                guard var intervals = remaining[day] else { continue }
                if let index = intervals.firstIndex(where: { $0.endsAt.timeIntervalSince($0.startsAt) >= length }) {
                    let slot = intervals[index]
                    let end = slot.startsAt.addingTimeInterval(length)
                    proposals.append(ScheduleProposal(taskID: task.id, day: day, startsAt: slot.startsAt, endsAt: end))
                    if end < slot.endsAt {
                        intervals[index] = FreeInterval(startsAt: end, endsAt: slot.endsAt)
                    } else {
                        intervals.remove(at: index)
                    }
                    remaining[day] = intervals
                    placed = true
                    break
                }
            }
            if !placed {
                unscheduled.append(UnscheduledTask(taskID: task.id, reason: .noRoomBeforeDue))
            }
        }
        return ScheduleResult(proposals: proposals, unscheduled: unscheduled)
    }
}

/// 目标自动分配时间（纯逻辑）：把一周的空闲分钟按各目标权重分配。
public enum GoalTimeAllocator {
    public struct Share: Sendable, Hashable {
        public var goalID: UUID
        public var minutes: Int

        public init(goalID: UUID, minutes: Int) {
            self.goalID = goalID
            self.minutes = minutes
        }
    }

    /// - Parameters:
    ///   - weights: 目标 id 与权重（≤0 的忽略）。
    ///   - totalMinutes: 可分配的总分钟数。
    ///   - step: 分配粒度（默认 15 分钟）；总数按粒度向下取整，剩余的留作机动，不强行分完。
    /// 余数按权重大的先多给一个粒度，结果稳定可复现。
    public static func allocate(
        weights: [(goalID: UUID, weight: Double)],
        totalMinutes: Int,
        step: Int = 15
    ) -> [Share] {
        let valid = weights.filter { $0.weight > 0 }
        guard !valid.isEmpty, totalMinutes >= step, step > 0 else { return [] }
        let units = totalMinutes / step
        let sum = valid.reduce(0.0) { $0 + $1.weight }

        var base = valid.map { Int((Double(units) * $0.weight / sum).rounded(.down)) }
        var left = units - base.reduce(0, +)
        let order = valid.indices.sorted {
            if valid[$0].weight != valid[$1].weight { return valid[$0].weight > valid[$1].weight }
            return valid[$0].goalID.uuidString < valid[$1].goalID.uuidString
        }
        var i = 0
        while left > 0 {
            base[order[i % order.count]] += 1
            left -= 1
            i += 1
        }
        return valid.indices.map { Share(goalID: valid[$0].goalID, minutes: base[$0] * step) }
    }
}
