import SwiftUI
import Charts

private enum ReviewRange: String, CaseIterable {
    case day = "日"
    case week = "周"
}

/// 回顾（图表版）：一句重点 + 三个数 + 三张图 + 最多三条偏差。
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
        let scheduled = days.flatMap { store.day($0).items }
        let dispositions = (store.data.occurrenceDispositions ?? []).filter { $0.day >= startKey && $0.day < endKey }
        let today = Cal.key(store.now)
        let missed = scheduled.filter {
            $0.kind != .life && $0.kind != .fixed && ($0.day < today || ($0.day == today && $0.end <= Cal.minute(store.now))) &&
                !store.isDone($0.key) && store.disposition($0.key, day: $0.day, start: $0.start) == nil
        }
        let key = range.rawValue + ":" + startKey
        let reflection = store.data.reviewReflections?[key] ?? ReviewReflection()
        let completionCount = completions.filter { !$0.key.hasPrefix("m:") }.count
        let outcomeCount = completions.filter(\.countsForOutcome).count
        let plannedGoalMinutes = scheduled.filter { $0.goalID != nil || $0.kind == .grow }.reduce(0) { $0 + $1.minutes }
        let empty = completions.isEmpty && scheduled.allSatisfy { $0.kind == .life || $0.kind == .fixed }

        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                header
                if empty {
                    Text("这段时间还没有安排和完成记录。").font(V4Font.body).foregroundStyle(V4.t2).padding(.top, 24)
                } else {
                    Text(highlight(completions: completions, missed: missed, completionCount: completionCount, outcomeCount: outcomeCount))
                        .font(.system(size: 20, weight: .medium, design: .serif)).foregroundStyle(V4.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("review.highlight")
                    numbers(completionCount: completionCount, outcomeCount: outcomeCount, plannedGoalMinutes: plannedGoalMinutes)
                    goalChart(completions: completions, planned: scheduled)
                    timeChart(planned: scheduled)
                    if range == .week { dayChart(days: days, completions: completions) }
                    deviations(completions: completions, missed: missed, dispositions: dispositions, reflection: reflection)
                }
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
        let monday = store.monday(offset: offset)
        return (0..<7).map { Cal.add(monday, days: $0) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("回顾").font(V4Font.title).foregroundStyle(V4.ink)
            Spacer()
            Picker("范围", selection: $range) {
                ForEach(ReviewRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).frame(width: 92)
            RoundButton(symbol: "chevron.left", label: range == .day ? "前一天" : "上一周") { offset -= 1 }
            Text(periodTitle).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(V4.ink)
                .frame(minWidth: 48)
            RoundButton(symbol: "chevron.right", label: range == .day ? "后一天" : "下一周") { offset += 1 }
                .disabled(offset >= 0).opacity(offset >= 0 ? 0.45 : 1)
        }
    }

    private var periodTitle: String {
        if range == .day {
            let day = periodDays[0]
            return offset == 0 ? "今天" : Cal.md(day)
        }
        return offset == 0 ? "本周" : offset == -1 ? "上周" : "\(Cal.md(periodDays[0]))起"
    }

    // MARK: 一句重点

    /// 自动挑最值得说的一件：目标达标 > 计划了没做 > 完成情况
    private func highlight(completions: [Completion], missed: [Occ], completionCount: Int, outcomeCount: Int) -> String {
        let period = range == .day ? "今天" : "这周"
        if range == .week {
            for g in store.activeGoals {
                if let st = g.activeStage, st.weeklyTarget > 0, store.outcomeCount(goal: g, weekOffset: offset) >= st.weeklyTarget {
                    return "「\(g.title)」\(offset == 0 ? "这周" : "那周")的成果达标了。"
                }
            }
        }
        let counts = Dictionary(missed.map { ($0.title, 1) }, uniquingKeysWith: +)
        if let top = counts.max(by: { $0.value < $1.value }), top.value >= 2 {
            return "「\(top.key)」计划了 \(top.value) 次没做成，值得看看是不是时间不合适。"
        }
        if completionCount == 0 { return "\(period)还没有完成记录。" }
        return "\(period)完成 \(completionCount) 件，其中有效成果 \(outcomeCount) 个。"
    }

    // MARK: 三个数

    private func numbers(completionCount: Int, outcomeCount: Int, plannedGoalMinutes: Int) -> some View {
        HStack(spacing: 0) {
            stat("\(completionCount)", "完成")
            stat("\(outcomeCount)", "有效成果")
            stat(Cal.dur(plannedGoalMinutes), "目标计划时间")
        }
        .padding(.vertical, 12).v4Card(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("完成事项 \(completionCount)，有效成果 \(outcomeCount)")
        .accessibilityIdentifier("review.completed")
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit().foregroundStyle(V4.ink)
                .minimumScaleFactor(0.7).lineLimit(1)
            Text(title).font(V4Font.meta).foregroundStyle(V4.t2)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 图 1 目标：计划次数 vs 完成次数

    private struct GoalBar: Identifiable {
        var id: String { goal + series }
        let goal: String
        let series: String
        let count: Int
    }

    @ViewBuilder private func goalChart(completions: [Completion], planned: [Occ]) -> some View {
        let goals = store.activeGoals
        let bars: [GoalBar] = goals.flatMap { g -> [GoalBar] in
            let plan = planned.filter { $0.goalID == g.id }.count
            let done = completions.filter { $0.goalID == g.id && !$0.key.hasPrefix("m:") }.count
            return [GoalBar(goal: g.title, series: "计划", count: plan), GoalBar(goal: g.title, series: "完成", count: done)]
        }
        if !goals.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CapTitle(text: "目标：计划了几次，做了几次")
                Chart(bars) { b in
                    BarMark(x: .value("次数", b.count), y: .value("目标", b.goal))
                        .position(by: .value("类型", b.series))
                        .foregroundStyle(by: .value("类型", b.series))
                        .cornerRadius(4)
                }
                .chartForegroundStyleScale(["计划": V4.brandSoft, "完成": V4.brand])
                .chartLegend(position: .top, alignment: .leading)
                .chartXAxis(.hidden)
                .frame(height: CGFloat(goals.count) * 46 + 34)
            }
            .padding(14).v4Card(16)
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
        if !parts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CapTitle(text: "时间去哪了（按计划）")
                HStack(spacing: 18) {
                    Chart(parts) { s in
                        SectorMark(angle: .value("分钟", s.minutes), innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(s.color)
                            .cornerRadius(3)
                    }
                    .frame(width: 112, height: 112)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(parts) { s in
                            HStack(spacing: 8) {
                                Circle().fill(s.color).frame(width: 8, height: 8)
                                Text(s.name).font(.system(size: 14)).foregroundStyle(V4.ink)
                                Spacer(minLength: 4)
                                Text(Cal.dur(s.minutes)).font(.system(size: 14)).monospacedDigit().foregroundStyle(V4.t2)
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
        let feeling: Double?
    }

    private func feelingColor(_ f: Double) -> Color {
        f < 1.67 ? V4.warnDot : f < 2.34 ? V4.t3 : V4.brand
    }

    private func dayChart(days: [Date], completions: [Completion]) -> some View {
        let bars = days.map { d -> DayBar in
            let k = Cal.key(d)
            let list = completions.filter { $0.day == k && !$0.key.hasPrefix("m:") }
            let feelings = list.compactMap(\.feeling)
            let avg: Double? = feelings.isEmpty ? nil : Double(feelings.reduce(0, +)) / Double(feelings.count)
            return DayBar(key: k, label: Cal.dayNames[Cal.weekday(d)], count: list.count, feeling: avg)
        }
        return VStack(alignment: .leading, spacing: 10) {
            CapTitle(text: "每天完成")
            Chart(bars) { d in
                BarMark(x: .value("日", d.label), y: .value("完成", d.count))
                    .foregroundStyle(V4.brand.opacity(0.85))
                    .cornerRadius(4)
                    .annotation(position: .top, spacing: 3) {
                        if let f = d.feeling {
                            Circle().fill(feelingColor(f)).frame(width: 8, height: 8)
                        }
                    }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
            HStack(spacing: 12) {
                ForEach(Feeling.all) { f in
                    HStack(spacing: 4) {
                        Circle().fill(feelingColor(Double(f.value))).frame(width: 7, height: 7)
                        Text(f.label)
                    }
                }
            }
            .font(V4Font.meta).foregroundStyle(V4.t2)
        }
        .padding(14).v4Card(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("每天完成：" + bars.map { "周\($0.label) \($0.count) 件" }.joined(separator: "，"))
    }

    // MARK: 偏差和下一步（最多 3 条）

    private func deviations(completions: [Completion], missed: [Occ], dispositions: [OccurrenceDispositionRecord], reflection: ReviewReflection) -> some View {
        var lines: [(String, String)] = []
        let counts = Dictionary(missed.map { ($0.title, 1) }, uniquingKeysWith: +)
        for (title, n) in counts.sorted(by: { $0.value > $1.value }) {
            lines.append((title, n > 1 ? "计划了 \(n) 次没做" : "计划了没做"))
        }
        for record in dispositions { lines.append((record.title, record.status.title)) }
        for c in completions { if let next = c.nextStep, !next.isEmpty { lines.append((c.title, "下一步：" + next)) } }
        let shown = Array(lines.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                CapTitle(text: "偏差和下一步")
                Spacer()
                Button(reflection.note.isEmpty && reflection.nextStep.isEmpty ? "写反思" : "改反思") { editReflection = true }
                    .font(.subheadline.weight(.medium)).frame(minHeight: V4.touchTarget)
            }
            Group16 {
                if shown.isEmpty {
                    Text("没有偏差。").font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: 44)
                }
                ForEach(Array(shown.enumerated()), id: \.offset) { i, line in
                    if i > 0 { Divider() }
                    ListRow(title: line.0, subtitle: line.1, showChevron: false)
                }
                if !reflection.nextStep.isEmpty {
                    if !shown.isEmpty { Divider() }
                    ListRow(title: "我的下一步", subtitle: reflection.nextStep, showChevron: false)
                }
            }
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
