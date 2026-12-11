import SwiftUI

/// 「今天」页 · 第 8 版（照 Tiimo）：玻璃小按钮 + 大号衬线星期 + 周条 + 随时 / 早上 / 白天 / 晚上 可收起分组。
/// 有截止日期、还没排时间的事永远在最上面的「随时」里，不会丢。完成的事留在原位划掉。
struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var dayOffset = 0
    @State private var showRules = false
    @State private var compactDate = false
    @Namespace private var weekNS
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = V4Font.todayTitleSize

    var body: some View {
        TimelineView(.everyMinute) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    topBar
                    weekStrip
                    if store.practiceGoal != nil {
                        practiceCard
                    }
                    if store.data.isEmpty {
                        EmptyStart()
                    } else {
                        VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                            DayTimeline(date: date, primary: true)
                        }
                    }
                }
                .padding(.horizontal, V4.pad)
                .padding(.top, -2)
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


    private var topBar: some View {
        HStack(spacing: 8) {
            titleRow
            Spacer(minLength: 0)
            RoundButton(symbol: "plus", label: "快速收集") {
                router.sheet = .task(TaskItem(title: "", list: .inbox))
            }
            if !isToday {
                RoundButton(symbol: "arrow.uturn.backward", label: "回到今天") {
                    withAnimation(Anim.smooth) { dayOffset = 0 }
                }
            }
            RoundButton(symbol: "gearshape", label: "设置") { router.sheet = .settings }
                .accessibilityIdentifier("today.settings")
        }
    }

    private var titleRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { weekday; dateAndClock }
            VStack(alignment: .leading, spacing: 3) { weekday; dateAndClock }
        }
    }

    private var weekday: some View {
        Text("周" + Cal.dayNames[Cal.weekday(date)])
            .font(.system(size: titleSize, weight: .medium, design: .serif)).foregroundStyle(V4.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var dateAndClock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Cal.md(date)).font(.subheadline).foregroundStyle(V4.ink)
            if isToday {
                Text("现在 " + Cal.hm(Cal.minute(store.now)))
                    .font(.caption).monospacedDigit().foregroundStyle(V4.brandInk)
            }
        }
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


    private var practiceCard: some View {
        VStack(spacing: 0) {
            if let goal = store.practiceGoal {
                practice(goal)
            }
        }
        .modifier(V8CardMod(radius: 18))
    }

    private func practice(_ g: Goal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { showRules.toggle() } label: {
                HStack(spacing: 10) {
                    Glyph(emoji: g.emoji, tint: V4.brandSoft, size: V4.taskGlyph)
                    Text("今日精进 · \(g.practiceTheme)").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(V4.ink).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(V4.t2)
                        .rotationEffect(.degrees(showRules ? 0 : -90))
                }
                .padding(.horizontal, 11).frame(minHeight: V4.touchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("practice.rules")
            Collapsible(open: showRules) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(g.practiceRules.enumerated()), id: \.offset) { i, r in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(i + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.brandInk).frame(width: 14)
                            Text(r).font(.system(size: 14)).foregroundStyle(V4.ink)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 12)
            }
        }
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
                Button { router.sheet = .editGoal(Goal(title: "")) } label: { ListRow(title: "2  加一个目标", subtitle: "分阶段，再给它绑每周的时间") }.buttonStyle(.plain)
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
