import Foundation

public struct GoalNode: Sendable, Hashable, Identifiable {
    public let goal: Goal
    public let children: [GoalNode]

    public var id: UUID { goal.id }

    /// 所有后代数量（不含自己）。
    public var descendantCount: Int {
        var total = 0
        for child in children {
            total += 1 + child.descendantCount
        }
        return total
    }
}

/// 目标树校验发现的问题。
public enum GoalTreeIssue: Sendable, Hashable {
    /// 同一个 id 出现多次（只保留第一条）。
    case duplicateID(UUID)
    /// 结束日早于开始日。
    case invalidDateRange(goalID: UUID)
    /// parentID 指向的目标不存在。
    case missingParent(goalID: UUID, parentID: UUID)
    /// 父目标的层级不合法（周的父只能是月/季/年，月的父只能是季/年，季的父只能是年，年不能有父目标）。
    case invalidParentHorizon(goalID: UUID, horizon: GoalHorizon, parentHorizon: GoalHorizon)
    /// 子目标时间范围超出父目标。
    case outOfParentRange(goalID: UUID, parentID: UUID)
    /// 父子关系成环（该目标及其后代不会出现在树里）。
    case cycle(goalID: UUID)
}

/// 由扁平目标列表构建的目标树，并校验层级与时间范围。
public struct GoalTree: Sendable {
    public let roots: [GoalNode]
    public let issues: [GoalTreeIssue]
    private let goalsByID: [UUID: Goal]

    public var isValid: Bool { issues.isEmpty }

    /// 某层级允许的父目标层级。年目标只能挂方向（directionID），不能有父目标。
    public static func allowedParentHorizons(for horizon: GoalHorizon) -> Set<GoalHorizon> {
        switch horizon {
        case .year: return []
        case .quarter: return [.year]
        case .month: return [.quarter, .year]
        case .week: return [.month, .quarter, .year]
        }
    }

    public init(goals: [Goal]) {
        var byID: [UUID: Goal] = [:]
        var unique: [Goal] = []
        var issues: [GoalTreeIssue] = []

        for goal in goals {
            if byID[goal.id] != nil {
                issues.append(.duplicateID(goal.id))
                continue
            }
            byID[goal.id] = goal
            unique.append(goal)
        }
        unique.sort(by: GoalTree.ordered)

        // 逐个目标校验
        for goal in unique {
            if goal.endsOn < goal.startsOn {
                issues.append(.invalidDateRange(goalID: goal.id))
            }
            guard let parentID = goal.parentID else { continue }
            guard let parent = byID[parentID] else {
                issues.append(.missingParent(goalID: goal.id, parentID: parentID))
                continue
            }
            if !GoalTree.allowedParentHorizons(for: goal.horizon).contains(parent.horizon) {
                issues.append(.invalidParentHorizon(
                    goalID: goal.id, horizon: goal.horizon, parentHorizon: parent.horizon))
            }
            if goal.startsOn < parent.startsOn || goal.endsOn > parent.endsOn {
                issues.append(.outOfParentRange(goalID: goal.id, parentID: parentID))
            }
        }

        // 建树：根 = 没有父目标，或父目标不存在
        var childrenByParent: [UUID: [Goal]] = [:]
        var rootGoals: [Goal] = []
        for goal in unique {
            if let parentID = goal.parentID, byID[parentID] != nil {
                childrenByParent[parentID, default: []].append(goal)
            } else {
                rootGoals.append(goal)
            }
        }

        var visited = Set<UUID>()
        var rootNodes: [GoalNode] = []
        for goal in rootGoals {
            rootNodes.append(GoalTree.buildNode(goal, childrenByParent: childrenByParent, visited: &visited))
        }

        // 没被访问到的目标一定处在环里（或挂在环下面）
        for goal in unique where !visited.contains(goal.id) {
            issues.append(.cycle(goalID: goal.id))
        }

        self.roots = rootNodes
        self.issues = issues
        self.goalsByID = byID
    }

    private static func ordered(_ a: Goal, _ b: Goal) -> Bool {
        if a.startsOn != b.startsOn { return a.startsOn < b.startsOn }
        if a.title != b.title { return a.title < b.title }
        return a.id.uuidString < b.id.uuidString
    }

    private static func buildNode(
        _ goal: Goal, childrenByParent: [UUID: [Goal]], visited: inout Set<UUID>
    ) -> GoalNode {
        visited.insert(goal.id)
        var kids: [GoalNode] = []
        for child in childrenByParent[goal.id] ?? [] {
            kids.append(buildNode(child, childrenByParent: childrenByParent, visited: &visited))
        }
        return GoalNode(goal: goal, children: kids)
    }

    // MARK: 查询

    public func goal(id: UUID) -> Goal? {
        goalsByID[id]
    }

    public func children(of id: UUID) -> [Goal] {
        guard let node = findNode(id, in: roots) else { return [] }
        return node.children.map { $0.goal }
    }

    /// 祖先链，最近的父目标在前。
    public func ancestors(of id: UUID) -> [Goal] {
        var result: [Goal] = []
        var seen = Set<UUID>([id])
        var current = goalsByID[id]
        while let parentID = current?.parentID, let parent = goalsByID[parentID], !seen.contains(parentID) {
            result.append(parent)
            seen.insert(parentID)
            current = parent
        }
        return result
    }

    /// 先序遍历得到的全部目标。
    public func flattened() -> [Goal] {
        var out: [Goal] = []
        func walk(_ nodes: [GoalNode]) {
            for node in nodes {
                out.append(node.goal)
                walk(node.children)
            }
        }
        walk(roots)
        return out
    }

    private func findNode(_ id: UUID, in nodes: [GoalNode]) -> GoalNode? {
        for node in nodes {
            if node.goal.id == id { return node }
            if let found = findNode(id, in: node.children) { return found }
        }
        return nil
    }

    // MARK: 未关联目标

    /// 找出没有关联目标的未完成任务。
    /// 任务自己没有 goalID，但所属项目挂了目标时，视为已关联（需传入 projects）。
    public static func unlinkedTasks(_ tasks: [TaskItem], projects: [Project] = []) -> [TaskItem] {
        var projectGoal: [UUID: UUID] = [:]
        for project in projects {
            if let goalID = project.goalID { projectGoal[project.id] = goalID }
        }
        return tasks.filter { task in
            if task.list == .done || task.completedAt != nil { return false }
            if task.goalID != nil { return false }
            if let projectID = task.projectID, projectGoal[projectID] != nil { return false }
            return true
        }
    }

    /// 找出没有关联目标的时间块。
    /// - 只检查 `kinds` 里的类型，默认只看弹性块（自由块是明确留白、固定块如睡眠不需要目标）。
    /// - 块自己没有 goalID，但块上的任务（或任务所属项目）有目标时，视为已关联。
    public static func unlinkedTimeBlocks(
        _ blocks: [TimeBlock], tasks: [TaskItem] = [], projects: [Project] = [],
        kinds: Set<BlockKind> = [.flexible]
    ) -> [TimeBlock] {
        var taskByID: [UUID: TaskItem] = [:]
        for task in tasks { taskByID[task.id] = task }
        var projectGoal: [UUID: UUID] = [:]
        for project in projects {
            if let goalID = project.goalID { projectGoal[project.id] = goalID }
        }
        return blocks.filter { block in
            if !kinds.contains(block.kind) { return false }
            if block.goalID != nil { return false }
            if let taskID = block.taskID, let task = taskByID[taskID] {
                if task.goalID != nil { return false }
                if let projectID = task.projectID, projectGoal[projectID] != nil { return false }
            }
            return true
        }
    }
}
