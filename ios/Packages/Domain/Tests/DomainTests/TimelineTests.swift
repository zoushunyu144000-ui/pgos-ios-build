import Foundation
import Testing
@testable import Domain

private let monday = ld(2027, 3, 22)
private let template = WeekTemplate(id: id(100), name: "正常周", isDefault: true)

/// 周一 09:00–11:00 深度工作、12:00–13:00 午饭；周二 08:00–09:00 运动；周日 08:00 晨跑 60 分钟。
private let templateBlocks: [TemplateBlock] = [
    TemplateBlock(id: id(201), templateID: id(100), weekday: 1, startTime: TimeOfDay(hour: 9), minutes: 120, title: "深度工作"),
    TemplateBlock(id: id(202), templateID: id(100), weekday: 1, startTime: TimeOfDay(hour: 12), minutes: 60, title: "午饭"),
    TemplateBlock(id: id(203), templateID: id(100), weekday: 2, startTime: TimeOfDay(hour: 8), minutes: 60, title: "运动"),
    TemplateBlock(id: id(204), templateID: id(100), weekday: 7, startTime: TimeOfDay(hour: 8), minutes: 60, title: "晨跑"),
    // 属于另一个模板，不应出现
    TemplateBlock(id: id(299), templateID: id(999), weekday: 1, startTime: TimeOfDay(hour: 15), minutes: 60, title: "别的模板"),
]

private func build(
    _ day: LocalDate = monday, existing: [TimeBlock] = [],
    zone: TimeZone = utc, wakeStart: TimeOfDay = TimeOfDay(hour: 7),
    wakeEnd: TimeOfDay = TimeOfDay(hour: 23), minFree: Int = 5,
    withTemplate: Bool = true
) -> DayTimeline {
    TimelineBuilder(timeZone: zone, wakeStart: wakeStart, wakeEnd: wakeEnd, minimumFreeMinutes: minFree)
        .build(
            day: day, template: withTemplate ? template : nil,
            templateBlocks: templateBlocks, existingBlocks: existing)
}

@Suite("时间线 TimelineBuilder")
struct TimelineTests {
    @Test func expandsOnlyMatchingWeekdayAndTemplate() {
        let tl = build()
        #expect(tl.entries.map { $0.block.title } == ["深度工作", "午饭"])
        #expect(tl.entries.allSatisfy { $0.origin == .template })
        let tuesday = build(ld(2027, 3, 23))
        #expect(tuesday.entries.map { $0.block.title } == ["运动"])
    }

    @Test func templateBlockBecomesConcreteTimes() {
        let tl = build()
        let work = tl.entries[0].block
        #expect(work.startsAt == utcDate(2027, 3, 22, 9, 0))
        #expect(work.endsAt == utcDate(2027, 3, 22, 11, 0))
        #expect(work.kind == .fixed)
        #expect(work.templateBlockID == id(201))
        #expect(work.day == monday)
    }

    @Test func noTemplateYieldsOnlyExistingBlocks() {
        let existing = [block(1, monday, 14, minutes: 30, title: "写作")]
        let tl = build(existing: existing, withTemplate: false)
        #expect(tl.entries.map { $0.block.title } == ["写作"])
        #expect(tl.entries[0].origin == .stored)
    }

    @Test func exceptionOverridesTemplateBlock() {
        let exception = block(
            1, monday, 10, minutes: 60, kind: .fixed, title: "深度工作（推迟）",
            templateBlockID: id(201), isException: true)
        let tl = build(existing: [exception])
        #expect(tl.entries.map { $0.block.title } == ["深度工作（推迟）", "午饭"])
        let overridden = tl.entries.first { $0.block.templateBlockID == id(201) }
        #expect(overridden?.origin == .exception)
        #expect(overridden?.block.startsAt == utcDate(2027, 3, 22, 10, 0))
        #expect(overridden?.block.endsAt == utcDate(2027, 3, 22, 11, 0))
        // 模板里原来的 09:00 版本不应再出现
        #expect(!tl.entries.contains { $0.block.startsAt == utcDate(2027, 3, 22, 9, 0) })
    }

    @Test func flexibleBlocksPassThroughUnchanged() {
        let flexible = block(1, monday, 14, minutes: 45, kind: .flexible, title: "回邮件", taskID: id(77))
        let tl = build(existing: [flexible])
        let found = tl.entries.first { $0.block.id == id(1) }
        #expect(found?.block == flexible)
        #expect(found?.origin == .stored)
    }

    @Test func blocksFromOtherDaysAreIgnored() {
        let other = block(1, ld(2027, 3, 23), 14, minutes: 45, title: "明天的")
        let tl = build(existing: [other])
        #expect(!tl.entries.contains { $0.block.id == id(1) })
    }

    @Test func entriesAreSortedByStartTime() {
        let early = block(1, monday, 6, minutes: 30, title: "早起")
        let late = block(2, monday, 20, minutes: 30, title: "晚间")
        let tl = build(existing: [late, early])
        let starts = tl.entries.map { $0.block.startsAt }
        #expect(starts == starts.sorted())
        #expect(tl.entries.first?.block.title == "早起")
        #expect(tl.entries.last?.block.title == "晚间")
    }

    @Test func freeIntervalsUseDefaultWakeWindow() {
        let tl = build()
        #expect(tl.windowStart == utcDate(2027, 3, 22, 7, 0))
        #expect(tl.windowEnd == utcDate(2027, 3, 22, 23, 0))
        // 07–09、11–12、13–23
        #expect(tl.freeIntervals.map { $0.minutes } == [120, 60, 600])
        #expect(tl.freeIntervals[0].startsAt == utcDate(2027, 3, 22, 7, 0))
        #expect(tl.freeIntervals[2].endsAt == utcDate(2027, 3, 22, 23, 0))
        #expect(tl.totalFreeMinutes == 780)
    }

    @Test func freeIntervalsRespectCustomWakeWindow() {
        let tl = build(wakeStart: TimeOfDay(hour: 8), wakeEnd: TimeOfDay(hour: 20))
        // 08–09、11–12、13–20
        #expect(tl.freeIntervals.map { $0.minutes } == [60, 60, 420])
    }

    @Test func blocksOutsideWakeWindowAreClipped() {
        let nightBefore = block(1, monday, 6, minutes: 120, title: "早班")  // 06–08
        let nightAfter = block(2, monday, 22, minutes: 120, title: "夜班")  // 22–24
        let tl = build(existing: [nightBefore, nightAfter])
        #expect(tl.freeIntervals.first?.startsAt == utcDate(2027, 3, 22, 8, 0))
        #expect(tl.freeIntervals.last?.endsAt == utcDate(2027, 3, 22, 22, 0))
    }

    @Test func tinyGapsBelowMinimumAreDropped() {
        let a = block(1, monday, 9, minutes: 60, title: "A")  // 09–10
        let b = block(2, monday, 10, 3, minutes: 57, title: "B")  // 10:03–11:00，中间只空 3 分钟
        let defaults = build(existing: [a, b], withTemplate: false)
        #expect(!defaults.freeIntervals.contains { $0.minutes == 3 })
        let permissive = build(existing: [a, b], minFree: 1, withTemplate: false)
        #expect(permissive.freeIntervals.contains { $0.minutes == 3 })
    }

    @Test func overlappingBlocksFormConflictGroup() {
        let flexible = block(1, monday, 10, 30, minutes: 60, title: "临时会议")  // 10:30–11:30，压着深度工作
        let tl = build(existing: [flexible])
        #expect(tl.conflicts.count == 1)
        #expect(tl.conflicts[0].entryIDs == [id(201), id(1)])
        #expect(!tl.conflicts[0].entryIDs.contains(id(202)))  // 午饭不冲突
    }

    @Test func touchingBlocksDoNotConflict() {
        let after = block(1, monday, 11, minutes: 60, title: "紧接着")  // 11–12，夹在深度工作和午饭之间
        let tl = build(existing: [after])
        #expect(tl.conflicts.isEmpty)
    }

    @Test func conflictsAreTransitive() {
        let a = block(1, monday, 9, minutes: 120, title: "A")  // 09–11
        let b = block(2, monday, 10, minutes: 120, title: "B")  // 10–12
        let c = block(3, monday, 11, 30, minutes: 90, title: "C")  // 11:30–13，与 B 重叠、与 A 不重叠
        let tl = build(existing: [a, b, c], withTemplate: false)
        #expect(tl.conflicts.count == 1)
        #expect(tl.conflicts[0].entryIDs == [id(1), id(2), id(3)])
    }

    @Test func freeKindBlocksNeitherOccupyNorConflict() {
        let freeBlock = block(1, monday, 9, 30, minutes: 60, kind: .free, title: "留白")  // 压着深度工作
        let tl = build(existing: [freeBlock])
        #expect(tl.conflicts.isEmpty)
        #expect(tl.entries.contains { $0.block.id == id(1) })
        #expect(tl.freeIntervals.map { $0.minutes } == [120, 60, 600])
    }

    @Test func springForwardDayInCopenhagen() {
        // 2027-03-28（周日）当天只有 23 小时
        let day = ld(2027, 3, 28)
        let tl = build(day, zone: copenhagen)
        #expect(tl.entries.count == 1)
        let run = tl.entries[0].block
        #expect(run.title == "晨跑")
        #expect(run.startsAt == utcDate(2027, 3, 28, 6, 0))  // 08:00 CEST = 06:00Z
        #expect(run.endsAt == utcDate(2027, 3, 28, 7, 0))
        // 07:00–23:00 当地都在切换之后，窗口 16 小时，减去 1 小时晨跑
        #expect(tl.windowEnd.timeIntervalSince(tl.windowStart) == 16 * 3600)
        #expect(tl.totalFreeMinutes == 16 * 60 - 60)
        #expect(tl.freeIntervals.map { $0.minutes } == [60, 840])  // 07–08 与 09–23
    }

    @Test func fallBackDayInCopenhagen() {
        // 2027-10-31（周日）当天 25 小时
        let day = ld(2027, 10, 31)
        let tl = build(day, zone: copenhagen)
        let run = tl.entries[0].block
        #expect(run.startsAt == utcDate(2027, 10, 31, 7, 0))  // 08:00 CET = 07:00Z
        #expect(run.endsAt == utcDate(2027, 10, 31, 8, 0))
        #expect(tl.windowStart == utcDate(2027, 10, 31, 6, 0))  // 07:00 CET
        #expect(tl.windowEnd == utcDate(2027, 10, 31, 22, 0))  // 23:00 CET
        #expect(tl.freeIntervals.map { $0.minutes } == [60, 840])
    }

    @Test func templateBlockDurationIsElapsedTimeAcrossDST() {
        // 周六 23:00 起 8 小时：跨过夏令时开始，墙上时间会到 08:00，但真实时长仍是 8 小时
        let overnight = TemplateBlock(
            id: id(300), templateID: id(100), weekday: 6, startTime: TimeOfDay(hour: 23),
            minutes: 480, title: "睡眠")
        let tl = TimelineBuilder(timeZone: copenhagen).build(
            day: ld(2027, 3, 27), template: template, templateBlocks: [overnight], existingBlocks: [])
        let sleep = tl.entries[0].block
        #expect(sleep.startsAt == utcDate(2027, 3, 27, 22, 0))
        #expect(sleep.endsAt.timeIntervalSince(sleep.startsAt) == 8 * 3600)
        #expect(sleep.endsAt == utcDate(2027, 3, 28, 6, 0))
        // 睡眠从 23:00 才开始，不占当天 07–23 的清醒时段
        #expect(tl.totalFreeMinutes == 16 * 60)
    }

    @Test func weekdayMatchingFollowsISOWeek() {
        // 周日是 7，不是 0
        let tl = build(ld(2027, 3, 28))
        #expect(tl.entries.map { $0.block.title } == ["晨跑"])
    }
}
