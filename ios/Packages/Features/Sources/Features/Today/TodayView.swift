import SwiftUI

/// 「今天」页 · 第 8 版（照 Tiimo）：玻璃小按钮 + 大号衬线星期 + 周条 + 随时 / 早上 / 白天 / 晚上 可收起分组。
/// 有截止日期、还没排时间的事永远在最上面的「随时」里，不会丢。完成的事留在原位划掉。
struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var dayOffset = 0
    @State private var shut: Set<String> = []
    @State private var showRules = false
    @State private var compactDate = false
    @State private var revealed: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var weekNS
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = V4Font.todayTitleSize

    var body: some View {
        TimelineView(.everyMinute) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    topBar
                    weekStrip
                    if store.practiceGoal != nil || !store.data.direction.text.isEmpty {
                        practiceCard
                    }
                    if store.data.isEmpty {
                        EmptyStart()
                    } else {
                        VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                            content
                        }
                    }
                }
                .padding(.horizontal, V4.pad)
                .padding(.top, -2)
                .padding(.bottom, V4.navigationClearance)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 115
            } action: { _, compact in compactDate = compact }
            .safeAreaInset(edge: .top, spacing: 0) {
                if compactDate {
                    Text("周" + Cal.dayNames[Cal.weekday(date)] + " · " + Cal.md(date))
                        .font(.subheadline.weight(.medium)).foregroundStyle(V4.ink)
                        .padding(.vertical, 7).frame(maxWidth: .infinity)
                        .background(V4.bg)
                }
            }
        }
    }

    private var date: Date { Cal.add(Cal.cal.startOfDay(for: store.now), days: dayOffset) }
    private var isToday: Bool { dayOffset == 0 }

    // MARK: 顶部

    private var doneCount: Int {
        let k = Cal.key(date)
        return store.data.completions.filter { $0.day == k }.count
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            titleRow
            Spacer(minLength: 0)
            RoundButton(symbol: "plus", label: "快速收集") {
                router.sheet = .task(TaskItem(title: "", list: .inbox))
            }
            Menu {
                Button { router.tab = .review } label: {
                    Label("已完成 \(doneCount) 件 · 去回顾", systemImage: "chart.bar")
                }
                Button { router.sheet = .settings } label: { Label("设置", systemImage: "gearshape") }
                if !store.data.direction.text.isEmpty {
                    Button { router.sheet = .direction } label: { Label("今年方向：\(store.data.direction.text)", systemImage: "scope") }
                }
                if !isToday {
                    Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { dayOffset = 0 } } label: { Label("回到今天", systemImage: "arrow.uturn.backward") }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(V4.ink)
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
                    .background(V4.card, in: Circle())
                    .overlay(Circle().strokeBorder(V4.line, lineWidth: 0.8))
                    .modifier(ShadowMod(strong: false))
            }
            .accessibilityIdentifier("today.more")
            .accessibilityLabel("更多")
        }
    }

    private var directionRow: some View {
        Button { router.sheet = .direction } label: {
            HStack(spacing: 8) {
                Text(String(store.data.direction.year)).foregroundStyle(V4.brandInk)
                Text(store.data.direction.text).foregroundStyle(V4.ink).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(V4.t2)
            }
            .font(V4Font.cardTitle)
            .padding(.horizontal, 11)
            .frame(minHeight: V4.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开长期方向")
    }

    private var titleRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { weekday; dateAndClock }
            VStack(alignment: .leading, spacing: 3) { weekday; dateAndClock }
        }
    }

    private var weekday: some View {
        Text("周" + Cal.dayNames[Cal.weekday(date)])
            .font(.system(size: titleSize, weight: .medium)).foregroundStyle(V4.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var dateAndClock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Cal.md(date)).font(.subheadline).foregroundStyle(V4.ink)
            if isToday {
                Text("现在 " + Cal.hm(Cal.minute(store.now)))
                    .font(.caption).monospacedDigit().foregroundStyle(V4.brandInk)
            }
        }
    }

    private var weekStrip: some View {
        let mon = Cal.monday(of: date)
        let today = Cal.key(store.now)
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = Cal.add(mon, days: i)
                let k = Cal.key(d)
                let sel = k == Cal.key(date)
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) {
                        dayOffset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: d).day ?? 0
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(Cal.dayNames[i]).font(.system(size: 11, weight: .medium)).foregroundStyle(V4.t2)
                        Text("\(Cal.dayNumber(d))").font(.system(size: 18, weight: .regular, design: .serif))
                            .foregroundStyle(sel ? V4.ink : V4.weekNum)
                        Circle().fill(k == today ? V4.brand : Color.clear).frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity).frame(height: V4.dayCellHeight)
                    .background {
                        if sel {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(V4.weekSel)
                                .matchedGeometryEffect(id: "daySel", in: weekNS)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day.\(i)")
                .accessibilityLabel("周\(Cal.dayNames[i]) \(Cal.dayNumber(d)) 日\(k == today ? "，今天" : "")")
            }
        }
        .padding(.horizontal, -2)
    }

    // MARK: 内容

    private struct Sec {
        let id: String, title: String, symbol: String, fill: Color, from: Int, to: Int
    }
    private var secs: [Sec] {
        [
            Sec(id: "am", title: "早上", symbol: "sunrise", fill: V4.am, from: 0, to: 12 * 60),
            Sec(id: "day", title: "白天", symbol: "sun.max", fill: V4.pm, from: 12 * 60, to: 18 * 60),
            Sec(id: "eve", title: "晚上", symbol: "moon.stars", fill: V4.eve, from: 18 * 60, to: 24 * 60),
        ]
    }

    /// 只把缺少有效时段的本人事项和截止事项放进「随时」。
    private var anytime: [TaskItem] {
        store.data.tasks
            .filter { t in
                let scheduled = t.day != nil && (t.end ?? 0) > (t.start ?? Int.max)
                return !scheduled && t.doneAt == nil && (t.list == .next || t.deadline != nil)
            }

    }

    @ViewBuilder private var content: some View {
        let r = store.day(date)
        let items = r.items
        let nowMin = Cal.minute(store.now)
        let key = Cal.key(date)
        let current = isToday ? items.first { $0.kind != .life && !store.isDone($0.key) && store.disposition($0.key, day: key) == nil && $0.start <= nowMin && nowMin < $0.end } : nil
        let gaps = Schedule.gaps(items, awake: store.awake, min: 30)
        let freeRemaining = Schedule.gaps(items, awake: store.awake, min: 1).reduce(0) { total, gap in
            total + max(0, gap.1 - max(gap.0, isToday ? nowMin : 0))
        }
        let any = anytime

        if let f = store.data.focus, !router.showFocus {
            Button { router.showFocus = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(V4.brand).frame(width: 8, height: 8)
                    Text("正在专注：\(f.title)").lineLimit(1)
                    Spacer()
                    Text("回到计时").fontWeight(.semibold).foregroundStyle(V4.brandInk)
                }
                .font(.system(size: 14)).foregroundStyle(V4.ink).padding(.horizontal, 14).frame(height: 44)
                .background(V4.brandSoft, in: Capsule())
            }
            .buttonStyle(PressStyle())
        }
        if !r.issues.isEmpty {
            Button { router.sheet = .issues(key) } label: {
                HStack(spacing: 8) {
                    Circle().fill(V4.warnDot).frame(width: 7, height: 7)
                    Text("\(r.issues.count) 处安排需要你看一下").foregroundStyle(V4.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(V4.t3)
                }
                .font(.system(size: 14)).padding(.horizontal, 14).frame(height: 44).modifier(V8CardMod(radius: 16))
            }
            .buttonStyle(PressStyle())
        }

        if freeRemaining > 0 {
            Text((isToday ? "剩余自由时间 " : "计划自由时间 ") + Cal.dur(freeRemaining))
                .font(.caption).foregroundStyle(V4.meta2).monospacedDigit()
        }
        if !any.isEmpty {
            section(id: "any", title: "随时", symbol: "clock", fill: V4.any, count: any.count) {
                ReorderableStack(items: any, move: { id, target, after in
                    store.placeTask(id, relativeTo: target, after: after)
                }) { task, allowsActivation in
                    let occurrence = store.occ(for: task)
                    let card = TaskCard(emoji: task.emoji, tint: Palette.task.tintColor(), title: task.title,
                             subtitle: task.estimate.map { "约 \(Cal.dur($0))" } ?? "",
                             done: false, accent: task.deadline.map { store.deadlineText($0).text },
                             onCheck: { check(occurrence) })
                    .onTapGesture { if allowsActivation() { router.sheet = .occ(occurrence) } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(task.title)
                    .accessibilityIdentifier("today.unscheduledTask")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { router.sheet = .occ(occurrence) }
                    .accessibilityAction(named: "完成") { check(occurrence) }
                    .accessibilityAction(named: "重新安排") { router.sheet = .scheduleTask(task) }
                    taskSwipe(task) { card }
                }
            }
        }

        ForEach(secs, id: \.id) { s in
            let its = items.filter { $0.start >= s.from && $0.start < s.to }
            let fr = gaps.filter { $0.0 >= s.from && $0.0 < s.to && (!isToday || $0.1 > nowMin) }
            if !its.isEmpty || !fr.isEmpty {
                section(id: s.id, title: s.title, symbol: s.symbol, fill: s.fill, count: its.filter { $0.kind != .life }.count) {
                    ForEach(rows(its, fr), id: \.id) { row in
                        switch row {
                        case .occ(let o):
                            occRow(o, current: current, nowMin: nowMin)
                        case .free(let a, let b):
                            FreeRow(time: Cal.hm(a), minutes: b - a) {
                                var t = TaskItem(title: "", list: .next)
                                t.day = key
                                t.start = a
                                t.end = min(b, a + 30)
                                router.sheet = .task(t)
                            }
                        }
                    }
                }
            }
        }

        if items.isEmpty && any.isEmpty {
            Text("这一天还没有安排。在「计划」里设好正常周，这里会自动出现。")
                .font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 20)
        }
    }

    @ViewBuilder private func occRow(_ o: Occ, current: Occ?, nowMin: Int) -> some View {
        if o.kind == .life {
            LifeRow(time: Cal.hm(o.start), title: o.title + (o.conflictWith.map { " · 被\($0)占用" } ?? ""))
        } else {
            let done = store.isDone(o.key)
            let active = o.key == current?.key
            let disposition = store.disposition(o.key, day: o.day, start: o.start)
            let detail = subtitle(o)
            let card = TaskCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                                subtitle: disposition?.status.title ?? (done ? doneSubtitle(o) : active ? currentSubtitle(o, nowMin: nowMin) : detail.0),
                                done: done, accent: active || done || disposition != nil ? nil : detail.1,
                                progress: active ? Double(nowMin - o.start) / Double(max(1, o.minutes)) : nil,
                                onFocus: active ? {
                                    store.startFocus(o)
                                    router.showFocus = true
                                } : nil,
                                onCheck: disposition == nil ? { check(o) } : nil)
                .contentShape(Rectangle())
                .onTapGesture { router.sheet = .occ(o) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(o.title)
                .accessibilityAction { router.sheet = .occ(o) }
                .accessibilityIdentifier(active ? "today.activeTask" : "today.timedTask")
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Cal.hm(o.start) + " – " + Cal.hm(o.end)).font(.caption).monospacedDigit()
                    if o.kind == .task, !done, disposition == nil,
                       let task = store.data.tasks.first(where: { $0.id == o.sourceID }) {
                        taskSwipe(task) { card }
                    } else { card }
                }
            } else {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Cal.hm(o.start)).font(.subheadline.weight(.medium))
                        Text(Cal.hm(o.end)).font(.caption)
                    }
                    .monospacedDigit().fixedSize()
                    .foregroundStyle(active ? V4.brandInk : V4.meta2)
                    .frame(minWidth: V4.timelineTimeWidth, alignment: .leading)
                    .accessibilityLabel(Cal.hm(o.start) + " 至 " + Cal.hm(o.end))
                    if o.kind == .task, !done, disposition == nil,
                       let task = store.data.tasks.first(where: { $0.id == o.sourceID }) {
                        taskSwipe(task) { card }
                    } else { card }
                }
            }
        }
    }

    private func taskSwipe<C: View>(_ task: TaskItem, @ViewBuilder content: @escaping () -> C) -> some View {
        SwipeTaskRow(id: task.id, revealed: $revealed, leading: [
            TaskShortcut(title: "完成", symbol: "checkmark", color: V4.brandInk) { check(store.occ(for: task)) },
            TaskShortcut(title: "安排", symbol: "calendar") { router.sheet = .scheduleTask(task) }
        ], trailing: [
            TaskShortcut(title: "移动", symbol: "folder") { router.sheet = .moveTasks([task.id]) },
            TaskShortcut(title: "删除", symbol: "trash", color: .red) {
                if store.deleteTask(task) { router.say("已删除，可撤销", store: store) }
                else { router.say("此事项含关联记录，已保留", store: store, undoable: false) }
            }
        ], content: content)
    }

    /// 一个可收起的时段：胶囊标题 + 卡片
    private func section<C: View>(id: String, title: String, symbol: String, fill: Color, count: Int, @ViewBuilder content: () -> C) -> some View {
        let open = !shut.contains(id)
        let body = content()
        return VStack(alignment: .leading, spacing: V4.cardSpacing) {
            TimePill(symbol: symbol, title: title, count: count, fill: fill, open: open) {
                if open { shut.insert(id) } else { shut.remove(id) }
            }
            .accessibilityIdentifier("fold.\(id)")
            Collapsible(open: open) { VStack(spacing: V4.cardSpacing) { body } }
        }
    }

    private enum Row: Identifiable {
        case occ(Occ)
        case free(Int, Int)
        var id: String {
            switch self {
            case .occ(let o): o.id
            case .free(let a, _): "free\(a)"
            }
        }
        var start: Int {
            switch self {
            case .occ(let o): o.start
            case .free(let a, _): a
            }
        }
    }

    private func rows(_ its: [Occ], _ fr: [(Int, Int)]) -> [Row] {
        (its.map { Row.occ($0) } + fr.map { Row.free($0.0, $0.1) }).sorted { $0.start < $1.start }
    }

    private func currentSubtitle(_ o: Occ, nowMin: Int) -> String {
        if let outcome = store.goal(o.goalID)?.activeStage?.weeklyOutcome, !outcome.isEmpty { return outcome }
        return "进行中 · 还剩 " + Cal.dur(o.end - nowMin)
    }

    private func subtitle(_ o: Occ) -> (String, String?) {
        if let by = o.trimmedBy { return ("", "被\(by)占了 \(Cal.dur(o.lostMinutes))") }
        if let collision = o.conflictWith { return ("", "和\(collision)重叠") }
        if o.kind == .task, let task = store.data.tasks.first(where: { $0.id == o.sourceID }),
           let deadline = task.deadline { return ("", store.deadlineText(deadline).text) }
        return ("", nil)
    }

    private func doneSubtitle(_ o: Occ) -> String {
        store.completion(o.key)?.minutes.map { "实际 " + Cal.dur($0) } ?? "实际未记录"
    }

    private func check(_ o: Occ) {
        router.toggleCompletion(o, store: store)
    }

    private var practiceCard: some View {
        VStack(spacing: 0) {
            if let goal = store.practiceGoal {
                practice(goal)
            }
            if !store.data.direction.text.isEmpty && (showRules || store.practiceGoal == nil) {
                directionRow
            }
        }
        .modifier(V8CardMod(radius: 18))
    }

    private func practice(_ g: Goal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { showRules.toggle() } label: {
                HStack(spacing: 10) {
                    Glyph(emoji: g.emoji, tint: V4.brandSoft, size: V4.taskGlyph)
                    Text("今日精进 · \(g.practiceTheme)").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(V4.ink).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(V4.t2)
                        .rotationEffect(.degrees(showRules ? 0 : -90))
                }
                .padding(.horizontal, 11).frame(minHeight: V4.touchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("practice.rules")
            Collapsible(open: showRules) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(g.practiceRules.enumerated()), id: \.offset) { i, r in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.brandInk).frame(width: 14)
                            Text(r).font(.system(size: 14)).foregroundStyle(V4.ink)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 12)
            }
        }
    }
}

/// 第一次打开：三步开始，或先看示例
struct EmptyStart: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("先把你的一周搭起来").font(V4Font.h1).foregroundStyle(V4.ink).padding(.top, 12)
            Text("数据只存在这台手机上。").font(V4Font.meta).foregroundStyle(V4.t2)
            Group16 {
                Button { router.sheet = .template } label: { ListRow(title: "1  设好正常的一周", subtitle: "上班、上课、吃饭睡觉这些固定时间") }.buttonStyle(.plain)
                Divider()
                Button { router.sheet = .editGoal(Goal(title: "")) } label: { ListRow(title: "2  加一个目标", subtitle: "分阶段，再给它绑每周的时间") }.buttonStyle(.plain)
                Divider()
                Button { router.sheet = .task(TaskItem(title: "", list: .inbox)) } label: { ListRow(title: "3  记下要做的事", subtitle: "可以写截止日期") }.buttonStyle(.plain)
            }
            PillButton(title: "先载入示例看看", kind: .secondary) {
                store.loadSample()
                router.say("已载入示例数据，可在设置里清空", store: store, undoable: false)
            }
        }
    }
}
