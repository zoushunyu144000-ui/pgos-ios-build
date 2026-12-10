import SwiftUI

struct PlanView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var weekOffset = 0
    @State private var zoomDay: Date?

    var body: some View {
        @Bindable var router = router
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ModeSwitch(goals: $router.planGoals)
                    Spacer()
                    if !router.planGoals {
                        Chip(symbol: "repeat", title: "正常周") { router.sheet = .template }
                        RoundButton(symbol: "plus", label: "加约定") {
                            let d = zoomDay ?? (weekOffset == 0 ? Cal.cal.startOfDay(for: store.now) : store.monday(offset: weekOffset))
                            let s = Cal.cal.isDate(d, inSameDayAs: store.now)
                                ? max(store.data.awakeStart, min(20 * 60, ((Cal.minute(store.now) + 59) / 60) * 60))
                                : min(23 * 60, store.data.awakeStart)
                            router.sheet = .appointment(Appointment(title: "", day: Cal.key(d), start: s, end: s + 60))
                        }
                    } else {
                        RoundButton(symbol: "plus", label: "新目标") { router.sheet = .editGoal(Goal(title: "")) }
                    }
                }
                if router.planGoals {
                    GoalsList()
                } else if let d = zoomDay {
                    DayZoom(date: d) { withAnimation(.easeInOut(duration: 0.25)) { zoomDay = nil } }
                } else {
                    weekBoard
                }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
    }

    private var weekBoard: some View {
        let week = store.week(offset: weekOffset)
        let mon = store.monday(offset: weekOffset)
        let issues = week.flatMap(\.issues)
        let sign = weekOffset > 0 ? "+" : ""
        let weekTitle: String = weekOffset == 0 ? "本周" : weekOffset == 1 ? "下周" : weekOffset == -1 ? "上周" : "第 \(sign)\(weekOffset) 周"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text("\(Cal.md(mon)) – \(Cal.md(Cal.add(mon, days: 6)))")
                    .font(V4Font.cardTitle).foregroundStyle(V4.ink)
                    .accessibilityLabel("\(weekTitle)，\(Cal.md(mon))至\(Cal.md(Cal.add(mon, days: 6)))")
                Spacer()
                RoundButton(symbol: "chevron.left", label: "上一周") { withAnimation(.easeInOut(duration: 0.25)) { weekOffset -= 1 } }
                RoundButton(symbol: "chevron.right", label: "下一周") { withAnimation(.easeInOut(duration: 0.25)) { weekOffset += 1 } }
            }

            if !issues.isEmpty {
                Button { router.sheet = .issues(week.map { Cal.key($0.date) }.joined(separator: ",")) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(V4.warnDot).frame(width: 7, height: 7)
                        Text("\(issues.count) 处安排需要处理").font(V4Font.cardTitle).foregroundStyle(V4.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(V4Font.meta).foregroundStyle(V4.t2)
                    }
                    .padding(.horizontal, 11).frame(minHeight: V4.touchTarget).v4Card(14)
                }
                .buttonStyle(.plain)
            }

            WeekBoard(week: week.map { ($0.date, $0.items) }, onDay: { d in withAnimation(.easeInOut(duration: 0.25)) { zoomDay = d } },
                      onOcc: { router.sheet = .occ($0) },
                      onSlot: { router.sheet = .quickAdd($0) },
                      onMove: { occurrence, day, start, end in
                          guard let conflicts = store.reschedule(occurrence, day: Cal.key(day), start: start, end: end) else {
                              router.say("固定安排请到正常周里修改", store: store, undoable: false)
                              return
                          }
                          if let conflict = conflicts.first {
                              router.say("已改到 \(Cal.md(day)) \(Cal.hm(start))–\(Cal.hm(end))，和「\(conflict.title)」重叠", store: store)
                          } else {
                              router.say("已改到 \(Cal.md(day)) \(Cal.hm(start))–\(Cal.hm(end))", store: store)
                          }
                      })

            Legend()
        }
    }
}

struct ModeSwitch: View {
    @Binding var goals: Bool
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { g in
                Button { withAnimation(.easeInOut(duration: 0.2)) { goals = g } } label: {
                    Text(g ? "目标" : "本周").font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(goals == g ? V4.ink : V4.t3)
                        .frame(width: 56, height: 30)
                        .background(goals == g ? V4.card : Color.clear, in: Capsule())
                        .frame(minHeight: V4.touchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(V4.soft).frame(height: 36) }
    }
}

/// 周看板：7 列，每小时 33pt。留白表示空闲，固定行程与生活必需用浅色区分。
struct WeekBoard: View {
    var week: [(Date, [Occ])]
    var onDay: (Date) -> Void
    var onOcc: (Occ) -> Void
    var onSlot: (QuickSlot) -> Void
    var onMove: (Occ, Date, Int, Int) -> Void
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var sel: (col: Int, a: Int, b: Int)?
    @State private var drag: BlockDrag?
    @State private var zoomLevel = V4.defaultWeekZoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let colMin: CGFloat = 43
    private let gutter: CGFloat = 26

    private var hourH: CGFloat { V4.weekHourHeights[zoomLevel] }

    private struct BlockDrag: Equatable {
        var id: String
        var dx: CGFloat
        var dy: CGFloat
        var resize: Bool
    }

    var body: some View {
        let aw = store.awake
        let items = week.flatMap { $0.1 }
        let startH = min(aw.0, items.map(\.start).min() ?? aw.0) / 60
        let endH = (max(aw.1, items.map(\.end).max() ?? aw.1) + 59) / 60
        let height = CGFloat(endH - startH) * hourH
        let today = Cal.key(store.now)
        let totalW = gutter + 7 * colMin + 6 * V4.weekColumnSpacing
        ScrollView(.horizontal, showsIndicators: false) {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("周总览").font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.ink)
                Button("日详情") { onDay(week.first(where: { Cal.key($0.0) == today })?.0 ?? week[0].0) }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t2)
                    .frame(minHeight: V4.touchTarget)
                Spacer(minLength: 4)
                Button { zoomLevel = max(0, zoomLevel - 1) } label: {
                    Image(systemName: "minus.magnifyingglass").frame(width: V4.touchTarget, height: V4.touchTarget)
                }
                .disabled(zoomLevel == 0)
                .accessibilityLabel("缩小周看板")
                Button { zoomLevel = min(V4.weekHourHeights.count - 1, zoomLevel + 1) } label: {
                    Image(systemName: "plus.magnifyingglass").frame(width: V4.touchTarget, height: V4.touchTarget)
                }
                .disabled(zoomLevel == V4.weekHourHeights.count - 1)
                .accessibilityLabel("放大周看板")
            }
            .frame(width: totalW - gutter)
            .padding(.leading, gutter)
            HStack(spacing: V4.weekColumnSpacing) {
                ForEach(week, id: \.0) { item in
                    let d = item.0
                    let isT = Cal.key(d) == today
                    Button { onDay(d) } label: {
                        VStack(spacing: 3) {
                            Text(Cal.dayNames[Cal.weekday(d)]).font(.system(size: 11, weight: .medium)).foregroundStyle(V4.t3)
                            Text("\(Cal.dayNumber(d))").font(.system(size: 14.5, weight: isT ? .semibold : .regular))
                                .foregroundStyle(isT ? V4.card : V4.ink)
                                .frame(width: 30, height: 30)
                                .background(isT ? V4.ink : Color.clear, in: Circle())
                        }
                        .frame(maxWidth: .infinity).frame(height: V4.touchTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("放大周\(Cal.dayNames[Cal.weekday(d)])")
                }
            }
            .padding(.leading, gutter)
            GeometryReader { geo in
                let spacing = V4.weekColumnSpacing
                let colW = (geo.size.width - gutter - spacing * 6) / 7
                let columnStride = colW + spacing
                ZStack(alignment: .topLeading) {
                    // 空白点击层：点哪天哪个时间，就在那里新增（块是按钮，盖在上面，点块仍是看详情）
                    Color.clear
                        .frame(width: geo.size.width - gutter, height: height)
                        .contentShape(Rectangle())
                        .offset(x: gutter)
                        .onTapGesture(count: 1, coordinateSpace: .local) { p in
                            // The clear hit layer already starts after the time gutter, so
                            // `p.x` is column-local. Subtracting `gutter` here shifts every
                            // real tap toward the previous day.
                            let m = SlotMath.minute(forY: p.y, hourHeight: hourH, firstHour: startH)
                            guard let i = SlotMath.column(forX: p.x - gutter, columnWidth: colW, spacing: spacing) else {
                                recordProbe(kind: "tap", x: p.x, y: p.y, column: nil, minute: m, called: false, reason: "未命中列")
                                return
                            }
                            guard i >= 0, i < week.count else {
                                recordProbe(kind: "tap", x: p.x, y: p.y, column: i, minute: m, called: false, reason: "列越界")
                                return
                            }
                            recordProbe(kind: "tap", x: p.x, y: p.y, column: i, minute: m, called: true)
                            onSlot(QuickSlot(day: Cal.key(week[i].0), start: m))
                        }
                        .gesture(
                            LongPressGesture(minimumDuration: 0.4)
                                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                                .onChanged { v in
                                    guard case .second(true, let d?) = v else { return }
                                    let a = SlotMath.minute(forY: d.startLocation.y, hourHeight: hourH, firstHour: startH)
                                    guard let i = SlotMath.column(forX: d.startLocation.x - gutter, columnWidth: colW, spacing: spacing) else {
                                        recordProbe(kind: "press", x: d.startLocation.x, y: d.startLocation.y, column: nil, minute: a, called: false, reason: "起点未命中列")
                                        return
                                    }
                                    guard i >= 0, i < week.count else {
                                        recordProbe(kind: "press", x: d.startLocation.x, y: d.startLocation.y, column: i, minute: a, called: false, reason: "起点列越界")
                                        return
                                    }
                                    let b = SlotMath.minute(forY: d.location.y, hourHeight: hourH, firstHour: startH)
                                    sel = (i, min(a, b), max(a, b) + SlotMath.snap)
                                }
                                .onEnded { v in
                                    defer { sel = nil }
                                    guard case .second(true, let d?) = v else {
                                        recordProbe(kind: "press", x: nil, y: nil, column: nil, minute: nil, called: false, reason: "长按或拖动未完成")
                                        return
                                    }
                                    let minute = SlotMath.minute(forY: d.location.y, hourHeight: hourH, firstHour: startH)
                                    guard let s = sel else {
                                        recordProbe(kind: "press", x: d.location.x, y: d.location.y, column: nil, minute: minute, called: false, reason: "没有框选状态")
                                        return
                                    }
                                    // 手指拖出当天这一列就算取消
                                    let endCol = SlotMath.column(forX: d.location.x - gutter, columnWidth: colW, spacing: spacing)
                                    guard endCol == s.col else {
                                        recordProbe(kind: "press", x: d.location.x, y: d.location.y, column: endCol, minute: minute, called: false, reason: "终点离开起点列\(s.col)")
                                        return
                                    }
                                    recordProbe(kind: "press", x: d.location.x, y: d.location.y, column: s.col, minute: s.a, called: true)
                                    onSlot(QuickSlot(day: Cal.key(week[s.col].0), start: s.a, end: min(s.b, 24 * 60)))
                                }
                        )
                        .accessibilityElement()
                        .accessibilityLabel("本周空白时间，点一下新增，长按拖动框选一段")
                        .accessibilityIdentifier("plan.weekBlank")
                        .accessibilityAction {
                            let preferred = week.firstIndex { Cal.key($0.0) == today } ?? 0
                            let start = max(store.data.awakeStart, min(20 * 60, SlotMath.minute(
                                forY: CGFloat(12 - startH) * hourH,
                                hourHeight: hourH,
                                firstHour: startH
                            )))
                            recordProbe(kind: "tap", x: nil, y: nil, column: preferred, minute: start, called: true, reason: "无障碍激活")
                            onSlot(QuickSlot(day: Cal.key(week[preferred].0), start: start))
                        }
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(router.weekTapProbe)
                        .accessibilityIdentifier("plan.weekTapProbe")
                    ForEach(Array(stride(from: startH, through: endH, by: 3)), id: \.self) { h in
                        Text("\(h)").font(.system(size: 9.5)).foregroundStyle(V4.t3)
                            .frame(width: gutter - 4, alignment: .trailing)
                            .offset(y: CGFloat(h - startH) * hourH - 6)
                            .allowsHitTesting(false)
                        Rectangle().fill(V4.line).frame(width: geo.size.width - gutter, height: 0.5)
                            .offset(x: gutter, y: CGFloat(h - startH) * hourH)
                            .allowsHitTesting(false)
                    }
                    if let s = sel {
                        RoundedRectangle(cornerRadius: 6).fill(V4.brand.opacity(0.22))
                            .overlay(alignment: .topLeading) {
                                Text("\(Cal.hm(s.a))–\(Cal.hm(s.b)) · \(Cal.dur(s.b - s.a))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(V4.brandInk).padding(2)
                            }
                            .frame(width: colW, height: CGFloat(s.b - s.a) / 60 * hourH)
                            .offset(x: gutter + CGFloat(s.col) * columnStride, y: CGFloat(s.a - startH * 60) / 60 * hourH)
                            .allowsHitTesting(false)
                    }
                    ForEach(Array(week.enumerated()), id: \.element.0) { i, day in
                        let x = gutter + CGFloat(i) * columnStride
                        if Cal.key(day.0) == today {
                            V4.todayCol.frame(width: colW, height: height).offset(x: x).allowsHitTesting(false)
                        }
                        ForEach(day.1) { o in
                            let live = drag?.id == o.id ? drag : nil
                            let moved = live.map {
                                SlotMath.moved(start: o.start, end: o.end, deltaY: $0.dy, hourHeight: hourH, firstHour: startH)
                            } ?? (o.start, o.end)
                            let shown = live?.resize == true
                                ? SlotMath.resized(start: o.start, end: o.end, deltaY: live?.dy ?? 0, hourHeight: hourH)
                                : moved
                            block(o, col: i, colW: colW, stride: columnStride, firstHour: startH, shown: shown)
                                .offset(
                                    x: x + (o.half ? colW / 2 : 0) + (live?.resize == false ? live?.dx ?? 0 : 0),
                                    y: CGFloat(shown.0 - startH * 60) / 60 * hourH + 1
                                )
                                .zIndex(live == nil ? 0 : 4)
                        }
                    }
                    if week.contains(where: { Cal.key($0.0) == today }) {
                        let m = Cal.minute(store.now)
                        if m >= startH * 60 && m <= endH * 60 {
                            let i = week.firstIndex { Cal.key($0.0) == today } ?? 0
                            Rectangle().fill(V4.brand).frame(width: colW, height: 1.5)
                                .offset(x: gutter + CGFloat(i) * columnStride, y: CGFloat(m - startH * 60) / 60 * hourH)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(height: height + 4)
        }
        .frame(width: totalW)
        .padding(.trailing, 6)
        }
        .simultaneousGesture(
            MagnificationGesture().onEnded { scale in
                if scale > 1.08 { zoomLevel = min(V4.weekHourHeights.count - 1, zoomLevel + 1) }
                if scale < 0.92 { zoomLevel = max(0, zoomLevel - 1) }
            }
        )
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: zoomLevel)
        .padding(.vertical, 8)
        .v4Card(18)
    }

    @ViewBuilder private func block(_ o: Occ, col: Int, colW: CGFloat, stride: CGFloat, firstHour: Int, shown: (Int, Int)) -> some View {
        let p = store.palette(for: o)
        let w = o.half ? colW / 2 : colW
        let h = max(3, CGFloat(shown.1 - shown.0) / 60 * hourH - 2)
        let life = o.kind == .life
        let soft = life || o.kind == .fixed
        let movable = o.kind == .appt || o.kind == .task
        let label = ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: min(8, h / 2), style: .continuous)
                .fill(soft ? V4.ink.opacity(0.06) : p.blockColor())
            if soft {
                RoundedRectangle(cornerRadius: min(8, h / 2), style: .continuous)
                    .strokeBorder(V4.ink.opacity(0.14), lineWidth: 1)
            }
            if h >= 22 && w >= 20 && !life {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shortName(o.title, h: h))
                        .font(.system(size: 12, weight: .medium)).lineLimit(h >= 34 ? 2 : 1)
                    if drag?.id == o.id && h >= 32 {
                        Text("\(Cal.hm(shown.0))–\(Cal.hm(shown.1))").font(.system(size: 9.5))
                    }
                }
                .foregroundStyle(p.inkColor()).minimumScaleFactor(0.7)
                .padding(.horizontal, 2).padding(.top, 2)
            }
            if o.conflictWith != nil || o.trimmedBy != nil {
                Circle().fill(V4.warnDot).frame(width: 6, height: 6).offset(x: w - 3, y: -3)
            }
        }
        .frame(width: w, height: h)
        .opacity(store.isDone(o.key) ? 0.45 : 1)
        .contentShape(Rectangle())
        .shadow(color: .black.opacity(drag?.id == o.id ? 0.16 : 0), radius: 7, y: 3)
        .scaleEffect(drag?.id == o.id ? 1.025 : 1)

        Group {
            if movable {
                label
                    .onTapGesture { onOcc(o) }
                    .gesture(
                        LongPressGesture(minimumDuration: 0.35)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                guard case .second(true, let movement) = value else { return }
                                drag = BlockDrag(id: o.id, dx: movement?.translation.width ?? 0, dy: movement?.translation.height ?? 0, resize: false)
                            }
                            .onEnded { value in
                                defer { drag = nil }
                                guard case .second(true, let movement?) = value else { return }
                                let target = min(6, max(0, col + Int((movement.translation.width / stride).rounded())))
                                let time = SlotMath.moved(start: o.start, end: o.end, deltaY: movement.translation.height, hourHeight: hourH, firstHour: firstHour)
                                onMove(o, week[target].0, time.0, time.1)
                            }
                    )
                    .overlay(alignment: .bottom) {
                        if h >= 20 {
                            Capsule().fill(p.inkColor().opacity(0.42)).frame(width: min(22, w - 4), height: 4).padding(.bottom, 2)
                                .frame(width: w, height: 18)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 4)
                                        .onChanged { drag = BlockDrag(id: o.id, dx: 0, dy: $0.translation.height, resize: true) }
                                        .onEnded { movement in
                                            let time = SlotMath.resized(start: o.start, end: o.end, deltaY: movement.translation.height, hourHeight: hourH)
                                            onMove(o, week[col].0, time.0, time.1)
                                            drag = nil
                                        }
                                )
                        }
                    }
                    .accessibilityHint("长按拖动改日期或时间，拖下沿调整时长")
            } else {
                Button { onOcc(o) } label: { label }.buttonStyle(.plain)
                    .accessibilityHint("固定安排已锁定，点按查看详情")
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: drag)
        .accessibilityLabel("\(o.title) \(Cal.hm(shown.0)) 到 \(Cal.hm(shown.1))")
    }

    private func shortName(_ s: String, h: CGFloat) -> String {
        let t = s.split(separator: " ").first.map(String.init) ?? s
        return h >= 34 ? String(t.prefix(4)) : String(t.prefix(2))
    }

    private func recordProbe(
        kind: String,
        x: CGFloat?,
        y: CGFloat?,
        column: Int?,
        minute: Int?,
        called: Bool,
        reason: String? = nil
    ) {
        router.weekTapProbeSequence += 1
        let xText = x.map { String(format: "%.1f", Double($0)) } ?? "none"
        let yText = y.map { String(format: "%.1f", Double($0)) } ?? "none"
        let columnText = column.map(String.init) ?? "none"
        let minuteText = minute.map(String.init) ?? "none"
        let status = called ? "已调用" : (reason.map { "被拒(\($0))" } ?? "被拒")
        router.weekTapProbe = "\(kind)#\(router.weekTapProbeSequence) x=\(xText) y=\(yText) col=\(columnText) min=\(minuteText) slot=\(status)"
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(V4.weekFixed, "固定")
            item(V4.lifeFill, "生活")
            item(Palette.goal(0).blockColor(), "目标")
            item(Palette.appt.blockColor(), "约定")
            item(Palette.task.blockColor(), "事项")
            Text("留白为空闲")
        }
        .font(.system(size: 11)).foregroundStyle(V4.t2).frame(maxWidth: .infinity)
        .accessibilityIdentifier("plan.weekLegend")
    }
    private func item(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t) }
    }
}

/// 单日放大：每小时 64pt，真实比例，小块也能看清
struct DayZoom: View {
    var date: Date
    var onBack: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showList = false
    @State private var drag: DragState?
    @State private var sel: (a: Int, b: Int)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let hourH: CGFloat = 64
    private let gutter: CGFloat = 40

    struct DragState: Equatable { var id: String; var dy: CGFloat; var resize: Bool }

    /// 长按拖动/拖下沿松手后落盘：只改约定和排了时间的事项；碰到固定行程不覆盖，只提示
    private func commit(_ o: Occ, _ new: (Int, Int), in items: [Occ]) {
        guard new.0 != o.start || new.1 != o.end else { return }
        guard let conflicts = store.reschedule(o, day: o.day, start: new.0, end: new.1) else {
            router.say("固定安排请到正常周里修改", store: store, undoable: false)
            return
        }
        let hit = conflicts.filter { $0.kind == .fixed || $0.kind == .appt }
        if let f = hit.first {
            router.say("已改到 \(Cal.hm(new.0))–\(Cal.hm(new.1))，和「\(f.title)」重叠，固定行程没动", store: store)
        } else {
            router.say("已改到 \(Cal.hm(new.0))–\(Cal.hm(new.1))", store: store)
        }
    }

    var body: some View {
        let r = store.day(date)
        let aw = store.awake
        let startH = min(aw.0, r.items.map(\.start).min() ?? aw.0) / 60
        let endH = (max(aw.1, r.items.map(\.end).max() ?? aw.1) + 59) / 60
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(action: onBack) {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("整周") }.font(.system(size: 15, weight: .medium))
                }
                Spacer()
                Text("\(Cal.md(date)) 周\(Cal.dayNames[Cal.weekday(date)])").font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink)
                Spacer()
                Button(showList ? "时间轴" : "列表") { showList.toggle() }
                    .frame(minHeight: V4.touchTarget)
            }
            ForEach(r.issues) { i in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(V4.warnDot).frame(width: 7, height: 7).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.title).font(.system(size: 14, weight: .medium)).foregroundStyle(V4.ink)
                        Text(i.detail).font(V4Font.meta).foregroundStyle(V4.t2)
                    }
                }
            }
            if showList {
                Group16 {
                    ForEach(r.items) { o in
                        Button { router.sheet = .occ(o) } label: {
                            ListRow(title: o.title, subtitle: "\(Cal.hm(o.start))–\(Cal.hm(o.end))")
                        }
                        .buttonStyle(.plain)
                    }
                    if r.items.isEmpty {
                        Text("这一天还没有安排").font(V4Font.meta).foregroundStyle(V4.t2)
                            .frame(minHeight: V4.touchTarget)
                    }
                }
            } else {
                timeline(r.items, startH: startH, endH: endH)
            }
        }
    }

    private func timeline(_ items: [Occ], startH: Int, endH: Int) -> some View {
        GeometryReader { geo in
            let w = geo.size.width - gutter
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: w, height: CGFloat(endH - startH) * hourH)
                    .contentShape(Rectangle())
                    .offset(x: gutter)
                    .onTapGesture(count: 1, coordinateSpace: .local) { p in
                        let m = SlotMath.minute(forY: p.y, hourHeight: hourH, firstHour: startH)
                        router.sheet = .quickAdd(QuickSlot(day: Cal.key(date), start: m))
                    }
                    .gesture(
                        LongPressGesture(minimumDuration: 0.4)
                            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                            .onChanged { v in
                                guard case .second(true, let d?) = v else { return }
                                let a = SlotMath.minute(forY: d.startLocation.y, hourHeight: hourH, firstHour: startH)
                                let b = SlotMath.minute(forY: d.location.y, hourHeight: hourH, firstHour: startH)
                                sel = (min(a, b), max(a, b) + SlotMath.snap)
                            }
                            .onEnded { v in
                                defer { sel = nil }
                                guard case .second(true, let d?) = v, let s = sel, d.location.x > gutter - 20, d.location.x < w + gutter + 20 else { return }
                                router.sheet = .quickAdd(QuickSlot(day: Cal.key(date), start: s.a, end: min(s.b, 24 * 60)))
                            }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("这一天的空白时间，点一下新增，长按拖动框选一段")
                    .accessibilityIdentifier("plan.dayBlank")
                if let s = sel {
                    RoundedRectangle(cornerRadius: 8).fill(V4.brand.opacity(0.22))
                        .overlay(alignment: .topLeading) {
                            Text("\(Cal.hm(s.a))–\(Cal.hm(s.b)) · \(Cal.dur(s.b - s.a))").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.brandInk).padding(4)
                        }
                        .frame(width: w, height: CGFloat(s.b - s.a) / 60 * hourH)
                        .offset(x: gutter, y: CGFloat(s.a - startH * 60) / 60 * hourH)
                        .allowsHitTesting(false)
                }
                ForEach(startH...endH, id: \.self) { h in
                    Text("\(h):00").font(.system(size: 11)).foregroundStyle(V4.t3).monospacedDigit()
                        .offset(y: CGFloat(h - startH) * hourH - 7)
                        .allowsHitTesting(false)
                    Rectangle().fill(V4.line).frame(width: w, height: 0.5).offset(x: gutter, y: CGFloat(h - startH) * hourH)
                        .allowsHitTesting(false)
                }
                ForEach(items) { o in
                    let p = store.palette(for: o)
                    let bw = o.half ? w / 2 - 2 : w
                    let bh = CGFloat(o.minutes) / 60 * hourH
                    let movable = o.kind == .appt || o.kind == .task
                    let live = drag?.id == o.id ? drag : nil
                    let shown: (Int, Int) = {
                        guard let l = live else { return (o.start, o.end) }
                        return l.resize
                            ? SlotMath.resized(start: o.start, end: o.end, deltaY: l.dy, hourHeight: hourH)
                            : SlotMath.moved(start: o.start, end: o.end, deltaY: l.dy, hourHeight: hourH, firstHour: startH)
                    }()
                    let sh = CGFloat(shown.1 - shown.0) / 60 * hourH
                    let label = HStack(alignment: .top, spacing: 6) {
                        if bh >= 40 { Text(o.emoji).font(.system(size: 13)) }
                        if bh >= 16 {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(o.title).font(V4Font.meta).lineLimit(1)
                                if bh >= 32 || live != nil {
                                    Text("\(Cal.hm(shown.0))–\(Cal.hm(shown.1))").font(.system(size: 11.5))
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        if bh >= 16 && (o.conflictWith != nil || o.trimmedBy != nil) { Circle().fill(V4.warnDot).frame(width: 7, height: 7) }
                    }
                    .foregroundStyle(o.kind == .life ? V4.t2 : p.inkColor())
                    .padding(.horizontal, 8).padding(.vertical, bh >= 40 ? 4 : 0)
                    .frame(width: bw, height: live != nil ? sh : bh, alignment: .topLeading)
                    .background(o.kind == .life ? V4.lifeFill : p.blockColor(), in: RoundedRectangle(cornerRadius: min(8, bh / 2), style: .continuous))
                    .clipped()
                    .opacity(store.isDone(o.key) ? 0.5 : 1)
                    .shadow(color: .black.opacity(live != nil ? 0.18 : 0), radius: 8, y: 3)
                    .scaleEffect(live != nil ? 1.02 : 1)
                    let yOff = CGFloat((live != nil ? shown.0 : o.start) - startH * 60) / 60 * hourH
                    Group {
                        if movable {
                            label
                                .contentShape(Rectangle())
                                .onTapGesture { router.sheet = .occ(o) }
                                .gesture(
                                    LongPressGesture(minimumDuration: 0.35)
                                        .sequenced(before: DragGesture(minimumDistance: 0))
                                        .onChanged { v in
                                            if case .second(true, let d) = v {
                                                drag = DragState(id: o.id, dy: d?.translation.height ?? 0, resize: false)
                                            }
                                        }
                                        .onEnded { v in
                                            if case .second(true, let d?) = v, abs(d.translation.width) < 140 {
                                                commit(o, SlotMath.moved(start: o.start, end: o.end, deltaY: d.translation.height, hourHeight: hourH, firstHour: startH), in: items)
                                            }
                                            drag = nil
                                        }
                                )
                                .overlay(alignment: .bottom) {
                                    if bh >= 24 {
                                        Capsule().fill(p.inkColor().opacity(0.35)).frame(width: 26, height: 4).padding(.bottom, 3)
                                            .frame(width: bw, height: 22)
                                            .contentShape(Rectangle())
                                            .gesture(
                                                DragGesture(minimumDistance: 4)
                                                    .onChanged { drag = DragState(id: o.id, dy: $0.translation.height, resize: true) }
                                                    .onEnded { d in
                                                        commit(o, SlotMath.resized(start: o.start, end: o.end, deltaY: d.translation.height, hourHeight: hourH), in: items)
                                                        drag = nil
                                                    }
                                            )
                                    }
                                }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("plan.block." + o.title)
                        } else {
                            Button { router.sheet = .occ(o) } label: { label }.buttonStyle(.plain)
                        }
                    }
                    .accessibilityLabel("\(o.title)，\(Cal.hm(o.start))至\(Cal.hm(o.end))")
                    .offset(x: gutter + (o.half ? w / 2 + 2 : 0), y: yOff)
                    .zIndex(live != nil ? 2 : 0)
                    .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: live != nil)
                }
                if Cal.key(date) == Cal.key(store.now) {
                    let m = Cal.minute(store.now)
                    if m >= startH * 60 && m <= endH * 60 {
                        Rectangle().fill(V4.brand).frame(width: w, height: 1.5)
                            .offset(x: gutter, y: CGFloat(m - startH * 60) / 60 * hourH)
                    }
                }
            }
        }
        .frame(height: CGFloat(endH - startH) * hourH + 8)
    }
}
