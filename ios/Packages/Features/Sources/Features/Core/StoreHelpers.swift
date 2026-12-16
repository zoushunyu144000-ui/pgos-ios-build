import Foundation

extension AppStore {
    /// 清单里的事项转成一段「安排」，方便统一完成 / 专注
    func occ(for t: TaskItem) -> Occ {
        let day = t.day ?? Cal.key(now)
        let s = t.start ?? Cal.minute(now)
        let e = t.end ?? (s + (t.estimate ?? 15))
        return Occ(key: "t:" + t.id.uuidString, kind: .task, title: t.title, emoji: Icons.shown(t.emoji, t.title), start: s, end: e,
                   day: day, sourceID: t.id, goalID: t.goalID, plannedMinutes: max(0, e - s), color: t.color)
    }

    /// 这段安排完成时要不要问「算一次本周成果」
    func asksOutcome(_ o: Occ) -> Bool {
        guard let g = goal(o.goalID), let s = g.activeStage else { return false }
        return s.weeklyTarget > 0
    }

    private func schedulingGaps(on date: Date, before deadline: Date?, fromNow: Bool) -> [(Int, Int)] {
        let calendar = Cal.cal
        let today = calendar.startOfDay(for: now)
        let deadlineDay = deadline.map { calendar.startOfDay(for: $0) }
        if let deadlineDay, date > deadlineDay { return [] }
        let start = fromNow && date == today ? ((Cal.minute(now) + 14) / 15) * 15 : awake.0
        let end = date == deadlineDay ? deadline.map(Cal.minute) ?? awake.1 : awake.1
        return Schedule.gaps(day(date).items, awake: (max(awake.0, start), min(awake.1, end)), min: 1)
    }

    func firstFreeSlot(minutes: Int, before deadline: Date?, fromNow: Bool = true,
                       avoiding taken: [(day: String, start: Int, end: Int)] = [], from first: Int = 0) -> (day: String, start: Int, end: Int)? {
        guard minutes > 0, deadline.map({ $0 > now || !fromNow }) ?? true else { return nil }
        let today = Cal.cal.startOfDay(for: now)
        for offset in max(0, first)..<21 {
            let date = Cal.add(today, days: offset)
            if let deadline, date > deadline { break }
            let key = Cal.key(date)
            let cuts = taken.filter { $0.day == key }.map { ($0.start, $0.end) }
            let gaps = schedulingGaps(on: date, before: deadline, fromNow: fromNow).flatMap { Schedule.subtract($0.0, $0.1, cuts) }
            if let gap = gaps.first(where: { $0.1 - $0.0 >= minutes }) {
                return (Cal.key(date), gap.0, gap.0 + minutes)
            }
        }
        return nil
    }

    /// 有截止时从最晚的合适空档倒推；优先每天一段。空档不足时保留未排分钟。
    func planSteps(minutes: Int, before deadline: Date?, chunk: Int = 90) -> (slots: [(day: String, start: Int, end: Int)], short: Int) {
        guard minutes > 0, chunk > 0 else { return ([], max(0, minutes)) }
        guard deadline.map({ $0 > now }) ?? true else { return ([], minutes) }
        let today = Cal.cal.startOfDay(for: now)
        let limit = min(20, deadline.map {
            Cal.cal.dateComponents([.day], from: today, to: Cal.cal.startOfDay(for: $0)).day ?? 0
        } ?? 20)
        let bufferedLimit = limit >= 2 && deadline != nil ? limit - 1 : limit
        let offsets = deadline == nil ? Array(0...limit) : Array((0...limit).reversed())
        let preferred = offsets.filter { $0 <= bufferedLimit }
        let reserve = offsets.filter { $0 > bufferedLimit }
        let count = Int((Double(minutes) / Double(chunk)).rounded(.up))
        let size = min(chunk, max(1, Int((Double(minutes) / Double(count) / 5).rounded(.up)) * 5))
        var remaining = minutes
        var placed: [(day: String, start: Int, end: Int)] = []

        func place(on offsets: [Int], multiple: Bool) {
            for offset in offsets where remaining > 0 {
                let date = Cal.add(today, days: offset)
                let key = Cal.key(date)
                let cuts = placed.filter { $0.day == key }.map { ($0.start, $0.end) }
                let gaps = schedulingGaps(on: date, before: deadline, fromNow: true)
                    .flatMap { Schedule.subtract($0.0, $0.1, cuts) }
                let ordered = deadline == nil ? gaps : Array(gaps.reversed())
                for gap in ordered where remaining > 0 {
                    var low = gap.0
                    var high = gap.1
                    while remaining > 0 && high - low >= min(size, remaining) {
                        let need = min(size, remaining)
                        let start = deadline == nil ? low : high - need
                        placed.append((key, start, start + need))
                        remaining -= need
                        if deadline == nil { low += need } else { high -= need }
                        if !multiple { break }
                    }
                    if !multiple && placed.contains(where: { $0.day == key }) { break }
                }
            }
        }

        place(on: preferred, multiple: false)
        place(on: preferred, multiple: true)
        place(on: reserve, multiple: true)
        placed.sort { $0.day != $1.day ? $0.day < $1.day : $0.start < $1.start }
        return (placed, remaining)
    }

    func canSchedule(_ slot: (day: String, start: Int, end: Int), before deadline: Date?) -> Bool {
        let date = Cal.date(slot.day)
        return slot.day == Cal.key(date) && date >= Cal.cal.startOfDay(for: now) && slot.end > slot.start
            && (deadline.map { $0 > now } ?? true)
            && schedulingGaps(on: date, before: deadline, fromNow: true).contains { $0.0 <= slot.start && slot.end <= $0.1 }
    }

    /// 一次写入确认过的时段和未排余量，整笔可撤销。
    @discardableResult
    func savePlan(title: String, slots: [(day: String, start: Int, end: Int)], deadline: Date?, estimate: Int) -> Bool {
        guard !slots.isEmpty, slots.allSatisfy({ canSchedule($0, before: deadline) }) else { return false }
        let ordered = slots.sorted { $0.day != $1.day ? $0.day < $1.day : $0.start < $1.start }
        guard zip(ordered, ordered.dropFirst()).allSatisfy({ pair in
            pair.0.day != pair.1.day || pair.0.end <= pair.1.start
        }) else { return false }
        let remaining = estimate - ordered.reduce(0) { $0 + $1.end - $1.start }
        guard remaining >= 0 else { return false }
        let total = ordered.count + (remaining > 0 ? 1 : 0)
        var items: [Entity] = []
        for (i, slot) in ordered.enumerated() {
            var task = TaskItem(title: total > 1 ? "\(title)（\(i + 1)/\(total)）" : title, list: .next)
            task.deadline = deadline
            task.estimate = slot.end - slot.start
            task.day = slot.day; task.start = slot.start; task.end = slot.end
            if total > 1 { task.partOf = title; task.partNo = i + 1; task.partCount = total }
            // Build 28：有截止日期的事拆开排进日程，每一段默认到点响闹钟
            if deadline != nil { task.reminder = ReminderKind.alarm.rawValue }
            items.append(.task(task))
        }
        if remaining > 0 {
            var task = TaskItem(title: "\(title)（待排剩余）", list: .inbox)
            task.deadline = deadline
            task.estimate = remaining
            task.partOf = title; task.partNo = total; task.partCount = total
            items.append(.task(task))
        }
        _ = commit("排期：\(title)（\(ordered.count) 段）", upserts: items)
        return true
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
        return (days <= 45 ? "\(Cal.md(d))截止 · 还剩 \(days) 天" : "\(Cal.md(d))截止", false)
    }
}
