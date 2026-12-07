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
