using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;
using Microsoft.Data.Sqlite;

namespace GuoQianDesk.Core.Storage
{
    /// <summary>
    /// 基于 Microsoft.Data.Sqlite 的本地 WAL 数据库仓储（与 macOS `LocalTaskRepository.swift` Schema v2 100% 同构）。
    /// 支持外键级联晋升、永久离线错误隔离、零幽灵副本撤销、原子级 `VACUUM INTO` 拷贝以及桌面/服务端双向 JSON 备份导入导出。
    /// </summary>
    public sealed class LocalTaskRepository : IDisposable
    {
        public sealed record CalendarCellDot(string Id, ListKind ListKind, string ColorHex, bool IsDone, string Title);

        public sealed record DaySummary(string Ymd, List<CalendarCellDot> Dots, int DoneCount, int PendingCount);

        public sealed record StoredOutboxRow(int Seq, MutationItem Item, string? LastError, bool IsPermanentError);

        public sealed record CompleteOutcome(
            TaskItem UpdatedTask,
            string? PreviousDueAt,
            string? PreviousPlanAt,
            TaskStatus PreviousStatus,
            string? PreviousCompletedAt,
            int? CompletionRowId,
            bool AllSubtasksJustCleared
        );

        public sealed class TaskPatch
        {
            public string? Title { get; init; }
            public string? Notes { get; init; }
            public bool UpdateListId { get; init; }
            public int? ListId { get; init; }
            public bool UpdatePrevId { get; init; }
            public int? PrevId { get; init; }
            public int? Priority { get; init; }
            public bool UpdateDueAt { get; init; }
            public string? DueAt { get; init; }
            public bool UpdatePlanAt { get; init; }
            public string? PlanAt { get; init; }
            public bool UpdateReminderAt { get; init; }
            public string? ReminderAt { get; init; }
            public bool UpdateRemindOffsetMin { get; init; }
            public int? RemindOffsetMin { get; init; }
            public bool UpdateDurationMin { get; init; }
            public int? DurationMin { get; init; }
            public TaskBucket? Bucket { get; init; }
            public bool UpdateRecur { get; init; }
            public RecurRule? Recur { get; init; }
            public List<int>? TagIds { get; init; }
        }

        private static readonly string[] TagPalette =
        {
            "#C8362B", "#8EA31E", "#BA8A49", "#C5960C", "#4A7C59", "#3B6E8C", "#8C5383"
        };

        private static readonly HashSet<int> PermanentHttpStatuses = new()
        {
            400, 403, 404, 409, 410, 413, 422, 424
        };

        private readonly object _lock = new();
        private readonly SqliteConnection _conn;
        public string DatabasePath { get; }

        public LocalTaskRepository(string path, bool seedStarterDataIfEmpty = true)
        {
            DatabasePath = path;
            if (path != ":memory:")
            {
                var dir = Path.GetDirectoryName(Path.GetFullPath(path));
                if (!string.IsNullOrEmpty(dir))
                    Directory.CreateDirectory(dir);
            }

            var csb = new SqliteConnectionStringBuilder
            {
                DataSource = path,
                Mode = path == ":memory:" ? SqliteOpenMode.Memory : SqliteOpenMode.ReadWriteCreate,
                Pooling = false
            };

            _conn = new SqliteConnection(csb.ToString());
            _conn.Open();

            if (path != ":memory:")
                ExecNonQuery("PRAGMA journal_mode = WAL;");
            ExecNonQuery("PRAGMA synchronous = NORMAL;");
            ExecNonQuery("PRAGMA foreign_keys = ON;");
            ExecNonQuery("PRAGMA busy_timeout = 4000;");

            BootstrapSchemaAndMigrate();
            EnsureDefaultFruitLists();
            if (seedStarterDataIfEmpty)
                SeedWelcomeTasksIfFirstLaunch();
        }

        public void Dispose()
        {
            lock (_lock)
            {
                try { _conn.Close(); } catch { }
                try { SqliteConnection.ClearPool(_conn); } catch { }
                try { _conn.Dispose(); } catch { }
            }
        }

        /// <summary>
        /// 原子级全库备份拷贝（先刷入 WAL 再执行 VACUUM INTO，完整携带所有表与元数据）。
        /// </summary>
        public void AtomicCopyDatabase(string destinationPath)
        {
            lock (_lock)
            {
                var fullDest = Path.GetFullPath(destinationPath);
                var destDir = Path.GetDirectoryName(fullDest);
                if (!string.IsNullOrEmpty(destDir))
                    Directory.CreateDirectory(destDir);

                foreach (var suffix in new[] { "", "-wal", "-shm" })
                {
                    var f = fullDest + suffix;
                    if (File.Exists(f)) File.Delete(f);
                }

                if (DatabasePath != ":memory:")
                {
                    try { ExecNonQuery("PRAGMA wal_checkpoint(TRUNCATE);"); } catch { }
                }
                var escaped = fullDest.Replace("'", "''");
                ExecNonQuery($"VACUUM INTO '{escaped}';");
            }
        }

        private void BootstrapSchemaAndMigrate()
        {
            ExecNonQuery(@"
                CREATE TABLE IF NOT EXISTS kv_meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS lists (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL,
                    kind TEXT NOT NULL DEFAULT 'custom',
                    color TEXT NOT NULL DEFAULT '#86632F',
                    sort_order INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS tags (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL UNIQUE,
                    color TEXT NOT NULL DEFAULT '#86632F',
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS tasks (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    client_temp_id TEXT,
                    list_id INTEGER REFERENCES lists(id) ON DELETE SET NULL ON UPDATE CASCADE,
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

                CREATE INDEX IF NOT EXISTS idx_tasks_status_due ON tasks(status, due_at, plan_at);
                CREATE INDEX IF NOT EXISTS idx_tasks_parent ON tasks(parent_id);
                CREATE INDEX IF NOT EXISTS idx_completions_at ON completions(completed_at);
                CREATE INDEX IF NOT EXISTS idx_completions_task ON completions(task_id);
            ");

            // 兼容旧版库（v1.0 ~ v2.2.x）幂等补列与 Schema v4 扩展表/索引
            EnsureColumnExists("tasks", "client_temp_id", "TEXT");
            EnsureColumnExists("tasks", "remind_offset_min", "INTEGER");
            EnsureColumnExists("tasks", "duration_min", "INTEGER");
            EnsureColumnExists("tasks", "prev_id", "INTEGER");
            EnsureColumnExists("completions", "previous_due_at", "TEXT");
            EnsureColumnExists("outbox_mutations", "is_permanent_error", "INTEGER NOT NULL DEFAULT 0");
            EnsureColumnExists("merged_fingerprints", "remote_entity_id", "INTEGER");
            ExecNonQuery("CREATE INDEX IF NOT EXISTS idx_tasks_prev ON tasks(prev_id);");

            ExecNonQuery(@"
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
            ");
        }

        private void EnsureColumnExists(string table, string column, string colDef)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = $"PRAGMA table_info({table});";
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                if (string.Equals(reader.GetString(1), column, StringComparison.OrdinalIgnoreCase))
                    return;
            }
            reader.Close();
            ExecNonQuery($"ALTER TABLE {table} ADD COLUMN {column} {colDef};");
        }

        // MARK: - KV 元数据

        public string? GetMeta(string key)
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT value FROM kv_meta WHERE key = $k LIMIT 1;";
                cmd.Parameters.AddWithValue("$k", key);
                return cmd.ExecuteScalar() as string;
            }
        }

        public void SetMeta(string key, string? value)
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                if (value != null)
                {
                    cmd.CommandText = "INSERT INTO kv_meta (key, value) VALUES ($k, $v) ON CONFLICT(key) DO UPDATE SET value = excluded.value;";
                    cmd.Parameters.AddWithValue("$k", key);
                    cmd.Parameters.AddWithValue("$v", value);
                }
                else
                {
                    cmd.CommandText = "DELETE FROM kv_meta WHERE key = $k;";
                    cmd.Parameters.AddWithValue("$k", key);
                }
                cmd.ExecuteNonQuery();
            }
        }

        // MARK: - 默认四果清单与新手种子

        public void EnsureDefaultFruitLists()
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();
                foreach (var fruit in FruitKindExtensions.All)
                {
                    using var chk = _conn.CreateCommand();
                    chk.Transaction = tx;
                    chk.CommandText = "SELECT id FROM lists WHERE kind = $k LIMIT 1;";
                    chk.Parameters.AddWithValue("$k", fruit.ToWireValue());
                    if (chk.ExecuteScalar() == null)
                    {
                        using var ins = _conn.CreateCommand();
                        ins.Transaction = tx;
                        ins.CommandText = "INSERT INTO lists (name, kind, color, sort_order, updated_at) VALUES ($n, $k, $c, $s, $u);";
                        ins.Parameters.AddWithValue("$n", fruit.Label());
                        ins.Parameters.AddWithValue("$k", fruit.ToWireValue());
                        ins.Parameters.AddWithValue("$c", fruit.DefaultColorHex());
                        ins.Parameters.AddWithValue("$s", fruit.SortRank());
                        ins.Parameters.AddWithValue("$u", nowIso);
                        ins.ExecuteNonQuery();
                    }
                }
                tx.Commit();
            }
        }

        private void SeedWelcomeTasksIfFirstLaunch()
        {
            if (GetMeta("welcome_seeded_v1") == "1") return;

            int existingCount;
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT COUNT(*) FROM tasks;";
                existingCount = Convert.ToInt32(cmd.ExecuteScalar(), CultureInfo.InvariantCulture);
            }

            if (existingCount == 0)
            {
                var tz = TimeZoneInfo.Local;
                var parts = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, tz);
                var lists = FetchLists(parts.Ymd, tz);
                int? hawId = lists.FirstOrDefault(l => l.Kind == ListKind.Tanghulu)?.Id;
                int? tennisId = lists.FirstOrDefault(l => l.Kind == ListKind.Tennis)?.Id;
                int? breadId = lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id;
                int? lemonId = lists.FirstOrDefault(l => l.Kind == ListKind.Lemon)?.Id;

                var todayMorning = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(parts.Year, parts.Month, parts.Day, 10, 0, 0, tz));
                var todayAfternoon = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(parts.Year, parts.Month, parts.Day, 15, 30, 0, tz));
                var twoDaysAgo = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(parts.Year, parts.Month, parts.Day, 18, 0, 0, tz).AddDays(-2));

                var project = CreateTask(new TaskDraft
                {
                    Title = "熟悉果签桌面端「四果折笺」",
                    Notes = "点击右上展卷按钮可查看完整节气月历与磨砂果袋扇形探卡",
                    ListId = hawId,
                    PlanAt = todayAfternoon,
                    Priority = 1,
                    TagNames = new List<string> { "果签" }
                }, tz);
                CreateTask(new TaskDraft { Title = "点亮一颗果子，看它沿弧线飞上顶部竹签", ListId = hawId, ParentId = project.Id }, tz);
                CreateTask(new TaskDraft { Title = "拉开顶栏黄铜拉链，体验番茄专注封签舱", ListId = hawId, ParentId = project.Id }, tz);
                CreateTask(new TaskDraft
                {
                    Title = "晨间一杯温水与桌面理签",
                    ListId = breadId,
                    DueAt = todayMorning,
                    Recur = RecurrenceEngine.WithAnchor(new RecurRule { Freq = Freq.Daily, Interval = 1 }, todayMorning)
                }, tz);
                CreateTask(new TaskDraft
                {
                    Title = "傍晚 30 分钟有氧散步或挥拍",
                    ListId = tennisId,
                    DueAt = todayAfternoon,
                    DurationMin = 30,
                    Recur = RecurrenceEngine.WithAnchor(new RecurRule { Freq = Freq.Weekly, Interval = 1, ByWeekday = new List<int> { 1, 3, 5 } }, todayAfternoon),
                    TagNames = new List<string> { "运动" }
                }, tz);
                CreateTask(new TaskDraft
                {
                    Title = "整理拖了两天的桌面下载夹（编辑卡内可滑橡皮擦删除）",
                    ListId = lemonId,
                    DueAt = twoDaysAgo,
                    Priority = 0
                }, tz);
            }

            SetMeta("welcome_seeded_v1", "1");
        }

        // MARK: - 清单与标签查询（严守 AGENTS.md 今日待办唯一计数口径）

        public List<TaskList> FetchLists(string todayYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var allTasks = FetchAllActiveTasksRawInLock();
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT id, name, kind, color, sort_order FROM lists ORDER BY sort_order ASC, id ASC;";
                using var reader = cmd.ExecuteReader();
                var result = new List<TaskList>();
                while (reader.Read())
                {
                    int id = reader.GetInt32(0);
                    string name = reader.GetString(1);
                    var kind = ListKindExtensions.ParseWire(reader.GetString(2));
                    string color = reader.GetString(3);
                    int sortOrder = reader.GetInt32(4);

                    int count;
                    if (kind == ListKind.Lemon)
                    {
                        count = allTasks.Count(t =>
                        {
                            if (t.ParentId != null || t.Status != TaskStatus.Pending || t.Bucket != TaskBucket.Active) return false;
                            var pYmd = TimeZoneHelper.Ymd(t.PlanAt, tz);
                            var dYmd = TimeZoneHelper.Ymd(t.DueAt, tz);
                            var effYmd = pYmd ?? dYmd;
                            if (effYmd != null && string.CompareOrdinal(effYmd, todayYmd) < 0) return true;
                            if (t.ListId == id)
                            {
                                if (pYmd == null && dYmd == null) return true;
                                if (pYmd != null && string.CompareOrdinal(pYmd, todayYmd) <= 0) return true;
                                if (dYmd != null && string.CompareOrdinal(dYmd, todayYmd) <= 0) return true;
                            }
                            return false;
                        });
                    }
                    else
                    {
                        count = allTasks.Count(t =>
                        {
                            if (t.ParentId != null || t.Status != TaskStatus.Pending || t.Bucket != TaskBucket.Active || t.ListId != id) return false;
                            var pYmd = TimeZoneHelper.Ymd(t.PlanAt, tz);
                            var dYmd = TimeZoneHelper.Ymd(t.DueAt, tz);
                            var effYmd = pYmd ?? dYmd;
                            if (effYmd != null && string.CompareOrdinal(effYmd, todayYmd) < 0) return false;
                            if (pYmd == null && dYmd == null) return true;
                            if (pYmd != null && string.CompareOrdinal(pYmd, todayYmd) <= 0) return true;
                            if (dYmd != null && string.CompareOrdinal(dYmd, todayYmd) <= 0) return true;
                            return false;
                        });
                    }

                    result.Add(new TaskList
                    {
                        Id = id,
                        Name = name,
                        Kind = kind,
                        Color = color,
                        SortOrder = sortOrder,
                        PendingCount = count
                    });
                }
                return result;
            }
        }

        public TaskList CreateCustomList(string name, string color = "#86632F")
        {
            lock (_lock)
            {
                var trimmed = name.Trim();
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "INSERT INTO lists (name, kind, color, sort_order, updated_at) VALUES ($n, 'custom', $c, 100, $u); SELECT last_insert_rowid();";
                cmd.Parameters.AddWithValue("$n", trimmed);
                cmd.Parameters.AddWithValue("$c", color);
                cmd.Parameters.AddWithValue("$u", nowIso);
                int id = Convert.ToInt32(cmd.ExecuteScalar(), CultureInfo.InvariantCulture);
                return new TaskList { Id = id, Name = trimmed, Kind = ListKind.Custom, Color = color, SortOrder = 100, PendingCount = 0 };
            }
        }

        public List<TaskTag> FetchTags()
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = @"
                    SELECT g.id, g.name, g.color,
                           (SELECT COUNT(*) FROM task_tags tt JOIN tasks t ON t.id = tt.task_id
                            WHERE tt.tag_id = g.id AND t.deleted_at IS NULL AND t.status = 'pending')
                    FROM tags g ORDER BY g.name ASC;";
                using var reader = cmd.ExecuteReader();
                var outList = new List<TaskTag>();
                while (reader.Read())
                {
                    outList.Add(new TaskTag
                    {
                        Id = reader.GetInt32(0),
                        Name = reader.GetString(1),
                        Color = reader.GetString(2),
                        TaskCount = reader.GetInt32(3)
                    });
                }
                return outList;
            }
        }

        // MARK: - 任务查询与月历聚合（排除已软删与子任务的完成日志）

        public List<TaskItem> FetchAllActiveTasks()
        {
            lock (_lock) return FetchAllActiveTasksRawInLock();
        }

        public TaskItem? FetchTaskById(int id)
        {
            lock (_lock) return FetchAllActiveTasksRawInLock().FirstOrDefault(t => t.Id == id);
        }

        public List<TaskItem> FetchSubtasks(int parentId)
        {
            lock (_lock)
            {
                return FetchAllActiveTasksRawInLock()
                    .Where(t => t.ParentId == parentId)
                    .OrderBy(t => t.Status == TaskStatus.Done ? 1 : 0)
                    .ThenBy(t => t.SortOrder)
                    .ThenBy(t => t.Id)
                    .ToList();
            }
        }

        public List<TaskItem> FetchTodayTasks(string todayYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var rawAll = FetchAllActiveTasksRawInLock();
                var subtaskIds = rawAll.Where(t => t.ParentId != null).Select(t => t.Id).ToHashSet();
                var all = rawAll.Where(t => t.ParentId == null).ToList();
                var excludedIds = FetchSoftDeletedTaskIdsInLock();
                excludedIds.UnionWith(subtaskIds);

                var baseList = all.Where(task =>
                {
                    if (task.Bucket == TaskBucket.Someday && task.Status == TaskStatus.Pending) return false;
                    if (task.Status == TaskStatus.Done)
                        return TimeZoneHelper.Ymd(task.CompletedAt, tz) == todayYmd;

                    var planYmd = TimeZoneHelper.Ymd(task.PlanAt, tz);
                    var dueYmd = TimeZoneHelper.Ymd(task.DueAt, tz);
                    if (planYmd == null && dueYmd == null) return true;
                    if (planYmd != null && string.CompareOrdinal(planYmd, todayYmd) <= 0) return true;
                    if (dueYmd != null && string.CompareOrdinal(dueYmd, todayYmd) <= 0) return true;
                    return false;
                }).ToList();

                var alreadyDoneIds = baseList.Where(t => t.Status == TaskStatus.Done).Select(t => t.Id).ToHashSet();
                var listByKind = FetchAllListsSimpleInLock().GroupBy(l => l.Kind).ToDictionary(g => g.Key, g => g.First());
                var logs = FetchActiveCompletionLogsInLock(excludedIds);

                foreach (var log in logs)
                {
                    if (TimeZoneHelper.Ymd(log.CompletedAt, tz) != todayYmd || alreadyDoneIds.Contains(log.TaskId))
                        continue;

                    var liveMaster = all.FirstOrDefault(t => t.Id == log.TaskId);
                    if (liveMaster != null && liveMaster.Recur == null && liveMaster.Status == TaskStatus.Pending)
                        continue;

                    var matchedList = liveMaster?.List ?? (listByKind.TryGetValue(log.ListKind, out var lk) ? lk : null);
                    baseList.Add(new TaskItem
                    {
                        Id = -900_000 - log.Id,
                        BackingTaskId = log.TaskId,
                        CompletionLogId = log.Id,
                        ListId = matchedList?.Id,
                        Title = liveMaster?.Title ?? log.TaskTitle,
                        DueAt = log.PreviousDueAt,
                        Recur = liveMaster?.Recur?.Clone(),
                        Status = TaskStatus.Done,
                        CompletedAt = log.CompletedAt,
                        SortOrder = 9999,
                        List = matchedList?.Clone(),
                        Tags = liveMaster != null ? new List<TaskTag>(liveMaster.Tags) : new List<TaskTag>(),
                        Streak = liveMaster?.Streak
                    });
                }

                baseList.Sort((a, b) => CompareTasksForDisplay(a, b, todayYmd, tz));
                return baseList;
            }
        }

        public List<TaskItem> FetchTasksForDay(string dayYmd, string todayYmd, TimeZoneInfo tz)
        {
            if (dayYmd == todayYmd)
                return FetchTodayTasks(todayYmd, tz);

            lock (_lock)
            {
                if (TimeZoneHelper.ParseYmd(dayYmd) is not var (y, m, d))
                    return new List<TaskItem>();

                var rawAll = FetchAllActiveTasksRawInLock();
                var subtaskIds = rawAll.Where(t => t.ParentId != null).Select(t => t.Id).ToHashSet();
                var all = rawAll.Where(t => t.ParentId == null).ToList();
                var excludedIds = FetchSoftDeletedTaskIdsInLock();
                excludedIds.UnionWith(subtaskIds);

                var dayStart = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, 0, 0, 0, tz));
                var dayEnd = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, 23, 59, 59, tz));

                var result = new List<TaskItem>();
                var doneIdsOnDay = new HashSet<int>();

                foreach (var task in all)
                {
                    if (task.Status == TaskStatus.Done)
                    {
                        if (TimeZoneHelper.Ymd(task.CompletedAt, tz) == dayYmd)
                        {
                            result.Add(task);
                            doneIdsOnDay.Add(task.Id);
                        }
                        continue;
                    }
                    if (task.Bucket != TaskBucket.Active) continue;
                    if (TimeZoneHelper.Ymd(task.EffectiveIso, tz) == dayYmd)
                    {
                        result.Add(task);
                        continue;
                    }
                    if (task.Recur != null && !string.IsNullOrEmpty(task.DueAt) && string.CompareOrdinal(dayYmd, todayYmd) > 0)
                    {
                        var hits = RecurrenceEngine.VirtualOccurrences(task.Recur, task.DueAt, dayStart, dayEnd, tz);
                        if (hits.Count > 0)
                        {
                            var virtualCopy = task.Clone();
                            virtualCopy.DueAt = hits[0];
                            virtualCopy.PlanAt = null;
                            virtualCopy.VirtualOccurrence = true;
                            result.Add(virtualCopy);
                        }
                    }
                }

                if (string.CompareOrdinal(dayYmd, todayYmd) < 0)
                {
                    var listByKind = FetchAllListsSimpleInLock().GroupBy(l => l.Kind).ToDictionary(g => g.Key, g => g.First());
                    foreach (var log in FetchActiveCompletionLogsInLock(excludedIds))
                    {
                        if (TimeZoneHelper.Ymd(log.CompletedAt, tz) != dayYmd || doneIdsOnDay.Contains(log.TaskId))
                            continue;
                        var master = all.FirstOrDefault(t => t.Id == log.TaskId);
                        var matchedList = master?.List ?? (listByKind.TryGetValue(log.ListKind, out var lk) ? lk : null);
                        result.Add(new TaskItem
                        {
                            Id = -900_000 - log.Id,
                            BackingTaskId = log.TaskId,
                            CompletionLogId = log.Id,
                            ListId = matchedList?.Id,
                            Title = master?.Title ?? log.TaskTitle,
                            DueAt = log.PreviousDueAt,
                            Recur = master?.Recur?.Clone(),
                            Status = TaskStatus.Done,
                            CompletedAt = log.CompletedAt,
                            SortOrder = 9999,
                            List = matchedList?.Clone()
                        });
                    }
                }

                result.Sort((a, b) => CompareTasksForDisplay(a, b, todayYmd, tz));
                return result;
            }
        }

        public (List<string> Days, Dictionary<string, DaySummary> Map) BuildMonthSummaries(int year, int month, string todayYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                int firstDays = TimeZoneHelper.DaysFromCivil(year, month, 1);
                int firstDow0Sun = TimeZoneHelper.Weekday0Sun(firstDays);
                int leading = (firstDow0Sun + 6) % 7;
                int gridStart = firstDays - leading;
                var gridDays = Enumerable.Range(0, 42).Select(i => TimeZoneHelper.YmdFromDays(gridStart + i)).ToList();

                var firstYmd = gridDays[0];
                var lastYmd = gridDays[^1];
                if (TimeZoneHelper.ParseYmd(firstYmd) is not var (fy, fm, fd) ||
                    TimeZoneHelper.ParseYmd(lastYmd) is not var (ly, lm, ld))
                {
                    return (new List<string>(), new Dictionary<string, DaySummary>());
                }

                var rangeStartIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(fy, fm, fd, 0, 0, 0, tz));
                var rangeEndIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ly, lm, ld, 23, 59, 59, tz));

                var rawAll = FetchAllActiveTasksRawInLock();
                var subtaskIds = rawAll.Where(t => t.ParentId != null).Select(t => t.Id).ToHashSet();
                var all = rawAll.Where(t => t.ParentId == null).ToList();
                var excludedIds = FetchSoftDeletedTaskIdsInLock();
                excludedIds.UnionWith(subtaskIds);
                var completionLogs = FetchActiveCompletionLogsInLock(excludedIds);

                var dotsByDay = new Dictionary<string, List<CalendarCellDot>>();
                var doneByDay = new Dictionary<string, int>();
                var pendingByDay = new Dictionary<string, int>();
                var loggedDoneTaskDay = new HashSet<string>();

                List<CalendarCellDot> GetDots(string ymd)
                {
                    if (!dotsByDay.TryGetValue(ymd, out var list))
                    {
                        list = new List<CalendarCellDot>();
                        dotsByDay[ymd] = list;
                    }
                    return list;
                }

                foreach (var log in completionLogs)
                {
                    var ymd = TimeZoneHelper.Ymd(log.CompletedAt, tz);
                    if (ymd == null || string.CompareOrdinal(ymd, firstYmd) < 0 || string.CompareOrdinal(ymd, lastYmd) > 0)
                        continue;

                    loggedDoneTaskDay.Add($"{ymd}#{log.TaskId}");
                    doneByDay[ymd] = doneByDay.GetValueOrDefault(ymd) + 1;
                    var color = log.ListKind.ToFruit()?.DefaultColorHex() ?? "#86632F";
                    GetDots(ymd).Add(new CalendarCellDot($"log-{log.Id}", log.ListKind, color, true, log.TaskTitle));
                }

                foreach (var task in all)
                {
                    var kind = task.List?.Kind ?? ListKind.None;
                    var color = task.List?.Color ?? kind.ToFruit()?.DefaultColorHex() ?? "#86632F";
                    if (task.Status == TaskStatus.Done)
                    {
                        var ymd = TimeZoneHelper.Ymd(task.CompletedAt, tz);
                        if (ymd != null && string.CompareOrdinal(ymd, firstYmd) >= 0 && string.CompareOrdinal(ymd, lastYmd) <= 0)
                        {
                            var key = $"{ymd}#{task.Id}";
                            if (!loggedDoneTaskDay.Contains(key))
                            {
                                doneByDay[ymd] = doneByDay.GetValueOrDefault(ymd) + 1;
                                GetDots(ymd).Add(new CalendarCellDot($"done-{task.Id}", kind, color, true, task.Title));
                            }
                        }
                        continue;
                    }

                    if (task.Bucket != TaskBucket.Active) continue;
                    var effYmd = TimeZoneHelper.Ymd(task.EffectiveIso, tz);
                    if (effYmd != null && string.CompareOrdinal(effYmd, firstYmd) >= 0 && string.CompareOrdinal(effYmd, lastYmd) <= 0)
                    {
                        var dispKind = string.CompareOrdinal(effYmd, todayYmd) < 0 ? ListKind.Lemon : kind;
                        pendingByDay[effYmd] = pendingByDay.GetValueOrDefault(effYmd) + 1;
                        GetDots(effYmd).Add(new CalendarCellDot($"pend-{task.Id}", dispKind, color, false, task.Title));
                    }

                    if (task.Recur != null && !string.IsNullOrEmpty(task.DueAt))
                    {
                        var occs = RecurrenceEngine.VirtualOccurrences(task.Recur, task.DueAt, rangeStartIso, rangeEndIso, tz);
                        foreach (var iso in occs)
                        {
                            var vYmd = TimeZoneHelper.Ymd(iso, tz);
                            if (vYmd != null && string.CompareOrdinal(vYmd, todayYmd) > 0 && vYmd != effYmd)
                            {
                                pendingByDay[vYmd] = pendingByDay.GetValueOrDefault(vYmd) + 1;
                                GetDots(vYmd).Add(new CalendarCellDot($"virt-{task.Id}-{vYmd}", kind, color, false, task.Title));
                            }
                        }
                    }
                }

                var map = new Dictionary<string, DaySummary>(42);
                foreach (var day in gridDays)
                {
                    var dots = dotsByDay.TryGetValue(day, out var rawDots)
                        ? rawDots.OrderBy(d => d.IsDone ? 1 : 0).ToList()
                        : new List<CalendarCellDot>();
                    map[day] = new DaySummary(day, dots, doneByDay.GetValueOrDefault(day), pendingByDay.GetValueOrDefault(day));
                }
                return (gridDays, map);
            }
        }

        // MARK: - 节气藏印汇总、非循环逾期清酸队列与「寻签令」全文检索

        public List<SeasonalSealEngine.CompletionDayRecord> FetchDailyCompletionSummaries(TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var rawAll = FetchAllActiveTasksRawInLock();
                var subtaskIds = rawAll.Where(t => t.ParentId != null).Select(t => t.Id).ToHashSet();
                var topAll = rawAll.Where(t => t.ParentId == null).ToList();
                var excludedIds = FetchSoftDeletedTaskIdsInLock();
                excludedIds.UnionWith(subtaskIds);
                var completionLogs = FetchActiveCompletionLogsInLock(excludedIds);

                var countByDay = new Dictionary<string, int>();
                var sampleByDay = new Dictionary<string, string>();
                var loggedDoneTaskDay = new HashSet<string>();

                foreach (var log in completionLogs)
                {
                    var ymd = TimeZoneHelper.Ymd(log.CompletedAt, tz);
                    if (string.IsNullOrEmpty(ymd)) continue;
                    loggedDoneTaskDay.Add($"{ymd}#{log.TaskId}");
                    countByDay[ymd] = countByDay.GetValueOrDefault(ymd) + 1;
                    if (!sampleByDay.ContainsKey(ymd) && !string.IsNullOrEmpty(log.TaskTitle))
                        sampleByDay[ymd] = log.TaskTitle;
                }

                foreach (var task in topAll.Where(t => t.Status == TaskStatus.Done))
                {
                    var ymd = TimeZoneHelper.Ymd(task.CompletedAt, tz);
                    if (string.IsNullOrEmpty(ymd)) continue;
                    var key = $"{ymd}#{task.Id}";
                    if (!loggedDoneTaskDay.Contains(key))
                    {
                        countByDay[ymd] = countByDay.GetValueOrDefault(ymd) + 1;
                        if (!sampleByDay.ContainsKey(ymd) && !string.IsNullOrEmpty(task.Title))
                            sampleByDay[ymd] = task.Title;
                    }
                }

                return countByDay.Keys
                    .OrderBy(k => k, StringComparer.Ordinal)
                    .Select(ymd => new SeasonalSealEngine.CompletionDayRecord(
                        ymd,
                        countByDay[ymd],
                        sampleByDay.TryGetValue(ymd, out var s) ? s : null))
                    .ToList();
            }
        }

        public List<TaskItem> FetchOverduePendingTasks(string todayYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var topAll = FetchAllActiveTasksRawInLock().Where(t => t.ParentId == null).ToList();
                var overdue = topAll.Where(task =>
                {
                    if (task.Status != TaskStatus.Pending ||
                        task.Bucket != TaskBucket.Active ||
                        task.Recur != null ||
                        task.VirtualOccurrence)
                    {
                        return false;
                    }
                    var effYmd = TimeZoneHelper.Ymd(task.EffectiveIso, tz);
                    return effYmd != null && string.CompareOrdinal(effYmd, todayYmd) < 0;
                }).ToList();

                overdue.Sort((a, b) =>
                {
                    var ay = TimeZoneHelper.Ymd(a.EffectiveIso, tz) ?? todayYmd;
                    var by = TimeZoneHelper.Ymd(b.EffectiveIso, tz) ?? todayYmd;
                    int cmp = string.CompareOrdinal(ay, by);
                    return cmp != 0 ? cmp : CompareTasksForDisplay(a, b, todayYmd, tz);
                });
                return overdue;
            }
        }

        public List<TaskItem> SearchTasks(string query, string todayYmd, TimeZoneInfo tz, int limit = 18)
        {
            lock (_lock)
            {
                var trimmed = (query ?? "").Trim();
                var topAll = FetchAllActiveTasksRawInLock().Where(t => t.ParentId == null).ToList();
                List<TaskItem> candidates;
                if (string.IsNullOrEmpty(trimmed))
                {
                    candidates = topAll.Where(t => t.Status == TaskStatus.Pending).ToList();
                }
                else
                {
                    candidates = topAll.Where(task =>
                        task.Title.Contains(trimmed, StringComparison.OrdinalIgnoreCase) ||
                        task.Notes.Contains(trimmed, StringComparison.OrdinalIgnoreCase) ||
                        (task.List?.Name?.Contains(trimmed, StringComparison.OrdinalIgnoreCase) == true) ||
                        task.Tags.Any(g => g.Name.Contains(trimmed, StringComparison.OrdinalIgnoreCase) ||
                                           $"#{g.Name}".Contains(trimmed, StringComparison.OrdinalIgnoreCase))
                    ).ToList();
                }
                candidates.Sort((a, b) => CompareTasksForDisplay(a, b, todayYmd, tz));
                return candidates.Take(Math.Max(1, limit)).ToList();
            }
        }

        // MARK: - 任务增删改与勾选推进

        public TaskItem CreateTask(
            TaskDraft draft,
            TimeZoneInfo tz,
            bool useNegativeTempId = false,
            string? clientTempId = null)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                RecurRule? finalRecur = null;
                if (draft.Recur != null)
                {
                    var seedDue = draft.DueAt ?? draft.PlanAt ?? nowIso;
                    finalRecur = RecurrenceEngine.WithAnchor(draft.Recur, seedDue);
                }

                var effectiveDue = draft.DueAt ?? (finalRecur != null ? (draft.PlanAt ?? nowIso) : null);
                string? recurJson = finalRecur != null ? JsonSerializer.Serialize(finalRecur) : null;
                var safeBucket = (finalRecur != null || effectiveDue != null || draft.PlanAt != null)
                    ? TaskBucket.Active
                    : (draft.Bucket ?? TaskBucket.Active);

                int insertedId = 0;
                using var tx = _conn.BeginTransaction();

                int? explicitId = null;
                if (useNegativeTempId)
                {
                    using var minCmd = _conn.CreateCommand();
                    minCmd.Transaction = tx;
                    minCmd.CommandText = "SELECT COALESCE(MIN(id), 0) FROM tasks WHERE id < 0 AND id > -900000;";
                    int minNeg = Convert.ToInt32(minCmd.ExecuteScalar(), CultureInfo.InvariantCulture);
                    explicitId = Math.Min(minNeg, 0) - 1;
                }

                using var maxOrderCmd = _conn.CreateCommand();
                maxOrderCmd.Transaction = tx;
                maxOrderCmd.CommandText = "SELECT COALESCE(MAX(sort_order), 0) FROM tasks;";
                int nextSort = Convert.ToInt32(maxOrderCmd.ExecuteScalar(), CultureInfo.InvariantCulture) + 1;

                int? validPrevId = null;
                if (!draft.ParentId.HasValue && draft.PrevId is int reqPrev)
                {
                    int? prevListId = null;
                    bool prevFound = false;
                    using (var pChk = _conn.CreateCommand())
                    {
                        pChk.Transaction = tx;
                        pChk.CommandText = "SELECT list_id FROM tasks WHERE id = $pid AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;";
                        pChk.Parameters.AddWithValue("$pid", reqPrev);
                        using var r = pChk.ExecuteReader();
                        if (r.Read())
                        {
                            prevFound = true;
                            prevListId = r.IsDBNull(0) ? null : r.GetInt32(0);
                        }
                    }
                    if (prevFound && prevListId == draft.ListId)
                    {
                        using var sChk = _conn.CreateCommand();
                        sChk.Transaction = tx;
                        sChk.CommandText = "SELECT 1 FROM tasks WHERE prev_id = $pid AND deleted_at IS NULL LIMIT 1;";
                        sChk.Parameters.AddWithValue("$pid", reqPrev);
                        if (sChk.ExecuteScalar() == null)
                            validPrevId = reqPrev;
                    }
                }

                using (var ins = _conn.CreateCommand())
                {
                    ins.Transaction = tx;
                    ins.CommandText = @"
                        INSERT INTO tasks
                        (id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority, due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket, recur_json, status, sort_order, updated_at)
                        VALUES ($id, $ct, $lid, $pid, $prid, $t, $n, $p, $due, $plan, $rem, $roff, $dur, $b, $rec, 'pending', $so, $u);";
                    ins.Parameters.AddWithValue("$id", (object?)explicitId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$ct", (object?)clientTempId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$lid", (object?)draft.ListId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$pid", (object?)draft.ParentId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$prid", (object?)validPrevId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$t", draft.Title.Trim());
                    ins.Parameters.AddWithValue("$n", draft.Notes ?? "");
                    ins.Parameters.AddWithValue("$p", draft.Priority);
                    ins.Parameters.AddWithValue("$due", (object?)effectiveDue ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$plan", (object?)draft.PlanAt ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$rem", (object?)draft.ReminderAt ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$roff", (object?)draft.RemindOffsetMin ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$dur", (object?)draft.DurationMin ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$b", safeBucket.ToString().ToLowerInvariant());
                    ins.Parameters.AddWithValue("$rec", (object?)recurJson ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$so", nextSort);
                    ins.Parameters.AddWithValue("$u", nowIso);
                    ins.ExecuteNonQuery();
                }

                if (explicitId.HasValue)
                {
                    insertedId = explicitId.Value;
                }
                else
                {
                    using var lastCmd = _conn.CreateCommand();
                    lastCmd.Transaction = tx;
                    lastCmd.CommandText = "SELECT last_insert_rowid();";
                    insertedId = Convert.ToInt32(lastCmd.ExecuteScalar(), CultureInfo.InvariantCulture);
                }

                var finalTagIds = new HashSet<int>(draft.TagIds ?? Enumerable.Empty<int>());
                if (draft.TagNames != null)
                {
                    foreach (var tn in draft.TagNames)
                    {
                        var createdTag = EnsureTagInTx(tx, tn);
                        finalTagIds.Add(createdTag.Id);
                    }
                }
                foreach (int tid in finalTagIds)
                {
                    using var bind = _conn.CreateCommand();
                    bind.Transaction = tx;
                    bind.CommandText = "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES ($tid, $gid);";
                    bind.Parameters.AddWithValue("$tid", insertedId);
                    bind.Parameters.AddWithValue("$gid", tid);
                    bind.ExecuteNonQuery();
                }

                tx.Commit();
                return FetchAllActiveTasksRawInLock().First(t => t.Id == insertedId);
            }
        }

        public TaskItem? UpdateTask(int id, TaskPatch patch)
        {
            lock (_lock)
            {
                var cur = FetchAllActiveTasksRawInLock().FirstOrDefault(t => t.Id == id);
                if (cur == null) return null;

                var nextTitle = patch.Title ?? cur.Title;
                var nextNotes = patch.Notes ?? cur.Notes;
                var nextListId = patch.UpdateListId ? patch.ListId : cur.ListId;
                bool listChanged = nextListId != cur.ListId;
                int? candidatePrevId = listChanged ? null : (patch.UpdatePrevId ? patch.PrevId : cur.PrevId);
                var nextPriority = patch.Priority ?? cur.Priority;
                var nextDue = patch.UpdateDueAt ? patch.DueAt : cur.DueAt;
                var nextPlan = patch.UpdatePlanAt ? patch.PlanAt : cur.PlanAt;
                var nextRem = patch.UpdateReminderAt ? patch.ReminderAt : cur.ReminderAt;
                var nextRemOff = patch.UpdateRemindOffsetMin ? patch.RemindOffsetMin : cur.RemindOffsetMin;
                var nextDur = patch.UpdateDurationMin ? patch.DurationMin : cur.DurationMin;
                var nextBucket = patch.Bucket ?? cur.Bucket;
                var nextRecur = patch.UpdateRecur ? patch.Recur : cur.Recur;
                if (nextRecur != null)
                {
                    nextRecur = RecurrenceEngine.WithAnchor(nextRecur, nextDue ?? nextPlan, reset: patch.UpdateDueAt || cur.Recur == null);
                    nextBucket = TaskBucket.Active;
                }

                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                var recurJson = nextRecur != null ? JsonSerializer.Serialize(nextRecur) : null;

                using var tx = _conn.BeginTransaction();

                if (listChanged)
                {
                    using var detachSucc = _conn.CreateCommand();
                    detachSucc.Transaction = tx;
                    detachSucc.CommandText = "UPDATE tasks SET prev_id = NULL, updated_at = $u WHERE prev_id = $id AND deleted_at IS NULL;";
                    detachSucc.Parameters.AddWithValue("$u", nowIso);
                    detachSucc.Parameters.AddWithValue("$id", id);
                    detachSucc.ExecuteNonQuery();
                }

                int? resolvedPrevId = candidatePrevId;
                if (candidatePrevId is int reqPrev)
                {
                    bool ok = !cur.ParentId.HasValue && reqPrev != id;
                    if (ok)
                    {
                        using var pChk = _conn.CreateCommand();
                        pChk.Transaction = tx;
                        pChk.CommandText = "SELECT list_id FROM tasks WHERE id = $pid AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;";
                        pChk.Parameters.AddWithValue("$pid", reqPrev);
                        using var r = pChk.ExecuteReader();
                        if (r.Read())
                        {
                            int? pList = r.IsDBNull(0) ? null : r.GetInt32(0);
                            ok = (pList == nextListId);
                        }
                        else
                        {
                            ok = false;
                        }
                    }
                    if (ok)
                    {
                        using var sChk = _conn.CreateCommand();
                        sChk.Transaction = tx;
                        sChk.CommandText = "SELECT 1 FROM tasks WHERE prev_id = $pid AND id != $id AND deleted_at IS NULL LIMIT 1;";
                        sChk.Parameters.AddWithValue("$pid", reqPrev);
                        sChk.Parameters.AddWithValue("$id", id);
                        if (sChk.ExecuteScalar() != null) ok = false;
                    }
                    if (ok)
                    {
                        int? walk = reqPrev;
                        var seen = new HashSet<int> { id };
                        while (walk is int w)
                        {
                            if (!seen.Add(w)) { ok = false; break; }
                            using var wCmd = _conn.CreateCommand();
                            wCmd.Transaction = tx;
                            wCmd.CommandText = "SELECT prev_id FROM tasks WHERE id = $wid AND deleted_at IS NULL LIMIT 1;";
                            wCmd.Parameters.AddWithValue("$wid", w);
                            var res = wCmd.ExecuteScalar();
                            walk = (res is long l) ? (int)l : (res is int iv ? iv : null);
                        }
                    }
                    if (!ok)
                    {
                        resolvedPrevId = listChanged ? null : (cur.PrevId == reqPrev ? null : cur.PrevId);
                    }
                }

                using (var cmd = _conn.CreateCommand())
                {
                    cmd.Transaction = tx;
                    cmd.CommandText = @"
                        UPDATE tasks
                        SET title = $t, notes = $n, list_id = $lid, prev_id = $prid, priority = $p,
                            due_at = $due, plan_at = $plan, reminder_at = $rem, remind_offset_min = $roff, duration_min = $dur,
                            bucket = $b, recur_json = $rec, updated_at = $u
                        WHERE id = $id;";
                    cmd.Parameters.AddWithValue("$t", nextTitle.Trim());
                    cmd.Parameters.AddWithValue("$n", nextNotes);
                    cmd.Parameters.AddWithValue("$lid", (object?)nextListId ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$prid", (object?)resolvedPrevId ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$p", nextPriority);
                    cmd.Parameters.AddWithValue("$due", (object?)nextDue ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$plan", (object?)nextPlan ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$rem", (object?)nextRem ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$roff", (object?)nextRemOff ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$dur", (object?)nextDur ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$b", nextBucket.ToString().ToLowerInvariant());
                    cmd.Parameters.AddWithValue("$rec", (object?)recurJson ?? DBNull.Value);
                    cmd.Parameters.AddWithValue("$u", nowIso);
                    cmd.Parameters.AddWithValue("$id", id);
                    cmd.ExecuteNonQuery();
                }

                if (patch.TagIds != null)
                {
                    using (var del = _conn.CreateCommand())
                    {
                        del.Transaction = tx;
                        del.CommandText = "DELETE FROM task_tags WHERE task_id = $id;";
                        del.Parameters.AddWithValue("$id", id);
                        del.ExecuteNonQuery();
                    }
                    foreach (int gid in patch.TagIds)
                    {
                        using var ins = _conn.CreateCommand();
                        ins.Transaction = tx;
                        ins.CommandText = "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES ($tid, $gid);";
                        ins.Parameters.AddWithValue("$tid", id);
                        ins.Parameters.AddWithValue("$gid", gid);
                        ins.ExecuteNonQuery();
                    }
                }

                tx.Commit();
                return FetchAllActiveTasksRawInLock().FirstOrDefault(t => t.Id == id);
            }
        }

        public CompleteOutcome? CompleteTask(int id, TimeZoneInfo tz, DateTimeOffset? now = null)
        {
            lock (_lock)
            {
                var cur = FetchAllActiveTasksRawInLock().FirstOrDefault(t => t.Id == id);
                if (cur == null) return null;

                var instantNow = now ?? DateTimeOffset.UtcNow;
                var nowIso = TimeZoneHelper.FormatIso(instantNow);
                var prevDue = cur.DueAt;
                var prevPlan = cur.PlanAt;
                var prevStatus = cur.Status;
                var prevCompletedAt = cur.CompletedAt;

                int completionRowId;
                using var tx = _conn.BeginTransaction();

                using (var logIns = _conn.CreateCommand())
                {
                    logIns.Transaction = tx;
                    logIns.CommandText = @"
                        INSERT INTO completions (task_id, task_title, list_kind, completed_at, previous_due_at)
                        VALUES ($tid, $tt, $lk, $ca, $pd);
                        SELECT last_insert_rowid();";
                    logIns.Parameters.AddWithValue("$tid", id);
                    logIns.Parameters.AddWithValue("$tt", cur.Title);
                    logIns.Parameters.AddWithValue("$lk", (cur.List?.Kind ?? ListKind.None).ToWireValue());
                    logIns.Parameters.AddWithValue("$ca", nowIso);
                    logIns.Parameters.AddWithValue("$pd", (object?)prevDue ?? DBNull.Value);
                    completionRowId = Convert.ToInt32(logIns.ExecuteScalar(), CultureInfo.InvariantCulture);
                }

                if (cur.Recur != null && (cur.DueAt ?? cur.PlanAt) is string seedIso)
                {
                    int computedStreak = (cur.Recur.Freq == Freq.Daily && cur.Recur.Interval == 1)
                        ? ComputeConsecutiveDailyStreakInTx(tx, id, TimeZoneHelper.TodayKey(tz, instantNow), tz)
                        : (cur.Streak ?? 0);

                    var nextDue = RecurrenceEngine.NextOccurrence(cur.Recur, seedIso, tz, nowIso);
                    if (nextDue != null)
                    {
                        string? nextPlan = cur.PlanAt != null ? nextDue : null;
                        string? nextReminder = cur.ReminderAt;
                        if (!string.IsNullOrEmpty(cur.ReminderAt) &&
                            TimeZoneHelper.ParseIso(cur.ReminderAt, tz) is DateTimeOffset oldRemDate &&
                            TimeZoneHelper.ParseIso(seedIso, tz) is DateTimeOffset oldSeedDate &&
                            TimeZoneHelper.ParseIso(nextDue, tz) is DateTimeOffset nextSeedDate)
                        {
                            var delta = nextSeedDate - oldSeedDate;
                            nextReminder = TimeZoneHelper.FormatIso(oldRemDate + delta);
                        }

                        using var upd = _conn.CreateCommand();
                        upd.Transaction = tx;
                        upd.CommandText = "UPDATE tasks SET due_at = $d, plan_at = $p, reminder_at = $r, streak = $s, updated_at = $u WHERE id = $id;";
                        upd.Parameters.AddWithValue("$d", nextDue);
                        upd.Parameters.AddWithValue("$p", (object?)nextPlan ?? DBNull.Value);
                        upd.Parameters.AddWithValue("$r", (object?)nextReminder ?? DBNull.Value);
                        upd.Parameters.AddWithValue("$s", computedStreak);
                        upd.Parameters.AddWithValue("$u", nowIso);
                        upd.Parameters.AddWithValue("$id", id);
                        upd.ExecuteNonQuery();
                    }
                    else
                    {
                        using var upd = _conn.CreateCommand();
                        upd.Transaction = tx;
                        upd.CommandText = "UPDATE tasks SET status = 'done', completed_at = $ca, streak = $s, updated_at = $u WHERE id = $id;";
                        upd.Parameters.AddWithValue("$ca", nowIso);
                        upd.Parameters.AddWithValue("$s", computedStreak);
                        upd.Parameters.AddWithValue("$u", nowIso);
                        upd.Parameters.AddWithValue("$id", id);
                        upd.ExecuteNonQuery();
                    }
                }
                else
                {
                    using var upd = _conn.CreateCommand();
                    upd.Transaction = tx;
                    upd.CommandText = @"
                        UPDATE tasks
                        SET status = 'done', completed_at = $ca, updated_at = $u
                        WHERE id = $id OR (parent_id = $id AND deleted_at IS NULL AND status = 'pending');";
                    upd.Parameters.AddWithValue("$ca", nowIso);
                    upd.Parameters.AddWithValue("$u", nowIso);
                    upd.Parameters.AddWithValue("$id", id);
                    upd.ExecuteNonQuery();
                }

                tx.Commit();

                var allAfter = FetchAllActiveTasksRawInLock();
                var updated = allAfter.FirstOrDefault(t => t.Id == id) ?? cur;
                bool allSubsCleared = false;
                if (cur.ParentId is int pid && allAfter.FirstOrDefault(t => t.Id == pid) is TaskItem parent)
                {
                    allSubsCleared = parent.Subtasks.Total > 0 && parent.Subtasks.Done == parent.Subtasks.Total;
                }

                return new CompleteOutcome(updated, prevDue, prevPlan, prevStatus, prevCompletedAt, completionRowId, allSubsCleared);
            }
        }

        public TaskItem? UncompleteTask(
            int id,
            string? restoreDueAt = null,
            int? completionRowId = null,
            TimeZoneInfo? tz = null)
        {
            lock (_lock)
            {
                var zone = tz ?? TimeZoneInfo.Local;
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                int resolvedTaskId = id;
                int? explicitLogId = completionRowId;

                if (id <= -900_000 && !explicitLogId.HasValue)
                    explicitLogId = -900_000 - id;

                using var tx = _conn.BeginTransaction();
                string? logPrevDue = null;

                if (explicitLogId.HasValue)
                {
                    using (var q = _conn.CreateCommand())
                    {
                        q.Transaction = tx;
                        q.CommandText = "SELECT task_id, previous_due_at FROM completions WHERE id = $cid LIMIT 1;";
                        q.Parameters.AddWithValue("$cid", explicitLogId.Value);
                        using var r = q.ExecuteReader();
                        if (r.Read())
                        {
                            if (resolvedTaskId <= -900_000) resolvedTaskId = r.GetInt32(0);
                            if (!r.IsDBNull(1)) logPrevDue = r.GetString(1);
                        }
                    }
                    using (var del = _conn.CreateCommand())
                    {
                        del.Transaction = tx;
                        del.CommandText = "DELETE FROM completions WHERE id = $cid;";
                        del.Parameters.AddWithValue("$cid", explicitLogId.Value);
                        del.ExecuteNonQuery();
                    }
                }
                else
                {
                    int? foundLogId = null;
                    using (var latestQ = _conn.CreateCommand())
                    {
                        latestQ.Transaction = tx;
                        latestQ.CommandText = "SELECT id, previous_due_at FROM completions WHERE task_id = $tid ORDER BY id DESC LIMIT 1;";
                        latestQ.Parameters.AddWithValue("$tid", resolvedTaskId);
                        using var r = latestQ.ExecuteReader();
                        if (r.Read())
                        {
                            foundLogId = r.GetInt32(0);
                            if (!r.IsDBNull(1)) logPrevDue = r.GetString(1);
                        }
                    }
                    if (foundLogId.HasValue)
                    {
                        using var del = _conn.CreateCommand();
                        del.Transaction = tx;
                        del.CommandText = "DELETE FROM completions WHERE id = $cid;";
                        del.Parameters.AddWithValue("$cid", foundLogId.Value);
                        del.ExecuteNonQuery();
                    }
                }

                string? parentCompletedStamp = null;
                bool hasPlanAt = false;
                bool isRecurring = false;
                using (var tq = _conn.CreateCommand())
                {
                    tq.Transaction = tx;
                    tq.CommandText = "SELECT completed_at, plan_at, recur_json FROM tasks WHERE id = $tid LIMIT 1;";
                    tq.Parameters.AddWithValue("$tid", resolvedTaskId);
                    using var r = tq.ExecuteReader();
                    if (r.Read())
                    {
                        if (!r.IsDBNull(0)) parentCompletedStamp = r.GetString(0);
                        hasPlanAt = !r.IsDBNull(1);
                        isRecurring = !r.IsDBNull(2);
                    }
                }

                var targetRestoreDue = restoreDueAt ?? (isRecurring ? logPrevDue : null);
                int nextStreak = isRecurring
                    ? ComputeConsecutiveDailyStreakInTx(tx, resolvedTaskId, TimeZoneHelper.TodayKey(zone), zone)
                    : 0;

                if (!string.IsNullOrEmpty(targetRestoreDue))
                {
                    var nextPlan = hasPlanAt ? targetRestoreDue : null;
                    using var stmt = _conn.CreateCommand();
                    stmt.Transaction = tx;
                    stmt.CommandText = @"
                        UPDATE tasks
                        SET status = 'pending', completed_at = NULL, due_at = $due,
                            plan_at = COALESCE($plan, plan_at), streak = $s, updated_at = $u
                        WHERE id = $id;";
                    stmt.Parameters.AddWithValue("$due", targetRestoreDue);
                    stmt.Parameters.AddWithValue("$plan", (object?)nextPlan ?? DBNull.Value);
                    stmt.Parameters.AddWithValue("$s", nextStreak);
                    stmt.Parameters.AddWithValue("$u", nowIso);
                    stmt.Parameters.AddWithValue("$id", resolvedTaskId);
                    stmt.ExecuteNonQuery();
                }
                else
                {
                    using (var stmt = _conn.CreateCommand())
                    {
                        stmt.Transaction = tx;
                        stmt.CommandText = "UPDATE tasks SET status = 'pending', completed_at = NULL, updated_at = $u WHERE id = $id;";
                        stmt.Parameters.AddWithValue("$u", nowIso);
                        stmt.Parameters.AddWithValue("$id", resolvedTaskId);
                        stmt.ExecuteNonQuery();
                    }

                    if (!string.IsNullOrEmpty(parentCompletedStamp))
                    {
                        using (var subCompDel = _conn.CreateCommand())
                        {
                            subCompDel.Transaction = tx;
                            subCompDel.CommandText = @"
                                DELETE FROM completions
                                WHERE completed_at = $st AND task_id IN (SELECT id FROM tasks WHERE parent_id = $pid AND deleted_at IS NULL);";
                            subCompDel.Parameters.AddWithValue("$st", parentCompletedStamp);
                            subCompDel.Parameters.AddWithValue("$pid", resolvedTaskId);
                            subCompDel.ExecuteNonQuery();
                        }

                        using (var subUpd = _conn.CreateCommand())
                        {
                            subUpd.Transaction = tx;
                            subUpd.CommandText = @"
                                UPDATE tasks
                                SET status = 'pending', completed_at = NULL, updated_at = $u
                                WHERE parent_id = $pid AND deleted_at IS NULL AND completed_at = $st;";
                            subUpd.Parameters.AddWithValue("$u", nowIso);
                            subUpd.Parameters.AddWithValue("$pid", resolvedTaskId);
                            subUpd.Parameters.AddWithValue("$st", parentCompletedStamp);
                            subUpd.ExecuteNonQuery();
                        }
                    }
                }

                tx.Commit();
                return FetchAllActiveTasksRawInLock().FirstOrDefault(t => t.Id == resolvedTaskId);
            }
        }

        public string SoftDeleteTask(int id)
        {
            lock (_lock)
            {
                var stamp = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                if (id <= -900_000)
                {
                    int logId = -900_000 - id;
                    using var del = _conn.CreateCommand();
                    del.CommandText = "DELETE FROM completions WHERE id = $cid;";
                    del.Parameters.AddWithValue("$cid", logId);
                    del.ExecuteNonQuery();
                    return stamp;
                }

                using var tx = _conn.BeginTransaction();
                using (var cmd = _conn.CreateCommand())
                {
                    cmd.Transaction = tx;
                    cmd.CommandText = "UPDATE tasks SET deleted_at = $st, updated_at = $st WHERE (id = $id OR parent_id = $id) AND deleted_at IS NULL;";
                    cmd.Parameters.AddWithValue("$st", stamp);
                    cmd.Parameters.AddWithValue("$id", id);
                    cmd.ExecuteNonQuery();
                }
                using (var detach = _conn.CreateCommand())
                {
                    detach.Transaction = tx;
                    detach.CommandText = "UPDATE tasks SET prev_id = NULL, updated_at = $st WHERE prev_id = $id AND deleted_at IS NULL;";
                    detach.Parameters.AddWithValue("$st", stamp);
                    detach.Parameters.AddWithValue("$id", id);
                    detach.ExecuteNonQuery();
                }
                tx.Commit();
                return stamp;
            }
        }

        public void RestoreSoftDeletedTask(int id, string deletedStamp)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();

                int? oldPrev = null;
                int? curList = null;
                using (var q = _conn.CreateCommand())
                {
                    q.Transaction = tx;
                    q.CommandText = "SELECT prev_id, list_id FROM tasks WHERE id = $id LIMIT 1;";
                    q.Parameters.AddWithValue("$id", id);
                    using var r = q.ExecuteReader();
                    if (r.Read())
                    {
                        oldPrev = r.IsDBNull(0) ? null : r.GetInt32(0);
                        curList = r.IsDBNull(1) ? null : r.GetInt32(1);
                    }
                }

                if (oldPrev is int pId)
                {
                    bool clearPrev = false;
                    using (var pChk = _conn.CreateCommand())
                    {
                        pChk.Transaction = tx;
                        pChk.CommandText = "SELECT list_id FROM tasks WHERE id = $pid AND deleted_at IS NULL AND parent_id IS NULL LIMIT 1;";
                        pChk.Parameters.AddWithValue("$pid", pId);
                        using var pr = pChk.ExecuteReader();
                        if (pr.Read())
                        {
                            int? pList = pr.IsDBNull(0) ? null : pr.GetInt32(0);
                            if (pList != curList) clearPrev = true;
                        }
                        else
                        {
                            clearPrev = true;
                        }
                    }
                    if (!clearPrev)
                    {
                        using var dup = _conn.CreateCommand();
                        dup.Transaction = tx;
                        dup.CommandText = "SELECT 1 FROM tasks WHERE prev_id = $pid AND id != $id AND deleted_at IS NULL LIMIT 1;";
                        dup.Parameters.AddWithValue("$pid", pId);
                        dup.Parameters.AddWithValue("$id", id);
                        if (dup.ExecuteScalar() != null) clearPrev = true;
                    }
                    if (clearPrev)
                    {
                        using var clr = _conn.CreateCommand();
                        clr.Transaction = tx;
                        clr.CommandText = "UPDATE tasks SET prev_id = NULL WHERE id = $id;";
                        clr.Parameters.AddWithValue("$id", id);
                        clr.ExecuteNonQuery();
                    }
                }

                using (var cmd = _conn.CreateCommand())
                {
                    cmd.Transaction = tx;
                    cmd.CommandText = "UPDATE tasks SET deleted_at = NULL, updated_at = $u WHERE id = $id OR (parent_id = $id AND deleted_at = $st);";
                    cmd.Parameters.AddWithValue("$u", nowIso);
                    cmd.Parameters.AddWithValue("$id", id);
                    cmd.Parameters.AddWithValue("$st", deletedStamp);
                    cmd.ExecuteNonQuery();
                }
                tx.Commit();
            }
        }

        // MARK: - Outbox 离线队列、主键晋升与永久错误隔离池

        public void EnqueueMutation(MutationItem item)
        {
            lock (_lock)
            {
                var targetJson = item.TargetId.HasValue ? JsonSerializer.Serialize(item.TargetId.Value) : null;
                var payloadJson = item.Payload?.ToJsonString();
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT OR REPLACE INTO outbox_mutations
                    (mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error)
                    VALUES ($mid, $op, $tid, $tref, $pay, $ca, NULL, 0);";
                cmd.Parameters.AddWithValue("$mid", item.MutationId);
                cmd.Parameters.AddWithValue("$op", item.Op.ToWireValue());
                cmd.Parameters.AddWithValue("$tid", (object?)item.TempId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$tref", (object?)targetJson ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$pay", (object?)payloadJson ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$ca", item.CreatedAt);
                cmd.ExecuteNonQuery();
            }
        }

        public bool CancelQueuedDeleteIfPresent(TargetRef target)
        {
            lock (_lock)
            {
                var rows = LoadOutboxInLock(includePermanentErrors: true);
                var hitSeqs = rows.Where(r => r.Item.Op == MutationOp.TaskDelete && r.Item.TargetId == target).Select(r => r.Seq).ToList();
                if (hitSeqs.Count == 0) return false;

                using var tx = _conn.BeginTransaction();
                foreach (int seq in hitSeqs)
                {
                    using var del = _conn.CreateCommand();
                    del.Transaction = tx;
                    del.CommandText = "DELETE FROM outbox_mutations WHERE seq = $seq;";
                    del.Parameters.AddWithValue("$seq", seq);
                    del.ExecuteNonQuery();
                }
                tx.Commit();
                return true;
            }
        }

        public List<StoredOutboxRow> LoadOutbox(bool includePermanentErrors = false)
        {
            lock (_lock) return LoadOutboxInLock(includePermanentErrors);
        }

        public List<StoredOutboxRow> LoadPermanentErrorOutbox()
            => LoadOutbox(includePermanentErrors: true).Where(r => r.IsPermanentError).ToList();

        public void RetryPermanentErrorsInInbox()
        {
            lock (_lock)
            {
                var failed = LoadOutboxInLock(includePermanentErrors: true).Where(r => r.IsPermanentError).ToList();
                if (failed.Count == 0) return;

                using var tx = _conn.BeginTransaction();
                foreach (var row in failed)
                {
                    var newMutId = Guid.NewGuid().ToString("D").ToLowerInvariant();
                    var payload = row.Item.Payload != null
                        ? (JsonNode.Parse(row.Item.Payload.ToJsonString())?.AsObject() ?? new JsonObject())
                        : null;
                    if (row.Item.Op == MutationOp.TaskCreate && payload != null)
                    {
                        payload.Remove("list_id");
                        payload.Remove("parent_id");
                        payload.Remove("prev_id");
                        payload["bucket"] = "active";
                        if (!string.IsNullOrEmpty(row.Item.TempId))
                        {
                            using var rst = _conn.CreateCommand();
                            rst.Transaction = tx;
                            rst.CommandText = @"
                                UPDATE tasks
                                SET list_id = NULL, parent_id = NULL, prev_id = NULL, bucket = 'active'
                                WHERE client_temp_id = $tmp;";
                            rst.Parameters.AddWithValue("$tmp", row.Item.TempId);
                            rst.ExecuteNonQuery();
                        }
                    }

                    using var upd = _conn.CreateCommand();
                    upd.Transaction = tx;
                    upd.CommandText = @"
                        UPDATE outbox_mutations
                        SET mutation_id = $mid, payload_json = $pay, last_error = NULL, is_permanent_error = 0
                        WHERE seq = $seq;";
                    upd.Parameters.AddWithValue("$mid", newMutId);
                    upd.Parameters.AddWithValue("$pay", (object?)payload?.ToJsonString() ?? DBNull.Value);
                    upd.Parameters.AddWithValue("$seq", row.Seq);
                    upd.ExecuteNonQuery();
                }
                tx.Commit();
            }
        }

        public void DiscardPermanentErrorOutbox()
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "DELETE FROM outbox_mutations WHERE is_permanent_error = 1;";
                cmd.ExecuteNonQuery();
            }
        }

        public Dictionary<int, int> CompleteOutboxPush(
            ISet<string> succeededMutationIds,
            IReadOnlyDictionary<string, int> idMap,
            IReadOnlyDictionary<string, (int Status, string Message)> failuresByMutationId)
        {
            lock (_lock)
            {
                var existing = LoadOutboxInLock(includePermanentErrors: true);
                var negToServerId = new Dictionary<int, int>();

                using var tx = _conn.BeginTransaction();
                foreach (var row in existing)
                {
                    if (succeededMutationIds.Contains(row.Item.MutationId))
                    {
                        using var del = _conn.CreateCommand();
                        del.Transaction = tx;
                        del.CommandText = "DELETE FROM outbox_mutations WHERE seq = $seq;";
                        del.Parameters.AddWithValue("$seq", row.Seq);
                        del.ExecuteNonQuery();
                    }
                    else
                    {
                        var rewritten = row.Item.Rewritten(idMap);
                        var tJson = rewritten.TargetId.HasValue ? JsonSerializer.Serialize(rewritten.TargetId.Value) : null;
                        var pJson = rewritten.Payload?.ToJsonString();
                        bool hasFail = failuresByMutationId.TryGetValue(row.Item.MutationId, out var failInfo);
                        bool isPerm = hasFail ? PermanentHttpStatuses.Contains(failInfo.Status) : row.IsPermanentError;
                        string? errMsg = hasFail ? failInfo.Message : row.LastError;

                        using var upd = _conn.CreateCommand();
                        upd.Transaction = tx;
                        upd.CommandText = @"
                            UPDATE outbox_mutations
                            SET target_ref_json = $tref, payload_json = $pay, last_error = $err, is_permanent_error = $perm
                            WHERE seq = $seq;";
                        upd.Parameters.AddWithValue("$tref", (object?)tJson ?? DBNull.Value);
                        upd.Parameters.AddWithValue("$pay", (object?)pJson ?? DBNull.Value);
                        upd.Parameters.AddWithValue("$err", (object?)errMsg ?? DBNull.Value);
                        upd.Parameters.AddWithValue("$perm", isPerm ? 1 : 0);
                        upd.Parameters.AddWithValue("$seq", row.Seq);
                        upd.ExecuteNonQuery();
                    }
                }

                // 安全晋升负数临时 ID -> 服务端正整数 ID（完整迁移 task_tags、子任务与 completions）
                foreach (var (tempId, serverId) in idMap)
                {
                    int? negId = null;
                    using (var find = _conn.CreateCommand())
                    {
                        find.Transaction = tx;
                        find.CommandText = "SELECT id FROM tasks WHERE client_temp_id = $ct LIMIT 1;";
                        find.Parameters.AddWithValue("$ct", tempId);
                        if (find.ExecuteScalar() is long l && l < 0)
                            negId = (int)l;
                    }
                    if (!negId.HasValue) continue;

                    int oldNeg = negId.Value;
                    negToServerId[oldNeg] = serverId;

                    var savedTagIds = new List<int>();
                    using (var tagSel = _conn.CreateCommand())
                    {
                        tagSel.Transaction = tx;
                        tagSel.CommandText = "SELECT tag_id FROM task_tags WHERE task_id = $tid;";
                        tagSel.Parameters.AddWithValue("$tid", oldNeg);
                        using var r = tagSel.ExecuteReader();
                        while (r.Read()) savedTagIds.Add(r.GetInt32(0));
                    }
                    using (var tagDel = _conn.CreateCommand())
                    {
                        tagDel.Transaction = tx;
                        tagDel.CommandText = "DELETE FROM task_tags WHERE task_id = $tid;";
                        tagDel.Parameters.AddWithValue("$tid", oldNeg);
                        tagDel.ExecuteNonQuery();
                    }

                    var childIds = new List<int>();
                    using (var chSel = _conn.CreateCommand())
                    {
                        chSel.Transaction = tx;
                        chSel.CommandText = "SELECT id FROM tasks WHERE parent_id = $pid;";
                        chSel.Parameters.AddWithValue("$pid", oldNeg);
                        using var r = chSel.ExecuteReader();
                        while (r.Read()) childIds.Add(r.GetInt32(0));
                    }
                    if (childIds.Count > 0)
                    {
                        using var detach = _conn.CreateCommand();
                        detach.Transaction = tx;
                        detach.CommandText = "UPDATE tasks SET parent_id = NULL WHERE parent_id = $pid;";
                        detach.Parameters.AddWithValue("$pid", oldNeg);
                        detach.ExecuteNonQuery();
                    }

                    using (var delDup = _conn.CreateCommand())
                    {
                        delDup.Transaction = tx;
                        delDup.CommandText = "DELETE FROM tasks WHERE id = $sid;";
                        delDup.Parameters.AddWithValue("$sid", serverId);
                        delDup.ExecuteNonQuery();
                    }

                    using (var promote = _conn.CreateCommand())
                    {
                        promote.Transaction = tx;
                        promote.CommandText = "UPDATE tasks SET id = $sid, client_temp_id = NULL WHERE id = $nid;";
                        promote.Parameters.AddWithValue("$sid", serverId);
                        promote.Parameters.AddWithValue("$nid", oldNeg);
                        promote.ExecuteNonQuery();
                    }

                    foreach (int gid in savedTagIds)
                    {
                        using var rb = _conn.CreateCommand();
                        rb.Transaction = tx;
                        rb.CommandText = "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES ($sid, $gid);";
                        rb.Parameters.AddWithValue("$sid", serverId);
                        rb.Parameters.AddWithValue("$gid", gid);
                        rb.ExecuteNonQuery();
                    }

                    foreach (int cid in childIds)
                    {
                        int actualChild = negToServerId.TryGetValue(cid, out var mappedChild) ? mappedChild : cid;
                        using var ra = _conn.CreateCommand();
                        ra.Transaction = tx;
                        ra.CommandText = "UPDATE tasks SET parent_id = $sid WHERE id = $cid;";
                        ra.Parameters.AddWithValue("$sid", serverId);
                        ra.Parameters.AddWithValue("$cid", actualChild);
                        ra.ExecuteNonQuery();
                    }

                    using (var updComp = _conn.CreateCommand())
                    {
                        updComp.Transaction = tx;
                        updComp.CommandText = "UPDATE completions SET task_id = $sid WHERE task_id = $nid;";
                        updComp.Parameters.AddWithValue("$sid", serverId);
                        updComp.Parameters.AddWithValue("$nid", oldNeg);
                        updComp.ExecuteNonQuery();
                    }

                    using (var updPrev = _conn.CreateCommand())
                    {
                        updPrev.Transaction = tx;
                        updPrev.CommandText = "UPDATE tasks SET prev_id = $sid WHERE prev_id = $nid;";
                        updPrev.Parameters.AddWithValue("$sid", serverId);
                        updPrev.Parameters.AddWithValue("$nid", oldNeg);
                        updPrev.ExecuteNonQuery();
                    }

                    using (var updRem = _conn.CreateCommand())
                    {
                        updRem.Transaction = tx;
                        updRem.CommandText = "UPDATE OR IGNORE reminder_deliveries SET task_id = $sid WHERE task_id = $nid;";
                        updRem.Parameters.AddWithValue("$sid", serverId);
                        updRem.Parameters.AddWithValue("$nid", oldNeg);
                        updRem.ExecuteNonQuery();
                    }

                    using (var cleanRem = _conn.CreateCommand())
                    {
                        cleanRem.Transaction = tx;
                        cleanRem.CommandText = "DELETE FROM reminder_deliveries WHERE task_id = $nid;";
                        cleanRem.Parameters.AddWithValue("$nid", oldNeg);
                        cleanRem.ExecuteNonQuery();
                    }
                }

                tx.Commit();
                return negToServerId;
            }
        }

        public void ReplaceRemoteBaseline(
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            IReadOnlyList<TaskItem> tasks,
            IReadOnlyList<CompletionLogItem>? todayRecurringCompletions = null,
            IReadOnlyList<RemoteCalendarSubscription>? remoteCalendarSubscriptions = null)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();
                ExecNonQueryInTx(tx, "DELETE FROM task_tags WHERE task_id > 0;");
                ExecNonQueryInTx(tx, "DELETE FROM tasks WHERE id > 0;");
                ExecNonQueryInTx(tx, "DELETE FROM lists;");
                ExecNonQueryInTx(tx, "DELETE FROM tags;");

                foreach (var l in lists) UpsertListInTx(tx, l, nowIso);
                foreach (var g in tags) UpsertTagInTx(tx, g, nowIso);
                foreach (var t in tasks.OrderBy(x => x.ParentId ?? 0)) UpsertTaskInTx(tx, t, nowIso);

                if (todayRecurringCompletions != null)
                {
                    foreach (var log in todayRecurringCompletions)
                    {
                        using var chk = _conn.CreateCommand();
                        chk.Transaction = tx;
                        chk.CommandText = "SELECT 1 FROM completions WHERE task_id = $tid AND substr(completed_at, 1, 10) = substr($ca, 1, 10) LIMIT 1;";
                        chk.Parameters.AddWithValue("$tid", log.TaskId);
                        chk.Parameters.AddWithValue("$ca", log.CompletedAt);
                        if (chk.ExecuteScalar() == null)
                        {
                            using var ins = _conn.CreateCommand();
                            ins.Transaction = tx;
                            ins.CommandText = "INSERT INTO completions (task_id, task_title, list_kind, completed_at, previous_due_at) VALUES ($tid, $tt, $lk, $ca, $pd);";
                            ins.Parameters.AddWithValue("$tid", log.TaskId);
                            ins.Parameters.AddWithValue("$tt", log.TaskTitle);
                            ins.Parameters.AddWithValue("$lk", log.ListKind.ToWireValue());
                            ins.Parameters.AddWithValue("$ca", log.CompletedAt);
                            ins.Parameters.AddWithValue("$pd", (object?)log.PreviousDueAt ?? DBNull.Value);
                            ins.ExecuteNonQuery();
                        }
                    }
                }

                if (remoteCalendarSubscriptions != null)
                {
                    var remoteIds = remoteCalendarSubscriptions.Select(s => s.Id).ToHashSet();
                    if (remoteIds.Count == 0)
                    {
                        ExecNonQueryInTx(tx, "DELETE FROM calendar_subscriptions WHERE remote_id IS NOT NULL;");
                    }
                    else
                    {
                        string idCsv = string.Join(",", remoteIds);
                        ExecNonQueryInTx(tx, $"DELETE FROM calendar_subscriptions WHERE remote_id IS NOT NULL AND remote_id NOT IN ({idCsv});");
                    }
                    foreach (var rSub in remoteCalendarSubscriptions)
                        UpsertRemoteCalSubInTx(tx, rSub, nowIso);
                }
                tx.Commit();
            }
        }

        public void ApplyIncrementalDelta(SyncPullResponse pull)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();
                if (pull.Upserts.Lists != null)
                    foreach (var l in pull.Upserts.Lists) UpsertListInTx(tx, l, nowIso);
                if (pull.Upserts.Tags != null)
                    foreach (var g in pull.Upserts.Tags) UpsertTagInTx(tx, g, nowIso);
                if (pull.Upserts.Tasks != null)
                    foreach (var t in pull.Upserts.Tasks.OrderBy(x => x.ParentId ?? 0)) UpsertTaskInTx(tx, t, nowIso);
                if (pull.Upserts.CalSubs != null)
                    foreach (var cs in pull.Upserts.CalSubs) UpsertRemoteCalSubInTx(tx, cs, nowIso);

                foreach (var del in pull.Deletes)
                {
                    switch (del.Entity)
                    {
                        case "task":
                            ExecParamDelete(tx, "DELETE FROM tasks WHERE id = $id;", del.Id);
                            ExecParamDelete(tx, "DELETE FROM completions WHERE task_id = $id;", del.Id);
                            break;
                        case "list":
                            ExecParamDelete(tx, "DELETE FROM lists WHERE id = $id;", del.Id);
                            break;
                        case "tag":
                            ExecParamDelete(tx, "DELETE FROM tags WHERE id = $id;", del.Id);
                            break;
                        case "cal_sub":
                            ExecParamDelete(tx, "DELETE FROM calendar_subscriptions WHERE remote_id = $id;", del.Id);
                            break;
                    }
                }
                tx.Commit();
            }
        }

        // MARK: - 合并去重指纹记录

        public (bool Exists, int? RemoteId) MergedRemoteId(string fingerprint)
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT remote_entity_id FROM merged_fingerprints WHERE fingerprint = $fp LIMIT 1;";
                cmd.Parameters.AddWithValue("$fp", fingerprint);
                using var r = cmd.ExecuteReader();
                if (r.Read())
                    return (true, r.IsDBNull(0) ? null : r.GetInt32(0));
                return (false, null);
            }
        }

        public void MarkMergedFingerprints(IEnumerable<(string Fingerprint, int? RemoteEntityId)> records)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();
                foreach (var (fp, rid) in records)
                {
                    using var cmd = _conn.CreateCommand();
                    cmd.Transaction = tx;
                    cmd.CommandText = @"
                        INSERT INTO merged_fingerprints (fingerprint, merged_at, remote_entity_id)
                        VALUES ($fp, $ma, $rid)
                        ON CONFLICT(fingerprint) DO UPDATE SET remote_entity_id = COALESCE(excluded.remote_entity_id, merged_fingerprints.remote_entity_id);";
                    cmd.Parameters.AddWithValue("$fp", fp);
                    cmd.Parameters.AddWithValue("$ma", nowIso);
                    cmd.Parameters.AddWithValue("$rid", (object?)rid ?? DBNull.Value);
                    cmd.ExecuteNonQuery();
                }
                tx.Commit();
            }
        }

        // MARK: - 快照与服务端 `guoqian-backup-v1` 双向兼容导入导出

        public StandaloneBackupSnapshot ExportSnapshot(string timezone)
        {
            var tz = TimeZoneHelper.Resolve(timezone);
            var today = TimeZoneHelper.TodayKey(tz);
            var lists = FetchLists(today, tz);
            var tags = FetchTags();
            var countdowns = FetchCountdowns();
            var calSubs = FetchCalendarSubscriptions();
            var reviews = FetchAllDailyReviews();
            lock (_lock)
            {
                var deletedIds = FetchSoftDeletedTaskIdsInLock();
                return new StandaloneBackupSnapshot
                {
                    Version = 3,
                    ExportedAt = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow),
                    Timezone = timezone,
                    Lists = lists,
                    Tags = tags,
                    Tasks = FetchAllActiveTasksRawInLock(),
                    Completions = FetchActiveCompletionLogsInLock(deletedIds),
                    Countdowns = countdowns,
                    CalendarSubscriptions = calSubs,
                    DailyReviews = reviews
                };
            }
        }

        public void ImportSnapshot(StandaloneBackupSnapshot snapshot)
        {
            lock (_lock)
            {
                var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                using var tx = _conn.BeginTransaction();
                ExecNonQueryInTx(tx, "DELETE FROM task_tags;");
                ExecNonQueryInTx(tx, "DELETE FROM tasks;");
                ExecNonQueryInTx(tx, "DELETE FROM lists;");
                ExecNonQueryInTx(tx, "DELETE FROM tags;");
                ExecNonQueryInTx(tx, "DELETE FROM completions;");

                foreach (var l in snapshot.Lists) UpsertListInTx(tx, l, nowIso);
                foreach (var g in snapshot.Tags) UpsertTagInTx(tx, g, nowIso);
                foreach (var t in snapshot.Tasks.OrderBy(x => x.ParentId ?? 0)) UpsertTaskInTx(tx, t, nowIso);
                foreach (var c in snapshot.Completions)
                {
                    using var ins = _conn.CreateCommand();
                    ins.Transaction = tx;
                    ins.CommandText = "INSERT INTO completions (id, task_id, task_title, list_kind, completed_at, previous_due_at) VALUES ($id, $tid, $tt, $lk, $ca, $pd);";
                    ins.Parameters.AddWithValue("$id", c.Id > 0 ? c.Id : DBNull.Value);
                    ins.Parameters.AddWithValue("$tid", c.TaskId);
                    ins.Parameters.AddWithValue("$tt", c.TaskTitle);
                    ins.Parameters.AddWithValue("$lk", c.ListKind.ToWireValue());
                    ins.Parameters.AddWithValue("$ca", c.CompletedAt);
                    ins.Parameters.AddWithValue("$pd", (object?)c.PreviousDueAt ?? DBNull.Value);
                    ins.ExecuteNonQuery();
                }

                if (snapshot.Countdowns != null)
                {
                    ExecNonQueryInTx(tx, "DELETE FROM countdowns;");
                    foreach (var cd in snapshot.Countdowns)
                    {
                        using var ins = _conn.CreateCommand();
                        ins.Transaction = tx;
                        ins.CommandText = @"
                            INSERT INTO countdowns (id, title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, deleted_at, updated_at)
                            VALUES ($id, $t, $ymd, $rec, $fk, $pin, $n, $so, $del, $up);";
                        ins.Parameters.AddWithValue("$id", cd.Id > 0 ? cd.Id : DBNull.Value);
                        ins.Parameters.AddWithValue("$t", cd.Title);
                        ins.Parameters.AddWithValue("$ymd", cd.TargetYmd);
                        ins.Parameters.AddWithValue("$rec", cd.RecurrenceWire);
                        ins.Parameters.AddWithValue("$fk", cd.FruitKindWire);
                        ins.Parameters.AddWithValue("$pin", cd.IsPinned ? 1 : 0);
                        ins.Parameters.AddWithValue("$n", cd.Notes);
                        ins.Parameters.AddWithValue("$so", cd.SortOrder);
                        ins.Parameters.AddWithValue("$del", (object?)cd.DeletedAt ?? DBNull.Value);
                        ins.Parameters.AddWithValue("$up", string.IsNullOrEmpty(cd.UpdatedAt) ? nowIso : cd.UpdatedAt);
                        ins.ExecuteNonQuery();
                    }
                }

                if (snapshot.CalendarSubscriptions != null)
                {
                    ExecNonQueryInTx(tx, "DELETE FROM calendar_subscriptions;");
                    foreach (var sub in snapshot.CalendarSubscriptions)
                    {
                        using var ins = _conn.CreateCommand();
                        ins.Transaction = tx;
                        ins.CommandText = @"
                            INSERT INTO calendar_subscriptions (id, remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at)
                            VALUES ($id, $rid, $url, $name, $col, $raw, $lf, $le, $cr, $up);";
                        ins.Parameters.AddWithValue("$id", sub.Id > 0 ? sub.Id : DBNull.Value);
                        ins.Parameters.AddWithValue("$rid", (object?)sub.RemoteId ?? DBNull.Value);
                        ins.Parameters.AddWithValue("$url", sub.Url);
                        ins.Parameters.AddWithValue("$name", sub.Name);
                        ins.Parameters.AddWithValue("$col", sub.Color);
                        ins.Parameters.AddWithValue("$raw", (object?)sub.RawIcsCache ?? DBNull.Value);
                        ins.Parameters.AddWithValue("$lf", (object?)sub.LastFetchedAt ?? DBNull.Value);
                        ins.Parameters.AddWithValue("$le", (object?)sub.LastError ?? DBNull.Value);
                        ins.Parameters.AddWithValue("$cr", string.IsNullOrEmpty(sub.CreatedAt) ? nowIso : sub.CreatedAt);
                        ins.Parameters.AddWithValue("$up", nowIso);
                        ins.ExecuteNonQuery();
                    }
                }

                if (snapshot.DailyReviews != null)
                {
                    ExecNonQueryInTx(tx, "DELETE FROM daily_reviews;");
                    foreach (var rv in snapshot.DailyReviews)
                    {
                        using var ins = _conn.CreateCommand();
                        ins.Transaction = tx;
                        ins.CommandText = @"
                            INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at)
                            VALUES ($ymd, $txt, $cc, $fm, $dc, $up);";
                        ins.Parameters.AddWithValue("$ymd", rv.DayYmd);
                        ins.Parameters.AddWithValue("$txt", rv.ReflectionText);
                        ins.Parameters.AddWithValue("$cc", rv.CompletedCount);
                        ins.Parameters.AddWithValue("$fm", rv.FocusMinutes);
                        ins.Parameters.AddWithValue("$dc", rv.DeferredCount);
                        ins.Parameters.AddWithValue("$up", string.IsNullOrEmpty(rv.UpdatedAt) ? nowIso : rv.UpdatedAt);
                        ins.ExecuteNonQuery();
                    }
                }
                tx.Commit();
            }
            EnsureDefaultFruitLists();
        }

        public (int TaskCount, int CompletionCount) ImportFlexibleJsonData(string jsonText)
        {
            using var doc = JsonDocument.Parse(jsonText);
            if (doc.RootElement.TryGetProperty("tasks", out _) && doc.RootElement.TryGetProperty("lists", out _))
            {
                var snap = JsonSerializer.Deserialize<StandaloneBackupSnapshot>(jsonText)
                           ?? throw new InvalidDataException("无效的果签桌面端备份文件");
                ImportSnapshot(snap);
                return (snap.Tasks.Count, snap.Completions.Count);
            }

            if (doc.RootElement.TryGetProperty("data", out var dataEl))
            {
                var lists = dataEl.TryGetProperty("lists", out var lEl)
                    ? (JsonSerializer.Deserialize<List<TaskList>>(lEl.GetRawText()) ?? new List<TaskList>())
                    : new List<TaskList>();
                var tags = dataEl.TryGetProperty("tags", out var gEl)
                    ? (JsonSerializer.Deserialize<List<TaskTag>>(gEl.GetRawText()) ?? new List<TaskTag>())
                    : new List<TaskTag>();
                var rawTasks = dataEl.TryGetProperty("tasks", out var tEl)
                    ? (JsonSerializer.Deserialize<List<TaskItem>>(tEl.GetRawText()) ?? new List<TaskItem>())
                    : new List<TaskItem>();

                var tagById = tags.ToDictionary(g => g.Id, g => g);
                var listById = lists.ToDictionary(l => l.Id, l => l);
                var tagsByTask = new Dictionary<int, List<TaskTag>>();

                if (dataEl.TryGetProperty("task_tags", out var ttEl) && ttEl.ValueKind == JsonValueKind.Array)
                {
                    foreach (var row in ttEl.EnumerateArray())
                    {
                        int tid = row.GetProperty("task_id").GetInt32();
                        int gid = row.GetProperty("tag_id").GetInt32();
                        if (tagById.TryGetValue(gid, out var tag))
                        {
                            if (!tagsByTask.TryGetValue(tid, out var arr))
                            {
                                arr = new List<TaskTag>();
                                tagsByTask[tid] = arr;
                            }
                            arr.Add(tag);
                        }
                    }
                }

                var activeTasks = rawTasks.Where(t => t.DeletedAt == null).Select(t =>
                {
                    if (t.List == null && t.ListId.HasValue && listById.TryGetValue(t.ListId.Value, out var lst))
                        t.List = lst;
                    if (t.Tags.Count == 0 && tagsByTask.TryGetValue(t.Id, out var bound))
                        t.Tags = bound;
                    return t;
                }).ToList();

                var taskById = activeTasks.ToDictionary(t => t.Id, t => t);
                var completions = new List<CompletionLogItem>();
                if (dataEl.TryGetProperty("completions", out var cEl) && cEl.ValueKind == JsonValueKind.Array)
                {
                    int idx = 1;
                    foreach (var row in cEl.EnumerateArray())
                    {
                        int cid = row.TryGetProperty("id", out var idEl) && idEl.ValueKind == JsonValueKind.Number ? idEl.GetInt32() : idx++;
                        int tid = row.GetProperty("task_id").GetInt32();
                        string cAt = row.GetProperty("completed_at").GetString() ?? "";
                        string? dueAt = row.TryGetProperty("due_at", out var dEl) && dEl.ValueKind == JsonValueKind.String ? dEl.GetString() : null;
                        taskById.TryGetValue(tid, out var matchedTask);
                        completions.Add(new CompletionLogItem
                        {
                            Id = cid,
                            TaskId = tid,
                            TaskTitle = matchedTask?.Title ?? "已完成任务",
                            ListKind = matchedTask?.List?.Kind ?? ListKind.None,
                            CompletedAt = cAt,
                            PreviousDueAt = dueAt
                        });
                    }
                }

                var unified = new StandaloneBackupSnapshot
                {
                    Version = 1,
                    ExportedAt = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow),
                    Timezone = TimeZoneInfo.Local.Id,
                    Lists = lists,
                    Tags = tags,
                    Tasks = activeTasks,
                    Completions = completions
                };
                ImportSnapshot(unified);
                return (activeTasks.Count, completions.Count);
            }

            throw new InvalidDataException("无法识别的 JSON 备份格式（支持桌面端快照与服务端 guoqian-backup-v1）");
        }

        // MARK: - 内部辅助方法

        private void ExecNonQuery(string sql)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = sql;
            cmd.ExecuteNonQuery();
        }

        private void ExecNonQueryInTx(SqliteTransaction tx, string sql)
        {
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = sql;
            cmd.ExecuteNonQuery();
        }

        private void ExecParamDelete(SqliteTransaction tx, string sql, int id)
        {
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = sql;
            cmd.Parameters.AddWithValue("$id", id);
            cmd.ExecuteNonQuery();
        }

        private TaskTag EnsureTagInTx(SqliteTransaction tx, string name, string? color = null)
        {
            var trimmed = name.Trim();
            using (var sel = _conn.CreateCommand())
            {
                sel.Transaction = tx;
                sel.CommandText = "SELECT id, name, color FROM tags WHERE name = $n LIMIT 1;";
                sel.Parameters.AddWithValue("$n", trimmed);
                using var r = sel.ExecuteReader();
                if (r.Read())
                    return new TaskTag { Id = r.GetInt32(0), Name = r.GetString(1), Color = r.GetString(2) };
            }

            int cnt;
            using (var cntCmd = _conn.CreateCommand())
            {
                cntCmd.Transaction = tx;
                cntCmd.CommandText = "SELECT COUNT(*) FROM tags;";
                cnt = Convert.ToInt32(cntCmd.ExecuteScalar(), CultureInfo.InvariantCulture);
            }
            var chosen = color ?? TagPalette[cnt % TagPalette.Length];

            using var ins = _conn.CreateCommand();
            ins.Transaction = tx;
            ins.CommandText = "INSERT INTO tags (name, color, updated_at) VALUES ($n, $c, $u); SELECT last_insert_rowid();";
            ins.Parameters.AddWithValue("$n", trimmed);
            ins.Parameters.AddWithValue("$c", chosen);
            ins.Parameters.AddWithValue("$u", TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow));
            int newId = Convert.ToInt32(ins.ExecuteScalar(), CultureInfo.InvariantCulture);
            return new TaskTag { Id = newId, Name = trimmed, Color = chosen };
        }

        private int ComputeConsecutiveDailyStreakInTx(SqliteTransaction tx, int taskId, string todayYmd, TimeZoneInfo tz)
        {
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = "SELECT completed_at FROM completions WHERE task_id = $tid ORDER BY completed_at DESC;";
            cmd.Parameters.AddWithValue("$tid", taskId);
            var doneDays = new HashSet<string>();
            using (var r = cmd.ExecuteReader())
            {
                while (r.Read())
                {
                    if (TimeZoneHelper.Ymd(r.GetString(0), tz) is string ymd)
                        doneDays.Add(ymd);
                }
            }
            if (doneDays.Count == 0) return 0;
            var cursor = doneDays.Contains(todayYmd) ? todayYmd : TimeZoneHelper.ShiftYmd(todayYmd, -1);
            int streak = 0;
            while (doneDays.Contains(cursor))
            {
                streak++;
                cursor = TimeZoneHelper.ShiftYmd(cursor, -1);
            }
            return streak;
        }

        private HashSet<int> FetchSoftDeletedTaskIdsInLock()
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT id FROM tasks WHERE deleted_at IS NOT NULL;";
            using var r = cmd.ExecuteReader();
            var outSet = new HashSet<int>();
            while (r.Read()) outSet.Add(r.GetInt32(0));
            return outSet;
        }

        private List<TaskList> FetchAllListsSimpleInLock()
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT id, name, kind, color, sort_order FROM lists;";
            using var r = cmd.ExecuteReader();
            var list = new List<TaskList>();
            while (r.Read())
            {
                list.Add(new TaskList
                {
                    Id = r.GetInt32(0),
                    Name = r.GetString(1),
                    Kind = ListKindExtensions.ParseWire(r.GetString(2)),
                    Color = r.GetString(3),
                    SortOrder = r.GetInt32(4)
                });
            }
            return list;
        }

        private List<CompletionLogItem> FetchActiveCompletionLogsInLock(ISet<int> excludedTaskIds)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = "SELECT id, task_id, task_title, list_kind, completed_at, previous_due_at FROM completions ORDER BY id ASC;";
            using var r = cmd.ExecuteReader();
            var outList = new List<CompletionLogItem>();
            while (r.Read())
            {
                int tid = r.GetInt32(1);
                if (excludedTaskIds.Contains(tid)) continue;
                outList.Add(new CompletionLogItem
                {
                    Id = r.GetInt32(0),
                    TaskId = tid,
                    TaskTitle = r.GetString(2),
                    ListKind = ListKindExtensions.ParseWire(r.GetString(3)),
                    CompletedAt = r.GetString(4),
                    PreviousDueAt = r.IsDBNull(5) ? null : r.GetString(5)
                });
            }
            return outList;
        }

        private List<StoredOutboxRow> LoadOutboxInLock(bool includePermanentErrors)
        {
            using var cmd = _conn.CreateCommand();
            cmd.CommandText = includePermanentErrors
                ? "SELECT seq, mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error FROM outbox_mutations ORDER BY seq ASC;"
                : "SELECT seq, mutation_id, op, temp_id, target_ref_json, payload_json, created_at, last_error, is_permanent_error FROM outbox_mutations WHERE is_permanent_error = 0 ORDER BY seq ASC;";
            using var r = cmd.ExecuteReader();
            var rows = new List<StoredOutboxRow>();
            while (r.Read())
            {
                int seq = r.GetInt32(0);
                string mid = r.GetString(1);
                var op = MutationOpExtensions.ParseWire(r.GetString(2));
                if (!op.HasValue) continue;
                string? tempId = r.IsDBNull(3) ? null : r.GetString(3);
                TargetRef? targetRef = null;
                if (!r.IsDBNull(4))
                {
                    try { targetRef = JsonSerializer.Deserialize<TargetRef>(r.GetString(4)); } catch { }
                }
                JsonObject? payload = null;
                if (!r.IsDBNull(5))
                {
                    try { payload = JsonNode.Parse(r.GetString(5))?.AsObject(); } catch { }
                }
                double createdAt = r.GetDouble(6);
                string? lastError = r.IsDBNull(7) ? null : r.GetString(7);
                bool isPerm = r.GetInt32(8) != 0;

                rows.Add(new StoredOutboxRow(seq, new MutationItem
                {
                    MutationId = mid,
                    Op = op.Value,
                    TempId = tempId,
                    TargetId = targetRef,
                    Payload = payload,
                    CreatedAt = createdAt
                }, lastError, isPerm));
            }
            return rows;
        }

        private List<TaskItem> FetchAllActiveTasksRawInLock()
        {
            var listMap = FetchAllListsSimpleInLock().ToDictionary(l => l.Id, l => l);
            var tagsByTask = new Dictionary<int, List<TaskTag>>();

            using (var ttCmd = _conn.CreateCommand())
            {
                ttCmd.CommandText = "SELECT tt.task_id, g.id, g.name, g.color FROM task_tags tt JOIN tags g ON g.id = tt.tag_id ORDER BY g.name ASC;";
                using var tr = ttCmd.ExecuteReader();
                while (tr.Read())
                {
                    int tid = tr.GetInt32(0);
                    if (!tagsByTask.TryGetValue(tid, out var arr))
                    {
                        arr = new List<TaskTag>();
                        tagsByTask[tid] = arr;
                    }
                    arr.Add(new TaskTag { Id = tr.GetInt32(1), Name = tr.GetString(2), Color = tr.GetString(3) });
                }
            }

            var rawItems = new List<TaskItem>();
            var subTotal = new Dictionary<int, int>();
            var subDone = new Dictionary<int, int>();

            using (var stmt = _conn.CreateCommand())
            {
                stmt.CommandText = @"
                    SELECT id, client_temp_id, list_id, parent_id, prev_id, title, notes, priority,
                           due_at, plan_at, reminder_at, remind_offset_min, duration_min, bucket,
                           recur_json, status, completed_at, sort_order, streak
                    FROM tasks
                    WHERE deleted_at IS NULL
                    ORDER BY sort_order ASC, id ASC;";
                using var r = stmt.ExecuteReader();
                while (r.Read())
                {
                    int id = r.GetInt32(0);
                    int? listId = r.IsDBNull(2) ? null : r.GetInt32(2);
                    int? parentId = r.IsDBNull(3) ? null : r.GetInt32(3);
                    var status = string.Equals(r.GetString(15), "done", StringComparison.OrdinalIgnoreCase)
                        ? TaskStatus.Done
                        : TaskStatus.Pending;

                    if (parentId.HasValue)
                    {
                        subTotal[parentId.Value] = subTotal.GetValueOrDefault(parentId.Value) + 1;
                        if (status == TaskStatus.Done)
                            subDone[parentId.Value] = subDone.GetValueOrDefault(parentId.Value) + 1;
                    }

                    RecurRule? recur = null;
                    if (!r.IsDBNull(14))
                    {
                        try { recur = JsonSerializer.Deserialize<RecurRule>(r.GetString(14)); } catch { }
                    }

                    int streakVal = r.IsDBNull(18) ? 0 : r.GetInt32(18);
                    rawItems.Add(new TaskItem
                    {
                        Id = id,
                        ClientTempId = r.IsDBNull(1) ? null : r.GetString(1),
                        ListId = listId,
                        ParentId = parentId,
                        PrevId = r.IsDBNull(4) ? null : r.GetInt32(4),
                        Title = r.GetString(5),
                        Notes = r.GetString(6),
                        Priority = r.GetInt32(7),
                        DueAt = r.IsDBNull(8) ? null : r.GetString(8),
                        PlanAt = r.IsDBNull(9) ? null : r.GetString(9),
                        ReminderAt = r.IsDBNull(10) ? null : r.GetString(10),
                        RemindOffsetMin = r.IsDBNull(11) ? null : r.GetInt32(11),
                        DurationMin = r.IsDBNull(12) ? null : r.GetInt32(12),
                        Bucket = string.Equals(r.GetString(13), "someday", StringComparison.OrdinalIgnoreCase) ? TaskBucket.Someday : TaskBucket.Active,
                        Recur = recur,
                        Status = status,
                        CompletedAt = r.IsDBNull(16) ? null : r.GetString(16),
                        SortOrder = r.GetInt32(17),
                        List = listId.HasValue && listMap.TryGetValue(listId.Value, out var lst) ? lst.Clone() : null,
                        Tags = tagsByTask.TryGetValue(id, out var tgs) ? tgs : new List<TaskTag>(),
                        Streak = streakVal > 0 ? streakVal : null
                    });
                }
            }

            foreach (var item in rawItems)
            {
                if (subTotal.TryGetValue(item.Id, out int tot) && tot > 0)
                {
                    item.Subtasks = new SubtaskSummary { Done = subDone.GetValueOrDefault(item.Id), Total = tot };
                }
            }

            // 对齐 `server/src/task-chains.ts` 实时组装无环顶层延续链 `ChainInfo`
            var topById = new Dictionary<int, TaskItem>();
            var successorByPrevId = new Dictionary<int, int>();
            foreach (var item in rawItems)
            {
                if (item.ParentId.HasValue) continue;
                topById[item.Id] = item;
                if (item.PrevId is int pid && !successorByPrevId.ContainsKey(pid))
                    successorByPrevId[pid] = item.Id;
            }

            foreach (var item in rawItems)
            {
                if (item.ParentId.HasValue) continue;
                bool hasValidPrev = item.PrevId is int pid && topById.ContainsKey(pid);
                bool hasValidNext = successorByPrevId.ContainsKey(item.Id);
                if (!hasValidPrev && !hasValidNext) continue;

                var memberIds = CollectChainMemberIds(item.Id, topById, successorByPrevId);
                if (memberIds.Count >= 2)
                {
                    int pos0 = memberIds.IndexOf(item.Id);
                    if (pos0 >= 0)
                    {
                        item.Chain = new ChainInfo
                        {
                            Pos = pos0 + 1,
                            Total = memberIds.Count,
                            Lit = memberIds.Select(mid => topById.TryGetValue(mid, out var m) && m.Status == TaskStatus.Done).ToList()
                        };
                    }
                }
            }
            return rawItems;
        }

        private static List<int> CollectChainMemberIds(
            int rowId,
            IReadOnlyDictionary<int, TaskItem> topById,
            IReadOnlyDictionary<int, int> successorByPrevId)
        {
            if (!topById.TryGetValue(rowId, out var start))
                return new List<int> { rowId };

            var seen = new HashSet<int> { rowId };
            var backward = new List<int>();
            int? prev = start.PrevId;
            while (prev is int p && topById.TryGetValue(p, out var pItem) && seen.Add(p))
            {
                backward.Add(p);
                prev = pItem.PrevId;
            }
            backward.Reverse();
            var path = new List<int>(backward) { rowId };
            int cur = rowId;
            while (successorByPrevId.TryGetValue(cur, out int nextId) && topById.ContainsKey(nextId) && seen.Add(nextId))
            {
                path.Add(nextId);
                cur = nextId;
            }
            return path;
        }

        private void UpsertRemoteCalSubInTx(SqliteTransaction tx, RemoteCalendarSubscription remoteSub, string nowIso)
        {
            int? localId = null;
            string? oldUrl = null;
            using (var find = _conn.CreateCommand())
            {
                find.Transaction = tx;
                find.CommandText = "SELECT id, url FROM calendar_subscriptions WHERE remote_id = $rid OR (remote_id IS NULL AND url = $url) LIMIT 1;";
                find.Parameters.AddWithValue("$rid", remoteSub.Id);
                find.Parameters.AddWithValue("$url", remoteSub.Url);
                using var r = find.ExecuteReader();
                if (r.Read())
                {
                    localId = r.GetInt32(0);
                    oldUrl = r.IsDBNull(1) ? null : r.GetString(1);
                }
            }

            if (localId.HasValue)
            {
                bool urlChanged = oldUrl != null && !string.Equals(oldUrl, remoteSub.Url, StringComparison.Ordinal);
                using var upd = _conn.CreateCommand();
                upd.Transaction = tx;
                upd.CommandText = @"
                    UPDATE calendar_subscriptions
                    SET remote_id = $rid, url = $url, name = $name, color = $col,
                        raw_ics_cache = CASE WHEN $chg = 1 THEN NULL ELSE raw_ics_cache END,
                        last_fetched_at = COALESCE($lf, last_fetched_at),
                        last_error = $le, updated_at = $up
                    WHERE id = $lid;";
                upd.Parameters.AddWithValue("$rid", remoteSub.Id);
                upd.Parameters.AddWithValue("$url", remoteSub.Url);
                upd.Parameters.AddWithValue("$name", remoteSub.Name);
                upd.Parameters.AddWithValue("$col", string.IsNullOrEmpty(remoteSub.Color) ? "#C8362B" : remoteSub.Color);
                upd.Parameters.AddWithValue("$chg", urlChanged ? 1 : 0);
                upd.Parameters.AddWithValue("$lf", (object?)remoteSub.LastFetchedAt ?? DBNull.Value);
                upd.Parameters.AddWithValue("$le", (object?)remoteSub.LastError ?? DBNull.Value);
                upd.Parameters.AddWithValue("$up", nowIso);
                upd.Parameters.AddWithValue("$lid", localId.Value);
                upd.ExecuteNonQuery();
            }
            else
            {
                using var ins = _conn.CreateCommand();
                ins.Transaction = tx;
                ins.CommandText = @"
                    INSERT INTO calendar_subscriptions
                    (remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at)
                    VALUES ($rid, $url, $name, $col, NULL, $lf, $le, $cr, $up);";
                ins.Parameters.AddWithValue("$rid", remoteSub.Id);
                ins.Parameters.AddWithValue("$url", remoteSub.Url);
                ins.Parameters.AddWithValue("$name", remoteSub.Name);
                ins.Parameters.AddWithValue("$col", string.IsNullOrEmpty(remoteSub.Color) ? "#C8362B" : remoteSub.Color);
                ins.Parameters.AddWithValue("$lf", (object?)remoteSub.LastFetchedAt ?? DBNull.Value);
                ins.Parameters.AddWithValue("$le", (object?)remoteSub.LastError ?? DBNull.Value);
                ins.Parameters.AddWithValue("$cr", remoteSub.CreatedAt ?? nowIso);
                ins.Parameters.AddWithValue("$up", nowIso);
                ins.ExecuteNonQuery();
            }
        }

        private void UpsertListInTx(SqliteTransaction tx, TaskList list, string nowIso)
        {
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
                INSERT INTO lists (id, name, kind, color, sort_order, updated_at)
                VALUES ($id, $n, $k, $c, $s, $u)
                ON CONFLICT(id) DO UPDATE SET name=excluded.name, kind=excluded.kind, color=excluded.color, sort_order=excluded.sort_order, updated_at=excluded.updated_at;";
            cmd.Parameters.AddWithValue("$id", list.Id);
            cmd.Parameters.AddWithValue("$n", list.Name);
            cmd.Parameters.AddWithValue("$k", list.Kind.ToWireValue());
            cmd.Parameters.AddWithValue("$c", list.Color);
            cmd.Parameters.AddWithValue("$s", list.SortOrder);
            cmd.Parameters.AddWithValue("$u", nowIso);
            cmd.ExecuteNonQuery();
        }

        private void UpsertTagInTx(SqliteTransaction tx, TaskTag tag, string nowIso)
        {
            using var cmd = _conn.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = @"
                INSERT INTO tags (id, name, color, updated_at)
                VALUES ($id, $n, $c, $u)
                ON CONFLICT(id) DO UPDATE SET name=excluded.name, color=excluded.color, updated_at=excluded.updated_at;";
            cmd.Parameters.AddWithValue("$id", tag.Id);
            cmd.Parameters.AddWithValue("$n", tag.Name);
            cmd.Parameters.AddWithValue("$c", tag.Color);
            cmd.Parameters.AddWithValue("$u", nowIso);
            cmd.ExecuteNonQuery();
        }

        private void UpsertTaskInTx(SqliteTransaction tx, TaskItem task, string nowIso)
        {
            var recurJson = task.Recur != null ? JsonSerializer.Serialize(task.Recur) : null;
            using (var cmd = _conn.CreateCommand())
            {
                cmd.Transaction = tx;
                cmd.CommandText = @"
                    INSERT INTO tasks
                    (id, list_id, parent_id, prev_id, title, notes, priority, due_at, plan_at, reminder_at, remind_offset_min,
                     duration_min, bucket, recur_json, status, completed_at, sort_order, streak, deleted_at, updated_at)
                    VALUES ($id, $lid, $pid, $prid, $t, $n, $p, $due, $plan, $rem, $roff, $dur, $b, $rec, $st, $ca, $so, $sk, $del, $u)
                    ON CONFLICT(id) DO UPDATE SET
                        list_id=excluded.list_id, parent_id=excluded.parent_id, prev_id=excluded.prev_id, title=excluded.title,
                        notes=excluded.notes, priority=excluded.priority, due_at=excluded.due_at, plan_at=excluded.plan_at,
                        reminder_at=excluded.reminder_at, remind_offset_min=excluded.remind_offset_min, duration_min=excluded.duration_min,
                        bucket=excluded.bucket, recur_json=excluded.recur_json, status=excluded.status, completed_at=excluded.completed_at,
                        sort_order=excluded.sort_order, streak=excluded.streak, deleted_at=excluded.deleted_at, updated_at=excluded.updated_at;";
                cmd.Parameters.AddWithValue("$id", task.Id);
                cmd.Parameters.AddWithValue("$lid", (object?)task.ListId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$pid", (object?)task.ParentId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$prid", (object?)task.PrevId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$t", task.Title);
                cmd.Parameters.AddWithValue("$n", task.Notes);
                cmd.Parameters.AddWithValue("$p", task.Priority);
                cmd.Parameters.AddWithValue("$due", (object?)task.DueAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$plan", (object?)task.PlanAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$rem", (object?)task.ReminderAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$roff", (object?)task.RemindOffsetMin ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$dur", (object?)task.DurationMin ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$b", task.Bucket.ToString().ToLowerInvariant());
                cmd.Parameters.AddWithValue("$rec", (object?)recurJson ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$st", task.Status.ToString().ToLowerInvariant());
                cmd.Parameters.AddWithValue("$ca", (object?)task.CompletedAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$so", task.SortOrder);
                cmd.Parameters.AddWithValue("$sk", task.Streak ?? 0);
                cmd.Parameters.AddWithValue("$del", (object?)task.DeletedAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$u", nowIso);
                cmd.ExecuteNonQuery();
            }

            ExecParamDelete(tx, "DELETE FROM task_tags WHERE task_id = $id;", task.Id);
            foreach (var tag in task.Tags)
            {
                UpsertTagInTx(tx, tag, nowIso);
                using var bind = _conn.CreateCommand();
                bind.Transaction = tx;
                bind.CommandText = "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES ($tid, $gid);";
                bind.Parameters.AddWithValue("$tid", task.Id);
                bind.Parameters.AddWithValue("$gid", tag.Id);
                bind.ExecuteNonQuery();
            }
        }

        private static int CompareTasksForDisplay(TaskItem a, TaskItem b, string todayYmd, TimeZoneInfo tz)
        {
            if (a.Status != b.Status)
                return a.Status == TaskStatus.Pending ? -1 : 1;

            if (a.Status == TaskStatus.Done)
                return string.CompareOrdinal(b.CompletedAt ?? "", a.CompletedAt ?? "");

            bool aOver = TimeZoneHelper.Ymd(a.EffectiveIso, tz) is string ay && string.CompareOrdinal(ay, todayYmd) < 0;
            bool bOver = TimeZoneHelper.Ymd(b.EffectiveIso, tz) is string by && string.CompareOrdinal(by, todayYmd) < 0;
            if (aOver != bOver) return aOver ? -1 : 1;

            if (a.Priority != b.Priority) return b.Priority.CompareTo(a.Priority);

            if (a.EffectiveIso != null && b.EffectiveIso != null && a.EffectiveIso != b.EffectiveIso)
                return string.CompareOrdinal(a.EffectiveIso, b.EffectiveIso);
            if ((a.EffectiveIso != null) != (b.EffectiveIso != null))
                return a.EffectiveIso != null ? -1 : 1;

            if (a.SortOrder != b.SortOrder) return a.SortOrder.CompareTo(b.SortOrder);
            return a.Id.CompareTo(b.Id);
        }

        // MARK: - v2.2.0 Schema v3 扩展：吉日倒数签、外部 ICS 日历订阅、准点提醒去重与夕拾复盘

        public List<CountdownItem> FetchCountdowns()
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = @"
                    SELECT id, title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, deleted_at, updated_at
                    FROM countdowns
                    WHERE deleted_at IS NULL
                    ORDER BY is_pinned DESC, sort_order ASC, id ASC;";
                using var r = cmd.ExecuteReader();
                var list = new List<CountdownItem>();
                while (r.Read())
                {
                    list.Add(new CountdownItem
                    {
                        Id = r.GetInt32(0),
                        Title = r.GetString(1),
                        TargetYmd = r.GetString(2),
                        RecurrenceWire = r.IsDBNull(3) ? "none" : r.GetString(3),
                        FruitKindWire = r.IsDBNull(4) ? "tanghulu" : r.GetString(4),
                        IsPinned = !r.IsDBNull(5) && r.GetInt32(5) != 0,
                        Notes = r.IsDBNull(6) ? "" : r.GetString(6),
                        SortOrder = r.IsDBNull(7) ? 0 : r.GetInt32(7),
                        DeletedAt = r.IsDBNull(8) ? null : r.GetString(8),
                        UpdatedAt = r.IsDBNull(9) ? "" : r.GetString(9)
                    });
                }
                return list;
            }
        }

        public CountdownItem UpsertCountdown(
            int? id,
            string title,
            string targetYmd,
            CountdownRecurrence recurrence = CountdownRecurrence.None,
            FruitKind fruitKind = FruitKind.Tanghulu,
            bool isPinned = true,
            string notes = "")
        {
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            var cleaned = title.Trim();
            string recWire = recurrence == CountdownRecurrence.Yearly ? "yearly" : "none";
            string fkWire = fruitKind.ToWireValue();
            int savedId;

            lock (_lock)
            {
                using var tx = _conn.BeginTransaction();
                if (id.HasValue && id.Value > 0)
                {
                    using var upd = _conn.CreateCommand();
                    upd.Transaction = tx;
                    upd.CommandText = @"
                        UPDATE countdowns
                        SET title = $t, target_ymd = $ymd, recurrence = $rec, fruit_kind = $fk, is_pinned = $pin, notes = $n, updated_at = $up
                        WHERE id = $id;";
                    upd.Parameters.AddWithValue("$t", cleaned);
                    upd.Parameters.AddWithValue("$ymd", targetYmd);
                    upd.Parameters.AddWithValue("$rec", recWire);
                    upd.Parameters.AddWithValue("$fk", fkWire);
                    upd.Parameters.AddWithValue("$pin", isPinned ? 1 : 0);
                    upd.Parameters.AddWithValue("$n", notes ?? "");
                    upd.Parameters.AddWithValue("$up", nowIso);
                    upd.Parameters.AddWithValue("$id", id.Value);
                    upd.ExecuteNonQuery();
                    savedId = id.Value;
                }
                else
                {
                    using var ordCmd = _conn.CreateCommand();
                    ordCmd.Transaction = tx;
                    ordCmd.CommandText = "SELECT COALESCE(MAX(sort_order), 0) + 1 FROM countdowns;";
                    int nextOrd = Convert.ToInt32(ordCmd.ExecuteScalar(), CultureInfo.InvariantCulture);

                    using var ins = _conn.CreateCommand();
                    ins.Transaction = tx;
                    ins.CommandText = @"
                        INSERT INTO countdowns (title, target_ymd, recurrence, fruit_kind, is_pinned, notes, sort_order, updated_at)
                        VALUES ($t, $ymd, $rec, $fk, $pin, $n, $so, $up);
                        SELECT last_insert_rowid();";
                    ins.Parameters.AddWithValue("$t", cleaned);
                    ins.Parameters.AddWithValue("$ymd", targetYmd);
                    ins.Parameters.AddWithValue("$rec", recWire);
                    ins.Parameters.AddWithValue("$fk", fkWire);
                    ins.Parameters.AddWithValue("$pin", isPinned ? 1 : 0);
                    ins.Parameters.AddWithValue("$n", notes ?? "");
                    ins.Parameters.AddWithValue("$so", nextOrd);
                    ins.Parameters.AddWithValue("$up", nowIso);
                    savedId = Convert.ToInt32(ins.ExecuteScalar(), CultureInfo.InvariantCulture);
                }
                tx.Commit();
            }
            return FetchCountdowns().FirstOrDefault(c => c.Id == savedId)
                ?? new CountdownItem { Id = savedId, Title = cleaned, TargetYmd = targetYmd, Recurrence = recurrence, FruitKind = fruitKind, IsPinned = isPinned, Notes = notes ?? "", UpdatedAt = nowIso };
        }

        public void DeleteCountdown(int id)
        {
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "UPDATE countdowns SET deleted_at = $del, updated_at = $up WHERE id = $id;";
                cmd.Parameters.AddWithValue("$del", nowIso);
                cmd.Parameters.AddWithValue("$up", nowIso);
                cmd.Parameters.AddWithValue("$id", id);
                cmd.ExecuteNonQuery();
            }
        }

        public List<CalendarSubscription> FetchCalendarSubscriptions()
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT id, remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at FROM calendar_subscriptions ORDER BY id ASC;";
                using var r = cmd.ExecuteReader();
                var list = new List<CalendarSubscription>();
                while (r.Read())
                {
                    list.Add(new CalendarSubscription
                    {
                        Id = r.GetInt32(0),
                        RemoteId = r.IsDBNull(1) ? null : r.GetInt32(1),
                        Url = r.GetString(2),
                        Name = r.GetString(3),
                        Color = r.IsDBNull(4) ? "#C8362B" : r.GetString(4),
                        RawIcsCache = r.IsDBNull(5) ? null : r.GetString(5),
                        LastFetchedAt = r.IsDBNull(6) ? null : r.GetString(6),
                        LastError = r.IsDBNull(7) ? null : r.GetString(7),
                        CreatedAt = r.IsDBNull(8) ? "" : r.GetString(8)
                    });
                }
                return list;
            }
        }

        public CalendarSubscription UpsertCalendarSubscription(
            int? id,
            int? remoteId,
            string url,
            string name,
            string color = "#C8362B",
            string? rawIcsCache = null,
            string? lastFetchedAt = null,
            string? lastError = null)
        {
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            int savedId;
            lock (_lock)
            {
                using var tx = _conn.BeginTransaction();
                if (id.HasValue && id.Value > 0)
                {
                    using var upd = _conn.CreateCommand();
                    upd.Transaction = tx;
                    upd.CommandText = @"
                        UPDATE calendar_subscriptions
                        SET remote_id = COALESCE($rid, remote_id), url = $url, name = $name, color = $col,
                            raw_ics_cache = COALESCE($raw, raw_ics_cache),
                            last_fetched_at = COALESCE($lf, last_fetched_at),
                            last_error = $le, updated_at = $up
                        WHERE id = $id;";
                    upd.Parameters.AddWithValue("$rid", (object?)remoteId ?? DBNull.Value);
                    upd.Parameters.AddWithValue("$url", url);
                    upd.Parameters.AddWithValue("$name", name);
                    upd.Parameters.AddWithValue("$col", color);
                    upd.Parameters.AddWithValue("$raw", (object?)rawIcsCache ?? DBNull.Value);
                    upd.Parameters.AddWithValue("$lf", (object?)lastFetchedAt ?? DBNull.Value);
                    upd.Parameters.AddWithValue("$le", (object?)lastError ?? DBNull.Value);
                    upd.Parameters.AddWithValue("$up", nowIso);
                    upd.Parameters.AddWithValue("$id", id.Value);
                    upd.ExecuteNonQuery();
                    savedId = id.Value;
                }
                else
                {
                    using var ins = _conn.CreateCommand();
                    ins.Transaction = tx;
                    ins.CommandText = @"
                        INSERT INTO calendar_subscriptions (remote_id, url, name, color, raw_ics_cache, last_fetched_at, last_error, created_at, updated_at)
                        VALUES ($rid, $url, $name, $col, $raw, $lf, $le, $cr, $up);
                        SELECT last_insert_rowid();";
                    ins.Parameters.AddWithValue("$rid", (object?)remoteId ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$url", url);
                    ins.Parameters.AddWithValue("$name", name);
                    ins.Parameters.AddWithValue("$col", color);
                    ins.Parameters.AddWithValue("$raw", (object?)rawIcsCache ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$lf", (object?)lastFetchedAt ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$le", (object?)lastError ?? DBNull.Value);
                    ins.Parameters.AddWithValue("$cr", nowIso);
                    ins.Parameters.AddWithValue("$up", nowIso);
                    savedId = Convert.ToInt32(ins.ExecuteScalar(), CultureInfo.InvariantCulture);
                }
                tx.Commit();
            }
            return FetchCalendarSubscriptions().FirstOrDefault(s => s.Id == savedId)
                ?? new CalendarSubscription { Id = savedId, RemoteId = remoteId, Url = url, Name = name, Color = color, RawIcsCache = rawIcsCache, LastFetchedAt = lastFetchedAt, LastError = lastError, CreatedAt = nowIso };
        }

        public void DeleteCalendarSubscription(int id)
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "DELETE FROM calendar_subscriptions WHERE id = $id;";
                cmd.Parameters.AddWithValue("$id", id);
                cmd.ExecuteNonQuery();
            }
        }

        public DailyReviewRecord? FetchDailyReview(string dayYmd)
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at FROM daily_reviews WHERE day_ymd = $d LIMIT 1;";
                cmd.Parameters.AddWithValue("$d", dayYmd);
                using var r = cmd.ExecuteReader();
                if (r.Read())
                {
                    return new DailyReviewRecord
                    {
                        DayYmd = r.GetString(0),
                        ReflectionText = r.IsDBNull(1) ? "" : r.GetString(1),
                        CompletedCount = r.IsDBNull(2) ? 0 : r.GetInt32(2),
                        FocusMinutes = r.IsDBNull(3) ? 0 : r.GetInt32(3),
                        DeferredCount = r.IsDBNull(4) ? 0 : r.GetInt32(4),
                        UpdatedAt = r.IsDBNull(5) ? "" : r.GetString(5)
                    };
                }
                return null;
            }
        }

        public List<DailyReviewRecord> FetchAllDailyReviews()
        {
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "SELECT day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at FROM daily_reviews ORDER BY day_ymd DESC;";
                using var r = cmd.ExecuteReader();
                var list = new List<DailyReviewRecord>();
                while (r.Read())
                {
                    list.Add(new DailyReviewRecord
                    {
                        DayYmd = r.GetString(0),
                        ReflectionText = r.IsDBNull(1) ? "" : r.GetString(1),
                        CompletedCount = r.IsDBNull(2) ? 0 : r.GetInt32(2),
                        FocusMinutes = r.IsDBNull(3) ? 0 : r.GetInt32(3),
                        DeferredCount = r.IsDBNull(4) ? 0 : r.GetInt32(4),
                        UpdatedAt = r.IsDBNull(5) ? "" : r.GetString(5)
                    });
                }
                return list;
            }
        }

        public DailyReviewRecord SaveDailyReview(
            string dayYmd,
            string reflectionText,
            int completedCount,
            int focusMinutes,
            int deferredCount)
        {
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at)
                    VALUES ($d, $txt, $cc, $fm, $dc, $up)
                    ON CONFLICT(day_ymd) DO UPDATE SET
                        reflection_text = excluded.reflection_text,
                        completed_count = excluded.completed_count,
                        focus_minutes = excluded.focus_minutes,
                        deferred_count = excluded.deferred_count,
                        updated_at = excluded.updated_at;";
                cmd.Parameters.AddWithValue("$d", dayYmd);
                cmd.Parameters.AddWithValue("$txt", reflectionText ?? "");
                cmd.Parameters.AddWithValue("$cc", completedCount);
                cmd.Parameters.AddWithValue("$fm", focusMinutes);
                cmd.Parameters.AddWithValue("$dc", deferredCount);
                cmd.Parameters.AddWithValue("$up", nowIso);
                cmd.ExecuteNonQuery();
            }
            return new DailyReviewRecord
            {
                DayYmd = dayYmd,
                ReflectionText = reflectionText ?? "",
                CompletedCount = completedCount,
                FocusMinutes = focusMinutes,
                DeferredCount = deferredCount,
                UpdatedAt = nowIso
            };
        }

        public void AddFocusMinutes(string dayYmd, int minutes)
        {
            if (minutes <= 0) return;
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = @"
                    INSERT INTO daily_reviews (day_ymd, reflection_text, completed_count, focus_minutes, deferred_count, updated_at)
                    VALUES ($d, '', 0, $fm, 0, $up)
                    ON CONFLICT(day_ymd) DO UPDATE SET
                        focus_minutes = daily_reviews.focus_minutes + excluded.focus_minutes,
                        updated_at = excluded.updated_at;";
                cmd.Parameters.AddWithValue("$d", dayYmd);
                cmd.Parameters.AddWithValue("$fm", minutes);
                cmd.Parameters.AddWithValue("$up", nowIso);
                cmd.ExecuteNonQuery();
            }
        }

        public List<TaskItem> FetchDueUndeliveredReminders(TimeZoneInfo tz, DateTimeOffset? now = null)
        {
            var instantNow = now ?? DateTimeOffset.UtcNow;
            var nowIso = TimeZoneHelper.FormatIso(instantNow);
            var lookbackIso = TimeZoneHelper.FormatIso(instantNow.AddHours(-24));

            HashSet<string> delivered;
            List<TaskItem> all;
            lock (_lock)
            {
                delivered = new HashSet<string>(StringComparer.Ordinal);
                using (var cmd = _conn.CreateCommand())
                {
                    cmd.CommandText = "SELECT task_id, reminder_iso FROM reminder_deliveries;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                        delivered.Add($"{r.GetInt32(0)}|{r.GetString(1)}");
                }
                all = FetchAllActiveTasksRawInLock();
            }

            return all
                .Where(t =>
                {
                    if (t.Status != TaskStatus.Pending || t.ParentId != null || string.IsNullOrEmpty(t.ReminderAt))
                        return false;
                    if (TimeZoneHelper.ParseIso(t.ReminderAt, tz) is not DateTimeOffset remDt)
                        return false;
                    string normIso = TimeZoneHelper.FormatIso(remDt);
                    return string.CompareOrdinal(normIso, nowIso) <= 0
                        && string.CompareOrdinal(normIso, lookbackIso) >= 0
                        && !delivered.Contains($"{t.Id}|{t.ReminderAt}")
                        && !delivered.Contains($"{t.Id}|{normIso}");
                })
                .OrderBy(t => t.ReminderAt, StringComparer.Ordinal)
                .ToList();
        }

        public void MarkReminderDelivered(int taskId, string reminderIso)
        {
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            lock (_lock)
            {
                using var cmd = _conn.CreateCommand();
                cmd.CommandText = "INSERT OR REPLACE INTO reminder_deliveries (task_id, reminder_iso, delivered_at) VALUES ($tid, $rem, $del);";
                cmd.Parameters.AddWithValue("$tid", taskId);
                cmd.Parameters.AddWithValue("$rem", reminderIso);
                cmd.Parameters.AddWithValue("$del", nowIso);
                cmd.ExecuteNonQuery();
            }
        }

        // MARK: - v2.3.0 「四果百戏 · 专属微工坊」延续链、子果重排、收签陈列架与近 14 日回球打卡查询

        public List<TaskItem> FetchChainMembers(int taskId)
        {
            lock (_lock)
            {
                var rawItems = FetchAllActiveTasksRawInLock();
                var topById = new Dictionary<int, TaskItem>();
                var successorByPrevId = new Dictionary<int, int>();
                foreach (var item in rawItems)
                {
                    if (item.ParentId.HasValue) continue;
                    topById[item.Id] = item;
                    if (item.PrevId is int pid && !successorByPrevId.ContainsKey(pid))
                        successorByPrevId[pid] = item.Id;
                }
                if (!topById.ContainsKey(taskId)) return new List<TaskItem>();
                var ids = CollectChainMemberIds(taskId, topById, successorByPrevId);
                return ids.Where(topById.ContainsKey).Select(id => topById[id]).ToList();
            }
        }

        public int ResolveChainTailId(int taskId)
        {
            var members = FetchChainMembers(taskId);
            return members.Count > 0 ? members[^1].Id : taskId;
        }

        public List<List<TaskItem>> FetchAllChainGroups(FruitKind? fruit = null)
        {
            lock (_lock)
            {
                var rawItems = FetchAllActiveTasksRawInLock();
                var topById = new Dictionary<int, TaskItem>();
                var successorByPrevId = new Dictionary<int, int>();
                foreach (var item in rawItems)
                {
                    if (item.ParentId.HasValue) continue;
                    topById[item.Id] = item;
                    if (item.PrevId is int pid && !successorByPrevId.ContainsKey(pid))
                        successorByPrevId[pid] = item.Id;
                }

                var visitedHeads = new HashSet<int>();
                var groups = new List<List<TaskItem>>();
                foreach (var item in rawItems)
                {
                    if (item.ParentId.HasValue || item.Chain == null) continue;
                    if (fruit.HasValue && item.FruitKind != fruit.Value) continue;
                    var ids = CollectChainMemberIds(item.Id, topById, successorByPrevId);
                    if (ids.Count >= 2 && visitedHeads.Add(ids[0]))
                    {
                        groups.Add(ids.Where(topById.ContainsKey).Select(id => topById[id]).ToList());
                    }
                }
                return groups;
            }
        }

        public List<TaskItem> FetchActiveTasksInFruitList(FruitKind fruit, string todayYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var top = FetchAllActiveTasksRawInLock()
                    .Where(t => !t.ParentId.HasValue && t.Bucket == TaskBucket.Active && t.List?.Kind.ToFruit() == fruit)
                    .ToList();
                top.Sort((a, b) => CompareTasksForDisplay(a, b, todayYmd, tz));
                return top;
            }
        }

        public TaskItem? FetchDirectActiveSuccessor(int taskId)
        {
            lock (_lock)
            {
                return FetchAllActiveTasksRawInLock()
                    .FirstOrDefault(t => !t.ParentId.HasValue && t.PrevId == taskId);
            }
        }

        public void ReorderSubtasks(int parentId, IReadOnlyList<int> orderedSubtaskIds)
        {
            if (orderedSubtaskIds == null || orderedSubtaskIds.Count == 0) return;
            var nowIso = TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
            lock (_lock)
            {
                using var tx = _conn.BeginTransaction();
                for (int i = 0; i < orderedSubtaskIds.Count; i++)
                {
                    using var upd = _conn.CreateCommand();
                    upd.Transaction = tx;
                    upd.CommandText = @"
                        UPDATE tasks
                        SET sort_order = $so, updated_at = $u
                        WHERE id = $sid AND parent_id = $pid AND deleted_at IS NULL;";
                    upd.Parameters.AddWithValue("$so", i + 1);
                    upd.Parameters.AddWithValue("$u", nowIso);
                    upd.Parameters.AddWithValue("$sid", orderedSubtaskIds[i]);
                    upd.Parameters.AddWithValue("$pid", parentId);
                    upd.ExecuteNonQuery();
                }
                tx.Commit();
            }
        }

        public List<SealedSkewerRecord> FetchSealedSkewers(int limit, TimeZoneInfo tz)
        {
            string today = TimeZoneHelper.TodayKey(tz);
            lock (_lock)
            {
                var topDone = FetchAllActiveTasksRawInLock()
                    .Where(t => !t.ParentId.HasValue && t.Status == TaskStatus.Done && t.List?.Kind == ListKind.Tanghulu)
                    .OrderByDescending(t => t.CompletedAt ?? "", StringComparer.Ordinal)
                    .ToList();

                var list = new List<SealedSkewerRecord>();
                int cap = Math.Max(1, limit);
                foreach (var task in topDone)
                {
                    if (task.Chain != null && task.Chain.Total >= 2)
                    {
                        if (task.Chain.Pos == task.Chain.Total && task.Chain.Lit.All(x => x))
                        {
                            list.Add(new SealedSkewerRecord
                            {
                                Id = task.Id,
                                Title = task.Title,
                                SealedYmd = TimeZoneHelper.Ymd(task.CompletedAt, tz) ?? today,
                                BerryCount = task.Chain.Total,
                                IsChain = true
                            });
                        }
                    }
                    else if (task.Subtasks.Total >= 1)
                    {
                        list.Add(new SealedSkewerRecord
                        {
                            Id = task.Id,
                            Title = task.Title,
                            SealedYmd = TimeZoneHelper.Ymd(task.CompletedAt, tz) ?? today,
                            BerryCount = task.Subtasks.Total,
                            IsChain = false
                        });
                    }
                    if (list.Count >= cap) break;
                }
                return list;
            }
        }

        public Dictionary<int, HashSet<string>> FetchRecentCompletionDaysByTask(string sinceYmd, TimeZoneInfo tz)
        {
            lock (_lock)
            {
                var deletedIds = FetchSoftDeletedTaskIdsInLock();
                var logs = FetchActiveCompletionLogsInLock(deletedIds);
                var map = new Dictionary<int, HashSet<string>>();
                foreach (var log in logs)
                {
                    if (TimeZoneHelper.Ymd(log.CompletedAt, tz) is not string ymd ||
                        string.CompareOrdinal(ymd, sinceYmd) < 0)
                    {
                        continue;
                    }
                    if (!map.TryGetValue(log.TaskId, out var set))
                    {
                        set = new HashSet<string>(StringComparer.Ordinal);
                        map[log.TaskId] = set;
                    }
                    set.Add(ymd);
                }
                return map;
            }
        }
    }
}
