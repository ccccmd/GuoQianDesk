using System;
using System.Collections.Generic;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Storage;
using GuoQianDesk.Core.Time;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Core.Sync
{
    /// <summary>
    /// 单机本地数据一键拓扑合并上云服务（与 macOS `CloudMergeService.swift` 1:1 同构）：
    /// - 已合并或远端同名父任务保留 `localParentToRemoteId` 映射，确保二次新增子任务准确挂入原父任务；
    /// - 仅对服务端确认 `Ok == true` 的条目记录合并指纹。
    /// </summary>
    public static class CloudMergeService
    {
        public sealed record MergeReport(
            int CreatedLists,
            int PushedTasks,
            int SkippedAlreadyMerged,
            int FailedCount = 0,
            string? FirstError = null
        );

        public static async Task<MergeReport> MergeStandaloneIntoCloudAsync(
            LocalTaskRepository standaloneRepo,
            GuoQianApiClient apiClient,
            AuthSession session)
        {
            var tz = TimeZoneHelper.Resolve(session.User.Timezone);
            var today = TimeZoneHelper.TodayKey(tz);

            var localLists = standaloneRepo.FetchLists(today, tz);
            var localTasks = standaloneRepo.FetchAllActiveTasks();

            var remoteBaseline = await apiClient.FetchBaselineAsync(session);
            var remoteLists = new List<TaskList>(remoteBaseline.Lists);

            var listIdMap = new Dictionary<int, int>();
            int createdListsCount = 0;

            foreach (var lList in localLists)
            {
                if (lList.Kind != ListKind.Custom && lList.Kind != ListKind.None)
                {
                    var match = remoteLists.FirstOrDefault(r => r.Kind == lList.Kind);
                    if (match != null) listIdMap[lList.Id] = match.Id;
                }
                else if (lList.Kind == ListKind.Custom)
                {
                    var match = remoteLists.FirstOrDefault(r => r.Kind == ListKind.Custom && r.Name == lList.Name);
                    if (match != null)
                    {
                        listIdMap[lList.Id] = match.Id;
                    }
                    else
                    {
                        var created = await apiClient.CreateListAsync(session, lList.Name, lList.Color);
                        remoteLists.Add(created);
                        listIdMap[lList.Id] = created.Id;
                        createdListsCount++;
                    }
                }
            }

            var remoteTopSigToId = new Dictionary<string, int>();
            foreach (var r in remoteBaseline.Tasks.Where(x => x.ParentId == null))
            {
                var sig = $"{r.Title}|{(r.List?.Kind ?? ListKind.None).ToWireValue()}|{r.DueAt ?? ""}|{r.PlanAt ?? ""}";
                remoteTopSigToId.TryAdd(sig, r.Id);
            }

            var topById = localTasks.Where(t => !t.ParentId.HasValue).ToDictionary(t => t.Id, t => t);
            var orderedTop = new List<TaskItem>();
            var emittedTop = new HashSet<int>();
            var visitingTop = new HashSet<int>();
            void EmitTopTask(TaskItem t)
            {
                if (emittedTop.Contains(t.Id) || visitingTop.Contains(t.Id)) return;
                visitingTop.Add(t.Id);
                if (t.PrevId is int prev && topById.TryGetValue(prev, out var pred))
                    EmitTopTask(pred);
                visitingTop.Remove(t.Id);
                emittedTop.Add(t.Id);
                orderedTop.Add(t);
            }
            foreach (var topTask in localTasks.Where(t => !t.ParentId.HasValue).OrderBy(t => t.Id))
                EmitTopTask(topTask);
            var orderedLocal = orderedTop
                .Concat(localTasks.Where(t => t.ParentId.HasValue).OrderBy(t => t.Id))
                .ToList();

            var mutations = new List<MutationItem>();
            var verifiedFingerprints = new List<(string Fingerprint, int? RemoteEntityId)>();
            var mutIdToInfo = new Dictionary<string, (int LocalId, string TempId, string Fingerprint)>();
            var localIdToTempId = new Dictionary<int, string>();
            var localParentToRemoteId = new Dictionary<int, int>();
            int skipped = 0;

            foreach (var task in orderedLocal)
            {
                var fp = Sha256Hex($"acct:{session.Origin}:{session.User.Id}:localtask:{task.Id}:{task.Title}");
                var sig = $"{task.Title}|{(task.List?.Kind ?? ListKind.None).ToWireValue()}|{task.DueAt ?? ""}|{task.PlanAt ?? ""}";

                var fpRec = standaloneRepo.MergedRemoteId(fp);
                if (fpRec.Exists)
                {
                    if (fpRec.RemoteId.HasValue)
                    {
                        localParentToRemoteId[task.Id] = fpRec.RemoteId.Value;
                    }
                    else if (task.ParentId == null && remoteTopSigToId.TryGetValue(sig, out int rid))
                    {
                        localParentToRemoteId[task.Id] = rid;
                        verifiedFingerprints.Add((fp, rid));
                    }
                    skipped++;
                    continue;
                }

                if (task.ParentId == null && remoteTopSigToId.TryGetValue(sig, out int existingRemoteId))
                {
                    localParentToRemoteId[task.Id] = existingRemoteId;
                    verifiedFingerprints.Add((fp, existingRemoteId));
                    skipped++;
                    continue;
                }

                var tempId = $"merge_{session.User.Id}_{task.Id}";
                localIdToTempId[task.Id] = tempId;

                var safeBucket = (task.Recur != null || task.DueAt != null || task.PlanAt != null)
                    ? "active"
                    : task.Bucket.ToString().ToLowerInvariant();

                var payload = new JsonObject
                {
                    ["title"] = task.Title,
                    ["priority"] = task.Priority,
                    ["bucket"] = safeBucket
                };
                if (!string.IsNullOrEmpty(task.Notes)) payload["notes"] = task.Notes;
                if (task.ListId.HasValue && listIdMap.TryGetValue(task.ListId.Value, out int mappedLid))
                    payload["list_id"] = mappedLid;

                if (task.ParentId is int pid)
                {
                    if (localIdToTempId.TryGetValue(pid, out var parentTemp))
                        payload["parent_id"] = parentTemp;
                    else if (localParentToRemoteId.TryGetValue(pid, out int remotePid))
                        payload["parent_id"] = remotePid;
                }
                if (!task.ParentId.HasValue && task.PrevId is int prevId)
                {
                    if (localParentToRemoteId.TryGetValue(prevId, out int remotePrev))
                        payload["prev_id"] = remotePrev;
                    else if (localIdToTempId.TryGetValue(prevId, out var prevTemp))
                        payload["prev_id"] = prevTemp;
                }

                if (task.DueAt != null) payload["due_at"] = task.DueAt;
                if (task.PlanAt != null) payload["plan_at"] = task.PlanAt;
                if (task.ReminderAt != null) payload["reminder_at"] = task.ReminderAt;
                if (task.RemindOffsetMin.HasValue) payload["remind_offset_min"] = task.RemindOffsetMin.Value;
                if (task.DurationMin.HasValue) payload["duration_min"] = task.DurationMin.Value;

                if (task.Recur != null)
                {
                    var rCopy = task.Recur.Clone();
                    rCopy.Anchor = null;
                    payload["recur"] = JsonSerializer.SerializeToNode(rCopy);
                }
                if (task.Tags.Count > 0)
                {
                    var tagArr = new JsonArray();
                    foreach (var tg in task.Tags) tagArr.Add(tg.Name);
                    payload["tag_names"] = tagArr;
                }

                var createMutId = $"m_create_{fp.Substring(0, 24)}";
                mutIdToInfo[createMutId] = (task.Id, tempId, fp);
                mutations.Add(new MutationItem
                {
                    MutationId = createMutId,
                    Op = MutationOp.TaskCreate,
                    TempId = tempId,
                    Payload = payload
                });

                if (task.Status == TaskStatus.Done && task.Recur == null)
                {
                    mutations.Add(new MutationItem
                    {
                        MutationId = $"m_done_{fp.Substring(0, 24)}",
                        Op = MutationOp.TaskComplete,
                        TargetId = TargetRef.FromTemp(tempId),
                        Payload = new JsonObject()
                    });
                }
            }

            var crossBatchIdMap = new Dictionary<string, int>();
            int pushedTaskCount = 0;
            int failedCount = 0;
            string? firstError = null;

            for (int idx = 0; idx < mutations.Count; idx += 80)
            {
                var slice = mutations.Skip(idx).Take(80).Select(m => m.Rewritten(crossBatchIdMap)).ToList();
                var resp = await apiClient.SyncPushAsync(session, slice);
                foreach (var (k, v) in resp.IdMap)
                    crossBatchIdMap[k] = v;

                foreach (var res in resp.Results.Where(r => r.MutationId.StartsWith("m_create_", StringComparison.Ordinal)))
                {
                    if (res.Ok)
                    {
                        pushedTaskCount++;
                        if (mutIdToInfo.TryGetValue(res.MutationId, out var info))
                        {
                            int? rid = res.EntityId ?? (crossBatchIdMap.TryGetValue(info.TempId, out int mapped) ? mapped : null);
                            if (rid.HasValue) localParentToRemoteId[info.LocalId] = rid.Value;
                            verifiedFingerprints.Add((info.Fingerprint, rid));
                        }
                    }
                    else
                    {
                        failedCount++;
                        firstError ??= res.Error ?? $"合并校验未通过（HTTP {res.Status}）";
                    }
                }
            }

            if (verifiedFingerprints.Count > 0)
                standaloneRepo.MarkMergedFingerprints(verifiedFingerprints);

            return new MergeReport(createdListsCount, pushedTaskCount, skipped, failedCount, firstError);
        }

        private static string Sha256Hex(string text)
        {
            var hash = SHA256.HashData(Encoding.UTF8.GetBytes(text));
            return Convert.ToHexString(hash).ToLowerInvariant();
        }
    }
}
