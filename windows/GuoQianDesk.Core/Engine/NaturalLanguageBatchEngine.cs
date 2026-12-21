using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Core.Engine
{
    /// <summary>
    /// 「灵犀拟签」离线多句段落拆解、上下文日期锚点继承、启发式步骤分解与空闲时间盒排程引擎（与 macOS `NaturalLanguageBatchEngine.swift` 1:1 同构）。
    /// </summary>
    public static class NaturalLanguageBatchEngine
    {
        public static List<ProposedTaskDraft> ParseBatch(
            string rawText,
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            TimeZoneInfo tz,
            DateTimeOffset? now = null)
        {
            var instantNow = now ?? DateTimeOffset.UtcNow;
            var normalized = (rawText ?? "").Replace("\r\n", "\n").Replace("\r", "\n");
            var rawLines = normalized.Split('\n');

            var results = new List<ProposedTaskDraft>();
            string? runningContextDayYmd = null;

            foreach (var line in rawLines)
            {
                var trimmedRight = line.TrimEnd();
                if (string.IsNullOrWhiteSpace(trimmedRight))
                    continue;

                if (results.Count > 0 && ExtractIndentedSubtask(trimmedRight) is string subTitle)
                {
                    results[results.Count - 1].Subtasks.Add(subTitle);
                    continue;
                }

                var clauses = SplitTopLevelLineIntoClauses(trimmedRight);
                foreach (var clause in clauses)
                {
                    var cleanedClause = StripLeadingBulletOrNumber(clause);
                    if (string.IsNullOrEmpty(cleanedClause)) continue;

                    var (headText, inlineSubs) = ExtractInlineParentheticalStepsIfGoal(cleanedClause);

                    var parsed = QuickCaptureParser.Parse(
                        headText,
                        lists,
                        tags,
                        tz,
                        instantNow,
                        runningContextDayYmd);

                    if (!string.IsNullOrEmpty(parsed.ExplicitDateYmd))
                        runningContextDayYmd = parsed.ExplicitDateYmd;

                    var inferredFruit = parsed.FruitKind ?? InferFruitKind(
                        parsed.Title,
                        hasRecur: parsed.Recur != null,
                        hasSubtasks: inlineSubs.Count > 0);
                    int? resolvedListId = parsed.ListId ?? lists.FirstOrDefault(l => l.Kind.ToFruit() == inferredFruit)?.Id;

                    results.Add(new ProposedTaskDraft
                    {
                        Selected = true,
                        Title = parsed.Title,
                        FruitKind = inferredFruit,
                        ListId = resolvedListId,
                        PlanIso = parsed.PlanIso,
                        DueIso = parsed.DueIso,
                        ReminderIso = parsed.ReminderIso,
                        RemindOffsetMin = parsed.RemindOffsetMin,
                        DurationMin = parsed.DurationMin,
                        Priority = parsed.Priority,
                        TagNames = new List<string>(parsed.TagNames),
                        Subtasks = inlineSubs
                    });
                }
            }

            return results.Take(20).ToList();
        }

        private static string? ExtractIndentedSubtask(string line)
        {
            var body = line.Trim();
            if (body.StartsWith("└", StringComparison.Ordinal) ||
                body.StartsWith("├", StringComparison.Ordinal) ||
                body.StartsWith("子步骤:", StringComparison.Ordinal) ||
                body.StartsWith("子步骤：", StringComparison.Ordinal) ||
                body.StartsWith("子任务:", StringComparison.Ordinal) ||
                body.StartsWith("子任务：", StringComparison.Ordinal))
            {
                var stripped = Regex.Replace(body, @"^(?:[└├]\s*─*\s*|子(?:步骤|任务)[:：]\s*)", "").Trim();
                return string.IsNullOrEmpty(stripped) ? null : stripped;
            }

            int indentWidth = 0;
            foreach (char c in line)
            {
                if (c == ' ') indentWidth += 1;
                else if (c == '\t') indentWidth += 2;
                else break;
            }
            if (indentWidth >= 2)
            {
                var stripped = StripLeadingBulletOrNumber(body);
                return string.IsNullOrEmpty(stripped) ? null : stripped;
            }
            return null;
        }

        private static List<string> SplitTopLevelLineIntoClauses(string line)
        {
            string work = line.Trim();
            string[] connectors = { "；另外", "，另外", ",另外", "；还有", "，还有", "；顺便", "，顺便", "；同时", "，同时" };
            foreach (var c in connectors)
                work = work.Replace(c, "；", StringComparison.Ordinal);

            var parts = new List<string>();
            var buf = new System.Text.StringBuilder();
            int parenDepth = 0;

            for (int i = 0; i < work.Length; i++)
            {
                char ch = work[i];
                if (ch is '(' or '（' or '[' or '【')
                {
                    parenDepth++;
                    buf.Append(ch);
                    continue;
                }
                if (ch is ')' or '）' or ']' or '】')
                {
                    parenDepth = Math.Max(0, parenDepth - 1);
                    buf.Append(ch);
                    continue;
                }
                if (parenDepth == 0 && (ch == '；' || ch == ';' || ch == '。'))
                {
                    var candidate = buf.ToString().Trim();
                    if (!string.IsNullOrEmpty(candidate)) parts.Add(candidate);
                    buf.Clear();
                    continue;
                }
                if (parenDepth == 0 && (ch == '，' || ch == ','))
                {
                    var rest = work.Substring(i + 1).TrimStart();
                    var candidate = buf.ToString().Trim();
                    if (StartsWithTimeOrScheduleAnchor(rest) && !string.IsNullOrEmpty(candidate) && !IsBareDatePrefixOnly(candidate))
                    {
                        parts.Add(candidate);
                        buf.Clear();
                        continue;
                    }
                }
                buf.Append(ch);
            }

            var tail = buf.ToString().Trim();
            if (!string.IsNullOrEmpty(tail)) parts.Add(tail);
            return parts;
        }

        private static bool StartsWithTimeOrScheduleAnchor(string s)
        {
            string[] prefixes =
            {
                "今天", "明天", "后天", "大后天", "今晚", "明早", "明晚",
                "早上", "上午", "中午", "下午", "傍晚", "晚上", "凌晨",
                "周一", "周二", "周三", "周四", "周五", "周六", "周日", "周天",
                "下周", "本周", "这周", "每天", "每周", "每月", "工作日", "法定工作日", "截止"
            };
            if (prefixes.Any(p => s.StartsWith(p, StringComparison.Ordinal)))
                return true;
            return Regex.IsMatch(s, @"^\d{1,2}(?:[:点号月/-])");
        }

        private static bool IsBareDatePrefixOnly(string s)
        {
            return s is "今天" or "明天" or "后天" or "大后天" or "本周" or "下周"
                or "周一" or "周二" or "周三" or "周四" or "周五" or "周六" or "周日";
        }

        private static string StripLeadingBulletOrNumber(string s)
        {
            return Regex.Replace(
                s ?? "",
                @"^\s*(?:[\-\*•·▪▸►]|(?:\(\d{1,2}\)|（\d{1,2}）|\d{1,2}[\.、\)）]|[①②③④⑤⑥⑦⑧⑨⑩]))\s*",
                "").Trim();
        }

        private static (string Head, List<string> Subtasks) ExtractInlineParentheticalStepsIfGoal(string s)
        {
            var pm = Regex.Match(s, @"[\(（]([^()（）]{4,160}?[、/，,][^()（）]{2,160}?)[\)）]");
            if (pm.Success)
            {
                var items = pm.Groups[1].Value
                    .Split(new[] { '、', '/', '，', ',' }, StringSplitOptions.RemoveEmptyEntries)
                    .Select(x => x.Trim())
                    .Where(x => x.Length is >= 2 and <= 40)
                    .ToList();
                if (items.Count is >= 2 and <= 8)
                {
                    string before = s.Substring(0, pm.Index).Trim();
                    string after = s.Substring(pm.Index + pm.Length).Trim();
                    string combined = string.Join(" ", new[] { before, after }.Where(p => !string.IsNullOrEmpty(p)));
                    if (combined.Length >= 2)
                        return (combined, items);
                }
            }

            var cm = Regex.Match(s, @"^(.{3,40}?)(?<!\d)[:：]([^()（）]{4,140}?[、/，,][^()（）]{2,140}?)$");
            if (cm.Success)
            {
                var head = cm.Groups[1].Value.Trim();
                var items = cm.Groups[2].Value
                    .Split(new[] { '、', '/', '，', ',' }, StringSplitOptions.RemoveEmptyEntries)
                    .Select(x => x.Trim())
                    .Where(x => x.Length is >= 2 and <= 40)
                    .ToList();
                if (items.Count is >= 2 and <= 8)
                    return (head, items);
            }

            return (s, new List<string>());
        }

        public static FruitKind InferFruitKind(string title, bool hasRecur, bool hasSubtasks)
        {
            if (hasRecur) return FruitKind.Tennis;
            if (hasSubtasks) return FruitKind.Tanghulu;

            string[] projectKeywords =
            {
                "答辩", "论文", "实验", "报告", "开发", "设计", "方案", "初稿", "终稿",
                "评审", "重构", "项目", "汇报", "PPT", "ppt", "章节", "投稿", "复盘", "调研"
            };
            if (projectKeywords.Any(k => title.Contains(k, StringComparison.OrdinalIgnoreCase)))
                return FruitKind.Tanghulu;
            return FruitKind.Bread;
        }

        public static List<DecomposeStepItem> HeuristicDecompose(string title, string notes = "")
        {
            var noteItems = (notes ?? "")
                .Replace("\r\n", "\n")
                .Split(new[] { '\n', '；', ';' }, StringSplitOptions.RemoveEmptyEntries)
                .Select(StripLeadingBulletOrNumber)
                .Where(x => x.Length is >= 2 and <= 60)
                .ToList();

            if (noteItems.Count >= 2)
                return noteItems.Take(8).Select(t => new DecomposeStepItem { Title = t, DurationMin = 25 }).ToList();

            if (title.Contains("答辩", StringComparison.Ordinal) ||
                title.Contains("汇报", StringComparison.Ordinal) ||
                title.Contains("PPT", StringComparison.OrdinalIgnoreCase) ||
                title.Contains("演讲", StringComparison.Ordinal))
            {
                return new List<DecomposeStepItem>
                {
                    new() { Title = "梳理核心结论大纲与页面骨架", DurationMin = 25 },
                    new() { Title = "汇总关键数据图表与对比素材", DurationMin = 40 },
                    new() { Title = "完成幻灯片主视觉排版与逐页讲稿", DurationMin = 45 },
                    new() { Title = "完整计时试讲演练并准备问答预案", DurationMin = 30 }
                };
            }

            if (title.Contains("论文", StringComparison.Ordinal) ||
                title.Contains("投稿", StringComparison.Ordinal) ||
                title.Contains("撰写", StringComparison.Ordinal) ||
                title.Contains("报告", StringComparison.Ordinal))
            {
                return new List<DecomposeStepItem>
                {
                    new() { Title = "列定章节结构提纲与核心论点", DurationMin = 25 },
                    new() { Title = "核对实验数据、图表编号与引用文献", DurationMin = 35 },
                    new() { Title = "专注完成核心段落初稿撰写", DurationMin = 50 },
                    new() { Title = "通读润色措辞与格式规范终检", DurationMin = 25 }
                };
            }

            if (title.Contains("开发", StringComparison.Ordinal) ||
                title.Contains("代码", StringComparison.Ordinal) ||
                title.Contains("修复", StringComparison.Ordinal) ||
                title.Contains("上线", StringComparison.Ordinal) ||
                title.Contains("发布", StringComparison.Ordinal))
            {
                return new List<DecomposeStepItem>
                {
                    new() { Title = "确认接口契约、数据边界与改动范围", DurationMin = 20 },
                    new() { Title = "实现核心逻辑与交互状态流转", DurationMin = 45 },
                    new() { Title = "补齐边界单元测试与回归自检", DurationMin = 30 },
                    new() { Title = "打包验收并整理变更说明", DurationMin = 20 }
                };
            }

            if (title.Contains("考试", StringComparison.Ordinal) ||
                title.Contains("复习", StringComparison.Ordinal) ||
                title.Contains("备考", StringComparison.Ordinal))
            {
                return new List<DecomposeStepItem>
                {
                    new() { Title = "盘点考纲重点章节与薄弱清单", DurationMin = 20 },
                    new() { Title = "精读核心知识点并整理速记卡片", DurationMin = 45 },
                    new() { Title = "限时完成一套真题/习题演练", DurationMin = 45 },
                    new() { Title = "复盘错题原因并归档易错点", DurationMin = 25 }
                };
            }

            string shortGoal = title.Length > 14 ? title.Substring(0, 14) : title;
            return new List<DecomposeStepItem>
            {
                new() { Title = $"明确「{shortGoal}」交付标准与所需材料", DurationMin = 15 },
                new() { Title = $"推进「{shortGoal}」核心主体第一阶段", DurationMin = 40 },
                new() { Title = "核查关键细节、补齐缺漏项", DurationMin = 25 },
                new() { Title = "收尾定稿并完成归档确认", DurationMin = 15 }
            };
        }

        public static List<DailyPlanSlot> PackSmartDailySlots(
            string dateYmd,
            IReadOnlyList<TaskItem> tasksOnOrForDay,
            IReadOnlyList<SubscribedCalendarEvent> icsEvents,
            string todayYmd,
            TimeZoneInfo tz,
            DateTimeOffset? now = null)
        {
            var instantNow = now ?? DateTimeOffset.UtcNow;
            var busyIntervals = new List<(int Start, int End, string Label)>();
            var fixedSlots = new List<DailyPlanSlot>();

            foreach (var ev in icsEvents.Where(e => !e.AllDay))
            {
                if (TimeZoneHelper.ParseIso(ev.StartIso, tz) is not DateTimeOffset sDt ||
                    TimeZoneHelper.ParseIso(ev.EndIso, tz) is not DateTimeOffset eDt)
                    continue;

                var sw = TimeZoneHelper.GetWallParts(sDt, tz);
                var ew = TimeZoneHelper.GetWallParts(eDt, tz);
                if (sw.Ymd != dateYmd && ew.Ymd != dateYmd) continue;

                int sMin = string.CompareOrdinal(sw.Ymd, dateYmd) < 0 ? 0 : (sw.Hour * 60 + sw.Minute);
                int eMin = string.CompareOrdinal(ew.Ymd, dateYmd) > 0 ? 1440 : Math.Max(sMin + 15, ew.Hour * 60 + ew.Minute);
                busyIntervals.Add((sMin, eMin, ev.Summary));
            }

            var untimedCandidates = new List<TaskItem>();
            foreach (var task in tasksOnOrForDay)
            {
                if (task.Status != TaskStatus.Pending || task.ParentId != null || task.IsSyntheticCompletionRow)
                    continue;

                if (TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset dt)
                {
                    var wp = TimeZoneHelper.GetWallParts(dt, tz);
                    bool hasClock = !(wp.Hour == 0 && wp.Minute == 0 && wp.Second == 0);
                    if (wp.Ymd == dateYmd && hasClock)
                    {
                        int sMin = wp.Hour * 60 + wp.Minute;
                        int dur = Math.Clamp(task.DurationMin ?? 30, 15, 240);
                        int eMin = Math.Min(23 * 60 + 45, sMin + dur);
                        busyIntervals.Add((sMin, eMin, task.Title));
                        fixedSlots.Add(new DailyPlanSlot
                        {
                            Selected = false,
                            TaskId = task.RealTaskId,
                            Title = task.Title,
                            StartHm = FormatHm(sMin),
                            EndHm = FormatHm(eMin),
                            Reason = "保留既有定点安排"
                        });
                        continue;
                    }
                }

                if (task.Recur == null)
                    untimedCandidates.Add(task);
            }

            untimedCandidates.Sort((a, b) =>
            {
                int aOd = OverdueDays(a, todayYmd, tz);
                int bOd = OverdueDays(b, todayYmd, tz);
                if (aOd != bOd) return bOd.CompareTo(aOd);
                if (a.Priority != b.Priority) return b.Priority.CompareTo(a.Priority);
                int aProj = a.FruitKind == FruitKind.Tanghulu ? 1 : 0;
                int bProj = b.FruitKind == FruitKind.Tanghulu ? 1 : 0;
                if (aProj != bProj) return bProj.CompareTo(aProj);
                return a.SortOrder.CompareTo(b.SortOrder);
            });

            int cursorMin = 9 * 60;
            int dayLimitMin = 21 * 60 + 30;
            if (dateYmd == todayYmd)
            {
                var wp = TimeZoneHelper.GetWallParts(instantNow, tz);
                int roundedNow = ((wp.Hour * 60 + wp.Minute + 14) / 15) * 15;
                if (roundedNow >= 22 * 60 + 45)
                {
                    cursorMin = 9 * 60;
                    dayLimitMin = 23 * 60 + 30;
                }
                else
                {
                    cursorMin = Math.Max(8 * 60 + 30, roundedNow);
                    dayLimitMin = Math.Max(21 * 60 + 30, Math.Min(23 * 60 + 45, cursorMin + 180));
                }
            }
            int continuousPackedMin = 0;
            var proposed = new List<DailyPlanSlot>();

            foreach (var task in untimedCandidates.Take(12))
            {
                int dur = Snap15(Math.Clamp(task.DurationMin ?? (task.FruitKind == FruitKind.Tanghulu ? 45 : 30), 15, 180));
                if (continuousPackedMin >= 90)
                {
                    cursorMin += 15;
                    continuousPackedMin = 0;
                }

                if (FindNextFreeStart(cursorMin, dur, dayLimitMin, busyIntervals) is not int slotStart)
                    continue;

                int slotEnd = slotStart + dur;
                busyIntervals.Add((slotStart, slotEnd, task.Title));
                cursorMin = slotEnd;
                continuousPackedMin += dur;

                int od = OverdueDays(task, todayYmd, tz);
                string reason = od > 0
                    ? $"积压 {od} 天优先清酸，避开已有会议空窗"
                    : (task.Priority >= 2
                        ? "急件优先卡位最近整块空闲时段"
                        : (task.FruitKind == FruitKind.Tanghulu
                            ? "项目主线任务，安排完整专注时间盒"
                            : "穿插填入日程空隙，节奏张弛有度"));

                proposed.Add(new DailyPlanSlot
                {
                    Selected = true,
                    TaskId = task.RealTaskId,
                    Title = task.Title,
                    StartHm = FormatHm(slotStart),
                    EndHm = FormatHm(slotEnd),
                    Reason = reason
                });
            }

            return fixedSlots.Concat(proposed)
                .OrderBy(s => s.StartHm, StringComparer.Ordinal)
                .ToList();
        }

        private static int? FindNextFreeStart(
            int startMin,
            int duration,
            int limit,
            List<(int Start, int End, string Label)> busy)
        {
            int candidate = ((startMin + 14) / 15) * 15;
            while (candidate + duration <= limit)
            {
                var hit = busy.FirstOrDefault(b => candidate < b.End && (candidate + duration) > b.Start);
                if (hit.End > 0 && candidate < hit.End && (candidate + duration) > hit.Start)
                {
                    candidate = ((hit.End + 14) / 15) * 15;
                }
                else
                {
                    return candidate;
                }
            }
            return null;
        }

        private static int Snap15(int mins) => Math.Max(15, ((mins + 7) / 15) * 15);

        private static string FormatHm(int totalMinutes)
        {
            int clamped = Math.Clamp(totalMinutes, 0, 23 * 60 + 59);
            return $"{clamped / 60:D2}:{clamped % 60:D2}";
        }

        private static int OverdueDays(TaskItem task, string todayYmd, TimeZoneInfo tz)
        {
            if (TimeZoneHelper.Ymd(task.EffectiveIso, tz) is not string ymd || string.CompareOrdinal(ymd, todayYmd) >= 0)
                return 0;
            return Math.Max(0, TimeZoneHelper.DiffDays(ymd, todayYmd));
        }
    }
}
