import enum DesignSystem.Sounds
import PhotosUI
import SwiftUI

// MARK: 对话记录（只存在手机本地）

/// AI 提议的一处改动：新加一件事、挪一件已有的事、删掉一件已有的事；
/// v6 起还可以：建每周固定行程（或把已有的事变成固定）、改固定行程的时间、某天不上。
struct ChatTask: Codable, Hashable, Identifiable {
    enum Action: String, Codable { case add, move, delete, weekly, edit, skip, set }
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
    /// v6：原来那件是什么："task" 事项、"appt" 约定、"block" 每周固定行程
    var target: String? = nil
    /// v6：每周哪几天（0 = 周一 … 6 = 周日），改之前是哪几天
    var days: [Int]? = nil
    var fromDays: [Int]? = nil
    /// Build 29：AI 给的时间类别名字（新加的事、新的固定行程）
    var category: String? = nil
    /// Build 31：AI 能设提醒（alarm 闹钟 / notify 通知 / off 不提醒）、提前几分钟、图标、颜色、新名字
    var reminder: String? = nil
    var before: Int? = nil
    var emoji: String? = nil
    var color: Int? = nil
    var rename: String? = nil
    /// Build 32：AI 拆好的步骤（按顺序）
    var steps: [String]? = nil
    /// Build 34：放进哪个清单（名字）、交给谁
    var list: String? = nil
    var owner: String? = nil
    /// Build 34：F 的 skip 是「取消这次」（不是跳过）；edit 只改某一天（fromDay）的时间
    var cancel: Bool? = nil
    var once: Bool? = nil
    var repeats: String? = nil

    /// 这一处顺带改了提醒、图标、颜色、类别、名字、步骤或清单
    var hasExtras: Bool { reminder != nil || emoji != nil || color != nil || rename != nil || steps != nil || list != nil || owner != nil || repeats != nil || (kind == .set && category != nil) }

    var isBlock: Bool { target == "block" }
    var isWeekly: Bool { kind == .weekly || kind == .edit || ((kind == .delete || kind == .set) && isBlock) }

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
    /// v6：AI 说了要改、但 App 没法照做的地方（显示在方案卡下面，不藏起来）
    var notes: [String]? = nil
    /// Build 26：随消息发的图片、文件的名字（显示成小标签）
    var files: [String]? = nil
    /// 从图片、文件里读出来的文字（发给 AI，也留着给后面几轮对话用）
    var extra: String? = nil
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
    /// 方案卡里展开了的那几组（一组超过 4 处时先收起）
    @State private var expanded: Set<String> = []
    @FocusState private var typing: Bool
    /// Build 26：随消息发的图片和文件（在手机上先认出文字）
    @State private var attachments: [ChatAttachment] = []
    @State private var reading = 0
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var photoItems: [PhotosPickerItem] = []
    private var ai: AIAccount { .shared }

    private struct Starter: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        /// 图标底色（Palette.choices 的序号），每张卡一个颜色
        let tint: Int
    }
    private let starters = [
        Starter(id: "today", title: "排今天", detail: "把剩下的时间安排好", symbol: "sun.max", tint: 4),
        Starter(id: "clash", title: "查查这周哪里撞了", detail: "找出重叠，给出挪法", symbol: "rectangle.on.rectangle", tint: 1),
        Starter(id: "dump", title: "理一理脑子里的事", detail: "说出来，我帮你分好放好", symbol: "tray.and.arrow.down", tint: 2),
        Starter(id: "goal", title: "拆一个目标", detail: "拆成小步，排进空闲", symbol: "target", tint: 6),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollViewReader { proxy in
                ScrollView {
                    // 不用 LazyVStack：回复一边出字一边变高时，懒加载会算错高度，屏幕一片白，要上下翻才出来
                    VStack(alignment: .leading, spacing: 22) {
                        if log.messages.isEmpty { greeting }
                        ForEach(log.messages) { m in bubble(m).id(m.id) }
                        if busy { thinking.id("busy") }
                    }
                    .padding(.horizontal, V4.pad).padding(.vertical, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: log.messages.count) {
                    guard let last = log.messages.last else { return }
                    // 等这一帧排好版再滚；AI 的回复从开头看起，自己发的话贴着底部
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(Anim.smooth) { proxy.scrollTo(last.id, anchor: last.role == .me ? .bottom : .top) }
                    }
                }
                .onChange(of: busy) { if busy { withAnimation(Anim.smooth) { proxy.scrollTo("busy", anchor: .bottom) } } }
                .onChange(of: stream.text) { proxy.scrollTo("busy", anchor: .bottom) }
            }
            inputBar
        }
        .background(V4.bg)
        .animation(Anim.smooth, value: busy)
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 4, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            loadPhotos(items)
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: AttachmentReader.fileTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { loadFiles(urls) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { data in
                reading += 1
                Task {
                    defer { reading -= 1 }
                    let a = await AttachmentReader.image(data, name: "照片 \(attachments.count + 1)")
                    attachments.append(a)
                }
            }
            .ignoresSafeArea()
        }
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
            .foregroundStyle(log.messages.isEmpty ? V4.t3 : V4.t2)
            .accessibilityLabel("新对话")
            .accessibilityIdentifier("ai.new")
            Spacer(minLength: 4)
            Button { showConnect = true } label: {
                // Build 32：顶上只是一行字，不再套胶囊框
                HStack(spacing: 4) {
                    Text(modelLabel).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(V4.t3)
                }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(ai.isConnected ? V4.ink : V4.t2)
                .padding(.horizontal, 8)
                .frame(minHeight: V4.touchTarget)
                .contentShape(Rectangle())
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
        // Build 31：顶上只放模型名；没选模型时放服务名
        guard !ai.model.isEmpty else { return ai.provider.name }
        return ai.model.split(separator: "/").last.map(String.init) ?? ai.model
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
            if ai.isConnected {
                // Build 32：开头的几个入口收成一张白卡里的几行，不再是四张彩色方块
                VStack(spacing: 0) {
                    ForEach(starters) { s in
                        starterRow(title: s.title, detail: s.detail, symbol: s.symbol) { starter(s.id) }
                            .accessibilityIdentifier("ai.starter." + s.id)
                        Divider().padding(.leading, 52)
                    }
                    starterRow(title: "发一张课表或行程截图", detail: "照着图里的时间排进日程", symbol: "photo") { showPhotos = true }
                        .accessibilityIdentifier("ai.starter.photo")
                }
                .background(V4.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            Text("AI 给的方案要你确认才会写进日程，改过的都能撤销。").font(V4Font.meta).foregroundStyle(V4.t3)
        }
        .padding(.top, 8)
    }

    private func starterRow(title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 16, weight: .regular)).foregroundStyle(V4.t2)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15.5, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(V4.t3).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.t3)
            }
            .padding(.horizontal, 16).frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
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
                VStack(alignment: .trailing, spacing: 6) {
                    if let files = m.files, !files.isEmpty {
                        ForEach(Array(files.enumerated()), id: \.offset) { _, f in
                            Label(f, systemImage: "paperclip").font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t2)
                                .lineLimit(1)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(V4.soft, in: Capsule())
                        }
                    }
                    Text(m.text).font(.system(size: 16)).foregroundStyle(V4.ink)
                        .padding(.horizontal, 15).padding(.vertical, 10)
                        .background(V4.soft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .textSelection(.enabled)
                }
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            HStack(alignment: .top, spacing: 0) {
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
                                    Circle().fill(V4.t3).frame(width: 4, height: 4).offset(y: -3)
                                    Text(p).font(.system(size: 15)).foregroundStyle(V4.ink).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if let tasks = m.tasks, !tasks.isEmpty { proposal(m, tasks) }
                    if let notes = m.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(notes.prefix(5).enumerated()), id: \.offset) { _, n in
                                Label(n, systemImage: "exclamationmark.circle")
                                    .font(.system(size: 13)).foregroundStyle(V4.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityIdentifier("ai.notes")
                    }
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

    /// 正在想：AI 的头像 + 已经收到的那段话（一个字一个字出来），还没出字时显示在做什么
    private var thinking: some View {
        HStack(alignment: .top, spacing: 0) {
            if stream.text.isEmpty {
                HStack(spacing: 8) {
                    TypingDots()
                    Text(stream.phase).font(V4Font.meta).foregroundStyle(V4.t2)
                }
            } else {
                Text(stream.text).font(.system(size: 16)).lineSpacing(3).foregroundStyle(V4.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .transition(.opacity)
    }

    // MARK: 方案卡：按天分组，每天一条小时间条，每一处都能单独取消勾选

    @ViewBuilder private func proposal(_ m: ChatMessage, _ tasks: [ChatTask]) -> some View {
        let state = m.state ?? .open
        if state == .open {
            openProposal(m, tasks)
        } else {
            settledProposal(m, tasks, state)
        }
    }

    /// Build 32：改好了、撤销了、不要了的方案只剩一行，对话里不再堆一张张大卡
    private func settledProposal(_ m: ChatMessage, _ tasks: [ChatTask], _ state: ChatMessage.CardState) -> some View {
        let on = tasks.filter(\.isOn)
        let names = on.prefix(2).map(\.title).joined(separator: "、") + (on.count > 2 ? " 等 \(on.count) 处" : "")
        return HStack(spacing: 8) {
            switch state {
            case .added:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(V4.brand)
                Text("已经改好 · " + names).foregroundStyle(V4.ink).lineLimit(1)
                Spacer(minLength: 6)
                Button("撤销") { undo(m, force: false) }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.t2)
                    .frame(minHeight: V4.touchTarget)
                    .accessibilityIdentifier("ai.undo")
            case .undone:
                Image(systemName: "arrow.uturn.backward").foregroundStyle(V4.t3)
                Text("已撤销，日程回到原样").foregroundStyle(V4.t2).lineLimit(1)
                Spacer(minLength: 0)
            default:
                Text("没用这个方案").foregroundStyle(V4.t3)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 14, weight: .medium))
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(minHeight: 46)
        .background(V4.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ai.proposal")
    }

    /// 等确认的方案：白底一张，不描边；一天一组，每一处一行，点一下取消勾选
    private func openProposal(_ m: ChatMessage, _ tasks: [ChatTask]) -> some View {
        let on = tasks.filter(\.isOn)
        let groups = proposalGroups(tasks)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.key) { g in
                let key = m.id.uuidString + g.key
                let folded = g.tasks.count > 4 && !expanded.contains(key)
                VStack(alignment: .leading, spacing: 4) {
                    Text(g.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(V4.t3)
                        .padding(.bottom, 2)
                    if let day = g.day, g.tasks.filter({ $0.start != nil || $0.fromStart != nil }).count >= 2 {
                        MiniDayBar(store: store, day: day, tasks: g.tasks).padding(.bottom, 4)
                    }
                    ForEach(folded ? Array(g.tasks.prefix(3)) : g.tasks) { t in row(m, t, editable: true) }
                    if folded {
                        Button {
                            Feel.haptic(.select)
                            withAnimation(Anim.smooth) { _ = expanded.insert(key) }
                        } label: {
                            Label("还有 \(g.tasks.count - 3) 处", systemImage: "chevron.down")
                                .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t2)
                                .frame(minHeight: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ai.more")
                    }
                }
                .padding(.horizontal, 16).padding(.top, 14)
            }
            HStack(spacing: 10) {
                PillButton(title: on.isEmpty ? "没有勾选" : (tasks.count == 1 ? "确认" : "确认 \(on.count) 处")) { confirm(m) }
                    .disabled(on.isEmpty)
                    .accessibilityIdentifier("ai.confirm")
                PillButton(title: "不要了", kind: .secondary) { withAnimation(Anim.smooth) { log.update(m.id) { $0.state = .dropped } } }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 14)
        }
        .background(V4.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(Anim.quick, value: tasks)
        .accessibilityIdentifier("ai.proposal")
    }

    private struct ProposalGroup {
        let key: String
        let title: String
        let day: String?
        let tasks: [ChatTask]
    }

    /// 每天一组（按改动后的那天，删掉的、这天不上的按原来那天）；然后「每周固定」；没定哪天的放最后「收集箱」
    private func proposalGroups(_ tasks: [ChatTask]) -> [ProposalGroup] {
        func dayOf(_ t: ChatTask) -> String? {
            if t.isWeekly { return nil }
            return t.kind == .delete || t.kind == .skip || t.kind == .set ? t.fromDay : t.day
        }
        let days = Array(Set(tasks.compactMap(dayOf))).sorted()
        var out = days.map { d -> ProposalGroup in
            let date = Cal.date(d)
            let today = Cal.key(store.now)
            // 不写「今天 / 明天」：旧消息过了半夜再看会说错，只写星期和日期
            let title = "周\(Cal.dayNames[Cal.weekday(date)]) \(Cal.md(date))" + (d < today ? "（已过）" : "")
            let ts = tasks.filter { dayOf($0) == d }
            func hasTime(_ t: ChatTask) -> Bool { t.kind == .delete || t.kind == .skip || t.kind == .set ? t.fromStart != nil : t.start != nil }
            let timed = ts.filter(hasTime)
                .sorted { ($0.start ?? $0.fromStart ?? 0) < ($1.start ?? $1.fromStart ?? 0) }
            let listed = ts.filter { !hasTime($0) }
            return ProposalGroup(key: d, title: title, day: d, tasks: timed + listed)
        }
        let weekly = tasks.filter(\.isWeekly)
        if !weekly.isEmpty { out.append(ProposalGroup(key: "weekly", title: "每周固定", day: nil, tasks: weekly)) }
        let loose = tasks.filter { !$0.isWeekly && dayOf($0) == nil }
        if !loose.isEmpty {
            let onlyInbox = loose.allSatisfy { $0.kind == .add || $0.kind == .move || $0.kind == .delete }
            out.append(ProposalGroup(key: "inbox", title: onlyInbox ? "收集箱" : "其他", day: nil, tasks: loose))
        }
        return out
    }

    static func chip(_ a: ChatTask.Action) -> String {
        switch a {
        case .add: "加"
        case .move: "挪"
        case .delete: "删"
        case .weekly: "固定"
        case .edit: "改"
        case .skip: "不上"
        case .set: "改"
        }
    }

    private func actionColor(_ a: ChatTask.Action) -> Color {
        switch a {
        case .add, .weekly: V4.brandInk
        case .move, .edit: Palette.appt.inkColor()
        case .delete: V4.warn
        case .skip: V4.t2
        case .set: Palette.appt.inkColor()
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
                        .font(.system(size: 19)).foregroundStyle(t.isOn ? V4.brand : V4.t3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 22)
                }
                Glyph(emoji: rowEmoji(t), tint: V4.soft, size: 30)
                    .opacity(t.isOn ? 1 : 0.5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(t.isOn ? V4.ink : V4.t3)
                        .strikethrough(t.kind == .delete || !t.isOn, color: V4.t3)
                        .lineLimit(2)
                    (Text(Self.chip(t.kind) + "  ").foregroundStyle(actionColor(t.kind)).fontWeight(.semibold)
                     + Text(detail(t)).foregroundStyle(V4.t2))
                        .font(.system(size: 12.5)).monospacedDigit()
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.chip(t.kind) + "：" + t.title + "，" + detail(t) + (editable ? (t.isOn ? "，已勾选" : "，没勾选") : ""))
    }

    /// 方案里每一处显示的图标：AI 给的 → 原来那件的 → 按名字配
    private func rowEmoji(_ t: ChatTask) -> String {
        if let e = t.emoji { return e }
        if let id = t.moveID {
            if let x = store.data.tasks.first(where: { $0.id == id }) { return Icons.shown(x.emoji, x.title) }
            if let x = store.data.appointments.first(where: { $0.id == id }) { return Icons.shown(x.emoji, x.title) }
            if let x = store.data.blocks.first(where: { $0.id == id }) { return Icons.shown(x.emoji, x.title) }
        }
        return Icons.guess(t.title) ?? "📝"
    }

    private func detail(_ t: ChatTask) -> String {
        let extra = Self.extrasText(t)
        if t.kind == .set { return extra.isEmpty ? "没有要改的" : extra }
        let base = baseDetail(t)
        return extra.isEmpty ? base : base + " · " + extra
    }

    /// Build 31：顺带改的提醒、图标、颜色、类别、名字
    static func extrasText(_ t: ChatTask) -> String {
        var parts: [String] = []
        if let r = t.reminder.flatMap(ReminderKind.init(rawValue:)) {
            switch r {
            case .alarm: parts.append("闹钟" + ((t.before ?? 0) > 0 ? " 提前 \(t.before ?? 0) 分钟" : " 准点响"))
            case .notify: parts.append("通知" + ((t.before ?? 0) > 0 ? " 提前 \(t.before ?? 0) 分钟" : ""))
            case .off: parts.append("不提醒")
            }
        }
        if let r = t.rename { parts.append("改名「\(r)」") }
        if let e = t.emoji { parts.append("图标 " + e) }
        if let c = t.color { parts.append(Palette.choiceNames[((c % Palette.choiceNames.count) + Palette.choiceNames.count) % Palette.choiceNames.count] + "色") }
        if t.kind == .set, let c = t.category { parts.append("类别「\(c)」") }
        if let st = t.steps, !st.isEmpty { parts.append("\(st.count) 个步骤") }
        if let l = t.list { parts.append("放进「\(l)」") }
        if let o = t.owner { parts.append("交给 \(o)") }
        if let r = AppStore.repeatText(t.repeats) { parts.append(r + "重复") }
        return parts.joined(separator: " · ")
    }

    private func baseDetail(_ t: ChatTask) -> String {
        let span: (Int, Int) -> String = { "\(Cal.hm($0))–\(Cal.hm($1))" }
        let today = Cal.key(store.now)
        func listName(_ day: String) -> String {
            day == today ? "今天要做" : "周\(Cal.dayNames[Cal.weekday(Cal.date(day))]) 要做"
        }
        func weekly(_ ds: [Int]?, _ s: Int?, _ e: Int?) -> String {
            guard let ds, let s, let e else { return "" }
            return AIChatView.weeklyText(ds) + " " + span(s, e)
        }
        switch t.kind {
        case .add:
            if let sl = t.slot { return span(sl.start, sl.end) }
            if let d = t.day { return "放进\(listName(d)) · 预计 \(Cal.dur(t.minutes))" }
            return "放进收集箱 · 预计 \(Cal.dur(t.minutes))"
        case .delete:
            if t.isBlock { return "以后都不要了 · " + weekly(t.fromDays, t.fromStart, t.fromEnd) }
            if let f = t.fromSlot { return "原来 " + span(f.start, f.end) }
            if let d = t.fromDay { return "从\(listName(d))删掉" }
            return "从收集箱删掉"
        case .move:
            let from: String
            if let f = t.fromSlot {
                from = f.day == t.day ? span(f.start, f.end) : "周\(Cal.dayNames[Cal.weekday(Cal.date(f.day))]) " + span(f.start, f.end)
            } else if let d = t.fromDay {
                from = listName(d)
            } else {
                from = "收集箱"
            }
            let to = t.slot.map { span($0.start, $0.end) } ?? t.day.map(listName) ?? "收集箱"
            return from + " → " + to
        case .weekly:
            return weekly(t.days, t.start, t.end) + (t.moveID != nil ? " · 换掉原来那条" : "")
        case .edit:
            if t.once == true, let d = t.fromDay, let s = t.start, let e = t.end {
                return "只改 \(Cal.md(Cal.date(d))) · " + span(t.fromStart ?? 0, t.fromEnd ?? 0) + " → " + span(s, e)
            }
            return weekly(t.fromDays, t.fromStart, t.fromEnd) + " → " + weekly(t.days, t.start, t.end)
        case .skip:
            let when = t.fromDay.map { Cal.md(Cal.date($0)) + " " } ?? ""
            return when + (t.cancel == true ? "取消这次 · " : "这天不上 · ") + span(t.fromStart ?? 0, t.fromEnd ?? 0)
        case .set:
            return ""
        }
    }

    // MARK: 输入

    private var canSend: Bool {
        ai.isConnected && !busy && reading == 0
            && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            if !log.messages.isEmpty && !busy && text.isEmpty && attachments.isEmpty && reading == 0 && ai.isConnected {
                quickChips
            }
            VStack(alignment: .leading, spacing: 0) {
                if !attachments.isEmpty || reading > 0 {
                    attachmentStrip.padding(.horizontal, 10).padding(.top, 10)
                }
                HStack(alignment: .bottom, spacing: 2) {
                    Menu {
                        if CameraPicker.isAvailable {
                            Button { showCamera = true } label: { Label("拍照", systemImage: "camera") }
                        }
                        Button { showPhotos = true } label: { Label("照片", systemImage: "photo.on.rectangle") }
                        Button { showFiles = true } label: { Label("文件（PDF、文字）", systemImage: "doc") }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 18, weight: .regular)).foregroundStyle(V4.t2)
                            .frame(width: V4.touchTarget, height: V4.touchTarget)
                    }
                    .disabled(!ai.isConnected || busy || attachments.count >= 6)
                    .accessibilityLabel("拍照、添加图片或文件")
                    .accessibilityIdentifier("ai.attach")
                    TextField(ai.isConnected ? (attachments.isEmpty ? "想做什么，或者哪里卡住了…" : "说说要怎么排（可不写）") : "连接 AI 后可用",
                              text: $text, axis: .vertical)
                        .font(.system(size: 16)).focused($typing).lineLimit(1...5)
                        .padding(.leading, 2).padding(.trailing, 6).padding(.vertical, 12)
                        .disabled(!ai.isConnected)
                        .accessibilityIdentifier("ai.input")
                    Button { send() } label: {
                        Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(canSend ? V4.ink : V4.t3.opacity(0.45), in: Circle())
                            .frame(width: V4.touchTarget, height: V4.touchTarget)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                    .accessibilityIdentifier("ai.send")
                }
                .padding(.leading, 2).padding(.trailing, 2)
            }
            .background(V4.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(V4.line.opacity(0.7)))
            .padding(.horizontal, 12)
        }
        .padding(.top, 6).padding(.bottom, 8)
        .background(V4.bg)
        .animation(Anim.smooth, value: attachments)
    }

    /// 对话进行中也能一点就问的几句（像 Tiimo 那样，不用每次都打字）
    private var quickChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                quickChip("排今天剩下的时间", "sun.max") { text = "帮我排一下今天剩下的时间"; send() }
                quickChip("这周哪里撞了", "rectangle.on.rectangle") { text = "查查这周哪里撞了，帮我挪开"; send() }
                quickChip("发一张课表", "photo") { showPhotos = true }
            }
            .padding(.horizontal, 12)
        }
        .accessibilityIdentifier("ai.quickChips")
    }

    private func quickChip(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(V4.t2)
                .padding(.horizontal, 13).frame(height: 32)
                .background(V4.card, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { a in
                    HStack(spacing: 6) {
                        if let d = a.thumbnail, let img = UIImage(data: d) {
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 30, height: 30)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        } else {
                            Image(systemName: a.symbol).font(.system(size: 14)).foregroundStyle(V4.t2).frame(width: 30, height: 30)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(a.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
                            Text(a.isEmpty ? "没读出文字" : "读出 \(a.text.count) 字").font(.system(size: 11))
                                .foregroundStyle(a.isEmpty ? V4.warn : V4.t3)
                        }
                        .frame(maxWidth: 110, alignment: .leading)
                        Button { attachments.removeAll { $0.id == a.id } } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(V4.t2)
                                .frame(width: 22, height: 22).background(V4.card, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("去掉 \(a.name)")
                    }
                    .padding(5).padding(.trailing, 2)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if reading > 0 {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("在读图里的字…").font(.system(size: 12.5)).foregroundStyle(V4.t2)
                    }
                    .padding(.horizontal, 10).frame(height: 40)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .accessibilityIdentifier("ai.attachments")
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        for item in items.prefix(max(0, 6 - attachments.count)) {
            reading += 1
            Task {
                defer { reading -= 1 }
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let a = await AttachmentReader.image(data, name: "图片 \(attachments.count + 1)")
                attachments.append(a)
            }
        }
    }

    private func loadFiles(_ urls: [URL]) {
        for url in urls.prefix(max(0, 6 - attachments.count)) {
            reading += 1
            Task {
                defer { reading -= 1 }
                let a = await AttachmentReader.file(url)
                attachments.append(a)
            }
        }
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
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments
        guard !typed.isEmpty || !files.isEmpty, !busy, reading == 0 else { return }
        let input = typed.isEmpty ? "帮我看看附件里的安排，照着排进日程" : typed
        let extra = files.isEmpty ? nil : AttachmentReader.prompt(files)
        Feel.play(.send)
        text = ""
        attachments = []
        typing = false
        let history = Array(log.messages.suffix(10))
        withAnimation(Anim.smooth) {
            log.append(ChatMessage(role: .me, text: input, files: files.isEmpty ? nil : files.map(\.name), extra: extra))
        }
        run(input + (extra.map { "\n\n" + $0 } ?? ""), history: history)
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
                    Feel.haptic(.tap)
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
            Feel.haptic(.warn)
        }
    }

    // MARK: 发给 AI 的背景

    /// 能被 AI 挪或删的单次的事（事项和约定），按天、按时间排好；编号就是在数组里的位置（#0、#1…）
    /// Build 26：从昨天看到 3 周后，你点错到下周的约定 AI 也看得到
    private static let refDays = -1..<21
    private var refs: [Occ] {
        let today = Cal.cal.startOfDay(for: store.now)
        return Self.refDays.flatMap { i in
            store.day(Cal.add(today, days: i)).items
                .filter { ($0.kind == .task || $0.kind == .appt) && !store.isDone($0.key) }
                .sorted { $0.start < $1.start }
        }
    }

    /// 每周固定行程（F0、F1…）
    private var fixedBlocks: [TemplateBlock] {
        // Build 34：吃饭这类生活必需也给 AI，能改某一天的时间、标取消
        store.data.blocks.filter { $0.kind != .grow }
            .sorted { ($0.days.min() ?? 0, $0.start) < ($1.days.min() ?? 0, $1.start) }
    }

    /// 还没定时间的事：收集箱、自己做、某天要做（T0、T1…）
    private var looseTasks: [TaskItem] {
        Array(store.data.tasks.filter { t in
            t.doneAt == nil && t.start == nil && t.personalListID == nil && (t.list == .inbox || t.list == .next || t.day != nil)
        }.prefix(40))
    }

    private func skippedDay(_ o: Occ) -> Bool {
        store.disposition(o.key, day: o.day, start: o.start)?.status == .skipped
    }

    /// 这天真正占着的时间（不算这天不上的固定行程）
    private func busyItems(_ d: Date) -> [Occ] {
        store.day(d).items.filter { !skippedDay($0) }
    }

    /// 这周时间重叠的地方（不算吃饭睡觉这类生活块）
    private var weekClashes: [(day: String, a: Occ, b: Occ)] {
        let today = Cal.cal.startOfDay(for: store.now)
        var out: [(day: String, a: Occ, b: Occ)] = []
        for i in 0..<7 {
            let items = busyItems(Cal.add(today, days: i)).filter { $0.kind != .life && !store.isDone($0.key) }.sorted { $0.start < $1.start }
            for x in 0..<items.count {
                for y in (x + 1)..<max(x + 1, items.count) where items[y].start < items[x].end && items[x].start < items[y].end {
                    if items[x].kind == .fixed && items[y].kind == .fixed { continue }
                    out.append((day: items[x].day, a: items[x], b: items[y]))
                }
            }
        }
        return out
    }

    /// 背景里每件事现在怎么提醒
    private func remindTag(_ o: Occ) -> String {
        let r: String?
        switch o.kind {
        case .task: r = store.data.tasks.first { $0.id == o.sourceID }?.reminder
        case .appt: r = store.data.appointments.first { $0.id == o.sourceID }?.reminder
        case .fixed: r = store.data.blocks.first { $0.id == o.sourceID }?.reminder
        default: r = nil
        }
        return r == "alarm" ? "，闹钟" : r == "notify" ? "，通知" : ""
    }

    private func kindName(_ o: Occ) -> String {
        switch o.kind {
        case .appt: "约定"
        case .task: "事项"
        case .fixed: "每周固定"
        default: o.goalID != nil ? "目标时间" : "安排"
        }
    }

    /// 「每周二、周日」「每个工作日」
    static func weeklyText(_ ds: [Int]) -> String {
        let s = ds.sorted()
        if s.count == 7 { return "每天" }
        if s == [0, 1, 2, 3, 4] { return "每个工作日" }
        if s == [5, 6] { return "每个周末" }
        return "每" + s.map { "周" + Cal.dayNames[$0] }.joined(separator: "、")
    }

    /// 背景：现在几点、7 天里每天的安排（能改的带编号）、每周固定行程、没定时间的事、撞了的地方、空闲、目标、心情
    private var context: String {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        let m = Cal.minute(now)
        let refs = refs, fixed = fixedBlocks, loose = looseTasks
        var lines = ["今天 \(Cal.key(now)) 周\(Cal.dayNames[Cal.weekday(now)])（\(Cal.md(now))），现在 \(Cal.hm(m))。每天 \(Cal.hm(store.awake.0)) 起床，\(Cal.hm(store.awake.1)) 睡觉。"]
        if m < 5 * 60 {
            lines.append("现在是凌晨：用户说的「今天」就是 \(Cal.key(now))，「昨天」是 \(Cal.key(Cal.add(now, days: -1)))。")
        }
        lines.append("每周固定行程（F编号）：" + (fixed.isEmpty ? "没有" : fixed.enumerated().map { i, b in
            "F\(i) \(b.title)" + (b.kind == .life ? "（生活必需）" : "") + " \(Self.weeklyText(b.days)) \(Cal.hm(b.start))–\(Cal.hm(b.end))" + (b.reminder == "alarm" ? "（闹钟）" : b.reminder == "notify" ? "（通知）" : "")
        }.joined(separator: "；")))
        lines.append("接下来 7 天的安排（#编号 是单次的事项或约定）：")
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            let items = store.day(d).items.filter { $0.kind != .life }.sorted { $0.start < $1.start }
            let text = items.isEmpty ? "没有" : items.map { o -> String in
                var s = "\(Cal.hm(o.start))–\(Cal.hm(o.end)) \(o.title)（\(kindName(o))"
                s += remindTag(o)
                let st = store.steps(of: o)
                if !st.isEmpty { s += "，步骤 \(st.filter(\.done).count)/\(st.count)：" + st.map { ($0.done ? "✓" : "") + $0.title }.joined(separator: "、") }
                if store.isDone(o.key) { s += "，已完成" }
                else if skippedDay(o) { s += "，这天不上" }
                else if i == 0 && o.end <= m && o.kind == .task { s += "，已错过" }
                s += "）"
                if let n = refs.firstIndex(where: { $0.id == o.id && $0.day == o.day }) { s = "#\(n) " + s }
                else if o.kind == .fixed, let f = fixed.firstIndex(where: { $0.id == o.sourceID }) { s = "F\(f) " + s }
                return s
            }.joined(separator: "；")
            lines.append("\(Cal.key(d)) 周\(Cal.dayNames[Cal.weekday(d)])：\(text)")
            let busy = CalendarSync.shared.busy(on: d)
            if !busy.isEmpty {
                lines.append("  其他日历里的事（忙，不能改，排时间要避开）：" + busy.prefix(8).map { "\(Cal.hm($0.start))–\(Cal.hm($0.end)) \($0.title)" }.joined(separator: "；"))
            }
        }
        // 昨天和 7 天以后的单次约定、事项也给 AI（不给每周固定，太长）
        let others = Self.refDays.filter { $0 < 0 || $0 >= 7 }.compactMap { i -> String? in
            let d = Cal.add(today, days: i)
            let k = Cal.key(d)
            let items = refs.enumerated().filter { $0.element.day == k }
            guard !items.isEmpty else { return nil }
            return "\(k) 周\(Cal.dayNames[Cal.weekday(d)])" + (i < 0 ? "（昨天）" : "") + "：" + items.map { n, o in
                "#\(n) \(Cal.hm(o.start))–\(Cal.hm(o.end)) \(o.title)（\(kindName(o))）"
            }.joined(separator: "；")
        }
        if !others.isEmpty {
            lines.append("其他日子里的单次约定和事项：")
            lines.append(contentsOf: others)
        }
        lines.append("还没定几点的事（T编号）：" + (loose.isEmpty ? "没有" : loose.enumerated().map { i, t in
            var s = "T\(i) \(t.title)"
            var tags: [String] = []
            if let day = t.day { tags.append(day == Cal.key(now) ? "在今天要做里" : "\(day) 要做") } else { tags.append("收集箱") }
            if let e = t.estimate { tags.append(Cal.dur(e)) }
            if let dl = t.deadline { tags.append("截止 \(Cal.key(dl))") }
            if let st = t.steps, !st.isEmpty { tags.append("步骤 \(st.filter(\.done).count)/\(st.count)：" + st.map { ($0.done ? "✓" : "") + $0.title }.joined(separator: "、")) }
            s += "（" + tags.joined(separator: "，") + "）"
            return s
        }.joined(separator: "；")))
        let clashes = weekClashes
        if !clashes.isEmpty {
            lines.append("时间撞了的地方：" + clashes.prefix(10).map { c in
                "\(c.day) \(c.a.title) 和 \(c.b.title)（\(Cal.hm(max(c.a.start, c.b.start)))–\(Cal.hm(min(c.a.end, c.b.end)))）"
            }.joined(separator: "；"))
        }
        lines.append("每天的空闲（至少 30 分钟）：")
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            var gaps = Schedule.gaps(busyItems(d), awake: store.awake, min: 30)
            if i == 0 { gaps = gaps.compactMap { g -> (Int, Int)? in g.1 - max(g.0, m) >= 30 ? (max(g.0, m), g.1) : nil } }
            let t = gaps.isEmpty ? "没有" : gaps.map { "\(Cal.hm($0.0))–\(Cal.hm($0.1))" }.joined(separator: "、")
            lines.append("\(Cal.key(d))：\(t)")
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
        // Build 29：时间账（类别、实际 vs 计划、没记录、超时）
        lines.append(store.timeContext().trimmingCharacters(in: .whitespacesAndNewlines))
        return lines.joined(separator: "\n")
    }

    // MARK: 发给 AI，并把回答变成方案

    private var systemPrompt: String {
        let today = Cal.key(store.now)
        return """
        你是「精进」App 里的时间管理助手。语气平和、简短，用中文，不说教，不打分，不提连续天数。
        App 只按下面几个字段改日程。reply 里说要改、但字段里没写的，等于没改，所以用户要你改的每一处都要写进字段。
        只是聊天或提问就直接回答，字段都给 []。
        reply：给用户看的话，不超过 80 个字，说清改了什么。
        points：需要分条时才给，最多 5 条，每条不超过 25 个字；不需要给 []。
        tasks：新加的单次事，最多 8 件。{"title":"","minutes":30,"day":"YYYY-MM-DD"或null,"start":"HH:MM"或null,"deadline":"YYYY-MM-DD"或null,"category":"类别名"或null,"icon":"一个emoji","alarm":"alarm"或"notify"或null,"before":提前几分钟或null,"color":"颜色名"或null,"steps":["第一步","第二步"]或null,"list":"清单名"或null,"owner":"人名"或null,"repeat":"week"或"month"或"year"或null}
          title 不超过 15 个字；minutes 是 5 的倍数（5–240）。
          用户说了几点就照填 start。只说了哪天、没说几点（比如「今晚要做这几件」），day 填那天、start 给 null，会按你给的顺序放进那天的「要做」清单。哪天都没说，day 给 null，放进收集箱。
        weekly：新的每周固定行程（每周重复、时间固定，比如上课、礼拜、上班），最多 8 个。{"title":"","days":[1,2,3,4,5],"start":"HH:MM","end":"HH:MM","category":"类别名"或null,"icon":"一个emoji","alarm":"alarm"或"notify"或null,"before":提前几分钟或null,"color":"颜色名"或null}，1=周一 … 7=周日。
        category：从背景里的「时间类别」挑一个名字填，拿不准就给 null。
        list：放进哪个清单。固定的有：收集箱、自己做、交给别人、自动化、以后想做\(store.personalLists.isEmpty ? "" : "；用户自己建的：" + store.personalLists.map(\.name).joined(separator: "、"))。用户说是自动化的事就放「自动化」，交给别人做的放「交给别人」，并给 owner（接单的人）和 deadline（验收日期）；缴费、续费、订阅这类放进名字对得上的自建清单，带 deadline（截止/扣款日），按月/按年续的给 repeat。不属于哪个清单、排了时间的给 null。已有的事要换清单，用 changes 的 set 给 list。
        icon：每件新事都给一个最贴切的 emoji，优先从这些里挑：\(Icons.aiList)
        alarm：到点怎么提醒。"alarm" 是闹钟（锁屏、静音也会响），"notify" 是普通通知，"off" 不提醒。before 是提前几分钟（0 是准点）。
        color：颜色名，只能是 \(Palette.choiceNames.joined(separator: "、")) 之一；用户没说就给 null。
          同一件事不同天时间不一样，拆成几条。固定行程不要放进 tasks。
        changes：改已有的，只能用背景里的编号，最多 12 处。每处 {"id":"编号","action":"",...}：
          #编号（单次的事项或约定）：move 挪到 day/start；delete 删掉；weekly 变成每周固定（给 days、start、end）。
          F编号（每周固定行程，也包括吃饭这类生活必需）：edit 改以后每周的时间（给新的 days/start/end，不变的给 null）；once 只改某一天的时间（给 day、start、end，比如「今天午饭改到 1 点」）；skip 某一天不做（给 day）；cancel 某一天这次取消了（给 day，比如课取消了、礼拜取消了）；delete 以后都不要了。
          T编号（还没定几点的事）：move 排到 day/start（start 给 null 就放进那天的要做清单）；delete 删掉；weekly 变成每周固定（给 days、start、end）。
          三种编号都能用 set：不挪时间，只改提醒、图标、颜色、类别或名字。{"id":"#2","action":"set","alarm":"alarm"/"notify"/"off"或null,"before":10或null,"icon":"emoji"或null,"color":"颜色名"或null,"category":"类别名"或null,"title":"新名字"或null,"steps":["第一步",...]或null,"list":"清单名"或null,"owner":"人名"或null}，不改的给 null。
          move、weekly、edit 也可以同时带 alarm、before、icon、color。
        steps：一件事里要按顺序做好几样、或用户要你「拆一下」「分几步」时，写进这件事的 steps（每步不超过 15 字，最多 10 步，按先后顺序）。已有的事用 changes 的 set 给它写 steps（会整体换掉原来的步骤，原来的要保留就一起写上）。不要把步骤拆成好几件单独的事；只有每一步要单独占一段时间时，才拆成多条 tasks。
        规则：
          用户说某件事是固定的，而它已经在 T 或 # 里，用 changes 的 weekly 把它变过去，不要再新建一个；同一件事有好几条的，留一条，其余 delete。
          用户说「今天/今晚/这次不上了」，对 F 用 skip；说「取消了」用 cancel；只说今天换个时间用 once。都不要用 delete。用户说以后都不要了，才 delete。
          只有用户说了才删除；你自己挑的时间不要和别的安排重叠。
          用户要你设闹钟、设提醒、取消闹钟，一定写进 alarm 字段（新的事写在 tasks/weekly 里，已有的事用 changes 的 set），不能只在 reply 里说。背景里每件事后面写了现在是闹钟还是通知。
          新加的重要的事（航班、打车、出发、约见、看病、面试、考试、截止、交材料）有具体时间的，alarm 给 "alarm"；出门、赶车赶飞机的，before 给 30 左右。
          用户只说「今天要做 / 今天把这几件做了」、没说几点的，start 一律给 null，放进那天的要做清单；不要自己给它们安排几点。只有用户说了几点、或者明确要你排时间，才填 start。
          用户问某个时间有没有事、约过什么，要看背景里所有的安排（约定、事项、每周固定、其他日历、其他日子），不能只看每周固定。找到在别的日子，就直接说是哪天。
          用户问时间花在哪、浪费了多少、哪些没做或超时，看背景里的时间账回答，给具体的小时数，没记录的时间要说出来，不要猜。
          说日期写成「12月12日周六」这样，不要只说「明天」「后天」。
          用户发来的图片、文件，App 已经把里面的文字读出来附在后面；照里面的日期、时间、事情来排，看不清的地方在 reply 里问。
        返回 {"reply":"","points":[],"tasks":[],"weekly":[],"changes":[]}
        例：用户说「早课周一到周五 6 点到 7 点，是固定的；今晚灵性课不上」，背景里 T3 是早课、F1 是灵性课，就回：
        {"reply":"早课改成每个工作日 6:00 固定，今晚灵性课不上。","points":[],"tasks":[],"weekly":[],"changes":[{"id":"T3","action":"weekly","days":[1,2,3,4,5],"start":"06:00","end":"07:00","icon":"🎓"},{"id":"F1","action":"skip","day":"\(today)"}]}
        例：用户说「#4 开会前 10 分钟叫我」，就回：{"reply":"开会前 10 分钟响闹钟。","points":[],"tasks":[],"weekly":[],"changes":[{"id":"#4","action":"set","alarm":"alarm","before":10}]}
        """
    }

    private func ask(_ c: AIClient, _ input: String, history: [ChatMessage]) async throws -> ChatMessage {
        let past = history.map { msg -> String in
            var s = (msg.role == .me ? "用户：" : "助手：") + msg.text
            if let e = msg.extra { s += "\n（那次附件里的文字：" + String(e.prefix(800)) + "）" }
            if let t = msg.tasks, !t.isEmpty {
                let done = msg.state == .added ? "（用户确认了）" : msg.state == .open ? "（还没确认）" : "（没采用）"
                s += " [方案\(done)：" + t.map { "\(Self.verb($0))\($0.title)" }.joined(separator: "、") + "]"
            }
            return s
        }.joined(separator: "\n")
        let user = context + (past.isEmpty ? "" : "\n\n之前的对话：\n" + past) + "\n\n用户现在说：" + input
        let box = stream
        let obj = try await c.json(system: systemPrompt, user: user) { partial in
            Task { @MainActor in box.text = partial }
        }
        let reply = ((obj["reply"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let points = ((obj["points"] as? [Any]) ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(5)
        let plan = buildPlan(obj)
        guard !reply.isEmpty || !plan.tasks.isEmpty else { throw AIError.badReply }
        return ChatMessage(role: .ai, text: reply, tasks: plan.tasks.isEmpty ? nil : plan.tasks, state: plan.tasks.isEmpty ? nil : .open,
                           points: points.isEmpty ? nil : Array(points), notes: plan.notes.isEmpty ? nil : plan.notes)
    }

    /// "alarm"/"闹钟"/true → alarm，"notify"/"通知" → notify，"off"/"不提醒"/false → off
    static func reminderValue(_ v: Any?) -> String? {
        if let b = v as? Bool { return b ? ReminderKind.alarm.rawValue : ReminderKind.off.rawValue }
        guard let s = (v as? String)?.lowercased().trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.contains("alarm") || s.contains("闹钟") { return ReminderKind.alarm.rawValue }
        if s.contains("notif") || s.contains("通知") || s.contains("提醒") && !s.contains("不") { return ReminderKind.notify.rawValue }
        if s == "off" || s == "none" || s.contains("不提醒") || s.contains("取消") || s.contains("关") { return ReminderKind.off.rawValue }
        return nil
    }

    /// 颜色名或序号 → Palette.choices 的序号
    static func colorValue(_ v: Any?) -> Int? {
        if let n = v as? Int, Palette.choices.indices.contains(n) { return n }
        guard var s = (v as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasSuffix("色") { s.removeLast() }
        return Palette.choiceNames.firstIndex(of: s) ?? Palette.choiceNames.firstIndex { s.contains($0) }
    }

    static func verb(_ t: ChatTask) -> String {
        switch t.kind {
        case .add: "加"
        case .move: "挪"
        case .delete: "删"
        case .weekly: "设为每周固定"
        case .edit: "改时间"
        case .skip: "这天不上"
        case .set: "改"
        }
    }

    /// 把 AI 的回答变成一张张能勾选的改动；做不到的写进 notes，不悄悄丢掉
    private func buildPlan(_ obj: AIReply) -> (tasks: [ChatTask], notes: [String]) {
        let todayKey = Cal.key(store.now)
        var taken: [(day: String, start: Int, end: Int)] = []
        var out: [ChatTask] = []
        var notes: [String] = []
        var busyCache: [String: [(start: Int, end: Int, title: String)]] = [:]
        let refs = refs, fixed = fixedBlocks, loose = looseTasks
        var usedTasks = Set<UUID>()
        var usedBlocks = Set<UUID>()

        // 这个时间段放得下吗：在醒着的时间里、不早于现在、不和别的安排（生活块、这天不上的除外）重叠
        func fits(_ s: (day: String, start: Int, end: Int), excluding: UUID?) -> Bool {
            let date = Cal.date(s.day)
            guard s.day == Cal.key(date), date >= Cal.cal.startOfDay(for: store.now), s.end > s.start,
                  s.start >= store.awake.0, s.end <= store.awake.1 else { return false }
            if s.day == todayKey, s.start < Cal.minute(store.now) { return false }
            if AIAssistView.overlaps(s, taken) { return false }
            if busyCache[s.day] == nil { busyCache[s.day] = CalendarSync.shared.busy(on: date) }
            if busyCache[s.day]?.contains(where: { $0.start < s.end && s.start < $0.end }) == true { return false }
            return !busyItems(date).contains { o in
                o.kind != .life && o.sourceID != excluding && !store.isDone(o.key) && o.start < s.end && s.start < o.end
            }
        }

        // 那一天里第一个放得下的空档
        func freeSlot(on day: String, minutes: Int, excluding: UUID?) -> (day: String, start: Int, end: Int)? {
            var t = max(store.awake.0, day == todayKey ? (Cal.minute(store.now) + 14) / 15 * 15 : 0)
            while t + minutes <= store.awake.1 {
                let s = (day: day, start: t, end: t + minutes)
                if fits(s, excluding: excluding) { return s }
                t += 15
            }
            return nil
        }

        // 用户自己说的时间：只要是今天以后、在一天之内就照放（撞了会在日程里标出来）
        func exact(_ day: String, _ start: Int, _ minutes: Int) -> (day: String, start: Int, end: Int)? {
            let date = Cal.date(day)
            guard day == Cal.key(date), date >= Cal.cal.startOfDay(for: store.now), start + minutes <= 24 * 60 else { return nil }
            if day == todayKey, start + minutes <= Cal.minute(store.now) { return nil }
            return (day: day, start: start, end: start + minutes)
        }

        func parseID(_ v: Any?) -> (kind: Character, n: Int)? {
            if let n = v as? Int { return ("#", n) }
            if let n = v as? Double { return ("#", Int(n)) }
            guard var s = (v as? String)?.uppercased().filter({ !$0.isWhitespace }), !s.isEmpty else { return nil }
            var k: Character = "#"
            if let f = s.first, "#FT".contains(f) { k = f; s.removeFirst() }
            guard let n = Int(s) else { return nil }
            return (k, n)
        }

        func days(_ v: Any?) -> [Int]? {
            guard let arr = v as? [Any] else { return nil }
            let ds = Set(arr.compactMap { AIAssistView.number($0) }.filter { (1...7).contains($0) }.map { $0 - 1 })
            return ds.isEmpty ? nil : ds.sorted()
        }

        func endMinute(_ v: Any?) -> Int? {
            if let s = v as? String, s.hasPrefix("24:00") { return 24 * 60 }
            return AIAssistView.minute(v)
        }

        func norm(_ s: String) -> String { s.filter { !$0.isWhitespace && !$0.isPunctuation } }
        func similar(_ a: String, _ b: String) -> Bool {
            let x = norm(a), y = norm(b)
            return x == y || (x.count >= 2 && y.count >= 2 && (x.contains(y) || y.contains(x)))
        }

        /// 收集箱里和这件同名的事：第一件换成新的，其余的删掉，免得重复
        func absorbDuplicates(of title: String, into t: inout ChatTask) {
            let dups = loose.filter { $0.day == nil && !usedTasks.contains($0.id) && similar($0.title, title) }
            guard let first = dups.first else { return }
            if t.moveID == nil {
                t.moveID = first.id; t.target = "task"
                usedTasks.insert(first.id)
            }
            for d in dups.dropFirst() where !usedTasks.contains(d.id) {
                usedTasks.insert(d.id)
                var del = ChatTask(title: d.title, minutes: d.estimate ?? 30)
                del.moveID = d.id; del.action = .delete; del.target = "task"
                out.append(del)
            }
        }

        // Build 31：顺带改的提醒、图标、颜色（set 时还有类别、名字）
        func extras(_ item: [String: Any], into t: inout ChatTask, set: Bool = false) {
            if let r = Self.reminderValue(item["alarm"] ?? item["reminder"]) { t.reminder = r }
            if let b = AIAssistView.number(item["before"]), (0...24 * 60).contains(b) { t.before = b }
            if let e = item["icon"] as? String, let picked = Icons.pick(e, title: "") { t.emoji = picked }
            if let c = Self.colorValue(item["color"]) { t.color = c }
            if let arr = item["steps"] as? [Any] {
                let names = arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if !names.isEmpty { t.steps = Array(names.prefix(12)).map { String($0.prefix(40)) } }
            }
            if let l = (item["list"] as? String)?.trimmingCharacters(in: .whitespaces), !l.isEmpty, t.target != "block", t.target != "appt" {
                t.list = String(l.prefix(20))
            }
            if let r = (item["repeat"] as? String)?.lowercased(), ["week", "month", "year"].contains(r), t.target != "block", t.target != "appt" { t.repeats = r }
            if let o = (item["owner"] as? String)?.trimmingCharacters(in: .whitespaces), !o.isEmpty, t.target != "block" { t.owner = String(o.prefix(20)) }
            if set {
                if let n = (item["title"] as? String)?.trimmingCharacters(in: .whitespaces), !n.isEmpty, n != t.title { t.rename = String(n.prefix(30)) }
                if let c = (item["category"] as? String)?.trimmingCharacters(in: .whitespaces), !c.isEmpty { t.category = c }
            }
        }

        // 1. 改已有的
        for item in ((obj["changes"] as? [[String: Any]]) ?? []).prefix(12) {
            guard let id = parseID(item["id"] ?? item["i"]) else { notes.append("有一处没写清改哪件，没改"); continue }
            let action = ((item["action"] as? String) ?? "move").lowercased()
            // 同一件事已经在改了：把 set 的内容并进去
            if action == "set" {
                let target: UUID? = id.kind == "F" ? (fixed.indices.contains(id.n) ? fixed[id.n].id : nil)
                    : id.kind == "T" ? (loose.indices.contains(id.n) ? loose[id.n].id : nil)
                    : (refs.indices.contains(id.n) ? refs[id.n].sourceID : nil)
                if let target, let i = out.firstIndex(where: { $0.moveID == target && $0.kind != .delete }) {
                    extras(item, into: &out[i], set: true); continue
                }
            }
            switch id.kind {
            case "F":
                guard fixed.indices.contains(id.n) else { notes.append("F\(id.n) 找不到，没改"); continue }
                let b = fixed[id.n]
                guard usedBlocks.insert(b.id).inserted || action == "skip" else { continue }
                var t = ChatTask(title: b.title, minutes: b.end - b.start)
                t.moveID = b.id; t.target = "block"; t.fromStart = b.start; t.fromEnd = b.end; t.fromDays = b.days
                switch action {
                case "skip", "cancel":
                    let day = AIAssistView.day(item["day"]) ?? todayKey
                    guard b.days.contains(Cal.weekday(Cal.date(day))) else { notes.append("「\(b.title)」\(Cal.md(Cal.date(day))) 本来就没有，不用取消"); continue }
                    t.action = .skip; t.fromDay = day
                    if action == "cancel" { t.cancel = true }
                    let sp = b.span(on: day); t.fromStart = sp.start; t.fromEnd = sp.end
                case "once":
                    // Build 34：只改某一天的时间（比如今天午饭晚点吃）
                    let day = AIAssistView.day(item["day"]) ?? todayKey
                    guard b.days.contains(Cal.weekday(Cal.date(day))) else { notes.append("「\(b.title)」\(Cal.md(Cal.date(day))) 本来就没有"); continue }
                    let sp = b.span(on: day)
                    let st = AIAssistView.minute(item["start"]) ?? sp.start
                    let en = endMinute(item["end"]) ?? st + (sp.end - sp.start)
                    guard en > st, en <= 24 * 60 else { notes.append("「\(b.title)」的新时间不对，没改"); continue }
                    t.action = .edit; t.once = true; t.fromDay = day; t.fromStart = sp.start; t.fromEnd = sp.end
                    t.start = st; t.end = en; t.days = b.days
                case "delete":
                    t.action = .delete
                case "set":
                    t.action = .set
                    extras(item, into: &t, set: true)
                    guard t.hasExtras else { continue }
                default:
                    let ds = days(item["days"]) ?? b.days
                    let st = AIAssistView.minute(item["start"]) ?? b.start
                    let en = endMinute(item["end"]) ?? st + (b.end - b.start)
                    guard en > st, en <= 24 * 60 else { notes.append("「\(b.title)」的新时间不对，没改"); continue }
                    t.action = .edit; t.days = ds; t.start = st; t.end = en
                    extras(item, into: &t)
                    if ds == b.days.sorted() && st == b.start && en == b.end {
                        guard t.hasExtras else { continue }
                        t.action = .set; t.days = nil; t.start = nil; t.end = nil
                    }
                }
                out.append(t)

            case "T":
                guard loose.indices.contains(id.n) else { notes.append("T\(id.n) 找不到，没改"); continue }
                let task = loose[id.n]
                guard usedTasks.insert(task.id).inserted else { continue }
                let len = task.estimate ?? 30
                var t = ChatTask(title: task.title, minutes: len)
                t.moveID = task.id; t.target = "task"; t.fromDay = task.day
                switch action {
                case "delete":
                    t.action = .delete
                case "set":
                    t.action = .set
                    extras(item, into: &t, set: true)
                    guard t.hasExtras else { continue }
                case "weekly", "fixed":
                    guard let ds = days(item["days"]), let st = AIAssistView.minute(item["start"]) else {
                        notes.append("「\(task.title)」没说清每周哪几天、几点，没设成固定"); continue
                    }
                    let en = endMinute(item["end"]) ?? st + max(15, task.estimate ?? 60)
                    guard en > st, en <= 24 * 60 else { notes.append("「\(task.title)」的时间不对，没设成固定"); continue }
                    t.action = .weekly; t.days = ds; t.start = st; t.end = en; t.minutes = en - st
                    extras(item, into: &t)
                    absorbDuplicates(of: task.title, into: &t)
                default:
                    guard let day = AIAssistView.day(item["day"]) else { notes.append("「\(task.title)」没说排到哪天，留在原处"); continue }
                    t.action = .move
                    if let st = AIAssistView.minute(item["start"]) {
                        guard let s = exact(day, st, len) else { notes.append("「\(task.title)」的时间已经过了，没排"); continue }
                        taken.append(s); t.day = s.day; t.start = s.start; t.end = s.end
                    } else {
                        if task.day == day { continue }
                        t.day = day
                    }
                    extras(item, into: &t)
                }
                out.append(t)

            default:
                guard refs.indices.contains(id.n) else { notes.append("#\(id.n) 找不到，没改"); continue }
                let o = refs[id.n]
                guard usedTasks.insert(o.sourceID).inserted else { continue }
                let isAppt = o.kind == .appt
                var t = ChatTask(title: o.title, minutes: o.end - o.start)
                t.moveID = o.sourceID; t.isAppt = isAppt; t.target = isAppt ? "appt" : "task"
                t.fromDay = o.day; t.fromStart = o.start; t.fromEnd = o.end
                switch action {
                case "delete":
                    t.action = .delete
                case "set":
                    t.action = .set
                    extras(item, into: &t, set: true)
                    guard t.hasExtras else { continue }
                case "weekly", "fixed":
                    let ds = days(item["days"]) ?? [Cal.weekday(Cal.date(o.day))]
                    let st = AIAssistView.minute(item["start"]) ?? o.start
                    let en = endMinute(item["end"]) ?? st + (o.end - o.start)
                    guard en > st, en <= 24 * 60 else { notes.append("「\(o.title)」的时间不对，没设成固定"); continue }
                    t.action = .weekly; t.days = ds; t.start = st; t.end = en; t.minutes = en - st
                    extras(item, into: &t)
                default:
                    t.action = .move
                    extras(item, into: &t)
                    let len = o.end - o.start
                    let wantDay = AIAssistView.day(item["day"]) ?? o.day
                    var s: (day: String, start: Int, end: Int)?
                    if let st = AIAssistView.minute(item["start"]) { s = exact(wantDay, st, len) }
                    if s == nil { s = freeSlot(on: wantDay, minutes: len, excluding: o.sourceID) }
                    if s == nil, item["day"] == nil || item["day"] is NSNull {
                        let deadline = isAppt ? nil : store.data.tasks.first { $0.id == o.sourceID }?.deadline
                        s = store.firstFreeSlot(minutes: len, before: deadline, avoiding: taken)
                    }
                    guard let s else { notes.append("「\(o.title)」\(Cal.md(Cal.date(wantDay))) 找不到空档，没挪"); continue }
                    if s.day == o.day && s.start == o.start {
                        guard t.hasExtras else { continue }
                        t.action = .set
                        out.append(t); continue
                    }
                    taken.append(s); t.day = s.day; t.start = s.start; t.end = s.end
                }
                out.append(t)
            }
        }

        // 2. 新的每周固定行程
        for w in ((obj["weekly"] as? [[String: Any]]) ?? []).prefix(8) {
            guard let title = (w["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
            guard let ds = days(w["days"]), let st = AIAssistView.minute(w["start"]) else {
                notes.append("「\(title)」没说清每周哪几天、几点，没加"); continue
            }
            let en = endMinute(w["end"]) ?? st + 60
            guard en > st, en <= 24 * 60 else { notes.append("「\(title)」的时间不对，没加"); continue }
            // 已经有一模一样的固定行程，就不再加
            if fixed.contains(where: { similar($0.title, title) && $0.start == st && Set($0.days).isSuperset(of: ds) }) { continue }
            var t = ChatTask(title: String(title.prefix(30)), minutes: en - st)
            t.action = .weekly; t.days = ds; t.start = st; t.end = en
            t.category = w["category"] as? String
            extras(w, into: &t)
            absorbDuplicates(of: title, into: &t)
            out.append(t)
        }

        // 3. 新加的单次事
        for item in ((obj["tasks"] as? [[String: Any]]) ?? []).prefix(8) {
            guard let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { continue }
            let minutes = AIAssistView.clampMinutes(item["minutes"], fallback: 30, max: 240)
            let deadline = AIAssistView.day(item["deadline"]).map { Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: Cal.date($0)) ?? Cal.date($0) }
            var t = ChatTask(title: String(title.prefix(30)), minutes: minutes, deadline: deadline)
            t.action = .add
            t.category = item["category"] as? String
            extras(item, into: &t)
            if let day = AIAssistView.day(item["day"]) {
                if let st = AIAssistView.minute(item["start"]) {
                    guard let s = exact(day, st, minutes) else { notes.append("「\(title)」的时间已经过了，没加"); continue }
                    taken.append(s); t.day = s.day; t.start = s.start; t.end = s.end
                } else {
                    t.day = day   // 那天要做，不定几点
                }
            }
            // 重要的事（航班、打车、看病、截止……）排了时间的，默认带闹钟
            if t.reminder == nil, t.start != nil, t.deadline != nil || Icons.important(title) { t.reminder = ReminderKind.alarm.rawValue }
            // 收集箱里已经有这件事：排时间就挪它，不再新建一条
            if let dup = loose.first(where: { $0.day == nil && !usedTasks.contains($0.id) && similar($0.title, title) }) {
                if t.day == nil { continue }
                usedTasks.insert(dup.id)
                t.action = .move; t.moveID = dup.id; t.target = "task"; t.title = dup.title
            }
            out.append(t)
        }
        return (out, notes)
    }

    // MARK: 确认写入、撤销

    private func confirm(_ m: ChatMessage) {
        let tasks = (log.messages.first { $0.id == m.id }?.tasks ?? []).filter(\.isOn)
        guard !tasks.isEmpty else { return }
        var ups: [Entity] = []
        var dels: [Entity] = []
        var skips: [OccurrenceDispositionRecord] = []
        var addOrder: [UUID] = []
        func appt(_ id: UUID?) -> Appointment? { id.flatMap { i in store.data.appointments.first { $0.id == i } } }
        func task(_ id: UUID?) -> TaskItem? { id.flatMap { i in store.data.tasks.first { $0.id == i } } }
        func block(_ id: UUID?) -> TemplateBlock? { id.flatMap { i in store.data.blocks.first { $0.id == i } } }
        // Build 29：AI 给的类别名字 → 类别；对不上就用同名的上一次
        func cat(_ d: ChatTask) -> UUID? {
            let name = d.category?.trimmingCharacters(in: .whitespaces) ?? ""
            return store.categories.first { $0.name == name }?.id ?? store.sameNameCategory(d.title)
        }
        // Build 31：AI 顺带改的提醒、图标、颜色、名字
        func deco(_ r: inout String?, _ before: inout Int?, _ emoji: inout String, _ color: inout Int?, _ title: inout String, _ d: ChatTask) {
            if let x = d.reminder { r = x; before = x == ReminderKind.off.rawValue ? nil : d.before }
            else if let b = d.before { before = b }
            if let e = d.emoji { emoji = e }
            if let c = d.color { color = c }
            if let n = d.rename { title = n }
        }
        // Build 32：AI 拆的步骤：已经有的同名步骤保留打勾状态
        func applySteps(_ steps: inout [Step]?, _ d: ChatTask) {
            guard let names = d.steps, !names.isEmpty else { return }
            let old = steps ?? []
            steps = names.map { n in old.first { $0.title == n } ?? Step(title: n) }
        }
        // Build 34：AI 说的清单名 → 放进对应清单（固定的四个、以后想做、自建清单）
        func place(_ t: inout TaskItem, _ d: ChatTask) {
            if let o = d.owner { t.owner = o; if d.list == nil { t.list = .waiting; t.personalListID = nil } }
            if let r = d.repeats, t.deadline != nil { t.repeats = r }
            guard let raw = d.list else { return }
            let name = raw.replacingOccurrences(of: "清单", with: "").trimmingCharacters(in: .whitespaces)
            if let p = store.personalLists.first(where: { $0.name == raw || $0.name == name })
                ?? store.personalLists.first(where: { !name.isEmpty && ($0.name.contains(name) || name.contains($0.name)) }) {
                t.list = .someday; t.personalListID = p.id
                return
            }
            let fixed: [(String, TaskList)] = [("收集箱", .inbox), ("自己做", .next), ("交给别人", .waiting), ("交给", .waiting),
                                               ("自动化", .automate), ("以后", .someday)]
            if let hit = fixed.first(where: { name.contains($0.0) }) {
                t.list = hit.1; t.personalListID = nil
            }
        }
        var wantsAlarm = false
        for d in tasks {
            let isAppt = d.target == "appt" || d.isAppt == true
            if d.reminder == ReminderKind.alarm.rawValue { wantsAlarm = true }
            switch d.kind {
            case .add:
                var t = TaskItem(title: d.title, list: d.day == nil ? .inbox : .next)
                t.estimate = d.minutes
                t.deadline = d.deadline
                t.day = d.day; t.start = d.start; t.end = d.end
                t.categoryID = cat(d)
                // Build 28：有截止日期、排了时间的事（AI 拆开排的那几段）默认到点响闹钟
                if d.deadline != nil && d.start != nil { t.reminder = ReminderKind.alarm.rawValue }
                deco(&t.reminder, &t.remindBefore, &t.emoji, &t.color, &t.title, d)
                applySteps(&t.steps, d)
                place(&t, d)
                if d.emoji == nil, let g = Icons.guess(t.title) { t.emoji = g }
                ups.append(.task(t))
                if d.start == nil && d.day != nil { addOrder.append(t.id) }
            case .move:
                if isAppt {
                    guard var a = appt(d.moveID), let s = d.slot else { continue }
                    a.day = s.day; a.start = s.start; a.end = s.end
                    deco(&a.reminder, &a.remindBefore, &a.emoji, &a.color, &a.title, d)
                    applySteps(&a.steps, d)
                    ups.append(.appointment(a))
                } else {
                    guard var t = task(d.moveID) else { continue }
                    if let s = d.slot {
                        let later = (t.day ?? "") < s.day || (t.day == s.day && (t.start ?? 0) < s.start)
                        if later && t.start != nil { t.deferCount = (t.deferCount ?? 0) + 1 }
                        t.day = s.day; t.start = s.start; t.end = s.end
                    } else {
                        t.day = d.day; t.start = nil; t.end = nil
                        if d.day != nil { addOrder.append(t.id) }
                    }
                    if t.personalListID == nil { t.list = t.day == nil ? .inbox : .next }
                    deco(&t.reminder, &t.remindBefore, &t.emoji, &t.color, &t.title, d)
                    applySteps(&t.steps, d)
                    place(&t, d)
                    ups.append(.task(t))
                }
            case .delete:
                if d.isBlock {
                    if let b = block(d.moveID) { dels.append(.block(b)) }
                } else if isAppt {
                    if let a = appt(d.moveID) { dels.append(.appointment(a)) }
                } else if let t = task(d.moveID) {
                    dels.append(.task(t))
                }
            case .weekly:
                guard let ds = d.days, let st = d.start, let en = d.end else { continue }
                var b = TemplateBlock(kind: .fixed, title: d.title, days: ds, start: st, end: en)
                b.categoryID = cat(d)
                if isAppt, let a = appt(d.moveID) {
                    b.emoji = a.emoji; b.reminder = a.reminder; b.remindBefore = a.remindBefore; dels.append(.appointment(a))
                } else if let t = task(d.moveID) {
                    if t.emoji != "📝" { b.emoji = t.emoji }
                    b.reminder = t.reminder; b.remindBefore = t.remindBefore
                    dels.append(.task(t))
                }
                deco(&b.reminder, &b.remindBefore, &b.emoji, &b.color, &b.title, d)
                if d.emoji == nil, Icons.defaults.contains(b.emoji), let g = Icons.guess(b.title) { b.emoji = g }
                ups.append(.block(b))
            case .edit:
                guard var b = block(d.moveID), let ds = d.days, let st = d.start, let en = d.end else { continue }
                if d.once == true, let day = d.fromDay {
                    var mv = b.moves ?? [:]
                    mv[day] = (st == b.start && en == b.end) ? nil : [st, en]
                    b.moves = mv.isEmpty ? nil : mv
                    ups.append(.block(b))
                    continue
                }
                b.days = ds; b.start = st; b.end = en
                deco(&b.reminder, &b.remindBefore, &b.emoji, &b.color, &b.title, d)
                ups.append(.block(b))
            case .skip:
                guard let b = block(d.moveID), let day = d.fromDay else { continue }
                skips.append(OccurrenceDispositionRecord(key: "b:\(b.id.uuidString):\(day)", day: day, title: b.title,
                                                         status: d.cancel == true ? .cancelled : .skipped, start: b.span(on: day).start))
            case .set:
                let catID = d.category.flatMap { name in store.categories.first { $0.name == name.trimmingCharacters(in: .whitespaces) }?.id }
                if d.isBlock {
                    guard var b = block(d.moveID) else { continue }
                    deco(&b.reminder, &b.remindBefore, &b.emoji, &b.color, &b.title, d)
                    if let catID { b.categoryID = catID }
                    ups.append(.block(b))
                } else if isAppt {
                    guard var a = appt(d.moveID) else { continue }
                    deco(&a.reminder, &a.remindBefore, &a.emoji, &a.color, &a.title, d)
                    applySteps(&a.steps, d)
                    if let catID { a.categoryID = catID }
                    ups.append(.appointment(a))
                } else {
                    guard var t = task(d.moveID) else { continue }
                    deco(&t.reminder, &t.remindBefore, &t.emoji, &t.color, &t.title, d)
                    applySteps(&t.steps, d)
                    place(&t, d)
                    if let catID { t.categoryID = catID }
                    ups.append(.task(t))
                }
            }
        }
        guard !ups.isEmpty || !dels.isEmpty || !skips.isEmpty else {
            log.update(m.id) { $0.state = .dropped }
            log.append(ChatMessage(role: .ai, text: "这些事已经变了，再跟我说一次，我重新看。", isError: true))
            return
        }
        let n = ups.count + dels.count + skips.count
        let id = store.commit("AI 修改：\(n) 处", upserts: ups, deletes: dels, moreDispositions: skips)
        // 放进「要做」清单的，按 AI 给的顺序排到最后
        if !addOrder.isEmpty { store.moveToEnd(addOrder) }
        // 设了闹钟：第一次会问系统闹钟权限，然后马上排上
        if wantsAlarm || ups.contains(where: { if case .task(let t) = $0 { return t.reminder == ReminderKind.alarm.rawValue }; return false }) {
            Task { @MainActor in
                _ = await Reminders.shared.enableAlarms()
                await Reminders.shared.sync(store)
            }
        }
        withAnimation(Anim.smooth) { log.update(m.id) { $0.state = .added; $0.changeID = id } }
        router.say("已改好 \(tasks.count) 处", store: store)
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
                    RoundedRectangle(cornerRadius: 3).fill(V4.t3.opacity(0.35))
                        .frame(width: max(3, x(o.end) - x(o.start) - 1)).offset(x: x(o.start))
                }
                ForEach(tasks.filter { ($0.kind == .delete || $0.kind == .skip) && $0.fromDay == day && $0.fromStart != nil && $0.isOn }) { t in
                    RoundedRectangle(cornerRadius: 3).strokeBorder(V4.warn, lineWidth: 1.5)
                        .frame(width: max(4, x(t.fromEnd ?? 0) - x(t.fromStart ?? 0))).offset(x: x(t.fromStart ?? 0))
                }
                ForEach(tasks.filter { $0.kind != .delete && $0.kind != .skip && $0.day == day && $0.start != nil && $0.isOn }) { t in
                    RoundedRectangle(cornerRadius: 3).fill(V4.brand)
                        .frame(width: max(4, x(t.end ?? 0) - x(t.start ?? 0))).offset(x: x(t.start ?? 0))
                }
            }
        }
        .frame(height: 8)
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

    private func dayTitle(_ k: String) -> String {
        let today = Cal.key(store.now)
        if k == today { return "今天" }
        if k == Cal.key(Cal.add(store.now, days: -1)) { return "昨天" }
        let d = Cal.date(k)
        return "\(Cal.md(d)) 周\(Cal.dayNames[Cal.weekday(d)])"
    }

    var body: some View {
        SheetFrame(title: "最近的修改") {
            ScrollView {
                let cs = Array(store.data.changes.prefix(30))
                // Build 31：按天分组，每条只写几点和改了几处
                let days = cs.reduce(into: [String]()) { acc, c in let k = Cal.key(c.at); if acc.last != k { acc.append(k) } }
                VStack(alignment: .leading, spacing: 14) {
                    if cs.isEmpty {
                        Text("还没有修改记录").font(V4Font.meta).foregroundStyle(V4.t3)
                    }
                    ForEach(days, id: \.self) { day in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(dayTitle(day)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(V4.t2)
                            Group16 {
                                let list = cs.filter { Cal.key($0.at) == day }
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                                    if i > 0 { Divider() }
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(c.title).font(.system(size: 15)).foregroundStyle(c.undone ? V4.t3 : V4.ink).strikethrough(c.undone).lineLimit(1)
                                            Text(Cal.hm(Cal.minute(c.at)) + (c.records.count > 1 ? " · \(c.records.count) 处" : ""))
                                                .font(V4Font.meta).monospacedDigit().foregroundStyle(V4.t3)
                                        }
                                        Spacer()
                                        if c.undone {
                                            Text("已撤销").font(V4Font.meta).foregroundStyle(V4.t3)
                                        } else if !c.records.isEmpty {
                                            Button("撤销") {
                                                Feel.haptic(.select)
                                                if store.changedSince(c.id) { askUndo = c } else { store.undo(c.id); router.say("已撤销「\(c.title)」", store: store, undoable: false) }
                                            }
                                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink)
                                            .padding(.horizontal, 12).frame(height: 30)
                                            .background(V4.soft, in: Capsule())
                                        }
                                    }
                                    .frame(minHeight: 50)
                                }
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
