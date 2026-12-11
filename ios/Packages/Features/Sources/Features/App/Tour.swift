import SwiftUI

/// 录屏用的自动演示（启动参数 -pg.tour，只在云端录视频时打开，平时不会出现）：
/// 按顺序走一遍所有页面和面板，顶上一行字说明这一步在演示什么。
/// 动作都走 App 里真实的数据方法（完成、撤销、专注、新建事项……），不是假画面。
@MainActor
enum Tour {
    static func run(_ s: AppStore, _ r: Router) async {
        func wait(_ sec: Double) async { try? await Task.sleep(for: .seconds(sec)) }
        func say(_ t: String) { withAnimation { r.tourCaption = t } }
        func open(_ route: SheetRoute, _ t: String, _ sec: Double = 3) async {
            if r.sheet != nil { r.sheet = nil; await wait(0.9) }
            say(t); r.sheet = route; await wait(sec)
        }
        func close() async { r.sheet = nil; await wait(0.9) }
        func tab(_ x: AppTab, _ t: String, _ sec: Double = 3) async {
            if r.sheet != nil { await close() }
            say(t); withAnimation { r.tab = x }; await wait(sec)
        }

        await wait(1.5)
        await tab(.today, "1 今天：按上午 / 下午 / 晚上排，含目标时间、约定、生活必需、空闲", 4)

        let items = s.day(s.now).items
        if let t = items.first(where: { $0.kind == .task }) {
            say("2 勾选完成一件事项（提示条可撤销）")
            s.complete(t, minutes: nil, countsForOutcome: false)
            r.say("已完成：\(t.title)", store: s)
            await wait(3)
            say("3 点提示条里的撤销：按变更记录准确还原")
            if let id = s.data.changes.first?.id { s.undo(id); r.toast = ToastMsg(text: "已撤销", undo: nil) }
            await wait(3)
        }
        if let g = items.first(where: { $0.kind == .grow }) {
            await open(.occ(g), "4 点开一段目标时间：看详情、开始专注、改时间")
            await close()
            say("5 专注计时（真实开始时间存在本地）")
            s.startFocus(g); r.showFocus = true
            await wait(4)
            say("6 结束专注：问一次算不算本周成果")
            r.showFocus = false
            await wait(1)
            s.finishFocus(countsForOutcome: true)
            r.say("专注结束，已记入本周成果", store: s)
            await wait(3)
        }

        await tab(.plan, "7 计划 · 本周：周看板 7 列真实比例，虚线是 1 小时以上空闲", 4)
        await open(.appointment(Appointment(title: "朋友聚餐", day: Cal.key(s.now), start: 19 * 60, end: 21 * 60)),
                   "8 加约定：只加在这一天，不改正常的一周")
        await open(.template, "9 正常的一周（固定周模板）：固定行程 / 生活必需 / 目标时间")
        if let b = s.data.blocks.first {
            await open(.block(b), "10 编辑一段模板：星期几、起止时间、绑定目标")
        }
        await close()
        say("11 计划 · 目标：长期方向、目标卡、阶段进度")
        withAnimation { r.planGoals = true }
        await wait(4)
        if let g = s.activeGoals.first {
            await open(.goal(g.id), "12 目标详情：本周成果 n/m、阶段验收（只能你确认）、每周时间", 5)
            await open(.editGoal(g), "13 编辑目标：月度阶段、练习规则")
        }
        await open(.direction, "14 长期方向")
        say("15 目标不再强制归入人生领域，可直接创建、拆阶段并分配每周时间")
        await wait(2)
        await open(.paused, "16 已暂停的目标（暂停后它的时间自动空出来）")

        await tab(.lists, "17 清单：一行收集、有截止的单独列出、四个清单", 3)
        say("18 收集一件新事项（带截止日期）")
        let nt = TaskItem(title: "整理年度照片", deadline: Cal.add(s.now, days: 3), estimate: 60)
        s.saveTask(nt)
        r.say("已收进收集箱：\(nt.title)", store: s)
        await wait(3)
        await open(.task(nt), "19 事项编辑：截止日期和「什么时候做」分开；帮我找一段空闲", 4)

        await tab(.review, "20 回顾：完成数、目标时间完成率、专注时长、时间分布", 5)
        await open(.ai, "21 AI 页：连上 AI 后能排计划、拆小步、估时间、重排、挑下一件；没连也能收集、找空档", 5)
        await open(.settings, "22 设置：作息时间、导出全部数据、载入示例、清空", 4)
        await close()

        say("23 深色模式")
        withAnimation { r.tourDark = true; r.planGoals = false; r.tab = .today }
        await wait(3)
        withAnimation { r.tab = .plan }
        await wait(3)
        withAnimation { r.tab = .lists }
        await wait(2)
        withAnimation { r.tourDark = false; r.tab = .today }
        await wait(1)

        say("24 第一次打开（没有数据）：三步引导")
        s.eraseAll()
        await wait(4)
        say("演示结束")
        await wait(2)
    }
}

/// 顶部说明条（只在演示时显示）
struct TourCaption: ViewModifier {
    @Environment(Router.self) private var router
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let t = router.tourCaption {
                    Text(t)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .padding(.horizontal, 12)
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                        .id(t)
                        .transition(.opacity)
                }
            }
            .preferredColorScheme(router.tourDark ? .dark : nil)
    }
}
