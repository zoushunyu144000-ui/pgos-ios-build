import SwiftUI

// Build 29：时间记录和类别的界面（类别选择、现在在做、没记录的时间、补记、类别设置、复盘的时间账）

/// 一排类别：点一下选中。selected 为 nil 时显示 fallback 为默认的那个。
struct CategoryChips: View {
    var selected: UUID?
    var fallback: UUID? = nil
    var onPick: (UUID) -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(store.categories.enumerated()), id: \.element.id) { i, c in
                    let on = (selected ?? fallback) == c.id
                    Button {
                        Feel.tick()
                        onPick(c.id)
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(c.palette.dotColor()).frame(width: 9, height: 9)
                            Text(c.name).font(.system(size: 13.5, weight: on ? .semibold : .medium)).lineLimit(1)
                        }
                        .foregroundStyle(on ? c.palette.inkColor() : V4.ink)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(on ? c.palette.blockColor() : V4.soft, in: Capsule())
                        .frame(minHeight: V4.touchTarget).contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(c.name + (on ? "，已选" : ""))
                    .accessibilityIdentifier("cat.\(i)")
                }
            }
            .padding(.horizontal, 2)
        }
        .accessibilityIdentifier("cat.chips")
    }
}

/// 今天页：正在做的事（没在计时的时候）
struct DoingBar: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        if let d = store.data.doing {
            let c = store.category(d.categoryID)
            HStack(spacing: 8) {
                Circle().fill(c?.palette.dotColor() ?? V4.brand).frame(width: 8, height: 8)
                Text("正在做：\(d.title)").lineLimit(1)
                Text(Cal.dur(max(1, store.doingMinutes(at: store.now)))).foregroundStyle(V4.t2).monospacedDigit()
                Spacer(minLength: 4)
                Button {
                    let m = store.stopDoing()
                    router.say(m > 0 ? "已记下：\(d.title) \(Cal.dur(m))，可撤销" : "已停下", store: store, undoable: m > 0)
                } label: {
                    Text("停下").fontWeight(.semibold).foregroundStyle(V4.brandInk)
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(V4.card, in: Capsule())
                        .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("doing.stop")
            }
            .font(.system(size: 14)).foregroundStyle(V4.ink).padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 44)
            .background(c?.palette.tintColor() ?? V4.brandSoft, in: Capsule())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("doing.bar")
        }
    }
}

/// 「现在在做…」：可以写一句，点一个类别就开始记
struct DoingSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @FocusState private var typing: Bool

    var body: some View {
        CompactSheet(initialHeight: 300) {
            VStack(alignment: .leading, spacing: 14) {
                Text("现在在做什么？").font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                TextField("可以不写，直接点类别", text: $title)
                    .focused($typing)
                    .font(.system(size: 16)).padding(.horizontal, 14).frame(height: 46)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .submitLabel(.done)
                    .accessibilityIdentifier("doing.title")
                if !store.recentLogTitles.isEmpty && title.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.recentLogTitles, id: \.self) { t in
                                Chip(symbol: nil, title: t) { start(t, store.sameNameCategory(t)) }
                            }
                        }
                        .padding(.vertical, 4).padding(.horizontal, 2)
                    }
                }
                Text("点类别开始记，开始下一件或点「停下」时自动记下来").font(V4Font.meta).foregroundStyle(V4.t2)
                CategoryChips(selected: nil, fallback: store.sameNameCategory(title)) { start(title, $0) }
            }
        }
    }

    private func start(_ t: String, _ c: UUID?) {
        let had = store.data.doing?.title
        store.startDoing(title: t, categoryID: c)
        let name = store.data.doing?.title ?? t
        router.say((had.map { "已记下\($0)，" } ?? "") + "开始记：\(name)", store: store, undoable: had != nil)
        dismiss()
    }
}

/// 时间轴上过去了、什么都没记的一段
struct UnloggedRow: View {
    var start: Int
    var end: Int
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("没记录 \(Cal.dur(end - start))").foregroundStyle(V4.t3)
                Spacer(minLength: 0)
                Text("补上").fontWeight(.semibold).foregroundStyle(V4.brandInk)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(V4.soft, in: Capsule())
            }
            .font(.system(size: 13))
            .padding(.leading, 12).padding(.trailing, 2).frame(minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(V4.dash, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(Cal.hm(start)) 到 \(Cal.hm(end)) 没记录，点一下补上")
        .accessibilityIdentifier("today.unlogged")
    }
}

/// 时间轴上一条记下的时间
struct LogRow: View {
    var log: TimeLog
    var action: () -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        let c = store.category(log.categoryID)
        Button(action: action) {
            HStack(spacing: 8) {
                Text(log.title).foregroundStyle(V4.ink).lineLimit(1)
                Text(Cal.hm(log.start) + "–" + Cal.hm(log.end)).foregroundStyle(V4.t2).monospacedDigit()
                Spacer(minLength: 0)
                Text(store.categoryName(log.categoryID)).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(c?.palette.inkColor() ?? V4.t2)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(c?.palette.tintColor() ?? V4.soft, in: Capsule())
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(V4.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("today.log")
    }
}

/// 补一段：这段在做什么？点类别就记下
struct GapFillSheet: View {
    var day: String
    var start: Int
    var end: Int
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var from: Int
    @State private var to: Int

    init(day: String, start: Int, end: Int) {
        self.day = day
        self.start = start
        self.end = end
        _from = State(initialValue: start)
        _to = State(initialValue: end)
    }

    var body: some View {
        CompactSheet(initialHeight: 320) {
            VStack(alignment: .leading, spacing: 14) {
                Text("这段时间在做什么？").font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                HStack(spacing: 8) {
                    stepper("从", $from, lo: start, hi: to - 15)
                    Text("到").foregroundStyle(V4.t2)
                    stepper("到", $to, lo: from + 15, hi: end)
                    Spacer(minLength: 0)
                    Text(Cal.dur(to - from)).font(V4Font.meta).foregroundStyle(V4.t2)
                }
                TextField("可以不写，直接点类别", text: $title)
                    .font(.system(size: 16)).padding(.horizontal, 14).frame(height: 46)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .submitLabel(.done)
                    .accessibilityIdentifier("gap.title")
                CategoryChips(selected: nil, fallback: store.sameNameCategory(title)) { c in
                    if store.addLog(day: day, start: from, end: to, title: title, categoryID: c) {
                        router.say("已记下：\(title.isEmpty ? store.categoryName(c) : title) \(Cal.dur(to - from))，可撤销", store: store)
                    }
                    dismiss()
                }
            }
        }
    }

    /// 时间点左右各一个箭头，15 分钟一格（只记一部分时用）
    private func stepper(_ label: String, _ value: Binding<Int>, lo: Int, hi: Int) -> some View {
        HStack(spacing: 2) {
            Button { value.wrappedValue = max(lo, value.wrappedValue - 15) } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 36)
            }
            .disabled(value.wrappedValue - 15 < lo)
            .accessibilityLabel(label + "早一点")
            Text(Cal.hm(value.wrappedValue)).font(.system(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(V4.ink)
            Button { value.wrappedValue = min(hi, value.wrappedValue + 15) } label: {
                Image(systemName: "chevron.right").frame(width: 28, height: 36)
            }
            .disabled(value.wrappedValue + 15 > hi)
            .accessibilityLabel(label + "晚一点")
        }
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
        .padding(.horizontal, 4).background(V4.soft, in: Capsule())
        .buttonStyle(.plain)
    }
}

/// 一条记录：改类别、改名字或删掉
struct LogSheet: View {
    var log: TimeLog
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""

    var body: some View {
        CompactSheet(initialHeight: 280) {
            VStack(alignment: .leading, spacing: 14) {
                Text(Cal.hm(log.start) + "–" + Cal.hm(log.end) + " · " + Cal.dur(log.minutes))
                    .font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
                TextField("名字", text: $title)
                    .font(.system(size: 17, weight: .semibold)).padding(.horizontal, 14).frame(height: 46)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .submitLabel(.done)
                    .onSubmit { rename() }
                CategoryChips(selected: log.categoryID) { c in
                    var l = current
                    l.categoryID = c
                    store.updateLog(l)
                    router.say("类别改成\(store.categoryName(c))", store: store)
                    dismiss()
                }
                Button(role: .destructive) {
                    store.deleteLog(current)
                    router.say("已删除这条记录，可撤销", store: store)
                    dismiss()
                } label: {
                    Label("删掉这条记录", systemImage: "trash").font(.system(size: 15))
                        .frame(minHeight: V4.touchTarget)
                }
                .accessibilityIdentifier("log.delete")
            }
        }
        .onAppear { title = log.title }
        .onDisappear { rename() }
    }

    private var current: TimeLog { (store.data.logs ?? []).first { $0.id == log.id } ?? log }

    private func rename() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != current.title, (store.data.logs ?? []).contains(where: { $0.id == log.id }) else { return }
        var l = current
        l.title = t
        store.updateLog(l)
    }
}

/// 今天页（晚上 21:30 以后）：今天还有没记的时间，点开补
struct FillPrompt: View {
    var book: DayBook
    var day: String
    @Environment(Router.self) private var router
    var body: some View {
        Button { router.sheet = .fillDay(day) } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.badge.questionmark").font(.system(size: 16, weight: .medium)).foregroundStyle(V4.brandInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text("补记今天").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    Text(summary).font(V4Font.meta).foregroundStyle(V4.t2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t3)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("today.fillPrompt")
    }

    private var summary: String {
        var parts: [String] = []
        if !book.gaps.isEmpty { parts.append("\(book.gaps.count) 段没记录") }
        if !book.unconfirmed.isEmpty { parts.append("\(book.unconfirmed.count) 件没确认") }
        return parts.joined(separator: "，") + " · 1 分钟就好"
    }
}

/// 补记一天：没确认的点「做了 / 没做」，没记录的点一个类别
struct FillDaySheet: View {
    var day: String
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var writing: GapRef?

    struct GapRef: Identifiable {
        var id: Int
        var end: Int
    }

    var body: some View {
        let b = store.book(Cal.date(day))
        SheetFrame(title: day == Cal.key(store.now) ? "补记今天" : "补记 " + Cal.md(Cal.date(day)), trailing: ("完成", { dismiss() }, true)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !b.needsFill {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle").font(.system(size: 34)).foregroundStyle(V4.brand)
                            Text("这天的时间都记好了").font(.system(size: 16, weight: .semibold)).foregroundStyle(V4.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 40)
                        .accessibilityIdentifier("fill.done")
                    }
                    if !b.unconfirmed.isEmpty {
                        HStack {
                            CapTitle(text: "没确认的安排")
                            if b.unconfirmed.count > 1 {
                                Button("都按计划做了") {
                                    let n = store.confirmAsPlanned(b.unconfirmed)
                                    router.say("按计划做了 \(n) 件，可撤销", store: store)
                                }
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
                                .frame(minHeight: V4.touchTarget)
                                .accessibilityIdentifier("fill.allDone")
                            }
                        }
                        VStack(spacing: 8) {
                            ForEach(b.unconfirmed) { o in unconfirmedRow(o) }
                        }
                    }
                    if !b.gaps.isEmpty {
                        CapTitle(text: "没记录的时间 · 点一个类别就记下")
                        VStack(spacing: 10) {
                            ForEach(b.gaps.map { [$0.0, $0.1] }, id: \.self) { g in gapRow(g[0], g[1]) }
                        }
                    }
                }
                .padding(.horizontal, V4.pad).padding(.vertical, 14)
                .animation(Anim.smooth, value: store.motionTick)
            }
        }
        .sheet(item: $writing) { g in
            GapFillSheet(day: day, start: g.id, end: g.end).environment(store).environment(router)
        }
    }

    private func unconfirmedRow(_ o: Occ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(o.title).font(.system(size: 15)).foregroundStyle(V4.ink).lineLimit(1)
                Text(Cal.hm(o.start) + "–" + Cal.hm(o.end)).font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button("没做") {
                if store.resolve(o, as: .skipped) {
                    router.say("没做：\(o.title)，这段时间可以补上在做什么", store: store,
                               reasonFor: ReasonTarget(key: o.key, day: o.day, start: o.start))
                }
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.t2)
            .padding(.horizontal, 12).frame(height: 32).background(V4.soft, in: Capsule())
            .frame(minHeight: V4.touchTarget)
            .accessibilityIdentifier("fill.skip")
            Button("做了") {
                store.confirmAsPlanned([o])
                router.say("做了：\(o.title)，可撤销", store: store)
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
            .padding(.horizontal, 12).frame(height: 32).background(V4.brandSoft, in: Capsule())
            .frame(minHeight: V4.touchTarget)
            .accessibilityIdentifier("fill.did")
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(V4.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func gapRow(_ s: Int, _ e: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Cal.hm(s) + "–" + Cal.hm(e)).font(.system(size: 15, weight: .medium)).foregroundStyle(V4.ink).monospacedDigit()
                Text(Cal.dur(e - s)).font(V4Font.meta).foregroundStyle(V4.t2)
                Spacer(minLength: 0)
                Button("写一句") { writing = GapRef(id: s, end: e) }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.brandInk)
                    .frame(minHeight: 32)
            }
            CategoryChips(selected: nil) { c in
                if store.addLog(day: day, start: s, end: e, title: "", categoryID: c) {
                    router.say("已记下：\(store.categoryName(c)) \(Cal.dur(e - s))，可撤销", store: store)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(V4.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fill.gap")
    }
}

/// 设置 › 时间类别：改名、换颜色、加、删，标哪个算浪费
struct CategoriesSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var editing: TimeCategory?

    var body: some View {
        SheetFrame(title: "时间类别") {
            List {
                Section {
                    ForEach(Array(store.categories.enumerated()), id: \.element.id) { i, c in
                        Button { editing = c } label: {
                            HStack(spacing: 12) {
                                Circle().fill(c.palette.blockColor()).frame(width: 22, height: 22)
                                    .overlay(Circle().stroke(c.palette.inkColor().opacity(0.25), lineWidth: 0.5))
                                Text(c.name).foregroundStyle(V4.ink)
                                if c.isWaste { Text("算浪费").font(V4Font.meta).foregroundStyle(V4.t2) }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t3)
                            }
                            .frame(minHeight: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("categories.row.\(i)")
                    }
                    .onDelete { idx in
                        var list = store.categories
                        guard list.count - idx.count >= 1 else { return }
                        let names = idx.map { list[$0].name }.joined(separator: "、")
                        list.remove(atOffsets: idx)
                        store.saveCategories(list, title: "删类别：\(names)")
                        router.say("已删除\(names)，用它的事变成未分类，可撤销", store: store)
                    }
                    Button {
                        let used = Set(store.categories.map(\.color))
                        let color = Palette.choices.indices.first { !used.contains($0) } ?? 0
                        editing = TimeCategory(name: "", color: color)
                    } label: {
                        Label("加一个类别", systemImage: "plus")
                    }
                    .accessibilityIdentifier("categories.add")
                } footer: {
                    Text("每段时间算一个类别，颜色就是它在日程里的颜色。固定行程默认算第一个，生活必需、目标时间各算自己的类别；同名的事会沿用上一次的类别。左滑可以删除。")
                }
            }
        }
        .sheet(item: $editing) { c in
            CategoryEditor(category: c).environment(store).environment(router)
        }
    }
}

struct CategoryEditor: View {
    @State var category: TimeCategory
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private var isNew: Bool { !store.categories.contains { $0.id == category.id } }

    var body: some View {
        SheetFrame(title: isNew ? "加类别" : "改类别", trailing: ("保存", save, !category.name.trimmingCharacters(in: .whitespaces).isEmpty)) {
            Form {
                Section {
                    TextField("名字，比如 事工、神学学习", text: $category.name)
                        .accessibilityIdentifier("category.name")
                }
                Section("颜色") {
                    ColorDots(selection: Binding(get: { category.color }, set: { category.color = $0 ?? category.color }),
                              fallback: category.palette)
                }
                Section {
                    Toggle("算作浪费", isOn: Binding(get: { category.isWaste }, set: { category.waste = $0 ? true : nil }))
                } footer: {
                    Text("复盘里会单独算出浪费了多少时间。")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        category.name = category.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = store.categories
        if let i = list.firstIndex(where: { $0.id == category.id }) { list[i] = category } else { list.append(category) }
        store.saveCategories(list, title: isNew ? "加类别：\(category.name)" : "改类别：\(category.name)")
        router.say(isNew ? "已加类别：\(category.name)" : "已保存", store: store)
        dismiss()
    }
}

/// 复盘：时间花在哪（实际 vs 计划、浪费、没记录、超时）
struct TimeSpentSection: View {
    var from: Date
    var days: Int
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let r = store.book(from: from, days: days)
        let b = r.book
        let rows = rowsFor(b)
        let maxM = max(1, rows.map { max($0.actual, $0.planned) }.max() ?? 1)
        let waste = b.actual.filter { store.category($0.key)?.isWaste == true }.values.reduce(0, +)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("时间花在哪").font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                Spacer()
                Text("实际 / 计划").font(V4Font.meta).foregroundStyle(V4.t3)
            }
            if rows.isEmpty {
                Text("还没有记录。打勾、计时、「现在在做」和补记的时间都会算进来。")
                    .font(V4Font.meta).foregroundStyle(V4.t2)
            }
            ForEach(rows, id: \.name) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Circle().fill(row.palette.dotColor()).frame(width: 8, height: 8)
                        Text(row.name).font(.system(size: 14, weight: .medium)).foregroundStyle(row.waste ? V4.warn : V4.ink)
                        Spacer()
                        Text(hours(row.actual)).font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink).monospacedDigit()
                        Text("/ " + hours(row.planned)).font(V4Font.meta).foregroundStyle(V4.t3).monospacedDigit()
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(V4.soft)
                            Capsule().stroke(row.palette.dotColor().opacity(0.6), lineWidth: 1)
                                .frame(width: geo.size.width * CGFloat(row.planned) / CGFloat(maxM))
                                .opacity(row.planned > 0 ? 1 : 0)
                            Capsule().fill(row.palette.blockColor())
                                .frame(width: max(row.actual > 0 ? 6 : 0, geo.size.width * CGFloat(row.actual) / CGFloat(maxM)))
                        }
                    }
                    .frame(height: 8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.name) 实际 \(hours(row.actual))，计划 \(hours(row.planned))")
            }
            let facts = factLine(b, waste: waste, unlogged: r.unlogged, unconfirmed: r.unconfirmed)
            if !facts.isEmpty {
                Text(facts).font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 2)
                    .accessibilityIdentifier("review.timeFacts")
            }
            if r.unlogged > 0 || r.unconfirmed > 0 {
                Button { router.sheet = .fillDay(Cal.key(store.now)) } label: {
                    Text("补记今天").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.brandInk)
                        .padding(.horizontal, 14).frame(height: 34).background(V4.brandSoft, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("review.fill")
            }
        }
        .padding(16)
        .background(V4.card, in: RoundedRectangle(cornerRadius: V4.panelRadius, style: .continuous))
        .accessibilityIdentifier("review.timeSpent")
    }

    private struct RowData { var name: String; var palette: Palette; var actual: Int; var planned: Int; var waste: Bool }

    private func rowsFor(_ b: DayBook) -> [RowData] {
        var out: [RowData] = store.categories.compactMap { c -> RowData? in
            let a = b.actual[c.id] ?? 0, p = b.planned[c.id] ?? 0
            return a + p > 0 ? RowData(name: c.name, palette: c.palette, actual: a, planned: p, waste: c.isWaste) : nil
        }
        let a = b.actual.filter { store.category($0.key) == nil }.values.reduce(0, +)
        let p = b.planned.filter { store.category($0.key) == nil }.values.reduce(0, +)
        if a + p > 0 { out.append(RowData(name: "未分类", palette: .fixed, actual: a, planned: p, waste: false)) }
        return out
    }

    private func factLine(_ b: DayBook, waste: Int, unlogged: Int, unconfirmed: Int) -> String {
        var parts: [String] = []
        if waste > 0 { parts.append("浪费 " + hours(waste)) }
        if unlogged > 0 { parts.append("没记录 " + hours(unlogged)) }
        if unconfirmed > 0 { parts.append("没确认 \(unconfirmed) 件") }
        if b.overrun > 0 { parts.append("超时 \(b.overrun) 次") }
        if b.late > 0 { parts.append("晚开始 \(b.late) 次") }
        if b.skipped > 0 { parts.append("没做 \(b.skipped) 次") }
        return parts.joined(separator: " · ")
    }

    private func hours(_ m: Int) -> String {
        if m == 0 { return "0" }
        if m < 60 { return "\(m) 分" }
        let h = Double(m) / 60
        return h == h.rounded() ? "\(Int(h)) 小时" : String(format: "%.1f 小时", h)
    }
}
