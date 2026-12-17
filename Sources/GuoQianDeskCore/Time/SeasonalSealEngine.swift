import Foundation

/// 「四时印谱 · 二十四节气藏印匣」与节气大气微粒推演引擎（1:1 同构上游 `SeasonalSealCabinet.tsx`）。
public enum SeasonalSealEngine {
    public enum AtmosphericParticleKind: String, Equatable, Sendable {
        case winterSnow      // 冬：六瓣微雪晶
        case springPetalRain // 春：细雨丝与淡花瓣微影
        case summerSunMote   // 夏：晴窗浮金微尘
        case autumnGinkgo    // 秋：暖金银杏微叶
    }

    public struct CompletionDayRecord: Equatable, Sendable {
        public let dayYMD: String
        public let count: Int
        public let sampleTitle: String?

        public init(dayYMD: String, count: Int, sampleTitle: String?) {
            self.dayYMD = dayYMD
            self.count = count
            self.sampleTitle = sampleTitle
        }
    }

    public struct TermWindow: Equatable, Sendable {
        public let name: String
        public let season: String
        public let ranges: [(start: String, end: String)]
        public let motto: String

        public static func == (lhs: TermWindow, rhs: TermWindow) -> Bool {
            lhs.name == rhs.name && lhs.season == rhs.season && lhs.motto == rhs.motto
        }
    }

    public struct StampedTermInfo: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public let name: String
        public let season: String
        public let index: Int
        public let isIntaglio: Bool // true = 阴文满朱，false = 阳文朱框
        public let motto: String
        public let rangeLabel: String
        public let unlocked: Bool
        public let count: Int
        public let firstDay: String?
        public let sampleTitle: String?
    }

    public static let terms24: [TermWindow] = [
        TermWindow(name: "立春", season: "春", ranges: [("02-04", "02-18")], motto: "春气始生，开笔立签"),
        TermWindow(name: "雨水", season: "春", ranges: [("02-19", "03-04")], motto: "好雨润纸，循序理旧"),
        TermWindow(name: "惊蛰", season: "春", ranges: [("03-05", "03-19")], motto: "春雷启蛰，破滞清案"),
        TermWindow(name: "春分", season: "春", ranges: [("03-20", "04-03")], motto: "昼夜均平，轻重得宜"),
        TermWindow(name: "清明", season: "春", ranges: [("04-04", "04-19")], motto: "气清景明，删繁就简"),
        TermWindow(name: "谷雨", season: "春", ranges: [("04-20", "05-04")], motto: "雨生百谷，厚积长串"),

        TermWindow(name: "立夏", season: "夏", ranges: [("05-05", "05-19")], motto: "万物并秀，笃定节奏"),
        TermWindow(name: "小满", season: "夏", ranges: [("05-20", "06-04")], motto: "小得盈满，留白从容"),
        TermWindow(name: "芒种", season: "夏", ranges: [("06-05", "06-20")], motto: "忙种有时，一事一毕"),
        TermWindow(name: "夏至", season: "夏", ranges: [("06-21", "07-06")], motto: "日长至极，晨理要事"),
        TermWindow(name: "小暑", season: "夏", ranges: [("07-07", "07-21")], motto: "焚香静心，稳步推进"),
        TermWindow(name: "大暑", season: "夏", ranges: [("07-22", "08-06")], motto: "择要而行，急事慢做"),

        TermWindow(name: "立秋", season: "秋", ranges: [("08-07", "08-22")], motto: "新凉入席，复盘收拢"),
        TermWindow(name: "处暑", season: "秋", ranges: [("08-23", "09-06")], motto: "暑退天澄，颗粒归仓"),
        TermWindow(name: "白露", season: "秋", ranges: [("09-07", "09-21")], motto: "露凝成白，提笔录思"),
        TermWindow(name: "秋分", season: "秋", ranges: [("09-22", "10-07")], motto: "秋色平分，去芜存菁"),
        TermWindow(name: "寒露", season: "秋", ranges: [("10-08", "10-22")], motto: "灯下深思，串联旧札"),
        TermWindow(name: "霜降", season: "秋", ranges: [("10-23", "11-06")], motto: "霜叶归根，扎实收官"),

        TermWindow(name: "立冬", season: "冬", ranges: [("11-07", "11-21")], motto: "冬藏伊始，蓄力守常"),
        TermWindow(name: "小雪", season: "冬", ranges: [("11-22", "12-06")], motto: "初雪清寒，围炉理签"),
        TermWindow(name: "大雪", season: "冬", ranges: [("12-07", "12-20")], motto: "仲冬雪盛，温茶敛思"),
        TermWindow(name: "冬至", season: "冬", ranges: [("12-21", "12-31"), ("01-01", "01-04")], motto: "一阳来复，笃定新程"),
        TermWindow(name: "小寒", season: "冬", ranges: [("01-05", "01-19")], motto: "岁暮天寒，守炉日毕"),
        TermWindow(name: "大寒", season: "冬", ranges: [("01-20", "02-03")], motto: "冬尽春回，扫尘迎新")
    ]

    public static func particleKind(forTermName termName: String?) -> AtmosphericParticleKind {
        guard let name = termName,
              let hit = terms24.first(where: { $0.name == name }) else {
            return .winterSnow
        }
        switch hit.season {
        case "春": return .springPetalRain
        case "夏": return .summerSunMote
        case "秋": return .autumnGinkgo
        default:   return .winterSnow
        }
    }

    public static func computeSeals(from dayRecords: [CompletionDayRecord]) -> [StampedTermInfo] {
        let ordered = dayRecords
            .filter { $0.count > 0 && $0.dayYMD.count >= 10 }
            .sorted { $0.dayYMD < $1.dayYMD }

        return terms24.enumerated().map { index, term in
            var total = 0
            var firstDay: String?
            var sampleTitle: String?

            for item in ordered {
                let md = String(item.dayYMD.suffix(5))
                let matched = term.ranges.contains { r in
                    md >= r.start && md <= r.end
                }
                if matched {
                    total += item.count
                    if firstDay == nil {
                        firstDay = item.dayYMD
                        sampleTitle = item.sampleTitle
                    }
                }
            }

            let r0 = term.ranges[0]
            let rLast = term.ranges[term.ranges.count - 1]
            let label = "\(r0.start.replacingOccurrences(of: "-", with: "."))–\(rLast.end.replacingOccurrences(of: "-", with: "."))"

            return StampedTermInfo(
                name: term.name,
                season: term.season,
                index: index,
                isIntaglio: index.isMultiple(of: 2),
                motto: term.motto,
                rangeLabel: label,
                unlocked: total > 0,
                count: total,
                firstDay: firstDay,
                sampleTitle: sampleTitle
            )
        }
    }
}
