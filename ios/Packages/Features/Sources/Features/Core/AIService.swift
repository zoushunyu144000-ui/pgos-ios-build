import AuthenticationServices
import CryptoKit
import Foundation
import Network
import Security
import UIKit

// MARK: 服务商

/// 能连的 AI 服务。
/// - ChatGPT：用 OpenAI 官方给开源 / 个人项目的「用 ChatGPT 登录」，花的是你 ChatGPT 套餐的额度。
/// - OpenRouter：账号登录换一把你自己的密钥。
/// - DeepSeek、Grok（xAI）：填各自控制台的密钥。
enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case chatgpt, openrouter, deepseek, xai
    var id: String { rawValue }
    var name: String {
        switch self {
        case .chatgpt: "ChatGPT"
        case .openrouter: "OpenRouter"
        case .deepseek: "DeepSeek"
        case .xai: "Grok"
        }
    }
    var endpoint: URL {
        switch self {
        case .chatgpt: URL(string: "https://api.openai.com/v1/responses")!
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .deepseek: URL(string: "https://api.deepseek.com/chat/completions")!
        case .xai: URL(string: "https://api.x.ai/v1/chat/completions")!
        }
    }
    /// ChatGPT 的模型要看账号能用哪些，登录后从列表里取
    var defaultModel: String {
        switch self {
        case .chatgpt: ""
        case .openrouter: "deepseek/deepseek-chat"
        case .deepseek: "deepseek-chat"
        case .xai: "grok-4.7"
        }
    }
}

// MARK: 钥匙串（密钥和登录凭证只存在这台手机的钥匙串里，不进数据文件、不进备份、不写日志）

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

/// ChatGPT 登录后保存的凭证（整条以 JSON 存进钥匙串）
struct ChatGPTCredential: Codable, Sendable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var idToken: String
    var expiresAt: Date
    var scopes: String
    var email: String?
}

// MARK: 当前连接

/// 用哪家、哪个模型。选择存在 UserDefaults，密钥和凭证存在钥匙串。
@MainActor @Observable
final class AIAccount {
    static let shared = AIAccount()

    var provider: AIProvider {
        didSet { UserDefaults.standard.set(provider.rawValue, forKey: "ai.provider") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "ai.model.\(provider.rawValue)") }
    }
    /// ChatGPT 账号能用的模型（登录后读一次）
    var chatgptModels: [AIModelOption] = []
    /// 改过密钥后自增，界面据此刷新「已连接」
    private(set) var revision = 0
    private var refreshing: Task<ChatGPTCredential, Error>?

    private init() {
        let p = UserDefaults.standard.string(forKey: "ai.provider").flatMap(AIProvider.init(rawValue:)) ?? .chatgpt
        provider = p
        model = UserDefaults.standard.string(forKey: "ai.model.\(p.rawValue)") ?? p.defaultModel
    }

    func select(_ p: AIProvider) {
        provider = p
        model = UserDefaults.standard.string(forKey: "ai.model.\(p.rawValue)") ?? p.defaultModel
    }

    var isConnected: Bool { connected(provider) }

    func connected(_ p: AIProvider) -> Bool {
        _ = revision
        return AIKeychain.key(for: p) != nil
    }

    func save(key: String, for p: AIProvider) -> Bool {
        let ok = AIKeychain.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: p)
        if ok { select(p); revision += 1 }
        return ok
    }

    func disconnect(_ p: AIProvider) {
        AIKeychain.removeKey(for: p)
        if p == .chatgpt { chatgptModels = [] }
        keyModels[p] = nil
        modelsError[p] = nil
        revision += 1
    }

    // ChatGPT 凭证
    var chatgpt: ChatGPTCredential? {
        _ = revision
        return AIKeychain.key(for: .chatgpt).flatMap { try? JSONDecoder().decode(ChatGPTCredential.self, from: Data($0.utf8)) }
    }

    func save(_ c: ChatGPTCredential) -> Bool {
        guard let d = try? JSONEncoder().encode(c), let s = String(data: d, encoding: .utf8) else { return false }
        let ok = AIKeychain.setKey(s, for: .chatgpt)
        if ok { revision += 1 }
        return ok
    }

    /// 准备好一次调用要用的凭证。ChatGPT 的通行证一小时过期，快过期时先换新的。
    func makeClient() async throws -> AIClient {
        let m = model.isEmpty ? provider.defaultModel : model
        switch provider {
        case .chatgpt:
            guard var c = chatgpt else { throw AIError.notConnected }
            if c.expiresAt.timeIntervalSinceNow < 300 { c = try await refreshChatGPT(c) }
            var slug = m
            if slug.isEmpty {
                await loadChatGPTModels()
                slug = chatgptModels.first?.slug ?? ""
                if !slug.isEmpty { model = slug }
            }
            guard !slug.isEmpty else { throw AIError.noModel }
            return AIClient(provider: .chatgpt, model: slug, key: c.accessToken)
        default:
            guard let key = AIKeychain.key(for: provider) else { throw AIError.notConnected }
            return AIClient(provider: provider, model: m, key: key)
        }
    }

    private func refreshChatGPT(_ c: ChatGPTCredential) async throws -> ChatGPTCredential {
        if let refreshing { return try await refreshing.value }
        let task = Task { try await ChatGPTLogin.refresh(c) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let n = try await task.value
            _ = save(n)
            return n
        } catch AIError.badKey {
            disconnect(.chatgpt)
            throw AIError.loginExpired
        }
    }

    /// 用密钥的几家：密钥能用的模型（填好密钥后自动读）
    var keyModels: [AIProvider: [AIModelOption]] = [:]
    var modelsLoading: AIProvider?
    var modelsError: [AIProvider: String] = [:]

    func models(_ p: AIProvider) -> [AIModelOption] { p == .chatgpt ? chatgptModels : keyModels[p] ?? [] }

    /// 读这一家、这个密钥能用的模型；顺带验证密钥对不对
    func loadModels(_ p: AIProvider) async {
        if p == .chatgpt { await loadChatGPTModels(); return }
        guard let key = AIKeychain.key(for: p), modelsLoading != p else { return }
        modelsLoading = p
        defer { modelsLoading = nil }
        modelsError[p] = nil
        let url: URL
        switch p {
        case .deepseek: url = URL(string: "https://api.deepseek.com/models")!
        case .openrouter: url = URL(string: "https://openrouter.ai/api/v1/models")!
        case .xai: url = URL(string: "https://api.x.ai/v1/models")!
        case .chatgpt: return
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        guard let r = try? await URLSession.shared.data(for: req) else {
            modelsError[p] = "没读到模型列表，检查一下网络。"
            return
        }
        let code = (r.1 as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 {
            modelsError[p] = "密钥不对或已经失效。"
            return
        }
        guard code == 200, let obj = try? JSONSerialization.jsonObject(with: r.0) as? [String: Any],
              let arr = obj["data"] as? [[String: Any]] else {
            modelsError[p] = "没读到模型列表，稍后再试。"
            return
        }
        let list = arr.compactMap { m -> AIModelOption? in
            guard let id = m["id"] as? String, !id.isEmpty else { return nil }
            // 只要能聊天的文字模型
            if let arch = m["architecture"] as? [String: Any], let out = arch["output_modalities"] as? [String], !out.contains("text") { return nil }
            if id.contains("embed") || id.contains("image") || id.contains("tts") || id.contains("whisper") { return nil }
            return AIModelOption(slug: id, name: (m["name"] as? String) ?? id)
        }
        keyModels[p] = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // 现在选的模型这个密钥用不了，就换成默认的或列表第一个
        if provider == p, !list.isEmpty, !list.contains(where: { $0.slug == model }) {
            model = list.contains(where: { $0.slug == p.defaultModel }) ? p.defaultModel : list[0].slug
        }
    }

    /// 读 ChatGPT 账号能用的模型
    func loadChatGPTModels() async {
        guard let c = chatgpt else { return }
        var req = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!, timeoutInterval: 30)
        req.setValue("Bearer " + c.accessToken, forHTTPHeaderField: "Authorization")
        guard let r = try? await URLSession.shared.data(for: req),
              (r.1 as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: r.0) as? [String: Any],
              let arr = (obj["models"] ?? obj["data"]) as? [[String: Any]] else { return }
        chatgptModels = arr.compactMap { m -> AIModelOption? in
            if let v = m["visibility"] as? String, v != "list" { return nil }
            guard let slug = (m["slug"] ?? m["id"]) as? String else { return nil }
            return AIModelOption(slug: slug, name: (m["display_name"] as? String) ?? slug)
        }
    }
}

struct AIModelOption: Hashable, Sendable {
    var slug: String
    var name: String
}

// MARK: 调用

enum AIError: LocalizedError, Equatable {
    case notConnected, badKey, loginExpired, noCredit, usageLimit, noPlan, noModel, rateLimited, server(Int), badReply, network, cancelled

    var errorDescription: String? {
        switch self {
        case .notConnected: "还没连接 AI，先到设置里连一个。"
        case .badKey: "密钥不对或已经失效，请到设置里重新连接。"
        case .loginExpired: "登录过期了，请到设置里重新登录。"
        case .noCredit: "AI 账户余额不够了，充值后再试。"
        case .usageLimit: "ChatGPT 套餐这段时间的额度用完了，等额度恢复，或者先换一家。"
        case .noPlan: "这个 ChatGPT 账号现在不能把套餐额度给别的 App 用（需要 Plus 或 Pro）。"
        case .noModel: "这个账号没有能用的模型。"
        case .rateLimited: "请求太频繁，等一会儿再试。"
        case .server(let c): c == 0 ? "AI 服务暂时出错，稍后再试。" : "AI 服务暂时出错（\(c)），稍后再试。"
        case .badReply: "AI 的回答看不懂，换个说法再试一次。"
        case .network: "这次没连上 AI（网络断了或等太久），点「重试」再来一次。"
        case .cancelled: "登录取消了。"
        }
    }
}

/// AI 回的 JSON。只在拿到后读一次，不跨线程改动。
struct AIReply: @unchecked Sendable {
    let obj: [String: Any]
    subscript(_ key: String) -> Any? { obj[key] }
}

struct AIClient: Sendable {
    let provider: AIProvider
    let model: String
    let key: String

    /// 发一轮对话，要求 AI 只回 JSON，并把 JSON 解析出来。
    /// onReply：边收边把 JSON 里 "reply" 那段话交出来，用来一个字一个字地显示（目前只有 ChatGPT 是流式的）。
    func json(system: String, user: String, onReply: (@Sendable (String) -> Void)? = nil) async throws -> AIReply {
        let sys = system + "\n只用 JSON 回答，不要别的文字。先写 reply。"
        let text: String
        if provider == .chatgpt {
            do {
                text = try await responses(system: sys, user: user, lowEffort: !Self.effortUnsupported.value, onReply: onReply)
            } catch AIError.server(400) where !Self.effortUnsupported.value {
                // 有的模型不认「少想一点」这个参数，去掉再试一次，之后都不带
                Self.effortUnsupported.value = true
                text = try await responses(system: sys, user: user, lowEffort: false, onReply: onReply)
            }
        } else if Self.streamUnsupported.value {
            text = try await chat(system: sys, user: user)
        } else {
            do {
                text = try await chatStream(system: sys, user: user, onReply: onReply)
            } catch AIError.server(400) {
                // 有的模型不支持边收边显示，退回一次性返回，之后都这样
                Self.streamUnsupported.value = true
                text = try await chat(system: sys, user: user)
            }
        }
        return AIReply(obj: try Self.parse(text))
    }

    private final class Flag: @unchecked Sendable { var value = false }
    private static let effortUnsupported = Flag()
    private static let streamUnsupported = Flag()

    /// 从还没收完的 JSON 里取出 "reply" 的内容（处理常见转义）
    static func partialReply(_ text: String) -> String? {
        guard let r = text.range(of: "\"reply\"") else { return nil }
        var i = r.upperBound
        while i < text.endIndex, text[i] == " " || text[i] == ":" || text[i] == "\n" { i = text.index(after: i) }
        guard i < text.endIndex, text[i] == "\"" else { return nil }
        i = text.index(after: i)
        var out = ""
        var escaped = false
        while i < text.endIndex {
            let c = text[i]
            if escaped {
                switch c {
                case "n": out.append("\n")
                case "t": out.append(" ")
                default: out.append(c)
                }
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" {
                break
            } else {
                out.append(c)
            }
            i = text.index(after: i)
        }
        return out
    }

    /// OpenAI 兼容的 chat/completions（OpenRouter、DeepSeek、xAI）
    private func chat(system: String, user: String) async throws -> String {
        var req = request()
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw AIError.network }
        try Self.check((resp as? HTTPURLResponse)?.statusCode ?? 0)
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = top["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String
        else { throw AIError.badReply }
        return content
    }

    /// OpenAI 兼容的 chat/completions，边收边显示（DeepSeek、OpenRouter、xAI 都支持 stream）
    private func chatStream(system: String, user: String, onReply: (@Sendable (String) -> Void)?) async throws -> String {
        var req = request()
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "stream": true,
            "response_format": ["type": "json_object"],
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let bytes: URLSession.AsyncBytes
        let resp: URLResponse
        do { (bytes, resp) = try await URLSession.shared.bytes(for: req) } catch { throw AIError.network }
        try Self.check((resp as? HTTPURLResponse)?.statusCode ?? 0)
        var text = ""
        var finished = false
        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { finished = true; break }
                guard let ev = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
                if ev["error"] != nil { throw AIError.server(0) }
                guard let choice = (ev["choices"] as? [[String: Any]])?.first else { continue }
                if let delta = choice["delta"] as? [String: Any], let piece = delta["content"] as? String, !piece.isEmpty {
                    text += piece
                    if let onReply, let r = Self.partialReply(text) { onReply(r) }
                }
                if let reason = choice["finish_reason"] as? String {
                    if reason == "length" { throw AIError.badReply }
                    finished = true
                }
            }
        } catch let e as AIError {
            throw e
        } catch {
            throw AIError.network
        }
        guard finished || !text.isEmpty else { throw AIError.network }
        return text
    }

    /// ChatGPT 套餐：Responses 接口，按官方要求 store=false、stream=true，收到 response.completed 才算成功
    private func responses(system: String, user: String, lowEffort: Bool, onReply: (@Sendable (String) -> Void)?) async throws -> String {
        var req = request()
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        var body: [String: Any] = [
            "model": model,
            "input": [["role": "developer", "content": system], ["role": "user", "content": user]],
            "store": false,
            "stream": true,
        ]
        // 排日程不需要长时间推理：少想一点，回得快，也不容易因为长时间没动静被断开
        if lowEffort { body["reasoning"] = ["effort": "low"] }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let bytes: URLSession.AsyncBytes
        let resp: URLResponse
        do { (bytes, resp) = try await URLSession.shared.bytes(for: req) } catch { throw AIError.network }
        try Self.check((resp as? HTTPURLResponse)?.statusCode ?? 0)
        var text = ""
        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                guard payload != "[DONE]", let ev = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
                switch ev["type"] as? String ?? "" {
                case "response.output_text.delta":
                    text += ev["delta"] as? String ?? ""
                    if let onReply, let r = Self.partialReply(text) { onReply(r) }
                case "response.completed":
                    return text
                case "response.failed", "error":
                    throw Self.streamError(ev)
                case "response.incomplete":
                    throw AIError.badReply
                default: break
                }
            }
        } catch let e as AIError {
            throw e
        } catch {
            throw AIError.network
        }
        throw AIError.network // 流断了，没收到完成
    }

    private func request() -> URLRequest {
        // 推理模型可能好一会儿没有数据，等待时间放宽到 180 秒
        var req = URLRequest(url: provider.endpoint, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if provider == .openrouter { req.setValue("精进", forHTTPHeaderField: "X-Title") }
        return req
    }

    private static func check(_ code: Int) throws {
        switch code {
        case 200: return
        case 401, 403: throw AIError.badKey
        case 402: throw AIError.noCredit
        case 429: throw AIError.rateLimited
        default: throw AIError.server(code)
        }
    }

    private static func streamError(_ ev: [String: Any]) -> AIError {
        let err = ((ev["response"] as? [String: Any])?["error"] as? [String: Any]) ?? (ev["error"] as? [String: Any]) ?? ev
        let code = (err["code"] as? String) ?? ""
        if code.contains("usage_limit") || code.contains("usage_unavailable") { return .usageLimit }
        if code.contains("rate_limit") { return .rateLimited }
        return .server(0)
    }

    /// 有的模型会包一层 ```json，取第一个 { 到最后一个 } 之间的内容
    static func parse(_ text: String) throws -> [String: Any] {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let obj = try? JSONSerialization.jsonObject(with: Data(text[a...b].utf8)) as? [String: Any]
        else { throw AIError.badReply }
        return obj
    }
}

// MARK: 网页登录（系统浏览器 + 本机回环地址）

/// 在系统的登录网页里走 OAuth：回跳到本机 127.0.0.1 上的小服务，小服务再把参数转给 App。
@MainActor
final class WebLogin: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    /// 打开登录页，返回回跳地址里的参数。port 为 0 时随便选一个空端口。
    func run(port: UInt16, url makeURL: (UInt16) -> URL) async throws -> [String: String] {
        let catcher = LoopbackCatcher()
        let p = try await catcher.start(port: port)
        defer { catcher.stop() }
        let url = makeURL(p)
        let callback: URL = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: LoopbackCatcher.scheme) { url, error in
                if let url {
                    cont.resume(returning: url)
                } else {
                    let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    cont.resume(throwing: cancelled ? AIError.cancelled : AIError.network)
                }
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            session = s
            if !s.start() { cont.resume(throwing: AIError.network) }
        }
        session = nil
        var out: [String: String] = [:]
        for q in URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[q.name] = q.value ?? "" }
        return out
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}

enum PKCE {
    static func random(_ n: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }

    static func challenge(_ verifier: String) -> String { Data(SHA256.hash(data: Data(verifier.utf8))).base64URL }

    static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { k, v in "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }
}

// MARK: 用 ChatGPT 登录（OpenAI 官方给开源 / 个人项目的方式）

/// 第一次登录时 OpenAI 会给这个 App 发一个专属的 client ID，之后一直用它；本机 ID 也一直不变。
@MainActor
final class ChatGPTLogin {
    nonisolated static let authorize = "https://auth.openai.com/api/accounts/authorize"
    nonisolated static let token = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
    nonisolated static let resource = "https://api.openai.com/v1"
    nonisolated static let scope = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    nonisolated static let port: UInt16 = 1455

    private let web = WebLogin()

    /// 本机 ID：第一次生成后一直用（不是密钥）
    static var hostID: String {
        if let s = UserDefaults.standard.string(forKey: "ai.chatgpt.hostID") { return s }
        let s = "urn:uuid:" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(s, forKey: "ai.chatgpt.hostID")
        return s
    }

    /// OpenAI 发给这个 App 的 client ID（不是密钥），退出登录也保留
    static var issuedClientID: String? {
        get { UserDefaults.standard.string(forKey: "ai.chatgpt.clientID") }
        set { UserDefaults.standard.set(newValue, forKey: "ai.chatgpt.clientID") }
    }

    func signIn() async throws -> ChatGPTCredential {
        let verifier = PKCE.random(), state = PKCE.random(16), nonce = PKCE.random(16)
        let saved = Self.issuedClientID
        let host = Self.hostID
        let redirect = "http://127.0.0.1:\(Self.port)/auth/callback"
        var items = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: saved ?? "dynamic_agent_client"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "resource", value: Self.resource),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(verifier)),
            URLQueryItem(name: "ext_agent_host_id", value: host),
        ]
        if saved == nil { items.append(URLQueryItem(name: "agent_name_hint", value: "精进")) }
        var comps = URLComponents(string: Self.authorize)!
        comps.queryItems = items
        let authURL = comps.url!

        let q = try await web.run(port: Self.port) { _ in authURL }
        guard q["state"] == state else { throw AIError.badReply }
        if let e = q["error"] { throw e == "access_denied" ? AIError.cancelled : AIError.badReply }
        guard let code = q["code"], !code.isEmpty else { throw AIError.badReply }
        let returned = q["client_id"].flatMap { $0.isEmpty ? nil : $0 }
        if let saved, let returned, returned != saved { throw AIError.badReply }
        guard let clientID = saved ?? returned else { throw AIError.badReply }

        let cred = try await Self.tokens([
            "grant_type": "authorization_code", "client_id": clientID, "code": code,
            "code_verifier": verifier, "redirect_uri": redirect, "resource": Self.resource,
        ], clientID: clientID, previous: nil, nonce: nonce)
        Self.issuedClientID = clientID
        guard cred.scopes.split(separator: " ").contains("chatgpt.tokens.use.direct") else { throw AIError.noPlan }
        return cred
    }

    nonisolated static func refresh(_ c: ChatGPTCredential) async throws -> ChatGPTCredential {
        try await tokens([
            "grant_type": "refresh_token", "client_id": c.clientID,
            "refresh_token": c.refreshToken, "resource": resource,
        ], clientID: c.clientID, previous: c, nonce: nil)
    }

    /// 到令牌地址换通行证，整理成凭证
    private nonisolated static func tokens(_ fields: [String: String], clientID: String, previous: ChatGPTCredential?, nonce: String?) async throws -> ChatGPTCredential {
        var req = URLRequest(url: token, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = PKCE.form(fields)
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw AIError.network }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard status == 200 else {
            throw (obj["error"] as? String) == "invalid_grant" || status == 401 ? AIError.badKey : AIError.server(status)
        }
        return try credential(obj, clientID: clientID, previous: previous, nonce: nonce)
    }

    /// 新登录时核对 ID 令牌里的 nonce、发给谁、谁发的（令牌是从 OpenAI 的地址直接拿到的）
    private nonisolated static func credential(_ o: [String: Any], clientID: String, previous: ChatGPTCredential?, nonce: String?) throws -> ChatGPTCredential {
        guard let access = o["access_token"] as? String else { throw AIError.badReply }
        let idToken = (o["id_token"] as? String) ?? previous?.idToken ?? ""
        let claims = Self.claims(idToken)
        if let nonce {
            guard claims["nonce"] as? String == nonce,
                  (claims["iss"] as? String)?.contains("auth.openai.com") == true,
                  Self.audience(claims).contains(clientID) else { throw AIError.badReply }
        }
        let expires = (o["expires_in"] as? Double) ?? Double(o["expires_in"] as? Int ?? 3600)
        return ChatGPTCredential(
            clientID: clientID, accessToken: access,
            refreshToken: (o["refresh_token"] as? String) ?? previous?.refreshToken ?? "",
            idToken: idToken, expiresAt: Date().addingTimeInterval(expires),
            scopes: (o["scope"] as? String) ?? previous?.scopes ?? "",
            email: (claims["email"] as? String) ?? previous?.email)
    }

    private nonisolated static func claims(_ jwt: String) -> [String: Any] {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return [:] }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let d = Data(base64Encoded: b64), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }

    private nonisolated static func audience(_ c: [String: Any]) -> [String] {
        if let s = c["aud"] as? String { return [s] }
        return (c["aud"] as? [String]) ?? []
    }
}

// MARK: OpenRouter 账号登录（OAuth + PKCE）

/// 用 OpenRouter 账号登录：网页里同意后，OpenRouter 发给这台手机一把只属于你的密钥。
@MainActor
final class OpenRouterLogin {
    private let web = WebLogin()
    let verifier = PKCE.random()

    func authURL(callback: String?) -> URL {
        var c = URLComponents(string: "https://openrouter.ai/auth")!
        var q = [URLQueryItem(name: "code_challenge", value: PKCE.challenge(verifier)),
                 URLQueryItem(name: "code_challenge_method", value: "S256"),
                 URLQueryItem(name: "key_label", value: "精进 App"),
                 URLQueryItem(name: "limit", value: "5")]
        if let callback { q.insert(URLQueryItem(name: "callback_url", value: callback), at: 0) }
        c.queryItems = q
        return c.url!
    }

    /// 走一遍登录，拿到授权码
    func run() async throws -> String {
        let q = try await web.run(port: 0) { port in self.authURL(callback: "http://localhost:\(port)/callback") }
        guard let code = q["code"], !code.isEmpty else { throw AIError.cancelled }
        return code
    }

    /// 用授权码换密钥
    func exchange(code: String) async throws -> String {
        try await Self.exchange(code: code, verifier: verifier)
    }

    private nonisolated static func exchange(code: String, verifier: String) async throws -> String {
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
}

// MARK: 本机回环小服务

/// 只在本机回环地址上听：收到 /…/callback?code=… 后回一个跳转，把参数带回 App
final class LoopbackCatcher: @unchecked Sendable {
    static let scheme = "pgos-auth"
    private let queue = DispatchQueue(label: "pgos.loopback")
    private var listener: NWListener?

    func start(port: UInt16) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        let l: NWListener
        if port > 0, let p = NWEndpoint.Port(rawValue: port) {
            l = try NWListener(using: params, on: p)
        } else {
            l = try NWListener(using: params)
        }
        listener = l
        l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            let once = Once()
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.take() { cont.resume(returning: l.port?.rawValue ?? port) }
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
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // 第一行形如：GET /auth/callback?code=xxx&state=yyy HTTP/1.1
            let path = request.split(separator: "\r\n").first?.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let query = URLComponents(string: "http://127.0.0.1" + path)?.percentEncodedQuery ?? ""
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
