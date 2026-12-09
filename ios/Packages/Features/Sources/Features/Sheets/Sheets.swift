import enum DesignSystem.Sounds
import func DesignSystem.pgHapticsEnabled
import enum DesignSystem.Haptics
import UniformTypeIdentifiers
import SwiftUI

// MARK: 一段安排的详情

struct OccSheet: View {
    var occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let o = occ
        let done = store.isDone(o.key)
        let p = store.palette(for: o)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Glyph(emoji: o.emoji, tint: o.kind == .life ? V4.lifeFill : p.tintColor(), size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(o.title).font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                    Text("\(Cal.md(Cal.date(o.day))) \(Cal.hm(o.start))–\(Cal.hm(o.end)) · \(kindText)").font(V4Font.meta).foregroundStyle(V4.t2)
                }
                Spacer()
            }
            if let g = store.goal(o.goalID) {
                Button { router.sheet = .goal(g.id) } label: {
                    ListRow(title: g.title, subtitle: g.activeStage.map { "当前阶段：\($0.title)" })
                }
                .buttonStyle(.plain).padding(.horizontal, 14).v4Card(14)
            }
            if let by = o.trimmedBy {
                Text("被「\(by)」占了 \(Cal.dur(o.lostMinutes))，这次只剩这一段。").font(V4Font.meta).foregroundStyle(V4.warn)
            } else if let c = o.conflictWith {
                Text("和「\(c)」时间重叠，固定行程不会被自动挪走，需要你自己决定。").font(V4Font.meta).foregroundStyle(V4.warn)
            }
            if o.kind != .life {
                if done {
                    let c = store.completion(o.key)
                    let actual: String = c?.minutes.map { " · 实际 \(Cal.dur($0))" } ?? " · 实际未记录"
                    let counted: String = c?.countsForOutcome == true ? " · 算本周成果" : ""
                    Text("已完成" + actual + counted)
                        .font(V4Font.body).foregroundStyle(V4.ink)
                    HStack(spacing: 8) {
                        shortcut("完成记录", "square.and.pencil") { router.sheet = .finish(o) }
                        shortcut("撤销完成", "arrow.uturn.backward") {
                            store.uncomplete(o.key)
                            router.say("已取消完成", store: store)
                            dismiss()
                        }
                    }
                } else if o.kind == .task, let task = store.data.tasks.first(where: { $0.id == o.sourceID }) {
                    HStack(spacing: 6) {
                        Menu {
                            ForEach(TaskList.allCases.filter { $0 != .someday }, id: \.self) { list in
                                Button(list.title) { move(task, to: list) }
                            }
                            ForEach(store.personalLists) { list in
                                Button(list.emoji + " " + list.name) { move(task, to: .someday, personalListID: list.id) }
                            }
                        } label: {
                            shortcutLabel("移到清单", "folder")
                        }
                        shortcut("开始", "play.fill") {
                            store.startFocus(o)
                            dismiss()
                            router.showFocus = true
                        }
                        shortcut("跳过", "forward.end") {
                            store.complete(o, minutes: nil, countsForOutcome: false)
                            router.say("已完成，实际时长未记录；可撤销", store: store)
                            dismiss()
                        }
                        shortcut("重新安排", "calendar") { edit() }
                    }
                } else {
                    HStack(spacing: 8) {
                        shortcut("开始", "play.fill") {
                            store.startFocus(o)
                            dismiss()
                            router.showFocus = true
                        }
                        shortcut("完成", "checkmark") { router.sheet = .finish(o) }
                    }
                }
            }
            Button(editText) { edit() }
                .font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity)
        }
        .padding(V4.pad)
        .presentationSizing(.fitted)
        .presentationBackground(V4.sheet)
    }

    private func shortcut(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { shortcutLabel(title, symbol) }.buttonStyle(.plain)
    }

    private func shortcutLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
            Text(title).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(V4.ink).frame(maxWidth: .infinity, minHeight: 52).background(V4.soft, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }

    private func move(_ task: TaskItem, to list: TaskList, personalListID: UUID? = nil) {
        if store.moveTasks([task.id], to: list, personalListID: personalListID) > 0 {
            router.say("已移动，可撤销", store: store)
        }
    }
    private var kindText: String {
        switch occ.kind {
        case .fixed: "固定行程"
        case .life: "生活必需"
        case .grow: "目标时间"
        case .appt: "约定"
        case .task: "事项"
        }
    }

    private var editText: String {
        switch occ.kind {
        case .fixed, .life, .grow: "在正常周里修改（每周都会变）"
        case .appt: "修改这个约定"
        case .task: "修改这件事"
        }
    }

    private func edit() {
        switch occ.kind {
        case .fixed, .life, .grow:
            if let b = store.data.blocks.first(where: { $0.id == occ.sourceID }) { router.sheet = .block(b) }
        case .appt:
            if let a = store.data.appointments.first(where: { $0.id == occ.sourceID }) { router.sheet = .appointment(a) }
        case .task:
            if let t = store.data.tasks.first(where: { $0.id == occ.sourceID }) { router.sheet = .task(t) }
        }
    }
}

// MARK: 需要处理的安排

struct IssuesSheet: View {
    var dayKeys: [String]
    @Environment(AppStore.self) private var store
    var body: some View {
        SheetFrame(title: "需要你看一下") {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(dayKeys, id: \.self) { k in
                        let d = Cal.date(k)
                        let issues = store.day(d).issues
                        if !issues.isEmpty {
                            Text("\(Cal.md(d)) 周\(Cal.dayNames[Cal.weekday(d)])").font(V4Font.cap).foregroundStyle(V4.t2).padding(.leading, 4)
                            Group16 {
                                ForEach(Array(issues.enumerated()), id: \.offset) { i, x in
                                    if i > 0 { Divider() }
                                    ListRow(title: x.title, subtitle: x.detail, warn: false, showChevron: false)
                                }
                            }
                        }
                    }
                    Text("规则：约定不会覆盖固定行程；只占掉目标时间里重叠的那一段；生活必需不会被删掉。要改就点那一段去调整。")
                        .font(V4Font.meta).foregroundStyle(V4.t3)
                }
                .padding(V4.pad)
            }
        }
    }
}

// MARK: 正常周

struct TemplateSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        SheetFrame(title: "正常的一周") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("这里设的每周都会沿用。临时的事用「约定」加在某一天，不用改这里。")
                        .font(V4Font.meta).foregroundStyle(V4.t2)
                    ForEach(BlockKind.allCases, id: \.self) { k in
                        let bs = store.data.blocks.filter { $0.kind == k }.sorted { $0.start < $1.start }
                        VStack(alignment: .leading, spacing: 8) {
                            CapTitle(text: k.title)
                            Group16 {
                                ForEach(bs) { b in
                                    Button { router.sheet = .block(b) } label: {
                                        HStack(spacing: 10) {
                                            Text(b.emoji).font(.system(size: 16))
                                            ListRow(title: b.title + (b.kind == .grow ? (store.goal(b.goalID)?.status == .paused ? "（目标暂停中）" : "") : ""),
                                                    subtitle: "\(Cal.daysText(b.days)) \(Cal.hm(b.start))–\(Cal.hm(b.end))")
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Divider()
                                }
                                Button {
                                    if k == .grow, store.activeGoals.isEmpty {
                                        router.sheet = .editGoal(Goal(title: ""))
                                    } else {
                                        router.sheet = .block(TemplateBlock(kind: k, title: "", emoji: k == .life ? "🍜" : k == .grow ? "🎯" : "💼",
                                                                            days: [0, 1, 2, 3, 4], start: k == .life ? 12 * 60 : 9 * 60, end: k == .life ? 13 * 60 : 10 * 60,
                                                                            goalID: k == .grow ? store.activeGoals.first?.id : nil))
                                    }
                                } label: {
                                    HStack { Image(systemName: "plus"); Text(k == .grow && store.activeGoals.isEmpty ? "先建一个目标" : "加\(k.title)"); Spacer() }
                                        .font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk).frame(height: 48)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(V4.pad)
            }
        }
    }
}

// MARK: 设置

struct SettingsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var askSample = false
    @State private var askErase = false
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var pending: AppData?
    @State private var pendingName = ""
    @State private var showBackups = false

    var body: some View {
        SheetFrame(title: "设置") {
            Form {
                Section {
                    DatePicker("起床", selection: minuteBinding(Binding(get: { store.data.awakeStart }, set: { store.setAwake($0, store.data.awakeEnd) })),
                               displayedComponents: .hourAndMinute)
                    DatePicker("睡觉", selection: minuteBinding(Binding(get: { store.data.awakeEnd }, set: { store.setAwake(store.data.awakeStart, max($0, store.data.awakeStart + 60)) })),
                               displayedComponents: .hourAndMinute)
                } header: { Text("清醒时间") } footer: { Text("空闲时间只在这段里算。") }.v4Row()
                Section {
                    Toggle("触觉反馈", isOn: Binding(get: { Haptics.isEnabled }, set: { Haptics.isEnabled = $0 }))
                    Toggle("操作音效", isOn: Binding(get: { Sounds.isEnabled }, set: { Sounds.isEnabled = $0 }))
                } header: { Text("反馈") } footer: { Text("音效只在完成勾选、专注结束、确认 AI 排期时响，跟随静音键，不打断其他音频。") }.v4Row()
                Section {
                    Button("正常的一周") { router.sheet = .template }
                    Button("长期方向") { router.sheet = .direction }
                }.v4Row()
                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("导出全部数据（JSON）", systemImage: "square.and.arrow.up") }
                    } else {
                        Button { exportURL = store.exportURL() } label: { Label("准备导出数据", systemImage: "square.and.arrow.up") }
                    }
                    Button { importing = true } label: { Label("从备份文件恢复", systemImage: "square.and.arrow.down") }
                    Button { showBackups = true } label: { Label("自动备份（最近 14 天）", systemImage: "clock.arrow.circlepath") }
                    Button("载入示例数据") { askSample = true }
                    Button("清空全部数据", role: .destructive) { askErase = true }
                } header: { Text("数据") } footer: {
                    Text("数据只存在这台手机上（\(store.data.tasks.count) 件事项、\(store.data.goals.count) 个目标、\(store.data.completions.count) 条完成记录）。每天自动备份到「文件」App → 我的 iPhone → 精进 → 备份；覆盖安装不会丢。删除 App 会连备份一起删，重要数据请导出到 iCloud 云盘或电脑。")
                }.v4Row()
                Section {
                    LabeledContent("版本", value: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                    LabeledContent("AI 排期", value: "还没接入")
                    LabeledContent("云同步", value: "还没接入")
                }.v4Row()
            }
            .confirmationDialog("载入示例会替换现在的全部安排、目标和事项。", isPresented: $askSample, titleVisibility: .visible) {
                Button("替换成示例", role: .destructive) {
                    store.snapshot("载入示例前")
                    store.loadSample()
                    router.say("已载入示例数据", store: store, undoable: false)
                    dismiss()
                }
            }
            .confirmationDialog("清空前会自动存一份备份，可在「自动备份」里恢复。确定清空全部数据？", isPresented: $askErase, titleVisibility: .visible) {
                Button("清空", role: .destructive) {
                    store.snapshot("清空前")
                    store.eraseAll()
                    router.say("已清空", store: store, undoable: false)
                    dismiss()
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
                    dismiss()
                }
                Button("取消", role: .cancel) { pending = nil }
            } message: {
                Text("\(pendingName)\n里面有 \(pending.map(AppStore.summary) ?? "")。\n现在的数据会先自动另存一份。")
            }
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

/// 自动备份列表
struct BackupList: View {
    var onPick: (URL) -> Void
    @Environment(AppStore.self) private var store
    var body: some View {
        SheetFrame(title: "自动备份") {
            List {
                let files = store.backups()
                if files.isEmpty { Text("还没有备份。改一次数据就会自动生成当天的备份。").foregroundStyle(V4.t2) }
                ForEach(files, id: \.self) { u in
                    Button { onPick(u) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(u.deletingPathExtension().lastPathComponent).foregroundStyle(V4.ink)
                            if let d = try? store.peekBackup(u) { Text(AppStore.summary(d)).font(V4Font.meta).foregroundStyle(V4.t2) }
                        }
                    }
                    .v4Row()
                }
            }
        }
    }
}
