import SwiftUI

// MARK: 小工具

/// 「当天第几分钟」⇄ 时间选择器
func minuteBinding(_ b: Binding<Int>) -> Binding<Date> {
    Binding(get: {
        Cal.cal.date(bySettingHour: min(23, b.wrappedValue / 60), minute: b.wrappedValue % 60, second: 0, of: Date()) ?? Date()
    }, set: { b.wrappedValue = Cal.minute($0) })
}

struct DayPicker: View {
    @Binding var days: [Int]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let on = days.contains(i)
                Button {
                    if on { days.removeAll { $0 == i } } else { days.append(i); days.sort() }
                } label: {
                    Text(Cal.dayNames[i]).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Color.white : V4.ink)
                        .frame(width: 36, height: 36)
                        .background(on ? V4.brand : V4.soft, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct EmojiField: View {
    @Binding var emoji: String
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Glyph(emoji: emoji.isEmpty ? "📌" : emoji, tint: V4.soft, size: V4.glyph)
                .frame(width: 52, height: V4.touchTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择图标")
        .accessibilityValue(emoji)
        .accessibilityIdentifier("editor.icon")
        .sheet(isPresented: $picking) { IconPicker(selected: emoji) { emoji = $0 } }
    }
}

extension View {
    func v4Row() -> some View { listRowBackground(V4.card) }
}

// MARK: 事项

struct TaskEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var t: TaskItem
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var scheduled: Bool
    @State private var day: Date
    @State private var start: Int
    @State private var end: Int
    @State private var suggestion: (day: String, start: Int, end: Int)?
    /// v6：每周重复 = 存成每周固定行程（上课、上班这类），不再是一件单次的事
    @State private var weekly = false
    /// Build 35：每周重复的时候，存成固定行程还是生活必需（吃饭、起床、睡前）
    @State private var weeklyKind: BlockKind = .fixed
    @State private var weekDays: [Int]
    private let isNew: Bool

    init(task: TaskItem) {
        _t = State(initialValue: task)
        isNew = task.title.isEmpty
        _hasDeadline = State(initialValue: task.deadline != nil)
        let d = task.deadline ?? Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.add(Date(), days: 3)) ?? Date()
        _deadline = State(initialValue: d)
        _scheduled = State(initialValue: task.day != nil && task.start != nil)
        _day = State(initialValue: task.day.map(Cal.date) ?? Date())
        _start = State(initialValue: task.start ?? 20 * 60)
        _end = State(initialValue: task.end ?? 20 * 60 + 30)
        _weekDays = State(initialValue: [Cal.weekday(task.day.map(Cal.date) ?? Date())])
    }

    private var canSave: Bool {
        guard !t.title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if weekly { return end > start && !weekDays.isEmpty }
        return !scheduled || end > start
    }

    var body: some View {
        SheetFrame(title: isNew ? "新事项" : "事项", trailing: ("保存", save, canSave)) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        EmojiField(emoji: $t.emoji)
                        TextField("要做什么", text: $t.title).font(.system(size: 17)).submitLabel(.done)
                    }
                    TextField("为什么做（可不填）", text: $t.why)
                }.v4Row()
                Section {
                    Toggle("每周重复", isOn: $weekly.animation(Anim.smooth))
                        .accessibilityIdentifier("task.weekly")
                    if weekly {
                        Picker("类型", selection: $weeklyKind) {
                            Text("固定行程").tag(BlockKind.fixed)
                            Text("生活必需").tag(BlockKind.life)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("task.weeklyKind")
                        DayPicker(days: $weekDays)
                        HStack {
                            Button("工作日") { weekDays = [0, 1, 2, 3, 4] }
                            Spacer()
                            Button("周末") { weekDays = [5, 6] }
                            Spacer()
                            Button("每天") { weekDays = Array(0...6) }
                        }
                        .buttonStyle(.borderless).font(.system(size: 14))
                        DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                        DatePicker("结束", selection: minuteBinding($end), displayedComponents: .hourAndMinute)
                        if end <= start { Text("结束要晚于开始").font(V4Font.meta).foregroundStyle(V4.warn) }
                    }
                } footer: {
                    if weekly { Text("每\(AIChatView.weeklyText(weekDays).dropFirst()) \(Cal.hm(start)) 都有，从今天开始。") }
                }.v4Row()
                if !weekly {
                Section {
                    // Build 34：交给别人的事，截止就是验收时间
                    Toggle(t.list == .waiting ? "要验收的时间" : "有截止日期", isOn: $hasDeadline.animation(Anim.smooth))
                    if hasDeadline {
                        DatePicker(t.list == .waiting ? "验收" : "截止", selection: $deadline)
                        // Build 34：续费、缴费这类按周/月/年重复，做完自动出下一期
                        Picker("重复", selection: $t.repeats) {
                            Text("不重复").tag(nil as String?)
                            Text("每周").tag("week" as String?)
                            Text("每月").tag("month" as String?)
                            Text("每年").tag("year" as String?)
                        }
                        .accessibilityIdentifier("task.repeats")
                    }
                } footer: {
                    if hasDeadline, let r = AppStore.repeatText(t.repeats) {
                        Text("\(r)一期。做完这期，下一期自动出现在同一个清单里。")
                    }
                }.v4Row()
                Section {
                    Menu {
                        ForEach(TaskList.allCases.filter { $0 != .someday }, id: \.self) { list in
                            Button(list == .automate ? "自动化" : list.title) { t.list = list; t.personalListID = nil }
                        }
                        ForEach(store.personalLists) { list in
                            Button(list.name) { t.list = .someday; t.personalListID = list.id }
                        }
                    } label: {
                        HStack {
                            Text("放在").foregroundStyle(V4.ink)
                            Spacer()
                            Text(store.personalLists.first(where: { $0.id == t.personalListID })?.name ?? t.list.title)
                                .foregroundStyle(V4.brandInk)
                        }
                    }
                    if !store.data.goals.isEmpty {
                        Picker("关联目标", selection: $t.goalID) {
                            Text("无").tag(nil as UUID?)
                            ForEach(store.data.goals) { goal in Text(goal.title).tag(Optional(goal.id)) }
                        }
                    }
                    if t.list == .waiting {
                        TextField("接单的人（人名；交给 AI 就写 AI）", text: Binding(get: { t.owner ?? "" }, set: { t.owner = $0.isEmpty ? nil : $0 }))
                        Button("复制交办单（发给对方或 AI）") {
                            var s = "请帮我完成：\(t.title)"
                            if !t.why.isEmpty { s += "\n为什么做：\(t.why)" }
                            if let e = t.estimate { s += "\n预计用时：\(Cal.dur(e))" }
                            if hasDeadline { s += "\n最晚完成：" + deadline.formatted(date: .abbreviated, time: .shortened) }
                            s += "\n做完请回我一句结果。"
                            UIPasteboard.general.string = s
                            router.say("交办单已复制", store: store, undoable: false)
                        }
                    }
                    Stepper(value: Binding(get: { t.estimate ?? 0 }, set: { t.estimate = $0 == 0 ? nil : $0 }), in: 0...480, step: 5) {
                        Text(t.estimate.map { "大约要 \(Cal.dur($0))" } ?? "大约要多久（不填）")
                    }
                }.v4Row()
                Section {
                    Toggle("排进日程", isOn: $scheduled.animation(Anim.smooth))
                    if scheduled {
                        DatePicker("哪天", selection: $day, displayedComponents: .date)
                        DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                        DatePicker("结束", selection: minuteBinding($end), displayedComponents: .hourAndMinute)
                        if end <= start { Text("结束要晚于开始").font(V4Font.meta).foregroundStyle(V4.warn) }
                    } else {
                        Button("帮我找一段空闲") {
                            suggestion = store.firstFreeSlot(minutes: max(15, t.estimate ?? 30), before: hasDeadline ? deadline : nil)
                        }
                        if let s = suggestion {
                            let d = Cal.date(s.day)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("空闲：周\(Cal.dayNames[Cal.weekday(d)]) \(Cal.md(d)) \(Cal.hm(s.start))–\(Cal.hm(s.end))").font(V4Font.body)
                                Text("按你的日程空档算出来的，确认才会排上。").font(V4Font.meta).foregroundStyle(V4.t2)
                                Button("就排这里") {
                                    guard store.canSchedule(s, before: hasDeadline ? deadline : nil) else {
                                        suggestion = nil
                                        return
                                    }
                                    day = d; start = s.start; end = s.end
                                    withAnimation(Anim.smooth) { scheduled = true }
                                    suggestion = nil
                                }
                                .fontWeight(.semibold)
                            }
                        }
                    }
                }.v4Row()
                Section {
                    if scheduled {
                        ReminderPicker(reminder: $t.reminder, before: $t.remindBefore)
                    } else {
                        LabeledContent("提醒", value: "排进日程后可设")
                    }
                    if let completion = store.completion("t:" + t.id.uuidString) {
                        LabeledContent("完成信息", value: completion.minutes.map { "实际 " + Cal.dur($0) } ?? "实际未记录")
                    }
                }.v4Row()
                }
                StepsEditorSection(steps: $t.steps, title: weekly && weeklyKind == .life ? "流程（按顺序一步步做）" : "步骤",
                                   checkable: !weekly).v4Row()
                Section("类别") {
                    CategoryChips(selected: t.categoryID, fallback: store.goalCategoryID(store.goal(t.goalID)) ?? store.sameNameCategory(t.title)) { t.categoryID = $0 }
                }.v4Row()
                Section("颜色") { ColorDots(selection: $t.color, fallback: weekly ? Palette.fixed : Palette.task) }.v4Row()
                if !isNew {
                    Section {
                        if t.doneAt != nil {
                            Button(store.completion("t:" + t.id.uuidString)?.minutes == nil ? "补充完成记录" : "编辑完成记录") {
                                router.sheet = .finish(store.occ(for: t))
                            }
                            Button("标记为没做完") {
                                store.uncomplete("t:" + t.id.uuidString)
                                router.say("已取消完成", store: store)
                                dismiss()
                            }
                        }
                        Button("删除这件事", role: .destructive) {
                            if store.deleteTask(t) {
                                router.say("已删除，可撤销", store: store)
                                dismiss()
                            } else {
                                router.say("有关联完成记录或拆分项目，不能直接删除", store: store, undoable: false)
                            }
                        }
                    }.v4Row()
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            // 默认截止按 App 里的「今天」往后 3 天算（不是系统时钟）
            if t.deadline == nil {
                deadline = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.add(store.now, days: 3)) ?? deadline
            }
        }
        .onChange(of: hasDeadline) { suggestion = nil }
        .onChange(of: deadline) { suggestion = nil }
        .onChange(of: t.estimate) { suggestion = nil }
    }

    private func save() {
        var x = t
        x.title = x.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if weekly {
            var b = TemplateBlock(kind: weeklyKind, title: x.title, days: weekDays.sorted(), start: start, end: end)
            b.steps = x.steps.map { $0.map { var s = $0; s.done = false; return s } }
            if !x.emoji.isEmpty && x.emoji != "📝" { b.emoji = x.emoji }
            b.color = x.color
            b.categoryID = x.categoryID
            // 已有的事改成每周固定：换掉原来那件，不留两条
            let old = store.data.tasks.first { $0.id == x.id }
            store.commit("每周固定：" + b.title, upserts: [.block(b)], deletes: old.map { [.task($0)] } ?? [])
            router.say("已设为每周\(weeklyKind == .life ? "生活必需" : "固定")：\(AIChatView.weeklyText(b.days)) \(Cal.hm(start))", store: store)
            dismiss()
            return
        }
        if x.emoji.isEmpty { x.emoji = "📝" }
        x.deadline = hasDeadline ? deadline : nil
        if !hasDeadline { x.repeats = nil }
        if scheduled {
            x.day = Cal.key(day); x.start = start; x.end = end
            if x.personalListID == nil && (x.list == .inbox || x.list == .someday) { x.list = .next }
        } else {
            // 本来在「今天要做」（有日子、没有几点）的，改别的不把它挪出去
            x.day = t.start == nil ? t.day : nil; x.start = nil; x.end = nil
        }
        store.saveTask(x, title: (isNew ? "新事项：" : "修改事项：") + x.title)
        router.say(scheduled ? "已排进 \(Cal.md(day)) \(Cal.hm(start))" : "已保存", store: store)
        dismiss()
    }
}

// MARK: 约定

struct AppointmentEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var a: Appointment
    @State private var day: Date
    private let isNew: Bool

    init(appt: Appointment) {
        _a = State(initialValue: appt)
        _day = State(initialValue: Cal.date(appt.day))
        isNew = appt.title.isEmpty
    }

    var body: some View {
        SheetFrame(title: isNew ? "加一个约定" : "约定", trailing: ("保存", save, !a.title.trimmingCharacters(in: .whitespaces).isEmpty && a.end > a.start)) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        EmojiField(emoji: $a.emoji)
                        TextField("约了什么", text: $a.title).font(.system(size: 17))
                    }
                } footer: { Text("只放在这一天。") }.v4Row()
                Section {
                    DatePicker("哪天", selection: $day, displayedComponents: .date)
                    DatePicker("开始", selection: minuteBinding($a.start), displayedComponents: .hourAndMinute)
                    DatePicker("结束", selection: minuteBinding($a.end), displayedComponents: .hourAndMinute)
                    if a.end <= a.start { Text("结束要晚于开始").font(V4Font.meta).foregroundStyle(V4.warn) }
                }.v4Row()
                Section {
                    ReminderPicker(reminder: $a.reminder, before: $a.remindBefore)
                }.v4Row()
                StepsEditorSection(steps: $a.steps).v4Row()
                Section("类别") {
                    CategoryChips(selected: a.categoryID, fallback: store.sameNameCategory(a.title)) { a.categoryID = $0 }
                }.v4Row()
                Section("颜色") { ColorDots(selection: $a.color, fallback: .appt) }.v4Row()

                if !isNew {
                    Section {
                        Button("删除这个约定", role: .destructive) {
                            store.deleteAppointment(a)
                            router.say("已删除约定", store: store)
                            dismiss()
                        }
                    }.v4Row()
                }
            }
        }
    }

    private func save() {
        var x = a
        x.title = x.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if x.emoji.isEmpty { x.emoji = "📍" }
        x.day = Cal.key(day)
        store.saveAppointment(x)
        let issues = store.day(day).issues.filter { $0.title.contains(x.title) }
        router.say(issues.isEmpty ? "已加到 \(Cal.md(day))" : "已加上，\(issues.count) 处重叠，在计划页看", store: store)
        dismiss()
    }
}

// MARK: 正常周的一段

struct BlockEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var b: TemplateBlock
    private let isNew: Bool

    init(block: TemplateBlock) {
        _b = State(initialValue: block)
        isNew = block.title.isEmpty
    }

    private var isExisting: Bool { store.data.blocks.contains { $0.id == b.id } }

    /// 没选类别时算哪个：固定行程→第一类（工作），生活必需→生活必需，目标时间→目标的类别
    private var blockFallbackCategory: UUID? {
        switch b.kind {
        case .grow: store.goalCategoryID(store.goal(b.goalID))
        case .fixed: store.category(TimeCategory.workID)?.id
        case .life: store.category(TimeCategory.lifeID)?.id
        }
    }

    var body: some View {
        SheetFrame(title: isExisting ? "修改正常周" : "加到正常周",
                   trailing: ("保存", save, !b.title.trimmingCharacters(in: .whitespaces).isEmpty && b.end > b.start && !b.days.isEmpty && (b.kind != .grow || b.goalID != nil))) {
            Form {
                Section {
                    Picker("类型", selection: $b.kind) {
                        ForEach(BlockKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 10) {
                        EmojiField(emoji: $b.emoji)
                        TextField("名称，例如 上班", text: $b.title).font(.system(size: 17))
                    }
                    if b.kind == .grow {
                        Picker("属于哪个目标", selection: $b.goalID) {
                            Text("选一个").tag(UUID?.none)
                            ForEach(store.activeGoals) { g in Text(g.title).tag(UUID?.some(g.id)) }
                        }
                    }
                } footer: {
                    Text(b.kind == .fixed ? "不会被自动挪走。" : b.kind == .life ? "被占用时会提醒你。" : "每周固定给这个目标的时间。")
                }.v4Row()
                Section("类别") {
                    CategoryChips(selected: b.categoryID, fallback: blockFallbackCategory) { b.categoryID = $0 }
                }.v4Row()
                Section("颜色") {
                    ColorDots(selection: $b.color, fallback: b.kind == .fixed ? Palette.fixed : b.kind == .life ? Palette.life : Palette.goal(store.goal(b.goalID)?.color ?? 0))
                }.v4Row()
                Section("每周哪几天") {
                    DayPicker(days: $b.days)
                    HStack {
                        Button("工作日") { b.days = [0, 1, 2, 3, 4] }
                        Spacer()
                        Button("周末") { b.days = [5, 6] }
                        Spacer()
                        Button("每天") { b.days = Array(0...6) }
                    }
                    .buttonStyle(.borderless).font(.system(size: 14))
                }.v4Row()
                Section {
                    DatePicker("开始", selection: minuteBinding($b.start), displayedComponents: .hourAndMinute)
                    DatePicker("结束", selection: minuteBinding($b.end), displayedComponents: .hourAndMinute)
                    if b.end <= b.start { Text("结束要晚于开始（跨夜的睡眠不用加，清醒时间在设置里改）").font(V4Font.meta).foregroundStyle(V4.warn) }
                }.v4Row()
                // Build 35：流程（起床、睡前）：按顺序的几步，每天在今天页一步步打勾
                StepsEditorSection(steps: $b.steps, title: b.kind == .life ? "流程（按顺序一步步做）" : "步骤",
                                   note: "按顺序写下要做的几步（比如 打扫房间、做咖啡、洗澡）。每天在今天页一步步打勾，第二天重新开始。",
                                   checkable: false).v4Row()
                // Build 28：每周固定行程也能直接设闹钟或通知，每周这几天都提醒
                Section {
                    ReminderPicker(reminder: $b.reminder, before: $b.remindBefore,
                                   fallback: b.kind == .grow && Reminders.shared.goalTime && Reminders.shared.notifyEnabled ? .notify : .off,
                                   weekly: true)
                }.v4Row()
                if isExisting {
                    Section {
                        Button("从正常周删掉", role: .destructive) {
                            store.deleteBlock(b)
                            router.say("已删除", store: store)
                            dismiss()
                        }
                    }.v4Row()
                }
            }
        }
    }

    private func save() {
        var x = b
        x.title = x.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if x.emoji.isEmpty { x.emoji = x.kind == .grow ? (store.goal(x.goalID)?.emoji ?? "🎯") : "📌" }
        if x.kind != .grow { x.goalID = nil }
        store.saveBlock(x)
        router.say("正常周已更新，以后每周都按这个排", store: store)
        dismiss()
    }
}

// MARK: 目标

struct GoalEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var g: Goal
    @State private var rules: String

    init(goal: Goal) {
        _g = State(initialValue: goal)
        _rules = State(initialValue: goal.practiceRules.joined(separator: "\n"))
    }

    private var isExisting: Bool { store.data.goals.contains { $0.id == g.id } }

    var body: some View {
        SheetFrame(title: isExisting ? "编辑目标" : "新目标", trailing: ("保存", save, !g.title.trimmingCharacters(in: .whitespaces).isEmpty)) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        EmojiField(emoji: $g.emoji)
                        TextField("一年后想做到什么", text: $g.title, axis: .vertical).font(.system(size: 17))
                    }
                    TextField("什么时候前（例：明年年底前）", text: $g.due)
                    TextField("为什么想做（可不填）", text: $g.why, axis: .vertical)
                }.v4Row()

                Section {
                    ForEach($g.stages) { $s in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("阶段名称", text: $s.title).font(.system(size: 16, weight: .semibold))
                                Text(s.status == .accepted ? "已验收" : s.status == .active ? "进行中" : "未开始").font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                            StageEndField(stage: $s)
                            TextField("每周要做出的成果（例：录 5 段练习）", text: $s.weeklyOutcome).font(V4Font.meta)
                            Stepper("每周 \(s.weeklyTarget) 次", value: $s.weeklyTarget, in: 0...21).font(V4Font.meta)
                            TextField("验收标准（达到了才算这个阶段完成）", text: $s.criteria, axis: .vertical).font(V4Font.meta)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { g.stages.remove(atOffsets: $0) }
                    .onMove { g.stages.move(fromOffsets: $0, toOffset: $1) }
                    Button { g.stages.append(Stage(title: "")) } label: { Label("加一个阶段", systemImage: "plus") }
                } header: { Text("月度阶段") } footer: { Text("做完一个阶段，要你自己点完成。") }.v4Row()

                Section {
                    CategoryChips(selected: g.categoryID, fallback: store.category(TimeCategory.growID)?.id) { g.categoryID = $0 }
                } header: { Text("时间类别") }.v4Row()

                Section {
                    TextField("精进主题（例：公开表达）", text: $g.practiceTheme)
                    TextField("准则，每行一条", text: $rules, axis: .vertical).lineLimit(3...6)
                } header: { Text("每日精进（可不填）") }.v4Row()
            }
        }
    }

    private func save() {
        var x = g
        x.title = x.title.trimmingCharacters(in: .whitespacesAndNewlines)
        x.stages = x.stages.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        x.practiceRules = rules.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let existed = isExisting
        store.saveGoal(x)
        dismiss()
        if existed {
            router.say("目标已保存", store: store)
        } else {
            router.say("目标已建好，去绑每周时间", store: store)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                router.sheet = .goal(x.id)
            }
        }
    }
}

// MARK: 长期方向

struct DirectionEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var d = Direction()

    var body: some View {
        SheetFrame(title: "长期方向", trailing: ("保存", {
            store.saveDirection(Direction(year: d.year, text: d.text.trimmingCharacters(in: .whitespacesAndNewlines)))
            router.say("长期方向已保存", store: store)
            dismiss()
        }, true)) {
            Form {
                Section {
                    Stepper("\(String(d.year)) 年", value: $d.year, in: 2025...2040)
                    TextField("想成为什么样的人，一句话", text: $d.text, axis: .vertical).lineLimit(2...4)
                } footer: { Text("显示在今天页顶部和目标页最上面。") }.v4Row()
            }
        }
        .onAppear { d = store.data.direction; if d.text.isEmpty { d.year = Cal.year(store.now) + 1 } }
    }
}


/// 阶段大概到哪天结束：默认按月选（到几月底），需要时打开「精确到某天」
struct StageEndField: View {
    @Binding var stage: Stage
    @Environment(AppStore.self) private var store

    private var monthChoices: [(Int, Int)] {
        let now = store.now
        return (0..<18).map { i in
            let d = Cal.cal.date(byAdding: .month, value: i, to: now) ?? now
            return (Cal.year(d), Cal.month(d))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("结束").font(V4Font.meta).foregroundStyle(V4.t2)
                Spacer()
                if stage.endByMonth == false, stage.endDate != nil {
                    DatePicker("", selection: Binding(get: { stage.endDate ?? store.now }, set: { stage.endDate = $0 }),
                               displayedComponents: .date)
                        .labelsHidden()
                } else {
                    Menu {
                        ForEach(monthChoices, id: \.1) { y, m in
                            Button(y == Cal.year(store.now) ? "\(m) 月底" : "\(y) 年 \(m) 月底") {
                                stage.endDate = Stage.monthEnd(year: y, month: m)
                                stage.endByMonth = true
                            }
                        }
                        Divider()
                        Button("精确到某天") {
                            stage.endDate = stage.endDate ?? Stage.monthEnd(year: Cal.year(store.now), month: Cal.month(store.now))
                            stage.endByMonth = false
                        }
                        if stage.endDate != nil {
                            Button("不设时间", role: .destructive) { stage.endDate = nil; stage.endByMonth = nil }
                        }
                    } label: {
                        Text(stage.endDate == nil ? (stage.months.isEmpty ? "选到几月底" : stage.months + " · 选日期") : (stage.endLabel ?? ""))
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(V4.brandInk)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(V4.brandSoft, in: Capsule())
                    }
                    .accessibilityIdentifier("stage.end")
                }
            }
            if stage.endByMonth == false, stage.endDate != nil {
                Button("改回按月选") {
                    if let d = stage.endDate { stage.endDate = Stage.monthEnd(year: Cal.year(d), month: Cal.month(d)) }
                    stage.endByMonth = true
                }
                .font(.system(size: 12.5)).foregroundStyle(V4.brandInk)
            }
        }
    }
}
