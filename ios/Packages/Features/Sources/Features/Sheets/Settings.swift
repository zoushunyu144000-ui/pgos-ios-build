import AlarmKit
import enum DesignSystem.Haptics
import enum DesignSystem.HapticLevel
import enum DesignSystem.Sounds
import SwiftUI
import AVFoundation
import UserNotifications
import UniformTypeIdentifiers

// MARK: 设置（Build 31：按用途分成几组，每组点进去再看细节；第一页只留一眼能看懂的几行）

struct SettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showAI = false
    @State private var reminders = Reminders.shared
    @State private var calendar = CalendarSync.shared

    var body: some View {
        SheetFrame(title: "设置") {
            Form {
                Section {
                    DatePicker("起床", selection: minuteBinding(Binding(get: { store.data.awakeStart }, set: { store.setAwake($0, store.data.awakeEnd) })),
                               displayedComponents: .hourAndMinute)
                    DatePicker("睡觉", selection: minuteBinding(Binding(get: { store.data.awakeEnd }, set: { store.setAwake(store.data.awakeStart, max($0, store.data.awakeStart + 60)) })),
                               displayedComponents: .hourAndMinute)
                    SettingsRow(title: "正常的一周", symbol: "repeat", tint: 1) { router.sheet = .template }
                } header: { Text("作息") }.v4Row()

                Section {
                    NavigationLink { ReminderSettings() } label: {
                        SettingsLabel(title: "闹钟与提醒", symbol: "alarm", tint: 10, value: alarmValue)
                    }
                    .accessibilityIdentifier("settings.reminders")
                    NavigationLink { TimeLogSettings() } label: {
                        SettingsLabel(title: "时间记录", symbol: "clock", tint: 3,
                                      value: reminders.fillEnabled && reminders.notifyAuthorized ? "\(Cal.hm(reminders.fillMinute)) 提醒补记" : "")
                    }
                    .accessibilityIdentifier("settings.timelog")
                    NavigationLink { CalendarSettings() } label: {
                        SettingsLabel(title: "iPhone 日历", symbol: "calendar", tint: 5, value: calendar.enabled ? "已同步" : "关")
                    }
                    .accessibilityIdentifier("settings.calendarPage")
                } header: { Text("提醒和记录") }.v4Row()

                Section {
                    NavigationLink { GoalSettings() } label: {
                        SettingsLabel(title: "目标与方向", symbol: "scope", tint: 6, value: "")
                    }
                    Button { showAI = true } label: {
                        HStack {
                            SettingsLabel(title: "AI 助手", symbol: "sparkles", tint: 0,
                                          value: AIAccount.shared.isConnected ? AIAccount.shared.provider.name : "未连接")
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(V4.t3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.ai")
                    NavigationLink { FeelSettings() } label: {
                        SettingsLabel(title: "声音与震动", symbol: "speaker.wave.2", tint: 4,
                                      value: Haptics.level == .off ? (Sounds.isEnabled ? "只有声音" : "关") : "震动" + Haptics.level.title)
                    }
                    .accessibilityIdentifier("settings.feel")
                    NavigationLink { WidgetSettings() } label: {
                        SettingsLabel(title: "桌面小组件", symbol: "square.grid.2x2", tint: 1, value: "")
                    }
                    .accessibilityIdentifier("settings.widgets")
                } header: { Text("偏好") }.v4Row()

                Section {
                    NavigationLink { PermissionSettings() } label: {
                        SettingsLabel(title: "权限", symbol: "lock.shield", tint: 7, value: "")
                    }
                    .accessibilityIdentifier("settings.permissions")
                    NavigationLink { DataSettings() } label: {
                        SettingsLabel(title: "数据与备份", symbol: "externaldrive", tint: 8, value: "")
                    }
                    .accessibilityIdentifier("settings.data")
                    LabeledContent("版本", value: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                } footer: {
                    Text(CloudFolderBackup.shared.isOn ? "数据存在这台手机上，每天另存一份到你选的云盘文件夹。" : "数据只存在这台手机上，每天自动备份。")
                }.v4Row()
            }
            .sheet(isPresented: $showAI) { AIConnectSheet() }
        }
    }

    private var alarmValue: String {
        if reminders.alarmState == .denied { return "权限被关了" }
        return reminders.alarmCount > 0 ? "\(reminders.alarmCount) 个闹钟" : ""
    }
}

/// 设置里一行：彩色小方块图标 + 名字 + 右边的当前状态
struct SettingsLabel: View {
    var title: String
    var symbol: String
    var tint: Int
    var value: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.choice(tint).inkColor())
                .frame(width: 30, height: 30)
                .background(Palette.choice(tint).blockColor(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title).foregroundStyle(V4.ink)
            Spacer(minLength: 8)
            if !value.isEmpty { Text(value).font(.system(size: 15)).foregroundStyle(V4.t2).lineLimit(1) }
        }
    }
}

/// 点了打开另一个面板的一行
struct SettingsRow: View {
    var title: String
    var symbol: String
    var tint: Int
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                SettingsLabel(title: title, symbol: symbol, tint: tint, value: "")
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(V4.t3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    func settingsPage(_ title: String) -> some View {
        self.scrollContentBackground(.hidden).background(V4.bg)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: 闹钟与提醒

struct ReminderSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var reminders = Reminders.shared
    @State private var testing = false
    @State private var tested = false

    var body: some View {
        Form {
            Section {
                if reminders.alarmState == .denied {
                    Label("闹钟权限被关了，到 iPhone 设置 › 精进 里打开「闹钟」。", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 14)).foregroundStyle(V4.warn)
                }
                if reminders.upcoming.isEmpty {
                    Text("还没有排闹钟。在事项里点「闹钟」，或者跟 AI 说「明早 7 点叫我」。")
                        .font(.system(size: 14)).foregroundStyle(V4.t2)
                } else {
                    ForEach(reminders.upcoming.prefix(12)) { a in
                        HStack(spacing: 10) {
                            Image(systemName: "alarm.fill").font(.system(size: 13)).foregroundStyle(V4.brand)
                            Text(a.title).foregroundStyle(V4.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(when(a.fire)).font(.system(size: 14)).monospacedDigit().foregroundStyle(V4.t2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if reminders.upcoming.count > 12 {
                        Text("还有 \(reminders.upcoming.count - 12) 个").font(V4Font.meta).foregroundStyle(V4.t3)
                    }
                }
                Button {
                    testing = true
                    Task { @MainActor in
                        let ok = await reminders.testAlarm()
                        testing = false
                        tested = ok
                        if ok { Feel.play(.alarm) }
                        else { router.say(reminders.lastError ?? "这次没排上", store: store, undoable: false) }
                    }
                } label: {
                    HStack {
                        Label(tested ? "10 秒后会响，可以先锁屏" : "试一下：10 秒后响", systemImage: tested ? "checkmark.circle" : "play.circle")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(testing)
                .accessibilityIdentifier("settings.testAlarm")
            } header: { Text("接下来的闹钟") } footer: {
                Text("用的是 iPhone 系统闹钟：锁屏、静音、App 关着都会全屏响，样子和「时钟」一样。苹果不让别的 App 把闹钟放进「时钟」的列表，所以排着的闹钟在这里看。")
            }.v4Row()

            Section {
                Toggle("到点通知我", isOn: Binding(get: { reminders.notifyEnabled }, set: { on in
                    if on { Task { @MainActor in if !(await reminders.enableNotifications()) { router.say("通知被关了，到系统设置 › 精进 › 通知 里打开", store: store, undoable: false) } } }
                    else { reminders.notifyEnabled = false }
                }))
                .accessibilityIdentifier("settings.notify")
                if reminders.notifyEnabled {
                    Picker("默认", selection: Binding(get: { reminders.lead }, set: { reminders.lead = $0 })) {
                        ForEach(Reminders.leadChoices, id: \.self) { Text(Reminders.leadText($0)).tag($0) }
                    }
                    Toggle("目标时间也提醒", isOn: Binding(get: { reminders.goalTime }, set: { reminders.goalTime = $0 }))
                }
            } header: { Text("通知") } footer: {
                Text(reminders.notifyDenied ? "系统设置里关掉了精进的通知，要先到 设置 › 精进 › 通知 打开。"
                     : "没设闹钟的事，到点在锁屏上提示一下。")
            }.v4Row()
        }
        .settingsPage("闹钟与提醒")
        .task { await reminders.sync(store) }
    }

    private func when(_ d: Date) -> String {
        let today = Cal.cal.startOfDay(for: store.now)
        let day = Cal.cal.startOfDay(for: d)
        let n = Cal.cal.dateComponents([.day], from: today, to: day).day ?? 0
        let prefix = n == 0 ? "今天" : n == 1 ? "明天" : "周\(Cal.dayNames[Cal.weekday(d)])"
        return prefix + " " + Cal.hm(Cal.minute(d))
    }
}

// MARK: 时间记录

struct TimeLogSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var reminders = Reminders.shared

    var body: some View {
        Form {
            Section {
                SettingsRow(title: "时间类别", symbol: "circle.grid.cross", tint: 3) { router.sheet = .categories }
                    .accessibilityIdentifier("settings.categories")
            } footer: {
                Text("每段时间算一个类别（颜色）。打勾、计时、「现在在做」都会自动记下。")
            }.v4Row()
            Section {
                Toggle("每晚提醒补记", isOn: Binding(get: { reminders.fillEnabled && reminders.notifyAuthorized }, set: { on in
                    if on { Task { @MainActor in if !(await reminders.enableFillReminder()) { router.say("通知被关了，到系统设置 › 精进 › 通知 里打开", store: store, undoable: false) } } }
                    else { reminders.fillEnabled = false }
                    resync()
                }))
                .accessibilityIdentifier("settings.fill")
                if reminders.fillEnabled {
                    DatePicker("几点提醒", selection: minuteBinding(Binding(get: { reminders.fillMinute }, set: { reminders.fillMinute = $0; resync() })),
                               displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("settings.fillTime")
                }
            } footer: {
                Text("行程常常很晚结束的话，设晚一点。没记的时间点一个类别补上就好，花不了 1 分钟。")
            }.v4Row()
        }
        .settingsPage("时间记录")
    }

    private func resync() { Task { @MainActor in await reminders.sync(store) } }
}

// MARK: iPhone 日历

struct CalendarSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var calendar = CalendarSync.shared
    @State private var importing = false
    @State private var pending: ICSImport.Result?

    var body: some View {
        Form {
            Section {
                Toggle("同步到 iPhone 日历", isOn: Binding(get: { calendar.enabled }, set: { on in
                    if on {
                        Task { @MainActor in
                            var ok = calendar.hasAccess
                            if !ok { ok = await calendar.requestAccess() }
                            if ok {
                                calendar.enabled = true
                                calendar.makeCalendar()
                                calendar.sync(store)
                            } else {
                                router.say("没有日历权限，到系统设置 › 精进 › 日历 里选「完全访问」", store: store, undoable: false)
                            }
                        }
                    } else {
                        calendar.clear()
                        calendar.enabled = false
                    }
                }))
                .accessibilityIdentifier("settings.calendar")
                if calendar.enabled && calendar.hasAccess {
                    Picker("放在", selection: Binding(get: { calendar.calendar?.source.sourceIdentifier ?? "" }, set: { id in
                        if let src = calendar.sources.first(where: { $0.sourceIdentifier == id }) {
                            calendar.clear()
                            calendar.makeCalendar(in: src)
                            calendar.sync(store)
                        }
                    })) {
                        ForEach(calendar.sources, id: \.sourceIdentifier) { Text($0.title).tag($0.sourceIdentifier) }
                    }
                    LabeledContent("写在", value: calendar.calendarPlace)
                    if let t = calendar.lastSync {
                        LabeledContent("已写入", value: "\(calendar.written) 件 · \(t.formatted(date: .omitted, time: .shortened))")
                    }
                }
                if let n = calendar.note { Text(n).font(V4Font.meta).foregroundStyle(V4.t2) }
                if let e = calendar.lastError { Text(e).font(V4Font.meta).foregroundStyle(V4.warn) }
            } footer: {
                Text("放接下来两周的事项、约定和目标时间。单向：在日历 App 里改不会改回精进。选 Google 账号会同步到谷歌日历。")
            }.v4Row()
            Section {
                Toggle("避开其他日历里的安排", isOn: Binding(get: { calendar.readBusy }, set: { on in
                    if on {
                        Task { @MainActor in
                            var ok = calendar.hasAccess
                            if !ok { ok = await calendar.requestAccess() }
                            if ok { calendar.readBusy = true }
                            else { router.say("没有日历权限，到系统设置 › 精进 › 日历 里选「完全访问」", store: store, undoable: false) }
                        }
                    } else { calendar.readBusy = false }
                }))
            } footer: {
                Text("打开后，AI 排时间会绕开你别的日历里的事。")
            }.v4Row()
            // Build 35：谷歌、iCloud、Outlook、公司日历……只要在 iPhone 日历里能看到，就能显示在精进里
            Section {
                Toggle("在今天和周视图里显示", isOn: Binding(get: { calendar.showOthers }, set: { on in
                    if on {
                        Task { @MainActor in
                            var ok = calendar.hasAccess
                            if !ok { ok = await calendar.requestAccess() }
                            if ok { calendar.showOthers = true }
                            else { router.say("没有日历权限，到设置 › 权限 里打开日历", store: store, undoable: false) }
                        }
                    } else { calendar.showOthers = false }
                }))
                .accessibilityIdentifier("settings.calendarShow")
                Button { importing = true } label: { Label("导入日历文件（.ics）", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("settings.icsImport")
            } header: { Text("其他日历") } footer: {
                Text("谷歌、Outlook、公司或学校的日历，先在 iPhone 设置 › 日历 › 账户 里登录，就会以灰色显示在这里，只读不改。课表也可以导出成 .ics 文件导入，每周重复的变成每周固定。")
            }.v4Row()
        }
        .settingsPage("iPhone 日历")
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "ics") ?? .data, .calendarEvent]) { r in
            guard case .success(let url) = r else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                router.say("这个文件读不出来", store: store, undoable: false); return
            }
            let parsed = ICSImport.parse(text, now: store.now)
            if parsed.isEmpty { router.say("文件里没有能导入的安排", store: store, undoable: false) } else { pending = parsed }
        }
        .alert("导入这些安排？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("导入") {
                if let p = pending {
                    store.commit("导入日历文件", upserts: p.weekly.map { .block($0) } + p.once.map { .appointment($0) })
                    router.say("已导入 \(p.weekly.count + p.once.count) 个安排，可撤销", store: store)
                }
                pending = nil
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            if let p = pending {
                Text([p.weekly.isEmpty ? nil : "每周固定 \(p.weekly.count) 个", p.once.isEmpty ? nil : "单次约定 \(p.once.count) 个",
                      p.skipped > 0 ? "跳过 \(p.skipped) 个（全天、已过去或不是每周重复）" : nil].compactMap { $0 }.joined(separator: "\n"))
            }
        }
    }
}

// MARK: 目标与方向

struct GoalSettings: View {
    @Environment(Router.self) private var router
    var body: some View {
        Form {
            Section {
                SettingsRow(title: "长期方向", symbol: "scope", tint: 6) { router.sheet = .direction }
                SettingsRow(title: "人生领域", symbol: "square.grid.2x2", tint: 2) { router.sheet = .areas }
                SettingsRow(title: "暂停的目标", symbol: "pause.circle", tint: 8) { router.sheet = .paused }
            }.v4Row()
        }
        .settingsPage("目标与方向")
    }
}

// MARK: 声音与震动

struct FeelSettings: View {
    @State private var level = Haptics.level
    @State private var sounds = Sounds.isEnabled
    var body: some View {
        Form {
            Section {
                Picker("震动强度", selection: Binding(get: { level }, set: { level = $0; Haptics.level = $0; Haptics.preview() })) {
                    ForEach(HapticLevel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("feel.level")
                if level != .off {
                    Button("试一下") { Haptics.preview() }
                }
            } header: {
                Text("震动")
            } footer: {
                Text("按下、勾完成、拖动、撤销时都会震一下，完成时震得更明显。「超强」每一下都很重。")
            }.v4Row()
            Section {
                Toggle("操作音效", isOn: Binding(get: { sounds }, set: { sounds = $0; Sounds.isEnabled = $0; if $0 { Feel.play(.add) } }))
            } footer: {
                Text("声音跟着静音键，不打断你在听的音乐。")
            }.v4Row()
        }
        .settingsPage("声音与震动")
    }
}

// MARK: 数据与备份

struct DataSettings: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var askSample = false
    @State private var askErase = false
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var pending: AppData?
    @State private var pendingName = ""
    @State private var showBackups = false
    @State private var pickingFolder = false
    @State private var cloud = CloudFolderBackup.shared

    var body: some View {
        Form {
            Section {
                if let exportURL {
                    ShareLink(item: exportURL) { Label("导出全部数据", systemImage: "square.and.arrow.up") }
                } else {
                    Button { exportURL = store.exportURL() } label: { Label("准备导出数据", systemImage: "square.and.arrow.up") }
                }
                Button { importing = true } label: { Label("从备份文件恢复", systemImage: "square.and.arrow.down") }
                Button { showBackups = true } label: { Label("自动备份（最近 14 天）", systemImage: "clock.arrow.circlepath") }
            } footer: {
                Text("每天自动备份到「文件」App 的「精进」文件夹。删除 App 会连备份一起删。")
            }.v4Row()
            Section {
                Button("载入示例数据") { askSample = true }
                Button("清空全部数据", role: .destructive) { askErase = true }
            }.v4Row()
            // Build 35：每天另存一份到云盘文件夹
            Section {
                if let name = cloud.folderName {
                    LabeledContent("存到", value: name)
                    if let t = cloud.lastWrite {
                        LabeledContent("上次", value: t.formatted(date: .abbreviated, time: .shortened))
                    }
                    Button { if let d = try? JSONEncoder().encode(store.data) { cloud.write(d, force: true) } } label: {
                        Label("现在备份一次", systemImage: "arrow.up.doc")
                    }
                    .accessibilityIdentifier("settings.cloudNow")
                    Button { pickingFolder = true } label: { Label("换一个文件夹", systemImage: "folder") }
                    Button("不再备份到云盘", role: .destructive) { cloud.turnOff() }
                } else {
                    Button { pickingFolder = true } label: { Label("选一个云盘文件夹", systemImage: "icloud.and.arrow.up") }
                        .accessibilityIdentifier("settings.cloudPick")
                }
                if let e = cloud.lastError { Text(e).font(V4Font.meta).foregroundStyle(V4.warn) }
            } header: { Text("备份到云盘") } footer: {
                Text("在 iCloud 云盘或谷歌云盘里建一个「精进备份」文件夹选它，之后每天自动存一份。删了 App 或换手机，用上面的「从备份文件恢复」选那份文件就行。自动同步要等上架以后。")
            }.v4Row()
        }
        .settingsPage("数据与备份")
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { r in
            if case .success(let url) = r {
                cloud.choose(url)
                if cloud.isOn, let d = try? JSONEncoder().encode(store.data) { cloud.write(d, force: true) }
            }
        }
        .confirmationDialog("载入示例会替换现在的全部安排、目标和事项。", isPresented: $askSample, titleVisibility: .visible) {
            Button("替换成示例", role: .destructive) {
                store.snapshot("载入示例前")
                store.loadSample()
                router.say("已载入示例数据", store: store, undoable: false)
                router.sheet = nil
            }
        }
        .confirmationDialog("清空前会自动存一份备份，可在「自动备份」里恢复。确定清空全部数据？", isPresented: $askErase, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                store.snapshot("清空前")
                store.eraseAll()
                router.say("已清空", store: store, undoable: false)
                router.sheet = nil
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            if case .success(let url) = r { load(url) }
        }
        .sheet(isPresented: $showBackups) {
            BackupList { url in showBackups = false; load(url) }
                .environment(store)
        }
        .alert("用这份备份替换现在的数据？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("恢复", role: .destructive) {
                if let d = pending { store.restore(d); router.say("已恢复：\(AppStore.summary(d))", store: store, undoable: false) }
                pending = nil
                router.sheet = nil
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            Text("\(pendingName)\n里面有 \(pending.map(AppStore.summary) ?? "")。\n现在的数据会先自动另存一份。")
        }
    }

    private func load(_ url: URL) {
        do {
            pending = try store.peekBackup(url)
            pendingName = url.lastPathComponent
        } catch {
            store.lastError = "这个文件读不出来，不是精进导出的备份：\(error.localizedDescription)"
        }
    }
}


// MARK: 权限（Build 35）

/// 精进用到的系统权限放在一页：现在是什么状态，没问过就当场问，关掉了就跳到系统设置
struct PermissionSettings: View {
    @State private var reminders = Reminders.shared
    @State private var calendar = CalendarSync.shared
    @State private var camera = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.scenePhase) private var scenePhase

    private enum Access { case allowed, denied, notAsked, limited }

    var body: some View {
        Form {
            Section {
                row("通知", "bell.badge", tint: 3, note: "到点提醒、每晚提醒补记", state: notifyState) {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                }
                row("闹钟", "alarm", tint: 10, note: "标了闹钟的事到点像闹钟一样响", state: alarmState) {
                    _ = await reminders.enableAlarms()
                }
                row("日历", "calendar", tint: 5, note: "写进 iPhone 日历，读其他日历的安排", state: calendarState) {
                    _ = await calendar.requestAccess()
                }
                row("相机", "camera", tint: 1, note: "拍课表、行程单给 AI 排", state: cameraState) {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    camera = AVCaptureDevice.authorizationStatus(for: .video)
                }
            } footer: {
                Text("照片和文件每次由你自己挑，不需要整体授权。")
            }.v4Row()
            Section {
                Button { openSystemSettings() } label: {
                    Label("打开系统设置 › 精进", systemImage: "gearshape")
                }
                .accessibilityIdentifier("permissions.openSettings")
            }.v4Row()
        }
        .settingsPage("权限")
        .task { await refresh() }
        .onChange(of: scenePhase) { _, p in if p == .active { Task { await refresh() } } }
    }

    private var notifyState: Access { reminders.notifyAuthorized ? .allowed : reminders.notifyDenied ? .denied : .notAsked }
    private var alarmState: Access {
        switch reminders.alarmState {
        case .authorized: .allowed
        case .denied: .denied
        default: .notAsked
        }
    }
    private var calendarState: Access {
        switch calendar.status {
        case .fullAccess: .allowed
        case .writeOnly: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
    }
    private var cameraState: Access {
        switch camera {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    private func refresh() async {
        await reminders.refreshPermissions()
        calendar.refreshStatus()
        camera = AVCaptureDevice.authorizationStatus(for: .video)
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private func row(_ title: String, _ symbol: String, tint: Int, note: String, state: Access, ask: @escaping () async -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.choice(tint).inkColor())
                .frame(width: 30, height: 30)
                .background(Palette.choice(tint).blockColor(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(V4.ink)
                Text(note).font(V4Font.meta).foregroundStyle(V4.t2).lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                if state == .notAsked { Task { await ask(); await refresh() } } else { openSystemSettings() }
            } label: {
                Text(state == .allowed ? "已允许" : state == .limited ? "只能写" : state == .notAsked ? "允许" : "去打开")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state == .allowed ? V4.t2 : V4.brandInk)
                    .padding(.horizontal, 12).frame(minHeight: 30)
                    .background(state == .allowed ? V4.soft : V4.brandSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("permissions.\(title)")
        }
        .padding(.vertical, 2)
    }
}

// MARK: 桌面小组件（Build 33）

/// 看小组件能不能拿到数据：共享文件夹能不能用、小组件上次什么时候读到
struct WidgetSettings: View {
    @Environment(AppStore.self) private var store
    @State private var health = WidgetBridge.Health(shared: false, lastRead: nil)
    @State private var checked = false

    var body: some View {
        Form {
            Section {
                LabeledContent("数据共享") {
                    Label(health.shared ? "正常" : "不可用", systemImage: health.shared ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(health.shared ? V4.brandInk : V4.warn)
                }
                .accessibilityIdentifier("widgets.shared")
                LabeledContent("小组件上次读到", value: lastReadText)
                    .accessibilityIdentifier("widgets.lastRead")
                Button("重新检查并刷新小组件") { check() }
                    .accessibilityIdentifier("widgets.check")
            } footer: {
                Text(footer)
            }
            Section {
                Text("长按桌面空白处，点左上角「编辑」→「添加小组件」，搜「精进」。有小、中、大三种，锁屏上也能放。计时开始后，锁屏和灵动岛会显示正在做的事和时间。")
                    .font(.system(size: 14)).foregroundStyle(V4.t2)
            } header: { Text("怎么加") }
        }
        .scrollContentBackground(.hidden).background(V4.bg)
        .navigationTitle("桌面小组件").navigationBarTitleDisplayMode(.inline)
        .onAppear { if !checked { check() } }
    }

    private var lastReadText: String {
        guard let d = health.lastRead else { return "还没读到" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    private var footer: String {
        if !health.shared {
            return "这次安装拿不到 App 和小组件之间的共享空间，小组件会一直显示「打开精进」。用免费 Apple ID 侧载时可能这样，换成付费开发者账号签名就能用。"
        }
        if health.lastRead == nil {
            return "共享正常。把小组件加到桌面后回来点一下「重新检查」，这里会显示它读到数据的时间。"
        }
        return "小组件能读到你的安排，一切正常。"
    }

    private func check() {
        checked = true
        WidgetBridge.publish(store)
        health = WidgetBridge.health()
        Feel.haptic(health.shared ? .add : .undo)
    }
}
