import SwiftUI
import WidgetKit
import WidgetShared

/// 锁屏上的小卡片：做完几件、现在或接下来做什么
struct NextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pg.next", provider: DayProvider()) { entry in
            NextView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(URL(string: "pgos://today"))
        }
        .configurationDisplayName("接下来")
        .description("在锁屏上看现在做什么、接下来做什么。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct NextView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DayEntry

    var body: some View {
        let s = entry.stale ? nil : entry.snap
        switch family {
        case .accessoryCircular:
            let p: (done: Int, total: Int) = s?.progress ?? (done: 0, total: 0)
            Gauge(value: Double(p.done), in: 0...Double(max(p.total, 1))) {
                Text("精进")
            } currentValueLabel: {
                Text("\(p.done)/\(p.total)").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        case .accessoryInline:
            if let r = s?.running {
                Text("\(r.emoji) \(r.title) · 计时中")
            } else if let row = s?.rows(at: entry.minute, limit: 1).first {
                Text((row.now ? "现在 " : "") + (row.item.start.map { WTime.hm($0) + " " } ?? "") + row.item.title)
            } else {
                Text("精进 · 今天的都安排好了")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                if let r = s?.running {
                    Text("计时中").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                    Text(r.emoji + " " + r.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let p = r.pausedSeconds {
                        Text("已暂停 " + WTime.hm(p / 60)).font(.system(size: 13)).monospacedDigit()
                    } else {
                        Text(timerInterval: r.effectiveStart...Date.distantFuture, countsDown: false)
                            .font(.system(size: 13)).monospacedDigit()
                    }
                } else if let s, !s.rows(at: entry.minute, limit: 2).isEmpty {
                    let rows = s.rows(at: entry.minute, limit: 2)
                    Text(rows[0].now ? "现在" : "接下来").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                    ForEach(rows) { row in
                        Text((row.item.start.map { WTime.hm($0) + "  " } ?? "· ") + row.item.title)
                            .font(.system(size: 14, weight: row.now ? .semibold : .regular)).lineLimit(1)
                    }
                } else {
                    Text("精进").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                    Text(s == nil ? "打开精进看今天" : "今天的都安排好了").font(.system(size: 14))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
