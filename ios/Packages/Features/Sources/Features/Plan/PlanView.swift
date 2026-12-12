import SwiftUI

struct PlanView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var weekOffset = 0
    @State private var viewHeight: CGFloat = 0

    var body: some View {
        @Bindable var router = router
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ModeSwitch(goals: $router.planGoals)
                    Spacer()
                    if !router.planGoals {
                        RoundButton(symbol: "plus", label: "加约定") {
                            let d = weekOffset == 0 ? Cal.cal.startOfDay(for: store.now) : store.monday(offset: weekOffset)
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
                } else {
                    weekBoard
                }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { viewHeight = $0 }
    }

    private func openDay(_ d: Date) { router.sheet = .day(Cal.key(d)) }

    private var weekBoard: some View {
        let week = store.week(offset: weekOffset)
        let mon = store.monday(offset: weekOffset)
        let sign = weekOffset > 0 ? "+" : ""
        let weekTitle: String = weekOffset == 0 ? "本周" : weekOffset == 1 ? "下周" : weekOffset == -1 ? "上周" : "第 \(sign)\(weekOffset) 周"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                Text("\(Cal.md(mon)) – \(Cal.md(Cal.add(mon, days: 6)))")
                    .font(V4Font.cardTitle).foregroundStyle(V4.ink)
                    .accessibilityLabel("\(weekTitle)，\(Cal.md(mon))至\(Cal.md(Cal.add(mon, days: 6)))")
                Spacer()
                RoundButton(symbol: "chevron.left", label: "上一周") { Feel.play(.page); withAnimation(Anim.smooth) { weekOffset -= 1 } }
                RoundButton(symbol: "chevron.right", label: "下一周") { Feel.play(.page); withAnimation(Anim.smooth) { weekOffset += 1 } }
            }

            // 时间格子按屏幕撑开：上面的标题和日期行约 188pt，下面的提示和留白约 66pt，其余都给格子
            WeekBoard(week: week.map { ($0.date, $0.items) }, gridHeight: max(0, viewHeight - 254), onDay: openDay,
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
            Text("点空白加事 · 长按拖动 · 点一下看详情").font(.system(size: 11)).foregroundStyle(V4.t3)
                .frame(maxWidth: .infinity)
        }
    }
}

struct ModeSwitch: View {
    @Binding var goals: Bool
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { g in
                Button { withAnimation(Anim.quick) { goals = g } } label: {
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

/// 周视图的竖向时间轴：普通时间每小时一样高；大家都在上班的那段（比如 9:00–18:00）压成一格，
/// 这样整周一屏放得下，早晚真正能安排的时间又够大、好点好拖。
struct WeekAxis {
    struct Seg { let from: Int; let to: Int; let perMin: CGFloat; let y0: CGFloat }
    let segs: [Seg]
    let first: Int
    let last: Int
    let band: (Int, Int)?

    init(first: Int, last: Int, band: (Int, Int)?, hourH: CGFloat, bandH: CGFloat) {
        self.first = first
        self.last = max(first + 60, last)
        var ranges: [(Int, Int, CGFloat)] = []
        if let b = band, b.0 > first, b.1 < self.last, b.1 - b.0 >= 240 {
            ranges = [(first, b.0, hourH / 60), (b.0, b.1, bandH / CGFloat(b.1 - b.0)), (b.1, self.last, hourH / 60)]
            self.band = b
        } else {
            ranges = [(first, self.last, hourH / 60)]
            self.band = nil
        }
        var y: CGFloat = 0
        var out: [Seg] = []
        for r in ranges where r.1 > r.0 {
            out.append(Seg(from: r.0, to: r.1, perMin: r.2, y0: y))
            y += CGFloat(r.1 - r.0) * r.2
        }
        segs = out
    }

    var height: CGFloat { segs.last.map { $0.y0 + CGFloat($0.to - $0.from) * $0.perMin } ?? 0 }

    func y(_ m: Int) -> CGFloat {
        let c = min(max(m, first), last)
        guard let s = segs.first(where: { c <= $0.to }) ?? segs.last else { return 0 }
        return s.y0 + CGFloat(c - s.from) * s.perMin
    }

    /// y → 第几分钟（未取整）
    func rawMinute(_ y: CGFloat) -> Double {
        guard let s = segs.last(where: { y >= $0.y0 }) ?? segs.first else { return Double(first) }
        return Double(s.from) + Double((y - s.y0) / s.perMin)
    }

    /// 点击位置 → 吸附 15 分钟的开始时间
    func minute(forY y: CGFloat) -> Int {
        let snapped = Int((rawMinute(y) / Double(SlotMath.snap)).rounded(.down)) * SlotMath.snap
        return max(first, min(last - SlotMath.snap, snapped))
    }

    /// 长按拖动整块：按开始点的新位置换算，长度不变
    func moved(start: Int, end: Int, deltaY: CGFloat) -> (Int, Int) {
        let len = end - start
        let raw = rawMinute(y(start) + deltaY)
        let snapped = Int((raw / Double(SlotMath.snap)).rounded()) * SlotMath.snap
        let s = min(max(snapped, first), min(24 * 60, last) - len)
        return (s, s + len)
    }

    /// 拖下沿改时长
    func resized(start: Int, end: Int, deltaY: CGFloat) -> (Int, Int) {
        let raw = rawMinute(y(end) + deltaY)
        let snapped = Int((raw / Double(SlotMath.snap)).rounded()) * SlotMath.snap
        return (start, min(max(snapped, start + SlotMath.snap), 24 * 60))
    }

    /// 找出一周里最常见的长固定段（≥4 小时、至少 2 天一样），当作压缩段
    static func commonBand(_ week: [[Occ]]) -> (Int, Int)? {
        var count: [String: Int] = [:]
        for day in week {
            for o in day where o.kind == .fixed && o.end - o.start >= 240 {
                count["\(o.start)-\(o.end)", default: 0] += 1
            }
        }
        guard let best = count.max(by: { $0.value < $1.value }), best.value >= 2 else { return nil }
        let p = best.key.split(separator: "-").compactMap { Int($0) }
        return p.count == 2 ? (p[0], p[1]) : nil
    }
}

/// 周视图（方案 A）：竖着 7 列，像日历一样一屏看完整周；上班时间压成一格。
/// 点空白新增，长按空白框选一段，长按色块拖到别天别的时间，拖下沿改长短；点日期打开那一天。
struct WeekBoard: View {
    var week: [(Date, [Occ])]
    /// 想让时间格子多高（0 = 用默认）；会按这个算每小时多高
    var gridHeight: CGFloat = 0
    var onDay: (Date) -> Void
    var onOcc: (Occ) -> Void
    var onSlot: (QuickSlot) -> Void
    var onMove: (Occ, Date, Int, Int) -> Void
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var drag: BlockDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let gutter: CGFloat = 30
    private let baseHourH: CGFloat = 44
    private let baseBandH: CGFloat = 96

    private struct BlockDrag: Equatable {
        var id: String
        var dx: CGFloat
        var dy: CGFloat
        var resize: Bool
    }

    private var axis: WeekAxis {
        let aw = store.awake
        let items = week.flatMap { $0.1 }
        let first = (min(aw.0, items.map(\.start).min() ?? aw.0) / 60) * 60
        let last = min(24 * 60, ((max(aw.1, items.map(\.end).max() ?? aw.1) + 59) / 60) * 60)
        let band = WeekAxis.commonBand(week.map { $0.1 })
        let base = WeekAxis(first: first, last: last, band: band, hourH: baseHourH, bandH: baseBandH)
        // Build 26：按屏幕高度缩放，一屏放下整周（最小 0.6 倍，再小就看不清；放不下时整页可以上下滑）
        let scale = gridHeight > 0 ? min(2.5, max(0.6, gridHeight / max(1, base.height))) : 1
        return WeekAxis(first: first, last: last, band: band, hourH: baseHourH * scale, bandH: baseBandH * scale)
    }

    var body: some View {
        let ax = axis
        let height = ax.height
        let today = Cal.key(store.now)
        VStack(spacing: 6) {
            HStack(spacing: V4.weekColumnSpacing) {
                ForEach(Array(week.enumerated()), id: \.element.0) { i, item in
                    let d = item.0
                    let isT = Cal.key(d) == today
                    let warn = item.1.contains { $0.conflictWith != nil || $0.trimmedBy != nil }
                    Button { onDay(d) } label: {
                        VStack(spacing: 3) {
                            Text(Cal.dayNames[Cal.weekday(d)]).font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isT ? V4.brandInk : V4.t3)
                            Text("\(Cal.dayNumber(d))").font(.system(size: 16, weight: isT ? .semibold : .regular, design: .serif))
                                .foregroundStyle(V4.ink)
                            Circle().fill(warn ? V4.warnDot : Color.clear).frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(isT ? V4.brandSoft : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开周\(Cal.dayNames[Cal.weekday(d)]) \(Cal.dayNumber(d)) 日\(warn ? "，有安排要看一下" : "")")
                    .accessibilityIdentifier("plan.day.\(i)")
                }
            }
            .padding(.leading, gutter)
            GeometryReader { geo in
                let spacing = V4.weekColumnSpacing
                let colW = (geo.size.width - gutter - spacing * 6) / 7
                let columnStride = colW + spacing
                ZStack(alignment: .topLeading) {
                    // 时间刻度：压缩段画一块浅底，写「9–18」
                    if let b = ax.band {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(V4.soft.opacity(0.7))
                            .frame(width: geo.size.width - gutter + 4, height: ax.y(b.1) - ax.y(b.0))
                            .offset(x: gutter - 2, y: ax.y(b.0))
                            .allowsHitTesting(false)
                        Text("\(b.0 / 60)–\(b.1 / 60)").font(.system(size: 9.5)).foregroundStyle(V4.t3).monospacedDigit()
                            .frame(width: gutter - 4, alignment: .trailing)
                            .offset(y: (ax.y(b.0) + ax.y(b.1)) / 2 - 6)
                            .allowsHitTesting(false)
                    }
                    ForEach(hours(ax), id: \.self) { h in
                        Text("\(h)").font(.system(size: 10)).foregroundStyle(V4.t3).monospacedDigit()
                            .frame(width: gutter - 4, alignment: .trailing)
                            .offset(y: ax.y(h * 60) - 6)
                            .allowsHitTesting(false)
                        Rectangle().fill(V4.line).frame(width: geo.size.width - gutter, height: 0.5)
                            .offset(x: gutter, y: ax.y(h * 60))
                            .allowsHitTesting(false)
                    }
                    // 空白点击层：点哪天哪个时间，就在那里新增（块是按钮，盖在上面，点块仍是看详情）
                    Color.clear
                        .frame(width: geo.size.width - gutter, height: height)
                        .contentShape(Rectangle())
                        .offset(x: gutter)
                        .onTapGesture(count: 1, coordinateSpace: .local) { p in
                            let m = ax.minute(forY: p.y)
                            guard let i = SlotMath.column(forX: p.x - gutter, columnWidth: colW, spacing: spacing), i < week.count else {
                                recordProbe(kind: "tap", x: p.x, y: p.y, column: nil, minute: m, called: false, reason: "未命中列")
                                return
                            }
                            recordProbe(kind: "tap", x: p.x, y: p.y, column: i, minute: m, called: true)
                            onSlot(QuickSlot(day: Cal.key(week[i].0), start: m))
                        }
                        .accessibilityElement()
                        .accessibilityLabel("本周空白时间，点一下新增")
                        .accessibilityIdentifier("plan.weekBlank")
                        .accessibilityAction {
                            let preferred = week.firstIndex { Cal.key($0.0) == today } ?? 0
                            let start = max(store.data.awakeStart, min(20 * 60, 19 * 60))
                            onSlot(QuickSlot(day: Cal.key(week[preferred].0), start: start))
                        }
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel(router.weekTapProbe)
                        .accessibilityIdentifier("plan.weekTapProbe")
                    ForEach(Array(week.enumerated()), id: \.element.0) { i, day in
                        let x = gutter + CGFloat(i) * columnStride
                        let lane = lanes(day.1, axis: ax)
                        if Cal.key(day.0) == today {
                            V4.todayCol.frame(width: colW, height: height).offset(x: x).allowsHitTesting(false)
                        }
                        ForEach(day.1) { o in
                            let live = drag?.id == o.id ? drag : nil
                            let shown = live.map {
                                $0.resize ? ax.resized(start: o.start, end: o.end, deltaY: $0.dy)
                                          : ax.moved(start: o.start, end: o.end, deltaY: $0.dy)
                            } ?? (o.start, o.end)
                            let ln = lane[o.id] ?? (0, 1)
                            let laneW = colW / CGFloat(ln.1)
                            block(o, col: i, colW: colW, w: live == nil ? laneW : colW, stride: columnStride, axis: ax, shown: shown)
                                .offset(
                                    x: x + (live == nil ? CGFloat(ln.0) * laneW : 0) + (live?.resize == false ? live?.dx ?? 0 : 0),
                                    y: ax.y(shown.0) + 1
                                )
                                .zIndex(live == nil ? 0 : 4)
                        }
                    }
                    if let i = week.firstIndex(where: { Cal.key($0.0) == today }) {
                        let m = Cal.minute(store.now)
                        if m >= ax.first && m <= ax.last {
                            Capsule().fill(V4.brand).frame(width: colW + 4, height: 2)
                                .offset(x: gutter + CGFloat(i) * columnStride - 2, y: ax.y(m) - 1)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(height: height + 4)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .v4Card(18)
    }

    /// 压缩段以外，每小时一条刻度线
    private func hours(_ ax: WeekAxis) -> [Int] {
        Array(stride(from: (ax.first + 59) / 60, through: ax.last / 60, by: 1)).filter { h in
            guard let b = ax.band else { return true }
            return h * 60 <= b.0 || h * 60 >= b.1
        }
    }

    /// Build 31：块最矮多高（短的约定也放得下一个图标）
    private func minBlockH(_ o: Occ) -> CGFloat { o.kind == .life ? 10 : 18 }

    /// Build 31：一天里重叠的块并排放。按画出来的高度算（短块被撑高后也不会和下一个叠在一起）。
    /// 返回 id → (第几道, 这一堆一共几道)
    private func lanes(_ items: [Occ], axis ax: WeekAxis) -> [String: (Int, Int)] {
        struct R { let id: String; let top: CGFloat; let bottom: CGFloat }
        let rs: [R] = items.map { o in
            let t = ax.y(o.start)
            return R(id: o.id, top: t, bottom: max(ax.y(o.end) - 1, t + minBlockH(o)))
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

    @ViewBuilder private func block(_ o: Occ, col: Int, colW: CGFloat, w: CGFloat, stride: CGFloat, axis ax: WeekAxis, shown: (Int, Int)) -> some View {
        let p = store.palette(for: o)
        let life = o.kind == .life
        // Build 31：块至少 18pt 高，放得下一个图标；重叠的并排放，不再叠在一起
        let h = max(minBlockH(o), ax.y(shown.1) - ax.y(shown.0) - 2)
        let soft = life || o.kind == .fixed
        let movable = o.kind == .appt || o.kind == .task
        // 生活块的名字只在第一天写一次，后面几天同样的就不写，画面干净
        let sameAsYesterday = life && col > 0 && week[col - 1].1.contains { $0.kind == .life && $0.title == o.title && $0.start == o.start }
        let fontSize: CGFloat = h >= 30 ? 12 : h >= 16 ? 11 : 9.5
        let lineH = fontSize * 1.25
        let iconH: CGFloat = !life && h >= 34 ? 14 : 0
        let lines = max(1, min(3, Int((h - 4 - iconH) / lineH)))
        let perLine = max(1, Int((w - 5) / fontSize))
        let label = ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: min(8, h / 2), style: .continuous)
                .fill(life ? p.blockColor().opacity(0.85) : p.blockColor())
            if !life && (w < 26 || h < 16) && w >= 12 && h >= 12 {
                // 窄或矮的块只放图标，点开看详情
                WeekEmoji(emoji: o.emoji, size: min(14, w - 4, h - 3))
                    .frame(width: w, height: h)
            } else if w >= 16 && h >= 9 && !sameAsYesterday {
                VStack(alignment: .leading, spacing: 1) {
                    if !life && h >= 34 {
                        WeekEmoji(emoji: o.emoji, size: 13)
                    }
                    // 放不下就换行，最多三行；按格子宽度截字，不出现省略号
                    Text(fullName(o.title, max: perLine * lines))
                        .font(.system(size: fontSize, weight: soft ? .regular : .medium))
                        .lineLimit(lines)
                        .lineSpacing(0)
                        .fixedSize(horizontal: false, vertical: true)
                    if drag?.id == o.id && h >= 40 {
                        Text("\(Cal.hm(shown.0))–\(Cal.hm(shown.1))").font(.system(size: 10.5))
                    }
                }
                .foregroundStyle(p.inkColor())
                .padding(.horizontal, 2.5).padding(.top, h >= 24 ? 3 : 0)
                .frame(maxWidth: .infinity, maxHeight: o.kind == .fixed || h < 24 ? .infinity : nil,
                       alignment: o.kind == .fixed ? .center : h < 24 ? .leading : .topLeading)
            }
            if o.conflictWith != nil || o.trimmedBy != nil {
                Circle().fill(V4.warnDot).frame(width: 5, height: 5).offset(x: w - 7, y: 2)
            }
        }
        .frame(width: w, height: h)
        .clipped()
        // Build 31：做完的稍淡一点，但字还看得清
        .opacity(store.isDone(o.key) ? 0.7 : 1)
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
                                let time = ax.moved(start: o.start, end: o.end, deltaY: movement.translation.height)
                                onMove(o, week[target].0, time.0, time.1)
                            }
                    )
                    .overlay(alignment: .bottom) {
                        if h >= 20 {
                            Capsule().fill(p.inkColor().opacity(0.42)).frame(width: min(22, w - 4), height: 4).padding(.bottom, 2)
                                .frame(width: w, height: 18)
                                .contentShape(Rectangle())
                                // Build 26：拖下沿也要先按住一下，不然手指从块上往上滑会被当成改时长，整页滑不动
                                .gesture(
                                    LongPressGesture(minimumDuration: 0.2)
                                        .sequenced(before: DragGesture(minimumDistance: 0))
                                        .onChanged { value in
                                            guard case .second(true, let movement) = value else { return }
                                            drag = BlockDrag(id: o.id, dx: 0, dy: movement?.translation.height ?? 0, resize: true)
                                        }
                                        .onEnded { value in
                                            defer { drag = nil }
                                            guard case .second(true, let movement?) = value else { return }
                                            let time = ax.resized(start: o.start, end: o.end, deltaY: movement.translation.height)
                                            onMove(o, week[col].0, time.0, time.1)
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
        .animation(reduceMotion ? nil : Anim.follow, value: drag)
        // Build 27：放下后落到新位置有回弹，加和删也是渐变
        .animation(reduceMotion ? Anim.fade : Anim.soft, value: store.motionTick)
        // Build 27：拿起时震一下，拖过每个刻度（15 分钟或换一天）轻轻一下
        .onChange(of: drag?.id == o.id) { _, now in if now { Feel.haptic(.pick) } }
        .onChange(of: dragStepKey(o, shown: shown, stride: stride)) { _, _ in
            if drag?.id == o.id { Feel.haptic(.step) }
        }
        .accessibilityLabel("\(o.title) \(Cal.hm(shown.0)) 到 \(Cal.hm(shown.1))")
    }

    /// 拖动时的刻度编号：开始、结束分钟和挪了几列，变了就轻震一下
    private func dragStepKey(_ o: Occ, shown: (Int, Int), stride: CGFloat) -> Int {
        var columns = 0
        if let d = drag, d.id == o.id, !d.resize {
            let moved: CGFloat = d.dx / stride
            columns = Int(moved.rounded())
        }
        let minutes: Int = shown.0 * 10_000 + shown.1
        return minutes + columns * 100_000_000
    }

    /// 去掉空格和「·」，按能放下的字数截断（不加省略号）
    private func fullName(_ s: String, max n: Int) -> String {
        let t = s.replacingOccurrences(of: " · ", with: "·").replacingOccurrences(of: " ", with: "")
        return String(t.prefix(n))
    }

    private func recordProbe(kind: String, x: CGFloat?, y: CGFloat?, column: Int?, minute: Int?, called: Bool, reason: String? = nil) {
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
            item(Palette.fixed.blockColor(), "固定")
            item(Palette.life.blockColor(), "生活")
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

/// 周视图块里的小图标
struct WeekEmoji: View {
    var emoji: String
    var size: CGFloat
    var body: some View {
        if let img = Emoji3D.image(emoji) {
            Image(uiImage: img).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
        } else {
            Text(emoji).font(.system(size: size * 0.85))
        }
    }
}
