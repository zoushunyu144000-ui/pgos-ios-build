import SwiftUI
import WidgetKit

@main
struct PGWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextWidget()
        WeekWidget()
        FocusLiveActivity()
    }
}
