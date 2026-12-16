import Foundation

/// 果签 REST API v1 原生网络客户端（1:1 对齐 `mobile/src/client.ts` 与 `AGENTS.md` 安全规矩）。
/// - 校验公网强制 HTTPS、局域网/Tailscale 可按开关允许 HTTP；
/// - 禁止跟随重定向（防 302/307 绕过地址校验）；
/// - 精确区分 `session_expired` 与 `invalid_credentials`。
public final class GuoQianAPIClient: Sendable {
    public struct APIError: LocalizedError, Equatable, Sendable {
        public let message: String
        public let status: Int
        public let code: String?

        public init(message: String, status: Int, code: String? = nil) {
            self.message = message
            self.status = status
            self.code = code
        }

        public var errorDescription: String? { message }
        public var isSessionExpired: Bool { status == 401 && code != "invalid_credentials" }
    }

    public struct HealthResponse: Codable, Equatable, Sendable {
        public let ok: Bool
        public let version: String?
        public let commit: String?
    }

    public struct AuthResponse: Codable, Equatable, Sendable {
        public let token: String
        public let user: StoredUser
    }

    public struct ListsEnvelope: Codable, Sendable {
        public let lists: [TaskList]
        public let overdue_count: Int?
    }

    public struct TagsEnvelope: Codable, Sendable {
        public let tags: [TaskTag]
    }

    public struct TasksEnvelope: Codable, Sendable {
        public let tasks: [TaskItem]
        public let truncated: Bool?
    }

    public struct ListCreatedEnvelope: Codable, Sendable {
        public let list: TaskList
    }

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // 严格遵守 `AGENTS.md`：拒绝自动跟随重定向
            completionHandler(nil)
        }
    }

    private let session: URLSession
    private let delegate = NoRedirectDelegate()

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 35
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
    }

    // MARK: - 服务地址校验（与 `mobile/src/client.ts` 完全同口径）

    public static func isPrivateNetworkHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h == "127.0.0.1" || h == "::1" || h == "[::1]" || h.hasSuffix(".local") {
            return true
        }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 100 && (64...127).contains(parts[1]) { return true } // Tailscale CGNAT
        return false
    }

    public static func normalizeOrigin(_ raw: String, allowPrivateHTTP: Bool) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              let host = comps.host, !host.isEmpty else {
            throw APIError(message: "请填写完整的果签服务地址，例如 https://todo.example.com", status: 0)
        }
        if comps.user != nil || comps.password != nil || comps.query != nil || comps.fragment != nil {
            throw APIError(message: "服务地址只填写协议、主机端口和部署路径", status: 0)
        }
        let isLocal = isPrivateNetworkHost(host)
        if scheme != "https" {
            if scheme == "http" && isLocal {
                if !allowPrivateHTTP && host != "127.0.0.1" && host != "localhost" {
                    throw APIError(message: "局域网/组网 HTTP 地址请勾选「允许局域网自托管 HTTP」或改用 HTTPS", status: 0)
                }
            } else {
                throw APIError(message: "公网服务必须使用 HTTPS 地址以保护账号安全", status: 0)
            }
        }
        var clean = "\(scheme)://\(host)"
        if let port = comps.port {
            clean += ":\(port)"
        }
        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/api/v1") {
            path = String(path.dropLast("/api/v1".count))
        }
        return clean + path
    }

    // MARK: - 接口调用

    public func checkHealth(origin: String) async throws -> (health: HealthResponse, latencyMs: Int) {
        let start = DispatchTime.now()
        let resp: HealthResponse = try await request(origin: origin, path: "/health")
        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        return (resp, max(1, elapsed))
    }

    public func login(origin: String, username: String, password: String) async throws -> AuthResponse {
        try await request(
            origin: origin,
            path: "/auth/login",
            method: "POST",
            body: ["username": username, "password": password]
        )
    }

    public func register(origin: String, username: String, password: String) async throws -> AuthResponse {
        try await request(
            origin: origin,
            path: "/auth/register",
            method: "POST",
            body: ["username": username, "password": password]
        )
    }

    public func fetchWorkspaceState(session: AuthSession) async throws -> WorkspaceStateResponse {
        let state: WorkspaceStateResponse = try await request(
            origin: session.origin,
            path: "/workspace/state",
            token: session.token,
            userID: session.user.id
        )
        guard state.protocolVersion == 1, state.user.id == session.user.id else {
            throw APIError(message: "服务端协议版本不匹配，请升级果签服务端", status: 426)
        }
        return state
    }

    public func fetchBaseline(session: AuthSession) async throws -> (lists: [TaskList], tags: [TaskTag], tasks: [TaskItem]) {
        async let listsReq: ListsEnvelope = request(origin: session.origin, path: "/lists", token: session.token, userID: session.user.id)
        async let tagsReq: TagsEnvelope = request(origin: session.origin, path: "/tags", token: session.token, userID: session.user.id)
        async let allTasksReq: TasksEnvelope = request(origin: session.origin, path: "/tasks?scope=all", token: session.token, userID: session.user.id)
        async let todayTasksReq: TasksEnvelope = request(origin: session.origin, path: "/tasks?scope=today", token: session.token, userID: session.user.id)

        let (listsEnv, tagsEnv, allEnv, todayEnv) = try await (listsReq, tagsReq, allTasksReq, todayTasksReq)

        var mergedByID: [Int: TaskItem] = [:]
        for t in allEnv.tasks { mergedByID[t.id] = t }
        for t in todayEnv.tasks { mergedByID[t.id] = t }

        // 拉取有子任务的父任务旗下的子任务串
        let parentsWithSubs = mergedByID.values.filter { $0.subtasks.total > 0 }.map(\.id)
        for pid in parentsWithSubs {
            if let subEnv: TasksEnvelope = try? await request(
                origin: session.origin,
                path: "/tasks?parent_id=\(pid)",
                token: session.token,
                userID: session.user.id
            ) {
                for sub in subEnv.tasks {
                    mergedByID[sub.id] = sub
                }
            }
        }

        return (listsEnv.lists, tagsEnv.tags, Array(mergedByID.values))
    }

    public func createList(session: AuthSession, name: String, color: String) async throws -> TaskList {
        let env: ListCreatedEnvelope = try await request(
            origin: session.origin,
            path: "/lists",
            method: "POST",
            body: ["name": name, "color": color],
            token: session.token,
            userID: session.user.id
        )
        return env.list
    }

    public func syncPull(session: AuthSession, epoch: Int?, sinceSeq: Int?) async throws -> SyncPullResponse {
        var qs = ""
        if let e = epoch, let s = sinceSeq {
            qs = "?epoch=\(e)&since_seq=\(s)"
        }
        return try await request(
            origin: session.origin,
            path: "/sync/pull" + qs,
            token: session.token,
            userID: session.user.id
        )
    }

    public func syncPush(session: AuthSession, mutations: [MutationItem]) async throws -> SyncPushResponse {
        struct PushBody: Encodable {
            let mutations: [MutationItem]
        }
        return try await request(
            origin: session.origin,
            path: "/sync/push",
            method: "POST",
            encodableBody: PushBody(mutations: mutations),
            token: session.token,
            userID: session.user.id
        )
    }

    // MARK: - 通用 HTTP JSON 执行器

    private struct ErrorEnvelope: Decodable {
        let error: String?
        let code: String?
    }

    private func request<T: Decodable>(
        origin: String,
        path: String,
        method: String = "GET",
        body: [String: Any]? = nil,
        token: String? = nil,
        userID: Int? = nil
    ) async throws -> T {
        let bodyData = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await executeRequest(origin: origin, path: path, method: method, bodyData: bodyData, token: token, userID: userID)
    }

    private func request<T: Decodable, B: Encodable>(
        origin: String,
        path: String,
        method: String = "POST",
        encodableBody: B,
        token: String? = nil,
        userID: Int? = nil
    ) async throws -> T {
        let bodyData = try JSONEncoder().encode(encodableBody)
        return try await executeRequest(origin: origin, path: path, method: method, bodyData: bodyData, token: token, userID: userID)
    }

    private func executeRequest<T: Decodable>(
        origin: String,
        path: String,
        method: String,
        bodyData: Data?,
        token: String?,
        userID: Int?
    ) async throws -> T {
        guard let url = URL(string: origin + "/api/v1" + path) else {
            throw APIError(message: "无效的接口地址：\(origin + path)", status: 0)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let uid = userID {
            req.setValue(String(uid), forHTTPHeaderField: "x-gq-user")
        }
        if let data = bodyData {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = data
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError(message: "无法连接果签服务，请检查网络或服务地址", status: 0)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "服务响应无效", status: 502)
        }
        if (300...399).contains(http.statusCode) {
            throw APIError(message: "安全拦截：拒绝服务端重定向响应（HTTP \(http.statusCode)）", status: http.statusCode)
        }
        if !(200...299).contains(http.statusCode) {
            let errEnv = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw APIError(
                message: errEnv?.error ?? "请求失败（HTTP \(http.statusCode)）",
                status: http.statusCode,
                code: errEnv?.code
            )
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError(message: "解析服务端响应失败：\(error.localizedDescription)", status: 502)
        }
    }
}
