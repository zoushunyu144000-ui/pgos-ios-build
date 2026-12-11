import SwiftUI
import Charts

private enum ReviewRange: String, CaseIterable {
    case day = "日"
    case week = "周"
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
        let scheduled = days.flatMap { store.day($0).items }
        let today = Cal.key(store.now)
        let missed = scheduled.filter {
            $0.kind != .life && $0.kind != .fixed && ($0.day < today || ($0.day == today && $0.end <= Cal.minute(store.now))) &&
                !store.isDone($0.key) && store.disposition($0.key, day: $0.day, start: $0.start) == nil
        }
        let key = range.rawValue + ":" + startKey
        let reflection = store.data.reviewReflections?[key] ?? ReviewReflection()
        let completionCount = completions.filter { !$0.key.hasPrefix("m:") }.count
        let outcomeCount = completions.filter(\.countsForOutcome).count
        let empty = completions.isEmpty && scheduled.allSatisfy { $0.kind == .life || $0.kind == .fixed }

        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                header
                if empty {
                    Text("这段时间还没有安排和完成记录。").font(V4Font.body).foregroundStyle(V4.t2).padding(.top, 24)
                } else {
                    numbers(completionCount: completionCount, outcomeCount: outcomeCount, missed: missed.count)
                    goalChart(completions: completions, planned: scheduled)
                    timeChart(planned: scheduled)
                    if range == .week { dayChart(days: days, completions: completions) }
                    if !reflection.nextStep.isEmpty {
                        Label(reflection.nextStep, systemImage: "arrow.turn.down.right")
                            .font(.system(size: 14)).foregroundStyle(V4.ink).lineLimit(2)
                            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .v4Card(14)
                            .accessibilityLabel("我的下一步：" + reflection.nextStep)
                    }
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
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("回顾").font(V4Font.title).foregroundStyle(V4.ink)
                Spacer()
                RoundButton(symbol: "square.and.pencil", label: "写反思") { editReflection = true }
                    .accessibilityIdentifier("review.reflect")
            }
            HStack(spacing: 8) {
                Picker("范围", selection: $range) {
                    ForEach(ReviewRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).frame(width: 92)
                Spacer()
                RoundButton(symbol: "chevron.left", label: range == .day ? "前一天" : "上一周") { offset -= 1 }
                Text(periodTitle).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(V4.ink)
                    .frame(minWidth: 48)
                RoundButton(symbol: "chevron.right", label: range == .day ? "后一天" : "下一周") { offset += 1 }
                    .disabled(offset >= 0).opacity(offset >= 0 ? 0.45 : 1)
            }
        }
    }

    private var periodTitle: String {
        if range == .day {
            let day = periodDays[0]
            return offset == 0 ? "今天" : Cal.md(day)
        }
        return offset == 0 ? "本周" : offset == -1 ? "上周" : "\(Cal.md(periodDays[0]))起"
    }

    // MARK: 三个数

    private func numbers(completionCount: Int, outcomeCount: Int, missed: Int) -> some View {
        HStack(spacing: 0) {
            stat("\(completionCount)", "完成", V4.ink)
            stat("\(outcomeCount)", "成果", V4.brandInk)
            stat("\(missed)", "没做成", missed > 0 ? V4.deadline : V4.t3)
        }
        .padding(.vertical, 12).v4Card(16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("完成事项 \(completionCount)，有效成果 \(outcomeCount)")
        .accessibilityIdentifier("review.completed")
    }

    private func stat(_ value: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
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
                CapTitle(text: "目标")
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
                CapTitle(text: "时间分布")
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
            // 心情：每天打过卡的那张脸，和上面的柱子对齐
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
