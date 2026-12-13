import ActivityKit
import SwiftUI
import WidgetKit
import WidgetShared

/// 计时时锁屏和灵动岛上的卡片：做什么、计了多久、离计划结束还有多少，可以直接点完成
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { ctx in
            FocusLockView(a: ctx.attributes, s: ctx.state)
                .padding(16)
                .activityBackgroundTint(Color(uiColor: .systemBackground).opacity(0.86))
                .activitySystemActionForegroundColor(WS.brand)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(ctx.attributes.emoji).font(.system(size: 28)).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusClock(s: ctx.state).font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(WS.brand).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(ctx.attributes.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        FocusBar(s: ctx.state)
                        FinishButton()
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Text(ctx.attributes.emoji)
            } compactTrailing: {
                FocusClock(s: ctx.state).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WS.brand).frame(maxWidth: 52)
            } minimal: {
                Text(ctx.attributes.emoji)
            }
            .keylineTint(WS.brand)
            .widgetURL(URL(string: "pgos://today"))
        }
    }
}

/// 计了多久（暂停时停住不走）
struct FocusClock: View {
    var s: FocusActivityAttributes.ContentState
    var body: some View {
        if let p = s.pausedSeconds {
            Text(String(format: "%d:%02d", p / 60, p % 60)).monospacedDigit()
        } else {
            Text(timerInterval: s.effectiveStart...Date.distantFuture, countsDown: false).monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 离计划结束的进度条
struct FocusBar: View {
    var s: FocusActivityAttributes.ContentState
    var body: some View {
        if s.pausedSeconds == nil, s.plannedEnd > s.effectiveStart, s.plannedEnd > Date() {
            ProgressView(timerInterval: s.effectiveStart...s.plannedEnd, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(WS.brand)
        } else {
            ProgressView(value: 1).tint(WS.brand.opacity(s.pausedSeconds == nil ? 1 : 0.4))
        }
    }
}

struct FinishButton: View {
    var body: some View {
        Button(intent: FinishFocusIntent()) {
            Text("完成").font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(WS.brand, in: Capsule())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

struct FocusLockView: View {
    var a: FocusActivityAttributes
    var s: FocusActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(a.emoji).font(.system(size: 26))
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.pausedSeconds == nil ? "计时中" : "已暂停")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(WS.brandInk)
                    Text(a.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                }
                Spacer()
                FocusClock(s: s).font(.system(size: 26, weight: .semibold)).frame(maxWidth: 110, alignment: .trailing)
            }
            HStack(spacing: 12) {
                FocusBar(s: s)
                Text("到 " + WTime.hm(WTime.minute(s.plannedEnd))).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                FinishButton()
            }
        }
    }
}
