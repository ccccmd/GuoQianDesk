using System;
using System.Collections.Generic;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Core.Sync
{
    /// <summary>
    /// 「灵犀 AI」三合一智能调度客户端（与 macOS `AiAssistantClient.swift` 1:1 同构）：
    /// 联机复用 `/api/v1/ai/*` -> 单机 DPAPI 加密密钥直连 OpenAI兼容(DeepSeek/千问/Ollama) 或 Anthropic -> 离线多句分词无感兜底。
    /// </summary>
    public sealed class AiAssistantClient
    {
        public enum EngineSource
        {
            ServerCloud,
            DirectLlm,
            OfflineRule
        }

        public static string SourceLabel(EngineSource s) => s switch
        {
            EngineSource.ServerCloud => "果签云端灵犀 AI",
            EngineSource.DirectLlm => "本地直连大模型",
            _ => "离线多句分词引擎"
        };

        public sealed record BatchGenerationResult(List<ProposedTaskDraft> Drafts, EngineSource Source, string? FallbackNotice);
        public sealed record DecomposeResult(List<DecomposeStepItem> Steps, EngineSource Source, string? FallbackNotice);
        public sealed record DailyPlanResult(List<DailyPlanSlot> Slots, EngineSource Source, string? FallbackNotice);

        private readonly HttpClient _http = new(new HttpClientHandler { AllowAutoRedirect = false })
        {
            Timeout = TimeSpan.FromSeconds(50)
        };

        public static string RedactSecrets(string raw, string? secret = null)
        {
            string outStr = raw ?? "";
            if (!string.IsNullOrEmpty(secret) && secret.Length >= 6)
                outStr = outStr.Replace(secret, "****", StringComparison.Ordinal);
            outStr = Regex.Replace(outStr, @"\bsk-[A-Za-z0-9_-]{6,}", "sk-****");
            outStr = Regex.Replace(outStr, @"(Bearer\s+)[A-Za-z0-9._-]{8,}", "$1****", RegexOptions.IgnoreCase);
            return outStr.Length > 220 ? outStr.Substring(0, 220) : outStr;
        }

        public static string ExtractCleanJson(string raw)
        {
            string s = Regex.Replace(raw ?? "", @"<think>[\s\S]*?</think>", "", RegexOptions.IgnoreCase);
            s = Regex.Replace(s, @"<\|(?:begin|end)_of_box\|>", "").Trim();
            s = Regex.Replace(s, @"^```(?:json)?\s*", "", RegexOptions.IgnoreCase);
            s = Regex.Replace(s, @"\s*```$", "").Trim();

            int first = s.IndexOf('{');
            int last = s.LastIndexOf('}');
            if (first >= 0 && last >= first)
                return s.Substring(first, last - first + 1);
            return s;
        }

        public async Task<string> TestDirectConnectionAsync(AiProviderConfig config, string? apiKey)
        {
            string reply = await CallDirectLlmAsync(config, apiKey, "只输出 JSON：{\"ok\":true}", "ping");
            string sample = reply.Length > 24 ? reply.Substring(0, 24) : reply;
            return $"连通成功 · 模型 {config.Model} 响应正常（{sample}）";
        }

        public async Task<BatchGenerationResult> GenerateBatchDraftsAsync(
            string rawText,
            bool preferOfflineOnly,
            AuthSession? onlineSession,
            AiProviderConfig directConfig,
            string? directApiKey,
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            string todayYmd,
            TimeZoneInfo tz)
        {
            string? serverFallbackReason = null;
            if (!preferOfflineOnly)
            {
                if (onlineSession != null)
                {
                    try
                    {
                        var srv = await CallServerParseBatchAsync(onlineSession, rawText, lists, tags, tz);
                        if (srv is { Count: > 0 })
                            return new BatchGenerationResult(srv, EngineSource.ServerCloud, null);
                    }
                    catch (Exception ex)
                    {
                        serverFallbackReason = ex.Message;
                    }
                }

                if (CanUseDirectLlm(directConfig, directApiKey))
                {
                    try
                    {
                        string sys =
                            "你是「果签」智能日程助手。把用户的自然语言描述、会议纪要或模糊目标拆解提炼为可执行待办列表（最多 12 条）。" +
                            "若用户输入的是一个模糊大目标（如\"下周五要答辩\"），请主动为它拆出分阶段准备任务及每天排期！" +
                            "只输出严格 JSON：{\"tasks\":[{\"title\":\"待办标题（动词开头、简洁清晰）\",\"plan_at\":\"YYYY-MM-DD或null\",\"plan_hm\":\"HH:MM或null\",\"due_at\":\"YYYY-MM-DD或null\",\"remind_offset_min\":提前提醒分钟数或null,\"duration_min\":预计分钟数(15-240)或null,\"priority\":0或1或2,\"tags\":[\"标签\"],\"list_hint\":\"tanghulu或tennis或bread或null\",\"subtasks\":[\"可执行子步骤\"]}]}。" +
                            $"今天日期是 {todayYmd}（星期索引 {TimeZoneHelper.Weekday0Sun(todayYmd)}，0=周日）。";

                        string rawJson = await CallDirectLlmAsync(directConfig, directApiKey, sys, rawText);
                        var parsed = DecodeLlmTasksJson(rawJson, lists, tz);
                        if (parsed is { Count: > 0 })
                            return new BatchGenerationResult(parsed, EngineSource.DirectLlm, null);
                    }
                    catch (Exception ex)
                    {
                        var fallback = NaturalLanguageBatchEngine.ParseBatch(rawText, lists, tags, tz);
                        return new BatchGenerationResult(fallback, EngineSource.OfflineRule, $"大模型暂不可达（{ex.Message}），已无感切换离线多句分词");
                    }
                }
            }

            var offline = NaturalLanguageBatchEngine.ParseBatch(rawText, lists, tags, tz);
            string? notice = serverFallbackReason != null ? $"云端灵犀未启用或暂不可用（{serverFallbackReason}），已切换离线多句分词" : null;
            return new BatchGenerationResult(offline, EngineSource.OfflineRule, notice);
        }

        public async Task<DecomposeResult> DecomposeTaskGoalAsync(
            int? taskId,
            string title,
            string notes,
            AuthSession? onlineSession,
            AiProviderConfig directConfig,
            string? directApiKey)
        {
            string? serverFallbackReason = null;
            if (onlineSession != null)
            {
                try
                {
                    var srv = await CallServerDecomposeAsync(onlineSession, taskId, title, notes);
                    if (srv is { Count: > 0 })
                        return new DecomposeResult(srv, EngineSource.ServerCloud, null);
                }
                catch (Exception ex)
                {
                    serverFallbackReason = ex.Message;
                }
            }

            if (CanUseDirectLlm(directConfig, directApiKey))
            {
                try
                {
                    const string sys =
                        "你是任务拆解助手。把用户的大任务拆成 3-7 个可执行子步骤，只输出严格 JSON：" +
                        "{\"steps\":[{\"title\":\"步骤标题（动词开头，22字以内）\",\"duration_min\":预计分钟数(10-120)}]}。不要凑数，使用中文。";
                    string usr = string.IsNullOrWhiteSpace(notes) ? $"任务标题：{title}" : $"任务标题：{title}\n补充说明：{notes}";
                    string rawJson = await CallDirectLlmAsync(directConfig, directApiKey, sys, usr);
                    var steps = DecodeDecomposeJson(rawJson);
                    if (steps is { Count: > 0 })
                        return new DecomposeResult(steps, EngineSource.DirectLlm, null);
                }
                catch
                {
                    var fb = NaturalLanguageBatchEngine.HeuristicDecompose(title, notes);
                    return new DecomposeResult(fb, EngineSource.OfflineRule, "大模型暂不可达，已生成本地启发式拆解步骤草稿");
                }
            }

            string? decNotice = serverFallbackReason != null ? $"云端灵犀暂不可用（{serverFallbackReason}），已生成本地启发式拆解草稿" : null;
            return new DecomposeResult(NaturalLanguageBatchEngine.HeuristicDecompose(title, notes), EngineSource.OfflineRule, decNotice);
        }

        public async Task<DailyPlanResult> PlanDailyScheduleAsync(
            string dateYmd,
            IReadOnlyList<TaskItem> tasks,
            IReadOnlyList<SubscribedCalendarEvent> icsEvents,
            string todayYmd,
            AuthSession? onlineSession,
            AiProviderConfig directConfig,
            string? directApiKey,
            TimeZoneInfo tz)
        {
            string? serverFallbackReason = null;
            if (onlineSession != null)
            {
                try
                {
                    var srv = await CallServerDailyPlanAsync(onlineSession, dateYmd);
                    if (srv is { Count: > 0 })
                        return new DailyPlanResult(srv, EngineSource.ServerCloud, null);
                }
                catch (Exception ex)
                {
                    serverFallbackReason = ex.Message;
                }
            }

            if (CanUseDirectLlm(directConfig, directApiKey))
            {
                var pending = tasks.Where(t => t.Status == TaskStatus.Pending && t.ParentId == null && !t.IsSyntheticCompletionRow).ToList();
                if (pending.Count > 0)
                {
                    try
                    {
                        var lines = new List<string> { $"排程日期：{dateYmd}" };
                        if (icsEvents.Count > 0)
                        {
                            lines.Add("外部日历固定日程（必须避开）：");
                            foreach (var ev in icsEvents.Where(e => !e.AllDay))
                            {
                                string sHm = TimeZoneHelper.Hm(ev.StartIso, tz) ?? "09:00";
                                string eHm = TimeZoneHelper.Hm(ev.EndIso, tz) ?? "10:00";
                                lines.Add($"- {sHm}-{eHm} {ev.Summary}");
                            }
                        }
                        lines.Add("待排任务：");
                        foreach (var t in pending.Take(16))
                        {
                            string? hm = TimeZoneHelper.Hm(t.EffectiveIso, tz);
                            string fixedTag = (!string.IsNullOrEmpty(hm) && hm != "00:00") ? $" [已定 {hm}]" : "";
                            lines.Add($"- [id:{t.RealTaskId}]{fixedTag} {t.Title}（预计 {t.DurationMin ?? 30} 分钟，优先级 {t.Priority}）");
                        }

                        const string sys =
                            "你是日程时间盒排布助手。只输出严格 JSON：" +
                            "{\"slots\":[{\"task_id\":任务数字ID,\"title\":\"任务标题\",\"start\":\"HH:MM\",\"end\":\"HH:MM\",\"reason\":\"简短排布依据（18字内，勿提id编号）\"}]}。" +
                            "已定时刻任务保持原时间，其余穿插避开外部日历会议并留出适当休息间隙。";

                        string raw = await CallDirectLlmAsync(directConfig, directApiKey, sys, string.Join("\n", lines));
                        var validIds = new HashSet<int>(pending.Select(p => p.RealTaskId));
                        var slots = DecodeDailyPlanJson(raw, validIds);
                        if (slots is { Count: > 0 })
                            return new DailyPlanResult(slots, EngineSource.DirectLlm, null);
                    }
                    catch { }
                }
            }

            var packed = NaturalLanguageBatchEngine.PackSmartDailySlots(dateYmd, tasks, icsEvents, todayYmd, tz);
            string? planNotice = serverFallbackReason != null ? $"云端排程暂不可用（{serverFallbackReason}），已采用本地时间盒算法排布" : null;
            return new DailyPlanResult(packed, EngineSource.OfflineRule, planNotice);
        }

        public static List<ProposedTaskDraft>? DecodeLlmTasksJson(
            string rawText,
            IReadOnlyList<TaskList> lists,
            TimeZoneInfo tz)
        {
            try
            {
                using var doc = JsonDocument.Parse(ExtractCleanJson(rawText));
                if (!doc.RootElement.TryGetProperty("tasks", out var arr) || arr.ValueKind != JsonValueKind.Array)
                    return null;

                var outList = new List<ProposedTaskDraft>();
                foreach (var item in arr.EnumerateArray().Take(15))
                {
                    if (item.ValueKind != JsonValueKind.Object) continue;
                    string title = item.TryGetProperty("title", out var tEl) && tEl.ValueKind == JsonValueKind.String
                        ? tEl.GetString()?.Trim() ?? ""
                        : "";
                    if (string.IsNullOrEmpty(title)) continue;

                    string? planDay = item.TryGetProperty("plan_at", out var pEl) && pEl.ValueKind == JsonValueKind.String && TimeZoneHelper.ParseYmd(pEl.GetString()) != null
                        ? pEl.GetString()
                        : null;
                    string? dueDay = item.TryGetProperty("due_at", out var dEl) && dEl.ValueKind == JsonValueKind.String && TimeZoneHelper.ParseYmd(dEl.GetString()) != null
                        ? dEl.GetString()
                        : null;
                    var planHm = item.TryGetProperty("plan_hm", out var hmEl) && hmEl.ValueKind == JsonValueKind.String
                        ? ParseHm(hmEl.GetString())
                        : null;

                    string? planIso = null;
                    if (planDay != null && TimeZoneHelper.ParseYmd(planDay) is var (py, pm, pd))
                    {
                        planIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(py, pm, pd, planHm?.H ?? 9, planHm?.M ?? 0, 0, tz));
                    }

                    string? dueIso = null;
                    if (dueDay != null && TimeZoneHelper.ParseYmd(dueDay) is var (dy, dm, dd))
                    {
                        dueIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(dy, dm, dd, planHm?.H ?? 18, planHm?.M ?? 0, 0, tz));
                    }

                    int? dur = item.TryGetProperty("duration_min", out var durEl) && durEl.ValueKind == JsonValueKind.Number && durEl.TryGetInt32(out int dv) && dv is >= 5 and <= 720
                        ? dv
                        : null;
                    int prio = item.TryGetProperty("priority", out var prEl) && prEl.ValueKind == JsonValueKind.Number && prEl.TryGetInt32(out int pv) && pv is >= 0 and <= 2
                        ? pv
                        : 0;
                    int? remOff = item.TryGetProperty("remind_offset_min", out var roEl) && roEl.ValueKind == JsonValueKind.Number && roEl.TryGetInt32(out int rv) && rv is >= 0 and <= 1440
                        ? rv
                        : null;

                    string? reminderIso = null;
                    if (remOff.HasValue && TimeZoneHelper.ParseIso(planIso ?? dueIso, tz) is DateTimeOffset anchorDt)
                    {
                        reminderIso = TimeZoneHelper.FormatIso(anchorDt.AddMinutes(-remOff.Value));
                    }

                    var tags = new List<string>();
                    if (item.TryGetProperty("tags", out var tgEl) && tgEl.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var x in tgEl.EnumerateArray())
                        {
                            if (x.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(x.GetString()))
                                tags.Add(x.GetString()!.Trim());
                        }
                    }

                    var subs = new List<string>();
                    if (item.TryGetProperty("subtasks", out var sbEl) && sbEl.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var x in sbEl.EnumerateArray())
                        {
                            if (x.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(x.GetString()))
                                subs.Add(x.GetString()!.Trim());
                        }
                    }

                    string? hint = item.TryGetProperty("list_hint", out var lhEl) && lhEl.ValueKind == JsonValueKind.String
                        ? lhEl.GetString()?.Trim()
                        : null;
                    var fruit = MatchFruitHint(hint, lists)
                                ?? NaturalLanguageBatchEngine.InferFruitKind(title, false, subs.Count > 0);
                    int? listId = MatchListId(hint, fruit, lists);

                    outList.Add(new ProposedTaskDraft
                    {
                        Selected = true,
                        Title = title.Length > 200 ? title.Substring(0, 200) : title,
                        FruitKind = fruit,
                        ListId = listId,
                        PlanIso = planIso,
                        DueIso = dueIso,
                        ReminderIso = reminderIso,
                        RemindOffsetMin = remOff,
                        DurationMin = dur,
                        Priority = prio,
                        TagNames = tags.Take(8).ToList(),
                        Subtasks = subs.Take(10).ToList()
                    });
                }

                return outList.Count > 0 ? outList : null;
            }
            catch
            {
                return null;
            }
        }

        public static List<DecomposeStepItem>? DecodeDecomposeJson(string rawText)
        {
            try
            {
                using var doc = JsonDocument.Parse(ExtractCleanJson(rawText));
                if (!doc.RootElement.TryGetProperty("steps", out var arr) || arr.ValueKind != JsonValueKind.Array)
                    return null;

                var list = new List<DecomposeStepItem>();
                foreach (var row in arr.EnumerateArray().Take(8))
                {
                    if (row.ValueKind != JsonValueKind.Object) continue;
                    string title = row.TryGetProperty("title", out var tEl) && tEl.ValueKind == JsonValueKind.String
                        ? tEl.GetString()?.Trim() ?? ""
                        : "";
                    if (string.IsNullOrEmpty(title)) continue;
                    int? dur = row.TryGetProperty("duration_min", out var dEl) && dEl.ValueKind == JsonValueKind.Number && dEl.TryGetInt32(out int dv) && dv is >= 5 and <= 720
                        ? dv
                        : null;
                    list.Add(new DecomposeStepItem { Title = title, DurationMin = dur });
                }
                return list.Count > 0 ? list : null;
            }
            catch
            {
                return null;
            }
        }

        public static List<DailyPlanSlot>? DecodeDailyPlanJson(string rawText, ISet<int> validTaskIds)
        {
            try
            {
                using var doc = JsonDocument.Parse(ExtractCleanJson(rawText));
                JsonElement arr;
                if (!doc.RootElement.TryGetProperty("slots", out arr))
                {
                    if (!doc.RootElement.TryGetProperty("plan", out var planObj) ||
                        planObj.ValueKind != JsonValueKind.Object ||
                        !planObj.TryGetProperty("slots", out arr))
                        return null;
                }
                if (arr.ValueKind != JsonValueKind.Array) return null;

                var list = new List<DailyPlanSlot>();
                foreach (var row in arr.EnumerateArray().Take(20))
                {
                    if (row.ValueKind != JsonValueKind.Object) continue;
                    string title = row.TryGetProperty("title", out var tEl) && tEl.ValueKind == JsonValueKind.String ? tEl.GetString()?.Trim() ?? "" : "";
                    var s = row.TryGetProperty("start", out var sEl) && sEl.ValueKind == JsonValueKind.String ? ParseHm(sEl.GetString()) : null;
                    var e = row.TryGetProperty("end", out var eEl) && eEl.ValueKind == JsonValueKind.String ? ParseHm(eEl.GetString()) : null;
                    if (string.IsNullOrEmpty(title) || !s.HasValue || !e.HasValue) continue;

                    int? safeId = row.TryGetProperty("task_id", out var idEl) && idEl.ValueKind == JsonValueKind.Number && idEl.TryGetInt32(out int tid) && validTaskIds.Contains(tid)
                        ? tid
                        : null;
                    string reason = row.TryGetProperty("reason", out var rEl) && rEl.ValueKind == JsonValueKind.String ? rEl.GetString()?.Trim() ?? "" : "";

                    list.Add(new DailyPlanSlot
                    {
                        Selected = safeId.HasValue,
                        TaskId = safeId,
                        Title = title,
                        StartHm = $"{s.Value.H:D2}:{s.Value.M:D2}",
                        EndHm = $"{e.Value.H:D2}:{e.Value.M:D2}",
                        Reason = reason
                    });
                }
                return list.Count > 0 ? list : null;
            }
            catch
            {
                return null;
            }
        }

        private static (int H, int M)? ParseHm(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            var parts = raw.Trim().Split(':');
            if (parts.Length < 2 || !int.TryParse(parts[0], out int h) || !int.TryParse(parts[1], out int m))
                return null;
            return (h is >= 0 and <= 23 && m is >= 0 and <= 59) ? (h, m) : null;
        }

        private static FruitKind? MatchFruitHint(string? hint, IReadOnlyList<TaskList> lists)
        {
            if (string.IsNullOrWhiteSpace(hint)) return null;
            string h = hint.Trim().ToLowerInvariant();
            if (h.Contains("tanghulu") || h.Contains("糖葫芦") || h.Contains("项目")) return FruitKind.Tanghulu;
            if (h.Contains("tennis") || h.Contains("网球") || h.Contains("循环")) return FruitKind.Tennis;
            if (h.Contains("bread") || h.Contains("面包") || h.Contains("日常")) return FruitKind.Bread;
            if (h.Contains("lemon") || h.Contains("柠檬")) return FruitKind.Lemon;
            return lists.FirstOrDefault(l => l.Name.Contains(h, StringComparison.OrdinalIgnoreCase))?.Kind.ToFruit();
        }

        private static int? MatchListId(string? hint, FruitKind? fruit, IReadOnlyList<TaskList> lists)
        {
            if (!string.IsNullOrWhiteSpace(hint))
            {
                var direct = lists.FirstOrDefault(l => l.Name == hint || l.ShortName == hint);
                if (direct != null) return direct.Id;
            }
            if (fruit.HasValue)
                return lists.FirstOrDefault(l => l.Kind.ToFruit() == fruit.Value)?.Id;
            return null;
        }

        private static bool CanUseDirectLlm(AiProviderConfig config, string? apiKey)
        {
            if (!config.Enabled) return false;
            string baseUrl = (config.BaseUrl ?? "").Trim();
            string model = (config.Model ?? "").Trim();
            if (string.IsNullOrEmpty(baseUrl) || string.IsNullOrEmpty(model)) return false;
            if (config.Preset == AiProviderPreset.LocalOllama ||
                baseUrl.Contains("127.0.0.1", StringComparison.Ordinal) ||
                baseUrl.Contains("localhost", StringComparison.OrdinalIgnoreCase))
                return true;
            return !string.IsNullOrWhiteSpace(apiKey);
        }

        private async Task<string> CallDirectLlmAsync(
            AiProviderConfig config,
            string? apiKey,
            string systemPrompt,
            string userPrompt)
        {
            string trimmedBase = (config.BaseUrl ?? "").Trim().TrimEnd('/');
            string endpoint = config.ProtocolKind == AiProtocolKind.OpenAi
                ? (trimmedBase.EndsWith("/chat/completions", StringComparison.OrdinalIgnoreCase) ? trimmedBase : $"{trimmedBase}/chat/completions")
                : (trimmedBase.EndsWith("/messages", StringComparison.OrdinalIgnoreCase) ? trimmedBase : (trimmedBase.EndsWith("/v1", StringComparison.OrdinalIgnoreCase) ? $"{trimmedBase}/messages" : $"{trimmedBase}/v1/messages"));

            using var req = new HttpRequestMessage(HttpMethod.Post, endpoint);
            string key = (apiKey ?? "").Trim();
            JsonObject payload;

            if (config.ProtocolKind == AiProtocolKind.OpenAi)
            {
                if (!string.IsNullOrEmpty(key))
                    req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
                payload = new JsonObject
                {
                    ["model"] = config.Model,
                    ["temperature"] = config.Temperature ?? 0.2,
                    ["messages"] = new JsonArray(
                        new JsonObject { ["role"] = "system", ["content"] = systemPrompt },
                        new JsonObject { ["role"] = "user", ["content"] = userPrompt })
                };
            }
            else
            {
                req.Headers.TryAddWithoutValidation("x-api-key", key);
                req.Headers.TryAddWithoutValidation("anthropic-version", "2023-06-01");
                payload = new JsonObject
                {
                    ["model"] = config.Model,
                    ["max_tokens"] = 2048,
                    ["temperature"] = config.Temperature ?? 0.2,
                    ["system"] = systemPrompt,
                    ["messages"] = new JsonArray(new JsonObject { ["role"] = "user", ["content"] = userPrompt })
                };
            }

            req.Content = new StringContent(payload.ToJsonString(), Encoding.UTF8, "application/json");
            using var resp = await _http.SendAsync(req);
            string body = await resp.Content.ReadAsStringAsync();
            int code = (int)resp.StatusCode;

            if (code is < 200 or > 299)
            {
                string safeMsg = RedactSecrets(body, key);
                throw new InvalidOperationException(code is 401 or 403 ? "API Key 无效或未授权" : $"模型接口响应 HTTP {code}：{safeMsg}");
            }

            using var doc = JsonDocument.Parse(body);
            if (config.ProtocolKind == AiProtocolKind.OpenAi)
            {
                if (doc.RootElement.TryGetProperty("choices", out var ch) &&
                    ch.ValueKind == JsonValueKind.Array &&
                    ch.GetArrayLength() > 0 &&
                    ch[0].TryGetProperty("message", out var msg) &&
                    msg.TryGetProperty("content", out var content) &&
                    content.ValueKind == JsonValueKind.String)
                {
                    return content.GetString() ?? "";
                }
            }
            else
            {
                if (doc.RootElement.TryGetProperty("content", out var blocks) && blocks.ValueKind == JsonValueKind.Array)
                {
                    foreach (var blk in blocks.EnumerateArray())
                    {
                        if (blk.TryGetProperty("type", out var tp) && tp.GetString() == "text" &&
                            blk.TryGetProperty("text", out var txt))
                            return txt.GetString() ?? "";
                    }
                }
            }
            throw new InvalidOperationException("模型未返回有效文本内容");
        }

        public static List<ProposedTaskDraft> EnrichServerDraftsWithLocalTokens(
            List<ProposedTaskDraft> serverDrafts,
            string rawText,
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            TimeZoneInfo tz)
        {
            if (serverDrafts.Count == 0) return serverDrafts;
            var localClauses = NaturalLanguageBatchEngine.ParseBatch(rawText, lists, tags, tz);
            if (localClauses.Count == 0) return serverDrafts;

            var usedLocal = new HashSet<int>();
            for (int idx = 0; idx < serverDrafts.Count; idx++)
            {
                var draft = serverDrafts[idx];
                var srvChars = new HashSet<char>(draft.Title.ToLowerInvariant().Where(c => !char.IsWhiteSpace(c)));
                int? bestIdx = null;
                int bestScore = 0;

                for (int lIdx = 0; lIdx < localClauses.Count; lIdx++)
                {
                    if (usedLocal.Contains(lIdx)) continue;
                    var lDraft = localClauses[lIdx];
                    var locChars = new HashSet<char>(lDraft.Title.ToLowerInvariant().Where(c => !char.IsWhiteSpace(c)));
                    int overlap = srvChars.Count(c => locChars.Contains(c));
                    string? srvDay = TimeZoneHelper.Ymd(draft.PlanIso ?? draft.DueIso, tz);
                    string? locDay = TimeZoneHelper.Ymd(lDraft.PlanIso ?? lDraft.DueIso, tz);
                    bool sameDay = srvDay != null && srvDay == locDay;
                    int score = overlap * 3 + (sameDay ? 4 : 0) + (lIdx == idx ? 2 : 0);
                    if (score > bestScore && (overlap >= 2 || (serverDrafts.Count == localClauses.Count && lIdx == idx)))
                    {
                        bestScore = score;
                        bestIdx = lIdx;
                    }
                }

                if (!bestIdx.HasValue) continue;
                usedLocal.Add(bestIdx.Value);
                var local = localClauses[bestIdx.Value];

                if (TimeZoneHelper.ParseIso(local.PlanIso ?? local.DueIso, tz) is DateTimeOffset locDt)
                {
                    var lwp = TimeZoneHelper.GetWallParts(locDt, tz);
                    bool hasExplicitLocalClock = !(lwp.Hour == 0 && lwp.Minute == 0);
                    if (hasExplicitLocalClock)
                    {
                        if (draft.PlanIso != null &&
                            TimeZoneHelper.Ymd(draft.PlanIso, tz) is string pYmd &&
                            TimeZoneHelper.ParseYmd(pYmd) is var (py, pm, pd) &&
                            TimeZoneHelper.Hm(draft.PlanIso, tz) == "09:00")
                        {
                            draft.PlanIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(py, pm, pd, lwp.Hour, lwp.Minute, 0, tz));
                        }
                        else if (draft.DueIso != null &&
                                 TimeZoneHelper.Ymd(draft.DueIso, tz) is string dYmd &&
                                 TimeZoneHelper.ParseYmd(dYmd) is var (dy, dm, dd) &&
                                 TimeZoneHelper.Hm(draft.DueIso, tz) == "18:00")
                        {
                            draft.DueIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(dy, dm, dd, lwp.Hour, lwp.Minute, 0, tz));
                        }
                        else if (draft.PlanIso == null && draft.DueIso == null)
                        {
                            draft.PlanIso = local.PlanIso ?? local.DueIso;
                        }
                    }
                }

                if (!draft.RemindOffsetMin.HasValue && local.RemindOffsetMin.HasValue)
                {
                    draft.RemindOffsetMin = local.RemindOffsetMin;
                    if (TimeZoneHelper.ParseIso(draft.PlanIso ?? draft.DueIso, tz) is DateTimeOffset anchorDt)
                        draft.ReminderIso = TimeZoneHelper.FormatIso(anchorDt.AddMinutes(-local.RemindOffsetMin.Value));
                    else
                        draft.ReminderIso = local.ReminderIso;
                }
                else if (draft.ReminderIso == null && local.ReminderIso != null)
                {
                    draft.ReminderIso = local.ReminderIso;
                }
            }

            return serverDrafts;
        }

        private async Task<List<ProposedTaskDraft>?> CallServerParseBatchAsync(
            AuthSession session,
            string rawText,
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            TimeZoneInfo tz)
        {
            var payload = new JsonObject { ["text"] = rawText };
            string body = await PostToGuoQianServerAsync(session, "/ai/parse-batch", payload);
            var decoded = DecodeLlmTasksJson(body, lists, tz);
            return decoded != null ? EnrichServerDraftsWithLocalTokens(decoded, rawText, lists, tags, tz) : null;
        }

        private async Task<List<DecomposeStepItem>?> CallServerDecomposeAsync(
            AuthSession session,
            int? taskId,
            string title,
            string notes)
        {
            var payload = new JsonObject { ["title"] = title, ["notes"] = notes };
            if (taskId is > 0) payload["task_id"] = taskId.Value;
            string body = await PostToGuoQianServerAsync(session, "/ai/decompose", payload);
            return DecodeDecomposeJson(body);
        }

        private async Task<List<DailyPlanSlot>?> CallServerDailyPlanAsync(AuthSession session, string dateYmd)
        {
            var payload = new JsonObject { ["date"] = dateYmd };
            string body = await PostToGuoQianServerAsync(session, "/ai/daily-plan", payload);
            using var doc = JsonDocument.Parse(body);
            if (!doc.RootElement.TryGetProperty("plan", out var plan) ||
                !plan.TryGetProperty("slots", out var arr) ||
                arr.ValueKind != JsonValueKind.Array)
                return null;

            var outList = new List<DailyPlanSlot>();
            foreach (var row in arr.EnumerateArray())
            {
                string title = row.TryGetProperty("title", out var tEl) ? tEl.GetString() ?? "" : "";
                string start = row.TryGetProperty("start", out var sEl) ? sEl.GetString() ?? "" : "";
                string end = row.TryGetProperty("end", out var eEl) ? eEl.GetString() ?? "" : "";
                if (string.IsNullOrEmpty(title) || string.IsNullOrEmpty(start)) continue;
                int? tid = row.TryGetProperty("task_id", out var iEl) && iEl.ValueKind == JsonValueKind.Number && iEl.TryGetInt32(out int v) ? v : null;
                string reason = row.TryGetProperty("reason", out var rEl) ? rEl.GetString() ?? "" : "";
                outList.Add(new DailyPlanSlot { Selected = tid.HasValue, TaskId = tid, Title = title, StartHm = start, EndHm = end, Reason = reason });
            }
            return outList;
        }

        private async Task<string> PostToGuoQianServerAsync(AuthSession session, string path, JsonObject payload)
        {
            using var req = new HttpRequestMessage(HttpMethod.Post, session.Origin + "/api/v1" + path);
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", session.Token);
            req.Headers.TryAddWithoutValidation("x-gq-user", session.User.Id.ToString());
            req.Content = new StringContent(payload.ToJsonString(), Encoding.UTF8, "application/json");
            using var resp = await _http.SendAsync(req);
            string respBody = await resp.Content.ReadAsStringAsync();
            int status = (int)resp.StatusCode;
            if (status is >= 300 and <= 399)
                throw new InvalidOperationException($"拒绝重定向 HTTP {status}");
            if (!resp.IsSuccessStatusCode)
            {
                try
                {
                    using var doc = JsonDocument.Parse(respBody);
                    if (doc.RootElement.TryGetProperty("error", out var errEl) && errEl.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(errEl.GetString()))
                        throw new InvalidOperationException(RedactSecrets(errEl.GetString()!));
                }
                catch (InvalidOperationException) { throw; }
                catch { }
                throw new InvalidOperationException($"HTTP {status}");
            }
            return respBody;
        }
    }
}
