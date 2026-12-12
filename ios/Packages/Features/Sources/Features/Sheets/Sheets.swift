import enum DesignSystem.Sounds
import func DesignSystem.pgHapticsEnabled
import enum DesignSystem.Haptics
import UniformTypeIdentifiers
import SwiftUI

// MARK: 一段安排的详情

struct OccSheet: View {
    var occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var task: TaskItem? {
        guard occ.kind == .task else { return nil }
        return store.data.tasks.first { $0.id == occ.sourceID }
    }

    var body: some View {
        let task = self.task
        let done = store.completion(occ.key)
        let state = store.disposition(occ.key, day: occ.day, start: occ.start)
        let unscheduled = occ.kind == .task && (task?.day == nil || task?.start == nil)
        CompactSheet {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Glyph(emoji: occ.emoji, tint: store.palette(for: occ).tintColor())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(occ.title).font(.title3.weight(.semibold)).foregroundStyle(V4.ink)
                        Text(unscheduled ? ((task?.day == Cal.key(store.now) ? "今天要做" : task?.day != nil ? "\(Cal.md(Cal.date(task?.day ?? ""))) 要做" : "随时") + (task?.estimate.map { " · 预计 " + Cal.dur($0) } ?? "")) :
                            "\(Cal.md(Cal.date(occ.day))) · \(Cal.hm(occ.start))–\(Cal.hm(occ.end)) · \(Cal.dur(occ.minutes))")
                            .font(.caption).monospacedDigit().foregroundStyle(V4.t2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RoundButton(symbol: "xmark", label: "关闭") { dismiss() }
                }
                .accessibilityIdentifier("task.quick.header")

                if !context(task: task).isEmpty {
                    Text(context(task: task)).font(.footnote).foregroundStyle(V4.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9).background(V4.soft, in: RoundedRectangle(cornerRadius: 12))
                }
                if let title = occ.trimmedBy ?? occ.conflictWith {
                    Label(occ.trimmedBy != nil ? "受「\(title)」占用" : "与「\(title)」重叠", systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(V4.warn)
                }

                if let done {
                    // Build 30：显示实际几点到几点，点「改实际时间」就能改
                    Text(store.actualRange(occ.key).map { "已完成 · 实际 \(Cal.hm($0.0))–\(Cal.hm($0.1))" }
                         ?? done.minutes.map { "已完成 · 实际 " + Cal.dur($0) } ?? "已完成 · 实际未记录")
                        .font(.footnote).foregroundStyle(V4.t2).monospacedDigit()
                        .accessibilityIdentifier("occ.actual")
                    HStack(spacing: 6) {
                        if occ.kind != .life && !unscheduled {
                            shortcut("改实际时间", "clock.arrow.circlepath") { router.sheet = store.actualRoute(occ) }
                        }
                        shortcut("补充记录", "square.and.pencil") { router.sheet = .finish(occ) }
                        shortcut("撤销完成", "arrow.uturn.backward") {
                            store.uncomplete(occ.key)
                            router.say("已取消完成，可撤销", store: store)
                            dismiss()
                        }
                    }
                } else if let state, !unscheduled {
                    Text(state.status.title).font(.footnote).foregroundStyle(V4.t2)
                } else if occ.kind != .life {
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: 6) { actions(task: task) }
                    } else {
                        HStack(spacing: 6) { actions(task: task) }
                    }
                    // Build 30：已经过去、还没打勾的，可以直接记实际几点到几点（同时算完成）
                    if !unscheduled && isOver {
                        Button { router.sheet = store.actualRoute(occ) } label: {
                            Label("做了，记一下实际时间", systemImage: "clock.arrow.circlepath")
                                .font(.system(size: 14, weight: .medium)).foregroundStyle(V4.brandInk)
                                .frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                                .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("task.quick.clock.arrow.circlepath")
                    }
                }
                // Build 28：点开就能设闹钟或通知（每周固定的整条一起设）
                if !unscheduled && done == nil && state == nil && occ.kind != .life,
                   occ.key.hasPrefix("b:") || occ.key.hasPrefix("a:") || occ.key.hasPrefix("t:") {
                    let r = store.reminderChoice(for: occ)
                    ReminderChips(kind: r.kind, fallback: reminderFallback, weekly: occ.key.hasPrefix("b:")) { k in
                        store.setReminder(occ, k, before: r.before)
                        router.say(reminderToast(k), store: store)
                    }
                }
                // Build 29：时间类别，一下就能改（每周固定的整条一起改）
                if occ.key.hasPrefix("b:") || occ.key.hasPrefix("a:") || occ.key.hasPrefix("t:") {
                    CategoryChips(selected: store.explicitCategory(for: occ), fallback: store.categoryID(for: occ)) { c in
                        store.setCategory(occ, c)
                        router.say("类别改成\(store.categoryName(c))" + (occ.key.hasPrefix("b:") ? "，每周都算" : "") + "，可撤销", store: store)
                    }
                }
                // Build 26：点开就能换颜色（每周固定的整条一起换）
                if occ.key.hasPrefix("b:") || occ.key.hasPrefix("a:") || occ.key.hasPrefix("t:") {
                    ColorDots(selection: Binding(get: { store.colorChoice(for: occ) },
                                                 set: { store.setColor(occ, $0) }),
                              fallback: defaultPalette)
                }
                HStack(spacing: 8) {
                    Button(editText, action: edit)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                        .accessibilityIdentifier("task.quick.edit")
                    if task != nil && !unscheduled && done == nil && state == nil {
                        Menu {
                            Button("跳过这次") { resolve(.skipped) }
                            Button("取消这次安排") { resolve(.cancelled) }
                            Button("延期，稍后安排") { resolve(.deferred) }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: V4.touchTarget, height: V4.touchTarget)
                        }
                        .accessibilityLabel("更多操作")
                    }
                }
            }
        }
        .accessibilityIdentifier("task.quick")
    }

    /// 没设提醒时实际会怎样：每周固定的默认不提醒（目标时间跟设置走），其余跟「到点通知我」
    private var reminderFallback: ReminderKind {
        if occ.key.hasPrefix("b:") {
            return occ.goalID != nil && Reminders.shared.goalTime && Reminders.shared.notifyEnabled ? .notify : .off
        }
        return Reminders.shared.notifyEnabled ? .notify : .off
    }

    private func reminderToast(_ k: ReminderKind) -> String {
        let when = occ.key.hasPrefix("b:") ? "每周这几天 \(Cal.hm(occ.start))" : "\(Cal.md(Cal.date(occ.day))) \(Cal.hm(occ.start))"
        switch k {
        case .alarm: return "已设闹钟：\(when) 响，可撤销"
        case .notify: return "已设通知：\(when) 开始前提醒，可撤销"
        case .off: return "已关掉这件的提醒，可撤销"
        }
    }

    @ViewBuilder private func actions(task: TaskItem?) -> some View {
        shortcut("开始", "play.fill") {
            if store.data.focus?.key != occ.key { store.startFocus(occ) }
            dismiss()
            router.showFocus = true
        }
        shortcut("完成", "checkmark") {
            dismiss()
            router.complete(occ, store: store)
        }
        if let task {
            shortcut("安排", "calendar") { router.sheet = .scheduleTask(task) }
            shortcut("移动", "folder") { router.sheet = .moveTasks([task.id]) }
        } else if occ.kind != .fixed {
            shortcut("跳过", "forward.end") { resolve(.skipped) }
        }
    }

    private func resolve(_ status: OccurrenceDisposition) {
        if store.resolve(occ, as: status) {
            router.say(status.title + "，可撤销", store: store,
                       reasonFor: status == .cancelled ? nil : ReasonTarget(key: occ.key, day: occ.day, start: occ.start))
            dismiss()
        }
    }

    private var defaultPalette: Palette {
        if let c = store.category(store.categoryID(for: occ)) { return c.palette }
        return switch occ.kind {
        case .fixed: .fixed
        case .life: .life
        case .appt: .appt
        case .task: .task
        case .grow: Palette.goal(store.goal(occ.goalID)?.color ?? 0)
        }
    }

    private func context(task: TaskItem?) -> String {
        var parts: [String] = []
        if let task {
            parts.append(store.personalLists.first { $0.id == task.personalListID }?.name ?? task.list.title)
            if let deadline = task.deadline { parts.append(store.deadlineText(deadline).text) }
        }
        if let goal = store.goal(occ.goalID) { parts.append(goal.title) }
        return parts.joined(separator: " · ")
    }

    /// 这件已经过了结束时间
    private var isOver: Bool {
        let today = Cal.key(store.now)
        return occ.day < today || (occ.day == today && occ.end <= Cal.minute(store.now))
    }

    private func shortcut(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { shortcutLabel(title, symbol) }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("task.quick." + symbol)
    }

    private func shortcutLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.subheadline.weight(.medium))
            Text(title).font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(V4.ink).frame(maxWidth: .infinity, minHeight: V4.touchTarget)
        .padding(.vertical, 3).background(V4.soft, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }

    private var editText: String {
        switch occ.kind {
        case .fixed, .life, .grow: "编辑固定周模板"
        case .appt: "编辑本次约定"
        case .task: "编辑事项"
        }
    }

    private func edit() {
        switch occ.kind {
        case .fixed, .life, .grow:
            if let block = store.data.blocks.first(where: { $0.id == occ.sourceID }) { router.sheet = .block(block) }
        case .appt:
            if let appointment = store.data.appointments.first(where: { $0.id == occ.sourceID }) { router.sheet = .appointment(appointment) }
        case .task:
            if let task { router.sheet = .task(task) }
        }
    }
}

// MARK: 需要处理的安排

struct TaskMoveSheet: View {
    let ids: Set<UUID>
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetFrame(title: "移动至清单") {
            List {
                Section("固定分类") {
                    ForEach([TaskList.inbox, .next, .automate, .waiting], id: \.self) { list in
                        Button(list == .automate ? "自动化" : list.title) { move(to: list) }
                    }
                }
                if !store.personalLists.isEmpty {
                    Section("我的清单") {
                        ForEach(store.personalLists) { list in
                            Button {
                                move(to: .someday, personalListID: list.id)
                            } label: {
                                HStack {
                                    Glyph(emoji: list.emoji, tint: V4.brandSoft, size: V4.taskGlyph)
                                    Text(list.name)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .presentationDetents([.medium, .large])
    }

    private func move(to list: TaskList, personalListID: UUID? = nil) {
        let count = store.moveTasks(ids, to: list, personalListID: personalListID)
        if count > 0 { router.say("已移动 \(count) 件，可撤销", store: store) }
        dismiss()
    }
}

struct TaskScheduleSheet: View {
    let task: TaskItem
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var start: Int
    @State private var length: Int
    @State private var error: String?

    init(task: TaskItem) {
        self.task = task
        let start = task.start ?? 9 * 60
        _day = State(initialValue: task.day.map(Cal.date) ?? Date())
        _start = State(initialValue: start)
        _length = State(initialValue: min(480, max(15, task.end.map { $0 - start } ?? task.estimate ?? 30)))
    }

    var body: some View {
        CompactSheet {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Glyph(emoji: task.emoji, tint: Palette.task.tintColor())
                    Text(task.title).font(.title3.weight(.medium)).foregroundStyle(V4.ink)
                    Spacer()
                    RoundButton(symbol: "xmark", label: "关闭") { dismiss() }
                }
                DatePicker("日期", selection: $day, displayedComponents: .date)
                DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                Stepper("时长 \(Cal.dur(length))", value: $length, in: 15...480, step: 5)
                if let error { Text(error).font(.footnote).foregroundStyle(V4.warn) }
                PillButton(title: "确认安排") { schedule() }
            }
        }
    }

    private func schedule() {
        let date = Cal.cal.startOfDay(for: day)
        let end = Cal.cal.date(byAdding: .minute, value: start + length, to: date) ?? date
        guard start >= store.awake.0, start + length <= store.awake.1,
              task.deadline.map({ end <= $0 }) ?? true,
              let current = store.data.tasks.first(where: { $0.id == task.id }),
              store.scheduleTask(current, day: Cal.key(date), start: start, minutes: length) else {
            error = "与其他安排重叠、空闲时长不足或已超过截止时间。"
            return
        }
        router.say("已安排，可撤销", store: store)
        dismiss()
    }
}

struct IssuesSheet: View {
    var dayKeys: [String]
    @Environment(AppStore.self) private var store
    var body: some View {
        SheetFrame(title: "需要你看一下") {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(dayKeys, id: \.self) { k in
                        let d = Cal.date(k)
                        let issues = store.day(d).issues
                        if !issues.isEmpty {
                            Text("\(Cal.md(d)) 周\(Cal.dayNames[Cal.weekday(d)])").font(V4Font.cap).foregroundStyle(V4.t2).padding(.leading, 4)
                            Group16 {
                                ForEach(Array(issues.enumerated()), id: \.offset) { i, x in
                                    if i > 0 { Divider() }
                                    ListRow(title: x.title, subtitle: x.detail, warn: false, showChevron: false)
                                }
                            }
                        }
                    }
                    Text("规则：约定不会覆盖固定行程；只占掉目标时间里重叠的那一段；生活必需不会被删掉。要改就点那一段去调整。")
                        .font(V4Font.meta).foregroundStyle(V4.t3)
                }
                .padding(V4.pad)
            }
        }
    }
}

// MARK: 正常周

struct TemplateSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        SheetFrame(title: "正常的一周") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("这里设的每周都会沿用。临时的事用「约定」加在某一天，不用改这里。")
                        .font(V4Font.meta).foregroundStyle(V4.t2)
                    ForEach(BlockKind.allCases, id: \.self) { k in
                        let bs = store.data.blocks.filter { $0.kind == k }.sorted { $0.start < $1.start }
                        VStack(alignment: .leading, spacing: 8) {
                            CapTitle(text: k.title)
                            Group16 {
                                ForEach(bs) { b in
                                    Button { router.sheet = .block(b) } label: {
                                        HStack(spacing: 10) {
                                            Text(b.emoji).font(.system(size: 16))
                                            ListRow(title: b.title + (b.kind == .grow ? (store.goal(b.goalID)?.status == .paused ? "（目标暂停中）" : "") : ""),
                                                    subtitle: "\(Cal.daysText(b.days)) \(Cal.hm(b.start))–\(Cal.hm(b.end))")
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Divider()
                                }
                                Button {
                                    if k == .grow, store.activeGoals.isEmpty {
                                        router.sheet = .editGoal(Goal(title: ""))
                                    } else {
                                        router.sheet = .block(TemplateBlock(kind: k, title: "", emoji: k == .life ? "🍜" : k == .grow ? "🎯" : "💼",
                                                                            days: [0, 1, 2, 3, 4], start: k == .life ? 12 * 60 : 9 * 60, end: k == .life ? 13 * 60 : 10 * 60,
                                                                            goalID: k == .grow ? store.activeGoals.first?.id : nil))
                                    }
                                } label: {
                                    HStack { Image(systemName: "plus"); Text(k == .grow && store.activeGoals.isEmpty ? "先建一个目标" : "加\(k.title)"); Spacer() }
                                        .font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk).frame(height: 48)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(V4.pad)
            }
        }
    }
}

// MARK: 设置

struct SettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var askSample = false
    @State private var askErase = false
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var pending: AppData?
    @State private var pendingName = ""
    @State private var showBackups = false
    @State private var showAI = false
    @State private var reminders = Reminders.shared
    @State private var calendar = CalendarSync.shared

    var body: some View {
        SheetFrame(title: "设置") {
            Form {
                Section {
                    DatePicker("起床", selection: minuteBinding(Binding(get: { store.data.awakeStart }, set: { store.setAwake($0, store.data.awakeEnd) })),
                               displayedComponents: .hourAndMinute)
                    DatePicker("睡觉", selection: minuteBinding(Binding(get: { store.data.awakeEnd }, set: { store.setAwake(store.data.awakeStart, max($0, store.data.awakeStart + 60)) })),
                               displayedComponents: .hourAndMinute)
                    settingLink("正常的一周", "repeat") { router.sheet = .template }
                } header: { Text("我的作息") }.v4Row()
                Section {
                    settingLink("长期方向", "scope") { router.sheet = .direction }
                    settingLink("人生领域", "square.grid.2x2") { router.sheet = .areas }
                    settingLink("暂停的目标", "pause.circle") { router.sheet = .paused }
                } header: { Text("目标") }.v4Row()
                Section {
                    settingLink("时间类别", "circle.grid.cross") { router.sheet = .categories }
                        .accessibilityIdentifier("settings.categories")
                    Toggle("每晚 21:30 提醒补记", isOn: Binding(get: { reminders.fillEnabled && reminders.notifyAuthorized }, set: { on in
                        if on { Task { @MainActor in if !(await reminders.enableFillReminder()) { router.say("通知被关了，到系统设置 › 精进 › 通知 里打开", store: store, undoable: false) } } }
                        else { reminders.fillEnabled = false }
                    }))
                    .accessibilityIdentifier("settings.fill")
                } header: { Text("时间记录") } footer: {
                    Text("每段时间算一个类别（颜色）。打勾、计时、「现在在做」都会自动记下；没记的时间晚上点一个类别补上就好。")
                }.v4Row()
                Section {
                    Toggle("到点通知我", isOn: Binding(get: { reminders.notifyEnabled }, set: { on in
                        if on { Task { @MainActor in if !(await reminders.enableNotifications()) { router.say("通知被关了，到系统设置 › 精进 › 通知 里打开", store: store, undoable: false) } } }
                        else { reminders.notifyEnabled = false }
                    }))
                    .accessibilityIdentifier("settings.notify")
                    if reminders.notifyEnabled {
                        Picker("默认", selection: Binding(get: { reminders.lead }, set: { reminders.lead = $0 })) {
                            ForEach(Reminders.leadChoices, id: \.self) { Text(Reminders.leadText($0)).tag($0) }
                        }
                        Toggle("目标时间也提醒", isOn: Binding(get: { reminders.goalTime }, set: { reminders.goalTime = $0 }))
                    }
                    LabeledContent("闹钟", value: reminders.alarmState == .denied ? "权限被关了" : reminders.alarmCount > 0 ? "排了 \(reminders.alarmCount) 个" : "在每件事里设")
                } header: { Text("提醒") } footer: {
                    Text(reminders.notifyDenied ? "系统设置里关掉了精进的通知，要先到 设置 › 精进 › 通知 打开。"
                         : "通知：到点在锁屏上提示一下。闹钟：在事项或约定里把提醒设成「闹钟」，到点会响，App 关着、静音时也会响。")
                }.v4Row()
                Section {
                    Toggle("同步到 iPhone 日历", isOn: Binding(get: { calendar.enabled }, set: { on in
                        if on {
                            Task { @MainActor in
                                var ok = calendar.hasAccess
                                if !ok { ok = await calendar.requestAccess() }
                                if ok {
                                    calendar.enabled = true
                                    calendar.makeCalendar()
                                    calendar.sync(store)
                                } else {
                                    router.say("没有日历权限，到系统设置 › 精进 › 日历 里选「完全访问」", store: store, undoable: false)
                                }
                            }
                        } else {
                            calendar.clear()
                            calendar.enabled = false
                        }
                    }))
                    .accessibilityIdentifier("settings.calendar")
                    if calendar.enabled && calendar.hasAccess {
                        Picker("放在", selection: Binding(get: { calendar.calendar?.source.sourceIdentifier ?? "" }, set: { id in
                            if let src = calendar.sources.first(where: { $0.sourceIdentifier == id }) {
                                calendar.clear()
                                calendar.makeCalendar(in: src)
                                calendar.sync(store)
                            }
                        })) {
                            ForEach(calendar.sources, id: \.sourceIdentifier) { Text($0.title).tag($0.sourceIdentifier) }
                        }
                        if let t = calendar.lastSync {
                            LabeledContent("已写入", value: "\(calendar.written) 件 · \(t.formatted(date: .omitted, time: .shortened))")
                        }
                    }
                    Toggle("避开其他日历里的安排", isOn: Binding(get: { calendar.readBusy }, set: { on in
                        if on {
                            Task { @MainActor in
                                var ok = calendar.hasAccess
                                if !ok { ok = await calendar.requestAccess() }
                                if ok { calendar.readBusy = true }
                                else { router.say("没有日历权限，到系统设置 › 精进 › 日历 里选「完全访问」", store: store, undoable: false) }
                            }
                        } else { calendar.readBusy = false }
                    }))
                    if let e = calendar.lastError { Text(e).font(V4Font.meta).foregroundStyle(V4.warn) }
                } header: { Text("日历") } footer: {
                    Text("在 iPhone 日历里建一个「精进」日历，放接下来两周的事项、约定和目标时间（单向：在日历 App 里改不会改回精进）。选 Google 账号就会同步到谷歌日历，前提是在 iPhone 设置里添加过这个 Google 账号。打开「避开其他日历」后，AI 排时间会绕开你别的日历里的事。")
                }.v4Row()
                Section {
                    Toggle("触觉反馈", isOn: Binding(get: { Haptics.isEnabled }, set: { Haptics.isEnabled = $0 }))
                    Toggle("操作音效", isOn: Binding(get: { Sounds.isEnabled }, set: { Sounds.isEnabled = $0 }))
                } header: { Text("反馈") } footer: {
                    Text("完成、加上、删除、撤销、拖动时会轻震一下，配一声很短的提示音。声音跟着手机的静音键，不会打断你在听的音乐。")
                }.v4Row()
                Section {
                    Button { showAI = true } label: {
                        HStack {
                            Label("AI 服务", systemImage: "sparkles").foregroundStyle(V4.ink)
                            Spacer()
                            Text(AIAccount.shared.isConnected ? AIAccount.shared.provider.name : "未连接").foregroundStyle(V4.t2)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(V4.t3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.ai")
                } header: { Text("AI 助手") }.v4Row()
                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("导出全部数据", systemImage: "square.and.arrow.up") }
                    } else {
                        Button { exportURL = store.exportURL() } label: { Label("准备导出数据", systemImage: "square.and.arrow.up") }
                    }
                    Button { importing = true } label: { Label("从备份文件恢复", systemImage: "square.and.arrow.down") }
                    Button { showBackups = true } label: { Label("自动备份（最近 14 天）", systemImage: "clock.arrow.circlepath") }
                    Button("载入示例数据") { askSample = true }
                    Button("清空全部数据", role: .destructive) { askErase = true }
                } header: { Text("数据") } footer: {
                    Text("数据只存在这台手机上，每天自动备份到「文件」App 的「精进」文件夹。删除 App 会连备份一起删。")
                }.v4Row()
                Section {
                    LabeledContent("版本", value: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                    LabeledContent("云同步", value: "还没接入（日程可同步到 iPhone 日历）")
                } header: { Text("关于") }.v4Row()
            }
            .confirmationDialog("载入示例会替换现在的全部安排、目标和事项。", isPresented: $askSample, titleVisibility: .visible) {
                Button("替换成示例", role: .destructive) {
                    store.snapshot("载入示例前")
                    store.loadSample()
                    router.say("已载入示例数据", store: store, undoable: false)
                    dismiss()
                }
            }
            .confirmationDialog("清空前会自动存一份备份，可在「自动备份」里恢复。确定清空全部数据？", isPresented: $askErase, titleVisibility: .visible) {
                Button("清空", role: .destructive) {
                    store.snapshot("清空前")
                    store.eraseAll()
                    router.say("已清空", store: store, undoable: false)
                    dismiss()
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
                if case .success(let url) = r { load(url) }
            }
            .sheet(isPresented: $showAI) { AIConnectSheet() }
            .sheet(isPresented: $showBackups) {
                BackupList { url in showBackups = false; load(url) }
                    .environment(store)
            }
            .alert("用这份备份替换现在的数据？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("恢复", role: .destructive) {
                    if let d = pending { store.restore(d); router.say("已恢复：\(AppStore.summary(d))", store: store, undoable: false) }
                    pending = nil
                    dismiss()
                }
                Button("取消", role: .cancel) { pending = nil }
            } message: {
                Text("\(pendingName)\n里面有 \(pending.map(AppStore.summary) ?? "")。\n现在的数据会先自动另存一份。")
            }
        }
    }

    private func settingLink(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol).foregroundStyle(V4.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(V4.t3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load(_ url: URL) {
        do {
            pending = try store.peekBackup(url)
            pendingName = url.lastPathComponent
        } catch {
            store.lastError = "这个文件读不出来，不是精进导出的备份：\(error.localizedDescription)"
        }
    }
}

/// 自动备份列表
struct BackupList: View {
    var onPick: (URL) -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        SheetFrame(title: "自动备份") {
            List {
                let files = store.backups()
                if files.isEmpty { Text("还没有备份。改一次数据就会自动生成当天的备份。").foregroundStyle(V4.t2) }
                ForEach(files, id: \.self) { u in
                    Button { onPick(u) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(u.deletingPathExtension().lastPathComponent).foregroundStyle(V4.ink)
                            if let d = try? store.peekBackup(u) { Text(AppStore.summary(d)).font(V4Font.meta).foregroundStyle(V4.t2) }
                        }
                    }
                    .v4Row()
                }
            }
        }
    }
}
