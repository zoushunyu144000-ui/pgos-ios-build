import SwiftUI

struct ListsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showCompleted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Set<UUID> = []
    @State private var current: Scope?
    @State private var multiSelect = false
    @State private var selection: Set<UUID> = []
    @State private var revealed: UUID?
    @State private var editList: ListEdit?
    @State private var more: TaskItem?
    @State private var deleteIDs: Set<UUID> = []
    @State private var askDelete = false
    @State private var batchDay = Date()
    @State private var batchStart = 9 * 60
    @State private var arrangeBatch = false
    @State private var batchError = false

    private enum Scope: Equatable {
        case fixed(TaskList), personal(UUID)
    }

    private struct ListEdit: Identifiable {
        let id = UUID()
        var list: PersonalList?
    }

    private let fixedLists: [TaskList] = [.inbox, .next, .automate, .waiting]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                if let current { detail(current) }
                else { home }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
            .animation(Anim.calm(Anim.smooth, reduceMotion), value: store.motionTick)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { revealed = nil }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let current, multiSelect { selectionToolbar(items: tasks(in: current, done: false)) }
        }
        .sheet(item: $editList) { editor in
            PersonalListEditor(list: editor.list) { name, icon in
                if let list = editor.list {
                    store.editPersonalList(list.id, name: name, emoji: icon)
                } else {
                    store.addPersonalList(name: name, emoji: icon)
                }
                router.say("清单已保存，可撤销", store: store)
            }
        }
        .sheet(isPresented: $arrangeBatch) { batchSheet }
        .confirmationDialog("事项操作", isPresented: presence($more), presenting: more) { item in
            if item.doneAt == nil {
                Button("完成") { router.complete(store.occ(for: item), store: store) }
                Button("安排时间") { openEditor(item, schedule: true) }
            } else {
                Button("补充记录") { router.sheet = .finish(store.occ(for: item)) }
            }
            Button("移动至清单") { router.sheet = .moveTasks([item.id]) }
            Button("编辑事项") { router.sheet = .task(item) }
            Button("删除", role: .destructive) { confirmDelete([item.id]) }
        }
        .alert("删除所选事项？", isPresented: $askDelete) {
            Button("删除", role: .destructive) { deleteSelection() }
            Button("取消", role: .cancel) { deleteIDs = [] }
        } message: {
            Text("有关联完成记录或拆分项目的事项会保留，其余删除可以撤销。")
        }
    }

    @ViewBuilder private var home: some View {
        HStack {
            Text("清单").font(V4Font.title).foregroundStyle(V4.ink)
            Spacer()
            RoundButton(symbol: "plus", label: "新事项") { addTask(nil) }
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(fixedLists, id: \.self) { fixedCard($0) }
        }
        .accessibilityIdentifier("lists.fixedGrid")

        weeklyCard

        HStack {
            CapTitle(text: "我的清单")
            Spacer()
            Button { editList = ListEdit() } label: { Label("新建清单", systemImage: "plus") }
                .font(.subheadline.weight(.medium)).frame(minHeight: V4.touchTarget)
                .accessibilityIdentifier("lists.new")
        }

        ReorderableStack(items: store.personalLists, handleHeight: 72,
                         move: { id, target, after in store.placePersonalList(id, relativeTo: target, after: after) }) { list, allowsActivation in
            personalCard(list, allowsActivation: allowsActivation)
        }

        if !store.deadlineTasks.isEmpty {
            CapTitle(text: "有截止的")
            ForEach(store.deadlineTasks) { task in taskRow(task) }
        }
    }

    /// v6：每周固定行程（上课、上班、礼拜），点进去加、改、删
    private var weeklyCard: some View {
        let fixed = store.data.blocks.filter { $0.kind == .fixed }
            .sorted { ($0.days.min() ?? 0, $0.start) < ($1.days.min() ?? 0, $1.start) }
        return Button { router.sheet = .template } label: {
            HStack(spacing: 14) {
                Glyph(emoji: "🗓", tint: V4.soft, size: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text("每周固定").font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                    Text(fixed.isEmpty ? "上课、上班这类每周都有的" : fixed.prefix(3).map(\.title).joined(separator: "、") + (fixed.count > 3 ? " 等 \(fixed.count) 个" : ""))
                        .font(.footnote).foregroundStyle(V4.t2).lineLimit(1)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(V4.t2)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .v4Card(20).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("lists.weekly")
    }

    private func fixedCard(_ list: TaskList) -> some View {
        let count = tasks(in: .fixed(list), done: false).count
        let icons: [TaskList: String] = [.inbox: "📥", .next: "💼", .automate: "🤖", .waiting: "🙏"]
        return Button { enter(.fixed(list)) } label: {
            // Build 32：四个入口做成大方块：图标在上，名字和件数在下
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Glyph(emoji: icons[list] ?? "📌", tint: list == .automate ? V4.brandSoft : V4.soft, size: 46)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(V4.t3)
                        .padding(.top, 4)
                }
                Spacer(minLength: 14)
                Text(title(for: list)).font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                // Build 31：空的清单写「空」，淡一点
                Text(count == 0 ? "空" : "\(count) 件").font(.footnote).foregroundStyle(count == 0 ? V4.t3 : V4.t2).monospacedDigit()
                    .padding(.top, 2)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .v4Card(20).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("list.fixed.\(list.rawValue)")
    }

    private func personalCard(_ list: PersonalList, allowsActivation: @escaping () -> Bool) -> some View {
        let scope = Scope.personal(list.id)
        let tasks = tasks(in: scope, done: false)
        let open = expanded.contains(list.id)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    guard allowsActivation() else { return }
                    if open { expanded.remove(list.id) } else { expanded.insert(list.id) }
                    revealed = nil
                } label: {
                    HStack(spacing: 12) {
                        Glyph(emoji: Icons.shown(list.emoji, list.name), tint: V4.brandSoft, size: 40)
                        Text(list.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !tasks.isEmpty { Text("\(tasks.count) 件").font(.caption).foregroundStyle(V4.t2) }
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption2).foregroundStyle(V4.t2)
                    }
                    .padding(.leading, 16).frame(minHeight: 72)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listhead.\(list.id.uuidString)")
                .accessibilityValue(open ? "已展开" : "已收起")
                Menu {
                    Button("查看完整清单") { enter(scope) }
                    Button("编辑清单与图标") { editList = ListEdit(list: list) }
                    Button("删除清单，事项回收集箱", role: .destructive) {
                        store.deletePersonalList(list.id)
                        router.say("清单已删除，事项移入收集箱，可撤销", store: store)
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.subheadline).foregroundStyle(V4.t2)
                        .frame(width: V4.touchTarget, height: V4.touchTarget)
                }
                .accessibilityLabel("清单操作")
            }
            Collapsible(open: open) {
                VStack(spacing: V4.cardSpacing) {
                    Divider().padding(.horizontal, 6)
                    taskGroups(tasks, selecting: false)
                    HStack {
                        Button("查看全部") { enter(scope) }
                        Spacer()
                        Button("添加事项") { addTask(scope) }
                    }
                    .font(.footnote.weight(.medium)).frame(minHeight: V4.touchTarget)
                }
                .padding(.horizontal, 8).padding(.bottom, 4)
            }
        }
        .v4Card(20)
    }

    private func stepsInfo(_ t: TaskItem) -> (done: Int, total: Int)? {
        let s = t.steps ?? []
        return s.isEmpty ? nil : (s.filter(\.done).count, s.count)
    }

    @ViewBuilder private func detail(_ scope: Scope) -> some View {
        let active = tasks(in: scope, done: false)
        let completed = tasks(in: scope, done: true)
        HStack(spacing: 4) {
            Button { current = nil; exitSelection() } label: {
                Image(systemName: "chevron.left").frame(width: V4.touchTarget, height: V4.touchTarget)
            }
            .accessibilityLabel("返回清单首页")
            Text(title(for: scope)).font(V4Font.title).foregroundStyle(V4.ink)
            Spacer()
            Button(multiSelect ? "退出" : "多选") {
                if multiSelect { exitSelection() }
                else { revealed = nil; multiSelect = true }
            }
            .frame(minHeight: V4.touchTarget).padding(.horizontal, 4)
            .accessibilityIdentifier("lists.multi")
            if !multiSelect {
                RoundButton(symbol: "plus", label: "新事项") { addTask(scope) }
            }
        }
        if active.isEmpty {
            Text("这里还没有待处理事项").font(.subheadline).foregroundStyle(V4.t2)
                .padding(V4.cardInset)
        } else {
            taskGroups(active, selecting: multiSelect)
        }
        if !multiSelect && !completed.isEmpty {
            TimePill(symbol: "checkmark", title: "已完成", count: completed.count, fill: V4.any, open: showCompleted) {
                showCompleted.toggle()
            }
            Collapsible(open: showCompleted) {
                VStack(spacing: V4.cardSpacing) {
                    ForEach(completed) { task in taskRow(task) }
                }
            }
        }
    }

    @ViewBuilder private func taskGroups(_ tasks: [TaskItem], selecting: Bool) -> some View {
        // Build 34：有截止的（缴费、续费、验收）排最前，按日子近远；其余照自己排的顺序
        let dated = tasks.filter { $0.day == nil && $0.deadline != nil && $0.doneAt == nil }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
        let flexible = tasks.filter { $0.day == nil && !($0.deadline != nil && $0.doneAt == nil) }
        let scheduled = tasks.filter { $0.day != nil }.sorted {
            ($0.day ?? "", $0.start ?? 0) < ($1.day ?? "", $1.start ?? 0)
        }
        if selecting {
            ForEach(dated + flexible + scheduled) { task in taskRow(task, selecting: true) }
        } else {
            ForEach(dated) { task in taskRow(task) }
            ReorderableStack(items: flexible, move: { id, target, after in
                store.placeTask(id, relativeTo: target, after: after)
            }) { task, allowsActivation in taskRow(task, allowsActivation: allowsActivation) }
            ForEach(scheduled) { task in taskRow(task) }
        }
    }

    @ViewBuilder private func taskRow(_ task: TaskItem, selecting: Bool = false,
                                          allowsActivation: @escaping () -> Bool = { true }) -> some View {
        let completed = task.doneAt != nil
        let occurrence = store.occ(for: task)
        let disposition = task.day == nil ? nil : store.disposition(occurrence.key, day: occurrence.day, start: occurrence.start)
        let picked = selection.contains(task.id)
        let accent = completed ? nil : task.deadline.map {
            // Build 34：交给别人的写「验收」，其余写截止；重复的标每月/每年
            let d = store.deadlineText($0).text
            return task.list == .waiting && task.personalListID == nil ? d.replacingOccurrences(of: "截止", with: "验收") : d
        }
        let card = TaskCard(emoji: Icons.shown(task.emoji, task.title), tint: Palette.task.tintColor(), title: task.title,
                            subtitle: disposition?.status.title ?? metadata(task), done: completed, accent: accent,
                            selection: selecting ? picked : nil,
                            onMore: selecting ? nil : { more = task },
                            onCheck: selecting || disposition != nil ? nil : { complete(task) },
                            steps: selecting ? nil : stepsInfo(task), stepsOpen: StepsUI.shared.open.contains("list" + task.id.uuidString),
                            onSteps: { withAnimation(Anim.smooth) { StepsUI.shared.toggle("list" + task.id.uuidString) } },
                            stepsContent: AnyView(StepsChecklist(occ: store.occ(for: task))))
        if selecting {
            Button {
                if picked { selection.remove(task.id) } else { selection.insert(task.id) }
            } label: { card }
            .buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
            .accessibilityIdentifier("list.select.\(task.title)")
        } else if completed || disposition != nil {
            card.onTapGesture { router.sheet = .occ(store.occ(for: task)) }
                .accessibilityAction { router.sheet = .occ(store.occ(for: task)) }
        } else {
            SwipeTaskRow(id: task.id, revealed: $revealed, leading: task.day == nil ? [
                TaskShortcut(title: "完成", symbol: "checkmark", color: V4.brandInk) { complete(task) },
                TaskShortcut(title: "放到今天", symbol: "sun.max") {
                    withAnimation(Anim.smooth) { _ = store.putOnDay([task.id]) }
                    router.say("已放到今天要做", store: store)
                },
                TaskShortcut(title: "安排", symbol: "calendar") { openEditor(task, schedule: true) }
            ] : [
                TaskShortcut(title: "完成", symbol: "checkmark", color: V4.brandInk) { complete(task) },
                TaskShortcut(title: "安排", symbol: "calendar") { openEditor(task, schedule: true) }
            ], trailing: [
                TaskShortcut(title: "移动", symbol: "folder") { router.sheet = .moveTasks([task.id]) },
                TaskShortcut(title: "删除", symbol: "trash", color: .red) { confirmDelete([task.id]) }
            ]) {
                card.onTapGesture { if allowsActivation() { router.sheet = .occ(store.occ(for: task)) } }
                    .accessibilityAction { router.sheet = .occ(store.occ(for: task)) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(task.title)
            .accessibilityIdentifier("list.task.\(task.title)")
        }
    }

    private func metadata(_ task: TaskItem) -> String {
        if let doneAt = task.doneAt { return "完成于 " + Cal.md(doneAt) }
        var parts: [String] = []
        if let day = task.day, let start = task.start { parts.append(Cal.md(Cal.date(day)) + " " + Cal.hm(start)) }
        // Build 34：交给别人的，接单人放最前；有截止的写清哪天
        if let owner = task.owner, !owner.isEmpty { parts.append("接单：" + owner) }
        else if task.list == .waiting && task.personalListID == nil { parts.append("还没写接单人") }
        if let r = AppStore.repeatText(task.repeats) { parts.append(r) }
        if let estimate = task.estimate { parts.append(Cal.dur(estimate)) }
        if let part = task.partNo, let total = task.partCount { parts.append("第 \(part)/\(total) 段") }
        return parts.isEmpty ? task.why : parts.joined(separator: " · ")
    }

    private func selectionToolbar(items: [TaskItem]) -> some View {
        let all = Set(items.map(\.id))
        let canArrange = !selection.isEmpty && items.filter { selection.contains($0.id) }.allSatisfy { $0.day == nil }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("已选 \(selection.count) 件").font(.footnote.weight(.medium)).monospacedDigit()
                Spacer()
                Button(!all.isEmpty && selection == all ? "取消全选" : "全选") {
                    selection = selection == all ? [] : all
                }
                .frame(minHeight: V4.touchTarget)
                .disabled(all.isEmpty)
                .accessibilityIdentifier("lists.selectAll")
            }
            HStack {
                Button("移动") {
                    router.sheet = .moveTasks(selection)
                    exitSelection()
                }
                Spacer()
                Button("完成") {
                    let count = store.completeTasks(selection)
                    exitSelection()
                    if count > 0 { router.say("已完成 \(count) 件，可撤销", store: store) }
                }
                Spacer()
                Button("安排") {
                    batchDay = store.now; batchStart = store.awake.0; batchError = false; arrangeBatch = true
                }
                .disabled(!canArrange)
                Spacer()
                Button("删除", role: .destructive) { confirmDelete(selection) }
            }
            .frame(minHeight: V4.touchTarget).disabled(selection.isEmpty)
        }
        .font(.footnote.weight(.medium)).padding(.horizontal, 12).v4Card(16)
        .padding(.horizontal, V4.pad).padding(.bottom, 6)
    }

    private var batchSheet: some View {
        SheetFrame(title: "批量安排") {
            Form {
                DatePicker("日期", selection: $batchDay, in: Cal.cal.startOfDay(for: store.now)..., displayedComponents: .date)
                DatePicker("从", selection: minuteBinding($batchStart), displayedComponents: .hourAndMinute)
                Text("按清单顺序安排预计时长，保留已有安排。有冲突时整批保持原样。")
                    .font(.footnote).foregroundStyle(V4.t2)
                if batchError {
                    Text("请选择 15 分钟刻度，并检查空闲时长和截止时间。").font(.footnote).foregroundStyle(V4.warn)
                }
                Button("确认安排") {
                    if store.scheduleTasks(selection, day: Cal.key(batchDay), start: batchStart) {
                        arrangeBatch = false
                        exitSelection()
                        router.say("已批量安排，可撤销", store: store)
                    } else { batchError = true }
                }
            }
        }
    }

    private func presence<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func enter(_ scope: Scope) {
        current = scope
        showCompleted = false
        exitSelection()
    }
    private func exitSelection() { multiSelect = false; selection = []; revealed = nil }

    private func tasks(in scope: Scope, done: Bool) -> [TaskItem] {
        store.data.tasks.filter { task in
            guard (task.doneAt != nil) == done else { return false }
            // 已经放到某天要做（有日子、没有几点）的，只在今天页出现，不在清单里重复
            if !done && task.day != nil && task.start == nil && task.personalListID == nil { return false }
            switch scope {
            case .fixed(let list): return task.list == list && task.personalListID == nil
            case .personal(let id): return task.personalListID == id
            }
        }
    }

    private func title(for list: TaskList) -> String { list == .automate ? "自动化" : list.title }
    private func title(for scope: Scope) -> String {
        switch scope {
        case .fixed(let list): title(for: list)
        case .personal(let id): store.personalLists.first { $0.id == id }?.name ?? "清单"
        }
    }

    private func addTask(_ scope: Scope?) {
        var task = TaskItem(title: "")
        if case .fixed(let list)? = scope { task.list = list }
        if case .personal(let id)? = scope {
            task.list = .someday
            task.personalListID = id
            task.emoji = store.personalLists.first { $0.id == id }?.emoji ?? task.emoji
        }
        router.sheet = .task(task)
    }

    private func openEditor(_ task: TaskItem, schedule: Bool) {
        router.sheet = schedule ? .scheduleTask(task) : .task(task)
    }

    private func complete(_ task: TaskItem) {
        router.toggleCompletion(store.occ(for: task), store: store)
    }

    private func confirmDelete(_ ids: Set<UUID>) { deleteIDs = ids; askDelete = true }

    private func deleteSelection() {
        let protected = store.deleteTasks(deleteIDs)
        let count = deleteIDs.count - protected.count
        deleteIDs = []
        exitSelection()
        if !protected.isEmpty {
            router.say("已删除 \(count) 件，\(protected.count) 件受保护", store: store, undoable: count > 0)
        } else if count > 0 {
            router.say("已删除 \(count) 件，可撤销", store: store)
        }
    }
}

private struct PersonalListEditor: View {
    let save: (String, String) -> Void
    @State private var name: String
    @State private var icon: String
    @Environment(\.dismiss) private var dismiss

    init(list: PersonalList?, save: @escaping (String, String) -> Void) {
        self.save = save
        _name = State(initialValue: list?.name ?? "")
        _icon = State(initialValue: list?.emoji ?? "📖")
    }

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        SheetFrame(title: "清单设置", trailing: ("保存", {
            save(trimmed, icon)
            dismiss()
        }, !trimmed.isEmpty)) {
            Form {
                HStack {
                    EmojiField(emoji: $icon)
                    TextField("清单名称", text: $name).accessibilityIdentifier("lists.name")
                }
                .v4Row()
            }
        }
        .presentationDetents([.medium])
    }
}
