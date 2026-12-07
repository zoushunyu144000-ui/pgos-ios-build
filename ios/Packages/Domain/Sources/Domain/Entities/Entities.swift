import Foundation

// 领域实体：纯值类型，字段与 docs/03-data-model.md、supabase 迁移对齐（驼峰命名）。
// 通用字段 user_id / created_at / client_updated_at / server_updated_at / deleted_at 属于持久化与同步层，
// Domain 不携带；传入 Domain 的集合默认已过滤掉软删除记录。

public struct Direction: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var title: String
    public var why: String?
    public var sortOrder: Int
    public var status: ItemStatus

    public init(
        id: UUID = UUID(), title: String, why: String? = nil,
        sortOrder: Int = 0, status: ItemStatus = .active
    ) {
        self.id = id
        self.title = title
        self.why = why
        self.sortOrder = sortOrder
        self.status = status
    }
}

public struct Goal: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var directionID: UUID?
    public var parentID: UUID?
    public var horizon: GoalHorizon
    public var title: String
    public var why: String?
    public var metricName: String?
    public var metricTarget: Double?
    public var metricCurrent: Double?
    public var startsOn: LocalDate
    public var endsOn: LocalDate
    public var status: ItemStatus

    public init(
        id: UUID = UUID(), directionID: UUID? = nil, parentID: UUID? = nil,
        horizon: GoalHorizon, title: String, why: String? = nil,
        metricName: String? = nil, metricTarget: Double? = nil, metricCurrent: Double? = nil,
        startsOn: LocalDate, endsOn: LocalDate, status: ItemStatus = .active
    ) {
        self.id = id
        self.directionID = directionID
        self.parentID = parentID
        self.horizon = horizon
        self.title = title
        self.why = why
        self.metricName = metricName
        self.metricTarget = metricTarget
        self.metricCurrent = metricCurrent
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.status = status
    }
}

public struct Practice: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var goalID: UUID?
    public var skill: String
    public var why: String?
    public var startsOn: LocalDate
    public var endsOn: LocalDate
    public var status: ItemStatus
    public var internalizationScore: Int?
    public var closingNote: String?

    public init(
        id: UUID = UUID(), goalID: UUID? = nil, skill: String, why: String? = nil,
        startsOn: LocalDate, endsOn: LocalDate, status: ItemStatus = .active,
        internalizationScore: Int? = nil, closingNote: String? = nil
    ) {
        self.id = id
        self.goalID = goalID
        self.skill = skill
        self.why = why
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.status = status
        self.internalizationScore = internalizationScore
        self.closingNote = closingNote
    }
}

public struct PracticePrinciple: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var practiceID: UUID
    public var text: String
    public var sortOrder: Int

    public init(id: UUID = UUID(), practiceID: UUID, text: String, sortOrder: Int = 0) {
        self.id = id
        self.practiceID = practiceID
        self.text = text
        self.sortOrder = sortOrder
    }
}

public struct PracticeRoutine: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var practiceID: UUID
    public var title: String
    public var minutes: Int
    /// ISO 星期，1 = 周一 … 7 = 周日；默认每天。
    public var weekdays: [Int]
    public var preferredStart: TimeOfDay?

    public init(
        id: UUID = UUID(), practiceID: UUID, title: String, minutes: Int,
        weekdays: [Int] = [1, 2, 3, 4, 5, 6, 7], preferredStart: TimeOfDay? = nil
    ) {
        self.id = id
        self.practiceID = practiceID
        self.title = title
        self.minutes = minutes
        self.weekdays = weekdays
        self.preferredStart = preferredStart
    }
}

public struct Project: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var goalID: UUID?
    public var title: String
    public var outcome: String?
    public var status: ItemStatus

    public init(
        id: UUID = UUID(), goalID: UUID? = nil, title: String,
        outcome: String? = nil, status: ItemStatus = .active
    ) {
        self.id = id
        self.goalID = goalID
        self.title = title
        self.outcome = outcome
        self.status = status
    }
}

/// 数据库表 `tasks`。类型名用 TaskItem，避免与 Swift 并发的 `Task` 冲突。
public struct TaskItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var title: String
    public var note: String?
    public var list: GTDList
    public var projectID: UUID?
    public var goalID: UUID?
    public var practiceID: UUID?
    public var automationID: UUID?
    public var delegatedToID: UUID?
    public var followUpOn: LocalDate?
    public var context: String?
    public var estimateMinutes: Int?
    public var energy: EnergyLevel?
    public var dueOn: LocalDate?
    public var deferredCount: Int
    public var completedAt: Date?

    public init(
        id: UUID = UUID(), title: String, note: String? = nil, list: GTDList = .inbox,
        projectID: UUID? = nil, goalID: UUID? = nil, practiceID: UUID? = nil,
        automationID: UUID? = nil, delegatedToID: UUID? = nil, followUpOn: LocalDate? = nil,
        context: String? = nil, estimateMinutes: Int? = nil, energy: EnergyLevel? = nil,
        dueOn: LocalDate? = nil, deferredCount: Int = 0, completedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.list = list
        self.projectID = projectID
        self.goalID = goalID
        self.practiceID = practiceID
        self.automationID = automationID
        self.delegatedToID = delegatedToID
        self.followUpOn = followUpOn
        self.context = context
        self.estimateMinutes = estimateMinutes
        self.energy = energy
        self.dueOn = dueOn
        self.deferredCount = deferredCount
        self.completedAt = completedAt
    }
}

public struct WeekTemplate: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var isDefault: Bool

    public init(id: UUID = UUID(), name: String, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
    }
}

public struct TemplateBlock: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var templateID: UUID
    /// ISO 星期，1 = 周一 … 7 = 周日。
    public var weekday: Int
    public var startTime: TimeOfDay
    public var minutes: Int
    public var title: String
    public var kind: BlockKind
    public var goalID: UUID?
    public var practiceID: UUID?
    public var colorToken: String?

    public init(
        id: UUID = UUID(), templateID: UUID, weekday: Int, startTime: TimeOfDay,
        minutes: Int, title: String, kind: BlockKind = .fixed,
        goalID: UUID? = nil, practiceID: UUID? = nil, colorToken: String? = nil
    ) {
        self.id = id
        self.templateID = templateID
        self.weekday = weekday
        self.startTime = startTime
        self.minutes = minutes
        self.title = title
        self.kind = kind
        self.goalID = goalID
        self.practiceID = practiceID
        self.colorToken = colorToken
    }
}

public struct TimeBlock: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var day: LocalDate
    public var startsAt: Date
    public var endsAt: Date
    public var kind: BlockKind
    public var title: String
    /// 来自模板的块记录模板块 id；为空表示当天新建。
    public var templateBlockID: UUID?
    /// 当天改过模板块（例外）。
    public var isException: Bool
    public var taskID: UUID?
    public var goalID: UUID?
    public var practiceID: UUID?
    public var colorToken: String?

    public init(
        id: UUID = UUID(), day: LocalDate, startsAt: Date, endsAt: Date,
        kind: BlockKind, title: String, templateBlockID: UUID? = nil,
        isException: Bool = false, taskID: UUID? = nil, goalID: UUID? = nil,
        practiceID: UUID? = nil, colorToken: String? = nil
    ) {
        self.id = id
        self.day = day
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.kind = kind
        self.title = title
        self.templateBlockID = templateBlockID
        self.isException = isException
        self.taskID = taskID
        self.goalID = goalID
        self.practiceID = practiceID
        self.colorToken = colorToken
    }

    /// 计划时长（整分钟，向下取整）。
    public var durationMinutes: Int {
        Int(endsAt.timeIntervalSince(startsAt).rounded()) / 60
    }
}

public struct TimeEntry: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    /// 为空表示计时尚未结束。
    public var endedAt: Date?
    public var taskID: UUID?
    public var timeBlockID: UUID?
    public var note: String?

    public init(
        id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil,
        taskID: UUID? = nil, timeBlockID: UUID? = nil, note: String? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.taskID = taskID
        self.timeBlockID = timeBlockID
        self.note = note
    }

    /// 已结束计时的秒数；未结束或时长非正返回 nil。
    public var closedSeconds: Int? {
        guard let endedAt else { return nil }
        let s = Int(endedAt.timeIntervalSince(startedAt).rounded())
        return s > 0 ? s : nil
    }
}

public struct Outcome: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var text: String
    public var happenedOn: LocalDate
    public var taskID: UUID?
    public var goalID: UUID?
    public var practiceID: UUID?

    public init(
        id: UUID = UUID(), text: String, happenedOn: LocalDate,
        taskID: UUID? = nil, goalID: UUID? = nil, practiceID: UUID? = nil
    ) {
        self.id = id
        self.text = text
        self.happenedOn = happenedOn
        self.taskID = taskID
        self.goalID = goalID
        self.practiceID = practiceID
    }
}

public struct Reflection: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var onDate: LocalDate
    public var body: String
    public var practiceID: UUID?
    public var goalID: UUID?

    public init(
        id: UUID = UUID(), onDate: LocalDate, body: String,
        practiceID: UUID? = nil, goalID: UUID? = nil
    ) {
        self.id = id
        self.onDate = onDate
        self.body = body
        self.practiceID = practiceID
        self.goalID = goalID
    }
}
