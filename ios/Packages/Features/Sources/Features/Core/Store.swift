import Foundation
import Observation

/// 全 App 共用的一份数据。所有修改都走 commit()：先记原值，再写新值，存盘，可按变更记录准确撤销。
@MainActor
@Observable
final class AppStore {
    private(set) var data = AppData()
    /// 截图 / 演示用：不落盘
    let ephemeral: Bool
    let backupsEnabled: Bool
    private let storageURL: URL
    var lastError: String?
    /// 固定的「现在」（截图用）；nil = 真实时间
    var fixedNow: Date?

    var now: Date { fixedNow ?? Date() }

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pgos-data.json")
    }

    init(ephemeral: Bool = false, sample: Bool = false, fixedNow: Date? = nil,
         storageURL: URL? = nil, backupsEnabled: Bool = true) {
        self.ephemeral = ephemeral
        self.backupsEnabled = backupsEnabled
        self.storageURL = storageURL ?? Self.fileURL
        self.fixedNow = fixedNow
        var needsMigrationSave = false
        if sample {
            data = DataMigrator.migrate(SampleData.make(now: fixedNow ?? Date())).data
        } else if !ephemeral, let d = try? Data(contentsOf: self.storageURL) {
            if let x = try? JSONDecoder().decode(AppData.self, from: d) {
                let migrated = DataMigrator.migrate(x, now: fixedNow ?? Date())
                data = migrated.data
                needsMigrationSave = migrated.changed
            } else {
                // 读不懂的旧文件先另存一份，不让下一次存盘把它盖掉
                let keep = self.storageURL.deletingLastPathComponent()
                    .appendingPathComponent("pgos-data-读不出-\(Int(Date().timeIntervalSince1970)).json")
                try? d.write(to: keep, options: .atomic)
                lastError = "旧数据读不出，已另存一份，没有覆盖"
            }
        }
        if needsMigrationSave { save() }
    }

    // MARK: 存盘

    private func save() {
        guard !ephemeral else { return }
        do {
            data.version = DataMigrator.currentVersion
            data.timeZoneID = TimeZone.current.identifier
            data.updatedAt = now
            data.revision = (data.revision ?? 0) + 1
            data.deletions = data.deletions ?? []
            data.personalLists = data.personalLists ?? []
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            let bytes = try enc.encode(data)
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: storageURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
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
        case .personalLists: return .personalLists(data.personalLists ?? [])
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
        case .personalLists(let x): data.personalLists = x
        }
        if e.entityID != "d" && e.entityID != "personal-lists" {
            data.deletions?.removeAll { $0.entityID == e.entityID }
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
        case .personalLists: data.personalLists = nil
        }
        if e.entityID != "d" && e.entityID != "personal-lists" {
            var deletions = data.deletions ?? []
            deletions.removeAll { $0.entityID == e.entityID }
            deletions.append(DeletionRecord(entityID: e.entityID, deletedAt: now, revision: (data.revision ?? 0) + 1))
            data.deletions = deletions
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
    var completedGoals: [Goal] { data.goals.filter { $0.status == .done }.sorted { $0.priority < $1.priority } }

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
    func complete(_ o: Occ, minutes: Int?, countsForOutcome: Bool, entry: TimeEntry? = nil,
                  note: String? = nil, difficulty: String? = nil, nextStep: String? = nil) {
        let g = goal(o.goalID)
        let c = Completion(key: o.key, day: o.day, title: o.title, minutes: minutes, plannedMinutes: o.plannedMinutes,
                           goalID: o.goalID, stageID: g?.activeStage?.id, countsForOutcome: countsForOutcome,
                           note: note, difficulty: difficulty, nextStep: nextStep,
                           taskID: o.kind == .task ? o.sourceID : nil, occurrenceID: o.key)
        var ups: [Entity] = [.completion(c)]
        if let entry { ups.append(.entry(entry)) }
        if o.kind == .task, var t = data.tasks.first(where: { $0.id == o.sourceID }) {
            t.doneAt = now
            ups.append(.task(t))
        }
        commit("完成：\(o.title)", upserts: ups)
    }

    func saveCompletion(_ completion: Completion) {
        commit("补充完成记录：\(completion.title)", upserts: [.completion(completion)])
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

    func taskDeleteProtection(_ task: TaskItem) -> String? {
        if task.doneAt != nil || data.completions.contains(where: { $0.taskID == task.id }) { return "已有完成记录" }
        if task.partOf != nil { return "属于拆分项目" }
        return nil
    }

    @discardableResult
    func deleteTask(_ task: TaskItem) -> Bool {
        guard taskDeleteProtection(task) == nil else { return false }
        commit("删除事项：\(task.title)", deletes: [.task(task)])
        return true
    }

    /// 同一清单内的用户排序直接调整持久化数组；固定时间仍由日程构建器按时间排序。
    func reorderTask(_ id: UUID, before targetID: UUID) {
        guard id != targetID,
              let source = data.tasks.firstIndex(where: { $0.id == id }),
              let target = data.tasks.firstIndex(where: { $0.id == targetID }) else { return }
        let task = data.tasks.remove(at: source)
        let insertion = source < target ? target - 1 : target
        data.tasks.insert(task, at: insertion)
        save()
    }

    @discardableResult
    func moveTasks(_ ids: Set<UUID>, to list: TaskList, personalListID: UUID? = nil) -> Int {
        let moved: [Entity] = data.tasks.filter { ids.contains($0.id) }.map { original in
            var task = original
            task.list = list
            task.personalListID = personalListID
            return .task(task)
        }
        guard !moved.isEmpty else { return 0 }
        commit("批量移动 \(moved.count) 件事项", upserts: moved)
        return moved.count
    }

    /// 返回受保护、未删除的事项；其余事项作为一个变更集删除，可整体撤销。
    @discardableResult
    func deleteTasks(_ ids: Set<UUID>) -> [TaskItem] {
        let selected = data.tasks.filter { ids.contains($0.id) }
        let protected = selected.filter { taskDeleteProtection($0) != nil }
        let protectedIDs = Set(protected.map(\.id))
        let deletions = selected.filter { !protectedIDs.contains($0.id) }.map(Entity.task)
        if !deletions.isEmpty { commit("批量删除 \(deletions.count) 件事项", deletes: deletions) }
        return protected
    }

    /// 周/日时间网格统一改期入口。模板展开出的固定、生活和目标时段只读，避免手势误改正常周。
    /// 返回改期后与该日其他安排的冲突；nil 表示该类型被锁定或来源已经不存在。
    @discardableResult
    func reschedule(_ occurrence: Occ, day: String, start: Int, end: Int) -> [Occ]? {
        guard end > start, start >= 0, end <= 24 * 60 else { return nil }
        switch occurrence.kind {
        case .appt:
            guard var appointment = data.appointments.first(where: { $0.id == occurrence.sourceID }) else { return nil }
            appointment.day = day
            appointment.start = start
            appointment.end = end
            commit("调整约定：\(appointment.title)", upserts: [.appointment(appointment)])
        case .task:
            guard var task = data.tasks.first(where: { $0.id == occurrence.sourceID }) else { return nil }
            task.day = day
            task.start = start
            task.end = end
            commit("调整事项：\(task.title)", upserts: [.task(task)])
        case .fixed, .life, .grow:
            return nil
        }
        return SlotMath.overlaps(
            self.day(Cal.date(day)).items.filter { $0.sourceID != occurrence.sourceID },
            start: start,
            end: end
        )
    }

    /// 从指定起点到下一个已有安排（或清醒时间结束）的可用分钟数；起点落在安排内时为 0。
    func freeMinutes(day: String, start: Int, excluding sourceID: UUID? = nil) -> Int {
        let items = self.day(Cal.date(day)).items
            .filter { $0.sourceID != sourceID }
            .sorted { $0.start < $1.start }
        if items.contains(where: { $0.start <= start && start < $0.end }) { return 0 }
        let end = items.first(where: { $0.start >= start })?.start ?? data.awakeEnd
        return max(0, min(24 * 60, end) - start)
    }

    /// 把已有或新建清单条目放入真实空档。保留原清单 ID，不复制条目；整笔变更可撤销。
    @discardableResult
    func scheduleTask(_ task: TaskItem, day: String, start: Int, minutes: Int) -> Bool {
        guard task.doneAt == nil, minutes >= SlotMath.snap,
              minutes <= freeMinutes(day: day, start: start, excluding: task.id) else { return false }
        var scheduled = task
        scheduled.day = day
        scheduled.start = start
        scheduled.end = start + minutes
        if scheduled.personalListID == nil && (scheduled.list == .inbox || scheduled.list == .someday) {
            scheduled.list = .next
        }
        commit("排进：\(scheduled.title)", upserts: [.task(scheduled)])
        return true
    }

    /// 空档里的一次约定或休息。与已有安排重叠时拒绝写入。
    @discardableResult
    func scheduleAppointment(_ appointment: Appointment) -> Bool {
        let minutes = appointment.end - appointment.start
        guard minutes >= SlotMath.snap,
              minutes <= freeMinutes(day: appointment.day, start: appointment.start, excluding: appointment.id) else { return false }
        commit("约定：\(appointment.title)", upserts: [.appointment(appointment)])
        return true
    }
    // MARK: 自己建的清单
    var personalLists: [PersonalList] { data.personalLists ?? [] }
    @discardableResult
    func addPersonalList(name: String, emoji: String = "📚") -> UUID? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        var l = data.personalLists ?? []
        let personalList = PersonalList(name: n, emoji: emoji)
        l.append(personalList)
        commit("新建清单：\(n)", upserts: [.personalLists(l)])
        return personalList.id
    }
    func renamePersonalList(_ id: UUID, name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, var l = data.personalLists, let i = l.firstIndex(where: { $0.id == id }) else { return }
        l[i].name = n
        commit("清单改名：\(n)", upserts: [.personalLists(l)])
    }
    func movePersonalList(_ id: UUID, by d: Int) {
        guard var l = data.personalLists, let i = l.firstIndex(where: { $0.id == id }), l.indices.contains(i + d) else { return }
        l.swapAt(i, i + d)
        commit("调整清单顺序", upserts: [.personalLists(l)])
    }
    func reorderPersonalList(_ id: UUID, before targetID: UUID) {
        guard id != targetID, var lists = data.personalLists,
              let source = lists.firstIndex(where: { $0.id == id }),
              let target = lists.firstIndex(where: { $0.id == targetID }) else { return }
        let item = lists.remove(at: source)
        lists.insert(item, at: source < target ? target - 1 : target)
        commit("调整清单顺序", upserts: [.personalLists(lists)])
    }
    /// 删清单：里面的条目搬回收集箱，不删条目
    func deletePersonalList(_ id: UUID) {
        guard let personalList = personalLists.first(where: { $0.id == id }) else { return }
        let movedTasks: [Entity] = data.tasks.filter { $0.personalListID == id }.map { task in
            var task = task
            task.personalListID = nil
            task.list = .inbox
            return .task(task)
        }
        let remaining = personalLists.filter { $0.id != id }
        commit("删除清单：\(personalList.name)", upserts: [.personalLists(remaining)] + movedTasks)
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

    func completeGoal(_ g: Goal) {
        var goal = g
        goal.status = .done
        commit("完成目标：\(g.title)", upserts: [.goal(goal)])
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
    func reorderGoal(_ id: UUID, before targetID: UUID) {
        guard id != targetID else { return }
        var goals = activeGoals
        guard let source = goals.firstIndex(where: { $0.id == id }),
              let target = goals.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = goals.remove(at: source)
        goals.insert(moved, at: source < target ? target - 1 : target)
        let updates = goals.enumerated().compactMap { index, goal -> Entity? in
            guard goal.priority != index else { return nil }
            var updated = goal
            updated.priority = index
            return .goal(updated)
        }
        if !updates.isEmpty { commit("调整目标优先级", upserts: updates) }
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
        data = DataMigrator.migrate(d, now: now).data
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
