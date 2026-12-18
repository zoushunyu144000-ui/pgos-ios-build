import SwiftUI

/// 计划页：上面切「本周 / 目标」。本周是 Build 33 重做的周日历（对标苹果日历）。
struct PlanView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    /// 周日历现在显示的第一天（nil = 默认：7 天模式是本周一，3 天模式是今天）
    @State private var firstDay: Date?

    var body: some View {
        @Bindable var router = router
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ModeSwitch(goals: $router.planGoals)
                Spacer()
                if !router.planGoals {
                    RoundButton(symbol: "plus", label: "加约定") {
                        let shown = firstDay ?? Cal.cal.startOfDay(for: store.now)
                        let todayShown = Cal.cal.isDate(shown, inSameDayAs: store.now) || firstDay == nil
                        let d = todayShown ? Cal.cal.startOfDay(for: store.now) : shown
                        let s = Cal.cal.isDate(d, inSameDayAs: store.now)
                            ? max(store.data.awakeStart, min(20 * 60, ((Cal.minute(store.now) + 59) / 60) * 60))
                            : min(23 * 60, store.data.awakeStart)
                        router.sheet = .appointment(Appointment(title: "", day: Cal.key(d), start: s, end: s + 60))
                    }
                } else {
                    RoundButton(symbol: "plus", label: "新目标") { router.sheet = .editGoal(Goal(title: "")) }
                }
            }
            .padding(.horizontal, V4.pad).padding(.top, 8)
            if router.planGoals {
                ScrollView {
                    VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                        GoalsList()
                        HabitsSection()
                    }
                        .padding(.horizontal, V4.pad).padding(.top, 14).padding(.bottom, V4.navigationClearance)
                }
                .scrollIndicators(.hidden)
            } else {
                WeekCalendar(firstDay: $firstDay)
            }
        }
    }
}

struct ModeSwitch: View {
    @Binding var goals: Bool
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { g in
                Button { withAnimation(Anim.quick) { goals = g } } label: {
                    Text(g ? "目标" : "本周").font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(goals == g ? V4.ink : V4.t3)
                        .frame(width: 56, height: 30)
                        .background(goals == g ? V4.card : Color.clear, in: Capsule())
                        .frame(minHeight: V4.touchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(V4.soft).frame(height: 36) }
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(Palette.fixed.blockColor(), "固定")
            item(Palette.life.blockColor(), "生活")
            item(Palette.goal(0).blockColor(), "目标")
            item(Palette.appt.blockColor(), "约定")
            item(Palette.task.blockColor(), "事项")
            Text("留白为空闲")
        }
        .font(.system(size: 11)).foregroundStyle(V4.t2).frame(maxWidth: .infinity)
        .accessibilityIdentifier("plan.weekLegend")
    }
    private func item(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10); Text(t) }
    }
}

/// 周视图块里的小图标
struct WeekEmoji: View {
    var emoji: String
    var size: CGFloat
    var body: some View {
        if let img = Emoji3D.image(emoji) {
            Image(uiImage: img).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
        } else {
            Text(emoji).font(.system(size: size * 0.85))
        }
    }
}
