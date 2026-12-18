import EventKit
import Foundation
import SwiftUI

/// 同步到 iPhone「日历」：
/// - 单向写：在「精进」这个日历里放接下来 2 周的事项、约定和目标时间（不放吃饭睡觉这类生活块）；
///   放在 iCloud 就同步到苹果日历，放在 Google 账号下（iOS 设置里添加过 Google 账号）就同步到谷歌日历。
/// - 读别的日历：把其他日历里的事当作「忙」，AI 排时间时会避开。
/// 只改「精进」这个日历里自己写的事件，不碰别的日历。
@MainActor @Observable
final class CalendarSync {
    static let shared = CalendarSync()

    private static let enabledKey = "pg.cal.enabled"
    private static let calendarKey = "pg.cal.id"
    private static let busyKey = "pg.cal.busy"
    private static let showKey = "pg.cal.show"
    private static let marker = "jingjin://occ/"

    private let ek = EKEventStore()
    private var storedEnabled: Bool
    private var storedBusy: Bool
    private var storedShow: Bool
    /// 一天读一次，一分钟内不重复读
    @ObservationIgnored private var outsideCache: [String: (at: Date, events: [OutsideEvent])] = [:]
    /// 写进「精进」日历
    var enabled: Bool {
        get { storedEnabled }
        set { storedEnabled = newValue; UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }
    /// 读其他日历当作忙
    var readBusy: Bool {
        get { storedBusy }
        set { storedBusy = newValue; UserDefaults.standard.set(newValue, forKey: Self.busyKey) }
    }
    /// Build 35：在今天和周视图里显示其他日历（谷歌、iCloud、Outlook……）的安排，只读
    var showOthers: Bool {
        get { storedShow }
        set { storedShow = newValue; outsideCache = [:]; UserDefaults.standard.set(newValue, forKey: Self.showKey) }
    }
    private(set) var status: EKAuthorizationStatus
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    private(set) var written = 0

    private init() {
        storedEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        storedBusy = UserDefaults.standard.bool(forKey: Self.busyKey)
        storedShow = UserDefaults.standard.bool(forKey: Self.showKey)
        status = EKEventStore.authorizationStatus(for: .event)
    }

    var hasAccess: Bool { status == .fullAccess }

    func refreshStatus() { status = EKEventStore.authorizationStatus(for: .event); outsideCache = [:] }

    /// 第一次打开时请求完整日历权限（建日历、读别的日历都需要）
    func requestAccess() async -> Bool {
        let ok: Bool = await withCheckedContinuation { cont in
            ek.requestFullAccessToEvents { granted, _ in cont.resume(returning: granted) }
        }
        status = EKEventStore.authorizationStatus(for: .event)
        if ok { ek.reset() }
        return ok
    }

    /// 能放「精进」日历的账号（iCloud、Google、本机……）
    var sources: [EKSource] {
        guard hasAccess else { return [] }
        return ek.sources.filter { s in
            (s.sourceType == .calDAV || s.sourceType == .local || s.sourceType == .exchange)
                && !s.calendars(for: .event).isEmpty
        }
    }

    var calendar: EKCalendar? {
        guard hasAccess, let id = UserDefaults.standard.string(forKey: Self.calendarKey) else { return nil }
        return ek.calendar(withIdentifier: id)
    }

    var calendarPlace: String {
        guard let cal = calendar else { return "还没建" }
        return usingDefault ? "默认日历「\(cal.title)」" : cal.source.title
    }

    /// 写在系统默认日历里（账号不让新建「精进」日历时）
    private(set) var usingDefault = UserDefaults.standard.bool(forKey: "pg.cal.fallback")
    /// 给用户看的说明（不是出错）
    private(set) var note: String?

    /// 在选定账号下建「精进」日历；已经有了就直接用。
    /// Build 31：这个账号不让新建日历时，依次试 iCloud、本机、其他账号；都不行就写进系统默认日历（事件上标「来自精进」，只改自己写的）。
    @discardableResult
    func makeCalendar(in source: EKSource? = nil) -> Bool {
        guard hasAccess else { return false }
        if source == nil, let cal = calendar, cal.allowsContentModifications { return true }
        let iCloud = ek.sources.first { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }
        let local = ek.sources.first { $0.sourceType == .local }
        let candidates: [EKSource?] = [source, iCloud, ek.defaultCalendarForNewEvents?.source, local] + sources.map { Optional($0) }
        var order: [EKSource] = []
        var seen = Set<String>()
        for case let s? in candidates where seen.insert(s.sourceIdentifier).inserted { order.append(s) }
        for src in order {
            if let existing = src.calendars(for: .event).first(where: { $0.title == "精进" && $0.allowsContentModifications }) {
                use(existing, fallback: false, asked: source, got: src)
                return true
            }
            let cal = EKCalendar(for: .event, eventStore: ek)
            cal.title = "精进"
            cal.source = src
            cal.cgColor = CGColor(red: 0.18, green: 0.61, blue: 0.58, alpha: 1)
            do {
                try ek.saveCalendar(cal, commit: true)
                use(cal, fallback: false, asked: source, got: src)
                return true
            } catch {
                continue
            }
        }
        // 哪个账号都不让建：写进默认日历
        if let def = ek.defaultCalendarForNewEvents, def.allowsContentModifications {
            use(def, fallback: true, asked: source, got: def.source)
            return true
        }
        lastError = "没找到能写入的日历。到 iPhone 设置 › 日历 › 账户 里打开 iCloud 日历后再试。"
        return false
    }

    private func use(_ cal: EKCalendar, fallback: Bool, asked: EKSource?, got: EKSource) {
        UserDefaults.standard.set(cal.calendarIdentifier, forKey: Self.calendarKey)
        UserDefaults.standard.set(fallback, forKey: "pg.cal.fallback")
        usingDefault = fallback
        lastError = nil
        if fallback {
            note = "这台手机的日历账号不让新建日历，已改成写进你的默认日历「\(cal.title)」，每件都标着「来自精进」。"
        } else if let asked, asked.sourceIdentifier != got.sourceIdentifier {
            note = "「\(asked.title)」不让新建日历，已放在「\(got.title)」。"
        } else {
            note = nil
        }
    }

    /// 把接下来 2 周写进「精进」日历：新的加上，变了的更新，没了的删掉
    func sync(_ store: AppStore) {
        guard enabled, hasAccess else { return }
        if calendar == nil { makeCalendar() }
        guard let cal = calendar else { return }
        let today = Cal.cal.startOfDay(for: store.now)
        let end = Cal.add(today, days: 14)
        var want: [String: (title: String, start: Date, end: Date, note: String)] = [:]
        for i in 0..<14 {
            let date = Cal.add(today, days: i)
            for o in store.day(date).items where o.kind != .life && o.kind != .fixed {
                let s = Cal.cal.date(byAdding: .minute, value: o.start, to: date) ?? date
                let e = Cal.cal.date(byAdding: .minute, value: o.end, to: date) ?? date
                let note = o.kind == .appt ? "约定" : o.kind == .task ? "事项" : "目标时间"
                let raw = o.id + "@" + o.day
                let key = Self.marker + (raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw)
                want[key] = (o.title, s, e, note + " · 来自精进")
            }
        }
        let existing = ek.events(matching: ek.predicateForEvents(withStart: today, end: end, calendars: [cal]))
        var seen = Set<String>()
        do {
            for ev in existing {
                guard let key = ev.url?.absoluteString, key.hasPrefix(Self.marker) else { continue }
                if let w = want[key], !seen.contains(key) {
                    seen.insert(key)
                    if ev.title != w.title || ev.startDate != w.start || ev.endDate != w.end {
                        ev.title = w.title; ev.startDate = w.start; ev.endDate = w.end
                        try ek.save(ev, span: .thisEvent, commit: false)
                    }
                } else {
                    try ek.remove(ev, span: .thisEvent, commit: false)
                }
            }
            for (key, w) in want where !seen.contains(key) {
                let ev = EKEvent(eventStore: ek)
                ev.calendar = cal
                ev.title = w.title
                ev.startDate = w.start
                ev.endDate = w.end
                ev.notes = w.note
                ev.url = URL(string: key)
                try ek.save(ev, span: .thisEvent, commit: false)
            }
            try ek.commit()
            written = want.count
            lastSync = Date()
            lastError = nil
        } catch {
            ek.reset()
            lastError = "写入日历时出错了，稍后会再试。"
        }
    }

    /// 关掉同步时：把「精进」日历里写过的事都删掉（日历本身留着，用户可在日历 App 里删）
    func clear() {
        guard hasAccess, let cal = calendar else { return }
        let from = Cal.add(Cal.cal.startOfDay(for: Date()), days: -1)
        let events = ek.events(matching: ek.predicateForEvents(withStart: from, end: Cal.add(from, days: 60), calendars: [cal]))
        for ev in events where ev.url?.absoluteString.hasPrefix(Self.marker) == true {
            try? ek.remove(ev, span: .thisEvent, commit: false)
        }
        try? ek.commit()
        written = 0
    }

    /// 某一天其他日历里的事（当作忙）；只在打开了「读其他日历」时有
    func busy(on date: Date) -> [(start: Int, end: Int, title: String)] {
        guard readBusy, hasAccess else { return [] }
        let mine = usingDefault ? nil : calendar?.calendarIdentifier
        let cals = ek.calendars(for: .event).filter { $0.calendarIdentifier != mine }
        guard !cals.isEmpty else { return [] }
        let start = Cal.cal.startOfDay(for: date)
        let events = ek.events(matching: ek.predicateForEvents(withStart: start, end: Cal.add(start, days: 1), calendars: cals))
        // 自己写进去的（标着精进）不算忙
        return events.filter { !$0.isAllDay && $0.availability != .free && $0.url?.absoluteString.hasPrefix(Self.marker) != true }.map { ev in
            let s = ev.startDate < start ? 0 : Cal.minute(ev.startDate)
            let e = ev.endDate >= Cal.add(start, days: 1) ? 24 * 60 : Cal.minute(ev.endDate)
            return (s, max(s + 5, e), ev.title ?? "")
        }
    }

    /// Build 35：某一天其他日历里的安排（不含精进自己写进去的），给今天和周视图画成灰色只读块
    func outside(on date: Date) -> [OutsideEvent] {
        guard showOthers, hasAccess else { return [] }
        let start = Cal.cal.startOfDay(for: date)
        let key = Cal.key(start)
        if let hit = outsideCache[key], Date().timeIntervalSince(hit.at) < 60 { return hit.events }
        let mine = usingDefault ? nil : calendar?.calendarIdentifier
        let cals = ek.calendars(for: .event).filter { $0.calendarIdentifier != mine }
        guard !cals.isEmpty else { return [] }
        let events = ek.events(matching: ek.predicateForEvents(withStart: start, end: Cal.add(start, days: 1), calendars: cals))
        let out = events.filter { $0.url?.absoluteString.hasPrefix(Self.marker) != true }.map { ev in
            let s = ev.startDate < start ? 0 : Cal.minute(ev.startDate)
            let e = ev.endDate >= Cal.add(start, days: 1) ? 24 * 60 : Cal.minute(ev.endDate)
            return OutsideEvent(id: (ev.calendarItemIdentifier) + "@" + key + "@\(s)", title: ev.title ?? "（无标题）",
                                start: s, end: max(s + 15, e), allDay: ev.isAllDay, calendar: ev.calendar?.title ?? "")
        }
        .sorted { $0.start < $1.start }
        outsideCache[key] = (Date(), out)
        return out
    }
}

/// 其他日历里的一件事（只读）
struct OutsideEvent: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let start: Int
    let end: Int
    let allDay: Bool
    let calendar: String
}
