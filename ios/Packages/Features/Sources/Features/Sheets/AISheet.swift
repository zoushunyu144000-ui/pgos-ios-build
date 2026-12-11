import SwiftUI

/// AI 页：一整页对话（第四版）。没连 AI 时页面里有「去连接」；最近的修改在右上角。
struct AISheet: View {
    var embedded = false
    var body: some View {
        AIChatView()
            .presentationDragIndicator(embedded ? .hidden : .visible)
    }
}
