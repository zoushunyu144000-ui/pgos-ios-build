import SwiftUI

/// 「这一天」半屏：在计划页点某一天打开，和今天页用同一条时间线。可上拉成全屏。
struct DaySheet: View {
    var date: Date
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        SheetFrame(title: "\(Cal.md(date)) 周\(Cal.dayNames[Cal.weekday(date)])") {
            ScrollView {
                VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                    DayTimeline(date: date, primary: false)
                    Button {
                        let s = Cal.key(date) == Cal.key(store.now)
                            ? max(store.data.awakeStart, min(20 * 60, ((Cal.minute(store.now) + 59) / 60) * 60))
                            : min(23 * 60, store.data.awakeStart)
                        router.sheet = .appointment(Appointment(title: "", day: Cal.key(date), start: s, end: s + 60))
                    } label: {
                        Label("这一天加一件事", systemImage: "plus")
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(V4.brandInk)
                            .frame(maxWidth: .infinity, minHeight: V4.touchTarget)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("day.add")
                }
                .padding(.horizontal, V4.pad).padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
