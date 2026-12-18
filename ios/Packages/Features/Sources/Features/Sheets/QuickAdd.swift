import SwiftUI
import enum DesignSystem.Haptics

/// 在周视图/单日视图的空白处点一下，得到的「日期 + 起点分钟」
struct QuickSlot: Hashable, Sendable {
    var day: String
    var start: Int
    var end: Int? = nil
}

/// 时间 ⇄ 坐标换算与冲突判断（纯函数，便于测试）
enum SlotMath {
    static let snap = 15

    /// 点击位置（距时间轴顶部的 y）→ 当天第几分钟，吸附到 15 分钟，并限制在 [first, 23:45]
    static func minute(forY y: CGFloat, hourHeight: CGFloat, firstHour: Int) -> Int {
        let raw = Double(y / hourHeight) * 60 + Double(firstHour * 60)
        let snapped = Int((raw / Double(snap)).rounded(.down)) * snap
        return max(firstHour * 60, min(23 * 60 + 45, snapped))
    }

    /// 点击位置（距列区域左侧的 x）→ 第几列 0…6；落在空隙或区域外返回 nil
    static func column(forX x: CGFloat, columnWidth: CGFloat, spacing: CGFloat) -> Int? {
        guard x >= 0, columnWidth > 0 else { return nil }
        let stride = columnWidth + spacing
        let i = Int(x / stride)
        guard i >= 0, i < 7 else { return nil }
        return x - CGFloat(i) * stride <= columnWidth ? i : nil
    }

    /// 与 [start, end) 重叠的已有安排
    static func overlaps(_ items: [Occ], start: Int, end: Int) -> [Occ] {
        items.filter { $0.start < end && $0.end > start }
    }

    /// 长按拖动：整块按手指竖向位移平移，吸附 15 分钟，不出 firstHour…24:00
    static func moved(start: Int, end: Int, deltaY: CGFloat, hourHeight: CGFloat, firstHour: Int) -> (Int, Int) {
        let len = end - start
        let raw = start + Int((deltaY / hourHeight * 60).rounded())
        let snapped = Int((Double(raw) / Double(snap)).rounded()) * snap
        let s = min(max(snapped, firstHour * 60), 24 * 60 - len)
        return (s, s + len)
    }

    /// 拖下沿改时长：最短 15 分钟，不过 24:00
    static func resized(start: Int, end: Int, deltaY: CGFloat, hourHeight: CGFloat) -> (Int, Int) {
        let raw = end + Int((deltaY / hourHeight * 60).rounded())
        let snapped = Int((Double(raw) / Double(snap)).rounded()) * snap
        return (start, min(max(snapped, start + snap), 24 * 60))
    }
}

/// 轻量新增：点空白后弹出，日期和时间已带好。
/// 从上到下：目标（点一个就排这个目标）→ 清单里的条目 → 自己写一件（点了才弹键盘）→ 时间。
struct QuickAddSheet: View {
    var slot: QuickSlot
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start: Int
    @State private var minutes = 60
    /// Build 28：加的时候顺手设闹钟
    @State private var alarm = false
    /// Build 29：时间类别（不选就用同名的上一次）
    @State private var cat: UUID?
    /// Build 26：日期也能改（之前只能用点的那天）
    @State private var dayDate: Date
    @State private var asTask = false
    @State private var picked: TaskItem?
    @State private var goalPick: UUID?
    @State private var weekly = false
    @State private var writing = false
    @State private var scope = "all"
    @State private var query = ""
    @State private var appeared = false
    @State private var showAll = false
    @State private var showGoals = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let durations = [15, 30, 45, 60, 90, 120, 180, 240]

    init(slot: QuickSlot) {
        self.slot = slot
        _start = State(initialValue: slot.start)
        _dayDate = State(initialValue: Cal.date(slot.day))
        // 从空闲里点进来时带的是整段空闲的结尾：默认只占 1 小时（空闲更短就用空闲长度），不再一下占满 8 小时
        if let e = slot.end, e > slot.start { _minutes = State(initialValue: max(15, min(e - slot.start, 60))) }
    }

    private var date: Date { dayDate }
    private var dayKey: String { Cal.key(dayDate) }
    private var end: Int { min(24 * 60, start + minutes) }
    private var clashes: [Occ] {
        SlotMath.overlaps(store.day(date).items, start: start, end: end)
            .filter { $0.kind != .life && $0.sourceID != picked?.id }
    }
    /// 这个空档能用多久：从开始点到后面第一个已有安排；后面没安排就到睡前
    private var freeMinutes: Int {
        store.freeMinutes(day: dayKey, start: start, excluding: picked?.id)
    }
    /// 结束时间：改它就改时长（最短 15 分钟，最晚 24:00）
    private var endBinding: Binding<Date> {
        Binding(get: {
            Cal.cal.date(bySettingHour: min(23, end / 60), minute: end >= 24 * 60 ? 59 : end % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            var m = Cal.minute(d)
            if m <= start { m = min(24 * 60, start + 15) }
            minutes = max(15, m - start)
        })
    }
    /// 清单里还没排、没做完、自己能做的条目，放得下的排前面；不截断，列表能一直往下滑
    private func candidates(free: Int) -> [TaskItem] {
        var all = store.data.tasks.filter { $0.doneAt == nil && $0.day == nil && !($0.list == .someday && $0.personalListID == nil) }
        switch scope {
        case "all": break
        case "inbox": all = all.filter { $0.personalListID == nil && $0.list == .inbox }
        case "next": all = all.filter { $0.personalListID == nil && $0.list == .next }
        case "waiting": all = all.filter { $0.personalListID == nil && $0.list == .waiting }
        case "automate": all = all.filter { $0.personalListID == nil && $0.list == .automate }
        default: all = all.filter { $0.personalListID?.uuidString == scope }
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { all = all.filter { $0.title.localizedCaseInsensitiveContains(q) } }
        let fit = all.filter { ($0.estimate ?? 30) <= free }
        let over = all.filter { ($0.estimate ?? 30) > free }
        return Array((fit + over).prefix(60))
    }
    private var scopes: [(String, String)] {
        [("all", "全部"), ("inbox", "收集箱"), ("next", "自己做"), ("waiting", "交给别人"), ("automate", "待自动化")]
            + store.personalLists.map { ($0.id.uuidString, $0.name) }
    }
    private var hasPickable: Bool { !store.data.tasks.filter { $0.doneAt == nil && $0.day == nil }.isEmpty }
    /// Build 26：和别的安排重叠也能保存（只提示），时间由你说了算
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && end > start
    }

    var body: some View {
        let free = freeMinutes
        let all = hasPickable ? candidates(free: free) : []
        let list = showAll ? all : Array(all.prefix(6))
        let overlap = clashes
        SheetFrame(title: "\(Cal.md(date)) 周\(Cal.dayNames[Cal.weekday(date)])", trailing: ("保存", save, canSave)) {
            Form {
                // Build 35：时间压紧：哪天一行，几点到几点和闹钟一行，时长一行
                Section {
                    DatePicker("哪天", selection: $dayDate, displayedComponents: .date)
                        .accessibilityIdentifier("quickadd.day")
                    HStack(spacing: 6) {
                        DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityIdentifier("quickadd.start")
                        Text("–").foregroundStyle(V4.t3)
                        DatePicker("结束", selection: endBinding, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityIdentifier("quickadd.end")
                        Spacer(minLength: 4)
                        Button {
                            alarm.toggle()
                            Feel.haptic(.select)
                            if alarm { Task { @MainActor in _ = await Reminders.shared.enableAlarms() } }
                        } label: {
                            Image(systemName: alarm ? "alarm.fill" : "alarm")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(alarm ? Color.white : V4.t2)
                                .frame(width: 34, height: 34)
                                .background(alarm ? V4.brand : V4.soft, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(alarm ? "到点响闹钟：开" : "到点响闹钟：关")
                        .accessibilityIdentifier("quickadd.alarm")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(durations, id: \.self) { d in
                                Button { Feel.haptic(.select); withAnimation(Anim.quick) { minutes = d } } label: {
                                    Text(Cal.dur(d)).font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(minutes == d ? Color.white : V4.ink)
                                        .padding(.horizontal, 11).frame(height: 30)
                                        .background(minutes == d ? V4.brand : V4.soft, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("quickadd.dur.\(d)")
                            }
                        }
                    }
                    // 重叠只提示一行，照样能保存
                    if !overlap.isEmpty {
                        HStack(spacing: 6) {
                            Circle().fill(V4.warnDot).frame(width: 6, height: 6)
                            Text("和" + overlap.prefix(2).map { "「\($0.title)」" }.joined(separator: "、") + "重叠，会并排显示")
                                .font(V4Font.meta).foregroundStyle(V4.warn).lineLimit(2)
                        }
                        .accessibilityIdentifier("quickadd.conflict")
                    }
                }.v4Row()

                // 先从清单里挑
                if hasPickable {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(scopes, id: \.0) { s in
                                    Button { withAnimation(Anim.quick) { scope = s.0; showAll = false } } label: {
                                        Text(s.1).font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(scope == s.0 ? Color.white : V4.ink)
                                            .padding(.horizontal, 11).frame(height: 28)
                                            .background(scope == s.0 ? V4.brand : V4.soft, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("quickadd.scope." + s.1)
                                }
                            }
                        }
                        if list.isEmpty { Text("这里没有可排的条目").font(V4Font.meta).foregroundStyle(V4.t2) }
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                            candidateRow(c, free: free)
                                .opacity(appeared || reduceMotion ? 1 : 0)
                                .offset(y: appeared || reduceMotion ? 0 : 8)
                                .animation(reduceMotion ? nil : Anim.soft.delay(min(0.3, 0.05 + Double(i) * 0.03)), value: appeared)
                        }
                        if all.count > list.count {
                            Button { withAnimation(Anim.smooth) { showAll = true } } label: {
                                Text("还有 \(all.count - list.count) 件").font(.system(size: 14, weight: .medium)).foregroundStyle(V4.brandInk)
                                    .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 36).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("quickadd.more")
                        }
                    } header: { Text("从清单里选 · 这段空 \(Cal.dur(free))") }.v4Row()
                }

                // 清单里没有，就自己写、排目标或者留作休息
                Section {
                    HStack(spacing: 8) {
                        tile(writing ? "正在写" : "自己写", "square.and.pencil", on: writing, id: "quickadd.write") { startWriting() }
                        if !store.activeGoals.isEmpty {
                            tile("排目标", "scope", on: showGoals || goalPick != nil, id: "quickadd.goals") {
                                withAnimation(Anim.smooth) { showGoals.toggle(); writing = false; focused = false }
                            }
                        }
                        tile("休息", "cup.and.saucer", on: false, id: "quickadd.rest") { saveRest() }
                            .disabled(minutes > free || !overlap.isEmpty)
                            .opacity(minutes > free || !overlap.isEmpty ? 0.45 : 1)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                    if writing {
                        TextField("做什么", text: $title)
                            .font(.system(size: 17))
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit { focused = false }
                            .accessibilityIdentifier("quickadd.title")
                        Picker("类别", selection: $asTask) {
                            Text("约定").tag(false)
                            Text("事项").tag(true)
                        }
                        .pickerStyle(.segmented)
                        Toggle("每周这个时候都有", isOn: $weekly.animation(Anim.smooth))
                            .accessibilityIdentifier("quickadd.writeWeekly")
                    }
                    if showGoals || goalPick != nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(store.activeGoals.enumerated()), id: \.element.id) { i, g in
                                    goalChip(g)
                                        .opacity(appeared || reduceMotion ? 1 : 0)
                                        .animation(reduceMotion ? nil : Anim.soft.delay(Double(i) * 0.04), value: appeared)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        if goalPick != nil {
                            Toggle("每周这个时候都做", isOn: $weekly.animation(Anim.smooth))
                                .accessibilityIdentifier("quickadd.weekly")
                        }
                    }
                    if goalPick == nil && !title.trimmingCharacters(in: .whitespaces).isEmpty {
                        CategoryChips(selected: cat, fallback: picked?.categoryID ?? store.sameNameCategory(title)) { cat = $0 }
                    }
                } header: {
                    Text(hasPickable ? "或者" : "做什么")
                } footer: {
                    if writing && weekly {
                        Text("每周\(Cal.dayNames[Cal.weekday(date)]) \(Cal.hm(start)) 都有，在清单 › 每周固定里改。")
                    }
                }.v4Row()
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: (picked?.id.uuidString ?? "") + (goalPick?.uuidString ?? "")) { Haptics.selection() }
        .onAppear { appeared = true }
    }

    private func startWriting() {
        picked = nil
        goalPick = nil
        showGoals = false
        title = ""
        withAnimation(Anim.smooth) { writing = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            focused = true
        }
    }

    /// 「或者」里的三个小方块：自己写、排目标、休息
    private func tile(_ title: String, _ symbol: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(on ? V4.brandInk : V4.ink)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(on ? V4.brandSoft : V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(id)
    }

    private func goalChip(_ g: Goal) -> some View {
        let p = Palette.goal(g.color)
        let on = goalPick == g.id
        return Button { pickGoal(g) } label: {
            HStack(spacing: 6) {
                Text(g.emoji).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let st = g.activeStage {
                        Text(st.title).font(.system(size: 11)).lineLimit(1).opacity(0.75)
                    }
                }
            }
            .foregroundStyle(on ? p.inkColor() : V4.ink)
            .padding(.horizontal, 12).frame(minHeight: 46)
            .background(on ? p.blockColor() : V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? p.dotColor() : .clear, lineWidth: 1.5))
            .scaleEffect(on ? 1.03 : 1)
            .animation(Anim.soft, value: on)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quickadd.goal.\(g.title)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func candidateRow(_ c: TaskItem, free freeMinutes: Int) -> some View {
        Button { pick(c) } label: {
            HStack(spacing: 8) {
                Text(c.emoji).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.system(size: 15.5)).foregroundStyle(V4.ink)
                    if (c.estimate ?? 30) > freeMinutes {
                        Text("\(Cal.dur(c.estimate ?? 30))，比这段空档（\(Cal.dur(freeMinutes))）长").font(V4Font.meta).foregroundStyle(V4.warn)
                    } else {
                        Text(c.estimate.map { Cal.dur($0) } ?? "没填时长").font(V4Font.meta).foregroundStyle(V4.t2)
                    }
                }
                Spacer()
                if picked?.id == c.id {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(V4.brand)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(picked?.id == c.id ? 0.98 : 1)
            .animation(Anim.soft, value: picked?.id)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quickadd.pick")
    }

    private func pickGoal(_ g: Goal) {
        withAnimation(Anim.smooth) {
            if goalPick == g.id {
                goalPick = nil
                title = ""
                weekly = false
                return
            }
            goalPick = g.id
            picked = nil
            writing = false
            focused = false
            title = g.title
            asTask = true
        }
    }

    private func pick(_ c: TaskItem) {
        withAnimation(Anim.smooth) {
            picked = c
            goalPick = nil
            weekly = false
            writing = false
            focused = false
            title = c.title
            asTask = true
            if let e = c.estimate { minutes = max(15, min(e, 480)) }
        }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, end > start else { return }
        let ring: String? = alarm ? ReminderKind.alarm.rawValue : nil
        let category = cat ?? store.sameNameCategory(name)
        if let gid = goalPick, let g = store.goal(gid) {
            if weekly {
                var b = TemplateBlock(kind: .grow, title: g.title.count > 8 ? String(g.title.prefix(8)) : g.title, emoji: g.emoji,
                                      days: [Cal.weekday(date)], start: start, end: end, goalID: g.id)
                b.reminder = ring
                store.saveBlock(b)
                router.say("已放进正常周：每周\(Cal.dayNames[Cal.weekday(date)]) \(Cal.hm(start))，可撤销", store: store)
                dismiss()
                return
            }
            var t = TaskItem(title: name, emoji: g.emoji)
            t.list = .next
            t.goalID = g.id
            t.estimate = end - start
            if let ring { t.reminder = ring }
            guard store.scheduleTask(t, day: dayKey, start: start, minutes: end - start, allowOverlap: true) else { return }
        } else if writing && weekly {
            var b = TemplateBlock(kind: .fixed, title: name, days: [Cal.weekday(date)], start: start, end: end)
            b.reminder = ring
            b.categoryID = cat
            store.saveBlock(b)
            router.say("已设为每周固定：每周\(Cal.dayNames[Cal.weekday(date)]) \(Cal.hm(start))，可撤销", store: store)
            dismiss()
            return
        } else if let p = picked, p.title == name {
            // 把清单里原来的条目排进来，不新建一条
            var q = p
            if let ring { q.reminder = ring }
            if let cat { q.categoryID = cat }
            guard store.scheduleTask(q, day: dayKey, start: start, minutes: end - start, allowOverlap: true) else { return }
        } else if asTask {
            var t = TaskItem(title: name)
            t.list = .next
            t.estimate = end - start
            t.categoryID = category
            if let ring { t.reminder = ring }
            guard store.scheduleTask(t, day: dayKey, start: start, minutes: end - start, allowOverlap: true) else { return }
        } else {
            var a = Appointment(title: name, day: dayKey, start: start, end: end)
            a.categoryID = category
            if let ring { a.reminder = ring }
            guard store.scheduleAppointment(a, allowOverlap: true) else { return }
        }
        router.say("已加到 \(Cal.md(date)) \(Cal.hm(start))" + (alarm ? "，到点响闹钟" : "") + "，可撤销", store: store)
        dismiss()
    }

    private func saveRest() {
        let rest = Appointment(title: "休息", emoji: "☕️", day: dayKey, start: start, end: end)
        guard store.scheduleAppointment(rest) else { return }
        router.say("已留出 \(Cal.hm(start))–\(Cal.hm(end)) 休息，可撤销", store: store)
        dismiss()
    }
}
