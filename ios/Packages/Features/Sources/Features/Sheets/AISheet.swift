import enum DesignSystem.Sounds
import SwiftUI

/// AI 页（第一版）：AI 还没接入就明说；先提供收集 + 按空档排期（确认后才写入）+ 最近修改的准确撤销
struct AISheet: View {
    var embedded = false
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var hasDeadline = false
    @State private var deadline = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.add(Date(), days: 3)) ?? Date()
    @State private var estimate = 30
    @State private var slot: (day: String, start: Int, end: Int)?
    @State private var noSlot = false
    @State private var plan: (slots: [(day: String, start: Int, end: Int)], short: Int)?
    @State private var askUndo: ChangeSet?
    @FocusState private var typing: Bool

    var body: some View {
        if embedded {
            VStack(alignment: .leading, spacing: 0) {
                Text("AI 助手").font(V4Font.title).foregroundStyle(V4.ink)
                    .padding(.horizontal, V4.pad).padding(.top, 8)
                content
                HStack(spacing: 8) {
                    Text("模型尚未接入").font(.footnote).foregroundStyle(V4.t2)
                    Spacer()
                    Image(systemName: "arrow.up.circle.fill").font(.title3).foregroundStyle(V4.t2)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: V4.touchTarget)
                .padding(.horizontal, V4.cardInset).background(V4.soft, in: Capsule())
                .accessibilityHint("聊天输入尚不可用")
                .padding(.horizontal, V4.pad).padding(.vertical, 6)
            }
            .accessibilityIdentifier("ai.page")
        } else {
            SheetFrame(title: "收集与安排") { content }
        }
    }

    private var content: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                    Text(embedded ? "用本地日程找空档，确认后排入。" : "按日程找空档，确认后排入。")
                        .font(V4Font.meta).foregroundStyle(V4.t2)

                    VStack(alignment: .leading, spacing: 12) {
                        TextField("要做什么？", text: $title, axis: .vertical)
                            .font(.system(size: 17)).focused($typing).lineLimit(1...3)
                        Divider()
                        Toggle("有截止日期", isOn: $hasDeadline.animation(Anim.smooth))
                        if hasDeadline { DatePicker("截止", selection: $deadline) }
                        Stepper("大约要 \(Cal.dur(estimate))", value: $estimate, in: 5...480, step: 5)
                    }
                    .font(V4Font.body)
                    .padding(V4.cardInset).v4Card(V4.panelRadius)

                    if let p = plan {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(p.slots.isEmpty ? "截止前没有合适空档" : hasDeadline ? "截止前可安排 \(p.slots.count) 段" : "可安排 \(p.slots.count) 段").font(V4Font.cap).foregroundStyle(V4.t2)
                            ForEach(Array(p.slots.enumerated()), id: \.offset) { _, s in
                                let d = Cal.date(s.day)
                                Text("周\(Cal.dayNames[Cal.weekday(d)]) \(Cal.md(d))  \(Cal.hm(s.start))–\(Cal.hm(s.end))")
                                    .font(V4Font.body).foregroundStyle(V4.ink)
                            }
                            if p.short > 0 {
                                Text("还有 \(Cal.dur(p.short)) 未排。确认后，剩余工作会保留在收集箱。")
                                    .font(V4Font.meta).foregroundStyle(V4.warn)
                            } else if hasDeadline {
                                Text("每段都在截止前的空闲里，原有安排不变。").font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                            HStack(spacing: 10) {
                                if !p.slots.isEmpty { PillButton(title: "确认排上") { addPlan(p) } }
                                PillButton(title: "放进收集箱", kind: .secondary) { add(schedule: nil); plan = nil }
                            }
                        }
                        .padding(14).v4Card(16)
                    } else if let s = slot {
                        let d = Cal.date(s.day)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("建议排在").font(V4Font.cap).foregroundStyle(V4.t2)
                            Text("周\(Cal.dayNames[Cal.weekday(d)]) \(Cal.md(d))  \(Cal.hm(s.start))–\(Cal.hm(s.end))")
                                .font(.system(size: 18, weight: .semibold)).foregroundStyle(V4.ink)
                            Text("原来这段是空闲，其他安排都不动。").font(V4Font.meta).foregroundStyle(V4.t2)
                            HStack(spacing: 10) {
                                PillButton(title: "确认排上") { add(schedule: s) }
                                PillButton(title: "换一个", kind: .secondary) { slot = nil }
                            }
                        }
                        .padding(14).v4Card(16)
                    } else {
                        HStack(spacing: 10) {
                            PillButton(title: "放进收集箱", kind: .secondary) { add(schedule: nil) }
                            PillButton(title: "找空档排上") {
                                if estimate > 90 {
                                    plan = store.planSteps(minutes: estimate, before: hasDeadline ? deadline : nil)
                                    noSlot = false
                                } else {
                                    slot = store.firstFreeSlot(minutes: estimate, before: hasDeadline ? deadline : nil)
                                    noSlot = slot == nil
                                }
                            }
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                        .opacity(title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
                        if noSlot {
                            Text(hasDeadline ? "截止前没有放得下 \(Cal.dur(estimate)) 的空档。可以先放进收集箱，或者在计划页挪一挪。" : "接下来三周没有放得下的空档。")
                                .font(V4Font.meta).foregroundStyle(V4.warn)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        CapTitle(text: "最近的修改")
                        let cs = Array(store.data.changes.prefix(15))
                        if cs.isEmpty {
                            Text("还没有修改记录").font(V4Font.meta).foregroundStyle(V4.t3).padding(.leading, 4)
                        } else {
                            Group16 {
                                ForEach(Array(cs.enumerated()), id: \.element.id) { i, c in
                                    if i > 0 { Divider() }
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(c.title).font(.system(size: 14.5)).foregroundStyle(c.undone ? V4.t3 : V4.ink).strikethrough(c.undone).lineLimit(1)
                                            Text(c.at.formatted(date: .abbreviated, time: .shortened) + (c.records.isEmpty ? "" : " · \(c.records.count) 处"))
                                                .font(V4Font.meta).foregroundStyle(V4.t3)
                                        }
                                        Spacer()
                                        if c.undone {
                                            Text("已撤销").font(V4Font.meta).foregroundStyle(V4.t3)
                                        } else if !c.records.isEmpty {
                                            Button("撤销") {
                                                if store.changedSince(c.id) { askUndo = c } else { store.undo(c.id); router.say("已撤销「\(c.title)」", store: store, undoable: false) }
                                            }
                                            .font(.system(size: 14, weight: .semibold))
                                        }
                                    }
                                    .frame(minHeight: 50)
                                }
                            }
                        }
                    }
                }
                .padding(V4.pad)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: title) { clearProposal() }
            .onChange(of: estimate) { clearProposal() }
            .onChange(of: hasDeadline) { clearProposal() }
            .onChange(of: deadline) { clearProposal() }
            .confirmationDialog("这一条之后又改过，撤销会把它改回修改前的样子。", isPresented: Binding(get: { askUndo != nil }, set: { if !$0 { askUndo = nil } }), titleVisibility: .visible) {
                Button("仍然撤销", role: .destructive) {
                    if let c = askUndo { store.undo(c.id); router.say("已撤销「\(c.title)」", store: store, undoable: false) }
                }
            }
    }

    private func addPlan(_ p: (slots: [(day: String, start: Int, end: Int)], short: Int)) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !p.slots.isEmpty else { return }
        guard store.savePlan(title: name, slots: p.slots, deadline: hasDeadline ? deadline : nil, estimate: estimate) else {
            expiredProposal()
            return
        }
        Sounds.play(.confirm)
        router.say(p.short > 0 ? "已排上 \(p.slots.count) 段，剩余放进收集箱" : "已排上 \(p.slots.count) 段", store: store)
        title = ""
        plan = nil
    }

    private func add(schedule s: (day: String, start: Int, end: Int)?) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var t = TaskItem(title: name, list: s == nil ? .inbox : .next)
        t.deadline = hasDeadline ? deadline : nil
        t.estimate = estimate
        if let s {
            guard store.canSchedule(s, before: t.deadline) else { expiredProposal(); return }
            t.day = s.day; t.start = s.start; t.end = s.end
        }
        store.saveTask(t, title: s == nil ? "收集：\(name)" : "排期：\(name)")
        let message = s.map { "已排上 \(Cal.md(Cal.date($0.day))) \(Cal.hm($0.start))" } ?? "已放进收集箱"
        router.say(message, store: store)
        title = ""
        clearProposal()
    }

    private func clearProposal() {
        slot = nil
        plan = nil
        noSlot = false
    }

    private func expiredProposal() {
        clearProposal()
        router.say("空档已经变化，请重新找时间", store: store, undoable: false)
    }
}
