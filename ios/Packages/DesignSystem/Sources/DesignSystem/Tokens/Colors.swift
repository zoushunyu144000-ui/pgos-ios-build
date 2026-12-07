import SwiftUI
import UIKit

// 颜色令牌 v2（M1.1）。依据 docs/research/tiimo-today-v373.md：
// 背景近白中性、正文近黑、紫色只做少量强调；层次靠「表面 + 极淡描边 + 很浅阴影」，不靠大面积色块。
// 代码里禁止写死色值，一律从这里取。

func pgDynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(pgHex: dark) : UIColor(pgHex: light)
    })
}

extension UIColor {
    convenience init(pgHex hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

public enum PGColor {
    /// 品牌紫：选中强调、完成勾、进度、AI 圆球
    public static var brand: Color { pgDynamic(0x7458E8, 0xA594F9) }  // 深色已提亮一档
    /// 品牌紫的第二色（AI 圆球渐变的亮端）
    public static var brandLight: Color { pgDynamic(0xB9A8FF, 0xC9BCFF) }
    /// 品牌浅底：极少量使用（例如选中的提议）
    public static var brandSoft: Color { pgDynamic(0xF4F1FE, 0x221D35) }  // v3 定稿值

    /// 页面底色：近白中性
    public static var canvas: Color { pgDynamic(0xFCFCFB, 0x0D0D0F) }
    /// 卡片表面
    public static var surface: Color { pgDynamic(0xFFFFFF, 0x18181B) }
    /// 次级表面：选中的日期格、输入框、按下态
    public static var surfaceMuted: Color { pgDynamic(0xF3F3F1, 0x242428) }
    /// 卡片描边（极淡）
    public static var hairline: Color { pgDynamic(0xEFEEEB, 0x2A2A2F) }  // Tiimo 实测 ≈#F7F6F5@0.8pt，我们用 0.5pt
    /// 卡片阴影色
    public static var shadow: Color { pgDynamic(0x1A1A1C, 0x000000) }

    public static var textPrimary: Color { pgDynamic(0x141416, 0xF4F4F5) }  // Tiimo 标题 #111717
    /// 副标题：深灰（Tiimo 的时间文字并不浅）
    public static var textSecondary: Color { pgDynamic(0x3E3E43, 0xB4B4BB) }  // Tiimo 时间 #363636
    public static var textTertiary: Color { pgDynamic(0x86868C, 0x8A8A92) }  // M1.3：对比度≥3.5（静态审查 B8）
    public static var separator: Color { pgDynamic(0xEDEDEA, 0x26262A) }

    public static var success: Color { pgDynamic(0x2F9E6E, 0x5FD3A0) }
    /// 只用于「需确认」提示，不用于失败态（过期一律变灰，不用红色）
    public static var attention: Color { pgDynamic(0xC2410C, 0xFDBA74) }
}

/// 一天中的分段（任意时间 / 上午 / 下午 / 晚上）标签底色：极淡色调
public enum PGSectionTint {
    public static var anytime: Color { pgDynamic(0xF2F2F0, 0x222225) }
    public static var morning: Color { pgDynamic(0xFFF1E6, 0x30241B) }
    public static var afternoon: Color { pgDynamic(0xFDEDF2, 0x311F28) }
    public static var evening: Color { pgDynamic(0xEFEDFB, 0x24203A) }
}

/// 图标圆的柔和底色：8 种，每色有底色（fill）和深色（ink）。
public enum BlockColor: String, CaseIterable, Sendable, Hashable {
    case lilac, peach, mint, sky, butter, rose, sage, sand

    public var fill: Color {
        switch self {
        case .lilac: pgDynamic(0xECE7FF, 0x2E2752)
        case .peach: pgDynamic(0xFFE9DD, 0x45291E)
        case .mint: pgDynamic(0xDFF4E9, 0x1C372C)
        case .sky: pgDynamic(0xE1EFFF, 0x1C2D45)
        case .butter: pgDynamic(0xFFF3CC, 0x3B3317)
        case .rose: pgDynamic(0xFFE4EE, 0x43202D)
        case .sage: pgDynamic(0xE8EFDF, 0x283222)
        case .sand: pgDynamic(0xF2ECE4, 0x332E28)
        }
    }

    public var ink: Color {
        switch self {
        case .lilac: pgDynamic(0x5A44C0, 0xCBC0FF)
        case .peach: pgDynamic(0xAE5126, 0xFFC4A6)
        case .mint: pgDynamic(0x217552, 0x9CE2C3)
        case .sky: pgDynamic(0x2867AD, 0xAACFFF)
        case .butter: pgDynamic(0x846500, 0xF0D77E)
        case .rose: pgDynamic(0xAD3866, 0xFFB5D0)
        case .sage: pgDynamic(0x52693A, 0xC6DCAA)
        case .sand: pgDynamic(0x75614B, 0xDCCDB8)
        }
    }
}
