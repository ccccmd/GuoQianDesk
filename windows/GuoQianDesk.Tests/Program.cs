using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Text.Json.Nodes;
using System.Threading;
using Microsoft.Data.Sqlite;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Storage;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Sync;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Tests
{
    public static class Program
    {
        private static int _passed;
        private static int _failed;

        private static void Expect(bool condition, string message, [CallerLineNumber] int line = 0)
        {
            if (condition)
            {
                _passed++;
            }
            else
            {
                _failed++;
                Console.Error.WriteLine($"✗ ASSERTION FAILED [Program.cs:{line}]: {message}");
            }
        }

        private static void ExpectEqual<T>(T actual, T expected, string message, [CallerLineNumber] int line = 0)
        {
            if (EqualityComparer<T>.Default.Equals(actual, expected))
            {
                _passed++;
            }
            else
            {
                _failed++;
                Console.Error.WriteLine($"✗ ASSERTION FAILED [Program.cs:{line}]: {message} — got '{actual}', expected '{expected}'");
            }
        }

        public static int Main()
        {
            try
            {
                RunTimeZoneSuite();
                RunAlmanacAndHolidaySuite();
                RunRecurrenceSuite();
                RunQuickCaptureSuite();
                RunSqliteRepositorySuite();
                RunOutboxAndWorkspaceCoordinatorSuite();
                RunSyncProtocolVaultAndSemverSuite();
                RunVisualImpactV21Suite();
                RunShiGuangXuParityV22Suite();
                RunAuditHardeningV221Suite();
                RunUiVisualMotionV222Suite();
                RunFourFruitAteliersV23Suite();
                RunAuditHardeningV231Suite();
                RunSmoothStageAndUxInvariantsV310Suite();

                Console.WriteLine($"==> GuoQianDesk.Tests Summary: {_passed} passed, {_failed} failed.");
                return _failed == 0 ? 0 : 1;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"✗ UNHANDLED TEST EXCEPTION: {ex}");
                return 1;
            }
        }

        // =====================================================================
        // Suite 1: IANA/Windows 跨平台时区换算、全天徽标与 AGENTS.md 到期文案规矩
        // =====================================================================
        private static void RunTimeZoneSuite()
        {
            Console.WriteLine("==> [1/7] Running TimeZone, All-Day & Due Badge Suite...");
            var shanghai = TimeZoneHelper.Resolve("Asia/Shanghai");
            var la = TimeZoneHelper.Resolve("America/Los_Angeles");

            Expect(TimeZoneHelper.ParseYmd("2026-02-30") == null, "2026-02-30 should be rejected");
            Expect(TimeZoneHelper.ParseYmd("2026-12-17") != null, "2026-12-17 should be valid");

            var instant = TimeZoneHelper.ParseIso("2026-11-25T18:00:00.000Z")!.Value;
            ExpectEqual(TimeZoneHelper.GetWallParts(instant, shanghai).Ymd, "2026-11-26", "Shanghai date");
            ExpectEqual(TimeZoneHelper.GetWallParts(instant, la).Ymd, "2026-11-25", "Los Angeles date");

            // AGENTS.md 铁律：未来到期写「N 天后到期」，绝不写「还剩 N 天」
            var futureIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 26, 9, 0, 0, shanghai));
            var badge = TimeZoneHelper.DueBadgeText(futureIso, "2026-12-17", shanghai);
            ExpectEqual(badge?.Text, "9 天后到期", "Future due badge must read '9 天后到期'");
            ExpectEqual(badge?.OverdueDays ?? -1, 0, "Future due overdueDays must be 0");

            // 全天任务（00:00:00）显示「今天」而非午夜「00:00」
            var todayAllDayIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 17, 0, 0, 0, shanghai));
            var todayTimedIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 17, 14, 30, 0, shanghai));
            ExpectEqual(
                TimeZoneHelper.DueBadgeText(todayAllDayIso, "2026-12-17", shanghai)?.Text,
                "今天",
                "All-day 00:00 task displays '今天'");
            ExpectEqual(
                TimeZoneHelper.DueBadgeText(todayTimedIso, "2026-12-17", shanghai)?.Text,
                "14:30",
                "Timed today task displays '14:30'");

            var overdueIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 14, 9, 0, 0, shanghai));
            var overdueBadge = TimeZoneHelper.DueBadgeText(overdueIso, "2026-12-17", shanghai);
            ExpectEqual(overdueBadge?.Text, "逾期 3 天", "Overdue badge text");
            ExpectEqual(overdueBadge?.OverdueDays ?? 0, 3, "Overdue days count");
        }

        // =====================================================================
        // Suite 2: 二十四节气、七十二候、农历缓存与中国法定调休
        // =====================================================================
        private static void RunAlmanacAndHolidaySuite()
        {
            Console.WriteLine("==> [2/7] Running Solar Almanac Cache & CN Holiday Suite...");
            var alm = SolarAlmanac.Compute("2026-12-17");
            var almCached = SolarAlmanac.Compute("2026-12-17");
            ExpectEqual(alm, almCached, "Almanac cache returns identical snapshot");
            ExpectEqual(alm?.CurrentTerm, "大雪", "2026-12-17 falls in 大雪");
            ExpectEqual(alm?.PentadOrder, "三候", "2026-12-17 is 大雪三候");
            ExpectEqual(alm?.NextTerm, "冬至", "Next solar term after 大雪 is 冬至");
            Expect(!string.IsNullOrEmpty(alm?.LunarText), "Lunar text computed");

            var dongzhi = SolarAlmanac.ExactTermName("2026-12-22") ?? SolarAlmanac.ExactTermName("2026-12-21");
            ExpectEqual(dongzhi, "冬至", "2026 冬至 exact day");

            Expect(!CnHolidayCalendar.IsWorkday("2026-10-01"), "2026-10-01 is National Day holiday");
            Expect(CnHolidayCalendar.IsWorkday("2026-10-10"), "2026-10-10 is makeup workday");
            ExpectEqual(CnHolidayCalendar.GetBadge("2026-10-10"), CnHolidayCalendar.DayBadge.Makeup, "Makeup badge 班");
        }

        // =====================================================================
        // Suite 3: 循环推进引擎（月末 31 号 -> 2-28 -> 3-31 锚点恢复 + 法定工作日顺延）
        // =====================================================================
        private static void RunRecurrenceSuite()
        {
            Console.WriteLine("==> [3/7] Running Recurrence Engine Suite...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            var jan31 = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 1, 31, 9, 30, 0, tz));
            var rule = RecurrenceEngine.WithAnchor(new RecurRule { Freq = Freq.Monthly, Interval = 1 }, jan31);

            var febNext = RecurrenceEngine.NextOccurrence(rule, jan31, tz);
            ExpectEqual(TimeZoneHelper.Ymd(febNext, tz), "2026-02-28", "Monthly 31st clamps to Feb 28");
            ExpectEqual(TimeZoneHelper.Hm(febNext, tz), "09:30", "Preserves 09:30 wall clock");

            var marNext = RecurrenceEngine.NextOccurrence(rule, febNext!, tz);
            ExpectEqual(TimeZoneHelper.Ymd(marNext, tz), "2026-03-31", "Monthly 31st restores to Mar 31 via anchor");

            var fri = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 18, 9, 0, 0, tz));
            var workdayRule = RecurrenceEngine.WithAnchor(
                new RecurRule { Freq = Freq.Daily, Interval = 1, CalendarPolicy = CalendarPolicy.CnWorkday },
                fri);
            var monNext = RecurrenceEngine.NextOccurrence(workdayRule, fri, tz);
            ExpectEqual(TimeZoneHelper.Ymd(monNext, tz), "2026-12-21", "cn_workday skips weekend to Monday");
        }

        // =====================================================================
        // Suite 4: 一句话自然语言实时分词解析器（含全部 6 项边界回归）
        // =====================================================================
        private static void RunQuickCaptureSuite()
        {
            Console.WriteLine("==> [4/7] Running QuickCapture NLP Parser Suite (all 6 boundaries)...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            var now = TimeZoneHelper.Instant(2026, 12, 17, 10, 0, 0, tz); // 周四
            var lists = FruitKindExtensions.All.Select((fk, idx) => new TaskList
            {
                Id = idx + 1,
                Name = fk.Label(),
                Kind = ListKindExtensions.ParseWire(fk.ToWireValue()),
                Color = fk.DefaultColorHex(),
                SortOrder = idx + 1
            }).ToList();
            var tags = new List<TaskTag> { new() { Id = 10, Name = "科研", Color = "#C8362B" } };

            var parsed = QuickCaptureParser.Parse("明早9点半组会汇报 @糖葫芦 #科研 #实验 !! 45分钟", lists, tags, tz, now);
            ExpectEqual(parsed.Title, "组会汇报", "Cleaned NLP title");
            ExpectEqual(parsed.FruitKind, FruitKind.Tanghulu, "Matched @糖葫芦 list");
            ExpectEqual(parsed.Priority, 2, "Matched !! urgent priority");
            ExpectEqual(parsed.DurationMin, 45, "Matched 45分钟 duration");
            Expect(parsed.MatchedTagIds.SequenceEqual(new[] { 10 }), "Matched existing #科研 tag");
            Expect(parsed.NewTagNames.SequenceEqual(new[] { "实验" }), "Detected new #实验 tag");
            ExpectEqual(TimeZoneHelper.Ymd(parsed.PlanIso, tz), "2026-12-18", "Tomorrow date");
            ExpectEqual(TimeZoneHelper.Hm(parsed.PlanIso, tz), "09:30", "09:30 wall clock");

            // (1) 无前导空格的「周五截止」
            var deadlineNoSpace = QuickCaptureParser.Parse("周五截止 终稿校对 !", lists, tags, tz, now);
            ExpectEqual(deadlineNoSpace.Title, "终稿校对", "Cleaned deadline title");
            ExpectEqual(deadlineNoSpace.Priority, 1, "Single ! priority");
            Expect(deadlineNoSpace.PlanIso == null, "Deadline syntax must not set PlanIso");
            ExpectEqual(TimeZoneHelper.Ymd(deadlineNoSpace.DueIso, tz), "2026-12-18", "Friday deadline DueIso");

            // (2) 「今晚8点」-> 20:00
            var tonight8 = QuickCaptureParser.Parse("今晚8点整理实验记录", lists, tags, tz, now);
            ExpectEqual(tonight8.Title, "整理实验记录", "Tonight title");
            ExpectEqual(TimeZoneHelper.Ymd(tonight8.PlanIso, tz), "2026-12-17", "Tonight YMD");
            ExpectEqual(TimeZoneHelper.Hm(tonight8.PlanIso, tz), "20:00", "Tonight 8pm must be 20:00");

            // (3) 「3200点」防误吞 + 时长在钟点之后提取
            var stockIndex = QuickCaptureParser.Parse("关注上证3200点走势 30m", lists, tags, tz, now);
            ExpectEqual(stockIndex.Title, "关注上证3200点走势", "3200点 preserved intact in title");
            Expect(stockIndex.PlanIso == null && stockIndex.DueIso == null, "3200点 does not trigger clock match");
            ExpectEqual(stockIndex.DurationMin, 30, "30m duration parsed after clock pass");

            // (4) 普通「工作日」vs「法定工作日」
            var normalWorkday = QuickCaptureParser.Parse("工作日 早上9点晨会", lists, tags, tz, now);
            ExpectEqual(normalWorkday.Recur?.Freq, Freq.Weekly, "普通工作日 maps to Weekly");
            Expect(normalWorkday.Recur?.ByWeekday?.SequenceEqual(new[] { 1, 2, 3, 4, 5 }) == true, "普通工作日 Mon..Fri");
            Expect(normalWorkday.Recur?.CalendarPolicy == null, "普通工作日 has null CalendarPolicy");

            var cnWorkday = QuickCaptureParser.Parse("法定工作日9点半写日报", lists, tags, tz, now);
            ExpectEqual(cnWorkday.Recur?.Freq, Freq.Daily, "法定工作日 maps to Daily");
            ExpectEqual(cnWorkday.Recur?.CalendarPolicy, CalendarPolicy.CnWorkday, "法定工作日 sets CnWorkday policy");

            // (5) 「每周一三五」在周四创建时对齐到周五 2026-12-18
            var recurParsed = QuickCaptureParser.Parse("每周一三五 晚上8点挥拍训练", lists, tags, tz, now);
            ExpectEqual(recurParsed.FruitKind, FruitKind.Tennis, "Recurring task auto-assigns to 网球 basket");
            Expect(recurParsed.Recur?.ByWeekday?.SequenceEqual(new[] { 1, 3, 5 }) == true, "Weekly Mon/Wed/Fri");
            ExpectEqual(TimeZoneHelper.Ymd(recurParsed.DueIso, tz), "2026-12-18", "Aligned from Thu Dec 17 to Fri Dec 18");
            ExpectEqual(TimeZoneHelper.Hm(recurParsed.DueIso, tz), "20:00", "20:00 evening training");

            // (6) 完成后循环 + ~搁置与循环正交归一
            var completionMode = QuickCaptureParser.Parse("完成后每3天给绿植浇水", lists, tags, tz, now);
            ExpectEqual(completionMode.Recur?.Mode, RecurMode.Completion, "完成后每3天 sets Mode=Completion");
            ExpectEqual(completionMode.Recur?.Interval ?? 0, 3, "interval 3");

            var somedayWithRecur = QuickCaptureParser.Parse("每天背单词 ~搁置", lists, tags, tz, now);
            ExpectEqual(somedayWithRecur.Bucket, TaskBucket.Active, "Recurring task overrides ~搁置 to Active");

            var pureSomeday = QuickCaptureParser.Parse("读完《乡土中国》 ~搁置", lists, tags, tz, now);
            ExpectEqual(pureSomeday.Bucket, TaskBucket.Someday, "Pure ~搁置 task stays in Someday bucket");
        }

        // =====================================================================
        // Suite 5: SQLite WAL 仓储、零幽灵行撤销、子任务级联/顶层隔离、原子拷贝与双向备份
        // =====================================================================
        private static void RunSqliteRepositorySuite()
        {
            Console.WriteLine("==> [5/7] Running Standalone SQLite, Zero-Ghost Uncomplete & Backup Suite...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            string tempDbPath = Path.Combine(Path.GetTempPath(), $"gq_win_test_{Guid.NewGuid():N}.sqlite");
            string copyDbPath = Path.Combine(Path.GetTempPath(), $"gq_win_copy_{Guid.NewGuid():N}.sqlite");

            try
            {
                using var repo = new LocalTaskRepository(tempDbPath, seedStarterDataIfEmpty: false);
                string today = "2026-12-17";
                var now = TimeZoneHelper.Instant(2026, 12, 17, 12, 0, 0, tz);

                var lists = repo.FetchLists(today, tz);
                ExpectEqual(lists.Count, 4, "Four default fruit lists seeded");
                int hawId = lists.First(l => l.Kind == ListKind.Tanghulu).Id;
                int tennisId = lists.First(l => l.Kind == ListKind.Tennis).Id;

                var parent = repo.CreateTask(new TaskDraft
                {
                    Title = "发布 Windows v2.0.0",
                    ListId = hawId,
                    Priority = 2,
                    TagNames = new List<string> { "发布" }
                }, tz);
                var child1 = repo.CreateTask(new TaskDraft
                {
                    Title = "提前独立完成的子任务",
                    ListId = hawId,
                    ParentId = parent.Id
                }, tz);
                var child2 = repo.CreateTask(new TaskDraft
                {
                    Title = "随父任务一起级联完成的子任务",
                    ListId = hawId,
                    ParentId = parent.Id
                }, tz);

                // 独立完成子任务绝不混入顶层今日视图
                repo.CompleteTask(child1.Id, tz, now.AddMinutes(-2));
                var todayWithDoneSubtask = repo.FetchTodayTasks(today, tz);
                Expect(todayWithDoneSubtask.All(t => t.RealTaskId != child1.Id), "Completed subtask must never leak into top-level TodayTasks");

                repo.CompleteTask(parent.Id, tz, now);
                Expect(repo.FetchSubtasks(parent.Id).All(s => s.Status == TaskStatus.Done), "Cascaded subtask completion");

                // 取消完成绝不残留幽灵副本，且保留更早独立完成的 child1
                repo.UncompleteTask(parent.Id, restoreDueAt: null, completionRowId: null, tz);
                var todayAfterUndo = repo.FetchTodayTasks(today, tz);
                ExpectEqual(todayAfterUndo.Count(t => t.RealTaskId == parent.Id), 1, "Zero ghost duplicate rows after UncompleteTask");
                ExpectEqual(todayAfterUndo.First(t => t.Id == parent.Id).Status, TaskStatus.Pending, "Parent restored to Pending");

                var subsAfterUndo = repo.FetchSubtasks(parent.Id);
                ExpectEqual(subsAfterUndo.First(s => s.Id == child1.Id).Status, TaskStatus.Done, "Independently completed child1 stays Done");
                ExpectEqual(subsAfterUndo.First(s => s.Id == child2.Id).Status, TaskStatus.Pending, "Cascade-completed child2 reverts to Pending");

                // 循环任务当日打卡投影合成行 & 精准回拨
                var todayMorning = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 17, 8, 30, 0, tz));
                var todayRemind = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 17, 8, 0, 0, tz));
                var recurTask = repo.CreateTask(new TaskDraft
                {
                    Title = "每日挥拍打卡",
                    ListId = tennisId,
                    DueAt = todayMorning,
                    PlanAt = todayMorning,
                    ReminderAt = todayRemind,
                    Recur = RecurrenceEngine.WithAnchor(new RecurRule { Freq = Freq.Daily, Interval = 1 }, todayMorning)
                }, tz);

                repo.CompleteTask(recurTask.Id, tz, now);
                var advanced = repo.FetchTaskById(recurTask.Id)!;
                ExpectEqual(TimeZoneHelper.Ymd(advanced.DueAt, tz), "2026-12-18", "Recurring DueAt advanced to tomorrow");
                ExpectEqual(TimeZoneHelper.Ymd(advanced.PlanAt, tz), "2026-12-18", "Recurring PlanAt advanced to tomorrow");
                ExpectEqual(TimeZoneHelper.Ymd(advanced.ReminderAt, tz), "2026-12-18", "Recurring ReminderAt advanced to tomorrow");

                var syntheticRow = repo.FetchTodayTasks(today, tz)
                    .FirstOrDefault(t => t.IsSyntheticCompletionRow && t.RealTaskId == recurTask.Id);
                Expect(syntheticRow != null, "Synthetic completion row projected for today's recurring check-in");

                repo.UncompleteTask(syntheticRow!.RealTaskId, syntheticRow.DueAt, syntheticRow.CompletionLogId, tz);
                ExpectEqual(TimeZoneHelper.Ymd(repo.FetchTaskById(recurTask.Id)!.DueAt, tz), "2026-12-17", "Recurring DueAt rolled back to today");
                Expect(!repo.FetchTodayTasks(today, tz).Any(t => t.IsSyntheticCompletionRow), "Synthetic row removed cleanly after undo");

                // 软删与同时间戳还原规矩（AGENTS.md）
                repo.CompleteTask(parent.Id, tz, now);
                repo.SoftDeleteTask(child1.Id);
                Thread.Sleep(15);
                var parentStamp = repo.SoftDeleteTask(parent.Id);
                Expect(repo.FetchTodayTasks(today, tz).All(t => t.RealTaskId != parent.Id), "Soft-deleted task leaves zero ghost completion rows");

                repo.RestoreSoftDeletedTask(parent.Id, parentStamp);
                ExpectEqual(repo.FetchSubtasks(parent.Id).Count, 1, "Earlier separately deleted child1 remains deleted");

                // AtomicCopyDatabase (VACUUM INTO) 与 Windows 文件句柄释放校验
                repo.AtomicCopyDatabase(copyDbPath);
                Expect(File.Exists(copyDbPath), "VACUUM INTO atomic copy created destination SQLite file");

                // 快照导出/导入保留 completions 完成历史
                var snap = repo.ExportSnapshot("Asia/Shanghai");
                Expect(snap.Completions.Count > 0, "Exported snapshot includes completions");
                using var repo2 = new LocalTaskRepository(":memory:", seedStarterDataIfEmpty: false);
                repo2.ImportSnapshot(snap);
                var snap2 = repo2.ExportSnapshot("Asia/Shanghai");
                ExpectEqual(snap2.Tasks.Count, snap.Tasks.Count, "Snapshot round-trip preserves tasks");
                ExpectEqual(snap2.Completions.Count, snap.Completions.Count, "Snapshot round-trip preserves completions");

                // 兼容服务端 guoqian-backup-v1 JSON 导入
                const string serverBackupJson = """
                {
                  "schema": "guoqian-backup-v1",
                  "data": {
                    "lists": [{"id": 1, "name": "糖葫芦", "kind": "tanghulu", "color": "#C8362B", "sort_order": 1}],
                    "tags": [{"id": 5, "name": "双平台", "color": "#C23A2E"}],
                    "tasks": [{"id": 42, "list_id": 1, "title": "来自服务端备份的果签", "notes": "手札完好", "priority": 1, "bucket": "active", "status": "done", "completed_at": "2026-12-17T04:00:00.000Z", "sort_order": 1}],
                    "task_tags": [{"task_id": 42, "tag_id": 5}],
                    "completions": [{"id": 9, "task_id": 42, "completed_at": "2026-12-17T04:00:00.000Z", "due_at": null}]
                  }
                }
                """;
                using var repo3 = new LocalTaskRepository(":memory:", seedStarterDataIfEmpty: false);
                var imported = repo3.ImportFlexibleJsonData(serverBackupJson);
                ExpectEqual(imported.TaskCount, 1, "Imported 1 task from guoqian-backup-v1");
                ExpectEqual(imported.CompletionCount, 1, "Imported 1 completion from guoqian-backup-v1");
                ExpectEqual(repo3.FetchTaskById(42)?.Tags.FirstOrDefault()?.Name, "双平台", "Reconstructed task_tags from server backup");
            }
            finally
            {
                try { if (File.Exists(tempDbPath)) File.Delete(tempDbPath); } catch { }
                try { if (File.Exists(copyDbPath)) File.Delete(copyDbPath); } catch { }
            }
        }

        // =====================================================================
        // Suite 6: Outbox 主键晋升外键级联、永久错误隔离、循环基线保护与 Store 同源计数
        // =====================================================================
        private static void RunOutboxAndWorkspaceCoordinatorSuite()
        {
            Console.WriteLine("==> [6/7] Running Outbox PK Promotion, Permanent Error Isolation & Store Suite...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            using var repo = new LocalTaskRepository(":memory:", seedStarterDataIfEmpty: false);

            var negParent = repo.CreateTask(
                new TaskDraft { Title = "带标签的离线新建父签", TagNames = new List<string> { "外键测试", "v2.0.0" } },
                tz,
                useNegativeTempId: true,
                clientTempId: "tmp_pk_parent");
            Expect(negParent.Id < 0, "Created with negative temporary ID");

            var negChild = repo.CreateTask(
                new TaskDraft { Title = "离线子任务", ParentId = negParent.Id },
                tz,
                useNegativeTempId: true,
                clientTempId: "tmp_pk_child");

            repo.EnqueueMutation(new MutationItem
            {
                MutationId = "mut_p",
                Op = MutationOp.TaskCreate,
                TempId = "tmp_pk_parent",
                Payload = new JsonObject { ["title"] = negParent.Title }
            });

            var negMap = repo.CompleteOutboxPush(
                new HashSet<string> { "mut_p" },
                new Dictionary<string, int> { ["tmp_pk_parent"] = 501 },
                new Dictionary<string, (int Status, string Message)>());

            ExpectEqual(negMap[negParent.Id], 501, "Returned negId -> serverId 501 mapping");
            Expect(repo.FetchTaskById(negParent.Id) == null, "Old negative ID removed cleanly");
            var promoted = repo.FetchTaskById(501);
            Expect(promoted != null, "Promoted task #501 exists");
            ExpectEqual(promoted?.Tags.Count ?? 0, 2, "Both tags migrated to promoted task #501 via ON UPDATE CASCADE");
            ExpectEqual(repo.FetchTaskById(negChild.Id)?.ParentId, 501, "Child ParentId updated to 501");

            // 永久 404 错误进入隔离池并支持一键改存收集箱重试
            repo.EnqueueMutation(new MutationItem
            {
                MutationId = "mut_bad_404",
                Op = MutationOp.TaskCreate,
                TempId = "tmp_orphan",
                Payload = new JsonObject { ["title"] = "清单被删的离线任务", ["list_id"] = 9999, ["parent_id"] = 8888 }
            });
            repo.CompleteOutboxPush(
                new HashSet<string>(),
                new Dictionary<string, int>(),
                new Dictionary<string, (int Status, string Message)> { ["mut_bad_404"] = (404, "清单不存在") });

            ExpectEqual(repo.LoadOutbox(includePermanentErrors: false).Count, 0, "Permanent 404 excluded from active retry loop");
            var permPool = repo.LoadPermanentErrorOutbox();
            ExpectEqual(permPool.Count, 1, "404 task.create preserved in permanent error pool");
            ExpectEqual(permPool[0].LastError, "清单不存在", "Error reason recorded");

            repo.RetryPermanentErrorsInInbox();
            ExpectEqual(repo.LoadPermanentErrorOutbox().Count, 0, "Cleared from permanent error pool after Inbox rescue");
            var rescued = repo.LoadOutbox(includePermanentErrors: false);
            ExpectEqual(rescued.Count, 1, "Re-queued into active outbox");
            Expect(rescued[0].Item.MutationId != "mut_bad_404", "Assigned fresh MutationId");
            Expect(rescued[0].Item.Payload?["list_id"] == null && rescued[0].Item.Payload?["parent_id"] == null, "Stripped invalid list_id & parent_id");

            // ReplaceRemoteBaseline 保护 pending 循环母任务不被覆写为 done
            var tennisList = new TaskList { Id = 2, Name = "网球", Kind = ListKind.Tennis, Color = "#9FB222", SortOrder = 2 };
            var pendingMother = new TaskItem
            {
                Id = 77,
                ListId = 2,
                Title = "每日晨跑",
                DueAt = "2026-12-18T00:00:00.000Z",
                Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 },
                Status = TaskStatus.Pending,
                List = tennisList
            };
            var todayCheckinLog = new CompletionLogItem
            {
                Id = 0,
                TaskId = 77,
                TaskTitle = "每日晨跑",
                ListKind = ListKind.Tennis,
                CompletedAt = "2026-12-17T01:00:00.000Z",
                PreviousDueAt = "2026-12-17T00:00:00.000Z"
            };
            repo.ReplaceRemoteBaseline(
                new List<TaskList> { tennisList },
                new List<TaskTag>(),
                new List<TaskItem> { pendingMother },
                new List<CompletionLogItem> { todayCheckinLog });
            ExpectEqual(repo.FetchTaskById(77)?.Status, TaskStatus.Pending, "Mother recurring task #77 stays Pending for tomorrow");
            Expect(repo.FetchTodayTasks("2026-12-17", tz).Any(t => t.RealTaskId == 77 && t.Status == TaskStatus.Done),
                "Today view still projects today's completed recurring check-in");

            // WorkspaceCoordinator 果袋同源计数 & 底部橡皮擦无损收纳
            string wsDir = Path.Combine(Path.GetTempPath(), $"gq_win_ws_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "2.0.0");
                int basketSum = FruitKindExtensions.All.Sum(fk => store.SelectedDayPendingByFruit.TryGetValue(fk, out int c) ? c : 0);
                ExpectEqual(store.SelectedDayTotalPendingCount, basketSum, "全部 count strictly equals sum of 4 fruit baskets on starter data");

                var firstPending = store.TodayTasks.FirstOrDefault(t => t.Status == TaskStatus.Pending);
                if (firstPending != null)
                    store.ToggleComplete(firstPending);

                int doneBeforeSweep = store.TodayTasks.Count(t => t.Status == TaskStatus.Done);
                Expect(doneBeforeSweep >= 1, "At least 1 task completed today");

                store.SweepCompletedTodayWithEraser();
                ExpectEqual(store.FoldedCompletedCountForSelectedDay, doneBeforeSweep, "Completed row folded by summary eraser");
                Expect(!store.FilteredTasksForDisplay.Any(t => t.Status == TaskStatus.Done), "Folded completed rows hidden from display list");
                ExpectEqual(store.TodayTasks.Count(t => t.Status == TaskStatus.Done), doneBeforeSweep, "ProgressSkewer TodayTasks done count preserved");
                ExpectEqual(store.MonthSummaries[store.TodayYmd].DoneCount, doneBeforeSweep, "Month calendar ✓N DoneCount preserved");

                var undo = store.UndoStack.First();
                store.PerformUndo(undo);
                ExpectEqual(store.FoldedCompletedCountForSelectedDay, 0, "Undo ticket restores folded completed rows");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 7: Outbox temp_id 重写、DPAPI 凭据保险库、Tailscale/HTTPS 校验与 Semver
        // =====================================================================
        private static void RunSyncProtocolVaultAndSemverSuite()
        {
            Console.WriteLine("==> [7/7] Running Outbox temp_id Rewrite, DPAPI Vault & Semver Suite...");
            var childCreate = new MutationItem
            {
                MutationId = "m2",
                Op = MutationOp.TaskCreate,
                TempId = "tmp_child",
                Payload = new JsonObject { ["title"] = "子任务", ["parent_id"] = "tmp_parent" }
            };
            var childComplete = new MutationItem
            {
                MutationId = "m3",
                Op = MutationOp.TaskComplete,
                TargetId = TargetRef.FromTemp("tmp_child")
            };

            var rewrittenCreate = childCreate.Rewritten(new Dictionary<string, int> { ["tmp_parent"] = 108 });
            ExpectEqual(rewrittenCreate.Payload?["parent_id"]?.GetValue<int>(), 108, "parent_id temp string rewritten to server Int 108");

            var rewrittenComplete = childComplete.Rewritten(new Dictionary<string, int> { ["tmp_child"] = 109 });
            ExpectEqual(rewrittenComplete.TargetId, TargetRef.FromId(109), "target_id temp string rewritten to server Int 109");

            // Windows DPAPI 凭据加密存取校验
            string vaultDir = Path.Combine(Path.GetTempPath(), $"gq_vault_{Guid.NewGuid():N}");
            try
            {
                var session = new AuthSession
                {
                    Origin = "https://todo.example.com",
                    Token = "jwt_secret_token_v2",
                    AllowPrivateHttp = false,
                    User = new StoredUser { Id = 7, Username = "ned", Timezone = "Asia/Shanghai" }
                };
                CredentialVault.SaveSession(session, vaultDir);
                var loaded = CredentialVault.LoadSession(vaultDir);
                ExpectEqual(loaded?.Token, "jwt_secret_token_v2", "DPAPI CredentialVault round-trips JWT token");
                ExpectEqual(loaded?.User.Username, "ned", "DPAPI CredentialVault round-trips username");
                CredentialVault.DeleteSession(vaultDir);
                Expect(CredentialVault.LoadSession(vaultDir) == null, "CredentialVault deletes session cleanly");
            }
            finally
            {
                try { if (Directory.Exists(vaultDir)) Directory.Delete(vaultDir, recursive: true); } catch { }
            }

            // Tailscale 100.64.x.x 自托管 HTTP 与公网 HTTPS 强制校验
            ExpectEqual(
                GuoQianApiClient.NormalizeOrigin("http://100.88.12.34:8787/api/v1", allowPrivateHttp: true),
                "http://100.88.12.34:8787",
                "Tailscale CGNAT HTTP origin allowed when toggle enabled");

            bool blockedPublicHttp = false;
            try { GuoQianApiClient.NormalizeOrigin("http://todo.public-domain.com", allowPrivateHttp: true); }
            catch (GuoQianApiClient.ApiException) { blockedPublicHttp = true; }
            Expect(blockedPublicHttp, "Public HTTP origin is strictly rejected even when LAN HTTP toggle is enabled");

            Expect(GitHubReleaseChecker.CompareSemver("2.1.0", "2.0.0"), "2.1.0 > 2.0.0");
            Expect(GitHubReleaseChecker.CompareSemver("2.0.0", "1.0.1"), "2.0.0 > 1.0.1");
            Expect(GitHubReleaseChecker.CompareSemver("2.0.1", "2.0.0"), "2.0.1 > 2.0.0");
            Expect(!GitHubReleaseChecker.CompareSemver("2.0.0", "2.0.0"), "2.0.0 == 2.0.0");
        }

        // =====================================================================
        // Suite 8: v2.1.0 二十四节气藏印匣、钟摆入历/15m 辰光磁吸撤销、清酸台、燃香浮囊记忆与寻签令检索
        // =====================================================================
        private static void RunVisualImpactV21Suite()
        {
            Console.WriteLine("==> [8/8] Running v2.1.0 Seasonal Seals, Timeline 15m Snap, Triage Deck, FocusPill & Search Suite...");

            // 1. 二十四节气藏印匣：跨年冬至（12-25 与 01-02）合并钤印 + 阴阳印交替 + 四季大气微粒映射
            var seals = SeasonalSealEngine.ComputeSeals(new[]
            {
                new SeasonalSealEngine.CompletionDayRecord("2026-04-06", 2, "清明踏青整理"),
                new SeasonalSealEngine.CompletionDayRecord("2026-12-25", 3, "冬至岁末收官"),
                new SeasonalSealEngine.CompletionDayRecord("2027-01-02", 4, "跨年冬至续章")
            });
            ExpectEqual(seals.Count, 24, "24 solar terms generated");
            ExpectEqual(seals[0].IsIntaglio, true, "Even index 0 uses intaglio (阴文满朱)");
            ExpectEqual(seals[1].IsIntaglio, false, "Odd index 1 uses relief (阳文朱框)");

            var qingming = seals.First(s => s.Name == "清明");
            Expect(qingming.Unlocked, "清明 unlocked");
            ExpectEqual(qingming.Count, 2, "清明 count 2");
            ExpectEqual(qingming.FirstDay, "2026-04-06", "清明 FirstDay");

            var dongzhi = seals.First(s => s.Name == "冬至");
            Expect(dongzhi.Unlocked, "Cross-year 冬至 unlocked");
            ExpectEqual(dongzhi.Count, 7, "Cross-year 冬至 sums Dec 25 (3) + Jan 02 (4) = 7");
            ExpectEqual(dongzhi.FirstDay, "2026-12-25", "Earliest 冬至 stamp day recorded");

            ExpectEqual(SeasonalSealEngine.ParticleKindForTerm("清明"), SeasonalSealEngine.AtmosphericParticleKind.SpringPetalRain, "Spring term -> SpringPetalRain");
            ExpectEqual(SeasonalSealEngine.ParticleKindForTerm("夏至"), SeasonalSealEngine.AtmosphericParticleKind.SummerSunMote, "Summer term -> SummerSunMote");
            ExpectEqual(SeasonalSealEngine.ParticleKindForTerm("秋分"), SeasonalSealEngine.AtmosphericParticleKind.AutumnGinkgo, "Autumn term -> AutumnGinkgo");
            ExpectEqual(SeasonalSealEngine.ParticleKindForTerm("大雪"), SeasonalSealEngine.AtmosphericParticleKind.WinterSnow, "Winter term -> WinterSnow");

            // 2. WorkspaceCoordinator 空间交互状态机：钟摆拖拽排期 + 15m 辰光磁吸 + 无损撤销 + 循环任务拒拖保护
            string wsDir = Path.Combine(Path.GetTempPath(), $"gq_win_v21_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "2.1.0");
                var tz = store.ActiveTimeZone;

                var recurTask = store.TodayTasks.FirstOrDefault(t => t.Recur != null);
                if (recurTask != null)
                {
                    bool scheduledRecur = store.ScheduleTaskOnDate(recurTask, TimeZoneHelper.ShiftYmd(store.TodayYmd, 2));
                    ExpectEqual(scheduledRecur, false, "Recurring task strictly rejects drag-scheduling");
                }

                var normalTask = store.TodayTasks.First(t => t.Status == TaskStatus.Pending && t.Recur == null);
                string? origPlan = normalTask.PlanAt;
                string? origDue = normalTask.DueAt;
                string dayAfterTomorrow = TimeZoneHelper.ShiftYmd(store.TodayYmd, 2);

                ExpectEqual(store.ScheduleTaskOnDate(normalTask, dayAfterTomorrow), true, "Drag-scheduled onto target date");
                store.SelectDay(dayAfterTomorrow);
                Expect(store.SelectedDayTasks.Any(t => t.RealTaskId == normalTask.RealTaskId), "Task appears on target date after drag-schedule");

                var undoDrag = store.UndoStack.First();
                store.PerformUndo(undoDrag);
                store.SelectDay(store.TodayYmd);
                var restored = store.TodayTasks.FirstOrDefault(t => t.RealTaskId == normalTask.RealTaskId);
                ExpectEqual(restored?.PlanAt, origPlan, "Undo drag-schedule restores exact original PlanAt");
                ExpectEqual(restored?.DueAt, origDue, "Undo drag-schedule restores exact original DueAt");

                var latestNormal = store.TodayTasks.First(t => t.RealTaskId == normalTask.RealTaskId);
                ExpectEqual(store.ScheduleTaskAtClock(latestNormal, store.TodayYmd, 14, 8), true, "Scheduled on 12-Shichen timeline");
                var timedTask = store.TodayTasks.First(t => t.RealTaskId == normalTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Hm(timedTask.EffectiveIso, tz), "14:15", "14:08 snaps cleanly to nearest 15m grid 14:15");

                // 3. 逾期柠檬「清酸台」扑克分拣与「积压 N 天的酸，挤掉了」回执文案
                string fiveDaysAgo = TimeZoneHelper.ShiftYmd(store.TodayYmd, -5);
                var (oy, om, od) = TimeZoneHelper.ParseYmd(fiveDaysAgo)!.Value;
                string overdueFiveIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(oy, om, od, 10, 0, 0, tz));
                int? hawListId = store.Lists.FirstOrDefault(l => l.Kind == ListKind.Tanghulu)?.Id;
                var acidTask = store.CreateTask(new TaskDraft
                {
                    Title = "积压五天的实验图表精修",
                    Notes = "补充显著性检验误差棒",
                    ListId = hawListId,
                    DueAt = overdueFiveIso,
                    TagNames = new List<string> { "论文图表" }
                })!;
                Expect(store.OverdueTriageQueue.Any(t => t.RealTaskId == acidTask.Id), "5-day overdue non-recurring task enters OverdueTriageQueue");

                // 「寻签令」全文检索匹配标题、手札备注与 #标签
                Expect(store.SearchTasks("误差棒").Any(t => t.RealTaskId == acidTask.Id), "Command search matches task notes");
                Expect(store.SearchTasks("论文图表").Any(t => t.RealTaskId == acidTask.Id), "Command search matches #tag name");

                // 清酸台移入「择日再议」并支持撤销
                var triageItem = store.OverdueTriageQueue.First(t => t.RealTaskId == acidTask.Id);
                store.ApplyTriageDecision(triageItem, WorkspaceCoordinator.TriageDecision.MoveToSomeday);
                Expect(!store.OverdueTriageQueue.Any(t => t.RealTaskId == acidTask.Id), "Moved to Someday leaves OverdueTriageQueue");
                store.PerformUndo(store.UndoStack.First());
                Expect(store.OverdueTriageQueue.Any(t => t.RealTaskId == acidTask.Id), "Undo restores task back to OverdueTriageQueue");

                // 直接划销积压 >=3 天任务触发「积压 N 天的酸，挤掉了」柠檬专属回执
                var restoredAcid = store.OverdueTriageQueue.First(t => t.RealTaskId == acidTask.Id);
                store.ToggleComplete(restoredAcid);
                Expect(store.UndoStack.FirstOrDefault()?.Message.Contains("天的酸，挤掉了") == true, "Completing >=3d overdue task emits signature lemon squeeze message");

                // 4. Stage 3 迷你燃香灵动浮囊阶位记忆与解锁自动退囊
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                store.ToggleFocusZipper(locked: true, taskTitle: "宋式焚香专注测试");
                store.EnterFocusPill();
                ExpectEqual(store.DesktopStage, WorkspaceCoordinator.CardStage.FocusPill, "Entered Stage 3 FocusPill");
                store.ExitFocusPill();
                ExpectEqual(store.DesktopStage, WorkspaceCoordinator.CardStage.Expanded, "ExitFocusPill restores Expanded stage");
                store.EnterFocusPill();
                store.ToggleFocusZipper(locked: false);
                ExpectEqual(store.DesktopStage, WorkspaceCoordinator.CardStage.Expanded, "Unlocking focus automatically exits FocusPill back to Expanded");

                // 5. 昼夜圆形扩散帷幕状态流转
                store.SwitchThemeWithCurtain(WorkspaceCoordinator.ThemeStyle.EmberNight, 0.72, 0.08);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.EmberNight, "Circular curtain switched theme to EmberNight");
                Expect(store.ActiveThemeReveal != null, "ThemeRevealTransition snapshot emitted");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 9: v2.2.0「灵犀理签」对标时光序全闭环测试（NL批量生签/提醒词法/倒数日/四象限/ICS解析/双车道布局/朝夕复盘）
        // =====================================================================
        private static void RunShiGuangXuParityV22Suite()
        {
            Console.WriteLine("==> [9/9] Running v2.2.0 ShiGuangXu Parity Suite (NL Batch, Reminders, Countdowns, Matrix, ICS & Daily Review)...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            var baseNow = TimeZoneHelper.Instant(2026, 12, 17, 10, 0, 0, tz);
            string wsDir = Path.Combine(Path.GetTempPath(), $"guoqian_v22_test_{Guid.NewGuid():N}");

            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "2.2.0");

                // 1. 自然语言多句切分、跨句上下文日期继承（"明天"）、内联/缩进子任务与提醒偏移计算
                string multiParagraph =
                    "明天上午9点半组会汇报（梳理核心结论大纲、汇总实验对比图表） 提前15分钟提醒 #科研 !!；下午3点评审第三章初稿 45m，晚上8点有氧慢跑30分钟\n" +
                    "  - 准备跑鞋与心率带";
                var batchDrafts = NaturalLanguageBatchEngine.ParseBatch(multiParagraph, store.Lists, store.Tags, tz, baseNow);
                ExpectEqual(batchDrafts.Count, 3, "Multi-clause paragraph splits into 3 top-level ProposedTaskDraft items");
                ExpectEqual(TimeZoneHelper.Ymd(batchDrafts[0].PlanIso, tz), "2026-12-18", "Clause 1 scheduled on tomorrow 2026-12-18");
                ExpectEqual(TimeZoneHelper.Hm(batchDrafts[0].PlanIso, tz), "09:30", "Clause 1 clock is 09:30");
                ExpectEqual(batchDrafts[0].RemindOffsetMin, 15, "Clause 1 extracted RemindOffsetMin = 15");
                ExpectEqual(TimeZoneHelper.Hm(batchDrafts[0].ReminderIso, tz), "09:15", "Clause 1 ReminderIso calculated at 09:15");
                ExpectEqual(batchDrafts[0].Subtasks.Count, 2, "Clause 1 extracted 2 inline parenthetical subtasks");
                ExpectEqual(TimeZoneHelper.Ymd(batchDrafts[1].PlanIso, tz), "2026-12-18", "Clause 2 inherits '明天' date context");
                ExpectEqual(TimeZoneHelper.Hm(batchDrafts[1].PlanIso, tz), "15:00", "Clause 2 clock is 15:00");
                ExpectEqual(batchDrafts[1].DurationMin, 45, "Clause 2 DurationMin is 45 without colliding with reminder");
                ExpectEqual(TimeZoneHelper.Ymd(batchDrafts[2].PlanIso, tz), "2026-12-18", "Clause 3 inherits '明天' date context");
                ExpectEqual(batchDrafts[2].Subtasks.FirstOrDefault(), "准备跑鞋与心率带", "Indented bullet attached to Clause 3");

                // 相对倒计时提醒词法："20分钟后提醒我喝温水"
                var relParsed = QuickCaptureParser.Parse("20分钟后提醒我喝温水", store.Lists, store.Tags, tz, baseNow);
                ExpectEqual(relParsed.Title, "喝温水", "Relative reminder stripped cleanly leaving clean title");
                ExpectEqual(TimeZoneHelper.Hm(relParsed.ReminderIso, tz), "10:20", "20m relative reminder set to 10:20");

                // 2. LLM 推理标签剥离、JSON 提炼与密钥脱敏防御
                const string noisyLlm =
                    "<think>先分析用户的答辩准备节奏...</think>\n```json\n" +
                    "{\"tasks\":[{\"title\":\"整理答辩核心PPT\",\"plan_at\":\"2026-12-20\",\"plan_hm\":\"14:00\",\"remind_offset_min\":30,\"duration_min\":60,\"priority\":2,\"tags\":[\"答辩\"],\"list_hint\":\"tanghulu\",\"subtasks\":[\"导出高分消融图\",\"编写逐页讲稿\"]}]}\n```";
                var decodedLlm = AiAssistantClient.DecodeLlmTasksJson(noisyLlm, store.Lists, tz);
                ExpectEqual(decodedLlm?.Count ?? 0, 1, "DecodeLlmTasksJson strips <think> and ```json fences");
                ExpectEqual(decodedLlm?[0].FruitKind, FruitKind.Tanghulu, "LLM list_hint mapped to Tanghulu");
                ExpectEqual(TimeZoneHelper.Hm(decodedLlm?[0].ReminderIso, tz), "13:30", "LLM remind_offset_min 30 -> 13:30");
                string redacted = AiAssistantClient.RedactSecrets(
                    "Error 401 with key sk-proj-AbCdEf1234567890 and Bearer mySuperSecretToken999",
                    "mySuperSecretToken999");
                Expect(!redacted.Contains("AbCdEf1234567890", StringComparison.Ordinal) &&
                       !redacted.Contains("mySuperSecretToken999", StringComparison.Ordinal),
                       "API keys redacted from error output");

                // 3. 批量拟签入库与一键整批撤销
                int beforeTotal = store.SelectedDayTasks.Count;
                int createdCount = store.CommitProposedBatch(new List<ProposedTaskDraft>
                {
                    new()
                    {
                        Selected = true,
                        Title = "灵犀批量父任务",
                        FruitKind = FruitKind.Tanghulu,
                        PlanIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 17, 11, 0, 0, tz)),
                        DurationMin = 45,
                        Priority = 2,
                        Subtasks = new List<string> { "灵犀子步骤A", "灵犀子步骤B" }
                    }
                });
                ExpectEqual(createdCount, 3, "CommitProposedBatch creates 1 parent + 2 child tasks");
                Expect(store.SelectedDayTasks.Any(t => t.Title == "灵犀批量父任务"), "Batch parent visible in SelectedDayTasks");
                store.PerformUndo(store.UndoStack.First());
                ExpectEqual(store.SelectedDayTasks.Count, beforeTotal, "Whole-batch Undo removes parent and all generated subtasks atomically");

                // 4. 准点提醒去重投递与 Snooze 稍后提醒重武装
                var firedIds = new List<int>();
                store.ReminderFired += item => firedIds.Add(item.RealTaskId);
                string dueRemIso = TimeZoneHelper.FormatIso(baseNow.AddSeconds(-30));
                var remTask = store.CreateTask(new TaskDraft
                {
                    Title = "准点提醒测试签",
                    PlanAt = dueRemIso,
                    ReminderAt = dueRemIso
                })!;
                store.CheckDueRemindersNow(baseNow);
                Expect(firedIds.Contains(remTask.RealTaskId), "Due reminder fires ReminderFired event");
                int fireCount1 = firedIds.Count;
                store.CheckDueRemindersNow(baseNow.AddSeconds(10));
                ExpectEqual(firedIds.Count, fireCount1, "Delivered reminder does not duplicate-fire for same ReminderAt");
                store.SnoozeReminder(remTask, 10, baseNow);
                store.CheckDueRemindersNow(baseNow.AddMinutes(11));
                ExpectEqual(firedIds.Count, fireCount1 + 1, "Snoozed +10m reminder re-arms and fires at +11m");

                // 5. 吉日倒数签（未来倒数、过往正数纪念、每年循环跨年滚算）
                var futureCd = store.SaveCountdown(null, "论文截稿", "2027-01-04", CountdownRecurrence.None, FruitKind.Tanghulu)!;
                ExpectEqual(futureCd.DaysDelta("2026-12-17"), 18, "Countdown future DaysDelta == +18");
                var pastCd = store.SaveCountdown(null, "立项纪念日", "2025-12-17", CountdownRecurrence.None, FruitKind.Bread)!;
                ExpectEqual(pastCd.DaysDelta("2026-12-17"), -365, "Anniversary past DaysDelta == -365");
                var yearlyBirthday = store.SaveCountdown(null, "生日", "2000-02-29", CountdownRecurrence.Yearly, FruitKind.Lemon)!;
                ExpectEqual(yearlyBirthday.ResolvedTargetYmd("2026-12-17"), "2027-02-28", "Yearly Feb-29 birthday rolls to 2027-02-28 in non-leap year");

                // 6. RFC 5545 `.ics` 折行/VALARM屏蔽/RRULE展开 & `LayoutColumnBlocks` 双车道防碰撞算法
                const string sampleIcs =
                    "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n" +
                    "SUMMARY:飞书产品架构周\r\n 会\r\n" +
                    "DTSTART;TZID=Asia/Shanghai:20261214T100000\r\n" +
                    "DTEND;TZID=Asia/Shanghai:20261214T113000\r\n" +
                    "RRULE:FREQ=WEEKLY;BYDAY=MO,TH;COUNT=4\r\n" +
                    "BEGIN:VALARM\r\nSUMMARY:闹钟内部标题应被忽略\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n" +
                    "END:VEVENT\r\nEND:VCALENDAR";
                var winStart = TimeZoneHelper.Instant(2026, 12, 14, 0, 0, 0, tz);
                var winEnd = TimeZoneHelper.Instant(2026, 12, 20, 23, 59, 0, tz);
                var icsEvents = IcsAndTimelineLayoutEngine.ParseIcsEvents(sampleIcs, 1, "飞书日历", "#3B6E8C", winStart, winEnd, tz);
                ExpectEqual(icsEvents.Count, 2, "RRULE WEEKLY BYDAY=MO,TH expands to 2 occurrences in week window");
                ExpectEqual(icsEvents[0].Summary, "飞书产品架构周会", "Unfolded SUMMARY preserved and nested VALARM SUMMARY ignored");

                var layoutAdj = IcsAndTimelineLayoutEngine.LayoutColumnBlocks(new[]
                {
                    new IcsAndTimelineLayoutEngine.TimelineInputBlock(540, 600),
                    new IcsAndTimelineLayoutEngine.TimelineInputBlock(600, 660)
                }, 2);
                ExpectEqual(layoutAdj.Placements[0].HasConflict, false, "Touching blocks 09:00-10:00 & 10:00-11:00 have NO conflict");
                ExpectEqual(layoutAdj.Placements[0].TotalLanes, 1, "Touching blocks each occupy full single lane");

                var layoutOverlap = IcsAndTimelineLayoutEngine.LayoutColumnBlocks(new[]
                {
                    new IcsAndTimelineLayoutEngine.TimelineInputBlock(840, 900),
                    new IcsAndTimelineLayoutEngine.TimelineInputBlock(855, 915),
                    new IcsAndTimelineLayoutEngine.TimelineInputBlock(860, 890)
                }, 2);
                ExpectEqual(layoutOverlap.Placements[0].HasConflict, true, "Overlapping blocks flagged with HasConflict");
                ExpectEqual(layoutOverlap.MoreClusters.FirstOrDefault()?.Count ?? 0, 2, "Second lane folds 2 overflowing overlapping items into +N summary");

                // 7. 科学四象限拖拽调级、空闲时间盒避让 ICS 会议 & 夕拾复盘顺延（保护循环锚点）
                store.SelectDay(store.TodayYmd);
                store.ImportLocalIcsContent(sampleIcs, "飞书日历");
                int? breadListId = store.Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id;
                var qTask = store.CreateTask(new TaskDraft
                {
                    Title = "四象限测试日常签",
                    ListId = breadListId,
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 25, 0, 0, 0, tz)),
                    Priority = 0,
                    DurationMin = 45
                })!;
                ExpectEqual(EisenhowerQuadrantExtensions.Classify(qTask, store.TodayYmd, tz), EisenhowerQuadrant.Routine, "Future low-priority bread task starts in Routine");
                Expect(store.MoveTaskToQuadrant(qTask, EisenhowerQuadrant.UrgentImportant), "Moved task to UrgentImportant");
                var movedQTask = store.TodayTasks.FirstOrDefault(t => t.RealTaskId == qTask.RealTaskId);
                Expect(movedQTask != null && movedQTask.Priority >= 1, "Quadrant move elevated priority and scheduled to today");

                var thursdayIcs = icsEvents.Where(e => TimeZoneHelper.Ymd(e.StartIso, tz) == "2026-12-17").ToList();
                var packedSlots = NaturalLanguageBatchEngine.PackSmartDailySlots("2026-12-17", new[] { movedQTask! }, thursdayIcs, "2026-12-17", tz, baseNow);
                Expect(packedSlots.Count > 0, "PackSmartDailySlots produced daily time-box slot");
                if (packedSlots.Count > 0)
                {
                    string sHm = packedSlots[0].StartHm;
                    Expect(!(string.CompareOrdinal(sHm, "10:00") >= 0 && string.CompareOrdinal(sHm, "11:30") < 0),
                        $"PackSmartDailySlots avoided 10:00-11:30 ICS busy window (got {sHm})");
                }

                var (ty, tm, td) = TimeZoneHelper.ParseYmd(store.TodayYmd)!.Value;
                string todayNineIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 9, 0, 0, tz));
                var recurTask = store.CreateTask(new TaskDraft
                {
                    Title = "每日网球挥拍不可被顺延挪锚",
                    DueAt = todayNineIso,
                    Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 }
                })!;
                int deferredCount = store.SaveEveningReview(store.TodayYmd, "今日三言：架构清朗，落笔有神。", deferRemainingToTomorrow: true);
                Expect(deferredCount >= 1, "Evening review deferred pending non-recurring tasks to tomorrow");
                ExpectEqual(store.SelectedDayReview?.ReflectionText, "今日三言：架构清朗，落笔有神。", "Evening reflection persisted in SQLite daily_reviews");
                var afterRecur = store.TodayTasks.FirstOrDefault(t => t.RealTaskId == recurTask.RealTaskId);
                ExpectEqual(afterRecur?.DueAt, todayNineIso, "Recurring task DueAt anchor untouched by evening batch deferral");

                // v3 JSON 备份导出与导入完整保留 countdowns / calendar_subscriptions / daily_reviews
                string backupPath = Path.Combine(wsDir, "v3-backup.json");
                store.ExportStandaloneJson(backupPath);
                string wsDir2 = Path.Combine(Path.GetTempPath(), $"guoqian_v22_restore_{Guid.NewGuid():N}");
                try
                {
                    using var store2 = new WorkspaceCoordinator(wsDir2, "2.2.0");
                    store2.ImportStandaloneJson(backupPath);
                    ExpectEqual(store2.Countdowns.Count, store.Countdowns.Count, "v3 backup restored countdowns");
                    ExpectEqual(store2.CalendarSubscriptions.Count, store.CalendarSubscriptions.Count, "v3 backup restored calendar_subscriptions");
                }
                finally
                {
                    try { if (Directory.Exists(wsDir2)) Directory.Delete(wsDir2, recursive: true); } catch { }
                }
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 10: v2.2.1 全量审计加固回归测试（显隐层级记忆/坐标持久化/提醒联动平移与撤销/离线负ID投递迁移/ICS EXDATE与RECURRENCE-ID/专注累计/远端日历订阅同步/云端AI补时）
        // =====================================================================
        private static void RunAuditHardeningV221Suite()
        {
            Console.WriteLine("==> [10/10] Running v2.2.1 Audit Hardening Suite (PinMode Memory, Reminder Auto-Shift, EXDATE/RECURRENCE-ID, Focus Accumulation & CalSub Sync)...");
            var tz = TimeZoneHelper.Resolve("Asia/Shanghai");
            string wsDir = Path.Combine(Path.GetTempPath(), $"guoqian_v221_test_{Guid.NewGuid():N}");

            try
            {
                // 1. 桌面显式隐藏 / 唤回保留原驻留层级（DesktopWallpaper vs FloatingTop）及阶位/坐标跨重启持久化
                using (var s1 = new WorkspaceCoordinator(wsDir, "2.2.1"))
                {
                    s1.SetPinMode(WorkspaceCoordinator.WindowPinMode.DesktopWallpaper);
                    s1.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                    s1.SetDockedSide(WorkspaceCoordinator.DockSide.Left);
                    s1.SaveWindowPosition(288, 164);
                    s1.HideDesktopSticker();
                    ExpectEqual(s1.PinMode, WorkspaceCoordinator.WindowPinMode.TrayOnly, "HideDesktopSticker transitions to TrayOnly");
                    s1.ShowDesktopSticker();
                    ExpectEqual(s1.PinMode, WorkspaceCoordinator.WindowPinMode.DesktopWallpaper, "ShowDesktopSticker restores DesktopWallpaper");

                    s1.SetPinMode(WorkspaceCoordinator.WindowPinMode.FloatingTop);
                    s1.HideDesktopSticker();
                    s1.ShowDesktopSticker();
                    ExpectEqual(s1.PinMode, WorkspaceCoordinator.WindowPinMode.FloatingTop, "ShowDesktopSticker restores FloatingTop");
                }

                using (var sRestart = new WorkspaceCoordinator(wsDir, "2.2.1"))
                {
                    ExpectEqual(sRestart.DesktopStage, WorkspaceCoordinator.CardStage.Expanded, "DesktopStage Expanded persisted across restart");
                    ExpectEqual(sRestart.DockedSide, WorkspaceCoordinator.DockSide.Left, "DockedSide Left persisted across restart");
                    ExpectEqual(sRestart.SavedWindowLeft, 288.0, "SavedWindowLeft persisted across restart");
                    ExpectEqual(sRestart.SavedWindowTop, 164.0, "SavedWindowTop persisted across restart");
                }

                using var store = new WorkspaceCoordinator(wsDir, "2.2.1");
                var storeTz = store.ActiveTimeZone;
                var (ty, tm, td) = TimeZoneHelper.ParseYmd(store.TodayYmd)!.Value;

                // 2. `remind_offset_min` SQLite 持久化 + 改期/光轴/朝排自动联动平移 `ReminderAt` + Undo 原子回滚
                string tenAm = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 10, 0, 0, storeTz));
                string nine45Am = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 9, 45, 0, storeTz));
                var offsetTask = store.CreateTask(new TaskDraft
                {
                    Title = "带提前15分钟提醒的组会",
                    PlanAt = tenAm,
                    ReminderAt = nine45Am,
                    RemindOffsetMin = 15
                })!;
                ExpectEqual(offsetTask.RemindOffsetMin, 15, "RemindOffsetMin persisted in SQLite on CreateTask");

                Expect(store.ScheduleTaskAtClock(offsetTask, store.TodayYmd, 15, 30), "Rescheduled task to 15:30 on timeline");
                var at1530 = store.TodayTasks.First(t => t.RealTaskId == offsetTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Hm(at1530.ReminderAt, storeTz), "15:15", "ReminderAt auto-shifted to 15:15 (-15m) on clock reschedule");

                store.PerformUndo(store.UndoStack.First());
                var undoneClock = store.TodayTasks.First(t => t.RealTaskId == offsetTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Hm(undoneClock.PlanAt, storeTz), "10:00", "Undo restored PlanAt 10:00");
                ExpectEqual(TimeZoneHelper.Hm(undoneClock.ReminderAt, storeTz), "09:45", "Undo restored ReminderAt 09:45");

                store.RescheduleTask(undoneClock, 1);
                string tomorrowYmd = TimeZoneHelper.ShiftYmd(store.TodayYmd, 1);
                store.SelectDay(tomorrowYmd);
                var tmrTask = store.SelectedDayTasks.First(t => t.RealTaskId == offsetTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Ymd(tmrTask.ReminderAt, storeTz), tomorrowYmd, "RescheduleTask(+1d) shifted ReminderAt date to tomorrow");
                ExpectEqual(TimeZoneHelper.Hm(tmrTask.ReminderAt, storeTz), "09:45", "RescheduleTask(+1d) preserved 09:45 reminder clock");

                int appliedSlots = store.ApplyDailyPlanSlots(new List<DailyPlanSlot>
                {
                    new() { Selected = true, TaskId = tmrTask.RealTaskId, Title = tmrTask.Title, StartHm = "16:00", EndHm = "16:45", Reason = "下午空档" }
                }, tomorrowYmd);
                ExpectEqual(appliedSlots, 1, "ApplyDailyPlanSlots updated 1 task");
                var slotShifted = store.SelectedDayTasks.First(t => t.RealTaskId == offsetTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Hm(slotShifted.ReminderAt, storeTz), "15:45", "ApplyDailyPlanSlots shifted ReminderAt to 15:45");
                store.SelectDay(store.TodayYmd);

                // 3. 离线 `negID -> serverID` 转正时迁移 `reminder_deliveries`，杜绝联机同步后重复响铃
                string cacheDbPath = Path.Combine(wsDir, "online_cache_mig.sqlite");
                using (var cacheRepo = new LocalTaskRepository(cacheDbPath, seedStarterDataIfEmpty: false))
                {
                    string tempKey = "tmp_offline_rem_1";
                    string tenAmShanghai = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 21, 10, 0, 0, tz));
                    string nine45AmShanghai = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 21, 9, 45, 0, tz));
                    var offlineCreated = cacheRepo.CreateTask(new TaskDraft
                    {
                        Title = "离线已响铃任务",
                        PlanAt = tenAmShanghai,
                        ReminderAt = nine45AmShanghai,
                        RemindOffsetMin = 15
                    }, tz, useNegativeTempId: true, clientTempId: tempKey);
                    Expect(offlineCreated.Id < 0, "Allocated negative temp ID for offline online-cache task");
                    cacheRepo.MarkReminderDelivered(offlineCreated.Id, nine45AmShanghai);
                    cacheRepo.EnqueueMutation(new MutationItem { MutationId = "m_rem_mig", Op = MutationOp.TaskCreate, TempId = tempKey });
                    cacheRepo.CompleteOutboxPush(
                        new HashSet<string> { "m_rem_mig" },
                        new Dictionary<string, int> { [tempKey] = 501 },
                        new Dictionary<string, (int Status, string Message)>());

                    var dueAfterPromote = cacheRepo.FetchDueUndeliveredReminders(
                        tz,
                        TimeZoneHelper.Instant(2026, 12, 21, 9, 50, 0, tz));
                    Expect(!dueAfterPromote.Any(t => t.RealTaskId == 501), "Migrated reminder_deliveries prevents duplicate firing after negID -> 501 promotion");

                    // 6. 远端 `cal_subs` 基线落库与增量 `cal_sub` 删除同步
                    cacheRepo.ReplaceRemoteBaseline(
                        Array.Empty<TaskList>(),
                        Array.Empty<TaskTag>(),
                        Array.Empty<TaskItem>(),
                        Array.Empty<CompletionLogItem>(),
                        new List<RemoteCalendarSubscription>
                        {
                            new() { Id = 88, Url = "https://cal.example.com/team.ics", Name = "团队日历", Color = "#3B6E8C" }
                        });
                    Expect(cacheRepo.FetchCalendarSubscriptions().Any(s => s.RemoteId == 88 && s.Name == "团队日历"), "Remote cal_sub #88 synced in baseline");
                    cacheRepo.ApplyIncrementalDelta(new SyncPullResponse
                    {
                        Epoch = 1,
                        NextSeq = 2,
                        HasMore = false,
                        FullReset = false,
                        Today = store.TodayYmd,
                        Upserts = new SyncUpsertPayload(),
                        Deletes = new List<SyncDeleteRecord> { new() { Entity = "cal_sub", Id = 88 } }
                    });
                    Expect(!cacheRepo.FetchCalendarSubscriptions().Any(s => s.RemoteId == 88), "Remote cal_sub #88 removed on incremental delete");
                }

                // 4. RFC 5545 `.ics` `EXDATE` 与乱序（前置）`RECURRENCE-ID` 单次改期覆写去重
                const string rfc5545OverrideIcs =
                    "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" +
                    "BEGIN:VEVENT\r\nUID:team-standup-2026@guoqian\r\n" +
                    "RECURRENCE-ID;TZID=Asia/Shanghai:20261216T090000\r\n" +
                    "DTSTART;TZID=Asia/Shanghai:20261216T110000\r\n" +
                    "DTEND;TZID=Asia/Shanghai:20261216T113000\r\n" +
                    "SUMMARY:晨会改至11点\r\nEND:VEVENT\r\n" +
                    "BEGIN:VEVENT\r\nUID:team-standup-2026@guoqian\r\n" +
                    "DTSTART;TZID=Asia/Shanghai:20261214T090000\r\n" +
                    "DTEND;TZID=Asia/Shanghai:20261214T093000\r\n" +
                    "RRULE:FREQ=DAILY;COUNT=4\r\n" +
                    "EXDATE;TZID=Asia/Shanghai:20261215T090000\r\n" +
                    "SUMMARY:每日晨会\r\nEND:VEVENT\r\nEND:VCALENDAR";
                var parsedOverrideEvents = IcsAndTimelineLayoutEngine.ParseIcsEvents(
                    rfc5545OverrideIcs,
                    9,
                    "研发日历",
                    "#3B6E8C",
                    TimeZoneHelper.Instant(2026, 12, 14, 0, 0, 0, tz),
                    TimeZoneHelper.Instant(2026, 12, 18, 23, 59, 0, tz),
                    tz);
                ExpectEqual(parsedOverrideEvents.Count, 3, "4-day RRULE minus 1 EXDATE with 1 RECURRENCE-ID override yields 3 events");
                Expect(!parsedOverrideEvents.Any(e => TimeZoneHelper.Ymd(e.StartIso, tz) == "2026-12-15"), "EXDATE 2026-12-15 excluded");
                var dec16Events = parsedOverrideEvents.Where(e => TimeZoneHelper.Ymd(e.StartIso, tz) == "2026-12-16").ToList();
                ExpectEqual(dec16Events.Count, 1, "RECURRENCE-ID override deduplicated master occurrence");
                ExpectEqual(dec16Events[0].Summary, "晨会改至11点", "RECURRENCE-ID override summary applied");
                ExpectEqual(TimeZoneHelper.Hm(dec16Events[0].StartIso, tz), "11:00", "RECURRENCE-ID override time 11:00 applied");

                // 5. 番茄钟 `FocusTickChanged` 解耦步进 + 自然结束落盘 `focus_minutes` + `SaveEveningReview` 保留已累计专注时长
                int tickEvents = 0;
                store.FocusTickChanged += () => tickEvents++;
                store.SetFocusDurationMinutes(5);
                store.ToggleFocusZipper(locked: true, taskTitle: "审计回归专注计时");
                for (int s = 0; s < 300; s++)
                {
                    store.StepFocusSecond();
                }
                ExpectEqual(tickEvents, 299, "StepFocusSecond fires lightweight FocusTickChanged event for intermediate ticks");
                ExpectEqual(store.IsFocusLocked, false, "Focus unlocked upon countdown reaching 0");
                Expect((store.SelectedDayReview?.FocusMinutes ?? 0) >= 5, "Completed focus session persisted 5m into daily_reviews");
                _ = store.SaveEveningReview(store.TodayYmd, "晚间复盘不覆盖白天的专注时长", deferRemainingToTomorrow: false);
                Expect((store.SelectedDayReview?.FocusMinutes ?? 0) >= 5, "SaveEveningReview preserved accumulated FocusMinutes >= 5");

                // 7. 云端 `/ai/parse-batch` 仅日期草稿与本地时刻/提醒词元融合补全
                string rawNl = "明天上午9点半组会汇报 提前15分钟提醒";
                string serverDateOnlyJson = $"{{\"tasks\":[{{\"title\":\"组会汇报\",\"plan_at\":\"{tomorrowYmd}\",\"priority\":1}}]}}";
                var serverDecoded = AiAssistantClient.DecodeLlmTasksJson(serverDateOnlyJson, store.Lists, storeTz)!;
                var enriched = AiAssistantClient.EnrichServerDraftsWithLocalTokens(serverDecoded, rawNl, store.Lists, store.Tags, storeTz);
                ExpectEqual(TimeZoneHelper.Hm(enriched[0].PlanIso, storeTz), "09:30", "Enriched date-only server draft with local 09:30 clock");
                ExpectEqual(enriched[0].RemindOffsetMin, 15, "Enriched date-only server draft with local 15m reminder offset");
                ExpectEqual(TimeZoneHelper.Hm(enriched[0].ReminderIso, storeTz), "09:15", "Enriched date-only server draft computed 09:15 ReminderIso");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 11: v2.2.2 UI交互/视觉层级/三拍空间动效回归测试（真实起落坐标飞果入签、子任务免幽灵飞果、渐进式折叠空间与一键昼夜圆幕换肤）
        // =====================================================================
        private static void RunUiVisualMotionV222Suite()
        {
            Console.WriteLine("==> [11/12] Running v2.2.2 UI Interaction, Progressive Stage & Spatial Flight Suite...");
            string wsDir = Path.Combine(Path.GetTempPath(), $"guoqian_v222_test_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "2.2.2");
                var storeTz = store.ActiveTimeZone;
                var (ty, tm, td) = TimeZoneHelper.ParseYmd(store.TodayYmd)!.Value;
                string todayNoon = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 12, 0, 0, storeTz));

                // 1. 渐进式展卷纵向空间折叠（静息收起番茄拉链条、一键折叠月历为单行周历带）
                ExpectEqual(store.IsFocusZipperExpanded, false, "Idle focus zipper starts collapsed by default to save 38px in Expanded stage");
                ExpectEqual(store.IsExpandedCalendarCollapsed, false, "Expanded month calendar starts open by default");
                store.SetFocusZipperExpanded(true);
                ExpectEqual(store.IsFocusZipperExpanded, true, "User can expand idle focus zipper from smart toolbar");
                store.ToggleFocusZipper(locked: true, taskTitle: "空间减负专注测试");
                store.ToggleFocusZipper(locked: false);
                ExpectEqual(store.IsFocusZipperExpanded, false, "Unlocking focus zipper cleanly tucks idle bar back");
                store.SetExpandedCalendarCollapsed(true);
                ExpectEqual(store.IsExpandedCalendarCollapsed, true, "Expanded calendar folds to single-row week ribbon on demand");

                // 2. 一键昼夜圆形帷幕换肤循环（全 6 套协调主题循环）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.EmberNight, "CycleThemeWithCurtain transitions SolarPaper -> EmberNight");
                ExpectEqual(store.ActiveThemeReveal?.PreviousTheme, WorkspaceCoordinator.ThemeStyle.SolarPaper, "ActiveThemeReveal records previous theme style");
                Expect(Math.Abs((store.ActiveThemeReveal?.OriginNormX ?? 0) - 0.93) <= 0.01, "ActiveThemeReveal records exact button OriginNormX");
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.MorningGlass, "CycleThemeWithCurtain transitions EmberNight -> MorningGlass");
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.BambooGrove, "CycleThemeWithCurtain transitions MorningGlass -> BambooGrove");
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.FestiveGilded, "CycleThemeWithCurtain transitions BambooGrove -> FestiveGilded");
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.IndigoStarlight, "CycleThemeWithCurtain transitions FestiveGilded -> IndigoStarlight");
                store.CycleThemeWithCurtain(0.93, 0.44);
                ExpectEqual(store.CurrentTheme, WorkspaceCoordinator.ThemeStyle.SolarPaper, "CycleThemeWithCurtain wraps IndigoStarlight -> SolarPaper");

                // 3. 三拍真实空间坐标抛物线飞果入签（从被点勾选钮真实坐标飞向竹签空槽；子任务勾选不产生幽灵顶签飞果）
                store.UpdateNextSkewerTailSlotNorm(0.71, 0.12);
                Expect(Math.Abs(store.NextSkewerTailSlotNormX - 0.71) <= 0.005, "ProgressSkewer tail slot X coordinate recorded");
                Expect(Math.Abs(store.NextSkewerTailSlotNormY - 0.12) <= 0.005, "ProgressSkewer tail slot Y coordinate recorded");

                var parentTask = store.CreateTask(new TaskDraft
                {
                    Title = "四象限右下格测试果签",
                    PlanAt = todayNoon,
                    Priority = 0
                })!;
                var childTask = store.CreateTask(new TaskDraft
                {
                    Title = "竹签子步骤不触发顶栏幽灵飞果",
                    ParentId = parentTask.RealTaskId
                })!;
                store.ClearActiveFlight();
                store.ToggleComplete(childTask, 0.22, 0.74);
                Expect(store.ActiveFlight == null, "Completing a subtask does not launch phantom flight to top ProgressSkewer");

                var latestParent = store.TodayTasks.First(t => t.RealTaskId == parentTask.RealTaskId);
                store.ToggleComplete(latestParent, 0.56, 0.81);
                Expect(store.ActiveFlight != null, "Completing top-level task launches spatial FlyingFruitEvent");
                Expect(Math.Abs((store.ActiveFlight?.StartNormX ?? 0) - 0.56) <= 0.005, "Flight launches from exact quadrant checkbox X (0.56)");
                Expect(Math.Abs((store.ActiveFlight?.StartNormY ?? 0) - 0.81) <= 0.005, "Flight launches from exact quadrant checkbox Y (0.81)");
                Expect(Math.Abs((store.ActiveFlight?.EndNormX ?? 0) - 0.71) <= 0.005, "Flight lands at exact reported skewer tail slot X (0.71)");
                Expect(Math.Abs((store.ActiveFlight?.EndNormY ?? 0) - 0.12) <= 0.005, "Flight lands at exact reported skewer tail slot Y (0.12)");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // Suite 12: v2.3.0 「四果百戏 · 专属微工坊」双端同构测试（延续链 prev_id、真串重排与拔签收印、网球14日落点、面包三炉七片、柠檬酸度计5m破冰与拖袋赋性）
        private static void RunFourFruitAteliersV23Suite()
        {
            Console.WriteLine("==> [12/12] Running v2.3.0 Four-Fruit Signature Ateliers, Continuation Chains & Pocket Endowment Suite...");
            string wsDir = Path.Combine(Path.GetTempPath(), $"guoqian_v230_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "2.3.0");
                var tz = store.ActiveTimeZone;
                string todayYmd = store.TodayYmd;
                var (ty, tm, td) = TimeZoneHelper.ParseYmd(todayYmd)!.Value;

                int hawListId = store.Lists.First(l => l.Kind == ListKind.Tanghulu).Id;
                int tennisListId = store.Lists.First(l => l.Kind == ListKind.Tennis).Id;
                int breadListId = store.Lists.First(l => l.Kind == ListKind.Bread).Id;

                // 1. 糖葫芦线性延续链（A -> B -> C、从中间节点追加永远接在链尾、同清单保留、跨清单自动断链、软删解绑与前驱被占后的独立还原）
                var c1 = store.CreateTask(new TaskDraft
                {
                    Title = "整理第三章实验方案",
                    ListId = hawListId,
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 9, 0, 0, tz))
                })!;
                store.ToggleComplete(c1);
                var c2 = store.AppendContinuationTask(c1, "跑通消融对比基线")!;
                ExpectEqual(c2.PrevId, c1.RealTaskId, "c2 links directly after c1");

                var c3 = store.AppendContinuationTask(c1, "绘制显著性误差图")!;
                ExpectEqual(c3.PrevId, c2.RealTaskId, "Appending from head c1 attaches after tail c2");

                var chainSnap = store.GetChainMembers(c2);
                ExpectEqual(chainSnap.Count, 3, "Ordered chain members [c1, c2, c3] count == 3");
                ExpectEqual(chainSnap[0].RealTaskId, c1.RealTaskId, "Chain head is c1");
                ExpectEqual(chainSnap[1].RealTaskId, c2.RealTaskId, "Chain middle is c2");
                ExpectEqual(chainSnap[2].RealTaskId, c3.RealTaskId, "Chain tail is c3");

                var refreshedC2 = chainSnap[1];
                ExpectEqual(refreshedC2.Chain?.Pos ?? 0, 2, "c2 chain pos == 2");
                ExpectEqual(refreshedC2.Chain?.Total ?? 0, 3, "c2 chain total == 3");
                Expect(refreshedC2.Chain != null && refreshedC2.Chain.Lit.SequenceEqual(new[] { true, false, false }), "Chain lit reflects completion states");

                store.UpdateTask(refreshedC2, updateListId: true, listId: hawListId);
                ExpectEqual(store.GetChainMembers(refreshedC2).Count, 3, "Moving to same list preserves continuation chain");

                var refreshedC3 = store.GetChainMembers(c1).Last();
                store.UpdateTask(refreshedC3, updateListId: true, listId: breadListId);
                ExpectEqual(store.GetChainMembers(c1).Count, 2, "Cross-list move detaches c3 from chain");

                var c4 = store.AppendContinuationTask(c1, "补充附录超参表")!;
                ExpectEqual(c4.PrevId, c2.RealTaskId, "c4 appended after new tail c2");
                var latestC2 = store.GetChainMembers(c1)[1];
                store.DeleteTaskWithEraser(latestC2);
                var deleteC2Ticket = store.UndoStack[0];
                ExpectEqual(store.GetChainMembers(c4).Count, 1, "Successor c4 detached cleanly when c2 soft-deleted");

                var c5 = store.AppendContinuationTask(c1, "抢占 c1 后继槽位的新环")!;
                ExpectEqual(c5.PrevId, c1.RealTaskId, "c5 lawfully claims c1 as predecessor");
                store.PerformUndo(deleteC2Ticket);
                var restoredC2 = store.GetChainMembers(latestC2).First();
                Expect(restoredC2.PrevId == null, "Restored c2 becomes standalone because c1 already acquired successor c5");
                ExpectEqual(store.GetChainMembers(c1).Count, 2, "c1 maintains single linear successor c5");

                // 2. 糖葫芦项目子果重排与满串「拔签盖收印」陈列架归档
                var proj = store.CreateTask(new TaskDraft { Title = "果签 v2.3 工坊验收", ListId = hawListId })!;
                var subA = store.CreateTask(new TaskDraft { Title = "子果A", ListId = hawListId, ParentId = proj.RealTaskId })!;
                var subB = store.CreateTask(new TaskDraft { Title = "子果B", ListId = hawListId, ParentId = proj.RealTaskId })!;
                var subC = store.CreateTask(new TaskDraft { Title = "子果C", ListId = hawListId, ParentId = proj.RealTaskId })!;

                store.ReorderSubtasks(proj.RealTaskId, new[] { subC.Id, subA.Id, subB.Id });
                Expect(store.SubtasksByParent[proj.Id].Select(x => x.Id).SequenceEqual(new[] { subC.Id, subA.Id, subB.Id }), "ReorderSubtasks persists custom berry order");

                store.ToggleComplete(subC);
                store.ToggleComplete(subA);
                store.ToggleComplete(subB);
                ExpectEqual(store.PendingSealPromptTaskId, proj.RealTaskId, "Completing last berry arms PendingSealPromptTaskId");

                var latestProj = store.TanghuluProjectTasks.First(t => t.RealTaskId == proj.RealTaskId);
                store.SealTanghuluProject(latestProj);
                ExpectEqual(store.ActiveSealCeremonyTitle, "果签 v2.3 工坊验收", "Seal ceremony overlay activates with project title");
                Expect(store.SealedSkewers.Any(s => s.Id == proj.RealTaskId && s.BerryCount == 3), "Sealed project hung onto short-rail skewer rack");
                store.DismissSealCeremony();
                Expect(store.ActiveSealCeremonyTitle == null, "DismissSealCeremony clears ceremony overlay immediately");

                // 3. 网球对打球场：发球定拍舱 + 14日落点轨迹带 + 回球推进下次发球预告
                var unruledServe = store.CreateTask(new TaskDraft { Title = "晚间挥拍训练", ListId = tennisListId })!;
                Expect(store.UnruledTennisTasks.Any(t => t.RealTaskId == unruledServe.RealTaskId), "Unruled tennis task listed in serve setup bay");
                store.ApplyTennisServePreset(unruledServe, TennisServePreset.Daily);
                Expect(!store.UnruledTennisTasks.Any(t => t.RealTaskId == unruledServe.RealTaskId), "Serve preset graduates task out of unruled bay");

                var courtSnap1 = store.TennisCourtSnapshots.FirstOrDefault(s => s.Task.RealTaskId == unruledServe.RealTaskId);
                Expect(courtSnap1 != null, "Ruled tennis task enters court snapshots");
                ExpectEqual(courtSnap1?.Cells14Days.Count ?? 0, 14, "Tennis trajectory strip renders 14 daily cells");
                ExpectEqual(courtSnap1!.Cells14Days[^1], VolleyCellState.PendingToday, "Today cell starts as PendingToday before volley");

                store.ToggleComplete(courtSnap1.Task);
                var courtSnap2 = store.TennisCourtSnapshots.First(s => s.Task.RealTaskId == unruledServe.RealTaskId);
                ExpectEqual(courtSnap2.Cells14Days[^1], VolleyCellState.Returned, "Completing today's serve marks today cell as Returned");
                Expect(courtSnap2.NextServeLabel.Contains("明日"), "Next serve toast advances to tomorrow");

                // 4. 面包三炉烘焙坊：早/午/晚三炉时段分流、口粮配方幂等入炉与 7 片成条刻度
                var water1 = store.SeedBreadStaplePreset(BreadStaplePreset.MorningWater)!;
                var water2 = store.SeedBreadStaplePreset(BreadStaplePreset.MorningWater)!;
                ExpectEqual(water1.RealTaskId, water2.RealTaskId, "SeedBreadStaplePreset is idempotent for active pending preset");
                Expect(store.BreadBakerySnapshot.MorningTasks.Any(t => t.RealTaskId == water1.RealTaskId), "08:00 staple routed to morning oven");

                var noonBread = store.CreateTask(new TaskDraft
                {
                    Title = "午饭后散步十分钟",
                    ListId = breadListId,
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 13, 15, 0, tz))
                })!;
                var eveBread = store.CreateTask(new TaskDraft
                {
                    Title = "睡前温水泡脚",
                    ListId = breadListId,
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 21, 45, 0, tz))
                })!;
                Expect(store.BreadBakerySnapshot.NoonTasks.Any(t => t.RealTaskId == noonBread.RealTaskId), "13:15 bread routed to noon oven");
                Expect(store.BreadBakerySnapshot.EveningTasks.Any(t => t.RealTaskId == eveBread.RealTaskId), "21:45 bread routed to evening oven");
                store.ToggleComplete(noonBread);
                Expect(store.BreadBakerySnapshot.SliceLitCount >= 1, "Baking a bread tile lights loaf slices");

                // 5. 柠檬鲜榨破冰台（酸度计 + 5m 破冰首步微专注）与「拖入果袋即赋性」一键撤销
                string fiveDaysAgoYmd = TimeZoneHelper.ShiftYmd(todayYmd, -5);
                var (oy, om, od) = TimeZoneHelper.ParseYmd(fiveDaysAgoYmd)!.Value;
                var sourTask = store.CreateTask(new TaskDraft
                {
                    Title = "补齐上月实验设备采购报销单",
                    DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(oy, om, od, 10, 0, 0, tz)),
                    Priority = 2
                })!;
                int acidBefore = store.LemonAciditySnapshot.TotalAcidDegrees;
                Expect(acidBefore >= 5, "5-day overdue task contributes >= 5° to LemonAciditySnapshot");

                var sliceSub = store.SliceLemonIcebreaker(sourTask, startFiveMinFocus: true);
                Expect(sliceSub != null, "SliceLemonIcebreaker generates 5-minute starter slice subtask");
                ExpectEqual(sliceSub?.DurationMin ?? 0, 5, "Icebreaker slice DurationMin == 5");
                ExpectEqual(store.IsFocusLocked, true, "startFiveMinFocus locks 5-minute Pomodoro");
                ExpectEqual(store.ActiveFocusSessionMinutes, 5, "Active Pomodoro session uses 5-minute icebreaker override");
                ExpectEqual(store.FocusDurationMinutes, 25, "User default FocusDurationMinutes (25m) preserved without overwrite");
                store.ToggleFocusZipper(false);

                store.ToggleComplete(sourTask);
                ExpectEqual(store.LemonAciditySnapshot.TotalAcidDegrees, acidBefore - 5, "Squeezing sour task immediately lowers global acid degrees by 5°");

                var inboxTask = store.CreateTask(new TaskDraft
                {
                    Title = "整理桌面参考文献归档",
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 16, 0, 0, tz))
                })!;
                Expect(inboxTask.ListId == null, "Inbox task starts with null ListId");
                bool endowed = store.EndowTaskIntoFruitPocket(inboxTask, FruitKind.Tennis);
                ExpectEqual(endowed, true, "EndowTaskIntoFruitPocket succeeds for non-recurring pending task");
                ExpectEqual(store.PendingServeRuleTaskId, inboxTask.RealTaskId, "Dropping into Tennis pocket arms inline serve preset prompt");
                var endowUndo = store.UndoStack[0];
                store.PerformUndo(endowUndo);
                var revertedInbox = store.SelectedDayTasks.FirstOrDefault(t => t.RealTaskId == inboxTask.RealTaskId);
                Expect(revertedInbox?.ListId == null, "Undoing pocket endowment restores original null inbox ListId");

                var recurGuardTask = store.CreateTask(new TaskDraft
                {
                    Title = "每日站会",
                    ListId = tennisListId,
                    DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 9, 30, 0, tz)),
                    Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 }
                })!;
                ExpectEqual(store.EndowTaskIntoFruitPocket(recurGuardTask, FruitKind.Bread), false, "Recurring tasks reject drag-to-pocket endowment to protect anchor");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 13: v2.3.1 独立审计 20 项回归加固（旧库补列迁移、全字段撤销、Outbox prev_id 剥离、柠檬过滤与原子赋性撤销）
        // =====================================================================
        private static void RunAuditHardeningV231Suite()
        {
            Console.WriteLine("==> [13/13] Running v2.3.1 Independent Audit Hardening (Legacy DB Migration, Full-Snapshot Undo, Outbox prev_id Rescue & Atelier Guards) Suite...");
            string wsDir = Path.Combine(Path.GetTempPath(), $"gq_v231_audit_{Guid.NewGuid():N}");
            Directory.CreateDirectory(wsDir);
            try
            {
                // 1. P0-1: 模拟旧版（无 prev_id / 无 remind_offset_min）数据库升级至 Schema v4 零异常、零丢数
                string legacyDbPath = Path.Combine(wsDir, "legacy_v22.sqlite");
                using (var rawConn = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = legacyDbPath }.ToString()))
                {
                    rawConn.Open();
                    using var cmd = rawConn.CreateCommand();
                    cmd.CommandText = @"
                        CREATE TABLE lists (
                            id INTEGER PRIMARY KEY AUTOINCREMENT,
                            name TEXT NOT NULL,
                            kind TEXT NOT NULL DEFAULT 'custom',
                            color TEXT NOT NULL DEFAULT '#86632F',
                            sort_order INTEGER NOT NULL DEFAULT 0,
                            updated_at TEXT NOT NULL
                        );
                        CREATE TABLE tags (
                            id INTEGER PRIMARY KEY AUTOINCREMENT,
                            name TEXT NOT NULL UNIQUE,
                            color TEXT NOT NULL DEFAULT '#86632F',
                            updated_at TEXT NOT NULL
                        );
                        CREATE TABLE tasks (
                            id INTEGER PRIMARY KEY AUTOINCREMENT,
                            list_id INTEGER,
                            parent_id INTEGER,
                            title TEXT NOT NULL,
                            notes TEXT NOT NULL DEFAULT '',
                            priority INTEGER NOT NULL DEFAULT 0,
                            due_at TEXT,
                            plan_at TEXT,
                            reminder_at TEXT,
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
                        INSERT INTO tasks (title, status, bucket, updated_at) VALUES ('老版本遗留果签', 'pending', 'active', '2026-12-01T00:00:00.000Z');
                    ";
                    cmd.ExecuteNonQuery();
                }

                var tz = TimeZoneInfo.Local;
                string todayYmd = TimeZoneHelper.TodayKey(tz);
                using (var migratedRepo = new LocalTaskRepository(legacyDbPath, seedStarterDataIfEmpty: false))
                {
                    var migratedToday = migratedRepo.FetchTasksForDay(todayYmd, todayYmd, tz);
                    Expect(migratedToday.Any(t => t.Title == "老版本遗留果签"), "Legacy DB upgraded smoothly to Schema v4 with existing task preserved");
                    var postHead = migratedRepo.CreateTask(new TaskDraft { Title = "升级后首环", RemindOffsetMin = 15 }, tz);
                    var postTail = migratedRepo.CreateTask(new TaskDraft { Title = "升级后次环", PrevId = postHead.Id }, tz);
                    ExpectEqual(postTail.PrevId, postHead.Id, "Upgraded legacy DB supports prev_id continuation chain writes");
                }

                // 2. P0-5: RetryPermanentErrorsInInbox 同时剥离载荷与本地临时行的 prev_id
                string rescueDbPath = Path.Combine(wsDir, "rescue_prev.sqlite");
                using (var rescueRepo = new LocalTaskRepository(rescueDbPath, seedStarterDataIfEmpty: false))
                {
                    int rescueListId = rescueRepo.FetchLists(todayYmd, tz).First().Id;
                    var rescuePrev = rescueRepo.CreateTask(new TaskDraft { Title = "远端已删前驱", ListId = rescueListId }, tz);
                    const string tmpKey = "tmp_chain_perm_err";
                    var localTempChainTask = rescueRepo.CreateTask(
                        new TaskDraft { Title = "跨清单失败延续链环", ListId = rescueListId, PrevId = rescuePrev.Id },
                        tz,
                        useNegativeTempId: true,
                        clientTempId: tmpKey);
                    ExpectEqual(localTempChainTask.PrevId, rescuePrev.Id, "Offline task starts with local PrevId");
                    rescueRepo.EnqueueMutation(new MutationItem
                    {
                        MutationId = "m_perm_prev",
                        Op = MutationOp.TaskCreate,
                        TempId = tmpKey,
                        Payload = new JsonObject
                        {
                            ["title"] = "跨清单失败延续链环",
                            ["list_id"] = rescueListId,
                            ["prev_id"] = rescuePrev.Id
                        }
                    });
                    rescueRepo.CompleteOutboxPush(
                        new HashSet<string>(),
                        new Dictionary<string, int>(),
                        new Dictionary<string, (int Status, string Message)>
                        {
                            ["m_perm_prev"] = (400, "Invalid cross-list prev_id")
                        });
                    ExpectEqual(rescueRepo.LoadPermanentErrorOutbox().Count, 1, "400 marks outbox item as permanent error");
                    rescueRepo.RetryPermanentErrorsInInbox();
                    var rescuedOutbox = rescueRepo.LoadOutbox(includePermanentErrors: true);
                    ExpectEqual(rescuedOutbox.Count, 1, "Rescued item returned to active outbox");
                    Expect(rescuedOutbox[0].Item.Payload?["list_id"] == null, "RetryPermanentErrorsInInbox stripped list_id");
                    Expect(rescuedOutbox[0].Item.Payload?["prev_id"] == null, "RetryPermanentErrorsInInbox stripped prev_id to break permanent error loop");
                    var rescuedLocalRow = rescueRepo.FetchTaskById(localTempChainTask.Id);
                    Expect(rescuedLocalRow?.ListId == null && rescuedLocalRow?.PrevId == null, "Local offline task row also cleared ListId and PrevId");
                }

                // 3. P0-2, P1-1, P1-2, P1-6, P1-9, P1-11: WorkspaceCoordinator 状态机回归
                using var store = new WorkspaceCoordinator(Path.Combine(wsDir, "ws"), "2.3.1");
                var storeTz = store.ActiveTimeZone;
                string sToday = store.TodayYmd;
                var (ty, tm, td) = TimeZoneHelper.ParseYmd(sToday)!.Value;
                int hawId = store.Lists.First(l => l.Kind == ListKind.Tanghulu).Id;
                int tennisId = store.Lists.First(l => l.Kind == ListKind.Tennis).Id;
                int lemonId = store.Lists.First(l => l.Kind == ListKind.Lemon).Id;

                var chA = store.CreateTask(new TaskDraft
                {
                    Title = "链首实验",
                    ListId = hawId,
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 10, 0, 0, storeTz))
                })!;
                var chB = store.AppendContinuationTask(chA, "链尾绘图")!;
                ExpectEqual(chB.PrevId, chA.RealTaskId, "chB linked after chA");

                store.ResizeTaskDuration(chB, 60);
                store.PerformUndo(store.UndoStack[0]);
                var chBAfterDurUndo = store.GetChainMembers(chA).Last();
                ExpectEqual(chBAfterDurUndo.PrevId, chA.RealTaskId, "Undo ResizeTaskDuration preserves PrevId continuation link");

                store.MoveTaskToQuadrant(chBAfterDurUndo, EisenhowerQuadrant.UrgentImportant);
                store.PerformUndo(store.UndoStack[0]);
                var chBAfterQuadUndo = store.GetChainMembers(chA).Last();
                ExpectEqual(chBAfterQuadUndo.PrevId, chA.RealTaskId, "Undo MoveTaskToQuadrant preserves PrevId continuation link");

                string origRecDue = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 9, 0, 0, storeTz));
                var recQuadTask = store.CreateTask(new TaskDraft
                {
                    Title = "每日固定晨读",
                    ListId = tennisId,
                    DueAt = origRecDue,
                    Priority = 0,
                    Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 }
                })!;
                store.MoveTaskToQuadrant(recQuadTask, EisenhowerQuadrant.NotUrgentImportant);
                var movedRec = store.TodayTasks.First(t => t.RealTaskId == recQuadTask.RealTaskId);
                ExpectEqual(movedRec.DueAt, origRecDue, "MoveTaskToQuadrant protects recurring task DueAt anchor from shifting to tomorrow");
                ExpectEqual(movedRec.Priority, 1, "MoveTaskToQuadrant still updates recurring task Priority");
                store.PerformUndo(store.UndoStack[0]);
                var undoneRec = store.TodayTasks.First(t => t.RealTaskId == recQuadTask.RealTaskId);
                Expect(undoneRec.Recur != null, "Undo MoveTaskToQuadrant preserves recurring rule");

                // 软删链首直接撤销自动重连后继；拖链首入 [柠檬] 果袋单票原子撤销
                var latestChA = store.GetChainMembers(chA).First();
                store.DeleteTaskWithEraser(latestChA);
                store.PerformUndo(store.UndoStack[0]);
                Expect(store.GetChainMembers(chA).Select(x => x.RealTaskId).SequenceEqual(new[] { chA.RealTaskId, chB.RealTaskId }),
                    "Immediate undo of soft-deleted predecessor re-attaches detached successor");

                int undoCountBeforeLemon = store.UndoStack.Count;
                var freshChA = store.GetChainMembers(chA).First();
                ExpectEqual(store.EndowTaskIntoFruitPocket(freshChA, FruitKind.Lemon), true, "Endow chA into Lemon pocket");
                ExpectEqual(store.UndoStack.Count, undoCountBeforeLemon + 1, "Dropping into Lemon pocket pushes exactly 1 atomic Undo ticket");
                store.SubtasksByParent.TryGetValue(chA.RealTaskId, out var autoSlices);
                ExpectEqual(autoSlices?.Count ?? 0, 1, "Lemon pocket endowment auto-created 1 5m icebreaker subtask");
                ExpectEqual(autoSlices?[0].ListId, lemonId, "Auto-created 5m slice subtask inherits Lemon ListId");

                store.PerformUndo(store.UndoStack[0]);
                store.SubtasksByParent.TryGetValue(chA.RealTaskId, out var afterUndoSlices);
                ExpectEqual(afterUndoSlices?.Count ?? 0, 0, "Single atomic Undo removes auto-created 5m slice subtask without orphan");
                var restoredChain = store.GetChainMembers(chA);
                ExpectEqual(restoredChain.First().ListId, hawId, "Atomic Undo restores chA back to Tanghulu list");
                Expect(restoredChain.Select(x => x.RealTaskId).SequenceEqual(new[] { chA.RealTaskId, chB.RealTaskId }),
                    "Atomic Undo re-attaches detached chain successor chB");

                // 柠檬破冰台排除改期至未来的任务与 Someday 搁置任务
                var lemonToday = store.CreateTask(new TaskDraft
                {
                    Title = "今日待榨柠檬签",
                    ListId = lemonId,
                    DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, 11, 0, 0, storeTz))
                })!;
                Expect(store.LemonAciditySnapshot.SortedSourTasks.Any(t => t.RealTaskId == lemonToday.RealTaskId), "Today's Lemon task appears in icebreaker");
                store.RescheduleTask(lemonToday, 1);
                Expect(!store.LemonAciditySnapshot.SortedSourTasks.Any(t => t.RealTaskId == lemonToday.RealTaskId), "Deferring Lemon task to tomorrow immediately removes it from icebreaker");

                string threeDaysAgo = TimeZoneHelper.ShiftYmd(sToday, -3);
                var (oy3, om3, od3) = TimeZoneHelper.ParseYmd(threeDaysAgo)!.Value;
                var lemonOverdue = store.CreateTask(new TaskDraft
                {
                    Title = "搁置暂缓陈酸签",
                    ListId = lemonId,
                    DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(oy3, om3, od3, 10, 0, 0, storeTz))
                })!;
                Expect(store.LemonAciditySnapshot.SortedSourTasks.Any(t => t.RealTaskId == lemonOverdue.RealTaskId), "Overdue task starts in icebreaker");
                store.ApplyTriageDecision(lemonOverdue, WorkspaceCoordinator.TriageDecision.MoveToSomeday);
                Expect(!store.LemonAciditySnapshot.SortedSourTasks.Any(t => t.RealTaskId == lemonOverdue.RealTaskId), "Moving overdue task to Someday removes it from LemonAciditySnapshot");

                // ApplyTennisServePreset 拦截子任务，且周末创建的工作日发球自动对齐至下周一并平移提醒
                var subGuardParent = store.CreateTask(new TaskDraft { Title = "网球父项", ListId = tennisId })!;
                var subGuardChild = store.CreateTask(new TaskDraft { Title = "网球子果", ListId = tennisId, ParentId = subGuardParent.RealTaskId })!;
                store.ApplyTennisServePreset(subGuardChild, TennisServePreset.Daily);
                var fetchedChild = store.SubtasksByParent[subGuardParent.RealTaskId].FirstOrDefault(s => s.RealTaskId == subGuardChild.RealTaskId);
                Expect(fetchedChild?.Recur == null, "ApplyTennisServePreset rejects subtasks to uphold top-level recurrence invariant");

                string satDue = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 26, 9, 0, 0, storeTz));
                string satRem = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(2026, 12, 26, 8, 45, 0, storeTz));
                var satServeTask = store.CreateTask(new TaskDraft
                {
                    Title = "周末建立的工作日晨练",
                    ListId = tennisId,
                    DueAt = satDue,
                    ReminderAt = satRem,
                    RemindOffsetMin = 15
                })!;
                store.ApplyTennisServePreset(satServeTask, TennisServePreset.WeekdayMonFri);
                var alignedSnap = store.TennisCourtSnapshots.FirstOrDefault(s => s.Task.RealTaskId == satServeTask.RealTaskId);
                ExpectEqual(TimeZoneHelper.Ymd(alignedSnap?.Task.DueAt, storeTz), "2026-12-28", "Saturday WeekdayMonFri serve seed aligned to Monday 2026-12-28");
                ExpectEqual(TimeZoneHelper.Ymd(alignedSnap?.Task.ReminderAt, storeTz), "2026-12-28", "Reminder date shifted alongside aligned Monday seed");
                ExpectEqual(TimeZoneHelper.Hm(alignedSnap?.Task.ReminderAt, storeTz), "08:45", "Reminder clock 08:45 preserved after seed alignment");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }

        // =====================================================================
        // Suite 14: v3.1.0 双端三栏单主舞台、置顶倒数日上限 2 条、近期 14 天流与白话节气回执自检
        // =====================================================================
        private static void RunSmoothStageAndUxInvariantsV310Suite()
        {
            Console.WriteLine("==> [14/14] Running v3.1.0 Smooth Stage Spine, Max-2 Pinned Countdown Cap & Plain Copy Invariants Suite...");
            string wsDir = Path.Combine(Path.GetTempPath(), $"gq_v310_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(wsDir, "3.1.0");
                var tz = store.ActiveTimeZone;
                string today = store.TodayYmd;

                // 1. 三栏单主舞台状态机：收起回 Compact 时自动复位隐藏筛选与页签，防止小窗列表莫名空白
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                store.SetPrimaryTab(PrimaryWorkspaceTab.Lists);
                store.SetScheduleLens(ScheduleLens.Upcoming14Days);
                store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.Someday);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Compact);
                ExpectEqual(store.PrimaryTab, PrimaryWorkspaceTab.Today, "Collapsing to Compact resets PrimaryTab to Today");
                ExpectEqual(store.ActiveBasketFilter, WorkspaceCoordinator.BasketFilter.All, "Collapsing to Compact resets ActiveBasketFilter to All");

                // 2. 置顶倒数日最多保留 2 条硬约束
                var cdA = store.SaveCountdown(null, "倒数里程碑 A", TimeZoneHelper.ShiftYmd(today, 10), CountdownRecurrence.None, FruitKind.Tanghulu, isPinned: true);
                var cdB = store.SaveCountdown(null, "倒数里程碑 B", TimeZoneHelper.ShiftYmd(today, 20), CountdownRecurrence.None, FruitKind.Tennis, isPinned: true);
                var cdC = store.SaveCountdown(null, "倒数里程碑 C", TimeZoneHelper.ShiftYmd(today, 30), CountdownRecurrence.None, FruitKind.Bread, isPinned: true);
                Expect(cdA != null && cdB != null && cdC != null, "Created 3 countdown items");
                var pinned = store.Countdowns.Where(c => c.IsPinned).ToList();
                Expect(pinned.Count <= 2, $"SaveCountdown enforces max-2 pinned countdown cap (got {pinned.Count})");
                Expect(pinned.Any(c => c.Id == cdC!.Id), "Newest pinned countdown C stays pinned");

                // 3. 近期 14 天日程流与待定清单（Someday）闭环
                string plus4Ymd = TimeZoneHelper.ShiftYmd(today, 4);
                var (py, pm, pd) = TimeZoneHelper.ParseYmd(plus4Ymd)!.Value;
                var upTask = store.CreateTask(new TaskDraft
                {
                    Title = "四天后产品体验复查",
                    PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(py, pm, pd, 14, 0, 0, tz))
                })!;
                var upcomingGroups = store.FetchUpcoming14DayGroups();
                Expect(upcomingGroups.Any(g => g.Ymd == plus4Ymd && g.Items.Any(i => i.RealTaskId == upTask.RealTaskId)),
                    "FetchUpcoming14DayGroups surfaces +4d scheduled task");

                store.ApplyTriageDecision(upTask, WorkspaceCoordinator.TriageDecision.MoveToSomeday);
                Expect(store.SomedayTasks.Any(t => t.RealTaskId == upTask.RealTaskId), "Moved task appears in SomedayTasks");

                // 4. 二十四节气印语与四象限标题均为自然现代中文
                ExpectEqual(EisenhowerQuadrant.UrgentImportant.Title(), "重要且紧急", "Quadrant title uses plain modern Chinese");
                var sampleSeals = SeasonalSealEngine.ComputeSeals(Array.Empty<SeasonalSealEngine.CompletionDayRecord>());
                ExpectEqual(sampleSeals.Count, 24, "SeasonalSealEngine computes all 24 solar terms");
                Expect(sampleSeals.All(s => !string.IsNullOrWhiteSpace(s.Motto)), "All 24 solar term mottos populated cleanly");
            }
            finally
            {
                try { if (Directory.Exists(wsDir)) Directory.Delete(wsDir, recursive: true); } catch { }
            }
        }
    }
}
