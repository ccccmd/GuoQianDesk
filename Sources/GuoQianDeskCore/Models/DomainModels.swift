import Foundation

// MARK: - 四果与清单模型

public enum FruitKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case tanghulu
    case tennis
    case bread
    case lemon

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .tanghulu: return "糖葫芦"
        case .tennis: return "网球"
        case .bread: return "面包"
        case .lemon: return "柠檬"
        }
    }

    public var defaultListName: String {
        switch self {
        case .tanghulu: return "项目"
        case .tennis: return "习惯"
        case .bread: return "日常"
        case .lemon: return "逾期"
        }
    }

    public var roleTag: String {
        switch self {
        case .tanghulu: return "项目"
        case .tennis: return "习惯"
        case .bread: return "日常"
        case .lemon: return "逾期"
        }
    }

    public var defaultColorHex: String {
        switch self {
        case .tanghulu: return "#C8362B"
        case .tennis: return "#BDD232"
        case .bread: return "#B98A4A"
        case .lemon: return "#F2C14E"
        }
    }

    public var motto: String {
        switch self {
        case .tanghulu: return "分步骤完成的大事，拆开一步步推进"
        case .tennis: return "定期重复的习惯：每天、工作日、每周、每月"
        case .bread: return "今天要做的生活与工作小事"
        case .lemon: return "已经过期的待办，先做 5 分钟就能轻松开始"
        }
    }

    public var sortRank: Int {
        switch self {
        case .tanghulu: return 1
        case .tennis: return 2
        case .bread: return 3
        case .lemon: return 4
        }
    }
}

/// 精品单主舞台一级导航维度（消除上下双舞台抢夺纵向空间与 45 态组合爆炸）
public enum PrimaryWorkspaceTab: String, Codable, CaseIterable, Identifiable, Sendable {
    case today = "today"
    case schedule = "schedule"
    case lists = "lists"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .today: return "今日"
        case .schedule: return "日程"
        case .lists: return "清单"
        }
    }

    public var iconName: String {
        switch self {
        case .today: return "sun.max"
        case .schedule: return "calendar"
        case .lists: return "tray.full"
        }
    }
}

/// 「日程」主舞台下的三态时间透镜
public enum ScheduleLens: String, Codable, CaseIterable, Identifiable, Sendable {
    case monthSplit = "monthSplit"
    case timeline = "timeline"
    case upcoming14 = "upcoming14"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .monthSplit: return "月历"
        case .timeline: return "时间轴"
        case .upcoming14: return "未来 14 天"
        }
    }
}

public enum ListKind: String, Codable, Equatable, Sendable {
    case tanghulu
    case tennis
    case bread
    case lemon
    case custom
    case none

    public var fruit: FruitKind? {
        FruitKind(rawValue: rawValue)
    }

    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? "custom"
        self = ListKind(rawValue: raw) ?? .custom
    }
}

public struct TaskList: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var kind: ListKind
    public var color: String
    public var sort_order: Int
    public var pending_count: Int?

    public init(
        id: Int,
        name: String,
        kind: ListKind,
        color: String,
        sort_order: Int = 0,
        pending_count: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.color = color
        self.sort_order = sort_order
        self.pending_count = pending_count
    }

    public var shortName: String {
        if let f = kind.fruit { return f.roleTag }
        return name.components(separatedBy: " ·").first ?? name
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, color, sort_order, pending_count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(Int.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.kind = (try? c.decode(ListKind.self, forKey: .kind)) ?? .custom
        self.color = (try? c.decode(String.self, forKey: .color)) ?? "#86632F"
        self.sort_order = (try? c.decode(Int.self, forKey: .sort_order)) ?? 0
        self.pending_count = try? c.decodeIfPresent(Int.self, forKey: .pending_count)
    }
}

public struct TaskTag: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var color: String
    public var task_count: Int?

    public init(id: Int, name: String, color: String = "#86632F", task_count: Int? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.task_count = task_count
    }

    enum CodingKeys: String, CodingKey {
        case id, name, color, task_count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(Int.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.color = (try? c.decode(String.self, forKey: .color)) ?? "#86632F"
        self.task_count = try? c.decodeIfPresent(Int.self, forKey: .task_count)
    }
}

// MARK: - 循环规则模型

public enum Freq: String, Codable, Equatable, CaseIterable, Sendable {
    case daily
    case weekly
    case monthly
    case yearly
}

public enum RecurMode: String, Codable, Equatable, Sendable {
    case schedule
    case completion
}

public enum CalendarPolicy: String, Codable, Equatable, Sendable {
    case all
    case cn_workday
    case skip_cn_holiday
}

public enum HolidayShift: String, Codable, Equatable, Sendable {
    case skip
    case next_workday
}

public struct NthWeekday: Codable, Equatable, Sendable {
    public var nth: Int // 1..4 或 -1（最后一个）
    public var weekday: Int // 0=周日 .. 6=周六

    public init(nth: Int, weekday: Int) {
        self.nth = nth
        self.weekday = weekday
    }
}

public struct RecurRule: Codable, Equatable, Sendable {
    public var freq: Freq
    public var interval: Int
    public var byWeekday: [Int]?
    public var byMonthday: [Int]?
    public var nthWeekday: NthWeekday?
    public var mode: RecurMode?
    public var calendarPolicy: CalendarPolicy?
    public var holidayShift: HolidayShift?
    public var until: String?
    public var anchor: String?

    public init(
        freq: Freq,
        interval: Int = 1,
        byWeekday: [Int]? = nil,
        byMonthday: [Int]? = nil,
        nthWeekday: NthWeekday? = nil,
        mode: RecurMode? = nil,
        calendarPolicy: CalendarPolicy? = nil,
        holidayShift: HolidayShift? = nil,
        until: String? = nil,
        anchor: String? = nil
    ) {
        self.freq = freq
        self.interval = max(1, interval)
        self.byWeekday = byWeekday
        self.byMonthday = byMonthday
        self.nthWeekday = nthWeekday
        self.mode = mode
        self.calendarPolicy = calendarPolicy
        self.holidayShift = holidayShift
        self.until = until
        self.anchor = anchor
    }

    public var summaryLabel: String {
        if calendarPolicy == .cn_workday && freq == .daily && interval == 1 {
            return "法定工作日"
        }
        let prefix = (mode == .completion) ? "完成后" : ""
        switch freq {
        case .daily:
            return prefix + (interval == 1 ? "每天" : "每 \(interval) 天")
        case .weekly:
            if let days = byWeekday, !days.isEmpty {
                if interval == 1 && days.sorted() == [1, 2, 3, 4, 5] {
                    return prefix + "工作日"
                }
                let names = ["日", "一", "二", "三", "四", "五", "六"]
                let joined = days.sorted().map { names[max(0, min(6, $0))] }.joined()
                return prefix + (interval == 1 ? "每周\(joined)" : "每 \(interval) 周(\(joined))")
            }
            return prefix + (interval == 1 ? "每周" : "每 \(interval) 周")
        case .monthly:
            if let md = byMonthday, !md.isEmpty {
                let desc = md.map { $0 == -1 ? "月末" : "\($0)号" }.joined(separator: "、")
                return prefix + (interval == 1 ? "每月\(desc)" : "每 \(interval) 月(\(desc))")
            }
            return prefix + (interval == 1 ? "每月" : "每 \(interval) 月")
        case .yearly:
            return prefix + (interval == 1 ? "每年" : "每 \(interval) 年")
        }
    }
}

// MARK: - 任务实体模型

public enum TaskBucket: String, Codable, Equatable, Sendable {
    case active
    case someday
}

public enum TaskStatus: String, Codable, Equatable, Sendable {
    case pending
    case done
}

public struct SubtaskSummary: Codable, Equatable, Sendable {
    public var done: Int
    public var total: Int

    public init(done: Int = 0, total: Int = 0) {
        self.done = done
        self.total = total
    }
}

public struct ChainInfo: Codable, Equatable, Sendable {
    public var pos: Int
    public var total: Int
    public var lit: [Bool]

    public init(pos: Int, total: Int, lit: [Bool]) {
        self.pos = pos
        self.total = total
        self.lit = lit
    }
}

public struct TaskItem: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var clientTempID: String?
    /// 合成完成日志行关联的真实底层任务 ID（仅内存态，不向服务端编码）
    public var backingTaskID: Int?
    /// 合成完成日志行关联的本地 `completions.id`（用于精准撤销循环任务当次打卡）
    public var completionLogID: Int?
    public var list_id: Int?
    public var parent_id: Int?
    public var prev_id: Int?
    public var chain: ChainInfo?
    public var title: String
    public var notes: String
    public var priority: Int // 0=平常, 1=要紧, 2=急
    public var due_at: String?
    public var plan_at: String?
    public var reminder_at: String?
    public var remind_offset_min: Int?
    public var duration_min: Int?
    public var bucket: TaskBucket
    public var recur: RecurRule?
    public var status: TaskStatus
    public var completed_at: String?
    public var sort_order: Int
    public var deleted_at: String?
    public var list: TaskList?
    public var subtasks: SubtaskSummary
    public var tags: [TaskTag]
    public var streak: Int?
    public var virtualOccurrence: Bool

    public init(
        id: Int,
        clientTempID: String? = nil,
        backingTaskID: Int? = nil,
        completionLogID: Int? = nil,
        list_id: Int? = nil,
        parent_id: Int? = nil,
        prev_id: Int? = nil,
        chain: ChainInfo? = nil,
        title: String,
        notes: String = "",
        priority: Int = 0,
        due_at: String? = nil,
        plan_at: String? = nil,
        reminder_at: String? = nil,
        remind_offset_min: Int? = nil,
        duration_min: Int? = nil,
        bucket: TaskBucket = .active,
        recur: RecurRule? = nil,
        status: TaskStatus = .pending,
        completed_at: String? = nil,
        sort_order: Int = 0,
        deleted_at: String? = nil,
        list: TaskList? = nil,
        subtasks: SubtaskSummary = SubtaskSummary(),
        tags: [TaskTag] = [],
        streak: Int? = nil,
        virtualOccurrence: Bool = false
    ) {
        self.id = id
        self.clientTempID = clientTempID
        self.backingTaskID = backingTaskID
        self.completionLogID = completionLogID
        self.list_id = list_id
        self.parent_id = parent_id
        self.prev_id = prev_id
        self.chain = chain
        self.title = title
        self.notes = notes
        self.priority = priority
        self.due_at = due_at
        self.plan_at = plan_at
        self.reminder_at = reminder_at
        self.remind_offset_min = remind_offset_min
        self.duration_min = duration_min
        self.bucket = bucket
        self.recur = recur
        self.status = status
        self.completed_at = completed_at
        self.sort_order = sort_order
        self.deleted_at = deleted_at
        self.list = list
        self.subtasks = subtasks
        self.tags = tags
        self.streak = streak
        self.virtualOccurrence = virtualOccurrence
    }

    public var isSyntheticCompletionRow: Bool {
        completionLogID != nil
    }

    public var realTaskID: Int {
        backingTaskID ?? id
    }

    public var effectiveISO: String? {
        plan_at ?? due_at
    }

    public var fruitKind: FruitKind? {
        list?.kind.fruit
    }

    enum CodingKeys: String, CodingKey {
        case id, clientTempID, list_id, parent_id, prev_id, chain, title, notes, priority
        case due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket, recur
        case status, completed_at, sort_order, deleted_at, list, subtasks, tags, streak
        case virtualOccurrence = "virtual"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let intID = try? c.decode(Int.self, forKey: .id) {
            self.id = intID
        } else if let strID = try? c.decode(String.self, forKey: .id), let parsed = Int(strID) {
            self.id = parsed
        } else {
            self.id = -abs(UUID().hashValue % 1_000_000) - 1
        }
        self.clientTempID = try? c.decodeIfPresent(String.self, forKey: .clientTempID)
        self.backingTaskID = nil
        self.completionLogID = nil
        self.list_id = try? c.decodeIfPresent(Int.self, forKey: .list_id)
        self.parent_id = try? c.decodeIfPresent(Int.self, forKey: .parent_id)
        self.prev_id = try? c.decodeIfPresent(Int.self, forKey: .prev_id)
        self.chain = try? c.decodeIfPresent(ChainInfo.self, forKey: .chain)
        self.title = (try? c.decode(String.self, forKey: .title)) ?? ""
        self.notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        self.priority = (try? c.decode(Int.self, forKey: .priority)) ?? 0
        self.due_at = try? c.decodeIfPresent(String.self, forKey: .due_at)
        self.plan_at = try? c.decodeIfPresent(String.self, forKey: .plan_at)
        self.reminder_at = try? c.decodeIfPresent(String.self, forKey: .reminder_at)
        self.remind_offset_min = try? c.decodeIfPresent(Int.self, forKey: .remind_offset_min)
        self.duration_min = try? c.decodeIfPresent(Int.self, forKey: .duration_min)
        self.bucket = (try? c.decodeIfPresent(TaskBucket.self, forKey: .bucket)) ?? .active
        self.recur = try? c.decodeIfPresent(RecurRule.self, forKey: .recur)
        self.status = (try? c.decodeIfPresent(TaskStatus.self, forKey: .status)) ?? .pending
        self.completed_at = try? c.decodeIfPresent(String.self, forKey: .completed_at)
        self.sort_order = (try? c.decodeIfPresent(Int.self, forKey: .sort_order)) ?? 0
        self.deleted_at = try? c.decodeIfPresent(String.self, forKey: .deleted_at)
        self.list = try? c.decodeIfPresent(TaskList.self, forKey: .list)
        self.subtasks = (try? c.decodeIfPresent(SubtaskSummary.self, forKey: .subtasks)) ?? SubtaskSummary()
        self.tags = (try? c.decodeIfPresent([TaskTag].self, forKey: .tags)) ?? []
        self.streak = try? c.decodeIfPresent(Int.self, forKey: .streak)
        self.virtualOccurrence = (try? c.decodeIfPresent(Bool.self, forKey: .virtualOccurrence)) ?? false
    }
}

public struct TaskDraft: Codable, Equatable, Sendable {
    public var title: String
    public var notes: String?
    public var list_id: Int?
    public var parent_id: Int?
    public var prev_id: Int?
    public var due_at: String?
    public var plan_at: String?
    public var reminder_at: String?
    public var remind_offset_min: Int?
    public var priority: Int
    public var duration_min: Int?
    public var bucket: TaskBucket?
    public var recur: RecurRule?
    public var tag_ids: [Int]?
    public var tag_names: [String]?

    public init(
        title: String,
        notes: String? = nil,
        list_id: Int? = nil,
        parent_id: Int? = nil,
        prev_id: Int? = nil,
        due_at: String? = nil,
        plan_at: String? = nil,
        reminder_at: String? = nil,
        remind_offset_min: Int? = nil,
        priority: Int = 0,
        duration_min: Int? = nil,
        bucket: TaskBucket? = nil,
        recur: RecurRule? = nil,
        tag_ids: [Int]? = nil,
        tag_names: [String]? = nil
    ) {
        self.title = title
        self.notes = notes
        self.list_id = list_id
        self.parent_id = parent_id
        self.prev_id = prev_id
        self.due_at = due_at
        self.plan_at = plan_at
        self.reminder_at = reminder_at
        self.remind_offset_min = remind_offset_min
        self.priority = priority
        self.duration_min = duration_min
        self.bucket = bucket
        self.recur = recur
        self.tag_ids = tag_ids
        self.tag_names = tag_names
    }
}

// MARK: - 存储模式、用户信息与同步协议模型

public enum StorageMode: String, Codable, CaseIterable, Sendable {
    case standalone
    case online
}

public struct StoredUser: Codable, Equatable, Sendable {
    public var id: Int
    public var username: String
    public var timezone: String?

    public init(id: Int, username: String, timezone: String? = "Asia/Shanghai") {
        self.id = id
        self.username = username
        self.timezone = timezone
    }
}

public struct AuthSession: Codable, Equatable, Sendable {
    public var origin: String
    public var token: String
    public var user: StoredUser
    public var allowPrivateHTTP: Bool

    public init(origin: String, token: String, user: StoredUser, allowPrivateHTTP: Bool = false) {
        self.origin = origin
        self.token = token
        self.user = user
        self.allowPrivateHTTP = allowPrivateHTTP
    }
}

public struct WorkspaceStateResponse: Codable, Equatable, Sendable {
    public var protocolVersion: Int
    public var today: String
    public var user: StoredUser
    public var revisions: [String: Int]

    enum CodingKeys: String, CodingKey {
        case protocolVersion = "protocol"
        case today, user, revisions
    }
}

public enum MutationOp: String, Codable, Equatable, Sendable {
    case taskCreate = "task.create"
    case taskUpdate = "task.update"
    case taskComplete = "task.complete"
    case taskUncomplete = "task.uncomplete"
    case taskSnooze = "task.snooze"
    case taskDelete = "task.delete"
    case focusCreate = "focus.create"
}

public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        self = .null
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    public static func encodeModel<T: Encodable>(_ value: T) -> JSONValue {
        guard let data = try? JSONEncoder().encode(value),
              let decoded = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return .null
        }
        return decoded
    }
}

public enum TargetRef: Codable, Equatable, Sendable {
    case id(Int)
    case temp(String)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) {
            self = .id(i)
        } else {
            self = .temp(try c.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .id(let i): try c.encode(i)
        case .temp(let s): try c.encode(s)
        }
    }
}

public struct MutationItem: Codable, Equatable, Sendable {
    public var mutation_id: String
    public var op: MutationOp
    public var temp_id: String?
    public var target_id: TargetRef?
    public var payload: [String: JSONValue]?
    public var created_at: Double

    public init(
        mutation_id: String = UUID().uuidString.lowercased(),
        op: MutationOp,
        temp_id: String? = nil,
        target_id: TargetRef? = nil,
        payload: [String: JSONValue]? = nil,
        created_at: Double = Date().timeIntervalSince1970 * 1000
    ) {
        self.mutation_id = mutation_id
        self.op = op
        self.temp_id = temp_id
        self.target_id = target_id
        self.payload = payload
        self.created_at = created_at
    }

    public func rewritten(with idMap: [String: Int]) -> MutationItem {
        var copy = self
        if case .temp(let t) = copy.target_id, let mapped = idMap[t] {
            copy.target_id = .id(mapped)
        }
        if var p = copy.payload {
            for key in ["parent_id", "prev_id", "task_id"] {
                if case .string(let s)? = p[key], let mapped = idMap[s] {
                    p[key] = .int(mapped)
                }
            }
            copy.payload = p
        }
        return copy
    }
}

public struct MutationResultItem: Codable, Equatable, Sendable {
    public var mutation_id: String
    public var status: Int
    public var ok: Bool
    public var entity_id: Int?
    public var error: String?
    public var data: [String: JSONValue]?
}

public struct SyncPushResponse: Codable, Equatable, Sendable {
    public var results: [MutationResultItem]
    public var id_map: [String: Int]
}

public struct SyncDeleteRecord: Codable, Equatable, Sendable {
    public var entity: String
    public var id: Int

    public init(entity: String, id: Int) {
        self.entity = entity
        self.id = id
    }
}

public struct RemoteCalendarSubscription: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var url: String
    public var name: String
    public var color: String
    public var last_fetched_at: String?
    public var last_error: String?
    public var created_at: String?

    public init(
        id: Int,
        url: String,
        name: String,
        color: String = "#C8362B",
        last_fetched_at: String? = nil,
        last_error: String? = nil,
        created_at: String? = nil
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.color = color
        self.last_fetched_at = last_fetched_at
        self.last_error = last_error
        self.created_at = created_at
    }
}

public struct SyncUpsertPayload: Codable, Equatable, Sendable {
    public var tasks: [TaskItem]?
    public var lists: [TaskList]?
    public var tags: [TaskTag]?
    public var cal_subs: [RemoteCalendarSubscription]?

    public init(
        tasks: [TaskItem]? = nil,
        lists: [TaskList]? = nil,
        tags: [TaskTag]? = nil,
        cal_subs: [RemoteCalendarSubscription]? = nil
    ) {
        self.tasks = tasks
        self.lists = lists
        self.tags = tags
        self.cal_subs = cal_subs
    }
}

public struct SyncPullResponse: Codable, Equatable, Sendable {
    public var epoch: Int
    public var next_seq: Int
    public var has_more: Bool
    public var full_reset: Bool
    public var today: String
    public var revisions: [String: Int]
    public var upserts: SyncUpsertPayload
    public var deletes: [SyncDeleteRecord]

    public init(
        epoch: Int = 1,
        next_seq: Int = 0,
        has_more: Bool = false,
        full_reset: Bool = false,
        today: String = "",
        revisions: [String: Int] = [:],
        upserts: SyncUpsertPayload = SyncUpsertPayload(),
        deletes: [SyncDeleteRecord] = []
    ) {
        self.epoch = epoch
        self.next_seq = next_seq
        self.has_more = has_more
        self.full_reset = full_reset
        self.today = today
        self.revisions = revisions
        self.upserts = upserts
        self.deletes = deletes
    }
}

// MARK: - 单机快照与服务端 `guoqian-backup-v1` 双向兼容备份模型

public struct CompletionLogItem: Codable, Equatable, Sendable {
    public var id: Int
    public var task_id: Int
    public var task_title: String
    public var list_kind: ListKind
    public var completed_at: String
    public var previous_due_at: String?

    public init(
        id: Int,
        task_id: Int,
        task_title: String,
        list_kind: ListKind,
        completed_at: String,
        previous_due_at: String? = nil
    ) {
        self.id = id
        self.task_id = task_id
        self.task_title = task_title
        self.list_kind = list_kind
        self.completed_at = completed_at
        self.previous_due_at = previous_due_at
    }
}

public struct StandaloneBackupSnapshot: Codable, Equatable, Sendable {
    public var version: Int
    public var exported_at: String
    public var timezone: String
    public var lists: [TaskList]
    public var tags: [TaskTag]
    public var tasks: [TaskItem]
    public var completions: [CompletionLogItem]
    public var countdowns: [CountdownItem]?
    public var calendar_subscriptions: [CalendarSubscription]?
    public var daily_reviews: [DailyReviewRecord]?

    public init(
        version: Int = 3,
        exported_at: String,
        timezone: String,
        lists: [TaskList],
        tags: [TaskTag],
        tasks: [TaskItem],
        completions: [CompletionLogItem],
        countdowns: [CountdownItem]? = nil,
        calendar_subscriptions: [CalendarSubscription]? = nil,
        daily_reviews: [DailyReviewRecord]? = nil
    ) {
        self.version = version
        self.exported_at = exported_at
        self.timezone = timezone
        self.lists = lists
        self.tags = tags
        self.tasks = tasks
        self.completions = completions
        self.countdowns = countdowns
        self.calendar_subscriptions = calendar_subscriptions
        self.daily_reviews = daily_reviews
    }
}

// MARK: - v2.2.0 「灵犀理签」倒数日、科学四象限、外部日历 ICS 订阅、AI 拟签与夕拾复盘模型

public enum CountdownRecurrence: String, Codable, CaseIterable, Equatable, Sendable {
    case none
    case yearly

    public var label: String {
        switch self {
        case .none: return "仅一次"
        case .yearly: return "每年重复"
        }
    }
}

public struct CountdownItem: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var target_ymd: String
    public var recurrence: CountdownRecurrence
    public var fruit_kind: FruitKind
    public var is_pinned: Bool
    public var notes: String
    public var sort_order: Int
    public var deleted_at: String?
    public var updated_at: String

    public init(
        id: Int,
        title: String,
        target_ymd: String,
        recurrence: CountdownRecurrence = .none,
        fruit_kind: FruitKind = .tanghulu,
        is_pinned: Bool = true,
        notes: String = "",
        sort_order: Int = 0,
        deleted_at: String? = nil,
        updated_at: String = ""
    ) {
        self.id = id
        self.title = title
        self.target_ymd = target_ymd
        self.recurrence = recurrence
        self.fruit_kind = fruit_kind
        self.is_pinned = is_pinned
        self.notes = notes
        self.sort_order = sort_order
        self.deleted_at = deleted_at
        self.updated_at = updated_at
    }

    /// 针对 `yearly` 生日/周年纪念日自动滚算当年度或下一年度有效目标日（自动处理闰年 02-29 -> 平年 02-28）
    public func resolvedTargetYMD(from todayYMD: String) -> String {
        guard recurrence == .yearly,
              let (_, tm, td) = TimeZoneHelper.parseYMD(target_ymd),
              let (cy, _, _) = TimeZoneHelper.parseYMD(todayYMD) else {
            return target_ymd
        }
        let thisYearClampedDay = min(td, TimeZoneHelper.daysInMonth(year: cy, month: tm))
        let candidate = String(format: "%04d-%02d-%02d", cy, tm, thisYearClampedDay)
        if candidate >= todayYMD {
            return candidate
        }
        let nextYear = cy + 1
        let nextYearClampedDay = min(td, TimeZoneHelper.daysInMonth(year: nextYear, month: tm))
        return String(format: "%04d-%02d-%02d", nextYear, tm, nextYearClampedDay)
    }

    /// 距离 `todayYMD` 的天数差：正数 = 倒数还有 N 天，0 = 就在今天，负数 = 已过去 |N| 天
    public func daysDelta(from todayYMD: String) -> Int {
        let resolved = resolvedTargetYMD(from: todayYMD)
        return TimeZoneHelper.diffDays(from: todayYMD, to: resolved)
    }

    public func badgeSummary(from todayYMD: String) -> String {
        let delta = daysDelta(from: todayYMD)
        if delta > 0 {
            return "距离「\(title)」还有 \(delta) 天"
        } else if delta == 0 {
            return "今天是「\(title)」"
        } else {
            return "「\(title)」已过 \(-delta) 天"
        }
    }
}

public struct CalendarSubscription: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var remote_id: Int?
    public var url: String
    public var name: String
    public var color: String
    public var raw_ics_cache: String?
    public var last_fetched_at: String?
    public var last_error: String?
    public var created_at: String

    public init(
        id: Int,
        remote_id: Int? = nil,
        url: String,
        name: String,
        color: String = "#C8362B",
        raw_ics_cache: String? = nil,
        last_fetched_at: String? = nil,
        last_error: String? = nil,
        created_at: String = ""
    ) {
        self.id = id
        self.remote_id = remote_id
        self.url = url
        self.name = name
        self.color = color
        self.raw_ics_cache = raw_ics_cache
        self.last_fetched_at = last_fetched_at
        self.last_error = last_error
        self.created_at = created_at
    }
}

public struct SubscribedCalendarEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sub_id: Int
    public var source_name: String
    public var color: String
    public var summary: String
    public var start_iso: String
    public var end_iso: String
    public var all_day: Bool

    public init(
        id: String? = nil,
        sub_id: Int,
        source_name: String,
        color: String,
        summary: String,
        start_iso: String,
        end_iso: String,
        all_day: Bool
    ) {
        self.sub_id = sub_id
        self.source_name = source_name
        self.color = color
        self.summary = summary
        self.start_iso = start_iso
        self.end_iso = end_iso
        self.all_day = all_day
        self.id = id ?? "\(sub_id):\(start_iso):\(summary)"
    }
}

public struct DailyReviewRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day_ymd }
    public var day_ymd: String
    public var reflection_text: String
    public var completed_count: Int
    public var focus_minutes: Int
    public var deferred_count: Int
    public var updated_at: String

    public init(
        day_ymd: String,
        reflection_text: String,
        completed_count: Int = 0,
        focus_minutes: Int = 0,
        deferred_count: Int = 0,
        updated_at: String = ""
    ) {
        self.day_ymd = day_ymd
        self.reflection_text = reflection_text
        self.completed_count = completed_count
        self.focus_minutes = focus_minutes
        self.deferred_count = deferred_count
        self.updated_at = updated_at
    }
}

public enum EisenhowerQuadrant: String, Codable, CaseIterable, Identifiable, Sendable {
    case urgentImportant
    case notUrgentImportant
    case urgentNotImportant
    case routine

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .urgentImportant: return "重要且紧急"
        case .notUrgentImportant: return "重要不紧急"
        case .urgentNotImportant: return "紧急不重要"
        case .routine: return "不急不重要"
        }
    }

    public var subtitle: String {
        switch self {
        case .urgentImportant: return "马上先做"
        case .notUrgentImportant: return "安排时间做"
        case .urgentNotImportant: return "顺手快办"
        case .routine: return "有空再做"
        }
    }

    public var representativeFruit: FruitKind {
        switch self {
        case .urgentImportant: return .tanghulu
        case .notUrgentImportant: return .tennis
        case .urgentNotImportant: return .lemon
        case .routine: return .bread
        }
    }

    public static func classify(task: TaskItem, todayYMD: String, in tz: TimeZone) -> EisenhowerQuadrant {
        let isImportant = task.priority >= 1 || task.fruitKind == .tanghulu
        let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz)
        let dueYMD = TimeZoneHelper.ymd(of: task.due_at, in: tz)
        let isOverdue = (effYMD != nil && effYMD! < todayYMD)
        let hasHardDeadlineToday = (task.recur == nil && dueYMD != nil && dueYMD! <= todayYMD)
        let isUrgent = task.priority >= 2 || isOverdue || hasHardDeadlineToday
        switch (isUrgent, isImportant) {
        case (true, true): return .urgentImportant
        case (false, true): return .notUrgentImportant
        case (true, false): return .urgentNotImportant
        case (false, false): return .routine
        }
    }
}

public enum AiProtocolKind: String, Codable, CaseIterable, Equatable, Sendable {
    case openai
    case anthropic

    public var label: String {
        switch self {
        case .openai: return "OpenAI 兼容"
        case .anthropic: return "Anthropic"
        }
    }
}

public enum AiProviderPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case deepSeek
    case qwen
    case moonshot
    case openAI
    case localOllama
    case anthropic
    case custom

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .deepSeek: return "DeepSeek"
        case .qwen: return "通义千问"
        case .moonshot: return "Kimi"
        case .openAI: return "OpenAI"
        case .localOllama: return "本地 Ollama"
        case .anthropic: return "Claude (Anthropic)"
        case .custom: return "自定义接口"
        }
    }

    public var defaultProtocol: AiProtocolKind {
        self == .anthropic ? .anthropic : .openai
    }

    public var defaultBaseURL: String {
        switch self {
        case .deepSeek: return "https://api.deepseek.com/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .moonshot: return "https://api.moonshot.cn/v1"
        case .openAI: return "https://api.openai.com/v1"
        case .localOllama: return "http://127.0.0.1:11434/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .custom: return "https://api.openai.com/v1"
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepSeek: return "deepseek-chat"
        case .qwen: return "qwen-plus"
        case .moonshot: return "moonshot-v1-8k"
        case .openAI: return "gpt-4o-mini"
        case .localOllama: return "qwen2.5:7b"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .custom: return "gpt-4o-mini"
        }
    }
}

public struct AiProviderConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var preset: AiProviderPreset
    public var protocolKind: AiProtocolKind
    public var baseURL: String
    public var model: String
    public var temperature: Double?

    public init(
        enabled: Bool = false,
        preset: AiProviderPreset = .deepSeek,
        protocolKind: AiProtocolKind = .openai,
        baseURL: String = "https://api.deepseek.com/v1",
        model: String = "deepseek-chat",
        temperature: Double? = 0.2
    ) {
        self.enabled = enabled
        self.preset = preset
        self.protocolKind = protocolKind
        self.baseURL = baseURL
        self.model = model
        self.temperature = temperature
    }
}

public struct ProposedTaskDraft: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var selected: Bool
    public var title: String
    public var fruitKind: FruitKind?
    public var listId: Int?
    public var planISO: String?
    public var dueISO: String?
    public var reminderISO: String?
    public var remindOffsetMin: Int?
    public var durationMin: Int?
    public var priority: Int
    public var tagNames: [String]
    public var subtasks: [String]

    public init(
        id: String = UUID().uuidString,
        selected: Bool = true,
        title: String,
        fruitKind: FruitKind? = nil,
        listId: Int? = nil,
        planISO: String? = nil,
        dueISO: String? = nil,
        reminderISO: String? = nil,
        remindOffsetMin: Int? = nil,
        durationMin: Int? = nil,
        priority: Int = 0,
        tagNames: [String] = [],
        subtasks: [String] = []
    ) {
        self.id = id
        self.selected = selected
        self.title = title
        self.fruitKind = fruitKind
        self.listId = listId
        self.planISO = planISO
        self.dueISO = dueISO
        self.reminderISO = reminderISO
        self.remindOffsetMin = remindOffsetMin
        self.durationMin = durationMin
        self.priority = priority
        self.tagNames = tagNames
        self.subtasks = subtasks
    }
}

public struct DecomposeStepItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var selected: Bool
    public var title: String
    public var durationMin: Int?

    public init(
        id: String = UUID().uuidString,
        selected: Bool = true,
        title: String,
        durationMin: Int? = nil
    ) {
        self.id = id
        self.selected = selected
        self.title = title
        self.durationMin = durationMin
    }
}

public struct DailyPlanSlot: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var selected: Bool
    public var taskId: Int?
    public var title: String
    public var startHM: String
    public var endHM: String
    public var reason: String

    public init(
        id: String = UUID().uuidString,
        selected: Bool = true,
        taskId: Int? = nil,
        title: String,
        startHM: String,
        endHM: String,
        reason: String = ""
    ) {
        self.id = id
        self.selected = selected
        self.taskId = taskId
        self.title = title
        self.startHM = startHM
        self.endHM = endHM
        self.reason = reason
    }
}

// MARK: - v2.3.0 「四果百戏 · 专属微工坊」跨端领域模型

/// 糖葫芦「收签陈列架」已完结项目签/延续链签记录
public struct SealedSkewerRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var sealedYMD: String
    public var berryCount: Int
    public var isChain: Bool

    public init(id: Int, title: String, sealedYMD: String, berryCount: Int, isChain: Bool = false) {
        self.id = id
        self.title = title
        self.sealedYMD = sealedYMD
        self.berryCount = max(1, berryCount)
        self.isChain = isChain
    }
}

/// 网球 14 日对打轨迹单格状态
public enum VolleyCellState: String, Codable, Equatable, Sendable {
    case returned     // 当日已挥拍回球（实色小网球）
    case pendingToday // 今日待接发球（线稿网球）
    case missed       // 过往排期漏球（淡墨虚环）
    case rest         // 非发球休息日（球场细点）
}

/// 网球「一键发球定拍器」四档预设
public enum TennisServePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case daily
    case weekdayMonFri
    case cnWorkday
    case weeklySameDay

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .daily: return "每天"
        case .weekdayMonFri: return "工作日"
        case .cnWorkday: return "法定工作日"
        case .weeklySameDay: return "每周"
        }
    }

    public func makeRule(referenceYMD: String) -> RecurRule {
        switch self {
        case .daily:
            return RecurRule(freq: .daily, interval: 1)
        case .weekdayMonFri:
            return RecurRule(freq: .weekly, interval: 1, byWeekday: [1, 2, 3, 4, 5])
        case .cnWorkday:
            return RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday)
        case .weeklySameDay:
            let dow = TimeZoneHelper.daysFromYMD(referenceYMD).map(TimeZoneHelper.weekday0Sun(forDays:)) ?? 1
            return RecurRule(freq: .weekly, interval: 1, byWeekday: [dow])
        }
    }
}

/// 网球对打球场单条循环任务 14 日轨迹与下次发球快照
public struct TennisCourtItemSnapshot: Equatable, Identifiable, Sendable {
    public var id: Int { task.realTaskID }
    public var task: TaskItem
    public var cells14Days: [VolleyCellState]
    public var dayYMDs14: [String]
    public var nextServeLabel: String
    public var currentRally: Int
    public var isReturnedToday: Bool

    public init(
        task: TaskItem,
        cells14Days: [VolleyCellState],
        dayYMDs14: [String],
        nextServeLabel: String,
        currentRally: Int,
        isReturnedToday: Bool
    ) {
        self.task = task
        self.cells14Days = cells14Days
        self.dayYMDs14 = dayYMDs14
        self.nextServeLabel = nextServeLabel
        self.currentRally = currentRally
        self.isReturnedToday = isReturnedToday
    }
}

/// 面包三炉烘焙托盘时段分炉
public enum BreadOvenBatch: String, Codable, CaseIterable, Identifiable, Sendable {
    case morningOven // 早炉 05:00–11:59
    case noonOven    // 午炉 12:00–17:59
    case eveningOven // 晚炉 18:00–23:59 及全天口粮

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morningOven: return "上午"
        case .noonOven: return "下午"
        case .eveningOven: return "晚上与全天"
        }
    }

    public var subtitle: String {
        switch self {
        case .morningOven: return "05:00–11:59"
        case .noonOven: return "12:00–17:59"
        case .eveningOven: return "18:00–23:59 及不限时间"
        }
    }

    public static func classify(task: TaskItem, in tz: TimeZone) -> BreadOvenBatch {
        guard let iso = task.effectiveISO,
              let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: tz) else {
            return .eveningOven
        }
        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
        if wp.hour == 0 && wp.minute == 0 {
            return .eveningOven
        }
        if wp.hour >= 5 && wp.hour < 12 {
            return .morningOven
        }
        if wp.hour >= 12 && wp.hour < 18 {
            return .noonOven
        }
        return .eveningOven
    }
}

/// 面包烘焙坊三款「日常口粮配方」预设
public enum BreadStaplePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case morningWater
    case noonEyeRest
    case eveningDeskZero

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morningWater: return "喝杯温水，看看今日计划"
        case .noonEyeRest: return "午后远眺休息 5 分钟"
        case .eveningDeskZero: return "睡前随手整理桌面"
        }
    }

    public var defaultClock: (hour: Int, minute: Int) {
        switch self {
        case .morningWater: return (8, 30)
        case .noonEyeRest: return (14, 30)
        case .eveningDeskZero: return (21, 30)
        }
    }

    public var batchLabel: String {
        switch self {
        case .morningWater: return "上午 08:30"
        case .noonEyeRest: return "下午 14:30"
        case .eveningDeskZero: return "晚上 21:30"
        }
    }
}

/// 面包三炉烘焙坊整页派生快照
public struct BreadBakerySnapshot: Equatable, Sendable {
    public var maxDailyStreak: Int
    public var sliceLitCount: Int
    public var totalBakedLoaves: Int
    public var morningTasks: [TaskItem]
    public var noonTasks: [TaskItem]
    public var eveningTasks: [TaskItem]

    public init(
        maxDailyStreak: Int = 0,
        sliceLitCount: Int = 0,
        totalBakedLoaves: Int = 0,
        morningTasks: [TaskItem] = [],
        noonTasks: [TaskItem] = [],
        eveningTasks: [TaskItem] = []
    ) {
        self.maxDailyStreak = maxDailyStreak
        self.sliceLitCount = min(7, max(0, sliceLitCount))
        self.totalBakedLoaves = max(0, totalBakedLoaves)
        self.morningTasks = morningTasks
        self.noonTasks = noonTasks
        self.eveningTasks = eveningTasks
    }
}

/// 柠檬鲜榨破冰台全局酸度计快照
public struct LemonAciditySnapshot: Equatable, Sendable {
    public var totalAcidDegrees: Int
    public var sourTaskCount: Int
    public var oldestSourTaskTitle: String?
    public var oldestOverdueDays: Int
    public var levelLabel: String
    public var sortedSourTasks: [TaskItem]

    public init(
        totalAcidDegrees: Int = 0,
        sourTaskCount: Int = 0,
        oldestSourTaskTitle: String? = nil,
        oldestOverdueDays: Int = 0,
        levelLabel: String = "没有过期事项",
        sortedSourTasks: [TaskItem] = []
    ) {
        self.totalAcidDegrees = max(0, totalAcidDegrees)
        self.sourTaskCount = max(0, sourTaskCount)
        self.oldestSourTaskTitle = oldestSourTaskTitle
        self.oldestOverdueDays = max(0, oldestOverdueDays)
        self.levelLabel = levelLabel
        self.sortedSourTasks = sortedSourTasks
    }
}
