import SwiftUI

struct ListsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var draft = ""
    @State private var showDone = false
    @State private var open: Set<TaskList> = [.inbox, .next]
    @FocusState private var typing: Bool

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

                ForEach(TaskList.allCases, id: \.self) { l in
                    let dlIDs = Set(dl.map(\.id))
                    let ts = store.data.tasks.filter { $0.list == l && $0.doneAt == nil && !(l == .next && dlIDs.contains($0.id)) }
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { if open.contains(l) { _ = open.remove(l) } else { _ = open.insert(l) } }
                        } label: {
                            HStack(spacing: 6) {
                                Text(l.title).font(V4Font.cap).foregroundStyle(V4.t2)
                                Text("\(ts.count)").font(V4Font.meta).foregroundStyle(V4.t3)
                                Image(systemName: open.contains(l) ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(V4.t3)
                                Spacer()
                            }
                            .padding(.leading, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if open.contains(l) {
                            if ts.isEmpty {
                                Text("空").font(V4Font.meta).foregroundStyle(V4.t3).padding(.leading, 4)
                            } else {
                                Group16 {
                                    ForEach(Array(ts.enumerated()), id: \.element.id) { i, t in
                                        if i > 0 { Divider() }
                                        row(t)
                                    }
                                }
                            }
                        }
                    }
                }

                let done = store.data.tasks.filter { $0.doneAt != nil }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
                if !done.isEmpty {
                    Button { withAnimation { showDone.toggle() } } label: {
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
        if let o = t.owner, !o.isEmpty, !done { sub.append("交给 \(o)") }
        if let n = t.partNo, let c = t.partCount { sub.append("第 \(n)/\(c) 段") }
        if !t.why.isEmpty && sub.isEmpty { sub.append(t.why) }
        return HStack(spacing: 4) {
            CheckCircle(on: done) {
                if done {
                    store.uncomplete("t:" + t.id.uuidString)
                    router.say("已取消完成", store: store)
                } else {
                    store.complete(store.occ(for: t), minutes: nil, countsForOutcome: false)
                    router.say("完成了「\(t.title)」", store: store)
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
