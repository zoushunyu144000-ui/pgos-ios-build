import Foundation

// 本地数据模型（第一阶段：一个 JSON 文件，原子写入）。字段含义与 docs/13-native-plan.md 3.1 对齐；
// 第二阶段迁到 SwiftData / Domain 实体时按这里的字段搬。

enum BlockKind: String, Codable, Sendable, CaseIterable {
    case fixed, life, grow
    var title: String {
        switch self {
        case .fixed: "固定行程"
        case .life: "生活必需"
        case .grow: "目标时间"
        }
    }
}

/// 固定周模板里的一段（每周沿用）
struct TemplateBlock: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var kind: BlockKind
    var title: String
    var emoji: String = "📌"
    /// 0 = 周一 … 6 = 周日
    var days: [Int]
    /// 当天第几分钟
    var start: Int
    var end: Int
    var goalID: UUID?
    /// 自己挑的颜色（Palette.choices 的序号）；nil 用默认
    var color: Int? = nil
    /// Build 28 提醒：nil 不提醒（目标时间跟设置走）；"off" 不提醒；"notify" 发通知；"alarm" 响闹钟。每周这几天都提醒
    var reminder: String? = nil
    /// 提前几分钟；nil 闹钟准点、通知用设置里的默认
    var remindBefore: Int? = nil
    /// Build 29 时间类别；nil = 按种类默认（固定行程→工作、生活必需→生活必需、目标时间→目标的类别）
    var categoryID: UUID? = nil
    /// Build 34：只改某一天的时间（午餐今天晚点吃）。键是 yyyy-MM-dd，值是 [开始, 结束]；不改模板
    var moves: [String: [Int]]? = nil
    /// Build 35：从哪天开始有（新建的不补到已经过去的日子）。nil = 一直都有（旧数据）
    var since: String? = nil
    /// Build 35：流程（起床、睡前这类按顺序一步步做）。done 不用，每天打的勾记在 stepsDone
    var steps: [Step]? = nil
    /// 每天打了勾的步骤：键 yyyy-MM-dd
    var stepsDone: [String: [UUID]]? = nil

    /// 这一天实际的时间（改过就用改过的）
    func span(on day: String) -> (start: Int, end: Int) {
        if let m = moves?[day], m.count == 2, m[1] > m[0] { return (m[0], m[1]) }
        return (start, end)
    }
}

/// 本周（或某一天）的外部约定，只放进那一天，不改模板
struct Appointment: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var emoji: String = "📍"
    var day: String
    var start: Int
    var end: Int
    /// v5 提醒：nil 跟着设置走；"off" 不提醒；"notify" 发通知；"alarm" 响闹钟
    var reminder: String? = nil
    /// 提前几分钟提醒；nil 用设置里的默认
    var remindBefore: Int? = nil
    /// 自己挑的颜色（Palette.choices 的序号）；nil 用默认
    var color: Int? = nil
    /// Build 29 时间类别；nil = 同名的上一次，没有就是未分类
    var categoryID: UUID? = nil
    /// Build 32：步骤（按顺序）；nil = 没拆
    var steps: [Step]? = nil
}

/// Build 32：一件事里的一步。复杂的事拆开，按顺序一步步打勾；全部打完，这件就算完成。
struct Step: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var done = false
}

enum StageStatus: String, Codable, Sendable { case planned, active, accepted }

/// 月度阶段。本周成果（weeklyTarget 次）达成 ≠ 阶段验收；验收只能用户确认。
struct Stage: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var months: String = ""
    var status: StageStatus = .planned
    var weeklyOutcome: String = ""
    var weeklyTarget: Int = 0
    var criteria: String = ""
    var acceptedAt: Date?
    /// 大概到哪天结束（v4 新增，可空）。按月选时存那个月最后一天。
    var endDate: Date? = nil
    /// true = 只按月选（显示「到 1 月底」），false/nil = 精确到某天
    var endByMonth: Bool? = nil
}

enum GoalStatus: String, Codable, Sendable { case active, paused, done }

struct Goal: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    /// 旧版人生领域，仅为旧备份兼容保留；目标排序、展示和排期均不得依赖它。
    var area: String = ""
    var due: String = ""
    var why: String = ""
    var emoji: String = "🎯"
    var color: Int = 0
    /// 数字越小越优先
    var priority: Int = 0
    var displayOrder: Int?
    var status: GoalStatus = .active
    var pausedNote: String = ""
    var stages: [Stage] = []
    var practiceTheme: String = ""
    var practiceRules: [String] = []
    /// Build 29：目标属于哪个时间类别；nil = 成长。花在目标上的时间同时算进目标和这个类别
    var categoryID: UUID? = nil
    /// Build 36：每周要交的 2–3 个结果，按那周周一的日期存
    var weekResults: [String: [Step]]? = nil
    /// Build 36：这个目标每天要交一个结果（看有没有产出，不看花了多少时间）
    var dailyResult: Bool? = nil
    /// Build 36：每天交的结果，一句话，按日期存
    var dayResults: [String: String]? = nil

    var activeStage: Stage? { stages.first { $0.status == .active } }
    var activeIndex: Int? { stages.firstIndex { $0.status == .active } }
    /// 当前阶段之后的下一个阶段
    var nextStage: Stage? {
        guard let i = activeIndex, stages.indices.contains(i + 1) else { return nil }
        return stages[i + 1]
    }
}

extension Stage {
    /// 「到 1 月底」「到 1月15日」；没设日期就用旧的「月份」文字
    var endLabel: String? {
        if let d = endDate {
            return endByMonth == true ? "到 \(Cal.month(d)) 月底" : "到 \(Cal.md(d))"
        }
        return months.isEmpty ? nil : months
    }

    /// 还剩几天（含今天）；没设日期为 nil，过期为负数
    func daysLeft(_ now: Date) -> Int? {
        guard let d = endDate else { return nil }
        return Cal.cal.dateComponents([.day], from: Cal.cal.startOfDay(for: now), to: Cal.cal.startOfDay(for: d)).day
    }

    func daysLeftText(_ now: Date) -> String? {
        guard let n = daysLeft(now) else { return nil }
        if n < 0 { return "已过 \(-n) 天" }
        if n == 0 { return "今天到期" }
        return "还剩 \(n) 天"
    }

    /// 某个月的最后一天
    static func monthEnd(year: Int, month: Int) -> Date {
        let first = Cal.cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let next = Cal.cal.date(byAdding: .month, value: 1, to: first) ?? first
        return Cal.add(next, days: -1)
    }
}

enum TaskList: String, Codable, Sendable, CaseIterable {
    case inbox, next, waiting, someday, automate
    var title: String {
        switch self {
        case .inbox: "收集箱"
        case .next: "自己做"
        case .waiting: "交给别人"
        case .someday: "以后想做"
        case .automate: "待自动化"
        }
    }
}

/// 事项。截止日期（deadline）和执行时间（day + start/end）是两件事，互相独立。
struct TaskItem: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var why: String = ""
    var emoji: String = "📝"
    var list: TaskList = .inbox
    var deadline: Date?
    var day: String?
    var start: Int?
    var end: Int?
    var estimate: Int?
    var doneAt: Date?
    /// 交给谁：人名，或 "AI"。只在「交给别人」里用
    var owner: String?
    /// 拆步排期时，属于哪件大事（用于显示「第 2/3 段」）
    var partOf: String?
    var partNo: Int?
    var partCount: Int?
    /// 属于哪个自己建的清单（书单、兴趣…）；没有就是 nil。旧数据里没有这个字段，读出来就是 nil。
    var personalListID: UUID?
    var goalID: UUID?
    /// v5 提醒：nil 跟着设置走；"off" 不提醒；"notify" 发通知；"alarm" 响闹钟
    var reminder: String? = nil
    /// 提前几分钟提醒；nil 用设置里的默认
    var remindBefore: Int? = nil
    /// 被往后挪过几次（拖到更晚、延期都算），给 AI 分析用；旧数据为 nil
    var deferCount: Int? = nil
    /// 自己挑的颜色（Palette.choices 的序号）；nil 用默认
    var color: Int? = nil
    /// Build 29 时间类别；nil = 跟目标走，没有目标就用同名的上一次
    var categoryID: UUID? = nil
    /// Build 34：有截止的事按周/月/年重复（续费、缴费）。做完自动出下一期。值：week / month / year
    var repeats: String? = nil
    /// Build 32：步骤（按顺序）；nil = 没拆。没做完的步骤跟着这件事走，第二天还在
    var steps: [Step]? = nil
}

/// 自己建的清单：名字、图标随便取，条目可选填预计时长、截止日期。
struct PersonalList: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var emoji: String = "📚"
}

/// 一次完成（每日任务完成）。countsForOutcome 由用户确认，才计入本周成果。
struct Completion: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var key: String
    var day: String
    var title: String
    var minutes: Int?
    var plannedMinutes: Int
    var goalID: UUID?
    var stageID: UUID?
    var countsForOutcome: Bool = false
    var at = Date()
    /// 手动完成可不填实际时长；以下字段均为轻量记录，旧数据缺失时安全读为 nil。
    var note: String? = nil
    var difficulty: String? = nil
    var nextStep: String? = nil
    var taskID: UUID? = nil
    var occurrenceID: String? = nil
    var result: String? = nil
    var reviewTimeKind: OccKind? = nil
    /// 完成后的感受：1 吃力、2 还行、3 顺利。不点就是 nil。
    var feeling: Int? = nil
    /// v4 自动记录：真实开始/结束、完成方式（timer 计时 / tap 打勾 / batch 批量）、暂停次数和秒数
    var startedAt: Date? = nil
    var endedAt: Date? = nil
    var method: String? = nil
    var pauses: Int? = nil
    var pausedSeconds: Int? = nil
}

/// 每天的心情：1 很差 … 5 很好，可附一句话
struct DayMood: Codable, Sendable, Hashable {
    var score: Int
    var note: String? = nil
    var at: Date

    static let faces = ["😣", "🙁", "😐", "🙂", "😄"]
    static let names = ["很差", "不太好", "一般", "不错", "很好"]
    var face: String { Self.faces[max(1, min(5, score)) - 1] }
}

/// 跳过、延期时可点的原因
enum SkipReason: String, Codable, Sendable, CaseIterable {
    case noTime, noEnergy, forgot, unwilling
    var title: String {
        switch self {
        case .noTime: "没时间"
        case .noEnergy: "没精力"
        case .forgot: "忘了"
        case .unwilling: "不想做"
        }
    }
}

/// 计时记录（真实开始、结束）
struct TimeEntry: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var key: String
    var startedAt: Date
    var endedAt: Date
    var seconds: Int
}

/// 正在进行的专注（App 被杀掉后能接着计）
struct RunningFocus: Codable, Sendable, Hashable {
    var key: String
    var title: String
    var emoji: String
    var day: String
    var plannedStart: Int
    var plannedMinutes: Int
    var goalID: UUID?
    var startedAt: Date
    var pausedSeconds: Int = 0
    var pausedAt: Date?
    var kind: OccKind?
    var pauses: Int? = nil
}

struct Direction: Codable, Sendable, Hashable {
    var year: Int = 2027
    var text: String = ""
}

/// Build 36：习惯。和目标分开：每天（或每周几天）做到没有，打个勾；可以有固定时间，也可以是一整天坚持的
struct Habit: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var emoji: String = "✅"
    var color: Int = 2
    /// 哪几天要做（周一是 0）
    var days: [Int] = Array(0...6)
    /// 有固定时间就填，几点到几点；一整天坚持的（比如不喝饮料）留空
    var start: Int? = nil
    var end: Int? = nil
    /// 做到的日子
    var checks: [String] = []
    /// 从哪天开始算
    var since: String? = nil
    var archived: Bool? = nil

    var isTimed: Bool { start != nil && end != nil }
    func due(on day: String) -> Bool { days.contains(Cal.weekday(Cal.date(day))) && (since ?? "") <= day }
    func done(on day: String) -> Bool { checks.contains(day) }

    /// 连续做到几次（只数要做的日子；今天还没做不打断）
    func streak(today: String) -> Int {
        var n = 0
        var d = Cal.date(today)
        if !done(on: today) { d = Cal.add(d, days: -1) }
        for _ in 0..<400 {
            let k = Cal.key(d)
            if let s = since, k < s { break }
            if due(on: k) {
                if done(on: k) { n += 1 } else { break }
            }
            d = Cal.add(d, days: -1)
        }
        return n
    }
}

/// 一条变更：原值 → 新值。撤销 = 把原值写回（原值为空表示新建，撤销即删除）。
enum Entity: Codable, Sendable, Hashable {
    case block(TemplateBlock)
    case appointment(Appointment)
    case goal(Goal)
    case task(TaskItem)
    case completion(Completion)
    case entry(TimeEntry)
    case direction(Direction)
    /// 自建清单的顺序也是用户数据，因此整体作为一个可撤销实体记录。
    case personalLists([PersonalList])
    /// Build 29：时间记录（补记、现在在做）和时间类别
    case log(TimeLog)
    case categories([TimeCategory])
    /// Build 36
    case habit(Habit)

    var entityID: String {
        switch self {
        case .block(let x): "b:" + x.id.uuidString
        case .appointment(let x): "a:" + x.id.uuidString
        case .goal(let x): "g:" + x.id.uuidString
        case .task(let x): "t:" + x.id.uuidString
        case .completion(let x): "c:" + x.id.uuidString
        case .entry(let x): "e:" + x.id.uuidString
        case .direction: "d"
        case .personalLists: "personal-lists"
        case .log(let x): "l:" + x.id.uuidString
        case .categories: "categories"
        case .habit(let x): "h:" + x.id.uuidString
        }
    }
}

struct ChangeRecord: Codable, Sendable, Hashable {
    var before: Entity?
    var after: Entity?
}

enum OccurrenceDisposition: String, Codable, Sendable {
    case skipped, cancelled, deferred

    var title: String {
        switch self {
        case .skipped: "已跳过"
        case .cancelled: "已取消"
        case .deferred: "已延期"
        }
    }
}

struct OccurrenceDispositionRecord: Codable, Sendable, Hashable {
    let key: String
    let day: String
    let title: String
    let status: OccurrenceDisposition
    var start: Int?
    /// v4：跳过/延期的原因（SkipReason.rawValue），可不填
    var reason: String? = nil
}

struct ReviewReflection: Codable, Sendable {
    var note = ""
    var nextStep = ""
}

struct ChangeSet: Codable, Sendable, Identifiable, Hashable {
    var id = UUID()
    var at = Date()
    var title: String
    var records: [ChangeRecord]
    var undone = false
    var dispositionBefore: OccurrenceDispositionRecord?
    var dispositionAfter: OccurrenceDispositionRecord?
    /// v6：一次改动里还有别的「某天不上」（AI 一次取消好几处时用）；旧数据没有
    var moreDispositionsBefore: [OccurrenceDispositionRecord]? = nil
    var moreDispositionsAfter: [OccurrenceDispositionRecord]? = nil
}

/// 本地软删除标记。未来同步时可把删除事实传出去，撤销则移除对应标记。
struct DeletionRecord: Codable, Sendable, Identifiable, Hashable {
    var entityID: String
    var deletedAt: Date
    var revision: Int
    var id: String { entityID }
}

struct AppData: Codable, Sendable {
    var version = DataMigrator.currentVersion
    var direction = Direction()
    var awakeStart = 7 * 60
    var awakeEnd = 23 * 60
    var areas: [String] = ["表达", "学习", "事业", "财务", "健康"]
    var blocks: [TemplateBlock] = []
    var appointments: [Appointment] = []
    var goals: [Goal] = []
    var tasks: [TaskItem] = []
    var personalLists: [PersonalList]? = nil
    var completions: [Completion] = []
    var entries: [TimeEntry] = []
    var changes: [ChangeSet] = []
    var focus: RunningFocus?
    var occurrenceDispositions: [OccurrenceDispositionRecord]?
    var reviewReflections: [String: ReviewReflection]?
    /// 下面都是 v3 新增的可选字段；可选是为了让 v1/v2 JSON 直接解码后再迁移。
    var timeZoneID: String?
    var updatedAt: Date?
    var revision: Int?
    var deletions: [DeletionRecord]?
    /// v4：每天的心情，键是 yyyy-MM-dd
    var moods: [String: DayMood]?
    /// Build 29：时间类别（颜色）、补记的时间、正在做的事
    // 新建的数据直接带上默认类别，这样重启时不用再迁移一次（旧文件里没有这两项，读出来是 nil，由迁移补上）
    var categories: [TimeCategory]? = TimeCategory.defaults
    var logs: [TimeLog]? = []
    /// Build 36
    var habits: [Habit]? = nil
    var doing: NowDoing?
    /// Build 31：从哪天开始用的（回顾里「没记录」只从这天算起）；fresh = 是在全新安装时记下的，精确到分钟
    var startedUsing: Date?
    var startedFresh: Bool?

    var isEmpty: Bool { blocks.isEmpty && goals.isEmpty && tasks.isEmpty && appointments.isEmpty }
}

enum DataMigrator {
    static let currentVersion = 3

    /// 迁移只补字段和搬旧分类，不生成新业务事实，也不改变稳定 UUID。
    static func migrate(_ source: AppData, now: Date = Date(), timeZone: TimeZone = .current) -> (data: AppData, changed: Bool) {
        var data = source
        var changed = data.version != currentVersion
        if data.version < 2 {
            for index in data.tasks.indices where data.tasks[index].list == .someday && data.tasks[index].personalListID == nil {
                data.tasks[index].list = .inbox
                changed = true
            }
        }
        if data.version < 3 {
            for index in data.completions.indices {
                if data.completions[index].occurrenceID == nil {
                    data.completions[index].occurrenceID = data.completions[index].key
                }
                if data.completions[index].taskID == nil,
                   data.completions[index].key.hasPrefix("t:"),
                   let id = UUID(uuidString: String(data.completions[index].key.dropFirst(2))) {
                    data.completions[index].taskID = id
                }
            }
        }
        if data.personalLists == nil { data.personalLists = []; changed = true }
        if data.categories == nil { data.categories = TimeCategory.defaults; changed = true }
        if data.logs == nil { data.logs = []; changed = true }
        if data.timeZoneID == nil { data.timeZoneID = timeZone.identifier; changed = true }
        if data.updatedAt == nil { data.updatedAt = now; changed = true }
        if data.revision == nil { data.revision = 0; changed = true }
        if data.deletions == nil { data.deletions = []; changed = true }
        data.version = currentVersion
        return (data, changed)
    }
}
