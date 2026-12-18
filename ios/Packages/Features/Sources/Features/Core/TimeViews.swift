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
                Text("点一个类别就开始记").font(V4Font.meta).foregroundStyle(V4.t2)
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

/// 时间刻度：从 lo 到 hi，step 分钟一格（hi 一定在里面）
enum TimeMarks {
    static func list(_ lo: Int, _ hi: Int, step: Int = 15) -> [Int] {
        guard hi > lo else { return [hi] }
        var out: [Int] = []
        var m = ((lo + step) / step) * step
        while m < hi { out.append(m); m += step }
        out.append(hi)
        return out
    }
}

/// 补一段（Build 30）：可以只记一部分——先选「到几点」，再点类别；剩下的接着记。
/// 这天第一段先问一句几点起床，之前的算睡觉。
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
        CompactSheet(initialHeight: 470) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(Cal.hm(from))–\(Cal.hm(end)) 在做什么？").font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                    .monospacedDigit()
                    .accessibilityIdentifier("gap.header")
                if store.asksWake(day: day, start: from) { wakeRow }
                HStack(spacing: 8) {
                    Text("从 \(Cal.hm(from)) 到").font(.system(size: 15)).foregroundStyle(V4.t2)
                    Picker("到几点", selection: $to) {
                        ForEach(TimeMarks.list(from, end), id: \.self) { m in
                            Text(Cal.hm(m)).monospacedDigit().tag(m)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 110, height: 110).clipped()
                    .accessibilityIdentifier("gap.until")
                    Text(Cal.dur(max(0, to - from))).font(V4Font.meta).foregroundStyle(V4.t2)
                    Spacer(minLength: 0)
                }
                TextField("可以不写，直接点类别", text: $title)
                    .font(.system(size: 16)).padding(.horizontal, 14).frame(height: 46)
                    .background(V4.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .submitLabel(.done)
                    .accessibilityIdentifier("gap.title")
                CategoryChips(selected: nil, fallback: store.sameNameCategory(title)) { c in record(c) }
                if to < end {
                    Text("记完这段，剩下的 \(Cal.hm(to))–\(Cal.hm(end)) 接着选").font(V4Font.meta).foregroundStyle(V4.t3)
                }
            }
        }
    }

    /// 几点起床：点一个时间就记下
    private var wakeRow: some View {
        Menu {
            ForEach([from] + TimeMarks.list(from, min(end, from + 6 * 60)).filter { $0 < end }, id: \.self) { m in
                Button(m == from ? "\(Cal.hm(m)) 就起了" : Cal.hm(m)) { wake(m) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sunrise")
                Text("先说一下几点起床的？")
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
            }
            .font(.system(size: 14, weight: .medium)).foregroundStyle(V4.brandInk)
            .padding(.horizontal, 14).frame(height: 44)
            .background(V4.brandSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityIdentifier("gap.wake")
    }

    private func wake(_ m: Int) {
        store.setWake(day: day, at: m)
        router.say(m > from ? "\(Cal.hm(m)) 起床，之前记成睡觉，可撤销" : "记下了，可撤销", store: store)
        if m >= end { dismiss(); return }
        from = max(from, m)
        if to <= from { to = end }
    }

    private func record(_ c: UUID) {
        let until = min(end, max(from + 1, to))
        guard store.addLog(day: day, start: from, end: until, title: title, categoryID: c) else { return }
        let name = title.trimmingCharacters(in: .whitespaces).isEmpty ? store.categoryName(c) : title
        if until < end {
            router.say("已记下：\(name) \(Cal.dur(until - from))，剩下的接着选", store: store)
            from = until
            to = end
            title = ""
        } else {
            router.say("已记下：\(name) \(Cal.dur(until - from))，可撤销", store: store)
            dismiss()
        }
    }
}

/// 改实际时间（Build 30）：默认填计划时间；结束晚了挤到后面的事，问一次要不要顺延
struct ActualTimeSheet: View {
    var occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var from: Int
    @State private var to: Int
    @State private var ask: [(occ: Occ, start: Int, end: Int)] = []
    @State private var asking = false

    init(occ: Occ, start: Int, end: Int) {
        self.occ = occ
        _from = State(initialValue: (start / 5) * 5)
        _to = State(initialValue: min(24 * 60, ((end + 4) / 5) * 5))
    }

    var body: some View {
        CompactSheet(initialHeight: 380) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(occ.title) 实际是几点到几点？").font(V4Font.sheetTitle).foregroundStyle(V4.ink).lineLimit(2)
                Text("计划 \(Cal.hm(occ.start))–\(Cal.hm(occ.end))").font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
                HStack(spacing: 4) {
                    wheel("开始", $from, Array(stride(from: 0, to: 24 * 60, by: 5)), id: "actual.start")
                    Text("到").foregroundStyle(V4.t2)
                    wheel("结束", $to, Array(stride(from: 5, through: 24 * 60, by: 5)), id: "actual.end")
                    Spacer(minLength: 0)
                    Text(to > from ? Cal.dur(to - from) : "结束要晚于开始")
                        .font(V4Font.meta).foregroundStyle(to > from ? V4.t2 : V4.warn)
                }
                Button { save() } label: {
                    Text("记下").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(to > from ? V4.brand : V4.t3, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .disabled(to <= from)
                .accessibilityIdentifier("actual.save")
            }
        }
        .confirmationDialog(askTitle, isPresented: $asking, titleVisibility: .visible) {
            Button("顺延") { commit(ask) }
            Button("不用", role: .cancel) { commit([]) }
        }
    }

    private var askTitle: String {
        guard let first = ask.first else { return "" }
        let line = "「\(first.occ.title)」顺延成 \(Cal.hm(first.start))–\(Cal.hm(first.end))"
        return ask.count > 1 ? line + " 等 \(ask.count) 件吗？" : line + " 吗？"
    }

    private func wheel(_ label: String, _ value: Binding<Int>, _ marks: [Int], id: String) -> some View {
        Picker(label, selection: value) {
            ForEach(marks, id: \.self) { m in Text(Cal.hm(m)).monospacedDigit().tag(m) }
        }
        .pickerStyle(.wheel)
        .frame(width: 96, height: 120).clipped()
        .accessibilityIdentifier(id)
    }

    private func save() {
        guard to > from else { return }
        let shift = store.actualShift(after: occ, end: to)
        if shift.isEmpty { commit([]) } else { ask = shift; asking = true }
    }

    private func commit(_ shift: [(occ: Occ, start: Int, end: Int)]) {
        store.setActual(occ, start: from, end: to, shift: shift)
        router.say(shift.isEmpty ? "实际时间记下了，可撤销" : "记下了，后面顺延了 \(shift.count) 件，可撤销", store: store)
        dismiss()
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
    @State private var editing: Occ?
    /// 每段没记录的时间记到几点（按这段的开始分钟存；没选就是整段）
    @State private var until: [Int: Int] = [:]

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
                    if !b.noActual.isEmpty {
                        HStack {
                            CapTitle(text: "打了勾、没记实际时间")
                            if b.noActual.count > 1 {
                                Button("都按计划") {
                                    let n = store.actualAsPlanned(b.noActual)
                                    router.say("\(n) 件按计划记下，可撤销", store: store)
                                }
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
                                .frame(minHeight: V4.touchTarget)
                                .accessibilityIdentifier("fill.allPlanned")
                            }
                        }
                        VStack(spacing: 8) {
                            ForEach(b.noActual) { o in noActualRow(o) }
                        }
                    }
                    if !b.gaps.isEmpty {
                        CapTitle(text: "没记录的时间 · 选到几点，再点类别")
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
        .background {
            Color.clear.sheet(item: $editing) { o in
                ActualTimeSheet(occ: o, start: o.start, end: o.end).environment(store).environment(router)
            }
        }
    }

    private func noActualRow(_ o: Occ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(o.title).font(.system(size: 15)).foregroundStyle(V4.ink).lineLimit(1)
                Text("计划 " + Cal.hm(o.start) + "–" + Cal.hm(o.end)).font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
            }
            Spacer(minLength: 0)
            Button("改时间") { editing = o }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.t2)
                .padding(.horizontal, 12).frame(height: 32).background(V4.soft, in: Capsule())
                .frame(minHeight: V4.touchTarget)
                .accessibilityIdentifier("fill.editActual")
            Button("按计划") {
                store.actualAsPlanned([o])
                router.say("\(o.title) 按计划记下，可撤销", store: store)
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brandInk)
            .padding(.horizontal, 12).frame(height: 32).background(V4.brandSoft, in: Capsule())
            .frame(minHeight: V4.touchTarget)
            .accessibilityIdentifier("fill.asPlanned")
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(V4.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        let to = min(e, max(s + 1, until[s] ?? e))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(Cal.hm(s) + "–").font(.system(size: 15, weight: .medium)).foregroundStyle(V4.ink).monospacedDigit()
                Menu {
                    ForEach(Array(TimeMarks.list(s, e).reversed()), id: \.self) { m in
                        Button(m == e ? "\(Cal.hm(m))（整段）" : Cal.hm(m)) { until[s] = m }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(Cal.hm(to)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.brandInk)
                    .padding(.horizontal, 9).frame(height: 30).background(V4.brandSoft, in: Capsule())
                }
                .accessibilityLabel("记到 \(Cal.hm(to))，点一下改")
                .accessibilityIdentifier("fill.until")
                Text(Cal.dur(to - s)).font(V4Font.meta).foregroundStyle(V4.t2)
                Spacer(minLength: 0)
                Button("写一句") { writing = GapRef(id: s, end: e) }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.brandInk)
                    .frame(minHeight: 32)
            }
            if store.asksWake(day: day, start: s) {
                Menu {
                    ForEach([s] + TimeMarks.list(s, min(e, s + 6 * 60)).filter { $0 < e }, id: \.self) { m in
                        Button(m == s ? "\(Cal.hm(m)) 就起了" : Cal.hm(m)) {
                            store.setWake(day: day, at: m)
                            until[s] = nil
                            router.say(m > s ? "\(Cal.hm(m)) 起床，之前记成睡觉，可撤销" : "记下了，可撤销", store: store)
                        }
                    }
                } label: {
                    Label("几点起床的？之前的算睡觉", systemImage: "sunrise")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.brandInk)
                        .frame(minHeight: 32)
                }
                .accessibilityIdentifier("fill.wake")
            }
            CategoryChips(selected: nil) { c in
                if store.addLog(day: day, start: s, end: to, title: "", categoryID: c) {
                    until[s] = nil
                    router.say("已记下：\(store.categoryName(c)) \(Cal.dur(to - s))" + (to < e ? "，剩下的接着选" : "，可撤销"), store: store)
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
                    Text("颜色就是它在日程里的颜色。同名的事会沿用上次的类别。左滑删除。")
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
    @State private var picked: String?

    var body: some View {
        let r = store.book(from: from, days: days)
        let b = r.book
        let rows = rowsFor(b)
        let waste = b.actual.filter { store.category($0.key)?.isWaste == true }.values.reduce(0, +)
        // Build 34：占比。有实际记录按实际算，还没有就按计划算
        let useActual = rows.contains { $0.actual > 0 }
        let total = max(1, rows.map { useActual ? $0.actual : $0.planned }.reduce(0, +))
        let share: (RowData) -> Int = { Int((Double(useActual ? $0.actual : $0.planned) * 100 / Double(total)).rounded()) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                CapTitle(text: "时间花在哪")
                Spacer()
            }
            if rows.isEmpty {
                Text("还没有记录。")
                    .font(V4Font.meta).foregroundStyle(V4.t2)
            } else {
                // Build 35：左边环形图，右边每类一行小字；点一类，环中间换成它的实际 / 计划
                let sel = rows.first { $0.name == picked }
                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        Circle().stroke(V4.soft, lineWidth: 14)
                        ForEach(Array(arcs(rows, useActual: useActual, total: total).enumerated()), id: \.offset) { _, arc in
                            Circle().trim(from: arc.from, to: arc.to)
                                .stroke(arc.color, style: StrokeStyle(lineWidth: picked == nil || picked == arc.name ? 14 : 9, lineCap: .butt))
                                .rotationEffect(.degrees(-90))
                                .opacity(picked == nil || picked == arc.name ? 1 : 0.35)
                        }
                        VStack(spacing: 1) {
                            Text(sel.map { hours(useActual ? $0.actual : $0.planned) } ?? hours(total))
                                .font(.system(size: 17, weight: .bold)).foregroundStyle(V4.ink).monospacedDigit()
                                .minimumScaleFactor(0.7).lineLimit(1)
                            Text(sel.map { "计划 " + hours($0.planned) } ?? (useActual ? "共记下" : "共计划"))
                                .font(.system(size: 10.5)).foregroundStyle(V4.t2).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(width: 112, height: 112)
                    .animation(Anim.smooth, value: picked)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(rows, id: \.name) { row in
                            Button { withAnimation(Anim.smooth) { picked = picked == row.name ? nil : row.name }; Feel.haptic(.select) } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(row.palette.dotColor()).frame(width: 7, height: 7)
                                    Text(row.name).font(.system(size: 13, weight: .medium)).foregroundStyle(row.waste ? V4.warn : V4.ink).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(hours(useActual ? row.actual : row.planned)).font(.system(size: 12.5)).foregroundStyle(V4.t2).monospacedDigit()
                                    Text("\(share(row))%").font(.system(size: 13, weight: .bold)).foregroundStyle(V4.ink).monospacedDigit()
                                        .frame(minWidth: 34, alignment: .trailing)
                                        .accessibilityIdentifier("review.share.\(row.name)")
                                }
                                .opacity(picked == nil || picked == row.name ? 1 : 0.45)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(row.name) 占 \(share(row))%，实际 \(hours(row.actual))，计划 \(hours(row.planned))")
                            .accessibilityAddTraits(.isButton)
                        }
                    }
                }
                if let sel {
                    let diff = sel.actual - sel.planned
                    Text(sel.planned == 0 ? "\(sel.name)：没有计划，实际 \(hours(sel.actual))" :
                            diff == 0 ? "\(sel.name)：和计划一样" :
                            "\(sel.name)：比计划\(diff > 0 ? "多" : "少") \(hours(abs(diff)))")
                        .font(V4Font.meta).foregroundStyle(V4.t2)
                        .transition(.opacity)
                } else {
                    Text(useActual ? "按实际记录算占比，点一类看和计划差多少" : "还没有实际记录，先按计划算占比")
                        .font(V4Font.meta).foregroundStyle(V4.t3)
                }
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

    private struct Arc { var name: String; var from: CGFloat; var to: CGFloat; var color: Color }

    /// 每类在环上占的一段，段与段之间留一点缝
    private func arcs(_ rows: [RowData], useActual: Bool, total: Int) -> [Arc] {
        var at: CGFloat = 0
        var out: [Arc] = []
        let shown = rows.filter { (useActual ? $0.actual : $0.planned) > 0 }
        let gap: CGFloat = shown.count > 1 ? 0.006 : 0
        for row in shown {
            let v = CGFloat(useActual ? row.actual : row.planned) / CGFloat(total)
            out.append(Arc(name: row.name, from: at + gap / 2, to: max(at + gap / 2 + 0.002, at + v - gap / 2), color: row.palette.dotColor()))
            at += v
        }
        return out
    }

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

/// Build 34：固定行程、吃饭这类只改这一天的时间（不动每周模板）
struct OnceTimeSheet: View {
    var occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var from: Int
    @State private var to: Int

    init(occ: Occ) {
        self.occ = occ
        _from = State(initialValue: (occ.start / 5) * 5)
        _to = State(initialValue: min(24 * 60, ((occ.end + 4) / 5) * 5))
    }

    private var block: TemplateBlock? { store.data.blocks.first { $0.id == occ.sourceID } }

    var body: some View {
        CompactSheet(initialHeight: 400) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(Cal.md(Cal.date(occ.day))) 的\(occ.title)改到几点？").font(V4Font.sheetTitle).foregroundStyle(V4.ink).lineLimit(2)
                if let b = block {
                    Text("平时 \(Cal.hm(b.start))–\(Cal.hm(b.end))，只改这一天").font(V4Font.meta).foregroundStyle(V4.t2).monospacedDigit()
                }
                HStack(spacing: 4) {
                    wheel("开始", $from, Array(stride(from: 0, to: 24 * 60, by: 5)), id: "once.start")
                    Text("到").foregroundStyle(V4.t2)
                    wheel("结束", $to, Array(stride(from: 5, through: 24 * 60, by: 5)), id: "once.end")
                    Spacer(minLength: 0)
                    Text(to > from ? Cal.dur(to - from) : "结束要晚于开始")
                        .font(V4Font.meta).foregroundStyle(to > from ? V4.t2 : V4.warn)
                }
                Button { save(from, to) } label: {
                    Text("只改这一天").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(to > from ? V4.brand : V4.t3, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .disabled(to <= from)
                .accessibilityIdentifier("once.save")
                if let b = block, b.moves?[occ.day] != nil {
                    Button("恢复平时的时间") { save(b.start, b.end) }
                        .font(.subheadline.weight(.medium)).foregroundStyle(V4.brandInk)
                        .frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                        .accessibilityIdentifier("once.reset")
                }
            }
        }
    }

    private func wheel(_ label: String, _ value: Binding<Int>, _ marks: [Int], id: String) -> some View {
        Picker(label, selection: value) {
            ForEach(marks, id: \.self) { m in Text(Cal.hm(m)).monospacedDigit().tag(m) }
        }
        .pickerStyle(.wheel)
        .frame(width: 96, height: 120).clipped()
        .accessibilityIdentifier(id)
    }

    private func save(_ s: Int, _ e: Int) {
        guard store.reschedule(occ, day: occ.day, start: s, end: e) != nil else { return }
        Feel.haptic(.drop)
        router.say("\(occ.title) 这天改成 \(Cal.hm(s))–\(Cal.hm(e))，可撤销", store: store)
        dismiss()
    }
}
