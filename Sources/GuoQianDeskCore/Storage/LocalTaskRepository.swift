import Foundation
import SQLite3

/// 本地 SQLite 仓储（v1.0.1 审计加固版）：
/// - 全部写语句强制经过 `SQLiteDatabase.stepDone` 校验；
/// - 根除勾选撤销幽灵副本（`uncompleteTask` 自动清理 `completions`、恢复循环 `previous_due_at` 并级联还原随父同完的子任务）；
/// - 查询 `completions` 时自动过滤已软删任务，杜绝软删后借尸还魂；
/// - `completeOutboxPush` 完整迁移 `task_tags` / `completions` 关联，根治带标签任务主键晋升外键失败；
/// - Outbox 支持 `is_permanent_error` 永久错误隔离与一键改存收集箱重试 / 放弃；
/// - `importSnapshot` 完整恢复 `completions`，并支持直接导入服务端 `/api/v1/export/data`（`guoqian-backup-v1`）JSON 备份。
public final class LocalTaskRepository: @unchecked Sendable {
    public struct CalendarCellDot: Equatable, Identifiable, Sendable {
        public let id: String
        public let listKind: ListKind
        public let colorHex: String
        public let isDone: Bool
        public let title: String

        public init(id: String, listKind: ListKind, colorHex: String, isDone: Bool, title: String) {
            self.id = id
            self.listKind = listKind
            self.colorHex = colorHex
            self.isDone = isDone
            self.title = title
        }
    }

    public struct DaySummary: Equatable, Sendable {
        public let ymd: String
        public let dots: [CalendarCellDot]
        public let doneCount: Int
        public let pendingCount: Int

        public init(ymd: String, dots: [CalendarCellDot], doneCount: Int, pendingCount: Int) {
            self.ymd = ymd
            self.dots = dots
            self.doneCount = doneCount
            self.pendingCount = pendingCount
        }
    }

    public struct CompleteOutcome: Equatable, Sendable {
        public let updatedTask: TaskItem
        public let previousDueAt: String?
        public let previousPlanAt: String?
        public let previousStatus: TaskStatus
        public let previousCompletedAt: String?
        public let completionRowID: Int?
        public let allSubtasksJustCleared: Bool
    }

    public struct DeletedTrashItem: Equatable, Identifiable, Sendable {
        public let id: Int
        public let title: String
        public let listName: String?
        public let listColor: String?
        public let fruitKind: FruitKind?
        public let deletedAt: String
        public let subtaskCount: Int

        public init(
            id: Int,
            title: String,
            listName: String?,
            listColor: String?,
            fruitKind: FruitKind?,
            deletedAt: String,
            subtaskCount: Int
        ) {
            self.id = id
            self.title = title
            self.listName = listName
            self.listColor = listColor
            self.fruitKind = fruitKind
            self.deletedAt = deletedAt
            self.subtaskCount = subtaskCount
        }
    }

    public struct StoredOutboxRow: Sendable {
        public let seq: Int
        public let item: MutationItem
        public let lastError: String?
        public let isPermanentError: Bool
    }

    public static let permanentHTTPStatuses: Set<Int> = [400, 403, 404, 409, 410, 413, 422, 424]

    public let db: SQLiteDatabase
    private static let tagPalette = ["#C8362B", "#F2C14E", "#BDD232", "#B98A4A", "#62712E"]

    public init(db: SQLiteDatabase, seedStarterDataIfEmpty: Bool = false) throws {
        self.db = db
        try ensureDefaultFruitLists()
        if seedStarterDataIfEmpty {
            try seedWelcomeTasksIfFirstLaunch()
        }
        try upgradeLegacySeedCopyIfNeeded()
    }

    // MARK: - 元数据键值存取

    public func getMeta(_ key: String) -> String? {
        try? db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT value FROM kv_meta WHERE key = ?;")
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, key)
            if sqlite3_step(stmt) == SQLITE_ROW {
                return SQLiteDatabase.colString(stmt, 0)
            }
            return nil
        }
    }

    public func setMeta(_ key: String, value: String?) throws {
        try db.performSync { conn in
            if let val = value {
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT INTO kv_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, key)
                SQLiteDatabase.bindText(stmt, index: 2, val)
                try SQLiteDatabase.stepDone(stmt, conn, context: "写入配置 \(key)")
            } else {
                let stmt = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM kv_meta WHERE key = ?;")
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, key)
                try SQLiteDatabase.stepDone(stmt, conn, context: "删除配置 \(key)")
            }
        }
    }

    // MARK: - 默认四果清单与新手引导种子

    public func ensureDefaultFruitLists() throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        let legacyDefaultNames: [FruitKind: Set<String>] = [
            .tanghulu: ["糖葫芦", "糖葫芦 · 项目", "项目串"],
            .tennis: ["网球", "网球 · 循环", "循环"],
            .bread: ["面包", "面包 · 日常"],
            .lemon: ["柠檬", "柠檬 · 逾期"]
        ]
        try db.inTransaction { conn in
            for fruit in FruitKind.allCases {
                let check = try SQLiteDatabase.prepare(conn, sql: "SELECT id, name FROM lists WHERE kind = ? LIMIT 1;")
                defer { sqlite3_finalize(check) }
                SQLiteDatabase.bindText(check, index: 1, fruit.rawValue)
                if sqlite3_step(check) != SQLITE_ROW {
                    let ins = try SQLiteDatabase.prepare(
                        conn,
                        sql: "INSERT INTO lists (name, kind, color, sort_order, updated_at) VALUES (?, ?, ?, ?, ?);"
                    )
                    defer { sqlite3_finalize(ins) }
                    SQLiteDatabase.bindText(ins, index: 1, fruit.defaultListName)
                    SQLiteDatabase.bindText(ins, index: 2, fruit.rawValue)
                    SQLiteDatabase.bindText(ins, index: 3, fruit.defaultColorHex)
                    SQLiteDatabase.bindInt(ins, index: 4, fruit.sortRank)
                    SQLiteDatabase.bindText(ins, index: 5, nowISO)
                    try SQLiteDatabase.stepDone(ins, conn, context: "种入默认四果清单 \(fruit.rawValue)")
                } else if let lid = SQLiteDatabase.colInt(check, 0),
                          let existingName = SQLiteDatabase.colString(check, 1),
                          legacyDefaultNames[fruit]?.contains(existingName) == true {
                    let upd = try SQLiteDatabase.prepare(conn, sql: "UPDATE lists SET name = ? WHERE id = ?;")
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, fruit.defaultListName)
                    SQLiteDatabase.bindInt(upd, index: 2, lid)
                    try SQLiteDatabase.stepDone(upd, conn, context: "升级默认四果清单名称 \(fruit.rawValue)")
                }
            }
        }
    }

    /// 仅针对未曾被用户改动的出厂内置引导示例词条做一次性通俗化迁移，绝不触碰任何用户自建或改写过的任务
    private func upgradeLegacySeedCopyIfNeeded() throws {
        if getMeta("plain_copy_migrated_v241") == "1" { return }
        let titleMigrations: [(old: String, new: String)] = [
            ("熟悉果签桌面端「四果折笺」", "欢迎使用果签"),
            ("欢迎使用果签桌面端", "欢迎使用果签"),
            ("点一下左侧果子落印，顶部竹签同步亮起", "点一下左侧图标完成待办，上方进度条会同步点亮"),
            ("拉开顶部宋锦拉链，体验 25 分钟心流专注", "点开右上角专注按钮，试试 25 分钟专注倒计时"),
            ("晨间一杯温水与桌面理签", "早上喝杯温水，看看今天的安排"),
            ("傍晚 30 分钟有氧散步或挥拍", "傍晚 30 分钟散步或运动"),
            ("整理拖了两天的桌面下载夹（试试橡皮擦删除）", "整理桌面下载文件夹（点击任务可编辑或改期）")
        ]
        try db.inTransaction { conn in
            for pair in titleMigrations {
                let stmt = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET title = ? WHERE title = ?;")
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, pair.new)
                SQLiteDatabase.bindText(stmt, index: 2, pair.old)
                try SQLiteDatabase.stepDone(stmt, conn, context: "升级内置引导词条")
            }
        }
        try setMeta("plain_copy_migrated_v241", value: "1")
    }

    private func seedWelcomeTasksIfFirstLaunch() throws {
        if getMeta("welcome_seeded_v1") == "1" { return }
        let existingCount: Int = (try? db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COUNT(*) FROM tasks;")
            defer { sqlite3_finalize(stmt) }
            return sqlite3_step(stmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(stmt, 0) ?? 0) : 0
        }) ?? 0

        if existingCount == 0 {
            let tz = TimeZone.current
            let parts = TimeZoneHelper.wallParts(of: Date(), in: tz)
            let lists = try fetchLists(todayYMD: parts.ymd, in: tz)
            let hawID = lists.first(where: { $0.kind == .tanghulu })?.id
            let tennisID = lists.first(where: { $0.kind == .tennis })?.id
            let breadID = lists.first(where: { $0.kind == .bread })?.id

            let todayMorning = TimeZoneHelper.formatISO(
                TimeZoneHelper.instant(year: parts.year, month: parts.month, day: parts.day, hour: 10, minute: 0, in: tz)
            )
            let todayAfternoon = TimeZoneHelper.formatISO(
                TimeZoneHelper.instant(year: parts.year, month: parts.month, day: parts.day, hour: 15, minute: 30, in: tz)
            )
            let yesterdayISO = TimeZoneHelper.formatISO(
                TimeZoneHelper.instant(year: parts.year, month: parts.month, day: parts.day, hour: 18, minute: 0, in: tz)
                    .addingTimeInterval(-86_400 * 2)
            )

            let project = try createTask(
                draft: TaskDraft(
                    title: "欢迎使用果签",
                    notes: "点右上角展开窗口，即可查看日历与不同类别的待办",
                    list_id: hawID,
                    plan_at: todayAfternoon,
                    priority: 1,
                    tag_names: ["果签"]
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(title: "点一下左侧图标完成待办，上方进度条会同步点亮", list_id: hawID, parent_id: project.id),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(title: "点开右上角专注按钮，试试 25 分钟专注倒计时", list_id: hawID, parent_id: project.id),
                in: tz
            )
            // 正交化分类：所有周期重复习惯统一归入「网球」，单次当日生活琐事归入「面包」，「柠檬」仅作智能逾期透镜不直接绑定 list_id
            _ = try createTask(
                draft: TaskDraft(
                    title: "早上喝杯温水，看看今天的安排",
                    list_id: tennisID,
                    due_at: todayMorning,
                    recur: RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: todayMorning)
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(
                    title: "上午买份新鲜水果或整理桌面",
                    list_id: breadID,
                    plan_at: todayMorning
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(
                    title: "傍晚 30 分钟散步或运动",
                    list_id: tennisID,
                    due_at: todayAfternoon,
                    duration_min: 30,
                    recur: RecurrenceEngine.withAnchor(RecurRule(freq: .weekly, interval: 1, byWeekday: [1, 3, 5]), dueISO: todayAfternoon),
                    tag_names: ["运动"]
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(
                    title: "整理桌面下载文件夹（点击任务可编辑或改期）",
                    list_id: breadID,
                    due_at: yesterdayISO,
                    priority: 0
                ),
                in: tz
            )
        }
        try setMeta("welcome_seeded_v1", value: "1")
    }

    // MARK: - 清单与标签查询（严守 `AGENTS.md` 今日待办唯一计数口径）

    public func fetchLists(todayYMD: String, in tz: TimeZone) throws -> [TaskList] {
        // 仅扫描未删除顶层 active 待办（跳过全部历史已完成任务与标签/延续链解码）
        return try db.performSync { conn in
            struct PendingStub {
                let listID: Int?
                let planAt: String?
                let dueAt: String?
            }
            var pendingTasks: [PendingStub] = []
            let pStmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT list_id, plan_at, due_at
                FROM tasks
                WHERE deleted_at IS NULL AND parent_id IS NULL AND status = 'pending' AND bucket = 'active';
                """
            )
            defer { sqlite3_finalize(pStmt) }
            while sqlite3_step(pStmt) == SQLITE_ROW {
                pendingTasks.append(PendingStub(
                    listID: SQLiteDatabase.colInt(pStmt, 0),
                    planAt: SQLiteDatabase.colString(pStmt, 1),
                    dueAt: SQLiteDatabase.colString(pStmt, 2)
                ))
            }

            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, name, kind, color, sort_order FROM lists ORDER BY sort_order ASC, id ASC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [TaskList] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = SQLiteDatabase.colInt(stmt, 0) ?? 0
                let name = SQLiteDatabase.colString(stmt, 1) ?? ""
                let kindRaw = SQLiteDatabase.colString(stmt, 2) ?? "custom"
                let kind = ListKind(rawValue: kindRaw) ?? .custom
                let color = SQLiteDatabase.colString(stmt, 3) ?? "#86632F"
                let sortOrder = SQLiteDatabase.colInt(stmt, 4) ?? 0

                // `AGENTS.md` 铁律：都是「今天页面上的待办」（排除 `ymd > todayYMD` 的未来待办），各行合计等于今天待办总数
                let count: Int
                if kind == .lemon {
                    count = pendingTasks.filter { t in
                        let pYMD = TimeZoneHelper.ymd(of: t.planAt, in: tz)
                        let dYMD = TimeZoneHelper.ymd(of: t.dueAt, in: tz)
                        let effYMD = pYMD ?? dYMD
                        if let e = effYMD, e < todayYMD {
                            return true // 全部已逾期归入柠檬
                        }
                        if t.listID == id {
                            if pYMD == nil && dYMD == nil { return true }
                            if let p = pYMD, p <= todayYMD { return true }
                            if let d = dYMD, d <= todayYMD { return true }
                        }
                        return false
                    }.count
                } else {
                    count = pendingTasks.filter { t in
                        guard t.listID == id else { return false }
                        let pYMD = TimeZoneHelper.ymd(of: t.planAt, in: tz)
                        let dYMD = TimeZoneHelper.ymd(of: t.dueAt, in: tz)
                        let effYMD = pYMD ?? dYMD
                        if let e = effYMD, e < todayYMD {
                            return false // 已逾期的只记在柠檬行，绝不双计
                        }
                        if pYMD == nil && dYMD == nil { return true }
                        if let p = pYMD, p <= todayYMD { return true }
                        if let d = dYMD, d <= todayYMD { return true }
                        return false
                    }.count
                }
                out.append(TaskList(id: id, name: name, kind: kind, color: color, sort_order: sortOrder, pending_count: count))
            }
            return out
        }
    }

    public func createCustomList(name: String, color: String = "#C8362B", explicitID: Int? = nil) throws -> TaskList {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let nowISO = TimeZoneHelper.formatISO(Date())
        return try db.inTransaction { conn in
            let maxOrderStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COALESCE(MAX(sort_order), 4) + 1 FROM lists;")
            defer { sqlite3_finalize(maxOrderStmt) }
            let nextOrder = sqlite3_step(maxOrderStmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(maxOrderStmt, 0) ?? 5) : 5

            if let eid = explicitID {
                let ins = try SQLiteDatabase.prepare(
                    conn,
                    sql: """
                    INSERT INTO lists (id, name, kind, color, sort_order, updated_at)
                    VALUES (?, ?, 'custom', ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET name = excluded.name, color = excluded.color, updated_at = excluded.updated_at;
                    """
                )
                defer { sqlite3_finalize(ins) }
                SQLiteDatabase.bindInt(ins, index: 1, eid)
                SQLiteDatabase.bindText(ins, index: 2, trimmed)
                SQLiteDatabase.bindText(ins, index: 3, color)
                SQLiteDatabase.bindInt(ins, index: 4, nextOrder)
                SQLiteDatabase.bindText(ins, index: 5, nowISO)
                try SQLiteDatabase.stepDone(ins, conn, context: "保存清单 #\(eid)")
                return TaskList(id: eid, name: trimmed, kind: .custom, color: color, sort_order: nextOrder, pending_count: 0)
            } else {
                let ins = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT INTO lists (name, kind, color, sort_order, updated_at) VALUES (?, 'custom', ?, ?, ?);"
                )
                defer { sqlite3_finalize(ins) }
                SQLiteDatabase.bindText(ins, index: 1, trimmed)
                SQLiteDatabase.bindText(ins, index: 2, color)
                SQLiteDatabase.bindInt(ins, index: 3, nextOrder)
                SQLiteDatabase.bindText(ins, index: 4, nowISO)
                try SQLiteDatabase.stepDone(ins, conn, context: "创建自建清单")
                let newID = Int(sqlite3_last_insert_rowid(conn))
                return TaskList(id: newID, name: trimmed, kind: .custom, color: color, sort_order: nextOrder, pending_count: 0)
            }
        }
    }

    public func updateCustomList(id: Int, name: String, color: String) throws -> TaskList {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SQLiteDatabase.DBError.stepFailed("清单名称不能为空")
        }
        let nowISO = TimeZoneHelper.formatISO(Date())
        return try db.inTransaction { conn in
            let upd = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE lists SET name = ?, color = ?, updated_at = ? WHERE id = ? AND kind = 'custom';"
            )
            defer { sqlite3_finalize(upd) }
            SQLiteDatabase.bindText(upd, index: 1, trimmed)
            SQLiteDatabase.bindText(upd, index: 2, color)
            SQLiteDatabase.bindText(upd, index: 3, nowISO)
            SQLiteDatabase.bindInt(upd, index: 4, id)
            try SQLiteDatabase.stepDone(upd, conn, context: "更新自建清单 #\(id)")

            let sel = try SQLiteDatabase.prepare(conn, sql: "SELECT sort_order FROM lists WHERE id = ? LIMIT 1;")
            defer { sqlite3_finalize(sel) }
            SQLiteDatabase.bindInt(sel, index: 1, id)
            let order = sqlite3_step(sel) == SQLITE_ROW ? (SQLiteDatabase.colInt(sel, 0) ?? 5) : 5
            return TaskList(id: id, name: trimmed, kind: .custom, color: color, sort_order: order, pending_count: 0)
        }
    }

    public func deleteCustomList(id: Int) throws {
        try db.inTransaction { conn in
            // 仅允许删除 kind = 'custom' 的自建清单；tasks.list_id 外键为 ON DELETE SET NULL（平滑回退至收集箱）
            let detachChain = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE tasks SET prev_id = NULL WHERE list_id = ? AND deleted_at IS NULL;"
            )
            defer { sqlite3_finalize(detachChain) }
            SQLiteDatabase.bindInt(detachChain, index: 1, id)
            try SQLiteDatabase.stepDone(detachChain, conn, context: "删除清单前解绑延续链")

            let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM lists WHERE id = ? AND kind = 'custom';")
            defer { sqlite3_finalize(del) }
            SQLiteDatabase.bindInt(del, index: 1, id)
            try SQLiteDatabase.stepDone(del, conn, context: "删除自建清单 #\(id)")
        }
    }

    public func reorderCustomLists(orderedIDs: [Int]) throws {
        guard !orderedIDs.isEmpty else { return }
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for (idx, lid) in orderedIDs.enumerated() {
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE lists SET sort_order = ?, updated_at = ? WHERE id = ? AND kind = 'custom';"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindInt(upd, index: 1, 5 + idx)
                SQLiteDatabase.bindText(upd, index: 2, nowISO)
                SQLiteDatabase.bindInt(upd, index: 3, lid)
                try SQLiteDatabase.stepDone(upd, conn, context: "排序自建清单 #\(lid)")
            }
        }
    }

    /// 柠檬去实体清单化一次性无损迁移：将历史手动设入 `list_id = lemon` 的未来/未逾期任务平滑回迁至收集箱（保留原排期与死线）
    public func migrateMisassignedFutureLemonTasksIfNeeded(todayYMD: String, in tz: TimeZone) {
        if getMeta("lemon_dematerialized_v1") == "1" { return }
        try? db.inTransaction { conn in
            let lStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM lists WHERE kind = 'lemon' LIMIT 1;")
            defer { sqlite3_finalize(lStmt) }
            guard sqlite3_step(lStmt) == SQLITE_ROW, let lemonID = SQLiteDatabase.colInt(lStmt, 0) else { return }

            let qStmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, plan_at, due_at FROM tasks WHERE list_id = ? AND deleted_at IS NULL;"
            )
            defer { sqlite3_finalize(qStmt) }
            SQLiteDatabase.bindInt(qStmt, index: 1, lemonID)
            var migrateIDs: [Int] = []
            while sqlite3_step(qStmt) == SQLITE_ROW {
                guard let tid = SQLiteDatabase.colInt(qStmt, 0) else { continue }
                // 将所有误绑在实体 `柠檬` 清单的任务回迁至收集箱（已逾期的任务仍按 `effYMD < todayYMD` 自动出现在柠檬逾期视图，改期到明天后则不再顶着逾期柠檬图标！）
                migrateIDs.append(tid)
            }
            for tid in migrateIDs {
                let u = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET list_id = NULL, prev_id = NULL WHERE id = ?;")
                defer { sqlite3_finalize(u) }
                SQLiteDatabase.bindInt(u, index: 1, tid)
                try SQLiteDatabase.stepDone(u, conn, context: "回迁实体柠檬清单任务 #\(tid)")
            }
            let meta = try SQLiteDatabase.prepare(
                conn,
                sql: "INSERT INTO kv_meta (key, value) VALUES ('lemon_dematerialized_v1', '1') ON CONFLICT(key) DO UPDATE SET value = '1';"
            )
            defer { sqlite3_finalize(meta) }
            try SQLiteDatabase.stepDone(meta, conn, context: "标记柠檬去实体化迁移完成")
        }
    }

    public func setTaskTags(taskID: Int, tagNames: [String]) throws -> TaskItem {
        let cleaned = Array(
            NSOrderedSet(
                array: tagNames
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "") }
                    .filter { !$0.isEmpty }
            )
        ).compactMap { $0 as? String }.prefix(10)

        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM task_tags WHERE task_id = ?;")
            defer { sqlite3_finalize(del) }
            SQLiteDatabase.bindInt(del, index: 1, taskID)
            try SQLiteDatabase.stepDone(del, conn, context: "重设任务标签 #\(taskID)")

            for name in cleaned {
                let tag = try getOrCreateTagInTx(conn, name: name)
                let bind = try SQLiteDatabase.prepare(conn, sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);")
                defer { sqlite3_finalize(bind) }
                SQLiteDatabase.bindInt(bind, index: 1, taskID)
                SQLiteDatabase.bindInt(bind, index: 2, tag.id)
                try SQLiteDatabase.stepDone(bind, conn, context: "绑定任务标签")
            }

            let touch = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET updated_at = ? WHERE id = ?;")
            defer { sqlite3_finalize(touch) }
            SQLiteDatabase.bindText(touch, index: 1, nowISO)
            SQLiteDatabase.bindInt(touch, index: 2, taskID)
            try SQLiteDatabase.stepDone(touch, conn, context: "更新标签时间戳")
        }
        guard let updated = try fetchTask(byID: taskID) else {
            throw SQLiteDatabase.DBError.stepFailed("更新标签后读取任务 #\(taskID) 失败")
        }
        return updated
    }

    public func fetchTags() throws -> [TaskTag] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT t.id, t.name, t.color,
                       (SELECT COUNT(*) FROM task_tags tt JOIN tasks k ON k.id = tt.task_id
                        WHERE tt.tag_id = t.id AND k.deleted_at IS NULL AND k.status = 'pending')
                FROM tags t ORDER BY t.name ASC;
                """
            )
            defer { sqlite3_finalize(stmt) }
            var out: [TaskTag] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(TaskTag(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    name: SQLiteDatabase.colString(stmt, 1) ?? "",
                    color: SQLiteDatabase.colString(stmt, 2) ?? "#86632F",
                    task_count: SQLiteDatabase.colInt(stmt, 3)
                ))
            }
            return out
        }
    }

    private func getOrCreateTagInTx(_ conn: OpaquePointer, name: String, color: String? = nil) throws -> TaskTag {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        let sel = try SQLiteDatabase.prepare(conn, sql: "SELECT id, name, color FROM tags WHERE name = ? LIMIT 1;")
        defer { sqlite3_finalize(sel) }
        SQLiteDatabase.bindText(sel, index: 1, trimmed)
        if sqlite3_step(sel) == SQLITE_ROW {
            return TaskTag(
                id: SQLiteDatabase.colInt(sel, 0) ?? 0,
                name: SQLiteDatabase.colString(sel, 1) ?? trimmed,
                color: SQLiteDatabase.colString(sel, 2) ?? "#86632F"
            )
        }
        let cntStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COUNT(*) FROM tags;")
        defer { sqlite3_finalize(cntStmt) }
        let cnt = sqlite3_step(cntStmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(cntStmt, 0) ?? 0) : 0
        let chosenColor = color ?? Self.tagPalette[cnt % Self.tagPalette.count]
        let ins = try SQLiteDatabase.prepare(
            conn,
            sql: "INSERT INTO tags (name, color, updated_at) VALUES (?, ?, ?);"
        )
        defer { sqlite3_finalize(ins) }
        SQLiteDatabase.bindText(ins, index: 1, trimmed)
        SQLiteDatabase.bindText(ins, index: 2, chosenColor)
        SQLiteDatabase.bindText(ins, index: 3, TimeZoneHelper.formatISO(Date()))
        try SQLiteDatabase.stepDone(ins, conn, context: "创建标签 \(trimmed)")
        return TaskTag(id: Int(sqlite3_last_insert_rowid(conn)), name: trimmed, color: chosenColor)
    }

    // MARK: - 任务读取与聚合视图

    public func fetchAllActiveTasks() throws -> [TaskItem] {
        try fetchAllActiveTasksRaw()
    }

    public func fetchSubtasks(parentID: Int) throws -> [TaskItem] {
        try fetchSubtasksMap(parentIDs: [parentID])[parentID] ?? []
    }

    /// 走 `idx_tasks_parent` 索引一次性批量查询指定父任务集合的子任务（彻底消灭 K 次全表扫描）
    public func fetchSubtasksMap(parentIDs: [Int]) throws -> [Int: [TaskItem]] {
        let unique = Array(Set(parentIDs))
        if unique.isEmpty { return [:] }
        return try db.performSync { conn in
            var listMap: [Int: TaskList] = [:]
            let lStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id, name, kind, color, sort_order FROM lists;")
            defer { sqlite3_finalize(lStmt) }
            while sqlite3_step(lStmt) == SQLITE_ROW {
                let lid = SQLiteDatabase.colInt(lStmt, 0) ?? 0
                listMap[lid] = TaskList(
                    id: lid,
                    name: SQLiteDatabase.colString(lStmt, 1) ?? "",
                    kind: ListKind(rawValue: SQLiteDatabase.colString(lStmt, 2) ?? "custom") ?? .custom,
                    color: SQLiteDatabase.colString(lStmt, 3) ?? "#86632F",
                    sort_order: SQLiteDatabase.colInt(lStmt, 4) ?? 0
                )
            }

            let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
            let sql = """
            SELECT id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority,
                   due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket,
                   recur_json, status, completed_at, sort_order, streak
            FROM tasks
            WHERE deleted_at IS NULL AND parent_id IN (\(placeholders))
            ORDER BY CASE WHEN status = 'pending' THEN 0 ELSE 1 END ASC, sort_order ASC, id ASC;
            """
            let stmt = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(stmt) }
            for (i, pid) in unique.enumerated() {
                SQLiteDatabase.bindInt(stmt, index: Int32(i + 1), pid)
            }

            let dec = JSONDecoder()
            var out: [Int: [TaskItem]] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = SQLiteDatabase.colInt(stmt, 0) ?? 0
                let listID = SQLiteDatabase.colInt(stmt, 2)
                let parentID = SQLiteDatabase.colInt(stmt, 3) ?? 0
                let recur = SQLiteDatabase.colString(stmt, 14)
                    .flatMap { $0.data(using: .utf8) }
                    .flatMap { try? dec.decode(RecurRule.self, from: $0) }
                let streak = SQLiteDatabase.colInt(stmt, 18)
                let item = TaskItem(
                    id: id,
                    clientTempID: SQLiteDatabase.colString(stmt, 1),
                    list_id: listID,
                    parent_id: parentID,
                    prev_id: SQLiteDatabase.colInt(stmt, 4),
                    title: SQLiteDatabase.colString(stmt, 5) ?? "",
                    notes: SQLiteDatabase.colString(stmt, 6) ?? "",
                    priority: SQLiteDatabase.colInt(stmt, 7) ?? 0,
                    due_at: SQLiteDatabase.colString(stmt, 8),
                    plan_at: SQLiteDatabase.colString(stmt, 9),
                    reminder_at: SQLiteDatabase.colString(stmt, 10),
                    remind_offset_min: SQLiteDatabase.colInt(stmt, 11),
                    duration_min: SQLiteDatabase.colInt(stmt, 12),
                    bucket: TaskBucket(rawValue: SQLiteDatabase.colString(stmt, 13) ?? "active") ?? .active,
                    recur: recur,
                    status: TaskStatus(rawValue: SQLiteDatabase.colString(stmt, 15) ?? "pending") ?? .pending,
                    completed_at: SQLiteDatabase.colString(stmt, 16),
                    sort_order: SQLiteDatabase.colInt(stmt, 17) ?? 0,
                    list: listID.flatMap { listMap[$0] },
                    tags: [],
                    streak: (streak ?? 0) > 0 ? streak : nil
                )
                out[parentID, default: []].append(item)
            }
            return out
        }
    }

    /// 获取「今天」完整任务集（利用 `completed_at` 窗口下推过滤历史已完成数据，保留 100% 今日完成并集与延续链精度）
    public func fetchTodayTasks(todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        let (winStart, winEnd) = Self.utcWindow(aroundYMD: todayYMD, padDaysBefore: 2, padDaysAfter: 2, in: tz)
        let rawAll = try fetchWindowedActiveTasksRaw(completedFromISO: winStart, completedToISO: winEnd)
        let subtaskIDs = Set(rawAll.filter { $0.parent_id != nil }.map(\.id))
        let all = rawAll.filter { $0.parent_id == nil }
        let masterByID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        var base = all.filter { task in
            if task.bucket == .someday && task.status == .pending { return false }
            if task.status == .done {
                guard let cYMD = TimeZoneHelper.ymd(of: task.completed_at, in: tz) else { return false }
                return cYMD == todayYMD
            }
            let planYMD = TimeZoneHelper.ymd(of: task.plan_at, in: tz)
            let dueYMD = TimeZoneHelper.ymd(of: task.due_at, in: tz)
            if planYMD == nil && dueYMD == nil { return true }
            if let p = planYMD, p <= todayYMD { return true }
            if let d = dueYMD, d <= todayYMD { return true }
            return false
        }

        let alreadyDoneTaskIDs = Set(base.filter { $0.status == .done }.map(\.id))
        let listByKind = Dictionary(uniqueKeysWithValues: (try? fetchAllListsSimple())?.map { ($0.kind, $0) } ?? [])
        let logs = try fetchWindowedCompletionLogs(fromISO: winStart, toISO: winEnd, excludingSubtaskIDs: subtaskIDs)

        for log in logs {
            guard TimeZoneHelper.ymd(of: log.completed_at, in: tz) == todayYMD,
                  !alreadyDoneTaskIDs.contains(log.task_id) else { continue }
            let liveMaster = masterByID[log.task_id]
            // 若底层任务存在、且不是循环任务、且当前处于 pending（极端历史脏日志兜底），不合成重复行
            if let master = liveMaster, master.recur == nil && master.status == .pending {
                continue
            }
            let matchedList = liveMaster?.list ?? listByKind[log.list_kind]
            base.append(TaskItem(
                id: -900_000 - log.id,
                backingTaskID: log.task_id,
                completionLogID: log.id,
                list_id: matchedList?.id,
                title: liveMaster?.title ?? log.task_title,
                due_at: log.previous_due_at,
                recur: liveMaster?.recur,
                status: .done,
                completed_at: log.completed_at,
                sort_order: 9999,
                list: matchedList,
                tags: liveMaster?.tags ?? [],
                streak: liveMaster?.streak
            ))
        }

        return base.sorted { a, b in
            Self.compareTasksForDisplay(a, b, todayYMD: todayYMD, in: tz)
        }
    }

    public func fetchTasksForDay(_ dayYMD: String, todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        if dayYMD == todayYMD {
            return try fetchTodayTasks(todayYMD: todayYMD, in: tz)
        }
        let (winStart, winEnd) = Self.utcWindow(aroundYMD: dayYMD, padDaysBefore: 2, padDaysAfter: 2, in: tz)
        let rawAll = try fetchWindowedActiveTasksRaw(completedFromISO: winStart, completedToISO: winEnd)
        let subtaskIDs = Set(rawAll.filter { $0.parent_id != nil }.map(\.id))
        let all = rawAll.filter { $0.parent_id == nil }
        let masterByID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        guard let (y, m, d) = TimeZoneHelper.parseYMD(dayYMD) else { return [] }
        let dayStart = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, second: 0, in: tz))
        let dayEnd = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 23, minute: 59, second: 59, in: tz))

        var result: [TaskItem] = []
        var doneIDsOnDay = Set<Int>()

        for task in all {
            if task.status == .done {
                if TimeZoneHelper.ymd(of: task.completed_at, in: tz) == dayYMD {
                    result.append(task)
                    doneIDsOnDay.insert(task.id)
                }
                continue
            }
            guard task.bucket == .active else { continue }
            if let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz), effYMD == dayYMD {
                result.append(task)
                continue
            }
            if let rule = task.recur, let seedISO = task.due_at, dayYMD > todayYMD {
                let hits = RecurrenceEngine.virtualOccurrences(
                    rule: rule,
                    seedISO: seedISO,
                    fromISO: dayStart,
                    toISO: dayEnd,
                    in: tz
                )
                if let firstISO = hits.first {
                    var virtualCopy = task
                    virtualCopy.due_at = firstISO
                    virtualCopy.plan_at = nil
                    virtualCopy.virtualOccurrence = true
                    result.append(virtualCopy)
                }
            }
        }

        // 历史某日的循环打卡记录
        if dayYMD < todayYMD {
            let listByKind = Dictionary(uniqueKeysWithValues: (try? fetchAllListsSimple())?.map { ($0.kind, $0) } ?? [])
            for log in try fetchWindowedCompletionLogs(fromISO: winStart, toISO: winEnd, excludingSubtaskIDs: subtaskIDs) {
                guard TimeZoneHelper.ymd(of: log.completed_at, in: tz) == dayYMD,
                      !doneIDsOnDay.contains(log.task_id) else { continue }
                let master = masterByID[log.task_id]
                let matchedList = master?.list ?? listByKind[log.list_kind]
                result.append(TaskItem(
                    id: -900_000 - log.id,
                    backingTaskID: log.task_id,
                    completionLogID: log.id,
                    list_id: matchedList?.id,
                    title: master?.title ?? log.task_title,
                    due_at: log.previous_due_at,
                    recur: master?.recur,
                    status: .done,
                    completed_at: log.completed_at,
                    sort_order: 9999,
                    list: matchedList
                ))
            }
        }

        return result.sorted { Self.compareTasksForDisplay($0, $1, todayYMD: todayYMD, in: tz) }
    }

    public func buildMonthSummaries(year: Int, month: Int, todayYMD: String, in tz: TimeZone) throws -> (days: [String], map: [String: DaySummary]) {
        let firstDays = TimeZoneHelper.daysFromCivil(year: year, month: month, day: 1)
        let firstDow0Sun = TimeZoneHelper.weekday0Sun(forDays: firstDays)
        let leading = (firstDow0Sun + 6) % 7
        let gridStart = firstDays - leading
        let gridDays = (0..<42).map { TimeZoneHelper.ymdFromDays(gridStart + $0) }
        guard let firstYMD = gridDays.first, let lastYMD = gridDays.last,
              let (fy, fm, fd) = TimeZoneHelper.parseYMD(firstYMD),
              let (ly, lm, ld) = TimeZoneHelper.parseYMD(lastYMD) else {
            return ([], [:])
        }

        let rangeStartISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: fy, month: fm, day: fd, hour: 0, minute: 0, second: 0, in: tz))
        let rangeEndISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ly, month: lm, day: ld, hour: 23, minute: 59, second: 59, in: tz))
        let padStartISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: fy, month: fm, day: fd, hour: 0, minute: 0, second: 0, in: tz).addingTimeInterval(-86_400 * 2))
        let padEndISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ly, month: lm, day: ld, hour: 23, minute: 59, second: 59, in: tz).addingTimeInterval(86_400 * 2))

        let rawAll = try fetchWindowedActiveTasksRaw(completedFromISO: padStartISO, completedToISO: padEndISO)
        let subtaskIDs = Set(rawAll.filter { $0.parent_id != nil }.map(\.id))
        let all = rawAll.filter { $0.parent_id == nil }
        let completionLogs = try fetchWindowedCompletionLogs(fromISO: padStartISO, toISO: padEndISO, excludingSubtaskIDs: subtaskIDs)

        var dotsByDay: [String: [CalendarCellDot]] = [:]
        var doneByDay: [String: Int] = [:]
        var pendingByDay: [String: Int] = [:]
        var loggedDoneTaskDay = Set<String>()

        for log in completionLogs {
            guard let ymd = TimeZoneHelper.ymd(of: log.completed_at, in: tz),
                  ymd >= firstYMD && ymd <= lastYMD else { continue }
            let key = "\(ymd)#\(log.task_id)"
            loggedDoneTaskDay.insert(key)
            doneByDay[ymd, default: 0] += 1
            let color = log.list_kind.fruit?.defaultColorHex ?? "#86632F"
            dotsByDay[ymd, default: []].append(
                CalendarCellDot(id: "log-\(log.id)", listKind: log.list_kind, colorHex: color, isDone: true, title: log.task_title)
            )
        }

        for task in all {
            let kind = task.list?.kind ?? .none
            let color = task.list?.color ?? kind.fruit?.defaultColorHex ?? "#86632F"
            if task.status == .done {
                if let ymd = TimeZoneHelper.ymd(of: task.completed_at, in: tz),
                   ymd >= firstYMD && ymd <= lastYMD {
                    let key = "\(ymd)#\(task.id)"
                    if !loggedDoneTaskDay.contains(key) {
                        doneByDay[ymd, default: 0] += 1
                        dotsByDay[ymd, default: []].append(
                            CalendarCellDot(id: "done-\(task.id)", listKind: kind, colorHex: color, isDone: true, title: task.title)
                        )
                    }
                }
                continue
            }

            guard task.bucket == .active else { continue }
            let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz)
            if let effYMD, effYMD >= firstYMD && effYMD <= lastYMD {
                let effectiveKind: ListKind = (effYMD < todayYMD) ? .lemon : kind
                let effectiveColor = (effYMD < todayYMD) ? FruitKind.lemon.defaultColorHex : color
                pendingByDay[effYMD, default: 0] += 1
                dotsByDay[effYMD, default: []].append(
                    CalendarCellDot(id: "p-\(task.id)-\(effYMD)", listKind: effectiveKind, colorHex: effectiveColor, isDone: false, title: task.title)
                )
            }

            if let rule = task.recur, let seedISO = task.due_at {
                let virtuals = RecurrenceEngine.virtualOccurrences(
                    rule: rule,
                    seedISO: seedISO,
                    fromISO: rangeStartISO,
                    toISO: rangeEndISO,
                    in: tz
                )
                for vISO in virtuals {
                    if let vYMD = TimeZoneHelper.ymd(of: vISO, in: tz), vYMD > todayYMD, vYMD != effYMD {
                        pendingByDay[vYMD, default: 0] += 1
                        dotsByDay[vYMD, default: []].append(
                            CalendarCellDot(id: "v-\(task.id)-\(vYMD)", listKind: kind, colorHex: color, isDone: false, title: task.title)
                        )
                    }
                }
            }
        }

        var summaryMap: [String: DaySummary] = [:]
        for d in gridDays {
            let rawDots = dotsByDay[d] ?? []
            let sortedDots = rawDots.sorted { a, b in
                if a.isDone != b.isDone { return !a.isDone }
                return a.id < b.id
            }
            summaryMap[d] = DaySummary(
                ymd: d,
                dots: sortedDots,
                doneCount: doneByDay[d] ?? 0,
                pendingCount: pendingByDay[d] ?? 0
            )
        }
        return (gridDays, summaryMap)
    }

    // MARK: - 节气藏印汇总、非循环逾期清酸队列与「寻签令」全文检索

    /// 聚合全年每日收果记录（顶层非软删 `completions` ∪ 未落入日志的顶层 `done` 任务），供二十四节气藏印匣推演
    /// 聚合全年每日收果记录（纯投影 SQL 索引扫描，无需反序列化全表 TaskItem / JSON / 标签）
    public func fetchDailyCompletionSummaries(in tz: TimeZone) throws -> [SeasonalSealEngine.CompletionDayRecord] {
        try db.performSync { conn in
            var countByDay: [String: Int] = [:]
            var sampleByDay: [String: String] = [:]
            var loggedDoneTaskDay = Set<String>()

            let logStmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT c.task_id, c.task_title, c.completed_at
                FROM completions c
                LEFT JOIN tasks t ON t.id = c.task_id
                WHERE t.id IS NULL OR (t.deleted_at IS NULL AND t.parent_id IS NULL)
                ORDER BY c.id ASC;
                """
            )
            defer { sqlite3_finalize(logStmt) }
            while sqlite3_step(logStmt) == SQLITE_ROW {
                let tid = SQLiteDatabase.colInt(logStmt, 0) ?? 0
                let title = SQLiteDatabase.colString(logStmt, 1) ?? ""
                let compISO = SQLiteDatabase.colString(logStmt, 2)
                guard let ymd = TimeZoneHelper.ymd(of: compISO, in: tz) else { continue }
                loggedDoneTaskDay.insert("\(ymd)#\(tid)")
                countByDay[ymd, default: 0] += 1
                if sampleByDay[ymd] == nil && !title.isEmpty {
                    sampleByDay[ymd] = title
                }
            }

            let doneStmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT id, title, completed_at
                FROM tasks
                WHERE deleted_at IS NULL AND parent_id IS NULL AND status = 'done' AND completed_at IS NOT NULL
                ORDER BY id ASC;
                """
            )
            defer { sqlite3_finalize(doneStmt) }
            while sqlite3_step(doneStmt) == SQLITE_ROW {
                let tid = SQLiteDatabase.colInt(doneStmt, 0) ?? 0
                let title = SQLiteDatabase.colString(doneStmt, 1) ?? ""
                let compISO = SQLiteDatabase.colString(doneStmt, 2)
                guard let ymd = TimeZoneHelper.ymd(of: compISO, in: tz) else { continue }
                let key = "\(ymd)#\(tid)"
                if !loggedDoneTaskDay.contains(key) {
                    countByDay[ymd, default: 0] += 1
                    if sampleByDay[ymd] == nil && !title.isEmpty {
                        sampleByDay[ymd] = title
                    }
                }
            }

            return countByDay.keys.sorted().map { ymd in
                SeasonalSealEngine.CompletionDayRecord(
                    dayYMD: ymd,
                    count: countByDay[ymd] ?? 0,
                    sampleTitle: sampleByDay[ymd]
                )
            }
        }
    }

    /// 获取当前所有可进入逾期整理重排的非循环顶层逾期待办（仅查询 pending 任务，彻底跳过历史已完成表）
    public func fetchOverduePendingTasks(todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        let topPending = try fetchWindowedActiveTasksRaw(pendingOnly: true).filter { $0.parent_id == nil }
        let overdue = topPending.filter { task in
            guard task.status == .pending,
                  task.bucket == .active,
                  task.recur == nil,
                  !task.virtualOccurrence,
                  let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz) else {
                return false
            }
            return effYMD < todayYMD
        }
        return overdue.sorted { a, b in
            let ay = TimeZoneHelper.ymd(of: a.effectiveISO, in: tz) ?? todayYMD
            let by = TimeZoneHelper.ymd(of: b.effectiveISO, in: tz) ?? todayYMD
            if ay != by { return ay < by }
            return Self.compareTasksForDisplay(a, b, todayYMD: todayYMD, in: tz)
        }
    }

    /// 获取「暂缓阁（Someday）」中全部未排期的暂不安排任务
    public func fetchSomedayTasks() throws -> [TaskItem] {
        try fetchWindowedActiveTasksRaw(pendingOnly: true)
            .filter { $0.parent_id == nil && $0.status == .pending && $0.bucket == .someday }
            .sorted { a, b in
                if a.priority != b.priority { return a.priority > b.priority }
                if a.sort_order != b.sort_order { return a.sort_order < b.sort_order }
                return a.id > b.id
            }
    }

    /// 获取「近期 N 天（Upcoming）」按日分组任务与循环虚拟实例流（打通跨日日程视野）
    public func fetchUpcomingDayGroups(todayYMD: String, daysAhead: Int = 14, in tz: TimeZone) throws -> [(ymd: String, items: [TaskItem])] {
        let topPending = try fetchWindowedActiveTasksRaw(pendingOnly: true)
            .filter { $0.parent_id == nil && $0.status == .pending && $0.bucket == .active }
        let span = max(1, min(60, daysAhead))
        var groups: [(ymd: String, items: [TaskItem])] = []

        for offset in 1...span {
            let dayYMD = TimeZoneHelper.shiftYMD(todayYMD, days: offset)
            guard let (y, m, d) = TimeZoneHelper.parseYMD(dayYMD) else { continue }
            let dayStart = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, second: 0, in: tz))
            let dayEnd = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 23, minute: 59, second: 59, in: tz))

            var dayItems: [TaskItem] = []
            for task in topPending {
                if let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz), effYMD == dayYMD {
                    dayItems.append(task)
                    continue
                }
                if let rule = task.recur, let seedISO = task.due_at {
                    let hits = RecurrenceEngine.virtualOccurrences(
                        rule: rule,
                        seedISO: seedISO,
                        fromISO: dayStart,
                        toISO: dayEnd,
                        in: tz
                    )
                    if let firstISO = hits.first {
                        var virtualCopy = task
                        virtualCopy.due_at = firstISO
                        virtualCopy.plan_at = nil
                        virtualCopy.virtualOccurrence = true
                        dayItems.append(virtualCopy)
                    }
                }
            }
            if !dayItems.isEmpty {
                let sorted = dayItems.sorted { Self.compareTasksForDisplay($0, $1, todayYMD: dayYMD, in: tz) }
                groups.append((ymd: dayYMD, items: sorted))
            }
        }
        return groups
    }

    /// 获取「回收站（最近删除）」顶层软删任务列表
    public func fetchDeletedTrashTasks(limit: Int = 60) throws -> [DeletedTrashItem] {
        try db.performSync { conn in
            let sql = """
            SELECT k.id, k.title, k.deleted_at, l.name, l.color, l.kind,
                   (SELECT COUNT(*) FROM tasks sub WHERE sub.parent_id = k.id AND sub.deleted_at = k.deleted_at)
            FROM tasks k
            LEFT JOIN lists l ON l.id = k.list_id
            WHERE k.deleted_at IS NOT NULL AND k.parent_id IS NULL
            ORDER BY k.deleted_at DESC, k.id DESC
            LIMIT ?;
            """
            let stmt = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindInt(stmt, index: 1, max(1, limit))
            var out: [DeletedTrashItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = SQLiteDatabase.colInt(stmt, 0) ?? 0
                let title = SQLiteDatabase.colString(stmt, 1) ?? ""
                let delAt = SQLiteDatabase.colString(stmt, 2) ?? ""
                let lName = SQLiteDatabase.colString(stmt, 3)
                let lColor = SQLiteDatabase.colString(stmt, 4)
                let lKindRaw = SQLiteDatabase.colString(stmt, 5)
                let fk = lKindRaw.flatMap(ListKind.init(rawValue:))?.fruit
                let subCnt = SQLiteDatabase.colInt(stmt, 6) ?? 0
                out.append(DeletedTrashItem(
                    id: id,
                    title: title,
                    listName: lName,
                    listColor: lColor,
                    fruitKind: fk,
                    deletedAt: delAt,
                    subtaskCount: subCnt
                ))
            }
            return out
        }
    }

    public func permanentlyDeleteTrashTask(id: Int) throws {
        try db.inTransaction { conn in
            let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tasks WHERE (id = ? OR parent_id = ?) AND deleted_at IS NOT NULL;")
            defer { sqlite3_finalize(del) }
            SQLiteDatabase.bindInt(del, index: 1, id)
            SQLiteDatabase.bindInt(del, index: 2, id)
            try SQLiteDatabase.stepDone(del, conn, context: "彻底删除回收站任务 #\(id)")
        }
    }

    public func emptyTrash() throws {
        try db.inTransaction { conn in
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM tasks WHERE deleted_at IS NOT NULL;")
        }
    }

    /// 「寻签令」双栖检索：按标题、备注、清单名与 `#标签` 检索任务（待办优先）
    public func searchTasks(query: String, todayYMD: String, in tz: TimeZone, limit: Int = 18) throws -> [TaskItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let topAll = try fetchAllActiveTasksRaw().filter { $0.parent_id == nil }
        let candidates: [TaskItem]
        if trimmed.isEmpty {
            candidates = topAll.filter { $0.status == .pending }
        } else {
            candidates = topAll.filter { task in
                if task.title.lowercased().contains(trimmed) { return true }
                if task.notes.lowercased().contains(trimmed) { return true }
                if let listName = task.list?.name.lowercased(), listName.contains(trimmed) { return true }
                if task.tags.contains(where: { $0.name.lowercased().contains(trimmed) || "#\($0.name.lowercased())".contains(trimmed) }) {
                    return true
                }
                return false
            }
        }
        let sorted = candidates.sorted { Self.compareTasksForDisplay($0, $1, todayYMD: todayYMD, in: tz) }
        return Array(sorted.prefix(max(1, limit)))
    }

    // MARK: - 任务增删改与完成 / 撤销

    public func createTask(
        draft: TaskDraft,
        in tz: TimeZone,
        useNegativeTempID: Bool = false,
        clientTempID: String? = nil
    ) throws -> TaskItem {
        let nowISO = TimeZoneHelper.formatISO(Date())
        let createdID: Int = try db.inTransaction { conn in
            let assignedID: Int?
            if useNegativeTempID {
                let minStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COALESCE(MIN(id), 0) FROM tasks WHERE id > -900000;")
                defer { sqlite3_finalize(minStmt) }
                let curMin = sqlite3_step(minStmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(minStmt, 0) ?? 0) : 0
                assignedID = min(0, curMin) - 1
            } else {
                assignedID = nil
            }

            let orderStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COALESCE(MAX(sort_order), 0) + 1 FROM tasks WHERE parent_id IS ?;")
            defer { sqlite3_finalize(orderStmt) }
            SQLiteDatabase.bindInt(orderStmt, index: 1, draft.parent_id)
            let nextOrder = sqlite3_step(orderStmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(orderStmt, 0) ?? 1) : 1

            var finalRecur = draft.recur
            var finalDue = draft.due_at
            var finalBucket = draft.bucket ?? .active
            if var r = finalRecur {
                if finalDue == nil {
                    finalDue = draft.plan_at ?? nowISO
                }
                r = RecurrenceEngine.withAnchor(r, dueISO: finalDue)
                finalRecur = r
                finalBucket = .active
            }
            let recurStr: String? = try finalRecur.map {
                String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? ""
            }

            // 校验延续链 `prev_id`（严守同清单、顶层任务且单后继不变量）
            var validPrevID: Int?
            if draft.parent_id == nil, let reqPrev = draft.prev_id {
                let prevChk = try SQLiteDatabase.prepare(
                    conn,
                    sql: "SELECT list_id FROM tasks WHERE id = ? AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;"
                )
                defer { sqlite3_finalize(prevChk) }
                SQLiteDatabase.bindInt(prevChk, index: 1, reqPrev)
                if sqlite3_step(prevChk) == SQLITE_ROW {
                    let prevListID = SQLiteDatabase.colInt(prevChk, 0)
                    if prevListID == draft.list_id {
                        let succChk = try SQLiteDatabase.prepare(
                            conn,
                            sql: "SELECT 1 FROM tasks WHERE prev_id = ? AND deleted_at IS NULL LIMIT 1;"
                        )
                        defer { sqlite3_finalize(succChk) }
                        SQLiteDatabase.bindInt(succChk, index: 1, reqPrev)
                        if sqlite3_step(succChk) != SQLITE_ROW {
                            validPrevID = reqPrev
                        }
                    }
                }
            }

            let sql: String
            if assignedID != nil {
                sql = """
                INSERT INTO tasks (id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority, due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket, recur_json, status, sort_order, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?);
                """
            } else {
                sql = """
                INSERT INTO tasks (client_temp_id, list_id, parent_id, prev_id, title, notes, priority, due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket, recur_json, status, sort_order, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?);
                """
            }

            let ins = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(ins) }
            var idx: Int32 = 1
            if let aid = assignedID {
                SQLiteDatabase.bindInt(ins, index: idx, aid); idx += 1
            }
            SQLiteDatabase.bindText(ins, index: idx, clientTempID); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.list_id); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.parent_id); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, validPrevID); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.title.trimmingCharacters(in: .whitespacesAndNewlines)); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.notes ?? ""); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.priority); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, finalDue); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.plan_at); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.reminder_at); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.remind_offset_min); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.duration_min); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, finalBucket.rawValue); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, recurStr); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, nextOrder); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, nowISO)
            try SQLiteDatabase.stepDone(ins, conn, context: "创建任务")

            let taskID = assignedID ?? Int(sqlite3_last_insert_rowid(conn))

            var tagIDs = Set(draft.tag_ids ?? [])
            for tagName in (draft.tag_names ?? []).prefix(10) where !tagName.isEmpty {
                let tag = try getOrCreateTagInTx(conn, name: tagName)
                tagIDs.insert(tag.id)
            }
            for tid in tagIDs.prefix(10) {
                let bindTag = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);"
                )
                defer { sqlite3_finalize(bindTag) }
                SQLiteDatabase.bindInt(bindTag, index: 1, taskID)
                SQLiteDatabase.bindInt(bindTag, index: 2, tid)
                try SQLiteDatabase.stepDone(bindTag, conn, context: "绑定任务标签")
            }
            return taskID
        }

        guard let item = try fetchTask(byID: createdID) else {
            throw SQLiteDatabase.DBError.stepFailed("读取新创建的任务失败")
        }
        return item
    }

    public struct TaskPatch: Sendable {
        public var title: String?
        public var notes: String?
        public var list_id: Int??
        public var prev_id: Int??
        public var priority: Int?
        public var due_at: String??
        public var plan_at: String??
        public var reminder_at: String??
        public var remind_offset_min: Int??
        public var duration_min: Int??
        public var bucket: TaskBucket?
        public var recur: RecurRule??

        public init(
            title: String? = nil,
            notes: String? = nil,
            list_id: Int?? = nil,
            prev_id: Int?? = nil,
            priority: Int? = nil,
            due_at: String?? = nil,
            plan_at: String?? = nil,
            reminder_at: String?? = nil,
            remind_offset_min: Int?? = nil,
            duration_min: Int?? = nil,
            bucket: TaskBucket? = nil,
            recur: RecurRule?? = nil
        ) {
            self.title = title
            self.notes = notes
            self.list_id = list_id
            self.prev_id = prev_id
            self.priority = priority
            self.due_at = due_at
            self.plan_at = plan_at
            self.reminder_at = reminder_at
            self.remind_offset_min = remind_offset_min
            self.duration_min = duration_min
            self.bucket = bucket
            self.recur = recur
        }
    }

    public func updateTask(id: Int, patch: TaskPatch) throws -> TaskItem {
        guard let cur = try fetchTask(byID: id) else {
            throw SQLiteDatabase.DBError.stepFailed("任务 #\(id) 不存在")
        }
        let nextTitle = patch.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? cur.title
        let nextNotes = patch.notes ?? cur.notes
        let nextListID = patch.list_id ?? cur.list_id
        let listChanged = (nextListID != cur.list_id)
        let candidatePrevID: Int? = listChanged ? nil : (patch.prev_id ?? cur.prev_id)
        let nextPriority = patch.priority ?? cur.priority
        let nextDue = patch.due_at ?? cur.due_at
        let nextPlan = patch.plan_at ?? cur.plan_at
        let nextReminder = patch.reminder_at ?? cur.reminder_at
        let nextRemindOff = patch.remind_offset_min ?? cur.remind_offset_min
        let nextDuration = patch.duration_min ?? cur.duration_min
        var nextBucket = patch.bucket ?? cur.bucket
        var nextRecur = patch.recur ?? cur.recur
        if let r = nextRecur {
            nextRecur = RecurrenceEngine.withAnchor(r, dueISO: nextDue ?? nextPlan, reset: patch.due_at != nil || cur.recur == nil)
            nextBucket = .active
        }
        let recurStr: String? = try nextRecur.map {
            String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? ""
        }
        let nowISO = TimeZoneHelper.formatISO(Date())

        try db.inTransaction { conn in
            // 严守 `AGENTS.md`：移到别的清单才断延续链，移到原清单为空操作不断链
            if listChanged {
                let detachSucc = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET prev_id = NULL, updated_at = ? WHERE prev_id = ? AND deleted_at IS NULL;"
                )
                defer { sqlite3_finalize(detachSucc) }
                SQLiteDatabase.bindText(detachSucc, index: 1, nowISO)
                SQLiteDatabase.bindInt(detachSucc, index: 2, id)
                try SQLiteDatabase.stepDone(detachSucc, conn, context: "跨清单移动断开后继链")
            }

            var resolvedPrevID: Int? = candidatePrevID
            if let reqPrev = candidatePrevID {
                var ok = (cur.parent_id == nil && reqPrev != id)
                if ok {
                    let pChk = try SQLiteDatabase.prepare(
                        conn,
                        sql: "SELECT list_id FROM tasks WHERE id = ? AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;"
                    )
                    defer { sqlite3_finalize(pChk) }
                    SQLiteDatabase.bindInt(pChk, index: 1, reqPrev)
                    if sqlite3_step(pChk) == SQLITE_ROW {
                        let pList = SQLiteDatabase.colInt(pChk, 0)
                        ok = (pList == nextListID)
                    } else {
                        ok = false
                    }
                }
                if ok {
                    let sChk = try SQLiteDatabase.prepare(
                        conn,
                        sql: "SELECT 1 FROM tasks WHERE prev_id = ? AND id != ? AND deleted_at IS NULL LIMIT 1;"
                    )
                    defer { sqlite3_finalize(sChk) }
                    SQLiteDatabase.bindInt(sChk, index: 1, reqPrev)
                    SQLiteDatabase.bindInt(sChk, index: 2, id)
                    if sqlite3_step(sChk) == SQLITE_ROW {
                        ok = false
                    }
                }
                if ok {
                    // 防成环遍历
                    var walk: Int? = reqPrev
                    var seen = Set<Int>([id])
                    while let w = walk {
                        if seen.contains(w) { ok = false; break }
                        seen.insert(w)
                        let wStmt = try SQLiteDatabase.prepare(
                            conn,
                            sql: "SELECT prev_id FROM tasks WHERE id = ? AND deleted_at IS NULL LIMIT 1;"
                        )
                        defer { sqlite3_finalize(wStmt) }
                        SQLiteDatabase.bindInt(wStmt, index: 1, w)
                        walk = (sqlite3_step(wStmt) == SQLITE_ROW) ? SQLiteDatabase.colInt(wStmt, 0) : nil
                    }
                }
                if !ok {
                    resolvedPrevID = listChanged ? nil : (cur.prev_id == reqPrev ? nil : cur.prev_id)
                }
            }

            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                UPDATE tasks
                SET title = ?, notes = ?, list_id = ?, prev_id = ?, priority = ?, due_at = ?, plan_at = ?,
                    reminder_at = ?, remind_offset_min = ?, duration_min = ?, bucket = ?, recur_json = ?, updated_at = ?
                WHERE id = ?;
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, nextTitle)
            SQLiteDatabase.bindText(stmt, index: 2, nextNotes)
            SQLiteDatabase.bindInt(stmt, index: 3, nextListID)
            SQLiteDatabase.bindInt(stmt, index: 4, resolvedPrevID)
            SQLiteDatabase.bindInt(stmt, index: 5, nextPriority)
            SQLiteDatabase.bindText(stmt, index: 6, nextDue)
            SQLiteDatabase.bindText(stmt, index: 7, nextPlan)
            SQLiteDatabase.bindText(stmt, index: 8, nextReminder)
            SQLiteDatabase.bindInt(stmt, index: 9, nextRemindOff)
            SQLiteDatabase.bindInt(stmt, index: 10, nextDuration)
            SQLiteDatabase.bindText(stmt, index: 11, nextBucket.rawValue)
            SQLiteDatabase.bindText(stmt, index: 12, recurStr)
            SQLiteDatabase.bindText(stmt, index: 13, nowISO)
            SQLiteDatabase.bindInt(stmt, index: 14, id)
            try SQLiteDatabase.stepDone(stmt, conn, context: "更新任务 #\(id)")
        }

        return try fetchTask(byID: id) ?? cur
    }

    public func completeTask(id: Int, in tz: TimeZone, now: Date = Date()) throws -> CompleteOutcome {
        guard let cur = try fetchTask(byID: id) else {
            throw SQLiteDatabase.DBError.stepFailed("任务 #\(id) 不存在")
        }
        let nowISO = TimeZoneHelper.formatISO(now)
        let prevDue = cur.due_at
        let prevPlan = cur.plan_at
        let prevStatus = cur.status
        let prevCompletedAt = cur.completed_at

        var completionRowID: Int?
        try db.inTransaction { conn in
            // 1. 记录完成日志（保存 `previous_due_at` 以便撤销循环打卡时精准回拨）
            let logIns = try SQLiteDatabase.prepare(
                conn,
                sql: "INSERT INTO completions (task_id, task_title, list_kind, completed_at, previous_due_at) VALUES (?, ?, ?, ?, ?);"
            )
            defer { sqlite3_finalize(logIns) }
            SQLiteDatabase.bindInt(logIns, index: 1, id)
            SQLiteDatabase.bindText(logIns, index: 2, cur.title)
            SQLiteDatabase.bindText(logIns, index: 3, (cur.list?.kind ?? .none).rawValue)
            SQLiteDatabase.bindText(logIns, index: 4, nowISO)
            SQLiteDatabase.bindText(logIns, index: 5, prevDue)
            try SQLiteDatabase.stepDone(logIns, conn, context: "写入完成日志")
            completionRowID = Int(sqlite3_last_insert_rowid(conn))

            if let rule = cur.recur, let seedISO = cur.due_at ?? cur.plan_at {
                // 按服务端同口径计算每日循环连续完成天数（仅 daily 且在 bread/tennis 清单或通用每日循环按日历日去重求连签）
                let computedStreak = (rule.freq == .daily && rule.interval == 1)
                    ? try Self.computeConsecutiveDailyStreakInTx(conn, taskID: id, todayYMD: TimeZoneHelper.todayKey(now: now, in: tz), in: tz)
                    : (cur.streak ?? 0)

                if let nextDue = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: seedISO, in: tz, completedAtISO: nowISO) {
                    // 对齐服务端 `completeTaskInTx`：plan_at 非空时同步推进至 nextDue；reminder_at 按周期差值同步顺延
                    let nextPlan: String? = (cur.plan_at != nil) ? nextDue : nil
                    var nextReminder: String? = cur.reminder_at
                    if let oldRem = cur.reminder_at,
                       let oldRemDate = TimeZoneHelper.parseISO(oldRem, defaultTimeZone: tz),
                       let oldSeedDate = TimeZoneHelper.parseISO(seedISO, defaultTimeZone: tz),
                       let nextSeedDate = TimeZoneHelper.parseISO(nextDue, defaultTimeZone: tz) {
                        let delta = nextSeedDate.timeIntervalSince(oldSeedDate)
                        nextReminder = TimeZoneHelper.formatISO(oldRemDate.addingTimeInterval(delta))
                    }

                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE tasks SET due_at = ?, plan_at = ?, reminder_at = ?, streak = ?, updated_at = ? WHERE id = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, nextDue)
                    SQLiteDatabase.bindText(upd, index: 2, nextPlan)
                    SQLiteDatabase.bindText(upd, index: 3, nextReminder)
                    SQLiteDatabase.bindInt(upd, index: 4, computedStreak)
                    SQLiteDatabase.bindText(upd, index: 5, nowISO)
                    SQLiteDatabase.bindInt(upd, index: 6, id)
                    try SQLiteDatabase.stepDone(upd, conn, context: "推进循环任务 #\(id)")
                } else {
                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE tasks SET status = 'done', completed_at = ?, streak = ?, updated_at = ? WHERE id = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, nowISO)
                    SQLiteDatabase.bindInt(upd, index: 2, computedStreak)
                    SQLiteDatabase.bindText(upd, index: 3, nowISO)
                    SQLiteDatabase.bindInt(upd, index: 4, id)
                    try SQLiteDatabase.stepDone(upd, conn, context: "完结到期循环任务 #\(id)")
                }
            } else {
                // 普通任务（父任务与当时未完成的子任务共享同一 `nowISO` 时间戳，支持撤销时精准级联还原！）
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'done', completed_at = ?, updated_at = ? WHERE id = ? OR (parent_id = ? AND deleted_at IS NULL AND status = 'pending');"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindText(upd, index: 1, nowISO)
                SQLiteDatabase.bindText(upd, index: 2, nowISO)
                SQLiteDatabase.bindInt(upd, index: 3, id)
                SQLiteDatabase.bindInt(upd, index: 4, id)
                try SQLiteDatabase.stepDone(upd, conn, context: "完成任务及子任务 #\(id)")
            }
        }

        let updated = try fetchTask(byID: id) ?? cur
        var allSubsCleared = false
        if let pid = cur.parent_id, let parent = try fetchTask(byID: pid) {
            allSubsCleared = parent.subtasks.total > 0 && parent.subtasks.done == parent.subtasks.total
        }
        return CompleteOutcome(
            updatedTask: updated,
            previousDueAt: prevDue,
            previousPlanAt: prevPlan,
            previousStatus: prevStatus,
            previousCompletedAt: prevCompletedAt,
            completionRowID: completionRowID,
            allSubtasksJustCleared: allSubsCleared
        )
    }

    /// 撤销完成（同时兼容点击真实任务与点击 `-900_000 - log.id` 合成完成行；自动清理最近一条 `completions` 日志并级联还原同刻完成的子任务）
    @discardableResult
    public func uncompleteTask(
        id: Int,
        restoreDueAt: String? = nil,
        completionRowID: Int? = nil,
        in tz: TimeZone = .current
    ) throws -> TaskItem? {
        let nowISO = TimeZoneHelper.formatISO(Date())
        var resolvedTaskID = id
        var explicitLogID = completionRowID

        if id <= -900_000 && explicitLogID == nil {
            explicitLogID = -900_000 - id
        }

        try db.inTransaction { conn in
            var logPrevDue: String?
            if let cid = explicitLogID {
                let q = try SQLiteDatabase.prepare(conn, sql: "SELECT task_id, previous_due_at FROM completions WHERE id = ? LIMIT 1;")
                defer { sqlite3_finalize(q) }
                SQLiteDatabase.bindInt(q, index: 1, cid)
                if sqlite3_step(q) == SQLITE_ROW {
                    if resolvedTaskID <= -900_000, let tid = SQLiteDatabase.colInt(q, 0) {
                        resolvedTaskID = tid
                    }
                    logPrevDue = SQLiteDatabase.colString(q, 1)
                }
                let delLog = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE id = ?;")
                defer { sqlite3_finalize(delLog) }
                SQLiteDatabase.bindInt(delLog, index: 1, cid)
                try SQLiteDatabase.stepDone(delLog, conn, context: "移除完成记录 #\(cid)")
            } else {
                // 未传 `completionRowID`（例如用户直接点击勾选钮取消完成）时，自动查找并删除该任务最近一条 `completions`！
                let latestQ = try SQLiteDatabase.prepare(
                    conn,
                    sql: "SELECT id, previous_due_at FROM completions WHERE task_id = ? ORDER BY id DESC LIMIT 1;"
                )
                defer { sqlite3_finalize(latestQ) }
                SQLiteDatabase.bindInt(latestQ, index: 1, resolvedTaskID)
                if sqlite3_step(latestQ) == SQLITE_ROW, let foundLogID = SQLiteDatabase.colInt(latestQ, 0) {
                    logPrevDue = SQLiteDatabase.colString(latestQ, 1)
                    let delLatest = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE id = ?;")
                    defer { sqlite3_finalize(delLatest) }
                    SQLiteDatabase.bindInt(delLatest, index: 1, foundLogID)
                    try SQLiteDatabase.stepDone(delLatest, conn, context: "移除最近一条完成记录")
                }
            }

            // 查询父任务原 completed_at 与是否含循环规则
            let taskQ = try SQLiteDatabase.prepare(conn, sql: "SELECT completed_at, plan_at, recur_json FROM tasks WHERE id = ? LIMIT 1;")
            defer { sqlite3_finalize(taskQ) }
            SQLiteDatabase.bindInt(taskQ, index: 1, resolvedTaskID)
            var parentCompletedStamp: String?
            var hasPlanAt = false
            var isRecurring = false
            if sqlite3_step(taskQ) == SQLITE_ROW {
                parentCompletedStamp = SQLiteDatabase.colString(taskQ, 0)
                hasPlanAt = SQLiteDatabase.colString(taskQ, 1) != nil
                isRecurring = SQLiteDatabase.colString(taskQ, 2) != nil
            }

            let targetRestoreDue = restoreDueAt ?? (isRecurring ? logPrevDue : nil)
            let nextStreak = isRecurring
                ? try Self.computeConsecutiveDailyStreakInTx(conn, taskID: resolvedTaskID, todayYMD: TimeZoneHelper.todayKey(in: tz), in: tz)
                : 0

            if let due = targetRestoreDue {
                let nextPlan: String? = hasPlanAt ? due : nil
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'pending', completed_at = NULL, due_at = ?, plan_at = COALESCE(?, plan_at), streak = ?, updated_at = ? WHERE id = ?;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, due)
                SQLiteDatabase.bindText(stmt, index: 2, nextPlan)
                SQLiteDatabase.bindInt(stmt, index: 3, nextStreak)
                SQLiteDatabase.bindText(stmt, index: 4, nowISO)
                SQLiteDatabase.bindInt(stmt, index: 5, resolvedTaskID)
                try SQLiteDatabase.stepDone(stmt, conn, context: "回拨循环任务 #\(resolvedTaskID)")
            } else {
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'pending', completed_at = NULL, updated_at = ? WHERE id = ?;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, nowISO)
                SQLiteDatabase.bindInt(stmt, index: 2, resolvedTaskID)
                try SQLiteDatabase.stepDone(stmt, conn, context: "撤销普通任务 #\(resolvedTaskID)")

                // 级联还原与父任务同一时刻被自动勾完的子任务（更早单独完成的子任务保持已完成，严守 `docs/api.md`）
                if let stamp = parentCompletedStamp {
                    let subCompDel = try SQLiteDatabase.prepare(
                        conn,
                        sql: "DELETE FROM completions WHERE completed_at = ? AND task_id IN (SELECT id FROM tasks WHERE parent_id = ? AND deleted_at IS NULL);"
                    )
                    defer { sqlite3_finalize(subCompDel) }
                    SQLiteDatabase.bindText(subCompDel, index: 1, stamp)
                    SQLiteDatabase.bindInt(subCompDel, index: 2, resolvedTaskID)
                    try SQLiteDatabase.stepDone(subCompDel, conn, context: "清理同刻级联完成子任务的日志")

                    let subStmt = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE tasks SET status = 'pending', completed_at = NULL, updated_at = ? WHERE parent_id = ? AND deleted_at IS NULL AND completed_at = ?;"
                    )
                    defer { sqlite3_finalize(subStmt) }
                    SQLiteDatabase.bindText(subStmt, index: 1, nowISO)
                    SQLiteDatabase.bindInt(subStmt, index: 2, resolvedTaskID)
                    SQLiteDatabase.bindText(subStmt, index: 3, stamp)
                    try SQLiteDatabase.stepDone(subStmt, conn, context: "级联还原同刻完成子任务")
                }
            }
        }
        return try fetchTask(byID: resolvedTaskID)
    }

    public func softDeleteTask(id: Int, sharedStamp: String? = nil) throws -> String {
        let realID = id <= -900_000 ? (-900_000 - id) : id
        if id <= -900_000 {
            // 若针对合成循环打卡行单独点抹去，仅移除该次打卡记录
            try db.performSync { conn in
                let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE id = ?;")
                defer { sqlite3_finalize(del) }
                SQLiteDatabase.bindInt(del, index: 1, realID)
                try SQLiteDatabase.stepDone(del, conn, context: "删除单次打卡日志")
            }
            return sharedStamp ?? TimeZoneHelper.formatISO(Date())
        }

        let stamp = sharedStamp ?? TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE (id = ? OR parent_id = ?) AND deleted_at IS NULL;"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, stamp)
            SQLiteDatabase.bindText(stmt, index: 2, stamp)
            SQLiteDatabase.bindInt(stmt, index: 3, id)
            SQLiteDatabase.bindInt(stmt, index: 4, id)
            try SQLiteDatabase.stepDone(stmt, conn, context: "软删除任务 #\(id)")

            // 软删除时同步置空活跃直接后继的 `prev_id`，使前驱后续可合法挂接新任务（严守 `AGENTS.md`）
            let detachSucc = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE tasks SET prev_id = NULL, updated_at = ? WHERE prev_id = ? AND deleted_at IS NULL;"
            )
            defer { sqlite3_finalize(detachSucc) }
            SQLiteDatabase.bindText(detachSucc, index: 1, stamp)
            SQLiteDatabase.bindInt(detachSucc, index: 2, id)
            try SQLiteDatabase.stepDone(detachSucc, conn, context: "软删断开后继延续链")
        }
        return stamp
    }

    public func restoreSoftDeletedTask(id: Int, deletedStamp: String) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            // 还原前检查原前驱是否已被删除、变清单或接了新后继；若是则还原为独立任务（严守 `AGENTS.md` 一个前驱不挂双后继）
            let q = try SQLiteDatabase.prepare(conn, sql: "SELECT prev_id, list_id FROM tasks WHERE id = ? LIMIT 1;")
            defer { sqlite3_finalize(q) }
            SQLiteDatabase.bindInt(q, index: 1, id)
            var shouldClearPrev = false
            if sqlite3_step(q) == SQLITE_ROW, let oldPrev = SQLiteDatabase.colInt(q, 0) {
                let curList = SQLiteDatabase.colInt(q, 1)
                let pChk = try SQLiteDatabase.prepare(
                    conn,
                    sql: "SELECT list_id FROM tasks WHERE id = ? AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;"
                )
                defer { sqlite3_finalize(pChk) }
                SQLiteDatabase.bindInt(pChk, index: 1, oldPrev)
                if sqlite3_step(pChk) == SQLITE_ROW {
                    let pList = SQLiteDatabase.colInt(pChk, 0)
                    if pList != curList {
                        shouldClearPrev = true
                    } else {
                        let dupChk = try SQLiteDatabase.prepare(
                            conn,
                            sql: "SELECT 1 FROM tasks WHERE prev_id = ? AND id != ? AND deleted_at IS NULL LIMIT 1;"
                        )
                        defer { sqlite3_finalize(dupChk) }
                        SQLiteDatabase.bindInt(dupChk, index: 1, oldPrev)
                        SQLiteDatabase.bindInt(dupChk, index: 2, id)
                        if sqlite3_step(dupChk) == SQLITE_ROW {
                            shouldClearPrev = true
                        }
                    }
                } else {
                    shouldClearPrev = true
                }
            }

            if shouldClearPrev {
                let clr = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET prev_id = NULL WHERE id = ?;")
                defer { sqlite3_finalize(clr) }
                SQLiteDatabase.bindInt(clr, index: 1, id)
                try SQLiteDatabase.stepDone(clr, conn, context: "还原冲突断链 #\(id)")
            }

            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE tasks SET deleted_at = NULL, updated_at = ? WHERE id = ? OR (parent_id = ? AND deleted_at = ?);"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, nowISO)
            SQLiteDatabase.bindInt(stmt, index: 2, id)
            SQLiteDatabase.bindInt(stmt, index: 3, id)
            SQLiteDatabase.bindText(stmt, index: 4, deletedStamp)
            try SQLiteDatabase.stepDone(stmt, conn, context: "还原软删除任务 #\(id)")
        }
    }

    /// 按主键 $O(1)$ 索引点查单条任务（附带其所属清单、标签、子任务进度与所在延续链，彻底告别全表扫描）
    public func fetchTask(byID id: Int) throws -> TaskItem? {
        try db.performSync { (conn) -> TaskItem? in
            let sql = """
            SELECT k.id, k.client_temp_id, k.list_id, k.parent_id, k.prev_id, k.title, k.notes, k.priority,
                   k.due_at, k.plan_at, k.reminder_at, k.remind_offset_min, k.duration_min, k.bucket,
                   k.recur_json, k.status, k.completed_at, k.sort_order, k.streak,
                   l.name, l.kind, l.color, l.sort_order
            FROM tasks k
            LEFT JOIN lists l ON l.id = k.list_id
            WHERE k.id = ? AND k.deleted_at IS NULL
            LIMIT 1;
            """
            let stmt = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindInt(stmt, index: 1, id)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

            let tid = SQLiteDatabase.colInt(stmt, 0) ?? id
            let listID = SQLiteDatabase.colInt(stmt, 2)
            let parentID = SQLiteDatabase.colInt(stmt, 3)
            let prevID = SQLiteDatabase.colInt(stmt, 4)
            let recur = SQLiteDatabase.colString(stmt, 14)
                .flatMap { $0.data(using: .utf8) }
                .flatMap { try? JSONDecoder().decode(RecurRule.self, from: $0) }
            let streak = SQLiteDatabase.colInt(stmt, 18)

            var taskList: TaskList?
            if let lid = listID, let lName = SQLiteDatabase.colString(stmt, 19) {
                taskList = TaskList(
                    id: lid,
                    name: lName,
                    kind: ListKind(rawValue: SQLiteDatabase.colString(stmt, 20) ?? "custom") ?? .custom,
                    color: SQLiteDatabase.colString(stmt, 21) ?? "#86632F",
                    sort_order: SQLiteDatabase.colInt(stmt, 22) ?? 0
                )
            }

            var tags: [TaskTag] = []
            let tStmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT g.id, g.name, g.color FROM task_tags tt JOIN tags g ON g.id = tt.tag_id WHERE tt.task_id = ? ORDER BY g.name ASC;"
            )
            defer { sqlite3_finalize(tStmt) }
            SQLiteDatabase.bindInt(tStmt, index: 1, tid)
            while sqlite3_step(tStmt) == SQLITE_ROW {
                tags.append(TaskTag(
                    id: SQLiteDatabase.colInt(tStmt, 0) ?? 0,
                    name: SQLiteDatabase.colString(tStmt, 1) ?? "",
                    color: SQLiteDatabase.colString(tStmt, 2) ?? "#86632F"
                ))
            }

            var subSummary: SubtaskSummary?
            if parentID == nil {
                let sStmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "SELECT COUNT(*), COALESCE(SUM(CASE WHEN status = 'done' THEN 1 ELSE 0 END), 0) FROM tasks WHERE parent_id = ? AND deleted_at IS NULL;"
                )
                defer { sqlite3_finalize(sStmt) }
                SQLiteDatabase.bindInt(sStmt, index: 1, tid)
                if sqlite3_step(sStmt) == SQLITE_ROW {
                    let total = SQLiteDatabase.colInt(sStmt, 0) ?? 0
                    let done = SQLiteDatabase.colInt(sStmt, 1) ?? 0
                    if total > 0 {
                        subSummary = SubtaskSummary(done: done, total: total)
                    }
                }
            }

            var chainInfo: ChainInfo?
            if parentID == nil {
                var hasNext = false
                let nChk = try SQLiteDatabase.prepare(conn, sql: "SELECT 1 FROM tasks WHERE prev_id = ? AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;")
                defer { sqlite3_finalize(nChk) }
                SQLiteDatabase.bindInt(nChk, index: 1, tid)
                if sqlite3_step(nChk) == SQLITE_ROW { hasNext = true }

                if prevID != nil || hasNext {
                    var seen = Set<Int>([tid])
                    var backward: [(id: Int, done: Bool)] = []
                    var curPrev = prevID
                    while let p = curPrev, !seen.contains(p) {
                        let pStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT prev_id, status FROM tasks WHERE id = ? AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;")
                        defer { sqlite3_finalize(pStmt) }
                        SQLiteDatabase.bindInt(pStmt, index: 1, p)
                        guard sqlite3_step(pStmt) == SQLITE_ROW else { break }
                        let pDone = (SQLiteDatabase.colString(pStmt, 1) == "done")
                        backward.append((p, pDone))
                        seen.insert(p)
                        curPrev = SQLiteDatabase.colInt(pStmt, 0)
                    }
                    let selfDone = (SQLiteDatabase.colString(stmt, 15) == "done")
                    var chainNodes: [(id: Int, done: Bool)] = Array(backward.reversed()) + [(tid, selfDone)]
                    var curTail = tid
                    while true {
                        let fStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id, status FROM tasks WHERE prev_id = ? AND deleted_at IS NULL AND parent_id IS NULL ORDER BY id ASC LIMIT 1;")
                        defer { sqlite3_finalize(fStmt) }
                        SQLiteDatabase.bindInt(fStmt, index: 1, curTail)
                        guard sqlite3_step(fStmt) == SQLITE_ROW, let nID = SQLiteDatabase.colInt(fStmt, 0), !seen.contains(nID) else { break }
                        let nDone = (SQLiteDatabase.colString(fStmt, 1) == "done")
                        chainNodes.append((nID, nDone))
                        seen.insert(nID)
                        curTail = nID
                    }
                    if chainNodes.count >= 2, let pos0 = chainNodes.firstIndex(where: { $0.id == tid }) {
                        chainInfo = ChainInfo(pos: pos0 + 1, total: chainNodes.count, lit: chainNodes.map(\.done))
                    }
                }
            }

            return TaskItem(
                id: tid,
                clientTempID: SQLiteDatabase.colString(stmt, 1),
                list_id: listID,
                parent_id: parentID,
                prev_id: prevID,
                chain: chainInfo,
                title: SQLiteDatabase.colString(stmt, 5) ?? "",
                notes: SQLiteDatabase.colString(stmt, 6) ?? "",
                priority: SQLiteDatabase.colInt(stmt, 7) ?? 0,
                due_at: SQLiteDatabase.colString(stmt, 8),
                plan_at: SQLiteDatabase.colString(stmt, 9),
                reminder_at: SQLiteDatabase.colString(stmt, 10),
                remind_offset_min: SQLiteDatabase.colInt(stmt, 11),
                duration_min: SQLiteDatabase.colInt(stmt, 12),
                bucket: TaskBucket(rawValue: SQLiteDatabase.colString(stmt, 13) ?? "active") ?? .active,
                recur: recur,
                status: TaskStatus(rawValue: SQLiteDatabase.colString(stmt, 15) ?? "pending") ?? .pending,
                completed_at: SQLiteDatabase.colString(stmt, 16),
                sort_order: SQLiteDatabase.colInt(stmt, 17) ?? 0,
                list: taskList,
                subtasks: subSummary ?? SubtaskSummary(),
                tags: tags,
                streak: (streak ?? 0) > 0 ? streak : nil
            )
        }
    }

    // MARK: - 联机缓存合并与 Outbox 离线队列（含永久错误隔离与恢复）

    public func enqueueMutation(_ item: MutationItem) throws {
        let targetJSON = try item.target_id.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
        let payloadJSON = try item.payload.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                INSERT OR REPLACE INTO outbox_mutations
                (mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error)
                VALUES (?, ?, ?, ?, ?, ?, NULL, 0);
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, item.mutation_id)
            SQLiteDatabase.bindText(stmt, index: 2, item.op.rawValue)
            SQLiteDatabase.bindText(stmt, index: 3, item.temp_id)
            SQLiteDatabase.bindText(stmt, index: 4, targetJSON)
            SQLiteDatabase.bindText(stmt, index: 5, payloadJSON)
            SQLiteDatabase.bindDouble(stmt, index: 6, item.created_at)
            try SQLiteDatabase.stepDone(stmt, conn, context: "入队离线变更 \(item.op.rawValue)")
        }
    }

    /// 撤销软删时，若对应的 `task.delete` 尚在本地离线队列未发出，直接从队列移除并返回 `true`
    public func cancelQueuedDeleteIfPresent(for target: TargetRef) throws -> Bool {
        let rows = try loadOutbox(includePermanentErrors: true)
        let hitSeqs = rows.filter { $0.item.op == .taskDelete && $0.item.target_id == target }.map(\.seq)
        guard !hitSeqs.isEmpty else { return false }
        try db.inTransaction { conn in
            for seq in hitSeqs {
                let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM outbox_mutations WHERE seq = ?;")
                defer { sqlite3_finalize(del) }
                SQLiteDatabase.bindInt(del, index: 1, seq)
                try SQLiteDatabase.stepDone(del, conn, context: "撤回待发删除队列")
            }
        }
        return true
    }

    public func loadOutbox(includePermanentErrors: Bool = false) throws -> [StoredOutboxRow] {
        try db.performSync { conn in
            let sql = includePermanentErrors
                ? "SELECT seq, mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error FROM outbox_mutations ORDER BY seq ASC;"
                : "SELECT seq, mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error FROM outbox_mutations WHERE is_permanent_error = 0 ORDER BY seq ASC;"
            let stmt = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(stmt) }
            var rows: [StoredOutboxRow] = []
            let dec = JSONDecoder()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let seq = SQLiteDatabase.colInt(stmt, 0) ?? 0
                let mid = SQLiteDatabase.colString(stmt, 1) ?? UUID().uuidString
                let opRaw = SQLiteDatabase.colString(stmt, 2) ?? "task.create"
                guard let op = MutationOp(rawValue: opRaw) else { continue }
                let tempID = SQLiteDatabase.colString(stmt, 3)
                let targetRef = SQLiteDatabase.colString(stmt, 4)
                    .flatMap { $0.data(using: .utf8) }
                    .flatMap { try? dec.decode(TargetRef.self, from: $0) }
                let payload = SQLiteDatabase.colString(stmt, 5)
                    .flatMap { $0.data(using: .utf8) }
                    .flatMap { try? dec.decode([String: JSONValue].self, from: $0) }
                let createdAt = SQLiteDatabase.colDouble(stmt, 6) ?? 0
                let lastError = SQLiteDatabase.colString(stmt, 7)
                let isPerm = (SQLiteDatabase.colInt(stmt, 8) ?? 0) != 0
                rows.append(StoredOutboxRow(
                    seq: seq,
                    item: MutationItem(mutation_id: mid, op: op, temp_id: tempID, target_id: targetRef, payload: payload, created_at: createdAt),
                    lastError: lastError,
                    isPermanentError: isPerm
                ))
            }
            return rows
        }
    }

    public func loadPermanentErrorOutbox() throws -> [StoredOutboxRow] {
        try loadOutbox(includePermanentErrors: true).filter(\.isPermanentError)
    }

    /// 将因远端清单/父任务已被删而触发 404/424 的离线新建任务剥离 `list_id` / `parent_id` 改存至收集箱重新入队
    public func retryPermanentErrorsInInbox() throws {
        let failed = try loadPermanentErrorOutbox()
        guard !failed.isEmpty else { return }
        try db.inTransaction { conn in
            for row in failed {
                var item = row.item
                // 更换新 mutation_id 以免命中服务端幂等失败缓存
                item.mutation_id = UUID().uuidString.lowercased()
                if item.op == .taskCreate, var p = item.payload {
                    p.removeValue(forKey: "list_id")
                    p.removeValue(forKey: "parent_id")
                    p.removeValue(forKey: "prev_id")
                    p["bucket"] = .string("active")
                    item.payload = p
                    if let tmpID = item.temp_id, !tmpID.isEmpty {
                        let rstTask = try SQLiteDatabase.prepare(
                            conn,
                            sql: "UPDATE tasks SET list_id = NULL, parent_id = NULL, prev_id = NULL, bucket = 'active' WHERE client_temp_id = ?;"
                        )
                        defer { sqlite3_finalize(rstTask) }
                        SQLiteDatabase.bindText(rstTask, index: 1, tmpID)
                        try SQLiteDatabase.stepDone(rstTask, conn, context: "剥离失败离线任务清单/父子/延续链引用至收集箱")
                    }
                }
                let pJSON = try item.payload.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE outbox_mutations SET mutation_id = ?, payload_json = ?, last_error = NULL, is_permanent_error = 0 WHERE seq = ?;"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindText(upd, index: 1, item.mutation_id)
                SQLiteDatabase.bindText(upd, index: 2, pJSON)
                SQLiteDatabase.bindInt(upd, index: 3, row.seq)
                try SQLiteDatabase.stepDone(upd, conn, context: "重置失败离线项重试")
            }
        }
    }

    public func discardPermanentErrorOutbox() throws {
        try db.performSync { conn in
            let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM outbox_mutations WHERE is_permanent_error = 1;")
            defer { sqlite3_finalize(del) }
            try SQLiteDatabase.stepDone(del, conn, context: "清除永久失败离线队列")
        }
    }

    /// 完成一批 `/sync/push` 后更新队列并将本地负数临时 ID 安全晋升为服务端正整数 ID（返回 `negID -> serverID` 供 UI 映射 `undoStack`）
    @discardableResult
    public func completeOutboxPush(
        succeededMutationIDs: Set<String>,
        idMap: [String: Int],
        failuresByMutationID: [String: (status: Int, message: String)]
    ) throws -> [Int: Int] {
        let existing = try loadOutbox(includePermanentErrors: true)
        var negToServerID: [Int: Int] = [:]

        try db.inTransaction { conn in
            for row in existing {
                if succeededMutationIDs.contains(row.item.mutation_id) {
                    let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM outbox_mutations WHERE seq = ?;")
                    defer { sqlite3_finalize(del) }
                    SQLiteDatabase.bindInt(del, index: 1, row.seq)
                    try SQLiteDatabase.stepDone(del, conn, context: "出队已成功离线项")
                } else {
                    let rewritten = row.item.rewritten(with: idMap)
                    let tJSON = try rewritten.target_id.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
                    let pJSON = try rewritten.payload.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
                    let failInfo = failuresByMutationID[row.item.mutation_id]
                    let isPerm = failInfo.map { Self.permanentHTTPStatuses.contains($0.status) } ?? row.isPermanentError
                    let errMsg = failInfo?.message ?? row.lastError

                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE outbox_mutations SET target_ref_json = ?, payload_json = ?, last_error = ?, is_permanent_error = ? WHERE seq = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, tJSON)
                    SQLiteDatabase.bindText(upd, index: 2, pJSON)
                    SQLiteDatabase.bindText(upd, index: 3, errMsg)
                    SQLiteDatabase.bindInt(upd, index: 4, isPerm ? 1 : 0)
                    SQLiteDatabase.bindInt(upd, index: 5, row.seq)
                    try SQLiteDatabase.stepDone(upd, conn, context: "更新待发离线项状态")
                }
            }

            // 将本地负数临时任务 ID 晋升为服务端正整数 ID（完整迁移 `task_tags`、`completions` 与子任务 `parent_id`！）
            for (tempID, serverID) in idMap {
                let findStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM tasks WHERE client_temp_id = ? LIMIT 1;")
                defer { sqlite3_finalize(findStmt) }
                SQLiteDatabase.bindText(findStmt, index: 1, tempID)
                if sqlite3_step(findStmt) == SQLITE_ROW, let negID = SQLiteDatabase.colInt(findStmt, 0), negID < 0 {
                    negToServerID[negID] = serverID

                    // 1. 收集原有标签绑定并暂删，防与可能已拉回的 `serverID` 冲突
                    var savedTagIDs: [Int] = []
                    let tagSel = try SQLiteDatabase.prepare(conn, sql: "SELECT tag_id FROM task_tags WHERE task_id = ?;")
                    defer { sqlite3_finalize(tagSel) }
                    SQLiteDatabase.bindInt(tagSel, index: 1, negID)
                    while sqlite3_step(tagSel) == SQLITE_ROW {
                        if let tid = SQLiteDatabase.colInt(tagSel, 0) { savedTagIDs.append(tid) }
                    }
                    let tagDel = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM task_tags WHERE task_id = ?;")
                    defer { sqlite3_finalize(tagDel) }
                    SQLiteDatabase.bindInt(tagDel, index: 1, negID)
                    try SQLiteDatabase.stepDone(tagDel, conn, context: "解绑临时任务标签")

                    // 2. 收集并暂解绑子任务
                    var childIDs: [Int] = []
                    let childrenStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM tasks WHERE parent_id = ?;")
                    defer { sqlite3_finalize(childrenStmt) }
                    SQLiteDatabase.bindInt(childrenStmt, index: 1, negID)
                    while sqlite3_step(childrenStmt) == SQLITE_ROW {
                        if let cid = SQLiteDatabase.colInt(childrenStmt, 0) { childIDs.append(cid) }
                    }
                    if !childIDs.isEmpty {
                        let detach = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET parent_id = NULL WHERE parent_id = ?;")
                        defer { sqlite3_finalize(detach) }
                        SQLiteDatabase.bindInt(detach, index: 1, negID)
                        try SQLiteDatabase.stepDone(detach, conn, context: "暂解绑子任务")
                    }

                    // 3. 移除可能已被并发拉回的同 serverID 占位行，再将 negID 原地晋升为 serverID
                    let delDup = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tasks WHERE id = ?;")
                    defer { sqlite3_finalize(delDup) }
                    SQLiteDatabase.bindInt(delDup, index: 1, serverID)
                    try SQLiteDatabase.stepDone(delDup, conn, context: "清理服务端重复行")

                    let promote = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET id = ?, client_temp_id = NULL WHERE id = ?;")
                    defer { sqlite3_finalize(promote) }
                    SQLiteDatabase.bindInt(promote, index: 1, serverID)
                    SQLiteDatabase.bindInt(promote, index: 2, negID)
                    try SQLiteDatabase.stepDone(promote, conn, context: "晋升临时主键 \(negID)->\(serverID)")

                    // 4. 恢复标签、子任务与完成记录关联
                    for tid in savedTagIDs {
                        let rebindTag = try SQLiteDatabase.prepare(conn, sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);")
                        defer { sqlite3_finalize(rebindTag) }
                        SQLiteDatabase.bindInt(rebindTag, index: 1, serverID)
                        SQLiteDatabase.bindInt(rebindTag, index: 2, tid)
                        try SQLiteDatabase.stepDone(rebindTag, conn, context: "恢复晋升任务标签")
                    }

                    for cid in childIDs {
                        let actualChildID = negToServerID[cid] ?? cid
                        let reattach = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET parent_id = ? WHERE id = ?;")
                        defer { sqlite3_finalize(reattach) }
                        SQLiteDatabase.bindInt(reattach, index: 1, serverID)
                        SQLiteDatabase.bindInt(reattach, index: 2, actualChildID)
                        try SQLiteDatabase.stepDone(reattach, conn, context: "重绑晋升父任务的子任务")
                    }

                    let updComp = try SQLiteDatabase.prepare(conn, sql: "UPDATE completions SET task_id = ? WHERE task_id = ?;")
                    defer { sqlite3_finalize(updComp) }
                    SQLiteDatabase.bindInt(updComp, index: 1, serverID)
                    SQLiteDatabase.bindInt(updComp, index: 2, negID)
                    try SQLiteDatabase.stepDone(updComp, conn, context: "更新晋升任务的完成记录")

                    let updPrev = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET prev_id = ? WHERE prev_id = ?;")
                    defer { sqlite3_finalize(updPrev) }
                    SQLiteDatabase.bindInt(updPrev, index: 1, serverID)
                    SQLiteDatabase.bindInt(updPrev, index: 2, negID)
                    try SQLiteDatabase.stepDone(updPrev, conn, context: "迁移晋升任务的延续链后继引用")

                    // 5. 同步迁移提醒已投递去重记录，防止离线新建任务触发提醒后因主键晋升重复弹窗
                    let updRem = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE OR IGNORE reminder_deliveries SET task_id = ? WHERE task_id = ?;"
                    )
                    defer { sqlite3_finalize(updRem) }
                    SQLiteDatabase.bindInt(updRem, index: 1, serverID)
                    SQLiteDatabase.bindInt(updRem, index: 2, negID)
                    try SQLiteDatabase.stepDone(updRem, conn, context: "迁移晋升任务的提醒投递记录")

                    let cleanRem = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM reminder_deliveries WHERE task_id = ?;")
                    defer { sqlite3_finalize(cleanRem) }
                    SQLiteDatabase.bindInt(cleanRem, index: 1, negID)
                    try SQLiteDatabase.stepDone(cleanRem, conn, context: "清理旧负数任务提醒投递记录")
                }
            }
        }
        return negToServerID
    }

    public func replaceRemoteBaseline(
        lists: [TaskList],
        tags: [TaskTag],
        tasks: [TaskItem],
        todayRecurringCompletions: [CompletionLogItem] = [],
        remoteCalendarSubscriptions: [RemoteCalendarSubscription]? = nil,
        syncEpoch: Int? = nil,
        syncSeq: Int? = nil
    ) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM deferred_parent_links;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM task_tags WHERE task_id > 0;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM tasks WHERE id > 0;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM lists;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM tags;")

            for list in lists {
                try Self.upsertListInTx(conn, list: list, nowISO: nowISO)
            }
            for tag in tags {
                try Self.upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            }
            let sortedTasks = tasks.sorted { ($0.parent_id == nil ? 0 : 1) < ($1.parent_id == nil ? 0 : 1) }
            for task in sortedTasks {
                try Self.upsertTaskInTx(conn, task: task, nowISO: nowISO)
            }
            try Self.resolveDeferredParentLinksInTx(conn)

            // 将远端今日已打卡的循环任务写入本地 `completions`（不覆盖 `pending` 循环母任务！）
            for log in todayRecurringCompletions {
                let chk = try SQLiteDatabase.prepare(
                    conn,
                    sql: "SELECT 1 FROM completions WHERE task_id = ? AND substr(completed_at, 1, 10) = substr(?, 1, 10) LIMIT 1;"
                )
                defer { sqlite3_finalize(chk) }
                SQLiteDatabase.bindInt(chk, index: 1, log.task_id)
                SQLiteDatabase.bindText(chk, index: 2, log.completed_at)
                if sqlite3_step(chk) != SQLITE_ROW {
                    let ins = try SQLiteDatabase.prepare(
                        conn,
                        sql: "INSERT INTO completions (task_id, task_title, list_kind, completed_at, previous_due_at) VALUES (?, ?, ?, ?, ?);"
                    )
                    defer { sqlite3_finalize(ins) }
                    SQLiteDatabase.bindInt(ins, index: 1, log.task_id)
                    SQLiteDatabase.bindText(ins, index: 2, log.task_title)
                    SQLiteDatabase.bindText(ins, index: 3, log.list_kind.rawValue)
                    SQLiteDatabase.bindText(ins, index: 4, log.completed_at)
                    SQLiteDatabase.bindText(ins, index: 5, log.previous_due_at)
                    try SQLiteDatabase.stepDone(ins, conn, context: "同步远端今日循环打卡日志")
                }
            }

            if let remoteSubs = remoteCalendarSubscriptions {
                let remoteIDs = Set(remoteSubs.map(\.id))
                if remoteIDs.isEmpty {
                    try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM calendar_subscriptions WHERE remote_id IS NOT NULL;")
                } else {
                    let idList = remoteIDs.map(String.init).joined(separator: ",")
                    try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM calendar_subscriptions WHERE remote_id IS NOT NULL AND remote_id NOT IN (\(idList));")
                }
                for rSub in remoteSubs {
                    try Self.upsertRemoteCalSubInTx(conn, remoteSub: rSub, nowISO: nowISO)
                }
            }
            if let ep = syncEpoch {
                try Self.setMetaInTx(conn, key: "sync_epoch", value: String(ep))
            }
            if let sq = syncSeq {
                try Self.setMetaInTx(conn, key: "sync_seq", value: String(sq))
            }
        }
    }

    public func applyIncrementalDelta(
        _ pull: SyncPullResponse,
        syncEpoch: Int? = nil,
        syncSeq: Int? = nil
    ) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for list in (pull.upserts.lists ?? []) {
                try Self.upsertListInTx(conn, list: list, nowISO: nowISO)
            }
            for tag in (pull.upserts.tags ?? []) {
                try Self.upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            }
            let sortedTasks = (pull.upserts.tasks ?? []).sorted { ($0.parent_id == nil ? 0 : 1) < ($1.parent_id == nil ? 0 : 1) }
            for task in sortedTasks {
                try Self.upsertTaskInTx(conn, task: task, nowISO: nowISO)
            }
            try Self.resolveDeferredParentLinksInTx(conn)
            for rSub in (pull.upserts.cal_subs ?? []) {
                try Self.upsertRemoteCalSubInTx(conn, remoteSub: rSub, nowISO: nowISO)
            }
            for del in pull.deletes {
                switch del.entity {
                case "task":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tasks WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    try SQLiteDatabase.stepDone(s, conn, context: "增量删除任务")
                    let cDel = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE task_id = ?;")
                    defer { sqlite3_finalize(cDel) }
                    SQLiteDatabase.bindInt(cDel, index: 1, del.id)
                    try SQLiteDatabase.stepDone(cDel, conn, context: "同步清理已删任务完成日志")
                case "list":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM lists WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    try SQLiteDatabase.stepDone(s, conn, context: "增量删除清单")
                case "tag":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tags WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    try SQLiteDatabase.stepDone(s, conn, context: "增量删除标签")
                case "cal_sub":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM calendar_subscriptions WHERE remote_id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    try SQLiteDatabase.stepDone(s, conn, context: "增量删除远端日历订阅")
                default:
                    break
                }
            }
            if let ep = syncEpoch {
                try Self.setMetaInTx(conn, key: "sync_epoch", value: String(ep))
            }
            if let sq = syncSeq {
                try Self.setMetaInTx(conn, key: "sync_seq", value: String(sq))
            }
        }
    }

    // MARK: - 合并去重指纹记录（附带远端实体 ID 映射，确保后续新增子任务不断层）

    public func mergedRemoteID(forFingerprint fp: String) -> (exists: Bool, remoteID: Int?) {
        (try? db.performSync { conn in
            let s = try SQLiteDatabase.prepare(conn, sql: "SELECT remote_entity_id FROM merged_fingerprints WHERE fingerprint = ? LIMIT 1;")
            defer { sqlite3_finalize(s) }
            SQLiteDatabase.bindText(s, index: 1, fp)
            if sqlite3_step(s) == SQLITE_ROW {
                return (true, SQLiteDatabase.colInt(s, 0))
            }
            return (false, nil)
        }) ?? (false, nil)
    }

    public func hasMergedFingerprint(_ fp: String) -> Bool {
        mergedRemoteID(forFingerprint: fp).exists
    }

    public func markMergedFingerprints(_ records: [(fingerprint: String, remoteEntityID: Int?)]) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for rec in records {
                let s = try SQLiteDatabase.prepare(
                    conn,
                    sql: """
                    INSERT INTO merged_fingerprints (fingerprint, merged_at, remote_entity_id)
                    VALUES (?, ?, ?)
                    ON CONFLICT(fingerprint) DO UPDATE SET remote_entity_id = COALESCE(excluded.remote_entity_id, merged_fingerprints.remote_entity_id);
                    """
                )
                defer { sqlite3_finalize(s) }
                SQLiteDatabase.bindText(s, index: 1, rec.fingerprint)
                SQLiteDatabase.bindText(s, index: 2, nowISO)
                SQLiteDatabase.bindInt(s, index: 3, rec.remoteEntityID)
                try SQLiteDatabase.stepDone(s, conn, context: "记录合并指纹")
            }
        }
    }

    // MARK: - 单机快照与服务端 `guoqian-backup-v1` 双向兼容导入导出

    public func exportSnapshot(timezone: String) throws -> StandaloneBackupSnapshot {
        let tz = TimeZoneHelper.resolve(timezone)
        let today = TimeZoneHelper.todayKey(in: tz)
        let deletedIDs = try fetchSoftDeletedTaskIDs()
        return StandaloneBackupSnapshot(
            version: 3,
            exported_at: TimeZoneHelper.formatISO(Date()),
            timezone: tz.identifier,
            lists: try fetchLists(todayYMD: today, in: tz),
            tags: try fetchTags(),
            tasks: try fetchAllActiveTasksRaw(),
            completions: try fetchActiveCompletionLogs(excludingDeletedIDs: deletedIDs),
            countdowns: try fetchCountdowns(),
            calendar_subscriptions: try fetchCalendarSubscriptions(),
            daily_reviews: try fetchAllDailyReviews()
        )
    }

    public func importSnapshot(_ snapshot: StandaloneBackupSnapshot) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM task_tags;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM tasks;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM lists;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM tags;")
            try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM completions;")

            for list in snapshot.lists {
                try Self.upsertListInTx(conn, list: list, nowISO: nowISO)
            }
            for tag in snapshot.tags {
                try Self.upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            }
            let sortedTasks = snapshot.tasks.sorted { ($0.parent_id ?? 0) < ($1.parent_id ?? 0) }
            for task in sortedTasks {
                try Self.upsertTaskInTx(conn, task: task, nowISO: nowISO)
            }
            for comp in snapshot.completions {
                let ins = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT INTO completions (id, task_id, task_title, list_kind, completed_at, previous_due_at) VALUES (?, ?, ?, ?, ?, ?);"
                )
                defer { sqlite3_finalize(ins) }
                SQLiteDatabase.bindInt(ins, index: 1, comp.id > 0 ? comp.id : nil)
                SQLiteDatabase.bindInt(ins, index: 2, comp.task_id)
                SQLiteDatabase.bindText(ins, index: 3, comp.task_title)
                SQLiteDatabase.bindText(ins, index: 4, comp.list_kind.rawValue)
                SQLiteDatabase.bindText(ins, index: 5, comp.completed_at)
                SQLiteDatabase.bindText(ins, index: 6, comp.previous_due_at)
                try SQLiteDatabase.stepDone(ins, conn, context: "恢复备份完成历史")
            }
            if let countdowns = snapshot.countdowns {
                try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM countdowns;")
                for cd in countdowns {
                    let ins = try SQLiteDatabase.prepare(
                        conn,
                        sql: "INSERT INTO countdowns (id, title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, deleted_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
                    )
                    defer { sqlite3_finalize(ins) }
                    SQLiteDatabase.bindInt(ins, index: 1, cd.id > 0 ? cd.id : nil)
                    SQLiteDatabase.bindText(ins, index: 2, cd.title)
                    SQLiteDatabase.bindText(ins, index: 3, cd.target_ymd)
                    SQLiteDatabase.bindText(ins, index: 4, cd.recurrence.rawValue)
                    SQLiteDatabase.bindText(ins, index: 5, cd.fruit_kind.rawValue)
                    SQLiteDatabase.bindInt(ins, index: 6, cd.is_pinned ? 1 : 0)
                    SQLiteDatabase.bindText(ins, index: 7, cd.notes)
                    SQLiteDatabase.bindInt(ins, index: 8, cd.sort_order)
                    SQLiteDatabase.bindText(ins, index: 9, cd.deleted_at)
                    SQLiteDatabase.bindText(ins, index: 10, cd.updated_at.isEmpty ? nowISO : cd.updated_at)
                    try SQLiteDatabase.stepDone(ins, conn, context: "恢复倒数日备份")
                }
            }
            if let subs = snapshot.calendar_subscriptions {
                try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM calendar_subscriptions;")
                for sub in subs {
                    let ins = try SQLiteDatabase.prepare(
                        conn,
                        sql: "INSERT INTO calendar_subscriptions (id, remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);"
                    )
                    defer { sqlite3_finalize(ins) }
                    SQLiteDatabase.bindInt(ins, index: 1, sub.id > 0 ? sub.id : nil)
                    SQLiteDatabase.bindInt(ins, index: 2, sub.remote_id)
                    SQLiteDatabase.bindText(ins, index: 3, sub.url)
                    SQLiteDatabase.bindText(ins, index: 4, sub.name)
                    SQLiteDatabase.bindText(ins, index: 5, sub.color)
                    SQLiteDatabase.bindText(ins, index: 6, sub.raw_ics_cache)
                    SQLiteDatabase.bindText(ins, index: 7, sub.last_fetched_at)
                    SQLiteDatabase.bindText(ins, index: 8, sub.last_error)
                    SQLiteDatabase.bindText(ins, index: 9, sub.created_at.isEmpty ? nowISO : sub.created_at)
                    SQLiteDatabase.bindText(ins, index: 10, nowISO)
                    try SQLiteDatabase.stepDone(ins, conn, context: "恢复日历订阅备份")
                }
            }
            if let reviews = snapshot.daily_reviews {
                try SQLiteDatabase.execRaw(conn, sql: "DELETE FROM daily_reviews;")
                for rv in reviews {
                    let ins = try SQLiteDatabase.prepare(
                        conn,
                        sql: "INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at) VALUES (?, ?, ?, ?, ?, ?);"
                    )
                    defer { sqlite3_finalize(ins) }
                    SQLiteDatabase.bindText(ins, index: 1, rv.day_ymd)
                    SQLiteDatabase.bindText(ins, index: 2, rv.reflection_text)
                    SQLiteDatabase.bindInt(ins, index: 3, rv.completed_count)
                    SQLiteDatabase.bindInt(ins, index: 4, rv.focus_minutes)
                    SQLiteDatabase.bindInt(ins, index: 5, rv.deferred_count)
                    SQLiteDatabase.bindText(ins, index: 6, rv.updated_at.isEmpty ? nowISO : rv.updated_at)
                    try SQLiteDatabase.stepDone(ins, conn, context: "恢复夕拾复盘备份")
                }
            }
        }
        try ensureDefaultFruitLists()
    }

    /// 兼容桌面端 `StandaloneBackupSnapshot` 与果签 Web/服务端 `/api/v1/export/data`（`schema: "guoqian-backup-v1"`）两种备份文件格式
    @discardableResult
    public func importFlexibleJSONData(_ data: Data) throws -> (taskCount: Int, completionCount: Int) {
        let dec = JSONDecoder()
        if let desktopSnap = try? dec.decode(StandaloneBackupSnapshot.self, from: data) {
            try importSnapshot(desktopSnap)
            return (desktopSnap.tasks.count, desktopSnap.completions.count)
        }

        // 尝试解析服务端 `guoqian-backup-v1` 格式
        struct ServerBackupData: Decodable {
            struct RawCompletion: Decodable {
                let id: Int?
                let task_id: Int
                let completed_at: String
                let due_at: String?
            }
            struct RawTaskTag: Decodable {
                let task_id: Int
                let tag_id: Int
            }
            struct Payload: Decodable {
                let lists: [TaskList]?
                let tags: [TaskTag]?
                let tasks: [TaskItem]?
                let task_tags: [RawTaskTag]?
                let completions: [RawCompletion]?
            }
            let schema: String?
            let data: Payload
        }

        let srv = try dec.decode(ServerBackupData.self, from: data)
        let lists = srv.data.lists ?? []
        let tags = srv.data.tags ?? []
        let tagByID = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, $0) })
        let listByID = Dictionary(uniqueKeysWithValues: lists.map { ($0.id, $0) })
        var tagsByTask: [Int: [TaskTag]] = [:]
        for tt in (srv.data.task_tags ?? []) {
            if let g = tagByID[tt.tag_id] {
                tagsByTask[tt.task_id, default: []].append(g)
            }
        }

        let activeTasks = (srv.data.tasks ?? []).filter { $0.deleted_at == nil }.map { raw -> TaskItem in
            var copy = raw
            if copy.list == nil, let lid = copy.list_id { copy.list = listByID[lid] }
            if copy.tags.isEmpty, let bound = tagsByTask[copy.id] { copy.tags = bound }
            return copy
        }
        let taskByID = Dictionary(uniqueKeysWithValues: activeTasks.map { ($0.id, $0) })

        let completions: [CompletionLogItem] = (srv.data.completions ?? []).enumerated().compactMap { idx, c in
            let t = taskByID[c.task_id]
            return CompletionLogItem(
                id: c.id ?? (idx + 1),
                task_id: c.task_id,
                task_title: t?.title ?? "已完成任务",
                list_kind: t?.list?.kind ?? .none,
                completed_at: c.completed_at,
                previous_due_at: c.due_at
            )
        }

        let unified = StandaloneBackupSnapshot(
            version: 1,
            exported_at: TimeZoneHelper.formatISO(Date()),
            timezone: TimeZone.current.identifier,
            lists: lists,
            tags: tags,
            tasks: activeTasks,
            completions: completions
        )
        try importSnapshot(unified)
        return (activeTasks.count, completions.count)
    }

    // MARK: - 内部底层查询与写入辅助

    private static func computeConsecutiveDailyStreakInTx(
        _ conn: OpaquePointer,
        taskID: Int,
        todayYMD: String,
        in tz: TimeZone
    ) throws -> Int {
        let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT completed_at FROM completions WHERE task_id = ? ORDER BY completed_at DESC;")
        defer { sqlite3_finalize(stmt) }
        SQLiteDatabase.bindInt(stmt, index: 1, taskID)
        var doneDays = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let iso = SQLiteDatabase.colString(stmt, 0),
               let ymd = TimeZoneHelper.ymd(of: iso, in: tz) {
                doneDays.insert(ymd)
            }
        }
        if doneDays.isEmpty { return 0 }
        var cursor = doneDays.contains(todayYMD) ? todayYMD : TimeZoneHelper.shiftYMD(todayYMD, days: -1)
        var streak = 0
        while doneDays.contains(cursor) {
            streak += 1
            cursor = TimeZoneHelper.shiftYMD(cursor, days: -1)
        }
        return streak
    }

    private func fetchSoftDeletedTaskIDs() throws -> Set<Int> {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM tasks WHERE deleted_at IS NOT NULL;")
            defer { sqlite3_finalize(stmt) }
            var out = Set<Int>()
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let id = SQLiteDatabase.colInt(stmt, 0) { out.insert(id) }
            }
            return out
        }
    }

    private func fetchAllListsSimple() throws -> [TaskList] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id, name, kind, color, sort_order FROM lists;")
            defer { sqlite3_finalize(stmt) }
            var res: [TaskList] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let kind = ListKind(rawValue: SQLiteDatabase.colString(stmt, 2) ?? "custom") ?? .custom
                if res.contains(where: { $0.kind == kind }) { continue }
                res.append(TaskList(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    name: SQLiteDatabase.colString(stmt, 1) ?? "",
                    kind: kind,
                    color: SQLiteDatabase.colString(stmt, 3) ?? "#86632F",
                    sort_order: SQLiteDatabase.colInt(stmt, 4) ?? 0
                ))
            }
            return res
        }
    }

    private func fetchActiveCompletionLogs(excludingDeletedIDs deletedIDs: Set<Int>) throws -> [CompletionLogItem] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, task_id, task_title, list_kind, completed_at, previous_due_at FROM completions ORDER BY id ASC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [CompletionLogItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let tid = SQLiteDatabase.colInt(stmt, 1) ?? 0
                if deletedIDs.contains(tid) { continue }
                out.append(CompletionLogItem(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    task_id: tid,
                    task_title: SQLiteDatabase.colString(stmt, 2) ?? "",
                    list_kind: ListKind(rawValue: SQLiteDatabase.colString(stmt, 3) ?? "none") ?? .none,
                    completed_at: SQLiteDatabase.colString(stmt, 4) ?? "",
                    previous_due_at: SQLiteDatabase.colString(stmt, 5)
                ))
            }
            return out
        }
    }

    private static func utcWindow(aroundYMD ymd: String, padDaysBefore: Int, padDaysAfter: Int, in tz: TimeZone) -> (String, String) {
        let startYMD = TimeZoneHelper.shiftYMD(ymd, days: -padDaysBefore)
        let endYMD = TimeZoneHelper.shiftYMD(ymd, days: padDaysAfter)
        let (sy, sm, sd) = TimeZoneHelper.parseYMD(startYMD) ?? (1970, 1, 1)
        let (ey, em, ed) = TimeZoneHelper.parseYMD(endYMD) ?? (2099, 12, 31)
        let startISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: sy, month: sm, day: sd, hour: 0, minute: 0, second: 0, in: tz))
        let endISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ey, month: em, day: ed, hour: 23, minute: 59, second: 59, in: tz))
        return (startISO, endISO)
    }

    private func fetchWindowedCompletionLogs(
        fromISO: String,
        toISO: String,
        excludingSubtaskIDs: Set<Int>
    ) throws -> [CompletionLogItem] {
        try db.performSync { conn in
            let sql = """
            SELECT c.id, c.task_id, c.task_title, c.list_kind, c.completed_at, c.previous_due_at
            FROM completions c
            LEFT JOIN tasks t ON t.id = c.task_id
            WHERE c.completed_at >= ? AND c.completed_at <= ?
              AND (t.id IS NULL OR (t.deleted_at IS NULL AND t.parent_id IS NULL))
            ORDER BY c.id ASC;
            """
            let stmt = try SQLiteDatabase.prepare(conn, sql: sql)
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, fromISO)
            SQLiteDatabase.bindText(stmt, index: 2, toISO)
            var out: [CompletionLogItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let tid = SQLiteDatabase.colInt(stmt, 1) ?? 0
                if excludingSubtaskIDs.contains(tid) { continue }
                out.append(CompletionLogItem(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    task_id: tid,
                    task_title: SQLiteDatabase.colString(stmt, 2) ?? "",
                    list_kind: ListKind(rawValue: SQLiteDatabase.colString(stmt, 3) ?? "none") ?? .none,
                    completed_at: SQLiteDatabase.colString(stmt, 4) ?? "",
                    previous_due_at: SQLiteDatabase.colString(stmt, 5)
                ))
            }
            return out
        }
    }

    private func fetchAllActiveTasksRaw() throws -> [TaskItem] {
        try fetchWindowedActiveTasksRaw(completedFromISO: nil, completedToISO: nil, pendingOnly: false)
    }

    /// 索引窗口化读取活跃任务：
    /// - `pendingOnly = true`：仅读取未完成任务（及活跃延续链上的前驱节点以保证 `chain.lit` 精确）；
    /// - `completedFromISO / completedToISO`：仅读取未完成任务 + 指定 UTC 时间窗内完成的任务（及它们的子任务与延续链节点），将数千条历史已完成任务挡在内存之外。
    private func fetchWindowedActiveTasksRaw(
        completedFromISO: String? = nil,
        completedToISO: String? = nil,
        pendingOnly: Bool = false
    ) throws -> [TaskItem] {
        try db.performSync { conn in
            var listMap: [Int: TaskList] = [:]
            let lStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id, name, kind, color, sort_order FROM lists;")
            defer { sqlite3_finalize(lStmt) }
            while sqlite3_step(lStmt) == SQLITE_ROW {
                let lid = SQLiteDatabase.colInt(lStmt, 0) ?? 0
                listMap[lid] = TaskList(
                    id: lid,
                    name: SQLiteDatabase.colString(lStmt, 1) ?? "",
                    kind: ListKind(rawValue: SQLiteDatabase.colString(lStmt, 2) ?? "custom") ?? .custom,
                    color: SQLiteDatabase.colString(lStmt, 3) ?? "#86632F",
                    sort_order: SQLiteDatabase.colInt(lStmt, 4) ?? 0
                )
            }

            let whereClause: String
            if pendingOnly {
                whereClause = """
                WHERE deleted_at IS NULL AND (
                    status = 'pending'
                    OR prev_id IS NOT NULL
                    OR id IN (SELECT prev_id FROM tasks WHERE prev_id IS NOT NULL AND deleted_at IS NULL)
                    OR parent_id IN (SELECT id FROM tasks WHERE status = 'pending' AND deleted_at IS NULL)
                )
                """
            } else if completedFromISO != nil && completedToISO != nil {
                whereClause = """
                WHERE deleted_at IS NULL AND (
                    status = 'pending'
                    OR (completed_at >= ? AND completed_at <= ?)
                    OR prev_id IS NOT NULL
                    OR id IN (SELECT prev_id FROM tasks WHERE prev_id IS NOT NULL AND deleted_at IS NULL)
                    OR parent_id IN (
                        SELECT id FROM tasks
                        WHERE deleted_at IS NULL AND (status = 'pending' OR (completed_at >= ? AND completed_at <= ?))
                    )
                )
                """
            } else {
                whereClause = "WHERE deleted_at IS NULL"
            }

            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority,
                       due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket,
                       recur_json, status, completed_at, sort_order, streak
                FROM tasks
                \(whereClause)
                ORDER BY sort_order ASC, id ASC;
                """
            )
            defer { sqlite3_finalize(stmt) }
            if !pendingOnly, let cFrom = completedFromISO, let cTo = completedToISO {
                SQLiteDatabase.bindText(stmt, index: 1, cFrom)
                SQLiteDatabase.bindText(stmt, index: 2, cTo)
                SQLiteDatabase.bindText(stmt, index: 3, cFrom)
                SQLiteDatabase.bindText(stmt, index: 4, cTo)
            }

            var tagsByTask: [Int: [TaskTag]] = [:]
            let ttStmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT tt.task_id, g.id, g.name, g.color FROM task_tags tt JOIN tags g ON g.id = tt.tag_id ORDER BY g.name ASC;"
            )
            defer { sqlite3_finalize(ttStmt) }
            while sqlite3_step(ttStmt) == SQLITE_ROW {
                let tid = SQLiteDatabase.colInt(ttStmt, 0) ?? 0
                let tag = TaskTag(
                    id: SQLiteDatabase.colInt(ttStmt, 1) ?? 0,
                    name: SQLiteDatabase.colString(ttStmt, 2) ?? "",
                    color: SQLiteDatabase.colString(ttStmt, 3) ?? "#86632F"
                )
                tagsByTask[tid, default: []].append(tag)
            }

            let dec = JSONDecoder()
            var rawItems: [TaskItem] = []
            var subTotal: [Int: Int] = [:]
            var subDone: [Int: Int] = [:]

            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = SQLiteDatabase.colInt(stmt, 0) ?? 0
                let cTemp = SQLiteDatabase.colString(stmt, 1)
                let listID = SQLiteDatabase.colInt(stmt, 2)
                let parentID = SQLiteDatabase.colInt(stmt, 3)
                let prevID = SQLiteDatabase.colInt(stmt, 4)
                let title = SQLiteDatabase.colString(stmt, 5) ?? ""
                let notes = SQLiteDatabase.colString(stmt, 6) ?? ""
                let priority = SQLiteDatabase.colInt(stmt, 7) ?? 0
                let dueAt = SQLiteDatabase.colString(stmt, 8)
                let planAt = SQLiteDatabase.colString(stmt, 9)
                let reminderAt = SQLiteDatabase.colString(stmt, 10)
                let remindOff = SQLiteDatabase.colInt(stmt, 11)
                let durationMin = SQLiteDatabase.colInt(stmt, 12)
                let bucket = TaskBucket(rawValue: SQLiteDatabase.colString(stmt, 13) ?? "active") ?? .active
                let recur = SQLiteDatabase.colString(stmt, 14)
                    .flatMap { $0.data(using: .utf8) }
                    .flatMap { try? dec.decode(RecurRule.self, from: $0) }
                let status = TaskStatus(rawValue: SQLiteDatabase.colString(stmt, 15) ?? "pending") ?? .pending
                let completedAt = SQLiteDatabase.colString(stmt, 16)
                let sortOrder = SQLiteDatabase.colInt(stmt, 17) ?? 0
                let streak = SQLiteDatabase.colInt(stmt, 18)

                if let pid = parentID {
                    subTotal[pid, default: 0] += 1
                    if status == .done {
                        subDone[pid, default: 0] += 1
                    }
                }

                rawItems.append(TaskItem(
                    id: id,
                    clientTempID: cTemp,
                    list_id: listID,
                    parent_id: parentID,
                    prev_id: prevID,
                    title: title,
                    notes: notes,
                    priority: priority,
                    due_at: dueAt,
                    plan_at: planAt,
                    reminder_at: reminderAt,
                    remind_offset_min: remindOff,
                    duration_min: durationMin,
                    bucket: bucket,
                    recur: recur,
                    status: status,
                    completed_at: completedAt,
                    sort_order: sortOrder,
                    list: listID.flatMap { listMap[$0] },
                    tags: tagsByTask[id] ?? [],
                    streak: (streak ?? 0) > 0 ? streak : nil
                ))
            }

            for idx in rawItems.indices {
                let tid = rawItems[idx].id
                if let total = subTotal[tid], total > 0 {
                    rawItems[idx].subtasks = SubtaskSummary(done: subDone[tid] ?? 0, total: total)
                }
            }

            // 对齐 `server/src/task-chains.ts` 实时组装无环顶层任务延续链 `ChainInfo(pos, total, lit)`
            var topIndexByID: [Int: Int] = [:]
            var successorByPrevID: [Int: Int] = [:]
            for idx in rawItems.indices where rawItems[idx].parent_id == nil {
                let item = rawItems[idx]
                topIndexByID[item.id] = idx
                if let pid = item.prev_id, successorByPrevID[pid] == nil {
                    successorByPrevID[pid] = item.id
                }
            }
            for idx in rawItems.indices where rawItems[idx].parent_id == nil {
                let item = rawItems[idx]
                let hasValidPrev = (item.prev_id != nil && topIndexByID[item.prev_id!] != nil)
                let hasValidNext = (successorByPrevID[item.id] != nil)
                guard hasValidPrev || hasValidNext else { continue }

                let memberIDs = Self.collectChainMemberIDs(
                    startingAt: item.id,
                    rawItems: rawItems,
                    topIndexByID: topIndexByID,
                    successorByPrevID: successorByPrevID
                )
                if memberIDs.count >= 2, let pos0 = memberIDs.firstIndex(of: item.id) {
                    let lit = memberIDs.map { mid in
                        guard let mIdx = topIndexByID[mid] else { return false }
                        return rawItems[mIdx].status == .done
                    }
                    rawItems[idx].chain = ChainInfo(pos: pos0 + 1, total: memberIDs.count, lit: lit)
                }
            }
            return rawItems
        }
    }

    private static func collectChainMemberIDs(
        startingAt rowID: Int,
        rawItems: [TaskItem],
        topIndexByID: [Int: Int],
        successorByPrevID: [Int: Int]
    ) -> [Int] {
        guard let curIdx = topIndexByID[rowID] else { return [rowID] }
        var seen = Set<Int>([rowID])
        var backward: [Int] = []
        var prev = rawItems[curIdx].prev_id
        while let p = prev, let pIdx = topIndexByID[p], !seen.contains(p) {
            backward.append(p)
            seen.insert(p)
            prev = rawItems[pIdx].prev_id
        }
        var path = Array(backward.reversed())
        path.append(rowID)
        var next = successorByPrevID[rowID]
        while let n = next, topIndexByID[n] != nil, !seen.contains(n) {
            path.append(n)
            seen.insert(n)
            next = successorByPrevID[n]
        }
        return path
    }

    private static func upsertRemoteCalSubInTx(_ conn: OpaquePointer, remoteSub: RemoteCalendarSubscription, nowISO: String) throws {
        let find = try SQLiteDatabase.prepare(
            conn,
            sql: "SELECT id, url FROM calendar_subscriptions WHERE remote_id = ? OR (remote_id IS NULL AND url = ?) LIMIT 1;"
        )
        defer { sqlite3_finalize(find) }
        SQLiteDatabase.bindInt(find, index: 1, remoteSub.id)
        SQLiteDatabase.bindText(find, index: 2, remoteSub.url)

        if sqlite3_step(find) == SQLITE_ROW, let localID = SQLiteDatabase.colInt(find, 0) {
            let oldURL = SQLiteDatabase.colString(find, 1)
            let urlChanged = (oldURL != nil && oldURL != remoteSub.url)
            let upd = try SQLiteDatabase.prepare(
                conn,
                sql: """
                UPDATE calendar_subscriptions
                SET remote_id = ?, url = ?, name = ?, color = ?,
                    raw_ics_cache = CASE WHEN ? = 1 THEN NULL ELSE raw_ics_cache END,
                    last_fetched_at = COALESCE(?, last_fetched_at),
                    last_error = ?, updated_at = ?
                WHERE id = ?;
                """
            )
            defer { sqlite3_finalize(upd) }
            SQLiteDatabase.bindInt(upd, index: 1, remoteSub.id)
            SQLiteDatabase.bindText(upd, index: 2, remoteSub.url)
            SQLiteDatabase.bindText(upd, index: 3, remoteSub.name)
            SQLiteDatabase.bindText(upd, index: 4, remoteSub.color)
            SQLiteDatabase.bindInt(upd, index: 5, urlChanged ? 1 : 0)
            SQLiteDatabase.bindText(upd, index: 6, remoteSub.last_fetched_at)
            SQLiteDatabase.bindText(upd, index: 7, remoteSub.last_error)
            SQLiteDatabase.bindText(upd, index: 8, nowISO)
            SQLiteDatabase.bindInt(upd, index: 9, localID)
            try SQLiteDatabase.stepDone(upd, conn, context: "同步更新远端日历订阅 #\(remoteSub.id)")
        } else {
            let ins = try SQLiteDatabase.prepare(
                conn,
                sql: """
                INSERT INTO calendar_subscriptions
                (remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at)
                VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?);
                """
            )
            defer { sqlite3_finalize(ins) }
            SQLiteDatabase.bindInt(ins, index: 1, remoteSub.id)
            SQLiteDatabase.bindText(ins, index: 2, remoteSub.url)
            SQLiteDatabase.bindText(ins, index: 3, remoteSub.name)
            SQLiteDatabase.bindText(ins, index: 4, remoteSub.color)
            SQLiteDatabase.bindText(ins, index: 5, remoteSub.last_fetched_at)
            SQLiteDatabase.bindText(ins, index: 6, remoteSub.last_error)
            SQLiteDatabase.bindText(ins, index: 7, remoteSub.created_at ?? nowISO)
            SQLiteDatabase.bindText(ins, index: 8, nowISO)
            try SQLiteDatabase.stepDone(ins, conn, context: "同步新建远端日历订阅 #\(remoteSub.id)")
        }
    }

    private static func setMetaInTx(_ conn: OpaquePointer, key: String, value: String) throws {
        let stmt = try SQLiteDatabase.prepare(
            conn,
            sql: "INSERT INTO kv_meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;"
        )
        defer { sqlite3_finalize(stmt) }
        SQLiteDatabase.bindText(stmt, index: 1, key)
        SQLiteDatabase.bindText(stmt, index: 2, value)
        try SQLiteDatabase.stepDone(stmt, conn, context: "事务内写入游标 \(key)")
    }

    private static func resolveDeferredParentLinksInTx(_ conn: OpaquePointer) throws {
        let q = try SQLiteDatabase.prepare(
            conn,
            sql: """
            SELECT d.child_id, d.parent_id
            FROM deferred_parent_links d
            JOIN tasks p ON p.id = d.parent_id
            JOIN tasks c ON c.id = d.child_id;
            """
        )
        defer { sqlite3_finalize(q) }
        var ready: [(child: Int, parent: Int)] = []
        while sqlite3_step(q) == SQLITE_ROW {
            if let c = SQLiteDatabase.colInt(q, 0), let p = SQLiteDatabase.colInt(q, 1) {
                ready.append((c, p))
            }
        }
        for pair in ready {
            let upd = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET parent_id = ? WHERE id = ?;")
            defer { sqlite3_finalize(upd) }
            SQLiteDatabase.bindInt(upd, index: 1, pair.parent)
            SQLiteDatabase.bindInt(upd, index: 2, pair.child)
            try SQLiteDatabase.stepDone(upd, conn, context: "归位跨页延迟父子关联 #\(pair.child)->#\(pair.parent)")

            let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM deferred_parent_links WHERE child_id = ?;")
            defer { sqlite3_finalize(del) }
            SQLiteDatabase.bindInt(del, index: 1, pair.child)
            try SQLiteDatabase.stepDone(del, conn, context: "移除已完成延迟父子关联")
        }
    }

    private static func upsertListInTx(_ conn: OpaquePointer, list: TaskList, nowISO: String) throws {
        let stmt = try SQLiteDatabase.prepare(
            conn,
            sql: """
            INSERT INTO lists (id, name, kind, color, sort_order, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                kind = excluded.kind,
                color = excluded.color,
                sort_order = excluded.sort_order,
                updated_at = excluded.updated_at;
            """
        )
        defer { sqlite3_finalize(stmt) }
        SQLiteDatabase.bindInt(stmt, index: 1, list.id)
        SQLiteDatabase.bindText(stmt, index: 2, list.name)
        SQLiteDatabase.bindText(stmt, index: 3, list.kind.rawValue)
        SQLiteDatabase.bindText(stmt, index: 4, list.color)
        SQLiteDatabase.bindInt(stmt, index: 5, list.sort_order)
        SQLiteDatabase.bindText(stmt, index: 6, nowISO)
        try SQLiteDatabase.stepDone(stmt, conn, context: "同步更新清单")
    }

    private static func upsertTagInTx(_ conn: OpaquePointer, tag: TaskTag, nowISO: String) throws {
        let clean = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tags WHERE name = ? AND id != ?;")
        defer { sqlite3_finalize(clean) }
        SQLiteDatabase.bindText(clean, index: 1, tag.name)
        SQLiteDatabase.bindInt(clean, index: 2, tag.id)
        try SQLiteDatabase.stepDone(clean, conn, context: "清理同名旧标签")

        let stmt = try SQLiteDatabase.prepare(
            conn,
            sql: """
            INSERT INTO tags (id, name, color, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, color = excluded.color, updated_at = excluded.updated_at;
            """
        )
        defer { sqlite3_finalize(stmt) }
        SQLiteDatabase.bindInt(stmt, index: 1, tag.id)
        SQLiteDatabase.bindText(stmt, index: 2, tag.name)
        SQLiteDatabase.bindText(stmt, index: 3, tag.color)
        SQLiteDatabase.bindText(stmt, index: 4, nowISO)
        try SQLiteDatabase.stepDone(stmt, conn, context: "同步更新标签")
    }

    private static func upsertTaskInTx(_ conn: OpaquePointer, task: TaskItem, nowISO: String) throws {
        if let list = task.list {
            try upsertListInTx(conn, list: list, nowISO: nowISO)
        }
        let recurStr = try task.recur.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }

        var safeParentID = task.parent_id
        var shouldDeferParent = false
        if let pid = safeParentID {
            let pChk = try SQLiteDatabase.prepare(conn, sql: "SELECT 1 FROM tasks WHERE id = ? LIMIT 1;")
            defer { sqlite3_finalize(pChk) }
            SQLiteDatabase.bindInt(pChk, index: 1, pid)
            if sqlite3_step(pChk) != SQLITE_ROW {
                // 跨分页增量拉取时子任务可能先于父任务到达：暂存延迟外键链接，待后续页父任务落盘后自动归位，绝不永久孤儿化！
                safeParentID = nil
                shouldDeferParent = true
            }
        }

        let stmt = try SQLiteDatabase.prepare(
            conn,
            sql: """
            INSERT INTO tasks (
                id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority,
                due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket,
                recur_json, status, completed_at, sort_order, streak, deleted_at, updated_at
            ) VALUES (?, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                list_id = excluded.list_id,
                parent_id = COALESCE(excluded.parent_id, tasks.parent_id),
                prev_id = excluded.prev_id,
                title = excluded.title,
                notes = excluded.notes,
                priority = excluded.priority,
                due_at = excluded.due_at,
                plan_at = excluded.plan_at,
                reminder_at = excluded.reminder_at,
                remind_offset_min = excluded.remind_offset_min,
                duration_min = excluded.duration_min,
                bucket = excluded.bucket,
                recur_json = excluded.recur_json,
                status = excluded.status,
                completed_at = excluded.completed_at,
                sort_order = excluded.sort_order,
                streak = excluded.streak,
                deleted_at = excluded.deleted_at,
                updated_at = excluded.updated_at;
            """
        )
        defer { sqlite3_finalize(stmt) }
        SQLiteDatabase.bindInt(stmt, index: 1, task.id)
        SQLiteDatabase.bindInt(stmt, index: 2, task.list_id ?? task.list?.id)
        SQLiteDatabase.bindInt(stmt, index: 3, safeParentID)
        SQLiteDatabase.bindInt(stmt, index: 4, task.prev_id)
        SQLiteDatabase.bindText(stmt, index: 5, task.title)
        SQLiteDatabase.bindText(stmt, index: 6, task.notes)
        SQLiteDatabase.bindInt(stmt, index: 7, task.priority)
        SQLiteDatabase.bindText(stmt, index: 8, task.due_at)
        SQLiteDatabase.bindText(stmt, index: 9, task.plan_at)
        SQLiteDatabase.bindText(stmt, index: 10, task.reminder_at)
        SQLiteDatabase.bindInt(stmt, index: 11, task.remind_offset_min)
        SQLiteDatabase.bindInt(stmt, index: 12, task.duration_min)
        SQLiteDatabase.bindText(stmt, index: 13, task.bucket.rawValue)
        SQLiteDatabase.bindText(stmt, index: 14, recurStr)
        SQLiteDatabase.bindText(stmt, index: 15, task.status.rawValue)
        SQLiteDatabase.bindText(stmt, index: 16, task.completed_at)
        SQLiteDatabase.bindInt(stmt, index: 17, task.sort_order)
        SQLiteDatabase.bindInt(stmt, index: 18, task.streak ?? 0)
        SQLiteDatabase.bindText(stmt, index: 19, task.deleted_at)
        SQLiteDatabase.bindText(stmt, index: 20, nowISO)
        try SQLiteDatabase.stepDone(stmt, conn, context: "同步更新任务 #\(task.id)")

        if shouldDeferParent, let desiredPID = task.parent_id {
            let defIns = try SQLiteDatabase.prepare(
                conn,
                sql: "INSERT OR REPLACE INTO deferred_parent_links (child_id, parent_id) VALUES (?, ?);"
            )
            defer { sqlite3_finalize(defIns) }
            SQLiteDatabase.bindInt(defIns, index: 1, task.id)
            SQLiteDatabase.bindInt(defIns, index: 2, desiredPID)
            try SQLiteDatabase.stepDone(defIns, conn, context: "登记跨页延迟父子关联")
        } else {
            let defClr = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM deferred_parent_links WHERE child_id = ?;")
            defer { sqlite3_finalize(defClr) }
            SQLiteDatabase.bindInt(defClr, index: 1, task.id)
            try SQLiteDatabase.stepDone(defClr, conn, context: "清理已就绪延迟父子关联")
        }

        let delTags = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM task_tags WHERE task_id = ?;")
        defer { sqlite3_finalize(delTags) }
        SQLiteDatabase.bindInt(delTags, index: 1, task.id)
        try SQLiteDatabase.stepDone(delTags, conn, context: "重置任务标签")

        for tag in task.tags {
            try upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            let insTT = try SQLiteDatabase.prepare(conn, sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);")
            defer { sqlite3_finalize(insTT) }
            SQLiteDatabase.bindInt(insTT, index: 1, task.id)
            SQLiteDatabase.bindInt(insTT, index: 2, tag.id)
            try SQLiteDatabase.stepDone(insTT, conn, context: "写入任务标签")
        }
    }

    private static func compareTasksForDisplay(_ a: TaskItem, _ b: TaskItem, todayYMD: String, in tz: TimeZone) -> Bool {
        if a.status != b.status {
            return a.status == .pending
        }
        if a.status == .done {
            return (a.completed_at ?? "") > (b.completed_at ?? "")
        }
        let aYMD = TimeZoneHelper.ymd(of: a.effectiveISO, in: tz)
        let bYMD = TimeZoneHelper.ymd(of: b.effectiveISO, in: tz)
        let aOverdue = (aYMD != nil && aYMD! < todayYMD)
        let bOverdue = (bYMD != nil && bYMD! < todayYMD)
        if aOverdue != bOverdue { return aOverdue }
        if a.priority != b.priority { return a.priority > b.priority }
        if let ea = a.effectiveISO, let eb = b.effectiveISO, ea != eb {
            return ea < eb
        }
        if (a.effectiveISO != nil) != (b.effectiveISO != nil) {
            return a.effectiveISO != nil
        }
        if a.sort_order != b.sort_order { return a.sort_order < b.sort_order }
        return a.id < b.id
    }

    // MARK: - v2.2.0 Schema v3 扩展：吉日倒数签、外部 ICS 日历订阅、准点提醒去重与夕拾复盘

    public func fetchCountdowns() throws -> [CountdownItem] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, deleted_at, updated_at FROM countdowns WHERE deleted_at IS NULL ORDER BY is_pinned DESC, sort_order ASC, id ASC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [CountdownItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CountdownItem(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    title: SQLiteDatabase.colString(stmt, 1) ?? "",
                    target_ymd: SQLiteDatabase.colString(stmt, 2) ?? "",
                    recurrence: CountdownRecurrence(rawValue: SQLiteDatabase.colString(stmt, 3) ?? "none") ?? .none,
                    fruit_kind: FruitKind(rawValue: SQLiteDatabase.colString(stmt, 4) ?? "tanghulu") ?? .tanghulu,
                    is_pinned: (SQLiteDatabase.colInt(stmt, 5) ?? 1) != 0,
                    notes: SQLiteDatabase.colString(stmt, 6) ?? "",
                    sort_order: SQLiteDatabase.colInt(stmt, 7) ?? 0,
                    deleted_at: SQLiteDatabase.colString(stmt, 8),
                    updated_at: SQLiteDatabase.colString(stmt, 9) ?? ""
                ))
            }
            return out
        }
    }

    @discardableResult
    public func upsertCountdown(
        id: Int? = nil,
        title: String,
        targetYMD: String,
        recurrence: CountdownRecurrence = .none,
        fruitKind: FruitKind = .tanghulu,
        isPinned: Bool = true,
        notes: String = ""
    ) throws -> CountdownItem {
        let nowISO = TimeZoneHelper.formatISO(Date())
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedID: Int = try db.inTransaction { conn in
            if let existingID = id, existingID > 0 {
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE countdowns SET title = ?, target_ymd = ?, recurrence = ?, fruit_kind = ?, is_pinned = ?, notes = ?, updated_at = ? WHERE id = ?;"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindText(upd, index: 1, cleaned)
                SQLiteDatabase.bindText(upd, index: 2, targetYMD)
                SQLiteDatabase.bindText(upd, index: 3, recurrence.rawValue)
                SQLiteDatabase.bindText(upd, index: 4, fruitKind.rawValue)
                SQLiteDatabase.bindInt(upd, index: 5, isPinned ? 1 : 0)
                SQLiteDatabase.bindText(upd, index: 6, notes)
                SQLiteDatabase.bindText(upd, index: 7, nowISO)
                SQLiteDatabase.bindInt(upd, index: 8, existingID)
                try SQLiteDatabase.stepDone(upd, conn, context: "更新倒数日 #\(existingID)")
                return existingID
            } else {
                let ordStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COALESCE(MAX(sort_order), 0) + 1 FROM countdowns;")
                defer { sqlite3_finalize(ordStmt) }
                let nextOrd = sqlite3_step(ordStmt) == SQLITE_ROW ? (SQLiteDatabase.colInt(ordStmt, 0) ?? 1) : 1

                let ins = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT INTO countdowns (title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?);"
                )
                defer { sqlite3_finalize(ins) }
                SQLiteDatabase.bindText(ins, index: 1, cleaned)
                SQLiteDatabase.bindText(ins, index: 2, targetYMD)
                SQLiteDatabase.bindText(ins, index: 3, recurrence.rawValue)
                SQLiteDatabase.bindText(ins, index: 4, fruitKind.rawValue)
                SQLiteDatabase.bindInt(ins, index: 5, isPinned ? 1 : 0)
                SQLiteDatabase.bindText(ins, index: 6, notes)
                SQLiteDatabase.bindInt(ins, index: 7, nextOrd)
                SQLiteDatabase.bindText(ins, index: 8, nowISO)
                try SQLiteDatabase.stepDone(ins, conn, context: "新建倒数日")
                return Int(sqlite3_last_insert_rowid(conn))
            }
        }
        return (try fetchCountdowns()).first(where: { $0.id == savedID })
            ?? CountdownItem(id: savedID, title: cleaned, target_ymd: targetYMD, recurrence: recurrence, fruit_kind: fruitKind, is_pinned: isPinned, notes: notes, updated_at: nowISO)
    }

    public func deleteCountdown(id: Int) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "UPDATE countdowns SET deleted_at = ?, updated_at = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, nowISO)
            SQLiteDatabase.bindText(stmt, index: 2, nowISO)
            SQLiteDatabase.bindInt(stmt, index: 3, id)
            try SQLiteDatabase.stepDone(stmt, conn, context: "软删倒数日 #\(id)")
        }
    }

    public func fetchCalendarSubscriptions() throws -> [CalendarSubscription] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at FROM calendar_subscriptions ORDER BY id ASC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [CalendarSubscription] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CalendarSubscription(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    remote_id: SQLiteDatabase.colInt(stmt, 1),
                    url: SQLiteDatabase.colString(stmt, 2) ?? "",
                    name: SQLiteDatabase.colString(stmt, 3) ?? "订阅日历",
                    color: SQLiteDatabase.colString(stmt, 4) ?? "#C8362B",
                    raw_ics_cache: SQLiteDatabase.colString(stmt, 5),
                    last_fetched_at: SQLiteDatabase.colString(stmt, 6),
                    last_error: SQLiteDatabase.colString(stmt, 7),
                    created_at: SQLiteDatabase.colString(stmt, 8) ?? ""
                ))
            }
            return out
        }
    }

    @discardableResult
    public func upsertCalendarSubscription(
        id: Int? = nil,
        remoteID: Int? = nil,
        url: String,
        name: String,
        color: String = "#C8362B",
        rawIcsCache: String? = nil,
        lastFetchedAt: String? = nil,
        lastError: String? = nil
    ) throws -> CalendarSubscription {
        let nowISO = TimeZoneHelper.formatISO(Date())
        let savedID: Int = try db.inTransaction { conn in
            if let eid = id, eid > 0 {
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: """
                    UPDATE calendar_subscriptions
                    SET remote_id = COALESCE(?, remote_id), url = ?, name = ?, color = ?,
                        raw_ics_cache = COALESCE(?, raw_ics_cache),
                        last_fetched_at = COALESCE(?, last_fetched_at),
                        last_error = ?, updated_at = ?
                    WHERE id = ?;
                    """
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindInt(upd, index: 1, remoteID)
                SQLiteDatabase.bindText(upd, index: 2, url)
                SQLiteDatabase.bindText(upd, index: 3, name)
                SQLiteDatabase.bindText(upd, index: 4, color)
                SQLiteDatabase.bindText(upd, index: 5, rawIcsCache)
                SQLiteDatabase.bindText(upd, index: 6, lastFetchedAt)
                SQLiteDatabase.bindText(upd, index: 7, lastError)
                SQLiteDatabase.bindText(upd, index: 8, nowISO)
                SQLiteDatabase.bindInt(upd, index: 9, eid)
                try SQLiteDatabase.stepDone(upd, conn, context: "更新日历订阅 #\(eid)")
                return eid
            } else {
                let ins = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT INTO calendar_subscriptions (remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
                )
                defer { sqlite3_finalize(ins) }
                SQLiteDatabase.bindInt(ins, index: 1, remoteID)
                SQLiteDatabase.bindText(ins, index: 2, url)
                SQLiteDatabase.bindText(ins, index: 3, name)
                SQLiteDatabase.bindText(ins, index: 4, color)
                SQLiteDatabase.bindText(ins, index: 5, rawIcsCache)
                SQLiteDatabase.bindText(ins, index: 6, lastFetchedAt)
                SQLiteDatabase.bindText(ins, index: 7, lastError)
                SQLiteDatabase.bindText(ins, index: 8, nowISO)
                SQLiteDatabase.bindText(ins, index: 9, nowISO)
                try SQLiteDatabase.stepDone(ins, conn, context: "添加日历订阅")
                return Int(sqlite3_last_insert_rowid(conn))
            }
        }
        return (try fetchCalendarSubscriptions()).first(where: { $0.id == savedID })
            ?? CalendarSubscription(id: savedID, remote_id: remoteID, url: url, name: name, color: color, raw_ics_cache: rawIcsCache, last_fetched_at: lastFetchedAt, last_error: lastError, created_at: nowISO)
    }

    public func deleteCalendarSubscription(id: Int) throws {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM calendar_subscriptions WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindInt(stmt, index: 1, id)
            try SQLiteDatabase.stepDone(stmt, conn, context: "删除日历订阅 #\(id)")
        }
    }

    public func fetchDailyReview(for dayYMD: String) throws -> DailyReviewRecord? {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at FROM daily_reviews WHERE day_ymd = ? LIMIT 1;"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, dayYMD)
            if sqlite3_step(stmt) == SQLITE_ROW {
                return DailyReviewRecord(
                    day_ymd: SQLiteDatabase.colString(stmt, 0) ?? dayYMD,
                    reflection_text: SQLiteDatabase.colString(stmt, 1) ?? "",
                    completed_count: SQLiteDatabase.colInt(stmt, 2) ?? 0,
                    focus_minutes: SQLiteDatabase.colInt(stmt, 3) ?? 0,
                    deferred_count: SQLiteDatabase.colInt(stmt, 4) ?? 0,
                    updated_at: SQLiteDatabase.colString(stmt, 5) ?? ""
                )
            }
            return nil
        }
    }

    public func fetchAllDailyReviews() throws -> [DailyReviewRecord] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at FROM daily_reviews ORDER BY day_ymd DESC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [DailyReviewRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(DailyReviewRecord(
                    day_ymd: SQLiteDatabase.colString(stmt, 0) ?? "",
                    reflection_text: SQLiteDatabase.colString(stmt, 1) ?? "",
                    completed_count: SQLiteDatabase.colInt(stmt, 2) ?? 0,
                    focus_minutes: SQLiteDatabase.colInt(stmt, 3) ?? 0,
                    deferred_count: SQLiteDatabase.colInt(stmt, 4) ?? 0,
                    updated_at: SQLiteDatabase.colString(stmt, 5) ?? ""
                ))
            }
            return out
        }
    }

    @discardableResult
    public func saveDailyReview(
        dayYMD: String,
        reflectionText: String,
        completedCount: Int,
        focusMinutes: Int,
        deferredCount: Int
    ) throws -> DailyReviewRecord {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(day_ymd) DO UPDATE SET
                    reflection_text = excluded.reflection_text,
                    completed_count = excluded.completed_count,
                    focus_minutes = excluded.focus_minutes,
                    deferred_count = excluded.deferred_count,
                    updated_at = excluded.updated_at;
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, dayYMD)
            SQLiteDatabase.bindText(stmt, index: 2, reflectionText)
            SQLiteDatabase.bindInt(stmt, index: 3, completedCount)
            SQLiteDatabase.bindInt(stmt, index: 4, focusMinutes)
            SQLiteDatabase.bindInt(stmt, index: 5, deferredCount)
            SQLiteDatabase.bindText(stmt, index: 6, nowISO)
            try SQLiteDatabase.stepDone(stmt, conn, context: "保存夕拾复盘 \(dayYMD)")
        }
        return DailyReviewRecord(
            day_ymd: dayYMD,
            reflection_text: reflectionText,
            completed_count: completedCount,
            focus_minutes: focusMinutes,
            deferred_count: deferredCount,
            updated_at: nowISO
        )
    }

    /// 番茄专注自然完成时原子累加当日专注分钟数（不覆盖已写的夕拾手记文本）
    public func addFocusMinutes(dayYMD: String, minutes: Int) throws {
        guard minutes > 0 else { return }
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at)
                VALUES (?, '', 0, ?, 0, ?)
                ON CONFLICT(day_ymd) DO UPDATE SET
                    focus_minutes = daily_reviews.focus_minutes + excluded.focus_minutes,
                    updated_at = excluded.updated_at;
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, dayYMD)
            SQLiteDatabase.bindInt(stmt, index: 2, minutes)
            SQLiteDatabase.bindText(stmt, index: 3, nowISO)
            try SQLiteDatabase.stepDone(stmt, conn, context: "累加专注时长 \(dayYMD)")
        }
    }

    /// 扫描已到点（最近 24 小时内且 `<= now`）、尚未完成且尚未投递相同 `(task_id, reminder_at)` 的待触发提醒任务
    public func fetchDueUndeliveredReminders(now: Date = Date(), in tz: TimeZone) throws -> [TaskItem] {
        let nowISO = TimeZoneHelper.formatISO(now)
        let lookbackISO = TimeZoneHelper.formatISO(now.addingTimeInterval(-24 * 3600))
        let deliveredPairs: Set<String> = try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(conn, sql: "SELECT task_id, reminder_iso FROM reminder_deliveries;")
            defer { sqlite3_finalize(stmt) }
            var set = Set<String>()
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let tid = SQLiteDatabase.colInt(stmt, 0), let riso = SQLiteDatabase.colString(stmt, 1) {
                    set.insert("\(tid)|\(riso)")
                }
            }
            return set
        }
        let all = try fetchAllActiveTasksRaw()
        return all.filter { task in
            guard task.status == .pending,
                  task.parent_id == nil,
                  let rem = task.reminder_at,
                  !rem.isEmpty else { return false }
            guard let remDate = TimeZoneHelper.parseISO(rem, defaultTimeZone: tz) else { return false }
            let normISO = TimeZoneHelper.formatISO(remDate)
            return normISO <= nowISO
                && normISO >= lookbackISO
                && !deliveredPairs.contains("\(task.id)|\(rem)")
                && !deliveredPairs.contains("\(task.id)|\(normISO)")
        }
        .sorted { ($0.reminder_at ?? "") < ($1.reminder_at ?? "") }
    }

    public func markReminderDelivered(taskID: Int, reminderISO: String) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "INSERT OR REPLACE INTO reminder_deliveries (task_id, reminder_iso, delivered_at) VALUES (?, ?, ?);"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindInt(stmt, index: 1, taskID)
            SQLiteDatabase.bindText(stmt, index: 2, reminderISO)
            SQLiteDatabase.bindText(stmt, index: 3, nowISO)
            try SQLiteDatabase.stepDone(stmt, conn, context: "记录提醒已投递 #\(taskID)")
        }
    }

    // MARK: - v2.3.0 「四果百戏 · 专属微工坊」延续链、子果重排、收签陈列架与近 14 日回球打卡查询

    /// 获取包含指定任务的整条线性延续链有序成员（从链首至链尾，仅扫描带 `prev_id` 关联或待办行，跳过无关历史任务）
    public func fetchChainMembers(containing taskID: Int) throws -> [TaskItem] {
        let rawItems = try fetchWindowedActiveTasksRaw(pendingOnly: true)
        var topIndexByID: [Int: Int] = [:]
        var successorByPrevID: [Int: Int] = [:]
        for idx in rawItems.indices where rawItems[idx].parent_id == nil {
            let item = rawItems[idx]
            topIndexByID[item.id] = idx
            if let pid = item.prev_id, successorByPrevID[pid] == nil {
                successorByPrevID[pid] = item.id
            }
        }
        guard topIndexByID[taskID] != nil else {
            if let single = try fetchTask(byID: taskID), single.parent_id == nil {
                return [single]
            }
            return []
        }
        let ids = Self.collectChainMemberIDs(
            startingAt: taskID,
            rawItems: rawItems,
            topIndexByID: topIndexByID,
            successorByPrevID: successorByPrevID
        )
        return ids.compactMap { topIndexByID[$0].map { rawItems[$0] } }
    }

    /// 解析指定任务所在延续链的链尾 ID（严守 `AGENTS.md`：新任务永远接在链的最后一颗后面）
    public func resolveChainTailID(startingFrom taskID: Int) throws -> Int {
        let members = try fetchChainMembers(containing: taskID)
        return members.last?.id ?? taskID
    }

    /// 获取指定果子清单下的全部延续链串组（每组长度 >= 2，按链首排布去重）
    public func fetchAllChainGroups(forFruit fruit: FruitKind? = nil) throws -> [[TaskItem]] {
        let rawItems = try fetchWindowedActiveTasksRaw(pendingOnly: true)
        var topIndexByID: [Int: Int] = [:]
        var successorByPrevID: [Int: Int] = [:]
        for idx in rawItems.indices where rawItems[idx].parent_id == nil {
            let item = rawItems[idx]
            topIndexByID[item.id] = idx
            if let pid = item.prev_id, successorByPrevID[pid] == nil {
                successorByPrevID[pid] = item.id
            }
        }

        var visitedHeads = Set<Int>()
        var groups: [[TaskItem]] = []
        for idx in rawItems.indices where rawItems[idx].parent_id == nil {
            let item = rawItems[idx]
            if let fk = fruit, item.fruitKind != fk { continue }
            guard item.chain != nil else { continue }
            let memberIDs = Self.collectChainMemberIDs(
                startingAt: item.id,
                rawItems: rawItems,
                topIndexByID: topIndexByID,
                successorByPrevID: successorByPrevID
            )
            guard memberIDs.count >= 2, let headID = memberIDs.first, !visitedHeads.contains(headID) else { continue }
            visitedHeads.insert(headID)
            let members = memberIDs.compactMap { topIndexByID[$0].map { rawItems[$0] } }
            groups.append(members)
        }
        return groups
    }

    /// 获取归属指定果子清单的活跃顶层任务（仅加载待办与近 16 天内已完成项，跳过久远历史数据）
    public func fetchActiveTasksInFruitList(_ fruit: FruitKind, todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        let (winStart, winEnd) = Self.utcWindow(aroundYMD: todayYMD, padDaysBefore: 16, padDaysAfter: 3, in: tz)
        let top = try fetchWindowedActiveTasksRaw(completedFromISO: winStart, completedToISO: winEnd).filter {
            $0.parent_id == nil && $0.bucket == .active && $0.list?.kind.fruit == fruit
        }
        return top.sorted { Self.compareTasksForDisplay($0, $1, todayYMD: todayYMD, in: tz) }
    }

    /// 查询指定顶层任务的当前直接活跃后继（走 `idx_tasks_prev` 索引 $O(1)$ 点查）
    public func fetchDirectActiveSuccessor(of taskID: Int) throws -> TaskItem? {
        let succID: Int? = try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id FROM tasks WHERE prev_id = ? AND parent_id IS NULL AND deleted_at IS NULL ORDER BY id ASC LIMIT 1;"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindInt(stmt, index: 1, taskID)
            return sqlite3_step(stmt) == SQLITE_ROW ? SQLiteDatabase.colInt(stmt, 0) : nil
        }
        guard let sid = succID else { return nil }
        return try fetchTask(byID: sid)
    }

    /// 重排父任务下子果的顺序（更新 `sort_order = 1..N`）
    public func reorderSubtasks(parentID: Int, orderedSubtaskIDs: [Int]) throws {
        guard !orderedSubtaskIDs.isEmpty else { return }
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for (offset, subID) in orderedSubtaskIDs.enumerated() {
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET sort_order = ?, updated_at = ? WHERE id = ? AND parent_id = ? AND deleted_at IS NULL;"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindInt(upd, index: 1, offset + 1)
                SQLiteDatabase.bindText(upd, index: 2, nowISO)
                SQLiteDatabase.bindInt(upd, index: 3, subID)
                SQLiteDatabase.bindInt(upd, index: 4, parentID)
                try SQLiteDatabase.stepDone(upd, conn, context: "重排子果顺序 #\(subID)")
            }
        }
    }

    /// 提取糖葫芦「收签陈列架」已完结项目签与已收官延续链签
    public func fetchSealedSkewers(limit: Int = 12, in tz: TimeZone) throws -> [SealedSkewerRecord] {
        let today = TimeZoneHelper.todayKey(in: tz)
        let topDone = try fetchAllActiveTasksRaw().filter {
            $0.parent_id == nil && $0.status == .done && $0.list?.kind == .tanghulu
        }
        .sorted { ($0.completed_at ?? "") > ($1.completed_at ?? "") }

        var out: [SealedSkewerRecord] = []
        for task in topDone {
            if let ch = task.chain, ch.total >= 2 {
                // 延续链整串全部点亮时，仅由链尾代表整根签挂上收签架，不重复拆挂每颗节点
                if ch.pos == ch.total && ch.lit.allSatisfy({ $0 }) {
                    let ymd = TimeZoneHelper.ymd(of: task.completed_at, in: tz) ?? today
                    out.append(SealedSkewerRecord(
                        id: task.id,
                        title: task.title,
                        sealedYMD: ymd,
                        berryCount: ch.total,
                        isChain: true
                    ))
                }
            } else if task.subtasks.total >= 1 {
                let ymd = TimeZoneHelper.ymd(of: task.completed_at, in: tz) ?? today
                out.append(SealedSkewerRecord(
                    id: task.id,
                    title: task.title,
                    sealedYMD: ymd,
                    berryCount: task.subtasks.total,
                    isChain: false
                ))
            }
            if out.count >= max(1, limit) { break }
        }
        return out
    }

    /// 聚合每条任务自 `sinceYMD` 起在账号时区内的完成打卡日集合（走 `idx_completions_at` 范围扫描）
    public func fetchRecentCompletionDaysByTask(sinceYMD: String, in tz: TimeZone) throws -> [Int: Set<String>] {
        let (sinceStart, _) = Self.utcWindow(aroundYMD: sinceYMD, padDaysBefore: 2, padDaysAfter: 0, in: tz)
        let logs = try fetchWindowedCompletionLogs(fromISO: sinceStart, toISO: "9999-12-31T23:59:59.999Z", excludingSubtaskIDs: [])
        var map: [Int: Set<String>] = [:]
        for log in logs {
            guard let ymd = TimeZoneHelper.ymd(of: log.completed_at, in: tz), ymd >= sinceYMD else { continue }
            map[log.task_id, default: []].insert(ymd)
        }
        return map
    }
}
