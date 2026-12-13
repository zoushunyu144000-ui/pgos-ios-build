import AppIntents
import WidgetShared

// App 和小组件两边都编进这个文件：小组件上的按钮在小组件里跑，锁屏卡片上的按钮在 App 里跑。

/// 小组件上点圆圈：这件事做完了
struct CompleteItemIntent: AppIntent {
    static let title: LocalizedStringResource = "做完这件事"
    static let isDiscoverable = false

    @Parameter(title: "事项") var key: String
    @Parameter(title: "日期") var day: String

    init() {}

    init(key: String, day: String) {
        self.key = key
        self.day = day
    }

    func perform() async throws -> some IntentResult {
        SharedStore.complete(key: key, day: day)
        WidgetReload.all()
        return .result()
    }
}

/// 锁屏、灵动岛上点「完成」：结束计时，回到 App 时记上
struct FinishFocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "完成计时"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        SharedStore.appendPending(PendingAction(kind: .finishFocus, key: "", day: ""))
        if var s = SharedStore.read() {
            s.running = nil
            SharedStore.write(s)
        }
        FocusLive.endAll()
        WidgetReload.all()
        return .result()
    }
}
