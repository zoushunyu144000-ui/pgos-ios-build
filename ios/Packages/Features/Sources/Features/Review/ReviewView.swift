import SwiftUI

private enum ReviewRange: String, CaseIterable {
    case day = "日"
    case week = "周"
}

/// 回顾 L1：只使用真实计划、完成记录和计时数据；未记录实际时长时明确显示“未记录”。
struct ReviewView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var range: ReviewRange = .week
    @State private var offset = 0
    @State private var showDetails = false
    @State private var editReflection = false

    var body: some View {
        let days = periodDays
        let startKey = Cal.key(days[0])
        let endKey = Cal.key(Cal.add(days[days.count - 1], days: 1))
        let completions = store.data.completions.filter { $0.day >= startKey && $0.day < endKey }
        let schedules = days.map { store.day($0) }
        let scheduled = schedules.flatMap(\.items)
        let plannedGoal = scheduled.filter { $0.goalID != nil || $0.kind == .grow }
        let plannedGoalMinutes = plannedGoal.reduce(0) { $0 + $1.minutes }
        let actualGoalMinutes = recordedMinutes(completions.filter { $0.goalID != nil })
        let plannedFree = schedules.reduce(0) { total, day in
            total + Schedule.gaps(day.items, awake: store.awake, min: 1).reduce(0) { $0 + $1.1 - $1.0 }
        }
        let dispositions = (store.data.occurrenceDispositions ?? []).filter { $0.day >= startKey && $0.day < endKey }
        let today = Cal.key(store.now)
        let missed = scheduled.filter {
            $0.kind != .life && ($0.day < today || ($0.day == today && $0.end <= Cal.minute(store.now))) &&
                !store.isDone($0.key) && store.disposition($0.key, day: $0.day, start: $0.start) == nil
        }
        let key = range.rawValue + ":" + startKey
        let reflection = store.data.reviewReflections?[key] ?? ReviewReflection()
        let completionCount = completions.filter { !$0.key.hasPrefix("m:") }.count
        let outcomeCount = completions.filter(\.countsForOutcome).count

        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                header

                Group16 {
                    ListRow(title: "实际目标投入", trailing: actualGoalMinutes.map(Cal.dur) ?? "未记录", showChevron: false)
                    Divider()
                    ListRow(title: "计划目标投入", trailing: Cal.dur(plannedGoalMinutes), showChevron: false)
                    Divider()
                    ListRow(title: "完成事项 / 有效成果", trailing: "\(completionCount) / \(outcomeCount)", showChevron: false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("完成事项 \(completionCount)，有效成果 \(outcomeCount)")
                        .accessibilityIdentifier("review.completed")
                    Divider()
                    ListRow(title: "计划剩余自由时间", trailing: Cal.dur(plannedFree), showChevron: false)
                }

                distribution(planned: scheduled, completions: completions)
                goalResults(completions: completions, planned: plannedGoal)
                deviations(completions: completions, missed: missed, dispositions: dispositions)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        CapTitle(text: "本期反思")
                        Spacer()
                        Button("记录") { editReflection = true }
                            .frame(minHeight: V4.touchTarget)
                    }
                    if !reflection.note.isEmpty || !reflection.nextStep.isEmpty {
                        Group16 {
                            if !reflection.note.isEmpty {
                                ListRow(title: "反思", subtitle: reflection.note, showChevron: false)
                            }
                            if !reflection.nextStep.isEmpty {
                                ListRow(title: "下一步", subtitle: reflection.nextStep, showChevron: false)
                            }
                        }
                    }
                }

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

    private enum TimeGroup: String, CaseIterable {
        case growth = "目标成长"
        case work = "工作与固定安排"
        case life = "生活必需"
        case free = "自由活动与约定"
        case unclassified = "历史未分类"

        var color: Color {
            switch self {
            case .growth: V4.brand
            case .work: Palette.fixed.dotColor()
            case .life: V4.t3
            case .free: Palette.task.dotColor()
            case .unclassified: V4.t2
            }
        }
    }

    private func timeGroup(kind: OccKind?, goalID: UUID?) -> TimeGroup {
        if goalID != nil { return .growth }
        switch kind {
        case .grow: return .growth
        case .fixed: return .work
        case .life: return .life
        case .task, .appt: return .free
        case nil: return .unclassified
        }
    }

    private func recordedMinutes(_ records: [Completion]) -> Int? {
        let values = records.compactMap(\.minutes)
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    private struct Distribution {
        let group: TimeGroup
        let planned: Int
        let actual: Int?
    }

    private func distribution(planned: [Occ], completions: [Completion]) -> some View {
        let lookup = Dictionary(planned.map { ($0.key, $0.kind) }, uniquingKeysWith: { first, _ in first })
        let values = TimeGroup.allCases.compactMap { group -> Distribution? in
            let plan = planned.filter { timeGroup(kind: $0.kind, goalID: $0.goalID) == group }
                .reduce(0) { $0 + $1.minutes }
            let actual = recordedMinutes(completions.filter {
                timeGroup(kind: $0.reviewTimeKind ?? lookup[$0.key], goalID: $0.goalID) == group
            })
            if group == .unclassified && actual == nil { return nil }
            return Distribution(group: group, planned: plan, actual: actual)
        }
        let scale = max(1, values.map { max($0.planned, $0.actual ?? 0) }.max() ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            CapTitle(text: "时间分布")
            ForEach(values, id: \.group) { value in
                let (group, planned, actual) = (value.group, value.planned, value.actual)
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.rawValue).font(.subheadline.weight(.medium))
                    comparisonRow("计划", minutes: planned, ceiling: scale, color: V4.brandSoft, text: Cal.dur(planned))
                    comparisonRow("实际", minutes: actual ?? 0, ceiling: scale, color: group.color, text: actual.map(Cal.dur) ?? "未记录")
                }
            }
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
                    let count = goalCompletions.filter(\.countsForOutcome).count
                    let outcome = goal.activeStage.map { " · \($0.title) · 本期成果 \(count)" } ?? " · 本期成果 \(count)"
                    Button { router.sheet = .goal(goal.id) } label: {
                        ListRow(title: goal.title, subtitle: "计划 \(Cal.dur(plannedMinutes)) · \(actualText)\(outcome)")
                    }
                    .buttonStyle(.plain)
                }
                if store.activeGoals.isEmpty { Text("还没有进行中的目标").font(V4Font.meta).foregroundStyle(V4.t2) }
            }
        }
    }

    private func deviations(completions: [Completion], missed: [Occ], dispositions: [OccurrenceDispositionRecord]) -> some View {
        let difficulties = completions.compactMap { completion in completion.difficulty.map { (completion.title, $0) } }
        let nextSteps = completions.compactMap { completion in completion.nextStep.map { (completion.title, $0) } }
        return VStack(alignment: .leading, spacing: 8) {
            CapTitle(text: "阻塞、偏差与下一步")
            Group16 {
                if missed.isEmpty && dispositions.isEmpty && difficulties.isEmpty && nextSteps.isEmpty {
                    Text("本期没有记录到偏差或跟进事项。")
                        .font(V4Font.meta).foregroundStyle(V4.t2).frame(minHeight: 44)
                }
                ForEach(dispositions, id: \.self) { record in
                    ListRow(title: record.title, subtitle: Cal.md(Cal.date(record.day)) + " · " + record.status.title,
                            showChevron: false)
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
                let subtitle = [completion.day, "实际 " + actual, completion.result, completion.note].compactMap { $0 }
                ListRow(title: completion.title, subtitle: subtitle.joined(separator: " · "), showChevron: false)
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
