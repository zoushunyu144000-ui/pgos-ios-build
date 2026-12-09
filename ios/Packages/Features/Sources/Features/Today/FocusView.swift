import enum DesignSystem.Sounds
import SwiftUI

/// 专注计时：真实开始时间存在本地，App 被关掉后再打开接着计
struct FocusView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var askOutcome = false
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
                            if let g = store.goal(f.goalID), (g.activeStage?.weeklyTarget ?? 0) > 0 { askOutcome = true } else { finish(false) }
                        }
                        .padding(.top, 12)
                        Button("放弃这次计时") { askQuit = true }
                            .font(.system(size: 14)).foregroundStyle(V4.t2).padding(.top, 10)
                    }
                    .padding(.horizontal, V4.pad).padding(.bottom, 12)
                }
                .confirmationDialog(outcomeQuestion(f), isPresented: $askOutcome, titleVisibility: .visible) {
                    Button("算一次本周成果") { finish(true) }
                    Button("只记完成，不算成果") { finish(false) }
                    Button("再等等", role: .cancel) {}
                }
                .confirmationDialog("放弃这次计时？不会记成完成。", isPresented: $askQuit, titleVisibility: .visible) {
                    Button("放弃", role: .destructive) { store.cancelFocus(); router.showFocus = false }
                    Button("继续专注", role: .cancel) {}
                }
            }
        }
        .sensoryFeedback(.success, trigger: store.data.focus == nil)
    }

    private func outcomeQuestion(_ f: RunningFocus) -> String {
        guard let g = store.goal(f.goalID), let s = g.activeStage else { return "完成了" }
        return "这次算不算本周成果「\(s.weeklyOutcome)」？本周已 \(store.outcomeCount(goal: g))/\(s.weeklyTarget)"
    }

    private func finish(_ counts: Bool) {
        let title = store.data.focus?.title ?? ""
        store.finishFocus(countsForOutcome: counts)
        Sounds.play(.finish)
        router.showFocus = false
        router.say("完成了「\(title)」，时间已记下", store: store)
    }

    private func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// 打勾完成目标时间时：问一次算不算本周成果（每日完成 ≠ 本周成果 ≠ 阶段验收）
struct FinishSheet: View {
    var occ: Occ
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: Int
    @State private var hasActual = false
    @State private var note = ""
    @State private var difficulty = ""
    @State private var nextStep = ""
    @State private var countsOutcome = false
    @State private var showDetails = false

    init(occ: Occ) {
        self.occ = occ
        _minutes = State(initialValue: occ.minutes)
        _hasActual = State(initialValue: false)
        _note = State(initialValue: "")
        _difficulty = State(initialValue: "")
        _nextStep = State(initialValue: "")
    }

    var body: some View {
        let g = store.goal(occ.goalID)
        let s = g?.activeStage
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Glyph(emoji: occ.emoji, tint: store.palette(for: occ).tintColor(), size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("完成「\(occ.title)」").font(V4Font.sheetTitle).foregroundStyle(V4.ink)
                    Text("\(Cal.hm(occ.start))–\(Cal.hm(occ.end))").font(V4Font.meta).foregroundStyle(V4.t2)
                }
            }
            DisclosureGroup(isExpanded: $showDetails) {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("记录实际时长", isOn: $hasActual)
                    if hasActual {
                        Stepper(value: $minutes, in: 5...600, step: 5) {
                            Text("实际用了 \(Cal.dur(minutes))").font(V4Font.body).foregroundStyle(V4.ink)
                        }
                    }
                    TextField("结果或一句话备注（可不填）", text: $note, axis: .vertical)
                    TextField("遇到什么困难（可不填）", text: $difficulty, axis: .vertical)
                    TextField("下一步 / 需要跟进（可不填）", text: $nextStep, axis: .vertical)
                }
                .padding(.top, 8)
            } label: {
                Text("补充实际时长、备注与下一步").font(V4Font.body).foregroundStyle(V4.ink)
                    .frame(minHeight: V4.touchTarget)
            }
            if let g, let s {
                Toggle(isOn: $countsOutcome) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("算一次本周成果").font(V4Font.body).foregroundStyle(V4.ink)
                        Text("\(s.weeklyOutcome) · 已 \(store.outcomeCount(goal: g))/\(s.weeklyTarget)")
                            .font(V4Font.meta).foregroundStyle(V4.t2)
                    }
                }
            }
            PillButton(title: store.completion(occ.key) == nil ? "完成并保存" : "保存记录") { done(countsOutcome) }
                .frame(maxWidth: .infinity)
            if store.completion(occ.key) == nil {
                Button("跳过记录，直接完成") { skip() }
                    .font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(V4.pad)
        .presentationDetents([.fraction(0.42), .large])
        .presentationBackground(V4.sheet)
        .onAppear { loadExisting() }
    }

    private func done(_ counts: Bool) {
        let cleanNote = optional(note), cleanDifficulty = optional(difficulty), cleanNext = optional(nextStep)
        if var existing = store.completion(occ.key) {
            existing.minutes = hasActual ? minutes : nil
            existing.note = cleanNote
            existing.difficulty = cleanDifficulty
            existing.nextStep = cleanNext
            existing.countsForOutcome = counts
            store.saveCompletion(existing)
        } else {
            store.complete(occ, minutes: hasActual ? minutes : nil, countsForOutcome: counts,
                           note: cleanNote, difficulty: cleanDifficulty, nextStep: cleanNext)
        }
        router.say(counts ? "完成，记了一次本周成果，可撤销" : "完成记录已保存，可撤销", store: store)
        dismiss()
    }

    private func skip() {
        store.complete(occ, minutes: nil, countsForOutcome: false)
        router.say("已完成，实际时长未记录；可稍后补充", store: store)
        dismiss()
    }

    private func loadExisting() {
        if let completion = store.completion(occ.key) {
            hasActual = completion.minutes != nil
            minutes = completion.minutes ?? occ.minutes
            note = completion.note ?? ""
            difficulty = completion.difficulty ?? ""
            nextStep = completion.nextStep ?? ""
            countsOutcome = completion.countsForOutcome
        } else if let seconds = store.data.entries.filter({ $0.key == occ.key }).map(\.seconds).max() {
            hasActual = true
            minutes = max(1, Int((Double(seconds) / 60).rounded()))
        }
    }

    private func optional(_ value: String) -> String? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}
