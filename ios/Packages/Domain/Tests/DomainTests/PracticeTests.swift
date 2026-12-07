import Foundation
import Testing
@testable import Domain

private func practice(
    _ n: Int, _ start: LocalDate, _ end: LocalDate, status: ItemStatus = .active, goalID: UUID? = nil
) -> Practice {
    Practice(id: id(n), goalID: goalID, skill: "练习\(n)", startsOn: start, endsOn: end, status: status)
}

@Suite("阶段精进：并发上限")
struct PracticeLimitTests {
    @Test func defaultLimitIsOne() {
        let engine = PracticeEngine(timeZone: utc)
        #expect(engine.maxConcurrentPractices == 1)
        let running = [practice(1, ld(2027, 3, 1), ld(2027, 3, 28))]
        let candidate = practice(2, ld(2027, 3, 15), ld(2027, 4, 11))
        #expect(engine.canStart(candidate, among: running) == .blocked(limit: 1, conflictingPracticeIDs: [id(1)]))
    }

    @Test func nonOverlappingPracticeIsAllowed() {
        let engine = PracticeEngine(timeZone: utc)
        let running = [practice(1, ld(2027, 3, 1), ld(2027, 3, 28))]
        let candidate = practice(2, ld(2027, 3, 29), ld(2027, 4, 25))
        #expect(engine.canStart(candidate, among: running) == .allowed)
    }

    @Test func finishedOrDroppedPracticesDoNotCount() {
        let engine = PracticeEngine(timeZone: utc)
        let others = [
            practice(1, ld(2027, 3, 1), ld(2027, 3, 28), status: .done),
            practice(2, ld(2027, 3, 1), ld(2027, 3, 28), status: .dropped),
        ]
        #expect(engine.canStart(practice(3, ld(2027, 3, 10), ld(2027, 4, 1)), among: others) == .allowed)
    }

    @Test func limitTwoAllowsOneOverlapButNotTwo() {
        let engine = PracticeEngine(timeZone: utc, maxConcurrentPractices: 2)
        let candidate = practice(9, ld(2027, 3, 1), ld(2027, 3, 28))
        let one = [practice(1, ld(2027, 3, 1), ld(2027, 3, 28))]
        #expect(engine.canStart(candidate, among: one) == .allowed)
        let two = one + [practice(2, ld(2027, 3, 10), ld(2027, 4, 10))]
        #expect(engine.canStart(candidate, among: two) == .blocked(limit: 2, conflictingPracticeIDs: [id(1), id(2)]))
    }

    @Test func sequentialPracticesInsideCandidateRangeCountOnce() {
        // 上限 2：已有两个首尾相接的阶段，任何一天同时进行的只有 1 个，候选可以开始
        let engine = PracticeEngine(timeZone: utc, maxConcurrentPractices: 2)
        let existing = [
            practice(1, ld(2027, 3, 1), ld(2027, 3, 15)),
            practice(2, ld(2027, 3, 16), ld(2027, 3, 31)),
        ]
        #expect(engine.canStart(practice(9, ld(2027, 3, 1), ld(2027, 3, 31)), among: existing) == .allowed)
        // 上限 1 则两个都冲突
        let strict = PracticeEngine(timeZone: utc)
        #expect(strict.canStart(practice(9, ld(2027, 3, 1), ld(2027, 3, 31)), among: existing)
            == .blocked(limit: 1, conflictingPracticeIDs: [id(1), id(2)]))
    }

    @Test func limitIsClampedBetweenOneAndTwo() {
        #expect(PracticeEngine(timeZone: utc, maxConcurrentPractices: 5).maxConcurrentPractices == 2)
        #expect(PracticeEngine(timeZone: utc, maxConcurrentPractices: 0).maxConcurrentPractices == 1)
        var engine = PracticeEngine(timeZone: utc)
        engine.maxConcurrentPractices = 9
        #expect(engine.maxConcurrentPractices == 2)
    }

    @Test func candidateIsNotCountedAgainstItself() {
        let engine = PracticeEngine(timeZone: utc)
        let same = practice(1, ld(2027, 3, 1), ld(2027, 3, 28))
        #expect(engine.canStart(same, among: [same]) == .allowed)
    }

    @Test func inactiveCandidateIsAlwaysAllowed() {
        let engine = PracticeEngine(timeZone: utc)
        let running = [practice(1, ld(2027, 3, 1), ld(2027, 3, 28))]
        #expect(engine.canStart(practice(2, ld(2027, 3, 1), ld(2027, 3, 28), status: .done), among: running) == .allowed)
    }
}

@Suite("阶段精进：每日实践排进时间线")
struct PracticePlacementTests {
    private let monday = ld(2027, 3, 22)
    private let pid = id(1)

    private func timeline(_ blocks: [TimeBlock]) -> DayTimeline {
        TimelineBuilder(timeZone: utc).build(day: monday, template: nil, templateBlocks: [], existingBlocks: blocks)
    }

    @Test func preferredStartUsedWhenFree() {
        let routine = PracticeRoutine(practiceID: pid, title: "练琴", minutes: 30, preferredStart: TimeOfDay(hour: 18))
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([]))
        #expect(result.unplaced.isEmpty)
        #expect(result.placed.count == 1)
        #expect(result.placed[0].startsAt == at(monday, 18))
        #expect(result.placed[0].endsAt == at(monday, 18, 30))
        #expect(result.placed[0].kind == .flexible)
        #expect(result.placed[0].practiceID == pid)
        #expect(result.placed[0].day == monday)
        #expect(result.placed[0].title == "练琴")
    }

    @Test func fallsBackToEarliestFreeSlotWhenPreferredIsBusy() {
        let busy = block(1, monday, 7, minutes: 120, kind: .fixed, title: "通勤")  // 07–09
        let routine = PracticeRoutine(practiceID: pid, title: "阅读", minutes: 60, preferredStart: TimeOfDay(hour: 7, minute: 30))
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([busy]))
        #expect(result.placed.count == 1)
        #expect(result.placed[0].startsAt == at(monday, 9))
    }

    @Test func partialOverlapWithBusyBlockIsNotAcceptedAsPreferred() {
        let busy = block(1, monday, 18, 15, minutes: 60, kind: .fixed)  // 18:15–19:15
        let routine = PracticeRoutine(practiceID: pid, title: "写作", minutes: 30, preferredStart: TimeOfDay(hour: 18))
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([busy]))
        // 18:00–18:30 压到了忙碌块，改放最早空闲处 07:00
        #expect(result.placed[0].startsAt == at(monday, 7))
    }

    @Test func noRoutineTakesEarliestFreeSlot() {
        let routine = PracticeRoutine(practiceID: pid, title: "拉伸", minutes: 15)
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([]))
        #expect(result.placed[0].startsAt == at(monday, 7))
    }

    @Test func returnsUnplacedWhenNothingFits() {
        let wholeDay = block(1, monday, 7, minutes: 16 * 60, kind: .fixed, title: "整天")
        let routine = PracticeRoutine(practiceID: pid, title: "冥想", minutes: 20)
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([wholeDay]))
        #expect(result.placed.isEmpty)
        #expect(result.unplaced == [UnplacedRoutine(routine: routine, reason: .noFreeSlot)])
    }

    @Test func routineLongerThanAnyGapIsUnplaced() {
        // 只剩 07–08 一个 60 分钟的空闲
        let busy = block(1, monday, 8, minutes: 15 * 60, kind: .fixed, title: "忙")
        let routine = PracticeRoutine(practiceID: pid, title: "长练习", minutes: 90)
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([busy]))
        #expect(result.unplaced.map { $0.reason } == [.noFreeSlot])
    }

    @Test func placedRoutinesDoNotOverlapEachOther() {
        let busy = block(1, monday, 7, minutes: 120, kind: .fixed)  // 07–09，之后全空
        let b = PracticeRoutine(practiceID: pid, title: "B", minutes: 60, preferredStart: TimeOfDay(hour: 7, minute: 30))
        let a = PracticeRoutine(practiceID: pid, title: "A", minutes: 30, preferredStart: TimeOfDay(hour: 18))
        let c = PracticeRoutine(practiceID: pid, title: "C", minutes: 30)
        let result = PracticeEngine(timeZone: utc).placeRoutines([c, a, b], in: timeline([busy]))
        #expect(result.unplaced.isEmpty)
        let byTitle = Dictionary(uniqueKeysWithValues: result.placed.map { ($0.title, $0) })
        #expect(byTitle["B"]?.startsAt == at(monday, 9))  // 07:30 被占，放最早空闲 09:00–10:00
        #expect(byTitle["A"]?.startsAt == at(monday, 18))
        #expect(byTitle["C"]?.startsAt == at(monday, 10))  // 09–10 已被 B 占，接着放 10:00
        let sorted = result.placed.sorted { $0.startsAt < $1.startsAt }
        for i in 1..<sorted.count {
            #expect(sorted[i - 1].endsAt <= sorted[i].startsAt)
        }
    }

    @Test func onlyRoutinesForTodaysWeekdayAreConsidered() {
        let tuesdayOnly = PracticeRoutine(practiceID: pid, title: "周二练", minutes: 30, weekdays: [2])
        let mondayOnly = PracticeRoutine(practiceID: pid, title: "周一练", minutes: 30, weekdays: [1])
        let result = PracticeEngine(timeZone: utc).placeRoutines([tuesdayOnly, mondayOnly], in: timeline([]))
        #expect(result.placed.map { $0.title } == ["周一练"])
        #expect(result.unplaced.isEmpty)
    }

    @Test func nonPositiveMinutesAreReportedNotCrashing() {
        let bad = PracticeRoutine(practiceID: pid, title: "坏数据", minutes: 0)
        let result = PracticeEngine(timeZone: utc).placeRoutines([bad], in: timeline([]))
        #expect(result.placed.isEmpty)
        #expect(result.unplaced.first?.reason == .invalidDuration)
    }

    @Test func blockInheritsGoalFromPractice() {
        let p = practice(1, ld(2027, 3, 1), ld(2027, 3, 28), goalID: id(42))
        let routine = PracticeRoutine(practiceID: p.id, title: "练", minutes: 30)
        let result = PracticeEngine(timeZone: utc).placeRoutines([routine], in: timeline([]), practices: [p])
        #expect(result.placed[0].goalID == id(42))
    }

    @Test func worksOnDSTDayInCopenhagen() {
        let day = ld(2027, 3, 28)
        let tl = TimelineBuilder(timeZone: copenhagen).build(day: day, template: nil, templateBlocks: [], existingBlocks: [])
        let routine = PracticeRoutine(practiceID: pid, title: "晨练", minutes: 45, preferredStart: TimeOfDay(hour: 8))
        let result = PracticeEngine(timeZone: copenhagen).placeRoutines([routine], in: tl)
        #expect(result.placed[0].startsAt == utcDate(2027, 3, 28, 6, 0))  // 08:00 CEST
        #expect(result.placed[0].endsAt == utcDate(2027, 3, 28, 6, 45))
    }
}

@Suite("阶段精进：进度")
struct PracticeProgressTests {
    private let pid = id(1)
    // 2027-03-22（周一）– 03-28（周日），共 7 天
    private let start = ld(2027, 3, 22)
    private let end = ld(2027, 3, 28)

    private var thePractice: Practice { Practice(id: pid, skill: "演讲", startsOn: start, endsOn: end) }
    private var daily: [PracticeRoutine] { [PracticeRoutine(id: id(10), practiceID: pid, title: "练习", minutes: 30)] }
    private var engine: PracticeEngine { PracticeEngine(timeZone: utc) }

    @Test func plannedCountFollowsRoutineWeekdays() {
        let weekdaysOnly = [PracticeRoutine(id: id(10), practiceID: pid, title: "练习", minutes: 30, weekdays: [1, 2, 3, 4, 5])]
        let p = engine.progress(for: thePractice, routines: weekdaysOnly, blocks: [], tasks: [], entries: [])
        #expect(p.totalPlannedCount == 5)
        #expect(p.plannedCount == 5)
        #expect(p.completedCount == 0)
        #expect(p.completionRate == 0)
        #expect(p.investedMinutes == 0)
    }

    @Test func completedCountAndMinutesFromEntries() {
        let blocks = [
            block(1, ld(2027, 3, 22), 9, minutes: 30, practiceID: pid),
            block(2, ld(2027, 3, 23), 9, minutes: 30, practiceID: pid),
            block(3, ld(2027, 3, 25), 9, minutes: 30, practiceID: pid),
        ]
        let entries = [
            entry(1, ld(2027, 3, 22), 9, minutes: 30, blockID: id(1)),
            entry(2, ld(2027, 3, 23), 9, minutes: 30, blockID: id(2)),
            entry(3, ld(2027, 3, 25), 9, minutes: 45, blockID: id(3)),
        ]
        let p = engine.progress(for: thePractice, routines: daily, blocks: blocks, tasks: [], entries: entries)
        #expect(p.totalPlannedCount == 7)
        #expect(p.plannedCount == 7)
        #expect(p.completedCount == 3)
        #expect(abs(p.completionRate - 3.0 / 7.0) < 1e-9)
        #expect(p.investedMinutes == 105)
    }

    @Test func asOfLimitsPlannedAndCompleted() {
        let blocks = [
            block(1, ld(2027, 3, 22), 9, minutes: 30, practiceID: pid),
            block(2, ld(2027, 3, 23), 9, minutes: 30, practiceID: pid),
            block(3, ld(2027, 3, 25), 9, minutes: 30, practiceID: pid),
        ]
        let entries = [
            entry(1, ld(2027, 3, 22), 9, minutes: 30, blockID: id(1)),
            entry(2, ld(2027, 3, 23), 9, minutes: 30, blockID: id(2)),
            entry(3, ld(2027, 3, 25), 9, minutes: 45, blockID: id(3)),
        ]
        let p = engine.progress(
            for: thePractice, routines: daily, blocks: blocks, tasks: [], entries: entries, asOf: ld(2027, 3, 24))
        #expect(p.plannedCount == 3)
        #expect(p.totalPlannedCount == 7)
        #expect(p.completedCount == 2)
        #expect(abs(p.completionRate - 2.0 / 3.0) < 1e-9)
        #expect(p.investedMinutes == 105)  // 投入分钟不受 asOf 影响，是阶段内全部计时
    }

    @Test func entryLinkedThroughTaskCounts() {
        let task = TaskItem(id: id(50), title: "练习演讲", practiceID: pid)
        let e = entry(1, ld(2027, 3, 22), 20, minutes: 40, taskID: id(50))
        let p = engine.progress(for: thePractice, routines: daily, blocks: [], tasks: [task], entries: [e])
        #expect(p.completedCount == 1)
        #expect(p.investedMinutes == 40)
    }

    @Test func entryWithBlockAndTaskIsCountedOnce() {
        let task = TaskItem(id: id(50), title: "练习演讲", practiceID: pid)
        let b = block(1, ld(2027, 3, 22), 20, minutes: 40, taskID: id(50), practiceID: pid)
        let e = entry(1, ld(2027, 3, 22), 20, minutes: 40, taskID: id(50), blockID: id(1))
        let p = engine.progress(for: thePractice, routines: daily, blocks: [b], tasks: [task], entries: [e])
        #expect(p.investedMinutes == 40)
        #expect(p.completedCount == 1)
    }

    @Test func otherPracticeOpenEntriesAndOutOfRangeEntriesAreIgnored() {
        let blocks = [
            block(1, ld(2027, 3, 22), 9, minutes: 30, practiceID: id(2)),  // 别的阶段
            block(2, ld(2027, 3, 22), 10, minutes: 30, practiceID: pid),
            block(3, ld(2027, 3, 29), 10, minutes: 30, practiceID: pid),  // 阶段结束后
        ]
        let entries = [
            entry(1, ld(2027, 3, 22), 9, minutes: 30, blockID: id(1)),
            TimeEntry(id: id(2), startedAt: at(ld(2027, 3, 22), 10), endedAt: nil, timeBlockID: id(2)),  // 未结束
            entry(3, ld(2027, 3, 29), 10, minutes: 30, blockID: id(3)),
        ]
        let p = engine.progress(for: thePractice, routines: daily, blocks: blocks, tasks: [], entries: entries)
        #expect(p.completedCount == 0)
        #expect(p.investedMinutes == 0)
    }

    @Test func completedPerDayCappedByRoutinesScheduledThatDay() {
        // 一天计划 1 次，但当天记了 3 场（3 个不同时间块）→ 只算 1 次完成，但 3 场的时间都计入投入
        let blocks = (1...3).map { block($0, ld(2027, 3, 22), 8 + $0, minutes: 30, practiceID: pid) }
        let entries = (1...3).map { entry($0, ld(2027, 3, 22), 8 + $0, minutes: 30, blockID: id($0)) }
        let p = engine.progress(for: thePractice, routines: daily, blocks: blocks, tasks: [], entries: entries)
        #expect(p.completedCount == 1)
        #expect(p.investedMinutes == 90)
    }

    @Test func twoRoutinesPerDayNeedTwoSessions() {
        let two = [
            PracticeRoutine(id: id(10), practiceID: pid, title: "早", minutes: 20),
            PracticeRoutine(id: id(11), practiceID: pid, title: "晚", minutes: 20),
        ]
        let blocks = [
            block(1, ld(2027, 3, 22), 8, minutes: 20, practiceID: pid),
            block(2, ld(2027, 3, 22), 20, minutes: 20, practiceID: pid),
        ]
        let one = engine.progress(
            for: thePractice, routines: two, blocks: blocks, tasks: [],
            entries: [entry(1, ld(2027, 3, 22), 8, minutes: 20, blockID: id(1))])
        #expect(one.totalPlannedCount == 14)
        #expect(one.completedCount == 1)
        let both = engine.progress(
            for: thePractice, routines: two, blocks: blocks, tasks: [],
            entries: [
                entry(1, ld(2027, 3, 22), 8, minutes: 20, blockID: id(1)),
                entry(2, ld(2027, 3, 22), 20, minutes: 20, blockID: id(2)),
            ])
        #expect(both.completedCount == 2)
    }

    @Test func ignoresRoutinesOfOtherPractices() {
        let foreign = [PracticeRoutine(practiceID: id(2), title: "别人的", minutes: 30)]
        let p = engine.progress(for: thePractice, routines: foreign, blocks: [], tasks: [], entries: [])
        #expect(p.totalPlannedCount == 0)
        #expect(p.completionRate == 0)
    }

    @Test func entryDayUsesLocalTimeZone() {
        // 03-21 23:30Z 在哥本哈根已经是 03-22 00:30，属于阶段第一天
        let b = block(1, ld(2027, 3, 22), 9, minutes: 30, practiceID: pid)
        let e = TimeEntry(
            id: id(1), startedAt: utcDate(2027, 3, 21, 23, 30), endedAt: utcDate(2027, 3, 22, 0, 0), timeBlockID: id(1))
        let cph = PracticeEngine(timeZone: copenhagen)
        #expect(cph.progress(for: thePractice, routines: daily, blocks: [b], tasks: [], entries: [e]).completedCount == 1)
        #expect(engine.progress(for: thePractice, routines: daily, blocks: [b], tasks: [], entries: [e]).completedCount == 0)
    }
}
