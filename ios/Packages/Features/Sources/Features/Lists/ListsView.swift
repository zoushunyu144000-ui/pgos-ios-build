import SwiftUI

/// 清单：收集箱 → 整理成「自己做 / 交给别人 / 待自动化」，另外可以自己建清单（书单、兴趣、娱乐、个人项目、灵感……）。
struct ListsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft = ""
    @State private var showDone = false
    @State private var open: Set<String> = []
    @State private var selectedFixed: TaskList?
    @State private var addDrafts: [UUID: String] = [:]
    @State private var newListName = ""
    @State private var showNewList = false
    @State private var renaming: PersonalList?
    @State private var renameText = ""
    @State private var multiSelect = false
    @State private var selection: Set<UUID> = []
    @State private var showDeleteConfirm = false
    @FocusState private var typing: Bool

    private let fixedLists: [TaskList] = [.inbox, .next, .waiting, .automate]

    var body: some View {
        Group {
            if let list = selectedFixed {
                fixedDetail(list)
            } else {
                ScrollView { home }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
            }
        }
        .alert("新建清单", isPresented: $showNewList) {
            TextField("例：书单、想看的电影", text: $newListName)
            Button("建好") {
                if store.addPersonalList(name: newListName) != nil { router.say("清单已建好，可撤销", store: store) }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("改清单名字", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名字", text: $renameText)
            Button("保存") {
                if let r = renaming { store.renamePersonalList(r.id, name: renameText); router.say("清单已改名，可撤销", store: store) }
                renaming = nil
            }
            Button("取消", role: .cancel) { renaming = nil }
                }
        .alert("删除所选事项？", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) { deleteSelection() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("有关联完成记录或拆分项目的事项会保留；其余删除可从提示条撤销。")
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: V4.sectionSpacing) {
            HStack {
                Text("清单").font(V4Font.title).foregroundStyle(V4.ink)
                Spacer()
                RoundButton(symbol: "plus", label: "新事项") { router.sheet = .task(TaskItem(title: "", list: .inbox)) }
            }
            HStack(spacing: 8) {
                TextField("收集一件事，回车放进收集箱", text: $draft)
                    .font(V4Font.body).focused($typing).submitLabel(.done)
                    .onSubmit { capture() }
                if !draft.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("放入") { capture() }.font(.system(size: 14, weight: .semibold))
                }
            }
            .padding(.horizontal, V4.cardInset).frame(minHeight: V4.cardH).v4Card()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(fixedLists, id: \.self) { list in
                    fixedCard(list)
                }
            }
            .accessibilityIdentifier("lists.fixedGrid")

            let deadlines = store.deadlineTasks
            if !deadlines.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CapTitle(text: "有截止的")
                    Group16 {
                        ForEach(Array(deadlines.enumerated()), id: \.element.id) { index, task in
                            if index > 0 { Divider() }
                            row(task)
                        }
                    }
                }
                .accessibilityIdentifier("lists.deadlines")
            }

            if !store.personalLists.isEmpty {
                CapTitle(text: "我的清单")
            }
            ForEach(store.personalLists) { pl in
                let tasks = store.data.tasks.filter { $0.personalListID == pl.id && $0.doneAt == nil }
                section(key: pl.id.uuidString, title: pl.emoji + " " + pl.name, count: tasks.count, tasks: tasks, personal: pl)
            }

            Button { newListName = ""; showNewList = true } label: {
                Label("新建清单", systemImage: "plus").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(V4.brandInk)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).padding(.leading, 4)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lists.new")

            let done = store.data.tasks.filter { $0.doneAt != nil }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
            if !done.isEmpty {
                Button { withAnimation(.easeInOut(duration: 0.2)) { showDone.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text("已完成 \(done.count)").font(V4Font.cap).foregroundStyle(V4.t2)
                        Image(systemName: showDone ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3)
                        Spacer()
                    }
                    .padding(.leading, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showDone {
                    Group16 {
                        ForEach(Array(done.prefix(30).enumerated()), id: \.element.id) { i, task in
                            if i > 0 { Divider() }
                            row(task)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
    }

    private func fixedCard(_ list: TaskList) -> some View {
        let tasks = store.data.tasks.filter { $0.list == list && $0.personalListID == nil && $0.doneAt == nil }
        return Button { selectedFixed = list } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(fixedTitle(list)).font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3)
                }
                Spacer(minLength: 0)
                Text("\(tasks.count) 件").font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 82, alignment: .leading).v4Card(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(fixedTitle(list))，\(tasks.count) 件")
        .accessibilityIdentifier("list.fixed.\(list.rawValue)")
    }

    private func fixedDetail(_ list: TaskList) -> some View {
        let tasks = store.data.tasks
            .filter { $0.list == list && $0.personalListID == nil && $0.doneAt == nil }
            .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
        return List {
            HStack {
                Button {
                    selectedFixed = nil
                    multiSelect = false
                    selection.removeAll()
                } label: {
                    Image(systemName: "chevron.left").frame(width: V4.touchTarget, height: V4.touchTarget)
                }
                .accessibilityLabel("返回清单首页")
                Text(fixedTitle(list)).font(V4Font.title).foregroundStyle(V4.ink)
                Spacer()
                Button(multiSelect ? "完成" : "多选") {
                    multiSelect.toggle()
                    if !multiSelect { selection.removeAll() }
                }
                .font(.system(size: 14, weight: .semibold)).frame(minHeight: V4.touchTarget)
                if !multiSelect {
                    RoundButton(symbol: "plus", label: "新事项") { router.sheet = .task(TaskItem(title: "", list: list)) }
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: V4.pad, bottom: 4, trailing: V4.pad))
            .listRowBackground(V4.bg)
            .listRowSeparator(.hidden)

            if tasks.isEmpty {
                Text("这里还是空的").font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: V4.touchTarget)
                    .listRowBackground(V4.bg).listRowSeparator(.hidden)
            } else {
                if multiSelect {
                    Button(selection.count == tasks.count ? "取消全选" : "全选当前分类") {
                        selection = selection.count == tasks.count ? [] : Set(tasks.map(\.id))
                    }
                    .font(.system(size: 13.5, weight: .semibold)).frame(minHeight: V4.touchTarget)
                    .listRowBackground(V4.bg).listRowSeparator(.hidden)
                }
                ForEach(tasks) { task in
                    detailRow(task)
                        .draggable(task.id.uuidString)
                        .dropDestination(for: String.self) { values, _ in
                            guard let value = values.first, let source = UUID(uuidString: value) else { return false }
                            store.reorderTask(source, before: task.id)
                            return true
                        }
                        .listRowBackground(V4.card)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(V4.bg)
        .safeAreaInset(edge: .bottom) {
            if multiSelect && !selection.isEmpty { multiToolbar.padding(.horizontal, V4.pad).padding(.bottom, 6) }
        }
    }
    private func detailRow(_ task: TaskItem) -> some View {
        Group {
            if multiSelect {
                Button {
                    if selection.contains(task.id) { selection.remove(task.id) } else { selection.insert(task.id) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: selection.contains(task.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selection.contains(task.id) ? V4.brand : V4.t3)
                            .frame(width: V4.touchTarget, height: V4.touchTarget)
                        Text(task.title).font(.system(size: 15)).foregroundStyle(V4.ink).lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                row(task)
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button("完成") { router.sheet = .finish(store.occ(for: task)) }.tint(V4.brand)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("删除", role: .destructive) { selection = [task.id]; showDeleteConfirm = true }
                        Button("移动") { selection = [task.id]; multiSelect = true }
                    }
                    .contextMenu { taskMenu(task) }
            }
        }
    }

    @ViewBuilder private func taskMenu(_ task: TaskItem) -> some View {
        Button("完成") { router.sheet = .finish(store.occ(for: task)) }
        Menu("移动到") {
            ForEach(fixedLists, id: \.self) { list in
                Button(fixedTitle(list)) { move([task.id], to: list) }
            }
            ForEach(store.personalLists) { list in
                Button(list.emoji + " " + list.name) { move([task.id], to: .someday, personalListID: list.id) }
            }
        }
        Button("编辑 / 重新安排") { router.sheet = .task(task) }
        Button("删除", role: .destructive) { selection = [task.id]; showDeleteConfirm = true }
    }

    private var multiToolbar: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(fixedLists, id: \.self) { list in
                    Button(fixedTitle(list)) { moveSelection(to: list) }
                }
                ForEach(store.personalLists) { list in
                    Button(list.emoji + " " + list.name) { moveSelection(to: .someday, personalListID: list.id) }
                }
            } label: {
                Label("移动", systemImage: "folder").frame(minHeight: V4.touchTarget)
            }
            Button { completeSelection() } label: {
                Label("完成", systemImage: "checkmark.circle").frame(minHeight: V4.touchTarget)
            }
            Button(role: .destructive) { showDeleteConfirm = true } label: {
                Label("删除", systemImage: "trash").frame(minHeight: V4.touchTarget)
            }
        }
        .font(.system(size: 13.5, weight: .semibold)).padding(.horizontal, 12).v4Card(16)
    }

    private func move(_ ids: Set<UUID>, to list: TaskList, personalListID: UUID? = nil) {
        let count = store.moveTasks(ids, to: list, personalListID: personalListID)
        if count > 0 { router.say("已移动 \(count) 件，可撤销", store: store) }
    }

    private func moveSelection(to list: TaskList, personalListID: UUID? = nil) {
        move(selection, to: list, personalListID: personalListID)
        selection.removeAll()
        multiSelect = false
    }

    private func completeSelection() {
        let tasks = store.data.tasks.filter { selection.contains($0.id) && $0.doneAt == nil }
        for task in tasks { store.complete(store.occ(for: task), minutes: nil, countsForOutcome: false) }
        selection.removeAll()
        multiSelect = false
        if !tasks.isEmpty { router.say("已完成 \(tasks.count) 件，可逐条撤销", store: store) }
    }

    private func deleteSelection() {
        let protected = store.deleteTasks(selection)
        let deleted = selection.count - protected.count
        selection.removeAll()
        multiSelect = false
        if protected.isEmpty {
            if deleted > 0 { router.say("已删除 \(deleted) 件，可撤销", store: store) }
        } else {
            router.say("删除了 \(deleted) 件；\(protected.count) 件有关联记录，已保留", store: store, undoable: deleted > 0)
        }
    }
    private func fixedTitle(_ list: TaskList) -> String {
        list == .automate ? "自动化" : list.title
    }
    // MARK: 一个清单的区块

    @ViewBuilder
    private func section(key: String, title: String, count: Int, tasks: [TaskItem], personal: PersonalList?) -> some View {
        let isOpen = open.contains(key)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    if isOpen { open.remove(key) } else { open.insert(key) }
                } label: {
                    HStack(spacing: 6) {
                        Text(title).font(V4Font.cap).foregroundStyle(V4.t2)
                        Text("\(count)").font(V4Font.meta).foregroundStyle(V4.t3)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3)
                            .rotationEffect(.degrees(isOpen ? 0 : -90))
                        Spacer()
                    }
                    .padding(.leading, 4).frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listhead.\(key)")
                if let pl = personal {
                    Menu {
                        Button("改名字") { renameText = pl.name; renaming = pl }
                        Button("上移") { store.movePersonalList(pl.id, by: -1); router.say("清单已上移，可撤销", store: store) }
                        Button("下移") { store.movePersonalList(pl.id, by: 1); router.say("清单已下移，可撤销", store: store) }
                        Button("删除清单（条目回收集箱）", role: .destructive) {
                            store.deletePersonalList(pl.id)
                            router.say("清单已删，条目放回收集箱，可撤销", store: store)
                        }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.t3)
                            .frame(width: 36, height: 32)
                    }
                }
            }
            Collapsible(open: isOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    if tasks.isEmpty {
                        Text("空").font(V4Font.meta).foregroundStyle(V4.t3).padding(.leading, 4)
                    } else {
                        Group16 {
                            ForEach(Array(tasks.enumerated()), id: \.element.id) { i, t in
                                if i > 0 { Divider() }
                                row(t)
                                    .draggable(t.id.uuidString)
                                    .dropDestination(for: String.self) { values, _ in
                                        guard let value = values.first, let source = UUID(uuidString: value) else { return false }
                                        store.reorderTask(source, before: t.id)
                                        return true
                                    }
                                    .contextMenu { taskMenu(t) }
                            }
                        }
                    }
                    if let pl = personal {
                        HStack(spacing: 8) {
                            TextField("加一条", text: Binding(get: { addDrafts[pl.id] ?? "" }, set: { addDrafts[pl.id] = $0 }))
                                .font(V4Font.body).submitLabel(.done)
                                .onSubmit { addItem(to: pl) }
                            if !(addDrafts[pl.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                                Button("放入") { addItem(to: pl) }.font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .padding(.horizontal, V4.cardInset).frame(minHeight: 44).v4Card()
                    }
                }
            }
        }
        .draggable(personal?.id.uuidString ?? key)
        .dropDestination(for: String.self) { values, _ in
            guard let target = personal?.id, let value = values.first, let source = UUID(uuidString: value) else { return false }
            store.reorderPersonalList(source, before: target)
            return true
        }
    }

    private func addItem(to pl: PersonalList) {
        let s = (addDrafts[pl.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        var t = TaskItem(title: s, emoji: pl.emoji, list: .someday)
        t.personalListID = pl.id
        store.saveTask(t, title: "加到\(pl.name)：\(s)")
        addDrafts[pl.id] = ""
    }

    private func capture() {
        let s = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        store.saveTask(TaskItem(title: s, list: .inbox), title: "收集：\(s)")
        draft = ""
        router.say("已放进收集箱", store: store)
    }

    private func row(_ t: TaskItem) -> some View {
        let done = t.doneAt != nil
        var sub: [String] = []
        var warn = false
        if let d = t.deadline, !done { let x = store.deadlineText(d); sub.append(x.text); warn = x.urgent }
        if let day = t.day, let s = t.start {
            let d = Cal.date(day)
            sub.append("排在\(Cal.key(d) == Cal.key(store.now) ? "今天" : "周" + Cal.dayNames[Cal.weekday(d)]) \(Cal.hm(s))")
        }
        if let e = t.estimate, !done { sub.append(Cal.dur(e)) }
        if let o = t.owner, !o.isEmpty, !done { sub.append("交给 \(o)") }
        if let n = t.partNo, let c = t.partCount { sub.append("第 \(n)/\(c) 段") }
        if !t.why.isEmpty && sub.isEmpty { sub.append(t.why) }
        return HStack(spacing: 4) {
            CheckCircle(on: done) {
                if done {
                    store.uncomplete("t:" + t.id.uuidString)
                    router.say("已取消完成", store: store)
                } else {
                    router.sheet = .finish(store.occ(for: t))
                }
            }
            .padding(.leading, -12)
            Button { router.sheet = .task(t) } label: {
                HStack(spacing: 8) {
                    Text(t.emoji).font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.system(size: 15.5)).foregroundStyle(done ? V4.t3 : V4.ink).strikethrough(done)
                        if !sub.isEmpty { Text(sub.joined(separator: " · ")).font(V4Font.meta).foregroundStyle(warn ? V4.warn : V4.t2) }
                    }
                    .padding(.vertical, 8)
                    Spacer()
                }
                .frame(minHeight: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
