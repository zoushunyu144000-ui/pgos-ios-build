import AudioToolbox
import Foundation

// 音效（G-0207）：只给「完成勾选、专注结束、AI 改日程确认」三处，普通导航不发声。
// 用系统自带短音（AudioServices），不带音频文件，没有授权问题；系统短音遵守静音键，也不会打断别的 App 的音频。
// 设置里单独开关；0.4 秒内只响一次，避免叠播。
@MainActor
public enum Sounds {
    public static let settingKey = "pg.sounds.enabled"
    private static var lastPlay = Date.distantPast

    public static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    public enum Cue {
        case done      // 勾选完成
        case finish    // 专注结束
        case confirm   // AI 改日程确认

        var id: SystemSoundID {
            switch self {
            case .done: 1104      // 轻点
            case .finish: 1025    // 提示
            case .confirm: 1057   // 短 tink
            }
        }
    }

    public static func play(_ cue: Cue) {
        guard isEnabled else { return }
        let now = Date()
        guard now.timeIntervalSince(lastPlay) > 0.4 else { return }
        lastPlay = now
        AudioServicesPlaySystemSound(cue.id)
    }
}