import SwiftUI

// 字体令牌 v3（M1.3，老板 12-06：统一字体语言，不混用衬线与无衬线）。
// - 全部系统无衬线（中文苹方），见 .claude/skills/personal-growth-ui/references/today-v3-spec.md 第 2 节；
// - 正文用系统无衬线（中文苹方），标题 medium、副标题 regular，整体比 M1 轻一档；
// - 全部基于 Dynamic Type 文本样式，跟随用户字号设置。
public enum PGFont {
    /// 页面大标题（星期、页面名）：无衬线 22 semibold
    public static var display: Font { .system(.title2, weight: .semibold) }
    /// 日期条数字：无衬线 15 medium
    public static var dateNumber: Font { .system(.subheadline, weight: .medium) }
    /// 区块标签（年度方向、正在进行、接下来）：12 semibold
    public static var blockLabel: Font { .system(.caption, weight: .semibold) }
    /// 年月、分段标签等小号字（配合字距使用）
    public static var eyebrow: Font { .system(.footnote, weight: .medium) }
    public static var sectionLabel: Font { .system(.caption, weight: .medium) }
    /// 任务卡标题 15 medium（中文字形比 Tiimo 英文满，16 会让两行超高）
    public static var rowTitle: Font { .system(.subheadline, weight: .medium) }
    /// 任务卡副标题 13 regular
    public static var rowMeta: Font { .system(.footnote) }

    /// 以下为通用样式（其它页面沿用）
    public static var title: Font { .system(.title3, weight: .semibold) }
    public static var headline: Font { .system(.body, weight: .medium) }
    public static var body: Font { .system(.body) }
    public static var bodyEmphasis: Font { .system(.body, weight: .medium) }
    public static var meta: Font { .system(.subheadline) }
    public static var caption: Font { .system(.caption) }
    public static var tabLabel: Font { .system(.caption2, weight: .medium) }
    public static var timer: Font { .system(size: 56, weight: .light).monospacedDigit() }
}

public enum PGTracking {
    /// 大写字母标签的字距
    public static let label: CGFloat = 0.8
}
