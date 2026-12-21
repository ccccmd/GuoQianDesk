using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Threading;
using System.Threading.Tasks;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Core.Sync
{
    /// <summary>
    /// 果签 REST API v1 原生网络客户端（与 macOS `GuoQianAPIClient.swift` 100% 同构）：
    /// - 拒绝自动跟随 HTTP 302/307 重定向（`AllowAutoRedirect = false`）；
    /// - 公网强制 HTTPS，局域网 / Tailscale `100.64.x.x` 按开关支持 HTTP；
    /// - 精确区分 `session_expired` 与 `invalid_credentials`；
    /// - `FetchBaselineAsync` 绝不让当日循环打卡投影覆写 `pending` 循环母任务。
    /// </summary>
    public sealed class GuoQianApiClient
    {
        public sealed class ApiException : Exception
        {
            public int Status { get; }
            public string? Code { get; }
            public bool IsSessionExpired => Status == 401 && Code != "invalid_credentials";

            public ApiException(string message, int status, string? code = null) : base(message)
            {
                Status = status;
                Code = code;
            }
        }

        public sealed class HealthResponse
        {
            [JsonPropertyName("ok")] public bool Ok { get; set; }
            [JsonPropertyName("version")] public string? Version { get; set; }
            [JsonPropertyName("commit")] public string? Commit { get; set; }
        }

        public sealed class AuthResponse
        {
            [JsonPropertyName("token")] public string Token { get; set; } = "";
            [JsonPropertyName("user")] public StoredUser User { get; set; } = new();
        }

        public sealed record BaselineSnapshot(
            List<TaskList> Lists,
            List<TaskTag> Tags,
            List<TaskItem> Tasks,
            List<CompletionLogItem> TodayRecurringCompletions,
            bool Truncated,
            List<RemoteCalendarSubscription>? CalendarSubscriptions = null
        );

        private sealed class ListsEnvelope
        {
            [JsonPropertyName("lists")] public List<TaskList> Lists { get; set; } = new();
        }

        private sealed class TagsEnvelope
        {
            [JsonPropertyName("tags")] public List<TaskTag> Tags { get; set; } = new();
        }

        private sealed class TasksEnvelope
        {
            [JsonPropertyName("tasks")] public List<TaskItem> Tasks { get; set; } = new();
            [JsonPropertyName("truncated")] public bool? Truncated { get; set; }
        }

        private sealed class ListCreatedEnvelope
        {
            [JsonPropertyName("list")] public TaskList List { get; set; } = new();
        }

        private sealed class TaskEnvelope
        {
            [JsonPropertyName("task")] public TaskItem Task { get; set; } = new();
        }

        private sealed class CalSubsEnvelope
        {
            [JsonPropertyName("subs")] public List<RemoteCalendarSubscription> Subs { get; set; } = new();
        }

        private sealed class CalSubCreatedEnvelope
        {
            [JsonPropertyName("sub")] public RemoteCalendarSubscription Sub { get; set; } = new();
        }

        private sealed class ErrorEnvelope
        {
            [JsonPropertyName("error")] public string? Error { get; set; }
            [JsonPropertyName("code")] public string? Code { get; set; }
        }

        private readonly HttpClient _http;

        public GuoQianApiClient()
        {
            var handler = new SocketsHttpHandler
            {
                AllowAutoRedirect = false,
                ConnectTimeout = TimeSpan.FromSeconds(15),
                PooledConnectionLifetime = TimeSpan.FromMinutes(2)
            };
            _http = new HttpClient(handler)
            {
                Timeout = TimeSpan.FromSeconds(25)
            };
        }

        public static bool IsPrivateNetworkHost(string host)
        {
            var h = host.Trim().ToLowerInvariant();
            if (h is "localhost" or "127.0.0.1" or "::1" or "[::1]" || h.EndsWith(".local", StringComparison.Ordinal))
                return true;

            var parts = h.Split('.');
            if (parts.Length != 4) return false;
            int[] nums = new int[4];
            for (int i = 0; i < 4; i++)
            {
                if (!int.TryParse(parts[i], out nums[i]) || nums[i] < 0 || nums[i] > 255)
                    return false;
            }
            if (nums[0] == 10) return true;
            if (nums[0] == 192 && nums[1] == 168) return true;
            if (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31) return true;
            if (nums[0] == 100 && nums[1] >= 64 && nums[1] <= 127) return true; // Tailscale CGNAT
            return false;
        }

        public static string NormalizeOrigin(string raw, bool allowPrivateHttp)
        {
            var trimmed = raw.Trim();
            if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri) || string.IsNullOrEmpty(uri.Host))
                throw new ApiException("请填写完整的果签服务地址，例如 https://todo.example.com", 0);

            if (!string.IsNullOrEmpty(uri.UserInfo) || !string.IsNullOrEmpty(uri.Query) || !string.IsNullOrEmpty(uri.Fragment))
                throw new ApiException("服务地址只填写协议、主机端口和部署路径", 0);

            var scheme = uri.Scheme.ToLowerInvariant();
            bool isLocal = IsPrivateNetworkHost(uri.Host);
            if (scheme != "https")
            {
                if (scheme == "http" && isLocal)
                {
                    if (!allowPrivateHttp && uri.Host != "127.0.0.1" && !string.Equals(uri.Host, "localhost", StringComparison.OrdinalIgnoreCase))
                        throw new ApiException("局域网/组网 HTTP 地址请勾选「允许局域网自托管 HTTP」或改用 HTTPS", 0);
                }
                else
                {
                    throw new ApiException("公网服务必须使用 HTTPS 地址以保护账号安全", 0);
                }
            }

            var portPart = uri.IsDefaultPort ? "" : $":{uri.Port}";
            var path = uri.AbsolutePath.TrimEnd('/');
            if (path.EndsWith("/api/v1", StringComparison.OrdinalIgnoreCase))
                path = path.Substring(0, path.Length - "/api/v1".Length);

            return $"{scheme}://{uri.Host}{portPart}{path}";
        }

        public async Task<(HealthResponse Health, int LatencyMs)> CheckHealthAsync(string origin, CancellationToken ct = default)
        {
            var sw = Stopwatch.StartNew();
            var resp = await RequestAsync<HealthResponse>(origin, "/health", HttpMethod.Get, null, null, null, ct);
            sw.Stop();
            return (resp, Math.Max(1, (int)sw.ElapsedMilliseconds));
        }

        public Task<AuthResponse> LoginAsync(string origin, string username, string password, CancellationToken ct = default)
            => RequestAsync<AuthResponse>(origin, "/auth/login", HttpMethod.Post, new { username, password }, null, null, ct);

        public Task<AuthResponse> RegisterAsync(string origin, string username, string password, CancellationToken ct = default)
            => RequestAsync<AuthResponse>(origin, "/auth/register", HttpMethod.Post, new { username, password }, null, null, ct);

        public async Task<WorkspaceStateResponse> FetchWorkspaceStateAsync(AuthSession session, CancellationToken ct = default)
        {
            var state = await RequestAsync<WorkspaceStateResponse>(session.Origin, "/workspace/state", HttpMethod.Get, null, session.Token, session.User.Id, ct);
            if (state.ProtocolVersion != 1 || state.User.Id != session.User.Id)
                throw new ApiException("服务端协议版本不匹配，请升级果签服务端", 426);
            return state;
        }

        public async Task<BaselineSnapshot> FetchBaselineAsync(AuthSession session, CancellationToken ct = default)
        {
            var listsTask = RequestAsync<ListsEnvelope>(session.Origin, "/lists", HttpMethod.Get, null, session.Token, session.User.Id, ct);
            var tagsTask = RequestAsync<TagsEnvelope>(session.Origin, "/tags", HttpMethod.Get, null, session.Token, session.User.Id, ct);
            var allTask = RequestAsync<TasksEnvelope>(session.Origin, "/tasks?scope=all", HttpMethod.Get, null, session.Token, session.User.Id, ct);
            var pendingTask = RequestAsync<TasksEnvelope>(session.Origin, "/tasks?scope=all&status=pending", HttpMethod.Get, null, session.Token, session.User.Id, ct);
            var todayTask = RequestAsync<TasksEnvelope>(session.Origin, "/tasks?scope=today", HttpMethod.Get, null, session.Token, session.User.Id, ct);

            await Task.WhenAll(listsTask, tagsTask, allTask, pendingTask, todayTask);

            List<RemoteCalendarSubscription>? calSubs = null;
            try
            {
                var csEnv = await RequestAsync<CalSubsEnvelope>(session.Origin, "/cal-subs", HttpMethod.Get, null, session.Token, session.User.Id, ct);
                calSubs = csEnv.Subs;
            }
            catch { }

            var mergedById = new Dictionary<int, TaskItem>();
            foreach (var t in allTask.Result.Tasks) mergedById[t.Id] = t;
            foreach (var t in pendingTask.Result.Tasks) mergedById[t.Id] = t;

            var todayRecurringCompletions = new List<CompletionLogItem>();
            foreach (var t in todayTask.Result.Tasks)
            {
                if (t.Status == TaskStatus.Done &&
                    (t.Recur != null || (mergedById.TryGetValue(t.Id, out var existing) && existing.Status == TaskStatus.Pending)))
                {
                    todayRecurringCompletions.Add(new CompletionLogItem
                    {
                        Id = 0,
                        TaskId = t.Id,
                        TaskTitle = t.Title,
                        ListKind = t.List?.Kind ?? ListKind.None,
                        CompletedAt = t.CompletedAt ?? TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow),
                        PreviousDueAt = t.DueAt
                    });
                }
                else
                {
                    mergedById[t.Id] = t;
                }
            }

            var parentsWithSubs = mergedById.Values.Where(t => t.Subtasks.Total > 0).Select(t => t.Id).ToList();
            for (int offset = 0; offset < parentsWithSubs.Count; offset += 6)
            {
                var slice = parentsWithSubs.Skip(offset).Take(6).ToList();
                var batch = slice.Select(pid =>
                    RequestAsync<TasksEnvelope>(session.Origin, $"/tasks?parent_id={pid}", HttpMethod.Get, null, session.Token, session.User.Id, ct));
                var responses = await Task.WhenAll(batch);
                foreach (var env in responses)
                {
                    foreach (var sub in env.Tasks)
                        mergedById[sub.Id] = sub;
                }
            }

            return new BaselineSnapshot(
                listsTask.Result.Lists,
                tagsTask.Result.Tags,
                mergedById.Values.ToList(),
                todayRecurringCompletions,
                pendingTask.Result.Truncated == true,
                calSubs
            );
        }

        public async Task<RemoteCalendarSubscription> CreateCalendarSubscriptionAsync(
            AuthSession session,
            string url,
            string name,
            string color,
            CancellationToken ct = default)
        {
            var env = await RequestAsync<CalSubCreatedEnvelope>(session.Origin, "/cal-subs", HttpMethod.Post, new { url, name, color }, session.Token, session.User.Id, ct);
            return env.Sub;
        }

        public async Task DeleteCalendarSubscriptionAsync(AuthSession session, int remoteId, CancellationToken ct = default)
        {
            using var req = new HttpRequestMessage(HttpMethod.Delete, $"{session.Origin}/api/v1/cal-subs/{remoteId}");
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", session.Token);
            req.Headers.TryAddWithoutValidation("x-gq-user", session.User.Id.ToString());
            using var resp = await _http.SendAsync(req, ct);
        }

        public async Task<TaskList> CreateListAsync(AuthSession session, string name, string color, CancellationToken ct = default)
        {
            var env = await RequestAsync<ListCreatedEnvelope>(session.Origin, "/lists", HttpMethod.Post, new { name, color }, session.Token, session.User.Id, ct);
            return env.List;
        }

        public async Task<TaskItem> PatchTaskNotesAsync(AuthSession session, int taskId, string notes, CancellationToken ct = default)
        {
            var env = await RequestAsync<TaskEnvelope>(session.Origin, $"/tasks/{taskId}", HttpMethod.Patch, new { notes }, session.Token, session.User.Id, ct);
            return env.Task;
        }

        public async Task<TaskItem> RestoreTaskAsync(AuthSession session, int taskId, CancellationToken ct = default)
        {
            var env = await RequestAsync<TaskEnvelope>(session.Origin, $"/tasks/{taskId}/restore", HttpMethod.Post, new { }, session.Token, session.User.Id, ct);
            return env.Task;
        }

        public async Task ReorderTasksAsync(AuthSession session, IReadOnlyList<int> ids, CancellationToken ct = default)
        {
            var positiveIds = ids.Where(x => x > 0).ToList();
            if (positiveIds.Count == 0) return;
            await RequestAsync<JsonObject>(session.Origin, "/tasks/reorder", HttpMethod.Patch, new { ids = positiveIds }, session.Token, session.User.Id, ct);
        }

        public Task<SyncPullResponse> SyncPullAsync(AuthSession session, int? epoch, int? sinceSeq, CancellationToken ct = default)
        {
            var qs = (epoch.HasValue && sinceSeq.HasValue) ? $"?epoch={epoch.Value}&since_seq={sinceSeq.Value}" : "";
            return RequestAsync<SyncPullResponse>(session.Origin, "/sync/pull" + qs, HttpMethod.Get, null, session.Token, session.User.Id, ct);
        }

        public Task<SyncPushResponse> SyncPushAsync(AuthSession session, IReadOnlyList<MutationItem> mutations, CancellationToken ct = default)
            => RequestAsync<SyncPushResponse>(session.Origin, "/sync/push", HttpMethod.Post, new { mutations }, session.Token, session.User.Id, ct);

        private async Task<T> RequestAsync<T>(
            string origin,
            string path,
            HttpMethod method,
            object? body,
            string? token,
            int? userId,
            CancellationToken ct)
        {
            using var req = new HttpRequestMessage(method, origin + "/api/v1" + path);
            req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
            if (!string.IsNullOrEmpty(token))
                req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            if (userId.HasValue)
                req.Headers.TryAddWithoutValidation("x-gq-user", userId.Value.ToString());
            if (body != null)
            {
                var json = JsonSerializer.Serialize(body);
                req.Content = new StringContent(json, Encoding.UTF8, "application/json");
            }

            HttpResponseMessage resp;
            string respBody;
            try
            {
                resp = await _http.SendAsync(req, ct);
                respBody = await resp.Content.ReadAsStringAsync(ct);
            }
            catch (TaskCanceledException) when (!ct.IsCancellationRequested)
            {
                throw new ApiException("连接果签服务超时，请检查网络或服务端口是否可达", 0);
            }
            catch (HttpRequestException ex)
            {
                var msg = ex.InnerException is SocketException se
                    ? $"无法连接果签服务（Socket {se.SocketErrorCode}），请检查服务是否已启动"
                    : $"无法连接果签服务：{ex.Message}";
                throw new ApiException(msg, 0);
            }

            int code = (int)resp.StatusCode;
            if (code is >= 300 and <= 399)
            {
                resp.Dispose();
                throw new ApiException($"安全拦截：拒绝服务端重定向响应（HTTP {code}）", code);
            }

            if (code is < 200 or > 299)
            {
                ErrorEnvelope? err = null;
                try { err = JsonSerializer.Deserialize<ErrorEnvelope>(respBody); } catch { }
                resp.Dispose();
                throw new ApiException(err?.Error ?? $"请求失败（HTTP {code}）", code, err?.Code);
            }

            resp.Dispose();
            return JsonSerializer.Deserialize<T>(respBody)
                   ?? throw new ApiException("解析服务端响应失败", 502);
        }
    }

    /// <summary>
    /// GitHub 多版本更新检测器（统一跟踪 `ccccmd/GuoQianDesk` 双平台 Release）。
    /// </summary>
    public static class GitHubReleaseChecker
    {
        public const string RepoSlug = "ccccmd/GuoQianDesk";

        public sealed record ReleaseInfo(string TagName, string Name, string HtmlUrl);

        public static async Task<(ReleaseInfo Latest, bool HasNewer)> CheckLatestAsync(string currentVersion)
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(12) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("GuoQianDesk-Windows");
            var raw = await http.GetStringAsync($"https://api.github.com/repos/{RepoSlug}/releases/latest");
            using var doc = JsonDocument.Parse(raw);
            var tag = doc.RootElement.GetProperty("tag_name").GetString() ?? "v2.0.0";
            var name = doc.RootElement.TryGetProperty("name", out var nEl) ? (nEl.GetString() ?? tag) : tag;
            var url = doc.RootElement.GetProperty("html_url").GetString() ?? $"https://github.com/{RepoSlug}/releases";
            return (new ReleaseInfo(tag, name, url), CompareSemver(tag, currentVersion));
        }

        public static bool CompareSemver(string candidate, string current)
        {
            static int[] Parse(string v)
            {
                var clean = v.Trim().TrimStart('v', 'V').Split('-')[0];
                var segs = clean.Split('.');
                int[] r = new int[3];
                for (int i = 0; i < Math.Min(3, segs.Length); i++)
                    int.TryParse(segs[i], out r[i]);
                return r;
            }
            var a = Parse(candidate);
            var b = Parse(current);
            for (int i = 0; i < 3; i++)
            {
                if (a[i] != b[i]) return a[i] > b[i];
            }
            return false;
        }
    }
}
