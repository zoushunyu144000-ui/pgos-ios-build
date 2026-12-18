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
            } else if store.activeGoals.count > 1 {
                Text("越靠上越优先，长按拖动可以调顺序").font(.system(size: 12)).foregroundStyle(V4.t3)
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

/// 目标横卡：一行一张，按优先级从上到下；比清单卡高，能看到阶段、剩几天、这周进度和下一步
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
        let nextStep = store.goalLatestNextStep(goal)
        let rank = (store.activeGoals.firstIndex { $0.id == goal.id }).map { $0 + 1 }
        let left = st?.daysLeft(store.now)
        let results = store.weekResults(goal)
        let todayResult = store.dayResult(goal, day: Cal.key(store.now))
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Glyph(emoji: goal.emoji, tint: p.tintColor(), size: V4.taskGlyph)
                VStack(alignment: .leading, spacing: 3) {
                    Text(goal.title).font(V4Font.cardTitle).foregroundStyle(V4.ink).lineLimit(1)
                    if let st, let i = goal.activeIndex {
                        HStack(spacing: 6) {
                            Text("第 \(i + 1) 阶段 · \(st.title)").foregroundStyle(V4.t2).lineLimit(1)
                            if let txt = st.daysLeftText(store.now) {
                                Text(txt).foregroundStyle(left.map { $0 <= 7 } == true ? V4.warn : V4.t3)
                                    .fixedSize()
                            }
                        }
                        .font(V4Font.meta)
                    } else if goal.status == .paused {
                        Text("已暂停").font(V4Font.meta).foregroundStyle(V4.t3)
                    }
                }
                Spacer(minLength: 8)
                if target > 0 {
                    ProgressRing(value: n, total: target, color: p.dotColor())
                        .accessibilityLabel("本周 \(n) / \(target)")
                }
            }
            if goal.stages.count > 1 {
                StageTrack(stages: goal.stages, palette: p)
            }
            // 下一步：先写下次什么时候做，再写上次记下的下一步
            if next != nil || nextStep != nil || time.planned > 0 || !results.isEmpty || goal.dailyResult == true {
                VStack(alignment: .leading, spacing: 4) {
                    if let nextStep {
                        Label(nextStep, systemImage: "arrow.turn.down.right").lineLimit(1)
                            .foregroundStyle(V4.ink)
                    }
                    HStack(spacing: 10) {
                        if let next { Label("下次 " + store.whenLabel(next), systemImage: "calendar") }
                        if time.planned > 0 { Label("本周 \(Cal.dur(time.done)) / \(Cal.dur(time.planned))", systemImage: "clock") }
                        if !results.isEmpty { Label("结果 \(results.filter { $0.done }.count)/\(results.count)", systemImage: "checkmark.circle") }
                        if goal.dailyResult == true {
                            Label(todayResult == nil ? "今天未交" : "今天已交", systemImage: todayResult == nil ? "circle.dashed" : "checkmark.seal")
                        }
                    }
                    .foregroundStyle(V4.t2)
                }
                .font(.system(size: 13)).labelStyle(.titleAndIcon)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let rank, goal.status == .active, target == 0 {
                Text("\(rank)").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3).padding(10)
            }
        }
        .v4Card(V4.panelRadius)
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

/// 分段进度：每一段 = 一个真实阶段。传了 selected 就可以点某一段看详情
struct StageTrack: View {
    var stages: [Stage]
    var palette: Palette
    var selected: Binding<Int?>? = nil
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(stages.enumerated()), id: \.element.id) { i, s in
                let isSel = selected?.wrappedValue == i
                Capsule()
                    .fill(s.status == .accepted ? palette.dotColor() : s.status == .active ? palette.blockColor() : V4.soft)
                    .overlay(s.status == .active || isSel ? Capsule().strokeBorder(isSel ? V4.ink : palette.dotColor(), lineWidth: isSel ? 1.5 : 1) : nil)
                    .frame(height: selected == nil ? 6 : (isSel ? 12 : 10))
                    .frame(maxWidth: .infinity, minHeight: selected == nil ? 6 : 30)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let selected else { return }
                        withAnimation(Anim.smooth) { selected.wrappedValue = isSel ? nil : i }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("第 \(i + 1) 阶段 \(s.title)")
                    .accessibilityAddTraits(selected == nil ? [] : .isButton)
                    .accessibilityIdentifier("goal.stage.\(i)")
            }
        }
    }
}

/// 某个阶段的详情（点进度条展开）
struct StageInfo: View {
    var stage: Stage
    var index: Int
    var palette: Palette
    @Environment(AppStore.self) private var store
    var body: some View {
        let state: String = stage.status == .accepted ? (stage.acceptedAt.map { "\(Cal.md($0))验收" } ?? "已验收")
            : stage.status == .active ? "进行中" : "还没开始"
        VStack(alignment: .leading, spacing: 4) {
            Text("第 \(index + 1) 阶段 · \(stage.title)").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
            Text([stage.endLabel ?? "没设结束时间", state].joined(separator: " · ")).font(V4Font.meta).foregroundStyle(V4.t2)
            if stage.weeklyTarget > 0 {
                Text("每周：\(stage.weeklyOutcome.isEmpty ? "成果" : stage.weeklyOutcome) · \(stage.weeklyTarget) 次").font(V4Font.meta).foregroundStyle(V4.t2)
            }
            if !stage.criteria.isEmpty {
                Text("验收：\(stage.criteria)").font(V4Font.meta).foregroundStyle(V4.t2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(V4.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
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
    @State private var showAllRecords = false
    @State private var showRecords = false
    @State private var editStage: StageTarget?
    @State private var aiStages = false

    private struct StageTarget: Identifiable {
        /// -1 = 新加
        let id: Int
    }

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
                            // 1 现在：这一段做到什么、到哪天、还剩几天、怎样算完成
                            let ai = g.activeIndex ?? 0
                            let left = st.daysLeft(store.now)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("现在 · 第 \(ai + 1) / \(g.stages.count) 阶段").font(V4Font.cap).foregroundStyle(V4.t2)
                                Text(st.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(V4.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let end = st.endLabel {
                                    HStack(spacing: 6) {
                                        Text(end).foregroundStyle(V4.t2)
                                        if let txt = st.daysLeftText(store.now) {
                                            Text("· " + txt).foregroundStyle(left.map { $0 <= 7 } == true ? V4.warn : V4.t2)
                                        }
                                    }
                                    .font(V4Font.meta)
                                }
                                if !st.criteria.isEmpty {
                                    Text("完成标准：" + st.criteria).font(V4Font.meta).foregroundStyle(V4.t3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(p.tintColor(), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        // 路线图：所有阶段竖着排，点一行改那个阶段
                        StageRoadmap(goal: g, palette: p,
                                     onEdit: { editStage = StageTarget(id: $0) },
                                     onAdd: { editStage = StageTarget(id: -1) },
                                     onAI: AIAccount.shared.isConnected ? { aiStages = true } : nil)

                        if let st = g.activeStage {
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

                        // Build 36：周 → 日两层结果
                        GoalResultsCards(goal: g)

                        // 3 下一步（Build 31：挪到每周安排前面，最该看的先看到）：下一次做的时间 + 上次写下的下一步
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

                        // 6 每周怎么安排：已有的固定时间 + 安排按钮
                        if g.status == .active {
                            let blocks = store.goalBlocks(g.id)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("每周怎么安排").font(V4Font.cap).foregroundStyle(V4.t2)
                                    Spacer()
                                    if !blocks.isEmpty {
                                        Text("每周共 \(Cal.dur(store.weeklyMinutes(g.id)))").font(V4Font.meta).foregroundStyle(V4.t3)
                                    }
                                }
                                ForEach(blocks) { b in
                                    Button { router.sheet = .block(b) } label: {
                                        HStack(spacing: 10) {
                                            Circle().fill(p.dotColor()).frame(width: 7, height: 7)
                                            Text(Cal.daysText(b.days)).foregroundStyle(V4.ink)
                                            Text("\(Cal.hm(b.start))–\(Cal.hm(b.end))").monospacedDigit().foregroundStyle(V4.t2)
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(V4.t3)
                                        }
                                        .font(.system(size: 15)).frame(minHeight: 40).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if blocks.isEmpty {
                                    Text("还没排进每周。").font(V4Font.meta).foregroundStyle(V4.t2)
                                }
                                PillButton(title: blocks.isEmpty ? "排进每周" : "再排一段", kind: blocks.isEmpty ? .primary : .secondary, symbol: "calendar.badge.plus") {
                                    router.sheet = .goalSchedule(g.id)
                                }
                                .accessibilityIdentifier("goal.schedule")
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
                                    Button { withAnimation(Anim.smooth) { showRecords.toggle() } } label: {
                                        HStack(spacing: 6) {
                                            Text("完成记录 · \(records.count)").font(V4Font.cap).foregroundStyle(V4.t2)
                                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(V4.t3)
                                                .rotationEffect(.degrees(showRecords ? 0 : -90))
                                        }
                                        .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    if showRecords && records.count > 5 {
                                        Button(showAllRecords ? "收起" : "全部") { withAnimation(Anim.smooth) { showAllRecords.toggle() } }
                                            .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.brandInk)
                                            .frame(minHeight: V4.touchTarget)
                                    }
                                }
                                if showRecords {
                                    ForEach(Array((showAllRecords ? records : Array(records.prefix(5))).enumerated()), id: \.element.id) { i, c in
                                        if i > 0 { Divider() }
                                        GoalRecordRow(c: c)
                                    }
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
                            .accessibilityIdentifier("goal.records")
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
            .sheet(item: $editStage) { t in
                StageEditSheet(goalID: g.id, index: t.id < 0 ? nil : t.id)
            }
            .sheet(isPresented: $aiStages) { AIStagesSheet(goalID: g.id) }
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
