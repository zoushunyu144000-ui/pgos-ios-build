import Foundation

// Build 29：时间记录 + 时间类别。
// 一个类别 = 一种颜色；每段时间只算一个类别。花在目标上的时间同时算进目标和目标所属的类别。
// 实际时间从这些地方来（后面的盖前面的）：生活必需按计划算 → 打勾完成按计划那段 → 计时完成按真实那段 → 补记 / 现在在做。
// 过去了、没打勾的安排算「没确认」，不算做了；什么都没有的时间是「没记录」，点一下补上。

struct TimeCategory: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Palette.choices 的序号
    var color: Int
    /// 这个类别算「浪费」（复盘里单独标出来）
    var waste: Bool? = nil

    var isWaste: Bool { waste == true }
    var palette: Palette { Palette.choice(color) }

    static let workID = UUID(uuidString: "C0A7E601-0000-4000-8000-000000000001")!
    static let growID = UUID(uuidString: "C0A7E601-0000-4000-8000-000000000002")!
    static let lifeID = UUID(uuidString: "C0A7E601-0000-4000-8000-000000000003")!
    static let restID = UUID(uuidString: "C0A7E601-0000-4000-8000-000000000004")!
    static let wasteID = UUID(uuidString: "C0A7E601-0000-4000-8000-000000000005")!

    /// 默认 5 类，名字、颜色都能改，也能加、能删
    static let defaults: [TimeCategory] = [
        TimeCategory(id: workID, name: "工作", color: 8),
        TimeCategory(id: growID, name: "成长", color: 2),
        TimeCategory(id: lifeID, name: "生活必需", color: 9),
        TimeCategory(id: restID, name: "休息娱乐", color: 4),
        TimeCategory(id: wasteID, name: "浪费", color: 10, waste: true),
    ]
}

/// 一段记下来的时间（补记，或「现在在做」停下时自动记）
struct TimeLog: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var day: String
    var start: Int
    var end: Int
    var title: String
    var categoryID: UUID?
    /// "now" 现在在做；"fill" 补记
    var source: String? = nil

    var minutes: Int { end - start }
}

/// 正在做、还没停的事（开始下一件或点「停」时记下来）
struct NowDoing: Codable, Sendable, Hashable {
    var title: String
    var categoryID: UUID?
    var startedAt: Date
}

/// 一天（或几天）的时间账
struct DayBook {
    /// 按类别的实际分钟（nil = 未分类）
    var actual: [UUID?: Int] = [:]
    /// 到现在为止计划的分钟（按类别）
    var planned: [UUID?: Int] = [:]
    /// 没记录的时间段（≥ 15 分钟）
    var gaps: [(Int, Int)] = []
    /// 过去了、没打勾、没跳过的安排
    var unconfirmed: [Occ] = []
    /// Build 30：打了勾、没记实际时间的（补记时点「按计划」或「改时间」）
    var noActual: [Occ] = []
    var overrun = 0
    var late = 0
    var skipped = 0

    var unlogged: Int { gaps.reduce(0) { $0 + $1.1 - $1.0 } }
    var actualTotal: Int { actual.values.reduce(0, +) }
    var needsFill: Bool { !gaps.isEmpty || !unconfirmed.isEmpty || !noActual.isEmpty }

    mutating func add(_ o: DayBook) {
        for (k, v) in o.actual { actual[k, default: 0] += v }
        for (k, v) in o.planned { planned[k, default: 0] += v }
        overrun += o.overrun; late += o.late; skipped += o.skipped
    }
}

extension AppStore {
    var categories: [TimeCategory] { data.categories ?? TimeCategory.defaults }

    func category(_ id: UUID?) -> TimeCategory? { id.flatMap { i in categories.first { $0.id == i } } }

    /// 类别还在才算（删掉的类别当未分类）
    private func live(_ id: UUID?) -> UUID? { category(id)?.id }

    func categoryName(_ id: UUID?) -> String { category(id)?.name ?? "未分类" }

    /// 名字一样的上一次用的类别（同名的事不用再选）
    func sameNameCategory(_ title: String) -> UUID? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let l = (data.logs ?? []).last(where: { $0.title == t && live($0.categoryID) != nil }) { return l.categoryID }
        if let x = data.tasks.last(where: { $0.title == t && live($0.categoryID) != nil }) { return x.categoryID }
        if let x = data.appointments.last(where: { $0.title == t && live($0.categoryID) != nil }) { return x.categoryID }
        if let x = data.blocks.first(where: { $0.title == t && live($0.categoryID) != nil }) { return x.categoryID }
        return nil
    }

    func goalCategoryID(_ g: Goal?) -> UUID? {
        guard let g else { return nil }
        return live(g.categoryID) ?? live(TimeCategory.growID)
    }

    /// 这段安排算哪个类别：自己选的 > 目标的 > 种类默认 > 同名的上一次
    func categoryID(for o: Occ) -> UUID? {
        switch o.kind {
        case .fixed, .life, .grow:
            if let c = live(data.blocks.first(where: { $0.id == o.sourceID })?.categoryID) { return c }
            if o.kind == .grow { return goalCategoryID(goal(o.goalID)) ?? live(TimeCategory.growID) }
            return live(o.kind == .fixed ? TimeCategory.workID : TimeCategory.lifeID)
        case .appt:
            return live(data.appointments.first(where: { $0.id == o.sourceID })?.categoryID) ?? sameNameCategory(o.title)
        case .task:
            let t = data.tasks.first { $0.id == o.sourceID }
            if let c = live(t?.categoryID) { return c }
            if let g = goal(t?.goalID ?? o.goalID) { return goalCategoryID(g) }
            return sameNameCategory(o.title)
        }
    }

    /// 安排上自己选的类别（nil = 没选，跟默认走）
    func explicitCategory(for o: Occ) -> UUID? {
        switch o.kind {
        case .fixed, .life, .grow: return live(data.blocks.first { $0.id == o.sourceID }?.categoryID)
        case .appt: return live(data.appointments.first { $0.id == o.sourceID }?.categoryID)
        case .task: return live(data.tasks.first { $0.id == o.sourceID }?.categoryID)
        }
    }

    func categoryID(for c: Completion, items: [Occ]) -> UUID? {
        if let o = items.first(where: { $0.key == c.key }) { return categoryID(for: o) }
        if let id = c.taskID, let t = data.tasks.first(where: { $0.id == id }) { return categoryID(for: occ(for: t)) }
        if let g = goal(c.goalID) { return goalCategoryID(g) }
        return sameNameCategory(c.title)
    }

    /// 改类别：每周固定的整条一起改，约定和事项只改这一件。可撤销。
    func setCategory(_ o: Occ, _ id: UUID?) {
        let name = categoryName(id)
        switch o.kind {
        case .fixed, .life, .grow:
            guard var b = data.blocks.first(where: { $0.id == o.sourceID }) else { return }
            b.categoryID = id
            commit("类别改成\(name)", upserts: [.block(b)])
        case .appt:
            guard var a = data.appointments.first(where: { $0.id == o.sourceID }) else { return }
            a.categoryID = id
            commit("类别改成\(name)", upserts: [.appointment(a)])
        case .task:
            guard var t = data.tasks.first(where: { $0.id == o.sourceID }) else { return }
            t.categoryID = id
            commit("类别改成\(name)", upserts: [.task(t)])
        }
    }

    func saveCategories(_ list: [TimeCategory], title: String = "改时间类别") {
        commit(title, upserts: [.categories(list)])
    }

    // MARK: 记录

    func logs(on day: String) -> [TimeLog] {
        (data.logs ?? []).filter { $0.day == day && $0.end > $0.start }.sorted { $0.start < $1.start }
    }

    @discardableResult
    func addLog(day: String, start: Int, end: Int, title: String, categoryID: UUID?, source: String = "fill") -> Bool {
        guard end > start else { return false }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = t.isEmpty ? categoryName(categoryID) : t
        let log = TimeLog(day: day, start: max(0, start), end: min(24 * 60, end), title: name, categoryID: categoryID, source: source)
        commit("记下：\(name) \(Cal.dur(log.minutes))", upserts: [.log(log)])
        return true
    }

    /// 改实际时间的半屏：记过实际时间的用记下的，没记过的用计划时间
    func actualRoute(_ o: Occ) -> SheetRoute {
        let r = actualRange(o.key) ?? (o.start, o.end)
        return .actual(o, r.0, r.1)
    }

    // MARK: Build 30：几点起床

    /// 这天问过几点起床没有（问过就不再问）
    func wakeAsked(_ day: String) -> Bool { (data.logs ?? []).contains { $0.day == day && $0.source == "wake" } }

    /// 这一段是这天第一段、从起床时间开始、还没问过几点起床
    func asksWake(day: String, start: Int) -> Bool { start == data.awakeStart && !wakeAsked(day) }

    /// 记下几点起床：之前算睡觉（生活必需），不算没记录
    func setWake(day: String, at m: Int) {
        let s = data.awakeStart
        let log = TimeLog(day: day, start: s, end: max(s, min(24 * 60, m)), title: "睡觉",
                          categoryID: live(TimeCategory.lifeID), source: "wake")
        commit(m > s ? "\(Cal.hm(m)) 起床，之前记成睡觉" : "\(Cal.hm(s)) 就起床了", upserts: [.log(log)])
    }

    func updateLog(_ l: TimeLog) { commit("改记录：\(l.title)", upserts: [.log(l)]) }
    func deleteLog(_ l: TimeLog) { commit("删记录：\(l.title)", deletes: [.log(l)]) }

    /// 现在在做：开始新的就把上一件记下来
    func startDoing(title: String, categoryID: UUID?) {
        stopDoing()
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        setDoing(NowDoing(title: t.isEmpty ? categoryName(categoryID) : t, categoryID: categoryID, startedAt: now))
    }

    /// 停下「现在在做」，按天记下来（跨过半夜的拆成两段）。返回记了几分钟。
    @discardableResult
    func stopDoing() -> Int {
        guard let d = data.doing else { return 0 }
        setDoing(nil)
        let end = now
        var ups: [Entity] = []
        var cursor = d.startedAt
        while cursor < end {
            let next = Cal.add(Cal.cal.startOfDay(for: cursor), days: 1)
            let segEnd = min(end, next)
            let s = Cal.minute(cursor)
            let e = segEnd >= next ? 24 * 60 : Cal.minute(segEnd)
            if e - s >= 1 {
                ups.append(.log(TimeLog(day: Cal.key(cursor), start: s, end: e, title: d.title, categoryID: d.categoryID, source: "now")))
            }
            cursor = segEnd
        }
        let total = max(0, Int(end.timeIntervalSince(d.startedAt) / 60))
        guard !ups.isEmpty else { return 0 }
        commit("记下：\(d.title) \(Cal.dur(max(1, total)))", upserts: ups)
        return total
    }

    func doingMinutes(at t: Date) -> Int {
        guard let d = data.doing else { return 0 }
        return max(0, Int(t.timeIntervalSince(d.startedAt) / 60))
    }

    /// 最近记过的几个名字（「现在在做」里一点就能用）
    var recentLogTitles: [String] {
        var seen = Set<String>(), out: [String] = []
        for l in (data.logs ?? []).reversed() where !seen.contains(l.title) {
            seen.insert(l.title); out.append(l.title)
            if out.count == 6 { break }
        }
        return out
    }

    // MARK: 时间账

    /// 一天的时间账（今天只算到现在）
    func book(_ date: Date) -> DayBook {
        let k = Cal.key(date), today = Cal.key(now)
        var b = DayBook()
        guard k <= today else { return b }
        // Build 31：开始用之前的日子不算（不然「没记录」会把装 App 之前的几天都算进去）
        var firstMinute = 0
        if let f = data.startedUsing {
            let fk = Cal.key(f)
            if k < fk { return b }
            if k == fk && data.startedFresh == true { firstMinute = Cal.minute(f) }
        }
        let items = day(date).items
        let nowMin = Cal.minute(now)
        let closed = k < today ? 24 * 60 : nowMin
        let dayStart = Cal.cal.startOfDay(for: date)
        func minute(_ t: Date) -> Int { min(24 * 60, max(0, Int(t.timeIntervalSince(dayStart) / 60))) }
        var cat = [UUID?](repeating: nil, count: 24 * 60)
        var filled = [Bool](repeating: false, count: 24 * 60)
        var pending = [Bool](repeating: false, count: 24 * 60)
        func paint(_ s: Int, _ e: Int, _ c: UUID?) {
            let a = max(0, s), z = min(24 * 60, e)
            guard z > a else { return }
            for m in a..<z { cat[m] = c; filled[m] = true }
        }
        let open = items.filter { disposition($0.key, day: k, start: $0.start) == nil }
        for o in open where o.end <= closed && o.end > firstMinute { b.planned[categoryID(for: o), default: 0] += o.minutes }
        // 生活必需：过去了就按计划算
        for o in open where o.kind == .life { paint(o.start, min(o.end, closed), categoryID(for: o)) }
        let comps = data.completions.filter { $0.day == k }
        for c in comps where c.startedAt == nil {
            if let o = items.first(where: { $0.key == c.key }) { paint(o.start, o.end, categoryID(for: c, items: items)) }
        }
        for c in comps {
            guard let s0 = c.startedAt else { continue }
            let s = minute(s0), e = minute(c.endedAt ?? s0)
            paint(s, e, categoryID(for: c, items: items))
            if let m = c.minutes, m > c.plannedMinutes + 5 { b.overrun += 1 }
            if let o = items.first(where: { $0.key == c.key }), s > o.start + 10 { b.late += 1 }
        }
        for l in logs(on: k) { paint(l.start, l.end, l.categoryID) }
        var running: String?
        if k == today {
            if let f = data.focus, f.day == k {
                running = f.key
                let o = items.first { $0.key == f.key }
                let c = o.map { categoryID(for: $0) } ?? goalCategoryID(goal(f.goalID))
                paint(minute(f.startedAt), nowMin, c)
            }
            if let d = data.doing { paint(minute(d.startedAt), nowMin, d.categoryID) }
        }
        for o in open where o.kind != .life && o.end <= closed && o.end > firstMinute && o.key != running && !isDone(o.key) {
            b.unconfirmed.append(o)
            let a = max(0, o.start), z = min(24 * 60, o.end)
            if z > a { for m in a..<z where !filled[m] { pending[m] = true } }
        }
        for o in open where o.kind != .life && o.end <= closed && o.key != running {
            if let c = completion(o.key), c.startedAt == nil { b.noActual.append(o) }
        }
        b.skipped = (data.occurrenceDispositions ?? []).filter { $0.day == k && $0.status == .skipped }.count
        for m in 0..<(24 * 60) where filled[m] { b.actual[cat[m], default: 0] += 1 }
        let lo = max(data.awakeStart, firstMinute), hi = min(closed, data.awakeEnd)
        if hi > lo {
            var run: Int?
            for m in lo..<hi {
                if !filled[m] && !pending[m] {
                    if run == nil { run = m }
                } else if let r = run {
                    if m - r >= 15 { b.gaps.append((r, m)) }
                    run = nil
                }
            }
            if let r = run, hi - r >= 15 { b.gaps.append((r, hi)) }
        }
        return b
    }

    /// 从 from 起 days 天合在一起的账（没记录的分钟也合在一起）
    func book(from: Date, days: Int) -> (book: DayBook, unlogged: Int, unconfirmed: Int) {
        var total = DayBook(), unlogged = 0, unconfirmed = 0
        for i in 0..<max(0, days) {
            let b = book(Cal.add(from, days: i))
            total.add(b)
            unlogged += b.unlogged
            unconfirmed += b.unconfirmed.count
        }
        return (total, unlogged, unconfirmed)
    }

    /// 给 AI 看的时间账（最近 7 天 + 今天没记录的）
    func timeContext() -> String {
        func line(_ m: [UUID?: Int]) -> String {
            let parts = m.filter { $0.value > 0 }.sorted { $0.value > $1.value }
                .map { "\(categoryName($0.key)) \(Cal.dur($0.value))" }
            return parts.isEmpty ? "无" : parts.joined(separator: "，")
        }
        let start = Cal.add(Cal.cal.startOfDay(for: now), days: -6)
        let w = book(from: start, days: 7)
        let names = categories.map { $0.name + ($0.isWaste ? "（算浪费）" : "") }.joined(separator: "、")
        var s = "时间类别：\(names)\n"
        s += "最近 7 天实际时间：\(line(w.book.actual))；没记录 \(Cal.dur(w.unlogged))；没确认 \(w.unconfirmed) 件\n"
        s += "最近 7 天计划时间（到现在为止）：\(line(w.book.planned))\n"
        s += "最近 7 天：超时 \(w.book.overrun) 次，晚开始 \(w.book.late) 次，跳过 \(w.book.skipped) 次\n"
        let t = book(now)
        if !t.gaps.isEmpty {
            s += "今天没记录的时间段：" + t.gaps.map { Cal.hm($0.0) + "–" + Cal.hm($0.1) }.joined(separator: "、") + "\n"
        }
        if let d = data.doing { s += "现在在做：\(d.title)（\(categoryName(d.categoryID))），已 \(Cal.dur(max(1, doingMinutes(at: now))))\n" }
        return s
    }
}
