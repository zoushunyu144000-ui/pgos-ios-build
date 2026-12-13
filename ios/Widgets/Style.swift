import SwiftUI
import WidgetShared

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum WS {
    static let brand = Color(hex: 0x8C7BF3)
    static let brandInk = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.73, green: 0.67, blue: 1, alpha: 1) : UIColor(red: 0.43, green: 0.36, blue: 0.90, alpha: 1) })
    static let line = Color.secondary.opacity(0.18)
    static let background = Color(uiColor: .systemBackground)
}

/// 今天做完几件的小圆环
struct ProgressRing: View {
    var done: Int
    var total: Int
    var size: CGFloat = 36
    var line: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(WS.line, lineWidth: line)
            Circle().trim(from: 0, to: total == 0 ? 0 : CGFloat(done) / CGFloat(total))
                .stroke(WS.brand, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(done)/\(total)")
                .font(.system(size: size * 0.28, weight: .semibold)).monospacedDigit()
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
    }
}

/// 日期头：「周日」红字 + 大号日期（像苹果日历）
struct DateHeader: View {
    var weekday: String
    var day: Int
    var big: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text("周" + weekday).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(WS.brandInk)
            Text("\(day)").font(.system(size: big, weight: .regular)).monospacedDigit()
        }
    }
}

/// 一件事：左边色条、名字、时间，右边可以直接打勾
struct ItemRow: View {
    var item: WItem
    var check: Bool = true
    var titleSize: CGFloat = 13.5
    var highlight = false

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color(hex: item.dot))
                .frame(width: 3.5)
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: titleSize, weight: .semibold))
                    .lineLimit(1)
                    .strikethrough(item.done)
                Text(detail)
                    .font(.system(size: 11.5)).monospacedDigit()
                    .foregroundStyle(highlight ? WS.brandInk : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if check && item.checkable {
                Button(intent: CompleteItemIntent(key: item.key, day: item.day)) {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21, weight: .regular))
                        .foregroundStyle(item.done ? WS.brand : Color.secondary.opacity(0.55))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.done ? "已做完" : "做完：\(item.title)")
            }
        }
        .opacity(item.done ? 0.5 : 1)
    }

    private var detail: String {
        var parts: [String] = []
        if highlight { parts.append("现在") }
        let t = item.timeText
        parts.append(t.isEmpty ? "今天要做" : t)
        if let s = item.steps { parts.append("步骤 " + s) }
        return parts.joined(separator: " · ")
    }
}

/// 拿不到数据时的提示
struct EmptyHint: View {
    var stale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "sparkles").font(.system(size: 18, weight: .semibold)).foregroundStyle(WS.brand)
            Text(stale ? "打开精进，看今天的安排" : "打开一次精进，这里就会显示今天的安排")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// 小组件上的一行：这件事，以及它是不是「现在」正在做的
struct WRow: Identifiable {
    var item: WItem
    var now: Bool
    var id: String { item.id }
}

extension WidgetSnapshot {
    /// 小组件里要列的几件：正在做的、接下来的，不够再拿今天要做里没做完的
    func rows(at minute: Int, limit: Int) -> [WRow] {
        var out: [WRow] = []
        if let c = current(at: minute) { out.append(WRow(item: c, now: true)) }
        for u in upcoming(after: minute, limit: limit) where out.count < limit { out.append(WRow(item: u, now: false)) }
        for t in todo where !t.done && out.count < limit && !out.contains(where: { $0.id == t.id }) {
            out.append(WRow(item: t, now: false))
        }
        return Array(out.prefix(limit))
    }
}
