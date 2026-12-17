import Foundation

enum Cal {
    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = .current
        return c
    }

    static func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    static func date(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return Date() }
        return d
    }

    /// 0 = 周一 … 6 = 周日
    static func weekday(_ d: Date) -> Int { (cal.component(.weekday, from: d) + 5) % 7 }

    static func monday(of d: Date) -> Date {
        let s = cal.startOfDay(for: d)
        return cal.date(byAdding: .day, value: -weekday(s), to: s) ?? s
    }

    static func add(_ d: Date, days: Int) -> Date { cal.date(byAdding: .day, value: days, to: d) ?? d }
    static func minute(_ d: Date) -> Int { cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d) }
    static func dayNumber(_ d: Date) -> Int { cal.component(.day, from: d) }
    static func month(_ d: Date) -> Int { cal.component(.month, from: d) }
    static func year(_ d: Date) -> Int { cal.component(.year, from: d) }
    static func md(_ d: Date) -> String { "\(month(d))月\(dayNumber(d))日" }

    static let dayNames = ["一", "二", "三", "四", "五", "六", "日"]

    static func hm(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }
    static func hShort(_ m: Int) -> String { m % 60 == 0 ? "\(m / 60)" : String(format: "%d:%02d", m / 60, m % 60) }
    static func dur(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        if h > 0 && r > 0 { return "\(h) 小时 \(r) 分" }
        if h > 0 { return "\(h) 小时" }
        return "\(r) 分钟"
    }
    static func daysText(_ ds: [Int]) -> String {
        let s = ds.sorted()
        if s == [0, 1, 2, 3, 4] { return "工作日" }
        if s == [5, 6] { return "周末" }
        if s.count == 7 { return "每天" }
        return s.map { "周" + dayNames[$0] }.joined(separator: "、")
    }
}

enum OccKind: String, Codable, Sendable { case fixed, life, grow, appt, task }

/// 某一天里的一段时间（模板展开 + 约定 + 排了时间的事项）
struct Occ: Identifiable, Hashable, Sendable {
    var id: String { key + "#\(start)" }
    let key: String
    let kind: OccKind
    let title: String
    let emoji: String
    var start: Int
    var end: Int
    let day: String
    let sourceID: UUID
    let goalID: UUID?
    let plannedMinutes: Int
    var trimmedBy: String?
    var lostMinutes = 0
    var conflictWith: String?
    var half = false
    /// 自己挑的颜色（Palette.choices 的序号）
    var color: Int? = nil

    var minutes: Int { end - start }
}

struct Issue: Identifiable, Hashable, Sendable {
    let id = UUID()
    let day: String
    let title: String
    let detail: String
}

enum Schedule {
    /// 从 [s, e) 里减掉 cuts 覆盖的部分
    static func subtract(_ s: Int, _ e: Int, _ cuts: [(Int, Int)]) -> [(Int, Int)] {
        var seg = [(s, e)]
        for c in cuts {
            seg = seg.flatMap { (a, b) -> [(Int, Int)] in
                if c.1 <= a || c.0 >= b { return [(a, b)] }
                return [(a, min(b, c.0)), (max(a, c.1), b)].filter { $0.1 - $0.0 > 0 }
            }
        }
        return seg
    }

    /// 规则：约定不覆盖固定行程（并排、标冲突）；约定只裁掉目标时间里重叠的那一段；生活必需被占用要标出来，不删除。
    static func build(day: Date, data: AppData) -> (items: [Occ], issues: [Issue]) {
        let k = Cal.key(day), wi = Cal.weekday(day)
        var cuts: [Occ] = []
        for a in data.appointments where a.day == k {
            cuts.append(Occ(key: "a:" + a.id.uuidString, kind: .appt, title: a.title, emoji: Icons.shown(a.emoji, a.title), start: a.start, end: a.end,
                            day: k, sourceID: a.id, goalID: nil, plannedMinutes: a.end - a.start, color: a.color))
        }
        for t in data.tasks where t.day == k {
            if let s = t.start, let e = t.end, e > s {
                cuts.append(Occ(key: "t:" + t.id.uuidString, kind: .task, title: t.title, emoji: Icons.shown(t.emoji, t.title), start: s, end: e,
                                day: k, sourceID: t.id, goalID: t.goalID, plannedMinutes: e - s, color: t.color))
            }
        }
        var out: [Occ] = []
        var issues: [Issue] = []
        for template in data.blocks where template.days.contains(wi) && template.end > template.start && (template.since ?? "") <= k {
            // Build 34：这一天单独改过时间的，用改过的
            var b = template
            (b.start, b.end) = template.span(on: k)
            if b.kind == .grow {
                guard let gid = b.goalID, let g = data.goals.first(where: { $0.id == gid }), g.status == .active else { continue }
            }
            let key = "b:\(b.id.uuidString):\(k)"
            let over = cuts.indices.filter { cuts[$0].start < b.end && b.start < cuts[$0].end }
            var o = Occ(key: key, kind: b.kind == .fixed ? .fixed : b.kind == .life ? .life : .grow, title: b.title, emoji: Icons.shown(b.emoji, b.title),
                        start: b.start, end: b.end, day: k, sourceID: b.id, goalID: b.goalID, plannedMinutes: b.end - b.start, color: b.color)
            switch b.kind {
            case .fixed:
                for i in over {
                    cuts[i].half = true
                    cuts[i].conflictWith = b.title
                    o.conflictWith = cuts[i].title
                    issues.append(Issue(day: k, title: "\(cuts[i].title) 和 \(b.title) 重叠", detail: "\(Cal.hm(cuts[i].start))–\(Cal.hm(cuts[i].end))，固定行程不会被自动挪走"))
                }
                out.append(o)
            case .life:
                if let i = over.first {
                    o.conflictWith = cuts[i].title
                    issues.append(Issue(day: k, title: "\(b.title) 被 \(cuts[i].title) 占了", detail: "生活必需不会被删掉，要你决定怎么安排"))
                }
                out.append(o)
            case .grow:
                let segs = subtract(b.start, b.end, over.map { (cuts[$0].start, cuts[$0].end) }).filter { $0.1 - $0.0 >= 15 }
                let kept = segs.reduce(0) { $0 + $1.1 - $1.0 }
                let lost = (b.end - b.start) - kept
                let by = over.first.map { cuts[$0].title }
                if lost > 0 {
                    issues.append(Issue(day: k, title: "\(b.title) 被 \(by ?? "其他安排") 占了 \(Cal.dur(lost))",
                                        detail: segs.isEmpty ? "这次整段做不了，可以挪到其他空闲" : "只剩 " + segs.map { "\(Cal.hm($0.0))–\(Cal.hm($0.1))" }.joined(separator: "、")))
                }
                for s in segs {
                    var x = o
                    x.start = s.0
                    x.end = s.1
                    if lost > 0 { x.trimmedBy = by; x.lostMinutes = lost }
                    out.append(x)
                }
            }
        }
        out.append(contentsOf: cuts)
        out.sort { $0.start != $1.start ? $0.start < $1.start : ($0.kind == .fixed && $1.kind != .fixed) }
        return (out, issues)
    }

    /// 空闲：清醒时间里没有任何安排（生活必需也不算空闲）
    static func gaps(_ items: [Occ], awake: (Int, Int), min: Int = 15) -> [(Int, Int)] {
        guard awake.0 < awake.1 else { return [] }
        var c = awake.0
        var g: [(Int, Int)] = []
        for x in items.sorted(by: { $0.start < $1.start }) {
            if x.start >= awake.1 { break }
            if x.start - c >= min { g.append((c, x.start)) }
            c = max(c, x.end)
        }
        if awake.1 - c >= min { g.append((c, awake.1)) }
        return g
    }
}
