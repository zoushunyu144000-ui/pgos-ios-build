import SwiftUI

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var dayOffset = 0
    @State private var showDone = false
    @State private var showAnytime = false
    @State private var showRules = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if store.data.isEmpty {
                        EmptyStart()
                    } else {
                        content
                    }
                }
                .padding(.horizontal, V4.pad)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var date: Date { Cal.add(Cal.cal.startOfDay(for: store.now), days: dayOffset) }
    private var isToday: Bool { dayOffset == 0 }

    // MARK: 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isToday ? "今天" : "周" + Cal.dayNames[Cal.weekday(date)]).font(V4Font.title).foregroundStyle(V4.ink)
                    Text(Cal.md(date) + " · 周" + Cal.dayNames[Cal.weekday(date)]).font(V4Font.meta).foregroundStyle(V4.t2)
                }
                Spacer()
                RoundButton(symbol: "gearshape", label: "设置") { router.sheet = .settings }
            }
            if !store.data.direction.text.isEmpty {
                Button { router.sheet = .direction } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "scope").font(.system(size: 12, weight: .medium))
                        Text("\(String(store.data.direction.year)) · \(store.data.direction.text)").lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t2)
                }
                .buttonStyle(.plain)
            }
            weekStrip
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
                .buttonStyle(.plain)
            }
        }
    }

    private var weekStrip: some View {
        let mon = Cal.monday(of: store.now)
        let today = Cal.key(store.now)
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = Cal.add(mon, days: i)
                let k = Cal.key(d)
                let sel = k == Cal.key(date)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        dayOffset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: d).day ?? 0
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(Cal.dayNames[i]).font(.system(size: 11.5, weight: .medium)).foregroundStyle(V4.t3)
                        Text("\(Cal.dayNumber(d))").font(.system(size: 15, weight: sel ? .semibold : .regular))
                            .foregroundStyle(sel ? Color.white : k == today ? V4.brandInk : V4.ink)
                            .frame(width: 32, height: 32)
                            .background(sel ? V4.ink : Color.clear, in: Circle())
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 内容

    @ViewBuilder private var content: some View {
        let r = store.day(date)
        let items = r.items
        let nowMin = Cal.minute(store.now)
        let key = Cal.key(date)
        let open = items.filter { !store.isDone($0.key) }
        let done = items.filter { $0.kind != .life && store.isDone($0.key) }
        let current = isToday ? open.first { $0.kind != .life && $0.start <= nowMin && nowMin < $0.end } : nil
        let gaps = Schedule.gaps(items, awake: store.awake, min: 30)
        let anytime = store.data.tasks.filter { $0.list == .next && $0.day == nil && $0.doneAt == nil }

        if let g = store.practiceGoal {
            practice(g)
        }
        if !r.issues.isEmpty {
            Button { router.sheet = .issues(key) } label: {
                HStack(spacing: 8) {
                    Circle().fill(V4.warnDot).frame(width: 7, height: 7)
                    Text("\(r.issues.count) 处安排需要你看一下").foregroundStyle(V4.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(V4.t3)
                }
                .font(.system(size: 14)).padding(.horizontal, 14).frame(height: 42).v4Card(14)
            }
            .buttonStyle(.plain)
        }

        let sections: [(String, Color, Int, Int)] = [("上午", V4.am, 0, 12 * 60), ("下午", V4.pm, 12 * 60, 18 * 60), ("晚上", V4.eve, 18 * 60, 24 * 60)]
        ForEach(sections, id: \.0) { s in
            let its = open.filter { $0.start >= s.2 && $0.start < s.3 }
            let fr = gaps.filter { $0.0 >= s.2 && $0.0 < s.3 && (!isToday || $0.1 > nowMin) }
            if !its.isEmpty || !fr.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionPill(title: s.0, fill: s.1)
                    ForEach(rows(its, fr), id: \.id) { row in
                        switch row {
                        case .occ(let o):
                            if o.kind == .life {
                                LifeRow(time: Cal.hm(o.start), title: o.title + (o.conflictWith.map { " · 被\($0)占用" } ?? ""))
                            } else if o.key == current?.key {
                                NowCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                                        subtitle: "\(Cal.hm(o.start))–\(Cal.hm(o.end)) · 还剩 \(Cal.dur(o.end - nowMin))",
                                        progress: Double(nowMin - o.start) / Double(max(1, o.minutes))) {
                                    store.startFocus(o)
                                    router.showFocus = true
                                }
                                .onTapGesture { router.sheet = .occ(o) }
                            } else {
                                TaskCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                                         subtitle: subtitle(o), done: false) { check(o) }
                                    .contentShape(Rectangle())
                                    .onTapGesture { router.sheet = .occ(o) }
                            }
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

        if !anytime.isEmpty {
            disclosure(title: "随时", count: anytime.count, open: $showAnytime, fill: V4.any) {
                ForEach(anytime) { t in
                    let o = store.occ(for: t)
                    TaskCard(emoji: t.emoji, tint: Palette.task.tintColor(), title: t.title,
                             subtitle: t.deadline.map { store.deadlineText($0).text } ?? (t.estimate.map { "约 \(Cal.dur($0))" } ?? "没排时间"),
                             done: false) { check(o) }
                        .contentShape(Rectangle())
                        .onTapGesture { router.sheet = .task(t) }
                }
            }
        }
        if !done.isEmpty {
            disclosure(title: "已完成", count: done.count, open: $showDone, fill: V4.any) {
                ForEach(done) { o in
                    TaskCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                             subtitle: doneSubtitle(o), done: true) {
                        store.uncomplete(o.key)
                        router.say("已取消完成", store: store)
                    }
                }
            }
        }
        if items.isEmpty && anytime.isEmpty {
            Text("这一天还没有安排。在「计划」里设好正常周，这里会自动出现。")
                .font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 20)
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

    private func subtitle(_ o: Occ) -> String {
        var s = "\(Cal.hm(o.start))–\(Cal.hm(o.end))"
        if let by = o.trimmedBy { s += " · 被\(by)占了 \(Cal.dur(o.lostMinutes))" }
        else if let c = o.conflictWith { s += " · 和\(c)重叠" }
        else if o.kind == .grow, let g = store.goal(o.goalID), let st = g.activeStage, st.weeklyTarget > 0 {
            s += " · 本周 \(store.outcomeCount(goal: g))/\(st.weeklyTarget)"
        } else if o.kind == .task, let t = store.data.tasks.first(where: { $0.id == o.sourceID }), let d = t.deadline {
            s += " · " + store.deadlineText(d).text
        } else {
            s += " · " + Cal.dur(o.minutes)
        }
        return s
    }

    private func doneSubtitle(_ o: Occ) -> String {
        guard let c = store.completion(o.key) else { return Cal.hm(o.start) }
        var s = c.minutes.map { "实际 \(Cal.dur($0))" } ?? "\(Cal.hm(o.start))–\(Cal.hm(o.end))"
        if c.countsForOutcome { s += " · 算本周成果" }
        return s
    }

    private func check(_ o: Occ) {
        if store.asksOutcome(o) {
            router.sheet = .finish(o)
        } else {
            store.complete(o, minutes: nil, countsForOutcome: false)
            router.say("完成了「\(o.title)」", store: store)
        }
    }

    private func practice(_ g: Goal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { showRules.toggle() } } label: {
                HStack(spacing: 8) {
                    Text(g.emoji).font(.system(size: 14))
                    Text("今日精进 · \(g.practiceTheme)").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.brandInk)
                    Spacer()
                    Image(systemName: showRules ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.brandInk)
                }
                .padding(.horizontal, 14).frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showRules {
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
        .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func disclosure<C: View>(title: String, count: Int, open: Binding<Bool>, fill: Color, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { open.wrappedValue.toggle() } } label: {
                HStack(spacing: 6) {
                    SectionPill(title: "\(title) \(count)", fill: fill)
                    Image(systemName: open.wrappedValue ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open.wrappedValue { content() }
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
