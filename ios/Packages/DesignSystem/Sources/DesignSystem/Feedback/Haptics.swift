import CoreHaptics
import SwiftUI
import UIKit

/// 触觉开关（非主线程隔离版本，供 `.sensoryFeedback` 闭包使用）
public func pgHapticsEnabled() -> Bool {
    HapticLevel.current != .off
}

/// Build 32：震动强度，从关到超强五档。默认「强」，比 Build 31 的轻震明显得多；「超强」每一下都带一段重震。
public enum HapticLevel: Int, CaseIterable, Sendable, Identifiable {
    case off = 0, light = 1, medium = 2, strong = 3, max = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .off: "关"
        case .light: "轻"
        case .medium: "中"
        case .strong: "强"
        case .max: "超强"
        }
    }

    static let key = "pg.haptics.level"

    public static var current: HapticLevel {
        get {
            let d = UserDefaults.standard
            if let raw = d.object(forKey: key) as? Int, let v = HapticLevel(rawValue: raw) { return v }
            // 旧版本只有开关：关过的继续关
            if let on = d.object(forKey: "pg.haptics.enabled") as? Bool, !on { return .off }
            return .strong
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            UserDefaults.standard.set(newValue != .off, forKey: "pg.haptics.enabled")
        }
    }

    /// 力度倍数
    var scale: Float {
        switch self {
        case .off: 0
        case .light: 0.55
        case .medium: 0.8
        case .strong: 1.0
        case .max: 1.0
        }
    }
}

// 触觉（docs/05）：只在确认一个动作时给，用户可在设置里调强弱或关掉。
// Build 32：用 Core Haptics 自己编排的短节奏（参照多邻国那种清脆、有层次的手感），
// 设备不支持时退回系统的 UIKit 震动。
@MainActor
public enum Haptics {
    public static let settingKey = "pg.haptics.enabled"

    public static var isEnabled: Bool {
        get { HapticLevel.current != .off }
        set { HapticLevel.current = newValue ? (HapticLevel.current == .off ? .strong : HapticLevel.current) : .off }
    }

    public static var level: HapticLevel {
        get { HapticLevel.current }
        set { HapticLevel.current = newValue }
    }

    // MARK: 对外的几种手感

    /// 选中、切换、拖动跨刻度：短促清脆的一下
    public static func selection() {
        play([.tap(0, 0.5, 0.85)]) { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// 按下、加上、拿起、放下等。style 决定软硬，intensity 决定轻重。
    public static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light, intensity: CGFloat = 1) {
        let i = Float(intensity)
        let (base, sharp): (Float, Float) = switch style {
        case .soft: (0.65, 0.3)
        case .light: (0.7, 0.55)
        case .medium: (0.85, 0.5)
        case .heavy: (1.0, 0.35)
        case .rigid: (0.9, 0.85)
        @unknown default: (0.8, 0.5)
        }
        var notes: [Note] = [.tap(0, base * max(i, 0.45), sharp)]
        // 重的动作（删除、放下）尾巴带一点余震，更有「落地」感
        if style == .heavy || style == .medium {
            notes.append(.buzz(0.012, 0.05, base * 0.45 * max(i, 0.45), 0.2))
        }
        play(notes) { UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity) }
    }

    /// 完成：「嗒-嗒」两下往上走，再带一小段收尾，像过关
    public static func success() {
        play([
            .tap(0, 0.7, 0.45),
            .tap(0.09, 1.0, 0.7),
            .buzz(0.1, 0.14, 0.5, 0.25, fade: true)
        ]) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    /// 有冲突、做不了：两下钝的
    public static func warning() {
        play([
            .tap(0, 0.9, 0.25),
            .tap(0.12, 0.75, 0.25)
        ]) { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    /// 大事完成（目标完成、专注结束、AI 改好）：三下递进 + 一段收尾
    public static func celebrate() {
        play([
            .tap(0, 0.6, 0.4),
            .tap(0.08, 0.8, 0.55),
            .tap(0.16, 1.0, 0.75),
            .buzz(0.17, 0.22, 0.55, 0.2, fade: true)
        ]) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    /// 设置里试强度用
    public static func preview() { success() }

    // MARK: 引擎

    struct Note {
        var time: Double
        var intensity: Float
        var sharpness: Float
        var duration: Double = 0
        var fade = false

        static func tap(_ t: Double, _ i: Float, _ s: Float) -> Note { Note(time: t, intensity: i, sharpness: s) }
        static func buzz(_ t: Double, _ d: Double, _ i: Float, _ s: Float, fade: Bool = false) -> Note {
            Note(time: t, intensity: i, sharpness: s, duration: d, fade: fade)
        }
    }

    private static var engine: CHHapticEngine?
    private static let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private static func play(_ notes: [Note], fallback: () -> Void) {
        let level = HapticLevel.current
        guard level != .off else { return }
        guard supported, let engine = readyEngine() else {
            fallback()
            return
        }
        // 「强」整体抬一点下限，轻的动作也能清楚感觉到；「超强」下限更高，每一下后面再跟一段短促的重震
        let floor: Float = level == .max ? 0.6 : level == .strong ? 0.35 : 0
        var events: [CHHapticEvent] = []
        var all = notes
        if level == .max {
            for n in notes where n.duration == 0 {
                all.append(.buzz(n.time + 0.005, 0.06, 0.9, 0.15, fade: true))
            }
        }
        for n in all {
            let i = min(1, max(floor, n.intensity * level.scale))
            var params = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: i),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: n.sharpness)
            ]
            if n.duration > 0 {
                // 收尾那段：不保持，按时长自然衰减到 0
                if n.fade {
                    params.append(CHHapticEventParameter(parameterID: .sustained, value: 0))
                    params.append(CHHapticEventParameter(parameterID: .decayTime, value: Float(n.duration)))
                }
                events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: params,
                                            relativeTime: n.time, duration: n.duration))
            } else {
                events.append(CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: n.time))
            }
        }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // 引擎被系统重置过：丢掉，下次重建；这一下先用系统震动
            self.engine = nil
            fallback()
        }
    }

    private static func readyEngine() -> CHHapticEngine? {
        if engine == nil {
            guard let e = try? CHHapticEngine() else { return nil }
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = true
            engine = e
        }
        do {
            try engine?.start()
        } catch {
            engine = nil
            return nil
        }
        return engine
    }
}
