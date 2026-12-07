import Foundation

/// 「某一天」的日历日期（年-月-日），不带时区，避免时区/夏令时导致的跨天错误。
/// 与数据库 `date` 类型一一对应。需要具体时刻时，用 `DayClock` 配合显式 `TimeZone` 转换。
public struct LocalDate: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    /// 不做合法性校验；需要时用 `isValid` 自行检查。
    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// 由「自 1970-01-01 起的天数」构造（公历推算，Howard Hinnant 算法）。
    public init(epochDay: Int) {
        let z = epochDay + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(year: y + (m <= 2 ? 1 : 0), month: m, day: d)
    }

    /// 取某个时刻在指定时区下的日历日期。
    public init(date: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// 自 1970-01-01 起的天数（1970-01-01 为 0）。
    public var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        default: return isLeapYear(year) ? 29 : 28
        }
    }

    public var isValid: Bool {
        month >= 1 && month <= 12 && day >= 1 && day <= LocalDate.daysInMonth(year: year, month: month)
    }

    /// ISO 星期：1 = 周一 … 7 = 周日。
    public var isoWeekday: Int {
        // 1970-01-01 是周四（ISO 4）。
        let r = ((epochDay % 7) + 7) % 7
        return (r + 3) % 7 + 1
    }

    public func adding(days: Int) -> LocalDate {
        LocalDate(epochDay: epochDay + days)
    }

    /// 从自己到 other 相隔的天数（other 更晚则为正）。
    public func days(until other: LocalDate) -> Int {
        other.epochDay - epochDay
    }

    /// 所在 ISO 周的周一。
    public var startOfISOWeek: LocalDate {
        adding(days: -(isoWeekday - 1))
    }

    public var firstOfMonth: LocalDate {
        LocalDate(year: year, month: month, day: 1)
    }

    public var lastOfMonth: LocalDate {
        LocalDate(year: year, month: month, day: LocalDate.daysInMonth(year: year, month: month))
    }

    /// 下个月 1 号。
    public var firstOfNextMonth: LocalDate {
        month == 12
            ? LocalDate(year: year + 1, month: 1, day: 1)
            : LocalDate(year: year, month: month + 1, day: 1)
    }

    /// 闭区间 from…to 内的每一天；to 早于 from 时为空。
    public static func days(from: LocalDate, to: LocalDate) -> [LocalDate] {
        let a = from.epochDay
        let b = to.epochDay
        if b < a { return [] }
        return (a...b).map { LocalDate(epochDay: $0) }
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    /// 形如 `2027-03-28`。
    public var description: String {
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }
}
