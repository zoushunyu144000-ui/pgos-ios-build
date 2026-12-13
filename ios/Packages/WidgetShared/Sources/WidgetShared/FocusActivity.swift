import ActivityKit
import Foundation

/// 计时时锁屏和灵动岛上的实时卡片
public struct FocusActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        /// 扣掉暂停后的开始时间（计时 = 现在 - 这个）
        public var effectiveStart: Date
        public var plannedEnd: Date
        /// 暂停中：停在多少秒
        public var pausedSeconds: Int?

        public init(effectiveStart: Date, plannedEnd: Date, pausedSeconds: Int?) {
            self.effectiveStart = effectiveStart
            self.plannedEnd = plannedEnd
            self.pausedSeconds = pausedSeconds
        }
    }

    public var key: String
    public var title: String
    public var emoji: String

    public init(key: String, title: String, emoji: String) {
        self.key = key
        self.title = title
        self.emoji = emoji
    }
}

/// 实时卡片的开、改、关（放在这里是因为这几个系统类型在 Swift 6 严格模式下不好用）
public enum FocusLive {
    public static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// 有计时就让卡片显示这一件，没有就全关掉
    public static func sync(_ attributes: FocusActivityAttributes?, _ state: FocusActivityAttributes.ContentState?) {
        guard enabled else { return }
        let acts = Activity<FocusActivityAttributes>.activities
        guard let attributes = attributes, let state = state else {
            endAll()
            return
        }
        var kept = false
        for a in acts {
            if !kept && a.attributes.key == attributes.key && a.activityState == .active {
                kept = true
                if a.content.state != state {
                    Task { await a.update(ActivityContent(state: state, staleDate: nil)) }
                }
            } else {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
        if !kept {
            _ = try? Activity.request(attributes: attributes,
                                      content: ActivityContent(state: state, staleDate: nil),
                                      pushType: nil)
        }
    }

    public static func endAll() {
        for a in Activity<FocusActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
