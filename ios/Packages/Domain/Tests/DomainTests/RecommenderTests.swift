import Foundation
import Testing
@testable import Domain

private let today = ld(2027, 3, 22)

private func ctx(
    free: Int = 60, energy: EnergyLevel = .medium, context: String? = nil,
    goals: [UUID: Int] = [:]
) -> FreeTimeContext {
    FreeTimeContext(freeMinutes: free, energy: energy, context: context, today: today, goalPriority: goals)
}

private func nextTask(
    _ n: Int, _ title: String = "任务", estimate: Int? = 30, energy: EnergyLevel? = nil,
    context: String? = nil, due: LocalDate? = nil, deferred: Int = 0, goal: UUID? = nil
) -> TaskItem {
    TaskItem(
        id: id(n), title: title, list: .next, goalID: goal, context: context,
        estimateMinutes: estimate, energy: energy, dueOn: due, deferredCount: deferred)
}

private func score(of task: TaskItem, _ c: FreeTimeContext) -> Int? {
    FreeTimeRecommender.recommend(tasks: [task], context: c).first?.score
}

@Suite("空闲推荐 FreeTimeRecommender")
struct RecommenderTests {
    @Test func onlyNextListAndUnfinishedTasksAreCandidates() {
        let tasks = [
            nextTask(1, "下一步"),
            TaskItem(id: id(2), title: "收集箱", list: .inbox, estimateMinutes: 10),
            TaskItem(id: id(3), title: "等待", list: .waiting, estimateMinutes: 10),
            TaskItem(id: id(4), title: "暂缓", list: .someday, estimateMinutes: 10),
            TaskItem(id: id(5), title: "已完成", list: .next, estimateMinutes: 10, completedAt: utcDate(2027, 3, 1)),
            TaskItem(id: id(6), title: "done 清单", list: .done, estimateMinutes: 10),
        ]
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        #expect(result.map { $0.task.id } == [id(1)])
    }

    @Test func tasksLongerThanFreeTimeAreExcluded() {
        let tasks = [nextTask(1, "刚好", estimate: 60), nextTask(2, "太长", estimate: 61)]
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx(free: 60))
        #expect(result.map { $0.task.id } == [id(1)])
    }

    @Test func missingEstimateIsTreatedAs30Minutes() {
        let task = nextTask(1, estimate: nil)
        #expect(FreeTimeRecommender.recommend(tasks: [task], context: ctx(free: 29)).isEmpty)
        let ok = FreeTimeRecommender.recommend(tasks: [task], context: ctx(free: 30))
        #expect(ok.count == 1)
        #expect(ok[0].reasons.contains { $0.contains("按30分钟估算") })
    }

    @Test func zeroOrNegativeFreeTimeGivesNothing() {
        #expect(FreeTimeRecommender.recommend(tasks: [nextTask(1)], context: ctx(free: 0)).isEmpty)
        #expect(FreeTimeRecommender.recommend(tasks: [nextTask(1)], context: ctx(free: -5)).isEmpty)
    }

    @Test func contextMismatchExcludesButMissingContextDoesNot() {
        let tasks = [
            nextTask(1, "在家", context: "家里"),
            nextTask(2, "在公司", context: "公司"),
            nextTask(3, "不限"),
        ]
        let atHome = FreeTimeRecommender.recommend(tasks: tasks, context: ctx(context: "家里"))
        #expect(Set(atHome.map { $0.task.id }) == [id(1), id(3)])
        // 用户没给情境 → 不因情境排除
        let unknown = FreeTimeRecommender.recommend(tasks: tasks, context: ctx(context: nil))
        #expect(unknown.count == 3)
    }

    @Test func contextComparisonIgnoresCaseAndWhitespace() {
        let task = nextTask(1, context: " Office ")
        #expect(FreeTimeRecommender.recommend(tasks: [task], context: ctx(context: "office")).count == 1)
        #expect(FreeTimeRecommender.recommend(tasks: [task], context: ctx(context: "OFFICE ")).count == 1)
        #expect(FreeTimeRecommender.recommend(tasks: [task], context: ctx(context: "home")).isEmpty)
        // 只有空白的情境视为没写
        let blank = nextTask(2, context: "   ")
        #expect(FreeTimeRecommender.recommend(tasks: [blank], context: ctx(context: "home")).count == 1)
    }

    @Test func dueDateScoresAreExact() {
        // 预计 30、空闲 60 → fit = 5×30÷60 = 2
        let c = ctx()
        #expect(score(of: nextTask(1, due: ld(2027, 3, 20)), c) == 44)  // 逾期 2 天：40 + 2 + 2
        #expect(score(of: nextTask(1, due: ld(2027, 3, 22)), c) == 42)  // 今天：40 + 2
        #expect(score(of: nextTask(1, due: ld(2027, 3, 23)), c) == 37)  // 明天：35 + 2
        #expect(score(of: nextTask(1, due: ld(2027, 3, 25)), c) == 27)  // 3 天后：25 + 2
        #expect(score(of: nextTask(1, due: ld(2027, 3, 29)), c) == 7)  // 7 天后：5 + 2
        #expect(score(of: nextTask(1, due: ld(2027, 3, 30)), c) == 2)  // 8 天后：0 + 2
        #expect(score(of: nextTask(1), c) == 2)  // 无截止日
    }

    @Test func overdueBonusIsCappedAtFiveDays() {
        let c = ctx()
        #expect(score(of: nextTask(1, due: ld(2027, 3, 10)), c) == 47)  // 40 + 5 + 2
    }

    @Test func closerDueDateRanksHigher() {
        let tasks = [
            nextTask(1, "远", due: ld(2027, 3, 29)),
            nextTask(2, "近", due: ld(2027, 3, 23)),
            nextTask(3, "逾期", due: ld(2027, 3, 21)),
        ]
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        #expect(result.map { $0.task.id } == [id(3), id(2), id(1)])
    }

    @Test func deferralAddsPointsWithCap() {
        let c = ctx()
        #expect(score(of: nextTask(1, deferred: 3), c) == 2 + 12)
        #expect(score(of: nextTask(1, deferred: 5), c) == 2 + 20)
        #expect(score(of: nextTask(1, deferred: 99), c) == 2 + 20)
    }

    @Test func activeGoalAddsPointsByPriority() {
        let goal = id(900)
        #expect(score(of: nextTask(1, goal: goal), ctx(goals: [goal: 3])) == 2 + 20 + 12)
        #expect(score(of: nextTask(1, goal: goal), ctx(goals: [goal: 5])) == 2 + 40)
        #expect(score(of: nextTask(1, goal: goal), ctx(goals: [goal: 99])) == 2 + 40)  // 超出范围按 5
        #expect(score(of: nextTask(1, goal: goal), ctx(goals: [goal: -3])) == 2 + 20)  // 按 0
        // 目标不在活跃映射里 → 不加分
        #expect(score(of: nextTask(1, goal: goal), ctx(goals: [id(901): 5])) == 2)
    }

    @Test func highEnergyTaskIsPenalizedWhenEnergyIsLow() {
        let high = nextTask(1, energy: .high)
        #expect(score(of: high, ctx(energy: .low)) == 2 - 30)
        #expect(score(of: high, ctx(energy: .medium)) == 2 - 15)
        #expect(score(of: high, ctx(energy: .high)) == 2)
        let medium = nextTask(2, energy: .medium)
        #expect(score(of: medium, ctx(energy: .low)) == 2 - 15)
        #expect(score(of: medium, ctx(energy: .high)) == 2)
        // 低精力任务永远不扣分；没写精力也不扣
        #expect(score(of: nextTask(3, energy: .low), ctx(energy: .low)) == 2)
        #expect(score(of: nextTask(4), ctx(energy: .low)) == 2)
    }

    @Test func lowEnergyUserGetsEasyTaskFirstEvenIfSlightlyLessUrgent() {
        let tasks = [
            nextTask(1, "难", energy: .high, due: ld(2027, 3, 25)),  // 25 + 2 − 30 = −3
            nextTask(2, "易", energy: .low, due: ld(2027, 3, 29)),  // 5 + 2 = 7
        ]
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx(energy: .low))
        #expect(result.map { $0.task.id } == [id(2), id(1)])
    }

    @Test func fitScoreRewardsFillingTheSlot() {
        #expect(score(of: nextTask(1, estimate: 60), ctx(free: 60)) == 5)
        #expect(score(of: nextTask(1, estimate: 15), ctx(free: 60)) == 1)
        #expect(score(of: nextTask(1, estimate: 5), ctx(free: 60)) == 0)
    }

    @Test func returnsTopThreeByDefaultAndHonorsLimit() {
        let tasks = (1...6).map { nextTask($0, "任务\($0)", deferred: $0 - 1) }  // 推迟 0...5 次，越多越靠前
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        #expect(result.map { $0.task.id } == [id(6), id(5), id(4)])
        #expect(FreeTimeRecommender.recommend(tasks: tasks, context: ctx(), limit: 1).count == 1)
        #expect(FreeTimeRecommender.recommend(tasks: tasks, context: ctx(), limit: 0).isEmpty)
    }

    @Test func ties_AreBrokenByTitleThenID() {
        let tasks = [
            nextTask(3, "B"), nextTask(1, "A"), nextTask(2, "A"),
        ]
        let result = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        #expect(result.map { $0.task.id } == [id(1), id(2), id(3)])
    }

    @Test func resultsAreReproducibleRegardlessOfInputOrder() {
        let tasks = (1...8).map { nextTask($0, "任务\($0 % 3)", deferred: $0 % 2) }
        let a = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        let b = FreeTimeRecommender.recommend(tasks: Array(tasks.reversed()), context: ctx())
        let c = FreeTimeRecommender.recommend(tasks: tasks, context: ctx())
        #expect(a == b)
        #expect(a == c)
    }

    @Test func reasonsAreChinesePhrases() {
        let goal = id(900)
        let task = nextTask(
            1, estimate: 30, energy: .high, due: ld(2027, 3, 20), deferred: 2, goal: goal)
        let result = FreeTimeRecommender.recommend(
            tasks: [task], context: ctx(energy: .low, goals: [goal: 4]))
        let reasons = result[0].reasons
        #expect(reasons.contains("预计30分钟，这段空闲放得下"))
        #expect(reasons.contains("已逾期2天"))
        #expect(reasons.contains("已推迟2次"))
        #expect(reasons.contains("关联进行中的目标（优先级4）"))
        #expect(reasons.contains("需要的精力比现在高，已降分"))
        #expect(FreeTimeRecommender.recommend(tasks: [nextTask(2, due: today)], context: ctx())[0].reasons.contains("今天到期"))
        #expect(FreeTimeRecommender.recommend(tasks: [nextTask(3, due: ld(2027, 3, 24))], context: ctx())[0].reasons.contains("2天后到期"))
    }
}
