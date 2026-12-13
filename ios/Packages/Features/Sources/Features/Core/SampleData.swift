import Foundation

/// 示例数据：和交互原型同一套内容，日期按当前这周推算。只在用户点「载入示例」或截图时用。
enum SampleData {
    static func make(now: Date) -> AppData {
        func t(_ h: Int, _ m: Int = 0) -> Int { h * 60 + m }
        let mon = Cal.monday(of: now)
        func day(_ i: Int) -> String { Cal.key(Cal.add(mon, days: i)) }
        var d = AppData()
        d.direction = Direction(year: Cal.year(now) + 1, text: "稳定输出，清楚表达，持续学习")

        let speak = Goal(title: "能在 50 人面前自然演讲", area: "表达", due: "明年年底前", why: "工作和副业都需要讲清楚", emoji: "🎤", color: 0, priority: 0,
                         stages: [Stage(title: "克服上台紧张", months: "10 – 11 月", status: .accepted),
                                  Stage(title: "结构化表达基本功", months: "12 月", status: .active, weeklyOutcome: "录 5 段 3 分钟练习", weeklyTarget: 5,
                                        criteria: "能用总分总讲清一件事；录满 12 段；俱乐部发言一次"),
                                  Stage(title: "即兴演讲", months: "1 – 2 月", weeklyOutcome: "每天 1 道即兴题", weeklyTarget: 7),
                                  Stage(title: "50 人场合实战", months: "3 月起")],
                         practiceTheme: "公开表达", practiceRules: ["先说结论，再说理由", "一句话只讲一件事", "停顿比口头禅好"])
        let read = Goal(title: "一年读完 24 本书", area: "学习", due: "今年年底前", emoji: "📖", color: 1, priority: 1,
                        stages: [Stage(title: "第 1 – 12 本", months: "1 – 6 月", status: .accepted), Stage(title: "第 13 – 18 本", months: "7 – 9 月", status: .accepted),
                                 Stage(title: "读《原则》等 6 本", months: "10 – 12 月", status: .active, weeklyOutcome: "读完 3 章", weeklyTarget: 3)])
        let app = Goal(title: "独立做出一个 iOS 小 App", area: "事业", due: "明年 6 月前", emoji: "💻", color: 2, priority: 2,
                       stages: [Stage(title: "做出第一个页面", months: "12 月", status: .active, weeklyOutcome: "完成首页布局", weeklyTarget: 1),
                                Stage(title: "做完 3 个页面", months: "1 月"), Stage(title: "接入数据", months: "2 – 3 月"), Stage(title: "上架", months: "5 月")])
        let shop = Goal(title: "副业小店月入 3000", area: "财务", due: "明年年底前", emoji: "🏪", color: 3, priority: 3,
                        stages: [Stage(title: "开店", months: "9 – 10 月", status: .accepted), Stage(title: "整理货品、上新", months: "11 – 12 月", status: .active, weeklyOutcome: "上新 3 款", weeklyTarget: 3),
                                 Stage(title: "稳定月入 3000", months: "明年")])
        let jp = Goal(title: "考过日语 N2", area: "学习", due: "明年 7 月", emoji: "🇯🇵", color: 5, priority: 4, status: .paused, pausedNote: "先把演讲练起来",
                      stages: [Stage(title: "N2 词汇", months: "11 – 12 月", status: .active, weeklyOutcome: "每天 30 个词", weeklyTarget: 7)])
        d.goals = [speak, read, app, shop, jp].map { g in
            // 示例：当前阶段到本月底（演讲那个精确到日），后面的阶段每个往后推 2 个月
            var g = g
            guard let ai = g.activeIndex else { return g }
            for i in ai..<g.stages.count {
                let m = Cal.cal.date(byAdding: .month, value: (i - ai) * 2, to: now) ?? now
                g.stages[i].endDate = Stage.monthEnd(year: Cal.year(m), month: Cal.month(m))
                g.stages[i].endByMonth = true
            }
            if g.title.hasPrefix("能在") {
                g.stages[ai].endDate = Cal.add(Cal.cal.startOfDay(for: now), days: 9)
                g.stages[ai].endByMonth = false
            }
            return g
        }

        // 示例心情：这周已过去的几天
        var moods: [String: DayMood] = [:]
        for (i, sc) in [4, 3, 5, 4, 2, 4, 5].enumerated() where Cal.add(mon, days: i) < Cal.cal.startOfDay(for: now) {
            moods[day(i)] = DayMood(score: sc, at: Cal.add(mon, days: i))
        }
        d.moods = moods

        let wd = [0, 1, 2, 3, 4], we = [5, 6], all = [0, 1, 2, 3, 4, 5, 6]
        d.blocks = [
            TemplateBlock(kind: .fixed, title: "上班", emoji: "💼", days: wd, start: t(9), end: t(18)),
            TemplateBlock(kind: .fixed, title: "英语课", emoji: "💬", days: [1, 3], start: t(19, 30), end: t(21)),
            TemplateBlock(kind: .fixed, title: "羽毛球", emoji: "🏸", days: [5], start: t(16), end: t(18)),
            TemplateBlock(kind: .life, title: "早餐 · 通勤", emoji: "☕️", days: wd, start: t(7, 40), end: t(9)),
            TemplateBlock(kind: .life, title: "通勤 · 晚饭", emoji: "🍜", days: wd, start: t(18), end: t(19)),
            TemplateBlock(kind: .life, title: "早餐", emoji: "☕️", days: we, start: t(8), end: t(9)),
            TemplateBlock(kind: .life, title: "午饭", emoji: "🍜", days: we, start: t(12), end: t(13)),
            TemplateBlock(kind: .life, title: "晚饭", emoji: "🍜", days: we, start: t(18), end: t(19)),
            TemplateBlock(kind: .life, title: "洗漱 · 休息", emoji: "🌙", days: all, start: t(22), end: t(23)),
            TemplateBlock(kind: .grow, title: "晨间表达练习", emoji: "🎤", days: wd, start: t(7), end: t(7, 40), goalID: speak.id),
            TemplateBlock(kind: .grow, title: "睡前阅读", emoji: "📖", days: all, start: t(21, 30), end: t(22), goalID: read.id),
            TemplateBlock(kind: .grow, title: "学做 App", emoji: "💻", days: we, start: t(9), end: t(11), goalID: app.id),
            TemplateBlock(kind: .grow, title: "小店经营", emoji: "🏪", days: [6], start: t(14), end: t(16), goalID: shop.id),
        ]
        d.appointments = [
            Appointment(title: "牙医复查", emoji: "🦷", day: day(2), start: t(19), end: t(19, 30)),
            Appointment(title: "演讲俱乐部", emoji: "💬", day: day(2), start: t(19, 30), end: t(20, 30)),
            Appointment(title: "体检", emoji: "🩺", day: day(3), start: t(10), end: t(11)),
            Appointment(title: "朋友聚餐", emoji: "🍲", day: day(4), start: t(18, 30), end: t(22)),
            Appointment(title: "家庭聚餐", emoji: "🏠", day: day(6), start: t(15), end: t(18)),
        ]
        var deadline = Cal.add(mon, days: 4)
        deadline = Cal.cal.date(bySettingHour: 23, minute: 59, second: 0, of: deadline) ?? deadline
        d.tasks = [
            TaskItem(title: "确认分享会场地", why: "认识更多爱读书的朋友", emoji: "📍", list: .next, deadline: deadline, day: day(2), start: t(21), end: t(21, 15), estimate: 15,
                     steps: [Step(title: "问图书馆有没有空", done: true), Step(title: "看场地照片"), Step(title: "回复大家")]),
            TaskItem(title: "交电费", emoji: "⚡️", list: .next, deadline: deadline, estimate: 5),
            TaskItem(title: "取快递", emoji: "📦", list: .next, estimate: 5),
            TaskItem(title: "周末去看展", emoji: "🖼️", list: .inbox),
            TaskItem(title: "房东：维修时间", emoji: "🔧", list: .waiting),
            TaskItem(title: "学摄影", emoji: "📷", list: .inbox),
        ]
        return d
    }
}
