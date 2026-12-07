import Foundation
import Testing
@testable import Domain

struct ActionRow: Sendable {
    let action: AIAction
    let expected: RiskLevel
    let tableRow: String
}

/// docs/06 第 2 节动作分级表，逐行抄录。
let actionTable: [ActionRow] = [
    // L0
    ActionRow(action: .readData, expected: .l0Read, tableRow: "读今天/本周/目标/清单/统计"),
    // L1
    ActionRow(action: .captureToInbox, expected: .l1Routine, tableRow: "收进收集箱"),
    ActionRow(action: .triageInboxItem, expected: .l1Routine, tableRow: "整理收集箱条目"),
    ActionRow(action: .createTask, expected: .l1Routine, tableRow: "新建任务"),
    ActionRow(action: .splitTask, expected: .l1Routine, tableRow: "拆分任务为子行动"),
    ActionRow(action: .createProject, expected: .l1Routine, tableRow: "新建项目"),
    ActionRow(action: .updateTaskFields, expected: .l1Routine, tableRow: "修改任务标题、备注、时长、精力、情境、截止日"),
    ActionRow(action: .scheduleTaskIntoFlexibleTime, expected: .l1Routine, tableRow: "把任务排进弹性时段或自由时间"),
    ActionRow(action: .adjustFlexibleBlock, expected: .l1Routine, tableRow: "移动/调整当天弹性块"),
    ActionRow(action: .logTimeEntry, expected: .l1Routine, tableRow: "补记计时"),
    ActionRow(action: .recordOutcome, expected: .l1Routine, tableRow: "记成果"),
    ActionRow(action: .draftReflection, expected: .l1Routine, tableRow: "写反思草稿"),
    ActionRow(action: .changeWeeklyGoal, expected: .l1Routine, tableRow: "新建/修改每周目标"),
    ActionRow(action: .completeTask, expected: .l1Routine, tableRow: "完成任务"),
    ActionRow(action: .completeTimeBlock, expected: .l1Routine, tableRow: "标记时间块完成"),
    ActionRow(action: .softDeleteTask, expected: .l1Routine, tableRow: "删除（软删）单个任务"),
    ActionRow(action: .softDeleteFlexibleBlock, expected: .l1Routine, tableRow: "删除（软删）单个弹性块"),
    // L2
    ActionRow(action: .changeDirection, expected: .l2Confirm, tableRow: "新建/修改/放弃人生方向"),
    ActionRow(action: .changeYearlyGoal, expected: .l2Confirm, tableRow: "新建/修改/放弃年度目标"),
    ActionRow(action: .changeMonthlyGoal, expected: .l2Confirm, tableRow: "新建/修改/放弃月度目标"),
    ActionRow(action: .createPractice, expected: .l2Confirm, tableRow: "新建阶段精进"),
    ActionRow(action: .endPractice, expected: .l2Confirm, tableRow: "结束阶段精进"),
    ActionRow(action: .updatePractice, expected: .l2Confirm, tableRow: "修改阶段精进（能力、准则、周期）"),
    ActionRow(action: .updateWeekTemplate, expected: .l2Confirm, tableRow: "修改固定周模板或模板里的固定块"),
    ActionRow(action: .overrideFixedBlockForDay, expected: .l2Confirm, tableRow: "改某一天的固定块（例外）"),
    ActionRow(action: .deleteProject, expected: .l2Confirm, tableRow: "删除项目"),
    ActionRow(action: .deleteGoal, expected: .l2Confirm, tableRow: "删除目标"),
    ActionRow(action: .deletePerson, expected: .l2Confirm, tableRow: "删除人员"),
    ActionRow(action: .deleteInteraction, expected: .l2Confirm, tableRow: "删除互动记录"),
    ActionRow(action: .modifyOrDeleteOutcome, expected: .l2Confirm, tableRow: "修改或删除已有成果"),
    ActionRow(action: .modifyOrDeleteReflection, expected: .l2Confirm, tableRow: "修改或删除已有反思"),
    ActionRow(action: .changeAutomation, expected: .l2Confirm, tableRow: "新建/修改重复规则（自动化）"),
    // L3
    ActionRow(action: .changeAccount, expected: .l3Forbidden, tableRow: "改账号"),
    ActionRow(action: .manageMCPToken, expected: .l3Forbidden, tableRow: "吊销/新建 MCP 令牌"),
    ActionRow(action: .changeAIPermissionSettings, expected: .l3Forbidden, tableRow: "改 AI 权限设置"),
    ActionRow(action: .exportAllData, expected: .l3Forbidden, tableRow: "导出全部数据"),
    ActionRow(action: .sendDataToThirdParty, expected: .l3Forbidden, tableRow: "发给第三方"),
    ActionRow(action: .sendMessageOnBehalf, expected: .l3Forbidden, tableRow: "代发消息"),
    ActionRow(action: .hardDelete, expected: .l3Forbidden, tableRow: "永久删除（物理删除）"),
]

@Suite("AI 权限判定 AIPermissionPolicy")
struct AIPermissionTests {
    @Test("分级表每一行的固有等级", arguments: actionTable)
    func everyTableRowHasItsLevel(row: ActionRow) {
        #expect(AIPermissionPolicy.baseLevel(for: row.action) == row.expected, "\(row.tableRow)")
        #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 1) == row.expected, "\(row.tableRow)")
    }

    @Test("分级表每一行通过工具标识查询", arguments: actionTable)
    func everyTableRowByToolName(row: ActionRow) {
        #expect(AIPermissionPolicy.riskLevel(forTool: row.action.rawValue) == row.expected, "\(row.tableRow)")
    }

    @Test func tableCoversEveryRegisteredAction() {
        #expect(Set(actionTable.map { $0.action }) == Set(AIAction.allCases))
        #expect(actionTable.count == AIAction.allCases.count)
    }

    @Test func toolNamesAreUnique() {
        let names = AIAction.allCases.map { $0.rawValue }
        #expect(Set(names).count == names.count)
    }

    @Test("写操作影响超过 10 条升级为 L2")
    func batchOverTenEscalatesL1ToL2() {
        for row in actionTable where row.expected == .l1Routine {
            #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 10) == .l1Routine, "\(row.tableRow)")
            #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 11) == .l2Confirm, "\(row.tableRow)")
            #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 500) == .l2Confirm, "\(row.tableRow)")
        }
    }

    @Test func readsAreNeverEscalatedByCount() {
        #expect(AIPermissionPolicy.riskLevel(for: .readData, affectedCount: 10_000) == .l0Read)
    }

    @Test func l2AndL3StayTheSameForAnyCount() {
        for row in actionTable where row.expected == .l2Confirm || row.expected == .l3Forbidden {
            #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 0) == row.expected)
            #expect(AIPermissionPolicy.riskLevel(for: row.action, affectedCount: 999) == row.expected)
        }
    }

    @Test func zeroAndNegativeCountsDoNotEscalate() {
        #expect(AIPermissionPolicy.riskLevel(for: .createTask, affectedCount: 0) == .l1Routine)
        #expect(AIPermissionPolicy.riskLevel(for: .createTask, affectedCount: -3) == .l1Routine)
        #expect(AIPermissionPolicy.batchThreshold == 10)
    }

    @Test func unregisteredToolIsRejectedAsL3() {
        #expect(AIPermissionPolicy.riskLevel(forTool: "drop_database") == .l3Forbidden)
        #expect(AIPermissionPolicy.riskLevel(forTool: "") == .l3Forbidden)
        #expect(AIPermissionPolicy.riskLevel(forTool: "Create_Task") == .l3Forbidden)  // 区分大小写
        #expect(AIPermissionPolicy.riskLevel(forTool: "update_goal", affectedCount: 1) == .l3Forbidden)
    }

    @Test func registeredToolNameWithBatchEscalates() {
        #expect(AIPermissionPolicy.riskLevel(forTool: "create_task", affectedCount: 12) == .l2Confirm)
        #expect(AIPermissionPolicy.riskLevel(forTool: "create_task", affectedCount: 3) == .l1Routine)
    }

    @Test func effectiveLevelTakesHigherOfSelfReportedAndTable() {
        // AI 把 L2 动作自报成 L1 → 仍按表 L2
        #expect(AIPermissionPolicy.effectiveLevel(forTool: "change_yearly_goal", selfReported: .l1Routine) == .l2Confirm)
        // AI 自报更高 → 取更高
        #expect(AIPermissionPolicy.effectiveLevel(forTool: "create_task", selfReported: .l2Confirm) == .l2Confirm)
        // 没自报 → 按表
        #expect(AIPermissionPolicy.effectiveLevel(forTool: "create_task", selfReported: nil) == .l1Routine)
        // 未登记 → L3，哪怕自报 L0
        #expect(AIPermissionPolicy.effectiveLevel(forTool: "nope", selfReported: .l0Read) == .l3Forbidden)
    }

    @Test func riskLevelMatchesDatabaseEnumAndOrdering() {
        #expect(RiskLevel.allCases.map { $0.rawValue } == ["L0_read", "L1_routine", "L2_confirm", "L3_forbidden"])
        #expect(RiskLevel.l0Read < .l1Routine)
        #expect(RiskLevel.l1Routine < .l2Confirm)
        #expect(RiskLevel.l2Confirm < .l3Forbidden)
        #expect(RiskLevel.l2Confirm.requiresConfirmation)
        #expect(!RiskLevel.l1Routine.requiresConfirmation)
        #expect(RiskLevel.l3Forbidden.isForbidden)
    }
}
