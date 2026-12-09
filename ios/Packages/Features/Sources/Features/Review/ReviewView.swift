import SwiftUI

private enum ReviewRange: String, CaseIterable {
    case day = "日"
    case week = "周"
}

/// 回顾 L1：只使用真实计划、完成记录和计时数据；未记录实际时长时明确显示“未记录”。
struct ReviewView: View {
    @Environment(AppStore.self) private var store
    @State private var range: ReviewRange = .week
    @State private var offset = 0
    @State private var showDetails = false

    var body: some View {
        let days = periodDays
        let startKey = Cal.key(days[0])
        let endKey = Cal.key(Cal.add(days[days.count - 1], days: 1))
        let completions = store.data.completions.filter { $0.day >= startKey && $0.day < endKey }
        let schedules = days.map { store.day($0) }
        let plannedGoal = schedules.flatMap(\.items).filter { $0.kind == .grow }
        let plannedGoalMinutes = plannedGoal.reduce(0) { $0 + $1.minutes }
        let actualGoalValues = completions.filter { $0.goalID != nil }.compactMap(\.minutes)
        let actualGoalMinutes = actualGoalValues.isEmpty ? nil : actualGoalValues.reduce(0, +)
        let plannedFree = schedules.reduce(0) { total, day in
            total + Schedule.gaps(day.items, awake: store.awake, min: 15).reduce(0) { $0 + $1.1 - $1.0 }
        }
        let missed = plannedGoal.filter { !store.isDone($0.key) && $0.day < Cal.key(store.now) }

        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                header

                Text(summary(completions: completions, planned: plannedGoalMinutes, actual: actualGoalMinutes))
                    .font(.system(size: 15)).foregroundStyle(V4.t2)

                HStack(spacing: 8) {
                    stat(actualGoalMinutes.map(Cal.dur) ?? "未记录", "实际目标时间")
                    stat(Cal.dur(plannedGoalMinutes), "计划目标时间")
                    stat("\(completions.count)", "已完成事项")
                }
                stat(Cal.dur(plannedFree), "计划剩余 / 自由时间（无实际记录）")

                planActual(planned: plannedGoalMinutes, actual: actualGoalMinutes)
                goalResults(completions: completions, planned: plannedGoal)
                deviations(completions: completions, missed: missed)

                DisclosureGroup(isExpanded: $showDetails) {
                    details(completions: completions, days: days)
                } label: {
                    Text("详细记录与逐日数据").font(V4Font.cardTitle).foregroundStyle(V4.ink)
                        .frame(minHeight: V4.touchTarget)
                }
                .padding(14).v4Card(16)
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
        .onChange(of: range) { _, _ in offset = 0 }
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

    private func summary(completions: [Completion], planned: Int, actual: Int?) -> String {
        guard !completions.isEmpty else { return "这段时间还没有完成记录。完成事项后，回顾会按真实记录汇总。" }
        guard let actual else { return "完成了 \(completions.count) 件；实际时长都未记录，因此不生成效率判断。" }
        if planned == 0 { return "完成了 \(completions.count) 件，记录到 \(Cal.dur(actual)) 目标投入；这段时间没有计划目标时段。" }
        return "完成了 \(completions.count) 件，目标实际投入 \(Cal.dur(actual)) / 计划 \(Cal.dur(planned))。"
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(value.count > 6 ? .system(size: 16, weight: .semibold) : V4Font.num(24))
                .foregroundStyle(V4.ink).minimumScaleFactor(0.75).lineLimit(1)
            Text(title).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(2)
        }
        .padding(12).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading).v4Card(16)
    }

    private func planActual(planned: Int, actual: Int?) -> some View {
        let ceiling = max(1, max(planned, actual ?? 0))
        return VStack(alignment: .leading, spacing: 10) {
            CapTitle(text: "计划 vs 实际")
            comparisonRow("计划", minutes: planned, ceiling: ceiling, color: V4.soft, text: Cal.dur(planned))
            comparisonRow("实际", minutes: actual ?? 0, ceiling: ceiling, color: V4.brand,
                          text: actual.map(Cal.dur) ?? "未记录")
        }
        .padding(14).v4Card(16)
    }

    private func comparisonRow(_ title: String, minutes: Int, ceiling: Int, color: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(V4Font.meta).foregroundStyle(V4.t2).frame(width: 32, alignment: .leading)
            GeometryReader { geo in
                Capsule().fill(V4.soft)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: minutes == 0 ? 0 : max(3, geo.size.width * CGFloat(minutes) / CGFloat(ceiling)))
                    }
            }
            .frame(height: 10)
            Text(text).font(V4Font.meta).foregroundStyle(V4.ink).frame(width: 66, alignment: .trailing)
        }
    }

    private func goalResults(completions: [Completion], planned: [Occ]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CapTitle(text: "目标投入与成果")
            Group16 {
                ForEach(Array(store.activeGoals.enumerated()), id: \.element.id) { index, goal in
                    if index > 0 { Divider() }
                    let goalCompletions = completions.filter { $0.goalID == goal.id }
                    let actuals = goalCompletions.compactMap(\.minutes)
                    let actualText = actuals.isEmpty ? "实际未记录" : "实际 \(Cal.dur(actuals.reduce(0, +)))"
                    let plannedMinutes = planned.filter { $0.goalID == goal.id }.reduce(0) { $0 + $1.minutes }
                    let outcome = goal.activeStage.map { " · 成果 \(store.outcomeCount(goal: goal, weekOffset: range == .week ? offset : 0))/\($0.weeklyTarget)" } ?? ""
                    ListRow(title: goal.title, subtitle: "计划 \(Cal.dur(plannedMinutes)) · \(actualText)\(outcome)", showChevron: false)
                }
                if store.activeGoals.isEmpty { Text("还没有进行中的目标").font(V4Font.meta).foregroundStyle(V4.t2) }
            }
        }
    }

    private func deviations(completions: [Completion], missed: [Occ]) -> some View {
        let difficulties = completions.compactMap { completion in completion.difficulty.map { (completion.title, $0) } }
        let nextSteps = completions.compactMap { completion in completion.nextStep.map { (completion.title, $0) } }
        return VStack(alignment: .leading, spacing: 8) {
            CapTitle(text: "阻塞、偏差与下一步")
            Group16 {
                if missed.isEmpty && difficulties.isEmpty && nextSteps.isEmpty {
                    Text("没有记录到阻塞或下一步。未填写时不会自动编造。")
                        .font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: 44)
                }
                ForEach(missed.prefix(4)) { occurrence in
                    ListRow(title: occurrence.title, subtitle: "计划 \(Cal.md(Cal.date(occurrence.day))) \(Cal.hm(occurrence.start))，尚无完成记录", showChevron: false)
                }
                ForEach(Array(difficulties.prefix(4).enumerated()), id: \.offset) { _, item in
                    ListRow(title: item.0, subtitle: "困难：\(item.1)", showChevron: false)
                }
                ForEach(Array(nextSteps.prefix(4).enumerated()), id: \.offset) { _, item in
                    ListRow(title: item.0, subtitle: "下一步：\(item.1)", showChevron: false)
                }
            }
        }
    }

    private func details(completions: [Completion], days: [Date]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(completions.sorted { $0.at > $1.at }) { completion in
                let actual = completion.minutes.map { Cal.dur($0) } ?? "未记录"
                ListRow(title: completion.title, subtitle: "\(completion.day) · 实际 \(actual)\(completion.note.map { " · \($0)" } ?? "")", showChevron: false)
            }
            if completions.isEmpty { Text("没有详细完成记录").font(V4Font.meta).foregroundStyle(V4.t2) }
            Divider()
            ForEach(days, id: \.self) { day in
                let items = store.day(day).items
                Text("\(Cal.md(day))：计划 \(items.count) 段，完成 \(completions.filter { $0.day == Cal.key(day) }.count) 件")
                    .font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: 32)
            }
        }
    }
}
