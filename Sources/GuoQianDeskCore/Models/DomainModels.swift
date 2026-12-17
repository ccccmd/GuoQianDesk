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
        case .tanghulu: return "糖葫芦 · 项目串"
        case .tennis: return "网球 · 循环"
        case .bread: return "面包 · 日常"
        case .lemon: return "柠檬 · 酸"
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
        case .tanghulu: return "把一件大事拆成几颗小果，串在一根签上"
        case .tennis: return "来回对打的循环事：每天、每周、每月"
        case .bread: return "日常例行的口粮，每天照做就是新鲜出炉"
        case .lemon: return "拖了很久的酸任务，越放越酸，早点挤掉"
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
        if let f = kind.fruit { return f.label }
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
    public var due_at: String?
    public var plan_at: String?
    public var reminder_at: String?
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
        due_at: String? = nil,
        plan_at: String? = nil,
        reminder_at: String? = nil,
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
        self.due_at = due_at
        self.plan_at = plan_at
        self.reminder_at = reminder_at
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
}

public struct SyncUpsertPayload: Codable, Equatable, Sendable {
    public var tasks: [TaskItem]?
    public var lists: [TaskList]?
    public var tags: [TaskTag]?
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

    public init(
        version: Int = 1,
        exported_at: String,
        timezone: String,
        lists: [TaskList],
        tags: [TaskTag],
        tasks: [TaskItem],
        completions: [CompletionLogItem]
    ) {
        self.version = version
        self.exported_at = exported_at
        self.timezone = timezone
        self.lists = lists
        self.tags = tags
        self.tasks = tasks
        self.completions = completions
    }
}
