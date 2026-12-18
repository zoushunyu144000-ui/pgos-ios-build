import SwiftUI

// Build 36：习惯和目标的结果。
// 目标分三层：月（阶段）→ 周（这周要交的 2–3 个结果）→ 日（要每天交结果的目标，今天交了什么）。
// 习惯和目标分开：只问「今天做到没有」，可以有固定时间，也可以是一整天坚持的。

// MARK: 习惯编辑

struct HabitEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var h: Habit
    @State private var timed: Bool
    @State private var start: Int
    @State private var end: Int
    @State private var askDelete = false

    init(habit: Habit) {
        _h = State(initialValue: habit)
        _timed = State(initialValue: habit.isTimed)
        _start = State(initialValue: habit.start ?? 7 * 60)
        _end = State(initialValue: habit.end ?? 7 * 60 + 30)
    }

    private var isExisting: Bool { store.habit(h.id) != nil }
    private var canSave: Bool { !h.title.trimmingCharacters(in: .whitespaces).isEmpty && !h.days.isEmpty && (!timed || end > start) }

    /// 新建时可以一点就填好的几个常见习惯
    private static let presets: [(String, String)] = [
        ("早起", "🌅"), ("运动", "🏃"), ("读书", "📖"), ("喝够水", "💧"), ("不喝饮料", "🚫"), ("冥想", "🧘"),
    ]

    var body: some View {
        SheetFrame(title: isExisting ? "修改习惯" : "新习惯", trailing: ("保存", save, canSave)) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        EmojiField(emoji: $h.emoji)
                        TextField("每天要做到的事，例如 早起", text: $h.title).font(.system(size: 17))
                            .accessibilityIdentifier("habit.title")
                    }
                    if !isExisting && h.title.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(Self.presets, id: \.0) { p in
                                    Button {
                                        Feel.play(.select)
                                        h.title = p.0
                                        h.emoji = p.1
                                        if p.0 == "早起" { timed = true; start = 7 * 60; end = 7 * 60 + 15 }
                                    } label: {
                                        HStack(spacing: 4) { Text(p.1); Text(p.0) }
                                            .font(.system(size: 14)).foregroundStyle(V4.ink)
                                            .padding(.horizontal, 12).frame(height: 32)
                                            .background(V4.soft, in: Capsule())
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                } footer: {
                    Text("习惯只看每天做到没有，打个勾就行。要交成果的，建成目标。")
                }.v4Row()

                Section("每周哪几天") {
                    DayPicker(days: $h.days)
                    HStack {
                        Button("每天") { h.days = Array(0...6) }
                        Spacer()
                        Button("工作日") { h.days = [0, 1, 2, 3, 4] }
                        Spacer()
                        Button("周末") { h.days = [5, 6] }
                    }
                    .buttonStyle(.borderless).font(.system(size: 14))
                }.v4Row()

                Section {
                    Toggle("有固定时间", isOn: $timed.animation(Anim.smooth))
                        .accessibilityIdentifier("habit.timed")
                    if timed {
                        DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                        DatePicker("结束", selection: minuteBinding($end), displayedComponents: .hourAndMinute)
                        if end <= start { Text("结束要晚于开始").font(V4Font.meta).foregroundStyle(V4.warn) }
                    }
                } footer: {
                    Text(timed ? "今天页会按时间排在前面。" : "一整天坚持的，比如不喝饮料，晚上打勾就行。")
                }.v4Row()

                Section("颜色") {
                    ColorDots(selection: Binding(get: { h.color }, set: { h.color = $0 ?? 2 }), fallback: Palette.choice(2))
                }.v4Row()

                if isExisting {
                    Section {
                        Button("删除这个习惯", role: .destructive) { askDelete = true }
                    }.v4Row()
                }
            }
            .confirmationDialog("删除「\(h.title)」和它的打卡记录？可以撤销。", isPresented: $askDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    store.deleteHabit(h)
                    dismiss()
                    router.say("已删除习惯", store: store)
                }
            }
        }
    }

    private func save() {
        var x = h
        x.start = timed ? start : nil
        x.end = timed ? end : nil
        let existed = isExisting
        store.saveHabit(x)
        Feel.play(.add)
        dismiss()
        router.say(existed ? "习惯已保存" : "习惯建好了，在今天页打勾", store: store)
    }
}

// MARK: 计划 › 目标 下面的习惯列表

struct HabitsSection: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let today = Cal.key(store.now)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CapTitle(text: "习惯")
                Spacer()
                Button {
                    router.sheet = .habit(Habit(title: ""))
                } label: {
                    Label("加习惯", systemImage: "plus").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(V4.brandInk)
                        .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("habits.add")
            }
            if store.habits.isEmpty {
                Text("每天要做到的小事放这里，比如早起、运动、不喝饮料。").font(V4Font.meta).foregroundStyle(V4.t2)
                    .padding(.horizontal, 4)
            } else {
                Group16 {
                    ForEach(Array(store.habits.enumerated()), id: \.element.id) { i, h in
                        if i > 0 { Divider() }
                        Button { router.sheet = .habit(h) } label: {
                            HStack(spacing: 11) {
                                Glyph(emoji: h.emoji, tint: Palette.choice(h.color).tintColor(), size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.title).font(.system(size: 15.5)).foregroundStyle(V4.ink).lineLimit(1)
                                    Text(habitSchedule(h)).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                let s = h.streak(today: today)
                                if s > 0 {
                                    Text("连续 \(s) 天").font(.system(size: 13, weight: .medium)).monospacedDigit()
                                        .foregroundStyle(Palette.choice(h.color).inkColor())
                                }
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t3)
                            }
                            .frame(minHeight: 54).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("habits.row.\(h.title)")
                    }
                }
            }
        }
    }
}

/// 「每天 · 7:00–7:15」「工作日 · 全天」
func habitSchedule(_ h: Habit) -> String {
    let when = h.isTimed ? "\(Cal.hm(h.start ?? 0))–\(Cal.hm(h.end ?? 0))" : "全天"
    return Cal.daysText(h.days) + " · " + when
}

// MARK: 今天页：习惯打卡 + 今天的结果

struct TodayChecks: View {
    var date: Date
    @Environment(AppStore.self) private var store
    @State private var writing: Goal?
    @State private var text = ""

    var body: some View {
        let k = Cal.key(date)
        let habits = store.habitsDue(on: k)
        let goals = store.dailyResultGoals
        if !habits.isEmpty || !goals.isEmpty {
            let done = habits.filter { $0.done(on: k) }.count
            VStack(alignment: .leading, spacing: 12) {
                if !habits.isEmpty {
                    HStack {
                        Text("习惯").font(V4Font.cap).foregroundStyle(V4.t2)
                        Spacer()
                        Text(done == habits.count ? "都做到了" : "\(done)/\(habits.count)")
                            .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                            .foregroundStyle(done == habits.count ? V4.brandInk : V4.t3)
                            .contentTransition(.numericText())
                    }
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 6) {
                            ForEach(habits) { h in HabitDot(habit: h, day: k) }
                        }
                        .padding(.horizontal, 2)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                }
                if !habits.isEmpty && !goals.isEmpty { Divider() }
                ForEach(goals) { g in
                    let r = store.dayResult(g, day: k)
                    Button {
                        text = r ?? ""
                        writing = g
                    } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().fill(r == nil ? V4.soft : Palette.goal(g.color).dotColor()).frame(width: 22, height: 22)
                                if r != nil {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.title).font(.system(size: 15)).foregroundStyle(V4.ink).lineLimit(1)
                                Text(r ?? "今天的结果还没交").font(V4Font.meta).foregroundStyle(r == nil ? V4.t3 : V4.t2).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if r == nil {
                                Text("交一个").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(V4.brandInk)
                            }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today.result.\(g.title)")
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
            .accessibilityIdentifier("today.checks")
            .alert("今天交了什么结果？", isPresented: Binding(get: { writing != nil }, set: { if !$0 { writing = nil } })) {
                TextField("一句话，例如 写完第 3 节", text: $text)
                Button("记下") {
                    if let g = writing {
                        let had = store.dayResult(g, day: k) != nil
                        withAnimation(Anim.smooth) { store.setDayResult(g.id, day: k, text) }
                        let now = store.dayResult(g, day: k) != nil
                        if now && !had { Feel.play(.done) } else if !now && had { Feel.play(.remove) }
                    }
                    writing = nil
                }
                Button("取消", role: .cancel) { writing = nil }
            } message: {
                Text(writing?.title ?? "")
            }
        }
    }
}

/// 一个习惯：圆圈点一下就打勾，下面写名字和连续几天
struct HabitDot: View {
    var habit: Habit
    var day: String
    @Environment(AppStore.self) private var store
    @State private var bump = false

    var body: some View {
        let done = habit.done(on: day)
        let p = Palette.choice(habit.color)
        let streak = habit.streak(today: day)
        Button {
            Feel.play(done ? .remove : .done)
            withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) {
                store.toggleHabit(habit.id, day: day)
                bump.toggle()
            }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(done ? p.dotColor() : p.tintColor())
                    Circle().strokeBorder(done ? Color.clear : p.dotColor().opacity(0.35), lineWidth: 1.5)
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                    } else if let img = Emoji3D.image(habit.emoji) {
                        Image(uiImage: img).resizable().interpolation(.high).scaledToFit().frame(width: 28, height: 28)
                    } else {
                        Text(habit.emoji).font(.system(size: 22))
                    }
                }
                .frame(width: 50, height: 50)
                .phaseAnimator([false, true], trigger: bump) { v, up in v.scaleEffect(up ? 1.12 : 1) }
                Text(habit.title).font(.system(size: 12, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
                Text(streak >= 2 ? "连续\(streak)天" : habit.isTimed ? Cal.hm(habit.start ?? 0) : "全天")
                    .font(.system(size: 10.5)).monospacedDigit()
                    .foregroundStyle(streak >= 2 ? p.inkColor() : V4.t3)
                    .contentTransition(.numericText())
            }
            .frame(width: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(habit.title + (done ? "，今天做到了" : "，还没做"))
        .accessibilityIdentifier("habit.dot.\(habit.title)")
    }
}

// MARK: 目标详情：这周要交的结果 + 每天的结果

struct GoalResultsCards: View {
    var goal: Goal
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var newResult = ""
    @FocusState private var typing: Bool

    var body: some View {
        let p = Palette.goal(goal.color)
        let items = store.weekResults(goal)
        let active = goal.status == .active
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("这周要交的结果").font(V4Font.cap).foregroundStyle(V4.t2)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.filter(\.done).count)/\(items.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(V4.t2).contentTransition(.numericText())
                }
            }
            ForEach(items) { s in
                HStack(spacing: 10) {
                    Button {
                        Feel.play(s.done ? .remove : .done)
                        withAnimation(Anim.smooth) { store.toggleWeekResult(goal.id, s.id) }
                    } label: {
                        Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 21)).foregroundStyle(s.done ? p.dotColor() : V4.t3)
                            .frame(width: 30, height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(s.title + (s.done ? "，交了" : "，还没交"))
                    .accessibilityIdentifier("goal.result.\(s.title)")
                    Text(s.title).font(.system(size: 15)).foregroundStyle(s.done ? V4.t2 : V4.ink)
                        .strikethrough(s.done, color: V4.t3)
                    Spacer(minLength: 0)
                }
                .contextMenu {
                    if active {
                        Button("删掉", role: .destructive) { store.removeWeekResult(goal, s.id) }
                    }
                }
            }
            if active && items.count < 3 {
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.t3).frame(width: 30)
                    TextField(items.isEmpty ? "这周要交出什么？最多 3 个" : "再加一个", text: $newResult)
                        .font(.system(size: 15)).focused($typing).submitLabel(.done)
                        .onSubmit(add)
                        .accessibilityIdentifier("goal.resultField")
                    if !newResult.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("加上", action: add).font(.system(size: 14, weight: .semibold))
                            .accessibilityIdentifier("goal.resultAdd")
                    }
                }
                .frame(minHeight: 40)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
        .accessibilityIdentifier("goal.weekResults")

        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { goal.dailyResult == true }, set: { on in
                Feel.play(.select)
                store.setDailyResult(goal, on)
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每天交一个结果").font(.system(size: 15)).foregroundStyle(V4.ink)
                    Text("不看花了多久，只看今天有没有产出").font(V4Font.meta).foregroundStyle(V4.t2)
                }
            }
            .tint(p.dotColor())
            .disabled(!active)
            .accessibilityIdentifier("goal.dailyResult")
            if goal.dailyResult == true {
                // 最近 7 天：交了的那天是实心点
                let last = (0..<7).map { Cal.add(Cal.cal.startOfDay(for: store.now), days: $0 - 6) }
                HStack(spacing: 0) {
                    ForEach(last, id: \.self) { d in
                        let has = store.dayResult(goal, day: Cal.key(d)) != nil
                        VStack(spacing: 4) {
                            Circle().fill(has ? p.dotColor() : V4.soft).frame(width: 14, height: 14)
                            Text(Cal.dayNames[Cal.weekday(d)]).font(.system(size: 10.5)).foregroundStyle(V4.t3)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let r = store.dayResult(goal, day: Cal.key(store.now)) {
                    Label(r, systemImage: "checkmark").font(.system(size: 14)).foregroundStyle(V4.ink).lineLimit(2)
                } else {
                    Text("今天的结果在今天页交。").font(V4Font.meta).foregroundStyle(V4.t3)
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
    }

    private func add() {
        let t = newResult.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { typing = false; return }
        withAnimation(Anim.smooth) { store.addWeekResult(goal, t) }
        Feel.play(.add)
        newResult = ""
        if store.weekResults(store.goal(goal.id) ?? goal).count >= 3 { typing = false }
    }
}

// MARK: 回顾：习惯格子 + 目标进度

struct HabitReview: View {
    var days: [Date]
    @Environment(AppStore.self) private var store

    var body: some View {
        let today = Cal.key(store.now)
        let keys = days.map { Cal.key($0) }
        let habits = store.habits.filter { h in keys.contains { h.due(on: $0) && $0 <= today } }
        if !habits.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                CapTitle(text: "习惯")
                ForEach(habits) { h in
                    let p = Palette.choice(h.color)
                    let due = keys.filter { h.due(on: $0) && $0 <= today }
                    let done = due.filter { h.done(on: $0) }.count
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text(h.emoji).font(.system(size: 14))
                            Text(h.title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
                            Spacer(minLength: 6)
                            Text("\(done)/\(due.count) 天").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(V4.ink)
                            let s = h.streak(today: today)
                            if s >= 2 {
                                Text("连续\(s)").font(.system(size: 12)).monospacedDigit().foregroundStyle(p.inkColor())
                            }
                        }
                        HStack(spacing: days.count > 7 ? 2 : 5) {
                            ForEach(keys, id: \.self) { k in
                                let isDue = h.due(on: k)
                                let isDone = h.done(on: k)
                                RoundedRectangle(cornerRadius: days.count > 7 ? 2.5 : 6, style: .continuous)
                                    .fill(isDone ? p.dotColor() : (isDue && k <= today) ? V4.soft : V4.soft.opacity(0.35))
                                    .overlay {
                                        if k == today {
                                            RoundedRectangle(cornerRadius: days.count > 7 ? 2.5 : 6, style: .continuous)
                                                .strokeBorder(V4.ink.opacity(0.5), lineWidth: 1)
                                        }
                                    }
                                    .frame(height: days.count > 7 ? 14 : 26)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        if days.count <= 7 {
                            HStack(spacing: 5) {
                                ForEach(0..<7, id: \.self) { i in
                                    Text(Cal.dayNames[i]).font(.system(size: 10.5)).foregroundStyle(V4.t3).frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(h.title)，做到 \(done) 天，共 \(due.count) 天")
                }
            }
            .padding(14).v4Card(16)
            .accessibilityIdentifier("review.habits")
        }
    }
}

/// 目标的结果进度：这段时间的本周结果交了几个、每天的结果交了几天
struct GoalResultsReview: View {
    var days: [Date]
    @Environment(AppStore.self) private var store

    private struct Row: Identifiable {
        var id: UUID { goal.id }
        let goal: Goal
        let done: Int
        let total: Int
        let dDone: Int
        let dDays: Int
    }

    var body: some View {
        let keys = days.map { Cal.key($0) }
        let today = Cal.key(store.now)
        let weeks = Array(Set(days.map { store.weekKey($0) })).sorted()
        let rows: [Row] = store.activeGoals.compactMap { g in
            let results = weeks.flatMap { store.weekResults(g, week: $0) }
            let dailyDays = g.dailyResult == true ? keys.filter { $0 <= today && $0 >= (store.data.startedUsing.map { Cal.key($0) } ?? "") }.count : 0
            let dailyDone = keys.filter { g.dayResults?[$0] != nil }.count
            if results.isEmpty && dailyDays == 0 && dailyDone == 0 { return nil }
            return Row(goal: g, done: results.filter { $0.done }.count, total: results.count, dDone: dailyDone, dDays: dailyDays)
        }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                CapTitle(text: "目标的结果")
                ForEach(rows) { r in
                    let g = r.goal, done = r.done, total = r.total, dDone = r.dDone, dDays = r.dDays
                    let p = Palette.goal(g.color)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(g.title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
                        if total > 0 {
                            bar(label: "每周结果", value: done, total: total, color: p.dotColor())
                        }
                        if dDays > 0 || dDone > 0 {
                            bar(label: "每天结果", value: dDone, total: max(dDays, dDone), color: p.dotColor().opacity(0.75))
                        }
                    }
                }
            }
            .padding(14).v4Card(16)
            .accessibilityIdentifier("review.goalResults")
        }
    }

    private func bar(label: String, value: Int, total: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12)).foregroundStyle(V4.t2).frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(V4.soft)
                    Capsule().fill(color)
                        .frame(width: total > 0 ? max(8, geo.size.width * CGFloat(min(1, Double(value) / Double(total)))) : 0)
                        .opacity(value > 0 ? 1 : 0)
                }
            }
            .frame(height: 8)
            Text("\(value)/\(total)").font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(V4.ink)
                .frame(minWidth: 36, alignment: .trailing)
        }
        .animation(Anim.smooth, value: value)
    }
}
