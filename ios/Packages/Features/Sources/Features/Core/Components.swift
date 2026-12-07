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
            content.frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 0.8))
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
            .padding(.horizontal, 13).frame(height: 30)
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
            .frame(width: 26, height: 26)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: on)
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
            .overlay(shape.strokeBorder(V4.cardLine, lineWidth: 1))
            .modifier(ShadowMod(strong: strong))
    }
}

/// 普通任务卡（第 8 版）：立体图标 + 粗标题 + 时间 / 截止 + 勾选圈（高 58）
struct TaskCard: View {
    var emoji: String
    var tint: Color
    var title: String
    var subtitle: String
    var done: Bool
    var accent: String? = nil
    var onCheck: (() -> Void)?
    var body: some View {
        HStack(spacing: 12) {
            Glyph(emoji: emoji, tint: tint).opacity(done ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(done ? V4.doneText : V4.ink).strikethrough(done, color: V4.doneText)
                    .lineLimit(2)
                Text("\(Text(subtitle).foregroundStyle(done ? V4.doneText : V4.meta2))\(Text(accent.map { "  ·  " + $0 } ?? "").foregroundStyle(V4.deadline).fontWeight(.medium))")
                    .font(.system(size: 13)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let onCheck { CheckCircle(on: done, action: onCheck).padding(.trailing, -9) }
        }
        .padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 8).frame(minHeight: V4.cardH)
        .modifier(V8CardMod(radius: 18))
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: done)
    }
}

/// 现在正在进行的卡（第 8 版）：更大、左右外扩、黑色「开始 ▶」、底部内嵌进度条
struct NowCard: View {
    var emoji: String
    var tint: Color
    var title: String
    var subtitle: String
    var progress: Double
    var onFocus: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Glyph(emoji: emoji, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(V4.ink).lineLimit(2)
                Text(subtitle).font(.system(size: 13.5)).foregroundStyle(V4.meta2).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: onFocus) {
                HStack(spacing: 6) {
                    Text("开始").font(.system(size: 15, weight: .bold))
                    Image(systemName: "play.fill").font(.system(size: 11))
                }
                .foregroundStyle(V4.bg).padding(.horizontal, 16).frame(height: 34).background(V4.ink, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("now.start")
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 16).frame(minHeight: V4.nowH)
        .overlay(alignment: .bottom) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(V4.brandSoft)
                    Capsule().fill(V4.brand).frame(width: g.size.width * max(0, min(1, progress)))
                }
            }
            .frame(height: 3).padding(.horizontal, 16).padding(.bottom, 7)
        }
        .modifier(V8CardMod(radius: 24, strong: true))
        .padding(.horizontal, -6)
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
        .font(V4Font.meta).foregroundStyle(V4.t3).padding(.leading, 12).frame(height: 26)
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
            .font(.system(size: 13.5)).padding(.leading, 12).padding(.trailing, 13).frame(height: 38).contentShape(Rectangle())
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
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { t in
                    Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { tab = t } } label: {
                        icon(t)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(tab == t ? V4.ink : V4.t2)
                            .frame(width: 62, height: 44)
                            .background {
                                if tab == t {
                                    // 12-07 验收：深色下白底配亮图标看不见，深色改成淡一层的灰
                                    Capsule().fill(Color.white.opacity(scheme == .dark ? 0.16 : 0.85))
                                        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                                        .matchedGeometryEffect(id: "sel", in: sel)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.title)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 5).frame(width: 268, height: 56)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.7), lineWidth: 0.8))
            .modifier(ShadowMod(strong: true))
            Spacer()
            Button(action: onAI) {
                Image(systemName: "sparkle").font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(V4.brand, in: Circle())
                    .shadow(color: Color(uiColor: UIColor(v4: 0x8C7BF3, alpha: 0.4)), radius: 12, y: 8)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("AI 与收集")
        }
        .padding(.horizontal, V4.pad)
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
        }
    }
}

enum AppTab: String, CaseIterable, Hashable, Sendable {
    case today, plan, lists, review
    var title: String {
        switch self {
        case .today: "今天"
        case .plan: "计划"
        case .lists: "清单"
        case .review: "回顾"
        }
    }
}

/// 提示条（可撤销）
struct ToastView: View {
    var text: String
    var undo: (() -> Void)?
    var body: some View {
        HStack(spacing: 12) {
            Text(text).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
            if let undo { Button("撤销", action: undo).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color(uiColor: UIColor(v4: 0xB9AAFF))) }
        }
        .foregroundStyle(V4.bg).padding(.horizontal, 16).frame(height: 40).background(V4.ink, in: Capsule())
    }
}
