import Foundation
import Observation

/// 全 App 共用的一份数据。所有修改都走 commit()：先记原值，再写新值，存盘，可按变更记录准确撤销。
@MainActor
@Observable
final class AppStore {
    private(set) var data = AppData() {
        didSet { scheduleCache.removeAll(keepingCapacity: true) }
    }
    /// 按天缓存排好的日程。数据一变就清空；界面刷新（比如专注计时每秒一跳）不再重算整周。
    @ObservationIgnored private var scheduleCache: [String: (items: [Occ], issues: [Issue])] = [:]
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
        // Build 31：记下从什么时候开始用（以前的日子不算「没记录」）
        if !ephemeral && !sample && data.startedUsing == nil {
            let fresh = !FileManager.default.fileExists(atPath: self.storageURL.path)
            data.startedUsing = fresh ? (fixedNow ?? Date()) : earliestUse()
            data.startedFresh = fresh
            needsMigrationSave = true
        }
        if needsMigrationSave { save() }
        if !ephemeral && !sample { rollOverDayLists() }
    }

    // MARK: 存盘

    /// Build 33：每存一次加一，桌面小组件跟着刷新
    private(set) var saveTick = 0

    private func save() {
        saveTick &+= 1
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
        case .log(let x): return (data.logs ?? []).first { $0.id == x.id }.map { .log($0) }
        case .categories: return .categories(categories)
        case .habit(let x): return (data.habits ?? []).first { $0.id == x.id }.map { .habit($0) }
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
        case .log(let x):
            var a = data.logs ?? []
            up(&a, x)
            data.logs = a
        case .categories(let x): data.categories = x
        case .habit(let x):
            var a = data.habits ?? []
            up(&a, x)
            data.habits = a
        }
        if e.entityID != "d" && e.entityID != "personal-lists" && e.entityID != "categories" {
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
        case .log(let x): data.logs?.removeAll { $0.id == x.id }
        case .categories: data.categories = TimeCategory.defaults
        case .habit(let x): data.habits?.removeAll { $0.id == x.id }
        }
        if e.entityID != "d" && e.entityID != "personal-lists" && e.entityID != "categories" {
            var deletions = data.deletions ?? []
            deletions.removeAll { $0.entityID == e.entityID }
            deletions.append(DeletionRecord(entityID: e.entityID, deletedAt: now, revision: (data.revision ?? 0) + 1))
            data.deletions = deletions
        }
    }

    /// 一次确认 = 一个变更集。afters 为空表示删除（传 deletes）。
    /// Build 27：每次改动 +1（不存盘），页面用它把增删改做成顺滑的动画
    var motionTick = 0

    @discardableResult
    func commit(_ title: String, upserts: [Entity] = [], deletes: [Entity] = [],
                disposition: OccurrenceDispositionRecord? = nil,
                moreDispositions: [OccurrenceDispositionRecord] = []) -> UUID {
        var recs: [ChangeRecord] = []
        // Build 31：新建的还是默认图标的，按名字配一个
        let upserts = upserts.map { e -> Entity in
            guard current(e) == nil else { return e }
            // Build 35：新建的每周安排从今天开始，不补到已经过去的日子
            if case .block(var b) = e, b.since == nil { b.since = Cal.key(now); return Icons.fill(.block(b)) }
            return Icons.fill(e)
        }
        for e in upserts { recs.append(ChangeRecord(before: current(e), after: e)); put(e) }
        for e in deletes { if let b = current(e) { recs.append(ChangeRecord(before: b, after: nil)); remove(e) } }
        let previous = disposition.flatMap { self.disposition($0.key, day: $0.day, start: $0.start) }
        if let disposition { replaceDisposition(disposition, replacing: disposition) }
        var cs = ChangeSet(title: title, records: recs, dispositionBefore: previous, dispositionAfter: disposition)
        if !moreDispositions.isEmpty {
            var before: [OccurrenceDispositionRecord] = []
            for d in moreDispositions {
                if let old = self.disposition(d.key, day: d.day, start: d.start) { before.append(old) }
                replaceDisposition(d, replacing: d)
            }
            cs.moreDispositionsBefore = before
            cs.moreDispositionsAfter = moreDispositions
        }
        data.changes.insert(cs, at: 0)
        motionTick &+= 1
        if data.changes.count > 80 { data.changes.removeLast(data.changes.count - 80) }
        save()
        return cs.id
    }

    /// 撤销前检查：之后有没有被再改过
    func changedSince(_ id: UUID) -> Bool {
        guard let cs = data.changes.first(where: { $0.id == id }) else { return false }
        if let state = cs.dispositionAfter {
            var cur = disposition(state.key, day: state.day, start: state.start)
            cur?.reason = state.reason   // 事后补的原因不算「又改过」
            if cur != state { return true }
        }
        for state in cs.moreDispositionsAfter ?? [] {
            var cur = disposition(state.key, day: state.day, start: state.start)
            cur?.reason = state.reason
            if cur != state { return true }
        }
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
        if let state = data.changes[i].dispositionAfter {
            replaceDisposition(data.changes[i].dispositionBefore, replacing: state)
        }
        for state in data.changes[i].moreDispositionsAfter ?? [] {
            let old = data.changes[i].moreDispositionsBefore?.first { $0.key == state.key && $0.day == state.day && $0.start == state.start }
            replaceDisposition(old, replacing: state)
        }
        data.changes[i].undone = true
        motionTick &+= 1
        save()
        Feel.play(.undo)
    }

    // MARK: 查询

    func goal(_ id: UUID?) -> Goal? { id.flatMap { g in data.goals.first { $0.id == g } } }
    var activeGoals: [Goal] { data.goals.filter { $0.status == .active }.sorted { $0.priority < $1.priority } }
    var pausedGoals: [Goal] { data.goals.filter { $0.status == .paused } }
    var completedGoals: [Goal] { data.goals.filter { $0.status == .done }.sorted { $0.priority < $1.priority } }

    func palette(for o: Occ) -> Palette {
        if let c = o.color { return Palette.choice(c) }
        // Build 29：没自己挑颜色的，颜色跟时间类别走
        if let c = category(categoryID(for: o)) { return c.palette }
        switch o.kind {
        case .fixed: return .fixed
        case .appt: return .appt
        case .task: return .task
        case .life: return .life
        case .grow: return Palette.goal(goal(o.goalID)?.color ?? 0)
        }
    }

    /// 这段安排现在用的颜色序号（nil = 默认）
    func colorChoice(for o: Occ) -> Int? {
        if o.key.hasPrefix("b:") { return data.blocks.first { $0.id == o.sourceID }?.color }
        if o.key.hasPrefix("a:") { return data.appointments.first { $0.id == o.sourceID }?.color }
        if o.key.hasPrefix("t:") { return data.tasks.first { $0.id == o.sourceID }?.color }
        return nil
    }

    /// 换颜色：每周固定的整条一起换，约定和事项只换这一件。可撤销。
    func setColor(_ o: Occ, _ c: Int?) {
        if o.key.hasPrefix("b:"), var b = data.blocks.first(where: { $0.id == o.sourceID }) {
            b.color = c
            commit("换颜色", upserts: [.block(b)])
        } else if o.key.hasPrefix("a:"), var a = data.appointments.first(where: { $0.id == o.sourceID }) {
            a.color = c
            commit("换颜色", upserts: [.appointment(a)])
        } else if o.key.hasPrefix("t:"), var t = data.tasks.first(where: { $0.id == o.sourceID }) {
            t.color = c
            commit("换颜色", upserts: [.task(t)])
        }
    }

    /// Build 28：这段安排现在的提醒方式（nil = 跟设置走）
    func reminderChoice(for o: Occ) -> (kind: ReminderKind?, before: Int?) {
        func k(_ s: String?) -> ReminderKind? { s.flatMap(ReminderKind.init(rawValue:)) }
        if o.key.hasPrefix("b:"), let b = data.blocks.first(where: { $0.id == o.sourceID }) { return (k(b.reminder), b.remindBefore) }
        if o.key.hasPrefix("a:"), let a = data.appointments.first(where: { $0.id == o.sourceID }) { return (k(a.reminder), a.remindBefore) }
        if o.key.hasPrefix("t:"), let t = data.tasks.first(where: { $0.id == o.sourceID }) { return (k(t.reminder), t.remindBefore) }
        return (nil, nil)
    }

    /// 一下改提醒：每周固定的整条一起改（每周这几天都提醒），约定和事项只改这一件。可撤销。
    func setReminder(_ o: Occ, _ kind: ReminderKind?, before: Int? = nil) {
        let raw = kind?.rawValue
        if o.key.hasPrefix("b:"), var b = data.blocks.first(where: { $0.id == o.sourceID }) {
            b.reminder = raw; b.remindBefore = before
            commit("改提醒", upserts: [.block(b)])
        } else if o.key.hasPrefix("a:"), var a = data.appointments.first(where: { $0.id == o.sourceID }) {
            a.reminder = raw; a.remindBefore = before
            commit("改提醒", upserts: [.appointment(a)])
        } else if o.key.hasPrefix("t:"), var t = data.tasks.first(where: { $0.id == o.sourceID }) {
            t.reminder = raw; t.remindBefore = before
            commit("改提醒", upserts: [.task(t)])
        }
    }

    func monday(offset: Int) -> Date { Cal.add(Cal.monday(of: now), days: offset * 7) }

    func day(_ d: Date) -> (items: [Occ], issues: [Issue]) {
        let snapshot = data // 读一次 data，界面才会在数据变化时刷新
        let k = Cal.key(d)
        if let hit = scheduleCache[k] { return hit }
        let built = Schedule.build(day: d, data: snapshot)
        if scheduleCache.count > 120 { scheduleCache.removeAll(keepingCapacity: true) }
        scheduleCache[k] = built
        return built
    }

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

    func disposition(_ key: String, day: String, start: Int? = nil) -> OccurrenceDispositionRecord? {
        data.occurrenceDispositions?.first {
            $0.key == key && $0.day == day && (start == nil || $0.start == nil || $0.start == start)
        }
    }

    private func replaceDisposition(_ value: OccurrenceDispositionRecord?, replacing old: OccurrenceDispositionRecord) {
        var values = data.occurrenceDispositions ?? []
        values.removeAll { $0.key == old.key && $0.day == old.day && $0.start == old.start }
        if let value { values.append(value) }
        data.occurrenceDispositions = values
    }

    @discardableResult
    func resolve(_ occurrence: Occ, as status: OccurrenceDisposition) -> Bool {
        guard !isDone(occurrence.key),
              disposition(occurrence.key, day: occurrence.day, start: occurrence.start) == nil else { return false }
        var updates: [Entity] = []
        // Build 34：固定行程、生活必需、目标时间也能标「跳过」「取消」这一次（不动模板）
        if occurrence.kind != .task && status == .deferred { return false }
        if status != .skipped && occurrence.kind == .task {
            guard occurrence.kind == .task,
                  var task = data.tasks.first(where: { $0.id == occurrence.sourceID && $0.day == occurrence.day })
            else { return false }
            task.day = nil
            task.start = nil
            task.end = nil
            if status == .deferred { task.deferCount = (task.deferCount ?? 0) + 1 }
            updates.append(.task(task))
        }
        let record = OccurrenceDispositionRecord(key: occurrence.key, day: occurrence.day,
                                                title: occurrence.title, status: status, start: occurrence.start)
        commit("\(status.title)：\(occurrence.title)", upserts: updates, disposition: record)
        return true
    }

    /// 任务状态、计时与完成记录使用同一个变更集。
    func complete(_ o: Occ, minutes: Int?, countsForOutcome: Bool, entry: TimeEntry? = nil,
                  note: String? = nil, difficulty: String? = nil, nextStep: String? = nil,
                  result: String? = nil, pauses: Int? = nil) {
        guard !isDone(o.key), disposition(o.key, day: o.day, start: o.start)?.status != .skipped else { return }
        let updates = completionChanges(o, minutes: minutes, countsForOutcome: countsForOutcome,
                                        note: note, difficulty: difficulty, nextStep: nextStep, result: result,
                                        method: entry == nil ? (minutes == nil ? "tap" : "manual") : "timer",
                                        entry: entry, pauses: pauses)
        commit("完成：\(o.title)", upserts: updates + (entry.map { [.entry($0)] } ?? []))
    }

    private func completionChanges(_ o: Occ, minutes: Int? = nil, countsForOutcome: Bool = false,
                                   note: String? = nil, difficulty: String? = nil, nextStep: String? = nil,
                                   result: String? = nil, method: String = "tap", entry: TimeEntry? = nil,
                                   pauses: Int? = nil) -> [Entity] {
        let g = goal(o.goalID)
        var record = Completion(key: o.key, day: o.day, title: o.title, minutes: minutes, plannedMinutes: o.plannedMinutes,
                                goalID: o.goalID, stageID: g?.activeStage?.id, countsForOutcome: countsForOutcome,
                                note: note, difficulty: difficulty, nextStep: nextStep,
                                taskID: o.kind == .task ? o.sourceID : nil, occurrenceID: o.key,
                                result: result, reviewTimeKind: o.kind)
        record.method = method
        record.startedAt = entry?.startedAt
        record.endedAt = entry?.endedAt ?? now
        if let entry {
            record.pausedSeconds = max(0, Int(entry.endedAt.timeIntervalSince(entry.startedAt)) - entry.seconds)
            record.pauses = pauses ?? 0
        }
        var updates: [Entity] = [.completion(record)]
        if o.kind == .task, var task = data.tasks.first(where: { $0.id == o.sourceID }) {
            task.doneAt = now
            updates.append(.task(task))
            if let next = nextRepeat(of: task) { updates.append(.task(next)) }
        }
        return updates
    }

    /// Build 34：每周/月/年重复的事（续费、缴费）做完，出下一期：截止日往后推，留在同一个清单
    func nextRepeat(of task: TaskItem) -> TaskItem? {
        guard let rule = task.repeats, let dl = task.deadline else { return nil }
        let comp: Calendar.Component = rule == "week" ? .weekOfYear : rule == "year" ? .year : .month
        var due = Cal.cal.date(byAdding: comp, value: 1, to: dl) ?? dl
        // 拖了好几期才做：直接跳到今天以后的那一期
        var guardCount = 0
        while due < Cal.cal.startOfDay(for: now), guardCount < 60 {
            due = Cal.cal.date(byAdding: comp, value: 1, to: due) ?? due; guardCount += 1
        }
        // 已经有下一期了（取消完成又完成），不再出一条
        if data.tasks.contains(where: { $0.id != task.id && $0.doneAt == nil && $0.title == task.title
            && $0.personalListID == task.personalListID && $0.repeats == task.repeats }) { return nil }
        var next = task
        next.id = UUID(); next.doneAt = nil; next.deadline = due
        next.day = nil; next.start = nil; next.end = nil; next.deferCount = nil
        next.partOf = nil; next.partNo = nil; next.partCount = nil
        next.steps = task.steps.map { $0.map { var s = $0; s.done = false; return s } }
        return next
    }

    static func repeatText(_ rule: String?) -> String? {
        switch rule { case "week": "每周"; case "month": "每月"; case "year": "每年"; default: nil }
    }

    @discardableResult
    func completeTasks(_ ids: Set<UUID>) -> Int {
        let occurrences = data.tasks.filter { ids.contains($0.id) && $0.doneAt == nil }
            .map { occ(for: $0) }
            .filter { !isDone($0.key) && disposition($0.key, day: $0.day, start: $0.start)?.status != .skipped }
        if !occurrences.isEmpty {
            commit("批量完成 \(occurrences.count) 件事项", upserts: occurrences.flatMap { completionChanges($0, method: "batch") })
        }
        return occurrences.count
    }

    func saveReflection(_ reflection: ReviewReflection, period: String, addToInbox: Bool) {
        var reflections = data.reviewReflections ?? [:]
        reflections[period] = reflection
        data.reviewReflections = reflections
        if addToInbox && !reflection.nextStep.isEmpty {
            saveTask(TaskItem(title: reflection.nextStep, list: .inbox), title: "从回顾添加下一步")
        } else {
            save()
        }
    }

    /// 打勾直接完成：不弹面板。目标练习默认算进本周成果，反馈条里可以改。
    @discardableResult
    func quickComplete(_ o: Occ) -> UUID? {
        complete(o, minutes: nil, countsForOutcome: asksOutcome(o))
        return isDone(o.key) ? data.changes.first?.id : nil
    }

    /// 反馈条：记感受、一句话、是否算成果。只改传进来的那一项。
    func setFeedback(_ key: String, feeling: Int? = nil, note: String? = nil, counts: Bool? = nil) {
        guard var c = completion(key) else { return }
        if let feeling { c.feeling = feeling }
        if let note { c.note = note.isEmpty ? nil : note }
        if let counts { c.countsForOutcome = counts }
        commit("完成反馈：\(c.title)", upserts: [.completion(c)])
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

    // MARK: Build 36：习惯，目标的本周结果和每天结果

    /// 没归档的习惯
    var habits: [Habit] { (data.habits ?? []).filter { $0.archived != true } }

    /// 这一天要做的习惯：有时间的按时间排在前面，全天的在后面
    func habitsDue(on day: String) -> [Habit] {
        habits.filter { $0.due(on: day) }.sorted { a, b in
            if (a.start ?? 100_000) != (b.start ?? 100_000) { return (a.start ?? 100_000) < (b.start ?? 100_000) }
            return a.title < b.title
        }
    }

    func habit(_ id: UUID) -> Habit? { (data.habits ?? []).first { $0.id == id } }

    func saveHabit(_ h: Habit) {
        var h = h
        h.title = h.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.since == nil { h.since = Cal.key(now) }
        if h.days.isEmpty { h.days = Array(0...6) }
        h.days = Array(Set(h.days)).sorted()
        if let a = h.start, let b = h.end, b <= a { h.end = min(24 * 60, a + 30) }
        commit("习惯：\(h.title)", upserts: [.habit(h)])
    }

    func deleteHabit(_ h: Habit) {
        commit("删除习惯：\(h.title)", deletes: [.habit(h)])
    }

    /// 打勾或取消。和心情一样是轻量记录，直接存盘
    func toggleHabit(_ id: UUID, day: String) {
        guard var all = data.habits, let i = all.firstIndex(where: { $0.id == id }) else { return }
        if let j = all[i].checks.firstIndex(of: day) {
            all[i].checks.remove(at: j)
        } else {
            all[i].checks.append(day)
            all[i].checks.sort()
        }
        data.habits = all
        save()
    }

    /// 这一周的周一（目标的本周结果按它存）
    func weekKey(_ d: Date? = nil) -> String { Cal.key(Cal.monday(of: d ?? now)) }

    func weekResults(_ g: Goal, week: String? = nil) -> [Step] { g.weekResults?[week ?? weekKey()] ?? [] }

    /// 加一个本周结果（一周最多 3 个）
    func addWeekResult(_ g: Goal, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var x = goal(g.id) else { return }
        var all = x.weekResults ?? [:]
        let k = weekKey()
        var items = all[k] ?? []
        guard items.count < 3 else { return }
        items.append(Step(title: String(t.prefix(40))))
        all[k] = items
        x.weekResults = all
        commit("本周结果：\(t)", upserts: [.goal(x)])
    }

    func removeWeekResult(_ g: Goal, _ id: UUID) {
        guard var x = goal(g.id) else { return }
        let k = weekKey()
        var all = x.weekResults ?? [:]
        all[k]?.removeAll { $0.id == id }
        if all[k]?.isEmpty == true { all[k] = nil }
        x.weekResults = all.isEmpty ? nil : all
        commit("删掉本周结果：\(g.title)", upserts: [.goal(x)])
    }

    /// 本周结果打勾（轻量，直接存盘）
    func toggleWeekResult(_ goalID: UUID, _ id: UUID, week: String? = nil) {
        let k = week ?? weekKey()
        guard let gi = data.goals.firstIndex(where: { $0.id == goalID }),
              let si = data.goals[gi].weekResults?[k]?.firstIndex(where: { $0.id == id }) else { return }
        data.goals[gi].weekResults?[k]?[si].done.toggle()
        save()
    }

    func setDailyResult(_ g: Goal, _ on: Bool) {
        guard var x = goal(g.id) else { return }
        x.dailyResult = on ? true : nil
        commit((on ? "每天交一个结果：" : "不再每天交结果：") + g.title, upserts: [.goal(x)])
    }

    /// 要每天交一个结果的目标
    var dailyResultGoals: [Goal] { activeGoals.filter { $0.dailyResult == true } }

    func dayResult(_ g: Goal, day: String) -> String? { g.dayResults?[day] }

    /// 记下（或清掉）某天交的结果。轻量，直接存盘
    func setDayResult(_ goalID: UUID, day: String, _ text: String) {
        guard let gi = data.goals.firstIndex(where: { $0.id == goalID }) else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var all = data.goals[gi].dayResults ?? [:]
        all[day] = t.isEmpty ? nil : String(t.prefix(80))
        data.goals[gi].dayResults = all.isEmpty ? nil : all
        save()
    }

    // MARK: 心情与原因（轻量记录，直接存盘，不进撤销列表）

    func mood(_ day: String) -> DayMood? { data.moods?[day] }

    func setMood(_ day: String, score: Int?, note: String? = nil) {
        var all = data.moods ?? [:]
        if let score {
            all[day] = DayMood(score: max(1, min(5, score)), note: note ?? all[day]?.note, at: now)
        } else {
            all[day] = nil
        }
        data.moods = all
        save()
    }

    func setMoodNote(_ day: String, _ note: String) {
        guard var m = data.moods?[day] else { return }
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
        m.note = t.isEmpty ? nil : String(t.prefix(60))
        data.moods?[day] = m
        save()
    }

    /// 跳过/延期之后点的原因，写回那一条处理记录
    func setReason(_ key: String, day: String, start: Int?, reason: SkipReason?) {
        guard var values = data.occurrenceDispositions,
              let i = values.firstIndex(where: { $0.key == key && $0.day == day && (start == nil || $0.start == nil || $0.start == start) })
        else { return }
        values[i].reason = reason?.rawValue
        data.occurrenceDispositions = values
        save()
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
        placeTask(id, relativeTo: targetID, after: false)
    }

    // MARK: 今天要做（没有具体时间，按顺序做）

    /// 某天要做、但没定几点的事，按排好的顺序；做完的也留着（划掉）
    func dayList(_ day: String) -> [TaskItem] {
        data.tasks.filter { $0.day == day && $0.start == nil && $0.personalListID == nil }
    }

    /// 放到某天要做（默认今天），排在那天清单的最后；从收集箱里拿走
    @discardableResult
    func putOnDay(_ ids: [UUID], day: String? = nil) -> Int {
        let key = day ?? Cal.key(now)
        var ups: [Entity] = []
        for id in ids {
            guard var t = data.tasks.first(where: { $0.id == id }), t.doneAt == nil else { continue }
            t.day = key; t.start = nil; t.end = nil
            if t.personalListID == nil && (t.list == .inbox || t.list == .someday) { t.list = .next }
            ups.append(.task(t))
        }
        guard !ups.isEmpty else { return 0 }
        commit(key == Cal.key(now) ? "放到今天：\(ups.count) 件" : "放到 \(key)：\(ups.count) 件", upserts: ups)
        // 挪到清单最后，顺序就是「最后放进来的排最后」
        moveToEnd(ids)
        return ups.count
    }

    /// 把这些事按给的顺序挪到最后（「要做」清单按 tasks 里的先后排）
    func moveToEnd(_ ids: [UUID]) {
        for id in ids {
            if let i = data.tasks.firstIndex(where: { $0.id == id }) { data.tasks.append(data.tasks.remove(at: i)) }
        }
        save()
    }

    /// 从今天要做里拿出来，放回收集箱
    func backToInbox(_ id: UUID) {
        guard var t = data.tasks.first(where: { $0.id == id }) else { return }
        t.day = nil; t.start = nil; t.end = nil
        if t.list == .next && t.personalListID == nil { t.list = .inbox }
        commit("放回收集箱：" + t.title, upserts: [.task(t)])
    }

    /// 过了那天还没做完的「某天要做」，回到收集箱。只是整理，不记进修改记录。
    func rollOverDayLists() {
        let today = Cal.key(now)
        var changed = false
        for i in data.tasks.indices {
            let t = data.tasks[i]
            guard let d = t.day, d < today, t.start == nil, t.doneAt == nil, !isDone("t:" + t.id.uuidString) else { continue }
            data.tasks[i].day = nil
            if data.tasks[i].list == .next && data.tasks[i].personalListID == nil { data.tasks[i].list = .inbox }
            changed = true
        }
        if changed { save() }
    }

    func placeTask(_ id: UUID, relativeTo targetID: UUID, after: Bool) {
        guard id != targetID,
              let source = data.tasks.firstIndex(where: { $0.id == id }),
              let target = data.tasks.firstIndex(where: { $0.id == targetID }) else { return }
        let task = data.tasks.remove(at: source)
        let targetIndex = source < target ? target - 1 : target
        data.tasks.insert(task, at: targetIndex + (after ? 1 : 0))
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
            if day > occurrence.day || (day == occurrence.day && start > occurrence.start) {
                task.deferCount = (task.deferCount ?? 0) + 1
            }
            task.day = day
            task.start = start
            task.end = end
            commit("调整事项：\(task.title)", upserts: [.task(task)])
        case .fixed, .life, .grow:
            // Build 34：固定行程、吃饭这类只改这一天，不动每周模板；不能挪到别的天
            guard day == occurrence.day,
                  var block = data.blocks.first(where: { $0.id == occurrence.sourceID }) else { return nil }
            var moves = block.moves ?? [:]
            if start == block.start && end == block.end { moves[day] = nil } else { moves[day] = [start, end] }
            // 只留最近两个月的，免得越存越多
            let oldest = Cal.key(Cal.add(now, days: -60))
            moves = moves.filter { $0.key >= oldest }
            block.moves = moves.isEmpty ? nil : moves
            commit("\(Cal.md(Cal.date(day))) \(block.title) 改到 \(Cal.hm(start))", upserts: [.block(block)])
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
    func scheduleTask(_ task: TaskItem, day: String, start: Int, minutes: Int, allowOverlap: Bool = false) -> Bool {
        guard task.doneAt == nil, minutes >= SlotMath.snap, start + minutes <= 24 * 60,
              allowOverlap || minutes <= freeMinutes(day: day, start: start, excluding: task.id) else { return false }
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
    func scheduleAppointment(_ appointment: Appointment, allowOverlap: Bool = false) -> Bool {
        let minutes = appointment.end - appointment.start
        guard minutes >= SlotMath.snap, appointment.end <= 24 * 60,
              allowOverlap || minutes <= freeMinutes(day: appointment.day, start: appointment.start, excluding: appointment.id) else { return false }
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
    func editPersonalList(_ id: UUID, name: String, emoji: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, var lists = data.personalLists,
              let index = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[index].name = title
        lists[index].emoji = emoji
        commit("编辑清单：\(title)", upserts: [.personalLists(lists)])
    }

    func movePersonalList(_ id: UUID, by d: Int) {
        guard var l = data.personalLists, let i = l.firstIndex(where: { $0.id == id }), l.indices.contains(i + d) else { return }
        l.swapAt(i, i + d)
        commit("调整清单顺序", upserts: [.personalLists(l)])
    }
    func reorderPersonalList(_ id: UUID, before targetID: UUID) {
        placePersonalList(id, relativeTo: targetID, after: false)
    }

    func placePersonalList(_ id: UUID, relativeTo targetID: UUID, after: Bool) {
        guard id != targetID, var lists = data.personalLists,
              let source = lists.firstIndex(where: { $0.id == id }),
              let target = lists.firstIndex(where: { $0.id == targetID }) else { return }
        let item = lists.remove(at: source)
        let targetIndex = source < target ? target - 1 : target
        lists.insert(item, at: targetIndex + (after ? 1 : 0))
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

    var displayedGoals: [Goal] {
        activeGoals.enumerated().sorted {
            ($0.element.displayOrder ?? Int.max, $0.offset) < ($1.element.displayOrder ?? Int.max, $1.offset)
        }.map(\.element)
    }

    func placeGoal(_ id: UUID, relativeTo targetID: UUID, after: Bool) {
        var goals = displayedGoals
        guard id != targetID, let from = goals.firstIndex(where: { $0.id == id }),
              let to = goals.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = goals.remove(at: from)
        goals.insert(moved, at: to - (from < to ? 1 : 0) + (after ? 1 : 0))
        let updates = goals.enumerated().compactMap { index, value -> Entity? in
            guard value.displayOrder != index else { return nil }
            var goal = value
            goal.displayOrder = index
            return .goal(goal)
        }
        if !updates.isEmpty { commit("调整目标展示顺序", upserts: updates) }
    }

    @discardableResult
    func scheduleTasks(_ ids: Set<UUID>, day: String, start: Int) -> Bool {
        let tasks = data.tasks.filter { ids.contains($0.id) }
        guard !tasks.isEmpty, tasks.count == ids.count, start.isMultiple(of: SlotMath.snap), start >= awake.0, start < awake.1,
              tasks.allSatisfy({ $0.doneAt == nil && $0.day == nil }) else { return false }
        let date = Cal.date(day)
        var cursor = start
        var scheduled: [Entity] = []
        for var task in tasks {
            let raw = min(awake.1 - awake.0, max(SlotMath.snap, task.estimate ?? 30))
            let length = ((raw + SlotMath.snap - 1) / SlotMath.snap) * SlotMath.snap
            let end = cursor + length
            let endDate = Cal.cal.date(byAdding: .minute, value: end, to: date) ?? date
            guard end <= awake.1, length <= freeMinutes(day: day, start: cursor),
                  task.deadline.map({ endDate <= $0 }) ?? true else { return false }
            task.day = day
            task.start = cursor
            task.end = end
            scheduled.append(.task(task))
            cursor = end
        }
        commit("批量安排 \(tasks.count) 件事项", upserts: scheduled)
        return true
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
        // Build 29：开始计时就把「现在在做」记下来
        if data.doing != nil { stopDoing() }
        data.focus = RunningFocus(key: o.key, title: o.title, emoji: o.emoji, day: o.day, plannedStart: o.start,
                                  plannedMinutes: o.plannedMinutes, goalID: o.goalID, startedAt: now, kind: o.kind)
        save()
    }

    /// Build 29：「现在在做」的开始和停下（不进撤销记录；停下时记的那段可撤销）
    func setDoing(_ d: NowDoing?) {
        data.doing = d
        save()
    }

    /// Build 29：补记时「做了」：按计划算完成（不计时），一步可撤销
    @discardableResult
    func confirmAsPlanned(_ list: [Occ]) -> Int {
        let os = list.filter { !isDone($0.key) && disposition($0.key, day: $0.day, start: $0.start) == nil }
        guard !os.isEmpty else { return 0 }
        commit(os.count == 1 ? "做了：\(os[0].title)" : "按计划做了 \(os.count) 件",
               upserts: os.flatMap { completionChanges($0, minutes: $0.minutes, method: "batch", entry: plannedEntry($0, $0.start, $0.end)) })
        return os.count
    }

    // MARK: Build 30：实际时间

    /// 这一天 s–e 分钟对应的真实时间
    private func plannedEntry(_ o: Occ, _ s: Int, _ e: Int) -> TimeEntry {
        let base = Cal.cal.startOfDay(for: Cal.date(o.day))
        let a = base.addingTimeInterval(TimeInterval(max(0, s) * 60))
        let z = base.addingTimeInterval(TimeInterval(min(24 * 60, max(s, e)) * 60))
        return TimeEntry(key: o.key, startedAt: a, endedAt: z, seconds: max(0, e - s) * 60)
    }

    /// 实际开始、结束（分钟）；没记过实际时间的是 nil
    func actualRange(_ key: String) -> (Int, Int)? {
        guard let c = completion(key), let s = c.startedAt else { return nil }
        let base = Cal.cal.startOfDay(for: Cal.date(c.day))
        func m(_ t: Date) -> Int { min(24 * 60, max(0, Int((t.timeIntervalSince(base) / 60).rounded()))) }
        return (m(s), m(c.endedAt ?? s))
    }

    private func actualChanges(_ o: Occ, _ s: Int, _ e: Int) -> [Entity] {
        let entry = plannedEntry(o, s, e)
        if var c = completion(o.key) {
            c.startedAt = entry.startedAt
            c.endedAt = entry.endedAt
            c.minutes = max(0, e - s)
            return [.completion(c)]
        }
        return completionChanges(o, minutes: max(0, e - s), method: "edit", entry: entry)
    }

    /// 实际结束改到 end 以后，后面会被挤到的：做完了但没记实际时间的，顺延实际时间；还没做的单次事项和约定，顺延计划。
    /// 一件接一件往后推，碰到没挤到的就停。
    func actualShift(after o: Occ, end: Int) -> [(occ: Occ, start: Int, end: Int)] {
        let items = day(Cal.date(o.day)).items.filter {
            $0.kind != .life && $0.key != o.key && $0.start >= o.start
                && disposition($0.key, day: $0.day, start: $0.start) == nil
        }.sorted { $0.start < $1.start }
        var cursor = end
        var out: [(occ: Occ, start: Int, end: Int)] = []
        for x in items {
            guard x.start < cursor else { break }
            if isDone(x.key) {
                guard completion(x.key)?.startedAt == nil else { break }
            } else {
                guard x.kind == .task || x.kind == .appt else { break }
            }
            let shift = cursor - x.start
            guard x.end + shift <= 24 * 60 else { break }
            out.append((x, x.start + shift, x.end + shift))
            cursor = x.end + shift
        }
        return out
    }

    /// 记下（或改）实际时间；没完成的顺带算完成。shift 里的一起顺延。一步可撤销。
    func setActual(_ o: Occ, start s: Int, end e: Int, shift: [(occ: Occ, start: Int, end: Int)] = []) {
        guard e > s else { return }
        var ups = actualChanges(o, s, e)
        for x in shift {
            if isDone(x.occ.key) {
                ups += actualChanges(x.occ, x.start, x.end)
            } else if x.occ.kind == .task, var t = data.tasks.first(where: { $0.id == x.occ.sourceID }) {
                t.start = x.start; t.end = x.end
                ups.append(.task(t))
            } else if x.occ.kind == .appt, var a = data.appointments.first(where: { $0.id == x.occ.sourceID }) {
                a.start = x.start; a.end = x.end
                ups.append(.appointment(a))
            }
        }
        let head = "实际时间：\(o.title) \(Cal.hm(s))–\(Cal.hm(e))"
        commit(shift.isEmpty ? head : head + "，后面顺延 \(shift.count) 件", upserts: ups)
    }

    /// 打了勾、没记实际时间的，都按计划算
    @discardableResult
    func actualAsPlanned(_ list: [Occ]) -> Int {
        let os = list.filter { isDone($0.key) && completion($0.key)?.startedAt == nil }
        guard !os.isEmpty else { return 0 }
        commit(os.count == 1 ? "按计划：\(os[0].title)" : "按计划 \(os.count) 件", upserts: os.flatMap { actualChanges($0, $0.start, $0.end) })
        return os.count
    }

    func pauseFocus() {
        guard var f = data.focus else { return }
        if let p = f.pausedAt {
            f.pausedSeconds += Int(now.timeIntervalSince(p))
            f.pausedAt = nil
        } else {
            f.pausedAt = now
            f.pauses = (f.pauses ?? 0) + 1
        }
        data.focus = f
        save()
    }

    func extendFocus(_ m: Int) {
        data.focus?.plannedMinutes += m
        save()
    }

    /// Build 28：计时加时间。计划时长加上，日程里这件事（单次的事项或约定）的结束时间也跟着往后改，可撤销。
    /// 返回会被挤到的后面几件（单次的事项和约定），让用户决定要不要往后推。
    @discardableResult
    func extendRunning(by m: Int) -> (pushable: [Occ], overlap: Int) {
        guard var f = data.focus, m > 0 else { return ([], 0) }
        let oldEnd = f.plannedStart + f.plannedMinutes
        f.plannedMinutes += m
        data.focus = f
        let newEnd = min(24 * 60, f.plannedStart + f.plannedMinutes)
        if f.key.hasPrefix("t:"), var t = data.tasks.first(where: { "t:" + $0.id.uuidString == f.key }),
           t.day == f.day, let s = t.start, s == f.plannedStart {
            t.end = newEnd
            t.estimate = newEnd - s
            commit("加时间：\(f.title)", upserts: [.task(t)])
        } else if f.key.hasPrefix("a:"), var a = data.appointments.first(where: { "a:" + $0.id.uuidString == f.key }),
                  a.day == f.day, a.start == f.plannedStart {
            a.end = newEnd
            commit("加时间：\(f.title)", upserts: [.appointment(a)])
        } else {
            save()
        }
        return laterSingles(day: f.day, after: oldEnd, until: newEnd, excluding: f.key)
    }

    /// 这天从 after 起、在 until 之前开始的单次事项和约定（会被挤到的），和挤进去多少分钟
    func laterSingles(day: String, after: Int, until: Int, excluding key: String) -> (pushable: [Occ], overlap: Int) {
        let items = self.day(Cal.date(day)).items.filter {
            ($0.kind == .task || $0.kind == .appt) && $0.key != key && !isDone($0.key)
                && disposition($0.key, day: $0.day, start: $0.start) == nil && $0.start >= after
        }.sorted { $0.start < $1.start }
        guard let first = items.first, first.start < until else { return ([], 0) }
        return (items, until - first.start)
    }

    /// 从 until 开始依次往后挪：被挤到的往后推到前一件结束，后面没挤到的不动（推到 24:00 以后的不动）。一步可撤销。返回推了几件。
    @discardableResult
    func pushLater(_ list: [Occ], from until: Int) -> Int {
        var ups: [Entity] = []
        var cursor = until
        for o in list.sorted(by: { $0.start < $1.start }) {
            guard o.start < cursor else { break }
            let shift = cursor - o.start
            guard o.end + shift <= 24 * 60 else { break }
            if o.kind == .task, var t = data.tasks.first(where: { $0.id == o.sourceID }), let s = t.start, let e = t.end {
                t.start = s + shift; t.end = e + shift
                t.deferCount = (t.deferCount ?? 0) + 1
                ups.append(.task(t))
            } else if o.kind == .appt, var a = data.appointments.first(where: { $0.id == o.sourceID }) {
                a.start += shift; a.end += shift
                ups.append(.appointment(a))
            } else { break }
            cursor = o.end + shift
        }
        guard !ups.isEmpty else { return 0 }
        commit("往后推 \(ups.count) 件", upserts: ups)
        return ups.count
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

    @discardableResult
    func finishFocus(countsForOutcome: Bool) -> Occ? {
        guard let focus = data.focus else { return nil }
        let seconds = focusElapsed(at: now)
        let entry = TimeEntry(key: focus.key, startedAt: focus.startedAt, endedAt: now, seconds: seconds)
        let minutes = Int((Double(seconds) / 60).rounded())
        let task = data.tasks.first { "t:" + $0.id.uuidString == focus.key }
        let occurrence = Occ(key: focus.key, kind: task != nil ? .task : focus.kind ?? (focus.goalID == nil ? .fixed : .grow),
                             title: focus.title, emoji: focus.emoji, start: focus.plannedStart,
                             end: focus.plannedStart + focus.plannedMinutes, day: focus.day,
                             sourceID: task?.id ?? UUID(), goalID: focus.goalID, plannedMinutes: focus.plannedMinutes)
        data.focus = nil
        if var existing = completion(occurrence.key) {
            if existing.minutes == nil { existing.minutes = minutes }
            existing.startedAt = existing.startedAt ?? entry.startedAt
            existing.endedAt = entry.endedAt
            existing.method = "timer"
            existing.pauses = focus.pauses ?? 0
            existing.pausedSeconds = max(0, Int(entry.endedAt.timeIntervalSince(entry.startedAt)) - entry.seconds)
            commit("完成专注：" + focus.title, upserts: [.completion(existing), .entry(entry)])
        } else if disposition(occurrence.key, day: occurrence.day, start: occurrence.start)?.status == .skipped {
            save()
            return nil
        } else {
            complete(occurrence, minutes: minutes, countsForOutcome: countsForOutcome, entry: entry, pauses: focus.pauses ?? 0)
        }
        return occurrence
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
        if data.startedUsing == nil { data.startedUsing = earliestUse(); data.startedFresh = false }
        save()
    }

    func eraseAll() {
        data = AppData()
        data.startedUsing = now
        data.startedFresh = true
        save()
    }

    /// 旧数据里最早有动静的那天（打勾、改动、补记）
    func earliestUse() -> Date {
        var dates: [Date] = data.completions.map(\.at) + data.changes.map(\.at)
        dates += (data.logs ?? []).map { Cal.date($0.day) }
        dates += data.completions.map { Cal.date($0.day) }
        return dates.min() ?? now
    }

    func setAwake(_ s: Int, _ e: Int) {
        // 起床必须早于睡觉至少 1 小时，否则周看板的时间范围无效
        data.awakeStart = min(max(0, s), 22 * 60)
        data.awakeEnd = min(24 * 60 - 1, max(e, data.awakeStart + 60))
        save()
    }
}

// MARK: - Build 32：步骤

extension AppStore {
    /// 这一段对应的那件事（单次事项或约定）有没有步骤
    func steps(of o: Occ) -> [Step] {
        switch o.kind {
        case .task: return data.tasks.first { $0.id == o.sourceID }?.steps ?? []
        case .appt: return data.appointments.first { $0.id == o.sourceID }?.steps ?? []
        default:
            // Build 35：每周安排的流程，勾按天记
            guard o.key.hasPrefix("b:"), let b = data.blocks.first(where: { $0.id == o.sourceID }) else { return [] }
            let done = Set(b.stepsDone?[o.day] ?? [])
            return (b.steps ?? []).map { var s = $0; s.done = done.contains(s.id); return s }
        }
    }

    func steps(ofTask id: UUID) -> [Step] { data.tasks.first { $0.id == id }?.steps ?? [] }

    /// 打勾 / 取消一步。打勾只是记一下，不进修改记录（像勾购物清单）。返回：这一下之后是不是全部打完了
    @discardableResult
    func toggleStep(_ stepID: UUID, of o: Occ) -> Bool {
        var all = false
        func flip(_ steps: inout [Step]?) {
            guard var s = steps, let i = s.firstIndex(where: { $0.id == stepID }) else { return }
            s[i].done.toggle()
            all = s[i].done && s.allSatisfy(\.done)
            steps = s
        }
        switch o.kind {
        case .task:
            guard let i = data.tasks.firstIndex(where: { $0.id == o.sourceID }) else { return false }
            flip(&data.tasks[i].steps)
        case .appt:
            guard let i = data.appointments.firstIndex(where: { $0.id == o.sourceID }) else { return false }
            flip(&data.appointments[i].steps)
        default:
            guard o.key.hasPrefix("b:"), let i = data.blocks.firstIndex(where: { $0.id == o.sourceID }) else { return false }
            let ids = (data.blocks[i].steps ?? []).map(\.id)
            var map = data.blocks[i].stepsDone ?? [:]
            var done = Set(map[o.day] ?? [])
            if done.contains(stepID) { done.remove(stepID) } else { done.insert(stepID) }
            done.formIntersection(ids)
            all = done.contains(stepID) && done.count == ids.count && !ids.isEmpty
            map[o.day] = done.isEmpty ? nil : Array(done)
            // 只留最近 30 天的勾
            let cutoff = Cal.key(Cal.add(now, days: -30))
            map = map.filter { $0.key >= cutoff }
            data.blocks[i].stepsDone = map.isEmpty ? nil : map
        }
        motionTick &+= 1
        save()
        return all
    }

    /// 把一步拉出来，单独排进时间线（从现在往后第一段 30 分钟的空），带闹钟。可撤销。返回排到的时间
    func pullOutStep(_ stepID: UUID, of o: Occ) -> (day: String, start: Int)? {
        let parentSteps = steps(of: o)
        guard let step = parentSteps.first(where: { $0.id == stepID }) else { return nil }
        let today = Cal.key(now)
        let day = max(o.day, today)
        let date = Cal.date(day)
        let from = day == today ? ((Cal.minute(now) + 14) / 15) * 15 : awake.0
        let gaps = Schedule.gaps(self.day(date).items, awake: awake, min: 30)
        guard let gap = gaps.first(where: { $0.1 - max($0.0, from) >= 30 }) else { return nil }
        let start = max(gap.0, from)
        var t = TaskItem(title: step.title, list: .next)
        t.day = day; t.start = start; t.end = start + 30; t.estimate = 30
        t.reminder = ReminderKind.alarm.rawValue
        t.partOf = o.title
        var ups: [Entity] = [.task(t)]
        let left = parentSteps.filter { $0.id != stepID }
        switch o.kind {
        case .task:
            guard var p = data.tasks.first(where: { $0.id == o.sourceID }) else { return nil }
            p.steps = left.isEmpty ? nil : left
            ups.append(.task(p))
        case .appt:
            guard var p = data.appointments.first(where: { $0.id == o.sourceID }) else { return nil }
            p.steps = left.isEmpty ? nil : left
            ups.append(.appointment(p))
        default: return nil
        }
        commit("单独排进时间线：" + step.title, upserts: ups)
        return (day, start)
    }
}

extension AppStore {
    /// 在详情里直接加一步（和打勾一样，不进修改记录）
    /// Build 34：长按拖动换步骤的顺序（像打勾一样，不进修改记录）
    func moveStep(_ id: UUID, relativeTo target: UUID, after: Bool, of o: Occ) {
        func shift(_ steps: inout [Step]?) {
            guard var s = steps, let from = s.firstIndex(where: { $0.id == id }) else { return }
            let item = s.remove(at: from)
            guard let t = s.firstIndex(where: { $0.id == target }) else { return }
            s.insert(item, at: after ? t + 1 : t)
            steps = s
        }
        switch o.kind {
        case .task:
            guard let i = data.tasks.firstIndex(where: { $0.id == o.sourceID }) else { return }
            shift(&data.tasks[i].steps)
        case .appt:
            guard let i = data.appointments.firstIndex(where: { $0.id == o.sourceID }) else { return }
            shift(&data.appointments[i].steps)
        default:
            guard o.key.hasPrefix("b:"), let i = data.blocks.firstIndex(where: { $0.id == o.sourceID }) else { return }
            shift(&data.blocks[i].steps)
        }
        motionTick &+= 1
        save()
    }

    func addStep(_ title: String, to o: Occ) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        switch o.kind {
        case .task:
            guard let i = data.tasks.firstIndex(where: { $0.id == o.sourceID }) else { return }
            data.tasks[i].steps = (data.tasks[i].steps ?? []) + [Step(title: String(name.prefix(40)))]
        case .appt:
            guard let i = data.appointments.firstIndex(where: { $0.id == o.sourceID }) else { return }
            data.appointments[i].steps = (data.appointments[i].steps ?? []) + [Step(title: String(name.prefix(40)))]
        default:
            guard o.key.hasPrefix("b:"), let i = data.blocks.firstIndex(where: { $0.id == o.sourceID }) else { return }
            data.blocks[i].steps = (data.blocks[i].steps ?? []) + [Step(title: String(name.prefix(40)))]
        }
        motionTick &+= 1
        save()
    }
}
