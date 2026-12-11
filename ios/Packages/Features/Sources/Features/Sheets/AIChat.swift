import enum DesignSystem.Sounds
import SwiftUI

// MARK: 对话记录（只存在手机本地）

/// AI 提议的一件事：已经替你找好了空档（找不到就放收集箱）
struct ChatTask: Codable, Hashable, Identifiable {
    var id = UUID()
    var title: String
    var minutes: Int
    var deadline: Date?
    var day: String?
    var start: Int?
    var end: Int?
    /// 重排时：要挪的原事项
    var moveID: UUID?

    var slot: AISlot? {
        guard let day, let start, let end else { return nil }
        return AISlot(day: day, start: start, end: end)
    }
}

struct ChatMessage: Codable, Identifiable, Hashable {
    enum Role: String, Codable { case me, ai }
    /// 提议卡的状态：还没决定 / 已加上 / 不要了
    enum CardState: String, Codable { case open, added, dropped }
    var id = UUID()
    var role: Role
    var text: String
    var tasks: [ChatTask]? = nil
    var state: CardState? = nil
    var isError: Bool? = nil
}

/// 一直进行的一段对话；「新对话」清空重来。最多留 60 条。
@MainActor @Observable
final class ChatLog {
    static let shared = ChatLog()
    private static let key = "ai.chat.v1"
    var messages: [ChatMessage] = [] { didSet { save() } }

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let m = try? JSONDecoder().decode([ChatMessage].self, from: d) {
            messages = m
        }
    }

    func append(_ m: ChatMessage) {
        messages.append(m)
        if messages.count > 60 { messages.removeFirst(messages.count - 60) }
    }

    func update(_ id: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }

    func reset() { messages = [] }

    private func save() {
        if let d = try? JSONEncoder().encode(messages) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

// MARK: AI 整页对话（照 Tiimo 的 co-planner：一个输入框 + 几个开头 + 提议先给你看，确认才写进日程）

struct AIChatView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var log = ChatLog.shared
    @State private var text = ""
    @State private var busy = false
    @State private var showConnect = false
    @State private var showChanges = false
    @State private var askNew = false
    @FocusState private var typing: Bool
    private var ai: AIAccount { .shared }

    private struct Starter: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }
    private let starters = [
        Starter(id: "dump", title: "理一理脑子里的事", symbol: "brain"),
        Starter(id: "today", title: "排今天", symbol: "sun.max"),
        Starter(id: "goal", title: "拆一个目标", symbol: "target"),
        Starter(id: "reshuffle", title: "今天乱了，帮我重排", symbol: "arrow.triangle.2.circlepath"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if log.messages.isEmpty { greeting }
                        ForEach(log.messages) { m in bubble(m).id(m.id) }
                        if busy {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("想一想…").font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(V4.card, in: RoundedRectangle(cornerRadius: 18))
                            .id("busy")
                            .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, V4.pad).padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: log.messages.count) {
                    withAnimation(Anim.smooth) { proxy.scrollTo(log.messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: busy) { if busy { withAnimation(Anim.smooth) { proxy.scrollTo("busy", anchor: .bottom) } } }
            }
            inputBar
        }
        .background(V4.bg)
        .animation(Anim.smooth, value: busy)
        .sheet(isPresented: $showConnect) { AIConnectSheet() }
        .sheet(isPresented: $showChanges) { RecentChangesSheet() }
        .confirmationDialog("清空这段对话，重新开始？已经加进日程的事不受影响。", isPresented: $askNew, titleVisibility: .visible) {
            Button("新对话", role: .destructive) { withAnimation(Anim.smooth) { log.reset() } }
        }
        .accessibilityIdentifier("ai.page")
    }

    // MARK: 顶栏：新对话 · 标题 · 模型

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { if !log.messages.isEmpty { askNew = true } } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .medium))
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
            }
            .foregroundStyle(log.messages.isEmpty ? V4.t3 : V4.ink)
            .accessibilityLabel("新对话")
            .accessibilityIdentifier("ai.new")
            Text("AI 助手").font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
            Spacer(minLength: 4)
            Button { showChanges = true } label: {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 16, weight: .medium))
                    .frame(width: 36, height: V4.touchTarget)
            }
            .foregroundStyle(V4.t2)
            .accessibilityLabel("最近的修改")
            .accessibilityIdentifier("ai.changes")
            Button { showConnect = true } label: {
                HStack(spacing: 4) {
                    Circle().fill(ai.isConnected ? V4.brand : V4.t3).frame(width: 6, height: 6)
                    Text(modelLabel).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.ink)
                .padding(.horizontal, 10).frame(height: 30)
                .background(V4.soft, in: Capsule())
                .frame(minHeight: V4.touchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ai.model")
        }
        .padding(.horizontal, 12)
    }

    private var modelLabel: String {
        guard ai.isConnected else { return "未连接" }
        let m = ai.model.isEmpty ? "自动" : (ai.model.split(separator: "/").last.map(String.init) ?? ai.model)
        return "\(ai.provider.name) · \(m)"
    }

    // MARK: 开头

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(hello).font(.system(size: 24, weight: .bold)).foregroundStyle(V4.ink)
            Text("说说你想做什么，我先给你一个方案，你点确认才会写进日程，写进去的都能撤销。")
                .font(V4Font.body).foregroundStyle(V4.t2).fixedSize(horizontal: false, vertical: true)
            if !ai.isConnected {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").font(.system(size: 18, weight: .semibold)).foregroundStyle(V4.brand)
                    Text("连接 AI 后可用").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    Spacer(minLength: 0)
                    PillButton(title: "去连接") { showConnect = true }
                        .accessibilityIdentifier("ai.connect")
                }
                .padding(V4.cardInset).v4Card(V4.panelRadius)
            }
            VStack(spacing: 8) {
                ForEach(starters) { s in
                    Button { starter(s.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: s.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk).frame(width: 22)
                            Text(s.title).font(.system(size: 15.5, weight: .medium)).foregroundStyle(V4.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .background(V4.card, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(V4.line))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(!ai.isConnected)
                    .opacity(ai.isConnected ? 1 : 0.45)
                    .accessibilityIdentifier("ai.starter." + s.id)
                }
            }
        }
        .padding(.top, 12)
    }

    private var hello: String {
        let h = Cal.minute(store.now) / 60
        return h < 11 ? "早上好" : h < 14 ? "中午好" : h < 18 ? "下午好" : "晚上好"
    }

    // MARK: 气泡

    @ViewBuilder private func bubble(_ m: ChatMessage) -> some View {
        if m.role == .me {
            HStack {
                Spacer(minLength: 48)
                Text(m.text).font(.system(size: 16)).foregroundStyle(V4.ink)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 18))
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !m.text.isEmpty {
                    Text(m.text).font(.system(size: 16)).foregroundStyle(m.isError == true ? V4.warn : V4.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if let tasks = m.tasks, !tasks.isEmpty { proposal(m, tasks) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(V4.card, in: RoundedRectangle(cornerRadius: 18))
            .padding(.trailing, 24)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityIdentifier("ai.reply")
        }
    }

    private func proposal(_ m: ChatMessage, _ tasks: [ChatTask]) -> some View {
        let isMove = tasks.contains { $0.moveID != nil }
        let state = m.state ?? .open
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(tasks) { t in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(t.slot == nil ? V4.t3 : V4.brand).frame(width: 7, height: 7)
                    Text(t.title).font(.system(size: 15, weight: .medium)).foregroundStyle(V4.ink).lineLimit(2)
                    Spacer(minLength: 8)
                    Text(t.slot?.label ?? (isMove ? "放回收集箱" : "收集箱 · \(Cal.dur(t.minutes))"))
                        .font(.system(size: 12.5)).foregroundStyle(V4.t2).monospacedDigit().multilineTextAlignment(.trailing)
                }
            }
            switch state {
            case .open:
                HStack(spacing: 10) {
                    PillButton(title: isMove ? "这样挪" : "都加上") { confirm(m, tasks) }
                        .accessibilityIdentifier("ai.confirm")
                    PillButton(title: "不要了", kind: .secondary) { log.update(m.id) { $0.state = .dropped } }
                }
                .padding(.top, 4)
            case .added:
                Label(isMove ? "已经挪好" : "已经加上", systemImage: "checkmark").font(V4Font.meta).foregroundStyle(V4.brandInk)
            case .dropped:
                Text("没用这个方案").font(V4Font.meta).foregroundStyle(V4.t3)
            }
        }
        .padding(12)
        .background(V4.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 输入

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(ai.isConnected ? "想做什么，或者哪里卡住了…" : "连接 AI 后可用", text: $text, axis: .vertical)
                .font(.system(size: 16)).focused($typing).lineLimit(1...5)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(V4.card, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(V4.line))
                .disabled(!ai.isConnected)
                .accessibilityIdentifier("ai.input")
            let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Button { send() } label: {
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(empty || busy ? V4.t3 : V4.brand, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(empty || busy || !ai.isConnected)
            .accessibilityLabel("发送")
            .accessibilityIdentifier("ai.send")
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
        .background(V4.bg)
    }

    private func starter(_ id: String) {
        switch id {
        case "dump":
            text = "我脑子里的事：\n"
            typing = true
        case "goal":
            let g = store.activeGoals.first
            text = g.map { "帮我把「\($0.title)」这周要做的拆成几步，排进空闲里" } ?? "帮我把一个目标拆成几步："
            typing = true
        case "today":
            text = "帮我排一下今天剩下的时间"
            send()
        default:
            text = "今天乱了，帮我重排"
            send()
        }
    }

    private func send() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !busy else { return }
        text = ""
        typing = false
        let history = log.messages.suffix(10)
        withAnimation(Anim.smooth) { log.append(ChatMessage(role: .me, text: input)) }
        busy = true
        Task {
            defer { busy = false }
            do {
                let client = try await ai.makeClient()
                let reply = try await ask(client, input, history: Array(history))
                withAnimation(Anim.smooth) { log.append(reply) }
            } catch {
                let msg = (error as? AIError)?.errorDescription ?? AIError.network.errorDescription ?? ""
                withAnimation(Anim.smooth) { log.append(ChatMessage(role: .ai, text: msg, isError: true)) }
            }
        }
    }

    // MARK: 发给 AI

    /// 背景：现在几点、接下来 7 天的空闲、今天还剩的安排、待做的事、进行中的目标、今天错过的事
    private var context: String {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        let m = Cal.minute(now)
        var lines = ["今天 \(Cal.key(now)) 周\(Cal.dayNames[Cal.weekday(now)])，现在 \(Cal.hm(m))。每天 \(Cal.hm(store.awake.0)) 起床，\(Cal.hm(store.awake.1)) 睡觉。"]
        let rest = store.day(now).items.filter { $0.end > m && $0.kind != .life }
        if !rest.isEmpty {
            lines.append("今天还剩的安排：" + rest.prefix(12).map { "\(Cal.hm($0.start))–\(Cal.hm($0.end)) \($0.title)" }.joined(separator: "；"))
        }
        lines.append("接下来 7 天的空闲（至少 30 分钟的）：")
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            var gaps = Schedule.gaps(store.day(d).items, awake: store.awake, min: 30)
            if i == 0 { gaps = gaps.compactMap { g -> (Int, Int)? in g.1 - max(g.0, m) >= 30 ? (max(g.0, m), g.1) : nil } }
            let t = gaps.isEmpty ? "没有" : gaps.map { "\(Cal.hm($0.0))–\(Cal.hm($0.1))" }.joined(separator: "、")
            lines.append("\(Cal.key(d)) 周\(Cal.dayNames[Cal.weekday(d)])：\(t)")
        }
        let todo = store.data.tasks.filter { $0.doneAt == nil && $0.day == nil && ($0.list == .next || $0.list == .inbox) }.prefix(12)
        if !todo.isEmpty {
            lines.append("还没排时间的事：" + todo.map { t in t.title + (t.deadline.map { "（截止 \(Cal.key($0))）" } ?? "") }.joined(separator: "；"))
        }
        let goals = store.activeGoals.prefix(5)
        if !goals.isEmpty {
            lines.append("进行中的目标（越前越优先）：" + goals.map { g in
                var s = g.title
                if let st = g.activeStage {
                    s += "，现在：\(st.title)"
                    if let end = st.endLabel { s += "（\(end)）" }
                    if st.weeklyTarget > 0 { s += "，本周 \(store.outcomeCount(goal: g))/\(st.weeklyTarget)" }
                }
                return s
            }.joined(separator: "；"))
        }
        let missed = missedToday
        if !missed.isEmpty {
            lines.append("今天已经错过的事（编号可用于 move）：" + missed.enumerated().map { i, t in "\(i)：\(t.title)" }.joined(separator: "；"))
        }
        if let mood = store.mood(Cal.key(now)) { lines.append("今天的心情：\(DayMood.names[max(1, min(5, mood.score)) - 1])") }
        return lines.joined(separator: "\n")
    }

    private var missedToday: [TaskItem] {
        let now = Cal.minute(store.now)
        let ids = store.day(store.now).items.filter { $0.kind == .task && $0.end <= now && !store.isDone($0.key) }.map(\.sourceID)
        return ids.compactMap { id in store.data.tasks.first { $0.id == id && $0.doneAt == nil } }
    }

    private func ask(_ c: AIClient, _ input: String, history: [ChatMessage]) async throws -> ChatMessage {
        let sys = """
        你是「精进」App 里的时间管理助手，语气平和、简短，用中文，不说教，不打分，不提连续天数。
        用户想做事、排时间、拆目标、整理脑子里的事、重排今天时，给出具体方案；只是聊天或提问就直接回答。
        reply：给用户看的话，不超过 80 个字。
        tasks：要新加的事，最多 8 件；没有就给 []。每件：title 不超过 15 个字；minutes 5 的倍数（5–240）；
        day 只在用户说了哪天或排今天时填 YYYY-MM-DD，否则 null；start 只在有明确时间时填 HH:MM，否则 null；deadline 有截止才填 YYYY-MM-DD。
        move：重排今天时，把「今天已经错过的事」挪到哪，列表元素 {"i":编号,"day":"YYYY-MM-DD"或null}；不重排就给 []。
        返回 {"reply":"","tasks":[],"move":[]}
        """
        let past = history.map { ($0.role == .me ? "用户：" : "助手：") + $0.text }.joined(separator: "\n")
        let user = context + (past.isEmpty ? "" : "\n\n之前的对话：\n" + past) + "\n\n用户现在说：" + input
        let obj = try await c.json(system: sys, user: user)
        let reply = ((obj["reply"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var taken: [(day: String, start: Int, end: Int)] = []
        var out: [ChatTask] = []

        // 重排：错过的事挪到 AI 说的那天的空闲里，放不下就往后找
        let missed = missedToday
        if let arr = obj["move"] as? [[String: Any]], !missed.isEmpty {
            var seen = Set<Int>()
            for item in arr {
                guard let i = AIAssistView.indices([item["i"] as Any], count: missed.count).first, seen.insert(i).inserted else { continue }
                let t = missed[i]
                let len = AIAssistView.length(t)
                var s: (day: String, start: Int, end: Int)?
                if let day = AIAssistView.day(item["day"]) {
                    let offset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: Cal.date(day)).day ?? 0
                    let dayEnd = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date(day))
                    if offset >= 0, let x = store.firstFreeSlot(minutes: len, before: dayEnd, avoiding: taken, from: offset), x.day == day { s = x }
                }
                if s == nil { s = store.firstFreeSlot(minutes: len, before: t.deadline, avoiding: taken) }
                if let s { taken.append(s) }
                out.append(ChatTask(title: t.title, minutes: len, deadline: t.deadline, day: s?.day, start: s?.start, end: s?.end, moveID: t.id))
            }
        }

        if out.isEmpty, let arr = obj["tasks"] as? [[String: Any]] {
            for t in arr.prefix(8) {
                guard let title = (t["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
                let minutes = AIAssistView.clampMinutes(t["minutes"], fallback: 30, max: 240)
                let deadline = AIAssistView.day(t["deadline"]).map { Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date($0)) ?? Cal.date($0) }
                var slot: (day: String, start: Int, end: Int)?
                if let day = AIAssistView.day(t["day"]) {
                    if let s = AIAssistView.minute(t["start"]) {
                        let want = (day: day, start: s, end: s + minutes)
                        if store.canSchedule(want, before: deadline), !AIAssistView.overlaps(want, taken) { slot = want }
                    }
                    if slot == nil {
                        let offset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: Cal.date(day)).day ?? 0
                        let dayEnd = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date(day))
                        if offset >= 0, let s = store.firstFreeSlot(minutes: minutes, before: dayEnd, avoiding: taken, from: offset), s.day == day { slot = s }
                    }
                    if slot == nil, let s = store.firstFreeSlot(minutes: minutes, before: deadline, avoiding: taken) { slot = s }
                }
                if let slot { taken.append(slot) }
                out.append(ChatTask(title: String(title.prefix(30)), minutes: minutes, deadline: deadline, day: slot?.day, start: slot?.start, end: slot?.end))
            }
        }
        guard !reply.isEmpty || !out.isEmpty else { throw AIError.badReply }
        return ChatMessage(role: .ai, text: reply, tasks: out.isEmpty ? nil : out, state: out.isEmpty ? nil : .open)
    }

    // MARK: 确认写入

    private func confirm(_ m: ChatMessage, _ tasks: [ChatTask]) {
        let slots = tasks.compactMap(\.slot)
        guard slots.allSatisfy({ s in store.canSchedule(s.tuple, before: nil) }) else {
            log.update(m.id) { $0.state = .dropped }
            log.append(ChatMessage(role: .ai, text: "这段时间的空闲已经变了，再跟我说一次，我重新排。", isError: true))
            return
        }
        let isMove = tasks.contains { $0.moveID != nil }
        var ents: [Entity] = []
        for d in tasks {
            if let mid = d.moveID {
                guard var t = store.data.tasks.first(where: { $0.id == mid }) else { continue }
                if let s = d.slot { t.day = s.day; t.start = s.start; t.end = s.end; t.list = .next; t.deferCount = (t.deferCount ?? 0) + 1 }
                else { t.day = nil; t.start = nil; t.end = nil; t.list = .inbox }
                ents.append(.task(t))
            } else {
                var t = TaskItem(title: d.title, list: d.slot == nil ? .inbox : .next)
                t.estimate = d.minutes
                t.deadline = d.deadline
                if let s = d.slot { t.day = s.day; t.start = s.start; t.end = s.end }
                ents.append(.task(t))
            }
        }
        guard !ents.isEmpty else { return }
        _ = store.commit(isMove ? "AI 重排：\(ents.count) 件" : "AI 加上：\(ents.count) 件", upserts: ents)
        Sounds.play(.confirm)
        log.update(m.id) { $0.state = .added }
        router.say(isMove ? "已重排 \(ents.count) 件" : "已加上 \(ents.count) 件", store: store)
    }
}

/// 最近的修改：每一条都能撤销（原来在 AI 页底下，现在收到右上角）
struct RecentChangesSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var askUndo: ChangeSet?

    var body: some View {
        SheetFrame(title: "最近的修改") {
            ScrollView {
                let cs = Array(store.data.changes.prefix(30))
                VStack(alignment: .leading, spacing: 8) {
                    if cs.isEmpty {
                        Text("还没有修改记录").font(V4Font.meta).foregroundStyle(V4.t3)
                    } else {
                        Group16 {
                            ForEach(Array(cs.enumerated()), id: \.element.id) { i, c in
                                if i > 0 { Divider() }
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.title).font(.system(size: 14.5)).foregroundStyle(c.undone ? V4.t3 : V4.ink).strikethrough(c.undone).lineLimit(1)
                                        Text(c.at.formatted(date: .abbreviated, time: .shortened) + (c.records.isEmpty ? "" : " · \(c.records.count) 处"))
                                            .font(V4Font.meta).foregroundStyle(V4.t3)
                                    }
                                    Spacer()
                                    if c.undone {
                                        Text("已撤销").font(V4Font.meta).foregroundStyle(V4.t3)
                                    } else if !c.records.isEmpty {
                                        Button("撤销") {
                                            if store.changedSince(c.id) { askUndo = c } else { store.undo(c.id); router.say("已撤销「\(c.title)」", store: store, undoable: false) }
                                        }
                                        .font(.system(size: 14, weight: .semibold))
                                    }
                                }
                                .frame(minHeight: 50)
                            }
                        }
                    }
                }
                .padding(V4.pad)
            }
        }
        .confirmationDialog("这一条之后又改过，撤销会把它改回修改前的样子。", isPresented: Binding(get: { askUndo != nil }, set: { if !$0 { askUndo = nil } }), titleVisibility: .visible) {
            Button("仍然撤销", role: .destructive) {
                if let c = askUndo { store.undo(c.id); router.say("已撤销「\(c.title)」", store: store, undoable: false) }
            }
        }
    }
}
