import SwiftUI
import WidgetKit
import WidgetShared

struct DayEntry: TimelineEntry {
    let date: Date
    /// nil = 拿不到数据（还没打开过 App，或共享空间不可用）
    let snap: WidgetSnapshot?
    /// 数据是昨天的（今天还没打开过 App）
    let stale: Bool

    var minute: Int { WTime.minute(date) }
}

enum WKey {
    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
}

/// 每件事开始、结束的时刻各放一条，小组件到点自己换「现在 / 接下来」
struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: Date(), snap: .placeholder(), stale: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        if context.isPreview, SharedStore.read() == nil {
            completion(DayEntry(date: Date(), snap: .placeholder(), stale: false))
            return
        }
        completion(entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date()
        let snap = SharedStore.read()
        SharedStore.markWidgetRead(now)
        var dates: Set<Date> = [now]
        if let s = snap, s.day == WKey.day(now) {
            for it in s.items {
                for m in [it.start, it.end].compactMap({ $0 }) {
                    let d = WTime.date(minute: m, on: now)
                    if d > now { dates.insert(d) }
                }
            }
        }
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        var entries = dates.sorted().prefix(48).map { entry(at: $0, snap: snap) }
        entries.append(entry(at: midnight.addingTimeInterval(1), snap: snap))
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(120))))
    }

    private func entry(at d: Date, snap: WidgetSnapshot? = SharedStore.read()) -> DayEntry {
        guard let s = snap else { return DayEntry(date: d, snap: nil, stale: false) }
        return DayEntry(date: d, snap: s, stale: s.day != WKey.day(d))
    }
}
