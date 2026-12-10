import enum DesignSystem.Sounds
import SwiftUI

/// 专注计时：真实开始时间存在本地，App 被关掉后再打开接着计
struct FocusView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var askQuit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            V4.bg.ignoresSafeArea()
            if let f = store.data.focus {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let secs = store.focusElapsed(at: store.fixedNow == nil ? ctx.date : store.now)
                    let total = max(60, f.plannedMinutes * 60)
                    let p = min(1, Double(secs) / Double(total))
                    VStack(spacing: 0) {
                        HStack {
                            Button { router.showFocus = false } label: {
                                Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold)).foregroundStyle(V4.ink)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("收起")
                            Spacer()
                            Text(f.pausedAt == nil ? "专注中" : "已暂停").font(V4Font.cap).foregroundStyle(V4.t2)
                            Spacer()
                            Color.clear.frame(width: 44, height: 44)
                        }
                        .padding(.horizontal, 8)

                        // 照 Tiimo 专注页：标题和时段在上，圆环里只放大图标，大号计时在圆环下
                        Text(f.title).font(.system(size: 28, weight: .semibold)).foregroundStyle(V4.ink)
                            .multilineTextAlignment(.center).padding(.top, 8)
                        if let g = store.goal(f.goalID) {
                            Text(g.activeStage.map { "\(g.title) · \($0.title)" } ?? g.title).font(V4Font.meta).foregroundStyle(V4.t2).padding(.top, 4)
                        }
                        Spacer(minLength: 16)
                        ZStack {
                            Circle().fill(V4.brandSoft.opacity(0.55)).padding(13)
                            Circle().stroke(V4.brandSoft, lineWidth: V4.focusRingStroke)
                            Circle().trim(from: 0, to: p)
                                .stroke(V4.brand, style: StrokeStyle(lineWidth: V4.focusRingStroke, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(reduceMotion ? nil : .linear(duration: 1), value: p)
                            Glyph(emoji: f.emoji, tint: V4.card, size: 112)
                        }
                        .frame(width: V4.focusRing, height: V4.focusRing)
                        Text(clock(secs)).font(V4Font.num(48)).monospacedDigit().foregroundStyle(V4.ink)
                            .contentTransition(.numericText())
                            .padding(.top, 22)
                        Text(secs >= total ? "已到计划时间 · 超出 \(clock(secs - total))" : "计划 \(Cal.dur(f.plannedMinutes))")
                            .font(V4Font.meta).foregroundStyle(secs >= total ? V4.warn : V4.t2)
                        if let g = store.goal(f.goalID), !g.practiceRules.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(g.practiceRules, id: \.self) { r in
                                    HStack(spacing: 8) { Circle().fill(V4.brand).frame(width: 5, height: 5); Text(r) }
                                }
                            }
                            .font(.system(size: 14)).foregroundStyle(V4.ink)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(V4.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .modifier(ShadowMod(strong: false))
                            .padding(.horizontal, V4.pad).padding(.top, 16)
                        }
                        Spacer(minLength: 20)

                        HStack(spacing: 12) {
                            PillButton(title: f.pausedAt == nil ? "暂停" : "继续", kind: .secondary, symbol: f.pausedAt == nil ? "pause.fill" : "play.fill") { store.pauseFocus() }
                            PillButton(title: "+5 分钟", kind: .secondary) { store.extendFocus(5) }
                        }
                        PillButton(title: "完成", symbol: "checkmark") {
                            finish()
                        }
                        .padding(.top, 12)
                        Button("放弃这次计时") { askQuit = true }
                            .font(.system(size: 14)).foregroundStyle(V4.t2).padding(.top, 10)
                    }
                    .padding(.horizontal, V4.pad).padding(.bottom, 12)
                }
                .confirmationDialog("放弃这次计时？不会记成完成。", isPresented: $askQuit, titleVisibility: .visible) {
                    Button("放弃", role: .destructive) { store.cancelFocus(); router.showFocus = false }
                    Button("继续专注", role: .cancel) {}
                }
            }
        }
    }

    private func finish() {
        if let occurrence = store.finishFocus(countsForOutcome: false) {
            router.pendingFocusReview = occurrence
            Sounds.play(.finish)
        }
        router.showFocus = false
    }

    private func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// 普通任务与专注结束都使用同一个可选补记面板。
struct FinishSheet: View {
    let occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var actual = ""
    @State private var result = ""
    @State private var note = ""
    @State private var difficulty = ""
    @State private var nextStep = ""
    @State private var countsOutcome = false
    @State private var expanded = false
    @State private var initialized = false

    var body: some View {
        let existing = store.completion(occ.key)
        CompactSheet(expanded: expanded) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Glyph(emoji: occ.emoji, tint: store.palette(for: occ).tintColor())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(existing == nil ? "完成事项" : "完成记录").font(.title3.weight(.semibold))
                        Text(occ.title).font(.subheadline).foregroundStyle(V4.t2)
                    }
                    Spacer()
                    RoundButton(symbol: "xmark", label: "关闭") { dismiss() }
                }
                .accessibilityIdentifier("completion.header")

                if expanded {
                    TextField("实际耗时（分钟）", text: $actual).keyboardType(.numberPad)
                        .accessibilityIdentifier("completion.actual")
                    TextField("完成结果", text: $result, axis: .vertical)
                    TextField("一句话备注", text: $note, axis: .vertical)
                    TextField("遇到的困难", text: $difficulty, axis: .vertical)
                    TextField("下一步行动", text: $nextStep, axis: .vertical)
                } else {
                    Text("实际耗时 · " + (actualMinutes.map(Cal.dur) ?? "未记录"))
                        .font(.footnote).foregroundStyle(V4.t2)
                }
                Button(expanded ? "收起补记" : "补充记录") { expanded.toggle() }
                    .frame(minHeight: V4.touchTarget)
                    .accessibilityIdentifier("completion.expand")
                if store.asksOutcome(occ) || existing?.countsForOutcome == true {
                    Toggle("计入本周成果", isOn: $countsOutcome)
                        .font(.subheadline)
                }

                PillButton(title: existing == nil ? (expanded ? "完成并保存" : "直接完成") : "保存记录") {
                    saveRecord()
                }
                .disabled(!actual.isEmpty && actualMinutes == nil)
                .accessibilityIdentifier("completion.save")
                if existing != nil {
                    Button("撤销完成", role: .destructive) {
                        store.uncomplete(occ.key)
                        router.say("已取消完成，可撤销", store: store)
                        dismiss()
                    }
                    .font(.footnote).frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                }
            }
            .font(.body).foregroundStyle(V4.ink)
            .textFieldStyle(.roundedBorder)
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let existing {
                actual = existing.minutes.map(String.init) ?? ""
                result = existing.result ?? ""
                note = existing.note ?? ""
                difficulty = existing.difficulty ?? ""
                nextStep = existing.nextStep ?? ""
                countsOutcome = existing.countsForOutcome
            }
        }
    }

    private var actualMinutes: Int? {
        guard let value = Int(actual), (0...1440).contains(value) else { return nil }
        return value
    }

    private func saveRecord() {
        if var existing = store.completion(occ.key) {
            existing.minutes = actualMinutes
            existing.result = cleaned(result)
            existing.note = cleaned(note)
            existing.difficulty = cleaned(difficulty)
            existing.nextStep = cleaned(nextStep)
            existing.countsForOutcome = countsOutcome
            store.saveCompletion(existing)
        } else {
            store.complete(occ, minutes: actualMinutes, countsForOutcome: countsOutcome,
                           note: cleaned(note), difficulty: cleaned(difficulty), nextStep: cleaned(nextStep),
                           result: cleaned(result))
            guard store.isDone(occ.key) else { dismiss(); return }
            Sounds.play(.done)
        }
        router.say("完成记录已保存，可撤销", store: store)
        dismiss()
    }

    private func cleaned(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
