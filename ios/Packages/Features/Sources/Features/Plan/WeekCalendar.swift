import SwiftUI

/// Build 33：周日历重做，对标苹果日历。
/// - 整天 0–24 点一条线性时间轴，自己上下滑，打开时停在「现在」前一小时
/// - 双指捏合放大缩小（每小时 28–140pt，记住上次的大小）
/// - 3 天 / 7 天两种宽度；左右箭头或在日期行左右滑翻页
/// - 点空白：先出一个虚线占位块，再弹出新增；点色块看详情
/// - 长按色块拿起：跟手拖到别天别的时间，吸附 15 分钟，上面浮着新时间；拖下沿改长短
struct WeekCalendar: View {
    @Binding var firstDay: Date?
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("plan.hourHeight") private var hourH: Double = 56
    @AppStorage("plan.span") private var span: Int = 7
    /// 刚按过色块（拖动、改长短）：这一下的滑动不翻页
    @State private var blockTouchAt = Date.distantPast
    @State private var swipeDX: CGFloat = 0
    @State private var pinchBase: Double?
    @State private var drag: BlockDrag?
    @State private var ghost: Ghost?
    @State private var scrolled = false
    /// Build 34：凌晨（第一件事之前）默认收起，点顶上那一条或往下拉就展开
    @State private var nightOpen = false

    private let gutter: CGFloat = 40
    private let colGap: CGFloat = 2
    private let topInset: CGFloat = 10

    struct BlockDrag: Equatable {
        var id: String
        var dx: CGFloat
        var dy: CGFloat
        var resize: Bool
    }

    struct Ghost: Equatable {
        var col: Int
        var start: Int
    }

    // MARK: 显示哪几天

    private var start: Date {
        if let f = firstDay { return f }
        return span == 7 ? store.monday(offset: 0) : Cal.cal.startOfDay(for: store.now)
    }

    private var days: [(date: Date, items: [Occ])] {
        (0..<span).map { i in
            let d = Cal.add(start, days: i)
            return (d, store.day(d).items)
        }
    }

    private var showsToday: Bool {
        days.contains { Cal.cal.isDate($0.date, inSameDayAs: store.now) }
    }

    private func page(_ delta: Int) {
        Feel.play(.page)
        withAnimation(reduceMotion ? Anim.fade : Anim.smooth) {
            firstDay = Cal.add(start, days: delta * span)
        }
    }

    private func goToday() {
        Feel.play(.page)
        withAnimation(reduceMotion ? Anim.fade : Anim.smooth) { firstDay = nil }
    }

    private func setSpan(_ n: Int) {
        guard n != span else { return }
        Feel.haptic(.pick)
        withAnimation(Anim.smooth) {
            // 切换时尽量保持今天在画面里
            span = n
            if showsToday || firstDay == nil {
                firstDay = nil
            } else if n == 7, let f = firstDay {
                firstDay = Cal.monday(of: f)
            }
        }
    }

    // MARK: 画面

    var body: some View {
        let list = days
        VStack(spacing: 0) {
            titleRow(list)
                .padding(.horizontal, V4.pad).padding(.top, 10).padding(.bottom, 6)
            dayHeader(list)
                .padding(.horizontal, 8)
            Rectangle().fill(V4.line).frame(height: 0.5)
            grid(list)
        }
        // Build 35：整个日历左右滑就翻页（拖色块的时候不算）
        .offset(x: swipeDX)
        .gesture(HorizontalSwipe(onChanged: { dx in
            guard drag == nil, Date().timeIntervalSince(blockTouchAt) > 0.4 else { swipeDX = 0; return }
            swipeDX = dx * 0.35
        }, onEnded: { dx in
            let ok = drag == nil && Date().timeIntervalSince(blockTouchAt) > 0.4 && abs(dx) > 60
            withAnimation(reduceMotion ? Anim.fade : Anim.smooth) { swipeDX = 0 }
            if ok { page(dx < 0 ? 1 : -1) }
        }))
    }

    private func titleRow(_ list: [(date: Date, items: [Occ])]) -> some View {
        let first = list.first?.date ?? store.now
        let last = list.last?.date ?? store.now
        let month = Cal.cal.component(.month, from: first)
        let lastMonth = Cal.cal.component(.month, from: last)
        let year = Cal.cal.component(.year, from: first)
        let thisYear = Cal.cal.component(.year, from: store.now)
        let title = (year != thisYear ? "\(year)年" : "") + (month == lastMonth ? "\(month)月" : "\(month)–\(lastMonth)月")
        let nextLabel = span == 7 ? "下一周" : "往后 \(span) 天"
        let prevLabel = span == 7 ? "上一周" : "往前 \(span) 天"
        return HStack(alignment: .center, spacing: 6) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(V4.ink)
                .contentTransition(.numericText())
                .accessibilityLabel("\(title)，\(Cal.md(first))至\(Cal.md(last))")
            if !showsToday {
                Button("今天", action: goToday)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(V4.brandInk)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(V4.brandSoft, in: Capsule())
                    .frame(minHeight: V4.touchTarget)
                    .buttonStyle(PressStyle())
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .accessibilityIdentifier("plan.today")
            }
            Spacer(minLength: 4)
            spanSwitch
        }
        .accessibilityAction(named: prevLabel) { page(-1) }
        .accessibilityAction(named: nextLabel) { page(1) }
        .animation(Anim.smooth, value: showsToday)
    }

    /// Build 35：一个按钮，点一下按 1 天 → 3 天 → 7 天轮着换（像苹果日历）
    private var spanSwitch: some View {
        Button {
            setSpan(span == 1 ? 3 : span <= 3 ? 7 : 1)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: span == 1 ? "rectangle" : span <= 3 ? "rectangle.split.3x1" : "calendar")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(span)天").font(.system(size: 13.5, weight: .semibold)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(V4.ink)
            .padding(.horizontal, 12).frame(height: 32)
            .background(V4.soft, in: Capsule())
            .frame(minHeight: V4.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("显示 \(span) 天，点一下换")
        .accessibilityIdentifier("plan.span")
    }

    private func dayHeader(_ list: [(date: Date, items: [Occ])]) -> some View {
        HStack(spacing: colGap) {
            ForEach(Array(list.enumerated()), id: \.element.date) { i, item in
                dayCell(i, item.date, item.items)
            }
        }
        .padding(.leading, gutter)
        .contentShape(Rectangle())
    }

    private func dayCell(_ i: Int, _ d: Date, _ items: [Occ]) -> some View {
        let isToday = Cal.cal.isDate(d, inSameDayAs: store.now)
        let weekday = Cal.weekday(d)
        let weekend = weekday >= 5
        let warn = items.contains { $0.conflictWith != nil || $0.trimmedBy != nil }
        return Button { router.sheet = .day(Cal.key(d)) } label: {
            VStack(spacing: 4) {
                Text(span == 7 ? Cal.dayNames[weekday] : "周" + Cal.dayNames[weekday])
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isToday ? V4.brandInk : weekend ? V4.t3 : V4.t2)
                Text("\(Cal.dayNumber(d))")
                    .font(.system(size: 17, weight: isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : weekend ? V4.t2 : V4.ink)
                    .frame(width: 30, height: 30)
                    .background { if isToday { Circle().fill(V4.brand) } }
                Circle().fill(warn ? V4.warnDot : Color.clear).frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("打开周\(Cal.dayNames[weekday]) \(Cal.dayNumber(d)) 日\(isToday ? "，今天" : "")\(warn ? "，有安排要看一下" : "")")
        .accessibilityIdentifier("plan.day.\(i)")
    }

    // MARK: 时间格子

    private var hh: CGFloat { CGFloat(hourH) }

    private func y(_ minute: Int) -> CGFloat { topInset + foldBarH + CGFloat(minute - baseMinute) / 60 * hh }

    /// 收起到几点：起床时间和这几天第一件事（早课）里更早的那个整点
    private var foldHour: Int {
        let earliest = days.flatMap(\.items).filter { $0.kind != .life }.map(\.start).min() ?? 24 * 60
        let h = min(store.data.awakeStart, earliest) / 60
        return h >= 2 ? min(h, 12) : 0
    }
    private var baseMinute: Int { nightOpen ? 0 : foldHour * 60 }
    private var foldBarH: CGFloat { foldHour > 0 ? 30 : 0 }

    /// 打开时停在哪个整点：有今天就停在现在前一小时，否则停在第一件事
    private var startHour: Int {
        let first = baseMinute / 60
        if showsToday { return max(first, min(Cal.minute(store.now) / 60 - 1, 18)) }
        return max(first, foldHour)
    }

    private func grid(_ list: [(date: Date, items: [Occ])]) -> some View {
        GeometryReader { geo in
            let colW = max(10, (geo.size.width - 8 - gutter - colGap * CGFloat(span - 1)) / CGFloat(span))
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        anchors
                        lines(width: geo.size.width - 8)
                        foldBar(width: geo.size.width - 8, proxy: proxy)
                        blankLayer(list, colW: colW)
                        columns(list, colW: colW)
                        ghostBlock(colW: colW)
                        nowLine(list, colW: colW)
                    }
                    .frame(width: geo.size.width - 8, height: y(24 * 60) + topInset, alignment: .topLeading)
                    .padding(.leading, 8)
                    .padding(.bottom, V4.navigationClearance + 60)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(drag != nil)
                // 在最上面再往下拉，就把凌晨展开
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, v in
                    if v < -64 && !nightOpen && foldHour > 0 {
                        Feel.haptic(.pick)
                        withAnimation(reduceMotion ? Anim.fade : Anim.smooth) { nightOpen = true }
                    }
                }
                .onAppear {
                    guard !scrolled else { return }
                    scrolled = true
                    proxy.scrollTo(startHour, anchor: .top)
                }
                .onChange(of: firstDay) { _, _ in
                    withAnimation(Anim.smooth) { proxy.scrollTo(startHour, anchor: .top) }
                }
            }
            .simultaneousGesture(
                MagnifyGesture(minimumScaleDelta: 0.02)
                    .onChanged { v in
                        if pinchBase == nil { pinchBase = hourH }
                        let next = min(140, max(28, (pinchBase ?? hourH) * Double(v.magnification)))
                        if abs(next - hourH) > 0.5 { hourH = next }
                    }
                    .onEnded { _ in
                        pinchBase = nil
                        Feel.haptic(.drop)
                    }
            )
        }
        .onChange(of: router.sheet == nil) { _, closed in
            if closed { withAnimation(Anim.fade) { ghost = nil } }
        }
    }

    /// Build 34：最上面一条：凌晨收起了就写「0:00–6:00 已收起」，点开；展开了就能收回去
    @ViewBuilder private func foldBar(width: CGFloat, proxy: ScrollViewProxy) -> some View {
        if foldHour > 0 {
            Button {
                Feel.haptic(.select)
                withAnimation(reduceMotion ? Anim.fade : Anim.smooth) { nightOpen.toggle() }
                if !nightOpen { proxy.scrollTo(foldHour, anchor: .top) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: nightOpen ? "chevron.up" : "moon.zzz").font(.system(size: 11, weight: .semibold))
                    Text(nightOpen ? "收起凌晨" : "0:00–\(foldHour):00 已收起，点开或往下拉")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    if !nightOpen { Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)) }
                }
                .foregroundStyle(V4.t2)
                .padding(.horizontal, 12)
                .frame(width: width - gutter, height: foldBarH - 6)
                .background(V4.soft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .offset(x: gutter, y: topInset - 4)
            .accessibilityIdentifier("plan.nightFold")
        }
    }

    /// 每个整点放一个看不见的锚点，用来滚到某个时间
    private var anchors: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: topInset + foldBarH)
            ForEach(baseMinute / 60..<24, id: \.self) { h in
                Color.clear.frame(height: hh).id(h)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func lines(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(baseMinute / 60...24, id: \.self) { h in
                Text(h == 24 ? "" : String(format: "%d:00", h))
                    .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                    .foregroundStyle(V4.t3)
                    .frame(width: gutter - 6, alignment: .trailing)
                    .offset(y: y(h * 60) - 6.5)
                    .opacity(nowLabelHides(h) ? 0 : 1)
                Rectangle().fill(V4.line).frame(width: width - gutter, height: 0.5)
                    .offset(x: gutter, y: y(h * 60))
                if hh >= 80, h < 24 {
                    // 放大以后每半小时一条虚线
                    Rectangle().fill(V4.line.opacity(0.55)).frame(width: width - gutter, height: 0.5)
                        .offset(x: gutter, y: y(h * 60 + 30))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 「现在」的时间标签离整点太近时，把那个整点的字藏起来，不叠在一起
    private func nowLabelHides(_ h: Int) -> Bool {
        guard showsToday else { return false }
        return abs(y(Cal.minute(store.now)) - y(h * 60)) < 12
    }

    private func columnX(_ i: Int, colW: CGFloat) -> CGFloat { gutter + CGFloat(i) * (colW + colGap) }

    private func blankLayer(_ list: [(date: Date, items: [Occ])], colW: CGFloat) -> some View {
        let width = CGFloat(span) * colW + CGFloat(span - 1) * colGap
        return Color.clear
            .frame(width: width, height: y(24 * 60) - topInset - foldBarH)
            .contentShape(Rectangle())
            .offset(x: gutter, y: topInset + foldBarH)
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                let m = SlotMath.minute(forY: p.y, hourHeight: hh, firstHour: baseMinute / 60)
                guard let i = SlotMath.column(forX: p.x, columnWidth: colW, spacing: colGap), i < list.count else {
                    recordProbe(x: p.x, y: p.y, column: nil, minute: m, called: false)
                    return
                }
                recordProbe(x: p.x, y: p.y, column: i, minute: m, called: true)
                Feel.haptic(.pick)
                withAnimation(reduceMotion ? Anim.fade : Anim.soft) { ghost = Ghost(col: i, start: m) }
                router.sheet = .quickAdd(QuickSlot(day: Cal.key(list[i].date), start: m))
            }
            .accessibilityElement()
            .accessibilityLabel("空白时间，点一下新增")
            .accessibilityIdentifier("plan.weekBlank")
            .accessibilityAction {
                let preferred = list.firstIndex { Cal.cal.isDate($0.date, inSameDayAs: store.now) } ?? 0
                let s = max(store.data.awakeStart, min(20 * 60, 19 * 60))
                router.sheet = .quickAdd(QuickSlot(day: Cal.key(list[preferred].date), start: s))
            }
    }

    @ViewBuilder private func ghostBlock(colW: CGFloat) -> some View {
        if let g = ghost {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(V4.brand, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .background(V4.brandSoft.opacity(0.7), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Text(Cal.hm(g.start)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(V4.brandInk).padding(.horizontal, 4).padding(.top, 3)
                }
                .frame(width: colW, height: max(22, hh - 2))
                .offset(x: columnX(g.col, colW: colW), y: y(g.start) + 1)
                .transition(.scale(scale: 0.92, anchor: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    private func columns(_ list: [(date: Date, items: [Occ])], colW: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(list.enumerated()), id: \.element.date) { i, day in
                if Cal.cal.isDate(day.date, inSameDayAs: store.now) {
                    V4.todayCol.frame(width: colW, height: y(24 * 60)).offset(x: columnX(i, colW: colW))
                        .allowsHitTesting(false)
                }
                // Build 35：其他日历的安排，灰色只读，垫在底下
                ForEach(CalendarSync.shared.outside(on: day.date).filter { !$0.allDay && $0.end > baseMinute }) { e in
                    let top = max(e.start, baseMinute)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(e.title).font(.system(size: span >= 7 ? 9 : 11, weight: .medium)).foregroundStyle(V4.t3)
                            .lineLimit(2).padding(.horizontal, 3).padding(.top, 2)
                        Spacer(minLength: 0)
                    }
                    .frame(width: colW - 2, height: max(12, y(e.end) - y(top) - 2), alignment: .topLeading)
                    .background(V4.soft.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(V4.t3.opacity(0.25), style: StrokeStyle(lineWidth: 0.5, dash: [3, 2])))
                    .offset(x: columnX(i, colW: colW) + 1, y: y(top) + 1)
                    .allowsHitTesting(false)
                    .accessibilityLabel("其他日历：\(e.title)")
                }
                let lane = lanes(day.items)
                ForEach(day.items.filter { $0.end > baseMinute }) { o in
                    placed(o, col: i, list: list, colW: colW, lane: lane[o.id] ?? (0, 1))
                }
            }
        }
    }

    /// 一块放到哪：拖动中按吸附后的位置画，其余按并排的道
    private func placed(_ o: Occ, col: Int, list: [(date: Date, items: [Occ])], colW: CGFloat, lane: (Int, Int)) -> some View {
        let live = drag?.id == o.id ? drag : nil
        let target = live.map { targetColumn(col: col, dx: $0.resize ? 0 : $0.dx, colW: colW) } ?? col
        let shown = live.map { shownTime(o, $0) } ?? (max(o.start, baseMinute), o.end)
        let laneW = (colW - 1) / CGFloat(lane.1)
        let w = live == nil ? laneW - (lane.1 > 1 ? 1 : 0) : colW
        let x = columnX(target, colW: colW) + (live == nil ? CGFloat(lane.0) * laneW : 0)
        return block(o, col: col, list: list, colW: colW, w: w, shown: shown, targetCol: target)
            .offset(x: x, y: y(shown.0) + 1)
            .zIndex(live == nil ? 0 : 5)
    }

    private func targetColumn(col: Int, dx: CGFloat, colW: CGFloat) -> Int {
        min(span - 1, max(0, col + Int((dx / (colW + colGap)).rounded())))
    }

    private func shownTime(_ o: Occ, _ d: BlockDrag) -> (Int, Int) {
        d.resize ? SlotMath.resized(start: o.start, end: o.end, deltaY: d.dy, hourHeight: hh)
                 : SlotMath.moved(start: o.start, end: o.end, deltaY: d.dy, hourHeight: hh, firstHour: baseMinute / 60)
    }

    private func minBlockH(_ o: Occ) -> CGFloat { o.kind == .life ? 12 : 20 }

    /// 一天里重叠的块并排放（最多 3 道）：id → (第几道, 一共几道)
    private func lanes(_ items: [Occ]) -> [String: (Int, Int)] {
        struct R { let id: String; let top: CGFloat; let bottom: CGFloat }
        let rs: [R] = items.map { o in
            let t = y(o.start)
            return R(id: o.id, top: t, bottom: max(y(o.end) - 1, t + minBlockH(o)))
        }.sorted { $0.top == $1.top ? $0.bottom > $1.bottom : $0.top < $1.top }
        var out: [String: (Int, Int)] = [:]
        var cluster: [(String, Int)] = []
        var laneEnds: [CGFloat] = []
        var clusterEnd: CGFloat = -1
        func flush() {
            let n = max(1, min(3, laneEnds.count))
            for (id, l) in cluster { out[id] = (min(l, n - 1), n) }
            cluster = []; laneEnds = []
        }
        for r in rs {
            if !cluster.isEmpty && r.top >= clusterEnd - 0.5 { flush() }
            if let l = laneEnds.firstIndex(where: { $0 <= r.top + 0.5 }) {
                laneEnds[l] = r.bottom
                cluster.append((r.id, l))
            } else {
                laneEnds.append(r.bottom)
                cluster.append((r.id, laneEnds.count - 1))
            }
            clusterEnd = cluster.count == 1 ? r.bottom : max(clusterEnd, r.bottom)
        }
        flush()
        return out
    }

    // MARK: 色块

    private func blockFace(_ o: Occ, w: CGFloat, h: CGFloat, shown: (Int, Int), lifted: Bool) -> some View {
        let p = store.palette(for: o)
        let life = o.kind == .life
        // Build 34：跳过、取消的这次：划掉、变淡
        let done = store.isDone(o.key) || store.disposition(o.key, day: o.day, start: o.start) != nil
        let fontSize: CGFloat = span <= 3 ? 13 : (w >= 40 ? 11.5 : 10.5)
        let showTime = h >= (span <= 3 ? 36 : 40) && w >= 36
        let showIcon = !life && w >= 24 && (span <= 3 ? h >= 20 : h >= 46)
        let lineH = fontSize * 1.22
        let usable = h - 6 - (showTime ? 13 : 0) - (showIcon && span == 7 ? 16 : 0)
        let lines = max(1, min(6, Int(usable / lineH)))
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(life ? V4.soft : p.tintColor())
            if !life {
                // 左边一条实色竖线（苹果日历的样子）
                UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6, style: .continuous)
                    .fill(p.dotColor())
                    .frame(width: 3, height: h)
            }
            if w >= 14 && h >= 10 {
                VStack(alignment: .leading, spacing: 1) {
                    if showIcon && span == 7 {
                        WeekEmoji(emoji: o.emoji, size: 14)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        if showIcon && span <= 3 {
                            WeekEmoji(emoji: o.emoji, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                        }
                        Text(o.title)
                            .font(.system(size: fontSize, weight: life ? .regular : .semibold))
                            .strikethrough(done, color: p.inkColor().opacity(0.6))
                            .lineLimit(lines)
                            .minimumScaleFactor(0.9)
                    }
                    if showTime {
                        Text(Cal.hm(shown.0) + (span <= 3 || w >= 52 ? "–" + Cal.hm(shown.1) : ""))
                            .font(.system(size: 10.5)).monospacedDigit()
                            .opacity(0.75)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(life ? V4.t2 : p.inkColor())
                .padding(.leading, life ? 3 : 5).padding(.trailing, 2).padding(.top, h >= 22 ? 3 : 0)
                .frame(width: w, height: h, alignment: h >= 22 ? .topLeading : .leading)
            }
            if o.conflictWith != nil || o.trimmedBy != nil {
                Circle().fill(V4.warnDot).frame(width: 5, height: 5).offset(x: w - 7, y: 3)
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            if lifted {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(p.dotColor(), lineWidth: 1.5)
            }
        }
        .opacity(done ? 0.55 : 1)
        .shadow(color: .black.opacity(lifted ? 0.18 : 0), radius: 10, y: 5)
        .scaleEffect(lifted ? 1.03 : 1)
    }

    @ViewBuilder private func block(_ o: Occ, col: Int, list: [(date: Date, items: [Occ])], colW: CGFloat, w: CGFloat, shown: (Int, Int), targetCol: Int) -> some View {
        let h = max(minBlockH(o), y(shown.1) - y(shown.0) - 2)
        let lifted = drag?.id == o.id
        // Build 34：固定行程、吃饭也能拖（只改这一天）
        let movable = store.disposition(o.key, day: o.day, start: o.start) == nil
        let face = blockFace(o, w: w, h: h, shown: shown, lifted: lifted)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if lifted { dragBadge(list[targetCol].date, shown).offset(y: -26) }
            }
        Group {
            if movable {
                face
                    .onTapGesture { router.sheet = .occ(o) }
                    .gesture(moveGesture(o, col: col, list: list, colW: colW))
                    .overlay(alignment: .bottom) {
                        if h >= 26 && w >= 20 { resizeHandle(o, col: col, list: list, w: w) }
                    }
                    .accessibilityHint("长按拖动改日期或时间，拖下沿调整时长")
            } else {
                Button { router.sheet = .occ(o) } label: { face }
                    .buttonStyle(.plain)
                    .accessibilityHint("固定安排，点按查看详情")
            }
        }
        .animation(reduceMotion ? nil : Anim.follow, value: drag)
        .animation(reduceMotion ? Anim.fade : Anim.soft, value: store.motionTick)
        .onChange(of: lifted) { _, now in if now { Feel.haptic(.pick) } }
        .onChange(of: lifted ? shown.0 * 10_000 + shown.1 + targetCol * 100_000_000 : -1) { _, _ in
            if lifted { Feel.haptic(.step) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(o.title) \(Cal.hm(shown.0)) 到 \(Cal.hm(shown.1))")
    }

    private func dragBadge(_ day: Date, _ t: (Int, Int)) -> some View {
        Text("周\(Cal.dayNames[Cal.weekday(day)]) \(Cal.hm(t.0))–\(Cal.hm(t.1))")
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Color.white)
            .padding(.horizontal, 8).frame(height: 22)
            .background(V4.ink.opacity(0.88), in: Capsule())
            .fixedSize()
            .allowsHitTesting(false)
            .transition(.opacity)
    }

    private func moveGesture(_ o: Occ, col: Int, list: [(date: Date, items: [Occ])], colW: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let movement) = value else { return }
                blockTouchAt = Date()
                drag = BlockDrag(id: o.id, dx: movement?.translation.width ?? 0, dy: movement?.translation.height ?? 0, resize: false)
            }
            .onEnded { value in
                defer { drag = nil; blockTouchAt = Date() }
                guard case .second(true, let movement?) = value else { return }
                let target = targetColumn(col: col, dx: movement.translation.width, colW: colW)
                let t = SlotMath.moved(start: o.start, end: o.end, deltaY: movement.translation.height, hourHeight: hh, firstHour: baseMinute / 60)
                guard target != col || t.0 != o.start else { return }
                commitMove(o, day: list[target].date, t)
            }
    }

    private func resizeHandle(_ o: Occ, col: Int, list: [(date: Date, items: [Occ])], w: CGFloat) -> some View {
        // Build 35：不画小色条了，下沿那一截照样能按住拖长短
        Color.clear.frame(width: min(20, w - 8), height: 3.5)
            .padding(.bottom, 3)
            .frame(width: w, height: 16, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.15)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        guard case .second(true, let movement) = value else { return }
                        blockTouchAt = Date()
                        drag = BlockDrag(id: o.id, dx: 0, dy: movement?.translation.height ?? 0, resize: true)
                    }
                    .onEnded { value in
                        defer { drag = nil; blockTouchAt = Date() }
                        guard case .second(true, let movement?) = value else { return }
                        let t = SlotMath.resized(start: o.start, end: o.end, deltaY: movement.translation.height, hourHeight: hh)
                        guard t.1 != o.end else { return }
                        commitMove(o, day: list[col].date, t)
                    }
            )
            .accessibilityHidden(true)
    }

    private func commitMove(_ o: Occ, day: Date, _ t: (Int, Int)) {
        guard let conflicts = store.reschedule(o, day: Cal.key(day), start: t.0, end: t.1) else {
            router.say(o.key.hasPrefix("b:") ? "每周固定的只能在当天改时间，换到别的天请改每周模板" : "这个时间放不下", store: store, undoable: false)
            return
        }
        Feel.haptic(.drop)
        if let conflict = conflicts.first {
            router.say("已改到 \(Cal.md(day)) \(Cal.hm(t.0))–\(Cal.hm(t.1))，和「\(conflict.title)」重叠", store: store)
        } else {
            router.say("已改到 \(Cal.md(day)) \(Cal.hm(t.0))–\(Cal.hm(t.1))" + (o.key.hasPrefix("b:") ? "，只改这一天" : ""), store: store)
        }
    }

    // MARK: 现在

    @ViewBuilder private func nowLine(_ list: [(date: Date, items: [Occ])], colW: CGFloat) -> some View {
        if let i = list.firstIndex(where: { Cal.cal.isDate($0.date, inSameDayAs: store.now) }), Cal.minute(store.now) >= baseMinute {
            let m = Cal.minute(store.now)
            let yy = y(m)
            ZStack(alignment: .topLeading) {
                Text(Cal.hm(m)).font(.system(size: 10.5, weight: .bold)).monospacedDigit()
                    .foregroundStyle(V4.brand)
                    .frame(width: gutter - 6, alignment: .trailing)
                    .offset(y: yy - 6.5)
                // 整排一条淡线，今天那一列是实线加圆点
                Rectangle().fill(V4.brand.opacity(0.35)).frame(width: CGFloat(span) * (colW + colGap), height: 1)
                    .offset(x: gutter, y: yy - 0.5)
                Capsule().fill(V4.brand).frame(width: colW, height: 2)
                    .offset(x: columnX(i, colW: colW), y: yy - 1)
                Circle().fill(V4.brand).frame(width: 8, height: 8)
                    .offset(x: columnX(i, colW: colW) - 4, y: yy - 4)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: 测试用的点按记录（页面根上的 plan.weekTapProbe 读这里）

    private func recordProbe(x: CGFloat, y: CGFloat, column: Int?, minute: Int, called: Bool) {
        router.weekTapProbeSequence += 1
        let status = called ? "已调用" : "被拒(未命中列)"
        router.weekTapProbe = "tap#\(router.weekTapProbeSequence) x=\(String(format: "%.1f", Double(x))) y=\(String(format: "%.1f", Double(y))) col=\(column.map(String.init) ?? "none") min=\(minute) slot=\(status)"
    }
}
