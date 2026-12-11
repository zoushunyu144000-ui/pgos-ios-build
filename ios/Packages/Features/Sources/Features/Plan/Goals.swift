import SwiftUI

/// 目标页：长期方向 → 自由目标（阶段 + 本周成果 + 每周时间）→ 暂停/完成。
struct GoalsList: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: V4.cardSpacing) {
            Button { router.sheet = .direction } label: {
                HStack(spacing: 6) {
                    Text("\(String(store.data.direction.year)) 方向").foregroundStyle(V4.brandInk)
                    Text(store.data.direction.text.isEmpty ? "写一句你想成为的样子" : store.data.direction.text)
                        .foregroundStyle(store.data.direction.text.isEmpty ? V4.t3 : V4.t2).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 13)).frame(minHeight: V4.touchTarget).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("goals.direction")

            if store.activeGoals.isEmpty {
                Text("还没有进行中的目标。点右上角 ＋ 新建一个。").font(V4Font.meta).foregroundStyle(V4.t2)
            }
            ReorderableStack(items: store.displayedGoals, move: { id, target, after in
                store.placeGoal(id, relativeTo: target, after: after)
            }) { goal, allowsActivation in
                Button {
                    if allowsActivation() { router.sheet = .goal(goal.id) }
                } label: { GoalCard(goal: goal) }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("goal.card.\(goal.title)")
            }
            Group16 {
                Button { router.sheet = .paused } label: {
                    ListRow(title: "暂停的目标", trailing: "\(store.pausedGoals.count)")
                }.buttonStyle(.plain)
                if !store.completedGoals.isEmpty {
                    Divider()
                    ForEach(store.completedGoals) { goal in
                        Button { router.sheet = .goal(goal.id) } label: {
                            ListRow(title: goal.title, subtitle: "已完成")
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct GoalCard: View {
    var goal: Goal
    @Environment(AppStore.self) private var store
    var body: some View {
        let p = Palette.goal(goal.color)
        let st = goal.activeStage
        let target = st?.weeklyTarget ?? 0
        let n = store.outcomeCount(goal: goal)
        let time = store.goalWeekMinutes(goal)
        let next = goal.status == .active ? store.goalNextSession(goal) : nil
        HStack(spacing: 12) {
            Glyph(emoji: goal.emoji, tint: p.tintColor(), size: V4.taskGlyph)
            VStack(alignment: .leading, spacing: 3) {
                Text(goal.title).font(V4Font.cardTitle).foregroundStyle(V4.ink).lineLimit(1)
                if let st {
                    Text(st.title).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(1)
                }
                HStack(spacing: 8) {
                    if time.planned > 0 {
                        Label("\(Cal.dur(time.done)) / \(Cal.dur(time.planned))", systemImage: "clock")
                    }
                    if let next {
                        Label("下次 " + store.whenLabel(next), systemImage: "arrow.right.circle")
                    }
                }
                .font(.system(size: 11)).foregroundStyle(V4.t3).labelStyle(.titleAndIcon).lineLimit(1)
            }
            Spacer(minLength: 8)
            if target > 0 {
                ProgressRing(value: n, total: target, color: p.dotColor())
                    .accessibilityLabel("本周 \(n) / \(target)")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 62).v4Card(V4.panelRadius)
    }
}

/// 本周进度小圆环，中间写已做次数
struct ProgressRing: View {
    var value: Int
    var total: Int
    var color: Color
    var body: some View {
        let f = total > 0 ? min(1, Double(value) / Double(total)) : 0
        ZStack {
            Circle().stroke(V4.soft, lineWidth: 4)
            Circle().trim(from: 0, to: f).stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(value)/\(total)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(V4.ink)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 40, height: 40)
        .animation(Anim.smooth, value: value)
    }
}

/// 分段进度：每一段 = 一个真实阶段
struct StageTrack: View {
    var stages: [Stage]
    var palette: Palette
    var body: some View {
        HStack(spacing: 4) {
            ForEach(stages) { s in
                Capsule()
                    .fill(s.status == .accepted ? palette.dotColor() : s.status == .active ? palette.blockColor() : V4.soft)
                    .overlay(s.status == .active ? Capsule().strokeBorder(palette.dotColor(), lineWidth: 1) : nil)
                    .frame(height: 6)
            }
        }
    }
}

struct GoalDetail: View {
    var goalID: UUID
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var askAccept = false
    @State private var askDelete = false
    @State private var askComplete = false
    @State private var showStages = false
    @State private var showTime = false
    @State private var showAllRecords = false

    var body: some View {
        if let g = store.goal(goalID) {
            let p = Palette.goal(g.color)
            let statusText: String = g.status == .paused ? "已暂停" : g.status == .done ? "已完成" : ""
            let headMeta: String = [g.due, statusText].filter { !$0.isEmpty }.joined(separator: " · ")
            SheetFrame(title: "", trailing: ("编辑", { router.sheet = .editGoal(g) }, true)) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            Glyph(emoji: g.emoji, tint: p.tintColor(), size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(g.title).font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                                Text(headMeta)
                                    .font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                        }
                        if let st = g.activeStage {
                            // 1 现在在哪一步
                            VStack(alignment: .leading, spacing: 8) {
                                Text("现在在这一步").font(V4Font.cap).foregroundStyle(V4.t2)
                                Text(st.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                                StageTrack(stages: g.stages, palette: p)
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)

                            // 2 这周要做什么
                            let n = store.outcomeCount(goal: g)
                            let reached = st.weeklyTarget == 0 || n >= st.weeklyTarget
                            VStack(alignment: .leading, spacing: 10) {
                                Text("这周要做").font(V4Font.cap).foregroundStyle(V4.t2)
                                if st.weeklyTarget > 0 {
                                    HStack(spacing: 12) {
                                        Text(st.weeklyOutcome.isEmpty ? "本周成果" : st.weeklyOutcome)
                                            .font(V4Font.body).foregroundStyle(V4.ink)
                                        Spacer()
                                        ProgressRing(value: n, total: st.weeklyTarget, color: p.dotColor())
                                    }
                                    if g.status == .active {
                                        PillButton(title: "记一次", symbol: "plus") {
                                            store.addOutcomeManually(goal: g)
                                            router.say("记了一次本周成果", store: store)
                                        }
                                        .accessibilityIdentifier("goal.logOutcome")
                                    }
                                } else {
                                    Text("这个阶段没有设每周成果").font(V4Font.meta).foregroundStyle(V4.t2)
                                }
                                let time = store.goalWeekMinutes(g)
                                if time.planned > 0 || time.done > 0 {
                                    TimeBar(done: time.done, planned: time.planned, color: p.dotColor())
                                }
                                if reached && g.status == .active {
                                    PillButton(title: "验收这个阶段", kind: .secondary) { askAccept = true }
                                }
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
                        }

                        // 3 下一步：下一次做的时间 + 上次写下的下一步
                        let next = g.status == .active ? store.goalNextSession(g) : nil
                        let nextStep = store.goalLatestNextStep(g)
                        if next != nil || nextStep != nil {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("下一步").font(V4Font.cap).foregroundStyle(V4.t2)
                                if let next {
                                    Button { router.sheet = .occ(next) } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "calendar").foregroundStyle(p.dotColor())
                                            Text(store.whenLabel(next)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                                            Text(next.title).font(.system(size: 15)).lineLimit(1)
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(V4.t3)
                                        }
                                        .foregroundStyle(V4.ink).frame(minHeight: 32).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("goal.nextSession")
                                }
                                if let nextStep {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "arrow.turn.down.right").foregroundStyle(p.dotColor())
                                        Text(nextStep).font(.system(size: 15)).foregroundStyle(V4.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .accessibilityIdentifier("goal.nextStep")
                                }
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
                        }

                        // 4 近 6 周走势
                        if g.status != .done || !store.goalRecords(g).isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("近 6 周成果").font(V4Font.cap).foregroundStyle(V4.t2)
                                GoalHistoryChart(history: store.goalHistory(g), target: g.activeStage?.weeklyTarget ?? 0, color: p.dotColor())
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
                        }

                        // 5 完成记录（最近 5 条，可展开全部）
                        let records = store.goalRecords(g)
                        if !records.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("完成记录 · \(records.count)").font(V4Font.cap).foregroundStyle(V4.t2)
                                    Spacer()
                                    if records.count > 5 {
                                        Button(showAllRecords ? "收起" : "全部") { withAnimation(Anim.smooth) { showAllRecords.toggle() } }
                                            .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.brandInk)
                                            .frame(minHeight: V4.touchTarget)
                                    }
                                }
                                ForEach(Array((showAllRecords ? records : Array(records.prefix(5))).enumerated()), id: \.element.id) { i, c in
                                    if i > 0 { Divider() }
                                    GoalRecordRow(c: c)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
                            .accessibilityIdentifier("goal.records")
                        }

                        // 6 全部阶段（默认收起）
                        VStack(alignment: .leading, spacing: 8) {
                            Button { withAnimation(Anim.smooth) { showStages.toggle() } } label: {
                                HStack {
                                    Text("全部阶段 · \(g.stages.count)").font(V4Font.cap).foregroundStyle(V4.t2)
                                    Spacer()
                                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(V4.t2)
                                        .rotationEffect(.degrees(showStages ? 0 : -90))
                                }
                                .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("goal.stages")
                            Collapsible(open: showStages) {
                                Group16 {
                                    ForEach(Array(g.stages.enumerated()), id: \.element.id) { i, s in
                                        if i > 0 { Divider() }
                                        let acceptedText: String = s.acceptedAt.map { "\(Cal.md($0))验收" } ?? "已验收"
                                        let stateText: String = s.status == .accepted ? acceptedText : s.status == .active ? "进行中" : ""
                                        let stageMeta: String = [s.months, stateText].filter { !$0.isEmpty }.joined(separator: " · ")
                                        HStack(spacing: 10) {
                                            Image(systemName: s.status == .accepted ? "checkmark.circle.fill" : s.status == .active ? "circle.circle" : "circle")
                                                .foregroundStyle(s.status == .planned ? V4.t3 : p.dotColor())
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(s.title).font(.system(size: 15)).foregroundStyle(V4.ink)
                                                if !stageMeta.isEmpty {
                                                    Text(stageMeta).font(V4Font.meta).foregroundStyle(V4.t2)
                                                }
                                            }
                                            Spacer()
                                        }
                                        .frame(minHeight: 50)
                                    }
                                    if g.stages.isEmpty { Text("还没有分阶段，点右上角编辑").font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: 50) }
                                }
                            }
                        }

                        // 每周时间和优先级也收起来，需要时再展开
                        VStack(alignment: .leading, spacing: 8) {
                            Button { withAnimation(Anim.smooth) { showTime.toggle() } } label: {
                                HStack {
                                    Text("每周时间 · 共 \(Cal.dur(store.weeklyMinutes(g.id)))").font(V4Font.cap).foregroundStyle(V4.t2)
                                    Spacer()
                                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(V4.t2)
                                        .rotationEffect(.degrees(showTime ? 0 : -90))
                                }
                                .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("goal.weeklyTime")
                            Collapsible(open: showTime) {
                                VStack(alignment: .leading, spacing: 8) {
                                    MiniWeek(goalID: g.id, palette: p)
                                    Group16 {
                                        ForEach(store.goalBlocks(g.id)) { b in
                                            Button { router.sheet = .block(b) } label: {
                                                ListRow(title: b.title, subtitle: "\(Cal.daysText(b.days)) \(Cal.hm(b.start))–\(Cal.hm(b.end))")
                                            }.buttonStyle(.plain)
                                            Divider()
                                        }
                                        Button {
                                            router.sheet = .block(TemplateBlock(kind: .grow, title: g.title.count > 8 ? String(g.title.prefix(8)) : g.title, emoji: g.emoji,
                                                                                days: [0, 1, 2, 3, 4], start: 7 * 60, end: 7 * 60 + 30, goalID: g.id))
                                        } label: {
                                            HStack { Image(systemName: "plus"); Text("绑定每周时间"); Spacer() }
                                                .font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk).frame(height: 48)
                                        }.buttonStyle(.plain)
                                    }
                                    if g.status == .active {
                                        let act = store.activeGoals
                                        let i = act.firstIndex { $0.id == g.id } ?? 0
                                        HStack {
                                            Text("分配时间的优先级：第 \(i + 1) / \(act.count)").font(V4Font.body).foregroundStyle(V4.ink)
                                            Spacer()
                                            Button { store.move(g, by: -1); router.say("优先级提前了", store: store) } label: { Image(systemName: "arrow.up").frame(width: 44, height: 44) }
                                                .disabled(i == 0).accessibilityLabel("提前")
                                            Button { store.move(g, by: 1); router.say("优先级往后了", store: store) } label: { Image(systemName: "arrow.down").frame(width: 44, height: 44) }
                                                .disabled(i >= act.count - 1).accessibilityLabel("往后")
                                        }
                                        .padding(.horizontal, 14).frame(minHeight: 52).v4Card(16)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            if g.status != .done {
                                PillButton(title: g.status == .paused ? "恢复目标" : "暂停目标", kind: .secondary) {
                                    store.setPaused(g, g.status != .paused)
                                    router.say(g.status == .paused ? "已恢复，每周时间重新排上" : "已暂停，每周时间先空出来", store: store)
                                }
                                PillButton(title: "完成目标", kind: .secondary) { askComplete = true }
                            }
                            PillButton(title: "删除", kind: .text) { askDelete = true }
                        }
                    }
                    .padding(V4.pad)
                }
            }
            .confirmationDialog("确认「\(g.activeStage?.title ?? "")」已经达到验收标准？", isPresented: $askAccept, titleVisibility: .visible) {
                Button("确认验收，进入下一阶段") {
                    store.acceptStage(g)
                    router.say("阶段已验收", store: store)
                }
                Button("还没有", role: .cancel) {}
            }
            .confirmationDialog("删除这个目标和它绑定的每周时间？可以在 AI 页的最近修改里撤销。", isPresented: $askDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    store.deleteGoal(g)
                    dismiss()
                    router.say("已删除目标", store: store)
                }
            }
            .confirmationDialog("确认「\(g.title)」已经完成？每周时间会停止展开，可撤销。", isPresented: $askComplete, titleVisibility: .visible) {
                Button("确认完成") {
                    store.completeGoal(g)
                    router.say("目标已完成，可撤销", store: store)
                }
                Button("还没有", role: .cancel) {}
            }
        } else {
            SheetFrame(title: "目标") { Text("这个目标已经不在了").foregroundStyle(V4.t2) }
        }
    }
}

/// 迷你周看板：这个目标一周的时间（其他安排淡显）
struct MiniWeek: View {
    var goalID: UUID
    var palette: Palette
    @Environment(AppStore.self) private var store
    var body: some View {
        let week = store.week(offset: 0)
        let aw = store.awake
        let span = CGFloat(max(60, aw.1 - aw.0))
        HStack(spacing: 6) {
            ForEach(Array(week.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        ZStack(alignment: .top) {
                            RoundedRectangle(cornerRadius: 5).fill(V4.soft)
                            ForEach(d.items.filter { $0.kind != .life }) { o in
                                let mine = o.goalID == goalID
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(mine ? palette.blockColor() : V4.line)
                                    .frame(height: max(2, CGFloat(o.minutes) / span * geo.size.height))
                                    .offset(y: CGFloat(o.start - aw.0) / span * geo.size.height)
                                    .padding(.horizontal, mine ? 2 : 6)
                            }
                        }
                    }
                    .frame(height: 70)
                    Text(Cal.dayNames[i]).font(.system(size: 11)).foregroundStyle(V4.t3)
                }
            }
        }
        .padding(12).v4Card(16)
    }
}

struct PausedGoalsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        SheetFrame(title: "暂停的目标") {
            ScrollView {
                VStack(spacing: 12) {
                    if store.pausedGoals.isEmpty { Text("没有暂停的目标").font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 30) }
                    ForEach(store.pausedGoals) { g in
                        HStack(spacing: 10) {
                            Glyph(emoji: g.emoji, tint: Palette.goal(g.color).tintColor(), size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.title).font(V4Font.cardTitle).foregroundStyle(V4.ink)
                                Text(g.pausedNote.isEmpty ? "已暂停" : g.pausedNote).font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                            Spacer()
                            Button("恢复") { store.setPaused(g, false); router.say("已恢复「\(g.title)」", store: store) }
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(14).v4Card(16)
                        .onTapGesture { router.sheet = .goal(g.id) }
                    }
                }
                .padding(V4.pad)
            }
        }
    }
}

struct AreasSheet: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        SheetFrame(title: "旧版领域") {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Group16 {
                        ForEach(Array(store.data.areas.enumerated()), id: \.offset) { i, a in
                            if i > 0 { Divider() }
                            let gs = store.data.goals.filter { $0.area == a }
                            ListRow(title: a, subtitle: gs.isEmpty ? "还没有目标" : gs.map(\.title).joined(separator: "、"),
                                    trailing: "\(gs.count)", showChevron: false)
                        }
                    }
                    Text("这里只为旧备份兼容保留。新目标不再要求领域，目标与排期也不依赖这些字段。")
                        .font(V4Font.meta).foregroundStyle(V4.t3)
                }
                .padding(V4.pad)
            }
        }
    }
}
