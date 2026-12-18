import SwiftUI
import enum DesignSystem.Haptics
import enum DesignSystem.Sounds

/// 全局界面状态：当前页、弹出的面板、提示条
@MainActor
@Observable
final class Router {
    var tab: AppTab
    var sheet: SheetRoute?
    var toast: ToastMsg?
    /// 打勾完成后底部浮出的反馈条（感受、写一句、撤销）
    var feedback: FeedbackMsg?
    var showFocus = false
    var pendingFocusReview: Occ?
    var planGoals = false
    var weekTapProbe = "none"
    var weekTapProbeSequence = 0
    /// 录屏演示用（-pg.tour）
    var tourCaption: String?
    var tourDark = false

    init(tab: AppTab = .today) { self.tab = tab }

    /// 提示刚做的修改，带「撤销」（撤销按变更记录还原）
    func say(_ text: String, store: AppStore, undoable: Bool = true, reasonFor: ReasonTarget? = nil) {
        feedback = nil
        if let k = Feel.kind(forToast: text) { Feel.play(k) }
        toast = ToastMsg(text: text, undo: undoable ? store.data.changes.first?.id : nil, reasonFor: reasonFor)
    }

    func toggleCompletion(_ occurrence: Occ, store: AppStore) {
        if store.isDone(occurrence.key) {
            store.uncomplete(occurrence.key)
            say("已取消完成，可撤销", store: store)
        } else if let status = store.disposition(occurrence.key, day: occurrence.day, start: occurrence.start),
                  status.status == .skipped {
            say(status.status.title, store: store, undoable: false)
        } else {
            complete(occurrence, store: store)
        }
    }

    /// 直接完成，不打断；底部浮出反馈条，可以点感受、写一句或撤销。
    func complete(_ occurrence: Occ, store: AppStore) {
        guard let change = store.quickComplete(occurrence) else { return }
        // 震动由下面 completions 计数的 sensoryFeedback 给，这里只出声
        Feel.Player.shared.play("done")
        toast = nil
        feedback = FeedbackMsg(key: occurrence.key, title: occurrence.title, undo: change,
                               asksOutcome: store.asksOutcome(occurrence))
    }
}

struct FeedbackMsg: Identifiable, Equatable {
    let id = UUID()
    var key: String
    var title: String
    var undo: UUID
    var asksOutcome: Bool
}

struct ToastMsg: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var undo: UUID?
    /// 跳过、延期后可点原因：哪一次（key、哪天、几点）
    var reasonFor: ReasonTarget? = nil
}

struct ReasonTarget: Equatable {
    var key: String
    var day: String
    var start: Int?
}

enum SheetRoute: Identifiable, Hashable {
    case ai, settings, direction, template, issues(String), day(String)
    case occ(Occ)
    case task(TaskItem)
    case scheduleTask(TaskItem)
    case moveTasks(Set<UUID>)
    case block(TemplateBlock)
    case appointment(Appointment)
    case quickAdd(QuickSlot)
    case goal(UUID)
    case editGoal(Goal)
    case goalSchedule(UUID)
    case paused, areas
    case finish(Occ)
    /// Build 29：现在在做、补记、时间类别
    case doing, categories
    case fillDay(String)
    case gap(String, Int, Int)
    case log(TimeLog)
    case actual(Occ, Int, Int)
    /// Build 34：固定行程、吃饭只改这一天的时间
    case onceTime(Occ)
    /// Build 36：习惯
    case habit(Habit)

    var id: String {
        switch self {
        case .ai: "ai"
        case .settings: "settings"
        case .direction: "direction"
        case .template: "template"
        case .issues(let k): "issues" + k
        case .day(let k): "day" + k
        case .occ(let o): "occ" + o.id
        case .task(let t): "task" + t.id.uuidString
        case .scheduleTask(let t): "schedule" + t.id.uuidString
        case .moveTasks(let ids): "move" + ids.map(\.uuidString).sorted().joined()
        case .block(let b): "block" + b.id.uuidString
        case .appointment(let a): "appt" + a.id.uuidString
        case .quickAdd(let s): "quick" + s.day + "#\(s.start)"
        case .goal(let g): "goal" + g.uuidString
        case .editGoal(let g): "editGoal" + g.id.uuidString
        case .goalSchedule(let g): "goalSchedule" + g.uuidString
        case .paused: "paused"
        case .areas: "areas"
        case .finish(let o): "finish" + o.id
        case .doing: "doing"
        case .categories: "categories"
        case .fillDay(let k): "fill" + k
        case .gap(let k, let a, let b): "gap\(k)#\(a)-\(b)"
        case .actual(let o, _, _): "actual" + o.id
        case .onceTime(let o): "once" + o.id
        case .habit(let h): "habit" + h.id.uuidString
        case .log(let l): "log" + l.id.uuidString
        }
    }
}

/// App 入口视图
public struct AppRootView: View {
    @State private var store: AppStore
    @State private var router: Router
    private let tour = ProcessInfo.processInfo.arguments.contains("-pg.tour")
    @Environment(\.scenePhase) private var scenePhase
    @State private var syncNonce = 0

    private var outsideSyncKey: String {
        "\(store.data.changes.first?.id.uuidString ?? "")|\(store.data.completions.count)|\(Cal.key(store.now))|\(syncNonce)"
    }

    public init() {
        let args = ProcessInfo.processInfo.arguments
        func arg(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let sample = args.contains("-pg.sample")
        var fixed: Date?
        if let s = arg("-pg.now") {
            // 例：2026-12-09T07:12
            let p = s.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
            if p.count == 5 { fixed = Cal.cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: p[3], minute: p[4])) }
        }
        let st = AppStore(ephemeral: sample, sample: sample, fixedNow: fixed)
        let r = Router(tab: arg("-pg.tab").flatMap(AppTab.init(rawValue:)) ?? .today)
        r.planGoals = arg("-pg.plan") == "goals"
        // 示例模式下每次启动都按参数定周视图样子（默认按天列表），截图和测试不受上一次切换影响
        if sample { UserDefaults.standard.set(arg("-pg.week") == "grid", forKey: "plan.weekGrid") }
        switch arg("-pg.sheet") ?? "" {
        case "ai": r.sheet = .ai
        case "settings": r.sheet = .settings
        case "template": r.sheet = .template
        case "day": r.sheet = .day(Cal.key(st.now))
        case "fill": r.sheet = .fillDay(Cal.key(st.now))
        case "categories": r.sheet = .categories
        case "goal": if let g = st.activeGoals.first { r.sheet = .goal(g.id) }
        case "goalSchedule": if let g = st.activeGoals.first { r.sheet = .goalSchedule(g.id) }
        case "quick":
            if sample, let sampleOccurrence = st.day(st.now).items.first(where: { $0.kind == .task }) {
                r.sheet = .occ(sampleOccurrence)
            }
        case "finish":
            if sample, let sampleOccurrence = st.day(st.now).items.first(where: { $0.kind == .grow }) {
                r.sheet = .finish(sampleOccurrence)
            }
        default: break
        }
        if args.contains("-pg.focus"), let o = st.day(st.now).items.first(where: { $0.kind == .grow }) {
            st.startFocus(o)
            r.showFocus = true
        }
        _store = State(initialValue: st)
        _router = State(initialValue: r)
    }

    public var body: some View {
        // 底栏用系统原生 TabView（iOS 26 自带 Liquid Glass），不再自绘毛玻璃
        TabView(selection: $router.tab) {
            Tab(AppTab.today.title, systemImage: "checkmark.square", value: AppTab.today) {
                TodayView().background(V4.bg.ignoresSafeArea())
            }
            Tab(AppTab.plan.title, systemImage: "calendar", value: AppTab.plan) {
                PlanView().background(V4.bg.ignoresSafeArea())
            }
            Tab(AppTab.lists.title, systemImage: "list.bullet", value: AppTab.lists) {
                ListsView().background(V4.bg.ignoresSafeArea())
            }
            Tab(AppTab.review.title, systemImage: "chart.bar", value: AppTab.review) {
                ReviewView().background(V4.bg.ignoresSafeArea())
            }
            // AI 用系统的「搜索」位：iOS 26 会把它画成底栏右侧单独的圆
            Tab(AppTab.ai.title, systemImage: "sparkles", value: AppTab.ai, role: .search) {
                AISheet(embedded: true).background(V4.bg.ignoresSafeArea())
            }
        }
        .overlay(alignment: .bottom) {
            if let f = router.feedback {
                FeedbackBar(msg: f)
                    .id(f.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, V4.pad)
                    .padding(.bottom, V4.navigationHeight + 14)
            } else if let t = router.toast {
                ToastView(
                    text: t.text,
                    undo: t.undo.map { id in
                        {
                            store.undo(id)
                            router.toast = ToastMsg(text: "已撤销", undo: nil)
                        }
                    },
                    dismiss: { router.toast = nil },
                    reasons: t.reasonFor.map { target in
                        { (r: SkipReason?) in store.setReason(target.key, day: target.day, start: target.start, reason: r) }
                    },
                    picked: t.reasonFor.flatMap { target in
                        store.disposition(target.key, day: target.day, start: target.start)?.reason.flatMap(SkipReason.init(rawValue:))
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t.id) {
                    // Build 31：提示几秒后自己收起；带撤销、带原因的多留一会儿（这段时间里都能点撤销）
                    let secs: Double = t.reasonFor != nil ? 7 : t.undo != nil ? 5 : 2.5
                    // 自动测试里留久一点，免得机器慢、还没点到就收了
                    let wait = ProcessInfo.processInfo.arguments.contains("-pg.sample") ? max(secs, 20) : secs
                    do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                    if router.toast?.id == t.id { router.toast = nil }
                }
                .padding(.horizontal, V4.pad)
                .padding(.bottom, V4.navigationHeight + 14)
            }
        }
        .animation(Anim.smooth, value: router.toast)
        .animation(Anim.smooth, value: router.feedback)
        // Build 27：打开任何面板轻轻一下
        .onChange(of: router.sheet?.id) { old, new in
            if new != nil { Feel.play(.open) } else if old != nil { Feel.play(.close) }
        }
        // Build 31：换标签页轻轻一下、一声很轻的「嗒」
        .onChange(of: router.tab) { Feel.play(.page) }
        .onChange(of: store.data.completions.count) { before, after in
            if after > before { Haptics.success() }
        }
        .overlay(alignment: .topLeading) {
            SheetAccessibilityProbe(label: router.sheet?.id ?? "none")
        }
        .modifier(TourCaption())
        .environment(store)
        .environment(router)
        .tint(V4.brand)
        .sheet(item: $router.sheet) { route in
            SheetHost(route: route)
                .overlay(alignment: .topLeading) {
                    SheetAccessibilityProbe(label: route.id)
                    WeekTapAccessibilityProbe(label: router.weekTapProbe)
                }
                .modifier(TourCaption())
                .environment(store)
                .environment(router)
                .tint(V4.brand)
        }
        .fullScreenCover(isPresented: Binding(get: { router.showFocus && store.data.focus != nil }, set: { router.showFocus = $0 }), onDismiss: {
            if let occurrence = router.pendingFocusReview {
                router.pendingFocusReview = nil
                router.sheet = .finish(occurrence)
                router.say("专注时间已记录，可撤销", store: store)
            }
        }) {
            FocusView().modifier(TourCaption()).environment(store).environment(router).tint(V4.brand)
        }
        .task { if tour { await Tour.run(store, router) } }
        // 日程有改动、换了一天、回到 App 时：重排提醒和闹钟，更新「精进」日历（等 1.5 秒再做，连续改动只做一次）
        .task(id: outsideSyncKey) {
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            await Reminders.shared.refreshPermissions()
            await Reminders.shared.sync(store)
            CalendarSync.shared.sync(store)
        }
        // Build 33：存盘、换天、回到 App 时更新桌面小组件和锁屏计时卡片
        .task(id: "\(store.saveTick)|\(Cal.key(store.now))|\(syncNonce)") {
            do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
            WidgetBridge.publish(store)
        }
        // 点小组件：今天的卡片回今天，本周的卡片去周视图
        .onOpenURL { url in
            guard url.scheme == "pgos" else { return }
            router.sheet = nil
            switch url.host {
            case "week":
                router.planGoals = false
                withAnimation(Anim.smooth) { router.tab = .plan }
            default:
                withAnimation(Anim.smooth) { router.tab = .today }
            }
        }
        .onChange(of: scenePhase) { _, p in
            if p == .active {
                if !store.ephemeral { WidgetBridge.applyPending(store, router: router) }
                if !store.ephemeral { store.rollOverDayLists() }
                syncNonce += 1
            }
        }
        .alert("出错了", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(store.lastError ?? "") }
    }
}

private struct SheetAccessibilityProbe: View {
    var label: String

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier("root.sheetProbe")
    }
}

private struct WeekTapAccessibilityProbe: View {
    var label: String

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier("plan.weekTapProbe")
    }
}

struct SheetHost: View {
    var route: SheetRoute
    var body: some View {
        switch route {
        case .ai: AISheet()
        case .settings: SettingsSheet()
        case .direction: DirectionEditor()
        case .template: TemplateSheet()
        case .issues(let k): IssuesSheet(dayKeys: k.split(separator: ",").map(String.init))
        case .day(let k): DaySheet(date: Cal.date(k))
        case .occ(let o): OccSheet(occ: o)
        case .task(let t): TaskEditor(task: t)
        case .scheduleTask(let t): TaskScheduleSheet(task: t)
        case .moveTasks(let ids): TaskMoveSheet(ids: ids)
        case .block(let b): BlockEditor(block: b)
        case .appointment(let a): AppointmentEditor(appt: a)
        case .quickAdd(let s): QuickAddSheet(slot: s)
        case .goal(let id): GoalDetail(goalID: id)
        case .editGoal(let g): GoalEditor(goal: g)
        case .goalSchedule(let id): GoalScheduleSheet(goalID: id)
        case .paused: PausedGoalsSheet()
        case .areas: AreasSheet()
        case .finish(let o): FinishSheet(occ: o)
        case .doing: DoingSheet()
        case .categories: CategoriesSheet()
        case .fillDay(let k): FillDaySheet(day: k)
        case .gap(let k, let a, let b): GapFillSheet(day: k, start: a, end: b)
        case .actual(let o, let a, let b): ActualTimeSheet(occ: o, start: a, end: b)
        case .onceTime(let o): OnceTimeSheet(occ: o)
        case .habit(let h): HabitEditor(habit: h)
        case .log(let l): LogSheet(log: l)
        }
    }
}

/// 面板通用外壳：标题 + 关闭，V4 背景
struct SheetFrame<Content: View>: View {
    var title: String
    var trailing: (title: String, action: @MainActor () -> Void, enabled: Bool)?
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            content
                .scrollContentBackground(.hidden)
                .background(V4.bg)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("关闭")
                    }
                    if let t = trailing {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(t.title, action: t.action).fontWeight(.semibold).disabled(!t.enabled)
                        }
                    }
                }
        }
    }
}
