using System;
using System.Collections.Generic;
using System.Linq;

namespace GuoQianDesk.Core.Time
{
    /// <summary>
    /// 「四时印谱 · 二十四节气藏印匣」与节气大气微粒推演引擎（与 macOS `SeasonalSealEngine.swift` 及上游 `SeasonalSealCabinet.tsx` 1:1 同构）。
    /// </summary>
    public static class SeasonalSealEngine
    {
        public enum AtmosphericParticleKind
        {
            WinterSnow,      // 冬：六瓣微雪晶
            SpringPetalRain, // 春：细雨丝与淡花瓣微影
            SummerSunMote,   // 夏：晴窗浮金微尘
            AutumnGinkgo     // 秋：暖金银杏微叶
        }

        public sealed record CompletionDayRecord(string DayYmd, int Count, string? SampleTitle);

        public sealed record TermWindow(
            string Name,
            string Season,
            (string Start, string End)[] Ranges,
            string Motto);

        public sealed record StampedTermInfo(
            string Name,
            string Season,
            int Index,
            bool IsIntaglio,
            string Motto,
            string RangeLabel,
            bool Unlocked,
            int Count,
            string? FirstDay,
            string? SampleTitle);

        public static readonly IReadOnlyList<TermWindow> Terms24 = new[]
        {
            new TermWindow("立春", "春", new[] { ("02-04", "02-18") }, "春风初起，万象更新"),
            new TermWindow("雨水", "春", new[] { ("02-19", "03-04") }, "好雨知时，循序渐进"),
            new TermWindow("惊蛰", "春", new[] { ("03-05", "03-19") }, "春雷始鸣，焕发活力"),
            new TermWindow("春分", "春", new[] { ("03-20", "04-03") }, "昼夜均平，轻重得宜"),
            new TermWindow("清明", "春", new[] { ("04-04", "04-19") }, "气清景明，删繁就简"),
            new TermWindow("谷雨", "春", new[] { ("04-20", "05-04") }, "雨生百谷，稳扎稳打"),

            new TermWindow("立夏", "夏", new[] { ("05-05", "05-19") }, "万物并秀，保持节奏"),
            new TermWindow("小满", "夏", new[] { ("05-20", "06-04") }, "小得盈满，留白从容"),
            new TermWindow("芒种", "夏", new[] { ("06-05", "06-20") }, "耕耘有时，一事一毕"),
            new TermWindow("夏至", "夏", new[] { ("06-21", "07-06") }, "白昼最长，专注要事"),
            new TermWindow("小暑", "夏", new[] { ("07-07", "07-21") }, "心静自然凉，稳步推进"),
            new TermWindow("大暑", "夏", new[] { ("07-22", "08-06") }, "择要而行，急事慢做"),

            new TermWindow("立秋", "秋", new[] { ("08-07", "08-22") }, "微凉入秋，整理收获"),
            new TermWindow("处暑", "秋", new[] { ("08-23", "09-06") }, "暑退天澄，颗粒归仓"),
            new TermWindow("白露", "秋", new[] { ("09-07", "09-21") }, "秋露清朗，记录所思"),
            new TermWindow("秋分", "秋", new[] { ("09-22", "10-07") }, "秋色平分，去芜存菁"),
            new TermWindow("寒露", "秋", new[] { ("10-08", "10-22") }, "夜凉静思，梳理脉络"),
            new TermWindow("霜降", "秋", new[] { ("10-23", "11-06") }, "霜叶知秋，扎实收尾"),

            new TermWindow("立冬", "冬", new[] { ("11-07", "11-21") }, "冬日伊始，蓄力日常"),
            new TermWindow("小雪", "冬", new[] { ("11-22", "12-06") }, "初雪清寒，从容有序"),
            new TermWindow("大雪", "冬", new[] { ("12-07", "12-20") }, "仲冬温茶，沉心专注"),
            new TermWindow("冬至", "冬", new[] { ("12-21", "12-31"), ("01-01", "01-04") }, "冬至阳生，开启新程"),
            new TermWindow("小寒", "冬", new[] { ("01-05", "01-19") }, "岁暮天寒，温暖收官"),
            new TermWindow("大寒", "冬", new[] { ("01-20", "02-03") }, "冬尽春回，辞旧迎新")
        };

        public static AtmosphericParticleKind ParticleKindForTerm(string? termName)
        {
            if (string.IsNullOrEmpty(termName))
                return AtmosphericParticleKind.WinterSnow;

            var hit = Terms24.FirstOrDefault(t => t.Name == termName);
            return hit?.Season switch
            {
                "春" => AtmosphericParticleKind.SpringPetalRain,
                "夏" => AtmosphericParticleKind.SummerSunMote,
                "秋" => AtmosphericParticleKind.AutumnGinkgo,
                _ => AtmosphericParticleKind.WinterSnow
            };
        }

        public static List<StampedTermInfo> ComputeSeals(IEnumerable<CompletionDayRecord> dayRecords)
        {
            var ordered = dayRecords
                .Where(r => r.Count > 0 && r.DayYmd.Length >= 10)
                .OrderBy(r => r.DayYmd, StringComparer.Ordinal)
                .ToList();

            var result = new List<StampedTermInfo>(Terms24.Count);
            for (int index = 0; index < Terms24.Count; index++)
            {
                var term = Terms24[index];
                int total = 0;
                string? firstDay = null;
                string? sampleTitle = null;

                foreach (var item in ordered)
                {
                    string md = item.DayYmd.Substring(item.DayYmd.Length - 5);
                    bool matched = false;
                    foreach (var (start, end) in term.Ranges)
                    {
                        if (string.CompareOrdinal(md, start) >= 0 && string.CompareOrdinal(md, end) <= 0)
                        {
                            matched = true;
                            break;
                        }
                    }
                    if (matched)
                    {
                        total += item.Count;
                        if (firstDay == null)
                        {
                            firstDay = item.DayYmd;
                            sampleTitle = item.SampleTitle;
                        }
                    }
                }

                var r0 = term.Ranges[0];
                var rLast = term.Ranges[term.Ranges.Length - 1];
                string rangeLabel = $"{r0.Start.Replace('-', '.')}–{rLast.End.Replace('-', '.')}";

                result.Add(new StampedTermInfo(
                    Name: term.Name,
                    Season: term.Season,
                    Index: index,
                    IsIntaglio: (index % 2) == 0,
                    Motto: term.Motto,
                    RangeLabel: rangeLabel,
                    Unlocked: total > 0,
                    Count: total,
                    FirstDay: firstDay,
                    SampleTitle: sampleTitle));
            }
            return result;
        }
    }
}
