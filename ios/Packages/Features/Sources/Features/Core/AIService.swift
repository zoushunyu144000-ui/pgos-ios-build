import AuthenticationServices
import CryptoKit
import Foundation
import Network
import Security
import UIKit

// MARK: 服务商

/// 能连的 AI 服务。两家都走 OpenAI 兼容的 chat/completions 接口。
enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case openrouter, deepseek
    var id: String { rawValue }
    var name: String {
        switch self {
        case .openrouter: "OpenRouter"
        case .deepseek: "DeepSeek"
        }
    }
    var endpoint: URL {
        switch self {
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .deepseek: URL(string: "https://api.deepseek.com/chat/completions")!
        }
    }
    var defaultModel: String {
        switch self {
        case .openrouter: "deepseek/deepseek-chat"
        case .deepseek: "deepseek-chat"
        }
    }
}

// MARK: 钥匙串（密钥只存在这台手机的钥匙串里，不进数据文件、不进备份、不写日志）

enum AIKeychain {
    private static let service = "app.pgos.ai"

    static func key(for p: AIProvider) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: p.rawValue, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func setKey(_ key: String, for p: AIProvider) -> Bool {
        removeKey(for: p)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: p.rawValue, kSecValueData as String: Data(key.utf8),
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func removeKey(for p: AIProvider) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: p.rawValue]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: 当前连接

/// 用哪家、哪个模型。选择存在 UserDefaults，密钥存在钥匙串。
@MainActor @Observable
final class AIAccount {
    static let shared = AIAccount()

    var provider: AIProvider {
        didSet { UserDefaults.standard.set(provider.rawValue, forKey: "ai.provider") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "ai.model.\(provider.rawValue)") }
    }
    /// 改过密钥后自增，界面据此刷新「已连接」
    private(set) var revision = 0

    private init() {
        let p = UserDefaults.standard.string(forKey: "ai.provider").flatMap(AIProvider.init(rawValue:)) ?? .openrouter
        provider = p
        model = UserDefaults.standard.string(forKey: "ai.model.\(p.rawValue)") ?? p.defaultModel
    }

    func select(_ p: AIProvider) {
        provider = p
        model = UserDefaults.standard.string(forKey: "ai.model.\(p.rawValue)") ?? p.defaultModel
    }

    var isConnected: Bool {
        _ = revision
        return AIKeychain.key(for: provider) != nil
    }

    func connected(_ p: AIProvider) -> Bool {
        _ = revision
        return AIKeychain.key(for: p) != nil
    }

    func save(key: String, for p: AIProvider) -> Bool {
        let ok = AIKeychain.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: p)
        if ok { provider = p; revision += 1 }
        return ok
    }

    func disconnect(_ p: AIProvider) {
        AIKeychain.removeKey(for: p)
        revision += 1
    }

    var client: AIClient? {
        guard let key = AIKeychain.key(for: provider) else { return nil }
        return AIClient(provider: provider, model: model.isEmpty ? provider.defaultModel : model, key: key)
    }
}

// MARK: 调用

enum AIError: LocalizedError, Equatable {
    case notConnected, badKey, noCredit, rateLimited, server(Int), badReply, network

    var errorDescription: String? {
        switch self {
        case .notConnected: "还没连接 AI，先到设置里连一个。"
        case .badKey: "密钥不对或已经失效，请到设置里重新连接。"
        case .noCredit: "AI 账户余额不够了，充值后再试。"
        case .rateLimited: "请求太频繁，等一会儿再试。"
        case .server(let c): "AI 服务暂时出错（\(c)），稍后再试。"
        case .badReply: "AI 的回答看不懂，换个说法再试一次。"
        case .network: "连不上 AI 服务，检查一下网络。"
        }
    }
}

struct AIClient: Sendable {
    let provider: AIProvider
    let model: String
    let key: String

    /// 发一轮对话，要求 AI 只回 JSON，并把 JSON 解析成字典。
    func json(system: String, user: String) async throws -> AIReply {
        var req = URLRequest(url: provider.endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if provider == .openrouter {
            req.setValue("精进", forHTTPHeaderField: "X-Title")
        }
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": system + "\n只用 JSON 回答，不要别的文字。"],
                         ["role": "user", "content": user]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw AIError.network }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: break
        case 401, 403: throw AIError.badKey
        case 402: throw AIError.noCredit
        case 429: throw AIError.rateLimited
        default: throw AIError.server(code)
        }
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = top["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String
        else { throw AIError.badReply }
        return AIReply(obj: try Self.parse(content))
    }

    /// 有的模型会包一层 ```json，取第一个 { 到最后一个 } 之间的内容
    static func parse(_ text: String) throws -> [String: Any] {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any]
        else { throw AIError.badReply }
        return obj
    }
}

/// AI 回的 JSON。只在拿到后读一次，不跨线程改动。
struct AIReply: @unchecked Sendable {
    let obj: [String: Any]
    subscript(_ key: String) -> Any? { obj[key] }
}

// MARK: OpenRouter 账号登录（OAuth + PKCE）

/// 用 OpenRouter 账号登录：网页里同意后，OpenRouter 发给这台手机一把只属于你的密钥。
/// 回跳地址用本机 localhost（OpenRouter 文档允许任意端口），本机小服务收到后再跳回 App。
@MainActor
final class OpenRouterLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var catcher: LoopbackCatcher?
    let verifier: String

    override init() {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        verifier = Data(bytes).base64URL
        super.init()
    }

    var challenge: String { Data(SHA256.hash(data: Data(verifier.utf8))).base64URL }

    func authURL(callback: String?) -> URL {
        var c = URLComponents(string: "https://openrouter.ai/auth")!
        var q = [URLQueryItem(name: "code_challenge", value: challenge),
                 URLQueryItem(name: "code_challenge_method", value: "S256"),
                 URLQueryItem(name: "key_label", value: "精进 App"),
                 URLQueryItem(name: "limit", value: "5")]
        if let callback { q.insert(URLQueryItem(name: "callback_url", value: callback), at: 0) }
        c.queryItems = q
        return c.url!
    }

    /// 走一遍登录，拿到授权码
    func run() async throws -> String {
        let catcher = LoopbackCatcher()
        self.catcher = catcher
        let port = try await catcher.start()
        defer { catcher.stop() }
        let url = authURL(callback: "http://localhost:\(port)/callback")
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: LoopbackCatcher.scheme) { url, error in
                if let url, let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value {
                    cont.resume(returning: code)
                } else {
                    cont.resume(throwing: error ?? AIError.badReply)
                }
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            session = s
            if !s.start() { cont.resume(throwing: AIError.network) }
        }
    }

    /// 用授权码换密钥
    func exchange(code: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/auth/keys")!, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines),
            "code_verifier": verifier, "code_challenge_method": "S256",
        ])
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw AIError.network }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw status == 403 ? AIError.badKey : AIError.server(status) }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let key = obj["key"] as? String, !key.isEmpty else { throw AIError.badReply }
        return key
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}

/// 只在本机回环地址上听一次：收到 /callback?code=… 后回一个跳转，把授权码带回 App
final class LoopbackCatcher: @unchecked Sendable {
    static let scheme = "pgos-auth"
    private let queue = DispatchQueue(label: "pgos.loopback")
    private var listener: NWListener?

    func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params)
        listener = l
        l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            let once = Once()
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.take() { cont.resume(returning: l.port?.rawValue ?? 0) }
                case .failed, .cancelled:
                    if once.take() { cont.resume(throwing: AIError.network) }
                default: break
                }
            }
            l.start(queue: queue)
        }
    }

    func stop() { listener?.cancel(); listener = nil }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // 第一行形如：GET /callback?code=xxx HTTP/1.1
            let path = request.split(separator: "\r\n").first?.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let query = URLComponents(string: "http://localhost" + path)?.query ?? ""
            let target = "\(Self.scheme)://callback?" + query
            let response = "HTTP/1.1 302 Found\r\nLocation: \(target)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
        }
    }
}

/// 只放行第一次（监听器状态回调可能来多次）
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
