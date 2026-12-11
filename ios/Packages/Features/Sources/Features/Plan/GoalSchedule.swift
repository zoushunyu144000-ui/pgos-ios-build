import SwiftUI

/// 把一个目标排进一周：每周固定几天 / 每天 / 只排这周。
/// 前两种写进正常周（以后每周自动出现），第三种只在这周放几件事，不改正常周。
struct GoalScheduleSheet: View {
    var goalID: UUID
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case weekly, daily, thisWeek
        var id: String { rawValue }
        var title: String {
            switch self {
            case .weekly: "每周固定几天"
            case .daily: "每天"
            case .thisWeek: "只排这周"
            }
        }
    }

    @State private var mode: Mode = .weekly
    @State private var days: [Int] = [0, 2, 4]
    @State private var start = 7 * 60
    @State private var minutes = 30

    private var pickedDays: [Int] { mode == .daily ? Array(0...6) : days }

    /// 这周还没过去的日子（今天及以后）
    private var weekDaysLeft: [Int] { Array(Cal.weekday(store.now)...6) }

    /// 这个时段在哪些天和正常周里已有的安排撞上
    private var clashDays: [Int] {
        guard mode != .thisWeek else { return [] }
        let end = start + minutes
        return pickedDays.filter { d in
            store.data.blocks.contains { b in
                b.days.contains(d) && b.start < end && start < b.end && b.kind != .life
            }
        }
    }

    var body: some View {
        if let g = store.goal(goalID) {
            let valid = !pickedDays.isEmpty && start + minutes <= 24 * 60
            SheetFrame(title: "排进每周", trailing: ("保存", { save(g) }, valid)) {
                Form {
                    Section {
                        HStack(spacing: 10) {
                            Text(g.emoji).font(.system(size: 22))
                            Text(g.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(V4.ink).lineLimit(1)
                        }
                        Picker("怎么排", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("goalSchedule.mode")
                    } footer: {
                        Text(mode == .thisWeek ? "只在这周放几次，下周不会再出现。" : "写进正常周，以后每周这个时候自动排上。")
                    }.v4Row()

                    if mode != .daily {
                        Section(mode == .thisWeek ? "这周哪几天" : "每周哪几天") {
                            DayPicker(days: $days)
                            if mode == .thisWeek, days.contains(where: { !weekDaysLeft.contains($0) }) {
                                Text("已经过去的日子会跳过").font(V4Font.meta).foregroundStyle(V4.t2)
                            }
                        }.v4Row()
                    }

                    Section("什么时候，做多久") {
                        DatePicker("开始", selection: minuteBinding($start), displayedComponents: .hourAndMinute)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                                    Button { withAnimation(Anim.quick) { minutes = m } } label: {
                                        Text(Cal.dur(m)).font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(minutes == m ? Color.white : V4.ink)
                                            .padding(.horizontal, 12).frame(height: 34)
                                            .background(minutes == m ? V4.brand : V4.soft, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("goalSchedule.dur.\(m)")
                                }
                            }
                        }
                        if start + minutes > 24 * 60 {
                            Text("结束时间过了半夜，换早一点").font(V4Font.meta).foregroundStyle(V4.warn)
                        }
                    }.v4Row()

                    Section {
                        Text(summary).font(V4Font.body).foregroundStyle(V4.ink)
                        if !clashDays.isEmpty {
                            Text("\(clashDays.map { "周" + Cal.dayNames[$0] }.joined(separator: "、"))这个时段已有安排，保存后两件会重叠，可以换个时间。")
                                .font(V4Font.meta).foregroundStyle(V4.warn)
                        }
                    }.v4Row()
                }
            }
        } else {
            SheetFrame(title: "排进每周") { Text("这个目标已经不在了").foregroundStyle(V4.t2) }
        }
    }

    private var summary: String {
        let time = "\(Cal.hm(start))–\(Cal.hm(start + minutes))"
        switch mode {
        case .daily: return "每天 \(time)，每周共 \(Cal.dur(minutes * 7))"
        case .weekly: return "\(Cal.daysText(days)) \(time)，每周共 \(Cal.dur(minutes * days.count))"
        case .thisWeek:
            let left = days.filter { weekDaysLeft.contains($0) }
            return left.isEmpty ? "这周剩下的日子里没有选中的天" : "这周 \(left.map { "周" + Cal.dayNames[$0] }.joined(separator: "、")) \(time)"
        }
    }

    private func save(_ g: Goal) {
        let short = g.title.count > 8 ? String(g.title.prefix(8)) : g.title
        switch mode {
        case .weekly, .daily:
            store.saveBlock(TemplateBlock(kind: .grow, title: short, emoji: g.emoji, days: pickedDays,
                                          start: start, end: start + minutes, goalID: g.id))
            router.say("排好了，以后每周自动出现", store: store)
        case .thisWeek:
            let mon = Cal.monday(of: store.now)
            var ok = 0, busy = 0
            for d in days.sorted() where weekDaysLeft.contains(d) {
                let task = TaskItem(title: short, emoji: g.emoji, list: .next, goalID: g.id)
                if store.scheduleTask(task, day: Cal.key(Cal.add(mon, days: d)), start: start, minutes: minutes) { ok += 1 } else { busy += 1 }
            }
            router.say(busy == 0 ? "这周排上了 \(ok) 次" : "排上 \(ok) 次，\(busy) 天那个时间已有安排没排", store: store)
        }
        dismiss()
    }
}
