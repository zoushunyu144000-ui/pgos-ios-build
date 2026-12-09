import SwiftUI

/// 清单：收集箱 → 整理成「自己做 / 交给别人 / 待自动化」，另外可以自己建清单（书单、兴趣、娱乐、个人项目、灵感……）。
struct ListsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft = ""
    @State private var showDone = false
    @State private var open: Set<String> = ["inbox", "next"]
    @State private var addDrafts: [UUID: String] = [:]
    @State private var newListName = ""
    @State private var showNewList = false
    @State private var renaming: PersonalList?
    @State private var renameText = ""
    @FocusState private var typing: Bool

    private let fixedLists: [TaskList] = [.inbox, .next, .waiting, .automate]

    var body: some View {
        ScrollView {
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

                let dl = store.deadlineTasks
                if !dl.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CapTitle(text: "有截止的")
                        Group16 {
                            ForEach(Array(dl.enumerated()), id: \.element.id) { i, t in
                                if i > 0 { Divider() }
                                row(t)
                            }
                        }
                    }
                }

                let dlIDs = Set(dl.map(\.id))
                ForEach(fixedLists, id: \.self) { l in
                    let ts = store.data.tasks.filter { $0.list == l && $0.personalListID == nil && $0.doneAt == nil && !(l == .next && dlIDs.contains($0.id)) }
                    section(key: l.rawValue, title: l.title, count: ts.count, tasks: ts, personal: nil)
                }

                ForEach(store.personalLists) { pl in
                    let ts = store.data.tasks.filter { $0.personalListID == pl.id && $0.doneAt == nil }
                    section(key: pl.id.uuidString, title: pl.emoji + " " + pl.name, count: ts.count, tasks: ts, personal: pl)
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
                            ForEach(Array(done.prefix(30).enumerated()), id: \.element.id) { i, t in
                                if i > 0 { Divider() }
                                row(t)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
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
