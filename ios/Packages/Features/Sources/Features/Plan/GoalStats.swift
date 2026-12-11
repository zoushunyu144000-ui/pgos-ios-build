import SwiftUI
import Charts

/// 目标页用到的统计：本周时间、近几周走势、完成记录、下一步。都只读真实的计划和完成记录。
extension AppStore {
    /// 本周给这个目标排的时间和已经做了的时间（分钟）。没记实际时长的完成按计划时长算。
    func goalWeekMinutes(_ g: Goal, weekOffset: Int = 0) -> (planned: Int, done: Int) {
        let items = week(offset: weekOffset).flatMap { $0.items }.filter { $0.goalID == g.id }
        let m = Cal.key(monday(offset: weekOffset)), e = Cal.key(Cal.add(monday(offset: weekOffset), days: 7))
        let done = data.completions
            .filter { $0.goalID == g.id && !$0.key.hasPrefix("m:") && $0.day >= m && $0.day < e }
            .reduce(0) { $0 + ($1.minutes ?? $1.plannedMinutes) }
        return (items.reduce(0) { $0 + $1.minutes }, done)
    }

    /// 最近几周每周算进成果的次数（不分阶段），从早到晚
    func goalHistory(_ g: Goal, weeks: Int = 6) -> [(label: String, count: Int, current: Bool)] {
        (0..<weeks).reversed().map { back in
            let mon = monday(offset: -back)
            let m = Cal.key(mon), e = Cal.key(Cal.add(mon, days: 7))
            let n = data.completions.filter { $0.goalID == g.id && $0.countsForOutcome && $0.day >= m && $0.day < e }.count
            return (back == 0 ? "本周" : "\(Cal.month(mon))/\(Cal.dayNumber(mon))", n, back == 0)
        }
    }

    /// 这个目标的完成记录，最近的在前
    func goalRecords(_ g: Goal) -> [Completion] {
        data.completions.filter { $0.goalID == g.id }.sorted { $0.at > $1.at }
    }

    /// 接下来最近的一次（7 天内、还没开始、没完成）
    func goalNextSession(_ g: Goal) -> Occ? {
        let nowMin = Cal.minute(now)
        let today = Cal.cal.startOfDay(for: now)
        for i in 0..<7 {
            let d = Cal.add(today, days: i)
            if let o = day(d).items.first(where: { $0.goalID == g.id && !isDone($0.key) && (i > 0 || $0.start >= nowMin) }) {
                return o
            }
        }
        return nil
    }

    /// 最近一次完成时写的「下一步」
    func goalLatestNextStep(_ g: Goal) -> String? {
        goalRecords(g).lazy.compactMap { $0.nextStep?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    /// 「周六 9:00」「今天 19:30」「明天 7:00」
    func whenLabel(_ o: Occ) -> String {
        let todayKey = Cal.key(now), tomorrow = Cal.key(Cal.add(now, days: 1))
        let d = Cal.date(o.day)
        let day = o.day == todayKey ? "今天" : o.day == tomorrow ? "明天" : "周" + Cal.dayNames[Cal.weekday(d)]
        return day + " " + Cal.hm(o.start)
    }
}

/// 本周时间进度条：已做 / 排了
struct TimeBar: View {
    var done: Int
    var planned: Int
    var color: Color
    var body: some View {
        let f = planned > 0 ? min(1, Double(done) / Double(planned)) : 0
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("时间").font(V4Font.meta).foregroundStyle(V4.t2)
                Spacer()
                Text("\(Cal.dur(done)) / \(Cal.dur(planned))").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(V4.ink)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(V4.soft)
                    Capsule().fill(color).frame(width: max(f > 0 ? 6 : 0, g.size.width * f))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本周时间 已做 \(Cal.dur(done))，排了 \(Cal.dur(planned))")
        .accessibilityIdentifier("goal.weekTime")
    }
}

/// 近 6 周每周成果次数，虚线是这个阶段的每周目标
struct GoalHistoryChart: View {
    var history: [(label: String, count: Int, current: Bool)]
    var target: Int
    var color: Color
    var body: some View {
        Chart {
            ForEach(Array(history.enumerated()), id: \.offset) { _, h in
                BarMark(x: .value("周", h.label), y: .value("次数", h.count))
                    .foregroundStyle(h.current ? color : color.opacity(0.45))
                    .cornerRadius(4)
                    .annotation(position: .top, spacing: 2) {
                        if h.count > 0 { Text("\(h.count)").font(.system(size: 10)).foregroundStyle(V4.t2) }
                    }
            }
            if target > 0 {
                RuleMark(y: .value("目标", target))
                    .foregroundStyle(V4.t3)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { _ in AxisValueLabel().font(.system(size: 10)) }
        }
        .frame(height: 110)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("近 6 周成果：" + history.map { "\($0.label) \($0.count) 次" }.joined(separator: "，"))
        .accessibilityIdentifier("goal.history")
    }
}

/// 一条完成记录：日期、做了什么、感受、写的一句
struct GoalRecordRow: View {
    var c: Completion
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            let d = Cal.date(c.day)
            Text("\(Cal.month(d))/\(Cal.dayNumber(d))").font(.system(size: 12)).monospacedDigit().foregroundStyle(V4.t3)
                .frame(width: 36, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(c.title.isEmpty ? "记了一次" : c.title).font(.system(size: 14.5)).foregroundStyle(V4.ink).lineLimit(1)
                    if c.countsForOutcome {
                        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(V4.brand)
                            .accessibilityLabel("算进成果")
                    }
                }
                if let note = c.note, !note.isEmpty {
                    Text(note).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            if let f = c.feeling, let feel = Feeling.all.first(where: { $0.value == f }) {
                Text(feel.emoji).font(.system(size: 16)).accessibilityLabel(feel.label)
            }
            if let m = c.minutes {
                Text(Cal.dur(m)).font(.system(size: 12)).monospacedDigit().foregroundStyle(V4.t2).padding(.top, 2)
            }
        }
        .padding(.vertical, 8)
    }
}
