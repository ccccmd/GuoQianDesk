using System;
using System.Collections.Generic;
using System.Globalization;

namespace GuoQianDesk.Core.Time
{
    /// <summary>
    /// 跨时区日历与瞬时换算工具（与果签服务端 `tz.ts` 及 macOS `TimeZoneHelper.swift` 完全同口径）。
    /// 自动兼容 IANA 时区 ID（如 `Asia/Shanghai`）与 Windows 时区 ID（如 `China Standard Time`）。
    /// </summary>
    public static class TimeZoneHelper
    {
        public readonly record struct WallParts(int Year, int Month, int Day, int Hour = 0, int Minute = 0, int Second = 0)
        {
            public string Ymd => $"{Year:D4}-{Month:D2}-{Day:D2}";
            public string Hm => $"{Hour:D2}:{Minute:D2}";
        }

        private static readonly Dictionary<string, string> IanaFallbackMap = new(StringComparer.OrdinalIgnoreCase)
        {
            ["Asia/Shanghai"] = "China Standard Time",
            ["Asia/Chongqing"] = "China Standard Time",
            ["Asia/Hong_Kong"] = "China Standard Time",
            ["Asia/Taipei"] = "Taipei Standard Time",
            ["Asia/Tokyo"] = "Tokyo Standard Time",
            ["America/Los_Angeles"] = "Pacific Standard Time",
            ["America/New_York"] = "Eastern Standard Time",
            ["Europe/London"] = "GMT Standard Time",
            ["UTC"] = "UTC"
        };

        public static TimeZoneInfo Resolve(string? identifier)
        {
            var id = identifier?.Trim();
            if (string.IsNullOrEmpty(id))
                return TimeZoneInfo.Local;

            try
            {
                return TimeZoneInfo.FindSystemTimeZoneById(id);
            }
            catch
            {
                if (TimeZoneInfo.TryConvertIanaIdToWindowsId(id, out var winId) && !string.IsNullOrEmpty(winId))
                {
                    try { return TimeZoneInfo.FindSystemTimeZoneById(winId); } catch { }
                }
                if (IanaFallbackMap.TryGetValue(id, out var mapped))
                {
                    try { return TimeZoneInfo.FindSystemTimeZoneById(mapped); } catch { }
                }
            }
            return TimeZoneInfo.Local;
        }

        public static WallParts GetWallParts(DateTimeOffset instant, TimeZoneInfo tz)
        {
            var local = TimeZoneInfo.ConvertTime(instant, tz);
            return new WallParts(local.Year, local.Month, local.Day, local.Hour, local.Minute, local.Second);
        }

        public static string TodayKey(TimeZoneInfo tz, DateTimeOffset? now = null)
            => GetWallParts(now ?? DateTimeOffset.UtcNow, tz).Ymd;

        public static DateTimeOffset Instant(
            int year, int month, int day,
            int hour = 0, int minute = 0, int second = 0,
            TimeZoneInfo? tz = null)
        {
            var zone = tz ?? TimeZoneInfo.Local;
            var unspec = new DateTime(year, month, day, hour, minute, second, DateTimeKind.Unspecified);
            if (zone.IsInvalidTime(unspec))
            {
                unspec = unspec.AddHours(1);
            }
            var offset = zone.GetUtcOffset(unspec);
            return new DateTimeOffset(unspec, offset).ToUniversalTime();
        }

        public static DateTimeOffset? ParseIso(string? raw, TimeZoneInfo? defaultTimeZone = null)
        {
            var s = raw?.Trim();
            if (string.IsNullOrEmpty(s))
                return null;

            var tz = defaultTimeZone ?? TimeZoneInfo.Local;

            // 纯 YYYY-MM-DD -> 账号时区当天 09:00
            if (s.Length == 10 && ParseYmd(s) is var (y0, m0, d0))
            {
                return Instant(y0, m0, d0, 9, 0, 0, tz);
            }

            // 带 Z 或显式时区偏移的 ISO8601
            if (s.EndsWith("Z", StringComparison.OrdinalIgnoreCase) ||
                (s.Length > 10 && (s.IndexOf('+', 10) > 0 || s.IndexOf('-', 10) > 0)))
            {
                if (DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var dto))
                    return dto.ToUniversalTime();
            }

            // 无时区墙钟 YYYY-MM-DDTHH:mm(:ss)
            var normalized = s.Replace(' ', 'T');
            var parts = normalized.Split('T');
            if (parts.Length == 2 && ParseYmd(parts[0]) is var (y, m, d))
            {
                var tParts = parts[1].Split(':');
                if (tParts.Length >= 2 &&
                    int.TryParse(tParts[0], out var hh) &&
                    int.TryParse(tParts[1], out var mm))
                {
                    var ss = 0;
                    if (tParts.Length >= 3)
                    {
                        int.TryParse(tParts[2].Split('.')[0], out ss);
                    }
                    if (hh is >= 0 and <= 23 && mm is >= 0 and <= 59 && ss is >= 0 and <= 59)
                        return Instant(y, m, d, hh, mm, ss, tz);
                }
            }

            if (DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var fallback))
                return fallback.ToUniversalTime();

            return null;
        }

        public static string FormatIso(DateTimeOffset instant)
            => instant.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);

        public static string? Ymd(string? iso, TimeZoneInfo tz)
            => ParseIso(iso, tz) is DateTimeOffset dt ? GetWallParts(dt, tz).Ymd : null;

        public static string? Hm(string? iso, TimeZoneInfo tz)
            => ParseIso(iso, tz) is DateTimeOffset dt ? GetWallParts(dt, tz).Hm : null;

        public static (int Year, int Month, int Day)? ParseYmd(string? ymd)
        {
            if (string.IsNullOrWhiteSpace(ymd)) return null;
            var segs = ymd.Trim().Split('-');
            if (segs.Length != 3 || segs[0].Length != 4) return null;
            if (!int.TryParse(segs[0], out var y) ||
                !int.TryParse(segs[1], out var m) ||
                !int.TryParse(segs[2], out var d))
                return null;
            if (m < 1 || m > 12 || d < 1 || d > 31) return null;

            var days = DaysFromCivil(y, m, d);
            var back = CivilFromDays(days);
            if (back.Year != y || back.Month != m || back.Day != d)
                return null; // 拒绝 2026-02-30 等越界日
            return (y, m, d);
        }

        /// <summary>
        /// Howard Hinnant 纯整数公历天数算法：距 1970-01-01 的整数天（跨时区完全恒定）。
        /// </summary>
        public static int DaysFromCivil(int year, int month, int day)
        {
            int y = year - (month <= 2 ? 1 : 0);
            int era = (y >= 0 ? y : y - 399) / 400;
            int yoe = y - era * 400;
            int mp = month + (month > 2 ? -3 : 9);
            int doy = (153 * mp + 2) / 5 + day - 1;
            int doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
            return era * 146097 + doe - 719468;
        }

        public static (int Year, int Month, int Day) CivilFromDays(int z)
        {
            int zp = z + 719468;
            int era = (zp >= 0 ? zp : zp - 146096) / 146097;
            int doe = zp - era * 146097;
            int yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
            int y = yoe + era * 400;
            int doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
            int mp = (5 * doy + 2) / 153;
            int d = doy - (153 * mp + 2) / 5 + 1;
            int m = mp + (mp < 10 ? 3 : -9);
            return (y + (m <= 2 ? 1 : 0), m, d);
        }

        public static string YmdFromDays(int days)
        {
            var (y, m, d) = CivilFromDays(days);
            return $"{y:D4}-{m:D2}-{d:D2}";
        }

        public static int? DaysFromYmd(string ymd)
            => ParseYmd(ymd) is var (y, m, d) ? DaysFromCivil(y, m, d) : null;

        public static string ShiftYmd(string ymd, int offsetDays)
            => DaysFromYmd(ymd) is int baseDays ? YmdFromDays(baseDays + offsetDays) : ymd;

        public static int DiffDays(string fromYmd, string toYmd)
        {
            if (DaysFromYmd(fromYmd) is int a && DaysFromYmd(toYmd) is int b)
                return b - a;
            return 0;
        }

        public static int DaysInMonth(int year, int month)
        {
            if (year < 1 || year > 9999 || month < 1 || month > 12) return 30;
            return DateTime.DaysInMonth(year, month);
        }

        /// <summary>
        /// 星期几：0 = 周日 .. 6 = 周六（与 JS Date.getDay() 及 RecurRule.ByWeekday 完全一致）。
        /// </summary>
        public static int Weekday0Sun(int days)
        {
            int w = (days + 4) % 7;
            return w < 0 ? w + 7 : w;
        }

        public static int Weekday0Sun(string ymd)
            => DaysFromYmd(ymd) is int d ? Weekday0Sun(d) : 1;

        /// <summary>
        /// 严守 AGENTS.md：未来写「N 天后到期」绝不写「还剩 N 天」；全天任务（00:00:00）显示「今天」或「明天到期」。
        /// </summary>
        public static (string Text, int OverdueDays)? DueBadgeText(string? effectiveIso, string todayYmd, TimeZoneInfo tz)
        {
            if (ParseIso(effectiveIso, tz) is not DateTimeOffset dt)
                return null;

            var wp = GetWallParts(dt, tz);
            bool hasExplicitClock = !(wp.Hour == 0 && wp.Minute == 0 && wp.Second == 0);
            int delta = DiffDays(todayYmd, wp.Ymd);

            if (delta < 0)
                return ($"逾期 {-delta} 天", -delta);
            if (delta == 0)
                return (hasExplicitClock ? wp.Hm : "今天", 0);
            if (delta == 1)
                return (hasExplicitClock ? $"明天 {wp.Hm}" : "明天到期", 0);
            return ($"{delta} 天后到期", 0);
        }
    }
}
