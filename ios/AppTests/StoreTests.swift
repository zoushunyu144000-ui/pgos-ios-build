@testable import Features
import Foundation
import Testing

/// 原生第一版的数据规则：一次完成同时更新事项 / 时间 / 本周成果；撤销按变更记录准确还原；排期规则不覆盖固定行程
@MainActor
struct StoreTests {
    /// 2026-12-09（周三）07:12
    let now = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 7, minute: 12))!

    func sample() -> AppStore { AppStore(ephemeral: true, sample: true, fixedNow: now) }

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

    @Test func 数据能存成文件再读回来() throws {
        let s = sample()
        let d = try JSONEncoder().encode(s.data)
        let back = try JSONDecoder().decode(AppData.self, from: d)
        #expect(back.goals.count == s.data.goals.count)
        #expect(back.blocks.count == s.data.blocks.count)
    }
}
