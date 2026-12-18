import SwiftUI

/// 「今天」页 · 第 9 版：大号星期 + 周条 + 一天概览条 + 一条竖线的时间轴 + 底部「随时做」。
/// 有截止日期、还没排时间的事放在底部「随时做」里，不会丢。完成的事留在原位划掉。
struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var dayOffset = 0
    @State private var compactDate = false
    @Namespace private var weekNS
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = V4Font.todayTitleSize

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    topBar
                    weekStrip
                        .padding(.vertical, 4)
                        .background(V4.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    if store.data.isEmpty {
                        EmptyStart()
                    } else {
                        VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                            // Build 36：习惯打卡和今天的结果（未来的日子不显示）
                            if dayOffset <= 0 { TodayChecks(date: date) }
                            DayTimeline(date: date, primary: true, refresh: ctx.date)
                        }
                    }
                }
                .padding(.horizontal, V4.pad)
                .padding(.top, 6)
                .padding(.bottom, V4.navigationClearance)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 115
            } action: { _, compact in compactDate = compact }
            .safeAreaInset(edge: .top, spacing: 0) {
                if compactDate {
                    Text("周" + Cal.dayNames[Cal.weekday(date)] + " · " + Cal.md(date))
                        .font(.subheadline.weight(.medium)).foregroundStyle(V4.ink)
                        .padding(.vertical, 7).frame(maxWidth: .infinity)
                        .background(V4.bg)
                }
            }
        }
    }

    private var date: Date { Cal.add(Cal.cal.startOfDay(for: store.now), days: dayOffset) }
    private var isToday: Bool { dayOffset == 0 }

    // MARK: 顶部


    /// 第一行：大号「周五」+ 日期 + 心情，右边是按钮；第二行：现在几点、还空多少。两行分开，不挤。
    private var topBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    weekday
                    Text(Cal.md(date)).font(.title3).foregroundStyle(V4.t2).lineLimit(1)
                }
                MoodButton(day: Cal.key(date))
                Spacer(minLength: 0)
                if !isToday {
                    RoundButton(symbol: "arrow.uturn.backward", label: "回到今天") {
                        withAnimation(Anim.smooth) { dayOffset = 0 }
                    }
                }
                RoundButton(symbol: "plus", label: "快速收集") {
                    router.sheet = .task(TaskItem(title: "", list: .inbox))
                }
                RoundButton(symbol: "gearshape", label: "设置") { router.sheet = .settings }
                    .accessibilityIdentifier("today.settings")
            }
            // Build 32：「现在在做」靠左跟在日期下面，不再孤零零挂在右边
            HStack(spacing: 10) {
                // Build 29：临时做什么，点一下开始记时间
                if isToday && store.data.focus == nil && store.data.doing == nil && !store.data.isEmpty {
                    Button { router.sheet = .doing } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "record.circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(V4.brand)
                            Text("现在在做什么？").foregroundStyle(V4.t2)
                        }
                        .font(.system(size: 14, weight: .medium))
                        .padding(.leading, 10).padding(.trailing, 12).frame(height: 30)
                        .background(V4.card, in: Capsule())
                        .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("现在在做…")
                    .accessibilityIdentifier("today.doing")
                }
                // Build 31：「空闲还剩」只在下面的概览条上写一次；这里不再重复现在几点（手机顶上就有）
                if store.data.isEmpty || store.day(date).items.isEmpty {
                    Text(freeText).foregroundStyle(V4.t2)
                }
                Spacer(minLength: 0)
            }
            .font(.subheadline).monospacedDigit().lineLimit(1)
        }
    }

    private var weekday: some View {
        Text("周" + Cal.dayNames[Cal.weekday(date)])
            .font(.system(size: titleSize, weight: .medium, design: .serif)).foregroundStyle(V4.ink)
            .accessibilityAddTraits(.isHeader)
    }

    /// 这一天还剩多少空闲（今天从现在算起）
    private var freeText: String {
        let items = store.day(date).items
        let nowMin = Cal.minute(store.now)
        let free = Schedule.gaps(items, awake: store.awake, min: 1).reduce(0) { total, gap in
            total + max(0, gap.1 - max(gap.0, isToday ? nowMin : 0))
        }
        return free > 0 ? (isToday ? "空闲还剩 " : "空闲 ") + Cal.dur(free) : "排满了"
    }

    private var weekStrip: some View {
        let mon = Cal.monday(of: date)
        let today = Cal.key(store.now)
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = Cal.add(mon, days: i)
                let k = Cal.key(d)
                let sel = k == Cal.key(date)
                Button {
                    withAnimation(Anim.smooth) {
                        dayOffset = Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: store.now), to: d).day ?? 0
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(Cal.dayNames[i]).font(.system(size: 11, weight: .medium)).foregroundStyle(V4.t2)
                        Text("\(Cal.dayNumber(d))").font(.system(size: 18, weight: .regular, design: .serif))
                            .foregroundStyle(sel ? V4.ink : V4.weekNum)
                        Circle().fill(k == today ? V4.brand : Color.clear).frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity).frame(height: V4.dayCellHeight)
                    .background {
                        if sel {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(V4.weekSel)
                                .matchedGeometryEffect(id: "daySel", in: weekNS)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day.\(i)")
                .accessibilityLabel("周\(Cal.dayNames[i]) \(Cal.dayNumber(d)) 日\(k == today ? "，今天" : "")")
            }
        }
        .padding(.horizontal, -2)
    }
}

/// 第一次打开：三步开始，或先看示例
struct EmptyStart: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("先把你的一周搭起来").font(V4Font.h1).foregroundStyle(V4.ink).padding(.top, 12)
            Text("数据只存在这台手机上。").font(V4Font.meta).foregroundStyle(V4.t2)
            Group16 {
                Button { router.sheet = .template } label: { ListRow(title: "1  设好正常的一周", subtitle: "上班、上课、吃饭睡觉这些固定时间") }.buttonStyle(.plain)
                Divider()
                Button { router.sheet = .editGoal(Goal(title: "")) } label: { ListRow(title: "2  加一个目标", subtitle: "分阶段，排进每周") }.buttonStyle(.plain)
                Divider()
                Button { router.sheet = .task(TaskItem(title: "", list: .inbox)) } label: { ListRow(title: "3  记下要做的事", subtitle: "可以写截止日期") }.buttonStyle(.plain)
            }
            PillButton(title: "先载入示例看看", kind: .secondary) {
                store.loadSample()
                router.say("已载入示例数据，可在设置里清空", store: store, undoable: false)
            }
        }
    }
}
