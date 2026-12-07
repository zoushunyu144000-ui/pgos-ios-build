import SwiftUI
import UIKit

// 动效令牌 v2（M1.1）。每个令牌的参数存在 UserDefaults，可在 Motion Lab 里真机实时调，
// 调好的数值再写回这里的默认值（docs/05）。代码里只能引用这里的令牌。

public enum MotionToken: String, CaseIterable, Sendable, Identifiable {
    /// 选中态切换、导航胶囊滑动、勾选
    case snappy
    /// sheet、展开收起、列表重排、日期切换
    case smooth
    /// 落位、完成后的回弹
    case gentle
    /// 拖动跟手
    case interactive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .snappy: "snappy 轻快"
        case .smooth: "smooth 顺滑"
        case .gentle: "gentle 柔和"
        case .interactive: "interactive 跟手"
        }
    }

    /// 默认参数：(时长秒, 回弹 0–1)
    public var defaults: (duration: Double, bounce: Double) {
        switch self {
        case .snappy: (0.30, 0.18)
        case .smooth: (0.42, 0.0)
        case .gentle: (0.55, 0.22)
        case .interactive: (0.28, 0.12)
        }
    }

    var durationKey: String { "pg.motion.\(rawValue).duration" }
    var bounceKey: String { "pg.motion.\(rawValue).bounce" }

    public var duration: Double {
        get { (UserDefaults.standard.object(forKey: durationKey) as? Double) ?? defaults.duration }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: durationKey) }
    }

    public var bounce: Double {
        get { (UserDefaults.standard.object(forKey: bounceKey) as? Double) ?? defaults.bounce }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: bounceKey) }
    }

    public func reset() {
        UserDefaults.standard.removeObject(forKey: durationKey)
        UserDefaults.standard.removeObject(forKey: bounceKey)
    }

    public var animation: Animation {
        .spring(duration: duration, bounce: bounce)
    }
}

public enum PGMotion {
    public static var snappy: Animation { MotionToken.snappy.animation }
    public static var smooth: Animation { MotionToken.smooth.animation }
    public static var gentle: Animation { MotionToken.gentle.animation }
    public static var interactive: Animation { MotionToken.interactive.animation }
    public static var fade: Animation { .easeInOut(duration: 0.2) }
    /// 勾线描出
    public static var stroke: Animation { .easeOut(duration: 0.22) }

    /// 系统开启「减少动态效果」时，一律换成短淡入淡出
    public static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? fade : animation
    }
}

/// 触觉开关（非主线程隔离版本，供 `.sensoryFeedback` 闭包使用）
public func pgHapticsEnabled() -> Bool {
    UserDefaults.standard.object(forKey: "pg.haptics.enabled") as? Bool ?? true
}

// 触觉（docs/05）：只在确认一个动作时给，用户可在设置里关掉。
// 由状态触发的触觉优先用 `.sensoryFeedback`（swiftui-expert-skill latest-apis）；手势过程中的连续触觉才用这里。
@MainActor
public enum Haptics {
    public static let settingKey = "pg.haptics.enabled"

    public static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    public static func selection() {
        guard isEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    public static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light, intensity: CGFloat = 1) {
        guard isEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
    }

    public static func success() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    public static func warning() {
        guard isEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
