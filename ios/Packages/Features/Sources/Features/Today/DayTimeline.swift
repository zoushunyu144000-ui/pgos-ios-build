import SwiftUI

/// 一天的时间线：今天页和「这一天」半屏共用。
/// 一条竖线串起来：顶部一天概览条，下面每件事一样高（长事件不拉高，真实比例看概览条），空闲处可以直接加事；
/// primary 为 true 时（今天页）显示专注条和底部「随时做」；半屏只看这一天的安排。
struct DayTimeline: View {
    var date: Date
    var primary: Bool = true
    /// Build 30：每分钟换一次，时间线跟着重算（没记录的时间、空闲从现在算起）
    var refresh: Date? = nil
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var revealed: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isToday: Bool { Cal.key(date) == Cal.key(store.now) }

    var body: some View {
        content
            // Build 27：加、删、完成、撤销时，行顺滑地让位，不再一下子跳
            .animation(Anim.calm(Anim.smooth, reduceMotion), value: store.motionTick)
    }

    /// 快到截止、还没定哪天做的事（3 天内或已过期）：今天页提醒一下，点一下放到今天
    private var dueSoon: [TaskItem] {
        let limit = Cal.key(Cal.add(store.now, days: 7))
        return store.data.tasks.filter { t in
            t.doneAt == nil && t.day == nil && t.personalListID == nil && (t.deadline.map { Cal.key($0) <= limit } ?? false)
        }
        .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
    }

    @ViewBuilder private var content: some View {
        let r = store.day(date)
        let items = r.items
        let nowMin = Cal.minute(store.now)
        let key = Cal.key(date)
        // Build 28：正在计时的那件一直算「进行中」，过了计划时间也不会被当成结束
        let focusKey: String? = store.data.focus.flatMap { f in f.day == key ? f.key : nil }
        let timing: Occ? = isToday ? focusKey.flatMap { k in items.first { $0.key == k } } : nil
        let scheduledNow: Occ? = isToday ? items.first { $0.kind != .life && !store.isDone($0.key) && store.disposition($0.key, day: key) == nil && $0.start <= nowMin && nowMin < $0.end } : nil
        let current: Occ? = timing ?? scheduledNow
        let isPast = key < Cal.key(store.now)
        // Build 29：过去了的时间不再显示「空闲」，改成没记录的那几段（点一下补上）和记下的时间
        // Build 30：今天的空闲从现在算起，不会和过去没记录的那段排在同一个时间点
        // Build 35：其他日历（谷歌、iCloud、Outlook……）的安排，灰色只读，空闲里扣掉它们
        let outside = CalendarSync.shared.outside(on: date)
        let gaps: [(Int, Int)] = Self.carve(isPast ? [] : Schedule.gaps(items, awake: store.awake, min: 30),
                                            outside.filter { !$0.allDay }.map { ($0.start, $0.end) }, min: 30)
            .filter { !isToday || $0.1 - nowMin >= 15 }
            .map { isToday ? (max($0.0, nowMin), $0.1) : $0 }
        let book = isPast || isToday ? store.book(date) : DayBook()
        let logs = store.logs(on: key)
        let freeRemaining = Schedule.gaps(items, awake: store.awake, min: 1).reduce(0) { total, gap in
            total + max(0, gap.1 - max(gap.0, isToday ? nowMin : 0))
        }
        let todo = store.dayList(key)
        let due = primary && isToday ? dueSoon : []
        // Build 26：「今天要做」放在接下来第一段空闲下面（放在最后一段时要滑到底才看得到）；没有空闲就放在时间线最上面
        let anchor = todo.isEmpty ? nil : gaps.first.map { "free\($0.0)" }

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
        if primary && isToday && store.data.focus == nil && store.data.doing != nil { DoingBar() }
        // Build 29：晚上 21:30 以后，今天还有没记的时间就提醒补记
        if primary && isToday && nowMin >= 21 * 60 + 30 && book.needsFill { FillPrompt(book: book, day: key) }

        if !items.isEmpty {
            DayStrip(segments: items.map { o in
                DayStrip.Segment(id: o.id, start: o.start, end: o.end,
                                 color: o.kind == .life && o.color == nil ? V4.soft : store.palette(for: o).blockColor(),
                                 ink: store.palette(for: o).inkColor(),
                                 label: o.kind == .life ? "" : o.title)
            }, awake: store.awake, nowMin: isToday ? nowMin : nil,
                     title: primary ? "" : (isToday ? "今天一整天" : "这一天"),
                     trailing: freeRemaining > 0 ? (isToday ? "空闲还剩 " : "空闲 ") + Cal.dur(freeRemaining) : "排满了")
            .padding(.bottom, 6)
        }

        if !items.isEmpty || !gaps.isEmpty || !logs.isEmpty || !book.gaps.isEmpty || !outside.isEmpty {
            if !todo.isEmpty && anchor == nil { dayListBlock(todo, gaps: gaps, nowMin: nowMin) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows(items, gaps, logs: logs, unlogged: book.gaps, outside: outside), id: \.id) { row in
                    rowView(row, current: current, nowMin: nowMin, key: key)
                    if row.id == anchor { dayListBlock(todo, gaps: gaps, nowMin: nowMin) }
                }
            }
        } else if !todo.isEmpty {
            dayListBlock(todo, gaps: gaps, nowMin: nowMin)
        }

        if !due.isEmpty {
            VStack(alignment: .leading, spacing: V4.cardSpacing) {
                HStack(spacing: 6) {
                    Text("快到截止").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    Text("还没定哪天做").font(.caption).foregroundStyle(V4.t2)
                }
                .padding(.top, 14).padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
                ForEach(due) { task in
                    let occurrence = store.occ(for: task)
                    HStack(spacing: 8) {
                        TaskCard(emoji: Icons.shown(task.emoji, task.title), tint: Palette.task.tintColor(), title: task.title,
                                 subtitle: task.estimate.map { "约 \(Cal.dur($0))" } ?? "",
                                 done: false, accent: task.deadline.map { store.deadlineText($0).text },
                                 onCheck: { check(occurrence) })
                        .onTapGesture { router.sheet = .occ(occurrence) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(task.title)
                        .accessibilityIdentifier("today.unscheduledTask")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { router.sheet = .occ(occurrence) }
                        .accessibilityAction(named: "完成") { check(occurrence) }
                        .accessibilityAction(named: "放到今天") { putToday(task) }
                        Button { putToday(task) } label: {
                            Text("放到今天").font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
                                .padding(.horizontal, 10).frame(height: 32)
                                .background(V4.brandSoft, in: Capsule())
                                .frame(minHeight: V4.touchTarget)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("today.putToday")
                    }
                }
            }
        }

        if items.isEmpty && todo.isEmpty && due.isEmpty {
            Text("这一天还没有安排。在「计划」里设好正常周，这里会自动出现。")
                .font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 20)
        }
    }

    private func putToday(_ task: TaskItem) {
        withAnimation(Anim.smooth) { _ = store.putOnDay([task.id]) }
        router.say("已放到今天要做", store: store)
    }

    @ViewBuilder private func rowView(_ row: Row, current: Occ?, nowMin: Int, key: String) -> some View {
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
                    case .log(let l):
                        RailRow(time: Cal.hm(l.start), dot: .big(store.category(l.categoryID)?.palette.blockColor() ?? V4.soft)) {
                            LogRow(log: l) { router.sheet = .log(l) }.padding(.vertical, 4)
                        }
                    case .unlogged(let a, let b):
                        RailRow(time: Cal.hm(a), dot: .small) {
                            UnloggedRow(start: a, end: b) { router.sheet = .gap(key, a, b) }.padding(.vertical, 4)
                        }
                    case .outside(let e):
                        RailRow(time: e.allDay ? "全天" : Cal.hm(e.start), dot: .small) {
                            OutsideRow(event: e).padding(.vertical, 3)
                        }
                    }
    }

    /// 今天要做：没有具体时间，按顺序一件件做；拖动换顺序，完成键在右边
    @ViewBuilder private func dayListBlock(_ todo: [TaskItem], gaps: [(Int, Int)], nowMin: Int) -> some View {
        let open = todo.filter { !store.isDone(store.occ(for: $0).key) }
        let need = open.reduce(0) { $0 + ($1.estimate ?? 0) }
        let free = gaps.reduce(0) { $0 + max(0, $1.1 - max($1.0, isToday ? nowMin : 0)) }
        VStack(alignment: .leading, spacing: V4.cardSpacing) {
            HStack(spacing: 6) {
                Text(isToday ? "今天要做" : "这天要做").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                Text(open.isEmpty ? "都做完了" : "还有 \(open.count) 件" + (need > 0 ? "，约 \(Cal.dur(need))" : ""))
                    .font(.caption).foregroundStyle(need > free && free > 0 ? V4.warn : V4.t2)
                Spacer()
                Button { addToDay() } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(V4.brandInk)
                        .frame(width: 28, height: 28).background(V4.brandSoft, in: Circle())
                        .frame(width: V4.touchTarget, height: V4.touchTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("加一件到今天要做")
                .accessibilityIdentifier("today.list.add")
            }
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
            ReorderableStack(items: todo, move: { id, target, after in
                store.placeTask(id, relativeTo: target, after: after)
            }) { task, allowsActivation in
                let occurrence = store.occ(for: task)
                let done = store.isDone(occurrence.key)
                let n = (open.firstIndex(where: { $0.id == task.id }) ?? -1) + 1
                let card = TaskCard(emoji: Icons.shown(task.emoji, task.title), tint: Palette.task.tintColor(), title: task.title,
                                    subtitle: done ? "做完了" : (n == 1 ? "先做这件" : "第 \(n) 件") + (task.estimate.map { " · 约 \(Cal.dur($0))" } ?? ""),
                                    done: done, accent: done ? nil : task.deadline.map { store.deadlineText($0).text },
                                    onCheck: { check(occurrence) },
                                    steps: stepsInfo(occurrence), stepsOpen: stepsUI.open.contains(occurrence.key),
                                    onSteps: { withAnimation(Anim.smooth) { stepsUI.toggle(occurrence.key) } },
                                    stepsContent: AnyView(StepsChecklist(occ: occurrence)))
                    .onTapGesture { if allowsActivation() { router.sheet = .occ(occurrence) } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(task.title)
                    .accessibilityIdentifier("today.listTask")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { router.sheet = .occ(occurrence) }
                    .accessibilityAction(named: "完成") { check(occurrence) }
                    .accessibilityAction(named: "放回收集箱") { store.backToInbox(task.id) }
                if done {
                    card
                } else {
                    SwipeTaskRow(id: task.id, revealed: $revealed, leading: [
                        TaskShortcut(title: "完成", symbol: "checkmark", color: V4.brandInk) { check(occurrence) },
                        TaskShortcut(title: "定时间", symbol: "calendar") { router.sheet = .scheduleTask(task) }
                    ], trailing: [
                        TaskShortcut(title: "放回收集箱", symbol: "tray") {
                            store.backToInbox(task.id)
                            router.say("已放回收集箱", store: store)
                        },
                        TaskShortcut(title: "删除", symbol: "trash", color: .red) {
                            if store.deleteTask(task) { router.say("已删除，可撤销", store: store) }
                            else { router.say("此事项含关联记录，已保留", store: store, undoable: false) }
                        }
                    ]) { card }
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 18)
        .accessibilityIdentifier("today.list")
    }

    private func addToDay() {
        var t = TaskItem(title: "", list: .next)
        t.day = Cal.key(date)
        router.sheet = .task(t)
    }

    /// 从空闲段里扣掉别的日历占的时间，剩下的太短就不要
    static func carve(_ gaps: [(Int, Int)], _ busy: [(Int, Int)], min: Int) -> [(Int, Int)] {
        guard !busy.isEmpty else { return gaps }
        var out: [(Int, Int)] = []
        for g in gaps {
            var pieces = [g]
            for b in busy {
                pieces = pieces.flatMap { p -> [(Int, Int)] in
                    guard b.0 < p.1 && b.1 > p.0 else { return [p] }
                    return [(p.0, b.0), (b.1, p.1)].filter { $0.1 > $0.0 }
                }
            }
            out += pieces.filter { $0.1 - $0.0 >= min }
        }
        return out
    }

    /// 空闲里加事：从现在往后取整到 15 分钟
    private static func roundUp(_ m: Int) -> Int { ((m + 14) / 15) * 15 }

    @ViewBuilder private func occRow(_ o: Occ, current: Occ?, nowMin: Int, dayKey: String) -> some View {
        // Build 35：带流程的生活必需（起床、睡前）显示成卡片，能一步步打勾
        if o.kind == .life && store.steps(of: o).isEmpty {
            RailRow(time: Cal.hm(o.start), dot: .small) {
                LifeRow(title: o.title, warning: o.conflictWith.map { "被\($0)占了" }) {
                    // Build 35：点吃饭这类直接打开，能改这次时间、跳过、编辑
                    router.sheet = o.conflictWith == nil ? .occ(o) : .issues(dayKey)
                }
                .accessibilityIdentifier("today.life")
            }
        } else {
            let done = store.isDone(o.key)
            let active = o.key == current?.key
            let disposition = store.disposition(o.key, day: o.day, start: o.start)
            let detail = subtitle(o)
            let range = Cal.hm(o.start) + "–" + Cal.hm(o.end)
            let card = TaskCard(emoji: o.emoji, tint: store.palette(for: o).tintColor(), title: o.title,
                                subtitle: disposition?.status.title ?? (done ? doneLine(o, range: range) : active ? currentSubtitle(o, nowMin: nowMin) : range),
                                done: done, accent: active || done || disposition != nil ? nil : detail.1.map { range + " · " + $0 },
                                progress: active ? min(1, Double(nowMin - o.start) / Double(max(1, o.minutes))) : nil,
                                onFocus: active ? {
                                    // 已经在计这一件：只回到计时，不重新开始
                                    if store.data.focus?.key != o.key { store.startFocus(o) }
                                    router.showFocus = true
                                } : nil,
                                timing: store.data.focus?.key == o.key,
                                onCheck: disposition == nil ? { check(o) } : nil,
                                steps: stepsInfo(o), stepsOpen: stepsUI.open.contains(o.key),
                                onSteps: { withAnimation(Anim.smooth) { stepsUI.toggle(o.key) } },
                                stepsContent: AnyView(StepsChecklist(occ: o)))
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
        case log(TimeLog)
        case unlogged(Int, Int)
        case outside(OutsideEvent)
        var id: String {
            switch self {
            case .outside(let e): "out" + e.id
            case .occ(let o): o.id
            case .free(let a, _): "free\(a)"
            case .log(let l): "log" + l.id.uuidString
            case .unlogged(let a, _): "unlogged\(a)"
            }
        }
        var start: Int {
            switch self {
            case .occ(let o): o.start
            case .free(let a, _), .unlogged(let a, _): a
            case .log(let l): l.start
            case .outside(let e): e.allDay ? -1 : e.start
            }
        }
        /// 同一时间：没记录的排在空闲前面
        var order: Int {
            switch self {
            case .unlogged: 0
            case .occ, .log, .outside: 1
            case .free: 2
            }
        }
    }

    private func rows(_ its: [Occ], _ fr: [(Int, Int)], logs: [TimeLog] = [], unlogged: [(Int, Int)] = [], outside: [OutsideEvent] = []) -> [Row] {
        let all: [Row] = its.map { Row.occ($0) } + fr.map { Row.free($0.0, $0.1) }
            + logs.map { Row.log($0) } + unlogged.map { Row.unlogged($0.0, $0.1) } + outside.map { Row.outside($0) }
        return all.sorted { $0.start != $1.start ? $0.start < $1.start : $0.order < $1.order }
    }

    private func currentSubtitle(_ o: Occ, nowMin: Int) -> String {
        if let f = store.data.focus, f.key == o.key {
            let over = nowMin - (f.plannedStart + f.plannedMinutes)
            return over > 0 ? "计时中 · 超时 " + Cal.dur(over) : "计时中 · 还剩 " + Cal.dur(max(1, -over))
        }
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

    /// Build 30：记了实际时间的显示实际几点到几点
    private func doneLine(_ o: Occ, range: String) -> String {
        if let r = store.actualRange(o.key) { return "实际 \(Cal.hm(r.0))–\(Cal.hm(r.1))" }
        return range + " · " + doneSubtitle(o)
    }

    private func doneSubtitle(_ o: Occ) -> String {
        store.completion(o.key)?.minutes.map { "实际 " + Cal.dur($0) } ?? "实际未记录"
    }

    private var stepsUI: StepsUI { .shared }

    private func stepsInfo(_ o: Occ) -> (done: Int, total: Int)? {
        let s = store.steps(of: o)
        return s.isEmpty ? nil : (s.filter(\.done).count, s.count)
    }

    private func check(_ o: Occ) {
        router.toggleCompletion(o, store: store)
    }
}
