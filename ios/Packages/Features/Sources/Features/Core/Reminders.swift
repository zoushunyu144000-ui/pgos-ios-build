import AlarmKit
import Foundation
import SwiftUI
import UserNotifications

/// 一件事怎么提醒
enum ReminderKind: String, CaseIterable, Identifiable {
    case off, notify, alarm
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "不提醒"
        case .notify: "通知"
        case .alarm: "闹钟"
        }
    }
    var symbol: String {
        switch self {
        case .off: "bell.slash"
        case .notify: "bell"
        case .alarm: "alarm"
        }
    }
}

/// 闹钟上不需要额外数据
struct PGAlarmMeta: AlarmMetadata {}

/// 到点提醒：
/// - 标了「闹钟」的事用系统闹钟（AlarmKit），App 关着、静音、专注模式下也会响；
/// - 其余的事在总开关打开时发普通通知（默认提前 5 分钟）。
/// 每次日程有改动或回到 App 时重排接下来 7 天的提醒。
@MainActor @Observable
final class Reminders {
    static let shared = Reminders()

    private static let enabledKey = "pg.notify.enabled"
    private static let leadKey = "pg.notify.lead"
    private static let goalsKey = "pg.notify.goals"
    private static let alarmsKey = "pg.alarms.v1"
    private static let fillKey = "pg.fill.enabled"
    private static let fillMinuteKey = "pg.fill.minute"

    private var storedNotify: Bool
    private var storedLead: Int
    private var storedGoals: Bool
    /// 总开关：到点通知我
    var notifyEnabled: Bool {
        get { storedNotify }
        set { storedNotify = newValue; UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }
    /// 默认提前几分钟
    var lead: Int {
        get { storedLead }
        set { storedLead = newValue; UserDefaults.standard.set(newValue, forKey: Self.leadKey) }
    }
    /// 目标时间也通知
    var goalTime: Bool {
        get { storedGoals }
        set { storedGoals = newValue; UserDefaults.standard.set(newValue, forKey: Self.goalsKey) }
    }
    /// Build 29：每晚 21:30 提醒补记今天的时间（和「到点通知我」分开）
    private var storedFill: Bool
    var fillEnabled: Bool {
        get { storedFill }
        set { storedFill = newValue; UserDefaults.standard.set(newValue, forKey: Self.fillKey) }
    }
    /// Build 31：补记提醒几点（一天里的第几分钟），默认 21:30，可以自己改
    private var storedFillMinute: Int
    var fillMinute: Int {
        get { storedFillMinute }
        set { storedFillMinute = max(0, min(24 * 60 - 1, newValue)); UserDefaults.standard.set(storedFillMinute, forKey: Self.fillMinuteKey) }
    }
    /// 接下来排着的闹钟（设置 › 提醒与闹钟 里列出来）
    struct Upcoming: Identifiable, Hashable {
        var id: String
        var title: String
        var fire: Date
    }
    private(set) var upcoming: [Upcoming] = []
    /// 系统允许发通知
    private(set) var notifyAuthorized = false
    /// 系统设置里通知被关了
    private(set) var notifyDenied = false
    private(set) var alarmState: AlarmManager.AuthorizationState = .notDetermined
    /// 现在排着的闹钟个数（显示在设置里）
    private(set) var alarmCount = 0
    private(set) var lastError: String?

    private init() {
        let d = UserDefaults.standard
        storedNotify = d.object(forKey: Self.enabledKey) as? Bool ?? false
        storedLead = d.object(forKey: Self.leadKey) as? Int ?? 5
        storedGoals = d.object(forKey: Self.goalsKey) as? Bool ?? true
        storedFill = d.object(forKey: Self.fillKey) as? Bool ?? true
        storedFillMinute = d.object(forKey: Self.fillMinuteKey) as? Int ?? (21 * 60 + 30)
        alarmState = AlarmManager.shared.authorizationState
    }

    static let leadChoices = [0, 5, 10, 15, 30, 60]
    static func leadText(_ m: Int) -> String { m == 0 ? "准点" : m < 60 ? "提前 \(m) 分钟" : "提前 \(m / 60) 小时" }

    // MARK: 权限

    /// 打开总开关时调用：第一次会弹系统询问
    func enableNotifications() async -> Bool {
        if ProcessInfo.processInfo.arguments.contains("-pg.sample") { return false }
        let center = UNUserNotificationCenter.current()
        let ok = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notifyDenied = !ok
        notifyEnabled = ok
        return ok
    }

    /// 打开「每晚提醒补记」：要通知权限，不影响「到点通知我」
    func enableFillReminder() async -> Bool {
        if ProcessInfo.processInfo.arguments.contains("-pg.sample") { notifyAuthorized = true; fillEnabled = true; return true }
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notifyAuthorized = ok
        fillEnabled = ok
        return ok
    }

    /// 第一次把某件事设成闹钟时调用
    func enableAlarms() async -> Bool {
        if AlarmManager.shared.authorizationState == .authorized { alarmState = .authorized; return true }
        // 自动测试里不弹系统权限框
        if ProcessInfo.processInfo.arguments.contains("-pg.sample") { return false }
        let state = (try? await AlarmManager.shared.requestAuthorization()) ?? .denied
        alarmState = state
        return state == .authorized
    }

    /// Build 31：「试一下」——10 秒后响一次，看看锁屏上是什么样子、声音多大
    func testAlarm() async -> Bool {
        guard await enableAlarms() else { lastError = "闹钟权限没打开，到系统设置 › 精进 里打开「闹钟」。"; return false }
        let alert = AlarmPresentation.Alert(
            title: "精进 · 试一下闹钟",
            stopButton: AlarmButton(text: "知道了", textColor: .white, systemImageName: "checkmark"),
            secondaryButton: nil, secondaryButtonBehavior: nil)
        let attributes = AlarmAttributes<PGAlarmMeta>(presentation: AlarmPresentation(alert: alert),
                                                      metadata: PGAlarmMeta(), tintColor: Color(red: 0.18, green: 0.61, blue: 0.58))
        do {
            _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: AlarmManager.AlarmConfiguration<PGAlarmMeta>.alarm(schedule: .fixed(Date().addingTimeInterval(10)), attributes: attributes))
            lastError = nil
            return true
        } catch {
            lastError = "这次没排上，稍后再试。"
            return false
        }
    }

    func refreshPermissions() async {
        let status: UNAuthorizationStatus = await withCheckedContinuation { cont in
            UNUserNotificationCenter.current().getNotificationSettings { s in cont.resume(returning: s.authorizationStatus) }
        }
        let denied = status == .denied
        notifyAuthorized = status == .authorized || status == .provisional
        notifyDenied = denied
        if notifyDenied { notifyEnabled = false }
        alarmState = AlarmManager.shared.authorizationState
    }

    // MARK: 重排

    private struct Want {
        let key: String
        let title: String
        let body: String
        let fire: Date
        let kind: ReminderKind
    }

    /// 接下来 7 天每件事该怎么提醒
    private func wants(_ store: AppStore) -> [Want] {
        let now = store.now
        let today = Cal.cal.startOfDay(for: now)
        var out: [Want] = []
        for i in 0..<7 {
            let date = Cal.add(today, days: i)
            for o in store.day(date).items where !store.isDone(o.key) {
                // 这天跳过的不提醒
                if store.disposition(o.key, day: o.day, start: o.start) != nil { continue }
                let setting: (String?, Int?)
                // Build 28：每周固定行程也能单独设闹钟或通知
                if o.key.hasPrefix("b:"), let b = store.data.blocks.first(where: { $0.id == o.sourceID }), b.reminder != nil {
                    let kind = ReminderKind(rawValue: b.reminder ?? "") ?? .off
                    if kind == .off || (kind == .notify && !notifyEnabled) { continue }
                    let before = b.remindBefore ?? (kind == .alarm ? 0 : lead)
                    let start = Cal.cal.date(byAdding: .minute, value: o.start, to: date) ?? date
                    let fire = start.addingTimeInterval(TimeInterval(-before * 60))
                    guard fire > now.addingTimeInterval(5) else { continue }
                    let when = "\(Cal.hm(o.start))–\(Cal.hm(o.end))"
                    out.append(Want(key: o.id + "@" + o.day, title: o.title,
                                    body: before == 0 ? "现在开始 · \(when)" : "\(before) 分钟后开始 · \(when)",
                                    fire: fire, kind: kind))
                    continue
                }
                switch o.kind {
                case .task:
                    guard let t = store.data.tasks.first(where: { $0.id == o.sourceID }) else { continue }
                    setting = (t.reminder, t.remindBefore)
                case .appt:
                    guard let a = store.data.appointments.first(where: { $0.id == o.sourceID }) else { continue }
                    setting = (a.reminder, a.remindBefore)
                default:
                    guard o.goalID != nil, goalTime else { continue }
                    setting = (nil, nil)
                }
                let kind = ReminderKind(rawValue: setting.0 ?? "") ?? (notifyEnabled ? .notify : .off)
                if kind == .off || (kind == .notify && !notifyEnabled) { continue }
                let before = setting.1 ?? (kind == .alarm ? 0 : lead)
                let start = Cal.cal.date(byAdding: .minute, value: o.start, to: date) ?? date
                let fire = start.addingTimeInterval(TimeInterval(-before * 60))
                guard fire > now.addingTimeInterval(5) else { continue }
                let when = "\(Cal.hm(o.start))–\(Cal.hm(o.end))"
                out.append(Want(key: o.id + "@" + o.day, title: o.title,
                                body: before == 0 ? "现在开始 · \(when)" : "\(before) 分钟后开始 · \(when)",
                                fire: fire, kind: kind))
            }
        }
        return out.sorted { $0.fire < $1.fire }
    }

    /// 日程改了、回到 App 时调用
    func sync(_ store: AppStore) async {
        let all = wants(store)
        await syncNotifications(all.filter { $0.kind == .notify })
        await syncAlarms(all.filter { $0.kind == .alarm })
    }

    private func syncNotifications(_ list: [Want]) async {
        let center = UNUserNotificationCenter.current()
        // 这个 App 只排自己的提醒，全部清掉再按现在的日程重排
        center.removeAllPendingNotificationRequests()
        // Build 29：每晚提醒补记（每天重复一条）；Build 31 起时间可以自己设
        if fillEnabled && notifyAuthorized {
            let c = UNMutableNotificationContent()
            c.title = "补记今天"
            c.body = "花 1 分钟，把今天没记的时间点一个类别补上"
            c.sound = .default
            let req = UNNotificationRequest(identifier: "pg.fill.nightly", content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: fillMinute / 60, minute: fillMinute % 60), repeats: true))
            try? await center.add(req)
        }
        guard notifyEnabled else { return }
        // 系统最多排 64 个，留些余量
        for w in list.prefix(56) {
            let c = UNMutableNotificationContent()
            c.title = w.title
            c.body = w.body
            c.sound = .default
            c.interruptionLevel = .active
            let comps = Cal.cal.dateComponents([.year, .month, .day, .hour, .minute], from: w.fire)
            let req = UNNotificationRequest(identifier: "pg." + w.key, content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            center.add(req, withCompletionHandler: nil)
        }
    }

    /// 记下排过的闹钟：事情 → (闹钟 id, 响的时间)；只改有变化的
    private func syncAlarms(_ list: [Want]) async {
        let d = UserDefaults.standard
        var saved = (d.dictionary(forKey: Self.alarmsKey) as? [String: [String]]) ?? [:]
        let manager = AlarmManager.shared
        let wanted = Dictionary(list.prefix(30).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        // 不要了的、时间变了的：取消
        for (key, v) in saved {
            let fire = v.count > 1 ? Double(v[1]) ?? 0 : 0
            if let w = wanted[key], abs(w.fire.timeIntervalSince1970 - fire) < 1 { continue }
            if let id = v.first.flatMap(UUID.init(uuidString:)) { try? manager.cancel(id: id) }
            saved[key] = nil
        }
        // Build 28：有默认带闹钟的事（比如拆开排的几段）、但还没问过闹钟权限时，问一次（测试数据里不问）
        if !wanted.isEmpty, manager.authorizationState == .notDetermined,
           !ProcessInfo.processInfo.arguments.contains("-pg.sample") {
            _ = await enableAlarms()
        }
        if !wanted.isEmpty, manager.authorizationState == .authorized {
            for (key, w) in wanted where saved[key] == nil {
                let id = UUID()
                let alert = AlarmPresentation.Alert(
                    title: LocalizedStringResource(stringLiteral: w.title),
                    stopButton: AlarmButton(text: "知道了", textColor: .white, systemImageName: "checkmark"),
                    secondaryButton: nil, secondaryButtonBehavior: nil)
                let attributes = AlarmAttributes<PGAlarmMeta>(presentation: AlarmPresentation(alert: alert),
                                                              metadata: PGAlarmMeta(), tintColor: Color(red: 0.18, green: 0.61, blue: 0.58))
                do {
                    _ = try await manager.schedule(id: id, configuration: AlarmManager.AlarmConfiguration<PGAlarmMeta>.alarm(schedule: .fixed(w.fire), attributes: attributes))
                    saved[key] = [id.uuidString, String(w.fire.timeIntervalSince1970), w.title]
                    lastError = nil
                } catch {
                    lastError = "有闹钟没排上，可以在系统设置里看看精进的闹钟权限。"
                }
            }
        }
        d.set(saved, forKey: Self.alarmsKey)
        alarmCount = saved.count
        upcoming = saved.compactMap { k, v -> Upcoming? in
            guard v.count > 1, let t = Double(v[1]) else { return nil }
            return Upcoming(id: k, title: v.count > 2 ? v[2] : (wanted[k]?.title ?? "闹钟"), fire: Date(timeIntervalSince1970: t))
        }.sorted { $0.fire < $1.fire }
        alarmState = manager.authorizationState
    }
}

/// 事项、约定、每周固定编辑页里的「提醒」一行
/// Build 28：原来的下拉菜单换成三个一点就选的按钮，下面选提前多久
struct ReminderPicker: View {
    @Binding var reminder: String?
    @Binding var before: Int?
    /// 没设时实际会怎样；nil = 跟「到点通知我」
    var fallback: ReminderKind? = nil
    var weekly = false
    @State private var reminders = Reminders.shared

    private var kind: ReminderKind? { reminder.flatMap(ReminderKind.init(rawValue:)) }
    private var shown: ReminderKind { kind ?? fallback ?? (reminders.notifyEnabled ? .notify : .off) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("提醒").font(.system(size: 15)).foregroundStyle(V4.ink)
            ReminderChips(kind: kind, fallback: fallback ?? (reminders.notifyEnabled ? .notify : .off), weekly: weekly) { k in
                withAnimation(Anim.quick) { reminder = k.rawValue }
            }
            .accessibilityIdentifier("reminder.kind")
            if shown != .off {
                HStack {
                    Text("什么时候").foregroundStyle(V4.t2)
                    Spacer()
                    Picker("什么时候", selection: Binding(get: { before ?? (shown == .alarm ? 0 : reminders.lead) }, set: { before = $0 })) {
                        ForEach(Reminders.leadChoices, id: \.self) { Text(Reminders.leadText($0)).tag($0) }
                    }
                    .labelsHidden()
                }
                .font(.system(size: 15))
            }
        }
    }
}

/// Build 28：一下就能设提醒。三个按钮：闹钟 / 通知 / 不提醒，点一下就生效（可撤销）。
/// 第一次选闹钟或通知时会弹系统权限询问。
struct ReminderChips: View {
    /// 现在显式设的方式；nil 表示跟默认走
    var kind: ReminderKind?
    /// 没设时实际会怎样（给用户看当前状态）
    var fallback: ReminderKind
    var weekly = false
    var onPick: (ReminderKind) -> Void
    @State private var reminders = Reminders.shared

    private var shown: ReminderKind { kind ?? fallback }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach([ReminderKind.alarm, .notify, .off]) { k in
                    let on = shown == k
                    Button {
                        guard !on || kind == nil else { return }
                        Feel.haptic(.select)
                        if k == .alarm { Task { @MainActor in _ = await reminders.enableAlarms() } }
                        else if k == .notify && !reminders.notifyEnabled { Task { @MainActor in _ = await reminders.enableNotifications() } }
                        onPick(k)
                    } label: {
                        Label(k.title, systemImage: on && k != .off ? k.symbol + ".fill" : k.symbol)
                            .font(.system(size: 13.5, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.white : V4.ink)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(on ? (k == .off ? V4.t2 : V4.brand) : V4.soft, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reminder.chip.\(k.rawValue)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if shown == .alarm {
                Text(reminders.alarmState == .denied ? "闹钟权限被关了，到系统设置 › 精进 里打开。"
                     : weekly ? "每周这几天到点都会响，App 关着、静音时也会响。" : "到点会像闹钟一样响，App 关着、静音时也会响。")
                    .font(V4Font.meta).foregroundStyle(reminders.alarmState == .denied ? V4.warn : V4.t3)
            } else if shown == .notify && reminders.notifyDenied {
                Text("通知被关了，到系统设置 › 精进 › 通知 里打开。").font(V4Font.meta).foregroundStyle(V4.warn)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reminder.chips")
    }
}
