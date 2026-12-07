import Foundation
@testable import Domain

let utc = TimeZone(identifier: "UTC")!
/// 有夏令时的时区：2027-03-28 02:00→03:00（当天 23 小时），2027-10-31 03:00→02:00（当天 25 小时）。
let copenhagen = TimeZone(identifier: "Europe/Copenhagen")!

/// 固定的测试 UUID：id(1) = 00000000-0000-0000-0000-000000000001
func id(_ n: Int) -> UUID {
    let s = String(n)
    let padded = String(repeating: "0", count: 12 - s.count) + s
    return UUID(uuidString: "00000000-0000-0000-0000-" + padded)!
}

/// 用 UTC 时间构造 Date。
func utcDate(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    var comps = DateComponents()
    comps.year = y
    comps.month = m
    comps.day = d
    comps.hour = hour
    comps.minute = minute
    comps.second = 0
    return c.date(from: comps)!
}

/// UTC 日期 + 墙上钟点（UTC 时区下）。
func at(_ day: LocalDate, _ hour: Int, _ minute: Int = 0) -> Date {
    DayClock(timeZone: utc).date(on: day, minutes: hour * 60 + minute)
}

func ld(_ y: Int, _ m: Int, _ d: Int) -> LocalDate {
    LocalDate(year: y, month: m, day: d)
}

func block(
    _ n: Int, _ day: LocalDate, _ startHour: Int, _ startMinute: Int = 0, minutes: Int,
    kind: BlockKind = .flexible, title: String = "块", taskID: UUID? = nil, goalID: UUID? = nil,
    practiceID: UUID? = nil, templateBlockID: UUID? = nil, isException: Bool = false
) -> TimeBlock {
    let start = at(day, startHour, startMinute)
    return TimeBlock(
        id: id(n), day: day, startsAt: start, endsAt: start.addingTimeInterval(Double(minutes) * 60),
        kind: kind, title: title, templateBlockID: templateBlockID, isException: isException,
        taskID: taskID, goalID: goalID, practiceID: practiceID)
}

func entry(
    _ n: Int, _ day: LocalDate, _ hour: Int, _ minute: Int = 0, minutes: Int,
    taskID: UUID? = nil, blockID: UUID? = nil
) -> TimeEntry {
    let start = at(day, hour, minute)
    return TimeEntry(
        id: id(n), startedAt: start, endedAt: start.addingTimeInterval(Double(minutes) * 60),
        taskID: taskID, timeBlockID: blockID)
}
