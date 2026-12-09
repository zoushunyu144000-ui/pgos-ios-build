import SwiftUI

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

/// 轻量新增：点空白后弹出，日期和时间已带好，填名字、选时长就能存
struct QuickAddSheet: View {
    var slot: QuickSlot
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start: Int
    @State private var minutes = 30
    @State private var asTask = false
    @State private var picked: TaskItem?
    @State private var scope = "all"
    @State private var query = ""
    @FocusState private var focused: Bool
    private let durations = [15, 30, 45, 60, 90, 120]

    init(slot: QuickSlot) {
        self.slot = slot
        _start = State(initialValue: slot.start)
        if let e = slot.end, e > slot.start { _minutes = State(initialValue: max(15, min(e - slot.start, 480))) }
    }

    private var date: Date { Cal.date(slot.day) }
    private var end: Int { min(24 * 60, start + minutes) }
    private var clashes: [Occ] { SlotMath.overlaps(store.day(date).items, start: start, end: end) }
    /// 这个空档能用多久：从开始点到后面第一个已有安排；后面没安排就到睡前
    private var freeMinutes: Int {
        store.freeMinutes(day: slot.day, start: start, excluding: picked?.id)
    }
    /// 清单里还没排、没做完、自己能做的条目，合适的排前面
    private var candidates: [TaskItem] {
        let free = freeMinutes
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
        return Array((fit + over).prefix(8))
    }
    private var scopes: [(String, String)] {
        [("all", "全部"), ("inbox", "收集箱"), ("next", "自己做"), ("waiting", "交给别人"), ("automate", "待自动化")]
            + store.personalLists.map { ($0.id.uuidString, $0.name) }
    }
    private var hasPickable: Bool { !store.data.tasks.filter { $0.doneAt == nil && $0.day == nil }.isEmpty }
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && end > start
            && minutes <= freeMinutes
            && clashes.filter { $0.sourceID != picked?.id }.isEmpty
    }

    var body: some View {
        SheetFrame(title: "\(Cal.md(date)) 周\(Cal.dayNames[Cal.weekday(date)])", trailing: ("保存", save, canSave)) {
            Form {
                if hasPickable {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(scopes, id: \.0) { s in
                                    Button { scope = s.0 } label: {
                                        Text(s.1).font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(scope == s.0 ? Color.white : V4.ink)
                                            .padding(.horizontal, 11).frame(height: 30)
                                            .background(scope == s.0 ? V4.brand : V4.soft, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("quickadd.scope." + s.1)
                                }
                            }
                        }
                        TextField("搜索条目", text: $query).font(.system(size: 15.5)).accessibilityIdentifier("quickadd.search")
                        if candidates.isEmpty { Text("这里没有可排的条目").font(V4Font.meta).foregroundStyle(V4.t2) }
                        ForEach(candidates) { c in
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
                                    if picked?.id == c.id { Image(systemName: "checkmark").foregroundStyle(V4.brandInk) }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("quickadd.pick")
                        }
                    } header: { Text("这段空 \(Cal.dur(freeMinutes))，从清单里选") } footer: { Text("选了就填进来，可以再改时间；不选就手动新增。") }.v4Row()
                }
                Section {
                    TextField("做什么", text: $title)
                        .font(.system(size: 17))
                        .focused($focused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("quickadd.title")
                    Picker("类别", selection: $asTask) {
                        Text("约定").tag(false)
                        Text("事项").tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(asTask ? "事项会排进这一天这个时段，也出现在清单里。" : "约定只放在这一天，不改正常周。")
                }.v4Row()
                Section {
                    Stepper(value: $start, in: 0...(23 * 60 + 45), step: SlotMath.snap) {
                        HStack {
                            Text("开始")
                            Spacer()
                            Text(Cal.hm(start)).monospacedDigit().foregroundStyle(V4.ink)
                        }
                    }
                    .accessibilityIdentifier("quickadd.start")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(durations, id: \.self) { d in
                                Button { minutes = d } label: {
                                    Text(Cal.dur(d)).font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(minutes == d ? Color.white : V4.ink)
                                        .padding(.horizontal, 12).frame(height: 34)
                                        .background(minutes == d ? V4.brand : V4.soft, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("quickadd.dur.\(d)")
                            }
                        }
                    }
                    HStack {
                        Text("到")
                        Spacer()
                        Text(Cal.hm(end)).monospacedDigit().foregroundStyle(V4.t2)
                    }
                }.v4Row()
                Section {
                    Button {
                        saveRest()
                    } label: {
                        Label("把这段留作休息", systemImage: "cup.and.saucer")
                            .frame(minHeight: V4.touchTarget)
                    }
                    .disabled(minutes > freeMinutes || !clashes.isEmpty)
                    Button("保持空闲") { dismiss() }
                        .frame(minHeight: V4.touchTarget)
                } footer: {
                    Text("保持空闲不会写入任何数据；休息会作为这一天的一次安排，可撤销。")
                }.v4Row()
                if !clashes.isEmpty {
                    Section {
                        ForEach(clashes) { o in
                            HStack(spacing: 8) {
                                Circle().fill(V4.warnDot).frame(width: 7, height: 7)
                                Text("和「\(o.title)」\(Cal.hm(o.start))–\(Cal.hm(o.end)) 重叠")
                                    .font(V4Font.meta).foregroundStyle(V4.warn)
                            }
                        }
                    } footer: {
                        Text("这段时间已有安排，请缩短时长或换一个起点；原安排不会被覆盖。")
                    }.v4Row()
                    .accessibilityIdentifier("quickadd.conflict")
                } else if minutes > freeMinutes {
                    Section {
                        Text("需要 \(Cal.dur(minutes))，这段空闲只有 \(Cal.dur(freeMinutes))。请缩短时长或换一个起点。")
                            .font(V4Font.meta).foregroundStyle(V4.warn)
                    }.v4Row()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func pick(_ c: TaskItem) {
        picked = c
        title = c.title
        asTask = true
        if let e = c.estimate { minutes = max(15, min(e, 480)) }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, end > start else { return }
        if let p = picked, p.title == name {
            // 把清单里原来的条目排进来，不新建一条
            guard store.scheduleTask(p, day: slot.day, start: start, minutes: end - start) else { return }
        } else if asTask {
            var t = TaskItem(title: name)
            t.list = .next
            t.estimate = end - start
            guard store.scheduleTask(t, day: slot.day, start: start, minutes: end - start) else { return }
        } else {
            guard store.scheduleAppointment(Appointment(title: name, day: slot.day, start: start, end: end)) else { return }
        }
        router.say("已加到 \(Cal.md(date)) \(Cal.hm(start))，可撤销", store: store)
        dismiss()
    }

    private func saveRest() {
        let rest = Appointment(title: "休息", emoji: "☕️", day: slot.day, start: start, end: end)
        guard store.scheduleAppointment(rest) else { return }
        router.say("已留出 \(Cal.hm(start))–\(Cal.hm(end)) 休息，可撤销", store: store)
        dismiss()
    }
}
