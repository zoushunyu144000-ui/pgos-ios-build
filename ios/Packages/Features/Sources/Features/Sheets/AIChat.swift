import enum DesignSystem.Sounds
import SwiftUI

// MARK: 对话记录（只存在手机本地）

/// AI 提议的一处改动：新加一件事、挪一件已有的事、或删掉一件已有的事。
struct ChatTask: Codable, Hashable, Identifiable {
    enum Action: String, Codable { case add, move, delete }
    var id = UUID()
    var title: String
    var minutes: Int
    var deadline: Date?
    var day: String?
    var start: Int?
    var end: Int?
    /// 挪或删时：原来那件事（事项或约定）的 id
    var moveID: UUID?
    /// v5：改动类型；旧记录没有，按 moveID 推断
    var action: Action? = nil
    /// 原来那件是约定（不是事项）
    var isAppt: Bool? = nil
    /// 挪之前 / 删之前的时间
    var fromDay: String? = nil
    var fromStart: Int? = nil
    var fromEnd: Int? = nil
    /// 用户在卡片上取消勾选了这一处
    var off: Bool? = nil

    var kind: Action { action ?? (moveID != nil ? .move : .add) }
    var isOn: Bool { off != true }

    var slot: AISlot? {
        guard let day, let start, let end else { return nil }
        return AISlot(day: day, start: start, end: end)
    }
    var fromSlot: AISlot? {
        guard let fromDay, let fromStart, let fromEnd else { return nil }
        return AISlot(day: fromDay, start: fromStart, end: fromEnd)
    }
}

struct ChatMessage: Codable, Identifiable, Hashable {
    enum Role: String, Codable { case me, ai }
    /// 方案卡的状态：还没决定 / 已改好 / 不要了 / 改好后又撤销了
    enum CardState: String, Codable { case open, added, dropped, undone }
    var id = UUID()
    var role: Role
    var text: String
    var tasks: [ChatTask]? = nil
    var state: CardState? = nil
    var isError: Bool? = nil
    /// v5：AI 回答里的要点（最多 5 条），显示成列表
    var points: [String]? = nil
    /// 确认后那一次修改的 id，用来撤销
    var changeID: UUID? = nil
    /// 出错时，点「重试」要重新发的话
    var retry: String? = nil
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

/// AI 正在回的那段话（边收边显示）
@MainActor @Observable
final class ChatStream {
    var text = ""
    var phase = ""
}

// MARK: AI 整页对话：一个输入框 + 几个开头；AI 的方案先给你看，勾选、确认才写进日程，写进去的随时能撤销

struct AIChatView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var log = ChatLog.shared
    @State private var stream = ChatStream()
    @State private var text = ""
    @State private var busy = false
    @State private var showConnect = false
    @State private var showChanges = false
    @State private var askNew = false
    @State private var askUndo: ChatMessage?
    @FocusState private var typing: Bool
    private var ai: AIAccount { .shared }

    private struct Starter: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
    }
    private let starters = [
        Starter(id: "today", title: "排今天", detail: "把剩下的时间安排好", symbol: "sun.max"),
        Starter(id: "clash", title: "查查这周哪里撞了", detail: "找出重叠，给出挪法", symbol: "rectangle.on.rectangle"),
        Starter(id: "dump", title: "理一理脑子里的事", detail: "说出来，我帮你分好放好", symbol: "tray.and.arrow.down"),
        Starter(id: "goal", title: "拆一个目标", detail: "拆成小步，排进空闲", symbol: "target"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().opacity(log.messages.isEmpty ? 0 : 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if log.messages.isEmpty { greeting }
                        ForEach(log.messages) { m in bubble(m).id(m.id) }
                        if busy { thinking.id("busy") }
                    }
                    .padding(.horizontal, V4.pad).padding(.vertical, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: log.messages.count) {
                    withAnimation(Anim.smooth) { proxy.scrollTo(log.messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: busy) { if busy { withAnimation(Anim.smooth) { proxy.scrollTo("busy", anchor: .bottom) } } }
                .onChange(of: stream.text) { proxy.scrollTo("busy", anchor: .bottom) }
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
        .confirmationDialog("这些事之后又改过，撤销会把它们改回 AI 修改前的样子。",
                            isPresented: Binding(get: { askUndo != nil }, set: { if !$0 { askUndo = nil } }), titleVisibility: .visible) {
            Button("仍然撤销", role: .destructive) { if let m = askUndo { undo(m, force: true) } }
        }
        .accessibilityIdentifier("ai.page")
    }

    // MARK: 顶栏：新对话 · 标题 · 最近的修改 · 模型

    private var topBar: some View {
        HStack(spacing: 6) {
            Button { if !log.messages.isEmpty { askNew = true } } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .medium))
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
            }
            .foregroundStyle(log.messages.isEmpty ? V4.t3 : V4.ink)
            .accessibilityLabel("新对话")
            .accessibilityIdentifier("ai.new")
            Spacer(minLength: 4)
            Button { showConnect = true } label: {
                HStack(spacing: 5) {
                    Circle().fill(ai.isConnected ? V4.brand : V4.t3).frame(width: 6, height: 6)
                    Text(modelLabel).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(V4.t2)
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink)
                .padding(.horizontal, 12).frame(height: 32)
                .background(V4.card, in: Capsule())
                .overlay(Capsule().strokeBorder(V4.line))
                .frame(minHeight: V4.touchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ai.model")
            Spacer(minLength: 4)
            Button { showChanges = true } label: {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 16, weight: .medium))
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
            }
            .foregroundStyle(V4.t2)
            .accessibilityLabel("最近的修改")
            .accessibilityIdentifier("ai.changes")
        }
        .padding(.horizontal, 8)
    }

    private var modelLabel: String {
        guard ai.isConnected else { return "未连接 AI" }
        let m = ai.model.isEmpty ? "自动" : (ai.model.split(separator: "/").last.map(String.init) ?? ai.model)
        return "\(ai.provider.name) · \(m)"
    }

    // MARK: 开头

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(hello).font(.system(size: 28, weight: .semibold, design: .serif)).foregroundStyle(V4.ink)
                Text(summary).font(V4Font.body).foregroundStyle(V4.t2).fixedSize(horizontal: false, vertical: true)
            }
            if !ai.isConnected {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").font(.system(size: 18, weight: .semibold)).foregroundStyle(V4.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("先连接 AI").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                        Text("用 ChatGPT 账号登录，或填一个密钥").font(V4Font.meta).foregroundStyle(V4.t2)
                    }
                    Spacer(minLength: 0)
                    PillButton(title: "去连接") { showConnect = true }
                        .accessibilityIdentifier("ai.connect")
                }
                .padding(V4.cardInset).v4Card(V4.panelRadius)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(starters) { s in
                    Button { starter(s.id) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: s.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(V4.brandInk)
                                .frame(width: 34, height: 34).background(V4.brandSoft, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink).lineLimit(1).minimumScaleFactor(0.85)
                                Text(s.detail).font(.system(size: 12)).foregroundStyle(V4.t2).lineLimit(2)
                            }
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
                        .background(V4.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(V4.line))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(!ai.isConnected)
                    .opacity(ai.isConnected ? 1 : 0.45)
                    .accessibilityIdentifier("ai.starter." + s.id)
                }
            }
            Text("AI 给的方案要你确认才会写进日程，改过的都能撤销。").font(V4Font.meta).foregroundStyle(V4.t3)
        }
        .padding(.top, 8)
    }

    private var hello: String {
        let h = Cal.minute(store.now) / 60
        return h < 11 ? "早上好" : h < 14 ? "中午好" : h < 18 ? "下午好" : "晚上好"
    }

    /// 一句话说今天：还剩几件、还空多少、有没有撞的
    private var summary: String {
        let now = Cal.minute(store.now)
        let items = store.day(store.now).items.filter { $0.kind != .life && $0.kind != .fixed && $0.end > now && !store.isDone($0.key) }
        let free = Schedule.gaps(store.day(store.now).items, awake: store.awake, min: 1).reduce(0) { $0 + max(0, $1.1 - max($1.0, now)) }
        var s = items.isEmpty ? "今天剩下的时间没有安排" : "今天还有 \(items.count) 件事"
        if free > 0 { s += "，空着 " + Cal.dur(free) }
        let clashes = weekClashes.count
        if clashes > 0 { s += "；这周有 \(clashes) 处时间撞了" }
        return s + "。"
    }

    // MARK: 消息

    @ViewBuilder private func bubble(_ m: ChatMessage) -> some View {
        if m.role == .me {
            HStack {
                Spacer(minLength: 56)
                Text(m.text).font(.system(size: 16)).foregroundStyle(V4.ink)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .textSelection(.enabled)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            HStack(alignment: .top, spacing: 10) {
                avatar(error: m.isError == true)
                VStack(alignment: .leading, spacing: 12) {
                    if !m.text.isEmpty {
                        Text(m.text).font(.system(size: 16)).lineSpacing(3)
                            .foregroundStyle(m.isError == true ? V4.warn : V4.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    if let points = m.points, !points.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Circle().fill(V4.brand).frame(width: 5, height: 5).offset(y: -2)
                                    Text(p).font(.system(size: 15)).foregroundStyle(V4.ink).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if let tasks = m.tasks, !tasks.isEmpty { proposal(m, tasks) }
                    if m.isError == true, let again = m.retry {
                        Button { retry(m, again) } label: {
                            Label("重试", systemImage: "arrow.clockwise").font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14).frame(height: 34)
                                .background(V4.card, in: Capsule()).overlay(Capsule().strokeBorder(V4.line))
                        }
                        .buttonStyle(.plain).foregroundStyle(V4.ink)
                        .disabled(busy)
                        .accessibilityIdentifier("ai.retry")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityIdentifier("ai.reply")
        }
    }

    private func avatar(error: Bool) -> some View {
        Image(systemName: error ? "exclamationmark" : "sparkle")
            .font(.system(size: 12, weight: .bold)).foregroundStyle(error ? V4.warn : V4.brandInk)
            .frame(width: 26, height: 26)
            .background(error ? V4.warn.opacity(0.12) : V4.brandSoft, in: Circle())
            .padding(.top, 1)
            .accessibilityHidden(true)
    }

    /// 正在想：AI 的头像 + 已经收到的那段话（一个字一个字出来），还没出字时显示在做什么
    private var thinking: some View {
        HStack(alignment: .top, spacing: 10) {
            avatar(error: false)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
            if stream.text.isEmpty {
                HStack(spacing: 8) {
                    TypingDots()
                    Text(stream.phase).font(V4Font.meta).foregroundStyle(V4.t2)
                }
                .padding(.top, 5)
            } else {
                Text(stream.text).font(.system(size: 16)).lineSpacing(3).foregroundStyle(V4.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .transition(.opacity)
    }

    // MARK: 方案卡：按天分组，每天一条小时间条，每一处都能单独取消勾选

    private func proposal(_ m: ChatMessage, _ tasks: [ChatTask]) -> some View {
        let state = m.state ?? .open
        let on = tasks.filter(\.isOn)
        let groups = proposalGroups(tasks)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("方案").font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.t2)
                ForEach([ChatTask.Action.add, .move, .delete], id: \.self) { a in
                    let n = tasks.filter { $0.kind == a }.count
                    if n > 0 {
                        Text("\(a == .add ? "加" : a == .move ? "挪" : "删") \(n)")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(actionColor(a))
                            .padding(.horizontal, 7).frame(height: 20)
                            .background(actionColor(a).opacity(0.12), in: Capsule())
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)

            ForEach(groups, id: \.key) { g in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(g.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.ink)
                        Spacer()
                    }
                    if let day = g.day { MiniDayBar(store: store, day: day, tasks: g.tasks) }
                    ForEach(g.tasks) { t in row(m, t, editable: state == .open) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                if g.key != groups.last?.key { Divider().padding(.leading, 14) }
            }

            Divider()
            HStack(spacing: 10) {
                switch state {
                case .open:
                    PillButton(title: on.isEmpty ? "没有勾选" : "确认 \(on.count) 处") { confirm(m) }
                        .disabled(on.isEmpty)
                        .accessibilityIdentifier("ai.confirm")
                    PillButton(title: "不要了", kind: .secondary) { withAnimation(Anim.smooth) { log.update(m.id) { $0.state = .dropped } } }
                case .added:
                    Label("已经改好", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.brandInk)
                    Spacer()
                    Button("撤销") { undo(m, force: false) }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink)
                        .frame(minHeight: V4.touchTarget)
                        .accessibilityIdentifier("ai.undo")
                case .dropped:
                    Text("没用这个方案").font(V4Font.meta).foregroundStyle(V4.t3)
                case .undone:
                    Label("已撤销，日程回到原样", systemImage: "arrow.uturn.backward").font(V4Font.meta).foregroundStyle(V4.t2)
                }
                if state != .added { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .background(V4.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(V4.line))
        .animation(Anim.quick, value: tasks)
        .accessibilityIdentifier("ai.proposal")
    }

    private struct ProposalGroup {
        let key: String
        let title: String
        let day: String?
        let tasks: [ChatTask]
    }

    /// 按改动后的那天分组（删掉的按原来那天）；没排上时间的放最后「先放收集箱」
    private func proposalGroups(_ tasks: [ChatTask]) -> [ProposalGroup] {
        func dayOf(_ t: ChatTask) -> String? { t.kind == .delete ? t.fromDay : t.day }
        let days = Array(Set(tasks.compactMap(dayOf))).sorted()
        var out = days.map { d -> ProposalGroup in
            let date = Cal.date(d)
            let today = Cal.key(store.now)
            let title = (d == today ? "今天 · " : d == Cal.key(Cal.add(store.now, days: 1)) ? "明天 · " : "") + "周\(Cal.dayNames[Cal.weekday(date)]) \(Cal.md(date))"
            return ProposalGroup(key: d, title: title, day: d, tasks: tasks.filter { dayOf($0) == d }.sorted { ($0.start ?? $0.fromStart ?? 0) < ($1.start ?? $1.fromStart ?? 0) })
        }
        let loose = tasks.filter { dayOf($0) == nil }
        if !loose.isEmpty { out.append(ProposalGroup(key: "inbox", title: "先放收集箱", day: nil, tasks: loose)) }
        return out
    }

    private func actionColor(_ a: ChatTask.Action) -> Color {
        switch a {
        case .add: V4.brandInk
        case .move: Palette.appt.inkColor()
        case .delete: V4.warn
        }
    }

    private func row(_ m: ChatMessage, _ t: ChatTask, editable: Bool) -> some View {
        Button {
            guard editable else { return }
            withAnimation(Anim.quick) {
                log.update(m.id) { msg in
                    guard let i = msg.tasks?.firstIndex(where: { $0.id == t.id }) else { return }
                    msg.tasks?[i].off = t.isOn ? true : nil
                }
            }
        } label: {
            HStack(alignment: .center, spacing: 10) {
                if editable {
                    Image(systemName: t.isOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20)).foregroundStyle(t.isOn ? V4.brand : V4.t3)
                        .contentTransition(.symbolEffect(.replace))
                }
                Image(systemName: t.kind == .add ? "plus" : t.kind == .move ? "arrow.right" : "trash")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(actionColor(t.kind))
                    .frame(width: 22, height: 22).background(actionColor(t.kind).opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(t.isOn ? V4.ink : V4.t3)
                        .strikethrough(t.kind == .delete || !t.isOn, color: V4.t3)
                        .lineLimit(2)
                    Text(detail(t)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(V4.t2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((t.kind == .add ? "新加：" : t.kind == .move ? "挪：" : "删掉：") + t.title + "，" + detail(t) + (editable ? (t.isOn ? "，已勾选" : "，没勾选") : ""))
    }

    private func detail(_ t: ChatTask) -> String {
        let span: (AISlot) -> String = { "\(Cal.hm($0.start))–\(Cal.hm($0.end))" }
        switch t.kind {
        case .add:
            return t.slot.map(span) ?? "没有合适的空档 · \(Cal.dur(t.minutes))"
        case .delete:
            return t.fromSlot.map { "原来 " + span($0) } ?? "删掉"
        case .move:
            let from = t.fromSlot.map { f -> String in
                f.day == t.day ? span(f) : "周\(Cal.dayNames[Cal.weekday(Cal.date(f.day))]) " + span(f)
            } ?? "原来的时间"
            return from + " → " + (t.slot.map(span) ?? "放回收集箱")
        }
    }

    // MARK: 输入

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(ai.isConnected ? "想做什么，或者哪里卡住了…" : "连接 AI 后可用", text: $text, axis: .vertical)
                .font(.system(size: 16)).focused($typing).lineLimit(1...5)
                .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
                .disabled(!ai.isConnected)
                .accessibilityIdentifier("ai.input")
            let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Button { send() } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(empty || busy ? V4.t3 : V4.ink, in: Circle())
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
            }
            .buttonStyle(.plain)
            .disabled(empty || busy || !ai.isConnected)
            .accessibilityLabel("发送")
            .accessibilityIdentifier("ai.send")
        }
        .padding(.trailing, 2)
        .background(V4.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(V4.line))
        .shadow(color: .black.opacity(0.05), radius: 10, y: 2)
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
        case "clash":
            text = "查查这周哪里撞了，帮我挪开"
            send()
        default:
            text = "帮我排一下今天剩下的时间"
            send()
        }
    }

    private func send() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !busy else { return }
        text = ""
        typing = false
        let history = Array(log.messages.suffix(10))
        withAnimation(Anim.smooth) { log.append(ChatMessage(role: .me, text: input)) }
        run(input, history: history)
    }

    private func retry(_ m: ChatMessage, _ input: String) {
        guard !busy else { return }
        let history = Array(log.messages.prefix { $0.id != m.id }.suffix(10))
        withAnimation(Anim.smooth) { log.messages.removeAll { $0.id == m.id } }
        run(input, history: history)
    }

    /// 发出去；网络断了自动再试一次
    private func run(_ input: String, history: [ChatMessage]) {
        busy = true
        stream.text = ""
        stream.phase = "在看你这周的安排…"
        Task {
            defer { busy = false; stream.text = "" }
            var lastError: Error?
            for attempt in 0..<2 {
                do {
                    if attempt == 1 { stream.phase = "刚才没连上，再试一次…"; stream.text = "" }
                    let client = try await ai.makeClient()
                    stream.phase = "在想方案…"
                    let reply = try await ask(client, input, history: history)
                    withAnimation(Anim.smooth) { log.append(reply) }
                    return
                } catch AIError.network where attempt == 0 {
                    lastError = AIError.network
                    continue
                } catch {
                    lastError = error
                    break
                }
            }
            let msg = (lastError as? AIError)?.errorDescription ?? AIError.network.errorDescription ?? ""
            withAnimation(Anim.smooth) { log.append(ChatMessage(role: .ai, text: msg, isError: true, retry: input)) }
        }
    }

    // MARK: 发给 AI 的背景

    /// 接下来 7 天里能被 AI 挪或删的事（事项和约定），按天、按时间排好；编号就是在数组里的位置
    private var refs: [Occ] {
        let today = Cal.cal.startOfDay(for: store.now)
        return (0..<7).flatMap { i in
            store.day(Cal.add(today, days: i)).items
                .filter { ($0.kind == .task || $0.kind == .appt) && !store.isDone($0.key) }
                .sorted { $0.start < $1.start }
        }
    }

    /// 这周时间重叠的地方（不算吃饭睡觉这类生活块）
    private var weekClashes: [(day: String, a: Occ, b: Occ)] {
        let today = Cal.cal.startOfDay(for: store.now)
        var out: [(day: String, a: Occ, b: Occ)] = []
        for i in 0..<7 {
            let items = store.day(Cal.add(today, days: i)).items.filter { $0.kind != .life && !store.isDone($0.key) }.sorted { $0.start < $1.start }
            for x in 0..<items.count {
                for y in (x + 1)..<max(x + 1, items.count) where items[y].start < items[x].end && items[x].start < items[y].end {
                    if items[x].kind == .fixed && items[y].kind == .fixed { continue }
                    out.append((day: items[x].day, a: items[x], b: items[y]))
                }
            }
        }
        return out
    }

    private func kindName(_ o: Occ) -> String {
        switch o.kind {
        case .appt: "约定"
        case .task: "事项"
        case .fixed: "固定"
        default: o.goalID != nil ? "目标时间" : "安排"
        }
    }

    /// 背景：现在几点、7 天里每天的安排（能改的带编号）、撞了的地方、空闲、没排的事、目标、心情
    private var context: String {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        let m = Cal.minute(now)
        let refs = refs
        var lines = ["今天 \(Cal.key(now)) 周\(Cal.dayNames[Cal.weekday(now)])，现在 \(Cal.hm(m))。每天 \(Cal.hm(store.awake.0)) 起床，\(Cal.hm(store.awake.1)) 睡觉。"]
        lines.append("接下来 7 天的安排（#编号 的是事项或约定，可以挪或删；其他的不能改）：")
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            let items = store.day(d).items.filter { $0.kind != .life }.sorted { $0.start < $1.start }
            let text = items.isEmpty ? "没有" : items.map { o -> String in
                var s = "\(Cal.hm(o.start))–\(Cal.hm(o.end)) \(o.title)（\(kindName(o))"
                if store.isDone(o.key) { s += "，已完成" } else if i == 0 && o.end <= m && o.kind == .task { s += "，已错过" }
                s += "）"
                if let n = refs.firstIndex(where: { $0.id == o.id && $0.day == o.day }) { s = "#\(n) " + s }
                return s
            }.joined(separator: "；")
            lines.append("\(Cal.key(d)) 周\(Cal.dayNames[Cal.weekday(d)])：\(text)")
            let busy = CalendarSync.shared.busy(on: d)
            if !busy.isEmpty {
                lines.append("  其他日历里的事（忙，不能改，排时间要避开）：" + busy.prefix(8).map { "\(Cal.hm($0.start))–\(Cal.hm($0.end)) \($0.title)" }.joined(separator: "；"))
            }
        }
        let clashes = weekClashes
        if !clashes.isEmpty {
            lines.append("时间撞了的地方：" + clashes.prefix(10).map { c in
                "\(c.day) \(c.a.title) 和 \(c.b.title)（\(Cal.hm(max(c.a.start, c.b.start)))–\(Cal.hm(min(c.a.end, c.b.end)))）"
            }.joined(separator: "；"))
        }
        lines.append("每天的空闲（至少 30 分钟）：")
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            var gaps = Schedule.gaps(store.day(d).items, awake: store.awake, min: 30)
            if i == 0 { gaps = gaps.compactMap { g -> (Int, Int)? in g.1 - max(g.0, m) >= 30 ? (max(g.0, m), g.1) : nil } }
            let t = gaps.isEmpty ? "没有" : gaps.map { "\(Cal.hm($0.0))–\(Cal.hm($0.1))" }.joined(separator: "、")
            lines.append("\(Cal.key(d))：\(t)")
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
        if let mood = store.mood(Cal.key(now)) { lines.append("今天的心情：\(DayMood.names[max(1, min(5, mood.score)) - 1])") }
        return lines.joined(separator: "\n")
    }

    // MARK: 发给 AI，并把回答变成方案

    private func ask(_ c: AIClient, _ input: String, history: [ChatMessage]) async throws -> ChatMessage {
        let sys = """
        你是「精进」App 里的时间管理助手。语气平和、简短，用中文，不说教，不打分，不提连续天数。
        用户想排时间、拆目标、整理脑子里的事、重排、查冲突时，给出具体方案；只是聊天或提问就直接回答。
        reply：给用户看的话，不超过 80 个字。
        points：需要分条说明时才给，最多 5 条，每条不超过 25 个字；不需要就给 []。
        tasks：要新加的事，最多 8 件，没有就给 []。每件：title 不超过 15 个字；minutes 是 5 的倍数（5–240）；
        day 只在用户说了哪天或排今天时填 YYYY-MM-DD，否则 null；start 只在有明确时间时填 HH:MM，否则 null；deadline 有截止才填 YYYY-MM-DD。
        changes：要挪或删的已有安排，只能用背景里带 #编号 的，最多 8 处，没有就给 []。
        每处 {"i":编号,"action":"move" 或 "delete","day":"YYYY-MM-DD" 或 null,"start":"HH:MM" 或 null}。
        只有用户明确说不要了、取消了，才用 delete；解决重叠、重排时用 move，挪到空闲里，不要和别的安排重叠。
        返回 {"reply":"","points":[],"tasks":[],"changes":[]}
        """
        let past = history.map { msg -> String in
            var s = (msg.role == .me ? "用户：" : "助手：") + msg.text
            if let t = msg.tasks, !t.isEmpty {
                let done = msg.state == .added ? "（用户确认了）" : msg.state == .open ? "（还没确认）" : "（没采用）"
                s += " [方案\(done)：" + t.map(\.title).joined(separator: "、") + "]"
            }
            return s
        }.joined(separator: "\n")
        let user = context + (past.isEmpty ? "" : "\n\n之前的对话：\n" + past) + "\n\n用户现在说：" + input
        let box = stream
        let obj = try await c.json(system: sys, user: user) { partial in
            Task { @MainActor in box.text = partial }
        }
        let reply = ((obj["reply"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let points = ((obj["points"] as? [Any]) ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(5)
        var taken: [(day: String, start: Int, end: Int)] = []
        var out: [ChatTask] = []
        var busyCache: [String: [(start: Int, end: Int, title: String)]] = [:]

        // 这个时间段放得下吗：在醒着的时间里、不早于现在、不和别的安排（生活块除外）重叠
        func fits(_ s: (day: String, start: Int, end: Int), excluding: UUID?) -> Bool {
            let date = Cal.date(s.day)
            guard s.day == Cal.key(date), date >= Cal.cal.startOfDay(for: store.now), s.end > s.start,
                  s.start >= store.awake.0, s.end <= store.awake.1 else { return false }
            if s.day == Cal.key(store.now), s.start < Cal.minute(store.now) { return false }
            if AIAssistView.overlaps(s, taken) { return false }
            if busyCache[s.day] == nil { busyCache[s.day] = CalendarSync.shared.busy(on: date) }
            if busyCache[s.day]?.contains(where: { $0.start < s.end && s.start < $0.end }) == true { return false }
            return !store.day(date).items.contains { o in
                o.kind != .life && o.sourceID != excluding && !store.isDone(o.key) && o.start < s.end && s.start < o.end
            }
        }

        // 那一天里第一个放得下的空档
        func freeSlot(on day: String, minutes: Int, excluding: UUID?) -> (day: String, start: Int, end: Int)? {
            var t = max(store.awake.0, day == Cal.key(store.now) ? (Cal.minute(store.now) + 14) / 15 * 15 : 0)
            while t + minutes <= store.awake.1 {
                let s = (day: day, start: t, end: t + minutes)
                if fits(s, excluding: excluding) { return s }
                t += 15
            }
            return nil
        }

        // 挪 / 删已有的安排
        let refs = refs
        if let arr = obj["changes"] as? [[String: Any]], !refs.isEmpty {
            var seen = Set<Int>()
            for item in arr.prefix(8) {
                guard let i = AIAssistView.indices([item["i"] as Any], count: refs.count).first, seen.insert(i).inserted else { continue }
                let o = refs[i]
                let isAppt = o.kind == .appt
                let action = (item["action"] as? String) == "delete" ? ChatTask.Action.delete : .move
                var t = ChatTask(title: o.title, minutes: o.end - o.start, deadline: nil, moveID: o.sourceID,
                                 action: action, isAppt: isAppt, fromDay: o.day, fromStart: o.start, fromEnd: o.end)
                if action == .move {
                    let len = o.end - o.start
                    let wantDay = AIAssistView.day(item["day"]) ?? o.day
                    var s: (day: String, start: Int, end: Int)?
                    if let st = AIAssistView.minute(item["start"]) {
                        let want = (day: wantDay, start: st, end: st + len)
                        if fits(want, excluding: o.sourceID), !AIAssistView.overlaps(want, taken) { s = want }
                    }
                    if s == nil { s = freeSlot(on: wantDay, minutes: len, excluding: o.sourceID) }
                    if s == nil, item["day"] == nil || item["day"] is NSNull {
                        let deadline = isAppt ? nil : store.data.tasks.first { $0.id == o.sourceID }?.deadline
                        s = store.firstFreeSlot(minutes: len, before: deadline, avoiding: taken)
                    }
                    // 约定找不到新时间就不挪；事项可以先放回收集箱
                    if s == nil && isAppt { continue }
                    if let s { taken.append(s); t.day = s.day; t.start = s.start; t.end = s.end }
                    if s?.day == o.day && s?.start == o.start { continue }
                }
                out.append(t)
            }
        }

        // 新加的事
        if let arr = obj["tasks"] as? [[String: Any]] {
            for t in arr.prefix(8) {
                guard let title = (t["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
                let minutes = AIAssistView.clampMinutes(t["minutes"], fallback: 30, max: 240)
                let deadline = AIAssistView.day(t["deadline"]).map { Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date($0)) ?? Cal.date($0) }
                var slot: (day: String, start: Int, end: Int)?
                if let day = AIAssistView.day(t["day"]) {
                    if let s = AIAssistView.minute(t["start"]) {
                        let want = (day: day, start: s, end: s + minutes)
                        if fits(want, excluding: nil), !AIAssistView.overlaps(want, taken) { slot = want }
                    }
                    if slot == nil { slot = freeSlot(on: day, minutes: minutes, excluding: nil) }
                    if slot == nil, let s = store.firstFreeSlot(minutes: minutes, before: deadline, avoiding: taken) { slot = s }
                }
                if let slot { taken.append(slot) }
                out.append(ChatTask(title: String(title.prefix(30)), minutes: minutes, deadline: deadline, day: slot?.day, start: slot?.start, end: slot?.end, action: .add))
            }
        }
        guard !reply.isEmpty || !out.isEmpty else { throw AIError.badReply }
        return ChatMessage(role: .ai, text: reply, tasks: out.isEmpty ? nil : out, state: out.isEmpty ? nil : .open,
                           points: points.isEmpty ? nil : Array(points))
    }

    // MARK: 确认写入、撤销

    private func confirm(_ m: ChatMessage) {
        let tasks = (log.messages.first { $0.id == m.id }?.tasks ?? []).filter(\.isOn)
        guard !tasks.isEmpty else { return }
        var ups: [Entity] = []
        var dels: [Entity] = []
        for d in tasks {
            switch d.kind {
            case .add:
                var t = TaskItem(title: d.title, list: d.slot == nil ? .inbox : .next)
                t.estimate = d.minutes
                t.deadline = d.deadline
                if let s = d.slot { t.day = s.day; t.start = s.start; t.end = s.end }
                ups.append(.task(t))
            case .move:
                guard let mid = d.moveID else { continue }
                if d.isAppt == true {
                    guard var a = store.data.appointments.first(where: { $0.id == mid }), let s = d.slot else { continue }
                    a.day = s.day; a.start = s.start; a.end = s.end
                    ups.append(.appointment(a))
                } else {
                    guard var t = store.data.tasks.first(where: { $0.id == mid }) else { continue }
                    if let s = d.slot {
                        let later = (t.day ?? "") < s.day || (t.day == s.day && (t.start ?? 0) < s.start)
                        if later { t.deferCount = (t.deferCount ?? 0) + 1 }
                        t.day = s.day; t.start = s.start; t.end = s.end; t.list = .next
                    } else {
                        t.day = nil; t.start = nil; t.end = nil; t.list = .inbox
                    }
                    ups.append(.task(t))
                }
            case .delete:
                guard let mid = d.moveID else { continue }
                if d.isAppt == true {
                    if let a = store.data.appointments.first(where: { $0.id == mid }) { dels.append(.appointment(a)) }
                } else if let t = store.data.tasks.first(where: { $0.id == mid }) {
                    dels.append(.task(t))
                }
            }
        }
        guard !ups.isEmpty || !dels.isEmpty else {
            log.update(m.id) { $0.state = .dropped }
            log.append(ChatMessage(role: .ai, text: "这些事已经变了，再跟我说一次，我重新看。", isError: true))
            return
        }
        let n = ups.count + dels.count
        let id = store.commit("AI 修改：\(n) 处", upserts: ups, deletes: dels)
        Sounds.play(.confirm)
        withAnimation(Anim.smooth) { log.update(m.id) { $0.state = .added; $0.changeID = id } }
        router.say("已改好 \(n) 处", store: store)
    }

    private func undo(_ m: ChatMessage, force: Bool) {
        guard let id = m.changeID else { return }
        if !force && store.changedSince(id) { askUndo = m; return }
        store.undo(id)
        withAnimation(Anim.smooth) { log.update(m.id) { $0.state = .undone } }
        router.say("已撤销 AI 的修改", store: store, undoable: false)
    }
}

/// 方案卡上的一天：一条细细的时间条，灰色是已有安排，绿色是新加或挪过来的，红框是要删的
private struct MiniDayBar: View {
    let store: AppStore
    let day: String
    let tasks: [ChatTask]

    var body: some View {
        let lo = store.awake.0, hi = max(store.awake.0 + 60, store.awake.1)
        let items = store.day(Cal.date(day)).items.filter { $0.kind != .life }
        let movedAway = Set(tasks.filter { $0.kind != .add }.compactMap(\.moveID))
        GeometryReader { geo in
            let w = geo.size.width
            let x: (Int) -> CGFloat = { CGFloat(min(hi, max(lo, $0)) - lo) / CGFloat(hi - lo) * w }
            ZStack(alignment: .leading) {
                Capsule().fill(V4.soft)
                ForEach(items.filter { !movedAway.contains($0.sourceID) }) { o in
                    RoundedRectangle(cornerRadius: 3).fill(V4.t3.opacity(0.55))
                        .frame(width: max(3, x(o.end) - x(o.start) - 1)).offset(x: x(o.start))
                }
                ForEach(tasks.filter { $0.kind == .delete && $0.fromDay == day && $0.isOn }) { t in
                    RoundedRectangle(cornerRadius: 3).strokeBorder(V4.warn, lineWidth: 1.5)
                        .frame(width: max(4, x(t.fromEnd ?? 0) - x(t.fromStart ?? 0))).offset(x: x(t.fromStart ?? 0))
                }
                ForEach(tasks.filter { $0.kind != .delete && $0.day == day && $0.isOn }) { t in
                    RoundedRectangle(cornerRadius: 3).fill(V4.brand)
                        .frame(width: max(4, x(t.end ?? 0) - x(t.start ?? 0))).offset(x: x(t.start ?? 0))
                }
            }
        }
        .frame(height: 10)
        .overlay(alignment: .bottom) {
            HStack {
                Text(Cal.hm(lo)); Spacer(); Text("12:00"); Spacer(); Text(Cal.hm(hi))
            }
            .font(.system(size: 9)).monospacedDigit().foregroundStyle(V4.t3)
            .offset(y: 12)
        }
        .padding(.bottom, 12)
        .accessibilityHidden(true)
    }
}

/// 三个跳动的小点
private struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(V4.t2)
                        .frame(width: 6, height: 6)
                        .opacity(0.35 + 0.65 * max(0, sin((t * 4) - Double(i) * 0.7)))
                }
            }
        }
        .accessibilityLabel("正在想")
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
