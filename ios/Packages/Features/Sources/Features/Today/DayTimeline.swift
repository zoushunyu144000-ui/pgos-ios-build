import SwiftUI

/// 一天的时间线：今天页和「这一天」半屏共用。
/// 一条竖线串起来：顶部一天概览条，下面每件事一样高（长事件不拉高，真实比例看概览条），空闲处可以直接加事；
/// primary 为 true 时（今天页）显示专注条和底部「随时做」；半屏只看这一天的安排。
struct DayTimeline: View {
    var date: Date
    var primary: Bool = true
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var revealed: UUID?

    private var isToday: Bool { Cal.key(date) == Cal.key(store.now) }

    var body: some View {
        content
    }

    /// 只把缺少有效时段的本人事项和截止事项放进「随时做」。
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
        let gaps = Schedule.gaps(items, awake: store.awake, min: 30).filter { !isToday || $0.1 > nowMin }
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

        if !items.isEmpty {
            DayStrip(segments: items.map { o in
                DayStrip.Segment(id: o.id, start: o.start, end: o.end,
                                 color: o.kind == .life ? V4.soft : store.palette(for: o).blockColor(),
                                 ink: store.palette(for: o).inkColor(),
                                 label: o.kind == .life ? "" : o.title)
            }, awake: store.awake, nowMin: isToday ? nowMin : nil,
                     title: primary ? "" : (isToday ? "今天一整天" : "这一天"),
                     trailing: freeRemaining > 0 ? (isToday ? "空闲还剩 " : "空闲 ") + Cal.dur(freeRemaining) : "排满了")
            .padding(.bottom, 6)
        }

        if !items.isEmpty || !gaps.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows(items, gaps), id: \.id) { row in
                    switch row {
                    case .occ(let o):
                        occRow(o, current: current, nowMin: nowMin, dayKey: key)
                    case .free(let a, let b):
                        let from = isToday ? max(a, Self.roundUp(nowMin)) : a
                        RailRow(time: Cal.hm(a), dot: .small) {
                            FreeRow(minutes: b - max(a, isToday ? nowMin : a)) {
                                router.sheet = .quickAdd(QuickSlot(day: key, start: min(from, b - 15), end: b))
                            }
                        }
                        .accessibilityIdentifier("today.free")
                    }
                }
            }
        }

        if !any.isEmpty {
            VStack(alignment: .leading, spacing: V4.cardSpacing) {
                HStack(spacing: 6) {
                    Text("随时做").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    Text("\(any.count) 件，有空就做").font(.caption).foregroundStyle(V4.t2)
                }
                .padding(.top, 14).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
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

        if items.isEmpty && any.isEmpty {
            Text("这一天还没有安排。在「计划」里设好正常周，这里会自动出现。")
                .font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 20)
        }
    }

    /// 空闲里加事：从现在往后取整到 15 分钟
    private static func roundUp(_ m: Int) -> Int { ((m + 14) / 15) * 15 }

    @ViewBuilder private func occRow(_ o: Occ, current: Occ?, nowMin: Int, dayKey: String) -> some View {
        if o.kind == .life {
            RailRow(time: Cal.hm(o.start), dot: .small) {
                LifeRow(title: o.title, warning: o.conflictWith.map { "被\($0)占了" }) {
                    router.sheet = .issues(dayKey)
                }
            }
        } else {
            let done = store.isDone(o.key)
            let active = o.key == current?.key
            let disposition = store.disposition(o.key, day: o.day, start: o.start)
            let detail = subtitle(o)
            let range = Cal.hm(o.start) + "–" + Cal.hm(o.end)
            let card = TaskCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                                subtitle: disposition?.status.title ?? (done ? range + " · " + doneSubtitle(o) : active ? currentSubtitle(o, nowMin: nowMin) : range),
                                done: done, accent: active || done || disposition != nil ? nil : detail.1.map { range + " · " + $0 },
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
            let swipeable = o.kind == .task && !done && disposition == nil
            let task = swipeable ? store.data.tasks.first(where: { $0.id == o.sourceID }) : nil
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(range).font(.caption).monospacedDigit()
                    if let task { taskSwipe(task) { card } } else { card }
                }
                .padding(.vertical, 4)
            } else {
                RailRow(time: Cal.hm(o.start), dot: .big(store.palette(for: o).blockColor()), highlight: active) {
                    Group {
                        if let task { taskSwipe(task) { card } } else { card }
                    }
                    .padding(.vertical, 4)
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
