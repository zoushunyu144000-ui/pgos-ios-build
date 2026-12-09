import SwiftUI

/// 回顾：全部从真实完成记录、计时记录和本周安排算出来，不写死
struct ReviewView: View {
    @Environment(AppStore.self) private var store
    @State private var weekOffset = 0

    var body: some View {
        let mon = store.monday(offset: weekOffset)
        let mk = Cal.key(mon), ek = Cal.key(Cal.add(mon, days: 7))
        let week = store.week(offset: weekOffset)
        let comps = store.data.completions.filter { $0.day >= mk && $0.day < ek }
        let entries = store.data.entries.filter { e in let k = Cal.key(e.startedAt); return k >= mk && k < ek }
        let growPlanned = week.flatMap(\.items).filter { $0.kind == .grow }
        let growDone = growPlanned.filter { store.isDone($0.key) }
        let focusMin = entries.reduce(0) { $0 + $1.seconds } / 60
        let weekTitle: String = weekOffset == 0 ? "本周" : weekOffset == -1 ? "上周" : "\(Cal.md(mon))起"
        ScrollView {
            VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                HStack {
                    Text("回顾").font(V4Font.title).foregroundStyle(V4.ink)
                    Spacer()
                    RoundButton(symbol: "chevron.left", label: "上一周") { weekOffset -= 1 }
                    Text(weekTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.ink)
                    RoundButton(symbol: "chevron.right", label: "下一周") { weekOffset += 1 }
                        .disabled(weekOffset >= 0)
                        .opacity(weekOffset >= 0 ? 0.45 : 1)
                }

                Text(insight(comps: comps.count, growDone: growDone.count, growAll: growPlanned.count, focus: focusMin))
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(V4.ink)

                HStack(spacing: 10) {
                    stat("\(comps.count)", "完成")
                    stat(growPlanned.isEmpty ? "–" : "\(growDone.count)/\(growPlanned.count)", "目标时间")
                    stat(focusMin >= 60 ? String(format: "%.1f", Double(focusMin) / 60) : "\(focusMin)", focusMin >= 60 ? "专注小时" : "专注分钟")
                }

                distribution(week: week, comps: comps)

                if !store.activeGoals.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CapTitle(text: "每天有没有做到")
                        Group16 {
                            ForEach(Array(store.activeGoals.enumerated()), id: \.element.id) { i, g in
                                if i > 0 { Divider() }
                                let p = Palette.goal(g.color)
                                HStack(spacing: 10) {
                                    Text(g.emoji).font(.system(size: 15))
                                    Text(g.title).font(.system(size: 14)).foregroundStyle(V4.ink).lineLimit(2)
                                    Spacer(minLength: 6)
                                    HStack(spacing: 5) {
                                        ForEach(0..<7, id: \.self) { d in
                                            let k = Cal.key(Cal.add(mon, days: d))
                                            let hit = comps.contains { $0.goalID == g.id && $0.day == k }
                                            Circle().fill(hit ? p.dotColor() : V4.soft).frame(width: 9, height: 9)
                                        }
                                    }
                                    if let st = g.activeStage, st.weeklyTarget > 0 {
                                        Text("\(store.outcomeCount(goal: g, weekOffset: weekOffset))/\(st.weeklyTarget)")
                                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(p.inkColor()).frame(width: 30, alignment: .trailing)
                                    }
                                }
                                .frame(minHeight: 46)
                            }
                        }
                        Text("圆点 = 那天做过这个目标；右边 = 本周成果。阶段验收在目标页由你确认。").font(V4Font.meta).foregroundStyle(V4.t3)
                    }
                }

                let missed = growPlanned.filter { !store.isDone($0.key) && $0.day < Cal.key(store.now) }
                if !missed.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CapTitle(text: "没做成的目标时间")
                        Group16 {
                            ForEach(Array(missed.prefix(8).enumerated()), id: \.element.id) { i, o in
                                if i > 0 { Divider() }
                                ListRow(title: o.title, subtitle: "周\(Cal.dayNames[Cal.weekday(Cal.date(o.day))]) \(Cal.hm(o.start))–\(Cal.hm(o.end))\(o.trimmedBy.map { " · 被\($0)占用" } ?? "")", showChevron: false)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8).padding(.bottom, V4.navigationClearance)
        }
        .scrollIndicators(.hidden)
    }

    private func insight(comps: Int, growDone: Int, growAll: Int, focus: Int) -> String {
        if comps == 0 { return "这周还没有完成记录。做完一件就点一下勾，回顾会自己算出来。" }
        if growAll > 0 && growDone * 2 < growAll { return "这周完成了 \(comps) 件，但目标时间只做到 \(growDone)/\(growAll)，看看是哪几段被占了。" }
        return "这周完成了 \(comps) 件，目标时间做到 \(growDone)/\(growAll)\(focus > 0 ? "，专注了 \(Cal.dur(focus))" : "")。"
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(V4Font.num(26)).foregroundStyle(V4.ink).monospacedDigit()
            Text(t).font(V4Font.meta).foregroundStyle(V4.t2)
        }
        .padding(V4.cardInset).frame(maxWidth: .infinity, alignment: .leading).v4Card(V4.panelRadius)
    }

    /// 时间分布：这周的安排（计划）按类别；空闲 = 清醒时间里没安排的部分
    private func distribution(week: [(date: Date, items: [Occ], issues: [Issue])], comps: [Completion]) -> some View {
        var parts: [(String, Color, Int)] = []
        let all = week.flatMap(\.items)
        func sum(_ k: OccKind) -> Int { all.filter { $0.kind == k }.reduce(0) { $0 + $1.minutes } }
        parts.append(("固定", Palette.fixed.blockColor(), sum(.fixed)))
        parts.append(("生活", V4.lifeFill, sum(.life)))
        for g in store.activeGoals {
            let m = all.filter { $0.kind == .grow && $0.goalID == g.id }.reduce(0) { $0 + $1.minutes }
            if m > 0 { parts.append((g.title.count > 6 ? String(g.title.prefix(6)) : g.title, Palette.goal(g.color).blockColor(), m)) }
        }
        parts.append(("约定和事项", Palette.appt.blockColor(), sum(.appt) + sum(.task)))
        let free = week.reduce(0) { acc, d in acc + Schedule.gaps(d.items, awake: store.awake, min: 15).reduce(0) { $0 + $1.1 - $1.0 } }
        parts.append(("空闲", V4.soft, free))
        let total = max(1, parts.reduce(0) { $0 + $1.2 })
        let shown = parts.filter { $0.2 > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            CapTitle(text: "这周的时间怎么分")
            VStack(alignment: .leading, spacing: 12) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(shown, id: \.0) { p in
                            Rectangle().fill(p.1).frame(width: max(2, geo.size.width * CGFloat(p.2) / CGFloat(total) - 2))
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 12)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                    ForEach(shown, id: \.0) { p in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(p.1).frame(width: 10, height: 10)
                                .overlay(p.0 == "空闲" ? RoundedRectangle(cornerRadius: 2).strokeBorder(V4.dash, lineWidth: 0.5) : nil)
                            Text(p.0).foregroundStyle(V4.ink).lineLimit(1)
                            Text(Cal.dur(p.2)).foregroundStyle(V4.t2)
                        }
                        .font(.system(size: 12.5))
                    }
                }
                Text("按这周的安排计算；用专注计时的部分以实际为准记在完成里。").font(V4Font.meta).foregroundStyle(V4.t3)
            }
            .padding(14).v4Card(16)
        }
    }
}
