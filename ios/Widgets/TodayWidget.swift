import SwiftUI
import WidgetKit
import WidgetShared

/// 「今天」：小号看现在在做什么，中号能直接打勾，大号像日历一样看今天剩下的安排
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pg.today", provider: DayProvider()) { entry in
            TodayView(entry: entry)
                .containerBackground(for: .widget) { WS.background }
                .widgetURL(URL(string: "pgos://today"))
        }
        .configurationDisplayName("今天")
        .description("现在在做什么、接下来做什么，可以直接打勾。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DayEntry

    var body: some View {
        if let s = entry.snap, !entry.stale {
            switch family {
            case .systemSmall: TodaySmall(s: s, entry: entry)
            case .systemLarge: TodayLarge(s: s, entry: entry)
            default: TodayMedium(s: s, entry: entry)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                let now = entry.date
                DateHeader(weekday: ["日", "一", "二", "三", "四", "五", "六"][Calendar.current.component(.weekday, from: now) - 1],
                           day: Calendar.current.component(.day, from: now))
                EmptyHint(stale: entry.stale)
            }
        }
    }
}

/// 正在计时那一块：表情、名字、走着的时间
struct RunningLine: View {
    var r: WRunning
    var big = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(WS.brand).frame(width: 6, height: 6)
                Text(r.pausedSeconds == nil ? "计时中" : "已暂停")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(WS.brandInk)
            }
            Text(r.emoji + " " + r.title)
                .font(.system(size: big ? 15 : 13.5, weight: .semibold)).lineLimit(1)
            if let p = r.pausedSeconds {
                Text(WTime.hm(p / 60)).font(.system(size: big ? 22 : 19, weight: .medium)).monospacedDigit()
            } else {
                Text(timerInterval: r.effectiveStart...Date.distantFuture, countsDown: false)
                    .font(.system(size: big ? 22 : 19, weight: .medium)).monospacedDigit()
            }
        }
    }
}

struct TodaySmall: View {
    var s: WidgetSnapshot
    var entry: DayEntry

    var body: some View {
        let p = s.progress
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                DateHeader(weekday: s.weekday, day: s.dayNumber, big: 28)
                Spacer()
                ProgressRing(done: p.done, total: p.total, size: 34, line: 3.5)
            }
            Spacer(minLength: 4)
            if let r = s.running {
                RunningLine(r: r)
            } else if let row = s.rows(at: entry.minute, limit: 1).first {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.now ? "现在" : (row.item.start == nil ? "今天要做" : "接下来"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(row.now ? WS.brandInk : .secondary)
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: row.item.dot)).frame(width: 3.5, height: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.item.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                            if !row.item.timeText.isEmpty {
                                Text(row.item.timeText).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                Text("今天的都安排好了").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            }
        }
    }
}

struct TodayMedium: View {
    var s: WidgetSnapshot
    var entry: DayEntry

    var body: some View {
        let p = s.progress
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                DateHeader(weekday: s.weekday, day: s.dayNumber, big: 32)
                Spacer(minLength: 6)
                ProgressRing(done: p.done, total: p.total, size: 40, line: 4)
                Text("做完").font(.system(size: 10.5)).foregroundStyle(.secondary).padding(.top, 3)
            }
            .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                if let r = s.running {
                    RunningLine(r: r)
                    Divider()
                    ForEach(s.rows(at: entry.minute, limit: 2)) { row in
                        ItemRow(item: row.item, highlight: row.now)
                    }
                } else {
                    let rows = s.rows(at: entry.minute, limit: 3)
                    if rows.isEmpty {
                        Text("今天没有别的安排了").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    }
                    ForEach(rows) { row in
                        ItemRow(item: row.item, highlight: row.now)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// 大号：上面一段像日历的时间轴（从现在往后几个小时），下面是今天要做
struct TodayLarge: View {
    var s: WidgetSnapshot
    var entry: DayEntry

    var body: some View {
        let p = s.progress
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("周" + s.weekday).font(.system(size: 15, weight: .semibold)).foregroundStyle(WS.brandInk)
                Text("\(s.month)月\(s.dayNumber)日").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("做完 \(p.done)/\(p.total)").font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            }
            if let r = s.running {
                RunningLine(r: r, big: false)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WS.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            DayTimeline(s: s, minute: entry.minute, hours: s.running == nil ? 6 : 4)
            let todo = s.todo.filter { !$0.done }
            if !todo.isEmpty {
                Text("今天要做").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 2)
                ForEach(todo.prefix(s.running == nil ? 3 : 2)) { it in
                    ItemRow(item: it)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 从现在的整点往后几个小时，像日历一样画时间块
struct DayTimeline: View {
    var s: WidgetSnapshot
    var minute: Int
    var hours: Int

    var body: some View {
        let startH = max(0, min(24 - hours, minute / 60))
        let from = startH * 60, to = (startH + hours) * 60
        let shown = s.items.filter { ($0.end ?? 0) > from && ($0.start ?? 0) < to && $0.kind != "life" }
        GeometryReader { g in
            let hh = g.size.height / CGFloat(hours)
            ZStack(alignment: .topLeading) {
                ForEach(0...hours, id: \.self) { i in
                    HStack(spacing: 6) {
                        Text("\(startH + i):00").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .trailing)
                        Rectangle().fill(WS.line).frame(height: 0.5)
                    }
                    .offset(y: CGFloat(i) * hh - 6)
                }
                ForEach(shown) { it in
                    let a = max(from, it.start ?? from), b = min(to, max((it.end ?? a), a + 15))
                    let y = CGFloat(a - from) / 60 * hh
                    let h = max(14, CGFloat(b - a) / 60 * hh - 2)
                    HStack(spacing: 0) {
                        Rectangle().fill(Color(hex: it.dot)).frame(width: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(it.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).strikethrough(it.done)
                            if h > 30 {
                                Text(it.timeText).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 5)
                        Spacer(minLength: 0)
                    }
                    .frame(height: h, alignment: .top)
                    .background(Color(hex: it.dot).opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .opacity(it.done ? 0.5 : 1)
                    .padding(.leading, 36)
                    .offset(y: y + 1)
                }
                if minute >= from && minute <= to {
                    let y = CGFloat(minute - from) / 60 * hh
                    HStack(spacing: 0) {
                        Circle().fill(WS.brand).frame(width: 6, height: 6)
                        Rectangle().fill(WS.brand).frame(height: 1.2)
                    }
                    .padding(.leading, 33)
                    .offset(y: y - 3)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
