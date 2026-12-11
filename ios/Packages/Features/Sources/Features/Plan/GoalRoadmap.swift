import SwiftUI

/// 目标详情里的「路线图」：每个阶段一行，从上往下排；做完的打勾，现在这段高亮并写还剩几天。
/// 点一行就能改那个阶段；最下面可以再加一个阶段，或者让 AI 帮忙分。
struct StageRoadmap: View {
    var goal: Goal
    var palette: Palette
    var onEdit: (Int) -> Void
    var onAdd: () -> Void
    var onAI: (() -> Void)?
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("路线图").font(V4Font.cap).foregroundStyle(V4.t2)
                Spacer()
                if !goal.stages.isEmpty {
                    let done = goal.stages.filter { $0.status == .accepted }.count
                    Text("完成 \(done)/\(goal.stages.count)").font(V4Font.meta).monospacedDigit().foregroundStyle(V4.t3)
                }
            }
            .padding(.bottom, 10)
            if goal.stages.isEmpty {
                Text("还没有分阶段。分成几段、每段到几月底，会更好推进。")
                    .font(V4Font.meta).foregroundStyle(V4.t2).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
            }
            ForEach(Array(goal.stages.enumerated()), id: \.element.id) { i, s in
                Button { onEdit(i) } label: { row(i, s, last: i == goal.stages.count - 1) }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("goal.stage.\(i)")
            }
            HStack(spacing: 10) {
                Button(action: onAdd) {
                    Label("加一个阶段", systemImage: "plus")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.brandInk)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(V4.brandSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goal.addStage")
                if let onAI {
                    Button(action: onAI) {
                        Label(goal.stages.isEmpty ? "让 AI 帮我分阶段" : "让 AI 补后面的阶段", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink)
                            .padding(.horizontal, 12).frame(height: 34)
                            .background(V4.soft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("goal.aiStages")
                }
            }
            .padding(.top, goal.stages.isEmpty ? 0 : 10)
            .frame(minHeight: V4.touchTarget)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
    }

    private func row(_ i: Int, _ s: Stage, last: Bool) -> some View {
        let active = s.status == .active
        let accepted = s.status == .accepted
        let left = s.daysLeft(store.now)
        return HStack(alignment: .top, spacing: 12) {
            // 左边的圆点和竖线
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(accepted ? palette.dotColor() : active ? palette.blockColor() : V4.bg)
                    Circle().strokeBorder(accepted || active ? palette.dotColor() : V4.line, lineWidth: active ? 2 : 1.5)
                    if accepted {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    } else {
                        Text("\(i + 1)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(active ? palette.inkColor() : V4.t3)
                    }
                }
                .frame(width: 24, height: 24)
                if !last {
                    Rectangle().fill(accepted ? palette.dotColor().opacity(0.6) : V4.line).frame(width: 2).frame(minHeight: 22)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(s.title.isEmpty ? "没起名的阶段" : s.title)
                        .font(.system(size: 15.5, weight: active ? .semibold : .regular))
                        .foregroundStyle(accepted ? V4.t2 : V4.ink)
                        .lineLimit(2)
                    if active {
                        Text("现在").font(.system(size: 11, weight: .semibold)).foregroundStyle(palette.inkColor())
                            .padding(.horizontal, 6).frame(height: 18).background(palette.blockColor(), in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    if accepted, let at = s.acceptedAt {
                        Text("\(Cal.md(at)) 验收")
                    } else if let end = s.endLabel {
                        Text(end)
                        if active, let txt = s.daysLeftText(store.now) {
                            Text("· " + txt).foregroundStyle(left.map { $0 <= 7 } == true ? V4.warn : V4.t2)
                        }
                    } else {
                        Text("没设结束时间")
                    }
                }
                .font(V4Font.meta).foregroundStyle(V4.t2)
                .accessibilityIdentifier(active ? "goal.stageEnd" : "")
                if active, s.weeklyTarget > 0 {
                    Text("每周 \(s.weeklyOutcome.isEmpty ? "成果" : s.weeklyOutcome) · \(s.weeklyTarget) 次")
                        .font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(1)
                }
            }
            .padding(.bottom, last ? 0 : 12)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(V4.t3).padding(.top, 5)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("点按修改这个阶段")
    }
}

/// 改一个阶段（或新加一个）：名字、到哪天、每周做什么做几次、怎样算完成
struct StageEditSheet: View {
    var goalID: UUID
    /// nil = 新加
    var index: Int?
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var stage = Stage(title: "")
    @State private var loaded = false
    @State private var askDelete = false

    var body: some View {
        let goal = store.goal(goalID)
        SheetFrame(title: index == nil ? "加一个阶段" : "第 \((index ?? 0) + 1) 阶段",
                   trailing: ("保存", { save() }, !stage.title.trimmingCharacters(in: .whitespaces).isEmpty)) {
            Form {
                Section {
                    TextField("这一段要做到什么，比如「能流利讲 3 分钟」", text: $stage.title, axis: .vertical)
                        .accessibilityIdentifier("stage.title")
                    StageEndField(stage: $stage)
                }
                Section("每周") {
                    TextField("每周做什么，比如「录 3 段练习」", text: $stage.weeklyOutcome)
                    Stepper(value: $stage.weeklyTarget, in: 0...21) {
                        HStack {
                            Text("每周几次")
                            Spacer()
                            Text(stage.weeklyTarget == 0 ? "不设" : "\(stage.weeklyTarget) 次").monospacedDigit().foregroundStyle(V4.t2)
                        }
                    }
                }
                Section("怎样算完成") {
                    TextField("验收标准（可不填）", text: $stage.criteria, axis: .vertical)
                }
                if let index, let goal, goal.stages.indices.contains(index) {
                    Section {
                        if goal.stages[index].status == .accepted {
                            Button("改回没完成") { stage.status = .planned; stage.acceptedAt = nil }
                        }
                        Button("删掉这个阶段", role: .destructive) { askDelete = true }
                    }
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let index, let g = goal, g.stages.indices.contains(index) {
                stage = g.stages[index]
            } else if let last = goal?.stages.last?.endDate {
                // 新阶段默认接在上一段后面：再往后一个月的月底
                let next = Cal.cal.date(byAdding: .month, value: 1, to: last) ?? last
                stage.endDate = Stage.monthEnd(year: Cal.year(next), month: Cal.month(next))
                stage.endByMonth = true
            }
        }
        .confirmationDialog("删掉「\(stage.title)」这个阶段？可以撤销。", isPresented: $askDelete, titleVisibility: .visible) {
            Button("删掉", role: .destructive) {
                guard var g = goal, let index, g.stages.indices.contains(index) else { return }
                g.stages.remove(at: index)
                store.saveGoal(g)
                dismiss()
                router.say("已删掉这个阶段", store: store)
            }
        }
    }

    private func save() {
        guard var g = store.goal(goalID) else { dismiss(); return }
        var s = stage
        s.title = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
        s.weeklyOutcome = s.weeklyOutcome.trimmingCharacters(in: .whitespacesAndNewlines)
        s.criteria = s.criteria.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index, g.stages.indices.contains(index) {
            g.stages[index] = s
        } else {
            g.stages.append(s)
        }
        store.saveGoal(g)
        dismiss()
        router.say(index == nil ? "加了一个阶段" : "阶段已保存", store: store)
    }
}

/// 让 AI 按目标分阶段：先给你看，勾选后才加进去
struct AIStagesSheet: View {
    var goalID: UUID
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var stages: [Stage] = []
    @State private var picked: Set<UUID> = []
    @State private var busy = false
    @State private var error: String?
    @State private var note = ""

    var body: some View {
        let goal = store.goal(goalID)
        SheetFrame(title: "AI 分阶段", trailing: ("加上", { add() }, !picked.isEmpty && !busy)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(goal.map { "「\($0.title)」" } ?? "").font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                    TextField("想补充的情况（可不填），比如「每周只有 3 小时」", text: $note, axis: .vertical)
                        .padding(12).background(V4.card, in: RoundedRectangle(cornerRadius: 14))
                    PillButton(title: stages.isEmpty ? "开始分" : "重新分", kind: stages.isEmpty ? .primary : .secondary, symbol: "sparkles") { run() }
                        .disabled(busy)
                    if busy {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("在想…").font(V4Font.meta).foregroundStyle(V4.t2) }
                    }
                    if let error { Text(error).font(V4Font.meta).foregroundStyle(V4.warn) }
                    ForEach(stages) { s in
                        Button {
                            if picked.contains(s.id) { picked.remove(s.id) } else { picked.insert(s.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: picked.contains(s.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20)).foregroundStyle(picked.contains(s.id) ? V4.brand : V4.t3)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(s.title).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(V4.ink)
                                    Text([s.endLabel, s.weeklyTarget > 0 ? "每周 \(s.weeklyOutcome) · \(s.weeklyTarget) 次" : nil].compactMap { $0 }.joined(separator: " · "))
                                        .font(V4Font.meta).foregroundStyle(V4.t2)
                                    if !s.criteria.isEmpty {
                                        Text("完成标准：" + s.criteria).font(V4Font.meta).foregroundStyle(V4.t3).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12).background(V4.card, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !stages.isEmpty {
                        Text("加上后都能在路线图里再改，也能在最近的修改里撤销。").font(V4Font.meta).foregroundStyle(V4.t3)
                    }
                }
                .padding(V4.pad)
            }
        }
    }

    private func run() {
        guard let g = store.goal(goalID) else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let client = try await AIAccount.shared.makeClient()
                let existing = g.stages.map { "\($0.title)（\($0.endLabel ?? "没设时间")，\($0.status == .accepted ? "已完成" : $0.status == .active ? "进行中" : "没开始")）" }
                let sys = """
                你帮用户把一个目标分成几个阶段。用中文，简短。
                返回 {"stages":[{"title":"不超过 14 个字","end":"YYYY-MM","weeklyOutcome":"每周做什么，不超过 12 个字","weeklyTarget":每周几次,"criteria":"怎样算完成，不超过 25 个字"}]}
                给 3 到 5 个阶段，按时间顺序，end 是那个阶段到哪个月底，从现在往后排。已有阶段就只补后面的。
                """
                let user = "今天 \(Cal.key(store.now))。目标：\(g.title)" + (g.due.isEmpty ? "" : "，期限：\(g.due)") + (g.why.isEmpty ? "" : "，为什么：\(g.why)")
                    + (existing.isEmpty ? "" : "\n已有阶段：" + existing.joined(separator: "；"))
                    + (note.isEmpty ? "" : "\n补充：" + note)
                let obj = try await client.json(system: sys, user: user)
                let arr = (obj["stages"] as? [[String: Any]]) ?? []
                let out: [Stage] = arr.prefix(6).compactMap { d in
                    guard let title = (d["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return nil }
                    var s = Stage(title: String(title.prefix(30)))
                    s.weeklyOutcome = String(((d["weeklyOutcome"] as? String) ?? "").prefix(30))
                    s.weeklyTarget = min(21, max(0, (d["weeklyTarget"] as? Int) ?? Int((d["weeklyTarget"] as? String) ?? "") ?? 0))
                    s.criteria = String(((d["criteria"] as? String) ?? "").prefix(60))
                    if let end = d["end"] as? String {
                        let p = end.split(separator: "-").compactMap { Int($0) }
                        if p.count >= 2, (1...12).contains(p[1]) {
                            s.endDate = Stage.monthEnd(year: p[0], month: p[1])
                            s.endByMonth = true
                        }
                    }
                    return s
                }
                if out.isEmpty { throw AIError.badReply }
                withAnimation(Anim.smooth) {
                    stages = out
                    picked = Set(out.map(\.id))
                }
            } catch {
                self.error = (error as? AIError)?.errorDescription ?? AIError.network.errorDescription
            }
        }
    }

    private func add() {
        guard var g = store.goal(goalID) else { dismiss(); return }
        g.stages += stages.filter { picked.contains($0.id) }
        store.saveGoal(g)
        dismiss()
        router.say("加了 \(picked.count) 个阶段", store: store)
    }
}
