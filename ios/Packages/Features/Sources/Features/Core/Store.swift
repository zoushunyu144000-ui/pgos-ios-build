import Foundation
import Observation

/// 全 App 共用的一份数据。所有修改都走 commit()：先记原值，再写新值，存盘，可按变更记录准确撤销。
@MainActor
@Observable
final class AppStore {
    private(set) var data = AppData()
    /// 截图 / 演示用：不落盘
    let ephemeral: Bool
    var lastError: String?
    /// 固定的「现在」（截图用）；nil = 真实时间
    var fixedNow: Date?

    var now: Date { fixedNow ?? Date() }

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pgos-data.json")
    }

    init(ephemeral: Bool = false, sample: Bool = false, fixedNow: Date? = nil) {
        self.ephemeral = ephemeral
        self.fixedNow = fixedNow
        if sample {
            data = SampleData.make(now: fixedNow ?? Date())
        } else if !ephemeral, let d = try? Data(contentsOf: Self.fileURL) {
            if let x = try? JSONDecoder().decode(AppData.self, from: d) {
                data = x
            } else {
                // 读不懂的旧文件先另存一份，不让下一次存盘把它盖掉
                let keep = Self.fileURL.deletingLastPathComponent()
                    .appendingPathComponent("pgos-data-读不出-\(Int(Date().timeIntervalSince1970)).json")
                try? d.write(to: keep, options: .atomic)
                lastError = "旧数据读不出，已另存一份，没有覆盖"
            }
        }
        // 旧的「以后想做」不再是独立清单：搬进收集箱，一条不丢
        for i in data.tasks.indices where data.tasks[i].list == .someday && data.tasks[i].personalListID == nil {
            data.tasks[i].list = .inbox
        }
    }

    // MARK: 存盘

    private func save() {
        guard !ephemeral else { return }
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            let bytes = try enc.encode(data)
            try bytes.write(to: Self.fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            autoBackup(bytes)
            lastError = nil
        } catch {
            lastError = "保存失败：\(error.localizedDescription)"
        }
    }

    func exportURL() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("精进数据-\(Cal.key(now)).json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? enc.encode(data), (try? d.write(to: url)) != nil else { return nil }
        return url
    }

    // MARK: 变更与撤销

    private func current(_ e: Entity) -> Entity? {
        switch e {
        case .block(let x): return data.blocks.first { $0.id == x.id }.map { .block($0) }
        case .appointment(let x): return data.appointments.first { $0.id == x.id }.map { .appointment($0) }
        case .goal(let x): return data.goals.first { $0.id == x.id }.map { .goal($0) }
        case .task(let x): return data.tasks.first { $0.id == x.id }.map { .task($0) }
        case .completion(let x): return data.completions.first { $0.id == x.id }.map { .completion($0) }
        case .entry(let x): return data.entries.first { $0.id == x.id }.map { .entry($0) }
        case .direction: return .direction(data.direction)
        }
    }

    private func put(_ e: Entity) {
        func up<T: Identifiable>(_ a: inout [T], _ x: T) where T.ID == UUID {
            if let i = a.firstIndex(where: { $0.id == x.id }) { a[i] = x } else { a.append(x) }
        }
        switch e {
        case .block(let x): up(&data.blocks, x)
        case .appointment(let x): up(&data.appointments, x)
        case .goal(let x): up(&data.goals, x)
        case .task(let x): up(&data.tasks, x)
        case .completion(let x): up(&data.completions, x)
        case .entry(let x): up(&data.entries, x)
        case .direction(let x): data.direction = x
        }
    }

    private func remove(_ e: Entity) {
        switch e {
        case .block(let x): data.blocks.removeAll { $0.id == x.id }
        case .appointment(let x): data.appointments.removeAll { $0.id == x.id }
        case .goal(let x): data.goals.removeAll { $0.id == x.id }
        case .task(let x): data.tasks.removeAll { $0.id == x.id }
        case .completion(let x): data.completions.removeAll { $0.id == x.id }
        case .entry(let x): data.entries.removeAll { $0.id == x.id }
        case .direction: break
        }
    }

    /// 一次确认 = 一个变更集。afters 为空表示删除（传 deletes）。
    @discardableResult
    func commit(_ title: String, upserts: [Entity] = [], deletes: [Entity] = []) -> UUID {
        var recs: [ChangeRecord] = []
        for e in upserts { recs.append(ChangeRecord(before: current(e), after: e)); put(e) }
        for e in deletes { if let b = current(e) { recs.append(ChangeRecord(before: b, after: nil)); remove(e) } }
        let cs = ChangeSet(title: title, records: recs)
        data.changes.insert(cs, at: 0)
        if data.changes.count > 80 { data.changes.removeLast(data.changes.count - 80) }
        save()
        return cs.id
    }

    /// 撤销前检查：之后有没有被再改过
    func changedSince(_ id: UUID) -> Bool {
        guard let cs = data.changes.first(where: { $0.id == id }) else { return false }
        return cs.records.contains { r in
            guard let a = r.after else { return false }
            return current(a) != a
        }
    }

    func undo(_ id: UUID) {
        guard let i = data.changes.firstIndex(where: { $0.id == id }), !data.changes[i].undone else { return }
        for r in data.changes[i].records.reversed() {
            if let b = r.before { put(b) } else if let a = r.after { remove(a) }
        }
        data.changes[i].undone = true
        save()
    }

    // MARK: 查询

    func goal(_ id: UUID?) -> Goal? { id.flatMap { g in data.goals.first { $0.id == g } } }
    var activeGoals: [Goal] { data.goals.filter { $0.status == .active }.sorted { $0.priority < $1.priority } }
    var pausedGoals: [Goal] { data.goals.filter { $0.status == .paused } }

    func palette(for o: Occ) -> Palette {
        switch o.kind {
        case .fixed: .fixed
        case .appt: .appt
        case .task: .task
        case .life: .fixed
        case .grow: Palette.goal(goal(o.goalID)?.color ?? 0)
        }
    }

    func monday(offset: Int) -> Date { Cal.add(Cal.monday(of: now), days: offset * 7) }

    func day(_ d: Date) -> (items: [Occ], issues: [Issue]) { Schedule.build(day: d, data: data) }

    func week(offset: Int) -> [(date: Date, items: [Occ], issues: [Issue])] {
        let m = monday(offset: offset)
        return (0..<7).map { i in
            let d = Cal.add(m, days: i)
            let r = day(d)
            return (d, r.items, r.issues)
        }
    }

    var awake: (Int, Int) { (data.awakeStart, data.awakeEnd) }

    func isDone(_ key: String) -> Bool { data.completions.contains { $0.key == key } }
    func completion(_ key: String) -> Completion? { data.completions.first { $0.key == key } }

    func goalBlocks(_ id: UUID) -> [TemplateBlock] { data.blocks.filter { $0.goalID == id && $0.kind == .grow } }
    func weeklyMinutes(_ id: UUID) -> Int { goalBlocks(id).reduce(0) { $0 + ($1.end - $1.start) * $1.days.count } }
    func whenText(_ id: UUID) -> String {
        guard let b = goalBlocks(id).first else { return "还没有固定时间" }
        let p: String = b.start < 9 * 60 && b.days.count == 5 ? "早上" : b.start < 12 * 60 ? "上午" : b.start < 18 * 60 ? "下午" : b.start >= 21 * 60 ? "睡前" : "晚上"
        return Cal.daysText(b.days) + p
    }

    /// 本周成果进度：本周内、属于这个阶段、用户确认算一次的完成次数
    func outcomeCount(goal g: Goal, weekOffset: Int = 0) -> Int {
        guard let s = g.activeStage else { return 0 }
        let m = Cal.key(monday(offset: weekOffset)), e = Cal.key(Cal.add(monday(offset: weekOffset), days: 7))
        return data.completions.filter { $0.stageID == s.id && $0.countsForOutcome && $0.day >= m && $0.day < e }.count
    }

    var practiceGoal: Goal? { activeGoals.first { !$0.practiceTheme.isEmpty } }

    // MARK: 命令

    /// 一次任务完成：同一个变更集里写完成记录（含实际时间、是否计入本周成果）和事项状态
    func complete(_ o: Occ, minutes: Int?, countsForOutcome: Bool, entry: TimeEntry? = nil) {
        let g = goal(o.goalID)
        let c = Completion(key: o.key, day: o.day, title: o.title, minutes: minutes, plannedMinutes: o.plannedMinutes,
                           goalID: o.goalID, stageID: g?.activeStage?.id, countsForOutcome: countsForOutcome)
        var ups: [Entity] = [.completion(c)]
        if let entry { ups.append(.entry(entry)) }
        if o.kind == .task, var t = data.tasks.first(where: { $0.id == o.sourceID }) {
            t.doneAt = now
            ups.append(.task(t))
        }
        commit("完成：\(o.title)", upserts: ups)
    }

    func uncomplete(_ key: String) {
        guard let c = completion(key) else { return }
        var dels: [Entity] = [.completion(c)]
        var ups: [Entity] = []
        if key.hasPrefix("t:"), var t = data.tasks.first(where: { "t:" + $0.id.uuidString == key }) {
            t.doneAt = nil
            ups.append(.task(t))
        }
        data.entries.filter { $0.key == key }.forEach { dels.append(.entry($0)) }
        commit("取消完成：\(c.title)", upserts: ups, deletes: dels)
    }

    func addOutcomeManually(goal g: Goal) {
        guard let s = g.activeStage else { return }
        let c = Completion(key: "m:" + UUID().uuidString, day: Cal.key(now), title: s.weeklyOutcome, minutes: nil, plannedMinutes: 0,
                           goalID: g.id, stageID: s.id, countsForOutcome: true)
        commit("记一次本周成果：\(g.title)", upserts: [.completion(c)])
    }

    func saveBlock(_ b: TemplateBlock) { commit((data.blocks.contains { $0.id == b.id } ? "修改模板：" : "新建模板：") + b.title, upserts: [.block(b)]) }
    func deleteBlock(_ b: TemplateBlock) { commit("删除模板：\(b.title)", deletes: [.block(b)]) }
    func saveAppointment(_ a: Appointment) { commit("约定：\(a.title)", upserts: [.appointment(a)]) }
    func deleteAppointment(_ a: Appointment) { commit("删除约定：\(a.title)", deletes: [.appointment(a)]) }
    func saveTask(_ t: TaskItem, title: String? = nil) { commit(title ?? "事项：\(t.title)", upserts: [.task(t)]) }
    func deleteTask(_ t: TaskItem) { commit("删除事项：\(t.title)", deletes: [.task(t)]) }
    // MARK: 自己建的清单
    var personalLists: [PersonalList] { data.personalLists ?? [] }
    func addPersonalList(name: String, emoji: String = "📚") {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        var l = data.personalLists ?? []
        l.append(PersonalList(name: n, emoji: emoji))
        data.personalLists = l; save()
    }
    func renamePersonalList(_ id: UUID, name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, var l = data.personalLists, let i = l.firstIndex(where: { $0.id == id }) else { return }
        l[i].name = n; data.personalLists = l; save()
    }
    func movePersonalList(_ id: UUID, by d: Int) {
        guard var l = data.personalLists, let i = l.firstIndex(where: { $0.id == id }), l.indices.contains(i + d) else { return }
        l.swapAt(i, i + d); data.personalLists = l; save()
    }
    /// 删清单：里面的条目搬回收集箱，不删条目
    func deletePersonalList(_ id: UUID) {
        for i in data.tasks.indices where data.tasks[i].personalListID == id {
            data.tasks[i].personalListID = nil; data.tasks[i].list = .inbox
        }
        data.personalLists = (data.personalLists ?? []).filter { $0.id != id }
        save()
    }

    func saveDirection(_ d: Direction) { commit("修改长期方向", upserts: [.direction(d)]) }

    func saveGoal(_ g: Goal) {
        var g = g
        if !data.goals.contains(where: { $0.id == g.id }) {
            let used = Set(data.goals.map(\.color))
            g.color = (0..<Palette.goals.count).first { !used.contains($0) } ?? data.goals.count
            g.priority = (data.goals.map(\.priority).max() ?? -1) + 1
        }
        if g.activeStage == nil, let i = g.stages.firstIndex(where: { $0.status == .planned }) { g.stages[i].status = .active }
        commit("目标：\(g.title)", upserts: [.goal(g)])
    }

    func setPaused(_ g: Goal, _ paused: Bool) {
        var x = g
        x.status = paused ? .paused : .active
        if paused { x.pausedNote = "\(Cal.md(now))暂停" }
        commit((paused ? "暂停目标：" : "恢复目标：") + g.title, upserts: [.goal(x)])
    }

    func deleteGoal(_ g: Goal) {
        let dels: [Entity] = [.goal(g)] + goalBlocks(g.id).map { .block($0) }
        commit("删除目标：\(g.title)", deletes: dels)
    }

    /// 改优先级：和相邻目标交换 priority（两条记录，撤销可准确还原）
    func move(_ g: Goal, by delta: Int) {
        let act = activeGoals
        guard let i = act.firstIndex(where: { $0.id == g.id }), act.indices.contains(i + delta) else { return }
        var a = act[i], b = act[i + delta]
        let pa = a.priority == b.priority ? i : a.priority, pb = a.priority == b.priority ? i + delta : b.priority
        a.priority = pb
        b.priority = pa
        commit("调整优先级：\(g.title)", upserts: [.goal(a), .goal(b)])
    }

    /// 阶段验收（只能用户确认）：当前阶段 accepted，下一阶段 active，沿用原来的每周时间
    func acceptStage(_ g: Goal) {
        var x = g
        guard let i = x.stages.firstIndex(where: { $0.status == .active }) else { return }
        x.stages[i].status = .accepted
        x.stages[i].acceptedAt = now
        if x.stages.indices.contains(i + 1) { x.stages[i + 1].status = .active } else { x.status = .done }
        commit("阶段验收：\(g.stages[i].title)", upserts: [.goal(x)])
    }

    // MARK: 专注

    func startFocus(_ o: Occ) {
        data.focus = RunningFocus(key: o.key, title: o.title, emoji: o.emoji, day: o.day, plannedStart: o.start,
                                  plannedMinutes: o.plannedMinutes, goalID: o.goalID, startedAt: now)
        save()
    }

    func pauseFocus() {
        guard var f = data.focus else { return }
        if let p = f.pausedAt {
            f.pausedSeconds += Int(now.timeIntervalSince(p))
            f.pausedAt = nil
        } else {
            f.pausedAt = now
        }
        data.focus = f
        save()
    }

    func extendFocus(_ m: Int) {
        data.focus?.plannedMinutes += m
        save()
    }

    func focusElapsed(at t: Date) -> Int {
        guard let f = data.focus else { return 0 }
        let end = f.pausedAt ?? t
        return max(0, Int(end.timeIntervalSince(f.startedAt)) - f.pausedSeconds)
    }

    func cancelFocus() {
        data.focus = nil
        save()
    }

    func finishFocus(countsForOutcome: Bool) {
        guard let f = data.focus else { return }
        let secs = focusElapsed(at: now)
        let entry = TimeEntry(key: f.key, startedAt: f.startedAt, endedAt: now, seconds: secs)
        let o = Occ(key: f.key, kind: f.goalID == nil ? .fixed : .grow, title: f.title, emoji: f.emoji, start: f.plannedStart,
                    end: f.plannedStart + f.plannedMinutes, day: f.day, sourceID: UUID(), goalID: f.goalID, plannedMinutes: f.plannedMinutes)
        data.focus = nil
        var occ = o
        if f.key.hasPrefix("t:"), let t = data.tasks.first(where: { "t:" + $0.id.uuidString == f.key }) {
            occ = Occ(key: f.key, kind: .task, title: t.title, emoji: t.emoji, start: o.start, end: o.end, day: o.day, sourceID: t.id,
                      goalID: nil, plannedMinutes: o.plannedMinutes)
        }
        complete(occ, minutes: max(1, Int((Double(secs) / 60).rounded())), countsForOutcome: countsForOutcome, entry: entry)
    }

    // MARK: 数据

    func loadSample() {
        let backup = data.changes
        data = SampleData.make(now: now)
        data.changes = backup
        data.changes.insert(ChangeSet(title: "载入示例数据", records: []), at: 0)
        save()
    }

    func replaceAll(_ d: AppData) {
        data = d
        save()
    }

    func eraseAll() {
        data = AppData()
        save()
    }

    func setAwake(_ s: Int, _ e: Int) {
        // 起床必须早于睡觉至少 1 小时，否则周看板的时间范围无效
        data.awakeStart = min(max(0, s), 22 * 60)
        data.awakeEnd = min(24 * 60 - 1, max(e, data.awakeStart + 60))
        save()
    }
}
