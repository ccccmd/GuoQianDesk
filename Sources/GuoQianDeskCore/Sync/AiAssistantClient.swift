import Foundation

/// 「灵犀 AI」三合一智能调度客户端：
/// 1. 联机模式优先复用果签服务端 `/api/v1/ai/parse-batch`、`/decompose`、`/daily-plan`；
/// 2. 单机模式（或服务端未配置 AI 时）支持用户自带密钥（Keychain 加密）直连 `OpenAI 兼容网关`（DeepSeek / 通义千问 / Moonshot / OpenAI / 本地免密 Ollama）或 `Anthropic`；
/// 3. 未配置或离线时自动无感回退至 `NaturalLanguageBatchEngine`，任何情况下 100% 可用。
public final class AiAssistantClient: @unchecked Sendable {
    public enum EngineSource: String, Equatable, Sendable {
        case serverCloud = "云端 AI"
        case directLLM = "自定义 AI"
        case offlineRule = "本地快速识别"
    }

    public struct BatchGenerationResult: Equatable, Sendable {
        public let drafts: [ProposedTaskDraft]
        public let source: EngineSource
        public let fallbackNotice: String?
    }

    public struct DecomposeResult: Equatable, Sendable {
        public let steps: [DecomposeStepItem]
        public let source: EngineSource
        public let fallbackNotice: String?
    }

    public struct DailyPlanResult: Equatable, Sendable {
        public let slots: [DailyPlanSlot]
        public let source: EngineSource
        public let fallbackNotice: String?
    }

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private let urlSession: URLSession
    private let redirectDelegate = NoRedirectDelegate()

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.urlSession = URLSession(configuration: cfg, delegate: redirectDelegate, delegateQueue: nil)
    }

    /// 脱敏清洗上游报错文本，杜绝 `sk-...` 或明文 API Key 回显到 UI（对齐 `server/src/llm.ts` `redact()`）
    public static func redactSecrets(_ raw: String, secret: String? = nil) -> String {
        var out = raw
        if let sec = secret, sec.count >= 6 {
            out = out.replacingOccurrences(of: sec, with: "****")
        }
        out = out.replacingOccurrences(of: #"\bsk-[A-Za-z0-9_-]{6,}"#, with: "sk-****", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(Bearer\s+)[A-Za-z0-9._-]{8,}"#, with: "$1****", options: [.regularExpression, .caseInsensitive])
        return String(out.prefix(220))
    }

    /// 剥离推理模型 `<think>...</think>`、GLM `<|begin_of_box|>` 与 Markdown ```json 围栏
    public static func extractCleanJSON(_ raw: String) -> String {
        var s = raw.replacingOccurrences(
            of: #"<think>[\s\S]*?</think>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        s = s.replacingOccurrences(of: #"<\|(?:begin|end)_of_box\|>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: #"^```(?:json)?\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let firstBrace = s.firstIndex(of: "{"),
           let lastBrace = s.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            return String(s[firstBrace...lastBrace])
        }
        return s
    }

    public func testDirectConnection(config: AiProviderConfig, apiKey: String?) async throws -> String {
        let reply = try await callDirectLLM(
            config: config,
            apiKey: apiKey,
            systemPrompt: "只输出 JSON：{\"ok\":true}",
            userPrompt: "ping"
        )
        return "连通成功 · 模型 \(config.model) 响应正常（\(reply.prefix(24))）"
    }

    // MARK: - 1. 自然语言段落 / 模糊目标 -> 批量拟签

    public func generateBatchDrafts(
        rawText: String,
        preferOfflineOnly: Bool = false,
        onlineSession: AuthSession?,
        directConfig: AiProviderConfig,
        directApiKey: String?,
        lists: [TaskList],
        tags: [TaskTag],
        todayYMD: String,
        in tz: TimeZone
    ) async -> BatchGenerationResult {
        var serverFallbackReason: String?
        if !preferOfflineOnly {
            // 优先 1：联机果签服务端 `/api/v1/ai/parse-batch`
            if let session = onlineSession {
                do {
                    if let srvDrafts = try await callServerParseBatch(session: session, rawText: rawText, lists: lists, tags: tags, in: tz),
                       !srvDrafts.isEmpty {
                        return BatchGenerationResult(drafts: srvDrafts, source: .serverCloud, fallbackNotice: nil)
                    }
                } catch {
                    serverFallbackReason = error.localizedDescription
                }
            }

            // 优先 2：本地直连自配大模型（或本地免密 Ollama）
            if canUseDirectLLM(config: directConfig, apiKey: directApiKey) {
                do {
                    let sys = """
                    你是「果签」智能日程助手。把用户的自然语言描述、会议纪要或模糊目标拆解提炼为可执行待办列表（最多 12 条）。
                    若用户输入的是一个模糊大目标（如"下周五要答辩"），请主动为它拆出分阶段准备任务及每天排期！
                    只输出严格 JSON：
                    {"tasks":[{"title":"待办标题（动词开头、简洁清晰）","plan_at":"YYYY-MM-DD或null","plan_hm":"HH:MM或null","due_at":"YYYY-MM-DD或null","remind_offset_min":提前提醒分钟数或null,"duration_min":预计分钟数(15-240)或null,"priority":0或1或2,"tags":["标签"],"list_hint":"tanghulu或tennis或bread或null","subtasks":["可执行子步骤"]}]}
                    今天日期是 \(todayYMD)（星期索引 \(TimeZoneHelper.weekday0Sun(forYMD: todayYMD))，0=周日）。
                    """
                    let rawJSON = try await callDirectLLM(config: directConfig, apiKey: directApiKey, systemPrompt: sys, userPrompt: rawText)
                    if let parsed = Self.decodeLLMTasksJSON(rawJSON, lists: lists, in: tz), !parsed.isEmpty {
                        return BatchGenerationResult(drafts: parsed, source: .directLLM, fallbackNotice: nil)
                    }
                } catch {
                    let offline = NaturalLanguageBatchEngine.parseBatch(rawText: rawText, lists: lists, tags: tags, in: tz)
                    return BatchGenerationResult(
                        drafts: offline,
                        source: .offlineRule,
                        fallbackNotice: "AI 服务暂不可用（\(error.localizedDescription)），已自动切换为本地快速识别"
                    )
                }
            }
        }

        let offline = NaturalLanguageBatchEngine.parseBatch(rawText: rawText, lists: lists, tags: tags, in: tz)
        let notice = serverFallbackReason.map { "云端 AI 未启用或暂不可用（\($0)），已自动切换为本地快速识别" }
        return BatchGenerationResult(drafts: offline, source: .offlineRule, fallbackNotice: notice)
    }

    // MARK: - 2. 单条大目标 -> 子任务步骤拆解

    public func decomposeTaskGoal(
        taskID: Int? = nil,
        title: String,
        notes: String,
        onlineSession: AuthSession?,
        directConfig: AiProviderConfig,
        directApiKey: String?
    ) async -> DecomposeResult {
        var serverFallbackReason: String?
        if let session = onlineSession {
            do {
                if let srvSteps = try await callServerDecompose(session: session, taskID: taskID, title: title, notes: notes),
                   !srvSteps.isEmpty {
                    return DecomposeResult(steps: srvSteps, source: .serverCloud, fallbackNotice: nil)
                }
            } catch {
                serverFallbackReason = error.localizedDescription
            }
        }

        if canUseDirectLLM(config: directConfig, apiKey: directApiKey) {
            do {
                let sys = """
                你是任务拆解助手。把用户的大任务拆成 3-7 个可执行子步骤，只输出严格 JSON：
                {"steps":[{"title":"步骤标题（动词开头，22字以内）","duration_min":预计分钟数(10-120)}]}
                不要凑数，使用中文。
                """
                let usr = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "任务标题：\(title)"
                    : "任务标题：\(title)\n补充说明：\(notes)"
                let rawJSON = try await callDirectLLM(config: directConfig, apiKey: directApiKey, systemPrompt: sys, userPrompt: usr)
                if let steps = Self.decodeDecomposeJSON(rawJSON), !steps.isEmpty {
                    return DecomposeResult(steps: steps, source: .directLLM, fallbackNotice: nil)
                }
            } catch {
                let fallback = NaturalLanguageBatchEngine.heuristicDecompose(title: title, notes: notes)
                return DecomposeResult(
                    steps: fallback,
                    source: .offlineRule,
                    fallbackNotice: "AI 模型暂不可用，已自动生成常规步骤建议"
                )
            }
        }

        return DecomposeResult(
            steps: NaturalLanguageBatchEngine.heuristicDecompose(title: title, notes: notes),
            source: .offlineRule,
            fallbackNotice: serverFallbackReason.map { "云端 AI 暂不可用（\($0)），已自动生成常规步骤建议" }
        )
    }

    // MARK: - 3. 晨间智能排今日（AI 时间盒 / SmartSlotPacker 自动兜底）

    public func planDailySchedule(
        dateYMD: String,
        tasks: [TaskItem],
        icsEvents: [SubscribedCalendarEvent],
        todayYMD: String,
        onlineSession: AuthSession?,
        directConfig: AiProviderConfig,
        directApiKey: String?,
        in tz: TimeZone
    ) async -> DailyPlanResult {
        var serverFallbackReason: String?
        if let session = onlineSession {
            do {
                if let srvSlots = try await callServerDailyPlan(session: session, dateYMD: dateYMD),
                   !srvSlots.isEmpty {
                    return DailyPlanResult(slots: srvSlots, source: .serverCloud, fallbackNotice: nil)
                }
            } catch {
                serverFallbackReason = error.localizedDescription
            }
        }

        if canUseDirectLLM(config: directConfig, apiKey: directApiKey) {
            let pending = tasks.filter { $0.status == .pending && $0.parent_id == nil && !$0.isSyntheticCompletionRow }
            if !pending.isEmpty {
                do {
                    var lines: [String] = ["排程日期：\(dateYMD)"]
                    if !icsEvents.isEmpty {
                        lines.append("外部日历固定日程（必须避开）：")
                        for ev in icsEvents where !ev.all_day {
                            let sHM = TimeZoneHelper.hm(of: ev.start_iso, in: tz) ?? "09:00"
                            let eHM = TimeZoneHelper.hm(of: ev.end_iso, in: tz) ?? "10:00"
                            lines.append("- \(sHM)-\(eHM) \(ev.summary)")
                        }
                    }
                    lines.append("待排任务：")
                    for t in pending.prefix(16) {
                        let hm = TimeZoneHelper.hm(of: t.effectiveISO, in: tz)
                        let fixedTag = (hm != nil && hm != "00:00") ? " [已定 \(hm!)]" : ""
                        lines.append("- [id:\(t.realTaskID)]\(fixedTag) \(t.title)（预计 \(t.duration_min ?? 30) 分钟，优先级 \(t.priority)）")
                    }

                    let sys = """
                    你是日程时间盒排布助手。只输出严格 JSON：
                    {"slots":[{"task_id":任务数字ID,"title":"任务标题","start":"HH:MM","end":"HH:MM","reason":"简短排布依据（18字内，勿提id编号）"}]}
                    已定时刻任务保持原时间，其余穿插避开外部日历会议并留出适当休息间隙。
                    """
                    let raw = try await callDirectLLM(config: directConfig, apiKey: directApiKey, systemPrompt: sys, userPrompt: lines.joined(separator: "\n"))
                    let validIDs = Set(pending.map(\.realTaskID))
                    if let slots = Self.decodeDailyPlanJSON(raw, validTaskIDs: validIDs), !slots.isEmpty {
                        return DailyPlanResult(slots: slots, source: .directLLM, fallbackNotice: nil)
                    }
                } catch {
                    // 回退至本地 SmartSlotPacker
                }
            }
        }

        let packed = NaturalLanguageBatchEngine.packSmartDailySlots(
            dateYMD: dateYMD,
            tasksOnOrForDay: tasks,
            icsEvents: icsEvents,
            todayYMD: todayYMD,
            in: tz
        )
        return DailyPlanResult(
            slots: packed,
            source: .offlineRule,
            fallbackNotice: serverFallbackReason.map { "云端 AI 排程暂不可用（\($0)），已使用本地智能排程" }
        )
    }

    // MARK: - JSON 解析器（供单元测试与双通道共用）

    public static func decodeLLMTasksJSON(
        _ rawText: String,
        lists: [TaskList],
        in tz: TimeZone
    ) -> [ProposedTaskDraft]? {
        let cleaned = extractCleanJSON(rawText)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["tasks"] as? [[String: Any]] else {
            return nil
        }

        var out: [ProposedTaskDraft] = []
        for item in arr.prefix(15) {
            guard let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { continue }

            let planDay = (item["plan_at"] as? String).flatMap { TimeZoneHelper.parseYMD($0) != nil ? $0 : nil }
            let dueDay = (item["due_at"] as? String).flatMap { TimeZoneHelper.parseYMD($0) != nil ? $0 : nil }
            let planHM = parseHM(item["plan_hm"] as? String)

            let planISO: String? = planDay.flatMap { ymd in
                guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return nil }
                let hh = planHM?.0 ?? 9
                let mm = planHM?.1 ?? 0
                return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
            }
            let dueISO: String? = dueDay.flatMap { ymd in
                guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return nil }
                let hh = planHM?.0 ?? 18
                let mm = planHM?.1 ?? 0
                return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
            }

            let dur = (item["duration_min"] as? Int).flatMap { (5...720).contains($0) ? $0 : nil }
            let prio = (item["priority"] as? Int).flatMap { (0...2).contains($0) ? $0 : 0 } ?? 0
            let remOff = (item["remind_offset_min"] as? Int).flatMap { (0...1440).contains($0) ? $0 : nil }
            var reminderISO: String?
            if let off = remOff, let anchorStr = planISO ?? dueISO, let anchorDt = TimeZoneHelper.parseISO(anchorStr, defaultTimeZone: tz) {
                reminderISO = TimeZoneHelper.formatISO(anchorDt.addingTimeInterval(Double(-off * 60)))
            }

            let tags = ((item["tags"] as? [String]) ?? [])
                .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)) }
                .filter { !$0.isEmpty }
            let subs = ((item["subtasks"] as? [String]) ?? [])
                .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)) }
                .filter { !$0.isEmpty }

            let hint = (item["list_hint"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let fruit = matchFruitHint(hint, lists: lists)
                ?? NaturalLanguageBatchEngine.inferFruitKind(title: title, hasRecur: false, hasSubtasks: !subs.isEmpty)
            let listID = matchListID(hint: hint, fruit: fruit, lists: lists)

            out.append(ProposedTaskDraft(
                selected: true,
                title: String(title.prefix(200)),
                fruitKind: fruit,
                listId: listID,
                planISO: planISO,
                dueISO: dueISO,
                reminderISO: reminderISO,
                remindOffsetMin: remOff,
                durationMin: dur,
                priority: prio,
                tagNames: Array(tags.prefix(8)),
                subtasks: Array(subs.prefix(10))
            ))
        }
        return out.isEmpty ? nil : out
    }

    public static func decodeDecomposeJSON(_ rawText: String) -> [DecomposeStepItem]? {
        let cleaned = extractCleanJSON(rawText)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["steps"] as? [[String: Any]] else {
            return nil
        }
        let steps = arr.prefix(8).compactMap { row -> DecomposeStepItem? in
            guard let t = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else {
                return nil
            }
            let dur = (row["duration_min"] as? Int).flatMap { (5...720).contains($0) ? $0 : nil }
            return DecomposeStepItem(title: String(t.prefix(160)), durationMin: dur)
        }
        return steps.isEmpty ? nil : steps
    }

    public static func decodeDailyPlanJSON(_ rawText: String, validTaskIDs: Set<Int>) -> [DailyPlanSlot]? {
        let cleaned = extractCleanJSON(rawText)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let rawSlots = (obj["slots"] as? [[String: Any]]) ?? ((obj["plan"] as? [String: Any])?["slots"] as? [[String: Any]])
        guard let arr = rawSlots else { return nil }

        let slots = arr.prefix(20).compactMap { row -> DailyPlanSlot? in
            guard let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty,
                  let s = parseHM(row["start"] as? String),
                  let e = parseHM(row["end"] as? String) else { return nil }
            let rawID = row["task_id"] as? Int
            let safeID = rawID.flatMap { validTaskIDs.contains($0) ? $0 : nil }
            let reason = (row["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return DailyPlanSlot(
                selected: safeID != nil,
                taskId: safeID,
                title: title,
                startHM: String(format: "%02d:%02d", s.0, s.1),
                endHM: String(format: "%02d:%02d", e.0, e.1),
                reason: reason
            )
        }
        return slots.isEmpty ? nil : slots
    }

    private static func parseHM(_ raw: String?) -> (Int, Int)? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let parts = s.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else {
            return nil
        }
        return (h, m)
    }

    private static func matchFruitHint(_ hint: String?, lists: [TaskList]) -> FruitKind? {
        guard let h = hint?.lowercased(), !h.isEmpty else { return nil }
        if h.contains("tanghulu") || h.contains("糖葫芦") || h.contains("项目") { return .tanghulu }
        if h.contains("tennis") || h.contains("网球") || h.contains("循环") { return .tennis }
        if h.contains("bread") || h.contains("面包") || h.contains("日常") { return .bread }
        if h.contains("lemon") || h.contains("柠檬") { return .lemon }
        return lists.first(where: { $0.name.lowercased().contains(h) })?.kind.fruit
    }

    private static func matchListID(hint: String?, fruit: FruitKind?, lists: [TaskList]) -> Int? {
        if let h = hint, !h.isEmpty,
           let direct = lists.first(where: { $0.name == h || $0.shortName == h }) {
            return direct.id
        }
        if let fk = fruit {
            return lists.first(where: { $0.kind.fruit == fk })?.id
        }
        return nil
    }

    // MARK: - 底层 HTTP 调用（直连 OpenAI/Anthropic + 联机果签服务端 `/api/v1/ai/*`）

    private func canUseDirectLLM(config: AiProviderConfig, apiKey: String?) -> Bool {
        guard config.enabled else { return false }
        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !model.isEmpty else { return false }
        if config.preset == .localOllama || base.contains("127.0.0.1") || base.contains("localhost") {
            return true
        }
        return !(apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private func callDirectLLM(
        config: AiProviderConfig,
        apiKey: String?,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> String {
        let trimmedBase = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
        let endpointPath: String
        switch config.protocolKind {
        case .openai:
            endpointPath = trimmedBase.hasSuffix("/chat/completions") ? trimmedBase : "\(trimmedBase)/chat/completions"
        case .anthropic:
            endpointPath = trimmedBase.hasSuffix("/messages") ? trimmedBase : (trimmedBase.hasSuffix("/v1") ? "\(trimmedBase)/messages" : "\(trimmedBase)/v1/messages")
        }

        guard let url = URL(string: endpointPath) else {
            throw NSError(domain: "AiAssistantClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "无效的大模型网关地址"])
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let payload: [String: Any]
        switch config.protocolKind {
        case .openai:
            if !key.isEmpty {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            payload = [
                "model": config.model,
                "temperature": config.temperature ?? 0.2,
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userPrompt]
                ]
            ]
        case .anthropic:
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            payload = [
                "model": config.model,
                "max_tokens": 2048,
                "temperature": config.temperature ?? 0.2,
                "system": systemPrompt,
                "messages": [
                    ["role": "user", "content": userPrompt]
                ]
            ]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await urlSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 502
        let rawBody = String(data: data, encoding: .utf8) ?? ""

        guard (200...299).contains(code) else {
            let safeMsg = Self.redactSecrets(rawBody, secret: key)
            throw NSError(domain: "AiAssistantClient", code: code, userInfo: [
                NSLocalizedDescriptionKey: code == 401 || code == 403 ? "API Key 无效或未授权" : "模型接口响应 HTTP \(code)：\(safeMsg)"
            ])
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "AiAssistantClient", code: 502, userInfo: [NSLocalizedDescriptionKey: "解析模型 JSON 响应失败"])
        }

        switch config.protocolKind {
        case .openai:
            if let choices = json["choices"] as? [[String: Any]],
               let msg = choices.first?["message"] as? [String: Any],
               let content = msg["content"] as? String {
                return content
            }
        case .anthropic:
            if let blocks = json["content"] as? [[String: Any]],
               let text = blocks.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String {
                return text
            }
        }
        throw NSError(domain: "AiAssistantClient", code: 502, userInfo: [NSLocalizedDescriptionKey: "模型未返回有效文本内容"])
    }

    /// 将服务端 `/ai/parse-batch`（仅返回 `YYYY-MM-DD`、不含 `plan_hm` 与 `remind_offset_min`）的结果与本地子句解析的精确时刻与提醒偏移融合
    public static func enrichServerDraftsWithLocalTokens(
        _ serverDrafts: [ProposedTaskDraft],
        rawText: String,
        lists: [TaskList],
        tags: [TaskTag],
        in tz: TimeZone
    ) -> [ProposedTaskDraft] {
        guard !serverDrafts.isEmpty else { return serverDrafts }
        let localClauses = NaturalLanguageBatchEngine.parseBatch(rawText: rawText, lists: lists, tags: tags, in: tz)
        guard !localClauses.isEmpty else { return serverDrafts }

        var usedLocalIndices = Set<Int>()
        return serverDrafts.enumerated().map { idx, draft in
            var copy = draft
            var bestIdx: Int?
            var bestScore = 0
            let srvChars = Set(copy.title.lowercased().filter { !$0.isWhitespace })

            for (lIdx, lDraft) in localClauses.enumerated() where !usedLocalIndices.contains(lIdx) {
                let locChars = Set(lDraft.title.lowercased().filter { !$0.isWhitespace })
                let overlap = srvChars.intersection(locChars).count
                let sameDay = (TimeZoneHelper.ymd(of: copy.planISO ?? copy.dueISO, in: tz) != nil)
                    && (TimeZoneHelper.ymd(of: copy.planISO ?? copy.dueISO, in: tz) == TimeZoneHelper.ymd(of: lDraft.planISO ?? lDraft.dueISO, in: tz))
                let score = overlap * 3 + (sameDay ? 4 : 0) + (lIdx == idx ? 2 : 0)
                if score > bestScore && (overlap >= 2 || (serverDrafts.count == localClauses.count && lIdx == idx)) {
                    bestScore = score
                    bestIdx = lIdx
                }
            }

            guard let matchedIdx = bestIdx else { return copy }
            usedLocalIndices.insert(matchedIdx)
            let local = localClauses[matchedIdx]

            // 若本地子句识别出了明确非默认整点（或带分钟）时刻，补回至服务端日期
            if let locISO = local.planISO ?? local.dueISO,
               let locDt = TimeZoneHelper.parseISO(locISO, defaultTimeZone: tz) {
                let lwp = TimeZoneHelper.wallParts(of: locDt, in: tz)
                let hasExplicitLocalClock = !(lwp.hour == 0 && lwp.minute == 0)
                if hasExplicitLocalClock {
                    if let pISO = copy.planISO, let pYMD = TimeZoneHelper.ymd(of: pISO, in: tz),
                       let (y, m, d) = TimeZoneHelper.parseYMD(pYMD),
                       TimeZoneHelper.hm(of: pISO, in: tz) == "09:00" {
                        copy.planISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: lwp.hour, minute: lwp.minute, in: tz))
                    } else if let dISO = copy.dueISO, let dYMD = TimeZoneHelper.ymd(of: dISO, in: tz),
                              let (y, m, d) = TimeZoneHelper.parseYMD(dYMD),
                              TimeZoneHelper.hm(of: dISO, in: tz) == "18:00" {
                        copy.dueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: lwp.hour, minute: lwp.minute, in: tz))
                    } else if copy.planISO == nil && copy.dueISO == nil {
                        copy.planISO = locISO
                    }
                }
            }

            if copy.remindOffsetMin == nil, let off = local.remindOffsetMin {
                copy.remindOffsetMin = off
                if let anchorStr = copy.planISO ?? copy.dueISO,
                   let anchorDt = TimeZoneHelper.parseISO(anchorStr, defaultTimeZone: tz) {
                    copy.reminderISO = TimeZoneHelper.formatISO(anchorDt.addingTimeInterval(Double(-off * 60)))
                } else {
                    copy.reminderISO = local.reminderISO
                }
            } else if copy.reminderISO == nil, let rISO = local.reminderISO {
                copy.reminderISO = rISO
            }

            return copy
        }
    }

    private func callServerParseBatch(
        session: AuthSession,
        rawText: String,
        lists: [TaskList],
        tags: [TaskTag],
        in tz: TimeZone
    ) async throws -> [ProposedTaskDraft]? {
        let data = try await postToGuoQianServer(session: session, path: "/ai/parse-batch", body: ["text": rawText])
        let str = String(data: data, encoding: .utf8) ?? ""
        guard let decoded = Self.decodeLLMTasksJSON(str, lists: lists, in: tz) else { return nil }
        return Self.enrichServerDraftsWithLocalTokens(decoded, rawText: rawText, lists: lists, tags: tags, in: tz)
    }

    private func callServerDecompose(
        session: AuthSession,
        taskID: Int?,
        title: String,
        notes: String
    ) async throws -> [DecomposeStepItem]? {
        var body: [String: Any] = ["title": title, "notes": notes]
        if let tid = taskID, tid > 0 { body["task_id"] = tid }
        let data = try await postToGuoQianServer(session: session, path: "/ai/decompose", body: body)
        let str = String(data: data, encoding: .utf8) ?? ""
        return Self.decodeDecomposeJSON(str)
    }

    private func callServerDailyPlan(session: AuthSession, dateYMD: String) async throws -> [DailyPlanSlot]? {
        let data = try await postToGuoQianServer(session: session, path: "/ai/daily-plan", body: ["date": dateYMD])
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let plan = obj["plan"] as? [String: Any],
              let arr = plan["slots"] as? [[String: Any]] else { return nil }
        return arr.compactMap { row -> DailyPlanSlot? in
            guard let title = row["title"] as? String,
                  let start = row["start"] as? String,
                  let end = row["end"] as? String else { return nil }
            let tid = row["task_id"] as? Int
            let reason = (row["reason"] as? String) ?? ""
            return DailyPlanSlot(selected: tid != nil, taskId: tid, title: title, startHM: start, endHM: end, reason: reason)
        }
    }

    private func postToGuoQianServer(session: AuthSession, path: String, body: [String: Any]) async throws -> Data {
        guard let url = URL(string: session.origin + "/api/v1" + path) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
        req.setValue(String(session.user.id), forHTTPHeaderField: "x-gq-user")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await urlSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "AiAssistantClient", code: 502, userInfo: [NSLocalizedDescriptionKey: "云端响应无效"])
        }
        if (300...399).contains(http.statusCode) {
            throw NSError(domain: "AiAssistantClient", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "拒绝重定向 HTTP \(http.statusCode)"])
        }
        guard (200...299).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errMsg = obj["error"] as? String, !errMsg.isEmpty {
                throw NSError(domain: "AiAssistantClient", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: Self.redactSecrets(errMsg)])
            }
            throw NSError(domain: "AiAssistantClient", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
        return data
    }
}
