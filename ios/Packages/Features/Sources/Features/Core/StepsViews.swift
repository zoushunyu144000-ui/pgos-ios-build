import SwiftUI

// Build 32：步骤。卡片上只多一个小进度「2/5」，点一下在卡片里展开，逐条打勾；全部打完这件就算完成。

/// 哪几张卡片的步骤是展开的（今天页、清单页共用）
@MainActor
@Observable
final class StepsUI {
    static let shared = StepsUI()
    var open: Set<String> = []

    func toggle(_ key: String) {
        Feel.haptic(.select)
        if open.contains(key) { open.remove(key) } else { open.insert(key) }
    }
}

/// 卡片标题下面那颗「☑ 2/5」
struct StepsPill: View {
    let done: Int
    let total: Int
    let open: Bool
    let action: () -> Void
    @Environment(\.swipeAllowsControlActivation) private var allowsControlActivation

    var body: some View {
        Button {
            if allowsControlActivation() { action() }
        } label: {
            HStack(spacing: 4) {
                StepsRing(value: total == 0 ? 0 : Double(done) / Double(total))
                Text("\(done)/\(total)").monospacedDigit().contentTransition(.numericText())
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(done == total ? V4.brandInk : V4.t2)
            .padding(.horizontal, 7).frame(height: 22)
            .background(done == total ? V4.brandSoft : V4.soft, in: Capsule())
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(Anim.quick, value: done)
        .accessibilityLabel("步骤 \(done)/\(total)，" + (open ? "已展开" : "已收起"))
        .accessibilityIdentifier("steps.pill")
    }
}

/// 一个小圆环，跟着打勾一点点走满
struct StepsRing: View {
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(V4.t3.opacity(0.35), lineWidth: 2)
            Circle().trim(from: 0, to: value).stroke(V4.brand, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 11, height: 11)
        .animation(Anim.smooth, value: value)
    }
}

/// 步骤清单：卡片里展开的、详情面板里的都是它
struct StepsChecklist: View {
    let occ: Occ
    /// 详情里可以直接加一步
    var allowAdd = false
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var newStep = ""
    @FocusState private var adding: Bool

    var body: some View {
        let steps = store.steps(of: occ)
        VStack(alignment: .leading, spacing: 0) {
            // Build 34：长按一步上下拖，换顺序
            ReorderableStack(items: steps, spacing: 0,
                             move: { id, target, after in
                                 withAnimation(Anim.smooth) { store.moveStep(id, relativeTo: target, after: after, of: occ) }
                                 Feel.haptic(.drop)
                             }) { s, _ in
                row(s, n: 0)
                    .background(V4.bg.opacity(0.001))
            }
            if allowAdd {
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.t3)
                        .frame(width: 24)
                    TextField(steps.isEmpty ? "拆成几步：先做什么" : "再加一步", text: $newStep)
                        .font(.system(size: 15)).focused($adding).submitLabel(.next)
                        .onSubmit {
                            guard !newStep.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                            withAnimation(Anim.smooth) { store.addStep(newStep, to: occ) }
                            Feel.play(.add)
                            newStep = ""
                            adding = true
                        }
                        .accessibilityIdentifier("steps.add")
                }
                .frame(minHeight: 40)
            }
        }
        .animation(Anim.smooth, value: steps)
    }

    private func row(_ s: Step, n: Int) -> some View {
        HStack(spacing: 10) {
            Button { toggle(s) } label: {
                Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(s.done ? V4.brand : V4.t3)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: s.done)
                    .frame(width: 24, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel((s.done ? "取消：" : "做完：") + s.title)
            .accessibilityIdentifier("step.check")
            Text(s.title).font(.system(size: 14.5))
                .foregroundStyle(s.done ? V4.t3 : V4.ink)
                .strikethrough(s.done, color: V4.t3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { toggle(s) }
            if !s.done && !store.isDone(occ.key) && (occ.kind == .task || occ.kind == .appt) {
                Menu {
                    Button { pullOut(s) } label: { Label("单独排进时间线，带闹钟", systemImage: "alarm") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(V4.t3)
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("这一步的操作")
            }
        }
        .frame(minHeight: 38)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func toggle(_ s: Step) {
        var all = false
        withAnimation(Anim.quick) { all = store.toggleStep(s.id, of: occ) }
        if s.done {
            Feel.haptic(.undo)
        } else {
            Feel.Player.shared.play("step")
            Feel.haptic(.add)
        }
        // 最后一步打完：这件事自动算完成
        if all && !store.isDone(occ.key) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                router.complete(occ, store: store)
            }
        }
    }

    private func pullOut(_ s: Step) {
        if let r = store.pullOutStep(s.id, of: occ) {
            let when = (r.day == Cal.key(store.now) ? "今天 " : Cal.md(Cal.date(r.day)) + " ") + Cal.hm(r.start)
            router.say("「\(s.title)」排到 \(when)，到点响闹钟，可撤销", store: store)
            Task { @MainActor in _ = await Reminders.shared.enableAlarms() }
        } else {
            router.say("这天剩下的时间没有 30 分钟的空，打开这件事手动排", store: store, undoable: false)
        }
    }
}

/// 编辑面板里的「步骤」一节：点一步改名字，长按上下拖换顺序，最后一行接着加
struct StepsEditorSection: View {
    @Binding var steps: [Step]?
    /// Build 35：流程（起床、睡前）用：换标题、换说明，编辑时不打勾
    var title = "步骤"
    var note: String? = nil
    var checkable = true
    @State private var newStep = ""
    @State private var editing: UUID?
    @FocusState private var adding: Bool
    @FocusState private var renaming: UUID?

    private var list: [Step] { steps ?? [] }

    var body: some View {
        Section {
            if !list.isEmpty {
                ReorderableStack(items: list, spacing: 0,
                                 canMove: { editing != $0.id },
                                 move: { id, target, after in
                                     withAnimation(Anim.smooth) { reorder(id, target, after) }
                                     Feel.haptic(.drop)
                                 }) { s, _ in
                    row(s)
                }
                .accessibilityIdentifier("editor.steps")
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(V4.brand)
                    .frame(width: 19)
                TextField(list.isEmpty ? "拆成几步：先做什么" : "再加一步", text: $newStep)
                    .focused($adding).submitLabel(.next)
                    .onSubmit(add)
                    .accessibilityIdentifier("editor.step.add")
            }
        } header: {
            Text(title)
        } footer: {
            Text(list.isEmpty ? (note ?? "复杂的事拆开写，按顺序一步步打勾，全部打完就算完成。") : "长按一步上下拖换顺序，点文字改名字。")
        }
    }

    private func binding(_ id: UUID) -> Binding<String> {
        Binding(get: { list.first { $0.id == id }?.title ?? "" },
                set: { v in
                    var a = list
                    if let i = a.firstIndex(where: { $0.id == id }) { a[i].title = String(v.prefix(40)) }
                    steps = a
                })
    }

    private func row(_ s: Step) -> some View {
        HStack(spacing: 10) {
            if !checkable {
                Circle().fill(V4.t3.opacity(0.5)).frame(width: 6, height: 6).frame(width: 24, height: 40)
            } else {
            Button {
                var a = list
                if let i = a.firstIndex(where: { $0.id == s.id }) { a[i].done.toggle() }
                steps = a
                Feel.haptic(s.done ? .undo : .add)
            } label: {
                Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19)).foregroundStyle(s.done ? V4.brand : V4.t3)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 24, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            }
            if editing == s.id {
                TextField("这一步", text: binding(s.id))
                    .focused($renaming, equals: s.id)
                    .submitLabel(.done)
                    .onSubmit { editing = nil }
                Button {
                    withAnimation(Anim.smooth) {
                        steps = list.filter { $0.id != s.id }.nilIfEmpty
                        editing = nil
                    }
                    Feel.haptic(.remove)
                } label: {
                    Image(systemName: "trash").font(.system(size: 14)).foregroundStyle(V4.warn)
                        .frame(width: 34, height: 34).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删掉这一步")
            } else {
                Text(s.title)
                    .foregroundStyle(s.done ? V4.t3 : V4.ink)
                    .strikethrough(s.done, color: V4.t3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editing = s.id
                        renaming = s.id
                    }
                Image(systemName: "line.3.horizontal").font(.system(size: 13)).foregroundStyle(V4.t3)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 40)
        .background(V4.card.opacity(0.001))
    }

    private func reorder(_ id: UUID, _ target: UUID, _ after: Bool) {
        var a = list
        guard let from = a.firstIndex(where: { $0.id == id }) else { return }
        let item = a.remove(at: from)
        guard let t = a.firstIndex(where: { $0.id == target }) else { return }
        a.insert(item, at: after ? t + 1 : t)
        steps = a
    }

    private func add() {
        let name = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        withAnimation(Anim.smooth) { steps = list + [Step(title: String(name.prefix(40)))] }
        Feel.play(.add)
        newStep = ""
        adding = true
    }
}

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
