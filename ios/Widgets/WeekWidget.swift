import SwiftUI
import WidgetKit
import WidgetShared

/// 「本周」：七天并排的小日程，今天高亮
struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pg.week", provider: DayProvider()) { entry in
            WeekView(entry: entry)
                .containerBackground(for: .widget) { WS.background }
                .widgetURL(URL(string: "pgos://week"))
        }
        .configurationDisplayName("本周")
        .description("一周七天的安排，一眼看完。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct WeekView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DayEntry

    var body: some View {
        if let s = entry.snap, !s.week.isEmpty {
            let lo = (s.awakeStart / 60) * 60
            let hi = min(24 * 60, ((s.awakeEnd + 59) / 60) * 60)
            VStack(alignment: .leading, spacing: 4) {
                if family == .systemLarge {
                    Text("\(s.month)月 · 本周").font(.system(size: 14, weight: .semibold)).padding(.bottom, 2)
                }
                HStack(spacing: 3) {
                    Color.clear.frame(width: 18, height: 1)
                    ForEach(s.week) { d in
                        VStack(spacing: 1) {
                            Text(d.weekday).font(.system(size: 9.5, weight: .medium)).foregroundStyle(d.isToday ? WS.brandInk : .secondary)
                            Text("\(d.number)")
                                .font(.system(size: 11.5, weight: d.isToday ? .bold : .medium)).monospacedDigit()
                                .foregroundStyle(d.isToday ? Color.white : Color.primary)
                                .frame(width: 19, height: 19)
                                .background(Circle().fill(d.isToday ? WS.brand : Color.clear))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                GeometryReader { g in
                    let colW = (g.size.width - 18 - 3 * 7) / 7
                    let scale = g.size.height / CGFloat(max(60, hi - lo))
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(stride(from: lo, through: hi, by: family == .systemLarge ? 120 : 180)), id: \.self) { m in
                            HStack(spacing: 2) {
                                Text("\(m / 60)").font(.system(size: 8.5)).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 16, alignment: .trailing)
                                Rectangle().fill(WS.line).frame(height: 0.5)
                            }
                            .offset(y: CGFloat(m - lo) * scale - 5)
                        }
                        ForEach(Array(s.week.enumerated()), id: \.offset) { i, d in
                            let x = 18 + 3 + CGFloat(i) * (colW + 3)
                            if d.isToday {
                                RoundedRectangle(cornerRadius: 4).fill(WS.brand.opacity(0.07))
                                    .frame(width: colW, height: g.size.height).offset(x: x)
                            }
                            ForEach(Array(d.blocks.enumerated()), id: \.offset) { _, b in
                                let a = max(lo, b.start), e = min(hi, max(b.end, b.start + 15))
                                if e > a {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(b.soft ? Color.secondary.opacity(0.14) : Color(hex: b.dot).opacity(0.85))
                                        .frame(width: colW, height: max(2.5, CGFloat(e - a) * scale - 1))
                                        .offset(x: x, y: CGFloat(a - lo) * scale)
                                }
                            }
                        }
                        if s.week.contains(where: \.isToday), entry.minute >= lo, entry.minute <= hi,
                           let ti = s.week.firstIndex(where: \.isToday) {
                            Rectangle().fill(WS.brand).frame(width: colW + 4, height: 1.5)
                                .offset(x: 18 + 1 + CGFloat(ti) * (colW + 3), y: CGFloat(entry.minute - lo) * scale)
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("本周").font(.system(size: 14, weight: .semibold))
                EmptyHint(stale: false)
            }
        }
    }
}
