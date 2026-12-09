import Foundation

/// 本地备份与恢复：
/// - 每次保存顺手写一份「当天备份」到 文稿/备份/（在「文件」App → 我的 iPhone → 精进 里能看到），保留最近 14 天
/// - 覆盖安装不会动这些文件；删除 App 会一起删，所以重要数据要另外导出到 iCloud 云盘或电脑
/// - 恢复前先把当前数据存一份「恢复前」备份，恢复本身也能再恢复回去
extension AppStore {
    static var backupDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("备份", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func autoBackup(_ bytes: Data) {
        guard !ephemeral, backupsEnabled else { return }
        let url = Self.backupDir.appendingPathComponent("精进备份-\(Cal.key(Date())).json")
        try? bytes.write(to: url, options: .atomic)
        let files = backups()
        if files.count > 14 { files.dropFirst(14).forEach { try? FileManager.default.removeItem(at: $0) } }
    }

    /// 备份文件，新的在前
    func backups() -> [URL] {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: Self.backupDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "json" }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
    }

    /// 读一个备份文件，先不写入，给用户看里面有什么
    func peekBackup(_ url: URL) throws -> AppData {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let decoded = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: url))
        return DataMigrator.migrate(decoded).data
    }

    static func summary(_ d: AppData) -> String {
        "\(d.goals.count) 个目标、\(d.blocks.count) 段正常周、\(d.tasks.count) 件事项、\(d.completions.count) 条完成记录"
    }

    /// 用备份替换现在的数据（替换前自动存一份「恢复前」备份）
    /// 整体替换（恢复 / 载入示例 / 清空）之前，先把当前数据另存一份
    func snapshot(_ tag: String) {
        guard !ephemeral, !data.isEmpty else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let cur = try? enc.encode(data) else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        try? cur.write(to: Self.backupDir.appendingPathComponent("\(tag)-\(f.string(from: Date())).json"), options: .atomic)
    }

    func restore(_ d: AppData) {
        snapshot("恢复前")
        var x = d
        x.changes.insert(ChangeSet(title: "从备份恢复", records: []), at: 0)
        replaceAll(x)
    }
}
