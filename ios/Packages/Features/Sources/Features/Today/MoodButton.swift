import SwiftUI

/// 日期旁边的心情：没点过是一个淡淡的笑脸，点开选 5 个表情之一，可写一句。每天一次，可以改；不提醒、不算连续天数。
struct MoodButton: View {
    var day: String
    @Environment(AppStore.self) private var store
    @State private var open = false
    @State private var note = ""
    @State private var bump = false

    var body: some View {
        let m = store.mood(day)
        Button { note = m?.note ?? ""; open = true } label: {
            Group {
                if let m {
                    Text(m.face).font(.system(size: 17))
                } else {
                    Image(systemName: "face.smiling").font(.system(size: 15, weight: .regular)).foregroundStyle(V4.t3)
                }
            }
            .scaleEffect(bump ? 1.25 : 1)
            .frame(width: 30, height: 30)
            .background(m == nil ? V4.soft : Color.clear, in: Circle())
            .frame(minWidth: V4.touchTarget, minHeight: V4.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.map { "今天心情：" + DayMood.names[$0.score - 1] + "，点按修改" } ?? "记一下今天的心情")
        .accessibilityIdentifier("today.mood")
        .popover(isPresented: $open, arrowEdge: .top) {
            picker.presentationCompactAdaptation(.popover)
        }
    }

    private var picker: some View {
        let m = store.mood(day)
        return VStack(alignment: .leading, spacing: 10) {
            Text("今天感觉怎样？").font(.system(size: 14, weight: .semibold)).foregroundStyle(V4.ink)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { score in
                    let on = m?.score == score
                    Button {
                        store.setMood(day, score: on ? nil : score)
                        Feel.tick()
                        withAnimation(Anim.soft) { bump = true }
                        withAnimation(Anim.soft.delay(0.18)) { bump = false }
                    } label: {
                        VStack(spacing: 3) {
                            Text(DayMood.faces[score - 1]).font(.system(size: 26))
                                .scaleEffect(on ? 1.12 : 1)
                            Text(DayMood.names[score - 1]).font(.system(size: 10.5)).foregroundStyle(on ? V4.brandInk : V4.t2)
                        }
                        .frame(width: 50, height: 58)
                        .background(on ? V4.brandSoft : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(DayMood.names[score - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("mood.\(score)")
                }
            }
            .animation(Anim.quick, value: m?.score)
            if m != nil {
                TextField("想说一句也行（可不写）", text: $note)
                    .font(.system(size: 14))
                    .submitLabel(.done)
                    .onSubmit { store.setMoodNote(day, note); open = false }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(V4.soft, in: Capsule())
                    .accessibilityIdentifier("mood.note")
            }
        }
        .padding(14)
        .frame(width: 290)
        .onDisappear { if store.mood(day) != nil, note != (store.mood(day)?.note ?? "") { store.setMoodNote(day, note) } }
    }
}
