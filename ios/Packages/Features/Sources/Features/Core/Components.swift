import enum DesignSystem.Sounds
import func DesignSystem.pgHapticsEnabled
import SwiftUI

/// 第 8 版立体图标（Microsoft Fluent Emoji 3D，MIT）。常用 emoji 换成立体图，其余仍用系统 emoji。
enum Emoji3D {
    static let map: [String: String] = [
        "🛏": "bed", "😴": "bed", "🚲": "bike", "🚴": "bike", "📖": "book", "📚": "book", 
        "🧹": "broom", "💡": "bulb", "📅": "calendar", "🗓": "calendar", "🛒": "cart",
        "📊": "chart", "📈": "chart", "⏳": "hourglass", "⌛": "hourglass", "📥": "inbox", 
        "💻": "laptop", "🖥": "laptop", "🎤": "mic", "🎙": "mic", "🌙": "moon", "🌛": "moon", "🎵": "music", "🎶": "music",
        "🎉": "party", "🥳": "party", "📷": "photo", "📸": "photo", "🖼": "photo", "📍": "pin", "📌": "pin",
        "🤖": "robot", "🌸": "sakura", "🥗": "salad", "🍱": "salad",
        "🏪": "shop", "✨": "sparkles", "☀": "sun", "🌅": "sunrise", "🌄": "sunrise",
        "🍵": "tea", "☕": "coffee", "💼": "work", "⚡": "zap",
        "✈": "airplane", "🛫": "airplane", "🚕": "taxi", "🚖": "taxi", "🚗": "car", "🚙": "car", "🚇": "metro", "🚌": "bus",
        "🧳": "luggage", "🏨": "hotel", "🛂": "passport", "🏖": "beach", "🗺": "map", "🦷": "tooth", "🏥": "hospital",
        "💊": "pill", "🩺": "stethoscope", "🏃": "running", "🏋": "lifting", "🧘": "yoga", "🏊": "swim", "⚽": "soccer",
        "🏀": "basketball", "🍳": "cooking", "🍽": "plate", "🍲": "pot", "🎂": "cake", "🍰": "cake", "🎁": "gift", "🧼": "soap",
        "🚿": "shower", "🪥": "toothbrush", "🧾": "receipt", "💰": "moneybag", "💳": "card", "🏦": "bank", "✉": "envelope",
        "📧": "envelope", "📞": "phone", "☎": "phone", "📱": "mobile", "💬": "speech", "👥": "people", "⛪": "church",
        "✝": "cross", "📜": "scroll", "🎓": "graduation", "✏": "pencil", "🧠": "brain", "🔬": "microscope", "🎨": "palette",
        "🎬": "clapper", "🎮": "game", "📺": "tv", "🌳": "tree", "🌱": "seedling", "🐶": "dog", "🐕": "dog", "🔧": "wrench",
        "🛠": "tools", "⏰": "alarm", "📋": "clipboard", "📄": "document", "📃": "document", "🛁": "bathtub", "🏠": "house",
        "🏡": "house", "🔑": "key", "🚚": "truck", "👕": "shirt", "❤": "heart", "👶": "baby", "✅": "check", "🎹": "piano",
        "🎸": "guitar", "📰": "newspaper", "🎧": "headphone", "🔔": "bell", "⏱": "stopwatch", "🔥": "fire", "🍜": "noodles",
        "🧽": "sponge", "💇": "haircut", "🏆": "trophy", "🚩": "flag", "🚀": "rocket", "🔒": "lock", "🔗": "link",
        "📹": "camera", "🎞": "film", "🖌": "paint", "🎫": "ticket", "🎟": "ticket", "🚄": "train", "🚆": "train", "🚢": "ship",
        "⛴": "ship", "🚶": "walk", "⭐": "star", "✍": "writing", "👓": "glasses", "🏬": "store", "🏢": "office", "🏫": "school",
        "🗒": "memo", "📆": "calendar2", "🧺": "basket", "📦": "package", "📝": "memo", "🙏": "pray", "🛍": "shopping",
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
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.02 : 0)
            .animation(Anim.quick, value: configuration.isPressed)
            // Build 31：按下去轻轻一下
            .onChange(of: configuration.isPressed) { _, down in if down { Feel.haptic(.select) } }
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
                if on {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(V4.bg)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .frame(width: 22, height: 22)
            // Build 32：勾上时弹得更明显，再从圈里炸开一圈小点
            .phaseAnimator([1.0, 1.32, 0.94, 1.0], trigger: on) { v, s in v.scaleEffect(on ? s : 1) } animation: { _ in .spring(duration: 0.18, bounce: 0.4) }
            .background(CheckBurst(on: on))
            .animation(Anim.quick, value: on)
            .frame(width: V4.touchTarget, height: V4.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "已完成" : "标记完成")
    }
}

/// Build 32：打勾那一下的「炸开」：一圈淡紫色的环往外扩，8 个小点向四周飞出去再消失
struct CheckBurst: View {
    var on: Bool
    @State private var fire = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                Color.clear
                    .keyframeAnimator(initialValue: 1.0, trigger: fire) { content, p in
                        ZStack {
                            Circle().stroke(V4.brand.opacity(0.55 * (1 - p)), lineWidth: 2.5 * (1 - p) + 0.5)
                                .frame(width: 22 + 26 * p, height: 22 + 26 * p)
                            ForEach(0..<8, id: \.self) { i in
                                let a = Double(i) / 8 * 2 * .pi
                                Circle().fill(i % 2 == 0 ? V4.brand : Palette.choice(4).blockColor())
                                    .frame(width: 5 * (1 - p) + 1, height: 5 * (1 - p) + 1)
                                    .offset(x: cos(a) * (10 + 20 * p), y: sin(a) * (10 + 20 * p))
                                    .opacity(p < 1 ? 1 - p * p : 0)
                            }
                        }
                        .opacity(p < 1 ? 1 : 0)
                    } keyframes: { _ in
                        MoveKeyframe(0.0)
                        CubicKeyframe(1.0, duration: 0.5)
                    }
            }
        }
        .frame(width: 22, height: 22)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: on) { _, now in if now { fire += 1 } }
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
    /// Build 28：这件正在计时，按钮显示「计时中」，点了回到计时（不重新开始）
    var timing = false
    var selection: Bool? = nil
    var onMore: (() -> Void)? = nil
    var onCheck: (() -> Void)?
    /// Build 32：这件事拆了几步：(打完几步, 一共几步)；展开时在卡片里显示 stepsContent
    var steps: (done: Int, total: Int)? = nil
    var stepsOpen = false
    var onSteps: (() -> Void)? = nil
    var stepsContent: AnyView? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.swipeAllowsControlActivation) private var allowsControlActivation
    @ScaledMetric(relativeTo: .subheadline) private var titleSize = 14.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mainRow
                .frame(minHeight: V4.cardH)
            if stepsOpen, let stepsContent {
                stepsContent
                    .padding(.leading, V4.taskGlyph + 8)
                    .padding(.bottom, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, V4.cardInset)
        .padding(.vertical, 1)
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
        .animation(reduceMotion ? nil : Anim.quick, value: done)
        .animation(reduceMotion ? nil : Anim.smooth, value: stepsOpen)
    }

    private var mainRow: some View {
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
                if let steps, steps.total > 0, let onSteps {
                    StepsPill(done: steps.done, total: steps.total, open: stepsOpen, action: onSteps)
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
                        if typeSize.isAccessibilitySize { Image(systemName: timing ? "timer" : "play.fill") }
                        else { Label(timing ? "计时中" : "开始", systemImage: timing ? "timer" : "play.fill").labelStyle(.titleAndIcon) }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(timing ? V4.brandInk : V4.bg).padding(.horizontal, 8).frame(height: 27)
                    .background(timing ? V4.brandSoft : V4.ink, in: Capsule())
                    .frame(minWidth: V4.touchTarget, minHeight: V4.touchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("now.start")
                .accessibilityLabel(timing ? "回到计时" : "开始专注")
            } else if let onCheck {
                CheckCircle(on: done) {
                    if allowsControlActivation() { onCheck() }
                }
                .padding(.trailing, -7)
            }
        }
    }
}

/// 生活必需（通勤、吃饭）：时间轴上一行小字；被别的安排占了就用橙色标出来，点一下看怎么处理
struct LifeRow: View {
    var title: String
    var warning: String? = nil
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(V4.t2)
                if let warning { Text(warning).foregroundStyle(V4.deadline) }
                Spacer(minLength: 0)
            }
            .font(.system(size: 13)).frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Build 35：其他日历里的一件事，灰色、只读，写着来自哪个日历
struct OutsideRow: View {
    var event: OutsideEvent
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(V4.t3.opacity(0.5)).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.system(size: 14, weight: .medium)).foregroundStyle(V4.t2).lineLimit(1)
                Text((event.allDay ? "全天" : Cal.hm(event.start) + "–" + Cal.hm(event.end)) + (event.calendar.isEmpty ? "" : " · " + event.calendar))
                    .font(.system(size: 12)).foregroundStyle(V4.t3).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(V4.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("其他日历：\(event.title)")
        .accessibilityIdentifier("today.outside")
    }
}

/// 空闲：时间轴上一行，右边一个「＋ 加一件」，点开从清单里挑一件或自己写一件
struct FreeRow: View {
    var minutes: Int
    var action: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Text("空闲 \(Cal.dur(minutes))").font(.system(size: 13)).foregroundStyle(V4.t3)
            Spacer(minLength: 0)
            Button(action: action) {
                Label("加一件", systemImage: "plus").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(V4.brandInk)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(V4.brandSoft, in: Capsule())
                    .frame(minHeight: V4.touchTarget).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("today.free.add")
            .accessibilityLabel("在这段空闲里加一件事")
        }
    }
}

/// 竖线时间轴的一行：左边开始时间，中间竖线 + 圆点，右边内容。竖线由每行的背景接起来。
struct RailRow<Content: View>: View {
    enum Dot { case small, big(Color) }
    var time: String
    var dot: Dot
    var highlight = false
    @ViewBuilder var content: Content
    private let timeW: CGFloat = 42
    private let railW: CGFloat = 18

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(time)
                .font(isBig ? .system(size: 13, weight: .medium) : .system(size: 11))
                .monospacedDigit()
                .foregroundStyle(highlight ? V4.brandInk : isBig ? V4.meta2 : V4.t3)
                .frame(width: timeW, alignment: .trailing)
                .padding(.top, isBig ? 17 : 11)
            ZStack(alignment: .top) {
                Color.clear
                switch dot {
                case .small:
                    Circle().fill(V4.dash).frame(width: 6, height: 6).padding(.top, 16)
                case .big(let c):
                    Circle().fill(c).frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(highlight ? V4.brand : V4.bg, lineWidth: 2))
                        .padding(.top, 20)
                }
            }
            .frame(width: railW)
            .background(alignment: .center) { Rectangle().fill(V4.line).frame(width: 2) }
            content.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, isBig ? 0 : 3)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    private var isBig: Bool { if case .big = dot { true } else { false } }
}

/// 今天一整天的横条：从起床到睡前，每件事按真实长短画一段，竖线是现在
struct DayStrip: View {
    struct Segment: Identifiable {
        let id: String
        let start: Int, end: Int
        let color: Color, ink: Color
        let label: String
    }
    var segments: [Segment]
    var awake: (Int, Int)
    var nowMin: Int?
    var title: String
    var trailing: String

    private var range: (Int, Int) {
        let lo = min(awake.0, segments.map(\.start).min() ?? awake.0)
        let hi = max(awake.1, segments.map(\.end).max() ?? awake.1)
        return ((lo / 60) * 60, min(24 * 60, ((hi + 59) / 60) * 60))
    }

    var body: some View {
        let r = range
        VStack(alignment: .leading, spacing: 4) {
            // 标题为空 = 紧凑模式：不单独占一行（今天页把空闲时长写在日期下面）
            if !title.isEmpty {
                HStack {
                    Text(title).foregroundStyle(V4.t2)
                    Spacer()
                    Text(trailing).foregroundStyle(V4.t2).monospacedDigit()
                }
                .font(.caption)
            }
            GeometryReader { g in
                let w = g.size.width
                let span = CGFloat(max(1, r.1 - r.0))
                let x: (Int) -> CGFloat = { CGFloat($0 - r.0) / span * w }
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(V4.soft)
                    ForEach(segments) { s in
                        let x0 = x(max(s.start, r.0)), x1 = x(min(s.end, r.1))
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(s.color)
                            .frame(width: max(2, x1 - x0 - 1), height: 18)
                            .overlay {
                                if x1 - x0 >= CGFloat(s.label.count) * 11 + 8 {
                                    Text(s.label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(s.ink).lineLimit(1)
                                }
                            }
                            .offset(x: x0 + 0.5, y: 2)
                    }
                    if let n = nowMin, n >= r.0, n <= r.1 {
                        Capsule().fill(V4.brand).frame(width: 2, height: 28).offset(x: x(n) - 1, y: -3)
                    }
                }
            }
            .frame(height: 22)
            GeometryReader { g in
                let span = CGFloat(max(1, r.1 - r.0))
                ForEach(Array(stride(from: ((r.0 + 179) / 180) * 180, through: r.1, by: 180)), id: \.self) { m in
                    Text("\(m / 60)").font(.system(size: 9.5)).foregroundStyle(V4.t3).monospacedDigit()
                        .fixedSize()
                        .position(x: CGFloat(m - r.0) / span * g.size.width, y: 6)
                }
            }
            .frame(height: 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((title.isEmpty ? "这一天" : title) + "，" + trailing)
        .accessibilityIdentifier("today.dayStrip")
    }
}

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
                    withAnimation(reduceMotion ? nil : Anim.quick) { tab = t }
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

/// 提示条（可撤销）。白底卡片、深色字；跳过/延期时上面多一排「原因」小按钮，可不点。
struct ToastView: View {
    var text: String
    var undo: (() -> Void)?
    var dismiss: () -> Void
    var reasons: ((SkipReason?) -> Void)? = nil
    var picked: SkipReason? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let reasons {
                HStack(spacing: 6) {
                    Text("为什么？").font(.system(size: 12.5)).foregroundStyle(V4.t2)
                    ForEach(SkipReason.allCases, id: \.self) { r in
                        let on = picked == r
                        Button { reasons(on ? nil : r) } label: {
                            Text(r.title).font(.system(size: 13, weight: .medium))
                                .foregroundStyle(on ? Color.white : V4.ink)
                                .padding(.horizontal, 9).frame(height: 28)
                                .background(on ? V4.brand : V4.soft, in: Capsule())
                                .frame(minHeight: 36).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("toast.reason.\(r.rawValue)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 6)
            }
            HStack(spacing: 6) {
                Text(text).font(.system(size: 13.5, weight: .medium))
                if reasons != nil { Spacer(minLength: 0) }
                if let undo {
                    Button(action: undo) {
                        Text("撤销")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(V4.brandInk)
                            .frame(minWidth: V4.touchTarget, minHeight: V4.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("toast.undo")
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.footnote)
                            .foregroundStyle(V4.t2)
                            .frame(width: V4.touchTarget, height: V4.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("关闭提示")
                }
            }
        }
        .foregroundStyle(V4.ink).padding(.horizontal, 16).frame(minHeight: V4.touchTarget)
        .background(V4.sheet, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(V4.line, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        .shadow(color: .black.opacity(0.10), radius: 16, y: 8)
        // Build 31：往下一划也能收起
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { v in
            if v.translation.height > 18 { Feel.haptic(.select); dismiss() }
        })
        .accessibilityIdentifier("toast")
    }
}


/// 一排颜色圆点：第一个是「默认」，其余是 Palette.choices。点一下就换。
struct ColorDots: View {
    @Binding var selection: Int?
    /// 默认颜色长什么样（不同种类默认不一样）
    var fallback: Palette

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                dot(nil, fallback, "默认")
                ForEach(Palette.choices.indices, id: \.self) { i in
                    dot(i, Palette.choices[i], Palette.choiceNames[i])
                }
            }
            .padding(.vertical, 4).padding(.horizontal, 2)
        }
        .accessibilityIdentifier("color.dots")
    }

    private func dot(_ value: Int?, _ p: Palette, _ name: String) -> some View {
        let on = selection == value
        return Button {
            Feel.tick()
            withAnimation(Anim.quick) { selection = value }
        } label: {
            ZStack {
                Circle().fill(p.blockColor()).frame(width: 28, height: 28)
                Circle().stroke(p.inkColor().opacity(0.25), lineWidth: 0.5).frame(width: 28, height: 28)
                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(p.inkColor()) }
                if value == nil && !on { Text("默").font(.system(size: 10, weight: .medium)).foregroundStyle(p.inkColor()) }
            }
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + (on ? "，已选" : ""))
        .accessibilityIdentifier("color." + (value.map(String.init) ?? "default"))
    }
}
