import Foundation
import SQLite3

/// 本地 SQLite 仓储：同时支撑「单机模式全功能读写（含循环推进、子任务级联、月历果点展开、备份导入导出）」
/// 与「联机模式本地乐观缓存 + Outbox 离线队列持久化」。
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
        public let previousStatus: TaskStatus
        public let previousCompletedAt: String?
        public let completionRowID: Int?
        public let allSubtasksJustCleared: Bool
    }

    public let db: SQLiteDatabase
    private static let tagPalette = ["#C8362B", "#F2C14E", "#BDD232", "#B98A4A", "#62712E"]

    public init(db: SQLiteDatabase, seedStarterDataIfEmpty: Bool = false) throws {
        self.db = db
        try ensureDefaultFruitLists()
        if seedStarterDataIfEmpty {
            try seedWelcomeTasksIfFirstLaunch()
        }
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
                _ = sqlite3_step(stmt)
            } else {
                let stmt = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM kv_meta WHERE key = ?;")
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, key)
                _ = sqlite3_step(stmt)
            }
        }
    }

    // MARK: - 默认四果清单与新手引导种子

    public func ensureDefaultFruitLists() throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for fruit in FruitKind.allCases {
                let check = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM lists WHERE kind = ? LIMIT 1;")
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
                    _ = sqlite3_step(ins)
                }
            }
        }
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
            let lemonID = lists.first(where: { $0.kind == .lemon })?.id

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
                    title: "熟悉果签桌面端「四果折笺」",
                    notes: "点击右侧展开按钮可查看完整节气月历与磨砂果袋扇形探卡",
                    list_id: hawID,
                    plan_at: todayAfternoon,
                    priority: 1,
                    tag_names: ["果签"]
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(title: "点亮一颗果子，看它沿弧线飞上顶部竹签", list_id: hawID, parent_id: project.id),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(title: "拉开顶栏黄铜拉链，体验番茄专注封签舱", list_id: hawID, parent_id: project.id),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(
                    title: "晨间一杯温水与桌面理签",
                    list_id: breadID,
                    due_at: todayMorning,
                    recur: RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: todayMorning)
                ),
                in: tz
            )
            _ = try createTask(
                draft: TaskDraft(
                    title: "傍晚 30 分钟有氧散步或挥拍",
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
                    title: "整理拖了两天的桌面下载夹（试试橡皮擦抹去）",
                    list_id: lemonID,
                    due_at: yesterdayISO,
                    priority: 0
                ),
                in: tz
            )
        }
        try setMeta("welcome_seeded_v1", value: "1")
    }

    // MARK: - 清单与标签查询 / 创建

    public func fetchLists(todayYMD: String, in tz: TimeZone) throws -> [TaskList] {
        let allTasks = try fetchAllActiveTasksRaw()
        return try db.performSync { conn in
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

                // 按 `AGENTS.md` 左栏统一口径计数：柠檬计全部逾期，其余果篮计未逾期的待办
                let count: Int
                if kind == .lemon {
                    count = allTasks.filter { t in
                        guard t.parent_id == nil, t.status == .pending, t.bucket == .active else { return false }
                        if let eff = t.effectiveISO, let ymd = TimeZoneHelper.ymd(of: eff, in: tz), ymd < todayYMD {
                            return true
                        }
                        return t.list_id == id
                    }.count
                } else {
                    count = allTasks.filter { t in
                        guard t.parent_id == nil, t.status == .pending, t.bucket == .active, t.list_id == id else { return false }
                        if let eff = t.effectiveISO, let ymd = TimeZoneHelper.ymd(of: eff, in: tz), ymd < todayYMD {
                            return false
                        }
                        return true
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
                _ = sqlite3_step(ins)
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
                _ = sqlite3_step(ins)
                let newID = Int(sqlite3_last_insert_rowid(conn))
                return TaskList(id: newID, name: trimmed, kind: .custom, color: color, sort_order: nextOrder, pending_count: 0)
            }
        }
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
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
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
        _ = sqlite3_step(ins)
        return TaskTag(id: Int(sqlite3_last_insert_rowid(conn)), name: trimmed, color: chosenColor)
    }

    // MARK: - 任务读取与聚合视图

    public func fetchAllActiveTasks() throws -> [TaskItem] {
        try fetchAllActiveTasksRaw()
    }

    public func fetchSubtasks(parentID: Int) throws -> [TaskItem] {
        let all = try fetchAllActiveTasksRaw()
        return all
            .filter { $0.parent_id == parentID }
            .sorted { a, b in
                if a.status != b.status { return a.status == .pending }
                if a.sort_order != b.sort_order { return a.sort_order < b.sort_order }
                return a.id < b.id
            }
    }

    /// 获取「今天」完整任务集（遵循 `AGENTS.md`：今日待办 + 已逾期 + 无日期活跃待办 + 今天完成的所有记录并集，含刚打卡推进至下一周期的循环任务）
    public func fetchTodayTasks(todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        let all = try fetchAllActiveTasksRaw().filter { $0.parent_id == nil }
        var base = all.filter { task in
            if task.bucket == .someday && task.status == .pending { return false }
            if task.status == .done {
                guard let cYMD = TimeZoneHelper.ymd(of: task.completed_at, in: tz) else { return false }
                return cYMD == todayYMD
            }
            // pending：计划 <= 今天 或 死线 <= 今天 或 两者皆无
            let planYMD = TimeZoneHelper.ymd(of: task.plan_at, in: tz)
            let dueYMD = TimeZoneHelper.ymd(of: task.due_at, in: tz)
            if planYMD == nil && dueYMD == nil { return true }
            if let p = planYMD, p <= todayYMD { return true }
            if let d = dueYMD, d <= todayYMD { return true }
            return false
        }

        // 并入今日 completions 表里已推进到未来的循环任务或跨日完成记录，确保竹签亮果数与月历格子 `✓N` 完全一致
        let alreadyDoneTaskIDs = Set(base.filter { $0.status == .done }.map(\.id))
        let listByKind = Dictionary(uniqueKeysWithValues: (try? fetchAllListsSimple())?.map { ($0.kind, $0) } ?? [])
        let logs = try fetchCompletionLogs()
        for log in logs {
            guard TimeZoneHelper.ymd(of: log.completed_at, in: tz) == todayYMD,
                  !alreadyDoneTaskIDs.contains(log.task_id) else { continue }
            let matchedList = all.first(where: { $0.id == log.task_id })?.list ?? listByKind[log.list_kind]
            base.append(TaskItem(
                id: -900_000 - log.id,
                list_id: matchedList?.id,
                title: log.task_title,
                status: .done,
                completed_at: log.completed_at,
                sort_order: 9999,
                list: matchedList
            ))
        }

        return base.sorted { a, b in
            Self.compareTasksForDisplay(a, b, todayYMD: todayYMD, in: tz)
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

    /// 获取任意日历日 `YYYY-MM-DD` 的任务（含循环任务在该日的虚拟预览实例 + 当日完成项）
    public func fetchTasksForDay(_ dayYMD: String, todayYMD: String, in tz: TimeZone) throws -> [TaskItem] {
        if dayYMD == todayYMD {
            return try fetchTodayTasks(todayYMD: todayYMD, in: tz)
        }
        let all = try fetchAllActiveTasksRaw().filter { $0.parent_id == nil }
        guard let (y, m, d) = TimeZoneHelper.parseYMD(dayYMD) else { return [] }
        let dayStart = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, second: 0, in: tz))
        let dayEnd = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 23, minute: 59, second: 59, in: tz))

        var result: [TaskItem] = []
        for task in all {
            if task.status == .done {
                if TimeZoneHelper.ymd(of: task.completed_at, in: tz) == dayYMD {
                    result.append(task)
                }
                continue
            }
            guard task.bucket == .active else { continue }
            if let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz), effYMD == dayYMD {
                result.append(task)
                continue
            }
            // 循环任务未来虚拟实例展开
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
        return result.sorted { Self.compareTasksForDisplay($0, $1, todayYMD: todayYMD, in: tz) }
    }

    /// 生成指定公历年月的 `6 × 7` 月历网格四果点阵与完成统计（符合 `AGENTS.md`：每格可截取前 5 颗果子 + `✓N`）
    public func buildMonthSummaries(year: Int, month: Int, todayYMD: String, in tz: TimeZone) throws -> (days: [String], map: [String: DaySummary]) {
        let firstDays = TimeZoneHelper.daysFromCivil(year: year, month: month, day: 1)
        let firstDow0Sun = TimeZoneHelper.weekday0Sun(forDays: firstDays)
        // 周一起始偏移：周一=0 .. 周日=6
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

        let all = try fetchAllActiveTasksRaw().filter { $0.parent_id == nil }
        let completionLogs = try fetchCompletionLogs()

        var dotsByDay: [String: [CalendarCellDot]] = [:]
        var doneByDay: [String: Int] = [:]
        var pendingByDay: [String: Int] = [:]
        var loggedDoneTaskDay = Set<String>()

        // 1. 历史完成日志（含循环任务历次完成记录）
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

        // 2. 当前任务（已完成的补齐未在 completions 表里的远端同步任务；待办的落有效日 + 展开循环虚拟实例）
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
            if let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz),
               effYMD >= firstYMD && effYMD <= lastYMD {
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
                    if let vYMD = TimeZoneHelper.ymd(of: vISO, in: tz), vYMD > todayYMD {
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
            // 待办线稿果子排前面，已做完实色果子接后面，视觉一眼辨清当天剩余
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

    // MARK: - 任务增删改与勾选完成 / 撤销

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
                let minStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT COALESCE(MIN(id), 0) FROM tasks;")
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
            if var r = finalRecur {
                if finalDue == nil {
                    finalDue = draft.plan_at ?? nowISO
                }
                r = RecurrenceEngine.withAnchor(r, dueISO: finalDue)
                finalRecur = r
            }
            let recurStr: String? = try finalRecur.map {
                String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? ""
            }

            let sql: String
            if assignedID != nil {
                sql = """
                INSERT INTO tasks (id, client_temp_id, list_id, parent_id, title, notes, priority, due_at, plan_at, reminder_at, duration_min, bucket, recur_json, status, sort_order, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?);
                """
            } else {
                sql = """
                INSERT INTO tasks (client_temp_id, list_id, parent_id, title, notes, priority, due_at, plan_at, reminder_at, duration_min, bucket, recur_json, status, sort_order, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?);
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
            SQLiteDatabase.bindText(ins, index: idx, draft.title.trimmingCharacters(in: .whitespacesAndNewlines)); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.notes ?? ""); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.priority); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, finalDue); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.plan_at); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, draft.reminder_at); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, draft.duration_min); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, (draft.bucket ?? .active).rawValue); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, recurStr); idx += 1
            SQLiteDatabase.bindInt(ins, index: idx, nextOrder); idx += 1
            SQLiteDatabase.bindText(ins, index: idx, nowISO)
            guard sqlite3_step(ins) == SQLITE_DONE else {
                throw SQLiteDatabase.DBError.stepFailed("创建任务失败")
            }

            let taskID = assignedID ?? Int(sqlite3_last_insert_rowid(conn))

            // 绑定标签
            var tagIDs = Set(draft.tag_ids ?? [])
            for tagName in (draft.tag_names ?? []) where !tagName.isEmpty {
                let tag = try getOrCreateTagInTx(conn, name: tagName)
                tagIDs.insert(tag.id)
            }
            for tid in tagIDs {
                let bindTag = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);"
                )
                defer { sqlite3_finalize(bindTag) }
                SQLiteDatabase.bindInt(bindTag, index: 1, taskID)
                SQLiteDatabase.bindInt(bindTag, index: 2, tid)
                _ = sqlite3_step(bindTag)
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
        public var priority: Int?
        public var due_at: String??
        public var plan_at: String??
        public var reminder_at: String??
        public var duration_min: Int??
        public var bucket: TaskBucket?
        public var recur: RecurRule??

        public init(
            title: String? = nil,
            notes: String? = nil,
            list_id: Int?? = nil,
            priority: Int? = nil,
            due_at: String?? = nil,
            plan_at: String?? = nil,
            reminder_at: String?? = nil,
            duration_min: Int?? = nil,
            bucket: TaskBucket? = nil,
            recur: RecurRule?? = nil
        ) {
            self.title = title
            self.notes = notes
            self.list_id = list_id
            self.priority = priority
            self.due_at = due_at
            self.plan_at = plan_at
            self.reminder_at = reminder_at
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
        let nextPriority = patch.priority ?? cur.priority
        let nextDue = patch.due_at ?? cur.due_at
        let nextPlan = patch.plan_at ?? cur.plan_at
        let nextReminder = patch.reminder_at ?? cur.reminder_at
        let nextDuration = patch.duration_min ?? cur.duration_min
        let nextBucket = patch.bucket ?? cur.bucket
        var nextRecur = patch.recur ?? cur.recur
        if let r = nextRecur {
            nextRecur = RecurrenceEngine.withAnchor(r, dueISO: nextDue, reset: patch.due_at != nil)
        }
        let recurStr: String? = try nextRecur.map {
            String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? ""
        }
        let nowISO = TimeZoneHelper.formatISO(Date())

        try db.inTransaction { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                UPDATE tasks
                SET title = ?, notes = ?, list_id = ?, priority = ?, due_at = ?, plan_at = ?,
                    reminder_at = ?, duration_min = ?, bucket = ?, recur_json = ?, updated_at = ?
                WHERE id = ?;
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, nextTitle)
            SQLiteDatabase.bindText(stmt, index: 2, nextNotes)
            SQLiteDatabase.bindInt(stmt, index: 3, nextListID)
            SQLiteDatabase.bindInt(stmt, index: 4, nextPriority)
            SQLiteDatabase.bindText(stmt, index: 5, nextDue)
            SQLiteDatabase.bindText(stmt, index: 6, nextPlan)
            SQLiteDatabase.bindText(stmt, index: 7, nextReminder)
            SQLiteDatabase.bindInt(stmt, index: 8, nextDuration)
            SQLiteDatabase.bindText(stmt, index: 9, nextBucket.rawValue)
            SQLiteDatabase.bindText(stmt, index: 10, recurStr)
            SQLiteDatabase.bindText(stmt, index: 11, nowISO)
            SQLiteDatabase.bindInt(stmt, index: 12, id)
            _ = sqlite3_step(stmt)
        }

        return try fetchTask(byID: id) ?? cur
    }

    public func completeTask(id: Int, in tz: TimeZone, now: Date = Date()) throws -> CompleteOutcome {
        guard let cur = try fetchTask(byID: id) else {
            throw SQLiteDatabase.DBError.stepFailed("任务 #\(id) 不存在")
        }
        let nowISO = TimeZoneHelper.formatISO(now)
        let prevDue = cur.due_at
        let prevStatus = cur.status
        let prevCompletedAt = cur.completed_at

        var completionRowID: Int?
        try db.inTransaction { conn in
            // 写完成记录
            let logIns = try SQLiteDatabase.prepare(
                conn,
                sql: "INSERT INTO completions (task_id, task_title, list_kind, completed_at) VALUES (?, ?, ?, ?);"
            )
            defer { sqlite3_finalize(logIns) }
            SQLiteDatabase.bindInt(logIns, index: 1, id)
            SQLiteDatabase.bindText(logIns, index: 2, cur.title)
            SQLiteDatabase.bindText(logIns, index: 3, (cur.list?.kind ?? .none).rawValue)
            SQLiteDatabase.bindText(logIns, index: 4, nowISO)
            _ = sqlite3_step(logIns)
            completionRowID = Int(sqlite3_last_insert_rowid(conn))

            if let rule = cur.recur, let seedISO = cur.due_at ?? cur.plan_at {
                // 循环任务：推进到下一次（若已过 until 则标记 done）
                if let nextDue = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: seedISO, in: tz, completedAtISO: nowISO) {
                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE tasks SET due_at = ?, plan_at = NULL, streak = COALESCE(streak, 0) + 1, updated_at = ? WHERE id = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, nextDue)
                    SQLiteDatabase.bindText(upd, index: 2, nowISO)
                    SQLiteDatabase.bindInt(upd, index: 3, id)
                    _ = sqlite3_step(upd)
                } else {
                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE tasks SET status = 'done', completed_at = ?, streak = COALESCE(streak, 0) + 1, updated_at = ? WHERE id = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, nowISO)
                    SQLiteDatabase.bindText(upd, index: 2, nowISO)
                    SQLiteDatabase.bindInt(upd, index: 3, id)
                    _ = sqlite3_step(upd)
                }
            } else {
                // 普通任务（含子任务级联完成）
                let upd = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'done', completed_at = ?, updated_at = ? WHERE id = ? OR (parent_id = ? AND deleted_at IS NULL AND status = 'pending');"
                )
                defer { sqlite3_finalize(upd) }
                SQLiteDatabase.bindText(upd, index: 1, nowISO)
                SQLiteDatabase.bindText(upd, index: 2, nowISO)
                SQLiteDatabase.bindInt(upd, index: 3, id)
                SQLiteDatabase.bindInt(upd, index: 4, id)
                _ = sqlite3_step(upd)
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
            previousStatus: prevStatus,
            previousCompletedAt: prevCompletedAt,
            completionRowID: completionRowID,
            allSubtasksJustCleared: allSubsCleared
        )
    }

    public func uncompleteTask(
        id: Int,
        restoreDueAt: String? = nil,
        completionRowID: Int? = nil
    ) throws -> TaskItem {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            if let cid = completionRowID {
                let delLog = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE id = ?;")
                defer { sqlite3_finalize(delLog) }
                SQLiteDatabase.bindInt(delLog, index: 1, cid)
                _ = sqlite3_step(delLog)
            }
            if let due = restoreDueAt {
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'pending', completed_at = NULL, due_at = ?, streak = MAX(0, COALESCE(streak, 1) - 1), updated_at = ? WHERE id = ?;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, due)
                SQLiteDatabase.bindText(stmt, index: 2, nowISO)
                SQLiteDatabase.bindInt(stmt, index: 3, id)
                _ = sqlite3_step(stmt)
            } else {
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET status = 'pending', completed_at = NULL, updated_at = ? WHERE id = ?;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, nowISO)
                SQLiteDatabase.bindInt(stmt, index: 2, id)
                _ = sqlite3_step(stmt)
            }
        }
        guard let item = try fetchTask(byID: id) else {
            throw SQLiteDatabase.DBError.stepFailed("撤销后未找到任务 #\(id)")
        }
        return item
    }

    /// 软删除（遵循 `AGENTS.md`：只给当时还没在回收站里的父任务与子任务打同一个删除时刻，便于整组精准还原）
    public func softDeleteTask(id: Int) throws -> String {
        let stamp = TimeZoneHelper.formatISO(Date())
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
            _ = sqlite3_step(stmt)
        }
        return stamp
    }

    public func restoreSoftDeletedTask(id: Int, deletedStamp: String) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "UPDATE tasks SET deleted_at = NULL, updated_at = ? WHERE id = ? OR (parent_id = ? AND deleted_at = ?);"
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, nowISO)
            SQLiteDatabase.bindInt(stmt, index: 2, id)
            SQLiteDatabase.bindInt(stmt, index: 3, id)
            SQLiteDatabase.bindText(stmt, index: 4, deletedStamp)
            _ = sqlite3_step(stmt)
        }
    }

    /// 橡皮擦一键抹净今日已完成任务（返回被软删的 ID 与删除时间戳，支持一键摘回）
    public func softDeleteCompletedToday(todayYMD: String, in tz: TimeZone) throws -> (ids: [Int], stamp: String) {
        let todayItems = try fetchTodayTasks(todayYMD: todayYMD, in: tz).filter { $0.status == .done }
        if todayItems.isEmpty { return ([], "") }
        let stamp = TimeZoneHelper.formatISO(Date())
        let realIDs = todayItems.map(\.id).filter { $0 > -900_000 }
        let synthLogIDs = todayItems.map(\.id).filter { $0 <= -900_000 }.map { -900_000 - $0 }
        try db.inTransaction { conn in
            for tid in realIDs {
                let stmt = try SQLiteDatabase.prepare(
                    conn,
                    sql: "UPDATE tasks SET deleted_at = ?, updated_at = ? WHERE (id = ? OR parent_id = ?) AND deleted_at IS NULL;"
                )
                defer { sqlite3_finalize(stmt) }
                SQLiteDatabase.bindText(stmt, index: 1, stamp)
                SQLiteDatabase.bindText(stmt, index: 2, stamp)
                SQLiteDatabase.bindInt(stmt, index: 3, tid)
                SQLiteDatabase.bindInt(stmt, index: 4, tid)
                _ = sqlite3_step(stmt)
            }
            for lid in synthLogIDs {
                let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM completions WHERE id = ?;")
                defer { sqlite3_finalize(del) }
                SQLiteDatabase.bindInt(del, index: 1, lid)
                _ = sqlite3_step(del)
            }
        }
        return (realIDs, stamp)
    }

    public func fetchTask(byID id: Int) throws -> TaskItem? {
        try fetchAllActiveTasksRaw().first { $0.id == id }
    }

    // MARK: - 联机缓存合并与 Outbox 离线队列持久化

    public struct StoredOutboxRow: Sendable {
        public let seq: Int
        public let item: MutationItem
        public let lastError: String?
    }

    public func enqueueMutation(_ item: MutationItem) throws {
        let targetJSON = try item.target_id.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
        let payloadJSON = try item.payload.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                INSERT OR REPLACE INTO outbox_mutations
                (mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error)
                VALUES (?, ?, ?, ?, ?, ?, NULL);
                """
            )
            defer { sqlite3_finalize(stmt) }
            SQLiteDatabase.bindText(stmt, index: 1, item.mutation_id)
            SQLiteDatabase.bindText(stmt, index: 2, item.op.rawValue)
            SQLiteDatabase.bindText(stmt, index: 3, item.temp_id)
            SQLiteDatabase.bindText(stmt, index: 4, targetJSON)
            SQLiteDatabase.bindText(stmt, index: 5, payloadJSON)
            SQLiteDatabase.bindDouble(stmt, index: 6, item.created_at)
            _ = sqlite3_step(stmt)
        }
    }

    public func loadOutbox() throws -> [StoredOutboxRow] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT seq, mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error FROM outbox_mutations ORDER BY seq ASC;"
            )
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
                rows.append(StoredOutboxRow(
                    seq: seq,
                    item: MutationItem(mutation_id: mid, op: op, temp_id: tempID, target_id: targetRef, payload: payload, created_at: createdAt),
                    lastError: lastError
                ))
            }
            return rows
        }
    }

    public func completeOutboxPush(
        succeededMutationIDs: Set<String>,
        idMap: [String: Int],
        errorsByMutationID: [String: String]
    ) throws {
        let existing = try loadOutbox()
        try db.inTransaction { conn in
            for row in existing {
                if succeededMutationIDs.contains(row.item.mutation_id) {
                    let del = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM outbox_mutations WHERE seq = ?;")
                    defer { sqlite3_finalize(del) }
                    SQLiteDatabase.bindInt(del, index: 1, row.seq)
                    _ = sqlite3_step(del)
                } else {
                    let rewritten = row.item.rewritten(with: idMap)
                    let tJSON = try rewritten.target_id.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
                    let pJSON = try rewritten.payload.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
                    let errStr = errorsByMutationID[row.item.mutation_id]
                    let upd = try SQLiteDatabase.prepare(
                        conn,
                        sql: "UPDATE outbox_mutations SET target_ref_json = ?, payload_json = ?, last_error = ? WHERE seq = ?;"
                    )
                    defer { sqlite3_finalize(upd) }
                    SQLiteDatabase.bindText(upd, index: 1, tJSON)
                    SQLiteDatabase.bindText(upd, index: 2, pJSON)
                    SQLiteDatabase.bindText(upd, index: 3, errStr)
                    SQLiteDatabase.bindInt(upd, index: 4, row.seq)
                    _ = sqlite3_step(upd)
                }
            }

            // 将本地负数临时任务 ID 替换为已确认的服务端正整数 ID
            for (tempID, serverID) in idMap {
                let findStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM tasks WHERE client_temp_id = ? LIMIT 1;")
                defer { sqlite3_finalize(findStmt) }
                SQLiteDatabase.bindText(findStmt, index: 1, tempID)
                if sqlite3_step(findStmt) == SQLITE_ROW, let negID = SQLiteDatabase.colInt(findStmt, 0), negID < 0 {
                    // 先把引用 negID 的子任务暂时解绑，更新主键后再重绑
                    let childrenStmt = try SQLiteDatabase.prepare(conn, sql: "SELECT id FROM tasks WHERE parent_id = ?;")
                    defer { sqlite3_finalize(childrenStmt) }
                    SQLiteDatabase.bindInt(childrenStmt, index: 1, negID)
                    var childIDs: [Int] = []
                    while sqlite3_step(childrenStmt) == SQLITE_ROW {
                        if let cid = SQLiteDatabase.colInt(childrenStmt, 0) { childIDs.append(cid) }
                    }
                    if !childIDs.isEmpty {
                        let detach = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET parent_id = NULL WHERE parent_id = ?;")
                        defer { sqlite3_finalize(detach) }
                        SQLiteDatabase.bindInt(detach, index: 1, negID)
                        _ = sqlite3_step(detach)
                    }
                    let delDup = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tasks WHERE id = ?;")
                    defer { sqlite3_finalize(delDup) }
                    SQLiteDatabase.bindInt(delDup, index: 1, serverID)
                    _ = sqlite3_step(delDup)

                    let promote = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET id = ?, client_temp_id = NULL WHERE id = ?;")
                    defer { sqlite3_finalize(promote) }
                    SQLiteDatabase.bindInt(promote, index: 1, serverID)
                    SQLiteDatabase.bindInt(promote, index: 2, negID)
                    _ = sqlite3_step(promote)

                    for cid in childIDs {
                        let reattach = try SQLiteDatabase.prepare(conn, sql: "UPDATE tasks SET parent_id = ? WHERE id = ?;")
                        defer { sqlite3_finalize(reattach) }
                        SQLiteDatabase.bindInt(reattach, index: 1, serverID)
                        SQLiteDatabase.bindInt(reattach, index: 2, cid)
                        _ = sqlite3_step(reattach)
                    }
                }
            }
        }
    }

    public func replaceRemoteBaseline(lists: [TaskList], tags: [TaskTag], tasks: [TaskItem]) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            // 保留尚未发送成功的本地负数临时任务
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
            // 父任务先入库，子任务后入库以满足外键约束
            let sortedTasks = tasks.sorted { ($0.parent_id ?? 0) < ($1.parent_id ?? 0) }
            for task in sortedTasks {
                try Self.upsertTaskInTx(conn, task: task, nowISO: nowISO)
            }
        }
    }

    public func applyIncrementalDelta(_ pull: SyncPullResponse) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for list in (pull.upserts.lists ?? []) {
                try Self.upsertListInTx(conn, list: list, nowISO: nowISO)
            }
            for tag in (pull.upserts.tags ?? []) {
                try Self.upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            }
            let sortedTasks = (pull.upserts.tasks ?? []).sorted { ($0.parent_id ?? 0) < ($1.parent_id ?? 0) }
            for task in sortedTasks {
                try Self.upsertTaskInTx(conn, task: task, nowISO: nowISO)
            }
            for del in pull.deletes {
                switch del.entity {
                case "task":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tasks WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    _ = sqlite3_step(s)
                case "list":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM lists WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    _ = sqlite3_step(s)
                case "tag":
                    let s = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tags WHERE id = ?;")
                    defer { sqlite3_finalize(s) }
                    SQLiteDatabase.bindInt(s, index: 1, del.id)
                    _ = sqlite3_step(s)
                default:
                    break
                }
            }
        }
    }

    // MARK: - 合并去重指纹记录

    public func hasMergedFingerprint(_ fp: String) -> Bool {
        (try? db.performSync { conn in
            let s = try SQLiteDatabase.prepare(conn, sql: "SELECT 1 FROM merged_fingerprints WHERE fingerprint = ? LIMIT 1;")
            defer { sqlite3_finalize(s) }
            SQLiteDatabase.bindText(s, index: 1, fp)
            return sqlite3_step(s) == SQLITE_ROW
        }) ?? false
    }

    public func markMergedFingerprints(_ fps: [String]) throws {
        let nowISO = TimeZoneHelper.formatISO(Date())
        try db.inTransaction { conn in
            for fp in fps {
                let s = try SQLiteDatabase.prepare(
                    conn,
                    sql: "INSERT OR IGNORE INTO merged_fingerprints (fingerprint, merged_at) VALUES (?, ?);"
                )
                defer { sqlite3_finalize(s) }
                SQLiteDatabase.bindText(s, index: 1, fp)
                SQLiteDatabase.bindText(s, index: 2, nowISO)
                _ = sqlite3_step(s)
            }
        }
    }

    // MARK: - 单机快照导入导出

    public func exportSnapshot(timezone: String) throws -> StandaloneBackupSnapshot {
        let tz = TimeZoneHelper.resolve(timezone)
        let today = TimeZoneHelper.todayKey(in: tz)
        return StandaloneBackupSnapshot(
            version: 1,
            exported_at: TimeZoneHelper.formatISO(Date()),
            timezone: tz.identifier,
            lists: try fetchLists(todayYMD: today, in: tz),
            tags: try fetchTags(),
            tasks: try fetchAllActiveTasksRaw(),
            completions: try fetchCompletionLogs()
        )
    }

    public func importSnapshot(_ snapshot: StandaloneBackupSnapshot) throws {
        try replaceRemoteBaseline(lists: snapshot.lists, tags: snapshot.tags, tasks: snapshot.tasks)
        try ensureDefaultFruitLists()
    }

    // MARK: - 内部底层装配辅助

    private func fetchCompletionLogs() throws -> [CompletionLogItem] {
        try db.performSync { conn in
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: "SELECT id, task_id, task_title, list_kind, completed_at FROM completions ORDER BY id ASC;"
            )
            defer { sqlite3_finalize(stmt) }
            var out: [CompletionLogItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CompletionLogItem(
                    id: SQLiteDatabase.colInt(stmt, 0) ?? 0,
                    task_id: SQLiteDatabase.colInt(stmt, 1) ?? 0,
                    task_title: SQLiteDatabase.colString(stmt, 2) ?? "",
                    list_kind: ListKind(rawValue: SQLiteDatabase.colString(stmt, 3) ?? "none") ?? .none,
                    completed_at: SQLiteDatabase.colString(stmt, 4) ?? ""
                ))
            }
            return out
        }
    }

    private func fetchAllActiveTasksRaw() throws -> [TaskItem] {
        try db.performSync { conn in
            // 1. Lists 字典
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

            // 2. Task -> Tags 映射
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

            // 3. 全部未软删任务
            let stmt = try SQLiteDatabase.prepare(
                conn,
                sql: """
                SELECT id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority,
                       due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket,
                       recur_json, status, completed_at, sort_order, streak
                FROM tasks
                WHERE deleted_at IS NULL
                ORDER BY sort_order ASC, id ASC;
                """
            )
            defer { sqlite3_finalize(stmt) }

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
            return rawItems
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
        _ = sqlite3_step(stmt)
    }

    private static func upsertTagInTx(_ conn: OpaquePointer, tag: TaskTag, nowISO: String) throws {
        // 先清理同名异 ID 冲突
        let clean = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM tags WHERE name = ? AND id != ?;")
        defer { sqlite3_finalize(clean) }
        SQLiteDatabase.bindText(clean, index: 1, tag.name)
        SQLiteDatabase.bindInt(clean, index: 2, tag.id)
        _ = sqlite3_step(clean)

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
        _ = sqlite3_step(stmt)
    }

    private static func upsertTaskInTx(_ conn: OpaquePointer, task: TaskItem, nowISO: String) throws {
        if let list = task.list {
            try upsertListInTx(conn, list: list, nowISO: nowISO)
        }
        let recurStr = try task.recur.map { String(data: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }

        // 检查父任务是否已在本地存在，避免外键违例
        var safeParentID = task.parent_id
        if let pid = safeParentID {
            let pChk = try SQLiteDatabase.prepare(conn, sql: "SELECT 1 FROM tasks WHERE id = ? LIMIT 1;")
            defer { sqlite3_finalize(pChk) }
            SQLiteDatabase.bindInt(pChk, index: 1, pid)
            if sqlite3_step(pChk) != SQLITE_ROW {
                safeParentID = nil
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
        _ = sqlite3_step(stmt)

        let delTags = try SQLiteDatabase.prepare(conn, sql: "DELETE FROM task_tags WHERE task_id = ?;")
        defer { sqlite3_finalize(delTags) }
        SQLiteDatabase.bindInt(delTags, index: 1, task.id)
        _ = sqlite3_step(delTags)

        for tag in task.tags {
            try upsertTagInTx(conn, tag: tag, nowISO: nowISO)
            let insTT = try SQLiteDatabase.prepare(conn, sql: "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);")
            defer { sqlite3_finalize(insTT) }
            SQLiteDatabase.bindInt(insTT, index: 1, task.id)
            SQLiteDatabase.bindInt(insTT, index: 2, tag.id)
            _ = sqlite3_step(insTT)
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
}
