import Foundation

// 枚举值与 supabase/migrations/20261206000001_init.sql 完全一致（rawValue 即数据库值）。

public enum GoalHorizon: String, Sendable, Hashable, Codable, CaseIterable {
    case year
    case quarter
    case month
    case week
}

public enum ItemStatus: String, Sendable, Hashable, Codable, CaseIterable {
    case active
    case done
    case dropped
}

public enum GTDList: String, Sendable, Hashable, Codable, CaseIterable {
    case inbox
    case next
    case waiting
    case someday
    case done
}

public enum BlockKind: String, Sendable, Hashable, Codable, CaseIterable {
    case fixed
    case flexible
    case free
}

public enum EnergyLevel: String, Sendable, Hashable, Codable, CaseIterable {
    case high
    case medium
    case low

    /// 高 = 2，中 = 1，低 = 0，用于比较精力需求。
    public var rank: Int {
        switch self {
        case .high: return 2
        case .medium: return 1
        case .low: return 0
        }
    }
}
