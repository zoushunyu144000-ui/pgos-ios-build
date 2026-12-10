import enum DesignSystem.Sounds
import func DesignSystem.pgHapticsEnabled
import SwiftUI

/// 第 8 版立体图标（Microsoft Fluent Emoji 3D，MIT）。常用 emoji 换成立体图，其余仍用系统 emoji。
enum Emoji3D {
    static let map: [String: String] = [
        "🛏": "bed", "😴": "bed", "🚲": "bike", "🚴": "bike", "📖": "book", "📚": "book", "📝": "book",
        "🧹": "broom", "🧺": "broom", "💡": "bulb", "📅": "calendar", "🗓": "calendar", "🛒": "cart",
        "📊": "chart", "📈": "chart", "🙏": "hands", "⏳": "hourglass", "⌛": "hourglass", "📥": "inbox", "📦": "inbox",
        "💻": "laptop", "🖥": "laptop", "🎤": "mic", "🎙": "mic", "🌙": "moon", "🌛": "moon", "🎵": "music", "🎶": "music",
        "🎉": "party", "🥳": "party", "📷": "photo", "📸": "photo", "🖼": "photo", "📍": "pin", "📌": "pin",
        "🤖": "robot", "🌸": "sakura", "🥗": "salad", "🍜": "salad", "🍲": "salad", "🍱": "salad",
        "🏪": "shop", "🛍": "shop", "✨": "sparkles", "☀": "sun", "🌅": "sunrise", "🌄": "sunrise",
        "🍵": "tea", "☕": "tea", "💼": "work", "⚡": "zap",
    ]
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()

    static func image(_ emoji: String) -> UIImage? {
        let k = String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F }))
        guard let name = map[k] else { return nil }
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Emoji3D"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }
}

/// 活动图形：柔和色圆底 + 立体图标（没有立体图时用系统 emoji）
struct Glyph: View {
    var emoji: String
    var tint: Color
    var size: CGFloat = V4.glyph
    var body: some View {
        Group {
            if let img = Emoji3D.image(emoji) {
                Image(uiImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(width: size * 0.66, height: size * 0.66)
            } else {
                Text(emoji).font(.system(size: size * 0.55))
            }
        }
        .frame(width: size, height: size)
        .background(tint, in: Circle())
    }
}

/// 顶部浮动玻璃按钮（第 8 版：玻璃只用在按钮上）
struct GlassCircle<L: View>: View {
    var label: String
    var action: () -> Void
    @ViewBuilder var content: L
    var body: some View {
        Button(action: action) {
            content.frame(width: V4.touchTarget, height: V4.touchTarget)
                .background(V4.card, in: Circle())
                .overlay(Circle().strokeBorder(V4.line, lineWidth: 0.8))
                .modifier(ShadowMod(strong: false))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct RoundButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(V4.ink)
                .frame(width: 36, height: 36).v4Card(18)
                .frame(width: V4.touchTarget, height: V4.touchTarget).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct Chip: View {
    var symbol: String?
    var title: String
    var soft = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                Text(title).font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(soft ? V4.brandInk : V4.ink)
            .padding(.horizontal, 12).frame(height: 34)
            .background(soft ? AnyShapeStyle(V4.brandSoft) : AnyShapeStyle(V4.card), in: Capsule())
            .modifier(ShadowMod(strong: false))
        }
        .buttonStyle(PressStyle())
    }
}

struct PillButton: View {
    enum Kind { case primary, secondary, text }
    var title: String
    var kind: Kind = .primary
    var symbol: String?
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)) }
                Text(title).font(.system(size: 15.5, weight: .semibold))
            }
            .foregroundStyle(kind == .primary ? Color.white : kind == .text ? V4.brandInk : V4.ink)
            .padding(.horizontal, 18).frame(maxWidth: kind == .primary ? .infinity : nil).frame(height: 46)
            .background(kind == .primary ? AnyShapeStyle(V4.brand) : kind == .secondary ? AnyShapeStyle(V4.soft) : AnyShapeStyle(Color.clear), in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// 按下轻微缩小回弹
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 时段胶囊（上午 / 下午 / 晚上 / 随时）
struct SectionPill: View {
    var title: String
    var fill: Color
    var body: some View {
        Text(title).font(V4Font.pill).tracking(0.5).foregroundStyle(V4.t2)
            .padding(.horizontal, 10).frame(height: 24).background(fill, in: Capsule())
    }
}

/// 第 8 版时段胶囊：图标 + 名字 +（数量）+ 会转的小箭头，点了收起 / 展开
struct TimePill: View {
    var symbol: String
    var title: String
    var count: Int
    var fill: Color
    var open: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                Text("\(title) (\(count))").font(.system(size: 13, weight: .semibold)).tracking(1.5)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(open ? 0 : -90))
            }
            .foregroundStyle(V4.pillInk)
            .padding(.horizontal, 11).frame(height: V4.periodHeight)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct CheckCircle: View {
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(V4.ink, lineWidth: 2)
                    .background(Circle().fill(on ? V4.ink : Color.clear))
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(V4.bg) }
            }
            .frame(width: 22, height: 22)
            .frame(width: V4.touchTarget, height: V4.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "已完成" : "标记完成")
    }
}

/// 第 8 版实色卡片：白底、圆角、1 像素淡边、很淡的阴影
struct V8CardMod: ViewModifier {
    var radius: CGFloat
    var strong = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(V4.card, in: shape)
            .overlay(shape.strokeBorder(V4.cardLine, lineWidth: 1).allowsHitTesting(false))
            .modifier(ShadowMod(strong: strong))
    }
}

/// 今天和清单共用的活动行。进行中只改变底色、进度与操作。
struct TaskCard: View {
    var emoji: String
    var tint: Color
    var title: String
    var subtitle: String
    var done: Bool
    var accent: String? = nil
    var progress: Double? = nil
    var onFocus: (() -> Void)? = nil
    var selection: Bool? = nil
    var onMore: (() -> Void)? = nil
    var onCheck: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.swipeAllowsControlActivation) private var allowsControlActivation
    @ScaledMetric(relativeTo: .subheadline) private var titleSize = 14.0

    var body: some View {
        HStack(spacing: 8) {
            Glyph(emoji: emoji, tint: tint, size: V4.taskGlyph).opacity(done ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: titleSize, weight: .medium))
                    .foregroundStyle(done ? V4.t2 : V4.ink)
                    .strikethrough(done, color: V4.doneText)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = accent ?? (subtitle.isEmpty ? nil : subtitle) {
                    Text(detail).font(.caption).foregroundStyle(accent == nil ? V4.t2 : V4.deadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onMore {
                Button {
                    if allowsControlActivation() { onMore() }
                } label: {
                    Image(systemName: "ellipsis").font(.caption.weight(.semibold))
                        .foregroundStyle(V4.t2)
                        .frame(width: V4.touchTarget, height: V4.touchTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -8)
                .accessibilityLabel("更多操作")
            }
            if let selection {
                Image(systemName: selection ? "checkmark.square.fill" : "square")
                    .foregroundStyle(selection ? V4.brandInk : V4.t2)
                    .frame(width: V4.touchTarget, height: V4.touchTarget)
                    .accessibilityHidden(true)
            } else if let onFocus {
                Button {
                    if allowsControlActivation() { onFocus() }
                } label: {
                    Group {
                        if typeSize.isAccessibilitySize { Image(systemName: "play.fill") }
                        else { Label("开始", systemImage: "play.fill").labelStyle(.titleAndIcon) }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(V4.bg).padding(.horizontal, 8).frame(height: 27)
                    .background(V4.ink, in: Capsule())
                    .frame(minWidth: V4.touchTarget, minHeight: V4.touchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("now.start")
                .accessibilityLabel("开始专注")
            } else if let onCheck {
                CheckCircle(on: done) {
                    if allowsControlActivation() { onCheck() }
                }
                .padding(.trailing, -7)
            }
        }
        .padding(.horizontal, V4.cardInset)
        .padding(.vertical, 1)
        .frame(minHeight: V4.cardH)
        .background(progress == nil ? Color.clear : V4.brandSoft.opacity(0.32), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomLeading) {
            if let progress {
                GeometryReader { proxy in
                    Capsule().fill(V4.brand)
                        .frame(width: max(0, proxy.size.width - 20) * min(1, max(0, progress)))
                        .padding(.leading, V4.cardInset)
                }
                .frame(height: 2).padding(.bottom, 1)
                .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .modifier(V8CardMod(radius: 14))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: done)
    }
}

struct LifeRow: View {
    var time: String
    var title: String
    var body: some View {
        HStack(spacing: 10) {
            Text(time).frame(width: 40, alignment: .leading).monospacedDigit()
            Text(title)
            Spacer()
        }
        .font(.caption).foregroundStyle(V4.t2).frame(minHeight: 26)
    }
}

struct FreeRow: View {
    var time: String
    var minutes: Int
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(time).frame(width: 40, alignment: .leading).monospacedDigit().foregroundStyle(V4.t3)
                Text("空闲 \(Cal.dur(minutes))").foregroundStyle(V4.t2)
                Spacer()
                Text("安排").fontWeight(.semibold).foregroundStyle(V4.brandInk)
            }
            .font(.system(size: 13.5)).padding(.leading, 12).padding(.trailing, 13).frame(minHeight: V4.touchTarget).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 分组列表（白底圆角 16）
struct Group16<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }.padding(.horizontal, 14).v4Card(16)
    }
}

struct ListRow: View {
    var title: String
    var subtitle: String?
    var trailing: String?
    var warn = false
    var showChevron = true
    var body: some View {
        HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15.5)).foregroundStyle(V4.ink)
                if let subtitle, !subtitle.isEmpty { Text(subtitle).font(V4Font.meta).foregroundStyle(warn ? V4.warn : V4.t2) }
            }
            .padding(.vertical, 9)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 14, weight: .medium)).foregroundStyle(V4.t2).monospacedDigit() }
            if showChevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(V4.t3) }
        }
        .frame(minHeight: 50).contentShape(Rectangle())
    }
}

struct CapTitle: View {
    var text: String
    var body: some View {
        Text(text).font(V4Font.cap).foregroundStyle(V4.t2).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
    }
}

/// 底部：苹果玻璃胶囊（4 个图标入口，选中底块弹簧滑动）+ 实色紫色 AI 圆球。玻璃只用在浮动的按钮上，卡片保持实色。
struct BottomBar: View {
    @Binding var tab: AppTab
    var dayNumber: Int
    var onAI: () -> Void
    @Namespace private var sel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 0) {
                    HStack {
                        tabs
                            .background(V4.navigationSurface, in: Capsule())
                            .glassEffect(.regular, in: .capsule)
                        Spacer(minLength: 12)
                        ai.glassEffect(.regular.tint(V4.brand).interactive(), in: .circle)
                    }
                }
            } else {
                HStack {
                    tabs
                        .background(V4.navigationSurface, in: Capsule())
                        .background(.thickMaterial, in: Capsule())
                    Spacer(minLength: 12)
                    ai.background(V4.brand.opacity(0.85), in: Circle())
                        .background(.regularMaterial, in: Circle())
                }
                .modifier(ShadowMod(strong: true))
            }
        }
        .padding(.horizontal, V4.pad)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78)) { tab = t }
                } label: {
                    icon(t)
                        .font(.system(size: 20))
                        .foregroundStyle(tab == t ? V4.ink : V4.t2)
                        .frame(width: V4.navigationItemWidth, height: V4.touchTarget)
                        .background {
                            if tab == t {
                                Capsule().fill(V4.navigationSelection)
                                    .matchedGeometryEffect(id: "sel", in: sel)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
        .padding(.horizontal, V4.navigationInset)
        .frame(height: V4.navigationHeight)
        .sensoryFeedback(.selection, trigger: tab)
    }

    private var ai: some View {
        Button(action: onAI) {
            Image(systemName: "sparkle").font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                .frame(width: V4.navigationHeight, height: V4.navigationHeight)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("AI 与收集")
    }

    @ViewBuilder func icon(_ t: AppTab) -> some View {
        switch t {
        case .today: Image(systemName: "checkmark.square")
        case .plan:
            ZStack {
                Image(systemName: "calendar")
                Text("\(dayNumber)").font(.system(size: 7.5, weight: .bold)).offset(y: 3)
            }
        case .lists: Image(systemName: "list.bullet")
        case .review: Image(systemName: "chart.bar")
        case .ai: Image(systemName: "sparkles")
        }
    }
}

enum AppTab: String, CaseIterable, Hashable, Sendable {
    case today, plan, lists, review, ai
    var title: String {
        switch self {
        case .today: "今天"
        case .plan: "计划"
        case .lists: "清单"
        case .review: "回顾"
        case .ai: "AI助手"
        }
    }
}

/// 提示条（可撤销）
struct ToastView: View {
    var text: String
    var undo: (() -> Void)?
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 13.5, weight: .medium))
            if let undo {
                Button(action: undo) {
                    Text("撤销")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(uiColor: UIColor(v4: 0xB9AAFF)))
                        .frame(minWidth: V4.touchTarget, minHeight: V4.touchTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("toast.undo")
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote)
                        .frame(width: V4.touchTarget, height: V4.touchTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("关闭提示")
            }
        }
        .foregroundStyle(V4.bg).padding(.horizontal, 16).frame(minHeight: V4.touchTarget).background(V4.ink, in: Capsule())
    }
}
