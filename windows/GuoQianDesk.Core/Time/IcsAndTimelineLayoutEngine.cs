using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using GuoQianDesk.Core.Models;

namespace GuoQianDesk.Core.Time
{
    /// <summary>
    /// RFC 5545 `.ics` 外部日历解析器（含 RRULE 周期课表展开）与 AGENTS.md 双车道防重叠时段布局器（与 macOS `IcsAndTimelineLayoutEngine.swift` 及 `web/src/utils/weekGrid.ts` 1:1 同构）。
    /// </summary>
    public static class IcsAndTimelineLayoutEngine
    {
        public readonly record struct TimelineInputBlock(double StartMinute, double EndMinute);

        public readonly record struct TimelineBlockPlacement(int Lane, int TotalLanes, bool Folded, bool HasConflict);

        public sealed record FoldedClusterSummary(
            int Lane,
            int TotalLanes,
            double StartMinute,
            double EndMinute,
            double ClusterEndMinute,
            int Count);

        public sealed record TimelineColumnLayout(
            List<TimelineBlockPlacement> Placements,
            List<FoldedClusterSummary> MoreClusters);

        public static TimelineColumnLayout LayoutColumnBlocks(
            IReadOnlyList<TimelineInputBlock> blocks,
            int maxLanes = 2)
        {
            if (blocks == null || blocks.Count == 0)
                return new TimelineColumnLayout(new List<TimelineBlockPlacement>(), new List<FoldedClusterSummary>());

            int safeMaxLanes = Math.Max(1, maxLanes);
            static double Eps(double x) => Math.Round(x * 1_000_000.0) / 1_000_000.0;

            var ordered = blocks
                .Select((b, idx) => (Start: Eps(b.StartMinute), End: Eps(Math.Max(b.StartMinute, b.EndMinute)), Index: idx))
                .OrderBy(x => x.Start)
                .ThenByDescending(x => x.End)
                .ThenBy(x => x.Index)
                .ToList();

            var placements = Enumerable.Repeat(new TimelineBlockPlacement(0, 1, false, false), blocks.Count).ToList();
            var moreClusters = new List<FoldedClusterSummary>();

            var clusters = new List<List<(double Start, double End, int Index)>>();
            double clusterMaxEnd = -1.0;

            foreach (var item in ordered)
            {
                if (clusters.Count == 0 || item.Start >= clusterMaxEnd)
                {
                    clusters.Add(new List<(double Start, double End, int Index)> { item });
                    clusterMaxEnd = item.End;
                }
                else
                {
                    clusters[clusters.Count - 1].Add(item);
                    clusterMaxEnd = Math.Max(clusterMaxEnd, item.End);
                }
            }

            foreach (var cluster in clusters)
            {
                var laneEnds = new List<double>();
                var assigned = new List<((double Start, double End, int Index) Item, int Lane)>();

                foreach (var item in cluster)
                {
                    int freeIdx = laneEnds.FindIndex(e => e <= item.Start);
                    if (freeIdx >= 0)
                    {
                        laneEnds[freeIdx] = item.End;
                        assigned.Add((item, freeIdx));
                    }
                    else
                    {
                        laneEnds.Add(item.End);
                        assigned.Add((item, laneEnds.Count - 1));
                    }
                }

                bool overLimit = laneEnds.Count > safeMaxLanes;
                bool conflictInCluster = laneEnds.Count > 1;
                int visibleLanes = Math.Min(laneEnds.Count, safeMaxLanes);

                foreach (var entry in assigned)
                {
                    placements[entry.Item.Index] = new TimelineBlockPlacement(
                        Lane: Math.Min(entry.Lane, safeMaxLanes - 1),
                        TotalLanes: visibleLanes,
                        Folded: overLimit && entry.Lane >= safeMaxLanes - 1,
                        HasConflict: conflictInCluster);
                }

                if (overLimit)
                {
                    var foldedItems = assigned.Where(a => a.Lane >= safeMaxLanes - 1).ToList();
                    if (foldedItems.Count > 0)
                    {
                        double minStart = foldedItems.Min(f => f.Item.Start);
                        double maxEnd = foldedItems.Max(f => f.Item.End);
                        double cEnd = cluster.Max(c => c.End);
                        moreClusters.Add(new FoldedClusterSummary(
                            safeMaxLanes - 1,
                            safeMaxLanes,
                            minStart,
                            maxEnd,
                            cEnd,
                            foldedItems.Count));
                    }
                }
            }

            return new TimelineColumnLayout(placements, moreClusters);
        }

        public static string NormalizeSubscriptionUrl(string raw)
        {
            var trimmed = (raw ?? "").Trim();
            if (trimmed.StartsWith("webcal://", StringComparison.OrdinalIgnoreCase))
                return "https://" + trimmed.Substring("webcal://".Length);
            if (trimmed.StartsWith("webcals://", StringComparison.OrdinalIgnoreCase))
                return "https://" + trimmed.Substring("webcals://".Length);
            return trimmed;
        }

        private sealed class RawVEvent
        {
            public string? Uid { get; set; }
            public string Summary { get; set; } = "";
            public (DateTimeOffset Date, bool AllDay)? DtStart { get; set; }
            public (DateTimeOffset Date, bool AllDay)? DtEnd { get; set; }
            public TimeSpan? Duration { get; set; }
            public string? RruleRaw { get; set; }
            public List<(DateTimeOffset Date, bool AllDay)> Exdates { get; } = new();
            public (DateTimeOffset Date, bool AllDay)? RecurrenceId { get; set; }
        }

        public static List<SubscribedCalendarEvent> ParseIcsEvents(
            string icsText,
            int subId,
            string sourceName,
            string color,
            DateTimeOffset windowStart,
            DateTimeOffset windowEnd,
            TimeZoneInfo fallbackTimeZone)
        {
            var lines = UnfoldIcsLines(icsText);
            var rawEvents = new List<RawVEvent>();

            bool inEvent = false;
            int nestedDepth = 0;
            var cur = new RawVEvent();

            foreach (var line in lines)
            {
                string upper = line.ToUpperInvariant();
                if (upper == "BEGIN:VEVENT")
                {
                    inEvent = true;
                    nestedDepth = 0;
                    cur = new RawVEvent();
                    continue;
                }
                if (upper == "END:VEVENT")
                {
                    inEvent = false;
                    nestedDepth = 0;
                    if (cur.DtStart.HasValue)
                        rawEvents.Add(cur);
                    continue;
                }

                if (!inEvent) continue;
                if (upper.StartsWith("BEGIN:", StringComparison.Ordinal)) { nestedDepth++; continue; }
                if (upper.StartsWith("END:", StringComparison.Ordinal)) { nestedDepth = Math.Max(0, nestedDepth - 1); continue; }
                if (nestedDepth > 0) continue;

                var parsed = ParseContentLine(line);
                if (parsed == null) continue;
                var (name, prms, val) = parsed.Value;
                switch (name)
                {
                    case "UID":
                        string trimmedUid = (val ?? "").Trim();
                        if (!string.IsNullOrEmpty(trimmedUid)) cur.Uid = trimmedUid;
                        break;
                    case "SUMMARY":
                        cur.Summary = UnescapeIcsText(val);
                        break;
                    case "DTSTART":
                        cur.DtStart = ParseIcsDate(prms, val, fallbackTimeZone);
                        break;
                    case "DTEND":
                        cur.DtEnd = ParseIcsDate(prms, val, fallbackTimeZone);
                        break;
                    case "DURATION":
                        cur.Duration = ParseIsoDuration(val);
                        break;
                    case "RRULE":
                        cur.RruleRaw = val;
                        break;
                    case "EXDATE":
                        foreach (var token in (val ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries))
                        {
                            var ex = ParseIcsDate(prms, token, fallbackTimeZone);
                            if (ex.HasValue) cur.Exdates.Add(ex.Value);
                        }
                        break;
                    case "RECURRENCE-ID":
                        cur.RecurrenceId = ParseIcsDate(prms, val, fallbackTimeZone);
                        break;
                }
            }

            var overriddenInstantsByUid = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
            var overriddenDaysByUid = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
            foreach (var ev in rawEvents)
            {
                if (string.IsNullOrEmpty(ev.Uid) || !ev.RecurrenceId.HasValue) continue;
                var recId = ev.RecurrenceId.Value;
                if (recId.AllDay)
                {
                    if (!overriddenDaysByUid.TryGetValue(ev.Uid, out var set))
                    {
                        set = new HashSet<string>(StringComparer.Ordinal);
                        overriddenDaysByUid[ev.Uid] = set;
                    }
                    set.Add(TimeZoneHelper.GetWallParts(recId.Date, TimeZoneInfo.Utc).Ymd);
                }
                else
                {
                    if (!overriddenInstantsByUid.TryGetValue(ev.Uid, out var set))
                    {
                        set = new HashSet<string>(StringComparer.Ordinal);
                        overriddenInstantsByUid[ev.Uid] = set;
                    }
                    set.Add(TimeZoneHelper.FormatIso(recId.Date));
                }
            }

            var results = new List<SubscribedCalendarEvent>();
            foreach (var ev in rawEvents)
            {
                if (!ev.DtStart.HasValue) continue;
                var sInfo = ev.DtStart.Value;
                DateTimeOffset computedEnd;
                if (ev.DtEnd.HasValue && ev.DtEnd.Value.Date >= sInfo.Date)
                    computedEnd = ev.DtEnd.Value.Date;
                else if (ev.Duration.HasValue && ev.Duration.Value.TotalSeconds > 0)
                    computedEnd = sInfo.Date + ev.Duration.Value;
                else if (sInfo.AllDay)
                    computedEnd = sInfo.Date.AddDays(1);
                else
                    computedEnd = sInfo.Date.AddMinutes(30);

                var evDur = computedEnd >= sInfo.Date ? (computedEnd - sInfo.Date) : TimeSpan.Zero;
                string cleanTitle = string.IsNullOrWhiteSpace(ev.Summary) ? "（无标题日程）" : ev.Summary.Trim();

                string? effectiveRRule = ev.RecurrenceId.HasValue ? null : ev.RruleRaw;
                var occurrences = ExpandOccurrences(
                    sInfo.Date,
                    evDur,
                    sInfo.AllDay,
                    effectiveRRule,
                    windowStart,
                    windowEnd,
                    fallbackTimeZone);

                var occTz = sInfo.AllDay ? TimeZoneInfo.Utc : fallbackTimeZone;
                var excludedInstants = new HashSet<string>(StringComparer.Ordinal);
                var excludedDays = new HashSet<string>(StringComparer.Ordinal);

                foreach (var ex in ev.Exdates)
                {
                    if (ex.AllDay || sInfo.AllDay)
                    {
                        var z = ex.AllDay ? TimeZoneInfo.Utc : occTz;
                        excludedDays.Add(TimeZoneHelper.GetWallParts(ex.Date, z).Ymd);
                    }
                    else
                    {
                        excludedInstants.Add(TimeZoneHelper.FormatIso(ex.Date));
                    }
                }

                if (!ev.RecurrenceId.HasValue && !string.IsNullOrEmpty(ev.Uid))
                {
                    if (overriddenInstantsByUid.TryGetValue(ev.Uid, out var ovInst))
                        excludedInstants.UnionWith(ovInst);
                    if (overriddenDaysByUid.TryGetValue(ev.Uid, out var ovDays))
                        excludedDays.UnionWith(ovDays);
                }

                foreach (var occ in occurrences)
                {
                    string sIso = TimeZoneHelper.FormatIso(occ.Start);
                    string occYmd = TimeZoneHelper.GetWallParts(occ.Start, occTz).Ymd;
                    if (excludedInstants.Contains(sIso) || excludedDays.Contains(occYmd))
                        continue;

                    results.Add(new SubscribedCalendarEvent
                    {
                        Id = $"{subId}:{sIso}:{cleanTitle}",
                        SubId = subId,
                        SourceName = sourceName,
                        Color = color,
                        Summary = cleanTitle,
                        StartIso = sIso,
                        EndIso = TimeZoneHelper.FormatIso(occ.End),
                        AllDay = sInfo.AllDay
                    });
                }
            }

            return results.OrderBy(e => e.StartIso, StringComparer.Ordinal).ToList();
        }

        public static List<string> UnfoldIcsLines(string text)
        {
            var raw = (text ?? "").Replace("\r\n", "\n").Replace("\r", "\n").Split('\n');
            var list = new List<string>(raw.Length);
            foreach (var line in raw)
            {
                if ((line.StartsWith(" ", StringComparison.Ordinal) || line.StartsWith("\t", StringComparison.Ordinal)) && list.Count > 0)
                    list[list.Count - 1] += line.Substring(1);
                else
                    list.Add(line);
            }
            return list;
        }

        private static string UnescapeIcsText(string s)
            => (s ?? "")
                .Replace("\\n", "\n", StringComparison.Ordinal)
                .Replace("\\N", "\n", StringComparison.Ordinal)
                .Replace("\\,", ",", StringComparison.Ordinal)
                .Replace("\\;", ";", StringComparison.Ordinal)
                .Replace("\\\\", "\\", StringComparison.Ordinal);

        private static (string Name, Dictionary<string, string> Params, string Value)? ParseContentLine(string line)
        {
            bool inQuotes = false;
            int colonIdx = -1;
            for (int i = 0; i < line.Length; i++)
            {
                char ch = line[i];
                if (ch == '"') inQuotes = !inQuotes;
                else if (ch == ':' && !inQuotes) { colonIdx = i; break; }
            }
            if (colonIdx <= 0) return null;

            string head = line.Substring(0, colonIdx);
            string val = line.Substring(colonIdx + 1);

            var segs = new List<string>();
            var cur = new StringBuilder();
            inQuotes = false;
            foreach (char ch in head)
            {
                if (ch == '"') { inQuotes = !inQuotes; cur.Append(ch); }
                else if (ch == ';' && !inQuotes) { segs.Add(cur.ToString()); cur.Clear(); }
                else cur.Append(ch);
            }
            segs.Add(cur.ToString());

            var prms = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            for (int i = 1; i < segs.Count; i++)
            {
                int eq = segs[i].IndexOf('=');
                if (eq > 0)
                {
                    string k = segs[i].Substring(0, eq).Trim().ToUpperInvariant();
                    string v = segs[i].Substring(eq + 1).Trim();
                    if (v.Length >= 2 && v.StartsWith("\"", StringComparison.Ordinal) && v.EndsWith("\"", StringComparison.Ordinal))
                        v = v.Substring(1, v.Length - 2);
                    prms[k] = v;
                }
            }
            return (segs[0].Trim().ToUpperInvariant(), prms, val);
        }

        private static (DateTimeOffset Date, bool AllDay)? ParseIcsDate(
            Dictionary<string, string> prms,
            string value,
            TimeZoneInfo fallbackTz)
        {
            string v = (value ?? "").Trim();
            string vType = prms.TryGetValue("VALUE", out var vt)
                ? vt.ToUpperInvariant()
                : (v.Contains('T') ? "DATE-TIME" : "DATE");

            if (vType == "DATE")
            {
                if (v.Length != 8 ||
                    !int.TryParse(v.Substring(0, 4), out int y) ||
                    !int.TryParse(v.Substring(4, 2), out int m) ||
                    !int.TryParse(v.Substring(6, 2), out int d) ||
                    TimeZoneHelper.ParseYmd($"{y:D4}-{m:D2}-{d:D2}") == null)
                    return null;
                return (TimeZoneHelper.Instant(y, m, d, 0, 0, 0, TimeZoneInfo.Utc), true);
            }

            bool isUtc = v.EndsWith("Z", StringComparison.OrdinalIgnoreCase);
            string digits = isUtc ? v.Substring(0, v.Length - 1) : v;
            var parts = digits.Split('T');
            if (parts.Length != 2 || parts[0].Length != 8 || parts[1].Length < 4) return null;
            if (!int.TryParse(parts[0].Substring(0, 4), out int dy) ||
                !int.TryParse(parts[0].Substring(4, 2), out int dm) ||
                !int.TryParse(parts[0].Substring(6, 2), out int dd) ||
                !int.TryParse(parts[1].Substring(0, 2), out int hh) ||
                !int.TryParse(parts[1].Substring(2, 2), out int mm))
                return null;
            int ss = 0;
            if (parts[1].Length >= 6) int.TryParse(parts[1].Substring(4, 2), out ss);
            if (hh is < 0 or > 23 || mm is < 0 or > 59) return null;

            if (isUtc)
                return (TimeZoneHelper.Instant(dy, dm, dd, hh, mm, Math.Clamp(ss, 0, 59), TimeZoneInfo.Utc), false);

            var tz = prms.TryGetValue("TZID", out var tzid) && !string.IsNullOrWhiteSpace(tzid)
                ? TimeZoneHelper.Resolve(tzid)
                : fallbackTz;
            return (TimeZoneHelper.Instant(dy, dm, dd, hh, mm, Math.Clamp(ss, 0, 59), tz), false);
        }

        private static TimeSpan? ParseIsoDuration(string raw)
        {
            string s = (raw ?? "").Trim().ToUpperInvariant();
            if (!s.StartsWith("P", StringComparison.Ordinal)) return null;
            double totalSec = 0;
            foreach (Match m in Regex.Matches(s, @"(\d+)([WDHMS])"))
            {
                if (!double.TryParse(m.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out double val))
                    continue;
                totalSec += m.Groups[2].Value switch
                {
                    "W" => val * 7 * 86400,
                    "D" => val * 86400,
                    "H" => val * 3600,
                    "M" => val * 60,
                    "S" => val,
                    _ => 0
                };
            }
            return totalSec > 0 ? TimeSpan.FromSeconds(totalSec) : null;
        }

        private static List<(DateTimeOffset Start, DateTimeOffset End)> ExpandOccurrences(
            DateTimeOffset start,
            TimeSpan duration,
            bool allDay,
            string? rrule,
            DateTimeOffset windowStart,
            DateTimeOffset windowEnd,
            TimeZoneInfo tz)
        {
            bool Overlaps(DateTimeOffset s, DateTimeOffset e)
                => e > s ? (s < windowEnd && e > windowStart) : (s >= windowStart && s < windowEnd);

            var outList = new List<(DateTimeOffset Start, DateTimeOffset End)>();
            if (string.IsNullOrWhiteSpace(rrule))
            {
                var end = start + duration;
                if (Overlaps(start, end)) outList.Add((start, end));
                return outList;
            }

            var kv = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var part in rrule.Trim().Split(';'))
            {
                var pair = part.Split('=', 2);
                if (pair.Length == 2) kv[pair[0].Trim()] = pair[1].Trim().ToUpperInvariant();
            }

            if (!kv.TryGetValue("FREQ", out var freq))
            {
                var end = start + duration;
                if (Overlaps(start, end)) outList.Add((start, end));
                return outList;
            }

            int interval = kv.TryGetValue("INTERVAL", out var ivStr) && int.TryParse(ivStr, out int iv) ? Math.Max(1, iv) : 1;
            int maxCount = kv.TryGetValue("COUNT", out var cStr) && int.TryParse(cStr, out int cnt) ? Math.Min(400, cnt) : 400;
            DateTimeOffset? untilDate = kv.TryGetValue("UNTIL", out var uStr)
                ? ParseIcsDate(new Dictionary<string, string>(), uStr, tz)?.Date
                : null;

            var byDayMap = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase)
            {
                ["SU"] = 0, ["MO"] = 1, ["TU"] = 2, ["WE"] = 3, ["TH"] = 4, ["FR"] = 5, ["SA"] = 6
            };
            List<int>? byWeekdays = null;
            if (kv.TryGetValue("BYDAY", out var rawDays))
            {
                byWeekdays = rawDays
                    .Split(',', StringSplitOptions.RemoveEmptyEntries)
                    .Select(tok => tok.Length >= 2 ? tok.Substring(tok.Length - 2) : tok)
                    .Where(s2 => byDayMap.ContainsKey(s2))
                    .Select(s2 => byDayMap[s2])
                    .ToList();
            }

            var effectiveTz = allDay ? TimeZoneInfo.Utc : tz;
            var startWp = TimeZoneHelper.GetWallParts(start, effectiveTz);
            int emittedTotal = 0;

            if (freq == "WEEKLY" && byWeekdays != null && byWeekdays.Count > 0)
            {
                int startDow = TimeZoneHelper.Weekday0Sun(startWp.Ymd);
                int mondayOffset = startDow == 0 ? -6 : (1 - startDow);
                string weekMondayYmd = TimeZoneHelper.ShiftYmd(startWp.Ymd, mondayOffset);
                var sortedDays = byWeekdays.OrderBy(d => d == 0 ? 7 : d).ToList();

                for (int wk = 0; wk < 260; wk++)
                {
                    foreach (int wd in sortedDays)
                    {
                        int off = wd == 0 ? 6 : (wd - 1);
                        string occYmd = TimeZoneHelper.ShiftYmd(weekMondayYmd, off);
                        if (string.CompareOrdinal(occYmd, startWp.Ymd) < 0) continue;
                        if (TimeZoneHelper.ParseYmd(occYmd) is not var (oy, om, od)) continue;

                        var occStart = TimeZoneHelper.Instant(oy, om, od, startWp.Hour, startWp.Minute, startWp.Second, effectiveTz);
                        if (untilDate.HasValue && occStart > untilDate.Value) return outList;
                        if (occStart >= windowEnd) return outList;

                        emittedTotal++;
                        var occEnd = occStart + duration;
                        if (Overlaps(occStart, occEnd)) outList.Add((occStart, occEnd));
                        if (emittedTotal >= maxCount) return outList;
                    }
                    weekMondayYmd = TimeZoneHelper.ShiftYmd(weekMondayYmd, 7 * interval);
                }
                return outList;
            }

            string cursorYmd = startWp.Ymd;
            int stepIdx = 0;
            while (emittedTotal < maxCount && stepIdx < 400)
            {
                if (TimeZoneHelper.ParseYmd(cursorYmd) is not var (cy, cm, cd)) break;
                var occStart = TimeZoneHelper.Instant(cy, cm, cd, startWp.Hour, startWp.Minute, startWp.Second, effectiveTz);
                if (untilDate.HasValue && occStart > untilDate.Value) break;
                if (occStart >= windowEnd) break;

                emittedTotal++;
                var occEnd = occStart + duration;
                if (Overlaps(occStart, occEnd)) outList.Add((occStart, occEnd));

                stepIdx++;
                switch (freq)
                {
                    case "DAILY":
                        cursorYmd = TimeZoneHelper.ShiftYmd(cursorYmd, interval);
                        break;
                    case "WEEKLY":
                        cursorYmd = TimeZoneHelper.ShiftYmd(cursorYmd, 7 * interval);
                        break;
                    case "MONTHLY":
                        int totalMonths = (startWp.Year * 12 + (startWp.Month - 1)) + stepIdx * interval;
                        int ny = totalMonths / 12;
                        int nm = (totalMonths % 12) + 1;
                        int nd = Math.Min(startWp.Day, TimeZoneHelper.DaysInMonth(ny, nm));
                        cursorYmd = $"{ny:D4}-{nm:D2}-{nd:D2}";
                        break;
                    case "YEARLY":
                        int yy = startWp.Year + stepIdx * interval;
                        int yd = Math.Min(startWp.Day, TimeZoneHelper.DaysInMonth(yy, startWp.Month));
                        cursorYmd = $"{yy:D4}-{startWp.Month:D2}-{yd:D2}";
                        break;
                    default:
                        return outList;
                }
            }

            return outList;
        }
    }
}
