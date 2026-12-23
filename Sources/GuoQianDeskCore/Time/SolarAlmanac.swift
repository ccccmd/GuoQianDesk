import Foundation

/// 零依赖二十四节气、七十二候与农历速算（1:1 对齐 `shared/almanac.ts` 寿星天文常数公式 + 系统农历日历）。
public enum SolarAlmanac {
    public struct AlmanacSnapshot: Equatable, Sendable {
        public let currentTerm: String
        public let isExactTermDay: Bool
        public let pentadOrder: String // 初候 / 二候 / 三候
        public let phenology: String
        public let note: String
        public let nextTerm: String
        public let daysToNext: Int
        public let lunarText: String
    }

    private struct TermSpec {
        let name: String
        let month: Int
        let c21: Double
        let delta: [Int: Int]
        let pentads: (String, String, String)
        let note: String
    }

    private static let terms: [TermSpec] = [
        TermSpec(name: "小寒", month: 1, c21: 5.4055, delta: [2019: -1], pentads: ("雁北乡", "鹊始巢", "雉始鸲"), note: "天气寒冷，专注做好眼前的事"),
        TermSpec(name: "大寒", month: 1, c21: 20.12, delta: [2082: 1], pentads: ("鸡始乳", "征鸟厉疾", "水泽腹坚"), note: "岁末将至，整理旧事迎接新春"),
        TermSpec(name: "立春", month: 2, c21: 3.87, delta: [:], pentads: ("东风解冻", "蛰虫始振", "鱼陟负冰"), note: "万物更新，开启新的计划"),
        TermSpec(name: "雨水", month: 2, c21: 18.73, delta: [2026: -1], pentads: ("獭祭鱼", "鸿雁来", "草木萌动"), note: "春雨微凉，按部就班处理待办"),
        TermSpec(name: "惊蛰", month: 3, c21: 5.63, delta: [:], pentads: ("桃始华", "仓庚鸣", "鹰化为鸠"), note: "春光正好，把搁置的事顺手做完"),
        TermSpec(name: "春分", month: 3, c21: 20.646, delta: [2084: 1], pentads: ("玄鸟至", "雷乃发声", "始电"), note: "昼夜均平，劳逸结合保持节奏"),
        TermSpec(name: "清明", month: 4, c21: 4.81, delta: [:], pentads: ("桐始华", "田鼠化为鴽", "虹始见"), note: "春风和煦，删繁就简轻松前行"),
        TermSpec(name: "谷雨", month: 4, c21: 20.1, delta: [:], pentads: ("萍始生", "鸣鸠拂其羽", "戴胜降于桑"), note: "循序渐进，一步步推进重要计划"),
        TermSpec(name: "立夏", month: 5, c21: 5.52, delta: [1911: 1], pentads: ("蝼蝈鸣", "蚯蚓出", "王瓜生"), note: "万物生长，稳稳保持自己的节奏"),
        TermSpec(name: "小满", month: 5, c21: 21.04, delta: [2008: 1], pentads: ("苦菜秀", "靡草死", "麦秋至"), note: "小有收获，从容不迫"),
        TermSpec(name: "芒种", month: 6, c21: 5.678, delta: [1902: 1], pentads: ("螳螂生", "鵙始鸣", "反舌无声"), note: "有忙有闲，一件一件做好"),
        TermSpec(name: "夏至", month: 6, c21: 21.37, delta: [:], pentads: ("鹿角解", "蜩始鸣", "半夏生"), note: "白昼最长，上午先做重要的事"),
        TermSpec(name: "小暑", month: 7, c21: 7.108, delta: [2016: 1], pentads: ("温风至", "蟋蟀居宇", "鹰始鸷"), note: "天气渐热，放慢节奏稳步推进"),
        TermSpec(name: "大暑", month: 7, c21: 22.83, delta: [:], pentads: ("腐草为萤", "土润溽暑", "大雨时行"), note: "抓大放小，先做好最关键的事"),
        TermSpec(name: "立秋", month: 8, c21: 7.5, delta: [2002: 1], pentads: ("凉风至", "白露降", "寒蝉鸣"), note: "秋风渐起，回顾整理近期收获"),
        TermSpec(name: "处暑", month: 8, c21: 23.13, delta: [:], pentads: ("鹰乃祭鸟", "天地始肃", "禾乃登"), note: "暑气消退，把手头事项稳稳收尾"),
        TermSpec(name: "白露", month: 9, c21: 7.646, delta: [1927: 1], pentads: ("鸿雁来", "玄鸟归", "群鸟养羞"), note: "早晚微凉，随时记下新的想法"),
        TermSpec(name: "秋分", month: 9, c21: 23.042, delta: [:], pentads: ("雷始收声", "蛰虫坯户", "水始涸"), note: "昼夜平分，留下真正重要的事"),
        TermSpec(name: "寒露", month: 10, c21: 8.318, delta: [:], pentads: ("鸿雁来宾", "雀入大水为蛤", "菊有黄华"), note: "秋意渐浓，整理好近期的计划"),
        TermSpec(name: "霜降", month: 10, c21: 23.438, delta: [2089: 1], pentads: ("豺乃祭兽", "草木黄落", "蛰虫咸俯"), note: "深秋时节，踏实完成阶段目标"),
        TermSpec(name: "立冬", month: 11, c21: 7.438, delta: [2089: 1], pentads: ("水始冰", "地始冻", "雉入大水为蜃"), note: "入冬安康，从容安排每日生活"),
        TermSpec(name: "小雪", month: 11, c21: 22.36, delta: [1978: 1], pentads: ("虹藏不见", "天气上升地气下降", "闭塞而成冬"), note: "初冬微寒，静下心整理手头事"),
        TermSpec(name: "大雪", month: 12, c21: 7.18, delta: [:], pentads: ("鹖鴠不鸣", "虎始交", "荔挺出"), note: "冬日渐深，喝杯热饮安心专注"),
        TermSpec(name: "冬至", month: 12, c21: 21.94, delta: [2021: -1], pentads: ("蚯蚓结", "麋角解", "水泉动"), note: "冬至安康，踏实开启新的计划")
    ]

    private static let lunarMonths = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let lunarDays = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    private static func termDayInYear(_ year: Int, spec: TermSpec) -> String {
        let y = year % 100
        let leapBase = spec.month <= 2 ? (y - 1) : y
        let leapCount = Int(floor(Double(leapBase) / 4.0))
        let raw = Int(floor(Double(y) * 0.2422 + spec.c21)) - leapCount + (spec.delta[year] ?? 0)
        let day = max(1, min(28, raw))
        return String(format: "%04d-%02d-%02d", year, spec.month, day)
    }

    /// 返回指定日期是否是某个节气当天（月历格子右上角显示朱砂节气字）
    public static func exactTermName(for ymd: String) -> String? {
        guard let (year, month, _) = TimeZoneHelper.parseYMD(ymd),
              year >= 2000, year <= 2099 else { return nil }
        for spec in terms where spec.month == month {
            if termDayInYear(year, spec: spec) == ymd {
                return spec.name
            }
        }
        return nil
    }

    private static let cacheLock = NSLock()
    private static var subLabelCache: [String: (text: String, isSolarTermOrFestival: Bool)] = [:]
    private static var snapshotCache: [String: AlmanacSnapshot] = [:]
    private static let sharedChineseCalendar: Calendar = {
        var cal = Calendar(identifier: .chinese)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return cal
    }()
    private static let shanghaiTZ: TimeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

    /// 计算月历格子短标签：优先节气名 -> 传统节日 -> 初一显示农历月名 -> 其余显示农历日名（内置线程安全缓存，消除重绘期日历分配开销）
    public static func calendarSubLabel(for ymd: String) -> (text: String, isSolarTermOrFestival: Bool) {
        cacheLock.lock()
        if let hit = subLabelCache[ymd] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let computed: (String, Bool)
        if let term = exactTermName(for: ymd) {
            computed = (term, true)
        } else {
            let (_, m, d, isLeap) = lunarComponents(for: ymd)
            var fest: String?
            if !isLeap {
                switch (m, d) {
                case (1, 1): fest = "春节"
                case (1, 15): fest = "元宵"
                case (5, 5): fest = "端午"
                case (7, 7): fest = "七夕"
                case (8, 15): fest = "中秋"
                case (9, 9): fest = "重阳"
                case (12, 8): fest = "腊八"
                default: break
                }
            }
            if let f = fest {
                computed = (f, true)
            } else if d == 1 {
                let mName = lunarMonths[max(0, min(11, m - 1))]
                computed = (isLeap ? "闰\(mName)" : mName, false)
            } else {
                let dName = lunarDays[max(0, min(29, d - 1))]
                computed = (dName, false)
            }
        }

        cacheLock.lock()
        if subLabelCache.count > 1000 { subLabelCache.removeAll(keepingCapacity: true) }
        subLabelCache[ymd] = computed
        cacheLock.unlock()
        return computed
    }

    public static func compute(for ymd: String) -> AlmanacSnapshot? {
        cacheLock.lock()
        if let hit = snapshotCache[ymd] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        guard let (year, _, _) = TimeZoneHelper.parseYMD(ymd),
              year >= 2000, year <= 2099 else { return nil }

        var timeline: [(ymd: String, spec: TermSpec)] = []
        timeline.append((termDayInYear(year - 1, spec: terms[23]), terms[23]))
        for spec in terms {
            timeline.append((termDayInYear(year, spec: spec), spec))
        }
        timeline.append((termDayInYear(year + 1, spec: terms[0]), terms[0]))

        var curIdx = 0
        for i in 0..<timeline.count {
            if timeline[i].ymd <= ymd {
                curIdx = i
            } else {
                break
            }
        }

        let cur = timeline[curIdx]
        let next = timeline[min(timeline.count - 1, curIdx + 1)]
        let elapsed = max(0, TimeZoneHelper.diffDays(from: cur.ymd, to: ymd))
        let pentadIdx = elapsed >= 10 ? 2 : (elapsed >= 5 ? 1 : 0)
        let pentadOrder = ["初候", "二候", "三候"][pentadIdx]
        let phenology: String
        switch pentadIdx {
        case 0: phenology = cur.spec.pentads.0
        case 1: phenology = cur.spec.pentads.1
        default: phenology = cur.spec.pentads.2
        }

        let (_, lm, ld, isLeap) = lunarComponents(for: ymd)
        let mStr = (isLeap ? "闰" : "") + lunarMonths[max(0, min(11, lm - 1))]
        let dStr = lunarDays[max(0, min(29, ld - 1))]

        let result = AlmanacSnapshot(
            currentTerm: cur.spec.name,
            isExactTermDay: cur.ymd == ymd,
            pentadOrder: pentadOrder,
            phenology: phenology,
            note: cur.spec.note,
            nextTerm: next.spec.name,
            daysToNext: max(1, TimeZoneHelper.diffDays(from: ymd, to: next.ymd)),
            lunarText: "\(mStr)\(dStr)"
        )

        cacheLock.lock()
        if snapshotCache.count > 400 { snapshotCache.removeAll(keepingCapacity: true) }
        snapshotCache[ymd] = result
        cacheLock.unlock()
        return result
    }

    private static func lunarComponents(for ymd: String) -> (year: Int, month: Int, day: Int, isLeap: Bool) {
        guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return (2026, 1, 1, false) }
        let noon = TimeZoneHelper.instant(year: y, month: m, day: d, hour: 12, in: shanghaiTZ)
        cacheLock.lock()
        let comps = sharedChineseCalendar.dateComponents([.year, .month, .day, .isLeapMonth], from: noon)
        cacheLock.unlock()
        return (
            comps.year ?? 1,
            comps.month ?? 1,
            comps.day ?? 1,
            comps.isLeapMonth ?? false
        )
    }
}
