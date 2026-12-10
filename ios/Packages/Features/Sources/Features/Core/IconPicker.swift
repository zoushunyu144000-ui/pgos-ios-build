import SwiftUI

struct IconPicker: View {
    let selected: String
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var category = "全部"

    private struct Item: Identifiable {
        let emoji: String
        let name: String
        var id: String { emoji }
        init(_ emoji: String, _ name: String) { self.emoji = emoji; self.name = name }
    }

    private let catalog: [(String, [Item])] = [
        ("学习", [Item("📖", "阅读 书籍 教育"), Item("📝", "学习 笔记 写作"), Item("🎤", "演讲 表达")]),
        ("创作", [Item("📷", "摄影 照片 电影"), Item("🎵", "音乐 声音"), Item("🌸", "艺术 绘画"), Item("✨", "灵感 收藏")]),
        ("工作", [Item("💼", "工作 项目"), Item("💻", "电脑 编程"), Item("📊", "分析 统计"), Item("🤖", "自动化"), Item("📅", "计划 日程"), Item("📥", "收集箱")]),
        ("生活", [Item("🚲", "运动 健康"), Item("📍", "地点 旅行"), Item("🥗", "餐饮 食物"), Item("🍵", "饮料 咖啡"), Item("🛒", "购物"), Item("🧹", "家务"), Item("🛏", "睡觉"), Item("🌙", "晚上")]),
        ("其他", [Item("🤝", "交办 人际 朋友"), Item("🙏", "关系 家庭"), Item("🎉", "兴趣 庆祝"), Item("💡", "点子 想法"), Item("🎯", "目标"), Item("⚡", "电费 重要")])
    ]

    var body: some View {
        SheetFrame(title: "选择图标") {
            ScrollView {
                VStack(alignment: .leading, spacing: V4.sectionSpacing) {
                    HStack(spacing: 10) {
                        Glyph(emoji: selected, tint: V4.brandSoft)
                        TextField("搜索图标", text: $query)
                            .accessibilityIdentifier("icons.search")
                    }
                    .padding(V4.cardInset).v4Card()
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(["全部"] + catalog.map { $0.0 }, id: \.self) { name in
                                Button { category = name } label: {
                                    Text(name).font(.caption.weight(.medium)).padding(.horizontal, 12)
                                        .frame(minHeight: V4.touchTarget)
                                        .background(category == name ? V4.brandSoft : V4.soft, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(category == name ? .isSelected : [])
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    if items.isEmpty { Text("没有找到图标").font(.subheadline).foregroundStyle(V4.t2) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 6)], spacing: 6) {
                        ForEach(items) { item in
                            Button {
                                choose(item.emoji)
                                dismiss()
                            } label: {
                                VStack(spacing: 4) {
                                    Glyph(emoji: item.emoji, tint: V4.brandSoft, size: 32)
                                    Text(item.name.split(separator: " ").first.map(String.init) ?? item.name)
                                        .font(.caption2).foregroundStyle(V4.ink)
                                }
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .background(item.emoji == selected ? V4.brandSoft : V4.card, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(item.name)
                            .accessibilityAddTraits(item.emoji == selected ? .isSelected : [])
                        }
                    }
                }
                .padding(V4.pad)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var items: [Item] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return catalog.filter { !search.isEmpty || category == "全部" || $0.0 == category }
            .flatMap { $0.1 }
            .filter { search.isEmpty || $0.name.localizedStandardContains(search) || $0.emoji == search }
    }
}
