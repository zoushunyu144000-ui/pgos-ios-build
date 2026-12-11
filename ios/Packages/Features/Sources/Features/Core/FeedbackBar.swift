import SwiftUI

/// 打勾完成后底部浮出的一条：不打断，不点就自己收起。
/// 一点表情就记下感受；「写一句」展开输入框，回车保存；目标练习可以改「算不算本周成果」。
struct FeedbackBar: View {
    let msg: FeedbackMsg
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @State private var writing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var tick = 0


    private var record: Completion? { store.completion(msg.key) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(V4.brand)
                Text("已完成「\(msg.title)」").font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer(minLength: 4)
                Button("撤销") {
                    store.undo(msg.undo)
                    router.feedback = nil
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color(uiColor: UIColor(v4: 0xB9AAFF)))
                .frame(minWidth: V4.touchTarget, minHeight: 32)
                .accessibilityIdentifier("feedback.undo")
            }
            if writing {
                HStack(spacing: 8) {
                    TextField("写一句，回车保存", text: $text)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .padding(.horizontal, 12).frame(minHeight: 36)
                        .background(V4.bg.opacity(0.14), in: Capsule())
                        .accessibilityIdentifier("feedback.note")
                    Button("保存", action: save)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 36)
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(Feeling.all) { f in
                        let on = record?.feeling == f.value
                        Button {
                            store.setFeedback(msg.key, feeling: f.value)
                        } label: {
                            Text(f.emoji).font(.system(size: 20))
                                .frame(width: 38, height: 34)
                                .background(on ? V4.bg.opacity(0.22) : .clear, in: Capsule())
                        }
                        .accessibilityLabel(f.label)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("feedback.feeling.\(f.value)")
                    }
                    Spacer(minLength: 4)
                    if msg.asksOutcome {
                        let counts = record?.countsForOutcome ?? false
                        Button {
                            store.setFeedback(msg.key, counts: !counts)
                        } label: {
                            Label(counts ? "算进成果" : "不算成果", systemImage: counts ? "checkmark" : "minus")
                                .font(.footnote.weight(.medium))
                        }
                        .frame(minHeight: 34)
                        .accessibilityIdentifier("feedback.outcome")
                    }
                    Button {
                        text = record?.note ?? ""
                        writing = true
                        focused = true
                    } label: {
                        Label("写一句", systemImage: "square.and.pencil").font(.footnote.weight(.medium))
                    }
                    .frame(minHeight: 34)
                    .accessibilityIdentifier("feedback.write")
                }
            }
        }
        .foregroundStyle(V4.bg)
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(V4.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: [writing ? 1 : 0, tick]) {
            // 没在写的时候，6 秒后自己收起
            guard !writing else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            if router.feedback?.id == msg.id && !writing { router.feedback = nil }
        }
        .onChange(of: record?.feeling) { _, _ in restartTimer() }
    }

    /// 点了表情就重新计时，免得刚点完就收起
    private func restartTimer() { tick += 1 }

    private func save() {
        store.setFeedback(msg.key, note: text.trimmingCharacters(in: .whitespacesAndNewlines))
        writing = false
        focused = false
        router.feedback = nil
    }
}

/// 完成后的三档感受
struct Feeling: Identifiable, Hashable {
    let value: Int
    let emoji: String
    let label: String
    var id: Int { value }

    static let all = [
        Feeling(value: 1, emoji: "😣", label: "有点吃力"),
        Feeling(value: 2, emoji: "🙂", label: "还行"),
        Feeling(value: 3, emoji: "😄", label: "很顺利"),
    ]
}
