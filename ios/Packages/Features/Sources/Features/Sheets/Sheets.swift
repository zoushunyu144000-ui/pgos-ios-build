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
    /// Build 31：类别和颜色不常改，收起来，点一下再展开
    @State private var showStyle = false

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
                    Text(context(task: task)).font(.footnote).foregroundStyle(V4.t2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let title = occ.trimmedBy ?? occ.conflictWith {
                    Label(occ.trimmedBy != nil ? "受「\(title)」占用" : "与「\(title)」重叠", systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(V4.warn)
                }
                // Build 32：步骤。没拆过的只有一行「拆成几步」，拆了的逐条打勾
                if occ.kind == .task || occ.kind == .appt || (occ.key.hasPrefix("b:") && !store.steps(of: occ).isEmpty) {
                    let steps = store.steps(of: occ)
                    if !steps.isEmpty || done == nil {
                        VStack(alignment: .leading, spacing: 2) {
                            if !steps.isEmpty {
                                HStack(spacing: 6) {
                                    Text("步骤").font(.footnote.weight(.semibold)).foregroundStyle(V4.t2)
                                    Text("\(steps.filter(\.done).count)/\(steps.count)").font(.footnote).monospacedDigit().foregroundStyle(V4.t3)
                                }
                            }
                            StepsChecklist(occ: occ, allowAdd: done == nil)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(V4.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityIdentifier("occ.steps")
                    }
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
                } else {
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: 6) { actions(task: task) }
                    } else {
                        HStack(spacing: 6) { actions(task: task) }
                    }
                    // Build 30：已经过去、还没打勾的，可以直接记实际几点到几点（同时算完成）
                    if !unscheduled && isOver && occ.kind != .life {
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
                // Build 31：类别和颜色收成一行，点开再改（每周固定的整条一起改）
                if occ.key.hasPrefix("b:") || occ.key.hasPrefix("a:") || occ.key.hasPrefix("t:") {
                    Button {
                        Feel.haptic(.select)
                        withAnimation(Anim.quick) { showStyle.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(store.palette(for: occ).dotColor()).frame(width: 9, height: 9)
                            Text(store.categoryName(store.categoryID(for: occ))).foregroundStyle(V4.ink)
                            Text("· 类别和颜色").foregroundStyle(V4.t3)
                            Spacer()
                            Image(systemName: showStyle ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(V4.t3)
                        }
                        .font(.footnote).frame(minHeight: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("occ.style")
                    if showStyle {
                        CategoryChips(selected: store.explicitCategory(for: occ), fallback: store.categoryID(for: occ)) { c in
                            store.setCategory(occ, c)
                            router.say("类别改成\(store.categoryName(c))" + (occ.key.hasPrefix("b:") ? "，每周都算" : "") + "，可撤销", store: store)
                        }
                        ColorDots(selection: Binding(get: { store.colorChoice(for: occ) },
                                                     set: { store.setColor(occ, $0) }),
                                  fallback: defaultPalette)
                    }
                }
                HStack(spacing: 8) {
                    Button(editText, action: edit)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                        .accessibilityIdentifier("task.quick.edit")
                    if (task != nil || occ.key.hasPrefix("b:")) && !unscheduled && done == nil && state == nil {
                        Menu {
                            Button("跳过这次") { resolve(.skipped) }
                            Button("取消这次安排") { resolve(.cancelled) }
                            if task != nil { Button("延期，稍后安排") { resolve(.deferred) } }
                            if occ.key.hasPrefix("b:"), store.data.blocks.first(where: { $0.id == occ.sourceID })?.moves?[occ.day] != nil {
                                Button("恢复平时的时间") {
                                    if let b = store.data.blocks.first(where: { $0.id == occ.sourceID }),
                                       store.reschedule(occ, day: occ.day, start: b.start, end: b.end) != nil {
                                        router.say("恢复成 \(Cal.hm(b.start))–\(Cal.hm(b.end))，可撤销", store: store)
                                        dismiss()
                                    }
                                }
                            }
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
        if occ.kind == .life {
            // Build 34：吃饭、睡觉这类：今天可以换个时间，或者这次不做
            shortcut("改这次时间", "clock") { router.sheet = .onceTime(occ) }
            shortcut("这次跳过", "forward.end") { resolve(.skipped) }
        } else {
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
        } else {
            if occ.key.hasPrefix("b:") { shortcut("改这次时间", "clock") { router.sheet = .onceTime(occ) } }
            if occ.kind == .fixed {
                shortcut("取消这次", "xmark.circle") { resolve(.cancelled) }
            } else {
                shortcut("跳过", "forward.end") { resolve(.skipped) }
            }
        }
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
                                    Glyph(emoji: Icons.shown(list.emoji, list.name), tint: V4.brandSoft, size: V4.taskGlyph)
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
                    Glyph(emoji: Icons.shown(task.emoji, task.title), tint: Palette.task.tintColor())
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
                    Text("点那一段去调整。")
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

    /// 起床、睡前流程的起点：时间跟着清醒时间走，步骤可以随便改
    private var ritualPresets: [TemplateBlock] {
        let wake = store.data.awakeStart, sleep = store.data.awakeEnd
        var morning = TemplateBlock(kind: .life, title: "起床流程", emoji: "🌅", days: Array(0...6), start: wake, end: min(wake + 60, 24 * 60))
        morning.steps = ["整理床铺", "打扫房间", "做咖啡", "洗澡"].map { Step(title: $0) }
        var night = TemplateBlock(kind: .life, title: "睡前流程", emoji: "🌙", days: Array(0...6), start: max(0, sleep - 60), end: sleep)
        night.steps = ["洗衣服", "收拾桌面", "洗漱", "看明天的安排"].map { Step(title: $0) }
        return [morning, night]
    }
    var body: some View {
        SheetFrame(title: "正常的一周") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("每周都会照这个来。临时的事加在那一天就行。")
                        .font(V4Font.meta).foregroundStyle(V4.t2)
                    ForEach(BlockKind.allCases, id: \.self) { k in
                        let bs = store.data.blocks.filter { $0.kind == k }.sorted { $0.start < $1.start }
                        VStack(alignment: .leading, spacing: 8) {
                            CapTitle(text: k.title)
                            Group16 {
                                ForEach(bs) { b in
                                    Button { router.sheet = .block(b) } label: {
                                        HStack(spacing: 10) {
                                            WeekEmoji(emoji: Icons.shown(b.emoji, b.title), size: 22)
                                            ListRow(title: b.title + (b.kind == .grow ? (store.goal(b.goalID)?.status == .paused ? "（目标暂停中）" : "") : ""),
                                                    subtitle: "\(Cal.daysText(b.days)) \(Cal.hm(b.start))–\(Cal.hm(b.end))")
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Divider()
                                }
                                // Build 35：起床、睡前流程：一键加一个带步骤的生活必需，再按自己的习惯改
                                if k == .life {
                                    ForEach(ritualPresets.filter { p in !store.data.blocks.contains { $0.title == p.title } }, id: \.title) { p in
                                        Button { router.sheet = .block(p) } label: {
                                            HStack { Image(systemName: p.emoji == "🌅" ? "sunrise" : "moon.stars"); Text("加\(p.title)"); Spacer() }
                                                .font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk).frame(height: 48)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier(p.emoji == "🌅" ? "template.morning" : "template.night")
                                        Divider()
                                    }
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
