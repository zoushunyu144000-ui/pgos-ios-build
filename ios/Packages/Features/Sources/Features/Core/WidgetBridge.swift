import Foundation
import WidgetShared

/// Build 33：把今天的安排交给桌面小组件，把小组件上点的操作接回来，计时时开锁屏实时卡片。
@MainActor
enum WidgetBridge {
    private static var last: WidgetSnapshot?

    /// 存盘后、回到 App、换了一天时调用。数据没变就不打扰小组件。
    static func publish(_ store: AppStore) {
        var s = snapshot(store)
        if var old = last {
            old.generatedAt = s.generatedAt
            if old == s { syncLive(store); return }
        }
        last = s
        s.generatedAt = store.now
        SharedStore.write(s)
        WidgetReload.all()
        syncLive(store)
    }

    static func snapshot(_ store: AppStore) -> WidgetSnapshot {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        let key = Cal.key(today)
        let items = store.day(today).items
            .filter { $0.kind != .life }
            .sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
            .map { item($0, store, timed: true) }
        let todo = store.dayList(key).map { item(store.occ(for: $0), store, timed: false) }
        let week = store.week(offset: 0).map { d in
            WDay(key: Cal.key(d.date), weekday: Cal.dayNames[Cal.weekday(d.date)], number: Cal.dayNumber(d.date),
                 isToday: Cal.cal.isDate(d.date, inSameDayAs: now),
                 blocks: d.items.filter { $0.kind != .life }.map { o in
                     WBlock(start: o.start, end: o.end, dot: store.palette(for: o).dot, title: o.title, soft: o.kind == .fixed)
                 })
        }
        return WidgetSnapshot(generatedAt: now, day: key, weekday: Cal.dayNames[Cal.weekday(today)],
                              dayNumber: Cal.dayNumber(today), month: Cal.cal.component(.month, from: today),
                              items: items, todo: todo, running: running(store), doing: store.data.doing?.title,
                              awakeStart: store.data.awakeStart, awakeEnd: store.data.awakeEnd, week: week)
    }

    private static func item(_ o: Occ, _ store: AppStore, timed: Bool) -> WItem {
        let steps = store.steps(of: o)
        let stepsText = steps.isEmpty ? nil : "\(steps.filter(\.done).count)/\(steps.count)"
        return WItem(id: o.id, key: o.key, day: o.day, title: o.title, emoji: o.emoji,
                     start: timed ? o.start : nil, end: timed ? o.end : nil, kind: o.kind.rawValue,
                     dot: store.palette(for: o).dot, done: store.isDone(o.key), steps: stepsText,
                     checkable: o.kind != .fixed && o.kind != .life)
    }

    private static func running(_ store: AppStore) -> WRunning? {
        guard let f = store.data.focus else { return nil }
        let elapsed = store.focusElapsed(at: store.now)
        let start = store.now.addingTimeInterval(-Double(elapsed))
        return WRunning(key: f.key, title: f.title, emoji: f.emoji, effectiveStart: start,
                        plannedEnd: start.addingTimeInterval(Double(max(1, f.plannedMinutes) * 60)),
                        pausedSeconds: f.pausedAt != nil ? elapsed : nil)
    }

    /// 计时中：锁屏和灵动岛显示这一件；没在计时：关掉
    private static func syncLive(_ store: AppStore) {
        guard !store.ephemeral else { return }
        guard let r = running(store) else {
            FocusLive.sync(nil, nil)
            return
        }
        FocusLive.sync(FocusActivityAttributes(key: r.key, title: r.title, emoji: r.emoji),
                       FocusActivityAttributes.ContentState(effectiveStart: r.effectiveStart, plannedEnd: r.plannedEnd,
                                                            pausedSeconds: r.pausedSeconds))
    }

    /// 回到 App 时：把在小组件、锁屏卡片上点的「做完了」照做。返回做了几件。
    @discardableResult
    static func applyPending(_ store: AppStore, router: Router) -> Int {
        let actions = SharedStore.takePending()
        var n = 0
        for a in actions {
            switch a.kind {
            case .done:
                guard let o = occurrence(a.key, day: a.day, store), !store.isDone(o.key) else { continue }
                store.complete(o, minutes: nil, countsForOutcome: false)
                n += 1
            case .finishFocus:
                if store.finishFocus(countsForOutcome: false) != nil { n += 1 }
            }
        }
        if n > 0 { router.say("在小组件上做完的 \(n) 件已记上", store: store, undoable: false) }
        return n
    }

    private static func occurrence(_ key: String, day: String, _ store: AppStore) -> Occ? {
        if let o = store.day(Cal.date(day)).items.first(where: { $0.key == key }) { return o }
        if key.hasPrefix("t:"), let id = UUID(uuidString: String(key.dropFirst(2))),
           let t = store.data.tasks.first(where: { $0.id == id }) {
            return store.occ(for: t)
        }
        return nil
    }

    // MARK: 设置里的自检

    struct Health {
        var shared: Bool
        var lastRead: Date?
    }

    static func health() -> Health {
        Health(shared: SharedStore.selfTest(), lastRead: SharedStore.widgetLastRead())
    }
}
