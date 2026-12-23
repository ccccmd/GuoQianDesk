import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 基于系统内置 `libsqlite3` 的轻量线程安全数据库引擎（WAL 模式、外键约束、版本化增量 Schema 迁移）。
public final class SQLiteDatabase: @unchecked Sendable {
    public enum DBError: LocalizedError {
        case openFailed(String)
        case execFailed(String)
        case prepareFailed(String)
        case stepFailed(String)

        public var errorDescription: String? {
            switch self {
            case .openFailed(let m), .execFailed(let m), .prepareFailed(let m), .stepFailed(let m):
                return m
            }
        }
    }

    public let path: String
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.ccccmd.guoqiandesk.sqlite.\(UUID().uuidString)")

    public init(path: String) throws {
        self.path = path
        let dir = (path as NSString).deletingLastPathComponent
        if !dir.isEmpty && path != ":memory:" {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "未知错误"
            if let h = handle { sqlite3_close(h) }
            throw DBError.openFailed("无法打开本地数据库 \(path)：\(msg)")
        }
        self.db = opened

        try performSync { conn in
            try Self.execRaw(conn, sql: "PRAGMA journal_mode = WAL;")
            try Self.execRaw(conn, sql: "PRAGMA synchronous = NORMAL;")
            try Self.execRaw(conn, sql: "PRAGMA foreign_keys = ON;")
            try Self.execRaw(conn, sql: "PRAGMA busy_timeout = 5000;")
            try Self.migrate(conn)
        }
    }

    deinit {
        if let handle = db {
            sqlite3_close_v2(handle)
        }
    }

    public func close() {
        queue.sync {
            if let handle = db {
                sqlite3_close_v2(handle)
                db = nil
            }
        }
    }

    public func performSync<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        try queue.sync {
            guard let conn = db else {
                throw DBError.openFailed("数据库连接已关闭")
            }
            return try block(conn)
        }
    }

    public func inTransaction<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        try performSync { conn in
            try Self.execRaw(conn, sql: "BEGIN IMMEDIATE;")
            do {
                let result = try block(conn)
                try Self.execRaw(conn, sql: "COMMIT;")
                return result
            } catch {
                try? Self.execRaw(conn, sql: "ROLLBACK;")
                throw error
            }
        }
    }

    /// 原子导出完整 SQLite 库副本（保留全部任务、清单、标签、完成日志、合并指纹与键值配置，零数据丢失）
    public func atomicCopyDatabase(to targetPath: String) throws {
        try performSync { conn in
            try Self.execRaw(conn, sql: "PRAGMA wal_checkpoint(TRUNCATE);")
            let fm = FileManager.default
            let dir = (targetPath as NSString).deletingLastPathComponent
            if !dir.isEmpty {
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            }
            if fm.fileExists(atPath: targetPath) {
                try fm.removeItem(atPath: targetPath)
            }
            try? fm.removeItem(atPath: targetPath + "-wal")
            try? fm.removeItem(atPath: targetPath + "-shm")

            let escaped = targetPath.replacingOccurrences(of: "'", with: "''")
            try Self.execRaw(conn, sql: "VACUUM INTO '\(escaped)';")
        }
    }

    public static func execRaw(_ conn: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(conn, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(conn))
            if let e = errMsg { sqlite3_free(e) }
            throw DBError.execFailed("SQL 执行失败：\(msg)")
        }
    }

    public static func prepare(_ conn: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(conn, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let s = stmt else {
            let msg = String(cString: sqlite3_errmsg(conn))
            throw DBError.prepareFailed("SQL 预编译失败：\(msg) [\(sql)]")
        }
        return s
    }

    /// 统一校验写语句返回码 `SQLITE_DONE`，任何磁盘满 / 只读 / 外键约束错误均立即抛错触发事务回滚
    public static func stepDone(_ stmt: OpaquePointer, _ conn: OpaquePointer, context: String = "写入") throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            let msg = String(cString: sqlite3_errmsg(conn))
            throw DBError.stepFailed("SQL \(context)失败（rc=\(rc)）：\(msg)")
        }
    }

    public static func bindText(_ stmt: OpaquePointer, index: Int32, _ value: String?) {
        if let v = value {
            sqlite3_bind_text(stmt, index, (v as NSString).utf8String, -1, SQLITE_TRANSIENT_DESTRUCTOR)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public static func bindInt(_ stmt: OpaquePointer, index: Int32, _ value: Int?) {
        if let v = value {
            sqlite3_bind_int64(stmt, index, sqlite3_int64(v))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public static func bindDouble(_ stmt: OpaquePointer, index: Int32, _ value: Double?) {
        if let v = value {
            sqlite3_bind_double(stmt, index, v)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public static func colString(_ stmt: OpaquePointer, _ col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: ptr)
    }

    public static func colInt(_ stmt: OpaquePointer, _ col: Int32) -> Int? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, col))
    }

    public static func colDouble(_ stmt: OpaquePointer, _ col: Int32) -> Double? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, col)
    }

    // MARK: - 版本化 Schema 迁移（兼容 v1.0.0 老库平滑升级至 v2）

    private static func hasColumn(_ conn: OpaquePointer, table: String, column: String) -> Bool {
        guard let stmt = try? prepare(conn, sql: "PRAGMA table_info(\(table));") else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if colString(stmt, 1) == column { return true }
        }
        return false
    }

    private static func currentVersion(_ conn: OpaquePointer) -> Int {
        guard let stmt = try? prepare(conn, sql: "SELECT COALESCE(MAX(version), 0) FROM schema_migrations;") else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? (colInt(stmt, 0) ?? 0) : 0
    }

    private static func recordVersion(_ conn: OpaquePointer, version: Int) throws {
        let stmt = try prepare(conn, sql: "INSERT OR REPLACE INTO schema_migrations (version, applied_at) VALUES (?, ?);")
        defer { sqlite3_finalize(stmt) }
        bindInt(stmt, index: 1, version)
        bindText(stmt, index: 2, TimeZoneHelper.formatISO(Date()))
        try stepDone(stmt, conn, context: "记录迁移版本 v\(version)")
    }

    private static func migrate(_ conn: OpaquePointer) throws {
        try execRaw(conn, sql: """
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS kv_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS lists (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'custom',
                color TEXT NOT NULL DEFAULT '#86632F',
                sort_order INTEGER NOT NULL DEFAULT 0,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS tags (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL UNIQUE,
                color TEXT NOT NULL DEFAULT '#86632F',
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS tasks (
                id INTEGER PRIMARY KEY,
                client_temp_id TEXT,
                list_id INTEGER REFERENCES lists(id) ON DELETE SET NULL,
                parent_id INTEGER REFERENCES tasks(id) ON DELETE CASCADE ON UPDATE CASCADE,
                prev_id INTEGER,
                title TEXT NOT NULL,
                notes TEXT NOT NULL DEFAULT '',
                priority INTEGER NOT NULL DEFAULT 0,
                due_at TEXT,
                plan_at TEXT,
                reminder_at TEXT,
                remind_offset_min INTEGER,
                duration_min INTEGER,
                bucket TEXT NOT NULL DEFAULT 'active',
                recur_json TEXT,
                status TEXT NOT NULL DEFAULT 'pending',
                completed_at TEXT,
                sort_order INTEGER NOT NULL DEFAULT 0,
                streak INTEGER NOT NULL DEFAULT 0,
                deleted_at TEXT,
                updated_at TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_tasks_status_due ON tasks(status, deleted_at, due_at, plan_at);
            CREATE INDEX IF NOT EXISTS idx_tasks_parent ON tasks(parent_id, deleted_at);
            CREATE INDEX IF NOT EXISTS idx_tasks_list ON tasks(list_id, deleted_at);

            CREATE TABLE IF NOT EXISTS task_tags (
                task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE ON UPDATE CASCADE,
                tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE ON UPDATE CASCADE,
                PRIMARY KEY (task_id, tag_id)
            );

            CREATE TABLE IF NOT EXISTS completions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                task_id INTEGER NOT NULL,
                task_title TEXT NOT NULL,
                list_kind TEXT NOT NULL DEFAULT 'none',
                completed_at TEXT NOT NULL,
                previous_due_at TEXT
            );

            CREATE INDEX IF NOT EXISTS idx_completions_at ON completions(completed_at);
            CREATE INDEX IF NOT EXISTS idx_completions_task ON completions(task_id);

            CREATE TABLE IF NOT EXISTS outbox_mutations (
                seq INTEGER PRIMARY KEY AUTOINCREMENT,
                mutation_id TEXT NOT NULL UNIQUE,
                op TEXT NOT NULL,
                temp_id TEXT,
                target_ref_json TEXT,
                payload_json TEXT,
                created_at REAL NOT NULL,
                last_error TEXT,
                is_permanent_error INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS merged_fingerprints (
                fingerprint TEXT PRIMARY KEY,
                merged_at TEXT NOT NULL,
                remote_entity_id INTEGER
            );
        """)

        let ver = currentVersion(conn)
        if ver < 2 {
            // 为 v1.0.0 老库补齐新增列并升级 `task_tags` 为 `ON UPDATE CASCADE`
            if !hasColumn(conn, table: "completions", column: "previous_due_at") {
                try execRaw(conn, sql: "ALTER TABLE completions ADD COLUMN previous_due_at TEXT;")
            }
            if !hasColumn(conn, table: "outbox_mutations", column: "is_permanent_error") {
                try execRaw(conn, sql: "ALTER TABLE outbox_mutations ADD COLUMN is_permanent_error INTEGER NOT NULL DEFAULT 0;")
            }
            if !hasColumn(conn, table: "merged_fingerprints", column: "remote_entity_id") {
                try execRaw(conn, sql: "ALTER TABLE merged_fingerprints ADD COLUMN remote_entity_id INTEGER;")
            }

            try execRaw(conn, sql: "PRAGMA foreign_keys = OFF;")
            try execRaw(conn, sql: "BEGIN IMMEDIATE;")
            do {
                try execRaw(conn, sql: """
                    CREATE TABLE task_tags_v2 (
                        task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE ON UPDATE CASCADE,
                        tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE ON UPDATE CASCADE,
                        PRIMARY KEY (task_id, tag_id)
                    );
                    INSERT OR IGNORE INTO task_tags_v2 (task_id, tag_id)
                    SELECT tt.task_id, tt.tag_id FROM task_tags tt
                    JOIN tasks k ON k.id = tt.task_id
                    JOIN tags g ON g.id = tt.tag_id;
                    DROP TABLE task_tags;
                    ALTER TABLE task_tags_v2 RENAME TO task_tags;
                """)
                try recordVersion(conn, version: 2)
                try execRaw(conn, sql: "COMMIT;")
            } catch {
                try? execRaw(conn, sql: "ROLLBACK;")
                try? execRaw(conn, sql: "PRAGMA foreign_keys = ON;")
                throw error
            }
            try execRaw(conn, sql: "PRAGMA foreign_keys = ON;")
        }

        if ver < 3 {
            try execRaw(conn, sql: """
                CREATE TABLE IF NOT EXISTS countdowns (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    title TEXT NOT NULL,
                    target_ymd TEXT NOT NULL,
                    recurrence TEXT NOT NULL DEFAULT 'none',
                    fruit_kind TEXT NOT NULL DEFAULT 'tanghulu',
                    is_pinned INTEGER NOT NULL DEFAULT 1,
                    notes TEXT NOT NULL DEFAULT '',
                    sort_order INTEGER NOT NULL DEFAULT 0,
                    deleted_at TEXT,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS calendar_subscriptions (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    remote_id INTEGER,
                    url TEXT NOT NULL,
                    name TEXT NOT NULL,
                    color TEXT NOT NULL DEFAULT '#C8362B',
                    raw_ics_cache TEXT,
                    last_fetched_at TEXT,
                    last_error TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS daily_reviews (
                    day_ymd TEXT PRIMARY KEY,
                    reflection_text TEXT NOT NULL DEFAULT '',
                    completed_count INTEGER NOT NULL DEFAULT 0,
                    focus_minutes INTEGER NOT NULL DEFAULT 0,
                    deferred_count INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS reminder_deliveries (
                    task_id INTEGER NOT NULL,
                    reminder_iso TEXT NOT NULL,
                    delivered_at TEXT NOT NULL,
                    PRIMARY KEY (task_id, reminder_iso)
                );
            """)
            try recordVersion(conn, version: 3)
        }

        if ver < 4 {
            // 幂等补齐 v2.2+ `remind_offset_min`、`duration_min` 与 v2.3+ `prev_id` 延续链字段，确保任意老版本工作区无缝平滑升级
            if !hasColumn(conn, table: "tasks", column: "remind_offset_min") {
                try execRaw(conn, sql: "ALTER TABLE tasks ADD COLUMN remind_offset_min INTEGER;")
            }
            if !hasColumn(conn, table: "tasks", column: "duration_min") {
                try execRaw(conn, sql: "ALTER TABLE tasks ADD COLUMN duration_min INTEGER;")
            }
            if !hasColumn(conn, table: "tasks", column: "prev_id") {
                try execRaw(conn, sql: "ALTER TABLE tasks ADD COLUMN prev_id INTEGER;")
            }
            try execRaw(conn, sql: "CREATE INDEX IF NOT EXISTS idx_tasks_prev ON tasks(prev_id, deleted_at);")
            try recordVersion(conn, version: 4)
        }

        if ver < 5 {
            try execRaw(conn, sql: """
                CREATE INDEX IF NOT EXISTS idx_tasks_completed_at ON tasks(status, deleted_at, completed_at);
                CREATE TABLE IF NOT EXISTS deferred_parent_links (
                    child_id INTEGER PRIMARY KEY,
                    parent_id INTEGER NOT NULL
                );
            """)
            try recordVersion(conn, version: 5)
        }
    }
}
