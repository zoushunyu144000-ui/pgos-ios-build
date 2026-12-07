import Foundation
import Testing
@testable import Domain

@Suite("LocalDate / DayClock / 实体编码")
struct CoreTests {
    @Test func epochDayOfKnownDates() {
        #expect(ld(1970, 1, 1).epochDay == 0)
        #expect(ld(1970, 1, 2).epochDay == 1)
        #expect(ld(1969, 12, 31).epochDay == -1)
        #expect(ld(2000, 3, 1).epochDay == 11_017)
    }

    @Test func epochDayRoundTripOverManyDays() {
        var day = ld(2024, 1, 1)
        for _ in 0..<1500 {
            let back = LocalDate(epochDay: day.epochDay)
            #expect(back == day)
            #expect(back.isValid)
            day = day.adding(days: 1)
        }
    }

    @Test func isoWeekday() {
        #expect(ld(2027, 3, 22).isoWeekday == 1)  // 周一
        #expect(ld(2027, 3, 28).isoWeekday == 7)  // 周日（欧洲夏令时开始日）
        #expect(ld(2027, 10, 31).isoWeekday == 7)  // 周日（欧洲夏令时结束日）
        #expect(ld(2026, 12, 6).isoWeekday == 7)
        #expect(ld(1970, 1, 1).isoWeekday == 4)  // 周四
    }

    @Test func leapYearsAndValidity() {
        #expect(LocalDate.isLeapYear(2028))
        #expect(LocalDate.isLeapYear(2000))
        #expect(!LocalDate.isLeapYear(1900))
        #expect(!LocalDate.isLeapYear(2027))
        #expect(ld(2028, 2, 29).isValid)
        #expect(!ld(2027, 2, 29).isValid)
        #expect(!ld(2027, 13, 1).isValid)
        #expect(!ld(2027, 4, 31).isValid)
    }

    @Test func addingDaysCrossesBoundaries() {
        #expect(ld(2027, 12, 31).adding(days: 1) == ld(2028, 1, 1))
        #expect(ld(2028, 2, 28).adding(days: 2) == ld(2028, 3, 1))
        #expect(ld(2027, 3, 1).adding(days: -1) == ld(2027, 2, 28))
        #expect(ld(2027, 3, 22).days(until: ld(2027, 3, 29)) == 7)
        #expect(ld(2027, 3, 29).days(until: ld(2027, 3, 22)) == -7)
    }

    @Test func weekAndMonthHelpers() {
        #expect(ld(2027, 3, 28).startOfISOWeek == ld(2027, 3, 22))
        #expect(ld(2027, 3, 22).startOfISOWeek == ld(2027, 3, 22))
        #expect(ld(2027, 3, 15).firstOfMonth == ld(2027, 3, 1))
        #expect(ld(2028, 2, 10).lastOfMonth == ld(2028, 2, 29))
        #expect(ld(2027, 12, 5).firstOfNextMonth == ld(2028, 1, 1))
    }

    @Test func daysRangeAndComparison() {
        let days = LocalDate.days(from: ld(2027, 2, 27), to: ld(2027, 3, 2))
        #expect(days.count == 4)
        #expect(days.last == ld(2027, 3, 2))
        #expect(LocalDate.days(from: ld(2027, 3, 2), to: ld(2027, 3, 1)).isEmpty)
        #expect(ld(2027, 3, 1) < ld(2027, 3, 2))
        #expect(ld(2026, 12, 31) < ld(2027, 1, 1))
        #expect(ld(2027, 3, 8).description == "2027-03-08")
    }

    @Test func localDateFromInstantDependsOnTimeZone() {
        let instant = utcDate(2027, 3, 27, 23, 30)
        #expect(LocalDate(date: instant, in: utc) == ld(2027, 3, 27))
        #expect(LocalDate(date: instant, in: copenhagen) == ld(2027, 3, 28))
    }

    @Test func dayClockConvertsWallClockWithDST() {
        let clock = DayClock(timeZone: copenhagen)
        // 夏令时开始前（CET，UTC+1）
        #expect(clock.date(on: ld(2027, 3, 27), minutes: 8 * 60) == utcDate(2027, 3, 27, 7, 0))
        // 夏令时开始后（CEST，UTC+2）
        #expect(clock.date(on: ld(2027, 3, 28), minutes: 8 * 60) == utcDate(2027, 3, 28, 6, 0))
        #expect(clock.minuteOfDay(of: utcDate(2027, 3, 28, 6, 0)) == 480)
    }

    @Test func dayLengthIs23And25HoursOnDSTDays() {
        let clock = DayClock(timeZone: copenhagen)
        #expect(clock.dayLength(ld(2027, 3, 28)) == 23 * 3600)
        #expect(clock.dayLength(ld(2027, 10, 31)) == 25 * 3600)
        #expect(clock.dayLength(ld(2027, 6, 1)) == 24 * 3600)
    }

    @Test func dayClockMinutesPastMidnightRollOver() {
        let clock = DayClock(timeZone: utc)
        #expect(clock.date(on: ld(2027, 3, 22), minutes: 1440) == clock.startOfDay(ld(2027, 3, 23)))
        #expect(clock.date(on: ld(2027, 3, 22), minutes: -60) == utcDate(2027, 3, 21, 23, 0))
    }

    @Test func timeOfDayConversions() {
        #expect(TimeOfDay(hour: 7).minutesSinceMidnight == 420)
        #expect(TimeOfDay(minutesSinceMidnight: 1_035) == TimeOfDay(hour: 17, minute: 15))
        #expect(TimeOfDay(hour: 8) < TimeOfDay(hour: 8, minute: 1))
    }

    @Test func entitiesSurviveJSONRoundTrip() throws {
        let task = TaskItem(
            id: id(1), title: "写周报", note: "给自己看", list: .next, goalID: id(2),
            context: "电脑", estimateMinutes: 45, energy: .high, dueOn: ld(2027, 3, 25),
            deferredCount: 2)
        let goal = Goal(
            id: id(3), parentID: id(4), horizon: .week, title: "周目标",
            metricTarget: 3, startsOn: ld(2027, 3, 22), endsOn: ld(2027, 3, 28))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let decodedTask = try decoder.decode(TaskItem.self, from: encoder.encode(task))
        let decodedGoal = try decoder.decode(Goal.self, from: encoder.encode(goal))
        #expect(decodedTask == task)
        #expect(decodedGoal == goal)
    }

    @Test func enumRawValuesMatchDatabase() {
        #expect(GoalHorizon.allCases.map(\.rawValue) == ["year", "quarter", "month", "week"])
        #expect(GTDList.allCases.map(\.rawValue) == ["inbox", "next", "waiting", "someday", "done"])
        #expect(BlockKind.allCases.map(\.rawValue) == ["fixed", "flexible", "free"])
        #expect(ItemStatus.allCases.map(\.rawValue) == ["active", "done", "dropped"])
        #expect(EnergyLevel.high.rank > EnergyLevel.medium.rank)
        #expect(EnergyLevel.medium.rank > EnergyLevel.low.rank)
    }

    @Test func timeBlockAndEntryDurations() {
        let b = block(1, ld(2027, 3, 22), 9, minutes: 90)
        #expect(b.durationMinutes == 90)
        let open = TimeEntry(id: id(2), startedAt: at(ld(2027, 3, 22), 9))
        #expect(open.closedSeconds == nil)
        let bad = TimeEntry(id: id(3), startedAt: at(ld(2027, 3, 22), 9), endedAt: at(ld(2027, 3, 22), 9))
        #expect(bad.closedSeconds == nil)
        #expect(entry(4, ld(2027, 3, 22), 9, minutes: 5).closedSeconds == 300)
    }
}
