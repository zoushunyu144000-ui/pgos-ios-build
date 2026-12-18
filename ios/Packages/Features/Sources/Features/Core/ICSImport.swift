import Foundation

/// Build 35：导入 .ics 日历文件（学校课表、公司排班、别的日历 App 导出的）
/// - 每周重复的 → 每周固定行程（从今天开始，不补过去）
/// - 只发生一次的、还没过去的 → 约定
/// - 全天的、已经过去的、一年以后的 → 跳过
enum ICSImport {
    struct Result {
        var weekly: [TemplateBlock] = []
        var once: [Appointment] = []
        var skipped = 0
        var isEmpty: Bool { weekly.isEmpty && once.isEmpty }
    }

    static func parse(_ text: String, now: Date) -> Result {
        var result = Result()
        let today = Cal.key(now)
        let horizon = Cal.key(Cal.add(now, days: 365))
        var seen = Set<String>()
        for ev in events(in: text) {
            guard let title = ev["SUMMARY"].map(unescape), !title.isEmpty,
                  let startRaw = ev["DTSTART"], let start = date(startRaw.value, params: startRaw.params) else { result.skipped += 1; continue }
            if startRaw.params["VALUE"] == "DATE" || startRaw.value.count == 8 { result.skipped += 1; continue }
            var end: Date?
            if let e = ev["DTEND"] { end = date(e.value, params: e.params) }
            if end == nil, let d = ev["DURATION"]?.value { end = start.addingTimeInterval(duration(d)) }
            let endDate = end ?? start.addingTimeInterval(3600)
            let s = Cal.minute(start)
            var e = Cal.cal.isDate(endDate, inSameDayAs: start) ? Cal.minute(endDate) : 24 * 60
            if e <= s { e = min(24 * 60, s + 60) }
            let name = String(title.prefix(40))
            if let rule = ev["RRULE"]?.value, rule.uppercased().contains("FREQ=WEEKLY") {
                if let until = part(rule, "UNTIL"), let u = date(until, params: [:]), Cal.key(u) < today { result.skipped += 1; continue }
                let days = weekdays(rule) ?? [Cal.weekday(start)]
                let sig = "w|\(name)|\(days)|\(s)|\(e)"
                guard seen.insert(sig).inserted else { continue }
                result.weekly.append(TemplateBlock(kind: .fixed, title: name, days: days.sorted(), start: s, end: e))
            } else if ev["RRULE"] == nil {
                let day = Cal.key(start)
                guard day >= today, day <= horizon else { result.skipped += 1; continue }
                let sig = "o|\(name)|\(day)|\(s)"
                guard seen.insert(sig).inserted else { continue }
                result.once.append(Appointment(title: name, day: day, start: s, end: e))
            } else {
                // 每天、每月这类重复先不导
                result.skipped += 1
            }
        }
        return result
    }

    // MARK: 读文件

    private struct Field { var value: String; var params: [String: String] }

    /// 把 VEVENT 拆成「名字 → 值」，折行的接回去
    private static func events(in text: String) -> [[String: Field]] {
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty { lines[lines.count - 1] += raw.dropFirst() }
            else { lines.append(raw) }
        }
        var out: [[String: Field]] = []
        var cur: [String: Field]?
        for line in lines {
            if line == "BEGIN:VEVENT" { cur = [:]; continue }
            if line == "END:VEVENT" { if let c = cur { out.append(c) }; cur = nil; continue }
            guard cur != nil, let colon = line.firstIndex(of: ":") else { continue }
            let head = line[..<colon].split(separator: ";").map(String.init)
            guard let name = head.first?.uppercased() else { continue }
            var params: [String: String] = [:]
            for p in head.dropFirst() {
                let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            }
            if cur?[name] == nil { cur?[name] = Field(value: String(line[line.index(after: colon)...]), params: params) }
        }
        return out
    }

    private static func date(_ v: String, params: [String: String]) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        var s = v
        if s.hasSuffix("Z") { s.removeLast(); f.timeZone = TimeZone(identifier: "UTC") }
        else if let tz = params["TZID"], let zone = TimeZone(identifier: tz) { f.timeZone = zone }
        else { f.timeZone = Cal.cal.timeZone }
        for fmt in ["yyyyMMdd'T'HHmmss", "yyyyMMdd'T'HHmm", "yyyyMMdd"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// PT1H30M、P1D 这类
    private static func duration(_ v: String) -> TimeInterval {
        var total: TimeInterval = 0, num = ""
        var inTime = false
        for ch in v.uppercased() {
            if ch.isNumber { num.append(ch); continue }
            let n = Double(num) ?? 0
            switch ch {
            case "T": inTime = true
            case "W": total += n * 7 * 86400
            case "D": total += n * 86400
            case "H": total += n * 3600
            case "M": total += inTime ? n * 60 : n * 30 * 86400
            case "S": total += n
            default: break
            }
            num = ""
        }
        return total > 0 ? total : 3600
    }

    private static func part(_ rule: String, _ key: String) -> String? {
        rule.split(separator: ";").map(String.init).first { $0.uppercased().hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
    }

    /// BYDAY=MO,WE → [0, 2]（周一是 0）
    private static func weekdays(_ rule: String) -> [Int]? {
        guard let by = part(rule, "BYDAY") else { return nil }
        let map = ["MO": 0, "TU": 1, "WE": 2, "TH": 3, "FR": 4, "SA": 5, "SU": 6]
        let days = by.split(separator: ",").compactMap { map[String($0.suffix(2)).uppercased()] }
        return days.isEmpty ? nil : Array(Set(days))
    }

    private static func unescape(_ f: Field) -> String {
        f.value.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";").replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespaces)
    }
}
