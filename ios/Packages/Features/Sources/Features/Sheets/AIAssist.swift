import enum DesignSystem.Sounds
import SwiftUI

/// 一段时间：哪天、几点到几点（分钟）
struct AISlot: Hashable, Sendable {
    var day: String
    var start: Int
    var end: Int
    var tuple: (day: String, start: Int, end: Int) { (day, start, end) }
    init(day: String, start: Int, end: Int) { self.day = day; self.start = start; self.end = end }
    init(_ t: (day: String, start: Int, end: Int)) { day = t.day; start = t.start; end = t.end }

    var label: String {
        let d = Cal.date(day)
        return "周\(Cal.dayNames[Cal.weekday(d)]) \(Cal.md(d)) \(Cal.hm(start))–\(Cal.hm(end))"
    }
}

/// AI 能帮的 5 件事（照 Tiimo 的思路）：都是先给出方案，你确认后才写进日程，写进去的都能撤销
enum AIMode: String, CaseIterable, Identifiable {
    case plan, split, estimate, reshuffle, next
    var id: String { rawValue }
    var title: String {
        switch self {
        case .plan: "一段话排计划"
        case .split: "拆成小步"
        case .estimate: "估个时间"
        case .reshuffle: "重排今天"
        case .next: "下一件做什么"
        }
    }
    var symbol: String {
        switch self {
        case .plan: "text.badge.plus"
        case .split: "list.bullet.indent"
        case .estimate: "timer"
        case .reshuffle: "arrow.triangle.2.circlepath"
        case .next: "hand.point.right"
        }
    }
    var needsText: Bool { self == .plan || self == .split || self == .estimate }
    var placeholder: String {
        switch self {
        case .plan: "说说这几天要做的事，比如：周五前交报告，明天下午去银行，每天背 20 分钟单词"
        case .split: "哪件事太大、不知道从哪开始？"
        case .estimate: "哪件事想知道大概要多久？"
        case .reshuffle, .next: ""
        }
    }
}

private struct DraftTask: Identifiable {
    let id = UUID()
    var title: String
    var minutes: Int
    var deadline: Date?
    var slot: AISlot?
}

private struct DraftMove: Identifiable {
    var id: UUID { task.id }
    var task: TaskItem
    var slot: AISlot?
}

/// 连上 AI 之后的 AI 页内容
struct AIAssistView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var mode: AIMode = .plan
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    @State private var planDraft: [DraftTask]?
    @State private var splitDraft: (parent: String, steps: [DraftTask])?
    @State private var estimate: (title: String, minutes: Int, reason: String)?
    @State private var moves: (items: [DraftMove], note: String)?
    @State private var pick: (task: TaskItem, reason: String)?
    @State private var skipped: Set<UUID> = []
    @State private var info: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AIMode.allCases) { m in
                        Button { select(m) } label: {
                            Label(m.title, systemImage: m.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 12).frame(minHeight: 36)
                                .foregroundStyle(mode == m ? Color.white : V4.ink)
                                .background(mode == m ? V4.brand : V4.soft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ai.mode." + m.rawValue)
                    }
                }
            }
            .scrollClipDisabled()

            if mode.needsText {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(mode.placeholder, text: $text, axis: .vertical)
                        .font(.system(size: 16)).focused($typing).lineLimit(2...6)
                        .accessibilityIdentifier("ai.input")
                    HStack {
                        Spacer()
                        askButton(title: mode == .plan ? "生成计划" : mode == .split ? "拆一下" : "估一下")
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(V4.cardInset).v4Card(V4.panelRadius)
            } else {
                HStack(spacing: 12) {
                    Text(mode == .reshuffle ? "把今天错过的事挪到后面的空闲里，放不下的挪到明天。" : "从今天和「自己做」里挑一件现在最合适的。")
                        .font(V4Font.meta).foregroundStyle(V4.t2)
                    Spacer(minLength: 0)
                    askButton(title: mode == .reshuffle ? "重排" : "帮我挑")
                }
                .padding(V4.cardInset).v4Card(V4.panelRadius)
            }

            if let error {
                Text(error).font(V4Font.meta).foregroundStyle(V4.warn).accessibilityIdentifier("ai.error")
            }
            if let info {
                Text(info).font(V4Font.meta).foregroundStyle(V4.t2)
            }
            result
        }
        .animation(Anim.smooth, value: busy)
    }

    private func askButton(title: String) -> some View {
        Button { Task { await ask() } } label: {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.small).tint(.white) } else { Image(systemName: "sparkles") }
                Text(busy ? "想一想…" : title)
            }
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).frame(minHeight: 40)
            .background(V4.brand, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier("ai.ask")
    }

    // MARK: 结果卡

    @ViewBuilder private var result: some View {
        if let planDraft {
            resultCard(title: "排了 \(planDraft.filter { $0.slot != nil }.count) 件，\(planDraft.filter { $0.slot == nil }.count) 件先放收集箱") {
                ForEach(planDraft) { d in draftRow(d.title, d.slot?.label ?? "放进收集箱 · \(Cal.dur(d.minutes))") }
            } confirm: { confirmPlan(planDraft) }
        } else if let splitDraft {
            resultCard(title: "「\(splitDraft.parent)」拆成 \(splitDraft.steps.count) 步") {
                ForEach(Array(splitDraft.steps.enumerated()), id: \.element.id) { i, d in
                    draftRow("\(i + 1). \(d.title)", Cal.dur(d.minutes))
                }
            } confirm: { confirmSplit(splitDraft.parent, splitDraft.steps) }
        } else if let estimate {
            VStack(alignment: .leading, spacing: 10) {
                Text("大约要 \(Cal.dur(estimate.minutes))").font(.system(size: 20, weight: .bold)).foregroundStyle(V4.ink)
                if !estimate.reason.isEmpty { Text(estimate.reason).font(V4Font.meta).foregroundStyle(V4.t2) }
                HStack(spacing: 10) {
                    PillButton(title: "排进最近的空档") { scheduleEstimate(estimate) }
                    PillButton(title: "放进收集箱", kind: .secondary) { inboxEstimate(estimate) }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
        } else if let moves {
            resultCard(title: moves.note.isEmpty ? "这样挪" : moves.note) {
                ForEach(moves.items) { m in draftRow(m.task.title, m.slot?.label ?? "放回收集箱") }
            } confirm: { confirmMoves(moves.items) }
        } else if let pick {
            VStack(alignment: .leading, spacing: 10) {
                Text("现在做").font(V4Font.cap).foregroundStyle(V4.t2)
                Text(pick.task.title).font(.system(size: 20, weight: .bold)).foregroundStyle(V4.ink)
                if !pick.reason.isEmpty { Text(pick.reason).font(V4Font.meta).foregroundStyle(V4.t2) }
                HStack(spacing: 10) {
                    PillButton(title: "就做这件") { start(pick.task) }
                    PillButton(title: "换一件", kind: .secondary) {
                        skipped.insert(pick.task.id)
                        Task { await ask() }
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
            .accessibilityIdentifier("ai.pick")
        }
    }

    private func resultCard<Rows: View>(title: String, @ViewBuilder rows: () -> Rows, confirm: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(V4Font.cap).foregroundStyle(V4.t2)
            VStack(alignment: .leading, spacing: 8) { rows() }
            HStack(spacing: 10) {
                PillButton(title: "确认") { confirm() }
                PillButton(title: "不要了", kind: .secondary) { clear() }
            }
            .padding(.top, 4)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).v4Card(16)
        .accessibilityIdentifier("ai.result")
    }

    private func draftRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(V4.ink).lineLimit(2)
            Spacer(minLength: 8)
            Text(detail).font(.system(size: 13)).foregroundStyle(V4.t2).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    // MARK: 发问

    private func select(_ m: AIMode) {
        guard m != mode else { return }
        mode = m
        clear()
        skipped = []
    }

    private func clear() {
        planDraft = nil; splitDraft = nil; estimate = nil; moves = nil; pick = nil
        error = nil; info = nil
    }

    private func ask() async {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        typing = false
        let keepSkipped = mode == .next && pick != nil
        clear()
        if !keepSkipped { skipped = [] }
        busy = true
        defer { busy = false }
        do {
            let client = try await AIAccount.shared.makeClient()
            switch mode {
            case .plan: try await askPlan(client, input)
            case .split: try await askSplit(client, input)
            case .estimate: try await askEstimate(client, input)
            case .reshuffle: try await askReshuffle(client)
            case .next: try await askNext(client)
            }
        } catch {
            self.error = (error as? AIError)?.errorDescription ?? AIError.network.errorDescription
        }
    }

    /// 发给 AI 的背景：今天几号、现在几点、作息，以及接下来 7 天的空闲（不带具体安排的名字）
    private var context: String {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        var lines = ["今天 \(Cal.key(now)) 周\(Cal.dayNames[Cal.weekday(now)])，现在 \(Cal.hm(Cal.minute(now)))。每天 \(Cal.hm(store.awake.0)) 起床，\(Cal.hm(store.awake.1)) 睡觉。",
                     "接下来 7 天的空闲（至少 30 分钟的）："]
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            var gaps = Schedule.gaps(store.day(d).items, awake: store.awake, min: 30)
            if i == 0 {
                let m = Cal.minute(now)
                gaps = gaps.compactMap { g -> (Int, Int)? in g.1 - max(g.0, m) >= 30 ? (max(g.0, m), g.1) : nil }
            }
            let text = gaps.isEmpty ? "没有" : gaps.map { "\(Cal.hm($0.0))–\(Cal.hm($0.1))" }.joined(separator: "、")
            lines.append("\(Cal.key(d)) 周\(Cal.dayNames[Cal.weekday(d)])：\(text)")
        }
        return lines.joined(separator: "\n")
    }

    private func askPlan(_ c: AIClient, _ input: String) async throws {
        let sys = """
        你是时间管理助手。把用户的一段话整理成要做的事，最多 8 件。每件给：
        title：简短中文，不超过 15 个字；minutes：预计分钟数，5 的倍数，5 到 240；
        day：用户提到了哪天才填，格式 YYYY-MM-DD，否则 null；start：用户提到具体时间才填，格式 HH:MM，否则 null；
        deadline：用户提到截止才填，格式 YYYY-MM-DD，否则 null。
        返回 {"tasks":[{"title":"","minutes":30,"day":null,"start":null,"deadline":null}]}
        """
        let obj = try await c.json(system: sys, user: context + "\n\n用户说：" + input)
        guard let arr = obj["tasks"] as? [[String: Any]], !arr.isEmpty else { throw AIError.badReply }
        var taken: [(day: String, start: Int, end: Int)] = []
        var out: [DraftTask] = []
        for t in arr.prefix(8) {
            guard let title = (t["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
            let minutes = Self.clampMinutes(t["minutes"], fallback: 30, max: 240)
            let deadline = Self.day(t["deadline"]).map { Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date($0)) ?? Cal.date($0) }
            var slot: AISlot?
            if let day = Self.day(t["day"]) {
                if let s = Self.minute(t["start"]) {
                    let want = (day: day, start: s, end: s + minutes)
                    if store.canSchedule(want, before: deadline), !Self.overlaps(want, taken) { slot = AISlot(want) }
                }
                if slot == nil {
                    let offset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: Cal.date(day)).day ?? 0
                    let dayEnd = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date(day))
                    if offset >= 0, let s = store.firstFreeSlot(minutes: minutes, before: dayEnd, avoiding: taken, from: offset), s.day == day {
                        slot = AISlot(s)
                    }
                }
            }
            if slot == nil, let s = store.firstFreeSlot(minutes: minutes, before: deadline, avoiding: taken) { slot = AISlot(s) }
            if let slot { taken.append(slot.tuple) }
            out.append(DraftTask(title: String(title.prefix(30)), minutes: minutes, deadline: deadline, slot: slot))
        }
        guard !out.isEmpty else { throw AIError.badReply }
        planDraft = out
    }

    private func askSplit(_ c: AIClient, _ input: String) async throws {
        let sys = """
        你是时间管理助手。把用户说的这件事拆成 3 到 7 个具体的小步骤，每步是一个马上能动手的动作。
        title 不超过 15 个字；minutes 是 5 的倍数，5 到 90。
        返回 {"steps":[{"title":"","minutes":15}]}
        """
        let obj = try await c.json(system: sys, user: "要拆的事：" + input)
        guard let arr = obj["steps"] as? [[String: Any]] else { throw AIError.badReply }
        let steps = arr.prefix(7).compactMap { s -> DraftTask? in
            guard let t = (s["title"] as? String)?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
            return DraftTask(title: String(t.prefix(30)), minutes: Self.clampMinutes(s["minutes"], fallback: 15, max: 90))
        }
        guard !steps.isEmpty else { throw AIError.badReply }
        splitDraft = (String(input.prefix(30)), Array(steps))
    }

    private func askEstimate(_ c: AIClient, _ input: String) async throws {
        let sys = """
        你是时间管理助手。估计完成用户说的这件事大约要多少分钟（5 的倍数，5 到 480），再用一句话说理由，不超过 30 个字。
        返回 {"minutes":60,"reason":""}
        """
        let obj = try await c.json(system: sys, user: "这件事：" + input)
        guard obj["minutes"] != nil else { throw AIError.badReply }
        estimate = (String(input.prefix(30)), Self.clampMinutes(obj["minutes"], fallback: 30, max: 480), (obj["reason"] as? String) ?? "")
    }

    /// 今天已经过了时间、还没做完的「自己做」事项
    private var missedToday: [TaskItem] {
        let now = Cal.minute(store.now)
        let ids = store.day(store.now).items.filter { $0.kind == .task && $0.end <= now && !store.isDone($0.key) }.map(\.sourceID)
        return ids.compactMap { id in store.data.tasks.first { $0.id == id && $0.doneAt == nil } }
    }

    private func askReshuffle(_ c: AIClient) async throws {
        let missed = missedToday
        guard !missed.isEmpty else { info = "今天没有错过的事，不用重排。"; return }
        let list = missed.enumerated().map { i, t in "\(i)：\(t.title)（\(Cal.dur(Self.length(t)))\(t.deadline.map { "，截止 " + Cal.key($0) } ?? "")）" }
        let sys = """
        你是时间管理助手。下面是用户今天错过的事和剩下的空闲。决定哪些今天还要做（按先后排）、哪些挪到明天以后。
        有截止日期、时间短的优先放今天；今天的空闲放不下的挪走。返回 {"today":[序号],"later":[序号],"note":"一句话说明，不超过 25 个字"}
        """
        let obj = try await c.json(system: sys, user: context + "\n\n错过的事：\n" + list.joined(separator: "\n"))
        let todayIdx = Self.indices(obj["today"], count: missed.count)
        let mentioned = Set(todayIdx)
        let laterIdx = Self.indices(obj["later"], count: missed.count).filter { !mentioned.contains($0) }
        let rest = (0..<missed.count).filter { !mentioned.contains($0) && !laterIdx.contains($0) }
        var taken: [(day: String, start: Int, end: Int)] = []
        var out: [DraftMove] = []
        let todayEnd = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: store.now)
        for i in todayIdx {
            let t = missed[i]
            let s = store.firstFreeSlot(minutes: Self.length(t), before: todayEnd, avoiding: taken)
                ?? store.firstFreeSlot(minutes: Self.length(t), before: t.deadline, avoiding: taken, from: 1)
            if let s { taken.append(s) }
            out.append(DraftMove(task: t, slot: s.map { AISlot($0) }))
        }
        for i in laterIdx + rest {
            let t = missed[i]
            let s = store.firstFreeSlot(minutes: Self.length(t), before: t.deadline, avoiding: taken, from: 1)
            if let s { taken.append(s) }
            out.append(DraftMove(task: t, slot: s.map { AISlot($0) }))
        }
        moves = (out, (obj["note"] as? String) ?? "")
    }

    /// 可以挑的：今天还没到点的事、没排时间的「自己做」、有截止的
    private var candidates: [TaskItem] {
        let now = Cal.minute(store.now)
        let todayIDs = store.day(store.now).items.filter { $0.kind == .task && $0.end > now && !store.isDone($0.key) }.map(\.sourceID)
        var seen = Set<UUID>()
        var out: [TaskItem] = []
        let pool = todayIDs.compactMap { id in store.data.tasks.first { $0.id == id } }
            + store.data.tasks.filter { $0.list == .next && $0.day == nil }
            + store.deadlineTasks
        for t in pool where t.doneAt == nil && !skipped.contains(t.id) && seen.insert(t.id).inserted {
            out.append(t)
            if out.count >= 15 { break }
        }
        return out
    }

    private func askNext(_ c: AIClient) async throws {
        let cands = candidates
        guard !cands.isEmpty else { info = skipped.isEmpty ? "现在没有待做的事。" : "没有别的可挑了。"; skipped = []; return }
        let list = cands.enumerated().map { i, t -> String in
            var s = "\(i)：\(t.title)，约 \(Cal.dur(Self.length(t)))"
            if let st = t.start, t.day == Cal.key(store.now) { s += "，今天 \(Cal.hm(st)) 已排" }
            if let d = t.deadline { s += "，截止 " + Cal.key(d) }
            return s
        }
        let sys = """
        你是时间管理助手。从下面的事里挑一件用户现在最该做的。考虑截止日期、现在的空闲放不放得下、先易后难。
        返回 {"pick":序号,"reason":"一句话理由，不超过 30 个字"}
        """
        let obj = try await c.json(system: sys, user: context + "\n\n可以做的事：\n" + list.joined(separator: "\n"))
        let i = Self.indices([obj["pick"] as Any], count: cands.count).first ?? 0
        pick = (cands[i], (obj["reason"] as? String) ?? "")
    }

    // MARK: 确认写入

    private func confirmPlan(_ drafts: [DraftTask]) {
        let slots = drafts.compactMap(\.slot)
        guard slots.allSatisfy({ s in store.canSchedule(s.tuple, before: nil) }) else { expired(); return }
        let tasks = drafts.map { d -> Entity in
            var t = TaskItem(title: d.title, list: d.slot == nil ? .inbox : .next)
            t.estimate = d.minutes
            t.deadline = d.deadline
            if let s = d.slot { t.day = s.day; t.start = s.start; t.end = s.end }
            return .task(t)
        }
        _ = store.commit("AI 排计划：\(drafts.count) 件", upserts: tasks)
        router.say("已加上 \(drafts.count) 件", store: store)
        text = ""
        clear()
    }

    private func confirmSplit(_ parent: String, _ steps: [DraftTask]) {
        // Build 28：原来那件有截止日期的话，拆出来的每一步默认带闹钟（排进日程后到点响）
        let parentDeadline = store.data.tasks.first { $0.title == parent && $0.deadline != nil }?.deadline
        let tasks = steps.enumerated().map { i, d -> Entity in
            var t = TaskItem(title: d.title, list: .next)
            t.estimate = d.minutes
            t.partOf = parent; t.partNo = i + 1; t.partCount = steps.count
            if let parentDeadline { t.deadline = parentDeadline; t.reminder = ReminderKind.alarm.rawValue }
            return .task(t)
        }
        _ = store.commit("AI 拆小步：\(parent)", upserts: tasks)
        router.say("已放进「自己做」：\(steps.count) 步", store: store)
        text = ""
        clear()
    }

    private func scheduleEstimate(_ e: (title: String, minutes: Int, reason: String)) {
        guard let s = store.firstFreeSlot(minutes: e.minutes, before: nil) else {
            error = "接下来三周没有放得下 \(Cal.dur(e.minutes)) 的空档。"
            return
        }
        var t = TaskItem(title: e.title, list: .next)
        t.estimate = e.minutes
        t.day = s.day; t.start = s.start; t.end = s.end
        store.saveTask(t, title: "排期：\(e.title)")
        router.say("已排上 \(AISlot(s).label)", store: store)
        text = ""
        clear()
    }

    private func inboxEstimate(_ e: (title: String, minutes: Int, reason: String)) {
        var t = TaskItem(title: e.title, list: .inbox)
        t.estimate = e.minutes
        store.saveTask(t, title: "收集：\(e.title)")
        router.say("已放进收集箱", store: store)
        text = ""
        clear()
    }

    private func confirmMoves(_ items: [DraftMove]) {
        guard items.compactMap(\.slot).allSatisfy({ s in store.canSchedule(s.tuple, before: nil) }) else { expired(); return }
        let tasks = items.map { m -> Entity in
            var t = m.task
            if let s = m.slot {
                t.day = s.day; t.start = s.start; t.end = s.end; t.list = .next
            } else {
                t.day = nil; t.start = nil; t.end = nil; t.list = .inbox
            }
            return .task(t)
        }
        _ = store.commit("AI 重排今天：\(items.count) 件", upserts: tasks)
        router.say("已重排 \(items.count) 件", store: store)
        clear()
    }

    /// 「就做这件」：今天已排的直接打开；没排的放到现在开始的空闲里
    private func start(_ t: TaskItem) {
        if t.day == Cal.key(store.now), t.start != nil {
            router.sheet = .occ(store.occ(for: t))
            return
        }
        let today = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: store.now)
        guard let s = store.firstFreeSlot(minutes: Self.length(t), before: today) else {
            error = "今天剩下的空闲放不下这件事。"
            return
        }
        var n = t
        n.day = s.day; n.start = s.start; n.end = s.end; n.list = .next
        store.saveTask(n, title: "排期：\(t.title)")
        router.say("已排在 \(Cal.hm(s.start))", store: store)
        clear()
    }

    private func expired() {
        clear()
        error = "空档已经变了，请重新生成一次。"
    }

    // MARK: 解析 AI 回答的小工具

    static func length(_ t: TaskItem) -> Int {
        if let s = t.start, let e = t.end, e > s { return e - s }
        return max(5, t.estimate ?? 30)
    }

    static func number(_ v: Any?) -> Int? {
        if let n = v as? Int { return n }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s.filter(\.isNumber)) }
        return nil
    }

    static func clampMinutes(_ v: Any?, fallback: Int, max hi: Int) -> Int {
        let n = number(v) ?? fallback
        return min(hi, max(5, (n + 4) / 5 * 5))
    }

    static func day(_ v: Any?) -> String? {
        guard let s = v as? String, s.count == 10, Cal.key(Cal.date(s)) == s else { return nil }
        return s
    }

    static func minute(_ v: Any?) -> Int? {
        guard let s = v as? String else { return nil }
        let p = s.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        return p[0] * 60 + p[1]
    }

    static func indices(_ v: Any?, count: Int) -> [Int] {
        let raw = (v as? [Any]) ?? []
        var seen = Set<Int>()
        return raw.compactMap { number($0) }.filter { $0 >= 0 && $0 < count && seen.insert($0).inserted }
    }

    static func overlaps(_ s: (day: String, start: Int, end: Int), _ taken: [(day: String, start: Int, end: Int)]) -> Bool {
        taken.contains { $0.day == s.day && $0.start < s.end && s.start < $0.end }
    }
}

// MARK: 连接 AI（设置里打开）

struct AIConnectSheet: View {
    @Environment(\.openURL) private var openURL
    @State private var chatgptLogin = ChatGPTLogin()
    @State private var login = OpenRouterLogin()
    @State private var busy = false
    @State private var message: String?
    @State private var keyInput = ""
    @State private var codeInput = ""
    @State private var showCode = false
    @State private var testing = false
    private var ai: AIAccount { .shared }

    var body: some View {
        SheetFrame(title: "连接 AI") {
            Form {
                // Build 31：最上面一行先说清现在连没连上、用的哪个模型
                Section {
                    HStack(spacing: 10) {
                        Circle().fill(ai.isConnected ? V4.brand : V4.t3).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ai.isConnected ? "已连接 \(ai.provider.name)" : "还没连接").font(.system(size: 16, weight: .semibold))
                            if ai.isConnected {
                                Text("模型：" + modelName(ai.provider)).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(1)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("ai.status")
                }.v4Row()
                Section {
                    Picker("服务", selection: Binding(get: { ai.provider }, set: { ai.select($0); message = nil; keyInput = "" })) {
                        ForEach(AIProvider.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("ai.provider")
                } footer: {
                    Text(intro)
                }.v4Row()

                switch ai.provider {
                case .chatgpt: chatgptSection
                case .openrouter: openRouterSection
                case .deepseek: keySection(.deepseek, placeholder: "粘贴 DeepSeek 密钥（sk- 开头）", footer: "在 DeepSeek 开放平台的「API keys」页面创建密钥。")
                case .xai: keySection(.xai, placeholder: "粘贴 xAI 密钥（xai- 开头）", footer: "在 xAI 控制台创建密钥。Grok 现在不对别的 App 开放会员账号登录，只能用密钥，按用量另外付费。")
                }

                modelSection

                if ai.isConnected {
                    Section {
                        Button {
                            Task { await test() }
                        } label: {
                            HStack { Text("试一下"); Spacer(); if testing { ProgressView() } }
                        }
                        .disabled(testing)
                        .accessibilityIdentifier("ai.test")
                    } footer: {
                        Text("用 AI 时，会把相关事项的标题和接下来几天的空闲时间发给你选的服务。登录凭证和密钥只存在这台手机的钥匙串里。")
                    }.v4Row()
                }

                if let message {
                    Section { Text(message).font(V4Font.meta).foregroundStyle(V4.t2) }.v4Row()
                }
            }
        }
    }

    private var intro: String {
        switch ai.provider {
        case .chatgpt: "用你的 ChatGPT 账号登录，花的是你 ChatGPT 套餐（Plus / Pro）的额度，不另外收费。"
        case .openrouter: "用 OpenRouter 账号登录，费用从你的 OpenRouter 账户扣，可以用很多家的模型。"
        case .deepseek: "填 DeepSeek 的密钥，费用从你的 DeepSeek 账户扣。"
        case .xai: "填 xAI 的密钥用 Grok，费用从你的 xAI 账户扣。"
        }
    }

    @ViewBuilder private var chatgptSection: some View {
        Section {
            if let c = ai.chatgpt {
                LabeledContent("账号", value: c.email ?? "已登录")
                Button("退出登录", role: .destructive) { ai.disconnect(.chatgpt); message = "已退出" }
            } else {
                Button {
                    Task { await runChatGPT() }
                } label: {
                    HStack {
                        Label("用 ChatGPT 账号登录", systemImage: "person.crop.circle.badge.checkmark")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy)
                .accessibilityIdentifier("ai.login.chatgpt")
            }
        } footer: {
            Text("额度用完要等它恢复；看不到你的聊天记录。")
        }.v4Row()
    }

    @ViewBuilder private var openRouterSection: some View {
        Section {
            if ai.connected(.openrouter) {
                LabeledContent("状态", value: "已登录")
                Button("退出登录", role: .destructive) { ai.disconnect(.openrouter); message = "已退出" }
            } else {
                Button {
                    Task { await runOpenRouter() }
                } label: {
                    HStack {
                        Label("用 OpenRouter 账号登录", systemImage: "person.crop.circle.badge.checkmark")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy)
                .accessibilityIdentifier("ai.login.openrouter")
                Button(showCode ? "收起" : "登录完没跳回来？用授权码") { withAnimation { showCode.toggle() } }
                    .font(.system(size: 14))
                if showCode {
                    Button("打开授权页") { openURL(login.authURL(callback: nil)) }
                    TextField("把网页上的授权码粘贴到这里", text: $codeInput)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("用授权码登录") { Task { await finishOpenRouter(code: codeInput) } }
                        .disabled(codeInput.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
            }
        } footer: {
            Text("登录后会给这台手机发一把只属于你的密钥，默认用量上限 5 美元。")
        }.v4Row()
    }

    private func keySection(_ p: AIProvider, placeholder: String, footer: String) -> some View {
        Section {
            if ai.connected(p) {
                LabeledContent("密钥", value: "已保存")
                Button("删除密钥", role: .destructive) { ai.disconnect(p); message = "已删除" }
            } else {
                SecureField(placeholder, text: $keyInput)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("ai.key." + p.rawValue)
                Button("保存") {
                    let ok = ai.save(key: keyInput, for: p)
                    message = ok ? "已保存，正在读这个密钥能用的模型…" : "没存进钥匙串，再试一次"
                    keyInput = ""
                    if ok {
                        Task {
                            await ai.loadModels(p)
                            message = ai.modelsError[p] ?? "已保存，可以在下面选模型。"
                        }
                    }
                }
                .disabled(keyInput.trimmingCharacters(in: .whitespaces).count < 10)
            }
        } footer: {
            Text(footer)
        }.v4Row()
    }

    @ViewBuilder private var modelSection: some View {
        let p = ai.provider
        if ai.connected(p) {
            Section {
                NavigationLink {
                    AIModelList(provider: p)
                } label: {
                    LabeledContent("模型") {
                        if ai.modelsLoading == p { ProgressView() }
                        else { Text(modelName(p)).lineLimit(1) }
                    }
                }
                .accessibilityIdentifier("ai.modelPicker")
                if let err = ai.modelsError[p] {
                    Text(err).font(V4Font.meta).foregroundStyle(V4.warn)
                }
            } footer: {
                Text("不确定就用默认的。")
            }.v4Row()
            .task(id: p) { if ai.models(p).isEmpty { await ai.loadModels(p) } }
        }
    }

    private func modelName(_ p: AIProvider) -> String {
        if ai.model.isEmpty { return "自动" }
        return ai.models(p).first { $0.slug == ai.model }?.name ?? ai.model
    }

    private func runChatGPT() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let c = try await chatgptLogin.signIn()
            if ai.save(c) {
                ai.select(.chatgpt)
                await ai.loadChatGPTModels()
                if ai.model.isEmpty || !ai.chatgptModels.contains(where: { $0.slug == ai.model }), let first = ai.chatgptModels.first {
                    ai.model = first.slug
                }
                message = "登录成功"
            } else {
                message = "没存进钥匙串，再试一次"
            }
        } catch let e as AIError {
            message = e == .cancelled ? nil : (e == .noPlan ? e.errorDescription : "没有完成登录，可以再试一次。")
        } catch {
            message = "没有完成登录，可以再试一次。"
        }
        chatgptLogin = ChatGPTLogin()
    }

    private func runOpenRouter() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let code = try await login.run()
            await finishOpenRouter(code: code)
        } catch let e as AIError where e == .cancelled {
            message = nil
        } catch {
            message = "没有完成登录。可以再试一次，或者用授权码登录。"
        }
    }

    private func finishOpenRouter(code: String) async {
        busy = true
        defer { busy = false }
        do {
            let key = try await login.exchange(code: code)
            message = ai.save(key: key, for: .openrouter) ? "登录成功" : "没存进钥匙串，再试一次"
            codeInput = ""
            showCode = false
            login = OpenRouterLogin()
        } catch {
            message = (error as? AIError) == .badKey ? "授权码不对或过期了（10 分钟内有效），重新登录一次。" : ((error as? AIError)?.errorDescription ?? "登录失败")
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        do {
            let c = try await ai.makeClient()
            _ = try await c.json(system: "回答 {\"ok\":true}", user: "测试")
            message = "连上了，可以用。"
        } catch {
            message = (error as? AIError)?.errorDescription ?? "没连上"
        }
    }
}


/// 选模型：读到的列表 + 搜索；没找到也可以手动填名字
struct AIModelList: View {
    let provider: AIProvider
    @State private var query = ""
    @State private var custom = ""
    @Environment(\.dismiss) private var dismiss
    private var ai: AIAccount { .shared }

    private var shown: [AIModelOption] {
        let all = ai.models(provider)
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? all : all.filter { $0.slug.lowercased().contains(q) || $0.name.lowercased().contains(q) }
    }

    var body: some View {
        List {
            if ai.modelsLoading == provider {
                HStack { ProgressView(); Text("正在读模型列表…").foregroundStyle(V4.t2) }
            } else if let err = ai.modelsError[provider] {
                Section {
                    Text(err).foregroundStyle(V4.warn)
                    Button("再读一次") { Task { await ai.loadModels(provider) } }
                }
            }
            if !shown.isEmpty {
                Section {
                    ForEach(shown, id: \.slug) { m in
                        Button {
                            ai.model = m.slug
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).foregroundStyle(V4.ink)
                                    if m.name != m.slug { Text(m.slug).font(V4Font.meta).foregroundStyle(V4.t3) }
                                }
                                Spacer()
                                if m.slug == ai.model { Image(systemName: "checkmark").foregroundStyle(V4.brand) }
                                else if m.slug == provider.defaultModel { Text("默认").font(V4Font.meta).foregroundStyle(V4.t3) }
                            }
                        }
                        .accessibilityIdentifier("ai.model." + m.slug)
                    }
                } footer: {
                    Text("共 \(ai.models(provider).count) 个").font(V4Font.meta)
                }
            }
            if provider != .chatgpt {
                Section {
                    TextField("模型名字，比如 \(provider.defaultModel)", text: $custom)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("用这个") {
                        ai.model = custom.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                    }
                    .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: { Text("列表里没有？手动填") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(V4.bg)
        .searchable(text: $query, prompt: "搜索模型")
        .navigationTitle("选模型")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await ai.loadModels(provider) }
        .task { if ai.models(provider).isEmpty { await ai.loadModels(provider) } }
    }
}
