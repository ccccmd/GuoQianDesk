using System;
using System.Collections.Generic;
using System.Globalization;

namespace GuoQianDesk.Core.Time
{
    /// <summary>
    /// 零依赖二十四节气、七十二候与农历速算（1:1 对齐 `shared/almanac.ts` 寿星天文常数公式 + .NET `ChineseLunisolarCalendar` 线程安全缓存）。
    /// </summary>
    public static class SolarAlmanac
    {
        public sealed record AlmanacSnapshot(
            string CurrentTerm,
            bool IsExactTermDay,
            string PentadOrder,
            string Phenology,
            string Note,
            string NextTerm,
            int DaysToNext,
            string LunarText
        );

        private sealed record TermSpec(
            string Name,
            int Month,
            double C21,
            IReadOnlyDictionary<int, int> Delta,
            (string P1, string P2, string P3) Pentads,
            string Note
        );

        private static readonly IReadOnlyDictionary<int, int> EmptyDelta = new Dictionary<int, int>();

        private static readonly TermSpec[] Terms =
        {
            new("小寒", 1, 5.4055, new Dictionary<int, int> { [2019] = -1 }, ("雁北乡", "鹊始巢", "雉始鸲"), "岁暮天寒，宜守炉专注"),
            new("大寒", 1, 20.12, new Dictionary<int, int> { [2082] = 1 }, ("鸡始乳", "征鸟厉疾", "水泽腹坚"), "冬尽春回，宜扫尘结项"),
            new("立春", 2, 3.87, EmptyDelta, ("东风解冻", "蛰虫始振", "鱼陟负冰"), "春气始生，宜立新签"),
            new("雨水", 2, 18.73, new Dictionary<int, int> { [2026] = -1 }, ("獭祭鱼", "鸿雁来", "草木萌动"), "春雨润纸，宜循序理旧"),
            new("惊蛰", 3, 5.63, EmptyDelta, ("桃始华", "仓庚鸣", "鹰化为鸠"), "春雷启蛰，宜清结积案"),
            new("春分", 3, 20.646, new Dictionary<int, int> { [2084] = 1 }, ("玄鸟至", "雷乃发声", "始电"), "昼夜均平，宜留白有时"),
            new("清明", 4, 4.81, EmptyDelta, ("桐始华", "田鼠化为鴽", "虹始见"), "气清景明，宜删繁就简"),
            new("谷雨", 4, 20.1, EmptyDelta, ("萍始生", "鸣鸠拂其羽", "戴胜降于桑"), "雨生百谷，宜深耕长串"),
            new("立夏", 5, 5.52, new Dictionary<int, int> { [1911] = 1 }, ("蝼蝈鸣", "蚯蚓出", "王瓜生"), "万物繁茂，宜笃定节奏"),
            new("小满", 5, 21.04, new Dictionary<int, int> { [2008] = 1 }, ("苦菜秀", "靡草死", "麦秋至"), "小得盈满，从容不迫"),
            new("芒种", 6, 5.678, new Dictionary<int, int> { [1902] = 1 }, ("螳螂生", "鵙始鸣", "反舌无声"), "忙种有时，一事一毕"),
            new("夏至", 6, 21.37, EmptyDelta, ("鹿角解", "蜩始鸣", "半夏生"), "日长至极，晨起理要事"),
            new("小暑", 7, 7.108, new Dictionary<int, int> { [2016] = 1 }, ("温风至", "蟋蟀居宇", "鹰始鸷"), "暑气渐盛，焚香静心"),
            new("大暑", 7, 22.83, EmptyDelta, ("腐草为萤", "土润溽暑", "大雨时行"), "择要而行，急事慢做"),
            new("立秋", 8, 7.5, new Dictionary<int, int> { [2002] = 1 }, ("凉风至", "白露降", "寒蝉鸣"), "新凉入席，复盘收拢"),
            new("处暑", 8, 23.13, EmptyDelta, ("鹰乃祭鸟", "天地始肃", "禾乃登"), "暑退天澄，颗粒归仓"),
            new("白露", 9, 7.646, new Dictionary<int, int> { [1927] = 1 }, ("鸿雁来", "玄鸟归", "群鸟养羞"), "露凝成白，提笔录思"),
            new("秋分", 9, 23.042, EmptyDelta, ("雷始收声", "蛰虫坯户", "水始涸"), "秋色平分，去芜存菁"),
            new("寒露", 10, 8.318, EmptyDelta, ("鸿雁来宾", "雀入大水为蛤", "菊有黄华"), "露寒生凉，串联旧札"),
            new("霜降", 10, 23.438, new Dictionary<int, int> { [2089] = 1 }, ("豺乃祭兽", "草木黄落", "蛰虫咸俯"), "霜叶归根，扎实收官"),
            new("立冬", 11, 7.438, new Dictionary<int, int> { [2089] = 1 }, ("水始冰", "地始冻", "雉入大水为蜃"), "冬藏伊始，蓄力守常"),
            new("小雪", 11, 22.36, new Dictionary<int, int> { [1978] = 1 }, ("虹藏不见", "天气上升地气下降", "闭塞而成冬"), "初雪清寒，围炉理签"),
            new("大雪", 12, 7.18, EmptyDelta, ("鹖鴠不鸣", "虎始交", "荔挺出"), "仲冬雪盛，温茶理串"),
            new("冬至", 12, 21.94, new Dictionary<int, int> { [2021] = -1 }, ("蚯蚓结", "麋角解", "水泉动"), "一阳来复，笃定新程")
        };

        private static readonly string[] LunarMonths = { "正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月" };
        private static readonly string[] LunarDays =
        {
            "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
            "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
            "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
        };

        private static readonly object CacheLock = new();
        private static readonly Dictionary<string, (string Text, bool IsSolarTermOrFestival)> SubLabelCache = new();
        private static readonly Dictionary<string, AlmanacSnapshot> SnapshotCache = new();
        private static readonly ChineseLunisolarCalendar SharedLunarCal = new();

        private static string TermDayInYear(int year, TermSpec spec)
        {
            int y = year % 100;
            int leapBase = spec.Month <= 2 ? (y - 1) : y;
            int leapCount = (int)Math.Floor(leapBase / 4.0);
            int delta = spec.Delta.TryGetValue(year, out var dv) ? dv : 0;
            int raw = (int)Math.Floor(y * 0.2422 + spec.C21) - leapCount + delta;
            int day = Math.Clamp(raw, 1, 28);
            return $"{year:D4}-{spec.Month:D2}-{day:D2}";
        }

        public static string? ExactTermName(string ymd)
        {
            if (TimeZoneHelper.ParseYmd(ymd) is not var (year, month, _) || year < 2000 || year > 2099)
                return null;

            foreach (var spec in Terms)
            {
                if (spec.Month == month && TermDayInYear(year, spec) == ymd)
                    return spec.Name;
            }
            return null;
        }

        public static (string Text, bool IsSolarTermOrFestival) CalendarSubLabel(string ymd)
        {
            lock (CacheLock)
            {
                if (SubLabelCache.TryGetValue(ymd, out var hit))
                    return hit;
            }

            (string Text, bool IsHighlight) computed;
            if (ExactTermName(ymd) is string term)
            {
                computed = (term, true);
            }
            else
            {
                var (_, m, d, isLeap) = GetLunarComponents(ymd);
                string? fest = null;
                if (!isLeap)
                {
                    fest = (m, d) switch
                    {
                        (1, 1) => "春节",
                        (1, 15) => "元宵",
                        (5, 5) => "端午",
                        (7, 7) => "七夕",
                        (8, 15) => "中秋",
                        (9, 9) => "重阳",
                        (12, 8) => "腊八",
                        _ => null
                    };
                }

                if (fest != null)
                {
                    computed = (fest, true);
                }
                else if (d == 1)
                {
                    var mName = LunarMonths[Math.Clamp(m - 1, 0, 11)];
                    computed = (isLeap ? $"闰{mName}" : mName, false);
                }
                else
                {
                    computed = (LunarDays[Math.Clamp(d - 1, 0, 29)], false);
                }
            }

            lock (CacheLock)
            {
                if (SubLabelCache.Count > 1000) SubLabelCache.Clear();
                SubLabelCache[ymd] = computed;
            }
            return computed;
        }

        public static AlmanacSnapshot? Compute(string ymd)
        {
            lock (CacheLock)
            {
                if (SnapshotCache.TryGetValue(ymd, out var hit))
                    return hit;
            }

            if (TimeZoneHelper.ParseYmd(ymd) is not var (year, _, _) || year < 2000 || year > 2099)
                return null;

            var timeline = new List<(string Ymd, TermSpec Spec)>(26)
            {
                (TermDayInYear(year - 1, Terms[23]), Terms[23])
            };
            foreach (var spec in Terms)
                timeline.Add((TermDayInYear(year, spec), spec));
            timeline.Add((TermDayInYear(year + 1, Terms[0]), Terms[0]));

            int curIdx = 0;
            for (int i = 0; i < timeline.Count; i++)
            {
                if (string.CompareOrdinal(timeline[i].Ymd, ymd) <= 0)
                    curIdx = i;
                else
                    break;
            }

            var cur = timeline[curIdx];
            var next = timeline[Math.Min(timeline.Count - 1, curIdx + 1)];
            int elapsed = Math.Max(0, TimeZoneHelper.DiffDays(cur.Ymd, ymd));
            int pentadIdx = elapsed >= 10 ? 2 : (elapsed >= 5 ? 1 : 0);
            string pentadOrder = pentadIdx switch { 0 => "初候", 1 => "二候", _ => "三候" };
            string phenology = pentadIdx switch { 0 => cur.Spec.Pentads.P1, 1 => cur.Spec.Pentads.P2, _ => cur.Spec.Pentads.P3 };

            var (_, lm, ld, isLeap) = GetLunarComponents(ymd);
            var mStr = (isLeap ? "闰" : "") + LunarMonths[Math.Clamp(lm - 1, 0, 11)];
            var dStr = LunarDays[Math.Clamp(ld - 1, 0, 29)];

            var result = new AlmanacSnapshot(
                CurrentTerm: cur.Spec.Name,
                IsExactTermDay: cur.Ymd == ymd,
                PentadOrder: pentadOrder,
                Phenology: phenology,
                Note: cur.Spec.Note,
                NextTerm: next.Spec.Name,
                DaysToNext: Math.Max(1, TimeZoneHelper.DiffDays(ymd, next.Ymd)),
                LunarText: $"{mStr}{dStr}"
            );

            lock (CacheLock)
            {
                if (SnapshotCache.Count > 400) SnapshotCache.Clear();
                SnapshotCache[ymd] = result;
            }
            return result;
        }

        private static (int Year, int Month, int Day, bool IsLeap) GetLunarComponents(string ymd)
        {
            if (TimeZoneHelper.ParseYmd(ymd) is not var (y, m, d))
                return (2026, 1, 1, false);

            var dt = new DateTime(y, m, d, 12, 0, 0, DateTimeKind.Unspecified);
            lock (CacheLock)
            {
                if (dt < SharedLunarCal.MinSupportedDateTime || dt > SharedLunarCal.MaxSupportedDateTime)
                    return (y, 1, 1, false);

                int lYear = SharedLunarCal.GetYear(dt);
                int rawMonth = SharedLunarCal.GetMonth(dt);
                int lDay = SharedLunarCal.GetDayOfMonth(dt);
                int leapMonth = SharedLunarCal.GetLeapMonth(lYear);

                bool isLeap = leapMonth > 0 && rawMonth == leapMonth;
                int actualMonth = (leapMonth > 0 && rawMonth >= leapMonth) ? rawMonth - 1 : rawMonth;
                return (lYear, Math.Clamp(actualMonth, 1, 12), Math.Clamp(lDay, 1, 30), isLeap);
            }
        }
    }
}
