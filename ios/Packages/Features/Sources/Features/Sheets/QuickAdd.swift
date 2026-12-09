import SwiftUI

/// 在周视图/单日视图的空白处点一下，得到的「日期 + 起点分钟」
struct QuickSlot: Hashable, Sendable {
    var day: String
    var start: Int
}

/// 时间 ⇄ 坐标换算与冲突判断（纯函数，便于测试）
enum SlotMath {
    static let snap = 15

    /// 点击位置（距时间轴顶部的 y）→ 当天第几分钟，吸附到 15 分钟，并限制在 [first, 23:45]
    static func minute(forY y: CGFloat, hourHeight: CGFloat, firstHour: Int) -> Int {
        let raw = Double(y / hourHeight) * 60 + Double(firstHour * 60)
        let snapped = Int((raw / Double(snap)).rounded(.down)) * snap
        return max(firstHour * 60, min(23 * 60 + 45, snapped))
    }

    /// 点击位置（距列区域左侧的 x）→ 第几列 0…6；落在空隙或区域外返回 nil
    static func column(forX x: CGFloat, columnWidth: CGFloat, spacing: CGFloat) -> Int? {
        guard x >= 0, columnWidth > 0 else { return nil }
        let stride = columnWidth + spacing
        let i = Int(x / stride)
        guard i >= 0, i < 7 else { return nil }
        return x - CGFloat(i) * stride <= columnWidth ? i : nil
    }

    /// 与 [start, end) 重叠的已有安排
    static func overlaps(_ items: [Occ], start: Int, end: Int) -> [Occ] {
        items.filter { $0.start < end && $0.end > start }
    }

    /// 长按拖动：整块按手指竖向位移平移，吸附 15 分钟，不出 firstHour…24:00
    static func moved(start: Int, end: Int, deltaY: CGFloat, hourHeight: CGFloat, firstHour: Int) -> (Int, Int) {
        let len = end - start
        let raw = start + Int((deltaY / hourHeight * 60).rounded())
        let snapped = Int((Double(raw) / Double(snap)).rounded()) * snap
        let s = min(max(snapped, firstHour * 60), 24 * 60 - len)
        return (s, s + len)
    }

    /// 拖下沿改时长：最短 15 分钟，不过 24:00
    static func resized(start: Int, end: Int, deltaY: CGFloat, hourHeight: CGFloat) -> (Int, Int) {
        let raw = end + Int((deltaY / hourHeight * 60).rounded())
        let snapped = Int((Double(raw) / Double(snap)).rounded()) * snap
        return (start, min(max(snapped, start + snap), 24 * 60))
    }
}

/// 轻量新增：点空白后弹出，日期和时间已带好，填名字、选时长就能存
struct QuickAddSheet: View {
    var slot: QuickSlot
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start: Int
    @State private var minutes = 30
    @State private var asTask = false
    @FocusState private var focused: Bool
    private let durations = [15, 30, 45, 60, 90, 120]

    init(slot: QuickSlot) {
        self.slot = slot
        _start = State(initialValue: slot.start)
    }

    private var date: Date { Cal.date(slot.day) }
    private var end: Int { min(24 * 60, start + minutes) }
    private var clashes: [Occ] { SlotMath.overlaps(store.day(date).items, start: start, end: end) }
    private var hardClashes: [Occ] { clashes.filter { $0.kind == .fixed || $0.kind == .appt } }
    private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty && end > start }

    var body: some View {
        SheetFrame(title: "\(Cal.md(date)) 周\(Cal.dayNames[Cal.weekday(date)])", trailing: (hardClashes.isEmpty ? "保存" : "仍然保存", save, canSave)) {
            Form {
                Section {
                    TextField("做什么", text: $title)
                        .font(.system(size: 17))
                        .focused($focused)
                        .submitLabel(.done)
                        .accessibilityIdentifier("quickadd.title")
                    Picker("类别", selection: $asTask) {
                        Text("约定").tag(false)
                        Text("事项").tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(asTask ? "事项会排进这一天这个时段，也出现在清单里。" : "约定只放在这一天，不改正常周。")
                }.v4Row()
                Section {
                    Stepper(value: $start, in: 0...(23 * 60 + 45), step: SlotMath.snap) {
                        HStack {
                            Text("开始")
                            Spacer()
                            Text(Cal.hm(start)).monospacedDigit().foregroundStyle(V4.ink)
                        }
                    }
                    .accessibilityIdentifier("quickadd.start")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(durations, id: \.self) { d in
                                Button { minutes = d } label: {
                                    Text(Cal.dur(d)).font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(minutes == d ? Color.white : V4.ink)
                                        .padding(.horizontal, 12).frame(height: 34)
                                        .background(minutes == d ? V4.brand : V4.soft, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("quickadd.dur.\(d)")
                            }
                        }
                    }
                    HStack {
                        Text("到")
                        Spacer()
                        Text(Cal.hm(end)).monospacedDigit().foregroundStyle(V4.t2)
                    }
                }.v4Row()
                if !clashes.isEmpty {
                    Section {
                        ForEach(clashes) { o in
                            HStack(spacing: 8) {
                                Circle().fill(V4.warnDot).frame(width: 7, height: 7)
                                Text("和「\(o.title)」\(Cal.hm(o.start))–\(Cal.hm(o.end)) 重叠")
                                    .font(V4Font.meta).foregroundStyle(V4.warn)
                            }
                        }
                    } footer: {
                        Text(hardClashes.isEmpty ? "只和生活或目标时间重叠，会占掉重叠的那一段。" : "不会覆盖原来的安排，两个都保留，重叠处在计划页标出来。")
                    }.v4Row()
                    .accessibilityIdentifier("quickadd.conflict")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, end > start else { return }
        if asTask {
            var t = TaskItem(title: name)
            t.list = .next
            t.day = slot.day; t.start = start; t.end = end
            t.estimate = end - start
            store.saveTask(t, title: "新事项：\(name)")
        } else {
            store.saveAppointment(Appointment(title: name, day: slot.day, start: start, end: end))
        }
        router.say(clashes.isEmpty ? "已加到 \(Cal.md(date)) \(Cal.hm(start))" : "已加上，\(clashes.count) 处重叠，在计划页看", store: store)
        dismiss()
    }
}
