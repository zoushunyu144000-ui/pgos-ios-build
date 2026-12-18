import SwiftUI
import Charts

private enum ReviewRange: String, CaseIterable {
    case day = "日"
    case week = "周"
    case month = "月"
}

/// 回顾（图表版）：三个大数字 + 三张图，不放说明文字；反思放在右上角的笔按钮里。
/// 只用真实的计划和完成记录；没记录的实际时长不估算，所以图里比的是次数和计划时间。
struct ReviewView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var range: ReviewRange = .week
    @State private var offset = 0
    @State private var editReflection = false

    var body: some View {
        let days = periodDays
        let startKey = Cal.key(days[0])
        let endKey = Cal.key(Cal.add(days[days.count - 1], days: 1))
        let completions = store.data.completions.filter { $0.day >= startKey && $0.day < endKey }
        // Build 31：开始用之前的日子不算计划，也不算「没做」
        let usedFrom = store.data.startedUsing.map { Cal.key($0) } ?? ""
        let scheduled = days.filter { Cal.key($0) >= usedFrom }.flatMap { store.day($0).items }
        let today = Cal.key(store.now)
        let missed = scheduled.filter {
            $0.kind != .life && $0.kind != .fixed && ($0.day < today || ($0.day == today && $0.end <= Cal.minute(store.now))) &&
                !store.isDone($0.key) && store.disposition($0.key, day: $0.day, start: $0.start) == nil
        }
        let key = range.rawValue + ":" + startKey
        let reflection = store.data.reviewReflections?[key] ?? ReviewReflection()
        let empty = completions.isEmpty && scheduled.allSatisfy { $0.kind == .life || $0.kind == .fixed }

        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                header
                if empty {
                    Text("这段时间还没有安排和完成记录。").font(V4Font.body).foregroundStyle(V4.t2).padding(.top, 24)
                } else {
                    numbers(completions: completions, planned: scheduled, days: days, missed: missed.count)
                    // Build 31：自己写的下一步紧跟在大数字下面，不再压在最底下
                    if !reflection.nextStep.isEmpty {
                        Label(reflection.nextStep, systemImage: "arrow.turn.down.right")
                            .font(.system(size: 14)).foregroundStyle(V4.ink).lineLimit(2)
                            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .v4Card(14)
                            .accessibilityLabel("我的下一步：" + reflection.nextStep)
                    }
                    goalChart(completions: completions, planned: scheduled)
                    // Build 36：目标的周、日结果进度，习惯打卡格子
                    GoalResultsReview(days: days)
                    // Build 29：按时间类别看实际和计划（取代原来只按计划算的时间分布）
                    TimeSpentSection(from: days[0], days: days.count)
                    if range != .day { dayChart(days: days, completions: completions, planned: scheduled) }
                }
                if range != .day { HabitReview(days: days) }
                // Build 26：周、月都能看到这个月每天的心情
                if range != .day { moodMonth(range == .month ? days[0] : days[min(3, days.count - 1)]) }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
        .onChange(of: range) { _, _ in offset = 0 }
        .sheet(isPresented: $editReflection) {
            ReflectionEditor(reflection: reflection) { updated, add in
                store.saveReflection(updated, period: key, addToInbox: add)
                if add { router.say("下一步已加入收集箱", store: store) }
            }
        }
    }

    private var periodDays: [Date] {
        if range == .day { return [Cal.add(Cal.cal.startOfDay(for: store.now), days: offset)] }
        if range == .month {
            let thisMonth = Cal.cal.date(from: Cal.cal.dateComponents([.year, .month], from: store.now)) ?? store.now
            let first = Cal.cal.date(byAdding: .month, value: offset, to: thisMonth) ?? thisMonth
            let count = Cal.cal.range(of: .day, in: .month, for: first)?.count ?? 30
            return (0..<count).map { Cal.add(first, days: $0) }
        }
        let monday = store.monday(offset: offset)
        return (0..<7).map { Cal.add(monday, days: $0) }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("回顾").font(V4Font.title).foregroundStyle(V4.ink)
                Spacer()
                RoundButton(symbol: "plus", label: "写反思") { editReflection = true }
                    .accessibilityIdentifier("review.reflect")
            }
            HStack(spacing: 8) {
                Picker("范围", selection: $range) {
                    ForEach(ReviewRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).frame(width: 132)
                Spacer()
                RoundButton(symbol: "chevron.left", label: range == .day ? "前一天" : range == .week ? "上一周" : "上个月") { offset -= 1 }
                Text(periodTitle).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(V4.ink)
                    .frame(minWidth: 48)
                RoundButton(symbol: "chevron.right", label: range == .day ? "后一天" : range == .week ? "下一周" : "下个月") { offset += 1 }
                    .disabled(offset >= 0).opacity(offset >= 0 ? 0.45 : 1)
            }
        }
    }

    private var periodTitle: String {
        if range == .day {
            let day = periodDays[0]
            return offset == 0 ? "今天" : Cal.md(day)
        }
        if range == .month { return offset == 0 ? "本月" : offset == -1 ? "上个月" : "\(Cal.month(periodDays[0]))月" }
        return offset == 0 ? "本周" : offset == -1 ? "上周" : "\(Cal.md(periodDays[0]))起"
    }

    // MARK: 这个月的心情：像日历一样一格一天，记过的那天是那张脸和颜色

    private struct MoodCell: Identifiable {
        let id: String
        let date: Date?
        let header: String?
    }

    private func moodColor(_ score: Int) -> Palette {
        switch score {
        case ...1: Palette.choice(5)
        case 2: Palette.choice(4)
        case 3: Palette.choice(8)
        case 4: Palette.choice(2)
        default: Palette.choice(0)
        }
    }

    private func moodMonth(_ anchor: Date) -> some View {
        let first = Cal.cal.date(from: Cal.cal.dateComponents([.year, .month], from: anchor)) ?? anchor
        let count = Cal.cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = Cal.weekday(first)
        let today = Cal.key(store.now)
        let cells: [MoodCell] = (0..<7).map { MoodCell(id: "h\($0)", date: nil, header: Cal.dayNames[$0]) }
            + (0..<lead).map { MoodCell(id: "e\($0)", date: nil, header: nil) }
            + (0..<count).map { i in let d = Cal.add(first, days: i); return MoodCell(id: Cal.key(d), date: d, header: nil) }
        let scores = (0..<count).compactMap { store.mood(Cal.key(Cal.add(first, days: $0)))?.score }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                CapTitle(text: "\(Cal.month(first))月的心情")
                Spacer()
                Text(scores.isEmpty ? "还没记" : "记了 \(scores.count) 天").font(V4Font.meta).foregroundStyle(V4.t2)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(cells) { c in
                    if let h = c.header {
                        Text(h).font(.system(size: 11)).foregroundStyle(V4.t3)
                    } else if let d = c.date {
                        let k = Cal.key(d)
                        let m = store.mood(k)
                        ZStack {
                            Circle().fill(m.map { moodColor($0.score).blockColor() } ?? V4.soft)
                            if let m {
                                Text(m.face).font(.system(size: 16))
                            } else {
                                Text("\(Cal.dayNumber(d))").font(.system(size: 11.5)).monospacedDigit()
                                    .foregroundStyle(k > today ? V4.t3.opacity(0.5) : V4.t3)
                            }
                            if k == today { Circle().strokeBorder(V4.brand, lineWidth: 1.5) }
                        }
                        .frame(width: 34, height: 34)
                        .accessibilityLabel("\(Cal.md(d))" + (m.map { "，" + DayMood.names[max(1, min(5, $0.score)) - 1] } ?? "，没记"))
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
            if !scores.isEmpty {
                HStack(spacing: 10) {
                    ForEach((1...5).reversed(), id: \.self) { sc in
                        let n = scores.filter { $0 == sc }.count
                        if n > 0 {
                            HStack(spacing: 3) {
                                Text(DayMood.faces[sc - 1]).font(.system(size: 13))
                                Text("\(n) 天").font(V4Font.meta).monospacedDigit().foregroundStyle(V4.t2)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14).v4Card(16)
        .accessibilityIdentifier("review.moodMonth")
    }

    // MARK: 三个数：完成几件、目标时间做了多少、心情

    /// 一条完成记录算多少分钟：有真实时长用真实的，没有就按计划时长
    private func doneMinutes(_ c: Completion) -> Int { c.minutes ?? c.plannedMinutes }

    private func numbers(completions: [Completion], planned: [Occ], days: [Date], missed: Int) -> some View {
        let real = completions.filter { !$0.key.hasPrefix("m:") }
        let plannedCount = planned.filter { $0.kind != .life && $0.kind != .fixed }.count
        let goalPlan = planned.filter { $0.goalID != nil }.reduce(0) { $0 + $1.minutes }
        let goalDone = real.filter { $0.goalID != nil }.reduce(0) { $0 + doneMinutes($1) }
        let moods = days.compactMap { store.mood(Cal.key($0))?.score }
        let avgMood: DayMood? = moods.isEmpty ? nil
            : DayMood(score: Int((Double(moods.reduce(0, +)) / Double(moods.count)).rounded()), at: store.now)
        return HStack(alignment: .top, spacing: 0) {
            stat(top: "\(real.count)", bottom: "/ \(max(plannedCount, real.count)) 件", title: "完成", V4.ink)
            stat(top: hours(goalDone), bottom: "/ " + hours(goalPlan), title: "目标时间", V4.brandInk)
            stat(top: avgMood?.face ?? "–", bottom: missed > 0 ? "\(missed) 件没做成" : " ", title: "心情", V4.ink)
        }
        .padding(.vertical, 14).v4Card(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("完成 \(real.count) 件，目标时间 \(hours(goalDone)) / \(hours(goalPlan))")
        .accessibilityIdentifier("review.completed")
    }

    /// 1.5 小时、45 分
    private func hours(_ m: Int) -> String {
        if m == 0 { return "0" }
        if m < 60 { return "\(m) 分" }
        let h = Double(m) / 60
        return h == h.rounded() ? "\(Int(h)) 小时" : String(format: "%.1f 小时", h)
    }

    private func stat(top: String, bottom: String, title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(top).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(bottom).font(.system(size: 12)).monospacedDigit().foregroundStyle(V4.t2).lineLimit(1).minimumScaleFactor(0.8)
            Text(title).font(V4Font.meta).foregroundStyle(V4.t3).padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 图 1 目标：每个目标一个小圆环（目标自己的颜色，中间是完成百分比）

    @ViewBuilder private func goalChart(completions: [Completion], planned: [Occ]) -> some View {
        let goals = store.activeGoals
        if !goals.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CapTitle(text: "目标")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(goals) { g in
                        let plan = planned.filter { $0.goalID == g.id }.reduce(0) { $0 + $1.minutes }
                        let done = completions.filter { $0.goalID == g.id && !$0.key.hasPrefix("m:") }.reduce(0) { $0 + doneMinutes($1) }
                        GoalRingTile(title: g.title, done: done, planned: plan,
                                     color: Palette.goal(g.color).dotColor(),
                                     doneText: hours(done), planText: hours(plan))
                    }
                }
            }
            .padding(14).v4Card(16)
            .accessibilityIdentifier("review.goals")
        }
    }

    // MARK: 图 2 时间去哪了（按计划）

    private struct Slice: Identifiable {
        var id: String { name }
        let name: String
        let minutes: Int
        let color: Color
    }

    private func slices(_ planned: [Occ]) -> [Slice] {
        func sum(_ f: (Occ) -> Bool) -> Int { planned.filter(f).reduce(0) { $0 + $1.minutes } }
        return [
            Slice(name: "目标成长", minutes: sum { $0.goalID != nil || $0.kind == .grow }, color: V4.brand),
            Slice(name: "工作和固定", minutes: sum { $0.goalID == nil && $0.kind == .fixed }, color: Palette.fixed.dotColor()),
            Slice(name: "生活必需", minutes: sum { $0.goalID == nil && $0.kind == .life }, color: V4.t3),
            Slice(name: "约定和事项", minutes: sum { $0.goalID == nil && ($0.kind == .appt || $0.kind == .task) }, color: Palette.task.dotColor()),
        ].filter { $0.minutes > 0 }
    }

    @ViewBuilder private func timeChart(planned: [Occ]) -> some View {
        let parts = slices(planned)
        let total = max(1, parts.reduce(0) { $0 + $1.minutes })
        if !parts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CapTitle(text: "时间分布")
                HStack(spacing: 18) {
                    ZStack {
                        Chart(parts) { s in
                            SectorMark(angle: .value("分钟", s.minutes), innerRadius: .ratio(0.64), angularInset: 1.5)
                                .foregroundStyle(s.color)
                                .cornerRadius(3)
                        }
                        // 中间写目标成长占多少
                        let growth = parts.first { $0.name == "目标成长" }?.minutes ?? 0
                        VStack(spacing: 0) {
                            Text("\(Int((Double(growth) * 100 / Double(total)).rounded()))%")
                                .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(V4.brandInk)
                            Text("给目标").font(.system(size: 11)).foregroundStyle(V4.t2)
                        }
                    }
                    .frame(width: 116, height: 116)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(parts) { s in
                            HStack(spacing: 8) {
                                Circle().fill(s.color).frame(width: 8, height: 8)
                                Text(s.name).font(.system(size: 14)).foregroundStyle(V4.ink).lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(Int((Double(s.minutes) * 100 / Double(total)).rounded()))%")
                                    .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(V4.ink)
                                Text(hours(s.minutes)).font(.system(size: 12)).monospacedDigit().foregroundStyle(V4.t3)
                                    .frame(minWidth: 42, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .padding(14).v4Card(16)
        }
    }

    // MARK: 图 3 每天完成（点的颜色是完成时的感受）

    private struct DayBar: Identifiable {
        var id: String { key }
        let key: String
        let label: String
        let count: Int
        let planned: Int
        let feeling: Double?
    }

    private func feelingColor(_ f: Double) -> Color {
        f < 1.67 ? V4.warnDot : f < 2.34 ? V4.t3 : V4.brand
    }

    private func dayChart(days: [Date], completions: [Completion], planned: [Occ]) -> some View {
        let bars = days.map { d -> DayBar in
            let k = Cal.key(d)
            let list = completions.filter { $0.day == k && !$0.key.hasPrefix("m:") }
            let feelings = list.compactMap(\.feeling)
            let avg: Double? = feelings.isEmpty ? nil : Double(feelings.reduce(0, +)) / Double(feelings.count)
            let plan = planned.filter { $0.day == k && $0.kind != .life && $0.kind != .fixed }.count
            return DayBar(key: k, label: Cal.dayNames[Cal.weekday(d)], count: list.count, planned: max(plan, list.count), feeling: avg)
        }
        let doneAll = bars.reduce(0) { $0 + $1.count }, planAll = bars.reduce(0) { $0 + $1.planned }
        let pct = planAll == 0 ? 0 : Int((Double(doneAll) * 100 / Double(planAll)).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                CapTitle(text: "每天完成")
                Spacer()
                Text(days.count > 7 ? "本月完成 " : "本周完成 ").font(V4Font.meta).foregroundStyle(V4.t2)
                + Text("\(pct)%").font(.system(size: 15, weight: .bold)).foregroundStyle(V4.ink)
            }
            .accessibilityIdentifier("review.dayPct")
            if days.count > 7 {
                DoneHeatMonth(bars: bars.map { (key: $0.key, done: $0.count, planned: $0.planned) }, first: days[0], today: Cal.key(store.now))
            } else {
                DoneCups(bars: bars.map { DoneCups.Cup(key: $0.key, label: $0.label, done: $0.count, planned: $0.planned) },
                         today: Cal.key(store.now))
                // 心情：每天打过卡的那张脸，和上面的杯子对齐
                let moods = days.map { store.mood(Cal.key($0)) }
                if moods.contains(where: { $0 != nil }) {
                    HStack(spacing: 0) {
                        ForEach(Array(moods.enumerated()), id: \.offset) { _, m in
                            Text(m?.face ?? "·").font(.system(size: m == nil ? 13 : 17))
                                .foregroundStyle(V4.t3)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityIdentifier("review.moods")
                }
            }
        }
        .padding(14).v4Card(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("每天完成，共 \(pct)%：" + bars.map { "\($0.label) \($0.count)/\($0.planned) 件" }.joined(separator: "，"))
        .accessibilityIdentifier("review.daily")
    }
}

/// Build 35：一周 7 个小水杯，按完成比例装水；杯顶连一条线，看这几天是变好还是变差
struct DoneCups: View {
    struct Cup: Identifiable { var id: String { key }; let key: String; let label: String; let done: Int; let planned: Int }
    var bars: [Cup]
    var today: String
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let cupH: CGFloat = 78

    private func ratio(_ c: Cup) -> CGFloat { c.planned == 0 ? 0 : min(1, CGFloat(c.done) / CGFloat(c.planned)) }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width / CGFloat(max(1, bars.count))
                let cupW = min(30, w * 0.62)
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(bars) { c in
                            let r = filled || reduceMotion ? ratio(c) : 0
                            let future = c.key > today
                            ZStack(alignment: .bottom) {
                                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 9, bottomTrailingRadius: 9, topTrailingRadius: 4, style: .continuous)
                                    .fill(V4.soft)
                                UnevenRoundedRectangle(topLeadingRadius: r > 0.95 ? 4 : 2, bottomLeadingRadius: 9, bottomTrailingRadius: 9, topTrailingRadius: r > 0.95 ? 4 : 2, style: .continuous)
                                    .fill(LinearGradient(colors: [V4.brand.opacity(0.55), V4.brand], startPoint: .top, endPoint: .bottom))
                                    .frame(height: cupH * r)
                            }
                            .frame(width: cupW, height: cupH)
                            .opacity(future ? 0.45 : 1)
                            .overlay(alignment: .top) {
                                if c.key == today { Circle().fill(V4.brand).frame(width: 4, height: 4).offset(y: -8) }
                            }
                            .frame(width: w)
                        }
                    }
                    .padding(.top, 10)
                    // 趋势线：只连已经过去（含今天）的日子
                    let pts: [CGPoint] = bars.enumerated().compactMap { i, c in
                        guard c.key <= today, c.planned > 0 else { return nil }
                        let r = filled || reduceMotion ? ratio(c) : 0
                        return CGPoint(x: w * (CGFloat(i) + 0.5), y: 10 + cupH * (1 - r))
                    }
                    if pts.count > 1 {
                        Path { p in
                            p.move(to: pts[0])
                            for i in 1..<pts.count {
                                let a = pts[i - 1], b = pts[i]
                                let mid = (a.x + b.x) / 2
                                p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
                            }
                        }
                        .stroke(V4.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, pt in
                            Circle().fill(V4.card).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(V4.ink.opacity(0.7), lineWidth: 1.5))
                                .position(pt)
                        }
                    }
                }
            }
            .frame(height: cupH + 12)
            HStack(spacing: 0) {
                ForEach(bars) { c in
                    VStack(spacing: 1) {
                        Text(c.planned == 0 ? "–" : "\(c.done)/\(c.planned)")
                            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(c.key > today ? V4.t3 : V4.ink)
                        Text(c.label).font(.system(size: 11)).foregroundStyle(c.key == today ? V4.brandInk : V4.t3)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.25).delay(0.1)) { filled = true } }
    }
}

/// Build 35：月视图：日历小格子，完成得越多颜色越深
struct DoneHeatMonth: View {
    var bars: [(key: String, done: Int, planned: Int)]
    var first: Date
    var today: String

    var body: some View {
        let lead = Cal.weekday(first)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(Cal.dayNames, id: \.self) { Text($0).font(.system(size: 10.5)).foregroundStyle(V4.t3).frame(maxWidth: .infinity) }
            }
            LazyVGrid(columns: cols, spacing: 5) {
                ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 30).id("lead\(i)") }
                ForEach(Array(bars.enumerated()), id: \.offset) { i, b in
                    let r = b.planned == 0 ? 0 : min(1, Double(b.done) / Double(b.planned))
                    let future = b.key > today
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(b.planned == 0 || future ? V4.soft : V4.brand.opacity(0.15 + 0.85 * r))
                        .frame(height: 30)
                        .overlay(
                            Text("\(i + 1)").font(.system(size: 10.5, weight: b.key == today ? .bold : .regular)).monospacedDigit()
                                .foregroundStyle(r > 0.6 && !future ? Color.white : V4.t2)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(b.key == today ? V4.brand : .clear, lineWidth: 1.5))
                }
            }
            HStack(spacing: 4) {
                Text("少").font(.system(size: 10.5)).foregroundStyle(V4.t3)
                ForEach([0.15, 0.4, 0.65, 1.0], id: \.self) { o in
                    RoundedRectangle(cornerRadius: 3).fill(V4.brand.opacity(o)).frame(width: 12, height: 12)
                }
                Text("多").font(.system(size: 10.5)).foregroundStyle(V4.t3)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

private struct ReflectionEditor: View {
    let save: (ReviewReflection, Bool) -> Void
    @State private var reflection: ReviewReflection
    @State private var addToInbox = false
    @Environment(\.dismiss) private var dismiss

    init(reflection: ReviewReflection, save: @escaping (ReviewReflection, Bool) -> Void) {
        _reflection = State(initialValue: reflection)
        self.save = save
    }

    var body: some View {
        SheetFrame(title: "记录反思", trailing: ("保存", {
            reflection.note = reflection.note.trimmingCharacters(in: .whitespacesAndNewlines)
            reflection.nextStep = reflection.nextStep.trimmingCharacters(in: .whitespacesAndNewlines)
            save(reflection, addToInbox && !reflection.nextStep.isEmpty)
            dismiss()
        }, true)) {
            Form {
                TextField("本期反思", text: $reflection.note, axis: .vertical)
                TextField("下一步行动", text: $reflection.nextStep, axis: .vertical)
                Toggle("把下一步加入收集箱", isOn: $addToInbox).disabled(reflection.nextStep.isEmpty)
            }
        }
    }
}

/// 回顾里一个目标的小圆环：目标颜色，中间是完成百分比，下面「1 小时 / 3 小时」
private struct GoalRingTile: View {
    let title: String
    let done: Int
    let planned: Int
    let color: Color
    let doneText: String
    let planText: String

    var body: some View {
        let f = planned > 0 ? min(1, Double(done) / Double(planned)) : 0
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(color.opacity(0.16), lineWidth: 7)
                Circle().trim(from: 0, to: f)
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(planned > 0 ? "\(Int((Double(done) * 100 / Double(planned)).rounded()))%" : "–")
                    .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(V4.ink)
            }
            .frame(width: 72, height: 72)
            .animation(Anim.smooth, value: f)
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(V4.ink).lineLimit(1)
            Text(planned > 0 ? "\(doneText) / \(planText)" : "这段时间没排")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(V4.t2).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)，做了 \(doneText)，计划 \(planText)")
    }
}
