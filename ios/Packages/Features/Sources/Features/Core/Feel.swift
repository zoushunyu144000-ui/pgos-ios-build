import AVFoundation
import SwiftUI
import UIKit
import enum DesignSystem.Haptics
import enum DesignSystem.Sounds

/// Build 27：全 App 统一的「手感」。每种动作固定一种震动，配一个很短的声音。
/// 震动和声音分别听设置里「触觉反馈」「操作音效」两个开关；声音跟随静音键，不打断别的 App 放的音乐。
/// 声音是自己合成的短音（Resources/Sounds），不带版权问题。
@MainActor
enum Feel {
    enum Kind {
        /// 选中、切换、挑颜色、挑时长：最轻的一下
        case select
        /// 打开面板、按下按钮
        case tap
        /// 加上一件事、保存修改
        case add
        /// 勾选完成
        case done
        /// 撤销
        case undo
        /// 删除、跳过
        case remove
        /// 发消息给 AI
        case send
        /// 确认 AI 的改动、目标完成、专注结束
        case finish
        /// 有冲突、不能这样做
        case warn
        /// 拖动：拿起
        case pick
        /// 拖动：每跨过一个刻度
        case step
        /// 拖动：放下
        case drop
        /// Build 31：换页、换标签
        case page
        /// 打开面板
        case open
        /// 关上面板
        case close
        /// 左右滑开一行
        case swipe
        /// 设好闹钟
        case alarm
    }

    static func play(_ kind: Kind) {
        haptic(kind)
        if let s = sound(kind) { Player.shared.play(s) }
    }

    /// 只震不响（连续的手势里用）
    static func haptic(_ kind: Kind) {
        switch kind {
        case .select, .step: Haptics.selection()
        case .tap: Haptics.impact(.soft, intensity: 0.7)
        case .add: Haptics.impact(.medium, intensity: 0.8)
        case .done: Haptics.success()
        case .finish: Haptics.celebrate()
        case .undo: Haptics.impact(.rigid, intensity: 0.6)
        case .remove: Haptics.impact(.heavy, intensity: 0.7)
        case .send: Haptics.impact(.rigid, intensity: 0.8)
        case .warn: Haptics.warning()
        case .pick: Haptics.impact(.medium)
        case .drop: Haptics.impact(.rigid, intensity: 0.85)
        case .page: Haptics.impact(.light, intensity: 0.6)
        case .open: Haptics.impact(.soft, intensity: 0.75)
        case .close: Haptics.impact(.soft, intensity: 0.5)
        case .swipe: Haptics.impact(.light, intensity: 0.8)
        case .alarm: Haptics.celebrate()
        }
    }

    private static func sound(_ kind: Kind) -> String? {
        switch kind {
        case .select, .step, .pick, .warn: nil
        case .tap: nil
        case .add, .drop: "add"
        case .done: "done"
        case .undo: "undo"
        case .remove: "remove"
        case .send: "send"
        case .finish: "finish"
        case .page: "page"
        case .open: "open"
        case .close: "close"
        case .swipe: "swipe"
        case .alarm: "chime"
        }
    }

    /// 提示条出现时配哪种手感（按提示的话判断）。完成和撤销在别处已经给过，这里不重复。
    static func kind(forToast text: String) -> Kind? {
        if text.hasPrefix("已撤销") { return nil }
        if text.contains("闹钟") && !text.contains("取消") && !text.contains("关") { return .alarm }
        if text.contains("取消完成") { return .undo }
        if ["权限", "被关了", "不能", "请到", "重叠", "受保护", "含关联"].contains(where: text.contains) { return .warn }
        if text.contains("删除") || text.contains("删掉") { return .remove }
        if text.hasPrefix("目标已完成") || text.hasPrefix("阶段已验收") || text.hasPrefix("专注结束") { return .finish }
        if text.contains("完成") { return nil }
        if ["已改好", "已加上", "排好了", "已批量安排", "已重排"].contains(where: text.hasPrefix) { return .finish }
        if text.contains("复制") || text.contains("示例数据") || text == "已清空" { return .tap }
        return .add
    }

    /// 很轻的点击声，只给少数地方（换颜色、选心情）
    static func tick() {
        Haptics.selection()
        Player.shared.play("tick")
    }

    @MainActor
    final class Player {
        static let shared = Player()
        private var players: [String: AVAudioPlayer] = [:]
        private var last: [String: Date] = [:]
        private var ready = false

        func play(_ name: String) {
            guard Sounds.isEnabled else { return }
            // 测试和录屏时不出声
            if ProcessInfo.processInfo.arguments.contains("-pg.sample") { return }
            let now = Date()
            if let t = last[name], now.timeIntervalSince(t) < 0.12 { return }
            last[name] = now
            if !ready {
                ready = true
                // ambient：跟随静音键，和别的 App 的声音一起放，不抢音频
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            }
            let p: AVAudioPlayer
            if let cached = players[name] {
                p = cached
            } else {
                guard let url = Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Sounds"),
                      let made = try? AVAudioPlayer(contentsOf: url) else { return }
                made.volume = ["page", "close", "swipe"].contains(name) ? 0.35 : 0.55
                made.prepareToPlay()
                players[name] = made
                p = made
            }
            p.currentTime = 0
            p.play()
        }
    }
}
