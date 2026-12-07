import SwiftUI

// 间距、圆角、尺寸、层次令牌 v2（M1.1）。数值依据 docs/research/tiimo-today-v373.md。
public enum PGSpacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 20
    public static let xxl: CGFloat = 24
    public static let xxxl: CGFloat = 32
    /// 页面左右边距（Tiimo 实测 20）
    public static let page: CGFloat = 20
    /// 任务卡之间（Tiimo 实测卡间 10.3，节距 57.4）
    public static let row: CGFloat = 10
    /// 分段之间（Tiimo 实测约 24）
    public static let section: CGFloat = 24
}

public enum PGRadius {
    public static let small: CGFloat = 8
    /// 日期格
    public static let cell: CGFloat = 12
    /// 任务卡、时间块（Tiimo 实测约 14）
    public static let block: CGFloat = 14
    public static let card: CGFloat = 20
    /// 正在进行色块（today-v3-spec 第 4 节）
    public static let active: CGFloat = 16
}

public enum PGLayout {
    /// 时间线 1 小时高度（周视图、拖动演示用）
    public static let hourHeight: CGFloat = 120
    public static let timeGutter: CGFloat = 46
    /// 底部胶囊高度（Tiimo 实测约 49；M1 的 56 过厚）
    public static let tabBarHeight: CGFloat = 51
    /// 底部胶囊单个图标的点击区宽度
    public static let tabItemWidth: CGFloat = 58
    /// AI 圆球直径（Tiimo 实测约 50）
    public static let aiPillSize: CGFloat = 50
    /// 任务卡最小高度（Tiimo 实测 47；留出 44 点击区取 50）
    public static let rowHeight: CGFloat = 47
    /// 图标圆直径（Tiimo 实测 30.3）
    public static let badge: CGFloat = 30
    /// 图标距卡片左边（实测 11）、图标到文字（实测 8.2）
    public static let rowLeading: CGFloat = 11
    public static let badgeGap: CGFloat = 8
    /// 勾选圈直径（Tiimo 实测 20）
    public static let check: CGFloat = 20
    /// 顶部小胶囊、圆按钮高度
    public static let topControl: CGFloat = 40
    /// 滚动内容底部留白，避免被悬浮胶囊挡住
    public static let tabBarClearance: CGFloat = 96
    /// 最小点击区（HIG）
    public static let minTap: CGFloat = 44
}

/// 层次：表面靠极淡描边 + 很浅阴影区分，抬起态加深阴影。
public enum PGElevation {
    case flat, card, raised, lifted

    var shadowOpacity: Double {
        switch self {
        case .flat: 0
        case .card: 0.06
        case .raised: 0.07
        case .lifted: 0.16
        }
    }

    var shadowRadius: CGFloat {
        switch self {
        case .flat: 0
        case .card: 1.5
        case .raised: 3
        case .lifted: 20
        }
    }

    var shadowY: CGFloat {
        switch self {
        case .flat: 0
        case .card: 1.5
        case .raised: 2
        case .lifted: 10
        }
    }
}

public extension View {
    /// 统一的卡片表面：底色 + 极淡描边 + 阴影层级
    func pgSurface(radius: CGFloat = PGRadius.block, elevation: PGElevation = .card) -> some View {
        self
            .background(PGColor.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(PGColor.hairline, lineWidth: 0.5)
            )
            .shadow(color: PGColor.shadow.opacity(elevation.shadowOpacity), radius: elevation.shadowRadius, y: elevation.shadowY)
    }
}
