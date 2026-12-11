import SwiftUI

/// 一天的时间线：今天页和「这一天」半屏共用。
/// primary 为 true 时（今天页）显示专注条和「随时」；半屏只看这一天的安排。
struct DayTimeline: View {
    var date: Date
    var primary: Bool = true
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shut: Set<String> = []
    @State private var revealed: UUID?

    private var isToday: Bool { Cal.key(date) == Cal.key(store.now) }

    var body: some View {
        content
    }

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
        let any = primary ? anytime : []

        if primary, let f = store.data.focus, !router.showFocus {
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
}
