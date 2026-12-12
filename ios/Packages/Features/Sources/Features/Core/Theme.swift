import SwiftUI
import UIKit

// 设计系统 v2（V4 定稿）令牌。正本：docs/04-design-system.md。页面里不写死色值和尺寸。

extension UIColor {
    convenience init(v4: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((v4 >> 16) & 0xFF) / 255, green: CGFloat((v4 >> 8) & 0xFF) / 255,
                  blue: CGFloat(v4 & 0xFF) / 255, alpha: alpha)
    }
}

/// 按浅色 / 深色返回颜色
func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(v4: dark) : UIColor(v4: light) })
}

/// 两色按比例混合（a 占 p）
func mixHex(_ a: UInt32, _ b: UInt32, _ p: Double) -> UInt32 {
    func ch(_ x: UInt32, _ s: UInt32) -> Double { Double((x >> s) & 0xFF) }
    func m(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) * p + ch(b, s) * (1 - p)).rounded()) }
    return (m(16) << 16) | (m(8) << 8) | m(0)
}

enum V4 {
    static let bg = dyn(0xFBFAF8, 0x0F0F12)
    static let card = dyn(0xFFFFFF, 0x1B1B20)
    static let sheet = dyn(0xFFFFFF, 0x1F1F25)
    static let ink = dyn(0x1B1A1F, 0xF1F0F4)
    static let t2 = dyn(0x7C7A80, 0xB4B2BC)
    static let t3 = dyn(0x8D8B93, 0x8E8C97)
    static let soft = dyn(0xF2F1EF, 0x26262C)
    static let line = dyn(0xECEBE8, 0x2C2C33)
    static let brand = dyn(0x8C7BF3, 0x8B74F0)
    static let brandInk = dyn(0x6E5BE6, 0xB9AAFF)
    static let brandSoft = dyn(0xEEEAFE, 0x2A2343)
    static let warn = dyn(0xC27412, 0xF0B04F)
    static let warnDot = dyn(0xD98A1C, 0xF0A33C)
    static let dash = dyn(0xC4C0CC, 0x4A4854)
    static let lifeFill = dyn(0xF5F4F1, 0x1E1E23)
    static let todayCol = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(v4: 0x8B74F0, alpha: 0.08) : UIColor(v4: 0xF6F4FE) })
    static let bubble = dyn(0xF2F1EF, 0x22222A)
    static let am = dyn(0xFDEEE5, 0x2F271C)
    static let pm = dyn(0xFCEAF1, 0x2E1F27)
    static let eve = dyn(0xEEEBFC, 0x251F3A)
    static let any = dyn(0xF1F0EE, 0x24242A)
    // 第 8 版「今天」页
    static let meta2 = dyn(0x3D3C42, 0xC9C7D0)
    static let doneText = dyn(0xA9A7AD, 0x6E6C75)
    static let cardLine = dyn(0xEFEEEC, 0x2C2C33)
    static let deadline = dyn(0xD47A2C, 0xF0A35C)
    static let pillInk = dyn(0x2E2D33, 0xE6E4EC)
    static let weekNum = dyn(0x9C9AA0, 0x8E8C97)
    static let weekSel = dyn(0xF0EFED, 0x26262C)

    static let pad: CGFloat = 20
    static let cardH: CGFloat = 46
    static let timelineTimeWidth: CGFloat = 48
    static let listHeaderHeight: CGFloat = 49
    static let taskGlyph: CGFloat = 28
    static let glyph: CGFloat = 38
    static let touchTarget: CGFloat = 44
    static let dayCellHeight: CGFloat = 54
    static let periodHeight: CGFloat = 27
    static let navigationHeight: CGFloat = 52
    static let navigationItemWidth: CGFloat = 56
    static let navigationInset: CGFloat = 6
    static let navigationClearance: CGFloat = 28
    static let navigationSurface = dyn(0xFFFFFF, 0x1B1B20).opacity(0.74)
    static let navigationSelection = dyn(0xE1DDEB, 0x4B4856)
    static let weekFixed = dyn(0xF3F1EE, 0x242429)
    static let weekColumnSpacing: CGFloat = 4
    static let celebrationWidth: CGFloat = 60
    static let sectionSpacing: CGFloat = 10
    static let cardInset: CGFloat = 10
    static let cardSpacing: CGFloat = 4
    static let weekHourHeights: [CGFloat] = [27, 33, 40]
    static let defaultWeekZoom = 2
    static let panelRadius: CGFloat = 16
    static let focusRing: CGFloat = 256
    static let focusRingStroke: CGFloat = 22
}

struct ShadowMod: ViewModifier {
    var strong: Bool
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        if scheme == .dark {
            content
        } else if strong {
            content.shadow(color: .black.opacity(0.04), radius: 2, y: 2).shadow(color: .black.opacity(0.09), radius: 14, y: 10)
        } else {
            content.shadow(color: .black.opacity(0.03), radius: 1, y: 1).shadow(color: .black.opacity(0.035), radius: 5, y: 2)
        }
    }
}

extension View {
    /// 卡片：白底 + 圆角 + 很淡的阴影（深色用 0.5pt 细边）
    func v4Card(_ radius: CGFloat = 14, strong: Bool = false) -> some View {
        modifier(CardMod(radius: radius, strong: strong))
    }
}

struct CardMod: ViewModifier {
    var radius: CGFloat
    var strong: Bool
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(V4.card, in: shape)
            .overlay(shape.stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.clear, lineWidth: 0.5))
            .modifier(ShadowMod(strong: strong))
    }
}

/// 时间块与目标色板（docs/04 第 2.2 节）
struct Palette: Sendable {
    let block: UInt32, ink: UInt32, tint: UInt32, dot: UInt32
    var darkMix: Double = 0.30

    func blockColor() -> Color { dyn(block, mixHex(block, 0x18181C, darkMix)) }
    func inkColor() -> Color { dyn(ink, mixHex(block, 0xFFFFFF, 0.8)) }
    func tintColor() -> Color { dyn(tint, mixHex(tint, 0x1B1B20, 0.18)) }
    func dotColor() -> Color { dyn(dot, dot) }

    /// 固定行程默认：灰蓝，比原来的灰底灰字看得清（Build 26）
    static let fixed = Palette(block: 0xD9E0EA, ink: 0x3A475A, tint: 0xEDF1F6, dot: 0x7D8BA1)
    /// 生活必需默认：暖沙色（午餐、睡觉这些），在周视图里也看得见
    static let life = Palette(block: 0xF0E6D2, ink: 0x6B5427, tint: 0xF7F1E5, dot: 0xB89A5C)
    static let appt = Palette(block: 0xE8D3BF, ink: 0x74502F, tint: 0xF5EADF, dot: 0xC08A5A)
    static let task = Palette(block: 0x9ED6CF, ink: 0x155D59, tint: 0xDCF0EE, dot: 0x2F9C93)
    static let goals: [Palette] = [
        Palette(block: 0xF2BBD0, ink: 0x8E2F55, tint: 0xFCE4EC, dot: 0xE8739B),
        Palette(block: 0xBACFF2, ink: 0x224F9E, tint: 0xE4ECFB, dot: 0x5C8FE0),
        Palette(block: 0xEDD48F, ink: 0x7A4E06, tint: 0xF7EDD2, dot: 0xD9A62C, darkMix: 0.48),
        Palette(block: 0xB6DEC3, ink: 0x1F6340, tint: 0xE2F2E6, dot: 0x4CAF77),
        Palette(block: 0xF7C3AE, ink: 0x8A3416, tint: 0xFDE7DD, dot: 0xE5734A),
        Palette(block: 0xDAD6E6, ink: 0x4E4860, tint: 0xECEAF3, dot: 0x8B82AE),
    ]
    static func goal(_ i: Int) -> Palette { goals[((i % goals.count) + goals.count) % goals.count] }

    /// 每件事可以自己挑的颜色（存的是这里的序号）。顺序固定，只能往后加。
    static let choices: [Palette] = [
        Palette(block: 0xD9D2F6, ink: 0x4A3B9C, tint: 0xEFEBFD, dot: 0x8C7BF3),
        goals[1], goals[3], task, goals[2], goals[4], goals[0], appt, fixed, life,
        Palette(block: 0xF1BCB8, ink: 0x8C2620, tint: 0xFCE6E4, dot: 0xDF5A50),
    ]
    static let choiceNames = ["紫", "蓝", "绿", "青", "黄", "橙", "粉", "棕", "灰蓝", "沙", "红"]
    static func choice(_ i: Int) -> Palette { choices[((i % choices.count) + choices.count) % choices.count] }
}

enum V4Font {
    static let title = Font.system(size: 26, weight: .medium)
    static let todayTitleSize: CGFloat = 26
    static let h1 = Font.system(size: 24, weight: .semibold)
    static let sheetTitle = Font.system(size: 20, weight: .semibold)
    static let nowTitle = Font.system(size: 17, weight: .semibold)
    static let cardTitle = Font.system(size: 14, weight: .semibold)
    static let body = Font.system(size: 15)
    static let meta = Font.system(size: 12)
    static let cap = Font.system(size: 12, weight: .semibold)
    static let pill = Font.system(size: 12, weight: .medium)
    static func num(_ s: CGFloat) -> Font { .system(size: s, design: .serif) }
}

/// 全 App 只用这 5 种动效（docs/05）。页面里不再自己写时长和弹簧参数。
enum Anim {
    /// 按下、勾选、切换选中
    static let quick = Animation.spring(duration: 0.25, bounce: 0.1)
    /// 展开收起、换周换天、提示条进出
    static let smooth = Animation.spring(duration: 0.35, bounce: 0)
    /// 完成后的回弹、拖动松手落位
    static let soft = Animation.spring(duration: 0.45, bounce: 0.2)
    /// 拖动跟手
    static let follow = Animation.interactiveSpring(response: 0.25, dampingFraction: 0.86)
    /// 系统开了「减少动态效果」时用的短淡入淡出
    static let fade = Animation.easeInOut(duration: 0.2)

    /// 开了减少动态效果：位移类动画换成淡入淡出
    static func calm(_ a: Animation, _ reduceMotion: Bool) -> Animation { reduceMotion ? fade : a }
}
