import Foundation

extension AppStore {
    /// 清单里的事项转成一段「安排」，方便统一完成 / 专注
    func occ(for t: TaskItem) -> Occ {
        let day = t.day ?? Cal.key(now)
        let s = t.start ?? Cal.minute(now)
        let e = t.end ?? (s + (t.estimate ?? 15))
        return Occ(key: "t:" + t.id.uuidString, kind: .task, title: t.title, emoji: t.emoji, start: s, end: e,
                   day: day, sourceID: t.id, goalID: nil, plannedMinutes: max(0, e - s))
    }

    /// 这段安排完成时要不要问「算一次本周成果」
    func asksOutcome(_ o: Occ) -> Bool {
        guard let g = goal(o.goalID), let s = g.activeStage else { return false }
        return s.weeklyTarget > 0
    }

    /// 在截止前找第一段放得下的空闲（规则计算，不是 AI；要用户确认才写入）
    func firstFreeSlot(minutes: Int, before deadline: Date?, fromNow: Bool = true) -> (day: String, start: Int, end: Int)? {
        let today = Cal.cal.startOfDay(for: now)
        for i in 0..<21 {
            let d = Cal.add(today, days: i)
            if let dl = deadline, d > dl { break }
            let items = day(d).items
            for g in Schedule.gaps(items, awake: awake, min: minutes) {
                var s = g.0
                if i == 0 && fromNow {
                    let n = Cal.minute(now)
                    let r = ((n + 14) / 15) * 15
                    if g.1 <= r { continue }
                    s = max(s, r)
                }
                if g.1 - s >= minutes { return (Cal.key(d), s, s + minutes) }
            }
        }
        return nil
    }

    /// 把一件大事拆成几段，倒着排进截止前的空闲：
    /// 每段最长 `chunk` 分钟；优先每天只放一段（不挤成一整块）；截止前留一天缓冲（天数够才留）；
    /// 放不下的分钟数放在 short 里，由用户决定取舍。规则计算，不写入，确认后才写。
    func planSteps(minutes: Int, before deadline: Date?, chunk: Int = 90) -> (slots: [(day: String, start: Int, end: Int)], short: Int) {
        guard minutes > 0 else { return ([], 0) }
        let n = max(1, Int((Double(minutes) / Double(chunk)).rounded(.up)))
        let size = max(15, Int((Double(minutes) / Double(n) / 5).rounded(.up)) * 5)
        var parts: [Int] = []
        var left = minutes
        while left > 0 { let p = min(size, left); parts.append(p); left -= p }

        let today = Cal.cal.startOfDay(for: now)
        var limit = 20
        if let dl = deadline {
            let dd = Cal.cal.dateComponents([.day], from: today, to: Cal.cal.startOfDay(for: dl)).day ?? 0
            limit = min(20, dd >= 2 ? dd - 1 : max(0, dd))
        }
        var placed: [(day: String, start: Int, end: Int)] = []

        func gapsOn(_ i: Int, need: Int) -> [(Int, Int)] {
            let d = Cal.add(today, days: i)
            let k = Cal.key(d)
            let cuts = placed.filter { $0.day == k }.map { ($0.start, $0.end) }
            var out: [(Int, Int)] = []
            for g in Schedule.gaps(day(d).items, awake: awake, min: need) {
                for s in Schedule.subtract(g.0, g.1, cuts) {
                    var a = s.0
                    if i == 0 { a = max(a, ((Cal.minute(now) + 14) / 15) * 15) }
                    if s.1 - a >= need { out.append((a, s.1)) }
                }
            }
            return out
        }

        var remaining = parts
        for pass in 0..<2 {
            guard limit >= 0 else { break }
            for i in 0...limit where !remaining.isEmpty {
                let k = Cal.key(Cal.add(today, days: i))
                if pass == 0 && placed.contains(where: { $0.day == k }) { continue }
                while let need = remaining.first, let g = gapsOn(i, need: need).first {
                    placed.append((k, g.0, g.0 + need))
                    remaining.removeFirst()
                    if pass == 0 { break }
                }
            }
        }
        placed.sort { $0.day != $1.day ? $0.day < $1.day : $0.start < $1.start }
        return (placed, remaining.reduce(0, +))
    }

    /// 确认后一次写入所有分段（一条变更记录，可整体撤销）
    func savePlan(title: String, slots: [(day: String, start: Int, end: Int)], deadline: Date?, estimate: Int) {
        var items: [Entity] = []
        for (i, s) in slots.enumerated() {
            var t = TaskItem(title: slots.count > 1 ? "\(title)（\(i + 1)/\(slots.count)）" : title, list: .next)
            t.deadline = deadline
            t.estimate = s.end - s.start
            t.day = s.day; t.start = s.start; t.end = s.end
            if slots.count > 1 { t.partOf = title; t.partNo = i + 1; t.partCount = slots.count }
            items.append(.task(t))
        }
        _ = commit("排期：\(title)（\(slots.count) 段）", upserts: items)
    }

    var deadlineTasks: [TaskItem] {
        data.tasks.filter { $0.deadline != nil && $0.doneAt == nil }.sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }

    func deadlineText(_ d: Date) -> (text: String, urgent: Bool) {
        let days = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: now), to: Cal.cal.startOfDay(for: d)).day ?? 0
        let wd = "周" + Cal.dayNames[Cal.weekday(d)]
        if days < 0 { return ("已过截止 \(-days) 天", true) }
        if days == 0 { return ("今天截止", true) }
        if days == 1 { return ("明天截止", true) }
        if days < 7 { return ("\(wd)截止 · 还剩 \(days) 天", days <= 2) }
        return ("\(Cal.md(d))截止", false)
    }
}
