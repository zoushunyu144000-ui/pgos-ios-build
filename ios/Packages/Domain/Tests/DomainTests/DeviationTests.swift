import Foundation
import Testing
@testable import Domain

private let day = ld(2027, 3, 22)
private let g1 = id(901)
private let g2 = id(902)

private func analyzer(_ zone: TimeZone = utc) -> DeviationAnalyzer {
    DeviationAnalyzer(timeZone: zone)
}

@Suite("执行偏差 DeviationAnalyzer")
struct DeviationTests {
    private func sampleBlocks() -> [TimeBlock] {
        [
            block(1, day, 9, minutes: 120, title: "深度工作", goalID: g1),
            block(2, day, 13, minutes: 60, title: "写方案", taskID: id(20)),
            block(3, day, 15, minutes: 60, kind: .free, title: "留白"),
            block(4, ld(2027, 3, 23), 10, minutes: 60, title: "明天的块"),
        ]
    }

    private func sampleTasks() -> [TaskItem] {
        [TaskItem(id: id(20), title: "写方案", list: .next, goalID: g2)]
    }

    private func sampleEntries() -> [TimeEntry] {
        [
            entry(1, day, 9, minutes: 90, blockID: id(1)),
            entry(2, day, 13, minutes: 60, taskID: id(20), blockID: id(2)),  // 同时挂任务和块
            entry(3, day, 17, minutes: 30),  // 什么都没挂
            TimeEntry(id: id(4), startedAt: at(day, 18)),  // 未结束
            entry(5, day, 15, minutes: 20, blockID: id(3)),  // 挂在自由块上
        ]
    }

    @Test func perBlockPlannedVersusActual() {
        let report = analyzer().analyze(from: day, to: day, blocks: sampleBlocks(), entries: sampleEntries(), tasks: sampleTasks())
        #expect(report.blocks.count == 2)  // 自由块和别的日期的块不算计划
        #expect(report.blocks[0].blockID == id(1))
        #expect(report.blocks[0].plannedMinutes == 120)
        #expect(report.blocks[0].actualMinutes == 90)
        #expect(report.blocks[0].deltaMinutes == -30)
        #expect(report.blocks[1].plannedMinutes == 60)
        #expect(report.blocks[1].actualMinutes == 60)
        #expect(report.plannedMinutes == 180)
        #expect(report.actualMinutesOnPlannedBlocks == 150)
    }

    @Test func completionRateIsActualOverPlanned() {
        let report = analyzer().analyze(from: day, to: day, blocks: sampleBlocks(), entries: sampleEntries(), tasks: sampleTasks())
        #expect(abs(report.completionRate - 150.0 / 180.0) < 1e-9)
    }

    @Test func entryWithBothTaskAndBlockIsCountedOnce() {
        let report = analyzer().analyze(from: day, to: day, blocks: sampleBlocks(), entries: sampleEntries(), tasks: sampleTasks())
        #expect(report.blocks[1].actualMinutes == 60)  // 不是 120
        #expect(!report.unplanned.contains { $0.entryID == id(2) })
    }

    @Test func entriesWithoutPlannedBlockAreUnplanned() {
        let report = analyzer().analyze(from: day, to: day, blocks: sampleBlocks(), entries: sampleEntries(), tasks: sampleTasks())
        // 开始时间顺序：15:00 的（挂在自由块上）、17:00 的（什么都没挂）；未结束的忽略
        #expect(report.unplanned.map { $0.entryID } == [id(5), id(3)])
        #expect(report.unplannedMinutes == 50)
    }

    @Test func overtimeDoesNotOffsetMissedBlocks() {
        let blocks = [
            block(1, day, 9, minutes: 60, title: "A"),
            block(2, day, 10, minutes: 60, title: "B"),
        ]
        let entries = [entry(1, day, 9, minutes: 90, blockID: id(1))]
        let report = analyzer().analyze(from: day, to: day, blocks: blocks, entries: entries, tasks: [])
        #expect(report.blocks[0].deltaMinutes == 30)
        #expect(report.blocks[1].deltaMinutes == -60)
        #expect(abs(report.completionRate - 0.5) < 1e-9)
    }

    @Test func byGoalSummaryIncludesUnlinkedBucketLast() {
        let report = analyzer().analyze(from: day, to: day, blocks: sampleBlocks(), entries: sampleEntries(), tasks: sampleTasks())
        #expect(report.byGoal.count == 3)
        #expect(report.byGoal[0] == GoalDeviation(goalID: g1, plannedMinutes: 120, actualMinutes: 90))
        // 块自己没目标，用任务的目标
        #expect(report.byGoal[1] == GoalDeviation(goalID: g2, plannedMinutes: 60, actualMinutes: 60))
        // 未关联：没有计划，只有两条未计划计时共 50 分钟
        #expect(report.byGoal[2] == GoalDeviation(goalID: nil, plannedMinutes: 0, actualMinutes: 50))
    }

    @Test func unplannedEntryWithTaskCountsTowardTasksGoal() {
        let e = entry(1, day, 20, minutes: 25, taskID: id(20))
        let report = analyzer().analyze(from: day, to: day, blocks: [], entries: [e], tasks: sampleTasks())
        #expect(report.unplanned.count == 1)
        #expect(report.unplanned[0].goalID == g2)
        #expect(report.byGoal == [GoalDeviation(goalID: g2, plannedMinutes: 0, actualMinutes: 25)])
    }

    @Test func taskOnlyEntryMatchesSameDayBlockWithThatTask() {
        let blocks = [block(2, day, 13, minutes: 60, taskID: id(20))]
        let sameDay = entry(1, day, 13, 15, minutes: 20, taskID: id(20))
        let otherDay = entry(2, ld(2027, 3, 23), 9, minutes: 10, taskID: id(20))
        let report = analyzer().analyze(
            from: day, to: ld(2027, 3, 23), blocks: blocks, entries: [sameDay, otherDay], tasks: sampleTasks())
        #expect(report.blocks[0].actualMinutes == 20)
        #expect(report.unplanned.map { $0.entryID } == [id(2)])
    }

    @Test func explicitBlockWinsOverTaskMatch() {
        let blocks = [
            block(2, day, 13, minutes: 60, taskID: id(20)),
            block(3, day, 15, minutes: 60, taskID: id(20)),
        ]
        let e = entry(1, day, 15, minutes: 40, taskID: id(20), blockID: id(3))
        let report = analyzer().analyze(from: day, to: day, blocks: blocks, entries: [e], tasks: sampleTasks())
        #expect(report.blocks[0].actualMinutes == 0)
        #expect(report.blocks[1].actualMinutes == 40)
    }

    @Test func periodFilterUsesLocalDay() {
        // 03-22 23:30Z 在哥本哈根已是 03-23 00:30
        let e = TimeEntry(id: id(1), startedAt: utcDate(2027, 3, 22, 23, 30), endedAt: utcDate(2027, 3, 23, 0, 0))
        let target = ld(2027, 3, 23)
        let cph = analyzer(copenhagen).analyze(from: target, to: target, blocks: [], entries: [e], tasks: [])
        #expect(cph.unplanned.count == 1)
        let inUTC = analyzer(utc).analyze(from: target, to: target, blocks: [], entries: [e], tasks: [])
        #expect(inUTC.unplanned.isEmpty)
    }

    @Test func mostDeferredTasksTopFiveExcludingDone() {
        var tasks = (1...7).map { TaskItem(id: id($0), title: "任务\($0)", list: .next, deferredCount: $0) }
        tasks.append(TaskItem(id: id(8), title: "已完成", list: .done, deferredCount: 99))
        tasks.append(TaskItem(id: id(9), title: "从没推迟", list: .next, deferredCount: 0))
        let report = analyzer().analyze(from: day, to: day, blocks: [], entries: [], tasks: tasks)
        #expect(report.mostDeferredTasks.map { $0.id } == [id(7), id(6), id(5), id(4), id(3)])
    }

    @Test func mostDeferredTiesSortByTitle() {
        let tasks = [
            TaskItem(id: id(1), title: "B", list: .next, deferredCount: 3),
            TaskItem(id: id(2), title: "A", list: .next, deferredCount: 3),
        ]
        let report = analyzer().analyze(from: day, to: day, blocks: [], entries: [], tasks: tasks)
        #expect(report.mostDeferredTasks.map { $0.id } == [id(2), id(1)])
    }

    @Test func emptyInputGivesZeroReport() {
        let report = analyzer().analyze(from: day, to: day, blocks: [], entries: [], tasks: [])
        #expect(report.blocks.isEmpty)
        #expect(report.plannedMinutes == 0)
        #expect(report.completionRate == 0)
        #expect(report.byGoal.isEmpty)
        #expect(report.unplanned.isEmpty)
        #expect(report.unplannedMinutes == 0)
    }

    @Test func multiDayPeriodAggregatesAllDays() {
        let d2 = ld(2027, 3, 23)
        let blocks = [
            block(1, day, 9, minutes: 60, goalID: g1),
            block(2, d2, 9, minutes: 60, goalID: g1),
        ]
        let entries = [
            entry(1, day, 9, minutes: 60, blockID: id(1)),
            entry(2, d2, 9, minutes: 30, blockID: id(2)),
        ]
        let report = analyzer().analyze(from: day, to: d2, blocks: blocks, entries: entries, tasks: [])
        #expect(report.plannedMinutes == 120)
        #expect(report.actualMinutesOnPlannedBlocks == 90)
        #expect(abs(report.completionRate - 0.75) < 1e-9)
        #expect(report.byGoal == [GoalDeviation(goalID: g1, plannedMinutes: 120, actualMinutes: 90)])
    }
}
