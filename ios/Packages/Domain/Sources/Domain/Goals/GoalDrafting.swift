import Foundation

/// 目标草稿：只是一份建议，不修改任何已有数据；用户确认后再用 `makeGoal` 变成真正的目标。
public struct GoalDraft: Sendable, Hashable {
    public var horizon: GoalHorizon
    public var parentID: UUID
    public var directionID: UUID?
    public var title: String
    public var startsOn: LocalDate
    public var endsOn: LocalDate

    public init(
        horizon: GoalHorizon, parentID: UUID, directionID: UUID?,
        title: String, startsOn: LocalDate, endsOn: LocalDate
    ) {
        self.horizon = horizon
        self.parentID = parentID
        self.directionID = directionID
        self.title = title
        self.startsOn = startsOn
        self.endsOn = endsOn
    }

    public func makeGoal(id: UUID = UUID()) -> Goal {
        Goal(
            id: id, directionID: directionID, parentID: parentID, horizon: horizon,
            title: title, startsOn: startsOn, endsOn: endsOn)
    }
}

public enum GoalDrafting {
    /// 年度目标 → 月度目标草稿。
    /// 从年目标开始日所在的月份起，最多 12 个月；每个月的范围裁剪到年目标范围内。
    /// 自然年目标（1/1–12/31）正好得到 12 个月。非年目标或日期范围非法返回空数组。
    public static func monthlyDrafts(from yearGoal: Goal) -> [GoalDraft] {
        guard yearGoal.horizon == .year, yearGoal.endsOn >= yearGoal.startsOn else { return [] }
        var drafts: [GoalDraft] = []
        var monthStart = yearGoal.startsOn.firstOfMonth
        for _ in 0..<12 {
            if monthStart > yearGoal.endsOn { break }
            let start = max(monthStart, yearGoal.startsOn)
            let end = min(monthStart.lastOfMonth, yearGoal.endsOn)
            drafts.append(GoalDraft(
                horizon: .month, parentID: yearGoal.id, directionID: yearGoal.directionID,
                title: "\(yearGoal.title)（\(monthStart.month)月）", startsOn: start, endsOn: end))
            monthStart = monthStart.firstOfNextMonth
        }
        return drafts
    }

    /// 月度目标 → 每周目标草稿。
    /// 周从周一到周日；月初、月末的不完整周裁剪到月目标范围内。非月目标或日期范围非法返回空数组。
    public static func weeklyDrafts(from monthGoal: Goal) -> [GoalDraft] {
        guard monthGoal.horizon == .month, monthGoal.endsOn >= monthGoal.startsOn else { return [] }
        var drafts: [GoalDraft] = []
        var weekStart = monthGoal.startsOn.startOfISOWeek
        var index = 1
        while weekStart <= monthGoal.endsOn {
            let start = max(weekStart, monthGoal.startsOn)
            let end = min(weekStart.adding(days: 6), monthGoal.endsOn)
            drafts.append(GoalDraft(
                horizon: .week, parentID: monthGoal.id, directionID: monthGoal.directionID,
                title: "\(monthGoal.title)（第\(index)周）", startsOn: start, endsOn: end))
            weekStart = weekStart.adding(days: 7)
            index += 1
        }
        return drafts
    }
}
