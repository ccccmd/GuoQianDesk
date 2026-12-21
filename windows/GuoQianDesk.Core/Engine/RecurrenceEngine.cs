using System;
using System.Collections.Generic;
using System.Linq;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Core.Engine
{
    /// <summary>
    /// 纯函数循环推进与日历虚拟实例展开引擎（1:1 同构 `server/src/recurrence.ts` 与 macOS `RecurrenceEngine.swift`）。
    /// 支持月末锚点夹逼恢复（每月 31 号 -> 2/28 -> 3/31）、完成后推算模式（`completion`）及中国法定工作日/节假日跳过与顺延。
    /// </summary>
    public static class RecurrenceEngine
    {
        public const int MaxHolidayShift = 30;
        public const int MaxExpansionDays = 1600;

        public static RecurRule WithAnchor(RecurRule rule, string? dueIso, bool reset = false)
        {
            var copy = rule.Clone();
            if (string.IsNullOrWhiteSpace(dueIso))
                return copy;
            if (copy.Mode == RecurMode.Completion)
            {
                copy.Anchor = null;
                return copy;
            }
            if (string.IsNullOrEmpty(copy.Anchor) || reset)
            {
                copy.Anchor = dueIso;
            }
            return copy;
        }

        public static string? NextOccurrence(
            RecurRule rule,
            string seedIso,
            TimeZoneInfo tz,
            string? completedAtIso = null)
        {
            if (TimeZoneHelper.ParseIso(seedIso, tz) is not DateTimeOffset seedDate)
                return null;

            DateTimeOffset baseDate = seedDate;
            if (rule.Mode == RecurMode.Completion &&
                !string.IsNullOrEmpty(completedAtIso) &&
                TimeZoneHelper.ParseIso(completedAtIso, tz) is DateTimeOffset cDate)
            {
                baseDate = cDate;
            }

            int afterDay = DayNumber(baseDate, tz);
            var seq = Occurrences(rule, seedDate, afterDay, tz, window: null, limit: 1);
            return seq.Count > 0 ? TimeZoneHelper.FormatIso(seq[0]) : null;
        }

        public static List<string> VirtualOccurrences(
            RecurRule rule,
            string seedIso,
            string fromIso,
            string toIso,
            TimeZoneInfo tz,
            DateTimeOffset? now = null)
        {
            if (TimeZoneHelper.ParseIso(seedIso, tz) is not DateTimeOffset seed ||
                TimeZoneHelper.ParseIso(fromIso, tz) is not DateTimeOffset from ||
                TimeZoneHelper.ParseIso(toIso, tz) is not DateTimeOffset to ||
                from > to || seed >= to)
            {
                return new List<string>();
            }

            int after = DayNumber(seed, tz);
            if (rule.Mode == RecurMode.Completion)
            {
                after = Math.Max(after, DayNumber(now ?? DateTimeOffset.UtcNow, tz));
            }
            int first = DayNumber(from, tz);
            int last = Math.Min(DayNumber(to, tz), first + MaxExpansionDays - 1);
            var dates = Occurrences(rule, seed, after, tz, window: (first, last), limit: null);
            return dates.Where(d => d >= from && d <= to).Select(TimeZoneHelper.FormatIso).ToList();
        }

        /// <summary>
        /// 计算给定日期窗口 [fromYmd, toYmd]（且不早于 activeSinceYmd）内按 RecurRule 应触发的全部日历日集合
        /// （完整支持 anchor、nthWeekday、月末 -1/31 夹逼、法定节假日顺延与 until）。
        /// </summary>
        public static HashSet<string> ScheduledDayKeys(
            RecurRule rule,
            string seedIso,
            string fromYmd,
            string toYmd,
            string activeSinceYmd,
            TimeZoneInfo tz)
        {
            if (TimeZoneHelper.ParseIso(seedIso, tz) is not DateTimeOffset seedDate ||
                TimeZoneHelper.DaysFromYmd(fromYmd) is not int fromDay ||
                TimeZoneHelper.DaysFromYmd(toYmd) is not int toDay ||
                TimeZoneHelper.DaysFromYmd(activeSinceYmd) is not int sinceDay)
            {
                return new HashSet<string>(StringComparer.Ordinal);
            }

            int effFrom = Math.Max(fromDay, sinceDay);
            if (effFrom > toDay)
                return new HashSet<string>(StringComparer.Ordinal);

            if (rule.Mode == RecurMode.Completion)
            {
                var set = new HashSet<string>(StringComparer.Ordinal);
                string seedYmd = TimeZoneHelper.GetWallParts(seedDate, tz).Ymd;
                if (string.CompareOrdinal(seedYmd, TimeZoneHelper.YmdFromDays(effFrom)) >= 0 &&
                    string.CompareOrdinal(seedYmd, toYmd) <= 0)
                {
                    set.Add(seedYmd);
                }
                return set;
            }

            bool shift = rule.CalendarPolicy == CalendarPolicy.SkipCnHoliday && rule.HolidayShift == HolidayShift.NextWorkday;
            int after = effFrom - 1 - (shift ? MaxHolidayShift : 0);
            var dates = Occurrences(rule, seedDate, after, tz, window: (effFrom, toDay), limit: null);
            var result = new HashSet<string>(StringComparer.Ordinal);
            foreach (var d in dates)
                result.Add(TimeZoneHelper.GetWallParts(d, tz).Ymd);
            return result;
        }

        private static int DayNumber(DateTimeOffset date, TimeZoneInfo tz)
        {
            var w = TimeZoneHelper.GetWallParts(date, tz);
            return TimeZoneHelper.DaysFromCivil(w.Year, w.Month, w.Day);
        }

        private static int MonthIndex(int day)
        {
            var (y, m, _) = TimeZoneHelper.CivilFromDays(day);
            return y * 12 + (m - 1);
        }

        private static int? UntilDay(string? until, TimeZoneInfo tz)
        {
            var raw = until?.Trim();
            if (string.IsNullOrEmpty(raw)) return null;

            if (raw.Length == 10 ||
                (!raw.EndsWith("Z", StringComparison.OrdinalIgnoreCase) &&
                 raw.Length > 10 &&
                 raw.IndexOf('+', 10) < 0 &&
                 raw.IndexOf('-', 10) < 0))
            {
                var prefix10 = raw.Length >= 10 ? raw.Substring(0, 10) : raw;
                if (TimeZoneHelper.DaysFromYmd(prefix10) is int d)
                    return d;
            }
            if (TimeZoneHelper.ParseIso(raw, tz) is DateTimeOffset dt)
                return DayNumber(dt, tz);
            return null;
        }

        private static List<int> MonthDays(RecurRule rule, int firstDayOfMonth, int monthLength, int anchorDayOfMonth)
        {
            if (rule.Freq == Freq.Monthly)
            {
                if (rule.NthWeekday is NthWeekday nw)
                {
                    int dow = nw.Weekday;
                    if (nw.Nth == -1)
                    {
                        int lastDow = TimeZoneHelper.Weekday0Sun(firstDayOfMonth + monthLength - 1);
                        int diff = (lastDow - dow + 7) % 7;
                        return new List<int> { monthLength - diff };
                    }
                    else
                    {
                        int firstDow = TimeZoneHelper.Weekday0Sun(firstDayOfMonth);
                        int day = 1 + (dow - firstDow + 7) % 7 + 7 * (nw.Nth - 1);
                        return day <= monthLength ? new List<int> { day } : new List<int>();
                    }
                }
                if (rule.ByMonthday != null && rule.ByMonthday.Count > 0)
                {
                    return rule.ByMonthday
                        .Select(m => m == -1 ? monthLength : Math.Clamp(m, 1, monthLength))
                        .Distinct()
                        .OrderBy(x => x)
                        .ToList();
                }
            }
            return new List<int> { Math.Min(anchorDayOfMonth, monthLength) };
        }

        private static int SearchEnd(RecurRule rule, int after)
        {
            int calLast = TimeZoneHelper.DaysFromCivil(CnHolidayCalendar.LastRecordedYear, 12, 31);
            int start = Math.Max(after, calLast);
            int step = Math.Max(1, rule.Interval);
            int period = (rule.Freq == Freq.Daily || rule.Freq == Freq.Weekly) ? 7 : 146097;
            int maxCap = TimeZoneHelper.DaysFromCivil(9999, 12, 31);
            long candidate = (long)start + (long)period * step;
            return (int)Math.Min(candidate, maxCap);
        }

        private static int FloorDiv(int a, int b)
        {
            int q = a / b;
            int r = a % b;
            return (r != 0 && ((r < 0) != (b < 0))) ? (q - 1) : q;
        }

        private static int CeilDiv(int a, int b) => -FloorDiv(-a, b);

        private static List<DateTimeOffset> Occurrences(
            RecurRule rule,
            DateTimeOffset seed,
            int after,
            TimeZoneInfo tz,
            (int From, int To)? window,
            int? limit)
        {
            DateTimeOffset anchorDate = seed;
            if (rule.Mode != RecurMode.Completion &&
                !string.IsNullOrEmpty(rule.Anchor) &&
                TimeZoneHelper.ParseIso(rule.Anchor, tz) is DateTimeOffset parsedAnchor)
            {
                anchorDate = parsedAnchor;
            }

            int baseDay = rule.Mode == RecurMode.Completion ? after : DayNumber(anchorDate, tz);
            bool shift = rule.CalendarPolicy == CalendarPolicy.SkipCnHoliday && rule.HolidayShift == HolidayShift.NextWorkday;
            int from = Math.Max(after + 1, window.HasValue ? window.Value.From - (shift ? MaxHolidayShift : 0) : after + 1);
            int uDay = UntilDay(rule.Until, tz) ?? int.MaxValue;
            int to = Math.Min(uDay, window.HasValue ? window.Value.To : SearchEnd(rule, after));
            if (from > to) return new List<DateTimeOffset>();

            var anchorParts = TimeZoneHelper.GetWallParts(anchorDate, tz);
            var results = new List<DateTimeOffset>();
            int last = after;

            bool AcceptCandidate(int raw)
            {
                if (raw <= last) return false;
                int day = raw;
                if (rule.CalendarPolicy.HasValue && rule.CalendarPolicy.Value != CalendarPolicy.All)
                {
                    int end = shift ? Math.Min(to, raw + MaxHolidayShift) : raw;
                    while (day <= end && !CnHolidayCalendar.IsWorkday(TimeZoneHelper.YmdFromDays(day)))
                        day++;
                    if (day > end) return false;
                }
                last = day;
                if (window.HasValue && day < window.Value.From) return false;
                var (y, m, d) = TimeZoneHelper.CivilFromDays(day);
                var dt = TimeZoneHelper.Instant(y, m, d, anchorParts.Hour, anchorParts.Minute, anchorParts.Second, tz);
                results.Add(dt);
                return limit.HasValue && results.Count >= limit.Value;
            }

            int step = Math.Max(1, rule.Interval);
            switch (rule.Freq)
            {
                case Freq.Daily:
                {
                    int day = baseDay + CeilDiv(from - baseDay, step) * step;
                    while (day <= to)
                    {
                        if (AcceptCandidate(day)) return results;
                        day += step;
                    }
                    break;
                }
                case Freq.Weekly:
                {
                    int monday = baseDay - ((TimeZoneHelper.Weekday0Sun(baseDay) + 6) % 7);
                    var wanted = (rule.ByWeekday != null && rule.ByWeekday.Count > 0)
                        ? rule.ByWeekday
                        : new List<int> { TimeZoneHelper.Weekday0Sun(baseDay) };
                    var offsets = wanted.Select(w => (w + 6) % 7).Distinct().OrderBy(x => x).ToList();
                    int weeks = 7 * step;
                    int week = monday + FloorDiv(from - monday, weeks) * weeks;
                    while (week <= to)
                    {
                        foreach (int off in offsets)
                        {
                            int day = week + off;
                            if (day >= from && day <= to)
                            {
                                if (AcceptCandidate(day)) return results;
                            }
                        }
                        week += weeks;
                    }
                    break;
                }
                case Freq.Monthly:
                case Freq.Yearly:
                {
                    int months = rule.Freq == Freq.Yearly ? step * 12 : step;
                    int baseMonth = MonthIndex(baseDay);
                    var (_, _, anchorDom) = TimeZoneHelper.CivilFromDays(baseDay);
                    int month = baseMonth + CeilDiv(MonthIndex(from) - baseMonth, months) * months;
                    int endMonth = MonthIndex(to);
                    while (month <= endMonth)
                    {
                        int y = FloorDiv(month, 12);
                        int m = (month - y * 12) + 1;
                        int first = TimeZoneHelper.DaysFromCivil(y, m, 1);
                        int next = m == 12
                            ? TimeZoneHelper.DaysFromCivil(y + 1, 1, 1)
                            : TimeZoneHelper.DaysFromCivil(y, m + 1, 1);
                        foreach (int dom in MonthDays(rule, first, next - first, anchorDom))
                        {
                            int day = first + dom - 1;
                            if (day >= from && day <= to)
                            {
                                if (AcceptCandidate(day)) return results;
                            }
                        }
                        month += months;
                    }
                    break;
                }
            }

            return results;
        }
    }
}
