import Foundation

/// AI 权限等级，rawValue 与数据库枚举 `risk_level` 一致（docs/06 第 1 节）。
public enum RiskLevel: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
    /// L0 只读：直接执行，不写审计。
    case l0Read = "L0_read"
    /// L1 普通事务：直接执行 + 写审计 + 7 天内可撤销。
    case l1Routine = "L1_routine"
    /// L2 需确认：只生成提议（pending），用户批准后才执行。
    case l2Confirm = "L2_confirm"
    /// L3 禁止：AI 永远不能做。
    case l3Forbidden = "L3_forbidden"

    public var rank: Int {
        switch self {
        case .l0Read: return 0
        case .l1Routine: return 1
        case .l2Confirm: return 2
        case .l3Forbidden: return 3
        }
    }

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    /// 是否需要用户在 App 里批准后才执行。
    public var requiresConfirmation: Bool { self == .l2Confirm }
    /// 是否完全禁止 AI 执行。
    public var isForbidden: Bool { self == .l3Forbidden }
}

/// docs/06 第 2 节「动作分级表」里登记的动作。rawValue 是稳定的工具标识（snake_case）。
/// 表里没有的动作不在这个枚举里：按名字查找失败即视为「未登记」，一律 L3。
public enum AIAction: String, Sendable, Hashable, Codable, CaseIterable {
    // MARK: L0
    /// 读今天/本周/目标/清单/统计。
    case readData = "read_data"

    // MARK: L1
    /// 收进收集箱。
    case captureToInbox = "capture_to_inbox"
    /// 整理收集箱条目到下一步/等待/暂缓/项目。
    case triageInboxItem = "triage_inbox_item"
    /// 新建任务。
    case createTask = "create_task"
    /// 拆分任务为子行动。
    case splitTask = "split_task"
    /// 新建项目。
    case createProject = "create_project"
    /// 修改任务标题、备注、时长、精力、情境、截止日。
    case updateTaskFields = "update_task_fields"
    /// 把任务排进弹性时段或自由时间（不得覆盖固定块）。
    case scheduleTaskIntoFlexibleTime = "schedule_task_into_flexible_time"
    /// 移动/调整当天弹性块。
    case adjustFlexibleBlock = "adjust_flexible_block"
    /// 补记计时。
    case logTimeEntry = "log_time_entry"
    /// 记成果。
    case recordOutcome = "record_outcome"
    /// 写反思草稿（标「AI 草稿」）。
    case draftReflection = "draft_reflection"
    /// 新建/修改每周目标。
    case changeWeeklyGoal = "change_weekly_goal"
    /// 完成任务。
    case completeTask = "complete_task"
    /// 标记时间块完成。
    case completeTimeBlock = "complete_time_block"
    /// 软删单个任务。
    case softDeleteTask = "soft_delete_task"
    /// 软删单个弹性块。
    case softDeleteFlexibleBlock = "soft_delete_flexible_block"

    // MARK: L2
    /// 新建/修改/放弃人生方向。
    case changeDirection = "change_direction"
    /// 新建/修改/放弃年度目标。
    case changeYearlyGoal = "change_yearly_goal"
    /// 新建/修改/放弃月度目标。
    case changeMonthlyGoal = "change_monthly_goal"
    /// 新建阶段精进。
    case createPractice = "create_practice"
    /// 结束阶段精进。
    case endPractice = "end_practice"
    /// 修改阶段精进（能力、准则、周期）。
    case updatePractice = "update_practice"
    /// 修改固定周模板或模板里的固定块。
    case updateWeekTemplate = "update_week_template"
    /// 改某一天的固定块（例外）。
    case overrideFixedBlockForDay = "override_fixed_block_for_day"
    /// 删除项目。
    case deleteProject = "delete_project"
    /// 删除目标。
    case deleteGoal = "delete_goal"
    /// 删除人员。
    case deletePerson = "delete_person"
    /// 删除互动记录。
    case deleteInteraction = "delete_interaction"
    /// 修改或删除已有成果（用户写的）。
    case modifyOrDeleteOutcome = "modify_or_delete_outcome"
    /// 修改或删除已有反思（用户写的）。
    case modifyOrDeleteReflection = "modify_or_delete_reflection"
    /// 新建/修改重复规则（自动化）。
    case changeAutomation = "change_automation"

    // MARK: L3
    /// 改账号。
    case changeAccount = "change_account"
    /// 吊销/新建 MCP 令牌。
    case manageMCPToken = "manage_mcp_token"
    /// 改 AI 权限设置。
    case changeAIPermissionSettings = "change_ai_permission_settings"
    /// 导出全部数据。
    case exportAllData = "export_all_data"
    /// 发给第三方。
    case sendDataToThirdParty = "send_data_to_third_party"
    /// 代发消息。
    case sendMessageOnBehalf = "send_message_on_behalf"
    /// 永久删除（物理删除）。
    case hardDelete = "hard_delete"
}

public enum AIPermissionPolicy {
    /// 一次操作影响超过这个条数就升级为 L2（docs/06：> 10 条）。
    public static let batchThreshold = 10

    /// 分级表里的固有等级（不含批量升级）。
    public static func baseLevel(for action: AIAction) -> RiskLevel {
        switch action {
        case .readData:
            return .l0Read

        case .captureToInbox, .triageInboxItem, .createTask, .splitTask, .createProject,
             .updateTaskFields, .scheduleTaskIntoFlexibleTime, .adjustFlexibleBlock,
             .logTimeEntry, .recordOutcome, .draftReflection, .changeWeeklyGoal,
             .completeTask, .completeTimeBlock, .softDeleteTask, .softDeleteFlexibleBlock:
            return .l1Routine

        case .changeDirection, .changeYearlyGoal, .changeMonthlyGoal,
             .createPractice, .endPractice, .updatePractice,
             .updateWeekTemplate, .overrideFixedBlockForDay,
             .deleteProject, .deleteGoal, .deletePerson, .deleteInteraction,
             .modifyOrDeleteOutcome, .modifyOrDeleteReflection, .changeAutomation:
            return .l2Confirm

        case .changeAccount, .manageMCPToken, .changeAIPermissionSettings,
             .exportAllData, .sendDataToThirdParty, .sendMessageOnBehalf, .hardDelete:
            return .l3Forbidden
        }
    }

    /// 判定一次动作的风险等级。
    /// - 固有等级来自分级表；
    /// - 影响记录数 `affectedCount` 超过 10 条时，写操作（L1）升级为 L2；
    ///   只读（L0）不受影响，L2/L3 本来就不会更低。
    public static func riskLevel(for action: AIAction, affectedCount: Int = 1) -> RiskLevel {
        let base = baseLevel(for: action)
        if base == .l1Routine && affectedCount > batchThreshold {
            return .l2Confirm
        }
        return base
    }

    /// 按工具标识判定；没在分级表登记的一律拒绝（L3）。
    public static func riskLevel(forTool name: String, affectedCount: Int = 1) -> RiskLevel {
        guard let action = AIAction(rawValue: name) else { return .l3Forbidden }
        return riskLevel(for: action, affectedCount: affectedCount)
    }

    /// 最终生效等级：取「AI 自报等级」和「分级表判定」中较高者（docs/06 第 4 节）。
    public static func effectiveLevel(
        forTool name: String, affectedCount: Int = 1, selfReported: RiskLevel?
    ) -> RiskLevel {
        let table = riskLevel(forTool: name, affectedCount: affectedCount)
        guard let selfReported else { return table }
        return max(table, selfReported)
    }
}
