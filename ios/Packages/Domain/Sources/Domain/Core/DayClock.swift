import Foundation

/// 把「某天 + 墙上钟点」转成具体时刻（`Date`），并反向取日期。
/// 全部通过显式 `TimeZone` 计算，因此夏令时切换日（23 或 25 小时）也正确。
public struct DayClock: Sendable {
    public let timeZone: TimeZone
    private let calendar: Calendar

    public init(timeZone: TimeZone) {
        self.timeZone = timeZone
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        self.calendar = c
    }

    /// `day` 当天从 0 点起第 `minutes` 分钟的墙上时间。
    /// minutes 允许超过 1440 或为负，会按天顺延（例如 1440 = 次日 0 点）。
    public func date(on day: LocalDate, minutes: Int) -> Date {
        let shift = Int((Double(minutes) / 1440.0).rounded(.down))
        let rem = minutes - shift * 1440
        let d = day.adding(days: shift)
        var c = DateComponents()
        c.year = d.year
        c.month = d.month
        c.day = d.day
        c.hour = rem / 60
        c.minute = rem % 60
        c.second = 0
        if let result = calendar.date(from: c) {
            return result
        }
        // 兜底（正常不会走到）：按 UTC 推算，保证不崩溃。
        return Date(timeIntervalSince1970: Double(d.epochDay) * 86_400 + Double(rem) * 60)
    }

    /// 某天 0 点的时刻。
    public func startOfDay(_ day: LocalDate) -> Date {
        date(on: day, minutes: 0)
    }

    /// 某天实际时长（秒）：夏令时切换日为 23 或 25 小时。
    public func dayLength(_ day: LocalDate) -> TimeInterval {
        startOfDay(day.adding(days: 1)).timeIntervalSince(startOfDay(day))
    }

    public func localDate(of date: Date) -> LocalDate {
        LocalDate(date: date, in: timeZone)
    }

    /// 某时刻在当地的「当天第几分钟」。
    public func minuteOfDay(of date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
