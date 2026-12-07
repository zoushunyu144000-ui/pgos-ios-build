import Foundation
import Testing
@testable import Domain

private func mkGoal(
    _ n: Int, _ horizon: GoalHorizon, parent: Int? = nil,
    _ start: LocalDate, _ end: LocalDate, title: String = "目标"
) -> Goal {
    Goal(
        id: id(n), parentID: parent.map { id($0) }, horizon: horizon, title: title,
        startsOn: start, endsOn: end)
}

private func standardGoals() -> [Goal] {
    [
        mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 12, 31), title: "年度"),
        mkGoal(2, .quarter, parent: 1, ld(2027, 1, 1), ld(2027, 3, 31), title: "一季度"),
        mkGoal(3, .month, parent: 2, ld(2027, 3, 1), ld(2027, 3, 31), title: "三月"),
        mkGoal(4, .week, parent: 3, ld(2027, 3, 22), ld(2027, 3, 28), title: "第四周"),
    ]
}

@Suite("目标树 GoalTree")
struct GoalTreeTests {
    @Test func buildsTreeFromFlatList() {
        // 打乱顺序传入，结果不依赖输入顺序
        let goals = Array(standardGoals().reversed())
        let tree = GoalTree(goals: goals)
        #expect(tree.isValid)
        #expect(tree.roots.count == 1)
        #expect(tree.roots[0].goal.id == id(1))
        #expect(tree.roots[0].descendantCount == 3)
        #expect(tree.roots[0].children[0].children[0].children[0].goal.id == id(4))
        #expect(tree.flattened().map { $0.id } == [id(1), id(2), id(3), id(4)])
    }

    @Test func multipleRootsAndSortedSiblings() {
        let goals = [
            mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 12, 31), title: "B"),
            mkGoal(2, .year, ld(2026, 1, 1), ld(2026, 12, 31), title: "A"),
            mkGoal(3, .month, parent: 1, ld(2027, 2, 1), ld(2027, 2, 28)),
            mkGoal(4, .month, parent: 1, ld(2027, 1, 1), ld(2027, 1, 31)),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.isValid)
        #expect(tree.roots.map { $0.goal.id } == [id(2), id(1)])
        #expect(tree.children(of: id(1)).map { $0.id } == [id(4), id(3)])
    }

    @Test func weekMayHangDirectlyUnderYear() {
        let goals = [
            mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 12, 31)),
            mkGoal(2, .week, parent: 1, ld(2027, 3, 22), ld(2027, 3, 28)),
        ]
        #expect(GoalTree(goals: goals).isValid)
    }

    @Test func orphanNonYearGoalIsAllowed() {
        let goals = [mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31))]
        let tree = GoalTree(goals: goals)
        #expect(tree.isValid)
        #expect(tree.roots.count == 1)
    }

    @Test func yearGoalCannotHaveGoalParent() {
        let goals = [
            mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 12, 31)),
            mkGoal(2, .year, parent: 1, ld(2027, 1, 1), ld(2027, 12, 31)),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues == [.invalidParentHorizon(goalID: id(2), horizon: .year, parentHorizon: .year)])
    }

    @Test func monthParentMustBeQuarterOrYear() {
        let goals = [
            mkGoal(1, .week, ld(2027, 3, 1), ld(2027, 3, 31)),
            mkGoal(2, .month, parent: 1, ld(2027, 3, 1), ld(2027, 3, 31)),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues.contains(.invalidParentHorizon(goalID: id(2), horizon: .month, parentHorizon: .week)))
    }

    @Test func weekParentCannotBeWeek() {
        let goals = [
            mkGoal(1, .week, ld(2027, 3, 22), ld(2027, 3, 28)),
            mkGoal(2, .week, parent: 1, ld(2027, 3, 22), ld(2027, 3, 28)),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues == [.invalidParentHorizon(goalID: id(2), horizon: .week, parentHorizon: .week)])
    }

    @Test func allowedParentHorizonTable() {
        #expect(GoalTree.allowedParentHorizons(for: .year).isEmpty)
        #expect(GoalTree.allowedParentHorizons(for: .quarter) == [.year])
        #expect(GoalTree.allowedParentHorizons(for: .month) == [.quarter, .year])
        #expect(GoalTree.allowedParentHorizons(for: .week) == [.month, .quarter, .year])
    }

    @Test func childRangeMustStayInsideParent() {
        let goals = [
            mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31)),
            mkGoal(2, .week, parent: 1, ld(2027, 3, 29), ld(2027, 4, 4)),  // 超出月底
            mkGoal(3, .week, parent: 1, ld(2027, 2, 22), ld(2027, 3, 7)),  // 早于月初
            mkGoal(4, .week, parent: 1, ld(2027, 3, 1), ld(2027, 3, 31)),  // 恰好相等，合法
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues.contains(.outOfParentRange(goalID: id(2), parentID: id(1))))
        #expect(tree.issues.contains(.outOfParentRange(goalID: id(3), parentID: id(1))))
        #expect(!tree.issues.contains(.outOfParentRange(goalID: id(4), parentID: id(1))))
        #expect(tree.issues.count == 2)
    }

    @Test func invalidDateRangeIsReported() {
        let goals = [mkGoal(1, .month, ld(2027, 3, 31), ld(2027, 3, 1))]
        #expect(GoalTree(goals: goals).issues == [.invalidDateRange(goalID: id(1))])
    }

    @Test func missingParentIsReportedAndGoalBecomesRoot() {
        let goals = [mkGoal(1, .month, parent: 99, ld(2027, 3, 1), ld(2027, 3, 31))]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues == [.missingParent(goalID: id(1), parentID: id(99))])
        #expect(tree.roots.count == 1)
    }

    @Test func duplicateIDsKeepFirstOnly() {
        let goals = [
            mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31), title: "先"),
            mkGoal(1, .month, ld(2027, 4, 1), ld(2027, 4, 30), title: "后"),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues == [.duplicateID(id(1))])
        #expect(tree.goal(id: id(1))?.title == "先")
        #expect(tree.flattened().count == 1)
    }

    @Test func cycleIsDetectedAndExcludedFromTree() {
        let goals = [
            mkGoal(1, .month, parent: 2, ld(2027, 3, 1), ld(2027, 3, 31)),
            mkGoal(2, .month, parent: 1, ld(2027, 3, 1), ld(2027, 3, 31)),
            mkGoal(3, .year, ld(2027, 1, 1), ld(2027, 12, 31)),
        ]
        let tree = GoalTree(goals: goals)
        #expect(tree.issues.contains(.cycle(goalID: id(1))))
        #expect(tree.issues.contains(.cycle(goalID: id(2))))
        #expect(tree.roots.map { $0.goal.id } == [id(3)])
        // 成环时 ancestors 也不会死循环
        #expect(tree.ancestors(of: id(1)).count == 1)
    }

    @Test func ancestorsNearestFirst() {
        let tree = GoalTree(goals: standardGoals())
        #expect(tree.ancestors(of: id(4)).map { $0.id } == [id(3), id(2), id(1)])
        #expect(tree.ancestors(of: id(1)).isEmpty)
        #expect(tree.ancestors(of: id(99)).isEmpty)
    }

    @Test func unlinkedTasksSkipsLinkedDoneAndProjectLinked() {
        let projects = [Project(id: id(50), goalID: id(1), title: "有目标的项目"), Project(id: id(51), title: "无目标的项目")]
        let tasks = [
            TaskItem(id: id(1), title: "没目标", list: .next),
            TaskItem(id: id(2), title: "有目标", list: .next, goalID: id(1)),
            TaskItem(id: id(3), title: "已完成", list: .done),
            TaskItem(id: id(4), title: "项目带目标", list: .next, projectID: id(50)),
            TaskItem(id: id(5), title: "项目没目标", list: .inbox, projectID: id(51)),
            TaskItem(id: id(6), title: "完成时间有值", list: .next, completedAt: utcDate(2027, 3, 1)),
        ]
        let result = GoalTree.unlinkedTasks(tasks, projects: projects)
        #expect(result.map { $0.id } == [id(1), id(5)])
    }

    @Test func unlinkedTimeBlocksDefaultsToFlexibleOnly() {
        let day = ld(2027, 3, 22)
        let tasks = [
            TaskItem(id: id(10), title: "有目标的任务", goalID: id(1)),
            TaskItem(id: id(11), title: "没目标的任务"),
        ]
        let blocks = [
            block(1, day, 9, minutes: 60, kind: .flexible),  // 无目标 → 未关联
            block(2, day, 10, minutes: 60, kind: .flexible, goalID: id(1)),  // 块有目标
            block(3, day, 11, minutes: 60, kind: .flexible, taskID: id(10)),  // 任务有目标
            block(4, day, 12, minutes: 60, kind: .flexible, taskID: id(11)),  // 任务没目标 → 未关联
            block(5, day, 13, minutes: 60, kind: .fixed),  // 固定块默认不看
            block(6, day, 14, minutes: 60, kind: .free),  // 自由块不看
        ]
        let defaults = GoalTree.unlinkedTimeBlocks(blocks, tasks: tasks)
        #expect(defaults.map { $0.id } == [id(1), id(4)])
        let withFixed = GoalTree.unlinkedTimeBlocks(blocks, tasks: tasks, kinds: [.flexible, .fixed])
        #expect(withFixed.map { $0.id } == [id(1), id(4), id(5)])
    }
}

@Suite("目标草稿 GoalDrafting")
struct GoalDraftingTests {
    @Test func calendarYearGivesTwelveMonths() {
        let year = mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 12, 31), title: "学日语")
        let drafts = GoalDrafting.monthlyDrafts(from: year)
        #expect(drafts.count == 12)
        #expect(drafts[0].startsOn == ld(2027, 1, 1))
        #expect(drafts[0].endsOn == ld(2027, 1, 31))
        #expect(drafts[1].endsOn == ld(2027, 2, 28))
        #expect(drafts[11].startsOn == ld(2027, 12, 1))
        #expect(drafts[11].endsOn == ld(2027, 12, 31))
        #expect(drafts.allSatisfy { $0.horizon == .month && $0.parentID == id(1) })
        #expect(drafts[2].title == "学日语（3月）")
    }

    @Test func monthlyDraftsFormValidTreeWithTheirParent() {
        let year = mkGoal(1, .year, ld(2028, 1, 1), ld(2028, 12, 31))
        let drafts = GoalDrafting.monthlyDrafts(from: year)
        var goals = [year]
        for (i, draft) in drafts.enumerated() { goals.append(draft.makeGoal(id: id(100 + i))) }
        let tree = GoalTree(goals: goals)
        #expect(tree.isValid)
        #expect(tree.roots[0].children.count == 12)
        #expect(drafts[1].endsOn == ld(2028, 2, 29))  // 闰年
    }

    @Test func monthlyDraftsStartFromStartMonthAndClipToRange() {
        let year = mkGoal(1, .year, ld(2027, 3, 15), ld(2028, 3, 14))
        let drafts = GoalDrafting.monthlyDrafts(from: year)
        #expect(drafts.count == 12)
        #expect(drafts[0].startsOn == ld(2027, 3, 15))
        #expect(drafts[0].endsOn == ld(2027, 3, 31))
        #expect(drafts[11].startsOn == ld(2028, 2, 1))
        #expect(drafts[11].endsOn == ld(2028, 2, 29))
    }

    @Test func shortYearGoalGivesFewerMonths() {
        let year = mkGoal(1, .year, ld(2027, 1, 1), ld(2027, 3, 15))
        let drafts = GoalDrafting.monthlyDrafts(from: year)
        #expect(drafts.count == 3)
        #expect(drafts[2].endsOn == ld(2027, 3, 15))
    }

    @Test func monthlyDraftsRejectNonYearGoalAndBadRange() {
        #expect(GoalDrafting.monthlyDrafts(from: mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31))).isEmpty)
        #expect(GoalDrafting.monthlyDrafts(from: mkGoal(2, .year, ld(2027, 12, 31), ld(2027, 1, 1))).isEmpty)
    }

    @Test func weeklyDraftsForMarch2027() {
        let month = mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31), title: "三月")
        let drafts = GoalDrafting.weeklyDrafts(from: month)
        #expect(drafts.count == 5)
        #expect(drafts[0].startsOn == ld(2027, 3, 1))
        #expect(drafts[0].endsOn == ld(2027, 3, 7))
        #expect(drafts[3].startsOn == ld(2027, 3, 22))
        #expect(drafts[3].endsOn == ld(2027, 3, 28))
        #expect(drafts[4].startsOn == ld(2027, 3, 29))
        #expect(drafts[4].endsOn == ld(2027, 3, 31))  // 月末不完整周被裁剪
        #expect(drafts[4].title == "三月（第5周）")
        #expect(drafts.allSatisfy { $0.horizon == .week && $0.parentID == id(1) })
    }

    @Test func weeklyDraftsClipPartialFirstWeek() {
        let month = mkGoal(1, .month, ld(2027, 4, 1), ld(2027, 4, 30))
        let drafts = GoalDrafting.weeklyDrafts(from: month)
        #expect(drafts.count == 5)
        #expect(drafts[0].startsOn == ld(2027, 4, 1))  // 周四
        #expect(drafts[0].endsOn == ld(2027, 4, 4))
        #expect(drafts[4].startsOn == ld(2027, 4, 26))
        #expect(drafts[4].endsOn == ld(2027, 4, 30))
    }

    @Test func weeklyDraftsFebruaryHasFourFullWeeks() {
        let month = mkGoal(1, .month, ld(2027, 2, 1), ld(2027, 2, 28))
        let drafts = GoalDrafting.weeklyDrafts(from: month)
        #expect(drafts.count == 4)
        #expect(drafts.allSatisfy { $0.startsOn.isoWeekday == 1 && $0.endsOn.isoWeekday == 7 })
    }

    @Test func weeklyDraftsFormValidTreeAndRejectNonMonth() {
        let month = mkGoal(1, .month, ld(2027, 3, 1), ld(2027, 3, 31))
        let drafts = GoalDrafting.weeklyDrafts(from: month)
        var goals = [month]
        for (i, draft) in drafts.enumerated() { goals.append(draft.makeGoal(id: id(100 + i))) }
        #expect(GoalTree(goals: goals).isValid)
        #expect(GoalDrafting.weeklyDrafts(from: mkGoal(2, .year, ld(2027, 1, 1), ld(2027, 12, 31))).isEmpty)
    }

    @Test func draftsInheritDirectionAndDoNotTouchSource() {
        let direction = id(500)
        let year = Goal(
            id: id(1), directionID: direction, horizon: .year, title: "年",
            startsOn: ld(2027, 1, 1), endsOn: ld(2027, 12, 31))
        let before = year
        let drafts = GoalDrafting.monthlyDrafts(from: year)
        #expect(year == before)
        #expect(drafts.allSatisfy { $0.directionID == direction })
        #expect(drafts[0].makeGoal(id: id(2)).directionID == direction)
    }
}
