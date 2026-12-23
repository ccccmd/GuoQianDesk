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

    public struct TaskEnvelope: Codable, Sendable {
        public let task: TaskItem
    }

    public struct CalSubsEnvelope: Codable, Sendable {
        public let subs: [RemoteCalendarSubscription]
    }

    public struct CalSubCreatedEnvelope: Codable, Sendable {
        public let sub: RemoteCalendarSubscription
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
                    throw APIError(message: "局域网或内网 HTTP 地址请勾选「允许局域网或内网连接（HTTP）」或改用 HTTPS", status: 0)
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

    public struct BaselineSnapshot: Sendable {
        public let lists: [TaskList]
        public let tags: [TaskTag]
        public let tasks: [TaskItem]
        public let todayRecurringCompletions: [CompletionLogItem]
        public let calendarSubscriptions: [RemoteCalendarSubscription]?
        public let truncated: Bool
    }

    public func fetchBaseline(session: AuthSession) async throws -> BaselineSnapshot {
        async let listsReq: ListsEnvelope = request(origin: session.origin, path: "/lists", token: session.token, userID: session.user.id)
        async let tagsReq: TagsEnvelope = request(origin: session.origin, path: "/tags", token: session.token, userID: session.user.id)
        async let allTasksReq: TasksEnvelope = request(origin: session.origin, path: "/tasks?scope=all", token: session.token, userID: session.user.id)
        async let pendingTasksReq: TasksEnvelope = request(origin: session.origin, path: "/tasks?scope=all&status=pending", token: session.token, userID: session.user.id)
        async let todayTasksReq: TasksEnvelope = request(origin: session.origin, path: "/tasks?scope=today", token: session.token, userID: session.user.id)

        let (listsEnv, tagsEnv, allEnv, pendingEnv, todayEnv) = try await (listsReq, tagsReq, allTasksReq, pendingTasksReq, todayTasksReq)
        let calSubsEnv: CalSubsEnvelope? = try? await request(origin: session.origin, path: "/cal-subs", token: session.token, userID: session.user.id)

        var mergedByID: [Int: TaskItem] = [:]
        for t in allEnv.tasks { mergedByID[t.id] = t }
        // 确保全部活跃待办优先覆盖（不被历史已完成挤出 500 条上限）
        for t in pendingEnv.tasks { mergedByID[t.id] = t }

        var todayRecurringCompletions: [CompletionLogItem] = []
        for t in todayEnv.tasks {
            // 服务端 `scope=today` 会返回与循环母任务同 ID、但 `status == .done` 的当日打卡投影：
            // 绝不可覆盖 `mergedByID` 中已推进到下一次的 `pending` 循环母任务，而应转存为本地当日完成记录！
            if t.status == .done && (t.recur != nil || mergedByID[t.id]?.status == .pending) {
                todayRecurringCompletions.append(CompletionLogItem(
                    id: 0,
                    task_id: t.id,
                    task_title: t.title,
                    list_kind: t.list?.kind ?? .none,
                    completed_at: t.completed_at ?? TimeZoneHelper.formatISO(Date()),
                    previous_due_at: t.due_at
                ))
            } else {
                mergedByID[t.id] = t
            }
        }

        // 并发拉取有子任务的父任务旗下的子任务串（6 路分批并发，不吞错误）
        let parentsWithSubs = mergedByID.values.filter { $0.subtasks.total > 0 }.map(\.id)
        let chunkSize = 6
        var offset = 0
        while offset < parentsWithSubs.count {
            let end = min(parentsWithSubs.count, offset + chunkSize)
            let slice = Array(parentsWithSubs[offset..<end])
            try await withThrowingTaskGroup(of: [TaskItem].self) { group in
                for pid in slice {
                    group.addTask {
                        let subEnv: TasksEnvelope = try await self.request(
                            origin: session.origin,
                            path: "/tasks?parent_id=\(pid)",
                            token: session.token,
                            userID: session.user.id
                        )
                        return subEnv.tasks
                    }
                }
                for try await subs in group {
                    for sub in subs {
                        mergedByID[sub.id] = sub
                    }
                }
            }
            offset = end
        }

        return BaselineSnapshot(
            lists: listsEnv.lists,
            tags: tagsEnv.tags,
            tasks: Array(mergedByID.values),
            todayRecurringCompletions: todayRecurringCompletions,
            calendarSubscriptions: calSubsEnv?.subs,
            truncated: (pendingEnv.truncated == true)
        )
    }

    public func createCalendarSubscription(
        session: AuthSession,
        url: String,
        name: String,
        color: String
    ) async throws -> RemoteCalendarSubscription {
        let env: CalSubCreatedEnvelope = try await request(
            origin: session.origin,
            path: "/cal-subs",
            method: "POST",
            body: ["url": url, "name": name, "color": color],
            token: session.token,
            userID: session.user.id
        )
        return env.sub
    }

    public func deleteCalendarSubscription(session: AuthSession, remoteID: Int) async throws {
        struct EmptyOk: Decodable {}
        _ = try? await executeRawNoContent(
            origin: session.origin,
            path: "/cal-subs/\(remoteID)",
            method: "DELETE",
            token: session.token,
            userID: session.user.id
        )
    }

    public func patchTaskNotes(session: AuthSession, taskID: Int, notes: String) async throws -> TaskItem {
        let env: TaskEnvelope = try await request(
            origin: session.origin,
            path: "/tasks/\(taskID)",
            method: "PATCH",
            body: ["notes": notes],
            token: session.token,
            userID: session.user.id
        )
        return env.task
    }

    public func restoreTask(session: AuthSession, taskID: Int) async throws -> TaskItem {
        let env: TaskEnvelope = try await request(
            origin: session.origin,
            path: "/tasks/\(taskID)/restore",
            method: "POST",
            body: [:],
            token: session.token,
            userID: session.user.id
        )
        return env.task
    }

    public func reorderTasks(session: AuthSession, ids: [Int]) async throws {
        struct ReorderBody: Encodable {
            let ids: [Int]
        }
        struct ReorderEnvelope: Decodable {
            let updated: Int?
        }
        let positiveIDs = ids.filter { $0 > 0 }
        guard !positiveIDs.isEmpty else { return }
        let _: ReorderEnvelope = try await request(
            origin: session.origin,
            path: "/tasks/reorder",
            method: "PATCH",
            encodableBody: ReorderBody(ids: positiveIDs),
            token: session.token,
            userID: session.user.id
        )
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

    public func updateList(session: AuthSession, listID: Int, name: String, color: String) async throws -> TaskList {
        let env: ListCreatedEnvelope = try await request(
            origin: session.origin,
            path: "/lists/\(listID)",
            method: "PATCH",
            body: ["name": name, "color": color],
            token: session.token,
            userID: session.user.id
        )
        return env.list
    }

    public func deleteList(session: AuthSession, listID: Int) async throws {
        try await executeRawNoContent(
            origin: session.origin,
            path: "/lists/\(listID)",
            method: "DELETE",
            token: session.token,
            userID: session.user.id
        )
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

    private func executeRawNoContent(
        origin: String,
        path: String,
        method: String,
        token: String?,
        userID: Int?
    ) async throws {
        guard let url = URL(string: origin + "/api/v1" + path) else {
            throw APIError(message: "无效的接口地址：\(origin + path)", status: 0)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let token = token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let uid = userID {
            req.setValue(String(uid), forHTTPHeaderField: "x-gq-user")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "服务响应无效", status: 502)
        }
        if (300...399).contains(http.statusCode) {
            throw APIError(message: "安全拦截：拒绝服务端重定向响应（HTTP \(http.statusCode)）", status: http.statusCode)
        }
        if !(200...299).contains(http.statusCode) {
            let errEnv = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw APIError(message: errEnv?.error ?? "请求失败（HTTP \(http.statusCode)）", status: http.statusCode, code: errEnv?.code)
        }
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
        } catch let urlErr as URLError {
            let msg: String
            switch urlErr.code {
            case .appTransportSecurityRequiresSecureConnection:
                msg = "系统安全策略拦截了明文 HTTP 连接，请勾选局域网 HTTP 许可或改用 HTTPS"
            case .timedOut:
                msg = "连接果签服务超时，请检查网络或服务端口是否可达"
            case .cannotFindHost, .dnsLookupFailed:
                msg = "无法解析服务主机名，请核对果签服务地址"
            case .serverCertificateUntrusted, .secureConnectionFailed, .clientCertificateRejected:
                msg = "HTTPS 证书校验未通过，请检查服务端 TLS 配置"
            case .notConnectedToInternet, .networkConnectionLost:
                msg = "当前网络未连接或连接中断，已切换离线缓存运行"
            default:
                msg = "无法连接果签服务（错误码 \(urlErr.code.rawValue)），请检查服务是否已启动"
            }
            throw APIError(message: msg, status: 0)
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
