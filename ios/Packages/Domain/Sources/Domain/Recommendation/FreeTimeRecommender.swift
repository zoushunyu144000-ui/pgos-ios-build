import Foundation

public struct FreeTimeContext: Sendable, Hashable {
    /// 当前这段空闲有多少分钟。
    public var freeMinutes: Int
    /// 用户当前精力。
    public var energy: EnergyLevel
    /// 用户当前所处情境（地点/工具）；为空表示不限定，不会因情境排除任务。
    public var context: String?
    public var today: LocalDate
    /// 目标 id → 优先级（0...5，5 最高；超出范围按边界处理）。
    /// 出现在这里的目标视为「活跃目标」；不在其中的目标不加分。
    public var goalPriority: [UUID: Int]

    public init(
        freeMinutes: Int, energy: EnergyLevel, context: String? = nil,
        today: LocalDate, goalPriority: [UUID: Int] = [:]
    ) {
        self.freeMinutes = freeMinutes
        self.energy = energy
        self.context = context
        self.today = today
        self.goalPriority = goalPriority
    }
}

public struct Recommendation: Sendable, Hashable, Identifiable {
    public var task: TaskItem
    public var score: Int
    /// 中文理由短语，可直接展示。
    public var reasons: [String]

    public var id: UUID { task.id }

    public init(task: TaskItem, score: Int, reasons: [String]) {
        self.task = task
        self.score = score
        self.reasons = reasons
    }
}

/// 空闲时间推荐（规则版，纯本地、结果可复现）。
///
/// 候选：list == .next 且未完成（completedAt == nil）的任务。
///
/// 排除：
/// - 预计时长（缺省按 30 分钟）超过空闲分钟数；
/// - 任务写了情境、用户也给了情境，且两者（去空白、忽略大小写后）不相等。任务没写情境则不限。
///
/// 得分（全部为整数，越高越靠前）：
///
///     score = goalScore + dueScore + deferralScore + fitScore − energyPenalty
///
/// - goalScore：任务的 goalID 在 goalPriority 里 → 20 + 4 × 优先级（优先级限制在 0...5，即 20...40），否则 0。
/// - dueScore：有截止日时，d = 今天到截止日的天数。
///   d < 0（逾期）→ 40 + min(−d, 5)；0 ≤ d ≤ 7 → 40 − 5 × d；d > 7 或无截止日 → 0。
/// - deferralScore：4 × min(deferredCount, 5)，即 0...20（推迟越多越该动手）。
/// - fitScore：5 × 预计分钟 ÷ 空闲分钟（整数除法，0...5），时长越贴近空闲越高。
/// - energyPenalty：15 × max(0, 任务精力等级 − 用户精力等级)，等级 低 0 / 中 1 / 高 2。
///   高精力任务在用户低精力时扣 30，高对中、中对低扣 15；任务没写精力则不扣。
///
/// 同分时按标题升序，再按 id 字符串升序，保证结果稳定。默认返回前 3 个。
public enum FreeTimeRecommender {
    public static let defaultEstimateMinutes = 30

    public static func recommend(
        tasks: [TaskItem], context: FreeTimeContext, limit: Int = 3
    ) -> [Recommendation] {
        guard context.freeMinutes > 0, limit > 0 else { return [] }

        var results: [Recommendation] = []
        for task in tasks {
            if let r = evaluate(task, context: context) { results.append(r) }
        }
        results.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.task.title != b.task.title { return a.task.title < b.task.title }
            return a.task.id.uuidString < b.task.id.uuidString
        }
        return Array(results.prefix(limit))
    }

    /// 单个任务的评估；被排除返回 nil。
    static func evaluate(_ task: TaskItem, context: FreeTimeContext) -> Recommendation? {
        guard task.list == .next, task.completedAt == nil else { return nil }

        let estimate = task.estimateMinutes ?? defaultEstimateMinutes
        if estimate > context.freeMinutes { return nil }

        if let required = normalized(task.context), let current = normalized(context.context),
           required != current {
            return nil
        }

        var score = 0
        var reasons: [String] = []

        // 时长
        let fit = 5 * estimate / context.freeMinutes
        score += fit
        if task.estimateMinutes != nil {
            reasons.append("预计\(estimate)分钟，这段空闲放得下")
        } else {
            reasons.append("没写时长，按\(defaultEstimateMinutes)分钟估算，这段空闲放得下")
        }

        // 截止日
        if let due = task.dueOn {
            let d = context.today.days(until: due)
            if d < 0 {
                score += 40 + min(-d, 5)
                reasons.append("已逾期\(-d)天")
            } else if d == 0 {
                score += 40
                reasons.append("今天到期")
            } else if d <= 7 {
                score += 40 - 5 * d
                reasons.append("\(d)天后到期")
            }
        }

        // 推迟次数
        if task.deferredCount > 0 {
            score += 4 * min(task.deferredCount, 5)
            reasons.append("已推迟\(task.deferredCount)次")
        }

        // 关联活跃目标
        if let goalID = task.goalID, let raw = context.goalPriority[goalID] {
            let p = min(max(raw, 0), 5)
            score += 20 + 4 * p
            reasons.append("关联进行中的目标（优先级\(p)）")
        }

        // 精力
        if let need = task.energy {
            let gap = need.rank - context.energy.rank
            if gap > 0 {
                score -= 15 * gap
                reasons.append("需要的精力比现在高，已降分")
            }
        }

        return Recommendation(task: task, score: score, reasons: reasons)
    }

    private static func normalized(_ text: String?) -> String? {
        guard let text else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.isEmpty ? nil : t
    }
}
