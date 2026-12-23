using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Core.Engine
{
    /// <summary>
    /// 一句话自然语言快速添加解析器（1:1 严格对齐 `shared/capture.ts` 及 macOS `QuickCaptureParser.swift` 全部 6 项边界修复）。
    /// </summary>
    public static class QuickCaptureParser
    {
        public enum ChipKind { Date, Deadline, Recur, List, Tag, Priority, Duration, Bucket, Reminder }

        public sealed record CaptureChip(ChipKind Kind, string Text, FruitKind? FruitKind = null);

        public sealed class ParsedCapture
        {
            public string Title { get; set; } = "";
            public int? ListId { get; set; }
            public string? ListName { get; set; }
            public FruitKind? FruitKind { get; set; }
            public List<string> TagNames { get; set; } = new();
            public List<int> MatchedTagIds { get; set; } = new();
            public List<string> NewTagNames { get; set; } = new();
            public string? PlanIso { get; set; }
            public string? DueIso { get; set; }
            public string? ReminderIso { get; set; }
            public int? RemindOffsetMin { get; set; }
            public string? ExplicitDateYmd { get; set; }
            public RecurRule? Recur { get; set; }
            public int Priority { get; set; }
            public int? DurationMin { get; set; }
            public TaskBucket Bucket { get; set; } = TaskBucket.Active;
            public List<CaptureChip> Chips { get; set; } = new();
        }

        private static readonly Dictionary<char, int> WeekMap = new()
        {
            ['日'] = 0, ['天'] = 0, ['一'] = 1, ['二'] = 2, ['三'] = 3, ['四'] = 4, ['五'] = 5, ['六'] = 6
        };

        public static ParsedCapture Parse(
            string raw,
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            TimeZoneInfo tz,
            DateTimeOffset? now = null,
            string? contextDayYmd = null)
        {
            var instantNow = now ?? DateTimeOffset.UtcNow;
            string work = $" {raw} ";
            var chips = new List<CaptureChip>();

            // 1. ~待定 / ~暂缓 / ~搁置
            var bucket = TaskBucket.Active;
            work = Regex.Replace(work, @"(?:^|\s)(?:~|@)(?:待定|暂缓|搁置|以后再做)(?=\s|$)", _ =>
            {
                bucket = TaskBucket.Someday;
                return " ";
            });

            // 2. @清单
            int? listId = null;
            string? listName = null;
            FruitKind? matchedFruit = null;
            work = Regex.Replace(work, @"@([^\s#@!！]+)", m =>
            {
                var token = m.Groups[1].Value;
                var hit = lists.FirstOrDefault(item =>
                    item.Name == token ||
                    item.ShortName == token ||
                    item.Name.StartsWith(token, StringComparison.Ordinal) ||
                    ((token == "项目" || token == "糖葫芦") && item.Kind == ListKind.Tanghulu) ||
                    ((token == "习惯" || token == "循环" || token == "网球") && item.Kind == ListKind.Tennis) ||
                    ((token == "日常" || token == "面包") && item.Kind == ListKind.Bread) ||
                    ((token == "逾期" || token == "柠檬") && item.Kind == ListKind.Lemon));
                if (hit != null)
                {
                    listId = hit.Id;
                    listName = hit.ShortName;
                    matchedFruit = hit.Kind.ToFruit();
                    chips.Add(new CaptureChip(ChipKind.List, hit.ShortName, matchedFruit));
                    return " ";
                }
                return m.Value;
            });

            // 3. #标签
            var tagNames = new List<string>();
            var matchedTagIds = new List<int>();
            var newTagNames = new List<string>();
            work = Regex.Replace(work, @"#([^\s#@!！]+)", m =>
            {
                var rawTag = m.Groups[1].Value;
                var name = rawTag.Length > 20 ? rawTag.Substring(0, 20) : rawTag;
                if (!string.IsNullOrEmpty(name) && !tagNames.Contains(name) && tagNames.Count < 10)
                {
                    tagNames.Add(name);
                    var existing = tags.FirstOrDefault(t => t.Name == name);
                    if (existing != null) matchedTagIds.Add(existing.Id);
                    else newTagNames.Add(name);
                    chips.Add(new CaptureChip(ChipKind.Tag, $"#{name}"));
                }
                return " ";
            });

            // 4. 优先级 !! / !
            int priority = 0;
            work = Regex.Replace(work, @"(?:^|\s)([!！]{1,2})(?=\s|$)", m =>
            {
                priority = m.Groups[1].Value.Length >= 2 ? 2 : 1;
                chips.Add(new CaptureChip(ChipKind.Priority, priority == 2 ? "紧急" : "重要"));
                return " ";
            });

            // 5. 循环规则（无需前导空格，严格区分法定工作日与普通工作日）
            RecurRule? recur = null;
            if (recur == null)
            {
                work = Regex.Replace(work, @"完成后每(\d+)?(天|日|周|月|年)", m =>
                {
                    int step = int.TryParse(m.Groups[1].Value, out var n) ? Math.Max(1, n) : 1;
                    Freq f = m.Groups[2].Value switch
                    {
                        "周" => Freq.Weekly,
                        "月" => Freq.Monthly,
                        "年" => Freq.Yearly,
                        _ => Freq.Daily
                    };
                    recur = new RecurRule { Freq = f, Interval = step, Mode = RecurMode.Completion };
                    chips.Add(new CaptureChip(ChipKind.Recur, recur.SummaryLabel));
                    return " ";
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"(法定工作日|调休工作日)", _ =>
                {
                    recur = new RecurRule { Freq = Freq.Daily, Interval = 1, CalendarPolicy = CalendarPolicy.CnWorkday };
                    chips.Add(new CaptureChip(ChipKind.Recur, "法定工作日"));
                    return " ";
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"(每天|每日|每个?工作日|工作日)", m =>
                {
                    if (m.Groups[1].Value.Contains("工作日"))
                    {
                        recur = new RecurRule { Freq = Freq.Weekly, Interval = 1, ByWeekday = new List<int> { 1, 2, 3, 4, 5 } };
                        chips.Add(new CaptureChip(ChipKind.Recur, "工作日"));
                    }
                    else
                    {
                        recur = new RecurRule { Freq = Freq.Daily, Interval = 1 };
                        chips.Add(new CaptureChip(ChipKind.Recur, "每天"));
                    }
                    return " ";
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"每(?:周|星期|礼拜)([一二三四五六日天、，,]+)", m =>
                {
                    var days = m.Groups[1].Value
                        .Where(c => WeekMap.ContainsKey(c))
                        .Select(c => WeekMap[c])
                        .Distinct()
                        .OrderBy(x => x)
                        .ToList();
                    if (days.Count > 0)
                    {
                        recur = new RecurRule { Freq = Freq.Weekly, Interval = 1, ByWeekday = days };
                        chips.Add(new CaptureChip(ChipKind.Recur, recur.SummaryLabel));
                        return " ";
                    }
                    return m.Value;
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"每月(最后一天|月末|月底|\d{1,2})(?:号|日)?", m =>
                {
                    var tok = m.Groups[1].Value;
                    if (tok is "最后一天" or "月末" or "月底")
                    {
                        recur = new RecurRule { Freq = Freq.Monthly, Interval = 1, ByMonthday = new List<int> { -1 } };
                    }
                    else if (int.TryParse(tok, out var dom) && dom is >= 1 and <= 31)
                    {
                        recur = new RecurRule { Freq = Freq.Monthly, Interval = 1, ByMonthday = new List<int> { dom } };
                    }
                    if (recur != null)
                    {
                        chips.Add(new CaptureChip(ChipKind.Recur, recur.SummaryLabel));
                        return " ";
                    }
                    return m.Value;
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"每隔?(\d+)(天|周|月|年)", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var n) && n is >= 1 and <= 99)
                    {
                        Freq f = m.Groups[2].Value switch
                        {
                            "周" => Freq.Weekly,
                            "月" => Freq.Monthly,
                            "年" => Freq.Yearly,
                            _ => Freq.Daily
                        };
                        recur = new RecurRule { Freq = f, Interval = n };
                        chips.Add(new CaptureChip(ChipKind.Recur, recur.SummaryLabel));
                        return " ";
                    }
                    return m.Value;
                });
            }
            if (recur == null)
            {
                work = Regex.Replace(work, @"(每周|每月|每年)", m =>
                {
                    recur = m.Groups[1].Value switch
                    {
                        "每周" => new RecurRule { Freq = Freq.Weekly, Interval = 1 },
                        "每月" => new RecurRule { Freq = Freq.Monthly, Interval = 1 },
                        _ => new RecurRule { Freq = Freq.Yearly, Interval = 1 }
                    };
                    chips.Add(new CaptureChip(ChipKind.Recur, m.Groups[1].Value));
                    return " ";
                });
            }

            if (recur != null && listId == null)
            {
                var tennis = lists.FirstOrDefault(l => l.Kind == ListKind.Tennis);
                if (tennis != null)
                {
                    listId = tennis.Id;
                    listName = tennis.ShortName;
                    matchedFruit = FruitKind.Tennis;
                    chips.Add(new CaptureChip(ChipKind.List, tennis.ShortName, FruitKind.Tennis));
                }
            }

            // 6. 截止/死线标记（无需前导空格）
            bool isDeadline = false;
            work = Regex.Replace(work, @"(?:截止|死线)\s*", _ =>
            {
                isDeadline = true;
                return " ";
            });

            // 7. 日期与时段解析
            string todayYmd = TimeZoneHelper.TodayKey(tz, instantNow);
            var nowParts = TimeZoneHelper.GetWallParts(instantNow, tz);
            string? targetYmd = null;
            int? targetHour = null;
            int? targetMinute = null;
            string? dateChipLabel = null;
            bool eveningComboDetected = false;

            (string Kw, int DayOff, int Hr, string Label, bool IsEve)[] comboTokens =
            {
                ("今晚", 0, 20, "今晚", true),
                ("今早", 0, 9, "今早", false),
                ("今晨", 0, 8, "今晨", false),
                ("明早", 1, 9, "明早", false),
                ("明晨", 1, 8, "明晨", false),
                ("明晚", 1, 20, "明晚", true)
            };
            foreach (var ct in comboTokens)
            {
                if (targetYmd == null && work.Contains(ct.Kw, StringComparison.Ordinal))
                {
                    targetYmd = TimeZoneHelper.ShiftYmd(todayYmd, ct.DayOff);
                    targetHour = ct.Hr;
                    targetMinute = 0;
                    dateChipLabel = ct.Label;
                    eveningComboDetected = ct.IsEve;
                    work = work.Replace(ct.Kw, " ");
                }
            }

            if (targetYmd == null)
            {
                (string Kw, int Off)[] relDays = { ("大后天", 3), ("后天", 2), ("明天", 1), ("明日", 1), ("今天", 0), ("今日", 0) };
                foreach (var rd in relDays)
                {
                    if (work.Contains(rd.Kw, StringComparison.Ordinal))
                    {
                        targetYmd = TimeZoneHelper.ShiftYmd(todayYmd, rd.Off);
                        dateChipLabel = rd.Kw;
                        work = work.Replace(rd.Kw, " ");
                        break;
                    }
                }
            }

            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(?<!\d)(\d{1,3})\s*(天|周)后", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var n))
                    {
                        int mult = m.Groups[2].Value == "周" ? 7 : 1;
                        targetYmd = TimeZoneHelper.ShiftYmd(todayYmd, n * mult);
                        dateChipLabel = $"{n}{m.Groups[2].Value}后";
                        return " ";
                    }
                    return m.Value;
                });
            }

            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(下周|本周|这周|周|星期|礼拜)([一二三四五六日天])", m =>
                {
                    char ch = m.Groups[2].Value[0];
                    if (!WeekMap.TryGetValue(ch, out var targetDow)) return m.Value;
                    int curDow = TimeZoneHelper.Weekday0Sun(todayYmd);
                    if (m.Groups[1].Value == "下周")
                    {
                        int mondayOffset = 7 - ((curDow + 6) % 7);
                        int dowOffset = (targetDow + 6) % 7;
                        targetYmd = TimeZoneHelper.ShiftYmd(todayYmd, mondayOffset + dowOffset);
                        dateChipLabel = $"下周{ch}";
                    }
                    else
                    {
                        int delta = (targetDow - curDow + 7) % 7;
                        targetYmd = TimeZoneHelper.ShiftYmd(todayYmd, delta);
                        dateChipLabel = $"周{ch}";
                    }
                    return " ";
                });
            }

            // YYYY-MM-DD
            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var y) &&
                        int.TryParse(m.Groups[2].Value, out var mo) &&
                        int.TryParse(m.Groups[3].Value, out var d))
                    {
                        var cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        if (TimeZoneHelper.ParseYmd(cand) != null)
                        {
                            targetYmd = cand;
                            dateChipLabel = $"{mo:D2}-{d:D2}";
                            return " ";
                        }
                    }
                    return m.Value;
                });
            }

            // MM-DD
            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(?:^|\s)(\d{1,2})-(\d{1,2})(?=\s|$)", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var mo) &&
                        int.TryParse(m.Groups[2].Value, out var d))
                    {
                        int y = nowParts.Year;
                        var cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        if (string.CompareOrdinal(cand, todayYmd) < 0)
                        {
                            y++;
                            cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        }
                        if (TimeZoneHelper.ParseYmd(cand) != null)
                        {
                            targetYmd = cand;
                            dateChipLabel = $"{mo:D2}-{d:D2}";
                            return " ";
                        }
                    }
                    return m.Value;
                });
            }

            // M月D日
            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(?<!\d)(\d{1,2})月(\d{1,2})[日号]?", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var mo) &&
                        int.TryParse(m.Groups[2].Value, out var d))
                    {
                        int y = nowParts.Year;
                        var cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        if (string.CompareOrdinal(cand, todayYmd) < 0)
                        {
                            y++;
                            cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        }
                        if (TimeZoneHelper.ParseYmd(cand) != null)
                        {
                            targetYmd = cand;
                            dateChipLabel = $"{mo}月{d}日";
                            return " ";
                        }
                    }
                    return m.Value;
                });
            }

            // 单写 D号
            if (targetYmd == null)
            {
                work = Regex.Replace(work, @"(?:^|\s)(\d{1,2})号", m =>
                {
                    if (int.TryParse(m.Groups[1].Value, out var d) && d is >= 1 and <= 31)
                    {
                        int y = nowParts.Year;
                        int mo = nowParts.Month;
                        var cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        if (TimeZoneHelper.ParseYmd(cand) == null || string.CompareOrdinal(cand, todayYmd) < 0)
                        {
                            mo++;
                            if (mo > 12) { mo = 1; y++; }
                            cand = $"{y:D4}-{mo:D2}-{d:D2}";
                        }
                        if (TimeZoneHelper.ParseYmd(cand) != null)
                        {
                            targetYmd = cand;
                            dateChipLabel = $"{mo}月{d}日";
                            return " ";
                        }
                    }
                    return m.Value;
                });
            }

            // 8. 具体钟点（带 `(?<!\d)` 防误吞 `"3200点"`，且修正 `"今晚8点"` / `"明晚8点"` 为 20:00）
            work = Regex.Replace(
                work,
                @"(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*(?<!\d)(\d{1,2})(?::(\d{2})(?!\d)|点(?:\s*(\d{1,2})分?|(半))?)",
                m =>
                {
                    if (!int.TryParse(m.Groups[2].Value, out var hr)) return m.Value;
                    var meridiem = m.Groups[1].Value;
                    int mi = 0;
                    if (!string.IsNullOrEmpty(m.Groups[3].Value) && int.TryParse(m.Groups[3].Value, out var m3)) mi = m3;
                    else if (!string.IsNullOrEmpty(m.Groups[4].Value) && int.TryParse(m.Groups[4].Value, out var m4)) mi = m4;
                    else if (m.Groups[5].Value == "半") mi = 30;

                    if (meridiem is "下午" or "傍晚" or "晚上" && hr < 12) hr += 12;
                    else if (meridiem == "中午" && hr < 11) hr += 12;
                    else if (meridiem == "凌晨" && hr == 12) hr = 0;
                    else if (string.IsNullOrEmpty(meridiem) && eveningComboDetected && hr is >= 1 and < 12) hr += 12;

                    if (hr is < 0 or > 23 || mi is < 0 or > 59) return m.Value;
                    targetHour = hr;
                    targetMinute = mi;
                    if (targetYmd == null)
                    {
                        var fallbackYmd = contextDayYmd ?? todayYmd;
                        targetYmd = fallbackYmd;
                        dateChipLabel = fallbackYmd == todayYmd ? "今天" : fallbackYmd.Substring(5);
                    }
                    return " ";
                });

            if (targetHour == null)
            {
                (string Kw, int Hr)[] periods = { ("早上", 9), ("上午", 9), ("中午", 12), ("下午", 15), ("傍晚", 18), ("晚上", 20) };
                foreach (var p in periods)
                {
                    if (work.Contains(p.Kw, StringComparison.Ordinal))
                    {
                        targetHour = p.Hr;
                        targetMinute = 0;
                        if (targetYmd == null)
                        {
                            var fallbackYmd = contextDayYmd ?? todayYmd;
                            targetYmd = fallbackYmd;
                            dateChipLabel = fallbackYmd == todayYmd ? p.Kw : $"{fallbackYmd.Substring(5)} {p.Kw}";
                        }
                        work = work.Replace(p.Kw, " ");
                        break;
                    }
                }
            }

            string? explicitDateYmd = targetYmd;

            // 8b. 自然语言准点/提前预警提醒解析（严格置于预计时长之前，防 `"提前15分钟提醒"` 被误吞为耗时）
            DateTimeOffset? relativeReminderDate = null;
            int? advanceRemindOffsetMin = null;
            bool punctualRemindRequested = false;

            work = Regex.Replace(
                work,
                @"(?:(?<!\d)(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|分|min|m)|(半)\s*小时)\s*(?:后|之后|以后)\s*提醒(?:我|一下)?",
                m =>
                {
                    int mins;
                    if (m.Groups[3].Value == "半")
                        mins = 30;
                    else if (double.TryParse(m.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var val))
                    {
                        var u = m.Groups[2].Value.ToLowerInvariant();
                        mins = u is "小时" or "h" or "hr" ? (int)Math.Round(val * 60.0) : (int)Math.Round(val);
                    }
                    else return m.Value;

                    if (mins is < 1 or > 1440) return m.Value;
                    relativeReminderDate = instantNow.AddMinutes(mins);
                    return " ";
                });

            work = Regex.Replace(
                work,
                @"提前\s*(?:(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|分|min|m)|(半)\s*小时)\s*提醒(?:我|一下)?",
                m =>
                {
                    int mins;
                    if (m.Groups[3].Value == "半")
                        mins = 30;
                    else if (double.TryParse(m.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var val))
                    {
                        var u = m.Groups[2].Value.ToLowerInvariant();
                        mins = u is "小时" or "h" or "hr" ? (int)Math.Round(val * 60.0) : (int)Math.Round(val);
                    }
                    else return m.Value;

                    if (mins is < 0 or > 1440) return m.Value;
                    advanceRemindOffsetMin = mins;
                    return " ";
                });

            work = Regex.Replace(
                work,
                @"(?:准点|准时|到点|按时)\s*提醒(?:我|一下)?|提醒我(?:一下)?",
                _ =>
                {
                    punctualRemindRequested = true;
                    return " ";
                });

            // 9. 预计时长（严格放在钟点与提醒解析之后）
            int? durationMin = null;
            work = Regex.Replace(work, @"(?:^|\s)(?<!\d)(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|min|m)(?=\s|$)", m =>
            {
                if (double.TryParse(m.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var val))
                {
                    var unit = m.Groups[2].Value.ToLowerInvariant();
                    int mins = unit is "小时" or "h" or "hr"
                        ? (int)Math.Round(val * 60.0)
                        : (int)Math.Round(val);
                    if (mins is >= 5 and <= 720)
                    {
                        durationMin = mins;
                        chips.Add(new CaptureChip(ChipKind.Duration, mins >= 60 && mins % 60 == 0 ? $"{mins / 60}h" : $"{mins}m"));
                        return " ";
                    }
                }
                return m.Value;
            });

            // 10. 循环起签种子周几对齐
            if (recur != null)
            {
                var baseDay = targetYmd ?? todayYmd;
                if (recur.Freq == Freq.Weekly && recur.ByWeekday != null && recur.ByWeekday.Count > 0)
                {
                    var aligned = AlignToByWeekday(baseDay, recur.ByWeekday);
                    if (targetYmd == null)
                    {
                        dateChipLabel = aligned == todayYmd ? "今天起" : aligned.Substring(5);
                    }
                    targetYmd = aligned;
                }
                else if (targetYmd == null)
                {
                    targetYmd = todayYmd;
                    dateChipLabel = "今天起";
                }
            }

            // 11. `~搁置` 与排期/循环正交归一
            if (bucket == TaskBucket.Someday)
            {
                if (recur != null || targetYmd != null)
                    bucket = TaskBucket.Active;
                else
                    chips.Add(new CaptureChip(ChipKind.Bucket, "待定"));
            }

            string? planIso = null;
            string? dueIso = null;
            string? reminderIso = null;
            int? remindOffsetMin = null;
            DateTimeOffset? anchorDateForReminder = null;

            if (relativeReminderDate.HasValue && targetYmd == null)
            {
                var relIso = TimeZoneHelper.FormatIso(relativeReminderDate.Value);
                planIso = relIso;
                reminderIso = relIso;
                remindOffsetMin = 0;
                var wp = TimeZoneHelper.GetWallParts(relativeReminderDate.Value, tz);
                chips.Insert(0, new CaptureChip(ChipKind.Date, $"今天 {wp.Hour:D2}:{wp.Minute:D2}"));
                chips.Add(new CaptureChip(ChipKind.Reminder, $"铃 {wp.Hour:D2}:{wp.Minute:D2}"));
            }
            else if (targetYmd != null && TimeZoneHelper.ParseYmd(targetYmd) is var (yy, mm, dd))
            {
                int hh = targetHour ?? 9;
                int mi = targetMinute ?? 0;
                var dt = TimeZoneHelper.Instant(yy, mm, dd, hh, mi, 0, tz);
                anchorDateForReminder = dt;
                var iso = TimeZoneHelper.FormatIso(dt);
                var timeSuffix = targetHour.HasValue ? $" {hh:D2}:{mi:D2}" : "";
                var chipText = (isDeadline ? "截止 " : "") + (dateChipLabel ?? targetYmd) + timeSuffix;

                if (isDeadline || recur != null)
                {
                    dueIso = iso;
                    if (recur != null)
                        recur = RecurrenceEngine.WithAnchor(recur, iso);
                    chips.Insert(0, new CaptureChip(isDeadline ? ChipKind.Deadline : ChipKind.Date, chipText));
                }
                else
                {
                    planIso = iso;
                    chips.Insert(0, new CaptureChip(ChipKind.Date, chipText));
                }
            }

            if (reminderIso == null)
            {
                if (relativeReminderDate.HasValue)
                {
                    reminderIso = TimeZoneHelper.FormatIso(relativeReminderDate.Value);
                    remindOffsetMin = 0;
                    var wp = TimeZoneHelper.GetWallParts(relativeReminderDate.Value, tz);
                    chips.Add(new CaptureChip(ChipKind.Reminder, $"铃 {wp.Hour:D2}:{wp.Minute:D2}"));
                }
                else if (advanceRemindOffsetMin.HasValue && anchorDateForReminder.HasValue)
                {
                    var rDt = anchorDateForReminder.Value.AddMinutes(-advanceRemindOffsetMin.Value);
                    reminderIso = TimeZoneHelper.FormatIso(rDt);
                    remindOffsetMin = advanceRemindOffsetMin.Value;
                    var wp = TimeZoneHelper.GetWallParts(rDt, tz);
                    chips.Add(new CaptureChip(ChipKind.Reminder, $"铃 {wp.Hour:D2}:{wp.Minute:D2}"));
                }
                else if (punctualRemindRequested && anchorDateForReminder.HasValue)
                {
                    reminderIso = TimeZoneHelper.FormatIso(anchorDateForReminder.Value);
                    remindOffsetMin = 0;
                    var wp = TimeZoneHelper.GetWallParts(anchorDateForReminder.Value, tz);
                    chips.Add(new CaptureChip(ChipKind.Reminder, $"铃 {wp.Hour:D2}:{wp.Minute:D2}"));
                }
            }

            var cleanedTitle = Regex.Replace(work, @"(?<=[\u4e00-\u9fa5])\s+(?=[\u4e00-\u9fa5])", "");
            cleanedTitle = Regex.Replace(cleanedTitle, @"\s+", " ").Trim();

            return new ParsedCapture
            {
                Title = string.IsNullOrEmpty(cleanedTitle) ? raw.Trim() : cleanedTitle,
                ListId = listId,
                ListName = listName,
                FruitKind = matchedFruit,
                TagNames = tagNames,
                MatchedTagIds = matchedTagIds,
                NewTagNames = newTagNames,
                PlanIso = planIso,
                DueIso = dueIso,
                ReminderIso = reminderIso,
                RemindOffsetMin = remindOffsetMin,
                ExplicitDateYmd = explicitDateYmd,
                Recur = recur,
                Priority = priority,
                DurationMin = durationMin,
                Bucket = bucket,
                Chips = chips
            };
        }

        private static string AlignToByWeekday(string fromYmd, IReadOnlyCollection<int> wanted)
        {
            var set = new HashSet<int>(wanted);
            for (int offset = 0; offset < 7; offset++)
            {
                var cand = TimeZoneHelper.ShiftYmd(fromYmd, offset);
                if (set.Contains(TimeZoneHelper.Weekday0Sun(cand)))
                    return cand;
            }
            return fromYmd;
        }
    }
}
