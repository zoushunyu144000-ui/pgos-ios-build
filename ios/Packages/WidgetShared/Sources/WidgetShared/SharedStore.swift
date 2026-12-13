import Foundation

/// App 和小组件交换数据的地方（App Group 共享文件夹）。
/// 用免费 Apple ID 侧载时，这个共享文件夹可能拿不到：那时 container 是 nil，小组件只会显示「打开精进」。
public enum SharedStore {
    public static let groupID = "group.com.logos.pgos.app"

    public static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    private static func url(_ name: String) -> URL? { container?.appendingPathComponent(name) }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    // MARK: 今天的数据

    @discardableResult
    public static func write(_ s: WidgetSnapshot) -> Bool {
        guard let u = url("widget-snapshot.json"), let d = try? encoder.encode(s) else { return false }
        return (try? d.write(to: u, options: .atomic)) != nil
    }

    public static func read() -> WidgetSnapshot? {
        guard let u = url("widget-snapshot.json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: d)
    }

    // MARK: 小组件上点的操作

    public static func appendPending(_ a: PendingAction) {
        guard let u = url("widget-actions.json") else { return }
        var list = (try? Data(contentsOf: u)).flatMap { try? decoder.decode([PendingAction].self, from: $0) } ?? []
        list.append(a)
        if let d = try? encoder.encode(list) { try? d.write(to: u, options: .atomic) }
    }

    /// 取出并清空
    public static func takePending() -> [PendingAction] {
        guard let u = url("widget-actions.json"), let d = try? Data(contentsOf: u) else { return [] }
        let list = (try? decoder.decode([PendingAction].self, from: d)) ?? []
        try? FileManager.default.removeItem(at: u)
        return list
    }

    /// 小组件上打勾：先把这一份数据改成做完（马上看得到），再记下来等 App 照做
    public static func complete(key: String, day: String) {
        if var s = read() {
            for i in s.items.indices where s.items[i].key == key { s.items[i].done = true }
            for i in s.todo.indices where s.todo[i].key == key { s.todo[i].done = true }
            write(s)
        }
        appendPending(PendingAction(kind: .done, key: key, day: day))
    }

    // MARK: 自检

    /// 小组件每次读数据时记一下时间，设置里能看到「小组件上次读到数据」
    public static func markWidgetRead(_ at: Date = Date()) {
        guard let u = url("widget-seen.json"), let d = try? encoder.encode(at) else { return }
        try? d.write(to: u, options: .atomic)
    }

    public static func widgetLastRead() -> Date? {
        guard let u = url("widget-seen.json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? decoder.decode(Date.self, from: d)
    }

    /// 共享文件夹能不能写、写了能不能读回来
    public static func selfTest() -> Bool {
        guard let u = url("probe.txt") else { return false }
        let token = UUID().uuidString
        guard (try? Data(token.utf8).write(to: u, options: .atomic)) != nil,
              let back = try? String(contentsOf: u, encoding: .utf8) else { return false }
        return back == token
    }
}
