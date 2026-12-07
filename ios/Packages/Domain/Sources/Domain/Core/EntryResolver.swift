import Foundation

/// 把一条计时（TimeEntry）追溯到它所属的目标 / 阶段。
/// 数据只记一次：目标、阶段不存在计时上，而是通过时间块和任务推出来（见 docs/03 第 2 节）。
struct EntryResolver: Sendable {
    private let blocksByID: [UUID: TimeBlock]
    private let tasksByID: [UUID: TaskItem]

    init(blocks: [TimeBlock], tasks: [TaskItem]) {
        var b: [UUID: TimeBlock] = [:]
        for block in blocks where b[block.id] == nil { b[block.id] = block }
        var t: [UUID: TaskItem] = [:]
        for task in tasks where t[task.id] == nil { t[task.id] = task }
        self.blocksByID = b
        self.tasksByID = t
    }

    func block(_ id: UUID?) -> TimeBlock? {
        guard let id else { return nil }
        return blocksByID[id]
    }

    func task(_ id: UUID?) -> TaskItem? {
        guard let id else { return nil }
        return tasksByID[id]
    }

    /// 优先级：时间块自己的 → 计时直接挂的任务 → 时间块上的任务。
    func goalID(for entry: TimeEntry) -> UUID? {
        let block = self.block(entry.timeBlockID)
        if let g = block?.goalID { return g }
        if let g = task(entry.taskID)?.goalID { return g }
        return task(block?.taskID)?.goalID
    }

    func practiceID(for entry: TimeEntry) -> UUID? {
        let block = self.block(entry.timeBlockID)
        if let p = block?.practiceID { return p }
        if let p = task(entry.taskID)?.practiceID { return p }
        return task(block?.taskID)?.practiceID
    }
}
