using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Core.Models
{
    /// <summary>
    /// 四果主角枚举（与 Web / Server / macOS 端 1:1 同构：糖葫芦、网球、面包、柠檬）。
    /// </summary>
    [JsonConverter(typeof(FruitKindJsonConverter))]
    public enum FruitKind
    {
        Tanghulu = 1, // 项目串（山楂红）
        Tennis = 2,   // 循环事（网球黄绿）
        Bread = 3,    // 日常口粮（麦棕）
        Lemon = 4     // 逾期酸任务（柠檬黄）
    }

    public static class FruitKindExtensions
    {
        public static readonly FruitKind[] All = { FruitKind.Tanghulu, FruitKind.Tennis, FruitKind.Bread, FruitKind.Lemon };

        public static string ToWireValue(this FruitKind kind) => kind switch
        {
            FruitKind.Tanghulu => "tanghulu",
            FruitKind.Tennis => "tennis",
            FruitKind.Bread => "bread",
            FruitKind.Lemon => "lemon",
            _ => "tanghulu"
        };

        public static FruitKind? ParseWire(string? raw) => raw?.Trim().ToLowerInvariant() switch
        {
            "tanghulu" => FruitKind.Tanghulu,
            "tennis" => FruitKind.Tennis,
            "bread" => FruitKind.Bread,
            "lemon" => FruitKind.Lemon,
            _ => null
        };

        public static string Label(this FruitKind kind) => kind switch
        {
            FruitKind.Tanghulu => "糖葫芦",
            FruitKind.Tennis => "网球",
            FruitKind.Bread => "面包",
            FruitKind.Lemon => "柠檬",
            _ => "糖葫芦"
        };

        public static string RoleTag(this FruitKind kind) => kind switch
        {
            FruitKind.Tanghulu => "项目",
            FruitKind.Tennis => "习惯",
            FruitKind.Bread => "日常",
            FruitKind.Lemon => "逾期",
            _ => "项目"
        };

        public static string DefaultColorHex(this FruitKind kind) => kind switch
        {
            FruitKind.Tanghulu => "#C8362B",
            FruitKind.Tennis => "#9FB222",
            FruitKind.Bread => "#BA8A49",
            FruitKind.Lemon => "#D9A414",
            _ => "#C8362B"
        };

        public static int SortRank(this FruitKind kind) => (int)kind;
    }

    public sealed class FruitKindJsonConverter : JsonConverter<FruitKind>
    {
        public override FruitKind Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            => FruitKindExtensions.ParseWire(reader.GetString()) ?? FruitKind.Tanghulu;

        public override void Write(Utf8JsonWriter writer, FruitKind value, JsonSerializerOptions options)
            => writer.WriteStringValue(value.ToWireValue());
    }

    [JsonConverter(typeof(ListKindJsonConverter))]
    public enum ListKind
    {
        Tanghulu,
        Tennis,
        Bread,
        Lemon,
        Custom,
        None
    }

    public static class ListKindExtensions
    {
        public static string ToWireValue(this ListKind kind) => kind switch
        {
            ListKind.Tanghulu => "tanghulu",
            ListKind.Tennis => "tennis",
            ListKind.Bread => "bread",
            ListKind.Lemon => "lemon",
            ListKind.Custom => "custom",
            ListKind.None => "none",
            _ => "custom"
        };

        public static ListKind ParseWire(string? raw) => raw?.Trim().ToLowerInvariant() switch
        {
            "tanghulu" => ListKind.Tanghulu,
            "tennis" => ListKind.Tennis,
            "bread" => ListKind.Bread,
            "lemon" => ListKind.Lemon,
            "none" => ListKind.None,
            _ => ListKind.Custom
        };

        public static FruitKind? ToFruit(this ListKind kind) => kind switch
        {
            ListKind.Tanghulu => FruitKind.Tanghulu,
            ListKind.Tennis => FruitKind.Tennis,
            ListKind.Bread => FruitKind.Bread,
            ListKind.Lemon => FruitKind.Lemon,
            _ => null
        };
    }

    public sealed class ListKindJsonConverter : JsonConverter<ListKind>
    {
        public override ListKind Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            => ListKindExtensions.ParseWire(reader.GetString());

        public override void Write(Utf8JsonWriter writer, ListKind value, JsonSerializerOptions options)
            => writer.WriteStringValue(value.ToWireValue());
    }

    public sealed class TaskList
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("kind")] public ListKind Kind { get; set; } = ListKind.Custom;
        [JsonPropertyName("color")] public string Color { get; set; } = "#86632F";
        [JsonPropertyName("sort_order")] public int SortOrder { get; set; }
        [JsonPropertyName("pending_count")] public int? PendingCount { get; set; }

        [JsonIgnore]
        public string ShortName => Kind.ToFruit() is FruitKind fk ? fk.RoleTag() : Name;

        public TaskList Clone() => (TaskList)MemberwiseClone();
    }

    public sealed class TaskTag
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("color")] public string Color { get; set; } = "#86632F";
        [JsonPropertyName("task_count")] public int? TaskCount { get; set; }
    }

    // MARK: - 循环规则模型

    [JsonConverter(typeof(SnakeCaseLowerEnumConverter<Freq>))]
    public enum Freq { Daily, Weekly, Monthly, Yearly }

    [JsonConverter(typeof(SnakeCaseLowerEnumConverter<RecurMode>))]
    public enum RecurMode { Schedule, Completion }

    [JsonConverter(typeof(CalendarPolicyConverter))]
    public enum CalendarPolicy { All, CnWorkday, SkipCnHoliday }

    [JsonConverter(typeof(HolidayShiftConverter))]
    public enum HolidayShift { Skip, NextWorkday }

    [JsonConverter(typeof(SnakeCaseLowerEnumConverter<TaskBucket>))]
    public enum TaskBucket { Active, Someday }

    [JsonConverter(typeof(SnakeCaseLowerEnumConverter<TaskStatus>))]
    public enum TaskStatus { Pending, Done }

    public enum StorageMode { Standalone, Online }

    public sealed class SnakeCaseLowerEnumConverter<TEnum> : JsonConverter<TEnum> where TEnum : struct, Enum
    {
        public override TEnum Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            var raw = reader.GetString() ?? "";
            if (Enum.TryParse<TEnum>(raw.Replace("_", ""), ignoreCase: true, out var parsed))
                return parsed;
            return default;
        }

        public override void Write(Utf8JsonWriter writer, TEnum value, JsonSerializerOptions options)
            => writer.WriteStringValue(value.ToString().ToLowerInvariant());
    }

    public sealed class CalendarPolicyConverter : JsonConverter<CalendarPolicy>
    {
        public override CalendarPolicy Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            => reader.GetString()?.Trim().ToLowerInvariant() switch
            {
                "cn_workday" => CalendarPolicy.CnWorkday,
                "skip_cn_holiday" => CalendarPolicy.SkipCnHoliday,
                _ => CalendarPolicy.All
            };

        public override void Write(Utf8JsonWriter writer, CalendarPolicy value, JsonSerializerOptions options)
            => writer.WriteStringValue(value switch
            {
                CalendarPolicy.CnWorkday => "cn_workday",
                CalendarPolicy.SkipCnHoliday => "skip_cn_holiday",
                _ => "all"
            });
    }

    public sealed class HolidayShiftConverter : JsonConverter<HolidayShift>
    {
        public override HolidayShift Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            => reader.GetString()?.Trim().ToLowerInvariant() == "next_workday"
                ? HolidayShift.NextWorkday
                : HolidayShift.Skip;

        public override void Write(Utf8JsonWriter writer, HolidayShift value, JsonSerializerOptions options)
            => writer.WriteStringValue(value == HolidayShift.NextWorkday ? "next_workday" : "skip");
    }

    public sealed class NthWeekday
    {
        [JsonPropertyName("nth")] public int Nth { get; set; }
        [JsonPropertyName("weekday")] public int Weekday { get; set; }
    }

    public sealed class RecurRule
    {
        [JsonPropertyName("freq")] public Freq Freq { get; set; } = Freq.Daily;
        [JsonPropertyName("interval")] public int Interval { get; set; } = 1;
        [JsonPropertyName("byWeekday")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public List<int>? ByWeekday { get; set; }
        [JsonPropertyName("byMonthday")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public List<int>? ByMonthday { get; set; }
        [JsonPropertyName("nthWeekday")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public NthWeekday? NthWeekday { get; set; }
        [JsonPropertyName("mode")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public RecurMode? Mode { get; set; }
        [JsonPropertyName("calendarPolicy")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public CalendarPolicy? CalendarPolicy { get; set; }
        [JsonPropertyName("holidayShift")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public HolidayShift? HolidayShift { get; set; }
        [JsonPropertyName("until")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public string? Until { get; set; }
        [JsonPropertyName("anchor")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public string? Anchor { get; set; }

        public RecurRule Clone() => new RecurRule
        {
            Freq = Freq,
            Interval = Math.Max(1, Interval),
            ByWeekday = ByWeekday != null ? new List<int>(ByWeekday) : null,
            ByMonthday = ByMonthday != null ? new List<int>(ByMonthday) : null,
            NthWeekday = NthWeekday != null ? new NthWeekday { Nth = NthWeekday.Nth, Weekday = NthWeekday.Weekday } : null,
            Mode = Mode,
            CalendarPolicy = CalendarPolicy,
            HolidayShift = HolidayShift,
            Until = Until,
            Anchor = Anchor
        };

        [JsonIgnore]
        public string SummaryLabel
        {
            get
            {
                if (CalendarPolicy == Models.CalendarPolicy.CnWorkday && Freq == Freq.Daily && Interval == 1)
                    return "法定工作日";

                var prefix = Mode == RecurMode.Completion ? "完成后" : "";
                switch (Freq)
                {
                    case Freq.Daily:
                        return prefix + (Interval == 1 ? "每天" : $"每 {Interval} 天");
                    case Freq.Weekly:
                        if (ByWeekday != null && ByWeekday.Count > 0)
                        {
                            var sorted = ByWeekday.OrderBy(x => x).ToList();
                            if (Interval == 1 && sorted.SequenceEqual(new[] { 1, 2, 3, 4, 5 }))
                                return prefix + "工作日";
                            string[] names = { "日", "一", "二", "三", "四", "五", "六" };
                            var joined = string.Concat(sorted.Select(d => names[Math.Clamp(d, 0, 6)]));
                            return prefix + (Interval == 1 ? $"每周{joined}" : $"每 {Interval} 周({joined})");
                        }
                        return prefix + (Interval == 1 ? "每周" : $"每 {Interval} 周");
                    case Freq.Monthly:
                        if (ByMonthday != null && ByMonthday.Count > 0)
                        {
                            var desc = string.Join("、", ByMonthday.Select(m => m == -1 ? "月末" : $"{m}号"));
                            return prefix + (Interval == 1 ? $"每月{desc}" : $"每 {Interval} 月({desc})");
                        }
                        return prefix + (Interval == 1 ? "每月" : $"每 {Interval} 月");
                    default:
                        return prefix + (Interval == 1 ? "每年" : $"每 {Interval} 年");
                }
            }
        }
    }

    // MARK: - 任务实体模型

    public sealed class SubtaskSummary
    {
        [JsonPropertyName("done")] public int Done { get; set; }
        [JsonPropertyName("total")] public int Total { get; set; }
    }

    public sealed class ChainInfo
    {
        [JsonPropertyName("pos")] public int Pos { get; set; }
        [JsonPropertyName("total")] public int Total { get; set; }
        [JsonPropertyName("lit")] public List<bool> Lit { get; set; } = new List<bool>();

        public ChainInfo Clone() => new ChainInfo
        {
            Pos = Pos,
            Total = Total,
            Lit = new List<bool>(Lit)
        };
    }

    public sealed class TaskItem
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("clientTempID")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public string? ClientTempId { get; set; }

        [JsonIgnore] public int? BackingTaskId { get; set; }
        [JsonIgnore] public int? CompletionLogId { get; set; }
        [JsonIgnore] public bool IsSyntheticCompletionRow => CompletionLogId.HasValue;
        [JsonIgnore] public int RealTaskId => BackingTaskId ?? Id;

        [JsonPropertyName("list_id")] public int? ListId { get; set; }
        [JsonPropertyName("parent_id")] public int? ParentId { get; set; }
        [JsonPropertyName("prev_id")] public int? PrevId { get; set; }
        [JsonPropertyName("chain")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public ChainInfo? Chain { get; set; }
        [JsonPropertyName("title")] public string Title { get; set; } = "";
        [JsonPropertyName("notes")] public string Notes { get; set; } = "";
        [JsonPropertyName("priority")] public int Priority { get; set; }
        [JsonPropertyName("due_at")] public string? DueAt { get; set; }
        [JsonPropertyName("plan_at")] public string? PlanAt { get; set; }
        [JsonPropertyName("reminder_at")] public string? ReminderAt { get; set; }
        [JsonPropertyName("remind_offset_min")] public int? RemindOffsetMin { get; set; }
        [JsonPropertyName("duration_min")] public int? DurationMin { get; set; }
        [JsonPropertyName("bucket")] public TaskBucket Bucket { get; set; } = TaskBucket.Active;
        [JsonPropertyName("recur")] public RecurRule? Recur { get; set; }
        [JsonPropertyName("status")] public TaskStatus Status { get; set; } = TaskStatus.Pending;
        [JsonPropertyName("completed_at")] public string? CompletedAt { get; set; }
        [JsonPropertyName("sort_order")] public int SortOrder { get; set; }
        [JsonPropertyName("deleted_at")] public string? DeletedAt { get; set; }
        [JsonPropertyName("list")] public TaskList? List { get; set; }
        [JsonPropertyName("subtasks")] public SubtaskSummary Subtasks { get; set; } = new SubtaskSummary();
        [JsonPropertyName("tags")] public List<TaskTag> Tags { get; set; } = new List<TaskTag>();
        [JsonPropertyName("streak")] public int? Streak { get; set; }
        [JsonPropertyName("virtual")] public bool VirtualOccurrence { get; set; }

        [JsonIgnore] public string? EffectiveIso => PlanAt ?? DueAt;
        [JsonIgnore] public FruitKind? FruitKind => List?.Kind.ToFruit();

        public TaskItem Clone()
        {
            var copy = (TaskItem)MemberwiseClone();
            copy.Recur = Recur?.Clone();
            copy.List = List?.Clone();
            copy.Chain = Chain?.Clone();
            copy.Subtasks = new SubtaskSummary { Done = Subtasks.Done, Total = Subtasks.Total };
            copy.Tags = new List<TaskTag>(Tags);
            return copy;
        }
    }

    public sealed class TaskDraft
    {
        public string Title { get; set; } = "";
        public string? Notes { get; set; }
        public int? ListId { get; set; }
        public int? ParentId { get; set; }
        public int? PrevId { get; set; }
        public string? DueAt { get; set; }
        public string? PlanAt { get; set; }
        public string? ReminderAt { get; set; }
        public int? RemindOffsetMin { get; set; }
        public int Priority { get; set; }
        public int? DurationMin { get; set; }
        public TaskBucket? Bucket { get; set; }
        public RecurRule? Recur { get; set; }
        public List<int>? TagIds { get; set; }
        public List<string>? TagNames { get; set; }
    }

    // MARK: - 认证与增量同步协议模型

    public sealed class StoredUser
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("username")] public string Username { get; set; } = "";
        [JsonPropertyName("timezone")] public string? Timezone { get; set; } = "Asia/Shanghai";
    }

    public sealed class AuthSession
    {
        [JsonPropertyName("origin")] public string Origin { get; set; } = "";
        [JsonPropertyName("token")] public string Token { get; set; } = "";
        [JsonPropertyName("user")] public StoredUser User { get; set; } = new StoredUser();
        [JsonPropertyName("allowPrivateHTTP")] public bool AllowPrivateHttp { get; set; }
    }

    public sealed class WorkspaceStateResponse
    {
        [JsonPropertyName("protocol")] public int ProtocolVersion { get; set; }
        [JsonPropertyName("today")] public string Today { get; set; } = "";
        [JsonPropertyName("user")] public StoredUser User { get; set; } = new StoredUser();
        [JsonPropertyName("revisions")] public Dictionary<string, int> Revisions { get; set; } = new Dictionary<string, int>();
    }

    [JsonConverter(typeof(MutationOpConverter))]
    public enum MutationOp
    {
        TaskCreate,
        TaskUpdate,
        TaskComplete,
        TaskUncomplete,
        TaskSnooze,
        TaskDelete,
        FocusCreate
    }

    public static class MutationOpExtensions
    {
        public static string ToWireValue(this MutationOp op) => op switch
        {
            MutationOp.TaskCreate => "task.create",
            MutationOp.TaskUpdate => "task.update",
            MutationOp.TaskComplete => "task.complete",
            MutationOp.TaskUncomplete => "task.uncomplete",
            MutationOp.TaskSnooze => "task.snooze",
            MutationOp.TaskDelete => "task.delete",
            MutationOp.FocusCreate => "focus.create",
            _ => "task.create"
        };

        public static MutationOp? ParseWire(string? raw) => raw?.Trim() switch
        {
            "task.create" => MutationOp.TaskCreate,
            "task.update" => MutationOp.TaskUpdate,
            "task.complete" => MutationOp.TaskComplete,
            "task.uncomplete" => MutationOp.TaskUncomplete,
            "task.snooze" => MutationOp.TaskSnooze,
            "task.delete" => MutationOp.TaskDelete,
            "focus.create" => MutationOp.FocusCreate,
            _ => null
        };
    }

    public sealed class MutationOpConverter : JsonConverter<MutationOp>
    {
        public override MutationOp Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
            => MutationOpExtensions.ParseWire(reader.GetString()) ?? MutationOp.TaskCreate;

        public override void Write(Utf8JsonWriter writer, MutationOp value, JsonSerializerOptions options)
            => writer.WriteStringValue(value.ToWireValue());
    }

    [JsonConverter(typeof(TargetRefConverter))]
    public readonly struct TargetRef : IEquatable<TargetRef>
    {
        public int? NumericId { get; }
        public string? TempId { get; }

        private TargetRef(int? numericId, string? tempId)
        {
            NumericId = numericId;
            TempId = tempId;
        }

        public static TargetRef FromId(int id) => new TargetRef(id, null);
        public static TargetRef FromTemp(string temp) => new TargetRef(null, temp);

        public bool Equals(TargetRef other) => NumericId == other.NumericId && TempId == other.TempId;
        public override bool Equals(object? obj) => obj is TargetRef o && Equals(o);
        public override int GetHashCode() => HashCode.Combine(NumericId, TempId);
        public static bool operator ==(TargetRef left, TargetRef right) => left.Equals(right);
        public static bool operator !=(TargetRef left, TargetRef right) => !left.Equals(right);
    }

    public sealed class TargetRefConverter : JsonConverter<TargetRef>
    {
        public override TargetRef Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            if (reader.TokenType == JsonTokenType.Number && reader.TryGetInt32(out var id))
                return TargetRef.FromId(id);
            return TargetRef.FromTemp(reader.GetString() ?? "");
        }

        public override void Write(Utf8JsonWriter writer, TargetRef value, JsonSerializerOptions options)
        {
            if (value.NumericId.HasValue)
                writer.WriteNumberValue(value.NumericId.Value);
            else
                writer.WriteStringValue(value.TempId ?? "");
        }
    }

    public sealed class MutationItem
    {
        [JsonPropertyName("mutation_id")] public string MutationId { get; set; } = Guid.NewGuid().ToString("D").ToLowerInvariant();
        [JsonPropertyName("op")] public MutationOp Op { get; set; }
        [JsonPropertyName("temp_id")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public string? TempId { get; set; }
        [JsonPropertyName("target_id")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public TargetRef? TargetId { get; set; }
        [JsonPropertyName("payload")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public JsonObject? Payload { get; set; }
        [JsonPropertyName("created_at")] public double CreatedAt { get; set; } = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

        public MutationItem Rewritten(IReadOnlyDictionary<string, int> idMap)
        {
            var nextTarget = TargetId;
            if (TargetId.HasValue && TargetId.Value.TempId is string tStr && idMap.TryGetValue(tStr, out var mappedTarget))
            {
                nextTarget = TargetRef.FromId(mappedTarget);
            }

            JsonObject? nextPayload = null;
            if (Payload != null)
            {
                nextPayload = JsonNode.Parse(Payload.ToJsonString())?.AsObject() ?? new JsonObject();
                foreach (var key in new[] { "parent_id", "prev_id", "task_id" })
                {
                    if (nextPayload[key] is JsonValue jv && jv.TryGetValue<string>(out var sVal) && idMap.TryGetValue(sVal, out var mappedVal))
                    {
                        nextPayload[key] = mappedVal;
                    }
                }
            }

            return new MutationItem
            {
                MutationId = MutationId,
                Op = Op,
                TempId = TempId,
                TargetId = nextTarget,
                Payload = nextPayload,
                CreatedAt = CreatedAt
            };
        }
    }

    public sealed class MutationResultItem
    {
        [JsonPropertyName("mutation_id")] public string MutationId { get; set; } = "";
        [JsonPropertyName("status")] public int Status { get; set; }
        [JsonPropertyName("ok")] public bool Ok { get; set; }
        [JsonPropertyName("entity_id")] public int? EntityId { get; set; }
        [JsonPropertyName("error")] public string? Error { get; set; }
    }

    public sealed class SyncPushResponse
    {
        [JsonPropertyName("results")] public List<MutationResultItem> Results { get; set; } = new List<MutationResultItem>();
        [JsonPropertyName("id_map")] public Dictionary<string, int> IdMap { get; set; } = new Dictionary<string, int>();
    }

    public sealed class SyncDeleteRecord
    {
        [JsonPropertyName("entity")] public string Entity { get; set; } = "";
        [JsonPropertyName("id")] public int Id { get; set; }
    }

    public sealed class RemoteCalendarSubscription
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("url")] public string Url { get; set; } = "";
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("color")] public string Color { get; set; } = "#C8362B";
        [JsonPropertyName("last_fetched_at")] public string? LastFetchedAt { get; set; }
        [JsonPropertyName("last_error")] public string? LastError { get; set; }
        [JsonPropertyName("created_at")] public string? CreatedAt { get; set; }
    }

    public sealed class SyncUpsertPayload
    {
        [JsonPropertyName("tasks")] public List<TaskItem>? Tasks { get; set; }
        [JsonPropertyName("lists")] public List<TaskList>? Lists { get; set; }
        [JsonPropertyName("tags")] public List<TaskTag>? Tags { get; set; }
        [JsonPropertyName("cal_subs")] public List<RemoteCalendarSubscription>? CalSubs { get; set; }
    }

    public sealed class SyncPullResponse
    {
        [JsonPropertyName("epoch")] public int Epoch { get; set; }
        [JsonPropertyName("next_seq")] public int NextSeq { get; set; }
        [JsonPropertyName("has_more")] public bool HasMore { get; set; }
        [JsonPropertyName("full_reset")] public bool FullReset { get; set; }
        [JsonPropertyName("today")] public string Today { get; set; } = "";
        [JsonPropertyName("revisions")] public Dictionary<string, int> Revisions { get; set; } = new Dictionary<string, int>();
        [JsonPropertyName("upserts")] public SyncUpsertPayload Upserts { get; set; } = new SyncUpsertPayload();
        [JsonPropertyName("deletes")] public List<SyncDeleteRecord> Deletes { get; set; } = new List<SyncDeleteRecord>();
    }

    // MARK: - 单机快照与服务端 `guoqian-backup-v1` 双向兼容模型

    public sealed class CompletionLogItem
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("task_id")] public int TaskId { get; set; }
        [JsonPropertyName("task_title")] public string TaskTitle { get; set; } = "";
        [JsonPropertyName("list_kind")] public ListKind ListKind { get; set; } = ListKind.None;
        [JsonPropertyName("completed_at")] public string CompletedAt { get; set; } = "";
        [JsonPropertyName("previous_due_at")] public string? PreviousDueAt { get; set; }
    }

    public sealed class StandaloneBackupSnapshot
    {
        [JsonPropertyName("version")] public int Version { get; set; } = 3;
        [JsonPropertyName("exported_at")] public string ExportedAt { get; set; } = "";
        [JsonPropertyName("timezone")] public string Timezone { get; set; } = "Asia/Shanghai";
        [JsonPropertyName("lists")] public List<TaskList> Lists { get; set; } = new List<TaskList>();
        [JsonPropertyName("tags")] public List<TaskTag> Tags { get; set; } = new List<TaskTag>();
        [JsonPropertyName("tasks")] public List<TaskItem> Tasks { get; set; } = new List<TaskItem>();
        [JsonPropertyName("completions")] public List<CompletionLogItem> Completions { get; set; } = new List<CompletionLogItem>();
        [JsonPropertyName("countdowns")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public List<CountdownItem>? Countdowns { get; set; }
        [JsonPropertyName("calendar_subscriptions")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public List<CalendarSubscription>? CalendarSubscriptions { get; set; }
        [JsonPropertyName("daily_reviews")][JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] public List<DailyReviewRecord>? DailyReviews { get; set; }
    }

    // MARK: - v2.2.0 「灵犀理签」倒数日、科学四象限、外部日历 ICS 订阅、AI 拟签与夕拾复盘模型

    public enum CountdownRecurrence
    {
        None,
        Yearly
    }

    public sealed class CountdownItem
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("title")] public string Title { get; set; } = "";
        [JsonPropertyName("target_ymd")] public string TargetYmd { get; set; } = "";
        [JsonPropertyName("recurrence")] public string RecurrenceWire { get; set; } = "none";
        [JsonPropertyName("fruit_kind")] public string FruitKindWire { get; set; } = "tanghulu";
        [JsonPropertyName("is_pinned")] public bool IsPinned { get; set; } = true;
        [JsonPropertyName("notes")] public string Notes { get; set; } = "";
        [JsonPropertyName("sort_order")] public int SortOrder { get; set; }
        [JsonPropertyName("deleted_at")] public string? DeletedAt { get; set; }
        [JsonPropertyName("updated_at")] public string UpdatedAt { get; set; } = "";

        [JsonIgnore]
        public CountdownRecurrence Recurrence
        {
            get => string.Equals(RecurrenceWire, "yearly", StringComparison.OrdinalIgnoreCase)
                ? CountdownRecurrence.Yearly
                : CountdownRecurrence.None;
            set => RecurrenceWire = value == CountdownRecurrence.Yearly ? "yearly" : "none";
        }

        [JsonIgnore]
        public FruitKind FruitKind
        {
            get => FruitKindExtensions.ParseWire(FruitKindWire) ?? FruitKind.Tanghulu;
            set => FruitKindWire = value.ToWireValue();
        }

        public string ResolvedTargetYmd(string todayYmd)
        {
            if (Recurrence != CountdownRecurrence.Yearly ||
                TimeZoneHelper.ParseYmd(TargetYmd) is not var (_, tm, td) ||
                TimeZoneHelper.ParseYmd(todayYmd) is not var (cy, _, _))
            {
                return TargetYmd;
            }
            int clampedThisYear = Math.Min(td, TimeZoneHelper.DaysInMonth(cy, tm));
            string candidate = $"{cy:D4}-{tm:D2}-{clampedThisYear:D2}";
            if (string.CompareOrdinal(candidate, todayYmd) >= 0)
                return candidate;

            int nextYear = cy + 1;
            int clampedNextYear = Math.Min(td, TimeZoneHelper.DaysInMonth(nextYear, tm));
            return $"{nextYear:D4}-{tm:D2}-{clampedNextYear:D2}";
        }

        public int DaysDelta(string todayYmd)
        {
            string resolved = ResolvedTargetYmd(todayYmd);
            return TimeZoneHelper.DiffDays(todayYmd, resolved);
        }

        public string BadgeSummary(string todayYmd)
        {
            int delta = DaysDelta(todayYmd);
            if (delta > 0) return $"距 {Title} · {delta} 天";
            if (delta == 0) return $"{Title} · 就在今天";
            return $"{Title} · 已 {-delta} 天";
        }
    }

    public sealed class CalendarSubscription
    {
        [JsonPropertyName("id")] public int Id { get; set; }
        [JsonPropertyName("remote_id")] public int? RemoteId { get; set; }
        [JsonPropertyName("url")] public string Url { get; set; } = "";
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("color")] public string Color { get; set; } = "#C8362B";
        [JsonPropertyName("raw_ics_cache")] public string? RawIcsCache { get; set; }
        [JsonPropertyName("last_fetched_at")] public string? LastFetchedAt { get; set; }
        [JsonPropertyName("last_error")] public string? LastError { get; set; }
        [JsonPropertyName("created_at")] public string CreatedAt { get; set; } = "";
    }

    public sealed class SubscribedCalendarEvent
    {
        [JsonPropertyName("id")] public string Id { get; set; } = "";
        [JsonPropertyName("sub_id")] public int SubId { get; set; }
        [JsonPropertyName("name")] public string SourceName { get; set; } = "";
        [JsonPropertyName("color")] public string Color { get; set; } = "#C8362B";
        [JsonPropertyName("summary")] public string Summary { get; set; } = "";
        [JsonPropertyName("start")] public string StartIso { get; set; } = "";
        [JsonPropertyName("end")] public string EndIso { get; set; } = "";
        [JsonPropertyName("allDay")] public bool AllDay { get; set; }
    }

    public sealed class DailyReviewRecord
    {
        [JsonPropertyName("day_ymd")] public string DayYmd { get; set; } = "";
        [JsonPropertyName("reflection_text")] public string ReflectionText { get; set; } = "";
        [JsonPropertyName("completed_count")] public int CompletedCount { get; set; }
        [JsonPropertyName("focus_minutes")] public int FocusMinutes { get; set; }
        [JsonPropertyName("deferred_count")] public int DeferredCount { get; set; }
        [JsonPropertyName("updated_at")] public string UpdatedAt { get; set; } = "";
    }

    public enum PrimaryWorkspaceTab
    {
        Today,
        Schedule,
        Lists
    }

    public enum ScheduleLens
    {
        MonthSplit,
        Timeline,
        Upcoming14
    }

    public enum EisenhowerQuadrant
    {
        UrgentImportant,
        NotUrgentImportant,
        UrgentNotImportant,
        Routine
    }

    public static class EisenhowerQuadrantExtensions
    {
        public static readonly EisenhowerQuadrant[] All =
        {
            EisenhowerQuadrant.UrgentImportant,
            EisenhowerQuadrant.NotUrgentImportant,
            EisenhowerQuadrant.UrgentNotImportant,
            EisenhowerQuadrant.Routine
        };

        public static string Title(this EisenhowerQuadrant q) => q switch
        {
            EisenhowerQuadrant.UrgentImportant => "重要且紧急",
            EisenhowerQuadrant.NotUrgentImportant => "重要不紧急",
            EisenhowerQuadrant.UrgentNotImportant => "紧急不重要",
            _ => "常规小事"
        };

        public static string Subtitle(this EisenhowerQuadrant q) => q switch
        {
            EisenhowerQuadrant.UrgentImportant => "优先处理",
            EisenhowerQuadrant.NotUrgentImportant => "安排整块时间",
            EisenhowerQuadrant.UrgentNotImportant => "尽快顺手做完",
            _ => "空闲时批量处理"
        };

        public static FruitKind RepresentativeFruit(this EisenhowerQuadrant q) => q switch
        {
            EisenhowerQuadrant.UrgentImportant => FruitKind.Tanghulu,
            EisenhowerQuadrant.NotUrgentImportant => FruitKind.Tennis,
            EisenhowerQuadrant.UrgentNotImportant => FruitKind.Lemon,
            _ => FruitKind.Bread
        };

        public static EisenhowerQuadrant Classify(TaskItem task, string todayYmd, TimeZoneInfo tz)
        {
            bool isImportant = task.Priority >= 1 || task.FruitKind == FruitKind.Tanghulu;
            string? effYmd = TimeZoneHelper.Ymd(task.EffectiveIso, tz);
            string? dueYmd = TimeZoneHelper.Ymd(task.DueAt, tz);
            bool isOverdue = effYmd != null && string.CompareOrdinal(effYmd, todayYmd) < 0;
            bool hasHardDeadlineToday = task.Recur == null && dueYmd != null && string.CompareOrdinal(dueYmd, todayYmd) <= 0;
            bool isUrgent = task.Priority >= 2 || isOverdue || hasHardDeadlineToday;
            if (isUrgent && isImportant) return EisenhowerQuadrant.UrgentImportant;
            if (!isUrgent && isImportant) return EisenhowerQuadrant.NotUrgentImportant;
            if (isUrgent) return EisenhowerQuadrant.UrgentNotImportant;
            return EisenhowerQuadrant.Routine;
        }
    }

    public enum AiProtocolKind
    {
        OpenAi,
        Anthropic
    }

    public enum AiProviderPreset
    {
        DeepSeek,
        Qwen,
        Moonshot,
        OpenAi,
        LocalOllama,
        Anthropic,
        Custom
    }

    public static class AiProviderPresetExtensions
    {
        public static readonly AiProviderPreset[] All =
        {
            AiProviderPreset.DeepSeek,
            AiProviderPreset.Qwen,
            AiProviderPreset.Moonshot,
            AiProviderPreset.OpenAi,
            AiProviderPreset.LocalOllama,
            AiProviderPreset.Anthropic,
            AiProviderPreset.Custom
        };

        public static string Label(this AiProviderPreset p) => p switch
        {
            AiProviderPreset.DeepSeek => "DeepSeek",
            AiProviderPreset.Qwen => "通义千问",
            AiProviderPreset.Moonshot => "Kimi Moonshot",
            AiProviderPreset.OpenAi => "OpenAI",
            AiProviderPreset.LocalOllama => "本地 Ollama",
            AiProviderPreset.Anthropic => "Claude (Anthropic)",
            _ => "自定义网关"
        };

        public static AiProtocolKind DefaultProtocol(this AiProviderPreset p)
            => p == AiProviderPreset.Anthropic ? AiProtocolKind.Anthropic : AiProtocolKind.OpenAi;

        public static string DefaultBaseUrl(this AiProviderPreset p) => p switch
        {
            AiProviderPreset.DeepSeek => "https://api.deepseek.com/v1",
            AiProviderPreset.Qwen => "https://dashscope.aliyuncs.com/compatible-mode/v1",
            AiProviderPreset.Moonshot => "https://api.moonshot.cn/v1",
            AiProviderPreset.OpenAi => "https://api.openai.com/v1",
            AiProviderPreset.LocalOllama => "http://127.0.0.1:11434/v1",
            AiProviderPreset.Anthropic => "https://api.anthropic.com",
            _ => "https://api.openai.com/v1"
        };

        public static string DefaultModel(this AiProviderPreset p) => p switch
        {
            AiProviderPreset.DeepSeek => "deepseek-chat",
            AiProviderPreset.Qwen => "qwen-plus",
            AiProviderPreset.Moonshot => "moonshot-v1-8k",
            AiProviderPreset.OpenAi => "gpt-4o-mini",
            AiProviderPreset.LocalOllama => "qwen2.5:7b",
            AiProviderPreset.Anthropic => "claude-3-5-haiku-latest",
            _ => "gpt-4o-mini"
        };
    }

    public sealed class AiProviderConfig
    {
        public bool Enabled { get; set; }
        public AiProviderPreset Preset { get; set; } = AiProviderPreset.DeepSeek;
        public AiProtocolKind ProtocolKind { get; set; } = AiProtocolKind.OpenAi;
        public string BaseUrl { get; set; } = "https://api.deepseek.com/v1";
        public string Model { get; set; } = "deepseek-chat";
        public double? Temperature { get; set; } = 0.2;
    }

    public sealed class ProposedTaskDraft
    {
        public string Id { get; set; } = Guid.NewGuid().ToString("N");
        public bool Selected { get; set; } = true;
        public string Title { get; set; } = "";
        public FruitKind? FruitKind { get; set; }
        public int? ListId { get; set; }
        public string? PlanIso { get; set; }
        public string? DueIso { get; set; }
        public string? ReminderIso { get; set; }
        public int? RemindOffsetMin { get; set; }
        public int? DurationMin { get; set; }
        public int Priority { get; set; }
        public List<string> TagNames { get; set; } = new List<string>();
        public List<string> Subtasks { get; set; } = new List<string>();
    }

    public sealed class DecomposeStepItem
    {
        public string Id { get; set; } = Guid.NewGuid().ToString("N");
        public bool Selected { get; set; } = true;
        public string Title { get; set; } = "";
        public int? DurationMin { get; set; }
    }

    public sealed class DailyPlanSlot
    {
        public string Id { get; set; } = Guid.NewGuid().ToString("N");
        public bool Selected { get; set; } = true;
        public int? TaskId { get; set; }
        public string Title { get; set; } = "";
        public string StartHm { get; set; } = "";
        public string EndHm { get; set; } = "";
        public string Reason { get; set; } = "";
    }

    // MARK: - v2.3.0 「四果百戏 · 专属微工坊」跨端领域模型

    public sealed class SealedSkewerRecord
    {
        public int Id { get; set; }
        public string Title { get; set; } = "";
        public string SealedYmd { get; set; } = "";
        public int BerryCount { get; set; } = 1;
        public bool IsChain { get; set; }
    }

    public enum VolleyCellState
    {
        Returned,     // 当日已挥拍回球（实色小网球）
        PendingToday, // 今日待接发球（线稿网球）
        Missed,       // 过往排期漏球（淡墨虚环）
        Rest          // 非发球休息日（球场细点）
    }

    public enum TennisServePreset
    {
        Daily,
        WeekdayMonFri,
        CnWorkday,
        WeeklySameDay
    }

    public static class TennisServePresetExtensions
    {
        public static readonly TennisServePreset[] All =
        {
            TennisServePreset.Daily,
            TennisServePreset.WeekdayMonFri,
            TennisServePreset.CnWorkday,
            TennisServePreset.WeeklySameDay
        };

        public static string Label(this TennisServePreset p) => p switch
        {
            TennisServePreset.Daily => "每天",
            TennisServePreset.WeekdayMonFri => "工作日",
            TennisServePreset.CnWorkday => "法定工作日",
            _ => "每周"
        };

        public static RecurRule MakeRule(this TennisServePreset p, string referenceYmd) => p switch
        {
            TennisServePreset.Daily => new RecurRule { Freq = Freq.Daily, Interval = 1 },
            TennisServePreset.WeekdayMonFri => new RecurRule
            {
                Freq = Freq.Weekly,
                Interval = 1,
                ByWeekday = new List<int> { 1, 2, 3, 4, 5 }
            },
            TennisServePreset.CnWorkday => new RecurRule
            {
                Freq = Freq.Daily,
                Interval = 1,
                CalendarPolicy = CalendarPolicy.CnWorkday
            },
            _ => new RecurRule
            {
                Freq = Freq.Weekly,
                Interval = 1,
                ByWeekday = new List<int>
                {
                    TimeZoneHelper.DaysFromYmd(referenceYmd) is int d ? TimeZoneHelper.Weekday0Sun(d) : 1
                }
            }
        };
    }

    public sealed class TennisCourtItemSnapshot
    {
        public int Id => Task.RealTaskId;
        public TaskItem Task { get; set; } = new TaskItem();
        public List<VolleyCellState> Cells14Days { get; set; } = new List<VolleyCellState>();
        public List<string> DayYmds14 { get; set; } = new List<string>();
        public string NextServeLabel { get; set; } = "";
        public int CurrentRally { get; set; }
        public bool IsReturnedToday { get; set; }
    }

    public enum BreadOvenBatch
    {
        MorningOven,
        NoonOven,
        EveningOven
    }

    public static class BreadOvenBatchExtensions
    {
        public static readonly BreadOvenBatch[] All =
        {
            BreadOvenBatch.MorningOven,
            BreadOvenBatch.NoonOven,
            BreadOvenBatch.EveningOven
        };

        public static string Title(this BreadOvenBatch b) => b switch
        {
            BreadOvenBatch.MorningOven => "上午",
            BreadOvenBatch.NoonOven => "下午",
            _ => "晚上与全天"
        };

        public static string Subtitle(this BreadOvenBatch b) => b switch
        {
            BreadOvenBatch.MorningOven => "05:00–11:59",
            BreadOvenBatch.NoonOven => "12:00–17:59",
            _ => "18:00–23:59 及不限时间"
        };

        public static BreadOvenBatch Classify(TaskItem task, TimeZoneInfo tz)
        {
            if (string.IsNullOrEmpty(task.EffectiveIso) ||
                TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is not DateTimeOffset dt)
            {
                return BreadOvenBatch.EveningOven;
            }
            var wp = TimeZoneHelper.GetWallParts(dt, tz);
            if (wp.Hour == 0 && wp.Minute == 0)
                return BreadOvenBatch.EveningOven;
            if (wp.Hour >= 5 && wp.Hour < 12)
                return BreadOvenBatch.MorningOven;
            if (wp.Hour >= 12 && wp.Hour < 18)
                return BreadOvenBatch.NoonOven;
            return BreadOvenBatch.EveningOven;
        }
    }

    public enum BreadStaplePreset
    {
        MorningWater,
        NoonEyeRest,
        EveningDeskZero
    }

    public static class BreadStaplePresetExtensions
    {
        public static readonly BreadStaplePreset[] All =
        {
            BreadStaplePreset.MorningWater,
            BreadStaplePreset.NoonEyeRest,
            BreadStaplePreset.EveningDeskZero
        };

        public static string Title(this BreadStaplePreset p) => p switch
        {
            BreadStaplePreset.MorningWater => "喝杯温水，看看今日计划",
            BreadStaplePreset.NoonEyeRest => "午后远眺休息 5 分钟",
            _ => "睡前整理明日待办"
        };

        public static (int Hour, int Minute) DefaultClock(this BreadStaplePreset p) => p switch
        {
            BreadStaplePreset.MorningWater => (8, 30),
            BreadStaplePreset.NoonEyeRest => (14, 30),
            _ => (21, 30)
        };

        public static string BatchLabel(this BreadStaplePreset p) => p switch
        {
            BreadStaplePreset.MorningWater => "上午 08:30",
            BreadStaplePreset.NoonEyeRest => "下午 14:30",
            _ => "晚上 21:30"
        };
    }

    public sealed class BreadBakerySnapshot
    {
        public int MaxDailyStreak { get; set; }
        public int SliceLitCount { get; set; }
        public int TotalBakedLoaves { get; set; }
        public List<TaskItem> MorningTasks { get; set; } = new List<TaskItem>();
        public List<TaskItem> NoonTasks { get; set; } = new List<TaskItem>();
        public List<TaskItem> EveningTasks { get; set; } = new List<TaskItem>();
    }

    public sealed class LemonAciditySnapshot
    {
        public int TotalAcidDegrees { get; set; }
        public int SourTaskCount { get; set; }
        public string? OldestSourTaskTitle { get; set; }
        public int OldestOverdueDays { get; set; }
        public string LevelLabel { get; set; } = "没有过期事项";
        public List<TaskItem> SortedSourTasks { get; set; } = new List<TaskItem>();
    }
}
