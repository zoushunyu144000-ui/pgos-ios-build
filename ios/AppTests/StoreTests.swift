@testable import Features
import Foundation
import Testing

/// 原生第一版的数据规则：一次完成同时更新事项 / 时间 / 本周成果；撤销按变更记录准确还原；排期规则不覆盖固定行程
@MainActor
struct StoreTests {
    /// 2026-12-09（周三）07:12
    let now = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 7, minute: 12))!

    func sample() -> AppStore { AppStore(ephemeral: true, sample: true, fixedNow: now) }

    @Test func 批量完成单次撤销且不借用预计时长() throws {
        let store = sample()
        let tasks = Array(store.data.tasks.filter { $0.doneAt == nil }.prefix(2))
        #expect(tasks.count == 2)
        #expect(store.completeTasks(Set(tasks.map(\.id))) == 2)
        #expect(tasks.allSatisfy { store.completion(store.occ(for: $0).key)?.minutes == nil })
        let change = try #require(store.data.changes.first?.id)
        store.undo(change)
        #expect(tasks.allSatisfy { !store.isDone(store.occ(for: $0).key) })
        #expect(store.data.tasks.filter { task in tasks.contains { $0.id == task.id } }.allSatisfy { $0.doneAt == nil })
    }

    @Test func 跳过与完成分开并可撤销() throws {
        let store = sample()
        let occurrence = try #require(store.day(now).items.first { $0.kind == .grow })
        #expect(store.resolve(occurrence, as: .skipped))
        #expect(store.disposition(occurrence.key, day: occurrence.day)?.status == .skipped)
        #expect(!store.isDone(occurrence.key))
        #expect(store.data.entries.isEmpty)
        let change = try #require(store.data.changes.first?.id)
        store.undo(change)
        #expect(store.disposition(occurrence.key, day: occurrence.day) == nil)
    }

    @Test func 目标展示排序不改每周分配和计划() throws {
        let store = sample()
        let order = store.activeGoals.map(\.id)
        let first = try #require(order.first)
        let second = try #require(order.dropFirst().first)
        let before = store.week(offset: 0).flatMap(\.items)
        store.placeGoal(first, relativeTo: second, after: true)
        #expect(store.displayedGoals.first?.id == second)
        #expect(store.activeGoals.map(\.id) == order)
        #expect(store.week(offset: 0).flatMap(\.items) == before)
    }

    @Test func 批量排期碰到已占用时间整批保留() throws {
        let store = sample()
        let tasks = Array(store.data.tasks.filter { $0.day == nil }.prefix(2))
        let ids = Set(tasks.map(\.id))
        let lastChange = store.data.changes.first?.id
        #expect(!store.scheduleTasks(ids, day: Cal.key(now), start: 9 * 60))
        #expect(store.data.changes.first?.id == lastChange)
        #expect(store.data.tasks.filter { ids.contains($0.id) }.allSatisfy { $0.day == nil })
    }

    @Test func 自建清单图标与目标展示顺序重开保留() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("pgos-data.json")
        let first = AppStore(sample: true, fixedNow: now, storageURL: url, backupsEnabled: false)
        let list = try #require(first.addPersonalList(name: "摄影", emoji: "📖"))
        first.editPersonalList(list, name: "摄影", emoji: "📷")
        let order = first.activeGoals.map(\.id)
        let firstID = try #require(order.first)
        let secondID = try #require(order.dropFirst().first)
        first.placeGoal(firstID, relativeTo: secondID, after: true)

        let reopened = AppStore(fixedNow: now, storageURL: url, backupsEnabled: false)
        #expect(reopened.personalLists.first(where: { $0.id == list })?.emoji == "📷")
        #expect(reopened.displayedGoals.first?.id == secondID)
        #expect(reopened.activeGoals.map(\.id) == order)
    }

    @Test func 示例数据当天有目标时间和约定() {
        let s = sample()
        let items = s.day(now).items
        #expect(items.contains { $0.title == "晨间表达练习" && $0.kind == .grow })
        #expect(items.contains { $0.title == "牙医复查" && $0.kind == .appt })
        #expect(items.contains { $0.title == "确认分享会场地" && $0.kind == .task })
    }

    @Test func 约定只裁掉目标时间里重叠的一段() {
        let s = sample()
        let speak = s.activeGoals[0]
        let b = TemplateBlock(kind: .grow, title: "练习", days: [2], start: 19 * 60, end: 21 * 60, goalID: speak.id)
        s.saveBlock(b)
        let segs = s.day(now).items.filter { $0.sourceID == b.id }
        // 19:00–20:30 被牙医和俱乐部占了，只剩 20:30–21:00
        #expect(segs.count == 1)
        #expect(segs.first?.start == 20 * 60 + 30)
        #expect(segs.first?.lostMinutes == 90)
    }

    @Test func 约定和固定行程重叠时并排并报出来() {
        let s = sample()
        let a = Appointment(title: "开会", day: Cal.key(now), start: 10 * 60, end: 11 * 60)
        s.saveAppointment(a)
        let r = s.day(now)
        #expect(r.items.contains { $0.title == "上班" })
        #expect(r.items.first { $0.title == "开会" }?.half == true)
        #expect(r.issues.contains { $0.title.contains("开会") })
    }

    @Test func 完成目标时间可以计入本周成果且撤销准确还原() throws {
        let s = sample()
        let g = s.activeGoals[0]
        let o = try #require(s.day(now).items.first { $0.title == "晨间表达练习" })
        #expect(s.outcomeCount(goal: g) == 0)
        s.complete(o, minutes: 35, countsForOutcome: true)
        #expect(s.isDone(o.key))
        #expect(s.outcomeCount(goal: g) == 1)
        let id = try #require(s.data.changes.first?.id)
        s.undo(id)
        #expect(!s.isDone(o.key))
        #expect(s.outcomeCount(goal: g) == 0)
    }

    @Test func 只记完成不算成果() throws {
        let s = sample()
        let g = s.activeGoals[0]
        let o = try #require(s.day(now).items.first { $0.title == "晨间表达练习" })
        s.complete(o, minutes: nil, countsForOutcome: false)
        #expect(s.isDone(o.key))
        #expect(s.outcomeCount(goal: g) == 0)
    }

    @Test func 完成记录关联事项并支持稍后补充和撤销() throws {
        let s = sample()
        let task = try #require(s.data.tasks.first { $0.title == "取快递" })
        let occurrence = s.occ(for: task)
        s.complete(occurrence, minutes: nil, countsForOutcome: false)
        var completion = try #require(s.completion(occurrence.key))
        #expect(completion.minutes == nil)
        #expect(completion.taskID == task.id)
        #expect(completion.occurrenceID == occurrence.key)
        completion.minutes = 25
        completion.note = "已取回"
        completion.difficulty = "排队较久"
        completion.nextStep = "拆包装"
        s.saveCompletion(completion)
        let updated = try #require(s.completion(occurrence.key))
        #expect(updated.minutes == 25 && updated.note == "已取回")
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.completion(occurrence.key)?.minutes == nil)
    }

    @Test func 完成事项会写事项状态() throws {
        let s = sample()
        let t = try #require(s.data.tasks.first { $0.title == "取快递" })
        s.complete(s.occ(for: t), minutes: nil, countsForOutcome: false)
        #expect(s.data.tasks.first { $0.id == t.id }?.doneAt != nil)
        s.uncomplete("t:" + t.id.uuidString)
        #expect(s.data.tasks.first { $0.id == t.id }?.doneAt == nil)
    }

    @Test func 阶段验收只推进阶段_最后一段才算目标完成() {
        let s = sample()
        let g = s.activeGoals[0]
        let before = g.activeStage?.title
        s.acceptStage(g)
        let after = s.goal(g.id)
        #expect(after?.activeStage?.title != before)
        #expect(after?.status == .active)
        #expect(after?.stages.first { $0.title == before }?.status == .accepted)
    }

    @Test func 调整优先级可以撤销() throws {
        let s = sample()
        let first = s.activeGoals[0].id, second = s.activeGoals[1].id
        s.move(s.activeGoals[1], by: -1)
        #expect(s.activeGoals[0].id == second)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.activeGoals[0].id == first)
    }

    @Test func 暂停目标后它的时间不再排() {
        let s = sample()
        let g = s.activeGoals[0]
        s.setPaused(g, true)
        #expect(!s.day(now).items.contains { $0.goalID == g.id })
    }

    @Test func 找空档不会压到已有安排() throws {
        let s = sample()
        let slot = try #require(s.firstFreeSlot(minutes: 30, before: nil))
        let items = s.day(Cal.date(slot.day)).items
        #expect(!items.contains { $0.start < slot.end && slot.start < $0.end })
    }

    @Test func 专注结束写入真实计时() {
        let s = sample()
        let o = s.day(now).items.first { $0.title == "晨间表达练习" }!
        s.startFocus(o)
        s.finishFocus(countsForOutcome: true)
        #expect(s.data.focus == nil)
        #expect(s.data.entries.count == 1)
        #expect(s.isDone(o.key))
    }

    @Test func 从备份恢复会整体替换并留下记录() throws {
        let backup = sample().data
        let s = sample()
        s.eraseAll()
        #expect(s.data.isEmpty)
        s.restore(backup)
        #expect(s.data.goals.count == backup.goals.count)
        #expect(s.data.changes.first?.title == "从备份恢复")
    }

    // MARK: 回归：原有功能不能丢（12-07 验收）

    @Test func 有截止的事项存盘读回后还在_并按截止先后排() throws {
        let s = sample()
        let late = TaskItem(title: "回归-晚截止", list: .next, deadline: Cal.cal.date(byAdding: .day, value: 9, to: now))
        let soon = TaskItem(title: "回归-早截止", list: .inbox, deadline: Cal.cal.date(byAdding: .day, value: 1, to: now))
        s.saveTask(late); s.saveTask(soon)
        let back = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(s.data))
        #expect(back.tasks.first { $0.id == soon.id }?.deadline != nil)
        let order = s.deadlineTasks.map(\.id)
        let i = try #require(order.firstIndex(of: soon.id)), j = try #require(order.firstIndex(of: late.id))
        #expect(i < j)
        #expect(s.deadlineText(soon.deadline!).text == "明天截止")
    }

    @Test func 做完的截止事项不再挂着_撤销后回来() throws {
        let s = sample()
        let t = TaskItem(title: "回归-交表", list: .next, deadline: Cal.cal.date(byAdding: .day, value: 2, to: now))
        s.saveTask(t)
        s.complete(s.occ(for: t), minutes: nil, countsForOutcome: false)
        #expect(!s.deadlineTasks.contains { $0.id == t.id })
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.deadlineTasks.contains { $0.id == t.id })
    }

    @Test func 收集箱和等别人回复的事项分开保存() throws {
        let s = sample()
        let a = TaskItem(title: "回归-随手记", list: .inbox)
        let b = TaskItem(title: "回归-等小王回复", list: .waiting)
        s.saveTask(a); s.saveTask(b)
        let back = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(s.data))
        #expect(back.tasks.first { $0.id == a.id }?.list == .inbox)
        #expect(back.tasks.first { $0.id == b.id }?.list == .waiting)
        var moved = b; moved.list = .next
        s.saveTask(moved)
        #expect(s.data.tasks.first { $0.id == b.id }?.list == .next)
    }

    @Test func 周模板改了会反映到目标分配时长() {
        let s = sample()
        let g = s.activeGoals[0]
        let before = s.weeklyMinutes(g.id)
        let b = TemplateBlock(kind: .grow, title: "回归-周末练", days: [0, 6], start: 9 * 60, end: 10 * 60, goalID: g.id)
        s.saveBlock(b)
        #expect(s.weeklyMinutes(g.id) == before + 120)
        #expect(s.data.blocks.contains { $0.id == b.id })
    }

    @Test func 帮我排时间不会排过截止日() throws {
        let s = sample()
        let dl = try #require(Cal.cal.date(byAdding: .day, value: 3, to: now))
        if let slot = s.firstFreeSlot(minutes: 30, before: dl) {
            #expect(slot.day <= Cal.key(dl))
        }
    }

    @Test func 当天截止和已过截止限制排期钟点() throws {
        let s = AppStore(ephemeral: true, fixedNow: now)
        let deadline = try #require(Cal.cal.date(bySettingHour: 8, minute: 0, second: 0, of: now))
        let day = Cal.key(now)
        s.saveAppointment(Appointment(title: "回归-截止后的安排", day: day, start: 10 * 60, end: 11 * 60))

        #expect(s.firstFreeSlot(minutes: 60, before: deadline) == nil)
        let short = try #require(s.firstFreeSlot(minutes: 30, before: deadline))
        #expect(short.day == day && short.end <= 8 * 60)
        #expect(s.planSteps(minutes: 120, before: deadline).short == 120)
        #expect(s.planSteps(minutes: 120, before: now).slots.isEmpty)
        #expect(!s.canSchedule((day, 8 * 60, 8 * 60 + 15), before: deadline))
    }

    @Test func 部分排期保留截止与剩余工时并可撤销() throws {
        let s = AppStore(ephemeral: true, fixedNow: now)
        let day = Cal.key(now)
        let deadline = try #require(Cal.cal.date(bySettingHour: 8, minute: 0, second: 0, of: now))
        let slot = (day: day, start: 7 * 60 + 30, end: 8 * 60)
        #expect(s.savePlan(title: "回归-部分排期", slots: [slot], deadline: deadline, estimate: 120))
        #expect(s.data.tasks.count == 2)
        let remaining = try #require(s.data.tasks.first { $0.list == .inbox })
        #expect(remaining.estimate == 90)
        #expect(remaining.deadline == deadline)
        #expect(s.deadlineTasks.count == 2)
        #expect(s.day(now).items.filter { $0.kind == .task }.count == 1)
        #expect(!s.savePlan(title: "回归-已占用", slots: [slot], deadline: deadline, estimate: 30))
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.data.tasks.isEmpty)
    }

    @Test func 大事拆段排期_每段在空闲里_不过截止_留缓冲() throws {
        let s = sample()
        let dl = try #require(Cal.cal.date(byAdding: .day, value: 6, to: now))
        let p = s.planSteps(minutes: 240, before: dl)
        #expect(p.slots.count >= 3)
        #expect(p.slots.reduce(0) { $0 + $1.end - $1.start } + p.short == 240)
        for slot in p.slots {
            #expect(slot.end - slot.start <= 90)
            #expect(slot.day < Cal.key(dl))
            let items = s.day(Cal.date(slot.day)).items
            #expect(!items.contains { $0.start < slot.end && slot.start < $0.end })
        }
        #expect(Set(p.slots.map(\.day)).count == p.slots.count)
    }

    @Test func 确认拆段排期一次写入_整体可撤销() throws {
        let s = sample()
        let dl = try #require(Cal.cal.date(byAdding: .day, value: 6, to: now))
        let p = s.planSteps(minutes: 180, before: dl)
        let before = s.data.tasks.count
        s.savePlan(title: "回归-写报告", slots: p.slots, deadline: dl, estimate: 180)
        #expect(s.data.tasks.count == before + p.slots.count)
        #expect(s.data.tasks.filter { $0.partOf == "回归-写报告" }.allSatisfy { $0.deadline != nil && $0.day != nil })
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.data.tasks.count == before)
    }

    @Test func 交给别人和待自动化能存能读_老数据不受影响() throws {
        let s = sample()
        var a = TaskItem(title: "回归-交给小王", list: .waiting)
        a.owner = "小王"
        let b = TaskItem(title: "回归-以后自动化", list: .automate)
        s.saveTask(a); s.saveTask(b)
        let back = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(s.data))
        #expect(back.tasks.first { $0.id == a.id }?.owner == "小王")
        #expect(back.tasks.first { $0.id == b.id }?.list == .automate)
        #expect(back.goals.count == s.data.goals.count)
    }

    @Test func 数据能存成文件再读回来() throws {
        let s = sample()
        let d = try JSONEncoder().encode(s.data)
        let back = try JSONDecoder().decode(AppData.self, from: d)
        #expect(back.goals.count == s.data.goals.count)
        #expect(back.blocks.count == s.data.blocks.count)
    }

    @Test func 旧Schema迁移保留稳定ID并补完成关联() throws {
        var old = AppData()
        old.version = 1
        old.timeZoneID = nil
        old.updatedAt = nil
        old.revision = nil
        old.deletions = nil
        let task = TaskItem(title: "旧以后想做", list: .someday)
        old.tasks = [task]
        old.completions = [Completion(key: "t:" + task.id.uuidString, day: Cal.key(now), title: task.title,
                                      minutes: nil, plannedMinutes: 30, goalID: nil, stageID: nil)]
        let migrated = DataMigrator.migrate(old, now: now, timeZone: TimeZone(identifier: "Asia/Shanghai")!).data
        #expect(migrated.version == DataMigrator.currentVersion)
        #expect(migrated.tasks.first?.id == task.id)
        #expect(migrated.tasks.first?.list == .inbox)
        #expect(migrated.completions.first?.taskID == task.id)
        #expect(migrated.completions.first?.occurrenceID == "t:" + task.id.uuidString)
        #expect(migrated.timeZoneID == "Asia/Shanghai")
    }

    /// CI 的 restart.sh 会把这份真实 v1 JSON 放进已安装 App 的 Application Support，
    /// 再杀进程重开验证迁移和逐字节保留。不能用 sample 数据代替这个入口。
    @Test func 写出旧版v1夹具供模拟器重启实测() throws {
        var old = AppData()
        old.version = 1
        old.personalLists = nil
        old.timeZoneID = nil
        old.updatedAt = nil
        old.revision = nil
        old.deletions = nil
        let someday = TaskItem(title: "旧以后想做-学摄影", list: .someday)
        let inbox = TaskItem(title: "旧收集箱-订机票", list: .inbox)
        old.tasks = [someday, inbox]
        old.completions = [Completion(
            key: "t:" + someday.id.uuidString,
            day: Cal.key(now),
            title: someday.title,
            minutes: nil,
            plannedMinutes: 30,
            goalID: nil,
            stageID: nil
        )]
        let data = try JSONEncoder().encode(old)
        try data.write(to: URL(fileURLWithPath: "/tmp/pgos-v1-fixture.json"), options: .atomic)
        #expect(data.count > 10)
    }

    @Test func 重启从同一文件读回并保留版本和UUID() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pgos-store-test-" + UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("data.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = AppStore(ephemeral: false, fixedNow: now, storageURL: url, backupsEnabled: false)
        let task = TaskItem(title: "重启后还在", list: .inbox)
        first.saveTask(task)
        let revision = first.data.revision

        let second = AppStore(ephemeral: false, fixedNow: now, storageURL: url, backupsEnabled: false)
        #expect(second.data.tasks.first { $0.id == task.id }?.title == task.title)
        #expect(second.data.version == DataMigrator.currentVersion)
        #expect(second.data.revision == revision)
        #expect(second.data.updatedAt != nil && second.data.timeZoneID != nil)
    }

    @Test func 删除写软删除标记且撤销会清除() throws {
        let s = sample()
        let task = try #require(s.data.tasks.first)
        s.deleteTask(task)
        #expect(s.data.deletions?.contains { $0.entityID == "t:" + task.id.uuidString } == true)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.data.tasks.contains { $0.id == task.id })
        #expect(s.data.deletions?.contains { $0.entityID == "t:" + task.id.uuidString } == false)
    }

    // MARK: 周视图点空白新增

    @Test func 点击位置换算成15分钟吸附的时间() {
        #expect(SlotMath.minute(forY: 0, hourHeight: 33, firstHour: 6) == 6 * 60)
        #expect(SlotMath.minute(forY: 33, hourHeight: 33, firstHour: 6) == 7 * 60)
        #expect(SlotMath.minute(forY: 33 + 17, hourHeight: 33, firstHour: 6) == 7 * 60 + 30)
        #expect(SlotMath.minute(forY: 33 + 9, hourHeight: 33, firstHour: 6) == 7 * 60 + 15)
        #expect(SlotMath.minute(forY: 9999, hourHeight: 33, firstHour: 6) == 23 * 60 + 45)
        #expect(SlotMath.minute(forY: -20, hourHeight: 33, firstHour: 6) == 6 * 60)
    }

    @Test func 长按拖动吸附15分钟且不出界() {
        // 64pt/小时：拖 32pt = 30 分钟
        #expect(SlotMath.moved(start: 600, end: 660, deltaY: 32, hourHeight: 64, firstHour: 6) == (630, 690))
        #expect(SlotMath.moved(start: 600, end: 660, deltaY: 5, hourHeight: 64, firstHour: 6) == (600, 660))
        #expect(SlotMath.moved(start: 600, end: 660, deltaY: -9999, hourHeight: 64, firstHour: 6) == (360, 420))
        #expect(SlotMath.moved(start: 600, end: 660, deltaY: 9999, hourHeight: 64, firstHour: 6) == (23 * 60, 24 * 60))
    }

    @Test func 拖下沿改时长最短15分钟() {
        #expect(SlotMath.resized(start: 600, end: 660, deltaY: 32, hourHeight: 64) == (600, 690))
        #expect(SlotMath.resized(start: 600, end: 660, deltaY: -9999, hourHeight: 64) == (600, 615))
        #expect(SlotMath.resized(start: 600, end: 660, deltaY: 9999, hourHeight: 64) == (600, 24 * 60))
    }

    @Test func 周网格可跨日拖移并整体撤销() throws {
        let s = sample()
        let original = try #require(s.data.appointments.first { $0.title == "牙医复查" })
        let occurrence = try #require(s.day(now).items.first { $0.sourceID == original.id })
        let nextDay = Cal.key(Cal.add(now, days: 1))
        let conflicts = try #require(s.reschedule(occurrence, day: nextDay, start: 9 * 60, end: 10 * 60))
        let moved = try #require(s.data.appointments.first { $0.id == original.id })
        #expect(moved.day == nextDay && moved.start == 9 * 60 && moved.end == 10 * 60)
        #expect(conflicts.contains { $0.kind == .fixed })
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.data.appointments.first { $0.id == original.id } == original)
    }

    /// Build 34：每周固定、吃饭这类能在当天改时间，只改这一天；换到别的天不行；可撤销
    @Test func 固定行程只改这一天的时间() throws {
        let s = sample()
        let fixed = try #require(s.day(now).items.first { $0.kind == .fixed })
        let blockID = fixed.sourceID
        let before = try #require(s.data.blocks.first { $0.id == blockID })
        let otherDay = Cal.key(Cal.add(now, days: 7))
        #expect(s.reschedule(fixed, day: otherDay, start: fixed.start, end: fixed.end) == nil)
        #expect(s.reschedule(fixed, day: fixed.day, start: fixed.start + 30, end: fixed.end + 30) != nil)
        let moved = try #require(s.day(now).items.first { $0.key == fixed.key })
        #expect(moved.start == fixed.start + 30 && moved.end == fixed.end + 30)
        let block = try #require(s.data.blocks.first { $0.id == blockID })
        #expect(block.start == before.start && block.end == before.end)
        let nextWeek = s.day(Cal.add(now, days: 7)).items.first { $0.sourceID == blockID }
        #expect(nextWeek?.start == before.start)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.day(now).items.first { $0.key == fixed.key }?.start == fixed.start)
    }

    @Test func 吃饭能改这次时间也能跳过() throws {
        let s = sample()
        let life = try #require(s.day(now).items.first { $0.kind == .life })
        #expect(s.reschedule(life, day: life.day, start: life.start + 60, end: life.end + 60) != nil)
        #expect(s.day(now).items.first { $0.key == life.key }?.start == life.start + 60)
        let fixed = try #require(s.day(now).items.first { $0.kind == .fixed })
        #expect(s.resolve(fixed, as: .cancelled))
        #expect(s.disposition(fixed.key, day: fixed.day, start: fixed.start)?.status == .cancelled)
    }

    /// Build 35：新建的每周安排从今天开始，不补到已经过去的日子
    @Test func 新建固定行程不补到过去() throws {
        let s = sample()
        let b = TemplateBlock(kind: .fixed, title: "回归-新课", days: Array(0...6), start: 5 * 60, end: 5 * 60 + 30)
        s.saveBlock(b)
        #expect(s.day(now).items.contains { $0.sourceID == b.id })
        #expect(s.day(Cal.add(now, days: 1)).items.contains { $0.sourceID == b.id })
        #expect(!s.day(Cal.add(now, days: -1)).items.contains { $0.sourceID == b.id })
        // 以前就有的安排，改一下也不会从过去消失
        let old = try #require(s.data.blocks.first { $0.since == nil && $0.days.count > 0 })
        var edited = old; edited.title += "改"
        s.saveBlock(edited)
        #expect(s.data.blocks.first { $0.id == old.id }?.since == nil)
    }

    /// Build 35：起床、睡前流程的步骤按天打勾，明天重新开始
    @Test func 流程步骤按天打勾() throws {
        let s = sample()
        var b = TemplateBlock(kind: .life, title: "回归-起床流程", days: Array(0...6), start: 5 * 60 + 30, end: 6 * 60)
        b.steps = [Step(title: "整理床铺"), Step(title: "做咖啡")]
        s.saveBlock(b)
        let today = try #require(s.day(now).items.first { $0.sourceID == b.id })
        let steps = s.steps(of: today)
        #expect(steps.count == 2 && steps.allSatisfy { !$0.done })
        #expect(s.toggleStep(steps[0].id, of: today) == false)
        #expect(s.toggleStep(steps[1].id, of: today) == true)
        #expect(s.steps(of: today).allSatisfy { $0.done })
        let tomorrow = try #require(s.day(Cal.add(now, days: 1)).items.first { $0.sourceID == b.id })
        #expect(s.steps(of: tomorrow).allSatisfy { !$0.done })
    }

    /// Build 35：导入 .ics：每周重复的变成每周固定，单次的变成约定，过去的跳过
    @Test func 导入日历文件() {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        SUMMARY:高等数学
        DTSTART:20260907T080000
        DTEND:20260907T093000
        RRULE:FREQ=WEEKLY;BYDAY=MO,WE
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:面试
        DTSTART:20261215T140000
        DURATION:PT1H
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:去年的会
        DTSTART:20251201T100000
        DTEND:20251201T110000
        END:VEVENT
        END:VCALENDAR
        """
        let r = ICSImport.parse(ics, now: now)
        #expect(r.weekly.count == 1)
        #expect(r.weekly.first?.days == [0, 2])
        #expect(r.weekly.first?.start == 8 * 60 && r.weekly.first?.end == 9 * 60 + 30)
        #expect(r.once.count == 1)
        #expect(r.once.first?.title == "面试" && r.once.first?.end == 15 * 60)
        #expect(r.skipped == 1)
    }

    /// Build 34：续费、缴费这类每月重复，做完自动出下一期，截止日往后推一个月
    @Test func 每月重复的事做完出下一期() throws {
        let s = sample()
        let due = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 23, minute: 59))!
        var t = TaskItem(title: "续费 iCloud", list: .someday)
        t.deadline = due; t.repeats = "month"
        s.saveTask(t)
        s.quickComplete(s.occ(for: t))
        let next = try #require(s.data.tasks.first { $0.title == "续费 iCloud" && $0.doneAt == nil })
        #expect(next.id != t.id && next.repeats == "month")
        #expect(Cal.key(try #require(next.deadline)) == "2027-01-20")
        s.undo(try #require(s.data.changes.first?.id))
        #expect(!s.data.tasks.contains { $0.title == "续费 iCloud" && $0.id != t.id })
    }

    @Test func 点击横向位置换算成星期列并排除空隙() {
        #expect(SlotMath.column(forX: 5, columnWidth: 40, spacing: 4) == 0)
        #expect(SlotMath.column(forX: 44 + 10, columnWidth: 40, spacing: 4) == 1)
        #expect(SlotMath.column(forX: 42, columnWidth: 40, spacing: 4) == nil)
        #expect(SlotMath.column(forX: 6 * 44 + 39, columnWidth: 40, spacing: 4) == 6)
        #expect(SlotMath.column(forX: 7 * 44 + 1, columnWidth: 40, spacing: 4) == nil)
        #expect(SlotMath.column(forX: -3, columnWidth: 40, spacing: 4) == nil)
        // SpatialTapGesture 的 local x 已经以空白列层左边为 0，不再包含时间刻度 gutter。
        let saturdayCenter: CGFloat = 5 * (43.0 + 3.0) + 43.0 / 2
        #expect(SlotMath.column(forX: saturdayCenter, columnWidth: 43, spacing: 3) == 5)
    }

    @Test func 新增的约定立刻出现在当天且不覆盖固定行程() {
        let s = sample()
        let slot = QuickSlot(day: Cal.key(now), start: 10 * 60 + 15)
        let hits = SlotMath.overlaps(s.day(now).items, start: slot.start, end: slot.start + 30)
        #expect(hits.contains { $0.kind == .fixed })
        s.saveAppointment(Appointment(title: "快速新增", day: slot.day, start: slot.start, end: slot.start + 30))
        let r = s.day(now)
        #expect(r.items.contains { $0.title == "快速新增" && $0.start == slot.start && $0.minutes == 30 })
        #expect(r.items.contains { $0.title == "上班" })
        #expect(r.issues.contains { $0.title.contains("快速新增") })
    }

    @Test func 新增的事项排进指定时段() {
        let s = sample()
        var t = TaskItem(title: "回电话")
        t.list = .next
        t.day = Cal.key(now); t.start = 21 * 60; t.end = 21 * 60 + 30
        s.saveTask(t)
        #expect(s.day(now).items.contains { $0.title == "回电话" && $0.start == 21 * 60 && $0.kind == .task })
    }

    @Test func 以后想做的旧事项迁到收集箱() {
        let s = sample()
        #expect(!s.data.tasks.contains { $0.list == .someday && $0.personalListID == nil })
    }

    @Test func 自建清单增删改和删除后条目回收集箱() {
        let s = sample()
        s.addPersonalList(name: "读书")
        #expect(s.personalLists.count == 1)
        let id = s.personalLists[0].id
        var t = TaskItem(title: "读《原则》")
        t.list = .someday; t.personalListID = id
        s.saveTask(t)
        s.renamePersonalList(id, name: "书单")
        #expect(s.personalLists[0].name == "书单")
        s.deletePersonalList(id)
        #expect(s.personalLists.isEmpty)
        let back = s.data.tasks.first { $0.title == "读《原则》" }
        #expect(back?.list == .inbox && back?.personalListID == nil)
    }

    @Test func 删除自建清单和条目迁回可整体撤销() throws {
        let s = sample()
        let listID = try #require(s.addPersonalList(name: "兴趣"))
        var task = TaskItem(title: "学陶艺", list: .someday)
        task.personalListID = listID
        s.saveTask(task)
        s.deletePersonalList(listID)
        #expect(!s.personalLists.contains { $0.id == listID })
        #expect(s.data.tasks.first { $0.id == task.id }?.list == .inbox)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.personalLists.contains { $0.id == listID })
        #expect(s.data.tasks.first { $0.id == task.id }?.personalListID == listID)
    }

    @Test func 自由目标不依赖旧人生领域且完成可撤销() throws {
        let s = sample()
        let goal = Goal(title: "完成个人应用", due: "年底")
        s.saveGoal(goal)
        let saved = try #require(s.goal(goal.id))
        #expect(saved.area.isEmpty)
        s.completeGoal(saved)
        #expect(s.goal(goal.id)?.status == .done)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.goal(goal.id)?.status == .active)
    }

    @Test func 清单里的事项排进空档不产生重复() {
        let s = sample()
        var t = TaskItem(title: "看书")
        t.list = .inbox
        s.saveTask(t)
        let before = s.data.tasks.count
        t.day = Cal.key(now); t.start = 21 * 60; t.end = 21 * 60 + 30
        s.saveTask(t)
        #expect(s.data.tasks.count == before)
        #expect(s.day(now).items.contains { $0.title == "看书" && $0.start == 21 * 60 })
    }

    @Test func 从自建清单插入空档保留来源且可撤销() throws {
        let s = sample()
        s.addPersonalList(name: "书单")
        let listID = try #require(s.personalLists.first?.id)
        var task = TaskItem(title: "读《原则》", list: .someday, estimate: 30, personalListID: listID)
        s.saveTask(task)
        #expect(s.scheduleTask(task, day: Cal.key(now), start: 20 * 60 + 30, minutes: 30))
        let scheduled = try #require(s.data.tasks.first { $0.id == task.id })
        #expect(scheduled.personalListID == listID)
        #expect(scheduled.day == Cal.key(now) && scheduled.start == 20 * 60 + 30)
        #expect(s.data.tasks.filter { $0.id == task.id }.count == 1)
        s.undo(try #require(s.data.changes.first?.id))
        let restored = try #require(s.data.tasks.first { $0.id == task.id })
        #expect(restored.personalListID == listID && restored.day == nil)
    }

    @Test func 空档插入不会挤占已有安排或超过可用时长() throws {
        let s = sample()
        let task = TaskItem(title: "看书", list: .next)
        // 当天 19:00 起已有牙医复查；20:30 到 21:00 的待办前只剩 30 分钟。
        #expect(!s.scheduleTask(task, day: Cal.key(now), start: 20 * 60 + 30, minutes: 45))
        #expect(!s.scheduleTask(task, day: Cal.key(now), start: 19 * 60, minutes: 15))
        #expect(s.scheduleTask(task, day: Cal.key(now), start: 20 * 60 + 30, minutes: 30))
    }

    @Test func 事项拖动顺序会持久化到重启后() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pgos-order-test-" + UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("data.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = AppStore(ephemeral: false, fixedNow: now, storageURL: url, backupsEnabled: false)
        let a = TaskItem(title: "甲", list: .inbox)
        let b = TaskItem(title: "乙", list: .inbox)
        let c = TaskItem(title: "丙", list: .inbox)
        first.saveTask(a); first.saveTask(b); first.saveTask(c)
        first.reorderTask(c.id, before: a.id)
        #expect(Array(first.data.tasks.map(\.id).prefix(3)) == [c.id, a.id, b.id])
        let second = AppStore(ephemeral: false, fixedNow: now, storageURL: url, backupsEnabled: false)
        #expect(Array(second.data.tasks.map(\.id).prefix(3)) == [c.id, a.id, b.id])
    }

    @Test func 批量移动到自建清单作为一个变更集并可撤销() throws {
        let s = sample()
        let listID = try #require(s.addPersonalList(name: "项目"))
        let tasks = Array(s.data.tasks.prefix(2))
        let beforeChanges = s.data.changes.count
        #expect(s.moveTasks(Set(tasks.map(\.id)), to: .someday, personalListID: listID) == 2)
        #expect(tasks.allSatisfy { task in s.data.tasks.first { $0.id == task.id }?.personalListID == listID })
        #expect(s.data.changes.count == beforeChanges + 1)
        s.undo(try #require(s.data.changes.first?.id))
        #expect(tasks.allSatisfy { original in s.data.tasks.first { $0.id == original.id } == original })
    }

    @Test func 批量删除保护完成记录和拆分项目() throws {
        let s = sample()
        let plain = TaskItem(title: "可删除", list: .inbox)
        var project = TaskItem(title: "项目步骤", list: .next)
        project.partOf = "发布应用"
        let completed = TaskItem(title: "已完成", list: .next)
        s.saveTask(plain); s.saveTask(project); s.saveTask(completed)
        s.complete(s.occ(for: completed), minutes: nil, countsForOutcome: false)
        let protected = s.deleteTasks([plain.id, project.id, completed.id])
        #expect(Set(protected.map(\.id)) == Set([project.id, completed.id]))
        #expect(!s.data.tasks.contains { $0.id == plain.id })
        #expect(s.data.tasks.contains { $0.id == project.id })
        #expect(s.data.tasks.contains { $0.id == completed.id })
    }

    @Test func 自建清单和目标拖动顺序可保存并撤销() throws {
        let s = sample()
        let first = try #require(s.addPersonalList(name: "一"))
        let second = try #require(s.addPersonalList(name: "二"))
        s.reorderPersonalList(second, before: first)
        #expect(s.personalLists.map(\.id) == [second, first])
        s.undo(try #require(s.data.changes.first?.id))
        #expect(s.personalLists.map(\.id) == [first, second])

        let goals = s.activeGoals
        guard goals.count > 1 else { return }
        s.reorderGoal(goals[1].id, before: goals[0].id)
        #expect(s.activeGoals.first?.id == goals[1].id)
    }

    // MARK: Build 29 时间记录和类别

    /// 2026-12-09（周三）22:00
    var night: Date { Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 22, minute: 0))! }

    @Test func 默认五个类别且安排按种类归类() throws {
        let store = sample()
        #expect(store.categories.map(\.name) == ["工作", "成长", "生活必需", "休息娱乐", "浪费"])
        let items = store.day(now).items
        let work = try #require(items.first { $0.kind == .fixed })
        #expect(store.categoryID(for: work) == TimeCategory.workID)
        let grow = try #require(items.first { $0.kind == .grow })
        #expect(store.categoryID(for: grow) == TimeCategory.growID)
        let life = try #require(items.first { $0.kind == .life })
        #expect(store.categoryID(for: life) == TimeCategory.lifeID)
        // 没自己挑颜色的，颜色跟类别走
        #expect(store.palette(for: grow).block == TimeCategory.defaults[1].palette.block)
        // 改类别：整条固定行程一起改，可撤销
        store.setCategory(work, TimeCategory.restID)
        #expect(store.categoryID(for: work) == TimeCategory.restID)
        store.undo(try #require(store.data.changes.first?.id))
        #expect(store.categoryID(for: work) == TimeCategory.workID)
    }

    @Test func 晚上补记没记录的时间且可撤销() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night)
        let book = store.book(night)
        #expect(!book.unconfirmed.isEmpty)
        let gap = try #require(book.gaps.first)
        #expect(store.addLog(day: Cal.key(night), start: gap.0, end: gap.1, title: "", categoryID: TimeCategory.wasteID))
        let after = store.book(night)
        #expect(!after.gaps.contains { $0.0 == gap.0 })
        #expect((after.actual[TimeCategory.wasteID] ?? 0) == gap.1 - gap.0)
        #expect(store.data.logs?.last?.title == "浪费")
        store.undo(try #require(store.data.changes.first?.id))
        #expect(store.book(night).gaps.contains { $0.0 == gap.0 })
    }

    @Test func 按计划做了算进类别没做的变成没记录() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night)
        let book = store.book(night)
        let work = try #require(book.unconfirmed.first { $0.kind == .fixed })
        let others = book.unconfirmed.filter { $0.key != work.key }
        #expect(store.confirmAsPlanned([work]) == 1)
        #expect((store.book(night).actual[TimeCategory.workID] ?? 0) >= work.minutes)
        if let o = others.first(where: { $0.kind != .life }) {
            let before = store.book(night).unlogged
            #expect(store.resolve(o, as: .skipped))
            let after = store.book(night)
            #expect(!after.unconfirmed.contains { $0.key == o.key })
            #expect(after.unlogged >= before)
            #expect(after.skipped >= 1)
        }
    }

    @Test func 现在在做停下时记下来() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night.addingTimeInterval(-3 * 3600))
        store.startDoing(title: "买火锅食材", categoryID: TimeCategory.lifeID)
        #expect(store.data.doing?.title == "买火锅食材")
        store.fixedNow = night.addingTimeInterval(-3 * 3600 + 90 * 60)
        #expect(store.stopDoing() == 90)
        #expect(store.data.doing == nil)
        let log = try #require(store.data.logs?.last)
        #expect(log.title == "买火锅食材" && log.minutes == 90 && log.categoryID == TimeCategory.lifeID)
        // 同名的下一次不用再选
        #expect(store.sameNameCategory("买火锅食材") == TimeCategory.lifeID)
        // 开始计时会先把「现在在做」记下来
        store.startDoing(title: "", categoryID: TimeCategory.restID)
        #expect(store.data.doing?.title == "休息娱乐")
        let o = try #require(store.day(store.now).items.first { $0.kind == .grow })
        store.startFocus(o)
        #expect(store.data.doing == nil)
    }

    @Test func 旧数据迁移补上默认类别() throws {
        var old = AppData()
        old.categories = nil
        old.logs = nil
        let migrated = DataMigrator.migrate(old, now: now)
        #expect(migrated.changed)
        #expect(migrated.data.categories?.count == 5)
        #expect(migrated.data.logs == [])
        // 删掉一个类别：用它的事变成未分类，不会崩
        let store = sample()
        store.saveCategories(store.categories.filter { $0.id != TimeCategory.workID })
        let work = try #require(store.day(now).items.first { $0.kind == .fixed })
        #expect(store.categoryID(for: work) == nil)
        #expect(store.categoryName(nil) == "未分类")
    }

    // MARK: Build 30 补记更准

    @Test func 改实际时间后面打了勾的跟着顺延且可撤销() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night)
        let items = store.day(night).items
        let dentist = try #require(items.first { $0.title == "牙医复查" })
        let club = try #require(items.first { $0.title == "演讲俱乐部" })
        _ = store.quickComplete(dentist)
        _ = store.quickComplete(club)
        #expect(store.actualRange(dentist.key) == nil)
        #expect(store.book(night).noActual.contains { $0.key == dentist.key })
        // 牙医实际拖到 20:00 结束，演讲俱乐部跟着顺延成 20:00–21:00
        let shift = store.actualShift(after: dentist, end: 20 * 60)
        let first = try #require(shift.first)
        #expect(first.occ.key == club.key && first.start == 20 * 60 && first.end == 21 * 60)
        store.setActual(dentist, start: 19 * 60, end: 20 * 60, shift: shift)
        let d = try #require(store.actualRange(dentist.key))
        let c = try #require(store.actualRange(club.key))
        #expect(d.0 == 19 * 60 && d.1 == 20 * 60)
        #expect(c.0 == 20 * 60 && c.1 == 21 * 60)
        let book = store.book(night)
        #expect(!book.noActual.contains { $0.key == dentist.key || $0.key == club.key })
        #expect(!book.gaps.contains { $0.0 < 21 * 60 && $0.1 > 20 * 60 })
        store.undo(try #require(store.data.changes.first?.id))
        #expect(store.actualRange(dentist.key) == nil && store.actualRange(club.key) == nil)
        // 按计划：一下记成计划时间
        #expect(store.actualAsPlanned([dentist, club]) == 2)
        let p = try #require(store.actualRange(club.key))
        #expect(p.0 == club.start && p.1 == club.end)
    }

    @Test func 几点起床之前算睡觉只问一次() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night)
        let day = Cal.key(night)
        let wakeAt = store.data.awakeStart
        #expect(store.asksWake(day: day, start: wakeAt))
        let lifeBefore = store.book(night).actual[TimeCategory.lifeID] ?? 0
        store.setWake(day: day, at: wakeAt + 90)
        #expect(!store.asksWake(day: day, start: wakeAt))
        #expect(store.logs(on: day).contains { $0.title == "睡觉" && $0.end == wakeAt + 90 })
        #expect((store.book(night).actual[TimeCategory.lifeID] ?? 0) >= lifeBefore)
        store.undo(try #require(store.data.changes.first?.id))
        #expect(store.asksWake(day: day, start: wakeAt))
        // 就是起床时间起的：不记睡觉，但也不再问
        store.setWake(day: day, at: wakeAt)
        #expect(!store.asksWake(day: day, start: wakeAt))
        #expect(!store.logs(on: day).contains { $0.title == "睡觉" })
    }

    @Test func 补一部分剩下的还是没记录() throws {
        let store = AppStore(ephemeral: true, sample: true, fixedNow: night)
        let gap = try #require(store.book(night).gaps.first { $0.1 - $0.0 >= 30 })
        let mid = gap.0 + 15
        #expect(store.addLog(day: Cal.key(night), start: gap.0, end: mid, title: "", categoryID: TimeCategory.lifeID))
        #expect(store.book(night).gaps.contains { $0.0 == mid && $0.1 == gap.1 })
    }

    // MARK: Build 31

    @Test func 图标按标题自动配() {
        #expect(Icons.guess("打车去机场") == "🚕")
        #expect(Icons.guess("飞普吉") == "✈️")
        #expect(Icons.guess("清行李") == "🧳")
        #expect(Icons.guess("填入境卡") == "🛂")
        #expect(Icons.shown("📝", "订酒店") == "🏨")
        #expect(Icons.shown("🎯", "订酒店") == "🎯")
        #expect(Icons.important("明早航班"))
        #expect(!Icons.important("看书"))
    }

    @Test func 回顾只从开始用的那一刻算没记录() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pg-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let start = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15, minute: 0))!
        let store = AppStore(fixedNow: start, storageURL: url, backupsEnabled: false)
        #expect(store.data.startedUsing == start)
        #expect(store.data.startedFresh == true)
        store.fixedNow = night
        #expect(store.book(Cal.add(night, days: -1)).gaps.isEmpty)
        #expect(store.book(night).gaps.allSatisfy { $0.0 >= 15 * 60 })
        let week = store.book(from: Cal.add(night, days: -6), days: 7)
        #expect(week.unlogged <= 7 * 60)
    }

    @Test func 步骤全打完这件事就算完成的条件和拉出来单独排() throws {
        let store = AppStore(ephemeral: true, fixedNow: now)
        var t = TaskItem(title: "办签证", list: .next)
        t.day = Cal.key(now); t.start = 9 * 60; t.end = 10 * 60
        t.steps = [Step(title: "拍照"), Step(title: "填表"), Step(title: "交材料")]
        store.saveTask(t)
        let o = try #require(store.day(now).items.first { $0.sourceID == t.id })
        let ids = store.steps(of: o).map(\.id)
        #expect(ids.count == 3)
        #expect(!store.toggleStep(ids[0], of: o))
        #expect(!store.toggleStep(ids[1], of: o))
        // 拉出来一步：原来这件只剩两步，多出一件带闹钟的事
        let r = try #require(store.pullOutStep(ids[2], of: o))
        #expect(store.steps(of: o).count == 2)
        let pulled = try #require(store.data.tasks.first { $0.title == "交材料" })
        #expect(pulled.reminder == ReminderKind.alarm.rawValue)
        #expect(pulled.day == r.day && pulled.start == r.start)
        // 撤销：步骤回来，单独那件没了
        store.undo(try #require(store.data.changes.first?.id))
        #expect(store.steps(of: o).count == 3)
        #expect(!store.data.tasks.contains { $0.title == "交材料" })
        // 打完最后一步：返回 true（界面据此自动完成这件事）
        #expect(store.toggleStep(ids[2], of: o))
        // 没做完的步骤跟着这件事走
        store.addStep("复印护照", to: o)
        #expect(store.steps(of: o).last?.title == "复印护照")
        #expect(store.steps(of: o).last?.done == false)
    }

    /// Build 36：习惯按天打勾；连续天数只数要做的日子，今天还没做不打断
    @Test func 习惯打卡和连续天数() throws {
        let s = sample()
        s.saveHabit(Habit(title: "早起", days: [0, 1, 2, 3, 4]))
        let h = try #require(s.habits.first { $0.title == "早起" })
        #expect(h.since == "2026-12-09")
        #expect(s.habitsDue(on: "2026-12-09").contains { $0.id == h.id })
        #expect(!s.habitsDue(on: "2026-12-12").contains { $0.id == h.id })
        s.toggleHabit(h.id, day: "2026-12-09")
        let once = try #require(s.habit(h.id))
        #expect(once.done(on: "2026-12-09"))
        #expect(once.streak(today: "2026-12-09") == 1)
        var x = once
        x.since = "2026-12-01"
        x.checks = ["2026-12-03", "2026-12-04", "2026-12-07", "2026-12-08", "2026-12-09"]
        s.saveHabit(x)
        let five = try #require(s.habit(h.id))
        #expect(five.streak(today: "2026-12-09") == 5)
        s.toggleHabit(h.id, day: "2026-12-09")
        let four = try #require(s.habit(h.id))
        #expect(four.streak(today: "2026-12-09") == 4)
        s.deleteHabit(four)
        #expect(s.habit(h.id) == nil)
    }

    /// Build 36：目标的本周结果最多 3 个、能打勾；每天的结果一句话，清空就删掉
    @Test func 目标的本周结果和每天结果() throws {
        let s = sample()
        let g = try #require(s.activeGoals.first)
        for t in ["交初稿", "录一段", "改稿", "第四个"] { s.addWeekResult(g, t) }
        let g1 = try #require(s.goal(g.id))
        let items = s.weekResults(g1)
        #expect(items.map { $0.title } == ["交初稿", "录一段", "改稿"])
        #expect(g1.weekResults?.keys.first == "2026-12-07")
        s.toggleWeekResult(g.id, items[0].id)
        let g2 = try #require(s.goal(g.id))
        #expect(s.weekResults(g2).first?.done == true)
        s.setDailyResult(g2, true)
        #expect(s.dailyResultGoals.contains { $0.id == g.id })
        s.setDayResult(g.id, day: "2026-12-09", "写完第 3 节")
        let g3 = try #require(s.goal(g.id))
        #expect(s.dayResult(g3, day: "2026-12-09") == "写完第 3 节")
        s.setDayResult(g.id, day: "2026-12-09", "  ")
        let g4 = try #require(s.goal(g.id))
        #expect(g4.dayResults == nil)
    }
}
